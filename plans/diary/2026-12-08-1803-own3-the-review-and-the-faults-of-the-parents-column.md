## 2026-12-08 18:03 CET — own3: the review and the faults of the parents column

Worker `own3-speed`, PR #2842 (issue #2769). This entry adds to the entry of 16:58.

**What I did**

- Merged the review branch after PR #2768 landed in it. The tree stayed byte-equal to the tree that
  passed the gates, so I did not run the evidence again.
- Ran the deliberate faults. A panic where the columns grow passes the 1 206 black-box tests, and the
  dumps of the 3 046 ownership roots are byte-equal with it: no program reaches the growth. Only the
  new test reaches the branch of a local holder in `boundBefore`. The two places compared the other
  way fail the new test, and the safe check stops the compiler. With a parent read one entry too
  far, the compiler does not end in 10 s or passes 3 GB on each of the 8 `run/Hoist*` fixtures, and
  82 `ownership/` fixtures, which do not ask for the parents, give the same dump.
- Took the adversarial review. It found no difference in 3 294 programs and 3 318 pairs of corpus
  builds. It forced the growth of the columns with a debugger (35 561 growths, each dump equal).
  It found one cost that this change does not touch: the frame of a closure makes its own two
  columns, as long as its declaration. That is issue #2843, and the kernel text names it now.

**What I learned**

- A deliberate fault can make the compiler take all the memory of the job. With the fault of the
  parent, the kernel stopped the whole job at 10 GB two times, and each time the file of the worktree
  stayed changed. A fault run needs a memory bound for each compiler run
  (`ulimit -v`) and a time bound, and the script must put the file back before it runs the compiler.
- BIR promises that each operand of an instruction is in the range of its declaration (`Bir.zig`),
  so the growth of the columns is a guard that no program reaches. A debugger that empties the
  columns after they are made is a cheap way to run such a guard on real programs.
- A merge of the base that leaves the tree byte-equal needs no new evidence: compare the tree
  hashes before and after, and say so in the pull request.
