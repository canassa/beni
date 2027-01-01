## 2027-01-01 12:40 CET — A record alias's constructor is the entry's record

**What I did.** Lane recs475, the rest of issue #3211. #3540 made a program record bound to a
name, or built by a helper's literal body, the entry's record. A record that a record alias's
constructor builds (`Tea.sandbox (App init update view)`, `prog = App init update view`) was still
no record the entry knew. Now `Check.Mod.entryFields` reads such a call as the literal that it
stands for, so the alias's `k`-th field is the `k`-th argument. `entryCall` and `entryRecordOf`
read it as they read a literal (kernel §6 rule 13, amended 2027-01-01). New fixtures:
`writes/ProgramRecordAliasCtor`, `ProgramRecordAliasCtorArg` and the live twin
`ProgramRecordAliasCtorLive`. They are in `writes/` because browser-inline's lowering does not
compile a view it cannot trace.

**What I learned.** The record update `{ prog | view = view }` is a different problem. Its fields
are walked in two frames: the base's fields in `prog`'s frame and the new ones at the call. The
entry rows judge the functions of one record together, for example "no other function keeps the
model". To judge the record in two halves would need a new design, so it is left as it is. The
forms "read twice" and "a helper whose body is no literal" are also left as they are.
