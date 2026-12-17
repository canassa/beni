## 2026-12-10 23:43 CET — own3: the bound of what a walk holds, in bytes

Worker `own3-speed`, issue #2847, PR #2852, by the owner's answer to own3-speed-q13: "Keep the separate
counter, but bound it by bytes held (the sizes of what a walk keeps), with one fixed limit around 256 MB
per walk, refused loudly as a limit. […] No change of units moves it."

**What I did**

- Measured before I wrote a line: the bytes of each store of a walk, on the review's programs and on
  the real root with the largest walk. Two facts decided the design. The element size of two stores
  differs between the safe and the fast compiler, so the count uses a fixed table of sizes. And the
  process holds 3.5 to 5 times the counted bytes, because the arena of a walk keeps each old buffer
  of a list that grew (issue #2855).
- Built the bound: 2^28 bytes for the walk of one declaration, the bytes counted where they are
  made, a test at each 2^16 new bytes and at the walk's end. The count never gets smaller, so the
  test at the end decides the verdict and the other tests only stop a walk early.
- One adversarial reviewer, two passes. First pass: the new safe check stopped the compiler on a
  correct program (the list of what readers hold is trimmed by the read that makes it), and the two
  columns of a frame's instructions were not in the count (a made-up program kept 1.9 GB and was
  judged). Second pass: the cost that I had "fixed" was still there.
- The review head moved five times in one day, and Cesar merged three of my PRs. Each open branch
  got the head merged in (no force push), with both sides of each conflict kept.
- Rex restarted in the evening and the session went on with another model. The reviewer had hit a
  rate limit in its third pass; a new reviewer finished that pass from the first one's draft and
  tools, and found one more undercount: the lists behind a function's draft (90 MB for one
  program). The gates of the head had finished before the restart, so I did not run them again.

**What I learned**

- I fixed a cost by a cause that I had not measured. A profile by function said `listOf`; I
  guessed "a value for each entry" and counted plain values in batches. The reviewer read the
  loop: the counter was called with 0 bytes for each entry of a new root. A count by function is
  not a cause; read the lines of the function before the fix, and measure the fix before it is
  called a fix.
- A safe check that tests each store (not the total) found a store that shrinks, in the
  reviewer's hands, on a correct program. A check that can stop the gates' compiler needs a hunt
  for false alarms before it is pushed: the dumps of all roots were not enough, 100 000 sweep
  programs with the test at each source found it.
- A table of sizes with the length of the list of stores as its length does not compile when a
  store is added. That happened in the same afternoon (the review head got four new stores): the
  build stopped, the size test named the one wrong number.
- Three tests with a 10 s time limit failed in nine runs of the gates and of CI today. I measured
  the program of one of them at the same count of instructions on each compiler: it is load. A
  run of the gates with one build step at a time passed each time.
- When the base moves each hour, a merge of the base into a branch with no conflict buys
  nothing: CI tests the merge with the base. I merged only where there was a conflict or where my
  own code did not compile with the new base.
- "Count what a walk keeps" is not done when the stores of a frame are counted: lists hang behind
  elements (an answer's atoms, a draft's sources, the columns of a frame). Each review pass found
  one more. A walk over the frame's fields, with the size of each list behind them, at the end of a
  walk in a debug build, would find them in one run; that is the tool to make first next time.
