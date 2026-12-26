## 2026-12-09 08:59 CET — own3: one atom off the reverse, and the fix was gone

Worker `own3-speed`, issue #2711, the second change (the index of a write), after its
adversarial review.

**What I did**

- The reviewer compared the index byte by byte in a debugger, 12 603 calls of 297 programs,
  against a stable sort made in Python: no difference. It found the limit of my first form: a cell
  that starts as `Ref.make (if … then a else b)` gives writes one atom off the exact reverse, and
  the first form then sorted the whole list as before. Four of its ten variants of the push shape
  were not an exact reverse.
- Second form: turn each run in reverse, then sort only where the list is not in order. A run in
  reverse has no two atoms of one key, so the sort gives the same list after the turns. The near
  reverse gained 19 %. But a list that mixes a falling sequence with the atoms of a few keys (runs
  of two atoms) became 4.8 % slower: the turns only add work there.
- Printed the keys of each list of that program to see it, then chose the third form: turn only a
  run of 8 atoms or more. A shorter run is what the first step of the sort puts in order. The
  mixed list costs 0.6 % more instructions now (the pass), the near reverse gains 16 to 19 %, the
  exact reverse 28 % at 100 fibers.
- The timing scenario is a ratio against a control now (60 fibers that turn two lists: the same
  budget, no indexed write): 1.14 to 1.20 after, 1.53 to 1.61 before, bound 1.38. The reviewer
  measured my bound in ms at a load of 12 and of 28: the changed compiler was over it.
- A unit test of `orderByKey` against the stable sort, 20 lists. Six deliberate faults fail it
  with the check of a safe build removed.

**What I learned**

- A fix that matches one exact pattern is a fix for one program. Ask "what is one atom away from
  this input" before the review does.
- The second form was general and wrong in another way: it cost the lists that it could not help.
  Each form needs the measurement of the lists that it does not help, each time. Instructions
  showed the 4.8 % in one run; the print of the keys showed why in one look.
- A bound in ms that sits 15 % from both sides is a bound on the machine's load. Where a change
  takes a quarter of a time, bound it against a control that spends the same budget.
