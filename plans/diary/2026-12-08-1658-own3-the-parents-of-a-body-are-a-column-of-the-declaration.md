## 2026-12-08 16:58 CET — own3: the parents of a body are a column of the declaration (#2769)

**What I did**

- #2769 has what stayed of #2762, from the adversarial review of PR #2768. Two costs of the base
  that nothing counts.
- The column of the parents of a body's instructions was as long as the module's instructions, and
  each frame that asked made and filled one: a read that is read first, a captured field path, a
  constant that is read once, markup in an arm. The column is now as long as the declaration's own
  instructions and starts at its first instruction (`col_lo`, `parentOf`). An operand outside it
  makes it grow. 1 500 declarations with two rows each in a module of a million instructions: 4.05 s
  to 0.57 s on the gates' compiler. One declaration with 400 lambdas: 337 MB to 93 MB.
- The test that a local is bound where an update runs, for a field path that a closure captures,
  copied the operands of the block for each such path. It reads two places from the column of
  #2762. 8 000 closures: 141 ms to 74 ms on ReleaseFast.
- A new test reaches the branch of a local holder in `boundBefore`, which no test of the gates
  reached. Two timing scenarios hold the two ratios (2.89 and 2.90 before, 2.12 and 2.34 now).

**What I learned**

- **A review of one fix is a map of the next one.** I did not look for these costs. The reviewer of
  #2768 measured programs that I did not write (many small declarations, no row at all) and named
  the function. The follow-up issue was its report with numbers.
- **A column that grows is an exact stand-in for a column of the whole.** The old code gave each
  operand an entry because the column had an entry for each instruction of the module. A column of
  the declaration alone would lose an operand outside it, and "no such operand exists" is a claim
  that I can test and not prove. So the column grows for it, with nothing counted, as the fill
  counted nothing. A panic put in the growth passes the black-box suite and the dumps of all roots:
  no program makes it grow today.
- **A branch that no test reaches cannot be changed with evidence.** `boundBefore` had the same
  copy as `runsBefore`, and I left it in #2768 because a panic in it passed every test. The
  fixture came first here, and the change after it.
- **The same question in the same words has the same answer.** The readers of the column said
  `x >= len or parents[x] == none` in nine places. One function says it now, and the nine places
  could not drift apart when the column changed its start.
