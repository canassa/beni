## 2026-12-29 23:07 CET — the later-read cost weighed again

**What I did**

- Profiled master `79538f82a1` (after #3335, #3344, #3345) with plan428's no-budget profile
  build, the five chain forms of #3298 at 64, 128 and 200 lines: units by group and by function,
  calls a line, the frame's stores, peak memory.
- Weighed four next steps with numbers: every reader on segments at once, keep functions by
  segments, one table pass for all readers, and a later read of a local root by its kept atoms.
- Built a throwaway prototype (branch `proto-later-read-root-kept`): the kept atoms of a root, and
  a build that takes every meeting as a map, with counters of the meetings the depth bound refuses
  and of the segment DAG.
- Wrote *The next step, weighed 2026-12-29* in `plans/shared-runs-readers.md`, and opened #3349,
  #3350 and #3351 for its three slices.

**What I learned**

- The four Result forms are n² in every group and nothing grows faster: about 2 700 n² units.
  The arms form is about n^2.6, 93% of it the later-read test: O(n²) pairs of O(n) atoms.
- The segments of slice 2 do not share the history today: 1.03 M flat atoms at 200 lines, as n².
  All of it comes from about 11 meetings a line that the depth bound refuses. Their atoms get the
  transform's result from `meet` but for about one atom a run. With every meeting a map, the flat
  atoms are 3 391.
- The kept atoms of a root halve the arms form (108.7 → 56.9 M at 200 lines) and leave the other
  forms as they are. A pair still reads O(n) keys, so the n³ term stays.
- A shared history is about 32 segments a line, 2.7 for each atom. A segment reader pays only if
  it stops at the previous line's segment, and that is the number to measure before converting
  any reader.
- Builds on a loaded machine: earlyoom sends TERM to an LLVM compile when memory is low, and a
  ReleaseSafe build's profiler totals include the checks' work, so they are not comparable with a
  ReleaseFast build's.
