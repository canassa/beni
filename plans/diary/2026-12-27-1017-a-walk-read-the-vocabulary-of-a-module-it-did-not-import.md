## 2026-12-27 10:17 CET — A walk read the vocabulary of a module it did not import

**What I did**

- Followed #3262: in CI, `tests/corpus/ownership/RecursiveFunctions` on
  `browser-inline` failed with "the check that writes the cache disagrees
  with --no-cache (exit 0, not 2)". The issue read this as a cached check
  that accepted a program the checker refuses.
- Read it again. Exit 2 is not a refusal: a refusal is exit 1. The `--no-cache`
  check had failed, and the harness printed only the stderr of the cached
  run. That run's exit 0 with empty stderr was the correct verdict: the golden
  and the dump of the same CI run accept every line. No accepting run was
  wrong.
- Counted the runs with the same command: 2 in about 220 000 on azathoth
  (most of them on two cores), and 29 in 476 000 on GitHub's runners (a sweep
  of 20 shards), with `--no-cache` and with a cache directory. Each failure was exit 2 with
  `beni: OutOfMemory`. The runners have no memory limit and overcommit 0, so
  the error did not come from the host.
- Found the cause with error return traces in a sweep build:
  `MarkupTree.sortRows` asked for `vocabulary.elements.len` u32s, and the
  multiplication overflowed. `Enforce.keptByLowering` gave the vocabulary
  module's interface to the markup tree in the walk of EVERY module under a
  grouping lowering. A module that writes no markup does not import the
  vocabulary module (`Graph`), so its walk ran while another worker checked
  that module, and the lengths read as garbage.
- The fix: a module with no `markup` instruction returns before the
  vocabulary is read. The tree finds its roots from those instructions, so
  its answer was null for such a module; the result is the same. A safe build
  now holds that read to the walk's key (`Surface.Guard.module`, kernel §7.1
  rule 1). Without the fix the guard panics every time, in the build of the
  checked core (the `Gpu` modules of `browser-inline`): that is the
  deterministic red.
- Fixed the harness too: the `--no-cache` check is held to the report before
  the cached runs are compared with it, a disagreement prints the stderr of
  both runs, and a `.cached` fixture with no `.platform`
  (`CallTyvarPublishedImported`) is now checked with a cache. Before, it was
  skipped without a word.

**What I learned**

- The race could not accept a program. The garbage was only in the sizes of
  three row tables of a tree with no root, so a run failed (exit 2) or did
  not. The verdict of a module that writes markup came from a vocabulary that
  had finished, because the graph makes the module import it.
- The kernel's guard checked what a walk reads of other modules' BIRs, but not
  this read of an interface. A read that bypasses the guard is a read that the
  key does not cover, so the guard is the right place to catch the next one.
- The OutOfMemory failures of a BikeWars fuzz build and a pages build on CI
  earlier the same week fit the same race. I did not prove that.
