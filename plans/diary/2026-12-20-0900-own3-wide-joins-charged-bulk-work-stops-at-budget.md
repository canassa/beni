## 2026-12-20 09:00 CET — own3: wide joins charged, bulk work stops at the budget

**What I did**

Fixed #3039 on the v3 review branch: two chained wide joins (a `case` 60
wide nested two deep whose leaves are lists, a second whose every third leaf
is the first, then `List.push`) took 3.0 s and 1.1 GB to reach their limit
(ReleaseFast); the walk counts 2^28 bytes. perf (`cpu-clock:u`, no call
graphs on this machine) and counters in instrumented safe builds found five
causes, each now fixed in `src/own3/` and kernel §8/§9:

- The write index sorted the write's 48-byte atoms (`std.sort.block`), seven
  tenths of the walk, and counted nothing. It is now made by placement
  (`placeByKey`: a count per root and entry, each atom put at its run), counted
  (a step an atom a pass, a lookup and a step a key, the key sort only where
  the keys came out of order), made only where a counted test first reads it
  (`makeIndex`; never inside a check that counts no work, never past the
  budget), from the list of atoms by offset. Counting it eagerly made the
  bytes-bound scenario of #2847 (a parameter handed 5 000 lists 320 times)
  reach the step budget first: 253 indexes of writes no test compared.
- Bulk work went on after the budget was passed: one walk made a run of 12
  million atoms unique in a 0.6 GB table after its last unit. `chargeStop`
  skips the copy, the uniqueness, the thinning, the meetings and the index
  once the count passes the budget (not inside a quiet check).
- The meetings of each atom of each arm's run (`meet`, ~60 ns each at scale)
  and `segUnder` counted nothing; `meetRun` counts them.
- The walk's list of atoms grew to three times the length it counted, by
  copies of kept runs alone: a copy is now a moment of the bytes count
  (`heldCopy`).
- The arena kept each old buffer of each large list (#2855): `WalkArena`
  gives blocks of 64 KiB or more their own allocation, freed or remapped where
  they grow. A slice of a list held across an append read the old buffer,
  which the arena kept (`finishDemands` holds the write's atoms), so a safe
  build retires each let-go block poisoned until the walk ends, and the tests
  that hold a write's atoms check that the list did not move (§9). The arena
  alone held 920 MB on the perf scenario, 390 MB with this.
- A join may also keep several settled arm runs (`segsApart`).

Withdrawn: reading every met arm's run alone (`segsApart` for runs that are
neither settled nor in the tree). It cut the 140-wide neighbour from 775 to
466 MB, but `checkJoinRun` showed the per-arm runs differ from the whole on
pages and on node programs with cells (blind tester). That shape is #3040.

The manager folded in CI's check_test 10 s timeouts. Timed at 15ce7175ad,
a9ae46a17e, 235e827487, 7cb4ef7c9e and the fix (self-hosted ReleaseSafe,
quiet): nothing grew in time between the commits; 235e827487 tripled the
memory of the chain shapes (207 to 686 MB; writes 5000: 302 MB to 1 GB),
which a loaded runner pays in faults. With the fix the chain limits take
2.4-2.5 s (from 3.8-4.0) at 152-192 MB; module-most, pairs and
module-budget are unchanged (2.7-4.4 s, units of 2^27 at their cap);
locals-after-limit is 4.4 s of which the type check alone is 2.6 s.

Evidence, base 235e827487 (and 7cb4ef7c9e) against the final code, safe
builds unless said: all 3 472 ownership roots dump the same; the fix lanes'
exhaustive generator (34 560 programs, `run.mjs --mode=both`) identical
(15 852 SAME, 18 708 REFUSED, no TRAP, DIFF or CRASH; base's one TIMEOUT is
load) and safe against fast 34 560 ok; 47 643 evidence programs (the
evidence directories, the families fix339 ran, JL, JK, JB, dicts, folds,
handed-back, every `browser/inline` page): 46 725 SAME, 879 with no dump on
either side, 39 changed, each a limit becoming a refusal or the reverse, no
acceptance changed; 128 multi-module fixtures warm against `--no-cache`
agree; the blind tester's 7 212 programs agree. Ledger: verdicts identical
(1 685, 1 653, 32), v3 2 388 to 2 186 ms. The scale generator (`gen/joins.mjs`,
1 688 programs): max 3.9 s and 2.8 GB before, 1.0 s (with the type check of
a 40 000-line file) and 568 MB after; two `if` chains of records, 10 wide in
six joins, went from judged in 0.4 s to a limit. test-perf v3 green, the new
scenario 571 ms and 392 MB against 1 500 ms and 700 MB.

**What I learned**

- A charge taken and ignored is not a bound: `_ = f.charge(n)` followed by
  the work means the budget only decides the verdict, not the time.
- An arena hides use of stale slices. Freeing old buffers needs a detector,
  so the safe build poisons instead of freeing.
- A per-arm shortcut that is exact for settled and tree runs is not exact
  for runs met with their arm: the safe check found it at once, on the most
  ordinary page.
- Honest counting turns some programs that were judged into limits: their
  real work was already a budget's worth (about 5 ns a unit).
