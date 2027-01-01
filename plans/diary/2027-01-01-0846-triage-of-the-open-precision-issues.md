## 2027-01-01 08:46 CET — triage of the open precision issues

**What I did.** Re-ran the program of each of the 99 open `kind:precision` issues on master
98c9a827f7 with a ReleaseSafe beni (#3537). 22 are fixed on master. 10 were closed at once, and the other
12 close when this PR merges: they had no fixture, so it adds 14 `run/` fixtures, each with a `.sanitize-lists` pass: cells copied or
read before a park, a joined reader, a handle captured by an operand, `Semaphore.withPermit`
writers, a 180-update record chain, a frame's function in a record, handle writers through
constructors, tuples and folds, store-then-update-then-park, writes under `&&` and `||`, and a
`Dict` record value. Four are `Ref.with` costs the owner accepted (kept reads, reuse after a store)
and are now `parked`. 64 are still refused, 16 of them on real programs, and 7 cannot be told.
No checker change. The review showed that several fixture headers named frame machinery that is
gone: since #3341 the reason is that a `Ref.with` function only borrows, so the headers say that.

**What I learned.** The removal of frame tracking of cells (a3cae1426f) fixed most of the fiber and
switch-point issues at once. Many issues name probe directories and sweep programs that no longer
exist, and `bench/ownership-sweeps/cells.mjs` still writes `ints (Ref.with q identity)`, which
master always refuses as a kept read. So its `runon.*` safe twins fail that way whatever the
checker does. Several `tests/pending/` fixtures are stale: `ListenTopLevelStart` no longer
imports, `ConduitEntryRecords` still shows the old refusals, and `ownership/RecordOnce` and
`run/CellFixedPointRunsLive` have header comments that are out of date.
