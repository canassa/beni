## 2026-12-12 10:33 CET — own3: a check re-reads a kept read with the step's contexts

**What I did**

- #2972: every safe beni (the gates' compiler and the LLVM ReleaseSafe build users get)
  panicked in `checkOtherLeaves`: "the atoms that a call kept for an operand's location are not
  what a new read finds". Code reader CR36 found it with a chain of six value-giving `if`s and a
  call `two a b c` that writes two operands and reads the third. Blind round GL then found it in
  1 077 of 1 500 generated form validators (a record of lists through such lines).
- The cause: the safe-build re-read runs inside a check (`quiet`), and that walk tagged no arm's
  context at a join, so that it builds no meeting (kernel §9). But two later rules key a run by
  the context. `uniqueTail` (#2962, 973600825c) keeps one of two names of a cell only in one
  context, and `fewReadings` (#2965, 9473a8264f) groups the readings of a name by context. So the
  re-read merged and thinned atoms that the step kept apart, and the sets differed. Bisected with
  safe builds: the record shape panics from 973600825c on, not on its parent; the list chain from
  9473a8264f on, not on its parent.
- The fix: a walk inside a check tags contexts as the step does, but only through meetings the
  frame already has. `meet`, `meetArms`, `joinParts` and `meetPath` look the meeting up and build
  none (`quietMiss`). `checkOtherLeaves` and `checkSharedRun` now compare the atoms with their
  contexts (`sameAtoms`), and a missed meeting fails them. All of it runs only where `quiet_n` is
  not 0, which is in safe builds only, so no ReleaseFast verdict can change.
- Kernel §9 (the table row of the quiet checks, the two rows of the checks) and §8 (*A run keeps
  few readings of a name*) are amended. §8 also answers CR36's U1. After `copyAtoms` through a
  root, the kept readings can be apart from a `y` that a dropped reading is not apart from. That
  answer is still true: each reading is of one cell, and one root's claim is enough to tell two
  cells apart (§4.4).
- Fixtures: `run/KeptReadChainOfIfs` (chains of 6, 20 and 60, and a record operand),
  `run/KeptReadRecordChain` (GL's shape, accepted) and `run/KeptReadRecordChainRefused` (the
  shape that panicked from 12-11 on). `checkSharedRun` is not reachable with such a run: its
  runs hold only fresh, decoded and outside atoms, which have no readings.

**What I learned**

- A check that compares sets must compare under the key that the step uses. Making it "ignore the
  contexts" did not make the two walks equal, because the context also decides what the step
  merges and keeps.
- A mutant that changes the context of one kept atom now panics on all three fixtures. The old
  comparison ignored contexts, so it could not see that change.
- `beni check` writes a `.beni-cache` into its working directory. Running it inside the corpus
  left `tests/corpus/run/.beni-cache`, which the corpus harness then read as a fixture.
- The gates' 10-second timing tests fail when the machine is loaded (load 45 on 32 cores). The
  quiet tagging makes the safe build of `keep 400` about 5 % slower (9.2 s against 8.6 s under
  that load).
