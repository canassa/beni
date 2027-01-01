## 2027-01-01 13:54 CET — a cast function's whole answer escapes at its holder

**What I did.** Lane sound476 took #3547. First the question the brief put: is `storedL : stored a →
List b`, JavaScript `(a) => [[a]]`, a false word? No. The kernel says a row that casts "answers its
parameter at or below its answer, at a depth no word names" (§3.4, §6 rule 10), so `[[a]]` is true of
that row, and the checker had to cover it. The fault: `escapeHidden`, at the call of a holder handed a
casting function, read the holder's `answer1@0` as the call reads it, the part at the root entry only
(storedL's fresh outer list), and never reached `x0` one level down. It now asks every part of that
answer (`SrcState.whole`), as `allSrcs` already covers every cell of a parameter. Fixtures:
`run/CastStoredHolder` (accepted and trapping before, refused after) and `run/CastStoredHolderTwin`
(a row that does not cast, accepted and in place on both).

**What I learned.** `escapeHidden`'s parameter half and answer half disagreed: the parameter half was
already "every cell, whatever part a reading would take", the answer half still took the part. The
holder's answer entry is wide, so `answerOfCode`'s lost-answer rule for a cast function in a holder
did not apply either; the one place that sees both the cast and the caller's hidden part is the
call's escape.
