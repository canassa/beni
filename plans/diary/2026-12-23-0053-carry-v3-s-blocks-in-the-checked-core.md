## 2026-12-23 00:53 CET — carry v3's blocks in the checked core

**What I did**

- Issue #2719 (and part of #3091). A run under the ownership checker v3 read nothing from the checked
  core (`Session.Options.no_pack`), so each `--no-cache` build and each first build of a cache directory
  checked and walked core and the platform from source. `browser-inline` names v3, so each of its pages
  paid it, and the branch's CI `tests` job went past its 60 minutes on the `browser/` pages.
- Wrote the design first: `ownership-v3-kernel.md` §7.1, *The checked core*, and an amendment to
  `fast-compiler.md` §8, *The checked core, embedded*.
- The maker (`src/core_pack_main.zig`) now runs v3 after v1, over core and each chain, as `check` and
  `build` run it. Each run adds each module's entry with its v3 block and its edge lists, under the v3
  key. A run under v3 reads them, also with `--no-cache`. A v3 dump reads them for the modules that it
  does not report on (`Session.walksForDump`).
- Two changes to the v3 key make it the same in each program that holds a module. The core term is over
  the implicit core modules only, as the cutoff's `core_surface` is. Fact 1 of the message rule reads as
  imported for a module of core or of a platform (`Graph.readsAsImported`), which is never the entry's
  module.

**What I learned**

- With the old core term, no key of a platform module was the same in two programs: the term was over
  every module of core in the build, and the maker's graph holds all of core.
- `check` and `build` both set `Options.ownership`, so both enforce on an in-place chain. Only a dump and
  `--ownership-everywhere` give the enforcing term the other value. A row for each value made the pack
  57.5 MB; one row makes it 37.8 MB (18.1 MB before). Most of the growth is core: the v3 term holds the
  chain's markup settings for each module, so each core module has one row per chain markup (#3102).
- The pack has no `emit` rows under a v3 key, so a v3 build still lowers and prints every embedded module
  (#3101). When v1 is deleted, the `emit` rows lose their only readers.
- Evidence: 3 493 v3 dumps identical to the base's (11 differ only in the worktree path in an error);
  128 multi-module fixtures warm against `--no-cache`, 0 differ, with and without
  `--ownership-everywhere`. Cold `build --no-cache` on a loaded azathoth, least of 5: sternhalma 194 → 48 ms,
  todo/page 203 → 80 ms, a gpu page 1 161 → 265 ms. CI's `tests` job: 27 min 41 s, where the
  branch's runs took 50 to more than 60. The 34 560 programs of `ex.mjs` on `sweep.yml`: identical
  verdicts, but they run `--ownership-everywhere` on `node`, which reads no v3 row: the pack's evidence
  is the dumps, `warm.mjs` with plain `--ownership=v3`, the new cache test and the gates' pages.
