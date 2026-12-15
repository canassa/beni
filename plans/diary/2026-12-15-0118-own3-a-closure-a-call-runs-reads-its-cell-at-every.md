## 2026-12-15 01:18 CET — own3: a closure a call runs reads its cell at every version the call shows

**What I did**

- Fixed #3001 (blind rounds IC and HU), a wrong acceptance under `--ownership=v3`: a callee renews a
  cell it holds (`Ref.set`, or `Ref.update`/`Ref.modify` storing a copy), then runs a closure that
  captured the same handle; the closure reads the contents through its capture and keeps them (another
  cell, a `Dict`, a record, a nested list, a cell of a cell, a `Deferred`, a `Queue`, its answer); the
  caller then writes the contents in place. v3 read the capture at the version before the call, so the
  version after it named the callee's new list as the frame's alone.
- Dated it by building old commits: accepted at b3476bdc45, before #2977 (c9eab39507^) and at the #2698
  fix (d2da7e2988); refused at b7b23c6ba5^ and accepted at b7b23c6ba5 (2026-11-20), the commit that let
  a closure write a captured cell. So it is as old as kernel §13 item 11, not a regression of the
  recent item-12 fixes.
- The fix (`Frame.duringCells`, `duringEnd`, `duringAfter`): at a call whose callee renews a cell the
  frame follows, the cell's latest is, while the call's operands flow, a version during the call that
  holds what it holds now plus every source of the renewal there, held or parked (expanded with the
  call's key, so a list the callee makes is the root the version after the call names); it gets its
  latest back before the call's marks, writes and renewals; and until the call has read its answer it
  reads as the join of the version after the call and that version. Kernel §13 item 11, amended
  2026-12-14 (#3001).
- A first version judged the noted closures again after the renewals (renewals of other captures,
  escapes, the answer). The adversarial reviewer found five routes it missed, all through the
  closure's own parameter or another function (`k d` with `λd → Ref.set d (Ref.get a)`, `k2 (k1 ⊤)`,
  a partial `Ref.set b _`, a `put` function the callee hands the closure). Reading the cell during
  the call wherever a capture is read covers them without a list of routes.
- Two fixture refusals came from flushing pending shares early in `duringCells`; it now flushes
  nothing and skips a cell with a share pending.
- Fixtures: `run/CellClosureReadsRenewed` and its live twin (31 forms), `browser/inline/
  CellClosureReadsRenewed` and its live twin; v2-known entries for them.
- Opened #3002 for the precision cost (run-then-renew is refused: no contract orders a renewal and a
  run).

**What I learned**

- A Zig `for (xs) |*x| if (c) {…; break;} else …` puts the `else` on the `if`, not the `for`: on an
  empty list nothing ran, and the whole fix silently did nothing on the first try.
- Flushing `share_pending` earlier than the walk would changes verdicts elsewhere (a `parkedHeld`
  check read the share before its time). Code inserted into `applyAt` must not move a flush.
- Six holes in a week in how items 11–12 order what happens inside a call around a cell: the caller
  sees a callee as two snapshots (entry, exit) plus flags; each hole was an intermediate state. See
  the recommendation in #3001's closing comment.
- Evidence on the final binary: gates exit 0; v3 dumps of all 3 421 ownership roots differ only in the
  four new fixtures; the ledger's v3 verdicts on the real roots are identical before and after;
  `rtr.mjs` 3 456 and a wider grid of every route (5 760) have 0 faults and every live refused;
  `ic.mjs` 2 000 and `sp.mjs` 2 000 all SAME; `wpr.mjs`, the HQ/HS/CR45-47 probes, the multi-module
  corpus fixtures, every `browser/inline` page and the `handed-back` sweep have 0 faults; the `dicts`
  and `folds-callbacks` sweeps give the same dumps as before the fix.
