## 2026-12-30 20:26 CET — the effect solver scans no list of classes

**What I did.** #2332: `d_i ( a, b ) = d_{i-1} a + d_{i-1} b` over `List.length`
leaves grew about 3.6 times per level. The profile had two scans:
`schemeNodes`' dedupe (61 % at depth 16) and `dependencies`, which read every
class's bits once per 64 classes (24 %). `Types.build` was no longer in it. Both
now use columns over the graph's nodes. The same chain with `pub` was worse and
in no issue: `EffectsBlock.write` looked up each site's class by a scan, 57 G
instructions at depth 16 on a ReleaseFast beni, 1.5 G now. With a `sync` demand
on each leaf it was cubic (`nodeIsHolder`, #3409), and a module with realm edges
had one more scan (`Realms.dependencies`). Four `test-perf` scenarios, each red
before its fix. No dump of the corpus changed.

**What I learned.** The issue's formula does not give its base case, and with
`d0 x = x` the chain costs nothing: `+` makes all leaves one variable and the
sharing pass makes the type a DAG. A flat first timing was the wrong program, not
a fixed defect. When one shape shows a scan over a list of classes, try its
neighbours (`pub`, a demand, a realm edge) before you stop: each had a scan of
its own, and the worst two were not in the issue. `perf record` needs
`--user-callchains` at `perf_event_paranoid` 2.
