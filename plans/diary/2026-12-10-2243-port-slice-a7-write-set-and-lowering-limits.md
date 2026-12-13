## 2026-12-10 22:43 CET — port slice A7: write-set and lowering limits on browser-inline

**What I did.** Slice A7 of `plans/966-port.md` (#2792), with #2870 the owner added the same day.
Specified each change in `browser-inline.md` (§3, §7, §8.2, §8.3, §8.7, dated amendments) and built
it: a lifted piece now reaches the suspendable bodies its code takes (#2682, an internal error); a
fixed subscription set whose tagger wraps its value or adds constant fields, or that the pass
cannot read, is made where the page runs; a branch whose choice may have an effect is a region,
chosen once per message (#2681); effectful values are evaluated in source order across binding
functions (#2858); a literal handler goes through the dispatcher; a model of one value is read from
`view`'s annotation or `init`; an `update` with a pattern parameter rebuilds the message; markup
in the model is a value (#2870). Moved 11 pages, withdrew three `build/bad/inline` fixtures into
pages, opened #2883, #2884, #2886 for what stays (row A11).

**What I learned.** #2858's premise was backwards for its own page: `browser-inline` already drew
`EveryRenderNested`'s two values in source order, and `browser-tea` draws the helper first. A
`Debug.log` probe on both platforms settled it in two runs; the real defect was elsewhere (values of
one read-set group joined an earlier function). Lifting the effectful-choice refusal exposed a
second shape: an `if` of two single-element arms is written as two eager `when`s, each choosing
again, so a `Random` choice drew twice and showed both arms. Such a branch must be a region.
