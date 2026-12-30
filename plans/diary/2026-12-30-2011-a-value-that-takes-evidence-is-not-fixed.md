## 2026-12-30 20:11 CET — a value that takes evidence is not fixed

**What I did.** I finished #3377 on the manager's decision on #3374.
- A top-level value whose body runs at its read (a thunk, or an
  `applied` function) is not fixed by §14.3 rule 3 (the amendment is
  dated 2026-12-30).
- Each read gets fresh copies of its method classes. The value's own
  evaluation is joined as a class of the read's own, seeded at the level
  the solve gave it. `Effects.run` solves again while a seed rises. The
  first form joined the evaluation class itself, and the reviewer's
  `p7` stayed refused. That class flows from the scheme's generic
  method classes, so one reader's pure demand reached the scheme.
- The interface publishes the evaluation's level and whether the body
  runs at the read. A body that only calls `Debug` is `debug` in every
  module, and `ofImport` is no longer called per reference.
- An `applied` function is covered: release keeps its read, and a pure
  function cannot read it when it is impure.
- New fixtures: `run/ThunkReadersApart` and `run/ThunkReadersApartImported`
  (the reviewer's `p7`/`p9`, accepted), `run/ThunkCellPerEvidence`,
  `run/AppliedReadRunsEvidence`, `check/bad/AppliedReadInPureCallback`,
  `run/ThunkReadDebugInPureCallback`, and two class-only cases in
  `run/ThunkReadRunsEvidence`.

**What I learned.** The decision's cell argument says that reads that
share a cell pass the same evidence, "hence the same instance type".
That is false for a method of a parameterised type: `make : Int → Box x`
is one function for every `x`. So `zeroV` read at `Box Int` and at
`Box String` gets one `Box` and the cell inside it, and a `String`
read sees the `Int` written. It is the hole in the type rule and the memo,
not the classes: it predates this change, and I opened #3415 for it.
For the effect classes the argument holds: a function read out of a cell
is unknown code to a pure function, whatever its class.

**After the review.** The adversarial reader found two holes that the
unfixing opened or left. When a fixed class joined the reads, the
value's own `sync` demand reached its methods. Without that join, a
method that suspends was accepted at a read and miscompiled (`NaN` in
development). Each read now puts a `sync` demand of kind `read` on its
copy of each method (`build/bad/ThunkReadSuspendingMethod`). An
`applied` function in value position runs its body at the first call,
and the read's type stayed pure. Now that type's class calls the
methods too (`check/bad/AppliedReadInPureCallback`'s `t2` and `t3`,
and `run/AppliedReadRunsEvidence`'s `t0`). The memo has one slot, so
"once per evidence" holds only while consecutive reads pass the same
evidence. The rule 3 text and `run/ThunkCellPerEvidence` now say so.
`ThunkReadersApart` and its imported twin logged to stderr, which the
harness does not compare. They now count on stdout, so master's
release fails them.

A second reader found that this demand, and the join into the code
around the read, took every method the read hands over. So a method that
the body only puts into a lambda that it returns, or into a list, was
refused, although master runs those programs correctly. Now a read joins
only the methods whose generic class reaches the evaluation class in the
last solve (`ThunkReads.calledMask`). An interface publishes them for the
first 16 evidence positions. An `applied` read joins them into its own
type only, so a read that is never called runs nothing
(`run/ThunkReadHandsMethodsOn`).

`cache_test` then caught one more defect. The `runs_at_read` bit followed
the body's shape, so `h = maxOf` rewritten as a block moved its
importers. Now the bit is set only when a read of the value does
something: its level is above pure, or it calls a method. A second
review of the precision change found no defects in about 45 generated
probes. The ownership sweeps of this head and its base (four
generators, 20 shards, with the oracle) give the same verdicts. The
only differences are this PR's new fixtures and timing on the runners.
