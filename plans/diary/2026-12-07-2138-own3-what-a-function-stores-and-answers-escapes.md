## 2026-12-07 21:38 CET — own3: what a function stores and answers escapes through a holder

**What I did**

- Fixed #2829, a soundness hole of ownership v3 in the shipped `browser-inline` build. A function
  that stores a value in the cell it is handed and answers the same value
  (`ff c = (Ref.set c [ 9, 9 ]; Ref.get c)`), run by a holder (`apply f c = f c`, two holders,
  `Maybe.map`, `List.map`, a fold's callback, `Log.span`, a lambda, a function held in a list),
  gave the caller an answer it wrote in place while the cell still held it.
- Bisected: accepted at e22c75218e, 52a2c39378, a076ad924a, c7ed69d677 and at 0940798446, the
  commit that brought cells to v3. It was always there: `flowStored` said of a fresh cell the
  function stores "no holder of the frame has it", and the function's answer is such a holder.
- The fix is in `Frame.answerSrcs`: a source of the function's answer that its contract also
  leaves in a cell one of its own parameters is handed (`storedInParam`) reads as escaped at the
  use: a fresh cell (`freshAtom`'s escape) or the answer of a function it is handed or captured
  (`noteEscape`). Kernel §13 item 9, amended.
- The lane's adversarial reviewer found the second form: `ff k c = (l = k ⊤; Ref.set c l; l)`,
  where the stored value is the answer of a handed or captured function. Fixed in the same rule.
- Fixtures: `run/CellFreshThroughHolder` and its live twin (18 forms),
  `browser/inline/CellFreshThroughHolder` and its live twin (4 record forms). Every live form was
  accepted and wrong before the fix.
- Evidence: `zig build gates` exit 0. v3 dumps of all 3 015 ownership roots identical before and
  after. The ledger (`--checkers=v1,v3 --roots=real`): 3 212 demands, 3 116 accepted, 96 refused,
  before and after. Blind round EN's programs (`faults/renewThroughFnParam/` and `f1`–`f5`, `pg`):
  87 TRAP to REFUSED, no other change, every live refused, every dead as before. `run.mjs
  --mode=both`: `folds-callbacks` 30 300 (6 421 SAME, 23 879 REFUSED), `handed-back` 2 592 (all
  REFUSED), `dicts` 7 164 (971 SAME, 6 193 REFUSED), every `browser/inline` page 467 (438 SAME, 29
  REFUSED): 0 faults, the counts of the last lane plus the two new pages.

**What I learned**

- A holder's contract can only say `outside` for what its function parameter stores in a shared
  cell, and `answer@` for what it answers; the two meet only in the actual function's contract,
  which the caller reads in two places (`flowRenews` and `answerSrcs`) under different use keys.
  Marking the escape where the answer is resolved, from the function's own contract, works for
  every path (held in a list too); marking it where the function flows did not.
- Escape costs precision a direct call keeps (a write with no later read of the cell is refused
  through a holder): #2830. No real root changed verdict.
