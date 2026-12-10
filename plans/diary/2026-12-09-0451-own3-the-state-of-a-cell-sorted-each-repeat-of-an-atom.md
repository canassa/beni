## 2026-12-09 04:51 CET — own3: the state of a cell sorted each repeat of an atom

Worker `own3-speed`, issue #2711 (the writer fixed point is about four times slower than before
#2701).

**What I did**

- Made the programs of the issue from its text (the files are on another machine): N fibers that
  each `Ref.update r λ( a, b ) → ( b, List.push a i )`, and N fibers that each push onto one list
  of a cell.
- Measured on the review head: 60 fibers of the first shape spend the whole budget of their
  function (33.5 million units) and are a limit, in 1.2 s on ReleaseFast and 7.3 s on the gates'
  compiler. That is 18 times the time that a unit is sized for.
- Took a callgrind profile of 20 fibers: 74 % of the instructions are the sort in `cellAtoms`,
  the state of a cell between two runs of its writers. A print of its sizes: 4 600 atoms sorted
  in one call, 75 of them different.
- Took the repeats out before the sort, with the hash set that `uniqueTail` has. The list is the
  same and no unit moves. 60 fibers: 1 206 ms to 458 ms; the timing scenario is 467 ms on the
  base's code and 192 ms with the change.
- Built the head before the fixed point (`2d2691dec9`) and timed the same programs: the large
  ones are at or below the old time now (60 fibers: 647 ms old, 425 ms now). The small judged
  ones stay 1.4 to 2.2 times slower, and the push shape gains only 15 to 20 %.

**What I learned**

- A limit that takes long is a count that does not see the work. Divide the time of a walk that
  spends its whole budget by the budget: 18 times the calibrated time of a unit meant one
  uncounted loop, and a profile named it in one run.
- "Sorted and once each" has two orders of work. Sort first and the cost is that of all the
  atoms; drop the repeats first and it is that of the different ones. Print both numbers before a
  choice: here they differ by 60 times.
- A timing scenario needs a run that exits 0. A program that is refused or a limit fails
  `check`, and `dump --stage=ownership` exits 0 for it and writes the same trace.
- The fix of one shape is not the fix of the issue. The push shape has a flat profile with no
  such loop, and I say so on the issue and leave it open.
