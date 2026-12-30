## 2026-12-27 12:49 CET — Share the view walk's facts of calls that give the same ones

**What I did**

- Took #3240. The write-set pass's view walk inlines every call of an own
  function and keeps facts per call path. A 489-line page whose pieces show
  other pieces made 104 011 call paths and about 380 000 hole facts, and the
  emitter read each one.
- The walk now walks a call once and shares its facts with a later call of
  the same function with the same arguments, up to the names of their roots,
  in the same context (`Writes.memoCall`). `Program.path_aliases` says which
  path has the facts of which. The lowering and the emitter look up a path
  through it (`Lower.Direct.Aliases`). The walk adds again what a call adds
  outside its path: site visits, facts by position, the work count, the caps.
- The checks that keep it exact: a path that changes after another shares
  it, a revisit that is not the other path's, a root pair that does not
  anchor the same, or a path whose calls rename its roots apart, makes the
  walk run again without sharing those calls. The arms of a `case` on an
  `Alt` and the alternatives of an applied `Alt` of functions are part of the
  key. A shared call that would pass the work cap is walked. A capped walk
  that fails a check runs again sharing nothing. Where few calls are alike,
  the walk stops framing calls.
- A hidden `--writes-no-share` makes a build share nothing. A black-box test
  builds a page both ways and compares every byte. Two `test-perf`
  scenarios: before, ratios 19.98 and 7.29 (red); after, 1.01 and 1.02.
- Three adversarial reviews. The first found that a path's calls could
  rename roots apart; the second that template plans needed every spelling
  and that nothing tested the byte identity. Both are fixed.

**What I learned**

- Every evidence page and every page of a 3 900-program sweep builds to
  the same bytes. ReleaseFast on azathoth: slow.live 1548 → 301 ms,
  build-slow.live 476 → 95 ms, scale-v-sib-4 612 → 146 ms, slow2.live
  1426 → 993 ms.
- A walk the work cap cuts is slower: slow3.live 1071 → 1382 ms. The
  check fails because the cut can fall between a path's call and the call of
  the path that shares it, and the second walk shares nothing (#3266).
- The first sweep found a page that took twice as long (SLOW, 11 s
  ReleaseSafe): 49 000 framed revisits for 277 shared calls. The stop rule
  fixed it.
- The depth cap is 8, so a perf scenario cannot double the depth of a tree
  of pieces. It doubles the width.
- #3265 (800 lets passed to helpers) is not this cause: on a page I built,
  `writes` takes 2.5 ms and lowering takes 1.4 s.
