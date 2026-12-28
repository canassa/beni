# The readers of runs in `src/own/Frame.zig`, for shared-history runs

The inventory that slice 3 (#3313) converts, group by group. The contract is
`docs/design/ownership-kernel.md` §8.1; slice 2 (#3312) makes the segments. Part of #3298.
Made on master `12640d3eea` (2026-12-29).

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

## The order, and why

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
