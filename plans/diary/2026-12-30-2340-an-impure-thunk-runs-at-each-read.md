## 2026-12-30 23:40 CET — an impure thunk runs at each read

**What I did.** Closed #3415 by the manager's decision: a value with a `where` clause and no
parameters keeps its value per evidence only when its evaluation is pure and makes nothing. The
checker decides it (`Dispatch.DeclInfo.memo`: `at_read`, not `expansive`, a `pure` evaluation
level, and no read of another value that takes evidence), the dispatch sidecar carries it in a decl
row's byte 11 (format 17), and `Lower.memoArrow` emits the two `let`s only then. Any other thunk
runs its body at each read, and any other applied function at each call. `run/ThunkCellPerType`
(the issue's program plus an imported thunk) prints `0` and an empty line twice in dev and release;
master printed `1` and `0`. Four goldens moved on purpose: `ThunkCellPerEvidence` (0 0 0),
`AppliedReadRunsEvidence` (1 2), `EvidenceFunctionBodyPerCall` (three `table (where)` lines), and
`EvidenceThunkOncePerEvidence`, renamed `EvidenceThunkImpurePerRead` (five log lines).
`emit/ThunkMemoPureOnly` pins both shapes. Spec: `language.md` §6's table, spike A.85,
`backend.md` §4's evidence row, the effects proposal §14.3 rules 1 and 3, checker-v2 §8.4's
parenthesis; the skill's *Values with a `where` clause*.

**What I learned.** `Generalize.isValue` counts `Debug.log` as transparent, so "makes nothing"
alone keeps a logging thunk's memo; the level check is what drops it. A reference to another
thunk is a value by that syntax too, so the memo also needs "reads no evidence value", or
`again = fresh` would share `fresh`'s cell through its own memo. For an applied function the flat
calling convention means "each read" is "each call": `EvidenceFunctionBodyPerCall` is back to its
2026-09-24 count, which the owner may want to look at.
