//! The writers of core's `List`, `Dict` and `Set` that a call or a
//! reference names (`backend.md` §4, *Every platform edits in place*,
//! amended 2026-12-23, items 2 and 3; `ownership-kernel.md` §12 item 5).
//! `core/List.beni`'s and `core/Dict.js`'s writers edit the storage they
//! are given, so a call of one, or of a writer of `Set` or a walked writer
//! (`List.update`, `Dict.update`) that calls one, writes in place. A write
//! that the module's channel authorises is that call. Every other is a copy
//! at the call: the base is `copy`'s answer, in the writer's own module.
//! That is a chain that copies (`platform.Chain.copiesLists`), a run that
//! walks no ownership, a module whose channel publishes no write, and a
//! link of a construction or a `++` chain after its first, which reads its
//! base and is no demand (`ownership-checker.md` §3.2). `Lower` writes the
//! copy and `Reach` keeps the `copy` it names, so both read the one answer
//! here.
//!
//! Obligations kept here: none (a reading of the BIR).

const std = @import("std");
const Bir = @import("../bir/Bir.zig");
const Dispatch = @import("../check/Dispatch.zig");
const Graph = @import("../resolve/Graph.zig");
const Interface = @import("../resolve/Interface.zig");
const InternPool = @import("../InternPool.zig");
const Prepass = @import("Prepass.zig");
const Channel = @import("Hoists.zig");

pub const Ctx = struct {
    graph: *const Graph,
    interfaces: []const Interface,
    provenance: []const Interface.Provenance,
    birs: []const *const Bir,
    interner: *const InternPool.Global,
};

/// A writer of `List`, `Dict` or `Set`: the core module that declares it,
/// its spelling, and how many written arguments it takes after its
/// evidence (its first is the base).
pub const Writer = struct {
    module: Graph.Index,
    name: []const u8,
    arity: u32,
};

const dict_writers = [_]struct { []const u8, u32 }{
    .{ "insert", 3 },  .{ "remove", 2 }, .{ "swap", 3 }, .{ "insertAt", 4 }, .{ "update", 3 }, .{ "sortBy", 2 },
    // Private: `sortBy`'s writer, called only by `Dict.beni`.
    .{ "permute", 2 },
};
const set_writers = [_]struct { []const u8, u32 }{
    .{ "insert", 2 }, .{ "remove", 2 }, .{ "swap", 3 }, .{ "insertAt", 3 }, .{ "sortBy", 2 },
};
const list_writers = [_]struct { []const u8, u32 }{
    .{ "set", 3 },      .{ "update", 3 },   .{ "swap", 3 },   .{ "push", 2 },  .{ "pop", 1 },
    .{ "insertAt", 3 }, .{ "removeAt", 2 }, .{ "append", 2 },
    // Private: `update`'s writer, called only by `List.beni`.
    .{ "focus", 3 },
};

/// Which of core's modules with writers `module` is, if any.
fn writerModule(cx: Ctx, module: Graph.Index) ?enum { list, dict, set } {
    if (module.int() >= cx.graph.count()) return null;
    if (cx.graph.modulePackage(module) != .core) return null;
    if (cx.graph.moduleName(module) == InternPool.WellKnown.List.symbol()) return .list;
    const name = cx.interner.slice(cx.graph.moduleName(module));
    if (std.mem.eql(u8, name, "Dict")) return .dict;
    if (std.mem.eql(u8, name, "Set")) return .set;
    return null;
}

/// The writer value `spelling` of core module `module` is, or null.
pub fn named(cx: Ctx, module: Graph.Index, spelling: []const u8) ?Writer {
    const table: []const struct { []const u8, u32 } = switch (writerModule(cx, module) orelse return null) {
        .list => &list_writers,
        .dict => &dict_writers,
        .set => &set_writers,
    };
    for (table) |w| if (std.mem.eql(u8, w[0], spelling)) return .{ .module = module, .name = w[0], .arity = w[1] };
    return null;
}

/// The definition a `let` binds local `inst` to.
fn letValueOf(bir: *const Bir, inst: Bir.Inst.Index) ?Bir.Inst.Index {
    const local = bir.instData(inst).lhs;
    for (bir.decls) |d| {
        if (inst.int() < d.inst_start.int() or inst.int() >= d.inst_end.int()) continue;
        const locals = bir.declLocals(d);
        if (local >= locals.len or locals[local].kind != .let) return null;
        const def = locals[local].inst;
        if (bir.instTag(def) != .let_def) return null;
        return @fromBackingInt(@intCast(bir.instData(def).rhs));
    }
    return null;
}

/// The writer value `value` of module `module`'s interface names: one of
/// core's, or a top-level alias of one, through any number of aliases and
/// modules (a platform's `pub ins = Dict.insert`, as `Mod.calleeOf` reads it).
pub fn ofExt(cx: Ctx, module: Graph.Index, value: u32) ?Writer {
    if (module.int() >= cx.interfaces.len) return null;
    if (cx.graph.modulePackage(module) == .core) {
        const iface = &cx.interfaces[module.int()];
        if (value >= iface.values.len) return null;
        return named(cx, module, cx.interner.slice(iface.symbols[@backingInt(iface.values[value].name)]));
    }
    if (module.int() >= cx.provenance.len) return null;
    const decl = cx.provenance[module.int()].valueDecl(value) orelse return null;
    var t: [2]u32 = .{ module.int(), decl.int() };
    var budget: u32 = 16;
    var moved = false;
    while (budget > 0) : (budget -= 1) {
        t = Prepass.aliasStep(cx.birs, cx.provenance, t) orelse break;
        moved = true;
    }
    if (!moved or t[0] >= cx.birs.len) return null;
    const target: Graph.Index = @fromBackingInt(t[0]);
    const bir = cx.birs[t[0]];
    if (t[1] >= bir.decls.len) return null;
    return named(cx, target, cx.interner.slice(bir.symbol(bir.decls[t[1]].name)));
}

/// The writer reference `inst` of module `m` names: an `ext_value` of one
/// (`ofExt`), a `top` of one in `List`, `Dict` or `Set` itself, or a local that a
/// `let` binds to such a reference, through a chain of such locals.
pub fn ofReference(cx: Ctx, m: Graph.Index, bir: *const Bir, inst: Bir.Inst.Index) ?Writer {
    var at = inst;
    var depth: u32 = 0;
    while (bir.instTag(at) == .local and depth < 8) : (depth += 1) at = letValueOf(bir, at) orelse return null;
    const d = bir.instData(at);
    return switch (bir.instTag(at)) {
        .ext_value => ofExt(cx, @fromBackingInt(@intCast(d.lhs)), d.rhs),
        .top => if (d.lhs < bir.decls.len) named(cx, m, cx.interner.slice(bir.symbol(bir.decls[d.lhs].name))) else null,
        else => null,
    };
}

/// The writer the call `inst` of module `m` runs: a `call` whose callee is
/// a writer reference (`ofReference`), or a `method_call` whose dispatch
/// term is a writer of core (`d.update k f`).
pub fn ofCall(cx: Ctx, m: Graph.Index, bir: *const Bir, dispatch: *const Dispatch, inst: Bir.Inst.Index) ?Writer {
    switch (bir.instTag(inst)) {
        .call => return ofReference(cx, m, bir, @fromBackingInt(@intCast(bir.instData(inst).lhs))),
        .method_call => {
            const site = dispatch.siteOf(inst) orelse return null;
            const ti = site.callee.unwrap() orelse return null;
            return switch (dispatch.term(ti)) {
                .ext => |u| ofExt(cx, u.module, @backingInt(u.value)),
                else => null,
            };
        },
        else => return null,
    }
}

/// Whether the write at instruction `inst` is one the module's channel
/// authorises: the channel lists it accepted. No channel authorises none.
pub fn authorised(channel: ?*const Channel.Table, inst: Bir.Inst.Index) bool {
    const c = channel orelse return false;
    return c.accepted(inst.int());
}

/// The declaration of `copy` in the writer's module: what a write that is
/// not authorised copies its base with.
pub fn copyDecl(cx: Ctx, w: Writer) ?u32 {
    if (w.module.int() >= cx.birs.len) return null;
    const bir = cx.birs[w.module.int()];
    for (bir.decls, 0..) |d, i| {
        if (std.mem.eql(u8, cx.interner.slice(bir.symbol(d.name)), "copy")) return @intCast(i);
    }
    return null;
}

/// What a call of `List.append` that a construction or a `++` chain made is
/// to the channel (`ownership-checker.md` §3.2): the chain makes one demand,
/// on its base. `base` is the call whose first operand is a construction's
/// first spread, judged by the line of the construction's root (the
/// outermost call, which is a `List.cons` when items lead: `[ x, …xs, y ]`).
/// `rest` is a later link — a later spread's call, or the right operand of a
/// `++` that is itself a `++` — which reads its base and writes nothing the
/// program holds, so it copies its base at the call.
pub const Link = union(enum) { none, base: u32, rest };

pub const Links = struct {
    marks: []const Link = &.{},

    pub fn of(chain: Links, inst: Bir.Inst.Index) Link {
        return if (inst.int() < chain.marks.len) chain.marks[inst.int()] else .none;
    }
};

/// The links of every construction and `++` chain of `bir`, in `scratch`.
pub fn links(scratch: std.mem.Allocator, bir: *const Bir, dispatch: *const Dispatch) std.mem.Allocator.Error!Links {
    var any = dispatch.appends.len != 0;
    for (bir.decls) |d| any = any or bir.spreads(d).len != 0;
    if (!any) return .{};
    const marks = try scratch.alloc(Link, bir.insts.len);
    @memset(marks, .none);
    // The call each instruction is the first operand of: an instruction is
    // the operand of at most one call.
    const first_of = try scratch.alloc(u32, bir.insts.len);
    @memset(first_of, std.math.maxInt(u32));
    for (0..bir.insts.len) |i| {
        const at: Bir.Inst.Index = @fromBackingInt(@intCast(i));
        if (bir.instTag(at) != .call) continue;
        const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(bir.instData(at).rhs))), Bir.Inst.Index);
        if (args.len != 0 and args[0].int() < first_of.len) first_of[args[0].int()] = @intCast(i);
    }
    for (bir.decls) |d| for (bir.spreads(d)) |s| {
        var first = true;
        for (bir.spreadItems(s)) |it| {
            if (it[1] != 1) continue;
            if (it[0] >= first_of.len) continue;
            const call = first_of[it[0]];
            if (call == std.math.maxInt(u32)) continue;
            marks[call] = if (first) .{ .base = s.root } else .rest;
            first = false;
        }
    };
    for (dispatch.appends) |c| {
        if (c.int() >= marks.len or bir.instTag(c) != .call) continue;
        const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(bir.instData(c).rhs))), Bir.Inst.Index);
        if (args.len != 2) continue;
        if (args[1].int() < marks.len and dispatch.isListAppend(args[1])) marks[args[1].int()] = .rest;
    }
    return .{ .marks = marks };
}

/// What the channel says of the write at instruction `inst`.
pub const Verdict = enum {
    /// Written in place.
    authorised,
    /// Copied at the call: a later link of a chain, which no line judges.
    rest,
    /// Copied at the call: no line of the channel accepts it. Where the
    /// channel publishes the module's writes this is a write no line judged
    /// (`backend.md` §4, *No writer call is unjudged*).
    unauthorised,
};

/// The verdict on the write at `inst`, through its chain's root where it is
/// a construction's base call.
pub fn verdict(channel: ?*const Channel.Table, chain: Links, inst: Bir.Inst.Index) Verdict {
    switch (chain.of(inst)) {
        .rest => return .rest,
        .base => |root| if (channel) |c| if (c.accepted(root)) return .authorised,
        .none => {},
    }
    return if (authorised(channel, inst)) .authorised else .unauthorised;
}
