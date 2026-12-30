//! The references of a module that may read a thunk: a top-level value
//! that takes evidence and is no function (`Convention`). Its body runs at
//! the read, so the read calls what the body calls
//! (transparent-effects-proposal.md §14.3 rule 1, amended 2026-12-30).
//! The generator notes each one (`add`), the solve marks the ones that take
//! evidence (`Solve.thunkRead`), and `Effects.run` joins each live one's
//! evaluation class (`join`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Effects = @import("Effects.zig");
const TypeStore = @import("TypeStore.zig");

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
    /// An imported thunk whose evaluation class is above `pure`
    /// (`Interface.Scheme.eval_impure`).
    impure: bool = false,
};

items: std.ArrayList(Read) = .empty,
/// By instruction, the index of its read in `items`, or `none`. Allocated
/// at the first read, so a module with none pays nothing.
at: []u32 = &.{},

const none = std.math.maxInt(u32);

pub fn deinit(t: *ThunkReads, gpa: Allocator) void {
    t.items.deinit(gpa);
    gpa.free(t.at);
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

/// Each live read calls its thunk's evaluation class: an own thunk's, or
/// for an imported one whose class is above `pure` a class of its own
/// seeded `impure` (only that bit is published).
pub fn join(t: *const ThunkReads, e: *Effects) Allocator.Error!void {
    for (t.items.items) |r| {
        if (!r.live) continue;
        if (r.target == Effects.none and !r.impure) continue;
        const callee: Effects.Var = if (r.target != Effects.none) (if (r.target < e.eval.len) e.eval[r.target].unwrap() else null) orelse continue else blk: {
            const v = try e.store.fresh(.{ .flex = .{} }, TypeStore.generalized);
            try e.seed(v, .impure);
            break :blk v;
        };
        try e.call(callee, r.ambient, .{ .call = r.inst, .ambient = r.ambient_site });
    }
}
