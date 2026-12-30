## 2026-12-24 00:21 CET — Lists edit in place, and the trie goes

**What I did**

- Slice 3 of #2569, PR #3132 into `ownership-v2-design-review`. `core/List.beni`'s writers (`set`, `push`,
  `pop`, `insertAt`, `removeAt`, `append`, and `update`, `swap` and `focus` through them) write the array
  they are given. A view is copied to a plain array first (`editable`), so a view's base is never written.
  The trie is gone from core, the sanitiser and the runtimes.
- `KeyedWriter.zig` became `InPlaceWriter.zig` and names `List`'s writers beside `Dict`'s and `Set`'s. Slice
  2's one rule covers all three: an accepted write is the plain call, any other copies its base at the call.
  A construction or a `++` chain writes its base only. Its later links copy (`InPlaceWriter.links`).
- `--lists-in-place` and `inplace_runtime.mjs` are deleted. `test-lists-in-place` is now
  `test-sanitize-lists`.
- #3130 (120 `browser/inline` pages failing under that step) had three causes, all in the harness:
  - a page with a `.sanitize-lists` file was built into one directory twice, and the second import in the
    one Node process mounted nothing;
  - the Worker pages that only Chrome runs were sent to happy-dom;
  - an accepted write in an arm the lowering drops was counted as a missing wrap.
- Fixtures: `run/ListWritesInPlace`, `run/ListLiteralFresh` and its `emit/release` twin (invariant 7), and
  `browser/tea/ListWriteCopies` (a copying chain). A build test searches the output for the trie and for a
  writer that the compiler wrote.
- Issues opened: #3131 (the view's `$b`/`$o` rename and `$plain()` withdrawal) and #3133 (the sanitiser is
  quadratic now).

**What I learned**

- The sanitiser's identity links held every poisoned list of a lineage. The frame of `foldl` keeps the fold's
  first `[]`, and a chain of WeakMap entries from it kept every later base, so a fold of 20 000 pushes used
  1.9 GB. The trie had hidden this, because a trie copy was O(32). One shared cell per lineage brings it to
  O(n) memory. The time is still O(n²) under the sanitiser: #3133.
- `[ …g, …g ]` and `xs ++ xs` are refused as "disjoint", so `append xs xs` cannot run in place from source.
  `pushFrom` still reads its bound before the first push.
- An in-place write is fast: a set loop over 100 000 elements is 7× faster than on master, a push loop 1.5×.
  TodoMVC is 25 043 → 23 403 bytes brotli in development and 9 112 → 8 246 in release.
- CI's gates found what my targeted runs did not: inside core's `List`, a call of `update` had no line in
  the channel, so a doc example panicked a safe build. The two inline counts, a source-map spot and three
  worker fingerprints moved with core too. Run every black-box file, not only the corpus, before CI.
