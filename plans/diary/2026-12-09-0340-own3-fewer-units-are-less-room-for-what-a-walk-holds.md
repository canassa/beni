## 2026-12-09 03:40 CET — own3: fewer units are less room for what a walk holds

Worker `own3-speed`, issue #2746. This entry adds to the entry of 02:41.

**What I did**

- Took the adversarial review of the change "a read of one location's leaves is one call". It
  found programs that the base judges and the change made a limit: 600 empty lists of a type of
  2 000 locations after a chain of calls. A walk may hold no more items than its units and 2^20,
  so a walk that counts fewer units has less room; and the test runs at each 512th call, so one
  call fewer moves the calls at which it runs. One of its programs needs only the second effect:
  the units differ by 3 520.
- Kept the change for the budget and gave the bound of held items its old count back:
  `heldTick` counts the call that `leaves` no longer counts, in `Mod.held_extra`, which is kept
  for each declaration over its rounds as `steps` is, and it counts the call for the 512 too.
- Checked it with a print of the held test in both compilers: in each of the 2 584 245 walks of
  the ownership roots, the largest part of the bound that the walk holds is the same number on
  the base and on the head. The units are those of the first form (18.8 % fewer).
- Made the reviewer's two programs a test. Its files took 5 to 6 s each in the type checker (a
  record alias of 1 000 fields at 600 annotations); with a nominal type around the record they
  take under 1 s and keep the property.
- Opened #2847 for the cause, which is in the base: an item is not always a unit.

**What I learned**

- "No walk counts more units" is half of "a judged program stays judged". Each test that
  compares something else with the units is the other half: here the bound of held items. Before
  a change that lowers a count, find each reader of that count.
- A test that runs at each Nth event depends on each event that is counted. A change that
  removes an event moves the test, also where the sums are almost the same.
- My evidence over the roots could not see this: no root is near the bound (the most is 385 of
  1 000). The first form of the change had equal dumps, fewer units in each walk, and a real
  fault. A reviewer that looks for the edge of each limit finds what the corpus does not hold.
- The sharpest check of a fix that claims "the same as before" is a print of the compared value
  in both compilers and a comparison of every line, not only of the verdicts.
