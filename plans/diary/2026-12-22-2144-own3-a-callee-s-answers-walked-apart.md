## 2026-12-22 21:44 CET — own3: a callee's answers, walked apart

**What I did**

- Wrote kernel §6 rule 7's *A callee's answers* first (#3084): a declaration that answers a
  `Result` or a `Maybe`, and is no `case` on a parameter, publishes two arms, one per
  constructor, each the contract of a walk of the runs that answer it. The walk prunes the
  body's tail: an arm of a `case` that cannot answer the constructor, and the bindings of a
  `let` after its last `?` where the `let`'s answer cannot. In the failure's walk, the call
  that the last `?` tests is applied by its failure arm alone. Block version 11.
- The caller's own `case` now reads the constructor facts that a call applied by its arms
  leaves on its answer: each arm of the `case` is entered inside the call's arm of the
  constructors it can match, or, where one arm has no single such arm, none is. Before, only a
  later call read them.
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
- Nesting only some arms of a `case` inside a call's arm is a regression, not a gain: two arms
  of one `case` are apart only as siblings (`compatible`), so an arm left outside reads as on
  one run with one nested inside. The adversarial reviewer found it; it is all arms or none now.
- `rules_test` refuses a hash map keyed by an instruction id: the tail's answers are a column.
- After merging #3090 (`tryFailure`), safe361's `armTry.dead` and `armHead.dead` and finUse's
  p3 v1 all build under the enforcing build and are SAME. On GitHub's runners, fix343's 34 560
  programs keep their verdicts, and `answer-arms.mjs` goes from 216 refused to 80 SAME, 0
  faults, every live body refused. ReleaseSafe and ReleaseFast agree. The gaps left are #3098.
- Arms cost a caller two applications of a contract. Published wherever they differed at
  all (the answers always do), they pushed `browser/gpu/Batches` past its budget: `Gpu`'s
  `Make.batchIn` walks the batch body at its instance. They are published now only where an
  arm lacks a write, escape or mark that the union has, which is the only case they help.
