## 2026-12-11 08:52 CET — A8: raw HTML and Trusted Types on browser-inline

**What I did.** Slice A8 of the #966 port (#2793). Specified first in
`browser-inline.md` §8.2 (*raw HTML*, *templates under Trusted Types*, and a constant text in a
`textarea`), `boundary.md` §9.4.7 and `frontend.md` §10.1. Then built: a `raw` attribute is one
binding, the runtime's `rawHtml`, which writes `innerHTML` only when the value differs from the
one it last wrote, after the unit's elements are found; `inline` declares `Lowering.trusted_types`,
and under the key every string the lowering would hand the parser — the mount, the takeover, a
piece's export, every row, arm, block and fragment template — is handed as the parser's nodes and
built by DOM calls, with `raw`, `srcdoc`, `<script>` and `on…` attributes refused. Moved
`dom/RawHtml`, `NumberConstants`, `TrustedTypesShapes`, `managed/PolicyMarkupPage` and the three
`build/bad/TrustedTypes*` refusals; `dom/ConstantWriteOnce` stays blocked on #2924 (opened here).

The adversarial review found two holes, fixed: `<sCript>` passed the `script` refusal
(`createElement` lower-cases it), and a vocabulary could write an attribute through the property
`innerHTML`; and two older parser mismatches, `<noscript>` and `<template>`, now #2935 and #2936.

**What I learned.**

- The descriptor is better made from the lowering's own tree (`Html`) than read back from its
  string, as the `dom` lowering does: `inline` leaves out end tags the tree builder closes, so a
  reader of the string would need the tree builder's rules. From the tree, the parser's work that
  remains is small and local: merge adjacent texts, decode the four references the writer uses,
  drop a newline after `<pre>`, `<listing>` or `<textarea>`, keep an attribute's first value.
- `take` had to change in a build without the key, since its string reaches two sinks deep in
  the takeover. Handing it the step that makes the unit cost nothing: the release optimiser folded
  the constant function and the golden got 6 B of brotli smaller.
- The release build specialises a block kind's namespace away when every call passes the same
  one (`t=a=>s(a,svgNs).firstChild`), so the `w` of a holder costs nothing on a page with one kind.
- `ConstantWriteOnce`'s raw element is the top element of a platform module's markup, and a piece
  cannot write its own top element (its table is the elements below it): the same wall as #2912's
  events. Its claim moved to a new page with the element one level down.
- The lock queue, not the compiler, set the pace: a one-shot build waited 25 minutes behind other
  lanes' gates. Running the already-built corpus binary directly with `BENI_CORPUS_ONLY` blessed
  and checked a fixture in seconds.
