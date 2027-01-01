//! The ownership checker's refusal diagnostics (`ownership-kernel.md` §14;
//! `ownership-checker.md` §28.6): the text a reader sees when a write in place is
//! refused, built from the refused lines of one cause (`Check.Line`).
//!
//! A message says, in the source's words, what changes what in place and
//! why the checker cannot let it, shows the places in the source (the write,
//! and the later read where there is one) as numbered lines with carets
//! under them, and ends with the fix written out. One message stands for
//! every line of one cause: a write at one place, for one reason, is one
//! message that names each part it changes, however many paths of the
//! value the checker judged. No label, slot or path notation of the
//! checker's report (`dump --stage=ownership`) reaches the text.
//!
//! The message holds its own excerpts, so the renderer prints none after
//! it (`Session.lookupSource`). Nothing here reads a file or a session:
//! `Src` hands over the source.

const std = @import("std");
const Allocator = std.mem.Allocator;
const diagnostic = @import("diagnostic");
const Check = @import("Check.zig");
const Facts = @import("Facts.zig");

const Line = Check.Line;
const Step = Check.TextStep;
const none = @import("Loc.zig").none;

/// What a message needs of the source of the module the lines are in.
pub const Src = struct {
    ctx: *const anyopaque,
    /// The start and the end, exclusive, of token `tok`; line 0 where the
    /// module has no tokens to read.
    span: *const fn (ctx: *const anyopaque, tok: u32) [2]diagnostic.Position,
    /// Line `n` of the file, without its terminator.
    line: *const fn (ctx: *const anyopaque, n: u32) []const u8,
    /// The first and the last token of the base of line `l`, where it is a
    /// name or a field of one (`model.board`), or null.
    extent: *const fn (ctx: *const anyopaque, l: *const Line) ?[2]u32,
    /// The module's name, which a name of its own drops (`Main.update` is
    /// `update` in `Main`).
    module: []const u8,
};

/// Whether two refused lines are one cause, and so one message: the same
/// write, refused for the same reason, of the same kind of value. Lists and
/// records stay apart, so each message keeps the code its lines had.
pub fn sameCause(x: *const Line, y: *const Line) bool {
    return x.token == y.token and x.cause == y.cause and x.kind == y.kind and x.record == y.record and
        x.read_inst == y.read_inst and std.mem.eql(u8, x.op, y.op) and std.mem.eql(u8, x.detail, y.detail) and
        // An entry's model and its message are two messages: each says why
        // the runtime's value is not the function's own.
        (x.kind != .entry or std.mem.eql(u8, x.root, y.root));
}

/// Whether line `l` writes a record: a record's demand, a write of a field
/// slot, which a call that also writes lists makes (kernel §11), or a value
/// whose type is a record.
pub fn writesRecord(l: *const Line) bool {
    return l.record or (l.steps.len != 0 and l.steps[l.steps.len - 1].kind == .fslot) or std.mem.eql(u8, l.written, "record");
}

/// The copy that makes the value line `l` writes anew: a record's; else
/// the one its type names (`Line.written`); else the one of the
/// collection its writer is of (`Dict.insert`); else null, where nothing
/// says the kind (a function value, a call of an unknown writer).
pub fn copyOfLine(l: *const Line) ?[]const u8 {
    if (writesRecord(l)) return "Record.copy";
    const w = l.written;
    const head = if (std.mem.lastIndexOfScalar(u8, w, '.')) |dot| w[dot + 1 ..] else w;
    if (std.mem.eql(u8, head, "List")) return "List.copy";
    if (std.mem.eql(u8, head, "Dict")) return "Dict.copy";
    if (std.mem.eql(u8, head, "Set")) return "Set.copy";
    const writer = if (std.mem.eql(u8, l.op, "value")) l.base else if (std.mem.startsWith(u8, l.op, "call ")) l.op["call ".len..] else l.op;
    if (std.mem.startsWith(u8, writer, "Dict.")) return "Dict.copy";
    if (std.mem.startsWith(u8, writer, "Set.")) return "Set.copy";
    if (std.mem.startsWith(u8, writer, "List.") or std.mem.eql(u8, writer, "construction") or std.mem.eql(u8, writer, "++")) return "List.copy";
    return null;
}

/// The kind of value `lines` write, as the copy that makes it anew (in
/// backticks) and its noun: one where every line says the same
/// (`copyOfLine`), else every copy and "value".
fn kindOf(a: Allocator, lines: []const Line) Allocator.Error!struct { copies: []const u8, noun: []const u8 } {
    const one: ?[]const u8 = blk: {
        const first = copyOfLine(&lines[0]) orelse break :blk null;
        for (lines[1..]) |*l| {
            const c = copyOfLine(l) orelse break :blk null;
            if (!std.mem.eql(u8, c, first)) break :blk null;
        }
        break :blk first;
    };
    const c = one orelse return .{ .copies = any_copy, .noun = "value" };
    const noun: []const u8 = if (std.mem.eql(u8, c, "Record.copy")) "record" else if (std.mem.eql(u8, c, "Dict.copy")) "dictionary" else if (std.mem.eql(u8, c, "Set.copy")) "set" else "list";
    return .{ .copies = try std.fmt.allocPrint(a, "`{s}`", .{c}), .noun = noun };
}

/// Every copy, for a write whose kind of value nothing says.
const any_copy = "`List.copy`, `Record.copy`, `Dict.copy` or `Set.copy`, as the value is";

const Out = std.ArrayList(u8);

fn put(o: *Out, a: Allocator, comptime fmt: []const u8, args: anytype) Allocator.Error!void {
    try o.print(a, fmt, args);
}

/// `name` as this module's code writes it: without the module's own prefix.
fn local(src: Src, name: []const u8) []const u8 {
    if (name.len > src.module.len + 1 and std.mem.startsWith(u8, name, src.module) and name[src.module.len] == '.')
        return name[src.module.len + 1 ..];
    return name;
}

fn isName(root: []const u8) bool {
    return root.len > 0 and root[0] != '<';
}

/// A base that is no name, as a sentence says it: `<call M.f>` is what `f`
/// returns.
fn rootPhrase(a: Allocator, src: Src, root: []const u8) Allocator.Error![]const u8 {
    if (isName(root)) return std.fmt.allocPrint(a, "`{s}`", .{local(src, root)});
    if (callee(root)) |name|
        return std.fmt.allocPrint(a, "what `{s}` returns", .{local(src, name)});
    if (std.mem.eql(u8, root, "<lambda>")) return "a function";
    if (std.mem.eql(u8, root, "<literal>")) return "this list";
    if (std.mem.eql(u8, root, "<record>")) return "this record";
    if (std.mem.eql(u8, root, "<tuple>")) return "this tuple";
    if (std.mem.eql(u8, root, "<construction>") or std.mem.eql(u8, root, "<++>")) return "the list built here";
    return "this value";
}

/// The objects a write passes through, from the base down to the one it
/// changes, each as a sentence names it; and the place written, as a
/// sentence names it. A run of fields of a name stays code
/// (`model.board.cards`); a step into the items of a list, the value in a
/// cell, a constructor's argument or what a function captured is words.
const Walk = struct {
    /// Every object from the base down, the last the one changed.
    levels: []const []const u8,
    /// The place written: the last level, or a field of it.
    place: []const u8,
};

fn walk(a: Allocator, src: Src, root: []const u8, steps: []const Step) Allocator.Error!Walk {
    var levels: std.ArrayList([]const u8) = .empty;
    // The current object: code while it is a name and fields of it.
    var code: ?Out = null;
    var words: []const u8 = "";
    if (isName(root)) {
        code = .empty;
        try code.?.appendSlice(a, local(src, root));
    } else words = try rootPhrase(a, src, root);
    const current = struct {
        fn of(al: Allocator, c: ?Out, w: []const u8) Allocator.Error![]const u8 {
            if (c) |x| return std.fmt.allocPrint(al, "`{s}`", .{x.items});
            return w;
        }
    }.of;
    try levels.append(a, try current(a, code, words));
    var place: []const u8 = levels.items[0];
    for (steps) |s| {
        switch (s.kind) {
            .field, .fslot, .index => {
                const dot_name = s.name;
                if (code) |*c| {
                    try c.append(a, '.');
                    try c.appendSlice(a, dot_name);
                } else words = if (s.kind == .index)
                    try std.fmt.allocPrint(a, "item {s} of {s}", .{ dot_name, words })
                else
                    try std.fmt.allocPrint(a, "the `{s}` field of {s}", .{ dot_name, words });
                // A field slot is written in the record that holds it: no
                // object below the record.
                if (s.kind == .fslot) {
                    place = try current(a, code, words);
                    continue;
                }
            },
            .elem => {
                words = try std.fmt.allocPrint(a, "each item of {s}", .{try current(a, code, words)});
                code = null;
            },
            .contents => {
                const cell = try current(a, code, words);
                words = if (std.mem.eql(u8, cell, "this value")) "the value in this cell" else try std.fmt.allocPrint(a, "the value in the cell {s}", .{cell});
                code = null;
                // A cell is not copied: the value in it is.
                _ = levels.pop();
            },
            .ctor_arg => {
                words = try std.fmt.allocPrint(a, "the value inside `{s}` in {s}", .{ s.name, try current(a, code, words) });
                code = null;
            },
            .member => {
                words = try std.fmt.allocPrint(a, "a `{s}` inside {s}", .{ s.name, try current(a, code, words) });
                code = null;
            },
            .env => {
                words = try std.fmt.allocPrint(a, "what {s} captured", .{try current(a, code, words)});
                code = null;
                // A function is not copied: what it captured is.
                _ = levels.pop();
            },
            .row, .slot => {
                words = try std.fmt.allocPrint(a, "a part of {s}", .{try current(a, code, words)});
                code = null;
            },
        }
        const now = try current(a, code, words);
        try levels.append(a, now);
        place = now;
    }
    return .{ .levels = levels.items, .place = place };
}

/// One object of a copy written as code (`copyOf`): a field of the object
/// above it, what is written of it, and the fields below it that a write
/// reaches.
const Node = struct {
    name: []const u8,
    /// The copy of the whole object, `List.copy`, where a line writes it
    /// whole; a field slot written makes it a record's (`Record.copy`).
    whole: ?[]const u8 = null,
    slot: bool = false,
    children: std.ArrayList(u32) = .empty,
};

/// `base` copied down to what every line of `lines` changes, as code:
/// `List.copy xs`, `Record.copy r`, `{ Record.copy b | cards = List.copy
/// b.cards }`. Null where a line steps into anything but a field (the items
/// of a list, the value in a cell): no one copy says those in code.
fn copyOf(a: Allocator, base: []const u8, lines: []const Line) Allocator.Error!?[]const u8 {
    var nodes: std.ArrayList(Node) = .empty;
    try nodes.append(a, .{ .name = base });
    for (lines) |*l| {
        var at: u32 = 0;
        for (l.steps, 0..) |s, i| {
            switch (s.kind) {
                .fslot => {
                    if (i + 1 != l.steps.len) return null;
                    nodes.items[at].slot = true;
                    break;
                },
                .field => {},
                else => return null,
            }
            const next = for (nodes.items[at].children.items) |c| {
                if (std.mem.eql(u8, nodes.items[c].name, s.name)) break c;
            } else blk: {
                const c: u32 = @intCast(nodes.items.len);
                try nodes.append(a, .{ .name = s.name });
                try nodes.items[at].children.append(a, c);
                break :blk c;
            };
            at = next;
        } else {
            nodes.items[at].whole = copyOfLine(l) orelse return null;
        }
    }
    return try nodeCode(a, nodes.items, 0, base);
}

fn nodeCode(a: Allocator, nodes: []const Node, at: u32, path: []const u8) Allocator.Error!?[]const u8 {
    const n = nodes[at];
    if (n.children.items.len == 0) {
        if (n.whole) |c| return try std.fmt.allocPrint(a, "{s} {s}", .{ c, path });
        if (n.slot) return try std.fmt.allocPrint(a, "Record.copy {s}", .{path});
        return null;
    }
    // A list written whole has no field below it.
    if (n.whole) |c| if (!std.mem.eql(u8, c, "Record.copy")) return null;
    var out: Out = .empty;
    try put(&out, a, "{{ Record.copy {s} | ", .{path});
    for (n.children.items, 0..) |c, i| {
        if (i > 0) try out.appendSlice(a, ", ");
        const below = try std.fmt.allocPrint(a, "{s}.{s}", .{ path, nodes[c].name });
        const code = try nodeCode(a, nodes, c, below) orelse return null;
        try put(&out, a, "{s} = {s}", .{ nodes[c].name, code });
    }
    try out.appendSlice(a, " }");
    return out.items;
}

/// The source line of tokens `first` to `last` with `with` in their place,
/// as an excerpt line; null when they are not on one line.
fn replaced(a: Allocator, src: Src, first: u32, last: u32, with: []const u8) Allocator.Error!?[]const u8 {
    const s = src.span(src.ctx, first)[0];
    const e = src.span(src.ctx, last)[1];
    if (s.line == 0 or s.line != e.line) return null;
    const ln = src.line(src.ctx, s.line);
    const lo = diagnostic.codePointOffset(ln, s.col - 1);
    const hi = diagnostic.codePointOffset(ln, e.col - 1);
    if (lo >= hi or hi > ln.len) return null;
    // The copy's call as an argument: in parentheses, unless the base is
    // already in them, after a spread or a record update's base, where none
    // is needed.
    const before = std.mem.trimEnd(u8, ln[0..lo], " ");
    const after = std.mem.trimStart(u8, ln[hi..], " ");
    const bare = std.mem.endsWith(u8, ln[0..lo], "…") or
        (std.mem.endsWith(u8, before, "{") and std.mem.startsWith(u8, after, "|")) or
        (lo > 0 and hi < ln.len and ln[lo - 1] == '(' and ln[hi] == ')') or with[0] == '{';
    const call = if (bare) with else try std.fmt.allocPrint(a, "({s})", .{with});
    return try std.fmt.allocPrint(a, "{d}|{s}{s}{s}", .{ s.line, ln[0..lo], call, ln[hi..] });
}

/// One place a message shows: a token, and its label.
const Place = struct { tok: u32, label: []const u8 };

/// Each place as `N|` and its line, a caret run under its token and its
/// label; a line shown once for the places on it; in source order.
fn writePlaces(a: Allocator, out: *Out, src: Src, places: []Place) Allocator.Error!bool {
    var shown: usize = 0;
    for (places) |p| {
        if (src.span(src.ctx, p.tok)[0].line != 0) shown += 1;
    }
    if (shown == 0) return false;
    std.mem.sort(Place, places, src, struct {
        fn less(s: Src, x: Place, y: Place) bool {
            return earlier(s, x.tok, y.tok);
        }
    }.less);
    var width: usize = 1;
    for (places) |p| width = @max(width, digits(src.span(src.ctx, p.tok)[0].line));
    var i: usize = 0;
    while (i < places.len) {
        const first = src.span(src.ctx, places[i].tok)[0];
        // The places on this line.
        var j = i + 1;
        while (j < places.len and src.span(src.ctx, places[j].tok)[0].line == first.line) j += 1;
        defer i = j;
        if (first.line == 0) continue;
        const ln = src.line(src.ctx, first.line);
        // A long line is cut around its places, as the renderer cuts an
        // excerpt (`render/text.zig`): columns `from` to `to`, exclusive.
        const cols = diagnostic.codePoints(ln);
        var lo: u32 = std.math.maxInt(u32);
        var hi: u32 = 0;
        for (places[i..j]) |p| {
            const sp = src.span(src.ctx, p.tok);
            lo = @min(lo, sp[0].col);
            hi = @max(hi, if (sp[1].line == sp[0].line) sp[1].col else sp[0].col + 1);
        }
        var from: u32 = 1;
        var to: u32 = cols + 1;
        if (cols > max_cols) {
            from = if (lo > context + 1) lo - context else 1;
            to = @min(cols + 1, @max(hi + context, from + max_cols));
        }
        const cut_left = from > 1;
        const cut_right = to <= cols;
        try out.appendNTimes(a, ' ', width - digits(first.line));
        try put(out, a, "{d}|{s}{s}{s}\n", .{
            first.line,
            if (cut_left) "…" else "",
            ln[diagnostic.codePointOffset(ln, from - 1)..diagnostic.codePointOffset(ln, to - 1)],
            if (cut_right) "…" else "",
        });
        for (places[i..j]) |p| {
            const sp = src.span(src.ctx, p.tok);
            const s = sp[0];
            const e = sp[1];
            if (s.col < from) continue;
            const carets: usize = if (e.line == s.line and e.col > s.col) e.col - s.col else 1;
            try out.appendNTimes(a, ' ', width + 1 + @intFromBool(cut_left) + (s.col - from));
            try out.appendNTimes(a, '^', carets);
            if (p.label.len != 0) try put(out, a, " {s}\n", .{p.label}) else try out.appendSlice(a, "\n");
        }
    }
    return true;
}

/// The widest excerpt line, in columns, and the columns kept on each side
/// of the places of a line cut to it.
const max_cols = 100;
const context = 24;

fn earlier(s: Src, x: u32, y: u32) bool {
    return s.span(s.ctx, x)[0].order(s.span(s.ctx, y)[0]) == .lt;
}

fn digits(n: u32) usize {
    var x = n;
    var k: usize = 1;
    while (x >= 10) : (x /= 10) k += 1;
    return k;
}

/// `items` as a sentence lists them: `a`, `a and b`, `a, b and c`.
fn listed(a: Allocator, items: []const []const u8) Allocator.Error![]const u8 {
    var out: Out = .empty;
    for (items, 0..) |x, i| {
        if (i > 0) try out.appendSlice(a, if (i + 1 == items.len) " and " else ", ");
        try out.appendSlice(a, x);
    }
    return out.items;
}

/// `x` added to `set` unless it is in it already.
fn addOnce(a: Allocator, set: *std.ArrayList([]const u8), x: []const u8) Allocator.Error!void {
    for (set.items) |y| if (std.mem.eql(u8, x, y)) return;
    try set.append(a, x);
}

/// The detail of an `unknown` line that says nothing more than its cause
/// (`Check.causeDetail`).
const no_claim = "the checker has no claim on this value";

/// A detail of the checker's, as the end of a sentence.
fn detailText(l: *const Line) []const u8 {
    return l.detail;
}

/// The message for `lines`, refused lines of one cause (`sameCause`);
/// `lines[0]` speaks for them.
pub fn message(a: Allocator, src: Src, lines: []const Line) Allocator.Error![]const u8 {
    const d = &lines[0];
    if (d.kind == .entry) return entryMessage(a, src, lines);
    if (d.cause == .borrow) return borrowMessage(a, src, lines);
    const value = std.mem.eql(u8, d.op, "value");
    // A store into a cell (kernel §13 item 14, rules (S) and (L); §14,
    // `stored_still_used`): the cell owns what it holds and changes it in
    // place, so the words are a store's, not a write's.
    const store = isStore(d);
    if (store and value) return storeMessage(a, src, lines);
    const kind = try kindOf(a, lines);
    const copies = kind.copies;
    const noun = kind.noun;
    var out: Out = .empty;

    // ---- what is changed ------------------------------------------------
    var places_named: std.ArrayList([]const u8) = .empty;
    var levels: std.ArrayList([]const u8) = .empty;
    var one_root = true;
    for (lines) |*l| {
        if (!std.mem.eql(u8, l.root, d.root)) one_root = false;
        const wk = try walk(a, src, l.root, l.steps);
        try addOnce(a, &places_named, wk.place);
        for (wk.levels) |x| try addOnce(a, &levels, x);
    }
    const root_text = try rootPhrase(a, src, d.root);
    const what: []const u8 = if (places_named.items.len == 1)
        places_named.items[0]
    else if (one_root)
        try std.fmt.allocPrint(a, "parts of {s}", .{root_text})
    else
        try listed(a, places_named.items);
    // The pronoun for what is changed, in the clauses after it.
    const it: []const u8 = if (places_named.items.len == 1 or one_root) "it" else "them";

    // ---- the sentence ---------------------------------------------------
    if (value) {
        // A function value whose writes the checker cannot follow where it goes.
        const subject: []const u8 = if (callee(d.root)) |name|
            try std.fmt.allocPrint(a, "`{s}` is handed a function here that", .{local(src, name)})
        else if (std.mem.eql(u8, d.root, "<lambda>"))
            "This function"
        else if (isName(d.root))
            try std.fmt.allocPrint(a, "`{s}`", .{local(src, d.root)})
        else
            "This function";
        try put(&out, a, "{s} changes a value in place, and the checker cannot show that this is safe where the function goes: {s}.\n\n", .{ subject, detailText(d) });
    } else {
        const subject: []const u8 = if (std.mem.eql(u8, d.op, "construction") or std.mem.eql(u8, d.op, "++"))
            "This list construction"
        else if (std.mem.eql(u8, d.op, "update"))
            "This record update"
        else if (std.mem.eql(u8, d.op, "send"))
            "Sending"
        else if (std.mem.eql(u8, opName(d.op), "<derived method>"))
            "The comparison that beni derives here"
        else if (std.mem.eql(u8, opName(d.op), "call") or (opName(d.op).len != 0 and opName(d.op)[0] == '<'))
            // A call or a method with no name the checker gives: the name the
            // source writes at the call, where it is one.
            (if (tokenName(src, d.token)) |name| try std.fmt.allocPrint(a, "`{s}`", .{name}) else "The call here")
        else
            try std.fmt.allocPrint(a, "`{s}`", .{local(src, opName(d.op))});
        const verb: []const u8 = if (std.mem.eql(u8, d.op, "construction") or std.mem.eql(u8, d.op, "++")) "adds to the end of" else "changes";
        if (std.mem.eql(u8, d.op, "send"))
            try put(&out, a, "Sending {s} hands {s} to the runtime", .{ what, it })
        else if (store)
            try put(&out, a, "{s} gives {s} to a cell, which owns what it holds and changes it in place", .{ subject, what })
        else
            try put(&out, a, "{s} {s} {s} in place", .{ subject, verb, what });
        if (store and d.cause == .later_use and d.read_inst != none) {
            if (isName(d.read_text))
                try put(&out, a, ", but `{s}` is read again after the store.", .{d.read_text})
            else if (callee(d.read_text)) |name|
                try put(&out, a, ", but `{s}` reads {s} after the store.", .{ local(src, name), it })
            else
                try put(&out, a, ", but {s} is read again after the store.", .{it});
        } else switch (d.cause) {
            .later_use => if (d.read_inst != none) {
                if (isName(d.read_text))
                    try put(&out, a, ", but `{s}` is read again after the change.", .{d.read_text})
                else if (callee(d.read_text)) |name|
                    try put(&out, a, ", but `{s}` reads {s} after the change.", .{ local(src, name), it })
                else
                    try put(&out, a, ", but {s} is read again after the change.", .{it});
            } else try put(&out, a, ", but {s}.", .{detailText(d)}),
            .escaped => try put(&out, a, ", but before this {s} was handed on to something that may keep {s}, so something else may still read {s}.", .{ it, it, it }),
            .unknown => if (!std.mem.eql(u8, d.detail, no_claim))
                try put(&out, a, ", and the checker cannot show that this is safe: {s}.", .{detailText(d)})
            else
                try put(&out, a, ", but the checker cannot show that nothing else holds {s}: {s} was not made here, and nothing hands {s} over as this code's own.", .{ it, it, it }),
            .captured => try put(&out, a, ", but a function made earlier captured {s} and may still read {s}.", .{ it, it }),
            .element => try put(&out, a, ", but the same {s} can be at two places inside {s} (one value in two items, for example), so a change at one place would show at the other.", .{ noun, root_text }),
            .disjoint => try put(&out, a, ", but another part of the same operation also reaches {s}.", .{it}),
            .held_operand => try put(&out, a, ", but a value computed earlier in the same expression still holds {s}.", .{it}),
            .top_level => try put(&out, a, ", but {s} is a top-level value, which every part of the program shares.", .{it}),
            else => try put(&out, a, ", and the checker cannot show that this is safe: {s}.", .{detailText(d)}),
        }
        try out.appendSlice(a, "\n\n");
    }

    const read_line: u32 = if (d.cause == .later_use and d.read_inst != none and d.read_token != none) src.span(src.ctx, d.read_token)[0].line else 0;

    // ---- the places -----------------------------------------------------
    var places: std.ArrayList(Place) = .empty;
    const changed: []const u8 = if (value) "the function goes here" else if (std.mem.eql(u8, d.op, "send")) "it is sent here" else if (store) "stored here" else "changed in place here";
    try places.append(a, .{ .tok = d.token, .label = changed });
    if (d.cause == .later_use and d.read_inst != none) {
        const rt = d.read_token;
        if (rt != none and rt != d.token) {
            const later = !earlier(src, rt, d.token);
            const label = if (store) (if (later) "read again here, after the store" else "read here, which runs after the store") else if (later) "read again here, after the change" else "read here, which runs after the change";
            try places.append(a, .{ .tok = rt, .label = label });
        }
    }
    if (try writePlaces(a, &out, src, places.items)) try out.appendSlice(a, "\n");

    // ---- the parts ------------------------------------------------------
    if (places_named.items.len > 1 and one_root)
        try put(&out, a, "The parts it changes: {s}.\n\n", .{try listed(a, places_named.items)});

    // ---- what the program would see -------------------------------------
    if (store) {
        try put(&out, a, "The cell would change {s} in place at its next `Ref.update`, and every other holder would see the change.\n\n", .{it});
    } else if (!value) switch (d.cause) {
        .later_use => if (read_line != 0)
            try put(&out, a, "If {s} were changed in place, the read on line {d} would see the change.\n\n", .{ it, read_line }),
        .disjoint => try put(&out, a, "If {s} were changed in place, the other part of the operation would see the change.\n\n", .{it}),
        .escaped, .unknown, .captured, .element, .held_operand => try put(&out, a, "Changed in place, the change would show wherever else {s} is held.\n\n", .{it}),
        .top_level => try put(&out, a, "Changed in place, it would change for every part of the program that reads it.\n\n", .{}),
        else => {},
    };

    // ---- the fix --------------------------------------------------------
    if (value) {
        try put(&out, a, "Call the function directly where it changes the value, or hand it straight to the call that runs it, or have it change a copy, made with {s}.\n\n", .{copies});
    } else {
        var wrote = false;
        // One base, written once, and a name: `_` is no value to copy.
        const one_base = for (lines) |*l| {
            if (l.base_inst != d.base_inst) break false;
        } else true;
        if (one_root and one_base and d.cause != .top_level and !std.mem.eql(u8, d.root, "_")) if (src.extent(src.ctx, d)) |ext| {
            const s = src.span(src.ctx, ext[0])[0];
            const e = src.span(src.ctx, ext[1])[1];
            if (s.line != 0 and s.line == e.line) {
                const ln = src.line(src.ctx, s.line);
                const lo = diagnostic.codePointOffset(ln, s.col - 1);
                const hi = diagnostic.codePointOffset(ln, e.col - 1);
                if (lo < hi and hi <= ln.len) if (try copyOf(a, ln[lo..hi], lines)) |code| {
                    if (try replaced(a, src, ext[0], ext[1], code)) |fixed| {
                        if (store)
                            try put(&out, a, "Store a copy:\n\n{s}\n\n", .{fixed})
                        else
                            try put(&out, a, "To change a copy and leave {s} as it was, copy it there:\n\n{s}\n\n", .{ root_text, fixed });
                        wrote = true;
                    }
                };
            }
        };
        if (!wrote) {
            if (store) {
                // A record copied alone keeps the lists it holds (`Ref.make
                // (Record.copy top)`): the copy goes down to them.
                const down: []const u8 = if (levels.items.len > 1) " down to each level the cell holds" else if (std.mem.eql(u8, noun, "record")) ", and of each list, dictionary or set it holds with `List.copy`, `Dict.copy` or `Set.copy`" else "";
                try put(&out, a, "Store a copy, made with {s}{s}.\n\n", .{ copies, down });
            } else if (d.cause == .top_level) {
                try put(&out, a, "Make it a function that builds a fresh value at each call, or change a copy, made with {s}.\n\n", .{copies});
            } else if (levels.items.len > 1) {
                try put(&out, a, "Change a copy instead. A copy is shallow (`Record.copy` copies a record, `List.copy` a list, and neither copies what they hold), so copy each level down to what changes: {s}.\n\n", .{try listed(a, levels.items)});
            } else {
                try put(&out, a, "Change a copy instead, made with {s}, so that the change cannot reach anything else that holds {s}.\n\n", .{ copies, it });
            }
        }
        // A read written after the write can move before it; a read written
        // before it that runs after it (an argument of the call that reads) cannot.
        if (d.cause == .later_use and read_line != 0 and !earlier(src, d.read_token, d.token))
            try put(&out, a, "Or, if the read on line {d} only needs the value as it was, read it before the {s}.\n\n", .{ read_line, if (store) "store" else "change" });
    }

    // ---- the rule -------------------------------------------------------
    if (store)
        try put(&out, a, "A cell owns what it stores: beni stores a {s} in a cell only where nothing else can still see it.", .{noun})
    else
        try put(&out, a, "beni changes a {s} in place only where nothing else can still see it, and refuses a change it cannot show to be safe.", .{noun});
    return out.items;
}

/// The message for a store refused as a whole (kernel §13 item 14, rules
/// (S) and (L); §14, `stored_still_used`): the value stored holds one
/// value at two places, or the function whose answer a cell stores answers
/// what it does not own, or a function the checker does not know.
fn storeMessage(a: Allocator, src: Src, lines: []const Line) Allocator.Error![]const u8 {
    const d = &lines[0];
    const name = callee(d.root) orelse "Ref.set";
    const by_fn = std.mem.indexOf(u8, d.detail, "function") != null;
    const twice = std.mem.indexOf(u8, d.detail, "two places") != null;
    const unseen = std.mem.indexOf(u8, d.detail, "does not know") != null;
    var out: Out = .empty;
    if (twice and by_fn) {
        try put(&out, a, "The function handed to `{s}` answers one value at two places, and the cell stores the answer:\n\n", .{name});
    } else if (twice) {
        try put(&out, a, "`{s}` stores a value that holds one value at two places:\n\n", .{name});
    } else if (unseen) {
        try put(&out, a, "`{s}` stores what a function answers, and the checker cannot see the function, so it cannot show that the answer is the function's own:\n\n", .{name});
    } else {
        try put(&out, a, "The function handed to `{s}` answers a value that it does not own, and the cell stores the answer:\n\n", .{name});
    }
    var places: std.ArrayList(Place) = .empty;
    try places.append(a, .{ .tok = d.token, .label = "stored here" });
    if (try writePlaces(a, &out, src, places.items)) try out.appendSlice(a, "\n");
    if (twice) {
        try put(&out, a, "A cell owns what it stores and changes it in place: a change at one of the two places would show at the other. Store a copy at one of them, made with `List.copy`, `Dict.copy`, `Set.copy` or `Record.copy`.\n\n", .{});
    } else if (unseen) {
        try put(&out, a, "Hand a function written at the call, a named function, or a function parameter of this declaration.\n\n", .{});
    } else {
        try put(&out, a, "A cell owns what it stores and changes it in place, and the change would show wherever else the value is held. Answer a part of what the function is handed, a value built new, or a copy, made with `List.copy`, `Dict.copy`, `Set.copy` or `Record.copy`.\n\n", .{});
    }
    try put(&out, a, "A cell owns what it stores: beni stores a value in a cell only where nothing else can still see it.", .{});
    return out.items;
}

/// Whether line `l` is a store into a `Ref` (kernel §13 item 14, rules
/// (S) and (L)): a demand of `Ref.make`, `Ref.set`, or of what the
/// function of `Ref.update` or `Ref.modify` answers, or a call of a
/// function that stores what it is handed (`Line.store`, #3366).
pub fn isStore(l: *const Line) bool {
    if (l.store) return true;
    const n = if (std.mem.eql(u8, l.op, "value")) (callee(l.root) orelse return false) else opName(l.op);
    for ([_][]const u8{ "Ref.make", "Ref.set", "Ref.update", "Ref.modify" }) |x| if (std.mem.eql(u8, n, x)) return true;
    return false;
}

/// The message for the refused lines of one entry (`update`, `settle`): the
/// parts of the model, or of the message, that the function changes in
/// place and that the runtime cannot hand it as its own.
fn entryMessage(a: Allocator, src: Src, lines: []const Line) Allocator.Error![]const u8 {
    const d = &lines[0];
    const f_full = d.op["entry ".len..];
    const f = if (std.mem.lastIndexOfScalar(u8, f_full, '.')) |dot| f_full[dot + 1 ..] else f_full;
    // The entry function as a sentence names it: its name, or, for a
    // function written in place (`update = λ…`), what it is.
    const named = f.len != 0 and f[0] != '<';
    const nm: []const u8 = if (named) try std.fmt.allocPrint(a, "`{s}`", .{f}) else "the function";
    const Nm: []const u8 = if (named) nm else "The function the runtime calls";
    const model = std.mem.eql(u8, d.root, "model");
    const kind = try kindOf(a, lines);
    const noun = kind.noun;
    var out: Out = .empty;
    var places_named: std.ArrayList([]const u8) = .empty;
    var levels: std.ArrayList([]const u8) = .empty;
    for (lines) |*l| {
        const wk = try walk(a, src, l.root, l.steps);
        try addOnce(a, &places_named, wk.place);
        // The model itself is the runtime's, which it hands on: not a level to copy.
        for (wk.levels) |x| if (!std.mem.eql(u8, x, "`model`") and !std.mem.eql(u8, x, "`msg`")) try addOnce(a, &levels, x);
    }
    const subject: []const u8 = if (model) "the model" else "the message";
    const what = if (places_named.items.len == 1) places_named.items[0] else try std.fmt.allocPrint(a, "parts of {s}", .{subject});
    if (model) {
        try put(&out, a, "{s} changes {s} in place, but the checker cannot show that the model the runtime hands {s} holds {s} alone.\n\n", .{ Nm, what, nm, if (places_named.items.len == 1) "it" else "them" });
    } else {
        try put(&out, a, "{s} changes {s} in place, but the runtime does not hand {s} the message as its own: a message can be sent twice, or kept by what sent it.\n\n", .{ Nm, what, nm });
    }
    var places: std.ArrayList(Place) = .empty;
    try places.append(a, .{ .tok = d.token, .label = try std.fmt.allocPrint(a, "the runtime calls {s} from here", .{nm}) });
    if (try writePlaces(a, &out, src, places.items)) try out.appendSlice(a, "\n");
    if (places_named.items.len > 1)
        try put(&out, a, "The parts it changes: {s}.\n\n", .{try listed(a, places_named.items)});
    if (model) {
        try put(&out, a, "The runtime hands {s} the model that `init` or the last call of {s} returned. {s} may change a list or a record of it in place only where nothing else holds that value: not another part of the model, not a value kept from an earlier model (an undo history, for example), and not a message or a command.\n\n", .{ nm, nm, if (named) nm else "It" });
        if (levels.items.len != 0)
            try put(&out, a, "Find where the model gets a list or a record that something else also holds, and put a copy there. A copy is shallow (`Record.copy` copies a record, `List.copy` a list, and neither copies what they hold), so copy each level down to what {s} changes: {s}.\n\n", .{ nm, try listed(a, levels.items) })
        else
            try put(&out, a, "Find where the model gets a list or a record that something else also holds, and put a copy there.\n\n", .{});
    } else {
        try put(&out, a, "Change a copy of what the message carries, made with {s}.\n\n", .{kind.copies});
    }
    try put(&out, a, "beni changes a {s} in place only where nothing else can still see it, and refuses a change it cannot show to be safe.", .{noun});
    return out.items;
}

/// The message for the refused lines of one call of a cell's borrow
/// (`borrow_escapes`, kernel §13 item 14, rule (B); §14): the function a
/// cell lends its contents answers a part of them, or the first part of
/// what `Ref.modify`'s function answers holds a part of the second.
fn borrowMessage(a: Allocator, src: Src, lines: []const Line) Allocator.Error![]const u8 {
    const d = &lines[0];
    const b = d.borrow;
    const name: []const u8 = if (b.callee_token != none) (tokenName(src, b.callee_token) orelse "Ref.with") else "Ref.with";
    const pair = std.mem.indexOf(u8, d.detail, "first part") != null;
    const unseen = std.mem.indexOf(u8, d.detail, "does not know") != null;
    const captured = std.mem.indexOf(u8, d.detail, "captured") != null;
    const k = contentsKind(b.contents);
    const cell: []const u8 = if (b.cell.len != 0 and isName(b.cell)) try std.fmt.allocPrint(a, "the cell `{s}`", .{local(src, b.cell)}) else "the cell";
    var out: Out = .empty;
    if (pair) {
        try put(&out, a, "The function handed to `{s}` answers, in the first part of its pair, a part of the {s} that the second part leaves in {s}:\n\n", .{ name, k.noun, cell });
    } else if (unseen) {
        try put(&out, a, "`{s}` lends the {s} in {s} to a function whose answer the checker cannot see, so it cannot show that the answer keeps no part of it:\n\n", .{ name, k.noun, cell });
    } else if (captured) {
        try put(&out, a, "The function handed to `{s}` answers what a function it captured answers, and hands that function the {s} in {s}, so the answer can be a part of it:\n\n", .{ name, k.noun, cell });
    } else if (b.whole_from != none) {
        try put(&out, a, "The function handed to `{s}` answers the {s} in {s} itself:\n\n", .{ name, k.noun, cell });
    } else {
        try put(&out, a, "The function handed to `{s}` answers a part of the {s} in {s}, not a copy:\n\n", .{ name, k.noun, cell });
    }
    var places: std.ArrayList(Place) = .empty;
    try places.append(a, .{ .tok = if (b.answer_token != none and !unseen) b.answer_token else d.token, .label = "" });
    if (try writePlaces(a, &out, src, places.items)) try out.appendSlice(a, "\n");
    if (pair) {
        try put(&out, a, "The cell changes that {s} in place at its next `Ref.update`, and the first part would change with it. Answer a copy in one of the two parts, made with `List.copy`, `Dict.copy`, `Set.copy` or `Record.copy`, or a value built from it.", .{k.noun});
        return out.items;
    }
    if (unseen) {
        try put(&out, a, "The cell changes what it holds in place at its next `Ref.update`, and a part kept would change with it. Hand a function written at the call, a named function, or a function parameter of this declaration, whose answer is a number, a value built new or a copy.", .{});
        return out.items;
    }
    const kept: []const u8 = if (b.kept.len != 0 and !std.mem.eql(u8, b.kept, "_")) try std.fmt.allocPrint(a, "`{s}`", .{b.kept}) else "the answer";
    try put(&out, a, "The cell changes that {s} in place at its next `Ref.update`, and {s} would change with it. ", .{ k.noun, kept });
    const param = if (b.answer_token != none) tokenName(src, b.answer_token) else null;
    const is_with = std.mem.endsWith(u8, name, "with");
    if (b.whole_from != none and k.copy.len != 0) if (try spliced(a, src, b.whole_from, b.answer_token, k.copy)) |copy_line| {
        try put(&out, a, "Answer a copy:\n\n{s}", .{copy_line});
        if (is_with and k.empty.len != 0 and b.cell.len != 0 and isName(b.cell) and param != null) {
            const take = try std.fmt.allocPrint(a, "Ref.modify {s} λ{s} → ( {s}, {s} )", .{ local(src, b.cell), param.?, param.?, k.empty });
            if (try spliced(a, src, b.callee_token, b.answer_token, take)) |take_line|
                try put(&out, a, "\n\nor, to take the {s} out of the cell and leave it empty:\n\n{s}", .{ k.noun, take_line });
        }
        return out.items;
    };
    try put(&out, a, "Answer a copy, made down to the parts kept with `List.copy`, `Dict.copy`, `Set.copy` or `Record.copy`, or a value built from them.", .{});
    if (is_with and k.empty.len != 0) {
        const r: []const u8 = if (b.cell.len != 0 and isName(b.cell)) local(src, b.cell) else "r";
        try put(&out, a, " To take the {s} out of the cell and leave it empty, answer it from `Ref.modify`: `Ref.modify {s} λxs → ( xs, {s} )`.", .{ k.noun, r, k.empty });
    }
    return out.items;
}

/// What a `borrow_escapes` message calls the contents of a cell, by the
/// head of their type (`Check.Borrow.contents`): its noun, the copy that
/// makes it anew, and the empty value a take leaves (kernel §14).
fn contentsKind(head: []const u8) struct { noun: []const u8, copy: []const u8, empty: []const u8 } {
    if (std.mem.eql(u8, head, "List")) return .{ .noun = "list", .copy = "List.copy", .empty = "[]" };
    if (std.mem.eql(u8, head, "Dict")) return .{ .noun = "dictionary", .copy = "Dict.copy", .empty = "Dict.empty ⊤" };
    if (std.mem.eql(u8, head, "Set")) return .{ .noun = "set", .copy = "Set.copy", .empty = "Set.empty ⊤" };
    if (std.mem.eql(u8, head, "record")) return .{ .noun = "record", .copy = "Record.copy", .empty = "" };
    return .{ .noun = "value", .copy = "", .empty = "" };
}

/// Line `N|…` of the source with the tokens `first` to `last` replaced by
/// `with`, as written: no parentheses are added. Null where the two are not
/// on one line.
fn spliced(a: Allocator, src: Src, first: u32, last: u32, with: []const u8) Allocator.Error!?[]const u8 {
    const s = src.span(src.ctx, first)[0];
    const e = src.span(src.ctx, last)[1];
    if (s.line == 0 or s.line != e.line) return null;
    const ln = src.line(src.ctx, s.line);
    const lo = diagnostic.codePointOffset(ln, s.col - 1);
    const hi = diagnostic.codePointOffset(ln, e.col - 1);
    if (lo >= hi or hi > ln.len) return null;
    return try std.fmt.allocPrint(a, "{d}|{s}{s}{s}", .{ s.line, ln[0..lo], with, ln[hi..] });
}

/// The code of the message for `lines`: a record's where every line is of
/// a record, a list's otherwise.
pub fn codeOf(lines: []const Line) diagnostic.Code {
    if (lines[0].cause == .borrow) return .borrow_escapes;
    if (isStore(&lines[0])) return .stored_still_used;
    for (lines) |*l| if (!l.record) return .list_still_used;
    return .record_still_used;
}

/// The name of what an operation calls: `op` out of its `call ` (`Line.op`).
fn opName(op: []const u8) []const u8 {
    return if (std.mem.startsWith(u8, op, "call ")) op["call ".len..] else op;
}

/// The function a `<call f>` text names, when it has a name the text can
/// give; null for any other text, and for a call of a method with no name.
fn callee(text: []const u8) ?[]const u8 {
    if (!std.mem.startsWith(u8, text, "<call ") or text.len <= "<call >".len or text[text.len - 1] != '>') return null;
    const name = text["<call ".len .. text.len - 1];
    if (name[0] == '<') return null;
    return name;
}

/// The text of token `tok` where it is a name (`storeTop`, `Ref.update`),
/// or null.
fn tokenName(src: Src, tok: u32) ?[]const u8 {
    const sp = src.span(src.ctx, tok);
    if (sp[0].line == 0 or sp[0].line != sp[1].line) return null;
    const ln = src.line(src.ctx, sp[0].line);
    const lo = diagnostic.codePointOffset(ln, sp[0].col - 1);
    const hi = diagnostic.codePointOffset(ln, sp[1].col - 1);
    if (lo >= hi or hi > ln.len) return null;
    const text = ln[lo..hi];
    if (!std.ascii.isAlphabetic(text[0])) return null;
    for (text) |ch| if (!std.ascii.isAlphanumeric(ch) and ch != '.' and ch != '_') return null;
    return text;
}
