## 2026-12-30 09:33 CET — `Js.each` waits for nothing

**What I did.** Lane fix448, #3177. `Js.each`'s function had no `sync` word, so a loop body that
parked was accepted. The lowering then called the body's suspendable form in the loop and dropped
the task it gave back: the rest of the body after its first park never ran. A platform probe that
counts two elements after an `Io.sleep` printed `0`, not `2`, with exit 0. I put `sync` on the
function, as `Js.finally`, `Js.catchIf` and `Js.pure` have it. Now the checker refuses such a body
with `sync_boundary`, and the demand travels through a platform's wrapper to the user's lambda
(`Each.forEach xs λn → Io.sleep 10 …`), as §15.3 says. Fixture: `build/bad/EachBodyParks`, with the
direct case in the platform and the wrapper case in user code. `backend.md` §9, *Compact statements* item 4, is amended.

**What I learned.**

- The sibling `each` in `core/Js.js` calls `f` synchronously, and the lowering's in-place loop is
  exact only for a body that cannot suspend. The word states the contract the code already had.
  The other choice in the issue, a loop that waits for a parked body, would need a suspendable
  loop form for one intrinsic that only core and platforms write. No caller in core or the shipped
  platforms has a body that may suspend: the gates check them all.
- `zig build skill-api` does not print words or `sync` marks, so `api-core.md` did not change;
  `references/ownership-words.md` holds a copy of the declaration and did.
