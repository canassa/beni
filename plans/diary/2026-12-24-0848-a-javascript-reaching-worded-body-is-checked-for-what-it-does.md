## 2026-12-24 08:48 CET — a JavaScript-reaching worded body is checked for what it does

**What I did**

- Built #3135, direction 1 as the manager decided it: the walk keeps the provenance of each fact
  (`Frame.own_track`). A fact that came through no call of a callee that JavaScript can run past
  its words is the body's own, and `Check.ownWord` compares that part (`Frame.ownContract`) with the
  words. A call of such a callee marks what it notes, answers and makes as JavaScript's; a call of
  a body of the module's own that reaches JavaScript echoes what its own part does with the
  arguments; `Js.pure`, `Js.suspending`, `Js.finally` and `Js.catchIf` echo their lambdas' own
  parts. Kernel §6 rule 10 and §7 have the amendment, written first.
- Fixtures: `run/WordedBodyJsAnswer` (cr63's pair, an `idHelper xs`, a helper that reaches
  JavaScript, a `Js.pure` lambda, a keep through `Ref.set`), `run/WordedBodyJsHands` (a callback's
  `cellupdate` and `once taken`), `run/WordedBodyJsHonest` (true words, accepted, written in place),
  `build/bad/WordedBodyJsAnswer`. Each refusal fixture builds and prints a wrong answer on the base
  binary.
- Opened #3147: a position that the words of such a body state is asserted, not judged, because
  `List.set` answers its list whole when the index is outside it.

**What I learned**

- The 20 core rows that refused when fix375 compared these bodies whole refused for two reasons,
  and both are the reading, not the rows: a value that goes through `Js.from` and `Js.to` passes a
  `Js.Value`, whose one location holds the list whole, and an echo read without its location put the
  list's elements at the result's storage. Echoes now keep the location of the answer and of the
  argument, and a whole value is read at the answer's location when it is of the answer's type.
- `Js.to sentinel` in `Task`'s parking lambdas answered a top-level value: an object of
  JavaScript's (`Js.Value`) holds no cell of beni's, so reading one is not the body's `outside`.
- `build.sh` piped zig into `grep`, so its exit code was grep's: a red gate showed `gates=0`. Read
  the log, or use `pipefail`.

**Later the same day: six adversarial review rounds**

- Each round, a fresh Opus reviewer with probes found holes that base has too. Every hole was in a
  case where the first build still took the body's own code as JavaScript's. The fixes:
  - A function the body reads back from a cell, a top-level value that computes a function from
    beni's lambdas or reads one out of a shared value, and a function a helper answered are unknown
    code of the body's own (`Frame.jsSite`, `topJsFn`, `Mod.topMadeByJs`). Only a top-level value
    whose body calls a row of `Js` that runs no lambda, or JavaScript with no words, is
    JavaScript's.
  - A `Js` runner handed a function that is no lambda is the body's own call, read by its words.
  - A top-level `Js.Value` made of a value outside every frame is outside.
  - A renewal of a capture follows the root it stands for. Every row of `Js` that runs a lambda
    echoes that lambda's own part. What a function the body handed a helper answers is followed
    through captures and function parameters (`fnAnswerEchoes`), and the pessimistic reading is
    each value the call has (`allEchoes`).
  - Provenance is kept only in worded declarations and in what they name (`Check.ownDecls`), and a
    walk of one arm keeps no own part.
- New fixtures: `run/WordedBodyJsLaunder` (nine rows) and `run/WordedBodyJsCaptures` (nine
  rows).
- Declined, with issues: the words of `Js` rows (#3149). Taking them as the body's own refuses
  nine rows of core, the fix375 wall. Also declined: another module's wordless JavaScript helper
  (#3150), `once` (#3151), a body with no parameter or whose walk gave up (#3152), a call of a
  `handsUnseen` row (#3153), and a renewal from a captured function's answer inside `Js.pure`
  (#3154).

**What I learned, later**

- "Taken as JavaScript's" has to be decided by what made the value, not by what its walk answers.
  `outside` alone is no evidence of JavaScript, since a shared `Maybe` of a lambda answers it too.
- `isPlain = Js.to (Js.get …)` is not a `jsCallee`, so the narrowest rule that keeps core checking
  looks at the call that makes the top-level value.
- The reviewer loop did not converge in six rounds. Each round found narrower shapes of the same
  gap: the body's own code reached through a path the provenance did not follow.

**Rounds 7 to 11**

- Round 7: a helper that reaches JavaScript runs a function of the body (a lambda, a local
  function, a partial application). That function's own part is now read as a call of it, over its
  captures and what the helper hands it (`Frame.echoFnArg`). A held function's answer is read on the
  pessimistic side.
- Round 8: that reading was exponential with nested captures (27.6 s against 0.16 s). Each function
  is now read once for each set of values it is handed (`echo_seen`). Where it cannot be read, it
  spills: a lost function, a too-deep reading, or a value the function is handed from no parameter.
- Round 9: a join of lambdas (an inline `if`) was not read at all. Each arm is now read. The spill
  of round 8 also refused true words, so a shared list is now handed as `outside`, and another
  function's answer makes only that answer escape.
- Round 10: that change dropped `own_outside`, and the join reading expanded DAGs on every path.
  Both are fixed. Joins are read once.
- Round 11: a reviewer scoped to the regressions of the last four commits only.
- Opened #3154 to #3158 for the base gaps that the rounds found and this PR does not close.

**What I learned, later**

- Each fix of a round opened a regression that the next round found: an exponential reading, a
  spill that refused true words, a dropped flag. A narrow reviewer for regressions only, after a
  fix, finds them faster than a full round.
- The family does not converge. Each new path by which the body's own code reaches a call of such
  a callee (a join, a stored function, a cell that a call renews, a lambda that JavaScript runs
  later) needs its own reading. The design that would close it is one reading of the whole body
  with JavaScript's facts subtracted, not echoes per path. That is a question for the owner.

**Rounds 12 to 15**

- Round 12: `Fn.supply` is per (parameter, entry), and `echoFnArg` read it per parameter. That
  was a bug of this PR, and a pair's second part was lost. Fixed, with `Fn.off`. A top-level value
  handed on through two helpers was lost too: `holdsOutside`.
- Round 13: the fix spilled any value of many entries, and `holdsOutside` took new lists for
  top-level ones. Both were precision regressions. Now a whole value is handed, and `holdsOutside`
  asks `ownValKeys`.
- Round 14: a pair of two parameters spilled, and `holdsOutside` scanned at every call site
  (2.6x). Now a join of the values is handed, and the answer is kept per value until a new echo
  comes.
- Round 15 found nothing.
