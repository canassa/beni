## 2026-12-31 18:11 CET — a view value with no effect may run in each binding that reads it

**What I did.** #3467: two safe shapes on `browser-inline` stopped at a lowering limit when their
value called a function that edits in place what it made. Both limits asked whether the value is
pure and total. Since #1028, a list writer is not total, and since #3460 a record update is not
total either. The two shapes are a `let` of `view` read by a `For` row (`Lower.effectfulViewLet`),
and a view helper's argument that `twiceOf` shows twice (`argsOnce`, §8.7's memo-node limit). Now
both also take a value with no effect (`mayHaveEffect`: no impure or suspending call, `Debug`
included, and no markup). For the platform, this is the new interface call
`Context.valueMayHaveEffect` (1.55). Pages `browser/inline/ViewLetRowWrites` and
`HelperArgumentWrites` cover the record and the list twins, and a helper that updates the record
its argument made. They step both buttons under the sanitiser.

**What I learned.** Such a value is the same however often it runs. Each binding function that
evaluates it makes its own record or list, and the emitted code shows this: every `Inline$entry`
calls `mkR` again before `bump`. The one way to share the written value is a memo node or a slot
kept from one entry to the next. The ownership checker reads those as kept, so it refuses the write
(`twiceOf (own r0)` with `r0` a `let` of `view`: `record_still_used`). Pure code throws
nothing, because `Js.throw` is `impure` and so is `Debug.todo`. So "no effect" is the property
these two limits need, not "total".

The review found one gap. A helper argument that no binding function enters is never evaluated.
Pure is not enough there: a deep recursion (a stack overflow) or a hang that `browser-tea` meets
would be dropped. So an argument that is not total still needs one entering function or more
(`build/bad/inline/HelperArgumentUnread`). A `let` of `view` is evaluated by every entry, so it has
no such case.
