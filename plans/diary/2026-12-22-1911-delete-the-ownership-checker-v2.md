## 2026-12-22 19:11 CET — Delete the ownership checker v2

**What I did.** Deleted the ownership checker v2 (#3067, part of #2585). v3 used about a tenth of
`src/own2/`: the place source (`Groups.Input` and its adapter), `Place`, `RowSets`, `StepWord`, `Ids`,
`Family`, `Applied`, `Facts`, `Prepass` with `TopEdges`, the lowering channel (`Hoists`), the report's
`Kept`, `Module` and `writeLine`, `Message.Names`, and `Enforce.inputs`. Those files moved to `src/own3/`
with `git mv` (`Groups.zig` became `Source.zig`, cut to the place source), and the rest of `src/own2/`
went: the walk, its rules, its mutation hooks and counters. With it went `--ownership=v2`,
`--ownership-both`, `--ownership-below`, `--ownership-short-candidates`, `test-own2-mutations`,
`test-lists-in-place-v2`, `-Dno-v2-parity` and the `-Downership-v2-*` options; the v1/v2 parity net
(`tests/blackbox/ownership-v2-known.txt`, 19 480 lines) and 743 corpus files of v2 (`.v2`,
`.v2.ownership`, `.v2.diag`, `.v2-short`, `.v2.unchecked`, the `.sanitize-lists-v2*` markers);
about 150 black-box tests that ran v2; the pack's `own2` rows (pack version 5); and the bench scripts that
drove v2 only. The ledger (`bench/ownership-v2-review.mjs`) now compares v1 and v3.

**What I learned.** v3's compile-time import closure reached 172 of v2's 173 files, but only through
three imports (`Groups`, `Message`, `Enforce`); cutting those three to what v3 calls was enough to drop
the rest. BIR's ownership-word columns (`own2_start`, `ownSlotsV2`) are frontend data that v3 still
reads, so they stay. Most v2 sanitiser fixtures had no v3 twin (216 of 227 `-v2-refuses`, 317 of 347
`.sanitize-lists-v2`); v3's own markers (274 accepts, 330 refusals) cover the shapes, so the v2 ones went
as the deletion ordered. The v3 dumps over every ownership root are byte-identical before and after.
