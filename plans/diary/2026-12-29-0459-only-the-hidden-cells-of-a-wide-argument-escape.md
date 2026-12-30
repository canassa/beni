## 2026-12-29 04:59 CET — only the hidden cells of a wide argument escape

**What I did**

- Lane prec423, #3315 and part of #3316 (the Ball machine's false alarms, #3290).
- #3315: `{ x = 9, trail = [] }` is generalised to `{ trail : List a, x : number }`. Read at `List Ball`,
  its own type hides one location (`trail[*]`), and `escapeWide` let every cell of the argument escape at
  the push. Now only the cells at the locations that the reading hides escape (`hiddenLeaves`, as `hides`
  finds them). Kernel §3.4 is amended. `run/FreshGeneralisedPushed` and its live twin
  `FreshGeneralisedPushedLive` (a ball kept twice; a list that a cast puts at the trail's elements).
- The sweep (master against the first head) found three live `host-values` programs newly accepted, each
  a trap: `asList [ xs ]` (a platform `a → List b` over `Js.to`) answers `xs` at the element of a
  `List (List Int)`, so the cells are not at the locations the contract names. The narrowing now holds
  only where neither the callee nor a function argument casts and every location the reading does not
  cover is wide; otherwise the argument escapes whole, as before. The program is a third twin in
  `FreshGeneralisedPushedLive`.
- #3316, one cause of three: a `maybe` renewal (a callback that may run no time) kept the old cells of a
  written location as live names, so a read of the cell after a `List.map` whose callback ran
  `Ref.modify` met the callback's push. A run that writes the location also renews it, so those cells are
  new names there (`oldNames`). Kernel §13 item 12 is amended. `run/CellModifyRuns`, live twins
  `CellModifyRunsLive` and `CellModifyRunsLiveOuter`.
- The Ball machine: 14 refusals to 12 (both Physics 299:14 cleared). Machine 103 stays.
- Two more causes of 103 are written on branch `own-switch-precision-ref` but not landed: a kept capture
  read whole at a switch point, and a handle below a captured record that is no handle read through
  itself. With them the walk of `simulate` passes its budget (1.56 M units on master, more than its
  4.68 M budget), so a safe program is newly refused: #3321. A third cause, `m.send` (a held function run
  after the store), is refused rightly for what the callee sees and needs a design: #3322.

**What I learned**

- `cover` lines locations up by path, which is right only for a reading that is an instance of the
  value's type. A narrowing that trusts it must first rule out a cast.
- `beni dump --stage=ownership` and `beni build` do not always agree on a page: a live twin that the dump
  showed accepted was refused by the build. Use the build (or `run.mjs`) for a verdict.
- Past the budget, `atomsReach` answers "reaches", so a trace of the operands of a walk that hit the
  limit shows hits that mean nothing.
- A refusal can hide behind several causes in one callback; each fix alone changed nothing on the Ball
  machine. Bisect the callback's statements in the real program, then reduce each cause on its own.
