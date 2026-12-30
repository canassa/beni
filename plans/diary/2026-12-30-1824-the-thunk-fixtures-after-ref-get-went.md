## 2026-12-30 18:24 CET — the thunk fixtures after `Ref.get` went

**What I did.** I merged master into #3377, which brought #3379 (`Ref.get`
is gone, `Ref.with` borrows) and the move to Zorg. The live fixture held a
loan with `Ref.get` across a thunk read. Now a loan lives only in the pure
function `Ref.with` hands it to. So the same hazard became an impure thunk
read inside that function, and the effect checker refuses it first:
`check/bad/ThunkReadInPureCallback`. On master it checks with no
diagnostic. The pure twin `run/CellThunkReadSwitch` reads inside `Ref.with`
and prints the same in dev, release and sanitised. `ThunkReadRunsEvidence`
reads its counter with `Ref.with counter identity`. In release, master
prints `0 0 0 0 0` and the branch prints `1 2 3 5 7`.

**What I learned.** `Ref.with r identity` on a list is refused (`VALUE KEPT
FROM A CELL`), so a loan can no longer outlive its callback. Since #3379,
the ownership half of #2834 can only be reached through the effect
checker's purity rule. The `Frame` switch point stays as the walk's answer
when the read is not inside a borrow.
