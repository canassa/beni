## 2026-12-08 12:35 CET — own3: what a cheaper pair must still count (#2534, after its review)

**What I did**

- The adversarial review of PR #2754 found no verdict difference in about 21 800 programs, and two
  defects of time in the prices of the PR.
- A settled pair that reaches a cell of the write cost 12 units. The read is then read first, and
  nothing but the steps of the pair counted that work, which was square in the rows. 100 record
  updates and 1 000 reads through 6 fields went from a limit in 0.2 s to judged in 3.4 s. Such a
  pair now counts exactly what its walk counted. The square work was a defect of the base; it is
  fixed in its own PR (#2768, issue #2762), by the owner's decision, and this branch is on it.
- An entry of a masked read cost 3 units where the walk counted 35. It counts 8 units more now,
  from a measure at the module's cap (1.3 s on the gates' compiler; 1.8 s with 4 units, 1.6 s
  with 6).
- A safe build now holds, for each settled pair that it walks again, that the pair counted no more
  than a step and its walk, and the same where it reaches.
- On the merged branch the two programs of the review are judged in 0.14 s and 0.16 s.

**What I learned**

- **A price is the only bound of the work that follows it.** I made the pair cheaper and checked
  the work of the pair. The pair that reaches starts other work (a row for the lowering), and its
  two steps were the only thing that bounded that work. Before a price goes down, list what runs
  after the priced step and is counted by nothing else.
- **"No pair costs more than it did" needs a check, not a sentence.** My first fix of the reaching
  pair added 4 units to a masked pair that reaches. A program that the base judges became a limit;
  I saw it only because I measured that program by chance. The safe build now compares the units of
  each sampled pair with the units of its walk, and that check would have stopped both of my errors
  in the first test run.
- **Measure a price where the budget ends.** The price of an entry looked right at one
  declaration's cap. At the module's cap it gave 1.8 s where the cap is sized for 1.6 s. A
  measurement needs a program in which each declaration stays under its own cap, or the walk stops
  at the first declaration and the module's cap is never reached; three of my programs did not.
- **A change that only moves limits can still move a defect.** The pairs that do not reach got
  cheaper, which is the purpose. More rows then fitted a budget, and work that was square in the
  rows grew with them. The fix belonged to the base, and the owner chose to do it first.
