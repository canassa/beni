## 2026-12-25 03:18 CET — a JS-reaching worded row may not keep a loan across a park

**What I did.** Lane fix385, #3174 (into `ownership-v2-design-review`, part of #2585). #3173 compared a
worded walk's marks and moments with its words only for a body that reaches no JavaScript; any
unrelated `foreign` call (`List.length l0 + 0 * peek ys`) sent the body to its own part, which kept
every mark and moment, and the comparison did not run: `4;1,2,3,9` where copying prints `3;1,2,3,9`.
The own part now keeps only the marks the body's own facts make (`Frame.own_marks`) and the moment
sources its own values hold (`Frame.ownMoments`), and `falseSwitch` runs on it. Fixtures
`run/WordedRowJsParksLoan` (fifteen rows), `build/bad/WordedRowJsParksLoan`, `run/WordedRowJsParksTrue`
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
- The `own == .no` exemption holds inside a fiber by the scheduler itself: `scheduled` stays set for the
  whole drain, so `Task.fromHost` there drains nothing. Outside every fiber, the probes that would
  drain inside a call were refused for other reasons (a writer handed to `fromHost` is lost; cells
  that live across turns are written in place by nothing).
- A `build/bad` golden is the build's stderr: `> _expected.diag` writes an empty file.
