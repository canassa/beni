## 2026-12-11 01:47 CET — Markdown on browser-inline

**What I did.** Slice A2 of the #966 port (#2787). `Html.Markdown` builds on `browser-inline`
now. The one missing shape was a `For` inside a markup value whose rows are values too (the
renderer's `λb → block b tight` and `{inline}`). It is compiled as the same row is in the page's
own markup: an empty comment row, shown with `rowValue`, with the block instance's dispatcher.
I wrote the spec first (`browser-inline.md` §8.2, *Markup built from data*; §8.4's `For` line;
`markdown.md` §5). `MarkdownSafety` and `MarkdownBodySkip` moved with `browser-tea`'s transcripts
but for comments. Two new pages, `MarkdownDocuments` and `ValueRowsInBlock`, are checked against
`browser-tea`'s transcript of the same source.

**What I learned.** After A1, A3 and A5, the gap for markup built from data was one refusal of
about 30 lines. Nothing new runs at run time, so there was no new shape to measure against
Solid 2. Conduit's markdown body no longer stops it. What Conduit still needs for B6: a markup
`let` passed to another module's helper (`Feed.beni`), the write-set pass reading
`Tea.application`'s `init` command, and the ownership refusals at its entry (Q1/E-inline).
`Markdown.parse` leaves an empty `Text ""` before a hard break after an image (#2897). The HTML
is still right.

**The review.** A read-only reviewer found two older shapes of a `For` in a value that built and
then threw: a named row function whose body is markup, and rows that read a record field an
enclosing row read first. The second is the §31.6 early read: its temporary is bound in the
enclosing row's function, and the block kind's `s` is hoisted out of it. Both are clean class-1
refusals now. The second uses a new interface call, `openFence`/`closeFence` (1.44), so the
lowering can ask whether the rows read such a temporary. A `For` of value rows in the page's own
markup still runs again at every key, so Markdown rows re-parse on unrelated input (#2899).
