## 2026-12-21 23:09 CET — own3: no function reaches a value unmet; a lost answer walked once

**What I did**

Fixed three issues on the v3 review branch (PR #2585), found on 078ddd71a8:

- **#3052** (code reader CR59, a wrong acceptance). `Frame.mention` returned
  at once for any join, trusting that each arm met `top` where the join was
  made. Only a `case` read as a value does that. A join read as an
  identity's argument (`myId (if c then w1 else w2)`, older than #3047), the
  closures `madeOf` makes for a contract that answers two lambdas (`sel n x
  = if n > 0 then λ⊤ → x else λ⊤ → x`, new with #3047) and a join a `whole`
  contract answers (`(hold (if …)) ⊤`, new with #3047) reached a list, a
  record or a cell with writers no use had met; read back and run, their
  write of a list read after was accepted (`1,2,191` for `1,2`). The
  identity route traps at b4582ce330 (2026-12-18); the other two came in
  with #3047.
- **#3053** (CI). `CellStoredWrittenBeforeParkLive`'s `helperSleep` read the
  cell during a 20 ms sleep, so on a loaded runner the read landed after the
  next write. The order is now the program's: a yield handshake one way and
  a sleep-loop handshake the other; the sleep stays the switch point.
- **#3054** (blind round JY). `Frame.heldLost` read the lost answer of a
  function held in a record field inside itself, one level deeper each time
  (`y = g (g [])`, then `o.run y`), and the depth was in the memo's key, so
  the check never ended. A lost answer read inside its own walk, past a
  depth of 32 or past the budget is now the use's lost answer.

The rule (kernel §6 rule 2, *No function reaches a value unmet*): a value
reaches a value position at one place, `mention`, and a value that holds
functions is trusted there only by a positive fact. A construction's parts
are read as values. A join carries `Node.met` only where `caseOf` read its
arms as values (kept by `cellsNow`); any other join meets `top` at
`mention`, each arm that can be a function, whatever the join's place (a
cast puts a function at a constructor's place). An identity's argument read
at another type meets `top` before it goes into a value of no claim. Safe
builds check, at each value position and at `heldOutTop`'s own-parameter
case, that each closure and own function a join or construction holds met
`top` (`checkMet`, `Node.topped`). `fnLike` keeps its answer on the join
(`Node.fn_like`), so a DAG of joins is read once per join.

Fixtures: `run/JoinWriterHeldLive` (seven routes, each TRAP at head) and its
accepted twin `run/JoinWriterHeld`, `run/JoinWriterCastLive`,
`browser/inline/JoinWriterHeld{,Live}`, `run/HeldLostAnswerCycle`,
`…TwoFields`, `…RunOfG` (each never ended at head).

Evidence, head 078ddd71a8 against the final code (ReleaseSafe unless named):

- The class generator of this lane (producers: `if`/`case` over 2 to 4
  writers as a value, an identity's or a generic's argument, captured, made
  by a contract answering lambdas, answered whole, under `?`; holders: list,
  record, tuple, `Maybe`, `Dict`, `Ref.make`, `Ref.set`, a closure, a
  fiber's answer; ways out, writers and targets crossed), 1 920 programs:
  head 140 TRAP, 185 SAME, 1 595 REFUSED; now 1 920 REFUSED. The 185 are the
  dead twins of the unmet-join producers, refused as a single writer there
  always was.
- CR59's programs: 9 TRAP at head, all refused now. fix349's class
  generator (3 752), JU's `hf` (240) and `hp` (504), `tg` at a new
  seed (2 000, 1 700 accepted after repair): the same verdicts as head,
  every accepted program SAME, no TRAP or DIFF.
- The exhaustive generator, 34 560 programs: the same exit and diagnostics
  as head on the safe and on the ReleaseFast build, 0 panics.
- v3 dumps of 3 488 ownership roots: the same as head but for the ten
  fixtures this work adds or edits. The ledger of the 33 real roots
  (ReleaseFast): the same verdicts, v3 3 203 ms at head, 3 141 now.
- 1 404 evidence programs: only the 20 CR59 fault programs change; 0
  panics. JY's `heldlost` programs all end under a second. A sample of
  13 577 programs of the family generators (`two`, `ansgen`, `rtr`,
  `wpr`, CR51's gen1 to gen3, `handed-back`, `dicts`,
  `folds-callbacks`) and 9 572 of JK's and JL's `eager` families: the
  same verdicts as head. JB's `seq`, `seq2`, `seq3` and JK's `bind`
  and `cx`, 1 000 each, repaired and run: every accepted program SAME, but
  13 of `cx`, which v3 judges as head does and which print differently
  from run to run at head too (their fibers race wall-clock timeouts).
- Safe and ReleaseFast verdicts are the same on 3 211 class programs. The
  118 scale shapes of IF, IH, IL, fix347 and HZ (ReleaseFast, `--no-cache`):
  the same classes, v3 22 969 ms at head and 22 646 now. 128 multi-module
  fixtures: warm and `--no-cache` builds agree. `zig build test-perf`: 43
  scenarios green, the ownership ones among them; two type checker scenarios fail, the `?` default
  step (ratio 3.95, the same at head: 452 and 1 987 ms) and a run of the
  obligation rows that exited 255 on the loaded machine.
- A code reader and a blind tester on the first version found nothing; a
  second code reader found the place gate's hole (a cast), fixed here; a
  second blind tester found nothing (2 164 programs, 137 timed checks).

**What I learned**

- A mark that says "the arms met a use" must be set by the producer that
  knows it, and every other producer must default to "not met". The old
  code had the default the other way round, and three producers that came
  later each inherited the wrong default.
- A depth cut that answers "it can" is not free: when "it can" means "send
  every arm to `top`", the pessimistic answer costs one `flow` per path in a
  DAG. Memoise the question on the node instead, and let the budget bound
  it. Two intermediate versions failed here: a place gate (wrong with casts,
  which a second code reader found) and depth cuts of 8 and 64 (a chain of
  `case` reads and cr57's record probes reached the budget).
- The dead twins of the join probes are refused now, as a single writer in
  the same place always was: a writer that meets `top` writes a parameter no
  holder judges.
- On this machine the LLVM ReleaseFast build was killed by earlyoom six
  times before one attempt got through.
