## 2026-12-30 07:44 CET — a reader of segments visits the history every line

**What I did.** Lane meas444, slice 8 of `plans/shared-runs-readers.md` (#3351, Part of #3298).
On master `4b45c78289` (slice 7 landed), I built plan428's profile build again (no budget, units by
scope) and added a counting reader, which no verdict reads. For each reading of the keep functions
of `applyAt`, the operand tests, the write set and the later-read test, it walks the run's segments
with the residuals of kernel §8.1 item 5 as amended, and counts the `(segment, residual)` pairs it
visits and the memo hits. It also kept the return address of each `charge` and `tick` that a caller
counts outside the named functions, to account for the callers' own 20.3 M. The units of every form
are the profile build's, so the counting reader changed nothing it measured. The branch is
`meas-segment-reader-visits` (not for merge). The plan and kernel §8.1 have the tables.

**What I learned.**

- No reading stops at the previous line's segment. On the Result forms the later-read test visits
  142, 283 and 441 segments a reading at 64, 128 and 200 lines; memos answer about one visit a line.
- Slice 7's `part`s cut the `kept` segments that hold the history, and a test of a holder cannot
  read through a part of a `kept` run (it leaves out the first atom), so the history is read flat
  there: 22 times the flat reading's atoms for the later-read test at 200 lines.
- The keep functions read the flat run every time: half the `kept` segments they reach are under
  a via fill, and the others hold a `part` of a `kept` segment. (A keep function is not in rule C,
  so §8.1 sends it to the flat run anyway; the counting reader was more generous.)
- A write has one or two later reads that the floors leave, so a memo keyed by the query has
  almost nothing to answer. Even read past the rules, the segments cost 3 to 6 visits for each atom.
- The callers' own work is mostly passes over the history outside named functions (duplicate
  tests 5.6 M, mark walks 5.0 M, the write's index 1.9 M) and pairs that kernel §8 counts a unit
  each (writes and escapes 3.4 M). The mark walks keep a mark for the frame, the one reader whose
  memo needs no query; on segments they would follow the segments (not measured).
- A first build panicked in core's check: a piece of a scratch list from another frame named a
  segment past the end of `rsegs`. Pieces now carry their frame and are bounded.
- A Debug build's profile counted 19 M units at 64 lines, ReleaseFast 11 M (the profile adds
  every `charge`, the safe builds' checks too, probably): unit counts come from ReleaseFast only.
  And `compatible` counts its climbs through a `*const Frame`, so the reader's own questions must
  be muted.
