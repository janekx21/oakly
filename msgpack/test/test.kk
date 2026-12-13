// Test suite for msgpack: wire layer, codecs, records, custom types.
import std/num/int32
import std/num/float64
import msgpack

// ---- tiny harness -----------------------------------------------------------

fun expect(name : string, got : string, want : string) : string
  if got == want then "" else "FAIL " ++ name ++ "\n    got:  " ++ got ++ "\n    want: " ++ want

fun hx(xs : list<int>) : bytes
  vector/bytes(xs.vector)

fun packed(v : value) : string
  match pack(v)
    Left(e) -> "ERR " ++ e.show
    Right(b) -> b.show

fun packed-prefix(v : value, n : int) : string
  match pack(v)
    Left(e) -> "ERR " ++ e.show
    Right(b) -> b.subbytes(0, n).show

fun unpacked(b : bytes) : string
  trace-any("try unpacking", b)
  match unpack(b)
    Left(e) -> "ERR " ++ e.show
    Right(v) -> v.show

fun round-trips(name : string, v : value) : string
  trace-any("start round trip: ", name)
  match pack(v)
    Left(e) -> "FAIL " ++ name ++ ": pack failed: " ++ e.show
    Right(b) -> expect(name ++ " (round trip)", unpacked(b), v.show)

fun wire(name : string, v : value, want : string) : string
  expect(name, packed(v), want)

fun repack(b : bytes) : string
  match unpack(b)
    Right(v) -> packed(v)
    Left(e) -> "ERR " ++ e.show

fun nested(depth : int) : string
  match unpack(hx(list(1, depth, fn(_) 0x91).append([0xC0])))
    Right(_) -> "ok"
    Left(_) -> "error"

fun big(n : int) : div int
  if n == 0 then 1 else 2 * big(n - 1)

// ---- wire layer: spec examples and size boundaries ---------------------------

fun wire-tests() : div list<string>
  [ wire("nil", Null, "[C0]")
  , wire("false", Bool(False), "[C2]")
  , wire("true", Bool(True), "[C3]")
  // unsigned
  , wire("0", Int(0), "[00]")
  , wire("127", Int(127), "[7F]")
  , wire("128", Int(128), "[CC 80]")
  , wire("255", Int(255), "[CC FF]")
  , wire("256", Int(256), "[CD 01 00]")
  , wire("65535", Int(65535), "[CD FF FF]")
  , wire("65536", Int(65536), "[CE 00 01 00 00]")
  , wire("2^32-1", Int(4294967295), "[CE FF FF FF FF]")
  , wire("2^32", Int(4294967296), "[CF 00 00 00 01 00 00 00 00]")
  , wire("2^63-1", Int(big(63) - 1), "[CF 7F FF FF FF FF FF FF FF]")
  , wire("2^63", Int(big(63)), "[CF 80 00 00 00 00 00 00 00]")
  , wire("2^64-1", Int(big(64) - 1), "[CF FF FF FF FF FF FF FF FF]")
  , wire("2^64 rejected", Int(big(64)), "ERR integer 18446744073709551616 is outside the msgpack range [-2^63, 2^64-1]")
  // negative
  , wire("-1", Int(-1), "[FF]")
  , wire("-32", Int(-32), "[E0]")
  , wire("-33", Int(-33), "[D0 DF]")
  , wire("-128", Int(-128), "[D0 80]")
  , wire("-129", Int(-129), "[D1 FF 7F]")
  , wire("-32768", Int(-32768), "[D1 80 00]")
  , wire("-32769", Int(-32769), "[D2 FF FF 7F FF]")
  , wire("-2^31", Int(-2147483648), "[D2 80 00 00 00]")
  , wire("-2^31-1", Int(-2147483649), "[D3 FF FF FF FF 7F FF FF FF]")
  , wire("-2^63", Int(0 - big(63)), "[D3 80 00 00 00 00 00 00 00]")
  , wire("-2^63-1 rejected", Int(0 - big(63) - 1), "ERR integer -9223372036854775809 is outside the msgpack range [-2^63, 2^64-1]")
  // strings
  , wire("str empty", Str(""), "[A0]")
  , wire("str abc", Str("abc"), "[A3 61 62 63]")
  , expect("str 31", packed-prefix(Str("a".repeat(31)), 2), "[BF 61]")
  , expect("str 32", packed-prefix(Str("a".repeat(32)), 3), "[D9 20 61]")
  , expect("str 255", packed-prefix(Str("a".repeat(255)), 3), "[D9 FF 61]")
  , expect("str 256", packed-prefix(Str("a".repeat(256)), 4), "[DA 01 00 61]")
  , expect("str 65536", packed-prefix(Str("a".repeat(65536)), 6), "[DB 00 01 00 00 61]")
  , wire("str utf8", Str("héllo €"), "[AA 68 C3 A9 6C 6C 6F 20 E2 82 AC]")
  // binary
  , wire("bin empty", Bin(hx([])), "[C4 00]")
  , wire("bin 3", Bin(hx([1,2,3])), "[C4 03 01 02 03]")
  , expect("bin 256", packed-prefix(Bin(hx(list(1, 256, fn(_) 7))), 4), "[C5 01 00 07]")
  // floats
  , wire("f64", F64(1.5), "[CB 3F F8 00 00 00 00 00 00]")
  , expect("f32 decode", unpacked(hx([0xCA, 0x3F, 0xC0, 0, 0])), "1.5f")
  , expect("f32 repack", repack(hx([0xCA, 0x3F, 0xC0, 0, 0])), "[CA 3F C0 00 00]")
  // containers
  , wire("array empty", Arr([]), "[90]")
  , wire("array 1 2 3", Arr([Int(1), Int(2), Int(3)]), "[93 01 02 03]")
  , expect("array 16", packed-prefix(Arr(list(1, 16, fn(_) Null)), 4), "[DC 00 10 C0]")
  , wire("map empty", Mapx([]), "[80]")
  , wire("map a:1", Mapx([(Str("a"), Int(1))]), "[81 A1 61 01]")
  , expect("map 16", packed-prefix(Mapx(list(1, 16, fn(i) (Int(i), Null))), 5), "[DE 00 10 01 C0]")
  , wire("map duplicate keys rejected", Mapx([(Str("a"), Int(1)), (Str("a"), Int(2))]), "ERR duplicate map key \"a\"")
  // ext
  , wire("fixext1", Ext(1, hx([9])), "[D4 01 09]")
  , wire("fixext2", Ext(5, hx([1,2])), "[D5 05 01 02]")
  , wire("fixext16", Ext(-1, hx(list(1, 16, fn(_) 0))), "[D8 FF 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00 00]")
  , wire("ext 3", Ext(7, hx([1,2,3])), "[C7 03 07 01 02 03]")
  , wire("ext tag range", Ext(128, hx([])), "ERR ext type 128 is outside [-128, 127]")
  // round trips
  , round-trips("rt int boundaries", Arr([0, 127, 128, 255, 256, 65535, 65536, 4294967295, 4294967296, big(63) - 1, big(63), big(64) - 1,
                                          -1, -32, -33, -128, -129, -32768, -32769, -2147483648, -2147483649, 0 - big(63)].list/map(Int)))
  , round-trips("rt nested", Mapx([(Str("k"), Arr([Null, Bool(True), F64(-0.25), Str("x"), Bin(hx([1])), Ext(3, hx([4]))])), (Int(5), Mapx([]))]))
  ]

fun error-tests() : div list<string>
  trace-info("error-tests")

  [ expect("empty input", unpacked(hx([])), "ERR malformed msgpack: unexpected end of input at $")
  , expect("truncated array", unpacked(hx([0x92, 0x01])), "ERR malformed msgpack: unexpected end of input at $")
  , expect("truncated str", unpacked(hx([0xA3, 0x61])), "ERR malformed msgpack: unexpected end of input at $")
  , expect("trailing bytes", unpacked(hx([0x01, 0x02])), "ERR malformed msgpack: trailing bytes after the msgpack value at $")
  , expect("reserved byte 0xc1", unpacked(hx([0xC1])), "ERR malformed msgpack: invalid msgpack data (or nested deeper than 32 levels) at $")
  , expect("invalid utf8", unpacked(hx([0xA1, 0xFF])), "ERR malformed msgpack: string is not valid UTF-8 at $")
  , expect("overlong utf8", unpacked(hx([0xA2, 0xC0, 0x80])), "ERR malformed msgpack: string is not valid UTF-8 at $")
  , expect("surrogate utf8", unpacked(hx([0xA3, 0xED, 0xA0, 0x80])), "ERR malformed msgpack: string is not valid UTF-8 at $")
  , expect("invalid utf8 nested", unpacked(hx([0x91, 0xA1, 0xFF])), "ERR malformed msgpack: string is not valid UTF-8 at $")
  , expect("duplicate keys on the wire", unpacked(hx([0x82, 0xA1, 0x61, 0x01, 0xA1, 0x61, 0x02])), "ERR malformed msgpack: duplicate map key \"a\" at $")
  , expect("non-string duplicate keys are not checked", unpacked(hx([0x82, 0x01, 0x01, 0x01, 0x02])), "{1: 1, 1: 2}")
  , expect("depth 30 ok", nested(30), "ok")
  , expect("depth 100 is an error, not a crash", nested(100), "error")
  ]

// ---- codecs -----------------------------------------------------------------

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

struct note
  nid  : int
  body : maybe<string>

val note-codec : codec<note> =
  record(Note)
    .field("id", int, nid)
    .optional("text", string, body)
    .finish

type shape
  Circle(radius : float64)
  Rect(w : float64, h : float64)
  Dot

fun shape-match(circle, rect, dot, s : shape) : value
  match s
    Circle(r) -> circle(r)
    Rect(w, h) -> rect(w, h)
    Dot -> dot()

val shape-codec : codec<shape> =
  custom(shape-match)
    .variant("Circle", Circle, float64)
    .variant("Rect", Rect, float64, float64)
    .variant("Dot", Dot)
    .finish

type tree
  Leaf
  Node(left : tree, v : int, right : tree)

fun tree-match(leaf, node, t : tree) : value
  match t
    Leaf -> leaf()
    Node(l, v, r) -> node(l, v, r)

fun tree-codec() : div codec<tree>
  custom(tree-match)
    .variant("Leaf", Leaf)
    .variant("Node", Node, recursive(tree-codec), int, recursive(tree-codec))
    .finish

fun tree-sum(t : tree) : int
  match t
    Leaf -> 0
    Node(l, v, r) -> tree-sum(l) + v + tree-sum(r)

fun enc-hex(c : codec<a>, x : a) : string
  match c.encode(x)
    Left(e) -> "ERR " ++ e.show
    Right(b) -> b.show

fun dec-via(c : codec<a>, v : value, f : (a) -> string) : string
  match decode-value(v, c)
    Left(e) -> "ERR " ++ e.show
    Right(x) -> f(x)

fun round-trip-via(c : codec<a>, x : a, f : (a) -> string) : string
  match c.encode(x)
    Left(e) -> "ERR " ++ e.show
    Right(b) -> match decode(b, c)
      Left(e) -> "ERR " ++ e.show
      Right(y) -> f(y)

fun decode-person(b : bytes) : string
  match decode(b, person-codec)
    Right(p) -> show-person(p)
    Left(e) -> e.show

fun show-person(p : person) : string
  p.name ++ "/" ++ p.age.show ++ "/" ++ p.tags.join(",")

fun show-shape(s : shape) : string
  match s
    Circle(r) -> "Circle " ++ r.show
    Rect(w, h) -> "Rect " ++ w.show ++ " " ++ h.show
    Dot -> "Dot"

fun show-note(n : note) : string
  n.nid.show ++ "/" ++ n.body.default("-")

fun show-list(xs : list<int>) : string
  xs.list/map(show).join(",")

val bob = Person("bob", 3.int32, ["a"])

fun ints(xs : list<int>) : list<value>
  xs.list/map(Int)

fun codec-tests() : div list<string>
  trace-info("codec-tests")
  [ // primitives
    expect("int32 bytes", enc-hex(int32, 300.int32), "[CD 01 2C]")
  , expect("string list", enc-hex(list(string), ["a", "b"]), "[92 A1 61 A1 62]")
  , expect("maybe nothing", enc-hex(maybe(int), Nothing), "[C0]")
  , expect("maybe just", enc-hex(maybe(int), Just(5)), "[05]")
  , expect("pair", enc-hex(pair(int, string), (1, "x")), "[92 01 A1 78]")
  , expect("triple", enc-hex(triple(int, int, int), (1, 2, 3)), "[93 01 02 03]")
  , expect("either left", enc-hex(either(int, string), Left(1)), "[92 A4 4C 65 66 74 01]")
  , expect("either right", enc-hex(either(int, string), Right("x")), "[92 A5 52 69 67 68 74 A1 78]")
  , expect("versioned", enc-hex(versioned(2, int), 5), "[92 02 05]")
  , expect("dict", enc-hex(dict(int), [("a", 1)]), "[81 A1 61 01]")
  , expect("ext", enc-hex(ext(5), hx([1, 2])), "[D5 05 01 02]")
  , expect("map adapter", enc-hex(string.map(fn(s) s.count, fn(n) "a".repeat(n)), 3), "[A3 61 61 61]")
  , expect("uint8 ok", dec-via(uint8, Int(255), fn(i) i.show), "255")
  , expect("uint8 too big", dec-via(uint8, Int(256), fn(i) i.show), "ERR integer 256 is outside [0, 255] at $")
  , expect("uint64 max", dec-via(uint64, Int(big(64) - 1), fn(i) i.show), "18446744073709551615")
  , expect("float64 accepts int", dec-via(float64, Int(2), fn(f) f.show), "2")
  , expect("bool mismatch", dec-via(bool, Str("x"), fn(b) b.show), "ERR expected boolean but got string at $")
  , expect("vector round trip", round-trip-via(vector(int), [1, 2, 3].vector, fn(v) show-list(v.list)), "1,2,3")
  , expect("map-try rejects", dec-via(int.map-try(fn(i) if i > 0 then Just(i) else Nothing, fn(i) i), Int(-1), fn(i) i.show), "ERR value rejected by conversion at $")
  , expect("map-result message", dec-via(int.map-result(fn(i) if i > 0 then Right(i) else Left("must be positive"), fn(i) i), Int(-1), fn(i) i.show), "ERR must be positive at $")
  , expect("dynamic passes values through", enc-hex(dynamic, Str("x")), "[A1 78]")
    // records
  , expect("record bytes", enc-hex(person-codec, bob),
           "[83 A4 6E 61 6D 65 A3 62 6F 62 A3 61 67 65 03 A4 74 61 67 73 91 A1 61]")
  , expect("record round trip", round-trip-via(person-codec, bob, show-person), "bob/3/a")
  , expect("record ignores unknown keys",
           dec-via(person-codec, Mapx([(Str("zzz"), Null), (Str("name"), Str("al")), (Str("age"), Int(1)), (Str("tags"), Arr([]))]), show-person), "al/1/")
  , expect("record key order is irrelevant",
           dec-via(person-codec, Mapx([(Str("tags"), Arr([])), (Str("age"), Int(1)), (Str("name"), Str("al"))]), show-person), "al/1/")
  , expect("missing field", dec-via(person-codec, Mapx([(Str("name"), Str("x")), (Str("tags"), Arr([]))]), show-person),
           "ERR missing field \"age\" at $")
  , expect("wrong type path", dec-via(person-codec, Mapx([(Str("name"), Str("x")), (Str("age"), Str("old")), (Str("tags"), Arr([]))]), show-person),
           "ERR expected integer but got string at $.age")
  , expect("list index path", dec-via(person-codec, Mapx([(Str("name"), Str("x")), (Str("age"), Int(1)), (Str("tags"), Arr([Str("a"), Int(3)]))]), show-person),
           "ERR expected string but got integer at $.tags[1]")
  , expect("int32 range path", dec-via(person-codec, Mapx([(Str("name"), Str("x")), (Str("age"), Int(3000000000)), (Str("tags"), Arr([]))]), show-person),
           "ERR integer 3000000000 is outside [-2147483648, 2147483647] at $.age")
  , expect("not a map", dec-via(person-codec, Arr([]), show-person), "ERR expected map but got array at $")
  , expect("non-string key", dec-via(person-codec, Mapx([(Int(1), Null)]), show-person), "ERR expected string key but got integer at $")
  , expect("nested record path", dec-via(list(person-codec), Arr([Mapx([(Str("name"), Str("x")), (Str("age"), Int(1)), (Str("tags"), Arr([Bool(True)]))])]), fn(ps) "ok"),
           "ERR expected string but got boolean at $[0].tags[0]")
  , expect("optional omitted", enc-hex(note-codec, Note(1, Nothing)), "[81 A2 69 64 01]")
  , expect("optional present", round-trip-via(note-codec, Note(1, Just("hi")), show-note), "1/hi")
  , expect("optional nil", dec-via(note-codec, Mapx([(Str("id"), Int(2)), (Str("text"), Null)]), show-note), "2/-")
  , expect("optional absent", dec-via(note-codec, Mapx([(Str("id"), Int(2))]), show-note), "2/-")
  , expect("dict duplicate keys", dec-via(dict(int), Mapx([(Str("a"), Int(1)), (Str("a"), Int(2))]), fn(kvs) "ok"), "ERR duplicate key \"a\" at $")
    // custom types
  , expect("custom circle bytes", enc-hex(shape-codec, Circle(1.5)), "[92 A6 43 69 72 63 6C 65 CB 3F F8 00 00 00 00 00 00]")
  , expect("custom dot bytes", enc-hex(shape-codec, Dot), "[91 A3 44 6F 74]")
  , expect("custom rect round trip", round-trip-via(shape-codec, Rect(2.0, 3.5), show-shape), "Rect 2 3.5")
  , expect("custom dot round trip", round-trip-via(shape-codec, Dot, show-shape), "Dot")
  , expect("unknown variant", dec-via(shape-codec, Arr([Str("Hex")]), show-shape), "ERR unknown variant \"Hex\" at $")
  , expect("wrong arity", dec-via(shape-codec, Arr([Str("Circle")]), show-shape), "ERR expected 1 elements but got 0 at $")
  , expect("variant field path", dec-via(shape-codec, Arr([Str("Rect"), F64(1.0), Str("x")]), show-shape), "ERR expected float but got string at $[2]")
  , expect("custom not array", dec-via(shape-codec, Str("Dot"), show-shape), "ERR expected array but got string at $")
    // recursion
  , expect("tree round trip",
           round-trip-via(tree-codec(), Node(Node(Leaf, 1, Leaf), 2, Node(Leaf, 3, Leaf)), fn(t) tree-sum(t).show), "6")
  , expect("tree error path",
           dec-via(tree-codec(), Arr([Str("Node"), Arr([Str("Leaf")]), Int(1), Arr([Str("Node"), Arr([Str("Leaf")]), Str("x"), Arr([Str("Leaf")])])]), fn(t) "ok"),
           "ERR expected integer but got string at $[3][2]")
    // versioning
  , expect("version mismatch", dec-via(versioned(2, int), Arr([Int(1), Int(5)]), fn(i) i.show), "ERR unsupported version 1 (expected 2) at $")
  , expect("version ok", dec-via(versioned(2, int), Arr([Int(2), Int(5)]), fn(i) i.show), "5")
    // end to end through bytes
  , expect("decode from bytes", decode-person(hx([0x83, 0xA4, 0x6E, 0x61, 0x6D, 0x65, 0xA1, 0x78, 0xA3, 0x61, 0x67, 0x65, 0x07, 0xA4, 0x74, 0x61, 0x67, 0x73, 0x90])), "x/7/")
  , expect("python-encoded (reordered keys, extra field)", decode-person(hx([0x84, 0xA4, 0x74, 0x61, 0x67, 0x73, 0x92, 0xA1, 0x78, 0xA1, 0x79, 0xA3, 0x61, 0x67, 0x65, 0x29, 0xA4, 0x6E, 0x61, 0x6D, 0x65, 0xA4, 0x7A, 0x6F, 0xC3, 0xAB, 0xA5, 0x65, 0x78, 0x74, 0x72, 0x61, 0xCB, 0x3F, 0xF8, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00])), "zoë/41/x,y")
  , expect("decode garbage", decode-person(hx([0xC1])), "malformed msgpack: invalid msgpack data (or nested deeper than 32 levels) at $")
  ]

pub fun main()
  val failures = (wire-tests() ++ error-tests() ++ codec-tests()).filter(fn(s) s != "")
  failures.foreach(fn(s) println(s))
  if failures.is-nil then println("all tests passed")
  else
    println(failures.length.show ++ " test(s) failed")
    throw("test failures")
