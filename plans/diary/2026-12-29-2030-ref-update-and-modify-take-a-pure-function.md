## 2026-12-29 20:30 CET — Ref.update and Ref.modify take a pure function

**What I did**

- Built R1 of the `Ref.with` change (#3338, part of #981). `pure` in front of a function type in a
  signature of core or a platform is a demand: the function may not suspend and may not be impure,
  except through calls into core `Debug`. A broken demand is `impure_callback`. The demand travels
  through a wrapper's parameter to its callers, as `sync` does.
- `core/Ref.beni` writes `pure` for `update` and `modify`.
- The checker carries the effect as one level with four points: `pure`, `debug`, `impure`,
  `suspends`. Every reader except a `pure` demand reads `debug` as `impure`.
- Two formats moved: the interface to 25 (class word bits 12 and 13) and the frontend artifact
  to 33 (the list of `pure` marks).
- Moved `RefUpdateImpure` to `check/bad/` with a wrapper case, and moved `RefReentrant` out of
  `tests/pending/`. Added `check/good/RefUpdateDebug`, `run/RefUpdateDebugOrder`,
  `check/bad/PureOutsidePlatform` and `check/bad/CellSinkReadsLive`.
- Edited 14 fixtures so the impure work happens outside the function. Where purity made a form
  impossible to write, I removed the form. Each live twin keeps its refusals; I compared them line
  by line.
- Opened #3346 and its PR #3347: `Log.logfmt` was classed impure only because its helpers call
  `Js`. I wrapped them in `Js.pure`.

**What I learned**

- Report 172 counted 5 accepted programs that R1 refuses. The checker found 8. A text scan of the
  lambda bodies does not see an impure call made through another function: `Log.info`, a
  `Physics.clock`, or `Log.logfmt`. The last one was a false alarm in core, not part of the cost.
- Effect classes that core gives to `Js` calls are the weak point of a purity demand. Any core
  function written over `Js` without `Js.pure` looks impure, and this rule is the first to make
  that visible to a user.
- A `.sanitize-lists-refuses` file is written by hand. When a form is removed, every later line
  number moves. A small script that prints a build's refusals in the file's format made each edit
  checkable.
