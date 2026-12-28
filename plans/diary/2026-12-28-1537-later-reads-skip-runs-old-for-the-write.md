## 2026-12-28 15:37 CET — later reads skip runs old for the write

**What I did**

- Lane fix406, #3277: sequential `case`s on helpers that write the record
  they are handed stopped at OWNERSHIP CHECK TOO LARGE from about 34 lines.
- Profiled the Result chain with callgrind: 82% of the time was the
  later-read test of masked reads (`useReaches` → `leaves`). Each line's record is a
  new name, and its run holds every older name of its cells, about 12
  atoms for each line before it. Each write's read of line j copied 12j
  atoms, which is n³ in all.
- Fix (`drop_old`, `dropRun`; kernel §8, *A later read leaves out the
  runs that are old for the write*): such a read does not copy a run
  whose atoms are all old names for the write. The run counts as one
  unit. The walk memos key on the mode, and a safe build re-walks the
  first 1 024 reads of a frame without the rule (`checkDropped`).
- Four corpus fixtures (Result, Maybe, another module, a browser-inline
  `update`, 40 lines each): master refuses each one. One test-perf
  scenario covers the four forms at 60 lines.
- A verdict sweep on GitHub's runners, master against the fix, with
  `run.mjs --mode=both` and the copying oracle on about 9 900 programs:
  11 generator sets, the corpus, and the chains in 5 forms.

**What I learned**

- What is left is quadratic, in two places. The walk copies the history
  into every new name (`meetRun`, `uniqueThin`, `fewIn`). The finish
  tests every pair of a write and a later read, a few hundred units for
  each. About 70 lines is still a limit, so #3277's bar of well past 100
  lines is not met. #3298 has the attribution of the units to functions.
- #2963's `Maybe.map` chain has a different hot path: `u.all` reads,
  `rootReach`, and the reads of closures. This fix does not change it,
  so it is not closed.
- An index of each run by root and entry gave no measurable gain on these
  chains, so I removed it. The runs that the `u.all` path scans are
  short. The cost is the number of pairs.
- To count units per function, a global phase variable set in each hot
  function and added in `tick` and `charge` gave the split in one run.
  The sweep workflow can build such a debug beni on a throwaway branch
  when the build lock on azathoth is busy.
