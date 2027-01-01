//! The `inline` program lowering (docs/design/browser-inline.md): a program
//! of The Elm Architecture is compiled, not run, into the output tea-inline
//! writes (`../reactivity-research/frameworks/tea-inline/`). Where a program
//! constructor is called, the compiler hands this lowering the program, and
//! the lowering returns its **mount**, a function of the mount node that
//! `Inline.run` calls inside the dispatch guard:
//!
//!     (root) => {
//!       let model = init;
//!       const box = root.cloneNode();
//!       box.innerHTML = "<div><output></output><button>+1";
//!       const n = box.lastChild;
//!       own(() => { n.remove(); });
//!       const E = n.querySelectorAll("*");
//!       const table = [[[]]];
//!       entry(() => { text(E[0], `${model.count}`); }, table[0][0]);
//!       on(E[1], () => { model.count = model.count + 1; pass(table[0][0]); });
//!       first();
//!       root.append(n);
//!     }
//!
//! The view's static markup is one HTML string, parsed once apart from the
//! page, with the end tags HTML makes optional left out, and put after the
//! mount node's children once the first pass has run (§8.2); each element code refers to is `E[n]` by document order. A
//! binding is one write guarded by a compare (`text`, `prop`, `when`),
//! grouped into one binding entry per set of read sets, which the runtime's
//! `entry` adds to the bucket of each model path it reads in the program's
//! table (§8.4, amended 2026-10-22). Another module's markup is that
//! module's root factory, which makes its own entries — into another root's
//! buckets too — and wires its events. A key's handler is its arm of
//! `update`, then one synchronous pass of the buckets its writes reach, each
//! entry once (§8.3). What the mount added is undone by the function it
//! registers with `own`, which `stop` runs (`boundary.md` §9.4.5, amended
//! 2026-10-17). Everything this lowering cannot compile exactly is a build
//! error that names its class and what to write instead
//! (`browser-inline.md` §5) — never a fallback.

const std = @import("std");
const m = @import("beni_markup");
const parser = @import("platform_html").parser_table;

pub const lowering: m.Lowering = .{
    .name = "inline",
    .targets = .{ .major = 1, .minor = 55 },
    // A project under Trusted Types gets its templates built and its
    // sinks refused (§8.2, amended 2026-12-11; `boundary.md` §9.4.7).
    .trusted_types = true,
    .runtime = &.{
        // `(f, x, read)`: the dispatch guard, which every entry into program
        // code goes through; `read`, an event's `via` extractor, is called
        // first, even when the send waits (boundary.md §9.8.20 (d), #559).
        .{ .name = "send", .arity = 3 },
        // `(f)`: what undoes the mount, run once by `stop`.
        .{ .name = "own", .arity = 1 },
        // Install a subscription with the renderer's captured event entry.
        .{ .name = "subscribe", .arity = 1 },
        .{ .name = "startWork", .arity = 2 },
        // `(dispatch)`: a program's live subscriptions, none yet, and
        // `(live, dispatch, sub)`: them made the set `sub` declares, for a
        // set that depends on the model (`browser-inline.md` §3, amended
        // 2026-11-23).
        .{ .name = "liveSet", .arity = 1 },
        .{ .name = "settle", .arity = 3 },
        .{ .name = "update", .arity = 1 },
        // `(id)`: the element a program mounts at.
        .{ .name = "root", .arity = 1 },
        // `(⊤)`: the page's unmount (`boundary.md` §9.4.5).
        .{ .name = "stop", .arity = 1 },
        // Modifier effects must also be inert on host-retained stopped nodes.
        .{ .name = "stopped", .arity = 1 },
        // `(cmd, dispatch)`: a command's bodies, queued on the guard to run
        // after the dispatch's write pass (`boundary.md` §9.8.4, as amended
        // 2026-10-17), each message one sends handed to `dispatch`.
        .{ .name = "commands", .arity = 2 },
        // `(dispatch)`: a `--fuzz` build's dispatcher, reachable as
        // `globalThis.__beniFuzz.send(program, msg)` (`browser-inline.md`
        // §8.3, amended 2026-12-10). No other build calls it.
        .{ .name = "fuzzMount", .arity = 1 },
        // The bindings and the listener (`browser-inline.md` §8.2).
        .{ .name = "text", .arity = 2 },
        .{ .name = "prop", .arity = 3 },
        // `(url)`: the value a URL binding writes, `""` for a script URL
        // (§10.5, amended 2026-11-05).
        .{ .name = "safeUrl", .arity = 1 },
        .{ .name = "when", .arity = 2 },
        // `(node, name, flag)` and `(node, name, value)`: a class list's
        // and a style list's entry (§8.2, *A class or style list*,
        // 2026-11-23).
        .{ .name = "toggle", .arity = 3 },
        .{ .name = "style", .arity = 3 },
        // `(node, list)`: a class or style list's whole value (§8.2,
        // amended 2026-12-11).
        .{ .name = "classes", .arity = 2 },
        .{ .name = "styles", .arity = 2 },
        // `(node, name, value)`: a prefixed attribute in no namespace
        // (§8.2, amended 2026-12-11).
        .{ .name = "prefixed", .arity = 3 },
        .{ .name = "on", .arity = 4 },
        // A `For`'s rows (§9, amended 2026-11-23): `(html)` its row's
        // template, and `(parent, end, list, key, make, set)` its rows made to
        // agree with its list.
        .{ .name = "forTemplate", .arity = 1 },
        .{ .name = "forRows", .arity = 6 },
        // `(parent, before, text)`: a text node of a row made and placed.
        .{ .name = "rowText", .arity = 3 },
        // A branch region (§8.2, amended 2026-11-23): `(parent, before,
        // owned)` its state, and `(state, k, make, set)` arm `k` shown and
        // set.
        .{ .name = "region", .arity = 3 },
        .{ .name = "armShown", .arity = 4 },
        // `(state, k, key, make, set)`: `armShown` for a keyed `Show`,
        // which remounts its body when the key changes (§8.2, amended
        // 2026-11-23, *A `Show`*).
        .{ .name = "keyShown", .arity = 5 },
        // `(state)`: the body a `Show` keyed by identity shows made a new
        // one at its next `armShown`, the shown arm's node removed then
        // (§8.2, amended 2026-11-27, *A `Show` keyed by identity*).
        .{ .name = "renew", .arity = 1 },
        // A row whose top is a branch (§9, amended 2026-11-24): `()` a row
        // whose node is an empty comment, which `(row, k, make, set)` makes
        // the node of arm `k`, the old one replaced in the page, and sets.
        .{ .name = "emptyRow", .arity = 1 },
        .{ .name = "rowArm", .arity = 4 },
        // `(row, block, dispatch)`: a value row's block shown as its node
        // (§9, amended 2026-12-10).
        .{ .name = "rowValue", .arity = 3 },
        // `on` for a handler inside eager arms, apart so that a page with
        // none ships neither it nor its arm walk (#874).
        .{ .name = "onArm", .arity = 5 },
        // `(node)`: a piece root's table of elements (§8.4).
        .{ .name = "part", .arity = 1 },
        // The group runner (§8.4, amended 2026-10-22): `(f, bucket)` makes a
        // binding entry, `(bucket)` and `(buckets)` run a write pass, and
        // `(⊤)` the first pass.
        .{ .name = "entry", .arity = 2 },
        .{ .name = "pass", .arity = 1 },
        .{ .name = "passes", .arity = 1 },
        .{ .name = "first", .arity = 1 },
        // `(rows, elements, from, table, at)`: a run of roots mounted
        // through one table (§8.4, amended 2026-10-24).
        .{ .name = "roots", .arity = 5 },
        // The pushed-state loader (§8.4, amended 2026-10-22 and 2026-10-24):
        // `(model, table, key, raw)` a keyed route, `(model, rows, raws)`
        // routes in turn; the `…Planned` pair for rows with copy plans, and
        // the `…Shaped` ones for rows that may hold a shape, which take
        // `validShape` last.
        .{ .name = "load", .arity = 4 },
        .{ .name = "loadAll", .arity = 3 },
        .{ .name = "loadPlanned", .arity = 4 },
        .{ .name = "loadAllPlanned", .arity = 3 },
        .{ .name = "loadShaped", .arity = 5 },
        .{ .name = "loadAllShaped", .arity = 4 },
        .{ .name = "loadShapedPlanned", .arity = 5 },
        .{ .name = "loadAllShapedPlanned", .arity = 4 },
        // The `…Const` ones for shape rows that may hold constants (§8.4,
        // amended 2026-10-24, #946).
        .{ .name = "loadShapedConst", .arity = 5 },
        .{ .name = "loadAllShapedConst", .arity = 4 },
        .{ .name = "loadShapedPlannedConst", .arity = 5 },
        .{ .name = "loadAllShapedPlannedConst", .arity = 4 },
        // The string form (`prerender.md` §4.3): a text as an element's
        // content holds it, one in a `pre`, a `textarea` or a `listing`, and
        // an attribute's value, quoted.
        .{ .name = "escape", .arity = 1 },
        .{ .name = "escapePre", .arity = 1 },
        .{ .name = "escapeAttribute", .arity = 1 },
        // `(root, html, arms, tags)`: the hydrating mount's table, the
        // prerendered page taken over or mounted fresh (`prerender.md` §6).
        .{ .name = "take", .arity = 4 },
        // Input before the takeover (`prerender.md` §6.5): `(at)` the
        // capture script's records taken, before `take`; `(node, kind, f)`
        // a listener added and noted, `on` and `onArm` through it; and
        // `(top)` the records inside the unit taken over handed to the
        // listeners noted.
        .{ .name = "caught", .arity = 1 },
        .{ .name = "listen", .arity = 3 },
        .{ .name = "onTaken", .arity = 4 },
        .{ .name = "onArmTaken", .arity = 5 },
        .{ .name = "deliver", .arity = 1 },
        // `(⊤)`, `(⊤)` and `(title)`: an application's address and key, and
        // a document's title written (§10).
        .{ .name = "address", .arity = 1 },
        // `(address, route)` the `Url` of a route, `(address)` the one a
        // hydrating application's `init` is handed, and `(url)` the page's
        // own address sent after the first render (`prerender.md` §7.3).
        .{ .name = "routeUrl", .arity = 2 },
        .{ .name = "pageUrl", .arity = 1 },
        .{ .name = "arrived", .arity = 1 },
        // `(schema, at)` the value and route a page of a data site holds,
        // and `(schema, text)` the prerender tree's decode of a page's text
        // (`prerender.md` §8.6, §8.5).
        .{ .name = "pageData", .arity = 2 },
        .{ .name = "decoded", .arity = 2 },
        .{ .name = "navigationKey", .arity = 1 },
        .{ .name = "title", .arity = 1 },
        // Markup values (§8.2, amended 2026-12-10): `()` the block of
        // `<></>`; `(parent, before, owned, dispatch)` a hole's state whose
        // value is markup, a `Maybe` or a list of it, and `(state, value,
        // list)` the value shown.
        .{ .name = "valueNone", .arity = 1 },
        .{ .name = "valueSlot", .arity = 4 },
        .{ .name = "valueShown", .arity = 3 },
        // `(slot, value, list)`: `valueShown` that keeps what it shows, and
        // `(slot)`: that shown again, for a value hole that reads nothing
        // (§8.3, amended 2026-12-11).
        .{ .name = "valueAgain", .arity = 1 },
        .{ .name = "valueKept", .arity = 3 },
        // `(state, k, make, set)`: `armShown` that keeps its `set`, and
        // `(state)`: that `set` again, for a branch region that reads nothing
        // (§8.3, amended 2026-12-11).
        .{ .name = "armKept", .arity = 4 },
        .{ .name = "armAgain", .arity = 1 },
        // `(holder)`: a clone of a block kind's template, `{ h }`, its HTML
        // parsed at the first clone and kept as its `t`.
        .{ .name = "valueClone", .arity = 1 },
        // SVG and MathML (§8.2, amended 2026-12-10): `(html)` and `(holder)`,
        // `forTemplate` and `valueClone` for a template whose top element is
        // parsed inside an `<svg>` or a `<math>`, the node its child.
        .{ .name = "foreignTemplate", .arity = 1 },
        .{ .name = "foreignClone", .arity = 1 },
        // Units of several nodes (§8.2, amended 2026-12-10, A5): `(html,
        // wrapped)` a unit's fragment template, `(holder)` a block kind's
        // clone of it, and `(root, fragment)` a `view` of several top-level
        // nodes put at the mount node.
        .{ .name = "fragmentTemplate", .arity = 2 },
        .{ .name = "fragmentClone", .arity = 1 },
        .{ .name = "mountAll", .arity = 2 },
        // `(root, state)`: what a branch or a value at the mount node shows
        // put there after the first pass, and `(node)`: a copy whose custom
        // elements are upgraded (§8.2, amended 2026-12-31).
        .{ .name = "mountHeld", .arity = 2 },
        .{ .name = "imported", .arity = 1 },
        // `(u, parent, before)`: a unit of several nodes' `x`, which moves,
        // removes or searches its range; only such a unit names it.
        .{ .name = "nodesRange", .arity = 3 },
        // Under Trusted Types (§8.2, amended 2026-12-11): `(desc, ns)` a
        // fragment built by DOM calls and its first node, `(holder)` a block
        // kind's clone of one, and `(root, desc, arms, tags)` the takeover
        // with the unit built.
        .{ .name = "built", .arity = 2 },
        .{ .name = "builtNode", .arity = 2 },
        .{ .name = "builtClone", .arity = 1 },
        .{ .name = "builtFragmentClone", .arity = 1 },
        .{ .name = "takeBuilt", .arity = 4 },
        // `(node, markup)`: a `raw` attribute's value written as the
        // element's content (§8.2, amended 2026-12-11, *raw HTML*).
        .{ .name = "rawHtml", .arity = 2 },
    },
    .module = module,
    .root = root,
    .groups = true,
    // A `let` of a root is a `const` of each binding function that reads it,
    // made again whenever that function runs (`bindLets`, D-d), except a
    // memo node of the program's `view`, kept in a slot from one pass to the
    // next (`memos`): every `let` that may be one is said to be kept
    // (`keepsSharedLet`; `boundary.md` §9.4.8, *What a lowering keeps*,
    // amended 2026-12-12).
    .keeps_let = keepsSharedLet,
    // A handler of an element of a `view`'s own markup, reached through
    // elements alone, is read at the event (`readsHandlerAtEvent`).
    .reads_handler_at_event = readsHandlerAtEvent,
    // A hole of a root's own markup, reached through elements alone, is
    // evaluated once in each evaluation of its function (`evaluatesHoleOnce`).
    .evaluates_hole_once = evaluatesHoleOnce,
    // An application's `init` is handed a `Url` and a `Key` made for the
    // call (`address`, `routeUrl` or `pageUrl`; `navigationKey` holds no cell), the
    // `Url` a hydrating mount compares the page's address with being one of
    // its own (`route_url`); `onUrlChange` is handed a `Url` made at each
    // change of the address, and its message goes to `update` once
    // (`boundary.md` §9.4.8, *What a program hook hands*).
    .hands_own = &.{ "init", "onUrlChange" },
    .programs = &.{
        .{ .module = "Tea", .name = "sandbox" },
        .{ .module = "Tea", .name = "element" },
        // `browser-inline.md` §10: an element whose view is a document,
        // and one that owns the page's address too.
        .{ .module = "Tea", .name = "document" },
        .{ .module = "Tea", .name = "application", .routed = true },
    },
    .program = program,
    .piece = piece,
    .placements = &.{
        .{ .module = "Browser", .name = "mountAt", .places = .first },
        // `prerender.md` §7.2: the program prerendered at each route.
        .{ .module = "Browser", .name = "prerender", .places = .prerender },
        // `prerender.md` §8.4: the program of each page's value.
        .{ .module = "Browser", .name = "prerenderData", .places = .prerender_data },
    },
    .places = true,
    .constructs = true,
    .arm_fields = true,
    .effects = .{
        .sub = "Sub",
        .cmd = "Cmd",
        .entry_capture = .{ .module = "Listen", .name = "callback" },
        .command_context = true,
        .after_render = true,
        .keyed = true,
        .update_writers = &.{
            .{ .package = .core, .module = "Task", .name = "withClock" },
            .{ .package = .core, .module = "Task", .name = "withLogContext" },
            .{ .package = .core, .module = "Task", .name = "withScheduler" },
            .{ .package = .core, .module = "Task", .name = "addFinalizer" },
            .{ .package = .core, .module = "Task", .name = "cleanupFiber" },
        },
    },
    .no_markup_values = no_markup_values,
    // A markup root that is a value is a block at run time (§8.2, amended
    // 2026-12-10), and the primitives `Html.text` and `Html.map` make one;
    // `text` is the name of this runtime's text binding.
    .markup_values = true,
    .primitives = &.{
        .{ .name = "text", .runtime = "valueText" },
        .{ .name = "map", .runtime = "valueMap" },
    },
    .prerenders = true,
};

const controlled_for = "a `For` inside a control whose value changes, other than as its only child";

const not_when = "markup held in data or chosen at run time, or a branch whose arms are not each one element or `<></>`";

/// Where a branch region stands (§8.2, amended 2026-11-23): in the element
/// at `parent` (null: the unit's top element), or at the mount node itself,
/// before the element after its hole (`next`) or at the end; or why a
/// region cannot stand there.
const RegionAt = union(enum) {
    /// `marker`: before a comment of its own, made where it stands, since
    /// what follows it is not an element (§8.2, amended 2026-11-24).
    at: struct { parent: ?u32, at_mount: bool, next: bool, marker: bool = false },
    refused: []const u8,
};

// The text of a read by code of a name for a markup root — a helper's
// parameter whose argument is markup, or a helper's `let` that is its
// result when code calls the helper (`browser-inline.md` §8.2, amended
// 2026-12-11): markup values exist, and this read is not one yet.
const no_markup_values =
    \\A limit of the compiler: `browser-inline` writes this markup where a hole shows it, and here
    \\code reads it as a value, which it does not compile yet (`docs/design/browser-inline.md`
    \\§8.2; §5, class 1). Show this markup in a hole, or bind it to a `let` that code reads.
;

/// `Lowering.reads_handler_at_event` (`boundary.md` §9.4.8, *A handler read
/// at the event*): an event of an element that the root's markup reaches
/// through elements and fragments alone, in a root with no `let`. Such a
/// root, of a function named only as a program's `view`, is written in two
/// places: as the page of that program (`program`), and as pieces of
/// another module's program (`piece`), which stand where no `if`, `case`,
/// row or helper's call is around them (`pieceHole`; `RowBuild.namedRow`
/// and `helper` take no other module's function). The element is then in
/// the page's or the piece's own context, with no helper's call around it,
/// so its listener keeps no argument (`Event.captures` is empty), and no
/// arm, row, region or `Show` holds it, so no closure of a render is kept
/// for it (`RowBuild.item`'s `$row.h…`). Its listener evaluates the handler
/// value where the event fires, from the model the page holds then or the
/// piece's holders (`plan`, `pieceMake`, Q1), and the root has no `let` for
/// a memo node to keep (`memos`).
fn readsHandlerAtEvent(tree: *const m.Tree, index: m.Root.Index, item: u32) bool {
    const r = tree.root(index);
    if (r.kind != .expression or r.lets.len != 0) return false;
    // Asked only of an event of an element the root reaches through
    // elements and fragments alone (`Lowering.reads_handler_at_event`):
    // a walk of the root for each event made a page's build quadratic
    // in its events (#3280), so it is the safe build's check.
    if (std.debug.runtime_safety) std.debug.assert(elementsReach(tree, r.node, item));
    return true;
}

/// `Lowering.evaluates_hole_once` (`boundary.md` §9.4.8, *A hole evaluated
/// once*): a hole that the root's markup reaches through elements and
/// fragments alone, in a root with no `let`. Each binding function
/// evaluates the values of its group once in each run, after the `let`s and
/// the helpers' arguments they read, which it evaluates again in that run
/// (`bindLets`, `argsOnce`, §8.2 *Evaluation order*); a branch's arm is a
/// root of its own, whose values run when the branch takes the arm, or for
/// an eager arm only when each is proven pure and total; and no value of a
/// pass is kept to evaluate a hole from at a later one (`keeps_let` is
/// `keepsNoLet`). A `For` row, a `Show` body, a component and its children
/// are not reached: a row keeps what it captured from the render that made it.
fn evaluatesHoleOnce(tree: *const m.Tree, index: m.Root.Index, node: m.Node.Index) bool {
    const r = tree.root(index);
    if (r.kind != .expression or r.lets.len != 0) return false;
    // Asked only of a hole the root reaches through elements and
    // fragments alone (`Lowering.evaluates_hole_once`): a walk of the
    // root for each hole made a page's build quadratic in its holes
    // (#3280), so it is the safe build's check.
    if (std.debug.runtime_safety) std.debug.assert(holeReached(tree, r.node, node));
    return true;
}

/// `Lowering.keeps_let` (`boundary.md` §9.4.8, *What a lowering keeps*,
/// amended 2026-12-12): whether `let` `k` of root `index` may be a memo
/// node (`memos`), kept in a slot of the mount from the pass that computed
/// it to every later one. A memo node is read by several binding functions,
/// directly or through another `let`, or by an event's handler (or a
/// helper's argument the event is in), or by a branch region: so a `let`
/// whose readers (`Tree.letReaders`) are all values of one plain write
/// (`plainSite`) is written by one function in one context and is none;
/// and only the program's own `view` root (`Tree.mayBeProgramView`) has
/// memo nodes. Every other `let` is said to be kept. It is `letUse`'s
/// answer, which `memos` decides its memo nodes from, so the two cannot
/// disagree (#3256).
fn keepsSharedLet(tree: *const m.Tree, index: m.Root.Index, k: u32) bool {
    return letUse(tree, index, k) == .shared;
}

/// What `let` `k` of root `index` may be to the lowering, from the tree
/// alone — the one answer both `keeps_let` (`keepsSharedLet`) and the
/// lowering's memo nodes (`memos`) and reads of it (`Page.readsLet`) come
/// from (#3256).
const LetUse = enum {
    /// Not a `let` of a root that may be a program's `view`: a `const` of
    /// each binding function that reads it, never a memo node.
    not_view,
    /// Every value that reads it (`Tree.letReaders`) is a value of one
    /// plain write (`plainSite`): one binding function, in one context,
    /// evaluates it, and no other value of the page reads it. Never a memo
    /// node.
    one_site,
    /// Anything else: it may be a memo node.
    shared,
};

fn letUse(tree: *const m.Tree, index: m.Root.Index, k: u32) LetUse {
    const r = tree.root(index);
    if (k >= r.lets.len) return .shared;
    // Only the program's own `view` root has memo nodes (`memoOf`): every
    // other root's `let`s are `const`s of the functions that read them.
    if (!tree.mayBeProgramView(index)) return .not_view;
    if (r.kind != .expression) return .shared;
    const readers = tree.letReaders(r.lets.at(k)) orelse return .shared;
    if (readers.len == 0) return .shared;
    // Every reader is a value of one plain write.
    const site = plainSite(tree, r.node, readers[0]) orelse return .shared;
    for (readers[1..]) |v| if (plainSite(tree, r.node, v) != site) return .shared;
    return .one_site;
}

/// The one write of the page that reads value `v`, in the context of the
/// root's own markup, when no event, region or helper's markup reads it:
/// a dynamic attribute (its item), a text hole, an `html` hole that holds
/// no branch and no lambda (a value written whole, never a region), or a
/// hole's call of another module's function (a piece or a value, never a
/// context of the page), whose callee and arguments are read by that one
/// write — of
/// a node `n` reaches through elements and fragments alone. Null: none.
fn plainSite(tree: *const m.Tree, n: m.Node.Index, v: m.Value.Index) ?u64 {
    switch (tree.kind(n)) {
        .element => {
            const e = tree.element(n);
            for (tree.itemsOf(e.items), 0..) |it, i| {
                if (it.kind == .attribute and it.value.kind == .dynamic and it.value.dynamic == v) return (@as(u64, 1) << 32) | @as(u64, e.items.start + i);
            }
            for (tree.childrenOf(e.children)) |c| if (plainSite(tree, c, v)) |site| return site;
            return null;
        },
        .fragment => {
            for (tree.childrenOf(tree.fragment(n).children)) |c| if (plainSite(tree, c, v)) |site| return site;
            return null;
        },
        .hole => {
            const h = tree.hole(n);
            const site: u64 = @backingInt(n);
            if (h.call) |call| {
                if (tree.valueShape(h.value).own_call) return null;
                if (call.callee == v) return site;
                for (0..call.args.len) |i| if (call.args.at(@intCast(i)) == v) return site;
                return null;
            }
            if (h.value != v) return null;
            return switch (h.kind) {
                .text_string, .text_number, .text_char, .text_bool => site,
                .html, .maybe_html, .list_html => if (!tree.valueShape(v).branch and !tree.valueShape(v).lambda) site else null,
                _ => null,
            };
        },
        else => return null,
    }
}

/// Whether hole `hole` is a child that `n` reaches through elements and
/// fragments alone.
fn holeReached(tree: *const m.Tree, n: m.Node.Index, hole: m.Node.Index) bool {
    const children = switch (tree.kind(n)) {
        .element => tree.element(n).children,
        .fragment => tree.fragment(n).children,
        else => return false,
    };
    for (tree.childrenOf(children)) |c| {
        if (c == hole and tree.kind(c) == .hole) return true;
        if (holeReached(tree, c, hole)) return true;
    }
    return false;
}

/// Whether item `item` is on an element that `n` reaches through elements
/// and fragments alone.
fn elementsReach(tree: *const m.Tree, n: m.Node.Index, item: u32) bool {
    switch (tree.kind(n)) {
        .element => {
            const e = tree.element(n);
            if (item >= e.items.start and item < e.items.start + e.items.len) return true;
            for (tree.childrenOf(e.children)) |c| if (elementsReach(tree, c, item)) return true;
            return false;
        },
        .fragment => {
            for (tree.childrenOf(tree.fragment(n).children)) |c| if (elementsReach(tree, c, item)) return true;
            return false;
        },
        // A hole (an arm, a helper's call, another module's pieces), a
        // `For`, a `Show`, a component: the handlers below it are kept.
        else => return false,
    }
}

fn module(cx: *m.Context, tree: *const m.Tree) m.Error!void {
    _ = cx;
    _ = tree;
}

/// A markup root that is a value — markup a program holds in a name, passes
/// or returns, which no hole enters in place — evaluated where it stands
/// (§8.2, amended 2026-12-10, *A markup value at run time*): a block, which
/// the hole that shows it writes into an instance of its kind.
fn root(cx: *m.Context, tree: *const m.Tree, index: m.Root.Index) m.Error!m.Expr {
    const js = cx.js;
    const r = tree.root(index);
    if (r.kind != .expression) return later(cx, r.node, "markup held as a value here");
    var top = r.node;
    if (tree.kind(top) == .fragment) {
        var nodes: std.ArrayList(m.Node.Index) = .empty;
        try flatten(cx.arena, tree, top, &nodes);
        if (nodes.items.len == 0) return js.call(try js.name(try cx.runtime("valueNone")), &.{});
        const one = nodes.items.len == 1 and switch (tree.kind(nodes.items[0])) {
            .element, .text, .component => true,
            else => false,
        };
        if (!one) {
            // A unit of several nodes, or of one that is not written in
            // place: a block of a kind of its own (§8.2, amended
            // 2026-12-10, *A unit of several nodes*).
            var page: Page = .{ .cx = cx, .tree = tree, .p = &no_program, .index = index, .block = true };
            return page.blockValue(index, .{ .nodes = nodes.items });
        }
        top = nodes.items[0];
    }
    switch (tree.kind(top)) {
        .element => {},
        .text => return js.call(try js.name(try cx.runtime("valueText")), &.{try js.string(tree.string(tree.text(top).text))}),
        // A component, its call made where the value is (§8.4, amended
        // 2026-12-10, A3).
        .component => return componentRootValue(cx, tree, index, top),
        else => return later(cx, top, "this markup held as a value"),
    }
    var page: Page = .{ .cx = cx, .tree = tree, .p = &no_program, .index = index, .block = true };
    return page.blockValue(index, .{ .element = top });
}

/// A markup value whose top node is a component (§8.4, amended 2026-12-10,
/// A3): the component's call, made where the value is. A root whose values
/// the lowering evaluates (`cx.grouped`) makes it in a function called at
/// once, its inputs and `let`s bound first, as `Page.blockValue` does.
fn componentRootValue(cx: *m.Context, tree: *const m.Tree, index: m.Root.Index, top: m.Node.Index) m.Error!m.Expr {
    const js = cx.js;
    if (tree.component(top).children_nodes.len != 0) return later(cx, top, "a component with children between its tags, held as a value");
    if (!cx.grouped(index)) return cx.componentCall(top, null);
    var page: Page = .{ .cx = cx, .tree = tree, .p = &no_program, .index = index, .block = true };
    const r = tree.root(index);
    const blk = try js.block();
    const inputs = try cx.arena.alloc(m.Name, r.inputs.len);
    for (inputs, 0..) |*x, k| {
        x.* = try cx.fresh("input");
        try js.constant(blk, x.*, try cx.value(r.inputs.at(@intCast(k))));
    }
    try cx.bindInputs(index, inputs);
    defer cx.unbindInputs(index);
    for (0..r.lets.len) |k| {
        const lv = r.lets.at(@intCast(k));
        try cx.rootValues(blk, index, &.{lv});
        const name = try cx.fresh("let");
        try js.constant(blk, name, try cx.value(lv));
        try cx.bindLet(index, @intCast(k), name);
    }
    try cx.rootValues(blk, index, try page.componentReads(top));
    try js.@"return"(blk, try cx.componentCall(top, null));
    return js.call(try js.arrow(&.{}, blk), &.{});
}

/// The class-1 refusal (`browser-inline.md` §5): a limit of the compiler, a
/// construct this platform does not compile yet, and what to write instead.
fn later(cx: *m.Context, n: m.Node.Index, what: []const u8) m.Error {
    const message = std.fmt.allocPrint(cx.arena,
        \\A limit of the compiler: `browser-inline` does not compile {s} yet
        \\(`docs/design/browser-inline.md` §5, class 1). Write the `view` without it.
    , .{what}) catch return error.OutOfMemory;
    return cx.notImplemented(n, message);
}

/// The class-4 refusal (`browser-inline.md` §5): a limit of the compiler
/// that no slice of the plan has yet in its area.
fn limit(cx: *m.Context, n: m.Node.Index, what: []const u8) m.Error {
    const message = std.fmt.allocPrint(cx.arena,
        \\A limit of the compiler: {s} (`docs/design/browser-inline.md` §8.7; §5, class 4). The
        \\program is valid: write the part this names another way.
    , .{what}) catch return error.OutOfMemory;
    return cx.notImplemented(n, message);
}

/// What an element `n` named `name` may not hold, refused before it is
/// written (`browser-inline.md` §8.2, amended 2026-12-11): under Trusted
/// Types, markup that would reach a sink however it were lowered —
/// `trusted_types_sink`, with the `dom` lowering's texts (`boundary.md`
/// §9.4.7) — and anywhere, a `raw` attribute beside children, which its
/// content replaces (`markup_restructured`, as on `browser`).
fn elementSinks(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index, name: []const u8, e: anytype) m.Error!void {
    var raw = false;
    // `createElement` lower-cases an HTML name, so `<sCript>` is a script.
    if (cx.build.trusted_types and std.ascii.eqlIgnoreCase(name, "script"))
        return trustedSink(cx, n, "a `<script>` element runs its content or its `src`, both Trusted Types sinks");
    for (tree.itemsOf(e.items)) |it| {
        if (it.kind != .attribute and it.kind != .escape) continue;
        const written = tree.string(it.name);
        const is_raw = it.kind == .attribute and it.attribute != .none and tree.attributeFacts(it.attribute).raw;
        raw = raw or is_raw;
        if (!cx.build.trusted_types) continue;
        if (is_raw)
            return trustedSink(cx, n, try std.fmt.allocPrint(cx.arena, "the raw attribute `{s}` writes its text into the page as markup, through `innerHTML`, a Trusted Types sink", .{written}));
        if (std.ascii.eqlIgnoreCase(written, "srcdoc"))
            return trustedSink(cx, n, "`srcdoc` hands the frame its document as markup text, a Trusted Types sink");
        // A vocabulary may write any attribute through a property of another
        // name: one whose setter is an HTML sink is one whatever its name.
        if (it.kind == .attribute and it.attribute != .none) if (tree.attributeFacts(it.attribute).property) |p| {
            const property = tree.string(p);
            if (std.mem.eql(u8, property, "innerHTML") or std.mem.eql(u8, property, "outerHTML") or std.mem.eql(u8, property, "srcdoc"))
                return trustedSink(cx, n, try std.fmt.allocPrint(cx.arena, "the attribute `{s}` is written through the property `{s}`, which parses its text as markup, a Trusted Types sink", .{ written, property }));
        };
        // An event handler's content attribute, which a vocabulary with an
        // attribute of any name lets a program write: a `TrustedScript` sink.
        // By its prefix, since the browser decides which `on` names are
        // handlers and adds new ones (`onscrollend`); §8.2, amended 2026-12-11.
        if (written.len >= 2 and std.ascii.eqlIgnoreCase(written[0..2], "on"))
            return trustedSink(cx, n, try std.fmt.allocPrint(cx.arena, "the attribute `{s}` begins with `on`, as an event handler's content attribute does, whose text runs as script, a Trusted Types sink; the browser's list of events decides which such names are handlers, and it grows", .{written}));
    }
    if (raw and tree.childrenOf(e.children).len != 0)
        return cx.report(n, "its content is written by a raw attribute, which replaces the children written in it");
}

/// Whether `children` of element `name` are constant texts the parser reads
/// back as written, in an element whose content it reads as escapable text
/// (a `textarea`, a `title`): references decode there and no tag opens, so
/// the text `escapeText` writes is read back as the text (§8.2, amended
/// 2026-12-11). Any other content of such an element, and of a raw text
/// element, stays a limit of the compiler.
fn constantText(tree: *const m.Tree, scope: parser.Scope, name: []const u8, children: []const m.Node.Index) bool {
    if (parser.contentIn(scope, name) != .escapable_raw_text) return false;
    for (children) |c| if (tree.kind(c) != .text) return false;
    return true;
}
/// `trusted_types_sink` at `n` (`boundary.md` §9.4.7), the `dom` lowering's
/// text around `what`.
fn trustedSink(cx: *m.Context, n: m.Node.Index, what: []const u8) m.Error {
    const message = std.fmt.allocPrint(cx.arena, "This project says `\"trustedTypes\": true` in its beni.json, and {s}. The page's Content Security Policy would refuse it, and the page would stop. Take it out, or take the key out if the page is not served under Trusted Types.", .{what}) catch return error.OutOfMemory;
    return cx.reportTrustedTypes(n, message);
}

/// The program hook: the mount of a `Tea.sandbox` or a `Tea.element`.
fn program(cx: *m.Context, tree: *const m.Tree, p: *const m.Program) m.Error!m.Expr {
    if (!p.record) return cx.programReport(.call, .view_not_compiled,
        \\This program's record is a value computed when the page runs, so `browser-inline`
        \\cannot compile its `view`: the platform has no renderer to hand a `view` it did not
        \\compile. Write the record where `Tea.sandbox` or `Tea.element` is called
        \\(`docs/design/browser-inline.md` §5, class 3).
    );
    switch (p.view) {
        .markup => {},
        // `let`s and statements around markup (§8.2, amended 2026-11-23),
        // but not on a page that prerenders.
        // A `view` whose body is a branch: one branch region at the mount
        // node (§8.2, amended 2026-11-23).
        .function => if (p.view_branch and !p.document_branch) {
            return branchView(cx, tree, p);
        } else if (!p.view_lets) return valueView(cx, tree, p, computed_view) else if (cx.build.prerender != .none) return cx.programReport(.view, .not_implemented,
            \\A limit of the compiler: `browser-inline` does not compile a `view` with `let`s on a
            \\page that prerenders yet (`docs/design/browser-inline.md` §8.2; §5, class 1). Write
            \\the values in the markup.
        ),
        // Another module's function, `view = View.view`: compiled as
        // `view model = View.view model` is, a `view` computed as one
        // value, its markup that module's blocks (§8.2, amended
        // 2026-12-28).
        .other_module => return valueView(cx, tree, p, other_module_prerendered),
        else => return cx.programReport(.view, .view_not_compiled,
            \\This program's `view` is a value computed when the page runs, not a function whose
            \\body the compiler can reach as markup, so `browser-inline` cannot compile it: the
            \\platform has no renderer to hand a `view` it did not compile. Name a function, or
            \\write a lambda, whose body is the markup (`docs/design/browser-inline.md` §5,
            \\class 3).
        ),
    }
    const index = p.view_root.?;
    const r = tree.root(index);
    // The prerender tree (`prerender.md` §3.1, §4): `init` and `view` pure,
    // or the build is refused, then the render function in the mount's
    // place.
    if (cx.build.prerender == .tree) {
        try cx.programPure(.init);
        try cx.programPure(.view);
    }
    var page: Page = .{ .cx = cx, .tree = tree, .p = p, .index = index };
    try page.ctxs.append(cx.arena, .{ .parent = null, .node = .none, .arm = 0, .root = index });
    // A `view` of several top-level nodes, of one `For` or `Show`, or of
    // one hole that puts markup in place — a helper's elements or another
    // module's root — is a unit at the mount node, as an arm's or a row's is
    // (`unitTop`; §8.2, amended 2026-12-10, *A unit of several nodes*, and
    // 2026-12-27): the page's node is the view's own top element or the
    // mount node, never an element a hole puts there, so every element the
    // walk numbers is one the mount's `querySelectorAll("*")` lists. Any
    // other one node numbers nothing at the top, and mounts as before.
    const view_top: ?UnitTop = if (tree.kind(r.node) == .show) .{ .nodes = try cx.arena.dupe(m.Node.Index, &.{r.node}) } else try unitTop(cx.arena, tree, r.node);
    if (view_top) |top| if (top == .nodes) {
        const nodes = top.nodes;
        const several = nodes.len > 1 or tree.kind(nodes[0]) == .for_ or tree.kind(nodes[0]) == .show;
        const in_place = !several and try writtenInPlace(cx, tree, nodes[0]);
        // A page that prerenders refuses one hole where it refuses an arm:
        // its node is not an element of its own (`render`, `mount`).
        if (cx.build.prerender != .none) {
            if (several) return later(cx, r.node, "a `view` of several top-level nodes on a page that prerenders");
        } else if (several or in_place) {
            page.multi_top = true;
            page.top_nodes = try page.topLevel(nodes, .{});
            return page.mount(r.node);
        }
    };
    page.top_nodes = try page.markup(r.node, .{}, 0, true);
    if (cx.build.prerender == .tree) return page.render(r.node);
    return page.mount(r.node);
}

/// The mount of a program whose `view` computes its markup — a call, or a
/// branch with an arm that is markup computed at run time — which no walk
/// writes in place (§8.2, amended 2026-12-10, *A markup value at run
/// time*): `view model` evaluated as code, its markup blocks, shown at the
/// mount node by one value hole in the read set of the whole `view`, and, for
/// a document, its title written by the same entry. On a page that
/// prerenders it stays refused, with `prerendered`.
fn valueView(cx: *m.Context, tree: *const m.Tree, p: *const m.Program, prerendered: []const u8) m.Error!m.Expr {
    if (cx.build.prerender != .none) return cx.programReport(.view, .not_implemented, prerendered);
    var page: Page = .{ .cx = cx, .tree = tree, .p = p, .index = undefined, .rootless = true, .value_view = true };
    try page.ctxs.append(cx.arena, .{ .parent = null, .node = .none, .arm = 0, .root = undefined });
    const facts = cx.programHole(.{ .node = .none });
    if (facts.group == std.math.maxInt(u32)) return cx.programReport(.view, .not_implemented, "A limit of the compiler: the write-set pass did not reach this `view`'s body, so `browser-inline` cannot say which messages change it (`docs/design/browser-inline.md` §8.7; §5, class 4).");
    try page.values.append(cx.arena, .{ .node = .none, .parent = null, .at_mount = true, .end = null });
    try page.writes.append(cx.arena, .{ .target = null, .ctx = 0, .groups = try sorted(cx.arena, &.{facts.group}), .what = .{ .value = 0 } });
    page.row_events = true;
    return page.mount(.none);
}

const computed_view =
    \\A limit of the compiler: `browser-inline` compiles a `view` whose body is markup
    \\written in place, after any `let`s, and this one's computes its markup — an `if`, a
    \\`case` or a call — which it does not compile yet (`docs/design/browser-inline.md` §8.2;
    \\§5, class 1). Write the markup in place as the body of `view`, with the choice in a
    \\hole.
;

const other_module_prerendered =
    \\A limit of the compiler: `browser-inline` does not compile a `view` that is another
    \\module's function on a page that prerenders yet (`docs/design/browser-inline.md` §8.2;
    \\§5, class 1). Declare `view` beside the program, with its markup written in place.
;

const branch_no_markup =
    \\A limit of the compiler: `browser-inline` does not compile a `view` whose body is an `if`
    \\or a `case` none of whose arms is markup written in place or a call of a function whose
    \\body is markup yet (`docs/design/browser-inline.md` §8.2; §5, class 1). Write the markup in
    \\place in the arms.
;

/// The mount of a program whose `view`'s body, past its `let`s, is an `if`
/// or a `case` (`Program.view_branch`): its one branch region stands at the
/// mount node, and the page has no root of its own (§8.2, amended
/// 2026-11-23).
fn branchView(cx: *m.Context, tree: *const m.Tree, p: *const m.Program) m.Error!m.Expr {
    const br = cx.programBranch(.none) orelse return cx.programReport(.view, .not_implemented, "A limit of the compiler: `browser-inline` could not read this `view`'s branch (`docs/design/browser-inline.md` §8.2; §5, class 4).");
    // Any arm's root names the page's: no `let` of it is the page's, since
    // the page is `rootless`.
    const first = for (br.arms) |arm| {
        switch (arm.what) {
            .markup, .call => |r| break r,
            .value => {},
        }
    } else return valueView(cx, tree, p, branch_no_markup);
    // An arm that is markup computed at run time makes the whole `view` a
    // value (§8.2, amended 2026-12-10).
    if (inPlaceRoot(br) == null) return valueView(cx, tree, p, branch_no_markup);
    var page: Page = .{ .cx = cx, .tree = tree, .p = p, .index = first, .rootless = true };
    try page.ctxs.append(cx.arena, .{ .parent = null, .node = .none, .arm = 0, .root = first });
    try page.region(.none, br, 0, .{ .at = .{ .parent = null, .at_mount = true, .next = false } }, .{}, null);
    return page.mount(tree.root(first).node);
}

// ---- Pieces (`browser-inline.md` §8.4) ------------------------------------

/// What a piece's owner records for the program site: the facts of
/// `m.PieceFacts.data`, in the request's arena.
const PieceData = struct {
    /// The name of the piece that is the root's static markup, its end tags
    /// all written, and its top element's name.
    html: []const u8,
    top: []const u8,
    /// The elements numbered below the top element.
    count: u32,
    /// The root factory's name (`browser-inline.md` §8.4, amended
    /// 2026-10-22), null when the root has no binding and no event: then
    /// nothing is called for it.
    root: ?[]const u8,
    /// What the factory takes after the elements: one holder per argument of
    /// the root's function (`arity`), the root's own row when it fills it,
    /// the program's table when it fills another root's, then one handler
    /// per constructor of `handlers`, then `send` when the root has an event
    /// whose message goes through the program's dispatcher.
    arity: u32,
    own_row: bool,
    table: bool,
    handlers: []const PieceHandler,
    /// The root has an event whose handler value is not one constructor that
    /// takes the payload or nothing (§8.4, amended 2026-11-24): its factory
    /// takes `send`, which takes a message of the root's type and hands the
    /// program's dispatcher the message it is under the maps around the
    /// root's call.
    send: bool = false,
    /// The buckets of the controls such an event is on: the handler of every
    /// key runs them, since the event may reach any (§8.3, *Controlled
    /// inputs*).
    send_controls: []const m.Program.BucketRef = &.{},
    /// The static markup as a tree, which the program site checks again in
    /// the scope it places the piece in: the parser rebuilds markup by
    /// what is open around it, across the boundary of the piece (#373).
    nodes: []const Html,
    /// The prerender tree's (`prerender.md` §4.1): the name of the root's
    /// render function, `<Module>$<declaration>$$render$<n>`, which takes
    /// the ordinal of the root's first eager arm in the unit, then what the
    /// factory takes after the elements; and how many eager arms the root
    /// has.
    render: ?[]const u8 = null,
    arms: u32 = 0,
    /// The hydrating mount's (`prerender.md` §6.2): the root's eager arms,
    /// by index in its table, its top element 0.
    arm_runs: []const ArmRun = &.{},
    /// The event kinds the root listens to, each once, sorted: what the
    /// capture script of the program's page listens to (`prerender.md`
    /// §6.5, amended 2026-10-29).
    kinds: []const []const u8 = &.{},
};

/// A constructor the root's events send, its fields, and the buckets of the
/// controls one of its events is on: what that event's handler runs
/// whatever it writes (§8.3, *Controlled inputs*).
const PieceHandler = struct { ctor: m.Ctor, fields: u32, controls: []const m.Program.BucketRef };

const no_program: m.Program = .{ .constructor = 0, .record = true, .view = .markup, .view_root = null, .update = .computed };

/// The piece hook: another module's program shows this root, the body of a
/// function its `view` calls. The root is one factory
/// (`<Module>$<declaration>$$root$<n>`, §8.4, amended 2026-10-22), called at
/// mount with the root's elements, one holder per argument of its function,
/// the buckets it fills, one handler per constructor its events send, and
/// `send` for the events whose message goes through the program's
/// dispatcher: it makes each binding entry of the root, adds it to the
/// buckets of what it reads, and wires each event. Its static markup is a
/// piece of its own.
fn piece(cx: *m.Context, tree: *const m.Tree, req: *const m.PieceRequest) m.Error!void {
    const js = cx.js;
    var page: Page = .{ .cx = cx, .tree = tree, .p = &no_program, .index = req.root, .piece = true };
    const pg = &page;
    try pg.ctxs.append(cx.arena, .{ .parent = null, .node = .none, .arm = 0, .root = req.root });
    const r = tree.root(req.root);
    // The piece is checked where it stands in the page (`rebuilt`); here, at
    // a root of its declaration's namespace (boundary.md §9.9 (d)).
    const piece_scope: parser.Scope = if (tree.kind(r.node) == .element) parser.Scope.root(namespaceOf(tree.elementFacts(tree.element(r.node).row).namespace)) else .{};
    pg.top_nodes = try pg.markup(r.node, piece_scope, 0, true);
    // One element of its own: an element a hole of the body puts at its top
    // (`<>{helper x}</>`) has a place of its own, and the piece's elements
    // are numbered below its top element (`checkNumbering`).
    if (pg.top_nodes.len != 1 or pg.top_nodes[0].kind != .element or pg.top_nodes[0].target != null) return limit(cx, r.node, "`browser-inline` writes another module's markup as pieces when it is one element, and this is not");
    for (pg.writes.items) |w| if (w.target == null) return later(cx, r.node, "a binding of the top element of another module's markup");
    for (pg.events.items) |ev| if (ev.target == null) return later(cx, ev.node, "an event on the top element of another module's markup");
    pg.checkNumbering();
    // D-d: a `let` of the view read by one hole is that hole's value; one
    // several read is a memo node, S3's (§8.2).
    for (0..r.lets.len) |k| if (cx.rootLetReaders(req.root, @intCast(k)) > 1) return limit(cx, r.node, "a `let` of this `view` is read by several holes, and `browser-inline` computes a `let` in the binding of the one hole that reads it (D-d); one several holes read is a memo node, which slice S3 brings");
    pg.elements = try cx.fresh("elements");
    const plan = cx.pieceRoot();
    pg.row = plan.row;
    // One holder per argument of the root's function: what the program
    // hands the factory for it, read through as the plan says.
    const holders = try cx.arena.alloc(m.Name, plan.args.len);
    for (holders) |*x| x.* = try cx.fresh("model");
    pg.holders = holders;
    pg.own = try cx.fresh("row");
    pg.table = try cx.fresh("table");
    try pg.guardGroups();
    try pg.group();
    try pg.rowsLast();
    try pg.letsOnce();
    try pg.argsOnce();
    const a = req.arena;
    const body = try js.block();
    pg.body = body;
    // Each binding entry, made in document order and added to its buckets.
    pg.writing = true;
    for (pg.functions.items) |*f| try pg.writeEntry(body, f);
    pg.writing = false;
    // The events: one handler per constructor, in the order of its first
    // event — the root's own when the plan moved its key here (§8.4,
    // amended 2026-10-22), else a parameter the program hands.
    var handlers: std.ArrayList(PieceHandler) = .empty;
    var params: std.ArrayList(m.Name) = .empty;
    var controls: std.ArrayList(std.ArrayList(m.Program.BucketRef)) = .empty;
    var locals: std.ArrayList(Local) = .empty;
    const names = try cx.arena.alloc(m.Name, pg.events.items.len);
    // Each event's moved key's handler, null for one the program hands.
    const local_of = try cx.arena.alloc(?usize, pg.events.items.len);
    @memset(local_of, null);
    // Each event whose message goes through the program's dispatcher (§8.4,
    // amended 2026-11-24): the function that makes its message, null for an
    // event of the constructor alone. `send` is the factory's parameter for
    // them, and `send_controls` the buckets of the controls they are on.
    const makes = try cx.arena.alloc(?m.Expr, pg.events.items.len);
    @memset(makes, null);
    var send: ?m.Name = null;
    var send_controls: std.ArrayList(m.Program.BucketRef) = .empty;
    for (pg.events.items, names, local_of, makes) |ev, *name, *local, *make| {
        const v = switch (ev.item.value.kind) {
            .dynamic => ev.item.value.dynamic.?,
            else => return limit(cx, ev.node, "this event's handler is a message written as a literal, which `browser-inline` cannot route to a key"),
        };
        const payload_form = ev.item.form == .payload;
        // The buckets of a control this event is on (§8.3).
        var own_controls: std.ArrayList(m.Program.BucketRef) = .empty;
        for (pg.functions.items) |f| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (!w.stateful or w.target != ev.target) continue;
            try addRefs(cx.arena, &own_controls, try pg.controlBuckets(w, &f));
        };
        const sent = cx.pieceEventCtor(v, payload_form) orelse {
            // Not one constructor that takes the payload or nothing: the
            // root makes the message, and the program's dispatcher takes it.
            make.* = try pg.pieceMake(ev, v);
            if (send == null) send = try cx.fresh("send");
            try addRefs(cx.arena, &send_controls, own_controls.items);
            continue;
        };
        const moved_key: ?u32 = for (plan.moved) |mv| {
            if (mv.ctor.module == sent.ctor.module and mv.ctor.index == sent.ctor.index) break mv.key;
        } else null;
        if (moved_key) |key| {
            const li = for (locals.items, 0..) |x, k| {
                if (x.key == key) break k;
            } else blk: {
                try locals.append(cx.arena, .{ .key = key, .fields = sent.fields, .name = try cx.fresh("on") });
                break :blk locals.items.len - 1;
            };
            name.* = locals.items[li].name;
            local.* = li;
            locals.items[li].uses += 1;
            locals.items[li].payload = payload_form;
            try addRefs(cx.arena, &locals.items[li].controls, own_controls.items);
        } else {
            const hi = for (handlers.items, 0..) |h, k| {
                if (std.meta.eql(h.ctor, sent.ctor)) break k;
            } else blk: {
                try handlers.append(cx.arena, .{ .ctor = sent.ctor, .fields = sent.fields, .controls = &.{} });
                try params.append(cx.arena, try cx.fresh("on"));
                try controls.append(cx.arena, .empty);
                break :blk handlers.items.len - 1;
            };
            name.* = params.items[hi];
            try addRefs(cx.arena, &controls.items[hi], own_controls.items);
        }
    }
    // Each moved key's handler: its arm piece writes the slice the root
    // holds, in place, then its write pass. One a single event sends is
    // written inside that event's listener instead (§8.4, amended
    // 2026-10-24): the payload is read first, exactly where the call read
    // it, and the arm still runs inside `on`'s dispatch guard.
    for (locals.items) |*x| {
        if (inside(x)) continue;
        const hblk = try js.block();
        const fields = try cx.arena.alloc(m.Name, x.fields);
        for (fields) |*f| f.* = try cx.fresh("value");
        try localArm(pg, hblk, x, fields);
        try js.constant(body, x.name, try js.arrow(fields, hblk));
    }
    // Each event wired to its handler; in the client of a prerendering
    // build through `listen` (`prerender.md` §6.5, amended 2026-10-29).
    pg.taking = cx.build.prerender == .client;
    for (pg.events.items, names, local_of, makes) |ev, name, local, make| {
        const facts = tree.eventFacts(ev.item.event);
        const dom = tree.string(facts.dom_name);
        const kind: ?[]const u8 = if (std.mem.eql(u8, dom, "click")) null else dom;
        // An event whose message goes through the dispatcher hands `send`
        // the factory's `send`, and `make` as what the runtime's `send`
        // reads of the event, while the event is dispatched (§8.3, amended
        // 2026-11-05; §8.4, amended 2026-11-24).
        if (make) |made| {
            const node = try pg.ref(ev.target);
            const to = try js.name(send.?);
            if (!facts.prevent_default and !facts.stop_propagation) {
                try js.expression(body, try pg.onCall(node, to, kind, ev.ctx, made));
                continue;
            }
            // The guard retains one callback made at the mount: the listener
            // allocates no closure at the event.
            const kept = try cx.fresh("listener");
            try js.constant(body, kept, made);
            try pg.pieceListener(body, ev, facts, node, kind, to, try js.name(kept));
            continue;
        }
        const h = try js.name(name);
        var listener = h;
        const own: ?*Local = if (local) |li| (if (inside(&locals.items[li])) &locals.items[li] else null) else null;
        // An event's `via` extractor goes to the runtime with the listener,
        // which takes what it reads: `send` calls it while the event is
        // dispatched, even when the send is queued (§9.8.20 (d), #559).
        const read: ?m.Expr = if (ev.item.form == .payload) try cx.extractor(ev.index) else null;
        if (ev.item.form == .payload) {
            const e = try cx.fresh(if (read != null) "value" else "event");
            const blk = try js.block();
            if (own) |x| {
                const value = if (read != null) e else try cx.fresh("value");
                if (read == null) try js.constant(blk, value, try js.name(e));
                try localArm(pg, blk, x, &.{value});
                listener = try js.arrow(&.{e}, blk);
            } else if (read == null) {
                try js.expression(blk, try js.call(h, &.{try js.name(e)}));
                listener = try js.arrow(&.{e}, blk);
            }
        } else if (own) |x| {
            const blk = try js.block();
            try localArm(pg, blk, x, &.{});
            listener = try js.arrow(&.{}, blk);
        }
        const node = try pg.ref(ev.target);
        if (!facts.prevent_default and !facts.stop_propagation) {
            try js.expression(body, try pg.onCall(node, listener, kind, ev.ctx, read));
            continue;
        }
        try pg.pieceListener(body, ev, facts, node, kind, listener, read);
    }
    const out_handlers = try a.alloc(PieceHandler, handlers.items.len);
    for (out_handlers, handlers.items, controls.items) |*o, h, c| o.* = .{ .ctor = h.ctor, .fields = h.fields, .controls = try a.dupe(m.Program.BucketRef, c.items) };
    // The factory, when the root has anything to do at mount.
    var root_name: ?[]const u8 = null;
    if (pg.functions.items.len != 0 or pg.events.items.len != 0) {
        var all: std.ArrayList(m.Name) = .empty;
        try all.append(cx.arena, pg.elements.?);
        try all.appendSlice(cx.arena, holders);
        if (pg.used_own) try all.append(cx.arena, pg.own.?);
        if (pg.used_table) try all.append(cx.arena, pg.table.?);
        try all.appendSlice(cx.arena, params.items);
        if (send) |x| try all.append(cx.arena, x);
        const base = try std.fmt.allocPrint(a, "{s}$$root${d}", .{ req.decl, req.ordinal });
        try cx.pieceExport(base, try js.arrow(all.items, body));
        root_name = base;
    }
    // The prerender tree's render function of the root (`prerender.md`
    // §4.1), beside its factory and its string.
    var render_name: ?[]const u8 = null;
    var arms: u32 = 0;
    for (pg.writes.items) |w| {
        if (w.what == .when) arms += 1;
    }
    if (cx.build.prerender == .tree) {
        const rblk = try js.block();
        const base = try cx.fresh("arm");
        try cx.pieceViewEnter(rblk, try pg.viewArgs());
        var rn: Render = .{ .pg = pg, .out = try cx.fresh("html"), .base = base };
        try rn.unit(rblk, null);
        cx.programViewLeave();
        const render_params = try cx.arena.alloc(m.Name, 1 + holders.len);
        render_params[0] = base;
        @memcpy(render_params[1..], holders);
        const render_base = try std.fmt.allocPrint(a, "{s}$$render${d}", .{ req.decl, req.ordinal });
        try cx.pieceExport(render_base, try js.arrow(render_params, rblk));
        render_name = render_base;
    }
    // The root's arms, for the hydrating mount of the program that shows
    // it (`prerender.md` §6.2).
    var layout: Layout = .{ .a = cx.arena };
    try layout.unit(pg, pg.top_nodes[0]);
    const data = try a.create(PieceData);
    // The static markup, a piece of its own: every end tag of the top
    // element written, since the program site writes more after it.
    var html: std.ArrayList(u8) = .empty;
    try serialise(cx.arena, &html, pg.top_nodes, null, false);
    const html_base = try std.fmt.allocPrint(a, "{s}$$html${d}", .{ req.decl, req.ordinal });
    // Under Trusted Types, its one node as data, which the program's
    // descriptor holds where its string held the mark (§8.2, amended
    // 2026-12-11).
    if (cx.build.trusted_types) {
        var node: std.ArrayList(m.Expr) = .empty;
        try describeInto(cx, null, &node, pg.top_nodes, namespaceOf(tree.elementFacts(tree.element(r.node).row).namespace), null);
        if (node.items.len != 1) return limit(cx, r.node, "`browser-inline` writes another module's markup as pieces when it is one element, and this is not");
        try cx.pieceExport(html_base, node.items[0]);
    } else try cx.pieceExport(html_base, try js.string(html.items));
    data.* = .{
        .html = html_base,
        .top = try a.dupe(u8, pg.top_nodes[0].name),
        .nodes = try copyHtml(a, pg.top_nodes),
        .count = pg.count,
        .root = root_name,
        .arity = @intCast(holders.len),
        .own_row = pg.used_own,
        .table = pg.used_table,
        .handlers = out_handlers,
        .send = send != null,
        .send_controls = try a.dupe(m.Program.BucketRef, send_controls.items),
        .render = render_name,
        .arms = arms,
        .arm_runs = try a.dupe(ArmRun, layout.arms.items),
        .kinds = try copyKinds(a, try pg.eventKinds()),
    };
    req.facts.* = .{ .written = true, .data = data };
}

/// A handler a piece's factory writes itself: a moved key's (§8.4, amended
/// 2026-10-22), its fields, its name, and the buckets of the controls its
/// events are on.
const Local = struct { key: u32, fields: u32, name: m.Name, controls: std.ArrayList(m.Program.BucketRef) = .empty, uses: u32 = 0, payload: bool = false };

/// Whether a moved key's handler is written inside the listener of the one
/// event that sends it, whose fields that event gives: the payload, or
/// nothing.
fn inside(x: *const Local) bool {
    return x.uses == 1 and x.fields == @intFromBool(x.payload);
}

/// A moved key's arm into `blk`, its fields `fields`: the arm piece writes
/// the slice the root holds, in place, then the write pass of the buckets
/// its key's writes reach and of the controls its events are on.
fn localArm(pg: *Page, blk: m.Block, x: *Local, fields: []const m.Name) m.Error!void {
    const cx = pg.cx;
    try cx.pieceArm(blk, x.key, fields, try cx.js.name(pg.holders[0]));
    var refs: std.ArrayList(m.Program.BucketRef) = .empty;
    try addRefs(cx.arena, &refs, cx.keyBuckets(x.key));
    try addRefs(cx.arena, &refs, x.controls.items);
    std.mem.sort(m.Program.BucketRef, refs.items, {}, refLess);
    try pg.writePass(blk, refs.items);
}

/// `refs` added to `into`, each once.
fn addRefs(a: std.mem.Allocator, into: *std.ArrayList(m.Program.BucketRef), refs: []const m.Program.BucketRef) !void {
    for (refs) |ref| {
        for (into.items) |x| {
            if (x.row == ref.row and x.bucket == ref.bucket) break;
        } else try into.append(a, ref);
    }
}

/// `writes` added to `into`, each once, in the order first met.
fn addWrites(a: std.mem.Allocator, into: *std.ArrayList(u32), writes: []const u32) !void {
    for (writes) |w| if (std.mem.indexOfScalar(u32, into.items, w) == null) try into.append(a, w);
}

/// A deep copy of `nodes` into `a`, which outlives the lowering that made
/// them.
fn copyHtml(a: std.mem.Allocator, nodes: []const Html) std.mem.Allocator.Error![]const Html {
    const out = try a.alloc(Html, nodes.len);
    for (out, nodes) |*o, x| {
        o.* = x;
        o.name = try a.dupe(u8, x.name);
        o.attributes = try a.dupe(u8, x.attributes);
        o.children = try copyHtml(a, x.children);
        o.dynamic = try a.dupe(Dynamic, x.dynamic);
        o.value = if (x.value) |v| try a.dupe(u8, v) else null;
    }
    return out;
}

/// Why the parser would rebuild `nodes` written in `scope`, or null: the
/// same rules the walk applies to a unit's own markup (`element`).
fn rebuilt(scope: parser.Scope, nodes: []const Html) ?[]const u8 {
    for (nodes) |x| switch (x.kind) {
        .text => if (parser.movesText(scope.parent)) return "the parser moves text written here out of the table",
        .element => {
            if (parser.misplacedIn(scope, x.name, x.ns)) |why| return why;
            if (parser.misnested(scope, x.name)) |why| return why;
            if (!x.void) if (rebuilt(scope.enter(x.name), x.children)) |why| return why;
        },
        .piece, .marker => {},
    };
    return null;
}

/// One node of the static markup, as `serialise` writes it.
const Html = struct {
    /// `piece`: another module's root, its markup the piece `piece` of the
    /// page names, written in its place; `name` is its top element's.
    /// `marker`: an empty comment the mount finds, `Page.markers`' entry
    /// `piece`, which a `For`, a region or a `Show` followed by anything
    /// but an element stands before (§8.2, amended 2026-11-24).
    kind: enum { element, text, piece, marker },
    piece: u32 = 0,
    /// The element's name, or the text, escaped.
    name: []const u8,
    /// ` name=value…`, written.
    attributes: []const u8 = "",
    void: bool = false,
    children: []const Html = &.{},
    /// The context the node's values are evaluated in (`Page.ctxs`): what
    /// the string form enters to write it (`prerender.md` §4.1).
    ctx: u32 = 0,
    /// An element's place (`Write.target`): null for the unit's top
    /// element.
    target: ?u32 = null,
    /// Where in `attributes` each write of an attribute whose value changes
    /// stands, in the order of the element's items: the string form writes
    /// the value `init` gives it there.
    dynamic: []const Dynamic = &.{},
    /// The value of a `value` attribute written into `attributes`, as the
    /// program gives it: what an `option` is selected by (`prerender.md`
    /// §4.1).
    value: ?[]const u8 = null,
    /// A class list with toggles (§8.2, *A class or style list*): where its
    /// baked `class` ends in `attributes`, which the string form writes
    /// itself, with the toggles' names, from the `entry` writes `dynamic`
    /// holds at the attribute's start.
    classes_end: u32 = 0,
    /// The namespace the element's declaration gives it (§8.2, amended
    /// 2026-12-10, *SVG and MathML*): `rebuilt` checks it against the place
    /// another module's markup stands in.
    ns: parser.Namespace = .html,
};

/// Whether the markup under node `n` holds a component.
fn holdsComponent(tree: *const m.Tree, n: m.Node.Index) bool {
    return switch (tree.kind(n)) {
        .component => true,
        .element => for (tree.childrenOf(tree.element(n).children)) |c| {
            if (holdsComponent(tree, c)) break true;
        } else false,
        .fragment => for (tree.childrenOf(tree.fragment(n).children)) |c| {
            if (holdsComponent(tree, c)) break true;
        } else false,
        else => false,
    };
}

/// Each element's parent element among `nodes`, under `parent` (null: the
/// unit's top element), into `out`, indexed by `Html.target`.
fn parentsOf(nodes: []const Html, parent: ?u32, out: []?u32) void {
    for (nodes) |n| {
        if (n.kind != .element) continue;
        if (n.target) |t| {
            if (t < out.len) out[t] = parent;
        }
        parentsOf(n.children, n.target, out);
    }
}

/// Whether the element `inner` (null: the unit's top element) is `outer`
/// or inside it, by `parents` (`parentsOf`).
fn elementWithin(parents: []const ?u32, inner: ?u32, outer: ?u32) bool {
    const o = outer orelse return true;
    var at = inner;
    while (at) |x| {
        if (x == o) return true;
        at = if (x < parents.len) parents[x] else null;
    }
    return false;
}

/// Whether an element standing in `scope` is SVG's or MathML's whatever
/// its declaration: an `<a>` or a `<title>` inside an `<svg>` (§8.2,
/// amended 2026-12-10, *SVG and MathML*). Its attributes are a foreign
/// element's.
fn foreignScope(scope: parser.Scope) bool {
    return scope.svg or scope.math;
}

/// The parser table's namespace of a vocabulary row's.
fn namespaceOf(ns: m.ElementFacts.Namespace) parser.Namespace {
    return switch (ns) {
        .svg => .svg,
        .mathml => .mathml,
        else => .html,
    };
}

/// A namespace prefix's namespace, as the HTML parser gives a foreign
/// element's attribute of that prefix (§13.2.6.1's table of adjusted
/// foreign attributes), and only the names it lists: `xlink:href` is the
/// XLink namespace's `href`; `xml:base` keeps none. Null
/// for a name with no prefix, or a prefix the parser gives no namespace.
fn attributeNamespace(name: []const u8) ?[]const u8 {
    const among = struct {
        fn f(s: []const u8, names: []const []const u8) bool {
            for (names) |x| if (std.mem.eql(u8, s, x)) return true;
            return false;
        }
    }.f;
    if (among(name, &.{ "xlink:actuate", "xlink:arcrole", "xlink:href", "xlink:role", "xlink:show", "xlink:title", "xlink:type" })) return "http://www.w3.org/1999/xlink";
    if (among(name, &.{ "xml:lang", "xml:space" })) return "http://www.w3.org/XML/1998/namespace";
    if (among(name, &.{"xmlns:xlink"})) return "http://www.w3.org/2000/xmlns/";
    return null;
}

/// A write of an attribute whose value changes, at byte `at` of its
/// element's `attributes`.
const Dynamic = struct { at: u32, write: u32 };

/// One entry of a class or style list whose value changes, written in place
/// (§8.2, *A class or style list*, amended 2026-11-23): a class `name` on
/// or off as the `Bool` `value` says, or with `style`, the CSS property
/// `name` set to the `String` `value`. `whole` (§8.2, amended 2026-12-11):
/// the list's whole value — held as a value, or written with names the split
/// cannot take — written by the runtime's `classes` or `styles`; `name` is
/// then empty.
/// `parts`: a `whole` list written in place, the values of its entries whose
/// value changes, which `value` is rebuilt from and which are evaluated first.
const Entry = struct { name: []const u8, value: m.Value.Index, style: bool, whole: bool = false, parts: []const m.Value.Index = &.{} };

/// Where a binding's or an event's values are evaluated: the `view`'s root
/// (context 0), or an eager arm of a branch in an enclosing context.
const Ctx = struct {
    parent: ?u32,
    /// The branch's hole, or the helper call's; `none` for the `view`.
    node: m.Node.Index,
    arm: u32,
    arms: u32 = 2,
    root: m.Root.Index,
    /// The selector read group of an arm.
    group: ?u32 = null,
    entry_groups: []const u32 = &.{},
    /// An eager arm of a branch (§8.2), or the markup of a function of the
    /// program's own module the hole calls, written in place (§8.4,
    /// amended 2026-10-19): entered with its arguments evaluated in the
    /// enclosing context.
    kind: enum { arm, call } = .arm,
    /// A call whose callee's body is a branch (§8.4, amended 2026-11-23,
    /// #2498): the call entered and its parameters bound, with no markup
    /// root of its own. `root` is one of the branch's arms', which no `let`
    /// is ever bound from at this level (`levelValues`); the context holds
    /// only the branch's `when`s or its region.
    bare: bool = false,
};

/// One part of a text binding: text written as it is, or a hole's value.
const Part = union(enum) { text: []const u8, value: m.Value.Index };

/// What a property or attribute binding writes: a hole's value, or a
/// constant — a URL whose check turns on a character outside ASCII, which
/// the runtime's `safeUrl` decides (§10.5, amended 2026-11-05). A constant
/// reads nothing and evaluates nothing.
const Operand = union(enum) { value: m.Value.Index, text: []const u8, literal: m.Constant };

/// One write of the page (§8.2), on an element: `null` is the unit's top
/// element, any other number its descendant of that place in document
/// order.
const Write = struct {
    target: ?u32,
    ctx: u32,
    /// The read sets it is in, sorted, each once.
    groups: []const u32,
    what: union(enum) {
        text: []const Part,
        /// `key` null without `attribute_only`: the control's `value`.
        /// `attribute_only` writes a scalar String class via native attributes,
        /// including empty strings. `attribute`: its name as the
        /// markup writes it, and `boolean`, whether its value is a `Bool`:
        /// what the string form writes it as (`prerender.md` §4.1). `url`
        /// (with `attribute_only`): the attribute holds a URL, and the
        /// binding and the string form write `safeUrl(value)` (§10.5,
        /// amended 2026-11-05).
        /// `number` (with `attribute_only`): a number, written as a string.
        /// `raw`: a `raw` attribute, written by the runtime's `rawHtml` (§8.2,
        /// amended 2026-12-11, *raw HTML*).
        prop: struct { value: Operand, key: ?[]const u8, attribute: []const u8 = "", boolean: bool = false, attribute_only: bool = false, url: bool = false, number: bool = false, namespace: ?[]const u8 = null, raw: bool = false },
        /// One entry of a class or style list whose value changes (§8.2,
        /// *A class or style list*, 2026-11-23): `toggle(node, name, flag)`,
        /// or with `style`, `style(node, name, value)`.
        entry: Entry,
        /// Hidden while the branch at `node` takes another arm than `shown`.
        /// `arms`: how many arms the branch has.
        when: struct { node: m.Node.Index, shown: u32, arms: u32 = 2 },
        event: u32,
        /// Evaluate a choice whose only reachable markup is empty.
        observe: m.Node.Index,
        /// A `For`, the only child of the element at `target`: its rows
        /// made to agree with its list (§9, amended 2026-11-23). An index
        /// into `Page.fors`.
        rows: u32,
        /// A branch region (§8.2, amended 2026-11-23): an index into
        /// `Page.regions`. Its binding function writes nothing else.
        region: u32,
        /// A hole whose value is markup, a `Maybe` or a list of it, shown as
        /// blocks (§8.2, amended 2026-12-10): an index into `Page.values`.
        /// Its binding function writes nothing else.
        value: u32,
    },
    /// A `stateful` attribute: a control the user edits (§8.3).
    stateful: bool = false,
    /// The read sets of a control's own value, when its write is joined
    /// with those of the attributes that can change what it shows
    /// (`resetting`), whose read sets `groups` holds too.
    own_groups: []const u32 = &.{},
    /// A text write whose value is a `String`, not a lone number.
    string: bool = true,
    /// A text hole beside an element (§8.2, amended 2026-11-24): the
    /// text node of `Page.texts` its `text` write writes, in the element
    /// at `target`.
    text_node: ?u32 = null,
};

/// A text of an element whose children mix elements and text holes (§8.2,
/// amended 2026-11-24): a node the mount makes in the element at `parent`,
/// before the element at `anchor` or at its end, holding `text`; a hole's
/// (`hole`) is named, for its `text` write.
const TextUse = struct {
    parent: ?u32,
    anchor: ?u32 = null,
    /// The comment of `Page.markers` it is made before instead (§8.2,
    /// amended 2026-11-24).
    anchor_marker: ?u32 = null,
    text: []const u8,
    hole: bool,
    name: m.Name = undefined,
};

/// An empty comment of the markup (`Html.marker`), child `index` of the
/// element at `parent` as the parser makes its children — a run of texts
/// one node — which a `For`, a region or a `Show` followed by anything but
/// an element stands before (§8.2, amended 2026-11-24); found by the mount.
const Marker = struct {
    parent: ?u32,
    index: u32 = 0,
    name: m.Name = undefined,
};

/// The place among its parent's child nodes, as the parser makes them, of
/// a node written after `nodes`: a run of texts is one node.
fn domIndex(nodes: []const Html) u32 {
    var k: u32 = 0;
    var text = false;
    for (nodes) |x| {
        if (x.kind == .text) {
            if (!text) k += 1;
            text = true;
        } else {
            k += 1;
            text = false;
        }
    }
    return k;
}

/// One event of the page, on an element.
const Event = struct {
    node: m.Node.Index,
    target: ?u32,
    ctx: u32,
    item: m.Item,
    /// Its index in `Tree.items`.
    index: u32,
    captures: []const u32 = &.{},
    /// Per capture, the `let`s of its call's root that the handler value —
    /// or an argument of a deeper call the event is in — reads and that
    /// are not proved pure and total and may call `Debug`, ascending:
    /// evaluated by the binding
    /// with the call's arguments and kept with them, never at the event
    /// (`handlerLets`; §8.2, *Evaluation order*, amended 2026-12-26).
    kept: []const []const u32 = &.{},
};

/// One binding function — a binding entry (§8.4, amended 2026-10-22): the
/// writes of one set of read sets.
const Function = struct {
    groups: []const u32,
    writes: std.ArrayList(u32) = .empty,
    /// An entry with no write (§8.2, amended 2026-11-23): the `view`'s
    /// statements, or the memo node of the view root's `let` `memo`, which
    /// evaluates it into its slot, or the renewal of the `Show` of region
    /// `memo` (§8.2, amended 2026-11-27).
    /// Or, for a `view` whose body is a branch, its `let`s computed into
    /// their slots (`view_lets`).
    kind: enum { writes, statements, memo, renew, view_lets } = .writes,
    memo: u32 = 0,
};

/// Another module's root the page shows as pieces: its hole, its top
/// element's place, its facts, and the name of its elements.
const PieceUse = struct {
    node: m.Node.Index,
    target: u32,
    data: *const PieceData,
    elements: m.Name = undefined,
};

/// Pieces `start .. start + len`, roots mounted through one table (§8.4,
/// amended 2026-10-24): each has a factory that takes its elements, its
/// holders, its own row — rows `row .. row + len`, in order — and, when it
/// fills another root's row, the table, and no handler. `elements`: where
/// each root's top element is — `len` element children of one element
/// (null: the page's top node) in order, from its child `from` on — or
/// anywhere, each then read by its place.
const Run = struct {
    start: u32,
    len: u32,
    row: u32,
    elements: union(enum) { children: struct { parent: ?u32, from: u32 }, places },
};

// ---- Rows: `For` (`browser-inline.md` §9, the simple form) --------------

/// A `For` of the page: its node and its row, planned.
/// `end`: the element its rows stand before — its next sibling, a plain
/// element — or null when the rows are its parent's last children.
/// `marker`: the comment of `Page.markers` they stand before instead
/// (§8.2, amended 2026-11-24).
/// `fallback`: its fallback's unit, null for none or `<></>`, shown in
/// the region whose state is `fallback_state`, made at the mount in the
/// element at `parent` where the rows stand (§9, amended 2026-11-24).
const ForUse = struct {
    node: m.Node.Index,
    plan: *const RowPlan,
    end: ?u32,
    marker: ?u32 = null,
    parent: ?u32 = null,
    fallback: ?RegionUse.Arm = null,
    fallback_state: m.Name = undefined,
};

/// A branch region of the page (§8.2, amended 2026-11-23): its hole —
/// `none` for a `view` whose body is the branch — each arm's unit, null for
/// an arm with no node (`<></>`, or one no value takes), and where it
/// stands: in the element at `parent`, or at the mount node itself
/// (`at_mount`), before the element at `end` or at the end.
const RegionUse = struct {
    node: m.Node.Index,
    arms: []const ?Arm,
    parent: ?u32,
    at_mount: bool,
    end: ?u32,
    /// The comment of `Page.markers` it stands before instead (§8.2,
    /// amended 2026-11-24).
    marker: ?u32 = null,
    /// The name of its state, made at the mount.
    state: m.Name = undefined,
    /// A `Show` keyed by identity over a value that is not primitive-`eq`
    /// (§8.2, amended 2026-11-27, *A `Show` keyed by identity*): the read
    /// set of its payload's identity, whose renewal entry (`renew`) runs
    /// before the `Show`'s at a key whose writes conflict with it. Null for
    /// any other region.
    renew: ?u32 = null,

    /// An arm's unit and the root its values are of: the arm's markup, or
    /// the body of the function it calls.
    /// `call`: the arm calls a function, whose body is another
    /// declaration; its arguments are the branch value's.
    /// A `Show`'s (§8.2, amended 2026-11-23, *A `Show`*): `body`, its body,
    /// a row whose root is `root`; `text`, its fallback `Html.text e`, a
    /// text node whose `root` is unused.
    const Arm = struct { plan: *const RowPlan, root: m.Root.Index, call: bool = false, body: bool = false, text: bool = false };
};

/// A `For`'s row, planned before anything is written (§9, amended
/// 2026-11-23): its template's HTML, and what its `set` writes, in document
/// order. A row's elements are numbered within the row, as a unit's are:
/// `null` is the row's top element, `n` its `n`-th descendant.
const RowPlan = struct {
    html: []const u8,
    /// The nodes `html` is written from, and the namespace its top level
    /// stands in once the wrapper is taken off: what `describe` reads
    /// under Trusted Types (§8.2, amended 2026-12-11).
    nodes: []const Html = &.{},
    ns: parser.Namespace = .html,
    /// Some op refers to a descendant of the row's top element.
    elements: bool,
    ops: []const RowOp,
    /// The row, or a row of a `For` in it, has an event: the page then has
    /// its dispatcher, which every row's listener hands its message.
    events: bool,
    /// The row, or a row of a `For` in it, has a control the user edits
    /// (§8.3, *Controlled inputs*).
    stateful: bool,
    /// A row whose top is a branch (§9, amended 2026-11-24): each arm's
    /// unit, null for `<></>` or an arm no value takes; `html` and `ops` are
    /// then empty, and the row's node is the shown arm's.
    branch: ?[]const ?RegionUse.Arm = null,
    /// The empty comments of the unit's template (§8.2 and §9, amended
    /// 2026-11-24, *What follows a `For`, a region or a `Show`*): each a
    /// child of the element at `parent` (null: the top element), found by
    /// `make` before it makes any text; a `For`, a region or a text stands
    /// before the one its op names (`marker`, `anchor_marker`).
    markers: []const RowMarker = &.{},
    /// A row function that is a named function of the program's module
    /// (§9, amended 2026-11-24): its `set` enters the call of it with the
    /// item and the position (`programInlineEnter` of the `For` or the
    /// `Show`), and its values are of `root`, the callee's body — or, for a
    /// callee whose body is a branch, of each arm's (`branch`, `root` null).
    named: ?Named = null,
    /// A row whose node is a markup value (§9, amended 2026-12-10): its
    /// `set` evaluates the row function's result, a block, and shows it as
    /// the row's node (`rowValue`).
    value_row: bool = false,
    /// `html` holds the unit's top element inside an `<svg>` or a `<math>`,
    /// which the parser needs to give it its namespace, and the template's
    /// node is the wrapper's child (§8.2, amended 2026-12-10, *SVG and
    /// MathML*).
    wrapped: bool = false,
    /// A unit of several nodes (§8.2, amended 2026-12-10, *A unit of
    /// several nodes*): its template is a fragment, every element of it is
    /// numbered, `null` names no element but the unit's top level, and an
    /// instance is the range from its first top-level node to its last.
    fragment: bool = false,

    const Named = struct { root: ?m.Root.Index };
};

/// One thing a row's `set` does, on the element at `target`.
const RowOp = struct {
    target: ?u32,
    what: union(enum) {
        /// The element's whole text: texts and text holes.
        text: struct { parts: []const Part, string: bool },
        /// A property, or an attribute written as one (§8.2's `prop`).
        /// `attribute_only`: written with `setAttribute` when it differs,
        /// as a scalar `String` class is (§8.2) — in a row, also any other
        /// attribute of a `String` or a number that is no DOM property,
        /// its value written as a string.
        /// `raw`: a `raw` attribute, written by the runtime's `rawHtml`.
        /// `stateful`: a control's value (§8.3, *Controlled inputs*).
        prop: struct { value: Operand, key: ?[]const u8, attribute: []const u8, attribute_only: bool, url: bool, number: bool = false, namespace: ?[]const u8 = null, raw: bool = false, stateful: bool = false },
        /// A class or style list's entry whose value changes (§8.2, *A
        /// class or style list*, 2026-11-23), written at each `set`.
        entry: Entry,
        /// A text node of an element whose children mix elements and text
        /// holes: `make` creates it, before the element child `anchor`
        /// (null: at the end), and `set` writes a hole's, kept as the row's
        /// `t<slot>`. `value` null: a constant text, `text`.
        child_text: struct { anchor: ?u32, slot: u32, value: ?m.Value.Index, text: []const u8, number: bool, anchor_marker: ?u32 = null },
        /// An event: `set` keeps its handler value in the row's `h<slot>`,
        /// which the listener `make` wired reads at the event.
        event: struct { item: m.Item, index: u32, slot: u32 },
        /// A `For`, the only child of the element: its rows synced.
        /// Its `fallback` (§9, amended 2026-11-24), unless none or `<></>`:
        /// its unit, shown while the list is empty in a region where the
        /// rows stand, whose state `make` keeps as the row's `g<slot>`.
        rows: struct { node: m.Node.Index, plan: *const RowPlan, end: ?u32, fallback: ?RowFallback = null, marker: ?u32 = null },
        /// A branch region in the element, before the element at `end` or
        /// at its end (§8.2, amended 2026-11-23): `make` keeps its state as
        /// the row's `g<slot>`, and `set` shows the arm its preparation
        /// chose.
        region: struct { node: m.Node.Index, arms: []const ?RegionUse.Arm, end: ?u32, slot: u32, helper: bool = false, marker: ?u32 = null },
        /// A hole whose value is markup, a `Maybe` or a list of it (§8.2,
        /// amended 2026-12-10): `make` keeps its state, made by `valueSlot`,
        /// as the row's `g<slot>`, and `set` shows the value in it.
        value: struct { node: m.Node.Index, end: ?u32, slot: u32, marker: ?u32 = null },
    },
};

/// A hole of the page whose value is markup, a `Maybe` or a list of it
/// (§8.2, amended 2026-12-10, *A markup value at run time*): its node, and
/// where it stands, as a branch region does: in the element at `parent`, or
/// at the mount node itself (`at_mount`), before the element at `end`, the
/// comment `marker`, or at the end. `state`: the name of its state, made at
/// the mount by `valueSlot`.
const ValueUse = struct {
    node: m.Node.Index,
    parent: ?u32,
    at_mount: bool,
    end: ?u32,
    marker: ?u32 = null,
    state: m.Name = undefined,
};

const RowFallback = struct { arm: RegionUse.Arm, slot: u32 };

/// An empty comment of a unit's template, child `index` of the element at
/// `parent` as the parser makes its children (`domIndex`).
const RowMarker = struct { parent: ?u32, index: u32 };

/// Where the rows of the `For` at `children[i]` stand, in element `e`:
/// before the element after it, whose place is `next` — the place the
/// walk gives the next element — or, as its parent's last children, at
/// the end (null). Refused beside anything else after it, whose node the
/// lowering does not hold, and in an element whose own value a control
/// writes, which would be written before the rows its value chooses among.
fn forEnd(pg: *Page, e: m.Element, children: []const m.Node.Index, i: usize, next: u32) m.Error!?u32 {
    const tree = pg.tree;
    for (tree.itemsOf(e.items)) |it| {
        if (it.kind != .attribute or it.attribute == .none or (it.value.kind != .dynamic and it.value.kind != .constant)) continue;
        if (tree.attributeFacts(it.attribute).stateful) return later(pg.cx, children[i], "a `For` beside other children of a control whose value changes");
    }
    if (i + 1 == children.len) return null;
    if (tree.kind(children[i + 1]) != .element) return later(pg.cx, children[i], "a `For` followed by text, a hole or another `For` in its element");
    return next;
}

/// Whether element `e` is a control the program holds: an attribute of it
/// the user edits (`value`, `checked`) has a value the model gives, or a
/// constant (§8.3, amended 2026-12-11).
fn controlled(tree: *const m.Tree, e: m.Element) bool {
    for (tree.itemsOf(e.items)) |it| {
        if (it.kind != .attribute or it.attribute == .none or (it.value.kind != .dynamic and it.value.kind != .constant)) continue;
        if (tree.attributeFacts(it.attribute).stateful) return true;
    }
    return false;
}

/// Element `n`'s class or style list `it` as one binding of its whole value,
/// the runtime's `classes` or `styles` (§8.2, amended 2026-12-11). The string
/// form has no such list, so on a page that prerenders it is a limit of the
/// compiler.
fn wholeList(pg: *Page, n: m.Node.Index, it: m.Item) m.Error![]const Entry {
    const style = it.class == .style_list;
    if (pg.cx.build.prerender != .none) return later(pg.cx, n, if (style) "a style list held as a value, or one whose names repeat or are empty, on a page that prerenders" else "a class list held as a value, or one whose names repeat, are empty or hold whitespace, on a page that prerenders");
    const v = it.value.dynamic orelse return later(pg.cx, n, if (style) "this style list" else "this class list");
    var parts: std.ArrayList(m.Value.Index) = .empty;
    if (it.value.kind == .entries) for (pg.tree.entriesOf(it.value.entries)) |e| switch (e.value.kind) {
        .constant => {},
        .dynamic => try parts.append(pg.a(), e.value.dynamic.?),
        else => return later(pg.cx, n, if (style) "this style list" else "this class list"),
    };
    const one = try pg.a().alloc(Entry, 1);
    one[0] = .{ .name = "", .value = v, .style = style, .whole = true, .parts = parts.items };
    return one;
}

/// A class or style list written in place on element `n` (§8.2, *A class
/// or style list*, amended 2026-11-23), split as the `dom` lowering splits
/// it: each constant entry baked into `out` as the markup's attribute, in
/// entry order — a class whose flag is `True`, a style property whose value
/// is not empty — and each entry whose value changes returned, in entry
/// order. A list held as a value, and one whose names the split cannot take
/// (empty, repeated, a class's holding whitespace), is one `whole` entry
/// (`wholeList`; §8.2, amended 2026-12-11).
fn listEntries(pg: *Page, n: m.Node.Index, it: m.Item, out: *std.ArrayList(u8)) m.Error![]const Entry {
    const tree = pg.tree;
    const cx = pg.cx;
    const style = it.class == .style_list;
    switch (it.value.kind) {
        .entries => {},
        .dynamic => return wholeList(pg, n, it),
        else => return later(cx, n, if (style) "this style list" else "this class list"),
    }
    const entries = tree.entriesOf(it.value.entries);
    for (entries, 0..) |e, j| {
        const name = tree.string(e.name);
        const repeated = for (entries[0..j]) |earlier| {
            if (std.mem.eql(u8, tree.string(earlier.name), name)) break true;
        } else false;
        if (name.len == 0 or repeated or (!style and std.mem.indexOfAny(u8, name, "\t\n\x0c\r ") != null))
            return wholeList(pg, n, it);
    }
    var baked: std.ArrayList(u8) = .empty;
    var changing: std.ArrayList(Entry) = .empty;
    for (entries) |e| switch (e.value.kind) {
        .constant => {
            const c = e.value.constant;
            if (style) {
                if (c.kind != .string) return later(cx, n, "this style list");
                const value = tree.string(c.text);
                if (value.len == 0) continue;
                if (baked.items.len != 0) try baked.append(pg.a(), ';');
                try baked.appendSlice(pg.a(), tree.string(e.name));
                try baked.append(pg.a(), ':');
                try baked.appendSlice(pg.a(), value);
            } else {
                if (c.kind != .bool) return later(cx, n, "this class list");
                if (!c.bool) continue;
                if (baked.items.len != 0) try baked.append(pg.a(), ' ');
                try baked.appendSlice(pg.a(), tree.string(e.name));
            }
        },
        .dynamic => try changing.append(pg.a(), .{ .name = tree.string(e.name), .value = e.value.dynamic.?, .style = style }),
        else => return later(cx, n, if (style) "this style list" else "this class list"),
    };
    if (baked.items.len != 0) try writeValue(pg.a(), out, tree.string(it.name), baked.items);
    return changing.items;
}

/// The top of a unit whose markup is node `n` (§8.2, amended 2026-12-10, *A
/// unit of several nodes*): its one element, or the nodes of a fragment of
/// several, a fragment among them read as its children, as HTML reads it,
/// or the one node of markup that is a `For`, a text, a hole or a component.
/// Null for `<></>` and for any other markup.
const UnitTop = union(enum) { element: m.Node.Index, nodes: []const m.Node.Index };

fn unitTop(a: std.mem.Allocator, tree: *const m.Tree, n: m.Node.Index) m.Error!?UnitTop {
    switch (tree.kind(n)) {
        .element => return .{ .element = n },
        .fragment => {
            var list: std.ArrayList(m.Node.Index) = .empty;
            try flatten(a, tree, n, &list);
            if (list.items.len == 0) return null;
            if (list.items.len == 1 and tree.kind(list.items[0]) == .element) return .{ .element = list.items[0] };
            return .{ .nodes = list.items };
        },
        // Markup whose one node is a `For`, a text, a hole or a component:
        // a unit of that one node, between comments where it may change.
        .for_, .text, .hole, .component => return .{ .nodes = try a.dupe(m.Node.Index, &.{n}) },
        else => return null,
    }
}

/// Whether hole `n` of a `view`'s top level puts elements in place there:
/// another module's root written as pieces, or a call of a helper whose body
/// the walk writes in place (`Page.helper`). A branch is not: at the mount
/// node it is a region (`Page.when`).
fn writtenInPlace(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index) m.Error!bool {
    if (tree.kind(n) != .hole or tree.hole(n).kind != .html) return false;
    if (try cx.programPiece(n)) |facts| {
        // Refused, and reported once, where it stands.
        if (!facts.written) return error.Reported;
        return true;
    }
    const callee = cx.programCallee(n) orelse return false;
    const r = callee.root orelse return false;
    if (callee.maps != 0 or callee.statements) return false;
    return !try fragmentNeedsUnit(cx.arena, tree, tree.root(r).node);
}

/// The children of fragment `n`, each fragment among them read as its own.
fn flatten(a: std.mem.Allocator, tree: *const m.Tree, n: m.Node.Index, out: *std.ArrayList(m.Node.Index)) m.Error!void {
    for (tree.childrenOf(tree.fragment(n).children)) |child| {
        if (tree.kind(child) == .fragment) try flatten(a, tree, child, out) else try out.append(a, child);
    }
}

/// The scope a value parsed alone stands in, at a root (`boundary.md` §9.9
/// (d)): its top element's declaration's namespace, or, for a unit of
/// several nodes, its first element's (§8.2, amended 2026-12-10).
fn rootScope(tree: *const m.Tree, top: UnitTop) parser.Scope {
    const first: ?m.Node.Index = switch (top) {
        .element => |n| n,
        .nodes => |nodes| for (nodes) |n| {
            if (tree.kind(n) == .element) break n;
        } else null,
    };
    const e = first orelse return parser.Scope.root(.html);
    return parser.Scope.root(namespaceOf(tree.elementFacts(tree.element(e).row).namespace));
}

/// Whether markup `n` is a fragment with a `For`, a `Show` or a text hole
/// among its top-level nodes, which the walk of a helper's body cannot put
/// among an element's children in place: a call of it is a value (§8.2,
/// amended 2026-12-10, *A unit of several nodes*).
fn fragmentNeedsUnit(a: std.mem.Allocator, tree: *const m.Tree, n: m.Node.Index) m.Error!bool {
    if (tree.kind(n) != .fragment) return false;
    var list: std.ArrayList(m.Node.Index) = .empty;
    try flatten(a, tree, n, &list);
    for (list.items) |x| switch (tree.kind(x)) {
        .for_, .show => return true,
        .hole => if (textHole(tree.hole(x).kind)) return true,
        else => {},
    };
    return false;
}

/// Whether node `n`, at a unit's top level, is not one the unit writes in
/// place: what a `For`, a region, a value or a `Show` shows changes, so a
/// unit of several nodes that begins or ends with one has a comment there.
fn dynamicChild(tree: *const m.Tree, n: m.Node.Index) bool {
    return switch (tree.kind(n)) {
        .for_, .show, .component => true,
        .hole => !textHole(tree.hole(n).kind),
        else => false,
    };
}

/// The walk of one row's markup (`RowBuild.plan`): what §9's simple form
/// compiles, and the refusals of everything else, each class 1 (§5).
const RowBuild = struct {
    pg: *Page,
    count: u32 = 0,
    ops: std.ArrayList(RowOp) = .empty,
    slots: u32 = 0,
    texts: u32 = 0,
    regions: u32 = 0,
    markers: std.ArrayList(RowMarker) = .empty,
    /// The op of a `For` or a region just planned stands before a comment
    /// the element's walk writes after it, since what follows is not an
    /// element (`RowBuild.placeMarker`).
    marker_wanted: ?usize = null,
    /// The unit is an arm of a branch region, not a `For`'s row: a branch
    /// in it is a region of its own (§8.2, amended 2026-11-23).
    arm: bool = false,
    under_control: u32 = 0,
    events: bool = false,
    stateful: bool = false,
    /// The unit is one of several nodes: an op of target `null` stands at
    /// its top level, where what ends the unit wants a comment (§8.2,
    /// amended 2026-12-10).
    fragment: bool = false,

    /// `For` `n`'s row, planned; `scope` is its parent element's. Its
    /// `fallback` is planned apart: by `forChild` for the page's, by
    /// `RowBuild.fallback` in a unit (§9, amended 2026-11-24).
    fn plan(pg: *Page, n: m.Node.Index, scope: parser.Scope) m.Error!*const RowPlan {
        const tree = pg.tree;
        const cx = pg.cx;
        const f = tree.for_(n);
        // By reference, the rows are matched by the items' identity, which
        // keeps each item from one pass to the next; an item written in
        // place keeps its identity where a copy makes another (§9, amended
        // 2026-11-27 and 2026-12-03; `boundary.md` §9.4.8). The checker
        // refuses a `For` keyed by reference over any item that is not
        // primitive-`eq` (`unkeyed_for`, `for_keyed_by_reference`;
        // `language.md` §11.9), so it never reaches a lowering. A `For` the
        // checker left no decision for is `reference` with no primitive item
        // (`MarkupTree`): it stops the compiler in every build mode, since
        // lowering it would match rows by identity.
        if (f.mode == .reference and !f.item_is_primitive)
            @panic("browser-inline: a `For` keyed by reference over items that are not primitive-`eq` reached the lowering");
        const row = tree.row(f.row);
        if (row.kind == .lambda) if (cx.programBranch(n)) |br| return if (inPlaceRoot(br) == null) valueRow(pg, n) else branchRow(pg, n, br, scope);
        // In markup held as a value, a named row function is applied at
        // each row's `set` and its markup shown as the row's node, as a
        // lambda that calls it is: the block's `s` enters no function in
        // place (§9, amended 2026-12-28).
        if (row.kind == .function) return if (pg.block) valueRow(pg, n) else namedRow(pg, n, scope, "a `For`", true);
        if (row.kind != .markup) return valueRow(pg, n);
        const top = tree.root(row.body).node;
        const ut = try unitTop(pg.a(), tree, top) orelse return later(cx, top, "a `For` row that is `<></>` or not markup");
        return unitOf(pg, ut, scope, true);
    }

    /// The row of `For` or `Show` `n` (`what`) whose row function is a
    /// named function (§9, amended 2026-11-24): the call of it with the
    /// item entered, its body planned as a lambda's would be — one element,
    /// or a branch whose arms are — and its values evaluated, at each
    /// `set`, with its parameters bound to the item and the position.
    fn namedRow(pg: *Page, n: m.Node.Index, scope: parser.Scope, what: []const u8, arm: bool) m.Error!*const RowPlan {
        const cx = pg.cx;
        const tree = pg.tree;
        const not_one = try std.fmt.allocPrint(pg.a(), "{s} whose row function is a function whose body is not one element written in place, or an `if` or a `case` whose arms are each one element or `<></>`,", .{what});
        // A `For`'s row that the walk cannot write in place is a value row
        // (§9, amended 2026-12-10).
        const for_ = tree.kind(n) == .for_;
        const callee = cx.programCallee(n) orelse return if (for_) valueRow(pg, n) else later(cx, n, try std.fmt.allocPrint(pg.a(), "{s} whose row function is not a lambda or a function of the program's own module", .{what}));
        switch (callee.refusal) {
            .none, .branch => {},
            .other_module => return if (for_) valueRow(pg, n) else later(cx, n, try std.fmt.allocPrint(pg.a(), "{s} whose row function is another module's", .{what})),
            .recursive => return if (for_) valueRow(pg, n) else later(cx, n, try std.fmt.allocPrint(pg.a(), "{s} whose row function calls itself", .{what})),
            else => return if (for_) valueRow(pg, n) else later(cx, n, not_one),
        }
        if (callee.maps != 0) return if (for_) valueRow(pg, n) else later(cx, n, "a function returning markup under `Html.map` in the program's own module");
        if (callee.statements) return if (for_) valueRow(pg, n) else later(cx, n, "a function returning markup whose body has `let`s that no hole reads");
        try cx.programInlineEnter(null, n, null, false);
        defer cx.programInlineLeave();
        if (callee.root) |r| {
            const top = tree.root(r).node;
            const ut = try unitTop(pg.a(), tree, top) orelse return if (for_) valueRow(pg, n) else later(cx, n, not_one);
            const p = try unitOf(pg, ut, scope, arm);
            const q = try pg.a().create(RowPlan);
            q.* = p.*;
            q.named = .{ .root = r };
            return q;
        }
        const br = cx.programBranch(n) orelse return if (for_) valueRow(pg, n) else later(cx, n, not_one);
        if (for_ and inPlaceRoot(br) == null) return valueRow(pg, n);
        const p = try branchRow(pg, n, br, scope);
        const q = try pg.a().create(RowPlan);
        q.* = p.*;
        q.named = .{ .root = null };
        return q;
    }

    /// The row of a `For` whose row function's result is a markup value —
    /// another module's markup, a value a function returns, `Html.text` —
    /// which no walk writes in place (§9, amended 2026-12-10): made as an
    /// empty comment, and its `set` shows the block the row function gives
    /// as the row's node (`rowValue`). A block may hold an event and a
    /// control, whose messages go through the dispatcher.
    fn valueRow(pg: *Page, n: m.Node.Index) m.Error!*const RowPlan {
        try pg.value_rows.append(pg.a(), n);
        const p = try pg.a().create(RowPlan);
        p.* = .{ .html = "", .elements = false, .ops = &.{}, .events = true, .stateful = true, .value_row = true };
        return p;
    }

    /// The row of `For` `n` whose top is branch `br` (§9, amended
    /// 2026-11-24): each arm a unit of its own, as a region's arms are
    /// (§8.2, *A branch region*), and the row's node the shown arm's, or an
    /// empty comment for `<></>`.
    fn branchRow(pg: *Page, n: m.Node.Index, br: m.Program.Branch, scope: parser.Scope) m.Error!*const RowPlan {
        const cx = pg.cx;
        const tree = pg.tree;
        const arms = try pg.a().alloc(?RegionUse.Arm, br.arms.len);
        var events = false;
        var stateful = false;
        for (br.arms, arms, 0..) |arm, *out, k| {
            out.* = null;
            if (arm.dead) continue;
            const r = switch (arm.what) {
                .markup, .call => |r| r,
                // An arm that never returns throws as the value is chosen.
                .value => if (arm.never) continue else return later(cx, n, not_when),
            };
            const top = tree.root(r).node;
            // One element, or several nodes (§8.2, amended 2026-12-10).
            const ut = (try unitTop(pg.a(), tree, top)) orelse {
                if (arm.what == .markup and tree.kind(top) == .fragment) continue;
                return later(cx, n, not_when);
            };
            _ = try cx.programBranchEnter(null, n, @intCast(k), false, null);
            defer cx.programInlineLeave();
            const unit_plan = try unitOf(pg, ut, scope, true);
            out.* = .{ .plan = unit_plan, .root = r, .call = arm.what == .call };
            events = events or unit_plan.events;
            stateful = stateful or unit_plan.stateful;
        }
        try pg.armStatementGroups(n, br);
        const p = try pg.a().create(RowPlan);
        p.* = .{ .html = "", .elements = false, .ops = &.{}, .events = events, .stateful = stateful, .branch = arms };
        return p;
    }

    /// The unit whose top element is `top`, in `scope`: a `For`'s row, or
    /// an arm of a branch region (§8.2, amended 2026-11-23).
    fn unit(pg: *Page, top: m.Node.Index, scope: parser.Scope, arm: bool) m.Error!*const RowPlan {
        var b: RowBuild = .{ .pg = pg, .arm = arm };
        const html = try b.element(top, scope, true);
        var out: std.ArrayList(u8) = .empty;
        // The template is parsed alone (§8.2, amended 2026-12-10, *SVG and
        // MathML*): its top element is in the namespace of the place it
        // stands in — an `<a>` or a `<title>` inside an `<svg>` is SVG's —
        // and, at a root, its declaration's. An SVG or a MathML element
        // other than `<svg>` or `<math>` is parsed inside that root, which
        // the template's node is the child of, as Solid's flag 2 does.
        const placed: parser.Namespace = if (scope.svg) .svg else if (scope.math) .mathml else html.ns;
        // An `<svg>` or a `<math>` opens its own namespace wherever it is
        // parsed, so it needs no wrapper: an `<svg>` row in an
        // `<annotation-xml>` wrapped in a `<math>` would be MathML's.
        const root_element = std.mem.eql(u8, html.name, "svg") or std.mem.eql(u8, html.name, "math");
        const wrapper: ?[]const u8 = if (root_element) null else switch (placed) {
            .html => null,
            .svg => "svg",
            .mathml => "math",
        };
        if (wrapper) |w| try out.print(pg.a(), "<{s}>", .{w});
        // Its closing run is left out, the wrapper's with it.
        try serialise(pg.a(), &out, &.{html}, null, true);
        const elements = for (b.ops.items) |op| {
            if (op.target != null) break true;
            switch (op.what) {
                .child_text => |x| if (x.anchor != null) break true,
                .rows => |x| if (x.end != null) break true,
                .region => |x| if (x.end != null) break true,
                .value => |x| if (x.end != null) break true,
                else => {},
            }
        } else false;
        const p = try pg.a().create(RowPlan);
        p.* = .{ .html = out.items, .nodes = try pg.a().dupe(Html, &.{html}), .ns = if (wrapper != null) placed else .html, .elements = elements, .ops = b.ops.items, .events = b.events, .stateful = b.stateful, .markers = b.markers.items, .wrapped = wrapper != null };
        return p;
    }

    /// The unit `top` is, in `scope`: one element's, or one of several
    /// nodes (§8.2, amended 2026-12-10, *A unit of several nodes*).
    fn unitOf(pg: *Page, top: UnitTop, scope: parser.Scope, arm: bool) m.Error!*const RowPlan {
        return switch (top) {
            .element => |n| unit(pg, n, scope, arm),
            .nodes => |nodes| fragmentUnit(pg, nodes, scope, arm),
        };
    }

    /// The unit of several nodes whose top-level nodes are `nodes`, in
    /// `scope` (§8.2, amended 2026-12-10, *A unit of several nodes*): every
    /// element of it numbered, its texts and holes as an element's children
    /// are, a `For`, a region or a value at its top level standing before
    /// the node after it or a comment of its own, and a comment first when
    /// its first node is one of those, so that both its ends are nodes it
    /// writes in place.
    fn fragmentUnit(pg: *Page, nodes: []const m.Node.Index, scope: parser.Scope, arm: bool) m.Error!*const RowPlan {
        const tree = pg.tree;
        const cx = pg.cx;
        var b: RowBuild = .{ .pg = pg, .arm = arm, .fragment = true };
        const mixed = for (nodes) |child| {
            if (tree.kind(child) == .hole and textHole(tree.hole(child).kind)) break true;
        } else false;
        if (mixed and parser.movesText(scope.parent)) return cx.report(nodes[0], "the parser moves text written here out of the table");
        var pending: std.ArrayList(usize) = .empty;
        var out: std.ArrayList(Html) = .empty;
        if (dynamicChild(tree, nodes[0])) {
            try b.markers.append(pg.a(), .{ .parent = null, .index = 0 });
            try out.append(pg.a(), .{ .kind = .marker, .name = "" });
        }
        for (nodes, 0..) |child, ci| switch (tree.kind(child)) {
            .for_ => {
                // Before the element after it, or before a comment of its own:
                // the unit has no end of its own to stand at.
                const before_marker = ci + 1 == nodes.len or tree.kind(nodes[ci + 1]) != .element;
                const p = try plan(pg, child, scope);
                try b.ops.append(pg.a(), .{ .target = null, .what = .{ .rows = .{ .node = child, .plan = p, .end = if (before_marker) null else b.count, .fallback = try b.fallback(child, scope) } } });
                b.events = b.events or p.events;
                b.stateful = b.stateful or p.stateful;
                if (before_marker) b.marker_wanted = b.ops.items.len - 1;
                try b.placeMarker(null, child, "", nodes, &out, &pending);
            },
            .text => {
                if (parser.movesText(scope.parent)) return cx.report(child, "the parser moves text written here out of the table");
                if (mixed) {
                    try pending.append(pg.a(), b.ops.items.len);
                    try b.ops.append(pg.a(), .{ .target = null, .what = .{ .child_text = .{ .anchor = null, .slot = 0, .value = null, .text = tree.string(tree.text(child).text), .number = false } } });
                    continue;
                }
                var text: std.ArrayList(u8) = .empty;
                try escapeText(pg.a(), &text, tree.string(tree.text(child).text));
                try out.append(pg.a(), .{ .kind = .text, .name = text.items });
            },
            .element => {
                const el = try b.element(child, scope, false);
                for (pending.items) |i| b.ops.items[i].what.child_text.anchor = el.target;
                pending.clearRetainingCapacity();
                try out.append(pg.a(), el);
            },
            .hole => {
                const h = tree.hole(child);
                if (!textHole(h.kind)) {
                    if (!b.arm or pg.block) {
                        try b.value(child, null, nodes, ci);
                    } else try b.region(child, null, nodes, ci, scope);
                    try b.placeMarker(null, child, "", nodes, &out, &pending);
                    continue;
                }
                try pending.append(pg.a(), b.ops.items.len);
                try b.ops.append(pg.a(), .{ .target = null, .what = .{ .child_text = .{ .anchor = null, .slot = b.texts, .value = h.value, .text = "", .number = h.kind == .text_number or h.kind == .text_bool } } });
                b.texts += 1;
            },
            .component => {
                if (pg.block) return later(cx, child, "a component in markup held as a value");
                try b.value(child, null, nodes, ci);
                try b.placeMarker(null, child, "", nodes, &out, &pending);
            },
            .show => return later(cx, child, "a `Show` at the top level of markup of several nodes"),
            else => return later(cx, child, "this markup in markup of several nodes"),
        };
        // The namespace the unit is parsed in, as one element's (`unit`):
        // the place's, or, at an HTML place, the one its SVG or MathML
        // elements other than `<svg>` and `<math>` need, which an HTML
        // element beside them would break out of.
        var foreign: ?parser.Namespace = null;
        var plain = false;
        for (out.items) |x| {
            if (x.kind != .element) continue;
            if (x.ns == .html or std.mem.eql(u8, x.name, "svg") or std.mem.eql(u8, x.name, "math")) {
                plain = true;
            } else if (foreign != null and foreign.? != x.ns) {
                return later(cx, nodes[0], "markup of several nodes that mixes SVG and MathML elements");
            } else foreign = x.ns;
        }
        if (foreign != null and plain and !scope.svg and !scope.math) return later(cx, nodes[0], "markup of several nodes that mixes HTML elements with SVG or MathML elements other than `<svg>` and `<math>`");
        const placed: parser.Namespace = if (scope.svg) .svg else if (scope.math) .mathml else foreign orelse .html;
        const wrapper: ?[]const u8 = switch (placed) {
            .html => null,
            .svg => "svg",
            .mathml => "math",
        };
        var html: std.ArrayList(u8) = .empty;
        if (wrapper) |w| try html.print(pg.a(), "<{s}>", .{w});
        try serialise(pg.a(), &html, out.items, null, true);
        const elements = for (b.ops.items) |op| {
            if (op.target != null) break true;
            switch (op.what) {
                .child_text => |x| if (x.anchor != null) break true,
                .rows => |x| if (x.end != null) break true,
                .region => |x| if (x.end != null) break true,
                .value => |x| if (x.end != null) break true,
                else => {},
            }
        } else false;
        const p = try pg.a().create(RowPlan);
        p.* = .{ .html = html.items, .nodes = out.items, .ns = placed, .elements = elements, .ops = b.ops.items, .events = b.events, .stateful = b.stateful, .markers = b.markers.items, .wrapped = wrapper != null, .fragment = true };
        return p;
    }

    fn element(b: *RowBuild, n: m.Node.Index, scope: parser.Scope, top: bool) m.Error!Html {
        const pg = b.pg;
        const tree = pg.tree;
        const cx = pg.cx;
        cx.at(n);
        const e = tree.element(n);
        const facts = tree.elementFacts(e.row);
        const name = tree.string(facts.name);
        const ns = namespaceOf(facts.namespace);
        if (parser.misplacedIn(scope, name, ns)) |why| return cx.report(n, why);
        if (parser.misnested(scope, name)) |why| return cx.report(n, why);
        try elementSinks(cx, tree, n, name, e);
        const target: ?u32 = if (top) null else blk: {
            b.count += 1;
            break :blk b.count - 1;
        };
        // A `For` in a row, the only child of its element: synced by the
        // row's `set`, before the element's own attributes are written (a
        // `select`'s `value` chooses among the options its rows make).
        const own_children = tree.childrenOf(e.children);
        const rows = !facts.void and own_children.len == 1 and tree.kind(own_children[0]) == .for_;
        const below_control = !rows and controlled(tree, e);
        if (below_control) b.under_control += 1;
        defer if (below_control) {
            b.under_control -= 1;
        };
        if (rows) {
            if (parser.contentIn(scope, name) != .normal) return later(cx, n, "the content of an element whose content the parser reads as text");
            if (b.under_control != 0) return later(cx, own_children[0], controlled_for);
            const p = try plan(pg, own_children[0], scope.enter(name));
            try b.ops.append(pg.a(), .{ .target = target, .what = .{ .rows = .{ .node = own_children[0], .plan = p, .end = null, .fallback = try b.fallback(own_children[0], scope.enter(name)) } } });
            b.events = b.events or p.events;
            b.stateful = b.stateful or p.stateful;
        }
        var attributes: std.ArrayList(u8) = .empty;
        for (tree.itemsOf(e.items), 0..) |it, i| try b.item(n, target, ns != .html or foreignScope(scope), it, e.items.start + @as(u32, @intCast(i)), &attributes);
        const base: Html = .{ .kind = .element, .name = name, .attributes = attributes.items, .target = target, .ns = ns };
        if (facts.void) {
            var out = base;
            out.void = true;
            return out;
        }
        const inner = scope.enter(name);
        const children = tree.childrenOf(e.children);
        if (parser.contentIn(scope, name) != .normal and children.len != 0 and !constantText(tree, scope, name, children)) return later(cx, n, "the content of an element whose content the parser reads as text");
        if (rows) return base;
        // Texts and text holes only, a hole among them: the element's text
        // is one write, as a unit's (§8.2).
        var holes: u32 = 0;
        const texts = for (children) |child| {
            switch (tree.kind(child)) {
                .text => {},
                .hole => if (textHole(tree.hole(child).kind)) {
                    holes += 1;
                } else break false,
                else => break false,
            }
        } else true;
        if (texts and holes != 0) {
            if (parser.movesText(inner.parent)) return cx.report(n, "the parser moves text written here out of the table");
            var parts: std.ArrayList(Part) = .empty;
            var string = true;
            for (children) |child| switch (tree.kind(child)) {
                .text => try parts.append(pg.a(), .{ .text = tree.string(tree.text(child).text) }),
                else => {
                    const h = tree.hole(child);
                    if ((h.kind == .text_number or h.kind == .text_bool)) string = false;
                    try parts.append(pg.a(), .{ .value = h.value });
                },
            };
            try b.ops.append(pg.a(), .{ .target = target, .what = .{ .text = .{ .parts = parts.items, .string = string or parts.items.len > 1 } } });
            return base;
        }
        // Elements beside text holes: each text a node `make` creates
        // before the element after it, one per text or hole, as
        // `browser-tea` keeps them.
        const mixed = for (children) |child| {
            if (tree.kind(child) == .hole and textHole(tree.hole(child).kind)) break true;
        } else false;
        if (mixed and parser.movesText(inner.parent)) return cx.report(n, "the parser moves text written here out of the table");
        var pending: std.ArrayList(usize) = .empty;
        var out: std.ArrayList(Html) = .empty;
        for (children, 0..) |child, ci| switch (tree.kind(child)) {
            .for_ => {
                if (b.under_control != 0) return later(cx, child, controlled_for);
                // Before the element after it, at the end, or before an empty
                // comment of its own when anything else follows (§9, amended
                // 2026-11-24); `forEnd` refuses one beside a control's value.
                const before_marker = ci + 1 != children.len and tree.kind(children[ci + 1]) != .element;
                const end = try forEnd(pg, e, if (before_marker) children[0 .. ci + 1] else children, ci, b.count);
                const p = try plan(pg, child, inner);
                try b.ops.append(pg.a(), .{ .target = target, .what = .{ .rows = .{ .node = child, .plan = p, .end = end, .fallback = try b.fallback(child, inner) } } });
                b.events = b.events or p.events;
                if (before_marker) b.marker_wanted = b.ops.items.len - 1;
                try b.placeMarker(target, child, name, children, &out, &pending);
                b.stateful = b.stateful or p.stateful;
            },
            .text => {
                if (parser.movesText(inner.parent)) return cx.report(child, "the parser moves text written here out of the table");
                if (mixed) {
                    try pending.append(pg.a(), b.ops.items.len);
                    try b.ops.append(pg.a(), .{ .target = target, .what = .{ .child_text = .{ .anchor = null, .slot = 0, .value = null, .text = tree.string(tree.text(child).text), .number = false } } });
                    continue;
                }
                var text: std.ArrayList(u8) = .empty;
                try escapeText(pg.a(), &text, tree.string(tree.text(child).text));
                try out.append(pg.a(), .{ .kind = .text, .name = text.items });
            },
            .element => {
                const el = try b.element(child, inner, false);
                for (pending.items) |i| b.ops.items[i].what.child_text.anchor = el.target;
                pending.clearRetainingCapacity();
                try out.append(pg.a(), el);
            },
            .hole => {
                const h = tree.hole(child);
                if (!textHole(h.kind)) {
                    // A block's, or a `For` row's, hole of markup is a value
                    // shown as blocks (§8.2, amended 2026-12-10); an arm's is
                    // a branch region when it is a branch.
                    if (!b.arm or pg.block) {
                        try b.value(child, target, children, ci);
                    } else try b.region(child, target, children, ci, inner);
                    try b.placeMarker(target, child, name, children, &out, &pending);
                    continue;
                }
                try pending.append(pg.a(), b.ops.items.len);
                try b.ops.append(pg.a(), .{ .target = target, .what = .{ .child_text = .{ .anchor = null, .slot = b.texts, .value = h.value, .text = "", .number = h.kind == .text_number or h.kind == .text_bool } } });
                b.texts += 1;
            },
            .component => {
                if (pg.block) return later(cx, child, "a component in markup held as a value");
                try b.value(child, target, children, ci);
                try b.placeMarker(target, child, name, children, &out, &pending);
            },
            .show => return later(cx, child, "a `Show` in a `For` row or an arm of a branch"),
            else => return later(cx, child, "this markup in a `For` row"),
        };
        var el = base;
        el.children = out.items;
        return el;
    }

    /// The comment the op just planned stands before, if it wants one,
    /// written after `out`, the children of the element at `target` so far
    /// in the template, as the child the parser makes next (§9, amended
    /// 2026-11-24). A text made before it — `pending` — is made before the
    /// comment, so the op's nodes stand between the two, as written.
    fn placeMarker(b: *RowBuild, target: ?u32, at: m.Node.Index, name: []const u8, children: []const m.Node.Index, out: *std.ArrayList(Html), pending: *std.ArrayList(usize)) m.Error!void {
        const pg = b.pg;
        const i = b.marker_wanted orelse return;
        b.marker_wanted = null;
        // The parser drops a newline right after a `<pre>` or a `<listing>`
        // start tag, so a text that begins with one would not be the node
        // the comment's place counts (the review of this slice: a
        // `TypeError` in Chrome, which happy-dom does not show).
        if ((std.mem.eql(u8, name, "pre") or std.mem.eql(u8, name, "listing")) and children.len != 0 and pg.tree.kind(children[0]) == .text and std.mem.startsWith(u8, pg.tree.string(pg.tree.text(children[0]).text), "\n"))
            return later(pg.cx, at, "a `For` or a branch followed by text in a `pre` whose first text begins with a newline");
        const k: u32 = @intCast(b.markers.items.len);
        try b.markers.append(pg.a(), .{ .parent = target, .index = domIndex(out.items) });
        try out.append(pg.a(), .{ .kind = .marker, .name = "" });
        switch (b.ops.items[i].what) {
            .rows => |*x| x.marker = k,
            .region => |*x| x.marker = k,
            .value => |*x| x.marker = k,
            else => unreachable,
        }
        for (pending.items) |pi| b.ops.items[pi].what.child_text.anchor_marker = k;
        pending.clearRetainingCapacity();
    }

    /// The `fallback` of `For` `n` in this unit (§9, amended 2026-11-24),
    /// planned as the page's is, a region of the unit's own; null for none
    /// or `<></>`.
    fn fallback(b: *RowBuild, n: m.Node.Index, scope: parser.Scope) m.Error!?RowFallback {
        const pg = b.pg;
        if (pg.tree.for_(n).fallback == null) return null;
        const arm = try pg.fallbackArm(n, scope, "a `For`") orelse return null;
        b.events = b.events or arm.plan.events;
        b.stateful = b.stateful or arm.plan.stateful;
        b.regions += 1;
        return .{ .arm = arm, .slot = b.regions - 1 };
    }

    /// An `html` hole `n`, child `ci` of the element at `target` whose
    /// children are `children`, in a unit: a branch region of the unit
    /// (§8.2, amended 2026-11-23), its arms units of their own. Any other
    /// markup a hole holds — a helper's, another module's, a value — is
    /// refused.
    fn region(b: *RowBuild, n: m.Node.Index, target: ?u32, children: []const m.Node.Index, ci: usize, scope: parser.Scope) m.Error!void {
        const pg = b.pg;
        const cx = pg.cx;
        const tree = pg.tree;
        // A call of a view helper whose body is the branch (§8.4, amended
        // 2026-11-23): the call entered, its parameters bound, and the
        // helper's branch a region of the unit.
        var helper = false;
        // Markup under `Html.map` is a value, as at the page's own hole
        // (`Page.helper`; §8.2, amended 2026-12-10, #2869).
        if (cx.programCallee(n)) |callee| if (callee.maps != 0) return b.value(n, target, children, ci);
        const br = cx.programBranch(n) orelse br: {
            // Any other markup the hole holds is a value (§8.2, amended
            // 2026-12-10).
            const callee = cx.programCallee(n) orelse return b.value(n, target, children, ci);
            if (callee.root != null or callee.refusal != .branch) return b.value(n, target, children, ci);
            if (callee.maps != 0) return later(cx, n, "a function returning markup under `Html.map` in the program's own module");
            if (callee.statements) return later(cx, n, "a helper whose body has `let`s before its `if` or `case`");
            try cx.programInlineEnter(null, n, null, false);
            helper = true;
            break :br cx.programBranch(n) orelse {
                cx.programInlineLeave();
                return later(cx, n, not_when);
            };
        };
        // A branch with an arm that is markup computed at run time is a
        // value of the unit, as at the page's own hole (`Page.when`; §8.2,
        // amended 2026-12-10, A5: a hole of markup in a `For`'s row).
        if (inPlaceRoot(br) == null) {
            if (helper) cx.programInlineLeave();
            return b.value(n, target, children, ci);
        }
        defer if (helper) cx.programInlineLeave();
        if (b.under_control != 0) return later(cx, n, "a branch inside a control whose value changes");
        // Before the element after it, at its element's end, or before an
        // empty comment of its own when anything else follows it (§9,
        // amended 2026-11-24).
        // At the top level of a unit of several nodes, the end too: the unit
        // has no end of its own to stand at (§8.2, amended 2026-12-10).
        const before_marker = (ci + 1 != children.len and tree.kind(children[ci + 1]) != .element) or (ci + 1 == children.len and target == null and b.fragment);
        const end: ?u32 = if (ci + 1 == children.len or before_marker) null else b.count;
        const arms = try pg.a().alloc(?RegionUse.Arm, br.arms.len);
        var any = false;
        for (br.arms, arms, 0..) |arm, *out, k| {
            out.* = null;
            if (arm.dead) continue;
            const r = switch (arm.what) {
                .markup, .call => |r| r,
                // An arm that never returns throws as the value is chosen,
                // and shows nothing.
                .value => if (arm.never) continue else return later(cx, n, not_when),
            };
            const top = tree.root(r).node;
            // One element, or several nodes (§8.2, amended 2026-12-10).
            const ut = (try unitTop(pg.a(), tree, top)) orelse {
                if (arm.what == .markup and tree.kind(top) == .fragment) continue;
                return later(cx, n, not_when);
            };
            _ = try cx.programBranchEnter(null, n, @intCast(k), false, null);
            defer cx.programInlineLeave();
            const unit_plan = try unitOf(pg, ut, scope, true);
            out.* = .{ .plan = unit_plan, .root = r, .call = arm.what == .call };
            any = true;
            b.events = b.events or unit_plan.events;
            b.stateful = b.stateful or unit_plan.stateful;
        }
        if (!any) return later(cx, n, not_when);
        try pg.armStatementGroups(n, br);
        try b.ops.append(pg.a(), .{ .target = target, .what = .{ .region = .{ .node = n, .arms = arms, .end = end, .slot = b.regions, .helper = helper } } });
        if (before_marker) b.marker_wanted = b.ops.items.len - 1;
        b.regions += 1;
    }

    /// An `html` hole `n`, child `ci` of the element at `target` whose
    /// children are `children`, whose value is markup, a `Maybe` or a list
    /// of it, shown as blocks (§8.2, amended 2026-12-10, *A markup value at
    /// run time*): before the element after it, at its element's end, or
    /// before an empty comment of its own, as a region stands.
    fn value(b: *RowBuild, n: m.Node.Index, target: ?u32, children: []const m.Node.Index, ci: usize) m.Error!void {
        const pg = b.pg;
        const tree = pg.tree;
        if (b.under_control != 0) return later(pg.cx, n, "markup held as a value inside a control whose value changes");
        // At the top level of a unit of several nodes, the end too (§8.2,
        // amended 2026-12-10).
        const before_marker = (ci + 1 != children.len and tree.kind(children[ci + 1]) != .element) or (ci + 1 == children.len and target == null and b.fragment);
        const end: ?u32 = if (ci + 1 == children.len or before_marker) null else b.count;
        try b.ops.append(pg.a(), .{ .target = target, .what = .{ .value = .{ .node = n, .end = end, .slot = b.regions } } });
        if (before_marker) b.marker_wanted = b.ops.items.len - 1;
        b.regions += 1;
        // A block may hold an event: its messages go through the dispatcher.
        b.events = true;
    }

    /// An attribute or an event of row element `n` (`target`): a constant
    /// one in the template, any other an op of `set`.
    fn item(b: *RowBuild, n: m.Node.Index, target: ?u32, foreign: bool, it: m.Item, index: u32, out: *std.ArrayList(u8)) m.Error!void {
        const pg = b.pg;
        const tree = pg.tree;
        const cx = pg.cx;
        switch (it.kind) {
            .attribute => {},
            .event => {
                // In a block, a message written as a literal is the value it
                // sends through the dispatcher (§8.2, amended 2026-12-10).
                if (it.value.kind != .dynamic and !(pg.block and it.value.kind == .constant)) return limit(cx, n, "this event's handler is a message written as a literal, which `browser-inline` cannot route to a key");
                try b.ops.append(pg.a(), .{ .target = target, .what = .{ .event = .{ .item = it, .index = index, .slot = b.slots } } });
                b.slots += 1;
                b.events = true;
                return;
            },
            .escape => {},
            else => return later(cx, n, "this attribute"),
        }
        const name = tree.string(it.name);
        // An attribute of an SVG or MathML element whose prefix the parser
        // gives a namespace (`xlink:href`) is written in it, as the parser
        // puts a constant one (§8.2, amended 2026-12-10, *SVG and MathML*).
        const ns_uri: ?[]const u8 = if (foreign) attributeNamespace(name) else null;
        var stateful = false;
        var attribute_only = false;
        var property: ?[]const u8 = null;
        if (it.attribute != .none) {
            const f = tree.attributeFacts(it.attribute);
            // A `raw` attribute: one write of its own, the runtime's `rawHtml`,
            // which writes the content when the value differs from the one
            // it last wrote (§8.2, amended 2026-12-11, *raw HTML*).
            if (f.raw) {
                if (cx.build.prerender != .none) return later(cx, n, "an attribute written as raw HTML, on a page that prerenders,");
                const operand: Operand = switch (it.value.kind) {
                    .constant => .{ .literal = it.value.constant },
                    .dynamic => .{ .value = it.value.dynamic.? },
                    else => return later(cx, n, "this attribute's value"),
                };
                try b.ops.append(pg.a(), .{ .target = target, .what = .{ .prop = .{ .value = operand, .key = null, .attribute = name, .attribute_only = false, .url = false, .raw = true } } });
                return;
            }
            // A class or style list in place: its entries that change are
            // written at each `set` (§8.2, *A class or style list*).
            if ((f.classes and it.class == .class_list) or (f.styles and it.class == .style_list)) {
                for (try listEntries(pg, n, it, out)) |e| try b.ops.append(pg.a(), .{ .target = target, .what = .{ .entry = e } });
                return;
            }
            attribute_only = (f.classes or f.styles) and it.class == .string;
            if ((f.classes or f.styles) and !attribute_only) return later(cx, n, "this class or style attribute");
            if (f.property) |prop| property = tree.string(prop);
            stateful = f.stateful;
        }
        // A URL, as a unit's (§10.5, amended 2026-11-05).
        if (it.url) {
            const plain = std.mem.indexOfScalar(u8, name, ':') == null or ns_uri != null or !foreign;
            switch (it.value.kind) {
                .constant => {
                    const c = it.value.constant;
                    switch (c.kind) {
                        .string => {
                            const text = tree.string(c.text);
                            if (scriptUrl(text)) |script| return writeValue(pg.a(), out, name, if (script) "" else text);
                            if (!plain) return later(cx, n, "a URL whose first characters are outside ASCII, in an attribute with a namespace prefix");
                            try b.ops.append(pg.a(), .{ .target = target, .what = .{ .prop = .{ .value = .{ .text = text }, .key = null, .attribute = name, .attribute_only = true, .url = true, .namespace = ns_uri } } });
                            return;
                        },
                        .number => return writeAttribute(pg.a(), out, name, c, tree),
                        else => return later(cx, n, "an attribute that holds a URL"),
                    }
                },
                .dynamic => {
                    if (it.class != .string) return later(cx, n, "an attribute that holds a URL, whose value changes and is not a `String`");
                    if (!plain) return later(cx, n, "an attribute with a namespace prefix that holds a URL and whose value changes");
                    try b.ops.append(pg.a(), .{ .target = target, .what = .{ .prop = .{ .value = .{ .value = it.value.dynamic.? }, .key = null, .attribute = name, .attribute_only = true, .url = true, .namespace = ns_uri } } });
                    return;
                },
                else => return later(cx, n, "an attribute that holds a URL"),
            }
        }
        switch (it.value.kind) {
            .constant => {
                // A constant value of a control: an op of `set`, which runs
                // whenever the unit's controls are written back (§8.3,
                // amended 2026-12-11).
                if (stateful) {
                    const key: ?[]const u8 = if (property) |prop| (if (std.mem.eql(u8, prop, "value")) null else prop) else return later(cx, n, "a constant value of a control");
                    b.stateful = true;
                    try b.ops.append(pg.a(), .{ .target = target, .what = .{ .prop = .{ .value = .{ .literal = it.value.constant }, .key = key, .attribute = name, .attribute_only = false, .url = false, .stateful = true } } });
                    return;
                }
                return writeAttribute(pg.a(), out, name, it.value.constant, tree);
            },
            .dynamic => {},
            else => return later(cx, n, "this attribute's value"),
        }
        // A `Bool` attribute of an SVG or MathML element: the property of its
        // name that HTML's has, `hidden`, is no attribute there (§8.2, amended
        // 2026-12-10, *SVG and MathML*).
        if (foreign and it.class == .bool and property == null) return later(cx, n, "a `Bool` attribute whose value changes, on an element of the SVG or MathML namespace,");
        const key: ?[]const u8 = if (attribute_only) null else if (property) |prop|
            (if (std.mem.eql(u8, prop, "value")) null else prop)
        else if (it.class == .bool and isBoolProperty(name))
            name
        else if ((std.mem.indexOfScalar(u8, name, ':') == null or ns_uri != null or !foreign) and (it.class == .string or it.class == .int or it.class == .float)) {
            // No DOM property: the attribute itself, its value a string.
            try b.ops.append(pg.a(), .{ .target = target, .what = .{ .prop = .{ .value = .{ .value = it.value.dynamic.? }, .key = null, .attribute = name, .attribute_only = true, .url = false, .number = it.class != .string, .namespace = ns_uri } } });
            return;
        } else return later(cx, n, "an attribute that is not a DOM property and whose value changes");
        if (stateful) b.stateful = true;
        try b.ops.append(pg.a(), .{ .target = target, .what = .{ .prop = .{ .value = .{ .value = it.value.dynamic.? }, .key = key, .attribute = name, .attribute_only = attribute_only, .url = false, .stateful = stateful } } });
    }
};

fn addKind(a: std.mem.Allocator, kinds: *std.ArrayList([]const u8), k: []const u8) m.Error!void {
    for (kinds.items) |x| if (std.mem.eql(u8, x, k)) return;
    try kinds.append(a, k);
}

fn kindLess(_: void, x: []const u8, y: []const u8) bool {
    return std.mem.lessThan(u8, x, y);
}

fn copyKinds(a: std.mem.Allocator, kinds: []const []const u8) m.Error![]const []const u8 {
    const out = try a.alloc([]const u8, kinds.len);
    for (out, kinds) |*o, k| o.* = try a.dupe(u8, k);
    return out;
}

fn runOf(runs: []const Run, piece_index: u32) ?Run {
    for (runs) |r| if (piece_index >= r.start and piece_index < r.start + r.len) return r;
    return null;
}

/// One eager arm of a unit, as the hydrating mount reads it
/// (`prerender.md` §6.2): the index of its element in the unit's table —
/// the top element is 0, its descendant of place `n` is `n + 1` — how many
/// elements the arm holds, its own and its descendants, and the index of
/// its parent.
const ArmRun = struct { at: u32, len: u32, parent: u32 };

/// A unit's elements in document order, as the hydrating mount's table
/// holds them (`prerender.md` §6.2, §6.4): each one's name, lower case, as
/// the page's `localName` gives it, every one checked in every build
/// (§6.4, amended 2026-10-29, #1186); and the unit's eager arms in document
/// order, which is the order of their ordinals (§4.1).
const Layout = struct {
    a: std.mem.Allocator,
    names: std.ArrayList([]const u8) = .empty,
    arms: std.ArrayList(ArmRun) = .empty,

    /// The unit of `pg`, whose top element is `top`.
    fn unit(l: *Layout, pg: *Page, top: Html) m.Error!void {
        const arm_at = try l.a.alloc(bool, pg.count);
        @memset(arm_at, false);
        for (pg.writes.items) |w| if (w.what == .when) {
            arm_at[w.target.?] = true;
        };
        try l.push(top.name, top.ns);
        try l.walk(top.children, 0, 0, arm_at, pg.pieces.items);
        std.debug.assert(l.names.items.len == pg.count + 1);
    }

    /// The `localName` the page's parser gives the element: an HTML or a
    /// MathML name lower-cased, an SVG name in the case the parser's table of
    /// SVG names restores (`foreignObject`, `linearGradient`), which the
    /// vocabulary declares (§8.2, amended 2026-12-10, *SVG and MathML*).
    fn push(l: *Layout, name: []const u8, ns: parser.Namespace) m.Error!void {
        if (ns == .svg) return l.names.append(l.a, name);
        const lower = try l.a.alloc(u8, name.len);
        _ = std.ascii.lowerString(lower, name);
        try l.names.append(l.a, lower);
    }

    /// `nodes`, the children of the element at index `parent`, of the unit
    /// whose top element is at index `base`: the program's, or a piece's.
    fn walk(l: *Layout, nodes: []const Html, parent: u32, base: u32, arm_at: []const bool, pieces: []const PieceUse) m.Error!void {
        for (nodes) |n| switch (n.kind) {
            .text, .marker => {},
            .element => {
                const at: u32 = @intCast(l.names.items.len);
                std.debug.assert(base + n.target.? + 1 == at);
                try l.push(n.name, n.ns);
                const arm = arm_at.len != 0 and arm_at[at - base - 1];
                const slot = l.arms.items.len;
                if (arm) try l.arms.append(l.a, .{ .at = at, .len = 0, .parent = parent });
                try l.walk(n.children, at, base, arm_at, pieces);
                if (arm) l.arms.items[slot].len = @as(u32, @intCast(l.names.items.len)) - at;
            },
            // Another module's root: its top element, its elements and its
            // arms, numbered after its top element's index.
            .piece => {
                const u = pieces[n.piece];
                const at: u32 = @intCast(l.names.items.len);
                std.debug.assert(u.target + 1 == at);
                try l.push(u.data.top, u.data.nodes[0].ns);
                for (u.data.arm_runs) |r| try l.arms.append(l.a, .{ .at = r.at + at, .len = r.len, .parent = r.parent + at });
                try l.walk(u.data.nodes[0].children, at, at, &.{}, &.{});
                std.debug.assert(l.names.items.len == at + 1 + u.data.count);
            },
        };
    }
};

/// Where a piece's top element stands: its parent's place (null: the top
/// node) and its place among the parent's element children.
const Place = struct { parent: ?u32, at: u32 };

/// The places of the pieces among `nodes`, numbered as `element` and
/// `pieceHole` number them; false when a piece's number is not the one the
/// walk counts, which then says nothing of where pieces stand.
fn placesOf(nodes: []const Html, parent: ?u32, count: *u32, pieces: []const PieceUse, places: []?Place) bool {
    var at: u32 = 0;
    for (nodes) |n| switch (n.kind) {
        .text, .marker => {},
        .element => {
            const t = count.*;
            count.* += 1;
            at += 1;
            if (!placesOf(n.children, t, count, pieces, places)) return false;
        },
        .piece => {
            const u = pieces[n.piece];
            if (u.target != count.*) return false;
            places[n.piece] = .{ .parent = parent, .at = at };
            at += 1;
            count.* += 1 + u.data.count;
        },
    };
    return true;
}

/// Whether the elements and pieces among `nodes` are numbered in the
/// document order the parser makes them in, from `count.*` on: an element
/// the next place, then its descendants; a piece's top element the next
/// place, then its own elements (`pieceHole`). `Page.checkNumbering`'s
/// walk.
fn numbered(nodes: []const Html, count: *u32, pieces: []const PieceUse) bool {
    for (nodes) |n| switch (n.kind) {
        .text, .marker => {},
        .element => {
            if (n.target != count.*) return false;
            count.* += 1;
            if (!numbered(n.children, count, pieces)) return false;
        },
        .piece => {
            const u = pieces[n.piece];
            if (u.target != count.*) return false;
            count.* += 1 + u.data.count;
        },
    };
    return true;
}

/// One program's page, as the lowering builds it.
const Page = struct {
    cx: *m.Context,
    tree: *const m.Tree,
    p: *const m.Program,
    index: m.Root.Index,
    /// `letUseOf` and `readsLet`, worked out once for each `let` of the
    /// view's root (#3256).
    view_let_use: []const LetUse = &.{},
    view_let_readers: []?std.AutoHashMapUnmanaged(m.Value.Index, void) = &.{},
    /// The view's static markup, as nodes.
    top_nodes: []const Html = &.{},
    /// How many descendants of the top element are numbered.
    count: u32 = 0,
    ctxs: std.ArrayList(Ctx) = .empty,
    writes: std.ArrayList(Write) = .empty,
    guarded_ctx: []bool = &.{},
    unsafe_ctx: []bool = &.{},
    events: std.ArrayList(Event) = .empty,
    functions: std.ArrayList(Function) = .empty,
    /// The mount's body, the model's name, the top node and its
    /// descendants by place.
    body: m.Block = undefined,
    model: m.Name = undefined,
    node: ?m.Name = null,
    elements: ?m.Name = null,
    /// `elements` is the one element code refers to, not the list.
    single: bool = false,
    /// The client of a prerendering build (`prerender.md` §6.2):
    /// `elements` is the hydrating mount's table, the top element at 0 and
    /// its descendant of place `n` at `n + 1`, and every piece's table is
    /// cut from it.
    hydrating: bool = false,
    /// A hydrating application's: the `Url` its `init` was handed, which
    /// the mount compares the page's address with once `onUrlChange`
    /// listens (`prerender.md` §7.3).
    route_url: ?m.Name = null,
    /// The client of a prerendering build, whose page may hold input made
    /// before the takeover (`prerender.md` §6.5, amended 2026-10-29): each
    /// listener is wired through the runtime's `listen`, which notes it for
    /// the delivery.
    taking: bool = false,
    /// The handlers by key, named when something first calls one.
    handlers: []?m.Name = &.{},
    /// Per key, the buckets of the stateful controls its events are on.
    controls: []std.ArrayList(m.Program.BucketRef) = &.{},
    /// Per key, the writes of the constant values of controls its events
    /// are on, which no bucket holds: its handler makes them after its pass
    /// (§8.3, amended 2026-12-11).
    constant_controls: []std.ArrayList(u32) = &.{},
    /// The bucket of the value holes and branch regions that read nothing
    /// and may show a control: no key's pass reaches them, so every handler
    /// passes it after its own pass, which sets their blocks or arm again
    /// with what they show (`valueAgain`, `armAgain`; §8.3, amended
    /// 2026-12-11). Made with the first such binding.
    value_rerun: ?m.Name = null,
    /// The binding being written is one of `value_rerun`'s: `valueKept`,
    /// `armKept`.
    keep_value: bool = false,
    /// The block of the binding function being written in pieces
    /// (`writeFunction`, `chunk_size`): a call's argument bound once
    /// (`enter`) is declared there, so every piece sees it.
    chunk_outer: ?m.Block = null,
    /// The binding functions are being written: every pass that decides
    /// their facts has run (`writeUnsafe`).
    writing: bool = false,
    /// `writeUnsafe`'s answers while `writing`, by write and `under`.
    unsafe_memo: std.AutoHashMapUnmanaged(u64, bool) = .empty,
    /// The buckets of the value holes: every message the dispatcher hands a
    /// handler writes them back (§8.2, amended 2026-12-10, A3).
    value_controls: std.ArrayList(m.Program.BucketRef) = .empty,
    dispatch: ?m.Name = null,
    /// A set of subscriptions that depends on the model (§3, amended
    /// 2026-11-23): the name of the program's live subscriptions, which the
    /// mount makes and each handler whose writes conflict with what
    /// `subscriptions` reads hands the set again. Null: a fixed set.
    live: ?m.Name = null,
    /// A document's function that writes its title (§10).
    retitle: ?m.Name = null,
    /// The page is another module's root, written as pieces (`piece`).
    piece: bool = false,
    pieces: std.ArrayList(PieceUse) = .empty,
    /// The page's `For`s (§9, amended 2026-11-23), and whether a row of
    /// one has an event: the page then has its dispatcher.
    fors: std.ArrayList(ForUse) = .empty,
    row_events: bool = false,
    /// The read sets of the statements of the arms planned so far — of a
    /// unit's branch regions and of rows whose top is a branch (§8.2,
    /// amended 2026-11-24, *An arm's statements*): a `For`, a `Show` or a
    /// region whose units hold them is written in their read sets too.
    statement_groups: std.ArrayList(u32) = .empty,
    /// The texts of elements that mix elements and text holes (§8.2,
    /// amended 2026-11-24), in document order.
    texts: std.ArrayList(TextUse) = .empty,
    /// The comments a `For`, a region or a `Show` followed by anything but
    /// an element stands before (§8.2, amended 2026-11-24), in document
    /// order; and the one a `For`, a region or a `Show` just placed asks
    /// its element to write after it.
    markers: std.ArrayList(Marker) = .empty,
    marker_wanted: ?u32 = null,
    /// The page's branch regions (§8.2, amended 2026-11-23).
    regions: std.ArrayList(RegionUse) = .empty,
    /// The `view`'s body is a branch (`Program.view_branch`): the page has
    /// no root of its own, and `index` names none of its `let`s.
    rootless: bool = false,
    /// The `view` computes its markup (`valueView`): the page has no root,
    /// and its one value hole shows `view model`.
    value_view: bool = false,
    /// The walk is below a control whose value changes, not as its only
    /// child's `For`: a `For` there is refused (§9, amended 2026-11-23).
    under_control: u32 = 0,
    /// The root plan (§8.4, amended 2026-10-22): this unit's row of the
    /// program's table; a piece's holders, one per argument of its
    /// function; the names of its own row and of the program's table, and
    /// whether its code reads them; the program's model cell.
    row: ?u32 = null,
    holders: []const m.Name = &.{},
    own: ?m.Name = null,
    table: ?m.Name = null,
    used_own: bool = false,
    used_table: bool = false,
    cell: ?m.Name = null,
    /// Per `let` of the view's root, its memo slot when several binding
    /// functions read it (§8.2, amended 2026-11-23); and the groups of the
    /// view's statements, null when it has none.
    memo: []?m.Name = &.{},
    memo_mask: []const bool = &.{},
    statements: ?[]const u32 = null,
    /// The page's holes whose value is markup, a `Maybe` or a list of it,
    /// shown as blocks (§8.2, amended 2026-12-10, *A markup value at run
    /// time*).
    values: std.ArrayList(ValueUse) = .empty,
    /// The walk plans a block's kind: a markup root that is a value
    /// (`root`), whose `set` reads its values from the block's `v`
    /// (`block_v`), in the order of `block_values`, and whose `make` takes
    /// the dispatcher `block_d`.
    block: bool = false,
    block_values: std.ArrayList(m.Value.Index) = .empty,
    block_v: m.Name = undefined,
    block_d: m.Name = undefined,
    /// The block instance a block's `set` writes (`s`'s first parameter),
    /// whose `d` is the dispatcher its rows' `make` is handed, and how
    /// many rows deep the walk of a block's `set` is: a row's values are
    /// its own, evaluated by its `set` (§9; §8.2, amended 2026-12-10, A3).
    block_inst: ?m.Name = null,
    in_row: u32 = 0,
    /// The holes of the block's markup whose value is markup: a call's
    /// arguments are evaluated where the block is.
    block_holes: std.ArrayList(m.Node.Index) = .empty,
    /// The `For`s whose rows are value rows (`RowBuild.valueRow`): a named
    /// row function of one is evaluated where the `For` stands.
    value_rows: std.ArrayList(m.Node.Index) = .empty,
    /// The `view` is several top-level nodes (§8.2, amended 2026-12-10, *A
    /// unit of several nodes*): every element of it is numbered, `null` names
    /// the mount node, and the page's string is parsed into the fragment
    /// `frag`, which `mountAll` puts at the mount node after the first pass.
    multi_top: bool = false,
    frag: ?m.Name = null,

    fn a(pg: *Page) std.mem.Allocator {
        return pg.cx.arena;
    }

    /// The values evaluating hole `n`'s value evaluates, into `out`: its
    /// value, or for a call (`Hole.call`), whose value is made of its callee
    /// and its arguments where it is read, its arguments.
    fn holeEvaluated(pg: *Page, n: m.Node.Index, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        const h = pg.tree.hole(n);
        const call = h.call orelse return out.append(pg.a(), h.value);
        for (0..call.args.len) |i| try out.append(pg.a(), call.args.at(@intCast(i)));
    }

    /// Value `v` where a unit's `set` reads it: what the context evaluated,
    /// or in a block's kind, its place in the block's values.
    fn val(pg: *Page, v: m.Value.Index) m.Error!m.Expr {
        if (!pg.block or pg.in_row != 0) return pg.cx.value(v);
        const js = pg.cx.js;
        const k = std.mem.indexOfScalar(m.Value.Index, pg.block_values.items, v) orelse k: {
            try pg.block_values.append(pg.a(), v);
            break :k pg.block_values.items.len - 1;
        };
        return js.index(try js.name(pg.block_v), try pg.num(@intCast(k)));
    }

    /// The block markup root `index` evaluates to, its top node `top` one
    /// element (§8.2, amended 2026-12-10): `{ k, v }`, its kind hoisted once
    /// per root — a template, `m`, which clones it, finds its elements and
    /// wires its events to the dispatcher it is handed, and `s`, which writes
    /// the block's values `v` into an instance — and its values, evaluated
    /// where the markup is, in the order `s` reads them.
    /// A block kind's template holder, `{ h }`, which `valueClone` parses at
    /// the first clone; `{ h, w }` for a unit of several nodes, `w` whether
    /// it is wrapped (`fragmentClone`; §8.2, amended 2026-12-10).
    fn holder(pg: *Page, p: *const RowPlan) m.Error!m.Expr {
        const js = pg.cx.js;
        // Under Trusted Types: its nodes as data and their namespace (§8.2,
        // amended 2026-12-11), which `builtClone` builds at the first clone.
        if (pg.cx.build.trusted_types) return js.object(&.{ .{ .key = "h", .value = try describe(pg.cx, null, p.nodes, p.ns, null) }, .{ .key = "w", .value = try nsValue(pg.cx, p.ns) } });
        if (!p.fragment) return js.object(&.{.{ .key = "h", .value = try js.string(p.html) }});
        return js.object(&.{ .{ .key = "h", .value = try js.string(p.html) }, .{ .key = "w", .value = try js.literal(if (p.wrapped) .true else .false) } });
    }

    fn blockValue(pg: *Page, index: m.Root.Index, top: UnitTop) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        const r = pg.tree.root(index);
        pg.block_v = try cx.fresh("v");
        pg.block_d = try cx.fresh("dispatch");
        // A value is parsed alone, at a root: its top element is in its
        // declaration's namespace (boundary.md §9.9 (d)); a unit of several
        // nodes in its first element's (§8.2, amended 2026-12-10).
        const unit_plan = try RowBuild.unitOf(pg, top, rootScope(pg.tree, top), false);
        // `s`, written whether or not the kind is hoisted yet: it says in
        // which order the block's values are read.
        const st = try js.block();
        const row = try cx.fresh("row");
        try pg.setRow(st, row, unit_plan, try pg.noPicks(unit_plan));
        const hint = try std.fmt.allocPrint(pg.a(), "kind{d}", .{@backingInt(index)});
        const kind = cx.hoisted(hint) orelse kind: {
            const template = try cx.hoist("template", try pg.holder(unit_plan));
            const make = try pg.makeRow(unit_plan, template);
            break :kind try cx.hoist(hint, try js.object(&.{
                .{ .key = "m", .value = make },
                .{ .key = "s", .value = try js.arrow(&.{ row, pg.block_v }, st) },
            }));
        };
        const values = pg.block_values.items;
        const elems = try pg.a().alloc(m.Expr, values.len);
        if (!cx.grouped(index)) {
            for (values, elems) |v, *e| e.* = try cx.value(v);
            return js.object(&.{ .{ .key = "k", .value = try js.name(kind) }, .{ .key = "v", .value = try js.array(elems) } });
        }
        // A grouped root's values are the lowering's to evaluate: here,
        // where the markup is, in a function called at once, its inputs and
        // `let`s bound first.
        const blk = try js.block();
        const inputs = try pg.a().alloc(m.Name, r.inputs.len);
        for (inputs, 0..) |*x, k| {
            x.* = try cx.fresh("input");
            try js.constant(blk, x.*, try cx.value(r.inputs.at(@intCast(k))));
        }
        try cx.bindInputs(index, inputs);
        defer cx.unbindInputs(index);
        for (0..r.lets.len) |k| {
            const lv = r.lets.at(@intCast(k));
            try cx.rootValues(blk, index, &.{lv});
            const name = try cx.fresh("let");
            try js.constant(blk, name, try cx.value(lv));
            try cx.bindLet(index, @intCast(k), name);
        }
        var evaluated: std.ArrayList(m.Value.Index) = .empty;
        for (values) |v| try evaluated.append(pg.a(), v);
        for (pg.block_holes.items) |hn| if (pg.tree.hole(hn).call != null) try pg.holeEvaluated(hn, &evaluated);
        try cx.rootValues(blk, index, evaluated.items);
        for (values, elems) |v, *e| e.* = try cx.value(v);
        try js.@"return"(blk, try js.object(&.{ .{ .key = "k", .value = try js.name(kind) }, .{ .key = "v", .value = try js.array(elems) } }));
        return js.call(try js.arrow(&.{}, blk), &.{});
    }

    /// What evaluating component `n`'s call reads of its root before its
    /// children's markup: its spread, its props and the hole its children
    /// are written as (§8.4, amended 2026-12-10, *A component*).
    fn componentReads(pg: *Page, n: m.Node.Index) m.Error![]const m.Value.Index {
        const tree = pg.tree;
        const c = tree.component(n);
        var out: std.ArrayList(m.Value.Index) = .empty;
        if (c.spread) |v| try out.append(pg.a(), v);
        for (tree.propsOf(c.props)) |prop| try out.append(pg.a(), prop.value);
        if (c.children) |v| try out.append(pg.a(), v);
        for (tree.childrenOf(c.children_nodes)) |child| try pg.nodeValues(child, &out);
        return out.items;
    }

    /// What a value hole at node `n` reads (`none`: a `view` computed at
    /// run time, nothing): a hole's value, or a component's values.
    fn valueReads(pg: *Page, n: m.Node.Index, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        if (n == .none) return;
        if (pg.tree.kind(n) == .component) return pg.nodeValues(n, out);
        try out.append(pg.a(), pg.tree.hole(n).value);
    }

    /// The values of the markup under node `n`, into `out`: what binding
    /// them must find bound (the `let`s they read).
    fn nodeValues(pg: *Page, n: m.Node.Index, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        const tree = pg.tree;
        switch (tree.kind(n)) {
            .element => {
                const e = tree.element(n);
                for (tree.itemsOf(e.items)) |it| if (it.value.dynamic) |v| try out.append(pg.a(), v);
                for (tree.childrenOf(e.children)) |child| try pg.nodeValues(child, out);
            },
            .fragment => for (tree.childrenOf(tree.fragment(n).children)) |child| try pg.nodeValues(child, out),
            .hole => try pg.holeEvaluated(n, out),
            .component => for (try pg.componentReads(n)) |v| try out.append(pg.a(), v),
            else => {},
        }
    }

    /// Component `n`'s call evaluated into `blk`, in context `ctx`, which
    /// the caller entered with `componentReads`: the value it returns,
    /// a block of the component's kind (§8.4, amended 2026-12-10, *A
    /// component*). Children written between its tags are a block of a
    /// kind of their own, handed to it as its `children`.
    fn componentValue(pg: *Page, blk: m.Block, ctx: ?u32, n: m.Node.Index) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        const tree = pg.tree;
        const c = tree.component(n);
        const croot: ?m.Root.Index = if (ctx) |at| pg.ctxs.items[at].root else null;
        if (croot) |r| try cx.rootValues(blk, r, try pg.componentReads(n));
        const nodes = tree.childrenOf(c.children_nodes);
        if (nodes.len == 0) return cx.componentCall(n, null);
        const top = nodes[0];
        // Children of several nodes are a block of a kind of their own, a
        // unit of several nodes (§8.2, amended 2026-12-10).
        var flat: std.ArrayList(m.Node.Index) = .empty;
        for (nodes) |x| if (tree.kind(x) == .fragment) try flatten(pg.a(), tree, x, &flat) else try flat.append(pg.a(), x);
        const several = nodes.len != 1 or tree.kind(top) == .fragment;
        const children: m.Expr = switch (if (several) @as(@TypeOf(tree.kind(top)), .fragment) else tree.kind(top)) {
            .text => try js.call(try js.name(try cx.runtime("valueText")), &.{try js.string(tree.string(tree.text(top).text))}),
            .element, .fragment => children: {
                if (several and flat.items.len == 0) break :children try js.call(try js.name(try cx.runtime("valueNone")), &.{});
                const ut: UnitTop = if (flat.items.len == 1 and tree.kind(flat.items[0]) == .element) .{ .element = flat.items[0] } else .{ .nodes = flat.items };
                var sub: Page = .{ .cx = cx, .tree = tree, .p = &no_program, .index = pg.index, .block = true };
                sub.block_v = try cx.fresh("v");
                sub.block_d = try cx.fresh("dispatch");
                const unit_plan = try RowBuild.unitOf(&sub, ut, rootScope(tree, ut), false);
                const st = try js.block();
                const row = try cx.fresh("row");
                try sub.setRow(st, row, unit_plan, try sub.noPicks(unit_plan));
                const hint = try std.fmt.allocPrint(pg.a(), "kind{d}c{d}", .{ @backingInt(pg.index), @backingInt(top) });
                const kind = cx.hoisted(hint) orelse kind: {
                    const template = try cx.hoist("template", try sub.holder(unit_plan));
                    const make = try sub.makeRow(unit_plan, template);
                    break :kind try cx.hoist(hint, try js.object(&.{
                        .{ .key = "m", .value = make },
                        .{ .key = "s", .value = try js.arrow(&.{ row, sub.block_v }, st) },
                    }));
                };
                var evaluated: std.ArrayList(m.Value.Index) = .empty;
                try evaluated.appendSlice(pg.a(), sub.block_values.items);
                for (sub.block_holes.items) |hn| if (tree.hole(hn).call != null) try sub.holeEvaluated(hn, &evaluated);
                if (croot) |r| try cx.rootValues(blk, r, evaluated.items);
                const elems = try pg.a().alloc(m.Expr, sub.block_values.items.len);
                for (sub.block_values.items, elems) |v, *e| e.* = try cx.value(v);
                break :children try js.object(&.{ .{ .key = "k", .value = try js.name(kind) }, .{ .key = "v", .value = try js.array(elems) } });
            },
            .hole => children: {
                const h = tree.hole(top);
                if (h.kind != .html) return later(cx, top, "children of a component that are not markup");
                if (croot) |r| try cx.rootValues(blk, r, &.{h.value});
                break :children try cx.value(h.value);
            },
            else => return later(cx, top, "these children of a component"),
        };
        return cx.componentCall(n, children);
    }

    /// The event kinds the unit listens to — its own events' and its
    /// pieces' — each once, sorted by byte (`prerender.md` §6.5, amended
    /// 2026-10-29).
    fn eventKinds(pg: *Page) m.Error![]const []const u8 {
        var kinds: std.ArrayList([]const u8) = .empty;
        for (pg.events.items) |ev| try addKind(pg.a(), &kinds, pg.tree.string(pg.tree.eventFacts(ev.item.event).dom_name));
        for (pg.pieces.items) |u| for (u.data.kinds) |k| try addKind(pg.a(), &kinds, k);
        std.mem.sort([]const u8, kinds.items, {}, kindLess);
        return kinds.items;
    }

    /// Whether the capture script can record an event of this kind and
    /// deliver it after the dispatch. It cannot for a kind whose payload
    /// is read while the event is dispatched: the pointer events, whose
    /// extractor reads the box of the element whose listener runs, its
    /// `currentTarget`, which a delivery after the dispatch cannot give
    /// (`prerender.md` §6.5, amended 2026-10-29). `contextmenu` has that
    /// extractor too, and a delivery after the dispatch cannot stop the
    /// browser's menu (amended 2026-11-24, #2087). The rule is by the
    /// kind's name, because a piece of another module gives its kinds as
    /// names: an event that takes that extractor under a new name needs a
    /// line here.
    fn recordable(kind: []const u8) bool {
        if (std.mem.indexOf(u8, kind, "pointer") != null) return false;
        return !std.mem.eql(u8, kind, "contextmenu");
    }

    /// The kinds the capture script records: `eventKinds` but those that
    /// are not `recordable`.
    fn capturedKinds(pg: *Page) m.Error![]const []const u8 {
        var kinds: std.ArrayList([]const u8) = .empty;
        for (try pg.eventKinds()) |k| {
            if (recordable(k)) try kinds.append(pg.a(), k);
        }
        return kinds.items;
    }

    /// The capture script of a prerendered page (`prerender.md` §6.5,
    /// amended 2026-10-29): it records each event of `kinds` on the unit
    /// before the takeover, for the mount's `caught`. Empty when the unit
    /// listens to nothing.
    fn captureScript(pg: *Page) m.Error![]const u8 {
        const kinds = try pg.capturedKinds();
        if (kinds.len == 0) return "";
        var list: std.ArrayList(u8) = .empty;
        for (kinds, 0..) |k, i| {
            if (i != 0) try list.append(pg.a(), ',');
            // A kind is a DOM event name the vocabulary declares: letters,
            // digits, `-` and `:`, nothing a JSON string escapes, and
            // nothing that ends a script.
            for (k) |c| std.debug.assert(std.ascii.isAlphanumeric(c) or c == '-' or c == ':' or c == '_');
            try list.print(pg.a(), "\"{s}\"", .{k});
        }
        return std.fmt.allocPrint(pg.a(),
            \\<script>(()=>{{let d=document,r=[],k=[{s}],f=e=>{{let t=e.target;t.closest?.("[data-beni]")&&r.push([e,t.value,t.checked,t.selectedIndex])}};for(let n of k)d.addEventListener(n,f,!0);window.$beni=()=>{{for(let n of k)d.removeEventListener(n,f,!0);return r}};d.currentScript.remove()}})()</script>
        , .{list.items});
    }

    /// A hole's facts, refused when the write-set pass did not reach the
    /// hole: its group would be unknown, and no key's pass could name it.
    /// No pass calls every binding (`browser-inline.md` §8.3, amended
    /// 2026-10-19), so this is a limit of the compiler in every build.
    fn known(pg: *Page, n: m.Node.Index, facts: m.Program.HoleFacts) m.Error!m.Program.HoleFacts {
        if (facts.group != std.math.maxInt(u32)) return facts;
        return limit(pg.cx, n, "the write-set pass did not reach this hole on the `view`'s call path, so `browser-inline` cannot say which messages change it; write it in the program's own `view`, or a function the `view` calls directly");
    }

    /// `For` `n`, the only child of the element at `target` (§9, amended
    /// 2026-11-23): its row planned, and one write of the element whose
    /// read set is the `For`'s — its list, its key, and what its rows read
    /// (the write-set pass's edge of the `For`).
    fn forChild(pg: *Page, n: m.Node.Index, target: ?u32, ctx: u32, scope: parser.Scope, end: ?u32) m.Error!void {
        if (pg.piece) return later(pg.cx, n, "a `For` in another module's markup");
        if (pg.under_control != 0) return later(pg.cx, n, controlled_for);
        const statements_from = pg.statement_groups.items.len;
        const facts = try pg.known(n, pg.cx.programHole(.{ .node = n }));
        const p = try RowBuild.plan(pg, n, scope);
        // A `fallback`, shown while the list is empty, planned as a `Show`'s
        // is (§9, amended 2026-11-24).
        const fallback = if (pg.tree.for_(n).fallback == null) null else try pg.fallbackArm(n, scope, "a `For`");
        if (fallback) |fb| pg.row_events = pg.row_events or fb.plan.events;
        try pg.fors.append(pg.a(), .{ .node = n, .plan = p, .end = end, .parent = target, .fallback = fallback });
        pg.row_events = pg.row_events or p.events;
        try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = try pg.withStatements(facts.group, statements_from), .what = .{ .rows = @intCast(pg.fors.items.len - 1) } });
    }

    /// The values of the root a `For`'s write reads: its list, its key
    /// function and its row's captures.
    fn forValues(pg: *Page, n: m.Node.Index, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        const f = pg.tree.for_(n);
        try out.append(pg.a(), f.each);
        if (f.mode == .key) if (f.key) |k| try out.append(pg.a(), k);
        const row = pg.tree.row(f.row);
        for (0..row.captures.len) |k| try out.append(pg.a(), row.captures.at(@intCast(k)));
        // A named row function, which a value row applies at each `set` (§9,
        // amended 2026-12-10).
        if (row.kind == .function and std.mem.indexOfScalar(m.Node.Index, pg.value_rows.items, n) != null) if (row.function) |fv| try out.append(pg.a(), fv);
    }

    /// What a `For`'s write reads of its declaration: `forValues`, and its
    /// fallback, whose own values are evaluated where it is shown, as a
    /// `Show`'s are (§9, amended 2026-11-24).
    fn forReads(pg: *Page, n: m.Node.Index, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        try pg.forValues(n, out);
        if (pg.tree.for_(n).fallback) |fb| try out.append(pg.a(), fb);
    }

    /// The call that syncs `For` `n`'s rows into `parent`, into `blk`, its
    /// values already evaluated there: `rows(parent, list, key, make, set)`,
    /// the key `undefined` by position, `null` by reference.
    fn writeRows(pg: *Page, blk: m.Block, parent: m.Expr, end: m.Expr, n: m.Node.Index, p: *const RowPlan) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        const f = pg.tree.for_(n);
        const row = pg.tree.row(f.row);
        const key = switch (f.mode) {
            .key => try pg.val(f.key.?),
            .position => try js.literal(.undefined),
            else => try js.literal(.null),
        };
        // The row's captures, read where the `For` stands, under names its
        // `set` reads them by.
        const captures = try pg.a().alloc(m.Name, row.captures.len);
        for (captures, 0..) |*c, k| {
            c.* = try cx.fresh("capture");
            try js.constant(blk, c.*, try pg.val(row.captures.at(@intCast(k))));
        }
        // The list, named once when a fallback reads its length too.
        const each = if (f.fallback != null) each: {
            const name = try cx.fresh("list");
            try js.constant(blk, name, try pg.val(f.each));
            break :each try js.name(name);
        } else try pg.val(f.each);
        // A `For` in a block's markup (§8.2, amended 2026-12-10, A3): its
        // rows are made and set by the block's `set`, each row's `make`
        // handed the dispatcher the block's instance keeps as its `d`.
        if (pg.block) {
            if (pg.in_row != 0) return later(cx, n, "a `For` in a row of a `For`, in markup held as a value");
            // A named row function is a value row here (`RowBuild.plan`):
            // the block's `s` enters no function in place (the review of
            // #2787).
            std.debug.assert(p.named == null);
            // The block's `s` is hoisted out of the declaration: a row that
            // reads a temporary the declaration bound before it, a record
            // field read early (§8.2, amended 2026-12-11), cannot see it.
            const fence = cx.openFence();
            const rows = pg.blockRows(blk, n, p, parent, end, each, key, captures) catch |err| {
                _ = cx.closeFence(fence);
                return err;
            };
            if (cx.closeFence(fence)) return later(cx, n, "a `For` whose rows read a field of a record that an enclosing row read first, in markup held as a value");
            return rows;
        }

        // A row whose node is a markup value (§9, amended 2026-12-10): made
        // as an empty comment, and its `set` evaluates the row function's
        // result — a lambda's with the row's values, a named function
        // applied to the item and the position — and shows it as the row's
        // node.
        if (p.value_row) {
            const st = try js.block();
            const r = try cx.fresh("row");
            const value_item = try cx.fresh("item");
            const position = try cx.fresh("position");
            const value = if (row.kind == .function) value: {
                const function = try cx.fresh("row");
                try js.constant(blk, function, try cx.value(row.function.?));
                var args: [2]m.Expr = .{ try js.name(value_item), try js.name(position) };
                break :value try cx.call(try js.name(function), args[0..row.arity]);
            } else (try cx.rowValues(st, f.row, value_item, if (row.arity == 2) position else null, captures)).?;
            try js.expression(st, try js.call(try js.name(try cx.runtime("rowValue")), &.{ try js.name(r), value, try js.name(pg.dispatch.?) }));
            try js.expression(blk, try js.call(try js.name(try cx.runtime("forRows")), &.{
                parent,
                end,
                each,
                key,
                try js.name(try cx.runtime("emptyRow")),
                try js.arrow(&.{ r, value_item, position }, st),
            }));
            return each;
        }
        // A row whose top is a branch (§9, amended 2026-11-24): made as an
        // empty comment, and its `set` binds the row's parameters, chooses
        // the arm with them and shows it as the row's node.
        if (p.branch) |arms| {
            const st = try js.block();
            const r = try cx.fresh("row");
            const value_item = try cx.fresh("item");
            const position = try cx.fresh("position");
            // A named row function whose body is the branch: its call
            // entered, its parameters bound to the item and the position.
            if (p.named != null) {
                try pg.enterNamed(st, n, value_item, if (row.arity == 2) position else null);
            } else try cx.rowValuesOf(st, f.row, value_item, if (row.arity == 2) position else null, &.{});
            defer if (p.named != null) cx.programInlineLeave();
            const pick = try js.name(try pg.prepareRegion(st, n, arms, false));
            try js.expression(st, try js.call(try js.name(try cx.runtime("rowArm")), &.{
                try js.name(r),
                try js.index(pick, try pg.num(0)),
                try js.index(pick, try pg.num(1)),
                try js.index(pick, try pg.num(2)),
            }));
            try js.expression(blk, try js.call(try js.name(try cx.runtime("forRows")), &.{
                parent,
                end,
                each,
                key,
                try js.name(try cx.runtime("emptyRow")),
                try js.arrow(&.{ r, value_item, position }, st),
            }));
            return each;
        }

        // The template, parsed once at the mount.
        const template = try cx.fresh("template");
        try js.constant(pg.body, template, try pg.parsed(p));

        const mk = try pg.makeRow(p, template);

        // `set`: the row's values evaluated with its item, its position and
        // the captures bound, then each write, kept handler and inner `For`
        // in document order.
        const st = try js.block();
        const r = try cx.fresh("row");
        const value_item = try cx.fresh("item");
        const position = try cx.fresh("position");
        // A region of the row, a `For`'s fallback's included: its markup is no
        // value, so the row evaluates only what its writes read.
        const has_region = for (p.ops) |op| {
            if (op.what == .region or (op.what == .rows and pg.tree.for_(op.what.rows.node).fallback != null)) break true;
        } else false;
        if (p.named) |named| {
            // A named row function: its call entered with the item and the
            // position, and its body's values evaluated as an arm's are.
            try pg.enterNamed(st, n, value_item, if (row.arity == 2) position else null);
            defer cx.programInlineLeave();
            var values: std.ArrayList(m.Value.Index) = .empty;
            try pg.unitValues(p, &values);
            var lets: std.ArrayList(m.Value.Index) = .empty;
            try lets.appendSlice(pg.a(), values.items);
            try pg.namedLets(p, &lets);
            try pg.bindLets(st, named.root.?, lets.items);
            try cx.rootValues(st, named.root.?, values.items);
            try pg.setRow(st, r, p, try pg.prepareRegions(st, p));
        } else if (has_region) {
            // A row with a branch region evaluates the values its writes
            // read, and not the branch's own value, which is markup: the
            // region's preparation chooses its arm (§9, amended 2026-11-23).
            var values: std.ArrayList(m.Value.Index) = .empty;
            try pg.unitValues(p, &values);
            try cx.rowValuesOf(st, f.row, value_item, if (row.arity == 2) position else null, values.items);
        } else _ = try cx.rowValues(st, f.row, value_item, if (row.arity == 2) position else null, captures);
        // A branch region of the row: its value chosen and its arm
        // prepared with the row's values, before any of the row is written.
        if (p.named == null) try pg.setRow(st, r, p, try pg.prepareRegions(st, p));
        try js.expression(blk, try js.call(try js.name(try cx.runtime("forRows")), &.{
            parent,
            end,
            each,
            key,
            mk,
            try js.arrow(&.{ r, value_item, position }, st),
        }));
        return each;
    }

    /// The rows of `For` `n` in a block's markup, written by the block's
    /// `s` (§8.2, amended 2026-12-10, A3; amended 2026-12-11, A2).
    fn blockRows(pg: *Page, blk: m.Block, n: m.Node.Index, p: *const RowPlan, parent: m.Expr, end: m.Expr, each: m.Expr, key: m.Expr, captures: []const m.Name) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        const f = pg.tree.for_(n);
        const row = pg.tree.row(f.row);
        // A row whose node is a markup value (§9, amended 2026-12-10;
        // §8.2, amended 2026-12-11, A2): as below, its blocks handed
        // the dispatcher the block's instance keeps, and a named row
        // function one of the block's values.
        if (p.value_row) {
            // A row function takes the item, and the position when it has two
            // parameters (`Row.arity`).
            std.debug.assert(row.arity == 1 or row.arity == 2);
            const function: ?m.Name = if (row.kind == .function) function: {
                const name = try cx.fresh("row");
                try js.constant(blk, name, try pg.val(row.function.?));
                break :function name;
            } else null;
            pg.in_row += 1;
            defer pg.in_row -= 1;
            const st = try js.block();
            const r = try cx.fresh("row");
            const value_item = try cx.fresh("item");
            const position = try cx.fresh("position");
            const value = if (function) |fname| value: {
                var args: [2]m.Expr = .{ try js.name(value_item), try js.name(position) };
                break :value try cx.call(try js.name(fname), args[0..row.arity]);
            } else (try cx.rowValues(st, f.row, value_item, if (row.arity == 2) position else null, captures)).?;
            try js.expression(st, try js.call(try js.name(try cx.runtime("rowValue")), &.{ try js.name(r), value, try js.member(try js.name(pg.block_inst.?), "d") }));
            try js.expression(blk, try js.call(try js.name(try cx.runtime("forRows")), &.{
                parent,
                end,
                each,
                key,
                try js.name(try cx.runtime("emptyRow")),
                try js.arrow(&.{ r, value_item, position }, st),
            }));
            return each;
        }
        if (p.branch != null) return later(cx, n, "a `For` whose row is a branch, in markup held as a value");
        if (f.fallback != null) return later(cx, n, "a `For` with a `fallback`, in markup held as a value");
        pg.in_row += 1;
        defer pg.in_row -= 1;
        const template = try cx.hoist("template", if (cx.build.trusted_types) try pg.holder(p) else try js.object(&.{.{ .key = "h", .value = try js.string(p.html) }}));
        const mk = try pg.makeRow(p, template);
        const st = try js.block();
        const r = try cx.fresh("row");
        const value_item = try cx.fresh("item");
        const position = try cx.fresh("position");
        _ = try cx.rowValues(st, f.row, value_item, if (row.arity == 2) position else null, captures);
        try pg.setRow(st, r, p, try pg.prepareRegions(st, p));
        const made = try js.block();
        try js.@"return"(made, try js.call(mk, &.{try js.member(try js.name(pg.block_inst.?), "d")}));
        try js.expression(blk, try js.call(try js.name(try cx.runtime("forRows")), &.{
            parent,
            end,
            each,
            key,
            try js.arrow(&.{}, made),
            try js.arrow(&.{ r, value_item, position }, st),
        }));
        return each;
    }

    /// The call of `For` or `Show` `n`'s named row function entered into
    /// `blk`, its parameters bound to `item` and `position` (§9, amended
    /// 2026-11-24). The caller leaves with `programInlineLeave`.
    fn enterNamed(pg: *Page, blk: m.Block, n: m.Node.Index, item_name: m.Name, position: ?m.Name) m.Error!void {
        const js = pg.cx.js;
        var args: [2]m.Expr = undefined;
        args[0] = try js.name(item_name);
        var len: usize = 1;
        if (position) |p| {
            args[1] = try js.name(p);
            len = 2;
        }
        try pg.cx.programInlineEnter(blk, n, args[0..len], false);
    }

    /// Unit `p`'s template, parsed once at the mount: `forTemplate(html)`,
    /// or `foreignTemplate(html)` for a unit whose top element is parsed
    /// inside an `<svg>` or a `<math>` (`RowPlan.wrapped`).
    fn parsed(pg: *Page, p: *const RowPlan) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        // Under Trusted Types the template is built, not parsed (§8.2,
        // amended 2026-12-11): its nodes as data, in the namespace the
        // wrapper would have given them.
        if (cx.build.trusted_types) return js.call(try js.name(try cx.runtime(if (p.fragment) "built" else "builtNode")), &.{ try describe(cx, null, p.nodes, p.ns, null), try nsValue(cx, p.ns) });
        // A unit of several nodes: its fragment (§8.2, amended 2026-12-10).
        if (p.fragment) return js.call(try js.name(try cx.runtime("fragmentTemplate")), &.{ try js.string(p.html), try js.literal(if (p.wrapped) .true else .false) });
        return js.call(try js.name(try cx.runtime(if (p.wrapped) "foreignTemplate" else "forTemplate")), &.{try js.string(p.html)});
    }

    /// A row's `make` (§9, amended 2026-11-23): its node cloned from
    /// `template`, its elements found, its listeners wired; each hands the
    /// dispatcher the message the row's `set` last kept, applied to the
    /// event's payload when it takes one.
    fn makeRow(pg: *Page, p: *const RowPlan, template: m.Name) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        const mk = try js.block();
        const node = try cx.fresh("node");
        // A block's template is parsed at its kind's first instance, so a
        // module that only declares markup values touches no DOM as it loads
        // (§8.2, amended 2026-12-10).
        const clone = if (pg.block) try js.call(try js.name(try cx.runtime(if (cx.build.trusted_types) (if (p.fragment) "builtFragmentClone" else "builtClone") else if (p.fragment) "fragmentClone" else if (p.wrapped) "foreignClone" else "valueClone")), &.{try js.name(template)}) else if (pg.holdsCustom(p.nodes)) try js.call(try js.name(try cx.runtime("imported")), &.{try js.name(template)}) else try js.call(try js.member(try js.name(template), "cloneNode"), &.{try js.literal(.true)});
        try js.constant(mk, node, clone);
        const elements: ?m.Name = if (p.elements) blk: {
            const e = try cx.fresh("elements");
            try js.constant(mk, e, try js.call(try js.member(try js.name(node), "querySelectorAll"), &.{try js.string("*")}));
            break :blk e;
        } else null;
        const made = try cx.fresh("row");
        var props: std.ArrayList(m.Property) = .empty;
        // A unit of several nodes is the range of its clone's top-level nodes,
        // read once its texts are made (§8.2, amended 2026-12-10).
        if (p.fragment) {
            try props.append(pg.a(), .{ .key = "n", .value = try js.member(try js.name(node), "firstChild") });
            try props.append(pg.a(), .{ .key = "l", .value = try js.member(try js.name(node), "lastChild") });
            try props.append(pg.a(), .{ .key = "x", .value = try js.name(try cx.runtime("nodesRange")) });
        } else try props.append(pg.a(), .{ .key = "n", .value = try js.name(node) });
        // What stands at its top level is made with no parent: the runtime
        // reads it from the node it stands before.
        const top_parent = if (p.fragment) try js.literal(.null) else try js.name(node);
        if (elements) |e| try props.append(pg.a(), .{ .key = "e", .value = try js.name(e) });
        // A block whose markup holds a `For`: the dispatcher its rows' `make`
        // is handed (§8.2, amended 2026-12-10, A3).
        if (pg.block and pg.in_row == 0) {
            for (p.ops) |op| {
                if (op.what != .rows) continue;
                try props.append(pg.a(), .{ .key = "d", .value = try js.name(pg.block_d) });
                break;
            }
        }
        // Each comment a `For` or a region stands before, found by its place
        // among its parent's children as the parser made them, before any
        // text is made (§9, amended 2026-11-24); a `For`'s is kept as the
        // row's `c<k>`, which its `set` puts the rows before.
        const markers = try pg.a().alloc(m.Name, p.markers.len);
        for (p.markers, markers, 0..) |x, *name, k| {
            // A comment that only ends a unit of several nodes is found by no
            // op (§8.2, amended 2026-12-10).
            const k32: u32 = @intCast(k);
            const found = for (p.ops) |op| switch (op.what) {
                .rows => |r| if (r.marker == k32) break true,
                .region => |r| if (r.marker == k32) break true,
                .value => |r| if (r.marker == k32) break true,
                .child_text => |r| if (r.anchor_marker == k32) break true,
                else => {},
            } else false;
            if (!found) continue;
            name.* = try cx.fresh("marker");
            const parent_el = if (x.parent) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.name(node);
            try js.constant(mk, name.*, try js.index(try js.member(parent_el, "childNodes"), try pg.num(x.index)));
            const kept = for (p.ops) |op| {
                if (op.what == .rows and op.what.rows.marker == @as(u32, @intCast(k))) break true;
            } else false;
            if (kept) try props.append(pg.a(), .{ .key = try std.fmt.allocPrint(pg.a(), "c{d}", .{k}), .value = try js.name(name.*) });
        }
        // The texts of an element that mixes elements and text holes, each
        // made before the element after it; a hole's kept for `set`.
        for (p.ops) |op| if (op.what == .child_text) {
            const ct = op.what.child_text;
            const parent_el = if (op.target) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.name(node);
            const anchor = if (ct.anchor_marker) |k| try js.name(markers[k]) else if (ct.anchor) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.literal(.null);
            const made_text = try js.call(try js.name(try cx.runtime("rowText")), &.{ parent_el, anchor, try js.string(ct.text) });
            if (ct.value == null) {
                try js.expression(mk, made_text);
                continue;
            }
            const t = try cx.fresh("text");
            try js.constant(mk, t, made_text);
            try props.append(pg.a(), .{ .key = try std.fmt.allocPrint(pg.a(), "t{d}", .{ct.slot}), .value = try js.name(t) });
        };
        // Each branch region's state, kept as `g<slot>`: its arm goes with
        // the row's node, so nothing is `own`ed (§8.2, amended 2026-11-23).
        for (p.ops) |op| if (op.what == .region) {
            const x = op.what.region;
            const parent_el = if (op.target) |t| try js.index(try js.name(elements.?), try pg.num(t)) else top_parent;
            const end_el = if (x.marker) |k| try js.name(markers[k]) else if (x.end) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.literal(.null);
            try props.append(pg.a(), .{ .key = try std.fmt.allocPrint(pg.a(), "g{d}", .{x.slot}), .value = try js.call(try js.name(try cx.runtime("region")), &.{ parent_el, end_el, try js.literal(.false) }) });
        };
        // Each value hole's state, kept as `g<slot>`: what it shows goes
        // with the row's node (§8.2, amended 2026-12-10).
        for (p.ops) |op| if (op.what == .value) {
            const x = op.what.value;
            const parent_el = if (op.target) |t| try js.index(try js.name(elements.?), try pg.num(t)) else top_parent;
            const end_el = if (x.marker) |k| try js.name(markers[k]) else if (x.end) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.literal(.null);
            try props.append(pg.a(), .{ .key = try std.fmt.allocPrint(pg.a(), "g{d}", .{x.slot}), .value = try js.call(try js.name(try cx.runtime("valueSlot")), &.{ parent_el, end_el, try js.literal(.false), try js.name(if (pg.block) pg.block_d else pg.dispatch.?) }) });
        };
        // Each `For`'s fallback's state, where its rows stand (§9, amended
        // 2026-11-24).
        for (p.ops) |op| if (op.what == .rows) if (op.what.rows.fallback) |fb| {
            const x = op.what.rows;
            const parent_el = if (op.target) |t| try js.index(try js.name(elements.?), try pg.num(t)) else top_parent;
            const end_el = if (x.marker) |k| try js.name(markers[k]) else if (x.end) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.literal(.null);
            try props.append(pg.a(), .{ .key = try std.fmt.allocPrint(pg.a(), "g{d}", .{fb.slot}), .value = try js.call(try js.name(try cx.runtime("region")), &.{ parent_el, end_el, try js.literal(.false) }) });
        };
        try js.constant(mk, made, try js.object(props.items));
        for (p.ops) |op| if (op.what == .event) {
            const ev = op.what.event;
            const at = if (op.target) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.name(node);
            const kept = try js.member(try js.name(made), try std.fmt.allocPrint(pg.a(), "h{d}", .{ev.slot}));
            const rb = try js.block();
            var read_params: []const m.Name = &.{};
            if (ev.item.form == .payload) {
                const e = try cx.fresh("event");
                read_params = try pg.a().dupe(m.Name, &.{e});
                const payload = if (try cx.extractor(ev.index)) |x| try js.call(x, &.{try js.name(e)}) else try js.name(e);
                try js.@"return"(rb, try cx.call(kept, &.{payload}));
            } else try js.@"return"(rb, kept);
            const read = try js.arrow(read_params, rb);
            const facts = pg.tree.eventFacts(ev.item.event);
            const dom = pg.tree.string(facts.dom_name);
            const dispatch = try js.name(if (pg.block) pg.block_d else pg.dispatch.?);
            if (!facts.prevent_default and !facts.stop_propagation) {
                const kind = if (std.mem.eql(u8, dom, "click")) try js.literal(.undefined) else try js.string(dom);
                try js.expression(mk, try js.call(try js.name(try cx.runtime("on")), &.{ at, dispatch, kind, read }));
                continue;
            }
            const e = try cx.fresh("event");
            const lb = try js.block();
            try passDisabled(js, lb, if (op.target) |t| try js.index(try js.name(elements.?), try pg.num(t)) else try js.name(node));
            const stopped = try js.block();
            try js.@"return"(stopped, null);
            try js.@"if"(lb, try js.call(try js.name(try cx.runtime("stopped")), &.{}), stopped, null);
            if (facts.prevent_default) try js.expression(lb, try js.call(try js.member(try js.name(e), "preventDefault"), &.{}));
            if (facts.stop_propagation) try js.expression(lb, try js.call(try js.member(try js.name(e), "stopPropagation"), &.{}));
            try js.expression(lb, try js.call(try js.name(try cx.runtime("send")), &.{ dispatch, try js.name(e), read }));
            try js.expression(mk, try js.call(try js.member(at, "addEventListener"), &.{ try js.string(dom), try js.arrow(&.{e}, lb) }));
        };
        try js.@"return"(mk, try js.name(made));
        return js.arrow(if (pg.block) &.{pg.block_d} else &.{}, mk);
    }

    /// A control's value written with the runtime's `prop`: the property
    /// `key`, or its `value`.
    fn controlWrite(pg: *Page, blk: m.Block, node: m.Expr, value: m.Expr, key: ?[]const u8) m.Error!void {
        const js = pg.cx.js;
        const prop = try js.name(try pg.cx.runtime("prop"));
        const args: []const m.Expr = if (key) |k| &.{ node, value, try js.string(k) } else &.{ node, value };
        try js.expression(blk, try js.call(prop, args));
    }

    /// A row's `set` into `st`, the row `r`: each write, kept handler and
    /// inner `For` in document order, its values read where `st` has them.
    fn setRow(pg: *Page, st: m.Block, r: m.Name, p: *const RowPlan, picks: []const ?m.Name) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        // An op at the top level of a unit of several nodes — a `For` — has
        // no element: the runtime reads its parent from its end (§8.2,
        // amended 2026-12-10).
        const row_node = if (p.fragment) try js.literal(.null) else try js.member(try js.name(r), "n");
        if (pg.block and pg.in_row == 0) pg.block_inst = r;
        // The controls' values written after a later attribute of their
        // element that can change what they show (`resetting`; §8.3, amended
        // 2026-12-31). Each value keeps its place among the block's values,
        // which are evaluated in the order they are read here.
        var held: std.ArrayList(struct { target: ?u32, at: m.Expr, value: m.Expr, key: ?[]const u8 }) = .empty;
        for (p.ops, picks, 0..) |op, pick, at_op| {
            if (held.items.len != 0 and !resetLater(p.ops[at_op..], held.items[0].target)) {
                for (held.items) |x| try pg.controlWrite(st, x.at, x.value, x.key);
                held.clearRetainingCapacity();
            }
            const at = if (op.target) |t| try js.index(try js.member(try js.name(r), "e"), try pg.num(t)) else row_node;
            switch (op.what) {
                .text => |x| {
                    const value = if (x.parts.len == 1 and x.parts[0] == .value)
                        try pg.val(x.parts[0].value)
                    else value: {
                        const tp = try pg.a().alloc(m.TemplatePart, x.parts.len);
                        for (tp, x.parts) |*t, part| t.* = switch (part) {
                            .text => |s| .{ .text = s },
                            .value => |v| .{ .expr = try pg.val(v) },
                        };
                        break :value try js.template(tp);
                    };
                    const shown = if (x.string) value else try js.template(&.{.{ .expr = value }});
                    try js.expression(st, try js.call(try js.name(try cx.runtime("text")), &.{ at, shown }));
                },
                .prop => |x| {
                    const value = switch (x.value) {
                        .value => |v| try pg.val(v),
                        .text => |t| try js.string(t),
                        .literal => |c| try constantValue(pg, c),
                    };
                    if (x.stateful and resetLater(p.ops[at_op + 1 ..], op.target)) {
                        try held.append(pg.a(), .{ .target = op.target, .at = at, .value = value, .key = x.key });
                        continue;
                    }
                    if (x.raw) {
                        try js.expression(st, try js.call(try js.name(try cx.runtime("rawHtml")), &.{ at, value }));
                    } else if (x.attribute_only) {
                        try pg.writeStringAttribute(st, at, x.attribute, if (x.number) try js.template(&.{.{ .expr = value }}) else value, x.url, x.namespace);
                    } else if (x.key) |k| {
                        try js.expression(st, try js.call(try js.name(try cx.runtime("prop")), &.{ at, value, try js.string(k) }));
                    } else try js.expression(st, try js.call(try js.name(try cx.runtime("prop")), &.{ at, value }));
                },
                .entry => |x| try js.expression(st, try entryCall(cx, at, x, try pg.val(x.value))),
                .event => |x| try js.assign(st, try js.member(try js.name(r), try std.fmt.allocPrint(pg.a(), "h{d}", .{x.slot})), if (x.item.value.dynamic) |v| try pg.val(v) else try constantValue(pg, x.item.value.constant)),
                .child_text => |x| if (x.value) |v| {
                    const value = try pg.val(v);
                    const shown = if (x.number) try js.template(&.{.{ .expr = value }}) else value;
                    try js.expression(st, try js.call(try js.name(try cx.runtime("text")), &.{ try js.member(try js.name(r), try std.fmt.allocPrint(pg.a(), "t{d}", .{x.slot})), shown }));
                },
                .rows => |x| {
                    const end = if (x.marker) |k| try js.member(try js.name(r), try std.fmt.allocPrint(pg.a(), "c{d}", .{k})) else if (x.end) |t| try js.index(try js.member(try js.name(r), "e"), try pg.num(t)) else try js.literal(.null);
                    const each = try pg.writeRows(st, at, end, x.node, x.plan);
                    // The fallback, shown while the list is empty, its
                    // values evaluated only then, as the page's (§9,
                    // amended 2026-11-24; #459).
                    if (x.fallback) |fb| {
                        const slot = try std.fmt.allocPrint(pg.a(), "g{d}", .{fb.slot});
                        const empty = try js.binary(.strict_eq, try js.member(each, "length"), try js.number("0"));
                        const then = try js.block();
                        const fb_shown = try pg.fallbackShown(then, x.node, fb.arm);
                        try js.expression(then, try js.call(try js.name(try cx.runtime("armShown")), &.{ try js.member(try js.name(r), slot), try pg.num(0), fb_shown[0], fb_shown[1] }));
                        const otherwise = try js.block();
                        try js.expression(otherwise, try js.call(try js.name(try cx.runtime("armShown")), &.{ try js.member(try js.name(r), slot), try pg.num(1), try js.literal(.null), try js.literal(.null) }));
                        try js.@"if"(st, empty, then, otherwise);
                    }
                },
                .region => |x| {
                    const chosen = try js.name(pick.?);
                    try js.expression(st, try js.call(try js.name(try cx.runtime("armShown")), &.{
                        try js.member(try js.name(r), try std.fmt.allocPrint(pg.a(), "g{d}", .{x.slot})),
                        try js.index(chosen, try pg.num(0)),
                        try js.index(chosen, try pg.num(1)),
                        try js.index(chosen, try pg.num(2)),
                    }));
                },
                .value => |x| {
                    // A component in a row: its call, its values the row's
                    // (§8.4, amended 2026-12-10, *A component*).
                    if (pg.tree.kind(x.node) == .component) {
                        try js.expression(st, try js.call(try js.name(try cx.runtime("valueShown")), &.{
                            try js.member(try js.name(r), try std.fmt.allocPrint(pg.a(), "g{d}", .{x.slot})),
                            try pg.componentValue(st, null, x.node),
                            try js.literal(.false),
                        }));
                        continue;
                    }
                    const h = pg.tree.hole(x.node);
                    if (pg.block and pg.in_row == 0) try pg.block_holes.append(pg.a(), x.node);
                    const v = try pg.val(h.value);
                    try js.expression(st, try js.call(try js.name(try cx.runtime("valueShown")), &.{
                        try js.member(try js.name(r), try std.fmt.allocPrint(pg.a(), "g{d}", .{x.slot})),
                        if (h.kind == .maybe_html) try cx.maybe(v) else v,
                        try js.literal(if (h.kind == .list_html) .true else .false),
                    }));
                },
            }
        }
        for (held.items) |x| try pg.controlWrite(st, x.at, x.value, x.key);
    }

    /// The values a region arm's unit `p` reads at its own level: each op's,
    /// and a `For`'s list, key and captures, but not what its rows read,
    /// which `writeRows` evaluates per row.
    fn unitValues(pg: *Page, p: *const RowPlan, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        for (p.ops) |op| switch (op.what) {
            .text => |x| for (x.parts) |part| switch (part) {
                .value => |v| try out.append(pg.a(), v),
                .text => {},
            },
            .prop => |x| switch (x.value) {
                .value => |v| try out.append(pg.a(), v),
                .text, .literal => {},
            },
            .child_text => |x| if (x.value) |v| try out.append(pg.a(), v),
            .event => |x| if (x.item.value.dynamic) |v| try out.append(pg.a(), v),
            .entry => |x| {
                try out.append(pg.a(), x.value);
                try out.appendSlice(pg.a(), x.parts);
            },
            .rows => |x| try pg.forValues(x.node, out),
            // A branch region's value is evaluated by its preparation; the
            // arguments of a helper whose body is the branch are values here.
            .value => |x| if (pg.tree.kind(x.node) == .component) try pg.nodeValues(x.node, out) else try pg.holeEvaluated(x.node, out),
            .region => |x| if (x.helper) if (pg.tree.hole(x.node).call) |call| {
                for (0..call.args.len) |i| try out.append(pg.a(), call.args.at(@intCast(i)));
            },
        };
    }

    /// What unit `p` reads besides `unitValues`, for the `let`s to bind
    /// only: the value of each of its branch regions, which chooses the arm,
    /// and each of its `For`s' fallback, whose values are evaluated only
    /// while it is shown (§9, amended 2026-11-24).
    fn unitLets(pg: *Page, p: *const RowPlan, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        for (p.ops) |op| switch (op.what) {
            .region => |x| try out.append(pg.a(), pg.tree.hole(x.node).value),
            .rows => |x| if (x.fallback != null) try out.append(pg.a(), pg.tree.for_(x.node).fallback.?),
            else => {},
        };
    }

    /// What a named row function's unit `p` reads of its body's `let`s,
    /// beyond `unitValues`: `unitLets`, and what each of its branch regions
    /// reads (`regionReads`), its arms' values included, since the body's
    /// `let`s are bound once, where the call is entered, and not by the arm
    /// (§9, amended 2026-11-24).
    fn namedLets(pg: *Page, p: *const RowPlan, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        try pg.unitLets(p, out);
        for (p.ops) |op| if (op.what == .region) try pg.regionReads(op.what.region.node, op.what.region.arms, out);
    }

    /// What a branch region at `node`, of `arms`, reads of its declaration
    /// (§8.2, amended 2026-11-23): its value — the scrutinee, a call arm's
    /// arguments — and the values of each arm written in place, its own
    /// branches' included, whose roots read the declaration's `let`s through
    /// their inputs. A call arm's body is another declaration's.
    fn regionReads(pg: *Page, node: m.Node.Index, arms: []const ?RegionUse.Arm, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        if (node != .none and pg.tree.kind(node) == .show) return pg.showReads(node, out);
        if (node != .none) try out.append(pg.a(), pg.tree.hole(node).value);
        for (arms) |x| {
            const arm = x orelse continue;
            if (arm.call) continue;
            try pg.unitValues(arm.plan, out);
            for (arm.plan.ops) |op| if (op.what == .region) try pg.regionReads(op.what.region.node, op.what.region.arms, out);
            for (arm.plan.ops) |op| if (op.what == .rows) if (op.what.rows.fallback != null) try out.append(pg.a(), pg.tree.for_(op.what.rows.node).fallback.?);
        }
    }

    /// A branch region's binding function (§8.2, amended 2026-11-23): the
    /// `view` entered, the branch's value evaluated once, and the arm it
    /// takes bound, its values evaluated, then shown and set by the
    /// runtime's `arm`.
    fn writeRegion(pg: *Page, blk: m.Block, wi: u32) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const w = pg.writes.items[wi];
        const u = &pg.regions.items[w.what.region];
        if (u.node != .none and pg.tree.kind(u.node) == .show) return pg.writeShow(blk, w, u);
        var reads: std.ArrayList(m.Value.Index) = .empty;
        try pg.writeReads(w, &reads);
        const entered = try pg.enter(blk, w.ctx, null, reads.items);
        const choice = try cx.fresh("branch");
        try js.constant(blk, choice, try pg.choose(blk, u.node));
        const taken = try js.index(try js.name(choice), try js.number("0"));
        // One block per arm, chosen by the number the value took; the last
        // arm is the one no other is.
        var rest: ?m.Block = null;
        var k = u.arms.len;
        while (k > 0) {
            k -= 1;
            const arm_blk = try js.block();
            try pg.writeArm(arm_blk, u, @intCast(k), try js.name(choice));
            if (rest) |r| {
                const b = try js.block();
                try js.@"if"(b, try js.binary(.strict_eq, taken, try pg.num(@intCast(k))), arm_blk, r);
                rest = b;
            } else rest = arm_blk;
        }
        try js.nested(blk, rest.?);
        pg.leave(entered);
    }

    /// Arm `k` of region `u` into `blk`, the branch's value `choice`: its
    /// values bound and evaluated, then `armShown(state, k, make, set)`, or,
    /// for an arm with no node, `armShown(state, k, null, null)`.
    fn writeArm(pg: *Page, blk: m.Block, u: *const RegionUse, k: u32, choice: m.Expr) m.Error!void {
        const js = pg.cx.js;
        const shown = try pg.prepareArm(blk, u.node, u.arms[k], k, choice);
        try js.expression(blk, try js.call(try js.name(try pg.cx.runtime(if (pg.keep_value) "armKept" else "armShown")), &.{ try js.name(u.state), shown[0], shown[1], shown[2] }));
    }

    /// Arm `k` of the branch at `node` into `blk`, the branch's value
    /// `choice`, prepared before anything is shown: the arm's values bound
    /// and evaluated — every branch region of its unit's chosen too — and
    /// what `armShown` takes after the state returned: the arm's number,
    /// its `make` and its `set`, or null twice for an arm with no node.
    fn prepareArm(pg: *Page, blk: m.Block, node: m.Node.Index, unit: ?RegionUse.Arm, k: u32, choice: m.Expr) m.Error![3]m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        const arm = unit orelse return .{ try pg.num(k), try js.literal(.null), try js.literal(.null) };
        try cx.programBranchBind(blk, node, k, choice, false);
        defer cx.programInlineLeave();
        var values: std.ArrayList(m.Value.Index) = .empty;
        try pg.unitValues(arm.plan, &values);
        // The `let`s the arm's values read, and those its branches choose
        // their arms by.
        var lets: std.ArrayList(m.Value.Index) = .empty;
        try lets.appendSlice(pg.a(), values.items);
        try pg.unitLets(arm.plan, &lets);
        try pg.bindLets(blk, arm.root, lets.items);
        // Every value of the arm evaluated before the arm is shown or any
        // of its nodes written (§8.2, *Evaluation order*), the arms of its
        // own branches chosen and prepared with them.
        try cx.rootValues(blk, arm.root, values.items);
        const picks = try pg.prepareRegions(blk, arm.plan);
        // The arm's template, parsed once at the mount, and its `make`.
        const template = try cx.fresh("template");
        try js.constant(pg.body, template, try pg.parsed(arm.plan));
        const make = try cx.fresh("make");
        try js.constant(pg.body, make, try pg.makeRow(arm.plan, template));
        const st = try js.block();
        const r = try cx.fresh("row");
        try pg.setRow(st, r, arm.plan, picks);
        return .{ try pg.num(k), try js.name(make), try js.arrow(&.{r}, st) };
    }

    /// For each op of unit `p`, the name of what its branch region's
    /// preparation chose (`prepareRegion`), null for any other op.
    fn prepareRegions(pg: *Page, blk: m.Block, p: *const RowPlan) m.Error![]const ?m.Name {
        const picks = try pg.a().alloc(?m.Name, p.ops.len);
        for (p.ops, picks) |op, *pick| pick.* = switch (op.what) {
            .region => |x| try pg.prepareRegion(blk, x.node, x.arms, x.helper),
            else => null,
        };
        return picks;
    }

    /// No op of `p` is a branch region: a `For`'s row.
    fn noPicks(pg: *Page, p: *const RowPlan) m.Error![]const ?m.Name {
        const picks = try pg.a().alloc(?m.Name, p.ops.len);
        @memset(picks, null);
        return picks;
    }

    /// A branch region of a unit (§8.2, amended 2026-11-23): its value
    /// evaluated once into `blk`, the arm it takes prepared, and
    /// `[k, make, set]` named for its unit's `set` to show.
    fn prepareRegion(pg: *Page, blk: m.Block, node: m.Node.Index, arms: []const ?RegionUse.Arm, called: bool) m.Error!m.Name {
        const cx = pg.cx;
        const js = cx.js;
        const choice = try cx.fresh("branch");
        // A helper whose body is the branch: its call entered, its
        // parameters bound to the arguments the unit evaluated.
        if (called) try cx.programInlineEnter(blk, node, try cx.programInlineArgs(blk, node), false);
        defer if (called) cx.programInlineLeave();
        try js.constant(blk, choice, try pg.choose(blk, node));
        const taken = try js.index(try js.name(choice), try pg.num(0));
        const pick = try cx.fresh("pick");
        try js.let(blk, pick, null);
        var rest: ?m.Block = null;
        var k = arms.len;
        while (k > 0) {
            k -= 1;
            const arm_blk = try js.block();
            const shown = try pg.prepareArm(arm_blk, node, arms[k], @intCast(k), try js.name(choice));
            try js.assign(arm_blk, try js.name(pick), try js.array(&shown));
            if (rest) |r| {
                const b = try js.block();
                try js.@"if"(b, try js.binary(.strict_eq, taken, try pg.num(@intCast(k))), arm_blk, r);
                rest = b;
            } else rest = arm_blk;
        }
        try js.nested(blk, rest.?);
        return pick;
    }

    /// The branch at `node`'s value evaluated once into `blk`: the arm it
    /// takes, and its values' inputs (`programBranchChoose`). When an arm
    /// has `let`s no hole reads, the taken arm's run in it too, where they
    /// are written, at every pass that chooses the arm, as a `view`'s
    /// statements run at each pass of what they read (§8.2, amended
    /// 2026-11-24, *An arm's statements*).
    /// Whether an arm has statements is the branch's to say, not the
    /// units': an arm of `<></>` has no unit and may have some.
    fn choose(pg: *Page, blk: m.Block, node: m.Node.Index) m.Error!m.Expr {
        if (pg.cx.programBranch(node)) |br| if (hasStatements(br)) return pg.cx.programBranchChooseAll(blk, node);
        return pg.cx.programBranchChoose(blk, node);
    }

    /// The read sets of branch `n`'s arms' statements, when one of its
    /// arms has some, into `statement_groups` (§8.2, amended 2026-11-24).
    fn armStatementGroups(pg: *Page, n: m.Node.Index, br: m.Program.Branch) m.Error!void {
        if (!hasStatements(br)) return;
        const groups = pg.cx.programBranchStatementGroups(n) orelse return limit(pg.cx, n, "the write-set pass did not reach a statement of this branch's arms on the `view`'s call path, so `browser-inline` cannot say which messages change it");
        try pg.statement_groups.appendSlice(pg.a(), groups);
    }

    fn hasStatements(br: m.Program.Branch) bool {
        for (br.arms) |arm| if (arm.statements and !arm.dead) return true;
        return false;
    }

    /// `own` and the statements' read sets recorded since `from`, sorted.
    fn withStatements(pg: *Page, own: u32, from: usize) m.Error![]const u32 {
        var groups: std.ArrayList(u32) = .empty;
        try groups.append(pg.a(), own);
        try groups.appendSlice(pg.a(), pg.statement_groups.items[from..]);
        return sorted(pg.a(), groups.items);
    }

    fn num(pg: *Page, n: u32) m.Error!m.Expr {
        return pg.cx.js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{n}));
    }

    // ---- The walk: markup, writes and events ---------------------------

    /// The markup of node `n` of context `ctx`, in `scope`, refusing what
    /// S1 does not compile; `top`: `n` is at the unit's top level.
    fn markup(pg: *Page, n: m.Node.Index, scope: parser.Scope, ctx: u32, top: bool) m.Error![]const Html {
        const tree = pg.tree;
        pg.cx.at(n);
        switch (tree.kind(n)) {
            .fragment => {
                var out: std.ArrayList(Html) = .empty;
                for (tree.childrenOf(tree.fragment(n).children)) |child| try out.appendSlice(pg.a(), try pg.markup(child, scope, ctx, top));
                return out.items;
            },
            .element => return pg.a().dupe(Html, &.{try pg.element(n, scope, ctx, top)}),
            .text => {
                if (parser.movesText(scope.parent)) return pg.cx.report(n, "the parser moves text written here out of the table");
                var text: std.ArrayList(u8) = .empty;
                try escapeText(pg.a(), &text, tree.string(tree.text(n).text));
                return pg.a().dupe(Html, &.{.{ .kind = .text, .name = text.items, .ctx = ctx }});
            },
            // An `html` hole among a fragment's children — a view helper's
            // body (§8.4) — is a helper call or an eager `when`, as among an
            // element's; a text hole there has no element to write.
            .hole => {
                const kind = tree.hole(n).kind;
                if (kind != .html and kind != .maybe_html and kind != .list_html) return later(pg.cx, n, "a hole outside an element");
                var out: std.ArrayList(Html) = .empty;
                const at: RegionAt = if (top and ctx == 0) .{ .at = .{ .parent = null, .at_mount = true, .next = false } } else .{ .refused = "a branch whose arms read what it binds, inside a fragment that is not the `view`'s top level" };
                if (kind != .html) {
                    try pg.valueHole(n, ctx, at);
                } else if (try pg.cx.programPiece(n)) |piece_facts| {
                    try out.append(pg.a(), try pg.pieceHole(n, piece_facts, ctx, scope));
                } else {
                    if (!try pg.helper(n, scope, ctx, &out, at)) try pg.when(n, scope, ctx, &out, at, null);
                }
                return out.items;
            },
            .component => {
                const at: RegionAt = if (top and ctx == 0) .{ .at = .{ .parent = null, .at_mount = true, .next = false } } else .{ .refused = "a component inside a fragment that is not the `view`'s top level" };
                try pg.valueHole(n, ctx, at);
                return &.{};
            },
            .for_ => return later(pg.cx, n, "a `For` that is not the only child of its element"),
            .show => return later(pg.cx, n, "a `Show` that is not among the children of an element"),
            else => return later(pg.cx, n, "this markup"),
        }
    }

    /// The top level of a `view` of several top-level nodes, `nodes` (§8.2,
    /// amended 2026-12-10, *A unit of several nodes*): each node as an
    /// element's child is, every element numbered, the mount node the parent
    /// of what stands there (`null`), and a comment first or last where the
    /// view would begin or end with a `For`, a region, a value or a `Show`.
    fn topLevel(pg: *Page, nodes: []const m.Node.Index, scope: parser.Scope) m.Error![]const Html {
        const tree = pg.tree;
        const cx = pg.cx;
        const mixed = for (nodes) |child| {
            if (tree.kind(child) == .hole and textHole(tree.hole(child).kind)) break true;
        } else false;
        if (mixed and parser.movesText(scope.parent)) return cx.report(nodes[0], "the parser moves text written here out of the table");
        const Pending = struct { text: u32, at: usize };
        var pending: std.ArrayList(Pending) = .empty;
        var out: std.ArrayList(Html) = .empty;
        if (dynamicChild(tree, nodes[0])) {
            _ = try pg.wantMarker(null);
            try pg.placeMarker(&out);
        }
        for (nodes, 0..) |child, ci| {
            cx.at(child);
            const at_end = ci + 1 == nodes.len;
            const before_element = !at_end and tree.kind(nodes[ci + 1]) == .element;
            // Before the element after it, or before a comment of its own:
            // the view has no end of its own to stand at.
            const place: RegionAt = .{ .at = .{ .parent = null, .at_mount = true, .next = before_element, .marker = !before_element } };
            switch (tree.kind(child)) {
                .element => try out.append(pg.a(), try pg.element(child, scope, 0, false)),
                .text => {
                    if (parser.movesText(scope.parent)) return cx.report(child, "the parser moves text written here out of the table");
                    if (mixed) {
                        try pending.append(pg.a(), .{ .text = @intCast(pg.texts.items.len), .at = out.items.len });
                        try pg.texts.append(pg.a(), .{ .parent = null, .text = tree.string(tree.text(child).text), .hole = false });
                        continue;
                    }
                    var text: std.ArrayList(u8) = .empty;
                    try escapeText(pg.a(), &text, tree.string(tree.text(child).text));
                    try out.append(pg.a(), .{ .kind = .text, .name = text.items, .ctx = 0 });
                },
                .for_ => {
                    try pg.forChild(child, null, 0, scope, if (before_element) pg.count else null);
                    if (!before_element) pg.fors.items[pg.fors.items.len - 1].marker = try pg.wantMarker(null);
                    try pg.placeMarker(&out);
                },
                .show => {
                    try pg.show(child, 0, place, scope);
                    try pg.placeMarker(&out);
                },
                .component => {
                    try pg.valueHole(child, 0, place);
                    try pg.placeMarker(&out);
                },
                .hole => {
                    const h = tree.hole(child);
                    if (textHole(h.kind)) {
                        const hf = try pg.known(child, cx.programHole(.{ .node = child }));
                        try pending.append(pg.a(), .{ .text = @intCast(pg.texts.items.len), .at = out.items.len });
                        if (hf.bake) |b| {
                            try pg.texts.append(pg.a(), .{ .parent = null, .text = b, .hole = false });
                            continue;
                        }
                        try pg.writes.append(pg.a(), .{
                            .target = null,
                            .ctx = 0,
                            .groups = try sorted(pg.a(), &.{hf.group}),
                            .what = .{ .text = try pg.a().dupe(Part, &.{.{ .value = h.value }}) },
                            .string = h.kind != .text_number and h.kind != .text_bool,
                            .text_node = @intCast(pg.texts.items.len),
                        });
                        try pg.texts.append(pg.a(), .{ .parent = null, .text = "", .hole = true });
                        continue;
                    }
                    if (h.kind == .maybe_html or h.kind == .list_html) {
                        try pg.valueHole(child, 0, place);
                    } else if (h.kind != .html) {
                        return later(cx, child, "a hole that is not text of a `String`, a `Char`, a number or a `Bool`, or markup");
                    } else if (try cx.programPiece(child)) |piece_facts| {
                        // Another module's root, its top element numbered
                        // as each element of the view's top level is.
                        try out.append(pg.a(), try pg.pieceHole(child, piece_facts, 0, scope));
                    } else if (!try pg.helper(child, scope, 0, &out, place)) {
                        try pg.when(child, scope, 0, &out, place, null);
                    }
                    try pg.placeMarker(&out);
                },
                else => return later(cx, child, "this markup at the top level of a `view`"),
            }
        }
        // A view that ends with what may change ends with a comment: an
        // eager `when`'s element is no node the view keeps.
        if (dynamicChild(tree, nodes[nodes.len - 1]) and (out.items.len == 0 or out.items[out.items.len - 1].kind != .marker)) {
            _ = try pg.wantMarker(null);
            try pg.placeMarker(&out);
        }
        // A text stands before the node after it, an element of the view or
        // a comment, or at the view's end.
        for (pending.items) |x| {
            if (x.at == out.items.len) continue;
            const next = out.items[x.at];
            switch (next.kind) {
                .element => pg.texts.items[x.text].anchor = next.target,
                .piece => pg.texts.items[x.text].anchor = pg.pieces.items[next.piece].target,
                .marker => pg.texts.items[x.text].anchor_marker = next.piece,
                else => return later(cx, nodes[0], "a text hole beside markup that is not an element written in place"),
            }
        }
        return out.items;
    }

    fn element(pg: *Page, n: m.Node.Index, scope: parser.Scope, ctx: u32, top: bool) m.Error!Html {
        const tree = pg.tree;
        const e = tree.element(n);
        const facts = tree.elementFacts(e.row);
        const name = tree.string(facts.name);
        const ns = namespaceOf(facts.namespace);
        if (parser.misplacedIn(scope, name, ns)) |why| return pg.cx.report(n, why);
        if (parser.misnested(scope, name)) |why| return pg.cx.report(n, why);
        try elementSinks(pg.cx, tree, n, name, e);
        // The top element is the unit's node; every other has its place.
        const target: ?u32 = if (top and ctx == 0) null else blk: {
            pg.count += 1;
            break :blk pg.count - 1;
        };
        // A `For`, the only child of its element (§9, amended 2026-11-23):
        // one write of the element, which makes its rows agree with its list,
        // made before the element's own attributes are written — a
        // `select`'s `value` chooses among the options its rows make.
        const own_children = tree.childrenOf(e.children);
        const rows = !facts.void and own_children.len == 1 and tree.kind(own_children[0]) == .for_;
        const rows_at = pg.writes.items.len;
        if (rows) {
            if (parser.contentIn(scope, name) != .normal) return later(pg.cx, n, "the content of an element whose content the parser reads as text");
            try pg.forChild(own_children[0], target, ctx, scope.enter(name), null);
        }
        var attributes: std.ArrayList(u8) = .empty;
        // Each attribute whose value changes, where it stands among the
        // written ones, and a written `value` (`prerender.md` §4.1).
        var dynamic: std.ArrayList(Dynamic) = .empty;
        var value: ?[]const u8 = null;
        var classes_end: u32 = 0;
        for (tree.itemsOf(e.items), 0..) |it, i| {
            const before = pg.writes.items.len;
            const start: u32 = @intCast(attributes.items.len);
            if (try pg.item(n, target, ctx, ns != .html or foreignScope(scope), it, e.items.start + @as(u32, @intCast(i)), &attributes)) |v| value = v;
            if (pg.writes.items.len != before and pg.writes.items[before].what == .prop)
                try dynamic.append(pg.a(), .{ .at = @intCast(attributes.items.len), .write = @intCast(before) });
            // A class list's toggles stand at the attribute's start, its
            // baked names (`start .. classes_end`) being the string form's
            // to write with them (`prerender.md` §4.1).
            if (pg.writes.items.len != before and pg.writes.items[before].what == .entry and !pg.writes.items[before].what.entry.style) {
                for (before..pg.writes.items.len) |wi| try dynamic.append(pg.a(), .{ .at = start, .write = @intCast(wi) });
                classes_end = @intCast(attributes.items.len);
            }
        }
        // A control whose value changes, around its only child's `For`:
        // the rows and the value written by one binding, of both their read
        // sets, the rows first — the value chooses among the rows, whatever
        // write reaches either (§9, amended 2026-11-23). So are a control's
        // value and each attribute whose write can change what it shows
        // (`resetting`), the value last (`controlsLast`; §8.3, amended
        // 2026-12-31).
        if (controlled(tree, e)) {
            const own = pg.writes.items[rows_at..];
            const joined = for (own) |w| {
                if (w.target == target and (w.what == .rows or resettingWrite(w))) break true;
            } else false;
            if (joined) {
                try pg.resettingEffects(n, target, own);
                var all: std.ArrayList(u32) = .empty;
                for (own) |w| if (w.target == target and (w.what == .rows or w.stateful or resettingWrite(w))) try all.appendSlice(pg.a(), w.groups);
                const merged = try sorted(pg.a(), all.items);
                for (own) |*w| if (w.target == target and (w.what == .rows or w.stateful or resettingWrite(w.*))) {
                    // Not around a `For`: a control and its rows are written
                    // back by every bucket of theirs (§9, amended 2026-11-23).
                    if (w.stateful and !rows) w.own_groups = w.groups;
                    w.groups = merged;
                };
            }
        }
        const below_control = !rows and controlled(tree, e);
        if (below_control) pg.under_control += 1;
        defer if (below_control) {
            pg.under_control -= 1;
        };
        const base: Html = .{ .kind = .element, .name = name, .attributes = attributes.items, .ctx = ctx, .target = target, .dynamic = dynamic.items, .value = value, .classes_end = classes_end, .ns = ns };
        if (facts.void) {
            var out = base;
            out.void = true;
            return out;
        }
        const inner = scope.enter(name);
        const children = tree.childrenOf(e.children);
        if (parser.contentIn(scope, name) != .normal and children.len != 0 and !constantText(tree, scope, name, children)) return later(pg.cx, n, "the content of an element whose content the parser reads as text");
        if (rows) return base;
        // Texts and text holes only, a hole among them: the element's text
        // is one binding, mixed or alone.
        var holes: u32 = 0;
        const texts = for (children) |child| {
            switch (tree.kind(child)) {
                .text => {},
                .hole => if (textHole(tree.hole(child).kind)) {
                    holes += 1;
                } else break false,
                else => break false,
            }
        } else true;
        if (texts and holes != 0) {
            if (parser.movesText(inner.parent)) return pg.cx.report(n, "the parser moves text written here out of the table");
            var out = base;
            out.children = try pg.textOf(target, ctx, children);
            return out;
        }
        // Elements beside text holes (§8.2, amended 2026-11-24): each text
        // a node the mount makes before the element after it, one per text
        // or hole, as a row's are and as `browser-tea` keeps them; a hole's
        // written by `text` in its own group.
        const mixed = for (children) |child| {
            if (tree.kind(child) == .hole and textHole(tree.hole(child).kind)) break true;
        } else false;
        if (mixed) {
            if (pg.piece) return later(pg.cx, n, "a text hole beside an element in another module's markup");
            if (pg.cx.build.prerender != .none) return later(pg.cx, n, "a text hole beside an element, on a page that prerenders");
            if (parser.movesText(inner.parent)) return pg.cx.report(n, "the parser moves text written here out of the table");
        }
        // Each text of a mixed element, and the place in `out` of the node
        // after it, whose element it is made before.
        const Pending = struct { text: u32, at: usize };
        var pending: std.ArrayList(Pending) = .empty;
        var out: std.ArrayList(Html) = .empty;
        for (children, 0..) |child, ci| {
            if (mixed) switch (tree.kind(child)) {
                .text => {
                    try pending.append(pg.a(), .{ .text = @intCast(pg.texts.items.len), .at = out.items.len });
                    try pg.texts.append(pg.a(), .{ .parent = target, .text = tree.string(tree.text(child).text), .hole = false });
                    continue;
                },
                .hole => if (textHole(tree.hole(child).kind)) {
                    const h = tree.hole(child);
                    const hf = try pg.known(child, pg.cx.programHole(.{ .node = child }));
                    try pending.append(pg.a(), .{ .text = @intCast(pg.texts.items.len), .at = out.items.len });
                    if (hf.bake) |b| {
                        try pg.texts.append(pg.a(), .{ .parent = target, .text = b, .hole = false });
                        continue;
                    }
                    try pg.writes.append(pg.a(), .{
                        .target = target,
                        .ctx = ctx,
                        .groups = try sorted(pg.a(), &.{hf.group}),
                        .what = .{ .text = try pg.a().dupe(Part, &.{.{ .value = h.value }}) },
                        .string = h.kind != .text_number and h.kind != .text_bool,
                        .text_node = @intCast(pg.texts.items.len),
                    });
                    try pg.texts.append(pg.a(), .{ .parent = target, .text = "", .hole = true });
                    continue;
                },
                else => {},
            };
            // What follows a `For`, a region or a `Show`: an element, which
            // it stands before; nothing, and it stands at the element's end;
            // or anything else, and it stands before a comment of its own,
            // written in its place (§8.2, amended 2026-11-24).
            const at_end = ci + 1 == children.len;
            const before_element = !at_end and tree.kind(children[ci + 1]) == .element;
            const place: RegionAt = .{ .at = .{ .parent = target, .at_mount = false, .next = before_element, .marker = !at_end and !before_element } };
            // A `For` beside other children: its rows stand before the
            // element after it, before its comment, or at its parent's end.
            if (tree.kind(child) == .for_) {
                const end = if (before_element or at_end) try forEnd(pg, e, children, ci, pg.count) else end: {
                    _ = try forEnd(pg, e, children[0 .. ci + 1], ci, pg.count);
                    break :end null;
                };
                try pg.forChild(child, target, ctx, inner, end);
                if (!at_end and !before_element) {
                    pg.fors.items[pg.fors.items.len - 1].marker = try pg.wantMarker(target);
                }
                try pg.placeMarker(&out);
                continue;
            }
            // A `Show`: a branch region of two arms, where a region would
            // stand (§8.2, amended 2026-11-23, *A `Show`*).
            if (tree.kind(child) == .show) {
                const at: RegionAt = if (pg.under_control != 0)
                    .{ .refused = "a `Show` inside a control whose value changes" }
                else
                    place;
                try pg.show(child, ctx, at, inner);
                try pg.placeMarker(&out);
                continue;
            }
            if (tree.kind(child) == .hole) {
                const h = tree.hole(child);
                if (h.kind == .maybe_html or h.kind == .list_html) {
                    // A `Maybe` or a list of markup: shown as blocks (§8.2,
                    // amended 2026-12-10).
                    try pg.valueHole(child, ctx, if (pg.under_control != 0) .{ .refused = "" } else place);
                    try pg.placeMarker(&out);
                    continue;
                }
                if (h.kind != .html) return later(pg.cx, child, "a hole that is not text of a `String`, a `Char`, a number or a `Bool`, or markup");
                if (try pg.cx.programPiece(child)) |piece_facts| {
                    try out.append(pg.a(), try pg.pieceHole(child, piece_facts, ctx, inner));
                    continue;
                }
                // Where a branch region would stand: before the element after
                // the hole, before its comment, or at the element's end (§8.2,
                // amended 2026-11-23 and 2026-11-24).
                const at: RegionAt = if (pg.under_control != 0)
                    .{ .refused = "a branch whose arms read what it binds, inside a control whose value changes" }
                else
                    place;
                if (try pg.helper(child, inner, ctx, &out, at)) {
                    try pg.placeMarker(&out);
                    continue;
                }
                try pg.when(child, inner, ctx, &out, at, null);
                try pg.placeMarker(&out);
                continue;
            }
            // A component: its own kind, shown as a value where a region
            // would stand (§8.4, amended 2026-12-10, *A component*).
            if (tree.kind(child) == .component) {
                try pg.valueHole(child, ctx, if (pg.under_control != 0) .{ .refused = "" } else place);
                try pg.placeMarker(&out);
                continue;
            }
            try out.appendSlice(pg.a(), try pg.markup(child, inner, ctx, false));
        }
        // A text stands before the node after it, which must be an element
        // of the unit's markup or a comment, or at the element's end.
        for (pending.items) |x| {
            if (x.at == out.items.len) continue;
            const next = out.items[x.at];
            switch (next.kind) {
                .element => pg.texts.items[x.text].anchor = next.target,
                .marker => pg.texts.items[x.text].anchor_marker = next.piece,
                else => return later(pg.cx, n, "a text hole beside markup that is not an element written in place"),
            }
        }
        var element_ = base;
        element_.children = out.items;
        return element_;
    }

    /// The text of element `n` (`target`), its children texts and holes:
    /// baked into the markup when every hole is, else one binding.
    fn textOf(pg: *Page, target: ?u32, ctx: u32, children: []const m.Node.Index) m.Error![]const Html {
        const tree = pg.tree;
        var parts: std.ArrayList(Part) = .empty;
        var groups: std.ArrayList(u32) = .empty;
        var baked: std.ArrayList(u8) = .empty;
        var all_baked = true;
        // Whether the text written is a `String` already: no lone number.
        var string = true;
        for (children) |child| switch (tree.kind(child)) {
            .text => {
                const s = tree.string(tree.text(child).text);
                try parts.append(pg.a(), .{ .text = s });
                try baked.appendSlice(pg.a(), s);
            },
            else => {
                const h = tree.hole(child);
                const facts = try pg.known(child, pg.cx.programHole(.{ .node = child }));
                if (facts.bake) |b| {
                    try parts.append(pg.a(), .{ .text = b });
                    try baked.appendSlice(pg.a(), b);
                } else {
                    all_baked = false;
                    try parts.append(pg.a(), .{ .value = h.value });
                    if ((h.kind == .text_number or h.kind == .text_bool)) string = false;
                    try groups.append(pg.a(), facts.group);
                }
            },
        };
        if (all_baked) {
            if (baked.items.len == 0) return &.{};
            var escaped: std.ArrayList(u8) = .empty;
            try escapeText(pg.a(), &escaped, baked.items);
            return pg.a().dupe(Html, &.{.{ .kind = .text, .name = escaped.items, .ctx = ctx }});
        }
        try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = try sorted(pg.a(), groups.items), .what = .{ .text = parts.items }, .string = string or parts.items.len > 1 });
        return &.{};
    }

    /// The page's string, `html`, with each piece's mark replaced by that
    /// piece's name: one string, or a template of the two.
    fn htmlValue(pg: *Page, html: []const u8) m.Error!m.Expr {
        const js = pg.cx.js;
        if (std.mem.indexOfScalar(u8, html, 0) == null) return js.string(html);
        var parts: std.ArrayList(m.TemplatePart) = .empty;
        var rest = html;
        while (std.mem.indexOfScalar(u8, rest, 0)) |open| {
            if (open != 0) try parts.append(pg.a(), .{ .text = rest[0..open] });
            const close = open + 1 + std.mem.indexOfScalar(u8, rest[open + 1 ..], 0).?;
            const index = std.fmt.parseInt(u32, rest[open + 1 .. close], 10) catch unreachable;
            const u = pg.pieces.items[index];
            try parts.append(pg.a(), .{ .expr = try js.name(try pg.cx.programPieceName(u.node, u.data.html)) });
            rest = rest[close + 1 ..];
        }
        if (rest.len != 0) try parts.append(pg.a(), .{ .text = rest });
        return js.template(parts.items);
    }

    /// `node`, the page's parsed markup, made anew by `importNode` when it
    /// holds a custom element: the browser upgrades one the parser made
    /// out of the page only as it enters the page, which is after the first
    /// pass, and a property written before that would hide the element's
    /// own (`browser`'s `dom` lowering imports such a template too).
    fn upgraded(pg: *Page, node: m.Expr) m.Error!m.Expr {
        if (!pg.holdsCustom(pg.top_nodes)) return node;
        return pg.cx.js.call(try pg.cx.js.name(try pg.cx.runtime("imported")), &.{node});
    }

    fn holdsCustom(pg: *const Page, nodes: []const Html) bool {
        for (nodes) |n| switch (n.kind) {
            .element => if (std.mem.indexOfScalar(u8, n.name, '-') != null or std.mem.indexOf(u8, n.attributes, " is=") != null or pg.holdsCustom(n.children)) return true,
            .piece => if (pg.holdsCustom(pg.pieces.items[n.piece].data.nodes)) return true,
            .text, .marker => {},
        };
        return false;
    }

    /// An `html` hole that is another module's root, written as pieces
    /// (§8.4): its static markup in place, its elements numbered after its
    /// top element's place.
    fn pieceHole(pg: *Page, n: m.Node.Index, facts: *const m.PieceFacts, ctx: u32, scope: parser.Scope) m.Error!Html {
        if (!facts.written) return error.Reported;
        const data: *const PieceData = @ptrCast(@alignCast(facts.data.?));
        // The piece's markup was checked where its own module wrote it, at a
        // root; the parser reads it where it stands in this page (#373).
        if (rebuilt(scope, data.nodes)) |why| return pg.cx.report(n, why);
        // Its module compiled it at an HTML root, its writes those of HTML
        // elements; an `<a>` or a `<title>` the parser makes SVG's here
        // would need a foreign element's (a `Bool` written by its property
        // writes nothing on one; §8.2, amended 2026-12-10, *SVG and MathML*).
        if ((scope.svg or scope.math) and data.nodes.len != 0 and data.nodes[0].ns == .html) return later(pg.cx, n, "another module's markup whose top element is an HTML element that the parser makes SVG's or MathML's where it stands, such as an `<a>` inside an `<svg>`,");
        if (ctx != 0) return later(pg.cx, n, "another module's markup inside an `if` or a `case` of the `view`");
        try pg.pieces.append(pg.a(), .{ .node = n, .target = pg.count, .data = data });
        pg.count += 1 + data.count;
        return .{ .kind = .piece, .name = data.top, .piece = @intCast(pg.pieces.items.len - 1), .ctx = ctx };
    }

    /// An `html` hole whose value calls a function of the program's own
    /// module that returns markup written in place (§8.4, amended
    /// 2026-10-19): its markup is walked here, in a context of its own,
    /// whose values are evaluated with the call's arguments bound, and its
    /// holes have the facts of the call's path. False when the hole is not
    /// such a call, for `when` to try; a call that is one but cannot be
    /// written in place is refused.
    fn helper(pg: *Page, n: m.Node.Index, scope: parser.Scope, ctx: u32, out: *std.ArrayList(Html), where: RegionAt) m.Error!bool {
        const cx = pg.cx;
        const callee = cx.programCallee(n) orelse return false;
        const r = callee.root orelse switch (callee.refusal) {
            .not_markup => return false,
            .recursive => return pg.valueCall(n, ctx, where),
            .other_module => return false,
            .branch => return pg.helperBranch(n, callee, scope, ctx, out, where),
            else => return pg.valueCall(n, ctx, where),
        };
        if (callee.maps != 0) return pg.valueCall(n, ctx, where);
        if (callee.statements) return pg.valueCall(n, ctx, where);
        // A body of several nodes with a `For`, a `Show` or a text hole at its
        // top level, which no element of the page holds in place, is a value
        // (§8.2, amended 2026-12-10, *A unit of several nodes*).
        if (try fragmentNeedsUnit(pg.a(), pg.tree, pg.tree.root(r).node)) return pg.valueCall(n, ctx, where);
        const facts = cx.programHole(.{ .node = n });
        try pg.ctxs.append(pg.a(), .{ .parent = ctx, .node = n, .arm = 0, .root = r, .group = facts.group, .entry_groups = facts.entry_groups, .kind = .call });
        const inner: u32 = @intCast(pg.ctxs.items.len - 1);
        try cx.programInlineEnter(null, n, null, false);
        defer cx.programInlineLeave();
        try out.appendSlice(pg.a(), try pg.markup(pg.tree.root(r).node, scope, inner, false));
        return true;
    }

    /// A view helper whose body is a branch (§8.4, amended 2026-11-23,
    /// #2498): the call entered, its parameters bound, as a call written in
    /// place is, and in that context the callee's branch compiled as the
    /// same branch written at the hole would be — eager `when`s, or a
    /// branch region. The hole's facts are read outside the call, on the
    /// path the call's frame extends.
    fn helperBranch(pg: *Page, n: m.Node.Index, callee: m.Program.Callee, scope: parser.Scope, ctx: u32, out: *std.ArrayList(Html), where: RegionAt) m.Error!bool {
        const cx = pg.cx;
        if (callee.maps != 0) return pg.valueCall(n, ctx, where);
        if (callee.statements) return pg.valueCall(n, ctx, where);
        const facts = try pg.known(n, cx.programHole(.{ .node = n }));
        try cx.programInlineEnter(null, n, null, false);
        var entered = true;
        defer if (entered) cx.programInlineLeave();
        // A branch the walk cannot write in place — an arm that is markup
        // computed at run time — makes the call a value (§8.2, amended
        // 2026-12-10).
        const arm_root = (if (cx.programBranch(n)) |b| inPlaceRoot(b) else null) orelse {
            cx.programInlineLeave();
            entered = false;
            return pg.valueCall(n, ctx, where);
        };
        try pg.ctxs.append(pg.a(), .{ .parent = ctx, .node = n, .arm = 0, .root = arm_root, .group = facts.group, .entry_groups = facts.entry_groups, .kind = .call, .bare = true });
        try pg.when(n, scope, @intCast(pg.ctxs.items.len - 1), out, where, facts);
        return true;
    }

    /// Whether every context from `ctx` out to the `view`'s is the call of
    /// a helper whose body is a branch (`Ctx.bare`): where a branch region
    /// may stand besides the `view`'s own markup (§8.4, amended
    /// 2026-11-23).
    fn bareChain(pg: *const Page, ctx: u32) bool {
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            if (c != 0 and !pg.ctxs.items[c].bare) return false;
        }
        return true;
    }

    /// An `html` hole among an element's children: an eager `when`
    /// (§8.2, D-b) — an `if` one arm of which is one element written in
    /// place and the other `<></>`. Its element is in the markup, in the
    /// arm's context; the `when` is a write of the hole's context.
    fn when(pg: *Page, n: m.Node.Index, scope: parser.Scope, ctx: u32, out: *std.ArrayList(Html), where: RegionAt, known_facts: ?m.Program.HoleFacts) m.Error!void {
        const cx = pg.cx;
        const tree = pg.tree;
        const br = cx.programBranch(n) orelse return pg.valueHole(n, pg.valueOuter(n, ctx), where);
        if (inPlaceRoot(br) == null) return pg.valueHole(n, pg.valueOuter(n, ctx), where);
        if (br.arms.len < 2) return pg.region(n, br, ctx, where, scope, known_facts);
        // A choice that may have an effect other than `Debug`'s is a region's:
        // one evaluation of it chooses the arm, where each eager `when` would
        // choose again (§8.2, amended 2026-12-10, #2681). One whose only
        // effect is `Debug`'s stays eager: its log lines differ in number.
        if (br.selector_effect and (if (n == .none) br.effect else tree.everyRender(tree.hole(n).value))) return pg.region(n, br, ctx, where, scope, known_facts);
        // Each arm one element written in place, or `<></>`: one eager
        // `when` per element arm (§8.2, D-b; a `case`, amended 2026-10-19).
        var shown: std.ArrayList(u32) = .empty;
        var removed = false;
        for (br.arms, 0..) |arm, k| {
            if (arm.dead) {
                removed = true;
                continue;
            }
            const r = switch (arm.what) {
                .markup => |r| r,
                else => return pg.region(n, br, ctx, where, scope, known_facts),
            };
            const node = tree.root(r).node;
            const empty = tree.kind(node) == .fragment and tree.fragment(node).children.len == 0;
            // An arm with statements, `<></>` too, is a region's: they run
            // in its choice (§8.2, amended 2026-11-24).
            if (arm.statements) return pg.region(n, br, ctx, where, scope, known_facts);
            if (empty) continue;
            // An arm of several nodes is a region's unit (§8.2, amended
            // 2026-12-10, *A unit of several nodes*).
            if (tree.kind(node) == .fragment or tree.kind(node) == .for_) return pg.region(n, br, ctx, where, scope, known_facts);
            if (tree.kind(node) != .element) return pg.valueHole(n, pg.valueOuter(n, ctx), where);
            // An arm that holds a component is a region's: its unit shows the
            // component as a value (§8.4, amended 2026-12-10, A3).
            if (holdsComponent(tree, node)) return pg.region(n, br, ctx, where, scope, known_facts);
            // An arm that reads what the branch binds, or has `let`s: a
            // branch region (§8.2, amended 2026-11-23).
            if (!arm.eager or arm.statements) return pg.region(n, br, ctx, where, scope, known_facts);
            try shown.append(pg.a(), @intCast(k));
        }
        if (shown.items.len == 0 and !removed) return pg.valueHole(n, pg.valueOuter(n, ctx), where);
        // At the mount node, eager arms would be several top-level nodes:
        // the branch is a region there (§8.2, amended 2026-11-23). So is one
        // eager arm where the view is one node: its element would be the
        // page's node, and comes and goes (amended 2026-12-27, #3248).
        if ((shown.items.len > 1 or !pg.multi_top) and where == .at and where.at.at_mount) return pg.region(n, br, ctx, where, scope, known_facts);
        const facts = known_facts orelse try pg.known(n, cx.programHole(.{ .node = n }));
        if (shown.items.len == 0) {
            // Retain selector and helper-argument effects and throws.
            var groups: std.ArrayList(u32) = .empty;
            try groups.append(pg.a(), facts.group);
            var at: ?u32 = ctx;
            while (at) |c| : (at = pg.ctxs.items[c].parent) {
                const call = pg.ctxs.items[c];
                if (call.kind != .call) continue;
                try groups.appendSlice(pg.a(), call.entry_groups);
            }
            try pg.writes.append(pg.a(), .{ .target = null, .ctx = ctx, .groups = try sorted(pg.a(), groups.items), .what = .{ .observe = n } });
            return;
        }
        for (shown.items) |s| {
            const armRoot = br.arms[s].what.markup;
            try pg.ctxs.append(pg.a(), .{ .parent = ctx, .node = n, .arm = s, .arms = @intCast(br.arms.len), .root = armRoot, .group = facts.group });
            const inner: u32 = @intCast(pg.ctxs.items.len - 1);
            // The `when` before the arm's own writes: document order. It
            // reads what choosing the arm reads, and no more (§8.2, amended
            // 2026-10-24): every value of the shown arm is a write of its
            // own, in the groups of its own hole, and `when` only puts the
            // element or its placeholder in the page.
            try pg.writes.append(pg.a(), .{ .target = pg.count, .ctx = ctx, .groups = try sorted(pg.a(), &.{facts.selector_group orelse facts.group}), .what = .{ .when = .{ .node = n, .shown = s, .arms = @intCast(br.arms.len) } } });
            _ = try cx.programBranchEnter(null, n, s, false, null);
            defer cx.programInlineLeave();
            try out.append(pg.a(), try pg.element(tree.root(armRoot).node, scope, inner, false));
        }
    }

    /// `valueHole` for a call `helper` or `helperBranch` cannot write in
    /// place: the call is evaluated, and what it returns shown as blocks.
    fn valueCall(pg: *Page, n: m.Node.Index, ctx: u32, at: RegionAt) m.Error!bool {
        try pg.valueHole(n, ctx, at);
        return true;
    }

    /// The context hole `n`'s value is evaluated in: `ctx`, or, when `ctx`
    /// is the call of a helper whose body is a branch entered at `n` itself,
    /// the context around that call.
    fn valueOuter(pg: *const Page, n: m.Node.Index, ctx: u32) u32 {
        var c = ctx;
        while (c != 0 and pg.ctxs.items[c].bare and pg.ctxs.items[c].node == n) c = pg.ctxs.items[c].parent.?;
        return c;
    }

    /// An `html` hole of the page whose value is markup that no hole enters
    /// in place — a value a function returns, a `Maybe` or a list of markup
    /// (§8.2, amended 2026-12-10, *A markup value at run time*) — standing
    /// where `at` says, in context `ctx`: one write, in the hole's read set,
    /// whose binding function evaluates the value and shows its blocks.
    fn valueHole(pg: *Page, n: m.Node.Index, ctx: u32, at: RegionAt) m.Error!void {
        const cx = pg.cx;
        const place = switch (at) {
            .refused => return later(cx, n, "markup held as a value here: inside a control whose value changes, or in a fragment that is not the `view`'s top level,"),
            .at => |x| x,
        };
        if (pg.piece) return later(cx, n, "markup held as a value in another module's markup");
        if (cx.build.prerender != .none) return later(cx, n, "markup held as a value on a page that prerenders");
        var c: ?u32 = ctx;
        while (c) |i| : (c = pg.ctxs.items[i].parent) {
            if (i != 0 and pg.ctxs.items[i].kind == .arm) return later(cx, n, "markup held as a value inside an `if` or a `case` written eagerly");
        }
        // Markup held in the model is a value like any other (§8.2, amended
        // 2026-12-10, #2870): no rule refuses it.
        const facts = try pg.known(n, cx.programHole(.{ .node = n }));
        try pg.values.append(pg.a(), .{
            .node = n,
            .parent = place.parent,
            .at_mount = place.at_mount,
            .end = if (place.next) pg.count else null,
            .marker = if (place.marker) try pg.wantMarker(place.parent) else null,
        });
        try pg.writes.append(pg.a(), .{ .target = place.parent, .ctx = ctx, .groups = try sorted(pg.a(), &.{facts.group}), .what = .{ .value = @intCast(pg.values.items.len - 1) } });
        // A block may hold an event: its messages go through the dispatcher.
        pg.row_events = true;
    }

    /// A value hole's binding function (§8.2, amended 2026-12-10): its
    /// context entered, its value evaluated, and shown by `valueShown`.
    fn writeValueHole(pg: *Page, blk: m.Block, wi: u32) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const w = pg.writes.items[wi];
        const u = pg.values.items[w.what.value];
        // A `view` computed at run time (`valueView`): `view model`, and a
        // document's body shown and its title written from the one value.
        if (u.node == .none) {
            const view = try cx.programField(blk, .view, try pg.modelRef());
            if (pg.p.constructor < 2) {
                try js.expression(blk, try js.call(try js.name(try cx.runtime("valueShown")), &.{ try js.name(u.state), view, try js.literal(.false) }));
                return;
            }
            const document = try cx.fresh("document");
            try js.constant(blk, document, view);
            try js.expression(blk, try js.call(try js.name(try cx.runtime("valueShown")), &.{ try js.name(u.state), try cx.programRecordField(try js.name(document), "body"), try js.literal(.false) }));
            try js.expression(blk, try js.call(try js.name(try cx.runtime("title")), &.{try cx.programRecordField(try js.name(document), "title")}));
            return;
        }
        if (pg.tree.kind(u.node) == .component) {
            const entered = try pg.enter(blk, w.ctx, null, try pg.componentReads(u.node));
            const shown = try pg.componentValue(blk, w.ctx, u.node);
            try js.expression(blk, try js.call(try js.name(try cx.runtime(if (pg.keep_value) "valueKept" else "valueShown")), &.{ try js.name(u.state), shown, try js.literal(.false) }));
            pg.leave(entered);
            return;
        }
        const h = pg.tree.hole(u.node);
        const entered = try pg.enter(blk, w.ctx, null, &.{h.value});
        var reads: std.ArrayList(m.Value.Index) = .empty;
        try pg.holeEvaluated(u.node, &reads);
        try cx.rootValues(blk, pg.ctxs.items[w.ctx].root, reads.items);
        const v = try cx.value(h.value);
        try js.expression(blk, try js.call(try js.name(try cx.runtime(if (pg.keep_value) "valueKept" else "valueShown")), &.{
            try js.name(u.state),
            if (h.kind == .maybe_html) try cx.maybe(v) else v,
            try js.literal(if (h.kind == .list_html) .true else .false),
        }));
        pg.leave(entered);
    }

    /// A branch region (§8.2, amended 2026-11-23): the branch at hole `n` —
    /// `none` for a `view` whose body is the branch — whose arms are not
    /// eager `when`s, in context `ctx`, standing where `at` says. Each arm
    /// with a node is a unit of its own, planned as a `For`'s row is; the
    /// region is one write, in the read set of the whole branch value.
    fn region(pg: *Page, n: m.Node.Index, br: m.Program.Branch, ctx: u32, at: RegionAt, scope: parser.Scope, known_facts: ?m.Program.HoleFacts) m.Error!void {
        const cx = pg.cx;
        const tree = pg.tree;
        const statements_from = pg.statement_groups.items.len;
        const place = switch (at) {
            .refused => |why| return pg.regionLater(n, why),
            .at => |x| x,
        };
        // Another module's markup is a piece of one element (§8.4).
        if (pg.piece) return pg.regionLater(n, not_when);
        // A helper whose body is the branch is entered with no markup of its
        // own around the region (§8.4, amended 2026-11-23).
        if (!pg.bareChain(ctx)) return pg.regionLater(n, if (br.selector_effect and br.arms.len > 1 and armsEager(br)) "a branch whose choice of arm may have an effect, inside an `if` or a `case` written eagerly or a helper's markup," else "a branch whose arms read what it binds, inside an `if` or a `case` written eagerly or a helper's markup");
        if (cx.build.prerender != .none) return pg.regionLater(n, "a branch whose arms read what it binds, or a `view` whose body is an `if` or a `case`, on a page that prerenders");
        const arms = try pg.a().alloc(?RegionUse.Arm, br.arms.len);
        var any = false;
        for (br.arms, arms, 0..) |arm, *out, k| {
            out.* = null;
            if (arm.dead) continue;
            const r = switch (arm.what) {
                .markup, .call => |r| r,
                // An arm that never returns (`Debug.todo`) throws as the value
                // is chosen (`programBranchChoose`), and shows nothing.
                .value => if (arm.never) continue else return pg.regionLater(n, not_when),
            };
            const top = tree.root(r).node;
            // One element, or several nodes (§8.2, amended 2026-12-10).
            const ut = (try unitTop(pg.a(), tree, top)) orelse {
                if (arm.what == .markup and tree.kind(top) == .fragment) continue;
                return pg.regionLater(n, not_when);
            };
            _ = try cx.programBranchEnter(null, n, @intCast(k), false, null);
            defer cx.programInlineLeave();
            const unit_plan = try RowBuild.unitOf(pg, ut, scope, true);
            out.* = .{ .plan = unit_plan, .root = r, .call = arm.what == .call };
            any = true;
            pg.row_events = pg.row_events or unit_plan.events;
        }
        if (!any) return pg.regionLater(n, not_when);
        const facts = known_facts orelse cx.programHole(.{ .node = n });
        if (facts.group == std.math.maxInt(u32)) return pg.regionLimit(n, "the write-set pass did not reach this branch on the `view`'s call path, so `browser-inline` cannot say which messages change it");
        // An arm's statements run in the choice, so the region's entry is
        // also in their read sets, and in those of its units' (§8.2,
        // amended 2026-11-24).
        try pg.armStatementGroups(n, br);
        const groups = try pg.withStatements(facts.group, statements_from);
        try pg.regions.append(pg.a(), .{ .node = n, .arms = arms, .parent = place.parent, .at_mount = place.at_mount, .end = if (place.next) pg.count else null, .marker = if (place.marker) try pg.wantMarker(place.parent) else null });
        try pg.writes.append(pg.a(), .{ .target = place.parent, .ctx = ctx, .groups = groups, .what = .{ .region = @intCast(pg.regions.items.len - 1) } });
    }

    /// A `Show` (§8.2, amended 2026-11-23, *A `Show`*), standing where `at`
    /// says, in context `ctx`: a branch region whose arm 0 is its fallback
    /// and arm 1 its body, a row of one item; one write, in the `Show`'s
    /// read set, which the write-set pass records as one edge.
    fn show(pg: *Page, n: m.Node.Index, ctx: u32, at: RegionAt, scope: parser.Scope) m.Error!void {
        const cx = pg.cx;
        const tree = pg.tree;
        const place = switch (at) {
            .refused => |why| return later(cx, n, why),
            .at => |x| x,
        };
        if (pg.piece) return later(cx, n, "a `Show` in another module's markup");
        if (!pg.bareChain(ctx)) return later(cx, n, "a `Show` inside an `if` or a `case` written eagerly or a helper's markup");
        if (cx.build.prerender != .none) return later(cx, n, "a `Show` on a page that prerenders");
        const statements_from = pg.statement_groups.items.len;
        const s = tree.show(n);
        const effect = "a `Show` whose `when` or key function may have an effect, which would run at every render,";
        if (cx.programShowEffect(n)) return later(cx, n, effect);
        // The body: a lambda whose result is one element, planned as a row.
        const row = tree.row(s.body);
        // A body that is a lambda whose body is a branch, or a named
        // function, is planned as a `For`'s row of that shape is (§8.2,
        // amended 2026-11-24).
        const body_plan = if (row.kind == .lambda and cx.programBranch(n) != null)
            try RowBuild.branchRow(pg, n, cx.programBranch(n).?, scope)
        else if (row.kind == .function)
            try RowBuild.namedRow(pg, n, scope, "a `Show`", false)
        else plan: {
            const not_one = "a `Show` whose body is not a lambda whose result is one element written in place, or an `if` or a `case` whose arms are each one element or `<></>`, or a function of the program's own module whose body is one";
            if (row.kind != .markup) return later(cx, n, not_one);
            const top = tree.root(row.body).node;
            const ut = (try unitTop(pg.a(), tree, top)) orelse return later(cx, n, not_one);
            break :plan try RowBuild.unitOf(pg, ut, scope, false);
        };
        // The fallback: none, one element or `<></>` written in place, or
        // `Html.text e`.
        const fallback: ?RegionUse.Arm = if (s.fallback == null) null else try pg.fallbackArm(n, scope, "a `Show`");
        const arms = try pg.a().alloc(?RegionUse.Arm, 2);
        arms[0] = fallback;
        arms[1] = .{ .plan = body_plan, .root = row.body, .body = true };
        for (arms) |x| if (x) |arm| {
            pg.row_events = pg.row_events or arm.plan.events;
        };
        const facts = try pg.known(n, cx.programHole(.{ .node = n }));
        // By identity over a value that may hold a record or a list (not
        // primitive-`eq`, not identity-safe), the runtime keeps no key
        // (`boundary.md` §9.4.8): the body is a new one when a key's writes
        // may make the payload another object, its selector's read set —
        // all of the `Show`'s where the pass has none.
        const renew: ?u32 = if (s.mode == .identity and !s.value_is_primitive and !tree.identitySafe(s.when)) facts.selector_group orelse facts.group else null;
        try pg.regions.append(pg.a(), .{ .node = n, .arms = arms, .parent = place.parent, .at_mount = place.at_mount, .end = if (place.next) pg.count else null, .marker = if (place.marker) try pg.wantMarker(place.parent) else null, .renew = renew });
        try pg.writes.append(pg.a(), .{ .target = place.parent, .ctx = ctx, .groups = try pg.withStatements(facts.group, statements_from), .what = .{ .region = @intCast(pg.regions.items.len - 1) } });
    }

    /// The fallback of `Show` or `For` `n` (`what`), which has one, as an
    /// arm: one element written in place, a unit; `Html.text e`, a text
    /// node; or null for `<></>`. Any other is a limit of the compiler.
    fn fallbackArm(pg: *Page, n: m.Node.Index, scope: parser.Scope, what: []const u8) m.Error!?RegionUse.Arm {
        const cx = pg.cx;
        const tree = pg.tree;
        if (cx.programShowFallback(n)) |r| {
            const fb_top = tree.root(r).node;
            // One element, or several nodes (§8.2, amended 2026-12-10).
            const ut = (try unitTop(pg.a(), tree, fb_top)) orelse {
                if (tree.kind(fb_top) == .fragment) return null;
                return later(cx, n, try std.fmt.allocPrint(pg.a(), "{s} whose fallback is this markup", .{what}));
            };
            return .{ .plan = try RowBuild.unitOf(pg, ut, scope, false), .root = r };
        }
        if (cx.programShowFallbackIsText(n)) {
            if (parser.movesText(scope.parent)) return cx.report(n, "the parser moves text written here out of the table");
            const p = try pg.a().create(RowPlan);
            // A text node, its text written by `set` (`text`).
            p.* = .{ .html = " ", .nodes = &.{.{ .kind = .text, .name = " " }}, .elements = false, .ops = &.{}, .events = false, .stateful = false };
            // `root` is unused for a text: the row's body stands in.
            const body = if (tree.kind(n) == .show) tree.row(tree.show(n).body).body else tree.row(tree.for_(n).row).body;
            return .{ .plan = p, .root = body, .text = true };
        }
        return later(cx, n, try std.fmt.allocPrint(pg.a(), "{s} whose fallback is markup held in data or chosen at run time", .{what}));
    }

    /// What a `Show` reads of its declaration: its `when`, its key
    /// function, its fallback and its body's captures. The body's own
    /// values are its row's, evaluated with `v` bound.
    fn showReads(pg: *Page, n: m.Node.Index, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        const s = pg.tree.show(n);
        try out.append(pg.a(), s.when);
        if (s.mode == .key) if (s.key) |k| try out.append(pg.a(), k);
        if (s.fallback) |fb| try out.append(pg.a(), fb);
        const row = pg.tree.row(s.body);
        for (0..row.captures.len) |k| try out.append(pg.a(), row.captures.at(@intCast(k)));
    }

    /// A `Show`'s binding function (§8.2, amended 2026-11-23, *A `Show`*):
    /// the `view` entered, `when` evaluated once, and the arm it takes
    /// prepared — on `Just v`, the key and every value of the body with
    /// `v` bound; on `Nothing` alone, the fallback's — before `keyShown`
    /// shows it.
    fn writeShow(pg: *Page, blk: m.Block, w: Write, u: *const RegionUse) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const s = pg.tree.show(u.node);
        const r = pg.ctxs.items[w.ctx].root;
        var reads: std.ArrayList(m.Value.Index) = .empty;
        try pg.showReads(u.node, &reads);
        const entered = try pg.enter(blk, w.ctx, null, reads.items);
        // `when`, the key function and the body's captures, where the
        // `Show` stands.
        var own: std.ArrayList(m.Value.Index) = .empty;
        try own.append(pg.a(), s.when);
        if (s.mode == .key) if (s.key) |k| try own.append(pg.a(), k);
        const row = pg.tree.row(s.body);
        for (0..row.captures.len) |k| try own.append(pg.a(), row.captures.at(@intCast(k)));
        try cx.rootValues(blk, r, own.items);
        const chosen = try cx.fresh("shown");
        try js.constant(blk, chosen, try cx.value(s.when));
        const captures = try pg.a().alloc(m.Name, row.captures.len);
        for (captures, 0..) |*c, k| {
            c.* = try cx.fresh("capture");
            try js.constant(blk, c.*, try cx.value(row.captures.at(@intCast(k))));
        }
        // On `Just v`: the key once, then the body's values.
        const then = try js.block();
        const payload = try cx.fresh("item");
        try js.constant(then, payload, try cx.maybe(try js.name(chosen)));
        // By identity over a value that is not primitive-`eq`, no key: the
        // region is `armShown`'s, and its renewal entry, which ran before
        // this one at a key whose writes may make `v` another object, made
        // the body a new one (§8.2, amended 2026-11-27).
        const renewed = u.renew != null;
        const key_name = try cx.fresh("key");
        if (!renewed) {
            const key = if (s.mode == .key) try cx.call(try cx.value(s.key.?), &.{try js.name(payload)}) else try js.name(payload);
            try js.constant(then, key_name, key);
        }
        const body = u.arms[1].?;
        const body_shown: [2]m.Expr = if (body.plan.branch) |arms| shown: {
            // A body whose top is a branch (§8.2, amended 2026-11-24): `v`
            // bound — the named function's call entered with it, for one
            // whose body is the branch — the arm chosen and prepared, and
            // the arm's row made by `rowArm` in an `emptyRow`, as a `For`'s
            // row whose top is a branch is.
            if (body.plan.named != null) {
                try pg.enterNamed(then, u.node, payload, null);
            } else try cx.rowValuesOf(then, s.body, payload, null, &.{});
            defer if (body.plan.named != null) cx.programInlineLeave();
            const pick = try js.name(try pg.prepareRegion(then, u.node, arms, false));
            const st = try js.block();
            const r_ = try cx.fresh("row");
            try js.expression(st, try js.call(try js.name(try cx.runtime("rowArm")), &.{
                try js.name(r_),
                try js.index(pick, try pg.num(0)),
                try js.index(pick, try pg.num(1)),
                try js.index(pick, try pg.num(2)),
            }));
            break :shown .{ try js.name(try cx.runtime("emptyRow")), try js.arrow(&.{r_}, st) };
        } else if (body.plan.named) |named| shown: {
            // A named function of one element: its call entered with `v`,
            // its body's values evaluated as an arm's are.
            try pg.enterNamed(then, u.node, payload, null);
            defer cx.programInlineLeave();
            var values: std.ArrayList(m.Value.Index) = .empty;
            try pg.unitValues(body.plan, &values);
            var lets: std.ArrayList(m.Value.Index) = .empty;
            try lets.appendSlice(pg.a(), values.items);
            try pg.namedLets(body.plan, &lets);
            try pg.bindLets(then, named.root.?, lets.items);
            try cx.rootValues(then, named.root.?, values.items);
            break :shown try pg.showArm(body);
        } else shown: {
            // A `For`'s fallback in the body is markup, no value: the body
            // then evaluates only what its writes read (§9, amended
            // 2026-11-24).
            const fallbacks = for (body.plan.ops) |op| {
                if (op.what == .rows and pg.tree.for_(op.what.rows.node).fallback != null) break true;
            } else false;
            if (fallbacks) {
                var values: std.ArrayList(m.Value.Index) = .empty;
                try pg.unitValues(body.plan, &values);
                try cx.rowValuesOf(then, s.body, payload, null, values.items);
            } else _ = try cx.rowValues(then, s.body, payload, null, captures);
            break :shown try pg.showArm(body);
        };
        if (renewed) {
            try js.expression(then, try js.call(try js.name(try cx.runtime("armShown")), &.{ try js.name(u.state), try pg.num(1), body_shown[0], body_shown[1] }));
        } else try js.expression(then, try js.call(try js.name(try cx.runtime("keyShown")), &.{ try js.name(u.state), try pg.num(1), try js.name(key_name), body_shown[0], body_shown[1] }));
        // On `Nothing`: the fallback, or nothing, its values evaluated only
        // then, as a `For`'s are (`language.md` §11.18, amended 2026-11-24;
        // #459's rule for an arm).
        const otherwise = try js.block();
        const fb_shown: [2]m.Expr = if (u.arms[0]) |fb| try pg.fallbackShown(otherwise, u.node, fb) else .{ try js.literal(.null), try js.literal(.null) };
        if (renewed) {
            try js.expression(otherwise, try js.call(try js.name(try cx.runtime("armShown")), &.{ try js.name(u.state), try pg.num(0), fb_shown[0], fb_shown[1] }));
        } else try js.expression(otherwise, try js.call(try js.name(try cx.runtime("keyShown")), &.{ try js.name(u.state), try pg.num(0), try js.literal(.undefined), fb_shown[0], fb_shown[1] }));
        try js.@"if"(blk, try cx.isJust(try js.name(chosen)), then, otherwise);
        pg.leave(entered);
    }

    /// The fallback `fb` of `Show` or `For` `node`, its values evaluated
    /// into `blk` where `node` stands: its `make` and its `set` (§8.2, *A
    /// `Show`*; §9, amended 2026-11-24).
    fn fallbackShown(pg: *Page, blk: m.Block, node: m.Node.Index, fb: RegionUse.Arm) m.Error![2]m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        if (fb.text) {
            const t = try cx.fresh("text");
            try js.constant(blk, t, try cx.programShowFallbackText(blk, node));
            const template = try cx.fresh("template");
            try js.constant(pg.body, template, try pg.parsed(fb.plan));
            const make = try cx.fresh("make");
            try js.constant(pg.body, make, try pg.makeRow(fb.plan, template));
            const st = try js.block();
            const made = try cx.fresh("row");
            try js.expression(st, try js.call(try js.name(try cx.runtime("text")), &.{ try js.member(try js.name(made), "n"), try js.name(t) }));
            return .{ try js.name(make), try js.arrow(&.{made}, st) };
        }
        try cx.programNestedEnter(fb.root);
        defer cx.programInlineLeave();
        var values: std.ArrayList(m.Value.Index) = .empty;
        try pg.unitValues(fb.plan, &values);
        try pg.bindLets(blk, fb.root, values.items);
        try cx.rootValues(blk, fb.root, values.items);
        return pg.showArm(fb);
    }

    /// A `Show`'s arm `arm`, its values evaluated already: its template,
    /// parsed once at the mount, its `make` and its `set`.
    fn showArm(pg: *Page, arm: RegionUse.Arm) m.Error![2]m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        const template = try cx.fresh("template");
        try js.constant(pg.body, template, try pg.parsed(arm.plan));
        const make = try cx.fresh("make");
        try js.constant(pg.body, make, try pg.makeRow(arm.plan, template));
        const st = try js.block();
        const r = try cx.fresh("row");
        try pg.setRow(st, r, arm.plan, try pg.noPicks(arm.plan));
        return .{ try js.name(make), try js.arrow(&.{r}, st) };
    }

    /// `later` at a branch region's hole, or at the `view` for one that is
    /// the `view`'s body.
    fn regionLater(pg: *Page, n: m.Node.Index, what: []const u8) m.Error {
        if (n != .none) return later(pg.cx, n, what);
        const message = std.fmt.allocPrint(pg.a(),
            \\A limit of the compiler: `browser-inline` does not compile {s} yet
            \\(`docs/design/browser-inline.md` §8.2; §5, class 1). Write the `view` without it.
        , .{what}) catch return error.OutOfMemory;
        return pg.cx.programReport(.view, .not_implemented, message);
    }

    /// `limit` at a branch region's hole, or at the `view`.
    fn regionLimit(pg: *Page, n: m.Node.Index, what: []const u8) m.Error {
        if (n != .none) return limit(pg.cx, n, what);
        const message = std.fmt.allocPrint(pg.a(),
            \\A limit of the compiler: {s} (`docs/design/browser-inline.md` §8.7; §5, class 4). The
            \\program is valid: write the part this names another way.
        , .{what}) catch return error.OutOfMemory;
        return pg.cx.programReport(.view, .not_implemented, message);
    }

    /// An attribute or an event of element `n` (`target`): a constant one
    /// written into the markup, one `init` bakes too, any other a write; an
    /// event recorded for the mount to wire. Returns the value of a `value`
    /// attribute it wrote into the markup, as the program gives it.
    fn item(pg: *Page, n: m.Node.Index, target: ?u32, ctx: u32, foreign: bool, it: m.Item, index: u32, out: *std.ArrayList(u8)) m.Error!?[]const u8 {
        const tree = pg.tree;
        const cx = pg.cx;
        switch (it.kind) {
            .attribute => {},
            .event => {
                var captures: std.ArrayList(u32) = .empty;
                var kept: std.ArrayList([]const u32) = .empty;
                var groups: std.ArrayList(u32) = .empty;
                // A piece keeps no arguments for its handlers. A listener of
                // the constructor alone evaluates nothing at the event; one
                // whose message goes through the dispatcher enters the call
                // again (`pieceMake`), and is refused there when an argument
                // is not proved pure and total (`valuePureTotal`).
                var at: ?u32 = if (pg.piece) null else ctx;
                while (at) |c| : (at = pg.ctxs.items[c].parent) {
                    const call_ctx = pg.ctxs.items[c];
                    if (call_ctx.kind != .call) continue;
                    const call = tree.hole(call_ctx.node).call orelse continue;
                    const total = for (0..call.args.len) |i| {
                        if (!cx.valuePureTotal(call.args.at(@intCast(i)))) break false;
                    } else true;
                    const lets = try pg.handlerLets(ctx, it, c);
                    if (total and lets.len == 0) continue;
                    try captures.append(pg.a(), c);
                    try kept.append(pg.a(), lets);
                    try groups.append(pg.a(), call_ctx.group.?);
                }
                const ei: u32 = @intCast(pg.events.items.len);
                try pg.events.append(pg.a(), .{ .node = n, .target = target, .ctx = ctx, .item = it, .index = index, .captures = captures.items, .kept = kept.items });
                if (captures.items.len != 0) try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = try sorted(pg.a(), groups.items), .what = .{ .event = ei } });
                return null;
            },
            .escape => {},
            else => return later(cx, n, "this attribute"),
        }
        const name = tree.string(it.name);
        // An attribute of an SVG or MathML element whose prefix the parser
        // gives a namespace (`xlink:href`) is written in it, as the parser
        // puts a constant one (§8.2, amended 2026-12-10, *SVG and MathML*).
        const ns_uri: ?[]const u8 = if (foreign) attributeNamespace(name) else null;
        var stateful = false;
        var attribute_only = false;
        var property: ?[]const u8 = null;
        if (it.attribute != .none) {
            const f = tree.attributeFacts(it.attribute);
            // A `raw` attribute: one write of its own, the runtime's `rawHtml`,
            // after the elements are found; a constant reads nothing, so the
            // first pass alone writes it (§8.2, amended 2026-12-11, *raw
            // HTML*).
            if (f.raw) {
                if (cx.build.prerender != .none) return later(cx, n, "an attribute written as raw HTML, on a page that prerenders,");
                switch (it.value.kind) {
                    .constant => try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = &.{}, .what = .{ .prop = .{ .value = .{ .literal = it.value.constant }, .key = null, .attribute = name, .raw = true } } }),
                    .dynamic => {
                        const facts = try pg.known(n, cx.programHole(.{ .item = index }));
                        try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = try sorted(pg.a(), &.{facts.group}), .what = .{ .prop = .{ .value = .{ .value = it.value.dynamic.? }, .key = null, .attribute = name, .raw = true } } });
                    },
                    else => return later(cx, n, "this attribute's value"),
                }
                return null;
            }
            // A class or style list in place: each entry that changes a
            // write of its own, in the list's group (§8.2, *A class or
            // style list*, amended 2026-11-23).
            if ((f.classes and it.class == .class_list) or (f.styles and it.class == .style_list)) {
                const changing = try listEntries(pg, n, it, out);
                if (changing.len == 0) return null;
                if (it.class == .style_list and cx.build.prerender != .none) return later(cx, n, "a style list whose value changes, on a page that prerenders");
                const facts = try pg.known(n, cx.programHole(.{ .item = index }));
                const groups = try sorted(pg.a(), &.{facts.group});
                for (changing) |e| try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = groups, .what = .{ .entry = e } });
                return null;
            }
            attribute_only = (f.classes or f.styles) and it.class == .string;
            if ((f.classes or f.styles) and !attribute_only) return later(cx, n, "this class or style attribute");
            if (f.property) |prop| property = tree.string(prop);
            stateful = f.stateful;
        }
        // A URL (§10.5, amended 2026-11-05). A constant one, and one `init`
        // bakes, is checked here, by `safeUrl`'s rule (`backend.md` §15.3,
        // the `dom` lowering's table), and written into the markup — as
        // nothing for a script URL. Any other is a binding of the attribute
        // whose value is `safeUrl(value)`: one that changes, and a constant
        // or a baked one whose answer turns on a character outside ASCII,
        // which `\s` may match — the runtime decides it, as `browser`'s does.
        if (it.url) {
            // `setAttribute` gives no attribute a namespace (`xlink:href`).
            const plain = std.mem.indexOfScalar(u8, name, ':') == null or ns_uri != null or !foreign;
            switch (it.value.kind) {
                .constant => {
                    const c = it.value.constant;
                    switch (c.kind) {
                        .string => {
                            const text = tree.string(c.text);
                            if (scriptUrl(text)) |script| {
                                try writeValue(pg.a(), out, name, if (script) "" else text);
                                return null;
                            }
                            if (!plain) return later(cx, n, "a URL whose first characters are outside ASCII, in an attribute with a namespace prefix");
                            // It reads nothing: the first pass alone writes it.
                            try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = &.{}, .what = .{ .prop = .{ .value = .{ .text = text }, .key = null, .attribute = name, .attribute_only = true, .url = true, .namespace = ns_uri } } });
                            return null;
                        },
                        .number => {
                            try writeAttribute(pg.a(), out, name, c, tree);
                            return null;
                        },
                        else => return later(cx, n, "an attribute that holds a URL"),
                    }
                },
                .dynamic => {
                    if (it.class != .string) return later(cx, n, "an attribute that holds a URL, whose value changes and is not a `String`");
                    if (!plain) return later(cx, n, "an attribute with a namespace prefix that holds a URL and whose value changes");
                    const facts = try pg.known(n, cx.programHole(.{ .item = index }));
                    if (facts.bake) |b| if (scriptUrl(b)) |script| {
                        try writeValue(pg.a(), out, name, if (script) "" else b);
                        return null;
                    };
                    try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = try sorted(pg.a(), &.{facts.group}), .what = .{ .prop = .{ .value = .{ .value = it.value.dynamic.? }, .key = null, .attribute = name, .attribute_only = true, .url = true, .namespace = ns_uri } } });
                    return null;
                },
                else => return later(cx, n, "an attribute that holds a URL"),
            }
        }
        switch (it.value.kind) {
            .constant => {
                // A control's value in the markup would be its default, not
                // what it shows: a constant one is a write too, which reads
                // nothing — the first pass writes it, and the handlers of the
                // keys its element's events reach write it back (§8.3,
                // amended 2026-12-11).
                if (stateful) {
                    if (pg.piece) return later(cx, n, "a constant value of a control in another module's markup");
                    const c = it.value.constant;
                    const key: ?[]const u8 = if (property) |prop| (if (std.mem.eql(u8, prop, "value")) null else prop) else return later(cx, n, "a constant value of a control");
                    try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = &.{}, .what = .{ .prop = .{ .value = .{ .literal = c }, .key = key, .attribute = name, .boolean = it.class == .bool } }, .stateful = true });
                    return null;
                }
                try writeAttribute(pg.a(), out, name, it.value.constant, tree);
                const c = it.value.constant;
                return if (std.mem.eql(u8, name, "value") and c.kind == .string) tree.string(c.text) else null;
            },
            .dynamic => {},
            else => return later(cx, n, "this attribute's value"),
        }
        const v = it.value.dynamic.?;
        const facts = try pg.known(n, cx.programHole(.{ .item = index }));
        if (facts.bake) |b| if (!stateful and property == null) {
            try writeValue(pg.a(), out, name, b);
            return if (std.mem.eql(u8, name, "value")) b else null;
        };
        // A boolean attribute whose DOM property has its name, or a
        // property: written through it (§8.2).
        // A `Bool` attribute of an SVG or MathML element: the property of its
        // name that HTML's has, `hidden`, is no attribute there (§8.2, amended
        // 2026-12-10, *SVG and MathML*).
        if (foreign and it.class == .bool and property == null) return later(cx, n, "a `Bool` attribute whose value changes, on an element of the SVG or MathML namespace,");
        const key: ?[]const u8 = if (attribute_only) null else if (property) |prop|
            (if (std.mem.eql(u8, prop, "value")) null else prop)
        else if (it.class == .bool and isBoolProperty(name))
            name
        else if ((std.mem.indexOfScalar(u8, name, ':') == null or ns_uri != null or !foreign) and (it.class == .string or it.class == .int or it.class == .float)) {
            // No DOM property: the attribute itself, its value a string, as
            // a row writes it (§8.2, *A class or style list, … an attribute
            // that is not a property*, amended 2026-11-23).
            try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = try sorted(pg.a(), &.{facts.group}), .what = .{ .prop = .{ .value = .{ .value = v }, .key = null, .attribute = name, .attribute_only = true, .number = it.class != .string, .namespace = ns_uri } }, .stateful = stateful });
            return null;
        } else return later(cx, n, "an attribute that is not a DOM property and whose value changes");
        try pg.writes.append(pg.a(), .{ .target = target, .ctx = ctx, .groups = try sorted(pg.a(), &.{facts.group}), .what = .{ .prop = .{ .value = .{ .value = v }, .key = key, .attribute = name, .boolean = it.class == .bool, .attribute_only = attribute_only } }, .stateful = stateful });
        return null;
    }

    // ---- The mount ----------------------------------------------------

    /// The mount (`browser-inline.md` §3–§4, §8): the element found, `init`
    /// evaluated (a release build drops it when nothing reads it and it has
    /// no effect), the markup written once after the element's children,
    /// the elements found, the program's table made, the program's own
    /// binding entries made, each key's handler, each event wired, each
    /// root's factory called, the first pass, each subscription started,
    /// `init`'s command queued, and what undoes the mount registered.
    fn mount(pg: *Page, view_node: m.Node.Index) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        if (pg.top_nodes.len > 1 and !pg.multi_top) return later(cx, view_node, "a `view` of more than one top-level node");
        // A branch region at the mount node is the `view`'s only node
        // (§8.2, amended 2026-11-23).
        for (pg.regions.items) |u| if (u.at_mount and pg.top_nodes.len != 0 and !pg.multi_top) return later(cx, view_node, "a `view` of more than one top-level node");
        // The statements of a `view` with `let`s, one entry of their own
        // (§8.2, amended 2026-11-23); of one whose body is a branch too.
        if (pg.p.view_lets or pg.p.view_branch) {
            const groups = cx.programViewStatementGroups() orelse return limit(cx, view_node, "the write-set pass gave no read set for a statement of this `view`, and `browser-inline` runs a statement again when what it reads is written");
            if (groups.len != 0) pg.statements = try pg.a().dupe(u32, groups);
        }
        const element_ = pg.p.constructor >= 1;
        const keys = cx.programKeys();
        pg.handlers = try pg.a().alloc(?m.Name, keys.len);
        @memset(pg.handlers, null);

        // What the program's subscriptions and commands are, refused first.
        var subs: []const m.Program.Subscription = &.{};
        if (element_) {
            switch (cx.programSubscriptions()) {
                .set => |s| subs = s,
                // A set that depends on the model is made at run time and
                // diffed (§3, amended 2026-11-23): its messages go through
                // the dispatcher. An application's set holds its navigation
                // subscriptions too, which only the pass adds.
                .model => if (pg.p.constructor == 3) return cx.programReport(.call, .not_implemented,
                    \\A limit of the compiler: this application's subscriptions depend on its model, and
                    \\`browser-inline` does not compile such a set for `Tea.application` yet, whose set
                    \\also holds the page's navigation subscriptions (`docs/design/browser-inline.md` §3;
                    \\§5, class 1). Give `Tea.application` a set of subscriptions that does not read the model.
                ) else {
                    pg.live = try cx.fresh("live");
                },
                .no_key => |where| return cx.programReport(.call, .program_shape, try std.fmt.allocPrint(cx.arena,
                    \\The subscription at {s} hands its values to a tagger that does not give one of the
                    \\program's message constructors, and `browser-inline` calls the handler of that
                    \\constructor's key with each value directly, with no message made
                    \\(`docs/design/browser-inline.md` §3; §5, class 3). Tag the value with a constructor of
                    \\the message that takes it — `Pushed Value`, tagged with `Pushed` — and decide in
                    \\`update` what it means.
                , .{where})),
                .limit => |where| return cx.programReport(.call, .not_implemented, try std.fmt.allocPrint(cx.arena,
                    \\A limit of the compiler: the subscription at {s} tags its values with a message whose
                    \\handler the write-set pass decides only from the value itself — the constructor wraps
                    \\the value, or `update` matches on what the value holds — and `browser-inline` calls a
                    \\handler chosen when the program is built (`docs/design/browser-inline.md` §3; §5,
                    \\class 4). Tag the value with a constructor of the message that takes it as it is,
                    \\and match on what it holds in a helper that `update` calls.
                , .{where})),
                .tagger_effect => |where| return cx.programReport(.call, .not_implemented, try std.fmt.allocPrint(cx.arena,
                    \\A limit of the compiler: the subscription at {s} tags its values with a function that
                    \\the compiler does not prove total — it may have an effect, such as `Debug.log`, or
                    \\call code whose end is not proven — and `browser-inline` calls no tagger when it sends
                    \\a value to a key chosen when the program is built, which `Tea.application` needs
                    \\for its navigation subscriptions (`docs/design/browser-inline.md` §3, §10.3; §5,
                    \\class 4). Tag the value with a constructor of the message, and do the work in
                    \\`update`.
                , .{where})),
                else => return cx.programReport(.call, .not_implemented,
                    \\A limit of the compiler: the write-set pass could not read this program's
                    \\subscriptions as a list of `Sub.on` declarations with constant keys
                    \\(`docs/design/browser-inline.md` §3; §5, class 4). Write them with `Sub.on`,
                    \\`Sub.batch`, `Sub.map` and `Sub.none`, each key a constant.
                ),
            }
        }
        // A value that reaches its key as a message (§10.3) goes through the
        // dispatcher, as a command's messages do.
        var messages = false;
        for (subs) |s| {
            if (s.fields > 1) return cx.programReport(.call, .not_implemented, try std.fmt.allocPrint(cx.arena,
                \\A limit of the compiler: `browser-inline` does not compile the subscription at {s} yet:
                \\its message's constructor takes the value in more than one field
                \\(`docs/design/browser-inline.md` §5, class 1). Give the constructor one field for the
                \\value.
            , .{s.where}));
            if (s.message) {
                messages = true;
                continue;
            }
            if (s.handler >= keys.len) return cx.programReport(.call, .not_implemented, "A limit of the compiler: a subscription's key has no handler.");
            if (s.fields != 0 and keys[s.handler].fields != s.fields) return cx.programReport(.call, .not_implemented, try std.fmt.allocPrint(cx.arena,
                \\A limit of the compiler: `browser-inline` does not compile the subscription at {s} yet:
                \\its tagger supplies {d} constructor fields, but the selected handler expects {d}
                \\(`docs/design/browser-inline.md` §5, class 1). This field mapping is not supported yet.
            , .{ s.where, s.fields, keys[s.handler].fields }));
            _ = try pg.handler(s.handler);
        }
        // A command that runs sends messages of any key: every key is then
        // reached, through the dispatcher.
        var runs = (element_ and try pg.command(null)) or messages or pg.live != null;
        // A row's event hands its message to the dispatcher (§9, amended
        // 2026-11-23), whose name the rows' listeners are written with
        // before any handler is.
        if (pg.row_events) {
            runs = true;
            pg.dispatch = try cx.fresh("dispatch");
        }
        // `--fuzz` (§8.3, amended 2026-12-10; `browser-direct.md` §8.3, the
        // contract's item 3): the page fuzzer sends a message value of any
        // constructor, so the page has its dispatcher, which reaches every
        // key, whether or not an event or a command needs one.
        if (cx.build.fuzz) {
            runs = true;
            if (pg.dispatch == null) pg.dispatch = try cx.fresh("dispatch");
        }

        pg.body = try js.block();
        const body = pg.body;
        // `--fuzz`: the dispatcher handed to `Inline.fuzzMount` first thing,
        // before anything of the mount can throw, so the page fuzzer reaches
        // it as `globalThis.__beniFuzz.send(0, msg)`. Through an arrow: the
        // dispatcher is a `const` written further down the mount.
        if (cx.build.fuzz) {
            const msg = try cx.fresh("msg");
            const blk = try js.block();
            try js.expression(blk, try js.call(try js.name(pg.dispatch.?), &.{try js.name(msg)}));
            try js.expression(body, try js.call(try js.name(try cx.runtime("fuzzMount")), &.{try js.arrow(&.{msg}, blk)}));
        }
        const id = try cx.fresh("id");
        const at = try cx.fresh("root");
        // The element: the one a placement written at the call names, the
        // page's body for `main` itself, or the one the program value is
        // handed. A constant argument is one a release build folds into
        // `root`.
        const which = switch (pg.p.placed) {
            .at => |text_| try js.string(text_),
            .body => try js.literal(.undefined),
            else => try js.name(id),
        };
        try js.constant(body, at, try js.call(try js.name(try cx.runtime("root")), &.{which}));
        // The client of a prerendering build takes the prerendered page over
        // (`prerender.md` §6): its view is one element of its own, or the
        // prerender tree's render function refused it.
        pg.hydrating = cx.build.prerender == .client;
        if (pg.hydrating and pg.fors.items.len != 0) return later(cx, pg.fors.items[0].node, "a `For` in a prerendered page");
        if (pg.hydrating and (pg.top_nodes.len != 1 or pg.top_nodes[0].kind != .element or pg.top_nodes[0].ctx != 0))
            return later(cx, view_node, "a prerendered page of a `view` whose top-level node is not one element of its own; it does not prerender it");
        // A program of each page's value reads it from the page before
        // `init` (`prerender.md` §8.6): `[route, value]`, the value bound to
        // the lambda's parameter, which `init` reads.
        const data: ?m.Name = if (pg.p.data) blk: {
            const d = try cx.fresh("data");
            const schema = try cx.programDataSchema(body);
            try js.constant(body, d, try js.call(try js.name(try cx.runtime("pageData")), &.{ schema, try js.name(at) }));
            try cx.programDataBind(body, try js.index(try js.name(d), try js.number("1")));
            break :blk d;
        } else null;
        // An application's `init` is handed the page's address and key
        // (§10), read inside the mount's guard.
        // A hydrating one's is the route its page carries, never `location`
        // (`prerender.md` §7.3); one of a page's value, the route its value
        // came with (§8.6), whether the page is taken over or not.
        const init = if (pg.p.constructor == 3) blk: {
            // The `Url` the mount compares the page's address with after
            // the first render is one of its own, made apart from `init`'s:
            // `init` is handed a value it owns (`Lowering.hands_own`).
            const address = if (data) |d| a: {
                const u = try cx.fresh("url");
                try js.constant(body, u, try js.call(try js.name(try cx.runtime("routeUrl")), &.{ try js.string(cx.build.address), try js.index(try js.name(d), try js.number("0")) }));
                pg.route_url = u;
                break :a try js.call(try js.name(try cx.runtime("routeUrl")), &.{ try js.string(cx.build.address), try js.index(try js.name(d), try js.number("0")) });
            } else if (pg.hydrating) a: {
                const u = try cx.fresh("url");
                try js.constant(body, u, try js.call(try js.name(try cx.runtime("pageUrl")), &.{try js.string(cx.build.address)}));
                pg.route_url = u;
                break :a try js.call(try js.name(try cx.runtime("pageUrl")), &.{try js.string(cx.build.address)});
            } else try js.call(try js.name(try cx.runtime("address")), &.{});
            break :blk try cx.programStart(body, &.{
                address,
                try js.call(try js.name(try cx.runtime("navigationKey")), &.{}),
            });
        } else try cx.programInit(body);
        // The model, kept only when something reads it.
        pg.model = try cx.fresh("model");
        // A `view` computed at run time writes its title in its value's
        // entry (§8.2, amended 2026-12-10).
        const titled = pg.p.constructor >= 2 and !pg.value_view;
        const reads_model = pg.writes.items.len != 0 or pg.events.items.len != 0 or pg.pieces.items.len != 0 or subs.len != 0 or runs or titled or pg.statements != null;
        if (reads_model) {
            const first_model = if (element_) try js.member(init, "a") else init;
            // A root reaches the model through the program's cell when no
            // object of it is one every key keeps (§8.4, amended 2026-10-22):
            // the model is then held in the cell's one slot.
            if (cx.programModelCell()) {
                pg.cell = try cx.fresh("cell");
                try js.constant(body, pg.cell.?, try js.array(&.{first_model}));
            } else try js.let(body, pg.model, first_model);
        }
        // A document's title (§10): one function of the model, called after
        // the first pass and after each handler's write pass, which writes
        // the title when it differs from the page's.
        if (titled) {
            const blk = try js.block();
            const value = try cx.programField(blk, .title, try pg.modelRef());
            try js.expression(blk, try js.call(try js.name(try cx.runtime("title")), &.{value}));
            pg.retitle = try cx.fresh("retitle");
            try js.constant(body, pg.retitle.?, try js.arrow(&.{}, blk));
        }
        if (pg.hydrating) {
            cx.at(view_node);
            var html: std.ArrayList(u8) = .empty;
            try serialise(pg.a(), &html, pg.top_nodes, null, true);
            // A unit whose page has a capture script takes the input it
            // recorded, before `take` and before any listener is added
            // (`prerender.md` §6.5, amended 2026-10-29).
            if ((try pg.capturedKinds()).len != 0) {
                pg.taking = true;
                try js.expression(body, try js.call(try js.name(try cx.runtime("caught")), &.{try js.name(at)}));
            }
            try pg.take(at, html.items);
        } else if (pg.multi_top) {
            // A `view` of several top-level nodes (§8.2, amended 2026-12-10):
            // its string parsed into a fragment, which `mountAll` puts at the
            // mount node after the first pass.
            cx.at(view_node);
            var html: std.ArrayList(u8) = .empty;
            try serialise(pg.a(), &html, pg.top_nodes, null, true);
            pg.frag = try cx.fresh("fragment");
            try js.constant(body, pg.frag.?, if (cx.build.trusted_types) try js.call(try js.name(try cx.runtime("built")), &.{ try describe(cx, pg, pg.top_nodes, .html, null), try js.literal(.null) }) else try pg.upgraded(try js.call(try js.name(try cx.runtime("fragmentTemplate")), &.{ try pg.htmlValue(html.items), try js.literal(.false) })));
            pg.node = pg.frag;
        } else if (pg.top_nodes.len == 1) {
            cx.at(view_node);
            var html: std.ArrayList(u8) = .empty;
            // The whole string the parser reads: nothing is appended after
            // it, so the end of the input may close the last node's path.
            try serialise(pg.a(), &html, pg.top_nodes, null, true);
            // Under Trusted Types its nodes are built and appended (§8.2,
            // amended 2026-12-11).
            // The node is made apart from the page, and put at the mount node
            // once nothing of the mount can throw (below). The string is
            // parsed in an empty copy of the mount node, so the parser reads
            // it as it would there.
            pg.node = try cx.fresh("node");
            if (cx.build.trusted_types) {
                try js.constant(body, pg.node.?, try js.member(try js.call(try js.name(try cx.runtime("built")), &.{ try describe(cx, pg, pg.top_nodes, .html, null), try js.literal(.null) }), "firstChild"));
            } else {
                const box = try cx.fresh("box");
                try js.constant(body, box, try js.call(try js.member(try js.name(at), "cloneNode"), &.{}));
                try js.assign(body, try js.member(try js.name(box), "innerHTML"), try pg.htmlValue(html.items));
                try js.constant(body, pg.node.?, try pg.upgraded(try js.member(try js.name(box), "lastChild")));
            }
            const undo = try js.block();
            try js.expression(undo, try js.call(try js.member(try js.name(pg.node.?), "remove"), &.{}));
            try js.expression(body, try js.call(try js.name(try cx.runtime("own")), &.{try js.arrow(&.{}, undo)}));
        }
        pg.checkNumbering();
        // The runs of roots mounted through one table (§8.4, amended
        // 2026-10-24), and whether a piece is reached other than as a child
        // of its run's parent. The hydrating mount has none: a run reads
        // each root's table from the page, and a piece's table is cut from
        // the merged one (`prerender.md` §6.2).
        const root_runs = if (pg.hydrating) &.{} else try pg.rootRuns();
        const piece_placed = for (pg.pieces.items, 0..) |_, i| {
            const r = runOf(root_runs, @intCast(i)) orelse break true;
            switch (r.elements) {
                .children => |c| if (c.parent != null) break true,
                .places => break true,
            }
        } else false;
        // The elements code refers to, by place.
        const placed = piece_placed or for (pg.writes.items) |w| {
            if (w.target != null) break true;
        } else for (pg.events.items) |ev| {
            if (ev.target != null) break true;
        } else for (pg.fors.items) |f| {
            if (f.end != null) break true;
        } else for (pg.regions.items) |u| {
            if (u.end != null) break true;
        } else for (pg.values.items) |u| {
            if (u.end != null) break true;
        } else for (pg.texts.items) |x| {
            if (x.parent != null or x.anchor != null) break true;
        } else for (pg.markers.items) |x| {
            if (x.parent != null) break true;
        } else false;
        if (placed and !pg.hydrating) {
            // One element referred to is reached by its path from the top
            // node, which costs less than the list of all of them; more are
            // read from the list (§8.2).
            const only = if (pg.multi_top) null else pg.onlyTarget();
            const path = if (only) |t| try pathOf(pg.a(), pg.top_nodes[0].children, t) else null;
            if (path) |steps| {
                pg.elements = try cx.fresh("element");
                pg.single = true;
                var e: m.Expr = try js.name(pg.node.?);
                for (steps) |i| e = if (i == 0) try js.member(e, "firstChild") else try js.index(try js.member(e, "childNodes"), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{i})));
                try js.constant(body, pg.elements.?, e);
            } else {
                pg.elements = try cx.fresh("elements");
                try js.constant(body, pg.elements.?, try js.call(try js.member(try js.name(pg.node.?), "querySelectorAll"), &.{try js.string("*")}));
            }
        }
        // Each comment a `For`, a region or a `Show` stands before, found
        // by its place among its parent's children as the parser made them,
        // before any text below is made (§8.2, amended 2026-11-24).
        for (pg.markers.items) |*x| {
            x.name = try cx.fresh("marker");
            const parent = if (x.parent == null and pg.multi_top) try js.name(pg.frag.?) else try pg.ref(x.parent);
            try js.constant(body, x.name, try js.index(try js.member(parent, "childNodes"), try pg.num(x.index)));
        }
        // Each text of an element that mixes elements and text holes, made
        // in document order once the elements are found, before any `For`,
        // region or `Show` puts a node before the same element (§8.2,
        // amended 2026-11-24).
        for (pg.texts.items) |*x| {
            const parent = if (x.parent == null and pg.multi_top) try js.name(pg.frag.?) else try pg.ref(x.parent);
            const before = if (x.anchor_marker) |k| try js.name(pg.markers.items[k].name) else if (x.anchor) |t| try pg.ref(t) else try js.literal(.null);
            const made = try js.call(try js.name(try cx.runtime("rowText")), &.{ parent, before, try js.string(x.text) });
            if (!x.hole) {
                try js.expression(body, made);
                continue;
            }
            x.name = try cx.fresh("text");
            try js.constant(body, x.name, made);
        }
        // Each branch region's anchor and state, in document order, once
        // the elements are found (§8.2, amended 2026-11-23).
        // Each value hole's state is named now, for the binding functions
        // below, and made once the dispatcher is (§8.2, amended 2026-12-10).
        for (pg.values.items) |*u| u.state = try cx.fresh("value");
        for (pg.regions.items) |*u| {
            u.state = try cx.fresh("region");
            const alone = u.at_mount and !pg.multi_top;
            const parent = if (alone) try js.literal(.null) else try pg.ref(u.parent);
            const before = if (u.marker) |i| try js.name(pg.markers.items[i].name) else if (u.end) |t| try pg.ref(t) else try js.literal(.null);
            try js.constant(body, u.state, try js.call(try js.name(try cx.runtime("region")), &.{ parent, before, try js.literal(if (alone) .true else .false) }));
        }
        // Each `For`'s fallback, a region where its rows stand (§9, amended
        // 2026-11-24): never shown beside a row, so the two share a place.
        for (pg.fors.items) |*u| if (u.fallback != null) {
            u.fallback_state = try cx.fresh("fallback");
            const before = if (u.marker) |i| try js.name(pg.markers.items[i].name) else if (u.end) |t| try pg.ref(t) else try js.literal(.null);
            try js.constant(body, u.fallback_state, try js.call(try js.name(try cx.runtime("region")), &.{ try pg.ref(u.parent), before, try js.literal(.false) }));
        };

        // Each piece's elements, below its top element; a run's are found
        // as each of its roots is mounted.
        for (pg.pieces.items, 0..) |*u, i| {
            if (runOf(root_runs, @intCast(i)) != null) continue;
            u.elements = try cx.fresh("elements");
            if (pg.hydrating) {
                // The slice of the merged table below the root's top
                // element: its elements are a run of it (`prerender.md`
                // §6.2).
                const from = u.target + 2;
                try js.constant(body, u.elements, try js.call(try js.member(try js.name(pg.elements.?), "slice"), &.{
                    try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{from})),
                    try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{from + u.data.count})),
                }));
                continue;
            }
            try js.constant(body, u.elements, try js.call(try js.name(try cx.runtime("part")), &.{try pg.ref(u.target)}));
        }
        // Handler-bound arguments share the handler's lifetime. Release
        // them even when a host keeps a node after the program is stopped.
        // Register only after the element/part table constants above exist.
        const release_bindings = try js.block();
        var retains = false;
        for (pg.events.items) |ev| if (ev.captures.len != 0) {
            retains = true;
            try js.assign(release_bindings, try pg.eventBindingFor(ev), try js.literal(.undefined));
        };
        if (retains) try js.expression(body, try js.call(try js.name(try cx.runtime("own")), &.{try js.arrow(&.{}, release_bindings)}));

        // The program's table (§8.4, amended 2026-10-22): a row per root
        // that has buckets, each bucket made before any root fills one, so a
        // root may add to another's in either order.
        const rows = cx.programRows();
        pg.table = try cx.fresh("table");
        if (rows.len != 0) {
            const row_exprs = try pg.a().alloc(m.Expr, rows.len);
            for (rows, row_exprs) |n, *re| {
                const buckets = try pg.a().alloc(m.Expr, n);
                for (buckets) |*b| b.* = try js.array(&.{});
                re.* = try js.array(buckets);
            }
            try js.constant(body, pg.table.?, try js.array(row_exprs));
        }
        pg.row = cx.programRootRow(null);

        // The program's own binding entries, in document order.
        try pg.guardGroups();
        try pg.group();
        try pg.rowsLast();
        try pg.memos();
        try pg.letsOnce();
        try pg.argsOnce();
        pg.writing = true;
        for (pg.functions.items) |*f| try pg.writeEntry(body, f);
        pg.writing = false;
        // A `For` whose read set some key writes is in a bucket that key's
        // pass runs: an entry of no bucket runs at the first pass alone, and
        // its rows would never follow a write (§9, amended 2026-11-23).
        if (std.debug.runtime_safety) for (pg.functions.items) |*f| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (w.what != .rows) continue;
            var written = false;
            for (0..keys.len) |k| for (w.groups) |g| {
                if (cx.programCalls(@intCast(k), g)) written = true;
            };
            if (written) std.debug.assert((try pg.functionBuckets(f)).len != 0);
        };

        // Plan events before writing handlers: each key determines which
        // stateful controls its arm writes back. Each DOM listener carries
        // its own arm.
        var plans: std.ArrayList(Plan) = .empty;
        for (pg.events.items) |ev| try plans.append(pg.a(), try pg.plan(ev));
        // Per key, the buckets of a stateful control one of its events is
        // on: its handler runs them whatever it writes (§8.3).
        pg.controls = try pg.a().alloc(std.ArrayList(m.Program.BucketRef), keys.len);
        @memset(pg.controls, .empty);
        var stateful_at: std.AutoHashMapUnmanaged(?u32, std.ArrayList(m.Program.BucketRef)) = .empty;
        for (pg.functions.items) |*f| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (!w.stateful) continue;
            const slot = try stateful_at.getOrPut(pg.a(), w.target);
            if (!slot.found_existing) slot.value_ptr.* = .empty;
            try addRefs(pg.a(), slot.value_ptr, try pg.controlBuckets(w, f));
        };
        // A constant value of a control reads nothing, so no bucket holds
        // it: the handlers write it back themselves (§8.3, amended
        // 2026-12-11). Nor does one hold it beside a `type` that no key
        // writes, whose read set it shares (amended 2026-12-31).
        pg.constant_controls = try pg.a().alloc(std.ArrayList(u32), keys.len);
        @memset(pg.constant_controls, .empty);
        var constant_at: std.AutoHashMapUnmanaged(?u32, std.ArrayList(u32)) = .empty;
        for (pg.functions.items) |*f| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (!w.stateful or w.what != .prop or w.what.prop.value != .literal) continue;
            if ((try pg.functionBuckets(f)).len != 0) continue;
            const slot = try constant_at.getOrPut(pg.a(), w.target);
            if (!slot.found_existing) slot.value_ptr.* = .empty;
            try slot.value_ptr.append(pg.a(), wi);
        };
        // A control in a `For`'s row is written back by every key: its
        // event goes through the dispatcher, which may reach any (§8.3,
        // *Controlled inputs*; §9, amended 2026-11-23).
        for (pg.functions.items) |*f| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (w.what != .rows or !pg.fors.items[w.what.rows].plan.stateful) continue;
            const bs = try pg.functionBuckets(f);
            for (pg.controls) |*c| try addRefs(pg.a(), c, bs);
        };
        // So is a control in a branch region's arm, whose events go through
        // the dispatcher too (§8.2, amended 2026-11-23).
        for (pg.functions.items) |*f| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (w.what != .region) continue;
            const stateful = for (pg.regions.items[w.what.region].arms) |x| {
                if (x) |arm| if (arm.plan.stateful) break true;
            } else false;
            if (!stateful) continue;
            const bs = try pg.functionBuckets(f);
            for (pg.controls) |*c| try addRefs(pg.a(), c, bs);
        };
        // So is any control a block shows in a value hole, whose kind the
        // page cannot see (§8.2, amended 2026-12-10): by every message the
        // dispatcher hands, which a block's own events are, and by the key
        // of a listener of the page's own markup on an element around the
        // hole, which a click on the block's control reaches as it bubbles
        // (A3). A listener elsewhere on the page cannot edit that control.
        const value_buckets = try pg.a().alloc(std.ArrayList(m.Program.BucketRef), pg.values.items.len);
        @memset(value_buckets, .empty);
        for (pg.functions.items) |*f| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (w.what != .value) continue;
            const bs = try pg.functionBuckets(f);
            try addRefs(pg.a(), &pg.value_controls, bs);
            try addRefs(pg.a(), &value_buckets[w.what.value], bs);
        };
        // Each element's parent among the unit's, for "is the hole inside
        // the listener's element".
        const element_parent = try pg.a().alloc(?u32, pg.count);
        @memset(element_parent, null);
        parentsOf(pg.top_nodes, null, element_parent);
        // DOM sites get their arm at wiring. Only non-DOM consumers need
        // a named handler; all sites still contribute to key-wide controls.
        const refs = try pg.a().alloc(u32, keys.len);
        @memset(refs, 0);
        const named = try pg.a().alloc(bool, keys.len);
        @memset(named, false);
        for (subs) |s| if (!s.message) {
            refs[s.handler] += 1;
            named[s.handler] = true;
        };
        for (plans.items, 0..) |pl, i| {
            const fs = stateful_at.get(pg.events.items[i].target);
            const cs = constant_at.get(pg.events.items[i].target);
            const k = pl.key orelse {
                // Its message may be any key's, through the dispatcher: every
                // key is then reached, and each writes the control back
                // (§8.3, amended 2026-11-05).
                runs = true;
                if (fs) |s| for (pg.controls) |*c| try addRefs(pg.a(), c, s.items);
                if (cs) |s| for (pg.constant_controls) |*c| try addWrites(pg.a(), c, s.items);
                continue;
            };
            refs[k] += 1;
            if (fs) |s| try addRefs(pg.a(), &pg.controls[k], s.items);
            if (cs) |s| try addWrites(pg.a(), &pg.constant_controls[k], s.items);
            for (pg.values.items, value_buckets) |u, bs| {
                if (u.at_mount or !elementWithin(element_parent, u.parent, pg.events.items[i].target)) continue;
                try addRefs(pg.a(), &pg.controls[k], bs.items);
            }
        }
        // Each piece's handlers, by the key the constructor reaches through
        // the hole's maps.
        const piece_keys = try pg.a().alloc([]m.Context.PieceKey, pg.pieces.items.len);
        for (pg.pieces.items, piece_keys) |u, *ks| {
            ks.* = try pg.a().alloc(m.Context.PieceKey, u.data.handlers.len);
            for (u.data.handlers, ks.*) |h, *pk| {
                pk.* = cx.programPieceKey(u.node, h.ctor) orelse {
                    // A key the pass cut or could not split names its own
                    // cause before the maps are blamed.
                    for (keys) |key| if (key.star or key.cap != .none) try pg.refuseKey(key);
                    return limit(cx, u.node, "an event of this other module's markup sends a message whose key `browser-inline` cannot name through the `Html.map`s around the call, each of which must be a constructor of one field");
                };
                const k = pk.key;
                if (keys[k].fields != (if (pk.whole) 1 else h.fields)) return limit(cx, u.node, "an event of this other module's markup sends a message whose key's handler takes another number of fields");
                refs[k] += 1;
                try addRefs(pg.a(), &pg.controls[k], h.controls);
            }
            // A root that makes messages for the dispatcher (§8.4, amended
            // 2026-11-24): every key is then reached, and each writes back
            // the controls those events are on (§8.3, *Controlled inputs*).
            if (u.data.send) {
                runs = true;
                for (pg.controls) |*c| try addRefs(pg.a(), c, u.data.send_controls);
            }
        }
        for (refs, 0..) |r, k| if (r != 0 and element_) {
            if (try pg.command(@intCast(k))) runs = true;
        };
        if (runs) {
            // The dispatcher hands each handler its leaf's fields, however
            // deep the key (`programDispatch`).
            for (0..keys.len) |k| {
                refs[k] += 1;
                named[k] = true;
                if (element_) _ = try pg.command(@intCast(k));
            }
            if (pg.dispatch == null) pg.dispatch = try cx.fresh("dispatch");
        }

        // Each handler body writes the model, then its write pass runs the
        // buckets the key's writes reach, each entry once, then its command
        // is queued.
        const any = for (refs) |r| {
            if (r != 0) break true;
        } else false;
        const update = if (any) try cx.programUpdate(body) else null;
        const listeners = try pg.a().alloc(m.Expr, plans.items.len);
        // Initialized exactly for refs[k] != 0: every plan and piece key
        // contributes a reference before its body reads passes[k], as do
        // subscription and dispatcher consumers before a named body.
        const passes = try pg.a().alloc([]const m.Program.BucketRef, keys.len);
        for (keys, 0..) |key, k| {
            if (refs[k] == 0) continue;
            try pg.refuseKey(key);
            passes[k] = try pg.passOf(@intCast(k), key);
            if (!named[k]) continue;
            const params = try pg.a().alloc(m.Name, key.fields);
            for (params) |*x| x.* = try cx.fresh("value");
            const blk = try js.block();
            // A message through the dispatcher, a block's event's among
            // them, writes back what value holes show (§8.2, amended
            // 2026-12-10, A3).
            try pg.handlerBody(blk, @intCast(k), params, update, try pg.withValueControls(passes[k]));
            try js.constant(body, try pg.handler(@intCast(k)), try js.arrow(params, blk));
        }
        // Each local listener contains its arm, its fields bound to what
        // the event's message holds, even when another event has the key.
        for (plans.items, listeners) |pl, *l| {
            const k = pl.key orelse {
                // What `send` reads of the event: the message the handler
                // value makes, which the dispatcher then takes (§8.3, amended
                // 2026-11-05) — of what the event's extractor reads, when it
                // has one, read first.
                try js.@"return"(pl.blk, pl.message.?);
                l.* = if (pl.read) |rd| made: {
                    const e = try cx.fresh("event");
                    const outer = try js.block();
                    try js.constant(outer, pl.event.?, try js.call(rd, &.{try js.name(e)}));
                    try js.nested(outer, pl.blk);
                    break :made try js.arrow(&.{e}, outer);
                } else if (pl.event) |e| try js.arrow(&.{e}, pl.blk) else try js.arrow(&.{}, pl.blk);
                continue;
            };
            const params = try pg.a().alloc(m.Name, keys[k].fields);
            for (params) |*x| x.* = try cx.fresh("value");
            if (pl.args.len != params.len) return limit(cx, pl.node, "this event's message has another number of fields than its key's handler takes");
            for (params, pl.args) |x, arg| try js.constant(pl.blk, x, arg);
            try pg.handlerBody(pl.blk, k, params, update, passes[k]);
            l.* = if (pl.event) |e| try js.arrow(&.{e}, pl.blk) else try js.arrow(&.{}, pl.blk);
        }
        if (pg.dispatch) |d| {
            const msg = try cx.fresh("msg");
            const blk = try js.block();
            const all = try pg.a().alloc(m.Name, keys.len);
            for (all, 0..) |*x, k| x.* = try pg.handler(@intCast(k));
            try cx.programDispatch(blk, try js.name(msg), all);
            try js.constant(body, d, try js.arrow(&.{msg}, blk));
        }
        // Each hole whose value is markup: its state, made once the
        // dispatcher its blocks hand their events' messages to is (§8.2,
        // amended 2026-12-10).
        for (pg.values.items) |*u| {
            const alone = u.at_mount and !pg.multi_top;
            const parent = if (alone) try js.literal(.null) else try pg.ref(u.parent);
            const before = if (u.marker) |i| try js.name(pg.markers.items[i].name) else if (u.end) |t| try pg.ref(t) else try js.literal(.null);
            try js.constant(body, u.state, try js.call(try js.name(try cx.runtime("valueSlot")), &.{ parent, before, try js.literal(if (alone) .true else .false), try js.name(pg.dispatch.?) }));
        }

        // Each event wired. A listener with neither flag is the runtime's
        // `on`, the event's name left out for a click.
        // An event whose message goes through the dispatcher hands `send`
        // the dispatcher, and its listener as what `send` reads of the
        // event, while the event is dispatched (§8.3, amended 2026-11-05).
        for (plans.items, listeners, pg.events.items) |pl, f, evinfo| {
            const node = try pg.ref(pl.target);
            if (evinfo.captures.len == 0 and !pl.flags.prevent_default and !pl.flags.stop_propagation) {
                const call = if (pl.key == null)
                    try pg.onCall(node, try js.name(pg.dispatch.?), pl.kind, evinfo.ctx, f)
                else
                    try pg.onCall(node, f, pl.kind, evinfo.ctx, pl.read);
                try js.expression(body, call);
                continue;
            }
            const active = if (evinfo.captures.len != 0) try pg.eventBindingFor(evinfo) else try pg.armActivity(evinfo.ctx);
            // The guard retains one callback made during mount; dispatch
            // must not allocate a new handler closure.
            const listener = try cx.fresh("listener");
            try js.constant(body, listener, f);
            const ev = try cx.fresh("event");
            const dom = try js.block();
            try passDisabled(js, dom, try pg.ref(pl.target));
            if (pl.flags.prevent_default or pl.flags.stop_propagation) {
                const stopped = try js.block();
                try js.@"return"(stopped, null);
                try js.@"if"(dom, try js.call(try js.name(try cx.runtime("stopped")), &.{}), stopped, null);
            }
            if (active) |active_test| {
                const inactive = try js.block();
                try js.@"return"(inactive, null);
                try js.@"if"(dom, try js.unary(.not, active_test), inactive, null);
            }
            if (pl.flags.prevent_default) try js.expression(dom, try js.call(try js.member(try js.name(ev), "preventDefault"), &.{}));
            if (pl.flags.stop_propagation) try js.expression(dom, try js.call(try js.member(try js.name(ev), "stopPropagation"), &.{}));
            const send = try js.name(try cx.runtime("send"));
            const call = if (pl.key == null)
                try js.call(send, &.{ try js.name(pg.dispatch.?), try js.name(ev), try js.name(listener) })
            else if (pl.read) |rd|
                try js.call(send, &.{ try js.name(listener), try js.name(ev), rd })
            else
                try js.call(send, &.{ try js.name(listener), try js.name(ev) });
            try js.expression(dom, call);
            try js.expression(body, try pg.addListener(node, pl.kind orelse "click", try js.arrow(&.{ev}, dom)));
        }

        // Each piece's root factory (§8.4, amended 2026-10-22), in placement
        // order: its elements, what it holds of the model, the buckets it
        // fills, and a handler per constructor its events send.
        if (pg.pieces.items.len != 0) try cx.programViewEnter(body, try pg.modelRef());
        var next_run: usize = 0;
        for (pg.pieces.items, piece_keys, 0..) |u, ks, i| {
            // A run is mounted where its first root stands: one row per
            // root, `[factory, holder…]`, and one call of the runtime's
            // `roots`, which calls each factory in turn with the root's
            // elements, its holders, its own row and the table.
            if (next_run < root_runs.len and root_runs[next_run].start <= i) {
                const r = root_runs[next_run];
                if (i + 1 == r.start + r.len) next_run += 1;
                if (i != r.start) continue;
                const run_rows = try pg.a().alloc(m.Expr, r.len);
                const tops = try pg.a().alloc(m.Expr, r.len);
                for (run_rows, tops, pg.pieces.items[r.start..][0..r.len]) |*rr, *top, w| {
                    const hs = try cx.programRootArgs(body, w.node, pg.model, pg.cell);
                    std.debug.assert(hs.len == w.data.arity);
                    const row_items = try pg.a().alloc(m.Expr, 1 + hs.len);
                    row_items[0] = try js.name(try cx.programPieceName(w.node, w.data.root.?));
                    @memcpy(row_items[1..], hs);
                    rr.* = try js.array(row_items);
                    if (r.elements == .places) top.* = try pg.ref(w.target);
                }
                const elements, const from = switch (r.elements) {
                    .children => |c| .{ try js.member(try pg.ref(c.parent), "children"), c.from },
                    .places => .{ try js.array(tops), 0 },
                };
                try js.expression(body, try js.call(try js.name(try cx.runtime("roots")), &.{
                    try js.array(run_rows),
                    elements,
                    try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{from})),
                    try js.name(pg.table.?),
                    try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{r.row})),
                }));
                continue;
            }
            const factory = u.data.root orelse continue;
            const blk = body;
            const holders = try cx.programRootArgs(blk, u.node, pg.model, pg.cell);
            std.debug.assert(holders.len == u.data.arity);
            var args: std.ArrayList(m.Expr) = .empty;
            try args.append(pg.a(), try js.name(u.elements));
            try args.appendSlice(pg.a(), holders);
            const row = cx.programRootRow(u.node);
            // The owner filled its own row only when the plan gave it one,
            // and a table only when the program has one.
            std.debug.assert(!u.data.own_row or row != null);
            std.debug.assert(!(u.data.own_row or u.data.table) or rows.len != 0);
            if (u.data.own_row) try args.append(pg.a(), try js.index(try js.name(pg.table.?), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{row.?}))));
            if (u.data.table) try args.append(pg.a(), try js.name(pg.table.?));
            for (ks, u.data.handlers) |pk, h| {
                // Each handler its own body. A whole-message leaf receives the
                // message its constructor's fields make.
                const hblk = try js.block();
                const fields = try pg.a().alloc(m.Name, h.fields);
                const field_exprs = try pg.a().alloc(m.Expr, h.fields);
                for (fields, field_exprs) |*f, *fe| {
                    f.* = try cx.fresh("value");
                    fe.* = try js.name(f.*);
                }
                const params = if (pk.whole) p: {
                    const value = try cx.fresh("value");
                    try js.constant(hblk, value, try cx.programPieceMessage(u.node, h.ctor, pk.key, field_exprs));
                    break :p try pg.a().dupe(m.Name, &.{value});
                } else fields;
                try pg.handlerBody(hblk, pk.key, params, update, passes[pk.key]);
                try args.append(pg.a(), try js.arrow(fields, hblk));
            }
            // `send`: the dispatcher, handed the root's message under the
            // constructors of the maps around its call (§8.4, amended
            // 2026-11-24). When the hook gives the message back as it is —
            // no map is around the call, or none of them adds anything to
            // the value at run time — `send` is the dispatcher itself.
            if (u.data.send) {
                const dispatch = try js.name(pg.dispatch.?);
                const msg = try cx.fresh("msg");
                const inner = try js.name(msg);
                const wrapped = (try cx.programPieceWrap(u.node, inner)) orelse return limit(cx, u.node, "an event of this other module's markup makes its message when it fires, and `browser-inline` puts that message under the `Html.map`s around the call, each of which must be a constructor of one field");
                if (wrapped == inner) {
                    try args.append(pg.a(), dispatch);
                } else {
                    const sblk = try js.block();
                    try js.expression(sblk, try js.call(dispatch, &.{wrapped}));
                    try args.append(pg.a(), try js.arrow(&.{msg}, sblk));
                }
            }
            try js.expression(blk, try js.call(try js.name(try cx.programPieceName(u.node, factory)), args.items));
        }
        if (pg.pieces.items.len != 0) cx.programViewLeave();
        // Every root has made its entries: the first pass, before
        // `init`'s command is queued and the subscriptions start.
        if (pg.functions.items.len != 0 or pg.pieces.items.len != 0) try js.expression(body, try js.call(try js.name(try cx.runtime("first")), &.{}));
        if (pg.retitle) |r| try js.expression(body, try js.call(try js.name(r), &.{}));
        // The view put at the mount node, whole: a throw of anything above
        // is a defect that leaves the page without it (§8.2, amended
        // 2026-12-31, #2676).
        if (pg.multi_top) {
            try js.expression(body, try js.call(try js.name(try cx.runtime("mountAll")), &.{ try js.name(at), try js.name(pg.frag.?) }));
        } else if (!pg.hydrating) {
            if (pg.node) |n| try js.expression(body, try js.call(try js.member(try js.name(at), "append"), &.{try js.name(n)}));
            for (pg.regions.items) |u| if (u.at_mount) try js.expression(body, try js.call(try js.name(try cx.runtime("mountHeld")), &.{ try js.name(at), try js.name(u.state) }));
            for (pg.values.items) |u| if (u.at_mount) try js.expression(body, try js.call(try js.name(try cx.runtime("mountHeld")), &.{ try js.name(at), try js.name(u.state) }));
        }
        // `init`'s command, after the mount's writes and before the
        // subscriptions start: a dispatch spawns its command's fibers
        // before those of the keys its set starts (§4, amended
        // 2026-12-27).
        if (element_ and (cx.programCommand(null) == .runs or cx.programCommand(null) == .suspends)) {
            try js.expression(body, try js.call(try js.name(try cx.runtime("commands")), &.{ try js.member(init, "b"), try js.name(pg.dispatch.?) }));
        }

        // Each subscription started: the first declaration of each key
        // starts it, and each value goes through every declaration of that
        // key in order, each a dispatch of its own.
        // A program with scoped subscriptions but no commands needs no
        // whole-message dispatcher. Give its task root a private identity
        // instead of reaching a dispatcher that the plan never created.
        var work_owner: ?m.Expr = null;
        for (subs) |s| if (s.waits) {
            if (pg.dispatch) |dispatch| {
                work_owner = try js.name(dispatch);
            } else {
                const owner = try cx.fresh("workOwner");
                try js.constant(body, owner, try js.object(&.{}));
                work_owner = try js.name(owner);
            }
            break;
        };
        for (subs, 0..) |s, i| {
            if (s.first != i) continue;
            const v = try cx.fresh("v");
            const sends = try js.block();
            var declarations: usize = 0;
            for (subs) |t| {
                if (t.first == i) declarations += 1;
            }
            for (subs, 0..) |t, j| {
                if (t.first != i) continue;
                // A message with no payload passes none: `send`'s argument is
                // `undefined` either way.
                // A value that reaches its key as a message is the message,
                // sent to the dispatcher (§10.3).
                const call = if (t.message)
                    try js.call(try js.name(try cx.runtime("send")), &.{ try js.name(pg.dispatch.?), try cx.programSubscriptionMessage(@intCast(j), try js.name(v)) })
                else if (t.whole)
                    // A key whose handler takes the message itself — no step,
                    // or a default step last — is handed the message the
                    // tagger makes of the value, not the value (§3, amended
                    // 2026-11-09, #2258).
                    try js.call(try js.name(try cx.runtime("send")), &.{ try js.name(try pg.handler(t.handler)), try cx.programSubscriptionMessage(@intCast(j), try js.name(v)) })
                else blk: {
                    const handler_ = try js.name(try pg.handler(t.handler));
                    break :blk try js.call(try js.name(try cx.runtime("send")), if (t.fields == 0) &.{handler_} else &.{ handler_, try js.name(v) });
                };
                // One declaration's send is the runtime's `send` itself, whose
                // result is `undefined` and which no start reads (§3, amended
                // 2026-10-24).
                if (declarations == 1) try js.@"return"(sends, call) else try js.expression(sends, call);
            }
            const send = try js.arrow(if (s.fields == 0) &.{} else &.{v}, sends);
            // What the start returns, the remover, is owned where it is made.
            const install = if (s.entry or s.waits) try js.block() else body;
            const start = try cx.programSubscriptionStart(install, @intCast(i), send);
            const registered = if (s.waits) blk: {
                try js.@"return"(install, start);
                break :blk try js.call(try js.name(try cx.runtime("startWork")), &.{ work_owner.?, try js.arrow(&.{}, install) });
            } else if (s.entry) blk: {
                try js.@"return"(install, start);
                break :blk try js.call(try js.name(try cx.runtime("subscribe")), &.{try js.arrow(&.{}, install)});
            } else start;
            try js.expression(body, try js.call(try js.name(try cx.runtime("own")), &.{registered}));
        }
        // A set that depends on the model: the program's live
        // subscriptions, made the mount's set (§3, amended 2026-11-23).
        if (pg.live) |live| {
            try js.constant(body, live, try js.call(try js.name(try cx.runtime("liveSet")), &.{try js.name(pg.dispatch.?)}));
            try pg.settle(body);
        }
        // A hydrating application's own address, once `onUrlChange` listens:
        // sent when it is not the route `init` was handed (`prerender.md`
        // §7.3).
        if (pg.route_url) |u| try js.expression(body, try js.call(try js.name(try cx.runtime("arrived")), &.{try js.name(u)}));
        // The input made before the takeover, handed to its listeners last
        // (`prerender.md` §6.5, amended 2026-10-29).
        if (pg.taking) try js.expression(body, try js.call(try js.name(try cx.runtime("deliver")), &.{
            try js.index(try js.name(pg.elements.?), try js.number("0")),
        }));
        return js.arrow(&.{id}, body);
    }

    // ---- Hydration (`prerender.md` §6) ----------------------------------

    /// The hydrating mount's table (`prerender.md` §6.1–§6.4): the
    /// runtime's `take` given the mount element, the unit's string, each
    /// eager arm as three numbers — its element's index in the table, how
    /// many elements it holds, its parent's index — and the tag of each
    /// element of the table, space-separated, which the mount checks the
    /// page against in every build: the table is by index, so an element no
    /// code refers to, taken out or put in, moves those that code refers to
    /// (§6.4, amended 2026-10-29, #1186).
    fn take(pg: *Page, at: m.Name, html: []const u8) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        var layout: Layout = .{ .a = pg.a() };
        try layout.unit(pg, pg.top_nodes[0]);
        const arms = try pg.a().alloc(m.Expr, 3 * layout.arms.items.len);
        for (layout.arms.items, 0..) |r, k| for ([_]u32{ r.at, r.len, r.parent }, 0..) |x, j| {
            arms[3 * k + j] = try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{x}));
        };
        var tags: std.ArrayList(u8) = .empty;
        for (layout.names.items, 0..) |name, i| {
            if (i != 0) try tags.append(pg.a(), ' ');
            try tags.appendSlice(pg.a(), name);
        }
        pg.elements = try cx.fresh("elements");
        // Under Trusted Types the unit is built where `take` parses its
        // string (§8.2, amended 2026-12-11).
        const tt = cx.build.trusted_types;
        try js.constant(pg.body, pg.elements.?, try js.call(try js.name(try cx.runtime(if (tt) "takeBuilt" else "take")), &.{
            try js.name(at),
            if (tt) try describe(cx, pg, pg.top_nodes, .html, null) else try pg.htmlValue(html),
            try js.array(arms),
            try js.string(tags.items),
        }));
    }

    // ---- The string form (`prerender.md` §4) ---------------------------

    /// The program's render function, in the prerender tree in the mount's
    /// place (`prerender.md` §4.1): given the route, it evaluates `init` and
    /// gives the unit's HTML — the static string with each hole's value in
    /// its place, the arms `init`'s model hides left out.
    fn render(pg: *Page, view_node: m.Node.Index) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        if (pg.top_nodes.len > 1) return later(cx, view_node, "a `view` of more than one top-level node");
        if (pg.top_nodes.len == 0 or pg.top_nodes[0].kind != .element or pg.top_nodes[0].ctx != 0)
            return later(cx, view_node, "a prerendered page of a `view` whose top-level node is not one element of its own; it does not prerender it");
        if (pg.fors.items.len != 0) return later(cx, pg.fors.items[0].node, "a `For` in a prerendered page");
        const body = try js.block();
        const route = try cx.fresh("route");
        // A program of each page's value renders from the value its schema
        // decodes from the page's text (`prerender.md` §8.5 item 5), or gives
        // the issues, `{ issues }`, and renders nothing.
        const text: ?m.Name = if (pg.p.data) blk: {
            const t = try cx.fresh("text");
            const d = try cx.fresh("data");
            const schema = try cx.programDataSchema(body);
            try js.constant(body, d, try js.call(try js.name(try cx.runtime("decoded")), &.{ schema, try js.name(t) }));
            const failed = try js.block();
            try js.@"return"(failed, try js.name(d));
            try js.@"if"(body, try js.member(try js.name(d), "issues"), failed, null);
            try cx.programDataBind(body, try js.member(try js.name(d), "value"));
            break :blk t;
        } else null;
        // An application's `init` is handed its route's `Url`, made from the
        // project's origin and base (`prerender.md` §7.3), and the key.
        const init = if (pg.p.constructor == 3)
            try cx.programStart(body, &.{
                try js.call(try js.name(try cx.runtime("routeUrl")), &.{ try js.string(cx.build.address), try js.name(route) }),
                try js.call(try js.name(try cx.runtime("navigationKey")), &.{}),
            })
        else
            try cx.programInit(body);
        const first_model = if (pg.p.constructor >= 1) try js.member(init, "a") else init;
        pg.model = try cx.fresh("model");
        if (cx.programModelCell()) {
            pg.cell = try cx.fresh("cell");
            try js.constant(body, pg.cell.?, try js.array(&.{first_model}));
        } else try js.let(body, pg.model, first_model);
        // A document's page has its title too (`prerender.md` §7.5), and the
        // render function gives `[html, title]`.
        const title: ?m.Name = if (pg.p.constructor >= 2) try cx.fresh("title") else null;
        if (title) |t| try js.constant(body, t, try cx.programField(body, .title, try pg.modelRef()));
        try cx.programViewEnter(body, try pg.modelRef());
        var r: Render = .{ .pg = pg, .out = try cx.fresh("html"), .route = route };
        try r.unit(body, title);
        cx.programViewLeave();
        if (text) |t| return js.arrow(&.{ route, t }, body);
        return js.arrow(&.{route}, body);
    }

    /// An `update` computed when the page runs has no arm to write (§8.7,
    /// class 3); reported before any command of it, which the pass cannot
    /// read either.
    fn refuseComputed(pg: *Page) m.Error!void {
        return pg.cx.programReport(.update, .program_shape,
            \\This program's `update` is a value computed when the page runs, so `browser-inline`
            \\cannot write each message's arm into the handler of its key: a handler is the arm itself,
            \\with no message made (`docs/design/browser-inline.md` §8.7; §5, class 3). Name a function
            \\of the program's modules as `update`, or write a lambda whose body chooses the arm.
        );
    }

    /// What a key's handler is refused by (§8.7): an `update` computed when
    /// the page runs has no arm to write (class 3); a `*` key, by its kind
    /// (§5, the owner, 2026-10-17) — lost precision is a limit of the
    /// compiler (class 4), an inferred whole write of a record of several
    /// fields the language rule (class 3), and a model of one value is
    /// written exactly and accepted, every binding called.
    fn refuseKey(pg: *Page, key: m.Program.Key) m.Error!void {
        const cx = pg.cx;
        if (pg.p.update == .computed) return pg.refuseComputed();
        // A key the depth limit or the rounds of a recursive function cut
        // (`Program.Key.cap`): what it writes below the cut is not known
        // (§8.7, class 4) until the pass folds paths precisely (#286).
        if (!key.star and (key.cap == .depth or key.cap == .rounds)) {
            const spelled_ = if (key.spelled.len != 0) key.spelled else key.name;
            const where = if (key.cap == .depth) "at its depth limit, 8 steps below the model" else "where a recursive function needs more than the pass's 4 rounds";
            const fix = if (key.cap == .depth) "nest the model less deeply to build it" else "make the function recurse over a smaller structure to build it";
            return cx.programReport(.update, .not_implemented, try std.fmt.allocPrint(cx.arena,
                \\A limit of the compiler: the write-set pass cut what key `{s}` writes {s}, so it cannot
                \\say which bindings those writes reach (`docs/design/browser-inline.md` §8.7; §5, class 4).
                \\The program is valid: {s}.
            , .{ spelled_, where, fix }));
        }
        if (!key.star) return;
        // The key as the program spells it: `Run`. A key of no steps whose
        // message type the pass does not know (an `update` with no
        // annotation) is the program's one key, never `(any)`.
        const spelled = if (key.spelled.len != 0) key.spelled else key.name;
        const name = if (std.mem.eql(u8, spelled, "(any)"))
            "every message of the program"
        else
            try std.fmt.allocPrint(cx.arena, "key `{s}`", .{spelled});
        switch (key.star_kind) {
            // It opens the sentence: `Key …`, `Every message …`.
            .whole_record => return cx.programReport(.update, .program_shape, try std.fmt.allocPrint(cx.arena,
                \\{s} writes the whole model, a record of several fields, in one value, which hides
                \\which of its fields changed, so no binding of the page can be chosen for it:
                \\`browser-inline` writes only the bindings a key's writes reach, and never checks the
                \\whole page again (`docs/design/browser-inline.md` §8.7; §5, class 3). Write the fields
                \\the arm changes, as a record update of the model — `{{ model | field = … }}` — or, for
                \\a replacement of the whole model, a declared `replace` once the language has one.
            , .{try capital(cx.arena, name)})),
            .precision => {
                const lost = key.lost orelse return cx.programReport(.update, .not_implemented, try std.fmt.allocPrint(cx.arena,
                    \\A limit of the compiler: the write-set pass lost track of what {s} writes{s}, and
                    \\says it writes the whole model, so it cannot tell which of the model's fields change
                    \\(`docs/design/browser-inline.md` §8.7; §5, class 4). Write each change in `update`
                    \\itself, a message per change, each writing its fields.
                , .{ name, capOf(key.cap) }));
                const what = if (lost.text.len != 0) try std.fmt.allocPrint(cx.arena, "`{s}`", .{lost.text}) else try std.fmt.allocPrint(cx.arena, "the expression at {s}", .{lost.where});
                // A `foreign` value's result: no analysis can see into it,
                // so the write hides which fields changed for good — the
                // language rule of an inferred whole write, class 3 (§8.7,
                // amended 2026-12-11).
                if (lost.kind == .foreign and key.cap == .none) return cx.programReportAt(lost.site, .program_shape, try std.fmt.allocPrint(cx.arena,
                    \\{s} writes the whole model, a record of several fields, with {s}, the result of
                    \\a `foreign` function, which no analysis of the compiler sees into, so no binding of the
                    \\page can be chosen for it: `browser-inline` writes only the bindings a key's writes
                    \\reach, and never checks the whole page again (`docs/design/browser-inline.md` §8.7; §5,
                    \\class 3). Write the fields the arm changes, as a record update of the model —
                    \\`{{ model | field = … }}` — each from a call that takes that field.
                , .{ try capital(cx.arena, name), what }));
                // The function called, as the text spells it: its first word.
                const callee = lost.text[0 .. std.mem.indexOfAny(u8, lost.text, " (") orelse lost.text.len];
                const why = switch (lost.kind) {
                    .parameter => try std.fmt.allocPrint(cx.arena, "a call of `{s}`, a function-valued parameter, which the compiler cannot see through", .{callee}),
                    .local => try std.fmt.allocPrint(cx.arena, "a call of `{s}`, a function a pattern or a `let` binds, which the compiler knows only as a value", .{callee}),
                    .record => "a record of a type the compiler cannot read",
                    else => "a call whose result the compiler cannot see into",
                };
                if (key.cap != .none) return cx.programReportAt(lost.site, .not_implemented, try std.fmt.allocPrint(cx.arena,
                    \\A limit of the compiler: the write-set pass stopped following what {s} writes at
                    \\{s}{s}, so it cannot tell which of the model's fields change
                    \\(`docs/design/browser-inline.md` §8.7; §5, class 4). Write the arm with less nesting.
                , .{ name, what, capOf(key.cap) }));
                const more = if (lost.more == 0) "" else try std.fmt.allocPrint(cx.arena, " (and {d} more place{s})", .{ lost.more, if (lost.more == 1) "" else "s" });
                return cx.programReportAt(lost.site, .not_implemented, try std.fmt.allocPrint(cx.arena,
                    \\A limit of the compiler: {s} writes the whole model with {s}{s}, {s}, so the
                    \\compiler cannot tell which of the model's fields change (`docs/design/browser-inline.md`
                    \\§8.7; §5, class 4). Write each change in `update` itself — a message per change, each
                    \\writing its fields — and the bindings it reaches follow.
                , .{ name, what, more, why }));
            },
            // A model of one value: its one write is the model, exactly.
            .single_value => {},
            // A key the write-set pass never made: the program is one it did
            // not analyse. Never passed on, so no handler is written without
            // its pass (`browser-inline.md` §8.3, amended 2026-10-19).
            .none, _ => return cx.programReport(.update, .not_implemented,
                \\A limit of the compiler: the write-set pass did not analyse this program, so
                \\`browser-inline` cannot say which bindings a message reaches
                \\(`docs/design/browser-inline.md` §8.3; §5, class 4). The program is valid; this is a
                \\defect of the compiler. Report it with the program.
            ),
        }
    }

    /// The cap of the write-set pass that cut a key's writes, in words, for
    /// a diagnostic: empty when none did.
    fn capOf(cap: m.Program.Key.Cap) []const u8 {
        return switch (cap) {
            .depth => " past the write-set pass's depth limit of 8 steps below the model",
            .alternatives => " past the write-set pass's limit of 16 alternatives",
            .instantiation => " where calls of functions nest past the write-set pass's limit of 8",
            .rounds => " where a recursive function needs more rounds than the write-set pass's 4",
            .size => " past the write-set pass's term size limit",
            .work => " past the write-set pass's work limit",
            .leaves => " past the write-set pass's 256 message keys",
            else => "",
        };
    }

    /// Key `k`'s handler's name, made the first time it is asked for.
    fn handler(pg: *Page, k: u32) m.Error!m.Name {
        if (pg.handlers[k]) |h| return h;
        const keys = pg.cx.programKeys();
        const h = try pg.cx.fresh(try std.fmt.allocPrint(pg.a(), "on{s}", .{handlerHint(keys[k].name)}));
        pg.handlers[k] = h;
        return h;
    }

    /// Whether key `key`'s command — or `init`'s, for null — runs; one that
    /// may suspend also runs; one the pass could not read is refused.
    fn command(pg: *Page, key: ?u32) m.Error!bool {
        const cx = pg.cx;
        // An `update` computed when the page runs gives the pass no command to
        // read: its class-3 refusal names the cause (§8.7).
        if (pg.p.update == .computed) try pg.refuseComputed();
        switch (cx.programCommand(key)) {
            .none => return false,
            .runs, .suspends => return true,
            else => return cx.programReport(if (key == null) .init else .update, .not_implemented,
                \\A limit of the compiler: the write-set pass could not read this command as
                \\`Cmd.none`, `Cmd.batch`, `Cmd.perform`, `Cmd.afterRender`, `Cmd.keyed`,
                \\`Cmd.cancel`, `Cmd.cancelAll` or `Cmd.map` (`docs/design/browser-inline.md` §4;
                \\§5, class 4). Write the command where `update` returns it, with those.
            ),
        }
    }

    /// The runs of two roots or more mounted through one table (§8.4,
    /// amended 2026-10-24): pieces next to each other in placement order,
    /// each with a factory that takes no handler and no `send` and fills its
    /// own row, the rows next to each other in the same order. Any other
    /// root is called as it is.
    fn rootRuns(pg: *Page) m.Error![]const Run {
        const pieces = pg.pieces.items;
        if (pieces.len < 2) return &.{};
        const places = try pg.a().alloc(?Place, pieces.len);
        @memset(places, null);
        var count: u32 = 0;
        const top = pg.top_nodes[0];
        if (pg.multi_top or top.kind != .element or !placesOf(top.children, null, &count, pieces, places)) @memset(places, null);
        var runs: std.ArrayList(Run) = .empty;
        var i: u32 = 0;
        while (i < pieces.len) {
            const row = pg.runRow(i) orelse {
                i += 1;
                continue;
            };
            var len: u32 = 1;
            while (i + len < pieces.len) : (len += 1) {
                const next = pg.runRow(i + len) orelse break;
                if (next != row + len) break;
            }
            if (len >= 2) {
                // The roots' top elements are element children of one
                // element, next to each other in order, or each is read by
                // its place.
                const first = places[i];
                const children = first != null and for (0..len) |k| {
                    const p = places[i + k] orelse break false;
                    if (p.parent != first.?.parent or p.at != first.?.at + k) break false;
                } else true;
                try runs.append(pg.a(), .{
                    .start = i,
                    .len = len,
                    .row = row,
                    .elements = if (children) .{ .children = .{ .parent = first.?.parent, .from = first.?.at } } else .places,
                });
            }
            i += len;
        }
        return runs.items;
    }

    /// Piece `i`'s own row, when its root can be one of a run's.
    fn runRow(pg: *Page, i: u32) ?u32 {
        const u = pg.pieces.items[i];
        if (u.data.root == null or !u.data.own_row or u.data.handlers.len != 0 or u.data.send) return null;
        return pg.cx.programRootRow(u.node);
    }

    /// The one rule of which nodes count (§8.2): the place the walk gives
    /// each element is its index in what the mount finds with
    /// `querySelectorAll("*")` — the top element's descendants on a page
    /// of one element of its own, whose own place is null; every element of
    /// the top level and below on a unit at the mount node (`multi_top`);
    /// none on a page of one text — and every place code refers to is one
    /// of them. A safe build checks
    /// it: a place off by one reads another element, or none (#3248).
    fn checkNumbering(pg: *const Page) void {
        if (!std.debug.runtime_safety) return;
        var count: u32 = 0;
        const ok = if (pg.multi_top)
            numbered(pg.top_nodes, &count, pg.pieces.items)
        else if (pg.top_nodes.len == 0 or (pg.top_nodes.len == 1 and pg.top_nodes[0].kind == .text))
            true
        else
            pg.top_nodes.len == 1 and pg.top_nodes[0].kind == .element and pg.top_nodes[0].target == null and numbered(pg.top_nodes[0].children, &count, pg.pieces.items);
        std.debug.assert(ok and count == pg.count);
        for (pg.writes.items) |w| if (w.target) |t| std.debug.assert(t < pg.count);
        for (pg.events.items) |ev| if (ev.target) |t| std.debug.assert(t < pg.count);
        for (pg.fors.items) |f| for ([_]?u32{ f.parent, f.end }) |at| if (at) |t| std.debug.assert(t < pg.count);
        for (pg.regions.items) |u| for ([_]?u32{ u.parent, u.end }) |at| if (at) |t| std.debug.assert(t < pg.count);
        for (pg.values.items) |u| for ([_]?u32{ u.parent, u.end }) |at| if (at) |t| std.debug.assert(t < pg.count);
        for (pg.texts.items) |x| for ([_]?u32{ x.parent, x.anchor }) |at| if (at) |t| std.debug.assert(t < pg.count);
        for (pg.markers.items) |x| if (x.parent) |t| std.debug.assert(t < pg.count);
    }

    /// The one descendant the page's code refers to, when it is one.
    fn onlyTarget(pg: *Page) ?u32 {
        if (pg.pieces.items.len != 0) return null;
        var only: ?u32 = null;
        for (pg.writes.items) |w| if (w.target) |t| {
            if (only != null and only.? != t) return null;
            only = t;
        };
        for (pg.events.items) |ev| if (ev.target) |t| {
            if (only != null and only.? != t) return null;
            only = t;
        };
        for (pg.fors.items) |f| if (f.end) |t| {
            if (only != null and only.? != t) return null;
            only = t;
        };
        for (pg.regions.items) |u| if (u.end) |t| {
            if (only != null and only.? != t) return null;
            only = t;
        };
        for (pg.texts.items) |x| for ([_]?u32{ x.parent, x.anchor }) |at| if (at) |t| {
            if (only != null and only.? != t) return null;
            only = t;
        };
        for (pg.markers.items) |x| if (x.parent) |t| {
            if (only != null and only.? != t) return null;
            only = t;
        };
        return only;
    }

    /// A comment in the element at `parent` for the `For`, region or `Show`
    /// being placed to stand before (§8.2, amended 2026-11-24): its index
    /// in `markers`, written by `placeMarker` once that element's children
    /// so far are known.
    fn wantMarker(pg: *Page, parent: ?u32) m.Error!u32 {
        std.debug.assert(pg.marker_wanted == null);
        try pg.markers.append(pg.a(), .{ .parent = parent });
        pg.marker_wanted = @intCast(pg.markers.items.len - 1);
        return pg.marker_wanted.?;
    }

    /// The comment `wantMarker` asked for, if any, written after `out`, the
    /// children of its element so far, as the child the parser makes next.
    fn placeMarker(pg: *Page, out: *std.ArrayList(Html)) m.Error!void {
        const i = pg.marker_wanted orelse return;
        pg.marker_wanted = null;
        pg.markers.items[i].index = domIndex(out.items);
        try out.append(pg.a(), .{ .kind = .marker, .piece = i, .name = "" });
    }

    /// The node write `w` writes: its text node (§8.2, amended 2026-11-24),
    /// or its element.
    fn writeNode(pg: *Page, w: Write) m.Error!m.Expr {
        if (w.text_node) |i| return pg.cx.js.name(pg.texts.items[i].name);
        return pg.ref(w.target);
    }

    /// The element at `target`: the top node, or its descendant by place.
    fn ref(pg: *Page, target: ?u32) m.Error!m.Expr {
        const js = pg.cx.js;
        if (pg.hydrating) return js.index(try js.name(pg.elements.?), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{if (target) |t| t + 1 else 0})));
        // What stands at the top of a view of several nodes has no parent
        // of its own: the runtime reads it from the node it stands before
        // (`parentOf`), the fragment until the view is mounted.
        const t = target orelse return if (pg.multi_top) js.literal(.null) else js.name(pg.node.?);
        if (pg.single) return js.name(pg.elements.?);
        return js.index(try js.name(pg.elements.?), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{t})));
    }

    // ---- Binding functions --------------------------------------------

    /// A helper call is not an arm; context zero is the view itself.
    /// Every actual enclosing arm has a when write and its own anchor.
    /// The anchor is in place exactly while that arm is hidden, even in
    /// a detached mount. Require all enclosing arms to be selected.
    fn armActivity(pg: *Page, ctx: u32) m.Error!?m.Expr {
        const js = pg.cx.js;
        var active: ?m.Expr = null;
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            const context = pg.ctxs.items[c];
            if (context.kind != .arm or context.parent == null) continue;
            // Markup indices repeat across helper calls; the parent context
            // identifies the source occurrence whose anchor this arm uses.
            const target = for (pg.writes.items) |w| {
                if (w.what != .when) continue;
                const arm = w.what.when;
                if (w.ctx == context.parent.? and arm.node == context.node and arm.shown == context.arm) break w.target;
            } else unreachable;
            const anchor = try js.member(try pg.ref(target), "$a");
            const selected = try js.unary(.not, try js.member(anchor, "parentNode"));
            // Outermost first: a hidden guarded parent may never have
            // initialized an inner arm's anchor.
            active = if (active) |inner| try js.binary(.logical_and, selected, inner) else selected;
        }
        return active;
    }

    /// The runtime's `on` for a listener with neither flag and no captured
    /// arguments: `on(node, f)`, the event's name left out for a click; or,
    /// inside eager arms, `onArm(node, f, kind, arms)` with the arms'
    /// elements outermost first, which `onArm` asks before the event enters
    /// the guard (§8.2, #466; the same test `armActivity` writes in place).
    /// A page with no handler in an arm never names `onArm` (#874).
    fn onCall(pg: *Page, node: m.Expr, f: m.Expr, kind: ?[]const u8, ctx: u32, read: ?m.Expr) m.Error!m.Expr {
        const js = pg.cx.js;
        const arms = try pg.armElements(ctx);
        if (arms.len == 0) {
            const on = try js.name(try pg.cx.runtime(if (pg.taking) "onTaken" else "on"));
            if (read) |rd| return js.call(on, &.{ node, f, if (kind) |k| try js.string(k) else try js.literal(.undefined), rd });
            if (kind) |k| return js.call(on, &.{ node, f, try js.string(k) });
            return js.call(on, &.{ node, f });
        }
        const on_arm = try js.name(try pg.cx.runtime(if (pg.taking) "onArmTaken" else "onArm"));
        const which = if (arms.len == 1) arms[0] else try js.array(arms);
        if (read) |rd| return js.call(on_arm, &.{ node, f, try js.string(kind orelse "click"), which, rd });
        return js.call(on_arm, &.{ node, f, try js.string(kind orelse "click"), which });
    }

    /// A listener written in place passes over a disabled element first:
    /// `if (node.disabled) return;`, before its `preventDefault`,
    /// `stopPropagation` and `send` (`boundary.md` §9.8.20 (d), amended
    /// 2026-12-10, #2860), as the runtime's `on` does with `off`.
    fn passDisabled(js: anytype, blk: m.Block, node: m.Expr) m.Error!void {
        const skip = try js.block();
        try js.@"return"(skip, null);
        try js.@"if"(blk, try js.member(node, "disabled"), skip, null);
    }

    /// A listener written in place: `node.addEventListener(kind, f)`, or in
    /// the client of a prerendering build the runtime's `listen(node, kind,
    /// f)`, which notes it for the delivery of input made before the
    /// takeover (`prerender.md` §6.5, amended 2026-10-29).
    fn addListener(pg: *Page, node: m.Expr, kind: []const u8, f: m.Expr) m.Error!m.Expr {
        const js = pg.cx.js;
        if (pg.taking) return js.call(try js.name(try pg.cx.runtime("listen")), &.{ node, try js.string(kind), f });
        return js.call(try js.member(node, "addEventListener"), &.{ try js.string(kind), f });
    }

    /// The element of each eager arm around context `ctx`, outermost first:
    /// the element whose `when` anchor (`$a`) stands in its place while the
    /// arm is hidden (`armActivity`'s targets).
    fn armElements(pg: *Page, ctx: u32) m.Error![]const m.Expr {
        var inner_first: std.ArrayList(m.Expr) = .empty;
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            const context = pg.ctxs.items[c];
            if (context.kind != .arm or context.parent == null) continue;
            const target = for (pg.writes.items) |w| {
                if (w.what != .when) continue;
                const arm = w.what.when;
                if (w.ctx == context.parent.? and arm.node == context.node and arm.shown == context.arm) break w.target;
            } else unreachable;
            try inner_first.append(pg.a(), try pg.ref(target));
        }
        std.mem.reverse(m.Expr, inner_first.items);
        return inner_first.items;
    }

    fn within(pg: *Page, ctx: u32, ancestor: u32) bool {
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) if (c == ancestor) return true;
        return false;
    }

    fn eventBindingFor(pg: *Page, ev: Event) m.Error!m.Expr {
        return pg.cx.js.member(try pg.ref(ev.target), try std.fmt.allocPrint(pg.a(), "$h{d}", .{ev.index}));
    }

    fn eventBinding(pg: *Page, ei: u32) m.Error!m.Expr {
        return pg.eventBindingFor(pg.events.items[ei]);
    }

    /// What event `ei`'s binding keeps: per capture, the call's arguments
    /// as the binding evaluated them, then the `let`s of the call's root it
    /// keeps (`Event.kept`), as the binding bound them (`bound`).
    fn capturedArguments(pg: *Page, ei: u32, calls: []const CallArgs, bound: []const BoundLet) m.Error!m.Expr {
        const ev = pg.events.items[ei];
        var args: std.ArrayList(m.Expr) = .empty;
        for (ev.captures, ev.kept) |ctx, lets| {
            const values = for (calls) |call| {
                if (call.ctx == ctx) break call.args;
            } else unreachable;
            try args.appendSlice(pg.a(), values);
            for (lets) |k| {
                const name = for (bound) |b| {
                    if (b.ctx == ctx and b.k == k) break b.name;
                } else unreachable;
                try args.append(pg.a(), try pg.cx.js.name(name));
            }
        }
        return pg.cx.js.array(args.items);
    }

    /// The `let`s of the root of call context `c`, on the path of context
    /// `ctx`, that the handler value of event item `it` — or an argument of
    /// a call between `c` and `ctx` — reads, directly or through another
    /// `let`, whose value is not proved pure and total and may call `Debug`,
    /// ascending. `language.md` §6 evaluates a handler value with the
    /// markup, and the listener evaluates it again at the event (Q1): a
    /// `let` it reads that may log or throw must run with the binding, as
    /// the call's arguments do; any other is pure, and when it runs cannot
    /// be seen. One that another function reads too is not kept after all
    /// (`letsOnce`; §8.2, *Evaluation order*, corrected
    /// 2026-10-19, #466; amended 2026-12-26, #3238). The view's own `let`s are memo nodes
    /// instead (`memos`); a piece keeps nothing (`pieceMake`).
    fn handlerLets(pg: *Page, ctx: u32, it: m.Item, c: u32) m.Error![]const u32 {
        if (it.value.kind != .dynamic) return &.{};
        const v = it.value.dynamic orelse return &.{};
        if (pg.ctxs.items[c].bare) return &.{};
        const r = pg.ctxs.items[c].root;
        const lets = pg.tree.root(r).lets;
        var out: std.ArrayList(u32) = .empty;
        for (try pg.neededLets(r, try pg.levelValues(ctx, &.{v}, c)), 0..) |needed, k| {
            const lv = lets.at(@intCast(k));
            if (needed and !pg.cx.valuePureTotal(lv) and pg.cx.reachesDebug(lv)) try out.append(pg.a(), @intCast(k));
        }
        return out.items;
    }

    /// Whether write `w` evaluates a value that may have an effect other
    /// than `Debug`'s, which every message evaluates (`Tree.everyRender`).
    fn writeEveryRender(pg: *Page, w: Write) m.Error!bool {
        var reads: std.ArrayList(m.Value.Index) = .empty;
        try pg.writeReads(w, &reads);
        for (reads.items) |v| if (pg.tree.everyRender(v)) return true;
        return false;
    }

    fn writeReads(pg: *Page, w: Write, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        switch (w.what) {
            .text => |parts| for (parts) |part| switch (part) {
                .value => |v| try out.append(pg.a(), v),
                else => {},
            },
            .prop => |x| switch (x.value) {
                .value => |v| try out.append(pg.a(), v),
                .text, .literal => {},
            },
            .when => |x| try out.append(pg.a(), pg.tree.hole(x.node).value),
            .observe => |n| try out.append(pg.a(), pg.tree.hole(n).value),
            .event => {},
            .entry => |x| {
                try out.append(pg.a(), x.value);
                try out.appendSlice(pg.a(), x.parts);
            },
            .rows => |i| try pg.forReads(pg.fors.items[i].node, out),
            .region => |i| if (pg.regions.items[i].node != .none) try pg.regionReads(pg.regions.items[i].node, pg.regions.items[i].arms, out),
            .value => |i| try pg.valueReads(pg.values.items[i].node, out),
        }
    }

    fn unsafeLets(pg: *Page, ctx: u32, values: []const m.Value.Index) m.Error!void {
        if (pg.value_view) return;
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            if (pg.ctxs.items[c].bare) continue;
            const r = pg.ctxs.items[c].root;
            const lets = pg.tree.root(r).lets;
            for (try pg.neededLets(r, values), 0..) |needed, k| {
                if (needed and !pg.cx.valuePureTotal(lets.at(@intCast(k)))) pg.unsafe_ctx[c] = true;
            }
        }
    }

    /// Only pure, total work may be eager. A guarded arm's bindings also
    /// read its selector: a reveal must compute current values even when
    /// only the selector changed since the last hidden data update.
    fn guardGroups(pg: *Page) m.Error!void {
        pg.unsafe_ctx = try pg.a().alloc(bool, pg.ctxs.items.len);
        pg.guarded_ctx = try pg.a().alloc(bool, pg.ctxs.items.len);
        @memset(pg.unsafe_ctx, false);
        @memset(pg.guarded_ctx, false);
        for (pg.writes.items) |w| {
            var reads: std.ArrayList(m.Value.Index) = .empty;
            try pg.writeReads(w, &reads);
            for (reads.items) |v| if (!pg.cx.valuePureTotal(v)) {
                pg.unsafe_ctx[w.ctx] = true;
            };
            // A retained event binding exists only in its selected arm,
            // including an arm inside the helper that supplied its values.
            if (w.what == .event) pg.unsafe_ctx[w.ctx] = true;
            // So are the rows of a `For` in an eager arm unless the work
            // they do is all proven pure and total: a row's values are not
            // the `For`'s, and a hidden arm makes no row that may log,
            // throw or not end (§8.2, *An eager `when`*, amended
            // 2026-12-26).
            if (w.what == .rows and pg.inArm(w.ctx) and !try pg.rowsEager(pg.fors.items[w.what.rows].node, pg.fors.items[w.what.rows].plan)) pg.unsafe_ctx[w.ctx] = true;
            try pg.unsafeLets(w.ctx, reads.items);
        }
        for (pg.ctxs.items, 0..) |c, ci| {
            if (c.kind != .call) continue;
            const call = pg.tree.hole(c.node).call orelse continue;
            var args: std.ArrayList(m.Value.Index) = .empty;
            for (0..call.args.len) |i| {
                const v = call.args.at(@intCast(i));
                try args.append(pg.a(), v);
                if (!pg.cx.valuePureTotal(v)) pg.unsafe_ctx[ci] = true;
            }
            try pg.unsafeLets(c.parent.?, args.items);
        }
        const below = try pg.a().dupe(bool, pg.unsafe_ctx);
        var ci = pg.ctxs.items.len;
        while (ci > 0) {
            ci -= 1;
            const c = pg.ctxs.items[ci];
            if (c.parent) |parent| {
                if (below[ci]) {
                    below[parent] = true;
                    if (c.kind == .arm) pg.guarded_ctx[ci] = true;
                }
            }
        }
        for (pg.writes.items) |*w| {
            var at: ?u32 = w.ctx;
            var selector_group: ?u32 = null;
            while (at) |c| : (at = pg.ctxs.items[c].parent) {
                if (pg.guarded_ctx[c]) selector_group = pg.ctxs.items[c].group;
            }
            // A branch's group includes its selector and all arm reads.
            // Keep its guarded effects and visibility in one preparation,
            // so a later throw cannot follow an earlier visibility write.
            var groups: std.ArrayList(u32) = .empty;
            if (selector_group) |g| {
                try groups.append(pg.a(), g);
                // A `For`'s rows keep their own groups too: what a row's
                // `set` reads of an item is the `For`'s hole's to say.
                if (w.what == .rows) try groups.appendSlice(pg.a(), w.groups);
            } else try groups.appendSlice(pg.a(), w.groups);
            // Complete argument reads belong to every binding that enters
            // an effectful helper call, including a guarded descendant.
            at = w.ctx;
            while (at) |c| : (at = pg.ctxs.items[c].parent) {
                const ctx = pg.ctxs.items[c];
                if (ctx.kind != .call) continue;
                try groups.appendSlice(pg.a(), ctx.entry_groups);
            }
            w.groups = try sorted(pg.a(), groups.items);
        }
        // One preflight owns a guarded arm, its visibility write and all
        // descendant argument evaluations. Nested/alternative guards and
        // retained captures can overlap; close their cohorts before taking
        // the union of their read groups, never split one again afterwards.
        const Cohort = struct {
            fn representative(parents: []u32, index: u32) u32 {
                var at = index;
                while (parents[at] != at) at = parents[at];
                return at;
            }
            fn unite(parents: []u32, left: u32, right: u32) void {
                const x = representative(parents, left);
                const y = representative(parents, right);
                parents[@max(x, y)] = @min(x, y);
            }
        };
        const parents = try pg.a().alloc(u32, pg.writes.items.len);
        for (parents, 0..) |*parent, wi| parent.* = @intCast(wi);
        for (pg.ctxs.items, 0..) |context, ci_index| {
            if (!pg.guarded_ctx[ci_index]) continue;
            const guarded: u32 = @intCast(ci_index);
            var first: ?u32 = null;
            for (pg.writes.items, 0..) |w, wi_| {
                const visibility = w.ctx == context.parent and w.what == .when and w.what.when.node == context.node;
                if (!pg.within(w.ctx, guarded) and !visibility) continue;
                const wi: u32 = @intCast(wi_);
                if (first) |earlier| Cohort.unite(parents, earlier, wi) else first = wi;
            }
        }
        const additions = try pg.a().alloc(std.ArrayList(u32), pg.writes.items.len);
        @memset(additions, .empty);
        for (pg.events.items) |ev| for (ev.captures) |capture| {
            var first: ?u32 = null;
            for (pg.writes.items, 0..) |w, wi_| {
                if (!pg.within(w.ctx, capture)) continue;
                const wi: u32 = @intCast(wi_);
                if (first) |earlier| Cohort.unite(parents, earlier, wi) else first = wi;
            }
            if (first) |wi| try additions[wi].append(pg.a(), pg.ctxs.items[capture].group.?);
        };
        const groups = try pg.a().alloc(std.ArrayList(u32), pg.writes.items.len);
        @memset(groups, .empty);
        for (pg.writes.items, 0..) |w, wi| {
            const cohort = Cohort.representative(parents, @intCast(wi));
            try groups[cohort].appendSlice(pg.a(), w.groups);
            try groups[cohort].appendSlice(pg.a(), additions[wi].items);
        }
        for (groups) |*set| set.items = @constCast(try sorted(pg.a(), set.items));
        for (pg.writes.items, 0..) |*w, wi| w.groups = groups[Cohort.representative(parents, @intCast(wi))].items;
    }

    fn prepares(pg: *Page, f: *const Function) bool {
        if (f.writes.items.len == 0) return false;
        const first = pg.writes.items[f.writes.items[0]].ctx;
        for (f.writes.items) |wi| {
            if (pg.writes.items[wi].what == .event) return true;
            var at: ?u32 = pg.writes.items[wi].ctx;
            while (at) |c| : (at = pg.ctxs.items[c].parent) {
                if (pg.guarded_ctx[c]) return true;
                if (!pg.unsafe_ctx[c]) continue;
                var before: ?u32 = first;
                const earlier = while (before) |b| : (before = pg.ctxs.items[b].parent) {
                    if (b == c) break true;
                } else false;
                if (!earlier) return true;
            }
        }
        return false;
    }

    /// The writes grouped by their sets of read sets, one function each, in
    /// the order of their first write: the page's document order.
    fn group(pg: *Page) m.Error!void {
        var by: std.StringHashMapUnmanaged(u32) = .empty;
        // The last function that evaluates a value that may have an effect
        // other than `Debug`'s, or null.
        var last_effect: ?u32 = null;
        const placed = try pg.placement();
        for (placed) |i| {
            const w = pg.writes.items[i];
            const effect = try pg.writeEveryRender(w);
            // A branch region is a binding function alone (§8.2, amended
            // 2026-11-23): it evaluates its branch once and writes its arm.
            if (w.what == .region or w.what == .value) {
                // A `Show`'s renewal entry stands just before it, so a pass
                // that runs both runs it first (§8.2, amended 2026-11-27).
                if (w.what == .region) if (pg.regions.items[w.what.region].renew) |g| try pg.functions.append(pg.a(), .{ .groups = try sorted(pg.a(), &.{g}), .kind = .renew, .memo = w.what.region });
                try pg.functions.append(pg.a(), .{ .groups = w.groups });
                try pg.functions.items[pg.functions.items.len - 1].writes.append(pg.a(), @intCast(i));
                if (effect) last_effect = @intCast(pg.functions.items.len - 1);
                continue;
            }
            const key = std.mem.sliceAsBytes(w.groups);
            const slot = try by.getOrPut(pg.a(), key);
            // A write of a value that may have an effect other than `Debug`'s
            // joins its group's function only when no later function has
            // such a value (§8.2, *Evaluation order*, amended 2026-12-10,
            // #2858): joined to it, it would be evaluated before an effect
            // written between the two.
            const joins = slot.found_existing and !(effect and last_effect != null and last_effect.? > slot.value_ptr.*);
            if (!joins) {
                slot.value_ptr.* = @intCast(pg.functions.items.len);
                try pg.functions.append(pg.a(), .{ .groups = w.groups });
            }
            const f = &pg.functions.items[slot.value_ptr.*];
            try f.writes.append(pg.a(), @intCast(i));
            if (effect) last_effect = slot.value_ptr.*;
        }
    }

    /// The writes in the order `group` places them: document order, but a
    /// control's value goes after a later attribute of its element that can
    /// change what it shows (`resetting`) and whose value may have an
    /// effect: that write may start a function of its own, and the value,
    /// which has no effect, joins it there (§8.3, amended 2026-12-31).
    fn placement(pg: *Page) m.Error![]const u32 {
        const writes = pg.writes.items;
        const out = try pg.a().alloc(u32, writes.len);
        for (out, 0..) |*x, i| x.* = @intCast(i);
        for (writes, 0..) |w, i| {
            if (!w.stateful or try pg.writeEveryRender(w)) continue;
            // An element's attributes stand together.
            var last: ?usize = null;
            for (writes[i + 1 ..], i + 1..) |x, j| {
                if (x.ctx != w.ctx or x.target != w.target) break;
                if (resettingWrite(x) and try pg.writeEveryRender(x)) last = j;
            }
            const at = last orelse continue;
            const from = std.mem.indexOfScalar(u32, out, @intCast(i)).?;
            const to = std.mem.indexOfScalar(u32, out, @intCast(at)).?;
            std.mem.rotate(u32, out[from .. to + 1], 1);
        }
        return out;
    }

    /// Refused: a control whose value may have an effect, before another
    /// attribute that may have one, before one that can change what the
    /// control shows and may have one. Each effect is evaluated in its
    /// place, so the value is written before the last attribute, which can
    /// then change it (§8.3, amended 2026-12-31).
    fn resettingEffects(pg: *Page, n: m.Node.Index, target: ?u32, writes: []const Write) m.Error!void {
        var state: enum { none, value, between } = .none;
        for (writes) |w| {
            if (w.target != target or !try pg.writeEveryRender(w)) continue;
            if (w.stateful) {
                if (state == .none) state = .value;
            } else if (!resettingWrite(w)) {
                if (state == .value) state = .between;
            } else if (state == .between) return limit(pg.cx, n, "this control's value has an effect, and is written before two other attributes that have one, the last of which can change what the control shows: `browser-inline` keeps the order of the effects, so that attribute would be written after the value. Write it before the value");
        }
    }

    /// The writes `in` of one context in the order they are made: theirs,
    /// but a control's value after the last write of its element that can
    /// change what the control shows (`resetting`; §8.3, amended
    /// 2026-12-31). Only the writes move: the values that may throw or log
    /// are evaluated before the first write, in document order.
    fn controlsLast(pg: *Page, in: []const u32) m.Error![]const u32 {
        const writes = pg.writes.items;
        const moves = for (0..in.len) |k| {
            if (pg.resetAfter(in, k)) break true;
        } else false;
        if (!moves) return in;
        var out: std.ArrayList(u32) = .empty;
        var held: std.ArrayList(u32) = .empty;
        for (in, 0..) |wi, k| {
            if (held.items.len != 0 and !sameElement(writes[held.items[0]], writes[wi])) {
                try out.appendSlice(pg.a(), held.items);
                held.clearRetainingCapacity();
            }
            if (pg.resetAfter(in, k)) try held.append(pg.a(), wi) else try out.append(pg.a(), wi);
        }
        try out.appendSlice(pg.a(), held.items);
        return out.items;
    }

    /// Whether write `in[k]` is a control's value and a later one of `in`,
    /// of the same element's attributes, can change what the control shows.
    fn resetAfter(pg: *const Page, in: []const u32, k: usize) bool {
        const w = pg.writes.items[in[k]];
        if (!w.stateful) return false;
        for (in[k + 1 ..]) |wi| {
            const x = pg.writes.items[wi];
            if (!sameElement(w, x)) return false;
            if (resettingWrite(x)) return true;
        }
        return false;
    }

    /// A `For`'s rows and a `Show`'s body are made after the values of the
    /// markup they are written in, as `browser-reference` makes them and as
    /// a call in markup is made after the markup's other values
    /// (`language.md` §6, amended 2026-12-26; §8.2, *Evaluation order*,
    /// amended 2026-12-26, #3243). The markup is the root's of the context
    /// they are written in, or, for a helper's markup written in place, that
    /// of the context the call is in, out to the first that is no call's
    /// (`valuesScope`); a value of another helper's call does not count. An
    /// arm's rows are made with the arm's value, so rows around the branch
    /// come after them too (`armRows`).
    /// Inside one binding function the values that may throw already come
    /// before every write; across functions, a function that makes rows or
    /// shows a `Show` is placed after the last later function that
    /// evaluates such a value — its own, an argument of a call, a `let` —
    /// not proved pure and total, so that value throws (or logs) first. The
    /// function moves whole, so each `let` and argument it evaluates is
    /// still evaluated once; a `Show`'s region is a function alone, and
    /// moves with its renewal entry. None is placed past the place of a
    /// later one, so rows and bodies keep their document order and none
    /// passes rows that stay. A function whose other values — a `For`'s list, a `Show`'s
    /// `when`, a fallback, a `let` — are not all proved pure and total
    /// stays, since the reference evaluates those in place (#3244). A page
    /// with no such later value keeps its order, byte for byte.
    fn rowsLast(pg: *Page) m.Error!void {
        const fs = pg.functions.items;
        // Each function that makes rows or a body, in document order, and
        // the function it is placed after: itself when it stays.
        var makers: std.ArrayList(usize) = .empty;
        var after: std.ArrayList(usize) = .empty;
        for (fs, 0..) |f, i| {
            if (f.kind != .writes) continue;
            const makes = for (f.writes.items) |wi| {
                if (pg.madeAfter(pg.writes.items[wi])) break true;
            } else false;
            if (!makes) continue;
            try makers.append(pg.a(), i);
            try after.append(pg.a(), try pg.rowsAfter(i) orelse i);
        }
        if (makers.items.len == 0) return;
        // From the last one back, none passes the place of the next one of
        // its markup (`valuesScope`), so rows and bodies keep their
        // document order and none passes rows that stay. Where that holds
        // one short of a later value, the value still comes after it, as it
        // did before. An arm's rows are made with the arm's value, so they
        // set no place for the rows around the branch; those wait for them
        // instead (`armRows`), wherever they are placed.
        const next_of = try pg.a().alloc(?usize, pg.ctxs.items.len);
        @memset(next_of, null);
        var k = makers.items.len;
        while (k > 0) {
            k -= 1;
            const s = pg.makerScope(makers.items[k]);
            const reach = after.items[k];
            for (makers.items[k + 1 ..], after.items[k + 1 ..]) |g, at| {
                const t = pg.makerScope(g);
                if (t != s and pg.within(t, s) and g <= reach) after.items[k] = @max(after.items[k], at);
            }
            if (next_of[s]) |j| {
                const next = makers.items[j];
                const cap = if (after.items[j] != next) after.items[j] else if (pg.renewOf(next)) next - 2 else next - 1;
                after.items[k] = @max(makers.items[k], @min(after.items[k], cap));
            }
            next_of[s] = k;
        }
        // A `Show`'s renewal entry stands just before it (`group`) and
        // moves with it.
        var moved = try pg.a().alloc(bool, fs.len);
        @memset(moved, false);
        for (makers.items, after.items) |i, at| if (at != i) {
            moved[i] = true;
            if (pg.renewOf(i)) moved[i - 1] = true;
        };
        // Those placed after one function: an arm's first, as the reference
        // makes them with the branch, then in document order.
        var out: std.ArrayList(Function) = .empty;
        var here: std.ArrayList(usize) = .empty;
        for (fs, 0..) |f, x| {
            if (!moved[x]) try out.append(pg.a(), f);
            here.clearRetainingCapacity();
            for (makers.items, after.items) |i, at| if (at != i and at == x) try here.append(pg.a(), i);
            std.mem.sort(usize, here.items, pg, deeperFirst);
            for (here.items) |i| {
                if (pg.renewOf(i)) try out.append(pg.a(), fs[i - 1]);
                try out.append(pg.a(), fs[i]);
            }
        }
        pg.functions = out;
    }

    /// Of two makers placed after one function, whether `i` comes first: the
    /// one whose markup is in more arms, then the earlier (`rowsLast`).
    fn deeperFirst(pg: *Page, i: usize, j: usize) bool {
        const di = pg.armDepth(pg.makerScope(i));
        const dj = pg.armDepth(pg.makerScope(j));
        return if (di != dj) di > dj else i < j;
    }

    /// How many arms context `c` is in, itself included.
    fn armDepth(pg: *const Page, c: u32) u32 {
        var n: u32 = 0;
        var at: ?u32 = c;
        while (at) |x| : (at = pg.ctxs.items[x].parent) {
            if (pg.ctxs.items[x].kind == .arm and x != 0) n += 1;
        }
        return n;
    }

    /// The markup whose values the rows, or `Show`, that function `i` makes
    /// come after (`valuesScope`, `rowsLast`).
    fn makerScope(pg: *const Page, i: usize) u32 {
        for (pg.functions.items[i].writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (pg.madeAfter(w)) return pg.valuesScope(w.ctx);
        }
        unreachable;
    }

    /// Whether function `i` is a `Show`'s region whose renewal entry stands
    /// just before it (`group`, `rowsLast`).
    fn renewOf(pg: *const Page, i: usize) bool {
        const f = pg.functions.items[i];
        if (i == 0 or f.writes.items.len != 1) return false;
        const w = pg.writes.items[f.writes.items[0]];
        const before = pg.functions.items[i - 1];
        return w.what == .region and before.kind == .renew and before.memo == w.what.region;
    }

    /// The values of the fallback written in place that write `w` shows, a
    /// `For`'s or a `Show`'s, which `writeReads` leaves to the arm
    /// (`rowsAfter`).
    fn fallbackValues(pg: *Page, w: Write, out: *std.ArrayList(m.Value.Index)) m.Error!void {
        const arm: RegionUse.Arm = switch (w.what) {
            .rows => |i| pg.fors.items[i].fallback orelse return,
            .region => |r| arm: {
                if (!pg.madeAfter(w)) return;
                for (pg.regions.items[r].arms) |x| {
                    const y = x orelse continue;
                    if (!y.body) break :arm y;
                }
                return;
            },
            else => return,
        };
        if (arm.call or arm.text) return;
        try pg.regionReads(.none, &.{arm}, out);
    }

    /// Whether write `w` is made after the values of its markup
    /// (`rowsLast`): a `For`'s rows, or a `Show`'s region.
    fn madeAfter(pg: *const Page, w: Write) bool {
        return switch (w.what) {
            .rows => true,
            .region => |r| pg.regions.items[r].node != .none and pg.tree.kind(pg.regions.items[r].node) == .show,
            else => false,
        };
    }

    /// The context whose markup's values the rows, or `Show`, of a write of
    /// context `c` come after (`rowsLast`): `c`, or, while it is a helper's
    /// call written in place, the context the call is in, whose tree the
    /// reference builds with the call. An arm's markup is a value of its
    /// branch: its rows come after the arm's values, made with the branch.
    fn valuesScope(pg: *const Page, c: u32) u32 {
        var u = c;
        while (u != 0 and pg.ctxs.items[u].kind == .call) u = pg.ctxs.items[u].parent.?;
        return u;
    }

    /// The last function after function `i` that evaluates a value not
    /// proved pure and total of the markup whose rows, or `Show`, `i` makes
    /// (`valuesScope`), or makes an arm's rows within it (`armRows`); null
    /// when none does, or when `i`'s own other values are not all proved
    /// pure and total (`rowsLast`).
    fn rowsAfter(pg: *Page, i: usize) m.Error!?usize {
        // Moving the function moves its other values too: a `For`'s list,
        // a `Show`'s `when`, a fallback, which the reference evaluates in
        // place. When one of them is not proved pure and total, it stays.
        for (pg.functions.items[i].writes.items) |wi| {
            if (try pg.anyUnsafe(&.{wi}, 0, pg.writes.items[wi].ctx)) return null;
            var fallback: std.ArrayList(m.Value.Index) = .empty;
            try pg.fallbackValues(pg.writes.items[wi], &fallback);
            for (fallback.items) |v| if (!pg.cx.valuePureTotal(v)) return null;
        }
        var last: ?usize = null;
        for (pg.functions.items[i].writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (!pg.madeAfter(w)) continue;
            const under = pg.valuesScope(w.ctx);
            for (pg.functions.items[i + 1 ..], i + 1..) |g, gi| {
                if (g.kind != .writes) continue;
                // A value of this markup that may throw or log comes before
                // the rows, even in a function that evaluates another
                // helper's call's values too — the markup a helper shown
                // twice writes, whose two copies' values one function
                // evaluates (#3257). Another helper's call later in the
                // markup is made after these rows, and its values with it:
                // past such a function, the rows do not pass one that may
                // throw or log. A hole whose markup a call computes is made
                // where the tree holds it, as rows are, so the rows never pass
                // a function that holds one (`ForRowsBeforeLaterHelperValue`).
                if (pg.callValue(g.writes.items, under)) break;
                if (try pg.anyUnsafe(g.writes.items, under, w.ctx) or pg.armRows(g.writes.items, under, w.ctx)) last = @max(last orelse 0, gi);
                if (try pg.anyUnsafeOf(g.writes.items, under, w.ctx, true)) break;
            }
        }
        return last;
    }

    /// Whether any of `writes` is a hole within context `under` whose markup
    /// a call computes, a helper's not written in place or a component's:
    /// the reference makes that call where the tree holds it, as it makes
    /// rows, so rows before it do not pass it (`rowsAfter`).
    fn callValue(pg: *Page, writes: []const u32, under: u32) bool {
        for (writes) |wi| {
            const w = pg.writes.items[wi];
            if (w.what != .value or !pg.within(w.ctx, under)) continue;
            const n = pg.values.items[w.what.value].node;
            if (n == .none) continue;
            switch (pg.tree.kind(n)) {
                .component => return true,
                .hole => if (pg.tree.hole(n).call != null) return true,
                else => {},
            }
        }
        return false;
    }

    /// Whether any of `writes` makes rows, or a `Show`, in a helper's call
    /// within context `under` that is not around context `mine`: that call
    /// makes them at its end, so rows moved later than it would pass them
    /// (`contextOrder`, `defersRows`).
    fn otherCallRows(pg: *Page, writes: []const u32, under: u32, mine: u32) bool {
        for (writes) |wi| {
            const w = pg.writes.items[wi];
            if (!pg.madeAfter(w) or !pg.within(w.ctx, under)) continue;
            var path = w.ctx;
            while (path != under) : (path = pg.ctxs.items[path].parent.?) {
                if (pg.ctxs.items[path].kind == .call and !pg.within(mine, path)) return true;
            }
        }
        return false;
    }

    /// Whether any of `writes` makes rows, or a `Show`, in an arm within
    /// context `under`, and not in a helper's call that is not around
    /// context `mine`: the reference makes those with the arm's value, so
    /// before the rows around the branch, whatever their own values are
    /// (`rowsAfter`).
    fn armRows(pg: *Page, writes: []const u32, under: u32, mine: u32) bool {
        for (writes) |wi| {
            const w = pg.writes.items[wi];
            if (!pg.madeAfter(w) or !pg.within(w.ctx, under) or pg.valuesScope(w.ctx) == under) continue;
            var path = w.ctx;
            const other = while (path != under) : (path = pg.ctxs.items[path].parent.?) {
                if (pg.ctxs.items[path].kind == .call and !pg.within(mine, path)) break true;
            } else false;
            if (!other) return true;
        }
        return false;
    }

    /// Whether any of `writes` evaluates a value not proved pure and total:
    /// one of its own (a `For`'s own, not its rows'), an argument of a call
    /// on its path, a `let` of a root on that path it reads, or a `let` an
    /// event's binding keeps (`Event.kept`). Only the writes in context
    /// `under` or below it count, each with its path out to `under`, and
    /// none in a helper's call that is not around context `mine` too: its
    /// values are evaluated where that call is made.
    fn anyUnsafe(pg: *Page, writes: []const u32, under: u32, mine: u32) m.Error!bool {
        return pg.anyUnsafeOf(writes, under, mine, false);
    }

    /// `anyUnsafe`, of the writes it skips when `others`: those in a
    /// helper's call within `under` that is not around `mine`.
    fn anyUnsafeOf(pg: *Page, writes: []const u32, under: u32, mine: u32, others: bool) m.Error!bool {
        for (writes) |wi| {
            const w = pg.writes.items[wi];
            if (!pg.within(w.ctx, under)) continue;
            var path = w.ctx;
            const other = while (path != under) : (path = pg.ctxs.items[path].parent.?) {
                if (pg.ctxs.items[path].kind == .call and !pg.within(mine, path)) break true;
            } else false;
            if (other != others) continue;
            if (try pg.writeUnsafe(wi, under)) return true;
        }
        return false;
    }

    /// `anyUnsafeOf` of one write with its path out to `under`. While the
    /// binding functions are written (`writing`), whose facts no longer
    /// change, it is answered once per write and `under`: `contextOrder`
    /// asks it of every later context of a function for each context that
    /// makes rows, and each answer walks the write's path and allocates
    /// (#3280).
    fn writeUnsafe(pg: *Page, wi: u32, under: u32) m.Error!bool {
        const key = (@as(u64, wi) << 32) | under;
        if (pg.writing) if (pg.unsafe_memo.get(key)) |cached| return cached;
        const unsafe = try pg.writeUnsafeOnce(wi, under);
        if (pg.writing) try pg.unsafe_memo.put(pg.a(), key, unsafe);
        return unsafe;
    }

    fn writeUnsafeOnce(pg: *Page, wi: u32, under: u32) m.Error!bool {
        const cx = pg.cx;
        const w = pg.writes.items[wi];
        var reads: std.ArrayList(m.Value.Index) = .empty;
        if (w.what == .rows) try pg.forValues(pg.fors.items[w.what.rows].node, &reads) else try pg.writeReads(w, &reads);
        for (reads.items) |v| if (!cx.valuePureTotal(v)) return true;
        if (w.what == .event) for (pg.events.items[w.what.event].kept) |lets| if (lets.len != 0) return true;
        var at: ?u32 = w.ctx;
        while (at) |level| : (at = pg.ctxs.items[level].parent) {
            const x = pg.ctxs.items[level];
            // A value view's page has no root of its own (`valueView`).
            if (!x.bare and !(pg.value_view and level == 0)) {
                const lets = pg.tree.root(x.root).lets;
                for (try pg.neededLets(x.root, try pg.levelValues(w.ctx, reads.items, level)), 0..) |needed, k| {
                    if (needed and !cx.valuePureTotal(lets.at(@intCast(k)))) return true;
                }
            }
            if (level == under) break;
            if (level != 0 and x.kind == .call) if (pg.tree.hole(x.node).call) |call| {
                for (0..call.args.len) |ai| if (!cx.valuePureTotal(call.args.at(@intCast(ai)))) return true;
            };
        }
        return false;
    }

    /// A call context's arguments, evaluated once, and the `let`s of its
    /// root an event's binding kept (`Event.kept`), read under their names.
    const CallArgs = struct { ctx: u32, args: []const m.Expr, lets: []const BoundLet = &.{} };

    /// `let` `k` of the root of context `ctx`, bound to `name`.
    const BoundLet = struct { ctx: u32, k: u32, name: m.Name };

    /// Enter context `ctx` for evaluation, outermost first: the `view` with
    /// the model, then each eager arm. Returns how many arms were entered.
    fn enter(pg: *Page, blk: m.Block, ctx: u32, saved: ?*std.ArrayList(CallArgs), reads: []const m.Value.Index) m.Error!u32 {
        var chain: std.ArrayList(u32) = .empty;
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) try chain.insert(pg.a(), 0, c);
        if (pg.piece) {
            try pg.cx.pieceViewEnter(blk, try pg.viewArgs());
        } else try pg.cx.programViewEnter(blk, try pg.modelRef());
        // Each level's `let`s that `reads`, or a call's arguments, read,
        // bound as soon as the level is entered, in its own declaration: an
        // argument of a deeper call may read them (D-d; §8.2, amended
        // 2026-11-23).
        try pg.bindLets(blk, pg.ctxs.items[0].root, try pg.levelValues(ctx, reads, 0));
        for (chain.items[1..]) |c| {
            const x = pg.ctxs.items[c];
            switch (x.kind) {
                .arm => {
                    try pg.cx.programBranchEager(x.node, x.arm);
                    try pg.bindLets(blk, x.root, try pg.levelValues(ctx, reads, c));
                },
                .call => {
                    // A binding function may enter a helper again through a
                    // nested arm. Rebind its parameters each time, but evaluate
                    // effectful arguments only at the first entry of this call
                    // context. Sibling calls have distinct context IDs.
                    const entry: ?CallArgs = if (saved) |entries| for (entries.items) |e| {
                        if (e.ctx == c) break e;
                    } else null else null;
                    const cached: ?[]const m.Expr = if (entry) |e| e.args else null;
                    const args = cached orelse args: {
                        var unsafe = false;
                        // The call's arguments are values of the enclosing root.
                        if (pg.tree.hole(x.node).call) |call| {
                            const vs = try pg.a().alloc(m.Value.Index, call.args.len);
                            for (vs, 0..) |*v, i| {
                                v.* = call.args.at(@intCast(i));
                                unsafe = unsafe or !pg.cx.valuePureTotal(v.*);
                            }
                            try pg.cx.rootValues(blk, pg.ctxs.items[x.parent.?].root, vs);
                        }
                        const evaluated = try pg.cx.programInlineArgs(blk, x.node);
                        if (saved) |entries| if (unsafe) {
                            const bound = try pg.a().alloc(m.Expr, evaluated.len);
                            for (evaluated, bound) |value, *name| {
                                const n = try pg.cx.fresh("arg");
                                if (pg.chunk_outer) |outer| {
                                    try pg.cx.js.let(outer, n, null);
                                    try pg.cx.js.assign(blk, try pg.cx.js.name(n), value);
                                } else try pg.cx.js.constant(blk, n, value);
                                name.* = try pg.cx.js.name(n);
                            }
                            try entries.append(pg.a(), .{ .ctx = c, .args = bound });
                            break :args bound;
                        };
                        break :args evaluated;
                    };
                    try pg.cx.programInlineEnter(blk, x.node, args, false);
                    // The `let`s the event's binding kept are read as it
                    // bound them, never evaluated at the event.
                    try pg.bindLetsWith(blk, x.root, try pg.levelValues(ctx, reads, c), .{ .kept = if (entry) |e| e.lets else &.{} });
                },
            }
        }
        return @intCast(chain.items.len - 1);
    }

    /// The roots of context `ctx` and every context around it, outermost
    /// first: each has `let`s a binding of `ctx` may read (D-d), a view
    /// helper's among them (§8.4).
    fn chainRoots(pg: *Page, ctx: u32) m.Error![]const m.Root.Index {
        var out: std.ArrayList(m.Root.Index) = .empty;
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) try out.insert(pg.a(), 0, pg.ctxs.items[c].root);
        return out.items;
    }

    /// The helper call whose declaration `ctx`'s values are written in: the
    /// nearest call context on its path, itself included; null for the
    /// unit's own (the `view`'s, or a piece's function's). An arm is written
    /// in its branch's declaration.
    fn declOf(pg: *const Page, ctx: u32) ?u32 {
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            if (c != 0 and pg.ctxs.items[c].kind == .call) return c;
        }
        return null;
    }

    /// Of `reads`, the values of context `ctx`, and the arguments of the
    /// calls on its path, those written in the declaration of `level`, a
    /// context on that path: what may read `level`'s root's `let`s. A value
    /// of another declaration names its locals by other numbers, so testing
    /// it against this root's `let`s would match a local it does not read.
    fn levelValues(pg: *Page, ctx: u32, reads: []const m.Value.Index, level: u32) m.Error![]const m.Value.Index {
        // A helper's branch's call has no root of its own (`Ctx.bare`).
        if (pg.ctxs.items[level].bare) return &.{};
        const decl = pg.declOf(level);
        var out: std.ArrayList(m.Value.Index) = .empty;
        if (pg.declOf(ctx) == decl) try out.appendSlice(pg.a(), reads);
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            const x = pg.ctxs.items[c];
            if (c == 0 or x.kind != .call or pg.declOf(x.parent.?) != decl) continue;
            const call = pg.tree.hole(x.node).call orelse continue;
            for (0..call.args.len) |i| try out.append(pg.a(), call.args.at(@intCast(i)));
        }
        return out.items;
    }

    fn leave(pg: *Page, arms: u32) void {
        for (0..arms) |_| pg.cx.programInlineLeave();
        pg.cx.programViewLeave();
    }

    /// The arguments of a piece's function, each read from its holder
    /// (`cx.pieceRootArg`): what `pieceViewEnter` binds its parameters to.
    fn viewArgs(pg: *Page) m.Error![]const m.Expr {
        const args = try pg.a().alloc(m.Expr, pg.holders.len);
        for (args, pg.holders, 0..) |*x, h, k| x.* = try pg.cx.pieceRootArg(@intCast(k), try pg.cx.js.name(h));
        return args;
    }

    /// The program's model: its cell's one slot when it has one
    /// (`cx.programModelCell`), else its local.
    fn modelRef(pg: *Page) m.Error!m.Expr {
        const js = pg.cx.js;
        if (pg.cell) |c| return js.index(try js.name(c), try js.number("0"));
        return js.name(pg.model);
    }

    /// Bucket `ref` of the program's table: this piece's own row's, or the
    /// table's, written `row[b]` or `table[r][b]`.
    fn bucketExpr(pg: *Page, at: m.Program.BucketRef) m.Error!m.Expr {
        const js = pg.cx.js;
        const b = try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{at.bucket}));
        if (pg.piece and pg.row != null and pg.row.? == at.row) {
            pg.used_own = true;
            return js.index(try js.name(pg.own.?), b);
        }
        pg.used_table = true;
        // A bucket exists only in a table the program made: no plan names one
        // for a program with no row.
        std.debug.assert(pg.piece or pg.cx.programRows().len != 0);
        const row = try js.index(try js.name(pg.table.?), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{at.row})));
        return js.index(row, b);
    }

    /// `refs`, sorted and each once, as one expression when they are every
    /// bucket of one row — the row itself — or every bucket of every row of
    /// the program's table — `table.flat()`; null otherwise.
    fn wholeRows(pg: *Page, refs: []const m.Program.BucketRef) m.Error!?m.Expr {
        const js = pg.cx.js;
        const rows = pg.cx.programRows();
        const first = refs[0].row;
        if (refs[refs.len - 1].row == first and refs.len == rows[first]) {
            if (pg.piece and pg.row != null and pg.row.? == first) {
                pg.used_own = true;
                return try js.name(pg.own.?);
            }
            if (pg.table == null) return null;
            pg.used_table = true;
            return try js.index(try js.name(pg.table.?), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{first})));
        }
        var total: usize = 0;
        for (rows) |n| total += n;
        if (refs.len != total or pg.table == null) return null;
        pg.used_table = true;
        return try js.call(try js.member(try js.name(pg.table.?), "flat"), &.{});
    }

    /// The buckets binding function `f` reads: those of each read set it is
    /// in, sorted, each once.
    fn functionBuckets(pg: *Page, f: *const Function) m.Error![]const m.Program.BucketRef {
        var out: std.ArrayList(m.Program.BucketRef) = .empty;
        for (f.groups) |g| try addRefs(pg.a(), &out, pg.cx.groupBuckets(g));
        std.mem.sort(m.Program.BucketRef, out.items, {}, refLess);
        return out.items;
    }

    /// The buckets a handler runs to write control `w` back, whose binding
    /// function is `f`: `f` is in each bucket of what it reads, so those of
    /// the value's own read sets run it, and not the other bindings of what
    /// its `type` reads. All of `f`'s when the value's own have none.
    fn controlBuckets(pg: *Page, w: Write, f: *const Function) m.Error![]const m.Program.BucketRef {
        if (w.own_groups.len != 0) {
            const own = try pg.functionBuckets(&.{ .groups = w.own_groups });
            if (own.len != 0) return own;
        }
        return pg.functionBuckets(f);
    }

    /// Binding function `f` made a binding entry into `blk` (§8.4, amended
    /// 2026-10-22): the runtime's `entry` gives it its ordinal and adds it to
    /// each bucket of what it reads. One that reads no bucket runs in the
    /// first pass alone; a value hole that reads nothing is set again by
    /// every handler (`value_rerun`; §8.3, amended 2026-12-11).
    fn writeEntry(pg: *Page, blk: m.Block, f: *const Function) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const fbody = try js.block();
        const refs = try pg.functionBuckets(f);
        const again_too = refs.len == 0 and pg.mayShowControl(f);
        pg.keep_value = again_too;
        defer pg.keep_value = false;
        try pg.writeFunction(fbody, f);
        if (again_too) {
            const rerun = pg.value_rerun orelse made: {
                const n = try cx.fresh("rerun");
                try js.constant(blk, n, try js.array(&.{}));
                pg.value_rerun = n;
                break :made n;
            };
            // The first pass shows it; each handler sets its blocks again
            // with the value they show, which reads nothing and so is not
            // evaluated again (§8.3, amended 2026-12-11).
            try js.expression(blk, try js.call(try js.name(try cx.runtime("entry")), &.{ try js.arrow(&.{}, fbody), try js.array(&.{}) }));
            const again = try js.block();
            switch (pg.writes.items[f.writes.items[0]].what) {
                .value => |i| try js.expression(again, try js.call(try js.name(try cx.runtime("valueAgain")), &.{try js.name(pg.values.items[i].state)})),
                .region => |i| try js.expression(again, try js.call(try js.name(try cx.runtime("armAgain")), &.{try js.name(pg.regions.items[i].state)})),
                else => unreachable,
            }
            try js.expression(blk, try js.call(try js.member(try js.name(rerun), "push"), &.{try js.arrow(&.{}, again)}));
            return;
        }
        // One bucket, or an array of the buckets: `entry` adds `f` to each.
        const buckets = if (refs.len == 0) try js.array(&.{}) else if (refs.len == 1) try pg.bucketExpr(refs[0]) else array: {
            const list = try pg.a().alloc(m.Expr, refs.len);
            for (list, refs) |*x, b| x.* = try pg.bucketExpr(b);
            break :array try js.array(list);
        };
        try js.expression(blk, try js.call(try js.name(try cx.runtime("entry")), &.{ try js.arrow(&.{}, fbody), buckets }));
    }

    /// Whether binding function `f` is a value hole, whose blocks may show a
    /// control and whose kinds the page cannot see, or a branch region an
    /// arm of which holds a control (§8.3, amended 2026-12-11). Not in a
    /// piece, whose handlers are its program's.
    fn mayShowControl(pg: *Page, f: *const Function) bool {
        if (pg.piece or f.kind != .writes or f.writes.items.len == 0) return false;
        return switch (pg.writes.items[f.writes.items[0]].what) {
            .value => true,
            .region => |i| for (pg.regions.items[i].arms) |x| {
                if (x) |arm| if (arm.plan.stateful) break true;
            } else false,
            else => false,
        };
    }

    /// A write pass of `refs` into `blk`: the runtime's `pass` of one
    /// bucket, `passes` of several, nothing for none.
    fn writePass(pg: *Page, blk: m.Block, refs: []const m.Program.BucketRef) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        if (refs.len == 0) return;
        if (refs.len == 1) return js.expression(blk, try js.call(try js.name(try cx.runtime("pass")), &.{try pg.bucketExpr(refs[0])}));
        // Every bucket of one row is that row, an array of buckets, and every
        // bucket of every row is the table's rows flattened (§8.4, amended
        // 2026-10-23, #896): the same buckets, without a list of them all.
        if (try pg.wholeRows(refs)) |whole| return js.expression(blk, try js.call(try js.name(try cx.runtime("passes")), &.{whole}));
        const list = try pg.a().alloc(m.Expr, refs.len);
        for (list, refs) |*x, b| x.* = try pg.bucketExpr(b);
        try js.expression(blk, try js.call(try js.name(try cx.runtime("passes")), &.{try js.array(list)}));
    }

    /// Key `k`'s constant values of controls, written back after its pass
    /// in document order (§8.3, amended 2026-12-11): `prop` writes one only
    /// where the control no longer shows it.
    fn writeConstantControls(pg: *Page, blk: m.Block, k: u32) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        // The value holes that read nothing: no key's pass reaches them
        // (`writeEntry`).
        if (pg.value_rerun) |rerun| try js.expression(blk, try js.call(try js.name(try cx.runtime("pass")), &.{try js.name(rerun)}));
        if (pg.constant_controls.len == 0) return;
        const writes = pg.constant_controls[k].items;
        // Document order: a write's index is its place in the walk.
        std.mem.sort(u32, writes, {}, std.sort.asc(u32));
        for (writes) |wi| {
            const w = pg.writes.items[wi];
            const x = w.what.prop;
            const value = try constantValue(pg, x.value.literal);
            const node = try pg.writeNode(w);
            if (x.key) |key| {
                try js.expression(blk, try js.call(try js.name(try cx.runtime("prop")), &.{ node, value, try js.string(key) }));
            } else try js.expression(blk, try js.call(try js.name(try cx.runtime("prop")), &.{ node, value }));
        }
    }

    /// Root `r`'s `let`s that `values` read, directly or through a later
    /// `let`, evaluated into `blk` and read under their names (D-d).
    fn bindLets(pg: *Page, blk: m.Block, r: m.Root.Index, values: []const m.Value.Index) m.Error!void {
        return pg.bindLetsWith(blk, r, values, .{});
    }

    /// What `bindLetsWith` does besides `bindLets`'s work.
    const LetBinding = struct {
        /// `let`s an event's binding kept (`Event.kept`): bound to their
        /// names, neither evaluated nor a reason to evaluate what they read.
        kept: []const BoundLet = &.{},
        /// `let`s to bind whether or not `values` read them.
        force: []const u32 = &.{},
        /// Where each `let` evaluated here is recorded, as of context `ctx`.
        out: ?*std.ArrayList(BoundLet) = null,
        ctx: u32 = 0,
    };

    /// `bindLets`, with `how`'s kept, forced and recorded `let`s.
    fn bindLetsWith(pg: *Page, blk: m.Block, r: m.Root.Index, values: []const m.Value.Index, how: LetBinding) m.Error!void {
        const cx = pg.cx;
        const lets = pg.tree.root(r).lets;
        const needed = try pg.neededLetsWith(r, values, how.kept, how.force);
        for (0..lets.len) |kk| {
            if (!needed[kk]) continue;
            if (pg.memoOf(r, @intCast(kk))) {
                try cx.bindLet(r, @intCast(kk), pg.memo[kk].?);
                continue;
            }
            if (keptLet(how.kept, @intCast(kk))) |name| {
                try cx.bindLet(r, @intCast(kk), name);
                continue;
            }
            const lv = lets.at(@intCast(kk));
            try cx.rootValues(blk, r, &.{lv});
            const n = try cx.fresh("let");
            try cx.js.constant(blk, n, try cx.value(lv));
            try cx.bindLet(r, @intCast(kk), n);
            if (how.out) |out| try out.append(pg.a(), .{ .ctx = how.ctx, .k = @intCast(kk), .name = n });
        }
    }

    fn keptLet(kept: []const BoundLet, k: u32) ?m.Name {
        for (kept) |b| if (b.k == k) return b.name;
        return null;
    }

    /// Which of root `r`'s `let`s `values` read, directly or through a
    /// later `let`.
    fn neededLets(pg: *Page, r: m.Root.Index, values: []const m.Value.Index) m.Error![]bool {
        return pg.neededLetsWith(r, values, &.{}, &.{});
    }

    /// `neededLets`, with the `let`s of `force` needed too, and those of
    /// `kept` read as an event's binding kept them.
    fn neededLetsWith(pg: *Page, r: m.Root.Index, values: []const m.Value.Index, kept: []const BoundLet, force: []const u32) m.Error![]bool {
        const cx = pg.cx;
        const lets = pg.tree.root(r).lets;
        const needed = try pg.a().alloc(bool, lets.len);
        @memset(needed, false);
        for (force) |k| needed[k] = true;
        var k = lets.len;
        while (k > 0) {
            k -= 1;
            if (needed[k]) continue;
            for (values) |v| if (try pg.readsLet(r, @intCast(k), v)) {
                needed[k] = true;
                break;
            };
            if (needed[k]) continue;
            // A memo node's `let` is read from its slot: what it reads is
            // its entry's to evaluate (§8.2, amended 2026-11-23). So is a
            // kept one from the event's binding.
            for (k + 1..lets.len) |j| if (needed[j] and !pg.memoOf(r, @intCast(j)) and keptLet(kept, @intCast(j)) == null and cx.valueReadsLet(r, @intCast(k), lets.at(@intCast(j)))) {
                needed[k] = true;
                break;
            };
        }
        return needed;
    }

    /// Whether value `v`, of any root of the page, reads `let` `k` of root
    /// `r`. A `let` of the `view`'s root that one plain write alone reads
    /// (`letUse`'s `one_site`) is read, of the root's own values (a row's
    /// captures and inputs among them), by exactly the values the tree names
    /// (`Tree.letReaders`), and by a hole's call whose argument is one of
    /// them, which the tree's readers leave out for its arguments; a `let`
    /// of the root reads it as the compiler says (`valueReadsLet`, exact for
    /// a `let`); and a value of another root never does, since a read there
    /// makes a value of the root at a site that is not plain read it
    /// (`movedLets`). So no other binding function reads it, it is no memo
    /// node, and `keeps_let` says it is not kept. Every other `let` is asked
    /// of the compiler, which may answer yes for a value it cannot see into,
    /// a row's capture or a path (#3256).
    fn readsLet(pg: *Page, r: m.Root.Index, k: u32, v: m.Value.Index) m.Error!bool {
        if (!pg.memoRoot(r) or try pg.letUseOf(r, k) != .one_site) return pg.cx.valueReadsLet(r, k, v);
        const root_ = pg.tree.root(r);
        const at = @backingInt(v);
        if (at >= root_.lets.start and at < root_.lets.start + root_.lets.len) return pg.cx.valueReadsLet(r, k, v);
        const own = at >= root_.values.start and at < root_.values.start + root_.values.len;
        if (!own) return false;
        if (pg.view_let_readers[k] == null) {
            // The tree's readers, and each hole's call one of them is an
            // argument of: worked out once for each `let`.
            var set: std.AutoHashMapUnmanaged(m.Value.Index, void) = .empty;
            const readers = pg.tree.letReaders(root_.lets.at(k)).?;
            for (readers) |x| try set.put(pg.a(), x, {});
            for (pg.tree.holes) |h| if (h.call) |call| {
                for (0..call.args.len) |i| if (set.contains(call.args.at(@intCast(i)))) {
                    try set.put(pg.a(), h.value, {});
                    break;
                };
            };
            pg.view_let_readers[k] = set;
        }
        return pg.view_let_readers[k].?.contains(v);
    }

    /// `letUse` of `let` `k` of root `r`, worked out once for each `let`
    /// of the view's root: `letUse` walks the root's markup, and
    /// `readsLet` and `memos` ask it of every value.
    fn letUseOf(pg: *Page, r: m.Root.Index, k: u32) m.Error!LetUse {
        if (!pg.memoRoot(r)) return letUse(pg.tree, r, k);
        if (pg.view_let_use.len == 0) {
            const n = pg.tree.root(r).lets.len;
            const uses = try pg.a().alloc(LetUse, n);
            for (uses, 0..) |*u, i| u.* = letUse(pg.tree, r, @intCast(i));
            pg.view_let_use = uses;
            pg.view_let_readers = try pg.a().alloc(?std.AutoHashMapUnmanaged(m.Value.Index, void), n);
            @memset(pg.view_let_readers, null);
        }
        if (k >= pg.view_let_use.len) return letUse(pg.tree, r, k);
        return pg.view_let_use[k];
    }

    /// Whether root `r` is the one whose `let`s may be memo nodes: the
    /// program's own `view` root (`memoOf`).
    fn memoRoot(pg: *const Page, r: m.Root.Index) bool {
        return !pg.piece and !pg.rootless and r == pg.index;
    }

    /// A binding function's writes split by the context each is in: the
    /// contexts in the order of their first write, and each one's writes
    /// in the function's order. One pass with a map, so a function of many
    /// writes in many contexts (a page of many helper calls) costs time
    /// linear in its writes, not their product (#3280).
    const ByContext = struct { order: []const u32, writes: []const []const u32 };

    fn byContext(pg: *Page, f: *const Function) m.Error!ByContext {
        var at: std.AutoHashMapUnmanaged(u32, u32) = .empty;
        var order: std.ArrayList(u32) = .empty;
        var lists: std.ArrayList(std.ArrayList(u32)) = .empty;
        for (f.writes.items) |wi| {
            const gop = try at.getOrPut(pg.a(), pg.writes.items[wi].ctx);
            if (!gop.found_existing) {
                gop.value_ptr.* = @intCast(order.items.len);
                try order.append(pg.a(), pg.writes.items[wi].ctx);
                try lists.append(pg.a(), .empty);
            }
            try lists.items[gop.value_ptr.*].append(pg.a(), wi);
        }
        const writes = try pg.a().alloc([]const u32, lists.items.len);
        for (writes, lists.items) |*w, l| w.* = l.items;
        return .{ .order = order.items, .writes = writes };
    }

    /// What a binding function reads in one context, whose writes there are
    /// `writes` (`byContext`): each `when`'s branch value, which picks its
    /// arm, then its writes' values, which are appended to `values` too.
    fn functionReads(pg: *Page, writes: []const u32, values: *std.ArrayList(m.Value.Index)) m.Error![]const m.Value.Index {
        var reads: std.ArrayList(m.Value.Index) = .empty;
        for (writes) |wi| {
            const w = pg.writes.items[wi];
            switch (w.what) {
                .text => |parts| for (parts) |part| switch (part) {
                    .value => |v| try values.append(pg.a(), v),
                    else => {},
                },
                .prop => |x| switch (x.value) {
                    .value => |v| try values.append(pg.a(), v),
                    .text, .literal => {},
                },
                .event => {},
                .rows => |i| {
                    try pg.forValues(pg.fors.items[i].node, values);
                    if (pg.tree.for_(pg.fors.items[i].node).fallback) |fb| try reads.append(pg.a(), fb);
                },
                .entry => |x| {
                    try values.append(pg.a(), x.value);
                    try values.appendSlice(pg.a(), x.parts);
                },
                .when => |x| try reads.append(pg.a(), pg.tree.hole(x.node).value),
                .observe => |n| try reads.append(pg.a(), pg.tree.hole(n).value),
                .region => |i| if (pg.regions.items[i].node != .none) try pg.regionReads(pg.regions.items[i].node, pg.regions.items[i].arms, &reads),
                .value => |i| try pg.valueReads(pg.values.items[i].node, &reads),
            }
        }
        try reads.appendSlice(pg.a(), values.items);
        return reads.items;
    }

    /// D-d, as built: a `let` is evaluated in each binding function that
    /// reads it, directly or through another `let`, so one that two
    /// functions read would run twice in a pass that calls both — a
    /// `Debug.log` in it would log twice. That is a memo node, S3's (§8.2).
    /// A view helper's argument that may have an effect (`valueSafe`) is
    /// evaluated by each binding function that enters the call's context,
    /// and by none when no write is in it: it must be exactly one, as a
    /// `let` must (`letsOnce`), or the effect runs another number of times
    /// than a pass of the program runs it (#436's review).
    fn argsOnce(pg: *Page) m.Error!void {
        for (pg.ctxs.items, 0..) |x, ci| {
            if (x.kind != .call) continue;
            const call = pg.tree.hole(x.node).call orelse continue;
            var safe = true;
            var effect = false;
            for (0..call.args.len) |i| {
                const arg = call.args.at(@intCast(i));
                if (pg.cx.valueSafe(arg)) continue;
                safe = false;
                if (pg.cx.valueMayHaveEffect(arg)) effect = true;
            }
            if (safe) continue;
            var entering: u32 = 0;
            for (pg.functions.items) |*f| {
                var enters = false;
                for (f.writes.items) |wi| {
                    var at: ?u32 = pg.writes.items[wi].ctx;
                    while (at) |c| : (at = pg.ctxs.items[c].parent) {
                        if (c == ci) enters = true;
                    }
                }
                if (enters) entering += 1;
            }
            // An argument with no effect that is not proven total — it may
            // edit in place a list or a record it made, or not end — may be
            // evaluated by several functions: each evaluation makes and
            // edits its own, a write of a kept value is the ownership
            // checker's refusal, and the first meets a crash or a hang
            // where the program meets it. By none it may not: that would
            // drop the crash or the hang (§8.4, amended 2026-12-31, #3467).
            if (!effect and entering > 1) continue;
            if (entering != 1) return limit(pg.cx, x.node, "an argument of this function call may have an effect, and `browser-inline` evaluates a call written in place in each binding function that reads it (§8.4); one that several functions read, or none, is a memo node, which slice S3 brings");
        }
    }

    /// Whether `let` `k` of root `r` is a memo node: the view root's, read
    /// from its slot (§8.2, amended 2026-11-23).
    fn memoOf(pg: *const Page, r: m.Root.Index, k: u32) bool {
        return !pg.piece and r == pg.index and k < pg.memo_mask.len and pg.memo_mask[k];
    }

    /// The view root's `let`s several binding functions read, directly or
    /// through another `let`, made memo nodes, and the view's statements:
    /// each an entry of its own before every other (§8.2, amended
    /// 2026-11-23). A `let` a memo node's value reads is read by that node
    /// too, so the set grows until no `let` outside it has two readers.
    fn memos(pg: *Page) m.Error!void {
        if (pg.piece) return;
        // A `view` whose body is a branch has no root whose `let`s could be
        // memo nodes (`programViewEnter` binds them), only its statements
        // (§8.2, amended 2026-11-23).
        if (pg.rootless) {
            // A `view` computed as one value — a call, or a branch with an
            // arm computed at run time — has one entry that enters it; its
            // statements would be a second, which binds its `let`s again
            // and was never written (§8.2, amended 2026-12-11).
            if (pg.value_view and pg.statements != null) return pg.cx.programReport(.view, .not_implemented,
                \\A limit of the compiler: `browser-inline` does not compile a statement — `_ = …`, a `⊤`
                \\line — in a `view` whose markup is computed when the page runs yet
                \\(`docs/design/browser-inline.md` §8.2; §5, class 1). Write the markup in place in the
                \\`view`'s arms, or drop the statement.
            );
            var front: std.ArrayList(Function) = .empty;
            // Its `let`s that may have an effect — `Debug`'s alone, the
            // compiler refuses any other — computed once per pass, in an
            // entry of their own before every entry that enters the `view`,
            // in each pass of any of them; every other entry reads their
            // slots (§8.2, amended 2026-12-11).
            if (!pg.value_view and try pg.cx.programViewLetSlots(pg.body)) {
                if (pg.pieces.items.len != 0) return later(pg.cx, pg.tree.root(pg.index).node, "another module's markup in a `view` whose body is an `if` or a `case` with a `let` that may have an effect");
                var all: std.ArrayList(u32) = .empty;
                for (pg.functions.items) |f| try all.appendSlice(pg.a(), f.groups);
                if (pg.statements) |groups| try all.appendSlice(pg.a(), groups);
                try front.append(pg.a(), .{ .groups = try sorted(pg.a(), all.items), .kind = .view_lets });
            }
            if (pg.statements) |groups| try front.append(pg.a(), .{ .groups = try sorted(pg.a(), groups), .kind = .statements });
            if (front.items.len != 0) try pg.functions.insertSlice(pg.a(), 0, front.items);
            return;
        }
        const cx = pg.cx;
        const js = cx.js;
        const r = pg.index;
        const lets = pg.tree.root(r).lets;
        pg.memo = try pg.a().alloc(?m.Name, lets.len);
        @memset(pg.memo, null);
        const mask = try pg.a().alloc(bool, lets.len);
        @memset(mask, false);
        pg.memo_mask = mask;
        // A `let` an event's handler value reads — or an argument of a call
        // the event is in — is a memo node whoever else reads it: the handler
        // takes the value the last pass computed, as the page shows it, and
        // evaluates nothing of the `let` at the event.
        for (pg.events.items) |ev| {
            if (ev.item.value.kind != .dynamic) continue;
            const vals = try pg.levelValues(ev.ctx, &.{ev.item.value.dynamic.?}, 0);
            for (mask, 0..) |*is, k| {
                for (vals) |v| if (try pg.letUseOf(r, @intCast(k)) == .shared and try pg.readsLet(r, @intCast(k), v)) {
                    is.* = true;
                };
            }
        }
        // So is one a branch region reads (§8.2, amended 2026-11-23): the
        // region evaluates its value at every pass of the whole value's read
        // set, and the `let` is computed only when what it reads is written.
        for (pg.writes.items) |w| if (w.what == .region) {
            const u = pg.regions.items[w.what.region];
            if (u.node == .none) continue;
            var region_reads: std.ArrayList(m.Value.Index) = .empty;
            try pg.regionReads(u.node, u.arms, &region_reads);
            const vals = try pg.levelValues(w.ctx, region_reads.items, 0);
            for (mask, 0..) |*is, k| {
                for (vals) |v| if (try pg.letUseOf(r, @intCast(k)) == .shared and try pg.readsLet(r, @intCast(k), v)) {
                    is.* = true;
                };
            }
        };
        const readers = try pg.a().alloc(u32, lets.len);
        // A reader is a context a binding function enters: one function that
        // writes in two contexts evaluates its `let`s once in each, so two
        // count. Only the values written in the `view`'s own declaration
        // read its `let`s (`levelValues`).
        const by_context = try pg.a().alloc(ByContext, if (lets.len != 0) pg.functions.items.len else 0);
        if (lets.len != 0) {
            for (by_context, pg.functions.items) |*b, *f| b.* = try pg.byContext(f);
        }
        while (lets.len != 0) {
            @memset(readers, 0);
            for (by_context) |b| {
                for (b.order, b.writes) |ctx, writes| {
                    var values: std.ArrayList(m.Value.Index) = .empty;
                    const reads = try pg.functionReads(writes, &values);
                    for (try pg.neededLets(r, try pg.levelValues(ctx, reads, 0)), readers) |yes, *n| n.* += @intFromBool(yes);
                }
            }
            for (mask, 0..) |is, k| if (is) {
                for (try pg.neededLets(r, &.{lets.at(@intCast(k))}), readers) |yes, *n| n.* += @intFromBool(yes);
            };
            var grew = false;
            for (mask, readers, 0..) |*is, n, k| if (!is.* and n > 1 and try pg.letUseOf(r, @intCast(k)) == .shared) {
                is.* = true;
                grew = true;
            };
            if (!grew) break;
        }
        var front: std.ArrayList(Function) = .empty;
        if (pg.statements) |groups| try front.append(pg.a(), .{ .groups = try sorted(pg.a(), groups), .kind = .statements });
        for (mask, 0..) |is, k| if (is) {
            const facts = cx.programLet(r, @intCast(k));
            if (facts.group == std.math.maxInt(u32)) return limit(cx, pg.tree.root(r).node, "the write-set pass gave no read set for a `let` of this `view` that several binding functions read, and `browser-inline` computes such a `let` again when what it reads is written");
            // `keeps_let` says so of it: the checker reads it as kept. Only
            // a `let` `letUse` calls `shared` is ever marked, so this holds
            // by construction (#3256).
            if (std.debug.runtime_safety) std.debug.assert(keepsSharedLet(pg.tree, r, @intCast(k)));
            const slot = try cx.fresh("memo");
            try js.let(pg.body, slot, null);
            pg.memo[k] = slot;
            try front.append(pg.a(), .{ .groups = try sorted(pg.a(), &.{facts.group}), .kind = .memo, .memo = @intCast(k) });
        };
        if (front.items.len == 0) return;
        try pg.functions.insertSlice(pg.a(), 0, front.items);
    }

    fn letsOnce(pg: *Page) m.Error!void {
        if (pg.value_view) return;
        var seen: std.AutoHashMapUnmanaged(u64, u32) = .empty;
        // Which function reads `let` `k` of context `c`'s root, by `c`: a
        // `let` an event's binding keeps (`Event.kept`) is that function's
        // read too, and no other function may read it in that context.
        var at_ctx: std.AutoHashMapUnmanaged(u64, u32) = .empty;
        for (pg.functions.items, 0..) |*f, fi| {
            const b = try pg.byContext(f);
            for (b.order, b.writes) |ctx, writes| {
                var values: std.ArrayList(m.Value.Index) = .empty;
                const reads = try pg.functionReads(writes, &values);
                var chain: std.ArrayList(u32) = .empty;
                var at: ?u32 = ctx;
                while (at) |c| : (at = pg.ctxs.items[c].parent) try chain.append(pg.a(), c);
                for (chain.items) |level| {
                    const r = pg.ctxs.items[level].root;
                    const needed = try pg.neededLets(r, try pg.levelValues(ctx, reads, level));
                    for (needed, 0..) |yes, k| {
                        if (!yes) continue;
                        if (pg.memoOf(r, @intCast(k))) continue;
                        const key = (@as(u64, @backingInt(r)) << 32) | k;
                        const gop = try seen.getOrPut(pg.a(), key);
                        if (gop.found_existing and gop.value_ptr.* != fi) return limit(pg.cx, pg.tree.root(r).node, "a `let` of this `view` is read by several binding functions, directly or through another `let`, and `browser-inline` computes a `let` in each function that reads it (D-d); one several read is a memo node, which slice S3 brings");
                        gop.value_ptr.* = @intCast(fi);
                        const there = try at_ctx.getOrPut(pg.a(), (@as(u64, level) << 32) | k);
                        if (there.found_existing and there.value_ptr.* != fi) there.value_ptr.* = std.math.maxInt(u32) else there.value_ptr.* = @intCast(fi);
                    }
                }
            }
        }
        // A kept `let` that another function reads too, or that two
        // functions keep, would run twice per render: it is not kept, and
        // the listener evaluates it at the event, as before (#3246).
        var kept: std.AutoHashMapUnmanaged(u64, u32) = .empty;
        var twice: std.AutoHashMapUnmanaged(u64, void) = .empty;
        for (pg.functions.items, 0..) |f, fi| for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            if (w.what != .event) continue;
            const ev = pg.events.items[w.what.event];
            for (ev.captures, ev.kept) |c, lets| for (lets) |k| {
                const key = (@as(u64, c) << 32) | k;
                const other = if (at_ctx.get(key)) |g| g != fi else false;
                const gop = try kept.getOrPut(pg.a(), key);
                if (other or (gop.found_existing and gop.value_ptr.* != fi)) try twice.put(pg.a(), key, {});
                gop.value_ptr.* = @intCast(fi);
            };
        };
        if (twice.count() == 0) return;
        // Nor one that reads such a `let`, directly or through another:
        // the event's binding would evaluate that one for it.
        var changed = true;
        while (changed) {
            changed = false;
            for (pg.events.items) |ev| for (ev.captures, ev.kept) |c, lets| for (lets) |k| {
                if (twice.contains((@as(u64, c) << 32) | k)) continue;
                const r = pg.ctxs.items[c].root;
                const needed = try pg.neededLets(r, &.{pg.tree.root(r).lets.at(k)});
                for (needed, 0..) |yes, j| if (yes and twice.contains((@as(u64, c) << 32) | j)) {
                    try twice.put(pg.a(), (@as(u64, c) << 32) | k, {});
                    changed = true;
                    break;
                };
            };
        }
        for (pg.events.items) |*ev| {
            const out = try pg.a().alloc([]const u32, ev.kept.len);
            for (ev.captures, ev.kept, out) |c, lets, *o| {
                var keep: std.ArrayList(u32) = .empty;
                for (lets) |k| if (!twice.contains((@as(u64, c) << 32) | k)) try keep.append(pg.a(), k);
                o.* = keep.items;
            }
            ev.kept = out;
        }
    }

    const PreparedWrite = struct { value: m.Expr, selected: ?m.Name };
    const PreparedBranch = struct { ctx: u32, node: m.Node.Index, name: m.Name };

    /// Invocation-local preparation, before any DOM write. Contexts are
    /// entered once, in document order; a selected arm owns its effects.
    /// Only temporary names escape a guarded block, never memo state.
    const Preparation = struct {
        pg: *Page,
        f: *const Function,
        declarations: m.Block,
        /// Per context of the function's writes, and each one above it,
        /// its first write in the function (`writePrepared`). A dense
        /// array per function, and a walk of every context of the page,
        /// made a page of many prepared functions quadratic in its
        /// contexts (#3280).
        first: std.AutoHashMapUnmanaged(u32, u32) = .empty,
        /// The keys of `first`, ascending.
        ctxs: []const u32 = &.{},
        writes: std.AutoHashMapUnmanaged(u32, PreparedWrite) = .empty,
        branches: std.ArrayList(PreparedBranch) = .empty,
        reads: std.ArrayList(m.Value.Index) = .empty,
        call_args: std.ArrayList(CallArgs) = .empty,
        /// Each `let` a context bound, by context: what an event's binding
        /// keeps of them (`Event.kept`).
        bound: std.ArrayList(BoundLet) = .empty,
        /// What `context` reads of the function, gathered once
        /// (`index`): each context's steps in document order, the values
        /// written in each declaration, and the `let`s an event keeps of
        /// each context. Asked of every write for each context, it made the
        /// preparation cubic in the arms a function's writes are in (#3250).
        steps: std.AutoHashMapUnmanaged(u32, std.ArrayList(Step)) = .empty,
        decl_values: std.AutoHashMapUnmanaged(u32, std.ArrayList(m.Value.Index)) = .empty,
        forced: std.AutoHashMapUnmanaged(u32, std.ArrayList(u32)) = .empty,
        /// `defersRows`' answer for each rows write it was asked of.
        defers: std.AutoHashMapUnmanaged(u32, bool) = .empty,

        /// A step of a context, in document order: the first write of a
        /// child context, which prepares that context, or a write of its own.
        const Step = union(enum) { child: u32, write: u32 };

        /// The key of a declaration in `decl_values`: the view's own is
        /// `declOf`'s null.
        fn declKey(decl: ?u32) u32 {
            return decl orelse std.math.maxInt(u32);
        }

        fn appendTo(p: *Preparation, comptime T: type, map: *std.AutoHashMapUnmanaged(u32, std.ArrayList(T)), key: u32, items: []const T) m.Error!void {
            const arena = p.pg.a();
            const slot = try map.getOrPut(arena, key);
            if (!slot.found_existing) slot.value_ptr.* = .empty;
            try slot.value_ptr.appendSlice(arena, items);
        }

        /// `steps`, `decl_values` and `forced`, from `first`: what each
        /// context's preparation walked every write and every context for.
        fn index(p: *Preparation) m.Error!void {
            const pg = p.pg;
            // The child contexts whose first write is each write, in context
            // order: a context and a child interleave in the document.
            var at_first: std.AutoHashMapUnmanaged(u32, std.ArrayList(u32)) = .empty;
            for (p.ctxs) |ci| {
                if (ci == 0 or pg.ctxs.items[ci].parent == null) continue;
                try p.appendTo(u32, &at_first, p.first.get(ci).?, &.{ci});
            }
            for (p.f.writes.items) |wi| {
                if (at_first.get(wi)) |children| for (children.items) |ci| {
                    try p.appendTo(Step, &p.steps, pg.ctxs.items[ci].parent.?, &.{.{ .child = ci }});
                };
                const w = pg.writes.items[wi];
                try p.appendTo(Step, &p.steps, w.ctx, &.{.{ .write = wi }});
                var reads: std.ArrayList(m.Value.Index) = .empty;
                try pg.writeReads(w, &reads);
                try p.appendTo(m.Value.Index, &p.decl_values, declKey(pg.declOf(w.ctx)), reads.items);
                if (w.what == .event) {
                    const ev = pg.events.items[w.what.event];
                    for (ev.captures, ev.kept) |c, lets| try p.appendTo(u32, &p.forced, c, lets);
                }
            }
            for (p.ctxs) |ci| {
                const x = pg.ctxs.items[ci];
                if (ci == 0 or x.kind != .call) continue;
                const call = pg.tree.hole(x.node).call orelse continue;
                const key = declKey(pg.declOf(x.parent.?));
                for (0..call.args.len) |i| try p.appendTo(m.Value.Index, &p.decl_values, key, &.{call.args.at(@intCast(i))});
            }
        }

        fn temporary(p: *Preparation, hint: []const u8) m.Error!m.Name {
            const n = try p.pg.cx.fresh(hint);
            try p.pg.cx.js.let(p.declarations, n, null);
            return n;
        }

        fn branch(p: *Preparation, into: m.Block, ctx: u32, node: m.Node.Index) m.Error!m.Expr {
            const pg = p.pg;
            for (p.branches.items) |b| if (b.ctx == ctx and b.node == node) return pg.cx.js.name(b.name);
            const n = try p.temporary("arm");
            const value = try pg.cx.programBranchArm(into, node);
            try pg.cx.js.assign(into, try pg.cx.js.name(n), value);
            try p.branches.append(pg.a(), .{ .ctx = ctx, .node = node, .name = n });
            return pg.cx.js.name(n);
        }

        fn context(p: *Preparation, ctx: u32, into: m.Block, selected: ?m.Name, outer: ?*std.ArrayList(u32)) m.Error!void {
            const pg = p.pg;
            const cx = pg.cx;
            const js = cx.js;
            const r = pg.ctxs.items[ctx].root;
            // Only the values written in this context's declaration read its
            // root's `let`s (`levelValues`), and those an event of this
            // function keeps of this context's root, which its handler reads
            // (`Event.kept`).
            const vals: []const m.Value.Index = if (p.decl_values.get(declKey(pg.declOf(ctx)))) |v| v.items else &.{};
            const force: []const u32 = if (p.forced.get(ctx)) |v| v.items else &.{};
            if (!pg.ctxs.items[ctx].bare) try pg.bindLetsWith(into, r, vals, .{ .force = force, .out = &p.bound, .ctx = ctx });
            // The rows of a helper's call written in place in this context,
            // made at its end with the context's other values before them
            // (`defersRows`, #3257); a call passes its own on to its context.
            const scope = pg.valuesScope(ctx) == ctx;
            var deferred: std.ArrayList(u32) = .empty;
            // The `For`s of this context, made once its other values are.
            var rows: std.ArrayList(u32) = .empty;
            // A context and a child can interleave in the document. Prepare
            // each write and each child's first write at its original place.
            const steps: []const Step = if (p.steps.get(ctx)) |v| v.items else &.{};
            for (steps) |step| {
                if (step == .child) {
                    const ci = step.child;
                    const child = pg.ctxs.items[ci];
                    switch (child.kind) {
                        .arm => {
                            var body = into;
                            var active = selected;
                            if (pg.guarded_ctx[ci]) {
                                const taken = try p.branch(into, ctx, child.node);
                                const n = try p.temporary("selected");
                                const chosen = if (child.arms > 2) try js.binary(.strict_eq, taken, try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{child.arm}))) else if (child.arm == 0) try js.unary(.not, taken) else taken;
                                try js.assign(into, try js.name(n), chosen);
                                body = try js.block();
                                active = n;
                            }
                            try cx.programBranchEager(child.node, child.arm);
                            defer cx.programInlineLeave();
                            try p.context(@intCast(ci), body, active, null);
                            if (pg.guarded_ctx[ci]) try js.@"if"(into, try js.name(active.?), body, null);
                        },
                        .call => {
                            if (pg.tree.hole(child.node).call) |call| {
                                const args = try pg.a().alloc(m.Value.Index, call.args.len);
                                for (args, 0..) |*v, i| v.* = call.args.at(@intCast(i));
                                try cx.rootValues(into, r, args);
                            }
                            const args = try cx.programInlineArgs(into, child.node);
                            try p.call_args.append(pg.a(), .{ .ctx = @intCast(ci), .args = args });
                            try cx.programInlineEnter(into, child.node, args, false);
                            defer cx.programInlineLeave();
                            try p.context(@intCast(ci), into, selected, if (scope) &deferred else outer);
                        },
                    }
                    continue;
                }
                const wi = step.write;
                const w = pg.writes.items[wi];
                std.debug.assert(w.ctx == ctx);
                const value = switch (w.what) {
                    .text => |parts| value: {
                        var values: std.ArrayList(m.Value.Index) = .empty;
                        for (parts) |part| switch (part) {
                            .value => |v| try values.append(pg.a(), v),
                            else => {},
                        };
                        try cx.rootValues(into, r, values.items);
                        const text = if (parts.len == 1 and parts[0] == .value)
                            try cx.value(parts[0].value)
                        else text: {
                            const tp = try pg.a().alloc(m.TemplatePart, parts.len);
                            for (tp, parts) |*t, part| t.* = switch (part) {
                                .text => |s| .{ .text = s },
                                .value => |v| .{ .expr = try cx.value(v) },
                            };
                            break :text try js.template(tp);
                        };
                        break :value if (w.string) text else try js.template(&.{.{ .expr = text }});
                    },
                    .prop => |x| switch (x.value) {
                        .value => |v| value: {
                            try cx.rootValues(into, r, &.{v});
                            break :value try cx.value(v);
                        },
                        .text => |t| try js.string(t),
                        .literal => |c| try constantValue(pg, c),
                    },
                    .entry => |x| value: {
                        try cx.rootValues(into, r, &.{x.value});
                        try cx.rootValues(into, r, x.parts);
                        break :value try cx.value(x.value);
                    },
                    .event => |ei| try pg.capturedArguments(ei, p.call_args.items, p.bound.items),
                    // A `For`'s own values are prepared where it stands;
                    // its rows, which evaluate the rows' own values as they
                    // are made, are made in the arm's selected block once
                    // the context's other values are (§8.2, *An eager
                    // `when`*, amended 2026-12-26).
                    .rows => |i| {
                        if (std.debug.runtime_safety and selected == null) pg.checkRowsUnguarded(w, i);
                        var own: std.ArrayList(m.Value.Index) = .empty;
                        try pg.forValues(pg.fors.items[i].node, &own);
                        try cx.rootValues(into, r, own.items);
                        try rows.append(pg.a(), wi);
                        try p.writes.put(pg.a(), wi, .{ .value = try js.literal(.undefined), .selected = null });
                        continue;
                    },
                    .observe => |n| try p.branch(into, ctx, n),
                    .region => |i| return pg.regionLater(pg.regions.items[i].node, "a branch region whose binding prepares a guarded arm or a helper argument that may fail"),
                    .value => |i| return later(pg.cx, pg.values.items[i].node, "markup held as a value whose binding prepares a guarded arm or a helper argument that may fail"),
                    .when => |x| value: {
                        const taken = try p.branch(into, ctx, x.node);
                        break :value if (x.arms > 2)
                            try js.binary(.strict_ne, taken, try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{x.shown})))
                        else if (x.shown == 0) taken else try js.unary(.not, taken);
                    },
                };
                const n = try p.temporary("value");
                try js.assign(into, try js.name(n), value);
                try p.writes.put(pg.a(), wi, .{ .value = try js.name(n), .selected = selected });
            }
            // The rows, after the context's other values and its child
            // contexts (§8.2, *An eager `when`*, amended 2026-12-26): a
            // value of it that throws stops the pass before them. A helper's
            // call written in place hands its rows to its context when a
            // later value of that context's markup may throw or log
            // (`defersRows`); the context makes them with its own, in
            // document order, the call entered again (amended 2026-12-27,
            // #3257).
            if (!scope) if (outer) |up| {
                var kept: std.ArrayList(u32) = .empty;
                for (rows.items) |wi| {
                    if (try p.defersRows(wi)) try up.append(pg.a(), wi) else try kept.append(pg.a(), wi);
                }
                rows = kept;
            };
            try rows.appendSlice(pg.a(), deferred.items);
            std.mem.sort(u32, rows.items, {}, std.sort.asc(u32));
            for (rows.items) |wi| {
                const w = pg.writes.items[wi];
                if (w.ctx == ctx) {
                    try pg.rowsWrite(into, try pg.writeNode(w), w.what.rows);
                    continue;
                }
                // The calls from this context down to the rows' own, entered
                // again with the arguments and `let`s they were entered with.
                var chain: std.ArrayList(u32) = .empty;
                var at = w.ctx;
                while (at != ctx) : (at = pg.ctxs.items[at].parent.?) try chain.insert(pg.a(), 0, at);
                for (chain.items) |c| {
                    std.debug.assert(pg.ctxs.items[c].kind == .call);
                    const args = for (p.call_args.items) |e| {
                        if (e.ctx == c) break e.args;
                    } else unreachable;
                    try cx.programInlineEnter(into, pg.ctxs.items[c].node, args, false);
                    for (p.bound.items) |b| if (b.ctx == c) try cx.bindLet(pg.ctxs.items[c].root, b.k, b.name);
                }
                var own: std.ArrayList(m.Value.Index) = .empty;
                try pg.forValues(pg.fors.items[w.what.rows].node, &own);
                try cx.rootValues(into, pg.ctxs.items[w.ctx].root, own.items);
                try pg.rowsWrite(into, try pg.writeNode(w), w.what.rows);
                for (chain.items) |_| cx.programInlineLeave();
            }
        }

        /// Whether the rows of write `wi`, a `For` of a helper's call
        /// written in place, are made at the end of the context the call is
        /// in (`valuesScope`) rather than of the call's own: when a later
        /// write of the function within that context, not in another
        /// helper's call, evaluates a value not proved pure and total or
        /// makes an arm's rows (`anyUnsafe`, `armRows`), and the rows' own
        /// values — the `For`'s list, its key, its captures, a fallback, the
        /// `let`s and arguments on its path — are all proved pure and total,
        /// so that making them later moves no effect (#3257). The markup of
        /// a helper written in place is the call's context's, as the
        /// reference builds it (`rowsLast`). Never past a hole a call
        /// computes, another helper's call's value that may throw or log, or
        /// rows of another helper's call that cannot move; and rows after
        /// rows that move move too, so that the scope makes them all in the
        /// order they are written.
        fn defersRows(p: *Preparation, wi: u32) m.Error!bool {
            // Asked of each rows write and, through the rows after rows that
            // move, of every earlier one: once each, or the recursion is
            // exponential in the helpers of one guarded function.
            if (p.defers.get(wi)) |cached| return cached;
            const yes = try p.defersRowsOnce(wi);
            try p.defers.put(p.pg.a(), wi, yes);
            return yes;
        }

        fn defersRowsOnce(p: *Preparation, wi: u32) m.Error!bool {
            const pg = p.pg;
            const w = pg.writes.items[wi];
            if (!try p.movable(wi)) return false;
            const at = std.mem.indexOfScalar(u32, p.f.writes.items, wi).?;
            const rest = p.f.writes.items[at + 1 ..];
            const under = pg.valuesScope(w.ctx);
            if (pg.callValue(rest, under) or try pg.anyUnsafeOf(rest, under, w.ctx, true)) return false;
            for (rest) |x| {
                const later_w = pg.writes.items[x];
                if (!pg.madeAfter(later_w) or later_w.ctx == under or pg.valuesScope(later_w.ctx) != under) continue;
                if (later_w.what != .rows or !try p.movable(x)) return false;
            }
            if (try pg.anyUnsafe(rest, under, w.ctx) or pg.armRows(rest, under, w.ctx)) return true;
            for (p.f.writes.items[0..at]) |x| {
                const before = pg.writes.items[x];
                if (before.what != .rows or pg.valuesScope(before.ctx) != under or before.ctx == under) continue;
                if (try p.defersRows(x)) return true;
            }
            return false;
        }

        /// Whether the rows of write `wi` evaluate only values proved pure
        /// and total: the `For`'s own and those on its path, and its fallback.
        fn movable(p: *Preparation, wi: u32) m.Error!bool {
            const pg = p.pg;
            const w = pg.writes.items[wi];
            if (try pg.anyUnsafe(&.{wi}, 0, w.ctx)) return false;
            var fallback: std.ArrayList(m.Value.Index) = .empty;
            try pg.fallbackValues(w, &fallback);
            for (fallback.items) |v| if (!pg.cx.valuePureTotal(v)) return false;
            return true;
        }
    };

    /// A scalar String class is an HTML attribute. Keep its binding compare
    /// and evaluate
    /// its target and desired value exactly once, including effectful helpers.
    /// A URL's desired value is `safeUrl(value)` (§10.5, amended 2026-11-05).
    /// `namespace`: the attribute's, for a prefixed attribute of an SVG or
    /// MathML element (`attributeNamespace`): read by its local name with
    /// `getAttributeNS` and written by its qualified name with
    /// `setAttributeNS`, so that it is the attribute the parser made of the
    /// constant (§8.2, amended 2026-12-10, *SVG and MathML*). A prefixed
    /// name in no namespace — an escape on an HTML element, `"xlink:href"`
    /// — is the runtime's `prefixed`, which finds the attribute by its
    /// qualified name in the node's list (§8.2, amended 2026-12-11).
    fn writeStringAttribute(pg: *Page, blk: m.Block, target: m.Expr, attribute: []const u8, value: m.Expr, url: bool, namespace: ?[]const u8) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        if (namespace == null and std.mem.indexOfScalar(u8, attribute, ':') != null) {
            const desired = if (url) try js.call(try js.name(try cx.runtime("safeUrl")), &.{value}) else value;
            return js.expression(blk, try js.call(try js.name(try cx.runtime("prefixed")), &.{ target, try js.string(attribute), desired }));
        }
        const node = try cx.fresh("attributeNode");
        const desired = try cx.fresh("attributeValue");
        try js.constant(blk, node, target);
        try js.constant(blk, desired, if (url) try js.call(try js.name(try cx.runtime("safeUrl")), &.{value}) else value);
        const current = if (namespace) |ns|
            try js.call(try js.member(try js.name(node), "getAttributeNS"), &.{ try js.string(ns), try js.string(attribute[std.mem.indexOfScalar(u8, attribute, ':').? + 1 ..]) })
        else
            try js.call(try js.member(try js.name(node), "getAttribute"), &.{try js.string(attribute)});
        const changed = try js.binary(.strict_ne, current, try js.name(desired));
        const write = try js.block();
        if (namespace) |ns| {
            try js.expression(write, try js.call(try js.member(try js.name(node), "setAttributeNS"), &.{ try js.string(ns), try js.string(attribute), try js.name(desired) }));
        } else try js.expression(write, try js.call(try js.member(try js.name(node), "setAttribute"), &.{ try js.string(attribute), try js.name(desired) }));
        try js.@"if"(blk, changed, write, null);
    }

    fn writePrepared(pg: *Page, blk: m.Block, f: *const Function) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        var p: Preparation = .{ .pg = pg, .f = f, .declarations = blk };
        for (f.writes.items) |wi| {
            const w = pg.writes.items[wi];
            // Its context and each one above it, until one whose first
            // write is no later: those above that one are no later either.
            var at: ?u32 = w.ctx;
            while (at) |ci| {
                const slot = try p.first.getOrPut(pg.a(), ci);
                if (slot.found_existing and slot.value_ptr.* <= wi) break;
                slot.value_ptr.* = wi;
                at = pg.ctxs.items[ci].parent;
            }
            try pg.writeReads(w, &p.reads);
        }
        const ctxs = try pg.a().alloc(u32, p.first.count());
        var keys = p.first.keyIterator();
        for (ctxs) |*c| c.* = keys.next().?.*;
        std.mem.sort(u32, ctxs, {}, std.sort.asc(u32));
        p.ctxs = ctxs;
        var ci = ctxs.len;
        while (ci > 0) {
            ci -= 1;
            if (pg.ctxs.items[ctxs[ci]].kind != .call) continue;
            if (pg.tree.hole(pg.ctxs.items[ctxs[ci]].node).call) |call| {
                for (0..call.args.len) |i| try p.reads.append(pg.a(), call.args.at(@intCast(i)));
            }
        }
        try p.index();
        const body = try js.block();
        if (pg.piece) {
            try cx.pieceViewEnter(body, try pg.viewArgs());
        } else try cx.programViewEnter(body, try pg.modelRef());
        try p.context(0, body, null, null);
        cx.programViewLeave();
        try js.nested(blk, body);
        // All selected values succeeded. Only now may visibility or text
        // change, including writes in earlier sibling contexts. Rows are
        // made in their arm's selected block, after its other values.
        for (try pg.controlsLast(f.writes.items)) |wi| {
            const w = pg.writes.items[wi];
            // Made already, in their arm's selected block.
            if (w.what == .rows) continue;
            const ready = p.writes.get(wi).?;
            const into = if (ready.selected != null) try js.block() else blk;
            const node = try pg.writeNode(w);
            switch (w.what) {
                .event => |ei| {
                    try js.assign(into, try pg.eventBinding(ei), ready.value);
                    if (ready.selected) |n| {
                        const cleared = try js.block();
                        try js.assign(cleared, try pg.eventBinding(ei), try js.literal(.undefined));
                        try js.@"if"(blk, try js.name(n), into, cleared);
                        continue;
                    }
                },
                .text => try js.expression(into, try js.call(try js.name(try cx.runtime("text")), &.{ node, ready.value })),
                .prop => |x| if (x.raw) {
                    try js.expression(into, try js.call(try js.name(try cx.runtime("rawHtml")), &.{ node, ready.value }));
                } else if (x.attribute_only) {
                    try pg.writeStringAttribute(into, node, x.attribute, if (x.number) try js.template(&.{.{ .expr = ready.value }}) else ready.value, x.url, x.namespace);
                } else if (x.key) |key| {
                    try js.expression(into, try js.call(try js.name(try cx.runtime("prop")), &.{ node, ready.value, try js.string(key) }));
                } else {
                    try js.expression(into, try js.call(try js.name(try cx.runtime("prop")), &.{ node, ready.value }));
                },
                .when => try js.expression(into, try js.call(try js.name(try cx.runtime("when")), &.{ node, ready.value })),
                .entry => |x| try js.expression(into, try entryCall(cx, node, x, ready.value)),
                .observe, .rows, .region, .value => {},
            }
            if (ready.selected) |n| try js.@"if"(blk, try js.name(n), into, null);
        }
    }

    /// The contexts binding function `f` writes in, in the order its body
    /// enters them: of their first writes, except that a context that makes
    /// rows or shows a `Show` (`madeAfter`) is entered after the last later
    /// context of the function that evaluates a value of the same markup
    /// (`valuesScope`) not proved pure and total, or makes an arm's rows
    /// within it (`armRows`) — so that value throws (or logs) first, as
    /// `rowsLast` places a function after a later one (§8.2, *Evaluation
    /// order*, amended 2026-12-27; #3257). The markup of an eager arm and of
    /// a helper's call in it are one function's contexts, entered one after
    /// the other. A context that moves has every value proved pure and total
    /// — its own, a `For`'s list, a fallback, a `let` and a call's argument
    /// on its path — so moving it moves no effect; it does not pass another
    /// helper's call's context that evaluates such a value, which the
    /// reference makes after these rows. Contexts that move after one keep
    /// their order. A function with no such later value keeps its order.
    fn contextOrder(pg: *Page, b: ByContext) m.Error![]const usize {
        const order = b.order;
        const in_ctx = b.writes;
        const identity = try pg.a().alloc(usize, order.len);
        for (identity, 0..) |*x, k| x.* = k;
        if (order.len < 2) return identity;
        // Per context, the one it is entered after: itself when it stays.
        const after = try pg.a().alloc(usize, order.len);
        var moves = false;
        for (order, 0..) |c, i| {
            after[i] = i;
            const makes = for (in_ctx[i]) |wi| {
                if (pg.madeAfter(pg.writes.items[wi])) break true;
            } else false;
            if (!makes) continue;
            const stays = for (in_ctx[i]) |wi| {
                if (try pg.anyUnsafe(&.{wi}, 0, c)) break true;
                var fallback: std.ArrayList(m.Value.Index) = .empty;
                try pg.fallbackValues(pg.writes.items[wi], &fallback);
                if (for (fallback.items) |v| {
                    if (!pg.cx.valuePureTotal(v)) break true;
                } else false) break true;
            } else false;
            if (stays) continue;
            const under = pg.valuesScope(c);
            for (order[i + 1 ..], i + 1..) |d, j| {
                if (!pg.within(d, under)) continue;
                const writes = in_ctx[j];
                // As in `rowsAfter`: never past a hole a call computes.
                if (pg.callValue(writes, under) or pg.otherCallRows(writes, under, c)) break;
                if (try pg.anyUnsafe(writes, under, c) or pg.armRows(writes, under, c)) after[i] = j;
                if (try pg.anyUnsafeOf(writes, under, c, true)) break;
            }
            if (after[i] != i) moves = true;
        }
        if (!moves) return identity;
        // One placed after a context that moves goes where it goes: it
        // waited for that context's rows (`armRows`).
        var i = after.len;
        while (i > 0) {
            i -= 1;
            if (after[i] != i) after[i] = after[after[i]];
        }
        // Per context, those placed after it, in their order.
        const placed = try pg.a().alloc(std.ArrayList(usize), order.len);
        @memset(placed, .empty);
        for (after, 0..) |at, x| if (at != x) try placed[at].append(pg.a(), x);
        // Those placed after one context: an arm's first, as the reference
        // makes them with the branch, then in their order (`deeperFirst`).
        var out: std.ArrayList(usize) = .empty;
        for (0..order.len) |j| {
            if (after[j] == j) try out.append(pg.a(), j);
            const here = placed[j].items;
            const Deeper = struct {
                pg: *Page,
                order: []const u32,
                fn first(s: @This(), x: usize, y: usize) bool {
                    const dx = s.pg.armDepth(s.pg.valuesScope(s.order[x]));
                    const dy = s.pg.armDepth(s.pg.valuesScope(s.order[y]));
                    return if (dx != dy) dx > dy else x < y;
                }
            };
            std.mem.sort(usize, here, Deeper{ .pg = pg, .order = order }, Deeper.first);
            try out.appendSlice(pg.a(), here);
        }
        std.debug.assert(out.items.len == order.len);
        return out.items;
    }

    /// How much of a binding function one piece of it holds at most
    /// (`writeFunction`), in `contextSize`'s units: about 400 locals, a few
    /// kilobytes of frame. A JavaScript engine keeps a function's locals in
    /// its frame on the stack, and a development build declares one per value
    /// and per argument of each call a binding enters, so the one function of
    /// a page of 400 calls of a helper tree six deep declared 142 613 of
    /// them, and V8 threw `RangeError: Maximum call stack size exceeded` when
    /// the page loaded (#3279), where the release build, which writes those
    /// values in place, mounted it. A function no bigger is one piece, written
    /// as before.
    const chunk_size = 1024;

    /// What a context of a binding function weighs against `chunk_size`:
    /// entering it binds about three locals per level of its path, and each
    /// write adds its own (`writeSize`).
    fn contextSize(pg: *const Page, ctx: u32, writes: []const u32) usize {
        var size: usize = 0;
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) size += 3;
        for (writes) |wi| size += writeSize(pg.writes.items[wi]);
        return size;
    }

    fn writeSize(w: Write) usize {
        return 1 + switch (w.what) {
            .text => |parts| parts.len,
            .entry => |x| 1 + x.parts.len,
            .rows => 4,
            else => 1,
        };
    }

    /// A piece of a binding function: an arrow called in place, so its
    /// locals are its own frame's.
    fn runChunk(pg: *Page, into: m.Block, body: m.Block) m.Error!void {
        const js = pg.cx.js;
        try js.expression(into, try js.call(try js.arrow(&.{}, body), &.{}));
    }

    /// A binding function's body: per context its writes are in, the
    /// context entered, the `let`s it reads and every value that may throw
    /// evaluated first, then each write made with its other values
    /// evaluated just before it (§8.2, *Evaluation order*).
    fn writeFunction(pg: *Page, blk: m.Block, f: *const Function) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        switch (f.kind) {
            .writes => {},
            // The view's statements, evaluated for what they do (§8.2,
            // amended 2026-11-23), each among the `let`s in the order they
            // are written (amended 2026-12-25): bound first, a `let` that
            // writes a value in place would run before a statement written
            // above it that reads that value.
            .statements => {
                try cx.programViewStatementsEnter(blk, try pg.modelRef());
                cx.programViewLeave();
                return;
            },
            // A memo node: the `let`, the `let`s its value reads first,
            // evaluated into its slot.
            .memo => {
                const lv = pg.tree.root(pg.index).lets.at(f.memo);
                const arms = try pg.enter(blk, 0, null, &.{lv});
                try cx.rootValues(blk, pg.index, &.{lv});
                try js.assign(blk, try js.name(pg.memo[f.memo].?), try cx.value(lv));
                pg.leave(arms);
                return;
            },
            // A `Show` keyed by identity renewed: it evaluates nothing.
            .renew => {
                try js.expression(blk, try js.call(try js.name(try cx.runtime("renew")), &.{try js.name(pg.regions.items[f.memo].state)}));
                return;
            },
            // A branch's `view`'s `let`s, each computed into its slot
            // (§8.2, amended 2026-12-11).
            .view_lets => {
                try cx.programViewLetsEnter(blk, try pg.modelRef());
                cx.programViewLeave();
                return;
            },
        }
        if (pg.writes.items[f.writes.items[0]].what == .region) return pg.writeRegion(blk, f.writes.items[0]);
        if (pg.writes.items[f.writes.items[0]].what == .value) return pg.writeValueHole(blk, f.writes.items[0]);
        if (pg.prepares(f)) return pg.writePrepared(blk, f);
        var call_args: std.ArrayList(CallArgs) = .empty;
        const by_context = try pg.byContext(f);
        const order = try pg.contextOrder(by_context);
        // A function too big for one JavaScript frame is written as pieces
        // (`chunk_size`): each an arrow called in place, of whole contexts,
        // and a context bigger than one piece has its writes in pieces of
        // their own inside its piece, which see what entering it bound.
        var size: usize = 0;
        for (order) |at| size += pg.contextSize(by_context.order[at], by_context.writes[at]);
        const chunked = size > chunk_size;
        const outer = pg.chunk_outer;
        pg.chunk_outer = if (chunked) blk else null;
        defer pg.chunk_outer = outer;
        var cb = if (chunked) try js.block() else blk;
        var cb_size: usize = 0;
        for (order) |at| {
            const ctx = by_context.order[at];
            const in_ctx = by_context.writes[at];
            const here = pg.contextSize(ctx, in_ctx);
            if (chunked and cb_size != 0 and cb_size + here > chunk_size) {
                try pg.runChunk(blk, cb);
                cb = try js.block();
                cb_size = 0;
            }
            cb_size += here;
            var takens: std.ArrayList(struct { node: m.Node.Index, name: m.Name }) = .empty;
            var values: std.ArrayList(m.Value.Index) = .empty;
            const reads = try pg.functionReads(in_ctx, &values);
            // The `let`s of the view's body its root takes (`Root.lets`, D-d):
            // each the function reads evaluated as `enter` enters its root, in
            // source order, and no other (`letsOnce`: no other function reads
            // it; `memos`: one several read is read from its slot).
            // An arm's root is never the view's own, so their `let`s, bound per
            // root and ordinal, never alias.
            if (ctx != 0) std.debug.assert(pg.ctxs.items[ctx].root != pg.ctxs.items[0].root);
            const arms = try pg.enter(cb, ctx, &call_args, reads);
            // A value that may throw (`cx.valueSafe`: a call other than a basic
            // operator) is evaluated before the function's first write, so a
            // throw leaves the page as it was (§8.2, *Evaluation order*); each
            // other value is evaluated just before its write, where release
            // writes it in place. `prepares` handles unproven totality
            // before this legacy valueSafe path is used.
            var unsafe: std.ArrayList(m.Value.Index) = .empty;
            for (values.items) |v| if (!cx.valueSafe(v)) try unsafe.append(pg.a(), v);
            try cx.rootValues(cb, pg.ctxs.items[ctx].root, unsafe.items);
            // So is the arm a `when` takes, when its value may throw.
            var early: std.ArrayList(struct { node: m.Node.Index, name: m.Name }) = .empty;
            for (in_ctx) |wi| {
                const w = pg.writes.items[wi];
                const hn = switch (w.what) {
                    .when => |x| x.node,
                    .observe => |n| n,
                    else => continue,
                };
                if (cx.valueSafe(pg.tree.hole(hn).value)) continue;
                if (for (early.items) |e| {
                    if (e.node == hn) break true;
                } else false) continue;
                const t = try cx.fresh("arm");
                try js.constant(cb, t, try cx.programBranchArm(cb, hn));
                try early.append(pg.a(), .{ .node = hn, .name = t });
            }
            const split = chunked and here > chunk_size;
            var wb = if (split) try js.block() else cb;
            var wb_size: usize = 0;
            for (try pg.controlsLast(in_ctx)) |wi| {
                const w = pg.writes.items[wi];
                if (split and wb_size != 0 and wb_size + writeSize(w) > chunk_size) {
                    try pg.runChunk(cb, wb);
                    wb = try js.block();
                    wb_size = 0;
                    // An arm taken in another piece is out of sight: it is
                    // taken again, its value safe (`early` holds the rest).
                    takens.clearRetainingCapacity();
                }
                wb_size += writeSize(w);
                var own: std.ArrayList(m.Value.Index) = .empty;
                switch (w.what) {
                    .text => |parts| for (parts) |part| switch (part) {
                        .value => |v| if (cx.valueSafe(v)) try own.append(pg.a(), v),
                        else => {},
                    },
                    .prop => |x| switch (x.value) {
                        .value => |v| if (cx.valueSafe(v)) try own.append(pg.a(), v),
                        .text, .literal => {},
                    },
                    .entry => |x| {
                        if (cx.valueSafe(x.value)) try own.append(pg.a(), x.value);
                        for (x.parts) |v| if (cx.valueSafe(v)) try own.append(pg.a(), v);
                    },
                    .rows => |i| {
                        var all: std.ArrayList(m.Value.Index) = .empty;
                        try pg.forValues(pg.fors.items[i].node, &all);
                        for (all.items) |v| if (cx.valueSafe(v)) try own.append(pg.a(), v);
                    },
                    .when, .event, .observe => {},
                    .region, .value => unreachable,
                }
                try cx.rootValues(wb, pg.ctxs.items[ctx].root, own.items);
                const node = try pg.writeNode(w);
                switch (w.what) {
                    .event, .region, .value => unreachable,
                    .entry => |x| try js.expression(wb, try entryCall(cx, node, x, try cx.value(x.value))),
                    .rows => |i| {
                        // An unguarded arm makes only rows proven pure and
                        // total (`guardGroups`); any other is prepared.
                        if (std.debug.runtime_safety) pg.checkRowsUnguarded(w, i);
                        try pg.rowsWrite(wb, node, i);
                    },
                    .text => |parts| {
                        const value = if (parts.len == 1 and parts[0] == .value)
                            try cx.value(parts[0].value)
                        else value: {
                            const tp = try pg.a().alloc(m.TemplatePart, parts.len);
                            for (tp, parts) |*t, part| t.* = switch (part) {
                                .text => |s| .{ .text = s },
                                .value => |v| .{ .expr = try cx.value(v) },
                            };
                            break :value try js.template(tp);
                        };
                        // `text` takes a string: a lone number is written as
                        // one, by a template (`browser-inline.md` §8.2).
                        const shown = if (w.string) value else try js.template(&.{.{ .expr = value }});
                        try js.expression(wb, try js.call(try js.name(try cx.runtime("text")), &.{ node, shown }));
                    },
                    .prop => |x| {
                        const value = switch (x.value) {
                            .value => |v| try cx.value(v),
                            .text => |t| try js.string(t),
                            .literal => |c| try constantValue(pg, c),
                        };
                        if (x.raw) {
                            try js.expression(wb, try js.call(try js.name(try cx.runtime("rawHtml")), &.{ node, value }));
                        } else if (x.attribute_only) {
                            try pg.writeStringAttribute(wb, node, x.attribute, if (x.number) try js.template(&.{.{ .expr = value }}) else value, x.url, x.namespace);
                        } else if (x.key) |key| {
                            try js.expression(wb, try js.call(try js.name(try cx.runtime("prop")), &.{ node, value, try js.string(key) }));
                        } else try js.expression(wb, try js.call(try js.name(try cx.runtime("prop")), &.{ node, value }));
                    },
                    .observe => |n| {
                        const prepared = for (early.items) |e| {
                            if (e.node == n) break true;
                        } else false;
                        if (!prepared) try js.expression(wb, try cx.programBranchArm(wb, n));
                    },
                    .when => |x| {
                        // The arm taken, once per function for all of a
                        // branch's `when`s.
                        const taken = for (early.items) |e| {
                            if (e.node == x.node) break try js.name(e.name);
                        } else for (takens.items) |t| {
                            if (t.node == x.node) break try js.name(t.name);
                        } else blk: {
                            const t = try cx.fresh("arm");
                            try js.constant(wb, t, try cx.programBranchArm(wb, x.node));
                            try takens.append(pg.a(), .{ .node = x.node, .name = t });
                            break :blk try js.name(t);
                        };
                        // Of two arms, the number is the test: hidden while it is
                        // not the shown one — itself when that is the first, else
                        // its negation. Of more, a comparison.
                        const hidden = if (x.arms > 2) try js.binary(.strict_ne, taken, try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{x.shown}))) else if (x.shown == 0) taken else try js.unary(.not, taken);
                        try js.expression(wb, try js.call(try js.name(try cx.runtime("when")), &.{ node, hidden }));
                    },
                }
            }
            if (split) try pg.runChunk(cb, wb);
            pg.leave(arms);
        }
        if (chunked) try pg.runChunk(blk, cb);
    }

    /// `For` `i`'s rows synced into `node`, its values already evaluated
    /// into `blk`, and its fallback, shown while the list is empty, its
    /// values evaluated only then, as `browser-tea` evaluates them (§9,
    /// amended 2026-11-24; #459).
    fn rowsWrite(pg: *Page, blk: m.Block, node: m.Expr, i: u32) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const u = &pg.fors.items[i];
        const each = try pg.writeRows(blk, node, if (u.marker) |k| try js.name(pg.markers.items[k].name) else if (u.end) |t| try pg.ref(t) else try js.literal(.null), u.node, u.plan);
        if (u.fallback) |fb| {
            const empty = try js.binary(.strict_eq, try js.member(each, "length"), try js.number("0"));
            const then = try js.block();
            const shown = try pg.fallbackShown(then, u.node, fb);
            try js.expression(then, try js.call(try js.name(try cx.runtime("armShown")), &.{ try js.name(u.fallback_state), try pg.num(0), shown[0], shown[1] }));
            const otherwise = try js.block();
            try js.expression(otherwise, try js.call(try js.name(try cx.runtime("armShown")), &.{ try js.name(u.fallback_state), try pg.num(1), try js.literal(.null), try js.literal(.null) }));
            try js.@"if"(blk, empty, then, otherwise);
        }
    }

    /// Whether context `ctx` is in an eager arm: an arm context is on its
    /// path, a helper's call in one included.
    fn inArm(pg: *const Page, ctx: u32) bool {
        var at: ?u32 = ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            if (pg.ctxs.items[c].kind == .arm and pg.ctxs.items[c].parent != null) return true;
        }
        return false;
    }

    /// Whether the rows of `For` `n`, planned as `p`, evaluate only work
    /// proven pure and total (§8.2, *An eager `when`*, corrected
    /// 2026-10-19, and amended 2026-12-26): they may then be made while
    /// the arm they stand in is hidden, as its other values are. A row is
    /// code the `For`'s own values (`forValues`) do not show — its
    /// markup's values, its `let`s and statements, a helper it calls, a
    /// branch in it, a fallback, another `For`'s rows — so the answer is
    /// yes only for a row of markup written in place whose every `let`,
    /// statement and value, the root's own and its writes', is proven pure
    /// and total, whose `For`s in turn answer yes, and which has no
    /// fallback, region or held markup.
    fn rowsEager(pg: *Page, n: m.Node.Index, p: *const RowPlan) m.Error!bool {
        const tree = pg.tree;
        const f = tree.for_(n);
        if (f.fallback != null) return false;
        const row = tree.row(f.row);
        if (row.kind != .markup) return false;
        if (p.named != null or p.value_row or p.branch != null) return false;
        // A `let` or statement runs though no value reads it, and a value
        // that reads it reads a local, which proves nothing of the `let`.
        if (!pg.cx.rowLetsPureTotal(f.row)) return false;
        const values = tree.root(row.body).values;
        for (0..values.len) |k| if (!pg.cx.valuePureTotal(values.at(@intCast(k)))) return false;
        var own: std.ArrayList(m.Value.Index) = .empty;
        try pg.unitValues(p, &own);
        for (own.items) |v| if (!pg.cx.valuePureTotal(v)) return false;
        for (p.ops) |op| switch (op.what) {
            .rows => |x| if (!try pg.rowsEager(x.node, x.plan)) return false,
            .region, .value => return false,
            .text, .prop, .entry, .child_text, .event => {},
        };
        return true;
    }

    /// Safe builds: a `For` whose rows are made with no selection test is
    /// in no eager arm, or its rows are proven pure and total — a hidden
    /// arm never makes a row that may log, throw or not end (§8.2, *An
    /// eager `when`*, amended 2026-12-26). Asked where the rows are
    /// written, of what `guardGroups` decided.
    fn checkRowsUnguarded(pg: *Page, w: Write, i: u32) void {
        if (!pg.inArm(w.ctx)) return;
        var at: ?u32 = w.ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) if (pg.guarded_ctx[c]) {
            @panic("browser-inline: the rows of a `For` in a guarded arm were written with no selection test");
        };
        const eager = pg.rowsEager(pg.fors.items[i].node, pg.fors.items[i].plan) catch |e| @panic(@errorName(e));
        if (!eager) @panic("browser-inline: the rows of a `For` in an eager arm, not proven pure and total, were written with no selection test");
    }

    // ---- Listeners ----------------------------------------------------

    /// In a piece: what the runtime's `send` reads of event `ev`, whose
    /// handler value `v` is not one constructor that takes the payload or
    /// nothing (§8.4, amended 2026-11-24). It is a function of the event
    /// that gives the message of the root's type: `v` applied to the payload
    /// — what the event's extractor reads, when it has one, read first —
    /// evaluated with the parameters of the root's function read from their
    /// holders, so from the model the page holds then (Q1).
    fn pieceMake(pg: *Page, ev: Event, v: m.Value.Index) m.Error!m.Expr {
        const cx = pg.cx;
        const js = cx.js;
        // A `let` of the root's function that the value reads — or that an
        // argument of a call the event is in reads — is a memo node in the
        // program's own `view` (`memos`), and a piece has none: evaluating
        // it here would run it once per event, not once per pass.
        const root_reads = try pg.levelValues(ev.ctx, &.{v}, 0);
        for (try pg.neededLets(pg.ctxs.items[0].root, root_reads)) |needed| {
            if (needed) return limit(cx, ev.node, "this event's handler value is not one constructor that takes the event's payload or nothing, so `browser-inline` evaluates it at the event; it reads a `let` of this other module's `view`, which must then be a memo node, and another module's markup has none yet");
        }
        // The program's own `view` keeps the arguments its binding evaluated
        // for a handler in a helper's call (`Event.captures`). A piece does
        // not: entering the call here would evaluate them again.
        var at: ?u32 = ev.ctx;
        while (at) |c| : (at = pg.ctxs.items[c].parent) {
            const x = pg.ctxs.items[c];
            if (x.kind != .call) continue;
            const call = pg.tree.hole(x.node).call orelse continue;
            for (0..call.args.len) |i| {
                if (!cx.valuePureTotal(call.args.at(@intCast(i)))) return limit(cx, ev.node, "this event's handler value is not one constructor that takes the event's payload or nothing, so `browser-inline` evaluates it at the event, inside the call of the function this markup is in; an argument of that call is not proved pure and total, and another module's markup does not keep the arguments its binding evaluated yet");
            }
        }
        const blk = try js.block();
        var event: ?m.Name = null;
        var read: ?m.Expr = null;
        if (ev.item.form == .payload) {
            read = try cx.extractor(ev.index);
            event = try cx.fresh(if (read != null) "payload" else "event");
        }
        const arms = try pg.enter(blk, ev.ctx, null, &.{v});
        try cx.rootValues(blk, pg.ctxs.items[ev.ctx].root, &.{v});
        const value = try cx.value(v);
        pg.leave(arms);
        try js.@"return"(blk, if (event) |e| try cx.call(value, &.{try js.name(e)}) else value);
        if (read) |rd| {
            const e = try cx.fresh("event");
            const outer = try js.block();
            try js.constant(outer, event.?, try js.call(rd, &.{try js.name(e)}));
            try js.nested(outer, blk);
            return js.arrow(&.{e}, outer);
        }
        return if (event) |e| js.arrow(&.{e}, blk) else js.arrow(&.{}, blk);
    }

    /// In a piece: the listener of event `ev`, written in place into
    /// `body`, for an event with `preventDefault` or `stopPropagation`
    /// declared. Both run in the DOM listener, before the guard, while the
    /// page runs and the event's arms are shown; then the runtime's `send`
    /// takes `f`, the event, and `read` when it is given.
    fn pieceListener(pg: *Page, body: m.Block, ev: Event, facts: m.EventFacts, node: m.Expr, kind: ?[]const u8, f: m.Expr, read: ?m.Expr) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const active = try pg.armActivity(ev.ctx);
        const evn = try cx.fresh("event");
        const dom_blk = try js.block();
        try passDisabled(js, dom_blk, try pg.ref(ev.target));
        if (facts.prevent_default or facts.stop_propagation) {
            const stopped = try js.block();
            try js.@"return"(stopped, null);
            try js.@"if"(dom_blk, try js.call(try js.name(try cx.runtime("stopped")), &.{}), stopped, null);
        }
        if (active) |active_test| {
            const inactive = try js.block();
            try js.@"return"(inactive, null);
            try js.@"if"(dom_blk, try js.unary(.not, active_test), inactive, null);
        }
        if (facts.prevent_default) try js.expression(dom_blk, try js.call(try js.member(try js.name(evn), "preventDefault"), &.{}));
        if (facts.stop_propagation) try js.expression(dom_blk, try js.call(try js.member(try js.name(evn), "stopPropagation"), &.{}));
        try js.expression(dom_blk, try js.call(try js.name(try cx.runtime("send")), if (read) |rd| &.{ f, try js.name(evn), rd } else &.{ f, try js.name(evn) }));
        try js.expression(body, try pg.addListener(node, kind orelse "click", try js.arrow(&.{evn}, dom_blk)));
    }

    /// Event `ev`'s listener, planned: its block, which reads the payload
    /// through the event's extractor and evaluates the message the handler
    /// value makes, read at the event (Q1); the key it reaches and that
    /// key's fields. The mount then ends the block with the key's handler,
    /// or a call of it — or, for a message no key can be named for when the
    /// program is built, returns the message, which the dispatcher takes.
    fn plan(pg: *Page, ev: Event) m.Error!Plan {
        const cx = pg.cx;
        const js = cx.js;
        const tree = pg.tree;
        const facts = tree.eventFacts(ev.item.event);
        const dom = tree.string(facts.dom_name);
        const kind: ?[]const u8 = if (std.mem.eql(u8, dom, "click")) null else dom;
        const v = switch (ev.item.value.kind) {
            .dynamic => ev.item.value.dynamic.?,
            // A message written as a literal — a program whose message type
            // is `Int`, `String` or `Bool` — is the value it sends, which
            // the dispatcher takes, as in a block (§8.3, amended 2026-12-10).
            .constant => {
                const blk = try js.block();
                return .{ .node = ev.node, .target = ev.target, .blk = blk, .event = null, .read = null, .key = null, .args = &.{}, .message = try constantValue(pg, ev.item.value.constant), .kind = kind, .flags = facts };
            },
            else => return limit(cx, ev.node, "this event's handler is a message written as a literal, which `browser-inline` cannot route to a key"),
        };
        const blk = try js.block();
        var event: ?m.Name = null;
        var payload: ?m.Expr = null;
        // With a `via` extractor the listener takes what it reads, and the
        // runtime's `send` calls it while the event is dispatched, even
        // when the send is queued (boundary.md §9.8.20 (d), #559).
        var read: ?m.Expr = null;
        if (ev.item.form == .payload) {
            read = try cx.extractor(ev.index);
            const e = try cx.fresh(if (read != null) "payload" else "event");
            event = e;
            payload = try js.name(e);
        }
        var saved: std.ArrayList(CallArgs) = .empty;
        if (ev.captures.len != 0) {
            var offset: u32 = 0;
            for (ev.captures, ev.kept) |c, kept| {
                const call = tree.hole(pg.ctxs.items[c].node).call.?;
                const args = try pg.a().alloc(m.Expr, call.args.len);
                for (args) |*arg| {
                    arg.* = try js.index(try pg.eventBindingFor(ev), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{offset})));
                    offset += 1;
                }
                // The `let`s the binding kept, after the arguments
                // (`capturedArguments`), each read once into a name.
                const lets = try pg.a().alloc(BoundLet, kept.len);
                for (lets, kept) |*b, k| {
                    const n = try cx.fresh("kept");
                    try js.constant(blk, n, try js.index(try pg.eventBindingFor(ev), try js.number(try std.fmt.allocPrint(pg.a(), "{d}", .{offset}))));
                    offset += 1;
                    b.* = .{ .ctx = c, .k = k, .name = n };
                }
                try saved.append(pg.a(), .{ .ctx = c, .args = args, .lets = lets });
            }
        }
        // The view root's `let`s the handler value, or an argument of a call
        // it is in, reads are memo nodes (`memos`): read from their slots
        // (§8.2, amended 2026-11-23).
        const arms = try pg.enter(blk, ev.ctx, if (ev.captures.len == 0) null else &saved, &.{v});
        const message = try cx.programMessageFields(blk, v, payload);
        pg.leave(arms);
        return switch (message) {
            .key => |kc| .{ .node = ev.node, .target = ev.target, .blk = blk, .event = event, .read = read, .key = kc.key, .args = kc.args, .kind = kind, .flags = facts },
            // A message no key can be named for when the program is built —
            // a function of the event, a call, a message the model holds —
            // goes through the dispatcher (§8.3, amended 2026-11-05).
            .value => |value| .{ .node = ev.node, .target = ev.target, .blk = blk, .event = event, .read = read, .key = null, .args = &.{}, .message = value, .kind = kind, .flags = facts },
        };
    }

    /// A document's title after key `k`'s write pass (§10.2, amended
    /// 2026-11-10): written again only when the key's writes conflict with
    /// what the title reads.
    fn retitleAfter(pg: *Page, blk: m.Block, k: u32) m.Error!void {
        const r = pg.retitle orelse return;
        if (!pg.cx.programRetitles(k)) return;
        try pg.cx.js.expression(blk, try pg.cx.js.call(try pg.cx.js.name(r), &.{}));
    }

    /// The program's live subscriptions made the set `subscriptions` gives
    /// of the model now (§3, amended 2026-11-23).
    fn settle(pg: *Page, blk: m.Block) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const sub = try cx.programField(blk, .subscriptions, try pg.modelRef());
        try js.expression(blk, try js.call(try js.name(try cx.runtime("settle")), &.{ try js.name(pg.live.?), try js.name(pg.dispatch.?), sub }));
    }

    /// The set made again after key `k`'s write pass, when the key's writes
    /// conflict with what `subscriptions` reads (§3, amended 2026-11-23).
    fn settleAfter(pg: *Page, blk: m.Block, k: u32) m.Error!void {
        if (pg.live == null or !pg.cx.programSettles(k)) return;
        try pg.settle(blk);
    }

    /// Key `k`'s handler body into `blk`, its fields `params`: the arm
    /// writes the model, then the write pass runs the buckets the key's
    /// writes reach — and those of a control the key's events show — each
    /// entry once, in document order, then the key's command is queued.
    fn handlerBody(pg: *Page, blk: m.Block, k: u32, params: []const m.Name, update: ?m.Expr, pass: []const m.Program.BucketRef) m.Error!void {
        if (!pg.p.update_context) return pg.handlerBodyIn(blk, k, params, update, pass);
        const js = pg.cx.js;
        const body = try js.block();
        try pg.handlerBodyIn(body, k, params, update, pass);
        try js.expression(blk, try js.call(try js.name(try pg.cx.runtime("update")), &.{try js.arrow(&.{}, body)}));
    }

    fn handlerBodyIn(pg: *Page, blk: m.Block, k: u32, params: []const m.Name, update: ?m.Expr, pass: []const m.Program.BucketRef) m.Error!void {
        const cx = pg.cx;
        const js = cx.js;
        const element_ = pg.p.constructor >= 1;
        const incoming = try cx.fresh("before");
        try js.constant(blk, incoming, try pg.modelRef());
        const before = try js.name(incoming);
        const next = try cx.programArmFields(k, blk, params, before, update);
        // The root plan proved that no key gives the model another object
        // (`programModelKept`, §8.4 amended 2026-10-23): the arm wrote the
        // object the model holds, and the handler stores nothing back. The
        // arm still runs, as a statement — a binding nothing reads is
        // dropped whole by release (`Opt`), and its writes with it — and an
        // element's pair is kept only for its command.
        const kept = cx.programModelKept();
        const commands = element_ and (cx.programCommand(k) == .runs or cx.programCommand(k) == .suspends);
        if (kept and !commands) {
            if (next != before) try js.expression(blk, next);
            try pg.writePass(blk, pass);
            try pg.writeConstantControls(blk, k);
            try pg.retitleAfter(blk, k);
            try pg.settleAfter(blk, k);
            return;
        }
        var result = next;
        if (element_) {
            const pair = try cx.fresh("result");
            try js.constant(blk, pair, next);
            result = try js.name(pair);
        }
        // An arm that wrote the model in place answers the object the model
        // already holds, as `before` itself (`programArmFields`; the compiler
        // side is `Lower.directArmFields`): no store. A handle that is not
        // `before` stores, which is never wrong — unless the root plan proved
        // that no key gives the model another object (`programModelKept`,
        // §8.4 amended 2026-10-23): then the arm's model is the one the model
        // holds, for an element's pair too, and there is nothing to store.
        if (!kept and (element_ or next != before)) try js.assign(blk, try pg.modelRef(), if (element_) try js.member(result, "a") else result);
        try pg.writePass(blk, pass);
        try pg.writeConstantControls(blk, k);
        try pg.retitleAfter(blk, k);
        // The command before the set: a dispatch spawns its command's
        // fibers before those of the keys its set starts (§4, amended
        // 2026-12-27).
        if (element_) switch (cx.programCommand(k)) {
            .runs, .suspends => try js.expression(blk, try js.call(try js.name(try cx.runtime("commands")), &.{ try js.member(result, "b"), try js.name(pg.dispatch.?) })),
            else => {},
        };
        try pg.settleAfter(blk, k);
    }

    /// Key `k`'s write pass (§8.3, §8.4 amended 2026-10-22): the buckets
    /// the key's writes conflict with, by the root plan, and those of the
    /// controls its events are on, sorted, each once; the runner runs each
    /// entry once, in document order. There is no coarse pass: a `*` key
    /// reaches here only for a model of one value (`refuseKey`), whose whole
    /// write is that value, and the buckets it reaches are the ones its
    /// writes conflict with like any other key's.
    fn passOf(pg: *Page, k: u32, the: m.Program.Key) m.Error![]const m.Program.BucketRef {
        // By construction: `refuseKey` ran for this key before its handler,
        // and refuses every `*` key but one of a model of one value.
        if (the.star) std.debug.assert(the.star_kind == .single_value);
        // Null only for a program the pass did not analyse, whose keys
        // `refuseKey` refused (`.none`); refused here too, so no build mode
        // writes a handler without its pass.
        _ = pg.cx.programGroupsOf(k) orelse return pg.cx.programReport(.update, .not_implemented,
            \\A limit of the compiler: the write-set pass did not analyse this program, so
            \\`browser-inline` cannot say which bindings a message reaches
            \\(`docs/design/browser-inline.md` §8.3; §5, class 4). The program is valid; this is a
            \\defect of the compiler. Report it with the program.
        );
        var out: std.ArrayList(m.Program.BucketRef) = .empty;
        try addRefs(pg.a(), &out, pg.cx.keyBuckets(k));
        if (pg.controls.len != 0) try addRefs(pg.a(), &out, pg.controls[k].items);
        std.mem.sort(m.Program.BucketRef, out.items, {}, refLess);
        return out.items;
    }

    /// `pass` with the buckets of the value holes, which a message the
    /// dispatcher hands writes back (§8.2, amended 2026-12-10, A3).
    fn withValueControls(pg: *Page, pass: []const m.Program.BucketRef) m.Error![]const m.Program.BucketRef {
        if (pg.value_controls.items.len == 0) return pass;
        var out: std.ArrayList(m.Program.BucketRef) = .empty;
        try addRefs(pg.a(), &out, pass);
        try addRefs(pg.a(), &out, pg.value_controls.items);
        std.mem.sort(m.Program.BucketRef, out.items, {}, refLess);
        return out.items;
    }
};

fn refLess(_: void, x: m.Program.BucketRef, y: m.Program.BucketRef) bool {
    if (x.row != y.row) return x.row < y.row;
    return x.bucket < y.bucket;
}

/// An event's listener, planned (`Page.plan`).
const Plan = struct {
    node: m.Node.Index,
    target: ?u32,
    blk: m.Block,
    /// The listener's parameter, when it reads the event.
    event: ?m.Name,
    /// The event's `via` extractor, which `send` applies to the event
    /// before the listener takes what it read.
    read: ?m.Expr,
    /// The key the handler value reaches, and that key's fields; null for
    /// a value that names no key when the program is built, whose message
    /// goes through the dispatcher (§8.3, amended 2026-11-05).
    key: ?u32,
    args: []const m.Expr,
    /// For a null `key`: the message the handler value makes, the value
    /// of `blk`, which `send` evaluates while the event is dispatched.
    message: ?m.Expr = null,
    kind: ?[]const u8,
    flags: m.EventFacts,
};

/// The string form of a unit (`prerender.md` §4.1): code that evaluates
/// each hole's value as a binding would, in its context, and writes the
/// unit's HTML into one string, `out`.
///
/// It writes every end tag but a void element's. §8.2 leaves out the end
/// tags the parser closes the same way, which depends on the next sibling;
/// in the string form a sibling may be an arm `init` hides, and an end tag
/// written is closed by the parser exactly as one left out would be, so the
/// tree is §8.2's either way (§4.2).
const Render = struct {
    pg: *Page,
    /// The string, appended to.
    out: m.Name,
    /// The constant text written since the last value, not yet appended.
    pending: std.ArrayList(u8) = .empty,
    /// The next eager arm's ordinal among the unit's, in document order,
    /// from `base` — the parameter a piece's render function is handed, the
    /// ordinal of its first arm in the unit it is written into — or from 0.
    arm: u32 = 0,
    base: ?m.Name = null,
    /// The value of the `select` whose options are being written, and the
    /// flag that one of them is marked selected by it.
    select: ?Select = null,
    /// The program site's: the route the unit is rendered for, written as
    /// its top element's `data-beni` (`prerender.md` §4.2). Null in a piece.
    route: ?m.Name = null,

    const Select = struct { value: m.Name, marked: m.Name };

    /// An arm's branch, chosen in `blk` once for the sibling arms of one
    /// branch.
    const Taken = struct { ctx: u32, node: m.Node.Index, name: m.Name };

    fn js(r: *Render) m.Js {
        return r.pg.cx.js;
    }

    fn text(r: *Render, bytes: []const u8) m.Error!void {
        try r.pending.appendSlice(r.pg.a(), bytes);
    }

    /// The constant text written so far appended to the string.
    fn flush(r: *Render, blk: m.Block) m.Error!void {
        if (r.pending.items.len == 0) return;
        const js_ = r.js();
        try js_.assign(blk, try js_.name(r.out), try js_.binary(.add, try js_.name(r.out), try js_.string(try r.pg.a().dupe(u8, r.pending.items))));
        r.pending.clearRetainingCapacity();
    }

    /// `e`, a string, appended after the text written so far.
    fn append(r: *Render, blk: m.Block, e: m.Expr) m.Error!void {
        try r.flush(blk);
        const js_ = r.js();
        try js_.assign(blk, try js_.name(r.out), try js_.binary(.add, try js_.name(r.out), e));
    }

    /// The runtime's function `name` of the string form applied to `v`.
    fn runtime(r: *Render, name: []const u8, v: m.Expr) m.Error!m.Expr {
        const js_ = r.js();
        return js_.call(try js_.name(try r.pg.cx.runtime(name)), &.{v});
    }

    /// The unit into `blk`: the string, every node of the view, and the
    /// string returned — with the page's `title` after it, `[html, title]`,
    /// when there is one.
    fn unit(r: *Render, blk: m.Block, title: ?m.Name) m.Error!void {
        const js_ = r.js();
        try js_.let(blk, r.out, try js_.string(""));
        // The program's page begins with its capture script, when its unit
        // listens (`prerender.md` §6.5, amended 2026-10-29).
        if (r.route != null) try r.text(try r.pg.captureScript());
        try r.enter(blk, 0);
        try r.nodes(blk, r.pg.top_nodes, 0);
        try r.flush(blk);
        try js_.@"return"(blk, if (title) |t| try js_.array(&.{ try js_.name(r.out), try js_.name(t) }) else try js_.name(r.out));
    }

    /// Context `c` entered: the `let`s of its root that anything written in
    /// it reads, bound (D-d), and the choices whose only reachable markup is
    /// empty evaluated, as a binding evaluates them.
    fn enter(r: *Render, blk: m.Block, c: u32) m.Error!void {
        const pg = r.pg;
        var reads: std.ArrayList(m.Value.Index) = .empty;
        for (pg.writes.items) |w| if (pg.within(w.ctx, c)) try pg.writeReads(w, &reads);
        for (pg.ctxs.items, 0..) |x, ci| {
            if (ci == c or x.kind != .call or !pg.within(@intCast(ci), c)) continue;
            const call = pg.tree.hole(x.node).call orelse continue;
            for (0..call.args.len) |i| try reads.append(pg.a(), call.args.at(@intCast(i)));
        }
        if (!pg.ctxs.items[c].bare) try pg.bindLets(blk, pg.ctxs.items[c].root, reads.items);
        for (pg.writes.items) |w| if (w.ctx == c and w.what == .observe) {
            try r.js().expression(blk, try pg.cx.programBranchArm(blk, w.what.observe));
        };
    }

    /// The context directly below `c` on the way to `target`, which is
    /// inside it.
    fn below(r: *Render, c: u32, target: u32) u32 {
        var at = target;
        while (r.pg.ctxs.items[at].parent.? != c) at = r.pg.ctxs.items[at].parent.?;
        return at;
    }

    /// `list`, nodes of context `c` or of contexts inside it, into `blk`: a
    /// run of the markup of one call written in place entered once, an arm
    /// written when the branch takes it.
    fn nodes(r: *Render, blk: m.Block, list: []const Html, c: u32) m.Error!void {
        const pg = r.pg;
        const cx = pg.cx;
        var taken: std.ArrayList(Taken) = .empty;
        var i: usize = 0;
        while (i < list.len) {
            const n = list[i];
            if (n.ctx == c) {
                try r.node(blk, n, c);
                i += 1;
                continue;
            }
            const step = r.below(c, n.ctx);
            const x = pg.ctxs.items[step];
            switch (x.kind) {
                .call => {
                    var end = i + 1;
                    while (end < list.len and pg.within(list[end].ctx, step)) end += 1;
                    // The call's arguments are values of the enclosing
                    // root, evaluated as a binding entering it evaluates them.
                    if (pg.tree.hole(x.node).call) |call| {
                        const args = try pg.a().alloc(m.Value.Index, call.args.len);
                        for (args, 0..) |*v, k| v.* = call.args.at(@intCast(k));
                        try cx.rootValues(blk, pg.ctxs.items[c].root, args);
                    }
                    const args = try cx.programInlineArgs(blk, x.node);
                    try cx.programInlineEnter(blk, x.node, args, false);
                    try r.enter(blk, step);
                    try r.nodes(blk, list[i..end], step);
                    cx.programInlineLeave();
                    i = end;
                },
                .arm => {
                    std.debug.assert(n.kind == .element and n.ctx == step);
                    try r.armOf(blk, n, c, step, &taken);
                    i += 1;
                },
            }
        }
    }

    /// Eager arm `step`'s element `n`, in context `c`: written when the
    /// branch takes the arm, and in its place, when it does not, the
    /// comment that names its ordinal (`prerender.md` §4.1, §6.3). An arm
    /// inside it writes nothing then.
    fn armOf(r: *Render, blk: m.Block, n: Html, c: u32, step: u32, taken: *std.ArrayList(Taken)) m.Error!void {
        const pg = r.pg;
        const cx = pg.cx;
        const js_ = r.js();
        const x = pg.ctxs.items[step];
        try r.flush(blk);
        const branch = for (taken.items) |t| {
            if (t.ctx == c and t.node == x.node) break try js_.name(t.name);
        } else blk_: {
            const name = try cx.fresh("arm");
            try js_.constant(blk, name, try cx.programBranchArm(blk, x.node));
            try taken.append(pg.a(), .{ .ctx = c, .node = x.node, .name = name });
            break :blk_ try js_.name(name);
        };
        // Of two arms, the number is the test, as `when`'s: the first arm
        // is shown while it is falsy. Of more, a comparison.
        const shown = if (x.arms > 2)
            try js_.binary(.strict_eq, branch, try js_.number(try std.fmt.allocPrint(pg.a(), "{d}", .{x.arm})))
        else if (x.arm == 0) try js_.unary(.not, branch) else branch;
        const ordinal = r.arm;
        r.arm += 1;
        const then = try js_.block();
        try cx.programBranchEager(x.node, x.arm);
        try r.enter(then, step);
        try r.element(then, n, step);
        cx.programInlineLeave();
        try r.flush(then);
        const otherwise = try js_.block();
        const comment = if (r.base) |base|
            try js_.template(&.{
                .{ .text = "<!--" },
                .{ .expr = try js_.binary(.add, try js_.name(base), try js_.number(try std.fmt.allocPrint(pg.a(), "{d}", .{ordinal}))) },
                .{ .text = "-->" },
            })
        else
            try js_.string(try std.fmt.allocPrint(pg.a(), "<!--{d}-->", .{ordinal}));
        try r.append(otherwise, comment);
        try js_.@"if"(blk, shown, then, otherwise);
    }

    /// One node of context `c`.
    fn node(r: *Render, blk: m.Block, n: Html, c: u32) m.Error!void {
        switch (n.kind) {
            .text => try r.text(n.name),
            .marker => try r.text("<!>"),
            .element => try r.element(blk, n, c),
            .piece => try r.piece(blk, n),
        }
    }

    /// Another module's root, written by the render function its module
    /// wrote for it, handed the ordinal of its first arm and what the
    /// program hands its factory.
    fn piece(r: *Render, blk: m.Block, n: Html) m.Error!void {
        const pg = r.pg;
        const cx = pg.cx;
        const js_ = r.js();
        const u = pg.pieces.items[n.piece];
        const holders = try cx.programRootArgs(blk, u.node, pg.model, pg.cell);
        const args = try pg.a().alloc(m.Expr, 1 + holders.len);
        args[0] = try js_.number(try std.fmt.allocPrint(pg.a(), "{d}", .{r.arm}));
        @memcpy(args[1..], holders);
        r.arm += u.data.arms;
        try r.append(blk, try js_.call(try js_.name(try cx.programPieceName(u.node, u.data.render.?)), args));
    }

    /// Write `wi`'s value, evaluated into `blk` in context `c` and bound:
    /// a text as its binding writes it, a property's value.
    fn value(r: *Render, blk: m.Block, c: u32, wi: u32) m.Error!m.Expr {
        const pg = r.pg;
        const cx = pg.cx;
        const js_ = r.js();
        const w = pg.writes.items[wi];
        const root_ = pg.ctxs.items[c].root;
        const v = switch (w.what) {
            .text => |parts| v: {
                var values: std.ArrayList(m.Value.Index) = .empty;
                for (parts) |part| switch (part) {
                    .value => |x| try values.append(pg.a(), x),
                    else => {},
                };
                try cx.rootValues(blk, root_, values.items);
                const shown = if (parts.len == 1 and parts[0] == .value)
                    try cx.value(parts[0].value)
                else shown: {
                    const tp = try pg.a().alloc(m.TemplatePart, parts.len);
                    for (tp, parts) |*t, part| t.* = switch (part) {
                        .text => |s| .{ .text = s },
                        .value => |x| .{ .expr = try cx.value(x) },
                    };
                    break :shown try js_.template(tp);
                };
                break :v if (w.string) shown else try js_.template(&.{.{ .expr = shown }});
            },
            .prop => |x| switch (x.value) {
                .value => |pv| v: {
                    try cx.rootValues(blk, root_, &.{pv});
                    break :v try cx.value(pv);
                },
                .text => |t| try js_.string(t),
                .literal => |k| try constantValue(pg, k),
            },
            .entry => |x| v: {
                try cx.rootValues(blk, root_, &.{x.value});
                try cx.rootValues(blk, root_, x.parts);
                break :v try cx.value(x.value);
            },
            else => unreachable,
        };
        const name = try cx.fresh("value");
        try js_.constant(blk, name, v);
        return js_.name(name);
    }

    /// A class list's attribute in the string form (`prerender.md` §4.1,
    /// amended 2026-11-23): the baked names of `n`'s `class`
    /// (`attributes[toggles[0].at .. n.classes_end]`, as the markup writes
    /// them), then each toggle's name whose flag is true, in entry order;
    /// with no baked name, the attribute only when some flag is true, as
    /// `toggle` makes it.
    fn classes(r: *Render, blk: m.Block, c: u32, n: Html, toggles: []const Dynamic) m.Error!void {
        const pg = r.pg;
        const js_ = r.js();
        const constant = n.attributes[toggles[0].at..n.classes_end];
        // ` class=…`: the names, unquoted or quoted by `writeValue`.
        var baked: []const u8 = "";
        if (constant.len != 0) {
            const eq = std.mem.indexOfScalar(u8, constant, '=').?;
            baked = constant[eq + 1 ..];
            if (baked[0] == '"') baked = baked[1 .. baked.len - 1];
        }
        var parts: std.ArrayList(m.TemplatePart) = .empty;
        for (toggles) |d| {
            const x = pg.writes.items[d.write].what.entry;
            const v = try r.value(blk, c, d.write);
            // The name as a double-quoted value reads it back (the review:
            // `a&b`, `q"x`), as `writeValue` writes a baked one.
            var shown: std.ArrayList(u8) = .empty;
            try shown.append(pg.a(), ' ');
            try escapeAttribute(pg.a(), &shown, x.name);
            try parts.append(pg.a(), .{ .expr = try js_.cond(v, try js_.string(shown.items), try js_.string("")) });
        }
        if (baked.len != 0) {
            try r.text(" class=\"");
            try r.text(baked);
            try r.append(blk, try js_.template(parts.items));
            try r.text("\"");
            return;
        }
        try r.flush(blk);
        const names = try pg.cx.fresh("classes");
        try js_.constant(blk, names, try js_.template(parts.items));
        const yes = try js_.block();
        const written = try js_.template(&.{ .{ .text = " class=\"" }, .{ .expr = try js_.call(try js_.member(try js_.name(names), "slice"), &.{try js_.number("1")}) }, .{ .text = "\"" } });
        try js_.assign(yes, try js_.name(r.out), try js_.binary(.add, try js_.name(r.out), written));
        try js_.@"if"(blk, try js_.binary(.strict_ne, try js_.name(names), try js_.string("")), yes, null);
    }

    /// ` name="value"`, the value a string of `v`, escaped.
    fn quoted(r: *Render, blk: m.Block, name: []const u8, v: m.Expr) m.Error!void {
        try r.text(" ");
        try r.text(name);
        try r.text("=\"");
        try r.append(blk, try r.runtime("escapeAttribute", try r.js().template(&.{.{ .expr = v }})));
        try r.text("\"");
    }

    /// Element `n` of context `c`: its start tag with every attribute
    /// `init` gives a value, its text or its children, and its end tag.
    fn element(r: *Render, blk: m.Block, n: Html, c: u32) m.Error!void {
        const pg = r.pg;
        const js_ = r.js();
        try r.text("<");
        try r.text(n.name);
        var at: usize = 0;
        // A control's value that is its content, or its options'.
        var content: ?m.Expr = null;
        var chosen: ?m.Expr = null;
        var i: usize = 0;
        while (i < n.dynamic.len) : (i += 1) {
            const d = n.dynamic[i];
            try r.text(n.attributes[at..d.at]);
            at = d.at;
            // A class list's toggles, all at the attribute's start: the
            // attribute as the first pass leaves it (`prerender.md` §4.1,
            // amended 2026-11-23), in place of its baked names.
            if (pg.writes.items[d.write].what == .entry) {
                var end = i;
                while (end < n.dynamic.len and n.dynamic[end].at == d.at and pg.writes.items[n.dynamic[end].write].what == .entry) end += 1;
                try r.classes(blk, c, n, n.dynamic[i..end]);
                at = n.classes_end;
                i = end - 1;
                continue;
            }
            const x = pg.writes.items[d.write].what.prop;
            const v = try r.value(blk, c, d.write);
            if (!x.attribute_only and x.key == null and std.mem.eql(u8, n.name, "textarea")) {
                content = v;
            } else if (!x.attribute_only and x.key == null and std.mem.eql(u8, n.name, "select")) {
                chosen = v;
            } else if (x.boolean) {
                // A boolean attribute: present when true.
                try r.flush(blk);
                const yes = try js_.block();
                try js_.assign(yes, try js_.name(r.out), try js_.binary(.add, try js_.name(r.out), try js_.string(try std.fmt.allocPrint(pg.a(), " {s}", .{x.attribute}))));
                try js_.@"if"(blk, v, yes, null);
            } else try r.quoted(blk, x.attribute, if (x.url) try r.runtime("safeUrl", v) else v);
        }
        try r.text(n.attributes[at..]);
        // An option whose value is the `select`'s: the first such is
        // marked selected, as the select's `value` selects it.
        if (std.mem.eql(u8, n.name, "option")) if (r.select) |s| if (n.value) |own| {
            try r.flush(blk);
            const yes = try js_.block();
            try js_.assign(yes, try js_.name(r.out), try js_.binary(.add, try js_.name(r.out), try js_.string(" selected")));
            try js_.assign(yes, try js_.name(s.marked), try js_.literal(.true));
            const test_ = try js_.binary(.logical_and, try js_.unary(.not, try js_.name(s.marked)), try js_.binary(.strict_eq, try js_.name(s.value), try js_.string(own)));
            try js_.@"if"(blk, test_, yes, null);
        };
        // The unit's top element carries the route it was rendered for,
        // which the hydrating client hands `init` (`prerender.md` §4.2,
        // §7.3).
        if (n.target == null and c == 0 and !pg.piece) try r.quoted(blk, "data-beni", try js_.name(r.route.?));
        try r.text(">");
        if (n.void) return;
        const pre = std.mem.eql(u8, n.name, "pre") or std.mem.eql(u8, n.name, "textarea") or std.mem.eql(u8, n.name, "listing");
        const escape = if (pre) "escapePre" else "escape";
        for (pg.writes.items, 0..) |w, wi| {
            if (w.what != .text or w.target != n.target or w.ctx != c) continue;
            try r.append(blk, try r.runtime(escape, try r.value(blk, c, @intCast(wi))));
        }
        if (content) |v| try r.append(blk, try r.runtime(escape, try js_.template(&.{.{ .expr = v }})));
        const outer = r.select;
        if (chosen) |v| {
            const value_name = try pg.cx.fresh("chosen");
            try js_.constant(blk, value_name, v);
            const marked = try pg.cx.fresh("marked");
            try js_.let(blk, marked, try js_.literal(.false));
            r.select = .{ .value = value_name, .marked = marked };
        }
        try r.nodes(blk, n.children, c);
        r.select = outer;
        try r.text("</");
        try r.text(n.name);
        try r.text(">");
    }
};

/// A constant's value in code: a message written as a literal (§8.2,
/// amended 2026-12-10).
fn constantValue(pg: *Page, c: m.Constant) m.Error!m.Expr {
    const js = pg.cx.js;
    return switch (c.kind) {
        .string => js.string(pg.tree.string(c.text)),
        .number => js.number(pg.tree.string(c.text)),
        .bool => js.literal(if (c.bool) .true else .false),
        else => later(pg.cx, .none, "a message written as this literal"),
    };
}

/// The root of the first arm of branch `br` written in place — markup, or a
/// call of a function whose body is markup — or null when the branch has
/// none, or has an arm that is markup computed at run time: then the hole
/// is a markup value (§8.2, amended 2026-12-10).
fn inPlaceRoot(br: m.Program.Branch) ?m.Root.Index {
    var first: ?m.Root.Index = null;
    for (br.arms) |arm| switch (arm.what) {
        .markup, .call => |r| if (first == null) {
            first = r;
        },
        .value => if (!arm.dead and !arm.never) return null,
    };
    return first;
}

fn textHole(kind: m.HoleKind) bool {
    return switch (kind) {
        .text_string, .text_number, .text_char, .text_bool => true,
        else => false,
    };
}

/// The attributes of a control whose write may change its value or
/// checkedness by the HTML standard's own steps: a new `type` sanitises the
/// value, `min`, `max` and `step` clamp a range's, `multiple` and `size`
/// make a select choose again (`backend.md` §15.3, the runtime's marks;
/// `browser-inline.md` §8.3, amended 2026-12-31).
fn resetting(name: []const u8) bool {
    for ([_][]const u8{ "type", "min", "max", "step", "multiple", "size" }) |x| {
        if (std.mem.eql(u8, x, name)) return true;
    }
    return false;
}

fn resettingWrite(w: Write) bool {
    return w.what == .prop and resetting(w.what.prop.attribute);
}

fn sameElement(x: Write, y: Write) bool {
    return x.ctx == y.ctx and x.target == y.target;
}

/// Whether one of the row's writes `ops` is of the element at `target`
/// and can change what a control shows (`resetting`).
fn resetLater(ops: []const RowOp, target: ?u32) bool {
    for (ops) |op| {
        if (op.target != target) return false;
        if (op.what == .prop and resetting(op.what.prop.attribute)) return true;
    }
    return false;
}

/// The boolean attributes whose DOM property has the attribute's name and
/// reflects it (`browser-inline.md` §8.2).
fn isBoolProperty(name: []const u8) bool {
    for ([_][]const u8{ "disabled", "hidden", "multiple", "open", "required" }) |x| {
        if (std.mem.eql(u8, x, name)) return true;
    }
    return false;
}

fn sorted(a: std.mem.Allocator, groups: []const u32) ![]const u32 {
    const out = try a.dupe(u32, groups);
    std.mem.sort(u32, out, {}, std.sort.asc(u32));
    var n: usize = 0;
    for (out) |g| {
        if (n != 0 and out[n - 1] == g) continue;
        out[n] = g;
        n += 1;
    }
    return out[0..n];
}

/// A handler's name hint from its key's name: its letters and digits.
fn handlerHint(key: []const u8) []const u8 {
    var end: usize = 0;
    while (end < key.len and std.ascii.isAlphanumeric(key[end])) end += 1;
    return if (end == 0) "Key" else key[0..end];
}

// ---- The markup string (§8.2) -------------------------------------------

/// A constant attribute, written into `out`.
fn writeAttribute(a: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8, c: m.Constant, tree: *const m.Tree) !void {
    switch (c.kind) {
        .string => try writeValue(a, out, name, tree.string(c.text)),
        // The text of its value, which is what a binding of a number that
        // changes writes: `tabindex={0x10}` is `tabindex="16"`
        // (`language.md` §11.5).
        .number => try writeValue(a, out, name, try m.numberText(a, tree.string(c.text))),
        .bool => if (c.bool) {
            try out.append(a, ' ');
            try out.appendSlice(a, name);
        },
        .none => {
            try out.append(a, ' ');
            try out.appendSlice(a, name);
        },
        else => {},
    }
}

/// Whether the `browser` runtime's `safeUrl` refuses `url`, as the `dom`
/// lowering decides a constant one (`platforms/browser/zig/dom.zig`,
/// `scriptUrl`, whose pattern this is): `^[\s\x00-\x20]*(javascript:|
/// data:text/html[,;])`, letters in any case and `\s` between any two, or
/// null when the answer turns on a character outside ASCII, which `\s` may
/// match.
fn scriptUrl(url: []const u8) ?bool {
    var i: usize = 0;
    while (i < url.len and url[i] <= 0x20) i += 1;
    if (i < url.len and url[i] >= 0x80) return null;
    const javascript = scriptPrefix(url, i, "javascript:") orelse return null;
    if (javascript) return true;
    return scriptPrefix(url, i, "data:text/html");
}

fn scriptPrefix(url: []const u8, start: usize, word: []const u8) ?bool {
    var i = start;
    const html = word[word.len - 1] == 'l';
    for (word, 0..) |w, n| {
        if (n != 0) {
            while (i < url.len and isUrlSpace(url[i])) i += 1;
        }
        if (i == url.len) return false;
        if (url[i] >= 0x80) return null;
        if (std.ascii.toLower(url[i]) != w) return false;
        i += 1;
    }
    if (!html) return true;
    while (i < url.len and isUrlSpace(url[i])) i += 1;
    if (i == url.len) return false;
    if (url[i] >= 0x80) return null;
    return url[i] == ',' or url[i] == ';';
}

/// `\s` in ASCII.
fn isUrlSpace(c: u8) bool {
    return (c >= 0x09 and c <= 0x0D) or c == ' ';
}

test "a constant URL is checked as the browser runtime's safeUrl checks it" {
    const t = std.testing;
    try t.expectEqual(@as(?bool, false), scriptUrl("/blog/7"));
    try t.expectEqual(@as(?bool, true), scriptUrl(" \x01\tJaVa\nscript :x"));
    try t.expectEqual(@as(?bool, true), scriptUrl("DATA: text / html ;base64,eA=="));
    try t.expectEqual(@as(?bool, false), scriptUrl("javascript.html"));
    try t.expectEqual(@as(?bool, null), scriptUrl("\xc2\xa0javascript:x"));
    try t.expectEqual(@as(?bool, false), scriptUrl("/caf\xc3\xa9"));
}

/// A class or style list entry's write (§8.2, *A class or style list*):
/// `toggle(node, name, flag)` or `style(node, name, value)`, through the
/// runtime, which compares first.
fn entryCall(cx: *m.Context, node: m.Expr, e: Entry, value: m.Expr) m.Error!m.Expr {
    const js = cx.js;
    if (e.whole) return js.call(try js.name(try cx.runtime(if (e.style) "styles" else "classes")), &.{ node, value });
    return js.call(try js.name(try cx.runtime(if (e.style) "style" else "toggle")), &.{ node, try js.string(e.name), value });
}

/// ` name=value`: unquoted where the parser reads it back so, bare when
/// empty, double-quoted otherwise.
fn writeValue(a: std.mem.Allocator, out: *std.ArrayList(u8), name: []const u8, value: []const u8) !void {
    try out.append(a, ' ');
    try out.appendSlice(a, name);
    if (value.len == 0) return;
    try out.append(a, '=');
    if (unquoted(value)) return escapeAmpersand(a, out, value);
    try out.append(a, '"');
    try escapeAttribute(a, out, value);
    try out.append(a, '"');
}

/// Whether an attribute value reads back the same unquoted: none of the
/// characters that end or change an unquoted value.
fn unquoted(value: []const u8) bool {
    for (value) |ch| switch (ch) {
        ' ', '\t', '\n', '\x0c', '\r', '"', '\'', '=', '<', '>', '`' => return false,
        else => {},
    };
    return true;
}

fn escapeAmpersand(a: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    for (text) |c| switch (c) {
        '&' => try out.appendSlice(a, "&amp;"),
        else => try out.append(a, c),
    };
}

/// Text as the parser of an element's ordinary content reads it back.
fn escapeText(a: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    for (text) |c| switch (c) {
        '&' => try out.appendSlice(a, "&amp;"),
        '<' => try out.appendSlice(a, "&lt;"),
        '\r' => try out.appendSlice(a, "&#13;"),
        else => try out.append(a, c),
    };
}

/// A double-quoted attribute value as the parser reads it back.
fn escapeAttribute(a: std.mem.Allocator, out: *std.ArrayList(u8), text: []const u8) !void {
    for (text) |c| switch (c) {
        '&' => try out.appendSlice(a, "&amp;"),
        '<' => try out.appendSlice(a, "&lt;"),
        '"' => try out.appendSlice(a, "&quot;"),
        '\r' => try out.appendSlice(a, "&#13;"),
        else => try out.append(a, c),
    };
}

/// The nodes the parser makes of `nodes`' string, as the runtime's `built`
/// takes them under Trusted Types (§8.2, amended 2026-12-11): a string a
/// text node, `0` an empty comment, `[name, attributes, …children]` an
/// element, its attributes `0` or `[name, value, …]`, a name the parser
/// puts in a namespace on a foreign element `[namespace, name]`. Made from
/// the tree `serialise` writes, so it is the tree the parser makes of that
/// string: adjacent texts are one node, the references `escapeText` and
/// `escapeAttribute` write are decoded, an empty text is no node, a newline
/// that begins a `pre`'s, a `listing`'s or a `textarea`'s text is dropped,
/// and an attribute written twice keeps its first value. `ns`: the
/// namespace `nodes` stand in; `parent`: their parent's name, if any. A
/// piece's node is its export, `pg`'s piece names.
fn describe(cx: *m.Context, pg: ?*Page, nodes: []const Html, ns: parser.Namespace, parent: ?[]const u8) m.Error!m.Expr {
    var out: std.ArrayList(m.Expr) = .empty;
    try describeInto(cx, pg, &out, nodes, ns, parent);
    return cx.js.array(out.items);
}

fn describeInto(cx: *m.Context, pg: ?*Page, out: *std.ArrayList(m.Expr), nodes: []const Html, ns: parser.Namespace, parent: ?[]const u8) m.Error!void {
    const a = cx.arena;
    const js = cx.js;
    var text: std.ArrayList(u8) = .empty;
    // Whether the text being read is the parent's first child.
    var first = true;
    var at_start = false;
    for (nodes) |n| {
        if (n.kind == .text) {
            if (text.items.len == 0) at_start = first;
            try decodeInto(a, &text, n.name);
            if (text.items.len != 0) first = false;
            continue;
        }
        try describeText(cx, out, &text, at_start, parent);
        first = false;
        switch (n.kind) {
            .text => unreachable,
            .marker => try out.append(a, try js.number("0")),
            .piece => {
                // Only the page's string holds a piece's mark.
                const page = pg.?;
                const u = page.pieces.items[n.piece];
                try out.append(a, try js.name(try cx.programPieceName(u.node, u.data.html)));
            },
            .element => {
                var items: std.ArrayList(m.Expr) = .empty;
                try items.append(a, try js.string(n.name));
                // The element's own namespace, as the parser gives it: `svg` and
                // `math` open theirs, any other is its place's.
                const own: parser.Namespace = if (std.mem.eql(u8, n.name, "svg")) .svg else if (std.mem.eql(u8, n.name, "math")) .mathml else ns;
                try items.append(a, try describeAttributes(cx, n.attributes, own != .html));
                if (!n.void) {
                    // The children of an integration point are HTML's again.
                    const inner: parser.Namespace = if (own == .svg and isAmong(n.name, &.{ "foreignObject", "desc", "title" }))
                        .html
                    else if (own == .mathml and isAmong(n.name, &.{ "mi", "mo", "mn", "ms", "mtext" }))
                        .html
                    else
                        own;
                    try describeInto(cx, pg, &items, n.children, inner, n.name);
                }
                try out.append(a, try js.array(items.items));
            },
        }
    }
    try describeText(cx, out, &text, at_start, parent);
}

/// The text read since the last node, as one text node, unless it is empty;
/// a newline that begins the first child of a `pre`, a `listing` or a
/// `textarea` is dropped, as the parser drops it.
fn describeText(cx: *m.Context, out: *std.ArrayList(m.Expr), text: *std.ArrayList(u8), at_start: bool, parent: ?[]const u8) m.Error!void {
    if (text.items.len == 0) return;
    var t = text.items;
    if (at_start and parent != null and isAmong(parent.?, &.{ "pre", "listing", "textarea" }) and t[0] == '\n') t = t[1..];
    if (t.len != 0) try out.append(cx.arena, try cx.js.string(try cx.arena.dupe(u8, t)));
    text.clearRetainingCapacity();
}

/// An element's written attributes (` name`, ` name=value`, ` name="value"`)
/// as `built` takes them: `0` for none, or `[name, value, …]`, references
/// decoded, a name the parser puts in a namespace on a `foreign` element
/// `[namespace, name]`, and a name written again left out, as the parser
/// leaves it.
fn describeAttributes(cx: *m.Context, written: []const u8, foreign: bool) m.Error!m.Expr {
    const a = cx.arena;
    const js = cx.js;
    var items: std.ArrayList(m.Expr) = .empty;
    var seen: std.ArrayList([]const u8) = .empty;
    var j: usize = 0;
    while (j < written.len) {
        if (written[j] == ' ') {
            j += 1;
            continue;
        }
        const start = j;
        while (j < written.len and written[j] != '=' and written[j] != ' ') j += 1;
        const name = written[start..j];
        var value: std.ArrayList(u8) = .empty;
        if (j < written.len and written[j] == '=') {
            j += 1;
            if (j < written.len and written[j] == '"') {
                const close = std.mem.indexOfScalarPos(u8, written, j + 1, '"') orelse written.len;
                try decodeInto(a, &value, written[j + 1 .. close]);
                j = @min(close + 1, written.len);
            } else {
                const v = j;
                while (j < written.len and written[j] != ' ') j += 1;
                try decodeInto(a, &value, written[v..j]);
            }
        }
        const again = for (seen.items) |s| {
            if (std.ascii.eqlIgnoreCase(s, name)) break true;
        } else false;
        if (again) continue;
        try seen.append(a, name);
        const space: ?[]const u8 = if (foreign) attributeNamespace(name) else null;
        try items.append(a, if (space) |uri| try js.array(&.{ try js.string(uri), try js.string(name) }) else try js.string(name));
        try items.append(a, try js.string(value.items));
    }
    if (items.items.len == 0) return js.number("0");
    return js.array(items.items);
}

/// `bytes` with the references `escapeText` and `escapeAttribute` write
/// decoded.
fn decodeInto(a: std.mem.Allocator, out: *std.ArrayList(u8), bytes: []const u8) !void {
    var i: usize = 0;
    while (i < bytes.len) {
        if (bytes[i] == '&') {
            const refs = [_]struct { []const u8, u8 }{ .{ "&amp;", '&' }, .{ "&lt;", '<' }, .{ "&quot;", '"' }, .{ "&#13;", '\r' } };
            const found = for (refs) |r| {
                if (std.mem.startsWith(u8, bytes[i..], r[0])) break r;
            } else null;
            if (found) |r| {
                try out.append(a, r[1]);
                i += r[0].len;
                continue;
            }
        }
        try out.append(a, bytes[i]);
        i += 1;
    }
}

fn isAmong(s: []const u8, names: []const []const u8) bool {
    for (names) |x| if (std.mem.eql(u8, s, x)) return true;
    return false;
}

/// The namespace `built` builds a template's top nodes in: null for HTML's.
fn nsValue(cx: *m.Context, ns: parser.Namespace) m.Error!m.Expr {
    return switch (ns) {
        .html => cx.js.literal(.null),
        .svg => cx.js.string("http://www.w3.org/2000/svg"),
        .mathml => cx.js.string("http://www.w3.org/1998/Math/MathML"),
    };
}

/// `nodes`, the children of `parent` (null: the string's top level), into
/// `out`, each end tag left out where the parser closes the element there
/// as the end tag would: an optional one (`optionalEnd`), and any at the
/// very end of the string (`at_end`), which the parser closes at the end of
/// its input.
/// `at_end`: `nodes` end the whole string the parser reads — every end
/// tag of the last node's path is left out, which only the end of the input
/// closes as the end tags would, so the caller never appends to it.
fn serialise(a: std.mem.Allocator, out: *std.ArrayList(u8), nodes: []const Html, parent: ?[]const u8, at_end: bool) !void {
    _ = try serialiseOpen(a, out, nodes, parent, at_end, false);
}

/// `serialise`, and whether the last node is an element other than a `<p>`
/// whose end tag it left out: that element is still open, and a start tag
/// that would close the parent stops at it — an `<li>` stops its search at a
/// `<dd>`, a special element — so the parent then keeps its own end tag
/// before a sibling (`<ul><li><dd>x</li><li>`; the review of S1's first
/// pull request).
/// `in_select`: `nodes` are inside a `<select>`, where every end tag is
/// written, the select's own included (`optionalEnd`).
fn serialiseOpen(a: std.mem.Allocator, out: *std.ArrayList(u8), nodes: []const Html, parent: ?[]const u8, at_end: bool, in_select: bool) !bool {
    var open = false;
    for (nodes, 0..) |n, i| {
        open = false;
        const next: ?Html = if (i + 1 < nodes.len) nodes[i + 1] else null;
        switch (n.kind) {
            .text => try out.appendSlice(a, n.name),
            // An empty comment, as dom-expressions writes one (§8.2, amended
            // 2026-11-24): the parser keeps it in place, between texts.
            .marker => try out.appendSlice(a, "<!>"),
            // A mark the mount replaces with the piece's string: the piece
            // writes every end tag of its own, so nothing of it is open.
            .piece => try out.print(a, "\x00{d}\x00", .{n.piece}),
            .element => {
                try out.append(a, '<');
                try out.appendSlice(a, n.name);
                try out.appendSlice(a, n.attributes);
                try out.append(a, '>');
                if (n.void) continue;
                const select = in_select or std.mem.eql(u8, n.name, "select");
                const last = next == null and at_end and !select;
                const child_open = try serialiseOpen(a, out, n.children, n.name, last, select);
                const popped = next == null and !select and if (parent) |p| poppedAtEnd(n, p) else false;
                if (!select and (last or popped or (optionalEnd(n.name, next, parent) and (next == null or !child_open)))) {
                    open = !std.mem.eql(u8, n.name, "p");
                    continue;
                }
                try out.appendSlice(a, "</");
                try out.appendSlice(a, n.name);
                try out.append(a, '>');
            },
        }
    }
    return open;
}

/// Whether element `name`'s end tag may be left out when `next` follows it
/// (null: its parent ends), in `parent` (null: unknown) — only where the
/// HTML standard's tree builder (§13.2.6) closes the element there exactly
/// as the end tag would:
///
/// - before a next sibling, the start tags that close it: an `<li>` an
///   open `<li>`, a `<dt>` or `<dd>` either, a cell a cell, a row a row, a
///   row group a row group, and the block elements whose start tag closes a `<p>` in
///   button scope (not `<table>`, which does only outside quirks mode, nor
///   `<form>`, which depends on the form pointer);
/// - at its parent's end, only a parent whose end tag generates implied end
///   tags (`impliesEnds`): any other end tag — `</span>`, `</label>`,
///   `</em>`, a custom element's — meets the open `<p>`, `<li>` or `<dd>`,
///   a special element, and is ignored, or runs the adoption agency for a
///   formatting element, which builds the tree anew.
///
/// The rules follow the HTML Living Standard's tree construction as parse5
/// 7.3.0 implements it (`tests/browser/parse5.mjs`), the parser the gates
/// check every page with: the standard before its rework of `select`
/// parsing for the customizable `<select>`, which replaced the "in select"
/// insertion mode. Nothing here depends on that mode: inside a `<select>`
/// every end tag is written (`serialiseOpen`'s `in_select`), so an
/// `<option>`, an `<optgroup>` and whatever they hold close where the tree
/// says under either revision (`browser/inline/SelectEndTags`).
fn optionalEnd(name: []const u8, next: ?Html, parent: ?[]const u8) bool {
    const eql = std.mem.eql;
    const nextIs = struct {
        fn f(n: ?Html, names: []const []const u8) bool {
            const x = n orelse return false;
            if (x.kind != .element) return false;
            for (names) |s| if (std.mem.eql(u8, s, x.name)) return true;
            return false;
        }
    }.f;
    const among = struct {
        fn f(s: []const u8, names: []const []const u8) bool {
            for (names) |x| if (std.mem.eql(u8, s, x)) return true;
            return false;
        }
    }.f;
    // At the parent's end: a parent known to close it.
    const ends = next == null and if (parent) |p| impliesEnds(p) or
        // A cell's end closes it, and a row's end closes a cell.
        (among(name, &.{ "td", "th" }) and eql(u8, p, "tr")) or
        (eql(u8, name, "tr") and among(p, &.{ "tbody", "thead", "tfoot" })) else false;
    if (eql(u8, name, "li")) return ends or nextIs(next, &.{"li"});
    if (eql(u8, name, "dt")) return nextIs(next, &.{ "dt", "dd" });
    if (eql(u8, name, "dd")) return ends or nextIs(next, &.{ "dt", "dd" });
    if (eql(u8, name, "td") or eql(u8, name, "th")) return ends or nextIs(next, &.{ "td", "th" });
    if (eql(u8, name, "tr")) return ends or nextIs(next, &.{"tr"});
    if (eql(u8, name, "thead")) return nextIs(next, &.{ "tbody", "tfoot" });
    if (eql(u8, name, "tbody")) return ends or nextIs(next, &.{ "tbody", "tfoot" });
    if (eql(u8, name, "p")) return ends or nextIs(next, &.{ "address", "article", "aside", "blockquote", "details", "dialog", "div", "dl", "fieldset", "figcaption", "figure", "footer", "h1", "h2", "h3", "h4", "h5", "h6", "header", "hgroup", "hr", "main", "menu", "nav", "ol", "p", "pre", "search", "section", "ul" });
    return false;
}

/// Whether element `n`, the last node of a `parent`, needs no end tag of
/// its own (#916): `parent`'s end tag is one that pops every element open
/// above it (§13.2.6.4.7, *An end tag whose tag name is one of: "address",
/// …*), and `n` and every element its end tag leaves open below it —
/// its last child, when that one's end tag is left out too — is one that
/// pop closes exactly as its own end tag would (`poppable`), of another
/// name than `parent`'s, whose end tag would otherwise be the one the
/// parser matches. `<section><header><aside><p>x</section>`.
fn poppedAtEnd(n: Html, parent: []const u8) bool {
    if (!popsToSelf(parent)) return false;
    return openChainPoppable(n, parent);
}

/// Whether element `n` and the elements left open at its end are each
/// poppable and none is named `parent`.
fn openChainPoppable(n: Html, parent: []const u8) bool {
    if (n.kind != .element or n.void) return true;
    if (!poppable(n.name) or std.mem.eql(u8, n.name, parent)) return false;
    const last = if (n.children.len == 0) return true else n.children[n.children.len - 1];
    if (last.kind != .element or last.void) return true;
    // The last child's end tag is left out when `n`'s end pops it, or
    // where `optionalEnd` says `n`'s end closes it.
    const left_open = poppedAtEnd(last, n.name) or optionalEnd(last.name, null, n.name);
    return !left_open or openChainPoppable(last, parent);
}

/// The end tags that pop every element above their own: the list of
/// §13.2.6.4.7 but `listing` and `pre`, which nothing here writes open.
fn popsToSelf(name: []const u8) bool {
    for ([_][]const u8{
        "address", "article", "aside", "blockquote", "button", "center", "details", "dialog", "dir", "div", "dl", "fieldset", "figcaption", "figure", "footer", "header", "hgroup", "main", "menu", "nav", "ol", "search", "section", "summary", "ul",
    }) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

/// The elements a pop closes exactly as their end tags would: none is a
/// formatting element, which the list of active formatting elements would
/// open again after the pop; nor a `form`, whose end tag also clears the
/// form element pointer; nor a scope's boundary, a table's part, a
/// `select` or a `template`, which change the insertion mode.
fn poppable(name: []const u8) bool {
    for ([_][]const u8{
        "address", "article", "aside", "blockquote", "button", "details", "dialog", "div",  "dl",    "dd",     "dt", "fieldset", "figcaption", "figure", "footer", "header", "hgroup", "main", "menu", "nav", "ol", "ul", "li", "search", "section", "summary",
        "h1",      "h2",      "h3",    "h4",         "h5",     "h6",      "p",      "span", "label", "output",
    }) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

/// Whether the end tag of `name` generates implied end tags (§13.2.6.4.7):
/// it closes an open `<p>`, `<li>`, `<dd>`, `<dt>`, `<rp>` or `<rt>` inside it
/// (and an `<option>` or `<optgroup>`, whose end tags are always written).
fn impliesEnds(name: []const u8) bool {
    for ([_][]const u8{
        "address", "article", "aside", "blockquote", "button", "center", "details", "dialog", "dir", "div", "dl", "fieldset", "figcaption", "figure", "footer", "header", "hgroup", "listing", "main", "menu", "nav", "ol", "pre", "search", "section", "summary", "ul",
        "li",      "dd",      "dt",    "h1",         "h2",     "h3",     "h4",      "h5",     "h6",  "td",  "th", "caption",  "body",       "html",
    }) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

test "text and attribute values are escaped as the parser reads them back" {
    const t = std.testing;
    var out: std.ArrayList(u8) = .empty;
    defer out.deinit(t.allocator);
    try escapeText(t.allocator, &out, "a < b & \"c\"\r");
    try t.expectEqualStrings("a &lt; b &amp; \"c\"&#13;", out.items);
    out.clearRetainingCapacity();
    try escapeAttribute(t.allocator, &out, "a < b & \"c\"");
    try t.expectEqualStrings("a &lt; b &amp; &quot;c&quot;", out.items);
}

test "an attribute value is unquoted only where the parser reads it back so" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    var out: std.ArrayList(u8) = .empty;
    try writeValue(a, &out, "data-role", "inc");
    try writeValue(a, &out, "title", "a b");
    try writeValue(a, &out, "data-x", "");
    try writeValue(a, &out, "data-y", "x&y");
    try t.expectEqualStrings(" data-role=inc title=\"a b\" data-x data-y=x&amp;y", out.items);
}

test "optional end tags and the closing run are left out" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const li = Html{ .kind = .element, .name = "li", .children = &.{.{ .kind = .text, .name = "x" }} };
    const p = Html{ .kind = .element, .name = "p" };
    const button = Html{ .kind = .element, .name = "button" };
    const div = Html{ .kind = .element, .name = "div" };
    const ul = Html{ .kind = .element, .name = "ul", .children = &.{ li, li } };
    const section = Html{ .kind = .element, .name = "section", .children = &.{ ul, p, button, p, div, p } };
    var out: std.ArrayList(u8) = .empty;
    try serialise(a, &out, &.{section}, null, false);
    try t.expectEqualStrings("<section><ul><li>x<li>x</ul><p></p><button></button><p><div></div><p></section>", out.items);
    out.clearRetainingCapacity();
    try serialise(a, &out, &.{section}, null, true);
    try t.expectEqualStrings("<section><ul><li>x<li>x</ul><p></p><button></button><p><div></div><p>", out.items);
    // A `<p>` at the end of an `<a>` keeps its end tag.
    out.clearRetainingCapacity();
    try serialise(a, &out, &.{.{ .kind = .element, .name = "a", .children = &.{p} }}, null, false);
    try t.expectEqualStrings("<a><p></p></a>", out.items);
}

/// The child indices from `nodes`, the top element's children, down to the
/// element of place `target` among its descendants in document order.
/// Null when two texts stand side by side on the way, which the parser
/// makes one node.
fn pathOf(a: std.mem.Allocator, nodes: []const Html, target: u32) !?[]const u32 {
    var path: std.ArrayList(u32) = .empty;
    var count: u32 = 0;
    if (!try find(a, nodes, target, &count, &path)) return null;
    var level = nodes;
    for (path.items) |i| {
        for (level[0..i], 0..) |n, j| if (n.kind == .text and j + 1 < level.len and level[j + 1].kind == .text) return null;
        level = level[i].children;
    }
    return path.items;
}

fn find(a: std.mem.Allocator, nodes: []const Html, target: u32, count: *u32, path: *std.ArrayList(u32)) !bool {
    for (nodes, 0..) |n, i| {
        if (n.kind != .element) continue;
        try path.append(a, @intCast(i));
        if (count.* == target) return true;
        count.* += 1;
        if (try find(a, n.children, target, count, path)) return true;
        _ = path.pop();
    }
    return false;
}

test "an end tag is left out only where the parser closes the element there" {
    // Each case's expectation is what the HTML standard's tree builder
    // (§13.2.6) makes of the string: the parent's end tag closes an open
    // `<p>`, `<li>`, `<dd>` only when it generates implied end tags, and a
    // formatting or phrasing parent's does not, so the end tag stays.
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    const el = struct {
        fn f(name: []const u8, children: []const Html) Html {
            return .{ .kind = .element, .name = name, .children = children };
        }
    }.f;
    const x: Html = .{ .kind = .text, .name = "x" };
    const cases = [_]struct { tree: Html, html: []const u8 }{
        .{ .tree = el("div", &.{el("p", &.{x})}), .html = "<div><p>x</div>" },
        .{ .tree = el("button", &.{el("p", &.{x})}), .html = "<button><p>x</button>" },
        .{ .tree = el("label", &.{el("p", &.{x})}), .html = "<label><p>x</p></label>" },
        .{ .tree = el("em", &.{el("p", &.{x})}), .html = "<em><p>x</p></em>" },
        .{ .tree = el("span", &.{el("li", &.{x})}), .html = "<span><li>x</li></span>" },
        .{ .tree = el("output", &.{el("dd", &.{x})}), .html = "<output><dd>x</dd></output>" },
        .{ .tree = el("x-y", &.{el("p", &.{x})}), .html = "<x-y><p>x</p></x-y>" },
        .{ .tree = el("a", &.{el("p", &.{x})}), .html = "<a><p>x</p></a>" },
        .{ .tree = el("ul", &.{ el("li", &.{x}), el("li", &.{x}) }), .html = "<ul><li>x<li>x</ul>" },
        .{ .tree = el("dl", &.{ el("dt", &.{x}), el("dd", &.{x}) }), .html = "<dl><dt>x<dd>x</dl>" },
        .{ .tree = el("section", &.{ el("p", &.{x}), el("div", &.{}) }), .html = "<section><p>x<div></section>" },
        .{ .tree = el("div", &.{ el("p", &.{x}), el("span", &.{}) }), .html = "<div><p>x</p><span></div>" },
        .{ .tree = el("div", &.{ el("p", &.{x}), el("table", &.{}) }), .html = "<div><p>x</p><table></table></div>" },
        // An end tag that pops every element open above it closes the last
        // child's open elements (#916), unless one is a formatting element,
        // which the parser opens again, a `form`, a table, or of its name.
        .{ .tree = el("section", &.{el("header", &.{el("aside", &.{el("p", &.{x})})})}), .html = "<section><header><aside><p>x</section>" },
        .{ .tree = el("div", &.{el("b", &.{x})}), .html = "<div><b>x</b></div>" },
        .{ .tree = el("div", &.{el("form", &.{})}), .html = "<div><form></form></div>" },
        .{ .tree = el("div", &.{el("table", &.{})}), .html = "<div><table></table></div>" },
        .{ .tree = el("div", &.{el("div", &.{x})}), .html = "<div><div>x</div></div>" },
        .{ .tree = el("span", &.{el("div", &.{x})}), .html = "<span><div>x</div></span>" },
        .{ .tree = el("section", &.{el("div", &.{el("section", &.{x})})}), .html = "<section><div><section>x</div></section>" },
        .{ .tree = el("div", &.{el("span", &.{el("em", &.{x})})}), .html = "<div><span><em>x</em></div>" },
        // Inside a `<select>` every end tag is written.
        .{ .tree = el("select", &.{ el("option", &.{x}), el("option", &.{x}) }), .html = "<select><option>x</option><option>x</option></select>" },
        .{ .tree = el("li", &.{el("p", &.{x})}), .html = "<li><p>x</li>" },
        .{ .tree = el("h2", &.{el("span", &.{el("p", &.{x})})}), .html = "<h2><span><p>x</p></span></h2>" },
        // An `<li>` or a `<dt>` stops its search for an open one at a `<dd>`
        // or an `<li>` still open: the parent keeps its end tag there.
        .{ .tree = el("ul", &.{ el("li", &.{el("dd", &.{x})}), el("li", &.{x}) }), .html = "<ul><li><dd>x</li><li>x</ul>" },
        .{ .tree = el("dl", &.{ el("dd", &.{el("li", &.{x})}), el("dt", &.{x}) }), .html = "<dl><dd><li>x</dd><dt>x</dl>" },
    };
    for (cases) |c| {
        var out: std.ArrayList(u8) = .empty;
        try serialise(a, &out, &.{c.tree}, null, false);
        try t.expectEqualStrings(c.html, out.items);
    }
}

/// `s` with its first letter upper case, to open a sentence.
fn capital(a: std.mem.Allocator, s: []const u8) ![]const u8 {
    const out = try a.dupe(u8, s);
    if (out.len != 0) out[0] = std.ascii.toUpper(out[0]);
    return out;
}

/// Whether every arm of branch `br` would be an eager `when` but for its
/// choice: each one that is shown is markup that reads nothing the branch
/// binds and has no statements. Such a branch is a region only because its
/// choice may have an effect (§8.2, amended 2026-12-10), which a refusal
/// then names.
fn armsEager(br: m.Program.Branch) bool {
    for (br.arms) |arm| {
        if (arm.dead) continue;
        switch (arm.what) {
            .markup => if (!arm.eager or arm.statements) return false,
            else => return false,
        }
    }
    return true;
}
