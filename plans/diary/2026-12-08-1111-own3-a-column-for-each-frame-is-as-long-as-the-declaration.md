## 2026-12-08 11:11 CET — own3: a column for each frame is as long as the declaration (#2762, after its review)

**What I did**

- The adversarial review of PR #2768 found no difference of a dump, a refusal text, an output tree
  or a run output in about 5 000 programs. It found a cost: my column of operand places was as long
  as the module's instructions, and each frame that asks for the parents made one. In a made-up
  module of a million instructions with 1 500 small declarations, the gates' compiler took 7.4 s
  where the base took 3.7 s.
- The fix: the column is as long as the declaration's own instructions (`d.inst_start` to
  `d.inst_end`). An instruction outside them has no entry, and `runsBefore` scans the operands
  for it as the base did. The reviewer's cases are at the base's numbers again.
- The review branch moved by 61 commits in the days of a pause. I merged its newest head into the
  PR branch (no conflict) and ran the whole evidence again on it: the dumps of 3 028 roots are
  byte-equal, and the tests are red with the fix taken out and green with it.
- Follow-up issue #2769 has what the base still does: its own column of parents is as long as the
  module for each frame, and a captured field path that is read first is not linear.

**What I learned**

- **I named the rule for one column and broke it for the other.** The first version sized the bit
  set of the rows' reads by the span of the reads, because a column of the module for each
  declaration is square in the module. In the same commit the column of places was as long as the
  module, because the column beside it (`parents`) already was. An old cost in the code is not a
  licence to add one more of it.
- **A reviewer with other programs than mine finds another class of cost.** My programs had one
  large declaration. The cost shows with many small declarations in a large module, and with no
  row at all, because three other questions ask for the same columns.
- **A timeout in the gates needs a count before a name.** Two gates runs failed on tests with a
  10 s compiler guard while the machine's load average was 60 to 70. The instructions of base and
  head on the programs of those tests are equal, so I ran the gates again at a low load, and they
  are green. Without the count, "it was the load" is a guess.
- **A fallback that no test reaches must be the old code and nothing else.** The scan for an
  instruction outside the declaration is the base's scan, moved into a function. A panic put there
  passes the whole black-box suite, so the PR says that no test reaches it.
