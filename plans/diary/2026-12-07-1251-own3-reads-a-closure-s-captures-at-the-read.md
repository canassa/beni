## 2026-12-07 12:51 CET — own3 reads a closure's captures at the read (#2779)

**What I did**

- Found when #2779 came in: the live program is accepted on b3e7f99705 (2026-11-20),
  e22c75218e, 52a2c39378, 06af70bcfc, b2328fef22 and a076ad924a. It was there since cells
  and the run-within read landed.
- Found the cause. A later read (§5 test 4) is judged once the walk is over. A `Read` of a
  closure keeps the closure node, and `reach` reads its captures through `capVal` →
  `cellsNowIn`, at the cell's latest version when the read is judged. A later `Ref.set`
  makes a version that holds the new contents only, so the read of the old contents is lost.
  `Ref.update` "refused correctly" only because it reads the old contents itself.
- Fixed it in `Frame.readCapsNow`: each read made by `readAll`, `readNoSlots` and
  `readBy` also reads each capture (of each closure in the value) that holds a tracked
  root's part, at the read. Kernel §13 item 5 has the amendment.
- The adversarial reviewer found two more holes. I fixed both:
  - The first version kept those reads out of the contract. Then a helper that runs such a
    closure and then stores into its parameter's cell published no read of `π1◆`.
  - A chain of more than 16 closures dropped the read. Past the depth the walk now gives up.
- Fixtures: `run/CellClosureReadAtStore` and its live twin, with nine forms, and
  `browser/inline/CellClosureReadAtStore` and its live twin, the record form. Before the fix,
  each live form was accepted and gave the wrong output.

**Evidence**

- `zig build gates` exit 0.
- v3 dumps of the 2995 roots: no verdict changed outside the four new fixtures. Five roots
  publish more read or escape marks in a summary.
- The ledger (`--checkers=v1,v3 --roots=real`) is the same before and after: 3158 demands,
  3060 accepted, 98 refused.
- Sweeps, `--mode=both`, 0 faults:
  - folds-callbacks, 30300 programs;
  - handed-back, 2592 programs;
  - dicts, 7164 programs;
  - the 460 `browser/inline` pages;
  - EF's `rl` sweep, 440 programs, every live refused and every dead SAME;
  - EF's fault programs;
  - a class audit of 432 programs (writers × runners × stores), every live refused.

**What I learned**

- A closure node is the one value whose atoms change after it is made: `capVal` reads the
  latest version. A record that keeps a closure for later must read its captures where the
  record is made. The comment in `leaves` says "a value never changes once it is made", and
  that is false for a closure over a tracked cell.
