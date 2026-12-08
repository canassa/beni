## 2026-12-06 23:45 CET — key each memo of own3 by all its question reads

**What I did**

- Took #2771, the two leads from the review of #2770's fix, and audited the whole class: every
  memo, visited set and kept answer in `src/own3/` (two read-only audit agents and my own reading),
  each against what its computation reads.
- Four keys left out something their computation reads, and each was reached by a program that
  v3 accepted and that printed a wrong answer in place:
  - `SrcState.visit` (`answerOfCode`) left out the part of the holder's answer asked below the
    result entry, which `answerSrcs` reads as the part of what the holder hands. A holder that
    hands `.1` of its function's first answer at `.0` of the second call, with `same : a → a`,
    never found the list it answered (`run/AnswerPartAskedLive`; the record form printed `5 5`
    for `5 0` in `browser-inline`'s build, `browser/inline/RecordAnswerPartAskedLive`).
  - `Seen` (`answerOwn`, `ownSupply`) left out the code: the second arm of a join of functions
    that a fold's callback captured read as in work, and `c` of `λa → c` was pushed in place in
    each later run (`run/FoldJoinArmLive`, `browser/inline/RecordFoldJoinArmLive`).
  - `fresh_esc` (`freshSrc`) left out the atom's position in a list match, which `overlap`
    reads: an escape of `a` to a detached fiber was never tested for `a` once `b` was asked
    (`run/FreshEscapePositionLive`, found by an audit agent).
  - `SrcState`'s questions in work stayed in work after they were asked, so a question beside one
    (another path of a renewal in `renewHandleOf`) read as done and its part held nothing: `r1`
    held a function's answer only in the first path's context, and a push through `r2` was
    accepted (`run/RenewPathsAnswerLive`, `browser/inline/RecordRenewPathsAnswerLive`, which
    printed `3 3` for `1 3`; found by the adversarial reviewer). Each path now asks anew, and a
    part that meets a question another part finished is not apart from the others (`beside`). A
    first try, a stack of questions in work with no memo of finished ones, made the walk of a DAG
    of answers (`bounded-walk-faults/answers-dag`) pass its budget in the gates.
  - `runWritersFix` reran a writer only where its own cell changed, and `runEnd` marked an old
    writer to run again the same way, though a run reads every captured cell (not reached by a
    program; widened to every writer's cell, as §13 item 12 says).
- Widened too, with no program reaching them: readers that narrow to one part kept no entry at
  `Loc.all` (`answerOfCode`, `answerOwn` twice, `DraftSink.answer`, `argEntries`), and `below`
  leaked into the question `handedAnswer` asks.
- Kernel first: §4.1, §6 rule 8 (*A question in work is one part of the answer*, amended), §8
  (`freshSrc`'s key) and §13 item 12 (b).
- Evidence: gates exit 0; dumps of 2 981 roots: no verdict moves but two fixtures that gain
  accepted demand lines (`CellTwoCellsOneList` and its live twin) and the fourteen new fixtures;
  ledger (v1, v3, real roots) the same: 310 of 319, 13; `run.mjs --mode=both` on `folds-callbacks`,
  `handed-back`, `dicts` and the 454 `browser/inline` pages, 40 510 programs: 0 faults.

**What I learned**

- A memo's key is the question, and the question is everything the guarded computation reads:
  not only its arguments but the copies of a `Use` that keep one id (`u.code = cc` for a join's
  arms) and the fields of an atom that the test compares.
- A skip of a "seen" question looks like precision: the first leads were found only by asking,
  for each key, what two different questions can share it.
