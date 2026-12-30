## 2026-12-27 18:21 CET — release specialise linear in a page's helper arms

**What I did**

- Took #3268 (blind round U): a `browser-inline` page of n arms that each call a small markup
  helper made `--release` grow as n² in time and memory (3.3 GB at n = 400, 11.8 GB and 41 s at
  800), all in `specialise`.
- Found three causes with massif and with a tally of arena bytes by return address (a probe I
  did not commit):
  - constructor folding left the name scan of `main` stale after each list it rewrote, so each
    fold walked all of `main` again;
  - each fold made two `Copy` tables as long as the module's names;
  - fact 3 made one summary per region's `r`, each folding all 2n rows: 2n² copy edges.
- Fixed all three with no change to any output. `srList` updates the scan with `retract` and
  `extend` in constructor mode too. The folds share one pool of tables (`foldTables`). An edge
  between two one-deep summary vars links nothing (`Pts.linksAcross`).
- n = 400 now takes 0.09 s and 89 MB; 800, 0.14 s and 132 MB. ReleaseSafe at 400 went from 14.2 s
  to 0.72 s. The gates, with a fresh run-hash directory, are green, and no golden changed.
- Added a `test-perf` scenario that judges instructions and peak memory (`Perf.memoryRatio`), an
  as-built note in `backend.md` §9, and #3271 for three `check` scenarios of `test-perf` that are
  red on the base too.

**What I learned**

- massif with `--pages-as-heap` names whichever call opened an arena chunk, and chunks double, so
  it is a pointer, not a tally. A per-return-address count in `Arena.alloc`, symbolised with
  `addr2line -i`, gave the real split at once.
- The hidden `--points-to-largest` flag records where each var of fact 3 came from. With a dump of
  the vars of most edges in and out, it named the regions and their `r` within one run.
- The generated widget apps of #352 are now refused with `OWNERSHIP CHECK TOO LARGE`, so #352 can
  no longer be measured the way it was filed.
