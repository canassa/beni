## 2026-12-26 02:47 CET — markup-let reviews: unread arm lets and the nest sweep

**What I did**

- Took #3203 through six fresh adversarial reviews in turn. The first, second, fourth and fifth found
  defects, and each fix has a fixture. The third and sixth found none.
- **A root in a constant `let`'s expression** (`l = [ <p>{n}</p> ]`) took `let`s and evaluated them
  where the enclosing root does not bind them. On the old beni this threw `ReferenceError: name$10` at
  load. Now such a root takes no `let` (`MarkupTree.takesLets`), `Lower.markupReadsLocal` reads
  through nested roots' `let`s, and `checkOwned` scopes nested roots.
- **A `let` no code reads held nothing everywhere**, which made a plain `view`'s list literals
  class-1 refusals: gen-nest went 281 SAME→PLAINFAIL. It now holds nothing only where a sibling root
  may take it first. A root in an arm always has one, the branch's choice (`inArm`): a lone arm
  beside a call arm read an arm `let` unbound.
- **In an arm, the root took an unread `let` that the choice runs first as a statement.** An earlier
  `let` then moved past the write it makes in place and showed `3` for `2`. That `let` now stays
  where it is written.
- The final sweep against the base, both on this PR's harness: every CRASH, RIPCRASH and TRAP in
  vs3, nest and pcext became SAME. There are 66 gen-nest helper programs that the base accepted and
  that are now the class-4 memo refusal (#3205). Safe and fast agree everywhere.

**What I learned**

- "Holds nothing" and "taken by the root" are two separate questions for an unread `let`. In an arm,
  the choice evaluates it regardless of what the root decides. Outside an arm, nothing does. So the
  rule depends on where the root is, not only on whether it has siblings.
- Going back to the base `valueReadsLet` cleared the 66 nest refusals but unbound all six
  `NestedBranch*` fixtures. The refusal is the honest price until helpers get memo nodes.
- An oracle DIFF on a `run/` program flips between sweeps of the same lowering. Compare a DIFF across
  two sweeps before you count it.
