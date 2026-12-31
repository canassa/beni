//! Platforms layered on platforms (docs/design/boundary.md §9.1–§9.2): the
//! chain a `--platform` selects, what a program and a platform module may
//! import from it, where each package's output goes, and the exit-2 failures
//! of a chain that cannot be read.
//!
//! Boundary 1 throughout — the installed binary against a temp project — and
//! boundary 2 once, for the program a two-layer platform builds.
//! `tests/platforms/layered/` is the two-layer platform: `top/` declares no
//! output key and inherits `base/`'s.
//!
//! Nothing here imports a compiler internal: `std`, the harness and the
//! public diagnostic schema, which the build graph enforces.

const std = @import("std");
const diagnostic = @import("diagnostic");
const world = @import("world.zig");
const World = world.World;
const testing = std.testing;

/// The program every layered scenario builds: it imports the top platform's
/// module and the base's, which the top re-exports.
fn writeLayeredProgram(w: *World) !void {
    // Every file of the platform: the prefix skips nothing that is there.
    try w.copyTree("tests/platforms/layered", "_expected.");
    try w.write("Main.beni",
        \\import Base
        \\import Top
        \\
        \\
        \\main : Base.Program
        \\main =
        \\    Top.shout "hi"
        \\
    );
}

/// Every file under one output directory, as sorted paths relative to it.
fn treeOf(w: *World, out_dir: []const u8) ![]const []const u8 {
    const arena = w.arena.allocator();
    var dir = try w.tmp.dir.openDir(testing.io, out_dir, .{ .iterate = true });
    defer dir.close(testing.io);
    var walker = try dir.walk(testing.allocator);
    defer walker.deinit();
    var paths: std.ArrayList([]const u8) = .empty;
    while (try walker.next(testing.io)) |entry| {
        if (entry.kind != .file) continue;
        try paths.append(arena, try arena.dupe(u8, entry.path));
    }
    std.mem.sort([]const u8, paths.items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lessThan);
    return paths.items;
}

test "a platform layered on another builds a program with its base's program and runtime" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeLayeredProgram(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=top", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);
    // The top platform's modules go where a one-platform build's always
    // went; the base's, runtime included, under `_platform/_<name>/`, a
    // directory no module name can reach.
    try testing.expectEqualDeep(@as([]const []const u8, &.{
        "Main.mjs",
        "Main.mjs.map",
        "_main.mjs",
        "_manifest.txt",
        "_platform/Top.mjs",
        "_platform/Top.mjs.map",
        "_platform/_layered-base/Base.foreign.mjs",
        "_platform/_layered-base/Base.mjs",
        "_platform/_layered-base/Base.mjs.map",
        "_platform/_layered-base/Hidden.mjs",
        "_platform/_layered-base/Hidden.mjs.map",
        "_platform/_layered-base/run.foreign.mjs",
    }), try treeOf(&w, "out"));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The entry file hands `main` to the base's runtime, which it inherited.
    try w.expectProgram(world.entry_file, .{ .stdout = "hi!\n" });
}

test "a program imports a dependency's module only when a platform re-exports it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeLayeredProgram(&w);
    try w.write("app/Other.beni",
        \\import Hidden
        \\
        \\
        \\x : String
        \\x =
        \\    Hidden.loud "a"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=top", "app/Other.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // `Top` imports `Hidden` and checks; the program may not, and the
    // message names the platform that has the module and the key that
    // would expose it.
    try testing.expectEqual(@as(u8, 1), checked.exit_code);
    try testing.expectEqual(@as(usize, 2), checked.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .unknown_module,
        .severity = .@"error",
        .span = .{ .file = "app/Other.beni", .start = .{ .line = 1, .col = 8 }, .end = .{ .line = 1, .col = 14 } },
        .title = "UNKNOWN MODULE",
        .message = "`Hidden` is a module of the platform `layered-base`, which this build's platform\n" ++
            "depends on, but no platform above it lists `Hidden` in `\"reexports\"`, so a\n" ++
            "program cannot import it.\n" ++
            "\n" ++
            "A program may import the modules of the platform it is built for, and a module\n" ++
            "of a platform below it only when a platform on the way lists that module in its\n" ++
            "manifest's `\"reexports\"` (`docs/design/boundary.md` §9.1).",
    }, checked.diagnostics[0]);
    try testing.expectEqual(diagnostic.Code.unknown_module_alias, checked.diagnostics[1].code);
}

test "a dependency platform's module cannot import the platform that depends on it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeLayeredProgram(&w);
    try w.write("base/Up.beni",
        \\import Top
        \\
        \\
        \\pub x : Int
        \\x =
        \\    1
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=top", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), checked.exit_code);
    try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .unknown_module,
        .severity = .@"error",
        .span = .{ .file = "base/Up.beni", .start = .{ .line = 1, .col = 8 }, .end = .{ .line = 1, .col = 11 } },
        .title = "UNKNOWN MODULE",
        .message = "`Top` is a module of the platform `layered-top`, which `layered-base` does not\n" ++
            "depend on.\n" ++
            "\n" ++
            "A platform's modules may import the modules of the platforms it lists in its\n" ++
            "manifest's `\"platforms\"`, directly or through them, and no others\n" ++
            "(`docs/design/boundary.md` §9.1).",
    }, checked.diagnostics[0]);
}

test "platforms that depend on each other in a circle are refused before a source is read" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("a/beni.json",
        \\{ "platform": true, "name": "a", "platforms": ["../b"] }
    );
    try w.write("b/beni.json",
        \\{ "platform": true, "name": "b", "platforms": ["../a"] }
    );
    // A source that does not lex: a run that read it would say so.
    try w.write("Main.beni", "\"\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.runWith(&.{ "check", "--platform=a", "Main.beni" }, .{ .raw_diagnostics = true });
    const built = try w.runWith(&.{ "build", "--platform=a", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), checked.exit_code);
    try testing.expectEqualStrings(
        "beni: these platforms depend on each other in a circle (\"platforms\"): a → b → a; a platform may depend only on platforms that do not depend on it\n",
        checked.stderr,
    );
    try testing.expectEqual(@as(u8, 2), built.exit_code);
    try testing.expectEqualStrings(checked.stderr, built.stderr);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "a platform that depends on nothing that exists is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("a/beni.json",
        \\{ "platform": true, "name": "a", "platforms": ["../nowhere"] }
    );
    try w.write("Main.beni", "x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.runWith(&.{ "check", "--platform=a", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), checked.exit_code);
    try testing.expectEqualStrings(
        "beni: platform 'a' depends on '../nowhere' (\"platforms\"), which is neither a platform that ships with the compiler (browser, browser-base, browser-inline, browser-tea, cloudflare, html, node) nor a directory holding one\n",
        checked.stderr,
    );
}

/// A chain of `top` over the dependencies `deps`, each `{ dir, manifest
/// name, module }`: every dependency declares one module, which `top`
/// re-exports, and `Main.beni` imports them all, so a library build writes
/// each dependency's output directory.
fn writeChain(w: *World, deps: []const [3][]const u8) !void {
    const a = w.arena.allocator();
    var dirs: std.ArrayList(u8) = .empty;
    var modules: std.ArrayList(u8) = .empty;
    var imports: std.ArrayList(u8) = .empty;
    for (deps, 0..) |d, i| {
        const sep = if (i == 0) "" else ", ";
        try dirs.print(a, "{s}\"../{s}\"", .{ sep, d[0] });
        try modules.print(a, "{s}\"{s}\"", .{ sep, d[2] });
        try imports.print(a, "import {s}\n", .{d[2]});
        const manifest = if (d[1].len == 0)
            "{ \"platform\": true }"
        else
            try std.fmt.allocPrint(a, "{{ \"platform\": true, \"name\": \"{s}\" }}", .{d[1]});
        try w.write(try std.fmt.allocPrint(a, "{s}/beni.json", .{d[0]}), manifest);
        try w.write(try std.fmt.allocPrint(a, "{s}/{s}.beni", .{ d[0], d[2] }), try std.fmt.allocPrint(a, "pub name : String\nname =\n    \"{s}\"\n", .{d[2]}));
    }
    try w.write("top/beni.json", try std.fmt.allocPrint(a, "{{ \"platform\": true, \"name\": \"top\", \"platforms\": [{s}], \"reexports\": [{s}] }}", .{ dirs.items, modules.items }));
    try imports.appendSlice(a, "\n\npub names : List String\nnames =\n    [");
    for (deps, 0..) |d, i| try imports.print(a, "{s} {s}.name", .{ if (i == 0) "" else ",", d[2] });
    try imports.appendSlice(a, " ]\n");
    try w.write("app/Main.beni", imports.items);
}

test "a dependency platform's output directory is named for its manifest's name" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `named` has a `"name"`; `plain` has none, and is named by the last
    // segment of the path that reached it, not by the path.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeChain(&w, &.{ .{ "named", "lib-one", "One" }, .{ "plain", "", "Two" } });

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--library", "--platform=top", "--out=out", "app/Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);
    try testing.expectEqualDeep(@as([]const []const u8, &.{
        "Main.mjs",
        "Main.mjs.map",
        "_manifest.txt",
        "_platform/_lib-one/One.mjs",
        "_platform/_lib-one/One.mjs.map",
        "_platform/_plain/Two.mjs",
        "_platform/_plain/Two.mjs.map",
    }), try treeOf(&w, "out"));
}

test "a dependency platform whose name is not one directory name is refused before a source is read" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `_platform/_<name>/` with this name would be `out/esc/`, outside
    // `--out=out/app`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeChain(&w, &.{.{ "lib", "x/../../../esc", "Lib" }});
    // A source that does not lex: a run that read it would say so.
    try w.write("app/Main.beni", "\"\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--library", "--platform=top", "--out=out/app", "app/Main.beni" }, .{ .raw_diagnostics = true });
    const checked = try w.runWith(&.{ "check", "--platform=top", "app/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), built.exit_code);
    try testing.expectEqualStrings(
        "beni: platform 'top' depends on '../lib', whose \"name\" 'x/../../../esc' cannot name its output directory _platform/_<name>/; a platform's name is ASCII letters, digits, '-', '_' and '.', and begins with a letter or a digit\n",
        built.stderr,
    );
    try testing.expectEqual(@as(u8, 2), checked.exit_code);
    try testing.expectEqualStrings(built.stderr, checked.stderr);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "two dependency platforms with one name are refused before a source is read" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Both would write `_platform/_lib/`; names that differ only in case
    // would be one directory on APFS and NTFS.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeChain(&w, &.{ .{ "a", "lib", "One" }, .{ "b", "Lib", "Two" } });

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--library", "--platform=top", "--out=out", "app/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), built.exit_code);
    try testing.expectEqualStrings(
        "beni: platforms 'lib' ('a') and 'Lib' ('b') of one chain would share the output directory _platform/_lib/; give each a \"name\" of its own\n",
        built.stderr,
    );

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "check --platform=html types a view module against the one Html type" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `html` declares no `program`; it is a platform to check against
    // (`boundary.md` §9.1). A view module annotates with its markup type and
    // calls its primitives, which are ordinary values with schemes.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("View.beni",
        \\import Html exposing (Html)
        \\
        \\
        \\pub view : String → Html msg
        \\view s =
        \\    Html.map (Html.text s) identity
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=html", "View.beni" });
    const dumped = try w.runWith(&.{ "dump", "--stage=interface", "--platform=html", "View.beni" }, .{ .raw_diagnostics = true });
    // The same module under `node`, which re-exports `Html`: one vocabulary
    // module and one `Html` type under both.
    const under_node = try w.run(&.{ "check", "--platform=node", "View.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(usize, 0), checked.diagnostics.len);
    try testing.expectEqual(@as(u8, 0), dumped.exit_code);
    try testing.expectEqualStrings("module View\n  value view : String → Html msg\n", dumped.stdout);
    try testing.expectEqual(@as(u8, 0), under_node.exit_code);
    try testing.expectEqual(@as(usize, 0), under_node.diagnostics.len);
}

test "a program build for a platform with no program is refused before a source is read" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    // A source that does not lex: a run that read it would say so.
    try w.write("Main.beni", "\"\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=html", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), built.exit_code);
    try testing.expectEqualStrings(
        "beni: 'html' declares no \"program\" and is only depended on: build a library for it with --library, or build the program for a platform that depends on it\n",
        built.stderr,
    );

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "a library for a platform with no program builds, and one that keeps a markup primitive is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Label.beni",
        \\import Html exposing (Html)
        \\
        \\
        \\pub label : String → String
        \\label s =
        \\    "[${s}]"
        \\
        \\
        \\pub placeholder : Html msg → Html msg
        \\placeholder h =
        \\    h
        \\
    );
    try w.write("View.beni",
        \\import Html exposing (Html)
        \\
        \\
        \\pub view : String → Html msg
        \\view s =
        \\    Html.text s
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const library = try w.run(&.{ "build", "--library", "--platform=html", "--out=lib", "Label.beni" });
    const refused = try w.run(&.{ "build", "--library", "--platform=html", "--out=view", "View.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // `html`'s module is not written: nothing the library keeps reaches it.
    try testing.expectEqual(@as(u8, 0), library.exit_code);
    try testing.expectEqual(@as(usize, 0), library.diagnostics.len);
    try testing.expectEqualDeep(@as([]const []const u8, &.{ "Label.mjs", "Label.mjs.map", "_manifest.txt" }), try treeOf(&w, "lib"));
    try testing.expectEqual(@as(u8, 1), refused.exit_code);
    try testing.expectEqual(@as(usize, 1), refused.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .unknown_markup_lowering,
        .severity = .@"error",
        .span = .{ .file = "platforms/html/beni.json", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
        .title = "UNKNOWN MARKUP LOWERING",
        .message = "This build uses the markup primitive `Html.text`, but the platform `html` names\n" ++
            "no markup lowering to implement it.\n" ++
            "\n" ++
            "A markup primitive is implemented by the runtime of the build's markup lowering\n" ++
            "(`docs/design/boundary.md` §9.3), which a platform names in its manifest's\n" ++
            "`\"markup\"` `\"lowering\"`, or inherits from a platform it depends on.",
    }, refused.diagnostics[0]);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("view"));
}

test "a markup lowering and a markup runtime from two packages are refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The runtime is written for the lowering (`boundary.md` §9.2), so the
    // first of each the chain finds must come from one package.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("top/beni.json",
        \\{ "platform": true, "name": "top", "platforms": ["../base"], "markup": { "lowering": "strings" } }
    );
    try w.write("base/beni.json",
        \\{ "platform": true, "name": "base", "markup": { "runtime": "markup.js" } }
    );
    try w.write("Main.beni", "x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.runWith(&.{ "check", "--platform=top", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), checked.exit_code);
    try testing.expectEqualStrings(
        "beni: the markup lowering is declared by 'top' and the markup runtime by 'base'; a \"markup\" \"lowering\" and its \"runtime\" must come from one package\n",
        checked.stderr,
    );
}

test "a platform whose runtime module is its whole runtime writes no runtime file" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `browser` names no `"runtime"`: its runtime module `Rt` supplies
    // `run` and every export of the `dom` lowering (`boundary.md` §5.2,
    // §9.2, amended 2026-10-02), so the entry file hands `main` to `Rt`'s
    // `run` and there is no hand-written file to copy.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\view : {} → Html {}
        \\view _ =
        \\    <p>hi</p>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program { init = λ⊤ → {}, update = λ_ m → m, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=browser", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);
    try testing.expectEqualDeep(@as([]const []const u8, &.{
        "Main.mjs",
        "Main.mjs.map",
        "_core/Basics.mjs",
        "_core/Basics.mjs.map",
        // `Rt`'s `stop` names `Task.shutdown` behind a test a release
        // build folds (`boundary.md` §9.8.14, the size pass's amendment).
        "_core/Task.mjs",
        "_core/Task.mjs.map",
        "_main.mjs",
        "_manifest.txt",
        "_platform/Browser.mjs",
        "_platform/Browser.mjs.map",
        "_platform/Rt.mjs",
        "_platform/Rt.mjs.map",
        "index.html",
    }), try treeOf(&w, "out"));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // A development entry loads the program inside a `finally`, so a
    // top-level value that throws stops the page (`boundary.md` §9.8.10
    // (c), #1994).
    try testing.expectEqualStrings(
        \\// Generated by `beni build` (docs/design/boundary.md §5.2): the entry file
        \\// the platform's output shape asks for.
        \\import { Rt$run as run, Rt$loadFailed as loadFailed } from "./_platform/Rt.mjs";
        \\
        \\let loaded = false;
        \\let program;
        \\try {
        \\  program = await import("./Main.mjs");
        \\  loaded = true;
        \\} finally {
        \\  if (!loaded) loadFailed();
        \\}
        \\const { Main$main } = program;
        \\
        \\run(Main$main);
        \\export { Rt$flush as flush } from "./_platform/Rt.mjs";
        \\
    , try w.read("out/_main.mjs"));
}

test "a platform with no runtime file whose runtime module has no run is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // With no `"runtime"`, the runtime module is the only place an export can
    // come from, `run` included: each one it does not declare is reported
    // against the manifest that named the module, and nothing is written.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("bare/beni.json",
        \\{ "platform": true, "name": "bare", "program": "Bare.Program", "markup": { "lowering": "dom", "module": "Bare" } }
    );
    try w.write("bare/Bare.beni",
        \\pub type Program
        \\    = Program String
        \\
        \\
        \\pub program : String → Program
        \\program s =
        \\    Program s
        \\
    );
    try w.write("Main.beni",
        \\import Bare
        \\
        \\
        \\main : Bare.Program
        \\main =
        \\    Bare.program "hi"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=bare", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), built.exit_code);
    const run_missing: diagnostic.Diagnostic = .{
        .code = .foreign_export_mismatch,
        .severity = .@"error",
        .span = .{ .file = "bare/beni.json", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
        .title = "FOREIGN EXPORT MISMATCH",
        .message = "The runtime module `Bare` declares no `pub` value `run`, which the entry file\n" ++
            "hands `main` to, and this platform names no runtime file to supply it.\n" ++
            "\n" ++
            "A platform whose manifest names no `\"runtime\"` has its runtime module as its\n" ++
            "whole runtime (`docs/design/boundary.md` §5.2, §9.2), so the module must declare\n" ++
            "every export: here `run`, taking 1 parameter.",
    };
    var found = false;
    for (built.diagnostics) |d| {
        try testing.expectEqual(diagnostic.Code.foreign_export_mismatch, d.code);
        try testing.expectEqualStrings("bare/beni.json", d.span.file);
        if (std.mem.indexOf(u8, d.message, "`run`") != null) {
            try testing.expectEqualDeep(run_missing, d);
            found = true;
        }
    }
    try testing.expect(found);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

/// A platform over nothing whose runtime is the beni module `Rt` and no
/// file (`boundary.md` §5.2, *A runtime module without markup*), with the
/// manifest `manifest`: `Rt.run` writes the program's text.
fn writeProgramModulePlatform(w: *World, manifest: []const u8) !void {
    try w.write("probe/beni.json", manifest);
    try w.write("probe/Rt.beni",
        \\import Js
        \\
        \\
        \\pub type Program
        \\    = Program String
        \\
        \\
        \\pub program : String → Program
        \\program text =
        \\    Program text
        \\
        \\
        \\pub run : Program → ⊤
        \\run p =
        \\    case p of
        \\        Program text →
        \\            _ = Js.call (Js.get (Js.global "process") "stdout") "write" [ Js.from text ]
        \\            ⊤
        \\
    );
    try w.write("Main.beni",
        \\import Rt exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Rt.program "hi"
        \\
    );
}

test "a platform whose top-level module is its runtime writes no runtime file" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §5.2, *A runtime module without markup* (2026-11-03):
    // a chain with no lowering names its runtime module at the top level,
    // and the entry file hands `main` to the module's `run`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgramModulePlatform(&w,
        \\{ "platform": true, "name": "probe", "program": "Rt.Program", "module": "Rt" }
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=probe", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);
    try testing.expectEqualDeep(@as([]const []const u8, &.{
        "Main.mjs",
        "Main.mjs.map",
        "_main.mjs",
        "_manifest.txt",
        "_platform/Rt.mjs",
        "_platform/Rt.mjs.map",
    }), try treeOf(&w, "out"));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(
        \\// Generated by `beni build` (docs/design/boundary.md §5.2): the entry file
        \\// the platform's output shape asks for.
        \\import { Rt$run as run } from "./_platform/Rt.mjs";
        \\import { Main$main } from "./Main.mjs";
        \\
        \\run(Main$main);
        \\
    , try w.read("out/_main.mjs"));
}

test "a top-level module takes the exports mode" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §9.12 (c), amended 2026-11-04: a runtime module without
    // markup supplies `run` alone, so `"exports": "program"` takes it, and
    // the entry file imports `run` from the module's output.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgramModulePlatform(&w,
        \\{ "platform": true, "name": "probe", "program": "Rt.Program", "module": "Rt", "exports": "program" }
    );
    try w.write("beni.json",
        \\{ "name": "app", "exports": ["Arena"] }
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=probe", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(
        \\// Generated by `beni build` (docs/design/boundary.md §5.2): the entry file
        \\// the platform's output shape asks for.
        \\import { Rt$run as $run } from "./_platform/Rt.mjs";
        \\import { Main$main as $main } from "./Main.mjs";
        \\
        \\const $beniProgram = $run($main);
        \\export default $beniProgram.default;
        \\const $beniExport0 = $beniProgram.exports("Arena");
        \\export { $beniExport0 as Arena };
        \\
    , try w.read("out/_main.mjs"));
}

test "a package that declares both a runtime file and a top-level module is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §5.2: a runtime module without markup is the whole
    // runtime, so a package names it or a `"runtime"`, not both. Known
    // from the chain alone, before a source is read.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgramModulePlatform(&w,
        \\{ "platform": true, "name": "probe", "program": "Rt.Program", "runtime": "runtime.js", "module": "Rt" }
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.runWith(&.{ "check", "--platform=probe", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), checked.exit_code);
    try testing.expectEqualStrings(
        "beni: platform 'probe' declares both \"runtime\" and \"module\"; a runtime module without markup is the whole runtime, so a package names one or the other\n",
        checked.stderr,
    );
}

test "a top-level module in a chain with a markup lowering is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §5.2, §9.2: a chain with a lowering names its runtime
    // module under `"markup"`, written for the lowering; a top-level one
    // beside it would be a second runtime.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("top/beni.json",
        \\{ "platform": true, "name": "top", "platforms": ["../base"], "module": "Rt" }
    );
    try w.write("base/beni.json",
        \\{ "platform": true, "name": "base", "markup": { "lowering": "strings", "module": "Rt" } }
    );
    try w.write("Main.beni", "x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.runWith(&.{ "check", "--platform=top", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), checked.exit_code);
    try testing.expectEqualStrings(
        "beni: platform 'top' declares a top-level \"module\" and 'base' a \"markup\" \"lowering\"; a chain with a markup lowering names its runtime module under \"markup\"\n",
        checked.stderr,
    );
}

test "a top-level module that names no module of the package is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §5.2: `foreign_sibling_missing` against the manifest
    // that named it, at 1:1 with no excerpt, and nothing is written.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgramModulePlatform(&w,
        \\{ "platform": true, "name": "probe", "program": "Rt.Program", "module": "Runtime" }
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=probe", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), built.exit_code);
    try testing.expectEqual(@as(usize, 1), built.diagnostics.len);
    try testing.expectEqualDeep(@as(diagnostic.Diagnostic, .{
        .code = .foreign_sibling_missing,
        .severity = .@"error",
        .span = .{ .file = "probe/beni.json", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
        .title = "MISSING JAVASCRIPT FILE",
        .message = "I cannot find the runtime module `Runtime`.\n" ++
            "\n" ++
            "A platform's manifest may name, in a top-level `\"module\"`, a beni module of its\n" ++
            "own whose `pub` value `run` the entry file hands `main` to\n" ++
            "(`docs/design/boundary.md` §5.2), and this platform has no module of that name.",
    }), built.diagnostics[0]);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

/// A platform whose one module is its own vocabulary, `Voc`, with the markup
/// type `Voc.Node`.
fn writeVocabularyPlatform(w: *World, voc: []const u8) !void {
    try w.write("vocab/beni.json",
        \\{ "platform": true, "name": "vocab", "markup": { "vocabulary": "Voc", "type": "Voc.Node" } }
    );
    try w.write("vocab/Voc.beni", voc);
    try w.write("Main.beni", "x : Int\nx =\n    1\n");
}

test "the vocabulary module may write markup against its own declarations" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `frontend.md` §9.8: the markup edge is never added from a module to
    // itself, so a vocabulary module that writes markup is no cycle, and
    // its markup is typed against the rows it has already checked, read
    // from its own record (`checker-v2.md` §25.2).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeVocabularyPlatform(&w,
        \\pub foreign type Node msg
        \\
        \\
        \\pub element "p"
        \\
        \\
        \\pub view : Node msg
        \\view =
        \\    <p />
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=vocab", "Main.beni" });
    const dumped = try w.runWith(&.{ "dump", "--stage=dispatch", "--platform=vocab", "vocab/Voc.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(usize, 0), checked.diagnostics.len);
    try testing.expectEqual(@as(u8, 0), dumped.exit_code);
    try testing.expectEqualStrings(
        \\module Voc
        \\  decl view evidence=0 arity=0 convention=plain
        \\  markup 3 element Voc.p
        \\
    , dumped.stdout);
}

test "a foreign that mentions the markup type is legal in the platform that names the build's lowering" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `checker-v2.md` §25.2: a `foreign` whose type mentions the markup type
    // reads one lowering's markup, which is right exactly when its own
    // platform names the build's lowering. `top` names `strings` over
    // `html`'s vocabulary, so its `render` is legal; this binary has no
    // lowering called `strings`, and that is the one diagnostic.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("top/beni.json",
        \\{ "platform": true, "name": "top", "platforms": ["html"], "markup": { "lowering": "strings", "runtime": "markup.js" } }
    );
    try w.write("top/Render.beni",
        \\import Html exposing (Html)
        \\
        \\
        \\pub foreign pure render : Html msg → String
        \\
    );
    try w.write("top/Render.js", "export const render = (html) => String(html);\n");
    try w.write("top/markup.js", "export const text = (s) => s;\nexport const map = (h, f) => h;\n");
    try w.write("Main.beni", "x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=top", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), checked.exit_code);
    try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.unknown_markup_lowering, checked.diagnostics[0].code);
}

test "a module the vocabulary module imports that writes markup closes a cycle through the markup edge" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Voc` imports `Card`, and `Card` writes markup, so `Card` depends on
    // `Voc` without importing it (`frontend.md` §9.8): an `import_cycle`,
    // whose message names the markup edge so the circle is legible.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeVocabularyPlatform(&w,
        \\import Card
        \\
        \\
        \\pub foreign type Node msg
        \\
        \\
        \\pub element "p"
        \\
        \\
        \\pub width : Int
        \\width =
        \\    Card.width
        \\
    );
    try w.write("vocab/Card.beni",
        \\pub width : Int
        \\width =
        \\    1
        \\
        \\
        \\view =
        \\    <p />
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=vocab", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), checked.exit_code);
    try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .import_cycle,
        .severity = .@"error",
        .span = .{ .file = "vocab/Card.beni", .start = .{ .line = 7, .col = 5 }, .end = .{ .line = 7, .col = 6 } },
        .title = "IMPORT CYCLE",
        .message = "These modules import each other in a circle:\n" ++
            "\n" ++
            "    Card → Voc → Card\n" ++
            "\n" ++
            "`Card` uses markup, so depends on the vocabulary module `Voc` without importing\n" ++
            "it (`docs/design/frontend.md` §9.8).\n" ++
            "\n" ++
            "Beni compiles modules in dependency order, so a circle has no place to start.\n" ++
            "Move what they share into a module of its own and have both import that.",
    }, checked.diagnostics[0]);
}

test "a vocabulary that names no module of the chain leaves markup with no vocabulary" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("vocab/beni.json",
        \\{ "platform": true, "name": "vocab", "markup": { "vocabulary": "Missing", "type": "Missing.Node" } }
    );
    try w.write("vocab/Voc.beni", "pub x : Int\nx =\n    1\n");
    try w.write("Main.beni", "view =\n    <p />\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=vocab", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), checked.exit_code);
    try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .no_markup_vocabulary,
        .severity = .@"error",
        .span = .{ .file = "Main.beni", .start = .{ .line = 2, .col = 5 }, .end = .{ .line = 2, .col = 6 } },
        .title = "NO MARKUP VOCABULARY",
        .message = "This module writes markup, but there is no markup vocabulary to check it\n" ++
            "against.\n" ++
            "\n" ++
            "Which elements, attributes and events exist is declared by a platform package\n" ++
            "(`pub element`, `pub attribute`, `pub event`), and a module's markup is typed\n" ++
            "against the vocabulary of the platform its build names with `--platform=<name>`.\n" ++
            "The `\"markup\"` `\"vocabulary\"` of this build's platform names no module of the\n" ++
            "platform or the platforms it depends on (`docs/design/boundary.md` §9.2).",
    }, checked.diagnostics[0]);
}

/// The bytes of `out/_main.mjs` of a release build of `args` in `w`.
fn releaseMain(w: *World, args: []const []const u8) ![]const u8 {
    const arena = w.arena.allocator();
    var all: std.ArrayList([]const u8) = .empty;
    try all.appendSlice(arena, &.{ "build", "--release", "--no-source-maps", "--out=out" });
    try all.appendSlice(arena, args);
    const built = try w.run(all.items);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    return w.read("out/_main.mjs");
}

/// A shipped platform's directory in this checkout, absolute.
fn shippedDir(arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    const rel = try std.fmt.allocPrint(arena, "platforms/{s}", .{name});
    return std.Io.Dir.cwd().realPathFileAlloc(testing.io, rel, arena);
}

test "a shipped platform named by its directory builds a program as it does by its name" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // browser-inline.md §8.3, amended 2026-10-19 (the review of #390): the
    // write-set pass reads as the program's own code only the layers above
    // the platform, decided by layer role and not by where a layer is read
    // from, so the platform read from a directory keeps its programs.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const src = try std.Io.Dir.cwd().readFileAlloc(testing.io, "tests/corpus/browser/inline/CounterLocal.beni", arena, .limited(1 << 20));
    try w.write("Main.beni", src);
    const dir = try shippedDir(arena, "browser-inline");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const by_name = try arena.dupe(u8, try releaseMain(&w, &.{ "--platform=browser-inline", "Main.beni" }));
    const by_dir = try releaseMain(&w, &.{ try std.fmt.allocPrint(arena, "--platform={s}", .{dir}), "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(by_name, by_dir);
}

test "a project layer over a shipped platform named by its directory builds as over the shipped one" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The layer is the program's own code either way; the base below it is
    // the platform either way (browser-inline.md §8.3, amended 2026-10-19).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try w.copyTree("tests/corpus/browser/inline/PlatformRecord", "_expected.");
    const dir = try shippedDir(arena, "browser-inline");
    const manifest = try w.read("platform/beni.json");
    const named = try std.mem.replaceOwned(u8, arena, manifest, "\"browser-inline\"", try std.fmt.allocPrint(arena, "\"{s}\"", .{dir}));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const over_shipped = try arena.dupe(u8, try releaseMain(&w, &.{ "--platform=platform", "Main.beni" }));
    try w.write("platform/beni.json", named);
    const over_dir = try releaseMain(&w, &.{ "--platform=platform", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expect(!std.mem.eql(u8, manifest, named));
    try testing.expectEqualStrings(over_shipped, over_dir);
}

test "browser-inline named by its directory keeps a program's keys apart" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The review of #390: with every platform module read from disk taken
    // for the program's own code, `browser-direct` by directory found no
    // program, and the keys' handlers merged. That was red on
    // `browser-direct` alone: on `browser-inline` the platform by directory
    // already built the same page (the test above), and this one only
    // keeps the claim for a program of several keys (`FormLocal`'s six).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const src = try std.Io.Dir.cwd().readFileAlloc(testing.io, "tests/corpus/browser/inline/FormLocal.beni", arena, .limited(1 << 20));
    try w.write("Main.beni", src);
    const dir = try shippedDir(arena, "browser-inline");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const by_name = try arena.dupe(u8, try releaseMain(&w, &.{ "--platform=browser-inline", "Main.beni" }));
    const by_dir = try releaseMain(&w, &.{ try std.fmt.allocPrint(arena, "--platform={s}", .{dir}), "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(by_name, by_dir);
}

test "text imports in layered package dependencies resolve relative to their module" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeLayeredProgram(&w);
    try w.write("top/Top.beni", "import Base\nimport \"./assets/message.wgsl\" as text : String\npub shout : String → Base.Program\nshout _ = Base.say text\n");
    try w.write("top/assets/message.wgsl", "from dependency");
    try w.write("assets/message.wgsl", "wrong cwd");
    const built = try w.run(&.{ "build", "--platform=top", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "from dependency\n" });
    try w.write("top/assets/message.wgsl", "edited dependency");
    const warm = try w.run(&.{ "build", "--platform=top", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), warm.exit_code);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "edited dependency\n" });
}

fn writeGenericRuntime(w: *World, runtime: []const u8) !void {
    try w.write("platform/beni.json",
        \\{"platform":true,"name":"generic","program":"Start.Program","entryKinds":[{"programType":"Start.Program","realm":"node","runtime":"Rt","constructors":[],"launches":[],"parameters":[]}]}
    );
    try w.write("platform/Start.beni",
        \\pub type Program = Program String
        \\
        \\pub make : String → Program
        \\make value = Program value
        \\
        \\pub text : Program → String
        \\text (Program value) = value
        \\
    );
    try w.write("platform/Rt.beni", runtime);
    try w.write("Main.beni",
        \\import Start
        \\
        \\main : Start.Program
        \\main = Start.make "generic runtime"
        \\
    );
}

test "generic entry runtime runs without markup in development and release" {
    // PREPARE: the app never imports Rt, whose run is a metadata root.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeGenericRuntime(&w,
        \\import Js
        \\import Start exposing (Program)
        \\
        \\pub type alias App = Program
        \\
        \\pub run : App → ⊤
        \\run program =
        \\    _ = Js.call (Js.global "console") "log" [ Js.from (Start.text program) ]
        \\    ⊤
        \\
    );

    // EXECUTE and VERIFY OUTPUT: both modes execute the real emitted entry.
    for ([_][]const []const u8{
        &.{ "build", "--platform=platform", "--out=out", "Main.beni" },
        &.{ "build", "--platform=platform", "--release", "--out=out", "Main.beni" },
    }) |args| {
        const built = try w.run(args);
        try testing.expectEqual(@as(u8, 0), built.exit_code);
        try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), built.diagnostics);
        try w.expectProgram("out/_main.mjs", .{ .stdout = "generic runtime\n", .exit_code = 0 });
        try testing.expect(!w.exists("out/_platform/runtime.foreign.mjs"));
    }
}

test "generic entry runtime signature failures agree in check and build" {
    const bad = [_]struct { runtime: []const u8, name: []const u8 }{
        .{ .runtime = "pub run = ⊤\n", .name = "not a function" },
        .{ .runtime = "pub run : Int\nrun = 1\n", .name = "integer value" },
        .{ .runtime = "import Start exposing (Program)\npub run : Program, Int → ⊤\nrun _ _ = ⊤\n", .name = "wrong arity" },
        .{ .runtime = "pub run : Int → ⊤\nrun _ = ⊤\n", .name = "wrong Program" },
        .{ .runtime = "import Start exposing (Program)\npub run : Program → Int\nrun _ = 1\n", .name = "wrong result" },
    };
    for (bad) |scenario| {
        _ = scenario.name;
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeGenericRuntime(&w, scenario.runtime);
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "Main.beni" },
            &.{ "build", "--platform=platform", "--out=out", "Main.beni" },
        }) |args| {
            const result = try w.run(args);
            try testing.expectEqual(@as(u8, 1), result.exit_code);
            try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
            // Diagnostics underline the definition name. Wrong Program has
            // no import and therefore starts on the preceding line.
            const line: u32 = if (std.mem.eql(u8, scenario.name, "not a function")) 1 else if (std.mem.eql(u8, scenario.name, "wrong Program") or std.mem.eql(u8, scenario.name, "integer value")) 2 else 3;
            try testing.expectEqualDeep(diagnostic.Diagnostic{
                .code = .invalid_entry_kind,
                .severity = .@"error",
                .span = .{ .file = "platform/Rt.beni", .start = .{ .line = line, .col = if (line == 1) 5 else 1 }, .end = .{ .line = line, .col = if (line == 1) 8 else 4 } },
                .title = "INVALID ENTRY KIND",
                .message = "`Rt.run` must take exactly one `Start.Program` and return `⊤`, with no evidence\nparameters or specialized type arguments.",
            }, result.diagnostics[0]);
            try testing.expect(!w.exists("out"));
        }
    }
}

test "generic entry runtime cannot suspend through a helper" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeGenericRuntime(&w,
        \\import Duration
        \\import Start exposing (Program)
        \\import Task
        \\
        \\pause : ⊤ → ⊤
        \\pause ⊤ = Task.sleep (Duration.millis 1)
        \\
        \\pub run : Program → ⊤
        \\run _ = pause ⊤
        \\
    );
    for ([_][]const []const u8{
        &.{ "check", "--platform=platform", "Main.beni" },
        &.{ "build", "--platform=platform", "--out=out", "Main.beni" },
    }) |args| {
        const result = try w.run(args);
        try testing.expectEqual(@as(u8, 1), result.exit_code);
        try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
        try testing.expectEqualDeep(diagnostic.Diagnostic{
            .code = .entry_runtime_suspends,
            .severity = .@"error",
            .span = .{ .file = "platform/Rt.beni", .start = .{ .line = 9, .col = 1 }, .end = .{ .line = 9, .col = 4 } },
            .title = "ENTRY RUNTIME SUSPENDS",
            .message = "`Rt.run` may suspend, but the generated entry calls it synchronously. Install\nlisteners, start an owned root fiber, then return; initialization may suspend\ninside that fiber.",
        }, result.diagnostics[0]);
        try testing.expect(!w.exists("out"));
    }
}

test "generic entry runtime metadata is checked rather than silently ignored" {
    const scenarios = [_]struct { kinds: []const u8, message: []const u8 }{
        .{
            .kinds = "[{\"programType\":\"Missing.Program\",\"realm\":\"node\",\"runtime\":\"Rt\",\"constructors\":[],\"launches\":[],\"parameters\":[]}]",
            .message = "I cannot find the entry kind's Program module `Missing`.",
        },
        .{
            .kinds = "[{\"programType\":\"Start.Program\",\"realm\":\"space\",\"runtime\":\"Rt\",\"constructors\":[],\"launches\":[],\"parameters\":[]}]",
            .message = "The entry kind `Start.Program` names unknown realm `space`.",
        },
        .{
            .kinds = "[{\"programType\":\"Start.Program\",\"realm\":\"node\",\"runtime\":\"Missing\",\"constructors\":[],\"launches\":[],\"parameters\":[]}]",
            .message = "The entry kind `Start.Program` needs runtime module `Missing` with a public beni\n`run` value.",
        },
        .{
            .kinds = "[{\"programType\":\"Start.Program\",\"realm\":\"node\",\"runtime\":\"Rt\",\"constructors\":[],\"launches\":[],\"parameters\":[]},{\"programType\":\"Start.Program\",\"realm\":\"node\",\"runtime\":\"Rt\",\"constructors\":[],\"launches\":[],\"parameters\":[]}]",
            .message = "The entry kind `Start.Program` is declared more than once. A Program type\nidentifies one entry kind.",
        },
        .{
            .kinds = "[{\"programType\":\"Start.Program\",\"realm\":\"node\",\"runtime\":\"Rt\",\"constructors\":[{\"name\":\"Start.make\",\"parameter\":0,\"callbackProtocol\":\"handlers\"}],\"launches\":[],\"parameters\":[]}]",
            .message = "The entry constructor `Start.make` needs a closed `handlers` callback record\nwith the protocol's field arities.",
        },
        .{
            .kinds = "[{\"programType\":\"Start.Program\",\"realm\":\"node\",\"runtime\":\"Rt\",\"launches\":[{\"name\":\"Start.text\",\"parameter\":1}],\"constructors\":[],\"parameters\":[]}]",
            .message = "The entry launch `Start.text` has an invalid Program parameter index or type.",
        },
        .{
            .kinds = "[{\"programType\":\"Start.Program\",\"realm\":\"node\",\"runtime\":\"Rt\",\"parameters\":[{\"index\":0,\"role\":\"local\"}],\"constructors\":[],\"launches\":[]}]",
            .message = "The entry kind `Start.Program` has an invalid type-parameter role at index 0.",
        },
    };
    for (scenarios) |scenario| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeGenericRuntime(&w,
            \\import Start exposing (Program)
            \\pub run : Program → ⊤
            \\run _ = ⊤
            \\
        );
        try w.write("platform/beni.json", try std.fmt.allocPrint(w.arena.allocator(), "{{\"platform\":true,\"program\":\"Start.Program\",\"entryKinds\":{s}}}", .{scenario.kinds}));
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "Main.beni" },
            &.{ "build", "--platform=platform", "--out=out", "Main.beni" },
        }) |args| {
            const result = try w.run(args);
            try testing.expectEqual(@as(u8, 1), result.exit_code);
            try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
            try testing.expectEqualDeep(diagnostic.Diagnostic{
                .code = .invalid_entry_kind,
                .severity = .@"error",
                .span = .{ .file = "platform/beni.json", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
                .title = "INVALID ENTRY KIND",
                .message = scenario.message,
            }, result.diagnostics[0]);
            try testing.expect(!w.exists("out"));
        }
    }
}

test "generic entry runtime preserves polymorphic Program arguments" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeGenericRuntime(&w,
        \\import Start
        \\
        \\type alias App a = Start.Program a
        \\
        \\pub run : App a → ⊤
        \\run _ = ⊤
        \\
    );
    try w.write("platform/beni.json",
        \\{"platform":true,"program":"Start.Program","entryKinds":[{"programType":"Start.Program","realm":"node","runtime":"Rt","parameters":[{"index":0,"role":"local"}],"constructors":[],"launches":[]}]}
    );
    try w.write("platform/Start.beni",
        \\pub type Program a = Program a
        \\
        \\pub make : a → Program a
        \\make value = Program value
        \\
    );
    try w.write("Main.beni",
        \\import Start
        \\
        \\main : Start.Program String
        \\main = Start.make "generic runtime"
        \\
    );
    const built = try w.run(&.{ "build", "--platform=platform", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), built.diagnostics);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "", .exit_code = 0 });

    // The same generic contract cannot choose Int, number or evidence for a.
    for ([_][]const u8{
        "import Start\npub run : Start.Program Int → ⊤\nrun _ = ⊤\n",
        "import Start\npub run : Start.Program number → ⊤\nrun _ = ⊤\n",
        "import Start\npub run : Start.Program a → ⊤ where a.eq : a, a → Bool\nrun _ = ⊤\n",
    }) |bad_runtime| {
        try w.write("platform/Rt.beni", bad_runtime);
        const refused = try w.run(&.{ "build", "--platform=platform", "--out=bad", "Main.beni" });
        try testing.expectEqual(@as(u8, 1), refused.exit_code);
        try testing.expectEqual(@as(usize, 1), refused.diagnostics.len);
        try testing.expectEqualDeep(diagnostic.Diagnostic{
            .code = .invalid_entry_kind,
            .severity = .@"error",
            .span = .{ .file = "platform/Rt.beni", .start = .{ .line = 3, .col = 1 }, .end = .{ .line = 3, .col = 4 } },
            .title = "INVALID ENTRY KIND",
            .message = "`Rt.run` must take exactly one `Start.Program` and return `⊤`, with no evidence\nparameters or specialized type arguments.",
        }, refused.diagnostics[0]);
        try testing.expect(!w.exists("bad"));
    }
}

test "generic entry runtime rejects an unresolved callback effect dependency" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeGenericRuntime(&w,
        \\import Start exposing (Program)
        \\pub run : Program → ⊤
        \\run program = Start.invoke program
        \\
    );
    try w.write("platform/Start.beni",
        \\pub type Program = Program (⊤ → ⊤)
        \\
        \\pub make : (⊤ → ⊤) → Program
        \\make body = Program body
        \\
        \\pub invoke : Program → ⊤
        \\invoke (Program body) = body ⊤
        \\
    );
    try w.write("Main.beni",
        \\import Start
        \\
        \\main : Start.Program
        \\main = Start.make (λ⊤ → ⊤)
        \\
    );
    const refused = try w.run(&.{ "check", "--platform=platform", "Main.beni" });
    try testing.expectEqual(@as(u8, 1), refused.exit_code);
    try testing.expectEqual(@as(usize, 1), refused.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .entry_runtime_suspends,
        .severity = .@"error",
        .span = .{ .file = "platform/Rt.beni", .start = .{ .line = 3, .col = 1 }, .end = .{ .line = 3, .col = 4 } },
        .title = "ENTRY RUNTIME SUSPENDS",
        .message = "`Rt.run` may suspend, but the generated entry calls it synchronously. Install\nlisteners, start an owned root fiber, then return; initialization may suspend\ninside that fiber.",
    }, refused.diagnostics[0]);
    try testing.expect(!w.exists("out"));
}

test "generic entry runtime unit result cannot supply exports program" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeGenericRuntime(&w,
        \\import Start exposing (Program)
        \\pub run : Program → ⊤
        \\run _ = ⊤
        \\
    );
    try w.write("platform/beni.json",
        \\{"platform":true,"program":"Start.Program","exports":"program","entryKinds":[{"programType":"Start.Program","realm":"node","runtime":"Rt","constructors":[],"launches":[],"parameters":[]}]}
    );
    for ([_][]const []const u8{
        &.{ "check", "--platform=platform", "Main.beni" },
        &.{ "build", "--platform=platform", "--out=out", "Main.beni" },
    }) |args| {
        const refused = try w.run(args);
        try testing.expectEqual(@as(u8, 1), refused.exit_code);
        try testing.expectEqual(@as(usize, 1), refused.diagnostics.len);
        try testing.expectEqualDeep(diagnostic.Diagnostic{
            .code = .invalid_entry_kind,
            .severity = .@"error",
            .span = .{ .file = "platform/beni.json", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
            .title = "INVALID ENTRY KIND",
            .message = "The generic entry runtime for `Start.Program` returns `⊤`, so it cannot also\nsupply the result required by exports program.",
        }, refused.diagnostics[0]);
        try testing.expect(!w.exists("out"));
    }
}

test "generic entry runtime requires a closed callback record" {
    for ([_]bool{ false, true }) |open| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeGenericRuntime(&w,
            \\import Start exposing (Program)
            \\pub run : Program → ⊤
            \\run _ = ⊤
            \\
        );
        const start = try w.read("platform/Start.beni");
        try w.write("platform/Start.beni", try std.fmt.allocPrint(
            w.arena.allocator(),
            "{s}\npub construct : {{ {s}init : (Int, Int → Int), start : (Int, Int → Int), handle : (Int, Int, Int → Int) }} → Program\nconstruct _ = Program \"callback\"\n",
            .{ start, if (open) "r | " else "" },
        ));
        try w.write("platform/beni.json",
            \\{"platform":true,"program":"Start.Program","entryKinds":[{"programType":"Start.Program","realm":"node","runtime":"Rt","constructors":[{"name":"Start.construct","parameter":0,"callbackProtocol":"handlers"}],"launches":[],"parameters":[]}]}
        );
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "Main.beni" },
            &.{ "build", "--platform=platform", "--out=out", "Main.beni" },
        }) |args| {
            const result = try w.run(args);
            if (!open) {
                try testing.expectEqual(@as(u8, 0), result.exit_code);
                try testing.expectEqual(@as(usize, 0), result.diagnostics.len);
            } else {
                try testing.expectEqual(@as(u8, 1), result.exit_code);
                try testing.expectEqualDeep(&[_]diagnostic.Diagnostic{.{
                    .code = .invalid_entry_kind,
                    .severity = .@"error",
                    .span = .{ .file = "platform/beni.json", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
                    .title = "INVALID ENTRY KIND",
                    .message = "The entry constructor `Start.construct` needs a closed `handlers` callback\nrecord with the protocol's field arities.",
                }}, result.diagnostics);
                try testing.expect(!w.exists("out"));
            }
        }
    }
}

test "generic entry runtime metadata recheck replaces the selected runtime" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeGenericRuntime(&w,
        \\import Start exposing (Program)
        \\pub run : Program → ⊤
        \\run _ = ⊤
        \\
    );
    const first = try w.run(&.{ "build", "--platform=platform", "--out=first", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), first.exit_code);
    try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), first.diagnostics);
    try w.expectProgram("first/_main.mjs", .{ .stdout = "", .exit_code = 0 });

    // The checked interfaces can be cached, but the new manifest selects Other.
    try w.write("platform/Other.beni",
        \\import Js
        \\import Start exposing (Program)
        \\pub run : Program → ⊤
        \\run _ =
        \\    _ = Js.call (Js.global "console") "log" [ Js.from "replacement runtime" ]
        \\    ⊤
        \\
    );
    try w.write("platform/beni.json",
        \\{"platform":true,"program":"Start.Program","entryKinds":[{"programType":"Start.Program","realm":"node","runtime":"Other","constructors":[],"launches":[],"parameters":[]}]}
    );
    const checked = try w.run(&.{ "check", "--platform=platform", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), checked.diagnostics);
    const replacement = try w.run(&.{ "build", "--platform=platform", "--out=second", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), replacement.exit_code);
    try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), replacement.diagnostics);
    try w.expectProgram("second/_main.mjs", .{ .stdout = "replacement runtime\n", .exit_code = 0 });

    // A rejected recheck cannot retain either previously accepted runner.
    try w.write("platform/Other.beni",
        \\import Start exposing (Program)
        \\pub run : Program → Int
        \\run _ = 1
        \\
    );
    for ([_][]const []const u8{
        &.{ "check", "--platform=platform", "Main.beni" },
        &.{ "build", "--platform=platform", "--out=rejected", "Main.beni" },
    }) |args| {
        const refused = try w.run(args);
        try testing.expectEqual(@as(u8, 1), refused.exit_code);
        try testing.expectEqualDeep(&[_]diagnostic.Diagnostic{.{
            .code = .invalid_entry_kind,
            .severity = .@"error",
            .span = .{ .file = "platform/Other.beni", .start = .{ .line = 3, .col = 1 }, .end = .{ .line = 3, .col = 4 } },
            .title = "INVALID ENTRY KIND",
            .message = "`Other.run` must take exactly one `Start.Program` and return `⊤`, with no\nevidence parameters or specialized type arguments.",
        }}, refused.diagnostics);
        try testing.expect(!w.exists("rejected"));
    }
}

test "generic entry runtime requires every manifest table" {
    const tables = [_][]const u8{ "constructors", "launches", "parameters" };
    for (tables, 0..) |_, omitted| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeGenericRuntime(&w,
            \\import Start exposing (Program)
            \\pub run : Program → ⊤
            \\run _ = ⊤
            \\
        );
        var manifest: std.Io.Writer.Allocating = .init(w.arena.allocator());
        try manifest.writer.writeAll("{\"platform\":true,\"program\":\"Start.Program\",\"entryKinds\":[{\"programType\":\"Start.Program\",\"realm\":\"node\",\"runtime\":\"Rt\"");
        for (tables, 0..) |table, index| if (index != omitted) {
            try manifest.writer.print(",\"{s}\":[]", .{table});
        };
        try manifest.writer.writeAll("}]}");
        try w.write("platform/beni.json", manifest.written());
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "Main.beni" },
            &.{ "build", "--platform=platform", "--out=out", "Main.beni" },
        }) |args| {
            const result = try w.runWith(args, .{ .raw_diagnostics = true });
            try testing.expectEqual(@as(u8, 2), result.exit_code);
            try testing.expectEqualStrings("", result.stdout);
            try testing.expectEqualStrings("beni: cannot read 'platform/beni.json': it is not a JSON object\n", result.stderr);
            try testing.expect(!w.exists("out"));
        }
    }
}

test "generic runtime suspension cannot hide behind function type aliases" {
    const cases = [_]struct { annotation: []const u8, aliases: []const u8, imported: bool = false }{
        .{ .annotation = "Runner", .aliases = "pub type alias Runner = Program → ⊤\n" },
        .{ .annotation = "Program → ⊤", .aliases = "" },
        .{ .annotation = "Runner", .aliases = "pub type alias Inner a = a → ⊤\npub type alias Middle a = Inner a\npub type alias Runner = Middle Program\n" },
        .{ .annotation = "Runner", .aliases = "pub type alias Identity a = a\npub type alias Runner = Identity (Program → ⊤)\n" },
        .{ .annotation = "Types.Runner", .aliases = "", .imported = true },
    };
    for (cases) |scenario| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        const runtime = try std.fmt.allocPrint(w.arena.allocator(), "import Start exposing (Program)\nimport Task\n{s}\n{s}\npub run : {s}\nrun _ = Task.yieldNow ⊤\n", .{ if (scenario.imported) "import Types\n" else "", scenario.aliases, scenario.annotation });
        try writeGenericRuntime(&w, runtime);
        if (scenario.imported) try w.write("platform/Types.beni", "import Start exposing (Program)\npub type alias Identity a = a\npub type alias Arrow a = a → ⊤\npub type alias Runner = Identity (Arrow Program)\n");
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "--cache-dir=cache", "--self-profile=cold.json", "Main.beni" },
            &.{ "check", "--platform=platform", "--cache-dir=cache", "--self-profile=warm.json", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--out=out", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--release", "--out=out", "Main.beni" },
        }) |args| {
            const result = try w.run(args);
            try testing.expectEqual(@as(u8, 1), result.exit_code);
            try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
            try testing.expectEqual(diagnostic.Code.entry_runtime_suspends, result.diagnostics[0].code);
            try testing.expectEqualStrings("platform/Rt.beni", result.diagnostics[0].span.file);
            try testing.expectEqualStrings("ENTRY RUNTIME SUSPENDS", result.diagnostics[0].title);
            try testing.expect(!w.exists("out"));
        }
        const Trace = struct { traceEvents: []const struct { args: struct { modules_checked: ?u64 = null } = .{} } };
        for ([_][]const u8{ "cold.json", "warm.json" }, 0..) |name, index| {
            const parsed = try std.json.parseFromSlice(Trace, w.arena.allocator(), try w.read(name), .{ .ignore_unknown_fields = true });
            var found = false;
            for (parsed.value.traceEvents) |event| if (event.args.modules_checked) |count| {
                if (index == 0) try testing.expect(count > 0) else try testing.expectEqual(@as(u64, 0), count);
                found = true;
            };
            try testing.expect(found);
        }
    }
}

test "generic aliased runtime may store a suspending callback without calling it" {
    for ([_]bool{ false, true }) |impure| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeGenericRuntime(&w, try std.fmt.allocPrint(w.arena.allocator(), "import Start exposing (Program)\n{s}\npub type alias Runner = Program → ⊤\npub run : Runner\nrun _ =\n{s}    ⊤\n", .{ if (impure) "import Js\n" else "", if (impure) "    _ = Js.call (Js.global \"console\") \"log\" [ Js.from \"ready\" ]\n" else "" }));
        try w.write("platform/Start.beni",
            \\pub type alias Callback = ⊤ → ⊤
            \\pub type Program = Program Callback
            \\pub make : Callback → Program
            \\make body = Program body
            \\pub invoke : Program → ⊤
            \\invoke (Program body) = body ⊤
            \\
        );
        try w.write("Main.beni", "import Start\nimport Task\nmain : Start.Program\nmain = Start.make Task.yieldNow\n");
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "--cache-dir=cache", "Main.beni" },
            &.{ "check", "--platform=platform", "--cache-dir=cache", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--out=out", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--release", "--out=out", "Main.beni" },
        }, 0..) |args, index| {
            const result = try w.run(args);
            try testing.expectEqual(@as(u8, 0), result.exit_code);
            try testing.expectEqual(@as(usize, 0), result.diagnostics.len);
            if (index >= 2) try w.expectProgram("out/_main.mjs", .{ .stdout = if (impure) "ready\n" else "", .exit_code = 0 });
        }
        // Merely retaining the callback is synchronous; invoking its unresolved
        // effect dependency through the same aliased arrow is not.
        try w.write("platform/Rt.beni", "import Start exposing (Program)\npub type alias Runner = Program → ⊤\npub run : Runner\nrun program = Start.invoke program\n");
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "--cache-dir=cache", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--out=refused", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--release", "--out=refused", "Main.beni" },
        }) |args| {
            const result = try w.run(args);
            try testing.expectEqual(@as(u8, 1), result.exit_code);
            try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
            try testing.expectEqual(diagnostic.Code.entry_runtime_suspends, result.diagnostics[0].code);
            try testing.expect(!w.exists("refused"));
        }
    }
}

// Dedicated workers stay on this test platform until realm and Wire checks ship.
fn writeWorkerPlatform(w: *World) !void {
    for ([_][]const u8{ "beni.json", "Page.beni", "Page.js", "Worker.beni", "Worker.js", "WorkerRuntime.beni", "runtime.js" }) |name| {
        const bytes = try std.Io.Dir.cwd().readFileAlloc(testing.io, try std.fmt.allocPrint(w.arena.allocator(), "tests/platforms/worker/{s}", .{name}), w.arena.allocator(), .limited(world.max_stream_bytes));
        try w.write(try std.fmt.allocPrint(w.arena.allocator(), "platform/{s}", .{name}), bytes);
    }
}

test "worker discovery terminates cycles and emits identical entries at jobs 1 and 8" {
    // PREPARE
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    try w.write("Main.beni",
        \\import Page
        \\import Worker
        \\a : Worker.Program String String ⊤
        \\a = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = handleA }
        \\b : Worker.Program String String ⊤
        \\b = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = handleB }
        \\handleA : String, ⊤, ⊤ → String
        \\handleA message _ _ =
        \\    if message == "shared" then handleB message ⊤ ⊤
        \\    else if message == "nested" then
        \\        _ = Worker.open b
        \\        message
        \\    else "a:" ++ message
        \\handleB : String, ⊤, ⊤ → String
        \\handleB message _ _ =
        \\    if message == "nested" then
        \\        _ = Worker.open a
        \\        message
        \\    else "b:" ++ message
        \\start : ⊤ → ⊤
        \\start _ =
        \\    _ = Worker.open a
        \\    ⊤
        \\main : Page.Program
        \\main = Page.program start
        \\
    );
    for ([_]bool{ false, true }) |release| {
        // EXECUTE
        const flags: []const []const u8 = if (release) &.{"--release"} else &.{};
        const one = try w.run(try std.mem.concat(w.arena.allocator(), []const u8, &.{ &.{ "build", "--platform=platform", "--out=one", "--no-source-maps", "--jobs=1", "Main.beni" }, flags }));
        try testing.expectEqual(@as(u8, 0), one.exit_code);
        try testing.expectEqual(@as(usize, 0), one.diagnostics.len);
        const eight = try w.run(try std.mem.concat(w.arena.allocator(), []const u8, &.{ &.{ "build", "--platform=platform", "--out=eight", "--no-source-maps", "--jobs=8", "Main.beni" }, flags }));
        try testing.expectEqual(@as(u8, 0), eight.exit_code);
        try testing.expectEqual(@as(usize, 0), eight.diagnostics.len);
        // VERIFY OUTPUT AND SIDE EFFECTS
        const files = try w.listFiles("one");
        try testing.expectEqualDeep(files, try w.listFiles("eight"));
        var entries: usize = 0;
        for (files) |path| {
            try testing.expectEqualStrings(try w.read(try std.fmt.allocPrint(w.arena.allocator(), "one/{s}", .{path})), try w.read(try std.fmt.allocPrint(w.arena.allocator(), "eight/{s}", .{path})));
            if (std.mem.startsWith(u8, path, "_workers/") and std.mem.endsWith(u8, path, "/_main.mjs")) entries += 1;
        }
        try testing.expectEqual(@as(usize, 2), entries);
        // Import each projected user module and execute its handler. This
        // catches an initializer order that still follows a descriptor's
        // original body and would read a callback before its binding exists.
        var script: std.ArrayList(u8) = .empty;
        try script.appendSlice(w.arena.allocator(),
            \\const replies=[];
            \\globalThis.self=globalThis;
            \\let message;
            \\globalThis.addEventListener=(kind,callback)=>{if(kind==='message')message=callback};
            \\globalThis.removeEventListener=(kind,callback)=>{if(kind==='message'&&message===callback)message=null};
            \\globalThis.postMessage=value=>replies.push(value);
            \\globalThis.close=()=>{};
            \\
        );
        for (files) |path| {
            if (!std.mem.startsWith(u8, path, "_workers/") or !std.mem.endsWith(u8, path, "/_main.mjs")) continue;
            try script.print(w.arena.allocator(), "await import('./one/{s}');\nawait new Promise(resolve=>setTimeout(resolve,0));\nmessage({{data:'plain'}});\nawait new Promise(resolve=>setTimeout(resolve,0));\n", .{path});
        }
        try script.appendSlice(w.arena.allocator(), "console.log(replies.sort().join(','));\n");
        try w.write("probe.mjs", script.items);
        try w.expectProgram("probe.mjs", .{ .stdout = "a:plain,b:plain\n" });
    }
}

/// The build part of the fingerprint that the one worker entry under `out`
/// installs. The page's descriptor must hold the same fingerprint, which is
/// what a handshake compares.
fn workerBuildFingerprint(w: *World, out: []const u8, page: []const u8) ![]const u8 {
    const arena = w.arena.allocator();
    var fingerprint: ?[]const u8 = null;
    for (try w.listFiles(out)) |path| {
        if (!std.mem.startsWith(u8, path, "_workers/") or !std.mem.endsWith(u8, path, "/_main.mjs")) continue;
        try testing.expect(fingerprint == null);
        const entry = try w.read(try std.fmt.allocPrint(arena, "{s}/{s}", .{ out, path }));
        const install = "globalThis.__beniWorkerFingerprint = \"";
        try testing.expect(std.mem.startsWith(u8, entry, install));
        fingerprint = entry[install.len..][0..std.mem.indexOfScalar(u8, entry[install.len..], '"').?];
    }
    const whole = fingerprint orelse return error.NoWorkerEntry;
    const js = try w.read(try std.fmt.allocPrint(arena, "{s}/{s}", .{ out, page }));
    try testing.expect(std.mem.indexOf(u8, js, try std.fmt.allocPrint(arena, "\"{s}\"", .{whole})) != null);
    try testing.expectEqual(@as(usize, 16 + 1 + 16), whole.len);
    return whole[0..16];
}

// The `emit/` goldens mask the build part of a worker fingerprint (#2285), so
// they cannot see it stop following the sources: this does.
test "a worker's build fingerprint moves with core, the platform, a foreign sibling and the program" {
    // PREPARE
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try writeWorkerPlatform(&w);
    try w.copyTreeInto("core", "mycore", "_");
    try w.write("Main.beni",
        \\import Page
        \\import Worker
        \\
        \\worker : Worker.Program String String ⊤
        \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λmessage _ _ → message }
        \\
        \\start : ⊤ → ⊤
        \\start _ =
        \\    _ = Worker.open worker
        \\    ⊤
        \\
        \\main : Page.Program
        \\main = Page.program start
        \\
    );
    const Edit = struct { path: []const u8, comment: []const u8 };
    const edits = [_]Edit{
        .{ .path = "mycore/Basics.beni", .comment = "-- edited\n" },
        .{ .path = "mycore/List.js", .comment = "// edited\n" },
        .{ .path = "platform/Page.beni", .comment = "-- edited\n" },
        .{ .path = "platform/Worker.js", .comment = "// edited\n" },
        .{ .path = "Main.beni", .comment = "-- edited\n" },
    };
    for ([_]bool{ false, true }) |release| {
        const page = if (release) "_main.mjs" else "Main.mjs";
        const args = try std.mem.concat(arena, []const u8, &.{
            &.{ "build", "--platform=platform", "--core-root=mycore", "--out=out", "--no-source-maps", "Main.beni" },
            if (release) &.{"--release"} else &.{},
        });
        // EXECUTE: the same sources twice, then one comment more in one file.
        var seen: [1 + edits.len][]const u8 = undefined;
        for (0..2) |again| {
            const built = try w.run(args);
            try testing.expectEqual(@as(u8, 0), built.exit_code);
            const build = try workerBuildFingerprint(&w, "out", page);
            if (again == 1) try testing.expectEqualStrings(seen[0], build);
            seen[0] = build;
        }
        for (edits, 1..) |change, i| {
            const before = try w.read(change.path);
            try w.write(change.path, try std.mem.concat(arena, u8, &.{ before, change.comment }));
            const built = try w.run(args);
            try testing.expectEqual(@as(u8, 0), built.exit_code);
            seen[i] = try workerBuildFingerprint(&w, "out", page);
            try w.write(change.path, before);
            // VERIFY OUTPUT AND SIDE EFFECTS
            for (seen[0..i]) |earlier| if (std.mem.eql(u8, earlier, seen[i])) {
                std.debug.print("an edit of {s} does not move the worker build fingerprint (release: {})\n", .{ change.path, release });
                return error.FingerprintDidNotMove;
            };
        }
    }
}

test "worker runtime factories are diagnosed before writing any output" {
    // PREPARE
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    try w.write("Main.beni",
        \\import Page
        \\import Worker
        \\
        \\factory : ⊤ → Worker.Program String String ⊤
        \\factory _ = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λmessage _ _ → message }
        \\
        \\start : ⊤ → ⊤
        \\start _ =
        \\    _ = Worker.open (factory ⊤)
        \\    ⊤
        \\
        \\main : Page.Program
        \\main = Page.program start
        \\
    );
    // EXECUTE
    const result = try w.run(&.{ "build", "--platform=platform", "--out=out", "Main.beni" });
    // VERIFY OUTPUT AND SIDE EFFECTS
    try testing.expectEqual(@as(u8, 1), result.exit_code);
    try testing.expectEqualDeep(&[_]diagnostic.Diagnostic{.{
        .code = .worker_entry_not_static,
        .severity = .@"error",
        .span = .{ .file = "Main.beni", .start = .{ .line = 9, .col = 9 }, .end = .{ .line = 9, .col = 20 } },
        .title = "WORKER ENTRY NOT STATIC",
        .message = "This launch needs a top-level Program declaration, or a finite choice between\nsuch references. A runtime factory cannot define a worker entry.",
    }}, result.diagnostics);
    try testing.expect(!w.exists("out"));
}

test "worker launch URLs stay relative to their module under release specialization" {
    // PREPARE
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    try w.write("Nested/Open.beni",
        \\import Worker
        \\worker : Worker.Program String String ⊤
        \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λmessage _ _ → message }
        \\pub open : ⊤ → ⊤
        \\open _ =
        \\    _ = Worker.open worker
        \\    ⊤
        \\
    );
    try w.write("Main.beni",
        \\import Page
        \\import Worker
        \\import Nested.Open
        \\worker : Worker.Program String String ⊤
        \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λmessage _ _ → message }
        \\start : ⊤ → ⊤
        \\start _ =
        \\    _ = Worker.open worker
        \\    Nested.Open.open ⊤
        \\main : Page.Program
        \\main = Page.program start
        \\
    );
    try w.write("probe.mjs",
        \\import {existsSync} from 'node:fs';
        \\import {fileURLToPath} from 'node:url';
        \\let launches = 0;
        \\globalThis.Worker = class {
        \\  constructor(url) {
        \\    if (!existsSync(fileURLToPath(url))) throw new Error(`launch points outside emitted worker tree: ${url}`);
        \\    launches++;
        \\  }
        \\  addEventListener() {}
        \\};
        \\await import('./out/_main.mjs');
        \\console.log(`launched ${launches} workers`);
        \\
    );
    for ([_]bool{ false, true }) |release| {
        // EXECUTE
        const args = try std.mem.concat(w.arena.allocator(), []const u8, &.{
            &.{ "build", "--root=.", "--platform=platform", "--out=out", "Main.beni", "Nested/Open.beni" },
            if (release) &.{"--release"} else &.{},
        });
        const result = try w.run(args);
        // VERIFY OUTPUT AND SIDE EFFECTS
        try testing.expectEqual(@as(u8, 0), result.exit_code);
        try testing.expectEqual(@as(usize, 0), result.diagnostics.len);
        try w.expectProgram("probe.mjs", .{ .stdout = "launched 2 workers\n" });
    }
}

test "worker Wire rejects function fields and native values" {
    const cases = [_]struct { message: []const u8, path: []const u8, reason: []const u8, line: u32 = 8, col: u32 = 9, end_col: u32 = 20, generic: bool = false }{
        .{ .message = "{ callback : (⊤ → ⊤) }", .path = "message.callback", .reason = "a function" },
        .{ .message = "{ raw : Worker.Raw }", .path = "message.raw", .reason = "the native type `Js.Value`" },
        .{ .message = "{ callback : (⊤ → ⊤) }", .path = "message.callback", .reason = "a function", .generic = true },
        .{ .message = "{ raw : Worker.Raw }", .path = "message.raw", .reason = "the native type `Js.Value`", .generic = true },
        .{ .message = "{ outer : { inner : { callback : (⊤ → ⊤) } } }", .path = "message.outer.inner.callback", .reason = "a function" },
    };
    for (cases) |scenario| {
        // PREPARE
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeWorkerPlatform(&w);
        // Expose the native alias from the same platform as the transport.
        const worker = try w.read("platform/Worker.beni");
        try w.write("platform/Worker.beni", try std.fmt.allocPrint(w.arena.allocator(), "{s}\n\npub type alias Raw = Js.Value\n", .{worker}));
        try w.write("Main.beni", try std.fmt.allocPrint(w.arena.allocator(), "import Page\nimport Worker\n\nworker : Worker.Program {s} String ⊤\nworker = Worker.program {{ init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λ_ _ _ → \"ok\" }}\n{s}main : Page.Program\nmain = Page.program (λ_ →\n    _ = Worker.open {s}\n    ⊤)\n", .{
            if (scenario.generic) "a" else scenario.message,
            if (scenario.generic) try std.fmt.allocPrint(w.arena.allocator(), "specific : Worker.Program {s} String ⊤\nspecific = worker\n", .{scenario.message}) else "",
            if (scenario.generic) "specific" else "worker",
        }));
        for ([_][]const []const u8{
            &.{ "check", "--platform=platform", "--cache-dir=cache", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--out=out", "Main.beni" },
            &.{ "build", "--platform=platform", "--cache-dir=cache", "--release", "--out=out", "Main.beni" },
        }) |args| {
            // EXECUTE
            const result = try w.run(args);
            // VERIFY OUTPUT AND SIDE EFFECTS
            try testing.expectEqual(@as(u8, 1), result.exit_code);
            const message = try std.fmt.allocPrint(w.arena.allocator(), "Message field `{s}` cannot cross a worker boundary:\n\nIt contains {s}.\n\nConvert it to a concrete Wire value before sending it.", .{ scenario.path, scenario.reason });
            try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{.{
                .code = .worker_message_not_serializable,
                .severity = .@"error",
                .span = .{ .file = "Main.beni", .start = .{ .line = scenario.line + @as(u32, if (scenario.generic) 2 else 0), .col = scenario.col }, .end = .{ .line = scenario.line + @as(u32, if (scenario.generic) 2 else 0), .col = scenario.end_col } },
                .title = "WORKER MESSAGE NOT SERIALIZABLE",
                .message = message,
            }}), result.diagnostics);
            try testing.expect(!w.exists("out"));
        }
    }
}

// A worker message type that holds a type of another module, and that type
// has a private constructor too deep to read: the diamond of aliases passes
// the reader's bound at 256 levels (checker-v2.md §7.4). The module of the
// type reports the depth at the declaration. The Wire check of the importer
// reads the same constructor and meets the hole, and it adds no message: a
// hole has one message, where it was made (§12.2). Before, the importer got
// WORKER MESSAGE NOT SERIALIZABLE ("an unresolved type"), and no module had
// the depth message.
//
// The importer has no error of its own, so the cache keeps it. Two things
// must hold with one cache. The module with the error is checked again in
// each run, so the importer knows the error. And when the type is fixed, the
// importer is checked again: its quiet answer was about the hole, and the
// type holds a function, which Wire refuses.
test "worker Wire says nothing about a type that its module reported as too deep to read" {
    // PREPARE
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    const arena = w.arena.allocator();
    var chain: std.ArrayList(u8) = .empty;
    try chain.appendSlice(arena, "type alias A0 a =\n    a\n\n\n");
    for (1..257) |i| try chain.print(arena, "type alias A{d} a =\n    A{d} (A{d} a)\n\n\n", .{ i, i - 1, i - 1 });
    try chain.appendSlice(arena, "type alias Fn =\n    Int → Int\n\n\ntype Hidden\n");
    const types = "    | I Int\n\n\npub type T\n    = T Hidden\n    | B Int\n";
    try w.write("Chain.beni", try std.mem.concat(arena, u8, &.{ chain.items, "    = H (A256 Fn)\n", types }));
    const main =
        \\import Page
        \\import Worker
        \\import Chain
        \\
        \\
        \\worker : Worker.Program { t : Chain.T } String ⊤
        \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λ_ _ _ → "ok" }
        \\
        \\
        \\main : Page.Program
        \\main = Page.program (λ_ →
        \\    _ = Worker.open worker
        \\    ⊤)
        \\
    ;
    try w.write("Main.beni", main);
    const too_deep: diagnostic.Diagnostic = .{
        .code = .nesting_too_deep,
        .severity = .@"error",
        .span = .{ .file = "Chain.beni", .start = .{ .line = 1034, .col = 10 }, .end = .{ .line = 1034, .col = 14 } },
        .title = "NESTING TOO DEEP",
        .message = "This type is nested more than 512 levels deep, which is more than I can\n" ++
            "read.\n" ++
            "\n" ++
            "I gave up part way down, so I cannot check this declaration or anything\n" ++
            "that uses it. Give the inner part a `type alias` of its own and write\n" ++
            "that name here instead.\n",
    };
    const a_function: diagnostic.Diagnostic = .{
        .code = .worker_message_not_serializable,
        .severity = .@"error",
        .span = .{ .file = "Main.beni", .start = .{ .line = 12, .col = 9 }, .end = .{ .line = 12, .col = 20 } },
        .title = "WORKER MESSAGE NOT SERIALIZABLE",
        .message = "Message field `message.t.T[0].H[0]` cannot cross a worker boundary:\n\nIt contains a function.\n\nConvert it to a concrete Wire value before sending it.",
    };
    // Four checks with one cache. `checked` is how many modules the run must
    // check again, null for the cold run (the platform and core too).
    const Run = struct { checked: ?u64, expected: diagnostic.Diagnostic };
    const runs = [_]Run{
        // Cold.
        .{ .checked = null, .expected = too_deep },
        // Warm: the module with the error again, the importer from the cache.
        .{ .checked = 1, .expected = too_deep },
        // After an edit of the importer only.
        .{ .checked = 2, .expected = too_deep },
        // After the type is fixed, 250 levels deep: the importer again.
        .{ .checked = 2, .expected = a_function },
    };
    const Trace = struct { traceEvents: []const struct { args: struct { modules_checked: ?u64 = null } = .{} } };
    for (runs, 0..) |run, i| {
        if (i == 2) try w.write("Main.beni", main ++ "\n\n-- An edit, so that this module is checked again.\n");
        if (i == 3) try w.write("Chain.beni", try std.mem.concat(arena, u8, &.{ chain.items, "    = H (A250 Fn)\n", types }));
        // EXECUTE
        const r = try w.run(&.{ "check", "--self-profile=profile.json", "--root=.", "--platform=platform", "--cache-dir=cache", "Main.beni", "Chain.beni" });
        // VERIFY OUTPUT
        try testing.expectEqual(@as(u8, 1), r.exit_code);
        try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{run.expected}), r.diagnostics);
        const trace = try std.json.parseFromSlice(Trace, arena, try w.read("profile.json"), .{ .ignore_unknown_fields = true });
        var checked: ?u64 = null;
        for (trace.value.traceEvents) |event| if (event.args.modules_checked) |count| {
            checked = count;
        };
        if (run.checked) |count| try testing.expectEqual(@as(?u64, count), checked) else try testing.expect(checked.? > 2);
    }
    // VERIFY SIDE EFFECTS
    const built = try w.run(&.{ "build", "--root=.", "--platform=platform", "--cache-dir=cache", "--out=out", "Main.beni", "Chain.beni" });
    try testing.expectEqual(@as(u8, 1), built.exit_code);
    try testing.expect(!w.exists("out"));
}

test "worker Wire obligations survive generic helpers and warm interfaces" {
    for ([_]bool{ false, true }) |field_role| {
        // PREPARE
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeWorkerPlatform(&w);
        if (field_role) try w.write("platform/beni.json",
            \\{"platform":true,"name":"wire-path-test","program":"Page.Program","runtime":"runtime.js","entryKinds":[{"programType":"Worker.Program","realm":"dedicatedWorker","runtime":"WorkerRuntime","constructors":[{"name":"Worker.program","parameter":0,"callbackProtocol":"handlers"}],"launches":[{"name":"Worker.open","parameter":0}],"parameters":[{"index":0,"path":["wire"],"role":"wire"},{"index":1,"role":"wire"},{"index":2,"role":"local"}]}]}
        );
        try w.write("Forward.beni",
            \\import Worker
            \\worker : Worker.Program a String ⊤
            \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λ_ _ _ → "ok" }
            \\pub forward : a → ⊤
            \\forward value =
            \\    case Worker.open worker of
            \\        Ok handle → Worker.send handle value
            \\        Err _ → ⊤
            \\
        );
        try w.write("Main.beni", if (field_role)
            "import Page\nimport Forward\nmain : Page.Program\nmain = Page.program (λ_ → Forward.forward { wire = \"ok\", local = λ_ → ⊤ })\n"
        else
            "import Page\nimport Forward\nmain : Page.Program\nmain = Page.program (λ_ → Forward.forward \"ok\")\n");
        // EXECUTE: the second check reads the helper's cached interface.
        for (0..2) |_| {
            const good = try w.run(&.{ "check", "--self-profile=warm.json", "--root=.", "--platform=platform", "--cache-dir=cache", "Main.beni", "Forward.beni" });
            // Checking discharges generic Wire obligations without launching a worker.
            try testing.expectEqual(@as(u8, 0), good.exit_code);
            try testing.expectEqual(@as(usize, 0), good.diagnostics.len);
        }
        const Trace = struct { traceEvents: []const struct { args: struct { modules_checked: ?u64 = null } = .{} } };
        const trace = try std.json.parseFromSlice(Trace, w.arena.allocator(), try w.read("warm.json"), .{ .ignore_unknown_fields = true });
        var warm = false;
        for (trace.value.traceEvents) |event| if (event.args.modules_checked) |count| {
            try testing.expectEqual(@as(u64, 0), count);
            warm = true;
        };
        try testing.expect(warm);
        try w.write("Main.beni", if (field_role)
            "import Page\nimport Forward\nmain : Page.Program\nmain = Page.program (λ_ → Forward.forward { wire = λ_ → ⊤, local = \"ok\" })\n"
        else
            "import Page\nimport Forward\nmain : Page.Program\nmain = Page.program (λ_ → Forward.forward (λ_ → ⊤))\n");
        const bad = try w.run(&.{ "check", "--root=.", "--platform=platform", "--cache-dir=cache", "Main.beni", "Forward.beni" });
        // VERIFY OUTPUT AND SIDE EFFECTS
        try testing.expectEqual(@as(u8, 1), bad.exit_code);
        try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{.{
            .code = .worker_message_not_serializable,
            .severity = .@"error",
            .span = .{ .file = "Main.beni", .start = .{ .line = 4, .col = 27 }, .end = .{ .line = 4, .col = 42 } },
            .title = "WORKER MESSAGE NOT SERIALIZABLE",
            .message = if (field_role)
                "Message field `message.wire` cannot cross a worker boundary:\n\nIt contains a function.\n\nConvert it to a concrete Wire value before sending it."
            else
                "Message field `message` cannot cross a worker boundary:\n\nIt contains a function.\n\nConvert it to a concrete Wire value before sending it.",
        }}), bad.diagnostics);
        try testing.expect(!w.exists("out"));
    }
}

test "worker Wire follows opaque payload layouts across warm caches" {
    // PREPARE
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    try w.write("Main.beni",
        \\import Page
        \\import Worker
        \\import Box
        \\import String
        \\worker : Worker.Program Box.Box Box.Box ⊤
        \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λmessage _ _ → message }
        \\main : Page.Program
        \\main = Page.program (λ_ →
        \\    case Worker.open worker of
        \\        Ok handle →
        \\            suffix = case [ 0, 1, 2 ] of
        \\                [ _, …tail ] → tail
        \\                _ → []
        \\            Worker.receive handle (λmessage → Page.text (String.fromInt (Box.sum message)))
        \\            Worker.send handle (Box.make suffix)
        \\        Err _ → Page.text "open failed")
        \\
    );
    try w.write("probe.mjs",
        \\globalThis.Worker = class {
        \\  addEventListener(name, callback) { if (name === 'message') this.message = callback; }
        \\  postMessage(value) { this.message({data: structuredClone(value)}); }
        \\};
        \\const output = {set textContent(value) { console.log(value); }};
        \\globalThis.document = {querySelector() { return output; }};
        \\await import('./out/_main.mjs');
        \\
    );
    for ([_][]const u8{ "values", "renamed" }) |field| {
        try w.write("platform/Box.beni", try std.fmt.allocPrint(w.arena.allocator(), "import List\npub opaque type Box = Box {{ {s} : List Int }}\npub make : List Int → Box\nmake values = Box {{ {s} = values }}\npub sum : Box → Int\nsum (Box record) = List.sum record.{s}\n", .{ field, field, field }));
        // EXECUTE: the second build changes a private representation while
        // retaining every public value signature and structural marker.
        const built = try w.run(&.{ "build", "--platform=platform", "--cache-dir=cache", "--out=out", "Main.beni" });
        try testing.expectEqual(@as(u8, 0), built.exit_code);
        try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), built.diagnostics);
        // VERIFY OUTPUT: the compiled plan must normalize the new payload
        // path before the real native structured clone runs.
        try w.expectProgram("probe.mjs", .{ .stdout = "3\n" });
    }
}

test "worker Wire walks a message type that recurs with larger arguments" {
    // A type whose recursive position takes larger arguments has no finite
    // plan (workers.md §5, *Types that recur with growing arguments*). The
    // build ends in both modes, and the plan's type-variable walk turns the
    // List view inside the payload into an array before structured clone.
    const cases = [_]struct { fixture: []const u8, stdout: []const u8 }{
        .{ .fixture = "PolyRecursiveFork", .stdout = "{\"$\":\"Lists\",\"a\":{\"$\":\"Pairs\",\"a\":{\"$\":\"Leaf\",\"a\":{\"a\":[1,2,3],\"b\":[4]}}}}\n" },
        .{ .fixture = "PolyRecursiveNest", .stdout = "{\"$\":\"Deeper\",\"a\":{\"$\":\"Deeper\",\"a\":{\"$\":\"Done\",\"a\":[[1,2,3],[4]]}}}\n" },
    };
    for (cases) |case| for ([_]bool{ false, true }) |release| {
        // PREPARE
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeWorkerPlatform(&w);
        const source = try std.Io.Dir.cwd().readFileAlloc(testing.io, try std.fmt.allocPrint(w.arena.allocator(), "tests/corpus/browser/dedicated/{s}/Main.beni", .{case.fixture}), w.arena.allocator(), .limited(world.max_stream_bytes));
        try w.write("Main.beni", source);
        try w.write("probe.mjs",
            \\let click = null;
            \\globalThis.Worker = class {
            \\  addEventListener(name, callback) { if (name === 'message') this.message = callback; }
            \\  postMessage(value) { console.log(JSON.stringify(structuredClone(value))); }
            \\};
            \\const element = () => ({dataset: {}, addEventListener(_, callback) { click = callback; }, appendChild() {}});
            \\globalThis.document = {body: element(), createElement: element, querySelector: element};
            \\await import('./out/_main.mjs');
            \\click();
            \\
        );
        // EXECUTE
        const args: []const []const u8 = if (release) &.{ "build", "--release", "--platform=platform", "--out=out", "Main.beni" } else &.{ "build", "--platform=platform", "--out=out", "Main.beni" };
        const built = try w.run(args);
        // VERIFY OUTPUT AND SIDE EFFECTS
        try testing.expectEqual(@as(u8, 0), built.exit_code);
        try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), built.diagnostics);
        try w.expectProgram("probe.mjs", .{ .stdout = case.stdout });
    };
}

test "obsolete platform-wide page host is refused before output" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("platform/beni.json",
        \\{"platform":true,"name":"stale","program":"App.Program","runtime":"runtime.js","host":"page"}
    );
    try w.write("platform/App.beni", "pub foreign type Program\n\n\npub foreign pure app : Program\n");
    try w.write("platform/App.js", "export const app = null;\n");
    try w.write("platform/runtime.js", "export const run = (program) => null;\n");
    try w.write("Main.beni", "import App\n\n\nmain : App.Program\nmain = App.app\n");
    const result = try w.run(&.{ "build", "--platform=platform", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 1), result.exit_code);
    try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.obsolete_host_promise, result.diagnostics[0].code);
    try testing.expect(!w.exists("out"));
}

test "native callable loading validates the trusted core signature" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "core", "_expected.");
    try w.write("core/Browser/Host/TextEncoder.beni",
        \\pub foreign type TextEncoder
        \\
        \\
        \\pub foreign impure create : String → TextEncoder
        \\
    );
    try w.write("Main.beni",
        \\import Browser.Host.TextEncoder as TextEncoder
        \\
        \\
        \\pub value = TextEncoder.create "invalid signature"
        \\
    );
    const result = try w.run(&.{ "check", "--core-root=core", "Main.beni" });
    try testing.expectEqual(@as(u8, 1), result.exit_code);
    try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.invalid_native_binding, result.diagnostics[0].code);
}

test "worker realm obligations survive generic imported writers and warm interfaces" {
    // PREPARE: the updater is inferred in a different module. The page and
    // worker use separate cells, so a portable instantiation remains valid.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    try w.copyTree("tests/corpus/browser/dedicated/RealmGenericPageWorkerSafe", "_expected.");
    try w.write("Storage.beni", "import Ref\n\n\npub store : Ref.Ref a, a → ⊤\nstore r x = Ref.set r x\n");
    const original = try w.read("Main.beni");
    const imported = try std.mem.replaceOwned(u8, w.arena.allocator(), original, "import Ref", "import Ref\nimport Storage");
    const source = try std.mem.replaceOwned(u8, w.arena.allocator(), imported, "store r x = Ref.set r x", "store r x = Storage.store r x");
    try w.write("Main.beni", source);
    // EXECUTE AND VERIFY: warm compilation must read the published generic
    // obligation while keeping the page's DOM instantiation independent.
    for (0..2) |_| {
        const good = try w.run(&.{ "build", "--platform=platform", "--cache-dir=cache", "--out=out", "--self-profile=warm.json", "Main.beni", "Storage.beni" });
        try testing.expectEqual(@as(u8, 0), good.exit_code);
        try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), good.diagnostics);
    }
    const Trace = struct { traceEvents: []const struct { args: struct { modules_checked: ?u64 = null } = .{} } };
    const trace = try std.json.parseFromSlice(Trace, w.arena.allocator(), try w.read("warm.json"), .{ .ignore_unknown_fields = true });
    var warm = false;
    for (trace.value.traceEvents) |event| if (event.args.modules_checked) |count| {
        try testing.expectEqual(@as(u64, 0), count);
        warm = true;
    };
    try testing.expect(warm);

    // Changing only the caller must discharge the same cached obligation at
    // its new callback type, and must leave no partially written output.
    try w.copyTree("tests/corpus/build/bad/dedicated/RealmGenericImported", "_expected.");
    const expected_bytes = try std.Io.Dir.cwd().readFileAlloc(testing.io, "tests/corpus/build/bad/dedicated/RealmGenericImported/_expected.diag", w.arena.allocator(), .limited(world.max_stream_bytes));
    const expected = try std.json.parseFromSlice([]const diagnostic.Diagnostic, w.arena.allocator(), expected_bytes, .{});
    for (0..2) |_| {
        const bad = try w.run(&.{ "build", "--platform=platform", "--cache-dir=cache", "--out=refused", "Main.beni", "Storage.beni" });
        try testing.expectEqual(@as(u8, 1), bad.exit_code);
        try testing.expectEqualDeep(expected.value, bad.diagnostics);
        try testing.expect(!w.exists("refused"));
    }
}

test "worker kept-code globals refuse raw page access through indirect routes" {
    // A refusal names the last declaration on the path that the program can
    // name, and then the private one that holds the access (`boundary.md`
    // §9.1, *The name a refusal gives*; #2448): `Browser.Address` is
    // `browser-base`'s private module, and `Probe.page` is not `pub`.
    const scenarios = [_]struct { body: []const u8, owner: []const u8, global: []const u8, private: ?[]const u8 = null }{
        .{ .body = "pub read _ = Js.to (Js.get (Js.global \"document\") \"title\")", .owner = "Probe.read", .global = "document" },
        .{ .body = "pub read _ =\n    Navigation.reloadPage ⊤\n    \"ok\"", .owner = "Browser.Navigation.reloadPage", .global = "location.reload", .private = "Browser.Address.reload" },
        .{ .body = "pub read _ =\n    _ = Navigation.loadPage \"/worker\"\n    \"ok\"", .owner = "Browser.Navigation.loadPage", .global = "location.assign", .private = "Browser.Address.load" },
        .{ .body = "page _ = Js.to (Js.get (Js.global \"document\") \"title\")\ninvoke f = f 0\npub read n = invoke page", .owner = "Probe.read", .global = "document", .private = "Probe.page" },
        .{ .body = "page _ = Js.to (Js.get (Js.global \"document\") \"title\")\npub read n =\n    pair = { good = λ_ → \"ok\", bad = page }\n    pair.bad n", .owner = "Probe.read", .global = "document", .private = "Probe.page" },
        .{ .body = "page _ = Js.to (Js.get (Js.global \"document\") \"title\")\npub read n = Task.join (Task.spawn (λ⊤ → page n))", .owner = "Probe.read", .global = "document", .private = "Probe.page" },
        .{ .body = "page n = Js.to (Js.get (Js.global \"document\") \"title\")\npub read n = Js.to (Js.apply (Js.from page) [ Js.from n ])", .owner = "Probe.read", .global = "document", .private = "Probe.page" },
        .{ .body = "title = Js.get (Js.global \"document\") \"title\"\npub read _ = Js.to title", .owner = "Probe.read", .global = "document", .private = "Probe.title" },
        .{ .body = "pub read n = Js.to (Js.get (Js.global (if n == 0 then \"document\" else \"window\")) \"title\")", .owner = "Probe.read", .global = "(computed)" },
    };
    var unexpected_acceptance = false;
    for (scenarios, 0..) |scenario, si| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeWorkerPlatform(&w);
        const manifest = try w.read("platform/beni.json");
        try w.write("platform/beni.json", try std.mem.replaceOwned(u8, w.arena.allocator(), manifest, "\"name\": \"worker-test\",", "\"name\": \"worker-test\",\"platforms\":[\"browser\"],\"reexports\":[\"Browser.Navigation\"],"));
        try w.write("platform/Probe.beni", try std.fmt.allocPrint(w.arena.allocator(), "import Js\nimport Task\nimport Browser.Navigation as Navigation\n{s}\n", .{scenario.body}));
        try w.write("Main.beni",
            \\import Page
            \\import Worker
            \\import Probe
            \\worker : Worker.Program String String ⊤
            \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λ_ _ _ → Probe.read 0 }
            \\main : Page.Program
            \\main = Page.program (λ_ →
            \\    _ = Worker.open worker
            \\    ⊤)
        );
        for ([_]bool{ false, true }) |release| {
            const args = try std.mem.concat(w.arena.allocator(), []const u8, &.{ &.{ "build", "--platform=platform", "--out=out", "Main.beni" }, if (release) &.{"--release"} else &.{} });
            const result = try w.run(args);
            if (result.exit_code == 0) {
                std.debug.print("unexpected acceptance: route {d}, release {any}\n", .{ si, release });
                unexpected_acceptance = true;
                continue;
            }
            try testing.expectEqual(@as(u8, 1), result.exit_code);
            try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
            var actual = result.diagnostics[0];
            actual.message = try std.mem.replaceOwned(u8, w.arena.allocator(), actual.message, "\n", " ");
            const note = if (scenario.private) |private| try std.fmt.allocPrint(w.arena.allocator(), "  The access is in `{s}`, which is private to the platform.", .{private}) else "";
            try testing.expectEqualDeep(diagnostic.Diagnostic{
                .code = .worker_realm_violation,
                .severity = .@"error",
                .span = .{ .file = "Main.beni", .start = .{ .line = 5, .col = 1 }, .end = .{ .line = 5, .col = 7 } },
                .title = "WORKER REALM VIOLATION",
                .message = try std.fmt.allocPrint(w.arena.allocator(), "`{s}` uses JavaScript access `{s}`, which is not proved available in entry realm `dedicatedWorker`.{s}", .{ scenario.owner, scenario.global, note }),
            }, actual);
            try testing.expect(!w.exists("out"));
        }
    }
    try testing.expect(!unexpected_acceptance);
}

/// A platform package with a private module `Engine` and a public one,
/// `Open`, whose functions only call it: `boundary.md` §9.1, *The name a
/// refusal gives*.
fn writePrivateEngine(w: *World) !void {
    try w.write("engine/beni.json", "{ \"platform\": true, \"name\": \"engine\" }\n");
    try w.write("engine/Engine.js", "export const harmless = (_) => \"\";\nexport const sibling = (_) => String(globalThis.document.title);\n");
    try w.write("engine/Engine.beni",
        \\import Js
        \\
        \\
        \\pub foreign impure harmless : ⊤ → String
        \\
        \\
        \\pub foreign impure sibling : ⊤ → String
        \\
        \\
        \\pub absent : ⊤ → String
        \\absent ⊤ = Js.to (Js.get (Js.global "document") "title")
        \\
        \\
        \\pub dynamic : ⊤ → String
        \\dynamic ⊤ = Js.to (Js.apply (Js.global "eval") [ Js.from "1" ])
        \\
        \\
        \\pub timer : ⊤ → String
        \\timer ⊤ = Js.to (Js.apply (Js.global "setTimeout") [ Js.from "x()" ])
        \\
        \\
        \\pub imports : ⊤ → String
        \\imports ⊤ = Js.to (Js.apply (Js.global "importScripts") [ Js.from "/x.js" ])
        \\
        \\
        \\pub seed : String
        \\seed = Js.to (Js.get (Js.global "location") "href")
        \\
        \\
        \\pub seeded : ⊤ → String
        \\seeded ⊤ = seed
        \\
        \\
        \\pub type Page
        \\    = Page
        \\
        \\
        \\pub title : Page, ⊤ → String
        \\title _ ⊤ = Js.to (Js.get (Js.global "document") "title")
        \\
        \\
        \\pub address : Page, ⊤ → String
        \\address _ ⊤ = seed
    );
    var open: std.ArrayList(u8) = .empty;
    try open.appendSlice(w.arena.allocator(), "import Engine\n");
    for ([_][]const u8{ "absent", "dynamic", "timer", "imports", "harmless", "sibling", "seeded" }) |name| {
        try open.print(w.arena.allocator(), "\n\npub {s} : ⊤ → String\n{s} ⊤ = Engine.{s} ⊤\n", .{ name, name, name });
    }
    try open.appendSlice(w.arena.allocator(), "\n\npub page : Engine.Page\npage = Engine.Page\n");
    try w.write("engine/Open.beni", open.items);
}

test "a worker refusal inside a private platform module names the public function" {
    const scenarios = [_]struct { name: []const u8, code: diagnostic.Code = .worker_realm_violation, message: []const u8, sibling: bool = false }{
        .{ .name = "absent", .message = "`Open.absent` uses JavaScript access `document`, which is not proved available in entry realm `dedicatedWorker`." },
        .{ .name = "dynamic", .message = "`Open.dynamic` uses JavaScript access `eval`, which runs code the realm check cannot see. Dynamic code is refused in entry realm `dedicatedWorker`." },
        .{ .name = "timer", .message = "`Open.timer` uses `setTimeout` without a first argument that is provably a function. A string there runs code the realm check cannot see. Dynamic code is refused in entry realm `dedicatedWorker`." },
        .{ .name = "imports", .code = .module_worker_import_scripts, .message = "`Open.imports` uses JavaScript access `importScripts`. A module worker has no `importScripts`, so entry realm `dedicatedWorker` would throw `TypeError`. Use an ordinary static import." },
        .{ .name = "sibling", .message = "This file is kept in entry realm `dedicatedWorker`, and it uses JavaScript access `globalThis.document`, which is not proved available there.", .sibling = true },
    };
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    try writeWorkerPlatform(&w);
    try writePrivateEngine(&w);
    const manifest = try w.read("platform/beni.json");
    try w.write("platform/beni.json", try std.mem.replaceOwned(u8, a, manifest, "\"name\": \"worker-test\",", "\"name\": \"worker-test\",\"platforms\":[\"../engine\"],\"reexports\":[\"Open\"],"));
    for (scenarios) |scenario| {
        // `Open.harmless` keeps another export of `Engine.js`, declared first:
        // the sentence about the sibling must not name it.
        try w.write("Main.beni", try std.fmt.allocPrint(a,
            \\import Open
            \\import Page
            \\import Worker
            \\worker : Worker.Program String String ⊤
            \\worker = Worker.program {{ init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λ_ _ _ → Open.harmless ⊤ ++ Open.{s} ⊤ }}
            \\main : Page.Program
            \\main = Page.program (λ_ →
            \\    _ = Worker.open worker
            \\    ⊤)
        , .{scenario.name}));
        const result = try w.run(&.{ "build", "--platform=platform", "--out=out", "Main.beni" });
        try testing.expectEqual(@as(u8, 1), result.exit_code);
        try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
        try testing.expectEqual(scenario.code, result.diagnostics[0].code);
        const expected = if (scenario.sibling)
            try std.fmt.allocPrint(a, "{s}  The program reaches it through `Open.{s}`.", .{ scenario.message, scenario.name })
        else
            try std.fmt.allocPrint(a, "{s}  The access is in `Engine.{s}`, which is private to the platform.", .{ scenario.message, scenario.name });
        try testing.expectEqualStrings(expected, try std.mem.replaceOwned(u8, a, result.diagnostics[0].message, "\n", " "));
        try testing.expect(!w.exists("out"));
    }
}

test "prerender_impure inside a platform's module points at the program's call and names the platform's code" {
    const effect = "`Open.absent`, which it reaches, may have an effect:";
    const effect_note = "  The effect is in `Engine.absent`, which is private to the platform.";
    const read_note = "  The program reaches the read through `Open.seeded`. It is in `Engine.seeded`, which is private to the platform.";
    // `at` is the code the span covers, the name of the call. The method of `Engine`'s type has no
    // name the program can write, so the message has the private one alone.
    const scenarios = [_]struct { view: []const u8, routes: []const u8 = "[ \"/\" ]", line: u32 = 8, at: []const u8, says: []const u8, ends: []const u8 }{
        .{ .view = "Open.absent ⊤", .at = "Open.absent", .says = "so its `view` must be pure, and " ++ effect, .ends = effect_note },
        .{ .view = "Open.seeded ⊤", .at = "Open.seeded", .says = "so its `view` must be pure, and it may read a value of the platform,", .ends = read_note },
        .{ .view = "Open.page.title ⊤", .at = ".title", .says = "so its `view` must be pure, and this may have an effect:", .ends = "  The effect is in `Engine.title`, which is private to the platform." },
        .{ .view = "Open.page.address ⊤", .at = ".address", .says = "so its `view` must be pure, and it may read a value of the platform,", .ends = "  The read is in `Engine.address`, which is private to the platform." },
        .{ .view = "helper ⊤", .line = 6, .at = "Open.absent", .says = "so its `view` must be pure, and " ++ effect, .ends = effect_note },
        .{ .view = "\"x\"", .routes = "[ Open.absent ⊤ ]", .line = 10, .at = "Open.absent", .says = "so its route list must be pure, and " ++ effect, .ends = effect_note },
        .{ .view = "\"x\"", .routes = "[ Open.seeded ⊤ ]", .line = 10, .at = "Open.seeded", .says = "so its route list must be pure, and it may read a value of the platform,", .ends = read_note },
    };
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    try writePrivateEngine(&w);
    try w.write("site/beni.json",
        \\{ "platform": true, "name": "site", "platforms": ["browser-inline", "../engine"], "reexports": ["Html", "Browser", "Tea", "Open"] }
    );
    for (scenarios) |scenario| {
        // The handler mentions `Open.dynamic` and does not run it, so the
        // message must not name it.
        const main = try std.fmt.allocPrint(a,
            \\import Browser
            \\import Html exposing (Html)
            \\import Open
            \\import Tea
            \\helper : ⊤ → String
            \\helper ⊤ = Open.absent ⊤
            \\view : Int → Html String
            \\view n = <main onClick={{λ_ → Open.dynamic ⊤}}>{{n}}{{{s}}}</main>
            \\main : Tea.Program
            \\main = Browser.prerender (Tea.sandbox {{ init = λ⊤ → 0, update = λ_ n → n, view = view }}) {s}
        , .{ scenario.view, scenario.routes });
        try w.write("Main.beni", main);
        const result = try w.run(&.{ "build", "--platform=site", "--out=out", "Main.beni" });
        try testing.expectEqual(@as(u8, 1), result.exit_code);
        try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
        try testing.expectEqual(diagnostic.Code.prerender_impure, result.diagnostics[0].code);
        var lines = std.mem.splitScalar(u8, main, '\n');
        for (1..scenario.line) |_| _ = lines.next();
        const line = lines.next().?;
        const col: u32 = @intCast(1 + try std.unicode.utf8CountCodepoints(line[0..std.mem.lastIndexOf(u8, line, scenario.at).?]));
        const width: u32 = @intCast(try std.unicode.utf8CountCodepoints(scenario.at));
        try testing.expectEqualDeep(diagnostic.Span{
            .file = "Main.beni",
            .start = .{ .line = scenario.line, .col = col },
            .end = .{ .line = scenario.line, .col = col + width },
        }, result.diagnostics[0].span);
        const message = try std.mem.replaceOwned(u8, a, result.diagnostics[0].message, "\n", " ");
        try testing.expect(std.mem.indexOf(u8, message, scenario.says) != null);
        try testing.expect(std.mem.endsWith(u8, message, scenario.ends));
        try testing.expect(!w.exists("out"));
    }
}

test "prerender_impure in a program that a platform's module makes points at main's program" {
    const scenarios = [_]struct { name: []const u8, ends: []const u8 }{
        .{ .name = "program", .ends = "  The effect is in `Engine.absent`, which is private to the platform." },
        .{ .name = "direct", .ends = "  The effect is in `Ready.direct`." },
        .{ .name = "constant", .ends = "  The read is in `Engine.seeded`, which is private to the platform." },
    };
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    try writePrivateEngine(&w);
    try w.write("engine/beni.json", "{ \"platform\": true, \"name\": \"engine\", \"platforms\": [\"browser-inline\"] }\n");
    try w.write("engine/Ready.beni",
        \\import Engine
        \\import Html exposing (Html)
        \\import Js
        \\import Tea
        \\
        \\
        \\view : Int → Html String
        \\view n = <main>{n}{Engine.absent ⊤}</main>
        \\
        \\
        \\pub program : ⊤ → Tea.Program
        \\program ⊤ = Tea.sandbox { init = λ⊤ → 0, update = λ_ n → n, view = view }
        \\
        \\
        \\start : String → Html String
        \\start n = <main>{n}</main>
        \\
        \\
        \\pub direct : ⊤ → Tea.Program
        \\direct ⊤ = Tea.sandbox { init = λ⊤ → Js.to (Js.get (Js.global "document") "title"), update = λ_ n → n, view = start }
        \\
        \\
        \\pub constant : ⊤ → Tea.Program
        \\constant ⊤ = Tea.sandbox { init = λ⊤ → Engine.seeded ⊤, update = λ_ n → n, view = start }
    );
    try w.write("site/beni.json",
        \\{ "platform": true, "name": "site", "platforms": ["../engine"], "reexports": ["Browser", "Tea", "Ready"] }
    );
    for (scenarios) |scenario| {
        try w.write("Main.beni", try std.fmt.allocPrint(a,
            \\import Browser
            \\import Ready
            \\import Tea
            \\main : Tea.Program
            \\main = Browser.prerender (Browser.mountAt (Ready.{s} ⊤) "root") [ "/" ]
        , .{scenario.name}));
        const result = try w.run(&.{ "build", "--platform=site", "--out=out", "Main.beni" });
        try testing.expectEqual(@as(u8, 1), result.exit_code);
        try testing.expectEqual(@as(usize, 1), result.diagnostics.len);
        try testing.expectEqual(diagnostic.Code.prerender_impure, result.diagnostics[0].code);
        const col = 1 + "main = Browser.prerender (Browser.mountAt (".len;
        try testing.expectEqualDeep(diagnostic.Span{
            .file = "Main.beni",
            .start = .{ .line = 5, .col = col },
            // The whole call, `Ready.program ⊤`: two columns after the name.
            .end = .{ .line = 5, .col = @intCast(col + "Ready.".len + scenario.name.len + 2) },
        }, result.diagnostics[0].span);
        const message = try std.mem.replaceOwned(u8, a, result.diagnostics[0].message, "\n", " ");
        errdefer std.debug.print("{s}\n", .{message});
        try testing.expect(std.mem.endsWith(u8, message, scenario.ends));
        try testing.expect(!w.exists("out"));
    }
}

test "worker kept-code globals preserve shared reads and resolve private entry selectors across caches" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    const manifest = try w.read("platform/beni.json");
    try w.write("platform/beni.json", try std.mem.replaceOwned(u8, w.arena.allocator(), manifest, "\"name\": \"worker-test\",", "\"name\": \"worker-test\",\"platforms\":[\"browser\"],"));
    try w.write("platform/Probe.beni",
        \\import Js
        \\import Browser.Navigation as Navigation
        \\import Http
        \\unused _ = Js.to (Js.get (Js.global "document") "title")
        \\pub read _ =
        \\    _ = Http.get { url = "relative", expect = Http.expectString }
        \\    _ = Navigation.currentUrl ⊤
        \\    _ = Js.get (Js.global "navigator") "language"
        \\    if Js.entryWindow ⊤ then
        \\        Js.to (Js.get (Js.global "document") "baseURI")
        \\    else
        \\        Js.to (Js.get (Js.global "location") "href")
    );
    try w.write("Main.beni",
        \\import Page
        \\import Worker
        \\import Probe
        \\worker : Worker.Program String String ⊤
        \\worker = Worker.program { init = λ_ _ → ⊤, start = λ_ _ → ⊤, handle = λ_ _ _ → Probe.read 0 }
        \\main : Page.Program
        \\main = Page.program (λ_ →
        \\    _ = Probe.read 0
        \\    _ = Worker.open worker
        \\    ⊤)
    );
    for ([_]bool{ false, true }) |release| {
        var expected: ?[]const []const u8 = null;
        var contents: std.ArrayList([]const u8) = .empty;
        for ([_][]const u8{ "--jobs=1", "--jobs=1", "--jobs=8", "--jobs=8" }) |jobs| {
            const cache = try std.fmt.allocPrint(w.arena.allocator(), "--cache-dir=cache-{s}-{s}", .{ if (release) "release" else "dev", jobs[7..] });
            const result = try w.run(if (release) &.{ "build", "--release", cache, "--platform=platform", jobs, "--out=out", "Main.beni" } else &.{ "build", cache, "--platform=platform", jobs, "--out=out", "Main.beni" });
            try testing.expectEqual(@as(u8, 0), result.exit_code);
            try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), result.diagnostics);
            const files = try w.listFiles("out");
            if (expected) |old| {
                try testing.expectEqualDeep(old, files);
                for (files, contents.items) |file, bytes| try testing.expectEqualStrings(bytes, try w.read(try std.fmt.allocPrint(w.arena.allocator(), "out/{s}", .{file})));
            } else {
                expected = files;
                for (files) |file| try contents.append(w.arena.allocator(), try w.read(try std.fmt.allocPrint(w.arena.allocator(), "out/{s}", .{file})));
                var probes: usize = 0;
                for (files) |file| {
                    if (std.mem.endsWith(u8, file, ".mjs")) {
                        const output = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "out/{s}", .{file}));
                        try testing.expect(std.mem.indexOf(u8, output, "entryWindow") == null);
                        try testing.expect(std.mem.indexOf(u8, output, "typeof document") == null);
                        try testing.expect(std.mem.indexOf(u8, output, "typeof globalThis.document") == null);
                    }
                    if (release or !std.mem.endsWith(u8, file, "/Probe.mjs")) continue;
                    probes += 1;
                    const bytes = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "out/{s}", .{file}));
                    try testing.expect(std.mem.indexOf(u8, bytes, "globalThis.window") == null);
                    if (std.mem.startsWith(u8, file, "_workers/")) {
                        try testing.expect(std.mem.indexOf(u8, bytes, "globalThis.location.href") != null);
                        try testing.expect(std.mem.indexOf(u8, bytes, "globalThis.document") == null);
                    } else {
                        try testing.expect(std.mem.indexOf(u8, bytes, "globalThis.document.baseURI") != null);
                    }
                }
                try testing.expectEqual(@as(usize, if (release) 0 else 2), probes);
            }
        }
    }
}

test "private entry selector keeps a runtime fallback only in library output" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    try w.write("platform/Probe.beni",
        \\import Js
        \\pub select _ = Js.entryWindow ⊤
    );
    try w.write("Main.beni",
        \\import Probe
        \\pub select _ = Probe.select 0
    );
    const result = try w.run(&.{ "build", "--library", "--platform=platform", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), result.exit_code);
    const files = try w.listFiles("out");
    var fallback = false;
    for (files) |file| {
        if (!std.mem.endsWith(u8, file, ".mjs")) continue;
        const output = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "out/{s}", .{file}));
        fallback = fallback or std.mem.indexOf(u8, output, "typeof globalThis.document") != null;
    }
    try testing.expect(fallback);
}

test "private entry selector preserves effects in its unit argument" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeWorkerPlatform(&w);
    const manifest = try w.read("platform/beni.json");
    try w.write("platform/beni.json", try std.mem.replaceOwned(u8, w.arena.allocator(), manifest, "\"runtime\": \"runtime.js\",", "\"module\": \"Page\","));
    try w.write("platform/Probe.beni",
        \\import Js
        \\effect : ⊤ → ⊤
        \\effect _ = Js.to (Js.call (Js.global "console") "log" [ Js.from "effect" ])
        \\pub run _ =
        \\    if Js.entryWindow (effect ⊤) then ⊤ else ⊤
    );
    try w.write("Main.beni",
        \\import Page
        \\import Probe
        \\main : Page.Program
        \\main = Page.program Probe.run
    );
    for ([_]bool{ false, true }) |release| {
        const result = try w.run(if (release) &.{ "build", "--release", "--platform=platform", "--out=out", "Main.beni" } else &.{ "build", "--platform=platform", "--out=out", "Main.beni" });
        try testing.expectEqual(@as(u8, 0), result.exit_code);
        try w.expectProgram("out/_main.mjs", .{ .stdout = "effect\n" });
    }
}
