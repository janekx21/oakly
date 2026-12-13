# `CLAUDE generated!!!`

# koka-msgpack
MessagePack for [Koka](https://koka-lang.github.io/koka/doc/book.html) 3, linked against the C library
[msgpack-c](https://github.com/msgpack/msgpack-c). A single module (`msgpack.kk`) plus a thin C shim
(`msgpack-inline.c`).

Codecs are bidirectional, in the style of
[elm-serialize](https://package.elm-lang.org/packages/MartinSStewart/elm-serialize/latest/): one `codec<a>`
describes both encoding and decoding, so they cannot drift apart.

```koka
import std/num/int32
import msgpack

struct person
  name : string
  age  : int32
  tags : list<string>

val person-codec : codec<person> =
  record3(Person)
    .field("name", string, name)
    .field("age",  int32,  age)
    .field("tags", list(string), tags)
    .finish

val bytes = person-codec.encode-exn(Person("Ada", 36.int32, ["math"]))
val back  = person-codec.decode(bytes)           // either<decode-error, person>
```

`record3` fixes the arity, so a forgotten `.field` is a *type error* at `.finish`.
Decode errors carry a path: `expected integer but got string at $.users[3].age`.

## Build

Needs `koka` >= 3.1, a C compiler, `pkg-config` and msgpack-c.

```
nix develop        # NixOS: koka, gcc, msgpack-c   (flake is untested, see below)
make test
make example
```

Without the Makefile, pass the link flags yourself:

```
koka -i. -O2 --ccopts="$(pkg-config --cflags msgpack-c)" --cclinkopts="$(pkg-config --libs msgpack-c)" yourprog.kk
```
(Debian/Ubuntu name the package `msgpack`, nixpkgs `msgpack-c`.) Koka needs a UTF-8 locale (`LANG=C.UTF-8`).

## API overview

| | |
|---|---|
| wire layer | `value` (`Null Bool Int F32 F64 Str Bin Arr Map Ext`), `pack`, `unpack` |
| top level | `encode`, `decode`, `encode-exn`, `decode-exn`, `encode-value`, `decode-value` |
| primitives | `unit bool int int32 int64 uint8 uint16 uint32 uint64 float32 float64 string bytes dynamic`, `int-range`, `ext(tag)` |
| containers | `list vector maybe either pair triple dict` |
| adapters | `map map-try map-result recursive versioned` |
| records | `record1..8(Ctor).field(name, codec, getter)[.optional(..)].finish` |
| custom types | `custom1..8(matcher).variant0..6(..).finish` |

Wire encodings: records are **maps with string keys**; custom types are `["Variant", field1, ..]`;
`maybe` is `nil` or the value; `either` is `["Left", x]` / `["Right", y]`.

Custom type example (variants must be added in the order of the matcher's parameters):

```koka
fun shape-match(circle, rect, s : shape) : value
  match s
    Circle(r)  -> circle(r)
    Rect(w, h) -> rect(w, h)

val shape-codec : codec<shape> =
  custom2(shape-match)
    .variant1("Circle", Circle, float64)
    .variant2("Rect", Rect, float64, float64)
    .finish
```
Recursive types: write `fun tree-codec() : div codec<tree>` and refer to it with `recursive(tree-codec)`.

## Behaviour and limitations

- `Int` is a Koka bigint, range-checked to [-2^63, 2^64-1] on pack. `int32`/`int64`/`uintN` codecs check ranges on decode.
  There are no `int8`/`int16` codecs (Koka gives those types no operations); use `int-range`.
- `float64` decoding also accepts float32 and integers (many encoders write `1.0` as `1`).
- Strings must be valid UTF-8 (strictly checked on unpack). Maps must not have duplicate string keys (checked on pack, unpack and in codecs).
- `unpack` rejects trailing bytes and truncated input. msgpack-c limits nesting to about 32 levels; deeper input is an error, not a crash.
- `maybe<maybe<a>>` cannot round-trip `Just(Nothing)`. Unknown record keys are ignored on decode.
- Names that clash with Koka keywords: the recursion combinator is `recursive` (not `lazy`), the pass-through codec is `dynamic`.
- Not yet implemented: timestamp ext (-1) helpers, streaming/incremental decoding, int8/int16.

## Status

Tested on Ubuntu 24.04 with Koka 3.2.9 and msgpack-c 4.0.0 (`make test`: wire boundaries from the spec, error cases,
codecs, records, custom types, recursion; interop vectors checked against Python `msgpack`; no leaks over 100k pack/unpack cycles).
`flake.nix` has **not** been run (no Nix in the development sandbox); the nixpkgs `koka` version should be checked to be 3.x.

`tools/gen_arity.py` generates the `recordN`/`customN`/`variantN` functions inside `msgpack.kk` (`make gen`).
