## 2026-12-08 06:30 CET — own3: a cell that holds the answer is a second holder

**What I did**

- Fixed #2833, a soundness hole of ownership v3 in the shipped `browser-inline` build, found by
  code reader CR25. A function that stores what it answers in a cell it is handed, and answers
  it, passed as "own" where a holder writes the answer: a helper that writes what its function
  parameter answers (`editAns f c = List.push (f c) 7`), or a fold over a list of cells that hands
  each run's answer to the next run. The holder wrote in place a list the cell still held.
- When it came in: the fold form (`List.foldl [ r, r2 ] [] λc acc → …`) came in with
  0940798446 (2026-11-20, "write a cell's contents in place under v3"); its parent 41fafa9712
  refuses it, and it is wrong at e22c75218e and 3b8690b3ec too. The helper forms are refused at
  those and wrong from 9709328bf3 (#2550, "a function may write what its
  function parameter answers"), which sends that write to the same `answerOwn`.
- Cause: the readers of "does any other holder of the same contract name this source" each read
  their own subset of the contract. `freshOwn` read the renewals; `passesOn` (the answer of a
  function handed or captured) read none; `answerOwn`'s parameter source read none either (a fold
  callback that stores its own written accumulator, a hole the brief did not name); and the
  others compared the entry alone, so a cell holding a location above the asked one was missed.
- Fix: one relation, `srcMeets`/`namesSrc`/`renewNames` in `src/own3/Frame.zig`: the same kind
  and parameter, function or site, at the source's location or above it. `freshOwn`, `paramOwn`,
  `passesOn`, `answerOwn`'s parameter branch, `storedInParam`, `handsSrcOn` and `keepsParam` all
  read it. Below is deliberately not counted: a part is its own question at its own entry, so a
  cell that keeps a copy (`List.copy p`) is no holder of `p`; a deep write still asks the items,
  and a shallow copy whose items the next run writes stays refused.
- CR25's U1 (two closures of one lambda share a `followed_caps` entry): fixed at the name rather
  than argued unreachable. Each judgment keeps the closure's run of captures (`Code.caps`); a
  second closure that meets the name makes it shared (`noteCapture`, `followedCap`).
- Kernel §6 rule 8 amendment *Every holder the contract names*; §13 item 9's `followed_caps`
  sentence.
- Fixtures: `run/StoredAnswerHandedBackLive` (15 forms: captured, handed, `Ref.modify`,
  `Ref.update`, a chain and another name, an item, `List.foldl`, `List.foldr`, a fold the program
  writes, the written accumulator, the whole list with its items written, an item, a shallow copy,
  a record and a `Dict` in the cell) and its dead twin `StoredAnswerHandedBack` (the cell keeps a
  copy); `browser/inline/RecordStoredAnswerHandedBackLive` (3 record forms) and its dead twin. Each
  live form was accepted and wrong at 09e6c67d03; each dead form is accepted and SAME now.
- Evidence: v3 dumps of all ownership roots before and after: no verdict changes (only the four new
  fixtures, and two Debug stack-overflow dumps whose addresses differ). Ledger `--roots=real`:
  identical. CR25's, CR24's and blind rounds EN, ER, ES and ET's fault programs: 0 TRAP or DIFF
  (8 TRAPs before). `run.mjs --mode=both`, 0 faults: `folds-callbacks` 30 300 (6 421 SAME,
  23 879 REFUSED, as before), `handed-back` 2 592 (all refused), `dicts` 7 164 (971 SAME; the 232
  refused dead twins are refused at 09e6c67d03 too), the 471 `browser/inline` pages (440 SAME).
  `zig build gates` exit 0.
  One adversarial reviewer: no soundness finding in about 100 programs, 31 of them wrong before
  the fix and refused now.

**What I learned**

- A relation that several readers need must be one function. Each reader here had been patched
  for the case of its own issue (#2829 gave `storedInParam` the renewals, report 118 gave
  `freshOwn` the renewals, nobody gave `passesOn` any), and the gap was the reader nobody patched.
- The first version counted a holder of a location below as well. It refused `Ref.set c (List.copy
  p)` with `p` answered, a safe program; the dead twin caught it. The other first dead twin,
  `List.copy` of a list of lists whose items the next run writes, was not dead at all: it was a
  new live form.
- Precision debt, on purpose: an answer stored in a handed cell is refused even where nothing
  reads the cell again (CR25's seven dead twins, #2836), the cost `freshOwn` already pays.
