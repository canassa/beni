## 2026-12-03 17:10 CET — release keeps a discarded binding a kept one reads

**What I did.** Fixed #2748 on the v3 branch. The release in-place build of a
program with a discarded `case` (a block statement) and an in-place record
write in one arm read the scrutinee temporary that nothing declared. Cause:
`Lower.discard` lists the statements of a pure discarded value in
`pure_discards`, and `Opt.runKeeping` dropped each listed statement unless it
held a store. The arm's `if` held the store and stayed; the `const $t =
List.head …` beside it went. It was not the inlining rules. A first fix in
`Lower` (list the statements only when none holds a store) was not enough:
the adversarial reviewer showed that the release specialiser changes the
statements after lowering. It writes a callee's store into a listed arm,
and it moves an arm into the enclosing list when its test folds. The second
form throws even in a plain `--release`. The fix is now in `Opt` only. A
listed statement goes only when no statement that is written reads what it
binds or assigns (`keepRead`, by a second tally `kept_uses` of the reads
outside listed statements), to a fixpoint per top-level statement. A
listed statement of the module body that is not an expression statement is
kept. `backend.md` §4 *A discarded value is a statement* has the amendment.
Fixtures: `run/DiscardedCaseStoreRelease` (in place),
`run/DiscardedCaseInlinedStoreRelease` (in place, specialiser inlines the
store), `run/DiscardedCaseFoldedArmRelease` (plain release, folded arm) and
`emit/release/inline/DiscardedCaseStore`. All four failed before the fix.

**What I learned.** A first version of the `Opt` fix left the reads inside
listed statements out of `uses` itself. The gates passed, but the sweeps
found two plain-release regressions: the use-finders (`ownUses`,
`findUse`, …) still walk into dropped statements, so a rule saw one use,
found it in a dropped statement and dropped a binding that a live statement
still read. Every rule must keep the count it was written against; a new
question gets a new tally.

 `master` has both defects: its `--records-in-place
--release` (v1) and its `browser-inline --release` emit the same dangling
name, and its plain `--release` throws on the folded-arm program. A dangling
name in release output usually resolves to some top-level binding by chance,
so a run fixture fails only if the bindings in front put the name on a
`null`. That is why the fixtures carry extra bindings or parameters, and why
the emit golden pins the shape.
