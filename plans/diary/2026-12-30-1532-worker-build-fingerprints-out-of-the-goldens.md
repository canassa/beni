## 2026-12-30 15:32 CET — worker build fingerprints out of the goldens

**What I did**

- #2285: the four `dedicated` fixtures of `emit/` held the build part of a worker fingerprint, a
  hash of every module in the graph. Each change to `core/` or a platform made them stale, and
  master went red after the merge. The corpus now writes `<worker-build>` for it, in one place
  (`maskWorkerBuild`, `tests/blackbox/corpus_test.zig`).
- The mask takes the build part from the worker entry that the build wrote. It masks that value
  only, so a page with another build part than its worker still fails its golden.
- A new test in `platform_test.zig` edits one core module, one core sibling, one platform module,
  one platform sibling and the program. Each edit must move the build part, in both modes.

**What I learned**

- `--core-root=<dir>` lets a black-box test build with an edited core and no new compiler.
- Proof: one byte in a comment of `core/Basics.beni` failed all four fixtures before the change and
  none after it. Three mutations of `Emit.zig` (no sibling hashed, no module hashed, a page with
  another build part) each turned a test red. The mask alone hides the first two: only the new test
  sees them.
