//! The references of a module that may read a value whose body runs at its
//! read: a top-level value with no parameters that takes evidence and whose
//! body is not a `lambda`, a `thunk` or an `applied` function (`Convention`).
//! Its body runs at the read (once per evidence where `memo` keeps its value,
//! `Lower.memoArrow`), so the read calls what the body calls, in the code
//! the read is in: an applied function is read through its read entry
//! (`Convention.read`), and the closure the read answers runs no more of
//! the body (transparent-effects-proposal.md §14.3 rule 1, amended
//! 2026-12-30 and 2026-12-31; #3429). The generator notes each one (`add`), the
//! solve marks the ones that take evidence (`Solve.thunkRead`), and
//! `Effects.run` joins each live one's evaluation class (`join`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Effects = @import("Effects.zig");
const TypeStore = @import("TypeStore.zig");
const Evidence = @import("Evidence.zig");
const Interface = @import("../resolve/Interface.zig");
const Walk = @import("Walk.zig");
const Level = Effects.Level;

const ThunkReads = @This();

pub const Read = struct {
    inst: u32,
    /// Own declaration, or `Effects.none` for an imported one.
    target: u32,
    /// The class of the code the read is in, and its site.
    ambient: Effects.Var,
    ambient_site: u32,
    /// The solve found the read takes evidence.
    live: bool = false,
    /// The read's copy of each method it hands the value, in evidence order:
    /// `methods[methods_start..][0..methods_len]`.
    methods_start: u32 = 0,
    methods_len: u32 = 0,
    /// The methods the value's evaluation calls, one bit each by evidence
    /// position, and the ones joined so far (`joinMethods`).
    called: u64 = 0,
    joined: u64 = 0,
    /// An imported value's published evaluation level
    /// (`Interface.Scheme.eval_level`), or the level an own read was last
    /// seeded at (`seedOwn`); `pure` joins nothing.
    level: Level = .pure,
};

items: std.ArrayList(Read) = .empty,
/// By instruction, the index of its read in `items`, or `none`. Allocated
/// at the first read, so a module with none pays nothing.
at: []u32 = &.{},
/// Per own declaration, whether its body runs at its read (`Effects.Input.at_read`).
at_read: []bool = &.{},
/// Per own declaration whose body runs at its read, the methods its
/// evaluation calls, as the last solve left them (`calledMask`).
called: []u64 = &.{},
/// The reads' method copies (`Read.methods_start`).
methods: std.ArrayList(Effects.Var) = .empty,
/// Per own declaration, whether a read of it can be seen (`Module.zig`'s
/// `fresh`), set after the solve; published as `Interface.Scheme.fresh_read`.
fresh: []bool = &.{},

const none = std.math.maxInt(u32);

pub fn deinit(t: *ThunkReads, gpa: Allocator) void {
    t.items.deinit(gpa);
    gpa.free(t.at);
    gpa.free(t.at_read);
    gpa.free(t.called);
    gpa.free(t.fresh);
    t.methods.deinit(gpa);
}

/// The level an importer reads of own declaration `decl`: its evaluation
/// class's, as the last solve left it, where its body runs at its read, and
/// `pure` for every other declaration, so no other interface changes.
pub fn level(e: *Effects, decl: u32) Level {
    if (decl >= e.thunk_reads.at_read.len or !e.thunk_reads.at_read[decl]) return .pure;
    if (decl >= e.eval.len) return .pure;
    const v = e.eval[decl].unwrap() orelse return .pure;
    const node = e.nodeOf(v) orelse return .pure;
    return e.solved.level.items[node];
}

/// The methods own declaration `decl`'s evaluation calls, as published:
/// the first 16 (`Interface.Scheme.eval_methods`).
pub fn publishedMethods(e: *const Effects, decl: u32) u16 {
    if (decl >= e.thunk_reads.called.len) return 0;
    return @truncate(e.thunk_reads.called[decl]);
}

/// Whether a read of own declaration `decl` does anything, as published:
/// its body runs at its read and the body's level is above `pure` or it
/// calls a method. Not the body's shape, so `h = maxOf`, a lambda and a
/// block that ends in `maxOf` publish the same interface.
pub fn runsAtRead(e: *Effects, decl: u32) bool {
    if (decl >= e.thunk_reads.at_read.len or !e.thunk_reads.at_read[decl]) return false;
    if (decl < e.thunk_reads.called.len and e.thunk_reads.called[decl] != 0) return true;
    return level(e, decl) != .pure;
}

/// Whether a read of own declaration `decl` can be seen, as published
/// (`Interface.Scheme.fresh_read`).
pub fn freshRead(e: *const Effects, decl: u32) bool {
    return decl < e.thunk_reads.fresh.len and e.thunk_reads.fresh[decl];
}

/// Note `read`, of a module of `insts` instructions.
pub fn add(t: *ThunkReads, gpa: Allocator, insts: usize, read: Read) Allocator.Error!void {
    if (t.at.len == 0) {
        t.at = try gpa.alloc(u32, insts);
        @memset(t.at, none);
    }
    t.at[read.inst] = @intCast(t.items.items.len);
    try t.items.append(gpa, read);
}

/// Note a read that no reference wrote: wanted `w`, answered by a value
/// whose body runs at its read — an own declaration of `at_read` (`top`, or
/// `group_call` for a member in flight, whose evidence is the member's own)
/// or an import that publishes `runs_at_read`. A method call, an operator, a
/// derived `eq` or `compare` and evidence that name such a value read it and
/// then call it at each call of the method (`Convention.read`), so the body
/// runs where the wanted's method type is called: the read's ambient is that
/// type, not the code around the use, and its methods are the answer's
/// copies of the ones it hands the value, in evidence order. A method call
/// and an operator call the type where they are; a derived answer's argument
/// flows into the derived method type; evidence is called where the callee
/// calls its `where` method (transparent-effects-proposal.md §14.3 rule 1,
/// amended 2026-12-31; #3438). Not indexed by instruction, since no solve
/// looks it up, and live from the start.
pub fn answer(e: *Effects, interfaces: []const Interface, evidence: *const Evidence, at_read: []const bool, w: Evidence.Wanted, ans: Evidence.Answer) Allocator.Error!void {
    var r: Read = .{ .inst = @backingInt(w.origin), .target = Effects.none, .ambient = w.method_type, .ambient_site = Effects.none, .live = true };
    var args: Evidence.Range = .{};
    switch (ans) {
        .top => |a| {
            if (a.decl >= at_read.len or !at_read[a.decl]) return;
            r.target = a.decl;
            args = a.args;
        },
        .group_call => |d| {
            if (d >= at_read.len or !at_read[d]) return;
            r.target = d;
        },
        .ext => |a| {
            if (a.module.int() >= interfaces.len) return;
            const iface = &interfaces[a.module.int()];
            if (@backingInt(a.value) >= iface.values.len) return;
            const index = iface.values[@backingInt(a.value)].scheme;
            if (index == .none or @backingInt(index) >= iface.schemes.len) return;
            const row = iface.scheme(index);
            if (!row.runs_at_read) return;
            r.level = @fromBackingInt(@intCast(row.eval_level));
            r.called = @as(u64, row.eval_methods) | ~@as(u64, 0xffff);
            args = a.args;
        },
        else => return,
    }
    const t = &e.thunk_reads;
    const subs = evidence.argsOf(args);
    r.methods_start = @intCast(t.methods.items.len);
    r.methods_len = @intCast(subs.len);
    for (subs) |sub| try t.methods.append(e.gpa, evidence.get(sub).method_type);
    try t.items.append(e.gpa, r);
}

/// The read at instruction `inst`, if one was noted.
pub fn get(t: *ThunkReads, inst: u32) ?*Read {
    if (inst >= t.at.len or t.at[inst] == none) return null;
    return &t.items.items[t.at[inst]];
}

/// Before the first solve: each live read of an imported value calls a
/// class of its own seeded at the published level, where that is above
/// `pure`, and its copies of the methods the published mask names.
pub fn join(t: *ThunkReads, e: *Effects) Allocator.Error!void {
    for (t.items.items) |*r| {
        if (!r.live or r.target != Effects.none) continue;
        if (r.level != .pure) try seedCall(e, r.*, r.level);
        _ = try joinMethods(t, e, r);
    }
}

/// After a solve: each live read of an own value calls a class of its own
/// seeded at the level the solve gave the value's evaluation class, where
/// that rose above what the read was seeded at. Not the class itself: it
/// flows from the scheme's generic method classes, so a demand of one
/// reader would reach the scheme and every other reader (§14.3 rule 3,
/// amended 2026-12-30); the read's own copies of the methods joined at the
/// solve (`Solve.thunkRead`). Whether any rose, so `run` solves again.
pub fn seedOwn(t: *ThunkReads, e: *Effects, in: Effects.Input) Allocator.Error!bool {
    if (t.called.len != t.at_read.len) {
        e.gpa.free(t.called);
        t.called = try e.gpa.alloc(u64, t.at_read.len);
    }
    for (t.at_read, t.called, 0..) |at, *c, d| {
        c.* = if (at and d < in.decl_scheme.len) try calledMask(e, d, in.decl_scheme[d], in.scratch) else 0;
    }
    var rose = false;
    for (t.items.items) |*r| {
        if (!r.live or r.target == Effects.none or r.target >= e.eval.len) continue;
        r.called = if (r.target < t.called.len) t.called[r.target] else all;
        if (try joinMethods(t, e, r)) rose = true;
        const v = e.eval[r.target].unwrap() orelse continue;
        const node = e.nodeOf(v) orelse continue;
        const now = e.solved.level.items[node];
        if (@backingInt(now) <= @backingInt(r.level)) continue;
        r.level = now;
        try seedCall(e, r.*, now);
        rose = true;
    }
    return rose;
}

const all = std.math.maxInt(u64);

/// Join the read's copies of the methods its value's evaluation calls, and
/// not yet joined, into what runs the body: the code around the read, for
/// a thunk and for an applied function alike (§14.3 rule 1, amended
/// 2026-12-31). Each must not suspend: a read has no suspendable form (§15.2 item 7, amended 2026-12-30). A
/// method the body only hands on, in a returned lambda or a list, is
/// called where that is called, through the read's type. Past 64 methods
/// every one counts as called. Whether any was joined.
fn joinMethods(t: *ThunkReads, e: *Effects, r: *Read) Allocator.Error!bool {
    const len = r.methods_len;
    const want: u64 = if (len >= 64) all else r.called & ((@as(u64, 1) << @intCast(len)) - 1);
    const new = want & ~r.joined;
    if (new == 0) return false;
    r.joined |= new;
    const site: Effects.Site = .{ .call = r.inst, .ambient = r.ambient_site };
    for (t.methods.items[r.methods_start..][0..len], 0..) |m, i| {
        if (i < 64 and new & (@as(u64, 1) << @intCast(i)) == 0) continue;
        if (i >= 64 and r.joined != all) continue;
        try e.call(m, r.ambient, site);
        try e.demand(.{ .v = m, .kind = .read, .site = r.inst, .decl = r.target });
    }
    if (len >= 64) r.joined = all;
    return true;
}

/// The `where` methods of own declaration `decl` whose class reaches its
/// evaluation class in the last solve: what its body calls when it runs,
/// one bit each by evidence position. Past 64, every one.
pub fn calledMask(e: *Effects, decl: usize, scheme_opt: Effects.Var.Optional, scratch: Allocator) Allocator.Error!u64 {
    const scheme = scheme_opt.unwrap() orelse return 0;
    if (decl >= e.eval.len) return 0;
    const ev = e.eval[decl].unwrap() orelse return 0;
    const target = e.nodeOf(ev) orelse return 0;
    var reqs: std.ArrayList(Evidence.Requirement) = .empty;
    defer reqs.deinit(scratch);
    try Evidence.requirements(e.store, e.interner, scheme, scratch, &reqs);
    if (reqs.items.len > 64) return all;
    const s = &e.solved;
    s.nextEpoch();
    var work: std.ArrayList(u32) = .empty;
    defer work.deinit(scratch);
    for (reqs.items, 0..) |q, i| {
        const m = Walk.constraints(e.store.flagsOf(q.root)).at(e.store, q.index).fn_var;
        const nd = e.nodeOf(m) orelse continue;
        const x = s.find(nd);
        s.orMask(x, @as(u64, 1) << @intCast(i));
        try work.append(scratch, x);
    }
    while (work.pop()) |x| {
        const bits = s.maskOf(x);
        var at = s.head.items[x];
        while (at != none) : (at = s.next.items[at]) {
            if (s.origin.items[at] == Effects.realm_origin) continue;
            const y = s.find(s.to.items[at]);
            if (s.maskOf(y) | bits == s.maskOf(y)) continue;
            s.orMask(y, bits);
            try work.append(scratch, y);
        }
    }
    return s.maskOf(s.find(target));
}

fn seedCall(e: *Effects, r: Read, at: Level) Allocator.Error!void {
    const v = try e.store.fresh(.{ .flex = .{} }, TypeStore.generalized);
    try e.seed(v, at);
    const site: Effects.Site = .{ .call = r.inst, .ambient = r.ambient_site };
    try e.call(v, r.ambient, site);
}
