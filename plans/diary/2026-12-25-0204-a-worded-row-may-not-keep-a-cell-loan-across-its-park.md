## 2026-12-25 02:04 CET — a worded row may not keep a cell loan across its park

**What I did.** Lane fix384, blind round NA's F1 (#3172, PR #3173 into `ownership-v2-design-review`). A
platform row with true words, `f r = l0 = Ref.get r; Io.sleep 20; List.length l0` under `cellread`, kept
the list across its own sleep, and a writer fiber of the caller pushed onto it there: `4` where copying
prints `3`. `Check.falseSwitch` now compares the walk of a body that reaches no JavaScript with its
words on the handle's mark (`flag_m`) and on every moment a caller would play (`Frame.parkNews`), and
refuses what the words do not state. A body whose effect cannot suspend has its parks and marks left out.
Fixtures `run/WordedRowParksLoan`, `run/WordedRowParksTrue`, `build/bad/WordedRowParksLoan`,
`build/bad/WordedRowParksAnswer`; kernel §6 rule 10 *Below* and §13 item 11 (B) amended.

**What I learned.**
- Every one of blindNA's variants had the same fact in the wordless twin's summary: `M` on the handle. The
  mark already said it; only the comparison did not read it.
- Compared without the effect exemption, `Ref.update`, `Ref.modify` and `List.sortWith` are refused:
  the walk makes a switch point at every impure call, so `f`'s answer kept across `set` is a mark. No
  fiber runs inside a body that cannot suspend, so those marks are the walk's pessimism, not a fact.
- A park of no handle is played only for what it names after it (an answer) or a fork before it; one with
  neither is `sortWith`'s, and compares as nothing.
- The review found the same fault through a body that also reaches JavaScript (any unrelated foreign
  call): its own part keeps the marks made at `Js.suspending`, so comparing it refuses `Deferred.wait`
  and `Task.join`. Telling a switch at JavaScript from one at beni code is #3174.
- A row that cannot keep its words can drop them: a beni body that reaches no JavaScript is read by its
  walk, and the refusal says so.
