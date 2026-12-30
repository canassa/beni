## 2026-12-29 07:55 CET — a field's held function is no reason to let a cell escape

**What I did.** Lane spec427, #3322 (part of #3316): the Ball machine's frame callback stores a new
world in `m.world` and then calls `m.send`, and the checker refused it. Reduced it to a page of 60
lines (`browser/inline/CellFrameSendHeld`) and found that the contract the issue asked for exists
already: since 2026-12-16 a summary has a `run k` moment for a function held in a parameter
location, and the caller plays it against what the cell holds there (kernel §13 item 11, (C) 4).
`s = m.send; s n` and `(m.send) n` were accepted on master. Two things in the walk stood in the way,
both of the form `r.f a`, a field called as a method:

1. The record `m` was an operand of the call's switch point, so the probe let what the body stored
   in `m.world` escape there (`Frame.methodCall`). Now, where the field's function is beni code or a
   function held below the frame's own parameter or capture, the operands are the function and the
   arguments (`fieldFn`), as at `(m.send) n`.
2. The holder that played the callback's runs read its capture `m` at the version those runs made,
   so `knownFns` found no function of the frame's own at `m.send`, and the receiver rule let all of
   `m` escape: `simulate` published the world's contents as escaped, and its caller refused the write
   (`record_still_used simulate`). `heldVal` now reads a version of a tracked parameter or capture as
   its root at a location that is no cell's contents.

And the receiver rule's escape (a function that can be a host's reads `this`) now comes before a
call's plays, at a call and where a holder plays a code's moments, so a host's function meets an
unfollowed handle at the call's own park. Kernel §6 rule 2, *A field called as a method*, and §13
item 12 amended; a new sweep generator, `held-field-calls.mjs` (1 296 programs).

**What I learned.** The issue read as a missing contract, and it was a missing reading: the method
form of a call put the record where the function should be. A precision gap that a rewrite of the
same expression (`(m.send) n`) does not have is a sign that one syntactic form takes another path
through the walk; comparing the two forms first saved a design round. On the Ball machine the fix
alone clears one pinned refusal (12 to 11, Machine 159); Machine 103 also needs #3321.
