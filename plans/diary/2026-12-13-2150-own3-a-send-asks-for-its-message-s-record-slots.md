## 2026-12-13 21:50 CET — own3: a send asks for its message's record slots

**What I did**

- Fixed #2985 (code reader CR42), a wrong acceptance on `browser-inline` pages in the build users
  get, dev and `--release`: `Cmd.perform λsend → send (Got model.r)`, then `Got x → { model | s =
  { x | n = x.n + 10 } }`, printed `11 11` where the copying build prints `1 11`. The same for a
  top-level record and for a new list whose row is the model's record.
- When it came in: 524784ba68 (2026-12-08), which made a message's record field slot `update`'s
  own (`msgOwn`). Its parent refuses `m1`–`m3`; 524784ba68 itself accepts them.
- The cause: `Frame.callDraft` supplied a message's slots to `send` with no send callee and base,
  as kernel §11 item 6 said ("handed on, not asked for … `update` never writes a message"), a
  premise 524784ba68 withdrew. So fact 2 of §6 rule 13 was never asked of the slots, `sendsBuilt`
  never saw them, and a message whose only cells were slots made the "message of no cell asked
  for" demand, which gave the construction up.
- The change: a send asks for a record's field slots as for a list (`asks` takes `.field`, the
  split's slot supply passes the callee and the base), and the empty demand is made only where no
  send demand was made. Kernel §6 rule 13 fact 2 and §11 item 6 amended 2026-12-13.
- Fixtures (`browser/inline/`, refused live, accepted dead twin with the same golden):
  `SendModelRecord`, `SendTopRecord`, `SendModelRow`, `SendRecordTwice`, `SendModelRecordJust`,
  `SendCopiedRows`, `SendStoredRecord`, and their `Live` twins.

**What I learned**

- The class was wider than the report: a sweep of 6 holders (model field, top-level value, model
  row, a record stored in the model, the model's cell, a second message) × 18 ways into a message
  (constructor argument, record field, tuple, list row, `Maybe`, a nested message, a let-bound
  message, a helper that builds or sends it, `Cmd.batch`, `Cmd.map`, `Cmd.task`, `Cmd.keyed`, a
  second module) had 61 traps before the fix on `browser-inline` and 61 on `browser-tea`; 0
  after. The reviewer found 13 more shapes the old build trapped on (`Cmd.afterRender`, a record
  stored in a `Ref` and sent, `List.copy`, identity `List.map`, `Dict.fromList` …), all refused now.
- Cost: a message with one slot the sender does not own gives up the whole construction, so a
  list the command made in the same message is no longer `update`'s own (#2987). No real root
  changed: the v3 dumps of 3 395 roots and the ledger differ only in new, accepted `send` lines.
