## 2026-12-26 21:20 CET — A helper's handler let, and rows after a throw

**What I did**

- #3238: a view helper's `let` that only its handler read was bound at the event, when `make`
  entered the call again. A `Debug.log` there logged nothing at a render and the old value at the
  click, and a `Debug.todo` never threw at the render. Now each such `let` that is not proven pure
  and total is kept in the event's binding with the call's arguments (`Event.kept`,
  `handlerLets`): the binding evaluates it once per call, and `make` reads it.
- #3243: decided for the reference. A `For`'s rows and a `Show`'s body are made after the values
  of their markup, as a call in markup is (`language.md` §6, amended). `rowsLast` moves a
  function that makes rows, or a `Show`'s region with its renewal entry, after the last later
  function that evaluates a value of that markup that is not proven pure and total.
- Pages for both, red before where the fuzzer saw a difference, and twins that were right.
- Opened #3244: a helper written in place still evaluates its own values before the `view`'s later
  values, which the language and the reference put after them.

**What I learned**

- `browser-reference` defers the call of a helper in a hole as well as rows and bodies, so "the
  reference's order" is wider than rows: the values of a helper's markup, too, come after the
  `view`'s. Rows inside a helper had to follow the scope out through the calls (`valuesScope`).
- Splitting the rows out of a function, so that the function's other values keep their place,
  was almost never reachable: rows share a function only with values of the same read sets,
  their statements' included. Where it was reachable (a helper's cohort) it was worse than
  moving the whole function, so the function moves whole.
- Moving a function moves all its values, and a `For`'s list, a `Show`'s `when` and a fallback
  are values the reference evaluates in place. The first gates run showed it: two pages whose
  `Show` fallback logs changed their log order. A function with such a value that is not proven
  pure and total now stays. Moved functions must also keep their document order: two `Show`s
  moved past one `For` had swapped.
- The review found that a moved body could pass rows that stay. Now none passes the place of the
  next one of its markup. The reviewer also said that the reference makes an arm's rows after
  the rows around the branch. A page showed the opposite: an arm's markup is a value of its
  branch, so the reference makes its rows with the branch, before every later value. So a
  `For` around the branch waits for the arm's rows (`armRows`).
- A second review found two more. A kept `let` that a binding function of its own also reads
  (a hole whose markup is computed) ran twice per render. I first refused that page. The fourth
  review showed that the refusal also hit a `Debug.todo` page that the base got right. So such a
  `let` is now simply not kept, as before (#3246 owes the `Debug.log` case). Only a `let` that
  may call `Debug` is kept now; a pure one runs at the event, where nobody can see when it runs.
  Rows also no longer move past another helper's call whose values may log or throw, nor past
  a hole whose markup a helper's call computes. The reference makes both where the tree holds
  them.
- A refusal is the wrong tool for a page the base got right, even when its twin is wrong.
- A fifth review found that a kept `let` reading a dropped one made the event's binding evaluate
  the dropped one again, so `letsOnce` now drops such lets as well, until no more change. A sixth
  review found no regression. It found two old divergences, #3247 and a helper call's arguments
  on #3244. The sweep at the last head moved 50 programs DIFF→SAME and none the other way.
