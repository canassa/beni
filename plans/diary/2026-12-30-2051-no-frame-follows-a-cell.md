## 2026-12-30 20:51 CET — no frame follows a cell

**What I did**

- Built slice R4 of `Ref.with` (#3341): the cell machinery that the kernel's §13 item 14 *What goes*
  lists is deleted. Renewal, versions, shares, the handle's tracking, the cell half of captures,
  switch points, writers, readers, probes, the defect machinery and paths are gone. `src/own/` is
  8 000 lines shorter. The kernel items are marked withdrawn, with no renumbering.
- Reblessed 143 live twins whose refusal set changed. Each is still refused, now by (S) at the
  store or (B) at the borrow. Deleted 11 live twins that had no hazard left. Moved
  `WordedRowParksAnswer` to `run/`.
- The Ball machine (#3290) checks with no copies, and its sanitised transcript is the same as the
  plain one.
- The adversarial reviewer found a hole that this slice made. A closure stored with `Ref.make` or
  `Ref.set` kept its captures, and the walk no longer followed them into the cell, so a later
  in-place push of a captured list was accepted. 13 of its programs trapped under the sanitiser.
  The fix: a cell row's store lets each stored closure's captures escape
  (`Frame.escapeStoredFns`). The fixture is `run/CellStoredClosureCapturesLive` and its dead twin.

**What I learned**

- "A closure location of the contents is no part" was right for what the contents hold. It was
  wrong to read it as "the store asks nothing of a closure". The captures are held outside the
  frame from the store on. The deleted `captureCells` had covered this without saying so.
- A refusal set that loses a line is not proof of safety, even when the program stays refused.
  Only the sanitiser runs of the reviewer's programs found this hole.
