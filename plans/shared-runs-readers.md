# The readers of runs in `src/own/Frame.zig`, for shared-history runs

The inventory that slice 3 (#3313) converts, group by group. The contract is
`docs/design/ownership-kernel.md` §8.1; slice 2 (#3312) makes the segments. Part of #3298.
Made on master `12640d3eea` (2026-12-29). The cost was measured by group and the order
amended on master `e7fe2706b1` the same day (*The cost on the chains, measured 2026-12-29*, *The
order, amended 2026-12-29*).

## How it was counted

A *direct reader* reads the store of runs, `Frame.atoms`, by index or slice
(`f.atoms.items[…]`, 131 places) or whole (`f.atoms.items` handed to a test, 5 places):
**136 reads in 79 functions** (a function written `noinline fn` counted too). Lane runs418's figure of 146 counted another pattern. The 136 hold edits in place as well as reads: the stamps of `recordOf`, `listOf` and `oldNames`, `renameContents`, `oldAsIn`, `atPositions`, `escapeUnplaced`, `escapeHidden`, `cellAtoms` and `demand`'s filter. Those are what kernel §8.1 item 2 (*a segment never changes*) replaces with new segments. Not
counted: `f.atoms.items.len` (165 places, cursors of the producers), and the appends and
shrinks (81), which are how producers build a run.

The direct readers are not all the readers. A run also reaches a test as a slice that a
walk copied (`leaves`, `leavesOwn`, `rootLeaves` into `out`, `scratch`, `leaf_buf`,
`join_buf`, `paired_buf`, `held_lost_atoms`). So each group below names the **tests**
that read those slices beside the direct readers. The number after a direct reader is
its count of direct reads.

Each group is what one slice-3 pull request converts. A group that is converted reads
segments by §8.1 item 5; a group that is not reads the flattened run (§8.1 rule A), so
its answers stay right whatever the order.

## The cost on the chains

Three profiles of the Result chain at 64 lines (units, Debug), each by function:

- **P1**, lane runs418, master `12640d3eea` with lane fix416's floors: 16.1 M units. The
  repeats (`uniqueTail`, `fewIn` in `leafKeep`, `uniqueJoin`, `demand`, `applyAt`) about
  5.0 M; `meetRun` about 4.3 M (from the joins walked by `argLeaves`, `finish`,
  `applyAt`, `otherLeaves`, `recordUpdate`); the overlap tests and the index about 1.2 M;
  `copyAtoms` about 0.6 M; about 5 M not named by the report.
- **P2**, lane runs418, master: 26.97 M units (6.70 M at 32 lines). The later-read test
  walked 40 703 pairs, every one `.no`, at about 300 units each: about 12.3 M. The floors
  pass over 40 395 of them.
- **P3**, #3298's body (lane fix406's branch): 26.6 M units, 12.1 M in the walk
  (`meetRun` 3.3 M, `uniqueThin` 1.7 M, `fewIn` 1.7 M, `leafKeep` 1.6 M, `demand` 1.3 M,
  `otherReaches` 1.1 M) and 14.2 M in `finishDemands` (`reach` 6.1 M, `leavesOwnWalk`
  3.2 M, the pairs passed over 2.0 M, `rootReach` 1.2 M).

The shares below are of master at 64 lines (P2), with P1 and P3 for the walk. They are
of profiles by function, mapped to groups, so they are estimates. The first pull request
of slice 3 profiles by group (a count of units for each group of this file), and each
later one quotes that profile before and after.

| # | Group | Share at 64 lines |
|---|---|---|
| 1 | The later-read test and its floors | about 12.3 M of 26.97 M (46%) |
| 2 | The write's set and the call's operand tests | about 2.5 M (9%): the index and overlaps 1.2 M (P1), `demand` 1.3 M and `otherReaches` 1.1 M (P3) overlap with it |
| 3 | Versions, updates and call answers | about 1 to 2 M (4 to 7%): `copyAtoms` 0.6 M (P1) and the repeats of `applyAt` (part of P1's 5.0 M) |
| 4 | The join's walk and the walk's memos | about 6 to 7 M (22 to 26%): `meetRun` 4.3 M (P1) and the repeats of `leafKeep` and `uniqueJoin` (P3: `leafKeep` 1.6 M) |
| 5 | The duplicate tests | not measured apart (in P1's 5 M not named) |
| 6 | The traversals of `finish` and of the contract | not measured apart (in P1's 5 M not named) |
| 7 | Cells (§13) | none: the chains hold no cell |

## The cost on the chains, measured 2026-12-29

Lane plan428 measured master `e7fe2706b1` on azathoth: the five chain forms of lane runs418's
`gen.mjs` (Result, Maybe, another module's helpers, a browser-inline page, and the
`Maybe.map`/`withDefault` arms of #2963). The times are a ReleaseFast `-Dcpu=x86_64_v3` beni,
`check --no-cache --jobs=1`, `ownership_module` ms, the lowest of 3 runs. The profile is a throwaway
ReleaseFast build. It adds the units of `Frame.charge` and `Frame.tick` to the function that counted
them, and it reads the time stamp counter where a scope begins and ends. The scope is the innermost
of: the caller (`finishDemands`, `demand`, `otherReaches`/`otherLeaves`, `applyAt`,
`expandSrcs`/`answerSrcs`, `versionOf`/`recordOf`/`listOf`, `deriveLinearSplit`, `finish`, and the
closure path, which is `reachWalk`'s `allLeaves` of a closure or of a list part); and the kind of
work (the producers `meetRun`, `uniqueTailIn`, `uniqueThinIn`, `uniqueJoinIn`, `fewIn`, `leafKeep`,
`copyAtoms`, `rootLeaves`, `leavesOwn`, `leavesOwnWalk`, `argLeaves`, `allLeaves`, `leaves`,
`pairedLeaves`, `atPositions`, `oldNames`, `escapeOnly`; the tests `atomsReach`,
`atomsReachIndexed`, `overlapIndexed`, `overlapWrite`, `reach`, `reachWalk`, `rootReach`,
`runReaches`, `runOld`, `dropRun`, `useSettled`, `useReaches`, `floorApart`, `writeTops`,
`indexWrite`). The profile build has no budget, so it runs past the 33 554 432 units, and its time is
10 to 15% above master's. A share of time is a share of the profile build's time.

**Time** (master; LIMIT is the budget; in brackets, the profile build with no budget):

| form | 32 | 64 | 128 |
|---|---|---|---|
| Result | 23.3 | 94.9 | LIMIT (438) |
| Maybe | 22.2 | 92.3 | LIMIT (451) |
| other module | 22.3 | 93.2 | LIMIT (444) |
| page | 23.8 | 97.8 | LIMIT (447) |
| arms (#2963) | 9.6 | 56.3 | LIMIT (454) |

**Units by group** (millions, the whole module; the Maybe, other-module and page forms are within 2%
of the Result form in every row):

| group | kind | Result 32 | 64 | 128 | time at 128 | arms 32 | 64 | 128 | time at 128 |
|---|---|---|---|---|---|---|---|---|---|
| 1, later-read pairs | producers | 0.12 | 0.49 | 1.99 | 3% | — | — | — | — |
| 1, later-read pairs | tests and own | 0.38 | 1.55 | 6.28 | 7% | 1.13 | 6.46 | 39.41 | 32% |
| 1, closure path | producers | 0 | 0 | 0 | 0% | 0.64 | 5.69 | 45.56 | 57% |
| 2, write set and operands | producers | 0.55 | 2.34 | 9.63 | 11% | — | — | — | — |
| 2, write set and operands | tests and own | 0.45 | 1.88 | 7.73 | 9% | — | — | — | — |
| 3, calls, answers, versions | producers | 1.63 | 6.76 | 27.58 | 50% | 0.21 | 0.71 | 2.50 | 5% |
| 3, calls, answers, versions | tests and own | 0.18 | 0.59 | 2.10 | 5% | 0.07 | 0.16 | 0.45 | 1% |
| 5, duplicate tests | own | 0.03 | 0.13 | 0.52 | 1% | — | — | — | — |
| 6, `finish` | producers | 0.48 | 1.74 | 6.63 | 8% | 0.07 | 0.19 | 0.60 | 1% |
| 6, `finish` | tests and own | 0.07 | 0.29 | 1.18 | 4% | — | — | — | — |
| the rest of the walk | producers | 0.06 | 0.25 | 0.99 | 2% | — | — | — | — |
| all | | 4.02 | 16.14 | 64.85 | | 2.21 | 13.49 | 89.50 | |

A dash is less than 0.5% of the row's form, and rows under 0.5% are left out, so a column sums to a
little less than its total. The producers of each row are group 4's code (the walk), counted under the
caller that ran them: group 4 has no row of its own. By kind of work, at 128 lines, Result: `meetRun` 18.05 M
(34% of the time), `uniqueTailIn` 15.58 M (13%), `fewIn` 6.44 M (7%), `copyAtoms` 3.60 M (8%),
`overlapIndexed` 4.35 M (3%). Arms: `meetRun` 14.77 M (23%), `atomsReach` 14.50 M, `uniqueTailIn`
14.01 M, `overlapIndexed` 13.82 M, `fewIn` 11.06 M, `atomsReachIndexed` 7.99 M.

**What the chain frame holds** (Result; arms in brackets):

| lines | entries (`rents`) | segments (`rsegs`) | contexts (`ctxs`) | atoms (`atoms`) | segments' contexts (`rseg_ctxs`) |
|---|---|---|---|---|---|
| 32 | 320 (512) | 4 424 (1 545) | 2 919 (2 051) | 48 395 (5 312) | 77 908 (11 391) |
| 64 | 640 (1 024) | 8 968 (3 113) | 11 975 (8 195) | 203 115 (20 864) | 323 604 (45 311) |
| 128 | 1 280 (2 048) | 18 056 (6 249) | 48 519 (32 771) | 832 043 (82 688) | 1 318 804 (180 735) |

**Where the quadratic term is.**

- **The Result forms: the producers' passes over the history, under every caller.** The producers
  count 72% of the units and 74% of the time. Each row grows four times for each doubling. At 128
  lines, each line calls `meetRun` 82 times, `copyAtoms` 81 times, `uniqueTailIn` 73 times and
  `leafKeep` 101 times, and each call is a pass over the O(j) history. Group 1, which slice 3 began
  with, is 13% of the units and 10% of the time. Lane runs425's figure is close: 14%.
- **The contexts.** Each name of the history has a context of its own: `both(first arm, last arm)`.
  The contexts and the segments' context lists grow as n². Almost each atom that `meetRun` meets
  needs a `meet` and a hash lookup of its own: 3 594 124 calls for 3 623 029 atoms at 128 lines.
  99.6%, 99.8% and 99.9% of those meetings (32, 64, 128 lines) are one rule: the first arm stays and
  the last arm becomes the join's arm (kernel §8.1, *Amended 2026-12-29*).
- **The arms form has a cubic term.** It grows 6.1× and 6.6× for each doubling, and its closure path
  grows 8×. The closure path (51% of the units, 57% of the
  time at 128 lines) walks each capture of a closure again for each write: 7 750 walks of 347 atoms
  each on average. The tests of those atoms are 44% of the units more.

**What slice 2's segments cost (#3323).** Master against a build whose `segsOn` is always false (no
segment is made), the same programs, the lowest of 3 runs, peak memory of the whole `beni check`. This is a run of its own, so its
master times are up to 7% above the first table's.
Every exit code is the same; the 128-line runs stop at the budget in both.

| program | master | no segments |
|---|---|---|
| Result, 64 lines | 100.5 ms, 41 MB | 86.9 ms, 36 MB |
| page, 64 lines | 104.5 ms, 45 MB | 83.2 ms, 41 MB |
| arms, 64 lines | 57.3 ms, 31 MB | 54.8 ms, 29 MB |
| Result, 128 lines | 228.1 ms, 86 MB | 185.2 ms, 77 MB |
| page, 128 lines | 224.5 ms, 91 MB | 183.9 ms, 81 MB |
| arms, 128 lines | 150.7 ms, 57 MB | 122.9 ms, 53 MB |

The segments themselves grow as n (18 056 at 128 lines). Their context lists grow as n², and they
are more than half of the memory that segments add to the Result and page forms (1 318 804 entries
of 4 bytes at 128 lines; about a fifth on the arms form). Slice 1 of the order below
removes those lists and the meeting notes (`rseg_ctxs`, `rseg_meets`), because a meeting becomes a
transform with no images. The rest of the cost is the copies of `segRange` and the segments of
scratch runs. Slice 2 cuts those, because it is the first slice that reads segments. So the segments
stay, and #3323 stays open until slices 1 and 2 have landed. Turning segment making off now would
save 4 to 20% of the time, but the code and its safe-build checks would then not run until slice 2.

## The order, amended 2026-12-29

The order below replaces *The order, and why*, which ranked the groups from profiles by function and
put the later-read test first. Measured by group, the later-read test is 13% of the Result forms.
Lane runs425 built its reader by §8.1 items 4 to 7 and stopped (#3313): the reader was slower in
wall time than the flat reader, because it visited about 915 segments for each reading with a list of
about 61 contexts each. Kernel §8.1, *Amended 2026-12-29*, gives the reasons and the rules that
change.

The bar (#3298) is the five forms at 200 lines in tens of milliseconds with master's verdicts. That is
a factor of about 20 over master (about 930 ms at 200 lines, extrapolated). It does not need a
constant cost for each line: the history read once for each line is about 160 000 atoms at 200
lines. It needs the history passed over a few times for each line, not about 80 times.

What every slice keeps, written *the verdicts kept* below: no program that is judged today changes
its verdict, a line or a diagnostic, and none becomes a limit; a limit can become a judgment (kernel
§8.1 rule D). Each slice is checked by the corpus, `run.mjs --mode=both` on the sweeps and the oracle.
Master stops at the budget at 128 lines, so a figure "at 128 lines" is of the profile build of this
plan, which has no budget: the same build before and after the slice. Each slice gives its profile in
this table's form, before and after.

1. **Arm contexts as fields** (#3329). The first and the last arm are two fields of an atom, and not
   an interned `both` context (§8.1, *Item 3, amended*). Flat code, the same answers. *Done when:*
   the verdicts kept; `Frame.ctxs` holds at most 8 contexts for each line of the five forms at 128
   lines; the segments keep no list of contexts and no meeting notes; and `meetRun`'s time at 128
   lines is at most half of what it was.
   *As built 2026-12-29:* 4 contexts for each line on every form; `meetRun` at 128 lines 296 → 56 ms
   (Result) and 286 → 52 ms (arms); the units 64.85 → 50.43 M (Result) and 89.50 → 77.68 M (arms).
   The first-arm test is a depth bound, since a signature of fixed size filled (kernel §8.1, *As
   built 2026-12-29*).
2. **Each join walked once for each key in the frame** (#3330, group 4). It needs slice 1. A
   frame-wide memo of each join's met and kept run, at the top of a walk too, and the producers of
   §8.1 item 2 as segments. A hit gives the segment, and the readers that are not converted read its
   kept flattening. Scratch runs make no segments (#3323). *Done when:* the verdicts kept; on the
   Result form at 128 lines, `meetRun`, `copyAtoms` and `uniqueTailIn` are each called at most 10
   times for each line; and its units are at most half of what they were.
3. **The closure path** (#3331, #2963). It does not need slices 1 and 2 and can run beside them.
   The later reads of a closure cost no walk of its captures for each write. A prototype found that
   the cheap keys do not work (see the issue). *Done when:* the verdicts kept; the arms form's units
   grow at most 4.5× from 64 to 128 lines; and at 128 lines the closure path is at most 10% of its
   units.
   *As built 2026-12-29, not done:* a later read of a closure tests the atoms of every arm that its
   floor walked, indexed once by root and entry, and walks only where one of them reaches (kernel
   §8, *A later read of a closure reads the closure's kept atoms*). The arms form's units at 64 and
   128 lines are 11.94 → 6.19 M and 77.68 → 33.69 M, a growth of 5.4×, not 4.5×; the closure path at
   128 lines is 45% → 10.5% (34.84 → 3.55 M). The other four forms count the same units. The rest of
   the growth is the later reads that are not closures (25.50 M at 128 lines, 6.0× from 64), group 1
   of slice 4 (kernel §8.1, *As built 2026-12-29, slice 3*).
4. **The readers on segments, by their share** (#3313), with §8.1's amended items 3, 5 and 7. This
   is one pull request for each group. The order is by the share of the time at 128 lines today:
   group 3 (calls, answers and versions: 55%, 50% in its producers), group 2 (write set and operands:
   20%), group 6 (`finish`: 12%), group 1 (the later-read test: 10%). Lane runs425's patch is group
   1's start, once slices 1 and 2 have landed. Group 5 (1%) comes after them, and group 7 stays flat.
   Before each group, the profile is measured again, and the order follows it. *Done when*, for each
   group: the verdicts kept; that group's units at 128 lines are at most half of what they were
   before the pull request; and no form is slower in wall time at 32 or 64 lines (master) or at 128
   lines (profile build). For the last group: #3298's bar, on a release build at 200 lines.
5. **What is left.** If slices 1 to 4 do not reach the bar, the choices left change what the checker
   accepts (for example, an old name that gives up its first arm once the arm's `case` is left), or
   they change the bar. Those choices are the owner's, with a measurement of what each one would
   newly refuse.

## The order, and why

*Replaced by "The order, amended 2026-12-29" above. Kept for the reasons it gave.*

1. **The later-read test first.** It is the largest share, and each of its tests asks
   whether one atom does something, so it reads segments by §8.1 item 5 with nothing
   more. It saves its own passes at once, even while other readers flatten the same
   segments: its cost is a pass for each pair, not the copy.
2. **The write's set and the operand tests.** Each write copies and makes unique the
   history of what it writes (`demand`), indexes it (`indexWrite`) and tests it against
   each other operand (`otherReaches`). Tests of one atom again, plus the index by
   segment signatures (§8.1 items 6 and 8).
3. **Versions, updates and call answers.** Their readers (`oldNames`, `checkOldNames`,
   `SrcState`, `SharedRun`) and their producers' repeats. After groups 1 and 2, these
   are the readers that flatten the runs that a call answers.
4. **The join's walk and the walk's memos.** The producers: a join's run as `kept(cat(map
   …))`, the memos as segment ids. Their copies and repeats go away only when no reader
   of what they make flattens it, so they come after the readers of groups 1 to 3.
5. **The duplicate tests.** `deriveLinear` runs at each new root, over pairs of its
   entries, so a record whose entries hold the history reads the history at each line.
6. **The traversals of `finish` and of the contract.** They run once for each frame, but
   over every run of every root, so a flat run of each line is O(n²) over the frame.
   This is the last group the chains need: after it, nothing on their path flattens.
7. **Cells stay flat.** They are not on the chains' path. A group of them is converted
   only where a measurement shows one on a hot path.

## The groups

### 1. The later-read test and its floors

Tests of one atom against the write in judgement, with the write's query (§8.1 item 5).

- Direct readers: `finishDemands` 3, `runReaches` 1, `dropRun` 1.
- Tests on copied slices: `useReaches`, `reach` (`reachWalk`), `refReaches`,
  `entryReaches`, `rootReach`, `rootDirect`, `runsReach`, `useSettled`, `checkUseSettled`,
  `checkDropped`, `checkRunsOld`, `atomsReach`, `atomsReachIndexed`, `overlapIndexed`,
  `atomLive`, `pairLive`, `isOld`; the facts `runOld`, `runFact`, `noteRunOld`,
  `RunEntries.low`; the memos `reach_no`, `drop_old`, `LeafKey.drop`, `JoinKey.at`.
- Lane fix416's floors (`valFloor`, `rootFloor`, `floorApart`), if they land first, read
  the summaries of §8.1 item 6.
- What changes: a segment under a stamp at or after the write's time answers no in a
  unit; a residual with no stamp reads the segment's atoms once for each residual; the
  memo lives as `reach_no` does.

### 2. The write's set and the call's operand tests

- Direct readers: `demand` 15, `indexWrite` 1, `makeIndex` 1, `dropWritten` 1.
- Tests on copied slices: `overlapWrite`, `overlapAny`, `markWrite`, `ApartIndex`
  (`apartFew`), `otherReaches`, `otherLeaves` (its kept reads), `checkApartWrite`,
  `refReaches` from `otherReaches`, the escapes' overlap (`esc_atoms` against the write).
- What changes: a write's set is a segment; its permission scan (the first refusing
  atom, in order) is a fold for the first atom; its index answers by segment
  signatures (§8.1 item 8). Its `uniqueTail` and its `list_only` filter stay on the
  flattened set until the readers of that set are all converted. `demand`'s test that two
  demands at one call are one compares segment ids first, then the flattened sets.

### 3. Versions, updates and call answers

- Direct readers: `expandSrcs` 7, `oldNames` 2, `checkOldNames` 1, `checkAllOld` 1,
  `atPositions` 1, `pairedLeaves` 1, `argLeavesKept` 1, `applyAt` 1, `checkSharedRun` 2,
  `heldLost` 2, `answerSrcs` 3, `takenOwn` 1, `takenAtLiteral` 1, `recordOf` 1, `listOf` 2, `escapeOnly` 3,
  `escapeUnplaced` 1, `escapeHidden` 1, `supplyAtomsSend` 3, `supplyLost` 2,
  `giveAtoms` 1, `ownGive` 1, `madeOfParts` 1.
- Tests on copied slices: `SrcState` (`old_first`, `olds`, `written`), `SharedRun`,
  `holdsDuplicated`, `noteEscape`, `copyAtoms` 1 as the producer of an entry's copy.
- What changes: an answer entry is a `cat` of `map`s of its arguments' runs (§8.1
  item 2); a stamp (`oldNames`), a position (`atPositions`) and an unstamp
  (`escapeUnplaced`, `escapeHidden`) are transforms. `old_first`, `escapeOnly` and
  `takenOwn` read positions and stay on the flattened run (§8.1 rule C).

### 4. The join's walk and the walk's memos

- Direct readers: `copyAtoms` 1.
- Producers and tests on copied slices: `rootLeaves`, `leaves`, `leavesOwn`,
  `leavesOwnWalk` (`.ref` with `pos`, `.built`, `.join`), `leavesSet`, `leavesAs`,
  `leafHit`, `leafKeep`, `join_memo`, `joinKeyAs`, `meetRun`, `meet`, `armSettles`,
  `segUnder`, `segsApart`, `uniqueJoin`, `uniqueTail`, `uniqueIn`, `uniqueThin`,
  `fewReadings`, `fewIn`, `zeroOf`, `checkJoinRun`, `checkKeptRun`, `versionOf`.
- What changes: a join's run is `kept(cat(map(arm, meet arm) …), uniqueJoin)` with the
  context images made at once (§8.1 rule B); a memo hit is a segment id.

### 5. The duplicate tests

- Direct readers: `deriveLinearSplit` 4, `callDraft` 2.
- Tests on copied slices: `deriveLinear`, `runsShare`, `shareWith`, `checkShare`,
  `checkShareCuts`, `dupOverlap`, `viaApart`, `via2Apart`, `partDup`, `markShared`,
  `runsTwice`, `runsApart`, `partsOf`, `partApart`, `dupPairs`, `argsDuplicated`, `argsApartAt`, `holdsDuplicated`, and `expandSrcs`' and
  `answerSrcs`' tests between parts (counted in group 3).
- What changes: a test of two runs folds over the segments of each, with a memo for two
  segments and their residuals, and pairs with no signature bit in common are passed
  over (§8.1 item 8).

### 6. The traversals of `finish` and of the contract

Walks from atom to root to entry run, each entry once.

- Direct readers: `markAtoms` 1, `runGround` 2, `restsOnCapture` 1, `atomCells` 1,
  `atomSrcsIn` 1, `holdsAnswer` 1, `storeNamed` 1, `paramLocsOf` 1, `pathMark` 1,
  `publishPaths` 1, `rootHolds` 1, `ownAtomKeys` 1, `ownRootKeys` 2, `ownContract` 1,
  `newItem` 1, `escapeStoredFresh` 1, `atoms` (at line 24411) 1, `of` (at line 23380) 1.
- Tests: `groundOf`, `ownGround`, `markAtom`, `atomSrcs`, `siteHolds`, `ownEchoAtom`,
  `checkEmpty`.
- What changes: a walk marks each segment that it has read, as it marks each entry
  today, so each segment is read once for each walk. Its output must be the flat walk's,
  in the same order where the order reaches a contract's bytes (§8.1 item 10).

### 7. Cells (§13), which stay flat

- Direct readers: `cellResult` 3, `cellOrigins` 1, `shareAtoms` 1, `shareCell` 1,
  `cellsApart` 1, `renewHandleOf` 3, `tagPaths` 1, `playState` 5, `oldAsIn` 2,
  `playParks` 2, `playRunBegin` 1, `answersWritten` 2, `staleAt` 1, `writtenBefore` 1,
  `publishMoments` 2, `switchHere` 1, `cellAtoms` 2, `probeCells` 2, `parkedHeld` 1,
  `finishProbes` 1, `markHandles` 1, `registerWriter` 1, `revokeWriters` 1,
  `parkedAgain` 1, `captureCells` 2, `heldAtOther` 2, `heldInOtherCell` 3,
  `renameContents` 1.
- Why flat: `cellResult` reads the number of atoms of an entry; `oldAsIn`,
  `renewHandleOf`, `tagPaths` and `cellAtoms` edit atoms by facts of other atoms, so they
  are no transform (§8.1 item 3); the writers' fixed point compares states name by name.
  `renameContents`' `ren := t` is a transform, made on a version before `finishVersion`
  makes it the root's latest, which every reader then reads: it replaces the entry's segment
  (§8.1 item 2).

## Totals

| Group | Direct readers | Direct reads |
|---|---|---|
| 1 | 3 | 5 |
| 2 | 4 | 18 |
| 3 | 23 | 40 |
| 4 | 1 | 1 |
| 5 | 2 | 6 |
| 6 | 18 | 20 |
| 7 | 28 | 46 |
| All | 79 | 136 |
