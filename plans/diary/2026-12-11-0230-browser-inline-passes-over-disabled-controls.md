## 2026-12-11 02:30 CET — browser-inline passes over a disabled control's handler

**What I did.** #2860, the owner's decision of 2026-12-10. I wrote the rule into `boundary.md`
§9.8.20 (d) as a dated amendment: when an event reaches an element whose `disabled` property is
true, that element's handler does not run, and neither do the `preventDefault` and
`stopPropagation` it declares. This is Solid's `!node.disabled`. `browser-inline.md` §8.3 points
to it. In the runtime, `on`, `onArm`, `onTaken` and `onArmTaken` test `off node` first. The three
listeners that `inline.zig` writes in place, which declare a flag or capture a binding, start
with `if (node.disabled) return;` (`passDisabled`). `dom/PointerNested` and `dom/PointerButtons`
moved as `inline/PointerNestedDom` and `PointerButtonsDom`. The new page `DisabledHandlers` pins
the rest: an ancestor's handler, a key, a handler in an arm, a row that reads its item, a
`fieldset`, and a control that the same event disables or enables.

**What I learned.**
- Without the check, Chrome and happy-dom both deliver a scripted `pointerdown` and `contextmenu`
  to a disabled button, and its handler ran. A scripted `keydown` to a disabled input ran its
  handler in happy-dom only, and happy-dom delivers no scripted `click` to a disabled button.
  So a page that tests this with clicks tests the DOM, not beni. Use pointer events.
- The check uses the node from the listener's closure, not `event.currentTarget`. The
  prerendered takeover (`deliver`) calls listeners with a recorded event whose `currentTarget` is
  null.
- Writes on `browser-inline` are synchronous. So an inner handler that disables its ancestor
  control makes the same event pass over that control's handler. That fits the Q1 rule
  (messages read at the event).
- The review found three tests missing. No page drove the listeners that `inline.zig` writes in
  place for a `For` row or a piece, and no page drove the prerendered takeover. `DisabledGuarded`
  (its own vocabulary, with a `pointerdown` that declares `preventDefault`) and
  `prerender/EarlyDisabled` add them. With the test changed to a property nothing has, both
  fail, and every one of the three in-place sites runs its handler.
