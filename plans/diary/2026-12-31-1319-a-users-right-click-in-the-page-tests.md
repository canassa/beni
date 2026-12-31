## 2026-12-31 13:19 CET — A user's right-click in the page tests

**What I did.** For #2693, the page driver got `press <selector> right`, a trusted right-click. In
Chrome it goes through `Input.dispatchMouseEvent`. Under happy-dom the driver dispatches the same
six events: `pointerdown`, `mousedown`, `contextmenu`, `pointerup`, `mouseup`, `auxclick`.
`browser/PressRight` logs them from a platform of its own, with one golden for the two DOMs.
`browser/dom/MenuNested` and `browser/inline/MenuNested` pin nested `onContextMenu` handlers. The
page fuzzer sends `contextmenu` to an element that has a handler for it, and a page with no such
handler draws the sequences it drew before. The new test in `page_fuzz_test.zig` fails with the old
fuzzer, whose two seeds agree on the broken page.

**What I learned.** A prevented `pointerdown` stops `mousedown` and `mouseup`, but Chrome still
sends `contextmenu` and `auxclick`. The right button moves the focus as the left one does. On
`browser-reference` a render between the press and the release replaces the pressed element, so
`inline/MenuNested` is in `no-oracle.txt` for #2927, as `PressMovesFocus` is.
