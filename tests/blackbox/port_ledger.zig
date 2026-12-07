//! The port ledger's check (`plans/966-port.md` §4, slice C0; the format is
//! `tests/corpus/README.md`, *The port ledger*).
//!
//! `tests/corpus/browser/ported.txt` holds one line for every page and every
//! fixture or registry that names `browser` or `browser-tea`, the two
//! platforms #966 retires, so that deleting them (F2) is blocked until each
//! line says where its page went. The corpus walker works out which items
//! those are (`corpus_test.zig`, `portLedger`) and hands them to `verify`,
//! which holds the rules that do not need the corpus: each line is
//! `<key> | <state> | <status> <reference>`, and the check fails on
//!
//!   - an item with no line (a new page or fixture on an old platform needs
//!     its line the day it lands);
//!   - a line that names nothing (a deleted or misspelled path);
//!   - a line with no state, no status or no reference, or a status other
//!     than `moved`, `blocked` or `retired`;
//!   - `moved` with a target that does not exist, or is not a `browser-inline`
//!     fixture (a path with an `inline` directory in it);
//!   - `blocked` with a slice the plan does not have (a slice id in the first
//!     column of one of its tables);
//!   - `retired` with a reference that names no decision (`Q<n>` of the plan)
//!     and no section (a `§`);
//!   - a key twice.
//!
//! Every problem is printed with its line, then the check fails.

const std = @import("std");
const Io = std.Io;

pub const Input = struct {
    /// The ledger's own path, for the report.
    ledger_path: []const u8,
    ledger: []const u8,
    plan: []const u8,
    /// The directory a key's path is relative to (`tests/`).
    parent: []const u8,
    /// The keys of the items that need a line: paths relative to `parent`
    /// with the `.beni` of a single-file fixture left off.
    items: []const []const u8,
};

pub const Status = enum { moved, blocked, retired };

/// The slice ids of the plan: the first cell of every table row, split at
/// commas, a range `A1–A8` written out. A cell that is not an id (`E-inline`,
/// a heading) is none.
pub fn sliceIds(arena: std.mem.Allocator, plan: []const u8) !std.StringHashMapUnmanaged(void) {
    var ids: std.StringHashMapUnmanaged(void) = .empty;
    var lines = std.mem.splitScalar(u8, plan, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "| ")) continue;
        const rest = line[2..];
        const end = std.mem.indexOf(u8, rest, " |") orelse continue;
        var cell = std.mem.trim(u8, rest[0..end], " *");
        // `**B1, B2, B3**` keeps its inner stars off the ends only.
        var parts = std.mem.splitSequence(u8, cell, ", ");
        while (parts.next()) |raw| {
            cell = std.mem.trim(u8, raw, " *");
            if (isId(cell)) {
                try ids.put(arena, try arena.dupe(u8, cell), {});
            } else if (std.mem.indexOf(u8, cell, "–")) |dash| {
                const lo = std.mem.trim(u8, cell[0..dash], " *");
                const hi = std.mem.trim(u8, cell[dash + "–".len ..], " *");
                if (!isId(lo) or !isId(hi) or lo[0] != hi[0]) continue;
                const a = std.fmt.parseInt(u32, lo[1..], 10) catch continue;
                const b = std.fmt.parseInt(u32, hi[1..], 10) catch continue;
                var n = a;
                while (n <= b) : (n += 1) {
                    try ids.put(arena, try std.fmt.allocPrint(arena, "{c}{d}", .{ lo[0], n }), {});
                }
            }
        }
    }
    return ids;
}

fn isId(text: []const u8) bool {
    if (text.len < 2 or text[0] < 'A' or text[0] > 'F') return false;
    for (text[1..]) |ch| if (!std.ascii.isDigit(ch)) return false;
    return true;
}

/// Whether the plan has a decision `Q<n>` (a bold `**Q<n>` heading).
fn hasDecision(plan: []const u8, ref: []const u8) bool {
    if (ref.len < 2 or ref[0] != 'Q') return false;
    for (ref[1..]) |ch| if (!std.ascii.isDigit(ch)) return false;
    var buf: [16]u8 = undefined;
    const needle = std.fmt.bufPrint(&buf, "**{s} ", .{ref}) catch return false;
    return std.mem.indexOf(u8, plan, needle) != null;
}

fn exists(io: Io, arena: std.mem.Allocator, parent: []const u8, key: []const u8) bool {
    const path = std.fs.path.join(arena, &.{ parent, key }) catch return false;
    if (Io.Dir.cwd().statFile(io, path, .{})) |_| return true else |_| {}
    const file = std.fmt.allocPrint(arena, "{s}.beni", .{path}) catch return false;
    if (Io.Dir.cwd().statFile(io, file, .{})) |_| return true else |_| return false;
}

/// Check the ledger against the items and the plan; print every problem and
/// return how many there were.
pub fn verify(arena: std.mem.Allocator, io: Io, in: Input) !usize {
    var problems: usize = 0;
    const ids = try sliceIds(arena, in.plan);
    var seen: std.StringHashMapUnmanaged(usize) = .empty;
    var lines = std.mem.splitScalar(u8, in.ledger, '\n');
    var number: usize = 0;
    while (lines.next()) |raw| {
        number += 1;
        const line = std.mem.trimEnd(u8, raw, "\r");
        if (line.len == 0 or line[0] == '#') continue;
        var cells = std.mem.splitSequence(u8, line, " | ");
        const key = std.mem.trim(u8, cells.next().?, " ");
        const state = std.mem.trim(u8, cells.next() orelse "", " ");
        const rest = std.mem.trim(u8, cells.next() orelse "", " ");
        const extra = cells.next() != null;
        if (state.len == 0 or rest.len == 0 or extra) {
            problems += report(in, number, "`{s}`: a line is `<key> | <state> | <status> <reference>`", .{key});
            continue;
        }
        if (seen.get(key)) |first| {
            problems += report(in, number, "`{s}` is already on line {d}", .{ key, first });
            continue;
        }
        try seen.put(arena, key, number);
        if (!exists(io, arena, in.parent, key)) {
            problems += report(in, number, "`{s}` names nothing under {s}: delete the line, or fix the path", .{ key, in.parent });
            continue;
        }
        const space = std.mem.indexOfScalar(u8, rest, ' ');
        const word = if (space) |s| rest[0..s] else rest;
        const ref = if (space) |s| std.mem.trim(u8, rest[s..], " ") else "";
        const status = std.meta.stringToEnum(Status, word) orelse {
            problems += report(in, number, "`{s}`: the status is `moved`, `blocked` or `retired`, not `{s}`", .{ key, word });
            continue;
        };
        if (ref.len == 0) {
            problems += report(in, number, "`{s}`: `{s}` names nothing: give the {s}", .{ key, word, switch (status) {
                .moved => "browser-inline target",
                .blocked => "slice of the plan",
                .retired => "decision or section that retires it",
            } });
            continue;
        }
        switch (status) {
            .moved => {
                const inline_dir = std.mem.indexOf(u8, ref, "/inline/") != null;
                if (!exists(io, arena, in.parent, ref)) {
                    problems += report(in, number, "`{s}`: the `moved` target `{s}` does not exist", .{ key, ref });
                } else if (!inline_dir) {
                    problems += report(in, number, "`{s}`: the `moved` target `{s}` is not a browser-inline fixture (no `inline` directory in its path)", .{ key, ref });
                }
            },
            .blocked => if (!ids.contains(ref)) {
                problems += report(in, number, "`{s}`: `{s}` is not a slice of plans/966-port.md", .{ key, ref });
            },
            .retired => if (!hasDecision(in.plan, ref) and std.mem.indexOf(u8, ref, "§") == null) {
                problems += report(in, number, "`{s}`: `{s}` is neither a decision of plans/966-port.md (`Q<n>`) nor a section (`<document> §<n>`)", .{ key, ref });
            },
        }
    }
    var missing: std.StringHashMapUnmanaged(void) = .empty;
    for (in.items) |key| {
        if (seen.contains(key) or missing.contains(key)) continue;
        try missing.put(arena, key, {});
        problems += report(in, 0, "`{s}` has no line: it names `browser` or `browser-tea`, so it needs a status here", .{key});
    }
    return problems;
}

fn report(in: Input, number: usize, comptime fmt: []const u8, args: anytype) usize {
    if (number == 0) {
        std.debug.print("{s}: " ++ fmt ++ "\n", .{in.ledger_path} ++ args);
    } else {
        std.debug.print("{s}:{d}: " ++ fmt ++ "\n", .{ in.ledger_path, number } ++ args);
    }
    return 1;
}
