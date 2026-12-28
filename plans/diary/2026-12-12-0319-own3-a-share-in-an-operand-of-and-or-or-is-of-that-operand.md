## 2026-12-12 03:19 CET — own3: a share in an operand of && or || is of that operand

**What I did**

- Fixed #2966, a wrong acceptance code reader CR35 found on 5b1503470b. A share made in the
  later operand of `&&` or `||` (which may not run) stayed in `cell_shared_all` after the
  join, so a later share on every way (`Ref.set grec [ { h = r } ]`) found the mark and did
  nothing: the list the cell held on the way where the operand did not run never escaped,
  and `List.push l2 9` was accepted while `grec`'s holder read it (in place `5,6,9`,
  copying `5,6`). Confirmed on 971e3ac0d3; it came in with the first cells-in-place commit,
  0940798446, where both the join and the early return were written.
- The operand is now one arm: its shares are taken off after it and put back as shares on
  some way (`takeShares`, `putShares`), as after a `case`. Kernel §13 item 6, amended
  2026-12-12 (*A part that may not run is one arm*), corrects the sentence of 2026-12-11
  that the marks of such a part stay.
- Audit of the class: the frame restores versions only in `caseOf`, `applyArms`, this
  operand and `runEnd` (which reshares). An `if` without `else` is a `case`; the rest after a
  `?` is a return point; callees, callees of two arms, local loops, callbacks of
  `List.foldl`/`map`/`any`/`Maybe.map`, `Task.race`/`timeout` losers and `Task.retry`'s
  work are read through contracts at the call. Each has a live probe in
  `run/CellSharedInShortCircuitLive`; all were refused before too.
- The adversarial reviewer found a second, older hole: `madeCtor` read an arm answering
  `Ok (… (mayFail ⊤)?)` as answering `Ok`, so a later call's `Err` arm was placed in the
  callee's other arm alone and the first arm's write of the record it was handed was
  accepted (in place `a 6`, copying `a 1`). An arm whose answer holds a `?` of the
  declaration now answers no constructor (kernel §6 rule 7, amended 2026-12-12). It came in
  with adf5181160, where arm answers were first published.
- The v3 dumps caught a stack overflow of my first version on `run/WideIdiv` and
  `run/WideArithmetic`: two locals in `call` grew the frame that a 4095-term chain recurses
  through. The short-circuit arguments are now walked in a `noinline` helper, and `call`'s
  frame is smaller than before. The gates do not run v3 on those fixtures; the dumps do.
- Fixtures: `run/CellSharedInShortCircuit` and its live twin, `browser/inline/
  CellSharedInShortCircuit` and its live twin (records), `run/ArmAnswerReturnsEarly` and its
  live twin.

**What I learned**

- A "shared on every way" mark is a fact that removes work; it must be scoped to the ways it
  holds on. Any join, not only a `case`, has to put it back as "some way".
- A frame-size change in `call` is a soundness-neutral change that can still break the
  compiler: the 4095-term fixtures sit close to the stack limit. Keep new state of rare paths
  in helpers off the recursion path.
- A constructor fact read off syntax must look through every early exit inside it.
