## 2026-12-29 18:25 CET — one pass keeps a run's names and its readings

**What I did.** Lane fix435 (#3343, part of #3298). `uniqueThin` removed a run's repeats by a table
of names (`uniqueTail`) and then grouped the same run again by a table of readings
(`fewReadings`). Now one pass reads the run by the table of readings (`Frame.thinIn`). A group of
at most three atoms that stay is read through links; from its fourth atom on, the group's atoms are
looked up by name. The pass leaves `fewIn`'s groups and counts, so `fewThin` thins without a second
table. Where no group has four atoms, nothing is thinned. A safe build compares the pass with the
two old passes (`checkThin`, kernel §9). Kernel §8 has a dated amendment, and `test-perf` has a
108-line `Result` chain that was a limit before.

**What I learned.**
- On the five chain forms of #3298, `fewReadings` never removed an atom: every group of readings
  had at most three atoms, and a name keeps three. On the Result form every run had groups of two
  or three; on the arms form no run had a group of two.
- A first version stopped the pass at a group's fourth atom and ran the two old passes again. On
  the #2965 chains, where readings are really thinned, it stopped on every run (311 of 311). Keep
  the measurement of the shapes that a rule was made for, not only the shapes of the lane.
- Units fell 12.8% on the Result form at 128 lines and 14.2% on the arms form. Result chains are
  judged up to 112 lines (104 before), arms chains at 96 lines (94 before).
- Peak memory at 128 lines rose (Result 125 → 138 MB), but only because the walk now goes further
  before the budget stops it. Without the budget, and at every size that is judged, the peak is the
  same as master's.
- The "history held twice" of the `Err` arm's update is not a duplicate made by one producer. Each
  line's value is a join of two arms that both hold the line before. A copy through a later root
  writes that root into `via2`, so two readings of one name that differ only in `via2` become one
  atom. Only a table (`uniqueTail`) or shared segments (§8.1) can find them.
- azathoth was loaded by other lanes for most of the session. Millisecond tables there need
  interleaved runs and several sessions; units and exit codes are the stable facts.
