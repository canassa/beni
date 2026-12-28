//! The ownership checker: a module's report as `dump --stage=ownership` prints it
//! (`ownership-kernel.md` §8): its verdict lines, its own lines (`summary`,
//! `limit`, a false word), and the count of its limits. `Enforce.writeReport`
//! prints the counts and the totals; `writeLine` prints one verdict line.

const std = @import("std");
const Facts = @import("Facts.zig");
const Line = Facts.Line;

pub const Error = std.Io.Writer.Error;

/// One module's report.
pub const Module = struct {
    module: u32,
    checked: bool = true,
    lines: []const Line = &.{},
    /// The module's own lines (`summary …`, `limit …`), printed as they are.
    others: []const []const u8 = &.{},
    limits: u32 = 0,
};

/// A module's report kept past the run that made it, its strings its own:
/// the session check's report, which `dump --stage=ownership` prints
/// instead of checking the module again (#1193).
pub const Kept = struct {
    arena: std.heap.ArenaAllocator,
    report: Module,

    pub fn of(gpa: std.mem.Allocator, r: Module) std.mem.Allocator.Error!*Kept {
        const k = try gpa.create(Kept);
        k.* = .{ .arena = .init(gpa), .report = r };
        errdefer k.deinit(gpa);
        const a = k.arena.allocator();
        const lines = try a.alloc(Line, r.lines.len);
        for (lines, r.lines) |*to, from| {
            to.* = from;
            to.op = try a.dupe(u8, from.op);
            to.base = try a.dupe(u8, from.base);
            to.detail = try a.dupe(u8, from.detail);
        }
        const others = try a.alloc([]const u8, r.others.len);
        for (others, r.others) |*to, from| to.* = try a.dupe(u8, from);
        k.report.lines = lines;
        k.report.others = others;
        return k;
    }

    pub fn deinit(k: *Kept, gpa: std.mem.Allocator) void {
        k.arena.deinit();
        gpa.destroy(k);
    }
};

pub fn writeLine(w: *std.Io.Writer, l: Line) Error!void {
    try w.print("  {d}:{d} {s} {s}: ", .{ l.position.line, l.position.col, l.op, l.base });
    if (l.refused) try w.print("rejected {s}", .{Facts.causeText(l.cause)}) else try w.print("accepted {s}", .{Facts.acceptText(l.accepted)});
    if (l.refused and l.detail.len != 0) try w.print(": {s}", .{l.detail});
    if (l.approx) try w.writeAll(" (approx)");
    try w.writeByte('\n');
}
