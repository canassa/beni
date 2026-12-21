## 2026-12-21 00:00 CET — own3: a function that comes back out of its holder

**What I did**

Fixed #3047 (a wrong acceptance) and #3048 (a safe-build panic) on the v3
review branch, both found by blind tester JU on 1fcd8c7078, and #3033.

The cause of both was one misreading. A source that names a parameter at an
answer of a function type says what the function captured, not that the
answer is the parameter. `hold x = λ⊤ → x` has the contract `res [π1@0]` at
a closure's location, and `Frame.identityCall` read that as an identity. So
`(hold w) ⊤` was the call `w ⊤`, `x0` the list it answered, and `x0 y` a
call of unknown code: the writer's write of its parameter was judged at no
holder. The same misreading handed `runK` a tuple as the function it runs,
and the safe build stopped in `checkSharedRun`. The identity reading is in the step 0
prototype (2cdaac2079, 2026-11-11).

The fix (kernel §6 rule 2, *A function that comes back out of its holder*):

- An identity at an answer of a function type needs the body's own fact
  (`Contract.exact`) or the build writing the call as its argument.
- `Contract.whole` names the parameter, a capture included, that every
  answer of the walked body is, whole. A caller that reads the answer as
  one function reads it as that argument, with its contract. Block v10.
- An argument at a parameter of no function type that only goes into the
  closures a contract answers is not sent to `top` at the call
  (`madeCaptured`); `heldOutTop` sends it there wherever the call makes no
  such closure, and `flowCaptures` at every use of the closure but a direct
  call that answers it whole.
- #3033: in `captureCells`' plays, the functions held below a capture meet
  their use at their `run` moment, as a direct call flows them.

So `(hold w) ⊤` is `w` again: its write is refused where the list is read
after and accepted where it is not. `runK (hold w)`, a closure answering
`( w, 0 )` and the other holders send `w` to `top`.

Fixtures: `run/HoldWriter{,Live}`, `run/HoldWriterCell{,Live}`,
`run/HoldTupleRunK`.

Evidence, head 1fcd8c7078 against the final code (safe builds):

- JU's faults: the 11 `hold` programs and 10 `hf` traps are refused;
  `hold.dead` is accepted and the same; the 48 `hp` panics are gone
  (32 refused, 16 the same).
- A class generator (`fix349/gen/cls.mjs`, 3 752 programs: 17 holders ×
  3 ways out × 13 writers and runs, live and dead): head had 252 TRAP,
  now every live twin is refused and no program traps.
- `tg.mjs` at a new seed: 2 000 programs, 1 724 accepted after repair,
  all the same.
- Root dumps: 3 472 roots, no real root changed. Five `run/Sanitiser*`
  fixtures changed: four summaries are more precise, and one has four
  more refused demands in functions refused already.
- The 1 347 evidence directories: 21 changed, all JU's own programs; the
  only panics left are #3045's (the type checker, in both builds).
- The exhaustive generator: 34 560 programs, the same verdicts at head
  and after (15 852 SAME, 18 708 REFUSED), no TRAP or DIFF.
- The fix lanes' families (cr51 gen1-3, two, ansgen, rtr, wpr,
  handed-back, 14 238 programs), 784 `browser/inline` pages, `dicts`
  and `folds-callbacks`: no TRAP, DIFF or panic. The 46 Worker pages
  fail in both builds of the sweep, at head too.
- The safe and the ReleaseFast build give the same verdict on 7 591
  programs. Paired ReleaseFast timings of 533 scale shapes: the same
  classes, the v3 time 1.01 of head's. The ledger: the same 1 685
  demands, 1 653 accepted.
- The code reviewer found no hole; the scans the fix added were not
  charged to the budget, and are now. The first charge walked every arm
  of each argument's join, so two chained joins 140 wide reached the
  steps limit early; only a location that can hold a function is asked
  now. The blind tester found nothing in about 4 800 checks.

**What I learned**

- A value's location and the value are two facts. A source at a closure's
  location names the cells the closure holds; reading it as "the answer is
  the parameter" turned a known writer into unknown code.
- A conservative fix (send the function to `top` where it goes in) closes
  the hole but refuses the dead twin; the precise one keeps the function
  as the value it is, and makes the call that gives it back the place where
  it can be lost.
- A charge is work too. A test that the budget counts must still be asked
  only where its answer can matter, or it moves a limit for programs it
  says nothing about.
