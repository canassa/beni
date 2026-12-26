//! L11: the lowering channel (`docs/design/ownership-v2.md` §3.7, R-1.12),
//! its list half: per module a *clean* bit and, per accepted list write, its
//! instruction and kind. Rows hold only BIR identities (instruction indices
//! of the module), never a session id, so the table means the same to any
//! lowering of the same BIR.
//!
//! Two readers, two questions. The list sanitiser (§7.3, `--sanitize-lists`)
//! wraps every write the table lists: it judges verdicts, so it follows each
//! accepted write, in a module whose other declarations v2 has not built as
//! well, and says whether the verdict rests on callers v2 did not all check.
//! S8b's in-place lowering stores a write only when its module and every
//! module that calls it, directly or not, are `clean` (R-1.12: checked
//! whole, no limit, every write accepted; §7.3, §8 S8b): a `param` verdict
//! is a condition on the callers. A refused or exhausted module publishes
//! no write (§2.8, *Record lowering boundary*).
//!
//! A third reader is the markup tree (`js/MarkupTree.zig`, `movedLets`):
//! `demands`, the instruction of every accepted demand, of any kind. A
//! `let` that a root takes is evaluated where the root is, so the tree
//! moves none past code that may write in place (`browser-inline.md` §8.2,
//! amended 2026-12-25).
//!
//! The record half (written fields, hoisted reads) is S5's. The table has
//! no wire format: the checker rebuilds it from a module's block (`Block.zig`).
//!
//! Obligations kept here: none (data).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Facts = @import("Facts.zig");

/// The channel's format version (§3.7: versioned, outside the interface
/// hash). 2: v1's `Hoists` was 1. 3: `Table.demands`.
pub const format_version: u32 = 3;

/// One accepted list write: the demand's instruction, its kind (a writer
/// call, a construction's spread, a `++`), and whether its verdict is a
/// condition on the declaration's callers (every ground but `fresh`; `call`
/// is a write of a label's answer, which each caller discharges as a need,
/// §2.11.3): then it is sound only where every caller was checked.
pub const Write = struct {
    inst: u32,
    kind: Facts.DemandKind,
    callers: bool = false,
};

/// Whether a verdict accepted on ground `a` rests on the callers.
pub fn reliesOnCallers(a: Facts.Verdict.Accepted) bool {
    return a != .fresh;
}

pub const Table = struct {
    /// R-1.12's clean bit: every declaration checked, no limit, every write
    /// accepted. What S8b's stores need; the sanitiser does not read it.
    clean: bool = false,
    /// The accepted list writes, by instruction, ascending, each once.
    writes: []const Write = &.{},
    /// The instruction of every accepted demand, of any kind — a write
    /// above, a call whose callee writes what it is handed (`callsite`), a
    /// record update, a deep demand — ascending, each once: each place
    /// where the module's code may write a value in place. Empty where
    /// `writes` is: a refused or limited module writes nothing in place.
    demands: []const u32 = &.{},

    pub const empty: Table = .{};

    pub fn deinit(t: *Table, gpa: Allocator) void {
        gpa.free(t.writes);
        gpa.free(t.demands);
        t.* = .empty;
    }

    pub fn clone(t: Table, gpa: Allocator) Allocator.Error!Table {
        const writes = try gpa.dupe(Write, t.writes);
        errdefer gpa.free(writes);
        return .{ .clean = t.clean, .writes = writes, .demands = try gpa.dupe(u32, t.demands) };
    }

    /// Whether the write at instruction `inst` is one the checker accepted.
    pub fn accepted(t: Table, inst: u32) bool {
        return t.find(inst) != null;
    }

    /// The accepted write at instruction `inst`, or null.
    pub fn find(t: Table, inst: u32) ?Write {
        var lo: usize = 0;
        var hi = t.writes.len;
        while (lo < hi) {
            const mid = lo + (hi - lo) / 2;
            if (t.writes[mid].inst < inst) lo = mid + 1 else hi = mid;
        }
        return if (lo < t.writes.len and t.writes[lo].inst == inst) t.writes[lo] else null;
    }
};

/// Whether a demand of kind `k` is a list write the lowering wraps or
/// stores: a writer call, a spread chain's construction, a `++`. A record
/// update is S5's, a deep demand (a send, a consumed argument, a focus)
/// writes nothing at its own instruction.
pub fn isListWrite(k: Facts.DemandKind) bool {
    return k == .writer or k == .construction or k == .append;
}

/// A module's table, built from its verdicts in any order.
pub const Builder = struct {
    writes: std.ArrayList(Write) = .empty,
    demands: std.ArrayList(u32) = .empty,
    refused: bool = false,
    unchecked: bool = false,

    /// A demand's verdict at instruction `inst`.
    pub fn add(b: *Builder, scratch: Allocator, inst: u32, kind: Facts.DemandKind, refused: bool, callers: bool) Allocator.Error!void {
        if (refused) {
            b.refused = true;
            return;
        }
        try b.demands.append(scratch, inst);
        // A record update is the checker's oracle's (`Lower.Input.records_checked`): the
        // lowering reads it only there.
        if (isListWrite(kind) or kind == .update) try b.writes.append(scratch, .{ .inst = inst, .kind = kind, .callers = callers });
    }

    /// The table, in `gpa` (the rows were in `scratch`); `limited` when the
    /// module reached a limit.
    /// A refused or limited module publishes no write.
    pub fn finish(b: *Builder, scratch: Allocator, gpa: Allocator, limited: bool) Allocator.Error!Table {
        defer b.writes.deinit(scratch);
        defer b.demands.deinit(scratch);
        if (b.refused or limited) return .empty;
        const items = b.writes.items;
        std.mem.sort(Write, items, {}, struct {
            fn lessThan(_: void, x: Write, y: Write) bool {
                return x.inst < y.inst or (x.inst == y.inst and @backingInt(x.kind) < @backingInt(y.kind));
            }
        }.lessThan);
        var n: usize = 0;
        for (items) |w| {
            if (n != 0 and items[n - 1].inst == w.inst) {
                items[n - 1].callers = items[n - 1].callers or w.callers;
                continue;
            }
            items[n] = w;
            n += 1;
        }
        const demands = b.demands.items;
        std.mem.sort(u32, demands, {}, std.sort.asc(u32));
        var k: usize = 0;
        for (demands) |d| {
            if (k != 0 and demands[k - 1] == d) continue;
            demands[k] = d;
            k += 1;
        }
        const writes = try gpa.dupe(Write, items[0..n]);
        errdefer gpa.free(writes);
        return .{ .clean = !b.unchecked, .writes = writes, .demands = try gpa.dupe(u32, demands[0..k]) };
    }
};

const testing = std.testing;

test "a refused or limited module publishes no write; an accepted one its writes, each once, by instruction" {
    const gpa = testing.allocator;
    var b: Builder = .{};
    try b.add(gpa, 9, .writer, false, false);
    try b.add(gpa, 3, .append, false, true);
    try b.add(gpa, 9, .writer, false, true);
    try b.add(gpa, 5, .update, false, false);
    var t = try b.finish(gpa, gpa, false);
    defer t.deinit(gpa);
    try testing.expect(t.clean);
    // A record update is listed too: the checker's oracle reads it (research report 142).
    try testing.expectEqual(@as(usize, 3), t.writes.len);
    try testing.expect(t.accepted(3) and t.accepted(9) and t.find(5).?.kind == .update);
    try testing.expect(!t.accepted(4));
    // One instruction twice: it rests on the callers when either verdict does.
    try testing.expect(t.find(9).?.callers and t.find(3).?.callers);
    // Every demand's instruction, each once, whatever its kind.
    try testing.expectEqualSlices(u32, &.{ 3, 5, 9 }, t.demands);
    var c: Builder = .{};
    try c.add(gpa, 7, .callsite, false, false);
    try c.add(gpa, 2, .writer, false, false);
    try c.add(gpa, 7, .send, false, false);
    var calls = try c.finish(gpa, gpa, false);
    defer calls.deinit(gpa);
    try testing.expectEqualSlices(u32, &.{ 2, 7 }, calls.demands);
    try testing.expect(calls.writes.len == 1 and !calls.accepted(7));

    var r: Builder = .{};
    try r.add(gpa, 1, .writer, false, false);
    try r.add(gpa, 2, .writer, true, false);
    var none = try r.finish(gpa, gpa, false);
    try testing.expect(!none.clean and none.writes.len == 0 and none.demands.len == 0);
    none.deinit(gpa);

    var u: Builder = .{ .unchecked = true };
    try u.add(gpa, 1, .construction, false, false);
    var partial = try u.finish(gpa, gpa, false);
    defer partial.deinit(gpa);
    try testing.expect(!partial.clean and partial.accepted(1));

    var l: Builder = .{};
    try l.add(gpa, 1, .writer, false, false);
    var limited = try l.finish(gpa, gpa, true);
    try testing.expect(limited.writes.len == 0 and limited.demands.len == 0);
    limited.deinit(gpa);
}
