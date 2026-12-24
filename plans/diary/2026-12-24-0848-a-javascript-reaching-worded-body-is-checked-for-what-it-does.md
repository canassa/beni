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
