## 2026-12-13 09:59 CET — own3: a callee's write before its park reaches a reader

**What I did**

- Fixed #2977 (found by the reviewer of #2976): a caller stored a value in a cell, a reader fiber
  held the cell, and a helper wrote the value in place, parked, then stored its new name. v3
  accepted it, and in place the reader printed `1,2,5` where copying prints `1,2`. The writer
  form was refused.
- When it came in: cb4b32d58a (2026-11-22, "a reader shares nothing", the first reader amendment;
  #2604 came after it). Its parent 29ac639916 refused the program (`escaped`); cb4b32d58a and every
  later build up to 018ac4b316 accepted it. Built both from `git archive`.
- The rule, kernel §13 item 12, *A write the callee parks after* (2026-12-13), and §7.1: a contract
  says per parameter location that the body writes it and then reaches a switch point while one
  of its tracked cells holds old contents no write reached (where a caller's value can be) and
  renews that cell after (`Contract.flag_q`, `Q` in the dump; `Frame.parkedAfter`,
  `finishParkedAfter`). A write by code whose own contract has the flag carries `Demand.parks`;
  at such a call `runEnd` runs every writer and reader again on the versions before the call,
  after the call's writes (`parkedRuns`), so a reader's read is a later read of the write.
- The contract flags were a full `u8`: they are `Contract.Flags = u16`; the block is version 7.
- Fixtures: `run/CellCalleeWritesBeforePark` and its live twin (a helper, `Ref.make`, a yield,
  a helper's helper, a method and a helper of another module, a local function, a handed
  function; a list, a record, a `Dict`; the writer form; and a `Ref.update`-then-sleep helper
  that stays accepted). No page form: a `browser-inline` page that starts a reader fiber, from a
  command's work or at the mount, is refused already by *A defect*, (d), at base and after.
- The adversarial reviewer (186 programs, 93 twin pairs) found no hole; base TRAPs on 37 of them.
  It found one theoretical gap: a duplicate demand dropped its `parks`. Fixed (or-ed in).

**What I learned**

- A first version put `Q` on every write before any later switch point. It refused
  `Ref.update c push; Io.sleep` with a reader (`run/CellFibersInPlace`): the cell holds what
  the update stored. Only a cell that still holds unwritten old contents at the park, and is
  renewed after it, can hide the written value from the caller.
- A version's atoms name its origin's cells under another root: `sameCell`, not `overlap`, says
  whether a write reached them.
- Asking `timeOf` at a switch point in a frame with no cell moved the clock that `publishBefore`
  orders a body's function parameters by: `run/CycleVarOtherPlace`'s contract gained a
  `before-π3`. The question is asked only where `cells_any`.
- Evidence: gates green; v3 dumps of 3 384 roots: no verdict change on any root; 8 real or corpus
  contracts gained `Q` only. Ledger (v1, v3, real) the same: 1 603 demands, 1 571 accepted, 32
  refused; 319 v1 lines, 316/2/1. h7 180 refused and GF's 322 refused, before and after. Sweeps,
  `--mode=both`, 0 faults: `folds-callbacks` 30 300 (6 617 SAME), `handed-back` 2 592 (all
  refused), `dicts` 7 164 (971 SAME), `function-values` 1 960 (374 SAME), every multi-module
  fixture (279) and every `browser/inline` page (745) with the same verdicts as before the fix.
  Cold, warm and `--no-cache` builds of both fixtures agree.
- `setPush c x = Ref.set c (List.push x 5)` beside a reader of the caller's cell that holds `x` is
  now refused, as the same line in the caller always was: `Ref.set` is a switch point.
