## 2027-01-01 10:06 CET — stale pending fixtures and the GPU event copy

**What I did.** Removed `fresh` from `platforms/browser-base/Gpu/Device.beni` (#2291): `onEvent` hands
`eachEvent`'s events to the subscription's send as they come, and `browser-base` still has 28
demands, all accepted. Retired two pending fixtures whose findings are closed:
`ConduitEntryRecords` (#957, #412) now prints exactly `ownership/Conduit`'s golden, which covers it,
and `ListenTopLevelStart` (#440) imported `Listen`, which `browser-inline` no longer re-exports. Its
program is now `ownership/ListenTopLevelStart`, with a one-manifest layer that re-exports `Listen`.
`ownership/RecordOnce`'s header now says what its golden says. `cells.mjs`'s `runon.*` programs read
the cell inside the borrow (`Ref.with r ints`), not as a kept read.

**What I learned.** The old `ListenTopLevelStart` program also wrote the message's list in
`update`. That is refused, and the kernel means it to be (§6 rule 10: a message from a subscription
is never `update`'s own), so the new fixture writes the model. The `runon` sweep had 225 of 242
programs refused at the kept read; after the change, 238 run (74 SAME, 164 BOTHFAIL), no TRAP or
DIFF, 2 PLAINFAIL (`hookDefect`, a generator defect) and 2 refused (`evWriter`, `list_still_used` at
the `where` call, both twins).
