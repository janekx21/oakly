#!/usr/bin/env python3
"""Generate codec/show/cmp for structs and sum types from the Koka compiler's core output.

Usage: python3 gen.py common.kk [extra koka flags, e.g. -isrc]
Writes common-gen.kk next to the input. Set KOKA to use another koka binary.
Optional line above a struct:  // cmp: name, age
"""
import os, re, subprocess, sys, tempfile
from pathlib import Path

def show_core(path, flags):
    # A fresh build dir forces a recompile, otherwise no core is printed
    with tempfile.TemporaryDirectory() as build:
        r = subprocess.run(
            [os.environ.get("KOKA", "koka"), "-l", "--console=raw", "--showcore",
             f"--builddir={build}", *flags, path.name],
            cwd=path.parent, capture_output=True, text=True, encoding="utf-8", errors="replace")
    if r.returncode:
        sys.exit(f"koka failed:\n{(r.stdout + r.stderr)[-2000:]}")
    return r.stdout

def closing(s, i):
    """Index of the bracket closing the one at s[i]."""
    depth = 0
    for j in range(i, len(s)):
        if s[j] == ">" and s[j-1] == "-": continue   # arrow, not a bracket
        depth += (s[j] in "(<") - (s[j] in ")>")
        if depth == 0: return j
    sys.exit(f"unbalanced: {s[i:i+80]}")

def split_top(s):
    parts, depth, last = [], 0, 0
    for i, c in enumerate(s):
        if c == ">" and i and s[i-1] == "-": continue
        depth += (c in "(<") - (c in ")>")
        if c == "," and depth == 0:
            parts.append(s[last:i].strip()); last = i + 1
    return parts + [s[last:].strip()] if s.strip() else []

def strip_kinds(s):
    """(list :: V -> V)<a>  becomes  list<a>"""
    while m := re.search(r"\(([\w/-]+) :: ", s):
        s = s[:m.start()] + m[1] + s[closing(s, m.start()) + 1:]
    return s

def expand_aliases(s):
    """(address == 1 string)  becomes  string"""
    while m := re.search(r" == \d+ ", s):
        i, depth = m.start() - 1, 0
        while depth or s[i] != "(":          # walk back to the alias's "("
            depth += (s[i] == ")") - (s[i] == "(")
            i -= 1
        end = closing(s, i)
        s = s[:i] + s[m.end():end] + s[end+1:]
    return s

def parse(core, module):
    m = re.search(rf"^module (?:interface )?{re.escape(module)}$", core, re.M)
    if not m: sys.exit(f"module {module} not found in core output")
    body = core[m.end():]
    body = expand_aliases(strip_kinds(re.split(r"^module ", body, flags=re.M)[0]))
    imports = [f"import {full}" for full, rest in
               re.findall(r"^(?:pub )?import \S+ = (\S+)(.*);$", body, re.M)
               if not full.startswith("std/core")]
    types = []
    head = r"^pub (?:value(?:\{[^}]*\})? )?type ([\w-]+)\[[^\]]*\](.*)\{\n((?:  .*\n)*)\};"
    for name, params, block in re.findall(head, body, re.M):
        if "<" in params:
            print(f"skipped generic type: {name}", file=sys.stderr); continue
        cons = []
        for line in block.splitlines():
            c = re.match(r"\s*(?:pub )?con ([\w-]+)\[[^\]]*\]", line)
            if not c: continue
            fields, i = [], c.end()
            if line[i:i+1] == "(":
                fields = [tuple(x.strip() for x in f.split(":", 1))
                          for f in split_top(line[i+1:closing(line, i)])]
            cons.append((c[1], fields))
        types.append((name, cons))
    return imports, types

def is_struct(name, cons):
    return len(cons) == 1 and cons[0][0].lower() == name.lower() and bool(cons[0][1])

def codec(t, local):
    if t.startswith("("):
        args = split_top(t[1:-1])
        if len(args) != 2 or "->" in t: sys.exit(f"no codec for type: {t}")
        return f"pair({codec(args[0], local)}, {codec(args[1], local)})"
    if "->" in t: sys.exit(f"no codec for function type: {t}")
    head, lt, rest = t.partition("<")
    head = head.split("/")[-1]
    if not lt:
        if head in ("int", "int32", "string", "bool"):
            return f"msgpack/{head}"    # a bare `int` can be ambiguous
        return f"{head}/codec" if head in local else head
    args = [codec(a, local) for a in split_top(rest[:-1])]
    if head == "zset":
        return f"zset/codec(?a/codec={args[0]})"
    return f"{head}({', '.join(args)})"

def struct(name, cons, local, keys):
    con, fs = cons[0]
    out = [f"pub val {name}/codec : codec<{name}> =", f"  record({con})"]
    out += [f'    .field("{f}", {codec(t, local)}, {f})' for f, t in fs]
    out += ["    .finish", "", f"pub fun {name}/show(v : {name}) : string", f'  "{con}("']
    conv = {"string": "", "int32": ".int.show"}
    for i, (f, t) in enumerate(fs):
        sep = '++", "' if i < len(fs) - 1 else ""
        out.append(f'    ++"{f}: "++v.{f}{conv.get(t, ".show")}{sep}')
    out += ['    ++")"', "", f"pub fun {name}/cmp(a : {name}, b : {name}) : order"]
    def chain(ks, ind):
        k, *more = ks
        c = f"a.{k}.cmp(b.{k})"
        if not more: return [ind + c]
        return [f"{ind}match {c}", f"{ind}  Eq ->", *chain(more, ind + "    "), f"{ind}  o -> o"]
    return out + chain(keys or [fs[0][0]], "  ")

def sum_type(name, cons, local):
    for c, fs in cons:
        if len(fs) > 1: sys.exit(f"{name}/{c}: only 0 or 1 payload supported")
    args = ", ".join(f"on-{c[0].lower()}{c[1:]}" for c, _ in cons)
    out = [f"fun {name}/matcher({args}, s : {name}) : value", "  match s"]
    for c, fs in cons:
        v = "v" if fs else ""
        out.append(f"    {c}({v}) -> on-{c[0].lower()}{c[1:]}({v})")
    out += ["", f"pub val {name}/codec : codec<{name}> =", f"  custom({name}/matcher)"]
    for c, fs in cons:
        extra = f", {codec(fs[0][1], local)}" if fs else ""
        out.append(f'  .variant("{c}", {c}{extra})')
    return out + ["  .finish"]

def sum_cmp(name, cons):
    """Order by constructor declaration order, then by payload."""
    out = []
    if len(cons) > 1:
        out += [f"fun {name}/rank(s : {name}) : int", "  match s"]
        out += [f"    {c}({'_' if fs else ''}) -> {i}" for i, (c, fs) in enumerate(cons)]
        out += [""]
    out += [f"pub fun {name}/cmp(a : {name}, b : {name}) : order", "  match (a, b)"]
    for c, fs in cons:
        x, y, res = ("x", "y", "x.cmp(y)") if fs else ("", "", "Eq")
        out.append(f"    ({c}({x}), {c}({y})) -> {res}")
    if len(cons) > 1:
        out.append(f"    _ -> a.{name}/rank.cmp(b.{name}/rank)")
    return out

def sum_show(name, cons):
    out = [f"pub fun {name}/show(s : {name}) : string", "  match s"]
    for c, fs in cons:
        if not fs:
            out.append(f'    {c}() -> "{c}"'); continue
        val = "v" + {"string": "", "int32": ".int.show"}.get(fs[0][1], ".show")
        out.append(f'    {c}(v) -> "{c}(" ++ {val} ++ ")"')
    return out

def generate(path, flags):
    src = path.read_text(encoding="utf-8")
    m = re.search(r"^module\s+(\S+)", src, re.M)
    module = m[1] if m else path.stem
    imports, types = parse(show_core(path, flags), module)
    # comments are not part of core, so cmp keys come from the source
    keys = {n: [k.strip() for k in ks.split(",")] for ks, n in re.findall(
        r"//[ \t]*cmp:[ \t]*(.+)\n(?:pub[ \t]+)?struct[ \t]+([\w-]+)", src)}
    local = {n for n, _ in types}
    out = [f"// GENERATED from {path.name} - do not edit", f"module {module}-gen", "",
           *imports, f"import {module}", ""]
    for name, cons in sorted(types, key=lambda t: not is_struct(*t)):
        out += (struct(name, cons, local, keys.get(name)) if is_struct(name, cons)
                else sum_type(name, cons, local) + [""] + sum_show(name, cons)
                + [""] + sum_cmp(name, cons)) + [""]
    dest = path.with_name(f"{path.stem}-gen.kk")
    dest.write_text("\n".join(out), encoding="utf-8")
    return dest

if __name__ == "__main__":
    if len(sys.argv) < 2: sys.exit(__doc__)
    print(generate(Path(sys.argv[1]).resolve(), sys.argv[2:]))
