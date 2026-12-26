## 2026-12-26 07:58 CET — three placement faults and a link check

**What I did**

- Fixed three faults of round sets Q and R, each with fixtures under `tests/corpus/browser/`, red
  before in the build that showed them.
- #3214 (`browser-inline`): another module's markup shown in only one arm of the `view`'s branch
  built and then failed to load — `SyntaxError` (an import `Panel` did not export) in development,
  `ReferenceError` under `--release`. Not a regression of #3197 or #3203: `27a995e97e`,
  `27ea91e069`, `52b78a1485` and `master` all have it. The pieces pre-pass wrote the root as pieces
  because one site reached it, but the lowering writes pieces only for a hole at the page's own
  level; a hole in an arm, a row, a `Show` or a helper shows the call as a value and calls the
  declaration, which `markConsumed` had left out. Such a root is now a component
  (`Emit.shownAsPieces`).
- #3215 (`dom` lowering): `Html.map (child model.a) Set` with a `child` that ignores its argument
  named `model` where nothing bound it. A grouped root's inputs were the locals its values read,
  and a summary says the child reads nothing; they are now the locals the values name
  (`MarkupTree.rootReads`). Cheap, as the brief said, and `browser-inline` shares it.
- #3210: an unread `let` whose value calls `Debug.todo` or `Debug.log` was evaluated nowhere — in
  development and, I found, under `--release --allow-debug` too. `movedLets` now keeps such a `let`
  where it is written when nothing reads it or when the root is an arm's; an unread one at the top
  of a markup `view` is a statement (`Lower.viewLets`), of a branch's `view` a slot, of another
  module's view helper a reason to be a component; so is a `let` read only by such unread
  `let`s (`MarkupTree.effectStatements`), which the first review found. No program is newly
  refused. Two cases of the class stay open, on the base too (#3218).
- A link check, for every lowering: before a byte is written, each named import of a written file
  must be an export of it, and a safe development build asks that every module-qualified name is
  declared at its top level or imported. With the #3214 fix turned off the import check stops the
  forms tried, development and release, as an internal error. The same question of a release
  build is #3216.

**What I learned**

- A first cut that refused to move any impure `let` newly refused the issue's own read twins
  (`effectfulViewLet`'s class-1 limit): an unread `let` must become a statement, not a refusal.
- Under `--release`, a name can be declared in one module and printed in another, nullary
  constants are shared across modules (`shareNullaries`), and the optimiser meets names it never
  prints: a names check of release must sit in the printer (#3216), not over the IR.
- Three goldens changed order, each towards the source order `browser-tea` already printed:
  `browser/dom/LetInMarkup`, `browser/inline/LetInMarkupDom`, `browser/inline/HelperBranchStatement`.
