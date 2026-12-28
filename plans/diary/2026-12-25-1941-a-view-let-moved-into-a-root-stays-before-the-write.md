## 2026-12-25 19:41 CET — A view `let` moved into a root stays before the write

**What I did.** Fixed #3196 (blind round OC). The markup tree moves a constant
`let` that one root alone reads into that root: an arm, a helper's or a row
function's root, a hole's binding function. The ownership checker judges the
`let`'s reads at its own line, so it accepted `zs = List.push ys x` below
`n = List.length ys` in place, and the arm computed `n` from the pushed list.
The build showed `3` where the language shows `2`, with no trap. The
checker's channel (`own/Hoists.zig`) now carries every demand it accepted
(`Table.demands`, format 3; block version 17), and `MarkupTree.writtenAfter`
keeps a `let` in place when such a demand comes after its expression, or is
inside a lambda or a local function. Demands in the root's own values and in
the later `let`s it takes do not count: the root evaluates its `let`s in
source order before its values. A safe build checks every root's final moves
(`MarkupTree.checkMoved`). The invariant, for every placement, is in
`browser-inline.md` §8.2, `backend.md` §4 and `boundary.md` §9.4.6. Eleven
`browser/inline/ViewLetBeforeWrite*` pages, each red before.

Fixed #3195 too: `Hosted.register` had no ownership word, only the effect mark
`sync`. Its row now says what its sibling does: `escaped returned name,
escaped sync (k, k → Order) → name`, pinned in `word-bodies.txt`, with
`build/bad/KeptComparerWritten` and `run/KeptComparerCopied` on a platform
with the same row.

**What I learned.** The first version kept a `let` when ANY demand followed
it, and the gates caught a new refusal of a safe program: `MemoNodeListDead`
moves `ys` and `zs = List.push ys …` into one root, and keeping `ys` in place
made the memo node's `let` refuse at a limit. Inside one root, the `let`s run
in written order, so a later `let` of the same root is not "between" the two
places. A test name such as "Dead" does not mean the program is boring: it was
the twin that found the hole in the rule. Second: `browser-inline` runs a view
statement again only when what it reads changes, and `browser-reference` runs
it in each pass, so a statement that logs only `model.a` fails the value
fuzzer after a message that writes `model.b`. That is documented (§8.2, *The
statements*); a fixture's statement must read what each message writes.
