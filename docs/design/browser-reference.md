# `browser-reference` — the independent oracle for `browser-inline`

*2026-12-10. The owner's decision Q4 on #966 (`plans/966-port.md` §5), which carries out
[`direct-rewrite.md`](../../plans/direct-rewrite.md) §9's retirement gate item 2 and §8's D7. Slice
D2, #2804. Normative for `tests/platforms/reference/` and for the differential run of the
`browser/inline/` pages. Section numbers are never renumbered (CLAUDE.md rule 2); a later change is
a dated amendment in place.*

## 1. What it is, and why

Today a `browser/inline/` page's golden is, for most pages, `browser-tea`'s transcript of the same
source: a second implementation agreed with the first when the page was written
(`plans/966-port.md` §2.5 item 1). When `browser-tea` is deleted (slice F2), nothing does. A
golden then says only what `browser-inline` did on the day it was blessed.

`browser-reference` is that second implementation, kept for the tests alone. It is a platform under
`tests/platforms/reference/`, never shipped, that builds a `browser-inline` program unchanged and
runs it the plainest way a page of The Elm Architecture can run:

- **the commands and subscriptions** are `browser-tea`'s table, beni over `Hosted` and core's
  `Task`, copied into the platform with #2627's two errors fixed and with the other changes §5
  lists, each of which a normative document decides;
- **the markup** is a value: the `reference` lowering turns every markup root into a plain tree,
  and after every dispatch the runtime builds the program's whole view again from `view model`
  and puts it in place of the one before. There are no templates, no write sets and no comparison
  of an old value with a new one.

The page fuzzer then plays each `browser/inline/` page on a `browser-inline` build and on a
`browser-reference` build and compares what a user and a program can see (§7). A difference is a
defect of one of the two, and the run says which page and which seed.

The two other ways the plan weighed stay rejected: keeping `browser-tea` as a test platform keeps
`Rt` and the `dom` lowering alive, and the `ssr` string render cannot drive events.

## 2. The platform

| | |
|---|---|
| Directory | `tests/platforms/reference/` |
| Name | `browser-reference` |
| Layers on | `browser-base` alone |
| Program | `Browser.Program` |
| Entry host | `"entryHost": "window"`, as `browser-inline`'s, so the realm check allows its host operations |
| Lists | no `"lists"` key, on purpose: a platform chain without it copies lists and records (`backend.md` §4), never writes them in place, so a miscompiled in-place write on `browser-inline` shows as a difference |
| Ownership | *Amended 2026-12-23:* `"copyingOracle": true`. The `"lists"` key is gone and every other chain enforces ownership and will edit in place (`backend.md` §4, *Every platform edits in place*, amended 2026-12-23); this key keeps the platform the copying oracle the row above describes: it enforces no ownership demand and copies every write. Only a test platform under `tests/` may carry it |
| Markup | `{ "lowering": "reference", "module": "Reference" }` |
| Zig | `zig/root.zig`, the `reference` lowering (§6) |

Its modules, with the signatures of `platforms/browser-inline/` so that one source builds on both:

| Module | What a program may use |
|---|---|
| `Browser` | `Program`, `mountAt`, `UrlRequest` |
| `Tea` | `Program`, `Document`, `sandbox`, `element`, `document`, `application` |
| `Browser.Navigation` | `browser-inline`'s public names (`browser-inline.md` §10.1), copied from `browser`'s `Browser/Navigation.beni` (over `Browser.Address`), never from `browser-inline`'s, which imports `Inline` |
| `Reference` | the runtime (§4) and the markup runtime's exports; no program imports it |

It re-exports what `browser-inline` re-exports of `browser-base` (`Html`, `Cmd`, `Sub`, `Time`,
`Dom`, `Http`, `Storage`, `WebSocket`, `Random`, `Browser.Events` and the rest), so a page that
imports a capability module builds on both. `Tea`'s constructors are ordinary beni functions of
the runtime, as `browser-tea`'s are: the platform has no program hook (§6).

**Never shipped.** The platform is compiled into the test compiler only: the compiler that already
carries `tests/platforms/toy` (`zig-out/toy/bin/beni`, `build.zig`) also carries this directory,
as `-Dplatform=tests/platforms/reference` would. The shipped compiler, `zig-out/bin/beni`, the
safe one the gates run (`zig-out/safe/bin/beni`) and the playground's never contain it, so no
user can name it and no build id or `beni platforms` listing of a shipped compiler changes. The
gates compile no extra compiler for it. The corpus walker runs the safe compiler, so the platform
slice hands it the test compiler's path too (an environment variable beside `BENI_EXE`, set by
`build.zig`), and every build of this platform — side b of §7, and the pages of
`tests/corpus/browser/reference/` (§9) — is made by that compiler. The suites that run the corpus
with another compiler (the determinism test, `test-playground`'s `.wasm` compiler) skip what only
the test compiler can build, and say so in their own skip lists.

## 3. What it shares, and what it must never share

The oracle is worth only what it does not share: a defect in a part both builds run hides in
both.

**Shared, on purpose:**

- the compiler: the parser, the checker, the emitter, the release optimiser and the markup tree
  the checker builds (`src/markup/Interface.zig`'s `Tree`: elements, attributes, events, holes,
  `For`, `Show`, components);
- `core/` (`Task`, `List`, `Dict`, `Js`, `Log`, …);
- `browser-base`: the capability modules, `Cmd` and `Sub` as data, `Hosted`, `Listen`,
  `Browser.Address`;
- the `html` platform: the vocabulary, its attribute and event rows, and its parser table.

**Never shared**, and checked by a test of the platform slice (§9) that fails when one appears:

- no module of `platforms/browser-inline/`: the reference has its own `Tea`, `Browser` and
  `Browser.Navigation` (§2) — the names are shared, the modules are not — it has no `Inline`, and
  the manifest's `platforms` is `["browser-base"]`, so the resolver cannot reach a module of
  `browser-inline` at all;
- nothing of `browser`'s renderer or `browser-tea`'s platform: no `Rt`, no `Browser.hosted`, no
  `dom` lowering. `browser-tea`'s `Tea.beni` is *copied* into the platform, not imported;
- nothing the `inline` lowering compiles from. The check is an **allow-list**, not a list of what
  is refused: the lowering sets only `Lowering.name`, `targets`, `runtime`, `module`, `root` and,
  when §6 needs it, `trusted_types`, every other field at its default; and of `Tree` and `Context`
  it calls only the node accessors (`kind`, `element`, `text`, `hole`, `fragment`, `component`,
  `for_`, `show`, `childrenOf`, `root`, `string`), the vocabulary's rows (`elementFacts`,
  `attributeFacts`, `eventFacts`), `Context.value`, `rowValues`, `componentCall`, `maybe`,
  `isJust`, `hoist`, `hoistFunction`, `hoisted`, `fresh`, `runtime`, `at`, `report` and
  `notImplemented`, and the `js` builders. A call of anything else of `beni_markup` — the
  analysis facts the tree carries for `inline` (`readsOf`, `pathOf`, `identitySafe`,
  `isConstant`, `everyRender`, `itemOnly`), the template and group helpers (`rowTemplate`,
  `template*`, `groupBuckets`, `keyBuckets`, `rootLetReaders`, `valueReadsLet`, `valueSafe`,
  `valuePureTotal`, `rowLetsPureTotal`, `rowValuesApart`), `program*`, `grouped` and `piece*` — fails
  the check. The platform slice fixes the list's exact names against `src/markup/Interface.zig`, and
  a later addition to it needs a reason in the commit. The check also reads every public declaration
  of `Context`, `Tree` and `Lowering` in `Interface.zig` and fails on one that is on neither the
  allow-list nor a written deny-list, so a fact the interface gains later is placed by a person
  before the reference can build. The lowering never reads a write set, a read set,
  a key tree or a piece, and the run never reads `beni dump --stage=writes` but for the message
  types (§7.1).

**What is correlated**, so a misreading both make would pass:

- **The command table.** `browser-inline.md` §4 took `browser-tea`'s table as the meaning of keyed
  commands when it built `Inline.commands`, and #2627's two errors were found by the review of
  that work. The two are still two programs — tea's over persistent beni values, inline's over
  JavaScript objects — and the keyed pages (`KeyedChains`, `Policies`, `KeyedBatch`, `KeyedMap`,
  `SyncKeyedPolicies`) pin the meaning with transcripts a person read against §9.8.2.
- **§5's changes 3 to 5** carry `browser-inline.md`'s own amendments of §3 and §4 into the copy:
  they are the contract, but they were written while building `browser-inline`, so a point that
  amendment got wrong is wrong in both.
- **`Browser.Navigation`** is `browser`'s, over the same `Browser.Address` as `browser-inline`'s
  facade (`browser-inline.md` §10.1, amended 2026-11-10): the address work itself is shared, the
  facade is not.

## 4. The runtime

`Reference.beni`, beni over `Js`, as `core/Task` is. It is written from the documents named in
each point, never from `Inline.beni`.

- **The mount.** `Browser.mountAt p id` mounts at the element `id` names, after its children; a
  program not placed mounts at `document.body`, after the nodes the page holds before it loads
  (`browser-inline.md` §1). The runtime keeps the list of the top-level nodes the program owns and
  replaces only those.
- **A dispatch** is `boundary.md` §9.8.4's, as `browser-inline.md` §4 and §6 decide it: `update`;
  the view built again and put in place; the title (`Tea.document`, `application`); the
  subscription set made again and diffed (§5); then the command, its bodies that never wait run
  in this dispatch in item order, and those that may wait spawned as fibers *(amended 2026-12-27,
  #3255: those are spawned at `update`, before the view and the diff; §5's amendment of that
  day)*. A send made while a
  dispatch runs is queued behind it. The whole dispatch runs inside a guard of `try … finally`
  with no `catch`: a throw stops the page (`boundary.md` §9.8.14) and the program's scope is
  closed. `init` is the first dispatch.
- **Building the view.** The tree (§6) is turned into new DOM nodes, every element and text made
  again, every attribute, property and listener written from the tree. Nothing is kept from the
  nodes before but the host's state below.
- **The host's state is carried by identity.** What the DOM holds and the program does not write —
  the focus, a text control's selection, the `value` of a control whose view writes no `value`,
  the `checked` of one whose view writes no `checked`, an element's scroll offsets, the `open` of
  a `<details>` or `<dialog>` whose view writes no `open` — goes from an old element to the new
  element of the same *identity path* and the same tag and namespace. An identity path is the
  list of steps from the mount to the element, taken over the **markup's structure**, not over the
  DOM's children: a step is a node's place among its parent's children *in the markup that wrote
  it* (the source tree of its root), so an `Html` hole, a fragment, a component or a `For` that
  yields more or fewer nodes never shifts a sibling written after it. What such a node yields is
  a step below it: a `For` row's step is its key (keyed) or its index (positional, which
  `browser-inline` keeps by index too, §9); an item of a list of markup in a hole, its index; the
  nodes of an `Html` value, the steps of the root that made it, so a component's markup has the
  steps of its own module's markup; and the arm of a `Show`, an `if` or a `case` in markup is a
  step of its own (its key, or its arm). Two elements of one path are thus the element
  `browser-inline` keeps across the dispatch, never another one that took its place. The arm step is `browser-inline`'s contract, not Elm's: a switch of arm tears the shown
  arm down and makes the other (`browser-inline.md` §8.2, *A branch region*; §9 for a `Show`'s
  key), where Elm's virtual DOM would reuse an element of the same tag at the same place. The
  carry is no comparison: no value is compared, and no write is skipped. Without it every page
  with a text field would differ on the first keystroke.
- **Restoring fires nothing.** Putting the focus, a selection, a value, a scroll offset or `open`
  back can make the host fire events (`focus`, `focusin`, `select`, `input`, `scroll`, `toggle`,
  and in a real browser a later `selectionchange`). The runtime restores the host's state with a
  latch set, and **every** event that reaches one of its listeners while the latch is set — of any
  name, not only those — is the runtime's own and is dropped; an event the host queues for later
  (`toggle`, `selectionchange`) is dropped by a second latch the runtime holds until a task it
  queues behind the restore has run; otherwise a view with an `onFocus` would dispatch on
  every dispatch. On `browser-inline` the element is kept and no such event fires, so dropping
  them is exact.
- **Events** are listeners on the elements themselves, one per event the tree names, so an event
  bubbles as the host bubbles it. **A listener finds its handler when the event comes**, not when
  it was added: it holds its element's identity path, and looks up the element of that path in
  the tree shown now, with the same tag, and calls that element's handler for the event, or
  drops the event when there is none. So a click that a button's handler answers, and whose
  dispatch replaced the tree, still reaches the handler of the `<section>` around the button when
  it bubbles on through the old nodes, with the message the current view made — the model the
  button's message wrote. That is reading the message at the event (`browser-direct.md` §15 Q1,
  decided in §16; its observable case is bubbling, §15 as amended for S1), reached without a
  comparison. An event on a path the current view no longer has — Chrome's blur of a focused
  element that leaves the page — is dropped here and is a message on `browser-inline`; happy-dom
  fires no such event, so the gates' run (§7.2) never meets it.
- **`stop`.** The runtime exports `run` and `stop` (`boundary.md` §9.4.5), as `browser-inline`'s
  does. `stop` stops every live subscription key, closes the program's scope, which cancels its
  fibers, and makes every listener dead; the page stays as it was shown (`browser-inline.md` §3,
  *Stop and defect*; `boundary.md` §9.8.14).
- **Links and the address** (`Tea.application`): `boundary.md` §9.8.13 (c)–(d) and §9.8.17 (b),
  over `Browser.Address`, with the reference's own click listener at the mount.
- **The fuzz hook.** A `--fuzz` build of the platform sets `globalThis.__beniFuzz = {
  send(program, msg), programs: 1 }` at the mount, the object a `--fuzz` build of
  `browser-inline` sets (`browser-inline.md` §8.3, amended 2026-12-10). `send` enters the
  dispatch guard as an event's message does. The flag is needed for more than the hook: it makes
  every constructor of the message type a root of reachability (`Emit.zig`, `withFuzzRoots`), so
  a value message of a constructor nothing builds still has its `update` arm.

The runtime has no render loop and no microtask flush: one dispatch, one view.

*Amended 2026-12-11 (the platform slice, #2804), points of §3, this section and §5 as built:*

- **`stop` takes the program's nodes out of the page**, as `boundary.md` §9.4.5 says of every
  runtime's `stop` ("the program's root node is removed from the document"); the point above,
  "the page stays as it was shown", contradicted it and is withdrawn. A defect leaves the page as
  it was shown.
- **A queued event of the restore.** The second latch above is built narrower: the restore
  remembers each `<details>` and `<dialog>` whose `open` it gave back, and drops the next
  `toggle` of that element alone. `selectionchange` fires at the document, where the view has no
  listener, so nothing needs to drop it.
- **Links** are `Browser.Address`'s link listener (`requests`), which `Browser.Navigation`'s
  `onUrlRequest` subscribes to, as on `browser`: shared, as §3 names `Browser.Address`; there is
  no click listener of the reference's own.
- **The listeners a subscription or a command adds** through `Listen` enter the reference's
  guard: the runtime binds its entry (`Listen.withEntry`) while it makes the subscription set and
  while a listener of `hear` is added, and fiber turns enter it through `Task.onTurn`.
- **A selection goes over** when the control's value did not change, and, for the focused
  control, when it did, clamped to the new value — the decided rule for a kept control
  (`browser-inline.md` §8.2, `backend.md` §15.3, *The caret survives a write*). An unfocused
  control whose value the view changes has its caret where the host puts it, at the end, as a
  kept one would.
- **§5 (5) includes the drop** that `browser-inline.md` §3 (amended 2026-11-23, *A value*) decides
  with it: a subscription's value queued behind the dispatch that stopped its key is dropped when
  its turn comes (`SubscriptionQueuedStop`); `browser-tea` delivered it.
- **§3's lists, as built** (`tests/platforms/reference/zig/root.zig`, `allowed`): three names
  beyond §3's — `Tree.itemsOf`, an element's own attributes and events; `Context.extractor`, the
  vocabulary's `via` reader, which reads an event's payload as the program's type names it; and
  `Context.start`, the start data that tells the runtime a build is `--fuzz`. The check also
  refuses a call through the interface's types or through a name bound to `cx` or `tree`, the
  interface module's own functions (`numberText`, so a number constant is printed by the
  runtime's `String`, as a dynamic one is), and a read of a field that carries an analysis fact
  (`reads`, `inputs`, `lets`, `captures`, `selector`, a hole's `call`, `impure`, …).
  *Amended 2026-12-11 (the merge into the ownership checker's branch, #2585):* that branch's interface fields
  `keeps_let`, `reads_handler_at_event` and `evaluates_hole_once` (`boundary.md` §9.4.8), and their
  module-level defaults `keepsEveryLet`, `keepsEveryHandler`, `evaluatesNoHoleOnce` and
  `keepsNoLet`, are denied too: they are what a grouping lowering tells the ownership checker of the
  values it keeps, and the reference sets none, so the checker reads it on the side that refuses.
- **What is shared on purpose, named:** `safeUrl`'s pattern is `backend.md` §15's definition (Elm's
  rule), not a mechanism, so the reference writes that pattern; and a turn of the fiber scheduler
  enters the guard as a `Listen` listener does, running at once inside a dispatch and running
  after a stop so that finalizers run (`boundary.md` §9.4.5, §9.8.14).
- **A root's nodes are a step of their own**, named by the root's site, so two roots that yield the
  same element at one place are two elements.

*Amended 2026-12-11 (the run slice, #2804): what the first run of every page found in the
reference, each point a normative document's.*

- **An event on an element the view no longer has is delivered**, with the handler that element
  was built with: `browser-direct.md` §4.2 decides it ("a row's event reaching a row the same
  dispatch detached ... is **delivered**, with the item the row showed ... as Elm delivers it"),
  and `browser/inline/DetachedRowEvent`, `DetachedArmEvent` and `BlurBetweenHandlers` pin it.
  The point above that dropped such an event is withdrawn. An element of the path that is still
  shown answers with its current handler, as before.
- **Only a control's `value` and `checked` go over**: an HTML `<input>`, `<textarea>` or
  `<select>`, as the point above says ("the `value` of a control"). An `<output>`'s `value` is
  its text and an `<option>`'s its label, which the view writes; carrying them showed the old
  text (`browser/inline/Counter`).
- **The focus goes to a disabled element too**, as §4's carry says of every element: the focus
  goes from the old element to the new one of the same path. A host refuses `focus()` on a
  disabled element, so the new one takes it with `disabled` lifted for the call and given back;
  it is then where the kept element of `browser-inline` is, and whatever the host's focus fixup
  does to the one it does to the other. Not a change of meaning: an implementation of §4's carry
  that the first run found incomplete (`browser/inline/Counter`).
- **A file control's `value` is not written**: the host shows none a page writes, and a write of
  one that is not empty throws (#2020, `browser/inline/FileInputLiteral`).
- **A `<select>`'s `value` is written again once the select is in the page.** happy-dom selects
  a select's first option when the select enters the document, which the HTML standard does only
  when an option is inserted; the second write changes nothing in a browser.
- **A worker's defect** stops the page through the emitter's bridge to `Browser.Worker`: the
  runtime declares `workerStop` (the defect stop) and `workerStopped` (the line for cleanups cut
  short), as `browser-inline`'s does (`workers.md` §7).
- **The fuzz hook's start data reaches every `--fuzz` build.** The emitter calls the runtime's
  `start` only for a build whose markup imports the runtime, which markup of elements and text
  alone does not; a `--fuzz` build's lowering imports `start` itself.

## 5. The command and subscription table

`browser-tea`'s `Tea.beni` table — `perform`, `keyed`, `keyedNow`, the four policies, `Cmd.map`'s
segments, `cancel`, `cancelAll`, the subscription diff `settle` — copied into the platform's
`Tea.beni`, with its `Browser.hosted` replaced by the runtime's mount (§4). These changes are made
to the copy, each because a normative document decides the point and `browser-tea` contradicts it;
nothing else of the table changes:

1. **`Queue` keeps every body under the path**, not only the new one (#2627 point 1;
   `boundary.md` §9.8.2, `browser-inline.md` §4, amended 2026-11-23).
2. **`Cmd.cancelAll` takes only the paths longer than its prefix**, not the parent's key equal to
   the segment (#2627 point 2; same sections). *(Amended 2026-12-31: `browser-tea` has the
   changes of points 1 and 2 too, so the copy and it agree there.)*
3. **A body that never waits runs in the dispatch**, after the view is put in place, in item
   order, and a body that may wait is spawned there *(amended 2026-12-27, #3255: at `update`,
   below)* and first runs at the scheduler's next turn
   (`browser-inline.md` §4, `boundary.md` §9.8.4, amended 2026-10-17). `Cmd.afterRender`'s body
   runs as a body that never waits: the page is in place when the dispatch reaches it
   (`browser-inline.md` §4, amended 2026-11-10).
4. **The subscription set is made in every dispatch**, after the view and before the command,
   since every dispatch renders (`browser-inline.md` §3, amended 2026-11-23): a key that left is
   stopped in the dispatch that wrote the model it left.
5. **A subscription's value is applied at once**, in a dispatch of its own or queued behind the
   running one, not held for the scheduler; a listener a diff adds is added in a microtask the
   diff queues, inside the guard; keys arrive in the order of their first declarations, not in key
   order (`browser-inline.md` §3, amended 2026-11-23, *Where `browser-inline` differs from
   `browser-tea`*).

*Amended 2026-12-27 (#3255): the order in which a dispatch spawns its fibers.* The copy keeps
`browser-tea`'s order, which the points above did not name. `update` returns the command, and its
bodies that may wait are spawned at once, in item order, before the view and the subscription
diff. The diff then spawns the fibers of the keys it starts. So within a dispatch the command's
bodies first run before the new keys' bodies. When a command's timer and a key's timer fall due at
the same instant, the command's message comes first. Point 4's "before the command" is about when
the set is made and a key that left is stopped, not about this order. `browser-inline` follows
the same order (`browser-inline.md` §4, amended 2026-12-27).

Where the documents are silent, the copy does what `browser-tea` does, and a difference the run
finds there is a question for a reader, not a reason to change either side (§7.4). Once
`browser-tea` is deleted (F2), the copy is the only record of what it did on those points: from
then on the reference's `Tea.beni` is that record, and a change to its table needs a section of a
normative document, as the five above have.

## 6. The `reference` lowering

`tests/platforms/reference/zig/`, against `beni_markup` as any lowering outside beni's tree is
(`boundary.md` §9.5), at the interface version the platform slice finds current. A *value*
lowering: `root` returns an expression that builds a plain tree, and the markup primitives (`text`,
`map`) are exports of the markup runtime, `Reference`.

The tree's nodes are JavaScript arrays the runtime alone reads:

| Markup | Node |
|---|---|
| an element | its namespace, tag, attributes (name, class of value, value), events (name, form, handler value), children |
| text, a text hole | a text node of the value as the vocabulary prints it |
| an `Html` hole, `Maybe (Html msg)`, a list of `Html msg` | the value's nodes, in place |
| a fragment | its children, in place |
| a component | the call's value, in place |
| `For` | each item's row, in order, each marked with its key (keyed) or its index |
| `Show`, an `if` or `case` in markup | the arm the value chooses, marked with its arm or key |
| `Html.map f h` | `h`'s nodes under a tagger `f`, which every handler below composes |

What an attribute writes — an attribute or a property, a `Bool` attribute present or absent, a
class or style list, a URL made safe — is the `html` vocabulary's row and `boundary.md` §9.9's,
read from the tree's facts, the same facts every lowering reads. The lowering reads the tree only:
its kinds, its strings, its values (`Context.value`) and its rows; never a fact §3 names.

What it does not compile yet is refused at the construct with the text *"the reference lowering
does not compile … yet"*, and the page that holds it is listed (§7.5) with the construct named.
When the run lands, it compiles every construct a `browser/inline/` page holds that day.

*Amended 2026-12-11 (the lowering slice, #2804), as built:*

- **`For`** (`language.md` §11.9): the runtime's `rows` makes each row a step of its own. By
  position, the step is the row's index. By key or by reference, the step is the key's type and
  text and its rank among the items whose key is equal, so two items of one key are two rows,
  matched by rank as §11.9 says. An empty list shows the fallback, which is an arm of its own.
- **A keyed `Show`** (`language.md` §11.18): the body is an arm whose step is the key — the key
  function's answer, or the value itself by identity, where an object's identity is a number given
  the first time it is seen. So a new key is a new body, and the fallback is an arm of its own.
- **A class list** gives the element exactly the classes whose entry is `True`, each once, in the
  order first listed, and no `class` attribute when there is none. **A style list** sets each
  property with `style.setProperty`, and an empty value removes it (§11.19). **A quoted attribute**
  is a plain attribute, made safe when it is a URL (§11.5). **A `raw` attribute** is written
  through its property (`innerHTML`) after the element's children. The lowering does not claim
  Trusted Types, so a project that sets `"trustedTypes"` is refused for it, and its pages are
  listed (§7.5).
- **What the reference does not do: a fallback evaluated only while shown.** `language.md` §11.18
  (amended 2026-11-24) evaluates a `For`'s or a `Show`'s `fallback` only while it is shown. A value
  lowering receives every value of a root already evaluated (`Context.value`), and the interface
  gives laziness only through the program hook §3 denies. So the reference evaluates the fallback
  at every render. A page whose fallback has an effect or a defect when it is not shown
  (`ShowFallbackThrows`, `FallbackShownOnly`) is listed in `no-oracle.txt` with this reason, until
  the interface gives a value lowering a lazy value.
- **An element's namespace is the one the HTML parser gives it where it stands** (`boundary.md`
  §9.9 (f), (g)), as a `browser-inline` template is parsed: inside an `<svg>` an element is SVG's
  but in a `<foreignObject>`, `<desc>` or `<title>`; inside `<math>` it is MathML's but in a
  text integration point (`mi`, `mo`, `mn`, `ms`, `mtext`) or an `<annotation-xml>` whose
  `encoding` is HTML's, where it is HTML's; an `<svg>` or `<math>` starts its own. The top of a
  root takes its row's namespace, as a template parsed alone does. *Amended 2026-12-11 (the run
  slice): the row's namespace alone made an SVG `<title>` an HTML one (`SvgShapes`).*
- **A handler written as a literal** (`onClick={5}`) is a constant of the tree, its message that
  value. *Amended 2026-12-11 (the run slice).*
- **`NaN` as a `Show` key** remounts at every render, as §11.18's "not identical (`===`)" says. As
  a `For` key it is one key, ranked as any other (`RekeyNaN`).

*Amended 2026-12-26 (#3243): when rows are made.* The runtime's `rows` and `show` call the row
function and the body as the tree is built, after every value of the root is evaluated, so a
later value that throws throws before any row of that render runs. `browser-inline` made rows in
document order, which logged a pass's rows before such a throw. The reference's order is kept: it
is how a value lowering builds, and `language.md` §6 (amended the same day) makes rows and a
`Show`'s body after the markup's other values, as a call in markup is. `browser-inline` moved to
it (`browser-inline.md` §8.2, *Evaluation order*, amended 2026-12-26); the oracle's rule for a
failure is unchanged.

## 7. The differential run

### 7.1 The builds

For each `browser/inline/` page: side **a** is its `browser-inline` development `--fuzz` build by
the safe compiler, the one its value-fuzz case already makes (D1); side **b** is a development
`--fuzz` build of the same sources by the test compiler (§2) with `--platform=browser-reference`.
The message types side a's dump lists are sent to both. The two compilers are one source tree,
differing by the platforms compiled in, so a message's development representation is one value
on both. The message types are the program's own, so both sides have every constructor the dump
lists; a value side b cannot take — its `update` throws, or a constructor is missing — is a
difference of the step like any other, never a skip. A project whose own platform layers on
`browser-inline` is built for side b from a copy
whose layer names `browser-reference` instead. A layer that cannot be retargeted is listed
(§7.5): one that imports `Inline` or declares a lowering of its own, and one that reaches into
`browser-inline`'s way of writing the page — the `Probe` layers that wrap
the mount node's `cloneNode`, into whose copy `Inline` parses the page (`ArmListenerHidden`,
`HelperEventDetached`, `HelperEventInner`; *amended 2026-12-31*: they wrapped
`insertAdjacentHTML`), `HelperEventHidden`, and any such found later.

### 7.2 What is played

The page fuzzer (`tests/browser/fuzz.mjs`, `browser-direct.md` §8.3), under happy-dom, in the
gates' length (`browser.gate_seeds`, `gate_steps`): seed 1, thirty actions — view events, host
events and messages as values. Chrome runs no fuzz (the owner, 2026-11-09, #2340).

Before the seed, the page's own `.steps` script is played on both sides as a sequence of its own,
so every page's scripted behaviour is compared too. `fuzz.mjs` reads only a script's answers and
setup today; the run slice adds this mode. Of the script's steps (`tests/corpus/README.md`):

- **setup steps** (`element`, `url`, `store`, `selection`, `file`, and a `fullscreen` mode before
  the load) set both pages up before the load, as the driver does;
- **actions** are played on both: the view events (`click`, `dblclick`, `press`, `input`, `set`,
  `type`, `insert`, `select`, `key`, `focus`, `blur`, `pointer`, `drag`, `mouse`, `event`,
  `detail`), the host (`advance`, `frame`, `respond`, `fail`, `socket`, `hash`, `back`,
  `forward`, `fullscreen`, `posted`) and `stop`. A `respond <n>` answers the `n`-th request each
  side made: when the sides made their requests in another order, the log already differs, which
  is a finding;
- **probes of an implementation** are not played: `listeners`, `timers`, `sockets` and `frames`
  count what one runtime holds (its listeners, its timers), which differs between any two correct
  runtimes; `location`, `title` and `storage` print what §7.3 compares anyway;
- **expectations** (`throws`) are not played: the errors each step threw are compared (§7.3).

A step kind the list does not name fails the run until the run slice places it in one of these
groups, in this document.

*Amended 2026-12-11 (the run slice, #2804): the kinds the list above did not name, placed.*

- **`click-wait`** is an action, a click whose step waits until a selector's text is the one it
  names (the `Worker` pages), as the driver plays it.
- **A setup step after the load** (`element`, `url`, `store`, `selection` and the prerender
  edits `inject`, `retag`, `remove`, `retext`) is an action: the driver plays it as a step of
  its own there, so the run does too.
- **`early` and `fresh`** are not played: they act on the page the build wrote, which the fuzzer
  does not open (it mounts on an empty body, as D1's fuzz does). No `browser/inline/` page has
  one.
- **`throws load`** is an expectation: not played; the load's errors are compared as every step's
  are.
- **`flush`** is in no group: `browser-inline` has no render loop to flush (`plans/966-port.md`
  §5, Q3), and no `browser/inline/` page has one, so a page that brought one back would fail its
  run.
- **`type`** is played as the driver plays it, one task per character, the page settling after
  each but the last.
- **The steps after a `throws` step are played**, as the driver plays them: once both sides
  threw, the body is each side's own (§7.4's crash screen) and is not compared again, and the rest
  is. **A step that cannot run on the `browser-inline` side is a fault of the run**, never an
  agreement of two sides that both skipped it.
- **A page whose page case runs in Chrome only** (`_expected.chrome-only`: happy-dom has no
  `Worker`) has its script not played: its steps wait for what happy-dom cannot do. Its seed is
  played, as D1's value fuzz plays it.

### 7.3 What is compared

After the load and after every action, the fuzzer's views (`fuzz.mjs`, *Comparing*): the errors
thrown, whether the step could run, the whole log, `document.title`, `location.href`, both
storages, the body, and the properties the body does not print — with one change: the body of each
side is compared in **normal form**:

- an empty text node and a comment are dropped;
- adjacent text nodes are joined;
- an element's attributes are sorted by name.

Those three are how a lowering writes the page (`<!---->` anchors, the split text of a template's
holes, the order a template's attributes are written in), not what the page is: the plan's
*form only* comparison (`plans/966-port.md` §2.2, §6). Nothing else is normalised. The focus, the
selection and a control's `value` and `checked` are compared, because §4 carries them by identity.

*Amended 2026-12-11 (the lowering slice, #2804): two more rules of form, from the language's own
words.* `language.md` §11.19 says a class list's "order carries no meaning" and that an element
"has exactly the classes whose entry is `True`", and a style list sets properties one by one. So
the normal form also:

- compares a `class` attribute as the set of its names, and a `class` with no name as no
  attribute (a kept element whose classes were all toggled off keeps `class=""`, a new one has
  none);
- compares a `style` attribute as the map from each property to its value, and an empty one as no
  attribute.

Nothing else is added: a class name or a property's value that differs is still a difference.

*Amended 2026-12-11 (the run slice, #2804): the style map is the host's.* A `style` is compared
as the declaration the host parsed from it, each property the element's `style` lists with the
value and priority the host gives it, not as its text: one value written two ways — `margin: 0
auto` as attribute text by a template, through `style.setProperty` by the reference, which the
host keeps as `0px auto` — is one value (`browser/inline/BikeWars`). A value the host parses
otherwise is still a difference.

### 7.4 What is not compared, and why

- **Move order** (`direct-rewrite.md` §8, D7: LIS replaces `browser-tea`'s move order). The
  fuzzer never looks at it.
- **Keyed identity**, the sameness of a node across dispatches. The fuzzer never looks at it; what
  identity *does* — the focus staying on a moved row — is compared, through §4's carry.
- **The body once both sides threw**: a crash screen is each side's own (`crash: own`); the errors
  are compared.
- **A page's log, where its `view` or a `let` of it writes one.** `browser-inline` runs a `view`'s
  code in the passes that write what it reads (`browser-inline.md` §8.2, amended 2026-11-23), the
  reference once per dispatch, so the count of such lines is no contract. Such a page is listed
  with `(log <pattern>)` (§7.5): the log lines that match the pattern — the lines its `view`
  writes, and no others — are not compared; the rest of its log (requests, prevented defaults,
  links followed, `(stopped)`, every line of `update` and the commands) and everything else are.

Nothing else is ignored. A difference the run finds is a **finding**: an issue `Part of #966`
naming the page and the seed, and the page listed with that issue until it is fixed. The
comparison is never loosened to make a page agree, and the reference is never changed to agree
with `browser-inline` unless a normative document says the reference is wrong; then the document
is named in the commit.

### 7.5 The list

`tests/corpus/browser/inline/no-oracle.txt`, fail-closed and stale-checked as `no-fuzz.txt` is
(`tests/corpus/README.md`): `<page>: <reason>` takes a page out of the run; `<page> (log
<pattern>): <reason>` takes out only its log lines that match the pattern (a JavaScript regular
expression, handed to the fuzzer's `ignore`). The pattern is anchored (it begins with `^`) and
names the view's own line, not a prefix another line shares; the case reports how many lines it
took out on each side, so a pattern that takes too much is seen; and a pattern that matches no
line of either side's run fails the case, so it cannot outlive what it was written for. Every reason names a decision,
a section or an issue. A page in `no-fuzz.txt` is out of this run too, for the reason given
there. Every other `browser/inline/` page is in it.

## 8. In the gates, and the budget

The run is part of each page's value-fuzz case, which already builds side a and dumps the message
types: it adds one build by the test compiler and a second fuzz spec, played in the same Node
process. A page in `no-value-fuzz.txt` gets a case of its own for the oracle. A case's digest is
its two builds' output, its spec and the Node version, as every fuzz case's is, so a warm gate
builds both sides and runs no Node; a change to the platform, the lowering or the runtime runs
every page once.

*Amended 2026-12-11 (the run slice, #2804): the case of a page with no value-fuzz case.* It builds
side a (the development `--fuzz` build) and side b, and plays the page's script and seed 1 with no
message as a value: what keeps such a page from the value fuzz is a dump that lists no program
(#2872) or a message no button sends that throws a host error (`ScriptedFetch`), and a run of view
and host events meets neither. Its report names it `[oracle]`. *Amended 2026-12-31 (#2872):* the
dump finds every page's program now. What is left is the second reason and a page that stops at its
load by design (`DefectAtLoad`).

D1 measured the value-fuzz case's two builds and dump at +100 to +126 s of CPU over the gates; the
oracle adds about half of that again. The run slice measures `zorg build gates -j2` before and
after, warm and cold, reports both, and keeps every case within the test budget `write-tests` states: a
case over it is split as that skill says, never given a longer hang guard. **The limit:** the run
adds at most 10% to the warm gates' CPU time measured on `master` the same day; over that, the
slice shrinks or splits its cases before it lands, and does not drop pages to fit.

## 9. The slices

Each is one pull request, green on its own, in this order:

1. **The platform**: the manifest, `Browser`, `Tea` with its table (§5), `Browser.Navigation`,
   the runtime (§4), the lowering for elements, text, text holes and events, the test compiler
   that carries it and the walker's path to it (§2), the allow-list check of §3, and a handful of
   pages under `tests/corpus/browser/reference/`
   with goldens a person read against the normative sections, never against `browser-inline`: a
   counter; a keyed command under each policy; one page per change of §5 (a `Queue` chain that a
   `Restart` cancels whole, a child's `cancelAll` beside the parent's key of the same segment, a
   body that never waits running in the dispatch, a subscription value applied at once and a key
   stopped in the dispatch that wrote it, keys arriving in declaration order); a text field whose
   focus and caret survive a dispatch; a click that bubbles through a tree its dispatch replaced.
2. **The lowering**: every construct of §6 the `browser/inline/` pages hold, each with a
   `browser/reference/` page.
3. **The run**: §7 and §8 over every `browser/inline/` page, `no-oracle.txt` with its reasons,
   an issue per finding, the gate time before and after; `Closes #2804`.

**After D2**, a slice that teaches `browser-inline` a construct the reference does not compile
teaches the reference too, in the same pull request, or lists the pages that hold it with the
slice's issue. A page is never left out of the run because the reference was not updated.

## 10. What the oracle cannot see

- A defect in what both share (§3): the checker's markup tree, `browser-base`, `core/`, the
  emitter. The `run/` corpus, the checker's own fixtures and the base's pages cover those.
- A difference only Chrome shows: the run is happy-dom's.
- A defect in release: the run compares development builds. D1's fuzz compares each page's
  development build with its release build, so a release defect is caught there.
- How a page's text is split into text nodes, and where the comments are: the normal form (§7.3)
  joins and drops them. The text itself is compared, so a hole that is not written shows; a split
  in another place, which no user and no program reads, does not.
- A behaviour no page and no seed reaches. `zorg build fuzz`'s sweep (`BENI_FUZZ_SEEDS`) plays the
  oracle with fifty seeds as it plays D1's pairs.
