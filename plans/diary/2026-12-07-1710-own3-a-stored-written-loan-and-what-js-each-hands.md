## 2026-12-07 17:10 CET — own3: a stored written loan, and what Js.each hands (#2569, stopped)

**What I did**

- Took the E3 row `browser-base` `Http` 1082:23 (research 166 §5.1): `headersFrom` builds a
  `Dict` with one `Dict.update` per response header through a `Js.Ref`, inside `Js.each`.
- Found three causes, one under the other. (1) `Js.read` answers `unknown`: v3 does not follow a
  `Js.Ref`'s contents, the refused line. (2) With the contents followed (a prototype with
  `Ref`'s cell words on `Js.ref`/`read`/`write`), the closure stored back the list it wrote,
  `Js.write all (Dict.update (Js.read all) …)`, and the new name escaped at the store: core `Ref`
  had the same hole (`Ref.set r (List.push (Ref.get r) x)` in a closure was refused wherever it
  ran; `Ref.update` was accepted). (3) `Js.each`'s callback was handed every cell of every
  argument, itself included, so a callback that read its argument with `Js.to` shared every cell
  it captured.
- Fixed (2) and (3), commit `0a56f726df` on a local branch: `Frame.storeNamed` (kernel §13
  item 11, *A store of a new name*) and the v3-only word `iterates` on `Js.each` (kernel §6 rule
  10, *What a function is handed*). Fixtures: `run/CellStoreWritten` + `Live`,
  `run/EachHandsElements` + `Live` (a test platform's `forEach`), and
  `check/bad/core/MisplacedIteratesWord`.
- Stopped on (1). `Ref`'s cell words are v2-column words: put on `Js.ref`/`read`/`write`, they
  empty v1's column, and the gates failed 71 ways (v1 page builds, v2 parity, the trusted
  surface; v2's core pack also leaked on `cellnew` beside a `cell foreign type`). A v3-only
  declaration (prototyped by name, never committed) wins the row but moves 12 fixture lines
  from accepted to refused and adds a refusal at `platforms/browser` `Browser` 270:13. That is a
  slice of its own and a declaration question for the owner (#969).

**Evidence**

- `zig build gates`: exit 0 on `0a56f726df`.
- v3 dumps of 3008 roots before/after `0a56f726df`: no verdict changed (summaries only: `Js.each`'s
  row, and fewer escape flags in two core rows); the row stays refused.
- Ledger (`--checkers=v1,v3 --roots=real`): unchanged, 310 of v1's 319 list writes accepted.
- `run.mjs --mode=both` on `cells.mjs`'s `getSet` programs: 1520, 50 SAME, 1470 REFUSED, 0 faults.
- One adversarial Opus reviewer, about 60 programs through the plain, in-place and sanitised
  builds: no hole. Newly accepted and the same in every build: tuple and record cells stored
  back after a write, `List.pop` stored back, a `Dict` built through a platform `forEach`. Refused,
  as they should be: loans kept across runs, the written list kept elsewhere, one value at two
  places of the cell, mixed sources, iterating the contents while storing back, nested cells,
  fibers, and every `Js.each` shape that iterates the contents or hands a written element.
- Not done, because the row stopped: the `folds-callbacks`, `handed-back`, `dicts` and page sweeps
  (no root verdict moved, so they would judge what they judged before) and a fair timing.

**What I learned**

- A word in v2's column takes the whole signature from v1. A v3 fact about a row that v1 also
  reads must be in v3's column (`position`, `shallow`, `hollow`, `iterates`).
- A row with no words for its callback's supply hands the callback itself: one `Js.to` of the
  argument then shares every capture. Worth checking every `foreign` with a function parameter.
- I deleted two of my own scratch output directories with `rm -rf` by mistake; the rule is
  clean.sh only.
