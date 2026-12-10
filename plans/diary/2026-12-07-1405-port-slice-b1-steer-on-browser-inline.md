## 2026-12-07 14:05 CET — port slice B1: Steer on browser-inline

**What I did.** `examples/steer/beni.json` now names `browser-inline`. Its page, the project
`browser/tea/PointerSteer` (it builds `examples/steer/src` through `_expected.sources`), moved with
`git mv` to `browser/inline/PointerSteer`, golden and steps unchanged. The comment in `Main.beni`
and `boundary.md` §9.8.20 point at the new path. The ledger line is `moved`. No `skills/beni/` or
site text named Steer's platform; `examples/build-pages.mjs` needed no change.

**What I learned.** The `tea/` page had to move and not be copied: it builds the example's
sources, and the example no longer builds on `browser-tea` with this change (plan §4, the 7
source-sharing pages).
