## 2026-12-07 14:40 CET — port slice B3: the todo page on browser-inline

**What I did.** `examples/todo/page/beni.json` names `browser-inline`, and so do the example's
README, header comments and `todo_example_test.zig`. The corpus page `browser/tea/TodoPage`, which
builds `examples/todo/page/src` through `_expected.sources`, moved with `git mv` to
`browser/inline/TodoPage`; its golden was re-blessed after I read its diff: 51 lines of `<!---->` markers are gone, nothing
else changed, form only. The `ownership-v2-known.txt` line for its entry list follows the page's new path. The ledger
line is `moved`.

**What I learned.** Under `--ownership=v3` the page's entry list is still refused; that is E3's
slice and I left it.
