## 2026-12-11 12:09 CET — refusal texts stop naming browser-tea

**What I did.** Slice F0 of the #966 port (#2806). Every refusal of the
`browser-inline` lowering that ended "or build this program with
`--platform=browser-tea`" (`platforms/browser-inline/zig/inline.zig`,
`src/js/Lower.zig`, `src/js/Emit.zig`) now says what to write on
`browser-inline` instead, or, where no rewrite exists, that the program is
valid and the limit is the compiler's. Only text changed: no refusal was added
or lifted. 43 `build/bad` goldens were re-recorded and checked field by field
(code, severity, span, title unchanged; only the message differs). The 46
ledger rows `blocked F0` are gone with the clause they waited for, and the
red golden of `tests/pending/build/bad/inline/ResearchListWidget` has the new
text. The skill names `browser-tea` nowhere as a way out of a refusal, so it
did not change.

**What I learned.** The step for one corpus file is `test-blackbox-corpus`, and
blessing needs `BENI_WRITE_EXPECTED=1` with the `-Dcorpus` filter. The
ledger check ties a `blocked F0` row to the golden's text, so the rows must
leave in the same change.
