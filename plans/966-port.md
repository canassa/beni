# The port to `browser-inline` and the retirement of `browser-tea` — the plan for #966

*2026-12-07. A plan, not a contract: every gap is specified in
[`browser-inline.md`](../docs/design/browser-inline.md) before it is built (CLAUDE.md rule 1), and
the plan follows the measurements. Sections are never renumbered (rule 2). It carries out
[`direct-rewrite.md`](direct-rewrite.md) §9, as amended on 2026-10-25, and the owner's decisions on
#966 below.*

## 0. The plan in one paragraph

`browser-inline` already builds three of the six example pages (Steer, the chat page, the todo
page) and 193 of the 369 `browser/tea/` and `browser/dom/` pages with the same page as a result.
What blocks the rest is a short list of gaps in the `inline` lowering — run-time markup values
first, then components, SVG, `For` shapes, controls, raw HTML and Trusted Types — plus workers
and the WebGPU test platform, which live on the old platforms. The order is: a ledger of every
page and a gate that reads it; the gaps, each moving its own pages; the examples, one per pull
request; the pages that differ, judged one by one; an independent oracle in place of
`browser-tea`; then the deletion, then the rename. Six decisions are the owner's (§5).

## 1. What is decided

- **2026-10-25** (#966; `direct-rewrite.md` §9): `browser-inline` replaces `browser`'s `dom`
  renderer and `browser-tea`. Both get cheap correctness fixes only. The capability modules move
  to a base without a renderer (done: `browser-base`, #2606–#2612).
- **The retirement gate** (§9): (1) S6's bars; (2) the `tea/` and `dom/` coverage moves to
  `browser-inline`, not dropped, and an independent oracle replaces `browser-tea` in differential
  tests; (3) then `browser-tea`, the `dom` lowering and `Rt` are deleted and `browser-inline`
  takes the name `browser`.
- **2026-11-23**: the deletion may happen once the coverage, the examples and the playground have
  moved, before S6's size bars are met. The bars stay #302's target. So gate item 1 is not on this
  plan's path.
- **2026-12-06** (research 166 §7 item 1): #966 comes before E5, the switch that makes the
  ownership checker v3 enforce. E1–E4 run meanwhile. The examples are judged by v3 after their
  port (research 166 §5.1).

Research 166 (`docs/design/research/166-ownership-v3-enforcement.md`) is not on master yet: it is
on the branch `ownership-v2-design-review`. What this plan takes from it: §7 item 1, the order
above; §5.1, that the examples' ownership refusals on `browser-tea` (Conduit's entry lines,
`Tea.tableFoldl`, #2504) leave E3 and are measured again after the port; §2.10, that v3 refuses
nothing in `browser-inline` or its 459 pages; §4.3, that after E5 the reference for ownership
differential runs is a `--sanitize-lists` development build, with the default and `--release`
builds compared against it.

## 2. The inventory, measured

Measured on `origin/master` at `5ba76060da` (2026-12-07), Debug and ReleaseSafe `beni`, happy-dom.
§6 says how to reproduce every number.

### 2.1 The examples and the playground

Each was built with its `beni.json` platform changed to `browser-inline`, with the default
ownership checker (v1) and with `--ownership=v3`. The page column is the example's
`browser/tea/` page, run on `browser-inline` against its own golden.

| Program | Uses | `browser-inline` today (v1) | v3 | Its page | Needs |
|---|---|---|---|---|---|
| Steer (1 module) | `Tea.element`, `Browser.Events.onAnimationFrameDelta`, pointer events | builds | builds | `PointerSteer`: passes | — (B1) |
| chat page (1 + shared) | `Tea.element`, `WebSocket.listen`/`send`, `Cmd.perform`, `Time.sleep` | builds | builds | `WebSocketChat`: passes | — (B2) |
| todo page (1 + shared) | `Tea.element`, `Http`, `Cmd.task`, `Cmd.batch`, `Cmd.afterRender`, `Dom.focus`, `Navigation.onUrlChange`, `currentUrl` | builds | 1 refusal (an entry list) | `TodoPage`: differs in form only | — (B3; the v3 line is E3's) |
| Sternhalma (4) | `Tea.document`, `Dict`, `Set`, `Html.preventDefault` | 1 refusal: a hole whose value is a list of markup | same | `Sternhalma`: refused | A1 (B4) |
| Bike Wars (15) | `Tea.document`, `Browser.Events.onKeyDown`, `onAnimationFrameDelta`, SVG | 9 refusals: run-time markup values 7, SVG 1, a computed `view` 1 | same | `BikeWars`: refused | A1, A4 (B5) |
| Conduit (17) | `Tea.application`, `Browser.Navigation`, `Cmd.task`/`do`/`batch`/`map`/`keyed`, `Html.map`, `Html.Markdown`, `Http`, `Storage`, `Time`, routing | 6 refusals, all ownership (records) | 4 refusals (entry lists) | `ConduitEditor`, `ConduitReader`, `ConduitTour`: refused (ownership); `Conduit*Errors` (4): pass | A1, A2, maybe A3, Q1 (B6) |
| playground samples | Counter, TodoMVC (`bench/todomvc/apps/beni/Sandbox.beni`), Ball Machine (`browser/tea/BallMachine`) | Counter and TodoMVC build; Ball Machine 30 ownership refusals | Ball Machine 12 | `TodoMVC`: form only; `BallMachine`: refused | Q1 (B7) |
| playground page's beni (`playground/src`, `--library`) | core only | 4 refusals: real sharing of `state.stack` in `Syntax.beni` | — | — | build it on `browser-base`, where it builds (B7) |

Under `--ownership=v2` Conduit passes the checker and the lowering refuses 14 markup values: the
page modules return `{ title, content }` records of markup, and `Html.Markdown` builds markup from
data. Those are A1 and A2.

What `browser-inline` already has of what the examples use: `Tea.sandbox`, `element`, `document`
and `application` with `browser-tea`'s signatures; `Browser.mountAt`; `Browser.Navigation` (20
public names, the same as `browser`'s); keyed commands with all four policies, `Cmd.cancel`,
`cancelAll` and `Cmd.map` (#2615); `Cmd.afterRender`; command bodies that suspend, as fibers;
subscriptions that depend on the model; `Html.map` of another module's view (pieces, §8.4). The
capability modules are `browser-base`'s, shared by both platforms. `Tea.tableFoldl` is
`browser-tea`'s private table and goes with it.

What it does not have: `Browser.program`, `programs`, `hosted`, `Host`, `Send` and `flush`
(`browser`'s run-time program API; Q2, Q3); `Browser.Worker` and `Browser.WorkerStream` (A9); the
gaps of §3; and `beni new` has no `browser-inline` template (F2).

### 2.2 The pages under `browser/tea/` and `browser/dom/`

**Method.** Every page was copied, under a prefix, into `browser/inline/` and run by the corpus
walker exactly as an inline page runs (`zig build test-blackbox-corpus -Dcorpus=… -Dno-v2-parity`):
built for `browser-inline` in development and release, driven by its own `.steps`, compared with
its own golden. A `dom` page's `Browser.program` was rewritten to `Tea.sandbox` first, a
mechanical change (both take `{ init, update, view }`). A transcript that differed was compared
again after removing empty-text and `<!---->` markers, joining a node's adjacent text children and
sorting attributes: equal after that is *form only*. The 25 projects with a platform of their own
were not run (group P).

**What the method left out.** The run turned off the v1/v2 parity net (`-Dno-v2-parity`), which
the gates run on every browser page and refuse to turn off. A first run with the net on flagged
111 `tea/` copies; part of that is the copies' new paths, since `ownership-v2-known.txt` is keyed
by path. So "passes" below means the page's transcript, not the whole gate: C1 measures again
with the net on and adds the `ownership-v2-known.txt` lines its pages need.

| Group | `tea/` | `dom/` | All | What it means |
|---|---:|---:|---:|---|
| A — passes unchanged | 127 | 20 | 147 | 141 of them have a page of the same name under `browser/inline/` already, but 150 of the 206 same-named pairs have different sources: a name is no proof of coverage |
| B — differs in form only | 41 | 5 | 46 | the same page, written with other text nodes or markers |
| C — differs | 33 | 9 | 42 | a different page or log; judged one by one (C2) |
| D — refused | 79 | 27 | 106 | a gap of §3, an ownership refusal or a language rule |
| S — steps use `flush` | 2 | 1 | 3 | the runtime exports no `flush`; writes are synchronous on `browser-inline` |
| P — a platform of its own | 9 | 16 | 25 | layered on `browser-tea` or `browser`; not run |
| **All** | **291** | **78** | **369** | |

Group lists (the ledger C0 starts from these):

- **A** (147): `tea/` AdvanceSettlesEachTimer, ApiItems, ApiLogin, BakedList, BakedQuoting,
  BodyReleaseOnceAfterReportedThrow, ClockElapsedAdvance, ComparedSubscriptionKey,
  ConduitArticleErrors, ConduitHomeFeedErrors, ConduitProfileErrors, ConduitProfileFeedErrors,
  ControlledCaret, ControlledHeldStopped, ControlledOnCheck, ControlledOptions,
  ControlledStrayEvents, DateHereIsUtc, DefectAfterRender, DefectAtLoad, DefectInAfterRender,
  DefectInDerived, DefectInFiber, DefectInHandler, DefectInRender, DefectInRenderHole,
  DefectInTurnRender, DefectInUpdate, DefectInViewReleases, DefectReleasesHost, DefectRunsReleases,
  DefectUnderScheduler, DictFoldLeft, DictFoldRight, DirectEvents, DomCapabilities,
  DomScrollIntoViewWith, DuplicateKeys, EffectfulEmpty, EntryFreshTraversal, EveryRenderTop,
  FilteredFor, FoldRight, ForForms, Hello, HelperLet, HttpCancel, HttpFailures, HttpJson,
  HttpJsonBody, HttpJsonDerived, HttpJsonList, HttpMultipart, HttpProgress, HttpRequestShape,
  HttpResponseMeta, HttpResults, HttpTrack, IframeSandbox, InitializationTransfer, InitThrows,
  KeyedMoves, KeyedOriginal, KeyedReplace, KeySubscription, LatestTagger, LetChain, LetInArm,
  LetOneOwner, LinkGuard, ListKeyRestart, ListValues, LogContext, LogContextAfterReportedThrow,
  LogContextAfterReportedThrowSoon, LogContextDefect, LogKeptBodyDefect, LogLevels, LogSetMinimum,
  NavigateCommands, NavigateCommandsLeave, NavigateErrors, NavigateFragment, NullaryMethods,
  OwnedByProgram, OwnedCommandSend, PointerButtons, PointerSteer, Policies, ProgressValue,
  RaceTwoServices, RecordMessagePath, RekeyNaN, RenderedSends, RespondSettlesEachChunk,
  RetryRequest, RootSelector, RootSelectorDerived, Router, RowBranch, RowItemOnly, RowItemOnlyMap,
  RowMountOrder, RowMountOrderTake, RowReadsList, SelectAndRemove, SendBeforeNever,
  SettlesManyFibers, ShowValueArms, SleepBeyondTimerLimit, StorageBasics, SubscriptionCapturedLet,
  SubscriptionTapFold, SwapAndShow, TemplateRootLets, TextFieldSelection, TimeoutAroundRequest,
  TimerTurn, TodoRouting, TupleKeyRestart, TypedInput, ValueCommands, ValueKeyRestart,
  WebSocketChat, WebSocketDirect, WebSocketFailures, WebSocketLifetime; `dom/` ControlledCaret,
  ControlledOptions, ControlledStrayEvents, DefectAtLoad, DefectInHandler, EveryRenderTop,
  IframeSrcdoc, Keyed, KeyedMoves, KeyedReplace, LetChain, LetOneOwner, NameMeetsLocal,
  NameMeetsLocalAfterHelper, PointerEvents, RowItemOnly, RowMountOrder, SafeUrl, SafeUrlConstant,
  UnitReadMount.
- **B** (46): `tea/` AfterRenderFocus, AnimationFrames, AnimationFrameStops, BakedValues,
  BlurBetweenHandlers, BranchReturn, BranchShapes, ClockStops, DefectInListener, DetachedArmEvent,
  DetachedRowEvent, DispatchPrefixes, EmptyMarkup, Fullscreen, HelperTwoLists,
  InlineHandlerFunction, InlineNavigateCommands, InlineRouter, KeyedInPlace, KeyedInPlaceMap,
  KeyEvents, LateResponse, LetMarkupHandler, ListFromMessage, MessageKeys, NestedFor,
  NullaryHelperSkip, PointerInput, PositionRows, QueuedListSnapshot, RandomValues,
  RecordUpdateCompare, RemoveFocusedRow, Routes, RowBlur, SharedSite, TodoMVC, TodoPage,
  ViewBranch, WholeFor, WindowEvents; `dom/` ControlledRemoved, EmptyMarkup, KeyedInPlace,
  NullaryHelperSkip, PressMovesFocus.
- **C** (42): `tea/` ArmLetOnce, ControlledEdits, DebouncedSearch, DefectInMount,
  DefectQueuedDropped, DefectReleaseRunning, DefectReleaseSuspends, DefectReleaseThrows,
  EventReadsModel, EveryRenderNested, FocusInFlush, GroupedReads, Keyed, LetInMarkup,
  LogBareBodyAfterReportedThrow, LogBareBodyAfterReportedThrowFiber,
  LogBareBodyAfterReportedThrowNested, LogBareBodyAfterReportedThrowSlotted, LogTeardownContext,
  LogTeardownUpdateThrow, LogUpdateDefect, LogUpdateFinalisersAfterBodyEnds, NavigatePush,
  NoOpEdits, ReconcileMoves, ReentrantSend, Selector, ShowAndBranches, SubmitFromWrite,
  SyncCommandOrder, SyncSpawnOwned, TrustedTurn, UpdateBracketAfterBodyEnds; `dom/`
  ControlledEdits, DefectCancelsFibers, DefectInFiber, FileInputValue, PointerButtons,
  PointerNested, Selector, ShowAndBranches, TrustedTurn. Seen in the diffs: the release lines and
  log context of a defect's teardown (#2616, #2435), `(timers: n)` after a defect, a checkbox or
  value the model does not hold (#2667, #2675), focus kept on a moved row, the order of a log line
  against a listener, fewer `view` calls (inline does not call `view` per message), `ShowAndBranches`'
  identity case (#2530, #2504).
- **D** (106), by the first refusal:
  - *G1 markup values* (34): `tea/` BikeWars, DefectInValueHandler, DocumentHelper,
    DocumentHelperBranch, DocumentHelperExternal, HelperSkip, Holes, MarkdownBodySkip,
    MarkdownSafety, MarkupPrimitives, NestedPageKeys, OpaquePageKeys, PairModelInPlace,
    StatefulNested, Sternhalma, TemplateChoices, TemplateControlLists, TemplateListValues,
    TemplateMappedRows, TemplateMaybe, TemplateMixedValue, TemplatePrimitiveRows,
    TemplateRootValue, TemplateRowChoices, TemplateValue, UnitHoles, ValueBlurOnRemoval,
    VerifyAttributeOrder; `dom/` ForAtEnds, HelperSkip, Holes, LetInMarkup, MarkupPrimitives,
    SkippedMarkupLive.
  - *G2 components and `Html.map`* (15): `tea/` Blocks, Counters, CountersOneModule, MapLambda,
    TemplateCalls, TemplateChildren, TemplateClock, TemplateClockRows, TemplateOwnedRows,
    ValuePath, VerifyQuietComponent; `dom/` Blocks, Events, GroupedReads, SkippedCallsLive.
  - *G3 SVG* (3): `tea/` SvgRows, TemplateShapes; `dom/` SvgDrawing.
  - *G4 several programs* (12): `tea/` DefectAtMount, DefectEveryProgram, LinkOutsideMount,
    LocalMountedTwice, LogCommandContext, MountedPrograms, NestedPrograms, ProgramsByFunction,
    SvgRoot, TwoPrograms; `dom/` ControlledPrograms, TrustedMounts.
  - *G5 `For` shapes* (9): `tea/` ControlledUnseen, ForAtEnds, SubscriptionTapAppend,
    TemplateRows; `dom/` ControlledUnseen, EveryRenderNested, LiveRowsOnce,
    MultiNodeKeyedSequence, MultiNodeKeyedSwap.
  - *G6 controls and class lists* (10): `tea/` ControlledNoHandler, ControlledReset, HolesInPlace,
    VerifyQuiet; `dom/` ClassStyle, ControlledReset, FileInputLiteral, HolesInPlace,
    StatefulNested, TargetValueNoValue.
  - *G7 write-set and lowering limits* (9): `tea/` BranchOnce (#2681), ConcurrentJobs,
    HttpTrackInit, SendStatements (#2682, an internal error), SyncKeyedPolicies, TypedKeys,
    UrlAddress, WebSocketEquality; `dom/` TargetCheckedNoChecked.
  - *`Browser.hosted` or `flush`* (2): `tea/` FlushLatched; `dom/` HostedRootReleases.
  - *Ownership, v1, records in place* (8): `tea/` BallMachine, ConduitEditor, ConduitReader,
    ConduitTour, ExchangeRows, KeyedEnds, StoredBranchPlacement; `dom/` KeyedEnds.
  - *A language rule* (4): `tea/` ApplicationNotHttp, KeyOrder, OpaqueUpdate, PrerenderedBlog.
- **S** (3): `tea/` DocumentTitle, ListenerOrder; `dom/` RenderLoop.
- **P** (25): `tea/` HttpDefect, PlatformProgram, PlatformRecord, PlatformTwoLevels,
  RenderedWaiterCancelled, StopInRow, StorageFaults, ValuePathEvents, WebGpuInputs; `dom/`
  BeniVia, ClickModifiers, ConstantWriteOnce, EventWalk, InPlaceAttributes, InPlaceControl,
  InPlaceIdentity, InPlaceInputs, NumberConstants, PrivateVia, PrivateViaBlock,
  PrivateViaInVocabulary, PubViaInVocabulary, RawHtml, ScriptedFetch, TrustedTypesShapes.

Every `browser/tea/` page is also a value-fuzz case and a page-fuzz case today (§2.5); a page that
moves loses both until D1 lands.

### 2.3 Other pages and fixtures on the old platforms

| Fixtures | Count | On | Measured on `browser-inline` | Slice |
|---|---:|---|---|---|
| `browser/managed/` (`Browser.Worker` through `Browser.hosted`) | 54 | `browser` | not buildable: no `Browser.Worker`, no `hosted` | A9 (Q3) |
| `browser/gpu/` (`tests/platforms/gpu`, which layers on `browser-tea`) | 135 | `gpu-test` | 134 of 135 fail with the platform re-based: 108 an internal error (`GpuPage.program` builds the program in a helper), 19 an in-place write of a top-level `Gpu.Types` descriptor, 6 list refusals, 1 limit | A10 |
| `browser/dedicated/RealmHostedHostSafe` (its own platform layers on `browser`) | 1 | `browser` | — | A9 |
| `browser/prerender/`, `browser/inline/`, the rest of `browser/dedicated/` (test platform `worker`), `browser/*.beni` (`page`) | 56, 419, 43, 3 | not the old ones | — | — |
| `emit/dom/`, `emit/release/dom/`, `emit/release/tea/`, `emit/release/split/` (built for `browser`, each calls `Browser.program`) | 17, 1, 4, 3 | `browser`, `browser-tea` | shape goldens of the lowerings that go | C4 |
| `tests/oracle/dom/` (dom-expressions' 16 client fixtures; `tests/platforms/oracle` layers on `browser`) | 16 | `browser` | `browser-inline` clones templates too (32 `cloneNode` in `emit/release/inline/`) | C5 (Q5) |
| `writes/` (the write-set dump, "every fixture is built for `browser-tea`") | 72 files | `browser-tea` | — | C4 |
| `build/bad/everywhere/` (`--ownership-everywhere`) | 24 | `browser-tea` | — | C4, D3 |
| `build/bad/tea/`, `build/bad/managed/`, `build/bad/WorkerDefectPrivate` (its diagnostic names `Browser.Worker`) | 1, 1, 1 | `browser-tea`, `browser` | — | C4; A9 for the last |
| `build/bad/` projects whose platform layers on `browser-tea` (DictCommandKey, DictSubscriptionKey, SetCommandKey, SetSubscriptionKey) or `browser` (DomMarkupRestructured, DomSvgMisplaced, ExportsWithRuntimeModule, SyncPageBoundaries, TrustedTypesRaw, TrustedTypesScript, TrustedTypesSrcdoc, VocabRefusedRow), and 4 under `dedicated/` | 12 + 4 | both | — | C4 |
| `ownership/` fixtures whose `.platform` names `browser` or `browser-tea`; `tests/pending/ownership/` | 49; 2 | both | — | C4 |
| `tests/blackbox/ownership-v2-known.txt` | 204 lines | `browser-tea` | — | C4 |
| the ownership registries `check_test.zig` reads: `ownership/trusted-surface.txt` (`Tea.*` rows; one pins `browser/tea/DocumentTitle.beni`), `p-sync.txt` (`Rt.*`, `Browser.Worker.listen`), `word-bodies.txt` (hashes of `Browser.program`, `hosted`, `host`, `Tea.*`) | 3 files | both | — | A9 for the worker rows; C4 for the rest, before F2 |
| `build/bad/inline/`, `build/bad/prerender/` `.diag` goldens whose message says "build this program with `--platform=browser-tea`" | 60 | — | the text is in `inline.zig` (18 places), `Lower.zig`, `Emit.zig` | F0 |

### 2.4 Tests, scripts, the site and the skill

- **Black-box tests** that build for `browser-tea` or `browser`: `build_test.zig` (14 tests: fuzz
  hook, release runtime shipping, fiber runtime pay-per-use, edge lists), `check_test.zig` (about
  20: ownership words and entry rows of `browser`, `browser-tea`, renderer mode), `corpus_test.zig`
  (the directory mapping, `fuzzPair`, the clean `browser-tea` build of §28.10, `writeSets`),
  `page_fuzz_test.zig`, `devloop_test.zig` (`beni new`'s `browser-tea` template, page shells),
  `playground_test.zig`, `playground_page_test.zig`, `chat_example_test.zig`,
  `todo_example_test.zig`, `wasm_test.zig` (TodoMVC), `browser_test.zig`, `cache_test.zig`,
  `ordering_test.zig`, `perf_test.zig`, `platform_test.zig`, `skill_test.zig`, `bench_test.zig`,
  `blackbox_test.zig`; `tests/gpu_bindings.zig` and `tests/gpu_coverage.zig` read
  `platforms/browser-tea/beni.json`; `tests/skill_api.zig` generates `api-browser.md` and
  `api-browser-tea.md`; `tests/browser/driver.mjs`, `fuzz.mjs`, `playground.mjs`,
  `tests/serve/driver.mjs`, `tests/wasm/page_test.mjs`, `tests/records-lost.mjs`.
- **Bench**: `bench/size.mjs` (`page` lines for `browser` and `browser-tea`) and its
  `bench_test.zig`; `bench/jfb` (report 29's harness, framework `beni-tea`); `bench/todomvc`,
  `bench/ui`, `bench/conduit`, `bench/ball-machine`, `bench/websocket/page.mjs`,
  `bench/minify/empty-page`, `bench/output-size`, `bench/runtime-coverage`, `bench/writesets`,
  `bench/s8`, `bench/playground/chrome.mjs`, `bench/ownership-everywhere.mjs`,
  `bench/ownership-roots.mjs`, `bench/ownership-sweeps/` (the blind tests), `bench/app-code-size`,
  `bench/conduit-floor`, `bench/fiber`, `bench/schema-libraries`. Dated result files
  stay as they are.
- **The site**: `examples/build-pages.mjs` builds Sternhalma, Bike Wars, Steer and Conduit with
  each `beni.json`'s platform; `zig build test-pages` loads it; `.github/workflows/ci.yml:380`
  rebuilds the site when `platforms/browser-tea` changes; `examples/index.html`, the READMEs and
  `PORTING.md`s name `browser-tea`.
- **The skill** (`skills/beni/`): 9 code blocks are `platform=browser-tea` and 6
  `platform=browser`, in `SKILL.md`, `cli.md`, `lists.md`, `markdown.md`, `project.md`,
  `markup.md`, `routing.md`, `websocket.md`, `webgpu.md`, `webgpu-render.md`, `platforms.md`,
  `prerender.md`, `workers.md`, `worker-messages.md`, and in prose `effects.md` and `pointer.md`;
  `api-browser.md` and `api-browser-tea.md`
  are generated.
- **The compiler**: `src/Cli.zig` (`beni new --platform=browser-tea|node`), `src/devloop/New.zig`,
  `src/js/Emit.zig`, `src/js/Lower.zig`, `src/js/Manifest.zig`, `src/writes/Writes.zig`,
  `platforms/browser/zig/dom.zig` (3 068 lines) and `Rt.beni` (2 511), `platforms/browser-tea`
  (748), `build.zig` (the playground's `browser-tea` build of `playground/src`, its sample
  install of `tests/corpus/browser/tea/BallMachine`), `src/resolve/CorePrivate.zig` (the
  privilege of `Browser.Worker` and `Browser.WorkerRuntime`), and the worker modules
  `Browser/Worker.beni`, `WorkerStream.beni`, `WorkerRuntime.beni`, `WorkerWire.beni`.
- **CI and the README**: `ci.yml:354` (the runtime file list names `platforms/browser`), `:380`
  (the site trigger), `:442` (`-Dcorpus=browser/managed`); `README.md:214`, `:292` (`beni new
  --platform=browser-tea`).
- **The normative contracts** that describe what goes: `backend.md` §15 (the `dom` lowering),
  `boundary.md` §9 (`Browser.hosted`, several programs), `ownership-checker.md` §28.10 and §30.7
  (the clean `browser-tea` build, records as spreads there), `playground.md`, `workers.md`, and
  `CLAUDE.md`. Each gets a dated amendment in the slice that changes its subject (D3 amends
  §28.10 before it moves the check; F2 and F3 amend the rest), never a renumbering.
- **Not this plan's**: `proofs/ownership/scripts/bridge.mjs` and the bridge reports build on
  `browser-tea`. The Lean work is Jayson's; F2 names the dependency in its issue and does not edit
  it.

### 2.5 What `browser-tea` does as an oracle today

1. **The reference transcript.** Most `browser/inline/` pages were copied from `browser/tea/`
   "with their transcripts": `browser-tea` is the second implementation that a new inline golden
   agrees with. After the deletion, nothing is.
2. **The page fuzz and the value fuzz** (`corpus_test.zig` `fuzzPair`): every `browser/tea/` page
   is fuzzed, development against release, on view events and with messages as values. Only
   `browser-tea` builds take part: `--fuzz` installs no hook on `browser-inline`.
   `page_fuzz_test.zig` checks the fuzzer itself on `browser-tea` builds.
3. **The copying build for ownership.** An enforcing `build/bad` fixture whose golden holds only
   ownership codes must build clean on `browser-tea`, "where nothing is edited in place"
   (`corpus_test.zig`, `ownership-checker.md` §28.10). `build/bad/everywhere/` enforces on
   `browser-tea`. `tests/records-lost.mjs`, `bench/ownership-everywhere.mjs`,
   `bench/ownership-roots.mjs` and the blind sweeps build programs on it.
4. **The write-set dump** (`writes/`) is taken on `browser-tea`.

Item 1 is what gate item 2 means by "an independent oracle" (D2, Q4); items 2–4 move to
`browser-inline` or to research 166 §4.3's reference (`--sanitize-lists`) in D1, D3 and C4.

## 3. The gaps `browser-inline` fills first

Each gap is specified in `browser-inline.md` before it is built (a dated amendment of the section
named), lands with its pages moved and its `build/bad/inline/` refusals removed, and updates
`skills/beni/` in the same pull request. Every one is a **compiler limit** (`direct-rewrite.md`
§9: class 1 or 4, a text that may say "yet"), not a language rule, unless the row says so.

| Slice | Gap | Elm's model | Pages | `skills/beni/` | Spec | Issue |
|---|---|---|---:|---|---|---|
| A1 | the remaining markup values: a list of markup in a hole, a helper whose body is an `if` or `case` of markup, `Maybe (Html msg)`, a record that holds markup, a document's `view` through a helper (absorbs #2628, #2625, #2637). Markup in the model stayed class 3 until the owner withdrew the rule on 2026-12-10 (#2870, A7) | `Html msg` is an ordinary value | 34 | `markup.md` | §8.2, §8.4 | #2786 |
| A2 | `Html.Markdown`: markup built from data | `elm-explorations/markdown` `toHtml` | 2 + Conduit | `markdown.md` | §8.2 | #2787 |
| A3 | components and `Html.map`: a component, another module's markup at two places, a `For` in another module's markup, markup under `Html.map` from a function (#2686–#2688) | `Html.map`, nested TEA | 15 | `markup.md` | §8.4 | #2788 |
| A4 | SVG and MathML | `elm/svg` | 3 + Bike Wars | `markup.md` | §8.2 | #2789 |
| A5 | `For` shapes: markup in a row's hole, a row that is not one element, a `For` beside other children | `Html.Keyed.node` | 9 | `markup.md` | §9 | #2790 |
| A6 | a constant value of a control; a class or style list held as a value | `Html.Attributes.value`, `classList` | 10 | `markup.md` | §8.2 | #2791 |
| A7 | write-set and lowering limits (#2681, #2682, a `let` pattern, a message split at two places, unread subscriptions) | — | 9 | — | §3, §4, §8.7 | #2792 |
| A8 | `raw` HTML and Trusted Types for the templates (#2208's guarantee) | none: Elm has no raw HTML | 4 + 3 bad | `markup.md` | §8.2 | #2793 |
| A9 | workers: `Browser.Worker`, `WorkerStream`, the worker runtime and `entryKinds` move from `browser` to the base (`workers.md` §1) | none | 54 + 4 bad | `workers.md`, `worker-messages.md` | `workers.md`, `workers-api.md` | #2794 |
| A10 | the WebGPU test platform on `browser-inline`: a program built in a platform helper, top-level `Gpu.Types` descriptors that become functions (the decided O1 rule), list refusals | none | 135 | `webgpu.md`, `webgpu-render.md` | `webgpu.md` | #2795 |
| A11 | the limits A7 left (#2792): an `update` that splits one message at two places side by side (#2883), a `let` with `Debug.log` in a `view` whose body is a branch (#2884), a key that applies a function its message carries to the model (#2886); an `update` whose whole model a platform's `foreign` writes (#2917, left by A6) | — | 4 | — | §8.4, §8.2, §8.7 | #2883, #2884, #2886, #2917 |

Not gaps of this plan: several programs on one page (Q2) and the run-time program API (Q3) wait
for the owner; S6's size bars are #302's.

## 4. The slices, in order

Each slice is one pull request (or a short series), lands with the gates green, and adds its
ledger lines (C0). "Moves a page" means: the page is under `browser/inline/` with a golden that
`browser-inline` produces and a reader checked, and the ledger names it; the `browser/tea/` or
`browser/dom/` original stays until F2, so `browser-tea`'s correctness fixes keep their tests.

| Slice | What | Depends on | Done when | Issue |
|---|---|---|---|---|
| **C0** | the ledger `tests/corpus/browser/ported.txt` and the walker's check: one line for every `tea/` and `dom/` page and for every fixture and registry of §2.3 that names an old platform, with a status: `moved` (names the target, which must exist), `blocked` (names the slice that moves it) or `retired` (names the decision or section that retires it); the walker fails on a page or fixture with no line (the format and the check: `tests/corpus/README.md`, *The port ledger*) | — | the ledger holds §2.2's and §2.3's state | #2780 |
| **F0** | refusal texts stop naming `--platform=browser-tea` | — | no diagnostic names it | #2806 |
| **C1** | move groups A and B, less the 4 example pages B1–B3 own (PointerSteer, WebSocketChat, TodoPage, TodoMVC): 189 pages; one page per behaviour where a same-named inline page exists; measured with the parity net on, adding the `ownership-v2-known.txt` lines they need | C0 | 189 ledger lines | #2781 |
| **D1** | `--fuzz` on `browser-inline`; page and value fuzz on `browser/inline/` pages; `page_fuzz_test.zig` ported | — | every inline page is a fuzz case unless listed with a reason | #2803 |
| **B1, B2, B3** | Steer, the chat page, the todo page (and TodoMVC, the playground's copy, in B7) | C0 | each example builds for `browser-inline`, its page moved, its test green | #2796, #2797, #2798 |
| **A1–A8** | the gaps of §3 | spec first | each gap's pages moved | §3 |
| **B4** | Sternhalma | A1 | builds; page passes | #2799 |
| **B5** | Bike Wars | A1, A4 | builds; page passes | #2800 |
| **A2, B6** | `Html.Markdown`, then Conduit | A1 (A3 if Conduit needs it), Q1 (and E-inline if Q1 is taken as recommended) | Conduit builds; `Conduit*` pages pass | #2787, #2801 |
| **E-inline** | *only if the owner takes Q1's recommendation:* v3 enforces on `browser-inline`; its ownership tokens and goldens follow; the examples' v3 refusals go to E3 lanes | Q1 | `browser-inline` builds are judged by v3 | #2813 |
| **B7** | the playground: samples, the page's own beni on `browser-base`, the selector; `build.zig` installs Ball Machine from its moved copy | Q1 for Ball Machine | nothing of the playground names `browser-tea` | #2802 |
| **C2** | judge the 42 pages that differ | C0 | 42 ledger lines | #2782 |
| **C3** | own-platform pages, `flush` steps, language-rule pages, `hosted` and several-programs pages, the 4 ownership pages that are not examples | C0, Q1, Q2, Q3 | 45 ledger lines | #2783 |
| **A9, A10** | workers; WebGPU. A10 edits the lowering (a program built in a platform helper) and `browser-base`'s `Gpu.Types`, which the `browser-tea` GPU pages still use: it keeps them green in the same pull request | Q3 for A9 | `browser/managed/` and `browser/gpu/` pass on `browser-inline` | #2794, #2795 |
| **C4** | the other fixtures of §2.3 | D3, whose amendment of `ownership-checker.md` §28.10 lands before C4 touches the clean-build check | no fixture outside `tea/` and `dom/` names the old platforms | #2784 |
| **C5** | the dom-expressions oracle | Q5 | ported or retired | #2785 |
| **D2** | the independent oracle: the largest slice with an open scope. Its design is written first (a section of `browser-inline.md` or its own document) and it may split into the platform, the lowering and the differential run | Q4 | it runs in the gates on every inline page | #2804 |
| **D3** | ownership checks and scripts off `browser-tea` | — | none needs it | #2805 |
| **F1** | the bench instruments | B1–B7 | no live bench script builds for the old platforms | #2807 |
| **F2** | delete `browser-tea`, the `dom` lowering, `Rt` and the old pages and tests | everything above; the ledger resolved | gates green without them | #2808 |
| **F3** | `browser-inline` takes the name `browser` | F2, Q6 | only dated history names `browser-inline` | #2809 |

**Which slice moves a page.** Exactly one, and the ledger names it. An example's page belongs to its
B-slice even when a gap blocks it (Sternhalma, BikeWars, the `Conduit*` pages and Ball Machine are
in G1's 34 and in the ownership group, but B4–B7 move them). A page that needs two gaps belongs to
the later one (`MarkdownBodySkip` and `MarkdownSafety` are in G1's 34; A2 moves them). A page of
group P whose subject is a gap moves with that gap, its platform re-based there (A8: `RawHtml`,
`ConstantWriteOnce`, `NumberConstants`, `TrustedTypesShapes`; A10: `WebGpuInputs`); the other P
pages are C3's.

**If Q1 goes the other way.** Then Conduit, Ball Machine and the 4 other ownership pages wait for
E5: B6, B7 and that part of C3 depend on E5, and so does F2.

**What runs in parallel.** C0 and F0 start now and are small. After C0: C1, B1–B3, D1, D3 and C2
are independent of each other. A1–A8 are independent in design but all edit
`platforms/browser-inline/zig/inline.zig`: run at most two at once, and rebase often. A1 is on the
critical path (B4, B5, A2, B6, and 34 pages). A10 also edits `inline.zig` and counts in that
limit; A9 touches the base and the worker modules and runs beside them. D2 starts once Q4 is
decided. F1–F3 are last and in
that order.

**What keeps master green.** No slice deletes a `tea/` or `dom/` page or test before F2; a slice
only adds inline coverage and ledger lines, so a failure can only be in what it adds. F2 is
refused by C0's check while any ledger line is unresolved, for pages and for the fixtures of §2.3
alike. An example changes its `beni.json` in the same pull request that moves its page and keeps
`test-pages` green.

One exception to "the original stays": 7 `tea/` pages build an example's own sources through
`_expected.sources` (BikeWars, ConduitEditor, ConduitReader, ConduitTour, PointerSteer,
Sternhalma, TodoPage). When a B-slice changes the example so that it builds on `browser-inline`,
that slice keeps the example building on `browser-tea` too, or retires the `tea/` page in the same
pull request with its ledger line; it never leaves it red.

**The cost.** From C1 to F2 a moved page runs twice in the gates, under `tea/` and under
`inline/`, and from D1 its inline copy is also a fuzz case. D1 measures the gate time before and
after and reports it against the test budget.

**C1, as built** (2026-12-07). All 189 pages are `moved`. 170 are covered by an existing `browser/inline/` page of the same source (a `dom/` page and its `tea/` twin share one); 7 were copied as they were and 12 whose same-named inline page is another page (a different source, or steps with cases it lacks) were copied as `<Name>Dom` or `<Name>Tea`. With the v1/v2 parity net on, no page failed for another reason than a missing `ownership-v2-known.txt` line. The three group B goldens that C1 blessed differ from the old ones in form only. No page stayed blocked.

**C2, as built** (2026-12-10). Each of the 42 pages was copied into `browser/inline/` under a prefix (a `dom/` page's `Browser.program` written `Tea.sandbox`), its `browser-inline` transcript written, and that transcript read against the old golden line by line, with the sources. 33 `tea/` pages and 2 `dom/` pages (`Selector`, `TrustedTurn`) gave exactly the transcript of an `inline/` page of the same source, but for its header comment. The verdicts:

- **17 moved, a decided rule** (`tea/` ArmLetOnce, DebouncedSearch, EventReadsModel, FocusInFlush, GroupedReads, Keyed, LetInMarkup, NavigatePush, NoOpEdits, ReconcileMoves, ReentrantSend, Selector, SubmitFromWrite, SyncCommandOrder, TrustedTurn; `dom/` Selector, TrustedTurn), each to the `inline/` page of its source. The rules: a handler's message is read at the event (`browser-direct.md` §15 Q1, decided in §16); writes are synchronous and there is no render loop (Q2); no row or hole is skipped on an identity compare, it runs when the write set names what it reads (CLAUDE.md rule 8); a `let` or statement of `view` runs in the passes that write what it reads (`browser-inline.md` §8.2, amended 2026-11-23); a body that never waits runs in the dispatch, a fiber's turn is one dispatch, and a send is queued behind the running dispatch (§4, §6; `browser-capability-base.md`, *Dom — built 2026-11-10*; #2861 amends §4 to say so); a push announces itself inside the dispatch that runs it (§10.4); move order is not kept (`direct-rewrite.md` §8). No golden was blessed.
- **25 blocked, a defect of `browser-inline` or a question no rule decides**, each line naming its issue: #2616 (12 pages: the teardown's `update` finalisers, deadline and cleanup line), #2530 (both `ShowAndBranches`: a `Show` keyed by identity), #2675 (both `ControlledEdits`), #2667 (`dom/FileInputValue`), #2676, #2677, #2679, and four opened here: #2856 (a fiber `update` spawns with `Task.spawnDetached`: `dom/DefectInFiber`, `DefectCancelsFibers`), #2857 (a controlled input with no handler: `dom/ControlledEdits`) and #2858 (two effectful holes drawn out of source order: `tea/EveryRenderNested`, the owner's decision) and #2860 (a handler on a disabled control runs, which no rule of `browser-inline` decides: `dom/PointerNested`, `PointerButtons`, the owner's decision). Their lines stay `blocked C2`: the pull request that fixes the issue moves the page, with `browser-tea`'s transcript. Where an `inline/` page of the same source already pins today's transcript, its header names the defect (`ShowAndBranches`' and `EveryRenderNested`'s headers were corrected here).
- **None belongs to a gap slice.**

**A1, as built** (2026-12-10, #2786). `Html msg` is a run-time value on `browser-inline`: markup the walk cannot write in place is a block of a compiled kind (a template, its `make` and its `set`), shown by a value hole, a value row or, for a `view` that computes its markup, a value hole at the mount node (`browser-inline.md` §8.2, *A markup value at run time*; §9, *A row whose node is a value*; §10.2). 17 of A1's 30 pages are `moved`, 14 with `browser-tea`'s (or `browser`'s) transcript unchanged and two (`HelperSkip`, `HelperSkipDom`) with log lines that differ in order and number, as the page's header says; `ValueBlurOnRemoval` differs in form only. 13 stay blocked, each on its next refusal: `ForAtEnds` (dom; a `For` in markup held as a value) on A5; `Holes` (both), `VerifyAttributeOrder`, `SkippedMarkupLive` (dom) and `StatefulNested` on A6 (a class list held as a value, an escape attribute, a constant value of a control); `LetInMarkup` (dom) and `OpaquePageKeys` on A7; `TemplateControlLists` on A3 (another module's markup at two places); and `TemplateValue`, `TemplateMixedValue`, `TemplateRootValue` (markup the `view` reads from its model, class 3) and `PairModelInPlace` (a `view` computed when the page runs, class 3) on C3. Sternhalma builds on `browser-inline` (B4); Bike Wars stops at SVG (A4).

**A4, as built** (2026-12-10, #2789). SVG and MathML compile on `browser-inline` (`browser-inline.md` §8.2, *SVG and MathML*; `boundary.md` §9.9 (f) and (g), amended): every element is checked against the namespace the parser gives it where it stands, with the parser table's `misplacedIn`, which learned MathML's foreign content; a template parsed alone whose top is an SVG or MathML element is parsed inside an `<svg>` or a `<math>` and taken out of it (Solid's flag 2, `foreignTemplate` and `foreignClone`, shipped only where used); a prefixed attribute of a foreign element (`xlink:href`) that changes is written with `setAttributeNS`; a `Bool` attribute that changes on one stays class 1. Of A4's 3 pages one is `moved`: `tea/SvgRows`, its golden differing in form only (the `<text>`'s texts and hole are one text node). Two stay blocked on their next refusal: `tea/TemplateShapes` on A5 (a branch whose arm is a fragment of several nodes, `pair` and `both`), `dom/SvgDrawing` on A3 (a component, `<Shapes.dot …/>`; without that line it builds). `build/bad/DomSvgMisplaced`'s claim is `build/bad/inline/SvgMisplaced` (and `SvgViewTop`), and `build/bad/inline/StringClassSvg`, which builds now, is withdrawn into `browser/inline/SvgShapes`. New: `browser/inline/SvgShapes`, `MathMarkup` (a vocabulary of its own; its `.chrome-expected` holds the MathML rows Chrome makes, which happy-dom's template parser does not), `browser/prerender/SvgTakeover`, `emit/release/inline/SvgTemplates`, `build/bad/inline/SvgBoolAttribute`. No other `emit/` golden moved. Bike Wars no longer stops at SVG; it stops at three refusals of other slices: a markup value in another module's markup (`{svgView model}` in `Game.view`, A3), a markup `let` in a list that a local function of a helper returns (`translucentRect` in `Game.svgView`, the class-1 text "no run-time markup value yet"), and an `update` of another module (class 4); B5 takes them.

**A3, as built** (2026-12-10, #2788). Another module's markup that its pieces cannot write — shown at more than one place, holding a `For`, a `Show`, a `Maybe` or list of markup or another module's markup, or handed an argument that is neither a model path nor a constant — is a **component**: its module's own kind, an A1 markup value, one instance per place, shown by a value hole in the hole's read set (Solid's model: the template compiled once in its module and cloned per use). A component tag (`<Card …/>`) is a value hole of its call, in the page's markup, a row or an arm; a `For` in a block's markup is written by the block's `set`. Value holes are written back by the messages the dispatcher hands and by listeners on an element around them, no longer by every key, so a listener elsewhere no longer runs every component (`browser-inline.md` §8.4, amended 2026-12-10). A constructor is pure and total (#2686), and `Html.map` in a branch arm's markup is a value (#2869). Of A3's 17 pages, 14 are `moved`, 12 with the old transcript but for form and 2 (`GroupedReadsDom`, `TemplateOwnedRows`) differing by the decided rules their headers name, measured with the v1/v2 parity net on (17 `ownership-v2-known.txt` lines, each with the reason its `tea/` or `dom/` twin already has, and 2 for the new `ComponentPlaces`); `tea/Counters` builds and is `blocked C3` (its steps use `flush`), and both `Blocks` are `blocked A5` (a component's children of several nodes, a markup value of more than one node). `dom/SvgDrawing` and `TemplateControlLists`, which A4 and A1 left here, moved. A component in an arm builds (`ComponentArms`); a `For` in a `For` row of a component is a new class-1 refusal (`ForNestedInComponent`). `build/bad/inline/PieceTwice`, `ForInPiece`, `PieceInPiece`, `RowComponent` and `RootComputedArg` build and are pages now, each checked against `browser-tea`'s transcript of the same source. Bike Wars no longer stops at `{svgView model}`; it stops at `translucentRect` (a markup `let` in a list a local function returns, class 1) and its `update` of another module (class 4), B5's. #2687 and #2688 stay open: such roots are still pieces.

**A2, as built** (2026-12-11, #2787). `Html.Markdown` compiles on `browser-inline` as A1's markup values (`browser-inline.md` §8.2, *Markup built from data*): the one gap was a `For` in a block whose rows are themselves values (the renderer's `λb → block b tight` and `{inline}`), class 1 until now; such a row is made as an empty comment and shown with `rowValue`, as in the page's own markup, its blocks handed the dispatcher the block's instance keeps. No runtime function was added, so no new shape was measured against Solid 2; no `emit/` golden moved. Both of A2's pages are `moved` with `browser-tea`'s transcript but for form (comments), measured with the v1/v2 parity net on, which needed no `ownership-v2-known.txt` line: `MarkdownSafety` (raw HTML is text, a `javascript:` link an empty `href`) and `MarkdownBodySkip` (typing does not parse the body again: the value hole is in `model.body`'s read set). New, each checked against `browser-tea`'s transcript of the same source: `MarkdownDocuments` (a document that changes kind, nesting and length between messages; nothing of the one before stays) and `ValueRowsInBlock` (a row event through the block's dispatcher, a row that changes kind, a named row function). Conduit's article body no longer stops `browser-inline`. What Conduit still needs (B6): with the default checker, 6 ownership refusals of records at the program's entry, `Tea.application` in `Main.beni` (Q1; under `--ownership=v3`, 4 of lists there, E3's); with v2, two lowering refusals: `{Article.link article summary}` in `Feed.beni` (a markup `let` passed to another module's helper, class 1) and `Tea.application`'s `init`, whose command the write-set pass cannot read (class 4).

**D2, as specified** (2026-12-10, #2804). The oracle's contract is
[`browser-reference.md`](../docs/design/browser-reference.md): the test-only platform
`browser-reference` under `tests/platforms/reference/`, compiled into the test compiler that
carries the toy platform and into no other; `browser-tea`'s table copied with the five changes its
§5 lists, each a decided point; a value lowering whose runtime builds the whole view again after
every dispatch and carries only the host's state (focus, selection, uncontrolled values) by
identity path, and finds each handler at the event by that path; and a differential run in each page's value-fuzz case that plays the page's script
and seed 1 on both builds and compares everything the fuzzer compares, the body in normal form.
Three pull requests follow: the platform, the lowering, the run.

**A9, as built** (2026-12-10, #2794). `Browser.Worker`, `Browser.WorkerStream`, `Browser.WorkerRuntime`, `Browser.WorkerWire` and the `entryKinds` row are `browser-base`'s (`workers.md` §1, amended 2026-12-10); `browser` and `browser-inline` re-export the first two (`browser-tea` lists them as before), so `browser`, `browser-tea` and their pages keep building, and nothing exists twice. On `browser-inline` a record is written in place, so the top-level `Worker.options` that every program updated is `Worker.options ⊤` (the decided rule for a top-level record, `workers-api.md` §1, amended), and `open` no longer writes the options it is handed. 51 of the 54 `browser/managed/` pages are `moved` to `browser/inline/Worker*` (`MessageError` as `WorkerPageMessageError`, beside the worker-side `WorkerMessageError`), each its `Browser.hosted` written `Tea.element` (Q3): the hosted task is a `Cmd.perform` body and `Hosted.emit outlet` its `send`; each keeps the old golden, and runs in Chrome (`zig build test-browser`; happy-dom has no `Worker`, so the gates build both builds and fuzz them). Three stay blocked: `LayeredDefectHook` on C3 (its platform hosts a program through `Rt.run`; the `entry` constructor of Q3 does not exist yet), `PolicyMarkupPage` on A8 (`"trustedTypes": true`), `MixedWire` on C3 (the default checker, v1, refuses a record update in a worker handler, `record_may_be_shared`; v2 and v3 accept it: E-inline, #2896). The four `build/bad/dedicated/` projects and `browser/dedicated/RealmHostedHostSafe` were re-based where they are (`RealmHostedHost` and `RealmHostedHostSafe` on `browser-base`, which has `Hosted`; the other three on `browser-inline`, their `Browser.program` written `Tea.sandbox`, their diagnostics moved one line), and `build/bad/WorkerDefectPrivate` no longer names an old platform; the ledger's `moved` takes the item's own key for these, and the check holds that the item names no old platform (`tests/corpus/README.md`). The `p-sync.txt` and `word-bodies.txt` worker rows name `browser-base`. With the v1/v2 parity net on, no moved page needed an `ownership-v2-known.txt` line. CI's Chrome run of `managed` also runs `browser/inline/Worker`. One behaviour was lost in the move and is fixed: the emitter's bridge from `Browser.Worker` to the page's fatal path called the lowering runtime's `stop` and `stopped`, which on `browser` is `Rt`'s defect stop and on `browser-inline` is the unmount, so a worker's defect emptied the page instead of showing the crash screen over it (13 pages failed so in Chrome). The bridge now calls `workerStop` and `workerStopped`, which `Rt` and `Inline` each declare as their defect stop.

**A7, as built** (2026-12-10, #2792; and #2870, added by the owner the same day). The write-set and lowering limits of G7, each specified in `browser-inline.md` first: a lifted piece reaches the suspendable bodies its code takes (§7, #2682: `SendStatements` stopped with an internal error); a fixed subscription set whose tagger wraps its value or adds constant fields, or that the pass cannot read, is made where the page runs, as a set that depends on the model is (§3); a branch whose choice may have an effect is a region, chosen once per message (§8.2, #2681); values that may have an effect are evaluated in source order across binding functions (§8.2, #2858: a value of another read set no longer joins an earlier function); a handler written as a literal goes through the dispatcher (§8.3); a model of one value is known from `view`'s annotation or from `init` (a list, or a number `Basics` computes), an `update` whose first parameter is a pattern makes the message again from the key's fields, and an `update` computed at run time is refused by its class-3 text before its command (§8.7); markup held in the model is a value (§8.2, #2870). **Moved** (ledger `moved`): `tea/` BranchOnce (form only), ConcurrentJobs, HttpTrackInit, SendStatements (its `flush` step a click: Q3), TypedKeys, UrlAddress, WebSocketEquality, EveryRenderNested (#2858 measured: `browser-inline` already drew its two values in source order and `browser-tea` draws the helper first, so the inline page keeps its transcript), TemplateMixedValue (form only), TemplateRootValue; `dom/` TargetCheckedNoChecked. **Left blocked**, each with its issue: `tea/SyncKeyedPolicies` (a message split at two places side by side, #2883) and `dom/LetInMarkup` (a `Debug.log` `let` in a `view` whose body is a branch, #2884) and `tea/TemplateValue` (a function its message carries applied to the model, #2886), all three on the new row A11; `tea/OpaquePageKeys` is a language rule, `update` computed at run time, `blocked C3`. `build/bad/inline/TaggerNoKey`, `RegionSelectorEffect` and `MarkupInModel` build and are withdrawn into the pages `TaggerWraps`, `RegionChoiceLog` and `MarkupInModel`; the copying twin builds `OwnershipBorrowedAppend`, `OwnershipResetSeed` and `OwnershipTopLevel` clean, so their `_expected.copying` files go, and `ConduitRetainedMarkup`'s now stops at a `For` in markup held as a value (A5). New pages: `LiteralMessage`, `TaggerWraps`, `BranchChoiceEffect`, `RegionChoiceLog`, `EffectSourceOrder`, `MarkupInModel`. Bike Wars still does not build on `browser-inline`: it stops at `translucentRect` and its `update` of another module, B5's, as after A3.

**C3, as built** (2026-12-11, #2783). After A7 took the three `Template*Value` pages and left `OpaquePageKeys` here, C3 had 51 items. Each was copied to `browser/inline/` (or `browser/prerender/`), its platform layer re-based on `browser-inline` and its `Browser.program` written `Tea.sandbox`, built, and its transcript read against the old golden; the ledger names the verdict of each. **27 moved**: 12 own-platform pages with the old transcript or one that differs in form only (`BeniVia`, `ClickModifiers`, `InPlaceIdentity`, `InPlaceInputs`, `PrivateVia`, `PrivateViaBlock`, `ScriptedFetch`, `HttpDefect`, `RenderedWaiterCancelled`, `StorageFaults`, `StopInRow`, `ValuePathEvents`; three of them build since A7), the three `Platform*` pages, `ApplicationNotHttp`, `DocumentTitle` and `PrerenderedBlog` to the existing page of their source, `DefectAtMount` to `MissingRoot` and `everywhere/SuspendingInit` to `build/bad/inline/SuspendingInit`, one program each; `PairModelInPlace` naming the `view` its `if` chose (a computed `view` is class 3), with its `--sanitize-lists` pass; `KeyOrder` showing browser-inline's decided order, the keys' first declarations (§3); the three `flush` pages (`Counters`, `RenderLoop`, `ListenerOrder`) with each `flush` a click and their headers rewritten for the decided rules they now show (writes are synchronous, no render loop, D3; a push announces itself inside its dispatch, §10.4); and, for Q2, `LogCommandContext` without its second program and `LinkOutsideMount` as a prerender project whose shell holds the link outside the mount. **14 retired**: 9 several-programs pages whose claim needs two programs (Q2; #2907 builds `Browser.programs` when a program needs it), `FlushLatched` and `InPlaceControl` (`flush` and `Rt.control`, Q3), `OpaqueUpdate` and `OpaquePageKeys` (an `update` computed at run time, §8.7) and `StoredBranchPlacement` (a whole-model replacement, §5). **10 blocked**: `InPlaceAttributes` on A6; and `blocked C3` on an issue: #2912 (`PrivateViaInVocabulary`, `PubViaInVocabulary`: an event on the top element of another module's markup), #2860 (`EventWalk`, a disabled element's handler), #2909 (`HostedRootReleases`: a defect does not close a root scope the program opened, a defect found here), E-inline #2813 (`ExchangeRows`, both `KeyedEnds`; `MixedWire`, #2896) and #2906 (`LayeredDefectHook`: the `entry` constructor of Q3, which needs a spec first, so it is not built here). `ScriptedFetch` has no value-fuzz case (`no-value-fuzz.txt`), and the moved pages added 12 `ownership-v2-known.txt` lines, each with its twin's reason.

**A6, as built** (2026-12-11, #2791). Each shape specified in `browser-inline.md` first. A constant value of a control (`value="b"`, `checked={True}`) is a binding, never markup: the first pass writes it, and the handler of each key its element's events reach writes it back after its pass; in a row, an arm or a block it is an op of `set` (§8.3, amended 2026-12-11). A class or style list held as a value, or written with names the split cannot take, is one binding of the whole list, the runtime's `classes` (the element holds exactly the list's classes, compared with the DOM) or `styles` (the names of the last list kept on the node, since a shorthand's longhands cannot say which list set them); and the untyped escape is an attribute with no vocabulary row, a prefixed one on an HTML element written by its qualified name in no namespace, as the parser makes it (§8.2, amended 2026-12-11). Both ship only on a page that calls them. **Moved** (ledger `moved`): `dom/` ClassStyle, FileInputLiteral (`browser`'s transcript unchanged), HolesInPlace (→ `HolesInPlaceDom`), SkippedMarkupLive, StatefulNested (→ `StatefulNestedDom`), TargetValueNoValue, Holes (→ `HolesDom`); `tea/` Holes, HolesInPlace (→ `HolesInPlaceTea`), StatefulNested, VerifyAttributeOrder, VerifyQuiet — every one with the old transcript or one that differs in form only. **Left blocked**, each building now and differing by a defect of `browser-inline`: both `ControlledReset` pages (a form's reset is not undone, #2915, opened here) and `tea/ControlledNoHandler` (a controlled control with no handler, #2857), `blocked C2`. `dom/InPlaceAttributes`, which C3 handed to A6, now stops past its lists at its `update`, which writes the whole model through its platform's `foreign` (class 4, #2917): `blocked A11`. `build/bad/inline/ClassListValue`, `StyleListValue` and `ClassListNames` build and are withdrawn into the page `ListsHeldAsValues`; new: `ConstantControls`, `build/bad/prerender/ClassListValue` (a list held as a value on a page that prerenders stays class 1). The review found two run-time faults, fixed here: a value hole or branch region whose binding reads nothing was never run again, so a control it shows was never written back (now every handler sets its blocks or arm again with what they show, not evaluated again), and an empty style value kept a shorthand only partly set (now `removeProperty` at every write); and #2916 (a select in a `For` row, not A6's). Neither Conduit nor Bike Wars uses an A6 shape (Conduit's class lists are written in place with distinct names and its controls hold model values; Bike Wars' style lists are constant), so neither comes closer to building here.

**C4, as built** (2026-12-11, #2784). Every fixture outside `browser/tea/` and `browser/dom/` that named an old platform was measured on `browser-inline` and re-pointed, retired or left blocked; the ledger has the verdict and the reason of each. **Re-pointed, the claim kept:** all 72 `writes/` fixtures (66 files and 6 projects), read on `browser-inline` with every golden unchanged and the clean check made on its copying twin (§28.10); 40 of the 49 ownership fixtures and both pending ones, whose reports on `browser-inline` (on `node` for `LaterUseEnforced`, a plain function) equal `browser-tea`'s byte for byte: a `browser-tea+everywhere` token became `browser-inline`, a `browser-tea` token beside an equal `browser-inline` golden was dropped, the nine that declared several programs name one in `main` (Q2) with the report unchanged, since the checker judges every program declared, and `EntryScalarHandler` is written `Tea.sandbox` (Q3); seven `build/bad/` projects whose own platform now layers on `browser-inline` with the same diagnostic (`SyncPageBoundaries` names `Tea.sandbox` where it named `Browser.program`); both `GpuEngineHidden` to `build/bad/inline/GpuEngineHidden`; the three `build/bad/inline/` projects whose copying build was `browser-tea` build clean on `browser-reference`, which `_expected.copying` may now name (`ownership-checker.md` §28.10, amended 2026-12-11); and nine shape claims that hold on `browser-inline`, as new goldens: `emit/inline/Attributes` (since A6), `ConstantUrl`, `CustomElement`, `IframeSrcdoc`, `emit/release/inline/SvgValues`, and the four `emit/release/tea/` pages under `emit/release/inline/`. **Retired**, each kept until F2 deletes what it tests: 15 shape goldens whose claim is the `dom` lowering's or `Rt`'s own (eleven of `emit/dom/`, `emit/release/dom/DomRelease`, the three of `emit/release/split/`; two of them, `DomHelpers` and `DomRowItemOnly`, claim an identity skip that rule 8 forbids), each line naming the `browser-inline` goldens of the claims that hold there; the nine ownership fixtures of `Browser.program`'s and `Browser.hosted`'s own rows (Q3); and the four registries' rows that name an old platform, which the registry tests require while the platform's package prints them. **Blocked:** `emit/dom/TrustedTypesTemplates` on A8 and `build/bad/DomMarkupRestructured` on #2918, a defect found here: `browser-inline` writes `<br>x</br>` under a vocabulary that does not call `br` void, and the parser moves the text out. Off the old platforms in the tests: `check_test.zig`'s `TaskWords` flips, the `html` surface, the renderer-mode test of `Tea`'s row (now `browser-inline` against its copying twin, on a fixture accepted `entry` and one refused) and the v3 cases `Listen`, `Burst`, `Cached` and `Inputs`, and `wasm_test.zig`'s TodoMVC builds; `browser-tea`'s `Tea.sandbox`, `element` and `application` rows of `trusted-surface.txt`, whose ownership fixtures moved, are pinned by `browser/tea/` pages until F2. `build/bad/everywhere/` named none already (A5, C3).
**A8, as built** (2026-12-11, #2793). Both shapes specified in `browser-inline.md` first (§8.2, amended 2026-12-11, *raw HTML* and *templates under Trusted Types*; `boundary.md` §9.4.7 and `frontend.md` §10.1 amended). **Raw HTML** gives `browser`'s meaning and guarantee: one binding, the runtime's `rawHtml`, which writes `innerHTML` when the value differs from the one it last wrote (kept on the node, never compared with the DOM), after the unit's elements are found, at the page's level, in a row, an arm and a block; a constant is written once; an element with a `raw` attribute and children is `markup_restructured`; in the root package it stays the warning `raw_markup_attribute`; on a page that prerenders it stays class 1 (`build/bad/prerender/RawHtml`). **Templates under Trusted Types**: `inline` declares `Lowering.trusted_types`; under the key every string the lowering would hand the parser — the mount, a `view` of several nodes, the takeover (`takeBuilt`), a piece's export, every row, arm, block kind and fragment template — is handed as the nodes the parser makes of it, made from the lowering's own tree, and built by DOM calls (`built`, `builtNode`, `builtClone`, `builtFragmentClone`); `raw`, `srcdoc`, a `<script>` and an attribute whose name begins with `on` are `trusted_types_sink`. A build without the key writes what it wrote before, but for `take`, which hands its string to the step that makes the unit (`emit/release/prerender/HydratingMount`: 1 475 → 1 469 B of brotli). A constant text in a `textarea` or a `title` compiles too (it was class 1), which `TrustedTypesShapes` needed. **Moved** (ledger `moved`): `dom/` RawHtml (the same transcript), TrustedTypesShapes and NumberConstants (form only; the inline `NumberConstants` took the raw paragraph), `managed/PolicyMarkupPage` → `WorkerPolicyMarkupPage` (its `Browser.hosted` written `Tea.element`, the old golden, Chrome only), `build/bad/TrustedTypesRaw`, `TrustedTypesScript`, `TrustedTypesSrcdoc` → `build/bad/inline/` (the same diagnostics), and `emit/dom/TrustedTypesTemplates` → `emit/release/inline/TrustedTypesTemplates`. **Left blocked**: `dom/ConstantWriteOnce`, `blocked C3` on #2924 (opened here): its raw element is the top element of the platform module's markup and its other attributes change, "a binding of the top element of another module's markup", the sibling of #2912; its claim is pinned by the new `RawConstantOnce`, whose element is one level down. `build/bad/inline/RawHtml` compiles and is withdrawn (its ledger line says `retired`). New: `browser/inline/RawConstantOnce`, `RawRows`, `TrustedTypesFromLoad` (the policy in force from `init`: in Chrome an ordinary build stops at the load, this one runs) (raw in a `For`'s row and an arm, what was typed kept), `browser/prerender/TrustedTypesHiddenArm` and `TrustedTypesTampered` (the takeover under the key and under the policy, put in force by a script in the shell's body: a hidden arm made, a page mounted fresh; their transcripts are the originals', `Tampered`'s changed with `retag` since the driver's `inject` parses HTML), `build/bad/inline/RawWithChildren`, `TrustedTypesEventAttribute`, `TrustedTypesScriptElement` (both with a vocabulary of any element and attribute; the script in mixed case, `<sCript>`, which `createElement` lower-cases), `TrustedTypesPropertySink` (an attribute a vocabulary writes through `innerHTML`), `build/bad/prerender/RawHtml`. With the v1/v2 parity net on, two `ownership-v2-known.txt` lines (`RawRows`, `TrustedTypesFromLoad`: the entry demand v2 does not make, as their siblings'). No benchmark operation of report 29's harness writes raw HTML or runs under Trusted Types, and the template path of a build without the key is unchanged, so no shape was measured against Solid 2: `rawHtml` is Solid's `innerHTML` effect (one compare, one write), and the builder is `Rt.built`'s DOM calls, measured on #2208.

**C5, as built** (2026-12-11, #2785; the owner's Q5). The dom-expressions oracle runs on the `inline` lowering too: `tests/oracle/inline/<fixture>/`, built for `tests/platforms/oracle-inline` (the oracle's vocabulary, layered on `browser-inline`), compared by `tests/oracle/extract.mjs check-inline` with the same `expected.txt`, every difference listed in `differences.txt` with its reason, in `oracle_test.zig` beside the `dom` comparison, which stays until F2. The lowering writes no walk: it parses one string per unit and reaches a node by `querySelectorAll("*")` or `childNodes[i]` (`browser-inline.md` §8.2, *Elements by document order*), so the reader parses each string with parse5, the parser the gates check pages with, and prints every node the code uses as dom-expressions' `firstChild`/`nextSibling` walk; a template parsed or cloned in a shape it does not know fails the check. Each root is a block kind (§8.2, *A markup value at run time*), and the 14 roots a block cannot hold (a component in a block) are each the `view` of a program in a `Root<name>.beni`, whose page string is compared. Of the 16 fixtures, none is the same byte for byte; 6 differ only by decided rules or by what the beni source cannot write, as the `dom` comparison listed (components, eventExpressions, insertChildren, jsxAttributeValues, multipleClassAttributes, namespaceElements); 10 hold a difference that is a finding (adjacentSlots, attributeExpressions, conditionalExpressions, customElements, fragments, keyedElements, simpleElements, SVG, SVGComponentPartial, textInterpolation): #2931 (a space after a quoted attribute value), #2932 (no `importNode` for custom elements and lazy `<img>`/`<iframe>`), #2933 (a constant `textContent` property written as an attribute, a defect), #2934 (a hole in a `<style>`, a class-1 limit no section names), #2938 (a block kind writes a constant text hole at every set) and #2944 (a block kind finds its one used element with `querySelectorAll`, where §8.2 says a path); #2945 asks for a measurement of three heavier shapes a rule does cover (an `xmlns` kept at an SVG root, a comment before a value hole that precedes a text, two comments for a fragment of one hole). A unit that finds its elements with `querySelectorAll` ends its line with that word, so that difference is compared too. Left out on `browser-inline` only: attributeExpressions template20 and template70 (a `Bool` that changes and is no reflected property, class 1), conditionalExpressions template23 (raw HTML, A8), simpleElements `template` and `template5` (#2934). The 16 ledger lines are `moved` to `oracle/inline/<fixture>`.

**B5, as built** (2026-12-11, #2800). Bike Wars builds on `browser-inline` with no change to its sources and plays `browser-tea`'s transcript byte for byte, in development and release. It stopped at three limits of the compiler, not two: A3 and A7 named `translucentRect` and its `update` of another module, and lifting the second showed a third behind it. Each is specified first. (1) **A markup `let` that code reads** (`browser-inline.md` §8.2, amended 2026-12-11): a `let` of markup written in place names its root only while every read of it is a hole, an arm's result or a body's result; one other read (in a list, an argument, a local function) makes it an A1 markup value, evaluated once where it stands. This is also Conduit's `{Article.link article summary}`, one cause. (2) **An `update` of another module** (§8.4, amended 2026-12-11): a key of several steps calls that `update` with the message the key takes or its fields make again (`Program.Key.message`, `Lower.rebuiltMessage`). (3) **A tag fact on an argument chosen by control flow** (`write-sets.md` §4.2, amended 2026-12-11): `Maybe.withDefault (Maybe.map maybeKey f) model` for `KeyDown · Nothing` was a `*` key of lost precision; the fact is now read off the argument's `Alt` under Γ, or replaced by the one alternative's facts. The adversarial review found two defects, both fixed with a page: the substitution memo reused a term narrowed under an alternative's facts outside it, so a key lost a write and the page stayed stale (`WriteSetAltMemo`; it also gives nine holes of `writes/Conduit` one more read, none fewer), and a markup-value `let` of a `view` ran in every binding function and handler (`MarkupLetLogOnce`); a `let` read through a branch that is an argument now builds (`MarkupLetBranchArgument`), and the class-1 text that stays (`build/bad/inline/MarkupLetHelperResult`) no longer says the platform has no run-time markup value. No runtime function or shape changed, and no `emit/` golden moved. New pages, each checked against `browser-tea`'s transcript of the same source and each refused on master: `browser/inline/MarkupLetInList`, `MarkupLetOtherModule`, `UpdateOtherModule` (form only), `WithDefaultOfMap`; `build/bad/inline/MarkupLetArgument` and `MarkupLetRead` build and are withdrawn into pages of their names, with `browser-tea`'s transcript. `examples/bike-wars/beni.json` names `browser-inline`; `browser/tea/BikeWars` is copied to `browser/inline/BikeWars` with its goldens unchanged and the `tea/` page keeps building the same sources (§4's first branch), ledger `moved`; with the v1/v2 parity net on, the new page needed the two `ownership-v2-known.txt` lines its `tea/` twin has. Under `--ownership=v3` Bike Wars builds clean too. What Conduit still needs (B6): the markup `let` no longer stops it; with the default checker (v1) it stops at 6 ownership refusals of records at the program's entry (`Tea.application` in `Main.beni`; Q1), under `--ownership=v3` at 4 of lists there (E3), and under v2 at one lowering refusal, `Tea.application`'s `init`, whose command the write-set pass cannot read (class 4).

**A10, as built** (2026-12-11, #2795). `tests/platforms/gpu` layers on `browser-inline`, and all 135 `browser/gpu/` pages pass there with their own goldens unchanged, measured with the v1/v2 parity net on, which needed no `ownership-v2-known.txt` line; their ledger lines are `moved` to themselves. The three causes measured in §2.3, each specified first: **a program built in a helper** (`browser-inline.md` §1, amended 2026-12-11) — `GpuPage.program scenarios` is called from `main` with callbacks that may suspend, so only its suspendable body survives, and the lowering looked for constructor calls in direct bodies alone (108 internal errors); it now reads every declaration either of whose bodies survived, and writes a consumed `view` that code names through its suspendable body (`browser/inline/ProgramInSuspendingHelper`, red before); **the `Gpu.Types` defaults** (`webgpu.md` §4, amended) — the generator writes the 22 constructors with no required member as functions of `⊤` (the O1 rule), and `Browser.Image.settings`, `bitmapOptions` and `Browser.Video.frameOptions` follow (§3.2, amended); `Gpu.Device.createMappedBuffer` sets its field on a copy, so no operation writes a descriptor it is handed; four pages that updated a record of their own that was top-level or still in use (`CheckedSampler`, `DiagnosticsScopes`, `RenderScenes`, `Conversions`) change it through `Record.copy`, the checker's fix, with the same transcript; **the list refusals** — `GpuHost.notes` returns its sibling's `splice(0)`, an array nothing else holds, and is worded `fresh` (catalogued under `gpu-test` in `trusted-surface.txt`). The `browser-tea` GPU page `tea/WebGpuInputs` stays green and is `moved` to `inline/WebGpuInputs`, its platform layer re-based. `tests/gpu_bindings.zig` and `tests/gpu_coverage.zig` read `browser-inline`'s manifest. In `skills/beni/`, the WebGPU blocks check on `browser-inline` but the program example of `webgpu.md`, which the default checker (v1) refuses there (`list_may_be_shared` on a `Cmd.task` whose result holds an error list; v2 and v3 accept it): it stays `platform=browser-tea` until E-inline (#2813) or E5. No runtime function changed shape, so nothing was measured against Solid 2; no `emit/` golden moved.

**A11, as built** (2026-12-11, #2883, #2884, #2886, #2917). Each limit specified first, the four of the row and Conduit's last. (1) **Steps side by side** (`browser-inline.md` §8.4, amended 2026-12-11, #2883): such a key always takes the message, so `MsgTrack` now holds each local by its access from the message's root, and a `case` on any part takes the branch the step there names; what a function written in place holds ends with its call. (2) **A `Debug.log` `let` of a branch's `view`** (§8.2, amended 2026-12-11, #2884): every entry that enters such a `view` binds its `let`s, which would log more often than `browser-tea`'s render (`language.md` §11.11 allows fewer, never more); such a `let` is now computed in one entry of its own, before every other, whose read sets are their union, into a slot the other entries read (`programViewLetSlots`, `programViewLetsEnter`, interface 1.45); one with another effect, or a pattern with any, stays class 1 (`build/bad/inline/BranchViewLetEffect`). (3) **A function the message carries** (`write-sets.md` §4.2, amended 2026-12-11, #2886): a call of `Same(μ.s.C#i)` is the `Alt` of every function the program puts in that field, when every naming of `C` is a call of all its fields with a lambda or a top-level function there; no pass of every binding was needed, so the owner's option was not taken. (4) **A whole write by a `foreign`** (§8.7, amended 2026-12-11, #2917) is a language rule, class 3: no analysis can see into a `foreign`, so the write hides which fields changed for good (`build/bad/inline/StarForeign`; `Program.Key.Lost.kind` `foreign`). (5) **Conduit's `init`** (`write-sets.md`, amended 2026-12-11, *a function of the program handed a command*): `updateWith`'s summary held the `Cmd.map` of a parameter as `Fresh`; a function of the program handed a command is now walked with its arguments. **Moved** (ledger `moved`): `tea/SyncKeyedPolicies` (merged into `inline/SyncKeyedPolicies`, the same transcript), `tea/TemplateValue` (`browser-tea`'s transcript), `dom/LetInMarkup` → `LetInMarkupDom` (`browser`'s transcript, unchanged); `build/bad/inline/StarOpaque` builds and is withdrawn into the page of its name. **Retired**: `dom/InPlaceAttributes` (`browser-inline.md` §8.7; its claim pinned by the new `InPlaceAttributesFields`, the same transcript). **Left blocked**: none of the row. New pages, each checked against `browser-tea`'s transcript of the same source (but for form and the `Debug` lines each header names: a pass that does not read what a message wrote logs nothing, and `StarOpaque`'s `Record.copy` writes every field, which `browser-tea`'s `===` skip does not see): `SideBySideSteps`, `CarriedFunctions`, `CommandThroughHelper`, `BranchViewLetOnce`, `StarOpaque`. With the v1/v2 parity net on, one `ownership-v2-known.txt` line (`LetInMarkupDom`, its twins'). No runtime function or shape changed but the one entry a page with such a `let` gains, a call of what the page already wrote, so nothing new was measured against Solid 2. What Conduit still needs (B6): under `--ownership=v2` it now builds on `browser-inline`; with the default checker (v1) it stops at 6 ownership refusals of records at the program's entry (`Tea.application` in `Main.beni`; Q1), and under `--ownership=v3` at 4 of lists there (E3), as after B5.

**B7, as built** (2026-12-14, #2802). The playground's Counter and TodoMVC samples build for `browser-inline` (files in `playground/samples/browser-inline/`; the selector, the links `share.js` documents and the page tests name it), and the page's own beni (`playground/src`, a `--library` build) builds for `browser-base` in `build.zig` and in `playground_page_test.zig`: no `List.copy` was added, since §2.1's refusal on `browser-inline` is the real sharing of `state.stack` and the library builds on `browser-base`. `playground_test.zig` builds its pages and the sweep programs for `browser-inline` from their `browser/inline/` copies (the wasm against the native compiler, byte for byte). `tea/TodoMVC`, the storage and routing page, is `moved` to the `inline/TodoMVC` copy that already held its transcript; the playground's own TodoMVC sample is the Sandbox variant, which no page fixture runs (the gates build it; the review ran it by hand on both platforms and found the transcripts equal but for empty comments). The frame change was needed for every development page, `browser-tea`'s too: each writes `await import("./X.mjs")` in its entry. **Left, with its reason**: Ball Machine. On `browser-inline` the default checker refuses it for records written in place (Q1; v1 is frozen), so it stays a `browser-tea` sample, its CSS and `build.zig`'s install from `tests/corpus/browser/tea/BallMachine` where they were, the selector keeps a `browser-tea` entry for it, and its ledger line stays `blocked B7` until E-inline (#2813) lets v3 judge `browser-inline`. Amended in `playground.md` §4.3 and §10.2.

## 5. Decisions that are the owner's

**Q1 — Who judges the examples that the frozen checker refuses on `browser-inline`.**
On `browser-inline`, records are written in place, and the default checker (v1) refuses Conduit
(6 lines: records) and Ball Machine (30). v1 is frozen to soundness fixes, so it gets no precision;
adding copies to the examples is ruled out, since these are limits of the checker, not sharing; and
E5, which makes v3 the judge, comes after #966. Under v3 Conduit has 4 refusals (the entry hands the
model's lists), the todo page 1 and Ball Machine 12: research 166 §5.1 already plans "a lane per
cause found" for these after the port. *Recommendation:* make v3 the enforcing checker on
`browser-inline` alone, now: research 166 §2.10 measured no refusal in that platform and none of
its 459 pages. That is slice E-inline (#2813); clear the examples' v3 refusals in E3 lanes before B6 and B7. The other way is to
keep Conduit and Ball Machine on `browser-tea` until E5, which moves F2 after E5 and reverses
part of the 2026-12-06 order.

**Q2 — Several programs on one page.** `Browser.programs` is `browser`'s; `browser-inline` has one
program per page (`browser-inline.md` §1), and the ledger of `direct-rewrite.md` §8 took it out of
release. 12 pages use it; no example does. No guarantee is at stake (rule 7): this is a capability.
*Recommendation:* do not build it for #966. Retire `Browser.programs` with `browser`'s renderer,
port the pages whose claim holds for one program (a fault at mount, a link outside the mount), and
retire the rest in the ledger with this decision named. Open an issue to build it when a program
needs it.

**Q3 — `browser`'s run-time program API.** `Browser.program`, `hosted`, `Host`, `Send` and
`flush` belong to the renderer: `browser-tea` is written over `Browser.hosted`, and so are the 54
`browser/managed/` pages and some own-platform pages. A `browser-inline` program is compiled whole
where its constructor is called (`boundary.md` §9.4.6), so there is no run-time program to host, and
writes are synchronous, so `flush` has nothing to do. *Recommendation:* retire all five with `Rt`.
`dom` pages move to `Tea.sandbox` (a mechanical change, measured in §2.2), `managed/` pages to
`Tea.element` in A9, and a platform that hosts a program layers through an `entry` constructor the
lowering recognises, as `build/bad/inline/*/platform` already does.

**Q4 — The independent oracle** (gate item 2). *Recommendation:* a test-only reference platform
under `tests/platforms/`, never shipped: `browser-tea`'s command and subscription table, which is
beni over `Hosted` and `Task` (with #2627's two errors fixed), and a plain markup lowering that
rebuilds the whole body from `view model` after each dispatch: no templates, no write sets, no
comparison. It shares the capability base and core with `browser-inline` and nothing of its
lowering or runtime. The page fuzzer then replays each `browser/inline/` page on both builds and
compares the page, the title, the storages and the log, not move order or keyed identity
(`direct-rewrite.md` §8, D7). The other ways are weaker: keeping `browser-tea` as a test platform
keeps `Rt` and the `dom` lowering alive; comparing with the `ssr` string render cannot drive
events.

**Q5 — The dom-expressions oracle** (`tests/oracle/`). It is the only check of beni's templates
against Solid's own compiler (rule 8). *Recommendation:* port it to the `inline` lowering, which
also clones templates, and list the differences as it does today.

**Q6 — The public names after the rename.** `browser-inline` uses `Tea.sandbox`, `element`,
`document`, `application` and `Browser.mountAt`, `prerender`; Elm's packages say
`Browser.sandbox` and so on. *Recommendation:* keep the `Tea` names through F3, which only renames
the platform; 400 pages and every example use them. If the owner wants Elm's names, that is its
own slice after F3.

Everything else follows from decided rules: a top-level default record becomes a function (O1;
A10's `Gpu.Types`); a page whose difference a decided rule explains takes `browser-inline`'s
transcript (C2); refusal texts name no retired platform (F0).

## 6. Reproduce

```sh
# the examples (§2.1): a copy of each, its beni.json platform changed to browser-inline
beni build --no-cache                       # the default checker
beni build --no-cache --ownership=v3        # and v2, for Conduit's lowering refusals
# the pages (§2.2): copy every browser/tea/ and browser/dom/ page (single files and projects
# without a platform/ or base/ directory) into browser/inline/ under a prefix, rewrite
# `Browser.program` to `Tea.sandbox` in the dom copies, then
zig build test-blackbox-corpus -j2 -Dcorpus=<prefix> -Dno-v2-parity
# GPU (§2.3): tests/platforms/gpu/beni.json's "platforms" set to ["browser-inline"], then
zig build test-blackbox-corpus -j2 -Dcorpus=browser/gpu -Dno-v2-parity
# the playground's own beni: beni build --library --platform=<p> playground/src
```

The form-only comparison removes empty-text and `<!---->` lines, joins a node's adjacent text
children and sorts attributes, then compares the expected and actual transcripts the walker
prints.
