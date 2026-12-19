## 2026-12-08 11:53 CET — own3: a function in a value answers what it is handed

**What I did**

- Fixed #2837, a soundness hole of ownership v3. A function the frame holds as a parameter or a
  capture (`cb = λx a → a`), put into a value (`{ run = cb }`, a nested record, a tuple, a join with
  a held function, a generic record) and handed to a callee that runs it (`useRec r x a = (g =
  r.run; g x a)`), answered a fresh cell. The caller's `List.push` of the answer wrote in place the
  list it had handed in and read after. The `function-values` sweep's `recarg.{call1,call2,twice}
  .same.live` trapped. A function parameter kept in a value and called, run through a closure
  (`g = λx a → useG cb x a`, `useG f x a = (k = Just f; f x a)`), was the same hole by another
  route.
- When it came in: the `recarg` programs trap from 8573e3cf17 (2026-11-27, "read what functions in
  a value and answered closures answer", #2657) on. Its parent ee781fc5fa refuses them `unknown`,
  as e22c75218e does. 52a2c39378, c7ed69d677, 09e6c67d03 and the head accept them. The closure
  route (`keptCall`) traps already at e22c75218e.
- Cause, two parts. (1) A draft that is `lost` (the function went into a value, which is the `top`
  use) dropped the supply of every later use in `flowDraft`. The frame still read the function's
  answer at those uses through the draft, and the caller read that answer off the function's
  contract, handed nothing, so the answer held no cell. (2) The frame's own function root in a value
  was never flowed to a callee's `held` use, so nothing handed it what the callee hands.
- Fix: `flowDraft` records the supply of every use of the same arity, lost or not (`draftSupply`),
  as `callDraft` always did. `flowHeldIn` flows a root in a value to the `held` use
  (`flowHeldDraft`, which asks `ans_own` of the caller, as `flowOwn` does). `answerOf` reads a
  root at a held use through its draft only where the use was flowed, and else gives the lost
  answer. A draft of another arity gives the lost answer. A draft slot at which the use's type has
  no location that meets it is handed nothing, as `slotsOf` reads it. Before, it got the lost
  supply, so the dead twins whose callbacks answer `[ x ]` became `unknown`. Kernel §6 rule 2,
  *What a lost draft is handed*.
- Fixtures: `run/HeldRootInRecord` and its live twin (7 scenarios, each accepted and wrong before),
  `browser/inline/HeldRootInRule` and its live twin (a partial application and a nested record).
  Three entries in `ownership-v2-known.txt` for the dead twins, which v2 refuses.
- Evidence: 0 verdict changes over 3 038 ownership roots, with only 13 summaries changed. The
  ledger has the same verdicts before and after (1 606 demands, 1 563 accepted, 43 refused). The
  `recarg` live programs are refused. Their three dead twins are refused now, as before 8573e3cf17,
  because `useRec` lets the list it hands the function escape. An adversarial reviewer ran 504
  programs and found no fault.

**What I learned**

- A `lost` flag on a draft is about where the function went, not about what the frame hands it.
  Every reading of the draft's answer assumed the supply was complete. The early return in
  `flowDraft` broke that silently, and a closure layer hid it: the caller saw a known function and
  an empty supply.
- The dead twins showed a second, older imprecision: a generalised lambda over `a` handed an
  `Int` got the lost supply in `draftSupply`, where `slotsOf` reads "no cell". The same
  generalised callback through a direct, non-lost use was refused `unknown` at the head too.
