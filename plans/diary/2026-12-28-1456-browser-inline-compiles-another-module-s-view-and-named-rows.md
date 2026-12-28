## 2026-12-28 14:56 CET — browser-inline compiles another module's view and named rows in held markup

**What I did.** Lane low413, #3289 and #2637, the two lowering limits the Ball machine's port
(#3290) hit. A program record whose `view` is another module's function (`view = View.view`) was
a class-1 refusal in `inline.zig`'s `program`; it is now `valueView`, the path
`view model = View.view model` already took: one value hole at the mount node whose value is the
call. A `For` in markup held as a value whose row function is a named function of the module was
planned in place by `namedRow` and then refused by `writeRows`, since a block's `s` enters
nothing in place; `RowBuild.plan` now makes it a value row, the path the lambda `λx → row x`
already took, and the refusal became an assert. Pages `browser/inline/ViewOtherModule`,
`DocumentViewOtherModule` and `BlockRowsNamedFunction` (moved from `build/bad/inline/`), and
`build/bad/prerender/ViewOtherModule` for the shape that stays refused.

**What I learned.** Both limits were one line each from a path that already existed: the other
module's `view` had a write-set root group all along (`Writes.valueTarget` resolves an
`ext_value`), and a value row in a block was already written by `blockRows`. The issue's own
workaround, `view model = View.view model`, does not build on master: the ownership checker
refuses it (#3282's false alarm), while `view = View.view` passes the checker, so the direct
reference is now the shape that builds. The Ball machine itself still stops at the checker's
refusals; built on a copying copy of `browser-inline` (a `tests/platforms/` directory, since
`copyingOracle` is refused anywhere else) it builds with both shapes as written and gives
`browser/tea/BallMachine`'s transcript but for empty comments and one joined SVG text node.
