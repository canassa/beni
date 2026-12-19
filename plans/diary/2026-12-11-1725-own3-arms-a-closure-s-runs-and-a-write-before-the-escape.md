## 2026-12-11 17:25 CET — own3: a callee's arms, a closure's runs, and a write before the escape

**What I did**

The v3 precision rows that the int303 merge left, so that Bike Wars on `browser-inline` comes
closer to being accepted. Each rule is in the kernel first, with a fixture pair.

- **A write before the escape** (#2949, kernel §6 rule 2). A walked body marks a write that an
  escape of its cells came before (`flag_b`, or any refused write); a caller notes the escape of a
  location with `W`, `E` and no `B` after the call's writes. `browser/inline/WriteThenHost` and its
  live twin (a caller that writes the record after the call). `Worker.program` keeps the record of
  its own that int303 gave it: v3 now accepts the original shape, but writing the caller's record
  would refuse every caller that reads or writes its definition after the call, and the own record
  costs nothing.
- **A later read of a closure is a read through its runs** (#2948, kernel §6 rule 3). The later-read
  test and the capture reads of `readCapsIn` read a closure's captures at the locations its
  contract reaches. `LogCommandContext` is unpinned; `run/ClosureReadsOtherField` and its live twin.
- **A function handed whole at its instance** (kernel §3.4). `identity` handed to `List.filterMap`
  at `Maybe E → Maybe E` no longer lets what it is handed escape. `run/IdentityHandedAtInstance`
  and its live twin. This was the first half of Bike Wars' `Main.beni` 12:5, which int303 read as
  #2947's kind: it is not.
- **A callee's arms** (kernel §6 rule 7) and **the answer of the run** (§11 item 11). A body that is
  a `case` on a parameter, arms of a constructor with variables or `_` only, publishes a contract
  per arm (a walk of the body taking that arm); a caller applies such a call arm by arm, nesting a
  later call's arms in the earlier call's arms by the constructors they answer. A holder that never
  runs a function makes no write of it, and the answer of a capture a once-run closure wrote is its
  new name. Bike Wars' `pureUpdate` (five lines) is accepted. `run/ArmsOfTwoCalls`, its live twin,
  and `run/ArmsRefutablePatternLive`, the adversarial reviewer's program (an arm `Just (Just x)`
  before `_`), which the first version accepted and which is now refused.
- Bike Wars still stops at one line: `stepGame` reads `explosions[*]` as `twice` after `List.append
  (List.filterMap [ expRed ] identity) explosions` (#2958). Not won.
- #2947's markup pages (`MarkupValues`, `StatefulNested`, `TemplateChildren`, `VerifyAttributeOrder`,
  `SkippedCallsLive`, `TemplateOwnedRows`, `ValuePathEvents`) were not taken up: they need a fact
  of the `inline` lowering (a block evaluates its holes where it is made) and a published view's
  handlers, a design of its own. They stay pinned.

**Evidence**

- `zig build gates` exit 0 (the first run failed on a `.beni-cache` my fixture builds left in
  `tests/corpus/run`, on two live pins whose incidental call lines the rules now accept with the
  same in-place output, and on the closure fixtures' v1/v2 parity lines).
- v3 dumps of every ownership root, ce0a238e21 against the head: 0 accepted to refused, 77 refused
  to accepted (Bike Wars 5, `browser/tea/BikeWars` 5, LogCommandContext 2, the new fixtures, and
  `run/Sanitiser*` fixtures that use generic closures and joins).
- Ledger of the real roots: 1 603 demands, 38 refused, to 1 603 and 33.
- Sweeps, `--mode=both`, on the head's compiler: the 701 `browser/inline` pages (593 SAME, 55 REFUSED, 46 BOTHFAIL and 7 PLAINFAIL/CRASH of pages whose sources or Chrome need what the copy did not carry), `handed-back` (2 592 REFUSED), `function-values` (374 SAME, 1 586 REFUSED), `dicts` (971 SAME, 6 193 REFUSED): no TRAP, DIFF or SH fault.
- One adversarial reviewer: one fault (the refutable arm), fixed and pinned; then no fault on the
  write-before-escape, closure-run and answer-of-the-run rules over 30 programs.

**What I learned**

- A `beni build` run from inside `tests/corpus/run` leaves a `.beni-cache` there, which the corpus
  walk reads as a fixture and fails. Build fixtures from the worktree root with `--out`.
- A refusal that a fixture lists can rest on an unrelated precision gap; when a rule closes the gap,
  check the in-place output of that line alone before moving the pin.
- The lock queue, not the compile, set the pace: about 40 minutes a build. A debug print that
  carries its module name saves a cycle.
