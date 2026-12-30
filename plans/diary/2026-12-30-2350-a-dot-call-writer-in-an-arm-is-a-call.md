## 2026-12-30 23:50 CET — a dot-call writer in an arm is a call

**What I did.** Closed #3386. `Enforce.notTotalCalls` listed `call` instructions alone, and
`Frame.siblingsReadEagerly` skipped only a non-total `call`, so on browser-inline a writer by
dot-call (`d.insert "b" 2`, `xs.push 2`) in a branch arm counted as an eager read of its receiver
and was refused where the same writer by name was accepted. Now a `method_call` is in the list
exactly when the lowering's own answer says its callee is not pure and total: `methodCallTotal`
moved from `Lower.zig` to `Dispatch.zig` (with `coreTotal`), and both the lowering's evaluation
order and the ownership checker read that one function. Fixture `browser/inline/DotCallWriterInArm`
(`Dict`, `Set` and `List` dot-call writers in both arms, and a plain `Set.insert` beside them),
refused on master at all six writes, accepted and run sanitised now. Kernel §6 rule 12 has a dated
amendment.

**What I learned.** The soundness of *A hole evaluated once* rests on the checker's list being a
subset of what the lowering never evaluates eagerly; sharing the predicate is what keeps that
true, where a second copy in `src/own/` could drift. A local twin sweep of 120 generated pages
(all writers by dot-call, then all by name) gave the same verdicts line for line on the branch;
master refused every dot-call page.
