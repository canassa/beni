## 2026-12-29 14:28 CET — `Ref.with`, the borrow, specified

**What I did.** Lane spec433 wrote the spec of the owner's decision on #981 (`Ref.get` is replaced by the
borrow `Ref.with`), docs only: kernel §13 item 14 (the invariant, the rules (S), (L), (B), (P), what
goes) and §14's three codes; `language.md` §5.4 (`pure` on a function parameter, `cellborrow`) and §10;
`transparent-effects-proposal.md` §17.4; research 48's `Ref` row (the departure from Effect);
`backend.md` §4, *`Ref.with` is its function's body*; research report 172 (the counts); and
`plans/ref-with.md`, four slices, issues #3338 to #3341.

**What I learned.**

- The decision has a consequence at the way in: no holder outside the cell means that a store is a move
  (`make`, `set`, and what `update`'s function answers), and that what is stored holds each cell once.
  Both refuse programs that are accepted today; `examples/todo/server` gets three refusals, each fixed by
  one copy.
- Purity is the cheap proof of "the function does not touch the cell": the effect bits exist, a pure
  function reaches no switch point, and it can put what it was handed nowhere but in its answer. A test
  of cells cannot tell most handles apart once handles go anywhere.
- A closure in a cell is no part: what it captured is in no other place of the contents (rule (L)), and
  its answer is never a frame's own. That keeps the listener pattern (`Ref (List (⊤ → ⊤))`).
- A throw in `update` after an in-place write is the one hazard no rule of the walk can see once handles
  are free; the lowering's sentinel turns a later read into a defect.
- 2 366 of the 2 371 `Ref.get`s are this repository's tests and benchmarks. A throwaway instrumentation of
  the checker (types of the contents, the chain of consumers) classified 2 130 of them: 68 % rewrite
  mechanically, 22 % need a copy, a take or a new shape.
- The adversarial reviewer found the hole I had left in the take: a closure of the contents answers
  what it captured, and `Ref.modify r λg → ( g ⊤, … )` would have handed that out owned. What a closure
  of the contents holds or answers is now `outside` to every frame. It also found that (B) must travel
  through a wrapper's function parameter, as `pure` does, and that the sentinel is safer in every update.
- The owner approved the design with one change: calls into core `Debug` are allowed in the functions
  handed to `with`, `update` and `modify`. I wrote it as a second effect bit, `effectful` (impure by
  anything but `Debug`), which the `pure` demand reads; everything else still reads `impure`. A new scan
  found no such function in the tree that calls `Debug`, so no verdict moves: 14 roots, 5 accepted today.
