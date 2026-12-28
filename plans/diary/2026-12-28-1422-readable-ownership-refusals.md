## 2026-12-28 14:22 CET — Readable ownership refusals

**What I did.** An ownership refusal was the report line (`call Main.addCard model.board.cards is
refused: later-use: it is read again at 42:15 (<call Main.commit>)`) with no excerpt, one diagnostic
for each path the walk judged. `src/own/Refusal.zig` now builds the message from the refused lines:
a sentence that names the writer, what it changes and why; the source lines with the write and the
later read marked; the parts it changes; the fix as code with the copy put in place
(`{ Record.copy model.board | cards = List.copy model.board.cards }`), or the levels to copy where
no one line of code says it. The lines of one write refused for one reason are one message
(`Refusal.sameCause`). The kind of value is named by the place written and its type
(`Line.written`), so a record's field slot gets `Record.copy`. `list_still_used`'s title is
now VALUE CHANGED WHILE STILL IN USE: the code also covers dictionaries, sets and field slots that a
call writing lists writes, and a code has one title. `ownership-kernel.md` §14 is the contract.

**What I learned.** The code of a refusal is load-bearing beyond its text: the corpus harness reads
`record_still_used` as "stops only on a chain that writes records in place", so a record write
whose `Line.record` is false must keep `list_still_used`; naming the kind can only be done in the
message. The refusal set was compared three ways: every changed golden (560: positions and codes
the same, 54 with fewer messages), and a sweep of 146 816 generated programs on GitHub's runners,
each checked plain and with `--records-in-place`, on master and on this branch.
