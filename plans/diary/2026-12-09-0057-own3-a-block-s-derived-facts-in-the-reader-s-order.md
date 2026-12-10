## 2026-12-09 00:57 CET — own3: a block's derived facts in the reader's order

Worker `own3-speed`, issue #2743 (found by code reader CR17).

**What I did**

- Read the code before the change. The issue says that a warm build can miss a derived fact that
  is in the list, because a cached block keeps the writer's order and `Contract.derivedFact`
  searches by the reader's ids. That search never runs on such a list: `Block.read` calls `valid`
  after the remap, `valid` refuses a list that is not in rising order, and the module is then
  checked and walked again. So the fault was a cache miss, not a wrong verdict.
- Showed that no program has the miss either. A module has derived facts for its own types only
  (`Dispatch.derived`), and `Types.build` gives the types of one module their ids in the order of
  the module's declarations, in each session.
- Made the change that the issue asks for all the same: the reader sorts the facts with the order
  of `publish` (`Contract.derivedBefore`), and the fallback of `Mod.edgeEffect` for a derived
  method with no published fact says `runs_on` beside `hosts`. Kernel text first (§7.1, §13).
- A test in `Block.zig` reads a block with a reader whose type ids fall where the writer's rise.
  It fails with `BadBlock` when the sort is taken out. The v3 dumps of the 3 046 roots do not
  change.

**What I learned**

- Read what guards a search before a fault of the search is taken as real. The first commit of the
  cache already had the check of the order in `valid`; the finding read `getPublished` and
  `derivedFact` and not the line between them.
- A test of the form "the warm verdict equals the cold one" cannot show a fix that turns a miss
  into a hit: it passes before the fix. Such a test must read the counters of the cache.
- Two dump runs from two checkouts differ in the path of the checkout where a root prints an
  error. `dumpdiff2.py` makes the paths equal; a plain `diff -rq` reported ten roots.
