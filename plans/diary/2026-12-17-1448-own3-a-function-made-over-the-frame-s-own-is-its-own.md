## 2026-12-17 14:48 CET — own3: a function made over the frame's own is its own to name

**What I did**

- #3014 (code reader CR49): a wrapper that hands its callee a lambda, a local, a partial or any
  other function it made over its own `k` published no `after` on its park, so the caller's writer
  fiber wrote `k`'s answer in place while the callee still held it. Folded in blind round IJ (fault
  44, `ansgen.mjs`, 930 programs) and blind round II (`wrappedRunHeldAcrossPark`; its s9 grid is
  gone, so I rebuilt it from its README as `s9r`, 612 programs).
- One helper, `ownFnsOf`, with three readings (`.is`, `.answer`, `.runs`), now answers whether a
  function value is, answers or runs the frame's own function. `noteAnsHeld` asks `.answer`,
  `Play.ran` asks `.runs`, the renamed hold asks `.is`. The adversarial reviewer found three gaps in
  the first build (a captured identity function, a chain of ten lambdas cut by the depth, a result
  source `outside` read as unknown); each is fixed and has a program.
- A call of the frame's own `where` evidence was read as code that only reads its operands, so a
  lambda over `k` handed to it was never judged: the functions a run of the operand reaches are now
  `lost`, as `k` itself is when it is the operand.
- #3009 reopened (blind round IH): a park's `after` scanned every draft and every parameter for each
  run kind of its `pre`; one table per body now. ReleaseFast, 600 runs 2.2–3.1 s → 0.06 s, 900 runs
  11.8 s → 0.07 s; `test-perf` green, ratio 1.24. The moments' work is charged to the budget, so IJ's
  220 cells × 220 functions reaches the limit in 0.25 s instead of 2.3 s.
- #3015 (blind round IH): not fixed. Dropping the `after` writes only where a real renewal names them
  did not change the verdict; the call's own write demand is made and accepted. Reverted; findings
  on the issue.

**What I learned**

- "Is this value the frame's own function" has readings whose safe sides are opposite: following a
  closure is pessimistic for `.answer` and `.runs` and permissive for the renamed hold. One helper
  with the reading named at each call site keeps them apart.
- A cut-short walk is not unknown code: it is known code that can reach every function of the
  frame, so its fallback must name all of them, not only the `lost` ones.
- `perf` and `gdb -p` are blocked on this machine. `gdb` as the parent, with
  `set startup-with-shell off`, and a SIGINT sent to the child from outside, gives stack samples of
  a slow `check`; two samples found the quartic loop.
