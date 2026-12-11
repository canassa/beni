## 2026-12-03 20:15 CET — merge master's For keying into ownership v3

**What I did**

- Merged `origin/master` (5e804b31a1) into the ownership v3 branch: #2742 (a key is required
  on a `For` over items that are not simple values; `unkeyed_for` is an error, and
  `for_keyed_by_reference` is new), #2722 (no alias expansion after a type read runs out of
  depth) and #2750 (the discarded-statement fix the branch had already, and the `return`/`throw`
  barrier of `JsIr.holdsStore`, #2751).
- Five files conflicted. `diagnostic.zig` keeps both appended codes, `false_ownership_word`
  first. The code list and the table in `language.md` keep both rows. `boundary.md`,
  `browser-inline.md` and the skill's `markup.md` keep both sides' text, the newer one as an
  amendment of 2026-12-03. No side changed a format version, so the merge bumps none.
- Removed `browser-inline`'s refusal of a `For` keyed by reference over items that are not
  primitive (#2732). The checker refuses that program first now. The lowering panics if such a
  `For` reaches it, in every build mode. `build/bad/inline/ForByReferenceRecord/` now pins the
  checker's `for_keyed_by_reference`.
- Evidence: v3 dumps of 2961 roots before and after are byte-identical. The ledger
  (`--checkers=v1,v3 --roots=real`) is identical: 3170 v3 demands, 3060 accepted, 110 refused.
  No branch page needed a new keying mode. Master had already fixed the pages that #2742
  refuses.

**What I learned**

- A `std.debug.assert` in place of a refusal is an optimiser hint in ReleaseFast. Where a
  wrong lowering is a silent miscompile, use a check that stops the compiler in every mode.
- The skill's topic files have a limit of 300 lines. A merge that keeps both sides of a
  paragraph can go over it.
