//! The writers of core's `Dict` and `Set` that a call or a reference names
//! (`backend.md` §4, *Every platform edits in place*, amended 2026-12-23,
//! item 2; `ownership-kernel.md` §12 item 5). `core/Dict.js`'s writers edit
//! the storage they are given, so a call of one, or of a writer of `Set` or
//! a walked writer of `Dict` that calls one, writes in place. A write that
//! the module's channel authorises is that call. Every other is a copy at
//! the call: the base is `copy`'s answer, in the writer's own module. That
//! is a chain that copies (`platform.Chain.copiesLists`), a run that walks
//! no ownership, and a module whose channel publishes no write. `Lower`
//! writes the copy and `Reach` keeps the `copy` it names, so both read the
//! one answer here.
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

/// A writer of `Dict` or `Set`: the core module that declares it, its
/// spelling, and how many written arguments it takes after its evidence
/// (its first is the base).
pub const Writer = struct {
    module: Graph.Index,
    name: []const u8,
    arity: u32,
};

const dict_writers = [_]struct { []const u8, u32 }{
    .{ "insert", 3 }, .{ "remove", 2 }, .{ "swap", 3 }, .{ "insertAt", 4 }, .{ "update", 3 }, .{ "sortBy", 2 },
    // Private: `sortBy`'s writer, called only by `Dict.beni`.
    .{ "permute", 2 },
};
const set_writers = [_]struct { []const u8, u32 }{
    .{ "insert", 2 }, .{ "remove", 2 }, .{ "swap", 3 }, .{ "insertAt", 3 }, .{ "sortBy", 2 },
};

/// Which of core's keyed modules `module` is, if either.
fn keyedModule(cx: Ctx, module: Graph.Index) ?enum { dict, set } {
    if (module.int() >= cx.graph.count()) return null;
    if (cx.graph.modulePackage(module) != .core) return null;
    const name = cx.interner.slice(cx.graph.moduleName(module));
    if (std.mem.eql(u8, name, "Dict")) return .dict;
    if (std.mem.eql(u8, name, "Set")) return .set;
    return null;
}

/// The writer value `spelling` of core module `module` is, or null.
pub fn named(cx: Ctx, module: Graph.Index, spelling: []const u8) ?Writer {
    const table: []const struct { []const u8, u32 } = switch (keyedModule(cx, module) orelse return null) {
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
/// (`ofExt`), a `top` of one in `Dict` or `Set` itself, or a local that a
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

/// The first writer that evidence term `ti` hands on, at any depth of its
/// arguments: a writer passed as `where` evidence (`d.insert k v` in a
/// body whose `insert` is a requirement). The checker refuses such a
/// function on a chain that enforces (kernel §12 item 5); on one that
/// copies, each run of it copies (`Lower.termValue`).
pub fn ofTerm(cx: Ctx, dispatch: *const Dispatch, ti: Dispatch.TermIndex, depth: u32) ?Writer {
    if (depth > 64 or ti.int() >= dispatch.terms.len) return null;
    const t = dispatch.term(ti);
    switch (t) {
        .ext => |u| if (ofExt(cx, u.module, @backingInt(u.value))) |w| return w,
        else => {},
    }
    for (dispatch.argsOfTerm(ti)) |a| if (ofTerm(cx, dispatch, a, depth + 1)) |w| return w;
    return null;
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
