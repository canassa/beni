## 2026-12-23 18:48 CET — Dict and Set edit in place

**What I did**

- `core/Dict.js`'s writers (`insert`, `remove`, `swap`, `insertAt`, `permute`) now edit the dictionary's storage in place. `copy` is the one function that clones.
- `src/own/KeyedWriter.zig` names a writer of `Dict` or `Set` at a site. `Lower` copies the first argument at every site that the channel did not authorise. That includes every site on a chain that copies, a writer named as a value, and a writer handed as `where` evidence. `Reach` keeps `copy` live only where a site copies.
- Core's channel keeps its keyed writes, so `Dict.update`, `Dict.sortBy` and `Set`'s writers write in place where the checker accepts them. The checked core's text is now lowered with that channel too.
- Fixtures: `browser/tea/KeyedWriteCopies` (each kind of writer call on browser-tea) and `run/KeyedWriterPackedCore`.
- In #3121, a module's ownership key now names only what its walk reads. The markup settings are named only in a module that can reach the markup type. `records` and `library` are no longer key terms: a block says whether its verdict read them, and holds the value it read. A module that is not walked because an import has an error is stored with a block that says so.

**What I learned**

- The checked core has two halves: the text rows and the edge rows. They must be made with the same facts. The text was lowered with no channel and the edges with one, so a dev build imported a `Dict.copy` that `Dict.mjs` no longer exported. Only a run of the emitted program shows this, because the reuse cross-check is off by default.
- Evidence is a DAG. A scan that walks its paths, not its terms, timed out `run/EvidenceDagBuildDepth32`.
- The test of entry size for nested record types never measured the nested module. The largest entry in its cache was a core module of 84.6 kB, which was the same at both depths. Once core came from the checked core, the nested module's own entry showed 44 kB at depth 20 and 140 kB at depth 40.
- Rewriting `h = maxOf` as `h a b = maxOf a b` changes `h`'s contract (`answers1` becomes `π1 π2`), so an importer is judged again whenever the run walks. The calling-convention cache tests assumed that no ownership walk ran on `node`.
