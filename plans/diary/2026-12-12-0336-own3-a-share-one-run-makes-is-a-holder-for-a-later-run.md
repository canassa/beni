## 2026-12-12 03:36 CET — own3: a share one run makes is a holder for a later run

**What I did**

- Fixed #2967, a wrong acceptance blind round GF found on 5b1503470b. A closure that
  `List.map` (or `foldl`, `Dict.map`, a user runner, recursion, `Task.repeat`) runs more
  than once offered a captured `Ref` to a queue in its first run, and in its second run
  stored a fresh list, parked and pushed onto it with `Ref.update`. The consumer that took
  the handle in the first run read the list across the park and saw the push. The caller
  judged that parked write (`flag_p`, `parkedHeld`) against the handle as it was before the
  call. Item 11's fixed point carries what a run leaves in the cell, not who holds the
  handle, and each way of the closure starts from the capture unshared.
- When it came in: de8e09e365 (#2592, the holder judges a parked write). Its parent
  39a9985f48 refuses GF's `v_swapped` and `p_partialMapSwapped`; de8e09e365 accepts them.
  The share-first order stayed hidden by the frame-wide share mark until a390a087a3 (#2964).
- Kernel §13 item 12, *What the body stored*, amendment of 2026-12-12. At a call that runs
  the code within it and can run it again (`!runsOnce`), the parked write is judged again
  once the call's own shares are made (`parkedAgain`, end of `flowCode`), and once more
  after the call has flowed every operand and made its renewals (`parked_runs`,
  `parkedRunsAfter` in `applyAt`).
- The adversarial reviewer found the second point: a runner `both f g = (x = f 1; g x;
  f 2)` hands the handle that `f`'s first run answered to `g`, which offers it. `f` flowed
  before `g`, so the first check saw no holder. The reviewer found the hole in five shapes,
  including a recursive runner, a record answer and a renewal of a shared box. Each one was
  wholly accepted, and refused when the parameters were swapped.
- Fixtures: `run/CellSharedInEarlierRun` and its live twin, two modules (`List.map` in both
  orders, `foldl`, `Dict.map`, a runner and a recursive runner of `Runs`, a step of `Runs`
  applied in part, the sibling runner; a queue, a fiber, a `Deferred`, a record; a yield and
  a sleep). Also `browser/inline/CellSharedInEarlierRun` and its live twin (records).
- Opened #2968 for a precision issue. A store, then `Ref.update`, then a park is a parked
  write, because a `Ref` call is a switch point before its own write. So GF's 161 dead
  twins (write before the park) are now refused, as the same shape was already refused
  where the handle was shared before the call.

**What I learned**

- A fact a run makes about who holds a handle is not in the cell, so a fixed point over
  the cell's contents never carries it. The judgment has to wait for the shares, not only
  the renewals.
- "After the call's shares" means after every operand of the call, not after this
  function's own use. The order in which a call's function arguments flow is an accident
  of the parameter list, and a check placed in one of them depends on it.
- The dead twin of a parked write must not be "write before the park". `Ref.update` is
  itself a switch point, so that dead twin carries `flag_p` too. A fair dead twin shares
  another cell.
