## 2026-12-04 01:46 CET — own3: the rows of reads that are read first are placed by lookups (#2762)

**What I did**

- The adversarial review of PR #2754 found a defect of the base: a declaration with many later reads
  that the lowering reads first (kernel §11 item 10) took time that is square in their number, with
  64 units counted for each. 100 record updates and 2 000 reads of the written field, 200 000 rows,
  were judged in 2.7 s on ReleaseFast and 109 s on the gates' compiler. The owner's answer
  (`own3-speed-q7`): fix it first, as a PR of its own.
- An instruction profile (callgrind; `perf record` is not allowed on this host) named the cause:
  87 % of the safe compiler's instructions on 30 000 rows were the scan of the list of all rows in
  `hoistsApart`, and `runsBefore` copied the operands of the whole block for each row (17 % of the
  fast compiler's instructions at 60 000 rows).
- The fix: a column of marks over the instructions of the rows' reads answers whether a read is among
  them, and `ensureParents` makes a second column, the first place of each instruction among its
  parent's operands, which `runsBefore` reads. The loops and their units stay, so no dump moves.
- A test with a compiler guard of 10 s (80 000 rows: 19.8 s before, 0.8 s now on the gates'
  compiler), and a timing scenario for the ratio of 1 000 to 2 000 reads (3.9 before, 1.7 now).

**What I learned**

- **Profile before the fix, also when the cause looks plain.** The reading said "two scans". The
  profile said which one is 87 % and which is 3 %, and that nothing else is in the way. It also
  explained why the safe compiler was 40 times slower here and not the usual 7: its scan is not
  vectorised.
- **A hash map by a dense id fails a rule test** (`fast-compiler.md` §5 rule 5, `src/rules_test.zig`).
  My first version had three, keyed by instruction number. The gates failed on that one test after
  I had queued two hours of evidence behind them. I run the unit tests alone before a long job now.
- **A column made for each declaration must be sized by what the declaration uses.** A bit set as
  long as the module's instructions for each declaration with rows is square in the module. The
  marks span from the lowest read of the rows to the highest.
- **"First place" is kept by construction.** The scan took the first place of an operand that is
  two times below one parent. The column is written in the same visit that writes the parent, and
  only when the parent changes, so it always has the first place below the parent that `parents`
  names. A safe build finds the first 64 answers of a frame again by the scan.
- **A cheaper pair can move a defect that it does not have.** PR #2754 made the pairs that do not
  reach cheaper. More rows then fitted a budget, and the square work of the rows, which the base
  had already, grew with them. A change of a price needs a look at every piece of work that the
  price was the only bound of.
- Not changed: `boundBefore` copies a block's operands too, for a captured field path. A panic put
  in that branch passes the whole black-box suite, so no fixture reaches it, and a change there
  would have no test. I left it as it is and name it in the PR.
