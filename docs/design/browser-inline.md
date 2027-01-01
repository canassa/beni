# `browser-inline` — the analysis rules and the error taxonomy

*2026-10-17. The normative part of the second direct platform, `browser-inline`, which the owner
ordered built from its output (`plans/direct-rewrite.md`). **The output is the specification**:
what a program compiles to is pinned by goldens taken from tea-inline
(`../reactivity-research/frameworks/tea-inline/`), under `tests/corpus/emit/inline/`,
`emit/release/inline/`, `build/bad/inline/` and `browser/inline/`, and this document holds only
what a golden cannot show — which facts the lowering takes from which analysis, and which programs
it refuses, with what. It grows one section per slice; section numbers are never renumbered
(CLAUDE.md rule 2), and a later change is a dated amendment in place.*

## 1. The platform

`platforms/browser-inline/` depends on `html` alone. It imports nothing of `browser`'s, of
`browser-tea`'s or of `browser-direct`'s — no `Rt`, no `Hosted`, no driver, no `core/Task`, no
`core/Dict` — and its runtime, `Inline.beni`, is beni over `Js`. Its markup lowering is `inline`
(`platforms/browser-inline/zig/`), a program lowering (`boundary.md` §9.4.6, version 1.6 on): a
program is compiled whole where its constructor is called, and there is no run-time renderer to
fall back on.

*Amended 2026-12-10 (#2804, the owner's Q4 on #966):* the platform's pages are checked against an
independent oracle, the test-only platform `browser-reference`, which shares nothing of this
platform's lowering or runtime: [`browser-reference.md`](browser-reference.md). From then on a
slice that teaches this lowering a construct teaches the reference too, or lists the pages that
hold it (§9 there).

*Amended 2026-12-11 (#2795, slice A10 of `plans/966-port.md`).* "Where its constructor is called"
holds in a function too, a platform's helper among them: `tests/platforms/gpu`'s
`GpuPage.program scenarios = Tea.element { … }` is compiled in `GpuPage`, and the function's
parameters are values its mount and handlers capture, as any closure's. A function whose parameter
holds a callback that may suspend has two bodies (`transparent-effects-proposal.md` §16.2), and a
program whose caller may suspend keeps only the suspendable one; its constructor's call there is
the program's site exactly as in the direct body. Before, the lowering looked for constructor calls
in direct bodies alone: the suspendable body called `Tea.element` as a function, which the build
had eliminated, and stopped with an internal error (108 of the 135 `browser/gpu/` pages); and a
`view` named through its suspendable body was never written. A scan for what a body holds now reads
every declaration either of whose bodies survived, and a declaration the program hook consumed that
code names through its suspendable body is written, as one named through its direct body was.

| Module | What a program may use |
|---|---|
| `Browser` | `Program`, `mountAt` |
| `Tea` | `Program`, `sandbox`, `element` — `browser-tea`'s signatures, so one source builds on both |
| `Cmd` | `Cmd`, `none`, `batch`, `perform` |
| `Sub` | `Sub`, `none`, `batch`, `map`, `on` — `browser`'s signatures; there is no `listen` |
| `Listen` | `on`, a listener on the window or the document |
| `Html` | `html`'s vocabulary, re-exported |

*Amended 2026-10-29 (§10, #1163):* `Tea` adds `Document`, `document` and `application`, `Browser`
adds `UrlRequest`, and the platform has `Browser.Navigation`. *Amended 2026-11-23 (§4):* `Cmd`
adds `afterRender`, `keyed`, `cancel`, `cancelAll`, `map` and `Policy`.

One program per page: `Browser.mountAt p id` mounts it at the element `id` names, and a program
not placed mounts at `document.body`. The runtime exports `run` and `stop` (`boundary.md` §9.4.5,
amended 2026-10-17).

*Specified 2026-10-29, not built (#1160):* a build of this platform may also write one page per
route, each the program's first render, which the program then takes over in the browser:
[`prerender.md`](prerender.md). It adds a string form of each view to the `inline` lowering
(§4 there), a hydrating mount (§6 there) and `Tea.application` with `Browser.prerender` (§7
there); a program that does not prerender is compiled as this document says, byte for byte.

## 2. What the lowering takes, and from where

The lowering re-derives nothing. Every fact below is an analysis's, through the markup lowering
interface:

| Fact | Analysis | Interface |
|---|---|---|
| the message keys, each key's arm, which bindings each key's writes reach | the write-set pass (`write-sets.md`) | `programKeys`, `programArm`, `programCalls`, `programHole` |
| what the subscription set is | the write-set pass, evaluating `subscriptions ρ` (§3) | `programSubscriptions` (version 1.14) |
| what each key's command is, and `init`'s | the write-set pass, evaluating the arm's result (§4) | `programCommand` (version 1.14) |
| whether a command's body may suspend | the checker's effect inference (`checker-v2.md` §26) | `programCommand` |
| whether a list is edited in place safely | the ownership checker, through the manifest's `"lists": "in-place"` | — (its refusals are its own) |

## 3. Subscriptions

The pass evaluates `subscriptions` applied to the model's root ρ, walking the platform layer's
functions (`Push.onPush`, `Interval.every`) as it walks the program's, and recognising the four
values of `Sub` by name. The set is the **flat list of `Sub.on` declarations** the value is made
of, in order: `batch` concatenates, `map` composes its function onto each declaration's tagger,
`none` is no declaration.

- **The set must not depend on the model.** A value whose shape, or any declaration's key, reads
  ρ is refused (§5, class 3): a set that changes needs the subscription diff, which is slice S4's.
- **A key is a constant**: a literal or a constructor of constants, whatever the module it is
  written in. Two declarations with equal keys are **one resource**, merged at compile time: the
  first one's `start` runs once, and each value it sends goes through every declaration's tagger,
  in declaration order (`boundary.md` §9.8.5's rule, decided when the program is built).
- **A tagger resolves to a key.** Applied to a fresh payload π, the tagger must give a constructor
  of the message type each field of which is π itself. Its key is the leaf of the program's key
  tree whose steps that message satisfies: a step naming the constructor, a default step whose
  constructors include it, or no step at all (a message type `update` does not split, one of one
  constructor among them). The value the start sends then calls that key's handler directly — no
  message is made. A tagger that gives no constructor of the message type is refused (§5, class
  3); one whose key splits further, on the payload's own shape, is a limit of the compiler (§5,
  class 4), since only the handler could tell. *Amended 2026-10-29 (§10.3):* one whose tagger is a
  constructor of one field reaches its key through the dispatcher, as the message, and is compiled.
  *Amended 2026-11-09 (#2258):* "no message is made" holds only for a key whose last step names the
  constructor, whose handler takes the constructor's fields. A key of no step, or of a default step
  last, takes the message itself (`Program.Key.fields`), as an event's handler of that key does, so
  the value reaches it as the message the tagger makes of it — `send(handler, Got(v))`, still with no
  dispatcher (`boundary.md` §9.4.6, version 1.25). Before, the value went to such a handler bare,
  and an `update` that matched the message in its parameter (`update (Got s) model`) or read it in a
  default arm read a field of the value: `undefined` in a development build, where a constructor of
  one field is an object, and right only by chance in release, which unboxes it.
- **`start` must not suspend**: `Sub.on`'s `start` is `sync`, so the checker refuses one that
  does, before the lowering sees it. *Amended 2026-12-31 (#2519):* the remover it returns is `sync`
  too, since `stop` calls it and waits for nothing.

Each declaration compiles to the start applied to a send that enters the dispatch guard with the
key's handler; what it returns, the remover, is one of the program's disposers (`stop`).
*Amended 2026-10-24 (#936, c7):* the remover is handed to `own` where the start returns it, with no
name of its own, and the send of a key one declaration starts is the runtime's `send` call as the
send's value — `own(start(v => send(handler, v)))`. `send` gives `undefined`, as the block did, and
no start reads what its send gives; a key two declarations share keeps one statement per
declaration, in declaration order.

*Amended 2026-11-23 (#2632, part of #966): a set that depends on the model is compiled.* The
first rule above, *the set must not depend on the model*, is withdrawn. When the pass answers that
the set reads ρ (`Program.Subscriptions.model`), the lowering compiles `subscriptions` as code
(`programField`) and the runtime diffs the set with `browser-tea`'s meaning (`boundary.md`
§9.8.5; `Tea.settle` is the reference):

- **When the set is made.** At the mount, after the first pass, and in a key's handler only when
  the key's writes conflict with what `subscriptions` reads — the anchored reads of its result,
  the taggers' captures included (`write-sets.md`, amended 2026-10-14; `programSettles`) — after
  the write pass and before the key's command. Never from an identity check of the model or of
  the set (`CLAUDE.md` rule 8): a write the program makes in place changes no reference. A read
  the pass cannot anchor reads ρ, so every key makes the set again. `browser-tea` makes it once
  per render; here every dispatch renders, so that is once per dispatch that writes what it reads.
  *(Amended 2026-12-27, #3255: after the key's command, and at the mount after `init`'s command;
  §4, the amendment of that date.)*
- **The diff.** A declaration's identity is its key — the key's type and that type's `compare`
  (`Hosted.compare`, `boundary.md` §9.8.3) — and two declarations of one key are one resource,
  as for a fixed set. A key that left is stopped at once: what it sends from then on is dropped,
  its listener is removed, and its fiber is cancelled from a fiber of the program's scope. A key
  that stayed keeps its listener or its fiber, started by the declaration it arrived with, and
  takes the taggers of its current declarations, in declaration order. A key that arrived starts,
  with its first declaration's body or listener; keys arrive in the order of their first
  declarations (`browser-tea` starts them in key order). A body's fiber is spawned in the diff and
  first runs at the scheduler's next turn *(amended 2026-12-27, #3255: the spawn is queued behind
  the dispatch, after the command's; §4)*; a listener is added in a microtask the diff queues,
  inside the dispatch guard, so it never hears the native event whose message made the set (a
  keydown that turns on a keydown subscription; `browser/inline/SubscriptionSameEvent`), and a
  key that left before then never adds it. A start that throws is a defect, as in a handler.
- **A value.** A value a key's body or listener sends is applied in a dispatch of its own, or
  queued behind the dispatch that runs (§6): each tagger of the key's declarations current when
  it is sent makes a message of it, each a dispatch of its own, through the dispatcher, as
  `browser-tea`'s relay does. A message of a key that left before it was applied is dropped, also
  one queued behind the dispatch that stopped the key (`SubscriptionQueuedStop`). No
  handler is chosen when the program is built, so the tagger rules above — a key per tagger, one
  field — do not apply to such a set.
- **Where `browser-inline` differs from `browser-tea`.** Each value is sent while its event is
  dispatched, as for a fixed set, where `browser-tea` queues it for the scheduler (`boundary.md`
  §9.8.5, point 2), and a listener is added in a microtask rather than in the scheduler's queue
  (point 1). And a key is stopped in the dispatch that wrote the model it left, where
  `browser-tea` settles once per render: a body that sends several values in a row loses those
  sent after the message that removed its key, which `browser-tea` delivers when they were sent in
  the same render. A program sees the first difference only in the order of a value against a
  fiber's work or an after-render push.
- **Stop and defect.** The page's `stop` and a defect stop every live key: each is closed and its
  listener removed; at a defect the program's task roots are closed too, which cancels the fibers
  (`boundary.md` §9.8.5 point 5, §9.8.14). *(Amended 2026-12-10, #2616: the roots are closed by
  core's teardown, which a defect starts with `Task.shutdown` (§6), not at once in the guard.)*
- **Pay for what you use.** A page whose set does not read the model is compiled as above, byte
  for byte, and ships none of the diff (`emit/release/inline/SubscriptionsFixedSet`). Only
  `Sub.listen` makes a `Hosted.Waits`, so a page whose model-dependent set only listens ships no
  fiber code for it: every step that spawns or cancels a fiber is in a `Waits` arm.
- **What stays refused.** A set the pass cannot read and that does not read the model, and a
  fixed set's tagger that gives no constructor or splits on its payload, keep the refusals of §5.
  A `Tea.application` whose set depends on the model is refused, class 1: its set also holds the
  navigation subscriptions `onUrlRequest` and `onUrlChange` (§10.3), which only the pass adds to a
  fixed set, and `Browser.Navigation` imports the runtime, so the runtime cannot add them.

*Amended 2026-12-10 (#2792, slice A7 of `plans/966-port.md`): a fixed set whose values no key
chosen when the program is built can take is made where the page runs.* The rule above that keeps
two refusals of §5 for a fixed set is narrowed. A set that does not read the model and that the
pass answers as one of these two is compiled as a set that depends on the model is, with the same
meaning (`Emit.runtimeSet`): `subscriptions` is compiled as code, its field is not cut, and every
value goes through the dispatcher as the message its tagger makes of it.

- **A tagger whose key the pass decides only from the value** (`Subscriptions.limit`): it wraps
  the value in a constructor of its own (`λv → Pushed (Box v)`), or tags it with a constructor
  of more than one field (`Heard "alpha" _`, `Http.track "boot" (Progressed "boot" _)`). The
  tagger is the program's own code, applied to the value at run time; no handler is chosen when
  the program is built, so §3's rules for a tagger (one key, one field) do not apply.
- **A set the pass cannot read** as `Sub.on` declarations of constant keys
  (`Subscriptions.unknown`): a key that is not a constant (`WebSocket.listen "/a" [] A`, whose key
  holds a list), or a set the pass's caps cut. The set is the value `subscriptions` gives, made at
  run time, whatever its shape.

The set is made at the mount, after the first pass, and again only by a key whose writes conflict
with what `subscriptions` reads (`programSettles`): a set that reads nothing of the model is never
made again, and its listeners and fibers live until the page stops; a set whose reads the pass
could not anchor reads the model, and every key makes it again. The difference from a fixed
set is the run-time set's (above): a listener is added in a microtask, not at the mount. A page
pays the diff only when it has such a set; every page that built before builds to the same bytes.
What stays refused: a tagger that gives no constructor of the program's message (§5, class 3,
`TaggerChooses/`), and either shape in a `Tea.application`, whose set the pass alone gives its
navigation subscriptions (§10.3): its class-4 texts are unchanged. `build/bad/inline/TaggerNoKey/`
builds and is withdrawn into the page `browser/inline/TaggerWraps`. Pages copied from
`browser/tea/` with their transcripts: `HttpTrackInit`, `TypedKeys`, `WebSocketEquality`.

*Amended 2026-12-30 (#644): a direct send needs a tagger proven total.* The rule *a tagger resolves
to a key* reads the tagger's constructor by applying it to π when the program is built, and the
direct send then calls no tagger at run time. That is exact only when calling the tagger would
change nothing: before, a tagger that logged (`choose v = _ = Debug.log "tagger" v; Tick`) had
its log dropped at every value, with no error. A declaration's taggers — the tagger and each
function a `Sub.map` composed onto it — must each be proven total (`transparent-effects-proposal.md`
§14.9): a constructor; a declaration whose total bit the checker set; or a lambda or local function
whose body calls only constructors, declarations proven total and local functions whose bodies are
proven so and that reach no call of themselves, compares only by a primitive or such a declaration,
and reads only declarations proven total (`Writes.bodyTotal`, a conservative subset of
`check/Totality.zig`'s walk but for a write in place, which it takes, amended 2026-12-31 below: a
call of a function it is handed is no proof). A set with a tagger not proven so is `Subscriptions.effect` and is
made where the page runs, as `limit` is, so the tagger is the program's own code, applied to each
value; a `Tea.application` refuses it, class 4 (interface 1.54's `tagger_effect`). A set whose
taggers are all proven builds to the same bytes as before. The refusals of the rule above still come
first: a tagger that gives no constructor is class 3 even when it has an effect. Page:
`browser/inline/StaticTaggerEffects`, against `browser-tea`'s transcript; a tagger whose local helper
is proven keeps the direct send, `emit/release/inline/SubscriptionTaggerHelper`.
*Amended 2026-12-31 (#3468): the direct send asks whether leaving a tagger out can be seen, not
whether it is total.* `bodyTotal` read a record update as total, while the checker's walk has not
since #3460 (§8.2, amended 2026-12-31), so the sentence above, *a conservative subset*, was no
longer true. The two walks ask different questions. The checker asks whether a call may be run
ahead of its branch or again, and a write in place may not. The direct send runs the tagger never,
and asks whether leaving it out can be seen: a write the ownership checker accepts edits a value
nothing else holds, so a write left out is not seen. Both read one list of such writes,
`Dispatch.writesInPlace` (outside core, a record update and a list `++`): Totality calls them not
total, and `bodyTotal` takes them and asks the rest of the body as before. So a lambda or a local
function that updates a record or appends to a list with `++` keeps the direct send, a `++` newly (it was
refused, and a `Tea.application` with such a tagger was class 4; `browser/inline/ApplicationTaggerRecordUpdate`,
`emit/release/inline/SubscriptionTaggerRecordUpdate`). It is not `mayHaveEffect`'s answer (§8.2,
*Any other `let` of the body*, amended 2026-12-31), which takes a value that may not end: a value
the markup lowering evaluates at least once meets the hang where the program does, and a tagger
never called would drop it, as an argument no binding evaluates would (§8.4, amended the same day).
A tagger that logs or may throw is still called with each value (`browser/inline/TaggerRecordUpdate`,
`emit/release/inline/SubscriptionTaggerTodo`). A declaration tagger is still read by its total bit,
so one that updates a record is not proven, as since #3460, and a call of a core list writer by
name (`List.append`, `List.push`) is no proof either. Such safe taggers are still called, and in an
application they are still refused, as before (#3514).
*Amended 2026-12-31 (#3514): a declaration is proven as a lambda is.* The sentence above is
withdrawn. A declaration — the tagger itself, or one a tagger's body calls, by name or as a method —
is proven when the checker set its total bit, or when it is a `foreign pure`, or when it is a
function (parameters, or a lambda) whose body `bodyTotal` proves (`Writes.declProven`). The checker
calls a declaration not total that writes in place (`Dispatch.writesInPlace`, and core's writers by
name, `Totality.isCoreWriter`), for the question it asks; leaving its call out is not seen, as
above. Core's writers are proven so by their bodies: `List.push`, `List.append`, `List.set`,
`Dict.insert` are `Js.pure` bodies, `foreign pure` rows or calls of them, and a writer that calls a
function it is handed (`List.update`, `Dict.update`, a `sortBy`) is not proven. A declaration that
reaches itself again is no proof, as a recursive declaration is none to the checker, and a walk
256 declarations deep is no proof either, a resource limit. A call of a declaration with no
parameters whose value is no lambda is called through what it evaluates to, and is no proof. Reads
of a declaration still need its total bit. Page: `browser/inline/ApplicationTaggerDeclWrites`, an
application whose declaration taggers update a record, call `List.push` and call a helper that
updates a record, and whose lambda calls `List.append`: each was class 4.

## 4. Commands

A polymorphic command body is checked with the actual synchronous sender and
its captured values. An unresolved call remains refused; a known suspension runs (see below).

The pass evaluates each key's arm — and `init` — to its `model × Cmd msg` result and reads the
command half, recognising `Cmd.none`, `Cmd.batch` and `Cmd.perform` by name:

- `Cmd.none`, and a `batch` of nothing but `none`, is **none**: the handler writes no code for it;
- a `perform` whose body cannot suspend, by the checker's answer at that call, **runs**: after the
  handler's write pass, in the same dispatch, through the guard's queue (`boundary.md` §9.8.4,
  amended 2026-10-17);
- a body that may suspend **runs** too, as a fiber through `Hosted.job`, and its reply is dispatched after
  the turn that sends it (`browser/inline/WrappedSuspendingCommand`, `SuspendingAnyCommand`). *Amended 2026-11-18,
  the owner:* it was refused (§5, class 2); `browser-inline` keeps running command bodies that may
  suspend, as `boundary.md` §9.8 amended on 2026-11-10 records. *Amended 2026-12-31 (#2861):* this
  item said that the reply is dispatched when the body sends it, and the code does not do that. **A
  fiber's send is queued behind its turn.** A turn is one drain of the scheduler, which resumes the
  fibers that are ready (at most 64 resumptions), and `Task.onTurn` wraps it in one dispatch
  ([`browser-capability-base.md`](browser-capability-base.md) §9, *Dom — built 2026-11-10*). So a send
  made in a turn is a send made while a dispatch runs, and it waits in the guard's queue (§6). When
  the drain returns, the queued messages are applied in the order they were sent. Code that follows
  the `send` in the same turn, in that body or in another fiber, thus runs before the message's
  `update`. Pages: `browser/inline/DebouncedSearch` (`got: "abc"` is logged after the body's
  `release abc`) and `browser/inline/SyncCommandOrder` (after the click on `#fibers`, the messages of
  the three bodies are applied after the last line of all three);
- a command the pass cannot read as one of these is refused (§5, class 4). *Amended 2026-10-29
  (§10.4):* the pass reads `init` and each key through the platform's functions, so a command a
  layer makes (`Navigation.pushUrl`) is read as its `perform`.

*Amended 2026-11-10 (`browser-capability-base.md` §9, *Dom*; interface 1.29).* The pass also
reads `Cmd.afterRender` (`Lowering.Effects.after_render`). Its body is `sync`, so it **runs**: in
the runtime it is queued exactly as a `perform` that cannot suspend, after the write pass that shows
its model, in the same dispatch. That point is this platform's after-render phase: the page is
written inside the dispatch, so nothing is left to patch. `Dom.rendered` in a fiber waits until the
scheduler's drain that runs it, and with it the dispatch, has returned. A prerendered `init` may
return it, staged as a `perform` is (§4.2 of the base design).

*Amended 2026-11-23 (#966): two more commands are read; keyed ones are not compiled yet.* The
`browser/tea` pages whose `update` stops at this refusal had commands of four shapes. Two of them
are read now (`write-sets.md`, amended 2026-11-23):

- **An arm that never returns** — `Debug.todo`, alone or under `Log.annotate` or `Task.bracket` —
  has no command and writes nothing. ⊥ joins as nothing, so the key's command is the command of its
  other arms. The handler calls the arm, the arm throws, and the defect stops the page (§6).
- **An arm inside `Task.bracket` or `Task.onExit`** has the command and the writes of its use or
  its work, because the bracket answers that value.

Two readings are now stricter, because each one made a build that misruns. An alternative the pass
cannot read makes the whole command unread, also beside an alternative that suspends. Before, the
suspending alternative was taken as the whole command, and a keyed alternative failed when it ran.
And only `[]` is an empty batch. A list that the pass lost while it substituted a helper's summary
(`List.push cs …` inside a helper) is unread. Before, it was read as `[]`, and no command ran.

The third shape is `Cmd.batch` of a `List.map` whose callback makes a command. It waits on #2617.
The pass reads it correctly, but the lowering then sends a field that the same arm writes in place
with its new value, from a body nested in the callback. It stays refused, class 4, like a batch
that a fold builds.

*Amended 2026-11-23 (#2641): the third shape is read.* #2623 fixed #2617: a nested closure's
eager read of a captured field is made where the outermost closure is made, in the arm, before
the store. So the pass reads `Cmd.batch (List.map xs f)` again when `f` answers a command
(`write-sets.md`, the amendment of that date): the bodies of each alternative of `f`'s command,
once, whatever the length of `xs`. Each body sends the value the field had when `update` was
called, at every depth it is read from (`browser/inline/BatchMapOldValue`: one, two and three
closures deep, a nested field, and the model's own list mapped in the arm that replaces it
with a copy it pushes onto).
`List.indexedMap`, `concatMap` and a fold that builds the list stay refused, class 4
(`build/bad/inline/CommandFolded`), and so does a list that a helper's summary lost
(`CommandHelperList`). Pages: `CommandsOverModelList`, and `SettlesManyFibers`,
`RespondSettlesEachChunk`, `AdvanceSettlesEachTimer` and `HttpFailures` (whose `update` also
reads its message through a wide constructor, §8.7), copied from `browser/tea` with their
transcripts. With this reading, no `browser/tea` or `browser/dom` page stops at *"the write-set
pass could not read this command"* any more.

The fourth shape is `Cmd.keyed`, `Cmd.cancel`, `Cmd.cancelAll` and `Cmd.map` (#2615). A keyed
command needs a table of the bodies that run under each key, with `Restart`'s cancel-and-wait,
`Queue`'s wait and `Ignore`'s skip, and the runtime does not have one. Until it has, a program that
makes such a command is refused, class 4. The message names these functions, and names
`--platform=browser-tea` as the build that compiles the program.

*Amended 2026-11-23 (#2615): keyed commands are compiled; interface 1.33.* The paragraph above is
superseded. A program may use `Cmd.keyed`, `Cmd.cancel`, `Cmd.cancelAll` and `Cmd.map`, with
`browser-tea`'s meaning (`boundary.md` §9.8.2–§9.8.4; `Tea.beni`'s command table is the reference).

- **The pass** (`Lowering.Effects.keyed`, `write-sets.md`, amended 2026-11-23) reads `Cmd.keyed k
  policy body` as `body`, with the body's class, as it reads `Cmd.perform body`: the key and the
  policy are the runtime's. `Cmd.cancel k` and `Cmd.cancelAll` are work with no body: a command made
  only of them **runs**, so the handler calls `commands`. `Cmd.map cmd segment tag` has `cmd`'s
  bodies. A command chosen where it is made — an `if` inside `Cmd.batch` or as `Cmd.map`'s command
  — has the bodies of all its alternatives; one alternative that is unread still makes the whole
  command unread.
- **The table.** `Inline.commands` keeps, per program, the bodies running under each key path,
  sorted by path with the path's `compare`. An item changes the table where `commands` reads it, in
  the command's order, so a later item of one command sees what an earlier one did. The body
  itself starts as an unkeyed body does (above): one that never waits runs in the dispatch, after
  the items queued before it; one that may wait is spawned there, in its item's order, and first
  runs at the scheduler's next turn, after every body of the dispatch that never waits. Each body
  sends through an outlet of its own.
  - `Restart` closes the outlets of the bodies running under the path at once, then starts the new
    body in a fiber that first cancels them and waits for their cleanup;
  - `Ignore` drops the new body while one runs;
  - `Queue` starts it in a fiber that first waits for the running ones to end, and keeps them
    under the path beside it, so a later `Restart` or `Cmd.cancel` reaches every body queued
    there (`boundary.md` §9.8.2: the fibers not yet ended, per path);
  - `Concurrent` adds it beside them;
  - `Cmd.cancel` takes the path's entry out of the table, and `Cmd.cancelAll` every entry whose
    path is longer than its prefix and starts with it — the keys of the component and of those it
    maps in, not the key of the parent that equals the component's segment; each closes the
    outlets at once and cancels the fibers in a fiber spawned behind them;
  - `Cmd.map` puts its segment in front of each item's path when the command is made (`Cmd.mapItem`),
    so a child's keys never meet another instance's, and a child's `cancelAll` stops only its own.

  `browser-tea`'s table differs in two points: its `Queue` keeps only the new body under
  the path, and its `cancelAll` also takes the entry whose path is the prefix. Both contradict
  `boundary.md` §9.8.2 and `Cmd`'s documentation (#2627). Page: `browser/inline/KeyedChains`.
  *(Amended 2026-12-31, #2627: `browser-tea`'s table does the same as this one in both points.
  Pages, on both platforms: `QueueKeepsOlder` and `CancelAllKeepsParentKey`.)*

  A body that never waits runs in no fiber, as an unkeyed one does: it is *running* from the
  item that queued it until it has run, in the same dispatch. So two such bodies under one key in
  one `update` meet as on `browser-tea`, and two in two dispatches do not: the first has run when
  the second is read. Under `Restart` or `Queue` of a key whose running body is in a fiber, a body
  that never waits starts in a fiber of its own, since only a fiber can wait. A body cancelled
  before it first waits runs to that wait, and one that never waits runs to its end; their sends are
  dropped. Pages: `browser/inline/KeyedBatch`, `KeyedMap`, `Policies`, `SyncKeyedPolicies`,
  `DebouncedSearch`.
- **Pay for what you use.** Only a `Keyed` or `KeyedNow` item reaches the table, a `Cancel` or a
  `CancelAll` the code that empties it, and only a `Keyed` item a run in a fiber; every step that
  spawns, waits for or cancels a fiber is in that run's `case` arm (`backend.md` §9, *A `case`
  arm on a constructor nothing builds*). A program that makes no keyed command ships none of the
  table (`emit/release/inline/CommandMapNoKeys`); one whose keyed bodies never wait ships no fiber
  runtime (`emit/release/inline/KeyedNowOnly`). Measured 2026-11-23, release, brotli 11: a page of
  one keyed `Restart` body that never waits, a `cancel` and a `cancelAll` is 1 679 bytes against
  705 for the same page with `Cmd.perform` and no cancellation; with a body that waits, 3 129
  against 2 274. `browser-tea` builds them in 4 459 and 5 194.
- **A defect** stops the page as before (§6): the program's scope is closed, which cancels every
  keyed fiber; the table is not read again. *(Amended 2026-12-10, #2616: the teardown is
  `boundary.md` §9.8.14's, with its deadline and `update`'s finalisers, for keyed bodies as for
  any other (`browser/inline/DefectReleaseRunning`); §6.)*
- A prerendered `init` (`prerender.md`) that returns a keyed command is still refused: the staged
  command reads `Cmd.none`, `batch`, `perform` and `afterRender` only.

*Amended 2026-12-27 (#3255): the order in which a dispatch spawns its fibers.* A dispatch spawns
the fibers of its command before the fibers of the subscription keys its set starts. Then the
command's bodies first run before those keys, at the scheduler's next turn, and when a command's
timer and a key's timer fall due at the same instant, the command's message comes first. This is
the order of `browser-tea` and of `browser-reference` (`browser-reference.md` §5, amended
2026-12-27). There, `update` returns the command and its bodies are spawned at once, before the
view and the subscription diff. Before this amendment, `browser-inline` spawned a key's fiber in
the diff, which ran before the command, and queued the command's bodies behind the dispatch. A
command's sleep of 30 ms and a 30 ms `Time.every` turned on by the same `update` then gave the
tick first. The rules, in the order of a dispatch:

- **The handler** writes the model, runs its write pass, sets the title, queues its command
  (`commands`), and then makes the set again (§3). Before, the set was made before the command.
  No step of `commands` runs a body or sends a message: it queues each body, changes the key
  table and closes outlets. Thus the order changes no value that the page shows. It changes only
  the order in which fibers are spawned.
- **The mount** queues `init`'s command after the first pass and the title, and before the
  subscriptions start, the fixed set and the set that depends on the model alike. On a hydrating
  application it is thus queued before `arrived` too (`prerender.md` §6.5, §7.3, amended the same
  day): a body of `init`'s command that never waits runs before the `onUrlChange` message's
  `update`, where it ran after it before.
- **Every fiber spawn is queued behind the dispatch, in the order of the dispatch's steps.** A
  command's bodies are queued in item order, as before (above, *The table*). A key's fiber, and
  the fiber that cancels a key that left, are queued too, where the diff reaches the key. Before,
  they were spawned in the diff itself. A fixed set's body (`startWork`) is queued at the mount.
  So the spawns of one dispatch are the command's, then the set's. A message that was queued
  before them, such as a message from a second tagger of one value, is dispatched before them,
  and its own spawns come after them: the order of the spawns is the reference's. Its `update`
  runs before them, where the reference runs it after them; a fiber not yet run has done nothing,
  so a program cannot see that.
- **A key that leaves before its turn comes**, in a message queued before its spawn, is still
  spawned, and the canceller its leaving queued behind the spawn cancels it, as on the reference:
  the body runs to its first wait, and what it sends is dropped, since its cell is closed at once.
- **A listener the diff adds** is added in a microtask (§3), in the same place against the
  fibers as before. A key's fiber spawned in the diff queued the scheduler's turn there, so a
  listener of a later key was added after that fiber first ran, and a listener with no such
  fiber before it, before the turn a command's spawns queue. So the runtime counts the spawns of
  subscription fibers queued behind the dispatch and not yet run: with one ahead, the listener's
  microtask is queued behind it too, and with none, at once in the diff. A body that fires an
  event before its first wait does not reach the listener of a later key, as on the reference
  (`browser/inline/TieListenerAfterFiber`), and a tracked command's first `Sending` still finds
  a `track` the same `update` declares, as `boundary.md` §9.8.19 (c) asks
  (`browser/inline/HttpTrack`, `HttpTrackInit`). The reference queues every such microtask after
  the command's turn and loses that value. Which order the documents mean there is #2926's open
  question; this amendment does not decide it.
- **What this does not change.** The rules above are about spawns. The order of a body that never
  waits against a message queued before it, from a second tagger of one value, is #2925's, and is
  as before.
- **The program's scope is reached where it was** (`taskScope`, at the diff and at `startWork`),
  and only the spawn waits. So the mount registers the scope's closing in the same order as
  before, and `stop` runs the same undo steps in the same order.
- **Pages:** `browser/inline/TieCommandBeforeSubscription` (the pair a sweep of random pages found,
  #3255), `TieInitCommandBeforeSubscription` and `TieFixedSetInit` (the mount, with a set that reads
  the model and with a fixed set), `TieAfterRender` (an after-render body, a body that waits for the
  page and then sleeps, and one that sleeps), `TieCommandKinds` (a `perform`, a keyed `Restart`
  body, a `task` and a keyed `Queue` body beside one clock key of two declarations: item order, then
  the key, then its taggers in declaration order), and `TieHttpCommands` (two requests of one
  command, in item order, which was already right), and `TieTwoTaggers` (one tick through two
  taggers: a key that leaves before its turn runs to its first wait, and a key started by the first
  message is spawned before the second message's command), each run against the reference too,
  and `TieListenerAfterFiber` (a body that fires an event before its first wait, and a later key
  that listens for it; its platform is the page's own, so it has no reference run).

## 5. What the lowering refuses

*Amended 2026-11-10 (the owner).* A subscription may drop its value with a tagger
returning a constructor with zero fields (`λ_ → Tick`). Call that handler with
no arguments, including when update does not inspect its message. Zero-field
and direct single-payload taggers are supported. The existing two-or-more-field
compiler limit retains its text; other field-count mismatches name both the
tagger's count and the selected handler's count.


Strict, not coarse: what the lowering cannot compile exactly is a build error, `not_implemented`,
at the program's call or at the construct, and never a fallback. Each message says which class it
is, what the cause is, and what to write instead. There are four classes, of two kinds.

*Amended 2026-10-17, the owner's refusal taxonomy.* **Compiler limits** — classes 1, 2 and 4 — are
temporary: every such message begins *"A limit of the compiler"*, may say *"yet"*, and is closed by
the slice in its area (a suspending command, a set of subscriptions that changes, `lazy`, an
analysis cap). **Language rules** — class 3 — are permanent departures from Elm, and their text
never says *"not yet"*: an opaque `update` or `view`, a tagger that gives no message constructor, a
markup site that cannot be numbered, a `*` key that is not a declared `replace`, and, from S2, a
structural write to a `List` of rows, whose error names `Dict.update`: **`Dict` is the keyed
collection** (#294). The messages keep the split between an idiom to write instead, a value meant
to be global, and a cap of the compiler.

*Amended 2026-10-17 (the owner): a `*` key is one of three.* A `*` that comes from lost precision —
a cap of the write-set pass cut the key, or the pass wrote the whole model as an approximation: an
opaque call's result, an application through a parameter, a record of a type it could not read
(`write-sets.md`, amended 2026-10-18, `Write.lost`) — is a limit of the compiler, class 4, to be
closed. Only an exact inferred write of the whole model, when its type is a record of more than
one field, with no declared `replace`, is the language rule, class 3: the rule forbids a write
that hides which fields changed. A model that is a single value — not a record of several fields,
by its type — hides nothing: it is written exactly, and accepted.
(`Program.Key.star_kind`, `boundary.md` §9.4.6 1.15; §8.7.)

1. **Not compiled yet** (a compiler limit) — a construct a later slice of
   `plans/direct-rewrite.md` §5 adds (S1: events and holes beyond the one text binding; S2:
   `For`; S3: a `view`'s `let`s; S4: a set of subscriptions that changes — moved here from class 3
   on 2026-10-17 — `Show`, branches). The message says *"A limit of the
   compiler: … does not compile … yet"* and what to write instead; it names no slice and no
   plan, which are this document's and not the user's.
   *Amended 2026-11-23 (#966):* branches are compiled as branch regions (§8.2, *A branch
   region*); what a region refuses stays in this class.
   *Amended 2026-10-25 (S2's design pass, §9; not built):* S2's `For` is a `For` over a `Dict` that
   a root holds (§9.1); the `For` shapes §9.6 lists stay class 1, and an edit by key of the rows of
   a keyed `For` over a `List` is class 3 (§9.6, D2).
   *Amended 2026-10-17 (the owner's D-b and D-d, S1's design pass):* an `if` whose other arm is
   `<></>` is S1's, an eager `when` (§8.2), and no longer S4's, which keeps a branch of any other
   shape and `Show`; a `view`'s `let` read by one hole is S1's, substituted into the hole, and one
   read by several holes stays S3's.
   *Amended 2026-10-19 (the owner: both are S1's, for big-component; S4 is lifetime only):*
   markup **held in data or chosen at run time** — a markup value stored in the model or a
   record, passed to a function that decides where it goes, returned by a function whose body the
   compiler cannot see — stays class 1. Two shapes of static structure move into S1: a **view
   helper** of the program's own module, a function whose body is markup, called from the `view`
   in a hole (`{part1 model}`), written in place in a context of its own (§8.4); and a **`case`
   in markup** whose arms are each one element or `<></>`, written as eager `when`s, one per
   element arm (§8.2).
2. **Needs the task kernel** (a compiler limit) — no longer a refusal. *Amended 2026-11-18, the owner:* a
   command whose body may suspend is accepted and runs as a fiber (§4; `boundary.md` §9.8, amended
   2026-11-10), so no build ends in this class today; its number stays, and a limit of the same kind
   that is found later may take it.
3. **The program's shape** (a language rule) — what the platform's model does not express, with
   what to write instead: a program record or `view` computed when the page runs, a tagger that
   gives no message constructor of the program (*"… tag the value with a constructor of the
   message that takes it …"*). A tagger that gives a constructor whose key the analysis splits on the
   payload's own shape (`Pushed (Box v)` with `update` matching on `Box`) is class 4, not 3:
   the program is valid.
4. **A limit of the compiler** — a fact the analysis did not give, or code the compiler cannot
   write where the lowering needs it. The message says *"a limit of the compiler"*, so it is never
   read as a rule of the language, and names what would lift it.
   *Amended 2026-11-05 (#1176):* an event of the program's own markup whose handler value names no
   key when the program is built — a function of the event, a message the model holds — is no
   longer of this class: its message goes through the dispatcher (§8.3). One of another module's
   markup still is (§8.7).
   *Amended 2026-11-24 (#2063):* one of another module's markup goes through the dispatcher too
   (§8.4, the amendment of that date). Three narrower cases of it stay of this class (§8.7).

*Implementation specified 2026-10-30: scalar String class attributes.* The checker already
records whether an attribute is its declared String form or a class list
(`language.md` §11.19; `Item.class`). A vocabulary row carrying `classes` does
not by itself make every use a list. Inline accepts its `.string` form:
constants use existing HTML attribute escaping, and changing values use
`setAttribute` on the existing DOM node only when `getAttribute` differs from
the desired String, preserving §8.2's binding compare. Target and desired value
are each evaluated once. An empty String retains an empty
attribute; no value is discarded or reinterpreted as a class list. Native
attribute operations avoid assuming `className` is a String property. This
implementation accepts currently supported HTML shapes; the existing SVG/MathML
element refusal remains unchanged, and no Inline SVG support is claimed.
The existing read-set/write guards, initialization and source evaluation order
remain in force. `raw`, style attributes carrying `styles`, and actual
`.class_list` values remain their separate existing compiler limits. This adds
no grammar, vocabulary, runtime escape or alternative class semantics.
*Amended 2026-12-10 (#2789):* the SVG and MathML refusal is lifted (§8.2, *SVG and MathML*); a
scalar `class` on an SVG element is the same `setAttribute` binding, never `className`.
*Amended 2026-12-11 (#2793):* `raw` compiles (§8.2, *raw HTML*), and so do templates under
Trusted Types (§8.2, *templates under Trusted Types*).

## 6. The release ledger (`plans/direct-rewrite.md` §8, as the owner decided for S0)

- **The dispatch guard and the mid-dispatch send queue are kept** on every page: a defect stops the
  page (`try … finally`, no `catch`), and a send made while a dispatch runs is queued.
  *(Amended 2026-12-10, #2616.)* A defect tears the program down as `boundary.md` §9.8.14 says, in
  both builds: the guard's cleanup sets `dead`, shows the development crash screen and calls
  `Task.shutdown deadline` (1 000 ms), which runs nothing then; core's teardown, a macrotask after
  the host has reported the throw, closes every root scope, runs the finalisers a throw left outside
  any fiber (`update`'s, §9.8.14 (d) step 4) and cuts cleanup that waits past the deadline. A cut,
  in a release build as in development, is one `console.warn` line, *Cleanups cut short while
  stopping:*, and in development also a line of the crash screen, which also lists each
  cleanup that throws under *While stopping, cleanup also threw:* until the teardown ends
  (§9.8.14 (f), (g)). Before, the guard closed the program's own
  roots at once and nothing else, so those three were missing. A build that makes no fiber and
  queues no `soon` work keeps nothing of it.
- **The mount fault is development's.** A development build marks the mount node (`$$root`) and
  throws *"cannot mount at …"* for a node that is missing or already holds a program. A release
  build ships neither; a missing node still fails **inside the dispatch guard**, so the page stops
  as for any defect, without prose, and no `TypeError` escapes the entry unguarded.
- **No message object, no `switch` and no error prose in release** for what S0 compiles: a key's
  handler is called directly. A pushed value decoded with `Schema.read` whose `Err` payload is
  never read is a validator (`schema.md` §6, amended 2026-10-17), built for `read`: it makes no
  issue and ships no prose. The decoder's own tag test is still a `switch` over the literal tags
  (`schema.md` §6's table), which the golden shows.

## 7. Lifted pieces: another module's code at the program site

*Added 2026-10-17, the owner's decision (option 2 of the S0 report's wall).* A program site — the
mount and the handlers the lowering writes in the module that calls the program's constructor —
needs code that is written in other modules: a subscription's start is a lambda inside a layer's
`Push.onPush`, which calls that module's private `detail`. The compiler lowers each module on its
own, in parallel, so the program module cannot write that code itself.

**The mechanism.** Each module lowers its own pieces, as exported top-level functions, and the
program site calls them.

- **Which pieces.** The write-set pass, which already runs over every module, serially and
  deterministically, before the modules are lowered, says which: for S0, every subscription start
  that is a lambda (§3). The set is general: S1's per-key arms of `update` are pieces of the same
  kind.
- **What a piece is.** `<Module>$<declaration>$$lift$<n>`: the lambda, lowered in its own module
  where its declaration's other code is, as a function of the locals of that declaration it reads
  (its captures), whose value is the lambda; a piece with no captures is the lambda itself. `n` is
  how many lambda instructions of its declaration come before it in `Bir`'s order, which writes an
  expression's operands before it — post-order, so a lambda nested in another counts before the
  one around it: the name never names an instruction index, so it does not move when other code
  of the module does (CLAUDE.md rule 5).
- **What the program site knows of it.** Its name and its captures, in order — never its body. The
  program module still lowers in parallel with the others. At the program site each capture is the
  value the pass found for it, which must be a literal (`Interval.every 1000` captures `1000`);
  a piece that captures anything the program site cannot write is refused as a limit of the
  compiler (§5, class 4).
- **Reachability.** A piece is a node of its own (`backend.md` §9): reached from the program call
  that uses it, and reaching what its own instructions name. The value a program record's
  `subscriptions` field names is not reached through the record, since the program site never
  evaluates it, so a layer's `onPush` and `Sub.on` ship only if something else uses them.
- **In release**, the release optimiser fuses a piece used once into its listener where its rules
  allow; a development build shows each piece as a call, which is accepted.

*Amended 2026-10-17 (S1, #297):* the pieces are of three kinds, each named by its declaration and
an ordinal as above: a lifted lambda, `<Module>$<declaration>$$lift$<n>`; an **arm piece**,
`<Module>$<declaration>$$arm$<n>`, one branch of a `case` at which the key tree splits a message;
and the **view pieces** of a markup root another module's program uses, its HTML string
`<Module>$<declaration>$$html$<n>`, its binding functions
`<Module>$<declaration>$$bind$<n>$<k>` and its event wiring `<Module>$<declaration>$$on$<n>`
(§8.4, amended 2026-10-18). The program site knows an arm piece by its name and parameters and a view piece by the
facts `programPiece` gives (§8.4), never by its body.

*Amended 2026-12-10 (#2682, #2792):* a piece reaches the suspendable bodies its code may take
too. A site in the piece that takes a callee's suspendable body (its `name$s`, `transparent-effects-proposal.md`
§16) writes that body's name, which the piece's instructions do not hold, and so does evidence handed
at a site that takes one; the piece's targets (`Reach.liftTargets`) now hold both bodies of each
such callee, and core's `Task.andThen` and `isWaiting` when a site in it may suspend, whichever
form the piece is written in. Before, `browser/tea/SendStatements` — a `Sub.listen` start whose
`Task.scope λ_ → …` suspends — stopped with an internal error, a reference to `Task.scope`'s
body that the build had eliminated; it builds now, and is copied to `browser/inline/`. An edge too
many costs a page bytes, never a program.

**Rejected: writing the other module's code at the program site** (option 1). It specialises code
per program instance, the first platform's cause 3 (`plans/direct-rewrite.md` §1), and it makes a
module's output depend on another module's body at every use, which incremental lowering cannot
cache by module (`fast-compiler.md` §8.1, amended the same day).

## 8. Holes, handlers and pieces (S1)

*Added 2026-10-17, slice S1 (#297), the owner's decisions of the same day (`plans/inline-s1-brief.md`
§1). It holds what S1's goldens cannot show: which facts the lowering reads, how it names and
places what it writes, and what it refuses. The goldens are `emit/release/inline/` and
`browser/inline/` (`CounterLocal`, `FormLocal`, `Counter/`, `Texts/`, `Reader/`, `ResearchS2/`,
`ResearchS3/`), the refusals `build/bad/inline/`. S1 lands in several pull requests: §8.2–§8.3
first, in one module; §8.4–§8.6 after.*

### 8.1 What the lowering takes

§2's table, extended. Every row is an analysis's answer; the lowering re-derives none of them.

| Fact | Analysis | Interface |
|---|---|---|
| each hole's and attribute's read set, as a group, and whether `init` bakes it | the write-set pass's view walk, per call path (`write-sets.md`, *a hole's facts per call*) | `programHole` |
| which groups a key's writes reach | the same pass, §2.5's conflict | `programCalls`, `programGroupsOf` (1.15) |
| a `case` the key tree splits a message at, and each branch's arm piece | the key tree (`write-sets.md` §4.4, amended 2026-10-17: *split sites*) | `Program.Key`, `programArm` |
| which branch of an `if` a hole shows, and whether its arm can be evaluated eagerly | the lowerer's branch reading (`boundary.md` §9.4.6, 1.10) | `programBranch`, `Program.Arm.eager` (1.15) |
| another module's `view` as pieces: their names, groups, elements and events | the pieces pre-pass (§8.4) | `Program.Callee.piece`, `programPiece` (1.15) |
| what each tail of a key's arm writes | the write-set pass's per-path sets (`write-sets.md`, amended 2026-10-17) | `programArmTails`, `programCallsAt` (1.15) |

### 8.2 The page

Scalar String `class` bindings use the attribute rules in §5 in this page lowering.

**One HTML string per unit** — the program's `view`, or a piece's root (§8.4) — parsed once, in an
empty copy of the mount node (*amended 2026-12-31*, *The view is appended last*, below). It holds every element of the unit, the elements of an eager
`when`'s arm included, every constant attribute and every text that never changes: a constant, or
a hole `init` bakes (`write-sets.md` §9.1). A number constant is there as the text of its value,
`numberText` of its spelling, which is the text a binding writes for a number that changes:
`tabindex={0x10}` is `tabindex=16` (*amended 2026-12-03*, #2753; `language.md` §11.5;
`browser/inline/NumberConstants`). Attribute values are left unquoted where HTML reads them
back unquoted (no space, quote, `=`, `<`, `>` or backtick), and an empty value is the attribute's
bare name. An end tag HTML makes optional is left out only where the standard's tree builder
(§13.2.6) closes the element there exactly as the end tag would (*corrected 2026-10-17, the review
of S1's first pull request*: the first text left `</p>` out at the end of almost any parent, and an
`</em>` or a `</label>` does not close a `<p>`, so the parser rebuilt the tree):
- before a next sibling whose start tag closes it: `</li>` before an `<li>`, `</dt>` and `</dd>`
  before either, a cell's before a cell, `</tr>` before a row, `</thead>`
  and `</tbody>` before a row group, and `</p>` before the block elements whose start tag closes a
  `<p>` in button scope — not `<table>`, which does only outside quirks mode, nor `<form>`;
- at its parent's end only where the parent's end tag generates implied end tags (`div`, `section`,
  `ul`, `li`, `dd`, `button`, `h1`–`h6`, `td` and the rest of the standard's list), or a row closes
  a cell, a row group a row. A `<span>`, a `<label>`, a
  formatting element and a custom element close none of them.
- but never before a sibling when its own last child is an element other than a `<p>` whose end
  tag was left out (*corrected 2026-10-18, the second review*): that child is still open, and an
  `<li>`, `<dt>` or `<dd>` start tag stops its search for an open one at a special element, so
  `<ul><li><dd>x<li>y` puts the second `<li>` inside the `<dd>`; the element then keeps its end tag,
  `<ul><li><dd>x</li><li>y`.
- and never inside a `<select>`, the select's own end tag included (*corrected 2026-10-18, the
  review of #350*): the standard reworked `select` parsing for the customizable `<select>`, and the
  rules for `</option>` and `</optgroup>` were the old "in select" mode's. The rules here follow
  the standard as parse5 7.3.0 implements it, the parser the gates check pages with; with every
  end tag written in a select, the rework changes nothing (`browser/inline/SelectEndTags`, in parse5
  and in Chrome). An `<hr>` inside an `<optgroup>` is refused as markup the parser rebuilds: the
  parser closes the group before it (`build/bad/inline/OptgroupRule`).

The run of end tags at the very end of a string parsed alone is left out too, which the parser
closes at the end of its input. A string that is concatenated with another keeps its own closing
run.

*Amended 2026-10-24 (#916): an end tag that pops closes what its parent's last child leaves
open.* The end tag of `address`, `article`, `aside`, `blockquote`, `button`, `center`, `details`,
`dialog`, `dir`, `div`, `dl`, `fieldset`, `figcaption`, `figure`, `footer`, `header`, `hgroup`,
`main`, `menu`, `nav`, `ol`, `search`, `section`, `summary` and `ul` generates implied end tags
and then pops every element open above its own (§13.2.6.4.7). So the last child of such a parent
needs no end tag, nor does any element that child's end leaves open, when each of them is one a
pop closes exactly as its own end tag would, and none has the parent's name, whose end tag would
match it first: `<section><header><aside><p>x</section>`. The elements a pop closes exactly are
the elements of that list but `center` and `dir`, and `li`, `dd`, `dt`, `h1`–`h6`, `p`, `span`, `label` and `output`.
Not a formatting element, which the list of active formatting elements opens again after the
pop; not a `form`, whose end tag also clears the form element pointer; not a table or its parts,
a scope's boundary, a `select` or a `template`, which change the insertion mode. A piece's
string keeps its top element's end tag. On S1 this is each widget's
`</aside></header></section>` closing run: N = 1 −11 B, and −1.9 B per widget from 16 to 64 (seed
1). `browser/inline/PoppedEndTags`, whose transcript is the one the full string gave, in parse5;
`emit/release/inline/PoppedEndTags`.

*Amended 2026-12-31 (#2676): the view is appended last.* The mount wrote the string into the mount
node first and computed the holes after it, so a hole whose first value throws — a defect
(`browser-direct.md` §8.2) — left the half-built page in the body, before the crash screen in
development and alone in release, where `browser-tea` leaves nothing. Now nothing of the `view` is
in the page until nothing of it can throw: the first pass runs, a document's title is written, and
then the view is put at the end of the mount node, before `init`'s command is queued and the
subscriptions start, which find it there as before. Where it stands until then:

- **A `view` of one element** is parsed as the `innerHTML` of `root.cloneNode()`, a copy of the
  mount node with its name and attributes and none of its children, so the parser reads the string
  as it would in the mount node; `root.append(node)` puts it in the page.
- **A `view` of several top-level nodes** stays in its fragment, and `mountAll` is called last. What
  stands at its top level has no parent of its own: the runtime reads it from the node it stands
  before, the fragment and then the mount node.
- **A branch region or a value hole that is the whole `view`** starts in a fragment of its own, which
  `mountHeld(root, state)` empties into the mount node, where the state shows what it holds from
  then on.
- **A custom element** (a name with a `-`, or an `is` attribute) that a string makes out of the page
  is upgraded only as it enters the page, after the first pass, and a property written before that
  would hide the element's own. So markup that holds one, another module's included, is copied once
  by `document.importNode` (`imported`), which upgrades it, as the `dom` lowering does. So is the
  template of an arm or a row of the page that holds one: an arm was in the page before its values
  were written, and in the first pass it is not. A block's template is still cloned: an instance is
  written before it is inserted, as it was before this amendment (#2932).
  `emit/inline/CustomElement`, `CustomElementArm`.

Under Trusted Types (below) the nodes are built apart from the page and appended at the same place.
No binding of the first pass needs a node that is in the page: each writes text, an attribute, a
property, a class, a style or nodes, and work that needs the layout is after-render work, which runs
after the mount.

A prerendered page that is taken over (`prerender.md` §6) is in the page already, and one that
`take` mounts fresh is still appended before the first pass (#3473). The empty mounted page costs 4 B more
(273 → 277 brotli); a `view` that is a branch or a computed value about 22 B. Pages:
`browser/inline/DefectInMount`, `DefectInMountNodes` (several nodes), `DefectInMountArm` (a row of
a root branch's arm) and `DefectInMountTitle` (a document's title).

**Elements by document order.** An element some code refers to is `E[n]`, the `n`-th descendant of
the unit's top element in document order (`top.querySelectorAll("*")`, read once at the mount, and
only when some code refers to a descendant); the top element is the unit's node itself. There is
no marker attribute and no walk. *Amended 2026-10-17:* when code refers to one descendant only, it is
reached by its path of `firstChild` and `childNodes[i]` from the top node, which costs less than
the list. *Amended 2026-10-18:* `text` takes a string — the lowering writes a lone number hole as
one, by a template — and a page that calls it once has it written there by release's single-use
inlining (`backend.md` §9, *A body whose returns all end it*), not by a case of this lowering (S0's
pinned 589 B for `PushAndTimer` holds: 583 B).

**A binding** is one write guarded by a compare, through the runtime's functions, which are
beni over `Js` in `Inline.beni`:

| Function | What it writes |
|---|---|
| `text(node, value)` | `node.textContent`, `String(value)`, when it differs |
| `prop(node, value, key = "value")` | the DOM property `key` when it differs: a control's `value`, `checked`, `selected`, and the boolean attributes whose property has their name (`disabled`, `hidden`, `multiple`, `open`, `required`) |
| `when(node, hidden)` | the node, or the empty text node it keeps in its place while `hidden` |
| `on(node, f, type = "click")` | a listener of `type` whose event enters the dispatch guard with `f` |
| `onArm(node, f, type, arms)` | `on` for a handler inside eager arms: while one of `arms` (an element, or an array of them outermost first) is hidden, the event does nothing |

- **A text hole** is `text` on its element. An element whose children are texts and text holes —
  *mixed text* — is one binding writing its whole text as a template. A hole of `String`, `Char` or
  a number only; a text hole beside an element is a limit of the compiler (§8.7).
  *Amended 2026-11-24 (#2650, #966): a text hole beside an element is compiled.* An element of
  the unit's markup whose children mix elements with texts and text holes — `<strong>{n}</strong>
  {if n == 1 then " item" else " items"}`, as TodoMVC's footer writes it — keeps **each text a
  node of its own**, as a `For`'s row does (§9, amended 2026-11-23) and as `browser-tea` keeps
  them: none of its texts is in the markup, where the parser would merge the texts on either side
  of a hole into one node, and the mount makes each, in document order, with the runtime's
  `rowText(parent, before, text)`, before the element after it or at the element's end. A
  constant text, and a hole `init` bakes, is made holding its text and never written again; any
  other hole's node is named, and its binding is `text` on that node, in the hole's own group
  (`programHole`), evaluated as any text hole's value is (*Evaluation order*). The texts are made
  once the elements are found and before the first pass, so a `For`'s rows, a region's arm or a
  `Show` that stands before the same element is put after a text that comes before it in the
  source; a text after a `For`, a region or a `Show` stays refused, as before (their own rules).
  An element whose children are texts and text holes only is still one binding of its whole
  text. Nothing is compared but what `text` compares with the node (rule 8). What stays refused
  (class 1, at the element): such an element in another module's markup (§8.4), on a page that
  prerenders (the string form and the takeover have no node per text: `build/bad/prerender/
  TextBesideElement/`), and a text before markup that is not an element written in place (another
  module's markup). Pages: `browser/inline/TextBesideElement`, and `browser/tea/TodoMVC` and
  `TodoRouting` copied beside it.
- **An attribute** whose value changes is `prop`; a constant one, and one `init` bakes, is in the
  markup. An attribute that is not a DOM property and whose value changes, a URL, raw HTML, and a
  class or style list that changes are limits of the compiler (*amended 2026-11-23:* all but raw
  HTML and a few shapes compile, below). *Amended 2026-10-29 (§10.5):* a
  constant URL is checked and written into the markup. *Amended 2026-11-05 (§10.5, #1169):* a URL
  that changes is a binding through the runtime's `safeUrl`, and so is a constant URL the build
  cannot decide.
- **A class or style list, a `style`, and an attribute that is not a property** (*amended
  2026-11-23, #2499, #2635, #966*). Three shapes `browser-tea` compiles, each split as the `dom`
  lowering splits it (`platforms/browser/zig/dom.zig`, `entriesInPlace`, after dom-expressions'
  compile-time split of an object literal; rule 8), so that the page shows the attribute
  `browser-tea` shows, its names in the same order. The design of the class list is the one written
  for #2499 on 2026-11-11 (`origin/inline-class-list`), not merged then, built now on the page, in
  a `For`'s row and in a branch region's arm alike.
  - **A class list written in place** (`language.md` §11.19; `Item.class` is `class_list`, its
    value `entries`). An entry whose flag is the constant `True` is baked into the markup's `class`,
    in entry order; one whose flag is `False` writes nothing; an entry whose flag changes is a
    **toggle**, the runtime's `toggle(E[n], name, flag)`, in entry order: the class on the node or
    off it as the flag says, written — `classList.toggle(name, flag)` — when
    `classList.contains(name)` differs, one write guarded by a compare like every binding. The
    compare is the runtime's and not the DOM's: `toggle` with a flag writes nothing when the node
    agrees in the DOM Standard, but a DOM that runs the update steps then makes `class=""` on a
    node with no class (happy-dom, which the gates run pages in; Chrome does not). A class that
    turns on is appended after the element's other classes, and one that turns off leaves
    `class=""` behind when it was the last, as `browser`'s runtime does. *Rejected:* one binding
    writing the whole attribute from the list (`setAttribute("class", …)` behind a compare), which
    orders the names as the list does where `browser-tea` — the oracle — appends a name that turns
    on, so the transcripts would part after the first change.
  - **A style list written in place** (`Item.class` is `style_list`). An entry whose value is a
    constant non-empty `String` is baked into the markup's `style` as `name:value`, the entries
    joined by `;`, in entry order, and one whose value is the constant `""` writes nothing; an entry
    whose value changes is a **style write**, the runtime's `style(E[n], name, value)`:
    `style.setProperty(name, value)` — which removes the property for `""` (`language.md` §11.19)
    — when `style.getPropertyValue(name)` differs. A value the CSS parser serialises otherwise
    (`#FFF` read back as `rgb(255, 255, 255)`) is then written again at each pass that runs it,
    which writes nothing new: the compare saves work and decides nothing. `browser-tea`'s
    `setProperty` at the mount runs for every entry; this one runs only for a value that differs.
  - **The two lists share their rules.** The writes of one list share one group, the list's: the
    write-set pass records an attribute's whole value as one hole, so a write that any entry reads
    runs every write of the list, each writing nothing where the node already shows its entry; an
    entry no key's write reaches is written by the first pass alone. In a `For`'s row and an arm, every write
    runs at each `set`, as the row's other writes do. A list the `dom` lowering hands its runtime's
    `classes` or `styles` instead — an entry whose name is empty or is an earlier entry's, or, for a
    class, holds whitespace — is a limit of the compiler (§8.7, `ClassListNames/`), and so is a list
    held as a value, `class={model.classes}` (`ClassListValue/`, `StyleListValue/`): this platform
    ships neither `classes` nor `styles` (`language.md` §11.19's runtime diff, to come with the
    first page that needs it). `toggle` and `style` ship only on a page that calls them.
  - **A `style` of a `String`** is the attribute, as a scalar `String` `class` is (§5,
    *scalar String class attributes*): a constant one in the markup, one that changes
    `setAttribute` when `getAttribute` differs.
  - **An attribute that is no DOM property** whose value changes and is a `String` or a number
    (`id`, `title`, `sandbox`, a `progress`'s `value`), with no namespace prefix, is written with
    `setAttribute` when `getAttribute` differs, its value a string, as §9's simple form writes one
    in a row; a number is written as `String(n)` writes it. One of another type — a `Bool` that is
    no reflected property (`readonly`), a `Maybe String` — stays a limit of the compiler
    (`AttributeChanges/`).
  - **The string form** (`prerender.md` §4.1, amended 2026-11-11 and 2026-11-23) writes the
    `class` as the first pass leaves it, and an attribute that is no property as its value; a style
    list whose value changes on a page that prerenders is a limit of the compiler, since the string
    would have to be the CSS parser's serialisation (`build/bad/prerender/StyleList/`).
  - **Where the transcripts part** (*the review of this slice*). They agree wherever both
    platforms write the same node. They part where `browser-inline` keeps a node that
    `browser-tea` makes afresh: an eager arm's element (hidden, not removed, so its toggles run
    while it is hidden), and a row of an unkeyed `For` whose item changed. A class that turned
    on while such a node was kept stands after the classes it already held (`class="y x"`, where
    the new node shows `class="x y"`), and one that turned off may leave `class=""`; a class
    list's order carries no meaning (`language.md` §11.19). And a style list that sets a
    shorthand and one of its longhands (`margin`, `margin-left`) shows the longhand after a pass
    that writes the shorthand, as the list says, where `browser-tea`, comparing each entry with the
    value it last wrote, skips the longhand and loses it. Both are pinned with the difference
    listed (`browser/inline/ClassListEagerArm`, `StyleShorthand`). A class name in the string
    form is escaped as a baked one is.
  Raw HTML stays a limit of the compiler (*amended 2026-12-11:* it compiles, *raw HTML* at the
  end of this section). Pages: `browser/inline/ClassList`, `StyleList`,
  `AttributeNoProperty`, `ListsInRows`, each also built on `browser-tea` as its oracle;
  `emit/release/inline/ListsInPlace`. The vocabulary of `html` declares no attribute of a
  `Float`, so that branch of an attribute that is no property is reached by no page.
  *Amended 2026-12-11 (#2791, slice A6 of `plans/966-port.md`): a class or style list held as a
  value, and the untyped escape.* Three shapes that were limits of the compiler compile:
  - **A class list held as a value** — `class={model.classes}`, `class={classesOf model.on}`, a
    list a function computes — and a list written in place whose names the split cannot take
    (an empty name, a name an earlier entry has, a class name holding whitespace) are one
    binding of the whole list, the runtime's `classes(E[n], list)`, in the attribute's group (the
    write-set pass's one hole), at the page's level, in a `For`'s row, an arm and a block alike.
    It makes the element hold **exactly** the classes the list names (`language.md` §11.19): the
    names of every entry whose flag is `True`, a name holding HTML's whitespace being several and
    a name listed twice present when any of its entries is `True`. It compares with the DOM and
    with nothing else, as `toggle` does: each class on the node that the list does not name is
    removed, then each name the list holds that the node lacks is added, in list order, so a class
    that turns on is appended, as `browser`'s runtime appends it. It keeps no record of an earlier
    list: the `class` attribute of such an element is the list's alone, and a list the program
    edited in place is read only while the binding runs (rule 8; `boundary.md` §9.4.8).
  - **A style list held as a value**, and one written in place whose names are empty or repeat,
    is one binding of the whole list, the runtime's `styles(E[n], list)`, placed as `classes`
    is. Each property takes its last value in the list, an empty value removing it; it is written
    with `setProperty` when the value the node reads back differs, as `style` writes one. A
    property the node shows cannot say which list set it — `margin` shows as its four longhands —
    so the binding keeps, on the node, the names the list it wrote last held (`$y`, a plain array
    the runtime made, never the program's list), and a name only that one held is removed
    first. Both bindings read the list with the runtime's list protocol, so a pattern's `rest`
    view is read as its array is (`backend.md` §4). *Corrected the same day (the review of
    #2791):* an empty value is `removeProperty` at every write, for `styles` and for an
    entry's `style` alike, with no compare: a shorthand of which only some longhands are still
    set reads back `""` in every DOM, so the compare would keep those longhands
    (`margin-left` gone, `margin` then `""`).
  - **The untyped escape** (`language.md` §11.5, `"hx-get"={url}`) is an attribute with no
    vocabulary row: a constant one is in the markup, one `init` bakes too, and one whose value
    changes is the `setAttribute` binding of an attribute that is no DOM property, above. A
    prefixed name (`"xlink:href"`) on an HTML element is written by that qualified name with
    `setAttribute`, in no namespace, which is the attribute the HTML parser makes of the same
    constant name — the runtime's `prefixed`, which compares with the attribute of that
    qualified name in the node's attribute list (happy-dom's `getAttribute` answers a stale value
    for a prefixed name once a script set it; the DOM Standard and Chrome answer the attribute's
    value, and the list is right in both); on an SVG or MathML element the prefix's namespace is used, as for a
    vocabulary attribute (*SVG and MathML*). `browser`'s runtime gives a changing prefixed one
    its namespace (`attrNS`) on an HTML element too; the transcripts do not show the namespace.
    Its URL and `on…` rules are the checker's and §10.5's, unchanged.
  What stays a limit of the compiler, class 1 at the element: a class or style list held as a
  value on a page that prerenders (the string form would have to give the list's classes and the
  CSS parser's serialisation; `build/bad/prerender/ClassListValue/`, `StyleListValue/`, beside `StyleList/`), and a
  `Bool` or `Maybe String` escape whose value changes (`AttributeChanges/`'s row).
  `ClassListValue/`, `StyleListValue/` and `ClassListNames/` build and are withdrawn into the
  page `browser/inline/ListsHeldAsValues`, built on `browser-tea` too with the same transcript;
  the ported pages are `ClassStyle`, `Holes`, `HolesDom`, `HolesInPlaceTea`, `HolesInPlaceDom`,
  `VerifyAttributeOrder` and `VerifyQuiet` (ledger: `tests/corpus/browser/ported.txt`).
- **An eager `when`** (the owner's D-b) is an `html` hole whose value is an `if` — a `case` of two
  arms — one arm of which is one element written in place and the other `<></>`, and whose markup
  arm reads no variable the branch binds (`Program.Arm.eager`): the arm's element is in the markup
  and its holes are bindings like any other; `when` hides it while the value takes the other arm.
  *Corrected 2026-10-19 (the owner, #459):* eager evaluation is valid only for expressions proven pure
  and total. Every other value, including an effect, a potentially throwing call, a foreign call or an
  operation whose totality is unknown, executes only in the selected arm, as in an ordinary `if` or
  `case`. A hidden arm does not log or throw. Entering it computes current values; no value persists
  as a memo while it is hidden. A branch of any other shape is S4's (§5, class 1). *Amended
  2026-11-23:* a branch of any other shape is a branch region, below.
  *Amended 2026-10-19 (the owner): a `case` in markup.* A hole whose value is a `case` (or an `if`
  of `else if`s) of any number of arms, each one element written in place or `<></>`, each element
  arm eager, is one eager `when` per element arm: every arm's element is in the markup, in
  document order, and each `when` shows its element while the value takes that arm and hides it
  otherwise. The value is evaluated once per pass for all of them (`programBranchArm`). An arm that
  reads a variable its pattern binds, or that is not one element or `<></>`, stays class 1
  (`browser/inline/CaseInMarkup`, `emit/release/inline/CaseInMarkup`).
- **Groups.** Bindings are grouped by read set, `programHole`'s `group`: one binding *function* per
  distinct set of groups among the bindings of a unit — a mixed text whose holes read two sets is in
  both — in document order of its first binding. A `when`'s group is its hole's, which is the read set
  of the whole value, arm included: the `when` runs again on a write its arm's text reads, and writes
  nothing then. A guarded arm shares that whole-branch group, including its selector, so a reveal
  after hidden data updates prepares current values and its visibility together.
  *Amended 2026-10-24 (#936, E5): a `when` reads what choosing its arm reads.* When no arm of the
  branch is guarded, each `when`'s group is the hole's **selector** group
  (`Program.HoleFacts.selector_group`, version 1.19): the reads of choosing the arm — the scrutinee
  and the tag facts each arm is taken under (`write-sets.md` §3.6, amended 2026-10-24) — and not
  what the arms' values read. This is exact because every value of an unguarded arm is a write of
  its own, in the groups of its own hole, evaluated in its own binding function whether the arm is
  shown or hidden; and `when` only puts the arm's element, or the empty text node it keeps in its
  place, in the page, which a write the arm's values read does not change. So a write the arm reads
  runs the arm's own bindings, a write the choice reads runs the `when`, and a `when` that runs
  with the arm it already shows writes nothing, as before. A guarded arm is unchanged: its values
  are evaluated only while it is shown, by the one function its `when` is in, so that function
  keeps the whole value's group. A hole the pass has no selector for — a value that is not a `case`
  on every visit, or a view past a cap — keeps its whole group (`emit/release/inline/WhenSelector`,
  `browser/inline/WhenSelector`, whose transcript was made with the compiler before this change).
  *Amended 2026-12-26 (#3235): the rows of a `For` in an eager arm.* A `For` in an eager arm —
  written in it, in a helper it calls, at any depth — is a write whose own values (its list, its key
  function, its row's captures) are what the guard above reads, but its rows evaluate code those
  values do not show: each row's values, `let`s and statements, a named row function, a branch of
  the row, another module's piece, a `For` in a row, a fallback. So the rows are proven pure and
  total only when the row is markup written in place, with no fallback, branch region or markup held
  as a value, every `let` and statement of its body (`cx.rowLetsPureTotal`, `boundary.md` §9.4.6
  version 1.52) and every value of its root and of its writes proven pure and total, and each `For`
  in it proven the same way. Any other `For` makes its arm a guarded one: its own values are
  prepared at their place in document order, and its rows are made only while the arm is selected,
  in the arm's preparation, at the end of the block of the context the `For` is written in (the
  arm, or a helper's call in it): after that context's other values and after the values and rows
  of its child contexts. So the rows of two `For`s can be made out of document order, though each
  is placed where its `For` stands. They keep their own group beside the branch's. A hidden arm
  then makes no row that may log, throw or not end, in development and in release
  (`browser/inline/HiddenArmRows`, `HiddenArmRowsPiece`, `HiddenArmRowsSpin`, `HiddenArmRowsTodo`).
  This amends the #459 correction of *Evaluation order*, that a guarded function makes no DOM write
  before every value is prepared: a context's rows are made before the values of a context after it,
  so a value there that throws leaves those rows made. This lifts the class-1 limit "a `For` whose
  binding prepares a guarded arm or a helper argument that may fail". A safe build stops the
  compiler where a `For` in an eager arm whose rows are not proven pure and total, or one in a
  guarded arm, is written with no selection test (`HiddenArmRowsOrder` pins the order).
- **A `view` `let`** read by one hole is that hole's value, substituted (D-d); one read by several
  holes is a memo node, S3's, and refused as a limit of the compiler until then.
  *As built 2026-10-18 (S1, #351 and its correction):* the `let` is evaluated in the binding function
  of the hole that reads it, from the model that function is handed, and in no other: a function
  evaluates the `let`s its writes' values and its `when`s' branch values read, through any `let` they
  read in turn. A release build does not drop a `let` a function evaluates and never reads — the
  release optimiser keeps a binding whose value reads a field, which it cannot prove pure — so
  #351's first text, which evaluated every `let` in every binding function and counted on release
  to drop the unread ones, was wrong.
  *Amended 2026-11-23 (#966): a `view` whose body is `let`s and statements around markup is
  compiled, and a `let` several holes read is a memo node.* The `view` of the program (not
  another module's, §8.4, and not a page that prerenders) may be a function whose body is `let`s
  and statements around markup written in place (`Program.view_lets`). What each part compiles to:
  - **A `let` the root alone reads** (`Root.lets`) is evaluated in the binding function of the
    hole that reads it, as above.
    *Amended 2026-12-25 (#3196), **A `let` moved into a root**: the tree moves no `let` past code
    that may write in place.* A `let` the root takes is evaluated where the root is: inside the
    arm that shows it, in a view helper's or a `For` row function's root, in a hole's binding
    function, after everything written below the `let`. The ownership checker judges the `let`'s
    reads at its own line (`ownership-kernel.md` §5.3), so it accepted `zs = List.push ys x`
    below `n = List.length ys` in place, and the arm computed `n` from the pushed list: the build
    showed `3` where the language and `browser-reference` show `2`, in plain and `--release`
    builds alike (blind round OC: `List.push`, a spread, `List.set`, `List.pop`, `Dict.insert`,
    `Set.insert`; then a record update, a helper that pushes, a write in the branch's condition;
    in an `if` or `case` arm, a nested `if`, an arm's `let`, a view helper, a `For` row
    function). It was #3170's mismatch of order without a statement.
    **The invariant, for every placement of a value away from where it is written:** the emitted
    code evaluates it where the checker's clock reads it, or no code that may write in place runs
    between the two places. Here the second. Two kinds of code do not count. The later `let`s the
    root takes: every function that evaluates the `let` evaluates them after it, in source order.
    And the root's own values: a value may run before the `let` (a program `view`'s root binds in
    each hole's function only the `let`s that hole needs, and another hole may run first), but a
    hole that writes in place what the root reads, its moved `let`s' reads included, is refused
    already: the checker reads all of it at the root (`later-use`, `escaped`), a
    `let` two functions read is a memo node the checker reads as kept, and each function evaluates
    the `view`'s other `let`s afresh. If either of those refusals is ever relaxed, the root's values
    must count too. Any other
    demand the checker accepted in the declaration (`Hoists.Table.demands`, of every kind: a
    writer, a spread, a `++`, a record update, a call whose callee writes what it is handed) that
    comes after the `let`'s expression, or lies inside a lambda or a local function, which a call
    after it may run wherever it is written, keeps the `let` where it is written
    (`MarkupTree.writtenAfter`). The root then reads it as an input, as it reads a `let` that two
    roots read, and a `let` that only such a `let` reads stays with it. What the demand writes is
    not asked: one instruction of the checker's says that code may write there. Nothing is copied,
    and the checker's verdicts do not change: its own tree, read before its walk
    (`Enforce.keptByLowering`), moves without the demands, so what it takes as kept is a superset
    of what the lowering keeps. A markup function with no write in place moves what it moved, and
    no `emit/` golden changed. A safe build checks each root's moves, as the pass decides them and
    before a `let` goes to an inner root, against the demands after each moved `let`
    (`MarkupTree.checkMoved`; a demand inside a function above the `let` is not checked again).
    `browser/inline/ViewLetBeforeWriteArm`, `…Stmt`, `…Chain`,
    `…HelperRow` (OC's four pairs, each with its `…Dead` twin), `…Cond`, `…Callsite`,
    `…RecordUpdate` and `…NamedWriter` (`w = List.push`, then `w ys 9`), each red before the change and with a sanitised build that must match.
    *Amended 2026-12-25 (#3199, #3200, #3201; blind rounds PC and PA), **Every binding evaluated
    once, its reads bound**:* a write in place is not idempotent, so the invariant above has a
    second half. **A binding is evaluated exactly once per run of its scope, and only where
    everything it reads is bound.** A lowering may move a binding (into a root, into a hole's
    binding function, into a slot or a memo node's entry), but it never evaluates one binding in
    two places of one run, and it never evaluates one where a name it reads is not declared. (A
    name for a markup root is entered at each hole that reads it, and each entry is a run of the
    root's scope: its `let`s are evaluated once per entry, as `MarkupValueLetTwice` pins.) Four
    lowerings broke it, in user code with no word and no flag:
    - **An arm's `let` twice.** `z0 = List.push ys 9`, then `z1 = List.push z0 4`, which only the
      arm's markup reads: the root takes both. The branch's choice ran `z0` again as a statement
      (a `let` nothing after it reads, `Lower.armStatements`), because it asked whether `z1`
      reads `z0` of `z1`'s `let_def` instruction, which has no children: every such answer was
      "no". The push ran twice and the arm showed `1,2,9,9,4` (`1,2,9,4` in the language); a
      record update and `Dict.update` were wrong in `--release` too. With `ys` a `let` the root
      took as well, the choice named `ys` where only the root binds it: a `ReferenceError`
      (#3200). A `let`'s item is now asked of its expression (`Lower.itemReadsLocal`). A
      statement still makes each `let` it reads a statement, bound in the choice for it, but for
      one the root of markup it holds took (`m = [ <p>{ints z0}</p> ]`): the statement evaluates
      that root, and the root evaluates the `let`.
    - **A root in a `let`'s expression.** Markup a `let` holds as a value (`[ <p>{h}</p> ]`) is
      evaluated where that `let` is, and its root took the `let`s only its values read. When it
      took `h = String.fromInt k` and another root took `k`, which a hole outside reads too, the
      binding function that evaluates the list did not bind `k` (`MarkupValueLetReadsRootLet`,
      red on the base), and when the `let` runs as a statement in a branch's choice, the choice
      ran `h` too. Such a root now takes no `let` (`movedLets`): each `let` it reads stays
      where it is written or goes with the enclosing `let` to the root that takes it. A name for
      a markup root, entered where a hole reads it, keeps its `let`s, but for one no code reads,
      which is evaluated nowhere. Nor does a root take the `let` whose expression holds it, which
      recursed without end on the base. A root's value also reads what the `let`s of markup it
      holds read (`Lower.markupReadsLocal`).
    - **A `let` only nested markup reads.** `n`, read only by a branch in one of the arm's holes:
      the arm's root took it, but asked which `let`s its values read without looking inside the
      markup a value holds (`valueReadsLet`, `rootLetReaders`), so it bound `n` for none, and the
      nested branch read it unbound (#3201). Those questions now read through every markup the
      value holds (`Lower.markupReadsLocal`), as the tree's own reading does.
    - **A `let` two roots counted.** A root keeps the `let`s whose every read is in its values or
      in another `let` it keeps (`movedLets`); a `let` nothing reads, it can always keep, and
      every sibling arm's root may. When a sibling's root took that `let` first, a `let` it reads
      stayed with this root, bound only here, and the sibling read it unbound
      (`NestedBranchHelperOperand`). Where two roots of the declaration may take `let`s (a helper or
      a `view` whose body is a branch), a `let` no code reads now holds nothing: a root evaluates it
      nowhere, so a `let` it alone reads stays where it is written. In an arm, the root does not take one
      at all: the choice runs it as a statement before the root's `let`s, so taken it let an earlier
      `let` move past the write it makes in place (`ArmUnreadWriteAfterRead`, `…UpdateAfterRead`).
      A root in an arm counts as having a sibling, the choice (`ArmUnreadLetLoneRoot`). The rule asks of each root
      alone, as before, so the checker's tree, built with no demand, still moves a superset of what
      the emitted tree moves.
    A safe build checks each half. A branch's choice stops the build when a statement it runs is
    a `let` the root that took it evaluates (`Lower.rootEvaluatesMovedLet`). Each root's `let`s,
    once each is one root's, are read only where the root evaluates them
    (`MarkupTree.checkOwned`). Every development module's code is asked what `--release`'s renamer asks of every build, that each reference
    names a local some enclosing scope declares (`Emit.developmentUnbound`, `Rename`'s
    `verifyBound`): an internal error, not a `ReferenceError` when the code runs. Nothing is copied.
    A `let` that moves less is evaluated where it is written, and the limits of class 1 and class 4
    (§5, §8.7) judge it there: a `let` only an unread markup `let` reads, which the base took into
    a root that never ran (#3204), and a helper's `let` that the choice of a nested branch now
    reads too (#3205) are refused where they were accepted. `browser/inline/ArmLetReadByLaterLet` (with its `…Dead` twin), `…Record`,
    `…Dict`, `…Case`, `…Helper`, `ArmLetReadByMarkupStatement` and `…Logged`, each with a sanitised
    build that must match; `ArmLetReadByUnreadMarkupName`; `MarkupValueLetReadsRootLet`,
    `ArmMarkupValueLetReadsRootLet` and `NestedBranchMarkupValueLet`;
    `ArmLetOperandUnbound` and `…Statement`; `NestedBranchLet`, `…ArmLet`, `…Depth`, `…Case`,
    `…HelperOperand` and `…ReleaseOnly`: each red before the change, in development or
    `--release`.

    *Amended 2026-12-26 (#3210):* "evaluated nowhere" broke `language.md` §6 for a `let` whose
    value may have an effect: an unread `t = if n > 1 then Debug.todo "boom" else 0` at the top
    of the `view` never threw, an unread `Debug.log` never logged, and a branch's arm that alone
    read such a `let` took it, so a pass that showed the other arm skipped it. `browser-tea`
    evaluates each where it is written. Now a `let` whose value may have an effect — a call the
    checker marks impure or suspending, `Debug`'s included (`MarkupTree.impure`), outside any
    function the value makes — stays where it is written when no code reads it, or none but
    another such `let` at the top of the same body, with each such `let` that reads it
    (`MarkupTree.effectStatements`), and when the root is an arm's (`movedLets`). A read anywhere
    else counts — in a function's body, or a `let` nested in a value — since a root may take that
    code, and there a statement is not bound (`UnreadDebugLogLetReadInHandler`). Where it lands follows from the rest of this section: an unread
    one at the top of a `view` whose body is markup is a statement (`Lower.viewLets`,
    `unreadEffectLet`), evaluated in order by the statements' entry, in the read set of what it
    reads, as `_ =` is; one of a branch's `view` is computed once per pass in its slot (A
    branch's `view`, above); one of a view helper's body makes the helper a component (§8.4,
    *amended 2026-12-26*), so each call runs it. `--release --allow-debug` left them out too; both
    builds now evaluate them. A `let` read by the root that takes it is
    evaluated with that root, as before: the language's "once per run of its scope" is the
    root's entry (`MarkupValueLetTwice` evaluates its `let` once per copy, as `browser-tea` does).
    The `dom` lowering shares `movedLets`, so `browser/dom/LetInMarkup` and its port
    `browser/inline/LetInMarkupDom` now log their two `let`s in the order written, and
    `HelperBranchStatement` logs `loud` before its arm's throw: each as `browser-tea` writes it.
    Nothing newly refused: every program of the issue's pairs built before and builds now.
    Five cases of the class are open, each on the base too (#3218): a `let` only a call reads whose callee ignores it is
    still taken by the root and evaluated nowhere, a view helper's `let` read in an inner arm is
    evaluated twice per render, a `let` read only in an unread `let` nested in a value the markup
    reads is evaluated at the first pass only, an unread `let` whose value is markup is evaluated
    nowhere, and an unread one in a hole whose markup reads nothing else of the model at the first pass
    only. A statement that reads a `let` the markup reads too is refused (class 1), as `_ =` was
    already (#3219); before, the statement never ran. An arm whose value calls a view helper of
    the same module that has statements is a value, as such a call at a hole is (`Lower.armWhat`,
    #3224): before, the arm entered the helper's root in place and ran none of its statements,
    nor bound a `let` a statement kept where it is written, which a safe build reports as an
    INTERNAL ERROR and a fast one wrote as a `ReferenceError` (`HelperStatementShownTwice`, red
    before; `HelperUnreadLetShownTwice`). A `Show` has no value form for its body, so a `Show`
    whose branch has such an arm is refused (class 1), as one over such a named helper was
    already (#3225). An unread `let` of an effect other than `Debug`'s at the top of
    a `view`, refused before (class 1), is a statement, so it runs as `_ =` does: in the read set
    of what it reads.
    `browser/inline/UnreadDebugTodoLet`, `UnreadDebugLogLet`, `UnreadDebugTodoLetInHelper`,
    `DebugTodoLetOneArmReads`, `DebugTodoLetHelperArmReads`, `UnreadDebugLogLetChain`,
    `UnreadDebugTodoLetChain`, `UnreadDebugLogLetChainInHelper`, `UnreadDebugLogLetChainInLambdaHelper`,
    `PieceUnreadDebugLogLetChain` and
    `PieceUnreadDebugLogLet` (refused before, class 1), each red before in development and `--release`; the twins
    `UnreadDebugTodoLetRead`, `DebugTodoLetBothArmsRead` and `DebugTodoLetHoleArmReads`, which
    threw before as now, and `UnreadDebugLogLetReadInHandler`, which logged before as now.

    *Amended 2026-12-26 (#3227):* "in the read set of what it reads" was the read set of the
    value's term, and a term drops what its evaluation read: a `let`'s value is its body's, so
    `x = (y = if model.a > 1 then Debug.todo "boom" else 0; 3)` — or the same under `_ =` — had an
    empty read set and ran at the mount alone, and never threw. The same held for a `case` whose
    arms ignore its scrutinee and for a call of a function that ignores an argument, in the
    statement or in a function it calls; for a record field projected away; for `Debug.log`, whose
    term is its value and not its message; and for a `For`'s key. A site's read set now holds,
    for each effect its evaluation runs, `Debug`'s included, what the effect is handed and what
    decides whether it runs: a `case`'s scrutinee, a `?`'s operand, the left of `&&` or `||`
    (`write-sets.md`, *amended 2026-12-26*). The sites are each statement, `let`, hole,
    attribute, `For` and `Show`, and component node. Pure code adds nothing, so a site reads no
    more than it did where nothing it runs has an effect. That closes two of #3218's cases: an unread `let` in a
    hole whose markup reads nothing of the model, and a helper's statement that reads what its
    markup does not, each ran when the hole's markup reads changed and now runs when the
    statement's do. `browser/inline/StatementNestedUnreadLet`, `…Wild` and `…Deep`,
    `StatementCallsUnreadLet`, `StatementCaseScrutinee`, `HoleHelperUnreadLet`,
    `HoleHelperStatementOtherRead`, `ForRowUnreadLet`, `AttributeHelperUnreadLet`,
    `PropHelperUnreadLet`, `StatementProjectedField`, `StatementLogMessage`,
    `StatementAndOperand`, `StatementTryStopsLog`, `ForKeyUnreadLet`,
    `StatementCallsChosenFunction`, `StatementLogAsValue`, `StatementRecursiveLocalLog`, `HoleTypeDispatchDropped` and `StatementTryInReturnedLocal`, each
    red before in development and `--release`.
  - **A `let` several binding functions read**, directly or through another `let`, is a **memo
    node**: one binding entry of its own, in the `let`'s read set (`programLet`), which evaluates
    the `let` into a slot of the mount, and the functions that read it read the slot. A `let` binds
    once per pass that writes what it reads, and at the mount: never because its value is `===`
    the last one (rule 8). Its entry comes before every function that reads it (a lower ordinal),
    so a pass that writes the `let`'s reads computes it before any reader runs. A reader's read
    set holds the `let`'s reads (the write-set pass reads through the `let`), so every reader runs
    in such a pass too, and a reader that runs for its own reads alone takes the slot as it is.
    A `let` that throws throws in its entry, before any reader writes.
    A reader is counted per context a binding function enters (a function writing in the `view`
    and in an eager arm evaluates its `let`s once in each), and an event's handler value — or an
    argument of a helper call the event is in — is a reader that makes the `let` a memo node
    alone: the handler sends the value the last pass computed and evaluates nothing at the event.
  - **Where a `let` is bound.** A binding function binds the `view`'s `let`s it needs as it
    enters the `view`, before it enters a helper's markup, whose arguments may read them; a
    helper's own locals are numbered apart from the `view`'s, so only the values written in the
    `view`'s own declaration (its holes, its eager arms, the arguments of the calls it makes) are
    tested against its `let`s (`browser/inline/ViewLetHelper`).
  - **The statements** — `_ = e`, a `⊤` line, an `if` without `else` — run in one binding entry
    of their own, before every other entry, whose read sets are the statements' (the write-set
    pass records each statement's reads as a `let`'s, `programViewStatementGroups`, version 1.30):
    at the mount, and in each pass that writes what any statement reads. On `browser-tea`, which
    runs the whole `view` per render, a statement runs at every render instead; so a statement
    that reads nothing (`Log.info "view"`) runs once here, and a `Debug.log` of the model logs only
    when what it reads is written. That is a difference of when, not of what: a statement whose
    outcome can change runs every time it can.
    *Amended 2026-12-25 (#3170): the entry evaluates the `let`s and the statements in the order
    they are written* (`programViewStatementsEnter`, interface 1.51). It bound every `let` it needed
    first, as every entry binds them when it enters the `view`, and then ran the statements. So a
    statement that read `ys` above `zs = List.push ys x` read it after the push, which the ownership
    checker had accepted in place because it judges the statement's read at its own line
    (`ownership-kernel.md` §5.3): the build printed the pushed list where `browser-tea` and the
    language print the list before it (`browser/inline/ViewStatementBeforeWrite`, its dead twin
    `ViewStatementBeforeWriteDead`, `ViewStatementBeforeDictInsert`,
    `ViewStatementBeforeRecordUpdate`, and `ViewStatementBeforeWriteSlot` for a `let` with a slot,
    which the entry still reads from its slot). Now a statement reads each `let` as of its own line,
    which is the checker's order and the language's; no program the checker accepts changes what it
    computes, only when this entry computes it.
  - **Any other `let` of the body** — a pattern (`( a, b ) = …`), or one the tree does not move
    into the root — is evaluated by every binding function that enters the `view`
    (`programViewEnter`), so it is accepted only when its value is pure and total
    (`instSafeMode`): evaluating it once or n times cannot be told apart. One that may have an
    effect or throw is a limit of the compiler (class 1, at the `let`).
    *Amended 2026-12-31 (#3467):* so is one whose value has no effect (`mayHaveEffect`: no call the
    checker says may be impure or suspend, `Debug`'s included, and no markup written in the value),
    though it is not proven total: it may edit in place a list or a record it made
    (`List.push (mkList k) 9`, `bump (mkR k)`, since #1028 and #3460 not total), or not end, or
    stop on a host's exhaustion (a stack too deep, `language.md` §13.6); it throws nothing else,
    since what throws (`Debug.todo`, a host call) is an effect. Evaluated once or n times it cannot
    be told apart either: each evaluation makes and edits its own list or record, a write of a value
    the lowering keeps from one entry or one pass to another (a memo node, a slot) is refused by the
    ownership checker, which reads that value as kept (`ownership-kernel.md` §6.14), and the first
    evaluation meets a hang or a crash at the pass where the program meets it. Every entry evaluates
    such a `let`, so it is never evaluated by none. Before, such a
    `let` read by a `For`'s row was a limit, its list twin since #1028 and its record twin since
    #3460 (`browser/inline/ViewLetRowWrites`, under the sanitiser).
  A `let` several holes of a view helper or of an arm read stays refused as before (§8.4,
  `HelperArgTwice`), and so does one of another module's `view` (`PieceLetTwice`): their roots are
  entered once per call, and a memo node per call is not built. A `view` whose body past its
  `let`s is an `if` or a `case` (`Program.view_branch`), a call (`page shown`) or a markup value
  stays class 1 (`browser/tea/RootSelector`, `TemplateRootLets`, `TemplateRootValue`).
  *Amended 2026-11-23 (*A markup value*, below):* a body whose result is a `let` that names
  markup is that markup (`browser/inline/MarkupValueRootLet`).
- **A branch region** (*amended 2026-11-23, #966*). A `view` whose body past its `let`s is an `if`,
  a `case` or a call of a function whose body is markup (`Program.view_branch`), and an `html` hole
  of the `view`'s own markup whose value is an `if` or a `case` that is not an eager `when` (its
  arms read what the branch binds, have `let`s a hole reads, or call a helper), is a **branch
  region**: what `browser-tea` does for it, a switch tearing the shown arm down and making the
  other, compiled. At the mount node, a branch whose arms would be eager `when`s is a region too:
  several eager arms there would be several top-level nodes.
  - **One mount unit per arm.** Each arm whose result is one element written in place, or a call
    of a function of the program's module whose body is one element (`Arm.What.call`), is a
    template of its own, written as a `For`'s row is (§9, amended 2026-11-23): its HTML parsed
    once, a `make` that clones it, finds its elements and wires its events, and a `set` that
    writes its holes. An arm that is `<></>`, that no value takes (`Arm.dead`), or that never
    returns (`Arm.never`, `Debug.todo`: the choice throws as `browser-tea`'s render does) has no
    unit.
  - **One binding entry** in the read set of the whole branch value — the scrutinee and every
    arm's values, handlers included (`programHole`'s group of the hole, the root group for a
    `view`'s body) — evaluates the value once (`programBranchChoose`), binds the arm it takes
    (`programBranchBind`), evaluates every value of that arm, chooses the arm of each branch
    inside it the same way, and only then hands the runtime's `armShown` the arm's number, its
    `make` and its `set`. When the number is not the one shown, `armShown` removes the shown
    arm's node and puts the new arm's made node where the region stands — before the element
    after its hole, or at its parent's end, which is why a region must be followed by an element
    or by nothing — then calls `set`. The region's state is made at the mount by `region`; one
    at the mount node `own`s the arm shown, which `stop` removes, and one in an element goes with
    it. So a pass that writes the scrutinee and a value of the new arm writes the new arm once,
    with fresh nodes, from the model the pass holds; a pass that writes only a value of the shown
    arm writes it in place. No arm is skipped because a value is `===` the last one (rule 8):
    every write of `set` compares with what the node shows, as a row's does. The entry is coarser
    than the holes of an arm: a write any arm reads runs `set` of the arm shown.
  - **The entry is guarded by the arm:** only the arm the value takes is evaluated and written; an
    arm not shown holds no node and evaluates nothing (#459).
  - **A branch in an arm** is a region of the arm's unit, its state kept on the unit's row, its
    arm chosen and its values evaluated with the outer arm's, before anything is shown.
  - **Events are wired at each swap**, by `make`, and go through the dispatcher with the message
    `set` last kept (§9's rows): a listener of an arm a dispatch tore down, which the same event
    reaches as it bubbles, sends the message that arm last showed, as Elm and `browser-tea` do
    (`browser/tea/DetachedArmEvent`). A control in an arm is written back by every key, as a
    row's is (§8.3).
  - **`let`s.** A `let` of the `view`'s markup root that a region reads — through its value or an
    arm's — is a memo node, as one an event reads is: computed in a pass that writes what it
    reads, not in every pass of the region. The `let`s of a `view` whose body is a branch are
    bound as the entry enters the `view` (`programViewEnter`), once per pass of the entry, and
    `Lower` refuses one that may have an effect (`effectfulBranchViewLet`); its statements run in
    their own entry, as a `view` with `let`s' do. An arm's own `let`s are evaluated with its
    values. On `browser-tea`, which renders the whole `view` per message, a `let` with a
    `Debug.log` logs at every render; here it logs when what it reads is written, a difference of
    when, not of what (`browser/inline/ArmLetOnce`, `LetInMarkup`).
    *Amended 2026-12-11 (#2884, slice A11 of `plans/966-port.md`): a `let` of a branch's `view`
    whose effect is `Debug`'s is computed once per pass.* Every entry that enters such a `view`
    binds its `let`s — the region's entry, the statements' entry — so a `let` that may have an
    effect would run once per entry in a pass, more often than `browser-tea`'s once per render,
    which `language.md` §11.11 (*amended 2026-10-04*) does not allow: a `Debug` line may print fewer
    times or in another order, never more. It was refused, `Debug.log` included
    (`browser/dom/LetInMarkup`). Now a `let` of such a `view` that binds a value — no parameters,
    no lambda — and may have an effect of `Debug`'s alone is computed in **one entry of its own**
    (`Function.view_lets`), placed before every other entry, whose read sets are the union of
    every entry's that enters the `view`: it evaluates the `view`'s `let`s in the order they are
    written and writes each such `let` into a slot of the mount (`programViewLetSlots`,
    `programViewLetsEnter`, interface 1.49, master's 1.45), and every other entry binds that `let` to its slot
    and evaluates none of it (its pure `let`s are still evaluated where they are read, as before).
    A `let` an arm's markup root takes (`markupMovedLet`) is not one of them: it is evaluated with
    that arm's values, in the region's entry alone.
    So each such `let` runs at the mount and at most once in a pass, and only in a pass that runs
    some entry that reads the `view` — never more often than `browser-tea`'s render, which
    evaluates it at every message. The entry is made only for a page that has such a `let`; every
    other page is written as before, byte for byte. What stays refused, class 1, at the `let`: a
    `let` that may have an effect other than `Debug`'s, and a pattern (`( a, b ) = …`) that may
    have any effect, which was evaluated in every entry unrefused before and is now refused, with
    one class-1 text for both (`build/bad/inline/BranchViewLetEffect`); and, at the `view`, such a `let`
    beside another module's markup at the mount, whose factory enters the `view` before the first
    pass. A `view` whose markup is computed when the page runs (*A markup value at run time*:
    a branch with an arm computed at run time) has one entry that enters it and gets no slot; a
    statement there would be a second entry, and is refused, class 1, at the `view`
    (`build/bad/inline/ValueViewStatement`; it crashed the compiler before, with pure `let`s too).
    Pages: `browser/dom/LetInMarkup`, moved as `browser/inline/LetInMarkupDom` with
    `browser`'s transcript, unchanged; `browser/inline/BranchViewLetOnce`, a
    `Debug.log` `let` read by a statement and by the branch, checked against `browser-tea`'s
    transcript of the same source, whose extra lines are the renders that write nothing it reads.
    *Amended 2026-12-12 (#2975, code reader CR39): a memo node and a slot are kept, and the
    ownership checker is told.* A memo node is computed only in a pass that writes what it reads,
    and a slot once for every entry of a pass, so each holds a value that a later pass, or another
    entry of the same pass, reads; and every entry evaluates the `view`'s other `let`s again, from
    the slot. Before, `inline` told the checker it kept no `let` (`keepsNoLet`), and an in-place
    update of a memo node or a slot — `zs = { ys | n = ys.n + model.a + 1 }`, `List.push ys
    model.a` — was accepted and written again into the kept value in each pass or each entry: the
    build users get showed another page than the copying one. Now `keeps_let` is `keepsSharedLet`
    (every `let` of a root that may be the program's `view` whose readers are not all values of one plain write: a dynamic attribute, a text hole, an `html` hole whose value holds no branch and no lambda, or a hole's call of another module's function with its callee and arguments, of an element the root's markup reaches through elements and fragments alone (`plainSite`, `Tree.valueShape`); `Tree.mayBeProgramView`, interface 1.50, `Tree.letReaders`; `memos` checks each memo node
    against it in a safe build), and the checker reads each slot's `let` as kept
    (`ownership-kernel.md` §6.14), so such a write is refused, and the program writes a copy or
    makes the `let` anew from the model. A `let` that one plain write reads is no
    memo node, but a `const` of the one binding function that reads it, and a write of it still runs
    in place; one that several values read is read as kept whether or not their binding functions
    are one, which only costs a refusal where they are. Pages: the `browser/inline`
    pairs `MemoNodeRecordLive`/`Dead`, `MemoNodeListLive`/`Dead`, `MemoNodeForCaptureLive`/`Dead`,
    `MemoNodeShowCaptureLive`/`Dead`, `ViewLetSlotRecordLive`/`Dead`,
    `ViewLetSlotListLive`/`Dead` and `ViewLetSlotStatementLive`/`Dead`.
    *Amended 2026-12-27 (#3256, round set T): one answer for a memo node and for `keeps_let`.*
    `memos` counted a `let`'s readers by the binding functions that might read it, asked of the
    compiler (`valueReadsLet`). The compiler answers yes for a value it cannot see into: a row's
    capture, a path. So the rows of a `For` in an eager arm, which capture the model, counted as a
    second reader of a `let` that one text hole alone reads, and that `let` became a memo node.
    `keepsSharedLet` read the tree's exact readers (`Tree.letReaders`), found one plain write, and
    said the `let` was not kept. The checker then accepted `zs = { ys | n = … }` in place, and each
    pass wrote the kept `ys` again: the shipped build showed 11, 13, 16 where the copying one shows
    11, 12, 13, and a safe build stopped at `memos`' check. Now both come from one function,
    `letUse`: `shared`, `one_site` (every reader is a value of one plain write) or `not_view`.
    `keepsSharedLet` is `letUse == .shared`; `memos` marks only a `shared` `let`; and the lowering
    reads a `one_site` `let` as read, of its root's own values, by exactly the values the tree
    names and a hole's call whose argument is one of them (`Page.readsLet`); a later `let` reads it
    as the compiler says. Every use of a moved `let` is in a value of its root (`movedLets`), and a
    value of an arm or a row that reads it makes its branch's hole a reader too, which is no plain
    write, so a value of another root never reads a `one_site` `let`. A `let` that one binding
    function alone reads is still no memo node; one that several read and `letUse` does not call
    `shared` is never a memo node, and `letsOnce` refuses the page instead (class 1), so the
    lowering can no longer keep what it says it does not. Pages:
    `browser/inline/MemoLetArmForRecord`, `…ForList`, `…ForScalar`, `MemoLetCaseArmFor`,
    `MemoLetNestedArmFor` and `MemoLetArmKeyedFor`, each a crash of the safe build before;
    `MemoLetArmHelperFor`, whose `For` is a helper's, and `ViewLetOtherModuleText`, whose `let`
    another module's helper reads, right before as now; and
    `MemoLetArmForRowReadsLet`, whose rows read the `let`, which is then a memo node, and whose
    update in place stays refused.
  - **What stays refused** (class 1, at the hole or the `view`): a branch whose choice of arm may
    have an effect (`Branch.selector_effect`, version 1.31), which `browser-tea` evaluates at
    every render and the region at a pass of its read set; an arm that is any other markup value
    (`Arm.What.value`), more than one node, or has `let`s no hole reads (`Arm.statements`; *amended
    2026-11-24:* compiled, *An arm's statements* below); in an
    arm, what a `For`'s row refuses (§9: a helper's markup, a component, a `Show`, an attribute
    that is not a property); a branch in a `For`'s row (*amended 2026-11-23:* compiled, §9, *A
    branch in a row*); a region inside an eager arm, a helper's
    markup or another module's markup; a region followed by anything but an element or its
    element's end, or in a control whose value changes; and a region on a page that prerenders.
    `build/bad/inline/Region*/`, `build/bad/prerender/ViewBranch/`; the pages are
    `browser/inline/Region*` and the `browser/tea` pages copied beside them.
    *Amended 2026-11-23 (#2498):* a view helper whose body is the branch is not a region inside
    a helper's markup: the helper has no markup around the branch, and the region stands at the
    hole that calls it (§8.4, *A view helper whose body is a branch*).
    *Amended 2026-12-10 (#2681, the owner's decision of 2026-12-03; #2792): a branch whose
    choice may have an effect is compiled.* The first row of *What stays refused* is withdrawn,
    for a region of the page, a branch at the top of a `For`'s row and a branch inside a unit.
    A branch whose arms would be eager `when`s (D-b) and whose choice has an effect other than
    `Debug`'s is a region too: each `when` evaluates the choice again, so two `when`s would draw
    twice and could show both arms.
    The choice is evaluated once per message, in the group every handler passes: a value that
    may have an effect other than `Debug`'s reads the host input ω (`write-sets.md`,
    *Host-dependent parameter values, 2026-10-15*), which every dispatch conflicts with, so the
    region's entry — or the `For`'s write, whose units choose their arms in `set` — is in every
    key's pass, as a hole value that may have an effect already is
    (`browser/inline/EveryRenderNested`, `GroupedReads`). Each pass evaluates the choice once, as
    `browser-tea`'s render does, and `armShown` (`rowArm` in a unit) makes an arm again only when
    the number it is handed is not the one shown; a choice that keeps its arm writes the arm in
    place. `language.md` §11.11 and §6 stay as written: every message draws, and no draw is
    memoised. A choice whose only effect is `Debug`'s reads no ω and is evaluated when what it
    reads is written, a difference of when (above). `build/bad/inline/RegionSelectorEffect/`, such
    a choice, builds and is withdrawn into the page `browser/inline/RegionChoiceLog`;
    `Branch.selector_effect` is still given (interface 1.31) and no longer read. Pages:
    `browser/inline/BranchOnce`, copied from `browser/tea/` with its transcript but for form, and
    `BranchChoiceEffect` (the three places, a message that writes nothing the branches read, one
    draw logged per branch and message).
- **A `Show`** (*amended 2026-11-23, #2636, #966*; `language.md` §11.18). A `Show` among the
  children of an element of the `view`'s own markup is a branch region of two arms — the
  fallback, and the body with `v` bound — that also remounts the body when its key changes.
  - **The arms.** The body is a `For`'s row with one item (§9, amended 2026-11-23): a lambda
    whose result, past its `let`s, is one element written in place, planned as a row is (a `For`
    in it, mixed text, its events and controls); its captures are evaluated where the `Show`
    stands, and its values with `v` bound (`cx.rowValues`). The fallback is absent (nothing is
    shown), one element written in place (`programShowFallback`, its values evaluated where the
    `Show` stands), `<></>`, or `Html.text e` (`programShowFallbackText`, version 1.36): a text
    node made with the arm, whose text is `e`, written by `text` as a text hole's is. Any other
    body or fallback is a limit of the compiler (class 1).
  - **One binding entry** in the `Show`'s read set — its `when`, its key function, its fallback
    and its body, which the write-set pass records as one edge (`write-sets.md`, *a `Show`'s
    arms*) — evaluates the attributes as `language.md` §11.18 orders them: `when` once; then, on
    `Just v`, the key, `f v` or `v` itself, once, and every value of the body; on `Nothing`, the
    fallback's values. *Corrected 2026-11-24 (#2662):* the first text evaluated the fallback's
    values whichever arm was taken and said a `Debug.todo` in it threw while the body was shown
    "as on `browser-tea`"; `browser-tea` does not, for a fallback written in place, which is a
    kind of its own there, patched only while it is shown. `language.md` §6 and §11.18 now say a
    fallback is evaluated only while it is shown, #459's rule for an arm, as a `For`'s is (§9);
    so a `Debug.log` or a `Debug.todo` in it runs at no pass that shows the body. An `Html.text
    e` fallback is a value `browser-tea`'s `view` builds at every render, so there it is
    evaluated at every render, a listed difference (`browser/inline/FallbackShownOnly`;
    `ShowFallbackThrows` agrees with `browser-tea`). The body is evaluated only when it is taken (#459), and all of
    it before anything is shown, as a region's arm (*Evaluation order*). Then the runtime's
    `keyShown(state, k, key, make, set)`: arm `k` — 0 the fallback, 1 the body — shown as
    `armShown` shows it, and made afresh, the shown arm's node removed, when `key` is not `===` the
    key the region last showed (`language.md` §11.18's remount: inputs' text, focus and scroll
    are thrown away). The key is kept in a field of the region's state apart from the arm's
    number, so no key value can be taken for an arm number. `set` runs at every pass of the
    entry, kept or new: nothing is skipped because `v` is the same object (rule 8).
  - **By identity** (`keyed`, `keyed={True}`; this is a `Show`, which is not restricted as a `For` is, §11.18), an item an arm wrote in place is the same object,
    so the body is not remounted where `browser-tea` remounts it: the table of `language.md`
    §11.18 read with §9's *Identity*, and the same listed difference as a `For` keyed by
    reference. By key, the two agree.
    *Amended 2026-11-27 (#2729): **a `Show` keyed by identity**; the bullet above is
    superseded.* It kept the shown record as its key and compared it by `===`, a breach of
    `boundary.md` §9.4.8 and of rule 8: once `update` wrote the record in place, the build users
    get kept the body that the build that copies, and `browser-tea`, made anew
    (`browser/inline/ShowAndBranches`, whose golden had held the in-place page). Now the runtime
    keeps no value that may hold a record or a list. By identity over a value that is
    primitive-`eq` (`Show.value_is_primitive`) or identity-safe (`Tree.identitySafe`: it holds no
    record and no list, so nothing writes it in place), the key is still the value, kept and
    compared by `keyShown`, which `boundary.md` §9.4.8 allows. **Over any other value, the
    write set decides**: the `Show` has no key, its entry shows its arms by `armShown`, and a
    **renewal entry** of its own stands just before it, in the read set of the payload's
    identity alone (`HoleFacts.selector_group` of the `Show`, interface 1.45; `write-sets.md`,
    *a `Show` keyed by identity*): the `Just`'s payload, not what the body or the fallback
    reads. A key whose writes conflict with that read set may make the payload another object
    (`write-sets.md` §1.3), so its pass runs the renewal entry first, which marks a shown body
    (`renew(state)`); the `Show`'s entry, which the same pass runs, then removes it and makes a
    new one, or shows the fallback. A shown fallback is kept, as it was. Where the pass gives no
    such read set, the `Show`'s whole read set stands for it: the body is a new one at the pass of
    every key whose writes conflict with that read set (its statement groups and the controls'
    buckets, which also run the entry, do not renew it). So whether the body is a new one depends on the source and the message, never
    on whether the arm wrote the record in place or copied it: both builds print the same page.
    Against `browser-tea`, which compares the record by identity at every render, it differs only
    where the write set over-approximates — an arm that may give back the very same record, as
    `Maybe.map model.user (λu → u)` does, makes a new body — and where a `when` builds a new
    record at each evaluation from what no key writes, which `browser-tea` remounts at every
    render and `browser-inline` never. Pages `browser/inline/ShowIdentityWrites` and
    `browser/tea/ShowIdentityWrites` (the listed difference in their headers) and
    `browser/inline/ShowAndBranches`, whose golden is the page the copying build prints.
  - **What stays refused** (class 1, at the `Show`): a `Show` that is not among an element's
    children in the `view`'s own markup — at the `view`'s top, in a fragment, in a `For`'s row, in
    a region's arm, in a helper's or another module's markup; one followed by text, a hole or a
    `For`, or inside a control whose value changes, as a region; one on a page that prerenders;
    a `when` or a key function that may have an effect, which `browser-tea` evaluates at every
    render (`programShowEffect`, version 1.36); a body that is not one element — a branch, a
    named function — and a fallback that is any
    other markup value. `build/bad/inline/Show*/`; pages `browser/inline/Show*` and the
    `browser/tea` pages copied beside them.
    *Amended 2026-11-24 (#2637, #966):* a body that is a lambda whose body, past its `let`s, is an
    `if` or a `case`, and a body that is a named function of the program's module, are compiled
    as a `For`'s row of the same shape is (§9, *A row whose top is a branch*, *A named row
    function*): the body's arm `make` is the runtime's `emptyRow`, and its `set`, given the row
    `keyShown` made or kept, hands `rowArm` the arm chosen with `v` bound; a key change remounts
    the whole body, its arm chosen afresh. A `For` with a `fallback` in the body is compiled (§9).
    `ShowBodyBranch/` builds and is withdrawn; `ShowBodyFragment/` (an arm of two elements)
    stays refused. Pages `browser/inline/NamedRows` and `browser/tea/ShowValueArms` copied beside
    it.
- **What follows a `For`, a region or a `Show`** (*amended 2026-11-24, #2625, #966*). Each of
  them puts its nodes before a node the mount holds — the element after it, or nothing at its
  element's end — so until now one followed by text, a hole, another `For`, region or `Show` was
  refused: a text of the markup has no node the mount can find, and two of them before one element
  would change places when the first one's arm changed. Now one followed by anything but an
  element stands before **an empty comment of its own**, written in its place in the markup as
  dom-expressions writes one, `<!>`: the parser keeps a comment where it is, between two texts as
  well, and it changes no layout, style, `textContent` or `querySelectorAll("*")` — the page's
  element numbering is unchanged. The mount finds each comment once, as child `k` of its element
  (`childNodes[k]`, `k` counted as the parser makes the children, a run of texts one node), before
  it makes any text (*A text hole*, above) or region state; the `For`'s rows, the region's arm or
  the `Show`'s arm are then put before that comment as they were before the element. So each keeps
  its place whatever the others do: `browser-tea` keeps a comment at each such place too
  (`<!---->`), and the transcripts agree there. One followed by an element, or by nothing, keeps
  no comment, so every page that built before builds to the same bytes; a comment costs its page
  `<!>` and one lookup at the mount. A text before a comment is made before it. What stays refused:
  the same shapes in a `For`'s row or a region's arm (`RowBranchBeforeText/`, §9), where no
  comment is written yet; one inside a control whose value changes. `ForBeforeText/`,
  `ShowBeforeText/`, `RegionBeforeText/` and `HelperBranchBeforeText/` build and are withdrawn;
  the page is `browser/inline/MarkerPlaces`.
  *Amended 2026-11-24 (#2625, #966): in a unit too.* A `For` or a branch region in a `For`'s row,
  in a region's arm or in a `Show`'s body, followed by anything but an element, stands before an
  empty comment of its own in the unit's template (`RowPlan.markers`), `<!>` as on the page.
  `make` finds each once, as child `k` of its element (`childNodes[k]`, a run of texts one node,
  counted over the template's children: a text that `make` makes is not one), before it makes
  any text; a text before the comment is made before it (`anchor_marker`), one after it before
  the next element or at the end, so the order is the source's whichever arm shows and however
  many rows the inner `For` has. A region's state is made before the comment; a `For`'s comment
  is kept as the row's `c<k>`, before which its `set` puts the rows and its fallback's region.
  A unit with no such shape builds to the same bytes. What stays refused: a `Show` in a unit (as
  before); one inside a control whose value changes; and one in a `pre` or a `listing` whose first
  text begins with a newline, which the parser drops, so the comment would not be where its place
  says (`RowMarkerPre/`; the review of this slice: a `TypeError` in Chrome, which happy-dom, keeping
  the newline, does not show). `RowBranchBeforeText/` builds and is
  withdrawn; the page is `browser/inline/RowMarkers` (checked against `browser-tea` for the same
  source, its comments apart), the golden `emit/release/inline/RowMarkers`.
- **An arm's statements** (*amended 2026-11-24, #2625, #966*). An arm of a branch region — of
  the page, of a unit (a branch in a row, an arm or a `Show`'s body), of a row whose top is a
  branch, or of a view helper whose body is the branch — may have `let`s no hole reads
  (`Arm.statements`: `_ = e`, a `⊤` line, a `let` nothing reads), an arm of `<></>` too, which has
  no unit (an eager `if` with such an arm is a region). They run in the choice of the arm:
  `programBranchChooseAll` (version 1.40) is `programBranchChoose` with the taken arm's
  statements evaluated where they are written among its other `let`s, so a `let` both a statement
  and a hole read is evaluated once, and one a root took is bound all the same (`let_force`). The
  choice runs at each pass of the region's entry, or of the unit's `set`, so the entry of a region
  — and the write of the `For`, the `Show` or the region whose units hold such an arm — is also
  in the read sets of every arm's statements (`programBranchStatementGroups`, version 1.40, the
  groups the write-set pass records for them as for a `view`'s statements). So a statement runs at
  every pass that writes what it reads, and at the mount; on `browser-tea`, which renders the
  whole `view` per message, it runs at every render, and not in a row or a helper call it skips
  because its inputs are the same: a difference of when, not of what, as for a `view`'s
  statements. A statement that throws (`Debug.todo`) stops the page as the arm is chosen,
  before anything of it is written. A choice that may have an effect stays refused (above), so
  the branch's value evaluated again by a later pass has no effect of its own. A `let` a root
  took — an arm's of a view helper's branch (§8.4) — is evaluated with the arm's values, after
  the choice, so a statement written after it runs before it: `HelperBranchStatement`'s
  `Debug.todo` throws before the line its `loud` logs, which `browser-tea` writes first (a
  difference of order). Pages
  `browser/inline/ArmStatements` and `HelperBranchStatement` (checked against `browser-tea` for
  the same source: the same DOM but for markers, and log lines that differ in number, not in
  what they say), and `ArmStatementsEmpty` (the review of this slice: an arm of `<></>` lost its
  statements, its `Debug.todo` never ran); `build/bad/inline/RegionArmStatements/` and
  `HelperBranchStatement/` are withdrawn. The golden `emit/release/inline/ArmStatements`.
- **A markup value** (*amended 2026-11-23, #966*). `browser-inline` has no run-time value of the
  markup type, and still compiles markup that a program holds in a name, passes or returns, when
  the compiler can see which root the name stands for. Such a name is a **name for a markup
  root**, never a value: no code evaluates it, nothing is stored, and there is nothing to compare.
  - **What is a name for a root.** (a) A `let` whose value is markup written in place, of the
    `view` or of a view helper (`namedMarkupLet`). (b) A constant of the program's module whose
    body, past its `let`s, is markup: a view helper of no parameter (§8.4). (c) A view helper's
    parameter whose argument, at the hole's call, is markup written in place or such a constant,
    when only `html` holes of the helper read the parameter (`markupArgSlot`). (d) The result of
    a view helper or of the `view` that is a `let` of kind (a) (`resultRoot`): the helper's markup
    is that root.
  - **What it compiles to.** Each `html` hole that reads the name enters its root in place, as a
    view helper's call is entered (§8.4): the root's elements are the page's, in document order;
    its holes are bindings in their own groups (`programHole`); its events are wired as any
    event of the unit is. Two holes that read one name are two copies, with their own elements
    and listeners and the same groups, as two calls of one helper are and as `browser-tea` shows
    one `Html` value at two places. A constant is entered on the path its hole extends, since
    the write-set pass walks it there; a `let`'s root and an argument's are entered on the path
    they were walked on — where the `let` is bound, or where the call's arguments are evaluated —
    so the hole adds no step. An argument's root reads its values in the caller's context. The
    argument itself is bound to `undefined`, which no code reads: a read of such a parameter
    that code evaluates is refused (`markupParamRead`), and one no code evaluates — a `let` of
    the helper nothing reads — is left out, as any such `let` is. A constant is also a branch
    region's arm, a call of no argument (`Arm.What.call`).
  - **When it is written.** Only by the writes of its holes and attributes, in the read sets the
    write-set pass gives each of them: a pass that writes what a copy's hole reads writes that
    hole, in place, and nothing else. Nothing is rebuilt, and nothing is skipped because a value
    is `===` the last one (rule 8 of `CLAUDE.md`): the name has no value to compare. A `let` its
    root takes (`Root.lets`) is evaluated by each copy's binding, as each call of a helper
    evaluates its own; `browser-tea` evaluates it once per copy too (`browser/inline/MarkupValueLetTwice`).
  - **What stays refused** (class 1, at the hole, the read, the call or the constant): any
    other read of the name — a `let` of markup passed to a helper, put in a list, a record or a
    `Maybe`, or read by code that is not a hole; a parameter read by code; an argument whose
    markup reads a `let` of the caller or has `let`s of its own, since the caller's `let`s are
    bound where the caller's values are and not where the helper's hole enters the root (*the
    review of this slice*: it built, and the page threw); a constant under `Html.map`; a `let`
    of markup in a branch's arm or a `For`'s row; and markup a helper returns through an `if`, a
    `case` or a call (#2498). Markup held in the model stays §8.7's `MarkupValue/` rule (class
    3). `browser/inline/MarkupValue*`, `LetOneOwner`, `LetMarkupHandler`;
    `build/bad/inline/MarkupLetArgument/`, `MarkupLetRead/`, `MarkupArgumentReadsLet/`.
    *Amended 2026-11-23 (#2498):* markup a helper returns through an `if` or a `case` is
    compiled where a hole calls the helper (§8.4, *A view helper whose body is a branch*);
    markup it returns through a call stays refused.
- **A markup value at run time** (*amended 2026-12-10, #2786, #966; slice A1*). `Html msg` is an
  ordinary value, as in Elm: markup a program holds in a record, a list or a `Maybe`, returns
  from a function the walk cannot enter, or builds with `Html.text` and `Html.map`, is compiled.
  Markup written in place, and every name for a root above, are still entered in place: the
  template stays the architecture, and a value is the fallback where no walk can say which
  markup a hole shows. A value is a **block** of a compiled kind, never a tree compared with
  another (rule 8: no virtual DOM).
  - **A block** is `{ k, v }`. `k` is its **kind**, one per markup root the compiler writes as a
    value, hoisted once in the root's module: the root's template, parsed once (`forTemplate`);
    `m(d)`, which clones it, finds its elements and wires its events as a row's `make` does
    (§9), each event handing its message to the dispatcher `d`; and `s(i, v)`, which writes `v`
    into instance `i` as a row's `set` does, every write guarded by a compare with what the node
    shows (`text`, `prop`, the attribute and list writes above). `v` holds the values of the
    root's holes, attributes and events, evaluated where the markup is, in `language.md` §6's
    order, as Elm evaluates a `view`; a root whose values the lowering evaluates
    (`cx.grouped`) is evaluated in a function called there, its inputs and `let`s bound first.
    A hole whose value is a call of a top-level function (`Hole.call`) is called after the root's
    other values, since the compiler makes the call where the value is read: a difference of
    order that only a `Debug.log` shows (`browser/inline/HelperSkip`).
    An instance is an object whose `n` is its one node. `Html.text s` is a block of a text node;
    `<></>` one of an empty comment, as a row of an empty arm is (§9); and `Html.map html f` one
    whose instance shows `html`'s, its messages handed to the dispatcher through the `f` its last
    `s` kept. The two primitives bind to the runtime's `valueText` and `valueMap`
    (`Lowering.primitives`, interface 1.47, master's 1.43), since `text` is the runtime's text binding.
  - **A value hole.** An `html` hole that no walk enters in place — a call of a function that
    returns markup it computes, of a view helper that calls itself, has `let`s no hole reads or is
    under `Html.map`, of another module's function that is not written as pieces, or a branch with
    an arm that is markup computed at run time — and every `Maybe (Html msg)` and `List (Html msg)`
    hole is a **value hole**. Its state, the runtime's `valueSlot`, stands where a branch region
    would (before the element after it, before an empty comment of its own, or at its parent's
    end); one binding entry in the hole's read set (`programHole`) evaluates the value and hands it
    to `valueShown`. A block is written into the instance shown when their kinds are the same, and
    replaces it otherwise; `Nothing` removes the instance; a list is matched by position, each
    instance written with the block at its place, replaced when the kind differs, made past the
    end and removed past the list. The kind compared is a hoisted constant of the compiler, which
    no program can write: nothing is skipped because a value is the same object, since `s` writes
    every value and each write compares with the page (rule 8). A hole in a `For`'s row, in an
    arm, or in a block, whose value is markup that is not a branch the unit writes in place, is a
    value hole of the unit (`RowOp.value`): `make` keeps its state as the row's `g<slot>`, and
    `set` shows the value. A helper call that becomes a value hole runs its statements where it is
    evaluated, at each pass of its read set, where `browser-tea` runs them at every render and
    skips a call whose arguments are the same: a difference of when, not of what.
  - **A row whose node is a value** (§9). A `For` whose row function's result is markup computed
    at run time — a lambda whose body is a call or a branch with an arm that is, a named function
    that is another module's or returns such markup — has rows made as an empty comment
    (`emptyRow`), whose `set` evaluates the row function's result and shows it as the row's node
    (`rowValue`), in the comment's place or the replaced instance's; `forRows` moves and removes
    that node.
  - **A `view` that computes its markup.** A `view` whose body is a call, or a branch with an arm
    that is markup computed at run time (`Program.view_branch`), is one value hole at the mount
    node, in the read set of the whole `view` (`programHole` of no node), whose value is `view
    model` evaluated as code (`programField(.view)`, interface 1.47, master's 1.43). A document's (§10.2) is
    evaluated once per pass: its `body` shown and its `title` written from the one value
    (`programRecordField`), so a `let` of the helper that makes both runs once.
    *Amended 2026-12-28 (#3289):* a `view` that is another module's function, `view = View.view`
    (`Program.Shape.other_module`), is the same value hole, as `view model = View.view model` is:
    its value is that call, and its markup that module's blocks. It was class 1, with "Declare
    `view` beside the program", which the Ball machine's port (#3290) and its split (model,
    messages and scene in `View`, the program in `Main`) could not take without a line a reader
    would not guess. On a page that prerenders it stays class 1, as every `view` that computes
    its markup does (`build/bad/prerender/ViewOtherModule`). Pages `browser/inline/ViewOtherModule`
    and `DocumentViewOtherModule`.
  - **Events and controls.** A block's events go through the dispatcher with the message `s` last
    kept, as a row's (§9); a page with a value hole has its dispatcher, and every key reaches it.
    The page cannot see which kinds a hole will show, so a value hole, and a value row, is written
    back by every key's handler, as a region whose arm holds a control is (§8.3, *Controlled
    inputs*).
  - **What the compiler emits.** Under run-time values, an exposed declaration whose body is
    markup, in a module with no program call, is lowered as code, since another module may call
    it for its value; a root another module writes as pieces is consumed only while the program's
    `view` names its function as the callee of a hole's call alone (`Emit.markConsumed`), and any
    other name of it there — an argument of `List.map`, a partial application — keeps it.
  - **Measured** (rule 8; `bench/ui`'s table benchmark, script ms, median of 6, throttled, a
    loaded 16-core host, 2026-12-10). The value path is the fallback, not the architecture: the
    table app with its rows as `{List.map model.rows (viewRow model _)}` against the same app with
    a keyed `For`, and Solid 2. Create 1k: values 7.29, `For` 7.20, Solid 2 6.73; update every
    10th: 5.83, 8.12, 3.50; select: 7.23, 10.6, 3.63; swap: 5.17, 6.56, 3.02; remove one: 11.0,
    4.37, 2.16; clear: 29.8, 24.4, 21.4. A list of values is matched by position, as Elm's
    `Html` is without `Html.Keyed`: a removal rewrites every row after it, so it is the one
    operation where values trail the `For` by more than noise. Neither inline path reaches Solid 2
    on this host; the `For`'s gap is #302's, and a keyed list of values is not built — write a
    keyed `For` where rows move.
  - **What stays refused.** Markup that the `view` reads from its model — a hole of the `view`'s
    own markup whose value is the model parameter or a path through it, `{model.header}`, or a
    `view` whose body is one (`programModelValue`, `programViewModel`, interface 1.47, master's 1.43) — is §8.7's
    language rule, class 3 (the owner's decision for #966): keep in the model the data the markup
    shows, and write the markup in `view`. Markup that reaches the model through `update` and is
    read through a call (`Maybe.withDefault none model.picture`) is not told apart from any other
    value and is a block: the rule protects no guarantee the runtime needs, and refusing every
    such read would take the model's type, which the lowering does not have. A class-1 limit: a
    `For`, a `Show` or a component in a block's markup; markup of more than one node held as a
    value (a fragment of several); a value hole inside an eager arm, in another module's markup
    written as pieces, inside a control whose value changes, or on a page that prerenders; a
    `view` that computes its markup on a page that prerenders. A read of a `let` or a parameter
    that names a root, by code, stays refused as above (*A markup value*). Whether the class-3 rule stays is
    the owner's (#2870); a throw in a later binding leaves a value hole written, as a region (#2868).
    *Amended 2026-12-10 (#2870, the owner's decision of 2026-12-10): markup in the model is a
    value.* The class-3 rule above is withdrawn: it protects no guarantee (CLAUDE.md rule 7), and
    markup that reaches the model works at run time as any other markup value does. A hole of the
    `view`'s own markup whose value is the model or a path through it (`{model.header}`), and a
    `view` whose body is one, are value holes like any other: written when the key's writes name
    the path they read, never on an identity check (rule 8). `programModelValue` and
    `programViewModel` (interface 1.47, master's 1.43) are still given and no longer read. §8.7's row and the
    plan's "markup in the model stays class 3" go with it. `build/bad/inline/MarkupInModel/`
    builds and is withdrawn into the page `browser/inline/MarkupInModel`;
    `browser/tea/TemplateMixedValue` and `TemplateRootValue` move with their transcripts but for
    form, and `TemplateValue` now stops at a `*` key of lost precision, a function its message
    carries applied to the model (§8.7, class 4; #2886).
  - **A `Bool` hole** is a text hole: its text is `String(b)`, `true` or `false`, as `browser-tea`
    writes it (*amended 2026-12-10*).
  - **Fixtures.** `build/bad/inline/HelperBranchLet/`, `HelperBranchValue/`, `HelperNamedElsewhere/`
    and `MarkupArgumentReadsLet/` build and are withdrawn, each now the page of its name in
    `browser/inline/`; `ForRowFunction/` and `ForRowOtherModule/` build too (§9, *A row whose
    node is a value*); `OwnershipWarningBeforeLowering/` now ends at the class-3 refusal of markup
    the `view` reads from its model. The new page `browser/inline/MarkupValues` holds the shapes:
    a record of markup shown twice, a list whose kinds change by position, a `Maybe` that flips,
    `Html.map` of a value, an event in a list, and a control in a block written back.
- **A unit of several nodes** (*amended 2026-12-10, #2790, #966; slice A5 of `plans/966-port.md`*).
  Markup of more than one top-level node — a fragment, `<><dt>{k}</dt><dd>{v}</dd></>` — is
  compiled wherever one element was: as a `For`'s row, as an arm of a branch region (an `if` or a
  `case` in a hole, a row whose top is a branch, a `Show`'s body, a fallback), as a markup value
  (a block, a component's children written between its tags), and as the `view` itself. Elm has no
  fragment (`Html msg` is one node, and `Html.Keyed.node` keys one node per child); `browser-tea`
  and Solid have them, Solid as a list of nodes that a `For` or a parent moves together. So does
  `browser-inline`: such a unit is a **range of sibling nodes**.
  Markup whose one node is a `For`, a text, a hole or a component — an arm of a `case` that is a
  `For` (`build/bad/everywhere/ConduitRowErrors`) — is a unit of that one node, the same way.
  - **The template.** The unit's top-level nodes are serialised as one string and parsed in a
    `template` element, whose content — a document fragment — every instance clones whole
    (`fragmentTemplate(html, wrapped)`; for a block kind `fragmentClone`, which parses at the
    first clone as `valueClone` does). A unit of SVG or MathML elements other than `<svg>` or
    `<math>` is parsed inside that root (*SVG and MathML*, below), and its children are taken out
    of it into a fragment (`wrapped`). Every element of the unit, each top-level one too, has its
    place in document order and is found by the clone's `querySelectorAll("*")` before the clone
    is put anywhere; its texts are made and its comments found in the clone, as a row's are.
  - **Its ends.** An instance is `{ n, l }`: its first and its last top-level node. Both are nodes
    the unit writes in place and keeps for the instance's life — an element, a text, a text a
    text hole writes, or an empty comment of its own. A unit whose first or last top-level child
    is a `For`, a branch region, a value hole, a component or a `Show` gets an empty comment there
    (`<!>`, as *What follows a `For`, a region or a `Show`* writes one), so its ends never change
    while its rows, arms and values do. A `For`, a region or a value hole at the unit's top level
    stands before the node after it — an element, or a comment — which is then always the unit's.
    Every node between the two ends is the unit's.
  - **What the runtime does with it.** A unit of one node keeps its `n` alone and is moved as
    before. One of several also carries `l` and `x`, the runtime's `nodesRange`, and is moved,
    removed and replaced by every node from `n` to `l` in order: the runtime's `nodesPut`,
    `nodesDrop`, `nodesSwap` and `nodesHave` call a unit's `x` when it has one, and otherwise do
    what they did with its one node, so a page with no unit of several nodes ships no
    `nodesRange`. So `forRows` moves a row of several nodes as one row, by the same longest
    increasing subsequence, and a row holds the focus when one of its nodes does; `armShown` and `rowArm` show an arm of several nodes; `valueShown` and
    `rowValue` a block of several nodes; `Html.map` of one is one too. What stands at a unit's top
    level is made before the unit is in the page, so it is made with no parent, and the runtime
    reads the parent from the node it stands before (`before.parentNode`), the unit's own.
  - **A `view` of several top-level nodes.** The page's string is parsed into a fragment
    (`fragmentTemplate`), its elements found, its comments found and its texts made there, and the
    fragment appended to the mount node after the first pass (`mountAll`), which registers what takes it out: every node
    from the view's first top-level node to its last, and so every row, arm and value between
    them. A `For`, a region, a `Show` or a value hole at the `view`'s top level stands before the
    node after it, as in an element, its parent the mount node; the view's first and last nodes
    get comments as above. Before, such a `view` was refused (*a `view` of more than one top-level
    node*), and a `For` at its top level too. A `view` whose body is one node, or a branch, builds
    to the same bytes.
    *Amended 2026-12-27 (#3248):* a `view` that is one element **of its own** — written in the
    `view`, not put there by a hole — is the page's node, and the walk numbers its descendants;
    a `view` of one hole that puts elements in place — a call of a helper written in place, or
    another module's root — is a unit at the mount node as `unitTop` reads an arm or a row. Its
    top-level elements are numbered too, so the element a helper puts at the top is the first the
    fragment's `querySelectorAll("*")` lists. One eager `when` alone at the mount node is a branch
    region, as two are: its element would be the page's node and comes and goes. Any other `view`
    of one node — a region, a value, a text, a component — numbers nothing at its top and mounts as
    it did. Before, such
    a `view` mounted as one element whose own place the walk had counted and the list had not,
    and every element it named was the next one: the page stopped at load. That is the one rule
    of which nodes count, and a safe build checks it (`Page.checkNumbering`): each place the walk
    gives is the element's index in document order in that list, and every place code refers to
    is one of them. Another module's root at a unit's top level is placed as an element is.
    Another module's root whose own top element a hole puts there (`<>{helper x}</>`) is not one
    element of its own, and stays refused (*writes another module's markup as pieces when it is
    one element*). A page that prerenders still refuses a `view` of one node that is not an
    element of its own. Pages: `browser/inline/FragmentOne*`; refusal:
    `build/bad/inline/PieceFragmentOfHelper`.
  - **Measured** (rule 8). A unit of one node runs the code it ran, but that each move, removal
    and replacement reads its `x` first. A page with none pays for those four small functions and for
    `parentOf`, the parent read above: 29 to 125 bytes of brotli on the twelve
    `emit/release/inline/` goldens that hold a `For` or a region, about 2 to 9% of those small
    pages and nothing that grows with the page. Time, `bench/ui`'s table benchmark (its keyed `For` of
    one-element rows on `browser-inline`, release, script ms, median of 6, a loaded 16-core host,
    2026-12-10), master against this slice against Solid 2: create 1k 7.39, 5.36, 7.19; swap 6.47,
    5.85, 2.09; remove one 2.52, 2.57, 1.01; clear 20.1, 19.6, 19.1. The slice is within the noise
    of master on every operation; the gap to Solid 2 on swap and remove is #302's, as before.
  - **What stays refused** (class 1): a unit of several nodes on a page that prerenders (the
    string form and the takeover read one top element); a `Show` at a unit's top level, as in a
    row (§9); a `view` of several top-level nodes that holds another module's markup written as
    pieces at its top level. A fragment inside a fragment is read as its children, as HTML reads
    it. `build/bad/inline/ForRowFragment/`, `RowTopBranchFragment/` and `ShowBodyFragment/` build
    and are withdrawn into pages of their names, each checked against `browser-tea`'s transcript
    of the same source; `browser/inline/FragmentUnits` and `FragmentView` hold the other shapes.
    *The review of this slice* found three shapes refused that this text compiles, now compiled: a
    `view` whose body is one `For` or `Show` (not written in a fragment), an arm of a hole's
    branch that is one `For`, and a view helper whose body is a fragment with a `For`, a `Show` or a
    text hole at its top level, called in an element: no element's walk holds such a fragment in
    place, so the call is a value (*A markup value at run time*). Pages `browser/inline/ViewFor`
    and `HelperFragments`.
- **Markup built from data** (*amended 2026-12-11, #2787, #966; slice A2 of `plans/966-port.md`*).
  `Html.Markdown` (`markdown.md` §5) is markup a program builds from data it has only at run
  time: a `For` over a document's blocks whose rows each choose their markup with a `case`, and
  call the renderer again for a block quote's or a list item's blocks. Elm's model is
  `elm-explorations/markdown`'s `toHtml`, a function from a `String` to an `Html msg` like any
  other. On `browser-inline` it is A1's markup value and nothing new: the program's hole
  `{Html.Markdown.fromString body}` calls another module's function, so it is a value hole; each
  root of the renderer is a block of its module's kind; a `For` in a block's markup is written
  by the block's `s` (§8.4, *A `For` in a block's markup*). What was missing was a `For` in a
  block whose row's node is itself a value (§9, *A row whose node is a value*) — here the row
  `λb → block b tight` and the row function `inline` — which was class 1. It is compiled as it is
  in the page's own markup: the row is made as an empty comment, and its `set` evaluates the row
  function's result and shows it with `rowValue`, each block made with the dispatcher the block's
  instance keeps as its `d`. A named row function is one of the block's values, evaluated where
  the block is.
  - **Safety** is the renderer's and the vocabulary's, and needs nothing of the lowering
    (`markdown.md` §6): every string of the text reaches the page as a text node, written with
    `data`, or as an attribute value, written with `setAttribute`; raw HTML in the text is a
    text; an `href` or a `src` goes through `safeUrl` as every `url` attribute does (§10.5), so a
    `javascript:` link is `href=""`. No template is made from the text: every kind's HTML is a
    constant of the compiler, parsed once.
  - **A document that changes.** The hole is in the read set of what its call reads, so a
    message that writes something else does not call the renderer, and does not parse the text
    again (`browser/inline/MarkdownBodySkip`). When it does, its blocks are shown by position,
    as A1's values are: a block of the same kind as the one shown is written into its instance,
    every write compared with the page; one of another kind replaces it; a row past the new list
    is removed with all its nodes. Nothing of the old document stays (`browser/inline/
    MarkdownDocuments`). A document re-rendered by every message therefore parses and walks the
    whole text, as Elm's `toHtml` does at every `view`; a page that shows a large text beside
    an input keeps the text out of what the input writes, as `MarkdownBodySkip` does. This holds
    for a value hole and for a `For` in a block; a `For` of value rows in the page's own markup
    is still run again by every key (*Events and controls*), so Markdown in its rows is parsed
    again at every key, which #2899 narrows as A3 did for value holes.
  - **Measured** (rule 8): no runtime function was added and no runtime shape changed: the
    renderer's rows use `emptyRow`, `rowValue` and `forRows`, measured against Solid 2 in
    *A markup value at run time* above. No `emit/` golden moved.
  - **What stays refused** (class 1): a `For` in a block whose row is a branch written in place,
    that has a `fallback`, or that stands in a row of another `For` (§8.4). *The review of this
    slice* found two shapes of a `For` in a block that built and then threw, from before this
    slice and now reachable through value rows too, and both are refused now: a row function
    that is a named function of the program's module whose body is written in place (the
    block's `s` does not enter its call; a lambda, or a function whose result is a value, builds),
    and rows that read a record field an enclosing row read first. The second is a read
    `ownership-checker.md` §31.6 binds to a temporary at the start of the enclosing row's
    function, since records are written in place; the block's `s` is hoisted out of that
    function and cannot see it. The lowering asks the compiler whether the code it emitted for
    the rows read such a temporary (`Context.openFence`, `closeFence`, interface 1.48, master's 1.44), and
    refuses the `For` when it did (`build/bad/inline/BlockRowsOuterRead/`,
    `BlockRowsNamedFunction/`). A temporary the rows name before the item that binds it is
    lowered (#2658) counts as such a read, wherever it is placed: the check may refuse a row
    that would have built, and never passes one that reads out of scope.
    *Amended 2026-12-28 (#2637):* the first of the two is compiled. In a block, a named row
    function of the program's module is a value row, as the lambda `λx → row x` that calls it
    already was: its `set` applies the function, one of the block's values, to the item and the
    position, and shows the block it returns as the row's node (§9, *A row whose node is a
    value*). Nothing is entered in place, so the block's `s` has nothing to enter. The function
    is called once per row per `set`, where the lambda called it; the page is the same.
    `build/bad/inline/BlockRowsNamedFunction/` builds and is moved to `browser/inline/`. The
    Ball machine's port to this platform (#3290) has both shapes as written; with the ownership
    checker's refusals set aside (a build on a copying copy of the platform), it builds and gives
    `browser/tea/BallMachine`'s transcript but for empty comments and one SVG text node joined.
- **A markup `let` that code reads** (*amended 2026-12-11, #2800, #966; slice B5 of
  `plans/966-port.md`*). *A markup value* above makes a `let` whose value is markup written in
  place a name for its root, and refused, class 1, every read of it that is not a hole: a `let`
  passed to a helper, put in a list, or returned by a local function. Bike Wars stopped there
  (`translucentRect`, in a list `makeOverlay` returns, in `Game.svgView`), and so did Conduit
  (`summary`, passed to another module's helper in `{Article.link article summary}`). It is one
  cause: since A1 the platform has run-time markup values, and such a `let` is one.
  - **The rule.** Under a lowering with run-time markup values (`Lowering.markup_values`), a
    `let` of markup written in place is a name for its root only while every read of it shows or
    returns that markup where it stands: followed up through the results of branches' arms and of
    `let` bodies, it reaches a hole's whole value or the declaration's result. One other read — an
    element of a list, an argument of a call (`{frame (if c then x else x)}` too), a local
    function's or a lambda's result, an operand, a `case`'s subject — makes it a **markup value**
    (`MarkupTree.Built.value_lets`): it is evaluated once where it stands, in `language.md` §6's
    order, as Elm evaluates it, to a block of its root's kind (*A markup value at run time*), and
    every read of it, a hole's too, reads that value. In a `view` it is a `let` like any other:
    the root whose holes read it evaluates it, in the passes that write what it reads (`Root.lets`),
    and no binding function or handler that does not read it evaluates it (*the review of this
    slice*: it was evaluated as a statement, in every binding function and before every handler). A hole that shows it is a value hole; each
    place that shows it makes its own instance, as one `Html` value shown twice is two copies in
    `browser-tea`. A `let` every read of which is a hole stays a name and is entered in place, so
    no page that built before changes by one byte.
  - **What it costs.** A block where the template could have been entered: the fallback of *A
    markup value at run time*, its shapes measured there against Solid 2. No runtime function
    was added and no runtime shape changed.
  - **What stays refused** (class 1, with a new text: *"… writes this markup where a hole shows it,
    and here code reads it as a value, which it does not compile yet …"*). A name that is the
    result of a view helper (*A markup value*, (d)) when code, not a hole, calls the helper; and a
    parameter that names a root (`markupParamRead`). The old text said the platform had no
    run-time markup value, which is no longer so.
  - **Fixtures.** `build/bad/inline/MarkupLetArgument/` (a `let` passed to a helper of the same
    module) and `MarkupLetRead/` (a `let` a `Debug.log` statement reads) build and are withdrawn
    into the pages of their names. New pages: `browser/inline/MarkupLetInList` (Bike Wars' shape:
    the `let` in a list a local function returns and in the list of the body, its event through
    the dispatcher) and `MarkupLetOtherModule` (Conduit's shape: the `let` an argument of another
    module's helper, a component), `MarkupLetBranchArgument` (a read through an `if` that is an
    argument) and `MarkupLetLogOnce` (a `Debug.log` in the value runs once per pass that writes
    what it reads), each checked against `browser-tea`'s transcript of the same source; and
    `build/bad/inline/MarkupLetHelperResult/` for the text that stays.
- **Evaluation order** (*added 2026-10-19, the review of #398*). A binding function evaluates, per
  context: first the `let`s it reads; then every value that may throw — a hole's or an attribute's
  value, or a `when`'s branch value, holding any call that is not a basic operator
  (`Context.valueSafe`: literals, locals, field and tuple reads, `if`s and `case`s, interpolation
  and `Operator`'s calls of such are safe); then each write, with its safe values evaluated just
  before it. A `Debug.todo` in a binding therefore throws before the function has written
  anything, and the page stays as the last pass left it, as on master and `browser-tea`
  (`browser/inline/ThrowBeforeWrite`); a safe value is still written at its write, where release
  writes it in place (#365's rule, `backend.md` §9 item 1, is the same set of values).
  *Corrected 2026-10-19 (#459):* guarded arms and functions whose later context may fail prepare
  their selected values and helper arguments in source order before any DOM write of that function.
  An argument is evaluated once per call site, before that helper's body; sibling calls keep separate
  bindings. Only invocation-local temporaries cross the preparation and write phases. Functions whose
  work is all proven pure and total keep their existing eager code.
  *Amended 2026-12-26 (#3235):* in such a function, a `For`'s rows are made at the end of the block
  of the context it is written in (the selected block in a guarded arm), once that context's values
  and its child contexts are prepared, and before the values of a context after it (§8.2, *An eager
  `when`*, amended 2026-12-26).
  *Amended 2026-10-23 (#618):* "proven pure and total" (`Context.valuePureTotal`) includes a
  saturated call, with no hidden evidence, of a declaration the checker proved total
  (`checker-v2.md` §26) when every argument is pure and total too, so `bump (String.length s)` is
  eager; the classification is an uncapped iterative walk, so an expression's size alone never
  makes it guarded.
  *Amended 2026-10-25 (#1028):* a call of core's `List.set`, `update`, `push`, `pop`, `swap`,
  `insertAt`, `removeAt` or `append` — `xs ++ ys` on lists is `List.append` (`Dispatch.appends`), `PureTotal.callsTotal` and
  `Totality` both treat it so — or of a declaration that calls one, is not total: it edits its
  first argument in place once the ownership checker accepts the call, so two arms' writes would
  meet in one array if either ran ahead of the branch. It stays inside its arm, guarded like an
  impure call (`Totality.zig`; core's own callers are exempt).
  *Amended 2026-12-30 (#1034):* so is a call of core's `Dict.insert`, `remove`, `swap`, `insertAt`,
  `update` or `sortBy`, or `Set.insert`, `remove`, `swap`, `insertAt` or `sortBy`, or of a declaration
  that calls one: each edits its first argument in place too (`backend.md` §4, *Ordered
  dictionaries*). Before, they were total, so both arms' inserts ran ahead of the branch, and the
  ownership checker refused a program whose every arm wrote its dictionary once, which the list
  twin of the same program passes (`browser/inline/TotalCallBranchDict`).
  *Amended 2026-12-31 (#3460):* so is a call of a declaration outside core whose body makes a
  record update (`{ r | n = … }`, outside a lambda), or that calls one: where records are written
  in place, an update the ownership checker accepts edits its record, as a list writer edits its
  list (`backend.md` §4). Before, it was total, so a lowering could run the call ahead of the branch
  that asks for it, or again where it renders, and the ownership checker refused it at the caller
  (`browser/inline/RecordUpdateHelperCall`; its live twin `RecordUpdateHelperCallLive`). Totality
  does not read the chain, as it does not for a list writer: a chain that copies records loses the
  eager evaluation of such a call. On this platform it also made two safe shapes lowering limits,
  as the list twins were already: a `let` of `view` read by a `For` row whose value calls such a
  function (`effectfulViewLet`), and a helper argument that calls a helper whose hole makes such a
  call (§8.7's memo-node limit). Since #3467 neither is: a value with no effect is accepted
  there (*Any other `let` of the body*, §8.4's helper arguments, both amended 2026-12-31). Core's record updates stay spreads, and stay total.
  `Writes.bodyTotal` (§3) asks another question, whether skipping a call can be seen, and takes an
  in-place write (§3, amended 2026-12-31, #3468).
  *Amended 2026-10-23 (#844):* it includes a well-known `==`, `≠`, `<`, `≤`, `>` or `≥`, or a
  dot-call — a `method_call` — with no hidden evidence whose callee the checker proves total
  (`checker-v2.md` §26, `Totality.termTarget`): a primitive comparison (`===`, a number's or a
  character's order), `String`'s order and a key's when `String.compare` is total, and a method that
  is a declaration the checker proved total; its operands must be pure and total too. These are
  the facts the checker already uses for a declaration's totality, so `if model.n < 4 then <p>…</p>
  else <></>` inside an arm no longer makes that arm guarded. An evidence parameter, a derived
  function and a field call stay unknown, and a type's own `compare` that logs keeps its arm guarded
  (`browser/inline/SelectedOperators`, `browser/inline/ArmOperators`,
  `emit/release/inline/ArmOperators`).
  *Amended 2026-10-23 (#844, step 3):* every value proven pure and total is safe too
  (`Context.valueSafe`): it throws nothing and does nothing, so where it is evaluated against a
  DOM write cannot be seen, and it is evaluated just before its write like the other safe values.
  Before, a total call or a comparison was hoisted with the values that may throw. A value that may
  throw is still evaluated before any write of its function, so `ThrowBeforeWrite` and
  `SelectedThrows` are unchanged (`emit/release/inline/ArmOperators`, `CounterLocal`,
  `SingleValueModel`).
  *Corrected 2026-10-19 (the owner, #466):* a helper argument used by an event handler is part
  of the handler binding, as in the source: its message is built during view evaluation and lives
  on the node until the binding reruns. Bound arguments share that lifetime, are refreshed by a
  relevant selected binding evaluation, and are released on arm exit or teardown. This is ordinary
  handler binding, not a memo exception. Its complete read set includes argument fields used only
  by handlers; updating one refreshes the binding even when no text changes. Every helper call
  occurrence has its own binding. An argument proven pure and total may instead be recomputed at
  dispatch when observably equivalent; an effectful or possibly throwing argument is retained
  from binding evaluation and never rerun by dispatch. Successful preparation publishes the new
  binding with its selected writes; a failed preparation publishes neither. An inactive arm has
  no active handler, including no `preventDefault` or `stopPropagation` effect from a host's
  programmatic event on a retained detached node. Hidden updates keep no stale argument binding;
  reentry evaluates current-model arguments freshly. Ownership guarantees are unchanged.
  *Amended 2026-10-23 (#844):* for a handler with no captured argument and neither
  `preventDefault` nor `stopPropagation`, the test lives in the runtime: the wiring is `on`
  handed the element of each eager arm around the handler, outermost first (one element alone, or
  an array), and `on`'s listener asks each element's `when` anchor before the event enters the
  guard, as the listener written in place did. A handler with a flag or a captured argument keeps
  its listener written in place (`browser/inline/ArmListenerHidden`,
  `emit/release/inline/ArmListener`).
  *Amended 2026-10-23 (#874):* that wiring is `onArm`, a runtime function apart from `on`, and
  `on` is the three-argument function it was before: a page with no handler inside an arm names
  only `on`, so dead-export removal leaves out `onArm` and its arm walk, and its `on` is the one it
  had before the step above, byte for byte (`emit/release/inline/CounterLocal`). A handler
  inside an arm keeps the test above unchanged.
  *Amended 2026-12-10 (#2858, the owner's decision of 2026-12-10; #2792): values that may have
  an effect are evaluated in source order across binding functions.* `language.md` §6,
  *Evaluation order*, orders markup's values in source order, and the order above held only
  within one binding function. Writes of one read-set group share a function, made at the first
  of them, so a value that may have an effect other than `Debug`'s, written after another one of
  another group, was evaluated before it when an earlier write of its own group came first: with
  three holes that draw, the first and the third reading nothing of the model and the second
  reading a field, the third drew before the second, at the mount and in every pass. Now such a
  write (`Tree.everyRender` of a value it evaluates) joins its group's function only when no
  function made after that one evaluates such a value; otherwise it starts a function of its own.
  The runtime's passes run functions in the order they were made — document order — so every
  pass evaluates those values in source order, and writes of one group with no other effect
  between them still share a function, so a helper's argument or `let` that they read is still
  evaluated once (`argsOnce`, `letsOnce`). A page whose effects do not interleave across groups
  builds to the same bytes. A value whose only effect is `Debug`'s is not moved by this: its log line may come
  in another order or number than on `browser-tea`, as above, never with another value. Page:
  `browser/inline/EffectSourceOrder`. Measured with it: `browser-inline` already evaluated
  `browser/tea/EveryRenderNested`'s two values in source order — the `if` hole's arm, then the
  helper after it — and it is `browser-tea` that draws the helper first (its order of first
  writes), so that page moves with `browser-inline`'s transcript, its two draws `browser-tea`'s
  swapped.
  *Amended 2026-12-26 (#3238): a helper's `let` that a handler reads is the binding's.* The
  correction of #466 above kept a helper's arguments for a handler and evaluated the helper's own
  `let`s at the event: `make` entered the call again (§8.3) and bound each `let` the handler
  value reads. For a `let` proven pure and total that cannot be seen. For one that logs or may
  throw it broke `language.md` §6, which evaluates a handler value with the markup: a helper's
  `x = Debug.log "x" model.a`, read only by its handler, logged nothing at a render and, at the
  click, the value of the render before; a `Debug.todo` in it never threw at the render that
  makes it throw. The `view`'s own `let`s were right, as memo nodes (*A `let` several binding
  functions read*, above), and so were an arm's and a row's, whose message the render keeps. Now
  each `let` of a helper's root that a handler value reads — or an argument of a deeper call the
  event is in reads — and that is not proven pure and total and may call `Debug` (`reachesDebug`)
  is kept with the call's arguments
  (`Event.kept`, `handlerLets`): the binding of the event evaluates it with the context's other
  `let`s, once per call (each copy of a helper shown twice its own), and `make` reads it from the
  binding and evaluates nothing of it. Its call's arguments are kept with it, so the event is
  one of those whose captures make one cohort of the call's writes (`guardGroups`), and a `let`
  that a hole of the helper reads too is evaluated once per pass. A binding function of its own
  that reads it too (a hole whose markup is computed, `group`) evaluates it at the render already.
  Keeping it as well would evaluate it twice, so it is not kept there, nor is a kept `let` that
  reads it, and the listener evaluates them at the event as before (`letsOnce`). A `Debug.todo` then throws at the render that makes it throw
  (`UnreadDebugTodoLetReadInHandlerHelperValue`). A `Debug.log` still logs at the click as well,
  until such a `let` can be a memo node (#3246). Any other `let` is pure, and when it runs cannot
  be seen: it is evaluated at the event as before, and a page with no such `let` builds to the same
  bytes.
  Another module's markup keeps its refusal (§8.4, `PieceEventLet/`). Pages:
  `browser/inline/UnreadDebugLogLetReadInHandlerHelper`, `…HelperTwice`, `…Nested`,
  `…HelperBranch`, `UnreadDebugTodoLetReadInHandlerHelper` and
  `UnreadDebugLogLetReadInHandlerHelperArm`, red before; the twins `…Map`, `…Arm`, `…Row`, `…Show` and `…Component`, right before as now.
  *Amended 2026-12-26 (#3243): rows and a `Show`'s body after the values of their markup.* A
  pass's work ran in document order across binding functions, so a `For` whose rows log, followed
  by a hole that throws in another function, logged its rows and then threw; `browser-reference`
  throws first, since a value lowering is handed every value of a root evaluated and makes rows
  and bodies as it builds the tree. The reference is changed only where a normative document says
  it is wrong (`browser-reference.md` §7.4), and none does: the language makes a call in markup
  after the markup's other values (`language.md` §6, amended the same day to say so of a row
  function and a `Show`'s body too), §11.11 lets a render evaluate its values in another order than
  the source's, and #3235's amendment above already made a guarded function's rows at the end of
  their context. So browser-inline moves, and
  a `For`'s rows and a `Show`'s body are made after every value of their markup that is not
  proven pure and total. Their markup is the root's of the context they are written in. For a
  helper's markup written in place, it is that of the context the call is in, out to the first
  that is no call's (`valuesScope`), because the reference builds a helper's tree with the call.
  The values of another helper's call are left out: they are evaluated where that call is made.
  Rows never pass such a call when its values are not proven pure and total, nor a hole whose
  markup a helper's call or a component computes, because the reference makes those where the
  tree holds them, as it makes rows (`ForRowsBeforeLaterHelperValue`). An
  arm's markup is a value of its branch, so the reference makes an arm's rows with the branch,
  before the rows around it, and those wait for them too (`armRows`). Inside one function the
  values that may throw came first already. Across functions, a function that makes rows or shows
  a `Show` is placed after the last later function that evaluates such a value (`rowsLast`).
  The function moves whole, so each `let` and argument it evaluates is still evaluated once. A
  value moves with the rows only when it shares their read sets (their statements' included) or
  their cohort (`guardGroups`). A `Show`'s region is a function alone, and moves with its
  renewal entry. None is placed past the place of the next one of its markup, so rows and bodies
  keep their document order, and none passes rows that stay. A function stays when its own other
  values are not all proven pure and total: a `For`'s list, a `Show`'s `when`, a fallback, or a
  `let` it evaluates. The reference evaluates those in place, and moving them would only trade one
  difference for another. Where a function stays or is held short, its rows still come before a
  later throw, as before. So do a helper's own values: they are evaluated where its call stands, not
  after the `view`'s other values as the language says and the reference does (#3244). Values
  proven pure and total are not looked at, because where they run cannot be seen. A page with no
  other value after its rows builds to the same bytes. A value whose only effect is `Debug`'s is
  such a value, so its line now comes before the rows' lines, as on the
  reference. Pages: `browser/inline/ForRowsAfterLaterThrow`, `…Helper`, `…Outer`,
  `ForRowsAfterLaterLog`, `ForRowsInArmAfterLaterLog` and `ShowBodyAfterLaterThrow`, each red
  before. The twins `ForRowsAfterLaterThrowEarlierLog`, whose earlier value keeps its place, and
  `ShowBodiesBeforeRowsThatStay`, whose bodies do not pass rows that stay.
  *Amended 2026-12-27 (#3257, round set T): the rule in two more placements.* A helper shown twice
  writes its markup twice, and one function evaluates both copies' values when they share their
  read sets. `rowsAfter` stopped at the first later function that evaluated another helper's call's
  value that may throw, before it looked for one of the rows' own markup in the same function, so
  the first copy's rows were made before its own later value threw. Now a function with a value of
  the rows' markup places them after it first, and only then stops; past that function, the rows
  still pass no other call's value. Inside one function, the markup of an eager arm and of a
  helper's call in it are contexts entered one after the other, each with its own values first,
  so the rows of the call were made before a later value of the arm. Now a context that makes
  rows or shows a `Show` is entered after the last later context of its markup that evaluates such
  a value (`contextOrder`), and a guarded function's preparation makes a call's rows at the end
  of the context the call is in, the call entered again with the arguments and `let`s it had
  (`Preparation.defersRows`). Each moves only rows whose own values (a `For`'s list, its key and
  captures, a fallback, the `let`s and arguments on its path) are all proven pure and total, and
  only when such a later value exists. None passes a hole a call computes, or rows of another
  helper's call that cannot move; a guarded function's preparation passes no other helper's call's
  value that may throw or log, and rows after rows it moves move too, made in the order they are
  written. One case moves rows past another call's values: a helper shown twice, whose two copies'
  values one function evaluates before either copy's rows, makes the first copy's rows after the
  second copy's values, which that function evaluates first (#3244); a value whose effect is
  `Debug`'s may log in another order there, and every other page builds to the same bytes. Pages:
  `browser/inline/ForRowsAfterLaterThrowHelperTwice` and `ForRowsAfterLaterThrowArm`, red before,
  `ForRowsAfterLaterThrowArmTwoHelpers`, whose second helper's rows wait with the first's, and
  `ForRowsManyHelpersInArm`, twenty helpers whose answer is asked once each.
  Where another helper's call that logs follows the rows in a guarded function, the rows stay where
  they were; that call's value is still evaluated before the arm's later values (#3244).
  *Amended 2026-12-28 (#3279): a binding function too big for one frame is written as pieces.* A
  development build names each value and each argument of each call a binding function enters,
  and a JavaScript engine keeps a function's locals in its frame on the stack. One function of a
  page of 400 calls of a helper tree six deep declared 142 613 of them, and the page threw
  `RangeError: Maximum call stack size exceeded` at load, where its release build, which writes
  those values in place, mounted it. A function whose eager code (above, not a prepared one) is
  bigger than `chunk_size` (`inline.zig`: about 400 locals) is written as pieces: each piece is an
  arrow called where it stands, holding whole contexts in their order, and a context bigger than
  a piece has its writes in pieces of their own inside it, which read what entering it bound. An
  argument a call evaluates once for the function (#436's review, above) is declared with `let` in
  the function and assigned by the piece that enters the call first, so every later piece reads
  it. Nothing is evaluated again or in another order: a piece is a block of the function's own
  statements, and the arm a `when` takes, proven safe, is taken again in a later piece of its
  context. A function no bigger is one piece, written byte for byte as before. Pages:
  `browser/inline/HelperArgPieces`; the black-box test `browser_test.zig`'s *a development build
  of a page of many helper calls mounts on a small stack*.

S0's one text binding — a text node marked by a space in the markup, its `data` written when it
differs from a slot — is a `text` binding like the others from S1: one shape, the same as
tea-inline's, and the S0 goldens move with it.

*Amended 2026-12-10 (#2789, slice A4 of `plans/966-port.md`): **SVG and MathML**.* An element
the vocabulary declares `svg` or `mathml` (`language.md` §11.14) compiles; until now it was a
limit of the compiler (class 1). Elm's model is `elm/svg`: a drawing is `Html msg`, written with
the same holes, events, `For`s, branches and values as HTML (`boundary.md` §9.9 (a)). The
namespace is the parser's, as `boundary.md` §9.9 (d) says for every lowering, and this lowering
creates nothing by name: no `createElementNS`, no namespace argument.

- **Where an element is checked.** Every element of a unit is checked against the place it
  stands in with the parser table's `misplacedIn` (`platforms/html/zig/parser_table.zig`), which
  is `misplaced` (`boundary.md` §9.9 (d)) with MathML's foreign content added: an SVG element outside an `<svg>`
  or in the HTML of a `<foreignObject>`, an HTML element inside an `<svg>` (but `a`, `title`,
  `style` and `script`, names of both), a MathML element outside a `<math>` or in the HTML of a
  token element (`mi`, `mo`, `mn`, `ms`, `mtext`), any HTML or SVG element inside a `<math>` (but
  an `<svg>` in an `<annotation-xml>`) is `markup_restructured` at the element
  (`build/bad/inline/SvgMisplaced`). The content of an element is read with `contentIn`, so a
  `<style>` or a `<title>` inside an `<svg>` holds text like any SVG element; HTML's tree rules
  (`misnested`) do not apply in foreign content. The `view`'s own markup is parsed into the mount
  node, an HTML element, so a `view` whose top is an SVG element other than `<svg>` is
  `markup_restructured` (`build/bad/inline/SvgViewTop`), as `browser-direct`'s is (`boundary.md` §9.9 (f)): a
  mount node that is an `<svg>` waits for a program that needs one.
- **The page's markup** (the one HTML string, a piece's string) is written as HTML is: the
  parser gives each element in an `<svg>` or a `<math>` its namespace, restores the case of
  `viewBox` and `linearGradient`, and puts a constant `xlink:href` in the XLink namespace. The end
  tags left out (above) are none of foreign content's: the rules name HTML elements only, and a
  run left out at the end of a string closes as well in foreign content.
- **A template parsed alone** — a `For`'s row, a branch region's or a `Show`'s arm, a markup
  value's kind (*A markup value at run time*) — whose top element is in a foreign namespace and is
  not `<svg>` or `<math>` is written inside that root, `<svg><rect …>`, and its node is the root's
  child: the runtime's `foreignTemplate(html)` is `forTemplate(html).firstChild`, and
  `foreignClone(holder)` is `valueClone` over it. This is Solid's flag 2
  (dom-expressions' `create`, `t.content.firstChild.firstChild`; `backend.md` §15.3), with no
  other cost: one more property read when the template is parsed, none per clone. Which namespace
  a unit's top is in is decided by where the unit stands, as the parser decides it: a row or an arm
  inside an `<svg>` is SVG's, an `<a>` or a `<title>` among them too; a markup value is parsed at a
  root, in its declaration's namespace, so an `<a>` value is HTML's wherever it is shown
  (`boundary.md` §9.9 (d)). A value keeps the namespace its template gave it in whatever slot shows it, an HTML
  block in an SVG slot included, as an Elm `Svg` node keeps its own. An `<svg>` or a `<math>` at a
  template's top opens its own namespace and is never wrapped (an `<svg>` row in an
  `<annotation-xml>`). Another module's markup (§8.4) is compiled at an HTML or a foreign root by
  its top element's declaration; one whose top is HTML's but stands where the parser makes it SVG's or
  MathML's (an `<a>` in an `<svg>`) is a limit of the compiler (class 1, `build/bad/inline/SvgPieceTop`),
  its writes being an HTML element's.
- **Attributes are attributes** (`boundary.md` §9.9 (e)). No SVG attribute is a property: an attribute whose
  value changes is the `setAttribute` binding of a scalar String (above), and a class or style list
  is written with `classList` and `style`, which SVG elements have. A scalar `class` is never
  `className`, an `SVGAnimatedString` on an SVG element. An attribute of an SVG or MathML element
  that the HTML standard's table of adjusted foreign attributes puts in a namespace
  (`xlink:href` and the other `xlink:` names it lists, `xml:lang`, `xml:space`, `xmlns:xlink`) is compared with `getAttributeNS(namespace, local name)`
  and written with `setAttributeNS(namespace, qualified name, value)`, so a value that changes is
  the attribute the parser makes of a constant; a URL among them goes through `safeUrl` as any
  URL does (§10.5, whose class-1 line for a prefixed URL this lifts). A `Bool` attribute whose
  value changes is written through the property of its name on HTML (`hidden`), which an SVG or
  MathML element does not have, so on one it stays a limit of the compiler (class 1,
  `build/bad/inline/SvgBoolAttribute`), as a `Bool` that is no reflected property is on HTML.
- **The string form** (`prerender.md` §4.1) writes the drawing as the first pass leaves it, every
  end tag written, and the takeover keeps every node: its list of the elements it takes over names
  an SVG element in the case the parser restores (`foreignObject`), not lower-cased as an HTML name is (`browser/prerender/SvgTakeover`).
- **MathML** is declared by no vocabulary of this repository's platforms (`boundary.md` §9.9 (g)): a platform
  that declares `mathml` elements gets the same rules, `<math>` in place of `<svg>`
  (`browser/inline/MathMarkup`, with a vocabulary of its own). happy-dom's parser makes no MathML
  element in a template it parses alone, so that page's `.expected` shows its rows as HTML
  elements and its `.chrome-expected` the MathML ones Chrome makes.

A page without SVG or MathML does not move a byte: `foreignTemplate` and `foreignClone` ship
only on a page that parses such a template, and no `emit/` golden moved. Pages:
`browser/inline/SvgShapes`, `SvgRows` (copied from `browser/tea/`), `MathMarkup`;
`emit/release/inline/SvgTemplates` pins the shapes.

*Amended 2026-12-11 (#2793, slice A8 of `plans/966-port.md`): **raw HTML**.* Elm has no raw HTML;
beni's `raw` attribute (`html`'s `innerHTML`; `language.md` §11) writes its value into the page as
the element's content, parsed as markup, unescaped, as `browser` writes it (`backend.md` §15.3,
the runtime's `rawHtml`). It was a limit of the compiler here (class 1). It compiles, with
`browser`'s meaning and its guarantee, no more and no less:

- **A binding of its own.** The attribute is one write, the runtime's `rawHtml(node, value)`: it
  sets `innerHTML` to the value, a `String` or a number as `String(value)` writes it, when the
  value differs from the one this binding last wrote, which it keeps on the node (`$h`). It is
  compared with that value and never with the DOM, whose serialisation of parsed markup is not the
  text the program gave. Comparing two strings is comparing values, so rule 8 is kept: no write
  is skipped because a value the program can write is the same object. It is written in the
  attribute's group (the write-set pass's one hole), at the page's level, in a `For`'s row, an arm
  and a block alike; in a row, an arm and a block every `set` runs it, and the kept value makes
  each `set` after the first write nothing while the value is the same.
- **A constant is written once.** A constant value reads nothing: the first pass writes it (a
  row's, an arm's or a block's first `set`), and nothing writes it again, so the markup it made —
  an `<input>` the user typed in — stays, even when it stands between two attributes of its element
  that change (`browser/inline/RawConstantOnce`, `browser/dom/ConstantWriteOnce`'s claim; that page
  itself waits for a binding of the top element of another module's markup, #2924). A number
  constant is written as the number, so `innerHTML` holds the text `String` gives it
  (`browser/inline/NumberConstants`).
- **The content is not the unit's.** The value is written after the unit's elements are found
  (`E[n]`, a row's table) and its comments and texts made, so the elements the markup makes are not
  numbered, and nothing of the lowering refers to them: they carry no listener, no binding and no
  row. The element holds no other children: one written with children and a `raw` attribute is
  `markup_restructured` at the element, the content written in it being replaced, as on `browser`
  (`build/bad/inline/RawWithChildren`).
- **In the root package it is the warning `raw_markup_attribute`**, as everywhere (the checker's,
  unchanged): only markup the program built itself is safe to give it. A platform package writes
  it without the warning (`browser/inline/RawHtml`).
- **What stays a limit** (class 1, at the element): a `raw` attribute on a page that prerenders.
  The string form would write the markup into the page, and the takeover's element table
  (`prerender.md` §6.2) would meet elements the program does not make
  (`build/bad/prerender/RawHtml`).
- **Under Trusted Types it is refused**, below.

`raw` ships only on a page that writes one; no `emit/` golden moved.

*Amended 2026-12-11 (#2793, slice A8 of `plans/966-port.md`): **templates under Trusted
Types**.* `browser-inline` declares `Lowering.trusted_types` (`boundary.md` §9.4.7, amended the
same day): a build whose project says `"trustedTypes": true` (`frontend.md` §10.1) writes no
HTML-parsing sink into the page, the guarantee `browser`'s `dom` lowering gives (#2208;
`backend.md` §15.3, *Templates under Trusted Types*), with the same rules:

- **Nothing is parsed.** Every string the lowering would hand the HTML parser is handed as the
  nodes the parser makes of it, `backend.md` §15.3's descriptor: a string is a text node, `0` an
  empty comment, `[name, attributes, …children]` an element, its attributes `0` or a flat list
  `[name, value, …]` in written order. That is the page's string (the mount, a `view` of several
  top-level nodes, the takeover's fresh mount and the hidden arms it makes), a piece's string, and
  every template parsed alone: a `For`'s row, a region's or a `Show`'s arm, a markup value's kind,
  a unit of several nodes. The descriptor is made from the lowering's own tree of the markup, the
  one the string is written from, so it is the tree the parser would make: adjacent texts are one
  node, references are decoded, an empty text is no node, a newline that begins the text of a
  `pre`, a `listing` or a `textarea` is dropped as the parser drops it, and an attribute the
  parser puts in a namespace on an SVG or MathML element (`xlink:href`, the table *SVG and MathML*
  names) is `[namespace, name]` in place of its name. A piece's export is its one node's
  descriptor, and the page's descriptor holds it where the string held its mark.
- **The runtime builds it** by DOM calls — `createElement`, `createElementNS`, `setAttribute`,
  `setAttributeNS`, `createTextNode`, `createComment` — with the parser's namespaces: `svg` opens
  SVG's and `math` MathML's, and a child of `foreignObject`, `desc` or `title` in SVG, or of `mi`,
  `mo`, `mn`, `ms` or `mtext` in MathML, is HTML again. `built(desc, ns)` makes a fragment of the
  nodes in namespace `ns` (null: HTML's; a template written inside an `<svg>` or a `<math>` is built
  in that namespace, with no wrapper); `builtNode(desc, ns)` is its first node, where
  `forTemplate` and `foreignTemplate` would parse; `builtClone(holder)` and
  `builtFragmentClone(holder)` are `valueClone`'s and `fragmentClone`'s steps over a block kind's
  descriptor; the mount takes the page's node from `built(desc, null)` where it parses a string; and
  `takeBuilt(at, desc, arms, tags)` is `take` with the unit built where `take` parses it. From
  then on every clone, walk, path and binding is the one an ordinary build runs.
- **What would still be a sink is refused when it is built**, `trusted_types_sink` at the markup,
  from the lowering (`boundary.md` §9.4.7), with the `dom` lowering's texts: a `raw` attribute (it
  writes `innerHTML`), `srcdoc` (a `TrustedHTML` sink) and a `<script>` element in any namespace and
  in any case, `createElement` lower-casing an HTML name (its content and its URL are sinks; `html`
  declares none, so a program meets `unknown_element` first, but a platform's vocabulary may
  declare one, `build/bad/inline/TrustedTypesScriptElement`). And two the `dom` lowering does not
  name: an attribute whose name begins with `on`, which a vocabulary with an attribute of any name
  may let a program write, may be an event handler's content attribute, a `TrustedScript` sink
  (`build/bad/inline/TrustedTypesEventAttribute`). It is refused by its prefix, not by a list:
  the browser decides which `on` names are handlers, from its own list of events, which grows
  (measured in Chromium 153: `onsearch`, `onmousewheel`, `onscrollend` and
  `onbeforexrselect` are refused by the policy, `onfoo`, `online` and `once` are not), so a list
  here would let a name through that a later browser makes a handler and the page would stop;
  the prefix costs a program only attributes a vocabulary of any name gives it, and only under
  the key. And an attribute a vocabulary writes through the property `innerHTML`, `outerHTML` or
  `srcdoc`, whatever its own name, whose setter parses markup (`TrustedTypesPropertySink`). None
  takes a trusted value instead, and no policy is created, so the page's CSP may say `trusted-types 'none'`; a page that opens workers names
  the one policy it gives `Browser.Worker` (`workers.md` §6).

**Cost.** A build without the key writes what it wrote before: the choice is made per template
when the program is built, and the builder ships only in a build with the key. The one change to
such a build is `take`, which now hands its unit's string to the step that makes the nodes
(`emit/release/prerender/HydratingMount`). A build with the key ships the builder, the same DOM
calls as `browser`'s `Rt.built` (233 B of brotli measured there), and a descriptor a little larger
than the HTML it replaces; the first build of a template is no slower than its parse and a clone
is the same `cloneNode` (`backend.md` §15.3's measurements, which this builder repeats). Pages:
`browser/inline/TrustedTypesShapes` (a page that puts itself under
`require-trusted-types-for 'script'; trusted-types 'none'` and renders every shape: text and
attribute references, a textarea, a custom element, SVG alone and among other nodes, a drawing
with a `foreignObject` and an `xlink:href`, a table), `TrustedTypesFromLoad` (a page under the
policy from its `init`, before its markup is written: rows, arms, values, a fragment),
`WorkerPolicyMarkupPage` (a page that opens a worker under the owned policy `beni-workers`,
Chrome only), `browser/prerender/TrustedTypesHiddenArm` and `TrustedTypesTampered` (the takeover
under the policy, a hidden arm made and a page mounted fresh), and the refusals
`build/bad/inline/TrustedTypesRaw`,
`TrustedTypesScript`, `TrustedTypesScriptElement`, `TrustedTypesSrcdoc`,
`TrustedTypesEventAttribute`, `TrustedTypesPropertySink`; `emit/release/inline/TrustedTypesTemplates` pins the shapes and that
no `innerHTML` or `insertAdjacentHTML` is written.

*Amended 2026-12-11 (#2793): a constant text in a `textarea` or a `title`.* The content of an
element whose content the parser reads as text was a limit of the compiler (class 1). Where the
parser reads it as escapable text — a `textarea`, an HTML `title` — and the content is constant
text, it compiles: the text `escapeText` writes is read back as the text there, since references
decode and no tag opens, so it is in the markup as any constant text is. A `textarea`'s text is
its default value, as the parser makes it. A hole, an element or a `For` in such an element, and
any content of a raw text element (`style`, `xmp`, …), stay limits of the compiler. Page:
`browser/inline/TrustedTypesShapes`, whose `textarea` holds `a &lt; b`.

### 8.3 Handlers and the write pass

A handler is the arm of its key, called directly with the key's fields: no message, no `case`,
no dispatcher. The program module's own `update` is written in place, its top-level `case`'s arm
for the key's constructor taken (`programArm`); another module's arm is a piece (§8.4).

*Amended 2026-12-10 (#2860), the owner's decision:* a listener does not call the handler of an
element whose `disabled` property is true when the event reaches it, nor its declared
`preventDefault` or `stopPropagation` (`boundary.md` §9.8.20 (d), amended the same day). The test
is the listener's first statement: in the runtime's `on`, `onArm`, `onTaken` and `onArmTaken`, and
written in place in a listener that declares `preventDefault` or `stopPropagation`
(`browser/inline/PointerNestedDom`, `PointerButtonsDom`, `DisabledHandlers`, `DisabledGuarded`;
`browser/prerender/EarlyDisabled`).

**The write pass** (D3, the owner, synchronous): at the end of the handler, inside the guard, the
binding functions of the page whose groups the key's writes reach (`programCalls`, or for a tail
`programCallsAt`, §8.5), each once — deduplicated when the program is built, not at run time — in
document order; then the key's command (§4). There is no scheduler and no microtask: two events in
one task are two passes. *Measured against tea-inline's microtask flush in S1's report.*

*Amended 2026-10-18 (the owner): there is no coarse pass.* No key's pass calls every binding of
the page: a `*` key reaches the lowering only for a model of one value, whose whole write is that
value, and its pass is the groups the write-set pass found for it, as any key's
(`browser/inline/SingleValueModel`).

*Amended 2026-10-19 (the review of #389):* the first text said a program the pass does not know
cannot reach the pass, and one could: a program defined in a module of the project's own
platform layer, which the pass skipped as not the app's. The pass now reads a module of a layer above
the platform as the program's own code (`Writes.Input.own`, `Emit.ownCode`), decided by the
layer's role and not by where it is read from: the platform is the layer that owns the lowering,
every layer declaring a program constructor or placement the lowering names, and all they depend
on; every other layer is the project's. A shipped platform named by its directory is still the
platform (`platform_test`'s by-directory cases, red against the first fix, which went by
embedded-ness). So such a program has its keys, holes and groups like any other
(`browser/inline/PlatformProgram`, `PlatformRecord`, `PlatformElement`, `PlatformWidget`,
`PlatformReader`, `PlatformTwoLevels`). Whatever the pass still does not know is a limit of the
compiler in every build mode, never a handler without its pass: a program it did not analyse
(its keys, at `refuseKey`, and its pass, at `passOf`), and a hole it did not reach (`known`). The
safe-build asserts that remain hold by construction, each with its argument at the assert.

*Amended 2026-10-23 (#315 R7):* an arm that writes its model in place (`ownership-checker.md`
§31.10) answers the object the model already holds, and `programArmFields` then answers the
`model` handle itself; the handler writes no `model = next`. In a sandbox program whose arms all
write in place the model is never reassigned, so release folds the handler to its stores:
`e.a.b=4` for `{ model | cup = { cup | tea = 4 } }` (`emit/release/inline/NestedFieldWrite`).

**Controlled inputs.** A binding of a `stateful` attribute (a control's `value`, `checked`,
`selected`) is called by the handler of every key one of its own element's events reaches, whatever
the key writes, so the control shows the model after the user's edit even when the arm leaves the
model as it was (`plans/direct-rewrite.md` §8, pay-per-use). `prop` compares with the DOM's live
value, so an edit the model agrees with writes nothing. *Amended 2026-10-25 (#642):* a write of a
`value` that differs keeps a focused text control's caret — the selection offsets read before the
write and set after it, each clamped to the new length, for a control that has a selection
(`backend.md` §15.3, *The caret survives a write*). `prop` does it; a write it skips touches no
selection (`browser/inline/ControlledCaret`). *Noted 2026-10-18:* the rule is per element, so an `<option selected={…}>` is not
written back on its `<select>`'s event — the event is the select's, not the option's; a select shows
the model through its own `value`.

*Amended 2026-11-24 (#2020): a file input's `value`.* A script can give an `input` of type `file`
one `value` only, the empty string. An assignment of another value throws `InvalidStateError`. So
`prop` does not write a `value` that is not empty to an element whose `type` property is `file`,
and the input keeps what it shows (`backend.md` §15.3, *Controlled inputs*). `prop` writes `""` as
on each control, which removes the chosen files. `Inline.deliver` leaves a file input's state alone
for the same reason (`prerender.md` §6.5). `browser/inline/FileInputValue`.

*Amended 2026-12-11 (#2791, slice A6 of `plans/966-port.md`): a constant value of a control.* A
`stateful` attribute whose value is a constant — `value="b"` on a `select`, `checked={True}`,
`value="locked"` on an input the user can type into — is a control the program holds at that
value, so it is a binding like one whose value changes, never markup: in the markup it would be
the control's default, which the user's edit leaves behind and a form's reset puts back, not what
the control shows. The first pass writes it with `prop`. It reads nothing, so no bucket holds it;
instead the handler of every key one of its own element's events reaches writes it back after
its pass, as it runs the buckets of a control whose value changes (the same rule: per element,
whatever the key writes), and an event whose message goes through the dispatcher writes it back
in every key's handler. `prop` compares with the live value, so a control the edit left at its
constant is not written. In a `For`'s row, a branch region's arm and a block it is an op of the
unit's `set`, which runs at each pass that writes back the unit's controls, as every control's
there. A non-empty constant `value` of a file input is a `value` `prop` does not write (above), so
the input shows what HTML shows for the same tag: no file. The string form writes it as it writes
a control's value that `init` gives (`prerender.md` §4.1). What stays a limit of the compiler,
class 1 at the element: a constant value of a control in another module's markup written as
pieces (§8.4), whose handlers write back buckets only. A control with no handler of its own, and
a form's `reset`, are not this amendment's: such a control is written back only by the keys its
element's events reach (#2857, #2915; `ControlledNoHandler` and both `ControlledReset` pages build
and stay blocked on them), and a constant control whose change comes by another element's event —
a checkbox whose click reaches only its parent's key, an `<option selected={True}>` chosen
through its `select` (the per-element rule, *noted 2026-10-18* above) — is not written back, as a
control whose value changes is not (#2675). *Corrected the same day (the review of #2791):* a
value hole, and a branch region an arm of which holds a control, whose binding reads nothing has
no bucket a key's pass reaches, so a control a block or an arm shows there was never written
back, a constant one or one whose value its call's constant arguments give. Every handler now
sets such a hole's blocks, or such a region's shown arm, again after its pass with what they
show (the runtime's `valueKept` and `armKept` keep it, `valueAgain` and `armAgain` show it
again): nothing they show is evaluated again, so a `Debug.log` in it runs once, as before. This
bucket is passed by every handler, not by the keys that reach the control alone, as a constant
control's write is: a block's kinds, and so its controls, are not known when the page is built;
each pass of it writes nothing where the controls already show their values. Pages: the ported `FileInputLiteral`, `StatefulNested`,
`StatefulNestedDom`, `SkippedMarkupLive`, `TargetValueNoValue`, and
`browser/inline/ConstantControls`, built on `browser-tea` too with the same page but for form.

*Amended 2026-12-31 (#2667): a control's value is written after the attributes that can change
what it shows.* By the HTML standard's own steps, a write of a control's `type` sanitises its
value again, one of `min`, `max` or `step` clamps a range's, and one of `multiple` or `size` makes
a `select` choose again (`backend.md` §15.3, *The runtime's marks*). `browser` marks the control
at such a write and writes the model's value at the end of the render; here the compiler knows both
writes, so it decides it when the program is built, and the runtime has no marks:

- **One binding.** On an element with a `stateful` attribute, its `stateful` writes and its writes of
  those six attributes, by their names, are one binding of all their read sets, as a `select`'s value
  and its only child's `For` are (§9, amended 2026-11-23). So a key that writes the `type` writes the
  value too, and a key that writes the value compares the `type`: `prop` and the attribute's
  binding each write only what differs from the page. A constant value beside such an attribute
  is in that binding; when no key's write reaches it, the handlers write it back as before (amended
  2026-12-11, above). A handler that writes a control back runs the buckets of the value's own read
  sets, which hold the joined binding, and not those of the `type` (`controlBuckets`).
- **The value last.** The `stateful` writes come after the last of those writes, wherever the markup
  has them: a value written first would be sanitised or clamped by the attribute that follows, at
  the mount too. Only the writes move. What the values evaluate, and what they log, keeps its source
  order (§8.2, *Evaluation order*). In a row, an arm and a block, whose `set` makes every write
  at each pass, this order is the whole change.
- **An effect between them.** An attribute whose value may have an effect other than `Debug`'s may be
  in a later function than its read sets' first one (§8.2, amended 2026-12-10, #2858). A value
  with no such effect joins it there. A value that has one, written before another attribute of the
  element that has one, before one of the six that has one, can keep neither order without giving up the
  other, and is a limit of the compiler, class 4 at the element
  (`build/bad/inline/ControlledEffectOrder`): write the `type` first.

A page with no such element builds to the same bytes. Pages: `browser/inline/ControlledType`,
`ControlledAttributes` (each attribute before and after the value; another module's markup, a row,
an arm, a block, a constant), `ControlledEffects` (the evaluation order) and `FileInputValue`,
which has `browser/dom/FileInputValue`'s transcript; `emit/release/inline/ControlledType` pins the
shape. An `<option>`'s own value that changes under a controlled `select` is not this amendment's.

**An event** is `on(E[n], f, type)`: `f` is the key's handler when the handler value is a
constructor with no fields, and otherwise a function of the event that reads the payload through
the event's extractor (`onInput`'s `target.value`) and calls the handler with the constructor's
fields. A handler value that is not a constructor whose key the lowering can name (a message
value) is a limit of the compiler. `preventDefault` and `stopPropagation` run in the DOM listener,
before the guard.

*Amended 2026-10-25 (#559): an event with an extractor is `on(E[n], f, type, extract)`.* `f` takes
the payload, and the runtime's `send` calls the extractor first, inside the dispatch guard and while
the event is dispatched, even when the send waits for a running dispatch: then only `f` and what the
extractor read are queued (`boundary.md` §9.8.20 (d)). Before, the extractor ran inside `f`, so a
queued send read its event after the dispatch: a `Pointer` threw `TypeError`, and an input gave the
value written after its event (`browser/inline/PointerInSend`, `InputInSend`).

*Amended 2026-11-05 (#1176): a handler value that names no key goes through the dispatcher.* An
event of the program's own markup whose handler value names no key when the program is built is
compiled, and is no longer a limit of the compiler. Such a value is a function of the payload that
is not a constructor (`onClick={handle}` with `handle : Event → Msg`, or a lambda), a call that
makes the message, or a message that the model holds (`onClick={model.next}`). Its listener is
`on(E[n], dispatch, type, make)`:

- `make` takes the event and gives the message: the handler value applied to the payload — what the
  event's extractor reads, when it has one, read first — evaluated from the model the page holds
  then, as every handler value is read at the event (Q1).
- `dispatch` is the program's dispatcher (§10.3), made as when a command runs (§4): every key then
  has a named handler with its write pass and its command, and the dispatcher hands each its
  leaf's fields.
- **The handler runs while the event is dispatched.** `make` is what `send` reads of the event, so
  `send` calls it first, inside the dispatch guard, also when the send waits for a running
  dispatch; only the dispatcher and the message are queued (#559's rule, above). So a handler's
  `Html.preventDefault` takes effect, as on `browser-tea` (`boundary.md` §9.8.10 (a)). A link
  whose own handler prevents the default is not a request: `onUrlRequest`'s listener on the window
  hears the click after the link's listener, and step 1 of `boundary.md` §9.8.13 (c) leaves it
  alone (`browser/inline/LinkGuard`'s `handled` link, whose transcript is `browser/tea/LinkGuard`'s
  for that link). A throw of the handler stops the page, as any throw inside the guard.
- **A control on the element of such an event** is written back by the handler of every key
  (*Controlled inputs*, above): any key may be the one its event reaches.

A page with no such event is compiled as before, byte for byte (the `emit/inline/` and
`emit/release/inline/` goldens did not move). What stays refused: an event of another module's
markup whose handler value is not one constructor that takes the payload or nothing (§8.7,
`PieceEventArgs/`, class 4), since a piece is lowered in its own module and hands the program site
a constructor's fields (§8.4); and a handler written as a literal.

*Amended 2026-11-24 (#2063):* such an event of another module's markup is compiled too: the root
makes the message, and the program hands the root its dispatcher (§8.4, the amendment of that
date). `PieceEventArgs/` builds and is withdrawn. A handler written as a literal stays refused.

**Records written in place: a hole refreshes because a field it reads was written.** *Added
2026-11-15 (research report 142, the owner's decision of that day: a record update the checker
accepts writes its base's own object, as JavaScript does).* After an update the model, every held
slice and the update's answer are one object, so no reference can say what changed, and none is
asked: a hole, a binding or a row refreshes because the key's write set names a field it reads
(`Writes.conflicts`, the buckets of `keyBuckets`), never because a value is another object than the
one it last saw. Field identity is no longer load-bearing. What the lowering and the runtime compare
are scalars against what the DOM shows (`Inline.text`, `prop`, `writeProp`, an attribute guard),
arm numbers and strings; `copyIn`'s `next === old` skips a copy that a route's function answered as
the old object, which holds every field already, written in place or not; `Key.replaced` decides
whether a held slice keeps its object (stores and cells), never whether anything refreshes.

The write set follows a write wherever the program makes it: a helper of the module and of another
module is summarised from its body and instantiated at the call (`Writes.applyClosure`, `direct`;
`browser/inline/TickInPlace`, `browser/inline/HelperOtherModuleWrite`); a callback of `List.map`,
`indexedMap`, `update` and the `Dict` rows writes `p[*].f` (`write-sets.md` §3.7); `Maybe.map` and
`Result` are summarised from their bodies; a command's or task's message is a key like any other.
Where the pass cannot follow a write — an unknown callee, a `foreign` with no body, the depth cap, a
recursion cut, the work cap — the write is `Fresh` or `value ρ` at its path, and `conflicts` matches
every read at or below it: every hole under that path refreshes (`Writes.freshCall`, `mkFresh`,
`Emit.sparseConflicts`). A key the pass cut short is refused (§5). Nothing is skipped on a guess.

*Amended 2026-12-10 (#2792, slice A7 of `plans/966-port.md`): a handler written as a literal.* An
event of the program's own markup whose handler value is a literal — `onClick={0}`,
`onClick={True}`, `onClick={"bread"}`, for a program whose message type is `Int`, `Bool` or
`String` — is compiled: the literal is the message, and it goes through the dispatcher as above,
with `make` a function of no parameter that gives it, as a block's event of a literal already did
(§8.2, *A markup value at run time*), and the dispatcher hands it to its key as any message
value it reads. One of another module's markup stays refused, class 4, at the event. A page
with no such event builds to the same bytes. Its copying twin no longer refuses
`build/bad/inline/OwnershipBorrowedAppend/`, `OwnershipResetSeed/` and `OwnershipTopLevel/`, whose
`_expected.copying` files go (`ownership-checker.md` §28.10, amended 2026-12-10). Page:
`browser/inline/LiteralMessage`.

*Amended 2026-12-10 (#2803, slice D1 of `plans/966-port.md`): `--fuzz`, and the page fuzzer on
this platform.* `browser-direct.md` §8.3's amendment of 2026-10-09 is the fuzzer's contract; this
platform meets it as `browser-direct` did, and `browser-direct`'s part of it holds here:

- **Items 1 and 2**, every constructor rooted and the message types kept as JavaScript sees them in
  release, are the emitter's, for every platform: nothing of this lowering changes for them.
- **Item 3, the dispatcher.** A `--fuzz` build's mount has the dispatcher whatever its events and
  commands need: every key has its named handler with its write pass and its command, as when a
  command runs (§4). The mount's first statement hands it to `Inline.fuzzMount`, before `root` or
  anything else of the mount can throw, and `fuzzMount` sets `globalThis.__beniFuzz`, whose
  `send(program, msg)` sends the value `msg`, in the development representation, through the
  dispatch guard (`Inline.send`) to the page's one program, index 0: the handler of its key runs,
  its write pass is done when `send` returns, a send made while a dispatch runs waits for it, and a
  throw stops the page as one out of a listener does. Any other index throws, and its
  `programs`, 1, is the mount count the fuzzer compares with the dump; a second `fuzzMount` on one
  page throws rather than leave a program half fuzzed. A build without
  `--fuzz` calls none of it, and its JavaScript does not change by one byte (the runtime's
  source map moves with `Inline.beni`'s lines).
- **Which pairs the gates fuzz.** Every `browser/inline/` page is fuzzed as a `browser/tea/` page
  is (`browser-direct.md` §8.3, *Which pairs the gates fuzz*): its page case fuzzes its development
  build against its release build on view and host events, one seed of thirty steps; and it is a
  value-fuzz case of its own, the same pair built with `--fuzz`, messages as values, unless
  `tests/corpus/browser/inline/no-value-fuzz.txt` names it with its reason. The pages of
  `browser/prerender/` are not fuzzed.
- **Pointer steps.** This platform listens on its elements themselves (`Inline.on`), with no
  `$$pointerdown` for the fuzzer's walk to read; the fuzzer marks an element given a pointer
  listener (`fuzz.mjs`, `fuzzInstall`), so a page with a pointer handler draws `pointer` steps as a
  `browser-tea` page does. *Amended 2026-12-31* (#2693): an element given a `contextmenu` listener
  has a mark of its own, because the fuzzer sends that event to no other element.
- **The page set up as its script sets it up.** 98 pages mount at an element their `.steps`
  script makes before the load (`element "root"`). The fuzzer now runs a fixture's setup steps
  (`element`, `url`, `store`, `selection`, `inject`, `retag`, `remove`, `retext`) on every page
  it makes, before the program loads, as the driver does; without them both builds of such a page
  only threw at the load, differently by §6's decision, and nothing was fuzzed. This holds for
  `browser/tea/` pages too, whose 16 scripts with setup steps were fuzzed on an empty body before.
  A `file` page, and a prerendered page's `fresh` and `early` steps, are the page the build wrote,
  which the fuzzer does not open.
- **Not fuzzed:** `tests/corpus/browser/inline/no-fuzz.txt` names the pages with neither fuzz,
  each with its reason, and fails closed as `no-value-fuzz.txt` does. Its one page,
  `MissingRoot`, pins the load at which §6 makes the two builds differ by decision.
- **A value fuzz that could send nothing fails.** A value-fuzz case whose message types dump lists
  no program sent no message and passed as a second fuzz of view events; it is now a fault of the
  fuzzer (code 2), on both directories, and such a page is listed in `no-value-fuzz.txt` with the
  issue that makes the dump find its program. *Amended 2026-12-31 (#2872):* the dump now finds the
  program of every page that was listed for this (`write-sets.md` §8.1, *Which programs*), and they
  are fuzzed.

### 8.4 Pieces: another module's view and arms

The program site (§7) is written in the module that calls the program's constructor; another
module's code reaches it as **pieces**: exported top-level functions and constants of the module
that declares the code, lowered there, in parallel with every other module, and called at the
program site by name (option 2 of §7, extended to `update` and `view`).

- **An arm piece**, `<Module>$<declaration>$$arm$<n>`: one per branch of a `case` at which the key
  tree splits a message inside a function of that module — `W1.update`'s `case msg of` — other
  than the program's own `update`'s. It takes the branch's pattern variables, in order, then the
  function's other parameters, and returns the function's result for that branch. `n` is the
  branch's index among the arms of every split `case` of the declaration, in `Bir` order. The
  arm of `Main` that hands the sub-message on (`{ model | w1 = W1.update sub model.w1 }`) is
  written at the program site with that call replaced by the arm piece of the key's next step,
  applied to the key's fields — the leaf constructor's, `Program.Key.fields` — and its other
  arguments, each a name, so release's single-use inlining fuses the piece
  (`emit/release/core/InlineOnce.beni`). A constructor of a type of one constructor, which no
  `case` splits — `CounterMsg` around `Counter.Msg` — is followed on the leaf's path all the same:
  the key is `Inc` under it, and its arm takes `Inc`'s fields (`browser/inline/ArmPiece/`,
  `emit/release/inline/ArmPiece/`). A message of a type of one constructor is followed to it in
  the same way (`write-sets.md`, *amended 2026-10-18*): its key's leaf is the constructor, and the
  handler takes its fields (`browser/inline/ArmSingle/`). A key whose split inside another module is followed by a
  further split in a function that branch's arm calls (`deep_split`) has no piece for that
  function: the arm calls it as written, handed the message the key's fields make (D-e, *Arms the
  tracking does not specialise* below).
- **View pieces**, of a `view` (or a function `view` calls through `Html.map`) of another module,
  on one call path: `<Module>$<declaration>$$bind$<n>$<k>`, one per binding function (§8.2's
  grouping), taking `E` — the root's top element's descendants, which the program site finds with
  one `querySelectorAll` — then the function's parameters; and `<Module>$<declaration>$$on$<n>`,
  taking `E` and one handler per constructor the root's events send, in the order of each's first
  event, which wires every event of the root: the handler called with none, or with the payload
  through the event's extractor. The program site passes each handler of the key the constructor
  reaches through the `Html.map`s around the call, each a constructor of one field — the key's own
  handler when its leaf is that constructor, or, when its leaf is a map's constructor, a function
  that makes the message below the leaf from the constructor's fields and calls it. Any other
  handler value is a limit of the compiler. The root's static markup is the piece
  `<Module>$<declaration>$$html$<n>`, a string with every end tag of its top element written, since
  the program site's string goes on after it; the program site writes it into its own string as a
  template, `<div>${W1$view$$html$0}</div>`, and the release optimiser folds the template, the
  constant being used once, into one string. An element before it keeps its end tag, since the
  program site does not read the piece's string, and nothing in the piece is left open.
- **Names and numbers** are input-derived: a piece's `n` counts the pieces of its declaration
  before it, in the order the pass meets them, and `k` its binding functions in document order
  (CLAUDE.md rule 5). *Amended 2026-10-18 (as built):* the pieces pre-pass, serial and before any
  module is lowered, finds the roots — each markup root of a module other than the program's on the
  write-set pass's sites, its declaration, its call path, and whether anything but the program's
  own markup functions names the declaration (if not, the declaration is written only as its
  pieces) — and the **owning module's lowering** computes the facts (`Lowering.piece`): its
  groups, bakes, element ordinals and events, and exports the static markup, with the program's write-set facts on
  the root's call path. A module is lowered in a wave one past every module whose pieces it reads,
  so a program site reads facts no worker is still writing; the waves are input-derived, and the
  output is the same at every `--jobs`. A root a program shows at more than one place, or one not
  exposed, is a limit of the compiler, reported at the program's hole.
- **A constraint on M4** (*added 2026-10-18, the review of #351*). Emit is not cached today, so
  pieces and their facts are made again on every build. A future emit cache or resident daemon
  must key a program module's output on the facts of every owner whose pieces it reads, and an
  owner's pieces on the write-set facts of each program that reads them, on the root's call path
  (`Lower`'s `piece_pc` and `inline_path`): both directions, since an owner's facts are computed
  from its readers' write sets. The checker's interface firewall does not cover this: a body edit
  that changes a piece moves no interface.
- **Arms the tracking does not specialise** (*amended 2026-10-18, the review of #351*): a default
  branch, bindings before the `case`, a function a value holds, another module's function with no
  arm piece, a recursion, the message read whole or wrapped in a constructor. The arm is then the
  ordinary code, with the message built from the key's fields where it is read (D-e), not a
  refusal. Only a message wrapped in a constructor whose other fields the handler is not handed
  is still a limit of the compiler (`ArmWideWrapper/`); `deep_split` is no longer a refusal.
  *Amended 2026-11-23 (#2640):* no longer a limit; such a key's handler takes the message, and
  the arm reads its parts from it (§8.7, the amendment of that date).
- **An `update` of another module** (*amended 2026-12-11, #2800, #966; slice B5 of
  `plans/966-port.md`*). A program whose `update` is another module's function —
  `Tea.document { update = Game.update, … }`, as Bike Wars writes it — has no body this module can
  write in place. A key of one step was already handled: its handler calls that `update` with the
  message its constructor makes (`keyMessage`). A key of several steps, or of one step that reads
  a part of the message (`KeyDown (Just ArrowLeft)`, split by `update` and again by a function
  `update` calls), was a limit of the compiler, class 4, at the record's `update`. It is lifted
  with no new machinery: the handler calls the other module's `update` with **the whole message**
  — the message itself when the key takes it (`Program.Key.message`, #2640: a path through a
  constructor of several fields, a record or a tuple), or else the message its leaf's fields make
  again through the constructors of one field its path passes (`Lower.rebuiltMessage`, A7) — and
  the old model, and the page's writes are the key's, from the write-set pass, which reads the
  other module's `update` as it reads any function the program's calls. Elm's model is the same
  call: `update msg model`. What it costs: the other module's `update` runs its own `case`s on
  the message at each event, where an `update` of the program's module has them resolved when
  the program is built; a `case` on a tag is a compare, and no runtime function or shape is
  added, so there is nothing new to measure against Solid 2. Still refused, class 4, with the same
  text: a key whose message neither the key takes nor its fields make again — steps side by side
  or a default step (`write-sets.md`), where the handler is handed less than the message. Page:
  `browser/inline/UpdateOtherModule` (a split three levels deep through `Maybe.map` and a function
  of its own, a constructor of two fields then its direction, a key of no fields), checked
  against `browser-tea`'s transcript of the same source.
- **Steps side by side** (*amended 2026-12-11, #2883; slice A11 of `plans/966-port.md`*). An
  `update` that splits one message at two places neither of which is under the other —
  `Twice fibers policy → keyed fibers (name policy) …`, where `keyed` splits on `fibers` and
  `name` on `policy`, key `Twice#1 · Restart · True` — was a limit of the compiler, class 4, at
  the record's `update`: the arm was written by tracking each local that holds a part of the
  message by how many steps of the **leaf's** path it had passed, so a `case` on a part off that
  path could not be resolved. Such a key always takes the message (§8.7, the amendment of
  2026-11-23): two places side by side lie below a constructor of several fields, a record or a
  tuple, which its path passes. So the arm can read every part from the message, and the
  tracking now holds each such local by its **access from the message's root** (`MsgTrack.held`):
  a `case` on a part at access `a` takes the branch of the step whose access is `a` — the
  catch-all for a default step — or, for a step that lies further under `a`, the branch of the
  constructor that step's path passes at `a`; a variable a taken branch binds is held at `a` and
  that field when a step lies under it, and is read from the message where it is read. What
  holds what ends with the call of the function written in place that bound it, so a function
  written in place twice for two parts reads each from its own. An `if` and any other read of
  such a part stay the ordinary code over the part read from the message, decided at run time,
  where the dispatcher already chose the key by the same tags. A key whose handler is handed only
  its leaf's fields never has steps side by side; for it nothing changed, and every page that
  built before builds to the same bytes. Page: `browser/tea/SyncKeyedPolicies`, moved with
  `browser/inline/SyncKeyedPolicies`'s transcript, the same program with `Twice` written as two
  messages, which it now holds; `browser/inline/SideBySideSteps`, checked against
  `browser-tea`'s transcript of the same source, splits one message at three places side by side,
  through a function written in place twice.
- **A cross-module reader** (D-c) — `W2.view` reading `W1.Model` — is a binding piece of `W2`
  whose groups `W1`'s keys reach: the handler of each such key calls it in its write pass, from the
  program site, by name. There is no registration at mount and no rule about which widget is above
  which. *Reversed 2026-10-22 (the owner, #668): readers register once at mount; see below.*
- **A view helper** (*added 2026-10-19, the owner*: the same-module case of a piece). A hole of the
  program's `view` or of a piece's root, or of markup written in place under them, whose value
  calls a function of the same module whose body is markup (`Program.Callee`, refusal `none`, under no
  `Html.map`, with no `let`s) is that function's markup written in place: its elements are the
  page's, in document order, its holes have the facts of the call's path (`programInlineEnter`),
  and each binding that reads them enters the call with its arguments evaluated in the enclosing
  context. A helper's fragment's children are spliced where the hole is. It is lifted as a piece
  is, in its own module — the program's, or the piece's owner (`browser/inline/ViewHelper`,
  `emit/release/inline/ViewHelper`; big-component's `part1 model`). A function that calls itself,
  one under `Html.map`, one with `let`s no hole reads, and markup held in data or chosen at run time
  stay class 1 (`build/bad/inline/MarkupInModel`, `HelperNamedElsewhere`, `HelperMarkupArg`,
  `CaseValueArm`). *Amended the same day (#436's review):* each binding function that writes into
  a helper's markup enters the call, its arguments evaluated again; an argument that may have an
  effect (`valueSafe`) must therefore be entered by exactly one function, or it is S3's memo node
  and refused (`HelperArgTwice`), as a `let` read by several functions is. *Amended 2026-12-31 (#3467):*
  an argument that `valueSafe` does not prove but that has no effect (`Context.valueMayHaveEffect`,
  interface 1.55) is not refused when two functions or more enter the call: as for a `let` of the
  `view` (§8.2, amended 2026-12-31), evaluated in each of them it cannot be told apart. One that no
  function enters stays refused: it would never be evaluated, and a hang or a crash the program
  meets in it would be dropped (`browser/inline/HelperArgumentWrites`: a
  helper that updates a record or pushes onto a list it made, and one that updates the record its
  argument made, each shown twice, under the sanitiser). Within one binding
  function, a helper's effectful arguments are bound once at their first entry and reused when
  a nested context enters that same call again (`browser/inline/HelperArgOnce`); distinct sibling
  call sites bind their own arguments. This is local evaluation, not a memo shared between passes. Two calls of one helper
  share its root, so a `let` of the helper read by both, in two functions, is refused the same
  way: conservative, never unsound.
  *Amended 2026-11-23 (§8.2, *A markup value*):* markup passed to a helper as an argument written
  in place, and a constant as a branch's arm, are compiled: `HelperMarkupArg/` is the page
  `browser/inline/MarkupValueHelperArg` and `CaseValueArm/` the page
  `browser/inline/MarkupValueCaseArm`. A constant whose body is markup is a helper of no
  parameter; a `let` of a helper whose value is markup is no `let` "no hole reads".
- **A view helper whose body is a branch** (*amended 2026-11-23, #2498*: the view helper above
  and §8.2's branches, composed; an eager-`when`-only draft of 2026-11-11 was never merged). A
  hole whose value calls a function of the program's own module — under no `Html.map`, not
  calling itself — whose body is an `if` or a `case` (`Program.Callee.refusal` `branch`, version
  1.34) is compiled exactly as the same branch written at the hole would be, with the call's
  parameters bound around it:
  - **The call's context.** The hole is the call's context, entered as a view helper's call is:
    its arguments evaluated in the enclosing context, its parameters bound, and no markup root of
    its own (`Ctx.bare`), since the callee has no markup around the branch. Inside it the branch
    is the callee's `if` or `case`, evaluated in the callee's declaration, and §8.2's rules apply
    unchanged: one eager `when` per element arm when every arm is one element or `<></>` and
    reads nothing the branch binds, and a branch region otherwise — an arm that reads a variable
    its pattern binds (`Just draft → <input value={draft} …>`), an arm with `let`s a hole reads,
    an arm that calls a helper. A `let` of an arm is that arm's root's (`Root.lets`), so an arm
    with one is never eager (`eagerArm`), and it is evaluated with the arm's values, once per pass
    that writes what it reads, never at the choice and never at an event (`HelperCaseArmLet`); a
    `let` of an arm that no hole reads is a statement (`Arm.statements`), refused as in the `view`
    (*amended 2026-11-24:* compiled, §8.2, *An arm's statements*).
  - **The path.** The write-set pass walks the callee's body on the call's path (`write-sets.md`,
    *a hole's facts per call*), which the call's frame already extends by the hole's token, so
    choosing and entering an arm (`programBranchEnter`, `programBranchBind`,
    `programBranchEager`) adds no step, and an arm the pass proved dead on that path is left out
    as in the `view`. The hole's facts are read outside the call: one group, the call's, whose
    reads are the arguments' and so every value of the branch; a write any arm reads runs the
    `when`s or the region's entry, which then write nothing or `set` the arm shown, as §8.2's
    region entry is coarser than its arms' holes. Every write still compares with what the node
    shows, and nothing is skipped on an identity check (rule 8).
  - **Two calls** of one helper are two contexts, each with its own `when`s or region, its own
    arguments and its own handlers. A handler of an eager arm whose message reads a parameter is
    bound with the call's arguments captured, as any helper's handler is (§8.2, *Evaluation
    order*); one of a region's arm goes through the dispatcher with the message its `set` last
    kept (§9's rows).
  - **What stays refused** (class 1, at the hole): `let`s before the branch in the callee's body,
    whose values the branch would read unbound (`build/bad/inline/HelperBranchLet/`); whatever
    §8.2 refuses of the same branch written at the hole — an arm that is a markup value
    (`HelperBranchValue/`), an arm with a `let` no hole reads (`HelperBranchStatement/`; *amended 2026-11-24:* compiled, §8.2,
    *An arm's statements*, the page `browser/inline/HelperBranchStatement`), a region
    followed by text or a hole (`HelperBranchBeforeText/`), in a
    control whose value changes, or on a page that prerenders; a region inside an eager arm or
    inside a helper's markup (`HelperBranchInEagerArm/`), and a helper's branch in a region's arm
    or a `For`'s row, which refuse a helper's markup; a helper under `Html.map` or calling
    itself; and another module's helper, a piece (§8.4, *View pieces*). Eager `when`s nest: a
    helper's branch in an eager arm of another's compiles (`browser/inline/HelperCaseNested`).
  - Pages: `browser/inline/HelperCase`, `HelperCaseTwice`, `HelperCaseHandlers`,
    `HelperCaseNested`, `HelperCaseRegion`, `HelperCaseLetLog`, `HelperCaseArmLet`, `Routes` (a copy
    of `browser/tea/Routes`) and `browser/prerender/HelperBranchOpens`, each with `browser-tea`'s
    transcript of the same source but for the empty placeholders each one lists (the prerendered
    page has `ArmOpens`'s). `emit/release/inline/HelperCase` and `HelperCaseRegion` pin the
    shapes, which are those of the `case` written in the `view`. The region is 2 bytes of brotli
    away from it (1 048 against 1 046); the `when`s are 45 bytes more (661 against 616), the
    empty bucket of the call's argument group that every view helper's call has (#2500).
- **The first refusal S1 removes** is a `view` through `Html.map` whose markup is another
  module's (§5, class 1 until then). *Removed 2026-10-18* (`browser/inline/Counter/`, `Reader/`,
  `ResearchS2/`, `ResearchS3/`, `Texts/`).
- **Handlers live at the program site**: the arm, the pass and the wiring of every key, whatever
  module its markup is in. *Measured against tea-inline's in-widget handlers at N = 256.*
  *Reversed 2026-10-22 (the owner, #668); see below.*

*Amended 2026-10-22 (the owner, #668): one closure per root, writes in place, readers registered
once.* The two bullets above, D-c and "Handlers live at the program site", are reversed. About 100
of S1's 114 B per widget above tea-inline are this output's shape, not beni's guarantees, and no
smaller change closes it (`plans/s1-gap-and-latency-report-2026-10-22.md`, Part 3). The target is
tea-inline's output, as for every slice:
- **A root's code is one closure.** For each markup root a program shows through `Html.map` (a
  piece's root), one closure holds the root's slice of the model, its elements, its binding groups
  and its handlers. A handler writes the slice **in place** and schedules the groups its writes
  reach (`t.cups = 4, n(r[0])`). It is written with its root's markup, not at the program site.
- **Bindings are grouped by the field they read.** A group is a list of binding entries that one
  call runs. A handler's write pass, the first render and each pushed-state tail run groups, never
  lists of single bindings.
- **A cross-module reader registers once, at mount.** A root that reads another root's field adds
  its binding to that field's group in the other root's table (`i[1][3].push(r[3])`). A writer's
  handler then runs only its own groups. Registration is synchronous and happens at mount, so D3
  holds and no run-time cost is paid per event.
- **Pushed state is loaded by one generic loader.** A tail that writes a root's whole slice
  (`replace`) validates the value, copies it into the slice and runs every group of the root. There
  is no per-binding pass and no per-root route case where the program's `update` permits.
- **`init` is data**: the model's initial value is written as literals in the model.
- **Depends on #315 R4–R7.** A closure can hold its slice only while the slice is the same object
  after every write: the ownership checker must accept the in-place record writes. Until #315
  lands, §8.3–§8.4 above stand as built. There is no build that writes both forms.
- **Decided with the build** (#668): which module writes a root's closure under per-module parallel
  lowering. §7 rejected writing another module's code at the program site. The likely form is a
  piece of the root's own module that the program site hands the slice and the registration table.
  Also decided then: what the lowering reads from #315 to know that a slice is stable, and how a
  reader's root finds the writer's table when the two mount in either order.

*Design amendment 2026-10-22 (#668, proposed for owner review; its six decisions taken 2026-10-23, below): the root piece
and its mount contract.* This specifies the preceding owner's reversal; it is **not implemented**. It takes
effect after #315 R6/R7, including enforcement, hoists, stores and the optimiser barrier. Until
then the preceding *as built* rules describe the compiler. No section is renumbered. D-c now
means **mount-time registration**, not static reader calls. The decisions explicitly left to
the owner are listed at the end of this amendment; the rest is the proposed implementation
contract, to be reviewed with them.

**Who writes the closure.** The root's **own module** writes a root factory piece,
`<Module>$<declaration>$$root$<n>`, beside its `$$html$<n>`. Calling the factory at mount creates
one lexical scope holding the slice, elements, anonymous binding entries, groups and local
handlers. A local root uses the same contract, without an import. `n` retains §8.4's
preassigned declaration/call-path identity. This replaces `$$bind`/`$$on` exports for that root;
it does not copy their bodies into `Main`. Release may fuse a single-use factory under its
ordinary rules; development retains the piece call. Neither form changes module ownership.

The serial direct-program pre-pass builds a **root plan** before parallel lowering. It joins
the write-set pass's keys, split sites, exact per-tail writes and anchored per-call reads with
ownership facts; it does not rediscover them by inspecting generated JavaScript. The plan gives
each worker only the code it owns and named calls for everything else. The piece hook in
`platforms/browser-inline/zig/inline.zig` writes the factory; `Lower.zig`'s `Direct.ViewPiece`,
`piece_now`/`piece_pc`, `programPiece` and program/arm hooks carry the extended plan. This needs
a versioned markup interface extension, not an unversioned cast to the current `PieceData`.
An arm and its view can be in different modules: the arm remains an arm piece in its own
module, called from the root. No worker lowers another module's BIR body.

The factory takes, with unused arguments omitted by ordinary lowering:

- the **slice object**, for a proved stable record slice; otherwise an explicit **slice cell**
  for a value whose exact source semantics replace the value (a number, union, list, or an
  entire record rebuilt fresh). A cell is one mutable slot, read afresh by bindings and
  updated by the selected arm. A record cell is not permission to copy a rejected update;
- the elements selected once from that root's markup, as today;
- its own preallocated group table, the program's registration table, and live access to any
  other model paths its bindings read (stable slices directly; replaceable values through
  their cells). Passing a captured scalar snapshot is wrong;
- handlers for keys whose arm belongs to the program site, and named arm-piece dependencies
  for other modules' code. Their ordering and payload convention are in the plan, not inferred
  from the first event at run time. If the program needs a root-local handler for a subscription
  or command, the factory publishes that handler in a planned export slot.

`Main` still writes the mount and combined HTML string, the fresh model, table allocation,
factory calls, its own update arms, subscription starts/disposers and command host. It hands
its own handlers into roots; it does not export every widget handler just to wire a click.
A local handler may move to a root only when the plan proves that the enclosing forwarding
arms contribute no additional model writes, condition, command or effect. Otherwise that key
stays with its enclosing arm and is passed in. A sole local event can therefore be literally
`on(e[0],()=>{t.cups=4;n(r[0])})`, without silently deleting work in `Main.update`.

Rejected: writing the closure at the program site repeats §7's cross-body cache dependency;
keeping handlers there preserves the repeated slice paths and reader calls #668 removes;
a module-global widget registry couples independent mounts and makes mutable state global.
The table here is fresh per mount, not a registry of modules at import time.

**Numbering and registration.** A field group is a bucket of binding entries, not a function
that takes `(elements, slice)` at every call. One anonymous entry contains the writes of one
of §8.2's existing binding functions, retaining its `let`s and evaluate-before-write rule.
The same entry can belong to several buckets when it reads several fields. Equal read sets
at different roots do not merge entry identity (`write-sets.md`, *parameterised template reads*).

Before workers start, root ids are assigned in markup placement order, using the input-derived
module/declaration/call-path identities to distinguish sites. Within a root, bucket keys are
anchored read paths relative to its model slice, ordered by their structural encoding: field
names in source UTF-8 byte order, tuple/constructor indices numerically, a prefix before its
extensions. Tag and whole-value reads have distinct tags in that encoding. This uses neither
interner ids, release field names, hash iteration, absolute paths nor worker completion order.
A prefix write selects every conflicting bucket, using the write-set pass's conflict relation;
a whole-value read is not guessed to be a leaf field. Controlled-input repair and `ω`/every-key
reads have explicit planned buckets too. Lost precision is still §5's class 4.

Both the writer and reader are handed the same plan reference `(writer root id, bucket index)`.
The reader knows the **index**, from substituted anchored reads; the writer knows which of its
own buckets each tail writes. Neither reads the other's body or computes an index by counting
the other's emitted bindings. An otherwise unread field gets a bucket when an external reader
needs it. Changing such a reader can therefore change the writer's plan even with unchanged
interfaces. No registration call appears in a writer's event handler.

All bucket arrays for **all roots** exist before the first factory call. Factories append entries
into existing arrays; they never replace them or grow the table by `r.push(newBucket)`. A reader
may mount before its writer and execute `i[1][3].push(r[3])`; writer setup later appends its own
entries to `i[1][3]`. Cycles of reads need no topological mount order. After all factories have
registered, mount finalises each bucket in entry document order and does one first pass; only
then are subscriptions and the initial command started. Listeners wired during setup enter the
existing guard and cannot dispatch into partially initialised tables. Stop releases the tables,
entries and listeners with the program; there are no registrations across mounts.

**The synchronous group runner.** In the examples `n(...groups)` runs a write pass inside the
existing dispatch guard, not tea-inline's microtask scheduler. A tail supplies all its selected
groups in one call. Entries have preassigned document ordinals; finalised buckets are ordered by
those ordinals. The runner merges the selected buckets in that order and executes each entry
identity once, even when two selected fields reach it. It need not sort the page or enumerate
unselected groups at each event. First render and a whole-slice load use the same runner over
all that root's buckets. An empty write can still select the event element's controlled-input
repair bucket. Commands run after this pass; nested sends retain §6's queue and defect rule.
This replaces §8.3's compile-time-only deduplication with a group merge when registrations overlap;
it makes no new speed or byte claim without the later owner's measurements.

Rejected: immediate separate `n(r[0]); n(r[1])` calls can run a shared reader twice and reverse
document order; `Set` insertion order alone is not document order; a microtask breaks D3;
running every root on every event is the coarse pass §8.3 forbids. A binding still evaluates
its potentially throwing values before its writes, and an unknown defect still stops the page.

**Ownership: what authorises a held slice.** R5's channel is necessary, **not a stable-slice
certificate by itself**. `Lower.Input.ownership` supplies `Hoists.Table` (format 1, currently
cache-entry 13), its `clean` enforcement bit, accepted BIR demands, written fields, exact old-read
identities, captures and placements. R6 consumes those placements and capture loads, performs
base/operand evaluation before stores, and treats each demand as an optimiser barrier.
The inline lowering must use that path for every original store and call-site demand it emits.
Report-only acceptance, a missing table, or an unchecked module never authorises a store.

In addition the root plan must prove, for **every reachable tail**, that a directly held slice
and each held ancestor remain the same object: accepted nested updates return their base;
forwarding arms reinstall that same base; a declared load copies into it under the contract
below. Fresh reconstruction or assignment from another model path is not proof of identity,
even if the old slice is dead. A cell is the exact representation of an accepted replacement;
if a path can alternate between stable and replaced objects it uses a cell from the outset.
A binding reading a replaceable foreign slice reads its cell, so it cannot go stale. A held
nested stable slice must also survive ancestor loads; otherwise it too is cell-addressed.
There is no run-time choice between a store and a spread.

Generated root closures are **compiler-owned model access**, not source closures capturing old
values. Source lambdas inside arms, bindings, commands and subscriptions still obey §31.6:
field paths read at creation, whole captures keep their object, and once-writing closures keep
their restrictions. The root plan neither suppresses an escape nor marks a user closure reusable.
The model-entry exclusivity check (§31.8), accepted demands and absence of observable old whole
holders justify retaining the current model behind generated accessors. An implementation that
cannot establish this correspondence must stop with a class 4 compiler-limit diagnostic;
R5 alone must never be treated as authority to retain an arbitrary source capture.

Ownership rejects sharing, payload edits, old whole holders, escapes and unknown origins with
§31.9's existing record errors and explicit `Record.copy`/restructure fixes. A known valid shape
whose retention or group projection the compiler cannot represent is §5 class 4; a construct
reserved for a later slice is class 1 (class 2 no longer refuses a suspending command; *amended 2026-11-18*). The existing language
rules, including undeclared exact `*` replacement of a multi-field model, remain class 3.
No rejection selects `browser-tea`, spreads, polling or a broad pass automatically.

**Program-owned keys and pushed state.** `Pushed`, `Tick`, and a `*` key of a one-value model
remain ordinary keys with arms at `Main` when that is where they are declared. Their own tails
perform the writes and call `n(i[root][group], …)` for that tail's exact conflicts; registrations
bring in external readers. They never call exported binding functions. A root event sending
one of those keys calls the handler supplied by `Main`. A one-value model uses a cell:
`c[0]=value; n(i[0][0])`. A scalar does not become a pretend mutable record.

A declared `replace` is a semantic boundary, not permission to skip its body. The pre-pass may
factor routes into **data** only after proving that each successful route consists of validation,
replacement and the same command/result behavior, and that failures retain exactly the source
behavior. `replace` names a source helper today; recognising its spelling alone is insufficient.
Arbitrary route guards, transformations, error handling or side effects stay in their original
arm or own-module piece and then select groups. This is exact lowering of accepted code, not
a second renderer or a fallback representation. The existing key's schema tag switch is allowed.

For eligible `serverSet`/`snapshot` routes the data row is `(validator, destination, copy plan,
groups)` keyed by the source's widget key. One generic loader looks up the row, invokes the
schema validator, and **only on success** commits the validated owned value and runs the groups.
Unknown keys and invalid values follow the source arm (a no-op only if it was a no-op). There
is no per-root route `case`, wrapper loader closure, or repeated list of binding calls. The
validator is still beni's: host keys map to release field names under `schema.md` §6, unread
`Err` values produce no issues/prose, and a source that reads the error retains its decoder.
No `structuredClone` or unchecked `Object.assign(hostValue)` replaces validation.

For a stable record, a copy plan enumerates the record's complete checked fields and installs
the decoded values into the existing object; it does not retain a host object. For a stable
nested root, it descends into that existing destination rather than overwriting the pointer;
replaceable children/cells are assigned the new owned value. Validation completes before any
store in that source transaction. A snapshot that validates all widgets before updating any
keeps that atomicity: prepare every row, commit all rows, then one unioned pass. If source
snapshots instead accept fields independently, retain that order and those failure boundaries.
A fresh decoded record may donate fields only under ownership's disjoint/exclusivity conditions.

These additional copy stores need **explicit checked replacement evidence** in the root plan:
source tail and ownership entry/call demand, closed destination layout, owned decoded input,
absence of retained old whole holders, and which nested destinations retain identity. They
cannot be fabricated as accepted `record_update` instructions in the R5 table. R6/R7 provide
the stores/barrier machinery; if their interface cannot express this replacement proof, extending
that interface is a prerequisite of #668's implementation. The design must not claim that an
ordinary accepted update demand proves an arbitrary `Object.assign` safe.

`init` becomes a fresh literal allocation **inside mount** where the analysis proves it is data;
there is no `W.init(null)` per root. Never hoist that mutable record to a shared module constant.
A genuinely effectful/computed `init` keeps its evaluation and order; the target output is not
licence to erase effects. Rejected: a route switch per widget repeats the measured shape;
a loader which replaces a stable object invalidates all captured slices; a validator per binding
repeats work; skipping validation violates beni's boundary guarantee.

**Incremental lowering and the emit cache (#631), in both directions.** The checker's interface
firewall is unchanged; the emit dependency graph is not that firewall. Persist a canonical,
versioned root-plan artifact containing identities, call-path substitutions, bucket layout,
entry ordinals, ownership/retention/replacement evidence, key ownership and payload conventions,
external handler slots, markup/element facts, and named piece/arm dependencies. Persist portable
indices/bytes and hashes, never `PieceFacts.data` pointers, scratch arenas or interner ids.

- **Owner to program/reader:** a root's HTML, element order, bucket map, handler ABI, publication
  slots or retention mode invalidates each consuming program/reader's emitted row even when its
  interface hash stays unchanged. A body-only handler edit with an identical contract needs only
  its owning piece re-lowered; no program copies that body. A changed arm-piece contract also
  invalidates a root that calls it.
- **Program/reader to owner:** edited forwarding arms, per-tail writes, replace routes,
  substitutions/placement or a reader's anchored dependencies can change a writer's bucket layout,
  handlers or retention proof. Rebuild the plan and invalidate every affected root piece and
  consumer. An unchanged interface cannot mask that change. Unrelated roots may keep their rows
  when their canonical plan projection is identical.

Key rows on the module's own BIR/check artifacts and the exact plan/dependency projections they
consume, plus lowering/interface/plan versions and relevant build options. Ownership tables and
callee pattern facts (including #654's trailing unit arguments) are dependencies too. Restore
piece facts and their dependencies before allowing a consuming program row to hit; regenerate
reachability, consumed declarations and live piece selectors for this build before deciding reuse.
A missing/mismatched fact or unknown artifact version is an emit miss, not unchecked reuse.
The current cache's refusal to reuse markup is safe and can remain until these facts can be
recorded and replayed. That miss must still lower the **new** root shape; it never selects the
old handlers. Owner-first waves may remain for HTML facts, but bucket indices are fixed before
workers start, and waves and replay cannot assign ids. Differential tests compare cold, warm,
body-edited and cache-disabled output byte for byte at `--jobs=1` and `--jobs=8`, both for owner
edits and reader/program edits, with identical interfaces deliberately retained.

**Concrete output and goldens to build after the prerequisites.** The following is a readable
release-shape oracle for two widgets; names stand for the ordinary release renamer's choices.
It is proposed output, **not output of today's beni**. On dagon the reference was generated with
`./rr build unique-components tea-inline --size 2 --seed 1 --lists none` and its `src/app.js`,
widget modules, runtime and `dist/assets/index-DN-xTeer.js` read. Its two widgets initialise
`cups/season/coins/status` and `venue`; they have no cross-reader at this seed. The small example
below adds that edge deliberately. It retains beni's guard, synchronous pass, validation,
code-point helpers and full clamp wherever those are used; tea-inline's microtask, unchecked
loader and generator-only arithmetic simplifications are not imported.

Here W1's only field is `cups`, W2's is `venue`; W2 also displays W1's cups. All records are
stable. `text`, `prop`, `on` and the dispatch guard are the existing helpers; `n` is the ordered,
once-per-entry synchronous group runner above. The markup constants keep the existing HTML
parser/end-tag rules. A binding entry's ordinal is metadata shown by its placement here; the
implementation must retain that ordering through release renaming.

```js
// W1.mjs: only W1 writes these bodies. Bucket 0 is cups.
export const W1$html = '<section><button>Make it 4</button><p></p></section>';
export function W1$root(e,t,r,i,m) {
  r[0].push(()=>text(e[1],`${t.cups}`));
  on(e[0],()=>{t.cups=4;n(r[0])});
}
// W2.mjs: only W2 writes these bodies. Bucket 0 is venue.
export const W2$html = '<section><input><p></p><output></output></section>';
export function W2$root(e,t,r,i,m) {
  r[0].push(()=>{prop(e[0],t.venue);text(e[1],t.venue)});
  const b=()=>text(e[2],`${m.w1.cups}`);
  i[0][0].push(b);                         // register once, never per writer
  on(e[0],v=>{t.venue=v.target.value;n(r[0])},'input');
}
// Main.mjs: fresh model and buckets; root calls, no imported bind/on pieces.
const m={w1:{cups:-1},w2:{venue:''}},i=[[[]],[[]]];
root.insertAdjacentHTML('beforeend',`<div>${W1$html}${W2$html}</div>`);
W1$root(E1,m.w1,i[0],i,m);
W2$root(E2,m.w2,i[1],i,m);
// Finalise buckets, then first render exactly once per entry:
n(i[0][0],i[1][0]);
const tick=()=>{m.w1.cups=m.w1.cups+1;n(i[0][0])};
// Push/interval starts get these Main-owned guarded handlers after first render.
```

The mount/stop guard, element selection and registration ordering are required around this
excerpt, not optional runtime deletions. With initial `(-1, '')`, the first pass writes W1
`-1`, W2's input/text `''`, W2's output `-1`. Clicking W1 writes `4` to both cups displays;
inputting `Hall` changes only W2's venue group; a tick writes `5` to both cups displays.
Reversing the two factory calls still works because the buckets already exist and finalisation
restores document order. In a reversed markup placement the ordinals follow that placement.

For an eligible two-widget push, **the extra output** is data plus this shared algorithm (the
symbols `validCups`/`validVenue` denote the specialised schema validators, not truthiness tests;
`prepare` returns an explicit success/failure result). Copy-plan tags distinguish stable records,
nested stable destinations and cells. A flat stable-record case is shown:

```js
const routes=new Map([['w1',[validCups,m.w1,['cups'],i[0]]],
                      ['w2',[validVenue,m.w2,['venue'],i[1]]]]);
function prepare(key,raw) {
  const d=routes.get(key);
  return d===undefined ? failure : validate(d[0],raw,d);
}
function commit(p) {                       // p holds a validated owned value
  const [validator,target,fields,groups]=p.route;
  for(let k of fields) target[k]=p.value[k]; // known decoded keys, no host keys
  return groups;
}
function serverSet(key,raw) {
  const p=prepare(key,raw);
  if(p.ok) n(...commit(p));
}
function snapshot(raw) {
  const ps=prepareSnapshot(raw,routes);     // source's all-or-nothing validation
  if(ps.ok) {
    const groups=[];
    for(const p of ps.values) groups.push(...commit(p));
    n(...groups);
  }
}
```

These functions are shared, not emitted once for W1 and again for W2. Access to `routes` must
be an own-key lookup (or a `Map`): `__proto__`/`constructor` are unknown keys, not route rows.
The complete validator rejects missing/wrong fields before stores; a failed `w1` push leaves
both displays unchanged, a valid `{cups:9}` push writes both to `9`, and a valid snapshot of
`{w1:{cups:2},w2:{venue:'West'}}` commits both before either reader runs. Unknown keys and a
snapshot with one bad widget follow the no-op behavior stipulated for this example. A source
that adds one to decoded cups keeps that transformation in its arm; it is not this generic route.
A route's fields are the decoded layout's release names, not necessarily the source strings
shown here. Nested copy plans use the same generic interpreter and preserve planned identities.

The fixture ledger below is a **future change list**, not permission to bless output in this
PR. Prefixes are `tests/corpus/emit/release/inline/` and `tests/corpus/browser/inline/`.
Every listed emit fixture pins the relevant projection of the code above; every page pins the
observable transcript and retains its development/release comparison. Existing page transcripts
should stay unchanged; emitted output/run hashes change. Development `emit/inline/` piece goldens
must move with the new ABI too.

| Existing emit fixtures to change | Expected shape from the two-widget oracle |
|---|---|
| `WidgetHandler/`, `ArmPiece/`, `ArmSingle/`, `EnumCycleModule/`, `MergedChildren/` | owner `$$root` plus HTML; anonymous group entries, local in-place handler or own-module arm-piece call; no `$$bind`/`$$on` exports; repeated child roots get distinct preassigned plans |
| `ErrorUnreadWidgets/` | route data and one loader as above, schema validation retained with unread errors erased; threshold/shared shape validators retain the same contract |
| `CounterLocal`, `FormLocal`, `EnumCycle`, `MemberReadsWide`, `SingleValueModel`, `TypedMerge`, `PushAndTimer/` | local root scope and `n(groups)`; Main-owned push/tick tails as above; one-value replacement through a cell; controlled input still repaired on empty writes |
| `OldValueAfterWrite`, `SpreadArms`, `SpreadCopies`, `SpreadCopiesBatched`, `SpreadCopiesLookups`, `SpreadCopiesWide`, `SpreadEscapes`, `SpreadWide` | accepted stores use R6 temporaries/hoists before mutation, explicit copies remain explicit, exact whole replacements use cells or checked copy plans; no alias is legitimised by a root closure |

`EmptyElement` and `EmptySandbox` have no dynamic root and need no table/factory solely to fit
this design. Do not mechanically add a closure to static output.

| Existing browser fixtures to rebuild (source basename; directories end in `/`) | Required behavior/projection |
|---|---|
| `CounterLocal`, `FormLocal`, `Counter/`, `Texts/`, `Reader/`, `ResearchS2/`, `ResearchS3/` | the oracle's local groups, cross-reader registration and generic eligible push routes; all existing actions and invalid-push outcomes retained |
| `ArmDefault/`, `ArmEffectOnce/`, `ArmHeldFunction/`, `ArmLetBeforeCase/`, `ArmMessageWhole/`, `ArmNotCase/`, `ArmPiece/`, `ArmSingle/`, `ArmWrapMessage/`, `OneConstructor/`, `OneMessage/` | only proven forwarding keys move; opaque/default/whole-message arms keep their original execution once, then exact groups |
| `PieceLet/`, `PieceLetGroups/`, `PieceRow/`, `PieceTable/`, `FunctionElements`, `EndTags`, `SelectEndTags` | group-local lets and existing markup parser/element facts survive the factory boundary |
| `PlatformElement/`, `PlatformProgram/`, `PlatformReader/`, `PlatformRecord/`, `PlatformTwoLevels/`, `PlatformWidget/` | identical owner/module plan through a project platform layer, no body copied to Main |
| `DefaultTagger/`, `InitCommand/`, `KeysPastCap/`, `LayerStart/`, `PushAndTimer/`, `TopStart/`, `PointerPoint` | handlers published only where needed; starts/init commands occur after registration/first pass; key and event payload semantics unchanged |
| `OldValueAfterWrite`, `SingleValueModel`, `ThrowBeforeWrite/`, `ThrowingRead/`, `ReadDuringDispatch/`, `StopMidDispatch/`, `StopThrowingDisposer/` | hoisted old values, cell reads, throw-before-write, synchronous reads, queued sends and stop/defect behavior retained |

`MissingRoot` and `TwoPrograms/` retain their existing refusal/fault contracts; the rewrite must
not make them successful. Their run hashes are updated only if their emitted bytes change.

New fixtures (the same basename under **both** prefixes unless stated otherwise) have these
specific output and transcript oracles, all with two widgets so an accidental page-wide pass
cannot pass unnoticed:

| New fixture | Required written output and page assertion |
|---|---|
| `RootClosures/` | the complete W1/W2/Main oracle above, including fresh literal `init`; click/input/tick transcript `(-1,'',-1)` → `(4,'',4)` → `(4,'Hall',4)` → `(5,'Hall',5)` |
| `ReaderBeforeWriter/` | W2 factory called first; `i=[[[]],[[]]]` precedes it, W2 appends to `i[0][0]`, W1 appends without overwriting; same displayed values as `RootClosures` |
| `ReaderCycle/` | W1 also appends a reader into `i[1][0]`; neither event names the other factory/binding; each field's event updates its two displays synchronously |
| `ReaderTwoFields/` | one W2 entry reads both `m.w1.cups` and `m.w2.venue`, registered in both buckets; an arm that writes both ends `n(i[0][0],i[1][0])`, and the entry executes once in document order |
| `MainOwnedKeys/` | W1 factory takes a Main handler `h`, wires `on(e[0],h)`; Main arm writes both slices then `n(i[0][0],i[1][0])`; its command/effect occurs once after the pass; Tick and the root event give the same post-pass reads |
| `ValidatedLoader/` | the two route rows and shared `prepare`/`commit`/load code above; valid push, invalid push, unknown/prototype keys, valid snapshot, bad second snapshot member; neither partial writes nor stale cross-reads |
| `PushTransformed/` | Main keeps `decoded.cups+1` and its conditional/error behavior, then `n(i[0][0])`; no route entry pretends this arm is a direct replacement |
| `ReplaceableSlice/` | W1 uses `c[0]`, W2 reads that same cell's current value; a fresh whole-slice replacement updates the cell then `n(i[0][0])`; W2 sees the new value, then the next local edit sees it too |
| `NestedStableLoad/` | route copy-plan data descends into a held nested W1 slice, all validation precedes stores, W2's nested reader updates after push and after the next local event |
| `ControlledNoWrite/` | W2 input's Main handler rejects the user's value with no model write but calls its planned repair bucket; the input returns to `''`, W1's group does not run |

The other new emit goldens write the following deltas to that two-widget program, shown
explicitly to fix the output shape. Each snippet replaces the corresponding part above; it
is not an additional runtime abstraction. The same new pages exercise these variants.

```js
// ReaderBeforeWriter: allocation precedes either call; no R[i]=[] in a factory.
const i=[[[]],[[]]];
W2$root(E2,m.w2,i[1],i,m);
W1$root(E1,m.w1,i[0],i,m);
n(i[0][0],i[1][0]);

// ReaderCycle: W1 also reads W2; W2's original foreign-reader registration stays.
// Inside W1's factory (the additional output element is in its HTML):
i[1][0].push(()=>text(e[2],m.w2.venue));
// The writer handlers remain t.cups=4;n(r[0]) and t.venue=...;n(r[0]).

// ReaderTwoFields: replace W2's foreign entry with this single entry.
const b=()=>text(e[2],`${m.w1.cups}:${t.venue}`);
r[0].push(b);
i[0][0].push(b);
// Main's arm writes both, then one pass (b has one identity in both buckets):
m.w1.cups=4;m.w2.venue='Hall';n(i[0][0],i[1][0]);

// MainOwnedKeys: replace W1's local event with the supplied Main handler.
export function W1$root(e,t,r,i,m,h) {
  r[0].push(()=>text(e[1],`${t.cups}`));
  on(e[0],h);
}
const h=()=>{
  m.w1.cups=4;m.w2.venue='Hall';n(i[0][0],i[1][0]);
  enqueueCommand(commandBody); // existing command host, after writes and pass
};
W1$root(E1,m.w1,i[0],i,m,h);

// PushTransformed: remains Main's code, not a direct-replace route row.
const pushed=raw=>{
  const p=readEvent(raw);
  if(p.ok && p.value.cups>=0) {
    m.w1.cups=p.value.cups+1;n(i[0][0]);
  }
};

// ReplaceableSlice: the entire one-value W1 model is an Int.
// Main owns its cell; both factories receive that same slot explicitly.
const c=[-1];
export function W1$root(e,c,r) {
  r[0].push(()=>text(e[1],`${c[0]}`));
  on(e[0],()=>{c[0]=c[0]+1;n(r[0])});
}
// W2's foreign entry and Main's exact whole-value push tail:
i[0][0].push(()=>text(e[2],`${c[0]}`));
const pushedValue=value=>{c[0]=value;n(i[0][0])};

// NestedStableLoad: W1 captures m.w1.form, whose only field is cups.
// Route data uses the generic copy interpreter's tagged nodes (not new code per root).
const route=[validForm,m.w1,['record',['form',['record',['cups']]]],i[0]];
// The shared interpreter descends before installing cups, preserving m.w1.form.
// W1's local handler is still t.cups=4;n(r[0]); W2 reads m.w1.form.cups.

// ControlledNoWrite: the source rejects W2's typed value; no model store.
// The element's repair dependency selects its existing venue bucket.
const rejectedInput=value=>{n(i[1][0])};
// W2 receives rejectedInput and wires it in place of its local venue store:
on(e[0],v=>rejectedInput(v.target.value),'input');
```

`ValidatedLoader` uses the full shared-loader block above, not a different delta. An accepted
old-value demand (existing `OldValueAfterWrite`) still writes, schematically,
`const old=t.cups; t.cups=4; use(old); n(r[0])`, with the hoist at R5's precise placement;
a two-field swap evaluates both right-hand sides before either store. Neither the runner nor
the root factory may re-inline `old` past that barrier. `ReplaceableSlice` has a second version
where the cell holds a freshly reconstructed record, and its bindings read `c[0].cups`; its
subsequent accepted nested edit mutates that current record, not the pre-push object.

The two-field/order fixtures need an observable ordered probe (the corpus's existing Debug
instrument in its permitted comparison mode), not only text comparisons that could hide double
execution. Cache differential cases belong in `tests/blackbox/build_test.zig`: change only a
writer's HTML/bucket contract, then only a reader's read path, then Main's forwarding/replace
arm, then ownership eligibility; assert warm equals cold and disabled-cache, at both job counts.
The accompanying bad-build fixtures exercise missing retention proof (class 4), unavailable
constructs (class 1/2), the existing class 3 whole-model rule, and ownership's shared/escaped
record errors. They never update a refusal golden to a spread or coarse pass.

**Decisions for the owner (recommendations, not decisions already taken).**

| Decision | Recommendation and rejected alternative |
|---|---|
| Slice versus slice cell | use a direct slice for proved stable records and a cell for semantically replaceable values; never reject an otherwise valid scalar/fresh replacement solely to force a direct record capture. Reject automatic copying of an ownership refusal. |
| Scope of movable handlers | move only keys with proven pure forwarding wrappers; retain Main-owned work as explicit handler parameters. Reject moving a leaf while dropping its enclosing work. |
| Retention and copy evidence | require the explicit root-plan proof above, extending R6/R7's interface if needed before implementation; R5's clean bit alone is insufficient. Reject an unchecked model-holder exemption or invented BIR demand. |
| Multi-field and cross-root ordering | keep D3 and document order with an ordered union of registered groups per tail, deduplicated by entry identity. Reject tea-inline's microtask and immediate independent bucket calls. |
| Generic pushed-state eligibility | factor only proved equivalent replace routes, retaining validation and source transaction boundaries; other arms remain exact Main/arm-piece code. Reject recognising only the helper's name or requiring users to weaken update semantics. |
| Implementation boundary | land the shape only after R6/R7, with cold/warm differential and page/emit evidence together. Keep markup emit-cache misses until plan dependencies can be replayed safely. Reject partial release output that mixes old per-writer reader calls with registration. |

No measurement was made for this amendment. The later implementation still owes #668's S1
byte bar and the owner's comparison; the earlier report's estimates are not a result of this PR.

*Decided 2026-10-23 (the owner, #668's comment of that date): the six recommendations above are
adopted as written.* They are no longer proposals, and this amendment is the implementation
contract of #668:

1. **Slice versus slice cell.** A root holds its slice directly when the root plan proves it a
   stable record; a value the program can replace — a number, a union, a list, a record rebuilt
   fresh — is reached through a cell. A valid replacement is never refused to force a direct
   capture, and an ownership refusal is never answered with an automatic copy.
2. **Movable handlers.** Only a key whose forwarding arms are proved pure — no model write, no
   condition, no command and no effect of their own — has its handler written in its root. Work
   that belongs to `Main` stays there and reaches the root as a handler parameter.
3. **Retention and copy evidence.** A held slice and every generic-loader copy rest on the root
   plan's explicit proof. Where R6/R7's interface cannot express that proof, it is extended
   first. There is no unchecked model-holder exemption and no invented BIR demand.
4. **Ordering.** D3 and document order hold: a tail hands its selected groups to one synchronous
   runner, which runs the ordered union of their entries, each entry once. There is no microtask
   and no run of independent bucket calls one after another.
5. **Pushed state.** The generic loader serves only routes proved equivalent to the source arm,
   validation kept; every other arm stays exact `Main` or arm-piece code. No route is recognised
   by a helper's name.
6. **The implementation boundary.** The whole shape lands at once, with the cold, warm and
   disabled-cache differential and the page and emit evidence of this amendment. No release
   output mixes the old per-writer reader calls with registration. Markup emit-cache misses stay
   until the plan's dependencies can be replayed safely. Preparatory changes that move no emitted
   byte may land before it.

*As built 2026-10-23 (#668): the root closures.* The design amendment above, built whole; the
preceding *as built* rules of §8.3–§8.4 that it reverses no longer describe the compiler. What the
code settled, which the amendment left to the build:

- **The root plan** is `Emit.buildPlans`, serial, after the write-set pass and the pieces pre-pass,
  from the pass's facts (`write-sets.md`, amended 2026-10-23). A program's **roots** are its own
  `view` and each root another module writes as pieces, in placement order: the program's own
  first, then the pieces by their call paths. A piece's **slice** is the exact model path of the
  first argument of its function. A path **keeps its object** when no key's `Key.replaced` path
  may be a prefix of it. Each argument is `held` — a path that keeps its object, handed once as
  that object — `through` — a path below the deepest prefix that keeps its object, handed that
  object and read through it — `cell` — read through the program's model cell, when not even the
  model keeps its object — or `constant`. An argument that is none of these, a value the program
  computes, is refused as a limit of the compiler (§5, class 4; `build/bad/inline/RootComputedArg`).
- **The cell of a replaceable value is its slot.** A value the program replaces — a number, a
  record rebuilt fresh — is read through the nearest object that keeps its identity, whose field
  is the one mutable slot, or through the program's model cell `[model]`, whose one slot the
  handlers write in place of the model's local, when no object of the model keeps its identity.
  The oracle's separate cell `c = [-1]` beside the model is not built: the model's own slot is that
  cell, and every source write lands in it (`browser/inline/ReplaceableSlice`,
  `ReplaceableRecord`).
- **Buckets.** Each read path of the program's read sets is owned by the root whose slice is its
  longest prefix — the first placed among equals — and every other read, the model whole and any
  read not of the model among them, by the program's own `view`. A row is a root that owns a
  read; its buckets are those reads, ordered by `Writes.pathLess`, which is §8.4's structural
  encoding. `groupBuckets` maps a read set to its buckets and `keyBuckets` a key to the buckets
  its writes conflict with, by `Writes.conflicts`, as `sparseConflicts` does for groups. A
  control's repair (§8.3) runs the buckets of the control's own binding entry.
  *Amended 2026-12-30 (#2500):* the read sets that make buckets are those a binding entry may
  join: a hole's, that of what a hole calls, a selector's, a `let`'s, the `view`'s, and that of an
  argument of a view helper's call that is **not** proven pure and total, which the entries of the
  call evaluate (`HoleFacts.entry_groups`). The reads of a pure, total argument
  (`{banner model.status}`, `{note model}`) make no bucket for the argument's sake: a binding of the
  helper's markup reads what it reads of the argument by its own read set. Before, such a read was
  a bucket with no entry, which every key that writes the path selected, so a pass of one bucket
  was `passes([…])` and the page shipped `passes` and its sort. The plan is made before any module
  is lowered, so the plan and the lowering ask one function, `src/js/PureTotal.zig`, over the BIR
  and the checker's answers. A call that shares another call's facts (`write-sets.md`, amended
  2026-12-27) is asked for its own arguments: the two are alike in what they read, and not in
  whether they are pure and total (`browser/inline/HelperArgSharedImpure`).
- **Ordinals.** The runtime's `entry(f, buckets)` gives each entry its ordinal as it is made and
  adds it to each bucket of what it reads, one bucket or an array of them. The
  mount makes the program's own entries, then calls each root's factory in placement order, and a
  factory makes its entries in document order, so the order made is the pass order: the program's
  own entries, then each root's — the order §8.3's passes had. Each bucket is filled as entries are
  made, so it is in ordinal order and finalisation sorts nothing. `pass(bucket)` runs one bucket;
  `passes([…])` stamps each entry once and sorts the union by ordinal; `first()` runs every entry
  made at the mount, once, before the subscriptions start.
- **The factory** is `<Module>$<declaration>$$root$<n>`, taking `(elements, holder…, row?,
  table?, handler…)`: one holder per argument of the root's function, its own row when it fills
  it, the program's table when it fills another root's, and one handler per constructor of a key
  that stays the program's, in the order of each one's first event. A root with no binding and no
  event has no factory. The program's own `view` is written in the mount.
- **Moved handlers** (the owner's decision 2). A key moves into the root at the hole whose one
  `Html.map` applies the key's first constructor when the key has two steps; the program's arm for
  that constructor is exactly `{ model | f = W.fn sub model.f }`, reached through calls of the
  module's functions that hand the message and the model on and, for `Tea.element`, as the model
  of a pair whose command is `Cmd.none` (`Emit.forwardOf`); `model.f` is the root's slice and is
  `held`; `W.fn`'s arm piece for the key takes the branch's fields and the slice alone; no
  subscription names the key; and no command of the program runs, which would need every handler
  at the program's dispatcher. Any other key's handler is the program's, handed to the root
  (`browser/inline/MainOwnedKeys`).
  *Amended 2026-11-24 (#2063):* a key the root handles itself can have a second handler, the
  program's: an event that goes through the dispatcher (§8.3, amended 2026-11-05; *A handler value
  that is not one constructor*, below) gives every key a named handler at the program site. The
  two are the same arm with the same pass, and both write the slice the root holds, in place. The
  root's own events of the constructor alone call the root's handler; the dispatcher calls the
  program's (`browser/inline/PieceHandlerMoved`).
- **Pushed state** (the owner's decision 5). A route is what `write-sets.md`'s `findRoutes`
  recognises, amended the same day: a tail of `update` that gives a field `F x model.f`, `F` a
  function whose body is `Result.withDefault D old` with `D` not reading `old` (or, amended
  2026-10-23 below, any function that reads `old` only as a whole tail) — so its result is
  the old value itself, or a value made from `x` alone that holds nothing of it — reached with
  nothing on the way reading the model, every declaration on the way called only there — by its
  own module and by every other. Its site
  is lowered as the loader: a keyed `case` as `load(model, table, key, raw)`, `table` a constant
  of `[key, row]` pairs, looked up by an own-key scan, so `__proto__` and `constructor` are
  unknown keys; an update or a record of every field as `loadAll(model, rows, raws)`, which runs
  every row's function before it copies any result. A row is the constant `[F, field, plan]`: the
  source's own function, which validates and decides between the old value and the new, the field,
  and the copy plan — the record type's fields, each record field with a plan of its own. A result
  that is not the old value is copied into the old object, which keeps its identity, nested
  records descended into (`browser/inline/ValidatedLoader`, `NestedStableLoad`; a transformed
  push stays the program's code, `PushTransformed`). The copy is exact: the old object has no
  holder but the model's slot — nothing on the way to the route reads the model, the model is
  exclusive at the entry (`ownership-checker.md` §31.8), a binding that retains an argument is
  in the push's pass and is evaluated again, and a program whose commands run keeps no route,
  since a command's closure from an earlier dispatch may hold the old object. A field the copy
  writes by assignment — a list, a union, a number — takes the result's value itself, as the
  source's replacement does, so it shares what the source would share and the ownership checker
  judged that sharing; a record field is copied into, so it shares less. So the evidence is
  the route's own proof and ownership's entry exclusivity; R5's table needed no extension
  (decision 3). The write-set pass reads a route site as the copy it is (`write-sets.md`), so the
  model and its routed slices keep their objects in the plan.
- **Retention** rests on `Key.replaced` and the ownership channel's clean bit
  (`Lower.Input.ownership`, `Emit.runWrites`'s `in_place`): an update of a module that is not
  clean, a project's platform layer among them, is trusted to keep nothing, and its program's
  slices are read through the program's model cell (`browser/inline/PlatformWidget`,
  `PlatformReader`).
- **What stays as it was.** A key's pass is the buckets its whole write set reaches, at the end of
  its arm: §8.5's per-tail passes are not built (the write-set pass's per-path sets are not
  either), so a route's row carries no groups and a push runs the buckets of every root its key
  may write, as the pass before this one did. The development output of a piece keeps its arm
  pieces as exports; release fuses a factory used once into the mount.
- **Caches.** App modules are lowered on every build and the plan is made on every build from the
  modules' BIR; the emit pack covers the embedded modules only, none of which is a root's owner or
  a program. `build_test`'s *root closures: warm, cold and cache-less builds agree…* edits a
  writer's markup and buckets, a reader's read path, the program's forwarding arm and a slice's
  identity in turn, with every interface kept, and compares warm, cold and cache-less builds at
  one job and eight, development and release.
- **Evidence.** The new pages and goldens of the fixture ledger above — `RootClosures`,
  `ReaderBeforeWriter` (the reader placed first), `ReaderCycle`, `ReaderTwoFields` (one entry in
  two buckets, run once, logged), `MainOwnedKeys`, `ValidatedLoader`, `PushTransformed`,
  `ReplaceableSlice`, `ReplaceableRecord`, `NestedStableLoad`, `ControlledNoWrite` — whose
  transcripts are, normalised for the platforms' anchors, `browser-tea`'s for the same sources; the
  bad builds `RootComputedArg` (class 4), `RootsSharedRecord` and `RootsPayloadRecord` (the
  ownership checker's record errors), beside the existing class 1, 2 and 3 fixtures; every
  existing `browser/inline/` transcript unchanged.

*Amended 2026-11-24 (#2063): a handler value that is not one constructor.* An event of a root's
markup whose handler value is not one constructor that takes the payload or nothing was a limit of
the compiler (§8.7, `PieceEventArgs/`). Such a value is a function of the payload that is not a
constructor (`onClick={handle}` with `handle : Event → Msg`, or a lambda), a constructor applied
to values (`Go 1`, `Go (model.page + 1)`), a call that makes the message, or a message a
parameter of the root's function holds. It is compiled as such an event of the program's own
markup is (§8.3, amended 2026-11-05), with the work split between the two modules:

- **The root makes the message.** The listener is `on(E[n], send, type, make)`, written in the
  root's factory. `make` takes the event and gives the message of the root's own type: the
  handler value applied to the payload — what the event's extractor reads, when it has one, read
  first — evaluated in the root's module with the parameters of the root's function read from
  their holders, so from the model the page holds then (Q1). It enters the eager arms and the view
  helper calls the event is in, as a binding of the root does. The runtime's `send` calls `make`
  first, inside the dispatch guard and while the event is dispatched, also when the send waits.
  So a handler's `Html.preventDefault` takes effect, and a link whose own handler prevents the
  default is not a request (`boundary.md` §9.8.13 (c), step 1). An event that declares
  `preventDefault` or `stopPropagation` has its listener written in place, as any such event of
  a root has, and that listener hands the runtime's `send` the factory's `send` and `make`.
- **The factory takes `send`**, one more parameter after its handlers, only when the root has such
  an event: `(elements, holder…, row?, table?, handler…, send?)`. A root that takes it is called
  on its own, as a root that takes a handler is, and is not one of a run (§8.4, amended
  2026-10-24).
- **The program hands its dispatcher.** `send` is the dispatcher itself when no `Html.map` is
  around the call of the root's function. Otherwise it is a function that applies the maps'
  constructors to the message, the innermost first, and calls the dispatcher with the result
  (`Context.programPieceWrap`, interface 1.41). Each map is a constructor of one field, as for a
  handler of the root (*View pieces*, above). The program then has its dispatcher, made as when a
  command runs (§4): every key has a named handler with its write pass and its command.
- **A control on the element of such an event** is written back by the handler of every key of
  the program (§8.3, *Controlled inputs*): any key may be the one its event reaches. The root
  hands the program the buckets of the control's binding.
- **Pay for what you use.** A root with no such event is compiled as before, byte for byte, and
  so is the program that shows it. An event of the constructor alone keeps its handler, a
  parameter of the factory or the root's own.
- **What stays refused**, each a limit of the compiler, class 4, at the event:
  - A handler value that reads a `let` of the root's function, or an argument of a view helper's
    call the event is in that reads one. In the program's own `view` such a `let` is a memo node
    (§8.2, amended 2026-11-23): the handler takes the value the last pass computed and evaluates
    nothing of the `let` at the event. Another module's markup has no memo node yet
    (`PieceEventLet/`).
  - An event in a view helper's call one of whose arguments is not proved pure and total. The
    program's own `view` keeps, for the handler, the arguments its binding evaluated (§8.2,
    *Evaluation order*). A root does not, and `make` would evaluate the argument again at the
    event (`PieceEventHelperArg/`).
  - Such an event of a root shown under an `Html.map` whose function is not a constructor of one
    field (`λsub → Tagged 3 sub`), at the program's hole: the same rule as for a handler of the
    root (`PieceEventMapArgs/`).
  - A handler written as a literal, as in the program's own markup.
- **Not built:** a constructor applied to values could reach its key's handler directly, with its
  arguments evaluated in the root, as the program's own markup does. It goes through the
  dispatcher, which costs the program its dispatcher and a named handler for each key.
- Pages: `browser/inline/PieceHandler` (a `Tea.element`: a link whose function handler prevents
  the default beside a plain link that `onUrlRequest` hears, a constructor applied to a constant
  and to a value of the model, a lambda of an input's text on a controlled input, a handler in
  an eager arm, and a lambda on a form's `onSubmit`, which declares `preventDefault`),
  `PieceHandlerMoved` (a sandbox: a key the root handles itself and the dispatcher's handler of
  the same key, their clicks mixed), `PieceHandlerNoMap` (no `Html.map`: `send` is the
  dispatcher), `PieceHandlerTwoMaps` (two maps: `Wrapped (CounterMsg msg)`),
  `PieceHandlerHelper` (the event in a view helper's call whose argument is pure),
  `PieceHandlerRun` (such a root beside a run of two roots, called on its own), and
  `PieceHandlerReplaced` and `PieceHandlerCell` (`make` reads the model after the program
  replaced the root's record, or its whole model: through the model's object, or its cell). Each
  transcript is `browser-tea`'s of the same source, but for the placeholders the headers of
  `PieceHandler` and `PieceHandlerRun` name. `browser/prerender/PieceHandler` is such a root on a page the client takes
  over, wired through `onTaken` as its other events are (`prerender.md` §6.5).
  `emit/release/inline/PieceHandler` pins the shape: the root's listeners `l(a[2],d,undefined,
  ()=>({$:1,a:1}))`, and the program's `send`, `a=>{w({a:a})}`, around its dispatcher `w`.

*Amended 2026-10-23 (#896): a route's function is any function whose result is `old` or holds
nothing of it.* On S1's own programs the root plan's proof failed at N ≥ 16: the generator writes a
widget's `replace` in two shapes, `Result.withDefault (Json.decodeValue state) model` and `case
Json.decodeValue state of Ok new → { … from new … }; Err _ → model`, and only the first was a
route. One widget of the second shape left the `Snapshot` tail a record literal of the model, so
the model, and every slice under it, could be another object after a push: the model was a cell,
every reader read through it, and no handler could move into its root, which needs its slice
`held`. At N = 1 every widget had the first shape. The copy needs only what the first shape gives:
`F`'s result is `old` itself or a value that holds nothing of it. So a route's `F` is any function
that reads `old` only as a whole tail — through `let`s and `case`s that do not read it — or as the
default of a tail `Result.withDefault D old`, every other tail reading nothing of `old`
(`write-sets.md`, amended the same day). The second shape is one: its `Ok` tail is a record made
from the decoded value alone, which the loader copies into the old object as it copies `D`'s
value. A function that reads `old` anywhere else — `Ok new → { model | f = new.f }` — stays a call,
written as the source says. With it, every slice of S1's `unique-components` at N = 1, 16, 64 and
256, seeds 1–3, is held, and each widget's keys move into its root (decision 2): the forwarding
`update msg model = ( step msg model, Cmd.none )` → `step` → `{ model | wN = WN.update m
model.wN }` was already proved pure; only the cell stopped it (`browser/inline/CaseLoader`,
`emit/release/inline/CaseLoader`).

*Amended 2026-10-23 (#896): no store of what the model already holds.* #888 left out two stores
that change nothing (`ownership-checker.md` §31.12, *As built — R7*); the root closures brought
three shapes back. Each is now left out, exactly where the store would change nothing:
- **The handler's `model = next`.** When no key gives the model another object — the plan's proof
  that no key's `Key.replaced` holds a prefix of ρ (`programModelKept`, interface 1.18) — the arm
  wrote the object the model holds, and the handler stores nothing, for an element's pair too. The
  arm still runs, as a statement (`Opt` drops a binding nothing reads, and with it the arm's
  writes), and an element's pair is kept only when its command runs: `l=a=>{K(a,f);t([…])}`, not
  `let b=f,c=K(a,b);f=c`.
- **A field stored back from a call that answers it.** `{ model | w7 = W7.tick model.w7 }`,
  `W7.tick` answering its model or an update of it written in place, writes `W7$tick(m.w7)` and no
  `m.w7 = …` (`ownership-checker.md` §31.12, amended the same day; `emit/release/inline/TickInPlace`,
  `browser/inline/TickInPlace`).
- **The value of a record written in place, discarded.** `c.a=4,c;` — an arm piece's value where
  the handler holds the slice — is `c.a=4;` (`backend.md` §9, *Compact statements*, item 10).
  The residue a `case` arm of the program leaves, `let c; … c=b`, the result's temporary nothing
  reads once the handler stores nothing, is not removed by this amendment.

*Amended 2026-10-23 (#896): the runtime a page ships.* The runtime's group and loader functions are
exports of `Inline.beni`, and dead-export removal already leaves out each one a page does not
call: a page with one bucket per pass ships no `passes` and no sort, and a page with no route ships
no loader and no copy (`emit/release/inline/CounterLocal`, `RootClosures`). S1's pages call them all,
even at N = 1: a key that writes two fields selects two buckets, and the push selects every bucket.
So what changes is what each one costs, and what a pass names. Every change gives the same result
as before:
- `entry(f, buckets)` gives `f` the count of entries once it is in as its ordinal. That is one more
  than its place, so the order is the same. One loop adds it to its buckets, whether `buckets` is
  one bucket or several.
- `passes(buckets)` is `pass(Array.from(new Set(buckets.flat())).sort(byOrdinal))`. Each entry
  runs once, in ordinal order. The pass stamp is gone.
- `load` is `loadAll` of the one row its key finds. `loadAll` maps its rows to their functions'
  results before it copies any of them, as before, and the separate `commit` is gone.
- A pass that selects every bucket of one row passes that row, the array of its buckets. A pass that
  selects every bucket of every row passes `table.flat()`. So the push of a program whose key writes
  every widget is `passes(t.flat())`, not a list of every bucket, which grew with N.

*Amended 2026-10-24 (#916): a run of roots is mounted through one table.* The mount called each
root's factory by name, after it had found the root's elements with `part(E[n])`: about 8 B per
widget on S1 for the lookup, the call and its arguments. Now roots next to each other in placement
order whose factories take no handler and fill their own rows, the rows next to each other in the
same order, are one **run**, and a run of two or more is one call of the runtime's
`roots(rows, elements, from, table, at)`. Row `i` is `[factory, holder…]`, the holders as the
plan hands them; `roots` calls each factory in turn with `part(elements[from + i])`, the row's
holders, `table[at + i]` and the table. A factory takes only what it uses, so the table is ignored
by one that fills no other root's row. `elements` is the `children` of the roots' parent when the
roots are its element children `from` to `from + len - 1` in order — `E` is then not looked up
for them, and not at all when nothing else refers to an element by its place — or else an array of
each root's top element, `[E[n], …]`, with `from` 0. A root that takes a handler (decision 2), or
fills no row, is called by name as before, where it stands, and ends the run.

Nothing a program does changes. Each factory is still called once, in placement order, so the
entries are made, and given their ordinals, in the same order. The holders are reads of the model,
which no factory writes, so reading them all before the first factory runs reads the same objects;
and `part` reads a root's own subtree, which no factory changes before the first pass
(`browser/inline/RootRuns`, `emit/release/inline/RootRuns`). A page with one root ships no
`roots`.
*Amended 2026-10-24 (#915): one row per route, and `Object.assign`.* A route's row is no longer a
constant of its own that a table and a site's list both name. It is written once, as data, in the
table of the keyed site that names it: `[key, F, field]` — the source's key, the route's function
and the model's field. A site of every field (`{ w1 = W1.replace widgets.w1 model.w1, … }`) or an
update whose rows are exactly a keyed site's, in the same order, passes that table; any other site
writes its rows where it stands, `0` for the key. Its raw values are passed as the one object they
are each read from at their row's own field — `widgets` above, a field being spelled by its text in
both records (`Fields`) — or, when there is no such object, as a record of them by field, evaluated
in row order. `load(model, table, key, raw)` loads the first row whose key is `key`, and
`loadAll(model, rows, raws)` each row with `raws` at its field (*amended 2026-10-24, #936, F6:* a
keyed table's keys are its `case`'s string patterns, which differ — a repeated one is
`redundant_pattern` — so `load` keeps every row whose key is `key`, of which there is at most one,
and no longer cuts the list to its first): every row's function first, then
each copy, as before. A copy is `Object.assign(old, next)` when no route of the program has a record
field whose object the copy keeps. `next` is a record of the route's type, which a function of `x`
alone made, so its own fields are exactly the type's, and the result is the plan's. When a route
does have one, every row adds its plan, `[key, F, field, plan]`, and the program calls
`loadPlanned` and `loadAllPlanned`, which walk it as before. Each loader hands the one function
that loads rows a copy function of its own, so a page ships the walker only when it calls them,
and the release optimiser writes the copy in place. So a page whose plans are all flat
ships no walker (`emit/release/inline/ValidatedLoader`, `CaseLoader`, `ErrorUnreadWidgets`,
`NestedStableLoad`). Validation, its order and the snapshot's all-or-nothing are unchanged: the
functions are the source's own, and they all run before any copy.

*Amended 2026-10-24 (#915): a row holds the shape of a function that decodes or keeps.* A route's
function whose body is exactly `Result.withDefault (Json.decodeValue x) old`, `x` and `old` its two
parameters, is "the decoded value, or the old one". When the program takes the shapes side of
`schema.md` §6's fork and that run is a shape run, its row holds the run's shape in place of the
function: `[key, shape, field]`. The loader decodes the raw value with core's `validShape` of it,
which the lowering hands it last, and gives the decoded value or the old one, as the function's
body does. `Result.withDefault`'s argument is the old value, so the decoded type is the field's
type, and the copy is the one any route's is. The program then calls the `…Shaped` loaders. They
tell a row's shape (an array) from a function by `typeof`, so a row whose function is anything
else — a `case` on the run, `CaseLoader`'s `W2.replace` — keeps its function. The tail's call of
the function is not followed by reachability (`Emit.shapeRoutes`, a cut at the call's callee), and
the shape and `validShape` are roots. So the function is in the output only when something else
names it. The codec's shape is exported by the function's module, which in a development build the
program's module imports. On the workers side of the fork the row keeps its function: a worker is a
function too, and the loader could not tell it from the route's own (`emit/release/inline/
ShapeLoader`, `browser/inline/ShapeLoader`, whose transcript is `CaseLoader`'s).

*Amended 2026-10-24 (#946, E7 of the S1 hand-minify pass): a row holds the shape and the
constants of a `case` that decodes or keeps.* A route's function whose body is exactly `case
Json.decodeValue x of Ok new → { … }; Err _ → old` is "the decoded value with some constants, or
the old one". Here `x` and `old` are its two parameters, `new` is the `Ok` pattern's variable,
and each field of the record is either `new`'s field of the same name or a constant. A constant
is an integer, float or string literal, or a constructor without arguments of a type that
another module declares. A constructor of a schema, of the program's module or of the function's
own module is not taken. When the run is a shape run, the decoded record's fields must be
exactly the fields the record copies from `new`. Then the row holds the run's shape and a record
of the constants after its field, `[key, shape, field, constants]`, or `[key, shape, field, plan,
constants]` when the program's rows carry plans. The program then calls the `…ShapedConst`
loaders. Their copy writes the decoded value's fields and then the constants into the object at
the row's field: `Object.assign(old, next, constants)`, or the plan's copy and then
`Object.assign(old, constants)`. A row without constants has nothing at that index, and
`Object.assign` skips `undefined`. A row whose result is the old value is not copied, so the
constants are written only with a decoded value, as the `Ok` arm writes them. Every route's
`case` in the S1 benchmark is this one: a widget's typed-input field reset to `Nothing`.

Why the change is exact:
- The decoded record holds exactly the fields that the function's record copies, under the same
  names. The object the copy writes therefore gets the same fields with the same values as the
  function's record would give it.
- The constants are made once, when the table is made, not at each call. Each is a literal or
  the one object of a nullary constructor (`backend.md` §4, *A nullary constructor is one
  object*), so every read sees the same value.
- Validation and its order are the codec's.
- A snapshot stays all or nothing: every row decodes before any copy, and the constants are
  written in the copy.
- The row's call of the function is not followed, as for a shape row of #915, so the function
  is in the output only when something else names it.
- A constructor constant is built where the table is made, so it is a root of reachability. An
  arm on it is kept (`backend.md` §9, *A `case` arm on a constructor nothing builds*), even
  where the function was the constructor's only maker.

Fixtures:
- `emit/release/inline/ShapeLoader` and `browser/inline/ShapeLoader`: `W2.replace`'s constant is
  `seatsTyped = Nothing`.
- `emit/release/inline/ShapeConstants` and `browser/inline/ShapeConstants`: constants of five
  kinds (a string, an integer, a float, `False` and `Nothing`). A record that reads a field of
  another name, and one that gives a constructor of its own module's type, keep their functions.
  Pushes, a bad push and two snapshots behave as the source says. The expected transcript was
  made with the compiler before this change.
- `emit/release/inline/ShapeConstantBuilt` and `browser/inline/ShapeConstantBuilt`: a program
  with no `schema` whose route resets a field to a third module's constructor that nothing else
  builds. The arm of the view on it is kept, and a push shows it.

*Amended 2026-10-24 (#915): a snapshot's record of widgets is written from the route table.* A
snapshot names each widget twice: once as a row of the keyed route table, and once as a field of the
schema record that holds the widgets' raw states (`schema Widgets = w1 : Value as "w1" …`), whose
shape lists every key, its reader and its name. Now, when a record schema of this module has only
required `Value` fields, each with a key that is its name and is ASCII, and its fields in the
declaration's order are exactly a keyed table's rows, each field's key its row's key and its name its
row's field, its shape is written from the table (`SchemaLower.shapeOfRoutes`):
`(e=>{const s=e.slice().sort((a,b)=>a[0]<b[0]?-1:1);return[R,e.map(x=>s.indexOf(x))].concat(s)})(T.map(r=>[r[0],V,0,r[2]]))`.
The value is the shape `shapeRecord` writes, except that `order` is always a list: the same entries,
in the canonical order (`fieldOrder` sorts by bytes, which is the order `<` gives for ASCII), and
`order` is the places of the entries in the declaration's order. So what `schema.md` §6 promises of a
shape run holds: each key is read once, in the declaration's order, up to the first failure. The
record made is the same, the validation is unchanged, and the snapshot stays all or nothing. The
route table is hoisted before the module's declarations, so it is defined when the shape is made
(`emit/release/inline/SnapshotFromTable`, `browser/inline/SnapshotFromTable`: its widgets are
`zed` and `amy`, so the order is not the identity, and a snapshot missing a widget, with `null` or
an array as its widgets, or with an extra key behaves as it does with the literal shape; the
expected transcript was made with the compiler before this change).

*Amended 2026-10-24 (#936, E2): a root's handler that one event sends is written in its listener.*
A moved key's handler — the root factory's own — that exactly one event of the root sends, with
the fields that event gives (its payload, or none), is no longer a named function the listener
calls: the listener is the handler. A payload event's listener reads the payload first, through
the event's extractor, binds it as the key's one field, then runs the arm and its write pass —
`a=>{let c=t(a);b.a=c;p(d[0])}` in place of `let f=a=>{b.a=a;p(d[0])};m(a[0],a=>{f(t(a))},"input")`.
The payload is read exactly where the call read it, before anything the arm does, and the listener
is still handed to `on`, so the arm runs inside the dispatch guard as before. A key two events send
keeps one named handler both listeners call, and a handler the program hands in is untouched
(`emit/release/inline/WidgetListeners`, `browser/inline/WidgetListeners`). When the arm reads the
payload once, folding the binding into its use is the release optimiser's (`backend.md` §9 item 1).
*Amended 2026-10-25 (#559):* the listener of a payload event with an extractor takes the payload,
which `on` reads through the extractor it is handed (§8.3): `a=>{b.a=a;p(d[0])}`, with `t` the
last argument of `on`.

*Amended 2026-12-10 (#2788, slice A3 of `plans/966-port.md`): **components**.* Elm's model is
`Html.map` and nested TEA: a module with a model, messages, an `update` and a `view`, its `view`
shown wherever the page calls it. Solid's model (rule 8, Solid by default) is a component whose
template its own module compiles once and clones at each place it is used, its props evaluated
where it is called (dom-expressions' `template` and `createComponent`). Until now another module's
markup was written only as pieces, for one place, and every other shape of it was a limit of the
compiler. Now:

- **A component.** Another module's markup root that the pieces pre-pass (`Emit.findViewPieces`)
  finds shown at more than one place, or that holds what its pieces do not write — a `For`, a
  `Show`, a hole whose value is a `Maybe` or a list of markup, or markup another module's function
  makes (`Html.map`, `Html.text`, a third module's view) — or whose function the program hands an
  argument that is neither a path of the model nor a constant (`heldArguments`, the case
  `RootComputedArg/` refused), is a **component**: it is not written as pieces, its declaration
  stays code (`Emit.markConsumed` does not consume it), and its root is a markup value of its own
  module's kind (§8.2, *A markup value at run time*). Each hole that shows it is a value hole, in
  the hole's read set, its call evaluated there; each place is an instance of its own, made by the
  kind's `m` and written by its `s`, so two places share nothing but the kind, and two instances
  over one model show the same values because each reads the model. Its events go through the
  dispatcher with the message the instance's `s` last kept, under the `Html.map`s around the call
  (`valueMap`), so a message reaches the `update` of the instance that sent it. A root shown at one
  place, with none of the above, is still written as pieces: they are the faster form, and a
  component pays a value hole's costs (below). A component node in another module's markup leaves
  the root pieces, which refuse it (class 1): a component node in a block's markup is not compiled
  either (below).

  *Amended 2026-12-26 (#3214, #3210):* two more roots are components. **A root a hole calls
  anywhere but the page's own level** — in an arm of a branch, a row, a `Show`'s body, a helper's
  markup — because the lowering writes pieces only for a hole of the page's markup (`pieceHole`,
  `ctx 0`) and every other hole is a unit's, which shows the call's markup as a value and so calls
  the declaration (`Emit.shownAsPieces`). Before, such a root was written as pieces and its
  declaration left out, and the page failed to load: development's import of the function named
  nothing `Panel` exported (`SyntaxError`), and release called a name no code declared
  (`browser/inline/PieceInOneArm`, `PieceInOneCaseArm`, `PieceInNestedArm`,
  `PieceInHelperInArm`). **A root whose declaration has a `let` nothing reads whose value may have
  an effect** (`Debug`'s included): a statement of the body, which runs once per call, as §8.2
  says, and which the binding functions of pieces have no place to run — each runs when what it
  reads changes. As a component each call of the declaration runs it (`Emit.unreadEffectLet`).
  The backstop for the first is the link check of `backend.md` §2 (*amended 2026-12-26*).

  *Amended 2026-12-26 (#3226):* "a hole calls" missed a component's prop. `markConsumed` counted
  every value of the program's markup that calls the root's function — a hole's, a prop's, an
  attribute's, a `For`'s or a `Show`'s list, key or fallback — as a place the pieces are written,
  and `shownAsPieces` walked holes alone, so `<Mid body={Panel.panel 7} />` left the declaration
  out while the prop called it, and the link check stopped the build. Both now read one walk,
  `Emit.markupCalls`: a root is written as pieces only when each call of it that walk finds is
  the value of a hole of the page's own level, and otherwise it is a component.
  The page's own level is what the lowering writes pieces at: a `view` of several top-level
  nodes writes none at a hole among them (`topLevel`), so such a hole counts as a value's too
  (`Emit.pageRootHoles`); before, it was counted as the page's and the build was refused.
  `browser/inline/PieceInFragmentView`, refused before.
  `browser/inline/PieceInComponentProp`, `…Map` and `…Arm`, red before in development and
  release, and `…AndPage`, which built before as now.
- **A component node** (`<Card title={…} />`, `language.md` §11.8) of the page's markup or a row's
  is a value hole whose value is the component's call (`cx.componentCall`), its props evaluated
  where the node stands, in `language.md` §6's order. Children written between its tags that are
  one element are a block of a kind of their own, made where the call is and handed to the
  component as its `children`; one hole is that hole's value; one text is `Html.text`. In a branch,
  an arm that is a component node with no children is a value, its call made where the arm is
  chosen (`componentRootValue`), and an arm that holds one is a branch region, whose unit shows it
  as a value (`holdsComponent`), in a helper whose body is the branch too
  (`browser/inline/ComponentArms`). A component node in a block's markup, an arm that is a
  component with children, children of more than one node (a fragment held as a value, the same
  limit as §8.2's), and one inside a control whose value changes stay limits of the compiler,
  class 1.
- **A `For` in a block's markup** — a component's rows — is written by the block's `s`: `forRows`
  over the list the block holds, each row's `make` handed the dispatcher the instance keeps as its
  `d` (only a kind whose markup holds a `For` keeps one), each row's `set` evaluating the row's
  values as §9's rows do. A `For` there whose rows are markup values or branches, that has a
  `fallback`, or that stands in a row of another `For` (whose captures the block's `s` cannot read
  where they are bound; `build/bad/inline/ForNestedInComponent/`), stays class 1. *Amended
  2026-12-11 (#2787, A2):* one whose rows are markup values is compiled (§8.2, *Markup built from
  data*).
- **Which keys write a value hole back** (*amending §8.2, *Events and controls**). A block's
  control is written back by every message the dispatcher hands a handler, which a block's own
  events are, and by the key of each listener of the page's own markup on an element around the
  hole, which a click on the block's control reaches as it bubbles (`elementWithin`;
  `browser/inline/ComponentControlBubble`, from the review of #2882). A listener elsewhere on the
  page cannot edit that control, so its handler runs only its key's pass. Before, every key's
  handler ran every value hole, and a component whose function logs logged at every message
  (`browser/tea/VerifyQuietComponent`).
- **A constructor is pure and total** (*amending §8.2, *Evaluation order**, #2686): a constructor
  alone (`Inc`) or applied to values that are (`Go 1`) is classified as a literal is
  (`Lowerer.instSafeMode`), so a view helper's argument that is one keeps nothing for the handler,
  and in another module's markup it is not refused (`browser/inline/PieceHelperCtor`).
- **`Html.map` in a branch's arm** (#2869): a hole of an arm's markup whose value is markup under
  `Html.map` is a value hole of the arm, as at the page's own hole (`Page.helper`), not a branch
  region; `view model = box model` with `Html.map` in `box`'s markup builds
  (`browser/inline/MapInViewHelper`).
- **Measured** (rule 8): a component is A1's markup value and nothing new at run time: the same
  block, kind, `valueSlot`, `valueShown` and `forRows`, measured against Solid 2 in §8.2
  (*Measured*), so no runtime function was added and no new shape needs a new measurement. Its
  template is parsed once, cloned once per instance, and each pass of its read set calls the
  function and runs the kind's `s`, every write compared with the page. What it costs over pieces
  is the dispatcher (a page with a value hole has one) and the call per pass, so a root shown at
  one place with none of the shapes above stays pieces. No `emit/` golden moved.
- **Pages.** Moved from `browser/tea/` and `browser/dom/` (`browser/ported.txt`), each with the old
  page's transcript but for form: `MapLambda`, `CountersOneModule`, `Events`, `SkippedCallsLive`,
  `SvgDrawing`, `TemplateCalls`, `TemplateChildren`, `TemplateClock`, `TemplateClockRows`,
  `TemplateControlLists`, `ValuePath`, `VerifyQuietComponent`; and two whose transcripts differ by
  decided rules their headers name: `GroupedReadsDom` (holes run when their reads are written, a
  handler's message is read at the event, §8.3) and `TemplateOwnedRows` (a moved row keeps its
  focus, `language.md` §11.9). New, each with `browser-tea`'s transcript of the same source but for
  form: `ComponentPlaces` (two instances over two models and a third over the first's model, a
  controlled input and a `For` in the component), `ComponentArms`, `ComponentControlBubble`,
  `ComponentRowValues`,
  `PieceHelperCtor`, `MapInViewHelper`, and the withdrawn `build/bad/inline/` fixtures that build
  now, each a page of its name with steps: `PieceTwice`, `ForInPiece`, `PieceInPiece`,
  `RowComponent`, `RootComputedArg` (without their `Browser.mountAt`, since a page has no
  `#root`). `browser/tea/Counters` builds and waits for C3 (its steps use `flush`); `Blocks` stops
  at children of several nodes. `browser/inline/HelperSkip` and `HelperSkipDom` log fewer lines
  than before, closer to `browser-tea`'s: a listener of the page's own markup that stands around no
  value hole no longer runs it.
- **Not done here**: a handler of another module's markup that reads a `let` of its `view`, or sits
  in a view helper's call with an argument not proved pure and total (`PieceEventLet/`,
  `PieceEventHelperArg/`, #2688), stays class 4: the pre-pass cannot see either, so such a root is
  still pieces. A constructor applied to values in another module's markup still goes through the
  dispatcher (#2687).

### 8.5 Per-path passes

A key's write set joins what every path through its arm writes (`write-sets.md` §4.4): a host
event that one key receives — `Pushed`, decoded in the arm into `serverSet` of one widget or a
`snapshot` of all — writes every widget's state, and one pass at the end would run every binding
of the page for each push. So a key's arm, through the program module's own functions it calls, is
written in place, and **each tail** — each result of a `case` or `if` arm the value of the key's
`update` can be (`programArmTails`) — ends with its own pass, of the groups that tail's writes
reach (`programCallsAt`, `write-sets.md`'s per-path sets, amended 2026-10-17). A function of
another module is one path: its arm piece returns, and the pass follows.

### 8.6 Lists

`List` is positional only (#294, #298). S1 compiles what reads a list whole — `List.length`,
`String.join`, `List.foldl` in a hole — and the arms that append (`[ …xs, x ]`), remove the last
element (`List.pop`) or clear it, each a write of the list's path. A `For` is not S1's: a keyed one
is a limit of the compiler naming keyed rows; a positional one is S1's only if it stays small, and
is a limit until its size is reported. An edit of `List` rows by id (`List.filter (λr → r.id ≠
id)`, a `map` with an id guard) is a language rule's error that names `Dict.update`: **`Dict` is
the keyed collection** (§5, class 3, from S2).
*Amended 2026-10-25 (S2's design pass):* §9 is the rule. The error is decided by the write's edit
tag at the `For`'s path and by whether the edit's callback reads the row's key field (§9.6): an edit
by key is class 3; every other keyed `List` edit, positional ones included, is class 1.

### 8.7 What S1 refuses

The texts, each in `build/bad/inline/` (§5's classes; a limit of the compiler begins *"A limit of
the compiler"*, a language rule never says *"yet"*):

| Refusal | Class | At | Fixture |
|---|---|---|---|
| an `update` computed when the page runs: *"… cannot write each message's arm into the handler of its key: a handler is the arm itself, with no message made … Name a function of the program's modules as `update`, or write a lambda whose body chooses the arm."* | 3 | the record's `update` | `OpaqueUpdate/` |
| an `Html.map` whose function is not a constructor: *"… which key each of those messages reaches cannot be known when the program is built … Map with a constructor … and decide in `update` what the message means."* | 3 | the map's hole | `MapNotCtor/` |
| markup held as a value — in the model, a record, a list — at the hole that shows it and at the markup itself: *"… its elements cannot be numbered when the program is built … Keep in the model the data the markup shows, and write the markup in `view` or in a function `view` calls."* | 3 | each | `MarkupValue/` |
| a `*` key (`write-sets.md` §3.4) of an exact inferred whole write of a model whose type is a record of more than one field — by `update`'s annotation, or else by the record literal `init` makes — without a declared `replace` (`plans/direct-rewrite.md` §6): *"Key `Restore` writes the whole model, a record of several fields, in one value, which hides which of its fields changed … Write the fields the arm changes …, or … a declared `replace` once the language has one"* (*decided 2026-10-17, the owner*; `StarUnannotated/` without the annotation). A `*` of lost precision — a cap cut the key, the pass marked the whole write an approximation, or neither the annotation nor `init` gives the model's type — is a limit of the compiler, class 4, reported at the first approximation in source order, which it quotes and says how many more there are (`StarOpaque/`: `f model`; `StarParameter/`: `g m`; `StarRecord/`: `{ next | count = 0 }`; `StarPrecision/`: the cap and its call); a model of one value (an `Int`, a record of one field) is written exactly and accepted, its pass the groups the write-set pass found for that whole write (*amended 2026-10-18, the owner*: no pass calls every binding of the page, and the lowering asserts it; `SingleValueModel`). A key is named as the program spells it, never `(any)` | 3 / 4 | the record's `update`; the approximation | `StarNotReplace/`, `StarUnannotated/`, `StarOpaque/`, `StarParameter/`, `StarRecord/`, `StarPrecision/` |
| a keyed `For`: *"… does not compile keyed rows — a `For` with `keyed` — yet …"* | 1 | the `For` | `ResearchListWidget/` |
| a key whose writes a cap of the write-set pass cut (`Program.Key.cap`): the depth limit `k` and the rounds of a recursive component until #286's folding replaces them; the leaf, alternative and size caps are lifted in S1 | 4 | the record's `update` | `CapFired/` |
| a message wrapped in a constructor of several fields, a field of which the arm binds: *"… wraps another in a constructor of more than one field, and a handler is handed only the inner message's fields …"* | 4 | the field's pattern | `ArmWideWrapper/` |
| another module's markup shown at more than one place: *"… writes another module's markup as pieces for one place only …"* | 1 | the program's hole | `PieceTwice/` |
| an event of another module's markup whose handler value is not one constructor taking the payload or nothing: *"… wires an event of another module's markup to a handler of the constructor it sends …"* | 4 | the event | `PieceEventArgs/` |
| a statement (`_ = …`) in another module's `view` | 1 | the statement | `PieceStatement/` |
| a `let` of another module's `view` read by several holes (a memo node, S3's) | 4 | the root | `PieceLetTwice/` |
| an event argument or a piece capture the program site cannot write | 4 / 1 | the construct | — |
| a text hole beside an element: *"… writes a text hole as its element's whole text, and this one stands beside an element; wrap the hole and the text around it in an element of their own …"* | 4 | the hole | `TextBesideElement/` |
| an attribute that changes and is not a DOM property `prop` writes | 1 | the element | `AttributeChanges/` |
| an event whose handler value is a message no key can be named for when the program is built: *"… so its message would need a dispatcher …"* | 4 | the element | `MessageValue/` |
| an `if` or `case` in markup that is not an eager `when`: arms that are not one element and `<></>`, or a shown arm that reads what the branch binds | 1 | the hole | `WhenBinds/` |

*Amended 2026-11-23 (§8.2, a branch region):* the last row above keeps its markup values and its
arms of more than one node; an `if` or a `case` whose shown arm reads what the branch binds, or
whose arm calls a helper or has `let`s a hole reads, is a branch region, and `WhenBinds/` is the
page `browser/inline/RegionEmptyArm`. What a region refuses is §8.2's list, in
`RowBranchBeforeText/` (*amended 2026-11-23:* it was `RegionInRow/`, which §9 now compiles),
`RegionSelectorEffect/`, `RegionBeforeText/`, `RegionInEagerArm/`,
`RegionArmStatements/` and `build/bad/prerender/ViewBranch/`. *Amended 2026-11-24 (§8.2, *in a unit
too*):* `RowBranchBeforeText/` builds and is withdrawn, as `RegionBeforeText/` was. *Amended
2026-11-24 (§8.2, *An arm's statements*):* `RegionArmStatements/` builds and is withdrawn.

*Amended 2026-12-10 (§8.2, *A markup value at run time*, #2786):* the row *markup held as a
value* now holds only for markup the `view` reads from its model — a hole whose value is the
model parameter or a path through it — at that hole, with the text *"This markup is held
in the model … Keep in the model the data the markup shows, and write the markup in `view` or in
a function `view` calls."* (`MarkupInModel/`). Markup held in a record, a list or a `Maybe`, and
markup a function returns, is a block. The row *an `if` or `case` in markup that is not an eager
`when`* no longer holds for an arm that is a markup value: the hole is a value hole.

*Amended 2026-11-23 (§8.2, *A class or style list, …*, #2499, #2635):* the row *an attribute
that changes and is not a DOM property* now holds only for a value that is not a `String` or a
number (`AttributeChanges/`, a `readonly` of a `Bool`). The row *an attribute written as raw
HTML, or a class or style list* holds for raw HTML; three rows are added, each class 1, at the
element: a class or style list held as a value (`ClassListValue/`, `StyleListValue/`), a list
whose names repeat, are empty or (a class's) hold whitespace (`ClassListNames/`), and a style
list whose value changes on a page that prerenders (`build/bad/prerender/StyleList/`).
`StringClassList/`, whose list was constant, compiles and is withdrawn.

*Amended 2026-12-11 (§8.2 and §8.3, #2791):* the rows *a class or style list held as a value* and
*a list whose names repeat, are empty or hold whitespace* now hold only on a page that
prerenders, in one row of class 1 at the element (`build/bad/prerender/ClassListValue/`);
`ClassListValue/`, `StyleListValue/` and `ClassListNames/` compile and are withdrawn. The class-1
texts *a constant value of a control* and *an escape attribute* are withdrawn; *a constant value of
a control in another module's markup* (a piece, §8.4) is added, class 1, at the element.

*Amended 2026-12-11 (§8.2, *raw HTML*, #2793):* the row *an attribute written as raw HTML* now
holds only on a page that prerenders, class 1 at the element (`build/bad/prerender/RawHtml/`);
`build/bad/inline/RawHtml/` compiles and is withdrawn into `browser/inline/RawHtml`. An element
written with a `raw` attribute and children is `markup_restructured` (`RawWithChildren/`). Under
Trusted Types, a `raw` attribute, `srcdoc`, a `<script>` and an attribute whose name begins with
`on` are `trusted_types_sink` (§8.2, *templates under Trusted Types*).

*Amended 2026-11-24 (§8.2, *A text hole*, #2650):* the row *a text hole beside an element* is
withdrawn: such an element is compiled, each text a node of its own. Its class-1 rows in its place,
at the element: such an element on a page that prerenders (`TextBesideElement/` moved to
`build/bad/prerender/`), in another module's markup, and a text before markup that is not an
element written in place.

*Amended 2026-10-25 (S2's design pass):* the keyed `For` row above is replaced, from S2, by §9.6's
rows; `ResearchListWidget/` moves to `ListRowsById/` with the class 3 text when S2's refusals land.

*Amended 2026-11-05 (#1176):* the row of an event whose handler value is a message no key can be
named for is withdrawn. Such an event of the program's own markup goes through the dispatcher
(§8.3), and `MessageValue/` is the page `browser/inline/MessageValue`. The row of another module's
event (`PieceEventArgs/`) stays.

*Amended 2026-11-24 (#2063):* the row of an event of another module's markup whose handler value
is not one constructor is withdrawn. Such an event goes through the dispatcher (§8.4, the
amendment of that date), and `PieceEventArgs/` is part of the page `browser/inline/PieceHandler`.
Three rows take its place, each class 4. At the event: a handler value of such an event that reads
a `let` of that module's `view` (`PieceEventLet/`), and such an event in a view helper's call one
of whose arguments is not proved pure and total (`PieceEventHelperArg/`). At the program's hole:
such an event of markup shown under an `Html.map` whose function is not a constructor of one
field (`PieceEventMapArgs/`).

**An arm that reads its message whole** (D-e, `message_read_whole`) is not refused: that key's
handler builds the message value from its fields, in that handler only, and hands it on.

*Amended 2026-11-23 (#2640, part of #966): a key whose path passes a wide constructor, a record or
a tuple takes the message.* The fields of a key's leaf constructor make the message again only
through constructors of one field each: `Progressed#1 · Sending` hands its handler `Sending`'s
record, and `Progressed`'s first field, the tracker's name, is not among them. So such an arm,
which reads that field or the message whole, was a limit of the compiler, class 4, at the read
(13 `browser/tea` pages stopped there: `HttpTrack`, `ListenerOrder`, `SyncCommandOrder`, …). Now
a key whose path, from the message's root to the place its last step splits, passes a constructor
of more than one field (or of none), a record field or a tuple component **takes the message
itself** (`Program.Key.message`, interface 1.35; its `fields` is one), decided when the program
is built from the key's steps alone (`Emit.keyTakesMessage`):

- **Every sender hands it the message.** The dispatcher hands it the message it reads the tags
  of (`programDispatch`), and an event whose handler value is constructors applied
  (`onClick={Got "a" 1 (Ok 10)}`) hands it the value they make (`programMessageFields`), where
  it would hand the leaf's fields. A subscription's tagger never reaches such a key directly: a
  key that splits a tagger's payload is §3's class-4 limit, or reaches its key through the
  dispatcher. An index of a list edit read from the message (`IndexRecipe.message`) is not
  evaluated for such a key, so the edit visits every row, as for any index the handler cannot
  read.
- **The arm reads each part from it.** The arm is still `update`'s body written in place, its
  `case`s taking the branches the key's steps name (§8.4, *Arms*); a local that holds a part of
  the message, the leaf's fields, and a part read whole are reads of the message along the key's
  path (`dispatchSubject`). Nothing is rebuilt, so no field can be lost or swapped.
- **Pay for what you use.** A key whose path passes only constructors of one field keeps its
  leaf's fields, so every page that built before builds to the same bytes. A key that takes the
  message costs its senders the message they make, and its arm one property read per step.

What stays refused: a `update` that splits one message at two places side by side (§8.4), and a
`*` key (§5): `browser/tea/ConcurrentJobs` and `UrlAddress`, whose `update` is a lambda that
matches its parameter, stop at the `*` refusal now. Pages: `browser/inline/MessageWhole` (a wide
constructor, three levels, a record, a tuple, a default step, a command's message and one the
model holds; its transcript is `browser-tea`'s but for an empty text node),
`MessageRecordClosure` and `MessageDeepRecordClosure` (a closure in the arm reads a field of a
part of the message the arm never binds: the eager read hoisted to the closure's creation,
`ownership-checker.md` §31.6, is a read of the message too, `hoistValue`), and ten of the eleven
`browser/tea` pages it compiles, `SyncCommandOrder` and `NavigatePush` with the order differences
their headers name. `ListenerOrder` builds, and its page is not copied: it pins `browser-tea`'s
queueing of a listener's value, and its `flush` step needs a runtime export this platform does
not have. `ArmWideWrapper` builds and moved from `build/bad/inline/` to `browser/inline/`.

*Amended 2026-12-10 (§8.4, *components*, #2788):* the rows *another module's markup shown at more than one
place* (`PieceTwice/`) and *a component in a `For` row* (`RowComponent/`) are withdrawn, and so
are the class-1 refusals of a `For`, markup held as a value, or a component in another module's
markup (`ForInPiece/`, `PieceInPiece/`) and the class-4 refusal of an argument that is neither a
path of the model nor a constant (`RootComputedArg/`): each such root is a component (§8.4, the
amendment of this date). A new class-1 row, at the `For`: a `For` in a row of a `For` in markup held
as a value (`ForNestedInComponent/`).

*Amended 2026-12-10 (#2792, slice A7 of `plans/966-port.md`): two more limits lifted, one
refusal reordered.*

- **A model of one value, known without `update`'s annotation.** A `*` key of a model whose type
  the pass could not read was a limit of the compiler, class 4, even where the model is one
  value. The pass now reads the model's type from `update`'s annotation, else from `view`'s (its
  one parameter), else from what `init` makes: a record literal of every field, a literal, a
  constructor, a list — literal or computed — or, after `init`'s `let`s, a call of a `Basics`
  function whose annotation answers `number` (`a + b`, `negate n`, `max a b`), read from the
  source as the annotations are (`Writes.viewModelFields`, `initNumber`). A model that is not a
  record of several fields is one value, written whole and exactly (`single_value`): its pass is
  the groups the write-set pass found for the whole write. `browser/tea/ConcurrentJobs` (`init`
  makes the model with `+`) and `UrlAddress` (`view : List String → Html Msg`) move with their
  transcripts. A record model whose type nothing gives keeps the class-4 text.
- **An `update` whose first parameter is a pattern** — `update = λ(Got v) _ → show v` — for a key
  whose message its leaf's fields make again: the leaf constructor applied to them, inside the
  constructors of one field its path passes (`Lower.rebuiltMessage`). The handler makes that
  message and binds it to the pattern; the arm is `update`'s body, its `case`s decided at run time.
  One whose path passes a record, a tuple, a constructor of other than one field or a default
  step, or whose steps lie side by side, stays refused, class 4. Page: `browser/dom/TargetCheckedNoChecked`,
  copied with `Browser.program` written `Tea.sandbox`.
- **An `update` computed when the page runs** is refused by its class-3 text before the pass's
  answer for any command is read: the pass cannot read the command of an `update` it cannot see,
  and the class-4 text *"could not read this command"* named the wrong cause
  (`browser/tea/OpaquePageKeys`, whose `update` is `forwardUpdate update`).
- **Markup in the model** (#2870, the owner's decision of 2026-12-10): the row *markup held as a
  value*, as amended 2026-12-10 to markup the `view` reads from its model, is withdrawn (§8.2, *A
  markup value at run time*, the amendment of this date). `MarkupInModel/` builds and is a page.

*Amended 2026-12-11 (slice A11 of `plans/966-port.md`): the limits A7 left.*

- **Steps side by side** compile (§8.4, the amendment of this date): the sentence *"What stays
  refused: a `update` that splits one message at two places side by side"* above no longer
  holds for a key that takes the message, which every such key is.
- **A `let` of a branch's `view` whose effect is `Debug`'s** compiles (§8.2, *A branch region*,
  the amendment of this date); one with another effect, or a pattern with any, is refused with
  the class-1 text at the `let` (`BranchViewLetEffect/`).
- **A function the message carries, applied to the model** (#2886): the write-set pass follows
  it to every function the program puts in that field (`write-sets.md` §4.2, amended
  2026-12-11), so the key's write set is exact where each of those functions' is. The `*` row's
  `StarOpaque/` (`Run f → f model`) builds and is withdrawn into the page `browser/inline/StarOpaque`;
  a function the pass cannot list keeps the class-4 text: `StarParameter/`, whose
  message now carries `twice bump`, a call, which its `apply g m` applies.
  No pass calls every binding of the page (§8.3, amended 2026-10-18): the
  decision this issue offered the owner instead is not needed.
- **A whole write by a `foreign` function is the language rule, class 3** (#2917). The `*` row's
  *"a `*` of lost precision … an opaque call's result"* named every call the pass could not see
  into a limit of the compiler, to be closed. A call of a `foreign` value is not one: no analysis
  of the compiler reads a `foreign`'s JavaScript, so a key whose arm writes the whole model, a
  record of several fields, as a `foreign`'s result — `update = λ_ model → Mutate.attributes
  model` — hides which fields changed for good, which is what the class-3 rule of 2026-10-17
  forbids, and no slice could close it. It is reported at the call with the class-3 text, as a
  `*` key that is no declared `replace` is: *"Key `Change` writes the whole model, a record of
  several fields, with `Mutate.attributes model`, the result of a `foreign` function, which no
  analysis of the compiler sees into … Write the fields the arm changes, as a record update of the
  model"* (`StarForeign/`; `Program.Key.Lost.kind` `foreign`, interface 1.49, master's 1.45). A model of one value
  written by a `foreign` stays accepted, as any whole write of one is, and a `foreign` result
  written to one field is a write of that field. `browser/dom/InPlaceAttributes`, whose test
  platform's `foreign` edits both lists of the model in place and returns it, is retired with this
  section; its claim — the classes and style properties a list held in place removes come from
  the last write — is pinned by `browser/inline/InPlaceAttributesFields`, whose `update` writes each
  field with its own `foreign` call, with that page's transcript.

### 8.8 Release

What a golden shows, stated once: the runtime functions of §8.2 ship only when used; a piece used
once is fused into its one use by single-use inlining, which needs its arguments to be names; a
`case` on literals whose arms are expressions — an enum cycle — is a chain of conditionals; no
message object, `switch` on a key or context chain survives.

### 8.9 Golden bytes against their targets

*Added 2026-10-18, the review of S1's first pull request.* A golden is the compiler's actual
output, and S1's red goldens held the hand-written target; the gap is recorded here, not hidden.
Brotli 11, measured by editing the actual output into each target form one at a time (`plans/` has
no tool for it; the numbers are each edit's own delta against the actual file).

| Golden | Target | Actual |
|---|---|---|
| `CounterLocal` | 510 | 523 |
| `FormLocal`, the program as S1's first commit wrote it (no code or locked field) | 812 | 939 |
| `FormLocal`, as the corpus holds it (two more inputs) | — | 1 002 |
| `PushAndTimer` (S0's pinned bar) | ≤ 589 | 583 |
| `ResearchS2` (pending), its target with core's `Maybe` (the owner, 2026-10-18) | 1 004 | — |

What accounts for the gap, per item:

| Item | `CounterLocal` | `FormLocal` | Kind |
|---|---|---|---|
| `Maybe` boxed as `{$:0,a:…}` / `{$:1,a:null}` (core's representation, kept: the owner, 2026-10-17); tea-inline has no `Maybe` | — | 18 | **a language cost**, like a record spread |
| — the same, in `ResearchS2`'s target: 1 004 against 981 with `null` for `Nothing` (`plans/inline-s1/n1s2-spread.js`, whose `Maybe` is `null`) | — | — | 23, a language cost |
| the enum cycle as a `switch` in a labelled block (`EnumCycle`, pending) | — | 16 | owed by S1 |
| `when`'s anchor through an `=== undefined` branch, where the target has `a.$a ||= new Text` | — | 18 | beni has no `\|\|=`: a finding about the language |
| `prop`'s and `on`'s defaults as `c === undefined ? … : c`, where the target has default parameters | 6 | 17 | beni has no default parameters: a finding about the language |
| `prop`'s constant key read through a binding, `a[c]`, not `a.disabled` | 8 | — | optimiser |
| one read of a field per hole, `let b=f.a,c=f.a`, not one per field | 10 | 3 | optimiser (common reads in one declaration list) |
| S0's `send` alias, `f=e` | 3 | 2 | optimiser |
| the rest: arms through a `before` binding and a spread, a payload alias, the input's `Maybe`-shaped arm, a top-level name each, renaming | — | ≈ 49 | mixed |

The reviewer's other items were measured and declined: a payload alias dropped (`c=b`) moved
`FormLocal` from 1 002 to 1 004, and `!x` for `x ? 0 : 1` costs 13 in this file. A handler whose
key writes nothing still reads its payload: the extractor is `foreign impure`, and only an
interface fact that the key never reads its field would let the lowering skip it.

## 9. Keyed rows (S2)

*Added 2026-10-25, the design pass of slice S2 (#298). **Specified, not built.** It holds what S2's
goldens cannot show: the target output, priced; which facts the lowering takes; how a write of a
`Dict` becomes a row edit; and what S2 refuses. It rests on the owner's decisions of 2026-10-17
(`plans/direct-rewrite.md` §9, D2 and D4: **`Dict` is the keyed collection**, ordered by insertion,
`Int` or `String` keys; no idiom recogniser) and on the root closures of §8.4 (amended 2026-10-22,
built 2026-10-23). Its four questions (§9.10) were decided by the owner on 2026-10-25, each as recommended: `For` over
a `Dict`, `Dict.keyAt`, the index from key to entry pair, and how the bar is read.*

*Amended 2026-11-23 (the owner, #298): **the simple form lands first.*** `For` is built on
`browser-inline` now, before the ownership checker is enforced, so that `browser-tea` can retire (#966).
The simple form is S2c's row unit with none of S2d's edits:

- **What it compiles.** A `For` over a `List`, keyed by a key function, by position
  (`keyed={False}`) or by reference (over simple items only, `language.md` §11.9), whose row function is a lambda whose body is one element
  written in place (after any `let`s). The `For` is the only child of its parent element, or the
  children after it are plain elements, the first of which its rows stand before; text or
  elements may come before it. Its `each` may be any expression: a model path or a list `view`
  derives (`List.filter …`), since the rows are made to agree with whatever the list is. A `For`
  may stand in a row: its rows are synced by its own row's `set`. In a row, an element may mix
  elements and text holes — each text a node of its own, made with the row, as `browser-tea` keeps
  them — and an attribute of a `String` or a number that is no DOM property (`id`, `title`) is
  written with `setAttribute` when it differs; outside rows both stay §8.7's limits.
- **What it does.** The `For` is one binding of its root, whose read set is everything the `For`
  reads — its list, its key function, and what its rows read, the selector included
  (`programHole` of the `For`, the write-set pass's edge). The first pass builds a row per item
  from the row's template; after any key whose writes reach that read set, `forRows` (`Inline.beni`)
  makes the rows agree with the list: each item takes the row of its key, rows that share a key
  matched by rank (`language.md` §11.9), new keys get new rows, rows of keys that left are
  removed, and only the rows outside a longest increasing subsequence of their old places move.
  **Every row's `set` runs**, kept or new, in list order: no row is skipped because its item is the
  same object (§9.4, *Identity*; rule 8 of `CLAUDE.md`), and `text` and `prop` write only what
  differs. The rows are put in place from the last to the first, each before the row after it, so
  the first render inserts its rows in reverse order rather than appending them in order: the same
  page, and never `browser-tea`'s move order (`plans/direct-rewrite.md` §8). When the page's
  focus is in a kept row, the old places that cannot stay in order beside it are left out of the
  subsequence, so that row is not moved and keeps its focus, which a move takes (`language.md`
  §11.9: a row keeps its focus wherever it moved). A `For`'s rows are synced before its parent's
  own attributes are written, and a control whose value changes (a `select`) and the `For` that is
  its only child are one binding of both their read sets, the rows first, so its `value` chooses
  among the options its rows make whichever write reaches either (`browser/inline/ForSelectValue`).
  Keyed by reference, an item an arm wrote in place is the same object, so its row is kept: the
  table of `language.md` §11.9 (*the very same item value is in both lists*), where `browser-tea`
  made a new row.
  *Amended 2026-11-27 (#2729, #2504): the sentence above is withdrawn.* To match rows by
  reference, `forRows` keeps each item from one pass to the next and compares it by identity,
  which `boundary.md` §9.4.8 allows only for a value that holds no record and no list: a record
  an arm wrote in place is the same object where the copying build makes another, so the two
  builds print different pages. No write set can stand in for it, since the rows are matched by
  which item is which, and a filter or a sort keeps the items of the copying build. So `forRows`
  keys a row by its item (`key` null) only over a `String`, a number, a `Char`, a `Bool` or an
  `Order` (`For.item_is_primitive`), whose identity is its value. **A `For` keyed by reference
  over any other item type is class 1**, refused at the `For` with a key function
  (`keyed={.id}`) or position (`keyed={False}`) to write instead (`build/bad/inline/ForByReferenceRecord/`).
  The permanent answer is the owner's (#2504: a refusal, a warning with another behaviour, or keys
  by value); no page of the corpus keys such a `For` by reference. The test is stricter than
  §9.4.8: it also refuses an item type that holds no record and no list but is not primitive-`eq`
  (a tuple of numbers, a type of constructors with no fields), which the `Show` keeps through
  `Tree.identitySafe`; the interface has no such fact for a `For`'s item yet.
  *Amended 2026-12-03 (#2504, #2732): the class-1 refusal above is withdrawn; the checker refuses
  first.* Keyed by reference — which `language.md` §11.9 allows over simple items only (a record,
  list or other item is `unkeyed_for` or `for_keyed_by_reference`) — an item is a string, a
  number, a character, a boolean or an order, which an arm cannot write in place, so the identity
  is the value and `browser-tea` agrees. For any other item the page says a key or a position.
  `forRows` asserts that a `For` keyed by reference has primitive items, and
  `build/bad/inline/ForByReferenceRecord/` pins the checker's error for the page the refusal
  named.
- **Row events.** A row's event goes through the program's dispatcher (§8.3, amended
  2026-11-05): the row's `set` evaluates the event's handler value with the row's values, as a
  binding evaluates any value (§8.2, #466), and the listener hands the dispatcher that message —
  applied to the payload its extractor reads, for an event with one. So a row's handler has the
  row's key and item in scope as the view wrote them. A control in a row is written back by every
  key (§8.3, *Controlled inputs*).
- **What it refuses**, each class 1 (§5), in `build/bad/inline/` and `build/bad/prerender/`: a
  `fallback` (`ForFallback/`); a `For` followed by text, a hole or another `For`
  (`ForBeforeText/`); a `For` beside other children of a control whose value changes, whose value
  would be written before its rows (`ForBesideControl/`), or deeper inside such a control, as
  in an `optgroup` (`ForInControl/`); a row function that is not a lambda
  whose body is one element (`ForRowFunction/`, `ForRowFragment/`); inside a row, a hole of
  markup that is not a branch (`RowMarkupHole/`), a component (`RowComponent/`) and a `Show`;
  a `For` in another module's markup (`ForInPiece/`); and a `For` in a prerendered page, which has
  no string form of its rows yet (`ForPrerendered/`). §9.6's other rows — a keyed `List` refused, a `For` over
  anything but a model path, a row that reads a global — are S2d's, whose edits need them, and
  the simple form does not apply them. *Amended 2026-11-24 (§8.2, *What follows a `For`, a region
  or a `Show`*):* a `For` of the page followed by text, a hole or another `For` stands before an
  empty comment of its own and is compiled; `ForBeforeText/` is withdrawn. In a row it stays
  refused. *Amended 2026-11-24 (§8.2, *in a unit too*):* in a row too.
- **A `fallback`** (*amended 2026-11-24, #2637, #966*; `language.md` §11.9: shown when the list
  is empty). A `For` of the page with a `fallback` shows it in a branch region of its own (§8.2, *A
  branch region*), made at the mount where the rows stand — before the element after the `For`,
  before its comment, or at its element's end — so the rows and the fallback, which are never
  shown together, share one place. The fallback is planned as a `Show`'s is (§8.2, *A `Show`*):
  one element written in place, a unit with its holes and events; `Html.text e`, a text node; or
  `<></>`, nothing; any other markup is a limit of the compiler (class 1, at the `For`). It is
  written by the `For`'s one binding entry, whose read set the write-set pass already gives the
  fallback's reads (`programHole` of the `For`): after `forRows`, while the list's `length` is
  0, the entry evaluates the fallback's values and the runtime's `armShown` shows it; otherwise
  `armShown` removes it and nothing of it is evaluated. That is when `browser-tea` evaluates one written
  in place — a fallback is a kind of its own there, patched only while it is shown — and it is
  #459's rule for an arm: a `Debug.todo` or a `Debug.log` in the fallback runs only while it is
  shown. *Corrected 2026-11-24 (#2662):* a `Show`'s fallback is now evaluated the same way
  (§8.2), and `language.md` §6 and §11.18 say so for both; an `Html.text e` fallback, which
  `browser-tea`'s `view` builds at every render, is evaluated there at every render, a listed
  difference (`browser/inline/FallbackShownOnly`). A `let` of the `view`
  that only the fallback's markup reads is bound by the entry as any `let` its values read is
  (`Context.valueReadsLet` reads into markup written in place; before, such a `let` of a `Show`'s
  fallback was never bound). Every `set` of the shown fallback runs (rule 8). The
  interface asks `programShowFallback`, `programShowFallbackIsText` and `programShowFallbackText`
  of a `For` as of a `Show` (version 1.37). What stays refused: a `fallback` on a `For` in a row or
  an arm (`ForFallbackInRow/`, class 1). `ForFallback/` builds and is the page
  `browser/inline/ForFallback`. *Amended 2026-11-24 (#2637):* a `fallback` on a `For` in a row, in
  a region's arm or in a `Show`'s body is compiled, below; `ForFallbackInRow/` is withdrawn.
- **A branch in a row** (*amended 2026-11-23, #2625, #966*). An `html` hole of a row whose value
  is an `if` or a `case` — or a call of a view helper whose body is one (§8.4, amended
  2026-11-23) — is a branch region of the row, as one in a region's arm is (§8.2, *A branch
  region*, *A branch in an arm*): each arm a unit of its own, the region's state the row's
  `g<slot>`, made with the row and gone with it. The row's `set` evaluates the values its own
  writes read (`cx.rowValuesOf`: not the branch's value, which is markup), then chooses the arm
  (`programBranchChoose`, inside the helper's call for a helper, its arguments values of the row)
  and prepares it with the row's values bound, before any of the row is written; then each write,
  and `armShown` for the region. So the branch is chosen at every `set` — every write of what the
  `For` reads — and its arm made afresh only when the arm changes. Every other limit of a
  region's (an arm of more than one node, a choice that may have an effect, a region followed
  by text) stays class 1 (`build/bad/inline/Region*/`,
  `RowBranchBeforeText/`, compiled since 2026-11-24, §8.2, *in a unit too*); a row whose top is a branch is compiled since 2026-11-24 (below). Pages `browser/inline/RowBranchCase`, and `browser/tea/RowBranch`
  copied beside it; `browser/tea/TodoMVC` now passes its rows and stops at a text hole beside an
  element (§8.7).
- **A row whose top is a branch** (*amended 2026-11-24, #2637, #966*). A row function that is a
  lambda whose body, past its `let`s, is an `if` or a `case` (`EmptyMarkup`'s `λn → if … then
  <></> else <li>…</li>`) is a row whose node is the arm it shows: each arm one element written in
  place, a call of a view helper of one element (`Arm.What.call`), or `<></>`, planned as a
  region's arms are (§8.2, *A branch region*), its own branches regions of the arm. The
  interface asks `programBranch` and the `programBranch*` calls of the `For` itself (version
  1.38): `Lower` gives the lambda's body as the branch, lowered where the row's parameters are
  bound. A row is made by the runtime's `emptyRow` — its node an empty comment — and its `set`
  binds the item and the position (`cx.rowValuesOf`, no value of its own), chooses the arm with
  them (`programBranchChoose`), prepares it, and hands `rowArm(row, k, make, set)` the arm's
  number, `make` and `set`: when the arm is not the one the row shows, `make` gives the new arm's
  row (none for `<></>`: another empty comment, the node `browser-tea` keeps for empty markup),
  its node takes the place of the old one in the page with `replaceWith`, which does nothing to a
  row not yet placed, and becomes the row's `n`, which `forRows` moves, focuses and removes. Then
  `set` runs, kept arm or new (rule 8). So the rows of `<></>` move with the others and go with
  them, as on `browser-tea`, and the transcripts agree (`browser/inline/RowTopBranch`). What stays
  refused (class 1, at the `For`): an arm of more than one node or of a value (`not_when`,
  `build/bad/inline/RowTopBranchFragment/`), an arm with `let`s no hole reads (*amended 2026-11-24:*
  compiled, §8.2, *An arm's statements*), a choice that may
  have an effect, a row whose body is a call of a helper whose body is the branch, and a named row
  function (`ForRowFunction/`). Pages `browser/tea/EmptyMarkup` and `WholeFor` build and are
  copied to `browser/inline/`, each with its listed differences of nodes. *Amended 2026-11-24:* a
  named row function is compiled, below.
- **A named row function** (*amended 2026-11-24, #2637, #966*). A row function that is a
  function of the program's module (`{row}`, `Row.kind` `function`), not calling itself and
  under no `Html.map`, whose body, past `let`s its holes read, is one element written in
  place, or an `if` or a `case` whose arms are what *A row whose top is a branch* takes, is
  compiled as the lambda `λx → row x` (or `λx i → row x i`) would be: the row's `set` enters
  the call of the function with the item and the position bound to its parameters, as a view
  helper's call is entered (§8.4), and evaluates the values of its body's root, or chooses the
  branch's arm, with them. The interface asks `programCallee`, `programInlineEnter` and
  `programInlineLeave` of the `For` (version 1.39), and a `Show`'s body is the same (§8.2). The
  write-set pass applies the row function on the path the `For` stands on, so the call adds no
  step to the call path, as a `let`'s root does not (`Chain.nested`). What stays refused (class
  1, at the `For`): a local function, which `Lower` cannot see into (`ForRowFunction/`, now a
  `let`-bound lambda); another module's function (`ForRowOtherModule/`, with another module's
  markup in a row below); a function that calls itself, one under `Html.map`, and one whose body
  has `let`s no hole reads — which, conservatively, counts some `let`s read only by events or
  rows inside its arms (`Chain.statements`). The body's `let`s are bound once, where the call
  is entered, for every value its unit reads, its branch regions' arms and its `For`s'
  fallbacks included (`Page.namedLets`; the review of this slice found a `let` read only inside
  an arm, or only by a fallback, unbound: a `ReferenceError` in development, a wrong text in
  release). Pages `browser/inline/NamedRows` (checked against `browser-tea` for
  the same source) and `browser/tea/ApiItems` copied beside it. *Amended 2026-12-28 (#2637):*
  in markup held as a value (§8.2, *Markup built from data*), a named row function is not
  entered: the row is a value row, below.
- **A row whose node is a value** (*amended 2026-12-10, #2786, #2637, #966*; §8.2, *A markup
  value at run time*). A `For` whose row function's result is markup the walk cannot write in
  place — a lambda whose body is a call or a branch with an arm that is a markup value; a named
  function that is another module's, calls itself, is under `Html.map`, has `let`s no hole reads
  or returns such markup — has a **value row**: made as an empty comment (`emptyRow`), and its
  `set` evaluates the row function's result with the item and the position — a lambda's with the
  row's values (`rowValues`), a named function applied to them — and shows that block as the
  row's node (`rowValue`): written into the row's instance when the kinds agree, else a new
  instance in the old node's place. `forRows` moves and removes the row's node as any row's; the
  key is the `For`'s. A value row's events go through the dispatcher and its controls are written
  back by every key, as a value hole's. `ForRowOtherModule/` builds and is withdrawn; pages
  `browser/inline/TemplateMappedRows`, `TemplateRowChoices`, `TemplatePrimitiveRows`.
- **A `fallback` in a row** (*amended 2026-11-24, #2637, #966*). A `For` in a row, in a region's
  arm or in a `Show`'s body may have a `fallback`, planned as the page's is: a region of the unit
  whose state `make` keeps as the row's `g<slot>`, made where the rows stand, and shown by the
  unit's `set` after `forRows` while the list's `length` is 0, its values evaluated only then
  (#459). The unit then evaluates only the values its writes read (`cx.rowValuesOf`), as a row
  with a branch region does, since the fallback is markup, no value; a `view` `let` the fallback
  reads is bound as one a region reads is. Since every row's `set` runs at each write of what the
  `For` reads, a `Debug.log` in a row's shown fallback logs again when another row changes, where
  `browser-tea` skips a row whose item is the same object: a difference of when, listed in
  `browser/inline/RowFallback`, whose pages agree with `browser-tea`'s. A fallback of more than one
  element stays class 1, as the page's.
- **A row of several nodes** (*amended 2026-12-10, #2790, #966; slice A5*). A row function whose
  result is a fragment of several nodes (`λs → <><dt>{s}</dt><dd>{s}</dd></>`), an arm of a row
  whose top is a branch that is one, and a value row whose block is one, are compiled: the row is
  a range of sibling nodes from its first top-level node to its last (§8.2, *A unit of several
  nodes*), which `forRows` makes, moves and removes as one row. A `For` at the top level of a
  unit of several nodes — a row, an arm, a block such as a component's markup — stands before the
  node after it or before a comment of its own, and its rows' parent is read from that node.
  Elm's model is `Html.Keyed.node`, one keyed node per child; `browser-tea` and Solid move a
  row's nodes together, and so does this lowering. `build/bad/inline/ForRowFragment/` builds and
  is withdrawn; pages `browser/inline/MultiNodeKeyedSequence`, `MultiNodeKeyedSwap`. *And a hole
  of markup in a row:* a hole of a row, an arm or a block whose value is markup computed at run
  time — `{Html.text i.label}`, or a branch with an arm that is such markup, `{if i.done then
  Html.text "done" else <b>open</b>}` — which A1 left refused in a unit (the lowering read it as a
  branch and refused its arm), is a value hole of the unit, as at the page's own hole (§8.2, *A
  markup value at run time*); `build/bad/inline/RowMarkupHole/` builds and is withdrawn.
- **Another module's markup in a row** stays refused (`build/bad/inline/ForRowOtherModule/`,
  `browser/tea/TemplateMappedRows`, `TemplateRowChoices`): a piece (§8.4) is lifted with its
  binding functions taking `E` and the facts of one call path, and a row has no path of its own
  per item; it needs the piece's bindings to take the row's item as a root of their own, a slice
  of its own.
- **`Dict`.** A `For` over a `Dict` waits for S2b (§9.9): the checker refuses it today (its `each`
  must be a `List a`), and `core/Dict` is still ordered by key, not by insertion, until #961.
- **Dependencies.** The simple form edits no list in place and reads none by identity, so S2c's
  dependency on O5 (§9.9) is lifted for it. S2d's edits from the tag and at the write, and S2e's
  measurement, come after enforcement, as §9.9 says. The simple form makes no claim of parity with
  Solid: every write of what a `For` reads runs every row's `set`.

### 9.1 What S2 compiles

A `For` whose `each` is a **model path of type `Dict k v`** that a root holds (§8.4's `held`,
`through` or `cell` argument), whose row function is a lambda whose body is **one element**, and
which is the **only child** of its parent element. Its rows keep their DOM node for the life of
their key: across every insert, remove, update, swap, sort, filter and replacement of the
dictionary, which is `For`'s keying by key (`language.md` §11.9) with the dictionary's own key.

*Decided 2026-10-25 (the owner, §9.10 question 1):* `For`'s `each` accepts a `Dict k v` as well as a `List a`. Its
row function is then `k, v → Html msg`: the row's key and its value. `keyed` is refused on a
dictionary (`invalid_keyed`, *"a `Dict`'s rows are keyed by its keys"*), because the key is
already the dictionary's, and two equal keys cannot occur. `fallback` keeps its meaning.
`browser-tea` renders it as it renders a `List` keyed by the key, from the dictionary's
entries in order, so one source builds on both platforms and `browser-tea` stays the oracle. `language.md` §11.9
records it (amended 2026-10-25); S2b (§9.9) builds the type rule, and until then a `For` over a
`Dict` does not type-check.

```text
<tbody>
    <For each={model.rows}>
        {λid row →
            <tr data-key={String.fromInt id} data-role="row"
                class={if model.selected == Just id then "danger" else ""}>
                <td>{id}</td>
                <td><a data-role="select" onClick={Select id}>{row.label}</a></td>
                <td><a data-role="remove" onClick={Remove id}><span aria-hidden="true">{"×"}</span></a></td>
                <td />
            </tr>
        }
    </For>
</tbody>
```

### 9.2 The output

The target was written by hand and run, not estimated. It is tea-inline's own output for
big-table and unique-components, changed one decision at a time into the shape below by a copy of
tea-inline's emitters with switches (`plans/inline-s2/`, which says how to rebuild every number).
Every variant passes the research project's script check, its same-task pass included, at size 16,
seeds 1–3 (`./rr check`'s method, run from the scratch builds against the research harness). The
JavaScript below is the readable form of what release prints; names are the renamer's.

**A row template per `For`, parsed once.** The row function's element is one HTML string, its
constant attributes and texts baked and its optional end tags left out by §8.2's rules, parsed once
into a template node: `tpl("<tr data-role=row><td><td><a data-role=select></a><td>…")`. A row's
elements are `E[n]`, its descendants in document order (`tr.querySelectorAll("*")`), or a child
path when the row's code refers to one element (§8.2, amended 2026-10-17).

**The row builder returns `[node, set]`.** It clones the template, writes what reads only the
key once (`data-key`, a `{id}` hole), wires the row's events, and returns the row's node and its
`set`, one function that writes every hole of the row from the row's value, each write guarded by
its compare (`text`, `prop`). A row's holes are not grouped by field: a write to a row's value runs
its `set` whole, bounded by the row's holes, never by the rows or by N. tea-inline does the same,
for the reason it gives: a closure per cell per row costs an allocation per cell on every create.

```js
const L = list(E[6], () => t.rows, (k, item) => {
  const tr = row.cloneNode(true), E = tr.querySelectorAll("*");
  tr.setAttribute("data-key", k);
  E[0].textContent = k;
  on(E[2], () => {                                  // Select id: the arm, k in scope
    if (!member(t.rows, k)) return;
    const o = t.selected;
    t.selected = just(k);
    at(L, o.a); at(L, k);                           // the selector: the old and the new row
  });
  on(E[4], () => {                                  // Remove id
    const o = t.selected;
    remove(t.rows, k); at(L, k);                    // the edit follows the write
    if (t.selected.a === k) t.selected = nothing;
    at(L, o.a); at(L, t.selected.a);
  });
  return [tr, (v) => { item = v; text(E[2], item.label); prop(tr, t.selected.a === k ? "danger" : "", "className"); }];
});
```

**The row's own controls carry their arm with the row's key in scope.** A row event whose
message's fields are the row's key (`Remove id`) or values its `set` keeps (`Edit row.text`, a
field of the value the row was last painted with, §8.2's handler binding of 2026-10-19) is the
key's handler written in the row builder, as §8.4's moved handlers are written in their root. A
row's handler finds its item **by its key in the model** — `Dict.update model.rows id …`, the
arm's own code — never by the row's copy, so a click on a row that a push removed in the same
task changes nothing: the dictionary has no entry, and every `Dict` write of an absent key is a
no-op the source already says.

**The list** is one runtime value per `For`: its parent, a reader of its dictionary (the root's
holder, so a replaced dictionary is read afresh), the builder, and the rows in the dictionary's
order. The edits are runtime functions of `Inline.beni`, each shipped only when a page calls it
(§8.4, *the runtime a page ships*):

| Function | What it does | When the lowering calls it |
|---|---|---|
| `at(L, k)` | makes `k`'s row agree with the dictionary: drops it if `k` is absent, runs its `set` if present, builds and appends it if new (a new key is the last entry); it never moves a row, so a write that may move a key is `sync`'s | after an `insert`, `remove` or `update` of `k`, and for the selector's two keys |
| `swap(L, a, b)` | exchanges the rows and nodes of `a` and `b` | after `Dict.swap d a b` |
| `sync(L, all)` | reconciles every row with the dictionary: rows reused by key, rows of keys that left removed, the rest put in order by the longest increasing subsequence of their old places; a fresh dictionary with no key in common empties the parent in one call; `all` runs every reused row's `set`, and without it no reused row's `set` runs, since the write set says no kept key's value changed; a row is never compared with a value it kept (§9.4, *Identity*) | after a write the lowering cannot follow key by key (§9.4), and, with `all`, for a load that replaces the dictionary |

**The key → row lookup.** The dictionary's index maps a key to its entry pair (`backend.md` §4,
amended 2026-10-25: the owner's decision of §9.10 question 3), so a position is not free, and the
list keeps a `Map` from key to row, which `at`, `swap` and `sync` update as they change the rows.
(With the earlier index from key to position, rows parallel to the entries needed no map; that
variant is measured in §9.7 for the record.) The map is not "built lazily", as the plan said: a map
rebuilt after each change to the set of rows costs O(n) at the next lookup, and an append in a
loop makes that O(n²); measured, the lazy map was also 22 B larger than parallel rows.

**One reconciler, LIS-based, shipped only when a page needs it.** `sync` ships when some key's
write is one of §9.4's whole-dictionary tags or a pushed state replaces a dictionary; a page whose
rows only gain, lose and change one key at a time ships `at` alone. The first render appends one row
per entry, in order, as `at` appends a new key. Never `browser-tea`'s move order (§6, `plans/direct-rewrite.md` §8). Measured: +96 B
brotli fixed against tea-inline's single forward pass, nothing per table.

### 9.3 What the lowering takes

§8.1's table, extended. As before, the lowering re-derives none of it.

| Fact | Analysis | Interface |
|---|---|---|
| each `For` site: its root, its dictionary path, its row function's holes with their anchored reads and bound prefix, its selector | the write-set pass's view walk (`write-sets.md`, amended 2026-10-09 and 2026-10-25: a row's value root ε_row based at `p{*}`), the selector rule of `language.md` §11.9 (amended 2026-09-30) | a new `programFor`, a versioned markup interface extension |
| for each key and `For`: the **residual** `Dict` tag at the path — the join and sequence of the writes made by call sites the lowering does not write — its index symbols, and the writes below `p{…}` beside it | the write-set pass's `Dict` rows (`write-sets.md`, amended 2026-10-25), per call site, so the writes edited at the write are left out | `programCalls`, extended with the residual tag |
| which `Dict` primitive calls of a key's arm write a `For`'s dictionary, and where each is lowered | the write-set pass's abstract value of the call's first argument (`Same(p)`, `p` the `For`'s path) | per call instruction, in the root plan |
| whether a row's read of a value outside the row is the selector | the same view walk: a read whose bound prefix does not reach `p{*}` | `programFor` |

### 9.4 From a `Dict` write to a row edit

**Edits at the write.** A call of `Dict.insert`, `remove`, `update`, `swap` or `insertAt` whose
dictionary is a `For`'s (§9.3) and that the lowering writes itself — in the handler, in an arm
piece, in a function of the root's own module that the key's arm calls, or in a callback lambda
written there (a `List.foldl` over keys) — is followed at once by its row edit: `at(L, κ)` for the
first three, `swap(L, a, b)` for `swap`, `sync(L, false)` and then `at(L, κ)` for `insertAt`, κ being the call's own key
argument, bound where the call evaluates it. Such a function takes the root's list as one more
parameter, as an arm piece takes its slice, and the root plan names which lists each function is
handed; one that is also called where no list is in hand is written a second time for the root,
`<Module>$<declaration>$rows$<n>`, numbered as §8.4's pieces are. A key that stays the
program's (§8.4, *Moved handlers*) reaches the list through the slot the root's factory publishes
it in, as a root-local handler is published. This is what makes a loop exact: `updateEvery` writes `at(L, k)` after each of its 1 000
`Dict.update`s of 10 000 rows and touches 1 000 rows, as tea-inline does, where the tag alone
(`{*}`) would repaint 10 000.

**Edits from the tag.** A write in code the lowering does not write — another module's function
that is not on the root's own path, `core/` — is edited at the end of the arm, from §9.3's
**residual** tag: the tag of those call sites alone. A write already edited at the write is not in
it, so no edit runs twice (`swap` is not idempotent). *Corrected 2026-10-25, the review of #973:* the first text used the key's whole
tag, and called `at` for a tag that allowed a key to move.

| Tag at the `For`'s path | The edit after the arm |
|---|---|
| `kept` | nothing for the storage |
| `at κ k` | `at(L, κ)` (κ does not move: `write-sets.md`'s tag) |
| `swap κ₁ κ₂` | `swap(L, κ₁, κ₂)` |
| `grow`, `replaced` | `sync(L, true)`: a kept key may hold another value (an `insert` of a key already there, a union, a new dictionary) |
| `prune`, `permute`, `clear` | `sync(L, w)`, `w` when the residual writes below `p{…}` |

Then, **whatever the tag**, the residual's writes below the path: `at(L, κ)` for each `p{κ}`
write, and `sync(L, true)` (every row's `set`, no node moved) for a `p{*}` write, unless the tag's
`sync` already ran with `w`.

κ is evaluated by the handler: it is the key's field when it is one (`Remove id`), and otherwise
an expression the write-set pass recorded as handler-evaluable (§2.3: payload, literals and the
old model) that the checker proves pure and total (`Context.valuePureTotal`), evaluated before the
arm runs. Any other κ is `?`, as the write-set pass prints it, and the tag's `?` rows apply (`grow`,
`prune`, `replaced`): exact, by `sync`. *Corrected 2026-10-25, the review of #973:* the first text refused such a κ as a limit of the
compiler, which refused programs the rows compile.

**Order in the pass.** A row reads only its own value and its selector (§9.6). So an edit at the
write may run before the arm's later writes: the row's value is current, and the selector's rows
are repainted at the end. A row's `set` that throws there stops the page, as a binding's throw does
(§6); the arm's writes it interrupts are not observable after a defect. At the end of the arm, in this order: the edits from the tag, then the
selector edit — `at(L, old)` and `at(L, new)` of the selector's key, the old value read before the
arm, a `Nothing` key being `null`, which no dictionary holds — then the buckets of every other
binding the key's writes reach, as §8.4's runner does. A hole outside the rows that reads the
dictionary (`Dict.size model.rows`) is an ordinary binding in the dictionary path's bucket.

**The list in the buckets.** The list is an entry of its root in the bucket of its dictionary path
(§8.4, *Buckets*). The first render runs it, which appends a row per entry; a load of pushed state
that replaces the dictionary (§8.4's routes: a dictionary field is assigned, as a list's is) runs
it again, which is `sync(L, true)`, so a page with such a route ships `sync`. A key whose edits this
section writes leaves that one entry out of its pass, and runs the bucket's other entries as
usual.

**Numbering.** A `For` adds no piece kind. Its parent is an element of its root (`E[n]`), its
row template string and builder are written with the root's code — in the root's factory for a
root of another module (§8.4) — and the template's elements are numbered within the row. The
template constant is named and numbered as the root's other constants are, by the input-derived
order of §8.4.

**Identity.** No row decides by identity. Whether a reused row's `set` runs is the write's to say:
`at(L, κ)` runs κ's, and `sync(L, all)` runs every reused row's exactly when `all` — when the
edits' tag or the residual says a kept key may hold another value (the table above) — and no
reused row's otherwise. A row keeps no value to compare a new one with. Inside `set`, each hole's
guard compares the hole's new scalar with what the DOM shows (`text`, `prop`), never a value of
the model with one the row kept.

*Amended 2026-11-15 (research report 140):* the first text skipped a reused row's `set` when its
value was the same object, outside `all`. Lists, records and `Dict` values are edited in place on
every platform (`backend.md` §4, *Every platform edits in place*), so a value edited in place is
the same object after the write: identity says "unchanged" exactly when the write changed it,
which is the stale-row class of #2504 on `browser`. The write set already names every write, so
the compare could only add a wrong answer: a write it did not name is a defect of the write-set
pass, not something a compare can mend.

### 9.5 Rows and the ownership checker

Every `Dict` write is the language's, checked by `ownership-checker.md` §32 on every platform
(#294, #320): S2 adds no write and no exemption. What the lowering adds is compiler-owned access,
as §8.4's root closures are: the list's reader of its dictionary, each row's value as its last `set`
was handed it (read by that `set` and by the row's handlers, never compared with another value,
§9.4, *Identity*) and the edits' reads of the dictionary after a write. They
read the dictionary the write returned, which is the same object, and they are no holder of the
old one: the checker's verdict on the source is the program's. A row's handler captures its key, a
scalar that crosses (§31.6); one that captures the row's value whole has it as a borrowed payload,
and an arm that writes it is the checker's existing `payload` error, whose fix is `Dict.update`
on the model's own entry.

**#879 on a `Dict`.** The table's sort was refused because `List.sortWith` merges by reading each
element more than once and loses the record condition. On a dictionary the sort is `Dict.sortBy`,
whose primitive row is a storage permutation with borrowed values and transient sort keys
(`ownership-checker.md` §32.2): that cause goes away with the representation, not by an exemption.
#879's other big-table cause — `T14.serverRows` reads rows with a schema built when the page
runs, whose records the checker does not know to be fresh — stays: `Dict.fromList` of those rows
holds them, and a later in-place `Dict.update` of one is refused. S2's big-table measurement waits
for that part of #879 (§9.9). On derived-graph (S3), keyed upserts make "one record at two
positions" impossible by construction, which is #879's third line.

### 9.6 What S2 refuses

Each in `build/bad/inline/`, §5's classes:

| Refusal | Class | Fixture |
|---|---|---|
| a `For` over a `List` with `keyed={.f}`, written by an arm that edits it **by key**: a structural write of the list's path (§2.3's tags `removeSome`, `kept` with element writes, `set`, `removeAt`, `insert`) whose callback or index reads the element's key field `ε.f` — `List.filter (λr → r.id ≠ id)`, a `map` guarded by `r.id == id`, a `findIndex` by id: *"… `List` is positional: rows found by their key are a `Dict` … write `Dict Int Row` and `Dict.update model.rows id …`"* (D2) | 3 | `ListRowsById/` |
| any other keyed `For` over a `List`, positional edits included (`sortWith`, `swap`, `removeAt` by position, a whole `map`): *"A limit of the compiler: … does not compile keyed rows over a `List` yet; a `Dict` keeps rows by key"* | 1 | `ListRowsKeyed/` |
| a `For` over anything but a model path a root holds — a `Dict` computed in `view` (`Dict.filter`), a function's result | 1 | `ForDerived/` |
| a `For` with siblings in its parent, a `fallback`, a row that is not one element, a `For` in a row, a `when` or `case` in a row | 1 | `ForSiblings/`, `ForFallback/`, `ForNested/`, `RowWhen/` |
| a row that reads a value outside its row other than its selector — a global, the whole dictionary — (D6, `plans/direct-rewrite.md` §9: per-row registration is S6's): *"… every row reads `model.theme`, which would make every write of it visit every row …"* | 1 | `RowReadsGlobal/` |

Duplicate keys need no check: a dictionary holds each key once. §6's ledger item "rank-correct
duplicate keys, development only" does not arise for these rows.

### 9.7 The target, priced

Brotli 11, window 24, HTML and JavaScript compressed separately, the research project's
`measureBuild` on the built bundle; fits over N ≥ 4 for big-table (`steadyFrom`) and over every
size for unique-components, sizes 1, 4, 16, 64 and 256, seeds 1–3. Each row adds one decision to
the row above it.

**big-table** (B; "per table" is the slope):

| Variant | N = 1 | N = 256 | fixed | per table |
|---|---:|---:|---:|---:|
| tea-inline, as generated | 2 232 | 41 501 | 4 002 | 147.5 |
| + synchronous passes in beni's dispatch guard (D3) | 2 280 | 41 611 | 4 072 | 147.7 |
| + rows in a `Dict` (decided index: key → position), rows parallel to the entries, forward reconcile | 2 630 | 42 112 | 4 545 | 147.8 |
| (the same with a lazily built key → row `Map` instead) | 2 652 | 42 128 | 4 572 | 147.8 |
| + LIS in place of the forward pass | 2 726 | 42 195 | 4 643 | 147.7 |
| + `selected : Maybe Int`, boxed | 2 746 | 42 459 | 4 659 | 148.7 |
| + typed pushes (each table decodes its rows: one shape row per table, one shared reader) | 2 928 | 45 031 | 4 895 | 157.9 |
| + code-point `len` | 2 928 | 45 084 | 4 892 | 158.1 |
| + edits at the write, `Select` checks its row (**the target, decided index**) | **2 984** | **45 384** | 4 981 | **158.9** |
| the same with the pair index and a key → row `Map` (**the target**, decided 2026-10-25) | **2 879** | **45 270** | 4 876 | **158.9** |
| target ÷ tea-inline (pair index; decided index) | 1.29; 1.34 | 1.09; 1.09 | 1.22; 1.24 | 1.08; 1.08 |

**unique-components with its list widgets** (its keyed-row parts only; the rest is S1's):

| Variant | N = 1 | N = 256 | fixed | per widget |
|---|---:|---:|---:|---:|
| tea-inline, as generated (list widgets on) | 1 495 | 45 441 | 2 684 | 169.0 |
| + list items in a `Dict` (decided index), `at` edits, LIS `sync` | 1 644 | 46 383 | 3 122 | 171.1 |
| + rows cloned from a template, not built with `createElement` | 1 642 | 47 230 | 3 087 | 174.6 |
| pair index, `createElement` rows | 1 625 | 46 280 | 3 067 | 170.9 |
| pair index, templates (**the target's list parts**) | **1 617** | **47 156** | 3 031 | **174.5** |
| target ÷ tea-inline | 1.08 | 1.04 | 1.13 | 1.03 |

At N = 1 only seed 1's widget has a list: its N = 1 grows from 1 845 to 2 211 B (1.20×), the
cost of core's `Dict` subset and the row list; seeds 2 and 3 do not move.

The unique-components variants keep tea-inline's microtask passes and its loader: those parts are
S1's, whose real compiler stands at 1.12× tea-inline at N = 1 and 1.16× on the slope with list
widgets off (the S1 close of 2026-10-24). These rows price only what S2 adds to it. To fit
tea-inline's microtask groups, whose list entry runs on every write of its field, the variant's
list skips a dictionary that is the same object as at its last run: that stands for §9.4's rule
that a key whose edits are written leaves the list's entry out of its pass, and is not the design's
`sync`, which never decides by identity (§9.4, amended 2026-11-15).

*Corrected 2026-10-25, the review of #973:* the big-table target's `serverUpdate` first applied the
changes before a bad one and then stopped; it now validates every change before the first write,
as a typed push does. That costs about 10 B at N = 1 (seed 1: 2 881 → 2 891 with the pair index),
not in the table.

What the numbers say:

- **S2's mechanism is nearly free per unit.** A table costs 0.1 B more for the `Dict` and its
  rows, nothing for LIS, nothing for edits at the write. The slope above tea-inline is beni's
  guarantees: typed pushes (each table decodes its own rows; about 9 B, S1's 8.5 B per widget
  measured the same way) and the boxed `Maybe` of `selected` (1 B).
- **The fixed cost is the representation's.** core's `Dict` (entries and index), the row list
  and LIS cost about 450 B at N = 1 against tea-inline's arrays and forward pass, and typed pushes
  another about 180 B. tea-inline's bundle also carries Vite's module-preload polyfill, about
  240 B brotli that beni never ships, so a beni build is that much smaller than the variant
  measured here.
- **Rows from a template** cost 3.5 B per list widget on unique-components against tea-inline's
  `createElement` rows (its README found the same). S2 writes templates, the one shape the
  lowering has for markup; the difference is recorded as a later optimisation for rows of three
  elements or fewer, not a design change.

**CPU, indicative only.** `./rr bench`'s event timing, quick mode, three interleaved rounds, on a
32-core host whose load was 8 to 28 during the runs (`plans/inline-s2/cpu.md` has the tables):
ratios moved by ±30 % between runs, so only directions that held in every run are reported, and the
slice's bar is measured again by the full method on a quiet machine (§9.9).

- **Edits from the tag alone miss by far.** With `updateEvery` and `serverUpdate` edited from
  their `{*}` tag (every row's `set`) and an append reconciled, the three were 1.3–4.2× vanilla and
  1.3–4.4× tea-inline. Edits at the write brought them to 0.85–1.18× tea-inline over two runs. That is why §9.4
  writes edits at the write.
- **Removing a row is slower than tea-inline's in every run** (1.4–1.5× tea-inline, the bar 1.1×;
  the pair index below was 1.3× in its one run). A micro-benchmark shows a cost that grows with the
  table in the decided representation: `remove` splices the entry and
  then writes the position of every later key into the index — about 10 µs at 1 000 rows and
  130 µs at 10 000, against about 0.7 µs when the index maps a key to its entry pair and a removal
  finds the pair with a native `indexOf`. The pair index is also 100 B smaller at N = 1 (its
  `sortBy` and `swap` write no index). The owner took it on 2026-10-25 (§9.10 question 3; `backend.md` §4, amended); the numbers above
  are given for both.
- `updateEvery` misses 1.2× vanilla for tea-inline too (2.2×): vanilla writes the label in its
  loop, tea-inline schedules each row. The owner's reading of the bar (§9.10 question 4) holds S2 to tea-inline there.

### 9.8 The research generators

The generators are the research project's; the owner's research session changes them
(`../reactivity-research/CLAUDE.md`: every implementation is generated). What they must change to,
for `scenarios/unique-components/shared/beni.js`, `big-component/shared/beni.js` and
`big-table/shared/beni.js`:

- **Types.** A list of items is `Dict Int Item`, the item record keeping its `id` (the snapshot's
  JSON is unchanged: an array of objects with `id`). A table's rows are `Dict Int Row`.
- **`init`** builds the dictionary with `Dict.fromList [ ( 1, { id = 1, … } ), … ]`, or
  `Dict.empty ⊤`.
- **Arms**, one primitive each, on the model's own field:

  | Today (`List`) | With `Dict` |
  |---|---|
  | `List.filter model.files λitem → item.id ≠ id` | `Dict.remove model.files id` |
  | `List.map model.f λitem → if item.id == id then { item \| done = not item.done } else item` | `Dict.update model.f id (Maybe.map λitem → { item \| done = not item.done })` |
  | `[ …model.f, { id = nextId model.f, … } ]` | `Dict.insert model.f k { id = k, … }`, `k = nextId model.f` |
  | `List.pop model.f`, `List.drop model.f 1` | remove the last or the first key: `Dict.keyAt model.f (Dict.size model.f - 1)`, `Dict.keyAt model.f 0` (decided 2026-10-25, §9.10 question 2), then `Dict.remove` |
  | `[]` | `Dict.empty ⊤` |
  | `List.filter model.f λitem → not item.done` | `Dict.filter model.f λ_ item → not item.done` |
  | `List.length (List.filter …)` | `Dict.size (Dict.filter …)`, or a `Dict.foldl` count |
  | `nextFilesId` over `List.foldl` | the same over `Dict.foldl model.f 0 λid _ highest → max id highest` |
  | `replace`'s `List.copy new.files` | `Dict.fromList (List.map new.files λitem → ( item.id, item ))` |
  | `notify`'s `[ …model.f, new ]` | `Dict.insert model.f new.id new` |

- **big-table**: create builds a fresh dictionary (`Dict.empty ⊤` then `insert` in the row
  builder's loop) and assigns it; append inserts into `model.rows` in the same loop; `updateEvery`
  folds `Dict.update` over the keys at positions 0, k, 2k, … (`Dict.keyAt`); `swap` is
  `Dict.swap model.rows a b` of the keys at positions i and j; a sort is `Dict.sortBy model.rows
  λid row → ( key row, id )` (a descending text sort keys by a type of its own whose `compare` is
  reversed, since a tuple's order is ascending); `removeChecked` is `Dict.filter`; `serverUpdate`
  and `serverDelete` fold `Dict.update` and `Dict.remove` over the message's ids, written in the
  table's own module so the root's edits are at the write (§9.4); `serverRows` is `Dict.fromList`
  of the decoded rows, read with a declared schema rather than one built when the page runs
  (#879).
- **`Select id`** checks the row: `if Dict.member model.rows id then { model | selected = Just id }
  else model`. The generated code sets the selection to a removed row today, which the reference
  does not (`applyControl`'s first line); it shows on no row, so the check passes, but the state
  differs.
- **The view**: `<For each={model.files}>{λid item → <li data-key={String.fromInt id} …>}</For>`,
  the `For` the only child of its `<ul>`/`<ol>`/`<tbody>` (today's markup already is).

### 9.9 The slices

Each a pull request with its goldens and its measurement, in this order:

| Step | What lands | Goldens and measurement | Depends on |
|---|---|---|---|
| S2a | write-set positions in `Dict` (`write-sets.md`, amended 2026-10-25): steps, tags, core rows, the fold row | `writes/` dump goldens: one per tag, a fold of updates, a `For` row's bound prefix; dump time at N = 256 | nothing: the rows describe the ordered API, and may land before the storage |
| S2b | `For` over a `Dict` in the language and on `browser-tea` | `check/` and `build/bad/` fixtures (`invalid_keyed`, the row function's type), a `browser/tea` page | #294's ordered storage (#681, waiting on #320), since `browser-tea` iterates the entries |
| S2c | `browser-inline`: the row unit — row template, builder, `set`, row handlers with the key in scope, the first render's appends and `sync` (LIS) after any write of the dictionary; §9.6's class 1 refusals | `emit/release/inline/RowsReplace`, `browser/inline/RowsReplace`; the runtime's bytes against §9.7, by a hand-minify pass before it lands | S2b, §8.4's root plan |
| S2d | edits: from the tag (§9.4's table), then at the write (writer functions handed the root's list), the selector; the class 3 refusal | `emit/release/inline/TodoRows` (a unique-components list widget), `JfbTable` (js-framework-benchmark's table); a page each, transcripts against `browser-tea` | S2a, S2c |
| S2e | the measurement: the generators changed (§9.8), big-table, unique-components and big-component at sizes 1–256, seeds 1–3, 1 000 and 10 000 rows; `./rr check`, `./rr work` (locality), `./rr measure`, `./rr bench` by the full method | the bar of `plans/direct-rewrite.md` §4 and S2's own (every table operation ≤ 1.2× vanilla, swap ≤ 1.0×) | S2d; the owner's research session; #879's schema-run cause; the pair index (#961) and `Dict.keyAt` in `core/Dict` |

All of S2c–S2e also depend on O5 (#321: `List` as a plain array, every accepted write lowered in
place), which the owner's comment on #298 names, as the root plan of §8.4 depends on #315.

Writes inside another module's generic helper stay edited from the tag (§9.4), which is exact
but O(rows) for `{*}`: if S2e finds such a write on a scenario's path, the step that closes it is a
key set in the write-set pass (`{e(x) ∀x ∈ ℓ}`, `ℓ` handler-evaluable), not a change of edits.

### 9.10 Questions for the owner

Asked on #298 on 2026-10-25, each with its recommendation. *Decided 2026-10-25 (the owner): yes to
all four, as recommended.* `For` takes a `Dict` with a row function `k, v → Html msg`, and `keyed`
is refused on it; `core/Dict` gets `Dict.keyAt`; the index maps a key to its entry pair
(`backend.md` §4, amended); and the bar is read as question 4 proposes (`plans/direct-rewrite.md`
§5 S2, amended). The questions are kept as asked.

1. **May `For` take a `Dict`?** I recommend that `For`'s `each` accept a `Dict k v`, with a row
   function `k, v → Html msg`, and that `keyed` be refused on a dictionary, since its key is
   already the row's key. You decided that `Dict` is the keyed collection, but today `For` takes
   only a `List`, so a program cannot show a dictionary's rows without first turning it into a
   list (`Dict.values`). That list is a new value at every render, and the compiler then sees no
   key-by-key writes: every edit becomes a full reconcile. With the key as the row function's
   first parameter, a row's events can send it (`Remove id`), and the dictionary's entries need no
   `id` field of their own. `browser-tea` renders it as it renders a keyed list, so one source
   still builds on both platforms and stays the oracle. Only S2a, the write sets, can land before it:
   the generators need a way to write a keyed list once a keyed `For` over a `List` is refused (D2).

2. **May `core/Dict` have `Dict.keyAt : Dict k v, Int → Maybe k`?** I recommend adding it. Elm's
   `Dict` has no positional read because Elm's `Dict` has no meaningful order; beni's is ordered by
   insertion, and two of big-table's operations are positional: swap the rows at indices 1 and 998,
   and update every tenth row. Without `keyAt`, the program reads `Dict.keys` (a new array of every
   key) and then `List.get`, on every click. Swap's bar is 1.0× vanilla, and allocating an array
   of 1 000 or 10 000 keys per swap is not free. `keyAt` is one array read in the ordered
   representation, has no failure (it gives `Nothing` out of range), and asks nothing of the
   ownership checker (a read of the storage).

3. **May the `Dict` index map a key to its entry instead of to its position?** I recommend it.
   You asked for the representation to be measured on big-table before it is fixed. Measured: with
   the index as decided (key → position), `remove` must rewrite the position of every later key,
   about 10 µs per removal at 1 000 rows and 130 µs at 10 000 (a micro-benchmark), which grows with
   the table: at 10 000 rows it is twice vanilla's whole removal at 1 000. In the bench, removing a row
   was 1.4–1.5× tea-inline in every run (the bar is 1.1×); the machine was too loaded to show what
   the pair index buys at 1 000 rows (1.3× in its one run). With the index mapping a key to its `[key, value]` pair,
   `get`, `member`, `insert` and `update` stay O(1), a removal finds the pair's place with a native
   `indexOf` (about 0.7 µs at 1 000 rows), `swap` and `sortBy` write no index at all, and the whole
   big-table target is 100 B brotli smaller at N = 1. The cost is that a position is no longer free:
   the row list keeps its own key → row `Map`, which the measured bytes include. Everything else
   about the decision stays: insertion order, `Int` and `String` keys, in-place edits under the
   ownership checker, no `compare`. It amends `backend.md` §4, *Ordered dictionaries*, before #681
   lands, which is the cheap moment to change it.

4. **How should S2's bars read where the decided representation, not the compiler, sets the
   number?** On tea-inline's own shape, S2's mechanism costs almost nothing per unit: big-table's
   target is 1.08× tea-inline per table and 1.09× at N = 256, both inside the 1.1× bar, and the
   list widgets add 3 % per widget on unique-components. At N = 1 it cannot meet 1.1×: core's
   `Dict` and the row list (about 450 B brotli with LIS, which tea-inline replaces with an array and
   a forward pass) and typed pushes (about 180 B) put big-table's N = 1 at 1.29× (1.18× without the
   240 B of Vite's preload polyfill that tea-inline's bundle carries and beni's does not). I
   recommend that S2 be judged on the slope and N = 256 against tea-inline as generated, and on N = 1
   against tea-inline with beni's decided representation and guarantees, built by the same emitter
   switches and recorded beside it; and that "every table operation ≤ 1.2× vanilla" apply where
   tea-inline itself meets it. tea-inline is 2.2× vanilla on `updateEvery` (it schedules each row
   where vanilla writes the label in its loop), and 2.2× on the snapshot. The alternative, holding
   N = 1 to tea-inline as generated, means S2 closes above its bar the way S1 did, with the reason
   known in advance.

## 10. Documents, applications and `Browser.Navigation`

*Added 2026-10-29 (#1163, part of #1160; `prerender.md` §7.1–§7.2).* `browser-tea`'s
`Tea.document`, `Tea.application` and `Browser.Navigation` on this platform, for a program the
browser renders. What they do is `boundary.md` §9.8.13 (c)–(d) and §9.8.17 (b), which this section
does not repeat; it says what the `inline` lowering compiles, from which facts, and what it
refuses. What a prerendered page's `init` receives is `prerender.md` §7.3's, not this section's:
until slice P3, a prerendering build of a `document` or an `application` is refused at its call,
class 1. *Amended 2026-10-29 (#1194):* slice P3 lifts that refusal; both prerender, with their
title (`prerender.md` §7.5) and an application's route (§7.3).

### 10.1 The modules

| Module | What a program may use |
|---|---|
| `Tea` | adds `Document`, `document`, `application`, with `browser-tea`'s signatures, each field `sync` as `element`'s are |
| `Browser` | adds `UrlRequest` (`Internal Url`, `External String`) |
| `Browser.Navigation` | `Key`, `key`, `Error`, `currentUrl`; the commands `pushUrl`, `replaceUrl`, `back`, `forward`, `load`, `reload`; their direct forms `push`, `replace`, `goBack`, `goForward`, `loadPage`, `reloadPage`; `onUrlRequest`, `onUrlChange` |

*Specified 2026-10-29, not built (#1211, slice P4b):* `Browser.Navigation` adds `DataError` and
`fetchData`, a command that fetches another route's build-time value on a prerendered data site
and decodes it with a schema: [`prerender.md`](prerender.md) §8.12. It has no direct form, since
its answer arrives after the body returns.

`Browser.Navigation` is a port of `browser`'s, over `Js`, not an import of it: the platform still
depends on `html` alone (§1). Two things differ, both because this platform has no task kernel:
there is no `eachUrlRequest` and no `eachUrlChange`, which run in a fiber, and a command's tagger
for its refusal is `sync` (`pushUrl : Key, String, sync (Error → msg) → Cmd msg`), since the body
that calls it must not suspend (§4). A program that passes a constructor, as every Elm program
does, builds on both platforms. Its listeners read only the host — the event and `location` — so
they are added as they are, not through `Listen.on`: the `send` the mount hands a start enters the
dispatch guard itself (§3).

*Amended 2026-11-10 (`browser-capability-base.md` §3, §9 *Navigation*).* The host work —
reading and changing the address, `load`, `reload`, `go`, URL resolution and the link-click guard —
is `browser-base`'s private `Browser.Address`, shared with `browser`'s facade. This facade keeps
`Key`, `Error`, its `sync` taggers and its own listener installation for `onUrlRequest` and
`onUrlChange`, and hands `Browser.Address` its `Error` constructors. Since the platform has scoped
tasks (§9 of the base design, *Time*), `eachUrlRequest` and `eachUrlChange` exist here too, over
`Listen.each` and the shared listeners, in a command's fiber (`browser/prerender/BaseNavigation`).

### 10.2 `Tea.document`

The lowering recognises `Tea.document` where it is called, as it does `element` (§2): `init`,
`update`, `subscriptions` and the commands are `element`'s. Its `view`'s body is a record of a
`title` and a `body` written in place; the `body`'s markup is the program's view, compiled as §8
compiles a `view` whose body is markup. A `view` of any other shape is refused as §5 refuses one
that does not give its markup in place (class 1, or class 3 for a `view` computed when the page
runs).

The title is one function of the model in the mount, which evaluates the record's `title` and
writes it to `document.title` when it differs from what the page shows (the runtime's `title`). The
mount calls it after its first pass, and each key's handler calls it after its write pass, in the
same dispatch, so the title and the body never disagree after a message. *A later precision, not a
rule:* a handler whose writes the title does not read calls it too; the write-set pass does not yet
give the title's read set (#1168).

*Amended 2026-11-10 (#1168): a handler calls the title's function only when its key's writes
conflict with what the title reads.* The write-set pass gives the title's read set, as it gives the
subscriptions' (§3): the model paths that the `title` field of the view's result reads, with the
reads of each function that the field's value comes through. A key's handler calls
the function after its write pass when one of the key's writes conflicts with one of those paths
(`cx.programRetitles`, `boundary.md` §9.4.6, version 1.32), and has no call otherwise. The title is
then evaluated as a hole's value is (§8.3): when a write reaches it, and not after every message.
The mount's call after the first pass stays. The read set is ρ, so that every handler calls the
function, when the pass cannot give it: a view whose walk was cut short, a result that is not the
record the view wrote, and a program whose keys the pass did not recognise.

*Amended 2026-12-10 (§8.2, *A markup value at run time*, #2786, #2628):* a `view` whose body
computes the record — a call of a helper, of this module or another, that returns the
`Document` — is compiled as a `view` that computes its markup: `view model` is evaluated once per
pass of the whole `view`'s read set, its `body` shown at the mount node as a value hole's block
and its `title` written by the same entry, so a helper's `let`s run once per pass and the title
and the body never disagree. Such a `view` has no title function of its own; its entry runs
after a key's write pass when the key writes what the `view` reads, and at every key whose
handler writes a control back (§8.2), as a value hole's does. Pages `browser/inline/
DocumentHelper`, `DocumentHelperBranch` and `DocumentHelperExternal`.

### 10.3 `Tea.application`

`Tea.application` is `document` with two more fields and an `init` of two parameters.

- **`init`** is applied to the runtime's `address ⊤` and `navigationKey ⊤`, evaluated inside the
  mount's dispatch guard (`cx.programStart`). `address` is `Navigation.currentUrl`, and a page
  whose address is not a `Url` throws there: the page stops as for any defect, before `init` runs,
  with the development crash screen (§6) showing why (`boundary.md` §9.8.13 (d)).
- **The subscription set** the write-set pass reads is the program's `subscriptions ρ` followed by
  `Navigation.onUrlRequest onUrlRequest` and `Navigation.onUrlChange onUrlChange`, as
  `browser-tea`'s `Tea.application` batches them. §3's rules apply to them as to any declaration:
  their keys are constants of `Browser.Navigation`, so a program that also writes
  `Navigation.onUrlChange` in its `subscriptions` shares the one listener; and each tagger must give
  a constructor of the message type with the value as its field.
- **A value whose key the tree splits again on the value itself** — `update` matching
  `ClickedLink (Browser.Internal url)` and `ClickedLink (Browser.External href)` — reaches its key
  through the program's dispatcher (§4), as the message the tagger makes of it, since which key it
  is is known only when it is sent. *Amended here:* §3's class 4 refusal of such a tagger is lifted
  for every subscription whose tagger is a constructor of one field, of any program; one that wraps
  the value (`λv → Pushed (Box v)`) is still class 4. The dispatcher hands each key's handler its
  leaf's fields however deep the key, so §4's refusal of a dispatcher whose keys split a message
  inside another is lifted with it (#1167).

The start of `onUrlRequest` is one `click` listener on the window, in the bubbling phase, and that
of `onUrlChange` one listener on the window for `popstate` and for `"beni:navigate"`, the
announcement every `push` and `replace` dispatches; each is a lifted piece of `Browser.Navigation`
(§7), and what it returns is owned by the mount, so `stop` removes it.

### 10.4 Navigation's commands

Each command is a `Cmd.perform` whose body calls the direct form and, on `Err`, sends the refusal.
Under `Input.effects` the write-set pass reads `init` and each key through the platform's functions,
as it reads the subscriptions (§3), so `Navigation.pushUrl model.key url Refused` is read as its
`Cmd.perform`, which runs (§4). A push announces itself synchronously, inside the dispatch that runs
the command: `onUrlChange`'s listener reads `location` then, and its send is queued behind the
dispatch (`boundary.md` §9.8.4), so two pushes in one command are two messages, in order. `back`
and `forward` change the address when the host traverses, and `onUrlChange` hears the `popstate`
then.

### 10.5 Links, and what a page without them pays

A link needs `href`, an attribute that holds a URL, which this platform did not compile (§8.7).
*Amended here:* a **constant** URL attribute is checked when the program is built, by the rule of
`browser`'s runtime `safeUrl` (`backend.md` §15.10, the `dom` lowering's table), and written into the
markup — as an empty value for a script URL (`javascript:`, `data:text/html`). A constant whose
answer turns on a character outside ASCII, and a URL that changes, stay class 1: this runtime has
no `safeUrl` (#1169).

A program that names none of `document`, `application` and `Browser.Navigation` ships not one byte
more: the runtime's `address`, `navigationKey` and `title`, and the module `Browser.Navigation`,
are reached only from the mount of such a program or from a call of one of its values. `document`
and `application` are beni declarations whose body is never reached (the lowering compiles each
call), not `foreign` ones, since a development build copies a sibling file whole. And
`bench/size.mjs`'s `page` lines and the `emit/inline/` goldens did not move. *Amended 2026-10-29
(`plans/runtime-in-beni.md` step 9):* `sandbox` and `element` are such declarations too, and
`Tea.js` is gone, so the platform has no sibling and a development build copies none.

*Amended 2026-11-06 (#1232): a body that a call reaches is a defect.* No call reaches the body of
`sandbox`, `element`, `document` or `application`: the lowering compiles each call as the
program's mount (`Lowering.constructs`, `boundary.md` §9.4.6, version 1.14), and every other use
of a constructor is `view_not_compiled` (version 1.6). If a call reaches a body all the same, the
lowering did not compile that call, which is a bug in beni (`CLAUDE.md` rule 9). So the body does
not answer `undefined` as a `Program`: it throws an `Error` whose message names the constructor
and says that the lowering did not compile the call, and the page stops as for any defect (§6),
with the development crash screen where the throw is inside the dispatch guard. The four bodies
are one function of the constructor's name, written in beni over `Js` (`Js.throw` of
`Js.construct (Js.global "Error")`), so the platform still has no sibling. No page loads a body.
A release build ships none of the four: the release trees of the 222 inline fixtures are the same
byte for byte, and the `emit/release/inline/` goldens did not move. A development build writes the
body of the constructor that the program calls into `_platform/Tea.mjs`, as it did before this
amendment. No module imports that file (#2106). It, its source map and their two lines of
`_manifest.txt` are the only bytes of a development tree that change.
`build/bad/inline/ConstructorsAsValues` pins the refusal of all four as values.

*Amended 2026-11-09 (#2106): a development build writes no `_platform/Tea.mjs`.* The lowering
writes no callee for a constructor's call, so reachability does not follow the callee either: for
a lowering that sets `constructs`, `Emit` cuts the callee instruction of each call that
`Lower.findPrograms` finds (`Reach.Input.cuts`). A constructor that only such calls name is not
reached, and a development build writes no module for it. A page that names only `Tea` ships
`_platform/Inline.mjs` and no `_platform/Tea.mjs`, its source map or their lines of
`_manifest.txt`. A project with its own `platform/` writes no
`_platform/_browser-inline/Tea.mjs`. A release build did not change. No other byte of a
development tree changes. `emit/inline/NoConstructorFile` pins that the file is absent.

*Amended 2026-11-05 (#1169): a URL that changes, and a constant the build cannot decide.* The
runtime holds `safeUrl` and its pattern, `scriptUrl`, as code of `Inline.beni`: the code of
`browser`'s `Rt.beni` (`backend.md` §15.11, *`safeUrl` is written in beni*), copied and not
imported, since this platform depends on `html` alone (§1). It is one rule, not a second policy: a
URL whose scheme is `javascript:`, or `data:text/html` with `,` or `;` after it — letters in any
case, `\s` between any two characters, whitespace or a control character in front — is written as
`""`, and every other URL as it is. `node`'s `Rt.beni` holds the same code, and the build-time
check (`scriptUrl` in `inline.zig` and in `dom.zig`) is the same pattern in ASCII: a change to the
rule changes all of them. (The `dom` lowering's table this section names is `backend.md` §15.3's,
not §15.10's.)

- **A URL attribute whose value changes** — its class `String`, its name without a namespace
  prefix — is a binding (§8.2): the write of a scalar String attribute (§5, *amended 2026-10-30*)
  whose desired value is `safeUrl(v)`. The element and `safeUrl(v)` are each evaluated once;
  `setAttribute` writes the value when `getAttribute` gives another. The hole's read set is the
  binding's, so a key's handler writes it as it writes any other binding.
- **A URL that `init` bakes** (§8.2) is checked when the program is built, as a constant is, and
  written into the markup, `""` for a script URL: the `dom` lowering's rule (`browser-direct.md`
  §5.1). One whose answer turns on a character outside ASCII is a binding instead.
- **A constant whose answer turns on a character outside ASCII** (`"\u{00A0}javascript:x"`,
  `"über"`) is a binding of the constant: the same write, its value the string, and its read set
  empty, so the first pass alone writes it (§8.4, *amended 2026-10-22*), through `safeUrl`, as the
  `dom` lowering writes such a constant at the mount. The markup holds no value for it.
- **The prerender tree** (`prerender.md` §4.1) writes the string form of each such binding as
  `escapeAttribute(safeUrl(v))`: the prerendered page holds what the client's first pass writes, so
  the takeover writes nothing.
- **Still class 1:** a URL attribute that changes, or a constant the build cannot decide, whose name
  has a namespace prefix (`xlink:href`) or whose class is not `String`. `html` declares every URL
  attribute `String`.
  *Amended 2026-12-10 (#2789):* the prefix is lifted on an SVG or MathML element, where the
  parser gives `xlink:href` its namespace: the binding compares with `getAttributeNS` and writes
  with `setAttributeNS` (§8.2, *SVG and MathML*). On an HTML element, where the parser gives a
  prefixed name no namespace, it stays class 1.

A page with no such binding ships no byte of `safeUrl` or `scriptUrl`: the runtime module is
reached only from a URL binding (`boundary.md` §9.2, *A runtime module*). The `emit/inline/` and
`emit/release/inline/` goldens did not move, and `browser/inline/LinkGuard`, whose URLs are
constants, is the same JavaScript byte for byte. `browser/inline/SafeUrl`, `DynamicLink` and
`SafeUrlConstant` pin what a page writes; `emit/release/inline/DynamicUrl` pins the binding's
shape.
