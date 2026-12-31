## 2026-12-31 10:05 CET — an applied method of several answers is their join

**What I did.** Lane own462, #3458. A method whose body answers one of several functions
(`eq = if flag then λa b → … else λa b → …`) was unknown code at every call, so a write after a
call that only read its operands was refused. `Frame.declCode` now joins the answers' contracts
(`Contract.join`) when every answer is plain code of one owner with the same captures, arity,
schema kinds, and the same function parameters followed; anything else stays code with no
contract. Kernel §6 rule 11 has the third amendment. Fixtures: `run/AppliedMethodJoin`
(accepted, sanitised) and `run/AppliedMethodJoinLive` (refused). Sweep: 12 dead programs of
`applied-calls` REFUSED → SAME, oracle SAME; `evidence.mjs` and the corpus unchanged. The
reviewer found no unsound acceptance and one latent hazard, a join of a followed and a not
followed function parameter, which now makes no join.

**What I learned.** `Contract.join` was written for the rounds of a fixed point, where a null
entry is bottom. At a call a null function entry means "not followed", so a join there must
first check that both sides follow the same things.
