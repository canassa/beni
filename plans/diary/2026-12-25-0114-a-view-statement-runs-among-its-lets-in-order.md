## 2026-12-25 01:14 CET — a view statement runs among its lets in order

**What I did.** Fixed #3170, the fault the blind round NC found on `a479915f8a`: on `browser-inline`, a
`view` whose body is a branch ran its statements in an entry that bound every `let` first and the
statements after. A statement that read `ys` above `zs = List.push ys x` printed the pushed list,
in the plain build and under `--release`, and the sanitiser trapped. The checker judges the
statement's read at its own line (kernel §5.3) and had accepted the push in place, so the clock and
the run order disagreed. Interface 1.51 adds `programViewStatementsEnter`: `programViewEnter` with
the statements left in among the `let`s, in written order; `inline`'s statements' entry opens with it
(`browser-inline.md` §8.2 and `boundary.md` §9.4.6, both amended 2026-12-25). Five pages under
`browser/inline/ViewStatementBefore*`, red before: a push, its dead twin, `Dict.insert` under a
`case` with `_ = Debug.log`, a record update after an else-less `if`, and a spread with a `let` that
has a slot.

**What I learned.** The checker was right and the lowering moved code, so the fix keeps every
accepted program and refuses nothing new. I looked for the same reordering elsewhere: an arm's
statements, a view helper's statements and a `For` row's `let`s already run in written order, and a
markup `view` (no branch) refuses such `let`s as a compiler limit. A `let` with a slot is still
computed by its own entry before the statements' entry; the checker reads every slot as kept
(kernel §6.14), so a write to it is refused, not reordered.
