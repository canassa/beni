## 2026-12-08 19:21 CET — fact 3 lost a site in a cycle of linking copies (#2317)

**What I did.**

- Issue #2317: `--release` stopped with `fact 3 walked in another order reaches another
  fixpoint` on a callback that goes through three wrappers or more. The check was right. The
  points-to analysis of the release optimiser (`src/js/Spec.zig`, `Pts`) lost a flow.
- Cause: `feedSummary` skipped a site when the source of a linking copy edge held the site, and
  `aliasSummary` used the same kind of test. In a cycle of linking edges each var holds what the
  others hold. A site that entered the cycle along an edge that does not link, while no var of
  the cycle had a field summary, was folded by no summary. The moment at which the summaries
  were made decided it, thus the walk order did.
- Contract first: `backend.md` §9, *Field summaries*, has the amendment of 2026-12-04, with the
  soundness argument and the measured cost.
- Fix: `VSet.own` records the sites that a var took by no linking edge while the var has no
  summary. `feedSummary` folds those sites. `aliasSummary` also asks that `own` is empty.
  `VSet` stays 64 bytes.
- New safety check `Pts.checkSummaries`, in the same 1 500-node window as the order check: the
  summary a var reads through must hold every site of the var that did not escape. The order
  check is unchanged.
- Fixtures `run/SpecializeSummaryCycle` (the issue's program) and
  `run/SpecializeSummaryCycleThree`. With master's `Spec.zig` the two stop with the panic. With
  the fix the two builds print `2,11`.
- Evidence on master `c6b5b67f67`: the corpus walker made 6 620 builds with master's safety
  compiler and with the fix's. 6 618 have the same bytes, exit code and diagnostics. The two
  that differ are the new fixtures. `bench/corpus` and the 22 `workers/` projects have the same
  bytes.
- Cost, ReleaseFast: Conduit 1 155M instructions before and after, `spec_pts_set_words`
  72 589 → 74 403. `bench/corpus` 462M → 461M.

**What I learned.**

- "Which var holds the value now" does not answer "which edge brought the value" when the copy
  graph has a cycle. Record how a value arrived at the moment it arrives.
- The order check compares two solves. It sees a lost fact only when the two orders do not lose
  the same one. A probe with the new check found the lost site in four corpus builds on master:
  the two new fixtures, and `run/SanitiserEtaWideTuple` and `run/SanitiserEtaWideTupleApart`,
  which pass on master. A check of one solve against its own invariant sees more.
- The first version of the fix failed the unit test `a site of its own gives a var its own
  summary`: it moved a fold to the end of the sweep. I changed the fix and kept the test:
  `joinNow` records the site before the split, so the new summary folds it at once.
- I found no program where the program order loses the flow. A wrong release build without a
  panic stays possible only in theory, for a program of more than 1 500 nodes.
- The corpus walker starts the compiler with a cleaned environment. A shim that stands in for
  the compiler must have its settings in the script.
- A byte comparison walk on a machine that swaps is incomplete, and the totals do not show it:
  cases stop at the 120 s guard. My first walk on the new base compared 3 736 builds of 6 620.
  Compare the count with the last full walk before you quote a walk.
- The whole `zig build test-perf` does not fit the 10 GB cap of heavy-run on master: one
  compiler process reached 10.4 GB. Two checker scenarios are red there (#2390). I ran the
  specialisation scenario alone.
- The harness can stop a background job when the machine is low on memory. A marker file for
  each finished step let the second start skip the finished steps.
