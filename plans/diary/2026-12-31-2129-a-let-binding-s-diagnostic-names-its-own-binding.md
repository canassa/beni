## 2026-12-31 21:29 CET — a let binding's diagnostic names its own binding

**What I did.** #3507: `Lower.effectfulViewLet` returned the right `let` (`f`, which calls an
`eq` that logs), but its limit was reported at `d`, the binding before it. The cause is in BIR
lowering, not in the limit: phase 1 of `lowerBindings` reserves each `let_def` instruction before
any body is lowered, and the reservation takes `cur_token`, which is the `let` node's token, the
first binding's name. So every `let_def` of a group had the first binding's token, and every
diagnostic at a later binding named the first. Now each reservation sets `cur_token` to its own
binding's name. Fixture `build/bad/inline/ViewLetLimitPosition` (master: 44:5 at `d`; now 45:5 at
`f`). One other test moved, and for the better: the `infinite_type` "for `z`" of the schema-alias
test was underlined at `y7`, the group's first binding, and is now at `z`.

**What I learned.** A diagnostic placed on an instruction reserved ahead of its body takes whatever
token was current at the reservation. Look for that before you look for a wrong instruction: the
limit's walk was right all along.
