## 2026-12-23 09:56 CET — Set's writers get write-set rows

**What I did.** Issue #3104, part of #2569. `Set`'s five in-place writers
(`insert`, `remove`, `swap`, `insertAt`, `sortBy`) now have rows in
`src/writes/Core.zig`, applied by `applySetRow` in `src/writes/Writes.zig`.
Each row is the `Dict` row of the call that `core/Set.beni`'s body makes,
seen through the `Set` constructor: the storage is `p.Set#0`, and the answer
is `Set` of the `Dict` row's answer. `write-sets.md` has an amendment dated
today. `writes/SetEdits` pins the dump of each row, and
`browser/inline/SetHoleRefreshes` (with `.sanitize-lists`) shows a hole over
a model set refresh after each writer. The known-gap list of the core-writer
test in `check_test.zig` is gone; the test now counts 19 writers with rows.

**What I learned.** The page could not be made red. Before the fix the dump
of each key was `value ρ.tags ≈`: a `Fresh` set stored at a field is still a
`value` write of that field. So the hole refreshed in the plain build, and
also with the sanitised page leg switched to the in-place oracle
(`--lists-in-place`, a local edit that was not committed). The gap was one
of precision, not of soundness: after the fix the same keys are
`node ρ.tags; node ρ.tags.Set#0 ⟨grow⟩` and so on, the tags a `Dict` field
gets. The page is a guard for when #2569 makes `Set` writes in place: a row
that says less than its writer does would leave that hole stale. Pages have
no in-place oracle leg; only `run/` fixtures with `.sanitize-lists` get one,
in the release part.
