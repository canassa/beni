## 2026-12-31 02:58 CET — an applied method is charged at each call

**What I did.** Closed #3438. A method whose definition is an applied value (a `where` clause, no
parameters, a function type, a body that is no `lambda`) runs its body at each call through a
method call, an operator, a derived `eq` or `compare`, or evidence, but the effect checker charged
that body only to a written read of the name. Now every wanted answered by such a value (an own
declaration of `at_read`, or an import that publishes `runs_at_read`) is noted as a read whose
ambient is the wanted's method type (`ThunkReads.answer`): the body's level and the methods it
calls join the class every call of the method calls. The existing seeding (`join`, `seedOwn`) does
the rest. Fixtures: `check/bad/AppliedMethodInPureCallback` (four sites inside `Ref.update`; master
accepts three and the ownership checker refuses the fourth), `run/AppliedMethodReleaseKept`
(master's release printed `0 0 0 0`, dev `1 2 3 4`).

**What I learned.** The join belongs on the method type, not on the code around the use: a method
call and an operator call that type where they are, a derived answer's argument already flows into
the derived method type (rule 7, and so into a derived row's bit), and evidence is called where the
callee calls its `where` method. One mechanism covers all four sites. The evidence case cannot be
a `run/` fixture yet, because the ownership checker refuses applied evidence (#3437). The
`impure_callback` text for an imported body says only "something it calls may be impure", as it
already does for a written read of an import.
