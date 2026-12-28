## 2026-12-18 16:29 CET — own3: a renewal's old names are checked path by path

**What I did**

- #3024 (blind round IW): the ReleaseSafe beni panicked with "a version entry lost
  its old names" where the ReleaseFast beni refused. The shape: a cell `c`,
  `e0 = ( Ref.get c, 0 )`, `q1 = e0.0`, and a local recursive function that stores
  `List.push q1 7` in one arm and `e0.0` in the other. It also panicked with a record's
  field, a `Maybe` or `Result` read with `?`, `(Just e0)?`, and a cell the function made.
- When: a bisect between 102134e8e9 (the check came in; it refuses there) and
  f08539ac7a found 973600825c (#2962, "keep one name of a cell per run"). Every head
  since then panics.
- Cause: a renewal through a callee's paths (`renewHandleOf`, kernel §13 item 13)
  runs `uniqueThin` on each path's atoms before it joins them. Since #2962 that drops an
  old name that a live name of the same cell covers (`nameCovers`). The path that stores
  the pushed loan and the holder's part names the cell old (the push) and live (the
  part). The live name stayed, which is the pessimistic side. The check ran after the
  join and found no old name. #2962 had moved the check before the location's own
  repeats go, but not before each path's.
- Fix: `checkOldNames` runs on each path's run before that path's `uniqueThin`, with
  `olds` reset per path; after the join only a name `renew_after` makes old is checked.
  `olds` is read only by the safe check and the `held_lost` memo flags, so a release
  build does the same work. Kernel §8, *A run keeps each name of a cell once*, amended
  2026-12-18, and the §9 row. Fixtures `run/RenewPathsOldNameCovered` and its live twin
  (the twin panics the safe build before the fix).
- Class sweep: a version entry is made at four places (push storage, record update,
  `renewHandleOf`, a call's result in `applyAt`). Only the paths branch deduplicated
  between `oldNames` and the check. The other safe-only assertions of `src/own3/` are
  index-against-scan cross-checks or state invariants that no step drops names before.
- The exhaustive generator got family R (holders, `?`, local recursion of one or two
  arms, a cell made inside): 27 334 programs. Head: 14 873 SAME, 12 389 REFUSED,
  72 CRASH (all R, the live recursive programs). Fix: 14 873 SAME, 12 461 REFUSED,
  0 CRASH, TRAP or DIFF. Safe against fast verdicts with the fix: 27 334 identical
  (at the head, 72 differ: the panics).
- Evidence on the fixed safe build: every evidence directory (837 programs), IW's `pr`
  (2 000 SAME) and `iw` (3 000, 2 639 accepted, all SAME, no crash in repair), HQ's `sp`
  (2 000 SAME), IP's `lh2` (757 SAME), the families of fix339 and every
  `browser/inline` page: 0 TRAP, DIFF or CRASH. v3 dumps of 3 455 roots, `dicts` and
  `folds-callbacks` by verdict: no change. The ledger: the same 1 685 demands, v3
  2 447 ms against 2 451 ms. Two Opus agents, a code reviewer and a blind tester
  (4 200 programs), found no other state and no panic.

**What I learned**

- A safe check that guards a dedupe must run before every dedupe of the same atoms,
  not only the last one. A branch that deduplicates its parts first needs the check
  per part.
- `nameCovers` keeps the live name. That can never make a write pass that the old name
  refused, so a missing old name there is a false alarm, not a lost holder.
