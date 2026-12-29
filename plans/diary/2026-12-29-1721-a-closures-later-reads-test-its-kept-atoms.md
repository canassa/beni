## 2026-12-29 17:21 CET — A closure's later reads test its kept atoms

**What I did**

- Issue #3331, slice 3 of `plans/shared-runs-readers.md`. A later read of a closure walked the
  captures again for each write, with the write's arm context. The closure's floor already walks
  them once, every arm. Those atoms are now kept for the frame and indexed once by root and entry,
  each key's atoms in the order of the first write for which they are not old. A pair looks up the
  keys of the side with fewer. Where no kept atom reaches a cell of the write, the read reaches none.
  Where one does, the old walk decides.
- Kernel §8 has the rule, §8.1 the as-built note, §9 the new safe check `checkLaterKept`.
- Fixture `ownership/LaterReadsClosureKept`: an erased arm, a live twin and a chain of 8 lines.
- Profile build with no budget, arms form at 128 lines: 77.68 → 33.69 M units, 683 → 137 ms. The
  closure path is 45% → 10.5% of the units. The other four forms count the same units.

**What I learned**

- The kept atoms cannot be the answer when they reach. A meeting keeps only the first and the last
  arm of an atom, so an atom of an arm that the write leaves can look live. The check of core
  failed on that.
- The bar of 4.5× from 64 to 128 lines is not met (5.4×). The later reads that are not closures are
  76% of the units and grow 6×. That is group 1 of slice 4.
- A first test of each key's root by a bit cost more, since nearly every root is on both sides.
- The sweeps found what the gates did not: the safe check counted the index, made at the first
  read, as that read's cost, and panicked on every arms chain of 5 lines or more.
