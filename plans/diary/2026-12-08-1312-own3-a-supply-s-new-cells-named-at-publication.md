## 2026-12-08 13:12 CET — own3: a supply's new cells named at publication

**What I did**

- #2841, a soundness hole code reader CR26 found: `Fn.supply` kept the escape bit of a cell the
  body made as the walk saw it where the cell was handed (`supplyAtomsSend`). A list handed to `g`
  and offered to a `Queue`, completed into a `Deferred` or stashed by a helper after was published
  `fresh0` with no `!`, and a caller that handed `λx → x` pushed onto the answer in place while the
  queue held it. On `browser-inline` the shipped build printed a stale record.
- The fix: the draft keeps the atoms it hands each slot (`FnDraft.given`), and `finish` names their
  `fresh` sources (`supplyOf`) with every escape of the body, as the result and the renewals are. A
  safe-build check says each `fresh` source the walk put there is named again. The adversarial
  reviewer found one more fact decided mid-walk, the send's construction check (`noteCmdSite` in
  `supplyAtomsSend`), with no program that reaches it; it is asked again at `finish` too
  (`sendsBuilt`), after `readersHeld`.
- Kernel §4.2, *A fact about a cell is decided at publication*; §6 rule 8 and §9 point at it.
- Fixtures: `run/SupplyEscapesLaterLive` (Queue, Deferred, helper, a top-level identity, a list of a
  type variable's items) and its dead twin; `browser/inline/RecordSupplyEscapesLaterLive` and its
  dead twin.

**What I learned**

- The hole is older than CR26 said. The commit it named (6c6b9f518e) and its parent both accept the
  live program. Supply sources have carried a mid-walk escape bit since the kernel commit
  c149036b31; there even the escape-first program was accepted, so the order-dependent form came
  later, between ca2fc63410 and 829cc99c03.
- The class audit: of the facts a draft fills mid-walk, only the supply's `fresh` bits and the send
  check were stale. `free` is judged again in `finishDemands`; the escape and use flags accumulate
  at each event; `rewrites`, `runs_on` and `after_call` are facts about order by design; the result,
  renewals, paths, `dup_at` and `nonlinear` are built in `finish`.
- Root dumps: only the two new live fixtures changed verdict; six roots changed summaries only
  (more `!`). The ledger is the same before and after (3212 demands, 3126 accepted, 86 refused).
- The function-values sweep has three TRAPs (`recarg.*.same.live`) with the same dumps before and
  after: #2837, which another lane is fixing.
