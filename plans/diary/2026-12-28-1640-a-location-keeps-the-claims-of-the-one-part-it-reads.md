## 2026-12-28 16:40 CET — A location keeps the claims of the one part it reads

**What I did**

- Fixed #3285. `List.map2` to `map5` read their elements with `traverseAt`, as `map` does, and meet its obligation at each call.
- Fixed #3286 and #3287 in `src/own/Frame.zig`.
  - At a call whose arguments are not apart, `argsDuplicated` now keeps the parts it tests and the pairs that can share a cell (`DupArgs`).
  - Each read of an argument during an entry's expansion marks the parts it reaches (`fromArg`, a mirror of `argEntries` and `leavesOwnWalk`).
  - An entry that reads no two sharing parts keeps the callee's claims.
  - A large set (more than 64 atoms) gets its pairs from `runsShare` when the first entry asks.
  - Kernel §4.4 *The parts a location's cells come from* and §6 rule 10 are amended.
- Added eight safe/live fixture pairs under `run/` and the sweep generator `bench/ownership-sweeps/arg-places.mjs`.
- Split the skill's fold section into `references/list-folds.md`, because `lists.md` reached its 300-line limit.
- The Ball machine (#3290) clears 13 of its 20 pinned refusals, Physics 377. The 7 at Physics 299 and 314 have another cause, which I opened as #3300.
- PR #3303. An Opus reviewer found no soundness hole. It found a latent walk gap, two costs, uncounted loops and two doc errors; I fixed each one except the `checkSharedRun` comparison, which I answered on the PR.

**What I learned**

- A part-reading must mirror exactly what the atom read covers, kid for kid. A walk by value labels was unsound against holes, `Loc.all` and fallback entries. Re-deriving the same `argEntries` and walking as `leavesOwnWalk` does is the faithful version.
- A precision gain that depends on the expansion's state needs care in every cache of a run. A shared run made by a single entry, which notes no parts, must not serve a later entry that is not single.
- Two goldens moved to accepted (`BesideTupleHelper:37`, `ListGetSetShared`'s `copyTo` slot). Both were writes their own headers had already called safe.
