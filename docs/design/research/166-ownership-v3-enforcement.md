# 166 — Enforcing the ownership checker v3: the plan

*Research report, 2026-11-22. Read-only planning lane for #2569. Base: `ownership-v2-design-review` at
`27ef2d53e3` (PR #2585). The checker v3 is `src/own3/`, behind `--ownership=v3`; its contract is
`ownership-v3-kernel.md`. The owner's decisions this plan applies: `backend.md` §4, *The representation:
a plain array* and *Every platform edits in place*; `ownership-checker.md` §30; records written in place
like JavaScript (2026-11-15). No copying fallback, no refcount, no warning mode, no manifest key; a safe
real program is never refused. No code changes in this lane.*

---

## 1. Result

- **Turning v3 on is not one flag.** Five switches change together (§2): the checker is v3 in every
  `check` and `build`; every build enforces; core and the platforms are judged like the program; the
  public writers of `core/List` and `core/Dict` write in place; and the trie leaves `core/List`. Today a
  write that v3 accepts is in place only under the two hidden oracle flags, and it is in place there
  through a test runtime (`src/js/inplace_runtime.mjs`) that copies the result back into the base, so
  it is still O(n). #2569 closes only when the writers themselves are in place.
- **v3 has no cache, no interface block and no checked-core block** (`Session.zig:633`, #2549). A build
  under v3 checks `core/` from its sources and reads no cache. Measured whole-process `check` (ReleaseFast,
  `--jobs=1`, best of 3, load 54 to 85): a one-module program 15 ms → 49 ms, Conduit 64 ms → 257 ms,
  `bench/corpus` 51 → 106 ms, the todo page 21 → 123 ms. This is the first blocker. It is a slice of its
  own (§6, E1).
- **What users will see** (§3): 2 963 roots measured. Of 25 real applications, 5 are refused (71
  lines): Conduit, Bike Wars, Sternhalma, the todo page and `bench/corpus`. `core/` has 1 refused write.
  Of the in-scope platforms, `node`, `html`, `cloudflare`, `browser-base` and `browser-inline` have
  none; `browser` (out of scope) has 2 and 5 modules at the work limit, `browser-tea` (out of scope) 3.
  Of 2 008 positive fixtures, 198 are refused. With the refusals dropped by a measurement-only compiler,
  26 of the 142 that run print another output in place: they share for real and take a copy. 113 print
  the same: precision, or a sharing the output does not show.
- **The real-writes ledger** is 309 of 319, as the brief says. The 10: Conduit 2 and the todo page 1 (the
  entry rule), `FormValidation` 6 (a function held in a list), `browser-tea`'s `Tea.tableFoldl` 1. v3
  also refuses 27 real lines that v1 has no line for (records, `Dict` writes, folds).
- **Elm's configuration-record idiom is refused everywhere.** An update of a top-level record
  (`{ Worker.Object.none | … }`, `{ Ui.View.defaultStyle | … }`, `Gpu.Types.deviceDescriptor`) writes a
  value every caller shares, so v3 refuses it once records are in place: 18 positive fixtures, all 15
  refused `cloudflare` programs, a bench app and the `gpu` test platform. The fix O1 decided reaches
  platform APIs: a default record becomes a function (`Worker.Object.none ⊤`), or the program writes
  `Record.copy`. No copying lowering is proposed for it.
- **The message is a prototype's** (§3.1): `call call <value>◆ is refused: later-use: …`, "The step 0
  prototype …", one title for every kind of cell. v1's message shows the source and the rewritten line
  with `List.copy`. A slice brings v3's to that level before any user sees it.
- **Determinism** (§5.4): the dumps of six large roots are byte for byte the same at `--jobs=1` and
  `--jobs=2`. No v3 determinism test is in the gates yet.
- **v1 and v2** (§2.9): v1 (`src/own/`, 26 133 lines) is deleted once v3 enforces. v2 cannot simply be
  deleted: v3 imports `own2/Groups.zig` (the place graph), `Facts`, `Hoists`, `Prepass`, `Message`,
  `Report`, `Place`, `Ids` and `Enforce.Inputs`, and through `Groups.zig` the import graph reaches 171
  of v2's 172 files (37 947 lines). The shared part is split out first.
- **Ten slices** (§6), each landable green. **Two owner decisions** (§7): the order of the switch against
  #966 (the retirement of `browser-tea` and the `dom` renderer), and the open platform-fact decisions
  that hold real programs (#2508 items 2 and 3 through #2551, #2501 item 1).

## 2. What turning v3 on means

### 2.1 The switches

| Today | After |
|---|---|
| `Cli.zig:213`: `ownership: OwnershipChecker = .v1`; `--ownership=v1\|v2\|v3` hidden | v3 is the only checker; the flag and `OwnershipChecker` go |
| `Session.zig:640`: `enforce_ownership = ownership_everywhere or records_in_place or chain.inPlace()` | always true, for every chain and with no platform |
| `platforms/browser-inline/beni.json:8`: `"lists": "in-place"` | the key goes; `Manifest` reads it as unknown (§30.7 O4a) |
| `Cli.zig:197` `--ownership-everywhere`, `:389` `--records-in-place`, `:203` `--ownership-records-lost` | deleted, with the cache's `ownership-everywhere/` subdirectory (`build/Command.zig:69`) |
| `Cli.zig:380` `--lists-in-place` (oracle) | deleted: it is the default build |
| `Cli.zig:372` `--sanitize-lists`, `:362` `--sanitize-records` | kept, hidden and test-only: the reference leg (§4.3) |
| `Session.zig:633`: under v3, `cache = null`, `no_pack = true` | v3 contracts in the cache entry, the interface firewall and the checked core (§2.8) |
| `Emit.zig:7461`, `:7483`: the v3 channel and the hoisted reads only when `ownership_v3 and enforce_ownership` | always |
| `Emit.zig:7482`: `records_v3` only under an oracle flag | records written in place on every platform except `browser` and `browser-tea` (§30.7 O4b; they keep spreads until #966) |

The `dump --stage=ownership` flags of v1 and v2 (`--ownership-both`, `--ownership-flips`,
`--ownership-skew-sites`, `--ownership-below`, `--ownership-short-candidates`; `Cli.zig:548–579`) go with
their checkers. `--ownership-totals` stays: v3 reads it (`Cli.zig:1473`).

### 2.2 Core and the platforms are judged

`src/own3/Enforce.zig:362–366` clears the write table of every module outside the application ("Core and
the platforms authorise no write of their own"), and `:391–404` lets a refused line of core or a platform
stop no build, except evidence and a kept writer. This is sound today only because every public writer
copies (kernel §7, §12 item 5). Once the writers are in place, every `List.push` in `core/` or a platform
writes in place, so:

- the table is kept for every package, and the lowering writes an accepted line of core in place;
- a refused or limited line in core or a platform module stops every build that loads the module;
- the gate tests `check_test.zig` "ownership everywhere: core / node / html / browser / browser-inline /
  browser-tea holds no rejected or pending line" (lines 1800–1824, v1's) get v3 twins.

What v3 refuses there today (§3.2): `core` `Markdown` 1274:22; `browser-tea` `Tea` 505:12, 506:5 (two
lines); `browser` `Browser.Worker` 757:32 and `Http` 1047:23; and five `browser` modules at the work
limit (`Gpu.Engine.checkedAwaitIn` 10.5 M units, #2539; `Gpu.Device`, `Gpu.Diagnostics.Device`,
`Gpu.Diagnostics.ComputePipeline`, `Gpu.Diagnostics.RenderPipeline`). §30.7 O1's rule holds: a limit is
not answered by a `List.copy` in core or a platform. #2569's comment names three blind-round probes that
rely on this slice.

### 2.3 Lists: the writers in place, the trie gone

`core/List.beni`'s public writers copy today. `push` (287) copies up to 32 elements with `slice` and
moves to a trie above that (`triePush`); `set` (259) and `pop` (307) do the same at 256; `insertAt`
(389), `removeAt` (412) and `swap` (433) build with `slice` and `concat`; `append` (149) concatenates.
The trie is lines 604–1048 (`triePlain`, `trieGet`, `trieDrop`, `trieSet`, `triePush`, `triePop`,
`fromPlain`, `collapse` and their helpers, about 445 lines; `isTrie` is read 47 times in the file).

After the switch each writer is `inplace_runtime.mjs`'s `plainWriters` (that file, lines 45–62, is the
behaviour to keep, out-of-range included: the list itself is the answer) written in beni over `Js`:
one store, a `push`, a `pop` or a `splice`, and the base answered. A write whose base is a view first
makes it plain (`backend.md` §4). A construction (`[ …acc, x ]`) and a `++` that v3 accepts are lowered
in place too: v3 judges both today (52 `construction` and 49 `++` lines in the dumps;
`Frame.zig:3382`, `:12400`), so no building loop stays O(n²) when the trie goes. `List.copy` (367) is the
one public copy.

The view changes form: today it is `{ b, o, length, p, $plain }` with a lazy plain copy in `p`
(`viewOf`, 662; `viewPlain`, 591). Blind round BO found that the lazy copy would show an in-place write
of the base made before the first `$plain()` call (every attempt was refused). The target is
`{ $b, $o, length }`, read-only, no cache. The readers of `$plain()` that change (33 sites):

| Where | Sites |
|---|---|
| `core/` | `List.beni` 10, `String.beni` 4, `Debug.beni` 4, `Basics.beni` 1, `Binary.beni` 1, `Schema.beni` 1, `Js.js` 1, `Dict.js` 1 |
| platforms in scope | `node/Rt.beni` 1 (`elements`) |
| platforms out of scope, must compile | `browser/Rt.beni` 1, `browser/Browser.beni` 1, `browser/Browser/WorkerWire.beni` 3 |
| compiler | `src/js/SchemaLower.zig:2419`, `src/js/derived_runtime.mjs:48` (and its `.min`), `src/js/Emit.zig:6037` (a reserved name) |

### 2.4 Dictionaries

`core/Dict.js`'s `insert`, `remove`, `swap`, `insertAt` and `permute` start with `cloned(d)` (lines
57–101). After the switch they edit `d` and answer it; `copy` keeps `cloned`. `permute` reads
`keys.$plain()` (97). This is the change that makes a fold of inserts O(n) again (#2569): today
`Url/Parser.beni`'s `prepareQuery`, `platforms/browser/Http.beni`'s `headersFrom` and every user fold of
`insert` or `update` are O(n²).

### 2.5 Records

v1 writes records in place today on `browser-inline` only (`Emit.zig:753`, `:4240`,
`Lower.recordUpdateInPlace` at `Lower.zig:7208`), through v1's clean bit. After the switch the v3 channel
drives it on every platform but `browser` and `browser-tea` (§30.7 O4b), with the hoisted reads of kernel
§11 item 10 (`Lower.hoistReads`, `Emit.zig:7483`). `Record.copy` (`core/Record.js`) is the copy.

### 2.6 Cells

Nothing new in the lowering: a write inside a `Ref.update` or `Ref.modify` function is a list, record or
dictionary write like any other (report 165 §7). The phase is not converged for soundness on the base
(TRACKING: round set on `9a7679f82a` not converged; fix180 landed after it), so it is a blocker (§5).

### 2.7 The oracle runtimes

`src/js/inplace_runtime.mjs` (169 lines) goes: the default build is in place. `src/js/sanitize_runtime.mjs`
(272 lines) stays as the reference leg. It runs each accepted writer on `fresh(base)` (`start`, line 164),
so it still works over in-place writers; its trie branch (the header, `T`, the poisoning of the root) and
the old view's `b`/`o`/`p` go. The lowering's routing for the oracle (`Lower.listWriterAt`,
`Lower.routedWriterValue`, `_sanitize$writer`, `_sanitize$writerWait`) stays, under `--sanitize-lists`
only; in a default build a writer value is the plain in-place function, since every run of it is judged
(kernel §12 item 5).

### 2.8 The cache, the interface and the checked core

v1's summary block is in the cache entry (`cache/Entry.zig:69`), its cutoff in `check/Incremental.zig:157`,
and v2's block is in the checked core pack (`core_pack_main.zig:266`). v3's contracts live only in
`State.shared` for one run (`own3/Enforce.zig` header). A contract crosses a module as label paths
(kernel §7, `Contract.publish`), so it can be written as bytes. The slice: a v3 block in the cache entry
and in the pack, a cutoff on it, and #2549's blind test (edit a module so its contract changes, rebuild
warm, compare with cold).

### 2.9 v1 and v2

- **v1** (`src/own/`: `Ownership.zig` 23 024, `summary_bytes.zig` 1 626, `Message.zig` 731,
  `Enforce.zig` 411, `Hoists.zig` 341 lines) is deleted after the switch, with its block in the cache
  entry, its cutoff, its hook in `Session.zig`, `check/Driver.zig`, `check/Check.zig`, `Lower.zig` and
  `dump/ownership.zig`. v1's message texts (`own/Message.zig`) are the model for v3's (§3.1).
- **v2** (`src/own2/`, 172 files, 38 750 lines) is retired in two steps. v3 needs its place graph
  (`Groups.zig`), the demand facts and causes (`Facts.zig`), the lowering channel (`Hoists.zig`), the
  pre-pass and its edges (`Prepass.zig`, `TopEdges.zig`), the report (`Report.zig`), the message
  helpers, `Place.zig`, `Ids.zig`, `Keyed.zig` and `Enforce.Inputs`. `Groups.zig` imports v2's walk, so
  the import graph from `src/own3/` reaches 171 of 172 files. Step one moves what v3 calls into a
  shared directory; step two deletes the rest. `--ownership=v2`, the core pack's v2 block,
  `test-own2-mutations`, `test-lists-in-place-v2`, `tests/blackbox/own2_generated.zig` and
  `ownership-v2-known.txt` go with it.
- The build steps that test v1's or the oracle's in-place passes go or become one: `test-records-in-place`,
  `test-lists-in-place`, `test-lists-in-place-v2`, `test-records-lost`, `test-record-mutations`
  (`build.zig:871–910`). The `bench/ownership-*.mjs` scripts that compare v1 with v2 retire; the sweeps'
  `run.mjs` and `ownership-v3-dumps.mjs` stay.

### 2.10 What each platform changes

| Platform | Change |
|---|---|
| `node` | `Rt.beni:36` `elements` reads a view's `$b`/`$o`; nothing else (0 refusals) |
| `cloudflare` | 0 refusals in the platform. 15 of its 21 corpus programs are refused, every one at `{ Worker.Object.none \| … }` (an update of the platform's top-level record); 8 have no other refusal, 7 also refuse a function that writes its parameter and goes out of sight. The top-level record becomes a function (`none ⊤`), the fix §30.7 O1 decided for a top-level value; the programs follow |
| `browser-inline` | the `"lists"` key goes; its records move from v1's channel to v3's; 0 refusals in the platform, 8 of 150 corpus pages refused |
| `browser-base`, `html` | nothing (0 refusals) |
| `browser`, `browser-tea` (out of scope) | keep compiling: the `$plain()` readers of §2.3, and the platform refusals of §2.2 that stop builds. Records stay spreads (O4b) |

## 3. The refusals users will see

### 3.1 The diagnostic

v3 emits four codes (`own3/Enforce.zig:425–435`): `list_still_used` and `record_still_used` (titles LIST
/ RECORD CHANGED WHILE STILL IN USE), `false_ownership_word` and `ownership_limit`. The fix is chosen by
`copyFix` (line 194): `Record.copy`, `Dict.copy`, `Set.copy`, else `List.copy`. Today's text, for
`check/bad/inline/InPlaceLaterUse.beni`:

```text
-- LIST CHANGED WHILE STILL IN USE - tests/corpus/check/bad/inline/InPlaceLaterUse.beni:7:10

List.push xs is refused: later-use: it is read again at 8:22 (<call
List.length>)

The step 0 prototype of the ownership checker (`--ownership=v3`) refuses a write
that it cannot show to be safe. Change a copy (`List.copy`).
```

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

Every root of `bench/ownership-roots.mjs` with `allOwnership` (2 963 roots: `tests/corpus`, the
examples, the bench apps, `core/`, every platform and test platform), dumped with
`dump --stage=ownership --ownership-everywhere --ownership=v3`, and `check` run on each root with a
refused or limited line. ReleaseSafe self-hosted beni. 10 roots did not dump: directories of programs
that the root list gives one platform (`browser/gpu`, `browser/dedicated`, `emit/prerender`, …), an
artefact of the list, not of v3.

| Roots | Measured | Refused | Refused lines | Limits | What they are |
|---|---:|---:|---:|---:|---|
| real applications (examples, bench apps) | 25 | 5 | 71 | 0 | must be won by precision or, where they share, take a copy |
| `core/` and the 7 platforms | 8 | 3 | 6 | 5 (`browser` Gpu) | must be clean before core writes run in place (§2.2) |
| test platforms | 9 | 1 (`gpu`) | 6 | 0 | test code; follows the real rows |
| positive fixtures (`run/`, `browser/`, `workers/`, `emit/`, `check/good`, …) | 2 008 | 198 | 898 | 3 | each takes a fix, a precision win, or becomes a refusal fixture (§4) |
| `.sanitize-lists-v3-refuses` fixtures (v3's live twins) | 139 | 139 | 419 | 0 | expect a refusal: all refused (3 by a platform-level code) |
| `.sanitize-lists-v2-refuses` fixtures (v2's fixed defects) | 223 | 219 | 762 | 0 | expect a refusal; v3 accepts 4, each SAME in all four legs of the oracle |
| `tests/corpus/ownership/` goldens | 551 | 463 | 2 611 | 4 | dump fixtures; most test a refusal on purpose |

**Real applications, by cause** (`dump` lines; the `check` of each exits 1):

| Program | Lines | Cause | Kind |
|---|---:|---|---|
| `examples/conduit` (`browser-tea`) | 38 | `entry Main.update …`: the runtime does not hand this as the function's own | precision, the entry rule; 2 of them are the ledger's (#2529, #2508 item 3) |
| | 8 | `call Login.update login.form=` etc.: escaped before the write | precision: the model escapes through `Cmd.map` (#2508 item 3, #2551) |
| | 1 | `Login` 52:23 `update model`: read again at 53:23 | precision: a read after the update (#2517) |
| `bench/corpus` `FormValidation` | 6 | `andMap` 212–216: unknown; `List.foldl` 128:9: supply | precision: a function held in a list (#2501 item 1); the ledger's 6 |
| `bench/corpus` `DictExtra` | 4 | a fold answers one cell at two places | precision (kernel §12, *What it does not cover yet*; #2570) |
| `bench/corpus` `NotesApp` | 5 | `Dict.insert` / `Dict.remove` read again (history), `editNote` disjoint, `update edited` (answer of a function parameter), fold supply | 3 share for real (the undo history keeps the old notes): `Dict.copy` in the app, as O1 did; 2 precision |
| `bench/corpus` `Ui.View` | 1 | `update Ui.View.defaultStyle`: a top-level record | shares for real: the default becomes a function or `Record.copy` |
| `examples/bike-wars` | 6 | `Game.handleInput` writes fields a function captured (5); `entry … explosions[*].ticksLeft=` (1) | precision (#2550, the entry rule) |
| `examples/sternhalma` | 1 | a fold answers one cell at two places | precision (#2570) |
| `examples/todo/page` | 1 | `entry Main.update model.todos` | precision, the entry rule; the ledger's 1 |

For comparison, v1 under `--ownership-everywhere` refuses Conduit (6 record lines) and `bench/corpus`
(1 list, 10 record lines) too, and accepts the other three.

**Core and platforms**: `core` `Markdown` 1274:22 (a fold answers one cell at two places, precision);
`browser-tea` `Tea` 505:12, 506:5 ×2 (the ledger's tenth; precision); `browser` `Browser.Worker` 757:32
(escaped) and `Http` 1047:23 (`Dict.update` on `Js.read`'s answer: unknown, #2569's `headersFrom`); the
five Gpu limits.

**Positive fixtures, by platform** (refused of measured): `node` 96 of 1 115; `browser-tea` 53 of 358;
projects with their own platform 24 of 218; `cloudflare` 15 of 21; `browser-inline` 8 of 150; `browser`
2 of 77. By first cause: unknown 91 (most at a top-level value or the entry), call 32, later-use 26,
supply 15, escaped 10, captured 10, disjoint 7, element 4, limit 3. 18 of them update a top-level record and 6 write a top-level list
(`{ defaults | … }`), the idiom of Elm's configuration records; v1 refuses it too where it writes records
in place (`build/bad/everywhere/RecordTopLevel`).

**Which positive fixtures share for real.** A measurement-only compiler (two lines of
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

85 fixtures under `check/bad/` and `build/bad/` expect an ownership code. Run under v3: 69 are refused
(66 LIST, 3 RECORD); 16 are word, entry and summary-size fixtures of the front end, unchanged. v3 accepts
three: `check/bad/inline/CapturedSubscriptionShared` (v1 refuses a message list a subscription answers
again; under v3 `update` never writes a message, kernel §11 item 6) and the two v1 limit fixtures
`build/bad/inline/OwnershipRounds` and `OwnershipEntryRounds`. They move to `check/good` or are deleted.

## 4. Goldens and tests

### 4.1 What changes

| What | Count | Change |
|---|---:|---|
| `tests/corpus/ownership/*.ownership` | 619 | 551 re-recorded as v3's dump (other summaries); 68 `.v2` deleted; `+everywhere` variants (59) fold into the plain one |
| `.sanitize-lists-v3-refuses` | 139 | the program no longer builds: each becomes a refusal fixture with its `.diag` (its `-refuses` file already names the exact refusals); the live/dead pairing stays in the name |
| `.sanitize-lists-v2-refuses`, `-v2`, `-v2-crash` | 227 / 347 / 1 | 219 become refusal fixtures as above; 4 that v3 accepts keep `.expected`; the markers go |
| `.sanitize-lists` (v1), `-crash`, `-refuses` | 22 / 3 / 15 | re-read under v3 and folded into the v3 pass |
| `.sanitize-lists-v3` | 65 | kept as the sanitiser pass |
| `.in-place` (v1 records) | 6 | deleted: records are in place by default |
| `check/bad`, `build/bad` ownership `.diag` | 69 | re-recorded with v3's message (E2); 3 move or go (§3.3) |
| positive fixtures refused | 198 | a copy (26 shown to share), a precision win, or a move to `build/bad` |
| `emit/` goldens | 64 of 272 emit roots have an accepted construction, `++` or update; `emit/core/` 9 | change with the in-place lowering (records as assignments, constructions as pushes); list writer calls in app code are unchanged (`List$push(xs, v)`) |
| `run/` and `browser/` `.expected` | 0 | value semantics: no golden changes but the refused ones |
| run hashes | all | `core/` changes, so every program runs once |
| `check_test.zig` | 96 of 119 tests are ownership tests | 54 v3 tests lose `--ownership=v3 --ownership-everywhere`; 9 `ownership everywhere` tests change meaning (the flag is gone: "refused only under the flag" inverts); 15 `ownership entry` and 14 `ownership words` tests are re-read for v3's rows; the 6 "holds no rejected line" tests get v3 twins (§2.2) |
| `ordering_test`, `build_test`, `perf_test`, `corpus_test` | 1 / 1 / 2 / 5 sites of `--ownership=v3` | the flag goes |

`skills/beni/` (`SKILL.md:42–45`, `references/lists.md:113`, `references/syntax.md:205`) names
`list_still_used` and `record_still_used`; it changes with E2's text and with in-place records on `node`.

### 4.2 Pages under `browser/dom/` and `browser/tea/`

They run in the gates under happy-dom. With lists in place, a renderer that compares a kept item by
identity changes behaviour: #2504 (the `dom` lowering's by-reference `For`, owner's decision, open). Two
fixtures carry `unkeyed_for` (`browser/dom/Keyed`, `browser/tea/KeyedOriginal`). The 2 refused `dom`
pages and 28 of 33 refused `tea` pages are SAME in place; 3 `tea` pages are DIFF (above). Out of scope
here; it is part of decision 1 (§7).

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
(`corpus_test.zig:2361`, `:2858`, `:3548`) becomes the sanitiser pass over every `run/` fixture. A
measurement-only "accept every refusal" build, as used in §3.2, is worth keeping as a build option that
`gates` refuses (as `-Downership-v2-mutation` is): it is how a refusal is shown to be real sharing.

## 5. What blocks it

### 5.1 Precision that real programs need

Only real programs (the brief's rule; the fixtures follow):

| Item | Programs | Issue |
|---|---|---|
| the entry rule for a nested model under `browser-tea` (and its `browser-inline` counterpart) | Conduit 38, todo page 1, Bike Wars 1 | #2529, #2508 item 3 |
| the model escapes through `Cmd.map` | Conduit 8 | #2508 item 3, #2551 (owner) |
| a function held in a list (`andMap`) | `FormValidation` 6 | #2501 item 1 (owner) |
| a fold whose answer holds one cell at two places | `DictExtra` 4, Sternhalma 1, `core` `Markdown` 1, `Tea.tableFoldl` 3, `NotesApp` 1 | #2570 |
| a read after an update | Conduit `Login` 1 | #2517 |
| fields a function captured | Bike Wars 5 | #2550 |
| an answer of a function parameter updated | `NotesApp` 1 | #2550 |
| `Dict.update` on an unknown value | `browser` `Http` (out of scope) | #2569 |
| the work limit on Gpu modules | `browser` (out of scope) | #2539 |

Real sharing that takes a copy in the program (O1's rule for bench and example apps): `NotesApp`'s
history (3), `Ui.View.defaultStyle`, and `Worker.Object.none` in `cloudflare`'s programs.

### 5.2 Soundness phases

- **Cells and fibers** (kernel §13): the round set on `9a7679f82a` did not converge (BP found two faults,
  fixed by fix180 at `ef4ceff08d`); four clean blind rounds in a row on the head are still owed. Kernel
  §13, *What it does not cover yet*, lists what it refuses (joined readers, a writer of a cell the frame
  did not make, `Task.par`/`race` closures, handles in a record's field); each is a refusal, not a hole.
- **Writes inside core and platform modules**: never in place so far, so no blind round has tested them.
  After E4 (§6) they are in place; a blind round over programs that drive core's own writers (`Markdown`,
  `Dict.fromList`'s `put`, `List`'s builders) is owed before the switch.
- **The real lowering**: every round so far tested the oracle's routing (`_sanitize$list`), not the
  in-place writers of §2.3. The representation slice (E6) is a new emitter and needs its own rounds:
  the four legs of §4.3 over every sweep family, and a blind round.
- **Views**: a write to a base while a view of it is live is refused today because the view is read as
  sharing the base (blind round BO). With `$b`/`$o` and no cache, a fixture pins it.

No phase is missing from v3's coverage: lists, records, dictionaries and cells are the four kinds of cell
`backend.md` §4 writes in place.

### 5.3 Performance

`fast-compiler.md` §2: type checking above 250 k lines/s per core; a cold build of 100 k lines under
800 ms. `ownership-checker.md` §28.8: the pass adds at most 10 % to `check`.

- The ledger script (`bench/ownership-v2-review.mjs --checkers=v1,v3 --roots=real --jobs=1 --runs=3`,
  ReleaseFast, load 54 to 85): v3's pass on the 33 real roots takes 2 961 ms for 573 507 lines, 194 k
  lines/s, but each root walks `core/` again (22 715 lines, 83 ms). `browser` takes 1 211 ms (36 k
  lines/s, the Gpu modules walking to their limits); Conduit 260 ms (112 k lines/s).
- Whole process (§1): v3 adds 34 ms to a one-module program and 193 ms to Conduit, mostly the walk and
  type check of `core/` that the cache and the pack do not supply (#2549).
- Not measured here: the 100 000-line benchmark (`zig build bench -- --generate=100000`), which runs no
  ownership pass today because it has no platform; after the switch it runs v3. §30.7 O4's gate holds:
  E1 measures it, Conduit and the corpus pages with the pass on, and a miss of §2 or §28.8 is reported
  to the owner before the switch, not after.

### 5.4 Determinism

`dump --stage=ownership --ownership=v3` of Conduit, `bench/corpus`, the todo page, `core`,
`browser-inline` and Bike Wars: byte for byte the same at `--jobs=1` and `--jobs=2`. The blind rounds'
determinism checks (hundreds of projects at 1 and 8 jobs, TRACKING) are outside the gates. The gates
test v1 only (`blackbox_test.zig:4980`, `:5031`, `cache_test.zig:5860`). Kernel §8 notes that the
location table's work counts per module and depends on the order of declarations; a v3 test at
`--jobs=1` and `--jobs=8`, diagnostics and emitted files, joins the gates in E5.

## 6. The slices, in order

Each lands green on its own. "Nothing emitted moves" means run hashes unchanged.

1. **E1 — v3 in the cache, the interface and the checked core** (#2549). A v3 block per module in the
   cache entry and the pack, a cutoff on it, core read from the pack. *Done:* a warm build hits the
   cache under v3; a warm rebuild after a contract-only edit equals a cold build (a blind test); the
   one-module program, Conduit, the corpus pages and the 100 000-line benchmark measured with v3 against
   `fast-compiler.md` §2 and §28.8, and any miss reported. Nothing emitted moves.
2. **E2 — v3's messages.** The text of §3.1 at v1's level, the codes settled, `skills/beni/` updated.
   *Done:* every refusal fixture's v3 text reviewed; no "prototype" or internal names in a message.
3. **E3 — precision for real programs** (§5.1), one issue per lane, measured by the ledger and the root
   dumps, never a line from accepted to refused on a real root. Parallel to E1 and E2. *Done:* every real
   application and `core/` accepted, or what stays refused is real sharing with its copy in the program;
   the owner's platform-fact decisions applied (§7).
4. **E4 — copies where programs share for real.** `NotesApp`'s history, `Ui.View.defaultStyle`,
   `cloudflare`'s `Worker.Object.none` as a function, the 26 DIFF fixtures. Under v1 these copies change
   no output. *Done:* the corpus and the apps print the same; v3's refusal count falls by those lines.
5. **E5 — v3 enforces, nothing emitted moves.** v3 is the checker in every `check` and `build`; every
   build enforces; the `"lists"` key, `--ownership-everywhere`, `--records-in-place` and
   `--ownership=` go; core and platform refusals stop builds (§2.2); the v3 refusal fixtures become
   `build/bad`/`check/bad` fixtures with `.diag`; `ownership/` goldens re-recorded; the v3 determinism
   test joins the gates. Writers still copy, so no output changes (§30.7 O4's acceptance).
   *Done:* gates green, no golden changed but refusals and dumps, run hashes unchanged except the
   `browser-inline` modules whose record verdicts differ between v1 and v3: their records are written
   in place today through v1's clean bit (`Emit.zig:753`, `:4240`) and move to v3's channel with its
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
programs and core clean), and the cells phase's convergence (§5.2). E6 waits for E5. E7 and E8 wait for
E5 (E8 for E6 too, since the oracle tests read v1 until then).

## 7. Decisions that are the owner's

1. **The order of the switch against #966** (browser-inline becomes `browser`; `browser-tea` and the `dom`
   renderer retire). The four browser examples (Conduit, Bike Wars, Steer, Sternhalma) and 358 corpus
   programs are on `browser-tea`, and `browser` and `browser-tea` hold all the platform refusals and limits
   of §2.2 and #2504's identity compare. If E5 comes first, those have to be won on two platforms that
   are being retired (Conduit's 38 entry lines are `Tea.application`'s entry rule), or E5 cannot land.
   If #966 comes first, the examples move to `browser-inline`, whose platform has no refusal and whose
   pages are 8 of 150 refused, and the work on `browser-tea` is not done twice. **Recommendation:** port
   the examples and retire `browser-tea` and the `dom` renderer before E5, and run E1 to E4 meanwhile.
   The cost is that #2569's quadratic `Dict` folds stay in production until E6.
2. **The platform facts that hold real programs**, already open: #2551 (a command's message is delivered
   once; `update` cannot tell it from a view event's) and #2508 item 3 (a contract for `Cmd.map`'s
   function), which hold Conduit's 8 `escaped` lines; #2501 item 1 (a contract on a function held in a
   list or a record), which holds `FormValidation`'s 6. Without them those lines stay refused, and the
   rule "a safe real program is never refused" holds E5. The recommendations are in those issues.

Everything else here follows from decided rules: real sharing in an app or a fixture takes the copy its
message names (§30.7 O1); a top-level default record becomes a function (O1); limits are not answered by
a copy in core or a platform (O1); budget misses are reported, not worked around (rule 10); records stay
spreads on `browser` and `browser-tea` (O4b).

## 8. Reproduce

Scratch was `~/.cache/beni-agents/enf183/` (removed); §9 and §10 keep its per-fixture results. The commands:

```sh
zig build beni-fmt-check                       # installs zig-out/safe/bin/beni (ReleaseSafe, self-hosted)
zig build test-perf "-Dtest-filter=generated module of §7.6"   # installs zig-out/perf/bin/beni
# every root, allOwnership: o1Roots(repo, scratch, { allOwnership: true }) from bench/ownership-roots.mjs,
# each: beni dump --stage=ownership --ownership-everywhere --ownership=v3 <argv>, and beni check
# --no-cache --ownership-everywhere --ownership=v3 <argv> where the dump has a refused or limit line
node bench/ownership-v2-review.mjs --beni=zig-out/perf/bin/beni --runs=3 --jobs=1 --roots=real --checkers=v1,v3
node bench/ownership-sweeps/corpus.mjs <out>   # then keep the refused fixtures in <out>/LIST
node bench/ownership-sweeps/run.mjs --beni=<accept-every-refusal build> --checker=v3 --mode=inplace --jobs=2 <out>
```

The accept-every-refusal build: in `src/own3/Enforce.zig`, `channel.add(…, l.refused, …)` given `false`
(line 332) and the refusal loop's `if (!l.refused) continue;` made `continue` (line 397), built to its
own prefix and reverted.

## 9. Appendix: every refused positive fixture

Grouped by the cause of its first refused line. *Lines*: refused lines in the dump. *In place*: the
verdict of §3.2's measurement-only build (DIFF: shares for real; SAME: the output does not show a
difference; not run: no runner, or `workers/`).

### unknown (91)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `browser/dom/StatefulNested` | browser | 1 | SAME |
| `browser/inline/CaseLoader` | platform | 1 | SAME |
| `browser/inline/NestedStableLoad` | platform | 3 | SAME |
| `browser/inline/PartialRoutes` | platform | 1 | SAME |
| `browser/inline/ResearchS3` | platform | 4 | SAME |
| `browser/inline/ReturnedValidator` | browser-inline | 1 | SAME |
| `browser/inline/ShapeLoader` | platform | 1 | SAME |
| `browser/inline/SnapshotFromTable` | platform | 1 | SAME |
| `browser/inline/TickFresh` | platform | 2 | SAME |
| `browser/inline/TickInPlace` | platform | 2 | SAME |
| `browser/inline/ValidatedLoader` | platform | 2 | SAME |
| `browser/tea/BallMachine` | browser-tea | 125 | DIFF |
| `browser/tea/ConduitArticleErrors` | browser-tea | 1 | SAME |
| `browser/tea/ConduitHomeFeedErrors` | browser-tea | 1 | SAME |
| `browser/tea/ConduitProfileErrors` | browser-tea | 1 | SAME |
| `browser/tea/ConduitProfileFeedErrors` | browser-tea | 1 | SAME |
| `browser/tea/DefectInUpdate` | browser-tea | 2 | SAME |
| `browser/tea/DefectReleasesHost` | browser-tea | 3 | SAME |
| `browser/tea/ExchangeRows` | browser-tea | 1 | SAME |
| `browser/tea/InitializationTransfer` | browser-tea | 1 | SAME |
| `browser/tea/LatestTagger` | browser-tea | 3 | SAME |
| `browser/tea/LetMarkupHandler` | browser-tea | 3 | SAME |
| `browser/tea/NavigatePush` | browser-tea | 2 | SAME |
| `browser/tea/OwnedCommandSend` | browser-tea | 1 | SAME |
| `browser/tea/PointerInput` | browser-tea | 1 | SAME |
| `browser/tea/StatefulNested` | browser-tea | 1 | SAME |
| `browser/tea/StoredBranchPlacement` | browser-tea | 2 | SAME |
| `browser/tea/TemplateChildren` | browser-tea | 2 | SAME |
| `browser/tea/TodoPage` | browser-tea | 1 | PLAINFAIL |
| `browser/tea/VerifyAttributeOrder` | browser-tea | 1 | SAME |
| `browser/tea/WebGpuInputs` | platform | 7 | SAME |
| `browser/tea/WebSocketDirect` | browser-tea | 1 | SAME |
| `browser/tea/WebSocketLifetime` | browser-tea | 3 | SAME |
| `check/good/AliasAcrossModules` | node | 1 | not run |
| `emit/release/app/ShapeRecordNames` | platform | 1 | not run |
| `emit/release/inline/CaseLoader` | platform | 1 | not run |
| `emit/release/inline/NestedStableLoad` | platform | 3 | not run |
| `emit/release/inline/RouteCalledElsewhere` | platform | 2 | not run |
| `emit/release/inline/ShapeLoader` | platform | 1 | not run |
| `emit/release/inline/SnapshotFromTable` | platform | 1 | not run |
| `emit/release/inline/TickFresh` | platform | 2 | not run |
| `emit/release/inline/TickInPlace` | platform | 2 | not run |
| `emit/release/inline/ValidatedLoader` | platform | 2 | not run |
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
| `run/PtsLiveSiteOrder` | node | 1 | SAME |
| `run/SanitiserCellLoanKeptApart` | node | 2 | SAME |
| `run/SanitiserEtaChainApart` | node | 1 | SAME |
| `run/SanitiserEtaWideTupleApart` | node | 4 | SAME |
| `run/SanitiserFamilyBaseApart` | node | 6 | SAME |
| `run/SanitiserFamilyDepthApart` | node | 3 | SAME |
| `run/SanitiserReturnedClosureApart` | node | 10 | SAME |
| `run/SanitiserRowOwnWordApart` | node | 1 | SAME |
| `run/SchemaDeclDepth` | node | 8 | SAME |
| `run/SchemaDepth` | node | 10 | SAME |
| `run/SchemaTypeConstructorArgument` | node | 2 | SAME |
| `run/ShapeRecordNames` | platform | 1 | SAME |
| `workers/HostFaultFull` | cloudflare | 1 | not run |
| `workers/HostFaultPut` | cloudflare | 1 | not run |
| `workers/ObjectAsk` | cloudflare | 2 | not run |
| `workers/ObjectCounter` | cloudflare | 5 | not run |
| `workers/ObjectDeep` | cloudflare | 2 | not run |
| `workers/ObjectDevImport` | cloudflare | 1 | not run |
| `workers/ObjectHibernate` | cloudflare | 3 | not run |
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
| `writes/DictFold` | browser-tea | 3 | not run |
| `writes/IndexGuard` | browser-tea | 1 | not run |
| `writes/ListRows` | browser-tea | 2 | not run |
| `writes/Pages` | browser-tea | 1 | not run |
| `writes/StatsConstructors` | browser-tea | 3 | not run |
| `writes/StatsLists` | browser-tea | 1 | not run |
| `writes/TagCut` | browser-tea | 9 | not run |
| `writes/TagHeader` | browser-tea | 4 | not run |

### call (32)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `browser/inline/NestedFoldValue` | browser-inline | 1 | SAME |
| `repkeys/TopLevel` | node | 3 | not run |
| `repkeys/Unboxed` | node | 1 | not run |
| `run/FamilyFunctionRun` | node | 1 | DIFF |
| `run/NeedAcrossModules` | node | 4 | SAME |
| `run/NeedCarriedAcrossModulesApart` | node | 1 | SAME |
| `run/NonRegularMatchRelease` | node | 1 | SAME |
| `run/SanitiserAltCodes` | node | 4 | SAME |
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
| `run/SanitiserRowChainApart` | node | 3 | SAME |
| `run/SanitiserRowOneKidApart` | node | 2 | SAME |
| `run/SanitiserRowWiderCallerApart` | node | 2 | SAME |
| `run/SanitiserRowWildBelowRootApart` | node | 1 | SAME |
| `run/SanitiserSeenFunctionNeed` | node | 3 | DIFF |
| `run/SanitiserSuppliedFunctionApart` | node | 4 | SAME |
| `typekeys/Records` | node | 1 | not run |
| `writes/B3HelperRecord` | browser-tea | 1 | not run |
| `writes/NestedFoldValue` | browser-tea | 1 | not run |

### later-use (26)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `browser/inline/TotalCallBranchOwnership` | browser-inline | 3 | SAME |
| `browser/tea/ConduitEditor` | browser-tea | 47 | not run |
| `browser/tea/ConduitReader` | browser-tea | 47 | not run |
| `browser/tea/ConduitTour` | browser-tea | 47 | not run |
| `browser/tea/ListenerOrder` | browser-tea | 4 | SAME |
| `browser/tea/LogCommandContext` | browser-tea | 3 | DIFF |
| `browser/tea/RecordUpdateCompare` | browser-tea | 1 | DIFF |
| `check/good/StandaloneOwnershipFlag` | node | 1 | not run |
| `emit/inline/TotalCallBranchForms` | browser-inline | 7 | not run |
| `emit/inline/TotalCallBranchOwnership` | browser-inline | 3 | not run |
| `emit/release/app/SpecRecordLambdaUpdate` | node | 2 | not run |
| `run/BranchValueInPlace` | node | 3 | DIFF |
| `run/CallbackPairFresh` | node | 1 | SAME |
| `run/HeldElementInPlace` | node | 1 | DIFF |
| `run/LetValuePolymorphism` | node | 4 | DIFF |
| `run/RecordHoistValues` | node | 6 | DIFF |
| `run/RecordInPlaceValues` | node | 2 | DIFF |
| `run/SanitiserPatternStoredBackApart` | node | 1 | SAME |
| `run/SanitiserRecordInnerKept` | node | 6 | DIFF |
| `run/SanitiserRecordKeptInLiteral` | node | 5 | DIFF |
| `run/SanitiserRowApart` | node | 1 | SAME |
| `run/ViewBelowInPlace` | node | 1 | DIFF |
| `writes/CapW` | browser-tea | 1 | not run |
| `writes/Conduit` | browser-tea | 47 | not run |
| `writes/DictSequence` | browser-tea | 4 | not run |
| `writes/ListEditReads` | browser-tea | 6 | not run |

### supply (15)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `browser/inline/FunctionElements` | browser-inline | 2 | SAME |
| `browser/tea/DictFoldLeft` | browser-tea | 5 | SAME |
| `browser/tea/DictFoldRight` | browser-tea | 5 | SAME |
| `browser/tea/FoldRight` | browser-tea | 5 | SAME |
| `browser/tea/OpaquePageKeys` | browser-tea | 1 | SAME |
| `browser/tea/OpaqueUpdate` | browser-tea | 1 | SAME |
| `browser/tea/Sternhalma` | browser-tea | 1 | PLAINFAIL |
| `browser/tea/SubscriptionTapFold` | browser-tea | 2 | SAME |
| `run/SanitiserAnswerHandedOnApart` | node | 6 | SAME |
| `run/SanitiserFoldKeepsAnswerApart` | node | 1 | SAME |
| `run/SanitiserHandedBackApart` | node | 8 | SAME |
| `run/SanitiserLevelCallerSupplyApart` | node | 1 | SAME |
| `run/SanitiserRecordForwardedInList` | node | 2 | DIFF |
| `run/SanitiserTraversalApart` | node | 1 | SAME |
| `writes/B3WrappedUpdate` | browser-tea | 1 | not run |

### escaped (10)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `browser/inline/ModelCallback` | browser-inline | 2 | SAME |
| `emit/inline/ModelCallback` | browser-inline | 2 | not run |
| `run/EtaReduceHostValue` | platform | 2 | SAME |
| `run/ListSanitiserHiddenHolderV2` | platform | 2 | SAME |
| `run/ListSanitiserHiddenHolder` | platform | 1 | SAME |
| `run/SanitiserFamilyDepthRunApart` | node | 1 | SAME |
| `run/SanitiserFamilyJoinBelowApart` | node | 23 | SAME |
| `run/SanitiserFoldedTypeApart` | node | 1 | SAME |
| `run/SanitiserGenericClosureApart` | node | 8 | SAME |
| `run/SanitiserRowNestedLevelApart` | node | 5 | SAME |

### captured (10)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `browser/tea/BikeWars` | browser-tea | 6 | not run |
| `run/JoinedClosureExclusiveCalls` | node | 2 | SAME |
| `run/JoinedClosureExclusive` | node | 2 | SAME |
| `run/JoinedClosureTablesExclusive` | node | 5 | SAME |
| `run/OnceExclusiveArms` | node | 1 | SAME |
| `run/SanitiserClosureSlotHolderApart` | node | 1 | SAME |
| `run/SanitiserLocalFunctionRead` | node | 4 | DIFF |
| `run/SanitiserOnceLaterRead` | node | 7 | DIFF |
| `run/SanitiserRowKeptApart` | node | 3 | SAME |
| `run/SanitiserSplitInClosure` | node | 10 | DIFF |

### disjoint (7)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `browser/dom/KeyedEnds` | browser | 5 | SAME |
| `browser/tea/KeyedEnds` | browser-tea | 5 | SAME |
| `run/SanitiserCellCapture` | node | 3 | SAME |
| `run/SanitiserFamilyApart` | node | 4 | SAME |
| `run/SanitiserFoldStoredApart` | node | 2 | SAME |
| `run/SanitiserRowLevelApart` | node | 3 | SAME |
| `run/SanitiserRowWider` | node | 4 | SAME |

### element (4)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `run/SanitiserLevelResultEscapedApart` | node | 1 | SAME |
| `run/SanitiserLevelResultFamilyApart` | node | 1 | SAME |
| `run/SanitiserOperandBeforeSplit` | node | 1 | DIFF |
| `run/SanitiserPassedTupleRowApart` | node | 1 | SAME |

### limit (3)

| Fixture | Platform | Lines | In place |
|---|---|---:|---|
| `check/good/OwnershipAnnotationDag` | node | 0 | not run |
| `check/good/RequirementBelowDepth512` | node | 0 | not run |
| `run/EvidenceDagBuildDepth32` | node | 0 | LIMIT |

## 10. Appendix: v1's refusal fixtures under v3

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
