## 2026-12-14 10:23 CET — a duplicate label in a suspendable tail-call loop

**What I did.** Issue #2993. A tail-recursive function whose body has a `case` with an arm that
may suspend, then a second `case`, checked and then failed at load with `SyntaxError: Label
'$j$1$1' has already been declared` (`--release`: `Label 'g'`). The cause is in
`src/js/Suspend.zig`, not in label allocation: in loop mode a join writes a copy of the rest of
the iteration into each leaf of the first case's tree (`substituteJoin`, since 2026-09-30). The
leaves sit inside that case's labelled blocks, and the rest's own `case` was lowered at the same
`case_depth`, so it names the same `$j$<d>$<b>` labels. A label declared inside its own
statement is a `SyntaxError`. The fix: `substituteJoin` copies the rest with `cloneRest`, which
renames, in the copy, every label it declares that is open around the leaf (the `Pass` tracks the
open labels as `rewriteNode` and `substituteJoin` descend), using `Lower.next_tag` for a fresh
tag. Labels that do not collide, and every copy in a closure, are untouched, so no other golden
moved. `backend.md` §7 and the proposal's §16.3 say so.
Fixture `tests/corpus/run/SuspendJoinSiblingLabels` (red before, green after, dev and release):
two and three sequential cases, the second case nested in an arm of the first, an `if` that
suspends followed by cases, trees with shared leaves (several `$j` labels per tree), and `?`
early returns in the rest.

**What I learned.** `$j$<d>$<b>` labels were "structural, so two cases at one depth are siblings
and never nested". That holds for the lowering and stopped holding for the one pass that copies
code into a sibling's blocks. Temporaries are fine in the same copies: they are block-scoped
`const`s, and the copies sit in different blocks.
