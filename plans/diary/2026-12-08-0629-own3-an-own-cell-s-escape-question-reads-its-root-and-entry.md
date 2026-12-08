## 2026-12-08 06:29 CET — own3: an own cell's escape question reads its root and entry only

**What I did**

- #2832: with `Js.Ref` a cell for v3 (#969, prec263's patch, applied in the worktree only),
  `Schema.shapeOf` passed its work budget (8 726 528 units) in the third round of its group, so
  `Schema` published no contract and 12 safe fixture lines moved to refused. Measured with a
  local work profile (units by call chain, never committed): of the 3.5 million units of each
  round, 2.35 million were `freshSrc`'s escape scan in `finish` (`atomSrcsIn`): each own cell the
  frame names asked of every escape atom of the frame. A recursive type that holds cells names an
  own cell at each location of its deep level and, through the callbacks that renew the cells
  (`flowStored`), lets as many atoms escape: the scan was the square of the type.
- Fix (`Frame.escIndex`): the frame indexes its escape atoms by root and entry, a lookup each,
  once; a question reads a lookup and the escape atoms at its own root and entry that it has not
  tested. `overlap` already required one root and one entry, so the answer is the scan's. Safe
  builds compare the two where at most 256 escape atoms are new. Kernel §8 paragraph and §9 row.
- With the patch and the fix, `shapeOf` is judged in four rounds of about 1.3 million units (5.6
  million of 8.7), and the 46 `Schema`-importing roots dump exactly as on the base (the 12 lines
  accepted again). The declaration itself is not pushed; the rebased patch is kept for its slice.
- Fixture on today's branch: `run/RecursiveTypeOfCellsWalked`, a recursive type that holds core
  `Ref` cells (a `Cell` of a state, a body and six memo cells) walked by a function whose
  callbacks renew them. Before: `limit shapeOf` (6 433 280 units), the build stopped. After:
  judged at 4.1 million, the push accepted and written in place. v2 stops at its summary-size
  limit on this type, so the fixture has a `.v2.unchecked` golden and four known-limit lines.
- Evidence (no declaration): v3 dumps of all 3 025 roots before and after: one change, the new
  fixture (limit → accepted). Ledger (`--checkers=v1,v3 --roots=real`): 310 of 319 before and
  after, every line the same. Work (a local counter): `core` 12.39 → 10.80 million walk units
  (`Schema` 5.92 → 4.33 million), `bench/corpus` 9.554 → 9.551 million. `run.mjs --mode=both`:
  `browser/inline` 469 (439 SAME, 30 REFUSED), `handed-back` 2 592 (all REFUSED), `dicts` 7 164
  (971 SAME, 6 193 REFUSED): 0 faults. v3 time (ledger, one run, load 45): `bench/corpus` 1 030 →
  923 ms, `core` 1 019 → 973 ms. One adversarial reviewer: no unsafe program.
- The two timed `check_test` cases (10 s) failed on the base binary too, at load 55.

**What I learned**

- The work counter is the profile: counting units by the return addresses of `tick` and
  `charge` (a frame-pointer walk in a Debug build) named the quadratic loop in one run.
- A memo keyed by the question does not bound a scan whose question set grows with the type:
  the key was right, the scan per new key was the cost.
