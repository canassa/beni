## 2026-12-27 04:51 CET — a command's fibers before its subscriptions' (#3255)

**What I did**

- Found why `browser-inline` gave a subscription's tick before a command's
  answer when their timers fell due together. The reference and
  `browser-tea` spawn a command's bodies where `update` returns them, before
  the view and the subscription diff. `browser-inline` made the set before
  the command, spawned a key's fiber in the diff at once, and queued the
  command's spawns behind the dispatch. So the key's timer was set first.
- Fixed it in two places. The lowering now emits `commands` before `settle`
  in a handler, and `init`'s command before the subscriptions at the mount.
  The runtime queues a key's fiber, a leaving key's canceller and a fixed
  set's body (`startWork`) behind the dispatch, like the command's bodies.
  Both alone were not enough: a binary with only the runtime change still
  gave `dtdt`.
- Seven adversarial reviews. The first found that the mount order moved
  `init`'s command before `arrived` on a hydrating application, which
  `prerender.md` §6.5 and §7.3 said the other way (amended now: a body
  that never waits now runs before the `onUrlChange` update); that the
  queued spawns reached the program's scope later, so `stop` closed it in
  another order (the scope is reached where it was now); and that a key
  that left before its spawn never ran to its first wait, which the
  reference does (it is spawned and cancelled now). The second found that
  a new key's listener microtask comes before a waiting key's first run,
  the other way from the reference, and asked for pages of the two-tagger
  cases (`TieTwoTaggers`). I queued the microtask behind the dispatch, and
  the gates showed what that costs: `HttpTrack` and `HttpTrackInit` lost
  their first `Sending`, which `boundary.md` §9.8.19 (c) promises, and
  matched the reference. That order is #2926's open question, so I took
  the change out and the amendment says so. The third found that the
  hydration order had no page: `browser/prerender/InitBodyBeforeArrived`,
  red on the base, where the `onUrlChange` update ran before `init`'s
  body. The fourth found that `judge.mjs` took two runs killed at their
  timeout for runs that failed alike. The fifth found that
  `TieTwoTaggers` claimed a cancel its golden could not show: the key's
  body is in a bracket now, whose release the golden shows. The sixth
  found two older `prerender.md` sentences with the old order. The
  seventh found that queuing a key's spawn moved a later key's listener
  ahead of that fiber's first run, the other way from the base and the
  reference, in a dispatch with no command: a body that fired an event
  before its first wait reached the listener now. The runtime counts the
  subscription spawns queued and not yet run, and a listener waits behind
  them while there are any (`TieListenerAfterFiber`, red before that).
- Pages `browser/inline/Tie*`: the reported pair, the mount with a set that
  reads the model and with a fixed set, every command kind beside a clock
  of two declarations, an after-render body with `Dom.rendered`, and two
  requests, one tick through two taggers, and a listener after a fiber
  that fires an event. Five were red on the base. The last two guard what
  the reviews found and match the base. All are SAME against the
  reference but `TieListenerAfterFiber`, whose platform is its own.
- Amendments: `browser-inline.md` §3 and §4, `browser-reference.md` §5,
  `prerender.md` §6.5 and §7.3.
- Harness: `DefectReleaseRunning` in `no-oracle.txt`; `judge.mjs` reads a
  `DIFF failure` whose runs fail in the same step with the same error as a
  `DIFF output` (blindTC's two `vs4` pages, regenerated with a failing
  step, now CONSOLEONLY; EXIT before); `sweep.yml` has a `reference` input
  that builds the `browser-reference` beni once (481 s on a runner) and
  hands it to the shards as `BENI_REF`.
- Swept blindTC's `tcp` generator again, 4 000 pages on 20 shards with the
  new input: 1 446 accepted (as before), 1 337 SAME and 109 DIFF, all 109
  CONSOLEONLY. The 3 PAGEDIFFs are SAME. Nothing new.
- Size, release, brotli 11: the tie pages +0 to +7 bytes; pages with no
  model-dependent set unchanged (`KeyedChains` 0, `AdvanceSettlesEachTimer`
  -5); `bench/size.mjs --pages-only` identical.

**What I learned**

- `browser-reference.md` §5 point 4 says the set is made "before the
  command", but its code spawns the command at `update`. Where a document
  names a step order, check what order the fibers start in, not only when a
  table changes.
- A toy beni built while I synced sources into its worktree carried the new
  runtime and the old lowering. Check the emitted code of a binary before
  you use it as a base.
- Matching the reference is not always the goal. Where the reference and a
  normative section disagree and an issue holds the question, a fix that
  moves one shape to the reference can break the other's promise. Run the
  pages the exemption list names before and after.
