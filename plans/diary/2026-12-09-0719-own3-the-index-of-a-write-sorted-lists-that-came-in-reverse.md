## 2026-12-09 07:19 CET — own3: the index of a write sorted lists that came in reverse

Worker `own3-speed`, issue #2711, a second change after PR #2849.

**What I did**

- Divided the time of each walk by the units that it counted, on the head of #2849. The shape
  that turns two lists was at 8 to 11 ns a unit (a unit is sized for 12 ns). The shape that pushes
  onto one list of a cell was at 13 to 17 ns at 24 and 100 fibers. So that shape still had work
  that no unit counts.
- A profile by instructions named it: 30 % in the sort of `indexWrite`, the index of a write of
  more than 32 atoms. Its own comment says that the index is linear and not counted.
- Put a print in that function (atoms, different keys, descents) and ran the programs and all
  3 046 roots. The push shape: each list has n atoms, n keys and n − 1 descents. It comes in the
  exact reverse of the order of the index, newest atom first, 1 400 atoms a write at 100 fibers.
  The roots index only 34 writes: 12 in order, 20 in the exact reverse, 2 other.
- Changed `indexWrite`: one pass tells the order. A list in order is not sorted. A list in the
  exact reverse is turned; it has no two atoms of one key, so the turned list is the sorted one.
  Any other list is sorted as before. A safe build checks the order of the result.
- Measured in turn against the head of #2849: 100 fibers 616 ms to 451 ms (3 759 to 2 720
  million instructions), 24 fibers 216 to 175 ms, 12 fibers 30 to 22 ms. Instructions are equal
  or lower on each other program. A third timing scenario: 629.5 ms before, 462.1 ms after.

**What I learned**

- Time over units is a detector. After one uncounted loop goes, divide again for each shape: the
  shape that stays above the calibration has the next one.
- Print the input before the design. I had a counting sort ready (two hash lookups an atom). The
  print showed an exact reverse, and the change became one pass and one `reverse`, with the same
  list as the old sort by a short argument.
- A sort that is "linear on real input" needs its input named. A merge sort that joins rising
  runs is cheap on a list in order and pays the full n log n on the same list in reverse.
- The corpus says nothing about this path (34 indexed writes in 3 046 roots). Equal dumps over
  the roots prove little here; generated programs and deliberate faults carry the proof.
