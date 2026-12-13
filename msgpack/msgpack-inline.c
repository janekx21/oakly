/*---------------------------------------------------------------------------
  Thin C shim between Koka and msgpack-c.

  This file is textually included into the C code that Koka generates for
  module `msgpack` (via `extern import c file "msgpack-inline.c"`).

  Design rules:
  - C never looks at the layout of Koka data types. Koka walks its own
    `value` tree and calls the small primitives below.
  - Encoding: an opaque heap-allocated *packer* (msgpack_sbuffer +
    msgpack_packer), addressed by an `intptr_t` handle.
  - Decoding: the input is copied into an *unpacked* handle (msgpack-c
    objects point into the input buffer, so it must outlive them), parsed
    and UTF-8 validated in C. Koka then reads the object tree through
    accessors and frees the handle. Child object handles never escape.
---------------------------------------------------------------------------*/
#include <msgpack.h>
#include <stdlib.h>
#include <string.h>
#include <stdint.h>
#include <stdbool.h>

/* ------------------------------------------------------------------ */
/* Packing                                                              */
/* ------------------------------------------------------------------ */

typedef struct kk_mp_packer_s {
  msgpack_sbuffer sbuf;
  msgpack_packer  pk;
} kk_mp_packer_t;

#define KK_MP_PK(h)  (&((kk_mp_packer_t*)(h))->pk)

static intptr_t kk_mp_packer_new(kk_context_t* ctx) {
  kk_unused(ctx);
  kk_mp_packer_t* p = (kk_mp_packer_t*)malloc(sizeof(kk_mp_packer_t));
  if (p == NULL) return 0;
  msgpack_sbuffer_init(&p->sbuf);
  msgpack_packer_init(&p->pk, &p->sbuf, msgpack_sbuffer_write);
  return (intptr_t)p;
}

// Copy the packed bytes into a Koka `bytes` and free the packer.
static kk_bytes_t kk_mp_packer_finish(intptr_t h, kk_context_t* ctx) {
  kk_mp_packer_t* p = (kk_mp_packer_t*)h;
  if (p == NULL) return kk_bytes_empty();
  kk_bytes_t b = (p->sbuf.size == 0 ? kk_bytes_empty()
                    : kk_bytes_alloc_dupn((kk_ssize_t)p->sbuf.size, (const uint8_t*)p->sbuf.data, ctx));
  msgpack_sbuffer_destroy(&p->sbuf);
  free(p);
  return b;
}

static kk_unit_t kk_mp_pack_nil(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  msgpack_pack_nil(KK_MP_PK(h));
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_bool(intptr_t h, bool b, kk_context_t* ctx) {
  kk_unused(ctx);
  if (b) msgpack_pack_true(KK_MP_PK(h)); else msgpack_pack_false(KK_MP_PK(h));
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_int64(intptr_t h, int64_t i, kk_context_t* ctx) {
  kk_unused(ctx);
  msgpack_pack_int64(KK_MP_PK(h), i);
  return kk_Unit;
}

// Packs the unsigned 64-bit value  (uint64_t)x + 2^63  for 0 <= x < 2^63.
// (Koka has no uint64: the Koka side passes `i - 2^63` as an int64.)
static kk_unit_t kk_mp_pack_uint64_high(intptr_t h, int64_t x, kk_context_t* ctx) {
  kk_unused(ctx);
  msgpack_pack_uint64(KK_MP_PK(h), (uint64_t)x + UINT64_C(0x8000000000000000));
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_f32(intptr_t h, float f, kk_context_t* ctx) {
  kk_unused(ctx);
  msgpack_pack_float(KK_MP_PK(h), f);
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_f64(intptr_t h, double d, kk_context_t* ctx) {
  kk_unused(ctx);
  msgpack_pack_double(KK_MP_PK(h), d);
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_str(intptr_t h, kk_string_t s, kk_context_t* ctx) {  // borrowed
  kk_ssize_t len;
  const uint8_t* buf = kk_string_buf_borrow(s, &len, ctx);
  msgpack_pack_str(KK_MP_PK(h), (size_t)len);
  if (len > 0) msgpack_pack_str_body(KK_MP_PK(h), buf, (size_t)len);
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_bin(intptr_t h, kk_bytes_t b, kk_context_t* ctx) {  // borrowed
  kk_ssize_t len;
  const uint8_t* buf = kk_bytes_buf_borrow(b, &len, ctx);
  msgpack_pack_bin(KK_MP_PK(h), (size_t)len);
  if (len > 0) msgpack_pack_bin_body(KK_MP_PK(h), buf, (size_t)len);
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_array(intptr_t h, kk_ssize_t n, kk_context_t* ctx) {
  kk_unused(ctx);
  msgpack_pack_array(KK_MP_PK(h), (size_t)n);
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_map(intptr_t h, kk_ssize_t n, kk_context_t* ctx) {
  kk_unused(ctx);
  msgpack_pack_map(KK_MP_PK(h), (size_t)n);
  return kk_Unit;
}

static kk_unit_t kk_mp_pack_ext(intptr_t h, int32_t tag, kk_bytes_t data, kk_context_t* ctx) {  // data borrowed
  kk_ssize_t len;
  const uint8_t* buf = kk_bytes_buf_borrow(data, &len, ctx);
  msgpack_pack_ext(KK_MP_PK(h), (size_t)len, (int8_t)tag);
  if (len > 0) msgpack_pack_ext_body(KK_MP_PK(h), buf, (size_t)len);
  return kk_Unit;
}

/* ------------------------------------------------------------------ */
/* Unpacking                                                            */
/* ------------------------------------------------------------------ */

// status codes reported to Koka
#define KK_MP_OK            0
#define KK_MP_TRAILING      1   // valid message followed by extra bytes
#define KK_MP_TRUNCATED     2   // input ends in the middle of a message
#define KK_MP_PARSE_ERROR   3   // not valid msgpack (or nested too deeply)
#define KK_MP_NOMEM         4
#define KK_MP_BAD_UTF8      5   // a `str` object is not valid UTF-8

typedef struct kk_mp_unpacked_s {
  uint8_t*       buf;      // private copy of the input
  msgpack_zone   zone;
  bool           zone_ok;
  msgpack_object root;
  int            status;
} kk_mp_unpacked_t;

// Strict UTF-8 validation: rejects overlong forms, surrogates and > U+10FFFF.
static bool kk_mp_utf8_valid(const uint8_t* s, size_t n) {
  size_t i = 0;
  while (i < n) {
    uint8_t c = s[i];
    if (c < 0x80) { i++; continue; }
    size_t need;
    uint32_t cp;
    if      (c >= 0xC2 && c <= 0xDF) { need = 1; cp = c & 0x1F; }
    else if (c >= 0xE0 && c <= 0xEF) { need = 2; cp = c & 0x0F; }
    else if (c >= 0xF0 && c <= 0xF4) { need = 3; cp = c & 0x07; }
    else return false;
    for (size_t k = 1; k <= need; k++) {
      if (i + k >= n) return false;
      uint8_t d = s[i + k];
      if ((d & 0xC0) != 0x80) return false;
      cp = (cp << 6) | (d & 0x3F);
    }
    if (need == 2 && (cp < 0x800 || (cp >= 0xD800 && cp <= 0xDFFF))) return false;
    if (need == 3 && (cp < 0x10000 || cp > 0x10FFFF)) return false;
    i += need + 1;
  }
  return true;
}

static bool kk_mp_check_utf8(const msgpack_object* o) {
  switch (o->type) {
    case MSGPACK_OBJECT_STR:
      return kk_mp_utf8_valid((const uint8_t*)o->via.str.ptr, o->via.str.size);
    case MSGPACK_OBJECT_ARRAY:
      for (uint32_t i = 0; i < o->via.array.size; i++)
        if (!kk_mp_check_utf8(&o->via.array.ptr[i])) return false;
      return true;
    case MSGPACK_OBJECT_MAP:
      for (uint32_t i = 0; i < o->via.map.size; i++) {
        if (!kk_mp_check_utf8(&o->via.map.ptr[i].key)) return false;
        if (!kk_mp_check_utf8(&o->via.map.ptr[i].val)) return false;
      }
      return true;
    default:
      return true;
  }
}

// Always returns a handle (never 0); check `kk_mp_unpack_status`.
static intptr_t kk_mp_unpack_open(kk_bytes_t b, kk_context_t* ctx) {   // b borrowed
  kk_ssize_t len;
  const uint8_t* src = kk_bytes_buf_borrow(b, &len, ctx);
  kk_mp_unpacked_t* u = (kk_mp_unpacked_t*)calloc(1, sizeof(kk_mp_unpacked_t));
  if (u == NULL) return 0;
  u->status = KK_MP_NOMEM;
  u->buf = (uint8_t*)malloc(len > 0 ? (size_t)len : 1);
  if (u->buf == NULL) return (intptr_t)u;
  if (len > 0) memcpy(u->buf, src, (size_t)len);
  u->zone_ok = msgpack_zone_init(&u->zone, 2048);
  if (!u->zone_ok) return (intptr_t)u;

  size_t off = 0;
  msgpack_unpack_return r = msgpack_unpack((const char*)u->buf, (size_t)len, &off, &u->zone, &u->root);
  switch (r) {
    case MSGPACK_UNPACK_SUCCESS:      u->status = KK_MP_OK; break;
    case MSGPACK_UNPACK_EXTRA_BYTES:  u->status = KK_MP_TRAILING; break;
    case MSGPACK_UNPACK_CONTINUE:     u->status = KK_MP_TRUNCATED; break;
    case MSGPACK_UNPACK_PARSE_ERROR:  u->status = KK_MP_PARSE_ERROR; break;
    default:                          u->status = KK_MP_NOMEM; break;
  }
  if (u->status == KK_MP_OK && !kk_mp_check_utf8(&u->root)) u->status = KK_MP_BAD_UTF8;
  return (intptr_t)u;
}

static int32_t kk_mp_unpack_status(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return (h == 0 ? KK_MP_NOMEM : (int32_t)((kk_mp_unpacked_t*)h)->status);
}

static intptr_t kk_mp_unpack_root(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return (intptr_t)&((kk_mp_unpacked_t*)h)->root;
}

static kk_unit_t kk_mp_unpack_free(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  kk_mp_unpacked_t* u = (kk_mp_unpacked_t*)h;
  if (u != NULL) {
    if (u->zone_ok) msgpack_zone_destroy(&u->zone);
    free(u->buf);
    free(u);
  }
  return kk_Unit;
}

/* --- object accessors (handles are `const msgpack_object*`) --------- */

#define KK_MP_OBJ(h)  ((const msgpack_object*)(h))

// 0 nil, 1 bool, 2 positive int, 3 negative int, 4 float32, 5 float64,
// 6 str, 7 bin, 8 array, 9 map, 10 ext
static int32_t kk_mp_obj_kind(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  switch (KK_MP_OBJ(h)->type) {
    case MSGPACK_OBJECT_NIL:               return 0;
    case MSGPACK_OBJECT_BOOLEAN:           return 1;
    case MSGPACK_OBJECT_POSITIVE_INTEGER:  return 2;
    case MSGPACK_OBJECT_NEGATIVE_INTEGER:  return 3;
    case MSGPACK_OBJECT_FLOAT32:           return 4;
    case MSGPACK_OBJECT_FLOAT64:           return 5;
    case MSGPACK_OBJECT_STR:               return 6;
    case MSGPACK_OBJECT_BIN:               return 7;
    case MSGPACK_OBJECT_ARRAY:             return 8;
    case MSGPACK_OBJECT_MAP:               return 9;
    case MSGPACK_OBJECT_EXT:               return 10;
    default:                               return -1;
  }
}

static bool kk_mp_obj_bool(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return KK_MP_OBJ(h)->via.boolean;
}

// Integer payload as int64 *bits*: for positive integers above INT64_MAX the
// result is negative and Koka adds 2^64 back.
static int64_t kk_mp_obj_i64(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  const msgpack_object* o = KK_MP_OBJ(h);
  return (o->type == MSGPACK_OBJECT_NEGATIVE_INTEGER ? o->via.i64 : (int64_t)o->via.u64);
}

static double kk_mp_obj_f64(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return KK_MP_OBJ(h)->via.f64;
}

static float kk_mp_obj_f32(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return (float)KK_MP_OBJ(h)->via.f64;
}

// Only call on validated `str` objects (see kk_mp_check_utf8).
static kk_string_t kk_mp_obj_str(intptr_t h, kk_context_t* ctx) {
  const msgpack_object* o = KK_MP_OBJ(h);
  if (o->via.str.size == 0) return kk_string_empty();
  return kk_string_alloc_dupn_valid_utf8((kk_ssize_t)o->via.str.size, (const uint8_t*)o->via.str.ptr, ctx);
}

static kk_bytes_t kk_mp_obj_bin(intptr_t h, kk_context_t* ctx) {
  const msgpack_object* o = KK_MP_OBJ(h);
  if (o->via.bin.size == 0) return kk_bytes_empty();
  return kk_bytes_alloc_dupn((kk_ssize_t)o->via.bin.size, (const uint8_t*)o->via.bin.ptr, ctx);
}

static kk_ssize_t kk_mp_obj_arr_len(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return (kk_ssize_t)KK_MP_OBJ(h)->via.array.size;
}

static intptr_t kk_mp_obj_arr_at(intptr_t h, kk_ssize_t i, kk_context_t* ctx) {
  kk_unused(ctx);
  return (intptr_t)&KK_MP_OBJ(h)->via.array.ptr[i];
}

static kk_ssize_t kk_mp_obj_map_len(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return (kk_ssize_t)KK_MP_OBJ(h)->via.map.size;
}

static intptr_t kk_mp_obj_map_key(intptr_t h, kk_ssize_t i, kk_context_t* ctx) {
  kk_unused(ctx);
  return (intptr_t)&KK_MP_OBJ(h)->via.map.ptr[i].key;
}

static intptr_t kk_mp_obj_map_val(intptr_t h, kk_ssize_t i, kk_context_t* ctx) {
  kk_unused(ctx);
  return (intptr_t)&KK_MP_OBJ(h)->via.map.ptr[i].val;
}

static int32_t kk_mp_obj_ext_tag(intptr_t h, kk_context_t* ctx) {
  kk_unused(ctx);
  return (int32_t)KK_MP_OBJ(h)->via.ext.type;
}

static kk_bytes_t kk_mp_obj_ext_data(intptr_t h, kk_context_t* ctx) {
  const msgpack_object* o = KK_MP_OBJ(h);
  if (o->via.ext.size == 0) return kk_bytes_empty();
  return kk_bytes_alloc_dupn((kk_ssize_t)o->via.ext.size, (const uint8_t*)o->via.ext.ptr, ctx);
}
