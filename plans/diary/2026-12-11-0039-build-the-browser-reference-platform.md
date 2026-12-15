## 2026-12-11 00:39 CET — build the browser-reference platform

**What I did.** Slice D2's first pull request (#2804): the test-only oracle platform
`tests/platforms/reference/` (`browser-reference`), as `docs/design/browser-reference.md` specifies.
It contains:

- `Tea.beni`, `browser-tea`'s table copied, with the five changes of §5 marked where they are made.
- `Mount.beni`, the loop. It has a dispatch guard with no `catch` and builds the whole view again
  after each dispatch. It carries the host's state by identity path and finds each handler at the
  event by that path.
- `Reference.beni`, the runtime: `run`, `stop`, `start`, `nodes`, `text` and `map`.
- `Browser`, and `Browser.Navigation` copied from `browser`'s.
- `zig/root.zig`, a value lowering for elements, text, text holes, markup holes, components and
  events.

The toy compiler carries the platform. The walker builds `browser/reference/` pages with it
(`BENI_REFERENCE_EXE`). `reference_test.zig` holds the lowering to an allow-list and places every
public name of the markup interface. There are 14 pages. 11 are sources of `browser/inline/`
pages, and their transcripts equal inline's in normal form. The other 3 are new: `Counter`,
`SubscriptionArrival` (keys in declaration order, a click that bubbles through a replaced tree) and
`TimeCleanup` (`stop`).

**What I learned.**
- The rule "the caret survives a write" applies only to the focused control. An unfocused control
  whose value the view changes has its caret at the end. A carry that always restores the
  selection differed on `ControlledCaret`'s mirror field.
- `browser-inline.md` §3 also decides that a subscription value queued behind the dispatch that
  stopped its key is dropped. `browser-tea` delivered it, and the first run of
  `SubscriptionQueuedStop` showed the difference. The copy now drops it, and the design names the
  point.
- `boundary.md` §9.4.5 says that `stop` removes the program's nodes. The design said the page
  stays. The design is amended to follow `boundary.md`.
- A platform with a Zig lowering cannot be checked with the safe compiler as it is. Pointing a
  scratch copy's manifest at `ssr`, with stubs of `ssr`'s exports, type-checks every module in
  seconds without the shared build lock.
