## 2027-01-01 09:46 CET — A Log scope runs its work once

**What I did.** Lane recs473, #996. A record update written inside the
lambda of `Log.annotate`, `span`, `minimum` or `withSink` was refused on
`browser-inline`: "a function that writes a field of a record it captured
can run more than once within the call". The closure is judged where it
runs only when the holder's `Fn.once` or `Fn.single` holds, and a walked
body was `single` only when it called the function itself and handed it to
no one. Each scope hands `work` to `within`, which hands it to
`Task.withLogContext`, which calls it once, so none of them was `single`.
Now a body that never calls the function, loses it nowhere and hands it to
exactly one call whose callee is `single` for it, and keeps it nowhere, is
`single` too (kernel §11 item 11, amended). `browser/inline/LogScopeRecordUpdate`
runs the four scopes' updates in place under the sanitiser; its live twin
`LogScopeRecordUpdateLive` (a hand-on to a runner that runs twice, and a
body that runs `work` and also hands it on) stays refused.

**What I learned.** `Fn.runs_once` already composed through a hand-on, but
no caller reads it; the judgment of a captured record's write reads
`single`, which also says where the run's answer is. The two counters that
compose it fit in the draft's padding as `u8`s: the size table of what a
walk holds (`held_sizes`) is a test, and a `u32` pair broke it.
