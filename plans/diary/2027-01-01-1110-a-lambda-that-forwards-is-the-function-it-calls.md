## 2027-01-01 11:10 CET — A lambda that forwards is the function it calls

**What I did.** Lane recs475, issue #3117. A wrapper such as `withLogging f = λmsg model → f msg
model` answered a closure. The closure's walk handed `f` its own parameters. The wrapper's frame
does not know those, so its contract handed `f` `outside`, and `withLogging update` was refused
where `update` writes its model. The entry refused the record too, because it judges a captured
function's writes as the default's. Now the ownership walk reads a lambda
`λx₁ … xₙ → g x₁ … xₙ` as `g` itself, where `g` is the frame's own function parameter or capture
(`Frame.forwarded`; kernel §6 rule 3, *A lambda that forwards to the frame's own function*,
added 2027-01-01). `writes/B3WrappedUpdate` is accepted, and so are the two `browser/tea` pages
of the issue. `run/ForwardingWrapper` is new, and so is its live twin
`run/ForwardingWrapperLive`, whose lambdas hand a parameter twice or out of order.

**What I learned.** The "new source" that recs473 proposed, the parameter of the closure a body
answers, fixes only the refusal at the wrapper's call. The entry refuses the record all the same,
because `entryCall` meets each code at a `top` use, and a captured function that writes what the
code hands it resolves that parameter to `outside`. A wrapper that does more than forward (a log
line before the call) needs both: the source at the call, and an entry that composes a code with
the contracts of the functions it captured. Two refusals moved and did not go away:
`SanitiserCellStoredCapture`'s `wrapped` is now refused at its caller, as `upd` is. The supply
refusal of `later` in `SanitiserHandedBackCallback` went away, but the live write `a = h xs` is
still refused there.
