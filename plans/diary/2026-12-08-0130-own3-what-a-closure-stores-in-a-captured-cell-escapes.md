## 2026-12-08 01:30 CET — own3: what a closure stores in a captured cell and answers escapes

**What I did**

- Fixed #2831, a soundness hole of ownership v3 in the shipped `browser-inline` build: #2829's
  class with the cell captured instead of handed. A closure that stores a list it made in a cell
  it captured and answers the same list (`g = λ⊤ → (l = [ 9, 9 ]; Ref.set r l; l)`), run where
  the frame shares the capture instead of following it, gave the caller an answer it wrote in
  place while the cell still held it. Holders: one whose other operand holds the cell, a renewal
  that also names the closure's own parameter, a captured maker, a partial application,
  `runAns f = ( f ⊤, f )`, a fold over a list of closures, `Maybe.map (Just g)`, `Result.map`,
  `Task.timeout`, a closure run by another closure, a fold that feeds the answers back.
- When it came in: the `hold g r` form is accepted from b7b23c6ba5 (2026-11-20, "let a closure
  write a captured cell's contents under v3", which brought `captureCells`); at 0940798446 every
  form is refused. The fold and captured-maker forms came later, before c7ed69d677. #2829's fix
  changed nothing for this class: c7ed69d677, f7fa740035 and b957b7382c give the same TRAPs.
- Cause: #2829's amendment said a capture's renewal need not be counted because the frame follows
  captured cells. It follows one only at a call that runs the closure within, with no other holder
  of the cell and a renewal of captures, own cells and `outside` only (`capturedSrcs`); there the
  version names the closure's fresh cell by the answer's own name. Everywhere else
  (`captureCells`' other branch, `flowCode`'s top and lost uses) the renewal is shared and reads
  `outside`, and `flowStored`'s `.fresh => {}` relied on an escape that `storedInParam` gave only
  for own parameters.
- Fix: `Frame.followed_caps`, by the use's key, the code and the capture: true where
  `captureCells` followed the capture there, false where any judgment of that use shared it.
  `storedInParam` now counts every capture without a true entry. A use the walk never judged
  counts the capture: the default is the escape.
- The lane's adversarial reviewer found a hole that the fix did not reach and that was there
  before: a function hands the list it made to a function it is handed or captured, which stores
  it (`handTo s = (l = [ 9, 9 ]; s l; l)` run by `Maybe.map (Just handTo) λh → h (Ref.set r _)`;
  a closure that hands its list to a captured `λl → Ref.set r l`, run by a fold). Fixed in the
  same place: such a source (`Fn.supply`, `handsSrcOn`) reads as escaped where a holder runs the
  code; a direct call keeps judging it at its own use.
- Kernel §13 item 9: the capture sentence of #2829's amendment corrected, and a second amendment
  for both rules.
- Fixtures: `run/CellCaptureFreshThroughHolder` and its live twin (23 forms),
  `browser/inline/CellCaptureFreshThroughHolder` and its live twin (5 record forms). Every live form
  was accepted and wrong before the fix; the shipped page showed `7 7` where the copying page
  shows `9 7`.
- Evidence: `zig build gates` exit 0. v3 dumps of all 3 020 ownership roots identical before
  and after. The ledger (`--checkers=v1,v3 --roots=real`): 3 212 demands, 3 116 accepted, 96
  refused, before and after. Every live program of CR24 (11 TRAP), EN, ER (`f/` 13 TRAP, `g9` 98,
  `g4` 11), ET (`cg1`, `f1var*`, `fpg`: 71 TRAP; `f/`: 28 live), ES (`f/` and `fp2`: 3 TRAP), the
  lane's own 21 probes and the reviewer's 52 programs: refused. `run.mjs --mode=both`:
  `folds-callbacks` 30 300 (6 421 SAME, 23 879 REFUSED), `handed-back` 2 592 (all REFUSED),
  `dicts` 7 164 (971 SAME, 6 193 REFUSED), every `browser/inline` page 469 (439 SAME, 30
  REFUSED): 0 faults, the last lane's counts plus the two new pages.

**What I learned**

- "The frame follows it" is a fact about one use, not about a capture. A rule that leans on it
  has to read it at the use where the answer is read, and default to the escape where no judgment
  of that use said so.
- The dead twins that only drop the later read of the cell (CR24's, ES's) are refused now, as
  #2829's are (#2830): a shared cell's new contents can be read by any holder, so the answer
  escapes whether or not this frame reads the cell again. A fold that keeps two runs' answers
  refuses the first too, since one use names every run's fresh cell once.
- The machine was loaded (load 30–50): a timed check test (`writes 5000` in 10 s) failed once and
  passed on the next run; base and fixed binaries time the same.
