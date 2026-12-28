## 2026-12-11 21:41 CET — own3: one name of a cell per run, and the cells of a call's arms

**What I did**

- **#2962, a chain of calls applied by their arms was cubic.** `rᵢ = Maybe.withDefault
  (Maybe.map k (bump rᵢ₋₁ _)) rᵢ₋₁`, 120 lines, took 409 ms of ReleaseFast v3 (4 s safe), and 240
  lines passed the budget. Counters and callgrind showed the cause: a value of line n held about
  n²/2 atoms, about 2n of them different. The rest were one name of one cell with another time at
  which a later write made it old (`Atom.dead`): every `Just` arm renames the record, and its
  `Nothing` arm keeps the old name, so each cell got one copy per later write. The arm contexts
  were not the cause (two or four per name).
- Fix (kernel §8, *A run keeps each name of a cell once*): `uniqueTail` drops an atom that another
  atom of the run covers, one equal to it but for `dead` and `ren` and old for no write the other is
  not old for. Every test over a run reads those times only through `isOld` or the run's earliest
  `dead`, so the verdicts are the same. 120 lines take 31 ms, 240 lines 110 ms (the chain with no
  arms: 15 ms). A `test-perf` scenario pins the 240-line chain against the chain with no arms
  (ratio 7.4, bound 20; before 50).
- **#2961.** `applyArms` applied each arm on the cell versions the arm before it left. Each arm now
  starts from the versions before the call and they are joined after, as `caseOf` does (kernel §6
  rule 7, §13 item 6). Its lists are freed; its constructor facts are a copy in the walk's arena.
  The frame's memory is the walk arena, so the safety allocator never saw a leak there.
- The accepted variant of the chain (a fresh default on each line) is still cubic, in the
  later-read test: #2963.

**Evidence**

- `zig build gates` exit 0 before and after the merge of the v3 branch (#2958's part asked).
- v3 dumps of all 3 316 roots, 25fe90cded against the head: no verdict changed. Two Live cell
  fixtures (`CellFixedPointRunsLive`, `CellOneCellTwoPlacesLive`) print a few more `accepted call`
  lines at positions that had them: the writers' fixed point compares states name by name, so it
  ran a round or two more.
- Ledger of the real roots: 1 603 demands, 1 570 accepted, 33 refused, before and after.
- Sweeps (`--mode=both`, head's safe compiler): browser/inline 700 pages (596 SAME, 55 REFUSED, 46
  BOTHFAIL, 3 PLAINFAIL), handed-back 2 592 REFUSED, function-values 374 SAME / 1 586 REFUSED,
  dicts 971 SAME / 6 193 REFUSED: no TRAP, DIFF or SH fault.
- Bike Wars from master on `browser-inline`: the same dump before and after, 75 demands, 74
  accepted, `Main.beni` 12:5 refused (#2958, lane prec310). It is not accepted yet, so its page was
  not run.
- One adversarial Opus reviewer, about 85 programs and 1 944 corpus programs dumped both ways, the
  build cache twice: no fault and no verdict changed. It noted the writers' fixed point and the
  one-atom test of `cellResult`; both are in the kernel text now.

**What I learned**

- `gdb` sees only the main thread of a static Zig binary, and perf is not allowed here; callgrind
  from `nix shell nixpkgs#valgrind` profiles a ReleaseFast beni well (1 G instructions in a minute).
- A print of each read's atoms, grouped by every field but one, finds the field that multiplies a
  set faster than any profile.
