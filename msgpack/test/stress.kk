import msgpack
pub fun main()
  val v = Arr(list(1, 200, fn(i) Map([(Str("k"), Str("v" ++ i.show)), (Str("n"), Int(i))])))
  fun loop(n : int) : <div,console> ()
    if n > 0 then
      match pack(v)
        Right(b) -> match unpack(b)
          Right(_) -> ()
          Left(_) -> println("bad unpack")
        Left(_) -> println("bad pack")
      loop(n - 1)
  loop(100000)
  println("done")
