## 2026-12-30 11:24 CET — a describe-only schema ships no worker

**What I did**

- #2168: `core/Schema`'s `record`, `tagged` and `recursive` made every worker at
  construction, so a program that only calls `describe` kept them all. Each builder now stores
  its children in `Made`'s new `MadeComposed` (a private `Composed`, one constructor per
  builder, and a per-operation cache), and `parserOf`/`printerOf`/`parserIn`/`printerIn`
  make the worker on its first run. `Reach.SchemaGuarded` adds `Composed`, so an
  application build drops the arm of a builder it never calls.
- `run/SchemaDescribe` release brotli 5 592 → 3 010; `bench/size.mjs` total −2 712. Programs
  that build and run a runtime schema grow +3 to +68. Conduit is byte-identical.
- New golden `emit/release/app/SchemaDescribeOnly`; it fails with master's `core/Schema` and
  `Reach.zig`.
- #3193, found on the way and fixed here: the reuse of a first lowering (#608) did not compare
  `coreSchemaAlive`. A `--fuzz` build kept a worker that called `Schema$compiledClaim`, which
  core no longer exported; 11 `browser/inline` value-fuzz pages did not mount.
  `-Demit-lower-reuse-cross-check` panics on it.
- #3380: a `--library` build keeps every constructor (backend.md §9, the owner kept the rule),
  so `emit/SchemaWorkers` grows 3 986 → 5 760.

**What I learned**

- A Made constructor with more fields pads every Made constructor under `--release`; one
  constructor holding a nested private type keeps the others small.
- Reachability walks through the subtrees of dropped declarations to order survivors, so a
  helper reached only through dropped code moves earlier and renames shift. Calling `failAt`
  directly in `recursiveWorker` kept `compiledFail`'s place.
- `--fuzz` roots every constructor of every module: a change that makes a core arm depend on
  a constructor shows first in the value-fuzz pages, not in `run/`.
- The old ownership v2 lost precision on this shape (#3192, now obsolete). `src/own/` keeps
  every verdict; three ownership goldens move only in their fresh ids.
