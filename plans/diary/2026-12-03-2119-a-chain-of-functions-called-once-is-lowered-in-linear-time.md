## 2026-12-03 21:19 CET — a chain of functions called once is lowered in linear time

**What I did**

- Worked on issue #2744: `--release` was super-linear on a chain of
  functions, each of which calls the next. I generated the chain again
  (`f{i} x = f{i-1} x + 1`), because the program of the issue was on another
  machine. It reproduced on `origin/master`: 4 000 links took 26 s and
  9.3 GiB with a ReleaseFast compiler, and the development build 0.05 s.
- Found the pass by measurement. It was not `Opt`, `Rename`, `Reach`,
  `Print` or `Minify`. It was `Lower`'s rule *A function called once is
  written where it is called*. Every declaration is lowered where it
  stands, and a candidate's body again in each caller, so the own part of
  link i held the i links under it: n²/2 bodies, all dropped but the last.
  `Spec` then sized its tables by the dead nodes, which was the memory.
- Changed `Lower`: the own part of a candidate that is dropped leaves a
  call standing, 8 bodies deep, where it would write again a body that was
  written before by the same entry (`leavesCall`, `inline_sure`,
  `keepLeftCalls`). A flag replaced the scan of the list of open bodies in
  `inlineTarget`. A safety build checks at each body written in place that
  it took in and named the same functions as before.
- After: 4 000 links take 0.09 s and 118 MiB, with the same bytes. The new
  `test-perf` scenario *chains of functions called once* has a ratio of
  3.66 on `origin/master` and 1.81 with the change.
- Compared the bytes, old compiler against new: each of the 6 324 `build`
  calls that the corpus walker makes, and the `--release` build of the
  eight projects under `examples/`. Each gave the same exit code,
  diagnostics and output tree.
- Added `emit/release/InlineOnceChain` and `run/InlineOnceChain`, which I
  recorded on the unchanged compiler first, and `run/InlineOnceChainKept`.
- Wrote the contract in `backend.md` §9, *A chain of functions called
  once*.
- Filed #2757 (`--release` refuses a chain of 250 `if` links with
  `nesting_too_deep`, and the development build runs it) and #2758 (a chain
  of 32 000 links overflows the native stack in `Lower`). Put the
  allocation tally of the `let` chain on #352: that chain is slow in
  `Spec`, which is a different cause.

**What I learned**

- A profile comes before a guess. The task named five files of the
  optimiser, and the cost was in none of them.
- `Lower` keeps much state, and a dropped part still writes into it. I did
  not try to prove that a skipped body changes nothing. I measured how deep
  the corpus nests candidates (4), set the depth where the change acts to
  8, and let a safety build check the one assumption at each body. So no
  present program is lowered differently, and the gates test the
  assumption on each of them.
- A bound on depth also bounds what a reviewer must believe. For a chain
  deeper than 8, three things change that no output reads, and one shape
  changes its bytes: a part that left a call standing and is written after
  all. `run/InlineOnceChainKept` holds that shape.
- A comparison script that stands in for the compiler must name its tools
  by their full path. Some corpus cases run the compiler with an empty
  `PATH`, and my first run counted 118 of them as differences.
- A table of `mmap` calls cannot say who filled an arena. The rows blame
  the caller that crossed a chunk boundary. A counter in `Arena.alloc`,
  keyed by the call stack, gave the real sites in one build.
- When one wall goes, the next one shows. With the quadratic cost gone, the
  native stack is the limit of a deep chain, and I filed it instead of
  bending the rule in this change.
