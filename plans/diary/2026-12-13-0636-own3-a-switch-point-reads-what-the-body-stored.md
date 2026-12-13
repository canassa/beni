## 2026-12-13 06:36 CET — own3: a switch point reads what the body stored

**What I did**

- Fixed #2976 (blind round GW): a fiber body stored a value in a captured or parameter cell,
  wrote that value in place, then parked. Another fiber, or the frame after it cancelled the
  body, read the cell at the park and saw the written value. v3 accepted every form wholly.
- The rule, kernel §13 item 12, *What the body stored*, amended 2026-12-13: a switch point reads
  what the body stored in each tracked handle, as a later read reads a written value (§5 test
  4). An earlier write that reaches a stored value under a name it did not make old puts
  `flag_p` on the handle (`Frame.parkedBefore`, from `probeCells` and the markup branch of
  `switchHere`). The holder then judges it as it judges a write after the park: spawned
  closures, race branches, `Task.par` halves, timeout bodies and `Task.spawnIn` are refused where
  they go out of sight; a helper called directly while the caller's cell has no other holder is
  accepted. A value written and then stored under its new name is no read of the old one
  (`isOld`).
- When it came in: b7b23c6ba5 (2026-11-20, item 11, a closure writes a captured cell's
  contents). Its parent 0940798446 refused the program; every later build up to 6acdd89d9d
  accepted it, a0c7b1da81 and de8e09e365 (#2592) included.
- Fixtures: `run/CellStoredWrittenBeforePark` and its live twin (spawn, spawned helper, race,
  par, timeout, spawnIn, cancel; `Ref.set`/`update`/`modify`; list, record, field's list,
  `Dict`, method; yield, sleep, `Log.span`, `Task.scope`, `withPermit`, a yielding method), and
  `browser/inline/CellStoredWrittenBeforePark` and its live twin.
- The adversarial reviewer found one more order, older than this fix: a caller stores, a
  reader fiber holds the cell, and a helper writes the caller's value, parks and renews. A
  writer fiber there is refused; a reader is not. It came in with the reader amendment (#2604)
  and needs a contract fact the `u8` flags cannot hold: #2977.

**What I learned**

- Every `Ref` operation is a switch point, so S W R P with R storing the write's new name is
  refused too. That is the kernel's stated pessimism, not a new one.
- The v3 dumps of all 3 363 roots and the 33-root ledger did not move. The h7 matrix went from
  180 accepted (105 TRAP) to 180 refused; GF's family was all refused before and after.
- Readers write nothing, so nothing at a call compares what a reader reads with what the call
  writes. The writer rule has that comparison; the reader rule does not (#2977).
