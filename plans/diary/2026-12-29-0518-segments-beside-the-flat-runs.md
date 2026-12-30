## 2026-12-29 05:18 CET — Segments beside the flat runs

**What I did**

- Built slice 2 of shared-history runs (#3312, kernel §8.1). Each run of the ownership walk now has an
  immutable segment beside it: `flat`, `map` (through an interned context map), `cat` or `kept`.
  Version, derived and alias entries, record updates, pushes, call answers, joins and the three walk
  memos make segments. Every reader still reads the flat run.
- Making segments counts no units and no held bytes. It is off inside a check that counts no work and
  past the budget. The new stores are in `Frame.quiet_parts`.
- Safe builds flatten the first 64 segments of each kind in a frame. The flattening must equal the run
  atom for atom, with the same contexts, and the summary must say no more than a scan of the run. They
  also hash entry runs whose segment a later run reuses.
- Measured master `fbbecaa133` against the branch:
  - The five chain forms at 32 to 88 lines and the 152 programs under
    `bench/ownership-sweeps/*-faults` have the same units, exit codes and diagnostics.
  - A sweep of 79 874 programs (13 generators and the corpus, `run.mjs --mode=both` plus the oracle)
    has the same verdicts.
  - `test-perf` is red in the same scenarios on both (#3271 and #3320).
- When I removed the dead stamp from `tfApply` on purpose, the first safe build panicked while it
  packed `core/`.

**What I learned**

- A flattening check without a memo is exponential where the segments form a DAG.
  `bounded-walk-faults/record-dag` took more than 60 s until each shared part was flattened once and
  the parts below one check were bounded.
- In Perl, `s|…|…|` makes a `\|` in the pattern an alternation. It corrupted Frame.zig twice. Use
  another delimiter, or an editor.
- The shadow design keeps units the same by construction, but it costs time outside the budgets:
  about 20% on the chains at 88 lines (#3323). Slice 3 has to earn that back.
