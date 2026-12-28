## 2026-12-24 03:33 CET — the list sanitiser traps every length read

**What I did.** Closed the oracle gap blind round LA reported (#3136): a poisoned plain array keeps
the in-place run's `length`, and only the root module's own length reads went through the trap. Now a
pass over each lowered module wraps every `.length` read in `_sanitize$len`, core and the platforms
included, and core's hand-written `List.foreign.mjs`, `Dict.foreign.mjs` and `_derived.mjs` are
rewritten the same way. Five `run/StaleLength*` fixtures, one per route. The sanitised page check now
looks for a wrapped write, since the runtime file alone proves nothing any more.

**What I learned.** A trap that depends on how the caller spelled the read is not a trap: the place
to put it is where the JavaScript is produced, once, not at each lowering that knows it is reading a
list. A platform's own JavaScript is still not covered.
