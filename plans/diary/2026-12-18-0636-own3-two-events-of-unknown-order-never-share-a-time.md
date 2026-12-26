## 2026-12-18 06:36 CET — own3: two events of unknown order never share a time

**What I did**

- #3020 (blind round IM): one call that makes two writer fibers of one cell (a race, a helper that
  spawns both, nested helpers, a method, an applied lambda, a callee that spawns the caller's
  closures) ran both writers at one clock time. The renewing one's store-back took in the other's
  unstored in-place write as its own (`isOld`), and its read of the written contents was no later
  read. Accepted, TRAP in place. It was accepted before #3015's fix too (b7ead4e2de, f08539ac7a).
- Kernel §5.3 amendment: two events whose order the walk does not know never share a time and are
  never read as one chain; where the order is unknown, every order is judged. Each writer or reader
  run takes a time of its own (`freshTime`); the code after a switch point is later than its runs;
  the fixed point's state names no run time (`cellAtoms` with `since`); runEnd no longer holds the
  reserved time.
- What the first build broke, and the fixes (each a tie that had hidden a conflation of ways): a
  later played park read the value at the call, joined, with a name a writer's store-back had renamed
  unrenamed (`oldAsIn`); a writer the call makes ran at a park before its fork (`Play.writers0`); the
  call's other operands were judged after the plays (`others_at`), and a closure the call forks whose
  captures are all writers the call made is no other operand (it is judged where it runs).
- #3021 (blind round IL): `publishMoments` scanned every held answer per run kind per park, and
  `everyDraft` searched the list once per draft: quartic in a chain of lambdas over function
  parameters. A per-draft latest park and a one-pass `noteDrafts`; n=600 ReleaseFast 3.8 s -> 0.18 s,
  same verdicts. A perf scenario pins it.
- Fixtures `run/CellOneCallTwoWriters` and its live twin (13 shapes).
- An exhaustive small-scope generator (`ex.mjs`, 10 112 programs, live and dead twins): head 178
  TRAP, after 0; no dead twin changed.

**What I learned**

- The four holes of a week (#3010, #3015, #3020 and this one's later-park and fork cases) were all
  ties. A tie hid two kinds of thing: real unknown-order races, and conflations of exclusive ways (a
  join with the no-run way, a writer at a park before its fork) that only mattered once the races got
  times. Breaking the tie exposes the second kind as precision losses; each needed its own fix, and
  the code reviewer found the ones the corpus did not.
- The blind tester, given only the rule text, wrote 7 528 programs and found no hole; its precision
  findings (atomic writers in `forEach`/`raceAll`, record sub-paths) were there before.
