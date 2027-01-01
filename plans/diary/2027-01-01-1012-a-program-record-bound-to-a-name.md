## 2027-01-01 10:12 CET — A program record bound to a name

**What I did.** Lane recs473, #3211 and the last line of #870.
`prog = { init = init, update = update, view = view }` with
`main = Tea.sandbox prog`, and `main = Tea.sandbox (app ⊤)` with `app`
answering a record literal, were refused on `browser-inline`: each function
of the record met the default use where it went into the record, and one
that writes its parameter was refused. Now a non-`pub` declaration whose
body is a record literal, read once in the module, in a parameterless
initializer outside any lambda, as the one argument of an `entry` row's
call (the value, or the callee of the call that is the argument), is the
entry's record where it is made: its walk judges the literal with
`entryCall`, in its own frame (kernel §6 rule 13, amended).
`browser/inline/ProgramRecordNamed` runs in place under the sanitiser;
`writes/B3HelperRecord` loses its refusal pin; the live twin
`ProgramRecordNamedLive` (`init` answers a top-level list `view` reads) is
refused by the entry's rule at the record.

**What I learned.** The prepass already counts each declaration's `.top`
reads and names the one reader (`Prepass.read_count`, `reader`), so "only
the entry reads it" is a lookup, not a new pass. `browser-inline` cannot
build a page whose record a helper answers (its `view` is not compiled,
browser-inline.md §5 class 3), so the helper form is a checker acceptance
there, pinned by the write-set fixture, not a page. A record update of a
named record (`{ prog | view = view }`) is still read as before.
