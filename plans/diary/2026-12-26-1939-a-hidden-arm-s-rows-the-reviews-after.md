## 2026-12-26 19:39 CET — a hidden arm's rows: the reviews after

**What I did.** Four fresh adversarial reviews of #3242 (#3235, #3236). This entry corrects the
one before it, which was written before the first review: its `rowsEager` list and its "four
pages" are out of date.

- **The first review found a fault.** A row's own `let` or statement still ran in a hidden arm.
  A value that reads it reads a local, and `valuePureTotal` proves a local without looking at
  its `let`. An unread `let` is evaluated too. The markup interface now has
  `cx.rowLetsPureTotal` (1.52, `boundary.md` §9.4.6), and `rowsEager` asks it.
- **The second review found a risk.** A guarded arm made its rows at their place, before the
  arm's later values. The console order then differed from the page's own rows and from the
  reference, and a later throw left the rows made. Now a context's rows are made at the end of
  its block. `HiddenArmRowsOrder` pins the order. Rows of one context still come before the
  values of a later context. The spec says so, and marks the #459 correction as amended.
- **The third and fourth reviews found no fault**, only wording, which is fixed.
- Pre-existing and left alone: page-level rows are made before a later value of the same pass
  throws (#3243).
- Five pages now: `HiddenArmRows`, `HiddenArmRowsPiece`, `HiddenArmRowsSpin`, `HiddenArmRowsTodo`
  and `HiddenArmRowsOrder`. `bench/size.mjs` output is byte-identical on base and head.

**What I learned.**

- A value-fuzz case for a page with a logging fallback meets the reference, which evaluates
  the fallback even when it is not shown. Use a list that is always empty (`List.take xs 0`).
- `tests/blackbox/reference_test.zig` fails on every new public name of the markup interface
  until it is placed in its allow or deny list.
- A `.beni-cache` left in a corpus directory by a hand-run build is taken for a fixture.
