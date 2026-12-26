## 2026-12-13 15:25 CET — own3: readers run again only where they can read something new

**What I did**

- Fixed #2981 (blind round GZ, a scale fault): one function that spawns many reader fibers of
  one cell, each spawn a switch point. ReleaseFast, `check --no-cache --jobs=1`:

  | program | before | after |
  |---|---:|---:|
  | 640 spawned readers (`sp640`) | 4 750 ms | 81 ms |
  | 1 000 spawned readers (`sp1000`) | 23 s, limit | 100 ms, accepted |
  | 320 readers that yield, one update (`ro320`) | 1 304 ms | 71 ms |
  | 640 of those (`ro640`) | 6 917 ms, limit | 84 ms, accepted |
  | the `test-perf` file, 640 readers, `ownership3_module` | 6 975 ms, limit | 26.7 ms |

- The cause, three costs that met: a reader runs at every switch point like a writer
  (cb4b32d58a, 2026-11-22), the writers and readers run to a fixed point there (3f006a55b9,
  #2701), and since 01d4dd8829 (#2771) each writer's check made and compared the states of every
  writer's cell. n readers: n² runs, n² reads judged against each later write, n³ slices.
- The change (kernel §13 item 12, amended 2026-12-13): `readerSame` skips a reader's run where its
  capture reads as the same `ref` root and path as at its last run, in the same context, and no
  write and no probe has a time from that run's to this point's (`judgedSince`, which reads back
  from the end; safe builds check that both lists come in time order). The earlier read stands
  for the new one: every write or probe the new read follows, it follows too, and a diagnostic
  names the first read that reaches the write, which is the earlier one. The fixed point keeps
  each state once and marks a writer by the state's number.
- Fixed #2979 (code reader CR40): `Contract.join` of one arity and other layouts answers null in
  every build; `Frame.solveCodes` gives the declaration up, `Check.solveGroup` makes a limit line,
  `joinMade` keeps no fact. A unit test calls the join (no program reaches it).
- Fixtures: `run/CellReaderRunsAgain` and its live twin (a stored list then written, a loan
  written, the same in an `if` arm, a callee's write); a `test-perf` scenario.
- Evidence: the v3 dumps of all 3 385 ownership roots are byte-identical before and after; the
  ledger's v3 verdicts are the same (3 206 demands, 3 142 accepted, 64 refused); GZ's ford
  generators (15 108 programs), GY's `fz` (600), GW's `hand7` (180), GF's `genfr` (322): no
  verdict changed, and none of the 2 762 accepted ones prints differently in place.
  `bench/ownership-sweeps/run.mjs --mode=both` (ReleaseSafe): `folds-callbacks` 30 300,
  `handed-back` 2 592, `dicts` 7 164, `function-values` 1 960 and 745 `browser/inline` pages, no
  TRAP and no DIFF; the base and the change give the same verdicts on `handed-back`, `dicts`,
  `function-values` and every tenth `folds-callbacks` program. A warm-cache build of each new
  fixture prints what a cold one does. `zig build gates` exit 0.
- The adversarial reviewer (four nested-cell twin pairs, new scaling families) found no wrong
  acceptance and no new slow shape; no program reaches the join path.

**What I learned**

- A memo that skips a run must leave the clock alone: `timeOf` moves the clock when the
  instruction changes, so the check reads the time it would answer (`peekTime`) instead.
- `cellsNowIn` makes a new node at each reading of a `ref`, so node identity is no key; the
  root and the path are.
- The writer-only shape (`ww`, many fibers that each update one cell) is still slow before its
  limit under load (#2589's writers × switch points): the memo does not cover writers, whose
  runs make writes.
