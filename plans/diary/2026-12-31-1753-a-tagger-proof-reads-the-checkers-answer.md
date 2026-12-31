## 2026-12-31 17:53 CET — a tagger's proof reads the checker's answer for in-place writes

**What I did.** #3468: `Writes.bodyTotal`, which proves a lambda or local tagger total for the
direct send (`browser-inline.md` §3), read a record update as total, while `check/Totality.zig`
has not since #3460. Both now read one predicate, `Dispatch.writesInPlace`: a list `++` or a
record update outside core edits in place and is never total. `Totality.run` asks it of every
instruction it walks instead of its two separate checks, with the same answers. `bodyTotal` asks
it too, so it now refuses a record update outside core, and no longer refuses core's own `++`, as
Totality does not. A `Tea.application` whose tagger lambda updates a record it made is now refused,
class 4 (`build/bad/inline/ApplicationTaggerRecordUpdate`). It built before. Other programs make
their set where the page runs, and show the same page (`browser/inline/TaggerRecordUpdate`, under
the sanitiser).

**What I learned.** The disagreement gave no wrong output. A direct send never calls the tagger.
An update the checker accepts edits only a record that nothing else holds, so a skipped update is
not seen. My first fixtures updated a top-level constant and the payload record. The checker
refused both (`record_still_used`) before the lowering looked at the tagger. A tagger that is
accepted must update a record it made itself.
