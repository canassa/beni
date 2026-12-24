## 2026-12-24 20:16 CET — A worded walk states every fact of a function

**What I did**

- A code reader found that a platform row with true words, whose beni body reaches no
  JavaScript, let its caller write in place what a function parameter answered:
  `grow ys g = List.length (List.push (g ⊤) …)`. The walk marked the answer `ans_own`, but a
  caller reads the words, and the comparison never read that fact. A blind round found the
  same cause with a `many` function and a top-level constant.
- `Check.falseWord` now compares, in a body that reaches no JavaScript, every fact of a
  function parameter that a caller reads: `ans_own`, `within`, `kept_out`, `runs_on`,
  `defect`, `forks`, `starts`, `before`, and `once` through a new `Fn.runs_once` (the walk
  runs the function at most once per call). It also compares the functions held below a
  parameter and the body's fiber facts.
- A worded row whose own body reaches no JavaScript is no longer unseen code to the rows
  that call it, so those rows are compared too (#3160).
- An adversarial reviewer found that an `entry` row skipped the whole comparison. Now only
  its record is skipped.
- Kernel §6 rule 10, *Below*, has a dated amendment. The skill's words page lists the new
  refusals. Five corpus fixtures cover it.

**What I learned**

- A fact that the words cannot state is still a fact that a caller reads. The words' value
  of each fact is the optimistic one, so each fact has to be compared or made pessimistic.
- `moments` cannot be compared: rows have no other moment (§13 item 11), and comparing them
  refused `List.sortWith` and `Ref.update`.
- Whether a platform's `taken` is compared is still the owner's decision.
