## 2026-12-09 19:50 CET — own3: the review of the kept read of the write loop

Worker `own3-speed`, issue #2850, step A: the adversarial review and what it changed.

**What I did**

- One reviewer, three passes. First pass: one confirmed fault and one confirmed difference, both in
  my bookkeeping for today's bound of held items, and two doubts. Second and third pass: on the
  fixed code.
- Fault: the write loop's copy holds its atoms and one entry of the memo. I gave the bound room for
  the atoms only. Where the result reads none of them, 1 200 entries made a judged program at the
  edge of the bound a limit. The reviewer's program is a test now.
- Difference: each copy of a kept read counted the result's read again for that bound. The base
  reads once in the result and copies after. Only the first copy stands for a read now, and a
  check that counts no work makes no first copy.
- Doubt about units: can a copy count more than the read that it stands for? I first capped the
  copy at the units of the write loop's read. The reviewer and the advisor said the same thing:
  that read is the one that pays the once-in-a-frame work, so the cap bounds nothing. The rule
  now is by the arithmetic of the read of a part: a kept copy counts at least 30 units less than
  a new read. A part with a location that its root's layout does not name gives each entry of
  the root for one unit an entry, so that read is not kept. Four corpus fixtures of polymorphic
  recursion reach that path.
- The safe check reads again and compares the count too.

**What I learned**

- A memo entry is an item. When a change keeps a list, count the entry that names it and the
  list.
- A bound for a copy must come from the read that the copy replaces (the second read), not from
  the read that made the copy (the first read pays the work that is done once).
- I ran the long evidence job three times, because I changed code after each review pass. The
  cheaper order: collect each finding and doubt of a pass, decide each of them, then run the
  evidence once.
- The first reviewer report had "doubts" at its end. Both doubts became code changes. Read the
  doubts with the same care as the findings.
