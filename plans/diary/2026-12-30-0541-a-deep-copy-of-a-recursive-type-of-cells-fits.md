## 2026-12-30 05:41 CET — a deep copy of a recursive type of cells fits its budget

**What I did**

- #3361: `copyNode`, a deep copy of `run/RecursiveTypeOfCellsWalked`'s `Node`, was
  `OWNERSHIP CHECK TOO LARGE`. In a build with no budget, its walks needed 118.9 million units
  against 5.5 million. In the new fixture `run/RecursiveTypeOfCellsCopied`, a smaller `Cell`, they
  needed 26.5 million against 5.3 million.
- I profiled it with inclusive counters in a no-budget Debug build. The cost is `D⁴` in the size `D`
  of the type's deep level. `List.map xs copyNode` answers `copyNode`'s answer. Through `List.map`'s
  `a`, each of the D locations of that deep level is `Loc.all` and holds the same D parameter
  sources, and each source resolves to D atoms. That repeats at each location of the caller.
  `flowRenews` adds cells × D × D more.
- I made three things once (kernel §8, three dated rules; §9, three rows):
  - a callee's result entries with the same sources (`sameQuestion`, `askedAs`, checked by
    `checkAskedAs`);
  - the shared run of #2539, now also for a read of an empty suffix (`suffix_read`,
    `noLabelsBelow`) and for `version` runs (checked by `checkSharedRun`);
  - each holder source that a walk of renewals resolves (`resolveOnce`, checked by
    `checkResolved`).
- `copyNode` now needs 2.0 million units in the fixture, and 4.0 million (73%) in the issue's
  program.

**What I learned**

- No one of the three rules is enough. Measured on the issue's program:
  - result entries asked once, alone: 11.9 million;
  - shared runs, alone: 10.8 million;
  - those two together: 5.42 million, 99% of the budget;
  - all three: 4.0 million.
- The first test for asking an entry once was `cv >= Loc.all`, and it never fired: the entries had
  a `cv` of 0 under a wide holder entry. The test that matters is whether `answerPart` is `none`.
- `fieldsOf n = … List.concatMap xs fieldsOf` over the same kind of type was a limit on `master` too.
  The branch judges it. The sweep generator `rcopy` has it.
- The review found a gap in the first rule. The first entry was kept where its sources asked no new
  question (`nseen` did not grow). A question met again adds `beside` only once it is done, and the
  entry's own question is done after the entry. So a later entry would add what the first did not.
  Now an entry is kept only where its sources met no question at all (`SrcState.nold`). The counts
  did not move.
