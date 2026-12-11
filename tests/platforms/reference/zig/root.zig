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
    // Beyond §3's list: `itemsOf`, an element's own attributes and events.
    .tree = .{ "root", "kind", "element", "fragment", "text", "hole", "component", "for_", "show", "childrenOf", "itemsOf", "string", "elementFacts", "attributeFacts", "eventFacts" },
    // Beyond §3's list: `extractor`, the vocabulary's `via` reader of an
    // event's payload, the payload the program's type names; `start`, the
    // start data that tells the runtime a build is `--fuzz`.
    .context = .{ "at", "fresh", "hoist", "hoistFunction", "hoisted", "runtime", "value", "rowValues", "componentCall", "extractor", "maybe", "isJust", "start", "report", "notImplemented" },
};

fn module(cx: *m.Context, tree: *const m.Tree) m.Error!void {
    _ = tree;
    // A `--fuzz` build's runtime hands the page fuzzer the program's
    // dispatch (browser-reference.md §4, *The fuzz hook*).
    if (cx.build.fuzz) try cx.start("fuzz", "1");
}

/// A root's nodes are an arm of their own, named by the root's site: two
/// roots that yield the same element at one place are two elements
/// (browser-reference.md §4, *identity path*: the steps of the root that made
/// them).
fn root(cx: *m.Context, tree: *const m.Tree, index: m.Root.Index) m.Error!m.Expr {
    const r = tree.root(index);
    const site = try std.fmt.allocPrint(cx.arena, "m{d}.{d}", .{ r.site.module, r.site.inst });
    return cx.js.array(&.{ try int(cx, 4), try cx.js.string(site), try node(cx, tree, r.node) });
}

fn int(cx: *m.Context, n: u32) m.Error!m.Expr {
    return cx.js.number(try std.fmt.allocPrint(cx.arena, "{d}", .{n}));
}

fn empty(cx: *m.Context) m.Error!m.Expr {
    return cx.js.array(&.{ try int(cx, 2), try cx.js.array(&.{}), try cx.js.literal(.null) });
}

fn node(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index) m.Error!m.Expr {
    cx.at(n);
    switch (tree.kind(n)) {
        .element => return element(cx, tree, n),
        .fragment => return nodes(cx, tree, tree.childrenOf(tree.fragment(n).children)),
        .text => return cx.js.array(&.{ try int(cx, 0), try cx.js.string(tree.string(tree.text(n).text)) }),
        .hole => return hole(cx, tree, n),
        .component => {
            const c = tree.component(n);
            const children: ?m.Expr = if (c.children_nodes.len != 0) try nodes(cx, tree, tree.childrenOf(c.children_nodes)) else null;
            return cx.componentCall(n, children);
        },
        .for_ => return cx.notImplemented(n, "the reference lowering does not compile a `For` yet"),
        .show => return cx.notImplemented(n, "the reference lowering does not compile a `Show` yet"),
        _ => unreachable,
    }
}

/// `[2, [each child], null]`: each child is a step of its own, its index.
fn nodes(cx: *m.Context, tree: *const m.Tree, children: []const m.Node.Index) m.Error!m.Expr {
    var out: std.ArrayList(m.Expr) = .empty;
    for (children) |child| try out.append(cx.arena, try node(cx, tree, child));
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

fn element(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index) m.Error!m.Expr {
    const e = tree.element(n);
    const facts = tree.elementFacts(e.row);
    const ns: u32 = switch (facts.namespace) {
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
        .escape => return cx.notImplemented(n, "the reference lowering does not compile an escape attribute yet"),
        .event => try events.append(cx.arena, try event(cx, tree, it, @intCast(e.items.start + k))),
        _ => unreachable,
    };
    var children: std.ArrayList(m.Expr) = .empty;
    for (tree.childrenOf(e.children)) |child| try children.append(cx.arena, try node(cx, tree, child));
    return cx.js.array(&.{
        try int(cx, 1),
        try int(cx, ns),
        try cx.js.string(tree.string(facts.name)),
        try cx.js.array(attributes.items),
        try cx.js.array(events.items),
        try cx.js.array(children.items),
    });
}

fn attribute(cx: *m.Context, tree: *const m.Tree, n: m.Node.Index, it: m.Item) m.Error!m.Expr {
    const facts = tree.attributeFacts(it.attribute);
    if (facts.raw) return cx.notImplemented(n, "the reference lowering does not compile a raw HTML attribute yet");
    const name = tree.string(it.name);
    const property: m.Expr = if (facts.property) |p| try cx.js.string(tree.string(p)) else try cx.js.literal(.null);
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
                .class_list, .style_list => return cx.notImplemented(n, "the reference lowering does not compile a class or style list yet"),
                _ => unreachable,
            }
        },
        .entries => return cx.notImplemented(n, "the reference lowering does not compile a class or style list yet"),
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
    const handler = try cx.value(it.value.dynamic.?);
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
