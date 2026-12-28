## 2026-12-14 00:48 CET — own3: climb each location of a layout once

**What I did**

- Fixed #2986 (blind round HH): `c = Ref.make (Ref.make (… [ 1 ]))` nested `n` deep in one
  expression took about n³ time and more before its limit (800 deep: 21 s, 1 200 deep: 135 s,
  ReleaseFast), and the budget did not stop it. The verdict, a limit past about 300 deep, was
  right.
- When it came in: with cells in v3 (0940798446, 2026-11-20), which added `Frame.innerOf`. The
  copied paths of `Loc.Table.reps` are from the prototype (2cdaac2079) and `cover`'s climb for a
  deep level from 43a81fe4cd; the nested cell is the first shape that makes all three grow.
- The cause, found with gdb as a sampler, callgrind and massif, in three layers:
  1. `Frame.innerOf` tested each pair of a handle and an entry by a climb of the location trie
     (`Loc.Table.isPrefix`), and `deepLoc` read each handle's labels from the root: about n⁴
     steps where the walk counted n³ units. All of the samples.
  2. `Loc.Table.cover` climbed from each entry to the root, and read its labels for
     `deepEntry`: n³ steps, counted. 65 % of the instructions once (1) was gone.
  3. `Loc.Table.layoutOf` kept a copy of each entry's path: n³/6 words. 1 600 deep held 2.1 GB,
     and its page faults were three quarters of its 2 s (the same before).
- The change: `Frame.cellTree` walks each layout's trie once (pre/end spans answer "above" in one
  comparison, handles counted from the root down, a deep flag per entry), counted at `innerOf`'s
  first read and never more than the pairwise test counted; `Loc.Table.loc_deep` is made with each
  location; `cover` keeps each climbed location's answer (`coverAbove`, a stamped column, checked
  against the old climb in safe builds); `reps` is a trie of steps (`Reps`, `repSteps`, checked in
  safe builds). Kernel §8 amended 2026-12-13.
- A `test-perf` scenario: the nested cell and its record form, 600 deep, bound 2 000 ms (before:
  9 378 ms of the event, and 2 138 ms already at 400 deep; after: 340 to 570 ms).
- The class sweep, 12 shapes from 100 to 1 600 deep: every shape takes at most about 0.7 s now
  (1.05 s for a `Dict` 1 600 deep); the worst before were 40 to 44 s (a `Maybe`, a tuple or a
  constructor around each cell, 800 deep). Five shapes that were limits at 100 or 200 deep are
  judged now; no verdict went the other way.
- Evidence: gates exit 0; the v3 dumps of 3 399 roots are byte-identical; the ledger's verdicts
  are identical (v3 instructions +0.2 % on `core`, `browser-base` and `ApiAndRoutes`); the oracle
  (`--mode=both`) on every `browser/inline` page, every multi-module fixture, `dicts`,
  `handed-back` and `folds-callbacks`: 0 faults. `test-perf`: the new scenario fails before and
  passes after; the other reds (`mergeChain`, `openTries` #2390, 100 fibers that push) are red on
  the base too.
- One adversarial Opus reviewer: the gate failed on `rules_test` (two hash maps keyed by a
  location id; now stamped columns), a possible extra charge where `contentsAt` built the trie
  first (now counted only at `innerOf`'s first read, and never in a check that counts no work),
  and more peak memory (the temporaries are freed now). No new slow shape, no verdict change in
  1 758 sampled programs, no soundness hole.

**What I learned**

- `perf` cannot open events here. gdb as the parent of beni (ptrace scope 1) works as a sampler;
  callgrind and massif with `--pages-as-heap=yes` find what a few samples miss.
- A count that bounds time must bound memory too: a path was counted at a quarter of a unit per
  word, so 2²⁷ units could hold 2 GB and spend seconds in page faults.
- `rules_test` refuses a hash map keyed by a dense id. A column of `(generation, value)` by
  location serves a memo of one pass with no clearing.
