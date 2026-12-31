## 2026-12-31 16:34 CET — an unfinished schema depends on `core/Schema`

**What I did.** Issue #2726: `pub schema User =` at the end of a file gave the parse error and then an
INTERNAL ERROR in a safe build, because the check of the module read `core/Schema`, which its cache key
does not cover. The read was really uncovered. The edge to `Schema` came only from schema instructions
(`Graph.minted_bits`), and a body that does not parse can be one `error` instruction. The checker builds
the seven members of each `schema` declaration from `Schema`'s types, whatever the body is. Now the
declaration makes the edge: a file that has an `error` instruction and no schema instruction is asked for
its declarations. A file that parses pays nothing. The fixture `check/bad/SchemaUnfinished` pins the
output, a graph test pins the edge, and `static-dispatch-spike.md` §6.8 states the rule. The cache key's
layout did not change, so no version moved.

**What I learned.** No stale answer could reach the disk: a module with an error of an earlier phase has no
cacheable key. The self-check still found a real hole, because the module read a type that its edges did not
promise. The module checked alone printed no internal error, only because `Schema` was then not in the
build at all. Thus a missing edge can hide until another module brings its target into the graph: a fixture
for one needs that other module.
