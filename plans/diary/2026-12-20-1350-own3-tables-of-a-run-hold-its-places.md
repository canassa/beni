## 2026-12-20 13:50 CET — own3: tables of a run hold its places, and count

**What I did**

Fixed #3040 on the v3 review branch. Two joins 140 wide, chained, reached
their limit in 1.07 s at 772 MB (ReleaseFast). Each inner join of the second
chain is a run of about 920 000 atoms. The run was made unique and thinned in
two module tables keyed by the 48-byte atoms (111 MB each). `fewReadings` also
made a 108-byte state for each name (100 MB). None of this counted toward the
walk's bytes. perf put 45 % of the time in those tables' lookups (Wyhash over
48 bytes).

- The tables of one run (`uniqueTail`, `fewReadings`, `cellAtoms`,
  `tagPaths`) hold 4-byte places in the run (`RunSlots`). A probe reads the
  atom at a place. `fewReadings` makes a state only for a name with two
  readings or more.
- The module's scratch counts toward the walk's bytes at its largest
  (`heldScratch`): the tables at the slots a table really has for the run,
  the lists at their lengths, and the duplicate test's lists and tables.
- Every own3 table with whole-word keys uses a multiply-mix hash
  (`Loc.FastMap`).
- A safe build gives back the pages of a large block it lets go and closes
  them (madvise, mprotect) instead of keeping them poisoned. It closes at
  most 8 192 such blocks in a walk.
- The #3040 shape now reaches its limit of bytes in 0.5 s at 390-406 MB.
  The v3 event went from 985 to 437 ms. A test-perf scenario holds 850 ms
  and 560 MB.
- The CI scenarios in a safe build: the chains take 25-30 % less time,
  writes 5000 went from 1.09 GB to 0.46 GB, and module-most takes 20 % less.

Tried and withdrawn: a lookup charge that grew with the table (+2 units for
each doubling beyond 2^15). The blind tester found joins of 3 000 arms that
take 1-1.5 s to their steps limit; that charge was meant for them. The code
reviewer then showed it turned programs judged in 0.3-0.5 s into limits. The
real cost of those joins is in the meetings and the page faults, not in the
lookups. That is #3042; process memory above the counted bytes is #3041.

Evidence, head 8346899c6b against the final code (safe builds unless said):

- All 3 472 root dumps are the same.
- The exhaustive generator gives the same verdicts: 34 560 programs, 15 852
  SAME and 18 708 REFUSED on both, no TRAP, DIFF or crash.
- 42 158 evidence programs: 28 411 dumps the same. The 13 747
  multi-module programs, compared by `check`, are the same too.
- 5 247 programs of the scale grid, the blind tester's set and the deep
  generator, timed in pairs: no panic. The only verdict changes are 79
  limits of steps that became limits of bytes.
- The code reviewer found one knife-edge flip: `if` chains 24 wide, two
  deep, two joins went from judged to a bytes limit.

**What I learned**

- A table keyed by large values hides its memory twice: once in the slots,
  and once more in the per-key state you make for every key "just in case".
- Charging more is not a fix for slowness when the charge is guessed. Each
  extra unit is a program that may stop being judged. Measure what the time
  is spent on first. Here the lookups cost about their 4 units. The
  meetings and the page faults did not.
- A safe-build detector that keeps freed memory poisoned costs the memory.
  Closing the pages detects the same stale reads with no memory.
