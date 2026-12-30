//! The ownership checker, layer 1: the place source (`docs/design/ownership-v2.md` §2.1, which
//! the kernel reads; `ownership-kernel.md` §2). `Place` reads a type through
//! `Place.Source`; this file is that source over the checker's tables, and with
//! `Place` the one part of the checker that reads a type's structure. A node of
//! the source graph is a canonical id, structural: a record by its fields'
//! text ranks and children, a tuple by its children, a nominal type by its
//! `TypeId` and its argument ids — the memo on `(head, argument places)`, so a
//! recursive type folds at its head and another instantiation is another place.
//! A nominal type's constructor payloads are its BIR constructor templates read
//! under an environment of argument ids (never fresh store variables), expanded
//! only when `Place` visits the node. A family's heads (`Family`, a
//! non-regular type) have one place each, with every argument the family's one
//! payload place, whose every step comes back to itself. `sequence` metadata
//! makes a list (`[*]` its argument), `cell` a cell (`◆`); `Int`, `Float`,
//! `Char`, `String` and a `crossing foreign type` cross; any other foreign type
//! is opaque. A store variable met again while it is being read (a cyclic type
//! with no name, #955) is one node, its knot kept.
//!
//! It was the first part of the checker v2's `own2/Groups.zig`; the rest of
//! that file, v2's solving of a declaration group, was deleted with v2.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ids = @import("Ids.zig");
const Family = @import("Family.zig");
const Place = @import("Place.zig");
const Applied = @import("Applied.zig");
const Bir = @import("../bir/Bir.zig");
const TypeStore = @import("../check/TypeStore.zig");
const Types = @import("../check/Types.zig");
const Dispatch = @import("../check/Dispatch.zig");
const Interface = @import("../resolve/Interface.zig");
const Graph = @import("../resolve/Graph.zig");
const InternPool = @import("../InternPool.zig");
const stamped = @import("../stamped.zig");
const Ast = @import("../parse/Ast.zig");
const Surface = @import("Surface.zig");

pub const PlaceId = Ids.PlaceId;
pub const Error = Ids.ChargeError;
const Var = TypeStore.Var;
const Step = Place.Step;
const none = Ids.none_int;

pub const Input = struct {
    gpa: Allocator,
    module: u32,
    bir: *const Bir,
    store: *TypeStore,
    inst_type: []const Var.Optional,
    local_type: []const Var.Optional,
    decl_scheme: []const Var.Optional,
    types: *const Types,
    /// Per module: its BIR, for constructor templates and callees' words.
    /// Another module's is read through a `Surface.View`, which holds a walk
    /// to what its walk digest hashed (`ownership-kernel.md` §7.1 rule 1).
    birs: Surface.Birs,
    provenance: []const Interface.Provenance,
    dispatch: ?*const Dispatch,
    /// Per global symbol, its rank in text order (§3.8).
    ranks: []const u32,
    /// The module graph: a schema's record endpoint is read from its plan
    /// (`Applied`); without it the endpoint is a `var` leaf.
    graph: ?*const Graph = null,
    /// Per module, whether it is in the core package.
    core: []const bool = &.{},
    /// Symbol text, to name a type's `eq`/`compare`.
    interner: ?*const InternPool.Global = null,

    pub fn isCore(in: *const Input, m: u32) bool {
        return m < in.core.len and in.core[m];
    }
};

// ---------------------------------------------------------------------------
// The place source
// ---------------------------------------------------------------------------

const Kind = enum(u8) { structural, nominal, cyclic, payload };

const Node = struct {
    kind: Kind,
    place_kind: Place.Kind,
    head: u32,
    /// `structural`, `cyclic`: a run of `kids`. `nominal`: the argument list. `payload`: the family.
    a: u32,
    b: u32,
};

const Kid = struct { step: Step, id: u32 };

pub const Adapter = struct {
    in: *const Input,
    gpa: Allocator,
    places: *Place.Table,
    account: *Ids.Account,
    nodes: std.ArrayList(Node) = .empty,
    kids: std.ArrayList(Kid) = .empty,
    /// Structural and nominal keys → id; argument lists as cons cells.
    keys: Ids.FixedDict(3) = .{},
    lists: Ids.FixedDict(2) = .{},
    list_cells: std.ArrayList([2]u32) = .empty,
    /// Store root → id, and roots being read (a cycle's knot).
    by_var: stamped.Column(u32, u32) = .{},
    open: stamped.Column(u32, u32) = .{},
    var_id: u32 = none,
    cross_id: u32 = none,
    closure_id: u32 = none,
    families: Family.Table = .{},
    /// While a payload's steps are read: where a family head's arguments go.
    contexts: ?*std.ArrayList(u32) = null,
    /// An alias expanded under an argument list → its id and what the
    /// expansion did that a memo does not repeat (`applied`; research
    /// report 131: a diamond of aliases 64 deep expanded 4⁶⁴ bodies).
    alias_memo: std.AutoHashMapUnmanaged([2]u32, AliasMemo) = .empty,
    /// The arguments of every family head met (`nominal`), which go to
    /// `contexts` while a payload is read; a kept expansion's, each at its
    /// last place, in `kept_logs` (`applied`), and the stamps that find the last places.
    family_log: std.ArrayList(u32) = .empty,
    kept_logs: std.ArrayList(u32) = .empty,
    log_seen: stamped.Column(u32, void) = .{},
    /// How many expansions are open: outside every one, nothing is logged.
    alias_depth: u32 = 0,
    /// Counts of what an expansion does that a kept id does not repeat for
    /// free: a reservation made, and a test of the account (a limit, which
    /// passes again unless the account failed since).
    term_reserves: u32 = 0,
    term_tests: u32 = 0,
    /// Whether an expansion that reserved is expanded again, so that each
    /// reservation is made again in the same order: v2's accounts are part
    /// of its verdict (§4.4). The checker's account has no allowance to pass and
    /// the checker counts its own work (its kernel §8), so it keeps them.
    repeat_reservations: bool = true,
    /// The variables closed and the fields read: work, which the checker counts.
    var_work: u64 = 0,
    /// The schema endpoints whose plan terms are being read (`Applied.ofSchema`).
    schema_open: stamped.Column(u32, void) = .{},

    const AliasMemo = struct { id: u32, tested: bool, reserved: bool, log: [2]u32 };

    pub fn deinit(a: *Adapter) void {
        a.alias_memo.deinit(a.gpa);
        a.schema_open.deinit(a.gpa);
        a.family_log.deinit(a.gpa);
        a.kept_logs.deinit(a.gpa);
        a.log_seen.deinit(a.gpa);
        a.families.deinit(a.gpa);
        a.nodes.deinit(a.gpa);
        a.kids.deinit(a.gpa);
        a.keys.deinit(a.gpa);
        a.lists.deinit(a.gpa);
        a.list_cells.deinit(a.gpa);
        a.by_var.deinit(a.gpa);
        a.open.deinit(a.gpa);
    }

    fn add(a: *Adapter, n: Node) Allocator.Error!u32 {
        const id: u32 = @intCast(a.nodes.items.len);
        try a.nodes.append(a.gpa, n);
        return id;
    }

    pub fn leaf(a: *Adapter, slot: *u32, k: Place.Kind) Allocator.Error!u32 {
        // `⊤`'s head is no type's, so it is told from a crossing type's.
        if (slot.* == none) slot.* = try a.add(.{ .kind = .structural, .place_kind = k, .head = if (k == .cross) none else 0, .a = 0, .b = 0 });
        return slot.*;
    }

    /// The cons list `(head, tail)`, interned.
    fn cons(a: *Adapter, head: u32, tail: u32) Ids.IndexError!u32 {
        const got = try a.lists.getOrPut(a.gpa, .{ head, tail });
        if (!got.found_existing) {
            got.value_ptr.* = @intCast(a.list_cells.items.len);
            try a.list_cells.append(a.gpa, .{ head, tail });
        }
        return got.value_ptr.*;
    }

    pub fn listOf(a: *Adapter, ids: []const u32) Ids.IndexError!u32 {
        var l: u32 = none;
        var i = ids.len;
        while (i > 0) {
            i -= 1;
            l = try a.cons(ids[i], l);
        }
        return l;
    }

    pub fn listAt(a: *const Adapter, list: u32, k: u32) u32 {
        var l = list;
        var i = k;
        while (l != none) : (i -= 1) {
            if (i == 0) return a.list_cells.items[l][0];
            l = a.list_cells.items[l][1];
        }
        return none;
    }

    /// A structural node by its kind and children, interned.
    pub fn structural(a: *Adapter, k: Place.Kind, head: u32, kids: []const Kid) Ids.IndexError!u32 {
        // The key: the children as a cons list of (step word, id) pairs.
        var l: u32 = none;
        var i = kids.len;
        while (i > 0) {
            i -= 1;
            l = try a.cons(try a.cons(kids[i].step.word(), kids[i].id), l);
        }
        const got = try a.keys.getOrPut(a.gpa, .{ @backingInt(k), head, l });
        if (got.found_existing) return got.value_ptr.*;
        const start: u32 = @intCast(a.kids.items.len);
        try a.kids.appendSlice(a.gpa, kids);
        got.value_ptr.* = try a.add(.{ .kind = .structural, .place_kind = k, .head = head, .a = start, .b = @intCast(kids.len) });
        return got.value_ptr.*;
    }

    /// `t` applied to `args`: a family's head reads its one place, every argument the payload.
    pub fn nominal(a: *Adapter, t: Types.TypeId, args: []const u32) Ids.IndexError!u32 {
        if (args.len == 0 or t.int() >= a.in.types.entries.len) return a.instance(t, args);
        const family = try a.families.of(a.gpa, a.in, t.int()) orelse return a.instance(t, args);
        if (a.alias_depth != 0) try a.family_log.appendSlice(a.gpa, args);
        if (a.contexts) |c| try c.appendSlice(a.gpa, args);
        const got = try a.keys.getOrPut(a.gpa, .{ 0x200, family, 0 });
        if (!got.found_existing) got.value_ptr.* = try a.add(.{ .kind = .payload, .place_kind = .@"var", .head = 0, .a = family, .b = 0 });
        const x = got.value_ptr.*;
        const xs = try a.gpa.alloc(u32, args.len);
        defer a.gpa.free(xs);
        @memset(xs, x);
        return a.instance(t, xs);
    }

    fn instance(a: *Adapter, t: Types.TypeId, args: []const u32) Ids.IndexError!u32 {
        const list = try a.listOf(args);
        const got = try a.keys.getOrPut(a.gpa, .{ 0x100, t.int(), list });
        if (got.found_existing) return got.value_ptr.*;
        got.value_ptr.* = try a.add(.{ .kind = .nominal, .place_kind = .ctor, .head = t.int(), .a = list, .b = @intCast(args.len) });
        return got.value_ptr.*;
    }

    /// A symbol's text rank (§3.8). Every symbol a body or a type names is
    /// interned by parsing and lowering, before `Enforce.inputs` ranks them
    /// all, and the checker interns none; a session id must never stand in
    /// for a rank (it would reach published bytes), so a miss is a defect.
    pub fn rank(a: *const Adapter, s: InternPool.Symbol) u32 {
        const i = @backingInt(s);
        if (i >= a.in.ranks.len) @panic("ownership v2: a symbol interned after the ranks were taken");
        return a.in.ranks[i];
    }

    // ---- store variables -----------------------------------------------------

    /// The id of store variable `v`: post-order over its structure on an explicit stack, each root once.
    pub fn ofVar(a: *Adapter, v: Var) Error!u32 {
        const store = a.in.store;
        const root, _ = store.resolved(v);
        if (a.by_var.get(root.int())) |id| return id;
        const Frame = struct { v: Var, expanded: bool };
        var stack: std.ArrayList(Frame) = .empty;
        defer stack.deinit(a.gpa);
        try stack.append(a.gpa, .{ .v = root, .expanded = false });
        var kids: std.ArrayList(Kid) = .empty;
        defer kids.deinit(a.gpa);
        var ids: std.ArrayList(u32) = .empty;
        defer ids.deinit(a.gpa);
        while (stack.pop()) |f| {
            const r, const c = store.resolved(f.v);
            if (a.by_var.contains(r.int())) continue;
            if (!f.expanded) {
                if (a.open.contains(r.int())) continue;
                try a.open.put(a.gpa, r.int(), none);
                try stack.append(a.gpa, .{ .v = r, .expanded = true });
                for (children(store, c)) |ch| {
                    const cr, _ = store.resolved(ch);
                    if (!a.by_var.contains(cr.int())) try stack.append(a.gpa, .{ .v = cr, .expanded = false });
                }
                continue;
            }
            const id = try a.close(c, &kids, &ids);
            const knot = a.open.get(r.int()).?;
            a.open.remove(r.int());
            if (knot != none) {
                // A cyclic type with no name: the knot is this node.
                a.nodes.items[knot] = a.nodes.items[id];
                try a.by_var.put(a.gpa, r.int(), knot);
            } else try a.by_var.put(a.gpa, r.int(), id);
        }
        return a.by_var.get(root.int()).?;
    }

    fn children(store: *TypeStore, c: TypeStore.Content) []const Var {
        return switch (c) {
            .structure => |s| switch (s) {
                .tuple => |r| store.vars(r),
                .app => |ap| store.vars(ap.args),
                else => &.{},
            },
            else => &.{},
        };
    }

    /// The id of a child read while its parent closes: its own, or the knot of a variable still open (a cycle).
    fn childId(a: *Adapter, v: Var) Error!u32 {
        const r, _ = a.in.store.resolved(v);
        if (a.by_var.get(r.int())) |id| return id;
        if (a.open.getPtr(r.int())) |knot| {
            if (knot.* == none) knot.* = try a.add(.{ .kind = .cyclic, .place_kind = .@"var", .head = 0, .a = 0, .b = 0 });
            return knot.*;
        }
        // A leaf, with no stack: a copy of a wide record reads one a field (report 145).
        const c = a.in.store.resolvedContent(v);
        if (c != .structure) {
            var kids: std.ArrayList(Kid) = .empty;
            var ids: std.ArrayList(u32) = .empty;
            const id = try a.close(c, &kids, &ids);
            try a.by_var.put(a.gpa, r.int(), id);
            return id;
        }
        // A record's field types are read here, on demand.
        return a.ofVar(v);
    }

    fn close(a: *Adapter, c: TypeStore.Content, kids: *std.ArrayList(Kid), ids: *std.ArrayList(u32)) Error!u32 {
        a.var_work +%= 1;
        const store = a.in.store;
        switch (c) {
            .flex, .rigid => |fl| return if (fl.kind.scalar()) a.leaf(&a.cross_id, .cross) else a.leaf(&a.var_id, .@"var"), // `[ 0 ]` is `List number`: no object
            .err, .alias => return a.leaf(&a.var_id, .@"var"),
            .structure => |s| switch (s) {
                .unit => return a.leaf(&a.cross_id, .cross),
                .func => return a.leaf(&a.closure_id, .closure),
                .empty_record => return a.structural(.record, 0, &.{}),
                .tuple => |t| {
                    kids.clearRetainingCapacity();
                    for (store.vars(t), 0..) |e, k| try kids.append(a.gpa, .{ .step = try Step.index(a.account, @intCast(k)), .id = try a.childId(e) });
                    return a.structural(.tuple, t.len, kids.items);
                },
                .record => |rec| {
                    // The fields along the extension chain.
                    var local: std.ArrayList(Kid) = .empty;
                    defer local.deinit(a.gpa);
                    var at = rec;
                    while (true) {
                        a.var_work +%= store.fields(at.fields).len;
                        for (store.fields(at.fields)) |fld| try local.append(a.gpa, .{ .step = try Step.field(a.account, a.rank(fld.name)), .id = try a.childId(fld.value) });
                        switch (store.resolvedContent(at.ext)) {
                            .structure => |es| switch (es) {
                                .record => |next| at = next,
                                else => break,
                            },
                            else => break,
                        }
                    }
                    sortKids(local.items);
                    if (store.resolvedContent(at.ext) != .structure) try local.append(a.gpa, .{ .step = try a.places.rowOf(a.gpa, a.account, local.items), .id = try a.leaf(&a.var_id, .@"var") });
                    return a.structural(.record, 0, local.items);
                },
                .app => |ap| {
                    ids.clearRetainingCapacity();
                    for (store.vars(ap.args)) |arg| try ids.append(a.gpa, try a.childId(arg));
                    return a.nominal(ap.type, ids.items);
                },
            },
        }
    }

    /// The kids of node `ext` when it is a record, a template's row argument; else null.
    pub fn recordKids(a: *Adapter, ext: ?u32) ?[]const Kid {
        const n = a.nodes.items[ext orelse return null];
        return if (n.kind == .structural and n.place_kind == .record) a.kids.items[n.a..][0..n.b] else null;
    }

    pub fn sortKids(kids: []Kid) void {
        std.mem.sort(Kid, kids, {}, struct {
            fn lessThan(_: void, x: Kid, y: Kid) bool {
                return x.step.word() < y.step.word();
            }
        }.lessThan);
    }

    // ---- templates -------------------------------------------------------------

    /// The id of BIR type instruction `inst` of module `m` under `env` (an
    /// argument list): a tree, post-order on an explicit stack. The table of
    /// closed instructions is a sparse map: it was a dense column as long as
    /// the instruction index, made for each constructor argument described,
    /// so a module's describing cost its arguments times its size (research
    /// report 130 §10, report 131).
    pub fn ofTerm(a: *Adapter, m: u32, inst: Bir.Inst.Index, env: u32) Error!u32 {
        const bir = a.in.birs.at(m);
        const Frame = struct { inst: Bir.Inst.Index, expanded: bool };
        var stack: std.ArrayList(Frame) = .empty;
        defer stack.deinit(a.gpa);
        var done: std.AutoHashMapUnmanaged(u32, u32) = .empty;
        defer done.deinit(a.gpa);
        var ops: std.ArrayList(Bir.Inst.Index) = .empty;
        defer ops.deinit(a.gpa);
        try stack.append(a.gpa, .{ .inst = inst, .expanded = false });
        while (stack.pop()) |f| {
            if (done.contains(f.inst.int())) continue;
            if (!f.expanded) {
                try stack.append(a.gpa, .{ .inst = f.inst, .expanded = true });
                ops.clearRetainingCapacity();
                try bir.operands(a.gpa, f.inst, &ops);
                for (ops.items) |o| try stack.append(a.gpa, .{ .inst = o, .expanded = false });
                continue;
            }
            try done.put(a.gpa, f.inst.int(), try a.closeTerm(m, f.inst, env, &done));
        }
        return done.get(inst.int()).?;
    }

    fn closeTerm(a: *Adapter, m: u32, inst: Bir.Inst.Index, env: u32, done: *const std.AutoHashMapUnmanaged(u32, u32)) Error!u32 {
        const bir = a.in.birs.at(m);
        const d = bir.instData(inst);
        const tag = bir.instTag(inst);
        switch (tag) {
            .type_var => {
                const p = Bir.TypeVarInfo.unpack(d.rhs).param;
                if (p == Bir.TypeVarInfo.param_none) return a.leaf(&a.var_id, .@"var");
                const id = a.listAt(env, p);
                return if (id == none) a.leaf(&a.var_id, .@"var") else id;
            },
            .type_unit => return a.leaf(&a.cross_id, .cross),
            .type_fn => return a.leaf(&a.closure_id, .closure),
            .type_tuple => {
                var kids: std.ArrayList(Kid) = .empty;
                defer kids.deinit(a.gpa);
                const elems = bir.extraSlice(Bir.inlineRange(d), Bir.Inst.Index);
                for (elems, 0..) |e, k| {
                    a.term_tests += 1;
                    try kids.append(a.gpa, .{ .step = try Step.index(a.account, @intCast(k)), .id = done.get(e.int()).? });
                }
                return a.structural(.tuple, @intCast(elems.len), kids.items);
            },
            .type_record, .type_record_ext => {
                var kids: std.ArrayList(Kid) = .empty;
                defer kids.deinit(a.gpa);
                const r = if (tag == .type_record) Bir.inlineRange(d) else bir.subRange(@fromBackingInt(d.rhs));
                for (bir.extraSlice(r, Bir.Field)) |fld| {
                    a.term_tests += 1;
                    try kids.append(a.gpa, .{ .step = try Step.field(a.account, a.rank(bir.symbol(fld.name))), .id = done.get(fld.value.int()).? });
                }
                const ext = if (tag == .type_record_ext) a.recordKids(done.get(d.lhs)) else @as(?[]const Kid, &.{});
                for (ext orelse &.{}) |ek| if (ek.step.kind == .field) try kids.append(a.gpa, ek);
                sortKids(kids.items);
                if (ext == null or (ext.?.len != 0 and ext.?[ext.?.len - 1].step.isRow())) {
                    a.term_reserves += 1;
                    try kids.append(a.gpa, .{ .step = try a.places.rowOf(a.gpa, a.account, kids.items), .id = try a.leaf(&a.var_id, .@"var") });
                }
                return a.structural(.record, 0, kids.items);
            },
            .type_app => {
                var args: std.ArrayList(u32) = .empty;
                defer args.deinit(a.gpa);
                for (bir.extraSlice(bir.subRange(@fromBackingInt(d.rhs)), Bir.Inst.Index)) |e| try args.append(a.gpa, done.get(e.int()).?);
                const head: Bir.Inst.Index = @fromBackingInt(d.lhs);
                return Applied.applied(a, a.in.types.headId(@fromBackingInt(m), bir.instTag(head), bir.instData(head)), args.items);
            },
            else => {
                const t = a.in.types.headId(@fromBackingInt(m), tag, d);
                if (t == .none) return a.leaf(&a.var_id, .@"var");
                return Applied.applied(a, t, &.{});
            },
        }
    }

    // ---- describing a node -------------------------------------------------------

    fn isPrimitive(a: *const Adapter, t: Types.TypeId) bool {
        const wk = a.in.types.well_known;
        return t == wk.int or t == wk.float or t == wk.char or t == wk.string;
    }

    fn crossingWord(bir: Surface.View, d: Bir.Decl) bool {
        for (bir.ownSlotsV2(d)) |s| if (s[0] == Bir.own_type and s[1] & Ast.OwnWord.crossing.bit() != 0) return true;
        return false;
    }

    fn describe(ctx: *anyopaque, id: u32, out: *std.ArrayList(Place.Child)) Allocator.Error!Place.Description {
        const a: *Adapter = @ptrCast(@alignCast(ctx));
        return a.describeOr(id, out) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            // A limit met while describing: the node is a leaf that may hold
            // anything; the account has the failure and stops the owner.
            else => blk: {
                if (err == error.ProbeLength) _ = a.account.probeFailed();
                break :blk .{ .kind = .@"var" };
            },
        };
    }

    fn describeOr(a: *Adapter, id: u32, out: *std.ArrayList(Place.Child)) Error!Place.Description {
        const n = a.nodes.items[id];
        switch (n.kind) {
            .structural, .cyclic => {
                for (a.kids.items[n.a..][0..n.b]) |k| try out.append(a.gpa, .{ .step = k.step, .@"var" = k.id });
                return .{ .kind = n.place_kind, .head = n.head };
            },
            .payload => {
                try a.payloadSteps(n.a, id, out);
                return .{ .kind = .@"var" };
            },
            .nominal => {},
        }
        const t: Types.TypeId = @fromBackingInt(n.head);
        const e = a.in.types.entries[t.int()];
        const arg0 = a.listAt(n.a, 0);
        if (e.schema_endpoint) return .{ .kind = .@"var" };
        const bir = a.in.birs.at(e.module.int());
        const decl = bir.decl(e.decl);
        switch (decl.own_kind) {
            .sequence, .keyed => if (a.listAt(n.a, @intFromBool(decl.own_kind == .keyed)) != none) { // `keyed`'s elements are its values (kernel §12)
                try out.append(a.gpa, .{ .step = Step.elem, .@"var" = a.listAt(n.a, @intFromBool(decl.own_kind == .keyed)) });
                return .{ .kind = .list, .head = n.head };
            },
            .cell => if (arg0 != none) {
                try out.append(a.gpa, .{ .step = Step.contents, .@"var" = arg0 });
                return .{ .kind = .ref, .head = n.head };
            },
            else => {},
        }
        switch (e.kind) {
            .foreign => {
                // Its head, so a block names which type crosses (§2.1).
                if (a.isPrimitive(t) or crossingWord(bir, decl)) return .{ .kind = .cross, .head = n.head };
                // A host value: its type arguments, where it has any, are
                // primitives, so none of them is a part (kernel §13 item 14,
                // *A part*, amended 2026-12-30). Any other argument can be
                // one, and the value stays `opaque`.
                var k: u32 = 0;
                const host = while (true) : (k += 1) {
                    const x = a.listAt(n.a, k);
                    if (x == none) break true;
                    const xn = a.nodes.items[x];
                    if (xn.kind != .nominal or !a.isPrimitive(@fromBackingInt(xn.head))) break false;
                };
                return .{ .kind = if (host) .host else .@"opaque", .head = n.head };
            },
            .alias => return .{ .kind = .@"var" },
            .adt => {
                for (bir.declCtors(decl), 0..) |c, ord| {
                    for (bir.extraSlice(.{ .start = c.args_start, .end = c.args_end }, Bir.Inst.Index), 0..) |arg, k| {
                        const step = try a.places.ctorStep(a.gpa, a.account, @intCast(ord), @intCast(k));
                        try out.append(a.gpa, .{ .step = step, .@"var" = try a.ofTerm(e.module.int(), arg, n.a) });
                    }
                }
                return .{ .kind = .ctor, .head = n.head };
            },
        }
    }

    /// Payload `x` of `family`: every step the structure its heads apply themselves
    /// at can take, each back to `x`, since what stands below it may be
    /// anything an instantiation chose (§2.1, *A family*). So no leaf of a
    /// context is here to say that a step holds no object.
    fn payloadSteps(a: *Adapter, family: u32, x: u32, out: *std.ArrayList(Place.Child)) Error!void {
        var todo: std.ArrayList(u32) = .empty;
        defer todo.deinit(a.gpa);
        const saved = a.contexts;
        a.contexts = &todo;
        defer a.contexts = saved;
        for (a.families.members(family)) |h| {
            const e = a.in.types.entries[h];
            const bir = a.in.birs.at(e.module.int());
            const xs = try a.gpa.alloc(u32, e.arity);
            defer a.gpa.free(xs);
            @memset(xs, x);
            const env = try a.listOf(xs);
            for (bir.declCtors(bir.decl(e.decl))) |c| {
                for (bir.extraSlice(.{ .start = c.args_start, .end = c.args_end }, Bir.Inst.Index)) |arg| _ = try a.ofTerm(e.module.int(), arg, env);
            }
        }
        var seen: Ids.FixedDict(1) = .{};
        defer seen.deinit(a.gpa);
        var words: Ids.FixedDict(1) = .{};
        defer words.deinit(a.gpa);
        var kids: std.ArrayList(Place.Child) = .empty;
        defer kids.deinit(a.gpa);
        var fields: std.ArrayList(Kid) = .empty;
        defer fields.deinit(a.gpa);
        var open_row = false;
        while (todo.pop()) |id| {
            if (id == x or (try seen.getOrPut(a.gpa, .{id})).found_existing) continue;
            kids.clearRetainingCapacity();
            _ = try a.describeOr(id, &kids);
            for (kids.items) |k| {
                try todo.append(a.gpa, k.@"var");
                if (k.step.isRow()) {
                    open_row = true;
                } else if (!(try words.getOrPut(a.gpa, .{k.step.word()})).found_existing) {
                    try out.append(a.gpa, .{ .step = k.step, .@"var" = x });
                    if (k.step.kind == .field) try fields.append(a.gpa, .{ .step = k.step, .id = x });
                }
            }
        }
        if (open_row) {
            sortKids(fields.items);
            try out.append(a.gpa, .{ .step = try a.places.rowOf(a.gpa, a.account, fields.items), .@"var" = x });
        }
    }

    pub fn source(a: *Adapter) Place.Source {
        return .{ .ctx = a, .describe = describe };
    }

    pub fn placeOfVar(a: *Adapter, v: Var.Optional) Error!PlaceId {
        const id = if (v.unwrap()) |x| try a.ofVar(x) else try a.leaf(&a.var_id, .@"var");
        return a.places.of(a.gpa, a.account, a.source(), id);
    }
};
