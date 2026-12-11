## 2026-12-11 22:45 CET — own3: a share of a cell is of the arm it is in

**What I did**

- Fixed #2964, a wrong acceptance code reader CR34 found on 971e3ac0d3. One arm of an
  `if` offered a `Ref` to a queue; the sibling arm did `Ref.set r l2` and then
  `List.push (Ref.get r) 9`, and `l2` was read after. The frame-wide `cell_shared` mark of
  the first arm survived into the second, whose versions `restoreCells` had put back to
  those before the `if`: the store made no version, the read took the old contents with
  no `outside`, and the push wrote `l2` in place. Came in with the first cells-in-place
  commit, 0940798446 (2026-11-20); `applyArms` copied the pattern in #2961.
- Kernel §13 item 6, amendment *A share is of the arm it is in*: the marks are state of
  the cells like the versions. A `shared_log` records each mark; `takeShares` takes an
  arm's marks off where the next arm starts, `putShares` puts back the union after the
  arms (`caseOf`, `applyArms`), and `reshare` makes a share again on the versions after a
  call where writer runs made it on the versions before (`runEnd`).
- The adversarial reviewer found the next hole: after the arms the mark means "shared on
  some way", and a later share on every way (`Ref.set grec [ { h = r } ]`) found the mark
  and did nothing, so the list the other arm stored never escaped. Now `cell_shared` is
  "on some way" (it stops versions, as before) and `cell_shared_all` "on every way"; a
  share makes the share again unless the handle is in the second, and the probe at a
  switch point and the render escape pass over only a handle shared on every way. The
  store-first order of that shape was wrong on the old compiler too.
- Fixtures: `run/CellSharedInSiblingArm` and its live twin (the `if`, a `case` of three
  arms in three orders, the arms swapped, `Queue.offer`, three fiber forms, two record
  forms; live only: a callee's paths, a callee applied by its arms, a share after the
  join in both orders), `browser/inline/CellSharedInSiblingArm` and its live twin
  (records). One more refusal in `CellTryAnswerLive` (the `runEnd` reshare).

**What I learned**

- A latch that removes facts (a mark that skips a version) must be scoped exactly like
  the facts it removes. Restoring the versions per arm and not the latch is the class.
- "Shared" after a join is a two-valued fact: some way or every way. Treating the union as
  "every way" either loses the other arms' contents (the version has no `outside` there)
  or, read as a reason to skip a later share, lets them never escape.
- `applyArms` can hardly meet a share and a renewal at once: a share in the callee's arm
  makes the callee's renewal `outside`, which gives the callee paths, and a caller applies
  arms only to a callee with none. CR34's U1 stays unreached; the fix covers it anyway.
