## 2026-12-19 16:11 CET — own3: a store between two of the holder's values

**What I did**

Fixed #3035 and #3034 on the v3 review branch.

#3035 (blind round JK): a frame called a function it could not see (its
function parameter, or a closure's capture, also handed to `List.foldl`,
`List.map2`, `Dict.foldl` or a helper) with a cell and a list it made. The
caller handed `setT c x = Ref.set c x`. The frame then pushed the list in
place and read the cell: `1,2,9/1,2,9` in place for `1,2,9/1,2`. The tester
read the cause as "nobody charges the store". That is half right. The frame
already says what it handed (the draft's supply) and that it writes it later
(`Fn.rewrites`), and its caller judges the known function against that with
`keepsOwn`. But `keepsOwn` read only the escape flags. Since the cell work of
2026-11-20 (0940798446), a store into a cell parameter is a renewal
(`Contract.renew`), not an escape, so a store never counted as keeping. Before
that commit `cellstored` set `flag_e` and the program was refused. The fix
makes `keepsOwn` read a renewal whose source is a handed value (a parameter,
an answer, a held function's answer, a `twice` cell) as keeping. Evidence
already reads it so (`keeps = escapes or renews`). A renewal that puts back
what the location held is not keeping (the reviewer's state-record case).
Kernel §6 rule 2, *A store between two of the holder's values*.

#3034 (code readers CR55, CR56): `draftSupply` walked only the draft's
entries, so a use entry with no counterpart in the draft was dropped. Now
`draftCoversUse` checks each non-wide use entry with a supply in every build
(lost draft, the declaration gives up), a safe-build assertion checks the
supply loop, the drafts of early field paths and of the functions held below
them are `one_type`, and `callHeld` runs `otherType`.

Fixtures: `run/StoreBetweenArgs{,Live}`, `browser/inline/StoreBetweenArgs{,Live}`,
the v2-known lines for them, and a second refusal in `run/HolderKnownFnLive`.

The fix lanes' exhaustive generator has a new family S: a frame calls a
function value it cannot see by 20 routes (parameter, partial, helpers,
`List.map2`, closures, nested closures, a local function, a fiber, early
field paths, local records and tuples, record, `Maybe` and cell parameters,
an answered function) with ten pairs of arguments, in both write directions.
At the head it gave 260 TRAPs, all live; after, none, and no dead twin moved.
An adversarial code reviewer found two precision losses in my first version
(a held draft of a generalised whole capture gave the declaration up, and a
put-back renewal counted as keeping); both are fixed. A blind tester ran
about 3 500 programs and found no wrong acceptance and no panic. The real
roots' dumps and the ledger did not change. The counts are in the closing
comments of #3035 and #3034.

**What I learned**

- A "nobody charges it" finding can be a missing fact in an existing check,
  not a missing rule. The `rewrites` bit was the frame's half; the caller's
  half looked at escapes only.
- Changing how one fact is published (escape to renewal) silently weakens
  every reader of the old fact. `keepsOwn` was written before renewals
  existed.
- A `one_type` draft must not be made for a root whose type is generalised:
  the reviewer's `p = ( λx → x, 1 )` gave up the declaration until the flag
  was kept to early-captured roots.
- The coarse `rewrites` bit costs precision: a frame that hands a storing
  function a cell it never reads again is refused (JK's dead twins).
