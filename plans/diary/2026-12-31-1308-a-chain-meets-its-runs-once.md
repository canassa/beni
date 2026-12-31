## 2026-12-31 13:08 CET — a chain meets its runs once

**What I did**

- #3474: the owner accepted n² on chains of `case`s and asked for them to be fast. I profiled the
  200-line `Result` chain with perf and callgrind on the LLVM release build. No function is more
  than a fifth of the time. The largest are the meetings of an arm's run (`meetRun`, 19.8% of the
  instructions at 128 lines), the removal of repeats (`thinIn`, `uniqueTailIn`) and the
  tables of a run's places, whose cycles are cache misses.
- Three cuts, each a kernel §8 amendment. A call's kept argument atoms (`paired_memo`) are emptied
  at the outermost call: held bytes at 200 lines fall from 208 MB to 148 MB, with no change of a
  unit. A frame the module keeps the last 32 meetings of a run and the last 16 removals of repeats with their
  answers and units, and replays a hit (a safe build walks a sample again).
- At 200 lines: 5.91 G to 5.36 G instructions (−9.3%), about 8% less time, 257 to 210 MB of RSS.
  The units are the same, and the sweeps' verdicts are the same as master's.
- The climb test took about 3 s. A hidden `check --walk-budget` lets it run a small program at a
  budget of 2²², with a shallow control that is judged.

**What I learned**

- Instructions do not tell the cost here. The table of a run's places was 3% of the instructions but
  17.5% of the cycles, from cache misses in runs of thousands of atoms.
- An exact memo of a run catches less than its repeat rate promises, because its own copies
  and compares cost memory bandwidth. 79% of the atoms met were repeats, but the gain was 10%.
- A cut that removes a copy can cost more than the copy. A stack of slices in `markAtoms` cost
  10% more than one bulk copy and a pop on a chain of 1 000 pushes, so I reverted it.
- A large factor needs the shared history of §8.1 (candidate (a) of
  `plans/shared-runs-readers.md`). The memos do not change that, because each line still reads
  its history once.
- With the cuts, the module budget of 2²⁷ binds first, from about 231 lines. Before, held bytes
  bound from about 226 lines. Held bytes now bind from about 266 lines.
- Memos kept by each frame made a walk of many lambdas hold more, and counted capacities that
  differ between wasm and native. The review found both. The memos are the module's now, and
  each slot counts at a written-out size.
