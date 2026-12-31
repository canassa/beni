## 2026-12-31 09:00 CET — a meeting keeps an arm of each local

**What I did.** Fixed #3443: an arms chain over three locals by turns was
refused, because an atom's two arm fields hold the arms of two locals, and a
meeting with an arm of a third dropped the arm that kept the atom apart from
a later write. Now the fact of a dropped arm (its context, local and
constructor) goes to a set beside the fields (`Atom.facts`), interned, one
fact for each context and local at most. `atomLive`, `pairLive` and a
meeting read the set as they read the fields. Kernel §6 rule 7 has a new
bullet, *A meeting keeps an arm of each local*. Fixtures
`run/ArmsOnThreeLocals` (accepted, in place; master refuses 7 of its 9
writes) and its live twin, which pins the 5 true refusals.

The first version kept the facts and nothing else, and a chain over five
locals at 120 lines held 423 274 atoms and passed the work budget. Each atom
was there in all 8 combinations of the two constructors of three locals:
the copies that the two arms of each line gave, which later lost their arm
to a fact. So `mergeFacts` makes such copies one atom without the fact,
where a run holds a copy for each constructor that the `case`s on the local
name. It runs at the end of `uniqueTail` and `uniqueThin`, so a segment's
replay merges as the walk did. Five locals at 120 lines now hold 74 000
atoms and count 11.9 million units.

**What I learned.** Where the merge runs matters more than how cheap it is.
At a join, or after a meeting, it found nothing or too little. The copies
meet in the runs that a call's answer expands to. At 240 lines over three or
more locals the chain still passes the budget (36.0 and 44.9 million units),
where master refuses 237 of its writes. Master's two-local chain already
counts 27.7 million units at 240 lines: the cost grows as the square of the
lines (#2963, #3298), and each local adds to it.

The adversarial review generated 5 700 programs and found no unsound
acceptance. It found 35 more that stopped a safe build at §8.1 rule D: a
kept test of a root or a closure counted more than twice the walk. Master
checks them cleanly. The cause was #3450's miscount of the kept list's
writes that are not indexed. The facts keep more atoms apart, so that
count's error showed in more programs. This branch now merges #3454's branch.
With that merge none of the 5 700 programs stops. `run/ArmsKeptRead` and
`ownership/ArmsKeptClosure` are two of them, and each stops a build of the
branch without the merge.

A rule D panic is not always a defect of the change that makes it show. Check
it against the fixes that are still in review before you look for a new
cause.

Then #3470 landed on master: a declaration's budget is now what it earns,
at most 2²⁷. After the merge of master, the 240-line chains over 3 and 5
locals are judged, and every write is accepted. They run in place under
`--sanitize-records` and print what the copying build prints. So the wall
that I had written down here is gone.
