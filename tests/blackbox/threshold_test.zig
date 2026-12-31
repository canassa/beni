//! Threshold scenarios: a built-in limit just below, at and just above
//! its bound, each side checked for the behaviour its documentation states.
//! Most limits are pinned by corpus fixtures, which need no flag and no
//! generated input (`check/depth/`, `check/good/SixtyFourConstraints`,
//! `check/*/OwnershipSummarySize*`, `ownership/EvalDepth*`,
//! `ownership/KeptReads*`); the ones here take a flag or an input too long to
//! keep as a file. A limit that takes more than a second to reach is a
//! `test-perf` scenario (`perf_test.zig`).

const std = @import("std");
const world = @import("world.zig");
const support = @import("abuse_support.zig");
const World = world.World;
const testing = std.testing;
const expectExited = support.expectExited;

/// Whether every diagnostic of `r` has the code `code`, and there is one.
fn expectOnly(r: world.Result, code: []const u8) !void {
    try testing.expect(r.diagnostics.len != 0);
    for (r.diagnostics) |d| try testing.expectEqualStrings(code, @tagName(d.code));
}

/// `f m = case m of Just (Just (… Just x …)) → x; _ → 0`, `depth` levels of
/// `Just`: `check/depth/PatternNestOk.beni`'s `case`.
fn nestedJust(gpa: std.mem.Allocator, depth: usize) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll("f m =\n    case m of\n        ");
    for (1..depth) |_| try w.writeAll("Just (");
    try w.writeAll("Just x");
    for (1..depth) |_| try w.writeAll(")");
    try w.writeAll(" →\n            x\n\n        _ →\n            0\n");
    return out.toOwnedSlice();
}

// `--pattern-budget=N` is the work one `case` may spend (`checker.md` §6.6):
// a case that costs exactly N passes, and one that costs N + 1 is
// `pattern_budget_exhausted` (`Exhaustive.spend` refuses where the budget is
// LESS than the cost). The 512 levels of `Just` cost 528 steps.
test "--pattern-budget passes a case that spends exactly the budget and refuses one step more" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const source = try nestedJust(testing.allocator, 512);
    defer testing.allocator.free(source);
    try w.write("P.beni", source);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const below = try w.run(&.{ "check", "--no-cache", "--diagnostics=json", "--pattern-budget=527", "P.beni" });
    const at = try w.run(&.{ "check", "--no-cache", "--diagnostics=json", "--pattern-budget=528", "P.beni" });
    const above = try w.run(&.{ "check", "--no-cache", "--diagnostics=json", "--pattern-budget=529", "P.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExited(below, 1);
    try expectOnly(below, "pattern_budget_exhausted");
    try expectExited(at, 0);
    try testing.expectEqual(@as(usize, 0), at.diagnostics.len);
    try expectExited(above, 0);
    try testing.expectEqual(@as(usize, 0), above.diagnostics.len);
}

/// `count` functions `fK x = if x > 1 then x - 1 else fK-1 x`, each called
/// once by the next, and a `main` that prints the last: #2757's chain.
fn ifChain(gpa: std.mem.Allocator, count: usize) ![]u8 {
    var out: std.Io.Writer.Allocating = .init(gpa);
    errdefer out.deinit();
    const w = &out.writer;
    try w.writeAll("import Node exposing (Program)\nimport String\n\n\nf0 : Int → Int\nf0 x =\n    x\n\n\n");
    for (1..count) |i| try w.print("f{d} : Int → Int\nf{d} x =\n    if x > 1 then\n        x - 1\n    else\n        f{d} x\n\n\n", .{ i, i, i - 1 });
    try w.print("main : Program\nmain =\n    Node.print (String.fromInt (f{d} 0))\n", .{count - 1});
    return out.toOwnedSlice();
}

// `--release` writes a function called once where it is called (`backend.md`
// §9), so a chain of them is one JavaScript statement, judged against the
// engine-nesting budget of one statement (`backend.md` §4: at most 512
// levels, 2 048 units). A chain of 226 `if`s fits; one of 227 is
// `nesting_too_deep` at its last link, where the development build of the
// same program builds. That difference is #2757, an open decision of the
// owner's; this pins where it starts, so a change to the budget or to the
// in-place writing shows here.
test "--release writes a chain of 226 ifs called once and refuses 227 that the development build builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const fits = try ifChain(testing.allocator, 226);
    defer testing.allocator.free(fits);
    try w.write("Fits.beni", fits);
    const past = try ifChain(testing.allocator, 227);
    defer testing.allocator.free(past);
    try w.write("Past.beni", past);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const at = try w.run(&.{ "build", "--release", "--no-cache", "--diagnostics=json", "--platform=node", "--out=fits", "Fits.beni" });
    const above = try w.run(&.{ "build", "--release", "--no-cache", "--diagnostics=json", "--platform=node", "--out=past", "Past.beni" });
    const development = try w.run(&.{ "build", "--no-cache", "--diagnostics=json", "--platform=node", "--out=dev", "Past.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExited(at, 0);
    try testing.expectEqual(@as(usize, 0), at.diagnostics.len);
    try expectExited(above, 1);
    try expectOnly(above, "nesting_too_deep");
    try testing.expectEqual(@as(usize, 1), above.diagnostics.len);
    try testing.expect(std.mem.indexOf(u8, above.diagnostics[0].message, "`f226` nests too deeply") != null);
    try expectExited(development, 0);
}
