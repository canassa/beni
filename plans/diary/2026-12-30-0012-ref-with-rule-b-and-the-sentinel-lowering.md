## 2026-12-30 00:12 CET — Ref.with, rule (B) and the sentinel lowering

**What I did.** Slice R2 of the `Ref.with` change (#3339, part of #981). Core's `Ref` gained
`with : cellread Ref a, cellborrow pure (a → b) → b`. The word `cellborrow` is new in the walk's
column. In a contract it is `Fn.borrow`, and `cellmodify`'s function carries `Fn.pair_apart`. The
frame judges a function handed under either at the use (`Frame.borrowAnswer`): a part of the lent
contents in the answer is `borrow_escapes`, "VALUE KEPT FROM A CELL", in §14's shape. The emitter
writes `Ref.with`, `Ref.update` and `Ref.modify` in place (`Lower.refOperation`). It reads `c[0]`
once, compares it with core's frozen `taken`, and for `update` and `modify` stores `taken` before
the function's body runs. A lambda written at the call becomes its body, and no closure is made.
`taken` and `stale` are core-private, imported by printed name as `core/List`'s `unsafeGet` is.
Fixtures: `run/RefWith`, `run/RefModifyTakes`, `run/RefUpdateThrows`,
`check/bad/inline/RefWithKeepsContents`, `emit/core/RefWith` and its release twin, and `with` in
`check/good/RefUpdateDebug`.

**What I learned.**
- A known function's contract is written at its own type. `List.copy : List a` answers its type
  variable, so `Ref.with r List.copy` of a `List Int` looked like it kept the contents. The use must
  read the answer at the type the call hands (`Frame.handedAt`, the cover of the function's layout
  by the argument's).
- Core's own `update` stores `taken` before it runs `f`. The false-word comparison saw "a value it
  did not hold at the call is in the cell" at the run. For a `pure` function that is no news to a
  caller (`Check.falseSwitch`, `purePar`).
- A record of scalars that is in both parts of a `modify` pair is no hazard on a chain that copies
  records. So a borrow line whose part is field slots alone is a record's line, which stops a build
  only where record writes are judged. The todo server's `( made, { todos = [ …, made ] } )` stays
  accepted on `node`.
- Inlining a lambda must place the record reads that the channel puts where the closure is made
  (`placeHoists(f, 0)`). Without that, `browser/inline/LogCommandContext` panicked.
- The adversarial reviewer found two defects, and both are fixed with fixtures. The in-place
  lowering bound the function argument before it ran the cell expression
  (`run/RefArgumentsInOrder`). A `modify` pair that answers, in one part, what a frame's function
  parameter makes of the contents was not carried to the caller
  (`check/bad/inline/RefModifyPairParameter`).
- Rule (B)'s pair half refuses `Ref.modify r λl → ( l, l )`, which master accepted through the loan
  rules. Two fixtures that master accepted are now refused (`run/FoldEmptyAccAnswered`,
  `run/CellCaptureFreshThroughHolder`). Seven live twins gain `borrow_escapes` lines, and
  `ownership/LoanNames` gains one line. I stopped and reported this. The manager accepted it as
  the kernel says: the two run/ programs now answer `( o, [] )` and `( l, List.copy l )`, and both
  forms are refused cases in `RefWithKeepsContents`. Report 172 has a dated note.
- The reviewer's aside, `no && Ref.modify r …` refused on master too, is #3353.
