// Run from the repository root:  make example
import std/num/int32
import msgpack

struct person
  name : string
  age  : int32
  tags : list<string>

val person/codec : codec<person> =
  // msgpack/r-3/record inferred type with namespace (uses overloading)
  record(Person)
    .field("name", string, name)
    .field("age",  int32,  age)
    .field("tags", list(string), tags)
    .finish

type shape
  Circle(radius : float64)
  Rect(w : float64, h : float64)

fun shape/matcher(circle, rect, s : shape) : value
  match s
    Circle(r) -> circle(r)
    Rect(w, h) -> rect(w, h)

val shape/codec : codec<shape> =
  // Same thing as with record, use namespaces to implicitly choose the parater count
  custom()
    .variant("Circle", Circle, float64)
    .variant("Rect", Rect, float64, float64)
    .finish

pub fun main()
  // Switch encode-exn parameters to allow for default params, codec is inferred
  val bytes = Person("Ada", 36.int32, ["math", "engines"]).encode-exn
  println(bytes.show)
  // Swapped params here as well
  match bytes.decode(person/codec)
    Right(p) -> println(p.name ++ " is " ++ p.age.show)
    Left(e) -> println("decode failed: " ++ e.show)

  // errors say where they happened
  val bad = Mapx([(Str("name"), Str("Bob")), (Str("age"), Str("old")), (Str("tags"), Arr([]))])
  match bad.decode-value(person/codec)
    Right(_) -> ()
    Left(e) -> println(e.show)          // expected integer but got string at $.age

  println(Rect(2.0, 3.0).encode-exn.show)
