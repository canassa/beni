## 2026-12-11 09:52 CET — the dom-expressions oracle on the inline lowering

**What I did.** Slice C5 of `plans/966-port.md` (#2785, the owner's Q5): dom-expressions'
16 client fixtures now also build for `browser-inline` (`tests/oracle/inline/`, platform
`tests/platforms/oracle-inline`), and `extract.mjs check-inline` compares their templates and
the nodes the code uses with dom-expressions' own output. The `dom` comparison stays beside it
until F2. The 16 ledger lines are `moved`. Five findings became issues: #2931 (a space after a
quoted attribute value), #2932 (no `importNode` for custom elements and lazy images and frames),
#2933 (a constant `textContent` property written as an attribute, a defect), #2934 (a hole in a
`<style>` is refused by a limit no section names) and #2938 (a block kind writes a constant text
hole at every set).

**What I learned.** The `inline` lowering has no walks to read: it reaches a node by its index
in `querySelectorAll("*")` or by `childNodes[i]`, so the reader has to parse the string. parse5,
which the gates already vendor, does it, and the paths it prints are dom-expressions' own form, so
the two compilers' lines meet where the shapes agree. A `--library` build makes every exposed
markup root a block kind with its own template, which is Solid's model and the right thing to
compare; a component in a block is still class 1, so those roots are the `view` of a program of
their own, and the page string is compared instead. The `dom` lowering matched dom-expressions
on two size details that `inline` lost (the space, and `importNode`), which only a comparison
against Solid's compiler shows.
