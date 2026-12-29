## 2026-12-29 01:30 CET — Ball machine: signals hold their own ball

**What I did**

- Merged `origin/master` into #3290 and fixed the three right refusals prec415 found at
  `Physics.beni` 299 the way the messages say: `Physics.ownBall` copies a ball and its trail, every
  signal holds one (`Exited` too, which held the world's ball itself), and `snapshot` uses it.
- Counted the refusals on the merged head again: 14, each pinned with its issue. Machine 43-58 and
  159 and Main 34 are kernel §13 item 11 (#2589's closure half, #3288); Main 61 is a budget limit
  (#3293, #3298); Physics 299 (2) and Machine 103 are new false alarms, #3315 and #3316.
- Moved Conduit to its own pull request from `master` and merged that branch back here, so this
  draft holds only the Ball machine.

**What I learned**

- Fixing a right refusal can show the next false alarm at the same place: 299 went from "two
  places" to `escaped`, and the escape bit comes from `spawn` pushing a fresh ball onto the world's
  list (each of a list field in `Ball`, an empty `[]` literal and a fold is needed to see it).
