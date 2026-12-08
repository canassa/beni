## 2026-12-08 06:38 CET — own3: a function held in a list, run by a callee

**What I did**

- #2501 item 1: `bench/corpus/FormValidation`'s five refused `andMap` lines (212:11 to 216:11).
  The cause was not the list. `firstOf : List (Validator a) → Validator a` answers a closure
  that runs a validator of its captured list and, on `Valid v`, hands `v` to `(firstOf rest)`:
  the same closure, over `rest`. At that call the callee runs the functions held at its
  capture's elements, and the argument there is the frame's own held location (`rest`). Its
  answer was read as the lost one wherever the use handed the functions a cell
  (`handsCells`), and with `a` a type variable it did: `v`. So every error list was
  `unknown`. With `String` in place of `a` the program was accepted already.
- The rule (kernel §6 rule 2, *Handed to a callee that runs it*): the frame hands those
  functions what the callee's `held[i]` hands them, into their draft (`flowHeld`, a
  `flowDraft` shared with `flowOwn`), and lets it escape (`escapeSupplies`); their answer at
  that use is the draft's answer root (`heldFlowed` in `answerOf`).
- The lane's adversarial reviewer found a hole the rule carried one level further, and that
  was there before it: a callee that sends a held function's answer to a `Deferred` or a
  `Queue` and answers it. No caller read `Fn.ans_escapes` of a `held` use, so the caller wrote
  a fresh list in place while the `Deferred` held it (TRAP before the rule, direct call). Now
  `applyAt` lets the answers of the functions the argument holds there escape. A whole-answer
  flag then lost FormValidation again, since `firstOf` hands the next validator `Valid v`'s
  value, which escapes; so the flag is per entry now (`Fn.ans_escapes_at`, block version 5).
- Fixtures: `run/HeldRunByCallee` with `HeldRunByCalleeLive`, `run/HeldAnswerSent` with
  `HeldAnswerSentLive`, `browser/inline/HeldRecordRunByCallee` with its live twin (the record
  form: functions in `{ first, others }`, rebuilt for the recursion).

**What I learned**

- A held function's facts are published in its draft (`Fn` of `held[i]`) but a caller only
  read `supply` and `ans_own` of it. Any other flag of a `held` use needs a reader at the
  call; `ans_escapes` had none.
- The genericity was the trigger: a value of a type variable is a cell for the walk, so a
  supply that hands one makes `handsCells` true. A probe with the concrete type passes and
  hides the case; probe both.
- The `gates.lock` queue was most of the wall time of this lane (one-shot builds waited
  10 to 20 minutes each).
