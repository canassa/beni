## 2026-12-03 22:08 CET — the chain change after its review

**What I did**

- Opened pull request #2761 for issue #2744 (the entry of 21:19 today).
  CI was green on each job. The first review pass found no issue, so I
  asked for a second pass on four places of `Lower.zig`. It found no defect.
- Answered its notes. The reuse plan of a development build and the rule
  *A function called once is written where it is called* are never in one
  build, so `keepLeftCalls` cannot meet a declaration that the plan took.
  The document did not name the caller of a link whose part is dropped (a
  declaration defined with parameters or as a lambda). It does now.
- Ran `zig build gates -Dllvm -j1`, because the change adds a check that
  only a safety build runs: exit 0, 26 minutes. CI does not run it.
- Checked the second shape of the issue's comment, one function with many
  `case` expressions. Five shapes that I wrote from its text are linear on
  `origin/master` (0.05 to 0.13 s at 2 000). I filed it as #2760 with those
  numbers, because I do not have the program.
- Compared two more sets of `--release` builds, old compiler against new:
  the 22 projects under `workers/` and `bench/corpus`. The bytes are the
  same, and their bodies written in place are at most 3 deep.
- Adds to the entry of 21:19: the times of the issue (0.24 s, 11.3 s, more
  than 75 s) fit the chain `f{i} x = f{i-1} x + 1` with a safety build of
  the compiler, which is 4 to 10 times slower than ReleaseFast.

**What I learned**

- A fixture for a path that is rarely taken can stop taking it and stay
  green. After the rebase I built `run/InlineOnceChainKept` again and read
  its JavaScript, to see that the chain was still cut. Its expected file
  only holds what the program prints.
- A report with times and no program is not a reproduction. I timed five
  guesses before I split it out; one line of the original program has more
  value than all of them.
- The gates with LLVM safety compilers fit in the shared runner's memory
  with `-j1`: one LLVM compile at a time.
