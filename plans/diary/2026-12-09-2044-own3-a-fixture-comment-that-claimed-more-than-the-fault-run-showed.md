## 2026-12-09 20:44 CET — own3: a fixture comment that claimed more than the fault run showed

Worker `own3-speed`, issue #2850, step A (PR #2853), after the third review pass.

**What I did**

- The write loop does not keep a read of a part with a location that its root's layout does not
  name. I had no fault run for that rule. I made a program for it: a record of 40 cells and a
  value of a type that is recursive at another type, with two such reads of 245 atoms and more
  for a root of 123 entries.
- I added the program as a test, with a comment that said: a copy of this read counts more than
  a new read, so the check of a safe build stops the compiler if the read is kept.
- Then I ran the fault (the read is kept), with the check on and off, on 20 programs that reach
  the path: 9 corpus roots, 4 fixtures of polymorphic recursion, 7 made-up programs. No dump
  changes, no check stops the compiler, and each walk counts fewer units with the fault (32 to
  884 less), never more. In my program each atom is an atom of a run, and a read counts each of
  them.
- I corrected the comment: the test is the fixture of the path on a wide root, not of a fault.
  The PR says that the rule holds by construction and that no program shows a difference.

**What I learned**

- I wrote the claim of a test before I ran the fault that the claim is about. The order is: run
  the fault, read the result, then write what the test shows.
- An estimate of units from the count of atoms is not enough: which atoms a read counts (the
  atoms of a run) decides it. The print of the units of each walk, with and without the fault,
  gave the answer in one minute.
- A rule that no program can show to be necessary is still a fair rule where it makes a claim
  hold by construction. The PR must then say exactly that, and not more.
