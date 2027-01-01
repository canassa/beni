## 2027-01-01 14:30 CET — the instance rule comes back

**What I did.** I put back the #3209 rule that lane apps474 took out of #3548 (`Frame.instanceHoldsNone`):
a known function handed whole at an instance whose parameter type has no location answers nothing of
that parameter. It was taken out because three `casts-at-vars` programs (`storedL.{apply,listMap,maybeMap}.live`)
went to TRAP with it. The cause was #3547, not this rule: a worded cast handed to a holder hid a list at
an `Int` element, and the escape at the holder's call did not reach it. Master refused those programs
only because it was imprecise at `Maybe.andThen`. With #3547 fixed, the list escapes where the cast
hides it, so the rule has nothing unsafe to accept there. The fixtures come back with it:
`run/DictGetAndThenHead`, accepted and in place, and its live twin, which stays refused.

**What I learned.** A precision rule that a sweep catches accepting a TRAP may be right. It can be
uncovering a hole that imprecision elsewhere was hiding. Read which rule the trapping program depends on
before you drop a rule.
