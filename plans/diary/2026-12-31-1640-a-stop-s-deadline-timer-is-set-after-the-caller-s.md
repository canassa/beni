## 2026-12-31 16:40 CET — A stop's deadline timer is set after the caller's

**What I did**

- Fixed the order of `run/QueueHandoffStoppedScheduler`, `run/SemaphoreHandoffStoppedScheduler` and `run/SchedulerStopLent` (#2730). Only the fixtures changed; no golden changed.
- Under a stall model (a random stall of 0 to 30 ms before each `setTimeout` and at 30% of the microtasks and immediates), the two hand-off fixtures failed 12 or 13 of 20 runs in each build, and `SchedulerStopLent` 1 of 20. Now each fails 0 of 20, and 0 of 20 with stalls of up to 60 ms.
- Ran the other eight `Scheduler*` fixtures that stop a scheduler under the same model: 0 of 10 bad in each build.

**What I learned**

- `Task.stopScheduler` does not set the deadline's timer. It queues the teardown as a microtask, and the teardown sets the timer. A `Task.sleep` directly after the call sets its timer first.
- "A timer fires only once every microtask has run" orders a timer after the teardown, not after the deadline. A fixture that must be past the deadline needs a first timer to get past the teardown, and then a second, longer one.
- One `Task.yieldNow` in place of the first sleep also gave 0 bad runs of 20 in `QueueHandoffStoppedScheduler` (dev). I did not trace which queue resumes the main fiber there, so the fixtures use the timer: its order needs only "every microtask runs before a timer fires".
