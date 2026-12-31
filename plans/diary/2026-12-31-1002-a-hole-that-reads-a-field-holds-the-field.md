## 2026-12-31 10:02 CET — a hole that reads a field holds the field

**What I did.** Lane own462, #3459. On `browser-inline` a hole that read `r.xs` held all of `r`,
so an earlier hole's in-place write of `r.d` was refused, and an arm not taken that read another
field eagerly turned *a hole evaluated once* off for the arm's markup. Now a chain of field reads
of a local, in a hole, holds the slot of each field it reads and the value it reads, and an eager
sibling that is such a chain records the cells it reads, which no write's drop removes until the
enclosing hole ends. Kernel §6 rule 12 has the amendment. Fixtures:
`browser/inline/RecordFieldLaterRead` (accepted, sanitised) and `RecordFieldLaterReadLive` (five
live twins, refused). Thirteen `ownership/` goldens name fewer cells in view summaries; no verdict
line moved. Sweep (`sweep/field-arms.mjs`, 336 pages): 84 dead pages REFUSED → SAME, oracle SAME,
no live page moved; the corpus, `nested-arms` and `answer-arms` did not move.

**What I learned.** The record a hole reads and the fields it reads are different facts, and the
lowering's reads already know which: a hole re-evaluates when a field of its write set changes,
not when the record does. Keeping the eager sibling's cells as a list beside the drop, instead of
a flag that turns the drop off, is what lets an arm not taken read another field.
