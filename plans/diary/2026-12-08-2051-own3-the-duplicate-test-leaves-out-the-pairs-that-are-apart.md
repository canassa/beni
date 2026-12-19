## 2026-12-08 20:51 CET — own3: the duplicate test leaves out the pairs that are apart

Worker `own3-speed`, issue #2567, part B (the owner's answer of 2026-12-08: "B, then the text of C").

**What I did**

- Measured the duplicate test (`runsShare`) in the loop over a chain of states, round by round, with
  a print of each atom. Each round tests the answer two times. In round `r` each group of one root
  and entry has `r` atoms, and each test compared every pair of a group.
- Found that no pair of the two tests could be one cell, for two reasons that need no comparison. The
  test of the recursive call's result has a selection in which no run is selected. In the test of
  the round's answer, each run is an entry of the call's result, which holds each cell once, and each
  atom was read last through its run's entry (`via2Apart`).
- Wrote the kernel text first (§8, §9), then the code: `shareWith` answers no at once for a selection
  with no selected run; a group keeps its part atoms apart from its other atoms, with a set of 256
  bits of their entries, and `shareEach` compares an atom of the part root at a new entry with the
  other atoms only. `checkShareCuts` runs the old walk again in a safe build for the first 16 large
  sets of a module and each 16th after them.
- Evidence on the review head `9ed82c790e`: the walks of the loop need 20.6 % fewer units at 24
  constructors and 32.4 % fewer at 40. A chain of 26 states of one list each goes from a limit to
  judged, and is the new test. Over the 3 046 ownership roots, 35 declarations need fewer units and
  none needs more; every dump is byte-equal, and the base with every budget lifted agrees.

**What I learned**

- My first notes on this change were wrong. I counted the pairs of a group that had the same `via`
  and entry and concluded that their paths were not comparable. The print of the atoms showed that
  every atom was at path 0, and that the selection decided one test and `via2` the other. Print the
  atoms before a design is made from counts.
- A cut in a counted loop must keep three things, or a program that was judged can become a limit:
  a price that is at most the old price for each atom, the old order of the comparisons that stay
  (a comparison can count a climb, and the test stops at the first pair that is one cell), and the
  old size at which a group changes to tables.
- A fixture at the edge of a budget needs room on the side that the gate holds. The loop with two
  lists is judged at 22 constructors with 1 % of its budget left; with one list at 26 it has 16 %
  left. A print of each declaration's units and budget (a temporary patch of `endDecl`) finds such
  a size in minutes, and the same print gives the units of each declaration of all roots.
- The change helps little outside this shape: 35 of 2.58 million walks of declarations in the
  corpus. The rounds of the loop are the cost that stays: each round reads the 48 locations of the
  type many times, with any draft, and that part is 45 000 of the 50 000 to 118 000 units of a round.
