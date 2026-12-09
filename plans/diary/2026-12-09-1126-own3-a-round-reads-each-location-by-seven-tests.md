## 2026-12-09 11:26 CET — own3: a round reads each location by seven tests

Worker `own3-speed`, issue #2850 (the owner's answer to own3-speed-q9: first the part of a round
of a recursive group that is the same in each round). Measurement only; no code of the change yet.

**What I did**

- Put a print in `leaves` and `leavesOwn` (call site, value, entries, the atoms and their hash,
  the units) and ran the loop of #2567 with 24 constructors. One round makes 720 reads of
  locations of 4 values. No one reads a location 17 times: seven tests each read all 48
  locations of a value by themselves (four at a call, each use at the end of the walk, the
  publication). 528 of the 720 repeat an earlier read with the same atoms.
- First count on #2845 alone. The advisor saw that #2848 (a read through `leaves` counts one
  call) is not in that base. On #2845 merged with #2848 the part that is the same is 33 744
  units (46 032 before), and a kept read that counts a call unit and its atoms gains nothing.
- A profile and a timing: the walk costs 7 ns a unit (a unit is sized for 12 ns), and the reads
  are 30 % of the instructions and 33 to 45 % of the units. So no special over-count of reads.
- A survey over all 3 046 roots: a build that compares each repeated read with the first, inside
  one call and after a walk is over. Inside a call: 28.7 million the same, 1 025 other (all for
  a closure's captures). After the walk: 220 346 other. I had written on the issue that those
  reads can be kept by the reason of `whole_at`; I withdrew it.
- Found the cause in the code: a read of a join depends on the context of the write in
  judgement (`armLive`), and the end of a walk judges each write in its own context.
- Asked the owner (own3-speed-q12) whether a repeated read may count less than a call unit
  everywhere; I do not build that.

**What I learned**

- Count on the base that has each of my READY PRs. One of them changed just the cost that I
  measured, and the gain of one option went from 17 % to 0.
- "Each repeat gave the same atoms" in one program is one program. The survey over all roots
  cost 20 minutes and refuted a step that I had announced.
- An invariant in a comment has a scope. "A value never changes once it is made" is true of the
  value; a read of it also depends on the judgement that it runs in.
- The code already has three kept reads, each for one phase of a call and each with its reason.
  The next step extends one of them; it does not need a new kind of thing.
