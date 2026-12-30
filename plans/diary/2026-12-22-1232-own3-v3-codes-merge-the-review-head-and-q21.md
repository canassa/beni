## 2026-12-22 12:32 UTC — own3: v3's codes merge the review head, and q21 is answered

**What I did**

- Cesar answered q21 (A): v3's later reads keep v1's `list_still_used`/`record_still_used`. #3019 already maps the causes `later_use` and `captured` to them, so no code changed.
- The review head moved to `c54e78b7ac`. Four `-refuses` files conflicted, and 16 more came new or changed from the review head with the old code. I took the review head's lines and gave them the codes from the checker's output (`fixrefuses.py` on the gate log): 122 lines, positions and ops the same. The v3 dumps of 3 491 roots are byte-equal to the base's.
- CI on #3019 and the local gates each had one 10 s test pass its guard. I timed both programs on the base and on both PRs, three rounds alternated: the times are the same. Issue #3064 records the base's thin margin.
- #2853 (the kept read of #2850): after the same merge, no chain separates base and head any more. A probe compiler (scratch only) shows the step still fires and saves 3 to 5 % of the units of `loop`, but the base now charges more for each round, so the chain of 29 states is a limit on both. I asked Cesar (q22) whether #2853 stays as a speed step with no verdict test or closes.

**What I learned**

- A heavy-run job's shell may not have `bc`. Time a program with Python's `time.monotonic()` around `subprocess.run`.
- After a base moves, a "limit before, judged after" test can lose its separation entirely. Measure the units of the declaration with a probe before you look for a new size: here the probe showed that the step still works and the base's cost moved past it.
- The scratch folder of a worktree can disappear across a restart. Keep every result that matters in a commit, a PR comment or the report.
