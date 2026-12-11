//! The differential oracle for the `dom` lowering (docs/design/backend.md
//! §15.10): dom-expressions' sixteen client fixtures, written in beni under
//! `tests/oracle/dom/<fixture>/`, are built for a vocabulary layered on
//! `browser` (`tests/platforms/oracle`), and the template strings and walks
//! the build emits are compared by `tests/oracle/extract.mjs` with the ones
//! dom-expressions' own compiler emitted, extracted once into
//! `expected.txt`. A difference is either listed in `differences.txt` with
//! its reason, or the case fails — and so does a listed difference that no
//! longer occurs.
//!
//! The same oracle for the `inline` lowering of `browser-inline`
//! (docs/design/browser-inline.md §8.2; plans/966-port.md, slice C5): the
//! fixtures again under `tests/oracle/inline/<fixture>/`, built for
//! `tests/platforms/oracle-inline`. Each root is a block kind, or, where a
//! block cannot hold it, the `view` of a program of its own in a module
//! `Root<name>.beni`; the entries are read from `Main` and those modules.
//! The `dom` half goes with the `dom` lowering (slice F2).
//!
//! The gates read no submodule: `expected.txt` is checked in. The one test
//! that looks at `references/dom-expressions` asks whether its fixtures are
//! still the ones extracted, and passes when it is not checked out.

const std = @import("std");
const testing = std.testing;
const world = @import("world.zig");
const World = world.World;
const Io = std.Io;

const extractor = "tests/oracle/extract.mjs";

/// A lowering the oracle compares: where its fixtures are, the platform
/// they build for and the `extract.mjs` mode that reads its modules.
const Lowering = struct {
    dir: []const u8,
    platform: []const u8,
    mode: []const u8,
};
const dom: Lowering = .{ .dir = "tests/oracle/dom", .platform = "tests/platforms/oracle", .mode = "check" };
const inline_: Lowering = .{ .dir = "tests/oracle/inline", .platform = "tests/platforms/oracle-inline", .mode = "check-inline" };
const fixtures_dir = "references/dom-expressions/packages/babel-plugin-jsx/test/__dom_fixtures__";

fn realPath(arena: std.mem.Allocator, rel: []const u8) ![]const u8 {
    return Io.Dir.cwd().realPathFileAlloc(testing.io, rel, arena);
}

fn node(w: *World, args: []const []const u8) !world.Result {
    const arena = w.arena.allocator();
    const exe = w.node_exe orelse return error.NodeNotOnPath;
    const argv = try std.mem.concat(arena, []const u8, &.{ &.{exe}, args });
    return world.spawnAndCapture(arena, w.gpa, w.io, argv, .{ .dir = w.tmp.dir }, world.default_timeout_ms);
}

/// Build one fixture's modules and compare what the build emitted with
/// dom-expressions' output. A fixture none of whose roots beni can write has
/// no `Main.beni`, and is compared as no entries.
fn check(lowering: Lowering, fixture: []const u8) !void {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const dir = try std.fs.path.join(arena, &.{ lowering.dir, fixture });
    try w.copyTree(dir, "_");
    var sources: std.ArrayList([]const u8) = .empty;
    var it = (try Io.Dir.cwd().openDir(testing.io, dir, .{ .iterate = true })).iterate();
    while (try it.next(testing.io)) |entry| {
        if (entry.kind == .file and std.mem.endsWith(u8, entry.name, ".beni")) try sources.append(arena, try arena.dupe(u8, entry.name));
    }
    std.mem.sort([]const u8, sources.items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lessThan);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // The modules whose templates are the fixture's roots: `Main`, and on
    // `inline` each `Root<name>` too; the others are its components.
    var modules: std.ArrayList([]const u8) = .empty;
    if (sources.items.len != 0) {
        const platform = try std.fmt.allocPrint(arena, "--platform={s}", .{try realPath(arena, lowering.platform)});
        const args = try std.mem.concat(arena, []const u8, &.{ &.{ "build", "--library", platform, "--out=out" }, sources.items });
        const built = try w.run(args);
        if (built.exit_code != 0) std.debug.print("{s}: the build failed\n{s}\n", .{ fixture, built.stderr });
        try testing.expectEqual(@as(u8, 0), built.exit_code);
        for (sources.items) |source| {
            const stem = source[0 .. source.len - ".beni".len];
            // `Root` and an upper-case letter is reserved for these modules: no
            // component of a fixture may be named so.
            const root = stem.len > 4 and std.mem.startsWith(u8, stem, "Root") and std.ascii.isUpper(stem[4]);
            if (std.mem.eql(u8, stem, "Main") or root) {
                try modules.append(arena, try std.fmt.allocPrint(arena, "out/{s}.mjs", .{stem}));
            }
        }
    }
    if (modules.items.len == 0) try modules.append(arena, "-");
    const head = [_][]const u8{ try realPath(arena, extractor), lowering.mode, try realPath(arena, dir) };
    const compared = try node(&w, try std.mem.concat(arena, []const u8, &.{ &head, modules.items }));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    if (compared.exit_code != 0) std.debug.print("{s}", .{compared.stderr});
    try testing.expectEqual(@as(u8, 0), compared.exit_code);
    try testing.expectEqualStrings("", compared.stderr);
}

test "adjacentSlots: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "adjacentSlots");
}

test "adjacentSlots: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "adjacentSlots");
}

test "attributeExpressions: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "attributeExpressions");
}

test "attributeExpressions: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "attributeExpressions");
}

test "components: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "components");
}

test "components: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "components");
}

test "conditionalExpressions: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "conditionalExpressions");
}

test "conditionalExpressions: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "conditionalExpressions");
}

test "customElements: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "customElements");
}

test "customElements: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "customElements");
}

test "eventExpressions: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "eventExpressions");
}

test "eventExpressions: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "eventExpressions");
}

test "fragments: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "fragments");
}

test "fragments: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "fragments");
}

test "insertChildren: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "insertChildren");
}

test "insertChildren: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "insertChildren");
}

test "jsxAttributeValues: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "jsxAttributeValues");
}

test "jsxAttributeValues: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "jsxAttributeValues");
}

test "keyedElements: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "keyedElements");
}

test "keyedElements: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "keyedElements");
}

test "multipleClassAttributes: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "multipleClassAttributes");
}

test "multipleClassAttributes: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "multipleClassAttributes");
}

test "namespaceElements: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "namespaceElements");
}

test "namespaceElements: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "namespaceElements");
}

test "simpleElements: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "simpleElements");
}

test "simpleElements: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "simpleElements");
}

test "SVG: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "SVG");
}

test "SVG: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "SVG");
}

test "SVGComponentPartial: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "SVGComponentPartial");
}

test "SVGComponentPartial: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "SVGComponentPartial");
}

test "textInterpolation: the dom lowering's templates and walks against dom-expressions'" {
    try check(dom, "textInterpolation");
}

test "textInterpolation: the inline lowering's templates and walks against dom-expressions'" {
    try check(inline_, "textInterpolation");
}

test "the extracted expectations are dom-expressions' current fixtures, when they are checked out" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    // A path that need not exist: the submodule may not be checked out.
    const cwd = try realPath(arena, ".");
    const fixtures = try std.fs.path.join(arena, &.{ cwd, fixtures_dir });

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    for ([_]Lowering{ dom, inline_ }) |lowering| {
        const r = try node(&w, &.{ try realPath(arena, extractor), "stale", fixtures, try realPath(arena, lowering.dir) });

        // ┌─────────────────────────────────────────┐
        // │ VERIFY OUTPUT                           │
        // └─────────────────────────────────────────┘
        if (r.exit_code != 0) std.debug.print("{s}", .{r.stderr});
        try testing.expectEqual(@as(u8, 0), r.exit_code);
    }
}

test "the inline fixtures compare with the expectations the dom ones do" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var names: std.ArrayList([]const u8) = .empty;
    var it = (try Io.Dir.cwd().openDir(testing.io, dom.dir, .{ .iterate = true })).iterate();
    while (try it.next(testing.io)) |entry| {
        if (entry.kind == .directory) try names.append(arena, try arena.dupe(u8, entry.name));
    }

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Every fixture of one is a fixture of the other, and `expected.txt` and
    // `extracted-from.txt` are the same bytes: `extract.mjs refresh` writes
    // both trees from the one pin of `references/dom-expressions`.
    // dom-expressions' client fixtures at the pin; a pin that adds one adds
    // its directory to both trees (`extract.mjs refresh`) and this count.
    try testing.expectEqual(@as(usize, 16), names.items.len);
    for (names.items) |name| {
        const a = try Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(arena, &.{ dom.dir, name, "expected.txt" }), arena, .limited(1 << 20));
        const b = try Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(arena, &.{ inline_.dir, name, "expected.txt" }), arena, .limited(1 << 20));
        try testing.expectEqualStrings(a, b);
    }
    const a = try Io.Dir.cwd().readFileAlloc(testing.io, dom.dir ++ "/extracted-from.txt", arena, .limited(1 << 20));
    const b = try Io.Dir.cwd().readFileAlloc(testing.io, inline_.dir ++ "/extracted-from.txt", arena, .limited(1 << 20));
    try testing.expectEqualStrings(a, b);
}
