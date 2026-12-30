## 2026-12-30 11:17 CET — Ref.with: a part's handle and a cell's words

**What I did**

- Finished slice R3 of `Ref.with` (#3340) to green gates and opened PR #3379.
- Fixed two false alarms the last gates run showed. A handle bound out of a parameter
  (`case bx of Box r →`) and handed to a callee that follows it was taken as an operand that
  reads the cell's old contents, so the probe marked the handle, and a reader in another fiber was
  refused (`run/CellStoredParkRenew`). `Frame.partHandleOf` now treats it as the parameter's own
  handle is treated. A worded wrapper `bump r f = Ref.update r f` was a false word, because its
  walk asks its caller to judge `f`'s answer and the words `cellupdate stored` do not say so; the
  caller judges that store by (S), so the comparison no longer refuses it.
- A refuses line can now end with `records-in-place`: a record stored in a cell that only
  `--records-in-place` refuses. Four twins needed it.
- Blessed the goldens, re-derived the twins, fixed the core write-set test's parser (it missed
  `set`'s `W` after the cell's contents), and moved the two fixed loans out of the pending list.

**What I learned**

- A refusal that looks new can be an old one that the migration exposed: on master,
  `λ⊤ → List.length (Ref.get r)` beside the same `put` was refused too; only the bare
  `Ref.get r` reader was accepted.
- A module that calls `Ref.make` makes a write demand now (the move of its argument), so a walk's
  limit in it is an error (`run/WordedBodyFalse`).
- `scenario/CK-316` of `test-pending` is green on master 6758f203de too: not this slice's.
