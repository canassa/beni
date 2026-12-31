## 2026-12-30 20:39 CET — attribute the red test-perf scenarios

**What I did**

- Attributed each red `test-perf` scenario of master 18f478af2c (#3413) by bisect over Debug
  builds, with each commit's own scenario flags. None is a toolchain effect: Zig 0.17.0 gave the
  same five (lane zorg445), and every one is red in Debug builds made with Zig 0.17 too.
- *A chain of lambdas*, *`==` across alternating method boundaries* and *a doubling record under
  annotations* turn red at the merge of #3121. For the lambdas the work did not change; a floor of
  1.6 G instructions left, and the ratio now shows the cost that was there. The other two did not
  run the ownership checker before #3121, and it is superlinear on both shapes. Written on #3271.
- *Interface writing per constructor*: #3305 calls `ctorSites` once per constructor, and each call
  scans the whole module. #3416.
- *The most for any module*: after the later-read floors of 2026-12-29, 72 chains are needed to
  reach the module cap, and they cost 2.4 times the instructions 18 chains did. #3417.
- *`locals-after-limit.dead`*: d6000f1bc0 made a limit in a module that writes nothing a clean
  check, and changed `check_test.zig`, but `ownership_programs.sweep` still expected the limit.
  Each sweep program now has its own verdict. Its time bound is unchanged (1.5 s of 2 s).

**What I learned**

- A ratio of raw instruction counts includes the process floor. When the floor drops (here, core
  was no longer walked in every process), a scenario can turn red with no change in its own work.
  Take the floor away before you call a ratio a regression.
- The 2 s scenario stops at its first program that answers wrong, so one wrong verdict hid the
  red time of a later program.
