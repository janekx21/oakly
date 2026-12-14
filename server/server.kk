// server.kk
module server

import std/num/int32
import std/num/int64
import msgpack
import std/os/file
import std/os/path
import std/os/dir
import zset
import circuit-pure

extern import
  c file "mongoose-inline.c"

extern srv-start(port: int32): ()
  c "srv_start"

// 1 = http, 2 = ws open, 3 = ws message, 4 = ws close
extern srv-next(): console int32
  c "srv_next"

extern srv-method(): console string
  c inline "kk_string_alloc_from_qutf8(srv_method(), kk_context())"

extern srv-path(): console string
  c inline "kk_string_alloc_from_qutf8(srv_path(), kk_context())"

extern srv-body(): console bytes
  c inline "kk_bytes_alloc_dupn(srv_body_len(), srv_body(), kk_context())"

extern srv-conn-id(): console int64
  c inline "(int64_t)srv_conn_id()"

extern srv-ws-binary(): console bool
  c inline "(srv_ws_binary() != 0)"

extern srv-reply(status: int32, ^body: bytes): console ()
  c inline "(srv_reply(#1, \"application/octet-stream\", kk_bytes_cbuf_borrow(#2, NULL, kk_context()), (size_t)kk_bytes_len_borrow(#2, kk_context())), kk_Unit)"

extern srv-ws-send(conn: int64, ^data: bytes, binary: bool): console bool
  c inline "(srv_ws_send((unsigned long)#1, kk_bytes_cbuf_borrow(#2, NULL, kk_context()), (size_t)kk_bytes_len_borrow(#2, kk_context()), #3) != 0)"

extern srv-ws-broadcast(^data: bytes, binary: bool): console int32
  c inline "(int32_t)srv_ws_broadcast(kk_bytes_cbuf_borrow(#1, NULL, kk_context()), (size_t)kk_bytes_len_borrow(#1, kk_context()), #2)"

extern srv-ws-close(conn: int64): console ()
  c inline "(srv_ws_close((unsigned long)#1), kk_Unit)"



// Read a file synchronously as raw bytes
pub fun read-file( path : path ) : <fsys,exn> bytes
  match read-file-err(path.string)
    Error(exn)  -> throw-exn(exn.prepend("unable to read file " ++ path.show))
    Ok(content) -> content

// Write raw bytes to a file synchronously
pub fun write-file( path : path, content : bytes, create-dir : bool = True ) : <fsys,exn> ()
  if create-dir then ensure-dir(path.nobase)
  match write-file-err(path.string, content)
    Error(exn) -> throw-exn(exn.prepend("unable to write file " ++ path.show))
    _ -> ()

extern read-file-err( path : string ) : fsys error<bytes>
  c "kk_mg_read_file_error"

extern write-file-err( path : string, content : bytes ) : fsys error<()>
  c "kk_mg_write_file_error"

pub type ws-event
  WsOpen(conn: int64, path: string)
  WsMessage(conn: int64, data: bytes, binary: bool)
  WsClose(conn: int64)

fun serve-blocking<h>( port: int
                     , request-handler: (method: string, path: string, body: bytes) -> <st<h>,fsys> bytes
                     , ws-handler: (ws-event) -> <st<h>,console,fsys> ()
                     ): <st<h>,console,div,fsys> ()
  srv-start(port.int32)
  fun serve()
    val kind = srv-next().int
    if kind == 1 then
      srv-reply(200.int32, request-handler(srv-method(), srv-path(), srv-body()))
    elif kind == 2 then
      ws-handler(WsOpen(srv-conn-id(), srv-path()))
    elif kind == 3 then
      ws-handler(WsMessage(srv-conn-id(), srv-body(), srv-ws-binary()))
    elif kind == 4 then
      ws-handler(WsClose(srv-conn-id()))
    else ()
    serve()
  serve()
  ()

// ------------------------------


pub type cmd<m, f>
  cmd/None
  SendToFrontend(client-id : client-id, msg : f)
  Broadcast(msg : f)

fun run-command(cmd : cmd<m, f>, ?f/codec:codec<f>)
  match cmd
    None -> ()
    SendToFrontend(client-id, f-msg) ->
      val x = encode-exn(f-msg, f/codec)
      srv-ws-send(client-id, x, True)
      ()
    Broadcast(f-msg) ->
      val x = encode-exn(f-msg, f/codec)
      srv-ws-broadcast(x, True)
      ()

pub type sub<m>
  sub/None
  OnConnect(msg : (client-id -> m))
  OnDisconnect(msg : (client-id -> m))

pub alias client-id = int64

// // example: echo to sender, and fan out to everyone
// // srv-ws-send(c, data, binary)
// srv-ws-broadcast(data, binary)

fun load(init, o/codec) 
  with try fn(e)
    trace("Could not load model from file, lets init it new: " ++ e.show)
    init

  val b = read-file-err("main.msgpack").untry
  trace(b.show)
  (decode-exn(b,o/codec), cmd/None)

pub fun run-server(
  init : (i, cmd<m, f>),
  update : (m, i) -> (i, cmd<m, f>),
  update-from-frontend : (client-id, b, i) -> (i, cmd<m,f>),
  view : circuit<i,o>,
  update-from-view : (o) -> cmd<m,f>,
  subscriptions : (i) -> sub<m>,
  ?f/codec : codec<f>,
  ?b/codec : codec<b>,
  ?i/codec : codec<i>) 

  
  val (init-model, init-cmd) = load(init, i/codec)
  
  val running-o = ref(start(view).step(init-model))

  // val (init-model, init-cmd) = init
  val model = ref(init-model)
  val subs = ref(subscriptions(init-model))
  run-command(init-cmd)
  
  write-file-err(path("main.msgpack").string, encode-exn(!model,i/codec)).untry

  serve-blocking(8000,
    fn (method, path, body)
      "http not defined".bytes
    ,
    fn (ev)
      with try fn(e)
        trace("exn: " ++ e.show)
      match ev
        WsOpen(c, path) ->
          match !subs
            OnConnect(msg) ->
              val (next-model, next-cmd) = update(msg(c), !model)
              model := next-model
              subs := subscriptions(next-model)

              running-o := (!running-o).fst.step(next-model)
              val cmd2 = update-from-view(snd(!running-o))
              
              run-command(next-cmd)
              run-command(cmd2)
            _ ->
              trace("do not trigger on connect sub")
          trace("ws open " ++ c.show ++ " " ++ path)
        WsMessage(c, data, binary) ->
          val b-msg = data.decode-exn(b/codec)
          val curr-model = !model
          val (next-model, next-cmd) = update-from-frontend(c, b-msg, curr-model)
          model := next-model
          subs := subscriptions(next-model)

          running-o := (!running-o).fst.step(next-model)
          val cmd2 = update-from-view(snd(!running-o))

          run-command(next-cmd)
          run-command(cmd2)
          write-file-err(path("main.msgpack").string, encode-exn(!model,i/codec)).untry
        WsClose(c) ->
          match !subs
            OnDisconnect(msg) ->
              val (next-model, next-cmd) = update(msg(c), !model)
              model := next-model
              subs := subscriptions(next-model)

              running-o := (!running-o).fst.step(next-model)
              val cmd2 = update-from-view(snd(!running-o))

              run-command(next-cmd)
              run-command(cmd2)
            _ ->
              trace("do not trigger on disconnect sub")
          trace("ws close " ++ c.show)
  )

