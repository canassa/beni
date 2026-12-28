## 2026-12-22 07:09 CET — own3: a version entry keeps an old name or one that covers it

**What I did**

Fixed #3058 (blind round KC) on the v3 review branch (PR #2585), head
2e3e86ab58. The ReleaseSafe beni panicked `a version entry lost its old
names` in `Frame.checkOldNames` from `applyAt`, and the ReleaseFast beni
refused the same program. The shape: `fa g = comp (Maybe.withDefault
Nothing g) g`, a local `lf pw = (_ = fa pw; h = pw y; _ = v.f h; h)` and
`apply lf (apply (if … then λq → List.push q 1 else λq → List.push q 2) _)`.

The cause: in the expansion of the call's result entry, `answerSrcs` lets
the stored answer of a handed function escape (`noteEscape(ans_start)`).
`escapeOnly` removes the repeats of that part of the run in place. The
part held the written list under its old name (`oldNames`) and, from the
lost answer of the same expansion, under a live name. The live name covers
the old one (`nameCovers`) and took its place before `applyAt`'s check.
The state was the pessimistic one (§8, *A run keeps each name of a cell
once*), so the release refusal was sound; the assertion was too strong.
The check now passes where the entry holds an old name or a name that
covers the first name the write made old (`SrcState.old_first`, carried
through the `held_lost` memo as `first`). Kernel §8 (dated amendment), §9's
row and §13 item 12 (e) say so. No verdict changes.

When it came in: the escape of a stored answer inside `answerSrcs` is from
f07978e2f3 (2026-12-10) and the check at `applyAt` from 102134e8e9
(2026-11-27).

Fixtures: `run/OldNameCoveredInEscapeLive`, `…TwiceLive`, `…CellLive` (the
safe beni panicked on each at head; now refused as the release beni
refuses), and the accepted twin `run/OldNameCoveredInEscape`.

Evidence: a class generator (`cls353.mjs`, 4 608 programs) panicked 88
times at head (all local, one module; valued and valueless constructors,
`case`, `?`, `Maybe.map`, lists, Dicts and cells); after, all 88 are
refused, every other verdict is the same, and the safe and fast builds
agree. KC's variants (8 592), fix352's and fix349's classes, JU's hf/hp,
`kc.mjs` and `tg.mjs` (2 000 each, repaired), the exhaustive generator
(34 560), the evidence directories (1 501), six thousand family programs
and the v3 dumps of 3 492 roots: no other change. The ledger, the scale
shapes and test-perf did not move. A blind tester (12 100 programs, 1 621
accepted, all SAME) and a code reviewer found nothing in the change; the
reviewer named a gap that was there before (#3059: a `held_lost` memo hit
can drop the `written` and `olds` facts).

**What I learned**

- A check that runs "before the repeats go" must name every place where
  they go. Repeats also go inside an expansion, when part of the run in
  work escapes. Stating what the rule keeps (an old name, or a name that
  covers it) makes the check correct wherever the repeats go.
- A class generator must reproduce the fault before it can show the fix.
  My first generator had a join condition that read no target, and the
  head did not panic on any of its programs. When the condition read the
  target (`List.length t > 3`), it found 88 panics.
