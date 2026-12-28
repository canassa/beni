## 2026-12-28 23:22 CET — Measure a loan rule for cells

**What I did**

- Built the cell loan rule (#981, #2589, #3288) as a measuring spike behind the
  hidden flag `--ownership-cell-loans` (`src/own/Loans.zig`). Under the flag,
  item 11's refusal of a closure that writes a captured cell is lifted in the
  program's own modules, and a value read out of a cell may not be alive where
  another holder can run. Without the flag, nothing runs and nothing changes.
- Wrote the fixtures `tests/cell-loans/` (Accepted, Gate, Live, Holes, Other,
  Sent) and the proposed kernel item 14, marked *proposed, not decided*.
- Measured flag off against flag on: the corpus, the examples, the playground
  samples, the ux392 apps, Conduit, the Ball machine of #3290 and a GitHub
  sweep of about 94 000 generated programs. The numbers are in the draft pull
  request.

**What I learned**

- The rule as first stated is not sound. The first sweep found 65 programs
  that the flag accepted and that then wrote a value another holder could see.
  It needs five more conditions:
  - a loan is written in place only as the contents an update was handed;
  - after that write, the update runs nothing that can throw;
  - a value that holds one object at two places is not stored in a cell;
  - a module's constant is not stored in a cell;
  - a function's answer that holds one object twice counts as such a value.
  The second sweep found the last one.
- With these conditions, the rule refuses safe code that real programs
  contain: a cell's contents handed to an impure call such as `Schema.print`,
  `Ref.make` of a module's constant, `clock ()` inside an update, and an update
  function that is not core's and writes in place.
- Each sweep run must have a fresh tag. `run.mjs` keeps the verdicts that its
  output file holds already. A second run with the same tag judges nothing new.
