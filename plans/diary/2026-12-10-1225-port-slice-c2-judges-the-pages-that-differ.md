## 2026-12-10 12:25 CET — Port slice C2: the pages that differ, judged

**What I did**

- Copied the 42 `browser/tea/` and `browser/dom/` pages of `plans/966-port.md` §2.2 group C
  into `browser/inline/` under a prefix, wrote their `browser-inline` transcripts with
  `BENI_WRITE_EXPECTED=1`, and read each against the old golden, with the sources and the
  design documents.
- 19 pages moved: a decided rule explains each difference (a handler's message read at the
  event, no render loop, no identity skip, `view`'s `let`s and statements run when what they read
  is written, the dispatch's queue, move order not kept, a listener on its element). 17 of them
  were already covered by an `inline/` page of the same source and the same transcript; two
  `dom/` pages were copied (`PointerNested`, `PointerButtonsDom`).
- 23 pages stay `blocked C2`, each line naming a defect issue: #2616, #2530, #2675, #2667,
  #2676, #2677, #2679, and three opened here, #2856 (a fiber `update` spawns with
  `Task.spawnDetached` neither stops the page with its throw nor is stopped by a defect), #2857 (a
  controlled input with no handler keeps the user's edit) and #2858 (two effectful holes drawn out
  of source order, the owner's decision).
- Corrected two `inline/` headers that described a pinned defect as a rule or left it out:
  `ShowAndBranches` (#2530) and `EveryRenderNested` (#2858).

**What I learned**

- The earlier lanes that copied these pages to `inline/` had already written most of the
  verdicts into header comments. One header was wrong: `inline/ShowAndBranches` said "markers
  only" while its golden pins #2530's identity defect, because #2729's fix is on the v3 branch
  and not on master. A header is a claim to check, not a verdict.
- `browser-inline`'s task hooks (`Task.onDefect`, the teardown's `closeTasks`) are installed
  only when a program makes a command scope. A sandbox whose `update` spawns a detached fiber has
  neither, so its throw leaves the page running.
- The ledger's `blocked` takes a slice, never an issue, so a defect page names its issue in the
  state cell and stays `blocked C2` until the fix moves it.
