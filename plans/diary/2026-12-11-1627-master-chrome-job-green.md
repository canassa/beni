## 2026-12-11 16:27 CET — master's Chrome job: seven pages, three causes

**What I did.** Issue #2955. A pull request runs only `browser/managed` and
`browser/inline/Worker*` in Chrome; master runs the whole corpus
(`ci.yml`, `browser-plan`). So the pages the `browser-inline` port moved
(#966) had never been in Chrome before they reached master. Causes, page by page:

- `inline/BlurBetweenHandlers`: its `.chrome-expected` was the `browser-tea`
  order (`remove`, `row`, `blur`). `browser-inline` writes the page in a
  handler the way `browser-direct` does, so Chrome's blur arrives before the
  row's handler: `remove`, `blur`, `row` (the page's own header gives the
  direct order). The golden was wrong, not the runtime.
- `inline/Holes`, `ListsHeldAsValues`, `ListsInRows`, `StyleList`: Chrome
  builds the `style` attribute lazily from the inline declaration. It lists
  `style` after `class` though the runtime wrote `style` first, and
  `removeProperty` leaves `style=""`. happy-dom lists attributes in write order
  and keeps no empty `style`. Real DOM difference: each page has a
  `.chrome-expected` (only those lines differ) and the README names the
  difference.
- `reference/Counter`: the driver's `click` step dispatched a click on a
  disabled button. Happy-dom drops it; Chrome delivers it to the document's
  delegated listener, so the third `dec` ran at 0. A user's click on a
  disabled control reaches nothing, so the step now skips a disabled target.
  No golden changed.
- `managed/ImportFinally`: passes in Chrome here, in dev and release; it is
  in the managed subset that every PR passes. Not reproduced.

**What I learned.** `.chrome-expected` copied from another platform's page
carries that platform's ordering. A comment edit in a `.beni` page moves the
line-keyed `ownership-v2-known.txt` entries, so the header was left alone.
`browser/managed/Network` failed once with `ECONNRESET` on a loaded machine.
