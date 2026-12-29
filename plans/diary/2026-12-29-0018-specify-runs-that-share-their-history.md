## 2026-12-29 00:18 CET — specify runs that share their history

**What I did**

- Wrote `docs/design/ownership-kernel.md` §8.1, *Runs that share their history*, slice 1 of
  #3298 (specified, not built). A run becomes a DAG of segments (`flat`, `map`, `cat`,
  `kept`); each producer that copies a run today points at the run it extends; a transform
  is a per-atom overwrite in a normal form (stamp, ren, via fill, via2, pos, context map);
  context maps are interned and their images made when a `map` is made, so `Frame.ctxs`
  gets the same entries in the same order as the flat code (rule B); a reader pushes its
  query through a transform as a residual and keeps a memo for each segment, query and
  residual. Rule A keeps the flat run as the definition: a segment flattens to the flat
  code's run atom for atom, so any reader not converted stays right.
- Wrote `plans/shared-runs-readers.md`: the 136 direct reads of `Frame.atoms` in 78
  functions, in seven groups, in the order slice 3 converts them, with each group's
  share of the 64-line profile.
- Opened #3312 (slice 2: segments that flatten on demand, no change) and #3313 (slice 3:
  readers by groups), linked from #3298.

**What I learned**

- The kept form (`uniqueTail`, `fewReadings`) is not associative and is order-sensitive,
  so a segment cannot hold "the deduplicated history" cheaply. What works is to keep it
  lazy and let a reader skip it only where §8 already proves that it changes no answer
  (tests of a holder, the lowest time, the duplicate tests, the floors). The readers
  that read the kept form's length, order or positions (`cellResult`, `old_first`,
  `escapeOnly`, `takenOwn`, `demand`'s equal-demand test) must flatten.
- A memo keyed by the path's transform would miss every line, because each line stamps
  the history with a new time. Keyed by the residual (what the query reads of the
  transformed atoms), a stamp at or after the write's time makes the whole segment old in
  one unit, and a stamp before it says only "no atom is old by `dead`", which is the same
  residual for every line.
- Raw (not deduplicated) history is exponential in the chain (each line's two arms both
  hold the line before), so a converted reader is only cheap with the memo by segment.
  Rule D (no reading counts more than the flat one) needs a safe-build check and a
  fallback at 8 residuals for one segment.
- The duplicate tests read `isLinear(via)`, and `atomsReach` reads the bases of answer
  roots: both are frame facts, so the memo lifetime must be the query's (one write's later
  reads, one call's writes), as `reach_no` and `otherLeaves` already do.
