## 2026-12-07 12:05 CET — the port ledger

**What I did.** Slice C0 of #966 (#2780). `tests/corpus/browser/ported.txt` has one line for each
of the 369 pages of `browser/tea/` and `browser/dom/` and for every other fixture or registry
that names `browser` or `browser-tea`: `browser/managed/`, `browser/gpu/`, `emit/dom/` and the
`emit/release/` directories that build for them, `writes/`, `build/bad/everywhere/`, `tea/` and
`managed/`, the `build/bad/` projects whose own platform layers on them, the ownership fixtures
whose `.platform` names them (and the red ones in `tests/pending/`), the three ownership
registries, `ownership-v2-known.txt`, `tests/oracle/dom/`, and the 60 `build/bad/` diagnostics
that say `--platform=browser-tea`. A line is `<key> | <state> | <status> <reference>`; every
line starts as `blocked <slice>`, since the plan moves nothing in C0, and the state is §2.2's
and §2.3's measurement. The corpus walker checks the ledger first in its `browser/` kind
(`portLedger` in `corpus_test.zig`, the rules in `port_ledger.zig`): an item with no line, a
line that names no path, a missing state or reference, a `moved` target that does not exist or
is not an inline fixture, a `blocked` slice that is not in the plan's tables, a `retired` line
with no section of a document, a key twice. A world test in `browser_test.zig` shows each failure;
the real ledger was also broken on purpose six ways and the walk failed each time.
`tests/corpus/README.md` documents the format.

**What I learned.**
- Which fixtures name an old platform is a property the walker can compute (the platform its
  directory sets, the chain of `platforms` in the manifests, `.platform` tokens), so the check
  finds a new page or fixture on an old platform without a list of directories to keep.
- The plan's measurement of §2.2 had the v1/v2 parity net off. The ledger carries that mark on
  groups A and B and did not measure again: C1 owns it, with the net on and the
  `ownership-v2-known.txt` lines.
- C3 comes to 45 pages by the plan's own groups (G4 12, hosted/flush 2, the four ownership pages,
  four language-rule pages, 3 flush steps, 20 other own-platform pages); §4 says 50.
- `-Dtest-filter` also filters the walker binary the black-box harness spawns, so a filtered
  `test-blackbox-browser` fails a world test that spawns it with "found 0": run those unfiltered.

**After the review.** An adversarial reviewer found that the first version did not do what its
header said. Fixed: a `blocked` line whose item is gone fails (before, F2 could delete the page
and the line together and pass); `moved` needs a fixture of the item's own kind under `inline`
(a page's also with its `.expected`), no `..`; `blocked` refuses the slices that move nothing;
`retired` names a section of a file that exists, and `Q<n>` is out because the plan's Q1-Q6 are
open questions, not decisions; project fixtures and `build/` diagnostics of `tests/pending/` are
items; an unreadable platform manifest fails the walk instead of counting as "not old"; a
platform is also named by its manifest's `name`; `.platform` is split as the walker splits it;
the build pins `BENI_PORT_PLAN`. The plan counts the three `TrustedTypes` refusals in A8 and the
four `dedicated/` ones in A9 (§3) and in C4 (§2.3): the ledger takes §3.

`@claude`'s pass added one more: a `moved` target under a directory of an old platform that is
named `inline` is refused, and §4's count for C3 reads 45, as the ledger has it.
