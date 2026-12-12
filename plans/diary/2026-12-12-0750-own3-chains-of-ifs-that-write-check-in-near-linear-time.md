## 2026-12-12 07:50 CET — own3: chains of ifs that write check in near-linear time

**What I did**

- #2965: a chain `eᵢ = if c then List.push eᵢ₋₁ i else eᵢ₋₁` (or a record update in the arm)
  passed the v3 budget at 40 lines of lists and 20 of records. Measured first: the atoms of the
  n-th value grew as n³/3. Each old name was read through each later version on some way, so a run
  held one reading of a name per pair of roots (`via`, `via2`). The walk also re-walked every join of
  the chain at each line, and again for each write's later reads.
- Three rules in kernel §8, each an equivalence (no verdict changes):
  - *A run keeps few readings of a name* (`fewReadings`, applied by `uniqueThin` where joins,
    versions and call answers gather runs). It keeps witnesses that no pair of roots can make all
    apart, the readings no other covers in time, the highest ground, one old name, and three atoms at
    least.
  - *A join is walked once* (`join_memo`). This is per frame, keyed by the judge context.
  - *The later reads of a write walk each value once* (`reach_no`).
- Blind round GG's store chain (`if k > i then Ref.set r [ i ] else ⊤`) is the same kind of
  problem. Since #2964 each arm shares the cell again, so the cell's version is a join as deep as
  the chain. `readCapsNow` gave up at depth 64, which refused a safe module. It is now iterative
  with a visited set (§13 item 5).
- The `test-perf` pin uses `check` (exit 1 at a limit) against a list chain of 40.

**What I learned**

- The extra hashing of a second pass over every run cost real budget. `bench/corpus`'s
  `viewSidebar` passed its budget, and so did `run/RecursiveTypeOfCellsWalked`. Thinning belongs
  only where runs gather from many ways, not in every `uniqueTail`.
- A `leaf_memo` hit did not carry `leaf_wide` (found by the reviewer). Any cache above it must
  carry it.
- Records of 80 lines or more still pass the budget. A masked later read materialises the join's
  atoms, O(n) per pair, so the cost is O(n³). This is left as a follow-up issue.
- `run`, `check` and `test-perf` are slow to iterate on when the shared build lock is busy. A
  ReleaseFast build waited behind other lanes' gates for 20 to 40 minutes.
