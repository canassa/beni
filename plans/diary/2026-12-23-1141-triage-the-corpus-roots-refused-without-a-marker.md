## 2026-12-23 11:41 CET — triage the corpus roots refused without a marker

**What I did.** Lane tri370, for #2569. Of the 677 roots `bench/ownership-roots.mjs` finds refused
at 337ed41e65, 65 had no `-refuses` marker that expects it; 57 needed a class (the rest are dump-only
`ownership/` goldens and one root fixed at head). Three `run/` roots that are unsafe in place
(`BranchValueInPlace`, `HeldElementInPlace`, `ViewBelowInPlace`) get markers, each proven by a build
with every write accepted under `--sanitize-lists`, which traps. Two test platforms wrote values still
in use: `GpuDiff`'s `operation` read `g1` after `draw` advanced its seed, and the reference `Tea`
appended to the running list a queued fiber waits on. An `entry` word on `Mount.hosted` would accept
its `update` and `settle`, but it puts the declaration on the trusted surface (a pinned body, a fixture,
a flip, an audit), so it is left for a decision and those four lines stay refused. Six `run/` fixtures that write a top-level value, a lambda stored in data or a
list JavaScript handed back copy it, and three `writes/` fixtures build their `init` model.

**What I learned.** The `writes/` harness never reads a `-refuses` marker, and several `writes/`
programs are unsafe on purpose, so they are in the positive roots by accident. Two new precision gaps:
a program record whose `update` is a function's answer is refused `supply` (#3117), and the answer
of a function a parameter holds below a constructor is unknown (#3118). Every `browser/tea` and
`browser/dom` root is left alone: a marker there would make the page expect a failed build.
