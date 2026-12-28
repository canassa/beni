## 2026-12-09 13:23 CET — own3: the bound of held items has its own count

Worker `own3-speed`, issue #2847, the owner's answer to own3-speed-q10: "Count the held items at
their source in a counter of their own, and bound it apart from the work units."

**What I did**

- Read the answer three hours late: it came in the same minute as the answer to another question,
  and I looked only for that one.
- Made the bound of what a walk holds the declaration's budget and 2^20, fixed when the walk
  begins. The test runs at each 512 new items of a counter of its own (a new value with its arms
  or parts, a new root with its entries) and when the walk of a declaration ends. The device of
  #2848 for the old bound (`heldTick`, `held_extra`) is gone.
- Evidence on all 3 046 roots: each dump is equal, each of the 2 584 245 walks counts the same
  units, and the most that a walk holds is 0.26 of the new bound (0.39 of the old).
- Ran the hand-made fault that the kernel names (65 536 uncounted items for each join that
  `reroot` makes). First form of the counter (a new value counts one): the limit came at 51
  million items for a bound of 34.6 million, because a value can come with many arms. With the
  arms and parts in the counter: at 34.8 million.
- The same fault at depth 9 is no limit now (33 million items, 593 MB); the old bound stopped it
  at 2 million. That is what "apart from the work units" costs, and the PR says so.

**What I learned**

- Read every open answer at each check, not the one that I wait for.
- A bound that reads a running count has two parts: the number and the moments of its test. The
  owner's sentence names both ("a counter of their own", "apart from the work units"); a bound
  that only changes its number still moves when a call goes.
- Run the fault that the old text names against the new code before the review. It showed in one
  run that my counter missed the arms of a value.
- A test with a 10 s limit for a program of 7 s fails under machine load. Time the program on base
  and head before the failure is read as a finding.
