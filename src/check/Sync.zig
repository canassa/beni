//! The `sync` check (transparent-effects-proposal.md §15.4, checker-v2.md
//! §27): after `Effects.run`, every demand whose class reached `suspends` is
//! an error, one per class, reported in region order.
//!
//! **The message names the boundary, then the chain.** The chain is read off
//! this module's own solved graph, backwards from the class that must not
//! suspend: along the call edges that carry `suspends` into it, into an own
//! declaration's body where a copy of its summary suspends, to the first
//! value that suspends by itself — an imported value, whose module's record
//! says so, or an own `foreign suspends`. One hop per module (the owner's
//! decision 7a): nothing here reads another module's body, and nothing is
//! kept for it. The chain names declarations, not lines — the checker holds
//! the module's instructions, not its line table.
//!
//! Only the error path does any of this: a module whose demands all hold
//! pays one pass over its demands.

const std = @import("std");
const Allocator = std.mem.Allocator;
const diagnostic = @import("diagnostic");
const Bir = @import("../bir/Bir.zig");
const InternPool = @import("../InternPool.zig");
const Graph = @import("../resolve/Graph.zig");
const TypeStore = @import("TypeStore.zig");
const Context = @import("Context.zig");
const Report = @import("Report.zig");
const Effects = @import("Effects.zig");
const Walk = @import("Walk.zig");

const Var = TypeStore.Var;
const Symbol = InternPool.Symbol;
const Error = Allocator.Error;
const none = Effects.none;

/// What the check reads of the module's check.
pub const Input = struct {
    cx: *const Context,
    report: *Report,
    decl_scheme: []const Var.Optional,
};

pub fn check(e: *Effects, in: Input) Error!void {
    const s = &e.solved;
    if (s.sources.items.len == 0) return;
    const scratch = in.cx.scratch;
    // One error per class: the first demand met on it.
    const seen = try scratch.alloc(bool, s.nodes());
    defer scratch.free(seen);
    @memset(seen, false);
    var picked: std.ArrayList(Picked) = .empty;
    defer picked.deinit(scratch);
    for (s.sources.items, 0..) |src, i| {
        const root = s.find(src.node);
        if (!broken(s.level.items[root], src.demand.pure) or seen[root]) continue;
        seen[root] = true;
        try picked.append(scratch, .{ .source = @intCast(i), .region = none, .token = null });
    }
    if (picked.items.len == 0) return;

    var sync: Sync = .{ .e = e, .in = in, .scratch = scratch };
    try sync.build();
    defer sync.deinit();
    sync.roots = try scratch.alloc(bool, s.nodes());
    @memset(sync.roots, false);
    for (picked.items) |p| {
        const src = s.sources.items[p.source];
        if (isRoot(src.demand.kind)) sync.roots[s.find(src.node)] = true;
    }
    for (picked.items) |*p| {
        const src = &s.sources.items[p.source];
        try sync.locate(src);
        p.region, p.token = sync.regionOf(src.*);
    }
    std.mem.sort(Picked, picked.items, {}, Picked.before);
    // Attributed to no declaration: a refusal here sets no failure bit P7
    // or P8 reads (checker-v2.md §27).
    in.report.at(null);
    for (picked.items) |p| {
        const src = s.sources.items[p.source];
        const text = (try sync.message(src)) orelse continue;
        defer in.cx.gpa.free(text);
        const code: diagnostic.Code = if (src.demand.kind == .cell) .cell_rung_raised else if (src.demand.pure) .impure_callback else switch (src.demand.kind) {
            .main, .value, .method, .read => .must_not_suspend,
            else => .sync_boundary,
        };
        try in.report.emitText(code, @fromBackingInt(@intCast(p.region)), p.token, text);
    }
}

/// Whether a class at `level` breaks a demand: a `sync` one when it
/// suspends, a `pure` one when it is effectful too (§15.1, amended
/// 2026-12-29).
fn broken(level: Effects.Level, pure: bool) bool {
    return if (pure) level.effectful() else level == .suspends;
}

const Picked = struct {
    source: u32,
    region: u32,
    token: ?u32,

    fn before(_: void, a: Picked, b: Picked) bool {
        if (a.region != b.region) return a.region < b.region;
        return a.source < b.source;
    }
};

const Sync = struct {
    e: *Effects,
    in: Input,
    scratch: Allocator,
    /// Per node: the edges into it, as `(from, edge)` lists.
    rev_head: []u32 = &.{},
    rev_next: std.ArrayList(u32) = .empty,
    rev_from: std.ArrayList(u32) = .empty,
    rev_edge: std.ArrayList(u32) = .empty,
    /// Per node: the classes of own declarations' summaries it is a copy
    /// of, a list through `jump_next` (`none` ends it), with each
    /// class's declaration.
    jump: []u32 = &.{},
    jump_next: std.ArrayList(u32) = .empty,
    jump_class: std.ArrayList(u32) = .empty,
    jump_decl: std.ArrayList(u32) = .empty,
    /// Per node: the imported use that suspends by itself (`terminals`
    /// index + 1), or the own `foreign suspends` whose class it is (+ 1);
    /// and, for a `pure` demand's chain, the same of one that is effectful
    /// by itself, `impure` or `suspends`.
    imported: []u32 = &.{},
    foreign: []u32 = &.{},
    imported_effectful: []u32 = &.{},
    foreign_effectful: []u32 = &.{},
    /// Per node: a refused `main` or `eq`/`compare` is on it, and whether
    /// the last chain ran through one.
    roots: []bool = &.{},
    through_root: bool = false,

    fn deinit(y: *Sync) void {
        const a = y.scratch;
        a.free(y.rev_head);
        y.rev_next.deinit(a);
        y.rev_from.deinit(a);
        y.rev_edge.deinit(a);
        a.free(y.jump);
        y.jump_next.deinit(a);
        y.jump_class.deinit(a);
        y.jump_decl.deinit(a);
        a.free(y.imported);
        a.free(y.foreign);
        a.free(y.imported_effectful);
        a.free(y.foreign_effectful);
        a.free(y.roots);
    }

    fn column(y: *Sync, fill: u32) Error![]u32 {
        const c = try y.scratch.alloc(u32, y.e.solved.nodes());
        @memset(c, fill);
        return c;
    }

    /// The reverse graph, the copies' classes and the chain's ends: built
    /// once, on the error path.
    fn build(y: *Sync) Error!void {
        const e = y.e;
        const s = &e.solved;
        const a = y.scratch;
        y.rev_head = try y.column(none);
        y.jump = try y.column(none);
        y.imported = try y.column(0);
        y.foreign = try y.column(0);
        y.imported_effectful = try y.column(0);
        y.foreign_effectful = try y.column(0);
        for (0..s.nodes()) |x| {
            var at = s.head.items[x];
            while (at != none) : (at = s.next.items[at]) {
                if (s.origin.items[at] == Effects.realm_origin) continue;
                const to = s.find(s.to.items[at]);
                try y.rev_from.append(a, @intCast(x));
                try y.rev_edge.append(a, at);
                try y.rev_next.append(a, y.rev_head[to]);
                y.rev_head[to] = @intCast(y.rev_from.items.len - 1);
            }
        }
        for (e.records.items) |r| {
            const target = declOf(e.scheme_decl, r.scheme) orelse continue;
            for (e.pairs.items[r.start..][0..r.len]) |p| {
                const copy = e.nodeOf(p.b) orelse continue;
                const class = e.nodeOf(p.a) orelse continue;
                if (s.classIndex(target, class) == null or copy == class) continue;
                // One copy may be several declarations' at once — an
                // argument unified with the parameter it is passed to.
                try y.jump_class.append(a, class);
                try y.jump_decl.append(a, target);
                try y.jump_next.append(a, y.jump[copy]);
                y.jump[copy] = @intCast(y.jump_class.items.len - 1);
            }
        }
        for (e.terminals.items, 0..) |t, i| {
            const nd = e.nodeOf(t.v) orelse continue;
            if (t.level == .suspends and y.imported[nd] == 0) y.imported[nd] = @intCast(i + 1);
            if (y.imported_effectful[nd] == 0) y.imported_effectful[nd] = @intCast(i + 1);
        }
        for (y.in.cx.bir.decls, 0..) |d, i| {
            if (d.kind != .foreign_value or d.rung == .pure) continue;
            for (s.classesOf(@intCast(i))) |c| {
                if (c.rung == .suspends) y.foreign[s.find(c.node)] = @intCast(i + 1);
                if (c.rung.effectful()) y.foreign_effectful[s.find(c.node)] = @intCast(i + 1);
            }
        }
    }

    // ---- Where the error points --------------------------------------

    /// A demand a use made from an own declaration's summary says where its
    /// class sits in the declaration's scheme only now: its first path.
    fn locate(y: *Sync, src: *Effects.Source) Error!void {
        if (src.target == none) return;
        const e = y.e;
        const store = e.store;
        if (src.target >= y.in.decl_scheme.len) return;
        const scheme = y.in.decl_scheme[src.target].unwrap() orelse return;
        const classes = e.solved.classesOf(src.target);
        if (src.class >= classes.len) return;
        const want = classes[src.class].node;
        const Frame = struct { v: Var, depth: u32, param: u32, field: u32, method: u32 };
        var stack: std.ArrayList(Frame) = .empty;
        defer stack.deinit(y.scratch);
        try stack.append(y.scratch, .{ .v = scheme, .depth = 0, .param = none, .field = none, .method = none });
        const mark = store.nextMark();
        while (stack.pop()) |f| {
            const r = store.find(f.v);
            if (store.mark(r) == mark) continue;
            store.setMark(r, mark);
            switch (store.content(r)) {
                .flex, .rigid => |flags| {
                    const set = Walk.constraints(flags);
                    for (0..set.count(store)) |i| {
                        const c = set.at(store, @intCast(i));
                        try stack.append(y.scratch, .{ .v = c.fn_var, .depth = 2, .param = none, .field = none, .method = @backingInt(c.name) });
                    }
                    continue;
                },
                else => {},
            }
            if (e.carries(r)) if (e.nodeOf(r)) |nd| if (nd == want) {
                src.demand.param = f.param;
                src.demand.field = f.field;
                src.demand.method = f.method;
                return;
            };
            var k: u32 = 0;
            while (Walk.stepped(store, r, k)) |c| : (k += 1) {
                var next: Frame = .{ .v = c.v, .depth = f.depth + 1, .param = f.param, .field = f.field, .method = f.method };
                switch (c.kind) {
                    // An alias's expansion is the same position.
                    .expansion => next.depth = f.depth,
                    .param => if (f.depth == 0) {
                        next.param = c.index;
                    },
                    .field => if (f.depth == 1 and f.param != none) {
                        next.field = c.index;
                    },
                    else => {},
                }
                try stack.append(y.scratch, next);
            }
        }
    }

    /// The region and token a demand's error points at (§15.4's table).
    fn regionOf(y: *const Sync, src: Effects.Source) struct { u32, ?u32 } {
        const bir = y.in.cx.bir;
        const d = src.demand;
        switch (d.kind) {
            .main, .value, .method, .extractor => {
                // `.extractor`: `decl` is the event declaration whose `via` names it.
                const decl = bir.decls[d.decl];
                return .{ @backingInt(decl.inst_start), decl.name_token };
            },
            .handler, .row, .key, .signature, .read => return .{ d.site, null },
            .argument, .cell => {},
        }
        if (d.site >= bir.insts.len or d.param == none) return .{ d.site, null };
        const arg = y.argument(d.site, d.param) orelse return .{ d.site, null };
        if (d.field != none and bir.instTag(arg) == .record) {
            for (bir.extraSlice(Bir.inlineRange(bir.instData(arg)), Bir.Field)) |f| {
                if (@backingInt(bir.symbol(f.name)) == d.field) return .{ @backingInt(f.value), null };
            }
        }
        return .{ @backingInt(arg), null };
    }

    /// The argument at parameter `param` of the call whose callee is the
    /// use `site`: a `call` naming it, or the method call it is.
    fn argument(y: *const Sync, site: u32, param: u32) ?Bir.Inst.Index {
        const bir = y.in.cx.bir;
        const at: Bir.Inst.Index = @fromBackingInt(@intCast(site));
        if (bir.instTag(at) == .method_call) {
            const data = bir.instData(at);
            if (param == 0) return @fromBackingInt(@intCast(data.lhs));
            const m = bir.extraData(@fromBackingInt(@intCast(data.rhs)), Bir.MethodCall);
            const args = bir.extraSlice(.{ .start = m.args_start, .end = m.args_end }, Bir.Inst.Index);
            return if (param - 1 < args.len) args[param - 1] else null;
        }
        const decl = declAt(bir, site) orelse return null;
        var i = @backingInt(decl.inst_start);
        while (i < @backingInt(decl.inst_end)) : (i += 1) {
            const inst: Bir.Inst.Index = @fromBackingInt(@intCast(i));
            if (bir.instTag(inst) != .call or bir.instData(inst).lhs != site) continue;
            const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(bir.instData(inst).rhs))), Bir.Inst.Index);
            return if (param < args.len) args[param] else null;
        }
        return null;
    }

    // ---- The chain -----------------------------------------------------

    const Step = union(enum) {
        /// An edge a call wrote: `Effects.sites` index.
        call: u32,
        /// An edge no call wrote: a function handed along.
        handed,
        /// Into an own declaration's body, whose summary the copy read.
        into: u32,
    };

    const End = union(enum) { none, imported: u32, foreign: u32 };

    /// The shortest path of `suspends` from where it starts to `start`,
    /// as the steps met walking out from `start`.
    fn chain(y: *Sync, start: u32, pure: bool, steps: *std.ArrayList(Step)) Error!End {
        const imported = if (pure) y.imported_effectful else y.imported;
        const foreign = if (pure) y.foreign_effectful else y.foreign;
        const s = &y.e.solved;
        const a = y.scratch;
        const parent = try y.column(none);
        defer a.free(parent);
        const via = try a.alloc(Step, s.nodes());
        defer a.free(via);
        var queue: std.ArrayList(u32) = .empty;
        defer queue.deinit(a);
        try queue.append(a, start);
        parent[start] = start;
        var head: usize = 0;
        const found: u32, const end: End = while (head < queue.items.len) : (head += 1) {
            const x = queue.items[head];
            if (imported[x] != 0) break .{ x, .{ .imported = imported[x] - 1 } };
            if (foreign[x] != 0) break .{ x, .{ .foreign = foreign[x] - 1 } };
            var j = y.jump[x];
            while (j != none) : (j = y.jump_next.items[j]) {
                const t = s.find(y.jump_class.items[j]);
                if (parent[t] == none and broken(s.level.items[t], pure)) {
                    parent[t] = x;
                    via[t] = .{ .into = y.jump_decl.items[j] };
                    try queue.append(a, t);
                }
            }
            var at = y.rev_head[x];
            while (at != none) : (at = y.rev_next.items[at]) {
                const from = s.find(y.rev_from.items[at]);
                if (parent[from] != none or !broken(s.level.items[from], pure)) continue;
                parent[from] = x;
                const origin = s.origin.items[y.rev_edge.items[at]];
                via[from] = if (origin == none or y.e.sites.items[origin].call == none) .handed else .{ .call = origin };
                try queue.append(a, from);
            }
        } else return .none;
        // Walk back from the end to `start`, then read it forwards.
        var at = found;
        const mark = steps.items.len;
        y.through_root = false;
        while (at != start) : (at = parent[at]) {
            if (y.roots[at]) y.through_root = true;
            try steps.append(a, via[at]);
        }
        std.mem.reverse(Step, steps.items[mark..]);
        return end;
    }

    // ---- The message -----------------------------------------------------

    /// The message, or null when the chain runs through a declaration that
    /// is refused itself (`main`, a type's `eq` or `compare`): that error
    /// says it, and this one would say it again.
    fn message(y: *Sync, src: Effects.Source) Error!?[]u8 {
        var steps: std.ArrayList(Step) = .empty;
        defer steps.deinit(y.scratch);
        const end = try y.chain(y.e.solved.find(src.node), src.demand.pure, &steps);
        const root = isRoot(src.demand.kind);
        if (!root and y.through_root) return null;
        const gpa = y.in.cx.gpa;
        var out: std.Io.Writer.Allocating = .init(gpa);
        errdefer out.deinit();
        const w = &out.writer;
        y.lead(w, src) catch return error.OutOfMemory;
        // A pure demand broken by suspension says so: "may be impure" would
        // name the weaker fault of the two.
        const suspends = y.e.solved.level.items[y.e.solved.find(src.node)] == .suspends;
        w.writeAll(if (src.demand.pure and !suspends) "\n\nBut it may be impure: " else "\n\nBut it may suspend: ") catch return error.OutOfMemory;
        y.explain(w, src, steps.items, end) catch return error.OutOfMemory;
        w.writeAll("\n\n") catch return error.OutOfMemory;
        y.hint(w, src) catch return error.OutOfMemory;
        return try out.toOwnedSlice();
    }

    /// What must not suspend, and why.
    fn lead(y: *Sync, w: *std.Io.Writer, src: Effects.Source) std.Io.Writer.Error!void {
        const d = src.demand;
        const cx = y.in.cx;
        switch (d.kind) {
            .main => return w.writeAll(
                "`main` must not suspend: it is evaluated once, when the program starts, where nothing can wait for it.",
            ),
            .value => {
                const decl = cx.bir.decls[d.decl];
                return w.print(
                    "`{s}` must not suspend: it is a value, evaluated once, when its module is loaded, where nothing can wait for it.",
                    .{cx.interner.slice(cx.bir.symbol(decl.name))},
                );
            },
            .read => {
                if (d.decl == none or d.decl >= cx.bir.decls.len) return w.writeAll(
                    "This method must not suspend: the value it is handed to runs it when the value is read, and a read cannot wait.",
                );
                return w.print(
                    "This method must not suspend: `{s}` runs it when `{s}` is read, and a read cannot wait.",
                    .{ cx.interner.slice(cx.bir.symbol(cx.bir.decls[d.decl].name)), cx.interner.slice(cx.bir.symbol(cx.bir.decls[d.decl].name)) },
                );
            },
            .method => {
                const decl = cx.bir.decls[d.decl];
                const name = cx.interner.slice(cx.bir.symbol(decl.name));
                const type_name = if (d.field != none) cx.interner.slice(@fromBackingInt(@intCast(d.field))) else "its type";
                const ops = if (std.mem.eql(u8, name, "eq")) "`==` and `≠`" else "`<`, `≤`, `>`, `≥`, `min` and `max`";
                return w.print(
                    "`{s}` must not suspend: it is what {s} call on `{s}`, and a comparison never suspends. `List` compares its elements from JavaScript, where nothing can wait.",
                    .{ name, ops, type_name },
                );
            },
            .handler => return w.writeAll("This handler must not suspend: the page calls it synchronously, while the event is being dispatched."),
            .extractor => return w.writeAll("This event's payload extractor must not suspend: a lowering calls it synchronously, while the event is dispatched, outside any fiber (`docs/design/boundary.md` §9.3)."),
            .row => return w.writeAll("This row function must not suspend: the page calls it synchronously, while it renders."),
            .key => return w.writeAll("This key function must not suspend: the page calls it synchronously, while it renders."),
            .signature => {
                const decl = cx.bir.decls[d.decl];
                if (d.pure) return w.print(
                    "This function must be pure: `{s}`'s signature marks it `pure`, so every caller is held to it.",
                    .{cx.interner.slice(cx.bir.symbol(decl.name))},
                );
                return w.print(
                    "This function must not suspend: `{s}`'s signature marks it `sync`, so every caller is held to it.",
                    .{cx.interner.slice(cx.bir.symbol(decl.name))},
                );
            },
            .argument, .cell => {},
        }
        var callee: std.Io.Writer.Allocating = .init(y.scratch);
        defer callee.deinit();
        try y.referenceName(&callee.writer, d.site);
        const name = callee.written();
        if (d.kind == .cell) {
            // §14.3 rule 3, amended 2026-12-31: the rung the cell's module
            // published, which its own reads call the cell at.
            if (d.param == none) return w.print(
                "This function must not suspend: through `{s}`, it reaches a top-level value of another module, a cell or the functions a value holds, and that module's own code calls it as a function that cannot suspend. A use in another module cannot change that.",
                .{name},
            );
            return w.print(
                "This function must not suspend: `{s}` hands it on to a top-level value of another module, a cell or the functions a value holds, and that module's own code calls it as a function that cannot suspend. A use in another module cannot change that.",
                .{name},
            );
        }
        if (d.pure) return y.leadPure(w, d, name);
        if (d.method != none) {
            return w.print("The `{s}` this call hands `{s}` must not suspend: `{s}` calls it synchronously.", .{ cx.interner.slice(@fromBackingInt(@intCast(d.method))), name, name });
        }
        if (d.field != none) {
            try w.print("The `{s}` function here must not suspend: ", .{cx.interner.slice(@fromBackingInt(@intCast(d.field)))});
        } else if (d.holder) {
            try w.writeAll("This value holds a function that must not suspend: ");
        } else {
            try w.writeAll("This function must not suspend: ");
        }
        switch (y.calleeKind(d.site)) {
            .platform => try w.print("`{s}` hands it to the platform, which calls it synchronously.", .{name}),
            .operator => try w.print("`{s}` calls it, through the type's own comparison, and a comparison never suspends.", .{name}),
            .beni => try w.print("`{s}` hands it on to a function that calls it synchronously.", .{name}),
        }
    }

    /// The chain (§15.4), in one sentence.
    fn explain(y: *Sync, w: *std.Io.Writer, src: Effects.Source, steps: []const Step, end: End) std.Io.Writer.Error!void {
        const e = y.e;
        const cx = y.in.cx;
        var first = true;
        var handed = false;
        // The reference the last call named, to say "which suspends" of it.
        var last_ref: u32 = none;
        for (steps) |step| switch (step) {
            .handed => if (!first) {
                handed = true;
            },
            .into => handed = false,
            .call => |origin| {
                const site = e.sites.items[origin];
                if (first) {
                    try y.subject(w, site, src, true);
                    try w.writeAll(" calls `");
                } else if (handed) {
                    try w.writeAll(" with a function that calls `");
                } else {
                    try w.writeAll(", and ");
                    try y.subject(w, site, src, false);
                    try w.writeAll(" calls `");
                }
                try y.calleeName(w, site.call);
                try w.writeByte('`');
                last_ref = y.calleeReference(site.call);
                first = false;
                handed = false;
            },
        };
        // What the end is by itself: a `pure` demand's chain may end at a
        // value that is impure and does not suspend.
        const end_ref: u32, const end_decl: u32, const verb: []const u8 = switch (end) {
            .none => {
                const may = if (src.demand.pure) "may be impure" else "may suspend";
                if (first) return w.print("something it calls {s}.", .{may});
                return w.print(", which {s}.", .{may});
            },
            .imported => |i| .{ e.terminals.items[i].site, none, if (e.terminals.items[i].level == .suspends) "suspends" else "is impure" },
            .foreign => |d| .{ none, d, if (cx.bir.decls[d].rung == .suspends) "suspends" else "is impure" },
        };
        const same = if (end_decl != none)
            last_ref != none and cx.bir.instTag(@fromBackingInt(@intCast(last_ref))) == .top and cx.bir.instData(@fromBackingInt(@intCast(last_ref))).lhs == end_decl
        else
            last_ref == end_ref;
        if (first) {
            try w.writeByte('`');
            try y.endName(w, end_ref, end_decl);
            return w.print("` {s}.", .{verb});
        }
        if (same) return w.print(", which {s}.", .{verb});
        try w.writeAll(" with `");
        try y.endName(w, end_ref, end_decl);
        try w.print("`, which {s}.", .{verb});
    }

    fn endName(y: *Sync, w: *std.Io.Writer, ref: u32, decl: u32) std.Io.Writer.Error!void {
        const cx = y.in.cx;
        if (decl != none) return w.writeAll(cx.interner.slice(cx.bir.symbol(cx.bir.decls[decl].name)));
        return y.referenceName(w, ref);
    }

    /// Who makes a call: the declaration, a `let` function, a lambda — or,
    /// first in the chain, "it" for the function the error points at.
    fn subject(y: *Sync, w: *std.Io.Writer, site: Effects.Site, src: Effects.Source, first: bool) std.Io.Writer.Error!void {
        const bir = y.in.cx.bir;
        const cx = y.in.cx;
        if (site.ambient != none and site.ambient < bir.insts.len) {
            const at: Bir.Inst.Index = @fromBackingInt(@intCast(site.ambient));
            if (bir.instTag(at) == .let_def) {
                const def = bir.extraData(@fromBackingInt(@intCast(bir.instData(at).lhs)), Bir.LetDef);
                if (declAt(bir, site.ambient)) |d| {
                    const local = d.locals_start + def.local;
                    if (local < bir.locals.len and bir.locals[local].name != .none) {
                        return w.print("`{s}`", .{cx.interner.slice(bir.symbol(bir.locals[local].name))});
                    }
                }
            } else if (first and !isRoot(src.demand.kind)) {
                // The first call made inside the function the error points at.
                return w.writeAll(if (src.demand.holder) "the function it holds" else "it");
            }
            try w.writeAll("a function in `");
            if (declAt(bir, site.ambient)) |d| try w.writeAll(cx.interner.slice(bir.symbol(d.name)));
            return w.writeByte('`');
        }
        const d = declAt(bir, site.call) orelse return w.writeAll("it");
        try w.print("`{s}`", .{cx.interner.slice(bir.symbol(d.name))});
    }

    /// The reference a call names: its callee, or the method call itself.
    fn calleeReference(y: *const Sync, call: u32) u32 {
        const bir = y.in.cx.bir;
        if (call >= bir.insts.len) return none;
        const at: Bir.Inst.Index = @fromBackingInt(@intCast(call));
        return if (bir.instTag(at) == .call) bir.instData(at).lhs else call;
    }

    fn calleeName(y: *Sync, w: *std.Io.Writer, call: u32) std.Io.Writer.Error!void {
        const ref = y.calleeReference(call);
        if (ref == none) return w.writeAll("a function");
        return y.referenceName(w, ref);
    }

    /// A reference as the author could write it: an own name bare, an
    /// imported one qualified by its module, a method call by its operator
    /// or method name.
    fn referenceName(y: *Sync, w: *std.Io.Writer, ref: u32) std.Io.Writer.Error!void {
        const cx = y.in.cx;
        const bir = cx.bir;
        if (ref == none or ref >= bir.insts.len) return w.writeAll("a function");
        const at: Bir.Inst.Index = @fromBackingInt(@intCast(ref));
        const data = bir.instData(at);
        switch (bir.instTag(at)) {
            .top => if (data.lhs < bir.decls.len) return w.writeAll(cx.interner.slice(bir.symbol(bir.decls[data.lhs].name))),
            .ext_value => if (data.lhs < cx.interfaces.len) {
                const module: Graph.Index = @fromBackingInt(@intCast(data.lhs));
                const iface = cx.iface(module);
                if (data.rhs < iface.values.len) return w.print("{s}.{s}", .{
                    cx.interner.slice(cx.graph.moduleName(module)),
                    cx.interner.slice(iface.valueName(@fromBackingInt(@intCast(data.rhs)))),
                });
            },
            .local => if (declAt(bir, ref)) |d| {
                const local = d.locals_start + data.lhs;
                if (local < bir.locals.len and bir.locals[local].name != .none) return w.writeAll(cx.interner.slice(bir.symbol(bir.locals[local].name)));
            },
            .method_call => {
                const m = bir.extraData(@fromBackingInt(@intCast(data.rhs)), Bir.MethodCall);
                if (m.origin.spelling()) |op| return w.writeAll(op);
                return w.writeAll(cx.interner.slice(bir.symbol(m.name)));
            },
            else => {},
        }
        return w.writeAll("a function");
    }

    const CalleeKind = enum { platform, operator, beni };

    fn calleeKind(y: *const Sync, site: u32) CalleeKind {
        const cx = y.in.cx;
        const bir = cx.bir;
        if (site >= bir.insts.len) return .beni;
        const at: Bir.Inst.Index = @fromBackingInt(@intCast(site));
        const data = bir.instData(at);
        return switch (bir.instTag(at)) {
            .top => if (data.lhs < bir.decls.len and (bir.decls[data.lhs].kind == .foreign_value or bir.decls[data.lhs].kind == .vocab_markup)) .platform else .beni,
            .ext_value => blk: {
                if (data.lhs >= cx.interfaces.len) break :blk .beni;
                const iface = cx.iface(@fromBackingInt(@intCast(data.lhs)));
                if (data.rhs >= iface.values.len) break :blk .beni;
                const value = iface.values[data.rhs];
                // A platform package's own beni function hands what it is
                // given to its platform as a `foreign` does (§15.2 item 1,
                // amended 2026-10-02: `Browser.program` is written in beni).
                const platform = cx.graph.modules.items(.package)[data.lhs] == .platform;
                break :blk if (value.is_foreign or value.is_markup_primitive or platform) .platform else .beni;
            },
            .method_call => if (bir.extraData(@fromBackingInt(@intCast(data.rhs)), Bir.MethodCall).origin.spelling() != null) .operator else .beni,
            else => .beni,
        };
    }

    /// What must be pure, and why: a `pure` demand (§15.1, amended
    /// 2026-12-29), at the argument a use hands on.
    fn leadPure(y: *Sync, w: *std.Io.Writer, d: Effects.Demand, name: []const u8) std.Io.Writer.Error!void {
        const cx = y.in.cx;
        if (d.method != none) {
            return w.print("The `{s}` this call hands `{s}` must be pure: `{s}` demands it.", .{ cx.interner.slice(@fromBackingInt(@intCast(d.method))), name, name });
        }
        if (d.field != none) {
            try w.print("The `{s}` function here must be pure: ", .{cx.interner.slice(@fromBackingInt(@intCast(d.field)))});
        } else if (d.holder) {
            try w.writeAll("This value holds a function that must be pure: ");
        } else {
            try w.writeAll("This function must be pure: ");
        }
        switch (y.calleeKind(d.site)) {
            .platform => try w.print("`{s}` hands it to the platform, which calls it while nothing else may run.", .{name}),
            .operator, .beni => try w.print("`{s}` hands it on to a function that calls it while nothing else may run.", .{name}),
        }
    }

    fn hint(y: *Sync, w: *std.Io.Writer, src: Effects.Source) std.Io.Writer.Error!void {
        _ = y;
        if (src.demand.pure and src.demand.kind != .cell) {
            try w.writeAll(
                "Hint: a pure function may neither suspend nor do anything impure, such as a `Ref` operation or a log through `Log`; a call into `Debug` is allowed. Do that work before or after the call, with what the call answers.",
            );
            return w.writeByte('\n');
        }
        switch (src.demand.kind) {
            .main => try w.writeAll(
                "Hint: `main` only describes the program. A value that may suspend can only be computed by a function the platform runs, never while `main` is evaluated.",
            ),
            .value => try w.writeAll(
                "Hint: make it a function — `λ⊤ → …` or a parameter — and call it where waiting is possible, from a function the platform runs.",
            ),
            .read => try w.writeAll(
                "Hint: give the value a parameter, so that a call of it can wait, or hand it a method that does not suspend.",
            ),
            .method => try w.writeAll(
                "Hint: compare what the values hold, and do the work that suspends before comparing them.",
            ),
            .cell => try w.writeAll(
                "Hint: a module calls the functions of its own top-level values as its own code makes them. Store this function from that module, so that its calls may wait, or do the waiting before and hand over a function that does not wait. A function that only reads the value can wrap the read in a λ of its own.",
            ),
            else => try w.writeAll(
                "Hint: a function called synchronously cannot wait for anything. Do the work that suspends before handing this function over, and pass it what that work produced.",
            ),
        }
        try w.writeByte('\n');
    }
};

/// A demand whose class is no function's own: a value's evaluation, a
/// well-known method, or a method a read runs (§15.2).
fn isRoot(kind: Effects.DemandKind) bool {
    return kind == .main or kind == .value or kind == .method or kind == .read;
}

/// The own declaration whose scheme's root is `scheme`.
fn declOf(pairs: []const [2]u32, scheme: Var) ?u32 {
    var lo: usize = 0;
    var hi: usize = pairs.len;
    while (lo < hi) {
        const mid = lo + (hi - lo) / 2;
        const at = pairs[mid][0];
        if (at < scheme.int()) lo = mid + 1 else if (at > scheme.int()) hi = mid else return pairs[mid][1];
    }
    return null;
}

/// The declaration whose instructions hold `inst`.
fn declAt(bir: *const Bir, inst: u32) ?Bir.Decl {
    for (bir.decls) |d| {
        if (inst >= @backingInt(d.inst_start) and inst < @backingInt(d.inst_end)) return d;
    }
    return null;
}
