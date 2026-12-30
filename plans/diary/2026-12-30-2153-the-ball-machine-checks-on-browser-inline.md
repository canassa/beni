## 2026-12-30 21:53 CET — The Ball machine checks on browser-inline

**What I did.** Merged `master` (the whole `Ref.with` change, #3412) into #3290's branch and
moved the inline Ball machine's six `Ref.get` reads to `Ref.with`: four borrows that answer only
scalars or a log line, the frame callback's two knobs read as a pair, and the world the page
keeps taken as `Ref.with m.world Physics.snapshot`. The clock is read before the borrows and the
`Ref.modify`, whose functions are pure. The page now builds with no refusal, so its
`_expected.sanitize-lists-refuses` pin went; it has a golden and a `.sanitize-lists` file, so the
gates run it plain and under the list stale-read sanitiser with records in place.
`SentCellContents`, the guard of the page keeping a cell's record, now borrows with `identity`
and is pinned as `borrow_escapes`.

**What I learned.** Every copy the inline copy keeps is asked for by a real later read, not a
false alarm: taking each one out alone gives a refusal whose read is there in the code (`move`'s
ball against `List.map2 w.balls`'s old positions, `collide`'s accumulator against the other
balls' reads, a signal's ball and its trail against the world's next frame, the page's world).
The 14 refusals the draft pinned (closures that write a captured cell, Machine 103, `knob`'s
budget, Physics 299) are all gone with `Ref.with`, because no frame follows a cell now. The
inline transcript differs from `browser-tea`'s only in comment markers and in text nodes the
inline lowering joins; with those normalised the two are the same, step for step.
