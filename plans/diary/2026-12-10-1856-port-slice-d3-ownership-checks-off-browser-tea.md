## 2026-12-10 18:56 CET — port slice D3: the ownership checks off browser-tea

**What I did**

- Amended `ownership-checker.md` §28.10 (dated 2026-12-10) before the code: the copying build of a program
  for an in-place platform is that platform's *copying twin*, a copy of `platforms/<name>/` whose manifest has
  no `"lists"` key, written where it is needed and never kept.
- `corpus_test.zig`: the clean cross-build of an enforcing ownership `build/bad/` project runs on the twin
  (`writeCopyingTwin`), not on `browser-tea`. `build/bad/everywhere/` is built on the twin with
  `--ownership-everywhere`; its cross-build is the same build without the flag. A project may name another
  copying build in `_expected.copying`; the port ledger counts it when it names an old platform.
- `bench/ownership-roots.mjs`, `bench/ownership-everywhere.mjs`, `tests/records-lost.mjs`: a program written for
  `browser-tea` is read on `browser-inline` (one list, `teaOnly`, keeps the twelve that use `Browser.programs`,
  `program` or `flush`); examples follow their `beni.json`; the platform-module rows are every shipped platform.

**What I learned**

- Under `--ownership-everywhere`, the 390 `browser-tea` roots that check on both platforms give the same demand
  lines on `browser-inline`. The dump scripts never needed a copying build.
- The `browser-tea` cross-build hid that seven `build/bad/inline/` ownership projects are not programs
  `browser-inline` takes: four break a class 3 rule, three meet the literal-message limit. They name
  `browser-tea` in `_expected.copying` now, with ledger lines for C4 and A7.
- 21 of 24 `build/bad/everywhere/` projects move unchanged; three keep a `platform/` on `browser-tea` (A5, C3).
- The blind rounds 5c, 5d and 6e cannot move: 508 of their 894 `Tea` programs do not build on the twin, most
  because they hand `view` over as a run-time value, which `browser-inline` refuses as a rule. They stay on
  `browser-tea` and retire with it unless C3 restates their claim.
