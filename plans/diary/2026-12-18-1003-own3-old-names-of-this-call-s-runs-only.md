## 2026-12-18 10:03 CET — own3: old names of this call's runs only, and no shorter writers list

**What I did**

- #3022 (code reader CR51, a regression of #3020's fix): `oldAsIn` took every name the cell
  held old in the state after a park and matched it to the value before by the cell alone
  (`root`, `path`, `e`). After an `if` or a `case` whose one arm pushes onto the cell's
  contents in place with nothing stored back and whose other arm renews the cell, the
  cell holds the name live from one arm and old from the other. A call that parks, forks
  and parks again then made the live name old from the other arm's time, and the push was
  accepted (in place `1,2,5`, copying `1,2`). Now only a name whose `dead` is later than
  the call's time before its plays (`Play.since`) is taken, and only the same name
  (`sameName`, which compares the arm's context). Kernel §5.3, amendment of 2026-12-18
  (#3022). Fixtures `run/CellOldInOtherArm` and `browser/inline/CellOldInOtherArm`, each
  with its live twin.
- #3023 (blind round IP): `playParks` hid the writers a call made by shortening
  `f.writers` for the run and restoring it after. The safe build tests that no held store
  shrinks (`heldGrew`), so a large frame panicked where the fast build refused.
  `runWritersFix` now takes the bound as an argument (`upto`). Fixture
  `run/CellWritersBeforeCallPark` (it panics on the safe build before the fix).
- The class sweeps. For #3022: every place in `src/own3/` that matches atoms by fewer
  fields than `sameName` or copies a `dead` from one atom to another. Only `oldAsIn`
  copies a `dead` across atoms. The other matches by cell (`sameCell`, `atomsReach`,
  `dropWritten`, `wroteBefore`, `staleAt`) ask whether two names can be one cell, which
  makes more reaches, not fewer, or kill a name only with a read of it at the same time.
  For #3023: no other place shortens, swaps or temporarily edits a store of
  `quiet_parts`. Each other shrink calls `heldEmptied` first.
- I extended fix338's exhaustive generator with joins: families E (caller), F (callee)
  and H (writer), each with `if` and `case`, empty arms, and CR51's callee shapes. It has
  20 230 programs. At the head: 11 081 SAME, 9 125 REFUSED and 24 TRAP, all of the CR51
  class. After the fix: 11 081 SAME, 9 149 REFUSED and 0 TRAP. The only change is the 24
  TRAPs, which are now refused.

**What I learned**

- A rule that copies the death of one name onto another needs the same arm and the same
  chain. The argument was about a store-back of this call. The code took every old name
  of the cell. The fix narrows the code to what the argument proves.
- Do not hide entries of a held store by changing its length, even for a moment. The
  safe build's monotone test catches it only where a held-bytes test happens during the
  hidden window, so only large frames find it. Pass a bound instead.
- `ex.mjs`'s join families found the CR51 class (24 TRAPs) with no knowledge of the
  cause. Before a fix, an exhaustive small-scope generator over joins is a good first
  step.
