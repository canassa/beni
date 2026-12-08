## 2026-12-03 18:45 CET — Port the discarded-statement release fix to master

**What I did**

- Cherry-picked 52086ecaaa (the `Opt.runKeeping` fix of #2748) onto master. It
  applied with no change to `src/js/Opt.zig`, the `backend.md` §4 amendment or
  the fixtures.
- Ran the four fixtures against master's `Opt.zig`: `run/DiscardedCaseFoldedArmRelease`
  (plain `--release`), `run/DiscardedCaseStoreRelease` and
  `run/DiscardedCaseInlinedStoreRelease` (in place, release) each threw
  `TypeError: Cannot read properties of null (reading '$')`, and
  `emit/release/inline/DiscardedCaseStore` differed from its golden. With the
  fix all four pass.
- #2547 does not reproduce on master with or without this fix: master fixed it in
  42490ac7a5 (#2512). #1699 is a different defect (`Lower.bindSubject` effect
  marker, on the workers branch) and this fix does not touch it.

**What I learned**

- The two forms of #2748 on master are one defect: the optimiser judges a listed
  statement alone, and the specialiser changes the list after lowering.
