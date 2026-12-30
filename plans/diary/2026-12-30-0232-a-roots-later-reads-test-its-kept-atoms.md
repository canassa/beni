## 2026-12-30 02:32 CET — A root's later reads test its kept atoms

**What I did**

- Issue #3349, slice 6 of `plans/shared-runs-readers.md`. A later read of a whole local root
  walked the root's runs again for each write. From the root's third whole later read, the atoms
  of every entry's run are now kept for the frame and indexed as a closure's are (#3344). Where no
  kept atom reaches a cell of the write, the read reaches none; where one does, the walk decides.
- Kernel §8 has the rule, §8.1 the as-built note, §9 the safe check `checkRootKept`.
- Fixture `ownership/LaterReadsRootKept`: an accepted chain and a refused twin; its golden is
  master's.
- Profile build with no budget, arms form at 64/128/200 lines: 6.23/33.79/108.71 →
  4.08/18.93/56.94 M units. The other four forms count master's units. Peak memory of the arms form
  at 200 lines 69 → 99 MB.
- The nested arms of depth 10 are judged now; the limit tests of `check_test.zig` take depth 11.

**What I learned**

- The first sweep crashed 239 programs on the safe check's cost bound. A read of a part reads
  fewer runs than the kept atoms hold, and a small write was looked up atom by atom where no key or
  few were live. The gates would have found it too, in `run/`.
- Kept from the second read, the other four forms counted up to 2% more: their roots are read twice,
  and the copy and the index were for one read. From the third, they count nothing more.
- Where the budget runs out inside a pair, the pair says "reaches", and the demand is a
  `later-use` beside the limit (#3355).
