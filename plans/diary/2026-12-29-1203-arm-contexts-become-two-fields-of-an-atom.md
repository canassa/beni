## 2026-12-29 12:03 CET — arm contexts become two fields of an atom

**What I did.** Slice 1 of the re-planned #3298 (#3329). The first and the last arm that an atom was
met with are two fields of the atom (`Atom.first`, `last`), not an interned `both` context; the
path part stays an interned chain. `meet` reads and writes the fields by `meetArms`' rules, and
`atomLive` and `pairLive` read them as the same conjunction. `both_memo`, `mixed_memo`, the segments'
context lists and the meeting notes are gone. A segment met with an arm is a map with two new
overwrites (a first fill and a last) where the summary shows that `meet`
gives each atom so; a safe build compares each such map with what `meetRun` met (`checkMeet`, §9).

**What I learned.**
- Measure before building on a test. The kernel's fixed-size signature of first arms filled as the
  history grew: at 128 lines a 64-bit test passed 3.6% of the Result form's met atoms, a 4 096-bit
  one 19%. A depth bound (no first arm above the join arm's depth) is a min over the parts, never
  fills, and passed exactly what a climb of each atom passed, on all five forms.
- `Frame.ctxs` went from about 3n² to 4n contexts on the chains, and `meetRun` at 128 lines to a
  fifth of its time. An atom is 56 bytes now, and the walk counts it so.
- Killing a `flock` that already holds the lock leaves its `zig build` running. I probably switched the
  worktree under such an orphan and read its half-stale gates log as a failure of my branch.
- Meeting each part of a `cat` on its own changed no unit on any form, so it went. The runs that
  are flattened now are what the segments hold more of: 418 119 atoms where there were 2 167, and
  peak memory 117 → 141 MB at 128 lines.
