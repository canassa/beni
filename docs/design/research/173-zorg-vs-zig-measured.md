# Research report 173: Zorg against Zig 0.17, measured

*2026-12-30, for #3364. beni is now built with Zorg, the owner's fork of Zig 0.17
(github.com/canassa/zorg). The pin is `0.17.1+zorg.15`. This report compares upstream
Zig 0.17.0 with Zorg on one machine: how long each takes to build beni, how fast each beni
runs, and how long the gates take. Then it says which beni the tests, the timings and the
sweeps should use.*

## 1. Method

- **Machine.** AMD Ryzen 9 5950X, 16 cores, 32 threads, NixOS. Other agents shared the
  machine for the whole run. The 1-minute load at the start of each run was 11 to 91. Each
  table gives the load.
- **Compilers.** Zig 0.17.0 from `zig-overlay`, and the `0.17.1+zorg.14` release tarball.
  zorg.15 changes only `-fincremental` (five fixes). Its generated code is the same as
  zorg.14's, so the speed and build tables are labelled zorg.14. The watcher row (§4) was
  measured on zorg.15.
- **Order.** The two compilers ran back to back, one after the other, for each run. Each
  run took `~/.cache/beni-agents/build.lock` alone and released it when it finished, so the
  queued gates of other agents could run between our runs.
- **What was counted.** `perf stat -e cycles:u` gives the CPU cycles in user mode, summed over
  all threads. This number changes least with load. Wall time and peak RSS come from GNU
  `time -v`. A cell gives the lowest value, and the highest in brackets when there was more than
  one run.
- **Builds.** `build install -j8` of the same commit, with a new local cache for each build.
  The global caches (`~/.cache/zig-beni` and `~/.cache/zorg-beni`) were warm, so the Zig
  standard library and compiler-rt were not built again. "After the edit" is the next build in
  the same cache, after one line was added to `src/own/Frame.zig`. "Stripped" is the same build
  with `.strip = true`, made with a build option that exists only for this measurement and was
  not committed.
- **Workloads for the speed of beni.** `beni check --no-cache --jobs=1` on three projects.
  The first is the bench's generated 100 000-line project. The other two are the ownership
  chain forms of `meas444`'s `gen.mjs` at 128 lines, `Result` and arms, built with
  `--platform=node`. All twelve binaries printed the same output for each project, byte for byte.
- **Not measured.** Instruction counts were collected but are not given, because cycles
  answer the question. The Debug and ReleaseFast stripped variants were not measured: the
  ReleaseSafe stripped row shows what stripping does.

## 2. Building beni

| beni built as | build | Zig 0.17.0: Gcycles | zorg.14: Gcycles | Zig: wall s | zorg.14: wall s | Zig: peak GB | zorg.14: peak GB | load at start |
|---|---|--:|--:|--:|--:|--:|--:|--|
| Debug, self-hosted | cold | 321 (332) | 243 (253) | 52 (53) | 34 (35) | 0.79 | 0.84 | 32, 17, 23, 17 |
| Debug, self-hosted | after the edit | 310 (314) | 216 (241) | 51 (52) | 31 (36) | 0.78 | 0.85 | 23, 16, 19, 17 |
| ReleaseSafe, self-hosted | cold | 302 (336) | 247 (252) | 48 (56) | 34 (34) | 0.77 | 0.93 | 19, 18, 19, 15 |
| ReleaseSafe, self-hosted | after the edit | 297 (309) | 232 (254) | 49 (51) | 33 (37) | 0.77 | 0.93 | 17, 16, 17, 17 |
| ReleaseSafe, self-hosted, stripped | cold | 289 (294) | 213 (214) | 44 (45) | 28 (28) | 0.59 | 0.72 | 12, 13, 11, 12 |
| ReleaseSafe, self-hosted, stripped | after the edit | 279 (294) | 199 (207) | 43 (46) | 27 (28) | 0.56 | 0.68 | 11, 11, 13, 11 |
| ReleaseFast, self-hosted | cold | 294 (299) | 227 (245) | 49 (49) | 31 (35) | 0.68 | 0.84 | 19, 15, 15, 15 |
| ReleaseFast, self-hosted | after the edit | 277 (283) | 203 (211) | 45 (47) | 28 (29) | 0.68 | 0.85 | 16, 16, 16, 14 |
| ReleaseSafe, LLVM | cold | 1868 (1971) | 2055 (2065) | 454 (495) | 505 (511) | 6.07 | 6.30 | 12, 19, 30, 15 |
| ReleaseSafe, LLVM | after the edit | 1707 | 1868 | 403 | 453 | 6.36 | 6.26 | 20, 13 |
| ReleaseFast, LLVM | cold | 2114 | 3035 | 514 | 830 | 5.79 | 6.09 | 12, 21 |
| ReleaseFast, LLVM | after the edit | 2798 | 3372 | 780 | 957 | 5.67 | 7.00 | 37, 91 |

- **Self-hosted builds take 18 to 30 % fewer cycles and 29 to 39 % less wall time with
  Zorg.** For example, Debug after the edit is 216 against 310 Gcycles, and 31 against 51 s.
  Zorg uses about 0.1 GB more memory: 0.84 to 0.93 GB against 0.68 to 0.79 GB.
- **Stripping saves 14 % of a self-hosted ReleaseSafe build with Zorg and 4 to 6 % with Zig**
  (zorg.14 cold: 213 against 247 Gcycles), and about 0.2 GB of memory with both. The tests' beni keeps
  its debug info, because a crash in a test must print a stack trace. So stripping is not
  recommended for it.
- **An edit costs almost as much as a cold build.** The edit is in the `beni` module, and a
  module is compiled again as a whole. The edit saves only the small modules beside it.
- **LLVM builds take 8 to 34 times the wall time of a self-hosted build, and 6 to 7 GB of memory,** with both compilers.
  Two cold ReleaseSafe builds of each show that Zorg takes 4 to 10 % more cycles here (2055 and
  2065 against 1868 and 1971 Gcycles). The ReleaseFast rows are one build each. Their loads were
  very different (12 against 21, and 37 against 91), so they do not show which compiler is
  faster. An LLVM build was too expensive to repeat on a shared machine.

## 3. The speed of each beni

`beni check --no-cache --jobs=1`, Gcycles, lowest of 3 (highest):

| the beni | 100k-line project: Zig | 100k-line project: zorg.14 | `Result` chain, 128 lines: Zig | `Result` chain, 128 lines: zorg.14 | arms chain, 128 lines: Zig | arms chain, 128 lines: zorg.14 |
|---|--:|--:|--:|--:|--:|--:|
| Debug, self-hosted | 6.66 (6.78) | 3.19 (3.60) | 10.98 (11.17) | 4.95 (5.07) | 5.63 (5.92) | 2.29 (2.53) |
| ReleaseSafe, self-hosted | 6.44 (6.98) | 2.73 (3.16) | 11.47 (11.89) | 4.07 (4.28) | 5.59 (6.10) | 1.78 (1.94) |
| ReleaseSafe, self-hosted, stripped | 5.74 (5.82) | 1.86 (1.96) | 9.62 (9.90) | 3.16 (3.24) | 4.77 (5.01) | 1.39 (1.47) |
| ReleaseFast, self-hosted | 4.65 (4.84) | 1.93 (2.06) | 7.18 (7.27) | 2.62 (2.98) | 3.37 (3.39) | 1.13 (1.20) |
| ReleaseSafe, LLVM | 0.93 (1.06) | 0.93 (1.02) | 1.50 (1.55) | 1.49 (1.52) | 0.78 (0.88) | 0.74 (0.75) |
| ReleaseFast, LLVM | 0.76 (0.84) | 0.75 (0.77) | 0.89 (1.14) | 0.86 (0.95) | 0.37 (0.49) | 0.36 (0.38) |

Peak RSS was 0.05 to 0.18 GB in every cell. It did not depend on the compiler.

- **A self-hosted beni from Zorg is 2.1 to 3.4 times faster than one from Zig 0.17.** For
  example, ReleaseSafe on the `Result` chain takes 4.07 against 11.47 Gcycles. A Debug beni
  from Zorg is now faster than a ReleaseSafe beni from Zig 0.17.
- **An LLVM beni is the same speed from either compiler.** The differences are smaller than the
  spread of the runs. Zorg's LLVM backend is upstream's.
- **A self-hosted beni is still slower than an LLVM beni.** With Zorg, a self-hosted ReleaseSafe beni
  takes 2.4 to 2.9 times the cycles of an LLVM ReleaseSafe beni. A self-hosted ReleaseFast beni takes
  2.6 to 3.1 times the cycles of an LLVM ReleaseFast beni. This factor is different for each workload.
- **Stripping makes a self-hosted beni take 22 to 32 % fewer cycles with Zorg** and 11 to 16 % fewer with Zig (1.86 against 2.73 on the
  100k project). This report did not look for the cause.

The bench (`build bench -- --generate=100000`, an LLVM ReleaseFast beni, two runs of each, load 14 to 15):

| | Zig 0.17.0 | zorg.14 |
|---|--:|--:|
| total, ms | 190.5, 194.4 | 190.2, 190.9 |
| check, ms | 105.4, 106.4 | 99.8, 110.6 |
| emit, ms | 47.8, 51.8 | 44.5, 49.5 |

These numbers are the same within their spread, as §3's LLVM rows are. An earlier run of
Zig at load 30 gave 278 ms. It shows how much the load changes a wall-time figure.

## 4. The incremental watcher

`build -Dstable-generated -fincremental --watch`, Debug. The time is from the edit until
`beni version` prints the new build id. Four edits: add a line, remove it, add it, remove it.

| edit | Zig 0.17.0 | zorg.15 |
|---|--:|--:|
| 1 | 57.3 s (load 57) | 42.5 s (load 77) |
| 2 | 104.2 s (load 68) | 22.8 s (load 51) |
| 3 | 83.7 s (load 53) | 1.5 s (load 47) |
| 4 | 88.0 s (load 49) | 1.5 s (load 44) |

With Zorg the watcher does what it is for: after two edits it rebuilds in 1.5 s. With Zig 0.17
each rebuild took about as long as a cold Debug build. Thus, at this load, its incremental mode
saved nothing. Zig's first watcher run also panicked: `failed to open output binary: FileBusy`, then
`attempt to use null value`. The run in the table is the second one.

## 5. The gates

`build gates -j8`. The tests' beni is a self-hosted ReleaseSafe beni from the same compiler.

| run | Zig 0.17.0: Gcycles / wall | zorg.14: Gcycles / wall |
|---|--:|--:|
| first run (new local cache) | 20 414 / 671 s (load 82) | 9 096 / 358 s (load 52) |
| again, nothing changed | 18 398 / 672 s (load 61) | 7 281 / 274 s (load 30) |
| after the edit | 19 770 / 581 s (load 46) | 8 243 / 300 s (load 29) |

Peak RSS was 0.87 to 0.94 GB.

- **The gates take 40 to 45 % of the cycles with Zorg.** Most of the work is the tests' beni
  checking and building the corpus. It is the speedup of §3 again.
- **With nothing changed, the gates still run every black-box test.** All of them run again with
  either compiler (cycles 10 to 20 % below the first run). A second `zorg build gates --summary new`
  in the branch worktree took 370 s at load 25. The cause is not Zorg. Every black-box run
  depends on `node --version`, which is asked by a step with side effects. Also
  `b.graph.poisonCache()` makes the configuration specific to one invocation (`build.zig`, the
  run-hash summary). The run-hash cache still skips Node, but each corpus program is checked and
  built again. CLAUDE.md said that the gates take "about 6 s with nothing changed". That is no
  longer true, and this branch corrects it.

The checks of #3364, run on the branch with the pinned compiler. All passed except
`test-perf`. Wall times are at the loads of a shared machine:

| check | zorg.12 | zorg.14 | zorg.15 |
|---|---|---|---|
| `gates` | passed, 7:30 | passed, 11:27; 5:00 after the build-id fix | passed, 6:56 |
| `gates -Dllvm` | passed, 10:05, 6.3 GB | passed, 14:42, 6.1 GB | passed, 13:43, 6.4 GB |
| `test-playground` | passed | passed | passed, 4:45 |
| `test-perf` | 5 failures | the same 5 | the same 5 |

The determinism test is part of `test-blackbox`, so it runs in `gates`. The five `test-perf`
failures are on `master` with Zig 0.17.0 too (#3320). These five scenarios fail:

- `==` across method boundaries on a doubling DAG;
- checking a doubling record under annotations;
- interface writing in the number of constructors;
- a chain of the body's own lambdas;
- the ownership checks bounded at 2 s.

## 6. Recommendations

1. **The tests' beni: keep it self-hosted ReleaseSafe, now built by Zorg.** It builds in about
   33 s after an edit here, against 49 s with Zig and 450 s or more for LLVM. It runs 2.4 to 3.1 times
   faster than the Zig 0.17 one did. The gates pass with it on zorg.12, zorg.14 and zorg.15. With
   nothing changed, the gates take 274 s against Zig's 672 s. LLVM stays for what ships
   (`-Dllvm`, releases, `test-perf`, `bench`). An LLVM beni is 2.4 to 2.9 times faster than the tests'
   one. That does not repay about 7 extra minutes of build for each edit.
2. **Timings: do not report a number from a self-hosted ReleaseFast beni.** It is 2.6 to 3.1
   times slower than the LLVM beni that users get, and this factor is different for each workload.
   So the factor of a change can differ between the two. Use it only to screen a change quickly:
   it builds in 28 s against 830 s or more. Take every number that you report, every budget and every
   `test-perf` figure on an LLVM ReleaseFast beni, as now.
3. **Sweeps: use self-hosted ReleaseSafe for small sweeps and LLVM ReleaseSafe for large ones.**
   On the 128-line `Result` chain, LLVM saves about 2.6 Gcycles per program, and its build costs
   about 1 800 Gcycles more. Thus it repays its build after about 700 programs of that size. Sweeps
   on GitHub's runners run many more programs than that. A local sweep of a few hundred programs
   does not.
4. **CLAUDE.md, *Building*.** These figures change, and this branch changes them:
   - *Running the tests*: the gates take minutes, not 6 s. Here they took 4.6 to 6.2 minutes with
     nothing changed, at load 25 to 30, because every black-box test runs again (§5).
   - *The watcher*: a one-shot build after an edit takes about 30 s and the watcher about 1.5 s
     (§2, §4).
   - *Which beni the tests run*: the self-hosted ReleaseSafe beni compiles in about 33 s, not 3 s.
     The LLVM one takes about 7 minutes after an edit, not 70 s (§2).
   - The advice on which beni to use for timing and for sweeps is points 2 and 3.

## 7. What Zorg fixed for this migration

Zorg's maintainers fixed these defects, which the migration and earlier lanes found:

- zorg.14: 16-byte atomics; a torn `@atomicLoad`; `Build.Cache` rebuilds that were not needed;
  spurious "failed command" lines.
- zorg.15: five `-fincremental` fixes, including the watcher that needed a restart after a module
  `@import` was added or removed. A change to `build.zig` still needs a restart.

GNU `addr2line` cannot read the debug info of a self-hosted binary. This is still open: use
`llvm-addr2line`.
