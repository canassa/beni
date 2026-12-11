## 2026-12-09 08:08 CET — own3: a fault that no verdict test can see

Worker `own3-speed`, issue #2711, the second change (the index of a write), before its PR.

**What I did**

- Put four deliberate faults in the new order test of `indexWrite`: do not turn a reversed
  list, do not sort a list in no order, swap the two answers, and take a list with equal keys
  as a reversed one.
- With the check of a safe build on, each of the first three panics on a corpus root
  (`CellOneCellTwoPlacesLive`, `BallMachine`, the wide record fixtures).
- With that check removed, the first fault changed no dump of 11 programs, and all 1 211
  black-box tests passed. The reason: each list in the exact reverse that I found has one root.
  The index finds a group by a hash lookup and a root by a binary search, and with one root both
  answer the same for a list in any order.
- So no program that I have can show that fault as a verdict. I moved the ordering into one
  function, `orderByKey`, and wrote a unit test that compares it with the stable sort on eleven
  small lists. With the check removed, each of the four faults fails that test.

**What I learned**

- A fault that the check of a safe build sees can be invisible to every verdict test. Run the
  fault with the check off before the PR, as the notes of #2845 say; here it showed that the
  corpus proves nothing about the turned list.
- Where a change is a pure function over a list, the direct test is a unit test against the
  thing it replaces. The black-box tests stay the proof that nothing else moved.
- A helper that a test calls needs its edge cases: `keyOrder` of an empty list made
  `ws.len - 1` wrap. No caller passes one (a write is indexed above 32 atoms), and the test
  made me write the guard.
