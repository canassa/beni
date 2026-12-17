## 2026-12-17 09:33 CET — own3: a play loses no event of the frame's own

**What I did.** Fixed five holes in the moments code of `src/own3/` (kernel §13 item 11,
amended 2026-12-16), with a dated amendment of 2026-12-17:

- #3006: `playParks` played a callee's park of no handle only where the frame had a writer
  or followed a cell parameter, so a wrapper whose parameters are functions (`f k = g k`, a
  second level, a local wrapper, another module's helper, a partial, a method) dropped its
  callee's late park. Now played in every frame. A known closure that a call runs within
  (`captureCells`) now plays its moments also when it writes and renews no capture, and
  flows its captured functions between its early and late parks (they came after its
  renewal, so the frame's own run came after the park it preceded: code reader CR48's U1).
- #3008: `Play.ran` now holds where the run is code the frame does not see (its own
  function parameter or capture, a held function, unknown code), and a function run more
  than once notes its writes after an earlier park and before a later one.
- #3007: a closure run within a call reads its read-only captures at the run's state.
- #3010 (found by this lane's cross sweep, accepted at f08539ac7a too): a callee that holds
  the caller's function's answer across a park and reads it after. A park of no handle now
  names those answers in its `after`; a writer's in-place write of them at the park is refused.
- #3009: `publishMoments` found the kinds before each event by comparing every kind with
  every event: cubic in run function parameters. Now one comparison per pair of events;
  600 run parameters 7.97 s → 0.11 s (ReleaseSafe).
- CR48's U2: the renamed hold of a run play is noted only where the run is caller code.

Fixtures: `run/CellRunThenParkWrapped`, `CellRunWithinWritesAfter`, `CellRunReadsWrittenFresh`,
`CellParkHoldsRunAnswer` and their live twins; `browser/inline/CellRunWithinWritesAfter`,
`CellRunReadsWrittenFresh` and live twins; a `test-perf` scenario for #3009.

**What I learned.**
- A guard that saves work by skipping an event is a soundness decision: every "played only
  where" in the play code needs the question "can a caller need this event" asked of it.
- `tests/blackbox/ownership-v2-known.txt` passed 4 MiB with this slice's lines, and the
  harness read it with a 4 MiB limit and `catch ""`: every known difference went missing at
  once. The limit is now 16 MiB and a read error fails the test.
- The adversarial reviewer found the first #3010 rule refused safe programs twice (an
  answer dropped or read before the park; a fresh list mapped from it). Ordering reads of
  the park's own time by when they were noted (`uses0`) fixed the second.
- The first reach-based answer read put `platforms/browser-base`'s `Gpu.Batch` over its
  work budget (LIMIT on four declarations, a gate failure in `browser/gpu`); the per-root
  dump comparison caught it, and a build of each earlier binary found the change by
  bisection faster than toggles in a copy of the tree.
