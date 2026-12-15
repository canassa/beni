## 2026-12-10 14:31 CET — A1: markup values at run time on browser-inline

**What I did.** Slice A1 of `plans/966-port.md` (#2786). Specified first, in
`browser-inline.md` §8.2 (*A markup value at run time*), §8.7, §9 (*A row whose node is a
value*) and §10.2, then built: a markup root that no walk enters in place is a block `{ k, v }`
of a compiled kind (template, `make`, `set`), shown by a value hole (`valueSlot`,
`valueShown`), a value row (`rowValue`) or, for a `view` that computes its markup, a value
hole at the mount node; `Html.text` and `Html.map` bind to `valueText` and `valueMap`
(interface 1.43: `Lowering.markup_values`, `primitives`, `programModelValue`,
`programViewModel`, `programRecordField`, `ProgramField.view`). A `Bool` hole is text.
Markup the `view` reads from its model stays class 3. 17 of A1's 30 pages moved, 13 stay
blocked on A3, A5, A6, A7 and C3; six `build/bad/inline` fixtures now build and became pages;
a new page, `MarkupValues`, holds the shapes. Measured against Solid 2 in bench/ui
(throttled, loaded machine): the value list beside the keyed `For` and Solid 2.

**What I learned.** Three compiler facts decided most of the work. A hole's call
(`Hole.call`) is no instruction of its root: its arguments must be evaluated for the call to
be made, in a grouped root too. Under `no_markup_values` an exposed markup declaration was
consumed in its own module, so another module's value use of it lost its export; and the
pieces pass counted `{Html.map (W.view m) Wrap}` as a value use until the check looked through
a primitive's arguments. And a block's template must be parsed lazily: a module that only
declares markup values is loaded by the prerender tree, which has no `document`. A value hole
runs at every key, since a block may hold a control (§8.3): conservative, visible only in
`Debug.log` counts, and the first thing to make precise.
