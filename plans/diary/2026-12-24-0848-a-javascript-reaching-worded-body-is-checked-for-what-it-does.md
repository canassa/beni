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
