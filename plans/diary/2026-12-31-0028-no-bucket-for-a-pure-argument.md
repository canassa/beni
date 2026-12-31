## 2026-12-31 00:28 CET — No bucket for a pure argument of a view helper

**What I did.** #2500: `browser-inline`'s root plan made a bucket for every read set the write-set
pass recorded, the reads of a view helper's arguments among them. A pure, total argument is no
binding's to evaluate, so its bucket had no entry, and each key that writes the path selected it:
`passes([…])` where `pass(bucket)` does. `Emit.joinedGroups` now says which read sets a binding
may join, and `buildPlans` makes buckets for those alone. The proof of "pure and total" moved out
of `Lower.zig` into `src/js/PureTotal.zig`, because the plan is made before any module is lowered
and the two must give one answer. A read set with no bucket is null in the plan, so a lowering that
asks for it stops the compiler instead of writing a binding that never runs again.

Of 990 corpus pages and examples that build, 72 changed: 793 031 → 788 436 bytes raw, 196 334 →
195 030 gzip, 170 233 → 168 991 brotli. None grew raw or in gzip; ten grew by 1 to 11 bytes of
brotli, each with less code, from the short names that moved.

**What I learned.** The write-set pass shares one call's facts with a later call alike (#3240), and
"alike" is what the arguments read, not whether they are pure: `String.toUpper model.name` and
`String.toUpper (Debug.log "argument" model.name)` share. Asking only the recorded call lost the
second one's bucket. `browser/inline/HelperArgSharedImpure` holds it; with that rule taken out the
compiler stops on the page. My first two versions of the fixture did not catch it: a `let` in the
argument's function stops the sharing, and an argument that reads what the helper's markup reads
has a bucket anyway. Break the code before you believe a fixture.
