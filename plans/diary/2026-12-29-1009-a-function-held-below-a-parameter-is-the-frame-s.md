## 2026-12-29 10:09 CET — a function held below a parameter is the frame's, handed on too

**What I did.** Lane sound429, issues #3327 (a soundness hole on master) and #3328 (a safe-build panic).

- #3327: `helper b = twice λ⊤ → (Ref.set b.cell l; (b.send) ⊤; push onto b.cell)`, called by a frame
  as `helper { cell = r, send = k }` with `k` the frame's own parameter, was accepted, and the push
  changed a list that `k` had offered to a queue. Three things lost the run of `k`, each found with
  debug prints in `Frame.zig`, not by reading:
  1. the closure captured `b.send` itself (the forms `(b.send) ⊤` and `s = b.send; s ⊤`; the method
     form captures `b`), and `capVal` read it at the cell's version, where `heldOf` saw no held
     function: it now sees through a version, as `heldVal` already did;
  2. `judge` sent such a value to `flowUnknown`, which notes nothing for a use that does not lose
     it: it now goes to `flowHeld`, as a callee's `held` use does;
  3. `keepsFn` counted a flag at any location of the parameter, and `helper`'s contract has `flag_a`
     at the cell's contents, so the frame's play of the run was "after the call" and noted no `run`
     of `k`: a `held` use now reads the function's own location and the parameter's whole.
  The second also closed `twice b.send` and `s = b.send; twice s` without a closure, which were
  accepted the same way.
- #3328: `checkDropped` walks the leaves without `drop_old`; that walk read a closure's capture at
  the cells' latest versions, which builds a `ref` node (or kids, or a join's lists), and `loud`
  panicked. Inside a check, `cellsNowIn` now builds nothing and notes a miss (`quietMiss`, as a
  meeting does), and the check then tests nothing.
- The adversarial reviewer found two holes my first version opened and one it left: sending the
  held function to `flowHeld` alone dropped `flowUnknown`'s two refusals (a callee that writes what
  it handed the function, or hands back its answer), so 40 of its probes trapped where master
  refused them, and `run/SanitiserNeedComparison` in the gates lost one refusal of the same kind;
  and my first #3328 fix only truncated `nodes`, so a capture in a record or an `if` still panicked
  on `kids` and `lists`. The held value now meets both its draft and `flowUnknown`. Three more
  fixtures: `run/HeldAnswerHandedOnLive`, `run/HeldRewriteHandedOnLive`,
  `run/CellSendStoredWriterParksIn`.
- Sweep on GitHub runners, master against the fix, `--mode=both` and the oracle, 13 992 programs
  (`held-field-calls` with the new holders, eight more generators, the corpus): 64 TRAP → REFUSED
  in `held-field-calls`, the new fixtures, and nothing else. No safe program is newly refused.
- Fixtures `run/HeldSendAfterStore` (dead twin, 11 forms, accepted), `run/HeldSendAfterStoreLive`
  (refused, 19 refusals), `run/CellSendStoredWriterParks` (the #3328 program, refused). The
  generator `held-field-calls.mjs` has the `twice` and `foldl` holders and the two hand-on calls:
  3 600 programs. Kernel §6 rule 2 and §9 amended.

**What I learned.**

- The method form `b.send ⊤` was refused for the host's sake (`receiver`), not because the run was
  judged: the closure that captures `b` and the closure that captures `b.send` take different roads,
  and only the second missed the version.
- A safe twin that keeps a *copy* of the list stays refused, through a holder and without one: the
  frame's function went into a record, which met the `top` use, so its caller shares the cells the
  function captured, and the park after the run is one of a cell it does not follow. That is the
  old precision of `mention`, now the same with a holder as without one.
- On PR #3290's Ball machine the change clears none of the 11 refusals that master still makes (its
  pinned file has 14; master's #3326 cleared the others) and adds none.
