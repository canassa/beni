## 2026-12-09 17:27 CET — own3: the result of a call copies what its write loop read

Worker `own3-speed`, issue #2850, step A (the owner: "A only, then decide C with A's numbers").

**What I did**

- Chose the smallest form with the advisor: of the tests of a call that read an operand, only two
  have one key. The write loop and the result both read the argument at an entry of its
  parameter, with no suffix and outside a judgement. The result has a kept read for one call
  already (`paired_memo`); the write loop's read goes into it.
- Read each writer of what a read of a part of a root uses (its value, the entries of its root,
  the atoms of an entry): each writes where it makes, never after. A closure's list of captures
  is written later (`eagerAfterItem`), so the kept read is for a part of a root only.
- Measured: the loop of 24 constructors of two lists is judged (1 659 334 units of 1 671 296; a
  limit before). 152 828 of the 2 584 245 walks of the roots count fewer units and none more.
- With today's bound of held items, one judged test program became a limit: the copy lowers
  units and keeps atoms that no unit counts. That is the case of #2847. The step keeps the count
  of that bound exact (`heldKept`) until the owner answers; the held part is the same number in
  each of 3 212 789 walks.
- One dump of the roots changed in one line: a module that is a limit on both sides names
  another later read. With every budget lifted the two dumps are byte-equal: the walk only gets
  further before its limit.
- Two deliberate faults. "The copy loses its last atom": the safe check stops the compiler, and
  with the check off 20 black-box tests fail. "The copy is kept for any value": the safe check
  stops the compiler on two corpus roots, and with the check off no dump of any root changes
  (the lists differ by a repeat or the order only).

**What I learned**

- My estimate in the question to the owner was for a form that I had not checked against the
  code: four tests, one read. The code said two tests. An estimate for the owner needs the keys
  of the reads, not only their count.
- A change that lowers units and holds new items shows at once why the bound of held items must
  not read the units: the first run of the tests failed on a program that an earlier review had
  made for that bound.
- A dump of a module at a limit is a partial result. When units move, compare such a module
  with the budgets lifted before the difference is read as a finding.
