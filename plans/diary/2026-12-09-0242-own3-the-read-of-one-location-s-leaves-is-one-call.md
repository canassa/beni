## 2026-12-09 02:42 CET — own3: the read of one location's leaves is one call

Worker `own3-speed`, issue #2746 (found by blind round DR), the second program.

**What I did**

- Could not get the two programs of the issue: they are in a cache directory of another machine.
  Asked for them on the issue, and made the second one from its description: a record of 250
  fields through ten calls of a function that writes each field.
- Tried eight forms of it on the review head. Six are judged. The two that are a limit have list
  fields and no name for a version (`init n ▷ step ▷ … ▷ step`).
- Measured the form that is a limit and its judged twin with every budget lifted. Both need 2.90
  million units. The form with a name for each version earns 4.06 million, the pipe 2.54 million:
  each name earns 128 units for each of the 500 locations of the record.
- Counted the calls of `leaves` and `leavesOwn` by the line of the call. `leaves` counted a call
  and then handed the read of a value of the walk to `leavesOwn`, which counted one more: 15 500
  double counts, 496 000 units. Made the read of one location one call. Kernel text first.
- Evidence: the chain needs 2.40 million units and is judged; a test at 230 fields is a limit on
  the base's code. Over the 3 046 ownership roots, 2.1 of 2.58 million walks need fewer units
  (18.8 % in all) and none more; each dump is equal but one root that is a limit in both.

**What I learned**

- A blind round's finding that names a file is not a reproduction when the file is on another
  machine. The description was enough for one of the two programs and not for the random one. Ask
  for the text in the first minute.
- Two forms of one program that do the same work can have two budgets, because names earn units.
  A limit in one form and a verdict in the other is a sign to compare what each earns before the
  work is examined.
- `addr2line` on a Debug build of the self-hosted backend gives a function name and no line, and
  the name can be the nearest symbol and wrong (27 000 calls went to `compatible`, which calls
  neither function). A count by the source line of each call site, put in by a script that
  rewrites the call sites, is exact.
- A tick in a function that only hands its work to another function that ticks is a double count.
  The list of functions that count a call in kernel §8 named both, so the double count was by the
  text; the text changes with the code.
