## 2026-12-25 03:18 CET — a JS-reaching worded row may not keep a loan across a park

**What I did.** Lane fix385, #3174 (into `ownership-v2-design-review`, part of #2585). #3173 compared a
worded walk's marks and moments with its words only for a body that reaches no JavaScript; any
unrelated `foreign` call (`List.length l0 + 0 * peek ys`) sent the body to its own part, which kept
every mark and moment, and the comparison did not run: `4;1,2,3,9` where copying prints `3;1,2,3,9`.
The own part now keeps only the marks the body's own facts make (`Frame.own_marks`) and the moment
sources its own values hold (`Frame.ownMoments`), and `falseSwitch` runs on it. Fixtures
`run/WordedRowJsParksLoan` (twenty rows), `build/bad/WordedRowJsParksLoan`, `run/WordedRowJsParksTrue`
and `run/WordedRowFromHostNoDrain`; kernel §6 rule 10 and §13 item 11 amended.

**What I learned.**
- Dropping every mark made at a switch point that is a call of JavaScript, as #3174 first proposed, is
  too generous: a row that reads its cell and parks in `Task.callback` keeps its own value across a
  park of JavaScript, and no word of `Task.callback` states that. What is the callee's is what the
  call does with what it is handed, and the values it answered; a value of the body's own read after
  the park is the body's loan wherever the park is. So a probe's mark is judged by its cause.
- `Deferred.wait`'s park moment held `outside` that `Task.callback` left in the cell; filtered by the
  body's own sources it holds only the cell's own contents, which are no news.
- Injecting a call of JavaScript into a generated row needs a value that can see a cell of the
  contract: `injPeek [ 0 ]` on a fresh list is judged unable to (`js_seen`), so the body still reaches
  no JavaScript; a worded `borrowed a` foreign is seen code too.
- The `own == .no` exemption holds in a fiber of the program's scheduler by the scheduler itself:
  `scheduled` stays set for the whole drain, so `Task.fromHost` there drains nothing. In a fiber of a
  scheduler of the program's own (`drainS`) and outside every fiber it rests on `fromHost`'s unchecked
  contract; every probe that would drain a writer there was refused for another reason (#3175).
- A lambda handed to a worded callee is an operand of its switch point: read by its full contract, a
  call of JavaScript inside it on the cell's contents marked the handle. Read by its own part
  (`Mod.code_own`), as `judge` reads such a lambda, it does not.
- A call of a function of the body's own that kept an own part is a "call of such a callee" to the
  walk (`JsCall.own`), so its switch points were read as JavaScript's, and a list handed to a lambda
  that sleeps went unmarked. Such a site is the body's; the depth of each site is kept in a bit set.
- Joining the own parts of a code's several walks, as the contract is joined, looked safer and was not:
  an earlier walk often keeps none, and the join then lost the own reading and refused safe rows.
- A probe judged before the walk reached its first call of JavaScript took every cause as the body's,
  because `js_hits` was still 0; the own reading must not depend on where in the walk it is made.
- At a call of JavaScript, what the call is handed is the callee's, but a lambda of the body that it
  runs is not: what the lambda captured of the body's own values is the body's loan (`Task.scope`,
  `Js.finally`).
- Every impure call is a switch point, so a probe ran inside each call of `Js.finally`, and the version
  it made of the cell's handle was a root "the call made": JavaScript's. Every read of the cell after
  such a call then came through JavaScript, and a later loan of it went unseen. A probe's rename is
  the body's root under a new name.
- A loan routed through a JavaScript answer (`ident l0`, `Js.read (Js.ref l0)`) is not seen: the own
  part reads such an answer as a new value of no cell (#3149). The words of such a body are trusted
  for what its JavaScript does; the sanitised build traps on it.
- A `build/bad` golden is the build's stderr: `> _expected.diag` writes an empty file.
- Six adversarial reviews in a row each found a deeper form of the same question: which of the
  facts inside a call of JavaScript are the body's. Two were mine (a probe judged before the first
  call of JavaScript; a sync exemption that a wordless foreign could defeat). One was older and
  general: a probe's rename inside such a call made the cell JavaScript's for the rest of the walk.
  The sixth, a lambda nested in a sync `Js` row that hands a closure to a wordless foreign, needs the
  own part of a lambda to keep what its closures hand JavaScript, which is #3149's reading to change
  (#3178).
