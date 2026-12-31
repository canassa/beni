## 2026-12-31 18:13 CET — an integer literal is its double everywhere

**What I did.** #2763 and #3504. The decision tree compared an integer pattern by the double that its
spelling writes (#2752). The checker compared an `i128` and the write-set pass an `i64`. I moved
`IntKey` and its exact reader from `js/Decision.zig` to `bir/IntKey.zig`, and all three use it.
`9007199254740992` and `9007199254740993` are now one pattern for `check/Exhaustive.zig`, so the
second branch is `redundant_pattern`, also for spellings past 128 bits. `matchFacts` compares the
known literal and the pattern as doubles. The index symbol of a literal is its double too: before,
`Dict.insert` at `…993` left the hole that reads `…992` with the old value.
Fixtures: `check/bad/RedundantPatternIntDouble`, `browser/inline/IntPatternDouble` and
`browser/inline/DictKeyDouble`. Each fails on `c349388ca9`.

**What I learned.** The issue recorded the write-set half from reading only, with no page. The page took
ten lines, and it showed a wrong answer and not only a missing diagnostic: the button's write set was
empty, so its counter never moved. The same question, "are these two literals one value?", had a
third answer in `symMayCoincide`, which the issue did not name. When a comparison is wrong in two
places, look for each place that asks the question, not only for the two that are named.
