## 2026-12-25 22:31 CET — evaluate each markup let once, where its reads are bound

**What I did**

- Fixed three `browser-inline` lowering faults that blind rounds PC and PA found in user code (#3199,
  #3200, #3201). An arm's `let` that only a later `let` reads was run twice, once by the branch's
  choice as a "statement" and again by the arm's root, so an in-place write ran twice. The same
  mistake named an unbound operand. A `let` that only a nested branch reads was bound for no value.
  A view helper's sibling arm roots both counted one `let`.
- Wrote the invariant into `browser-inline.md` §8.2 and `backend.md` §4, next to #3197's: a binding
  is evaluated exactly once per run of its scope, and only where everything it reads is bound.
- Enforced it in safe builds: a branch's choice panics when it would run a `let` its root evaluates,
  and every development module is now asked the release renamer's question (no reference names an
  undeclared local). Both checks fired on a mutant with the fixes taken out.
- 14 `browser/inline/` pages, each red on the old beni (`8ad99b2b…`) and green after; expected pages
  checked against `browser-reference`.
- Harness (#3202): the sweeps now build the example applications (`_expected.sources`, nested modules,
  `--root=.`), leave out Chrome-only pages, score JavaScript's own error in any leg of an accepted
  program as CRASH (and a release internal error as RIPCRASH), and carry the copying oracle
  (`oracle.mjs`) with the clock set aside (`clock.mjs`).

**What I learned**

- `instChildren` gives a `let_def` no children: only its parent `let` walks the item's expression. So
  any "does this item read x" question asked of an item instruction answers "no" silently. Ask the
  expression (`itemReadsLocal`).
- `subtreeReadsLocal` does not look inside markup, by design for root inputs, which made "which `let`s
  does this value read" wrong for a value that holds a nested branch.
- A `let` nothing reads is "kept" by every root vacuously, so the ownership dedupe across sibling roots
  could leave another `let` justified only by a `let` a different root owns.
- No `emit/` golden changed: the faulty shapes were not in the emit corpus.
