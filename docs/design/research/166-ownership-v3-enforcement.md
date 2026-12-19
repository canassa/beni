# 166 — Enforcing the ownership checker v3: the plan

*Research report, 2026-11-22. Read-only planning lane for #2569. Base: `ownership-v2-design-review` at
`27ef2d53e3` (PR #2585). The checker v3 is `src/own3/`, behind `--ownership=v3`; its contract is
`ownership-v3-kernel.md`. The owner's decisions this plan applies: `backend.md` §4, *The representation:
a plain array* and *Every platform edits in place*; `ownership-checker.md` §30; records written in place
like JavaScript (2026-11-15). No copying fallback, no refcount, no warning mode, no manifest key; a safe
real program is never refused. No code changes in this lane.*

*Refreshed 2026-12-06 on `ownership-v2-design-review` at `f1ba099900` (v3 converged a third time on
`52a2c39378`; master merged in with no verdict change). What changed: every measured number of §1, §3.2,
§5.3 and §5.4 is re-measured on that head (3 382 roots: the corpus grew); every `file:line` is corrected;
§2.8 and §5.3 read the v3 cache that #2549 and #2720 landed; §5.1 and §5.2 say what closed; §7 item 1 is
the owner's decision of 2026-12-06 (#966 before E5), and §5.1 and §6 re-plan what it moves out of E3.
The appendix of §9 lists today's refused fixtures; its *In place* column is the 2026-11-22 measurement
(not re-run). The cherry-picked text of 2026-11-22 is kept where it still holds; a superseded number is
replaced, not struck through.*

---

## 1. Result

- **Turning v3 on is not one flag.** Five switches change together (§2): the checker is v3 in every
  `check` and `build`; every build enforces; core and the platforms are judged like the program; the
  public writers of `core/List` and `core/Dict` write in place; and the trie leaves `core/List`. Today a
  write that v3 accepts is in place only under the two hidden oracle flags, and it is in place there
  through a test runtime (`src/js/inplace_runtime.mjs`) that copies the result back into the base, so
  it is still O(n). #2569 closes only when the writers themselves are in place.
- **v3 has a module cache now, but no checked-core block** (#2549 closed 2026-11-27, #2720; `Session.zig:659–660`,
  `own3/Block.zig`). A warm build reads each module's v3 block from the cache; `core/` is still walked from its
  sources in a build with no cache, since the checked core pack has no v3 block. Measured whole-process
  `check` (ReleaseFast LLVM, `--jobs=1`, best of 5, load 5): v1 against v3 cold (`--no-cache`) a
  one-module program 7 → 43 ms, Conduit 37 → 205 ms, `bench/corpus` 42 → 86 ms, the todo page 14 → 114 ms;
  warm, 7 → 8, 14 → 55, 10 → 34 and 12 → 18 ms. A warm build is within a few milliseconds where every module
  is stored; Conduit and `bench/corpus` are refused under v3, and a module with a refusal is walked again.
  The cold cost is the walk of `core/` that the pack does not supply: what is left of E1 (§6).
- **What users will see** (§3): 3 382 roots measured (2 963 on 2026-11-22: the corpus grew). Of 25 real
  applications, 5 are refused (50 lines, were 71): Conduit 30, Bike Wars 6, Sternhalma 1, the todo page 1
  and `bench/corpus` 12. `core/` has 1 refused write. Of the in-scope platforms, `node`, `html`,
  `cloudflare` and `browser-inline` have none; `browser-base` has 1 (`Http`'s `Dict.update` on
  `Js.read`'s answer: `Http` moved there from `browser`); `browser` (out of scope) 1 and
  `browser-tea` (out of scope) 2. No platform module is at the work limit: the `Gpu` modules moved to
  `browser-base` and walk within the budget. Of 2 376 positive fixtures, 151 are refused (were 198 of
  2 008); `browser-inline` has none of its 459. The in-place measurement of 2026-11-22 (a
  measurement-only compiler that drops every refusal) found 26 of 142 runnable refused fixtures that
  share for real; 25 of them are still refused today, 80 of the SAME ones are, and it was not re-run.
- **The real-writes ledger** is 310 of 319 (309 on 2026-11-22). The 9: Conduit 2 and the todo page 1 (the
  entry rule), `FormValidation` 6 (a function held in a list: 5 refused, 1 with no v3 line).
  `browser-tea`'s `Tea.tableFoldl` left the ledger. v3 also refuses 15 real lines that v1 has no line
  for (were 27).
- **Elm's configuration-record idiom is refused where a platform's default is updated.** An update of a
  top-level record of a platform (`{ Worker.Object.none | … }`) writes a value every caller shares, so
  v3 refuses it: all 16 refused `cloudflare` programs, and 4 other positive fixtures that update a
  top-level record of their own. `bench/corpus`'s `{ Ui.View.defaultStyle | … }` is accepted now (a
  call that answers a new record). The fix O1 decided reaches platform APIs: a default record becomes a
  function (`Worker.Object.none ⊤`), or the program writes `Record.copy`. No copying lowering is
  proposed for it.
- **The message is still a prototype's under `--ownership=v3`** (§3.1): on a platform that names v3
  (`browser-inline`) the text is now "The ownership checker refuses a write that it cannot show to be
  safe" (#2725), but the line is still `call call <value>◆ is refused: later-use: …`, one title for
  every kind of cell. v1's message shows the source and the rewritten line with `List.copy`. A slice
  brings v3's to that level before any user sees it.
- **Determinism** (§5.4): the dumps of seven large roots are byte for byte the same at `--jobs=1`, `2`
  and `8`. No v3 determinism test is in the gates yet.
- **v1 and v2** (§2.9): v1 (`src/own/`, 26 258 lines) is deleted once v3 enforces. v2 cannot simply be
  deleted: v3 imports `own2/Groups.zig` (the place graph), `Facts`, `Hoists`, `Prepass`, `Message`,
  `Report`, `Place`, `Ids` and `Enforce.Inputs`, and through `Groups.zig` the import graph reaches 171
  of v2's 172 files (37 776 lines). The shared part is split out first.
- **Ten slices** (§6), each landable green. **Two owner decisions** (§7). The first is taken (2026-12-06):
  #966 (the port of the browser examples to `browser-inline` and the retirement of `browser-tea` and the
  `dom` renderer) comes before E5, so E3 does no work on `browser-tea` or `dom` (§5.1). The second is
  open: the platform facts that hold real programs (#2551, #2508 item 3, #2501 item 1).

## 2. What turning v3 on means

### 2.1 The switches

| Today | After |
|---|---|
| `Cli.zig:215`: `ownership: ?OwnershipChecker = null` (v1 unless a platform names v3); `--ownership=v1\|v2\|v3` hidden | v3 is the only checker; the flag and `OwnershipChecker` go |
| `Session.zig:665`: `enforce_ownership = ownership_everywhere or records_in_place or chain.inPlace()` | always true, for every chain and with no platform |
| `platforms/browser-inline/beni.json:8–9`: `"lists": "in-place"`, `"ownership": "v3"` (`Session.zig:648–653`) | both keys go; `Manifest` reads them as unknown (§30.7 O4a) |
| `Cli.zig:197` `--ownership-everywhere`, `:391` `--records-in-place`, `:203` `--ownership-records-lost` | deleted, with the cache's `ownership-everywhere/` subdirectory (`build/Command.zig:69`) |
| `Cli.zig:382` `--lists-in-place` (oracle) | deleted: it is the default build |
| `Cli.zig:374` `--sanitize-lists`, `:364` `--sanitize-records` | kept, hidden and test-only: the reference leg (§4.3) |
| `Session.zig:659–660`: under v3, `no_pack = true`, and a `dump` drops the cache | v3 contracts in the checked core too (§2.8); the cache entry has them already |
| `Emit.zig:7515`, `:7540`: the v3 channel and the hoisted reads only when `ownership_v3 and enforce_ownership` | always |
| `Emit.zig:7536`: `records_v3` under an oracle flag, or on a platform that names v3 (`browser-inline`: `records_v3_plain`, `:7537–7539`) | records written in place on every platform except `browser` and `browser-tea` (§30.7 O4b; they keep spreads until #966) |

The `dump --stage=ownership` flags of v1 and v2 (`--ownership-both`, `--ownership-flips`,
`--ownership-skew-sites`, `--ownership-below`, `--ownership-short-candidates`; `Cli.zig:550–581`) go with
their checkers. `--ownership-totals` stays: v3 reads it (`Cli.zig:1475`).

### 2.2 Core and the platforms are judged

`src/own3/Enforce.zig:650–654` clears the write table of every module outside the application ("Core and
the platforms authorise no write of their own"), and `:711–735` lets a refused line of core or a platform
stop no build, except evidence and a kept writer. This is sound today only because every public writer
copies (kernel §7, §12 item 5). Once the writers are in place, every `List.push` in `core/` or a platform
writes in place, so:

- the table is kept for every package, and the lowering writes an accepted line of core in place;
- a refused or limited line in core or a platform module stops every build that loads the module;
- the gate tests `check_test.zig` "ownership everywhere: core / node / html / browser / browser-inline /
  browser-tea holds no rejected or pending line" (lines 1800–1824, v1's) get v3 twins.

What v3 refuses there today (§3.2): `core` `Markdown` 1274:22; `browser-tea` `Tea` 505:12, 506:5 (two
lines); `browser` `Browser.Worker` 757:32; `browser-base` `Http` 1082:23 (`Http` and the `Gpu` modules
moved from `browser` to `browser-base`, which is in scope). No platform module is at the work limit
today (on 2026-11-22 five `Gpu` modules were, #2539). §30.7 O1's rule holds: a limit is not answered by
a `List.copy` in core or a platform. #2569's comment names three blind-round probes that
rely on this slice.

### 2.3 Lists: the writers in place, the trie gone

`core/List.beni`'s public writers copy today. `push` (287) copies up to 32 elements with `slice` and
moves to a trie above that (`triePush`); `set` (259) and `pop` (307) do the same at 256; `insertAt`
(389), `removeAt` (412) and `swap` (433) build with `slice` and `concat`; `append` (149) concatenates.
The trie is lines 604–1048 (`triePlain`, `trieGet`, `trieDrop`, `trieSet`, `triePush`, `triePop`,
`fromPlain`, `collapse` and their helpers, about 445 lines; the trie is named on 47 lines of the file).

After the switch each writer is `inplace_runtime.mjs`'s `plainWriters` (that file, line 49 on, is the
behaviour to keep, out-of-range included: the list itself is the answer) written in beni over `Js`:
one store, a `push`, a `pop` or a `splice`, and the base answered. A write whose base is a view first
makes it plain (`backend.md` §4). A construction (`[ …acc, x ]`) and a `++` that v3 accepts are lowered
in place too: v3 judges both today (52 `construction` and 49 `++` lines in the dumps;
`Frame.zig:4330`, `:17503`), so no building loop stays O(n²) when the trie goes. `List.copy` (367) is the
one public copy.

The view changes form: today it is `{ b, o, length, p, $plain }` with a lazy plain copy in `p`
(`viewOf`, 662; `viewPlain`, 591). Blind round BO found that the lazy copy would show an in-place write
of the base made before the first `$plain()` call (every attempt was refused). The target is
`{ $b, $o, length }`, read-only, no cache. The readers of `$plain()` that change (34 sites):

| Where | Sites |
|---|---|
| `core/` | `List.beni` 10, `String.beni` 4, `Debug.beni` 4, `Basics.beni` 1, `Binary.beni` 1, `Schema.beni` 1, `Js.js` 1, `Dict.js` 1 |
| platforms in scope | `node/Rt.beni` 1 (`elements`), `browser-inline/Inline.beni` 1 (1500) |
| platforms out of scope, must compile | `browser/Rt.beni` 1, `browser/Browser.beni` 1, `browser/Browser/WorkerWire.beni` 3 |
| compiler | `src/js/SchemaLower.zig:2419`, `src/js/derived_runtime.mjs:48` (and its `.min`), `src/js/Emit.zig:6091` (a reserved name) |

### 2.4 Dictionaries

`core/Dict.js`'s `insert`, `remove`, `swap`, `insertAt` and `permute` start with `cloned(d)` (lines
57–101). After the switch they edit `d` and answer it; `copy` keeps `cloned`. `permute` reads
`keys.$plain()` (97). This is the change that makes a fold of inserts O(n) again (#2569): today
`Url/Parser.beni`'s `prepareQuery`, `platforms/browser-base/Http.beni`'s `headersFrom` and every user fold of
`insert` or `update` are O(n²).

### 2.5 Records

Records are written in place today on `browser-inline` only (`Emit.zig:753`, `:4250`,
`Lower.recordUpdateInPlace` at `Lower.zig:7352`), through v1's clean bit or, since that platform names v3,
the v3 channel (`Emit.recordsInPlaceV3`). After the switch the v3 channel drives it on every platform but `browser` and `browser-tea` (§30.7 O4b), with the hoisted reads of kernel
§11 item 10 (`Lower.hoistReads`, `Emit.zig:7540`). `Record.copy` (`core/Record.js`) is the copy.

### 2.6 Cells

Nothing new in the lowering: a write inside a `Ref.update` or `Ref.modify` function is a list, record or
dictionary write like any other (report 165 §7). The phase is not converged for soundness on the base
(TRACKING: round set on `9a7679f82a` not converged; fix180 landed after it), so it is a blocker (§5).

### 2.7 The oracle runtimes

`src/js/inplace_runtime.mjs` (174 lines) goes: the default build is in place. `src/js/sanitize_runtime.mjs`
(280 lines) stays as the reference leg. It runs each accepted writer on `fresh(base)` (`start`, line 164),
so it still works over in-place writers; its trie branch (the header, `T`, the poisoning of the root) and
the old view's `b`/`o`/`p` go. The lowering's routing for the oracle (`Lower.listWriterAt`,
`Lower.routedWriterValue`, `_sanitize$writer`, `_sanitize$writerWait`) stays, under `--sanitize-lists`
only; in a default build a writer value is the plain in-place function, since every run of it is judged
(kernel §12 item 5).

### 2.8 The cache, the interface and the checked core

v1's summary block is in the cache entry (`cache/Entry.zig:69`), its cutoff in `check/Incremental.zig:164`,
and v2's block is in the checked core pack (`core_pack_main.zig:266`). **Landed since 2026-11-22** (#2549,
#2720): v3's block is in the module cache entry too (`own3/Block.zig`, kernel §7.1; `Enforce.restore`,
`Session.ownershipBlock`), with a cutoff (`Cutoff.transitive`) and the warm-against-cold test
(`own3_cache_test.zig`, `bench/ownership-v3-cache.mjs`). What is left of the slice: a v3 block in the
checked core pack, so that a cold build does not walk `core/` (§5.3), and the speed issues of E1. Jayson's
agents hold E1's remaining issues (#2743 and the speed issues).

### 2.9 v1 and v2

- **v1** (`src/own/`: `Ownership.zig` 23 140, `summary_bytes.zig` 1 626, `Message.zig` 731,
  `Enforce.zig` 411, `Hoists.zig` 350 lines) is deleted after the switch, with its block in the cache
  entry, its cutoff, its hook in `Session.zig`, `check/Driver.zig`, `check/Check.zig`, `Lower.zig` and
  `dump/ownership.zig`. v1's message texts (`own/Message.zig`) are the model for v3's (§3.1).
- **v2** (`src/own2/`, 172 files, 37 776 lines) is retired in two steps. v3 needs its place graph
  (`Groups.zig`), the demand facts and causes (`Facts.zig`), the lowering channel (`Hoists.zig`), the
  pre-pass and its edges (`Prepass.zig`, and `TopEdges.zig` through it), the report (`Report.zig`), the message
  helpers, `Place.zig`, `Ids.zig`, `Keyed.zig` (through `Groups.zig`) and `Enforce.Inputs`. `Groups.zig` imports v2's walk, so
  the import graph from `src/own3/` reaches 171 of 172 files. Step one moves what v3 calls into a
  shared directory; step two deletes the rest. `--ownership=v2`, the core pack's v2 block,
  `test-own2-mutations`, `test-lists-in-place-v2`, `tests/blackbox/own2_generated.zig` and
  `ownership-v2-known.txt` go with it.
- The build steps that test v1's or the oracle's in-place passes go or become one: `test-records-in-place`,
  `test-lists-in-place`, `test-lists-in-place-v2`, `test-records-lost`, `test-record-mutations`
  (`build.zig:872–911`). The `bench/ownership-*.mjs` scripts that compare v1 with v2 retire; the sweeps'
  `run.mjs` and `ownership-v3-dumps.mjs` stay.

### 2.10 What each platform changes

| Platform | Change |
|---|---|
| `node` | `Rt.beni:36` `elements` reads a view's `$b`/`$o`; nothing else (0 refusals) |
| `cloudflare` | 0 refusals in the platform. 16 of its 22 corpus programs are refused, every one at `{ Worker.Object.none \| … }` (an update of the platform's top-level record); 9 have no other refusal, 7 also refuse a function that writes its parameter and goes out of sight. The top-level record becomes a function (`none ⊤`), the fix §30.7 O1 decided for a top-level value; the programs follow |
| `browser-inline` | the `"lists"` and `"ownership"` keys go; its records are on v3's channel already; 0 refusals in the platform, 0 of 459 corpus pages refused |
| `browser-base` | `Http` 1082:23 (`headersFrom`'s `Dict.update` on `Js.read`'s answer: unknown) is refused, and stops every build once platforms are judged (§2.2); the `Gpu` modules walk within the budget |
| `html` | nothing (0 refusals) |
| `browser`, `browser-tea` (out of scope) | keep compiling: the `$plain()` readers of §2.3, and the platform refusals of §2.2 that stop builds. Records stay spreads (O4b) |

## 3. The refusals users will see

### 3.1 The diagnostic

v3 emits four codes (`own3/Enforce.zig:752–762`): `list_still_used` and `record_still_used` (titles LIST
/ RECORD CHANGED WHILE STILL IN USE), `false_ownership_word` and `ownership_limit`. The fix is chosen by
`copyFix` (line 214): `Record.copy`, `Dict.copy`, `Set.copy`, else `List.copy`. Today's text, for
`check/bad/inline/InPlaceLaterUse.beni`:

```text
-- LIST CHANGED WHILE STILL IN USE - tests/corpus/check/bad/inline/InPlaceLaterUse.beni:7:10

List.push xs is refused: later-use: it is read again at 8:22 (<call
List.length>)

The ownership checker refuses a write that it cannot show to be safe. Change a
copy (`List.copy`).
```

(On a platform that names v3, as this fixture's does; under `--ownership=v3` alone the last paragraph
still begins "The step 0 prototype of the ownership checker (`--ownership=v3`)": #2725 changed the first.)

v1's text for the same program shows line 7 and line 8 with carets and the rewritten line
`ys = List.push (List.copy xs) n`. A refusal of a cell or a fiber is worse: `call call <value>◆ is
refused`, and `value <call Task.spawn> is refused: call: a function that writes the contents of a cell it
captured runs in another fiber …`, under the LIST title. Slice E2 (§6) writes v3's messages at v1's level:
the two lines with carets, the copy rewritten in place, plain names for `<value>◆` and `<call …>`, a
title per kind (list, record, dictionary, a cell's contents, a function that writes), a refusal of
"unknown" at a top-level value worded as a top-level value. v1's codes `list_may_be_shared`,
`list_changed`, `record_may_be_shared`, `record_changed`, `top_level_list_changed`,
`record_not_closed` and `ownership_summary_size` have no v3 producer; E2 decides which v3 refusals carry
which, so the `.diag` goldens change once.

### 3.2 Every refusal, measured

Every root of `bench/ownership-roots.mjs` with `allOwnership` (3 382 roots on 2026-12-06, 2 963 on 2026-11-22: `tests/corpus`, the
examples, the bench apps, `core/`, every platform and test platform), dumped with
`dump --stage=ownership --ownership-everywhere --ownership=v3`, and `check` run on each root with a
refused or limited line. ReleaseSafe self-hosted beni, at `f1ba099900`. 10 roots did not dump: directories of programs
that the root list gives one platform (`browser/gpu`, `browser/dedicated`, `emit/prerender`, …), an
artefact of the list, not of v3.

| Roots | Measured | Refused | Refused lines | Limits | What they are |
|---|---:|---:|---:|---:|---|
| real applications (examples, bench apps) | 25 | 5 | 50 | 0 | must be won by precision or, where they share, take a copy |
| `core/` and the 7 platforms | 8 | 4 | 5 | 0 | must be clean before core writes run in place (§2.2) |
| test platforms | 9 | 1 (`gpu`) | 6 | 0 | test code; follows the real rows |
| positive fixtures (`run/`, `browser/`, `workers/`, `emit/`, `check/good`, …) | 2 376 | 151 | 709 | 3 | each takes a fix, a precision win, or becomes a refusal fixture (§4) |
| `.sanitize-lists-v3-refuses` fixtures (v3's live twins) | 190 | 190 | 790 | 0 | expect a refusal: all refused (3 by a platform-level code) |
| `.sanitize-lists-v2-refuses` fixtures (v2's fixed defects) | 223 | 219 | 754 | 0 | expect a refusal; v3 accepts 4 (`LoanStoredLocal`, `SanitiserEmptyValue`, `SanitiserFamilyCallApart`, `SanitiserNestedCallbackWrite`), each SAME in all four legs of the oracle on 2026-11-22 |
| `tests/corpus/ownership/` goldens | 551 | 452 | 3 279 | 4 | dump fixtures; most test a refusal on purpose |

**Real applications, by cause** (`dump` lines; the `check` of each exits 1):

| Program | Lines | Cause | Kind |
|---|---:|---|---|
| `examples/conduit` (`browser-tea`) | 29 | `entry Main.update …`: the runtime does not hand this as the function's own | precision, the entry rule; 2 of them are the ledger's (#2529, #2508 item 3). Moot after #966: judged again once Conduit is on `browser-inline` |
| | 1 | `value <call Tea.application>`: the runtime calls `init` with a value that the function does not own | the entry rule, as above |
| `bench/corpus` `FormValidation` | 5 | `andMap` 212–216: unknown | precision: a function held in a list (#2501 item 1, the owner's); with 128:9 (no v3 line), the ledger's 6 |
| `bench/corpus` `DictExtra` | 2 | 22:5, 64:15: a fold answers one cell at two places (were 4: 55:30 and 60:32 were won since) | precision (#2570) |
| `bench/corpus` `NotesApp` | 5 | `Dict.insert` / `Dict.remove` read again (history), `editNote` disjoint, `update edited` (answer of a function parameter), 261:11 a fold in a fold whose answer is not the callback's own | 3 share for real (the undo history keeps the old notes): `Dict.copy` in the app, as O1 did; 2 precision (#2550, #2570) |
| `examples/bike-wars` | 6 | `Game.handleInput` writes fields a function captured (5); `entry … explosions[*].ticksLeft=` (1) | precision (#2550, the entry rule). On `browser-tea`: judged again after its port (#966) |
| `examples/sternhalma` | 1 | 101:5 a fold answers one cell at two places | precision (#2570); on `browser-tea`, judged again after its port |
| `examples/todo/page` | 1 | `entry Main.update model.todos` | precision, the entry rule; the ledger's 1 |

`bench/corpus`'s `Ui.View.defaultStyle` update (1 line on 2026-11-22) and Conduit's 8 `escaped` lines and
`Login` 52:23 are accepted now.

For comparison, v1 under `--ownership-everywhere` refuses Conduit (6 record lines) and `bench/corpus`
(1 list, 10 record lines) too, and accepts the other three.

**Core and platforms**: `core` `Markdown` 1274:22 (a fold answers one cell at two places, precision);
`browser-tea` `Tea` 505:12, 506:5 (`Tea.tableFoldl`; out of scope, retired by #966); `browser`
`Browser.Worker` 757:32 (later-use); `browser-base` `Http` 1082:23 (`Dict.update` on `Js.read`'s answer:
unknown, #2569's `headersFrom`). No limits.

**Positive fixtures, by platform** (refused of measured): `node` 95 of 1 156; `browser-tea` 32 of 362;
projects with their own platform 6 of 223; `cloudflare` 16 of 22; `browser-inline` 0 of 459; `browser`
2 of 84; `html` 0 of 11. By first cause: unknown 61 (most at a top-level value or the entry), call 31,
later-use 19, supply 10, escaped 8, captured 8, disjoint 7, element 4, limit 3. 20 of them update a
top-level record (16 of them `Worker.Object.none`), the idiom of Elm's configuration records; v1
refuses it too where it writes records in place (`build/bad/everywhere/RecordTopLevel`).

**Which positive fixtures share for real** (measured 2026-11-22 on `27ef2d53e3`, not re-run; of the 151
refused today, 25 are DIFF, 80 SAME, 1 LIMIT, 2 PLAINFAIL and 41 do not run, and 2 are new: §9). A measurement-only compiler (two lines of
`own3/Enforce.zig` changed in a scratch build, never committed: every refused line routed as accepted and
no refusal reported) built each runnable refused fixture under `--lists-in-place`, and
`bench/ownership-sweeps/run.mjs --mode=inplace` compared it with the copying build:

| Group | Runnable | DIFF (shares for real) | SAME | LIMIT | PLAINFAIL |
|---|---:|---:|---:|---:|---:|
| `run/` | 93 | 23 | 69 | 1 | 0 |
| `browser/tea/` | 33 | 3 | 28 | 0 | 2 |
| `browser/inline/` | 14 | 0 | 14 | 0 | 0 |
| `browser/dom/` | 2 | 0 | 2 | 0 | 0 |

The 26 DIFF are fixtures that read an old version: `ListPersistence`, the `Sanitiser…` family (11),
`RecordInPlaceValues`, `RecordHoistValues`, `HeldElementInPlace`, `ViewBelowInPlace`,
`BranchValueInPlace`, `MarkdownLimits` and `CoreListFractionalIndex` (writes of a top-level value),
`CoreDictRest`, `CoreSetRest`, `FamilyFunctionRun`, `JsonDerivedValues`, `LetValuePolymorphism`;
`BallMachine`, `LogCommandContext`, `RecordUpdateCompare`. Each takes the fix its message names, or is
the owner's to retire where it tests persistence itself (§30.8's precedent). SAME is no proof of safety
(the output may not show the read), so the 113 SAME are precision work or, where the fixture only tests
another feature, a copy. 56 refused fixtures do not run (`workers/` 15, `writes/` 17, `emit/` 13,
`check/good` 4, `repkeys` 2, `typekeys` 1, nested `browser/tea` projects 4): `workers/` needs Miniflare.

The three positive limits are synthetic depth fixtures (`check/good/OwnershipAnnotationDag`,
`check/good/RequirementBelowDepth512`, `run/EvidenceDagBuildDepth32`): "a type has more than 4 096
locations". Under enforcement a limit is an error, so each is a precision item on the layout (kernel §8)
or moves to a refusal fixture with its reason.

### 3.3 v1's refusal fixtures

92 fixtures under `check/bad/` and `build/bad/` expect an ownership code today (85 on 2026-11-22). 76 of
them already carry v3's `list_still_used` or `record_still_used` (their platform names v3, or they were
re-recorded); 16 carry another code (`list_may_be_shared` 10, `ownership_limit` 2, `record_may_be_shared`,
`top_level_record_changed`, `view_changes_model` and `record_not_closed` 1 each), and with the word,
entry and summary-size fixtures of the front end they are E2's to settle. `check/bad/inline/CapturedSubscriptionShared`
is a v3 refusal now (its v1 expectation is kept in a `.ownership-v1` marker). The two v1 limit fixtures
`build/bad/inline/OwnershipRounds` and `OwnershipEntryRounds` are still v3-accepted; they move to
`check/good` or are deleted.

## 4. Goldens and tests

### 4.1 What changes

| What | Count | Change |
|---|---:|---|
| `tests/corpus/ownership/*.ownership` | 619 | 551 re-recorded as v3's dump (other summaries); 68 `.v2` deleted; `+everywhere` variants (63) fold into the plain one |
| `.sanitize-lists-v3-refuses` | 190 | the program no longer builds: each becomes a refusal fixture with its `.diag` (its `-refuses` file already names the exact refusals); the live/dead pairing stays in the name |
| `.sanitize-lists-v2-refuses`, `-v2`, `-v2-crash` | 227 / 347 / 1 | 219 become refusal fixtures as above; 4 that v3 accepts keep `.expected`; the markers go |
| `.sanitize-lists` (v1), `-crash`, `-refuses` | 22 / 3 / 15 | re-read under v3 and folded into the v3 pass |
| `.sanitize-lists-v3` | 124 | kept as the sanitiser pass |
| `.in-place` (v1 records) | 12 | deleted: records are in place by default |
| `check/bad`, `build/bad` ownership `.diag` | 92 | re-recorded with v3's message (E2); 2 move or go (§3.3) |
| positive fixtures refused | 151 | a copy (25 shown to share on 2026-11-22), a precision win, or a move to `build/bad` |
| `emit/` goldens | of 297 emit roots (`emit/core/` 33), 64 of 272 had on 2026-11-22 (not re-counted) an accepted construction, `++` or update; `emit/core/` 9 | change with the in-place lowering (records as assignments, constructions as pushes); list writer calls in app code are unchanged (`List$push(xs, v)`) |
| `run/` and `browser/` `.expected` | 0 | value semantics: no golden changes but the refused ones |
| run hashes | all | `core/` changes, so every program runs once |
| `check_test.zig` | 125 of 148 tests are ownership tests | 83 v3 tests lose `--ownership=v3 --ownership-everywhere`; 9 `ownership everywhere` tests change meaning (the flag is gone: "refused only under the flag" inverts); 15 `ownership entry` and 14 `ownership words` tests are re-read for v3's rows; the 6 "holds no rejected line" tests get v3 twins (§2.2) |
| `ordering_test`, `build_test`, `perf_test`, `corpus_test` | 1 / 1 / 2 / 5 sites of `--ownership=v3` | the flag goes |

`skills/beni/` (`SKILL.md:42–45`, `references/lists.md:113`, `references/syntax.md:206`) names
`list_still_used` and `record_still_used`; it changes with E2's text and with in-place records on `node`.

### 4.2 Pages under `browser/dom/` and `browser/tea/`

They run in the gates under happy-dom. With lists in place, a renderer that compares a kept item by
identity changes behaviour: #2504 (the `dom` lowering's by-reference `For`, owner's decision, open). No
fixture under `browser/` carries `unkeyed_for` any more: a `For` whose items are not simple values needs a
key (commit `4e17402a4a`; `check/bad/markup/UnkeyedFor*`). On 2026-11-22 the 2 refused `dom` pages and 28
of 33 refused `tea` pages were SAME in place and 3 `tea` pages DIFF. **Decided 2026-12-06** (§7 item 1):
#966 retires both renderers before E5, so these pages are judged after their port to `browser-inline`,
where the renderer reads the write set, not identity (CLAUDE.md rule 8), and #2504 is moot.

### 4.3 What replaces the oracle's legs

Today the sweeps have four legs (`run.mjs --mode=both`): the plain copying build (the reference), the
sanitised build, the in-place oracle, and plain vs in-place under `--release`. After the switch the
copying build is gone, so:

- **reference**: `--sanitize-lists` (development): each accepted writer runs on a fresh copy and the old
  base is poisoned. A run that does not trap printed what value semantics prints. A `run/` fixture's
  `.expected` stays its reference;
- **leg 1**: the default development build, compared with the reference;
- **leg 2**: the default `--release` build, compared with the reference (research report 141's role);
- a trap in the reference is TRAP; a difference in leg 1 or 2 is DIFF or RDIFF.

`run.mjs`, `corpus.mjs` and every generator keep working with the flags changed. The corpus's v3 pass
(`corpus_test.zig:2373`, `:2887`, `:3611`) becomes the sanitiser pass over every `run/` fixture. A
measurement-only "accept every refusal" build, as used in §3.2, is worth keeping as a build option that
`gates` refuses (as `-Downership-v2-mutation` is): it is how a refusal is shown to be real sharing.

## 5. What blocks it

### 5.1 Precision that real programs need

Only real programs (the brief's rule; the fixtures follow). Re-planned 2026-12-06 after §7 item 1: every
example page is on `browser-tea` today (Conduit, Bike Wars, Steer, Sternhalma, the chat page and the todo
page), and #966 ports them to `browser-inline` before E5. So E3 does no work on `browser-tea` or `dom`:
the entry rule as `Tea.application` hands the model, `Tea.tableFoldl`, and #2504's identity compare
leave E3, and the examples are judged after their port, on `browser-inline` (whose platform and 459
pages v3 refuses nothing of today). E3, in order:

| Item | Programs (lines) | Issue |
|---|---|---|
| a fold whose answer holds one cell at two places | `bench/corpus` `DictExtra` 2, `core` `Markdown` 1 (and Sternhalma 1, on `browser-tea`) | #2570, the first lane: **won 2026-12-06** (kernel §6 rule 8, *One cell at two places of the answer, where the write reaches it*); also `Tea.tableFoldl` 505:12, 506:5 |
| a fold inside a fold's callback, whose answer is not the callback's own | `NotesApp` 261:11 | #2570 |
| an answer of a function parameter updated | `NotesApp` 199:58 | #2550 |
| `Dict.update` on an unknown value (`headersFrom`) | `browser-base` `Http` 1082:23, in scope since `Http` moved there | #2569 |
| a function held in a list (`andMap`) | `FormValidation` 5 (+ 128:9, no v3 line) | #2501 item 1 (owner, §7 item 2) |
| the ported examples, measured on `browser-inline` | Conduit, Bike Wars, Steer, Sternhalma, chat page, todo page | after #966: a lane per cause found |

Left E3 with #966 (on `browser-tea` today; each is judged again after the port, and only what is
refused there comes back): Conduit's 29 entry lines and its `Tea.application` line (#2529, #2508 item 3;
the 8 `escaped` lines and `Login` 52:23 of 2026-11-22 are accepted already), the todo page's and Bike
Wars' entry lines, Bike Wars' captured fields (#2550's other half), `Tea.tableFoldl` 505:12, 506:5, and
#2504. Out of scope and not E3's: `browser` `Browser.Worker` 757:32. The work limit on the `Gpu` modules
(#2539) is gone: they walk within the budget in `browser-base`.

Real sharing that takes a copy in the program (O1's rule for bench and example apps, E4): `NotesApp`'s
history (3) and `Worker.Object.none` in `cloudflare`'s programs. `Ui.View.defaultStyle` is accepted now.

### 5.2 Soundness phases

- **Cells and fibers** (kernel §13): **converged.** After the round set on `9a7679f82a` (BP's two
  faults, fixed by fix180), the rounds found the class of kernel §13 item 12 (d), code that runs after a
  page's defect, seven times, and it was closed as a class (a hosting function a started closure runs is
  started only where nothing else the closure runs can park it masked or lend it). v3 converged on
  `e22c75218e` (2026-11-27) and, after the record and `Dict` work, a third time on `52a2c39378` (blind
  rounds DS–DV and code reader CR18, all clean). The issues the phase closed since 2026-11-22: #2598,
  #2599, #2600, #2604, #2605, #2609, #2610, #2613, #2622, #2633, #2638, #2653, #2674, #2695, #2696,
  #2697, #2698, #2701, #2702, #2703, #2708, #2709, #2710, #2712, and #2521 (a `Ref`'s contents written in
  place by `Ref.update`). Kernel §13, *What it does not cover yet*, still lists what it refuses; each is
  a refusal, not a hole.
- **Writes inside core and platform modules**: never in place so far, so no blind round has tested them.
  After E4 (§6) they are in place; a blind round over programs that drive core's own writers (`Markdown`,
  `Dict.fromList`'s `put`, `List`'s builders) is owed before the switch.
- **The real lowering**: the rounds tested the oracle's routing (`_sanitize$list`), and since #2745 a
  fifth leg builds `browser-inline` pages as users get them (records in place through v3's channel, lists
  copied). The in-place list writers of §2.3 are not built yet: the representation slice (E6) is a new
  emitter and needs its own rounds: the legs of §4.3 over every sweep family, and a blind round.
- **Views**: a write to a base while a view of it is live is refused today because the view is read as
  sharing the base (blind round BO). With `$b`/`$o` and no cache, a fixture pins it.

No phase is missing from v3's coverage: lists, records, dictionaries and cells are the four kinds of cell
`backend.md` §4 writes in place.

### 5.3 Performance

`fast-compiler.md` §2: type checking above 250 k lines/s per core; a cold build of 100 k lines under
800 ms. `ownership-checker.md` §28.8: the pass adds at most 10 % to `check`.

- The ledger script (`bench/ownership-v2-review.mjs --checkers=v1,v3 --roots=real --jobs=1 --runs=3`,
  ReleaseFast LLVM, 2026-12-06, load 5 to 8): v3's pass on the 33 real roots takes 1 974 ms for 589 791
  lines, 299 k lines/s (194 k on 2026-11-22), and each root still walks `core/` (22 886 lines, 57 ms).
  `browser-base` takes 800 ms (50 k lines/s: the `Gpu` modules, which walk to the end now where they
  stopped at the limit before); Conduit 134 ms (221 k lines/s); every other root is above 300 k lines/s.
  The script's v1 and v2 timing columns no longer parse (each says "failed"); its v3 part and the ledger
  do.
- Whole process (§1; ReleaseFast LLVM, `--jobs=1`, best of 5, load 5): cold, v3 adds 36 ms to a
  one-module program and 168 ms to Conduit, the walk of `core/` that the checked core pack does not
  supply; warm, with the v3 cache (#2549), 1 ms and 41 ms (Conduit is refused, and a module with a
  refusal is walked in each build).
- Not measured here: the 100 000-line benchmark (`zig build bench -- --generate=100000`), which runs no
  ownership pass today because it has no platform; after the switch it runs v3. §30.7 O4's gate holds:
  E1 measures it, Conduit and the corpus pages with the pass on, and a miss of §2 or §28.8 is reported
  to the owner before the switch, not after.

### 5.4 Determinism

`dump --stage=ownership --ownership=v3` of Conduit, `bench/corpus`, the todo page, `core`,
`browser-inline`, `browser-base` and Bike Wars: byte for byte the same at `--jobs=1`, `--jobs=2` and
`--jobs=8` (2026-12-06). The blind rounds' determinism checks (hundreds of projects at 1 and 8 jobs,
TRACKING) are outside the gates. The gates test v1's reports (`blackbox_test.zig:4980`, `:5031`,
`cache_test.zig:5862`) and, since #2549, one v3 project built warm at `--jobs=1` and `--jobs=8` against a
cold oracle (`own3_cache_test.zig:458`). Kernel §8 notes that the
location table's work counts per module and depends on the order of declarations; a v3 test at
`--jobs=1` and `--jobs=8`, diagnostics and emitted files, joins the gates in E5.

## 6. The slices, in order

Each lands green on its own. "Nothing emitted moves" means run hashes unchanged.

1. **E1 — v3 in the cache, the interface and the checked core** (#2549). A v3 block per module in the
   cache entry and the pack, a cutoff on it, core read from the pack. *Done:* a warm build hits the
   cache under v3; a warm rebuild after a contract-only edit equals a cold build (a blind test); the
   one-module program, Conduit, the corpus pages and the 100 000-line benchmark measured with v3 against
   `fast-compiler.md` §2 and §28.8, and any miss reported. Nothing emitted moves. *As of 2026-12-06:* the
   cache entry, the cutoff and the warm-against-cold tests have landed (#2549, #2720, §2.8); the pack
   block and the speed issues remain (#2743 and the speed issues, Jayson's agents).
2. **E2 — v3's messages.** The text of §3.1 at v1's level, the codes settled, `skills/beni/` updated.
   *Done:* every refusal fixture's v3 text reviewed; no "prototype" or internal names in a message.
3. **E3 — precision for real programs** (§5.1), one issue per lane, measured by the ledger and the root
   dumps, never a line from accepted to refused on a real root. Parallel to E1 and E2. *Done:* every real
   application and `core/` accepted, or what stays refused is real sharing with its copy in the program;
   the owner's platform-fact decisions applied (§7). Since §7 item 1 was decided, E3 works on `node`,
   `browser-inline`, `browser-base` and `core/` only; the example pages enter E3 when #966 has ported
   them to `browser-inline`. First lane: #2570.
4. **E4 — copies where programs share for real.** `NotesApp`'s history, `cloudflare`'s
   `Worker.Object.none` as a function, the 25 DIFF fixtures still refused (`Ui.View.defaultStyle` is
   accepted now). Under v1 these copies change
   no output. *Done:* the corpus and the apps print the same; v3's refusal count falls by those lines.
5. **E5 — v3 enforces, nothing emitted moves.** v3 is the checker in every `check` and `build`; every
   build enforces; the `"lists"` key, `--ownership-everywhere`, `--records-in-place` and
   `--ownership=` go; core and platform refusals stop builds (§2.2); the v3 refusal fixtures become
   `build/bad`/`check/bad` fixtures with `.diag`; `ownership/` goldens re-recorded; the v3 determinism
   test joins the gates. Writers still copy, so no output changes (§30.7 O4's acceptance).
   *Done:* gates green, no golden changed but refusals and dumps, run hashes unchanged except the
   `browser-inline` modules whose record verdicts differ between v1 and v3: their records are written
   in place today through v1's clean bit or v3's channel (`Emit.zig:753`, `:4250`) and move to v3's channel with its
   hoisted reads, so the emitted module changes where the two disagree though no output does. That
   count is not measured here; the PR lists each such module.
6. **E6 — the representation and the in-place lowering, together** (§30.7 O5 on v3). §2.3 to §2.5: the
   writers of `core/List` and `core/Dict` in place, the trie and `$plain()` gone, views `{ $b, $o,
   length }`, constructions and `++` in place, records in place on every platform but `browser` and
   `browser-tea`, `inplace_runtime.mjs` and `--lists-in-place` deleted, the sanitiser reduced to the new
   forms. *Done:* every `run/`, `browser/` and `workers/` golden unchanged; `emit/` goldens changed only
   in the lowering; `run/MarkdownLimits` back to a fold of `insert` in O(n) and a timing scenario for a
   fold of 100 000 inserts; `size-parts.mjs` finds no trie; `bench/arrays`, TodoMVC, Conduit and
   research 29's harness measured before and after; the four legs of §4.3 over every sweep family and a
   blind round on the new emitter. #2569 closes.
7. **E7 — the shared part of v2 moved.** Place graph, facts, channel, pre-pass, report into a shared
   directory that `src/own3/` imports. *Done:* `src/own3/` imports nothing from `src/own2/`; nothing
   emitted moves.
8. **E8 — v1 and v2 deleted** (§2.9), with their flags, build steps, cache block, pack block, goldens
   and markers. *Done:* gates green, `--ownership` unknown, the cache entry and pack versions bumped.
9. **E9 — documents.** Kernel §0 and §7 (v3 is the checker; core and platforms authorise writes),
   `ownership-checker.md` §30.7 *As built*, `backend.md` §4's "specified, not built" notes, `language.md`
   §6.8, `boundary.md` §5.2, `CLAUDE.md`'s M3 paragraph. Each passage it rewrites is listed in the PR.

E1, E2, E3 and E4 have no order between them. E5 waits for E1 (cost), E2 (text), E3 and E4 (real
programs and core clean), and #966 (§7 item 1, decided). The cells phase has converged (§5.2). E6 waits
for E5. E7 and E8 wait for
E5 (E8 for E6 too, since the oracle tests read v1 until then).

## 7. Decisions that are the owner's

1. **The order of the switch against #966** (browser-inline becomes `browser`; `browser-tea` and the `dom`
   renderer retire). **Decided by the owner on 2026-12-06: #966 comes before E5**, as recommended. Every
   example page (Conduit, Bike Wars, Steer, Sternhalma, the chat page, the todo page) and 362 corpus
   programs are on `browser-tea`, and `browser` and `browser-tea` held all the platform refusals and
   limits of §2.2 and #2504's identity compare; `browser-inline` has no refusal in its platform and none
   in its 459 pages. What it moves (§5.1): the entry rule as `Tea.application` hands the model
   (Conduit's 30 lines, the todo page's and Bike Wars' entry lines), `Tea.tableFoldl`, and #2504 leave
   E3; the examples are judged after their port to `browser-inline`; E5 waits for #966. The cost stands:
   #2569's quadratic `Dict` folds stay in production until E6.
2. **The platform facts that hold real programs**, already open: #2551 (a command's message is delivered
   once; `update` cannot tell it from a view event's) and #2508 item 3 (a contract for `Cmd.map`'s
   function), which held Conduit's 8 `escaped` lines (accepted today; whether the ported Conduit needs them
   is measured after #966); #2501 item 1 (a contract on a function held in a
   list or a record), which holds `FormValidation`'s 6. Without them those lines stay refused, and the
   rule "a safe real program is never refused" holds E5. The recommendations are in those issues.

Everything else here follows from decided rules: real sharing in an app or a fixture takes the copy its
message names (§30.7 O1); a top-level default record becomes a function (O1); limits are not answered by
a copy in core or a platform (O1); budget misses are reported, not worked around (rule 10); records stay
spreads on `browser` and `browser-tea` (O4b).

## 8. Reproduce

Scratch was `~/.cache/beni-agents/enf183/` (removed) on 2026-11-22 and `~/.cache/beni-agents/plan244/` (removed)
on 2026-12-06; §9 and §10 keep the per-fixture results. The commands:

```sh
zig build beni-fmt-check                       # installs zig-out/safe/bin/beni (ReleaseSafe, self-hosted)
zig build test-perf "-Dtest-filter=generated module of §7.6"   # installs zig-out/perf/bin/beni
# every root, allOwnership: o1Roots(repo, scratch, { allOwnership: true }) from bench/ownership-roots.mjs,
# each: beni dump --stage=ownership --ownership-everywhere --ownership=v3 <argv>, and beni check
# --no-cache --ownership-everywhere --ownership=v3 <argv> where the dump has a refused or limit line
node bench/ownership-v2-review.mjs --beni=zig-out/perf/bin/beni --runs=3 --jobs=1 --roots=real --checkers=v1,v3
# the same dumps of every root, one file each: bench/ownership-v3-dumps.mjs, with o1Roots's allOwnership
# set to true (the script leaves out the ownership goldens with a refused line otherwise)
TMPDIR=<disk> node bench/ownership-v3-dumps.mjs zig-out/safe/bin/beni <out> 10
# whole process (§1, §5.3): best of 5 of each, ReleaseFast, for Hello.beni (one module), examples/conduit,
# bench/corpus and examples/todo/page with the argv o1Roots gives them
beni check --jobs=1 --no-cache [--ownership=v3 --ownership-everywhere] <argv>
beni check --jobs=1 --cache-dir=<fresh dir> [--ownership=v3 --ownership-everywhere] <argv>
node bench/ownership-sweeps/corpus.mjs <out>   # then keep the refused fixtures in <out>/LIST
node bench/ownership-sweeps/run.mjs --beni=<accept-every-refusal build> --checker=v3 --mode=inplace --jobs=2 <out>
```

The accept-every-refusal build: in `src/own3/Enforce.zig`, `channel.add(…, l.refused, …)` given `false`
(line 620) and the refusal loop's `if (!l.refused) continue;` made `continue` (line 723), built to its
own prefix and reverted.

## 9. Appendix: every refused positive fixture

Today's 151 (2026-12-06), grouped by the cause of its first refused line. *Lines*: refused lines in the
dump. *In place (2026-11-22)*: the verdict of §3.2's measurement-only build of 2026-11-22, not re-run
(DIFF: shares for real; SAME: the output does not show a difference; not run: no runner, or `workers/`;
new: refused since). The 49 fixtures of 2026-11-22's list that are not here are accepted today.

### unknown (61)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `browser/dom/StatefulNested` | browser | 1 | SAME |
| `browser/tea/ConduitEditor` | browser-tea | 30 | not run |
| `browser/tea/ConduitReader` | browser-tea | 30 | not run |
| `browser/tea/ConduitTour` | browser-tea | 30 | not run |
| `browser/tea/ExchangeRows` | browser-tea | 1 | SAME |
| `browser/tea/LetMarkupHandler` | browser-tea | 3 | SAME |
| `browser/tea/PointerInput` | browser-tea | 1 | SAME |
| `browser/tea/StatefulNested` | browser-tea | 1 | SAME |
| `browser/tea/StoredBranchPlacement` | browser-tea | 2 | SAME |
| `browser/tea/TemplateChildren` | browser-tea | 2 | SAME |
| `browser/tea/TodoPage` | browser-tea | 1 | PLAINFAIL |
| `browser/tea/VerifyAttributeOrder` | browser-tea | 1 | SAME |
| `browser/tea/WebGpuInputs` | platform | 7 | SAME |
| `check/good/AliasAcrossModules` | node | 1 | not run |
| `run/ChildProcessInputFaults` | platform | 4 | new |
| `run/CoreDictRest` | node | 8 | DIFF |
| `run/CoreListFractionalIndex` | platform | 22 | DIFF |
| `run/CoreSetRest` | node | 4 | DIFF |
| `run/EvalOrderLiterals` | node | 1 | SAME |
| `run/FieldColouringSchema` | node | 30 | SAME |
| `run/JsonDerivedValues` | node | 2 | DIFF |
| `run/LetHelperJoinedMethod` | node | 1 | SAME |
| `run/ListPersistence` | node | 16 | DIFF |
| `run/MarkdownLimits` | node | 8 | DIFF |
| `run/PayloadUnreadField` | node | 2 | SAME |
| `run/PhantomAliasUnifiesByExpansion` | node | 1 | SAME |
| `run/SanitiserCellLoanKeptApart` | node | 2 | SAME |
| `run/SanitiserEtaChainApart` | node | 1 | SAME |
| `run/SanitiserEtaWideTupleApart` | node | 4 | SAME |
| `run/SanitiserFamilyBaseApart` | node | 6 | SAME |
| `run/SanitiserFamilyDepthApart` | node | 3 | SAME |
| `run/SanitiserReturnedClosureApart` | node | 6 | SAME |
| `run/SanitiserRowOwnWordApart` | node | 1 | SAME |
| `run/SchemaDeclDepth` | node | 8 | SAME |
| `run/SchemaDepth` | node | 10 | SAME |
| `run/SchemaTypeConstructorArgument` | node | 2 | SAME |
| `workers/HostFaultFull` | cloudflare | 1 | not run |
| `workers/HostFaultPut` | cloudflare | 1 | not run |
| `workers/ObjectAlarmTooFar` | cloudflare | 1 | new |
| `workers/ObjectAsk` | cloudflare | 2 | not run |
| `workers/ObjectCounter` | cloudflare | 5 | not run |
| `workers/ObjectDeep` | cloudflare | 2 | not run |
| `workers/ObjectDevImport` | cloudflare | 1 | not run |
| `workers/ObjectHibernate` | cloudflare | 2 | not run |
| `workers/ObjectHolders` | cloudflare | 2 | not run |
| `workers/ObjectIsolation` | cloudflare | 3 | not run |
| `workers/ObjectNoReply` | cloudflare | 3 | not run |
| `workers/ObjectRefused` | cloudflare | 2 | not run |
| `workers/ObjectRpc` | cloudflare | 2 | not run |
| `workers/ObjectSocket` | cloudflare | 2 | not run |
| `workers/ObjectStorage` | cloudflare | 1 | not run |
| `workers/ObjectWake` | cloudflare | 4 | not run |
| `writes/BaseRules` | browser-tea | 1 | not run |
| `writes/C2SeventeenMessages` | browser-tea | 17 | not run |
| `writes/Conduit` | browser-tea | 30 | not run |
| `writes/IndexGuard` | browser-tea | 1 | not run |
| `writes/ListRows` | browser-tea | 1 | not run |
| `writes/StatsConstructors` | browser-tea | 3 | not run |
| `writes/StatsLists` | browser-tea | 1 | not run |
| `writes/TagCut` | browser-tea | 9 | not run |
| `writes/TagHeader` | browser-tea | 4 | not run |

### call (31)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `browser/tea/BallMachine` | browser-tea | 115 | DIFF |
| `repkeys/TopLevel` | node | 3 | not run |
| `repkeys/Unboxed` | node | 1 | not run |
| `run/FamilyFunctionRun` | node | 1 | DIFF |
| `run/NeedAcrossModules` | node | 4 | SAME |
| `run/NeedCarriedAcrossModulesApart` | node | 1 | SAME |
| `run/NonRegularMatchRelease` | node | 1 | SAME |
| `run/SanitiserAltCodes` | node | 2 | SAME |
| `run/SanitiserAnswerWholeApart` | node | 1 | SAME |
| `run/SanitiserFunctionResultApart` | node | 3 | SAME |
| `run/SanitiserHandedWriterApart` | node | 2 | SAME |
| `run/SanitiserLabelKeepsApart` | node | 1 | SAME |
| `run/SanitiserLevelCallerNeedApart` | node | 1 | SAME |
| `run/SanitiserNeedApart` | node | 5 | SAME |
| `run/SanitiserNeedCarriedCallApart` | node | 1 | SAME |
| `run/SanitiserNeedCarriedEnvApart` | node | 1 | SAME |
| `run/SanitiserNeedCarriedFoldApart` | node | 1 | SAME |
| `run/SanitiserNeedCarriedPartialApart` | node | 1 | SAME |
| `run/SanitiserNeedCarriedRunnerApart` | node | 1 | SAME |
| `run/SanitiserNestedPassOn` | node | 2 | DIFF |
| `run/SanitiserOpenTupleLevelApart` | node | 3 | SAME |
| `run/SanitiserRecordKeptThenWritten` | node | 4 | DIFF |
| `run/SanitiserRowBelowRootApart` | node | 4 | SAME |
| `run/SanitiserRowChainApart` | node | 2 | SAME |
| `run/SanitiserRowOneKidApart` | node | 2 | SAME |
| `run/SanitiserRowWiderCallerApart` | node | 2 | SAME |
| `run/SanitiserRowWildBelowRootApart` | node | 1 | SAME |
| `run/SanitiserSeenFunctionNeed` | node | 3 | DIFF |
| `run/SanitiserSuppliedFunctionApart` | node | 4 | SAME |
| `typekeys/Records` | node | 1 | not run |
| `writes/B3HelperRecord` | browser-tea | 1 | not run |

### later-use (19)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `browser/tea/BikeWars` | browser-tea | 6 | not run |
| `browser/tea/LogCommandContext` | browser-tea | 1 | DIFF |
| `check/good/StandaloneOwnershipFlag` | node | 1 | not run |
| `emit/release/app/SpecRecordLambdaUpdate` | node | 1 | not run |
| `run/BranchValueInPlace` | node | 3 | DIFF |
| `run/CallbackPairFresh` | node | 1 | SAME |
| `run/HeldElementInPlace` | node | 1 | DIFF |
| `run/LetValuePolymorphism` | node | 4 | DIFF |
| `run/RecordHoistValues` | node | 2 | DIFF |
| `run/RecordInPlaceValues` | node | 2 | DIFF |
| `run/SanitiserPatternStoredBackApart` | node | 1 | SAME |
| `run/SanitiserRecordInnerKept` | node | 6 | DIFF |
| `run/SanitiserRecordKeptInLiteral` | node | 5 | DIFF |
| `run/SanitiserRowApart` | node | 1 | SAME |
| `run/SanitiserRowKeptApart` | node | 2 | SAME |
| `run/ViewBelowInPlace` | node | 1 | DIFF |
| `writes/CapW` | browser-tea | 1 | not run |
| `writes/DictSequence` | browser-tea | 4 | not run |
| `writes/ListEditReads` | browser-tea | 6 | not run |

### supply (10)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `browser/tea/OpaquePageKeys` | browser-tea | 2 | SAME |
| `browser/tea/OpaqueUpdate` | browser-tea | 2 | SAME |
| `browser/tea/Sternhalma` | browser-tea | 1 | PLAINFAIL |
| `run/SanitiserAnswerHandedOnApart` | node | 6 | SAME |
| `run/SanitiserFoldKeepsAnswerApart` | node | 1 | SAME |
| `run/SanitiserHandedBackApart` | node | 9 | SAME |
| `run/SanitiserLevelCallerSupplyApart` | node | 1 | SAME |
| `run/SanitiserRecordForwardedInList` | node | 2 | DIFF |
| `run/SanitiserTraversalApart` | node | 1 | SAME |
| `writes/B3WrappedUpdate` | browser-tea | 2 | not run |

### escaped (8)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `run/EtaReduceHostValue` | platform | 2 | SAME |
| `run/ListSanitiserHiddenHolderV2` | platform | 2 | SAME |
| `run/ListSanitiserHiddenHolder` | platform | 1 | SAME |
| `run/SanitiserFamilyDepthRunApart` | node | 1 | SAME |
| `run/SanitiserFamilyJoinBelowApart` | node | 23 | SAME |
| `run/SanitiserFoldedTypeApart` | node | 1 | SAME |
| `run/SanitiserGenericClosureApart` | node | 7 | SAME |
| `run/SanitiserRowNestedLevelApart` | node | 5 | SAME |

### captured (8)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `run/JoinedClosureExclusiveCalls` | node | 2 | SAME |
| `run/JoinedClosureExclusive` | node | 2 | SAME |
| `run/JoinedClosureTablesExclusive` | node | 5 | SAME |
| `run/OnceExclusiveArms` | node | 1 | SAME |
| `run/SanitiserClosureSlotHolderApart` | node | 1 | SAME |
| `run/SanitiserLocalFunctionRead` | node | 4 | DIFF |
| `run/SanitiserOnceLaterRead` | node | 7 | DIFF |
| `run/SanitiserSplitInClosure` | node | 10 | DIFF |

### disjoint (7)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `browser/dom/KeyedEnds` | browser | 5 | SAME |
| `browser/tea/KeyedEnds` | browser-tea | 5 | SAME |
| `run/SanitiserCellCapture` | node | 3 | SAME |
| `run/SanitiserFamilyApart` | node | 4 | SAME |
| `run/SanitiserFoldStoredApart` | node | 2 | SAME |
| `run/SanitiserRowLevelApart` | node | 3 | SAME |
| `run/SanitiserRowWider` | node | 4 | SAME |

### element (4)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `run/SanitiserLevelResultEscapedApart` | node | 1 | SAME |
| `run/SanitiserLevelResultFamilyApart` | node | 1 | SAME |
| `run/SanitiserOperandBeforeSplit` | node | 1 | DIFF |
| `run/SanitiserPassedTupleRowApart` | node | 1 | SAME |

### limit (3)

| Fixture | Platform | Lines | In place (2026-11-22) |
|---|---|---:|---|
| `check/good/OwnershipAnnotationDag` | node | 0 | not run |
| `check/good/RequirementBelowDepth512` | node | 0 | not run |
| `run/EvidenceDagBuildDepth32` | node | 0 | LIMIT |


## 10. Appendix: v1's refusal fixtures under v3

*Measured 2026-11-22, not re-run; §3.3 has the counts of 2026-12-06 (`CapturedSubscriptionShared` is refused
under v3 today).*

| Fixture | v1 code | v3 |
|---|---|---|
| `build/bad/EntryNested` | misplaced_ownership_word | not measured (needs its own flags); a word fixture |
| `build/bad/EntryNotRecord` | misplaced_ownership_word | not measured (needs its own flags); a word fixture |
| `build/bad/EntryOnResult` | misplaced_ownership_word | not measured (needs its own flags); a word fixture |
| `build/bad/EntryOutside` | misplaced_ownership_word | MISPLACED OWNERSHIP WORD |
| `build/bad/EntryRecordAlias` | misplaced_ownership_word | not measured (needs its own flags); a word fixture |
| `build/bad/EntryUnknownField` | misplaced_ownership_word | not measured (needs its own flags); a word fixture |
| `build/bad/everywhere/ConduitArticleErrors` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitBoundTagger` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitCarriedHandler` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitDirectTagger` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitForwardedTagger` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitHomeFeedErrors` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitIdentityTagger` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitLambdaTagger` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitMappedErrors` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitPassedTagger` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitProfileErrors` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitProfileFeedErrors` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitRowErrors` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/ConduitWrappedMarkup` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/EverywhereLaterUse` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/OwnershipEscaped` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/OwnershipLevel` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/RecordMayBeShared` | record_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/everywhere/RecordStillUsed` | record_still_used | RECORD CHANGED WHILE STILL IN USE |
| `build/bad/inline/ConduitRetainedMarkup` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipAlias` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipBorrowedAppend` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipCaptured` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipConcurrentFiber` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipConcurrentSoon` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipEntryRounds` | ownership_limit | accepted |
| `build/bad/inline/OwnershipFoldClosure` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipFoldEscape` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipFoldNestedShared` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipFoldSecondKey` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipFoldSharedStart` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipHeldOperand` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipInitCapturedCarried` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipInitCapturedLiteral` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipInitCapturedRecord` | list_still_used,record_may_be_shared,list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipInitCapturedTop` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipLaterUse` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipLimit` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipPending` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipQueuedSnapshot` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipRecursiveChildren` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipRecursiveChildrenUpdate` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipRounds` | ownership_limit | accepted |
| `build/bad/inline/OwnershipSubscriptionTapAliases` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/OwnershipUnknownTreeResult` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/RecordCallbackKeeps` | record_may_be_shared | RECORD CHANGED WHILE STILL IN USE |
| `build/bad/inline/RecordConstructorValue` | record_still_used | RECORD CHANGED WHILE STILL IN USE |
| `build/bad/inline/RootsPayloadRecord` | record_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `build/bad/inline/RootsSharedRecord` | record_still_used | LIST CHANGED WHILE STILL IN USE |
| `build/bad/TrustedTypesRaw` | - | not measured (needs its own flags); a word fixture |
| `check/bad/core/MisplacedOwnershipWord` | misplaced_ownership_word | MISPLACED OWNERSHIP WORD |
| `check/bad/core/MisplacedResultSelector` | misplaced_ownership_word | MISPLACED OWNERSHIP WORD |
| `check/bad/inline/BridgeBlockResult` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/BridgeCallbackReturnsParameter` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/BridgeCaptureOperand` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/BridgeCaptureResult` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/BridgeCaseResult` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/BridgeFoldBorrow` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/BridgeRecursiveCapture` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/CapturedSubscriptionShared` | list_still_used | accepted |
| `check/bad/inline/FunctionElementBorrowed` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/FunctionElementShared` | list_still_used,top_level_list_changed | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/InPlaceLaterUse` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/ListFormsShared` | top_level_list_changed,list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/ListPersistenceShared` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/ListPrependShared` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/ListSpreadShared` | list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/NeedMessage` | list_still_used,list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/OwnershipLimitPessimistic` | ownership_limit,list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/RecursiveUnknownFunction` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/RefConstructShared` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/RefUpdateShared` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/SchemaConversionShared` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/SchemaRuntimeCapturedList` | list_may_be_shared | LIST CHANGED WHILE STILL IN USE |
| `check/bad/inline/UnknownCalleeShared` | list_may_be_shared,list_still_used | LIST CHANGED WHILE STILL IN USE |
| `check/bad/InvalidOwnershipSummarySize` | invalid_ownership_summary_size,ownership_summary_size | INVALID OWNERSHIP SUMMARY SIZE |
| `check/bad/OwnershipTypeWordOutsidePlatform` | misplaced_ownership_word | MISPLACED OWNERSHIP WORD |
| `check/bad/OwnershipWordOutsidePlatform` | misplaced_ownership_word | MISPLACED OWNERSHIP WORD |
| `check/good/markup/RawAttribute` | - | accepted |
