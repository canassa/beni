## 2026-12-10 22:22 CET — units of several nodes on browser-inline

**What I did.** Slice A5 of `plans/966-port.md` (#2790). Markup of several top-level nodes, a
fragment, now compiles on `browser-inline` wherever one element did: a `For` row, an arm of a
branch region (a hole's branch, a row whose top is a branch, a `Show`'s body, a fallback), a
markup value, a component's children, and the `view` itself. Such a unit is a range of sibling
nodes from its first top-level node `n` to its last `l`; a comment stands at an end that would
otherwise be a `For`, a region or a value. The runtime moves, removes and replaces a unit with
`nodesPut`, `nodesDrop` and `nodesSwap`, which read `l` and keep the one-node path as it was.
What stands at a unit's top level is made with no parent and reads it from the node it stands
before. A `view` of several top-level nodes is parsed into a fragment and put at the mount node
by `mountAll`, which removes the whole range at `stop`. A hole of markup computed at run time in
a row is a value of the row (it was read as a branch and refused). Spec: `browser-inline.md`
§8.2, *A unit of several nodes*, and §9, *A row of several nodes*.

**What I learned.**
- Three pages the ledger held as G5 already built before this slice (`ControlledUnseen`,
  `LiveRowsOnce`, `TemplateRows`); their transcripts differ from `browser-tea`'s only by decided
  rules (every row's `set` runs; `prop` compares with the live value).
- A quick oracle for a new page: build the same source for `browser-tea` and drive it with
  `tests/browser/driver.mjs` under happy-dom, then diff with the comment lines dropped. Every new
  page matched `browser-tea` that way.
- Measured on `bench/ui`'s table (one-element rows): the slice is within the noise of master on
  create, swap, remove and clear; the stored `x` keeps `nodesRange` out of pages that have no
  fragment, but the four small helpers still cost 29 to 125 bytes of brotli there.
- The adversarial review found three shapes still refused (a bare `For` `view`, a bare `For` arm,
  a helper fragment with a `For` or a text hole): wherever `unitTop` was not the entry, the old
  refusal stayed. Fixed, with pages.
- `EveryRenderNested` (dom) and `SubscriptionTapAppend` now stop at A7's `let` limits, not at a
  `For` shape. Bike Wars still stops at `translucentRect` (a markup `let` that code reads, a
  `Lower.zig` name-for-a-root limit) and at its `update` of another module (class 4): B5's.
