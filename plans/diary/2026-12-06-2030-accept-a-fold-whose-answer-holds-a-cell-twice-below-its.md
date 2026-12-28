## 2026-12-06 20:30 CET — accept a fold whose answer holds a cell twice below its write

**What I did**

- Started E3 with #2570's row "a fold whose answer holds one cell at two places". Before, a
  fold refused its callback's answer (`supply`) when the callback's contract was `nonlinear`
  anywhere and the callback wrote the answer handed back.
- Kernel first (§6 rule 8, *One cell at two places of the answer, where the write reaches it*),
  then `src/own3/`. A contract now names the result entries at which a cell can be at two places
  (`Contract.dup_at`: `twice` entries, and entries whose atoms share a root and entry with another
  entry's, `Frame.markShared`). `answerOwn` refuses only where a named entry is at, above, or
  (for a deep write) below the written location. `fedDups` closes the list over the later runs.
  Where a holder hands a function an answer and the function is `nonlinear`, the holder reads the
  answer as `twice` (`answerOfCode`). The block version is 4.
- Root dumps, before and after: 0 accepted → refused on any real root. Refused → accepted:
  `bench/corpus` `DictExtra` 22:5 and 64:15, `core` `Markdown` 1274:22, Sternhalma 101:5,
  `browser-tea` `Tea` 505:12 and 506:5, and `tests/platforms/gpu` `GpuDiff` 384:9. Ledger 310 of
  319, unchanged; v3's refusals with no v1 line went from 15 to 13.
- Fixtures: `run/FoldDupBelowWrite` (accepted, SAME in all four oracle legs) and
  `run/FoldDupAtWriteLive` (six live shapes, each refused). The v1/v2 parity of both is in
  `ownership-v2-known.txt`.
- Sweeps: of 42 343 programs (`folds-callbacks`, `handed-back`, `dicts` and the corpus as a sweep),
  601 went from refused to accepted and none the other way. All 601 are SAME in all legs of
  `run.mjs --mode=both`: 0 faults. No `browser-inline` page changed its verdict, so the shipped leg
  had no new page to build.
- One adversarial Opus reviewer found a hole in the first version (J1, J8, J9: `[ x, x ]` at one
  location, split with `[ u, v, …_ ]` by the next run, then written). `fedDups` closes it. The
  second pass found no new hole. It found an older one that `f1ba099900` accepts too: a linear
  callback brings one cell to two list positions over several runs (#2770).

**What I learned**

- The old global refusal also carried another fact: the holder's claims about a fold's answer.
  When the refusal was narrowed, `run/FeedbackPrevTwice`'s later write became accepted, until
  the holder read a fed-back `nonlinear` answer as `twice`. A narrowed refusal must be checked
  for the facts that other code read from it.
- The list-pattern rule (parts apart) depends on parameters being apart. A fold's fed-back
  parameter breaks that in two ways: through `nonlinear` (fixed here) and through runs (#2770).
- Running `beni build` inside `tests/corpus/run/` leaves a `.beni-cache` that the corpus reads
  as a fixture.
