## 2026-12-31 07:37 CET — a call of an applied method runs what it answers

**What I did.** Lane own460, #3442. A direct call, a method call and an operator of an applied
method (a `where`, a function type, no parameters, a body that is no lambda) read it as unknown
code, so every operand escaped and the push after `Box xs == Box ys` was refused. `Frame.declCode`
now gives such a call the contract of the one function the body answers (`Contract.answers`): a
lambda whose captures hold no cell, or a declaration with as many parameters as the call has
operands. Kernel §6 rule 11 has a second amendment of the day; the skill's paragraph from #3446
says calls are read the same way. Fixtures `run/AppliedMethodCall` and its live twin. PR #3455.

**What I learned.**
- Five tests moved, and each move was a precision gain, not a loss: `same x y = x == y` over
  `eq = sameLength` now writes its parameter instead of escaping it; `Probe.push = idL List.push`
  is now refused at the call, where the old list is read after it (a true live write).
- `SanitiserValueKept`'s third refusal was never live: its fiber read only `List.length` of the
  outer list, so the inner push is safe, and the sanitised build agrees. It only looked live while
  `held` was unknown code. Its fiber now reads the elements, so the fixture keeps its purpose.
- A refuses file lists refusals in the order the build reports them, not by line.
- Debt: a body that answers one of several functions is still unknown code at a call (#3458).
