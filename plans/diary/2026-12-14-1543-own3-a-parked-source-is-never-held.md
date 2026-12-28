## 2026-12-14 15:43 CET — own3: a parked source is never held, and a parked write is judged in every frame

**What I did**

- Fixed #2995 (code reader CR45), two wrong acceptances under `--ownership=v3` that came in with
  #2992's `Src.parked` (8b13222b2e): both families are refused at a0d70a5354 and trap at 8c508e069d.
  - F1: `parkedAtCall` noted a closure's `stash r (Ref.get r)` as a parked source of the cell's own
    old contents (`π1◆ := fresh1 π1@1~`), and `selfRenew` read it as held, so a holder that may run
    the closure no time at all (`List.map []`, `Maybe.map Nothing`, `List.foldl`, `runIf False`)
    kept no old contents. Now `parkedAtCall` reads what it notes through `storedAt`, as
    `probeCells` does, and `selfRenew` skips parked sources.
  - F2: `closedSrcs`' `addSrc` compared four fields of a source, so a parked `X~` added first hid
    the held `X`. Now it compares whole sources, and a held copy wins.
  - Keeping the held copy then refused `run/CellParkedMoved`: `renewReach` reached through parked
    sources, so a reached location's held sources became held at the start. `closedSrcs` now
    reaches through held sources only, and closes each parked source apart, kept parked: the
    source itself (before the first run) and what its location holds after the earlier runs. The
    adversarial reviewer found the first half missing in my first version (a trap); fixed, with
    `run/CellParkedClosedFirst`. `parkedAtCall` reads the closed parked set under a many-run call.
- Fixed #2996 (blind round HS) in the same lane: the `flag_p` and `storesParked` checks ran only in
  a frame that follows some cell (`cells_any`), so a callee that parks on a cell another fiber
  holds and then writes what it stored was accepted where the caller does not follow the handle (a
  maker's answer, an unknown parameter, a method). Now they run in every frame. It predates #2992.
- Kernel §13 item 12, two amendments dated 2026-12-14 (#2995, #2996).
- Fixtures: `run/CellParkedSelfMaybe`, `CellParkedClosedRuns`, `CellParkedClosedFirst`,
  `CellParkedUntracked` and live twins; `browser/inline/CellParkedSelfMaybe` and
  `CellParkedUntracked` and live twins.

**What I learned**

- A bit added to a struct is a class of bugs: every reader that compares fields one by one, every
  reach and every closure over the struct has to say what the bit means there. Only renewals carry
  `parked`, which kept the sweep to some forty readers.
- A gate written as an optimisation (`cells_any`: "no tracked cell, nothing to judge") was wrong for
  a check whose answer for an untracked cell is "refuse".
