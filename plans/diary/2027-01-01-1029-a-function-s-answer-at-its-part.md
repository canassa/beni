## 2027-01-01 10:29 CET — a function's answer at its part

**What I did.** One of #3209's three refusals is accepted now: `List.concatMap model.rows λr →
r.tags` in a view hole beside an `update` that pushes onto each row's tags. `answerAtPart` now
keeps an answer entry above the caller's part only where it is wide, and one below only where the
caller's own entry is wide (`SrcState.part_wide`), so `List.map`'s answer holds the callback's lists
at `[*]` and their elements at `[*][*]`, not both at each. Kernel §8 amended; fixtures
`browser/inline/ConcatMapTagsView` and its live twin `run/ConcatMapKeepsListLive`, which stays
refused.

**What I learned.** A second rule, for `Maybe.andThen (Dict.get d 1) List.head` (a function handed
at an instance whose parameter type has no location answers nothing of it), passed the gates and
the reviewer, and the sweep on GitHub's runners found it unsound: three `casts-at-vars` programs
(`storedL.apply`, `.listMap`, `.maybeMap`, live) went from refused to TRAP. `apply Pun.storedL x0`
hides `x0` at an `Int` element of a `List (List Int)`, and the checker does not let it escape
there. Master already traps on the same program read without `Maybe.andThen`; it refused the
`andThen` form only because it was imprecise there. So I took that rule out. It can come back once a
holder's cast lets what it hides at a part of no location escape. The third shape, two `if`s on one
`Bool` that pick the same field, needs the walk to know that the second `if` takes the arm the first
took. No rule of the kernel carries a local's value from one branch to another, so that is a design
decision, not a precision fix, and it is left refused.
