// mongoose-inline.c
#include <mongoose.c>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

enum { SRV_HTTP = 1, SRV_WS_OPEN = 2, SRV_WS_MSG = 3, SRV_WS_CLOSE = 4 };

typedef struct srv_req {
  struct srv_req *next;
  int kind;
  unsigned long conn_id;
  int binary;                 // WS_MSG only: 1 = binary frame, 0 = text frame
  char *method, *path;
  unsigned char *body;
  size_t body_len;
} srv_req;

static struct mg_mgr srv_mgr;
static srv_req *srv_head = NULL, *srv_tail = NULL;  // pending queue
static srv_req *srv_cur = NULL;                     // event being handled

static char *srv_dup(struct mg_str s) {
  char *p = (char *) malloc(s.len + 1);
  if (p == NULL) abort();
  if (s.len > 0) memcpy(p, s.buf, s.len);   // use s.ptr on older Mongoose versions
  p[s.len] = '\0';
  return p;
}

static void srv_free(srv_req *r) {
  if (r == NULL) return;
  free(r->method); free(r->path); free(r->body); free(r);
}

static srv_req *srv_new(int kind, struct mg_connection *c) {
  srv_req *r = (srv_req *) calloc(1, sizeof *r);
  if (r == NULL) abort();
  r->kind = kind;
  r->conn_id = c->id;
  r->method = srv_dup(mg_str(""));
  r->path = srv_dup(mg_str(""));
  r->body = (unsigned char *) srv_dup(mg_str(""));
  return r;
}

static void srv_push(srv_req *r) {
  if (srv_tail) srv_tail->next = r; else srv_head = r;
  srv_tail = r;
}

static struct mg_connection *srv_find(unsigned long id) {
  for (struct mg_connection *c = srv_mgr.conns; c != NULL; c = c->next)
    if (c->id == id) return c;
  return NULL;
}

// Runs inside mg_mgr_poll: copy events into the queue
static void srv_handler(struct mg_connection *c, int ev, void *ev_data) {
  srv_req *r;
  switch (ev) {
    case MG_EV_HTTP_MSG: {
      struct mg_http_message *hm = (struct mg_http_message *) ev_data;
      if (mg_http_get_header(hm, "Upgrade") != NULL) {
        // Handshake is answered here; MG_EV_WS_OPEN follows.
        mg_ws_upgrade(c, hm, NULL);
        return;
      }
      r = srv_new(SRV_HTTP, c);
      free(r->method); free(r->path); free(r->body);
      r->method   = srv_dup(hm->method);
      r->path     = srv_dup(hm->uri);
      r->body     = (unsigned char *) srv_dup(hm->body);
      r->body_len = hm->body.len;
      srv_push(r);
      break;
    }
    case MG_EV_WS_OPEN: {
      struct mg_http_message *hm = (struct mg_http_message *) ev_data;
      r = srv_new(SRV_WS_OPEN, c);
      free(r->path);
      r->path = srv_dup(hm->uri);
      srv_push(r);
      break;
    }
    case MG_EV_WS_MSG: {
      struct mg_ws_message *wm = (struct mg_ws_message *) ev_data;
      r = srv_new(SRV_WS_MSG, c);
      free(r->body);
      r->body     = (unsigned char *) srv_dup(wm->data);
      r->body_len = wm->data.len;
      r->binary   = (wm->flags & 15) == WEBSOCKET_OP_BINARY;
      srv_push(r);
      break;
    }
    case MG_EV_CLOSE:
      if (c->is_websocket) srv_push(srv_new(SRV_WS_CLOSE, c));
      break;
  }
}

void srv_start(int port) {
  char url[64];
  snprintf(url, sizeof url, "http://0.0.0.0:%d", port);
  mg_mgr_init(&srv_mgr);
  mg_http_listen(&srv_mgr, url, srv_handler, NULL);
}

// Blocks until an event arrives. Returns SRV_HTTP / SRV_WS_OPEN / SRV_WS_MSG / SRV_WS_CLOSE
int srv_next(void) {
  srv_free(srv_cur);
  srv_cur = NULL;
  while (srv_head == NULL) mg_mgr_poll(&srv_mgr, 100);
  srv_cur = srv_head;
  srv_head = srv_head->next;
  if (srv_head == NULL) srv_tail = NULL;
  return srv_cur->kind;
}

// Valid until the next srv_next call
const char *srv_method(void) { return srv_cur ? srv_cur->method : ""; }
const char *srv_path(void)   { return srv_cur ? srv_cur->path   : ""; }
const unsigned char *srv_body(void) {
  return srv_cur ? srv_cur->body : (const unsigned char *) "";
}
size_t srv_body_len(void)    { return srv_cur ? srv_cur->body_len : 0; }
unsigned long srv_conn_id(void) { return srv_cur ? srv_cur->conn_id : 0; }
int srv_ws_binary(void)      { return srv_cur ? srv_cur->binary : 0; }

// HTTP reply (to the current HTTP request)
void srv_reply(int status, const char *content_type,
               const void *body, size_t len) {
  if (srv_cur == NULL) return;
  struct mg_connection *c = srv_find(srv_cur->conn_id);
  if (c == NULL) return;   // connection already closed: drop the reply
  mg_printf(c,
            "HTTP/1.1 %d %s\r\n"
            "Content-Type: %s\r\n"
            "Content-Length: %lu\r\n"
            "\r\n",
            status, mg_http_status_code_str(status), content_type,
            (unsigned long) len);
  mg_send(c, body, len);
}

// WebSocket: send to one connection. Returns 1 if queued, 0 if the connection is gone.
int srv_ws_send(unsigned long id, const void *data, size_t len, int binary) {
  struct mg_connection *c = srv_find(id);
  if (c == NULL || !c->is_websocket) return 0;
  mg_ws_send(c, data, len, binary ? WEBSOCKET_OP_BINARY : WEBSOCKET_OP_TEXT);
  return 1;
}

// WebSocket: send to every open WebSocket connection. Returns the count.
int srv_ws_broadcast(const void *data, size_t len, int binary) {
  int n = 0;
  for (struct mg_connection *c = srv_mgr.conns; c != NULL; c = c->next) {
    if (!c->is_websocket) continue;
    mg_ws_send(c, data, len, binary ? WEBSOCKET_OP_BINARY : WEBSOCKET_OP_TEXT);
    n++;
  }
  return n;
}

// WebSocket: close handshake, then drop
void srv_ws_close(unsigned long id) {
  struct mg_connection *c = srv_find(id);
  if (c == NULL || !c->is_websocket) return;
  mg_ws_send(c, "", 0, WEBSOCKET_OP_CLOSE);
  c->is_draining = 1;
}



// ----------------- Filesystem ----------------------------



static kk_std_core_exn__error kk_mg_read_file_error(kk_string_t path, kk_context_t* ctx) {
  kk_ssize_t plen;
  const char* cpath = kk_string_cbuf_borrow(path, &plen, ctx);
  errno = 0;
  struct mg_str data = mg_file_read(&mg_fs_posix, cpath);
  int err = errno;
  kk_string_drop(path, ctx);
  if (data.buf == NULL) {
    return kk_error_from_errno(err != 0 ? err : ENOENT, ctx);
  }
  // copy exactly len bytes (excludes Mongoose's trailing NUL) into a Koka bytes
  kk_bytes_t b = kk_bytes_alloc_dupn((kk_ssize_t)data.len, (const uint8_t*)data.buf, ctx);
  mg_free((void*)data.buf);
  return kk_error_ok(kk_bytes_box(b), ctx);
}

static kk_std_core_exn__error kk_mg_write_file_error(kk_string_t path, kk_bytes_t content, kk_context_t* ctx) {
  kk_ssize_t plen, blen;
  const char* cpath = kk_string_cbuf_borrow(path, &plen, ctx);
  const uint8_t* data = kk_bytes_buf_borrow(content, &blen, ctx);
  errno = 0;
  bool ok = mg_file_write(&mg_fs_posix, cpath, data, (size_t)blen);
  int err = errno;
  kk_string_drop(path, ctx);
  kk_bytes_drop(content, ctx);
  if (!ok) {
    return kk_error_from_errno(err != 0 ? err : EIO, ctx);
  }
  return kk_error_ok(kk_unit_box(kk_Unit), ctx);
}
