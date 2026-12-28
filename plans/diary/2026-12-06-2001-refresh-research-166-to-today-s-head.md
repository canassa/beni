## 2026-12-06 20:01 CET — refresh research 166 to today's head

**What I did**

- Cherry-picked research report 166 (the plan to enforce ownership v3, written 2026-11-22 and
  never landed) onto `ownership-v2-design-review` at `f1ba099900`, and refreshed it in place.
  No section was renumbered; a dated note at the top says what changed.
- Re-measured on that head: 3 382 roots (2 963 before; the corpus grew). Real applications: 5 of
  25 refused, 50 lines (were 71). `core/` 1 line. In-scope platforms: `browser-base` now has
  `Http` 1082:23, because `Http` moved there from `browser`; no platform module is at the work
  limit (the `Gpu` modules moved too and walk within the budget). Positive fixtures: 151 of
  2 376 refused (were 198 of 2 008); `browser-inline` refuses 0 of its 459 pages. Ledger 310 of
  319 (was 309). Whole-process `check`, v1 against v3, cold and warm with the v3 cache: Conduit
  37 → 205 ms cold, 14 → 55 ms warm. Determinism of seven roots at `--jobs` 1, 2 and 8: same.
- A Sonnet agent re-checked every `file:line` and count in §1–§4 and §8; I applied its list.
- Recorded §7 item 1 as the owner's decision (#966 before E5) and re-planned E3 in §5.1: work on
  `browser-tea` and `dom` (Conduit's entry rule, `Tea.tableFoldl`, #2504) leaves E3, and the
  example pages are judged after their port to `browser-inline`.

**What I learned**

- Every example page is still on `browser-tea`, so after the decision E3's real targets today
  are only `bench/corpus`, `core/` and `browser-base`.
- `bench/ownership-v2-review.mjs`'s v1 and v2 timing columns no longer parse ("failed" for each
  root). Its v3 part and the ledger still work.
- `bench/ownership-v3-dumps.mjs` leaves out the ownership goldens with a refused line. Report
  166's counts need `allOwnership: true`.
