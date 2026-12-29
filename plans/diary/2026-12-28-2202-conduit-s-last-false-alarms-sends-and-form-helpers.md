## 2026-12-28 22:02 CET — Conduit's last false alarms: sends and form helpers

**What I did.** I fixed the last 22 refusals that the ownership checker gave Conduit on
`browser-inline` (#2987, #3299). Conduit now checks with no refusal: 359 of 359 demands are
accepted. PR #3290's Conduit pages build with nothing refused.

- A send gives up a construction one location at a time. Before, one record slot that the
  sender did not own (the session that the command captured) gave up every location of the
  message, and the new articles beside it too. A demand of a send now carries its location
  (`Demand.send_loc`). `noteSendBad` gives up the path to that location, under any argument of
  the constructor, and `Mod.builtAt` reads the paths. The own block is v19. The same change
  applies to a cell at two locations of one message: only the two locations are given up. Each
  Conduit article held the session's credentials, so the second case also blocked the feeds.
- A helper that applies its function argument under two constructors of one field
  (`Editor.updateForm`: `Editing form → Editing (transform form)`, `Saving …`) is not
  nonlinear now. Two locations below two constructors of one position are never in one value
  (`Loc.exclusive`). `runsTwice` reads held entries one constructor at a time.
- Kernel: §4.4 *One constructor of a value at a time* and rule 13 fact 2's *one location at a
  time*, both dated 2026-12-28. Fixtures: `SendSlotNotOwn`, `SendSharedBeside` and
  `UpdateFormTransform`, each with live twins. A new sweep generator,
  `bench/ownership-sweeps/sends-forms.mjs`.

**What I learned.** A send's parameter has the message's own type, not a type variable. Thus
each layout entry of the send is already one location of the message, and a per-location
give-up does not need a probe. My first design, which used probe demands, did nothing. A
body is walked once for each of its uses, so `noteCmdWork` saw the same bad path about 50
times. It now keeps each path once, and each comparison is a counted step.
