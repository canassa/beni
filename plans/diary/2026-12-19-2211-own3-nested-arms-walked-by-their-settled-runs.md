## 2026-12-19 22:11 CET — own3: nested arms walked by their settled runs

**What I did**

Fixed #3036 on the v3 review branch (blind round JL): a write that takes a
function (`Ref.update r λl → List.push l i`, also `Ref.modify`) and then an
`if` or `case` whose `then` arm holds the next level, nested n deep, took
1.3 s at depth 100, 10.9 s at 400 and 17.9 s at 600 (ReleaseFast), and a
`browser-inline` page with it 10.7 s before `OWNERSHIP CHECK TOO LARGE`.

perf could not open its events on this machine and gdb could only sample
by SIGINT, so I found the cause with rdtsc counters in instrumented builds.
The cell's version after each level is a join of the version below it and
the one before, so the masked read at the end holds about n²/2 atoms, and
each of the n writes walked it again. At each join `leavesOwnWalk` met every
atom of the arm below with the arm (`meet`, whose `ctxAround` climbed the
depth between the two arms and counted nothing), and `leafKeep` made the
whole run unique and thinned it again (two hash tables of the run). So the
work was n⁴ meets of n climbs each, the climbs uncounted, and the counted
part took 150 to 200 ns a unit at depth 400 because the runs no longer fit
a cache. Past the budget it got worse: each level of the unwinding met the
whole run once more.

The changes, kernel §8 and §9:

- Contexts carry Myers' skew-binary jumps (`Ctx.jump`); `ctxAround`,
  `compatible` and a new `ctxLca` climb by them, and `ctxAround` counts a
  unit for each four contexts it reads, as a path's climb does. Safe builds
  climb by the parents too where both are at most 64 deep.
- A join whose arm is a join of `case` arms at or below that arm, with a run
  that `uniqueThin` kept (32 atoms or more), keeps that run as it is: no
  meeting, no second pass (`Seg`, `armSettles`, `uniqueJoin`). Atoms of root
  0, which no meeting tags, are allowed in one run, or as `outside_atom` in
  a first settled run. A join walked through one such arm keeps no copy
  (`JoinKept.alias`), and a join whose run begins with its first arm's run,
  kept last, keeps only the rest (`seg_leaf`, `seg_join`).
- The join memo's key holds the write's context as the join reads it
  (`joinJudge`, `joinScope`, `scope_memo`): a write outside every arm the
  join can meet reads it as no write does, so the join is walked once for
  all of them.
- Past the budget `leafKeep` and the join loop do nothing.

The code reviewer found one blocking defect: a join of `&&` has arms of no
context, and `segsApart` read `ctxs[none]` (safe panic, release segfault,
20 run fixtures). Fixed. It also showed by reading that `uniqueTail` is not
idempotent (a name that takes another's place is compared with no later
one), so a settled run can keep a name a second pass would drop; the safe
check now allows a covered name or another reading of a kept name, as the
kernel's §8 already reads them. The blind tester found no fault in 2 700
programs; it found a pre-existing slow shape (chained wide joins, 3.3 s,
the same before), now #3039.

Evidence, base a9ae46a17e against the final code, safe builds unless said.
All 3 472 ownership roots dump the same. The fix lanes' exhaustive
generator (32 796 programs, `run.mjs --mode=both`): identical verdicts,
15 019 SAME and 17 777 REFUSED each, no TRAP, DIFF or CRASH (one plain leg
timed out under load and was SAME on a rerun); safe and fast builds agree
on all 32 796; a 2 981 sample on the last commit is identical. The scale
generator of #3036 (`gen/gen.mjs`: five write kinds, four forms, three
arm placements, five boxes, 50 to 800 deep, 1 220 programs): before, up to
43 s and 43 OOMs; after, each judged or a limit within 0.71 s alone, and
the only verdict moves are a limit becoming a verdict (179 judged, 44
refused). Root ledger: verdicts identical (1 685, 1 653, 32), v3 2 300.7 ms
against 2 320.2 ms with the type check 909.7 and 913.8 (quiet). IF, IH and
IL scale shapes within noise; JL's 5.7 s to 0.2 s, depth 800 22.2 s to
0.49 s; the page build 9.6 s to 0.21 s. Evidence directories (1 061): five
changes, all in #3036's own programs (two limits now judged, three limits
whose first line now says limit). Dicts 7 164, folds 7 500, families of
fix339 10 699 by dump and 3 405 multi-module by `check`, pages 688, JL
and JB generators 5 000: no change, no panic, no TRAP or DIFF. Warm against
`--no-cache`: 128 multi-module fixtures agree. test-perf v3: green but one
ratio (fibers that push, 1.43 against 1.38) that the base gives too on the
loaded machine (1.53 to 1.67). One check_test scenario expected the limit of
60 writes beside 10 000 reads 200 cases deep; with the jumps it is judged,
and the test now takes 240 writes, which still pass the budget by the
contexts each pair reads.

**What I learned**

- A unit tracks time only while the work fits a cache. The counted units
  of the old walk were right in number; what broke the budget's time was
  the run of n² atoms that each level hashed twice. The fix had to remove
  work, not only count it.
- An arena hides a quadratic: the leaf and join memos copied each level's
  whole run, and the process held 4 GB at a 256 MB bound. Keeping a join's
  run by its first arm's run turned the bytes limit into a steps limit at
  a tenth of the memory.
- `uniqueTail` keeps a name that a second pass would drop. Anything that
  reuses a kept run must not assume the pass is idempotent.
- A test harness that runs `dump` on every `.beni` of a directory compares
  two identical errors for a multi-module program: check that both sides
  printed a `total` line.
