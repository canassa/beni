# 171 — Ownership v3: the soundness bar, met on `c54e78b7ac`

*Research report, 2026-12-22. It records the evidence on which the ownership checker v3 (`src/own3/`,
contract [`ownership-v3-kernel.md`](../ownership-v3-kernel.md)) met its soundness bar on 2026-12-22: two
consecutive round sets, each fully clean, on one head, `c54e78b7ac` of branch
`ownership-v2-design-review` (pull request #2585). The round reports themselves were working files of
the lanes; this report is the committed record of what they found. It changes no rule.*

## 1. The bar

The bar is **two consecutive round sets, both fully clean, on one head**. A round set is four blind
rounds and one code reader, all on the same commit.

- **A blind round** writes programs without reading the kernel's proofs, `src/own3/` or the research
  reports. It checks each program with a safety-checked (ReleaseSafe) beni, and runs each program
  that v3 accepts wholly through the oracle, `bench/ownership-sweeps/run.mjs --mode=both`. The oracle
  builds the program five ways and compares what each prints: plain (copying), sanitised (a trap on a
  read of a value written in place), in place, release plain against release in place, and the build
  a user gets.
- **A code reader** reads `src/own3/` against the kernel, and writes a program for each gap it
  suspects.

These count as a fault:

- a wrong acceptance (an oracle leg that traps or prints something else than the plain build);
- a panic of the safety-checked beni;
- a verdict that differs between the safety-checked and the fast (ReleaseFast, LLVM) beni;
- a module check that takes more than a few seconds at a realistic size (ReleaseFast, `--no-cache`).

A precision loss (a safe program that v3 refuses) is not a fault. A line that is not SAME is not a
fault when the plain build shows the same thing (a timer race, a deadlock, a stack overflow, a
timestamp in a log line).

A round set is clean when none of its five lanes finds a fault. Each fault resets the count: the fix
lands, and a new set starts on the new head.

## 2. The faults before the bar

The last set before the bar found four defects. Each was fixed before `c54e78b7ac`, which is the head
of the fix of the last one.

| Issue | Found by | What it was | Fix |
|---|---|---|---|
| #3052 | code reader CR59, head `078ddd71a8` | a wrong acceptance: `mention` skipped a join of writer functions that no use had met (an identity's argument, or a contract that answers two lambdas), so a write through a function that came back out of a list or a record was accepted | `037f7e52c5`, `f097f1b767`: `mention` sends every join that no rule marked met to the top; kernel §6 rule 2, *No function reaches a value unmet* |
| #3053 | CI, head `3b7920a06d` | `run/CellStoredWrittenBeforeParkLive` depended on timing: a reader during `Io.sleep 20` saw the value written after it on a loaded runner | `930446b886`, `4932079762`: the reader and the helper wait on flags, so the order is the program's |
| #3054 | blind round JY, head `078ddd71a8` | a check that never ended: `heldLost` recursed without bound on a held record field's answer, fed back to a parameter, with no limit charged | `965c572c38`: `heldLost` keeps a stack of the lost answers in work; kernel §8, *The lost answer of a held function is walked once at a time* |
| #3058 | blind round KC, head `2e3e86ab58` | a panic of the safety-checked beni in `checkOldNames` (a version entry lost its old names), where the fast beni refused the program: a safe-against-fast difference | `8833c66664`, `4d97cf2c51`, `c54e78b7ac`: an entry keeps an old name or one that covers it; kernel §8, §9 and §13 item 12 (e) |

## 3. Set 1: KD, KE, KF, KG and CR61

The counts in these tables are each lane's own headline figures. A lane's table of themes does not
always add up to them, because some rows leave out the raw forms a generator also checked, or a re-run:
KG's rows add up to 20 570 programs (28 570 with the 8 000 raw forms) and 14 109 accepted, and KE's to
4 992 accepted. So read a total as an order of size, not as an exact count.

| Lane | What it targeted | Programs | Wholly accepted | Oracle on those |
|---|---|---:|---:|---|
| KD | the newest fixes and the kernel's seams: the #3058 neighbourhood (a random 3 000 and an exhaustive 5 184), cells (loans, part reads, arms, closures run by core, fibers, nested cells), `?` early returns, cross-module helpers over cells, mutants of the 96 accepted cell fixtures, about 100 hand probes | about 14 300 | 5 568 | 5 568 SAME |
| KE | cancellation, defects, dispatch and evaluation order: KC's 180 old panics, 6 000 programs around #3058, methods that may switch fibers at 33 sites, 38 evaluation-order constructs against 14 switch points, release single-use inlining, random whole programs, planted loans and switch points | about 19 900 | 5 556 | 5 527 SAME, 28 BOTHFAIL and 1 plain TIMEOUT (a stack overflow and a loop in the plain build of generated recursion). The first run of its `evs` set oracled a sample of 350; the re-run on azathoth ran every one of its 1 708 accepted programs and three more sets, 3 669 programs, all five legs, all SAME. About 50 lines of `ke1` ran on dagon, where a release leg could crash, and were not run again |
| KF | apps at scale, the release leg, determinism and the cache: hand-written apps and their mutants, page mutants, cache-project states, scale shapes up to 3 200, multi-module apps up to 501 modules | about 4 850 generated and 31 hand, 192 cache states, 400 cache-walk steps | 1 815 | 1 796 SAME; 2 DIFF lines from a timer race and a log timestamp, 4 PLAINFAIL of the build's own `markup restructured` error, and 6 BOTHFAIL and 15 `TIMEOUT plain` lines that the mutation made in the plain build too |
| KG | random whole programs and mutants: five generator profiles (mix, cells, fibers and parks, `?`, dicts and records), an earlier generator on new seeds, five mutant pools, the covering-name family of #3058 | about 35 570 | 18 108 | 18 107 SAME, 1 DIFF from a mutant whose plain build is itself not deterministic |
| CR61 | the code: #3043 (`draftCoversUse` and a one-type draft), #3059 (`heldLost`'s memo flags), the key of `held_lost`, `registerWriter` in a window, the #3058 fix | 0 proven; 4 unproven gaps, each argued closed or with no program found (U1 to U4) | | every live program refused |

By the lanes' headline figures, the set totals about 74 600 programs, of which about 31 000 were wholly accepted and ran the oracle,
with no fault. The other checks of the set:

- **Safe against fast:** no verdict difference. KD compared 12 684 programs by a hash of the whole
  diagnostic text, KF 2 202, KE 668, KG all 3 000 of its first two mutant pools.
- **Determinism:** output trees and diagnostics were byte-identical across `--jobs=1` and `--jobs=8`,
  repeated, in place and release in place (KD 30 programs, KE 32, KF 53 programs and projects × 12
  builds).
- **Cache:** 400 warm-against-cold steps (KF), 160 of them with two warm builds on one cache at once.
- **Release scan:** every in-place marker of 409 dev and release builds is at a site the v3 ownership
  dump accepts, and the release markers are a subset of the dev ones (KF).
- **Time:** the slowest check was 999 ms, for a project of 501 modules and about 30 000 lines (KF);
  the slowest accepted single module 0.56 s (KD).

## 4. Set 2: KH, KI, KJ, KK and CR62

| Lane | What it targeted | Programs | Wholly accepted | Oracle on those |
|---|---|---:|---:|---|
| KH | cells: re-entrant `Ref.update`, views of contents after a write, shallow reads, switch points inside an update function, cells of another module's type with methods, recursion that spawns writers, part reads by patterns; eight new contents types and big contents; closures run by about 50 core runners; random `?` programs; joins of lambdas; CR61's U3 and U4 | 30 080 | 7 536 | 7 536 SAME |
| KI | cancellation, defects, dispatch and evaluation order: flat and nested evaluation order, re-entrant updates, 47 runners × 6 bodies × 6 contexts, one list at two places in a cell, patterns over contents, defects under `Task.schedulerWith`, random mixes, mutants, six apps | 11 835 | 6 157 | 6 149 SAME; 7 lines from one generated function that races `Task.sleep 1` against `Task.sleep 2`, which the plain build also shows |
| KJ | apps at scale, the release leg, determinism and the cache: new apps and their mutants, corpus mutants, three cache projects (one a `browser-inline` page), `core/Dict` against its documentation, `--library` writers, pages with a `Ref` in the model, scale | about 7 240 and 65 hand | 3 852 | 3 848 SAME, 4 BOTHFAIL (deadlocks a mutation made in the plain build too) |
| KK | random whole programs and mutants: eight generator profiles (mix, types, cells, fibers, `?`, holders, big, joins of lambdas), an earlier generator on new seeds, token mutants of old faults' programs and of hand twins, boundary mutants, five hand sets (CR61's U4 among them) | about 21 500 | 13 455 | 13 414 SAME; 34 BOTHFAIL, 4 PLAINFAIL, 2 RIPDIFF and 1 TIMEOUT, each from the plain build (a stack overflow, a nesting limit, an out-of-memory message worded two ways, a nondeterministic plain run, a loop) |
| CR62 | the code: CR61's U3 (the key of `held_lost`, narrowed to `keep_names` inside one `playParks`, no program), CR61's U4 (`registerWriter` and `runs_on_window`, ruled out over every in-place write form), the three largest functions no earlier reader had read (`evalInner`, `captureCells`, `publishMoments`) | 0 proven, 1 unproven (U3), 33 programs | | every live program refused, every dead twin SAME |

By the lanes' headline figures, the set totals about 70 700 programs, of which about 31 000 were wholly accepted and ran the oracle,
with no fault. The other checks of the set:

- **Safe against fast:** no verdict difference. KK compared 7 900 programs, KJ 1 420, KH 2 635, KI 746.
- **Determinism:** byte-identical across `--jobs`, repeats and release (KJ 34 programs × 12 builds,
  and four example projects, `bike-wars`, `sternhalma`, `todo/page` and `chat/page`, × 12 user builds;
  KK 40 programs × 6 builds).
- **Cache:** 770 warm-against-cold steps (KJ), 136 of them on one cache shared by a `node` and a
  `browser-inline` project.
- **Release scan:** 350 programs (KJ). For the first time it also mapped each record written in place
  (1 451 dev, 1 383 release, 1 256 and 624 in the user's builds) to a line the v3 dump accepts.
- **`core/Dict`:** 600 random sequences of operations agree with an independent model of
  `core/Dict.beni`'s documentation, plain and in place (KJ).
- **Time:** the programs of 2 742 to 2 949 lines took 0.21 to 0.48 s (KI), and the slowest accepted
  single module, 5 779 lines, 314 ms (KJ). The slowest check of all was 0.82 s, a LIMIT (KJ, KK).

## 5. What stays open

The two sets found no fault, but each code reader left an unproven gap, and the rounds left issues
that harden the code or win back precision. None is a known wrong answer:

- CR61's U1 (#3043) and U2 (#3059), argued closed by the code; U3, the key of `held_lost`, narrowed by
  CR62 and with no program; U4, ruled out by CR62.
- The hardening and precision issues the pull request lists (#2997, #2999, #3026, #3041 to #3044,
  #3050, #3057, #3059) and the kernel's text (#2973, corrected in §8 on 2026-12-22).

## 6. Where the working files are

The round reports were working files of the lanes and are not committed. Their generators are
described in each report; the oracle and the sweeps they extend are in `bench/ownership-sweeps/`
(`README.md`). The exhaustive generator of the fix lanes (34 560 programs: 15 852 SAME, 18 708
refused) ran on every fix head before the sets and on GitHub's runners through
`.github/workflows/sweep.yml`.
