## 2026-12-17 23:16 UTC — own3: the kept read's chain test moves to 29 states of one list

**What I did**

- #2852 (the bound of held bytes, #2847): an adversarial review of its merge with the review head found three small gaps in the count. The bound now also counts each layout's cell tree once and the stores of one call's kept reads at their peak (`heldTree`, `heldCall`). No root's verdict changed, no walk counts fewer bytes, and the largest walk is 72.9 % of 2^28. No program that I found gets a different verdict from the new counts. #3004 records that debt. #2852 merged on 2026-12-17. I closed #2847 by hand, and #2776 by hand for #2900.
- #2853 (#2850, step A, the kept read of the write loop): its chain test of 24 states of two lists became a limit again. The cause is a base commit, not the merge: the thinning of the readings of a run (#2965, `9473a8264f`) adds about 4 % to each later round of `loop`. A sweep of 34 base states found that commit. The test now uses `chainOfStates(29, 1)`. On the review head `7a161b9eb3`, 28 states are judged with and without the step, 29 are a limit without it and judged with it, and 30 are a limit on both. The dumps of 3 443 roots are byte-equal except the known `WideFieldConditions` line, and the gates are green.
- E2 (#2904): Cesar took q18 (reuse v1's codes by meaning, plus one new code), q19 (Dict and Set keep the list codes, and the text names the kind) and q20 (`writing_function_refused` for all 745 refusals of a function value).

**What I learned**

- Two ReleaseFast LLVM builds at the same time use too much memory: the harness stopped both jobs. Build one at a time, and give each step of a long job a marker so that a restart skips what is done.
- A speed change in the base can move a "limit before, judged after" test back to a limit. Before you call a test of a step red, run the same chain on the base alone and find the base commit that moved it.
- Do not explain a threshold with a rule that you did not measure ("depends on its size modulo its lists"). Write down the sizes that you measured.
