## 2026-12-08 13:43 CET — own3: a decoded Http answer is update's own

**What I did**

- Worked #2840 as lane prec272 on the master merge into v3 (`own3-int266`). First merged
  `origin/ownership-v2-design-review` into the branch, because the rule of #2501 item 1 (a
  function held in a list, run by a callee: `flowHeld`) is the one the chain
  `Http.send` → `request` → `transfer` needs.
- Kernel §6 rule 2, *A function held in a value a callee answers*: a contract names the known
  functions at function-typed entries below its answer (`Contract.answers_at`); a caller keeps the
  closure with the call's root (`Root.made`) and reads it where a callee runs a function held in
  that value (`heldVal`, `madeHere`). A constructor's argument of a concrete function type is typed
  off the BIR (`Mod.typeAtRead`, `termVar`), and at a call off the callee (`heldOfAt`).
- Kernel §6 rule 14, *A schema value that decodes to new cells* and *A decoding run of a
  parameter's schema*: core's primitives, `Schema.list`/`nullable`/`erased`, `S.schema ⊤` of a
  declaration that builds fresh, and a top-level value of those are marked; `Schema.parse`/`read`
  of such a value answers new cells; where the schema is a parameter or a capture, the contract
  says `decoded(a, k)` and the caller decides.
- Kernel §6 rule 13 fact 2, one location at a time: a message constructor counts as given up at
  the locations where the work answers its own cells, though `Err` holds `Http.emptyBody`'s cells.
- Fixtures: `run/HeldInAnswer`, `run/DecodedParamSchema`, `browser/inline/HttpDecodedPush`,
  `run/HeldAnswerCompared`, each with a live twin. The todo page and `browser/inline/TodoPage`
  are now accepted. Over every ownership root the only verdicts that moved are those two pages
  (refused to accepted) and one line of `run/SanitiserNeedComparison`, which moves to its caller
  and is still refused there.
- The adversarial review found one fault: typing a held location moved the write of what the
  function answers to the caller (`answer-own`), and a derived comparison follows no such
  function, so `( q, 1 ) == ( q, 1 )` pushed in place onto a list read after. `Contract.asksOwn`
  now counts as a write for evidence, derived comparisons and partial applications
  (`run/HeldAnswerComparedLive`).

**What I learned**

- Typing the `Expect` location made `Http.send` pass its budget (1.38M units): every supplied atom
  of `flowDraft` made a demand that scanned every escape. A shortcut through the escape noted where
  a fresh root was made, a latest-first scan, and one `heldLost` per use brought it to 0.56M.
- `run/WideArithmetic` is at the edge of the walk's thread stack: `call` + `eval` + `evalInner`
  were 16 304 bytes per level before; 768 more overflowed. The new code sits in `noinline`
  helpers, and the three frames are 16 080 bytes now. Read frame sizes off `objdump` (`sub
  $N,%rsp`), not from guesses.
- Interfaces of the module being walked are not filled yet, so constructor types must come from
  the BIR, not from `Interface.ctors`.
- The gates lock was busy most of the session: each build waited 10 to 20 minutes.
- `zig build gates` on the pushed head: `test-blackbox`, `beni-fmt-check` and `fmt-check` pass;
  `test` fails in two `own2/rules_test` checks (`src/own2/Groups.zig` is over §5's line target
  and has a `mem.indexOfScalar` on `u32`), both from f5891efe68, the schema-record lane's change
  to v2's place adapter. `build/bad/inline/StarRecord` is now refused at its entry, not at the
  record: v3 reads `f model` as the function the message holds.
