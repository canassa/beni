## 2027-01-01 16:14 CET — a key position crosses a call

**What I did.** Lane paths477 took #3085. A `Dict.get` then `Dict.insert` at the same key was accepted
inside one declaration and refused when either half was a helper (`store bank k acct`,
`find bank k`), or when the value came through a `Result`. The kernel's position rule (§6 rule 10,
*A position*) published the key position of a parameter only where the list was the parameter
itself. It now also publishes it where the list is below the parameter by fields only
(`bank.accounts`), and at the caller `atPositions` and `argsApartAt` project the argument to that
list. An answer read at a published position is `flag_a` alone, not `flag_r` as well
(`Contract.flag_v`), so the answer of `find` is not a read of the whole list at the call. The
amendment is "A position that crosses a call". Fixtures: `run/DictKeyAcrossCall` (refused on master,
in place after) and `run/DictKeyAcrossCallLive` (four shapes, still refused). The reviewer found no
unsound acceptance in about 30 probes. One finding was on the safe side (a recursive place's element
label lost its position) and is fixed.

**What I learned.** The first version was right for one helper and wrong for two in a row: the
helper's summary said `twice` for the field path, because `positionedParam` only recognised a
list at location 0. A position rule has three readers (publish, read at the call, apart test), and
each must agree on what "the list" is. Probe chains of calls, not only one call.
