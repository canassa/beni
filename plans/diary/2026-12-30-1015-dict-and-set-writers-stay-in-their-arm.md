## 2026-12-30 10:15 CET — Dict and Set writers stay in their arm

**What I did.** Lane sound447 probed #1034 on master. A `Dict.insert` or
`Set.insert` in a hole of a branch arm was total (`foreign pure`), so the
browser-inline lowering ran both arms' calls ahead of the branch. No wrong
answer came of it: the ownership checker saw the eager calls and refused
the program, where the list twin (`TotalCallBranchOwnership`) passes. So it
was a false refusal of a safe program, not a soundness hole. `Totality` now
treats core's `Dict` and `Set` writers as it treats the list writers
(`WritesCore.dictWriter`, `setWriter`): not total, and core's own callers
exempt. The page `browser/inline/TotalCallBranchDict` was refused before and
runs now, `2 2` in each arm.

**What I learned.** Through a helper or a `let`, the list version is refused
too (a different rule), so the direct hole is the only shape where the two
kinds disagreed.

Two refusal fixtures pinned the old behaviour: `HoleOnceDispatchLive` and
`HoleOnceEagerArmsLive` were refused only because a `Dict.insert` was
total. Both are accepted now and run the same plain and sanitised, so they
became `HoleOnceDispatchDict` and `HoleOnceEagerArmsDict`, accepted pages
with transcripts. `boundary.md` names them, and says why they changed.
