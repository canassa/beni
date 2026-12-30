## 2026-12-30 15:02 CET — A cell's word cannot vouch for a list answer

**What I did**

- The second adversarial review of #3379 found a hole in my first fix for worded wrappers of
  `Ref.update`: skipping the false-word check for every `cellupdate` word let a body store
  `f`'s answer and then push onto the contents, writing in place what a caller's `lent` loan
  held. The check is skipped now only where the answer holds nothing a write edits.
  `run/WordedCellUpdateWritesAnswer` pins it; `WordedRowParksTrue`'s `updatesLater` lost its
  words.
- Ran the GitHub sweep on the branch and on master for the corpus: the same fault verdicts, one
  for one. The sweep harness now counts `stored_still_used` and `impure_callback` as refusals.

**What I learned**

- The words `cellupdate stored` say where the answer goes, not what the body does to it after:
  a word that skips a check must say everything the check protected.
- A false alarm fix that relaxes a comparison needs its own adversarial pass; the first one was
  run before the fix existed.
