## 2026-12-31 03:20 CET — applied evidence gets the contract it earns

**What I did.** Closed #3437. The ownership checker read every method of a function type with no
parameters (an applied function under a `where`, or a constant such as `pub eq = keeper`) as code
with no contract when it was handed as evidence, so a pure applied `eq` behind `[ Box 1 ] == [ Box
1 ]`, `List.member` or a generic `same` was refused. `Check.edgeEffect` now reads such a
declaration's `Contract.answers`, the known codes its body can answer (each one's captures hold no
cell), and joins what their contracts say a call does (`answersEffect`). Kernel §6 rule 11 is
amended (2026-12-31). Fixtures: `run/AppliedMethodEvidence` (master refuses four uses; accepted,
and right under `--sanitize-lists`) and its live twin `run/AppliedMethodEvidenceLive` (an answer
that pushes onto its parameter; refused before and after, now by the writes fact).
`emit/dom/AppliedReadEvidence` moved back to `emit/`, byte for byte the same golden, and left the
port ledger.

**What I learned.** The call paths have the same gap: a direct call, a method call and an operator
of an applied method read it as unknown code, so their operands escape and a later push is refused
(#3442, opened). An applied body whose answer writes its parameter is refused in its own module
already ("a function that writes its parameter goes where the checker does not follow it"), so a
live twin of this rule is refused twice. A lambda that captures a list the body made is not in
`answers`, so it stays unknown code and refused as evidence: conservative, and unchanged.

Two tests moved with the rule. `check/bad/inline/HostingEvidenceBoundToValue` was kept by #3341
only for its one refusal left, `pub go = hostGo` as evidence with no fact; `go` now names its
answer, and `go h = hostGo h` was already accepted, so it is deleted as #3341 deleted the twins
whose hazard went. `runtime-calls-faults/constant-method.live` stays refused, now at the derived
comparison that runs `keeper`'s contract (it writes the cell both operands hold), not at the push
after it. The reviewer's 512 applied and constant variants of `evidence.mjs` found no program that
the branch accepts and the lambda-bodied original refuses, and none that traps.
