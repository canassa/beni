## 2026-12-31 03:02 CET — arms on two locals keep the other local's arm

**What I did.** Fixed #3425: the #3298-shape arms chain
(`rᵢ = Maybe.withDefault (Maybe.map k (bump rᵢ₋₁ _)) rᵢ₋₁`) over two locals `k` and `j` by
turns was refused. An atom keeps two arm fields, the first and the last; meeting line 3's arm
of `k` overwrote the last field, which held line 2's arm of `j`, and that arm was the one that
kept the atom apart from line 2's write in `j`'s other arm. The rule (kernel §6 rule 7, *A
meeting keeps an arm of another local*): a meeting with an arm apart from one of the atom's
fields drops the atom (no run holds it); a meeting with an arm of the first field's own fact,
while the last field is of another local, keeps the last. Summaries carry which locals' arms
they hold (`SegSum.fkeys`, `flocal`, `mixed`), so a segment that would keep a field is never
taken as a transform. Fixtures `run/ArmsOnTwoLocals` and its live twin. Opened #3443: three
locals by turns are still refused (two fields hold two locals).

**What I learned.** The first two rules I tried were sound but slow: a "sticky" record of
dead atoms made the one-local 120-line chain hit the step limit. Dropping the atom outright,
where a meeting proves no run holds it, is both cheaper and more precise than keeping an
infeasible atom whose apartness the next overwrite forgets.
