## 2026-12-30 23:00 CET — two calls' arms on one local are apart

**What I did.** #3406. A chain of `rᵢ = Maybe.withDefault (Maybe.map k (bump rᵢ₋₁ _)) rᵢ₋₁` was
refused from 4 lines on. A print of the two atoms at the refusal showed the cause: the atom of `r₁`
that line 4 reads was met with line 2's and line 3's `Nothing` arms, and a meeting keeps the first
and the last arm only (kernel §8.1, *Item 3, amended*), so line 2's arm, the one that excludes
line 2's write in `Just`, was dropped. The chain's length was not the cause: every write at line
i ≥ 2 with a line i + 2 was refused (line 1 is a parameter's write, accepted by another rule).
The fix is a new fact, not more arms: a call applied by its arms notes the local its arms match
(`Frame.arm_calls`), and two sibling arms of two such calls on one local that match two
constructors are apart (`armsApart`, read by `compatible`). The tree of contexts does not change.
Kernel §6 rule 7, *Two calls' arms on one local*. `run/ArmsOnOneLocal` (in place under the record
sanitiser) and its live twin, which reads `r1` in the same local's `Just` arm and stays refused.

**What I learned.**
- The issue's "refused at 4, accepted at 3" was a distance of two lines from the first write that
  is not a parameter's, not a length threshold.
- A local's value is the key, not its `Val`: a `Maybe Int` holds no location, so every such value is
  the one node `v_outside`, and a fact keyed by the value would join every `Maybe Int` of the frame.
- The same chain over two locals by turns is still refused (the dropped arm is the other local's).
