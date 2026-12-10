## 2026-12-07 10:41 CET — the plan for the port to browser-inline

**What I did.** Wrote `plans/966-port.md`, the plan for #966, and a dated pointer in
`direct-rewrite.md` §9. Measured before planning: built every example with its platform changed to
`browser-inline` (default checker, v2 and v3), and ran all 369 `browser/tea/` and `browser/dom/`
pages through the corpus walker as `browser/inline/` pages, under a prefix, with their own steps
and goldens (`Browser.program` rewritten to `Tea.sandbox` in the `dom` copies). Also re-based the
WebGPU test platform on `browser-inline` and ran its 135 pages. Opened one issue per slice,
#2780–#2809.

**What I learned.**
- Steer, the chat page and the todo page build on `browser-inline` today, and their pages pass.
  Sternhalma needs a hole of a list of markup; Bike Wars needs run-time markup values and SVG.
- Conduit is refused only by the ownership checker on `browser-inline` (v1: 6 record lines; v3:
  4 entry lists). Under v2 the lowering refuses 14 markup values. v1 is frozen and E5 comes after
  #966, so who judges Conduit and Ball Machine is a decision (Q1).
- 147 pages pass unchanged and 46 more differ only in form (markers, joined text nodes,
  attribute order). 42 differ for real, mostly in a defect's teardown and its log lines. 106 are
  refused; run-time markup values are a third of them.
- A same-named page under `browser/inline/` is no proof of coverage: 150 of 206 same-named
  pairs have different sources. Hence the ledger slice (C0) before any move.
- The WebGPU pages fail on `browser-inline` for reasons of their own: an internal error when a
  platform helper builds the program (108 pages), and in-place writes of top-level `Gpu.Types`
  records (19).
- `playground/src` is refused on `browser-inline` (real sharing in `Syntax.beni`) and builds on
  `browser-base`, which is all it needs.
