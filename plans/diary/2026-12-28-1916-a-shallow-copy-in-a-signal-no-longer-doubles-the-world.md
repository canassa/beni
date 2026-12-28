## 2026-12-28 19:16 CET — A shallow copy in a signal no longer doubles the world

**What I did** (lane prec415, #3300)

- Judged the seven Ball machine refusals of #3300 (draft PR #3290) with the copying oracle and the
  summaries. The three at `Physics.beni` 299 are right: each signal's `Record.copy ball` shares the
  ball's trail, which the push writes, and `Exited ball` holds the ball record itself, which the
  `alpha` and `trail` updates write; `step` hands both back to the page. The four at 314 (the
  sparks) are false alarms: no run puts a spark at two places.
- Found two causes. A fold's callback whose contract is `nonlinear` (the trail at two places of its
  answer) made every location of the fold's answer `twice` (`answerOfCode`). It now makes `twice`
  only the locations that `dup_at`, closed by `fedDups` over the runs that follow, names or reaches.
  And a part of a root that is not linear (`b2` of `cross`'s answer) was read by `partsOf` as a
  part that holds each cell twice; it now tests its own entries (`partApart`).
- Kernel: §4.4 *A part of a root that is not linear* and §6 rule 8 *The claims, where the list
  names the locations*, both amended 2026-12-28.
- Fixtures: `run/SignalCopySharesList` (refused on master, accepted with the oracle's answer),
  `run/SignalCopySharesListLive` and `run/SignalHoldsBallLive` (refused). Generator
  `bench/ownership-sweeps/part-apart.mjs`, 576 programs. Skill: `list-folds.md`.
- Review (one Opus reviewer): no soundness hole; one cost defect, fixed: the closure was remade for
  every question with uncounted scans (a record of 800 lists: 13 s against 0.6 s). Each entry now
  knows whether a named entry is above it, and each scan is counted. `partApart` moves four
  ownership goldens (three lose a `twice`).
- Sweep of 51 357 programs (part-apart, arg-places, 15 other generators and the corpus) against
  master 249d939e0b: 102 newly accepted, all oracle SAME; none newly refused; the faults are
  master's, unchanged.

**What I learned**

- The issue's guess (only `partsOf`) was half of it: with that fix alone nothing moved, because the
  blanket `twice` of a nonlinear callback came first. With the `answerOfCode` fix alone the sparks
  cleared but the ball's own fields stayed refused. Each fix needs the other for the safe fixture.
- A refusal can be right for a reason the issue did not see: `Exited` was left without a copy in
  the port, so the ball record itself is in a signal.
- The build lock on azathoth was the bottleneck: each build waited 15 to 25 minutes for other
  lanes' gates. A detached remote build with a done-file is easier to wait for than a long ssh.
- CI tests a pull request merged with master, not the branch. A failure there that azathoth does
  not show can be master's: here #3302 renamed the refusal writer column, and I first blamed a
  memo keyed on a contract's address. I removed the memo anyway: it was not needed for the cost.
