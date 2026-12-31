## 2026-12-31 03:03 CET — a condition read before the arm is no sibling

**What I did.** Fixed #3430: on `browser-inline`, a writer in an `if`'s or `case`'s arm was
refused when the condition or scrutinee read the receiver (`if Dict.size d > 1 then
{Dict.size (d.insert "k" 1)} else …`). `siblingsReadEagerly` walked every operand of the branch
but the arm, the scrutinee with them. A hole evaluates the scrutinee once, before it chooses the
arm (the emitted code keeps the arm's index and each `when` reads it), so its reads come before
the arm's writes. Kernel §6 rule 12 amended; fixtures `browser/inline/CondReadsReceiver` and
its live twin. A 420-page generator (conditions over a `Dict`, a `List`, a `Set`; writes by
name and by dot-call; nested in an outer `if`) under `run.mjs --mode=both`: every dead page
SAME, every live page REFUSED.

**What I learned.** The lowering's emitted code is the quickest proof of an evaluation-order
claim: the scrutinee is one `const` before the arm's `if ($selected…)`.
