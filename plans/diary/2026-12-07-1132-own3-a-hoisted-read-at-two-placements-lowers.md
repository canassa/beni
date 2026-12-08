## 2026-12-07 11:32 CET — own3: a hoisted read at two placements lowers

**What I did**

- #2810: every in-place build of a program v3 accepted panicked in
  `Lower.hoistedRead` ("bound at a target its lowering does not reach") when
  a writer was handed an update of a parameter and a later line read the
  parameter's field: `_ = g { rq | a = [] }`, then `{ rq | a = List.push rq.a
  1 }`. The shipped `browser-inline` build panicked too, with no flag.
- It came in with 263b95c80b (#2657), which added the second placement of a
  read: before a call whose callee writes the record it was handed (phase 0),
  beside the one before an update's stores (phase 1). At e22c75218e v3
  refused the program; 263b95c80b's parent does not build.
- The cause was in the lowering, not in v3. A read has one row per write it
  reaches. `placeHoists` binds the temporary at the first placement it
  reaches (the call's, which runs first) and skips the others, as kernel §11
  item 10 says. `hoistedRead` then walked the rows in table order and
  panicked on the first row that was not the bound one, even at the same
  node. The call's row comes after the update's in the table, so every such
  program panicked. The lookup now takes the bound row at the same node,
  whichever it is. No rule changes, so the kernel text is unchanged.
- The class audit found two more places that panicked under `--release`:
  a call of a function called once whose answer is dropped is written in
  place (`discard`'s inline branch, and `inlineLoop` for a loop that is
  bound or dropped), and neither visited the call's placement. Both place
  it now.
- A safe build checks the stronger fact: when the read is lowered, every
  placement of it at that node was reached (`hoist_seen`). A placement left
  behind is a write before the read that the temporary may not have seen.
- Fixtures: `run/HoistReadAfterDiscardedWrite`, `HoistReadAfterUnusedWrite`,
  `HoistReadUnderLength`, `HoistReadDiscardedCallWrittenHere`,
  `HoistReadDiscardedLoopWrittenHere` (each with `.sanitize-lists-v3`, so the
  in-place `--release` pass runs too) and the pages
  `browser/inline/HoistReadAfterDiscardedWrite` and `HoistReadInArms`.

**What I learned**

- A table of placements is ordered by the checker, and the lowering reaches
  them in evaluation order. The two orders differ as soon as one read has a
  placement at a call and one at an update inside that call's argument. Look
  a read up by what was bound, never by which row comes first.
- The release inliner writes a callee's body where the call stood, so a
  placement keyed on the call instruction must be visited on that path too.
  The dev build never takes it, so only a `--release` leg shows it.
