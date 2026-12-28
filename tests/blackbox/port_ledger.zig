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
//!   - `moved` with a target that is not a fixture of `browser-inline` that
//!     exists: a `.beni` or a project in an `inline` directory of the item's
//!     own kind (a page's, in `browser/inline/` or `browser/prerender/`, with its
//!     `.expected` too), no `..` in the path — or the item itself, which
//!     stays where it is, once the item names no old platform (a slice
//!     re-based it, or moved what it named: A9's worker fixtures);
//!   - `blocked` with a slice that does not move fixtures: one the plan does
//!     not have, or `C0`, `D1`–`D3`, `E-inline`, `F1`–`F3`;
//!   - `retired` with a reference that is not `<document> §<section>` of a
//!     file under `docs/design/` or `plans/`;
//!   - a key twice.
//!
//! An item that is gone keeps its line when the line says where it went
//! (`moved`, `retired`). A `blocked` line whose item is gone fails: a slice
//! that deletes an item has to resolve it first.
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
    /// The repository root, where `docs/design/` and `plans/` are.
    repo: []const u8,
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

/// Whether slice `id` moves fixtures: the gaps, the examples, the ledger's
/// own sweeps C1–C5 and F0. The slices that only build a tool (D1–D3), the
/// deletion and the rename (F1–F3) and C0 resolve no fixture.
fn movesFixtures(id: []const u8) bool {
    if (std.mem.eql(u8, id, "C0")) return false;
    return id[0] == 'A' or id[0] == 'B' or id[0] == 'C' or std.mem.eql(u8, id, "F0");
}

/// `key`'s family: `corpus/<kind>` for a fixture of the corpus, the first
/// directory otherwise.
fn family(key: []const u8) []const u8 {
    var end: usize = 0;
    var seen: usize = 0;
    const want: usize = if (std.mem.startsWith(u8, key, "corpus/")) 2 else 1;
    for (key, 0..) |ch, i| {
        if (ch == '/') {
            seen += 1;
            if (seen == want) {
                end = i;
                break;
            }
        }
    }
    return if (end == 0) key else key[0..end];
}

fn isDir(io: Io, arena: std.mem.Allocator, parent: []const u8, key: []const u8) bool {
    const path = std.fs.path.join(arena, &.{ parent, key }) catch return false;
    var dir = Io.Dir.cwd().openDir(io, path, .{}) catch return false;
    dir.close(io);
    return true;
}

/// Whether `key` is a fixture: a directory (a project) or a `.beni` stem.
fn isFixture(io: Io, arena: std.mem.Allocator, parent: []const u8, key: []const u8) bool {
    if (isDir(io, arena, parent, key)) return true;
    const file = std.fmt.allocPrint(arena, "{s}.beni", .{key}) catch return false;
    return fileExists(io, arena, parent, file);
}

fn fileExists(io: Io, arena: std.mem.Allocator, parent: []const u8, key: []const u8) bool {
    const path = std.fs.path.join(arena, &.{ parent, key }) catch return false;
    if (Io.Dir.cwd().statFile(io, path, .{})) |_| return true else |_| return false;
}

/// Why `target` is not a browser-inline fixture that covers `key`, or null.
fn movedProblem(io: Io, arena: std.mem.Allocator, parent: []const u8, key: []const u8, target: []const u8) !?[]const u8 {
    if (std.mem.indexOf(u8, target, "..") != null) return "has a `..` in it";
    if (!isFixture(io, arena, parent, target)) return "is not a fixture (a `.beni` stem or a project directory) that exists";
    const fam = family(key);
    if (!std.mem.startsWith(u8, target, fam) or target.len <= fam.len or target[fam.len] != '/') return "is not in the item's own kind of fixture";
    const page = std.mem.eql(u8, fam, "corpus/browser");
    // A directory of an old platform that is named `inline` is not browser-inline.
    for ([_][]const u8{ "/tea/", "/dom/", "/managed/", "/gpu/", "/everywhere/", "/split/" }) |old| {
        if (std.mem.indexOf(u8, target, old) != null) return "is under a directory of an old platform";
    }
    const inline_dir = std.mem.indexOf(u8, target, "/inline/") != null;
    const prerender = page and std.mem.indexOf(u8, target, "/prerender/") != null;
    if (!inline_dir and !prerender) return "is not under an `inline` directory";
    if (page) {
        // A page is a transcript: the target needs its golden, or, where
        // its build is refused, the refusals that stand for it
        // (`backend.md` §4, amended 2026-12-23: a refused fixture's
        // `.expected` retires).
        const stem = if (isDir(io, arena, parent, target)) try std.fmt.allocPrint(arena, "{s}/_expected", .{target}) else target;
        const golden = try std.fmt.allocPrint(arena, "{s}.expected", .{stem});
        const refuses = try std.fmt.allocPrint(arena, "{s}.sanitize-lists-refuses", .{stem});
        if (!fileExists(io, arena, parent, golden) and !fileExists(io, arena, parent, refuses)) return "has no `.expected` golden";
    }
    return null;
}

/// Whether `ref` is `<document> §<section>` of a file under `docs/design/`
/// or `plans/`.
fn isSection(io: Io, arena: std.mem.Allocator, repo: []const u8, ref: []const u8) bool {
    const at = std.mem.indexOf(u8, ref, " §") orelse return false;
    const doc = std.mem.trim(u8, ref[0..at], " ");
    const section = std.mem.trim(u8, ref[at + " §".len ..], " ");
    if (doc.len == 0 or section.len == 0 or std.mem.indexOf(u8, doc, "..") != null) return false;
    for ([_][]const u8{ "docs/design", "plans" }) |dir| {
        const path = std.fs.path.join(arena, &.{ repo, dir, doc }) catch return false;
        if (Io.Dir.cwd().statFile(io, path, .{})) |_| return true else |_| {}
    }
    return false;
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
        const space = std.mem.indexOfScalar(u8, rest, ' ');
        const word = if (space) |s| rest[0..s] else rest;
        const ref = if (space) |s| std.mem.trim(u8, rest[s..], " ") else "";
        const status = std.meta.stringToEnum(Status, word) orelse {
            problems += report(in, number, "`{s}`: the status is `moved`, `blocked` or `retired`, not `{s}`", .{ key, word });
            continue;
        };
        const gone = !exists(io, arena, in.parent, key);
        if (gone and status == .blocked) {
            problems += report(in, number, "`{s}` names nothing under {s}: a `blocked` item cannot be gone. A slice that deletes it first says where it went (`moved` or `retired`); otherwise fix the path", .{ key, in.parent });
            continue;
        }
        if (ref.len == 0) {
            problems += report(in, number, "`{s}`: `{s}` names nothing: give the {s}", .{ key, word, switch (status) {
                .moved => "browser-inline target",
                .blocked => "slice of the plan",
                .retired => "decision or section that retires it",
            } });
            continue;
        }
        switch (status) {
            .moved => if (std.mem.eql(u8, ref, key)) {
                // Moved where it is: right only for an item that is there
                // and names no old platform.
                if (gone) {
                    problems += report(in, number, "`{s}` is `moved` to itself, but it names nothing under {s}: say where it went", .{ key, in.parent });
                    continue;
                }
                for (in.items) |item| if (std.mem.eql(u8, item, key)) {
                    problems += report(in, number, "`{s}` is `moved` to itself, but it still names `browser` or `browser-tea`: re-base it, or name a browser-inline target", .{key});
                    break;
                };
            } else if (try movedProblem(io, arena, in.parent, key, ref)) |why| {
                problems += report(in, number, "`{s}`: the `moved` target `{s}` {s}", .{ key, ref, why });
            },
            .blocked => if (!ids.contains(ref)) {
                problems += report(in, number, "`{s}`: `{s}` is not a slice of plans/966-port.md", .{ key, ref });
            } else if (!movesFixtures(ref)) {
                problems += report(in, number, "`{s}`: slice `{s}` moves no fixture: name the slice that moves it (A1–A10, B1–B7, C1–C5, F0)", .{ key, ref });
            },
            .retired => if (!isSection(io, arena, in.repo, ref)) {
                problems += report(in, number, "`{s}`: `{s}` is not `<document> §<section>` of a file under docs/design/ or plans/", .{ key, ref });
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
