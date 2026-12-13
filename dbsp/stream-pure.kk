// stream-pure.kk -- stream-style API on top of circuit-pure.
//
// A `stream<i,a>` is a wire carrying one `a` per step, computed from the circuit's
// input `i`. It is only a thin wrapper around `circuit<i,a>`; every method just
// composes circuits, so everything stays pure and total.
//
// Sharing: using a stream in two places duplicates that sub-circuit (and its state).
// The results are the same, only the work is repeated.
module stream-pure

import zset
import aggregate
import circuit-pure
import tmap
import izset

pub struct stream<i,a>(circ : circuit<i,a>)

// A wire carrying a Z-set.
pub alias zs<i,a> = stream<i,zset<a>>

// ---------------------------------------------------------------------------
// Building
// ---------------------------------------------------------------------------

// Hand the root stream (the whole input) to `body` and get the circuit back.
pub fun build(body : stream<i,i> -> stream<i,o>) : circuit<i,o>
  body(Stream(circuit-pure/identity())).circ

// Append a raw circuit to a stream.
pub fun via(s : stream<i,a>, op : circuit<a,b>) : stream<i,b>
  Stream(circuit-pure/compose(s.circ, op))

// Apply a total function to every value on the wire. With a field accessor:
//   i.pick(users)
pub fun pick(s : stream<i,a>, f : a -> b) : stream<i,b>
  s.via(circuit-pure/lift(f))

// Pair two wires that come from the same input.
pub fun zip(s : stream<i,a>, t : stream<i,b>) : stream<i,(a,b)>
  Stream(circuit-pure/fanout(s.circ, t.circ))

// Combine several wires with a constructor, e.g. zip5(a, b, c, d, e, Outputs)
pub fun zip3( s1 : stream<i,a>, s2 : stream<i,b>, s3 : stream<i,c>
            , f : (a,b,c) -> r ) : stream<i,r>
  s1.zip(s2.zip(s3)).pick(fn((x1, (x2, x3))) f(x1, x2, x3))

pub fun zip4( s1 : stream<i,a>, s2 : stream<i,b>, s3 : stream<i,c>, s4 : stream<i,d>
            , f : (a,b,c,d) -> r ) : stream<i,r>
  s1.zip(s2.zip(s3.zip(s4))).pick(fn((x1, (x2, (x3, x4)))) f(x1, x2, x3, x4))

pub fun zip5( s1 : stream<i,a>, s2 : stream<i,b>, s3 : stream<i,c>, s4 : stream<i,d>
            , s5 : stream<i,e>, f : (a,b,c,d,e) -> r ) : stream<i,r>
  s1.zip(s2.zip(s3.zip(s4.zip(s5)))).pick(fn((x1, (x2, (x3, (x4, x5))))) f(x1, x2, x3, x4, x5))

// ---------------------------------------------------------------------------
// Linear operators
// ---------------------------------------------------------------------------

pub fun map(s : zs<i,a>, f : a -> b, ?cmp : (b,b) -> order) : zs<i,b>
  s.via(circuit-pure/map(f, cmp))

pub fun filter(s : zs<i,a>, pred : a -> bool) : zs<i,a>
  s.via(circuit-pure/filter(pred))

pub fun plus(s : zs<i,a>, t : zs<i,a>, ?cmp : (a,a) -> order) : zs<i,a>
  s.zip(t).via(circuit-pure/plus(cmp))

pub fun minus(s : zs<i,a>, t : zs<i,a>, ?cmp : (a,a) -> order) : zs<i,a>
  s.zip(t).via(circuit-pure/minus(cmp))

pub fun integrate(s : zs<i,a>, ?cmp : (a,a) -> order) : zs<i,a>
  s.via(circuit-pure/integrate(cmp))

pub fun differentiate(s : zs<i,a>, ?cmp : (a,a) -> order) : zs<i,a>
  s.via(circuit-pure/differentiate(cmp))

// ---------------------------------------------------------------------------
// Joins
// ---------------------------------------------------------------------------

// Join on key equality, building the output row with `f`.
pub fun join-with( s : zs<i,a>, t : zs<i,b>, ka : a -> k, kb : b -> k, f : (a,b) -> c
                 , ?a/cmp : (a,a) -> order, ?b/cmp : (b,b) -> order
                 , ?k/cmp : (k,k) -> order, ?c/cmp : (c,c) -> order ) : zs<i,c>
  s.zip(t).via(circuit-pure/join(ka, kb, f, a/cmp, b/cmp, k/cmp, c/cmp))

// Join on key equality, producing pairs.
pub fun join( s : zs<i,a>, t : zs<i,b>, ka : a -> k, kb : b -> k
            , ?a/cmp : (a,a) -> order, ?b/cmp : (b,b) -> order
            , ?k/cmp : (k,k) -> order, ?ab/cmp : ((a,b),(a,b)) -> order ) : zs<i,(a,b)>
  s.join-with(t, ka, kb, fn(x, y) (x, y), a/cmp, b/cmp, k/cmp, ab/cmp)

// ---------------------------------------------------------------------------
// Non-linear operators
// ---------------------------------------------------------------------------

pub fun distinct(s : zs<i,a>, ?cmp : (a,a) -> order) : zs<i,a>
  s.via(circuit-pure/distinct(cmp))

// Group by `key`, fold with an accumulator aggregate, emit `out(key, value)` per group.
pub fun aggregate-by( s : zs<i,a>, key : a -> k, ag : agg<a,t,v>, out : (k,v) -> c
                    , ?k/cmp : (k,k) -> order, ?c/cmp : (c,c) -> order ) : zs<i,c>
  s.via(circuit-pure/aggregate-by(key, ag, out, k/cmp, c/cmp))

// Group by `key` and compute `f` over each group's whole Z-set.
pub fun aggregate-group-by( s : zs<i,a>, key : a -> k, f : zset<a> -> maybe<v>, out : (k,v) -> c
                          , ?a/cmp : (a,a) -> order, ?k/cmp : (k,k) -> order
                          , ?c/cmp : (c,c) -> order ) : zs<i,c>
  s.via(circuit-pure/aggregate-group-by(key, f, out, a/cmp, k/cmp, c/cmp))

// Number of rows: a single row holding the count, changing as rows arrive.
// Like any non-linear operator it emits a delta, so `.integrate()` it to get the current count.
pub fun count(s : zs<i,a>) : zs<i,int>
  s.via(circuit-pure/aggregate-by(fn(_) 0, agg-count, fn(_, n) n))

