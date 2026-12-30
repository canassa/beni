## 2026-12-22 20:59 CET — make the v3 branch's CI reliable

**What I did**

- Seven `run/Cell*` fixtures raced a short sleep against a long one, so a
  runner that stalled for a few milliseconds printed another line. Their
  `main` now runs every case on a virtual clock (`Clock.run`, one
  `Clock.adjust`); the case bodies did not change, and their refusal
  positions and known v1/v2 lines moved only by the inserted lines.
- Seven `check_test.zig` v3 tests gave a program 10 s of wall time on the
  gates' ReleaseSafe beni and flaked on hosted runners. The programs moved
  to `tests/blackbox/own3_programs.zig`. The gates check their verdicts
  under the usual hang guard, and a `test-perf` scenario checks that each
  ends within 2 s of CPU time on ReleaseFast. The claim moved; it was not
  dropped.
- `Http`'s answer headers are sorted by name in `headersFrom`: Chrome and
  Node iterate a `Headers` sorted, happy-dom does not, and a `Dict` keeps
  the order it was built in.
- The browser driver's WebSocket echo takes `ECONNRESET` (#2527).

**What I learned**

- A stall model that busy-waits before some `setTimeout` calls finds real
  timer races; adding random delay to each timer gives false ones, because
  it reorders timers of equal delay, which Node keeps in order.
- A virtual clock does not work with a custom `Task.withScheduler`: the
  clock waits for a scheduler that never runs (`CellRunsOnHeld`).
- On the branch, most of the gates' time is `browser/` pages:
  `browser-inline` is judged by v3, and v3 judges each platform module
  again in every `--no-cache` build. A `browser/gpu` page spends about 10 s
  of its check in v3, most in `Frame.answerOfCode`. On hosted runners the
  `tests` job is now at its 60-minute limit.
