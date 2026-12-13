#!/usr/bin/env python3
"""Generates the arity-indexed builders (record1..N, custom1..N, variant0..N)
that are spliced into msgpack.kk between the BEGIN/END GENERATED markers.

    python3 tools/gen_arity.py            # print to stdout
    python3 tools/gen_arity.py --patch    # rewrite the block inside msgpack.kk
"""
import sys

MAX_RECORD, MAX_CUSTOM, MAX_VARIANT = 8, 8, 6

def curried(args, res):
    # [a1,a2,a3] -> "(a1) -> ((a2) -> ((a3) -> res))"
    if len(args) == 1:
        return f"({args[0]}) -> {res}"
    return f"({args[0]}) -> ({curried(args[1:], res)})"

def record(n):
    a = [f"a{i}" for i in range(1, n + 1)]
    sig = ", ".join(a)
    lam = " ".join(f"fn({x})" for x in a)
    return f"""
// Record with {n} field{'s' if n != 1 else ''}: `record{n}(Ctor).field(..)...finish`
pub fun record{n}(ctor: ({sig}) -> w) : record-builder<w,{curried(a, 'w')}>
  Record-builder([], fn(x) [], fn(kvs) {lam} ctor({sig}))
"""

def custom(n):
    e = [f"e{i}" for i in range(1, n + 1)]
    sig = ", ".join(e + ["w"])
    lam = " ".join(f"fn({x})" for x in e + ["x"])
    return f"""
// Custom type whose matcher takes {n} variant encoder{'s' if n != 1 else ''}
pub fun custom{n}(matcher: ({sig}) -> value) : custom-builder<w,{curried(e + ['w'], 'value')}>
  Custom-builder({lam} matcher({', '.join(e)}, x), [])
"""

def variant(n):
    if n == 0:
        return """
// Variant without fields, encoded as `["Name"]`
pub fun variant0(b: custom-builder<w,(() -> value) -> r>, name: string, constant: w) : custom-builder<w,r>
  fun venc()
    Arr([Str(name)])
  fun vdec(args)
    match args
      [] -> constant
      _ -> bad(Wrong-length(0, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))
"""
    a = [f"a{i}" for i in range(1, n + 1)]
    c = [f"c{i}" for i in range(1, n + 1)]
    x = [f"x{i}" for i in range(1, n + 1)]
    params = ", ".join(f"{ci}: codec<{ai}>" for ai, ci in zip(a, c))
    sig = ", ".join(a)
    enc_args = ", ".join(a)  # reused as value names below
    venc_params = ", ".join(a)
    # encoder lambda parameters are value names v1..vn
    v = [f"v{i}" for i in range(1, n + 1)]
    enc_list = ", ".join(f"({ci}.enc)({vi})" for ci, vi in zip(c, v))
    pat = ", ".join(x)
    dec_args = ", ".join(f"at(Index({i}), fn() ({ci}.dec)({xi}))" for i, (ci, xi) in enumerate(zip(c, x), 1))
    return f"""
// Variant with {n} field{'s' if n != 1 else ''}, encoded as `["Name", f1, ..]`
pub fun variant{n}(b: custom-builder<w,(({sig}) -> value) -> r>, name: string, ctor: ({sig}) -> w, {params}) : custom-builder<w,r>
  fun venc({', '.join(v)})
    Arr([Str(name), {enc_list}])
  fun vdec(args)
    match args
      [{pat}] -> ctor({dec_args})
      _ -> bad(Wrong-length({n}, args.length))
  Custom-builder((b.matcher)(venc), Cons((name, vdec), b.variants))
"""

def generate():
    out = []
    out.append("// ---- records: arity entry points ------------------------------------------")
    out += [record(n) for n in range(1, MAX_RECORD + 1)]
    out.append("\n// ---- custom types: arity entry points -------------------------------------")
    out += [custom(n) for n in range(1, MAX_CUSTOM + 1)]
    out.append("\n// ---- custom types: variants -----------------------------------------------")
    out += [variant(n) for n in range(0, MAX_VARIANT + 1)]
    return "".join(out)

BEGIN = "// BEGIN GENERATED (tools/gen_arity.py)"
END   = "// END GENERATED"

if __name__ == "__main__":
    text = generate()
    if "--patch" in sys.argv:
        src = open("msgpack.kk").read()
        a, b = src.index(BEGIN), src.index(END)
        src = src[:a] + BEGIN + "\n" + text + "\n" + src[b:]
        open("msgpack.kk", "w").write(src)
    else:
        print(text)
