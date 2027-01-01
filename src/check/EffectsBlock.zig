//! An effect block on its way into the interface
//! (transparent-effects-proposal.md §14.6, §15.5, §16.2): `Effects.writeBlock`
//! is `write` here, split from `Effects.zig` to keep that file under §19.1's
//! 1 500 lines (checker-v2.md).

const std = @import("std");
const Allocator = std.mem.Allocator;
const InternPool = @import("../InternPool.zig");
const Interface = @import("../resolve/Interface.zig");
const TypeStore = @import("TypeStore.zig");
const Walk = @import("Walk.zig");
const Effects = @import("Effects.zig");

const Var = TypeStore.Var;
const Symbol = InternPool.Symbol;
const Error = Effects.Error;
const none = Effects.none;

/// One site of a scheme on its way into a block.
const BlockSite = struct { v: Var, node: u32, root: u32, steps_start: u32, steps_len: u32 };

/// The block of `decl`'s scheme `v`, appended to `extra`, or `no_terms`
/// when no class of it carries anything. `where_types` are the scheme's
/// `where` types in the record's order; `symbol_index` turns a field's
/// `Symbol` into the record's `SymbolIndex`; `extra` grows with `extra_gpa`.
pub fn write(
    e: *Effects,
    decl: u32,
    v: Var,
    where_types: []const Var,
    extra_gpa: Allocator,
    extra: *std.ArrayList(u32),
    context: anytype,
    comptime symbol_index: fn (@TypeOf(context), Symbol) Error!u32,
) Error!u32 {
    const s = &e.solved;
    const classes = s.classesOf(decl);
    if (!e.publishes(decl)) return Interface.no_terms;
    const gpa = e.gpa;
    // Which classes are worth a site: a rung, a dependency, a dependant, or
    // an erasure (§14.3 rule 6, amended 2026-11-08).
    const worth = try gpa.alloc(bool, classes.len);
    defer gpa.free(worth);
    @memset(worth, false);
    for (classes, 0..) |c, i| {
        if (c.rung != .pure or c.realms != 0 or c.deps_len != 0 or c.sync or c.pure or c.sensitive or c.erased != 0 or held(s, c)) worth[i] = true;
        for (s.depsOf(c)) |d| worth[d & ~Interface.EffectBlock.realm_only] = true;
    }

    var sites: std.ArrayList(BlockSite) = .empty;
    defer sites.deinit(gpa);
    var steps: std.ArrayList(u32) = .empty;
    defer steps.deinit(gpa);
    const roots = try gpa.alloc(Var, where_types.len + 1);
    defer gpa.free(roots);
    roots[0] = v;
    @memcpy(roots[1..], where_types);
    try walkSites(e, roots, &sites, &steps, context, symbol_index);

    // Which class each site is, found once: `Solved.classIndex` per site
    // costs sites × classes (#2332).
    const of_site = try gpa.alloc(u32, sites.items.len);
    defer gpa.free(of_site);
    classesOfSites(s, classes, sites.items, of_site);

    // The demand a fixed class's rung puts on another module's copy (§14.3
    // rule 3, amended 2026-12-31): only on a class another module can write,
    // one of a function type or a value that holds one at a place `writable`
    // reaches. A type variable's class carries realms and erasures, and no
    // read calls it at a rung.
    const cells = try gpa.alloc(Effects.Demanded, classes.len);
    defer gpa.free(cells);
    @memset(cells, .none);
    if (s.any_fixed) {
        const open = try writable(e, roots);
        for (sites.items, of_site) |site, c| {
            if (c == none or cells[c] != .none) continue;
            const r = e.store.find(site.v);
            if (!e.carries(r) or e.store.mark(r) != open) continue;
            cells[c] = cellDemand(s, classes[c]);
            if (cells[c] != .none) worth[c] = true;
        }
    }

    // A constructor can join a callback arrow and a nominal result without
    // adding a rung or dependency. Keep that relationship at imported uses.
    const seen = try gpa.alloc(bool, classes.len);
    defer gpa.free(seen);
    @memset(seen, false);
    for (of_site) |c| {
        if (c == none) continue;
        if (seen[c]) worth[c] = true;
        seen[c] = true;
    }
    if (std.mem.indexOfScalar(bool, worth, true) == null) return Interface.no_terms;

    // Classes numbered by first site.
    const number = try gpa.alloc(u32, classes.len);
    defer gpa.free(number);
    @memset(number, none);
    var order: std.ArrayList(u32) = .empty;
    defer order.deinit(gpa);
    var kept: u32 = 0;
    for (of_site) |c| {
        if (c == none or !worth[c]) continue;
        if (number[c] == none) {
            number[c] = @intCast(order.items.len);
            try order.append(gpa, c);
        }
        kept += 1;
    }
    if (order.items.len == 0) return Interface.no_terms;
    const at: u32 = @intCast(extra.items.len);
    try extra.append(extra_gpa, @intCast(order.items.len));
    var deps: std.ArrayList(u32) = .empty;
    defer deps.deinit(gpa);
    for (order.items) |c| {
        const class = classes[c];
        deps.clearRetainingCapacity();
        for (s.depsOf(class)) |d| {
            const index = d & ~Interface.EffectBlock.realm_only;
            if (number[index] != none) try deps.append(gpa, number[index] | (d & Interface.EffectBlock.realm_only));
        }
        std.mem.sort(u32, deps.items, {}, std.sort.asc(u32));
        // A fixed class's rung is a demand on another module's copy (§14.3
        // rule 3, amended 2026-12-31): the stronger of it and the class's own
        // demand, `cell` when the rung is the stronger or as strong.
        const own: Effects.Demanded = if (class.pure) .pure else if (class.sync) .sync else .none;
        const cell = cells[c];
        const by_cell = cell != .none and @backingInt(cell) >= @backingInt(own);
        const strength = if (by_cell) cell else own;
        try extra.append(extra_gpa, @as(u32, @backingInt(class.rung.rung())) | (if (class.rung == .impure) Interface.EffectBlock.effectful_bit else 0) | (if (strength == .pure) Interface.EffectBlock.pure_bit else 0) | (if (by_cell) Interface.EffectBlock.cell_bit else 0) | (if (held(s, class)) Interface.EffectBlock.held_bit else 0) | (@as(u32, class.realms) << 16) | (if (strength != .none) Interface.EffectBlock.sync_bit else 0) | (if (class.sensitive) Interface.EffectBlock.sensitive_bit else 0) | (@as(u32, class.erased) << Interface.EffectBlock.erased_shift));
        try extra.append(extra_gpa, @intCast(deps.items.len));
        try extra.appendSlice(extra_gpa, deps.items);
    }
    try extra.append(extra_gpa, kept);
    for (sites.items, of_site) |site, c| {
        if (c == none or !worth[c]) continue;
        try extra.append(extra_gpa, number[c]);
        try extra.append(extra_gpa, site.root);
        try extra.append(extra_gpa, site.steps_len);
        try extra.appendSlice(extra_gpa, steps.items[site.steps_start..][0..site.steps_len]);
    }
    return at;
}

/// The class of each of `sites` among `classes`, or `none`: what
/// `Solved.classIndex` answers, read off `Solved.place`.
fn classesOfSites(s: *Effects.Solved, classes: []const Effects.Class, sites: []const BlockSite, of_site: []u32) void {
    for (classes, 0..) |c, i| s.place.items[c.node] = @intCast(i);
    for (sites, of_site) |site, *c| {
        const at = s.place.items[site.node];
        c.* = if (at < classes.len and classes[at].node == site.node) at else none;
    }
}

/// §14.6's walk: from each root in turn, depth first, parameters before
/// the result, arguments and elements in order, a record's fields by name
/// text then its extension, an alias's expansion; each variable once. Every
/// function type, function-holding application and unknown realm source is a site, with the path
/// that reached it first.
fn walkSites(
    e: *Effects,
    roots: []const Var,
    sites: *std.ArrayList(BlockSite),
    steps: *std.ArrayList(u32),
    context: anytype,
    comptime symbol_index: fn (@TypeOf(context), Symbol) Error!u32,
) Error!void {
    const gpa = e.gpa;
    const store = e.store;
    const Frame = struct { v: Var, path_start: u32, path_len: u32 };
    var stack: std.ArrayList(Frame) = .empty;
    defer stack.deinit(gpa);
    // Paths live in one list; a frame's path is a run of it.
    var paths: std.ArrayList(u32) = .empty;
    defer paths.deinit(gpa);
    var kids: std.ArrayList(Walk.Stepped) = .empty;
    defer kids.deinit(gpa);
    const mark = store.nextMark();
    for (roots, 0..) |root, ri| {
        try stack.append(gpa, .{ .v = root, .path_start = 0, .path_len = 0 });
        while (stack.pop()) |f| {
            const r = store.find(f.v);
            if (store.mark(r) == mark) continue;
            store.setMark(r, mark);
            if (e.realmCarrier(r)) {
                // A variable the graph never met is in no class a summary has.
                if (e.solved.nodeIfAny(r)) |id| {
                    const steps_start: u32 = @intCast(steps.items.len);
                    try steps.appendSlice(gpa, paths.items[f.path_start..][0..f.path_len]);
                    try sites.append(gpa, .{ .v = r, .node = e.solved.find(id), .root = @intCast(ri), .steps_start = steps_start, .steps_len = f.path_len });
                }
            }
            kids.clearRetainingCapacity();
            var k: u32 = 0;
            while (Walk.stepped(store, r, k)) |c| : (k += 1) try kids.append(gpa, c);
            // A record's fields by name text (the extension stays last).
            const Sorter = struct {
                interner: *const InternPool.Global,
                fn lessThan(ctx: @This(), a: Walk.Stepped, b: Walk.Stepped) bool {
                    if (a.kind != .field or b.kind != .field) return @backingInt(a.kind) < @backingInt(b.kind);
                    return std.mem.lessThan(u8, ctx.interner.slice(@fromBackingInt(@intCast(a.index))), ctx.interner.slice(@fromBackingInt(@intCast(b.index))));
                }
            };
            std.mem.sort(Walk.Stepped, kids.items, Sorter{ .interner = e.interner }, Sorter.lessThan);
            // Pushed in reverse, so the first child is walked first.
            var i = kids.items.len;
            while (i > 0) {
                i -= 1;
                const c = kids.items[i];
                const index: u32 = if (c.kind == .field) try symbol_index(context, @fromBackingInt(@intCast(c.index))) else c.index;
                const path_start: u32 = @intCast(paths.items.len);
                // Grown first: the parent's path is a run of this same list.
                try paths.ensureUnusedCapacity(gpa, f.path_len + 1);
                paths.appendSliceAssumeCapacity(paths.items[f.path_start..][0..f.path_len]);
                paths.appendAssumeCapacity((@as(u32, @backingInt(c.kind)) << 28) | index);
                try stack.append(gpa, .{ .v = c.v, .path_start = path_start, .path_len = f.path_len + 1 });
            }
        }
    }
}

/// Whether `c` is held (`EffectPlan.hold`): a use's copy is kept by the
/// release optimiser whatever its rung.
fn held(s: *const Effects.Solved, c: Effects.Class) bool {
    const r = s.find(c.node);
    return r < s.held.len and s.held[r];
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

/// The demand a use in another module must keep on its copy of `c`
/// (§14.3 rule 3, amended 2026-12-31; #2126): the rung of the fixed class
/// `c` is, or of the lowest one its copy flows into. This module's own
/// reads call that class at that rung, and a copy in another module is
/// fresh, so a copy that rose above it would be a write those reads never
/// see: one that suspends is called as one that cannot. `sync` for a class
/// that does not suspend, none for one that does. Never `pure`: a nominal
/// type's one class (§14.5) joins a fixed `Html msg` with the functions of
/// every value its messages carry, so a pure demand refused a page that
/// hands its view a model of impure functions, which nothing in the view
/// calls (`browser/tea/BallMachine`). Read after the last solve, at the
/// final rungs.
fn cellDemand(s: *const Effects.Solved, c: Effects.Class) Effects.Demanded {
    const root = s.find(c.node);
    var low: ?Effects.Level = if (s.isFixed(root)) s.level.items[root] else null;
    for (s.outsOf(c)) |f| {
        const level = s.level.items[s.find(f)];
        if (low == null or @backingInt(level) < @backingInt(low.?)) low = level;
    }
    const level = low orelse return .none;
    return if (level == .suspends) .none else .sync;
}

/// The variables of a scheme that another module can write a function
/// into (§14.3 rule 3, amended 2026-12-31): one below a function's
/// parameter, which the function may store; one below an argument of a
/// type that holds a cell, a function or is a `foreign type`, whose
/// contents beni does not see; and an application of a type that holds a
/// cell or a function, whose one class (§14.5) is the class of what the
/// cell holds and of its functions' parameters. A variable reached only
/// through record fields, tuple elements, results and arguments of a type
/// with no function and no cell is a value no write reaches: a join
/// there is a read. A `where` type counts as
/// writable. Each variable is walked at most twice, as not writable and as
/// writable. The answer is an epoch colour (`TypeStore.nextMark`): a
/// writable variable is marked with it, until the next walk that marks.
fn writable(e: *Effects, roots: []const Var) Error!u32 {
    const gpa = e.gpa;
    const store = e.store;
    const closed = store.nextMark();
    const open = store.nextMark();
    const Frame = struct { v: Var, open: bool };
    var stack: std.ArrayList(Frame) = .empty;
    defer stack.deinit(gpa);
    for (roots, 0..) |root, i| try stack.append(gpa, .{ .v = root, .open = i != 0 });
    while (stack.pop()) |f| {
        const r = store.find(f.v);
        var holds_cell = false;
        var holds_any = false;
        switch (store.content(r)) {
            .structure => |st| switch (st) {
                .app => |a| if (a.type != .none) {
                    const entry = e.types.entry(a.type);
                    holds_cell = entry.holds_mutable or entry.kind == .foreign;
                    holds_any = holds_cell or e.carries(r);
                },
                else => {},
            },
            else => {},
        }
        // A nominal type's one class (§14.5) is also the class of its
        // functions' parameters, which its constructor fields hold and no
        // step reaches: an importer that takes a function out by a pattern
        // writes there when it calls it.
        const here = f.open or holds_any;
        // Writable is the stronger visit: it walks a superset below.
        const was = store.mark(r);
        if (was == open or (was == closed and !here)) continue;
        store.setMark(r, if (here) open else closed);
        var k: u32 = 0;
        while (Walk.stepped(store, r, k)) |c| : (k += 1) {
            const below = here or c.kind == .param or (c.kind == .argument and holds_any);
            try stack.append(gpa, .{ .v = c.v, .open = below });
        }
    }
    return open;
}
