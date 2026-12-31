## 2026-12-31 01:35 CET — Js.ref is impure, so a cell has one type

**What I did**
- Reproduced #2520 on master f87807cd3b: `cell = Js.ref []` checks, is written as text and read as numbers, and the program prints `text01`.
- Made `Js.ref` `foreign impure`. The value restriction of `checker-v2.md` §8.4 then refuses the cell, and also one that a helper makes, one that closures capture and one under an opaque type (`check/bad/core/TopLevelJsRefNotGeneral`).
- Put the memo cell of `Schema.compiled` under `Js.pure`, as `Schema.composed` has it. It was the only value of core and the platforms that the change refused.
- Added a cell made under `Js.pure` to `run/core/TopLevelJsRefSuspendingCallback`. With `Js.ref` impure, the other lines no longer test the rule of #1788. With that rule switched off, only the new line fails.
- The first gates run found that a prerendered program was refused when it may read a platform's `seed = Js.ref Nothing` (`browser/prerender/BaseRandom` and two more). The prerender walk (`prerender.md` §3.1) now treats a new cell as an allowed effect. `build/bad/PrerenderCellHoldsClock` keeps a cell that holds the clock refused.

**What I learned**
- The rung answers two questions. For the value restriction, two calls make two cells, so `Js.ref` is not pure. For a prerendered page, a new cell reads nothing outside the program, so it is harmless.
- My comparison took only the fixtures of one file. The prerender fixtures are projects, so it missed them, and the gates did not.
- The wall that #1788 met (`Schema.derivedInt32` is refused) was one missing `Js.pure`, not a design wall. The cell in it has one type.
- Of the `foreign pure` declarations, only `Js.ref` made a cell whose type has a variable. `Js.object`, `Js.method` and `Js.regExp` make a mutable object of type `Value`.
- No program's JavaScript moved. In the gates, 2 of 9 450 program runs had new bytes, and both are the fixture that I changed. The source map of `Schema` and the core fingerprint in the worker goldens moved.
- `Js.pure λ⊤ → Js.ref []` still checks. `Js.pure` is an unchecked promise, and `boundary.md` §4.2 now says that the promise covers such a cell.
