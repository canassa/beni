## 2026-12-30 09:50 CET — a direct send needs a total tagger

**What I did.** Lane fix448, #644. On `browser-inline`, a subscription whose tagger always gives one
constructor was sent straight to that constructor's key: the write-set pass applied the tagger when
the program was built, and the page never called it. A tagger that logged (`choose v = _ =
Debug.log "tagger effect" v; Tick`) lost its log at every push, with no error. A `Sub.map` function
that logged lost its log in the same way. Now `readSubscriptions` takes the direct send only when
every tagger of a declaration is proven total. A constructor is total. A declaration is total when
the checker's total bit is set. A lambda or local function is total when its body calls, compares
and reads only things that are proven total, and a local function it calls is proven by its own
body unless it reaches a call of itself (`Writes.bodyTotal`, a conservative subset of
`check/Totality.zig`'s walk). A set with a tagger that is not proven total is the new class
`effect`. Its set is made where the page runs, as for `limit`, so the program's own tagger is
called with each value. A `Tea.application` cannot have its set made there, so it refuses the set,
class 4, with interface 1.54's `tagger_effect` and a text of its own. Fixtures:
`browser/inline/StaticTaggerEffects` (its transcript is the one `browser-tea` gives for the same
program; master leaves out all four logs) and `build/bad/inline/ApplicationTaggerEffect` (master
builds it). `browser-inline.md` §3 and `boundary.md` §9.4.6 are amended.

**What I learned.**

- I did not need #640's general source consumer here. The run-time set (#2792, 2026-12-10) was
  built after #644 was filed, and it is a general consumer already: it runs `subscriptions` as code
  and calls every tagger with each value. So the fix is the proof the issue asks for, and a fallback
  to code that exists. It is not a new mechanism for one kind of tagger.
- 380 `browser/inline/` pages built with master and with the branch: only the new page's bytes
  changed. (Each worker page's fingerprint changes with the build id. That is noise.) So the
  platform wrappers' taggers (`Browser.Events`, `Time`, `Http`) are all proven total.
- Commands do not have this defect. A `Cmd.map` function and a `Cmd.task` tagger that log do so
  once on `browser-inline`, as they do on `browser-tea`.
