//! The references of a module that may read a value whose body runs at its
//! read: a top-level value with no parameters that takes evidence and whose
//! body is not a `lambda`, a `thunk` or an `applied` function (`Convention`).
//! Its body runs at the read, once per evidence (`Lower.memoArrow`), so the
//! read calls what the body calls (transparent-effects-proposal.md §14.3
//! rule 1, amended 2026-12-30). The generator notes each one (`add`), the
//! solve marks the ones that take evidence (`Solve.thunkRead`), and
//! `Effects.run` joins each live one's evaluation class (`join`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Effects = @import("Effects.zig");
const TypeStore = @import("TypeStore.zig");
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
    /// For an `applied` function, the read's type: its body runs at the
    /// first call of that function, so the class of that type calls what the
    /// body calls too.
    copy: Effects.Var.Optional = .none,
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

const none = std.math.maxInt(u32);

pub fn deinit(t: *ThunkReads, gpa: Allocator) void {
    t.items.deinit(gpa);
    gpa.free(t.at);
    gpa.free(t.at_read);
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

/// Whether own declaration `decl`'s body runs at its read.
pub fn runsAtRead(e: *const Effects, decl: u32) bool {
    return decl < e.thunk_reads.at_read.len and e.thunk_reads.at_read[decl];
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

/// The read at instruction `inst`, if one was noted.
pub fn get(t: *ThunkReads, inst: u32) ?*Read {
    if (inst >= t.at.len or t.at[inst] == none) return null;
    return &t.items.items[t.at[inst]];
}

/// Before the first solve: each live read of an imported value calls a
/// class of its own seeded at the published level, where that is above
/// `pure` (only the level is published).
pub fn join(t: *const ThunkReads, e: *Effects) Allocator.Error!void {
    for (t.items.items) |r| {
        if (!r.live or r.target != Effects.none or r.level == .pure) continue;
        try seedCall(e, r, r.level);
    }
}

/// After a solve: each live read of an own value calls a class of its own
/// seeded at the level the solve gave the value's evaluation class, where
/// that rose above what the read was seeded at. Not the class itself: it
/// flows from the scheme's generic method classes, so a demand of one
/// reader would reach the scheme and every other reader (§14.3 rule 3,
/// amended 2026-12-30); the read's own copies of the methods joined at the
/// solve (`Solve.thunkRead`). Whether any rose, so `run` solves again.
pub fn seedOwn(t: *ThunkReads, e: *Effects) Allocator.Error!bool {
    var rose = false;
    for (t.items.items) |*r| {
        if (!r.live or r.target == Effects.none or r.target >= e.eval.len) continue;
        const v = e.eval[r.target].unwrap() orelse continue;
        const node = e.nodeOf(v) orelse continue;
        const now = e.solved.level.items[node];
        if (@intFromEnum(now) <= @intFromEnum(r.level)) continue;
        r.level = now;
        try seedCall(e, r.*, now);
        rose = true;
    }
    return rose;
}

fn seedCall(e: *Effects, r: Read, at: Level) Allocator.Error!void {
    const v = try e.store.fresh(.{ .flex = .{} }, TypeStore.generalized);
    try e.seed(v, at);
    const site: Effects.Site = .{ .call = r.inst, .ambient = r.ambient_site };
    try e.call(v, r.ambient, site);
    if (r.copy.unwrap()) |c| try e.call(v, c, site);
}
