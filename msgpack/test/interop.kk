// Prints hex of what we encode (for Python to decode) and decodes hex given in argv-free fixed samples.
import std/num/int32
import msgpack

struct person
  name : string
  age  : int32
  tags : list<string>

val person-codec : codec<person> =
  record(Person)
    .field("name", string, name)
    .field("age", int32, age)
    .field("tags", list(string), tags)
    .finish

fun hex(b : bytes) : string
  b.list.list/map(fn(i) i.show-hex(2, pre="")).join("")

pub fun main()
  println(hex(person-codec.encode-exn(Person("zoë", 41.int32, ["x", "y"]))))
  match pack(Arr([Int(-2147483649), Int(18446744073709551615), F64(0.1), Bin(vector/bytes([0,255].vector)), Ext(-1, vector/bytes([1,2,3,4,5,6,7,8].vector))]))
    Right(b) -> println(hex(b))
    Left(e) -> println(e.show)
