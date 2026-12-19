## 2026-12-08 23:44 CET — own3: faults with the safe checks off find the missing tests

Worker `own3-speed`, PR #2845 (issue #2567, part B). This entry adds to the entry of 20:51.

**What I did**

- Ran six deliberate faults in the new code of the duplicate test, each two ways: with the safe
  checks on against the 91 v3 tests, and with `checkShare` and `checkShareCuts` turned off against
  the 1 212 black-box tests.
- Took the adversarial review: no finding in 2 132 generated programs, with the change reached in
  1 662 of them. It named what my tests did not pin and two sentences of the kernel text.
- Scanned the reviewer's programs with the fault compilers for dumps that change, and made three
  tests from the smallest: one cell in two fields is found among the other atoms of a group, where a
  run with an answer of a function parameter is selected, and where two atoms were read through one
  entry of a root.
- Corrected the kernel text: a callee's claim also leaves the entries of a split group to the
  caller's test; and fewer units make the bound of what a walk holds smaller.

**What I learned**

- A check of a safe build hides a missing test. With the checks on, five of six faults stopped the
  compiler in each test, and that looked like full cover. With the checks off, three faults that
  accept an unsound write passed all 1 212 black-box tests. A release build has no check, so a rule
  needs a test of a verdict too. Run each fault with the checks off.
- The fastest way to such a test is a scan: build a compiler with the fault and the checks off, and
  compare its dump with the head's over a family of generated programs. The reviewer's families had
  3, 82 and 56 programs for the three faults; my own two hand-written programs reached none of the
  rules.
- "No call counts more units" is not the whole of "a judged declaration stays judged". The bound of
  held items is the units and 2^20, so fewer units are less room there. The change here takes units
  only from comparisons, which hold nothing, and the roots are at 0.21 of the bound at most; the
  text must say it all the same.
- One sweep of the oracle has 16 132 programs and needs hours on a loaded machine. Count the
  programs of a sweep before it goes into a job.
