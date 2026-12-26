## 2026-12-23 08:58 CET — take the version out of the ownership docs

**What I did.** The prose pass after the code renames: "v3" goes from `docs/design/` (not
`research/`), `CLAUDE.md`, the skill and the bench notes. Where it meant the checker it is now
"the checker" or "the ownership checker"; where a line compared checkers, v1 and v2 stay, named
as deleted, and sentences about what v1 and v2 read are in the past. Format versions are written
"version 3" (interface, `dispatch_bytes`, `entry_bytes`, `iface_bytes`, the plan sidecar, Source
Map, the frontend artifact and cache entry in `CLAUDE.md`), in docs and in Zig comments, so a grep
for `v3` no longer finds them. `browser-direct.md`'s and `bench/s8`'s "V3 campaign" was
`plans/compile-away.md`'s adversarial campaign, not the checker: it is named for what it is. The
kernel's stale code names went with it (`Bir.ownSlotsWalk`, `Lower.Input.records_checked`,
`Key.Options.ownership_context`).

The skill's `lists.md` and `SKILL.md` claimed that `browser-inline` edits every accepted list write
in place. No build does until #2569: list writes copy (or share a trie) on every platform, and only
a record update the checker accepts is written in place on `browser-inline`. Both now say so, and
`List.set`'s cost row says what `core/List.beni` says.

**What I learned.** `git grep -w v3` misses `records_v3` and `ownSlotsV3`, because `_` and letters
are word characters: a rename of identifiers needs its own grep over the docs, not the word grep.
What the grep still finds outside the excluded paths is local names (`v3 = …`), third-party
versions (elm-pages v3), plan and question ids (compare-bench's V3), research report 47's variant
`v3`, file names of research reports, and one format version inside a test program's source
(`digest_test.zig`), left because it is input to the test.
