// circuit-pure.kk -- incremental circuits over Z-sets, pure and total (no heap effect).
//
// Two layers:
//
//  1. Pure step functions:   (state, input delta) -> (new state, output delta)
//
//  2. Circuits as values: a `circuit<i,o>` is an initial state plus a total step
//     function (state, input) -> (state, output). The state type is existential
//     (hidden), so circuits compose freely:
//
//       compose(f, g)   f then g
//       par(f, g)       run f and g side by side on a pair of inputs
//       dup()           copy one input into a pair
//       fanout(f, g)    feed the same input to f and g
//
//     Multi-input operators (plus, minus, join) take a pair of Z-sets.
//     Executing a circuit is a pure fold: `start`/`step` (one input at a time,
//     returning the updated `running` circuit) or `run` (a list of inputs).
//
//     Example: distinct(map(f)(filter(p)(delta)))
//       val c = compose(filter(p), compose(map(f), distinct()))
//     Example: the sum of two inputs, each mapped first
//       val c = compose(par(map(f), map(g)), plus())
module circuit-pure

import zset
import tmap
import aggregate
import izset

// ---------------------------------------------------------------------------
// Layer 1: pure step functions
// ---------------------------------------------------------------------------

// I: running total of the input deltas. State and output are the same value.
pub fun integrate-step(acc : zset<a>, d : zset<a>, ?cmp : (a,a) -> order) : (zset<a>, zset<a>)
  val next = zset/plus(acc, d, cmp)
  (next, next)

// D: turn a stream of snapshots into a stream of changes. State is the previous snapshot.
pub fun differentiate-step(prev : zset<a>, cur : zset<a>, ?cmp : (a,a) -> order) : (zset<a>, zset<a>)
  (cur, zset/minus(cur, prev, cmp))

// Join is bilinear, so with ia, ib = integrals of everything seen so far:
//   d(a join b) = da join ib  +  ia join db  +  da join db
//
// The integrals are kept indexed by join key (see izset.kk). A step groups only the
// deltas, then probes the other side's index once per delta key, so its cost depends
// on the size of the deltas and the number of matches, not on the size of the state.
pub struct join-state<k,a,b>(ia : izset<k,a>, ib : izset<k,b>)

pub fun join-state() : join-state<k,a,b>
  Join-state(izset/empty(), izset/empty())

pub fun join-step( st : join-state<k,a,b>, da : zset<a>, db : zset<b>
                 , ka : a -> k, kb : b -> k, f : (a,b) -> c
                 , ?a/cmp : (a,a) -> order, ?b/cmp : (b,b) -> order
                 , ?k/cmp : (k,k) -> order, ?c/cmp : (c,c) -> order )
                 : (join-state<k,a,b>, zset<c>)
  val dai  = index-by(da, ka, k/cmp)
  val dbi  = index-by(db, kb, k/cmp)
  val out1 = probe(dai, st.ib, f, k/cmp)                       // da  join ib
  val out2 = probe(dbi, st.ia, fn(y, x) f(x, y), k/cmp)        // ia  join db  (arguments flipped back)
  val out3 = probe(dai, dbi, f, k/cmp)                         // da  join db
  val out  = zset/from-list(out1 ++ out2 ++ out3, c/cmp)       // one normalisation, sized by the output
  (Join-state(add-delta(st.ia, dai, a/cmp, k/cmp), add-delta(st.ib, dbi, b/cmp, k/cmp)), out)

// ---------------------------------------------------------------------------
// Layer 2: circuits as pure values
// ---------------------------------------------------------------------------

// A circuit consumes one input value per step and produces one output value.
// The state type `s` is existential: it cannot escape, only be threaded by `step`.
pub type circuit<i,o>
  con Circuit<s>(init-state : s, transition : (s, i) -> (s, o))

// A circuit together with its current state, ready to receive the next input.
pub type running<i,o>
  con Running<s>(state : s, transition : (s, i) -> (s, o))

// -- running -----------------------------------------------------------------

pub fun start(c : circuit<i,o>) : running<i,o>
  match c
    Circuit(s0, tr) -> Running(s0, tr)

// One step: feed an input, get the output and the updated circuit.
pub fun step(r : running<i,o>, x : i) : (running<i,o>, o)
  match r
    Running(s, tr) ->
      val (s', o) = tr(s, x)
      (Running(s', tr), o)

// Run a circuit from its initial state over a list of inputs.
pub fun run(c : circuit<i,o>, inputs : list<i>) : list<o>
  match c
    Circuit(s0, tr) ->
      fun go(acc, x)
        val (s, outs) = acc
        val (s', o) = tr(s, x)
        (s', Cons(o, outs))
      val (_, outs) = inputs.foldl((s0, Nil), go)
      outs.reverse

// -- combinators -------------------------------------------------------------

// A stateless circuit from a total function.
pub fun lift(f : a -> b) : circuit<a,b>
  fun go(u, x)
    (u, f(x))
  Circuit((), go)

pub fun identity() : circuit<a,a>
  lift(fn(x) x)

// Sequential composition: feed the output of `f` into `g`.
pub fun compose(f : circuit<a,b>, g : circuit<b,c>) : circuit<a,c>
  match f
    Circuit(s0, fs) ->
      match g
        Circuit(t0, gs) ->
          fun go(st, x)
            val (s, t) = st
            val (s', y) = fs(s, x)
            val (t', z) = gs(t, y)
            ((s', t'), z)
          Circuit((s0, t0), go)

// Parallel composition on a pair of inputs.
pub fun par(f : circuit<a,b>, g : circuit<c,d>) : circuit<(a,c),(b,d)>
  match f
    Circuit(s0, fs) ->
      match g
        Circuit(t0, gs) ->
          fun go(st, xy)
            val (s, t) = st
            val (x, y) = xy
            val (s', o1) = fs(s, x)
            val (t', o2) = gs(t, y)
            ((s', t'), (o1, o2))
          Circuit((s0, t0), go)

// Copy one input into two.
pub fun dup() : circuit<a,(a,a)>
  lift(fn(x) (x, x))

// Feed the same input to both circuits.
pub fun fanout(f : circuit<a,b>, g : circuit<a,c>) : circuit<a,(b,c)>
  compose(dup(), par(f, g))

// -- operators ---------------------------------------------------------------
// Linear operators are stateless: applying them to a delta gives the output delta.

pub fun map(f : a -> b, ?cmp : (b,b) -> order) : circuit<zset<a>,zset<b>>
  lift(fn(d) zset/map(d, f, cmp))

pub fun filter(pred : a -> bool) : circuit<zset<a>,zset<a>>
  lift(fn(d) zset/filter(d, pred))

pub fun plus(?cmp : (a,a) -> order) : circuit<(zset<a>,zset<a>),zset<a>>
  lift(fn(p) zset/plus(p.fst, p.snd, cmp))

pub fun minus(?cmp : (a,a) -> order) : circuit<(zset<a>,zset<a>),zset<a>>
  lift(fn(p) zset/minus(p.tuple2/fst, p.snd, cmp))

pub fun integrate(?cmp : (a,a) -> order) : circuit<zset<a>,zset<a>>
  fun go(acc, d)
    integrate-step(acc, d, cmp)
  Circuit(zset/empty(), go)

pub fun differentiate(?cmp : (a,a) -> order) : circuit<zset<a>,zset<a>>
  fun go(prev, cur)
    differentiate-step(prev, cur, cmp)
  Circuit(zset/empty(), go)

// Join takes four orderings: the two input element types (for the integrals kept
// as state), the key, and the output row. Input is the pair (delta a, delta b).
pub fun join( ka : a -> k, kb : b -> k, f : (a,b) -> c
            , ?a/cmp : (a,a) -> order, ?b/cmp : (b,b) -> order
            , ?k/cmp : (k,k) -> order, ?c/cmp : (c,c) -> order )
            : circuit<(zset<a>,zset<b>),zset<c>>
  fun go(st0, ds)
    join-step(st0, ds.tuple2/fst, ds.snd, ka, kb, f, a/cmp, b/cmp, k/cmp, c/cmp)
  Circuit(join-state(), go)

// -- non-linear operators (state lives in the circuit; see aggregate.kk) --------

// Rows with integral weight > 0, each with weight 1.
pub fun distinct(?cmp : (a,a) -> order) : circuit<zset<a>,zset<a>>
  fun go(st0, d)
    distinct-step(st0, d, cmp)
  Circuit(tmap/empty(), go)

// Group by `key`, fold each group with an accumulator aggregate (agg-count, agg-sum, ...),
// and emit one row `out(key, value)` per group.
pub fun aggregate-by( key : a -> k, ag : agg<a,t,v>, out : (k,v) -> c
                    , ?k/cmp : (k,k) -> order, ?c/cmp : (c,c) -> order )
                    : circuit<zset<a>,zset<c>>
  fun go(st0, d)
    aggregate-step(st0, d, key, ag, out, k/cmp, c/cmp)
  Circuit(tmap/empty(), go)

// Group by `key` and compute `f` over each group's whole Z-set (min-row, max-row, ...).
pub fun aggregate-group-by( key : a -> k, f : zset<a> -> maybe<v>, out : (k,v) -> c
                          , acmp : (a,a) -> order, kcmp : (k,k) -> order, ccmp : (c,c) -> order )
                          : circuit<zset<a>,zset<c>>
  fun go(st0, d)
    aggregate-group-step(st0, d, key, f, out, acmp, kcmp, ccmp)
  Circuit(izset/empty(), go)
