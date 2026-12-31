## 2026-12-31 09:17 CET — chains of 200 cases are judged

**What I did**

- #3298, after the owner's decision: n² is accepted for chains of `case`s on helpers that write,
  and the budget of a declaration is raised so that 200 lines are judged in about a second.
- I measured master at 64, 128, 200 and 400 lines of the five forms. 200 lines of a `Result` cost
  106.2 million units and held 208 MB. At 2²⁵ units each form was a limit from about 110 lines.
- Two cost cuts, each with a safe-build cross-check. A demand reads the escapes at its write's
  roots and entries, not every escape of the frame (−3.0 M units alone). The test that a value's parts
  are apart is kept for the frame (−7.0 M units). Together: 106.2 M → 98.8 M. Kernel §8 names both.
- `max_walk_steps` is 2²⁷ now. `module_cap` stays 2²⁷, because the moduleCap program of #3417
  must still reach it within its bound. A `test-perf` scenario judges 200 lines of each form.

**What I learned**

- `held_limit` binds before the new budget: the walk holds about n² atoms, 208 MB at 200 lines,
  so the limit is reached at about 225 lines. I did not raise it.
- A mark walk that follows segments saved nothing on these chains. The parts of their runs are
  `kept` of `cat` of `map`, and no segment in that tree has an owner entry that is marked. I
  dropped that cut.
- The review found that the index could cost more than the scan in a frame with few escapes. That
  moved the budget point of `WideFieldConditions`, a declaration that stops at a limit. Now a
  demand scans where the scan costs no more, and the golden is master's again.
- The machine was very loaded (load 30 to 117), so the times are noisy. The units are exact.
