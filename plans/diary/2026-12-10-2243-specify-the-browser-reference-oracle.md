## 2026-12-10 22:43 CET — specify the browser-reference oracle

**What I did.** Wrote the design of slice D2 of `plans/966-port.md` (#2804), the owner's Q4:
`docs/design/browser-reference.md`. It specifies a test-only platform, `browser-reference`, under
`tests/platforms/reference/`, compiled only into the test compiler that carries the toy platform.
The platform runs `browser-tea`'s command and subscription table, copied and changed in five listed
points that a normative document decides (#2627's two errors, and the dispatch order, the
subscription timing and the subscription arrival order of `browser-inline.md` §3–§4). It has a
value lowering whose runtime builds the whole view again after each dispatch. The document says
what the platform shares with `browser-inline` and what it must never share, with a test for the
second. It defines the differential run: each page's script and seed 1, played on both builds in
the page's value-fuzz case, compared on everything the fuzzer compares, with the body in normal
form, and a fail-closed `no-oracle.txt`. Pointers were added in `browser-inline.md` §1 and the plan.

**What I learned.**
- A rebuild that keeps nothing differs from `browser-inline` on the first keystroke into a field
  that the view does not control, and on focus after every dispatch. The reference must carry the
  host's state (focus, selection, uncontrolled `value`/`checked`, scroll, `open`) by identity path
  — position, or key in a keyed `For`, and arm in a branch. That is Elm's model of an element's
  life. It is not a comparison, and it skips no write.
- happy-dom fires no `blur` when a focused element is removed (checked with a script), and Chrome
  does. Thus the one corner of `browser-direct.md` §15 Q1 where reading at the event differs from
  Elm's capture cannot show up in the gates' run, which uses happy-dom.
- 45 `browser/inline/` projects have a platform of their own that layers on `browser-inline`.
  Most of them can be built for the reference from a copy whose layer names `browser-reference`.
  Seven touch `Inline` or a lowering and must be listed.
- `browser-inline.md` §4 says that `Inline.commands` took `browser-tea`'s table as its meaning.
  So the table is the one part of the oracle that is not independent, and the document says so.
