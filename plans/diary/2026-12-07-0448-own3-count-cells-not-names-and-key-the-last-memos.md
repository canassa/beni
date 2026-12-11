## 2026-12-07 04:48 CET — own3: count cells, not names, and key the last memos

**What I did**

- #2773, a compiler panic in safe builds: `own3: result location 1 of a contract has no source,
  and the wide entry 1 above it holds 1 cells (kernel §3.4)`. A function that answers, through a
  name, a fold or `Ref.modify` whose accumulator starts and stays empty: the name's type is
  generalised (`∀a. List a`), so the answer is read at a type with more locations than the name's
  own. The level below the list is a `version` entry with an empty run, a new name of no cell.
  `finish` read it as no source, which is right; `checkEmpty` counted the name itself as a cell.
  No rule lost a source. The check now counts what each atom stands for, as `finish` reads it
  (`atomCells`). Release builds never ran it, so no verdict moved. Fixtures:
  `run/FoldEmptyAccAnswered` (`List (List Int)`, `List R`, a pair, a record; `foldl`, `foldr`,
  `Dict.foldl`, `Ref.modify`) and `browser/inline/FoldEmptyAccAnswered`; both panicked on the base.
- #2772 and #2749, memos sound only by luck: `captureCells` reads the chain above a use through
  `upOf`, so `flow` keeps no memo of it; `FlowKey` holds the call's site by value and `runsOnce`;
  the answer memo holds the question's scope (`whole`, `below`) as one ordered word, a finished
  question covering each smaller scope; `answerSrcs` passes up every part's `beside`;
  `runtimeCall` and `eventCall` call `revokeAt`; `coverHits` asserts its map is the table's map of
  its key. Kernel first: §6 rule 8, §8, §9, §13 item 12.
- Evidence: gates exit 0; v3 dumps of 2 983 roots: the panic fix changes only its two fixtures,
  the hardening two summaries and no verdict (bench/corpus `DictExtra.filterMap` gains `twice`,
  `run/SanitiserFoldAnswerFedRefused`'s `captured` gains sources); ledger (v1, v3, real roots) the
  same, 310 of 319 and 13; DY's 778 panicking variants SAME on every leg, its 18 CRASH programs
  build (6 SAME, 12 refused conservatively, the same with the panic fix alone); `run.mjs
  --mode=both` on `folds-callbacks`, `handed-back`, `dicts` and the 457 `browser/inline` pages,
  40 513 programs: 0 faults, and on the first three the same verdicts as the panic fix alone.
- One adversarial reviewer: no other panic; `atomCells` hides no real cell (12 accumulators that
  take parameter cells still read them). It found that the scope key refuses a safe caller of
  `filterMap` that writes its values (`twice`). The scope order is reached there, so no assertion
  can replace the key; the cost is #2774 (`beside` marks every enclosing part, not where the two
  askers part).

**What I learned**

- An assertion over atoms is an assertion over names: a `version`'s atom stands for its run, and
  an empty run is no cell. A check must read the fact the way its subject reads it.
- CR19's U3 was "unreached" only because the in-work entry swallowed it: `filterMap` meets its
  callback's answer with a larger scope in every build. Keying it made `beside` fire, which is
  the pessimistic side of a mark that is too coarse, not of the key.
