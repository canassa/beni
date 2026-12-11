## 2026-12-10 23:00 CET — browser-inline's defect teardown, as browser-tea's

**What I did.** #2616. `browser-inline`'s dispatch guard stopped the page at a defect and
closed the program's own task roots at once, and did nothing else: no `Task.shutdown`. So the
finalisers a throw left outside any fiber (a `bracket` in `update`) never ran, no deadline cut
a release that waited, and the crash screen named only the first throw. `Inline.defect` now
calls `Task.shutdown 1000 tornDown`, as `Rt.stop` does, and the crash screen keeps its `error`
listener while the runtime cleans up, listing later throws under *While stopping, cleanup also
threw:* and the *Cleanups cut short while stopping:* line. The guard no longer closes the roots
itself (`closeTasks` is gone): core's teardown closes every root, in a macrotask after the host
reported the throw, as `boundary.md` §9.8.14 (b) asks. Amended `browser-inline.md` §3, §4 and
§6 and `boundary.md` §9.8.14 (c). The 12 pages of C2 that waited on #2616 are `moved`: 5 with
`browser-tea`'s transcript exactly, 7 with it but for the decided queued-send order
(`browser-inline.md` §6). Their `inline/` headers no longer name the defect.

**What I learned.**
- Only the 12 pinned pages changed in `browser/inline/`: no other page reached a release, a
  deadline or a second throw at a defect, so the old gap had no other witness.
- Closing the roots inside the guard's `finally` ran cancellers while the original throw was in
  flight, which §9.8.14 (b) forbids; the teardown's sweep does the same work a task later.
- `Inline` already had a public `stopped` (whether the page has stopped); the teardown's
  callback is `tornDown`.
- `Inline.crashScreen` is now `Rt.crashScreen` to the byte: its ownership-word hash in
  `word-bodies.txt` is the one `Rt`'s already had, and the `p-sync` word holds for the same reading.
- Three release `emit/` goldens of pages with no fiber changed by 4–18 raw bytes, smaller, with
  no teardown code in them (`BranchRegion`, `CounterLocal`, `prerender/HydratingMount`): the
  release optimiser's output moved with the runtime module's text, not with what the page ships.
- The review found that `defect` removed the subscriptions' listeners inside the guard's
  `finally`: a remover that threw replaced the defect and kept `Task.shutdown` from running.
  At a defect the keys are now closed at once and each listener is removed in a microtask of its
  own (`stopAllLater`), after the host has reported the throw (`DefectRemoverThrows`, which
  gives `browser-tea`'s answer). A fiber that throws on a page with no task scope still does not
  stop the page: that is #2856, which owns its two pages.
