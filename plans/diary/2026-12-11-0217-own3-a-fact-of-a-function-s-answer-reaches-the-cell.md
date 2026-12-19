## 2026-12-11 02:17 CET — own3: a fact of a function's answer reaches the cell at every entry

**What I did**

Fixed #2892, found by code reader CR29: a holder hands the callback, at a
function parameter `k`, a function that answers one new list at two entries
that are not above or below each other (`mk2 _ = (l = [ 5, 5 ]; ( l, l ))`,
a record `{ a = l, b = l }`, `( Just l, l )`, a `Ref` of `l` beside `l`, a
`Dict` of `l` beside `l`). The callback lets entry `.0` of what `k` answers
escape (a `Queue`, a `Deferred`, a fiber, a top-level value) or stores it in
a `Ref`, and answers `.1`. The caller read `.1` as fresh and pushed it in
place while the queue or the cell held the same array; `browser-inline`'s
build printed a stale record.

When it came in: at e22c75218e every form is refused `unknown` (the answer
of a function the holder hands was the lost one). At b4c4352c07, the parent
of #2881's fix, every form traps, the escape forms as part of #2881's own
hole and the store forms (`Ref.set`) because `storedInParam` compared the
stored entry with the read one by layout. So it came in with `8573e3cf17`
(`handedAnswer`, the function handed beside) and `bca94b5a19` (#2864,
`Fn.hands`, the holder's own known function); #2881's fix applied the escape
by the same entry comparison and left the other entry open.

The cause: every fact the callback's contract states of `k`'s answer names
an entry of `k`'s declared layout, and `answerHeldElsewhere` applied it only
where that entry and the read entry are prefix-related. The contract cannot
know that `k` answers one cell at both. Kernel §6 rule 2, new paragraph *One
cell, wherever that answer holds it*: where the read entry meets no held
entry, each entry the contract holds elsewhere (`heldEntries`: escaped,
stored by a renewal, handed on) is read off the same function through the
same resolver, so under the same names, and its cells escape at the call
(`escapeHeldEntries`). §4.2's one-name rule then does the rest.

Class audit (probes in the lane's scratch, each with a live, a dead and a
copy twin): every comparison of entries by layout. Reached and fixed: the
escape (`ansEscapesAt`) and the store (`storedInParam` through `srcMeets`)
over a pair, a record, `Maybe` either way, a `Ref` and its contents either
way, a `Ref` kept in a top-level `Ref`, a `Dict` value, a nested pair, a
record with a `Maybe`, a generic holder, a holder above, a `Ref` the holder
hands, a top-level `Ref` and `Deferred`, a fiber. Not reached (refused, or
by the cell already): a list of one value (one summary entry), the hand-on
to the callback's other function parameter (`answerOfParam`, #2881), a
captured `k` (refused `escaped`), a parameter pair `( l, l )` (the caller's
own atoms; refused `disjoint`), the hand-back (`passesOn`, `answerOwn`:
`k`'s own `nonlinear`/`freshOwn` refuses it, `supply`), a write of one
entry inside the callback (`supply`), `fresh` and `decoded` sources (by
site). Two runs of `k`, one entry of each (`x` of the first run let go,
`y` of the second answered), have one name: accepted before and safe, the
probe is refused now, the pessimistic side #2881 already took for a fact
of the answer.

The adversarial review (about 60 probe pairs: held, known, handed and
captured functions, other modules, fibers and loans, the hand-back, path
renewals, which the union `renew` already holds) found no further hole. It
found five more shapes of the same hole, now refused, which went into the
fixture: a constructor `P l l`, a record beside the list in its field, a
join of two known functions, a holder generic in both types, and a holder
that stores the callback's answer in a cell.

Fixtures: `run/KnownFnAnswerOtherEntryLive` (23 pushes, each accepted and
wrong in place before, each refused now) and its dead twin
`KnownFnAnswerOtherEntry` (a copy escapes; SAME);
`browser/inline/RecordKnownFnAnswerOtherEntryLive` (4 updates) and its dead
twin. Evidence: the v3 dumps of all 3108 roots change only on the two live
fixtures; the ledger over the real roots is the same before and after; the
`function-values`, `handed-back` and `dicts` sweeps give the same verdict
for every program; the `folds-callbacks` sweep and every `browser/inline`
page have no fault.

**What I learned**

A contract can name an entry of an opaque answer, never its cells: the
same comparison of entries is sound only for the function's own layout. A
fact about an answer read through another function has to be applied where
the cells get their names, by reading the named entries through the same
resolver; a comparison of entries is a shortcut that is right only when the
function there answers each cell once. CR29's dead twins (they do not read
what escaped) are refused now, as the same-entry form already was at head:
an escape is no event in time.
