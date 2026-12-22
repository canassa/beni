## 2026-12-22 21:44 CET — own3: a callee's answers, walked apart

**What I did**

- Wrote kernel §6 rule 7's *A callee's answers* first (#3084): a declaration that answers a
  `Result` or a `Maybe`, and is no `case` on a parameter, publishes two arms, one per
  constructor, each the contract of a walk of the runs that answer it. The walk prunes the
  body's tail: an arm of a `case` that cannot answer the constructor, and the bindings of a
  `let` after its last `?` where the `let`'s answer cannot. In the failure's walk, the call
  that the last `?` tests is applied by its failure arm alone. Block version 11.
- The caller's own `case` now reads the constructor facts that a call applied by its arms
  leaves on its answer: an arm whose pattern is a constructor's is entered inside the call's
  arm of that constructor. Before, only a later call read them.
- Four run fixtures (`AnswerArmsTry`, `AnswerArmsHead` and their live twins) and a
  generator, `bench/ownership-sweeps/answer-arms.mjs` (216 programs, live and dead bodies ×
  six callers).

**What I learned**

- The first build overflowed the stack on `run/WideArithmetic` (a 4095-term chain): the new
  locals in `eval` and `caseOf` made each level's frame larger. The new work is in `noinline`
  helpers now, and the dumps match the old compiler there.
- The ownership roots move by nothing: no real program wrote on the success path of such a
  helper and read on the failure path. The gain is in user programs: finUse's p3 v1
  (`Heap.pop`) builds and runs the same on all five legs, and p2 v1's `apply` site is gone;
  p2 still has its `Dict` key sites (class G) and a `foldl` supply refusal.
- `armTry.dead` as safe361 wrote it stays refused, at `List.foldl`'s supply and not at
  `apply`: a fold whose callback answers what `step` answers. That is another gap.
