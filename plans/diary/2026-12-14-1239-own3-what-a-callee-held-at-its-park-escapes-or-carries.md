## 2026-12-14 12:39 CET — own3: what a callee held in a cell at its park escapes or carries up

**What I did**

- Fixed #2992 (blind round HQ), a wrong acceptance under `--ownership=v3`: a callee stored a value in
  the cell it was handed (`Ref.set r l`), parked, then stored another (`Ref.set r [ 9 ]`); a reader
  fiber, a `Log` sink or a `Task.soon` callback that held the cell read `l` during the park and kept
  it, and the caller's later `List.push l 7` was accepted (in place `1,2,7 1,2,7`, copying
  `1,2 1,2,7`).
- When it came in: de8e09e365 (2026-11-21, #2592's amendment, "let the holder judge a value a body
  stored before a switch"), confirmed by building it and its parent from `git archive`: the parent
  refuses the minimal program (`escaped`), the commit accepts it. cb4b32d58a (a reader shares
  nothing) is not the cause: its parent accepts too.
- The cause: at a switch point with no operand that reads the contents, the body only noted what it
  stored, for its own later writes (`flag_p`) and the mark. The caller compared its holders with
  the versions before and after the call, and after a renewal neither held the value.
- The rule (kernel §13 item 12, *What the body stored*, amended 2026-12-14): what the body noted at
  a switch point is a source of its renewal marked `parked` (`Contract.Src.parked`, block version
  8). Every reader of a renewal reads it as stored, so it escapes where the caller's cell has
  another holder or is not followed, and through function values and holders. A caller that follows
  the cell makes no version of it (`expandHeld`): for a root it made the mark revokes every writer
  and reader; for its own parameter or capture it notes the value as held at the call
  (`parkedAtCall`: `flag_p` on a later write, and its own renewal carries it up).
- The first version kept the parked values in the caller's version after the call: the gates
  refused `run/CellParkedMoved` and `run/CellParkedOutside` (accepted fixtures), so I replaced it
  before pushing. Documented pessimism left: a closure that a holder runs and that parks one of its
  own parameters in a captured cell shares that cell.
- #2991: `Contract.joinFn` now gives the walk up loudly on an arity or layout mismatch (as #2979 did
  for `Contract.join`) instead of keeping one side's supply; a unit test calls the join.
- Fixtures: `run/CellStoredParkRenew` (accepted, same golden) and its live twin (24 refusals: helper,
  callee's answer, `Ref.modify` answering it, closure, other module, second level, method, sink,
  `Task.soon`, record, pair, nested list, `Ref.update`, each arm, second call, recursion, `List.map`,
  `Log.span`, partial, queue, `Deferred`, cell of cell, keeper, `Task.par`);
  `browser/inline/CellStoredParkRenew` and its live twin.
- Evidence: gates green; v3 dumps of 3 405 roots: the only verdict changes are the new live
  fixtures (25 writes accepted → refused); the ledger's verdicts are unchanged; 0 TRAP/DIFF on HQ's
  fixtures (101), its families (412), my grid (`grid.mjs`, 2 400), `wpr.mjs` (2 000), GZ's ford*
  (15 108), `sp.mjs` open profile (4 400 repaired), the corpus's 283 multi-module fixtures,
  `handed-back` (2 592), `dicts` (7 164), `folds-callbacks` (30 300) and every `browser/inline` page
  (761; its PLAINFAIL and BOTHFAIL pages are so on the base too). One adversarial reviewer, two rounds (541 oracle runs on the final design):
  no wrong acceptance.

**What I learned**

- "The holder judges it" (#2592) was right for the body's own later write, and wrong for what
  another holder kept: a mark says that a value was held across a park, not which one. The value
  must travel with the renewal, but a followed cell must not hold it after the call, or every
  caller with no other holder pays for it.
- A green filtered run is not the gate: the first design passed every new fixture and HQ's 101
  programs and still broke two accepted fixtures elsewhere.
