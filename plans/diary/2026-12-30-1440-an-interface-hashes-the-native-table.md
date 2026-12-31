## 2026-12-30 14:40 CET — an interface hashes the native table (#2252)

**What I did**

- The interface record of each core `Browser.Host.*` module holds a digest over the intrinsic revision,
  the reviewed rows and the intrinsic types (interface format 26). The cache key of the same modules
  holds it too, in the option string, so no other key changes and `key_version` stays 7.
- The hidden `--cache-native-revision=<n>` changes the revision and keeps the build id. Two cache
  scenarios use it.
- The rule is in `workers-native-bindings.md`, *The table digest*; `workers.md` §4, `checker.md` §7,
  `fast-compiler.md` §8 and `frontend.md` §1 point to it.

**What I learned**

- Both terms are necessary. Without the record term, the native modules re-check and their importers
  stay cached (2 checked modules, not 4). Without the key term, a native module hits its old entry in
  the checked core, and nothing re-checks (0 modules).
- A real bump also changes the build id, which discards the cache. So no build was stale before this
  change, and only a pinned build id can show the term.
- An importer of an importer re-checks too: the dependency digest contains the hashes of the imports.
- The step for one black-box file has no `_test` in its name: `test-blackbox-cache`. The wrong name
  exits 1, as a failed test does, so read the log before you believe a fault run.
