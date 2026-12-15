## 2026-12-12 05:50 CET — own3: a list literal reads a cell's handle at its latest version

**What I did**

- Fixed #2969, a wrong acceptance blind round GH found on 5b1503470b. After
  `Ref.set r [ 5, 6 ]`, `List.push (Ref.get r) 9` was accepted in place while a list
  literal that held the handle (`[ r ]`, `[ q, r ]`, `[ { h = r } ]`, `[ [ r ] ]`,
  `case [ r ] of`, a spread, a list stored in a local or a top-level cell) read the cell
  after it: copying `5,6 5,6,9`, in place `5,6,9 5,6,9`. It came in with the first
  cells-in-place commit, 0940798446 (2026-11-20): a build of that commit accepts the
  fault and prints the in-place answer.
- Cause: `Frame.listOf` copies the atoms of its items into the list's root where the
  list is made, but read each item at its own root, the version before the first
  renewal. A record, a tuple and a constructor keep their parts as values and
  `cellsNow` reads them again where they are read, so they were right; a call reads its
  arguments now (`applyAt`). Now `listOf` reads every item and spread now (`cellsNow`).
  `unknownOf` keeps its parts and `cellsNowIn` does not read them again, so it now reads
  them where it is made too (`cellsNowIn`, no share: a caller may be making a run of
  `f.atoms`). The reviewer found no source form that reaches it; no dump changed.
- Kernel §13 item 4, amendment of 2026-12-12, *A list holds its items as they are where
  it is made*. Fixtures `run/CellHandleInListLiteral` and its live twin (eleven forms:
  `Ref.set`, `update`, `modify`, a callee, both arms; contents a list, a record, a
  record's list field, a `Dict`), and the record form on `browser-inline`.
- Evidence: v3 dumps of all 3 327 ownership roots before and after: no verdict changes
  apart from the new fixtures; `run/CellAnsweredClosureLive`'s `mkList` and `mkDict`
  summaries now hold `outside` at the closure's location (the share the closure made
  is flushed before the list reads it), with no verdict change. The ledger on the real
  roots is unchanged (1 603 v3 demands, 1 571 accepted, 32 refused). GH's 312-program
  family: all refused (144 accepted before). A class audit of 38 holder forms × three
  renewals × live/dead: 114 live refused, 114 dead SAME; only list-literal forms were
  accepted before. CR34's and CR35's programs: every live refused, every accepted
  SAME; CR35's `and2.dead`/`or2.dead` are now refused like their control `base.dead`
  (the handle in `[ { h = r } ]` stored in a top-level cell now carries `l2`).
- `run.mjs --mode=both` on the merged head's ReleaseSafe beni: the corpus's 158
  multi-module fixtures and 704 `browser/inline` pages (725 SAME, 86 REFUSED, the
  Worker and managed fixtures and two pages failing in the plain build too),
  `function-values` (374 SAME), `handed-back` (all refused, as before), `dicts`
  (971 SAME), `folds-callbacks` (6 617 SAME): no fault. Warm-cache rebuilds of both
  pairs, each way, equal their cold builds. One adversarial reviewer, 112 live/dead
  twins across every literal, constructor, container, closure, partial application,
  fiber, type dispatch and markup: 112 live refused, 110 dead SAME, no fault.

**What I learned**

- A holder is safe in one of three ways: it is read again at the latest where it is
  read (records, tuples, constructors, closures, joins), it reads its parts now where
  it is made (calls, now lists), or it is made before the write and shares the handle.
  A list was the one construction that copied atoms with none of the three.
- A share's escape is no later read: a holder made after the write must read the
  contents, or nothing compares the write with it.
- Two Debug-build dumps (`run/WideArithmetic`, `run/WideIdiv`) segfault in `call`'s
  recursion before and after the change: the Debug stack, not this slice.
