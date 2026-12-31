## 2026-12-31 12:01 CET — A bracket whose acquire waits releases its resource (#3466)

**What I did**

- Reproduced #3466 on master `7a8edf8594`: a `Task.bracket` whose acquire waits, cancelled during
  that wait, ran its acquire to the end and never ran its release.
- Moved the question `deliverable` in `core/Task.beni` from `loop`, before each continuation, to
  `run`, once when a resumption starts. `suspend` and `yieldNow` ask at each suspension point, as
  before.
- Added `run/BracketAcquireCancelled` and `run/InterruptAfterRegion`, amended
  `transparent-effects-proposal.md` §16.4, and set the pinned hashes of `Task.run` and `Task.loop`.

**What I learned**

- The defect was wider than `bracket`: all code between a region that waited and the next
  suspension point was lost, and a fiber that would have ended `Done` ended `Cancelled`.
- The ownership kernel (§13 item 12 (d)) already assumed the correct behaviour, so its rules needed
  no change.
- Two older fixtures, `run/SemaphoreHandoffStoppedScheduler` and `run/QueueHandoffStoppedScheduler`,
  had the old delivery in their goldens: a fiber whose whole body is a region ended `Cancelled`.
  It ends `Done` now. I read `firstOf` and the combinators over it: they answer from the fiber that
  ended first, so a halted loser that ends `Done` changes no answer.
- Three scheduler workloads of `bench/fiber` (yield, fan-out, hand-off; 20 runs each, development
  and release) differ from master by −3.3 % to +2.6 % in median CPU time, with no direction.
