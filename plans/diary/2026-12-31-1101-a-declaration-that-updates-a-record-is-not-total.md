## 2026-12-31 11:01 CET — a declaration that updates a record is not total

**What I did.** Lane own462, #3460. On `browser-inline`, a helper that updated its record
parameter was total (`check/Totality.zig`), so the lowering could run its call ahead of its arm
or again, and the ownership checker refused the caller's write at the call. Outside core, a
declaration that makes a record update, or calls one, is now not total, as core's list, `Dict`
and `Set` writers are since #1028 and #1034. Fixtures: `browser/inline/RecordUpdateHelperCall`
(accepted, sanitised) and `RecordUpdateHelperCallLive` (refused). `build/bad/everywhere/RecordViewChanges`
loses its `label` refusal (the call is evaluated once now); the `view_changes_model` refusal it
tests stays. Sweep (`sweep/upd-helpers.mjs`, 48 pages): the 6 dead pages REFUSED → SAME, oracle
SAME; the corpus and `field-arms` did not move.

**What I learned.** Totality is chain-independent, so the fix costs every platform the eager
evaluation of such a call, and on `browser-inline` it makes two safe shapes lowering limits, as
their list twins already are (#3467). `Writes.bodyTotal` is now no longer a subset of Totality's
walk (#3468).
