## 2026-12-29 02:39 CET — later-read floors land as a stopgap

**What I did**

- Part of #3298 and #3277. I took fix416's later-read floors (without its top-level join memo), as
  runs418 rebased them on 12640d3eea. In `finishDemands`, a later read whose floor (the atoms any test
  can read of it, in 16 groups by root and entry) holds no root and entry of the write, or only old
  names for it, is passed over. Kernel §8 has a dated note, and §9 has a row for `checkFloor`.
- The adversarial review found a real hole: a floor read one level of an answer's bases, but
  `rootReach` and `atomsReach` read two. `g (g xs)` then hid `xs`, and the push of `xs` was accepted.
  The safe build panicked in `checkFloor`. Fixed: `LaterReadsFloorAnswerBase` pins it.
  `LaterReadsFloorKept` pins four live twins (a tuple, a join, a field, a closure): a mutant that
  ignores a part's floor accepts all 144 of their refused writes.
- Also from the review: a quiet `runOld` stored run facts, so the safe and release budgets could drift.
  A closure floor could call `capVal` on a capture that was not bound yet. Each answer base's floor is
  now made once (`WideFieldConditions` slowed without it).
- The first gates run stopped in about 70 fixtures. `checkFloor` walks pairs that no step walked, so
  its quiet walk built nodes (`cellsNowIn`) and locations (`Loc.proj`). It now walks only reads of
  parts of roots (`floorWalkMade`). The rest is debt: #3317.
- The module-cap program needs 72 chains of 400 writes now (18 did before; 56 together stay under the
  cap). It takes 6.8 s on the gates' ReleaseSafe beni, against 2.3 s before, and 1.0 s on ReleaseFast.
  `test-perf`'s chains go to 80 lines.
- Measurements, ReleaseFast on a quiet azathoth, `ownership_module` ms, master → head:
  - 32 lines: 24–29 → 19–22
  - 64 lines: 103–109 → 79–83 (arms 56 → 54–56)
  - 80 lines: LIMIT → 127–137 (arms 106 → 105–107)
  - 88 lines: LIMIT → 155–163 (arms LIMIT → 132–133)
  - 96 lines: LIMIT on both
- Sweep, master 12640d3eea against head 279615c1ce. It used every generator, the corpus and the chains
  at 4–128 lines with live twins: 151 994 programs, `run.mjs --mode=both` and the oracle. The only
  verdict changes:
  - 18 LIMIT → SAME: 14 chains, 4 `constructor-loops` dead twins.
  - 18 LIMIT → REFUSED: 12 live chains, 6 `constructor-loops` live twins.
  - In the oracle, those 36 go from PLAINFAIL to SAME or to not judged.
  - Faults are unchanged.

**What I learned**

- A quiet check may only walk again what a loud step already walked. A cross-check of a pair that the
  fast path skips cannot use the walk it skipped unless that walk builds nothing.
- A floor has to cover the deepest reader: `atomsReach` reads an answer's base inside `rootReach`'s
  base read, so the floor of an answer root is two levels deep.
- runs418's patch had never been through the gates. About 70 failing fixtures and two tests showed more than its measurements did.
