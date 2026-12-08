## 2026-12-07 18:30 CET — own3: a read first before another module's writer call

**What I did**

- #2827: v3 accepted `q1 = bump q0` then `f = λ⊤ → q0.k` when `bump`
  (`{ q | k = q.k + 1 }`) is declared in another module, and the in-place
  build printed the written `k`. The read is accepted because the lowering
  reads it first, before the call (kernel §11 item 10, *a call that writes a
  record it was handed*).
- When it came in: 263b95c80b (#2657), which added the call's placement and
  the closure capture rows. At e22c75218e v3 refuses the program
  (`later-use`); 263b95c80b, 52a2c39378, a076ad924a (the parent of
  4e842c0ede) and c7ed69d677 all accept it and print the written value.
- The cause was in `Enforce.walkModule`, not in the lowering: a module's
  rows went to the lowering only where its own channel listed a write
  (`table.writes.len != 0`). A call to another module's writer is a
  `callsite` line, not a write of the channel, so a module that updates no
  record of its own published none of its call rows. Only the closure's
  capture row (published for every application module) reached the
  lowering, and it binds the read where the closure is made, after the call.
  A same-module writer worked because that module had the writer's update
  in its channel.
- Fix: every accepted line's rows reach the lowering of an application
  module, whatever it writes itself. Kernel §11 item 10 has an amendment
  (no rule changes, no renumbering). The lowering checks in a safe build
  that a build that writes records in place reads every row v3 published
  (`Lower.hoistReads`).
- Fixtures: `run/HoistReadBeforeImportedWriter` (lambda, partial
  application, `bump (bump q0)` with `callIt`, a `hop2` chain with
  `Maybe.map`, a closure of a closure in a list, a direct read of a
  parameter's field), `run/HoistReadBeforeImportedCell` (the cell form,
  a `List.foldl` callback, `Task.scope`), the page
  `browser/inline/HoistReadBeforeImportedWriter`, and an own3 cache test:
  cold, the importer edited and checked against the installed writer, then
  all installed.

**Evidence**

- `zig build gates`: exit 0 (no filter). The first run failed on one
  v1/v2 parity line of the new cell fixture (v1 checks no cell operation),
  now in `ownership-v2-known.txt`.
- Class audit, each through plain, sanitised, in place and `--release` in
  place: SAME for a direct call, a discarded answer, a writer in an
  argument, a pipe, a partial application of the writer, a lambda called at
  once, `List.map` and `List.foldl` callbacks, `Ref.update`, `Maybe.map`,
  `Task.spawn`, a suspension between the call and the read; refused for a
  writer in an `if` or `case` arm, in a nested `let`, a method call, `where`
  evidence that writes, and a write in a statement. The page is SAME in
  development and `--release`, cold, warm, and with only `Main` rebuilt
  against the cached writer.
- v3 dumps of 3011 roots, before and after: no line changed. Two roots
  differ only because the Debug build used for "before" overflows its stack
  on them, as the Debug build with the fix does.
- Ledger (`--checkers=v1,v3 --roots=real`): unchanged, 310 of v1's 319 list
  writes accepted, 12 v3 refusals with no v1 line.
- Every EK fault program (184: the fault folder, `hf`, `hc`, `hs`, `mn` and
  `th`'s traps): 120 SAME, 58 REFUSED, 6 PLAINFAIL (as in round EK), no
  TRAP or DIFF.
- `run.mjs --mode=both`: `folds-callbacks` 30 300 (6 421 SAME, 23 879
  REFUSED), `handed-back` 2 592 (all REFUSED), `dicts` 7 164 (971 SAME,
  6 193 REFUSED), every `browser/inline` page 465 (437 SAME, 28 REFUSED).
  0 faults.
- One adversarial Opus reviewer, about 75 node programs and 10 pages
  (imported, chains, a middle module, release inlining, suspension, tail
  loops, the cache with a callee that becomes a writer): no hole. It found
  that my first safe-build check in `Enforce` could never fire; it is gone,
  and the check is now in the lowering, which reads the rows.

**What I learned**

- A filter between the checker and the lowering is as dangerous as a wrong
  verdict: the checker accepted on rows the lowering never saw. The lowering's
  own checks (every placement reached before the read) cannot see a row that
  is missing, so the check belongs where the rows are read.
- The direct read of a parameter's field after an imported writer was wrong
  too, not only closures: the issue listed only closures because a local's
  direct read is refused.
