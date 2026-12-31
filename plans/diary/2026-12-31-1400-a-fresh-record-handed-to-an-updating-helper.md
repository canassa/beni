## 2026-12-31 14:00 CET — a fresh record handed to an updating helper is no live write

**What I did.** Master went red at `ec16973a83` (#3486): `browser/inline/RecordFieldLaterReadLive`
expected `92:10 record_still_used slot`, and the build no longer refused it. Rebuilding with the
`.record_update` hunk of `check/Totality.zig` reverted (#3479) brings the refusal back, so #3479
moved it; #3472 and #3464 do not. The call was `{slot (fresh ⊤) k}`: `slot` updates its record in
an arm, and that write is refused inside `slot` (67:40) because `slot` reads `r.xs` again. Before
#3479 `slot` was total, so the call's write did not count under *A hole evaluated once* and the
markup held the fresh record; since #3479 it is not total, and the call drops the fresh record.
A reduced page (only `slot`, its later read of the written field removed so it builds) runs clean
under `--records-in-place --sanitize-lists` and, with `BENI_IN_PLACE=all`, `--sanitize-records` in
development and release: the emitted `Inline$entry` calls `Main$fresh()` and then `Main$slot` once
per render, so no read sees the old record. So the write is safe, and the old refusal was the
false alarm `RecordUpdateHelperCall` names. I changed the live twin: `page` hands `slot` its own
`r` and reads `r.xs` in a later hole, so 92:10 is refused again, as a live write (without that read it is accepted), and a last hole keeps the `slot (fresh ⊤)` call to pin that it is not refused.

**What I learned.** Three ownership PRs that each passed their own gates can still turn master red
together: #3479 changed which calls are total, which changes what a hole holds in a fixture #3472
added on the same day. A refusal in a live twin that comes from a second, incidental reason (here,
totality) breaks when that reason goes; the live read should be written out in the fixture.
