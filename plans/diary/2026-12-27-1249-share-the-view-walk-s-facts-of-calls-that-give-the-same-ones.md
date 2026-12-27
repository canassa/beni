## 2026-12-27 12:49 CET — Share the view walk's facts of calls that give the same ones

**What I did**

- Took #3240. The write-set pass's view walk inlines every call of an own
  function and keeps facts per call path. A 489-line page whose pieces show
  other pieces made 104 011 call paths and about 380 000 hole facts, and the
  emitter read each one.
- The walk now walks a call once and shares its facts with a later call of
  the same function with the same arguments, up to the names of their roots,
  in the same context (`Writes.memoCall`). `Program.path_aliases` says which
  path has the facts of which. The lowering and the emitter look up a path
  through it (`Lower.Direct.Aliases`). The walk adds again what a call adds
  outside its path: site visits, facts by position, the work count, the caps.
- The checks that keep it exact: a path that changes after another shares
  it, a revisit that is not the other path's, or a root pair that does not
  anchor the same, makes the walk run again without sharing those calls. The
  arms of a `case` on an `Alt` and the alternatives of an applied `Alt` of
  functions are part of the key, so sharers are called in step. A shared
  call that would pass the work cap is walked, so the cap cuts at the same
  point. A capped walk that fails a check runs again sharing nothing.
- `DirectLists.editsOf` asks `Writes.conflicts` once per read and write.
- Two `test-perf` scenarios: a tree of pieces and pieces that branch, b = 3
  against b = 6 calls per level. Before: ratios 19.98 and 7.29 (red). After:
  1.01 and 1.02.

**What I learned**

- Every evidence page builds to byte-identical output. ReleaseFast on
  azathoth: slow.live 1309 → 227 ms, build-slow.live 355 → 78 ms,
  8701.0014 836 → 319 ms, scale-v-sib-4 440 → 106 ms, slow2.live
  1206 → 758 ms, 8701.0212 786 → 596 ms.
- slow3.live is slower: 836 → 1133 ms. Its walk reaches the work cap, a
  check fails, and the second walk shares nothing.
- The under-100 ms target is not met on the largest pages. A `For` row's
  `each` holes are part of the key, so calls in different rows are not
  shared. `memoCheck`'s anchors and the emitter's `DirectLists` are the
  remaining cost.
- The depth cap is 8, so a perf scenario cannot double the depth of a tree
  of pieces. It doubles the width.
- #3265 (800 lets passed to helpers) is not this cause: on a page I built,
  `writes` takes 2.5 ms and lowering takes 1.4 s.
