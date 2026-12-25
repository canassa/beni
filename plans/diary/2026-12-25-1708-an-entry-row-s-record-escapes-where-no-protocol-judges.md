## 2026-12-25 17:08 CET — An entry row's record escapes where no protocol judges it

**What I did.** Closed #3190 and #3189. Only a call that names an `entry`
row of one parameter with its record runs the runtime's protocol
(`Frame.entryCall`). Every other call read the row's contract, and that
contract read the record as borrowed: through `apply`, `List.map`,
`Maybe.map`, a let-bound name, a lambda, a helper, an `if`, a partial
application, and at every call of a row of two parameters. What the
record's functions captured then had no other holder, and a list the
runtime kept was pushed onto in place. Now `Check.wordedContract` sets the
escape bit on each location of an `entry` row's record. The row's own word
check does not compare parameter 0 (`skip0`), so it compares what it did
before; `entryCall` reads no bit of that parameter. Kernel §6 rule 13 has
*A call the protocol does not judge*, and rule 10's note of the hole is
amended. Fixtures: `build/bad/EntryRowThroughValue` (six routes, five of
them accepted before with a wrong answer, and a trap under the sanitiser)
and its accepted twin `run/EntryRowThroughValue`. `build/bad/WordedEntryRowJs`
now refuses its push as well. The reviewer found that a platform row over an entry row whose words say `borrowed` (an alias `keepB = keep`, a wrapper `keepB2 r n = keep2 r n`) was accepted and trapped; it is now a false word (`build/bad/EntryRowBehindBorrowed`). A new sweep, `entry-routes.mjs`: base 116
TRAP; head 0, every `live` program refused, every `copy` and `dead` one the
same as before.

**Reach.** No shipped platform reached the fault from user code. The
`inline` lowering of `browser-inline` refuses an entry row used as a value
(`VIEW NOT COMPILED`). `browser` and `browser-tea` copy every list and record,
so `apply Browser.program cfg` and `List.map cfgs Tea.sandbox` printed the
right answers in a page in development and release.

**What I learned.** fix387's attempt used the word `unknown` on the record.
That word also puts the record in the result and makes the result described,
so the undescribed reading of the Tea rows' results went away and their
word checks failed. The escape bit alone changes nothing that the word check
compares. A sweep whose platform reads the kept list in JavaScript does not
see the stale read: the sanitiser traps only on a read in beni, so the
platform must hand the list back.
