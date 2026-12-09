## 2026-12-09 14:37 CET — own3: a bound apart from the work has a cost in memory

Worker `own3-speed`, issue #2847, after the adversarial review of the bound of held items.

**What I did**

- The reviewer made programs that the corpus does not have: thousands of empty lists of a type
  of 2 000 locations, with little work. I ran each on three compilers (the review head, the base
  with #2848, the change).
- The largest finding is the meaning of the decision, not a fault: the old bound (the units
  counted so far and 2^20) stopped a walk that makes many items for little work at 170 MB. The
  bound of its own takes it up to the declaration's budget: judged, with 1.8 GB. No bound that
  does not read the units is small for both that program and the real walk that holds the most
  (`Gpu.Engine`: 3.05 million items for 8.5 million units). I put that to the owner
  (own3-speed-q13) and keep the PR a draft.
- Three findings were faults of my change, and I fixed them. The test at the end of the walk
  counted the run facts, which the old test never saw: one judged program became a limit, and
  another reached twice the bound. The run facts are not counted now. And one test for each root
  of 512 entries cost 3 % in a nest of 190 local functions: the test runs at each 512 new items
  for each frame of the chain now.
- Evidence again on all 3 046 roots: each dump equal, each of the 2 584 245 walks the same units,
  the most that a walk holds 0.26 of its bound.

**What I learned**

- An old rule can do a second job that nobody wrote down. "Items no more than the units" was
  written as a reason that is false, and it also stopped walks of little work from using memory.
  Before a rule goes, ask what else it stops, and measure a program that it stops today.
- The corpus cannot answer that question: its largest walk is at 0.26 of the bound. The
  reviewer's made-up programs answered it in an hour.
- "Never smaller than the old bound" was my argument that no judged program changes. It was
  wrong twice: the base's bound had a second count that the budget does not limit, and my test
  ran at a moment that the old test never had. A claim about a bound needs the moments of the
  test in it.
- A decision with a measured cost goes back to the person who made it, with the numbers.
