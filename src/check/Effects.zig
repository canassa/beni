//! Effect inference: the two bits of transparent-effects-proposal.md §2,
//! carried as one point of the ladder `pure ⊏ debug ⊏ impure ⊏ suspends`
//! per class (§14 there is the contract; checker-v2.md §26 says where it
//! sits). `debug` is impure through core `Debug` alone (§15.1, amended
//! 2026-12-29): every reader but a `pure` demand reads it as `impure`
//! (`Level.rung`).
//!
//! **A class is a union-find class of the store.** Every function type is
//! one, and so is every application of a nominal type whose body holds a
//! function (§14.5); two that unify are one class, so nothing here touches
//! `unify` or the store's layout. The bits ride BESIDE unification: the
//! generator, the solver and instantiation only RECORD —
//!
//!   - `edges`: `callee ⊑ ambient` for each call (§14.3 rule 1), and the
//!     dependencies an imported summary gives a use;
//!   - `seeds`: a rung a class has for certain (a `foreign`'s, an imported
//!     summary's);
//!   - `joins` and `zips`: two classes that are one although unification
//!     never met them, variable by variable or position by position
//!     (rules 2, 4, 5 and §14.5);
//!   - `records`: which scheme variable each copied function type came from,
//!     for a reference to an own top-level declaration (rule 3), whose
//!     summary is not known until its body has been checked —
//!
//! and `run`, after P5, joins, orders the declarations by those references,
//! and solves each one's summary (§14.4) with the least fixpoint on the
//! ladder. A summary is what a use instantiates and what the interface
//! publishes (§14.6, `writeBlock`); `View` is what the dumps print (§14.7);
//! `EffectsSummary.zig` reads a summary off the graph. A top-level value
//! whose evaluation is not `pure` does not generalise its classes: they are
//! fixed, and `run` solves again with them (§14.3 rule 3, amended
//! 2026-11-06).
//!
//! Nothing here reports, and no emitted byte depends on it. The `sync` step
//! (§15 there) is the first reader: demands ride beside the rungs — a
//! `sync` or `pure` position records one on a class, a summary carries it
//! to every use (`Class.sync`, `Class.pure`) — and `Sync.zig` reports a
//! `sync` one that reached `suspends` and a `pure` one that reached
//! `impure` or `suspends`.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const InternPool = @import("../InternPool.zig");
const Interface = @import("../resolve/Interface.zig");
const TypeStore = @import("TypeStore.zig");
const Types = @import("Types.zig");
const Walk = @import("Walk.zig");
const Scc = @import("Scc.zig");
const Erasure = @import("Erasure.zig");
const EffectsSummary = @import("EffectsSummary.zig");

const Effects = @This();

pub const Var = TypeStore.Var;
pub const Rung = Bir.Rung;
pub const Symbol = InternPool.Symbol;
pub const Error = Allocator.Error;

/// The ladder the solve runs on: `EffectsLevel.zig`.
pub const Level = @import("EffectsLevel.zig").Level;

/// Reserved bare-dot edge, activated only if resolution chooses a method.
/// This is never a store variable and never reaches effect graph solving.
pub const deferred_callee: Var = @fromBackingInt(std.math.maxInt(u32));

pub const Pair = struct { a: Var, b: Var };
pub const Seed = struct { v: Var, rung: Level };
pub const realm_origin: u32 = std.math.maxInt(u32) - 1;
pub const RealmSeed = struct { v: Var, forbidden: u8 };

/// A copy of an own top-level declaration's scheme (§14.3 rule 3), or of a
/// generalised local `let` (rule 4): `pairs[start..][0..len]` are its
/// `(scheme variable, copy)` pairs, and `owner` the declaration whose body
/// the reference is in, or `no_owner` for a derived context's own frame.
pub const Record = struct { owner: u32, scheme: Var, start: u32, len: u32, site: u32 = none };
pub const no_owner = std.math.maxInt(u32);

/// Where a call edge came from, for the `sync` chain (§15.4): the call's
/// instruction, and the lambda or `let` definition whose body the call is
/// in (`none` for the declaration's own body). `none` throughout for an edge
/// no call wrote.
pub const Site = struct { call: u32 = none, ambient: u32 = none };

/// A reference `inst` that may read a thunk: own declaration `target`, or
/// `none` for an imported one; `ambient` and `ambient_site` as a call's.
pub const ThunkRead = struct { inst: u32, target: u32, ambient: Var, ambient_site: u32, live: bool = false, impure: bool = false };

/// Which boundary put a demand on its class (§15.2).
/// `.value` is a top-level value other than `main` (§15.2 item 7).
pub const DemandKind = enum(u8) { argument, handler, row, key, main, value, method, signature, extractor };

/// "This class must not suspend" (§15.1), recorded before the run: `v`
/// carries the class, `site` is the instruction it is attributed to.
/// `.argument`: where the class sits in the callee's arrow — its parameter
/// `param` and, inside that, the record field `field` (a `Symbol`), or the
/// `where` method `method` (a `Symbol`) — as far as a site of the summary
/// says, and `holder` when the class is a nominal application's rather
/// than a function type's. `.main`, `.value` and `.method`: the declaration, and for
/// a method the name of the type it is written for, in `field`. `.signature`: a
/// function type an ordinary declaration's signature marks `sync` (§15.2 item
/// 1, amended 2026-10-02), `site` its `type_fn` instruction, `decl` the
/// declaration. `.extractor`: the payload extractor a vocabulary event names
/// with `via`, beni or `foreign` (checker-v2.md §25.8, amended 2026-10-26): a
/// lowering calls it while the event is dispatched, outside any fiber, so its
/// class must be `sync`; `v` the extractor's scheme, `decl` the EVENT
/// declaration, where the refusal points (`sync_boundary`).
pub const Demand = struct {
    v: Var,
    kind: DemandKind,
    site: u32,
    decl: u32 = none,
    param: u32 = none,
    field: u32 = none,
    method: u32 = none,
    holder: bool = false,
    /// The mark is `pure`: the class must neither suspend nor be
    /// `effectful` (§15.1, amended 2026-12-29); `impure_callback`.
    pure: bool = false,
};

/// A demand on a node of the solved graph. One `applyRecord` makes names
/// the summary class it came from, `target`'s `class`, instead of a path.
pub const Source = struct { node: u32, demand: Demand, target: u32 = none, class: u32 = none };

/// The strongest demand on a node, or one it reaches (§15.3): none, `sync`,
/// or `pure`, which is `sync` and more.
pub const Demanded = enum(u8) { none, sync, pure };

/// An imported value a use read whose own class suspends: where the chain
/// of §15.4 ends.
/// `level`: what the value is by itself, `impure` or `suspends`: a
/// `pure` demand's chain ends at either, a `sync` one's at `suspends`.
pub const Terminal = struct { v: Var, site: u32, level: Level = .suspends };

pub const ForeignSync = struct { decl: u32, v: Var, pure: bool = false };

/// A lambda's or a `let` definition's own arrow, by its instruction: what
/// the lowering asks "is this function suspendable?" of (§16.2).
pub const Fn = struct { inst: u32, v: Var };

/// An imported value's or method's type as a use read it, by the use's
/// instruction: what the lowering asks "which body?" of (§16.2).
pub const Use = struct { site: u32, v: Var };

gpa: Allocator,
store: *TypeStore,
types: *const Types,
interner: *const InternPool.Global,
/// Includes reserved `deferred_callee` slots. Consumers must skip them
/// until a method decision supplies a real callee; record reads leave them inert.
edges: std.ArrayList(Pair) = .empty,
seeds: std.ArrayList(Seed) = .empty,
realm_seeds: std.ArrayList(RealmSeed) = .empty,
realm_edges: std.ArrayList(Pair) = .empty,
has_realm_edges: bool = false,
joins: std.ArrayList(Pair) = .empty,
zips: std.ArrayList(Pair) = .empty,
records: std.ArrayList(Record) = .empty,
pairs: std.ArrayList(Pair) = .empty,
/// Per edge of `edges`, the call it came from (§15.4).
sites: std.ArrayList(Site) = .empty,
/// The demands generation, instantiation and P2 recorded (§15.2).
demands: std.ArrayList(Demand) = .empty,
/// The function types this module's `foreign`s mark `sync`.
foreign_syncs: std.ArrayList(ForeignSync) = .empty,
erasures: std.ArrayList(Erasure.Item) = .empty,
/// The imported values a use read whose own class suspends.
terminals: std.ArrayList(Terminal) = .empty,
/// Every lambda's and `let` definition's own arrow (§16.2).
fns: std.ArrayList(Fn) = .empty,
/// Every imported value's and method's type at its use (§16.2).
uses: std.ArrayList(Use) = .empty,
/// Every `Js.maySuspend` call and its argument: a class the lowering
/// reads, whose answer is the call's value (`backend.md` §4).
probes: std.ArrayList(Fn) = .empty,
/// Every reference that may read a thunk (a top-level value that takes
/// evidence and is no function, `Convention`), with the class of the code
/// it is in, by instruction: its body runs at the read (§14.3 rule 1,
/// amended 2026-12-30). `live` once the solve found it takes evidence.
thunk_reads: std.ArrayList(ThunkRead) = .empty,
thunk_read_at: std.AutoHashMapUnmanaged(u32, u32) = .empty,
/// Every own declaration by its scheme's root, `(root, declaration)`
/// ascending, as the run found them.
scheme_decl: []const [2]u32 = &.{},
/// Per declaration: the evaluation class of a top-level value with no
/// parameters (§14.3 rule 1), made when its body is generated.
eval: []Var.Optional = &.{},
/// Per declaration: the store variables its annotation's two readings made,
/// the scheme's (read in P2) and the one the body is checked against. One
/// annotation read twice by one reader makes the same variables in the same
/// order, so the two are one class position by position (§14.3 rule 5)
/// without a walk of either, and the scheme's classes are the carrying
/// variables of its range.
readings: []Readings = &.{},
/// What `run` solved; empty before it.
solved: Solved = .{},
/// Proven declaration totality, after elaboration (effects §14.9).
total: []bool = &.{},
/// The effect block a use is applying, read once (`decode`): its classes,
/// its sites, and per class the index of its first site or `none`. Reused
/// from use to use. Read per class or per site instead — `class` and
/// `sites` walk the block from its start, and the first site of a class
/// is a search — a check of `abuse_wide_test`'s 65 535-entry row, a
/// declaration of a hundred `where` methods used 656 times, took 4 294
/// million instructions; read once per use, 3 195 (2026-10-02).
block_classes: std.ArrayList(Interface.EffectBlock.Class) = .empty,
block_sites: std.ArrayList(Interface.EffectBlock.Site) = .empty,
block_first: std.ArrayList(u32) = .empty,
/// Per site of that block, the index of the next site of its class, or
/// `none`: each class's sites in order, for a walk of a class's deps.
block_next: std.ArrayList(u32) = .empty,

pub const Readings = struct {
    scheme_start: u32 = none,
    scheme_end: u32 = none,
    check_start: u32 = none,
    check_end: u32 = none,
};

pub fn init(gpa: Allocator, store: *TypeStore, types: *const Types, interner: *const InternPool.Global, decls: usize) Error!Effects {
    const eval = try gpa.alloc(Var.Optional, decls);
    errdefer gpa.free(eval);
    @memset(eval, .none);
    const readings = try gpa.alloc(Readings, decls);
    @memset(readings, .{});
    return .{ .gpa = gpa, .store = store, .types = types, .interner = interner, .eval = eval, .readings = readings };
}

/// The variables `[start, end)` P2 made reading `decl`'s annotation and its
/// `where` clause into the scheme.
pub fn schemeReading(e: *Effects, decl: u32, start: u32, end: u32) void {
    if (decl >= e.readings.len) return;
    e.readings[decl].scheme_start = start;
    e.readings[decl].scheme_end = end;
}

/// The variables `[start, end)` of the reading `decl`'s body is checked
/// against, made the same way, whose root is `check`, beside the scheme
/// `scheme`. Two readings of one length are paired by position; any other
/// pair (never seen: it would be a reader that read one text two ways) is
/// zipped by structure.
pub fn checkReading(e: *Effects, decl: u32, start: u32, end: u32, scheme: Var, check: Var) Error!void {
    if (decl < e.readings.len) {
        const rd = &e.readings[decl];
        if (rd.scheme_start != none and rd.scheme_end - rd.scheme_start == end - start) {
            rd.check_start = start;
            rd.check_end = end;
            return;
        }
    }
    try e.zip(scheme, check);
}

pub fn deinit(e: *Effects) void {
    const gpa = e.gpa;
    e.edges.deinit(gpa);
    e.seeds.deinit(gpa);
    e.realm_seeds.deinit(gpa);
    e.realm_edges.deinit(gpa);
    e.joins.deinit(gpa);
    e.zips.deinit(gpa);
    e.records.deinit(gpa);
    e.pairs.deinit(gpa);
    e.sites.deinit(gpa);
    e.demands.deinit(gpa);
    e.foreign_syncs.deinit(gpa);
    e.erasures.deinit(gpa);
    e.terminals.deinit(gpa);
    e.fns.deinit(gpa);
    e.uses.deinit(gpa);
    e.probes.deinit(gpa);
    e.thunk_reads.deinit(gpa);
    e.thunk_read_at.deinit(gpa);
    gpa.free(e.scheme_decl);
    gpa.free(e.eval);
    gpa.free(e.total);
    gpa.free(e.readings);
    e.solved.deinit(gpa);
    e.block_classes.deinit(gpa);
    e.block_sites.deinit(gpa);
    e.block_first.deinit(gpa);
    e.block_next.deinit(gpa);
    e.* = undefined;
}

/// §14.3 rule 1: a call of `callee` from a body whose class is `ambient`,
/// written at `site` (§15.4). Only appends; never dereferences the callee,
/// which may be the reserved `deferred_callee` sentinel.
pub fn call(e: *Effects, callee: Var, ambient: Var, site: Site) Error!void {
    try e.edges.append(e.gpa, .{ .a = callee, .b = ambient });
    try e.sites.append(e.gpa, site);
}

/// A reference `inst`, of own declaration `target` (`none` for an
/// imported one), that may read a thunk, from a body whose class is
/// `ambient` (§14.3 rule 1, amended 2026-12-30). The solve says whether it
/// does (`thunkReadAt`).
pub fn thunkRead(e: *Effects, inst: u32, target: u32, ambient: Var, ambient_site: u32, impure: bool) Error!void {
    try e.thunk_read_at.put(e.gpa, inst, @intCast(e.thunk_reads.items.len));
    try e.thunk_reads.append(e.gpa, .{ .inst = inst, .target = target, .ambient = ambient, .ambient_site = ambient_site, .impure = impure });
}

/// Whether top-level value `decl`'s evaluation class is above `pure`, as
/// the last solve left it: published, so a read of an imported thunk knows
/// whether its own body runs impure code (§14.3 rule 1, amended 2026-12-30).
pub fn evalImpure(e: *Effects, decl: u32) bool {
    if (decl >= e.eval.len) return false;
    const v = e.eval[decl].unwrap() orelse return false;
    const node = e.nodeOf(v) orelse return false;
    return e.solved.level.items[node] != .pure;
}

/// The reference at `inst` that may read a thunk, if one was recorded.
pub fn thunkReadAt(e: *Effects, inst: u32) ?*ThunkRead {
    const i = e.thunk_read_at.get(inst) orelse return null;
    return &e.thunk_reads.items[i];
}

/// §15.2: a boundary's demand on the class `d.v` carries.
pub fn demand(e: *Effects, d: Demand) Error!void {
    try e.demands.append(e.gpa, d);
}

/// §15.2 item 1: `v`, a function type P2 built for `foreign` `decl`'s
/// annotation, is marked `sync`.
pub fn foreignSync(e: *Effects, decl: u32, v: Var, pure: bool) Error!void {
    try e.foreign_syncs.append(e.gpa, .{ .decl = decl, .v = v, .pure = pure });
}

/// A lambda's or `let` definition's own arrow `v`, made by `inst` (§16.2).
pub fn function(e: *Effects, inst: u32, v: Var) Error!void {
    try e.fns.append(e.gpa, .{ .inst = inst, .v = v });
}

/// A `Js.maySuspend` call at `inst`, of an argument of type `v`.
pub fn probe(e: *Effects, inst: u32, v: Var) Error!void {
    try e.probes.append(e.gpa, .{ .inst = inst, .v = v });
}

pub fn join(e: *Effects, a: Var, b: Var) Error!void {
    try e.joins.append(e.gpa, .{ .a = a, .b = b });
}

/// Two readings of one type, whose classes are one position by position
/// (§14.3 rules 2 and 5).
pub fn zip(e: *Effects, a: Var, b: Var) Error!void {
    try e.zips.append(e.gpa, .{ .a = a, .b = b });
}

pub fn seed(e: *Effects, v: Var, rung: Level) Error!void {
    if (rung == .pure) return;
    try e.seeds.append(e.gpa, .{ .v = v, .rung = rung });
}

/// The evaluation class of top-level value `decl`: a variable nothing
/// unifies, at rank `generalized` and in no pool, so no boundary sees it.
pub fn evalNode(e: *Effects, decl: u32) Error!Var {
    const v = try e.store.fresh(.{ .flex = .{} }, TypeStore.generalized);
    if (decl < e.eval.len) e.eval[decl] = v.toOptional();
    return v;
}

/// Whether root `r` carries a class: a function type, or an application of
/// a nominal type whose body holds a function (§14.5). Any other
/// application's class is one nothing can ever join, so it is not recorded.
pub fn carries(e: *const Effects, r: Var) bool {
    return carriesContent(e.types, e.store.content(r));
}

/// `carries`, by content: also what the sharing pass (`Generalize.share`)
/// leaves unshared, since a class is keyed by its node.
pub fn carriesContent(types: *const Types, content: TypeStore.Content) bool {
    return switch (content) {
        .structure => |s| switch (s) {
            .func => true,
            .app => |a| a.type != .none and types.entry(a.type).has_function,
            else => false,
        },
        else => false,
    };
}

/// A copy just made by `Instantiate.copy`: `copied` are the generalised
/// roots it copied, each with its copy in the store's `copy` memo; `site`
/// the use it is for (§15.3).
pub fn recordCopy(e: *Effects, owner: u32, scheme: Var, copied: []const Var, site: u32) Error!void {
    const start: u32 = @intCast(e.pairs.items.len);
    for (copied) |r| {
        if (!e.realmCarrier(r)) continue;
        const c = e.store.copy(r).unwrap() orelse continue;
        try e.pairs.append(e.gpa, .{ .a = r, .b = c });
    }
    const len: u32 = @intCast(e.pairs.items.len - start);
    if (len == 0) return;
    try e.records.append(e.gpa, .{ .owner = owner, .scheme = e.store.find(scheme), .start = start, .len = len, .site = site });
}

/// §14.5: a constructor's type just built for a use, `result` the type it
/// constructs and `args` its fields. Every function type and every nominal
/// application written in the fields is joined with `result`'s class. The
/// fields' type parameters are still fresh variables here, so the walk
/// stops at the declaration's own text.
pub fn constructor(e: *Effects, result: Var, args: []const Var) Error!void {
    const store = e.store;
    const r = store.find(result);
    switch (store.content(r)) {
        .structure => |s| switch (s) {
            .app => if (!e.carries(r)) return,
            else => return,
        },
        else => return,
    }
    // An epoch colour of its own (`TypeStore.nextMark`): it runs where
    // `Instantiate.reference` builds a type, inside no other walk.
    var stack: std.ArrayList(Var) = .empty;
    defer stack.deinit(e.gpa);
    const mark = store.nextMark();
    store.setMark(r, mark);
    try stack.appendSlice(e.gpa, args);
    while (stack.pop()) |next| {
        const n = store.find(next);
        if (store.mark(n) == mark) continue;
        store.setMark(n, mark);
        if (e.carries(n)) try e.join(r, n);
        var k: u32 = 0;
        while (Walk.stepped(store, n, k)) |c| : (k += 1) try stack.append(e.gpa, c.v);
    }
}

/// An imported value's scheme just read at a use (`Instantiate.imported`):
/// its effect block applied to the variables the read made — `body` and
/// the `quantified` variables whose constraints carry its `where` types —
/// so the use gets the declaration's summary (§14.3 rule 3, §14.6).
/// `debug_module`: the value is one core's `Debug` exports, whose
/// impurity is `debug` (§15.1, amended 2026-12-29).
pub fn applyImported(e: *Effects, iface: *const Interface, scheme: Interface.Scheme, body: Var, quantified: []const Var, site_inst: u32, debug_module: bool) Error!void {
    const block = iface.effectBlock(scheme) orelse return;
    // A declaration with a second body: which one this use takes is read off
    // the type it was read at, once everything is solved (§16.2).
    if (block.twin()) {
        try e.uses.append(e.gpa, .{ .site = site_inst, .v = body });
        // And the `where` types, while the quantifiers still carry them: the
        // evidence a use passes is read at the same site (§16.2).
        for (quantified) |q| {
            const set = Walk.constraints(e.store.flagsOf(e.store.find(q)));
            for (0..set.count(e.store)) |i| try e.uses.append(e.gpa, .{ .site = site_inst, .v = set.at(e.store, @intCast(i)).fn_var });
        }
    }
    const count = block.classCount();
    if (count == 0) return;
    try e.decode(block);
    // A handful of classes, the common case, on the stack.
    var small: [8]Var.Optional = undefined;
    const reps = if (count <= small.len) small[0..count] else try e.gpa.alloc(Var.Optional, count);
    defer if (count > small.len) e.gpa.free(reps);
    @memset(reps, .none);
    for (e.block_sites.items) |site| {
        const v = e.follow(iface, site, body, quantified) orelse continue;
        if (reps[site.class].unwrap()) |rep| {
            try e.join(rep, v);
        } else reps[site.class] = v.toOptional();
    }
    for (0..count) |c| {
        const rep = reps[c].unwrap() orelse continue;
        const class = e.block_classes.items[c];
        const rung = Level.ofWord(class.rung, class.effectful, debug_module);
        try e.seed(rep, rung);
        if (class.realms != 0) try e.realm_seeds.append(e.gpa, .{ .v = rep, .forbidden = class.realms });
        if (class.erased != 0) try e.erasures.append(e.gpa, .{ .v = rep, .bits = class.erased });
        // Where a `sync` chain ends (§15.4): this use suspends by itself;
        // or a `pure` one's: it is impure by itself, through more than `Debug`.
        if (rung.effectful()) try e.terminals.append(e.gpa, .{ .v = rep, .site = site_inst, .level = rung });
        for (class.deps) |d| {
            const from = reps[d & ~Interface.EffectBlock.realm_only].unwrap() orelse continue;
            if (d & Interface.EffectBlock.realm_only != 0) {
                try e.realm_edges.append(e.gpa, .{ .a = from, .b = rep });
            } else try e.uncalled(from, rep);
        }
        // §15.3: the use's copy of a `sync` class must not suspend, and of a
        // `pure` one must not be effectful either.
        if (class.sync or class.pure) {
            var d = e.importedDemand(iface, scheme, e.firstSite(@intCast(c)), rep, site_inst);
            d.pure = class.pure;
            try e.demand(d);
        }
    }
}

/// An edge no call wrote: a summary's dependency, applied at a use.
fn uncalled(e: *Effects, a: Var, b: Var) Error!void {
    try e.edges.append(e.gpa, .{ .a = a, .b = b });
    try e.sites.append(e.gpa, .{});
}

/// Read `block` into `block_classes`, `block_sites`, `block_first` and
/// `block_next`: one pass over its words, for a use that asks of every
/// class or every site.
fn decode(e: *Effects, block: Interface.EffectBlock) Error!void {
    const gpa = e.gpa;
    e.block_classes.clearRetainingCapacity();
    e.block_sites.clearRetainingCapacity();
    e.block_first.clearRetainingCapacity();
    e.block_next.clearRetainingCapacity();
    var classes = block.classIter();
    while (classes.next()) |class| try e.block_classes.append(gpa, class);
    try e.block_first.appendNTimes(gpa, none, e.block_classes.items.len);
    // Each class's sites as a chain in site order: `last` is the chain's
    // end so far, reusing `block_next`'s slot of it.
    const last = try e.gpa.alloc(u32, e.block_classes.items.len);
    defer e.gpa.free(last);
    var sites = block.sites();
    while (sites.next()) |site| {
        const at: u32 = @intCast(e.block_sites.items.len);
        try e.block_sites.append(gpa, site);
        try e.block_next.append(gpa, none);
        if (site.class >= e.block_first.items.len) continue;
        if (e.block_first.items[site.class] == none) {
            e.block_first.items[site.class] = at;
        } else e.block_next.items[last[site.class]] = at;
        last[site.class] = at;
    }
}

/// Class `c`'s first site in the block `decode` read, or null.
fn firstSite(e: *const Effects, c: u32) ?Interface.EffectBlock.Site {
    if (c >= e.block_first.items.len) return null;
    const at = e.block_first.items[c];
    return if (at == none) null else e.block_sites.items[at];
}

/// The demand a use of an imported value puts on `rep`, its copy of a
/// class whose first site is `site`: where the class sits (§15.4 needs the
/// parameter to point at, and the field or `where` method to name).
fn importedDemand(e: *const Effects, iface: *const Interface, scheme: Interface.Scheme, site: ?Interface.EffectBlock.Site, rep: Var, site_inst: u32) Demand {
    var d: Demand = .{ .v = rep, .kind = .argument, .site = site_inst, .holder = e.isHolder(rep) };
    const first = site orelse return d;
    if (first.root != 0) {
        // A `where` type: which quantifier's, and which of its constraints.
        var left = first.root - 1;
        for (0..scheme.quantified_count) |q| {
            const quantifier = iface.quantified(scheme, @intCast(q));
            if (left < quantifier.constraints_len) {
                d.method = @backingInt(iface.symbol(iface.quantifiedConstraint(quantifier, left).name));
                break;
            }
            left -= quantifier.constraints_len;
        }
        return d;
    }
    var seen: u32 = 0;
    for (first.steps) |word| {
        const kind = std.enums.fromInt(Walk.StepKind, Interface.EffectBlock.stepKind(word)) orelse return d;
        const index = Interface.EffectBlock.stepIndex(word);
        if (kind == .expansion) continue;
        if (seen == 0) {
            if (kind != .param) return d;
            d.param = index;
        } else {
            if (kind == .field and index < iface.symbols.len) d.field = @backingInt(iface.symbol(@fromBackingInt(@intCast(index))));
            return d;
        }
        seen += 1;
    }
    return d;
}

/// Whether `v`'s class is a nominal application's: a value that holds a
/// function, rather than a function (§15.4's wording).
pub fn isHolder(e: *const Effects, v: Var) bool {
    const r, _ = e.store.resolved(v);
    return switch (e.store.content(r)) {
        .structure => |s| s == .app,
        else => false,
    };
}

/// The variable a site's path reaches from the read's roots, or null for a
/// path this type does not have (a record from disk that lies).
pub fn follow(e: *Effects, iface: *const Interface, site: Interface.EffectBlock.Site, body: Var, quantified: []const Var) ?Var {
    const store = e.store;
    var at: Var = if (site.root == 0) body else whereType(store, quantified, site.root - 1) orelse return null;
    for (site.steps) |word| {
        const kind = std.enums.fromInt(Walk.StepKind, Interface.EffectBlock.stepKind(word)) orelse return null;
        var index = Interface.EffectBlock.stepIndex(word);
        if (kind == .field) {
            if (index >= iface.symbols.len) return null;
            index = @backingInt(iface.symbol(@fromBackingInt(@intCast(index))));
        }
        at = Walk.follow(store, store.find(at), kind, index) orelse return null;
    }
    return at;
}

/// The `k`th `where` type of a scheme whose quantifiers are `quantified`:
/// quantifiers in order, each one's constraints in the order the record
/// wrote them (§14.6).
fn whereType(store: *TypeStore, quantified: []const Var, k: u32) ?Var {
    var left = k;
    for (quantified) |q| {
        const set = Walk.constraints(store.flagsOf(store.find(q)));
        const n = set.count(store);
        if (left < n) return set.at(store, left).fn_var;
        left -= n;
    }
    return null;
}

/// An imported method answered on the plain-method fast path
/// (`Instances.plainImported`), which reads no scheme: its summary applied
/// by position. `method_type` is the wanted's own; `subs[q]` is quantifier
/// `q`'s sub-wanted's method type, or none.
pub fn applyPlain(e: *Effects, iface: *const Interface, scheme: Interface.Scheme, method_type: Var, subs: []const Var.Optional, site_inst: u32) Error!void {
    const block = iface.effectBlock(scheme) orelse return;
    if (block.twin()) try e.uses.append(e.gpa, .{ .site = site_inst, .v = method_type });
    try e.decode(block);
    // The method's own arrow is the site at the body's root with no step.
    var own: ?u32 = null;
    for (e.block_sites.items) |site| {
        if (site.root == 0 and site.steps.len == 0) own = site.class;
    }
    // A `where` type's own arrow that must not suspend (§15.3): the sub-wanted
    // that answers it is demanded, whether or not the method depends on it.
    for (e.block_sites.items) |site| {
        if (site.root == 0 or site.steps.len != 0 or site.class >= e.block_classes.items.len or !(e.block_classes.items[site.class].sync or e.block_classes.items[site.class].pure)) continue;
        const q = whereQuantifier(iface, scheme, site.root - 1) orelse continue;
        if (q >= subs.len) continue;
        const sub = subs[q].unwrap() orelse continue;
        var d = e.importedDemand(iface, scheme, e.firstSite(site.class), sub, site_inst);
        d.v = sub;
        d.pure = e.block_classes.items[site.class].pure;
        try e.demand(d);
    }
    const c = own orelse return;
    if (c >= e.block_classes.items.len) return;
    const class = e.block_classes.items[c];
    const rung = Level.ofWord(class.rung, class.effectful, false);
    try e.seed(method_type, rung);
    if (class.realms != 0) try e.realm_seeds.append(e.gpa, .{ .v = method_type, .forbidden = class.realms });
    if (rung.effectful()) try e.terminals.append(e.gpa, .{ .v = method_type, .site = site_inst, .level = rung });
    for (class.deps) |d| {
        const dependency = d & ~Interface.EffectBlock.realm_only;
        var at = if (dependency < e.block_first.items.len) e.block_first.items[dependency] else none;
        while (at != none) : (at = e.block_next.items[at]) {
            const site = e.block_sites.items[at];
            if (site.root == 0 or site.steps.len != 0) continue;
            // A `where` type's own arrow: which quantifier's?
            const q = whereQuantifier(iface, scheme, site.root - 1) orelse continue;
            if (q >= subs.len) continue;
            const sub = subs[q].unwrap() orelse continue;
            if (d & Interface.EffectBlock.realm_only != 0) {
                try e.realm_edges.append(e.gpa, .{ .a = sub, .b = method_type });
            } else try e.uncalled(sub, method_type);
        }
    }
}

fn whereQuantifier(iface: *const Interface, scheme: Interface.Scheme, k: u32) ?u32 {
    var left = k;
    for (0..scheme.quantified_count) |q| {
        const n = iface.quantified(scheme, @intCast(q)).constraints_len;
        if (left < n) return @intCast(q);
        left -= n;
    }
    return null;
}

/// A declaration's summary: `classes[start..][0..len]`.
pub const Summary = struct { start: u32 = 0, len: u32 = 0 };

/// One class of a summary: its node, its rung and the classes of the same
/// summary it depends on, `deps[deps_start..][0..deps_len]` (indices into
/// the summary, ascending).
/// `sync`: a use must not let its copy suspend (§15.3).
/// `sensitive`: the declaration's body reads the class, so the declaration has
/// a second, suspendable body (§16.2; `EffectPlan`).
/// `outs[outs_start..][0..outs_len]`: the fixed classes (`Solved.fixed`)
/// the class reaches, which a use's copy flows into (§14.3 rule 3, amended
/// 2026-11-06). Empty in a module with no fixed class.
pub const Class = struct { node: u32, rung: Level, realms: u8 = 0, deps_start: u32 = 0, deps_len: u32 = 0, outs_start: u32 = 0, outs_len: u32 = 0, sync: bool = false, pure: bool = false, sensitive: bool = false, erased: u2 = 0 };

/// What `run` leaves: the graph, every node's rung, and the summaries.
///
/// **A node is a type root the effect graph met**, numbered in the order
/// `run` met it: most of a store's variables are never a callee, a scheme's
/// function type or a copy of one, so the graph's columns are as long as
/// the classes it has, and only `slot` is as long as the store.
pub const Solved = struct {
    /// Store variables at the time of the run; a later one has no class.
    n: u32 = 0,
    /// Per store variable: its node + 1, or 0 for one the graph never met.
    slot: []u32 = &.{},
    uf: std.ArrayList(u32) = .empty,
    level: std.ArrayList(Level) = .empty,
    realms: std.ArrayList(u8) = .empty,
    erased: std.ArrayList(u2) = .empty,
    head: std.ArrayList(u32) = .empty,
    next: std.ArrayList(u32) = .empty,
    to: std.ArrayList(u32) = .empty,
    /// Per edge: its index in `Effects.sites`, or `none` for one no call
    /// wrote (§15.4's chain reads the call).
    origin: std.ArrayList(u32) = .empty,
    /// Per node: the strongest demand on it (§15.2).
    demanded: std.ArrayList(Demanded) = .empty,
    /// The demands, on nodes, in the order they were met.
    sources: std.ArrayList(Source) = .empty,
    summaries: []Summary = &.{},
    /// The declarations in the order `run` solved them, dependencies first,
    /// and where each component starts: what `EffectPlan` walks in.
    order: []u32 = &.{},
    order_starts: []u32 = &.{},
    classes: std.ArrayList(Class) = .empty,
    deps: std.ArrayList(u32) = .empty,
    /// Per node: a **fixed** class (§14.3 rule 3, amended 2026-11-06), a
    /// class of a top-level value whose evaluation is not `pure`, or one
    /// with it. Every copy of it is the class itself, and it is never
    /// sensitive (§16.2). Meaningful at a root; `any_fixed` says whether
    /// any node is. Empty until `fixClasses` runs, and as long as the nodes
    /// were then: a node made later is no fixed class, since no class is
    /// joined after step 1 of the solve.
    fixed: std.ArrayList(bool) = .empty,
    any_fixed: bool = false,
    /// Whether any demand is a `pure` one: if not, a walk for demands stops
    /// at the first (`EffectsSummary.reachesDemand`).
    any_pure: bool = false,
    /// The fixed nodes the summaries' classes reach (`Class.outs_start`).
    outs: std.ArrayList(u32) = .empty,
    /// `dependencies`' bits per node, live while `stamp` is `epoch`.
    mask: std.ArrayList(u64) = .empty,
    stamp: std.ArrayList(u32) = .empty,
    epoch: u32 = 0,
    /// `schemeNodes`' stack, kept across declarations.
    walk: std.ArrayList(Var) = .empty,
    /// `summarise`'s list of one scheme's nodes, kept across declarations.
    scheme_nodes: std.ArrayList(u32) = .empty,

    fn deinit(s: *Solved, gpa: Allocator) void {
        s.walk.deinit(gpa);
        s.scheme_nodes.deinit(gpa);
        gpa.free(s.slot);
        s.uf.deinit(gpa);
        s.level.deinit(gpa);
        s.realms.deinit(gpa);
        s.erased.deinit(gpa);
        s.head.deinit(gpa);
        s.mask.deinit(gpa);
        s.stamp.deinit(gpa);
        s.next.deinit(gpa);
        s.to.deinit(gpa);
        s.origin.deinit(gpa);
        s.demanded.deinit(gpa);
        s.sources.deinit(gpa);
        gpa.free(s.summaries);
        gpa.free(s.order);
        gpa.free(s.order_starts);
        s.classes.deinit(gpa);
        s.deps.deinit(gpa);
        s.fixed.deinit(gpa);
        s.outs.deinit(gpa);
    }

    /// Whether node `x`, a root, is a fixed class (§14.3 rule 3, amended
    /// 2026-11-06).
    pub fn isFixed(s: *const Solved, x: u32) bool {
        return x < s.fixed.items.len and s.fixed.items[x];
    }

    pub fn outsOf(s: *const Solved, c: Class) []const u32 {
        return s.outs.items[c.outs_start..][0..c.outs_len];
    }

    /// How many nodes the graph has.
    pub fn nodes(s: *const Solved) u32 {
        return @intCast(s.uf.items.len);
    }

    /// Root `r`'s node, made the first time the graph meets it.
    fn nodeAt(s: *Solved, gpa: Allocator, r: Var) Error!u32 {
        const at = &s.slot[r.int()];
        if (at.* != 0) return at.* - 1;
        const id: u32 = @intCast(s.uf.items.len);
        try s.uf.append(gpa, id);
        try s.level.append(gpa, .pure);
        if (s.realms.items.len != 0) try s.realms.append(gpa, 0);
        if (s.erased.items.len != 0) try s.erased.append(gpa, 0);
        try s.head.append(gpa, none);
        try s.mask.append(gpa, 0);
        try s.stamp.append(gpa, 0);
        try s.demanded.append(gpa, .none);
        at.* = id + 1;
        return id;
    }

    /// Root `r`'s node, or null when the graph never met it.
    pub fn nodeIfAny(s: *const Solved, r: Var) ?u32 {
        if (r.int() >= s.n or s.slot[r.int()] == 0) return null;
        return s.slot[r.int()] - 1;
    }

    pub fn maskOf(s: *const Solved, x: u32) u64 {
        return if (s.stamp.items[x] == s.epoch) s.mask.items[x] else 0;
    }

    /// A new epoch: every mask reads 0 until set under it.
    pub fn nextEpoch(s: *Solved) void {
        s.epoch +%= 1;
        if (s.epoch == 0) {
            @memset(s.stamp.items, 0);
            s.epoch = 1;
        }
    }

    pub fn orMask(s: *Solved, x: u32, bits: u64) void {
        if (s.stamp.items[x] != s.epoch) {
            s.stamp.items[x] = s.epoch;
            s.mask.items[x] = 0;
        }
        s.mask.items[x] |= bits;
    }

    pub fn find(s: *const Solved, x: u32) u32 {
        var at = x;
        while (s.uf.items[at] != at) at = s.uf.items[at];
        return at;
    }

    fn findCompress(s: *Solved, x: u32) u32 {
        const uf = s.uf.items;
        var at = x;
        while (uf[at] != at) {
            uf[at] = uf[uf[at]];
            at = uf[at];
        }
        return at;
    }

    pub fn classesOf(s: *const Solved, decl: u32) []const Class {
        if (decl >= s.summaries.len) return &.{};
        const sum = s.summaries[decl];
        return s.classes.items[sum.start..][0..sum.len];
    }

    pub fn depsOf(s: *const Solved, c: Class) []const u32 {
        return s.deps.items[c.deps_start..][0..c.deps_len];
    }

    /// The summary class of `decl` whose node is `node`.
    pub fn classIndex(s: *const Solved, decl: u32, node: u32) ?u32 {
        for (s.classesOf(decl), 0..) |c, i| if (c.node == node) return @intCast(i);
        return null;
    }
};

/// The node a variable's class is, or null for a variable made after the
/// run: its union-find root, looked through aliases to what they stand for,
/// and through the effect joins.
pub fn nodeOf(e: *Effects, v: Var) ?u32 {
    const r, _ = e.store.resolved(v);
    const id = e.solved.nodeIfAny(r) orelse return null;
    return e.solved.find(id);
}

/// The rung node `node` reached.
pub fn levelOf(e: *const Effects, node: u32) Rung {
    return e.solved.level.items[node].rung();
}

/// What `run` reads of the module's check.
pub const Input = struct {
    scratch: Allocator,
    bir: *const Bir,
    decl_scheme: []const Var.Optional,
    /// Per declaration, whether its body may make something
    /// (`Module.makesNothing` answers no): a `pure` evaluation may still
    /// make a cell, as `Js.ref` does, so its value's classes are fixed
    /// (§14.3 rule 3, amended 2026-11-15).
    expansive: []const bool,
    /// Per declaration, its binding group's root (`Groups.root`), so the
    /// members of one group, which share variables until it is generalised,
    /// are solved together.
    unit: []const u32,
    /// Derived answers and joined wanteds, as `(from, to)` method types
    /// (§14.3 rule 7): read off the evidence tables by the caller.
    wanted_edges: []const Pair,
    wanted_joins: []const Pair,
};

pub fn run(e: *Effects, in: Input) Error!void {
    // §14.3 rule 1, amended 2026-12-30: a read of a thunk runs its body.
    // Each method it is handed joined the reader at the solve
    // (`Solve.thunkRead`); its own evaluation class joins it here. An
    // imported thunk's evaluation class is not published, only whether it
    // is above `pure` (`Interface.Scheme.eval_impure`): where it is, the
    // read is `impure`, a class of its own seeded so.
    for (e.thunk_reads.items) |t| {
        if (!t.live) continue;
        if (t.target == none and !t.impure) continue;
        const callee: Var = if (t.target != none) (if (t.target < e.eval.len) e.eval[t.target].unwrap() else null) orelse continue else blk: {
            const v = try e.store.fresh(.{ .flex = .{} }, TypeStore.generalized);
            try e.seed(v, .impure);
            break :blk v;
        };
        try e.call(callee, t.ambient, .{ .call = t.inst, .ambient = t.ambient_site });
    }
    try e.solve(in, &.{});
    // §14.3 rule 3, amended 2026-11-06: a top-level value whose evaluation
    // is not `pure` does not generalise its classes. Which values those are
    // is the solve's answer, so solve again with them fixed, until the set
    // stops growing; sharing only raises a rung, so it only grows. A module
    // with no such value is solved once. A solve writes `solved` and
    // `scheme_decl` and nothing else: every other list is recorded before
    // `run` and only read here. So those two are what a second solve resets.
    var fixed = try e.fixedValues(in, &.{});
    while (fixed.len != 0) {
        e.solved.deinit(e.gpa);
        e.solved = .{};
        e.gpa.free(e.scheme_decl);
        e.scheme_decl = &.{};
        try e.solve(in, fixed);
        const grown = try e.fixedValues(in, fixed);
        if (grown.len == fixed.len) break;
        fixed = grown;
    }
}

/// The top-level values with no parameters whose evaluation class the last
/// solve left above `pure`, or whose body may make something
/// (`Input.expansive`: a `pure` call such as `Js.ref` may make a cell), and
/// whose scheme has a class, ascending, with every one of `was`.
fn fixedValues(e: *Effects, in: Input, was: []const u32) Error![]const u32 {
    var out: std.ArrayList(u32) = .empty;
    for (e.eval, 0..) |ev, d| {
        const v = ev.unwrap() orelse continue;
        const fixed_before = std.mem.indexOfScalar(u32, was, @intCast(d)) != null;
        if (!fixed_before) {
            const node = e.nodeOf(v) orelse continue;
            const expansive = d < in.expansive.len and in.expansive[d];
            if (!expansive and e.solved.level.items[node] == .pure) continue;
            if (e.solved.classesOf(@intCast(d)).len == 0) continue;
        }
        try out.append(in.scratch, @intCast(d));
    }
    return out.items;
}

fn solve(e: *Effects, in: Input, fixed_decls: []const u32) Error!void {
    const gpa = e.gpa;
    const store = e.store;
    const scratch = in.scratch;
    const n = store.count();
    var s = &e.solved;
    s.n = n;
    s.slot = try gpa.alloc(u32, n);
    @memset(s.slot, 0);
    s.summaries = try gpa.alloc(Summary, in.bir.decls.len);
    @memset(s.summaries, .{});

    // 1. Classes: every join, every zip position by position, every copy of
    // a generalised local (§14.3 rule 4).
    const scheme_decl = try e.schemeDecls(in, scratch);
    for (e.joins.items) |p| try e.unite(p.a, p.b);
    for (in.wanted_joins) |p| try e.unite(p.a, p.b);
    for (e.readings) |rd| {
        if (rd.check_start == none) continue;
        for (0..rd.scheme_end - rd.scheme_start) |i| {
            const s_var: Var = @fromBackingInt(@intCast(rd.scheme_start + i));
            if (!e.realmCarrier(e.store.find(s_var))) continue;
            try e.unite(s_var, @fromBackingInt(@intCast(rd.check_start + i)));
        }
    }
    for (e.zips.items) |p| try e.zipped(p.a, p.b, scratch);
    for (e.records.items) |r| {
        if (scheme_decl.get(r.scheme) != null) continue;
        for (e.pairs.items[r.start..][0..r.len]) |p| {
            if (!try @import("Realms.zig").localCopy(e, p)) try e.unite(p.a, p.b);
        }
    }
    // Every copy of a fixed class (§14.3 rule 3, amended 2026-11-06).
    if (fixed_decls.len != 0) try e.fixClasses(in, fixed_decls, scheme_decl);
    // Every class is final now: flattened, so each later `find` is one read.
    // A root is always the smaller node (`unite`), so ascending order meets
    // a node's parent flattened already. A node met from here on is a class
    // of its own.
    for (s.uf.items) |*u| u.* = s.uf.items[u.*];

    e.scheme_decl = try gpa.dupe([2]u32, scheme_decl.pairs);

    // 2. The edges, and the rungs seeded so far.
    for (e.edges.items, 0..) |p, i| if (p.a != deferred_callee) {
        try e.addEdge(p.a, p.b, @intCast(i));
    };
    for (in.wanted_edges) |p| try e.addEdge(p.a, p.b, none);
    try @import("Realms.zig").connect(e, scratch);
    var work: std.ArrayList(u32) = .empty;
    defer work.deinit(scratch);
    for (e.seeds.items) |sd| try e.raise(try e.nodeFor(sd.v), sd.rung, &work, scratch);
    for (e.realm_seeds.items) |sd| try e.raiseRealm(try e.nodeFor(sd.v), sd.forbidden, &work, scratch);
    try Erasure.apply(e, &work, scratch);
    try Erasure.entries(e, in.bir, in.decl_scheme, &work, scratch);
    try e.propagate(&work, scratch);
    // The demands recorded so far, on their nodes (§15.2). `main`'s and a
    // top-level value's are on its evaluation class, which is no type; every
    // other one is on a function type or a nominal application, and a
    // handler in its value form, which is neither, demands nothing.
    for (e.demands.items) |d| {
        // A top-level value's evaluation class is module-local and no
        // summary reaches it, so its demand is placed after the summaries
        // (below), where it costs them no walk.
        if (d.kind == .value) continue;
        if (d.kind != .main) {
            const r, _ = e.store.resolved(d.v);
            if (!e.carries(r)) continue;
        }
        try e.addSource(.{ .node = try e.nodeFor(d.v), .demand = d });
    }

    // 3. The `foreign` declarations' summaries: rule 6, off the signature;
    // and a markup primitive's, whose function parameters the page calls
    // (§15.2 item 3).
    for (in.bir.decls, 0..) |d, i| {
        if (d.kind != .foreign_value and d.kind != .vocab_markup) continue;
        const v = in.decl_scheme[i].unwrap() orelse continue;
        try @import("EffectsForeign.zig").summary(e, @intCast(i), v, d.rung, d.kind == .vocab_markup, scratch);
    }

    // 4. Every other declaration, dependencies first.
    const order = try e.dependencyOrder(in, scheme_decl, scratch);
    s.order = try gpa.dupe(u32, order.order);
    s.order_starts = try gpa.dupe(u32, order.starts);
    const by_owner = try e.recordsByOwner(in, scratch);
    var at: usize = 0;
    while (at + 1 < order.starts.len) : (at += 1) {
        const members = order.order[order.starts[at]..order.starts[at + 1]];
        try e.solveComponent(in, members, scheme_decl, by_owner, &work);
    }
    // A derived context's own frames: nothing depends on them.
    for (e.records.items) |r| {
        if (r.owner != no_owner) continue;
        if (scheme_decl.get(r.scheme)) |target| try e.applyRecord(r, target, &work, scratch);
    }
    try e.propagate(&work, scratch);
    // A fixed class may rise after a summary that it reaches was applied.
    if (s.any_fixed) try e.refresh(in, scheme_decl, &work);
    // The rungs as the whole module left them: monotone, so at least what
    // each summary read when it was solved. A class that came to suspend
    // publishes no demand (§15.3).
    for (s.classes.items) |*c| {
        c.rung = s.level.items[c.node];
        c.realms = e.realmOf(c.node);
        c.erased |= Erasure.of(e, c.node);
        if (c.rung == .suspends) c.sync = false;
        if (c.rung.effectful()) c.pure = false;
    }
    // Top-level values' demands (§15.2 item 7), only where one is broken:
    // an evaluation class is on no path a summary reads.
    for (e.demands.items) |d| {
        if (d.kind != .value) continue;
        const node = try e.nodeFor(d.v);
        if (s.level.items[node] != .suspends) continue;
        try e.addSource(.{ .node = node, .demand = d });
    }
}

/// A demand on node `src.node` (§15.2, §15.3).
fn addSource(e: *Effects, src: Source) Error!void {
    const s = &e.solved;
    const strength: Demanded = if (src.demand.pure) .pure else .sync;
    if (@backingInt(strength) > @backingInt(s.demanded.items[src.node])) s.demanded.items[src.node] = strength;
    if (strength == .pure) s.any_pure = true;
    try s.sources.append(e.gpa, src);
}

pub const none = std.math.maxInt(u32);

/// `v`'s node, through aliases and the effect joins, made the first time.
pub fn nodeFor(e: *Effects, v: Var) Error!u32 {
    // Most variables are no alias: the root without `resolved`'s walk.
    var r = e.store.find(v);
    if (e.store.content(r) == .alias) r, _ = e.store.resolved(r);
    return e.solved.findCompress(try e.solved.nodeAt(e.gpa, r));
}

fn unite(e: *Effects, a: Var, b: Var) Error!void {
    const x = try e.nodeFor(a);
    const y = try e.nodeFor(b);
    if (x == y) return;
    // The smaller node is the root: an order that depends on the module
    // alone (nodes are numbered in the order the graph meets them).
    if (x < y) e.solved.uf.items[y] = x else e.solved.uf.items[x] = y;
    // A class one with a fixed class is fixed (§14.3 rule 3, amended
    // 2026-11-06). `x` and `y` are roots: `nodeFor` returns one.
    if (!e.solved.any_fixed) return;
    try e.growFixed();
    const fixed = e.solved.fixed.items;
    fixed[@min(x, y)] = fixed[x] or fixed[y];
}

/// `Solved.fixed` as long as the nodes, a new node not fixed.
fn growFixed(e: *Effects) Error!void {
    const s = &e.solved;
    const old = s.fixed.items.len;
    if (old == s.uf.items.len) return;
    try s.fixed.resize(e.gpa, s.uf.items.len);
    @memset(s.fixed.items[old..], false);
}

/// §14.3 rule 3, amended 2026-11-06: the classes of each of `decls`, top-level
/// values whose evaluation is not `pure`, are fixed, and every copy a
/// reference made of a fixed class is that class, as rule 4 shares a
/// local's. A copy that is one with another declaration's scheme class (a
/// setter's parameter) makes that class fixed too, so its own copies are
/// shared in a later pass, until a pass unites nothing.
fn fixClasses(e: *Effects, in: Input, decls: []const u32, scheme_decl: SchemeDecls) Error!void {
    const s = &e.solved;
    var nodes: std.ArrayList(u32) = .empty;
    defer nodes.deinit(e.gpa);
    for (decls) |d| {
        const scheme = in.decl_scheme[d].unwrap() orelse continue;
        nodes.clearRetainingCapacity();
        try EffectsSummary.schemeNodes(e, scheme, &nodes);
        try e.growFixed();
        for (nodes.items) |nd| {
            s.fixed.items[s.findCompress(nd)] = true;
            s.any_fixed = true;
        }
    }
    var again = s.any_fixed;
    while (again) {
        again = false;
        for (e.records.items) |r| {
            if (scheme_decl.get(r.scheme) == null) continue;
            for (e.pairs.items[r.start..][0..r.len]) |p| {
                const x = try e.nodeFor(p.a);
                if (!s.isFixed(x)) continue;
                if (x == try e.nodeFor(p.b)) continue;
                try e.unite(p.a, p.b);
                again = true;
            }
        }
    }
}

/// A summary applied before a fixed class it reaches rose gave its copies
/// the rung it had then (§14.3 rule 3, amended 2026-11-06): give each class
/// whose node rose its new rung, and raise every copy of it, until no rung
/// rises. The ladder has three points, so this ends. It runs after the last
/// `summarise`, so every class's `outs` is final and `applyRecord` has made
/// each copy's edges into them: a raise here reaches the fixed classes by
/// those edges, and no `outs` needs to be read again.
fn refresh(e: *Effects, in: Input, scheme_decl: SchemeDecls, work: *std.ArrayList(u32)) Error!void {
    const s = &e.solved;
    const scratch = in.scratch;
    const stale = try scratch.alloc(bool, s.summaries.len);
    defer scratch.free(stale);
    while (true) {
        @memset(stale, false);
        var any = false;
        for (s.summaries, 0..) |sum, d| {
            for (s.classes.items[sum.start..][0..sum.len]) |*c| {
                const now = s.level.items[s.find(c.node)];
                if (@backingInt(now) <= @backingInt(c.rung)) continue;
                c.rung = now;
                stale[d] = true;
                any = true;
            }
        }
        if (!any) return;
        for (e.records.items) |r| {
            const target = scheme_decl.get(r.scheme) orelse continue;
            if (!stale[target]) continue;
            const classes = s.classesOf(target);
            for (e.pairs.items[r.start..][0..r.len]) |p| {
                const ci = s.classIndex(target, try e.nodeFor(p.a)) orelse continue;
                try e.raise(try e.nodeFor(p.b), classes[ci].rung, work, scratch);
            }
        }
        try e.propagate(work, scratch);
    }
}

/// Two readings of one type, position by position, as far as both have the
/// same shape (§14.3 rules 2 and 5).
fn zipped(e: *Effects, a: Var, b: Var, scratch: Allocator) Error!void {
    const store = e.store;
    var stack: std.ArrayList(Pair) = .empty;
    defer stack.deinit(scratch);
    try stack.append(scratch, .{ .a = a, .b = b });
    // An epoch colour on both sides: a pair is walked again only when one
    // of its nodes is new, which a reading sharing a node the other does not
    // share needs, and which bounds the walk by the two graphs' sizes.
    const mark = store.nextMark();
    while (stack.pop()) |p| {
        const x, _ = store.resolved(p.a);
        const y, _ = store.resolved(p.b);
        if (x == y) continue;
        if (store.mark(x) == mark and store.mark(y) == mark) continue;
        store.setMark(x, mark);
        store.setMark(y, mark);
        if (e.realmCarrier(x) and e.realmCarrier(y)) try e.unite(x, y);
        // Two readings of one `where` clause carry its constraints in the
        // clause's order: their method types are one class too.
        const wx = Walk.constraints(store.flagsOf(x));
        const wy = Walk.constraints(store.flagsOf(y));
        if (wx.count(store) == wy.count(store)) {
            for (0..wx.count(store)) |i| {
                try stack.append(scratch, .{ .a = wx.at(store, @intCast(i)).fn_var, .b = wy.at(store, @intCast(i)).fn_var });
            }
        }
        var k: u32 = 0;
        while (true) : (k += 1) {
            const cx = Walk.stepped(store, x, k) orelse break;
            const cy = Walk.stepped(store, y, k) orelse break;
            if (cx.kind != cy.kind) break;
            try stack.append(scratch, .{ .a = cx.v, .b = cy.v });
        }
    }
}

fn addEdge(e: *Effects, a: Var, b: Var, origin: u32) Error!void {
    const x = try e.nodeFor(a);
    const y = try e.nodeFor(b);
    if (x == y) return;
    try e.edgeNodes(x, y, origin);
}

/// `origin` is the edge's index in `sites`, or `none`.
pub fn edgeNodes(e: *Effects, x: u32, y: u32, origin: u32) Error!void {
    const s = &e.solved;
    if (origin == realm_origin) e.has_realm_edges = true;
    try s.origin.append(e.gpa, origin);
    try s.to.append(e.gpa, y);
    try s.next.append(e.gpa, s.head.items[x]);
    s.head.items[x] = @intCast(s.to.items.len - 1);
}

pub fn raise(e: *Effects, x: u32, rung: Level, work: *std.ArrayList(u32), scratch: Allocator) Error!void {
    const s = &e.solved;
    if (@backingInt(rung) <= @backingInt(s.level.items[x])) return;
    s.level.items[x] = rung;
    try work.append(scratch, x);
}

/// The least rungs: each node at least every node with an edge into it.
pub fn propagate(e: *Effects, work: *std.ArrayList(u32), scratch: Allocator) Error!void {
    const s = &e.solved;
    while (work.pop()) |x| {
        var at = s.head.items[x];
        while (at != none) : (at = s.next.items[at]) {
            const y = s.find(s.to.items[at]);
            if (s.origin.items[at] != realm_origin) try e.raise(y, s.level.items[x], work, scratch);
            if (s.realms.items.len != 0) try e.raiseRealm(y, e.realmOf(x), work, scratch);
        }
    }
}

/// Every own declaration by its scheme's root, so a record names the
/// declaration it copied: the pairs sorted by root, searched.
const SchemeDecls = struct {
    pairs: []const [2]u32,

    fn get(s: SchemeDecls, v: Var) ?u32 {
        var lo: usize = 0;
        var hi: usize = s.pairs.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            const at = s.pairs[mid][0];
            if (at < v.int()) lo = mid + 1 else if (at > v.int()) hi = mid else return s.pairs[mid][1];
        }
        return null;
    }
};

fn schemeDecls(e: *Effects, in: Input, scratch: Allocator) Error!SchemeDecls {
    var pairs: std.ArrayList([2]u32) = .empty;
    for (in.decl_scheme, 0..) |v, i| {
        const scheme = v.unwrap() orelse continue;
        if (!in.bir.decls[i].kind.isValue()) continue;
        try pairs.append(scratch, .{ e.store.find(scheme).int(), @intCast(i) });
    }
    const Less = struct {
        fn lessThan(_: void, a: [2]u32, b: [2]u32) bool {
            return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]);
        }
    };
    std.mem.sort([2]u32, pairs.items, {}, Less.lessThan);
    return .{ .pairs = pairs.items };
}

/// Declaration-level strongly connected components over the references
/// records make, dependencies first; the members of one binding group are
/// one component.
fn dependencyOrder(e: *Effects, in: Input, scheme_decl: SchemeDecls, scratch: Allocator) Error!Scc.IndexGroups {
    const decls = in.bir.decls.len;
    // (from, to) pairs, then counted into CSR form.
    var arcs: std.ArrayList([2]u32) = .empty;
    defer arcs.deinit(scratch);
    for (e.records.items) |r| {
        if (r.owner == no_owner or r.owner >= decls) continue;
        const target = scheme_decl.get(r.scheme) orelse continue;
        if (target != r.owner) try arcs.append(scratch, .{ r.owner, target });
    }
    // A group's members, each tied to the first member met of its group.
    const first = try scratch.alloc(u32, decls);
    @memset(first, none);
    for (0..decls) |d| {
        const u = if (d < in.unit.len) in.unit[d] else none;
        if (u == none or u >= decls) continue;
        if (first[u] == none) {
            first[u] = @intCast(d);
        } else {
            try arcs.append(scratch, .{ @intCast(d), first[u] });
            try arcs.append(scratch, .{ first[u], @intCast(d) });
        }
    }
    // No arc, the common case: every declaration a component of its own,
    // in index order, with no search.
    if (arcs.items.len == 0) {
        const order = try scratch.alloc(u32, decls);
        const starts = try scratch.alloc(u32, decls + 1);
        for (order, 0..) |*o, i| o.* = @intCast(i);
        for (starts, 0..) |*s, i| s.* = @intCast(i);
        return .{ .order = order, .starts = starts };
    }
    const start = try scratch.alloc(u32, decls + 1);
    @memset(start, 0);
    for (arcs.items) |a| start[a[0] + 1] += 1;
    for (1..decls + 1) |i| start[i] += start[i - 1];
    const targets = try scratch.alloc(u32, arcs.items.len);
    const fill = try scratch.dupe(u32, start[0..decls]);
    for (arcs.items) |a| {
        targets[fill[a[0]]] = a[1];
        fill[a[0]] += 1;
    }
    return Scc.sccGroups(scratch, decls, targets, start);
}

/// Record indices by owning declaration, in record order.
const ByOwner = struct { start: []u32, items: []u32 };

fn recordsByOwner(e: *Effects, in: Input, scratch: Allocator) Error!ByOwner {
    const decls = in.bir.decls.len;
    const start = try scratch.alloc(u32, decls + 1);
    @memset(start, 0);
    for (e.records.items) |r| {
        if (r.owner < decls) start[r.owner + 1] += 1;
    }
    for (1..decls + 1) |i| start[i] += start[i - 1];
    const items = try scratch.alloc(u32, start[decls]);
    const fill = try scratch.dupe(u32, start[0..decls]);
    for (e.records.items, 0..) |r, i| {
        if (r.owner >= decls) continue;
        items[fill[r.owner]] = @intCast(i);
        fill[r.owner] += 1;
    }
    return .{ .start = start, .items = items };
}

/// One component: its records applied, its rungs propagated, its summaries
/// read off the graph — again while a record of the component into the
/// component meets a summary that changed.
fn solveComponent(e: *Effects, in: Input, members: []const u32, scheme_decl: SchemeDecls, by_owner: ByOwner, work: *std.ArrayList(u32)) Error!void {
    const scratch = in.scratch;
    var inward = false;
    var rounds: u32 = 0;
    while (true) : (rounds += 1) {
        for (members) |d| {
            for (by_owner.items[by_owner.start[d]..by_owner.start[d + 1]]) |ri| {
                const r = e.records.items[ri];
                const target = scheme_decl.get(r.scheme) orelse continue;
                // A record into the component reads a summary this loop
                // is still solving.
                if (members.len == 1) {
                    if (target == members[0]) inward = true;
                } else if (std.mem.indexOfScalar(u32, members, target) != null) inward = true;
                try e.applyRecord(r, target, work, scratch);
            }
        }
        try e.propagate(work, scratch);
        const changed = try EffectsSummary.summarise(e, in, members);
        // The ladder has three points and a scheme finitely many classes, so
        // the summaries stop changing; the bound only guards a bug.
        if (!inward or !changed or rounds > 64) break;
    }
}

/// A class of a summary by its node, for `applyRecord`'s lookups.
const NodeClass = struct {
    node: u32,
    class: u32,

    fn lessThan(_: void, a: NodeClass, b: NodeClass) bool {
        return a.node < b.node or (a.node == b.node and a.class < b.class);
    }

    /// The first class of `node`, as `Solved.classIndex` finds it.
    fn find(sorted: []const NodeClass, node: u32) ?u32 {
        const at = std.sort.lowerBound(NodeClass, sorted, node, struct {
            fn order(n: u32, x: NodeClass) std.math.Order {
                return std.math.order(n, x.node);
            }
        }.order);
        return if (at < sorted.len and sorted[at].node == node) sorted[at].class else null;
    }
};

/// A copy of `target`'s scheme gets `target`'s summary (§14.3 rule 3): its
/// copies of one class are one class, each gets the class's rung, and the
/// copy of each class it depends on flows into it.
fn applyRecord(e: *Effects, r: Record, target: u32, work: *std.ArrayList(u32), scratch: Allocator) Error!void {
    const s = &e.solved;
    const classes = s.classesOf(target);
    if (classes.len == 0) return;
    const reps = try scratch.alloc(u32, classes.len);
    defer scratch.free(reps);
    @memset(reps, none);
    // Each pair's class, kept for `Erasure.applyRecord` and
    // `Realms.applyCopy`: rescanning the pairs per erased class or per realm
    // dependency cost classes × pairs × classes (#2329).
    const of_pair = try scratch.alloc(u32, r.len);
    defer scratch.free(of_pair);
    @memset(of_pair, none);
    // `Solved.classIndex` by a binary search of the classes sorted by node:
    // a scan per pair costs pairs × classes.
    const by_node = try scratch.alloc(NodeClass, classes.len);
    defer scratch.free(by_node);
    for (classes, by_node, 0..) |c, *slot, ci| slot.* = .{ .node = c.node, .class = @intCast(ci) };
    std.mem.sort(NodeClass, by_node, {}, NodeClass.lessThan);
    for (e.pairs.items[r.start..][0..r.len], of_pair) |p, *pc| {
        const sn = try e.nodeFor(p.a);
        const c = NodeClass.find(by_node, sn) orelse continue;
        pc.* = c;
        const i = try e.nodeFor(p.b);
        if (reps[c] == none) {
            reps[c] = i;
        } else if (reps[c] != i) {
            try e.edgeNodes(reps[c], i, none);
            try e.edgeNodes(i, reps[c], none);
            const lr = s.level.items[reps[c]];
            const li = s.level.items[i];
            if (@backingInt(lr) > @backingInt(li)) try e.raise(i, lr, work, scratch);
            if (@backingInt(li) > @backingInt(lr)) try e.raise(reps[c], li, work, scratch);
            try e.raiseRealm(i, e.realmOf(reps[c]), work, scratch);
            try e.raiseRealm(reps[c], e.realmOf(i), work, scratch);
        }
    }
    // The pairs of each class, in pair order: `by_class[starts[ci]..starts[ci + 1]]`.
    const starts = try scratch.alloc(u32, classes.len + 1);
    defer scratch.free(starts);
    @memset(starts, 0);
    for (of_pair) |c| {
        if (c != none) starts[c + 1] += 1;
    }
    for (1..starts.len) |k| starts[k] += starts[k - 1];
    const by_class = try scratch.alloc(u32, starts[classes.len]);
    defer scratch.free(by_class);
    {
        const next = try scratch.dupe(u32, starts[0..classes.len]);
        defer scratch.free(next);
        for (of_pair, 0..) |c, k| {
            if (c == none) continue;
            by_class[next[c]] = @intCast(k);
            next[c] += 1;
        }
    }
    for (classes, 0..) |c, ci| {
        const rep = reps[ci];
        if (rep == none) continue;
        try e.raise(rep, c.rung, work, scratch);
        try e.raiseRealm(rep, c.realms, work, scratch);
        if (c.erased != 0) try Erasure.applyRecord(e, r, by_class[starts[ci]..starts[ci + 1]], c.erased, work, scratch);
        for (s.depsOf(c)) |d| {
            const dc = d & ~Interface.EffectBlock.realm_only;
            const from = reps[dc];
            if (from == none) continue;
            const realm_only = d & Interface.EffectBlock.realm_only != 0;
            if (realm_only) try @import("Realms.zig").applyCopy(e, r, by_class[starts[dc]..starts[dc + 1]], rep, work, scratch);
            try e.edgeNodes(from, rep, if (realm_only) realm_origin else none);
            if (!realm_only) try e.raise(rep, s.level.items[from], work, scratch);
            try e.raiseRealm(rep, e.realmOf(from), work, scratch);
        }
        // The use's copy flows into each fixed class the class reaches
        // (§14.3 rule 3, amended 2026-11-06).
        for (s.outsOf(c)) |fixed| {
            if (fixed == rep) continue;
            try e.edgeNodes(rep, fixed, none);
            try e.raise(fixed, s.level.items[rep], work, scratch);
        }
        // §15.3: the use's copy of a `sync` class must not suspend. Where
        // the class sits is read off `target`'s scheme when it is reported.
        // Not for a fixed class: the copy is the class itself, which
        // reaches the demanded node, and that node's own source reports it
        // where the demand is — not at every use of the value (§14.3 rule
        // 3, amended 2026-11-06).
        if ((c.sync or c.pure) and !s.isFixed(s.find(c.node))) try e.addSource(.{
            .node = rep,
            .demand = .{ .v = @fromBackingInt(@intCast(none)), .kind = .argument, .site = r.site, .decl = r.owner, .holder = try e.nodeIsHolder(r, ci, target), .pure = c.pure },
            .target = target,
            .class = @intCast(ci),
        });
    }
}

/// Whether record `r`'s copy of `target`'s class `ci` is a nominal
/// application's (`isHolder`).
fn nodeIsHolder(e: *Effects, r: Record, ci: usize, target: u32) Error!bool {
    for (e.pairs.items[r.start..][0..r.len]) |p| {
        if (e.solved.classIndex(target, try e.nodeFor(p.a)) == @as(u32, @intCast(ci))) return e.isHolder(p.b);
    }
    return false;
}

/// What the writer needs of one declaration to write its block.
pub const Publication = struct {
    effects: *Effects,
    decl: u32,
};

/// Whether a scheme has classes to inspect for publication. A pure class can
/// still join distinct scheme variables, so its sites must be checked too.
pub fn publishes(e: *const Effects, decl: u32) bool {
    return e.solved.classesOf(decl).len != 0;
}

/// The block of `decl`'s scheme, appended to the record's `extra`: in
/// `EffectsBlock.zig`.
pub const writeBlock = @import("EffectsBlock.zig").write;

pub const View = @import("EffectsView.zig").View;

pub const realmCarrier = @import("Realms.zig").carrier;
pub const realmOf = @import("Realms.zig").realmOf;
pub const evalRealms = @import("Realms.zig").evalRealms;
/// For `Realms.dependencies`: in `EffectsSummary.zig`.
pub const dependencies = EffectsSummary.dependencies;
const raiseRealm = @import("Realms.zig").raiseRealm;
