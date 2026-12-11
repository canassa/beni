//! The `browser-reference` platform's Zig: the `reference` markup lowering
//! (docs/design/browser-reference.md §6), written against the interface as
//! any lowering outside beni's tree is — `beni_markup` and `std`, nothing
//! else (docs/design/boundary.md §9.5). A value lowering: a markup root
//! evaluates to a plain tree that the runtime (`Reference.beni`) turns into
//! the page after every dispatch. It reads the markup tree's kinds, strings,
//! values and vocabulary rows only: no fact of an analysis, no template, no
//! write set (§3 there; `allowed` below is the list a test holds it to).
//!
//! A node is a JavaScript array the runtime alone reads:
//!
//!   [0, text]                                    text, `"" + text` shown
//!   [1, ns, tag, attributes, events, children]   an element; ns 0 html,
//!                                                1 svg, 2 mathml; one child
//!                                                per child the markup writes
//!   [2, nodes, keys]                             nodes in place; `keys` null
//!                                                (each node's step is its
//!                                                index) or one key per node
//!   [3, node, f]                                 `Html.map f node`
//!   [4, arm, node]                               an arm, its step `arm`
//!
//! An attribute is `[name, property, class, value, url]`: `property` the
//! JavaScript name a stateful row writes (or null), `class` 0 for text, 1
//! for a `Bool` (present or absent), 2 for a `Maybe String` already read
//! (null: absent), and `url` whether the runtime makes the value safe. An
//! event is `[name, form, handler, extractor, preventDefault,
//! stopPropagation]`: `form` 0 a message, 1 a function of the payload.

const std = @import("std");
const m = @import("beni_markup");

pub const lowerings = [_]m.Lowering{.{
    .name = "reference",
    .targets = .{ .major = 1, .minor = 43 },
    .runtime = &.{
        .{ .name = "start", .arity = 1 },
        .{ .name = "nodes", .arity = 1 },
        // `(items, row, mode, key, fallback)`: a `For`'s rows, each a step
        // of its own (language.md §11.9): mode 0 by key, 1 by position, 2 by
        // reference; a key's step is its text and its rank among equal keys.
        .{ .name = "rows", .arity = 5 },
        // `(shown, value, body, key, fallback)`: a keyed `Show`, its body an
        // arm whose step is the key (language.md §11.18).
        .{ .name = "show", .arity = 5 },
        // `(list)`: a class or style list as `[name, value]` pairs.
        .{ .name = "pairs", .arity = 1 },
        // The page's unmount (boundary.md §9.4.5), which the entry file
        // exports only when the lowering declares it.
        .{ .name = "stop", .arity = 1 },
    },
    .module = module,
    .root = root,
}};

/// What of `beni_markup` this lowering may use (browser-reference.md §3):
/// the check in `tests/blackbox/reference_test.zig` reads this file and
/// fails on a call or a field outside it, and reads `Interface.zig` and
/// fails on a public name it does not place.
pub const allowed = .{
    .lowering_fields = .{ "name", "targets", "runtime", "module", "root", "trusted_types" },
    // Beyond §3's list: `itemsOf`, an element's own attributes and events;
    // `row`, a `For` row's or a `Show` body's function; `entriesOf`, a class
    // or style list written in place.
    .tree = .{ "root", "kind", "element", "fragment", "text", "hole", "component", "for_", "show", "childrenOf", "itemsOf", "row", "entriesOf", "string", "elementFacts", "attributeFacts", "eventFacts" },
    // Beyond §3's list: `extractor`, the vocabulary's `via` reader of an
    // event's payload, the payload the program's type names; `start`, the
    // start data that tells the runtime a build is `--fuzz`; `call`, a row
    // function that is a value, called per row.
    .context = .{ "at", "fresh", "hoist", "hoistFunction", "hoisted", "runtime", "value", "rowValues", "componentCall", "extractor", "maybe", "isJust", "start", "report", "notImplemented", "call" },
};

fn module(cx: *m.Context, tree: *const m.Tree) m.Error!void {
    _ = tree;
    // A `--fuzz` build's runtime hands the page fuzzer the program's
    // dispatch (browser-reference.md §4, *The fuzz hook*).
    // The emitter calls the runtime's `start` only for a build whose markup
    // imports the runtime (`Emit.startData`), which markup of elements and
    // text alone does not; so a `--fuzz` build imports `start` itself, or
    // its hook would be missing from every such page.
    if (cx.build.fuzz) {
        try cx.start("fuzz", "1");
        _ = try cx.runtime("start");
    }
}

/// A root's nodes are an arm of their own, named by the root's site: two
/// roots that yield the same element at one place are two elements
/// (browser-reference.md §4, *identity path*: the steps of the root that made
/// them).
fn root(cx: *m.Context, tree: *const m.Tree, index: m.Root.Index) m.Error!m.Expr {
    return rootIn(cx, tree, index, null);
}

/// `root`, standing in `parent`: a `For`'s row or a `Show`'s body is
/// a root of its own whose elements are parsed where the `For` or the
/// `Show` stands, as `browser-inline` parses them.
fn rootIn(cx: *m.Context, tree: *const m.Tree, index: m.Root.Index, parent: ?Parent) m.Error!m.Expr {
    const r = tree.root(index);
    const site = try std.fmt.allocPrint(cx.arena, "m{d}.{d}", .{ r.site.module, r.site.inst });
    return cx.js.array(&.{ try int(cx, 4), try cx.js.string(site), try node(cx, tree, r.node, parent) });
}

fn int(cx: *m.Context, n: u32) m.Error!m.Expr {
    return cx.js.number(try std.fmt.allocPrint(cx.arena, "{d}", .{n}));
}

fn empty(cx: *m.Context) m.Error!m.Expr {
    return cx.js.array(&.{ try int(cx, 2), try cx.js.array(&.{}), try cx.js.literal(.null) });
}

/// Where an element stands, for its namespace: what the HTML parser makes of
/// its tag there (`boundary.md` §9.9 (f), (g), amended 2026-12-10), which is
/// what a `browser-inline` template is parsed into. Null: the top of a root,
/// whose element takes its row's namespace, as a template parsed alone does
/// (`browser-inline.md` §8.2, *SVG and MathML*).
const Parent = struct {
    ns: m.ElementFacts.Namespace,
    tag: []const u8,
    /// An `<annotation-xml>` whose `encoding` makes it an HTML integration
    /// point.
    html_point: bool,
};

fn namespaceIn(parent: ?Parent, tag: []const u8, own: m.ElementFacts.Namespace) m.ElementFacts.Namespace {
    const p = parent orelse return own;
    const eql = std.mem.eql;
    const html_context = switch (p.ns) {
        .html => true,
        // SVG's HTML integration points.
        .svg => eql(u8, p.tag, "foreignObject") or eql(u8, p.tag, "desc") or eql(u8, p.tag, "title"),
        .mathml => blk: {
            // MathML's text integration points, but for their own two
            // children; `annotation-xml`, an HTML integration point by its
            // `encoding`, and an `<svg>` in it.
            if (eql(u8, p.tag, "mi") or eql(u8, p.tag, "mo") or eql(u8, p.tag, "mn") or eql(u8, p.tag, "ms") or eql(u8, p.tag, "mtext"))
                break :blk !(eql(u8, tag, "mglyph") or eql(u8, tag, "malignmark"));
            if (eql(u8, p.tag, "annotation-xml")) {
                if (eql(u8, tag, "svg")) return .svg;
                break :blk p.html_point;
            }
            break :blk false;
        },
        _ => unreachable,
    };
    if (!html_context) return p.ns;
    if (eql(u8, tag, "svg")) return .svg;
    if (eql(u8, tag, "math")) return .mathml;
    return .html;
}

fn node(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index, parent: ?Parent) m.Error!m.Expr {
    cx.at(n);
    switch (tree.kind(n)) {
        .element => return element(cx, tree, n, parent),
        .fragment => return nodes(cx, tree, tree.childrenOf(tree.fragment(n).children), parent),
        .text => return cx.js.array(&.{ try int(cx, 0), try cx.js.string(tree.string(tree.text(n).text)) }),
        .hole => return hole(cx, tree, n),
        .component => {
            const c = tree.component(n);
            const children: ?m.Expr = if (c.children_nodes.len != 0) try nodes(cx, tree, tree.childrenOf(c.children_nodes), parent) else null;
            return cx.componentCall(n, children);
        },
        .for_ => return forRows(cx, tree, n, parent),
        .show => return show(cx, tree, n, parent),
        _ => unreachable,
    }
}

/// `[2, [each child], null]`: each child is a step of its own, its index.
fn nodes(cx: *m.Context, tree: *const m.Tree, children: []const m.Node.Index, parent: ?Parent) m.Error!m.Expr {
    var out: std.ArrayList(m.Expr) = .empty;
    for (children) |child| try out.append(cx.arena, try node(cx, tree, child, parent));
    return cx.js.array(&.{ try int(cx, 2), try cx.js.array(out.items), try cx.js.literal(.null) });
}

fn hole(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index) m.Error!m.Expr {
    const h = tree.hole(n);
    const v = try cx.value(h.value);
    return switch (h.kind) {
        .text_string, .text_number, .text_char, .text_bool => cx.js.array(&.{ try int(cx, 0), v }),
        .html => v,
        .maybe_html => cx.js.cond(try cx.isJust(v), try cx.maybe(v), try empty(cx)),
        .list_html => cx.js.call(try cx.js.name(try cx.runtime("nodes")), &.{v}),
        _ => unreachable,
    };
}

fn element(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index, parent: ?Parent) m.Error!m.Expr {
    const e = tree.element(n);
    const facts = tree.elementFacts(e.row);
    const tag = tree.string(facts.name);
    const namespace = namespaceIn(parent, tag, facts.namespace);
    const ns: u32 = switch (namespace) {
        .html => 0,
        .svg => 1,
        .mathml => 2,
        _ => unreachable,
    };
    var attributes: std.ArrayList(m.Expr) = .empty;
    var events: std.ArrayList(m.Expr) = .empty;
    const items = tree.itemsOf(e.items);
    for (items, 0..) |it, k| switch (it.kind) {
        .attribute => try attributes.append(cx.arena, try attribute(cx, tree, n, it)),
        .escape => try attributes.append(cx.arena, try escape(cx, tree, it)),
        .event => try events.append(cx.arena, try event(cx, tree, it, @intCast(e.items.start + k))),
        _ => unreachable,
    };
    // An `<annotation-xml>` is an HTML integration point when its
    // `encoding` is HTML's, ASCII case-insensitive.
    var html_point = false;
    if (namespace == .mathml and std.mem.eql(u8, tag, "annotation-xml")) for (items) |it| {
        if (it.kind == .attribute and std.mem.eql(u8, tree.string(it.name), "encoding") and it.value.kind == .constant and it.value.constant.kind == .string) {
            const enc = tree.string(it.value.constant.text);
            html_point = std.ascii.eqlIgnoreCase(enc, "text/html") or std.ascii.eqlIgnoreCase(enc, "application/xhtml+xml");
        }
    };
    const here: Parent = .{ .ns = namespace, .tag = tag, .html_point = html_point };
    var children: std.ArrayList(m.Expr) = .empty;
    for (tree.childrenOf(e.children)) |child| try children.append(cx.arena, try node(cx, tree, child, here));
    return cx.js.array(&.{
        try int(cx, 1),
        try int(cx, ns),
        try cx.js.string(tag),
        try cx.js.array(attributes.items),
        try cx.js.array(events.items),
        try cx.js.array(children.items),
    });
}

fn attribute(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index, it: m.Item) m.Error!m.Expr {
    _ = n;
    const facts = tree.attributeFacts(it.attribute);
    const name = tree.string(it.name);
    // A `raw` attribute is the element's content, written through
    // `innerHTML` after its children (§6, amended 2026-12-11), whatever the
    // vocabulary names it.
    const property: m.Expr = if (facts.raw) try cx.js.string("innerHTML") else if (facts.property) |p| try cx.js.string(tree.string(p)) else try cx.js.literal(.null);
    var class: u32 = 0;
    const value: m.Expr = switch (it.value.kind) {
        .constant => switch (it.value.constant.kind) {
            .string => try cx.js.string(tree.string(it.value.constant.text)),
            // The number as a literal, which the runtime prints with
            // `String`, as it prints a dynamic one: not the compiler's own
            // `numberText`, which `inline` uses.
            .number => try cx.js.number(tree.string(it.value.constant.text)),
            .bool => blk: {
                class = 1;
                break :blk try cx.js.literal(if (it.value.constant.bool) .true else .false);
            },
            else => unreachable,
        },
        .dynamic => blk: {
            const v = try cx.value(it.value.dynamic.?);
            switch (it.class) {
                .string, .int, .float => break :blk v,
                .bool => {
                    class = 1;
                    break :blk v;
                },
                .maybe_string => {
                    class = 2;
                    break :blk try cx.js.cond(try cx.isJust(v), try cx.maybe(v), try cx.js.literal(.null));
                },
                .class_list, .style_list => {
                    class = if (it.class == .class_list) 3 else 4;
                    break :blk try cx.js.call(try cx.js.name(try cx.runtime("pairs")), &.{v});
                },
                _ => unreachable,
            }
        },
        .entries => blk: {
            class = if (it.class == .class_list) 3 else 4;
            var pairs: std.ArrayList(m.Expr) = .empty;
            // The checker types a class entry `String × Bool` and a style entry
            // `String × String` (§11.19): a constant is a `Bool` or a string.
            for (tree.entriesOf(it.value.entries)) |entry| {
                const v = switch (entry.value.kind) {
                    .constant => switch (entry.value.constant.kind) {
                        .string => try cx.js.string(tree.string(entry.value.constant.text)),
                        .bool => try cx.js.literal(if (entry.value.constant.bool) .true else .false),
                        else => unreachable,
                    },
                    .dynamic => try cx.value(entry.value.dynamic.?),
                    else => unreachable,
                };
                try pairs.append(cx.arena, try cx.js.array(&.{ try cx.js.string(tree.string(entry.name)), v }));
            }
            break :blk try cx.js.array(pairs.items);
        },
        _ => unreachable,
    };
    return cx.js.array(&.{
        try cx.js.string(name),
        property,
        try int(cx, class),
        value,
        try cx.js.literal(if (it.url) .true else .false),
    });
}

fn event(cx: *m.Context, tree: *const m.Tree, it: m.Item, item: u32) m.Error!m.Expr {
    const facts = tree.eventFacts(it.event);
    // A handler written as a literal (`onClick={5}`) is a constant: its
    // message is that value, a number by its spelling as code writes it.
    const handler = if (it.value.dynamic) |v| try cx.value(v) else switch (it.value.constant.kind) {
        .string => try cx.js.string(tree.string(it.value.constant.text)),
        .number => try cx.js.number(tree.string(it.value.constant.text)),
        .bool => try cx.js.literal(if (it.value.constant.bool) .true else .false),
        else => unreachable,
    };
    const extractor = try cx.extractor(item) orelse try cx.js.literal(.null);
    return cx.js.array(&.{
        try cx.js.string(tree.string(facts.dom_name)),
        try int(cx, switch (it.form) {
            .message => 0,
            .payload => 1,
            _ => unreachable,
        }),
        handler,
        extractor,
        try cx.js.literal(if (facts.prevent_default) .true else .false),
        try cx.js.literal(if (facts.stop_propagation) .true else .false),
    });
}

/// A quoted attribute name, the untyped escape (language.md §11.5): a plain
/// attribute with a `String` value, made safe when it is a URL. The checker
/// types its value `String` (§11.5), so a constant is a string or the number
/// a literal wrote and no other kind reaches here.
fn escape(cx: *m.Context, tree: *const m.Tree, it: m.Item) m.Error!m.Expr {
    const value: m.Expr = switch (it.value.kind) {
        .constant => switch (it.value.constant.kind) {
            .string => try cx.js.string(tree.string(it.value.constant.text)),
            .number => try cx.js.number(tree.string(it.value.constant.text)),
            else => unreachable,
        },
        .dynamic => try cx.value(it.value.dynamic.?),
        else => unreachable,
    };
    return cx.js.array(&.{
        try cx.js.string(tree.string(it.name)),
        try cx.js.literal(.null),
        try int(cx, 0),
        value,
        try cx.js.literal(if (it.url) .true else .false),
    });
}

/// `For` (language.md §11.9): the runtime's `rows` of the list, the row
/// function, the keying mode and its key function, and the fallback.
fn forRows(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index, parent: ?Parent) m.Error!m.Expr {
    const f = tree.for_(n);
    const mode: u32 = switch (f.mode) {
        .key => 0,
        .position => 1,
        .reference => 2,
        _ => unreachable,
    };
    const key = if (f.key) |k| try cx.value(k) else try cx.js.literal(.null);
    const fallback = if (f.fallback) |v| try cx.value(v) else try cx.js.literal(.null);
    return cx.js.call(try cx.js.name(try cx.runtime("rows")), &.{
        try cx.value(f.each),
        try rowFunction(cx, tree, f.row, parent),
        try int(cx, mode),
        key,
        fallback,
    });
}

/// A keyed `Show` (language.md §11.18): its body, under an arm whose step
/// is the key, by identity or by the key function.
fn show(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index, parent: ?Parent) m.Error!m.Expr {
    const s = tree.show(n);
    const when = try cx.value(s.when);
    const key = switch (s.mode) {
        .key => try cx.value(s.key.?),
        .identity => try cx.js.literal(.null),
        _ => unreachable,
    };
    const fallback = if (s.fallback) |v| try cx.value(v) else try cx.js.literal(.null);
    return cx.js.call(try cx.js.name(try cx.runtime("show")), &.{
        try cx.isJust(when),
        try cx.maybe(when),
        try rowFunction(cx, tree, s.body, parent),
        key,
        fallback,
    });
}

/// The function a row is, `(item, position) => node`: a markup row's root,
/// a lambda row's result, or the row function called.
fn rowFunction(cx: *m.Context, tree: *const m.Tree, index: m.Row.Index, parent: ?Parent) m.Error!m.Expr {
    const row = tree.row(index);
    const item = try cx.fresh("item");
    const position = try cx.fresh("position");
    const body = try cx.js.block();
    switch (row.kind) {
        .markup => {
            _ = try cx.rowValues(body, index, item, if (row.arity == 2) position else null, &.{});
            try cx.js.@"return"(body, try rootIn(cx, tree, row.body, parent));
        },
        .lambda => {
            const result = try cx.rowValues(body, index, item, if (row.arity == 2) position else null, &.{});
            try cx.js.@"return"(body, result.?);
        },
        .function => {
            const f = try cx.value(row.function.?);
            var args: [2]m.Expr = .{ try cx.js.name(item), try cx.js.name(position) };
            try cx.js.@"return"(body, try cx.call(f, args[0..row.arity]));
        },
        _ => unreachable,
    }
    return cx.js.arrow(&.{ item, position }, body);
}
