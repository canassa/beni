## 2026-12-11 03:25 CET — The port pages that need more than a copy (C3)

**What I did**

Slice C3 of the #966 port (#2783): the 51 ledger items left `blocked C3` — own-platform pages,
`flush` steps, language-rule pages, `Browser.hosted` and `Browser.programs` pages, the ownership
pages that are not examples, and what A1, A3 and A9 left here. Each was copied to
`browser/inline/` (two to `browser/prerender/`), re-based on `browser-inline`, built, and its
transcript read against the old golden. 27 moved, 14 retired under the owner's decisions of
2026-12-10 (`plans/966-port.md` §5 Q2, Q3) or a decided rule of `browser-inline.md`, 10 blocked,
each naming its slice or issue. The `C3, as built` paragraph of the plan has the list.

Issues opened: #2906 (the `entry` constructor Q3 names, which `LayeredDefectHook` needs; a spec
first), #2907 (`Browser.programs`, when a program needs it, as Q2 asked, with what the retired
pages held), #2908 (a subscription keyed by a record literal is refused; A7 fixed it, closed),
#2912 (an event on the top element of another module's markup) and #2909 (a
defect on `browser-inline` does not close a root scope the program opened with `Task.openRoot`).

**What I learned**

- Two of Q2's "one program" ports need markup around the mount that no program renders: a
  `browser/prerender/` project's shell is the only way the corpus has to put it there
  (`LinkOutsideMount`). It did not work for `SvgRoot`: `browser-inline` refuses a `view` whose
  top is an SVG element, since the mount's namespace is unknown where the view is compiled.
- The port found a lost guarantee, not a lost API: `dom/HostedRootReleases` written as a
  `Tea.element` builds and runs, and its root scope's release never runs at the defect. Moving it
  with that transcript would have pinned the defect; it is blocked on #2909 instead.
- `-Dcorpus` keeps the v1/v2 parity net on for browser pages: the bless run already names the
  `ownership-v2-known.txt` lines a moved page needs, so they can be added before the gates.
- A page whose claim is a page-shape rule of `browser-tea` (`OpaqueUpdate`'s "never a
  refusal") has nothing to move: `browser-inline` decided the other way. `KeyOrder` did move:
  its guarantee (no build changes the start order) holds under inline's own order, so the page
  now pins that order with keys declared against their `compare`.
- The review caught what a transcript diff cannot: a moved page that lost its
  `.sanitize-lists-v3` pass, and a twin page missing the `Debug.log` that was the evidence of
  its claim. Compare every sibling file and the source, not only the goldens.
