## 2026-12-29 01:01 CET — Conduit's three pages accepted on browser-inline

**What I did**

- Took over #3290 (lane mig422) and merged `origin/master` into it. On the merged head
  `examples/conduit` builds on `browser-inline` with no refusal: the 47 false alarms mig409
  found went with #3305, #3309 and the other checker work that merged since.
- Moved Conduit out of the draft into its own pull request from `master`: `examples/conduit` builds
  on `browser-inline` (its `beni.json`, and the examples page no longer names `browser-tea`), and `browser/inline/ConduitTour`,
  `ConduitReader` and `ConduitEditor` are now accepted pages with goldens, each also run under
  `--records-in-place --sanitize-lists` (`_expected.sanitize-lists`) and checked to ship no schema
  interpreter (`_expected.compiled-schemas`, as on `browser/tea/`). Their ledger lines are `moved`.
- Each transcript is `browser/tea/`'s with the `<!---->` markers removed, byte for byte: 1 715, 1 728
  and 924 lines. Only the markers differ: Tour 252 against 294, Reader 344 against 344 (other
  places), Editor 108 against 135. The sanitised and release builds print the same as the
  development build. `run.mjs --mode=both` and `oracle.mjs --ref` (browser-reference) judge all ten
  `browser/inline/Conduit*` pages SAME.
- Measured the release size for #3291: `browser-inline` 478 988 B raw, 43 076 B brotli, 52 979 B gzip;
  `browser-tea` 165 934 / 47 012 / 54 907. The same numbers as mig409's copying probe, so writing
  in place did not change the size.

**What I learned**

- The Ball machine stays blocked. With the three right refusals at Physics 299 fixed (a deep copy
  of the ball in every signal), 299 is still refused, now as `escaped`: a fresh ball that `spawn`
  pushes onto the world's list keeps the escape bit through the substep fold (#3315, a 40-line repro).
  Machine 103 is a second false alarm whose cause I could only bisect down to `crossOut` (#3316).
- A pin's `writer` column is the first word of the message since #3302, so every older
  `.sanitize-lists-refuses` file with `value` or `call` in it must be pinned again after a merge.
