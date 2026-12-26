## 2026-12-23 05:01 CET — A captured list has no own cells for a taken row

**What I did.** I merged #3092 into #3106 and ran a second adversarial review of the fix for #3100.
The review found a hole in the exception itself. The earlier entry of today says that a parameter, a
capture or a local has cells that a `taken` row's obligation covers. That is wrong for a capture.

- A closure that pushes onto an element taken out of a list it captured, run twice, was accepted. In
  place, its second run saw the first push.
- So was a closure whose element another capture held and read after.

A capture's cells belong to the outer frame, which holds them through other names, and a closure can
run more than once. The answer: `Frame.takenOwn` reads a capture's run whole, as it already did for an
answer. The kernel's §6 rule 10 paragraph now says so. It also names the two ways a body breaks the
row's obligation: it reads the position again before it puts a new value there, or it reads the list
through a holder it made before the call.

I added fixtures:

- `run/TakenCapturedWritten` (refused).
- `run/TakenCapturedWrittenDead`, the safe twin. It is refused as `captured`, as the same write through
  a pattern already was. I pinned it as a precision gap in #3093.
- `run/TakenHoldsWrittenSpread`, which pins v3's verdicts on TakenTree's pushed, spread and rest shapes.
  TakenTree's golden is still the v1 report after #3092 (that PR removed v2), so nothing there needed a
  new blessing.

The sweep has two additions: a `capture` way to reach the row, and an `again` family (2 816 programs).

**What I learned.** A capture is not a parameter of the frame that judges the closure. A caller
discharges a parameter against what it handed. A capture is discharged by nobody, and the closure's
runs repeat. The first review's case (a function's answer) and this one both come from the same wrong
assumption, that a root kind "is the frame's own". Only a parameter and a root that the frame made are
its own.
