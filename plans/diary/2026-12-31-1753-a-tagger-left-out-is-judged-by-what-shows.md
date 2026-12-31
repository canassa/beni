## 2026-12-31 17:53 CET — a tagger left out is judged by what leaving it out shows

**What I did.** #3468: `Writes.bodyTotal` proves that a lambda or local tagger may be left out by the
direct send (`browser-inline.md` §3). It read a record update as total, while `check/Totality.zig`
has not since #3460. My first fix made `bodyTotal` refuse the update too. That newly refused a
`Tea.application` whose tagger updates a record it made, so the coordinator sent it back: safe code
is never refused. Now both walks read one list, `Dispatch.writesInPlace` (outside core, a record
update and a list `++`), and give it opposite answers on purpose. Totality calls such a write not
total. `bodyTotal` takes it, because a write the checker accepts edits a value nothing else holds,
so leaving it out is not seen. Totality's answers do not change. A `++` in a tagger keeps the direct
send now; before, it was refused, class 4 in an application (`browser/inline/ApplicationTaggerRecordUpdate`).

**What I learned.** "Can leaving it out be seen" is not #3509's `mayHaveEffect`. That one takes a
value that may not end, which is right where the value is evaluated at least once, because the hang
comes where the program meets it. A tagger the direct send never calls is the zero-evaluation case,
the one #3509's review made `argsOnce` refuse again. So the direct send keeps "total" and adds only
the in-place writes. A tagger that logs or may throw is still called (`TaggerRecordUpdate`,
`emit/release/inline/SubscriptionTaggerTodo`).
