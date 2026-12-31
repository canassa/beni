## 2026-12-31 09:50 CET — A page's defect cancels every fiber

**What I did.** Built the owner's decision of 2026-12-03 (#2654). The teardown of `core/Task.beni`
interrupted only the fibers of the roots; a deeper fiber waited for its parent's unwinding, so an
unmasked child of a masked parent ran on, and a `Task.par` branch in a masked region ran for ever
on a stopped page. The runtime now keeps a set of every fiber that has not ended, made by the first
`spawn`, nested scope or scheduler, and the sweep interrupts each one after the roots' fibers.
`boundary.md` §9.8.14 (a), (d) and (e) are amended. Pages: `browser/inline/DefectMaskedParent` and
`DefectMaskedChildReleases`.

I also fixed #3465, which the change makes easier to reach: a finaliser that joined a cancelled
fiber lost every finaliser after it, with or without a teardown, and a scope's deferred functions
had the same loss. Programs: `run/TaskReleaseChildCancelled` and `run/TaskDeferCutShort`.

**What I learned.**

- The teardown of one scheduler already interrupted every member directly. Only the program's own
  teardown went through the parents.
- A walk from the roots at the teardown cannot find every fiber: a scope of a fiber that is already
  unwinding is held only by a closure on that fiber's stack. A set can.
- Cost: a page that starts no nested fiber is byte-identical in release. A page that spawns grows by
  31 bytes brotli, one that uses `Task.par` by 54. A program that does nothing but `spawn` and
  `par` uses about 15 % more CPU (about 125 ns per fiber). A list linked through the fiber records
  cost about 5 %, but 80 bytes brotli more and three times the code, so I kept the set.
- #3466, found on the way and not fixed here: a `bracket` whose acquire waits, cancelled during that
  wait, never runs its release. The run loop delivers the interrupt between two continuations, not
  at a suspension point.
