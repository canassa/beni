## 2026-12-08 09:37 CET — own3: a closure a call answers holds the cell's handle

**What I did**

- Fixed #2835, a soundness hole of ownership v3 in the shipped `browser-inline` build. A value a
  call answers that holds a cell's handle inside a closure (`rd = mkReader r` with `mkReader c =
  λ⊤ → ints (Ref.get c)`, a lambda applied at once, a local function, a closure in a pair, a
  `Maybe`, a record, a list or a `Dict`, one of two arms, `Log.span`, `Log.annotate`,
  `Log.withSink`, an `Err` through `?`) was read as holding the cell's contents at the call. After
  `Ref.set r l`, the list `l` had a holder v3 did not see, `List.push l 7` was written in place,
  and `rd ⊤` printed `9,9,7` where the copying build prints `9,9`.
- When it came in: it was always there since v3 converged. e22c75218e, 52a2c39378, c7ed69d677,
  b957b7382c and 09e6c67d03 all accept the minimal and the helper live programs.
- Cause: `cellResult` read only the answer's handle locations (`shareCopies`), and a closure's
  location is a wide one, which holds the handle as an atom without being a handle location of
  its own. And no answered closure over a cell was ever named by `Contract.answers`: answering the
  closure shares the handle in the callee's own frame, which makes a version, and `answersOf`
  accepted only the parameter root itself.
- Fix: `shareHeld` shares every handle a call's answer holds at a location of no handle, and
  every handle that a store puts into another cell's contents (a callee that stores a closure, the
  frame's own `Ref.update`, a new cell a callee answers). `answersOf` reads a capture that is a
  version of a whole parameter or capture, or a join of versions of one (`wholeOrigin`), as that
  parameter, so the caller makes the closure itself and follows it as its own: a dead twin stays
  accepted. Kernel §13 item 8, amended 2026-12-08, and §6 rule 2.
- Fixtures: `run/CellAnsweredClosure` and its live twin (25 forms, each accepted and wrong before),
  `browser/inline/CellAnsweredClosure` and its live twin (the record form).

**What I learned**

- A contract that says `π1◆ E π1◆ := outside` tells the caller that the callee shared the
  handle, but not that the share lasts: the caller's next store makes a clean version again. The
  holder that lasts is in `res` (`π1@0` at a closure entry), and only the caller can share it.
- The adversarial reviewer found no hole with the fix in about 100 live programs, 81 dead twins
  and 8 pages, and many more base holes of the same class (a closure stored in another cell by the
  frame's own `Ref.update`, a generic `delay`, a chain of wrappers, a thunk); they are in the live
  fixture.
- The cost: a closure over a cell held in a container, or answered from an arm that is a partial,
  shares the cell, so a write of what the cell later holds is refused even where nothing runs the
  closure again: 29 dead twins of blind round EU that were SAME (a record, pair, `Maybe` or list
  of closures, `applyU`, `Log.span`, the reporter app form) and 3 live programs that were SAME.
  No real root changed. The debt is #2838.
