## 2026-11-22 20:59 CET — research 166: the plan to enforce ownership v3

**What I did**

- Read-only planning lane for #2569 on `ownership-v2-design-review` (`27ef2d53e3`): research report
  166, the plan to make v3 the checker every build runs.
- Dumped and checked all 2 963 ownership roots under v3: 5 of 25 real apps refused (71 lines), core 1,
  `browser` 2 plus 5 Gpu limits, `browser-tea` 3, the in-scope platforms 0, 198 of 2 008 positive
  fixtures refused.
- Built a measurement-only compiler that accepts every refusal (not committed) and ran the refused
  fixtures in place: 26 of 142 print another output (they share for real), 113 the same.
- Ran the ledger (309 of 319) and timed whole-process `check`: v3 adds 34 ms to a one-module program
  and 193 ms to Conduit, mostly because it re-checks `core/` with no cache or pack (#2549).

**What I learned**

- v3 needs nearly all of v2's sources through `own2/Groups.zig`; retiring v2 needs a split first.
- The oracle's in-place leg copies the result back into the base, so #2569 is won only by rewriting
  `core/List`'s and `core/Dict.js`'s writers, not by enforcing.
- `{ defaults | … }` on a top-level record is refused in place, which hits `cloudflare`'s
  `Worker.Object.none` in 15 of its 21 programs.
