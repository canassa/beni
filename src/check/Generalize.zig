//! Frames, rank adjustment and quantification (checker-v2.md §8.1, §8.4).
//!
//! Elm's `generalize` with pools per rank, except that:
//!
//!   - the rank walk is ITERATIVE and has no depth guard: no walk stops at
//!     a fixed depth without reporting, so a deep type never silently keeps
//!     the variable's own rank;
//!   - it takes its successors from `Walk.owned`, so a
//!     variable's requirements and obligations are adjusted with it;
//!   - a frame is explicit (§7.5, §8.1): its rank, its young pool, the
//!     binders its occurs check starts from and its open-`?` list (§8.1
//!     step 3). It keeps no `touched` list: §18's
//!     measurement put the walk over it at 4 % of the check phase, so the
//!     checker takes §18's fallback, Elm's placement (binders only).
//!
//! It also holds the frame stack's primitives — push, pop, and a merged
//! frame's queue handed down (§9.1, §10.4) — and step 6, the generality
//! check (§8.3), as §19.1 lays out; the boundary's occurs check (step 4)
//! and its order are `Solve.zig`'s.

const std = @import("std");
const lists = @import("../lists.zig");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const InternPool = @import("../InternPool.zig");
const TypeStore = @import("TypeStore.zig");
const Walk = @import("Walk.zig");
const Messages = @import("Messages.zig");
const Obligations = @import("Obligations.zig");
const Solve = @import("Solve.zig");
const Effects = @import("Effects.zig");
const Context = @import("Context.zig");
const Types = @import("Types.zig");
const Report = @import("Report.zig");
const EnvFile = @import("Env.zig");
const Graph = @import("../resolve/Graph.zig");

pub const Var = TypeStore.Var;
pub const Error = Allocator.Error;

/// A merge that lowered a rigid's rank, or bound an outer flex to a younger
/// structure (§7.1): where an escape (§8.3) is reported.
pub const Capture = struct { v: Var, region: Bir.Inst.Index };

/// One binder a boundary occurs-checks (§6.3): a pattern variable, a
/// parameter, or a `let` or top-level header.
pub const Binder = struct {
    v: Var,
    region: Bir.Inst.Index,
    name: InternPool.Symbol.Optional,
    /// The declaration it belongs to: who an `infinite_type` found from it is
    /// attributed to (§15.2).
    decl: ?u32 = null,
    kind: Kind = .pattern,
    /// A `let` or top-level header, whatever `kind` says: `bindersEnd`
    /// rewrites a `let` header inside a lambda or a branch to `.ended` (its
    /// occurs check is done), and generalising a constrained `let` still
    /// needs to know it is a header (`Resolve.holdLet`).
    header: bool = false,

    pub const Kind = enum(u8) {
        /// A pattern variable or parameter, checked at the boundary.
        pattern,
        /// A `let` or top-level header, checked at the boundary AFTER the
        /// patterns, so a cycle a parameter carries is named by the
        /// parameter (§8.2).
        header,
        /// A lambda's or `case` branch's, already checked by its `binders_end`.
        ended,
    };
};

/// An annotated binding of a frame, for the generality check (§8.3).
pub const Annotated = struct {
    /// The scheme every use instantiates, poisoned on an escape.
    scheme: Var,
    /// The rigid reading the body was checked against; its variables are
    /// `rigids`, in first-appearance order.
    rigids_start: u32,
    rigids_len: u32,
    /// The annotation, where an escape with no capture is reported.
    annotation: Bir.Inst.Index,
    name: InternPool.Symbol.Optional,
    /// The declaration it is written in (§8.3's message, §15.2).
    decl: u32,
    /// A `let` binding's annotation, which takes no `where` (§10.4's hint);
    /// false for a top-level declaration's.
    let: bool = false,
};

/// A boundary (§8.1): a top-level group — checked in SCC order, or nested at
/// demand (§10.2) — or a `let` group.
pub const Frame = struct {
    rank: u32,
    /// The young pool: every variable made at `rank` while this frame was
    /// current, by the generator or the solver.
    pool: std.ArrayList(Var) = .empty,
    /// The open `?` obligations whose target sits at this frame's rank
    /// (§4.5, §8.1 step 3): what its default step reads. A row whose target
    /// escapes moves to the list of the frame it escaped to, once.
    tries: std.ArrayList(u32) = .empty,
    /// The module capture list's length when the frame was pushed.
    captures_start: u32 = 0,
    /// How many wanteds and obligation rows the module had when the frame
    /// was pushed: a frame under which none was made has none riding on its
    /// own variables, so its boundary skips the passes that look for them.
    wanteds_start: u32 = 0,
    rows_start: u32 = 0,
    /// The `ready` queue this frame's wanteds and obligations route to
    /// (§9.1): its own for a top-level-kind frame, its enclosing top-level
    /// frame's for a `let` frame.
    queue: u32 = 0,
    kind: Kind = .let,
    /// Top-level kind only: the binding group it checks (`Groups`).
    group: u32 = no_group,
    /// Merged into a frame below it (§10.4): at its end it runs steps 1 and 2
    /// only, and hands its pool, binders, `?` list and members down.
    merged: bool = false,
    /// In a recursive group — a value SCC of two or more members, or a group
    /// that has merged — so the canonical pessimism of recursive groups
    /// applies (§10.7).
    recursive: bool = false,
    /// What the frames merged into this one handed down, for its boundary;
    /// null until one does (kept out of line: most frames never merge).
    inherited: ?*Inherited = null,

    /// Their binders (copied out of their trees) and their members.
    pub const Inherited = struct {
        binders: std.ArrayList(Binder) = .empty,
        members: std.ArrayList(u32) = .empty,
    };

    /// `fixpoint`: a frame with no tree, no binding group and no boundary —
    /// a derived-context fixpoint's (checker-v2.md §11.2) or P5's — with a
    /// `ready` queue of its own, like a top-level-kind frame, but never a
    /// group's: no demand merges it and `Groups.topFrame` skips it.
    pub const Kind = enum(u8) { top, let, fixpoint };
    pub const no_group = std.math.maxInt(u32);

    pub fn deinit(f: *Frame, gpa: Allocator) void {
        f.pool.deinit(gpa);
        f.tries.deinit(gpa);
        if (f.inherited) |i| {
            i.binders.deinit(gpa);
            i.members.deinit(gpa);
            gpa.destroy(i);
        }
    }
};

/// One top-level-kind frame's `ready` queue (§9.1): what a
/// unification readied for a wanted or obligation created under that frame.
/// A frame drains only its own, so a nested group never decides its
/// demander's items. When a merged frame hands down, its items are re-pointed
/// to its root's queue (§9.1 *Merges*), so a popped queue is free for reuse.
pub const Queue = struct {
    ready: std.ArrayList(u32) = .empty,
    /// Readied `equatable` rows the eager drain set aside for the next
    /// boundary's step 1 (`Decide.drain`).
    deferred: std.ArrayList(u32) = .empty,
    /// Its frame's index while the frame is on the stack.
    frame: u32,
    live: bool = true,

    pub const none = std.math.maxInt(u32);

    pub fn deinit(q: *Queue, gpa: Allocator) void {
        q.ready.deinit(gpa);
        q.deferred.deinit(gpa);
    }

    pub fn isEmpty(q: *const Queue) bool {
        return q.ready.items.len == 0 and q.deferred.items.len == 0;
    }
};

// ---------------------------------------------------------------------------
// The frame stack (§8.1, §9.1, §10): pushed and popped by the solver
// ---------------------------------------------------------------------------

/// Push a frame at `rank`, which is its depth. A top-level-kind frame gets a
/// `ready` queue of its own; a `let` frame routes to its enclosing one's
/// (§9.1). Also P5's frame (`Eager.zig`), which has no tree and no boundary.
pub fn pushFrame(s: *Solve, rank: u32, kind: Frame.Kind) Error!void {
    // `Generalize.quantify` hands an escaped variable to `frames[rank - 1]`:
    // a frame's rank is its depth.
    std.debug.assert(rank == s.frames.items.len + 1);
    const gpa = s.cx.gpa;
    const queue: u32 = switch (kind) {
        .top, .fixpoint => blk: {
            // A popped frame's queue is free in a release build: nothing
            // routes to it again (its variables were generalised, or handed
            // down with its items re-pointed), so the list is as long as the
            // nesting is deep (`popFrame`).
            const q: u32 = if (s.free_queues.pop()) |free| free else blk2: {
                try s.queues.append(gpa, .{ .frame = 0 });
                break :blk2 @intCast(s.queues.items.len - 1);
            };
            s.queues.items[q] = .{ .frame = @intCast(s.frames.items.len), .deferred = s.queues.items[q].deferred };
            parkReady(s);
            // A popped queue's buffer is reused: a module is one top-level
            // frame per group, and most ready only a few items.
            s.ready = s.spare.pop() orelse .empty;
            s.ready_queue = q;
            break :blk q;
        },
        .let => s.frame().queue,
    };
    // The frame's pool and `?` list are its depth's (`Retained`).
    const depth = s.frames.items.len;
    var lent = s.retained.takeFrame(depth);
    errdefer lent.pool.deinit(gpa);
    errdefer lent.tries.deinit(gpa);
    try s.frames.append(gpa, .{
        .rank = rank,
        .pool = lent.pool,
        .tries = lent.tries,
        .captures_start = @intCast(s.captures.items.len),
        .wanteds_start = @intCast(s.evidence.wanteds.items.len),
        .rows_start = @intCast(s.obligations.rows.items.len),
        .queue = queue,
        .kind = kind,
    });
    s.obligations.current_queue = queue;
}

/// The current (merged) frame's queue goes to `target`, its root's (§9.1
/// *Merges*): what is left in it — nothing after step 1, unless a decision
/// readied an item of a frame below — is appended there, and every wanted
/// and row created under this frame is re-pointed there, so what readies it
/// later lands in the root's queue. A nested group's items among them keep
/// their own queue. The frame is popped after.
pub fn handQueueDown(s: *Solve, target: u32) Error!void {
    const gpa = s.cx.gpa;
    const f = s.frame();
    const q = f.queue;
    std.debug.assert(f.kind == .top and q == s.ready_queue);
    try s.queues.items[target].ready.appendSlice(gpa, s.ready.items);
    try s.queues.items[target].deferred.appendSlice(gpa, s.queues.items[q].deferred.items);
    s.ready.clearRetainingCapacity();
    s.queues.items[q].deferred.clearRetainingCapacity();
    s.evidence.repoint(f.wanteds_start, q, target);
    s.obligations.repoint(f.rows_start, q, target);
}

pub fn popFrame(s: *Solve) void {
    const gpa = s.cx.gpa;
    var f = s.frames.pop().?;
    if (f.recursive) s.recursive_frames -= 1;
    if (f.kind != .let) {
        // A top-level-kind frame leaves nothing readied behind it: every row
        // is decided by its last drain, or settled by `poison`;
        // a merged one handed its queue down first (`Groups.handDown`).
        const q = &s.queues.items[f.queue];
        std.debug.assert(f.queue == s.ready_queue and s.ready.items.len == 0 and q.isEmpty());
        q.live = false;
        q.deferred.clearRetainingCapacity();
        if (s.ready.capacity != 0) s.spare.append(gpa, s.ready) catch s.ready.deinit(gpa);
        s.ready = .empty;
        s.ready_queue = Queue.none;
        // Reused only outside a safety build: in one, the `live` check of
        // `Unify.enqueue` then catches a stale id at full strength.
        if (!std.debug.runtime_safety) s.free_queues.append(gpa, f.queue) catch {};
        if (s.frames.items.len != 0) takeReady(s, s.frame().queue);
    }
    s.retained.giveFrame(gpa, s.frames.items.len, .{ .pool = f.pool, .tries = f.tries });
    f.pool = .empty;
    f.tries = .empty;
    f.deinit(gpa);
    s.obligations.current_queue = if (s.frames.items.len != 0) s.frame().queue else Obligations.no_queue;
}

/// The current queue's `ready` list goes back into its `Queue`, for a frame
/// pushed above it.
fn parkReady(s: *Solve) void {
    if (s.ready_queue == Queue.none) return;
    s.queues.items[s.ready_queue].ready = s.ready;
    s.ready = .empty;
}

/// Queue `q`'s `ready` list becomes the current one.
fn takeReady(s: *Solve, q: u32) void {
    s.ready = s.queues.items[q].ready;
    s.queues.items[q].ready = .empty;
    s.ready_queue = q;
}

// ---------------------------------------------------------------------------
// Step 6: the generality check (§8.3)
// ---------------------------------------------------------------------------

/// §8.3: every rigid of an annotated binding's checked reading must
/// still be a rigid root, and generalised. One message per binding.
pub fn generality(s: *Solve, a: Annotated, top: bool) Error!void {
    const st = s.store();
    s.report.at(a.decl);
    const rigids = s.tree.vars(a.rigids_start, a.rigids_len);
    var reported = false;
    for (rigids, 0..) |r, i| {
        const root = st.find(r);
        switch (st.content(root)) {
            // Already reported where it was poisoned.
            .err => continue,
            .rigid => {},
            else => return s.report.internal(a.annotation, "an annotation's type variable stopped being rigid (checker-v2.md §8.3)"),
        }
        for (rigids[0..i]) |other| {
            if (st.find(other) == root) return s.report.internal(a.annotation, "two type variables of one annotation became one (checker-v2.md §8.3)");
        }
        if (st.rank(root) == TypeStore.generalized) continue;
        // A top-level rigid has nothing to escape into (§8.3): a failure is
        // the compiler's.
        if (top) return s.report.internal(a.annotation, "a top-level annotation's type variable was not generalised (checker-v2.md §8.3)");
        // Every escaped rigid is poisoned, the message said once: a second
        // one kept rigid would report what rides on it.
        if (!reported) {
            reported = true;
            const region = try captureOf(s, root) orelse a.annotation;
            const enclosing = s.cx.bir.symbol(s.cx.bir.decls[a.decl].name);
            try Messages.escape(s.report, region, a.name, enclosing, a.scheme, root);
            // The scheme, so callers are not held to the false promise, and the
            // rigid itself, so what the body tied it to (a lambda parameter, say)
            // adds no second message about `a` outside `g`.
            try s.poison(a.scheme);
        }
        try s.poison(root);
    }
}

/// The first capture since the current frame was pushed whose node is the
/// escaped rigid or reaches it (§7.1).
fn captureOf(s: *Solve, rigid: Var) Error!?Bir.Inst.Index {
    const start = s.frame().captures_start;
    for (s.captures.items[start..]) |c| {
        if (try Walk.reaches(s.store(), &s.stacks, s.cx.gpa, c.v, rigid)) return c.region;
    }
    return null;
}

// ---------------------------------------------------------------------------
// Step 5, at a `let` frame: the value restriction, relaxed (§8.4, amended
// 2026-10-26)
// ---------------------------------------------------------------------------

/// Before `quantify` at a `let` frame of rank `rank`: for every value
/// header (a `let_def` with no parameters whose right-hand side is not a
/// `lambda`, annotated or not, or a `let` pattern) whose right-hand side is
/// EXPANSIVE (`isValue` says no), every young root its type reaches at a
/// non-covariant position (`Walk.nonCovariant`) is not generalised: a flex
/// is lowered with what rides on it to the enclosing rank, as `holdLet`
/// holds a constrained one; a rigid is the annotation's broken promise,
/// reported once per binding as `rigid_mismatch` and poisoned with its
/// scheme, so step 6 does not report it again.
pub fn holdExpansive(s: *Solve, rank: u32, binders: []const u32, annotated: []const u32) Error!void {
    const st = s.store();
    const bir = s.cx.bir;
    const scratch = s.cx.scratch;
    const list = s.cx.types.well_known.list;
    var held: std.ArrayList(Var) = .empty;
    defer held.deinit(scratch);
    for (binders) |i| {
        const b = s.tree.binders.items[i];
        if (!b.header) continue;
        const rhs = valueRhs(bir, b.region) orelse continue;
        if (try isValue(&s.report.env, scratch, rhs)) continue;
        held.clearRetainingCapacity();
        try Walk.nonCovariant(st, scratch, b.v, list, .{ .at_least = rank }, &held);
        // Where a held flex goes: the enclosing frame, a top-level group's or
        // a `let`'s.
        const frames = s.frames.items;
        const to_top = frames.len < 2 or frames[frames.len - 2].kind != .let;
        var reported = false;
        for (held.items) |v| {
            const root = st.find(v);
            if (st.rank(root) < rank) continue;
            switch (st.content(root)) {
                .flex => |flags| {
                    try s.report.made_by_call.append(scratch, .{ .v = root, .binding = b.name, .decl = b.decl, .to_top = to_top });
                    // A constrained root is `holdLet`'s (rule 2), which holds it
                    // the same way and names its method in the hint; it is
                    // recorded all the same, for the top-level check.
                    if (Walk.constraints(flags).count(st) != 0) continue;
                    try Walk.lowerTo(st, &s.stacks, s.cx.gpa, root, rank - 1);
                },
                .rigid => {
                    const a = annotationOf(s, annotated, root) orelse continue;
                    if (!reported) {
                        reported = true;
                        s.report.at(a.decl);
                        try Messages.madeByCall(s.report, a.annotation, a.name, a.scheme, root);
                        try s.poison(a.scheme);
                    }
                    try s.poison(root);
                },
                else => {},
            }
        }
    }
}

/// The right-hand side of a `let` value binding or pattern at `region`, or
/// null for a function binding (parameters, or a `lambda`) and anything
/// that is not a `let` binding.
fn valueRhs(bir: *const Bir, region: Bir.Inst.Index) ?Bir.Inst.Index {
    if (region.int() >= bir.insts.len) return null;
    const data = bir.instData(region);
    const rhs: Bir.Inst.Index = @fromBackingInt(@intCast(data.rhs));
    switch (bir.instTag(region)) {
        .let_def => {
            const def = bir.extraData(@fromBackingInt(@intCast(data.lhs)), Bir.LetDef);
            if (def.params_end != def.params_start) return null;
        },
        .let_pattern => {},
        else => return null,
    }
    if (rhs.int() >= bir.insts.len or bir.instTag(rhs) == .lambda) return null;
    return rhs;
}

/// The frame's annotated binding one of whose rigids is `root`.
fn annotationOf(s: *Solve, annotated: []const u32, root: Var) ?Annotated {
    const st = s.store();
    for (annotated) |i| {
        const a = s.tree.annotated.items[i];
        for (s.tree.vars(a.rigids_start, a.rigids_len)) |r| {
            if (st.find(r) == root) return a;
        }
    }
    return null;
}

/// Whether `inst` is a value by syntax alone (§8.4, amended 2026-10-26):
/// it runs no call when evaluated, so it makes nothing a write could reach.
/// A literal, a reference, a `lambda`, and a tuple, list or record of
/// values, a record update of values, or a field or tuple index read of
/// one, and a call to one of core's four transparent functions —
/// `Js.to` and `Js.from`, compiled to nothing, `Debug.log`, which returns
/// its argument, and `Debug.todo`, which never returns — whose arguments
/// are values. Everything else — any other call, a method call, an
/// operator, a constructor application, an interpolation, `case`, a block,
/// `?`, markup — is expansive. Iterative.
pub fn isValue(env: *const EnvFile.Env, scratch: Allocator, inst: Bir.Inst.Index) Error!bool {
    const bir = env.bir;
    var stack: std.ArrayList(Bir.Inst.Index) = .empty;
    defer stack.deinit(scratch);
    try stack.append(scratch, inst);
    while (stack.pop()) |next| {
        if (next.int() >= bir.insts.len) return false;
        const data = bir.instData(next);
        switch (bir.instTag(next)) {
            .local, .top, .ctor, .ext_value, .ext_ctor, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor => {},
            .int, .float, .char, .string, .unit, .lambda => {},
            // Reported where it was made; a value here adds no message.
            .@"error" => {},
            .tuple, .list => try stack.appendSlice(scratch, bir.extraSlice(Bir.inlineRange(data), Bir.Inst.Index)),
            .record => for (bir.extraSlice(Bir.inlineRange(data), Bir.Field)) |f| try stack.append(scratch, f.value),
            .record_update => {
                try stack.append(scratch, @fromBackingInt(@intCast(data.lhs)));
                for (bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Bir.Field)) |f| try stack.append(scratch, f.value);
            },
            // Not `field_access`: on a nominal receiver `x.m` is the call
            // `M.m x` (static-dispatch-spike.md §1.1).
            .tuple_index => try stack.append(scratch, @fromBackingInt(@intCast(data.lhs))),
            .call => {
                if (!transparent(env, @fromBackingInt(@intCast(data.lhs)))) return false;
                try stack.appendSlice(scratch, bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Bir.Inst.Index));
            },
            else => return false,
        }
    }
    return true;
}
// ---------------------------------------------------------------------------
// Rank adjustment and quantification
// ---------------------------------------------------------------------------

/// Where a variable of one young root sits while ranks are adjusted.
const Entry = struct { v: Var, bucket: u32 };

fn bucketLessThan(_: void, a: Entry, b: Entry) bool {
    return a.bucket < b.bucket;
}

/// Step 2 of §8.1: Elm's `poolToRankTable` + `adjustRank` over `pool`, whose
/// young rank is `young`, lowest ranks first so every rank is computed in
/// one pass. Afterwards a variable's rank says whether it escapes.
///
/// With `compact`, a pool member merged away is dropped from the pool once
/// its root has been walked: every later pass over the pool —
/// occurs from its requirements, rule (a), quantification — skips it
/// anyway, and the checker has no speculation to undo the merge (§7.5). A frame
/// handed down (`Groups.handDown`) keeps its pool whole.
pub fn adjustRanks(
    store: *TypeStore,
    stacks: *Walk.Stacks,
    gpa: Allocator,
    scratch: Allocator,
    list: *std.ArrayList(Var),
    young: u32,
    compact: bool,
) Error!void {
    const pool = list.items;
    const young_mark = store.nextMark();
    const visit_mark = store.nextMark();
    const entries = try scratch.alloc(Entry, pool.len);
    defer scratch.free(entries);
    defer if (compact) {
        var kept: usize = 0;
        for (entries, 0..) |e, i| {
            if (e.v != pool[i]) continue;
            pool[kept] = pool[i];
            kept += 1;
        }
        list.shrinkRetainingCapacity(kept);
    };
    var all_young = true;
    for (pool, entries) |v, *e| {
        const root = store.find(v);
        // An escaped variable is already an outer node: I15 lowered its
        // complete owned closure when attaching or lowering its rank.
        // Mutation sites assert each new/lowered dependency. Its own
        // boundary still walks the set; this one cannot quantify it. It is
        // left unmarked, as an outer node absent from the pool is: at its
        // own bucket it is settled without a walk, and a walk of a lower
        // bucket that reaches it lowers it, and its owned closure with it
        // (`descends`, §39).
        const escaped = store.rank(root) != TypeStore.generalized and store.rank(root) < young and switch (store.content(root)) {
            .flex, .rigid => true,
            else => false,
        };
        if (!escaped) store.setMark(root, young_mark);
        e.* = .{ .v = root, .bucket = @min(store.rank(root), young) };
        all_young = all_young and e.bucket == young;
    }
    // One bucket: pool order is already the sorted order (the common case).
    if (all_young) {
        for (entries) |e| {
            // A root an earlier walk reached is done: its own walk would
            // return its rank and write nothing (`settled`), so it is not
            // entered. Nothing merges during the walks, so `e.v` is
            // still a root.
            if (store.mark(e.v) == visit_mark) continue;
            _ = try adjustRank(store, stacks, gpa, young_mark, visit_mark, young, e.v);
        }
        return;
    }
    // Lowest ranks first. A counting sort by bucket rather than one list per
    // rank: a `let` 200 deep would otherwise allocate 200 lists at every
    // boundary. But a frame nested at demand sits `young` ranks up with a
    // small pool (§10.2), and a count per rank would make a chain of n
    // nested groups cost O(n²): a small pool is sorted instead (stable, as
    // the counting sort is).
    if (young + 2 > 4 * pool.len + 64) {
        std.mem.sort(Entry, entries, {}, bucketLessThan);
        for (entries) |e| {
            if (store.mark(e.v) == visit_mark) continue;
            _ = try adjustRank(store, stacks, gpa, young_mark, visit_mark, e.bucket, e.v);
        }
        return;
    }
    const counts = try scratch.alloc(u32, young + 2);
    defer scratch.free(counts);
    @memset(counts, 0);
    for (entries) |e| counts[e.bucket + 1] += 1;
    for (1..counts.len) |i| counts[i] += counts[i - 1];
    const sorted = try scratch.alloc(Var, pool.len);
    defer scratch.free(sorted);
    const bucket_of = try scratch.alloc(u32, pool.len);
    defer scratch.free(bucket_of);
    for (entries) |e| {
        sorted[counts[e.bucket]] = e.v;
        bucket_of[counts[e.bucket]] = e.bucket;
        counts[e.bucket] += 1;
    }
    for (sorted, bucket_of) |v, bucket| {
        if (store.mark(v) == visit_mark) continue;
        _ = try adjustRank(store, stacks, gpa, young_mark, visit_mark, bucket, v);
    }
}

/// How a node's rank folds its successors' (Elm's `adjustRankContent`): a
/// variable is its group's rank whatever it carries; a
/// function, an alias and a record are the maximum of their successors; an
/// application, a tuple, a unit and `{}` are at least `outermost`.
const Fold = struct { maxes: bool, floor: u32 };

fn foldOf(content: TypeStore.Content, group_rank: u32) Fold {
    return switch (content) {
        .err, .flex, .rigid => .{ .maxes = false, .floor = group_rank },
        .alias => .{ .maxes = true, .floor = 0 },
        .structure => |flat| switch (flat) {
            .unit, .empty_record => .{ .maxes = false, .floor = TypeStore.outermost },
            .func, .record => .{ .maxes = true, .floor = 0 },
            .app, .tuple => .{ .maxes = true, .floor = TypeStore.outermost },
        },
    };
}

const RankFrame = Walk.RankFrame;

/// Elm's `adjustRank` without recursion. A young node is marked `visit`
/// BEFORE its successors are walked, because the graph may be cyclic, and
/// its rank is set to its group's at the same time. Elm reads a cycle's old
/// rank mid-walk, but in Elm a cycle is an infinite type; here every method
/// type rides back to its receiver through `owned` (§4.1), and a receiver
/// reached from a lower bucket than its own would hand its old, higher rank
/// to its method type (§39).
///
/// A node's `owned` successors are pushed onto `stacks.rank_kids` when it is
/// entered, last first, and entered one at a time as they are popped: the
/// same depth-first order as a cursor over `Walk.owned`, without decoding
/// the node's content once per successor. A young leaf with nothing
/// riding on it is answered at once, with no frame (as Elm's `adjustRank`).
fn adjustRank(
    store: *TypeStore,
    stacks: *Walk.Stacks,
    gpa: Allocator,
    young_mark: u32,
    visit_mark: u32,
    group_rank: u32,
    start: Var,
) Error!u32 {
    const frames = &stacks.ranks;
    const kids = &stacks.rank_kids;
    frames.clearRetainingCapacity();
    kids.clearRetainingCapacity();
    var result: u32 = undefined;
    // `enter` returns the rank at once for a node it does not descend into.
    if (try enter(store, stacks, gpa, young_mark, visit_mark, group_rank, start)) |r| return r;
    while (frames.items.len > 0) {
        const top = &frames.items[frames.items.len - 1];
        if (kids.items.len > top.base) {
            const c = lists.pop(kids).?;
            if (try enter(store, stacks, gpa, young_mark, visit_mark, group_rank, c)) |r| {
                const parent = &frames.items[frames.items.len - 1];
                if (parent.maxes) parent.max = @max(parent.max, r);
            }
            continue;
        }
        const done = frames.pop().?;
        store.setRank(done.v, done.max);
        assertOwnedWithin(store, stacks.obligations, done.v);
        result = done.max;
        if (frames.items.len > 0) {
            const parent = &frames.items[frames.items.len - 1];
            if (parent.maxes) parent.max = @max(parent.max, result);
        }
    }
    return result;
}

fn enter(
    store: *TypeStore,
    stacks: *Walk.Stacks,
    gpa: Allocator,
    young_mark: u32,
    visit_mark: u32,
    group_rank: u32,
    v: Var,
) Error!?u32 {
    const root = store.find(v);
    const mark = store.mark(root);
    if (!descends(store, root, mark, young_mark, visit_mark, group_rank)) return settled(store, root, mark, visit_mark, group_rank);
    store.setMark(root, visit_mark);
    // Provisional: an `owned` successor that comes back to this node while it
    // is still being walked reads its group's rank, not its pre-walk one.
    // The frame's pop writes the final rank, which is no higher.
    store.setRank(root, group_rank);
    const content = store.content(root);
    if (isLeaf(content)) return group_rank;
    const fold = foldOf(content, group_rank);
    var max = fold.floor;
    const kids = &stacks.rank_kids;
    const base: u32 = @intCast(kids.items.len);
    var succ: Successor = .{ .store = store, .kids = kids, .gpa = gpa, .young_mark = young_mark, .visit_mark = visit_mark, .group_rank = group_rank, .max = &max, .maxes = fold.maxes };
    try Walk.eachOwned(store, stacks.obligations, root, content, &succ);
    if (kids.items.len == base) {
        store.setRank(root, max);
        assertOwnedWithin(store, stacks.obligations, root);
        return max;
    }
    std.mem.reverse(Var, kids.items[base..]);
    try stacks.ranks.append(gpa, .{ .v = root, .base = base, .max = max, .maxes = fold.maxes });
    return null;
}

/// I15 at a variable the walk just ranked (checker-v2.md §2, §4.5, §7.1):
/// nothing riding on it — a constraint's method type, an open obligation's
/// dependant — outranks it. Every successor was ranked first (or is an
/// ancestor still being walked, whose rank is its group's), and a
/// structure's rank is the maximum of its successors', so comparing each
/// successor's root is the whole closure's check, and the walk stays linear.
/// A young receiver is quantified at this boundary and is exempt in the
/// contract; the check still holds for it, since nothing the walk ranks goes
/// above its group's rank. One already generalised is skipped. Safe builds
/// only.
fn assertOwnedWithin(store: *TypeStore, obligations: ?*const Obligations, root: Var) void {
    if (!std.debug.runtime_safety) return;
    switch (store.content(root)) {
        .flex, .rigid => {},
        else => return,
    }
    const rank = store.rank(root);
    // A generalised receiver's method type may mention outer variables free.
    if (rank == TypeStore.generalized) return;
    const Check = struct {
        store: *TypeStore,
        rank: u32,

        pub fn add(check: *@This(), c: Var) Walk.Error!void {
            const r = check.store.rank(check.store.find(c));
            if (r > check.rank) std.debug.panic("a variable of rank {d} rides on one of rank {d} after rank adjustment (checker-v2.md I15)", .{ r, check.rank });
        }
    };
    var check: Check = .{ .store = store, .rank = rank };
    Walk.eachOwned(store, obligations, root, store.content(root), &check) catch unreachable;
}

/// A young node with no successor to walk: an `err`, or a variable with
/// nothing riding on it. Its rank is its group's (Elm's `adjustRankContent`).
fn isLeaf(content: TypeStore.Content) bool {
    return switch (content) {
        .err => true,
        .flex, .rigid => |flags| Walk.constraints(flags).isEmpty() and flags.obls == .none,
        else => false,
    };
}

/// Whether the walk enters `root` and walks its successors: a young node,
/// and an outer variable that carries requirements and is reached from a
/// bucket lower than its rank. Lowering that variable alone would leave its
/// method types and dependants above it (I15), and an escaped root is
/// never walked at its own bucket, so it is walked here, at the group's
/// rank, as `lowerTo` would walk it (§39).
fn descends(store: *TypeStore, root: Var, mark: u32, young_mark: u32, visit_mark: u32, group_rank: u32) bool {
    if (mark == young_mark) return true;
    if (mark == visit_mark or store.rank(root) <= group_rank) return false;
    const content = store.content(root);
    return switch (content) {
        .flex, .rigid => !isLeaf(content),
        else => false,
    };
}

/// The rank of a node that is not young: one already visited keeps its own
/// (final, or an ancestor's still being walked), an older one is lowered to
/// the group's rank at most.
fn settled(store: *TypeStore, root: Var, mark: u32, visit_mark: u32, group_rank: u32) u32 {
    const rank = store.rank(root);
    if (mark == visit_mark) return rank;
    const min_rank = @min(group_rank, rank);
    store.setMark(root, visit_mark);
    store.setRank(root, min_rank);
    return min_rank;
}

/// One successor of the node `enter` descends into. What can be answered at
/// once is — a node that is not young, and a young leaf — exactly as its own
/// visit would answer it later: neither answer depends on what the walk has
/// seen, so taking it early changes no rank. The rest are pushed, to
/// be entered in order.
const Successor = struct {
    store: *TypeStore,
    kids: *std.ArrayList(Var),
    gpa: Allocator,
    young_mark: u32,
    visit_mark: u32,
    group_rank: u32,
    max: *u32,
    maxes: bool,

    pub inline fn add(s: *Successor, c: Var) Error!void {
        const root = s.store.find(c);
        const mark = s.store.mark(root);
        const rank = if (!descends(s.store, root, mark, s.young_mark, s.visit_mark, s.group_rank))
            settled(s.store, root, mark, s.visit_mark, s.group_rank)
        else if (isLeaf(s.store.content(root))) blk: {
            s.store.setMark(root, s.visit_mark);
            s.store.setRank(root, s.group_rank);
            break :blk s.group_rank;
        } else return lists.add(s.kids, s.gpa, root);
        if (s.maxes) s.max.* = @max(s.max.*, rank);
    }
};

/// Step 5 of §8.1, before `quantify`: every two young nodes of `pool` that are
/// one type — the same head and the same child roots (`Walk.shareHash`) — become
/// one node, children first, so equal subtrees are one node (checker-v2.md
/// §8.4, *amended 2026-11-09*). Instantiation copies a scheme once per use,
/// and a type that holds two uses of one scheme, `( w f, w f )`, would hold two
/// copies: a chain of n such declarations has a type of 2ⁿ nodes, and every
/// walk over it — instantiation, rank adjustment, occurs, the type keys, effect
/// summaries — paid 2ⁿ (#2034). Shared, the scheme is n nodes.
///
/// A variable, an `err` and a function or function-holding application keep
/// their own node: a variable is its identity, and an effect class is keyed
/// by its node (`Effects.carriesContent`). A node on a cycle is not shared.
pub fn share(store: *TypeStore, scratch: Allocator, types: *const Types, pool: []const Var, young: u32) Error!void {
    const cand = store.nextMark();
    var candidates: usize = 0;
    for (pool) |v| {
        const r = store.find(v);
        if (store.rank(r) < young or store.mark(r) == cand) continue;
        switch (store.content(r)) {
            .flex, .rigid, .err => continue,
            .structure => |flat| if (flat == .func) continue,
            .alias => {},
        }
        if (Effects.carriesContent(types, store.content(r))) continue;
        store.setMark(r, cand);
        candidates += 1;
    }
    if (candidates < 2) return;
    const open = store.nextMark();
    const done = store.nextMark();
    const Ctx = struct {
        store: *TypeStore,
        pub fn hash(c: @This(), v: Var) u64 {
            return Walk.shareHash(c.store, v);
        }
        pub fn eql(c: @This(), a: Var, b: Var) bool {
            return Walk.shareEql(c.store, a, b);
        }
    };
    const ctx: Ctx = .{ .store = store };
    var keys: std.HashMapUnmanaged(Var, void, Ctx, std.hash_map.default_max_load_percentage) = .empty;
    defer keys.deinit(scratch);
    try keys.ensureTotalCapacityContext(scratch, @intCast(candidates), ctx);
    const Item = struct { v: Var, expanded: bool };
    var stack: std.ArrayList(Item) = .empty;
    defer stack.deinit(scratch);
    for (pool) |v| {
        const start = store.find(v);
        if (store.mark(start) != cand) continue;
        try stack.append(scratch, .{ .v = start, .expanded = false });
        while (stack.items.len != 0) {
            const top = &stack.items[stack.items.len - 1];
            const r = top.v;
            if (!top.expanded) {
                // Pushed twice, and finished (or entered) since.
                if (store.mark(r) != cand) {
                    _ = stack.pop();
                    continue;
                }
                top.expanded = true;
                store.setMark(r, open);
                var n: u32 = 0;
                while (Walk.child(store, r, n, .structural)) |c| : (n += 1) {
                    const cr = store.find(c);
                    if (store.mark(cr) == cand) try stack.append(scratch, .{ .v = cr, .expanded = false });
                }
                continue;
            }
            _ = stack.pop();
            // Every child is final now, unless it is an ancestor still open.
            var cyclic = false;
            var n: u32 = 0;
            while (Walk.child(store, r, n, .structural)) |c| : (n += 1) {
                if (store.mark(store.find(c)) == open) cyclic = true;
            }
            store.setMark(r, done);
            if (cyclic) continue;
            const gop = keys.getOrPutAssumeCapacityContext(r, ctx);
            if (gop.found_existing) store.share(r, gop.key_ptr.*);
        }
    }
}

/// Step 5 of §8.1: every pool member still at the young rank is quantified;
/// everything below it escaped and joins the pool of the frame at its rank
/// (`frames[rank - 1]`, a frame's rank being its depth). Returns how many
/// were quantified, for the counters. Every quantified variable that still
/// carries obligations is appended to `carriers`, and every quantified flex
/// that carries wanteds to `wanters`, for §8.1 step 7.
pub fn quantify(store: *TypeStore, gpa: Allocator, frames: []Frame, young: u32, carriers: *std.ArrayList(Var), wanters: *std.ArrayList(Var)) Error!u64 {
    const frame = &frames[frames.len - 1];
    var quantified: u64 = 0;
    for (frame.pool.items) |v| {
        if (store.find(v) != v) continue; // merged away: its root is in the pool too
        const rank = store.rank(v);
        if (rank >= young) {
            store.setRank(v, TypeStore.generalized);
            quantified += 1;
            const content = store.content(v);
            switch (content) {
                .flex, .rigid => |flags| {
                    if (flags.obls != .none) try carriers.append(gpa, v);
                    if (content == .flex and !Walk.constraints(flags).isEmpty()) try wanters.append(gpa, v);
                },
                else => {},
            }
            continue;
        }
        // Already quantified (a scheme reached through a merge): nothing to
        // hand down, and no frame of rank 0 exists.
        if (rank == TypeStore.generalized) continue;
        try frames[rank - 1].pool.append(gpa, v);
    }
    frame.pool.clearRetainingCapacity();
    return quantified;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

test "an inner frame's variable bound to an outer one escapes; its own is quantified" {
    var store: TypeStore = .init(testing.allocator);
    defer store.deinit();
    var stacks: Walk.Stacks = .{};
    defer stacks.deinit(testing.allocator);
    var frames = [_]Frame{ .{ .rank = 1 }, .{ .rank = 2 } };
    defer for (&frames) |*f| f.deinit(testing.allocator);

    const outer = try store.freshFlex(1);
    try frames[0].pool.append(testing.allocator, outer);
    // inner = List outer, own = a fresh variable of the inner frame.
    const args = try store.addVars(&.{outer});
    const inner = try store.fresh(.{ .structure = .{ .app = .{ .type = @fromBackingInt(@intCast(0)), .args = args } } }, 2);
    const own = try store.freshFlex(2);
    try frames[1].pool.appendSlice(testing.allocator, &.{ inner, own });

    try adjustRanks(&store, &stacks, testing.allocator, testing.allocator, &frames[1].pool, 2, true);
    try testing.expectEqual(@as(u32, 1), store.rank(inner));
    var carriers: std.ArrayList(Var) = .empty;
    defer carriers.deinit(testing.allocator);
    try testing.expectEqual(@as(u64, 1), try quantify(&store, testing.allocator, &frames, 2, &carriers, &carriers));
    try testing.expectEqual(TypeStore.generalized, store.rank(own));
    // The escaped structure went down to the outer frame's pool.
    try testing.expectEqual(@as(usize, 2), frames[0].pool.items.len);
}

test "rank adjustment walks a type deeper than a recursive walk survives" {
    // On `small_stack`'s few pages, where a walk that recursed per level
    // would overflow at a fraction of `Walk.deep_type`.
    try @import("../small_stack.zig").run(adjustDeepType, .{});
}

fn adjustDeepType() !void {
    var store: TypeStore = .init(testing.allocator);
    defer store.deinit();
    var stacks: Walk.Stacks = .{};
    defer stacks.deinit(testing.allocator);
    var pool: std.ArrayList(Var) = .empty;
    defer pool.deinit(testing.allocator);
    const outer = try store.freshFlex(1);
    var v = outer;
    for (0..Walk.deep_type) |_| {
        const args = try store.addVars(&.{v});
        v = try store.fresh(.{ .structure = .{ .app = .{ .type = @fromBackingInt(@intCast(0)), .args = args } } }, 3);
        try pool.append(testing.allocator, v);
    }
    try adjustRanks(&store, &stacks, testing.allocator, testing.allocator, &pool, 3, true);
    // Every level holds the outer variable, so none of them is young any more.
    try testing.expectEqual(@as(u32, 1), store.rank(v));
}

/// After `Effects.run` (§8.4, amended 2026-10-26): a top-level value with no
/// parameters is not held at its boundary, which has no enclosing rank, and
/// by now its evaluation class is solved. One whose evaluation is not `pure`
/// and whose scheme quantifies a variable at a non-covariant position is
/// `impure_polymorphic_value` — unless what it evaluates to is a value by
/// syntax (`isValue`, after the bindings and statements of its blocks) and
/// no variable a `let` of its body held back (`holdExpansive`,
/// `made_by_call`) was generalised after all, by the declaration or by a
/// `let` function of it: then the evaluation made nothing a write could
/// reach at a quantified type. An annotated declaration's scheme is
/// not the reading its body was checked against, so the held variable is
/// asked for its rank, not looked for in the scheme. Attributed to no declaration, as the
/// `sync` check is: it sets no failure bit P7 or P8 reads.
///
/// An applied function (`ThunkReads.at_read` and a function type: a `where`
/// clause, no parameters, a body that is no `lambda`) is exempt: one whose
/// evaluation is not `pure` keeps no memo and is read through its read
/// entry, so each read evaluates it afresh, at the read's one instance
/// type, and nothing it makes is shared between two reads (checker-v2.md
/// §8.4, amended 2026-12-31; #3429).
pub fn impureValues(e: *Effects, cx: *const Context, report: *Report, decl_scheme: []const Var.Optional) Error!void {
    const bir = cx.bir;
    const st = cx.store;
    const list = cx.types.well_known.list;
    var held: std.ArrayList(Var) = .empty;
    defer held.deinit(cx.scratch);
    for (bir.decls, 0..) |d, i| {
        if (i >= e.eval.len or i >= decl_scheme.len) break;
        const ev = e.eval[i].unwrap() orelse continue;
        const node = e.nodeOf(ev) orelse continue;
        if (e.levelOf(node) == .pure) continue;
        const scheme = decl_scheme[i].unwrap() orelse continue;
        if (i < e.thunk_reads.at_read.len and e.thunk_reads.at_read[i] and TypeStore.paramCount(st, scheme) != 0) continue;
        const body = d.body.unwrap() orelse continue;
        held.clearRetainingCapacity();
        try Walk.nonCovariant(st, cx.scratch, scheme, list, .quantified, &held);
        if (held.items.len == 0) continue;
        var tail = body;
        while (tail.int() < bir.insts.len and bir.instTag(tail) == .let) tail = @fromBackingInt(@intCast(bir.instData(tail).rhs));
        if (try isValue(&report.env, cx.scratch, tail)) held: {
            for (report.made_by_call.items) |m| {
                if (m.decl != @as(u32, @intCast(i)) or !m.to_top) continue;
                const root = st.find(m.v);
                if (st.rank(root) != TypeStore.generalized) continue;
                // The declaration's own quantifier: in its scheme, or a rigid of
                // the reading an annotated body was checked against. A `number`
                // nothing fixed is quantified too, in no type.
                if (st.content(root) == .rigid or try reaches(st, cx.scratch, scheme, root)) break :held;
            }
            continue;
        }
        // The message names a variable of the scheme it prints: an annotated
        // declaration's held variable is its checked reading's, not the
        // scheme's.
        report.at(null);
        try Messages.impurePolymorphicValue(report, body, d.name_token, bir.symbol(d.name), scheme, held.items[0]);
    }
}

/// Whether `callee` names `Js.to`, `Js.from`, `Debug.log` or `Debug.todo`
/// of core (`isValue`): a call to one makes nothing its arguments did not.
fn transparent(env: *const EnvFile.Env, callee: Bir.Inst.Index) bool {
    const bir = env.bir;
    if (callee.int() >= bir.insts.len or bir.instTag(callee) != .ext_value) return false;
    const data = bir.instData(callee);
    const module: Graph.Index = @fromBackingInt(@intCast(data.lhs));
    if (env.graph.modulePackage(module) != .core) return false;
    const iface = env.iface(module);
    if (data.rhs >= iface.values.len) return false;
    const name = env.interner.slice(iface.symbols[@backingInt(iface.values[data.rhs].name)]);
    const module_name = env.interner.slice(env.graph.moduleName(module));
    if (std.mem.eql(u8, module_name, "Js")) return std.mem.eql(u8, name, "to") or std.mem.eql(u8, name, "from") or std.mem.eql(u8, name, "fromSuspending");
    if (std.mem.eql(u8, module_name, "Debug")) return std.mem.eql(u8, name, "log") or std.mem.eql(u8, name, "todo");
    return false;
}

/// Whether `target`'s root is reachable from `from` by structural
/// successors. Error path and the top-level check only.
fn reaches(st: *TypeStore, scratch: Allocator, from: Var, target: Var) Error!bool {
    const want = st.find(target);
    const seen = st.nextMark();
    var stack: std.ArrayList(Var) = .empty;
    defer stack.deinit(scratch);
    try stack.append(scratch, from);
    while (stack.pop()) |v| {
        const root = st.find(v);
        if (root == want) return true;
        if (st.mark(root) == seen) continue;
        st.setMark(root, seen);
        var n: u32 = 0;
        while (Walk.child(st, root, n, .structural)) |c| : (n += 1) try stack.append(scratch, c);
    }
    return false;
}
