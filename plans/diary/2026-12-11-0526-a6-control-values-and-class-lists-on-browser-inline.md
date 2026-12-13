## 2026-12-11 05:26 CET — A6: control values and class lists on browser-inline

**What I did.** Slice A6 of `plans/966-port.md` (#2791). Specified first in
`browser-inline.md` §8.2 and §8.3 (dated amendments), then built in
`platforms/browser-inline/zig/inline.zig` and `Inline.beni`:

- A constant value of a control (`value="b"`, `checked={True}`) is a binding:
  the first pass writes it, and each key whose events reach its element writes
  it back after its pass. No bucket holds it, so the handler writes it itself.
  In a row, an arm or a block it is an op of `set`, which already runs for
  every key when the unit has a control.
- A class or style list held as a value, or one whose names the split cannot
  take, is one binding of the whole list: the runtime's `classes` (the node
  holds exactly the list's classes, compared with the DOM, no record) and
  `styles` (keeps the last list's names on the node as `$y`, because a
  shorthand shows as longhands). Refused on a page that prerenders.
- The untyped escape is an attribute with no vocabulary row; a prefixed one on
  an HTML element is written by its qualified name through the runtime's
  `prefixed`.

Moved 12 pages, left 3 blocked (both `ControlledReset`: #2915, opened here;
`tea/ControlledNoHandler`: #2857), withdrew `ClassListValue`, `StyleListValue`
and `ClassListNames` into `ListsHeldAsValues`, added `ConstantControls` and
`build/bad/prerender/ClassListValue`.

**What I learned.**

- happy-dom's `getAttribute("xlink:href")` answers a stale value once a script
  set the attribute: `setAttribute` writes it (the serialisation shows it) but
  the read gives the parser's value. A compare by `getAttribute` then skips
  every later write. The attribute list (`attributes[i].value`) is right, so
  `prefixed` reads that.
- A class list written in place whose names repeat has a whole-list value that
  the compiler rebuilds from its entries' values (`Lower.markupValue`,
  `.entries`): those entry values must be evaluated in the root first, or the
  build fails with "asked for a value its root has not evaluated".
- The ledger check runs before the corpus blesses anything, so a `moved` line
  needs its target's `.expected` to exist before the blessing run.
- Neither Conduit nor Bike Wars uses an A6 shape.
