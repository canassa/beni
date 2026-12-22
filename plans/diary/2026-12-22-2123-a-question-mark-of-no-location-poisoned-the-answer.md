## 2026-12-22 21:23 CET — a ? of no location poisoned the answer

**What I did.** Fixed #3082 for the landing of #2585: a `?` whose operand
has a type with no location (`Result String Int`, `Maybe Int`) made every
success location of the function's answer `outside`. Such a type's place is
`cross` (`Place.zig` clears a constructor's head when it holds nothing), so
`Mod.trySuccess` said null and `tryFailure` answered the scrutinee itself,
`v_outside`; `finish` joined it into every entry of the answer. The failure
is now read off the answer's place: `Nothing`, or `Err` of the scrutinee's
error. Kernel §6 rule 6 is amended. Fixtures `run/TryNoLocationAnswer` and its
live twin; generator `bench/ownership-sweeps/try-no-location.mjs` (2 974
programs).

**What I learned.**
- The generator on GitHub's runners: 1 064 programs go REFUSED → SAME, all
  dead twins of the seven no-location operands, 152 each; the control with a
  location (`Result String (List Int)`) moves by none; no live twin is
  accepted. The exhaustive `ex.mjs` (34 560) has the same verdicts before and
  after, 0 TRAP, DIFF or CRASH; ReleaseSafe and ReleaseFast agree on all 37 534.
- Over the 3 491 ownership roots no verdict changes: 27 summaries lose an
  `outside` source and nothing else. So the fix wins user programs (finUse's
  p4 final now builds and prints the same) but no root site. The ledger stays
  316 of 319.
- The dead twins that stay refused are the control's too: a default that is
  the record the callee may update in place (`withDefault (f m0 k) m0`).
- With one shard, `sweep.yml`'s merge job fails: the artifact has no
  `shard-0/` folder, though the script passed. Download `shard-0` instead.
- `zig build gates` on a loaded azathoth failed only `check_test`'s step
  budget case `locals-after-limit.dead` (10 s guard, #3064, #2737). It takes
  about 9 s under load with the base's beni and with this one alike.
