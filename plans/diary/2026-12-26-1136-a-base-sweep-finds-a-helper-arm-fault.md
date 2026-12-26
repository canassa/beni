## 2026-12-26 11:36 CET — a base sweep finds a helper-arm fault

**What I did.** I ran #3217's sweep (15 597 generated programs) a second time on the base
and compared the two runs, program by program. The head has no CRASH where the base had
262, and the oracle has no SAME → DIFF. But 24 programs went from SAME to PLAINFAIL. 10 of
them were an INTERNAL ERROR, and a ReleaseFast beni wrote them as a page that throws
`ReferenceError`. The explicit `_ =` form of the same program does this on the base too
(#3224). An arm that calls a same-module helper with statements entered the helper's root in
place. It ran none of the statements and named a `let` that one of them keeps unbound. A hole
already calls such a helper as a value (`callee.statements → valueCall`), and now
`Lower.armWhat` makes the arm a value too. The other 14 are #3219's class-1 refusal, and 8 of
those ran correctly on the base. A fifth review found that a `Show` over such an arm is now
refused, because a `Show` body has no value form (#3225, accepted as debt).

**What I learned.** A sweep's verdicts alone do not show a regression: `PLAINFAIL` covers
both a clean refusal and an INTERNAL ERROR, and SAME on the base does not mean the base
was right. Only the base run, joined per program with the oracle, told the 10 crashes apart
from the 14 refusals, and the 8 correct programs from the 6 wrong ones. I also tried making
statements by component, so that the `let`s joined by reads become statements together or not
at all. That fixed none of the 24 and broke three correct probes, so I dropped it: the refusals
came from `movedLets` keeping an unread impure `let` in place, as a `_ =` is.
