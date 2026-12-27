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
  A key that leaves before its turn never spawns. Both alone were not
  enough: a binary with only the runtime change still gave `dtdt`.
- Pages `browser/inline/Tie*`: the reported pair, the mount with a set that
  reads the model and with a fixed set, every command kind beside a clock
  of two declarations, an after-render body with `Dom.rendered`, and two
  requests. Five were red before. All are SAME against the reference.
- Amendments: `browser-inline.md` §3 and §4, `browser-reference.md` §5.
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
