## 2026-12-31 04:51 CET — browser-tea keeps a Queue's older bodies

**What I did.** Fixed #2627, two errors of `browser-tea`'s command table against `boundary.md`
§9.8.2. `Queue` put only the new body under the path, so a later `Restart` or `Cmd.cancel` left the
older bodies of the chain running and their messages landed. It now keeps them beside the new one, in
`keyed` and in `keyedNow`. `tableCancelAll` started at the path equal to its prefix, which is the
parent's key equal to the child's segment. It now starts after it (`isPath`, as in the reference
platform). Pages `QueueKeepsOlder` and `CancelAllKeepsParentKey`, in `browser/tea` and in
`browser/inline`; the `tea` ones fail with the old `Tea.beni`. Amended `boundary.md` §9.8.2,
`browser-inline.md` §4 and `browser-reference.md` §5.

**What I learned.** A new `browser/tea` page needs a line in `browser/ported.txt`, and the check
wants the `browser/inline` twin's golden to exist before anything can be blessed: create it empty
first. The twin is worth its cost: `browser-inline` was already right, so its transcript showed what
the `tea` page had to print. The two differ in one decided point only, the place of a fiber's message
against the next body's start (`browser-inline.md` §6). The checker refuses `[ …old, … ]`
beside a closure that waits for `old`, and it is right to: a push in place would put the new body into
the list it waits for. No shipped build of `browser-tea` runs the checker, so a plain build and the
two new pages were green; only the gates' fixtures under `--records-in-place` showed it. The two
lines say `List.copy old`, as the reference platform's do.
