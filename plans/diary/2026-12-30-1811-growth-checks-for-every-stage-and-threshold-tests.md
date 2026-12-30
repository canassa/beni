## 2026-12-30 18:11 CET — growth checks for every stage, and threshold tests

**What I did.** Lane scale450, #3402. `perf_test.zig` has one growth scenario per stage
(lexer, parser, BIR lowering, type checker, exhaustiveness, ownership, emission, release
optimiser, formatter), each over several input shapes at n and 8n. The work is retired
instructions less a run on a one-declaration module, and, for emission and the release
optimiser, less the command that runs the stages before them. A linear stage must stay at
or under 9.5. A stage that is superlinear today has today's ratio plus about a tenth as its
ceiling, and names its issue. A negative control (an input of n² elements) must be red
through the same gate: 60 and 45. `threshold_test.zig` and corpus fixtures pin
`--pattern-budget` (527 refused, 528 and 529 pass), the `--release` chain of #2757 (226 `if`s
build, 227 are `nesting_too_deep`), the summary-size attribute's bounds, the ownership
evaluation depth (1 023 calls walked, 1 024 a limit) and the kept list of #3357 (in the
whole file none at 3 lines, one at 4, three at 5; the same verdicts).

**What I learned.** Six stages grow faster than their input, four of them new: one `case`
over n constructors in exhaustiveness (#3403) and in emission (#3408); `--release` over many
plain declarations (#3404, about quadratic); one push of a wide record in the ownership
check (#3405, a limit at 654 `Int` fields). The known ones are #3320, #3169 and #3298.
The count includes the test reading the child's output, so an output that is itself
superlinear is not a stage's growth: the AST dump and the formatter both indent deep
nesting by its depth (the formatter's deep shape read 9.25, then overflowed the test's
pipe at 8 copies), so the parser's deep shape is
judged through `--stage=bir`. The kept list changes no verdict (checked with
`root_walked` = 100 in a local build), but the arms chain is refused from 4 lines on where 3
are accepted, a false alarm (#3406). checker.md's figures for PatternNestOk were 511 levels
and 529 steps; they are 512 and 528 (#3407, corrected here).
