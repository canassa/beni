## 2026-12-31 01:25 CET — an applied function runs once per read

**What I did**

- #3429, by the manager's decision: an applied function (no parameters, a `where`
  clause, a function type and a body that is no `lambda`) whose read can be seen now
  runs its body once per read. `f = nextId` called twice counts 1 and 2 again, and
  `List.map xs lookup` builds the table once.
- A fourth convention, `Convention.read`: defined `($m…) => { …; return body; }` as a
  thunk is, read `h(ev…)`, called `h(ev…)(args…)`. Method calls, return-type dispatch
  and derived bodies read it first (`Lower.termCallee`), and evidence that names it is
  `(p…) => h(ev…)(p…)`.
- The checker decides "can be seen" (`Module.zig`'s `freshReads`): not pure, calls a
  method, may make something, or reads a value that is fresh. The interface carries it
  as `fresh_read` (format 27), the dispatch table as the convention (format 18).
- The effect join of a read is in the read's ambient for an applied function too; the
  read's function type no longer gets the body. `check/bad/AppliedReadInPureCallback`
  keeps `t1` and drops `t2` and `t3`; `run/ThunkReadHandsMethodsOn`'s fourth case now
  reads outside the pure function and calls inside it.
- Specs amended, dated 2026-12-31: `language.md` §6's table, `static-dispatch-spike.md`
  A.85, `backend.md` §4's row, `checker-v2.md` §12.5, `transparent-effects-proposal.md`
  §14.3 rule 1. Skill: *Values with a `where` clause*.

**What I learned**

- The memo test alone could not pick the convention: `h = maxOf` reads a value that
  takes evidence, so it is never kept, but its read cannot be seen. A second bit
  (`fresh`) is the one an importer needs; a flat applied value keeps its bytes.
- A non-pure applied `eq` is a real shape (`eq = (log; λx y → …)`), so the flat call
  sites that assert `Convention.call == .flat` meet a `read` value; they read it first.
- The ownership checker refuses any applied method handed as evidence ("a function with
  no contract is handed as evidence"), pure or not, so the evidence path is pinned in
  `emit/dom/`, where no checker runs.
- The adversarial review found that a read now joined into a helper's body made
  `g = (h = helper ⊤; λx → h x)` newly `impure_polymorphic_value`. That rule's premise
  ("computed once, at load") is false for an applied function, which is evaluated at
  each read, so applied functions are exempt now (checker-v2.md §8.4, amended); thunks
  keep the rule.
- It also found an older hole, #3438: a method call, an operator, a derived `eq` or
  evidence of an applied method runs its body with no effect charged, so a program can
  crash in a pure callback and the release build can drop a call. The lowering here
  reads and calls at each such call; the effect join is the issue's.
