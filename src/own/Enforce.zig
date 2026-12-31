//! The ownership checker, layer 5: the checker in a session (research report 111 §2): the
//! Driver's hook, the lowering channel for `--sanitize-lists`, and
//! `dump --stage=ownership`.
//!
//! A module's contracts go to its importers through `State.shared`, one slot
//! for each module, written by the worker that checked it, or that read it
//! from the module cache or the checked core (`restore`), before any importer
//! runs. Nothing is in the interface: the cache entry of a module holds its
//! block (`Block.zig`), and the checked core holds the entry of each module
//! that the binary carries (kernel §7.1).

const std = @import("std");
const Allocator = std.mem.Allocator;
const diagnostic = @import("diagnostic");
const Session = @import("../Session.zig");
const Graph = @import("../resolve/Graph.zig");
const Bir = @import("../bir/Bir.zig");
const Types = @import("../check/Types.zig");
const CheckModule = @import("../check/Check.zig").Module;
const Dispatch = @import("../check/Dispatch.zig");
const SchemaGraph = @import("../js/SchemaGraph.zig");
const Interface = @import("../resolve/Interface.zig");
const Driver = @import("../check/Driver.zig");
const CheckDiagnostics = @import("../check/Diagnostics.zig");
const Source = @import("Source.zig");
const Facts = @import("Facts.zig");
const Message = @import("Message.zig");
const Report = @import("Report.zig");
const Hoists = @import("Hoists.zig");
const Reads = @import("Reads.zig");
const InternPool = @import("../InternPool.zig");
const MarkupTree = @import("../js/MarkupTree.zig");
const Check = @import("Check.zig");
const Refusal = @import("Refusal.zig");
const Loc = @import("Loc.zig");
const Contract = @import("Contract.zig");
const Block = @import("Block.zig");
const Prepass = @import("Prepass.zig");
const SourceStore = @import("../SourceStore.zig");
const Surface = @import("Surface.zig");
const iface_bytes = @import("../resolve/iface_bytes.zig");

/// What a walk borrows of the session, per module and per symbol.
pub const Inputs = struct {
    birs: []*const Bir,
    names: [][]const u8,
    /// Per module, whether it is in the core package (`Session.fileIsCore`):
    /// its comparisons compose their evidence.
    core: []bool = &.{},
    /// Per global symbol its rank in text order, and per rank its symbol.
    ranks: []u32,
    rank_names: []InternPool.Symbol,

    pub fn deinit(i: *Inputs, gpa: Allocator) void {
        gpa.free(i.birs);
        gpa.free(i.names);
        gpa.free(i.core);
        gpa.free(i.ranks);
        gpa.free(i.rank_names);
    }
};

pub fn inputs(gpa: Allocator, session: *const Session) Allocator.Error!Inputs {
    const n = session.graph.count();
    var out: Inputs = .{
        .birs = try gpa.alloc(*const Bir, n),
        .names = try gpa.alloc([]const u8, n),
        .core = try gpa.alloc(bool, n),
        .ranks = &.{},
        .rank_names = &.{},
    };
    for (0..n) |i| {
        const f = session.graph.moduleFile(@fromBackingInt(@intCast(i)));
        out.birs[i] = session.artifacts.bir(f);
        out.names[i] = session.store.moduleName(f);
        out.core[i] = session.fileIsCore(f);
    }
    // Every symbol by its text, once (§3.8: steps order by text, never by
    // a session id).
    const interner = &session.interner;
    const count = interner.count();
    out.rank_names = try gpa.alloc(InternPool.Symbol, count);
    for (out.rank_names, 0..) |*s, i| s.* = @fromBackingInt(@intCast(i));
    std.mem.sort(InternPool.Symbol, out.rank_names, interner, struct {
        fn lessThan(in: *const InternPool.Global, a: InternPool.Symbol, b: InternPool.Symbol) bool {
            if (in.textRank(a)) |ra| if (in.textRank(b)) |rb| return ra < rb;
            return std.mem.lessThan(u8, in.slice(a), in.slice(b));
        }
    }.lessThan);
    out.ranks = try gpa.alloc(u32, count);
    for (out.rank_names, 0..) |s, r| out.ranks[@backingInt(s)] = @intCast(r);
    return out;
}

/// What one run keeps: each module's contracts, its report when a dump asked
/// for it, and its block when the run has a cache to store it in.
pub const State = struct {
    shared: Check.Shared,
    reports: []?*Report.Kept,
    /// Per module, its block for the module cache (kernel §7.1), or null: the
    /// module was not walked in this run, its walk made a diagnostic, or the
    /// run stores nothing. Written by the worker that walked the module.
    blocks: []?[]u8,
    /// Per module, in a safe build, what its walk digest hashed of its BIR
    /// (`Surface.Cover`), for the guard of each walk that reads it. Written
    /// by the worker that publishes the module, before any importer runs.
    covers: []?Surface.Cover,

    pub fn init(gpa: Allocator, modules: usize) Allocator.Error!*State {
        const s = try gpa.create(State);
        errdefer gpa.destroy(s);
        const published = try gpa.alloc(?*Contract.Published, modules);
        errdefer gpa.free(published);
        @memset(published, null);
        const reports = try gpa.alloc(?*Report.Kept, modules);
        errdefer gpa.free(reports);
        @memset(reports, null);
        const blocks = try gpa.alloc(?[]u8, modules);
        errdefer gpa.free(blocks);
        @memset(blocks, null);
        const covers = try gpa.alloc(?Surface.Cover, if (Surface.guarded) modules else 0);
        @memset(covers, null);
        s.* = .{ .shared = .{ .published = published }, .reports = reports, .blocks = blocks, .covers = covers };
        return s;
    }

    pub fn deinit(s: *State, gpa: Allocator) void {
        for (s.shared.published) |p| if (p) |x| x.deinit(gpa);
        gpa.free(s.shared.published);
        for (s.reports) |r| if (r) |k| k.deinit(gpa);
        gpa.free(s.reports);
        for (s.blocks) |b| if (b) |bytes| gpa.free(bytes);
        gpa.free(s.blocks);
        for (s.covers) |*c| if (c.*) |*x| x.deinit(gpa);
        gpa.free(s.covers);
        gpa.destroy(s);
    }

    /// Module `m`'s block for the cache, or null (`blocks`).
    pub fn block(s: *const State, m: usize) ?[]const u8 {
        return if (m < s.blocks.len) s.blocks[m] else null;
    }
};

pub const Context = struct {
    session: *Session,
    ins: *Inputs,
    state: *State,
};

/// The names a line prints, over a session.
const NameCtx = struct {
    session: *const Session,
    ins: *const Inputs,
    types: *const Types,
    arena: Allocator,

    fn typeQualified(ctx: *anyopaque, head: u32) []const u8 {
        return typeName(ctx, head);
    }

    fn field(ctx: *anyopaque, rank: u32) []const u8 {
        const c: *NameCtx = @ptrCast(@alignCast(ctx));
        if (rank >= c.ins.rank_names.len) return "?";
        return c.session.interner.slice(c.ins.rank_names[rank]);
    }

    fn entry(c: *NameCtx, head: u32) ?Types.Entry {
        return if (head < c.types.entries.len) c.types.entries[head] else null;
    }

    fn ctor(ctx: *anyopaque, head: u32, ordinal: u32) []const u8 {
        const c: *NameCtx = @ptrCast(@alignCast(ctx));
        const e = c.entry(head) orelse return "?";
        const bir = c.ins.birs[e.module.int()];
        const ctors = bir.declCtors(bir.decl(e.decl));
        if (ordinal >= ctors.len) return "?";
        return c.session.interner.slice(bir.symbol(ctors[ordinal].name));
    }

    fn typeName(ctx: *anyopaque, head: u32) []const u8 {
        const c: *NameCtx = @ptrCast(@alignCast(ctx));
        const e = c.entry(head) orelse return "?";
        return c.session.interner.slice(e.name);
    }

    fn position(ctx: *anyopaque, module: u32, tok: u32) Message.Position {
        const c: *NameCtx = @ptrCast(@alignCast(ctx));
        const s = c.session;
        const f = s.graph.moduleFile(@fromBackingInt(@intCast(module)));
        const line_starts = s.store.lineStarts(f);
        const sp = s.artifacts.spans(f);
        if (line_starts.len == 0 or tok >= sp.len()) return .{ .line = 0, .col = 0 };
        const pos = diagnostic.position(line_starts, s.store.bytes(f), sp.starts[tok]);
        return .{ .line = pos.line, .col = pos.col };
    }

    fn names(c: *NameCtx) Message.Names {
        return .{
            .ctx = c,
            .interner = &c.session.interner,
            .module_names = c.ins.names,
            .birs = c.ins.birs,
            .field = field,
            .ctor = ctor,
            .type_name = typeName,
            .type_qualified = typeQualified,
            .position = position,
        };
    }
};

/// The value of core that `callee` names, as `(module, spelling)`: an
/// `ext_value`, through a chain of locals that a `let` binds to it
/// (`upd = Dict.update`, `q = upd`), as `Lower.listWriterOf` follows it,
/// and through top-level aliases of other modules (a platform's `pub ins =
/// Dict.insert`), as `Mod.calleeOf` and `Lower.coreWriterAt` follow them.
fn coreValueOf(session: *const Session, birs: Surface.Birs, bir: *const Bir, callee: Bir.Inst.Index) ?struct { Graph.Index, []const u8 } {
    var at = callee;
    var depth: u32 = 0;
    while (bir.instTag(at) == .local and depth < 8) : (depth += 1) at = letValueOf(bir, at) orelse return null;
    if (bir.instTag(at) != .ext_value) return null;
    const d = bir.instData(at);
    const module: Graph.Index = @fromBackingInt(@intCast(d.lhs));
    if (module.int() >= session.resolution.interfaces.len) return null;
    if (session.graph.modulePackage(module) == .core) {
        _, const spelling = coreNames(session, module, d.rhs) orelse return null;
        return .{ module, spelling };
    }
    const provenance = session.resolution.provenance;
    if (module.int() >= provenance.len) return null;
    birs.note(module.int());
    const decl = provenance[module.int()].valueDecl(d.rhs) orelse return null;
    var t: [2]u32 = .{ module.int(), decl.int() };
    var budget: u32 = 16;
    while (budget > 0) : (budget -= 1) t = Prepass.aliasStep(birs, provenance, t) orelse break;
    if (t[0] == module.int() or t[0] >= birs.len) return null;
    const target: Graph.Index = @fromBackingInt(t[0]);
    const owner = birs.at(t[0]);
    if (session.graph.modulePackage(target) != .core or t[1] >= owner.declCount()) return null;
    return .{ target, session.interner.slice(owner.symbol(owner.declAt(t[1]).name)) };
}

/// The definition a `let` binds local `inst` to, as `Lower.letValueOf`
/// reads it.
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

/// The name of core module `module`, and the spelling of its value `value`.
fn coreNames(session: *const Session, module: Graph.Index, value: u32) ?struct { []const u8, []const u8 } {
    const iface = &session.resolution.interfaces[module.int()];
    if (value >= iface.values.len) return null;
    return .{ session.interner.slice(session.graph.moduleName(module)), session.interner.slice(iface.symbols[@backingInt(iface.values[value].name)]) };
}

/// Whether instruction `inst` is the body of a top-level alias
/// (`Prepass.isAliasShape`: a value of no parameter whose body is a name).
fn isAliasBody(bir: *const Bir, inst: u32) bool {
    for (bir.decls) |d| {
        const body = d.body.unwrap() orelse continue;
        if (body.int() == inst and Prepass.isAliasShape(bir, d)) return true;
    }
    return false;
}

/// The source of one module as a refusal's message reads it (`Refusal.Src`).
const RefusalSrc = struct {
    session: *const Session,
    file: SourceStore.Index,
    bir: *const Bir,

    fn of(ctx: *const anyopaque) *const RefusalSrc {
        return @ptrCast(@alignCast(ctx));
    }

    fn span(ctx: *const anyopaque, tok: u32) [2]diagnostic.Position {
        const c = of(ctx);
        const zero: diagnostic.Position = .{ .line = 0, .col = 0 };
        if (tok == Loc.none or c.session.store.lineStarts(c.file).len == 0 or tok >= c.session.artifacts.spans(c.file).len()) return .{ zero, zero };
        const s, const e = c.session.tokenSpan(c.file, tok);
        return .{ s, e };
    }

    fn line(ctx: *const anyopaque, n: u32) []const u8 {
        const c = of(ctx);
        const starts = c.session.store.lineStarts(c.file);
        const bytes = c.session.store.bytes(c.file);
        if (n == 0 or n > starts.len) return "";
        const from = starts[n - 1];
        const to = if (n < starts.len) starts[n] else @as(u32, @intCast(bytes.len));
        if (from > to or to > bytes.len) return "";
        return std.mem.trimEnd(u8, bytes[from..to], "\r\n");
    }

    /// The tokens of a base that is a name or a field of one, written
    /// `model.board`: a `local`, and each `field_access` or `tuple_index` of
    /// one (whose token is the field's).
    fn extent(ctx: *const anyopaque, l: *const Check.Line) ?[2]u32 {
        const c = of(ctx);
        const bir = c.bir;
        var at = l.base_inst;
        if (at == Loc.none or at >= bir.insts.len) return null;
        const tokens = bir.insts.items(.main_token);
        const last = tokens[at];
        var depth: u32 = 0;
        while (depth < 64) : (depth += 1) {
            const inst: Bir.Inst.Index = @fromBackingInt(at);
            switch (bir.instTag(inst)) {
                .local => return .{ tokens[at], last },
                .field_access, .tuple_index => {
                    const lhs = bir.instData(inst).lhs;
                    if (lhs >= bir.insts.len) return null;
                    at = lhs;
                },
                else => return null,
            }
        }
        return null;
    }
};

fn isOneOf(name: []const u8, names: []const []const u8) bool {
    for (names) |w| if (std.mem.eql(u8, w, name)) return true;
    return false;
}

/// The name of the top-level declaration of core module `m` itself that
/// `callee` is, directly or through a local bound to it: inside `List`, a
/// call of `update` is the same write a call of `List.update` is elsewhere,
/// and the lowering edits it as that writer (`InPlaceWriter.ofReference`).
fn ownTopOf(session: *const Session, m: Graph.Index, bir: *const Bir, callee: Bir.Inst.Index) ?[]const u8 {
    if (session.graph.modulePackage(m) != .core) return null;
    var at = callee;
    var depth: u32 = 0;
    while (bir.instTag(at) == .local and depth < 8) : (depth += 1) at = letValueOf(bir, at) orelse return null;
    if (bir.instTag(at) != .top) return null;
    const d = bir.instData(at);
    if (d.lhs >= bir.decls.len) return null;
    return session.interner.slice(bir.symbol(bir.decls[d.lhs].name));
}

/// The core value that instruction `inst` calls: a `call` of an
/// `ext_value` or of a local bound to one, or a `method_call` whose
/// dispatch term is a value of a core module (`d.update k f`).
fn coreCallee(session: *const Session, birs: Surface.Birs, m: Graph.Index, bir: *const Bir, dispatch: ?*const Dispatch, inst: u32) ?struct { Graph.Index, []const u8 } {
    if (inst >= bir.insts.len) return null;
    const call: Bir.Inst.Index = @fromBackingInt(inst);
    if (bir.instTag(call) == .call) {
        const callee: Bir.Inst.Index = @fromBackingInt(@intCast(bir.instData(call).lhs));
        if (ownTopOf(session, m, bir, callee)) |name| return .{ m, name };
        return coreValueOf(session, birs, bir, callee);
    }
    if (bir.instTag(call) != .method_call) return null;
    const dt = dispatch orelse return null;
    const site = dt.siteOf(call) orelse return null;
    const ti = site.callee.unwrap() orelse return null;
    return switch (dt.term(ti)) {
        .ext => |u| if (u.module.int() < session.resolution.interfaces.len and session.graph.modulePackage(u.module) == .core) (if (coreNames(session, u.module, @backingInt(u.value))) |n| .{ u.module, n[1] } else null) else null,
        // No other term names a value of another module.
        .top, .param, .derived, .ext_derived, .primitive, .undetermined, .field, .identity, .text, .codec => null,
    };
}

/// Whether instruction `inst` calls a walked writer of core by its name:
/// `List.update`, or one of `Dict`'s and `Set`'s (kernel §12), however the
/// call names it: directly, method-style (`d.update k f`), or through a
/// local alias (`upd = Dict.update`).
fn callsCoreWriter(session: *const Session, birs: Surface.Birs, m: Graph.Index, bir: *const Bir, dispatch: ?*const Dispatch, inst: u32) bool {
    const module, const name = coreCallee(session, birs, m, bir, dispatch, inst) orelse return false;
    const module_name = session.interner.slice(session.graph.moduleName(module));
    if (session.graph.moduleName(module) == InternPool.WellKnown.List.symbol()) return std.mem.eql(u8, name, "update");
    // The walked writers of `Dict` and `Set` (kernel §12): the write is a
    // row's inside core, and the lowering edits the call as the writer.
    if (std.mem.eql(u8, module_name, "Dict")) return isOneOf(name, &.{ "update", "sortBy" });
    if (std.mem.eql(u8, module_name, "Set")) return isOneOf(name, &.{ "insert", "remove", "swap", "insertAt", "sortBy" });
    return false;
}

/// The qualified name of the writer of core's `List`, `Dict` or `Set` that
/// instruction `inst` names as a value: an `ext_value` of the writer, or
/// of a top-level alias of it (`coreValueOf`), anywhere but as the callee
/// of a `call` (`callee`). Kernel §12 item 5, *A writer value is routed
/// where it is made*: each run of it is judged where it runs, and the
/// lowering routes the value where the reference is (`Lower.reference`,
/// which reads the same instructions).
fn valueWriter(session: *const Session, birs: Surface.Birs, m: Graph.Index, bir: *const Bir, callee: []const bool, inst: u32) ?[]const u8 {
    const at: Bir.Inst.Index = @fromBackingInt(inst);
    if (callee[inst]) return null;
    // Inside core's `List`, `Dict` or `Set`, a writer of the module itself
    // named as a value (`upd = update`) is the same value its qualified
    // name is elsewhere (`ownTopOf`).
    const module, const name = switch (bir.instTag(at)) {
        .ext_value => coreValueOf(session, birs, bir, at) orelse return null,
        .top => .{ m, ownTopOf(session, m, bir, at) orelse return null },
        else => return null,
    };
    const module_name = session.interner.slice(session.graph.moduleName(module));
    const writers: []const []const u8 = if (session.graph.moduleName(module) == InternPool.WellKnown.List.symbol())
        &.{ "List.set", "List.update", "List.push", "List.pop", "List.swap", "List.insertAt", "List.removeAt", "List.append" }
    else if (std.mem.eql(u8, module_name, "Dict"))
        &.{ "Dict.insert", "Dict.remove", "Dict.update", "Dict.swap", "Dict.insertAt", "Dict.sortBy" }
    else if (std.mem.eql(u8, module_name, "Set"))
        &.{ "Set.insert", "Set.remove", "Set.swap", "Set.insertAt", "Set.sortBy" }
    else
        &.{};
    for (writers) |w| if (std.mem.eql(u8, w[module_name.len + 1 ..], name)) return w;
    return null;
}

/// The names of a block over a session (`Block.Names`, `Block.Remap`;
/// kernel §7.1): a field's text rank as its text, a `TypeId` as its
/// package, its module and its name, and back.
const BlockCtx = struct {
    session: *const Session,
    ins: *const Inputs,
    types: *const Types,

    fn field(ctx: *anyopaque, rank: u32) ?[]const u8 {
        const c: *BlockCtx = @ptrCast(@alignCast(ctx));
        if (rank >= c.ins.rank_names.len) return null;
        const text = c.session.interner.slice(c.ins.rank_names[rank]);
        // The reader finds the rank by the text: a text that does not give
        // this rank back has no block.
        if (rankOf(ctx, text) != rank) return null;
        return text;
    }

    fn rankOf(ctx: *anyopaque, name: []const u8) ?u32 {
        const c: *BlockCtx = @ptrCast(@alignCast(ctx));
        const symbol = c.session.interner.find(name) orelse return null;
        const i = @backingInt(symbol);
        return if (i < c.ins.ranks.len) c.ins.ranks[i] else null;
    }

    fn typeName(ctx: *anyopaque, id: u32) ?Block.TypeName {
        const c: *BlockCtx = @ptrCast(@alignCast(ctx));
        if (id >= c.types.entries.len) return null;
        const e = c.types.entries[id];
        const name: Block.TypeName = .{ .package = @backingInt(e.package), .module = c.session.interner.slice(e.module_name), .name = c.session.interner.slice(e.name) };
        // As a field: a name that does not give this id back (two types of
        // one name in a module that has an error, a type that no module
        // declares by a name) has no block.
        if (typeId(ctx, name) != id) return null;
        return name;
    }

    /// The type named `n`, as `Types.find` finds it. Not through
    /// `Types.find`: that notes a read for the self-check of the cutoff key
    /// (`check/reads.zig`). A block names the types of its contracts, which
    /// are of the module or of a module that it reaches through its edges, and
    /// a name that no longer gives a type is a miss.
    fn typeId(ctx: *anyopaque, n: Block.TypeName) ?u32 {
        const c: *BlockCtx = @ptrCast(@alignCast(ctx));
        const package = std.enums.fromInt(SourceStore.Package, n.package) orelse return null;
        const module = c.session.interner.find(n.module) orelse return null;
        const name = c.session.interner.find(n.name) orelse return null;
        const m = c.session.graph.find(package, module) orelse return null;
        const types = c.types;
        if (m.int() + 1 >= types.entry_offsets.len) return null;
        const sorted = types.by_name[types.entry_offsets[m.int()]..types.entry_offsets[m.int() + 1]];
        const Order = struct {
            entries: []const Types.Entry,
            name: InternPool.Symbol,
            fn order(cx: @This(), id: Types.TypeId) std.math.Order {
                return std.math.order(@backingInt(cx.name), @backingInt(cx.entries[id.int()].name));
            }
        };
        const at = std.sort.lowerBound(Types.TypeId, sorted, Order{ .entries = types.entries, .name = name }, Order.order);
        if (at < sorted.len and types.entries[sorted[at].int()].name == name) return sorted[at].int();
        return null;
    }

    fn moduleName(ctx: *anyopaque, index: u32) ?Block.ModuleName {
        const c: *BlockCtx = @ptrCast(@alignCast(ctx));
        if (index >= c.session.graph.count()) return null;
        const m: Graph.Index = @fromBackingInt(@intCast(index));
        const name: Block.ModuleName = .{ .package = @backingInt(c.session.graph.modulePackage(m)), .name = c.session.interner.slice(c.session.graph.moduleName(m)) };
        // As a type: a name that does not give this module back has no block.
        if (moduleIndex(ctx, name) != index) return null;
        return name;
    }

    fn moduleIndex(ctx: *anyopaque, n: Block.ModuleName) ?u32 {
        const c: *BlockCtx = @ptrCast(@alignCast(ctx));
        const package = std.enums.fromInt(SourceStore.Package, n.package) orelse return null;
        const name = c.session.interner.find(n.name) orelse return null;
        return (c.session.graph.find(package, name) orelse return null).int();
    }

    fn names(c: *BlockCtx) Block.Names {
        return .{ .ctx = c, .field = field, .type = typeName, .module = moduleName };
    }

    fn remap(c: *BlockCtx) Block.Remap {
        return .{ .ctx = c, .field = rankOf, .type = typeId, .module = moduleIndex };
    }
};

/// Whether instruction `inst` is one of declaration `decl` of `bir`.
fn inDecl(bir: *const Bir, decl: u32, inst: u32) bool {
    if (decl >= bir.decls.len) return false;
    const d = bir.decls[decl];
    return inst >= d.inst_start.int() and inst < d.inst_end.int();
}

/// Whether the functions that contract `c` of module `mi` answers, at any
/// depth, name instructions of that module and declarations of a module of
/// the build (`Contract.Made`; `Frame.madeVal` makes a code of each).
fn madeFits(birs: []const *const Bir, mi: u32, c: *const Contract.Contract, depth: u32) bool {
    if (depth > 64) return false;
    var it = Contract.nested(c);
    while (it.next()) |xs| if (!madesFit(birs, mi, xs, depth)) return false;
    return true;
}

fn madesFit(birs: []const *const Bir, mi: u32, xs: []const Contract.Made, depth: u32) bool {
    for (xs) |x| {
        // A lambda of another module names it in `decl`, with no declaration
        // (`Contract.Made`); a named declaration names its module and index.
        if (x.decl[0] != Contract.none and x.decl[0] >= birs.len) return false;
        const owner = if (x.decl[0] != Contract.none) x.decl[0] else mi;
        if (x.inst != Contract.none and x.inst >= birs[owner].insts.len) return false;
        if (x.inst == Contract.none and x.decl[0] != Contract.none and x.decl[1] >= birs[x.decl[0]].decls.len) return false;
        // The contract of a declaration or a lambda of another module is that
        // module's: the functions it answers are of that module.
        if (!madeFits(birs, owner, x.contract, depth + 1)) return false;
    }
    return true;
}

/// Whether what a block gave for module `mi` names only what the module's
/// BIR has: the lowering indexes the BIR with each number of a row
/// (`Lower.hoistReads`, as the checker v1's hoist table was checked against
/// rows), and a walk with each instruction and declaration of a function
/// that a contract answers.
fn fitsBir(birs: []const *const Bir, mi: u32, l: *const Block.Loaded) bool {
    const bir = birs[mi];
    if (l.published) |p| {
        if (p.contracts.len != bir.decls.len) return false;
        for (p.contracts) |co| if (co) |c| if (!madeFits(birs, mi, c, 0)) return false;
    }
    for (l.channel.writes) |w| if (w.inst >= bir.insts.len) return false;
    for (l.channel.demands) |x| if (x >= bir.insts.len) return false;
    for (l.record_calls) |c| if (c >= bir.insts.len) return false;
    const none = std.math.maxInt(u32);
    for (l.reads) |r| {
        if (!inDecl(bir, r.decl, r.inst) or !inDecl(bir, r.decl, r.placement)) return false;
        // The update, or none for a closure's read alone; the closure, or
        // none for a read of the body itself (`Reads.Read`).
        if (r.demand != none and !inDecl(bir, r.decl, r.demand)) return false;
        if (r.capture != none and !inDecl(bir, r.decl, r.capture)) return false;
        const decl = bir.decls[r.decl];
        if (r.holder >= decl.locals_end - decl.locals_start) return false;
        if (r.phase > 2) return false;
        // A chain of `path_len` field reads, from the holder.
        var at: Bir.Inst.Index = @fromBackingInt(r.inst);
        var left = r.path_len;
        while (left > 0) : (left -= 1) {
            const tag = bir.instTag(at);
            if (tag != .field_access and tag != .tuple_index) return false;
            const below = bir.instData(at).lhs;
            if (!inDecl(bir, r.decl, below)) return false;
            at = @fromBackingInt(below);
        }
        if (bir.instTag(at) != .local or bir.instData(at).lhs != r.holder) return false;
    }
    return true;
}

/// Module `m`'s walk digest (kernel §7.1 rule 1, `own/Surface.zig`): a
/// hash of what a walk of another module reads of `m` (the declarations
/// that it can read, with no position, and the provenance, `Surface.digest`;
/// their contracts, `Block.reachedHash`; the plan, `Surface.planDigest`) and
/// of the walk digest of each edge of `m`, which `walk` holds: each was
/// published before `m` was released. Made from what is in memory after
/// `m`'s walk or its restore, so a hit and a miss give one digest. `key` is
/// `m`'s key in use, which holds every input of its walk.
pub fn walkDigest(ctx: *const Context, d: *Driver, m: Graph.Index, walk: []const Surface.Digest, key: [16]u8) Allocator.Error!Surface.Digest {
    const session = ctx.session;
    const gpa = d.gpa;
    const mi = m.int();
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    try bytes.appendSlice(gpa, "BENIWALK");
    try appendU32(gpa, &bytes, walk_version);
    try bytes.append(gpa, @backingInt(session.graph.modulePackage(m)));
    try appendText(gpa, &bytes, session.interner.slice(session.graph.moduleName(m)));

    // (b), (c) The declarations that another module's walk can read, with
    // no position, and the provenance.
    const provenance = session.resolution.provenance;
    const empty: @TypeOf(provenance[0]) = .empty;
    var cover: Surface.Cover = .{};
    var reach: Surface.Reach = .{};
    defer reach.deinit(gpa);
    const plan_terms: ?Interface = if (mi < d.plans.len) Surface.planTerms(&d.plans[mi]) else null;
    const surface = try Surface.digest(
        gpa,
        ctx.ins.birs[mi],
        if (mi < provenance.len) &provenance[mi] else &empty,
        .{
            .package = @backingInt(session.graph.modulePackage(m)),
            .name = session.interner.slice(session.graph.moduleName(m)),
            .iface = &d.interfaces[mi],
            .plan_terms = if (plan_terms) |*v| v else null,
        },
        .{ .graph = &session.graph, .interner = &session.interner },
        if (Surface.guarded) &cover else null,
        &reach,
    );
    if (Surface.guarded and mi < ctx.state.covers.len) {
        if (ctx.state.covers[mi]) |*old| old.deinit(gpa);
        ctx.state.covers[mi] = cover;
    } else cover.deinit(gpa);

    // (a) The contracts of those declarations, and the derived facts of all
    // but this module's types that none of them reaches. A module that was
    // not walked has none; one whose contracts cannot be written gives its
    // key.
    const published = if (mi < ctx.state.shared.published.len) ctx.state.shared.published[mi] else null;
    if (published) |p| {
        var bc: BlockCtx = .{ .session = session, .ins = ctx.ins, .types = d.types };
        const reached = try gpa.alloc(bool, reach.decls.bit_length);
        defer gpa.free(reached);
        for (reached, 0..) |*r, i| r.* = reach.decls.isSet(i);
        const fact = try gpa.alloc(bool, p.derived.len);
        defer gpa.free(fact);
        for (fact, p.derived) |*f, x| {
            f.* = true;
            if (x.type >= d.types.entries.len) continue;
            const e = d.types.entries[x.type];
            if (e.module == m and e.decl.int() < reached.len and !reached[e.decl.int()]) f.* = false;
        }
        if (try Block.reachedHash(gpa, p, reached, fact, bc.names())) |h| {
            try bytes.append(gpa, 1);
            try bytes.appendSlice(gpa, &h);
        } else {
            // The module's key, and what the key no longer names that its
            // contracts read: whether the run is `--library` (kernel §7.1
            // rule 2, amended 2026-12-23; `libraryOf`).
            try bytes.append(gpa, 2);
            try bytes.appendSlice(gpa, &key);
            try bytes.append(gpa, @intFromBool(libraryOf(session, m)));
        }
    } else try bytes.append(gpa, 0);
    try bytes.appendSlice(gpa, &surface);

    // (d) The schema plan as a walk reads it (`Surface.planDigest`).
    if (mi < d.plans.len and (d.plans[mi].definitions.len != 0 or d.plans[mi].codecs.len != 0)) {
        const graph: SchemaGraph = .{
            .graph = &session.graph,
            .plans = d.plans,
            .birs = ctx.ins.birs,
            .interfaces = session.resolution.interfaces,
            .provenance = session.resolution.provenance,
            .interner = &session.interner,
        };
        try bytes.append(gpa, 1);
        try bytes.appendSlice(gpa, &try Surface.planDigest(gpa, graph, m));
    } else try bytes.append(gpa, 0);

    // (e) The walk digest of each edge, sorted by package and name, once.
    const Edge = struct { package: u8, name: []const u8, walk: Surface.Digest };
    var edges: std.ArrayList(Edge) = .empty;
    defer edges.deinit(gpa);
    for (session.graph.dependencies(m)) |dep| {
        if (dep == m) continue;
        try edges.append(gpa, .{
            .package = @backingInt(session.graph.modulePackage(dep)),
            .name = session.interner.slice(session.graph.moduleName(dep)),
            .walk = if (dep.int() < walk.len) walk[dep.int()] else Surface.none,
        });
    }
    std.mem.sort(Edge, edges.items, {}, struct {
        fn f(_: void, a: Edge, b: Edge) bool {
            if (a.package != b.package) return a.package < b.package;
            return std.mem.lessThan(u8, a.name, b.name);
        }
    }.f);
    var count: u32 = 0;
    for (edges.items, 0..) |e, i| {
        if (i != 0 and edges.items[i - 1].package == e.package and std.mem.eql(u8, edges.items[i - 1].name, e.name)) continue;
        count += 1;
    }
    try appendU32(gpa, &bytes, count);
    for (edges.items, 0..) |e, i| {
        if (i != 0 and edges.items[i - 1].package == e.package and std.mem.eql(u8, edges.items[i - 1].name, e.name)) continue;
        try bytes.append(gpa, e.package);
        try appendText(gpa, &bytes, e.name);
        try bytes.appendSlice(gpa, &e.walk);
    }
    return iface_bytes.hash(bytes.items);
}

/// Bumped when the meaning of a byte of `walkDigest` changes.
const walk_version: u32 = 3;

fn appendU32(gpa: Allocator, out: *std.ArrayList(u8), v: u32) Allocator.Error!void {
    var b: [4]u8 = undefined;
    std.mem.writeInt(u32, &b, v, .little);
    try out.appendSlice(gpa, &b);
}

fn appendText(gpa: Allocator, out: *std.ArrayList(u8), t: []const u8) Allocator.Error!void {
    try appendU32(gpa, out, @intCast(t.len));
    try out.appendSlice(gpa, t);
}

/// What the walk of module `m` may read of other modules (kernel §7.1 rule
/// 1, (e) and (f)): `m`, each module that it has an edge to at some depth,
/// and, for a module outside core, each implicit core module and each
/// module that one has an edge to at some depth.
fn reachOf(arena: Allocator, session: *const Session, m: Graph.Index) Allocator.Error![]const bool {
    const n = session.graph.count();
    const out = try arena.alloc(bool, n);
    @memset(out, false);
    var stack: std.ArrayList(Graph.Index) = .empty;
    try stack.append(arena, m);
    if (session.graph.modulePackage(m) != .core) {
        for (0..n) |i| {
            const c: Graph.Index = @fromBackingInt(@intCast(i));
            if (session.graph.isImplicitCore(c)) try stack.append(arena, c);
        }
    }
    while (stack.pop()) |x| {
        if (out[x.int()]) continue;
        out[x.int()] = true;
        for (session.graph.dependencies(x)) |dep| if (!out[dep.int()]) try stack.append(arena, dep);
    }
    return out;
}

/// A hit of the module cache (kernel §7.1): read module `m`'s block
/// `bytes` in place of its walk. False when the bytes are no block that this
/// session can read; the module is then checked and walked. On true the
/// module's contracts, its channel and its reads are as its walk left them.
pub fn restore(ctx: *const Context, d: *Driver, m: Graph.Index, bytes: []const u8) Allocator.Error!bool {
    const gpa = d.gpa;
    const mi = m.int();
    if (mi >= ctx.state.shared.published.len or mi >= d.channels.len or mi >= d.hoist_reads.len or mi >= ctx.ins.birs.len) return false;
    var bc: BlockCtx = .{ .session = ctx.session, .ins = ctx.ins, .types = d.types };
    var loaded = Block.read(gpa, bytes, bc.remap()) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.BadBlock => return false,
    };
    // A walk that read whether the run enforces record demands, or whether
    // host JavaScript calls the module's exports, holds for a run of the
    // value it read alone (`Block.Module.records_read`, `library_read`).
    if ((loaded.records_read and loaded.records != ctx.session.enforce_records) or
        (loaded.library_read and loaded.library != libraryOf(ctx.session, m)))
    {
        loaded.deinit(gpa);
        return false;
    }
    // A block of a module that was not walked stands for a run where an
    // import of it reports an error, and for no other (`Block.Module.unwalked`):
    // where none does, the module is walked.
    if (loaded.unwalked and !d.dependencyErrors(m)) {
        loaded.deinit(gpa);
        return false;
    }
    if (!fitsBir(ctx.ins.birs, mi, &loaded)) {
        loaded.deinit(gpa);
        return false;
    }
    if (ctx.state.shared.published[mi]) |old| old.deinit(gpa);
    ctx.state.shared.published[mi] = loaded.published;
    d.channels[mi].deinit(gpa);
    d.channels[mi] = loaded.channel;
    gpa.free(d.hoist_reads[mi]);
    d.hoist_reads[mi] = loaded.reads;
    // What the walk tells the lowering of the module's record writes
    // (`walkModule`): whether each update is accepted, read off the channel
    // as the walk reads it, and the calls that write a record argument.
    if (mi < d.records_in_place.len) d.records_in_place[mi] = everyUpdateAccepted(ctx.ins.birs[mi], loaded.channel);
    if (mi < d.record_calls.len) {
        gpa.free(d.record_calls[mi]);
        d.record_calls[mi] = loaded.record_calls;
    } else gpa.free(loaded.record_calls);
    return true;
}

/// The modules `m` imports, by index (kernel §6.13, *A message a command
/// builds*, fact 4): each is checked before it.
fn depsOf(arena: Allocator, session: anytype, m: Graph.Index) Allocator.Error![]const u32 {
    const ds = session.graph.dependencies(m);
    const out = try arena.alloc(u32, ds.len);
    for (out, ds) |*o, d| o.* = d.int();
    return out;
}

/// Whether every `record_update` of `bir` is an update `table` lists as
/// accepted. A module with none: true, and nothing reads it there.
fn everyUpdateAccepted(bir: *const Bir, table: Hoists.Table) bool {
    for (bir.insts.items(.tag), 0..) |tag, i| {
        if (tag != .record_update) continue;
        const w = table.find(@intCast(i)) orelse return false;
        if (w.kind != .update) return false;
    }
    return true;
}

/// Per module of the build, whether a platform package holds it.
fn platformModules(arena: Allocator, session: anytype) Allocator.Error![]const bool {
    const n = session.graph.count();
    const out = try arena.alloc(bool, n);
    for (out, 0..) |*o, i| o.* = session.graph.modulePackage(@fromBackingInt(@intCast(i))) == .platform;
    return out;
}

/// The Driver's hook: in the worker that checked module `m`, after its type
/// check and before its interface is published.
pub fn checkModule(ctx: *const Context, d: *Driver, m: Graph.Index, tid: u32) Allocator.Error!void {
    const mi = m.int();
    const before = if (mi < d.per_module.len) d.per_module[mi].items.len else 0;
    try walkModule(ctx, d, m, tid);
    try keepBlock(ctx, d, m, before);
}

/// Module `m`'s block, from what its walk left (kernel §7.1), when the run
/// has a cache or a checked core to store it in. A safe build makes it in every run, reads it
/// back and compares: a block that is not what the walk made is a defect of
/// `Block.zig`, found here and not at an importer of a later build.
fn keepBlock(ctx: *const Context, d: *Driver, m: Graph.Index, before: usize) Allocator.Error!void {
    const session = ctx.session;
    const gpa = d.gpa;
    const mi = m.int();
    // A run that makes the checked core stores its blocks there
    // (`Session.packEntries`, kernel §7.1, *The checked core*).
    const stores = session.options.cache != null or session.options.pack_out != null;
    if (!stores and !std.debug.runtime_safety) return;
    if (mi >= ctx.state.blocks.len or mi >= d.per_module.len or mi >= d.channels.len or mi >= d.hoist_reads.len) return;
    // A module whose walk made a diagnostic is never stored: the check can
    // drop the diagnostic later (another module's type error, `Check.run`),
    // and an entry would then hide the line from each later build.
    if (d.per_module[mi].items.len != before) return;
    const module: Block.Module = .{
        .published = ctx.state.shared.published[mi],
        .channel = d.channels[mi],
        .reads = d.hoist_reads[mi],
        .record_calls = if (mi < d.record_calls.len) d.record_calls[mi] else &.{},
        .records_read = mi < d.records_read.len and d.records_read[mi],
        .records = session.enforce_records,
        .library_read = mi < d.library_read.len and d.library_read[mi],
        .library = libraryOf(session, m),
    };
    var bc: BlockCtx = .{ .session = session, .ins = ctx.ins, .types = d.types };
    const bytes = (try Block.write(gpa, module, bc.names())) orelse return;
    errdefer gpa.free(bytes);
    if (std.debug.runtime_safety) {
        var back = Block.read(gpa, bytes, bc.remap()) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.BadBlock => std.debug.panic("ownership: the block of module {s} does not read back", .{ctx.ins.names[mi]}),
        };
        defer back.deinit(gpa);
        if (!Block.same(module, &back)) std.debug.panic("ownership: the block of module {s} reads back as another", .{ctx.ins.names[mi]});
        if (!fitsBir(ctx.ins.birs, mi, &back)) std.debug.panic("ownership: the block of module {s} does not fit its BIR", .{ctx.ins.names[mi]});
    }
    if (stores) ctx.state.blocks[mi] = bytes else gpa.free(bytes);
}

/// Whether host JavaScript calls what module `m` exports (`Check.Options.library`).
fn libraryOf(session: *const Session, m: Graph.Index) bool {
    return session.options.library and session.graph.modulePackage(m) == .app;
}

/// The Driver's hook for a module that it does not walk because an import
/// of it, at some depth, reported an error (`Driver.check`, `tainted`), and
/// whose own check reported none: its block says so (`Block.Module.unwalked`),
/// so that a later run with the same key, whose import still reports the
/// error, reads the module as this run left it and checks it no more
/// (kernel §7.1, amended 2026-12-23). It publishes nothing and authorises no
/// write, as the module is in a cold run.
pub fn keepUnwalked(ctx: *const Context, d: *Driver, m: Graph.Index) Allocator.Error!void {
    const session = ctx.session;
    const gpa = d.gpa;
    const mi = m.int();
    const stores = session.options.cache != null or session.options.pack_out != null;
    if (!stores) return;
    if (mi >= ctx.state.blocks.len) return;
    var bc: BlockCtx = .{ .session = session, .ins = ctx.ins, .types = d.types };
    const bytes = (try Block.write(gpa, .{ .unwalked = true }, bc.names())) orelse return;
    if (ctx.state.blocks[mi]) |old| gpa.free(old);
    ctx.state.blocks[mi] = bytes;
}

fn walkModule(ctx: *const Context, d: *Driver, m: Graph.Index, tid: u32) Allocator.Error!void {
    const session = ctx.session;
    const gpa = d.gpa;
    const mi_u = m.int();
    // A module with no kept types is not walked (v2's hook had the same
    // test). It has no line, so the lowering channel has no accepted write
    // of it: a build edits none of its lists in place. It publishes no
    // contract, and an importer reads a callee with no contract as unknown
    // code: each argument escapes, the answer holds each argument, a function
    // handed as evidence is refused. Each of these refuses; none accepts.
    if (mi_u >= d.kept.len) return;
    const km = &d.kept[mi_u];
    const bir = ctx.ins.birs[mi_u];
    if (km.inst_type.len != bir.insts.len or km.local_type.len != bir.locals.len) {
        // Only a module whose check reported an error, or one of whose
        // dependencies did, has none, and the Driver runs this hook on no
        // such module (`Driver.check`, `tainted`): one that reaches here
        // unwalked would build with no write of it judged (`backend.md` §4,
        // *No writer call is unjudged*).
        if (std.debug.runtime_safety) std.debug.panic("ownership: module {s} checked with no error has no kept types, so its walk would be skipped", .{ctx.ins.names[mi_u]});
        return;
    }
    // The guard (kernel §7.1 rule 1): in a safe build, what the walk may read
    // of each other module is what its key holds.
    var guard_arena: std.heap.ArenaAllocator = .init(gpa);
    defer guard_arena.deinit();
    const guard: Surface.Guard = if (Surface.guarded) .{
        .own = mi_u,
        .reach = try reachOf(guard_arena.allocator(), session, m),
        .covers = ctx.state.covers,
        .names = ctx.ins.names,
    } else .{ .own = mi_u, .reach = &.{}, .covers = &.{}, .names = &.{} };
    const birs = Surface.Birs.of(ctx.ins.birs, &guard);
    const mi: Source.Input = .{
        .gpa = gpa,
        .module = mi_u,
        .bir = bir,
        .store = &km.store,
        .inst_type = km.inst_type,
        .local_type = km.local_type,
        .decl_scheme = km.decl_scheme,
        .types = d.types,
        .birs = birs,
        .provenance = session.resolution.provenance,
        .dispatch = if (mi_u < d.dispatch.len) &d.dispatch[mi_u] else null,
        .ranks = ctx.ins.ranks,
        .core = ctx.ins.core,
        .interner = &session.interner,
        .graph = &session.graph,
    };
    const token = session.profile.begin();
    defer session.profile.end(tid, token, .ownership_module, @backingInt(session.graph.moduleFile(m)), 0);
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var nc: NameCtx = .{ .session = session, .ins = ctx.ins, .types = d.types, .arena = arena };
    const kept = session.options.ownership_dump;
    const mk = session.graph.markup;
    const markup_type: ?Check.MarkupType = if (mk.type_module.unwrap()) |mm| if (mk.type_name.unwrap()) |mn| .{ .module = mm, .name = mn } else null else null;
    // The plans as the backend reads them (`js/SchemaGraph.zig`): this
    // module's is filled by its check, and each import's before it.
    const schema_graph: SchemaGraph = .{
        .graph = &session.graph,
        .plans = d.plans,
        .birs = ctx.ins.birs,
        .interfaces = session.resolution.interfaces,
        .provenance = session.resolution.provenance,
        .interner = &session.interner,
    };
    const lowered = try keptByLowering(arena, session, d, m, bir, &guard);
    // The key of a module that cannot reach the markup type's module names
    // no markup setting (kernel §7.1 rule 2, amended 2026-12-23): its walk
    // reads none, and its lowering keeps nothing of it.
    const markup_reached = m.int() >= session.keys.reads_markup.len or session.keys.reads_markup[m.int()];
    if (std.debug.runtime_safety and !markup_reached and (lowered.kept_lets.len != 0 or lowered.handlers_at_event.len != 0 or lowered.holes_once.len != 0))
        std.debug.panic("ownership: the lowering keeps a part of module {s}, whose cache key names no markup setting", .{session.interner.slice(session.graph.moduleName(m))});
    var walk_names = nc.names();
    if (Surface.guarded) walk_names.guard = &guard;
    const r = try Check.checkModule(gpa, arena, &mi, &ctx.state.shared, walk_names, .{
        .schema_graph = &schema_graph,
        .summaries = if (kept) |k| k.summaries else false,
        .markup_type = markup_type,
        .markup_reached = markup_reached,
        .kept_lets = lowered.kept_lets,
        .handlers_at_event = lowered.handlers_at_event,
        .holes_once = lowered.holes_once,
        .hands_own = handsOwn(session),
        .not_total_calls = if (lowered.holes_once.len != 0) try notTotalCalls(arena, session, d, m, bir) else &.{},
        .library = libraryOf(session, m),
        .rows = session.graph.modulePackage(m) != .app,
        .deps = try depsOf(arena, session, m),
        .platform = try platformModules(arena, session),
        .walk_budget = @min(session.options.walk_budget orelse Check.max_walk_steps, Check.max_walk_steps),
        .imported = session.graph.readsAsImported(m),
    });
    ctx.state.shared.published[mi_u] = r.published;

    const lines = try arena.alloc(Facts.Line, r.lines.len);
    var channel: Hoists.Builder = .{};
    // A run that does not enforce record demands (`Session.enforce_records`)
    // writes no record in place, so a refused record line stops nothing and
    // empties no channel: the module's list writes are judged on their own
    // (O4b, `backend.md` §4, amended 2026-12-23).
    const records = session.enforce_records;
    for (r.lines, lines) |l, *to| {
        to.* = .{
            .position = NameCtx.position(&nc, mi_u, l.token),
            .token = l.token,
            .op = l.op,
            .base = l.base,
            .refused = l.refused,
            .accepted = l.accepted,
            .cause = l.cause,
            .detail = l.detail,
        };
        // `List.update` has no words: its write is `focus`'s, inside core,
        // so the checker says it at the call (`callsite`). The lowering edits the call
        // as the writer it is (`backend.md` §4), so the channel names it as one.
        const dispatch: ?*const Dispatch = if (mi_u < d.dispatch.len) &d.dispatch[mi_u] else null;
        const kind = if (l.kind == .callsite and callsCoreWriter(session, birs, m, bir, dispatch, l.inst)) .writer else l.kind;
        if (l.refused and l.record and !records) continue;
        try channel.add(arena, l.inst, kind, l.refused, Hoists.reliesOnCallers(l.accepted));
    }
    // A writer of core named as a value (`apply Dict.insert d`, `w = idW
    // Dict.insert`): each run of it is judged where it runs (a call of it,
    // a call that hands it on, a closure that captured it), and a holder
    // that keeps or loses it refuses it (kernel §12 item 5). So where its
    // reference has no refused line, its line is accepted, and the channel
    // names it as a write: the lowering routes the value there.
    var report_lines: std.ArrayList(Facts.Line) = .empty;
    try report_lines.appendSlice(arena, lines);
    {
        const callee = try arena.alloc(bool, bir.insts.len);
        @memset(callee, false);
        for (0..bir.insts.len) |i| {
            const at: Bir.Inst.Index = @fromBackingInt(@intCast(i));
            if (bir.instTag(at) != .call) continue;
            const c = bir.instData(at).lhs;
            if (c < callee.len) callee[c] = true;
        }
        const main_tokens = bir.insts.items(.main_token);
        for (0..bir.insts.len) |i| {
            const writer = valueWriter(session, birs, m, bir, callee, @intCast(i)) orelse continue;
            const refused = for (r.lines) |l| {
                if (l.inst == i and l.refused) break true;
            } else false;
            if (refused) continue;
            try report_lines.append(arena, .{ .position = NameCtx.position(&nc, mi_u, main_tokens[i]), .token = main_tokens[i], .op = "value", .base = writer, .refused = false, .accepted = .call });
            try channel.add(arena, @intCast(i), .writer, false, false);
        }
    }
    var table = try channel.finish(arena, gpa, r.limits.len != 0);
    // Core and the platforms authorise their writes of `List`, `Dict` and
    // `Set` and no record update (`backend.md` §4, *Every platform edits in
    // place*, amended 2026-12-23, items 2 and 3; kernel §7): their writers
    // edit in place in every build, and a write of theirs that their channel
    // does not list copies its base at the call (`InPlaceWriter`). Their
    // record updates stay spreads.
    if (session.graph.modulePackage(m) != .app) {
        const writes: []Hoists.Write = @constCast(table.writes);
        var n: usize = 0;
        for (writes) |w| {
            if (!Hoists.isListWrite(w.kind)) continue;
            writes[n] = w;
            n += 1;
        }
        if (n == 0) {
            gpa.free(table.writes);
            table.writes = &.{};
        } else if (n != writes.len) {
            const left = try gpa.dupe(Hoists.Write, writes[0..n]);
            gpa.free(table.writes);
            table.writes = left;
        }
    }
    // The reads the lowering reads first (kernel §11, item 10), of every
    // module of the application, whatever it writes itself: each accepted
    // line's, before an update's stores or before a call whose callee writes
    // a record it was handed, and that callee may be another module's, whose
    // update is written in place where this module writes none (#2827); and
    // the field paths its closures captured, read where each is made (kernel
    // §6 rule 3, *A field path a closure captures*): a record that one
    // module's closure holds can be written in place by another's update.
    // Core and the platforms write no record in place.
    if (mi_u < d.hoist_reads.len) {
        gpa.free(d.hoist_reads[mi_u]);
        d.hoist_reads[mi_u] = &.{};
        if (session.graph.modulePackage(m) == .app) {
            var reads: std.ArrayList(Reads.Read) = .empty;
            for (r.lines) |l| if (!l.refused) try reads.appendSlice(arena, l.hoists);
            try reads.appendSlice(arena, r.eager);
            if (reads.items.len != 0) d.hoist_reads[mi_u] = try gpa.dupe(Reads.Read, reads.items);
        }
    }
    // Whether every record update of the module is one the checker accepted, so the
    // lowering writes each in place (`Lower.recordWrittenChecked`): what v1's
    // clean table said of a module (`ownership-checker.md` §31.10), from
    // the checker's own lines. A refused or limited module, core and the platforms
    // publish no write, so none of theirs is (`Lower.Input.records_clean`).
    if (mi_u < d.records_in_place.len) d.records_in_place[mi_u] = everyUpdateAccepted(bir, table);
    // Whether the verdict reads whether the run enforces record demands
    // (`Block.Module.records_read`; kernel §7.1 rule 2, amended 2026-12-23):
    // a refused record line, which stops a run that enforces them and stays
    // out of the channel of one that does not, or a limit that is an error
    // only where they are enforced. Nothing else of the walk reads it.
    if (mi_u < d.library_read.len) d.library_read[mi_u] = r.library_read;
    if (mi_u < d.records_read.len) d.records_read[mi_u] = (r.limits.len != 0 and r.writes_nothing != r.writes_no_list) or for (r.lines) |l| {
        if (l.refused and l.record) break true;
    } else false;
    // The calls whose callee writes a record argument in place, each accepted:
    // the lowering marks each as a store (`JsIr.Node.stores`), which the
    // release optimiser never drops (§31.10, *The optimiser barrier*). Of a
    // module whose channel publishes its writes.
    if (mi_u < d.record_calls.len) {
        gpa.free(d.record_calls[mi_u]);
        d.record_calls[mi_u] = &.{};
        const published = session.graph.modulePackage(m) == .app and r.limits.len == 0 and for (r.lines) |l| {
            if (l.refused) break false;
        } else true;
        if (published) {
            var calls: std.ArrayList(u32) = .empty;
            for (r.lines) |l| if (l.kind == .callsite and l.record) try calls.append(arena, l.inst);
            std.mem.sort(u32, calls.items, {}, std.sort.asc(u32));
            var n: usize = 0;
            for (calls.items) |c| {
                if (n != 0 and calls.items[n - 1] == c) continue;
                calls.items[n] = c;
                n += 1;
            }
            d.record_calls[mi_u] = try gpa.dupe(u32, calls.items[0..n]);
        }
    }
    if (mi_u < d.channels.len) d.channels[mi_u] = table else table.deinit(gpa);

    if (kept != null and mi_u < ctx.state.reports.len) {
        var others: std.ArrayList([]const u8) = .empty;
        try others.appendSlice(arena, r.summaries);
        for (r.false_words) |x| try others.append(arena, x.text);
        for (r.js_words) |x| try others.append(arena, x.text);
        // A limit of a module that writes nothing is no error (below): its
        // line says so.
        for (r.limits) |l| try others.append(arena, if (if (records) r.writes_nothing else r.writes_no_list) try std.fmt.allocPrint(arena, "{s}; the module can make no write demand that this build enforces, so the limit is no error", .{l.text}) else l.text);
        ctx.state.reports[mi_u] = try Report.Kept.of(gpa, .{ .module = mi_u, .lines = report_lines.items, .others = others.items, .limits = @intCast(r.limits.len) });
    }
    if (!session.enforce_ownership) return;
    // What stops a build (`backend.md` §4, *Every platform edits in place*,
    // amended 2026-12-23; kernel §7, amended the same day): a refused list
    // line, in every package, so core and the platforms are judged like the
    // program even while they authorise no write of their own; a refused
    // record line of the program's own modules, where record demands are
    // enforced (`records`); and in every package a refusal of evidence: a
    // function handed as evidence can be kept and run later on another
    // package's values (`Hosted.key` stores a key type's `compare`, which
    // `Hosted.compare` runs on the program's keys; kernel §6 rules 10 and 11).
    const app = session.graph.modulePackage(m) == .app;
    const dest = &d.per_module[mi_u];
    var stopping: std.ArrayList(Check.Line) = .empty;
    for (lines, r.lines) |l, rl| {
        if (!l.refused) continue;
        // A line refused because its walk gave up is no write of a list or
        // a record: the module's limit is the error (below), and stops the
        // build of the app.
        if (rl.cause == .limit and r.limits.len != 0) continue;
        // And a function that writes its parameter that a platform puts
        // where no rule follows it (`pub push = idL List.push`, kept at
        // its top level): a program runs it through the platform's value
        // with no line judging the run (kernel §12 item 5; the review of
        // research report 163). A top-level alias (`pub ins = Dict.insert`)
        // is not kept: every reader reads it as what it names
        // (`Mod.calleeOf`, `coreValueOf`), and each run is judged there.
        const kept_writer = !app and session.graph.modulePackage(m) != .core and std.mem.eql(u8, l.op, "value") and rl.cause == .call and !isAliasBody(bir, rl.inst);
        // A record's line stops only where record demands are enforced: a
        // run that does not enforce them copies every record it writes.
        // A top-level alias of a writer in core or a platform is no write:
        // each reader reads it as the writer it names, and judges each run
        // there (above).
        const alias = !app and std.mem.eql(u8, l.op, "value") and rl.cause == .call and isAliasBody(bir, rl.inst);
        const stops = rl.evidence or (if (rl.record) records and (app or kept_writer) else !alias);
        if (!stops) continue;
        try stopping.append(arena, rl);
    }
    // One message for each cause (`Refusal.sameCause`): a write refused at
    // one place for one reason is one diagnostic that names every part of
    // the value it changes, however many of its paths the walk judged.
    if (stopping.items.len != 0) {
        var sc: RefusalSrc = .{ .session = session, .file = session.graph.moduleFile(m), .bir = bir };
        const src: Refusal.Src = .{ .ctx = &sc, .span = RefusalSrc.span, .line = RefusalSrc.line, .extent = RefusalSrc.extent, .module = session.interner.slice(session.graph.moduleName(m)) };
        // Lines of one cause share a token: each line is compared with the
        // lines of its token alone, in the order of the lines.
        const n = stopping.items.len;
        const order = try arena.alloc(u32, n);
        for (order, 0..) |*o, k| o.* = @intCast(k);
        std.mem.sort(u32, order, stopping.items, struct {
            fn less(ls: []const Check.Line, x: u32, y: u32) bool {
                return ls[x].token < ls[y].token or (ls[x].token == ls[y].token and x < y);
            }
        }.less);
        const where = try arena.alloc(u32, n);
        for (order, 0..) |o, k| where[o] = @intCast(k);
        const taken = try arena.alloc(bool, n);
        @memset(taken, false);
        var group: std.ArrayList(Check.Line) = .empty;
        for (stopping.items, 0..) |*first, i| {
            if (taken[i]) continue;
            group.clearRetainingCapacity();
            // A line of this token before `i` in the order came first and
            // was taken, or is of another cause.
            var k = where[i];
            while (k < n and stopping.items[order[k]].token == first.token) : (k += 1) {
                const j = order[k];
                if (taken[j] or !Refusal.sameCause(first, &stopping.items[j])) continue;
                taken[j] = true;
                try group.append(arena, stopping.items[j]);
            }
            const text = try Refusal.message(arena, src, group.items);
            const message = try gpa.dupe(u8, text);
            errdefer gpa.free(message);
            try dest.append(gpa, .{ .ownership = true, .code = Refusal.codeOf(group.items), .module = m, .region = @fromBackingInt(0), .token = first.token, .message = message });
        }
    }
    // A worded declaration whose words claim less than its walk found
    // (kernel §6 rule 10, *A worded body is checked against its walk*, and
    // *What a worded body that reaches JavaScript does itself*): a
    // fact of the words, so every package's build stops on it.
    for (r.false_words) |x| {
        const message = try std.fmt.allocPrint(gpa, "{s}\n\nA worded declaration is checked against what the ownership checker finds in its body, apart from what its calls of JavaScript do, which their words say: a word may say more than the body does, never less. Correct the words.", .{x.text});
        try dest.append(gpa, .{ .ownership = true, .code = .false_ownership_word, .module = m, .region = @fromBackingInt(0), .token = x.token orelse 0, .message = message });
    }
    // A worded declaration outside core whose body reaches JavaScript
    // (kernel §6 rule 10, *A worded body of a platform does not reach
    // JavaScript*, amended 2026-12-25): a fact of the words, so every
    // package's build stops on it.
    for (r.js_words) |x| {
        const message = try std.fmt.allocPrint(gpa, "{s}\n\nOutside core, ownership words go on a `foreign` declaration, whose JavaScript they describe, or on a beni body that reaches no JavaScript, which the ownership checker compares with them whole. Write this declaration as a `foreign` with a sibling JavaScript function, or drop its words.", .{x.text});
        try dest.append(gpa, .{ .ownership = true, .code = .worded_body_calls_javascript, .module = m, .region = @fromBackingInt(0), .token = x.token orelse 0, .message = message });
    }
    // A walk's limit stops the build of every package's module (kernel §7,
    // amended 2026-12-23: a module of core or of a platform authorises its
    // accepted writes, and one whose walk reached a limit authorises none,
    // and the limit is the error). The module's own writes copy, but a call
    // it makes of another module's writer, which writes in place on its
    // callers' ground, was judged at no call.
    // A module that can make no write demand loses no judgment to its
    // limit: no error (kernel §8, amended 2026-12-23; #1640). Its importers
    // read it as unknown code, which refuses a write through it. A module
    // of core or of a platform writes records as spreads in every run.
    if (if (records and app) r.writes_nothing else r.writes_no_list) return;
    for (r.limits) |o| try dest.append(gpa, .{ .ownership = true, .code = .ownership_limit, .module = m, .region = @fromBackingInt(0), .token = o.token orelse 0, .message = try gpa.dupe(u8, o.text) });
}

/// What the build's markup lowering says it keeps of module `m`, and what it
/// reads where an event fires (kernel §6.12, §6.14, `boundary.md` §9.4.8):
/// the tree is built here as the emitter builds it, so the checker and the
/// lowering read one answer. A build with no lowering, or a module with no
/// markup, keeps no `let` and reads no handler at its event.
const Lowered = struct {
    /// The `let`s whose values the lowering keeps beyond the call of the
    /// function that made them (*What a lowering keeps*): of the `let`s that
    /// the compiler moves into a root (`MarkupTree.keptLets`), those it says
    /// it keeps (`Lowering.keeps_let`).
    kept_lets: []const u32 = &.{},
    /// The handlers it reads where their event fires (*A handler read at the
    /// event*, `MarkupTree.handlersAtEvent`, `Lowering.reads_handler_at_event`).
    handlers_at_event: []const u32 = &.{},
    /// The hole values it evaluates at most once in each evaluation of the
    /// function (*A hole evaluated once*, `MarkupTree.holesOnce`,
    /// `Lowering.evaluates_hole_once`).
    holes_once: []const u32 = &.{},
};

/// The call and method call instructions of module `m` that are not pure and total for
/// certain: a call of a declaration the checker did not prove total (this
/// module's `Dispatch.EffectDecl.total`, an import's `Interface.Scheme.total`),
/// a call of something else, and a list append; and every record update.
/// Ascending. A markup lowering
/// evaluates such a call once, where its value stands, never eagerly in an
/// arm not taken nor again at an event (`browser-inline.md` §8.2), so only
/// its writes are read with *A hole evaluated once* (kernel §6 rule 12).
fn notTotalCalls(arena: Allocator, session: *const Session, d: *const Driver, m: Graph.Index, bir: *const Bir) Allocator.Error![]const u32 {
    const mi = m.int();
    const dispatch: ?*const Dispatch = if (mi < d.dispatch.len) &d.dispatch[mi] else null;
    var out: std.ArrayList(u32) = .empty;
    for (0..bir.insts.len) |i| {
        const at: Bir.Inst.Index = @fromBackingInt(@intCast(i));
        // A dot-call or an operator's method call (`d.insert k v`,
        // `xs.push x`): the lowering's own answer (`Dispatch.methodCallTotal`),
        // so a writer by dot-call is read as the same call by name (#3386).
        if (bir.instTag(at) == .method_call) {
            const total = if (dispatch) |dt| Dispatch.methodCallTotal(dt, &session.graph, d.interfaces, &session.interner, bir, m, at) else false;
            if (!total) try out.append(arena, @intCast(i));
            continue;
        }
        // A record update, which the lowering never proves pure and total
        // (`Lower.instSafeMode` reads no `record_update`): it is evaluated
        // once, in the arm that asks for it, so where the record is written
        // in place its write is read with *A hole evaluated once* as a
        // writer's is (#3453).
        if (bir.instTag(at) == .record_update) {
            try out.append(arena, @intCast(i));
            continue;
        }
        if (bir.instTag(at) != .call) continue;
        const callee: Bir.Inst.Index = @fromBackingInt(@intCast(bir.instData(at).lhs));
        const c = bir.instData(callee);
        const total = switch (bir.instTag(callee)) {
            .top => if (dispatch) |dt| dt.effectDecl(c.lhs).total else false,
            .ext_value => blk: {
                if (c.lhs >= d.interfaces.len) break :blk false;
                const iface = &d.interfaces[c.lhs];
                if (c.rhs >= iface.values.len) break :blk false;
                const scheme = iface.values[c.rhs].scheme;
                break :blk scheme != .none and iface.schemes[@backingInt(scheme)].total;
            },
            else => false,
        };
        const append = if (dispatch) |dt| dt.isListAppend(at) or dt.isListAppend(callee) else false;
        if (!total or append) try out.append(arena, @intCast(i));
    }
    return out.items;
}

fn keptByLowering(arena: Allocator, session: *const Session, d: *const Driver, m: Graph.Index, bir: *const Bir, guard: *const Surface.Guard) Allocator.Error!Lowered {
    const mk = session.graph.markup;
    const name = mk.lowering.unwrap() orelse return .{};
    const lowering = for (markup_lowerings) |*l| {
        if (std.mem.eql(u8, l.name, session.interner.slice(name))) break l;
    } else return .{};
    // A lowering that does not group evaluates no `let` of its own, and is
    // read as keeping each handler (`Lowering.reads_handler_at_event`'s
    // default): no answer is asked of it.
    if (!lowering.groups) return .{};
    const mi = m.int();
    // The slots the compiler keeps for a lowering that asks for them
    // (`programViewLetSlots`, interface 1.49): a lowering written against
    // an older interface cannot (kernel §6.14, amended 2026-12-12).
    const slots: []const u32 = if (mi < d.dispatch.len and lowering.targets.major == 1 and lowering.targets.minor >= 49)
        try MarkupTree.viewLetSlots(arena, bir, &d.dispatch[mi], &session.interner)
    else
        &.{};
    // No shortcut by the dispatch table: a component's call has no row in
    // it, and a root made of one is a root all the same. The tree finds
    // the roots as the emitter does, from the `markup` instructions.
    if (mi >= d.dispatch.len) return .{ .kept_lets = slots };
    // A module with no `markup` instruction has no root, and the tree
    // `build` would make is none. Such a module need not import the
    // vocabulary module (`Graph`: a module that writes markup does), so its
    // walk can run while that module is checked on another worker, and its
    // interface must not be read here: a read of it raced the worker that
    // wrote it, and its lengths read as garbage (#3262).
    if (!bir.uses_markup) return .{ .kept_lets = slots };
    const vocabulary = mk.vocabulary orelse return .{ .kept_lets = slots };
    if (vocabulary.int() >= d.interfaces.len) return .{ .kept_lets = slots };
    // The vocabulary module's interface is read below, and only a module
    // that the walk's key holds is finished when the walk runs (kernel §7.1
    // rule 1).
    if (Surface.guarded) guard.module(vocabulary.int());
    const live = try arena.alloc(u32, bir.decls.len);
    for (live, 0..) |*x, i| x.* = @intCast(i);
    const built = try MarkupTree.build(arena, .{
        .bir = bir,
        .module = mi,
        .dispatch = &d.dispatch[mi],
        .vocabulary = &d.interfaces[vocabulary.int()],
        .interner = &session.interner,
        .live = live,
        .interfaces = d.interfaces,
        .debug_module = if (session.graph.lookup(.core, InternPool.WellKnown.Debug.symbol())) |x| x.int() else null,
        .parameterised_templates = lowering.parameterised_templates,
    }) orelse return .{ .kept_lets = slots };
    // What the lowering keeps is asked of the tree the emitter builds, with
    // the lowering's own reading of a markup `let` (`Lower`'s
    // `named_markup_lets`, `markup_value_lets`): the `let`s it moves into a
    // root, and their readers (`Tree.letReaders`), are those the lowering
    // decides its memo nodes from (kernel §6.14, amended 2026-12-12).
    const emitted = try MarkupTree.build(arena, .{
        .bir = bir,
        .module = mi,
        .dispatch = &d.dispatch[mi],
        .vocabulary = &d.interfaces[vocabulary.int()],
        .interner = &session.interner,
        .live = live,
        .interfaces = d.interfaces,
        .debug_module = if (session.graph.lookup(.core, InternPool.WellKnown.Debug.symbol())) |x| x.int() else null,
        .parameterised_templates = lowering.parameterised_templates,
        .named_markup_lets = lowering.no_markup_values != null,
        .markup_value_lets = lowering.markup_values,
    }) orelse return .{ .kept_lets = slots };
    return .{
        .kept_lets = try mergeSorted(arena, try MarkupTree.keptLets(arena, &emitted, bir, lowering), slots),
        .handlers_at_event = try MarkupTree.handlersAtEvent(arena, &built, lowering),
        .holes_once = try MarkupTree.holesOnce(arena, &built, lowering),
    };
}

/// The fields of a program's record that the build's markup lowering calls
/// only with arguments it makes for the call (`Lowering.hands_own`; kernel
/// §6 rule 13, *What the runtime hands*). A build with no lowering names none.
fn handsOwn(session: *const Session) []const []const u8 {
    const name = session.graph.markup.lowering.unwrap() orelse return &.{};
    for (markup_lowerings) |*l| {
        if (std.mem.eql(u8, l.name, session.interner.slice(name))) return l.hands_own;
    }
    return &.{};
}

/// The ascending union of two ascending lists.
fn mergeSorted(arena: Allocator, a: []const u32, b: []const u32) Allocator.Error![]const u32 {
    if (b.len == 0) return a;
    if (a.len == 0) return b;
    const out = try arena.alloc(u32, a.len + b.len);
    @memcpy(out[0..a.len], a);
    @memcpy(out[a.len..], b);
    std.mem.sort(u32, out, {}, std.sort.asc(u32));
    var n: usize = 0;
    for (out) |x| {
        if (n != 0 and out[n - 1] == x) continue;
        out[n] = x;
        n += 1;
    }
    return out[0..n];
}

const markup_lowerings = @import("markup_lowerings").all;

pub const DumpOptions = struct { totals_only: bool = false };

/// `dump --stage=ownership` over `targets`: the reports that the session's check kept.
pub fn dump(gpa: Allocator, session: *Session, targets: []const u32, w: *std.Io.Writer, options: DumpOptions) (Allocator.Error || std.Io.Writer.Error)!void {
    var ins = try inputs(gpa, session);
    defer ins.deinit(gpa);
    var reports: std.ArrayList(Report.Module) = .empty;
    defer reports.deinit(gpa);
    const state = session.ownership_context;
    for (targets) |m| {
        const kept: ?*Report.Kept = if (state) |s| (if (m < s.reports.len) s.reports[m] else null) else null;
        try reports.append(gpa, if (kept) |k| k.report else .{ .module = m, .checked = false });
    }
    try writeReport(w, reports.items, ins.names, options.totals_only);
}

/// The counts of one module's lines, or of all, as the checker v2's report counted them, with
/// the limits as pending demands.
const Counts = struct {
    accepted: [@typeInfo(Facts.Verdict.Accepted).@"enum".field_names.len]u32 = @splat(0),
    rejected: [@typeInfo(Facts.Cause).@"enum".field_names.len]u32 = @splat(0),
    pending: u32 = 0,

    fn merge(c: *Counts, o: Counts) void {
        for (&c.accepted, o.accepted) |*x, y| x.* += y;
        for (&c.rejected, o.rejected) |*x, y| x.* += y;
        c.pending += o.pending;
    }

    fn write(c: Counts, w: *std.Io.Writer, label: []const u8) std.Io.Writer.Error!void {
        var acc: u32 = 0;
        for (c.accepted) |x| acc += x;
        var rej: u32 = 0;
        for (c.rejected) |x| rej += x;
        const a = c.accepted;
        try w.print("{s} {d}: accepted {d} (fresh {d}, call {d}, param {d}, callback-param {d}, once {d}, entry {d}; assumed {d}), pending {d}, rejected {d}\n", .{
            label,                                                 acc + rej + c.pending,                       acc,
            a[@backingInt(Facts.Verdict.Accepted.fresh)],          a[@backingInt(Facts.Verdict.Accepted.call)], a[@backingInt(Facts.Verdict.Accepted.param)],
            a[@backingInt(Facts.Verdict.Accepted.callback_param)], a[@backingInt(Facts.Verdict.Accepted.once)], a[@backingInt(Facts.Verdict.Accepted.entry)],
            a[@backingInt(Facts.Verdict.Accepted.assumed)],        c.pending,                                   rej,
        });
    }
};

/// The report of `dump --stage=ownership`: the grammar of
/// the checker v2's report (`own2/Report.write`, deleted with v2), with one difference (kernel §8, *A limit in the
/// dump*). Each `limit` line of a module is one pending demand, in the
/// module's count and in the total: the walk that passed the limit judged
/// no write, and a build of the program stops on it. Before, the total said
/// `pending 0, rejected 0` beside `limits 1`, which reads as a program
/// that a build accepts (#2567).
fn writeReport(w: *std.Io.Writer, reports: []Report.Module, module_names: []const []const u8, totals_only: bool) std.Io.Writer.Error!void {
    var total: Counts = .{};
    var limits: u32 = 0;
    for (reports) |*r| {
        if (!totals_only) try w.print("module {s}", .{module_names[r.module]});
        if (!r.checked) {
            if (!totals_only) try w.writeAll(" (not checked)\n");
            continue;
        }
        if (!totals_only) try w.writeByte('\n');
        const sorted = @constCast(r.lines);
        std.mem.sort(Facts.Line, sorted, {}, struct {
            fn less(_: void, a: Facts.Line, b: Facts.Line) bool {
                return a.position.line < b.position.line or (a.position.line == b.position.line and a.position.col < b.position.col);
            }
        }.less);
        var counts: Counts = .{ .pending = r.limits };
        for (sorted) |l| {
            if (l.refused) counts.rejected[@backingInt(l.cause)] += 1 else counts.accepted[@backingInt(l.accepted)] += 1;
            if (!totals_only) try Report.writeLine(w, l);
        }
        if (!totals_only) {
            for (r.others) |text| try w.print("  {s}\n", .{text});
            try counts.write(w, "  demands");
        }
        total.merge(counts);
        limits += r.limits;
    }
    try total.write(w, "total");
    if (limits != 0) try w.print("limits {d}\n", .{limits});
    for (total.rejected, 0..) |n, i| {
        if (n == 0) continue;
        try w.print("cause {s} {d}\n", .{ Facts.causeText(@fromBackingInt(@intCast(i))), n });
    }
}
