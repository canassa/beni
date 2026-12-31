## 2026-12-31 07:38 CET — a hole's own write leaves its cells

**What I did.** Lane own460, #3453. On `browser-inline` a writer in an arm on a record
parameter's field (`r.d.insert`, `List.push r.xs`, `{ r | n = … }`) was refused though nothing read
the field again. *A hole evaluated once* dropped from the markup only a read value every cell of
which the hole wrote, and the hole read all of `r`. Now `dropWritten` drops each written cell and
holds a partly written value as a root of its other cells (`heldUnwritten`). A write names a
leaf's cell also at a path above or below the leaf's where the entry names one cell
(`writtenSince`), and every record update is a not-total write (`Enforce.notTotalCalls`), since
the lowering never proves one pure and total. Kernel §6 rule 12, amended. Fixtures
`browser/inline/RecordFieldArmWriter` and its live twin.

**What I learned.**
- The write of `r.d` and the read of `r` name the same cell with different paths (the field's
  path, the record's), so the old exact-path test could never drop it; `Frame.overlap` is the
  model (root, entry, comparable paths).
- Filtering atoms in place in `f.atoms` after `leaves` broke a segment invariant (a part outlived
  its atoms, a safety panic): walk the leaves into a list of their own and append what is kept.
- `ownership/EntryTakenElement`'s view now holds its model's outer list but not the elements its
  hole wrote.
- Debt: a later hole that reads the record holds the written field (#3459); a markup call of a
  total function that updates a record parameter is refused at its caller (#3460).
