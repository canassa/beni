## 2026-12-10 20:24 CET — own3: what a callback says of a known function's answer

**What I did**

Fixed #2881, found by blind round FG: a holder `runR f = f mk ⊤` hands the
callback a function that makes a new list at each run, the callback lets what
`k` answers escape to a `Queue` and answers it, and the caller's push of the
holder's answer was accepted and written in place. It came in with
`8573e3cf17` (2026-11-27), which first read the answer of a function the holder
hands through its contract (`handedAnswer`); before, the answer was the lost
one and the push was refused as `unknown`. #2864's fix (`Fn.hands`) widened it
to functions the holder knows.

The cause: where the caller reads the answer of the callback's function
parameter off the function that is there, it applied only the facts of the
callback's contract that store the answer in a cell (and hand it to a function
a holder runs). `Fn.ans_escapes` (a `Queue`, a `Deferred`, a fiber, a top-level
value, unknown code) was judged only as an escape of what the holder hands at
`k`, which is the function's cells, not a cell it makes when it runs. Kernel §6
rule 2, *What the known function says of that answer*: one rule,
`Frame.answerHeldElsewhere`, maps every fact the contract states of that
answer onto each cell the caller reads of it.

The class audit found two more: a callback that handed `k`'s answer to its
other function parameter, given `keepTop`, which keeps it (`answerOfParam` read
the answer of an own parameter at an inner use as the lost one, under another
name than the reader's); and, from the adversarial review, the same callback in
a record, a `Maybe` or a tuple, judged only at `top` (a callee's `held` use now
applies the hand-on fact as a holder's does).

Fixtures: `run/KnownFnAnswerEscapesLive` (17 pushes, each refused) and its dead
twin `KnownFnAnswerEscapes`; `browser/inline/RecordKnownFnAnswerEscapesLive`
and its dead twin, the record form.

**What I learned**

A fact about a function's answer has two halves: the judgment where the
function meets its holder, and the read where a caller names the cells of the
answer. A fresh cell has a name only at the read, so a fact judged at the use
(`judge`'s `escapeAnswer`) lands on another name than the read's unless the
keys agree; applying the fact at the read is what makes it independent of the
keys. The cost on generated probes: `Fn.ans_escapes` is a fact of the answer,
not of one run, so a callback that lets one run's answer escape and answers
another run's is now refused.
