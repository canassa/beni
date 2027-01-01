## 2027-01-01 10:29 CET — a function's answer at its instance and at its part

**What I did.** Two of #3209's three refusals are accepted now. (1) `Maybe.andThen (Dict.get d 1)
List.head` read before `Dict.update` pushes onto that list: `List.head` handed at `List Int → Maybe
Int` answers an `Int`, and `Frame.instanceHoldsNone` now says so, so the list no longer escapes
into the answer. (2) `List.concatMap model.rows λr → r.tags` in a view hole beside an `update` that
pushes onto each row's tags: `answerAtPart` now keeps an answer entry above the caller's part only
where it is wide, and one below only where the caller's own entry is wide (`SrcState.part_wide`),
so `List.map`'s answer holds the callback's lists at `[*]` and their elements at `[*][*]`, not both
at each. Kernel §3.4 and §8 amended; fixtures `run/DictGetAndThenHead`,
`browser/inline/ConcatMapTagsView` and the live twins `run/DictGetAndThenHeadLive` and
`run/ConcatMapKeepsListLive`, which stay refused.

**What I learned.** The third shape, two `if`s on one `Bool` that pick the same field
(`fill (if buy then b.asks else b.bids)`, then `if buy then { b | asks = side } else { b | bids =
side }`), needs the walk to know that the second `if` takes the arm the first took. No rule of the
kernel carries a local's value from one branch to another, so that is a design decision, not a
precision fix, and it is left refused.
