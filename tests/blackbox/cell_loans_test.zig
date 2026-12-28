//! The loan rule for cells, behind the hidden flag `--ownership-cell-loans`
//! (`docs/design/ownership-kernel.md` §13 item 14, proposed, not decided;
//! #981). A measuring spike: the fixtures pin what the flag changes and what
//! it must keep refused, so that a measurement of it rests on a sound rule.
//!
//! Each fixture is a directory `tests/cell-loans/<Name>/` with a program
//! `Main.beni` (for `node`, or the platform a `platform` file names) and:
//!
//! - `plain.refuses`: the refusals of `build --records-in-place` without the
//!   flag, one `line:col code writer` line each (`#` lines are the reason);
//!   empty when the build is accepted;
//! - `loans.refuses`: the refusals with the flag, or
//! - `expected`: with the flag the build is accepted, and its run under the
//!   list sanitiser (`--sanitize-lists`, every accepted write checked as it
//!   runs) prints exactly this, which a copying build printed.

const std = @import("std");
const world = @import("world.zig");
const World = world.World;
const Io = std.Io;
const testing = std.testing;

const root = "tests/cell-loans";

fn refusals(arena: std.mem.Allocator, r: world.Result) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (r.diagnostics) |d| {
        const writer = d.message[0 .. std.mem.indexOfAny(u8, d.message, " \n") orelse d.message.len];
        try out.print(arena, "{d}:{d} {t} {s}\n", .{ d.span.start.line, d.span.start.col, d.code, writer });
    }
    return out.items;
}

fn wanted(arena: std.mem.Allocator, path: []const u8) !?[]const u8 {
    const text = Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(1 << 20)) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    var out: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \r");
        if (line.len == 0 or line[0] == '#') continue;
        try out.print(arena, "{s}\n", .{line});
    }
    return out.items;
}

fn check(name: []const u8) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const dir = try std.fs.path.join(arena, &.{ root, name });
    try w.write("src/Main.beni", try Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(arena, &.{ dir, "Main.beni" }), arena, .limited(1 << 20)));

    const platform = if (try wanted(arena, try std.fs.path.join(arena, &.{ dir, "platform" }))) |named|
        try std.fmt.allocPrint(arena, "--platform={s}", .{std.mem.trim(u8, named, "\n")})
    else
        "--platform=node";

    // Without the flag: what master refuses, unchanged.
    const plain_want = (try wanted(arena, try std.fs.path.join(arena, &.{ dir, "plain.refuses" }))) orelse return error.NoPlainRefuses;
    const plain = try w.run(&.{ "build", platform, "--records-in-place", "--out=plain", "src" });
    const plain_got = try refusals(arena, plain);
    if (!std.mem.eql(u8, plain_want, plain_got)) {
        std.debug.print("{s}: without the flag\n--- expected ---\n{s}--- refused ---\n{s}\n{s}", .{ name, plain_want, plain_got, plain.stderr });
        return error.PlainRefusalsDiffer;
    }
    try testing.expectEqual(@as(u8, if (plain_want.len == 0) 0 else 1), plain.exit_code);

    // With the flag.
    const loans = try w.run(&.{ "build", platform, "--records-in-place", "--sanitize-lists", "--ownership-cell-loans", "--out=loans", "src" });
    const loans_got = try refusals(arena, loans);
    if (try wanted(arena, try std.fs.path.join(arena, &.{ dir, "loans.refuses" }))) |want| {
        if (!std.mem.eql(u8, want, loans_got)) {
            std.debug.print("{s}: with the flag\n--- expected ---\n{s}--- refused ---\n{s}\n{s}", .{ name, want, loans_got, loans.stderr });
            return error.LoanRefusalsDiffer;
        }
        try testing.expectEqual(@as(u8, 1), loans.exit_code);
        return;
    }
    if (loans.exit_code != 0) {
        std.debug.print("{s}: with the flag the build is refused\n{s}", .{ name, loans.stderr });
        return error.LoanBuildRefused;
    }
    const expected = try Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(arena, &.{ dir, "expected" }), arena, .limited(1 << 20));
    try w.expectProgram("loans/_main.mjs", .{ .stdout = expected });
}

test "cell loans: closures over a cell kept in a record, in a list, spawned" {
    try check("Accepted");
}

test "cell loans: live twins, a loan read after a holder point, kept, answered, stored, captured" {
    try check("Live");
}

test "cell loans: a command sends the page its cell's own record (SentCellContents)" {
    try check("Sent");
}

test "cell loans: #2589's gate, a closure over a cell kept in a record" {
    try check("Gate");
}

test "cell loans: closures that other rules than item 11 refuse stay refused" {
    try check("Other");
}

test "cell loans: twins the sweep found, a write in place half seen or of one object at two places" {
    try check("Holes");
}
