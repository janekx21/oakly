/* MessagePack for Koka, backed by msgpack-c.

   Two layers live in this module:

   1. The wire layer: a dynamic `:value` type with `pack` / `unpack`.
   2. The codec layer: a `:codec<a>` describes how to encode _and_ decode an
      `:a`, so the two directions cannot drift apart. Codecs are composed from
      small ones, in the style of elm-serialize:

      ```
      struct person
        name : string
        age  : int32
        tags : list<string>

      val person-codec : codec<person> =
        record(Person)
          .field("name", string, name)
          .field("age",  int32,  age)
          .field("tags", list(string), tags)
          .finish
      ```

      `record3` fixes the arity; a missing or extra `.field` is a type error at
      `.finish`. Records are encoded as maps with string keys.

   Encodings used by the codec layer:

   - records             map with string keys (field order preserved)
   - custom types        array `["Variant", field1, field2, ..]`
   - maybe               `nil` or the value
   - either              `["Left", x]` / `["Right", y]`
   - pair / triple       array of 2 / 3 elements
   - versioned(n, c)     array `[n, payload]`
*/
module msgpack

import std/core/undiv
import std/core/unsafe
import std/num/int32
import std/num/int64
import std/num/float64

extern import
  c file "msgpack-inline.c"
  // js file "msgpack.min.esm.mjs"
  js file "msgpack-inline.js"

// ---------------------------------------------------------------------------
// Wire values
// ---------------------------------------------------------------------------

// A dynamically typed MessagePack value.
//
// `Int` holds any integer in the msgpack range [-2^63, 2^64-1] (Koka has no
// uint64, so a bigint is used; the range is checked when packing).
// Mapxs keep their wire order. Keys that are strings must be unique.
pub type value
  Null
  Bool(b: bool)
  Int(i: int)
  F32(f: float32)
  F64(f: float64)
  Str(s: string)
  Bin(b: bytes)
  Arr(xs: list<value>)
  Mapx(kvs: list<(value,value)>)
  Ext(tag: int, data: bytes)       // tag must be in [-128, 127]

// Why a `:value` cannot be packed
pub type pack-error
  Int-out-of-range(i: int)
  Ext-tag-out-of-range(tag: int)
  Duplicate-map-key(key: string)

// One step of the path to the offending part of a decoded value
pub type segment
  Key(name: string)
  Index(i: int)

// What went wrong while decoding
pub type problem
  Type-mismatch(expected: string, got: string)
  Missing-field(name: string)
  Out-of-range(lo: int, hi: int, got: int)
  Unknown-variant(tag: string)
  Wrong-length(expected: int, got: int)
  Duplicate-key(key: string)
  Bad-version(expected: int, got: int)
  Malformed(msg: string)               // not valid msgpack (from msgpack-c)
  Invalid(msg: string)                 // rejected by a user supplied conversion

// A decoding failure together with the path where it happened, outermost first.
pub struct decode-error
  problem : problem
  path    : list<segment>

// ---------------------------------------------------------------------------
// C primitives (see msgpack-inline.c)
// ---------------------------------------------------------------------------

alias mp-io = <ndet>

extern packer-new() : mp-io intptr_t
  c "kk_mp_packer_new"
  js "kk_mp_packer_new"

extern packer-finish(p : intptr_t) : mp-io bytes
  c "kk_mp_packer_finish"
  js "kk_mp_packer_finish"

extern pack-nil(p : intptr_t) : mp-io ()
  c "kk_mp_pack_nil"
  js "kk_mp_pack_nil"

extern pack-bool(p : intptr_t, b : bool) : mp-io ()
  c "kk_mp_pack_bool"
  js "kk_mp_pack_bool"

extern pack-int64(p : intptr_t, i : int64) : mp-io ()
  c "kk_mp_pack_int64"
  js "kk_mp_pack_int64"

extern pack-uint64-high(p : intptr_t, x : int64) : mp-io ()
  c "kk_mp_pack_uint64_high"
  js "kk_mp_pack_uint64_high"

extern pack-f32(p : intptr_t, f : float32) : mp-io ()
  c "kk_mp_pack_f32"
  js "kk_mp_pack_f32"

extern pack-f64(p : intptr_t, f : float64) : mp-io ()
  c "kk_mp_pack_f64"
  js "kk_mp_pack_f64"

extern pack-str(p : intptr_t, ^s : string) : mp-io ()
  c "kk_mp_pack_str"
  js "kk_mp_pack_str"

extern pack-bin(p : intptr_t, ^b : bytes) : mp-io ()
  c "kk_mp_pack_bin"
  js "kk_mp_pack_bin"

extern pack-array(p : intptr_t, n : ssize_t) : mp-io ()
  c "kk_mp_pack_array"
  js "kk_mp_pack_array"

extern pack-map(p : intptr_t, n : ssize_t) : mp-io ()
  c "kk_mp_pack_map"
  js "kk_mp_pack_map"

extern pack-ext(p : intptr_t, tag : int32, ^data : bytes) : mp-io ()
  c "kk_mp_pack_ext"
  js "kk_mp_pack_ext"

extern unpack-open(^b : bytes) : mp-io intptr_t
  c "kk_mp_unpack_open"
  js "kk_mp_unpack_open"

extern unpack-status(h : intptr_t) : mp-io int32
  c "kk_mp_unpack_status"
  js "kk_mp_unpack_status"

extern unpack-root(h : intptr_t) : mp-io intptr_t
  c "kk_mp_unpack_root"
  js "kk_mp_unpack_root"

extern unpack-free(h : intptr_t) : mp-io ()
  c "kk_mp_unpack_free"
  js "kk_mp_unpack_free"

extern obj-kind(o : intptr_t) : mp-io int32
  c "kk_mp_obj_kind"
  js "kk_mp_obj_kind"

extern obj-bool(o : intptr_t) : mp-io bool
  c "kk_mp_obj_bool"
  js "kk_mp_obj_bool"

extern obj-i64(o : intptr_t) : mp-io int64
  c "kk_mp_obj_i64"
  js "kk_mp_obj_i64"

extern obj-f64(o : intptr_t) : mp-io float64
  c "kk_mp_obj_f64"
  js "kk_mp_obj_f64"

extern obj-f32(o : intptr_t) : mp-io float32
  c "kk_mp_obj_f32"
  js "kk_mp_obj_f32"

extern obj-str(o : intptr_t) : mp-io string
  c "kk_mp_obj_str"
  js "kk_mp_obj_str"

extern obj-bin(o : intptr_t) : mp-io bytes
  c "kk_mp_obj_bin"
  js "kk_mp_obj_bin"

extern obj-arr-len(o : intptr_t) : mp-io ssize_t
  c "kk_mp_obj_arr_len"
  js "kk_mp_obj_arr_len"

extern obj-arr-at(o : intptr_t, i : ssize_t) : mp-io intptr_t
  c "kk_mp_obj_arr_at"
  js "kk_mp_obj_arr_at"

extern obj-map-len(o : intptr_t) : mp-io ssize_t
  c "kk_mp_obj_map_len"
  js "kk_mp_obj_map_len"

extern obj-map-key(o : intptr_t, i : ssize_t) : mp-io intptr_t
  c "kk_mp_obj_map_key"
  js "kk_mp_obj_map_key"

extern obj-map-val(o : intptr_t, i : ssize_t) : mp-io intptr_t
  c "kk_mp_obj_map_val"
  js "kk_mp_obj_map_val"

extern obj-ext-tag(o : intptr_t) : mp-io int32
  c "kk_mp_obj_ext_tag"
  js "kk_mp_obj_ext_tag"

extern obj-ext-data(o : intptr_t) : mp-io bytes
  c "kk_mp_obj_ext_data"
  js "kk_mp_obj_ext_data"

extern f32-to-f64(f : float32) : float64
  c inline "(double)#1"
  js inline "#1"

extern f64-to-f32(f : float64) : float32
  c inline "(float)#1"
  js inline "#1"

// ---------------------------------------------------------------------------
// Small helpers
// ---------------------------------------------------------------------------

val mp-min-int = -9223372036854775808        // -2^63
val mp-max-i64 = 9223372036854775807       // 2^63 - 1
val mp-two63 = 9223372036854775808           // 2^63
val mp-two64 = 18446744073709551616          // 2^64
val mp-max-int = 18446744073709551615        // 2^64 - 1

fun merge-str(xs : list<string>, ys : list<string>, acc : list<string>) : list<string>
  match xs
    Nil -> reverse-append(acc, ys)
    Cons(x, xx) -> match ys
      Nil -> reverse-append(acc, xs)
      Cons(y, yy) ->
        if x <= y then merge-str(xx, ys, Cons(x, acc))
                  else merge-str(xs, yy, Cons(y, acc))

fun sort-strs(xs : list<string>, n : int) : div list<string>
  if n <= 1 then xs else
    val half = n / 2
    val (l, r) = xs.split(half)
    merge-str(sort-strs(l, half), sort-strs(r, n - half), Nil)

fun first-dup(xs : list<string>) : maybe<string>
  match xs
    Nil -> Nothing
    Cons(x, rest) -> match rest
      Nil -> Nothing
      Cons(y, _) -> if x == y then Just(x) else first-dup(rest)

// The first key that occurs more than once, if any.
fun dup-key(keys : list<string>) : maybe<string>
  match keys
    Nil -> Nothing
    Cons(_, Nil) -> Nothing
    _ -> pretend-no-div fn() first-dup(sort-strs(keys, keys.length))

fun kind-name(v : value) : string
  match v
    Null -> "nil"
    Bool -> "boolean"
    Int -> "integer"
    F32 -> "float"
    F64 -> "float"
    Str -> "string"
    Bin -> "binary"
    Arr -> "array"
    Mapx -> "map"
    Ext -> "ext"

// ---------------------------------------------------------------------------
// Packing
// ---------------------------------------------------------------------------

// Validate everything that could make packing fail, so that the packer
// itself can never fail half way (and leak).
fun check-value(v : value) : div maybe<pack-error>
  match v
    Int(i) -> if i < mp-min-int || i > mp-max-int then Just(Int-out-of-range(i)) else Nothing
    Ext(tag, _) -> if tag < -128 || tag > 127 then Just(Ext-tag-out-of-range(tag)) else Nothing
    Arr(xs) -> check-list(xs)
    Mapx(kvs) ->
      match dup-key(str-keys(kvs))
        Just(k) -> Just(Duplicate-map-key(k))
        Nothing -> check-pairs(kvs)
    _ -> Nothing

// The keys of a map that are strings
fun str-keys(kvs : list<(value,value)>) : list<string>
  match kvs
    Nil -> Nil
    Cons((k, _), rest) -> match k
      Str(s) -> Cons(s, str-keys(rest))
      _ -> str-keys(rest)

fun check-list(xs : list<value>) : div maybe<pack-error>
  match xs
    Nil -> Nothing
    Cons(x, rest) -> match check-value(x)
      Nothing -> check-list(rest)
      err -> err

fun check-pairs(kvs : list<(value,value)>) : div maybe<pack-error>
  match kvs
    Nil -> Nothing
    Cons((k, v), rest) -> match check-value(k)
      Nothing -> match check-value(v)
        Nothing -> check-pairs(rest)
        err -> err
      err -> err

fun pack-int(p : intptr_t, i : int) : mp-io ()
  if i <= mp-max-i64 then pack-int64(p, i.int64)
  else pack-uint64-high(p, (i - mp-two63).int64)

fun pack-value(p : intptr_t, v : value) : <ndet,div> ()
  match v
    Null -> pack-nil(p)
    Bool(b) -> pack-bool(p, b)
    Int(i) -> pack-int(p, i)
    F32(f) -> pack-f32(p, f)
    F64(f) -> pack-f64(p, f)
    Str(s) -> pack-str(p, s)
    Bin(b) -> pack-bin(p, b)
    Arr(xs) ->
      pack-array(p, xs.length.ssize_t)
      xs.foreach(fn(x) pack-value(p, x))
    Mapx(kvs) ->
      pack-map(p, kvs.length.ssize_t)
      kvs.foreach(fn(kv) { pack-value(p, kv.fst); pack-value(p, kv.snd) })
    Ext(tag, data) -> pack-ext(p, tag.int32, data)

fun pack-unchecked(v : value) : <div> bytes
  pretend-no-ndet fn()
    val p = packer-new()
    pack-value(p, v)
    packer-finish(p)

// Serialize a `:value`. Fails if an integer is outside [-2^63, 2^64-1],
// an ext tag is outside [-128,127] or a map has duplicate string keys.
pub fun pack(v : value) : either<pack-error,bytes>
  pretend-no-div fn()
    match check-value(v)
      Just(err) -> Left(err)
      Nothing ->
        Right(pack-unchecked(v))

// ---------------------------------------------------------------------------
// Unpacking
// ---------------------------------------------------------------------------

// Elements are collected from the last to the first so the lists are built
// without reversing. (A plain recursion on the index also keeps the
// optimizer from specializing a lambda that calls back into obj-to-value.)
fun arr-values(o : intptr_t, i : int, acc : list<value>) : <ndet,div> list<value>
  if i < 0 then acc
  else arr-values(o, i - 1, Cons(obj-to-value(obj-arr-at(o, i.ssize_t)), acc))

fun map-pairs(o : intptr_t, i : int, acc : list<(value,value)>) : <ndet,div> list<(value,value)>
  if i < 0 then acc
  else
    val k = obj-to-value(obj-map-key(o, i.ssize_t))
    val v = obj-to-value(obj-map-val(o, i.ssize_t))
    map-pairs(o, i - 1, Cons((k, v), acc))

fun obj-to-value(o : intptr_t) : <ndet,div> value
  val k = obj-kind(o).int
  if k == 0 then Null
  elif k == 1 then Bool(obj-bool(o))
  elif k == 2 then
    val bits = obj-i64(o)
    Int(if bits >= 0.int64 then bits.int else bits.int + mp-two64)
  elif k == 3 then Int(obj-i64(o).int)
  elif k == 4 then F32(obj-f32(o))
  elif k == 5 then F64(obj-f64(o))
  elif k == 6 then Str(obj-str(o))
  elif k == 7 then Bin(obj-bin(o))
  elif k == 8 then
    Arr(arr-values(o, obj-arr-len(o).int - 1, Nil))
  elif k == 9 then
    Mapx(map-pairs(o, obj-map-len(o).int - 1, Nil))
  elif k == 10 then Ext(obj-ext-tag(o).int, obj-ext-data(o))
  else Null

fun malformed(msg : string) : decode-error
  Decode-error(Malformed(msg), [])

fun status-message(st : int) : string
  if st == 1 then "trailing bytes after the msgpack value"
  elif st == 2 then "unexpected end of input"
  elif st == 3 then "invalid msgpack data (or nested deeper than 32 levels)"
  elif st == 4 then "out of memory"
  elif st == 5 then "string is not valid UTF-8"
  else "unknown error"

// Parse exactly one msgpack value from `bs`. Trailing bytes, truncated input,
// invalid UTF-8 in strings and duplicate string keys in maps are errors.
pub fun unpack(bs : bytes) : either<decode-error,value>
  pretend-no-div fn()
    val r = pretend-no-ndet fn()
      val h = unpack-open(bs)
      val st = unpack-status(h).int
      // trace-any("unpack status", st)
      if st != 0 then
        unpack-free(h)
        Left(malformed(status-message(st)))
      else
        val v = obj-to-value(unpack-root(h))
        unpack-free(h)
        Right(v)
    match r
      Left(e) -> Left(e)
      Right(v) -> match check-value(v)
        Just(Duplicate-map-key(k)) -> Left(malformed("duplicate map key " ++ k.show))
        _ -> Right(v)

// ---------------------------------------------------------------------------
// Showing things
// ---------------------------------------------------------------------------

// Human readable rendering, e.g. `[300, "hi", nil, {"a": -1}]`
pub fun value/show(v : value) : string
  pretend-no-div fn() show-rec(v)

fun show-rec(v : value) : div string
  match v
    Null -> "nil"
    Bool(b) -> b.show
    Int(i) -> i.show
    F32(f) -> f32-to-f64(f).show ++ "f"
    F64(f) -> f.show
    Str(s) -> s.show
    Bin(b) -> "bin" ++ b.show
    Arr(xs) -> "[" ++ xs.list/map(fn(x) show-rec(x)).join(", ") ++ "]"
    Mapx(kvs) -> "{" ++ kvs.list/map(fn(kv) show-rec(kv.fst) ++ ": " ++ show-rec(kv.snd)).join(", ") ++ "}"
    Ext(tag, data) -> "ext(" ++ tag.show ++ ", " ++ data.show ++ ")"

pub fun pack-error/show(e : pack-error) : string
  match e
    Int-out-of-range(i) -> "integer " ++ i.show ++ " is outside the msgpack range [-2^63, 2^64-1]"
    Ext-tag-out-of-range(t) -> "ext type " ++ t.show ++ " is outside [-128, 127]"
    Duplicate-map-key(k) -> "duplicate map key " ++ k.show

pub fun problem/show(p : problem) : string
  match p
    Type-mismatch(e, g) -> "expected " ++ e ++ " but got " ++ g
    Missing-field(n) -> "missing field " ++ n.show
    Out-of-range(lo, hi, g) -> "integer " ++ g.show ++ " is outside [" ++ lo.show ++ ", " ++ hi.show ++ "]"
    Unknown-variant(t) -> "unknown variant " ++ t.show
    Wrong-length(e, g) -> "expected " ++ e.show ++ " elements but got " ++ g.show
    Duplicate-key(k) -> "duplicate key " ++ k.show
    Bad-version(e, g) -> "unsupported version " ++ g.show ++ " (expected " ++ e.show ++ ")"
    Malformed(m) -> "malformed msgpack: " ++ m
    Invalid(m) -> m

pub fun segment/show(s : segment) : string
  match s
    Key(n) -> "." ++ n
    Index(i) -> "[" ++ i.show ++ "]"

// `$.users[3].name`-style rendering of a path
pub fun path-string(path : list<segment>) : string
  "$" ++ path.list/map(fn(s) s.show).join("")

pub fun decode-error/show(e : decode-error) : string
  e.problem.show ++ " at " ++ e.path.path-string

// ---------------------------------------------------------------------------
// Codecs
// ---------------------------------------------------------------------------

// Decoding failures are raised with this effect. The path to the failure is
// filled in while the error travels outwards through the combinators.
pub effect decode
  ctl fail(e : decode-error) : a

// A codec knows how to turn an `:a` into a `:value` and back.
// Build your own with `Codec(enc, dec)` or, better, with `map`.
pub struct codec<a>
  enc : (a) -> value
  dec : (value) -> decode a

// Fail with a problem at the current position
pub fun bad(p : problem) : decode a
  fail(Decode-error(p, []))

// Fail with a type mismatch error
pub fun mismatch(expected : string, v : value) : decode a
  bad(Type-mismatch(expected, kind-name(v)))

// Run `action`, recording `seg` in the path of any failure inside it.
pub fun at(seg : segment, action : () -> <decode,decode|e> a) : <decode|e> a
  with ctl fail(err)
    fail(err(path = Cons(seg, err.path)))
  action()

// Decode a `:value` with a codec
pub fun decode-value(v : value, c : codec<a>) : either<decode-error,a>
  with handler
    return(x) Right(x)
    ctl fail(e) Left(e)
  (c.dec)(v)

// Encode a value with a codec to a `:value`
pub fun encode-value(c : codec<a>, x : a) : value
  (c.enc)(x)

// Encode to msgpack bytes.
pub fun encode(c : codec<a>, x : a) : either<pack-error,bytes>
  pack((c.enc)(x))

// Decode msgpack bytes.
pub fun decode(bs : bytes, ?codec : codec<a>) : either<decode-error,a>
  match unpack(bs)
    Left(e) -> Left(e)
    Right(v) -> decode-value(v, codec)

// Like `encode` but raises an exception on failure.
pub fun encode-exn( x : a, ?codec : codec<a>) : exn bytes
  match codec.encode(x)
    Left(e) -> throw(e.show)
    Right(b) -> b

// Like `decode` but raises an exception on failure.
pub fun decode-exn(bs : bytes, ?codec : codec<a>) : exn a
  match decode(bs, codec)
    Left(e) -> throw(e.show)
    Right(x) -> x

// ---- primitives -----------------------------------------------------------

// Passes `:value`s through unchanged; an escape hatch for dynamic parts.
pub val dynamic : codec<value> = Codec(fn(v) v, fn(v) v)

fun unit-dec(v : value) : decode ()
  match v
    Null -> ()
    _ -> mismatch("nil", v)

pub val unit : codec<()> = Codec(fn(_) Null, unit-dec)

fun bool-dec(v : value) : decode bool
  match v
    Bool(b) -> b
    _ -> mismatch("boolean", v)

pub val bool : codec<bool> = Codec(fn(b) Bool(b), bool-dec)

fun int-dec(v : value) : decode int
  match v
    Int(i) -> i
    _ -> mismatch("integer", v)

// Any integer that fits in msgpack: [-2^63, 2^64-1]
pub val int : codec<int> = Codec(fn(i) Int(i), int-dec)

// An integer restricted to `[lo, hi]` when decoding.
pub fun int-range(lo : int, hi : int) : codec<int>
  fun dec1(v : value) : decode int
    val i = int-dec(v)
    if i < lo || i > hi then bad(Out-of-range(lo, hi, i)) else i
  Codec(fn(i) Int(i), dec1)

pub val uint8  : codec<int> = int-range(0, 255)
pub val uint16 : codec<int> = int-range(0, 65535)
pub val uint32 : codec<int> = int-range(0, 4294967295)
pub val uint64 : codec<int> = int-range(0, mp-max-int)

fun int32-from(i : int) : int32
  i.int32

fun int32-to(x : int32) : int
  x.int

fun int64-from(i : int) : int64
  i.int64

fun int64-to(x : int64) : int
  x.int

pub val int32 : codec<int32> =
  val c = int-range(-2147483648, 2147483647)
  Codec(fn(x) Int(int32-to(x)), fn(v) int32-from((c.dec)(v)))

pub val int64 : codec<int64> =
  val c = int-range(mp-min-int, mp-max-i64)
  Codec(fn(x) Int(int64-to(x)), fn(v) int64-from((c.dec)(v)))

fun float64-dec(v : value) : decode float64
  match v
    F64(f) -> f
    F32(f) -> f32-to-f64(f)
    Int(i) -> i.float64          // many encoders write 1.0 as the integer 1
    _ -> mismatch("float", v)

// Encodes as float 64; decodes float 32, float 64 and integers.
pub val float64 : codec<float64> = Codec(fn(f) F64(f), float64-dec)

fun float32-dec(v : value) : decode float32
  match v
    F32(f) -> f
    F64(f) -> f64-to-f32(f)
    Int(i) -> f64-to-f32(i.float64)
    _ -> mismatch("float", v)

// Encodes as float 32; decodes float 32, float 64 and integers.
pub val float32 : codec<float32> = Codec(fn(f) F32(f), float32-dec)

fun string-dec(v : value) : decode string
  match v
    Str(s) -> s
    _ -> mismatch("string", v)

pub val string : codec<string> = Codec(fn(s) Str(s), string-dec)

fun bytes-dec(v : value) : decode bytes
  match v
    Bin(b) -> b
    _ -> mismatch("binary", v)

// Raw bytes, encoded as the msgpack `bin` family.
pub val bytes : codec<bytes> = Codec(fn(b) Bin(b), bytes-dec)

// Application specific extension type `tag` (in [-128,127]) holding raw bytes.
pub fun ext(tag : int) : codec<bytes>
  fun dec1(v : value) : decode bytes
    match v
      Ext(t, d) -> if t == tag then d else bad(Invalid("expected ext type " ++ tag.show ++ " but got " ++ t.show))
      _ -> mismatch("ext", v)
  Codec(fn(b) Ext(tag, b), dec1)

// ---- adapters -------------------------------------------------------------

// Turn a codec for `:a` into one for `:b` given a bijection (or embedding).
pub fun map(c : codec<a>, to : (a) -> b, from : (b) -> a) : codec<b>
  Codec(fn(x) (c.enc)(from(x)), fn(v) to((c.dec)(v)))

// Like `map`, but `to` may reject the decoded value.
pub fun map-try(c : codec<a>, to : (a) -> maybe<b>, from : (b) -> a) : codec<b>
  fun dec1(v : value) : decode _b
    match to((c.dec)(v))
      Just(y) -> y
      Nothing -> bad(Invalid("value rejected by conversion"))
  Codec(fn(x) (c.enc)(from(x)), dec1)

// Like `map-try`, with an error message.
pub fun map-result(c : codec<a>, to : (a) -> either<string,b>, from : (b) -> a) : codec<b>
  fun dec1(v : value) : decode _b
    match to((c.dec)(v))
      Right(y) -> y
      Left(msg) -> bad(Invalid(msg))
  Codec(fn(x) (c.enc)(from(x)), dec1)

// Recursive codecs: `fun tree() : codec<tree>` can refer to itself via `recursive(tree)`.
pub fun recursive(thunk : () -> div codec<a>) : codec<a>
  Codec(fn(x) pretend-no-div(fn() ((thunk()).enc)(x)),
        fn(v) pretend-no-div(fn() ((thunk()).dec)(v)))

// Wrap in `[version, payload]`; decoding fails on other versions.
pub fun versioned(version : int, c : codec<a>) : codec<a>
  fun dec1(v : value) : decode _a
    match v
      Arr([Int(n), payload]) ->
        if n != version then bad(Bad-version(version, n))
        else at(Index(1), fn() (c.dec)(payload))
      Arr(xs) -> bad(Wrong-length(2, xs.length))
      _ -> mismatch("array", v)
  Codec(fn(x) Arr([Int(version), (c.enc)(x)]), dec1)

// ---- containers -----------------------------------------------------------

pub fun list(c : codec<a>) : codec<list<a>>
  fun enc1(xs : list<_a>) : value
    Arr(list/map(xs, fn(x) (c.enc)(x)))
  fun dec1(v : value) : decode list<_a>
    match v
      Arr(xs) -> xs.map-indexed(fn(i, x) at(Index(i), fn() (c.dec)(x)))
      _ -> mismatch("array", v)
  Codec(enc1, dec1)

pub fun vector(c : codec<a>) : codec<vector<a>>
  val lc = list(c)
  Codec(fn(xs) (lc.enc)(xs.list), fn(v) (lc.dec)(v).vector)

// `nil` or the value. Note: `maybe<maybe<a>>` cannot round-trip `Just(Nothing)`.
pub fun maybe(c : codec<a>) : codec<maybe<a>>
  fun enc1(m : maybe<_a>) : value
    match m
      Nothing -> Null
      Just(x) -> (c.enc)(x)
  fun dec1(v : value) : decode maybe<_a>
    match v
      Null -> Nothing
      _ -> Just((c.dec)(v))
  Codec(enc1, dec1)

// `["Left", x]` or `["Right", y]`
pub fun either(cl : codec<a>, cr : codec<b>) : codec<either<a,b>>
  fun enc1(e : either<_a,_b>) : value
    match e
      Left(x) -> Arr([Str("Left"), (cl.enc)(x)])
      Right(y) -> Arr([Str("Right"), (cr.enc)(y)])
  fun dec1(v : value) : decode either<_a,_b>
    match v
      Arr([Str("Left"), x]) -> Left(at(Index(1), fn() (cl.dec)(x)))
      Arr([Str("Right"), y]) -> Right(at(Index(1), fn() (cr.dec)(y)))
      Arr([Str(t), _]) -> bad(Unknown-variant(t))
      Arr(xs) -> bad(Wrong-length(2, xs.length))
      _ -> mismatch("array", v)
  Codec(enc1, dec1)

// Array of two elements
pub fun pair(ca : codec<a>, cb : codec<b>) : codec<(a,b)>
  fun dec1(v : value) : decode (_a,_b)
    match v
      Arr([x, y]) -> (at(Index(0), fn() (ca.dec)(x)), at(Index(1), fn() (cb.dec)(y)))
      Arr(xs) -> bad(Wrong-length(2, xs.length))
      _ -> mismatch("array", v)
  Codec(fn(p) Arr([(ca.enc)(p.fst), (cb.enc)(p.snd)]), dec1)

// Array of three elements
pub fun triple(ca : codec<a>, cb : codec<b>, cc : codec<c>) : codec<(a,b,c)>
  fun dec1(v : value) : decode (_a,_b,_c)
    match v
      Arr([x, y, z]) -> (at(Index(0), fn() (ca.dec)(x)), at(Index(1), fn() (cb.dec)(y)), at(Index(2), fn() (cc.dec)(z)))
      Arr(xs) -> bad(Wrong-length(3, xs.length))
      _ -> mismatch("array", v)
  Codec(fn(t) match t { (x, y, z) -> Arr([(ca.enc)(x), (cb.enc)(y), (cc.enc)(z)]) }, dec1)

// Convert the entries of a decoded map to string-keyed pairs, rejecting
// non-string and duplicate keys.
fun string-keys(kvs : list<(value,value)>) : decode list<(string,value)>
  fun key(kv : (value,value)) : decode (string,value)
    match kv.fst
      Str(k) -> (k, kv.snd)
      k -> mismatch("string key", k)
  val ps = list/map(kvs, key)
  match dup-key(list/map(ps, fst))
    Just(k) -> bad(Duplicate-key(k))
    Nothing -> ps

// A map with string keys and homogeneous values, as an association list.
pub fun dict(c : codec<a>) : codec<list<(string,a)>>
  fun enc1(kvs : list<(string,_a)>) : value
    Mapx(list/map(kvs, fn(kv) (Str(kv.fst), (c.enc)(kv.snd))))
  fun dec1(v : value) : decode list<(string,_a)>
    match v
      Mapx(kvs) -> string-keys(kvs).list/map(fn(kv) (kv.fst, at(Key(kv.fst), fn() (c.dec)(kv.snd))))
      _ -> mismatch("map", v)
  Codec(enc1, dec1)

// ---------------------------------------------------------------------------
// Records
// ---------------------------------------------------------------------------

// Builder state for a record of type `:w`. The parameter `:c` is the curried
// constructor type that is still waiting for arguments, e.g. after
// `record3(Person).field(..)` it is `(b) -> ((c) -> person)`. `finish` only
// accepts `record-builder<w,w>`, i.e. a constructor that has all its fields.
pub struct record-builder<w,c>
  keys      : list<string>                                   // field names, last first
  build-enc : (w) -> list<(string,value)>
  build-dec : (list<(string,value)>) -> decode c

// Add a required field. `get` is typically the struct field accessor.
pub fun field(b : record-builder<w,(a) -> c>, name : string, cd : codec<a>, get : (w) -> a) : record-builder<w,c>
  fun enc1(x)
    list/append((b.build-enc)(x), [(name, (cd.enc)(get(x)))])
  fun dec1(kvs)
    val f = (b.build-dec)(kvs)
    match kvs.lookup(fn(k) k == name)
      Nothing -> bad(Missing-field(name))
      Just(v) -> f(at(Key(name), fn() (cd.dec)(v)))
  Record-builder(Cons(name, b.keys), enc1, dec1)

// Add an optional field: omitted when `Nothing`; absent or `nil` decodes to `Nothing`.
pub fun optional(b : record-builder<w,(maybe<a>) -> c>, name : string, cd : codec<a>, get : (w) -> maybe<a>) : record-builder<w,c>
  fun enc1(x)
    match get(x)
      Nothing -> (b.build-enc)(x)
      Just(y) -> list/append((b.build-enc)(x), [(name, (cd.enc)(y))])
  fun dec1(kvs)
    val f = (b.build-dec)(kvs)
    match kvs.lookup(fn(k) k == name)
      Nothing -> f(Nothing)
      Just(Null) -> f(Nothing)
      Just(v) -> f(Just(at(Key(name), fn() (cd.dec)(v))))
  Record-builder(Cons(name, b.keys), enc1, dec1)

// Finish a record: a map with string keys, in field order. Unknown keys are
// ignored when decoding. Duplicate field names make the codec fail.
pub fun record-builder/finish(b : record-builder<w,w>) : codec<w>
  val dup = dup-key(b.keys)
  fun enc1(x)
    Mapx(list/map((b.build-enc)(x), fn(kv) (Str(kv.fst), kv.snd)))
  fun dec1(v : value) : decode _w
    match dup
      Just(k) -> bad(Invalid("record has a duplicate field name " ++ k.show))
      Nothing -> match v
        Mapx(kvs) -> (b.build-dec)(string-keys(kvs))
        _ -> mismatch("map", v)
  Codec(enc1, dec1)

// ---------------------------------------------------------------------------
// Custom types
// ---------------------------------------------------------------------------

// Builder state for a custom (sum) type `:w`. `matcher` is the user's match
// function, partially applied to the variant encoders added so far; `:m` is
// the curried type of what is still missing.
//
//   fun shape-codec() : codec<shape>
//     custom2(fn(circle, rect, s) match s
//               Circle(r) -> circle(r)
//               Rect(w,h) -> rect(w, h))
//       .variant1("Circle", Circle, float64)
//       .variant2("Rect", Rect, float64, float64)
//       .finish
//
// Variants must be added in the order of the matcher's parameters.
pub struct custom-builder<w,m>
  matcher  : m
  variants : list<(string, (list<value>) -> decode w)>       // last first

// Finish a custom type: encoded as `["Variant", field1, ..]`.
pub fun custom-builder/finish(b : custom-builder<w,(w) -> value>) : codec<w>
  val table = b.variants.reverse
  val dup = dup-key(table.list/map(fst))
  fun dec1(v : value) : decode _w
    match dup
      Just(k) -> bad(Invalid("custom type has a duplicate variant name " ++ k.show))
      Nothing -> match v
        Arr(Cons(Str(tag), args)) -> match table.lookup(fn(n) n == tag)
          Just(vdec) -> vdec(args)
          Nothing -> bad(Unknown-variant(tag))
        Arr(_) -> bad(Invalid("expected an array starting with a variant name"))
        _ -> mismatch("array", v)
  Codec(b.matcher, dec1)

// BEGIN GENERATED (tools/gen_arity.py)
// ---- records: arity entry points ------------------------------------------
// Record with 1 field: `record1(Ctor).field(..)...finish`
pub fun r-1/record(ctor: (a1) -> w) : record-builder<w,(a1) -> w>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) ctor(a1))

// Record with 2 fields: `r-2/record(Ctor).field(..)...finish`
pub fun r-2/record(ctor: (a1, a2) -> w) : record-builder<w,(a1) -> ((a2) -> w)>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) fn(a2) ctor(a1, a2))

// Record with 3 fields: `r-3/record(Ctor).field(..)...finish`
pub fun r-3/record(ctor: (a1, a2, a3) -> w) : record-builder<w,(a1) -> ((a2) -> ((a3) -> w))>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) fn(a2) fn(a3) ctor(a1, a2, a3))

// Record with 4 fields: `r-4/record(Ctor).field(..)...finish`
pub fun r-4/record(ctor: (a1, a2, a3, a4) -> w) : record-builder<w,(a1) -> ((a2) -> ((a3) -> ((a4) -> w)))>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) fn(a2) fn(a3) fn(a4) ctor(a1, a2, a3, a4))

// Record with 5 fields: `r-5/record(Ctor).field(..)...finish`
pub fun r-5/record(ctor: (a1, a2, a3, a4, a5) -> w) : record-builder<w,(a1) -> ((a2) -> ((a3) -> ((a4) -> ((a5) -> w))))>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) fn(a2) fn(a3) fn(a4) fn(a5) ctor(a1, a2, a3, a4, a5))

// Record with 6 fields: `r-6/record(Ctor).field(..)...finish`
pub fun r-6/record(ctor: (a1, a2, a3, a4, a5, a6) -> w) : record-builder<w,(a1) -> ((a2) -> ((a3) -> ((a4) -> ((a5) -> ((a6) -> w)))))>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) fn(a2) fn(a3) fn(a4) fn(a5) fn(a6) ctor(a1, a2, a3, a4, a5, a6))

// Record with 7 fields: `r-7/record(Ctor).field(..)...finish`
pub fun r-7/record(ctor: (a1, a2, a3, a4, a5, a6, a7) -> w) : record-builder<w,(a1) -> ((a2) -> ((a3) -> ((a4) -> ((a5) -> ((a6) -> ((a7) -> w))))))>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) fn(a2) fn(a3) fn(a4) fn(a5) fn(a6) fn(a7) ctor(a1, a2, a3, a4, a5, a6, a7))

// Record with 8 fields: `record8(Ctor).field(..)...finish`
pub fun r-8/record8(ctor: (a1, a2, a3, a4, a5, a6, a7, a8) -> w) : record-builder<w,(a1) -> ((a2) -> ((a3) -> ((a4) -> ((a5) -> ((a6) -> ((a7) -> ((a8) -> w)))))))>
  Record-builder([], fn(x) [], fn(kvs) fn(a1) fn(a2) fn(a3) fn(a4) fn(a5) fn(a6) fn(a7) fn(a8) ctor(a1, a2, a3, a4, a5, a6, a7, a8))

// ---- custom types: arity entry points -------------------------------------
// Custom type whose matcher takes 1 variant encoder
pub fun c-1/custom(?matcher: (e1, w) -> value) : custom-builder<w,(e1) -> ((w) -> value)>
  Custom-builder(fn(e1) fn(x) matcher(e1, x), [])

// Custom type whose matcher takes 2 variant encoders
pub fun c-2/custom(?matcher: (e1, e2, w) -> value) : custom-builder<w,(e1) -> ((e2) -> ((w) -> value))>
  Custom-builder(fn(e1) fn(e2) fn(x) matcher(e1, e2, x), [])

// Custom type whose matcher takes 3 variant encoders
pub fun c-3/custom(?matcher: (e1, e2, e3, w) -> value) : custom-builder<w,(e1) -> ((e2) -> ((e3) -> ((w) -> value)))>
  Custom-builder(fn(e1) fn(e2) fn(e3) fn(x) matcher(e1, e2, e3, x), [])

// Custom type whose matcher takes 4 variant encoders
pub fun c-4/custom(?matcher: (e1, e2, e3, e4, w) -> value) : custom-builder<w,(e1) -> ((e2) -> ((e3) -> ((e4) -> ((w) -> value))))>
  Custom-builder(fn(e1) fn(e2) fn(e3) fn(e4) fn(x) matcher(e1, e2, e3, e4, x), [])

// Custom type whose matcher takes 5 variant encoders
pub fun c-5/custom(?matcher: (e1, e2, e3, e4, e5, w) -> value) : custom-builder<w,(e1) -> ((e2) -> ((e3) -> ((e4) -> ((e5) -> ((w) -> value)))))>
  Custom-builder(fn(e1) fn(e2) fn(e3) fn(e4) fn(e5) fn(x) matcher(e1, e2, e3, e4, e5, x), [])

// Custom type whose matcher takes 6 variant encoders
pub fun c-6/custom(?matcher: (e1, e2, e3, e4, e5, e6, w) -> value) : custom-builder<w,(e1) -> ((e2) -> ((e3) -> ((e4) -> ((e5) -> ((e6) -> ((w) -> value))))))>
  Custom-builder(fn(e1) fn(e2) fn(e3) fn(e4) fn(e5) fn(e6) fn(x) matcher(e1, e2, e3, e4, e5, e6, x), [])

// Custom type whose matcher takes 7 variant encoders
pub fun c-7/custom(?matcher: (e1, e2, e3, e4, e5, e6, e7, w) -> value) : custom-builder<w,(e1) -> ((e2) -> ((e3) -> ((e4) -> ((e5) -> ((e6) -> ((e7) -> ((w) -> value)))))))>
  Custom-builder(fn(e1) fn(e2) fn(e3) fn(e4) fn(e5) fn(e6) fn(e7) fn(x) matcher(e1, e2, e3, e4, e5, e6, e7, x), [])

// Custom type whose matcher takes 8 variant encoders
pub fun c-8/custom(?matcher: (e1, e2, e3, e4, e5, e6, e7, e8, w) -> value) : custom-builder<w,(e1) -> ((e2) -> ((e3) -> ((e4) -> ((e5) -> ((e6) -> ((e7) -> ((e8) -> ((w) -> value))))))))>
  Custom-builder(fn(e1) fn(e2) fn(e3) fn(e4) fn(e5) fn(e6) fn(e7) fn(e8) fn(x) matcher(e1, e2, e3, e4, e5, e6, e7, e8, x), [])

// ---- custom types: variants -----------------------------------------------
// Variant without fields, encoded as `["Name"]`
pub fun v-0/variant(b: custom-builder<w,(() -> value) -> r>, name: string, constant: w) : custom-builder<w,r>
  fun venc()
    Arr([Str(name)])
  fun vdec(args)
    match args
      [] -> constant
      _ -> bad(Wrong-length(0, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))

// Variant with 1 field, encoded as `["Name", f1, ..]`
pub fun v-1/variant(b: custom-builder<w,((a1) -> value) -> r>, name: string, ctor: (a1) -> w, c1: codec<a1>) : custom-builder<w,r>
  fun venc(v1)
    Arr([Str(name), (c1.enc)(v1)])
  fun vdec(args)
    match args
      [x1] -> ctor(at(Index(1), fn() (c1.dec)(x1)))
      _ -> bad(Wrong-length(1, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))

// Variant with 2 fields, encoded as `["Name", f1, ..]`
pub fun v-2/variant(b: custom-builder<w,((a1, a2) -> value) -> r>, name: string, ctor: (a1, a2) -> w, c1: codec<a1>, c2: codec<a2>) : custom-builder<w,r>
  fun venc(v1, v2)
    Arr([Str(name), (c1.enc)(v1), (c2.enc)(v2)])
  fun vdec(args)
    match args
      [x1, x2] -> ctor(at(Index(1), fn() (c1.dec)(x1)), at(Index(2), fn() (c2.dec)(x2)))
      _ -> bad(Wrong-length(2, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))

// Variant with 3 fields, encoded as `["Name", f1, ..]`
pub fun v-3/variant(b: custom-builder<w,((a1, a2, a3) -> value) -> r>, name: string, ctor: (a1, a2, a3) -> w, c1: codec<a1>, c2: codec<a2>, c3: codec<a3>) : custom-builder<w,r>
  fun venc(v1, v2, v3)
    Arr([Str(name), (c1.enc)(v1), (c2.enc)(v2), (c3.enc)(v3)])
  fun vdec(args)
    match args
      [x1, x2, x3] -> ctor(at(Index(1), fn() (c1.dec)(x1)), at(Index(2), fn() (c2.dec)(x2)), at(Index(3), fn() (c3.dec)(x3)))
      _ -> bad(Wrong-length(3, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))

// Variant with 4 fields, encoded as `["Name", f1, ..]`
pub fun v-4/variant(b: custom-builder<w,((a1, a2, a3, a4) -> value) -> r>, name: string, ctor: (a1, a2, a3, a4) -> w, c1: codec<a1>, c2: codec<a2>, c3: codec<a3>, c4: codec<a4>) : custom-builder<w,r>
  fun venc(v1, v2, v3, v4)
    Arr([Str(name), (c1.enc)(v1), (c2.enc)(v2), (c3.enc)(v3), (c4.enc)(v4)])
  fun vdec(args)
    match args
      [x1, x2, x3, x4] -> ctor(at(Index(1), fn() (c1.dec)(x1)), at(Index(2), fn() (c2.dec)(x2)), at(Index(3), fn() (c3.dec)(x3)), at(Index(4), fn() (c4.dec)(x4)))
      _ -> bad(Wrong-length(4, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))

// Variant with 5 fields, encoded as `["Name", f1, ..]`
pub fun v-5/variant(b: custom-builder<w,((a1, a2, a3, a4, a5) -> value) -> r>, name: string, ctor: (a1, a2, a3, a4, a5) -> w, c1: codec<a1>, c2: codec<a2>, c3: codec<a3>, c4: codec<a4>, c5: codec<a5>) : custom-builder<w,r>
  fun venc(v1, v2, v3, v4, v5)
    Arr([Str(name), (c1.enc)(v1), (c2.enc)(v2), (c3.enc)(v3), (c4.enc)(v4), (c5.enc)(v5)])
  fun vdec(args)
    match args
      [x1, x2, x3, x4, x5] -> ctor(at(Index(1), fn() (c1.dec)(x1)), at(Index(2), fn() (c2.dec)(x2)), at(Index(3), fn() (c3.dec)(x3)), at(Index(4), fn() (c4.dec)(x4)), at(Index(5), fn() (c5.dec)(x5)))
      _ -> bad(Wrong-length(5, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))

// Variant with 6 fields, encoded as `["Name", f1, ..]`
pub fun v-6/variant(b: custom-builder<w,((a1, a2, a3, a4, a5, a6) -> value) -> r>, name: string, ctor: (a1, a2, a3, a4, a5, a6) -> w, c1: codec<a1>, c2: codec<a2>, c3: codec<a3>, c4: codec<a4>, c5: codec<a5>, c6: codec<a6>) : custom-builder<w,r>
  fun venc(v1, v2, v3, v4, v5, v6)
    Arr([Str(name), (c1.enc)(v1), (c2.enc)(v2), (c3.enc)(v3), (c4.enc)(v4), (c5.enc)(v5), (c6.enc)(v6)])
  fun vdec(args)
    match args
      [x1, x2, x3, x4, x5, x6] -> ctor(at(Index(1), fn() (c1.dec)(x1)), at(Index(2), fn() (c2.dec)(x2)), at(Index(3), fn() (c3.dec)(x3)), at(Index(4), fn() (c4.dec)(x4)), at(Index(5), fn() (c5.dec)(x5)), at(Index(6), fn() (c6.dec)(x6)))
      _ -> bad(Wrong-length(6, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))

// END GENERATED
