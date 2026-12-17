## 2026-12-14 00:07 CET — own3: a callee's write of its cell's own contents parks

**What I did**

- Fixed #2989 (blind round HI), a wrong acceptance under `--ownership=v3`: a callee wrote its
  cell's contents in place without storing them back (`_ = List.push (Ref.get c) 3`), parked,
  then stored a new value (`Ref.set c [ 5 ]`); a reader fiber the caller spawned before the call
  read the cell during the park and printed `4,3` where copying prints `4`.
- When it came in: the writer form with the writers (9c62bf83bc, 2026-11-20), the reader form
  where a reader stopped sharing (cb4b32d58a, 2026-11-22). Both confirmed by building each commit
  and its parent from `git archive`. Not #2977: its parent traps the same way.
- The cause: #2977's flag `Q` (a write the callee parks after) read at a switch point only old
  contents that no write had reached (`entryHeld`). The written contents themselves were passed
  over as "the body's own value", so the caller compared its fibers only with the version before
  the call and the one after it, and the store after the park hid the write.
- The rule (kernel §13 item 12, amended 2026-12-13): an old cell counts at the switch point where
  no write reached it, or where a write reached it after the name the cell holds it by was given
  (`writtenStale`; a version records the walk's clock where it was made, `Root.named_at`). So
  `Ref.update c λl → List.push l 3` then a park stays accepted, and `Ref.update` then a second
  write in place then a park is now refused (it trapped before too).
- The reviewer found that `parkedRuns` sent every root back to its version after the call, so a
  writer fiber of an unrelated cell refused the call. Now a cell the call did not renew keeps what
  the runs at the park left in it.
- At the callee's park in a call, only the call's writes whose code parks after them get the
  frame's own flag there, so a wrapper (`go c x = act c x`) publishes what `act` publishes. Before
  #2989 such a wrapper lost the flag on `x` (no wrong answer found: the aliasing forms are refused
  `disjoint`); now it keeps it, and 36 dead twins of GZ's `ford` sweep that only the wrapper
  accepted are refused, as their direct form always was.
- Fixtures: `run/CellCalleeWritesOwnContents` (accepted, same golden) and its live twin (16
  refusals: helper, second helper, other module, local closure, bound answer, view, copy store,
  another cell's store, `push1`, record field, `Set`, `Dict`, method, `Ref.update` then a write,
  writer fiber). #2990 opened for the reviewer's other finding (a joined fiber still runs).

**What I learned**

- The "written means stored back" shortcut is true only by time: what matters is whether the
  write came after the cell took the value. A version made in the same call as the write is safe
  for a walked callee, because a callee that stores and then writes what it stored without
  storing again is refused at its own return point (item 7).
- Class sweep (`wpr2.mjs`: 5 content types, 13 writes, 7 sites, 6 switch points, 7 stores, 5
  fibers; 4 450 programs): 698 TRAP before, 0 after; no dead twin changed. Records were refused
  before already (the other field is unwritten entry contents). Stores in an `if` arm,
  `Ref.update`, `Ref.modify` and no store were closed before.
- No `browser-inline` page reaches the shape: a command's work that spawns a reader of a cell it
  made is refused at `Cmd.perform` already.
