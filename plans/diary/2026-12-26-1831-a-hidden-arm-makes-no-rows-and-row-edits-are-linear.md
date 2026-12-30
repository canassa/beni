## 2026-12-26 18:31 CET — a hidden arm makes no rows, and row edits are linear

**What I did.** Fixed the two `browser-inline` faults blind round S lane A found (#3235, #3236).

- **#3235.** The rows of a `For` in a hidden eager arm ran: a row's `Debug.log` logged, a
  `Debug.todo` threw at load, and a call that does not end for the hidden state hung the page, in
  release too. The guard of an eager arm (`guardGroups`) asks whether each write's values are proven
  pure and total, and a `For`'s write showed only its own values: its list, key and captures. What
  its rows evaluate was never asked. Now a `For` in an arm whose rows are not proven pure and total
  (`rowsEager`: a row of markup written in place, every value of its root and its writes pure and
  total, no fallback, region or held markup, its own `For`s the same) makes the arm guarded, and the
  arm's preparation makes the rows in its selected block. That preparation used to refuse a `For`
  (class 1), so a key function or a `List.map` list in an arm now builds too. A safe build panics
  where such rows are written with no selection test (`checkRowsUnguarded`). `browser-inline.md`
  §8.2, amended. Four pages; on the base they hang, throw, log while hidden or are refused; on the
  head each is SAME against `browser-reference`, dev and release.
- **#3236.** `Emit.DirectLists` scanned every hole of the page for each `For` and each key. A page
  that shows a tree of pieces has thousands of holes (one per call path), so the build took 6 s to
  a minute. An index of each list's own holes, made once, makes it linear: `build-slow.live` 6.3 s
  → 0.40 s, the 548-line original 48-65 s → 0.72 s, and the scale series now grows linearly with
  the copies shown. A `test-perf` scenario over the page's modules (`tests/blackbox/perf/`).
- What is left of that page's time is the write-set pass itself, 0.24 s of 0.40 s: #3240.

**What I learned.**

- No profiler works on azathoth (perf_event_paranoid 2, ptrace_scope 1). `gdb -batch` that runs
  the program as its child and is interrupted from outside gives stacks; one sample pointed at
  `editsOf` at once.
- A copying oracle that compares console lines in order calls a page with a piece's statement and a
  fallback DIFF on the base too: those log after the rest of a pass on `browser-inline`. Keep such
  rows in a page of their own, so that the oracle judges what the fixture is about.
- fix392's `gen-fx` lived only on its deleted sweep branch.
