## 2026-12-30 08:15 CET — Ref.with: the store rules meet the corpus

**What I did**

- Finished slice R3 of `Ref.with` (#3340, Part of #981): `Ref.get` is gone, and rules (S) and (L)
  judge every store. Migrated the rest of the corpus, the examples and the tests' inline programs.
- Ran the migrated corpus and fixed each false alarm in the checker, not in the program: a record
  copy's field slots are one fresh object, not two parts; a store is a move at its own point; a
  value stored before a park is not marked at the park; a cell's contents are no part of what
  holds the handle; a cell row's function of core's runs no fiber; a read is no host; the question
  table of a wide answer grows to 65 536. The kernel's §13 item 14 has an *As built* note for each.
- Where a refusal is one the owner accepted as the API's cost (a kept read, a reuse after a store,
  an impure callback, a borrow that escapes, a store through a function), the fixture now copies.
- Re-derived the `.sanitize-lists-refuses` of 163 fixtures from the branch's checker. Two live
  twins whose fiber only read the cell were accepted, because a reader no longer hosts; they now
  write the cell, and are refused at the same lines as before.
- Moved `run/RecursiveTypeOfCellsWalked` to `tests/pending/run/` (CK-320, #3367): its copy is
  refused by (B) through the collapsed layout of a type recursive through a cell. Promoted the
  pending CK-287 and CK-288 to `check/bad/inline/`: rule (B) refuses both.
- Opened #3366 (the code of a store made through a function), #3367, #3369 (an unknown function's
  answered capture under `update`) and #3370 (`Ref.with doc Record.copy` handed on).

**What I learned**

- `Ref.get` hid a precision limit of the layouts. A handle handed to any call renews its contents
  with `outside`. In a type that is recursive through a cell, those contents are the type's own deep
  level, so a deep copy seems to answer its parameter's parts. Only the layout can fix this.
- A rule that sees more makes the old item 12 machinery say things twice. The mark of a stored
  value at a park and the host of a reader were both redundant once (S) and the `taken` lowering
  existed. Each gave a false alarm before it gave a safe answer.
- The live twins are the real test of a relaxation. Each one that turned green asked whether
  the hazard can still be written; both could, with a writer in place of the reader.
