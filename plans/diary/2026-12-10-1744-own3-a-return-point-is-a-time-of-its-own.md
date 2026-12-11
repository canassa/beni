## 2026-12-10 17:44 CET — own3: a return point is a time of its own

**What I did**

- #2866 (blind round FF): `store c l = (Ref.set c l; l)` and `f c k = List.push (store c [ 1, 2 ])
  k`
  was accepted under v3, and in place `c` held the pushed list. Bound first (`a = store c [ 1, 2 ]`,
  then the push) it was refused.
- The cause was the clock, not a lost fact. `f`'s contract said what it should (`π1◆ := fresh0; res
  [ fresh0]`). `walkBody` read what the calls left in a parameter's cell (§13 item 7) at the body's
  instruction. Where the body is the writing call, `timeOf` gives the write and that read one time,
  and test 4 reads only later times. A `let` body is another instruction, so the bound form was a
  later time and was refused.
- Fix: the end of the body is a new time (`f.entered += 1` before `writersAtReturn` and
  `noteReturnCells`). Kernel §5.3, *A return point is a time of its own*.
- It came in with cells: the parameter form at 0940798446 (cells in v3), the capture form at
  b7b23c6ba5 (a closure writes a captured cell); present at e22c75218e, c7ed69d677, 5f56392b9c and
  the head.
- Fixtures: `run/StoredParamCellAnswered` and its live twin (17 forms: parameter, capture, local
function, `List.map`; `Ref.set`, `Ref.update`, `Ref.modify`, a second callee, a renewal; push, set,
  pipe, `identity`, `Maybe.map` and fold callbacks, `Dict`, `Set`, a record), and the record form as
  `browser/inline/StoredParamCellAnswered` and its live twin. Each live form was accepted and wrong
  before the fix.
- The same tie had hidden two other judgments. A function parameter handed a parameter's cell
  contents is now handed them `held`, not `free` (`apply f c = f c`; summaries only). And
  `run/CellFixedPointRunsLive`'s `spinAll` (a fold that rotates and pushes the cell's parts) is now
  refused in its own frame: the version keeps the old contents for a fold that runs no time, and
  the return point reads them. That is a precision cost; #2873.

**Evidence**

- `zig build gates` exit 0 on the merged head.
- Class audit (`au.*`, 1 152 programs, `run.mjs --mode=both`): caller cell kind (parameter,
  capture, `List.map` capture, local function, fiber, two frames, record field, cell in a cell) x
  store (`Ref.set`, `update`, `modify`, set and yield, other module, second callee) x answer (value,
  tuple, record, `Just`) x use (direct operand, pipe, argument of another call, `List.set`, bound,
  not the body). Before: 252 live TRAP (every use where the body is the writing call, every kind
  but the record field and the cell in a cell), 324 live refused, 576 dead SAME. After: 576 live
  refused, 576 dead SAME.
- Dumps of the 3 086 ownership roots: 8 files change, all corpus fixtures (the two new ones, the
  summaries of four, `CellFixedPointRunsLive` 72:13). Ledger of the real roots: v3's verdicts
  identical (1 606 demands, 1 564 accepted, 42 refused).
- Fault programs of #2829/#2831/#2833 (cr24, cr25, blind EN, ER, ES, ET): verdicts identical before
  and after. FF's: 15 live TRAP to refused, the dead twins SAME.
- Sweeps: `run.mjs --mode=both` on `folds-callbacks` (30 300), `dicts` (7 164), `function-values`
  (1 960), `handed-back` (2 592) and the 508 `browser/inline` pages: no TRAP, DIFF or in-place fault.
  Every live program of `dicts` is refused (5 961); `function-values` has 56 live programs accepted
  and SAME. Every dead refusal there (6 803), every `handed-back` verdict (2 592) and every page's
  verdicts have the same v3 dump before and after, but the new live page. One page (`TodoPage`) does
  not build alone (PLAINFAIL).
- One adversarial reviewer: no hole in about 150 programs (other writers, pass-throughs, callbacks,
  folds, fibers, generic and nested cells, other modules, `browser-inline` records). Its suggested
  extra forms are in the run fixture.

**What I learned**

- A read that stands for "after the frame" must have a time after every operation of the frame.
  `timeOf` keys a time by instruction, so a read made at an instruction that an operation also used
  is not after it. The bound and direct forms differed only in which instruction ended the body.
- A judgment that passed only because two times were equal is the same hole as this one, even
  where it was safe: `spinAll` was accepted for that reason alone.
