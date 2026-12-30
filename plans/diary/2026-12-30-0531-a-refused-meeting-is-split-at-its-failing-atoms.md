## 2026-12-30 05:31 CET — a refused meeting is split at its failing atoms

**What I did.** Lane runs441, slice 7 of `plans/shared-runs-readers.md` (#3350). Step 1 was the
measurement the issue asked for: a split that goes down through a refused run's maps and joins to the
atoms that fail. On the four Result forms each refused run was one `kept` segment made before the
meeting, the `uniqueThin` of a join of two unsettled arms, and its failing atom was its first: the
record's own atom, whose first arm is around the join's arm. So the failing atoms are not in the shared
history, but the split as specified cannot reach them, since a `kept` segment cannot be gone into (the
meeting does not commute with `K`). With a fifth segment kind, `part` (a range of a segment), the split
cuts the `kept` segment, and the flat atoms at 200 lines fall from 1 027 671 to 5 591 on the Result
form and from 120 203 to 1 205 on the arms form, with the same units. I built that: `segMeetSplit`,
`meetDown`, `meetCut`, `segPart`, the kernel amendment, a corpus fixture that reaches the `part`
branch, and the plan's *As built* note.

**What I learned.** The safe build's profiler totals are not units: some checks run under
`Mod.quiet` without the frame's `quiet_n`, so a profiler hooked on `charge` counts their work. Only a
build with no safety compares units. The peak memory at 128 lines stays 3 to 4 MB above
`bee420f603` on the Result forms: the segments now hold 5.7 MB there, and the rest is the 8 bytes an
atom gained in slice 1. Once the runs are segments, the depth bound refuses 4 356 meetings at 200 lines, not 2 189:
2 167 of them have no failing atom, and the exact comparison makes each one map.
