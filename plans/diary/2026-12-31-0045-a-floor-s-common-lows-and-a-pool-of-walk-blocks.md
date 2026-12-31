## 2026-12-31 00:45 CET — a floor's common lows, and a pool of walk blocks

**What I did.** #3417: test-perf's *the most for any module* (72 chains of
400 `List.push`, `ownership_programs.moduleCap`) had been measured at about
2.9 s of CPU time against its 2 s bound. A flat profile of an LLVM
ReleaseFast beni put 16% in `valApart`, and `perf stat` counted 239 000
page faults, a third of the run in system time. Two changes, no verdict
moved:

- Every pair the later-read floor passed (160 400 of 160 400 on two
  chains) scanned all 16 groups. A floor now keeps the lowest of its
  groups' roots, `droot`s and dead times (`FloorLow`); where they pass, the
  groups are not read. A safe build reads them too and panics where the two
  disagree. `valApart` 16% → 2%.
- Each walk grew lists of megabytes into blocks the system mapped fresh and
  gave them back at its end: 0.94 GB of first touches. The walk arena now
  keeps the large blocks live at a reset (and, in release, those freed) in a
  pool of 64 MiB at most, taken for a later block of at least its size and
  at most twice it. Page faults 239 000 → 24 000.

test-perf, lowest of three, this branch against master back to back: the
most for any module 1 417 → 1 038 ms, locals-after-limit 1 252 → 839 ms,
the pairs of a result's locations 406 → 364 ms; the others within noise.
Master was green on this machine too: the 2.9 s of the issue did not
reproduce, so the premise is a loaded machine's, not the code's.

**What I learned.** A unit count that is right can still hide a cost the
units do not see: the system's page faults are not work the checker
counts, and an arena whose large blocks go back to the system pays them
again on every walk. `strace -k` names the caller of each `munmap`, where
`perf record -g` is denied.
