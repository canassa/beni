//! `beni check --platform=<name>` end to end (docs/design/frontend.md §1,
//! boundary.md §5.3, §4).
//!
//! Boundary 1 throughout: the installed binary against a temp project,
//! asserting diagnostics, exit codes and what did NOT land on disk. The
//! scenarios exist because without `--platform` on `check`, the one command
//! whose job is "just type-check it" could not be pointed at any program
//! that imports its platform for `Program` — which is every program, and
//! what an editor, a pre-commit hook, CI, the daemon and the LSP all run.
//!
//! The load-bearing claim of the file is that `check --platform=X` and
//! `build --platform=X` AGREE: the same diagnostics, byte for byte, up to the
//! point where one of them writes files. Anything less and a green `check` is
//! not evidence about the build behind it.
//!
//! Nothing here imports a compiler internal: `std`, the harness and the
//! public diagnostic schema, which the build graph enforces.

const std = @import("std");
const diagnostic = @import("diagnostic");
const world = @import("world.zig");
const World = world.World;
const testing = std.testing;

/// A program that imports its platform for `Program`, which is the shape of
/// every program (`boundary.md` §5) and the shape `check` could not load.
fn writeProgram(w: *World) !void {
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "hi"
        \\
    );
}

/// The user-written platform of `build_test.zig`, copied here rather than
/// shared because each blackbox file is its own module: a package that
/// declares itself a platform in its manifest (`boundary.md` §2).
fn writeUserPlatform(w: *World) !void {
    try w.write("myplat/beni.json",
        \\{ "platform": true, "name": "mine", "program": "Prog.Program", "runtime": "run.js" }
    );
    try w.write("myplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\
    );
    try w.write("myplat/run.js",
        \\import process from "node:process";
        \\
        \\export const run = (program) => {
        \\  process.stdout.write(program.text + "!\n");
        \\};
        \\
    );
}

test "a program that imports its platform type-checks with --platform, and cannot without it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgram(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=node", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(usize, 0), checked.diagnostics.len);
    try testing.expectEqualStrings("", checked.stderr);
    // `check` prints nothing on stdout, platform or no platform
    // (`frontend.md` §1).
    try testing.expectEqualStrings("", checked.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // Checking is not building: no output directory, whatever `build` would
    // have written.
    try testing.expect(!w.exists("out"));
    try testing.expect(!w.exists("_main.mjs"));
}

test "check and build report the same type error, byte for byte" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The whole point of the flag: a `check` that passes where the `build`
    // behind it fails is not evidence. So the two streams are compared as
    // bytes rather than field by field.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print 7
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=node", "Main.beni" });
    const built = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), checked.exit_code);
    try testing.expectEqual(@as(u8, 1), built.exit_code);
    try testing.expectEqualStrings(built.stderr, checked.stderr);
    try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
    const d = checked.diagnostics[0];
    // `7` against `String` is the number obligation failing, which is
    // `kind_mismatch` under a TYPE MISMATCH title (checker.md §8).
    try testing.expectEqual(diagnostic.Code.kind_mismatch, d.code);
    try testing.expectEqual(diagnostic.Severity.@"error", d.severity);
    try testing.expectEqualStrings("TYPE MISMATCH", d.title);
    try testing.expectEqualStrings("Main.beni", d.span.file);
    try testing.expectEqual(@as(u32, 6), d.span.start.line);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "without --platform, the unknown module names the flag that would supply it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgram(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "check", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // The old behaviour, kept: a program that does not name its platform
    // still fails, because the module really is not there. What is new is
    // the closing paragraph, and it is a fact about THIS binary — `Node` is
    // a module of a platform embedded in it.
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 3), r.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .unknown_module,
        .severity = .@"error",
        .span = .{ .file = "Main.beni", .start = .{ .line = 1, .col = 8 }, .end = .{ .line = 1, .col = 12 } },
        .title = "UNKNOWN MODULE",
        .message =
        \\I cannot find a module named `Node`.
        \\
        \\I looked in this project and in the core package. Check the spelling, or check
        \\that a file named `Node.beni` exists under the source root.
        \\
        \\`Node` is a module of the `node` platform, which ships with the compiler, and a
        \\platform's modules are in scope only when the platform is named. Add
        \\`--platform=node`.
        ,
    }, r.diagnostics[0]);
    // The qualified uses that follow the failed import carry it too: the fix
    // is the same flag wherever the reader's eye lands.
    try testing.expectEqual(diagnostic.Code.unknown_module_alias, r.diagnostics[1].code);
    try testing.expect(std.mem.indexOf(u8, r.diagnostics[1].message, "`--platform=node`") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT: the hint stays honest    │
    // └─────────────────────────────────────────┘
    // A module that is not a platform's gets today's message and no guess.
    try w.write("Other.beni",
        \\import Graphics
        \\
        \\
        \\pub value : Int
        \\value =
        \\    1
        \\
    );
    const other = try w.run(&.{ "check", "Other.beni" });
    try testing.expectEqual(@as(u8, 1), other.exit_code);
    try testing.expectEqual(@as(usize, 1), other.diagnostics.len);
    try testing.expectEqualStrings(
        \\I cannot find a module named `Graphics`.
        \\
        \\I looked in this project and in the core package. Check the spelling, or check
        \\that a file named `Graphics.beni` exists under the source root.
    , other.diagnostics[0].message);

    // And with the platform named, the hint has nothing to say: the module
    // is there.
    const with = try w.run(&.{ "check", "--platform=node", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), with.exit_code);
}

test "dump --stage=interface --platform=node prints the interface of a program" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `dump` takes the flag for the stages that RESOLVE imports
    // (`frontend.md` §1); `--stage=interface` is the one a `check/good`
    // corpus golden is made of, and it was as unreachable for a program as
    // `check` was.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\pub run : String → Program
        \\run line =
        \\    Node.print line
        \\
        \\
        \\main : Program
        \\main =
        \\    run "hi"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "dump", "--stage=interface", "--platform=node", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // The interface of a module whose exported type comes from the platform:
    // unreachable without `--platform`, because the import does not resolve.
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expectEqualStrings("", r.stderr);
    try testing.expectEqualStrings(
        \\module Main
        \\  value run : String → Program
        \\
    , r.stdout);

    // Without it the dump cannot resolve the import and says so, exactly as
    // `check` does — the dump's product is still printed, because `dump`
    // exits 0 with diagnostics on stderr (`frontend.md` §1).
    const without = try w.run(&.{ "dump", "--stage=interface", "Main.beni" });
    try testing.expect(std.mem.indexOf(u8, without.stderr, "`--platform=node`") != null);
}

test "check --platform runs boundary.md §4's sibling checks, and writes nothing" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A `foreign_arity_mismatch` is exactly what a pre-commit check exists
    // to catch: the sibling built cleanly and failed at run time
    // (`boundary.md` §4, check 4). The checks read `.js` files and need no
    // output directory, so `check` can run all four.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.js",
        \\export const say = (line, extra) => ({ text: line });
        \\
    );
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say "hello"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=myplat", "Main.beni" });
    const built = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), checked.exit_code);
    try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
    const d = checked.diagnostics[0];
    try testing.expectEqual(diagnostic.Code.foreign_arity_mismatch, d.code);
    try testing.expectEqual(diagnostic.Severity.@"error", d.severity);
    try testing.expectEqualStrings("myplat/Prog.beni", d.span.file);
    // The same defect, the same message, from either command.
    try testing.expectEqualStrings(built.stderr, checked.stderr);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "check --platform does not require a main, and does not mind two" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The entry point is half of a BUILD pair (`boundary.md` §5.3), and
    // `check` is handed paths: one module of a project, or a repository with
    // a client and a server. So `missing_main` and the two-`main` refusal
    // stay `build`'s, and naming a platform never conscripts a library into
    // being a program.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Lib.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\pub greet : String → Program
        \\greet name =
        \\    Node.print name
        \\
    );
    try w.write("Client.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "client"
        \\
    );
    try w.write("Server.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "server"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const library = try w.run(&.{ "check", "--platform=node", "Lib.beni" });
    const both = try w.run(&.{ "check", "--platform=node", "Client.beni", "Server.beni" });
    const built = try w.run(&.{ "build", "--platform=node", "--out=out", "Client.beni", "Server.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), library.exit_code);
    try testing.expectEqualStrings("", library.stderr);
    try testing.expectEqual(@as(u8, 0), both.exit_code);
    try testing.expectEqualStrings("", both.stderr);
    // And `build`, given the same pair, still refuses: that half is the
    // build's and has not moved.
    try testing.expectEqual(@as(u8, 1), built.exit_code);
    try testing.expectEqual(@as(usize, 1), built.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.duplicate_main, built.diagnostics[0].code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "check --platform keeps its warnings and its exit code" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The measurement `check --platform` unblocks: counting
    // `ambiguous_method_receiver` over programs
    // (`static-dispatch-spike.md` §10.9, A.83) needed `build`, because
    // `check` could not load a program at all. A warning does not change an
    // exit code (`frontend.md` §1), so the run is still green.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\pub bigger a b =
        \\    a < b
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "ok"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=node", "Main.beni" });
    const built = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
    const d = checked.diagnostics[0];
    try testing.expectEqual(diagnostic.Code.ambiguous_method_receiver, d.code);
    try testing.expectEqual(diagnostic.Severity.warning, d.severity);
    try testing.expectEqualStrings("CONSTRAINT IN AN INFERRED INTERFACE", d.title);
    // One array on the stream and the same one `build` prints.
    try testing.expectEqualStrings(built.stderr, checked.stderr);
}

test "an unknown platform is the same usage failure for check as for build" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgram(&w);
    // A directory that is a package and not a PLATFORM package: it declares
    // nothing about itself, so nothing may be assumed about it
    // (`boundary.md` §5.3, §2).
    try w.write("notaplat/Prog.beni", "pub x : Int\nx =\n    1\n");
    // Checked with a module that needs no platform, so the manifest failure
    // is what the run reports rather than the unresolved import: the
    // platform's own manifest is read AFTER the check phases, in both
    // commands, and a project that does not check has nothing to say about
    // its platform yet.
    try w.write("Plain.beni", "pub x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.runWith(&.{ "check", "--platform=nope", "Main.beni" }, .{ .raw_diagnostics = true });
    const built = try w.runWith(&.{ "build", "--platform=nope", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    const directory = try w.runWith(&.{ "check", "--platform=notaplat", "Plain.beni" }, .{ .raw_diagnostics = true });
    const built_directory = try w.runWith(&.{ "build", "--platform=notaplat", "--out=out", "Plain.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Exit 2 and one line on stderr: a usage failure, not a diagnostic
    // (`frontend.md` §1).
    try testing.expectEqual(@as(u8, 2), checked.exit_code);
    try testing.expectEqual(@as(u8, 2), built.exit_code);
    try testing.expectEqualStrings(built.stderr, checked.stderr);
    try testing.expect(std.mem.indexOf(u8, checked.stderr, "unknown platform 'nope'") != null);
    try testing.expect(std.mem.indexOf(u8, checked.stderr, "node") != null);
    // A directory with no `beni.json` is refused by the same rule and with
    // the same message the build gives: `check` reads the platform's own
    // manifest for no other purpose than this, so that "what is a platform"
    // cannot mean two things (`boundary.md` §5.3).
    try testing.expectEqual(@as(u8, 2), directory.exit_code);
    try testing.expectEqualStrings(built_directory.stderr, directory.stderr);
    try testing.expect(std.mem.indexOf(u8, directory.stderr, "has no beni.json") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "--platform is refused where it would do nothing" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The rule `--source-maps` set (`backend.md` §2): a flag that is
    // accepted while doing nothing makes a user believe they asked for
    // something. `fmt` resolves no import, and neither do the per-file dump
    // stages, so both say so rather than loading a platform nobody can
    // observe.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgram(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const formatted = try w.runWith(&.{ "fmt", "--platform=node", "--stdout", "Main.beni" }, .{ .raw_diagnostics = true });
    const dumped = try w.runWith(&.{ "dump", "--stage=ast", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), formatted.exit_code);
    try testing.expectEqualStrings(
        "beni: unknown option '--platform'; run 'beni help' for usage\n",
        formatted.stderr,
    );
    try testing.expectEqual(@as(u8, 2), dumped.exit_code);
    try testing.expectEqualStrings(
        "beni: --platform has no effect on --stage=ast; it applies to bir, interface, raw, types, graph, dispatch, writes and ownership\n",
        dumped.stderr,
    );
}

// ---------------------------------------------------------------------------
// Core is checked as far as a program reaches it (checker.md §4.1, amended
// 2026-10-01)
// ---------------------------------------------------------------------------

/// A core of four modules under `--core-root`: `Basics`, which the prelude
/// names and every check keeps; `Outer`, which imports `Broken`; `Broken`,
/// which does not parse; and `Lone`, which nothing imports.
fn writeReachCore(w: *World) !void {
    try w.write("mycore/Basics.beni", "pub foreign type Int\n");
    try w.write("mycore/Outer.beni",
        \\import Broken
        \\
        \\
        \\pub z : Int
        \\z =
        \\    Broken.x
        \\
    );
    try w.write("mycore/Broken.beni", "pub x : Int\nx =\n    (1\n");
    try w.write("mycore/Lone.beni", "pub y : Int\ny =\n    1\n");
}

test "a core module no import reaches is neither read nor checked, and one an import chain reaches is" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Broken` is a syntax error. A program that imports nothing from core
    // never lowers it, so the error is not the program's to hear about; a
    // program that imports `Outer` reaches it two imports deep — the third
    // wave of the front end — and hears it exactly as it always did; and
    // naming the core directory on the command line makes every module of it
    // a root, which is how core itself is checked.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeReachCore(&w);
    try w.write("src/Main.beni", "pub x : Int\nx =\n    1\n");
    try w.write("other/Main.beni", "import Outer\n\n\npub x : Int\nx =\n    Outer.z\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const unreached = try w.run(&.{ "check", "--core-root=mycore", "--frontend-keys", "src" });
    const reached = try w.run(&.{ "check", "--core-root=mycore", "other" });
    const named = try w.run(&.{ "check", "--core-root=mycore", "mycore" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), unreached.exit_code);
    try testing.expectEqualStrings("", unreached.stderr);
    // Only what was lowered has a front-end key: `Basics` and the program.
    try testing.expect(std.mem.indexOf(u8, unreached.stdout, "mycore/Basics.beni ") != null);
    try testing.expect(std.mem.indexOf(u8, unreached.stdout, "src/Main.beni ") != null);
    for ([_][]const u8{ "mycore/Broken.beni", "mycore/Outer.beni", "mycore/Lone.beni" }) |path| {
        if (std.mem.indexOf(u8, unreached.stdout, path) != null) {
            std.debug.print("{s} was lowered:\n{s}", .{ path, unreached.stdout });
            return error.UnreachedModuleLowered;
        }
    }

    for ([_]world.Result{ reached, named }) |r| {
        try testing.expectEqual(@as(u8, 1), r.exit_code);
        try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
        try testing.expectEqualStrings("mycore/Broken.beni", r.diagnostics[0].span.file);
    }
}

test "the core modules a build reaches are the same at every --jobs, and nothing else of core is in its graph" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The embedded core. `Set` imports `Dict`, so this program's front end
    // runs in three waves; `Schema`, `Int32` and `Random.Pcg` are imported
    // by nothing it reaches and are not modules of the build at all.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Set
        \\
        \\
        \\pub size : Int
        \\size =
        \\    Set.size (Set.fromList [ 1, 2 ])
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const one = try w.run(&.{ "dump", "--stage=graph", "--jobs=1", "Main.beni" });
    const eight = try w.run(&.{ "dump", "--stage=graph", "--jobs=8", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), one.exit_code);
    try testing.expectEqualStrings(one.stdout, eight.stdout);
    for ([_][]const u8{ "app:Main -> core:Set\n", "core:Set -> core:Dict\n", "core:Dict -> core:List\n" }) |edge| {
        if (std.mem.indexOf(u8, one.stdout, edge) == null) {
            std.debug.print("missing {s}--- graph ---\n{s}", .{ edge, one.stdout });
            return error.MissingEdge;
        }
    }
    for ([_][]const u8{ "core:Schema", "core:Int32", "core:Random.Pcg" }) |module| {
        if (std.mem.indexOf(u8, one.stdout, module) != null) {
            std.debug.print("{s} is in the graph:\n{s}", .{ module, one.stdout });
            return error.UnreachedModuleInGraph;
        }
    }
}

// ---------------------------------------------------------------------------
// `Js` is exempt from the module graph (boundary.md §4.2 and
// static-dispatch-spike.md §6.8, amended 2026-10-02)
// ---------------------------------------------------------------------------

/// A core of five modules under `--core-root`, shaped like the real one
/// where it bites: `List` names `Basics`'s `Int` and `String` imports
/// `Lower`, so `Basics` writing a list literal and `Lower` writing a string
/// literal would each close a cycle. `Js` is a few of the real one's
/// declarations, naming no core type. `Lower`'s second argument is the body
/// of its `name` declaration.
fn writeJsCore(w: *World, lower_name: []const u8) !void {
    try w.write("jscore/Js.beni",
        \\pub foreign type Value
        \\
        \\
        \\pub foreign pure from : a → Value
        \\
        \\
        \\pub foreign pure to : Value → a
        \\
        \\
        \\pub foreign impure global : name → Value
        \\
        \\
        \\pub foreign impure get : Value, name → Value
        \\
        \\
        \\pub foreign impure call : Value, name, args → Value
        \\
        \\
        \\pub foreign pure object : fields → Value
        \\
    );
    try w.write("jscore/Basics.beni",
        \\import Js
        \\
        \\
        \\pub foreign type Int
        \\
        \\
        \\pub foreign type Float
        \\
        \\
        \\pub floor : Float → Int
        \\floor x = Js.to (Js.call (Js.global "Math") "floor" [ Js.from x ])
        \\
    );
    try w.write("jscore/List.beni",
        \\pub foreign type List a
        \\
        \\
        \\pub foreign pure length : List a → Int
        \\
    );
    try w.write("jscore/String.beni",
        \\import Lower
        \\
        \\
        \\pub foreign type String
        \\
        \\
        \\pub upper : Lower.Text → Lower.Text
        \\upper t = Lower.upper t
        \\
    );
    var lower: std.ArrayList(u8) = .empty;
    defer lower.deinit(testing.allocator);
    try lower.appendSlice(testing.allocator,
        \\import Js
        \\
        \\
        \\pub type alias Text =
        \\    Js.Value
        \\
        \\
        \\pub upper : Text → Text
        \\upper t = Js.call t "toUpperCase" []
        \\
        \\
        \\pub size : Text → Int
        \\size t = Js.to (Js.get t "length")
        \\
        \\
        \\pub name : Text
        \\name =
        \\
    );
    try lower.appendSlice(testing.allocator, lower_name);
    try w.write("jscore/Lower.beni", lower.items);
}

test "a Js call's property names and argument list mint no edge, so a core module below String and List writes one" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Lower` is below `String` and writes `"toUpperCase"` and `"length"`;
    // `Basics` is below `List` and writes `[ Js.from x ]`. Each is a
    // literal the backend writes in place, so neither mints its type's
    // module, and neither module may then depend on it.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeJsCore(&w, "    Js.global \"name\"\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--core-root=jscore", "jscore" });
    const graph = try w.run(&.{ "dump", "--stage=graph", "--core-root=jscore", "jscore/String.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(u8, 0), graph.exit_code);
    // `Basics` reaches `Js` and nothing else, and `Lower` reaches `String`
    // not at all; `Js` reaches nothing.
    try testing.expectEqualStrings(
        \\core:Basics -> core:Js
        \\core:List -> core:Basics
        \\core:Lower -> core:Basics
        \\core:Lower -> core:Js
        \\core:String -> core:Lower
        \\
    , graph.stdout);
}

test "Js.object's list, pairs and keys mint no edge, so a core module below String writes one" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Lower` is below `String` and writes `Js.object` with two string keys
    // in a list of pairs: syntax the backend writes as an object literal
    // (boundary.md §4.2), so it mints no `String` — which would close the
    // cycle `String → Lower → String` — and no `List`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeJsCore(&w, "    Js.object [ ( \"length\", Js.global \"name\" ), ( \"$plain\", Js.global \"name\" ) ]\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--core-root=jscore", "jscore" });
    const graph = try w.run(&.{ "dump", "--stage=graph", "--core-root=jscore", "jscore/String.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(u8, 0), graph.exit_code);
    // The same edges as a module with no object: none to `List` or
    // `String` from `Lower`.
    try testing.expectEqualStrings(
        \\core:Basics -> core:Js
        \\core:List -> core:Basics
        \\core:Lower -> core:Basics
        \\core:Lower -> core:Js
        \\core:String -> core:Lower
        \\
    , graph.stdout);
}

test "a string a Js call hands to Js.from is a String, and its edge is a cycle below String" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The exemption is the literal the backend writes in place, nothing
    // else: `"name"` handed to `Js.from` is a `String` value the program
    // holds, so `Lower` depends on `String`, which imports it.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeJsCore(&w, "    Js.from \"name\"\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "check", "--core-root=jscore", "jscore" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // One cycle, `Lower`'s: `Basics`'s list literal is still exempt.
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.import_cycle, r.diagnostics[0].code);
    try testing.expect(std.mem.indexOf(u8, r.stderr, "Lower → String → Lower") != null);
}

test "a platform the binary carries is checked as far as the program reaches it, and a directory platform whole" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `node` names `Node` (its program type) and `html`, which it depends
    // on, names `Html` (its markup vocabulary): those are roots of every
    // build against it. `Io` and `Ssr` are modules a program imports or does
    // not, and this one does not (boundary.md §9.1, amended 2026-10-01). A
    // platform read from a directory is someone's code under development:
    // its modules are all roots, so `Unused`, which nothing imports, is
    // still checked.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProgram(&w);
    try writeUserPlatform(&w);
    try w.write("myplat/Unused.beni", "pub unused : Int\nunused =\n    1\n");
    try w.write("mine/Main.beni",
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say "hi"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const embedded = try w.run(&.{ "dump", "--stage=graph", "--platform=node", "Main.beni" });
    const directory = try w.run(&.{ "dump", "--stage=graph", "--platform=./myplat", "mine/Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), embedded.exit_code);
    try testing.expect(std.mem.indexOf(u8, embedded.stdout, "app:Main -> platform:Node\n") != null);
    try testing.expect(std.mem.indexOf(u8, embedded.stdout, "platform:Html -> ") != null);
    for ([_][]const u8{ "platform:Io", "platform:Ssr" }) |module| {
        if (std.mem.indexOf(u8, embedded.stdout, module) != null) {
            std.debug.print("{s} is in the graph:\n{s}", .{ module, embedded.stdout });
            return error.UnreachedModuleInGraph;
        }
    }
    try testing.expectEqual(@as(u8, 0), directory.exit_code);
    try testing.expect(std.mem.indexOf(u8, directory.stdout, "platform:Unused -> core:Basics\n") != null);
}

// ---------------------------------------------------------------------------
// The trusted surface of ownership words (ownership-checker.md §24.6)
// ---------------------------------------------------------------------------

const surface_list = "tests/corpus/ownership/trusted-surface.txt";

/// Every declaration with ownership words that the ownership dump of one
/// package prints — a `summary … (words)` line, or a `crossing … (words)`
/// type — must be listed in `trusted-surface.txt` under that package, with
/// a fixture that exists and names it; and every line listed under the
/// package must be one the dump prints. One test per package, so that each
/// uses one dump per platform.
/// `dump --stage=ownership core` in the repository, which two tests read:
/// run once per process, the same command on the same tree, its exit code
/// and stdout kept for the second (#1577).
const core_dump_args = [_][]const u8{ "dump", "--stage=ownership", "core" };
const Dumped = struct { exit_code: u8, stdout: []const u8 };
var core_dump: ?Dumped = null;

fn coreOwnershipDump(w: *World) !Dumped {
    if (core_dump == null) {
        const r = try w.runWith(&core_dump_args, .{ .raw_diagnostics = true, .cwd = .inherit });
        // Kept for the process: no test allocator owns it.
        core_dump = .{ .exit_code = r.exit_code, .stdout = try std.heap.page_allocator.dupe(u8, r.stdout) };
    }
    return core_dump.?;
}

fn expectSurface(package: []const u8, args: []const []const u8) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const core = args.len == core_dump_args.len and for (args, core_dump_args) |a, b| {
        if (!std.mem.eql(u8, a, b)) break false;
    } else true;
    const r: Dumped = if (core) try coreOwnershipDump(&w) else blk: {
        const run = try w.runWith(args, .{ .raw_diagnostics = true, .cwd = .inherit });
        break :blk .{ .exit_code = run.exit_code, .stdout = run.stdout };
    };
    try testing.expectEqual(@as(u8, 0), r.exit_code);

    // What the dump prints: `Module.name` per worded declaration.
    var printed: std.ArrayList([]const u8) = .empty;
    var module: []const u8 = "";
    var lines = std.mem.splitScalar(u8, r.stdout, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "module ")) module = line["module ".len..];
        if (!std.mem.endsWith(u8, line, " (words)")) continue;
        const rest = std.mem.trimStart(u8, line, " ");
        const name = if (std.mem.startsWith(u8, rest, "summary "))
            rest["summary ".len..std.mem.indexOfScalar(u8, rest, ':').?]
        else if (std.mem.startsWith(u8, rest, "crossing "))
            rest["crossing ".len .. rest.len - " (words)".len]
        else if (std.mem.startsWith(u8, rest, "entry "))
            rest["entry ".len .. rest.len - " (words)".len]
        else
            continue;
        try printed.append(arena, try std.fmt.allocPrint(arena, "{s}.{s}", .{ module, name }));
    }

    // What the list says of the package.
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, surface_list, arena, .limited(1 << 20));
    var listed: std.ArrayList([]const u8) = .empty;
    var rows = std.mem.splitScalar(u8, list, '\n');
    while (rows.next()) |row| {
        if (row.len == 0 or row[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, row, ' ');
        const pkg = fields.next() orelse continue;
        if (!std.mem.eql(u8, pkg, package)) continue;
        const decl = fields.next() orelse return error.SurfaceRowWithoutDeclaration;
        const fixture = fields.next() orelse return error.SurfaceRowWithoutFixture;
        // The flips are `expectFlips`'s.
        _ = fields.next() orelse return error.SurfaceRowWithoutFlips;
        // The name the fixture must mention: the declaration's, or the one
        // a program reaches it through when it is not `pub`.
        const via = fields.next() orelse decl;
        const path = try std.fmt.allocPrint(arena, "tests/corpus/{s}", .{fixture});
        const text = std.Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(1 << 20)) catch {
            std.debug.print("{s}: the fixture {s} that pins {s} is missing\n", .{ surface_list, path, decl });
            return error.SurfaceFixtureMissing;
        };
        if (std.mem.indexOf(u8, text, via) == null) {
            std.debug.print("{s}: the fixture {s} does not name {s}, which it pins\n", .{ surface_list, path, via });
            return error.SurfaceFixtureUnrelated;
        }
        try listed.append(arena, decl);
    }

    var ok = true;
    for (printed.items) |p| {
        for (listed.items) |l| {
            if (std.mem.eql(u8, p, l)) break;
        } else {
            std.debug.print("{s} carries ownership words and {s} does not list it under `{s}`\n", .{ p, surface_list, package });
            ok = false;
        }
    }
    for (listed.items) |l| {
        for (printed.items) |p| {
            if (std.mem.eql(u8, p, l)) break;
        } else {
            std.debug.print("{s} lists {s} under `{s}`, and its ownership dump prints no words for it\n", .{ surface_list, l, package });
            ok = false;
        }
    }
    if (!ok) return error.TrustedSurfaceNotCatalogued;
}

/// Every row of `trusted-surface.txt` pinned by `fixture` has its words
/// flipped the unsafe way, one flip at a time, and the fixture's report must
/// change under each: the golden would fail if the word were wrong that way
/// (ownership-checker.md §24.6). One process per fixture, which runs the
/// pass once as written and once per flip (`--ownership-flips`).
fn expectFlips(fixture: []const u8, flags: []const []const u8) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, surface_list, arena, .limited(1 << 20));
    var flips: std.ArrayList(u8) = .empty;
    var count: usize = 0;
    var rows = std.mem.splitScalar(u8, list, '\n');
    while (rows.next()) |row| {
        if (row.len == 0 or row[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, row, ' ');
        _ = fields.next() orelse continue;
        const decl = fields.next() orelse continue;
        const fx = fields.next() orelse continue;
        const spec = fields.next() orelse continue;
        if (!std.mem.eql(u8, fx, fixture) or std.mem.eql(u8, spec, "-")) continue;
        var alts = std.mem.splitScalar(u8, spec, '|');
        while (alts.next()) |alt| {
            if (flips.items.len != 0) try flips.append(arena, '|');
            try flips.print(arena, "{s}:{s}", .{ decl, alt });
            count += 1;
        }
    }
    try testing.expect(count != 0);
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(arena, &.{ "dump", "--stage=ownership" });
    try args.appendSlice(arena, flags);
    try args.append(arena, try std.fmt.allocPrint(arena, "--ownership-flips={s}", .{flips.items}));
    try args.append(arena, try std.fmt.allocPrint(arena, "tests/corpus/{s}", .{fixture}));
    const r = try w.runWith(args.items, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    var ok = true;
    var seen: usize = 0;
    var lines = std.mem.splitScalar(u8, r.stdout, '\n');
    while (lines.next()) |line| {
        if (line.len == 0) continue;
        seen += 1;
        if (!std.mem.endsWith(u8, line, ": changes")) {
            std.debug.print("{s}: under {s}, tests/corpus/{s} does not notice — its words are pinned one way only\n", .{ surface_list, line, fixture });
            ok = false;
        }
    }
    try testing.expectEqual(count, seen);
    if (!ok) return error.UnsafeFlipUnnoticed;
}

test "ownership words: a flip that meets no word it takes away is not applicable" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    // A declaration that does not exist, and a word the declaration does
    // not carry: neither may pass as a flip the fixture did not notice.
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership-flips=Debug.nothing:1:borrowed>unused|Debug.toString:1:escaped>unused", "tests/corpus/ownership/JsPure.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expectEqualStrings(
        "flip Debug.nothing:1:borrowed>unused: not applicable\nflip Debug.toString:1:escaped>unused: not applicable\n",
        r.stdout,
    );
}

test "ownership words: flipping core's Js words is noticed" {
    try expectFlips("ownership/core/JsWords.beni", &.{"--core"});
}

test "ownership words: flipping the Words fixture's words is noticed" {
    try expectFlips("ownership/Words.beni", &.{"--platform=node"});
}

test "ownership words: flipping Debug's words is noticed" {
    try expectFlips("ownership/JsPure.beni", &.{});
}

// `ownership/WordsBrowser.beni` pinned `Hosted.keyOf`'s `aliased` until
// 2026-10-26, when the keys became beni over `Js` (#877) and the word is
// inferred; its remaining rows, `Html.Event` and `Html.Pointer`, are
// `crossing`, the unsafe end already, so they have no flip (`-`). The
// `browser` platform's flips are the entry rows, pinned below by
// `HostedEntry` and `EntryInitProgram`; the entry rows of `browser-tea`,
// `browser-inline` and `Page` have no test that runs them (#1118).

test "ownership words: flipping Task's words is noticed" {
    try expectFlips("ownership/TaskWords.beni", &.{"--platform=browser-inline"});
}

// ---------------------------------------------------------------------------
// The bodies the words describe (ownership-checker.md §24.6, the owner's
// guard of 2026-10-12)
// ---------------------------------------------------------------------------

const bodies_list = "tests/corpus/ownership/word-bodies.txt";

/// The text a declaration's words describe, from its source file: for a
/// `.beni` file the signature and definition (from `pub name :` or `name :`
/// to the last indented line of the definition), for a `.js` sibling the
/// export (`export const name = …` or the `const` an `export { x as name }`
/// names, to its closing `;`), for a `.zig` file the lines between
/// `// ownership pin begin: name` and `// ownership pin end: name` (the
/// code generator's own form of a primitive it inlines, which is the code
/// that runs in place of the sibling). Whitespace runs fold to one space, so a
/// reformatting that changes no token does not move it; a comment inside it
/// does, which is on the safe side.
fn bodyOf(arena: std.mem.Allocator, source: []const u8, file: []const u8, name: []const u8) !?[]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, source, '\n');
    if (std.mem.endsWith(u8, file, ".beni")) {
        const sig_pub = try std.fmt.allocPrint(arena, "pub {s} :", .{name});
        const sig = try std.fmt.allocPrint(arena, "{s} :", .{name});
        const def = try std.fmt.allocPrint(arena, "{s} ", .{name});
        var in = false;
        while (lines.next()) |line| {
            if (!in) {
                // Compiler-only primitives pin their foreign signature here
                // and their actual implementation separately in the generator.
                const foreign_head = if (std.mem.startsWith(u8, line, "pub foreign ")) line["pub foreign ".len..] else if (std.mem.startsWith(u8, line, "foreign ")) line["foreign ".len..] else "";
                const rung = std.mem.indexOfScalar(u8, foreign_head, ' ');
                const foreign_sig = if (rung) |at| foreign_head[at + 1 ..] else "";
                if (std.mem.startsWith(u8, line, sig_pub) or std.mem.startsWith(u8, line, sig) or std.mem.startsWith(u8, foreign_sig, sig)) in = true else continue;
            } else if (line.len != 0 and line[0] != ' ' and !std.mem.startsWith(u8, line, def)) break;
            try out.appendSlice(arena, line);
            try out.append(arena, '\n');
        }
    } else if (std.mem.endsWith(u8, file, ".zig")) {
        // A span of the code generator that a primitive's words describe,
        // because it writes the primitive in place: between two markers.
        const begin = try std.fmt.allocPrint(arena, "// ownership pin begin: {s}", .{name});
        const end = try std.fmt.allocPrint(arena, "// ownership pin end: {s}", .{name});
        var in = false;
        while (lines.next()) |line| {
            const code = std.mem.trimStart(u8, line, " ");
            if (!in) {
                in = std.mem.startsWith(u8, code, begin);
                continue;
            }
            if (std.mem.startsWith(u8, code, end)) break;
            try out.appendSlice(arena, line);
            try out.append(arena, '\n');
        }
    } else {
        // `export { x as name }` names the `const` that holds it.
        var local = name;
        const alias = try std.fmt.allocPrint(arena, " as {s} }}", .{name});
        var it = std.mem.splitScalar(u8, source, '\n');
        while (it.next()) |line| if (std.mem.indexOf(u8, line, alias)) |at| {
            const open = std.mem.indexOf(u8, line, "{ ") orelse continue;
            local = line[open + 2 .. at];
        };
        const head_export = try std.fmt.allocPrint(arena, "export const {s} =", .{name});
        const head_local = try std.fmt.allocPrint(arena, "const {s} =", .{local});
        var in = false;
        var depth: i32 = 0;
        while (lines.next()) |line| {
            if (!in) {
                if (std.mem.startsWith(u8, line, head_export) or std.mem.startsWith(u8, line, head_local)) in = true else continue;
            }
            try out.appendSlice(arena, line);
            try out.append(arena, '\n');
            // Brackets are counted with no regard for strings, regular
            // expressions or templates: one unbalanced inside a literal runs the
            // scan on, which over-includes — an unrelated edit below may then
            // trip the pin, never miss one.
            for (line) |c| switch (c) {
                '{', '(' => depth += 1,
                '}', ')' => depth -= 1,
                else => {},
            };
            if (depth == 0 and std.mem.endsWith(u8, std.mem.trimEnd(u8, line, " "), ";")) break;
        }
    }
    if (out.items.len == 0) return null;
    var folded: std.ArrayList(u8) = .empty;
    var space = false;
    for (std.mem.trim(u8, out.items, " \n")) |c| {
        if (c == ' ' or c == '\n' or c == '\t') {
            space = true;
            continue;
        }
        if (space and folded.items.len != 0) try folded.append(arena, ' ');
        space = false;
        try folded.append(arena, c);
    }
    return folded.items;
}

test "ownership words: the bodies they describe have not changed" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, bodies_list, arena, .limited(1 << 20));
    var pinned: std.ArrayList([]const u8) = .empty;
    var ok = true;
    var rows = std.mem.splitScalar(u8, list, '\n');
    while (rows.next()) |row| {
        if (row.len == 0 or row[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, row, ' ');
        const file = fields.next() orelse return error.BodyRowWithoutFile;
        const decl = fields.next() orelse return error.BodyRowWithoutDeclaration;
        const hash = fields.next() orelse return error.BodyRowWithoutHash;
        try pinned.append(arena, decl);
        const name = decl[(std.mem.lastIndexOfScalar(u8, decl, '.') orelse return error.BodyRowName) + 1 ..];
        const source = try std.Io.Dir.cwd().readFileAlloc(testing.io, file, arena, .limited(1 << 24));
        const body = (try bodyOf(arena, source, file, name)) orelse {
            std.debug.print("{s}: {s} names {s}, which {s} does not declare\n", .{ bodies_list, decl, name, file });
            ok = false;
            continue;
        };
        var digest: [std.crypto.hash.sha2.Sha256.digest_length]u8 = undefined;
        std.crypto.hash.sha2.Sha256.hash(body, &digest, .{});
        const now = try arena.dupe(u8, &std.fmt.bytesToHex(digest, .lower));
        if (!std.mem.eql(u8, now, hash)) {
            std.debug.print(
                "{s} changed in {s}. Its ownership words were justified by reading that code: read it again, re-justify the words in docs/design/ownership-checker.md §24.8, and set its hash in {s} to {s}.\n",
                .{ decl, file, bodies_list, now },
            );
            ok = false;
        }
    }
    // Every declaration with words is pinned, but a `crossing` type, which
    // has no body.
    const surface = try std.Io.Dir.cwd().readFileAlloc(testing.io, surface_list, arena, .limited(1 << 20));
    var srows = std.mem.splitScalar(u8, surface, '\n');
    while (srows.next()) |row| {
        if (row.len == 0 or row[0] == '#') continue;
        var fields = std.mem.tokenizeScalar(u8, row, ' ');
        _ = fields.next() orelse continue;
        const decl = fields.next() orelse continue;
        const short = decl[(std.mem.lastIndexOfScalar(u8, decl, '.') orelse continue) + 1 ..];
        if (short.len != 0 and std.ascii.isUpper(short[0])) continue;
        for (pinned.items) |p| {
            if (std.mem.eql(u8, p, decl)) break;
        } else {
            std.debug.print("{s} carries ownership words and {s} pins no body for it\n", .{ decl, bodies_list });
            ok = false;
        }
    }
    if (!ok) return error.WordedBodyChanged;
}

/// One declaration of a package's BIR dump, as the pin gate reads it.
const DumpDecl = struct {
    module: []const u8,
    name: []const u8,
    value: bool,
    foreign: bool,
    worded: bool = false,
    /// Words in the v2 column.
    v2: bool = false,
    taken_result: bool = false,
    /// Every declaration this one names in its body, in any form (a call,
    /// a lambda, a partial application, an alias), qualified: the `refs`
    /// lines, `top N (name)` of its own module and `import_value M.name`
    /// of another.
    refs: std.ArrayList([]const u8) = .empty,
    /// The body's instructions, `%N` → what follows `= `, the root and
    /// each `let`'s value by local number: what `yields` follows.
    insts: std.StringHashMapUnmanaged([]const u8) = .empty,
    lets: std.StringHashMapUnmanaged([]const u8) = .empty,
    body: []const u8 = "",

    fn key(d: DumpDecl, arena: std.mem.Allocator) ![]const u8 {
        return std.fmt.allocPrint(arena, "{s}.{s}", .{ d.module, d.name });
    }
};

/// Every declaration of the package the dump `args` lowers, from the BIR
/// dump: its module, its name, whether it is a value, whether its words are
/// recorded (v1's column and the v2 one alike), and what it names.
fn dumpDecls(w: *World, args: []const []const u8, in_repo: bool, out: *std.ArrayList(DumpDecl)) !void {
    const arena = w.arena.allocator();
    const r = if (in_repo) try w.runWith(args, .{ .raw_diagnostics = true, .cwd = .inherit }) else try w.runWith(args, .{ .raw_diagnostics = true });
    if (r.exit_code != 0) {
        std.debug.print("{s} failed: {s}\n", .{ args[args.len - 1], r.stderr });
        return error.DumpFailed;
    }
    var module: []const u8 = "";
    var in_refs = false;
    var lines = std.mem.splitScalar(u8, r.stdout, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "module ")) {
            module = line["module ".len..];
            continue;
        }
        if (std.mem.startsWith(u8, line, "decl ")) {
            const head = if (std.mem.endsWith(u8, line, " (annotated)")) line[0 .. line.len - " (annotated)".len] else line;
            const colon = std.mem.indexOf(u8, head, ": ").? + 2;
            const header = head[colon..];
            const is_value = std.mem.indexOf(u8, header, "value ") != null;
            try out.append(arena, .{
                .module = module,
                .name = head[(std.mem.lastIndexOfScalar(u8, head, ' ') orelse continue) + 1 ..],
                .value = is_value,
                .foreign = std.mem.indexOf(u8, header, "foreign value ") != null,
            });
            in_refs = false;
            continue;
        }
        if (out.items.len == 0) continue;
        const d = &out.items[out.items.len - 1];
        if (std.mem.startsWith(u8, line, "  own ") or std.mem.startsWith(u8, line, "  own2 ")) {
            // A type's own word (`crossing`, slot `type`) words no value.
            if (d.value) d.worded = true;
            if (d.value and std.mem.startsWith(u8, line, "  own2 ")) d.v2 = true;
            if (std.mem.indexOf(u8, line, "res taken") != null) d.taken_result = true;
            continue;
        }
        if (std.mem.eql(u8, line, "  refs")) {
            in_refs = true;
            continue;
        }
        if (std.mem.startsWith(u8, line, "  body ")) {
            d.body = line["  body ".len..];
            continue;
        }
        if (std.mem.startsWith(u8, line, "  %")) {
            const eq = std.mem.indexOf(u8, line, " = ") orelse continue;
            const rhs = line[eq + 3 ..];
            try d.insts.put(arena, line[2..eq], rhs);
            if (std.mem.startsWith(u8, rhs, "let_def local ")) {
                const n = rhs["let_def local ".len..];
                const at = std.mem.lastIndexOf(u8, rhs, "= ") orelse continue;
                try d.lets.put(arena, n[0 .. std.mem.indexOfScalar(u8, n, ' ') orelse n.len], rhs[at + 2 ..]);
            }
            continue;
        }
        if (!in_refs) continue;
        if (!std.mem.startsWith(u8, line, "    ")) {
            in_refs = false;
            continue;
        }
        if (std.mem.startsWith(u8, line, "    top ")) {
            const open = std.mem.indexOfScalar(u8, line, '(') orelse continue;
            try d.refs.append(arena, try std.fmt.allocPrint(arena, "{s}.{s}", .{ module, line[open + 1 .. line.len - 1] }));
        } else if (std.mem.startsWith(u8, line, "    import_value ")) {
            try d.refs.append(arena, line["    import_value ".len..]);
        }
    }
}

/// The packages that may write ownership words, found on disk: core and
/// every platform under `platforms/` (shipped) and `tests/platforms/` (the
/// tests'), each with the directory its pins' files lie under. A corpus
/// fixture's own platform (`tests/corpus/**/platform`) is left out on
/// purpose: those are trust-boundary fixtures, words a test hands the
/// checker, not code a program runs.
const Package = struct { dir: []const u8, args: []const []const u8 };

fn wordedPackages(w: *World, out: *std.ArrayList(Package)) !void {
    const arena = w.arena.allocator();
    try out.append(arena, .{ .dir = "core", .args = &.{ "dump", "--stage=bir", "--core", "core" } });
    for ([_][]const u8{ "platforms", "tests/platforms" }) |root| {
        var dir = try std.Io.Dir.cwd().openDir(testing.io, root, .{ .iterate = true });
        defer dir.close(testing.io);
        var names: std.ArrayList([]const u8) = .empty;
        var it = dir.iterate();
        while (try it.next(testing.io)) |entry| {
            if (entry.kind != .directory) continue;
            const manifest = try std.fs.path.join(arena, &.{ root, entry.name, "beni.json" });
            _ = std.Io.Dir.cwd().statFile(testing.io, manifest, .{}) catch continue;
            try names.append(arena, try arena.dupe(u8, entry.name));
        }
        std.mem.sort([]const u8, names.items, {}, struct {
            fn less(_: void, a: []const u8, b: []const u8) bool {
                return std.mem.lessThan(u8, a, b);
            }
        }.less);
        for (names.items) |name| {
            const path = try std.fs.path.join(arena, &.{ root, name });
            const platform = if (std.mem.eql(u8, root, "platforms")) name else path;
            try out.append(arena, .{ .dir = path, .args = try arena.dupe([]const u8, &.{ "dump", "--stage=bir", try std.fmt.allocPrint(arena, "--platform={s}", .{platform}), path }) });
        }
    }
}

/// The pins of `word-bodies.txt`: a qualified declaration name to the
/// files whose rows name it. Two packages may have a module of one name
/// (`Tea` in browser-tea and browser-inline), so a pin counts for a package
/// only when its file lies under that package's directory.
const Pins = struct {
    files: std.StringHashMapUnmanaged(std.ArrayList([]const u8)) = .empty,

    fn parse(arena: std.mem.Allocator, list: []const u8) !Pins {
        var p: Pins = .{};
        var rows = std.mem.splitScalar(u8, list, '\n');
        while (rows.next()) |row| {
            if (row.len == 0 or row[0] == '#') continue;
            var fields = std.mem.tokenizeScalar(u8, row, ' ');
            const file = fields.next() orelse continue;
            const got = try p.files.getOrPut(arena, fields.next() orelse continue);
            if (!got.found_existing) got.value_ptr.* = .empty;
            try got.value_ptr.append(arena, file);
        }
        return p;
    }

    fn has(p: Pins, dir: []const u8, decl: []const u8) bool {
        const files = p.files.get(decl) orelse return false;
        for (files.items) |f| {
            if (f.len > dir.len and std.mem.startsWith(u8, f, dir) and f[dir.len] == '/') return true;
        }
        return false;
    }
};

test "ownership words: a pin counts for the package its file lies under, not for a module of the same name elsewhere" {
    const arena = testing.allocator;
    var state = std.heap.ArenaAllocator.init(arena);
    defer state.deinit();
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, bodies_list, state.allocator(), .limited(1 << 20));
    const pins = try Pins.parse(state.allocator(), list);
    try testing.expect(pins.has("platforms/browser-inline", "Tea.sandbox"));
    try testing.expect(pins.has("platforms/browser-tea", "Tea.sandbox"));
    try testing.expect(pins.has("tests/platforms/entry-shape", "Start.launch"));
    // The same list without browser-inline's and entry-shape's rows: the
    // namesakes' rows in browser-tea and entry do not stand in for them.
    var kept: std.ArrayList(u8) = .empty;
    var rows = std.mem.splitScalar(u8, list, '\n');
    while (rows.next()) |row| {
        if (std.mem.startsWith(u8, row, "platforms/browser-inline/Tea.beni") or std.mem.startsWith(u8, row, "tests/platforms/entry-shape/")) continue;
        try kept.appendSlice(state.allocator(), row);
        try kept.append(state.allocator(), '\n');
    }
    const fewer = try Pins.parse(state.allocator(), kept.items);
    try testing.expect(!fewer.has("platforms/browser-inline", "Tea.sandbox"));
    try testing.expect(!fewer.has("platforms/browser-inline", "Tea.element"));
    try testing.expect(fewer.has("platforms/browser-tea", "Tea.sandbox"));
    try testing.expect(!fewer.has("tests/platforms/entry-shape", "Start.launch"));
    try testing.expect(fewer.has("tests/platforms/entry", "Start.launch"));
    // A directory is a whole path segment: browser's rows are not browser-tea's.
    try testing.expect(!fewer.has("platforms/browser", "Tea.sandbox"));
}

/// Whether instruction `inst` of `d`'s body is the result of calling a
/// taken source: through a call of one (named directly, by an alias `let`,
/// or by a lambda that yields), a `let`'s body, a let-bound local, a
/// lambda's result (a partial application is one) or any branch of a case.
fn yields(arena: std.mem.Allocator, d: DumpDecl, inst: []const u8, sources: *const std.StringHashMapUnmanaged(void), depth: u32) std.mem.Allocator.Error!bool {
    if (depth > 256) return true;
    const rhs = d.insts.get(inst) orelse return false;
    if (std.mem.startsWith(u8, rhs, "call ")) {
        const callee = rhs["call ".len..];
        return isSource(arena, d, callee[0 .. std.mem.indexOfScalar(u8, callee, ' ') orelse callee.len], sources, depth + 1);
    }
    if (std.mem.startsWith(u8, rhs, "method_call ")) {
        const dot = std.mem.indexOf(u8, rhs, " .") orelse return false;
        const name = rhs[dot + 2 ..];
        return methodSource(sources, name[0 .. std.mem.indexOfScalar(u8, name, ' ') orelse name.len]);
    }
    if (std.mem.startsWith(u8, rhs, "let ") or std.mem.startsWith(u8, rhs, "lambda ") or std.mem.startsWith(u8, rhs, "branch ")) {
        const arrow = std.mem.lastIndexOf(u8, rhs, if (std.mem.startsWith(u8, rhs, "let ")) " in " else " -> ") orelse return false;
        return yields(arena, d, rhs[arrow + 4 ..], sources, depth + 1);
    }
    if (std.mem.startsWith(u8, rhs, "case ")) {
        const open = std.mem.indexOfScalar(u8, rhs, '[') orelse return false;
        var it = std.mem.tokenizeAny(u8, rhs[open + 1 .. rhs.len - 1], ", ");
        while (it.next()) |b| if (try yields(arena, d, b, sources, depth + 1)) return true;
        return false;
    }
    if (std.mem.startsWith(u8, rhs, "local ")) {
        const n = rhs["local ".len..];
        const value = d.lets.get(n[0 .. std.mem.indexOfScalar(u8, n, ' ') orelse n.len]) orelse return false;
        return yields(arena, d, value, sources, depth + 1);
    }
    return false;
}

/// Whether the function instruction `inst` names a taken source.
fn isSource(arena: std.mem.Allocator, d: DumpDecl, inst: []const u8, sources: *const std.StringHashMapUnmanaged(void), depth: u32) std.mem.Allocator.Error!bool {
    if (depth > 256) return true;
    const rhs = d.insts.get(inst) orelse return false;
    if (std.mem.startsWith(u8, rhs, "top ")) {
        const open = std.mem.indexOfScalar(u8, rhs, '(') orelse return false;
        return sources.contains(try std.fmt.allocPrint(arena, "{s}.{s}", .{ d.module, rhs[open + 1 .. rhs.len - 1] }));
    }
    for ([_][]const u8{ "import_value ", "qualified " }) |head| if (std.mem.startsWith(u8, rhs, head)) return sources.contains(rhs[head.len..]);
    if (std.mem.startsWith(u8, rhs, "local ")) {
        const n = rhs["local ".len..];
        const value = d.lets.get(n[0 .. std.mem.indexOfScalar(u8, n, ' ') orelse n.len]) orelse return false;
        return isSource(arena, d, value, sources, depth + 1);
    }
    if (std.mem.startsWith(u8, rhs, "lambda ")) {
        const arrow = std.mem.lastIndexOf(u8, rhs, " -> ") orelse return false;
        return yields(arena, d, rhs[arrow + 4 ..], sources, depth + 1);
    }
    return false;
}

/// A method call `.name` (static dispatch) is over-approximated by its
/// name: any source of that name, in any module.
fn methodSource(sources: *const std.StringHashMapUnmanaged(void), name: []const u8) bool {
    if (std.mem.indexOfScalar(u8, name, '.') != null) return false;
    var it = sources.keyIterator();
    while (it.next()) |k| if (std.mem.endsWith(u8, k.*, name) and k.len > name.len and k.*[k.len - name.len - 1] == '.') return true;
    return false;
}

/// What a package's declarations must have pinned, and why, into `need`;
/// `sources` carries the taken sources of the packages before it.
fn pinNeeds(arena: std.mem.Allocator, decls: []const DumpDecl, sources: *std.StringHashMapUnmanaged(void), need: *std.StringArrayHashMapUnmanaged([]const u8)) !void {
    // A declaration by qualified name.
    var index: std.StringHashMapUnmanaged(usize) = .empty;
    for (decls, 0..) |d, i| try index.put(arena, try d.key(arena), i);
    // The taken sources (§2.13.6's index obligation): a declaration with
    // a `taken` result, and every forwarder, a declaration whose result
    // IS one, in any form (`yields`) — a least fixpoint, across the
    // modules of every package dumped so far. A body that names a
    // source reads its result, or forwards it: both are pinned. A
    // caller of `foldl` names no source (`foldlFrom` reads, `foldl`'s
    // row covers its callers), so it is not.
    for (decls) |d| if (d.taken_result) try sources.put(arena, try d.key(arena), {});
    var grew = true;
    while (grew) {
        grew = false;
        for (decls) |d| {
            const key = try d.key(arena);
            if (sources.contains(key) or d.body.len == 0) continue;
            if (!try yields(arena, d, d.body, sources, 0)) continue;
            try sources.put(arena, key, {});
            grew = true;
        }
    }
    for (decls) |d| {
        const key = try d.key(arena);
        if (d.worded) {
            try need.put(arena, key, "carries ownership words");
            continue;
        }
        var names = sources.contains(key);
        for (d.refs.items) |r| names = names or sources.contains(r);
        var it = d.insts.valueIterator();
        while (it.next()) |rhs| {
            if (!std.mem.startsWith(u8, rhs.*, "method_call ")) continue;
            const dot = std.mem.indexOf(u8, rhs.*, " .") orelse continue;
            const name = rhs.*[dot + 2 ..];
            names = names or methodSource(sources, name[0 .. std.mem.indexOfScalar(u8, name, ' ') orelse name.len]);
        }
        if (names) try need.put(arena, key, if (sources.contains(key)) "forwards a `taken` result" else "reads a `taken` result");
    }
    // A worded beni body of a module with v2 rows (the asserted rows of
    // R-5.10.8: List, Ref, Deferred) is justified with the helpers it
    // runs: every declaration of its module it reaches. A v1 row of such
    // a module is justified the same way. A v1 row of a module with no
    // v2 row keeps v1's rule, its own body (a `Task` row reaches the
    // scheduler), and so do `Task`'s v1 rows now that it has v2 ones
    // (`spawn`, `join`): the v2 rows reach `fork` and the parts of the
    // scheduler a fiber runs, and those are pinned; the v1 rows
    // (`timeout`, `firstOf`, …) keep the rule they had.
    const v1_own_body = [_][]const u8{"Task"};
    var v2_modules: std.StringHashMapUnmanaged(void) = .empty;
    for (decls) |d| if (d.v2) try v2_modules.put(arena, d.module, {});
    var stack: std.ArrayList(usize) = .empty;
    for (decls, 0..) |d, i| {
        if (!d.worded or d.foreign or !v2_modules.contains(d.module)) continue;
        const exempt = for (v1_own_body) |m| {
            if (std.mem.eql(u8, m, d.module)) break true;
        } else false;
        if (d.v2 or !exempt) try stack.append(arena, i);
    }
    var seen: std.AutoHashMapUnmanaged(usize, void) = .empty;
    while (stack.pop()) |i| {
        if ((try seen.getOrPut(arena, i)).found_existing) continue;
        const d = decls[i];
        for (d.refs.items) |r| {
            const j = index.get(r) orelse continue;
            const target = decls[j];
            if (!target.value or !std.mem.eql(u8, target.module, d.module)) continue;
            if (!need.contains(r)) try need.put(arena, r, try std.fmt.allocPrint(arena, "is run by the worded {s}", .{try d.key(arena)}));
            if (!target.foreign) try stack.append(arena, j);
        }
    }
}

test "ownership words: every worded declaration, the helpers its body runs and every reader of a taken result have pinned bodies" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, bodies_list, arena, .limited(1 << 20));
    const pins = try Pins.parse(arena, list);
    var packages: std.ArrayList(Package) = .empty;
    try wordedPackages(&w, &packages);
    var ok = true;
    var sources: std.StringHashMapUnmanaged(void) = .empty;
    for (packages.items) |package| {
        var decls: std.ArrayList(DumpDecl) = .empty;
        try dumpDecls(&w, package.args, true, &decls);
        var need: std.StringArrayHashMapUnmanaged([]const u8) = .empty;
        try pinNeeds(arena, decls.items, &sources, &need);
        for (need.keys(), need.values()) |key, why| {
            if (pins.has(package.dir, key)) continue;
            std.debug.print("{s} {s}, and {s} pins no body for it under {s}/\n", .{ key, why, bodies_list, package.dir });
            ok = false;
        }
    }
    if (!ok) return error.WordedBodyUnpinned;
}

test "ownership words: a taken result is followed through every form that forwards it, and a fold's caller owes no pin" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try w.copyTreeInto("core", "core", null);
    // Forwarders of `traverseAt` in each form, each with a caller that
    // reads its result twice; a caller across modules; a fold's caller.
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, "core/List.beni", arena, .limited(1 << 22));
    try w.write("core/List.beni", try std.mem.concat(arena, u8, &.{
        list,
        \\
        \\
        \\lamTake : List a, Int → a
        \\lamTake = λa i → traverseAt a i
        \\
        \\
        \\letTake : List a, Int → a
        \\letTake a i =
        \\    x = traverseAt a i
        \\    x
        \\
        \\
        \\partTake : List a → a
        \\partTake = traverseAt _ 0
        \\
        \\
        \\aliasTake : List a, Int → a
        \\aliasTake a i =
        \\    t = traverseAt
        \\    t a i
        \\
        \\
        \\pub pubTake : List a, Int → a
        \\pubTake a i =
        \\    if i < 0 then traverseAt a 0 else traverseAt a i
        \\
        \\
        \\useLam : List a → a × a
        \\useLam xs =
        \\    ( lamTake xs 0, lamTake xs 0 )
        \\
        \\
        \\useLet : List a → a × a
        \\useLet xs =
        \\    ( letTake xs 0, letTake xs 0 )
        \\
        \\
        \\usePart : List a → a × a
        \\usePart xs =
        \\    ( partTake xs, partTake xs )
        \\
        \\
        \\useAlias : List a → a × a
        \\useAlias xs =
        \\    ( aliasTake xs 0, aliasTake xs 0 )
        \\
    }));
    const dict = try std.Io.Dir.cwd().readFileAlloc(testing.io, "core/Dict.beni", arena, .limited(1 << 22));
    try w.write("core/Dict.beni", try std.mem.concat(arena, u8, &.{
        dict,
        \\
        \\
        \\useCross : List a → a × a
        \\useCross xs =
        \\    ( List.pubTake xs 0, List.pubTake xs 0 )
        \\
        \\
        \\plainFold : List Int → Int
        \\plainFold xs =
        \\    List.foldl xs (λx acc → acc + x) 0
        \\
    }));
    var decls: std.ArrayList(DumpDecl) = .empty;
    try dumpDecls(&w, &.{ "dump", "--stage=bir", "--core", "core" }, false, &decls);
    var sources: std.StringHashMapUnmanaged(void) = .empty;
    var need: std.StringArrayHashMapUnmanaged([]const u8) = .empty;
    try pinNeeds(arena, decls.items, &sources, &need);
    for ([_][]const u8{ "List.lamTake", "List.letTake", "List.partTake", "List.aliasTake", "List.pubTake" }) |k| {
        try testing.expectEqualStrings("forwards a `taken` result", need.get(k) orelse return error.ForwarderMissed);
    }
    for ([_][]const u8{ "List.useLam", "List.useLet", "List.usePart", "List.useAlias", "Dict.useCross", "List.foldlFrom" }) |k| {
        try testing.expectEqualStrings("reads a `taken` result", need.get(k) orelse return error.ReaderMissed);
    }
    // `foldlFrom` reads; `foldl`'s row covers its callers.
    try testing.expect(!need.contains("Dict.plainFold"));
    try testing.expect(!need.contains("List.foldl"));
}

fn expectCoreSurface() !void {
    try expectSurface("core", &core_dump_args);
}

test "ownership words: core's are catalogued" {
    try expectCoreSurface();
}

test "ownership words: the browser platform's are catalogued" {
    try expectSurface("browser", &.{ "dump", "--stage=ownership", "--platform=browser-tea", "platforms/browser" });
}

test "ownership words: the html platform's are catalogued" {
    try expectSurface("html", &.{ "dump", "--stage=ownership", "--platform=browser-inline", "platforms/html" });
}

test "ownership words: the node platform's are catalogued" {
    try expectSurface("node", &.{ "dump", "--stage=ownership", "--platform=node", "platforms/node" });
}

fn expectBrowserSurfaces() !void {
    try expectSurface("browser-tea", &.{ "dump", "--stage=ownership", "--platform=browser-tea", "platforms/browser-tea" });
    try expectSurface("browser-inline", &.{ "dump", "--stage=ownership", "--platform=browser-inline", "platforms/browser-inline" });
}

test "ownership words: browser-tea and browser-inline are catalogued" {
    try expectBrowserSurfaces();
}

// ---------------------------------------------------------------------------
// `--ownership-everywhere` (ownership-checker.md §30.7, slice O0): the hidden
// flag that enforces on every platform until enforcement is the language's
// ---------------------------------------------------------------------------

test "ownership everywhere: a node program that writes a top-level list is refused only under the flag" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node
        \\
        \\
        \\xs : List Int
        \\xs = [ 1, 2, 3 ]
        \\
        \\
        \\main : Node.Program
        \\main = Node.printLines [ String.fromInt (bump 9) ]
        \\
        \\
        \\bump : Int → Int
        \\bump n = List.length (List.set xs 0 n)
        \\
    );
    const plain = try w.run(&.{ "check", "--platform=node", "--cache-dir=c", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), plain.exit_code);
    const forced = try w.run(&.{ "check", "--platform=node", "--ownership-everywhere", "--cache-dir=c", "Main.beni" });
    try testing.expectEqual(@as(u8, 1), forced.exit_code);
    try testing.expectEqual(@as(usize, 1), forced.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.top_level_list_changed, forced.diagnostics[0].code);
    // `build` enforces with it too.
    const built = try w.run(&.{ "build", "--platform=node", "--ownership-everywhere", "--no-cache", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 1), built.exit_code);
    try testing.expectEqual(diagnostic.Code.top_level_list_changed, built.diagnostics[0].code);
}

test "ownership everywhere: its cache entries are kept in a subdirectory of their own" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node
        \\
        \\
        \\main : Node.Program
        \\main = Node.printLines [ "ok" ]
        \\
    );
    // A summary block made under the flag's rows must never meet an
    // ordinary run, so its entries are written below `ownership-everywhere/`
    // and nowhere else.
    const forced = try w.run(&.{ "check", "--platform=node", "--ownership-everywhere", "--cache-dir=c", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), forced.exit_code);
    try testing.expect(w.exists("c/ownership-everywhere/v1"));
    try testing.expect(!w.exists("c/v1"));
    const plain = try w.run(&.{ "check", "--platform=node", "--cache-dir=c", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), plain.exit_code);
    try testing.expect(w.exists("c/v1"));
    // A subdirectory that cannot be made is the cache directory's own
    // usage failure: exit 2, the directory named.
    try w.write("d/ownership-everywhere", "a file\n");
    const blocked = try w.runWith(&.{ "check", "--platform=node", "--ownership-everywhere", "--cache-dir=d", "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 2), blocked.exit_code);
    try testing.expect(std.mem.startsWith(u8, blocked.stderr, "beni: cannot write 'd'"));
}

// §31.4 item 6: a list's line reads no record condition. With every record
// condition failing (the hidden `--ownership-records-lost`), the list lines
// are the same. A construction's guard (`condition(fresh2)` at `.0`, #720)
// once counted as a second choice at its path when its record condition
// failed, which made `t.0` approximate: `call` where it is `alias` (#773).
test "ownership records lost: a guard beside a result path does not move a list line" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\w1 x = ( x, x )
        \\
        \\
        \\pub wide : List Int → Int
        \\wide xs =
        \\    t = w1 xs
        \\    ys = [ …t.0, 1 ]
        \\    List.length ys + List.length xs
        \\
    );
    const plain = try w.runWith(&.{ "dump", "--stage=ownership", "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), plain.exit_code);
    const lost = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership-records-lost", "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), lost.exit_code);
    const line = "  7:12 construction t.0: rejected alias: xs holds it and is read at 8:22\n";
    try testing.expect(std.mem.indexOf(u8, plain.stdout, line) != null);
    try testing.expect(std.mem.indexOf(u8, lost.stdout, line) != null);
}

/// §30.5, §30.7 (O1): under the flag, the modules of core or of a platform
/// hold no rejected and no pending line — `browser-tea`'s `Tea.application`
/// held two before O1, its taggers forwarded inside a lambda (§30.9).
fn expectPlatformClean(argv: []const []const u8) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const r = try w.runWith(argv, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    var totals: ?[]const u8 = null;
    var lines = std.mem.splitScalar(u8, r.stdout, '\n');
    while (lines.next()) |line| if (std.mem.startsWith(u8, line, "total ")) {
        totals = line;
    };
    const line = totals orelse return error.NoTotals;
    if (!std.mem.endsWith(u8, line, "pending 0, rejected 0")) {
        std.debug.print("{s}\n", .{r.stdout});
        return error.PlatformHasOwnershipErrors;
    }
}

fn expectCoreClean() !void {
    try expectPlatformClean(&.{ "dump", "--stage=ownership", "--ownership-totals", "--ownership-everywhere", "core" });
}

test "ownership everywhere: core holds no rejected or pending line" {
    try expectCoreClean();
}

test "ownership everywhere: the node platform holds no rejected or pending line" {
    try expectPlatformClean(&.{ "dump", "--stage=ownership", "--ownership-totals", "--ownership-everywhere", "--platform=node", "platforms/node" });
}

test "ownership everywhere: the html platform holds no rejected or pending line" {
    try expectPlatformClean(&.{ "dump", "--stage=ownership", "--ownership-totals", "--ownership-everywhere", "--platform=html", "platforms/html" });
}

test "ownership everywhere: the browser platform holds no rejected or pending line" {
    try expectPlatformClean(&.{ "dump", "--stage=ownership", "--ownership-totals", "--ownership-everywhere", "--platform=browser", "platforms/browser" });
}

test "ownership everywhere: the browser-inline platform holds no rejected or pending line" {
    try expectPlatformClean(&.{ "dump", "--stage=ownership", "--ownership-totals", "--ownership-everywhere", "--platform=browser-inline", "platforms/browser-inline" });
}

fn expectTeaClean() !void {
    try expectPlatformClean(&.{ "dump", "--stage=ownership", "--ownership-totals", "--ownership-everywhere", "--platform=browser-tea", "platforms/browser-tea" });
}

test "ownership everywhere: the browser-tea platform holds no rejected or pending line" {
    try expectTeaClean();
}

test "ownership entry: Page.sandbox reports its row without the enforcement flag" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    // `update` writes its model in place. With no row that is a function
    // stored in a record, pending (§16.5); the direct row owns the model
    // (§20.3), so the write is accepted at the entry.
    try w.write("Main.beni",
        \\import Page
        \\
        \\
        \\update : ⊤, List Int → List Int
        \\update _ xs = List.push xs 1
        \\
        \\
        \\main : Page.Program
        \\main = Page.sandbox { init = λ⊤ → [], update = update, view = λxs → Page.text (String.fromInt (List.length xs)) }
        \\
    );
    const main = try std.fs.path.join(w.arena.allocator(), &.{ try w.projectPath(), "Main.beni" });
    const page = "--platform=tests/platforms/page";
    const checked = try w.runWith(&.{ "check", page, "--ownership-everywhere", "--no-cache", main }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    const report = try w.runWith(&.{ "dump", "--stage=ownership", page, main }, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expect(std.mem.indexOf(u8, report.stdout, "entry Main.update model: accepted entry") != null);
}

test "ownership v2 everywhere: tuple DAG keeps every path without repeated comparisons" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const checked = try w.runWith(&.{ "check", "--ownership=v2", "--ownership-everywhere", "--no-cache", "tests/corpus/check/good/OwnershipAnnotationDag.beni" }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(usize, 0), checked.diagnostics.len);
}

fn expectRendererIndependentEntry(platform: []const u8, path: []const u8) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const ordinary = try w.runWith(&.{ "dump", "--stage=ownership", platform, path }, .{ .cwd = .inherit, .raw_diagnostics = true });
    const universal = try w.runWith(&.{ "dump", "--stage=ownership", platform, "--ownership-everywhere", path }, .{ .cwd = .inherit, .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), ordinary.exit_code);
    try testing.expectEqual(@as(u8, 0), universal.exit_code);
    try testing.expectEqualStrings("", ordinary.stderr);
    try testing.expectEqualStrings("", universal.stderr);
    try testing.expect(std.mem.indexOf(u8, universal.stdout, "accepted entry") != null);
    try testing.expectEqualStrings(universal.stdout, ordinary.stdout);
}

// `browser-inline`'s `Tea` row reports the same on its copying twin, a
// copy of the platform whose manifest has no `"lists"` key
// (`ownership-checker.md` §28.10, amended 2026-12-10), where the check does
// not enforce: the enforcing and the copying mode of one renderer, which
// `browser-tea` without and with `--ownership-everywhere` stood for until
// #966's C4.
test "ownership entry: renderer mode does not change Tea's row" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try w.copyTreeInto("platforms/browser-inline", "_copying/browser-inline", null);
    const bytes = try std.Io.Dir.cwd().readFileAlloc(testing.io, "platforms/browser-inline/beni.json", arena, .limited(64 * 1024));
    var manifest = try std.json.parseFromSliceLeaky(std.json.Value, arena, bytes, .{});
    try testing.expect(manifest == .object and manifest.object.orderedRemove("lists"));
    try w.write("_copying/browser-inline/beni.json", try std.json.Stringify.valueAlloc(arena, manifest, .{ .whitespace = .indent_2 }));
    const twin = try std.fmt.allocPrint(arena, "--platform={s}", .{try w.projectSubPath(arena, "_copying/browser-inline")});
    // `EntryPush` is accepted `entry`; `EntryTakenElement` is refused,
    // so its check fails where the platform enforces and passes on the twin.
    for ([_][]const u8{ "tests/corpus/ownership/EntryPush.beni", "tests/corpus/ownership/EntryTakenElement.beni" }, [_]bool{ false, true }) |path, refused| {
        const copying = try w.runWith(&.{ "dump", "--stage=ownership", twin, path }, .{ .cwd = .inherit, .raw_diagnostics = true });
        const in_place = try w.runWith(&.{ "dump", "--stage=ownership", "--platform=browser-inline", path }, .{ .cwd = .inherit, .raw_diagnostics = true });
        try testing.expectEqual(@as(u8, 0), copying.exit_code);
        try testing.expectEqual(@as(u8, 0), in_place.exit_code);
        try testing.expectEqualStrings("", copying.stderr);
        try testing.expectEqualStrings("", in_place.stderr);
        if (!refused) try testing.expect(std.mem.indexOf(u8, in_place.stdout, "accepted entry") != null);
        try testing.expectEqualStrings(in_place.stdout, copying.stdout);
        const on_twin = try w.runWith(&.{ "check", twin, path }, .{ .cwd = .inherit });
        try testing.expectEqual(@as(u8, 0), on_twin.exit_code);
        const enforced = try w.runWith(&.{ "check", "--platform=browser-inline", path }, .{ .cwd = .inherit });
        try testing.expectEqual(@as(u8, if (refused) 1 else 0), enforced.exit_code);
    }
}

test "ownership entry: renderer mode does not change Browser's row" {
    // A fresh init is owned; the top-level init remains refused in both modes.
    try expectRendererIndependentEntry("--platform=browser", "tests/corpus/ownership/EntryInitProgram.beni");
}

test "ownership entry: renderer mode does not change hosted rows" {
    try expectRendererIndependentEntry("--platform=browser", "tests/corpus/ownership/HostedEntry.beni");
}

test "ownership entry: hosted update and settle own their state" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const out = try std.fmt.allocPrint(w.arena.allocator(), "--out={s}/out", .{try w.projectPath()});
    const built = try w.runWith(&.{ "build", "--platform=browser", "--ownership-everywhere", "--no-cache", out, "tests/corpus/ownership/HostedEntry.beni" }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);
}

fn expectHostedRefusal(path: []const u8) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const result = try w.runWith(&.{ "check", "--platform=browser", "--ownership-everywhere", "--no-cache", path }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 1), result.exit_code);
    try testing.expect(result.diagnostics.len != 0);
    for (result.diagnostics) |d| try testing.expectEqual(.list_may_be_shared, d.code);
}

test "ownership entry: update cannot share a duplicate state path" {
    try expectHostedRefusal("tests/corpus/ownership/HostedEntryDuplicateUpdate.beni");
}

test "ownership entry: settle cannot share a duplicate state path" {
    try expectHostedRefusal("tests/corpus/ownership/HostedEntryDuplicateSettle.beni");
}

test "ownership entry: update cannot write a view handler's state" {
    try expectHostedRefusal("tests/corpus/ownership/HostedEntryViewUpdate.beni");
}

test "ownership entry: settle cannot write a view handler's state" {
    try expectHostedRefusal("tests/corpus/ownership/HostedEntryViewSettle.beni");
}

test "ownership entry: update cannot write state retained by Host" {
    try expectHostedRefusal("tests/corpus/ownership/HostedEntryHostUpdate.beni");
}

test "ownership entry: settle cannot write state retained by Host" {
    try expectHostedRefusal("tests/corpus/ownership/HostedEntryHostSettle.beni");
}

test "ownership entry: the hosted word changes the verdict" {
    try expectFlips("ownership/HostedEntry.beni", &.{ "--platform=browser", "--ownership-everywhere" });
}

test "ownership entry: the program word changes the verdict" {
    try expectFlips("ownership/EntryInitProgram.beni", &.{ "--platform=browser", "--ownership-everywhere" });
}

test "ownership entry: Page's word is catalogued" {
    try expectSurface("page", &.{ "dump", "--stage=ownership", "--platform=tests/platforms/page", "tests/platforms/page" });
}

test "ownership words: the gpu test platform's are catalogued" {
    try expectSurface("gpu-test", &.{ "dump", "--stage=ownership", "--platform=tests/platforms/gpu", "tests/platforms/gpu" });
}

test "ownership entry: an unsupported settle shape leaves its writer pending" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const r = try w.runWith(&.{ "check", "--diagnostics=json", "--no-cache", "--platform=tests/platforms/entry-shape", "--ownership-everywhere", "tests/corpus/ownership/EntryMalformedSettle.beni" }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expect(r.diagnostics.len != 0);
    for (r.diagnostics) |d| try testing.expectEqual(.list_may_be_shared, d.code);
}

test "ownership everywhere: Tea private key tables have no refused writer" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const r = try w.runWith(&.{ "check", "--platform=browser-tea", "--ownership-everywhere", "--no-cache", "platforms/browser-tea/Tea.beni" }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expectEqual(@as(usize, 0), r.diagnostics.len);
}

test "dict keys: cached opaque facts constrain a fresh importer" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Maps.beni", "import Dict\n\npub opaque type Wrapped k = Wrapped (Dict.Dict k Int)\n");
    try w.write("Main.beni", "import Maps\n\ntype alias Value = Maps.Wrapped Int\n\nmain : Int\nmain = 0\n");
    const good = try w.run(&.{ "check", "--cache-dir=c", "Main.beni", "Maps.beni" });
    try testing.expectEqual(@as(u8, 0), good.exit_code);
    try w.write("Main.beni", "import Maps\n\ntype alias Value = Maps.Wrapped Bool\n\nmain : Int\nmain = 0\n");
    const warm = try w.run(&.{ "check", "--cache-dir=c", "Main.beni", "Maps.beni" });
    try testing.expectEqual(@as(u8, 1), warm.exit_code);
    try testing.expect(warm.diagnostics.len != 0);
    for (warm.diagnostics) |d| try testing.expectEqual(.invalid_dict_key, d.code);
    const cold = try w.run(&.{ "check", "--no-cache", "Main.beni", "Maps.beni" });
    try testing.expectEqual(@as(u8, 1), cold.exit_code);
    try testing.expectEqualStrings(warm.stderr, cold.stderr);
}

test "dict keys: a hidden body change invalidates a cached importer" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Maps.beni", "pub opaque type Wrapped k = Wrapped k\n");
    try w.write("Main.beni", "import Maps\n\ntype alias Value = Maps.Wrapped Bool\n\nmain : Int\nmain = 0\n");
    const before = try w.run(&.{ "check", "--cache-dir=c", "Main.beni", "Maps.beni" });
    try testing.expectEqual(@as(u8, 0), before.exit_code);
    try w.write("Maps.beni", "import Dict\n\npub opaque type Wrapped k = Wrapped (Dict.Dict k Int)\n");
    const after = try w.run(&.{ "check", "--cache-dir=c", "Main.beni", "Maps.beni" });
    try testing.expectEqual(@as(u8, 1), after.exit_code);
    try testing.expect(after.diagnostics.len != 0);
    for (after.diagnostics) |d| try testing.expectEqual(.invalid_dict_key, d.code);
}

test "dict keys: late schema facts survive a cached opaque boundary" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Models.beni",
        \\import Dict
        \\import Schema exposing (Conversion)
        \\
        \\conversion : Conversion a a
        \\conversion = Debug.todo "checker-only conversion"
        \\
        \\pub schema Pass item = item via conversion
        \\
        \\pub opaque type Box k = Box (Dict.Dict (Pass.Type k) Int)
        \\
    );
    try w.write("Main.beni", "import Models\n\ntype alias Value = Models.Box String\n\nmain : Int\nmain = 0\n");
    const good = try w.run(&.{ "check", "--cache-dir=c", "Main.beni", "Models.beni" });
    try testing.expectEqual(@as(u8, 0), good.exit_code);
    try w.write("Main.beni", "import Models\n\ntype alias Value = Models.Box Bool\n\nmain : Int\nmain = 0\n");
    const warm = try w.run(&.{ "check", "--cache-dir=c", "Main.beni", "Models.beni" });
    try testing.expectEqual(@as(u8, 1), warm.exit_code);
    try testing.expect(warm.diagnostics.len != 0);
    for (warm.diagnostics) |d| try testing.expectEqual(.invalid_dict_key, d.code);
    const cold = try w.run(&.{ "check", "--no-cache", "Main.beni", "Models.beni" });
    try testing.expectEqual(@as(u8, 1), cold.exit_code);
    try testing.expectEqualStrings(warm.stderr, cold.stderr);
}

test "full-type casts keep distinct nested nonrecursive constructor places" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Js
        \\
        \\pub nested : Js.Value → List Int
        \\nested value =
        \\    decoded : Maybe (Maybe (List Int))
        \\    decoded = Js.to value
        \\    case decoded of
        \\        Just (Just xs) → List.push xs 1
        \\        _ → []
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--core", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expect(std.mem.indexOf(u8, r.stdout, "#Just.0#Just.0") != null);
    try testing.expect(std.mem.indexOf(u8, r.stdout, "accepted param") != null);
}

/// Appendix C.2–C.5 of `ownership-v2.md` (§8 S4): the checker v2's walker
/// derives the contracts of core's loops, `mapHelp`, `List.map`,
/// `foldlFrom`, `List.foldl`, `foldrFrom` and `List.foldr`, from their
/// bodies (no ownership words, so no row a test supplies), and this golden
/// pins each `summary` line whole, a label's origin written `@n`. A change is read against Appendix C
/// before the golden is changed: a mismatch is a finding.
const core_loops = "tests/corpus/ownership/core-loops-v2.txt";

test "the checker v2 derives core's loops from their bodies, as Appendix C.2–C.5 says" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v2", "--core", "core/List.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    var got: std.ArrayList(u8) = .empty;
    for ([_][]const u8{ "mapHelp", "map", "foldlFrom", "foldl", "foldrFrom", "foldr" }) |name| {
        const head = try std.fmt.allocPrint(arena, "  summary {s}:", .{name});
        var lines = std.mem.splitScalar(u8, r.stdout, '\n');
        const line = while (lines.next()) |l| {
            if (std.mem.startsWith(u8, l, head)) break l;
        } else {
            std.debug.print("{s}: no summary line in the dump\n", .{name});
            return error.SummaryMissing;
        };
        // Words would make it an asserted row, not a derived one.
        try testing.expect(!std.mem.endsWith(u8, line, " (words)"));
        // A label's origin is an instruction's number, which any edit of
        // `core/List.beni` above it moves: written `@n`.
        var i: usize = 2;
        while (i < line.len) : (i += 1) {
            try got.append(arena, line[i]);
            if (line[i] != '@' or i + 1 >= line.len or !std.ascii.isDigit(line[i + 1])) continue;
            try got.append(arena, 'n');
            while (i + 1 < line.len and std.ascii.isDigit(line[i + 1])) i += 1;
        }
        try got.append(arena, '\n');
    }
    const text = try std.Io.Dir.cwd().readFileAlloc(testing.io, core_loops, arena, .limited(1 << 20));
    var want: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |l| if (l.len != 0 and l[0] != '#') {
        try want.appendSlice(arena, l);
        try want.append(arena, '\n');
    };
    try testing.expectEqualStrings(want.items, got.items);
}

/// Helpers that hand a list's elements to a callback, written into a copy of
/// core only: a supply is read where it is handed on (§2.10 `reads`, §2.11.3
/// *A supply is read*). A direct caller of `mapHelp` or `foldlFrom`, a
/// callback handed `traverseAt`'s element directly, and one handed it through
/// a callee that supplies its argument (#2297).
const supply_probes =
    \\
    \\
    \\pub probeMap : List a, (a → b) → List b
    \\probeMap xs func = mapHelp xs 0 0 (length xs) func (builder (length xs))
    \\
    \\
    \\pub probeFold : List a, b, (a, b → b) → b
    \\probeFold xs acc func = foldlFrom xs 0 (length xs) acc func
    \\
    \\
    \\applyTo : a, (a → b) → b
    \\applyTo x func = func x
    \\
    \\
    \\pub probePass : List a, (a → b) → b
    \\probePass xs func = applyTo (traverseAt xs 0) func
    \\
    \\
    \\pub probeHand : List a, (a → b) → b
    \\probeHand xs func = func (traverseAt xs 0)
    \\
;

test "the checker v2 reads what a helper supplies its callback, so an element written before the call is refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try w.copyTreeInto("core", "tcore", "_");
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, "core/List.beni", arena, .limited(1 << 22));
    try w.write("tcore/List.beni", try std.mem.concat(arena, u8, &.{ list, supply_probes }));
    const dump = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v2", "--core-root=tcore", "--core", "tcore/List.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), dump.exit_code);
    for ([_][]const u8{ "probeMap", "probeFold", "probePass", "probeHand" }) |name| {
        const head = try std.fmt.allocPrint(arena, "  summary {s}:", .{name});
        var lines = std.mem.splitScalar(u8, dump.stdout, '\n');
        const line = while (lines.next()) |l| {
            if (std.mem.startsWith(u8, l, head)) break l;
        } else return error.SummaryMissing;
        const reads = std.mem.indexOf(u8, line, "; reads ") orelse return error.NoReads;
        const end = std.mem.indexOfPos(u8, line, reads + 1, ";") orelse line.len;
        if (std.mem.indexOf(u8, line[reads..end], " π1[*]*") == null) {
            std.debug.print("{s} does not read π1's elements:\n{s}\n", .{ name, line });
            return error.SupplyNotRead;
        }
    }
    // The issue's program, through the callee that supplies its argument:
    // `List.map` writes `xs`'s elements in place unless `probePass` reads them.
    try w.write("Main.beni",
        \\import List
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    xs = [ [ 1 ], [ 2 ] ]
        \\    a = List.map xs λl → List.push l 9
        \\    b = List.probePass xs λl → List.length l
        \\    Node.print (String.fromInt (List.length a + b))
        \\
    );
    const r = try w.runWith(&.{ "check", "--platform=node", "--core-root=tcore", "--ownership=v2", "--ownership-everywhere", "--no-cache", "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expect(std.mem.indexOf(u8, r.stderr, "later-use: xs is read again at 10:9") != null);
}

test "growing full cast types settle on the composed path" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Js
        \\
        \\pub build : Int, a → Js.Value
        \\build n xs =
        \\    if n == 0 then
        \\        Js.from [ xs ]
        \\    else
        \\        build (n - 1) [ xs ]
        \\
        \\pub record : Int, a → Js.Value
        \\record n value =
        \\    if n == 0 then
        \\        Js.from [ value ]
        \\    else
        \\        record (n - 1) { item = value }
        \\
        \\pub cps : Int, a, (Js.Value → Int) → Int
        \\cps n value k =
        \\    if n == 0 then
        \\        k (Js.from [ value ])
        \\    else
        \\        cps (n - 1) { item = value } k
        \\
        \\flatten : a, List (List a) → List a
        \\flatten _ xs = List.concat xs
        \\
        \\pub provenance : Int, a, Js.Value → Js.Value
        \\provenance n x value =
        \\    if n == 0 then
        \\        Js.from (flatten x (Js.to value))
        \\    else
        \\        provenance (n - 1) [ x ] value
        \\
        \\pub thunk : Int, a → (⊤ → Js.Value)
        \\thunk n xs =
        \\    if n == 0 then
        \\        λ⊤ → Js.from [ xs ]
        \\    else
        \\        thunk (n - 1) [ xs ]
        \\
        \\pub localBuilder : List Int → List (List Int) × List Int
        \\localBuilder xs =
        \\    pack : a → Js.Value
        \\    pack v = Js.from [ v ]
        \\    decoded : List (List Int)
        \\    decoded = Js.to (pack xs)
        \\    ( List.push decoded [], xs )
        \\
        \\pub callbackBuilder : List Int → List (List Int) × List Int
        \\callbackBuilder xs =
        \\    pack : a → Js.Value
        \\    pack v = Js.from [ v ]
        \\    encoded = List.map [ xs ] pack
        \\    case encoded of
        \\        [ value ] →
        \\            decoded : List (List Int)
        \\            decoded = Js.to value
        \\            ( List.push decoded [], xs )
        \\        _ → ( [], xs )
        \\
        \\
        \\applySlot : { f : a → Js.Value }, a → Js.Value
        \\applySlot rec value = rec.f value
        \\
        \\pub slotBuilder : List Int → List (List Int) × List Int
        \\slotBuilder xs =
        \\    pack : a → Js.Value
        \\    pack v = Js.from [ v ]
        \\    decoded : List (List Int)
        \\    decoded = Js.to (applySlot { f = pack } xs)
        \\    ( List.push decoded [], xs )
        \\
    );
    const checked = try w.run(&.{ "check", "--core", "--ownership-everywhere", "--platform=node", "--no-cache", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqual(@as(usize, 0), checked.diagnostics.len);
}

// A `pub` core function that writes a parameter must be one of `List`'s eight
// writers: `Totality` keys its exemption of core's own callers on those names
// (`writes/Core.zig` `listWriter`), so a new wrapper that edits its argument
// would be total, and browser-inline would run it ahead of its branch.
/// The eight, as `writes/Core.zig` `listWriter` names them; a black-box test does not import the compiler.
fn isListWriter(name: []const u8) bool {
    for ([_][]const u8{ "set", "update", "push", "pop", "swap", "insertAt", "removeAt", "append" }) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

test "ownership: only List's eight writers are pub core functions that write a parameter" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const r = try coreOwnershipDump(&w);
    try testing.expectEqual(@as(u8, 0), r.exit_code);

    var found: usize = 0;
    var module: []const u8 = "";
    var lines = std.mem.splitScalar(u8, r.stdout, '\n');
    while (lines.next()) |line| {
        if (std.mem.startsWith(u8, line, "module ")) module = line["module ".len..];
        if (!std.mem.startsWith(u8, line, "  summary ")) continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse continue;
        const name = line["  summary ".len..colon];
        // The parameters' words, before any `res`: `π1 RAW[storage]`.
        const words = line[colon..];
        var writes = false;
        var toks = std.mem.tokenizeAny(u8, words, " ,;");
        while (toks.next()) |tok| {
            if (std.mem.eql(u8, tok, "res")) break;
            if (!std.mem.startsWith(u8, tok, "π")) continue;
            const word = toks.next() orelse break;
            if (std.mem.indexOfScalar(u8, word, 'W') != null) writes = true;
        }
        if (!writes) continue;

        const path = try std.fmt.allocPrint(arena, "core/{s}.beni", .{try std.mem.replaceOwned(u8, arena, module, ".", "/")});
        const text = try std.Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(1 << 22));
        var is_pub = false;
        var rows = std.mem.splitScalar(u8, text, '\n');
        while (rows.next()) |row| {
            if (!std.mem.startsWith(u8, row, "pub ")) continue;
            var toks2 = std.mem.tokenizeScalar(u8, row, ' ');
            while (toks2.next()) |t| {
                if (std.mem.eql(u8, t, "foreign") or std.mem.eql(u8, t, "pure") or std.mem.eql(u8, t, "impure") or std.mem.eql(u8, t, "suspends") or std.mem.eql(u8, t, "pub")) continue;
                if (std.mem.eql(u8, t, name) and std.mem.eql(u8, toks2.next() orelse "", ":")) is_pub = true;
                break;
            }
        }
        if (!is_pub) continue;
        found += 1;
        if (!std.mem.eql(u8, module, "List") or !isListWriter(name)) {
            std.debug.print("core's pub {s}.{s} writes a parameter and is not one of List's writers (writes/Core.zig `listWriter`)\n", .{ module, name });
            return error.UnlistedCoreWriter;
        }
    }
    try testing.expectEqual(@as(usize, 8), found);
}

test "explicit standalone ownership enforcement checks list sharing" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const path = "tests/corpus/check/good/StandaloneOwnershipFlag.beni";
    const ordinary = try w.runWith(&.{ "check", "--no-cache", path }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), ordinary.exit_code);
    try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{}), ordinary.diagnostics);
    const enforced = try w.runWith(&.{ "check", "--no-cache", "--ownership-everywhere", path }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 1), enforced.exit_code);
    try testing.expectEqualStrings("", enforced.stdout);
    try testing.expectEqualDeep(&[_]diagnostic.Diagnostic{.{
        .code = .list_still_used,
        .severity = .@"error",
        .span = .{ .file = path, .start = .{ .line = 4, .col = 15 }, .end = .{ .line = 4, .col = 33 } },
        .title = "LIST CHANGED WHILE STILL IN USE",
        .message = "`List.push` changes `values` in place, but `values` is read again afterwards.\n\n4|    changed = List.push values 1\n                ^^^^^^^^^^^^^^^^^^ the list is changed in place here\n5|    ( changed, values )\n                 ^^^^^^ and `values` is read here, after the change\n\nIf the list were changed in place, `values` would see the change when it is read\non line 5.\n\nTo change a copy and leave `values` as it was, copy it there:\n\n4|    changed = List.push (List.copy values) 1\n\nThis is sharing the checker can see: `values` is read on line 5, after the\nchange.",
    }}, enforced.diagnostics);
}

const p_sync_list = "tests/corpus/ownership/p-sync.txt";

/// The top-level declaration of `.beni` file text `text` around `at`.
fn declAround(text: []const u8, at: usize) ?[]const u8 {
    var lines = std.mem.splitScalar(u8, text[0..at], '\n');
    var name: ?[]const u8 = null;
    while (lines.next()) |l| {
        const s = if (std.mem.startsWith(u8, l, "pub ")) l[4..] else l;
        const end = std.mem.indexOf(u8, s, " :") orelse continue;
        if (end == 0 or !std.ascii.isLower(s[0])) continue;
        for (s[0..end]) |c| {
            if (!std.ascii.isAlphanumeric(c)) break;
        } else name = s[0..end];
    }
    return name;
}

fn pSyncWalk(arena: std.mem.Allocator, dir: []const u8, list: []const u8, ok: *bool) !void {
    var d = try std.Io.Dir.cwd().openDir(testing.io, dir, .{ .iterate = true });
    defer d.close(testing.io);
    var it = d.iterate();
    while (try it.next(testing.io)) |entry| {
        const path = try std.fmt.allocPrint(arena, "{s}/{s}", .{ dir, entry.name });
        if (entry.kind == .directory and !std.mem.eql(u8, entry.name, "zig")) try pSyncWalk(arena, path, list, ok);
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
        const text = try std.Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(1 << 24));
        for ([_][]const u8{ "\"addEventListener\"", "\"addListener\"", "\"prependListener\"", "\"on\"", "\"once\"" }) |word| {
            var at: usize = 0;
            while (std.mem.indexOfPos(u8, text, at, word)) |hit| : (at = hit + word.len) {
                const decl = declAround(text, hit) orelse continue;
                var rows = std.mem.splitScalar(u8, list, '\n');
                const listed = while (rows.next()) |row| {
                    var fs = std.mem.tokenizeScalar(u8, row, ' ');
                    _ = fs.next() orelse continue;
                    const file = fs.next() orelse continue;
                    const name = fs.next() orelse continue;
                    if (std.mem.eql(u8, file, path) and std.mem.endsWith(u8, name, decl) and name[name.len - decl.len - 1] == '.') break true;
                } else false;
                if (!listed) {
                    std.debug.print("{s}: `{s}` lets the host into beni and {s} does not list it\n", .{ path, decl, p_sync_list });
                    ok.* = false;
                }
            }
        }
    }
}

test "P-sync: every platform's bodies are listed and pinned, and no listener is added outside them" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const list = try std.Io.Dir.cwd().readFileAlloc(testing.io, p_sync_list, arena, .limited(1 << 20));
    const pins = try Pins.parse(arena, try std.Io.Dir.cwd().readFileAlloc(testing.io, bodies_list, arena, .limited(1 << 20)));
    var ok = true;
    var rows = std.mem.splitScalar(u8, list, '\n');
    while (rows.next()) |row| {
        if (row.len == 0 or row[0] == '#') continue;
        var fs = std.mem.tokenizeScalar(u8, row, ' ');
        const platform = fs.next() orelse return error.PSyncRow;
        const file = fs.next() orelse return error.PSyncRow;
        const decl = fs.next() orelse return error.PSyncRow;
        if (std.mem.eql(u8, file, "none")) continue;
        if (!pins.has(try std.fmt.allocPrint(arena, "platforms/{s}", .{platform}), decl)) {
            std.debug.print("{s}: {s} of {s} has no pinned body in {s}\n", .{ p_sync_list, decl, platform, bodies_list });
            ok = false;
        }
    }
    var d = try std.Io.Dir.cwd().openDir(testing.io, "platforms", .{ .iterate = true });
    defer d.close(testing.io);
    var it = d.iterate();
    while (try it.next(testing.io)) |entry| {
        if (entry.kind != .directory) continue;
        var named = std.mem.splitScalar(u8, list, '\n');
        const found = while (named.next()) |row| {
            if (std.mem.startsWith(u8, row, entry.name) and row.len > entry.name.len and row[entry.name.len] == ' ') break true;
        } else false;
        if (!found) {
            std.debug.print("platform {s} is not in {s}\n", .{ entry.name, p_sync_list });
            ok = false;
        }
        try pSyncWalk(arena, try std.fmt.allocPrint(arena, "platforms/{s}", .{entry.name}), list, &ok);
    }
    try testing.expect(ok);
}

// ---- the step 0 prototype of research report 110 (`--ownership=v3`, research report 111) ----

const own3_cases =
    \\import List
    \\
    \\
    \\type Tree
    \\    = Leaf
    \\    | Node (List Int) Tree Tree
    \\
    \\
    \\pub one : List Int → List Int
    \\one xs = List.push xs 1
    \\
    \\
    \\pub two : List Int → Int
    \\two xs =
    \\    ys = List.push xs 1
    \\    List.length xs + List.length ys
    \\
    \\
    \\pub three : Int → List Int
    \\three n = List.push [ n ] 2
    \\
    \\
    \\pub keys : List Int → List Int
    \\keys xs = List.foldl xs [] λx acc → List.push acc x
    \\
    \\
    \\pub four : List Int → List Int
    \\four xs = [ …xs, 4 ]
    \\
    \\
    \\pub five : List Int, List Int → List Int
    \\five xs ys = xs ++ ys
    \\
    \\
    \\pub six : List Int → List Int × List Int
    \\six xs = ( List.push xs 1, xs )
    \\
    \\
    \\pub grow : Tree → Tree
    \\grow t =
    \\    case t of
    \\        Leaf →
    \\            Leaf
    \\
    \\        Node items l r →
    \\            Node (List.push items 1) (grow l) r
    \\
    \\
    \\pub twice : List Int → List Int
    \\twice xs = five xs xs
    \\
    \\
    \\pub branch : Bool, List Int → List Int
    \\branch c xs = if c then List.push xs 1 else xs
    \\
;

test "ownership v3 (the step 0 prototype): the write rule on one module" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Cases.beni", own3_cases);
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Cases.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expectEqualStrings(
        \\total 13: accepted 10 (fresh 2, call 0, param 7, callback-param 1, once 0, entry 0; assumed 0), pending 0, rejected 3
        \\cause disjoint 1
        \\cause later-use 2
        \\
    , r.stdout);
    const full = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Cases.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), full.exit_code);
    for ([_][]const u8{
        // A parameter that the body writes: the contract asks the caller for it.
        "  10:10 List.push xs: accepted param\n",
        // The old list is read after the write.
        "  15:10 List.push xs: rejected later-use: it is read again at 16:5 (<call List.length>)\n",
        "  20:11 List.push <literal>: accepted fresh\n",
        // A lambda writes the accumulator that `List.foldl` hands it; the first value is the caller's own.
        "  24:11 call List.foldl <literal>: accepted fresh\n",
        "  24:37 List.push acc: accepted callback-param\n",
        "  28:13 construction xs: accepted param\n",
        "  32:17 ++ xs: accepted param\n",
        // The pair answers the old list beside the new one.
        "  36:12 List.push xs: rejected later-use: it is read again at 36:10 (<tuple>)\n",
        // The root's list and the lists of the deeper nodes are two locations.
        "  46:19 List.push items: accepted param\n",
        "  46:39 call Cases.grow l#Node.0: accepted param\n",
        // One list as the written operand and as the other operand.
        "  50:12 call Cases.five xs: rejected disjoint: another operand of the same operation reaches it\n",
        // The other arm of the `if` answers the old list, and does not run with the write.
        "  54:25 List.push xs: accepted param\n",
        "  summary grow: π1#Node.0 W π1#Node.0 W; res [#Node.0 π1@0] [#Node.0 π1@1]\n",
    }) |line| {
        if (std.mem.indexOf(u8, full.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, full.stdout });
            return error.TestExpectedLine;
        }
    }
}

test "ownership v3 (the step 0 prototype): a refusal is an error under enforcement, and the entry hands `update` its model" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Cases.beni", own3_cases);
    const refused = try w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Cases.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 1), refused.exit_code);
    try testing.expect(std.mem.indexOf(u8, refused.stderr, "List.push xs is refused: later-use") != null);
    try testing.expect(std.mem.indexOf(u8, refused.stderr, "call Cases.five xs is refused: disjoint") != null);
    // A writer kept where no rule follows it: the message names the fix
    // (ownership-v3-kernel.md §12 item 5).
    try w.write("Kept.beni",
        \\import Dict exposing (Dict)
        \\
        \\
        \\kept : ⊤ → Dict Int Int
        \\kept ⊤ =
        \\    ops = { ins = Dict.insert }
        \\    ops.ins (Dict.fromList [ ( 1, 10 ) ]) 3 30
        \\
    );
    const kept = try w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Kept.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 1), kept.exit_code);
    try testing.expect(std.mem.indexOf(u8, kept.stderr, "value Dict.insert is refused: call") != null);
    try testing.expect(std.mem.indexOf(u8, kept.stderr, "Call the function directly where it writes") != null);
    try testing.expect(std.mem.indexOf(u8, kept.stderr, "change a copy (`Dict.copy`)") != null);
    // Without the hidden flag the same module is v1's to judge.
    try w.write("Main.beni",
        \\import Page
        \\
        \\
        \\update : ⊤, List Int → List Int
        \\update _ xs = List.push xs 1
        \\
        \\
        \\main : Page.Program
        \\main = Page.sandbox { init = λ⊤ → [], update = update, view = λxs → Page.text (String.fromInt (List.length xs)) }
        \\
    );
    const main = try std.fs.path.join(w.arena.allocator(), &.{ try w.projectPath(), "Main.beni" });
    const page = "--platform=tests/platforms/page";
    const checked = try w.runWith(&.{ "check", page, "--ownership=v3", "--ownership-everywhere", "--no-cache", main }, .{ .cwd = .inherit });
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    const report = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", page, main }, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expect(std.mem.indexOf(u8, report.stdout, "entry Main.update model: accepted entry") != null);
}

/// `through` is generic in its answer and answers what its function
/// parameter answers. `run` hands it its own function parameter, whose answer
/// has `n` constructors with two lists each, two times, reads both answers at
/// each location, and pushes onto its list parameter.
fn answerThrough(a: std.mem.Allocator, n: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype T\n");
    for (0..n) |i| try out.print(a, "    {s} C{d} (List Int) (List Int)\n", .{ if (i == 0) "=" else "|", i });
    try out.appendSlice(a,
        \\
        \\
        \\through : (x → a), x → a
        \\through f x = f x
        \\
        \\
        \\size : T → Int
        \\size t =
        \\    case t of
        \\
    );
    for (0..n) |i| try out.print(a, "        C{d} a b →\n            List.length a + List.length b\n\n", .{i});
    try out.appendSlice(a,
        \\
        \\run : (Int → T), Int, List Int → List Int
        \\run mk k xs =
        \\    t = through mk k
        \\    u = through mk (k + 1)
        \\    List.push xs (size t + size u)
        \\
        \\
        \\make : Int → T
        \\make k = C0 [ k ] [ k, k ]
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (List.length (run make 3 [ 1, 2 ])))
        \\
    );
    return out.items;
}

test "ownership v3: the answer of a function parameter, read at each of 512 locations, is judged" {
    // The one wide location of `through`'s result holds the answer of `mk`,
    // and `run` reads it at each of the 512 locations of `T`. Each of them
    // built the same run of 512 atoms and removed its repeats: 262 144 atoms
    // for each of the two calls, and the walk of `run` passed its budget from
    // 192 constructors on (#2539). A call now keeps the run of the first
    // location for the others (kernel §8, *An expansion that reads nothing of
    // its location is made once for a call's result*).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try answerThrough(w.arena.allocator(), 256));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 2: accepted 2 (fresh 1, call 0, param 1,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 2: accepted 2 (fresh 1, call 0, param 1,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: the check of a shared run stops on no correct program" {
    // Two programs that the first check of a shared run stopped the safe
    // compiler on (the review of #2539). In the first, the answer of an
    // unknown function is lost, and the argument is a join of two lists of
    // the frame: the atoms of the kept run have the context of an arm, and
    // a walk that counts no work gives them none, so the two runs are
    // compared without contexts. In the second, the callee calls a function
    // held in a record of 19 fields: the walk to it makes an index of the
    // record's parts at its second step, which a check may not build, so
    // such an expansion is not kept for the next location.
    const programs = [_][]const u8{
        \\import Node
        \\
        \\
        \\through : (x → a), x → a
        \\through f x = f x
        \\
        \\
        \\swap : List Int → List Int × List Int
        \\swap xs = ( [ 1 ], xs )
        \\
        \\
        \\run : Bool, List Int, List Int → Int
        \\run b xs ys =
        \\    fs = [ swap, λvs → ( vs, [ 2 ] ) ]
        \\    g = Maybe.withDefault (List.head fs) swap
        \\    case through g (if b then xs else ys) of
        \\        ( p, q ) →
        \\            List.length p + List.length q
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (run True [ 1, 2 ] [ 3 ]))
        \\
        ,
        \\import Node
        \\
        \\
        \\type alias Big x a =
        \\    { f : x → a
        \\    , a1 : Int
        \\    , a2 : Int
        \\    , a3 : Int
        \\    , a4 : Int
        \\    , a5 : Int
        \\    , a6 : Int
        \\    , a7 : Int
        \\    , a8 : Int
        \\    , a9 : Int
        \\    , a10 : Int
        \\    , a11 : Int
        \\    , a12 : Int
        \\    , a13 : Int
        \\    , a14 : Int
        \\    , a15 : Int
        \\    , a16 : Int
        \\    , a17 : Int
        \\    , a18 : Int
        \\    }
        \\
        \\
        \\runBox : Big x a, x → a
        \\runBox box x =
        \\    g = box.f
        \\    g x
        \\
        \\
        \\probe : (List Int → List Int × List Int), List Int → List Int × List Int
        \\probe mk xs =
        \\    runBox { f = mk, a1 = 1, a2 = 2, a3 = 3, a4 = 4, a5 = 5, a6 = 6, a7 = 7, a8 = 8, a9 = 9, a10 = 10, a11 = 11, a12 = 12, a13 = 13, a14 = 14, a15 = 15, a16 = 16, a17 = 17, a18 = 18 } xs
        \\
        \\
        \\swap : List Int → List Int × List Int
        \\swap xs = ( [ 1 ], xs )
        \\
        \\
        \\main : Node.Program
        \\main =
        \\    case probe swap [ 1, 2 ] of
        \\        ( p, q ) →
        \\            Node.print (String.fromInt (List.length p + List.length q))
        \\
        ,
    };
    for (programs) |source| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try w.write("Main.beni", source);
        const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
        if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total ") == null) {
            std.debug.print("wanted a dump and exit 0; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr[0..@min(r.stderr.len, 2000)] });
            return error.TestUnexpectedVerdict;
        }
    }
}

/// A loop over a chain of `n` states (#2567): `step` sends each constructor
/// to the next one, with a push onto its list, and `loop` takes `k` steps.
/// With `lists` 2 each constructor has two lists, and `step` also changes
/// their places (#2850).
fn chainOfStates(a: std.mem.Allocator, n: u32, lists: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    const two = lists == 2;
    try out.appendSlice(a, "import Node\n\n\ntype T\n");
    for (0..n) |i| try out.print(a, "    {s} C{d} (List Int){s}\n", .{ if (i == 0) "=" else "|", i, if (two) " (List Int)" else "" });
    try out.appendSlice(a, "\n\nstep : T → T\nstep t =\n    case t of\n");
    for (0..n) |i| {
        if (two) {
            try out.print(a, "        C{d} a b →\n            C{d} (List.push b {d}) (List.push a {d})\n\n", .{ i, (i + 1) % n, i, i });
        } else try out.print(a, "        C{d} a →\n            C{d} (List.push a {d})\n\n", .{ i, (i + 1) % n, i });
    }
    try out.appendSlice(a, "\nloop : T, Int → T\nloop t k = if k ≤ 0 then t else loop (step t) (k - 1)\n\n\nsize : T → Int\nsize t =\n    case t of\n");
    for (0..n) |i| {
        if (two) {
            try out.print(a, "        C{d} a b →\n            List.length a + List.length b\n\n", .{i});
        } else try out.print(a, "        C{d} a →\n            List.length a\n\n", .{i});
    }
    try out.print(a, "\nmain : Node.Program\nmain = Node.print (String.fromInt (size (loop (C0 []{s}) 5)))\n", .{if (two) " []" else ""});
    return out.items;
}

/// A record `R` of `n` lists, `ints`, and `rot`, which answers its record
/// turned by `k` places for each `k` below `arms`: the result of `rot` holds
/// `arms` cells of its argument at each field, so a set of the runs of that
/// result has `n` times `arms` atoms. The caller appends the rest of the
/// program. The shapes are those of the adversarial review of #2845.
fn turnedRecords(a: std.mem.Allocator, n: u32, arms: u32) !std.ArrayList(u8) {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype alias R =\n");
    for (0..n) |i| try out.print(a, "    f{d} : List Int\n", .{i});
    try out.appendSlice(a, "\n\nints : List Int → String\nints xs = String.join (List.map xs String.fromInt) \",\"\n\n\nrot : R, Int → R\nrot r k =\n    case k of\n");
    for (0..arms) |k| {
        try out.print(a, "        {d} →\n            ", .{k});
        try recordFrom(&out, a, n, "r.f", k);
        try out.appendSlice(a, "\n\n");
    }
    try out.appendSlice(a, "        _ →\n            r\n");
    return out;
}

/// `{ f0 = <from><by>, f1 = <from><by + 1>, … }`, the field numbers modulo `n`.
fn recordFrom(out: *std.ArrayList(u8), a: std.mem.Allocator, n: u32, from: []const u8, by: usize) !void {
    for (0..n) |i| try out.print(a, "{s} f{d} = {s}{d}", .{ if (i == 0) "{" else ",", i, from, (i + by) % n });
    try out.appendSlice(a, " }");
}

/// `{ f0 = [ 0 ], f1 = [ 1 ], … }`.
fn recordOfNew(out: *std.ArrayList(u8), a: std.mem.Allocator, n: u32) !void {
    for (0..n) |i| try out.print(a, "{s} f{d} = [ {d} ]", .{ if (i == 0) "{" else ",", i, i });
    try out.appendSlice(a, " }");
}

/// The dump of v3 for `src` has each line of `want`.
fn expectVerdicts(w: *World, src: []const u8, want: []const []const u8) !void {
    try w.write("Main.beni", src);
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

/// A record of `n` lists, `step` that pushes onto each field, and `go` that
/// hands a new record through `calls` calls of `step` in a pipe (#2746).
fn listsThroughCalls(a: std.mem.Allocator, n: u32, calls: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype alias W =\n");
    for (0..n) |i| try out.print(a, "    f{d} : List Int\n", .{i});
    try out.appendSlice(a, "\n\ninit : Int → W\ninit k =\n");
    for (0..n) |i| try out.print(a, "    {s} f{d} = [ k ]\n", .{ if (i == 0) "{" else ",", i });
    try out.appendSlice(a, "    }\n\n\nstep : W → W\nstep w =\n    { w\n");
    for (0..n) |i| try out.print(a, "        {s} f{d} = List.push w.f{d} 1\n", .{ if (i == 0) "|" else ",", i, i });
    try out.appendSlice(a, "    }\n\n\ngo : Int → W\ngo n =\n    init n\n");
    for (0..calls) |_| try out.appendSlice(a, "        ▷ step\n");
    try out.appendSlice(a, "\n\nmain : Node.Program\nmain = Node.print (String.fromInt (List.length (go 1).f0))\n");
    return out.items;
}

/// `h` hands a record of `nw` lists through `calls` calls of `step` in a
/// pipe, then binds `pad` numbers, `lists` empty lists of a type of 2 000
/// locations, and `more` numbers (the adversarial review of #2746). Each
/// empty list is a root with an entry for each location of its type, made in
/// one call: a walk that holds many items for few units. With `touches`,
/// `h` also hands a new record to `touch` that many times: `touch` pushes
/// onto each field and answers a number, so its result reads no location of
/// its argument (the adversarial review of #2850).
fn wideListsAfterPipe(a: std.mem.Allocator, nw: u32, calls: u32, pad: u32, lists: u32, more: u32, touches: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype alias W =\n");
    for (0..nw) |i| try out.print(a, "    f{d} : List Int\n", .{i});
    try out.appendSlice(a, "\n\ntype alias BigR =\n");
    for (0..1000) |i| try out.print(a, "    b{d} : List Int\n", .{i});
    try out.appendSlice(a, "\n\ntype Big\n    = Big BigR\n\n\ninit : Int → W\ninit k =\n");
    for (0..nw) |i| try out.print(a, "    {s} f{d} = [ k ]\n", .{ if (i == 0) "{" else ",", i });
    try out.appendSlice(a, "    }\n\n\nstep : W → W\nstep w =\n    { w\n");
    for (0..nw) |i| try out.print(a, "        {s} f{d} = List.push w.f{d} 1\n", .{ if (i == 0) "|" else ",", i, i });
    try out.appendSlice(a, "    }\n");
    if (touches != 0) {
        try out.appendSlice(a, "\n\ntouch : W → Int\ntouch w =\n");
        for (0..nw) |i| try out.print(a, "    n{d} = List.length (List.push w.f{d} 2)\n", .{ i, i });
        try out.appendSlice(a, "    ");
        for (0..nw) |i| try out.print(a, "{s}n{d}", .{ if (i == 0) "" else " + ", i });
        try out.appendSlice(a, "\n");
    }
    try out.appendSlice(a, "\n\nh : Int → Int\nh k =\n    w =\n        init k\n");
    for (0..calls) |_| try out.appendSlice(a, "            ▷ step\n");
    for (0..touches) |i| try out.print(a, "    s{d} = touch (init k)\n", .{i});
    for (0..pad) |i| try out.print(a, "    t{d} = k\n", .{i});
    for (0..lists) |i| try out.print(a, "    a{d} : List Big\n    a{d} = []\n", .{ i, i });
    for (0..more) |i| try out.print(a, "    u{d} = k + {d}\n", .{ i, i });
    try out.appendSlice(a, "    List.length w.f0 + k");
    for (0..touches) |i| try out.print(a, " + s{d}", .{i});
    try out.appendSlice(a, "\n\n\nmain : Node.Program\nmain = Node.print (String.fromInt (h 1))\n");
    return out.items;
}

/// `make` answers a record of a value of a type that is recursive at
/// another type (`Nest (a × a)` in `Nest a`) and of `n` cells. `run` takes
/// two lists out of that value, below the level where the layout of the
/// record stops, and hands each to `grow`, which writes its argument and
/// answers it. So the argument is a part of a root with a location that the
/// root's layout does not name, and a read of it gives each entry of the
/// root (the adversarial review of #2850).
fn wideRootWithUnnamedPart(a: std.mem.Allocator, n: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Io\nimport List\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\n\n\ntype Nest a\n    = Flat a\n    | Deeper (Nest (a × a))\n\n\ntype alias Big =\n    n : Nest (List Int)\n");
    for (0..n) |i| try out.print(a, "    c{d} : Ref (List Int)\n", .{i});
    try out.appendSlice(a, "\n\nbuild : Int, a → Nest a\nbuild k x =\n    if k == 0 then\n        Flat x\n    else\n        Deeper (build (k - 1) ( x, x ))\n\n\nmake : Int → Big\nmake k =\n    { n = build 2 [ k ]\n");
    for (0..n) |i| try out.print(a, "    , c{d} = Ref.make [ k ]\n", .{i});
    try out.appendSlice(a, "    }\n\n\ngrow : List Int → List Int\ngrow xs = List.push xs 1\n\n\nrun : ⊤ → Int\nrun ⊤ =\n    b = make 1\n    case b.n of\n        Deeper (Deeper (Flat ( ( a, _ ), ( _, d ) ))) →\n            List.length (grow a) + List.length (grow d) + List.length (Ref.get b.c0)\n\n        _ →\n            0\n\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (String.fromInt (run ⊤))\n");
    return out.items;
}

/// A fiber that only reads a cell captures a handle that is one of several
/// cells, through four `if` and `case` in a row; two of the cells hold `m`
/// lists each (the adversarial review of #2847). The walk of values of the
/// handle keeps 48 bytes for each of the 2 `m` lists at once, and the list
/// of what the reader holds has repeats of one cell until the walk removes
/// them.
fn readerBehindJoins(a: std.mem.Allocator, m: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Io\nimport List\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\nimport Task\n\n\nints : List Int → String\nints xs = String.join (List.map xs String.fromInt) \",\"\n\n\nshowAll : List (List Int) → String\nshowAll xs = String.join (List.map xs ints) \";\"\n\n\ngo : Int → String\ngo k =\n    r = Ref.make [ [ 1 ] ]\n    s = Ref.make [ [ 2 ] ]\n    w = Ref.make [ [ 4 ] ]\n");
    for (0..2 * m) |i| try out.print(a, "    l{d} = [ {d} ]\n", .{ i, i });
    try out.appendSlice(a, "    u = Ref.make [ ");
    for (0..m) |i| try out.print(a, "{s}l{d}", .{ if (i == 0) "" else ", ", i });
    try out.appendSlice(a, " ]\n    v = Ref.make [ ");
    for (m..2 * m) |i| try out.print(a, "{s}l{d}", .{ if (i == m) "" else ", ", i });
    try out.appendSlice(a, " ]\n    c1 = if k > 0 then r else s\n    c2 = if k > 1 then c1 else c1\n    cu = if k > 5 then u else v\n    c3 =\n        case k of\n            0 →\n                c2\n\n            1 →\n                c2\n\n            _ →\n                cu\n    c4 = if k > 3 then c3 else w\n    g = Task.spawn λ⊤ → showAll (Ref.get c4)\n    Task.yieldNow ⊤\n    Task.join g\n\n\nmain : Program\nmain = Io.run λ⊤ →\n    Node.printLines [ go 1 ]\n");
    return out.items;
}

/// A record of `n` lists, `grow` that pushes onto each field in one update,
/// and `main` that hands it a new record.
fn recordOfLists(a: std.mem.Allocator, n: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype alias R =\n");
    for (0..n) |i| try out.print(a, "    f{d} : List Int\n", .{i});
    try out.appendSlice(a, "\n\ngrow : R → R\ngrow r =\n    { r\n");
    for (0..n) |i| try out.print(a, "        {s} f{d} = List.push r.f{d} {d}\n", .{ if (i == 0) "|" else ",", i, i, i });
    try out.appendSlice(a, "    }\n\n\nstart : Int → R\nstart k =\n");
    for (0..n) |i| try out.print(a, "    {s} f{d} = [ k ]\n", .{ if (i == 0) "{" else ",", i });
    try out.appendSlice(a, "    }\n\n\nmain : Node.Program\nmain = Node.print (String.fromInt (List.length (grow (start 1)).f0))\n");
    return out.items;
}

/// One function with a chain of `updates` record updates of `p.a`, and then
/// `reads` reads of `p.a.g0`: each read reaches each update and is read
/// first (kernel §11), a row for each pair (#2762).
fn rowsOfReads(a: std.mem.Allocator, updates: u32, reads: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype alias In =\n    g0 : Int\n    g1 : Int\n\n\ntype alias R =\n    f0 : Int\n    a : In\n\n\nh : R → Int\nh p =\n");
    for (0..updates) |i| {
        if (i == 0) try out.appendSlice(a, "    q0 =\n        { (p.a)\n") else try out.print(a, "    q{d} =\n        {{ q{d}\n", .{ i, i - 1 });
        try out.print(a, "            | g0 = {d}\n        }}\n", .{i});
    }
    for (0..reads) |j| try out.print(a, "    v{d} = p.a.g0\n", .{j});
    try out.print(a, "    q{d}.g0 + v0 + v{d}\n\n\nmain : Node.Program\nmain = Node.print (String.fromInt (h {{ f0 = 7, a = {{ g0 = 1, g1 = 2 }} }}))\n", .{ updates - 1, reads - 1 });
    return out.items;
}

test "ownership v3: a field path that closures capture after an update of a local is read first" {
    // `w` is a local of a `let`; `q` updates it, and two closures made after
    // the update capture `w.f1`. The captured path is read where the update
    // is, before its stores (kernel §6 rule 3, §11 item 10), so the update
    // is accepted. The test that `w` is bound where the update runs
    // (`boundBefore`) reads the place of two items of the block; no other
    // test of the gates reached that branch before (#2769).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node
        \\
        \\
        \\type alias R =
        \\    f0 : Int
        \\    f1 : Int
        \\
        \\
        \\bump : R → R
        \\bump r =
        \\    { r
        \\        | f0 = r.f0 + 1
        \\    }
        \\
        \\
        \\h : R, Int → Int
        \\h p c =
        \\    w = bump p
        \\    q =
        \\        { w
        \\            | f1 = 7
        \\        }
        \\    g0 = λx → x + w.f1
        \\    g1 = λx → x + w.f1
        \\    q.f1 * 100 + g0 c + g1 c
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (h { f0 = 1, f1 = 2 } 3))
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    const want = [_][]const u8{
        "11:5 update r: accepted param",
        "18:9 call Main.bump p.f0=: accepted param",
        "20:9 update w: accepted param",
        "total 5: accepted 5 (fresh 2, call 0, param 3,",
    };
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

test "ownership v3: the reads that are read first are placed in time linear in their number" {
    // 100 record updates of `p.a`, then 800 reads of `p.a.g0`: 80 000 rows
    // of a read that the lowering reads first. `hoistsApart` asked for each
    // field read of each row whether it is among the rows by a scan of all
    // of them, and `runsBefore` copied the operands of the block for each
    // row: 19.8 s on the gates' compiler, with 64 units counted for a row
    // (#2762). Each is a lookup now: 0.8 s. The verdicts are the same.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try rowsOfReads(w.arena.allocator(), 100, 800));
    const r = w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("80 000 rows: did not end in 10 s ({s})\n", .{@errorName(err)});
        return error.TestUnexpectedTime;
    };
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 101: accepted 101 (fresh 1, call 0, param 100,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 101: accepted 101 (fresh 1, call 0, param 100,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a call that writes 464 locations of a new record is judged" {
    // `grow` writes the slot and the list of each of 232 fields, and `main`
    // hands it a new record. Each of the 464 writes of the call is tested
    // against each other location of the record (kernel §5, test 2), and the
    // test copied the kept read of that location and compared its atoms: the
    // walk of `main` passed its budget from 230 fields on (#2534, #2535). A
    // write passes only the kept reads that have an atom at a root and entry
    // of it now (kernel §8), and the walk is in its budget.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try recordOfLists(w.arena.allocator(), 232));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 697: accepted 697 (fresh 0, call 464, param 233,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 697: accepted 697 (fresh 0, call 464, param 233,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

/// A record of `n` numbers, `step` that writes each field, and `go` that
/// hands a new record through `calls` calls of `step` (#2535).
fn recordThroughCalls(a: std.mem.Allocator, n: u32, calls: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype alias W =\n");
    for (0..n) |i| try out.print(a, "    f{d} : Int\n", .{i});
    try out.appendSlice(a, "\n\ninit : Int → W\ninit k =\n");
    for (0..n) |i| try out.print(a, "    {s} f{d} = k\n", .{ if (i == 0) "{" else ",", i });
    try out.appendSlice(a, "    }\n\n\nstep : W → W\nstep w =\n    { w\n");
    for (0..n) |i| try out.print(a, "        {s} f{d} = w.f{d} + 1\n", .{ if (i == 0) "|" else ",", i, i });
    try out.appendSlice(a, "    }\n\n\ngo : Int → W\ngo n =\n    init n\n");
    for (0..calls) |_| try out.appendSlice(a, "        ▷ step\n");
    try out.appendSlice(a, "\n\nmain : Node.Program\nmain = Node.print (String.fromInt (go 1).f0)\n");
    return out.items;
}

test "ownership v3: a record of 100 fields through 10 calls that write each field is judged" {
    // Each of the 1 000 writes of `go` is tested against each later read of
    // the record (kernel §5, test 4), and a read of a record that the frame
    // made tests each of its 100 runs. Each run is an old name for the
    // write, a step for each, and as many more for the lists of runs
    // (#2535). The runs of a root that are all old names are one step now
    // (kernel §8).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try recordThroughCalls(w.arena.allocator(), 100, 10));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 1001: accepted 1001 (fresh 0, call 1000, param 1,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 1001: accepted 1001 (fresh 0, call 1000, param 1,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a record of 250 fields through 10 calls that write each field is judged" {
    // The shape of #2535 itself: 2 500 writes. The walk of `go` needed 38
    // million units and earns 2.19 million. Three rules of kernel §8 take
    // it to 1.4 million: a write passes only the kept reads that it marked,
    // the runs of a root that are all old names are one step, and a later
    // read that its root's facts settle is no step.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try recordThroughCalls(w.arena.allocator(), 250, 10));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 2501: accepted 2501 (fresh 0, call 2500, param 1,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 2501: accepted 2501 (fresh 0, call 2500, param 1,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a write with two entries of one root marks the kept reads at each" {
    // `l` is the list of `p.a` or of `p.b`: two atoms of one root, at two
    // entries. `q.f0` holds `l` and `q.f3` holds the list of `p.b`. The
    // write of `q.f0` marks the kept reads at the root and entry of each of
    // its atoms (kernel §8), so it passes the kept read of `q.f3`, which
    // reaches it, and is refused; the write of `q.f3` is refused for `q.f0`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node
        \\
        \\
        \\type alias Q =
        \\    f0 : List Int
        \\    f1 : List Int
        \\    f2 : List Int
        \\    f3 : List Int
        \\
        \\
        \\type alias P =
        \\    a : List Int
        \\    b : List Int
        \\
        \\
        \\grow : Q → Q
        \\grow q =
        \\    { q
        \\        | f0 = List.push q.f0 0
        \\        , f1 = List.push q.f1 1
        \\        , f2 = List.push q.f2 2
        \\        , f3 = List.push q.f3 3
        \\    }
        \\
        \\
        \\go : P, Bool → Int
        \\go p c =
        \\    l = if c then p.a else p.b
        \\    q =
        \\        { f0 = l
        \\        , f1 = [ 1 ]
        \\        , f2 = [ 2 ]
        \\        , f3 = p.b
        \\        }
        \\    s = grow q
        \\    List.length s.f0 + List.length s.f3
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (go { a = [ 7 ], b = [ 8, 9 ] } False))
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    const want = [_][]const u8{
        "35:9 call Main.grow q.f0: rejected disjoint: another operand of the same operation reaches it",
        "35:9 call Main.grow q.f1: accepted fresh",
        "35:9 call Main.grow q.f2: accepted fresh",
        "35:9 call Main.grow q.f3: rejected disjoint: another operand of the same operation reaches it",
        "demands 15: accepted 13 (fresh 8, call 0, param 5,",
    };
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

test "ownership v3: a location that the callee only answers is passed by a later write" {
    // `o` holds the record `i` at `x` and at `y`. `g` writes the four
    // locations of `o.x` and only answers `o.y`. The first write is of the
    // slot `v`: of the answered locations it passes only the slot `v` of
    // `o.y` (the slots of two fields are two cells, kernel §11), which is
    // the written cell. The second write is of the slot `w`, and the slot
    // `w` of `o.y` has no kept read yet: the write passes it (kernel §8, *A
    // write passes only the kept reads that have an atom at a root and
    // entry of it*), and is refused for it, as each of the four writes is.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node
        \\
        \\
        \\type alias In =
        \\    v : List Int
        \\    w : List Int
        \\
        \\
        \\type alias Out =
        \\    x : In
        \\    y : In
        \\
        \\
        \\bump : In → In
        \\bump i =
        \\    { i
        \\        | v = List.push i.v 1
        \\        , w = List.push i.w 2
        \\    }
        \\
        \\
        \\wrap : In → Out
        \\wrap i =
        \\    { x = i
        \\    , y = i
        \\    }
        \\
        \\
        \\g : Out → Out
        \\g o =
        \\    { x = bump o.x
        \\    , y = o.y
        \\    }
        \\
        \\
        \\go : In → Int
        \\go i =
        \\    o = wrap i
        \\    p = g o
        \\    List.length p.x.v + List.length p.y.w
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (go { v = [ 7 ], w = [ 8, 9 ] }))
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    const want = [_][]const u8{
        "39:9 call Main.g o.x.v=: rejected disjoint: another operand of the same operation reaches it",
        "39:9 call Main.g o.x.w=: rejected disjoint: another operand of the same operation reaches it",
        "39:9 call Main.g o.x.v: rejected disjoint: another operand of the same operation reaches it",
        "39:9 call Main.g o.x.w: rejected disjoint: another operand of the same operation reaches it",
    };
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

test "ownership v3: a later read of a function parameter's answer is tested against the write" {
    // `ys` is the answer of the function parameter `f`, which was handed
    // `xs` and can answer it. The write of `xs` has no atom of the answer's
    // root, and the answer has no run; but what the function was handed can
    // be in its answer (`rootReach`), so the facts of the root do not settle
    // the pair (kernel §8, *A later read that its root's facts settle is no
    // step*), and the write is refused for the later read of `ys`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node
        \\
        \\
        \\run : (List Int → List Int), List Int → Int
        \\run f xs =
        \\    ys = f xs
        \\    zs = List.push xs 1
        \\    List.length ys + List.length zs
        \\
        \\
        \\keep : (List Int → List Int), Int → Int
        \\keep f n =
        \\    xs = [ n ]
        \\    ys = f xs
        \\    zs = List.push xs 1
        \\    List.length ys + List.length zs
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (run (λxs → xs) [ 7, 8 ] + keep (λxs → xs) 3))
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    const want = [_][]const u8{
        "7:10 List.push xs: rejected later-use: it is read again at 8:5 (<call List.length>)",
        "15:10 List.push xs: rejected later-use: it is read again at 16:5 (<call List.length>)",
    };
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

test "ownership v3: a write is compared with a kept read that holds a function parameter's answer" {
    // `grow` writes 8 locations of `r`, so the call keeps an index of its
    // kept reads by the root and entry of their atoms, and a write passes
    // only the kept reads that have an atom at a root and entry of it
    // (kernel §8). The field `b` holds the answer of the function parameter
    // `f`, which can be `xs`: the answer's atom has its own root, and the
    // cells of `xs` are in its base. Such a read has no place in the index
    // and is compared with each write, so the write of `r.a` (the cells of
    // `xs`) is refused: `b` reaches it. The write of `r.b`, the answer
    // itself, asks `main` that the function answer its own (kernel §6 rule
    // 8, *A write of what a function parameter answers*), and `main`'s
    // `λxs → xs` answers the `xs` that `run` reads again: refused there.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node
        \\
        \\
        \\type alias R =
        \\    a : List Int
        \\    b : List Int
        \\    c : List Int
        \\    d : List Int
        \\
        \\
        \\grow : R → R
        \\grow r =
        \\    { r
        \\        | a = List.push r.a 1
        \\        , b = List.push r.b 2
        \\        , c = List.push r.c 3
        \\        , d = List.push r.d 4
        \\    }
        \\
        \\
        \\run : (List Int → List Int), List Int → Int
        \\run f xs =
        \\    ys = f xs
        \\    r =
        \\        { a = xs
        \\        , b = ys
        \\        , c = [ 1 ]
        \\        , d = [ 2 ]
        \\        }
        \\    s = grow r
        \\    List.length s.a + List.length s.b
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (run (λxs → xs) [ 7, 8 ]))
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    const want = [_][]const u8{
        "30:9 call Main.grow r.a: rejected disjoint: another operand of the same operation reaches it",
        "30:9 call Main.grow r.c: accepted fresh",
        "30:9 call Main.grow r.d: accepted fresh",
        "35:36 value <call Main.run>: rejected supply: the function writes a parameter that the callee reads again or does not hand as its own",
        "total 15: accepted 13 (fresh 7, call 0, param 6,",
    };
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

// The first full run of the sanitiser corpus under the prototype accepted 19
// programs that it must refuse (research report 111 §4.2). Each has a write
// that changes a list in place while another holder reads it: a plain build
// and a sanitised build print different text, or the sanitised run traps.
// The causes: the answer of a function parameter (what it can hold, and where
// it goes), a function that keeps what it is handed, two parts of one handed
// value, a prepend that answers the spread's array, evidence, and an `entry`
// record of an unknown shape.
test "ownership v3 (the step 0 prototype): the sanitiser fixtures that the first full run accepted are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const dir = "tests/corpus/run/";
    // Each fixture: where its first refusal is, the cause, and how many refusals it has.
    const Want = struct { name: []const u8, at: []const u8, cause: []const u8, count: usize };
    const single = [_]Want{
        .{ .name = "SanitiserAnswerLeft", .at = "36:9", .cause = "escaped", .count = 2 },
        .{ .name = "SanitiserCellStaleLength", .at = "27:11", .cause = "supply", .count = 1 },
        .{ .name = "SanitiserCellStoredCapture", .at = "28:22", .cause = "later-use", .count = 4 },
        .{ .name = "SanitiserFoldAlternativesShared", .at = "51:16", .cause = "disjoint", .count = 5 },
        // Two since kernel §13: `step`'s store of `a` into its parameter's cell, after its write of `acc`, is no escape before that write; the fold still refuses.
        .{ .name = "SanitiserFoldAnswerFedKept", .at = "30:11", .cause = "supply", .count = 2 },
        .{ .name = "SanitiserFoldHandsLabelKeeps", .at = "32:29", .cause = "supply", .count = 1 },
        .{ .name = "SanitiserFoldKeepsAnswer", .at = "28:10", .cause = "supply", .count = 6 },
        .{ .name = "SanitiserLabelRounds", .at = "26:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserLabelRoundsOrder", .at = "22:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserPairCrossEdgeFold", .at = "24:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserPairCrossEdgeFoldr", .at = "24:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserPairCrossEdgeLoop", .at = "47:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserPairCycleFold", .at = "22:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserPairCycleLoop", .at = "28:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserPairCycleParam", .at = "27:9", .cause = "later-use", .count = 1 },
        .{ .name = "SanitiserPrependFrontHeld", .at = "39:22", .cause = "later-use", .count = 3 },
        .{ .name = "SanitiserRecordCallbackShared", .at = "47:9", .cause = "disjoint", .count = 4 },
    };
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(a, &.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node" });
    for (single) |want| try argv.append(a, try std.fmt.allocPrint(a, dir ++ "{s}.beni", .{want.name}));
    const r = try w.runWith(argv.items, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    for (single) |want| {
        // The header of a refusal names the file and the position; its text has the cause.
        const file = try std.fmt.allocPrint(a, " " ++ dir ++ "{s}.beni:", .{want.name});
        const header = try std.fmt.allocPrint(a, "{s}{s}\n", .{ file, want.at });
        var ok = false;
        if (std.mem.indexOf(u8, r.stderr, header)) |i| {
            if (std.mem.indexOfPos(u8, r.stderr, i, "refused:")) |j| {
                ok = std.mem.startsWith(u8, std.mem.trimStart(u8, r.stderr[j + "refused:".len ..], " \n"), want.cause);
            }
        }
        if (!ok or std.mem.count(u8, r.stderr, file) != want.count) {
            std.debug.print("{s}: wanted {d} refusals, the first at {s} with the cause {s}; in:\n{s}\n", .{ want.name, want.count, want.at, want.cause, r.stderr });
            return error.TestExpectedRefusal;
        }
    }
    // A method that writes its parameter, handed as `where` evidence at a call.
    const ev = dir ++ "SanitiserEvidenceWriter";
    const evidence = try w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "--root=" ++ ev, ev ++ "/Main.beni", ev ++ "/Stack.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expectEqual(@as(u8, 1), evidence.exit_code);
    try testing.expect(std.mem.indexOf(u8, evidence.stderr, "handed as evidence") != null);
    // An `entry` record that fails the shape test of the state protocol.
    const en = dir ++ "SanitiserEntryUnsupported";
    const entry = try w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=" ++ en ++ "/platform", "--root=" ++ en, en ++ "/Main.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit });
    try testing.expectEqual(@as(u8, 1), entry.exit_code);
    try testing.expect(std.mem.indexOf(u8, entry.stderr, "goes where") != null);
}

// A function that writes its parameter, captured by a lambda that goes to
// `List.foldl`. The lambda's contract says what it hands the captured
// function, and the fold's contract says what it hands the lambda: the two
// compose (research report 112 §2.4). So the write is a demand on `q` at the
// call of the fold. It is refused while `q` is read later, and accepted when
// it is not. Report 111's prototype made no demand at first (a trap), and
// then refused both.
test "ownership v3: a function that a lambda captured is judged where the lambda goes" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Captured.beni",
        \\import List
        \\
        \\
        \\pub run : List Int → Int
        \\run q =
        \\    h = λa x → List.push a x
        \\    r = List.foldl [ 1, 2 ] q λx acc → h acc x
        \\    List.length q + List.length r
        \\
        \\
        \\pub runDead : List Int → Int
        \\runDead q =
        \\    h = λa x → List.push a x
        \\    r = List.foldl [ 1, 2 ] q λx acc → h acc x
        \\    List.length r
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Captured.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  7:9 call List.foldl q: rejected later-use: it is read again at 8:5 (<call List.length>)\n",
        "  14:9 call List.foldl q: accepted param\n",
        "total 4: accepted 3 (fresh 0, call 0, param 1, callback-param 2, once 0, entry 0; assumed 0), pending 0, rejected 1\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The faults of round 2 (research report 112 §3). Each function has a write
// that changes a list in place while another holder reads it, and report
// 111's prototype accepted each one. In each, a known function reached a
// consumer by a way on which the walk dropped its code, and nothing judged
// it. The rule of report 112 has one answer: a function value leaves the
// known state only through `flow`, and a consumer that no contract describes
// is the `top` use.
//
// - `nest`: a nested fold whose callback is a composition (129 programs of
//   `bench/ownership-sweeps/folds-callbacks.mjs`). `cb` is captured by the
//   outer lambda and goes to `comp`, whose contract had no fact for it.
// - `twice`: a closure handed back without a run, then run two times (24
//   programs of `handed-back.mjs`). The closure hands a captured list to a
//   captured function that writes.
// - `joinArg`, `joinCallee`: a function in an arm of a `case`, at a function
//   parameter and as a callee.
// - `later`: a local function that an earlier local function calls.
// - `selfPass`: a local function that hands itself to `List.map`.
// - `capEsc`, `capEsc2`: a closure that puts a captured list into a cell,
//   handed to `List.map` as it is, and answered by a function first.
// - `ansTwice`: one answer of a function parameter at two elements of a list.
//
// The last seven are not in a sweep: the rule predicted them.
test "ownership v3: the faults of round 2 are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Round2.beni",
        \\import List
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree
        \\    = Node (List Int) (List Tree)
        \\
        \\
        \\comp : (x, a → b), (x, b → c) → (x, a → c)
        \\comp f g =
        \\    λx a → g x (f x a)
        \\
        \\
        \\pub nest : List Int → Int
        \\nest s =
        \\    cb = λx a → List.push a x
        \\    res =
        \\        List.foldl [ 1, 2 ] s λy a0 →
        \\            List.foldl [ y ] a0 (comp cb λ_ v → v)
        \\    List.length res + List.length s
        \\
        \\
        \\back : (⊤ → List Int) → Maybe (⊤ → List Int)
        \\back f =
        \\    Just f
        \\
        \\
        \\pub twice : Int → Int
        \\twice n =
        \\    k = [ n ]
        \\    p = λl → List.push l 1
        \\    case back (λ⊤ → p k) of
        \\        Just g →
        \\            _ = g ⊤
        \\            List.length (g ⊤)
        \\
        \\        Nothing →
        \\            0
        \\
        \\
        \\pub joinArg : Int → Int
        \\joinArg c =
        \\    xs = [ [ 1 ], [ 2 ] ]
        \\    ys =
        \\        List.map xs
        \\            (case c of
        \\                0 →
        \\                    λl → List.push l 1
        \\
        \\                _ →
        \\                    λl → l
        \\            )
        \\    List.length ys + List.length xs
        \\
        \\
        \\pub joinCallee : Int → Int
        \\joinCallee c =
        \\    q = [ c ]
        \\    r =
        \\        (case c of
        \\            0 →
        \\                λl → List.push l 1
        \\
        \\            _ →
        \\                λl → l
        \\        )
        \\            q
        \\    List.length r + List.length q
        \\
        \\
        \\pub later : Int → Int
        \\later c =
        \\    q = [ c ]
        \\    a n acc = if n == 0 then acc else b (n - 1) acc
        \\    b n acc = a n (List.push acc n)
        \\    r = a 2 q
        \\    List.length r + List.length q
        \\
        \\
        \\sum : Tree → Int
        \\sum t =
        \\    case t of
        \\        Node items kids →
        \\            List.length items + List.foldl kids 0 λk n → n + sum k
        \\
        \\
        \\pub selfPass : Int → Int
        \\selfPass c =
        \\    kid = Node [ 1 ] []
        \\    t = Node [ c ] [ kid ]
        \\    walk u =
        \\        case u of
        \\            Node items kids →
        \\                Node (List.push items 9) (List.map kids walk)
        \\    r = walk t
        \\    sum r + sum kid
        \\
        \\
        \\pub capEsc : Int → Int
        \\capEsc c =
        \\    k = [ c ]
        \\    r = Ref.make []
        \\    _ =
        \\        List.map [ 1 ] λx →
        \\            Ref.set r k
        \\            x
        \\    k2 = List.push k 9
        \\    List.length k2 + List.length (Ref.get r)
        \\
        \\
        \\keepIn : Ref (List Int), List Int → (Int → Int)
        \\keepIn r k =
        \\    λx →
        \\        Ref.set r k
        \\        x
        \\
        \\
        \\pub capEsc2 : Int → Int
        \\capEsc2 c =
        \\    k = [ c ]
        \\    r = Ref.make []
        \\    _ = List.map [ 1 ] (keepIn r k)
        \\    k2 = List.push k 9
        \\    List.length k2 + List.length (Ref.get r)
        \\
        \\
        \\dupTwice : (List Int → List Int), List Int → List (List Int)
        \\dupTwice f xs =
        \\    r = f xs
        \\    [ r, r ]
        \\
        \\
        \\pub ansTwice : Int → Int
        \\ansTwice c =
        \\    v = dupTwice (λl → List.push l 1) [ c ]
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\pub joinArgLive : Int → Int
        \\joinArgLive c =
        \\    xs = [ [ 1 ], [ 2 ] ]
        \\    ys =
        \\        List.map xs
        \\            (case c of
        \\                0 →
        \\                    λl → List.push l 1
        \\
        \\                _ →
        \\                    λl → l
        \\            )
        \\    List.length ys + List.foldl xs 0 λl n → n + List.length l
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Round2.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        // `nest`: `comp` runs its first function with a value that has no claim.
        "  18:9 value <call List.foldl>: rejected supply: the callee hands the function a value that it does not own\n",
        // `twice`: `back` loses the closure, so each function that it captured is in the default.
        "  32:10 value <call Round2.back>: rejected supply: the function writes a parameter that the callee reads again or does not hand as its own\n",
        // `joinArg`: each arm flows to the parameter of `List.map`, so the write is a demand on `xs`.
        // `List.length xs` reads the outer array alone (`borrowed shallow`), never the elements the
        // map wrote, so the write is safe; `joinArgLive` reads the elements after it.
        "  45:9 call List.map xs[*]: accepted fresh\n",
        "  144:9 call List.map xs[*]: rejected later-use: it is read again at 152:22 (<call List.foldl>)\n",
        "  60:9 value <call>: rejected call: a function that writes its parameter goes where the checker does not follow it\n",
        // `later`: `b` was called before it was bound. `a` and `b` call each
        // other, so they are walked as one group: `a` hands `q` to `b`, which
        // writes it, and `q` is read again.
        "  76:9 call a q: rejected later-use: it is read again at 77:21 (<call List.length>)\n",
        // `selfPass`: the lists of the deeper nodes are a demand on `t` too.
        "  95:9 call walk t⟨List⟩: rejected later-use: it is read again at 96:13 (<call Round2.sum>)\n",
        // `capEsc`: the closure that `List.map` runs keeps `k` in the cell it
        // captured, which the frame follows and reads after (kernel §13 item 11).
        "  107:10 List.push k: rejected later-use: it is read again at 108:35 (<call Ref.get>)\n",
        // `capEsc2`: the function that answers the closure lets its parameter escape.
        "  123:10 List.push k: rejected escaped: it escaped before the write\n",
        // `ansTwice`: the two elements are one answer of `f`.
        "  136:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        // Report 111's prototype accepted each of the 14 demands that it made here.
        // The two more are the writes of `later`'s group in its own frames; `joinArgLive` adds two.
        // `nest` adds three refusals at 18:9 since `comp`'s answer is the closure it makes
        // (kernel §6 rule 2, *A function a body answers*): the write of `s` it reaches.
        "total 31: accepted 18 (fresh 3, call 1, param 0, callback-param 14, once 0, entry 0; assumed 0), pending 0, rejected 13\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The faults of a blind test of the prototype (research report 113 §4, §6).
// Code can name a binding of its `let` that is written below it: a later
// local function (a local function is hoisted), or a value that the code
// reads only when it runs. Where the closure was made, that binding had no
// value, and the prototype gave it the value with no claim, which holds no
// cell. So a later run of the closure read a list that nothing counted as
// read, and an edit of that list in place was accepted. Each program below
// traps under `--sanitize-lists` with that prototype.
//
// - `call`: `h` calls `g`, which is bound after it and reads `xs`.
// - `mutual`: `h` and `g` call each other.
// - `argument`: one list at two places of one call, `bumpThen xs h`.
// - `push`: as `call`, with `List.push` and a read of the length.
// - `laterValue`: a local function reads a value that is bound below it.
// - `lambda`: a lambda bound to a local names a later local function.
// - `answer`: a value binding calls a later local function, which answers
//   the list that it captured.
// - `chain`: `h` calls `g`, which calls `k`; both are bound after `h`.
// - `held`, `answered`: a closure goes into a list before the function that
//   it names is bound, in the frame itself and in a local function that
//   answers the list.
//
// Each `…Dead` function is the safe twin: nothing reads the list after the
// edit, and it stays accepted.
test "ownership v3: code that names a later binding holds what it reads" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Early.beni",
        \\import List
        \\import String
        \\
        \\
        \\ints : List Int → String
        \\ints xs = String.join (List.map xs String.fromInt) ","
        \\
        \\
        \\pub call : Int → String
        \\call c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = ints xs
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${h 1}"
        \\
        \\
        \\pub callDead : Int → String
        \\callDead c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = ints xs
        \\    ys = List.set xs 0 9
        \\    ints ys
        \\
        \\
        \\pub mutual : Int → String
        \\mutual c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = if n == 0 then "" else g (n - 1)
        \\    g n = if n == 0 then ints xs else h n
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${h 1}"
        \\
        \\
        \\pub mutualDead : Int → String
        \\mutualDead c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = if n == 0 then "" else g (n - 1)
        \\    g n = if n == 0 then ints xs else h n
        \\    s = h 1
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${s}"
        \\
        \\
        \\bumpThen : List Int, (Int → String) → String
        \\bumpThen l k =
        \\    l2 = List.set l 0 9
        \\    "${ints l2} ${k 1}"
        \\
        \\
        \\pub argument : Int → String
        \\argument c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = ints xs
        \\    bumpThen xs h
        \\
        \\
        \\pub argumentDead : Int → String
        \\argumentDead c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = ints xs
        \\    bumpThen [ c, 2, 3 ] h
        \\
        \\
        \\pub push : Int → String
        \\push c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = List.length xs + n
        \\    ys = List.push xs 9
        \\    "${ints ys} ${String.fromInt (h 1)}"
        \\
        \\
        \\pub pushDead : Int → String
        \\pushDead c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = List.length xs + n
        \\    s = h 1
        \\    ys = List.push xs 9
        \\    "${ints ys} ${String.fromInt s}"
        \\
        \\
        \\pub laterValue : Int → String
        \\laterValue c =
        \\    g n = ints zs
        \\    zs = [ c, 2, 3 ]
        \\    ys = List.set zs 0 9
        \\    "${ints ys} ${g 1}"
        \\
        \\
        \\pub laterValueDead : Int → String
        \\laterValueDead c =
        \\    g n = ints zs
        \\    zs = [ c, 2, 3 ]
        \\    s = g 1
        \\    ys = List.set zs 0 9
        \\    "${ints ys} ${s}"
        \\
        \\
        \\pub lambda : Int → String
        \\lambda c =
        \\    xs = [ c, 2, 3 ]
        \\    h = λn → g n
        \\    g n = ints xs
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${h 1}"
        \\
        \\
        \\pub lambdaDead : Int → String
        \\lambdaDead c =
        \\    xs = [ c, 2, 3 ]
        \\    h = λn → g n
        \\    g n = ints xs
        \\    s = h 1
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${s}"
        \\
        \\
        \\pub answer : Int → String
        \\answer c =
        \\    xs = [ c, 2, 3 ]
        \\    a = g 1
        \\    g n = xs
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${ints a}"
        \\
        \\
        \\pub answerDead : Int → String
        \\answerDead c =
        \\    xs = [ c, 2, 3 ]
        \\    a = g 1
        \\    g n = xs
        \\    s = ints a
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${s}"
        \\
        \\
        \\pub chain : Int → String
        \\chain c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = k n
        \\    k n = ints xs
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${h 1}"
        \\
        \\
        \\pub chainDead : Int → String
        \\chainDead c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    g n = k n
        \\    k n = ints xs
        \\    s = h 1
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${s}"
        \\
        \\
        \\first : List (Int → String) → String
        \\first fs =
        \\    case fs of
        \\        [ q, …_ ] →
        \\            q 1
        \\
        \\        _ →
        \\            ""
        \\
        \\
        \\pub held : Int → String
        \\held c =
        \\    xs = [ c, 2, 3 ]
        \\    h n = g n
        \\    fs = [ h ]
        \\    g n = ints xs
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${first fs}"
        \\
        \\
        \\pub answered : Int → String
        \\answered c =
        \\    xs = [ c, 2, 3 ]
        \\    mk u =
        \\        h n = g n
        \\        fs = [ h ]
        \\        g n = ints xs
        \\        fs
        \\    fs2 = mk 0
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${first fs2}"
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Early.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        // `call` and its twin: `h 1` runs `g`, which reads `xs`.
        "  14:10 List.set xs: rejected later-use: it is read again at 15:19 (<call>)\n",
        "  23:10 List.set xs: accepted fresh\n",
        // `mutual`.
        "  32:10 List.set xs: rejected later-use: it is read again at 33:19 (<call>)\n",
        "  42:10 List.set xs: accepted fresh\n",
        // `argument`: `h` holds `xs` through `g`, so the two operands are one list.
        "  48:10 List.set l: accepted param\n",
        "  57:5 call Early.bumpThen xs: rejected disjoint: another operand of the same operation reaches it\n",
        "  65:5 call Early.bumpThen <literal>: accepted fresh\n",
        // `push`.
        "  73:10 List.push xs: rejected later-use: it is read again at 74:35 (<call>)\n",
        "  83:10 List.push xs: accepted fresh\n",
        // `laterValue`: `g` holds `zs` from where `zs` is bound.
        "  91:10 List.set zs: rejected later-use: it is read again at 92:19 (<call>)\n",
        "  100:10 List.set zs: accepted fresh\n",
        // `lambda`.
        "  109:10 List.set xs: rejected later-use: it is read again at 110:19 (<call>)\n",
        "  119:10 List.set xs: accepted fresh\n",
        // `answer`: `g` is made where `a` names it, and its answer is `xs`.
        "  128:10 List.set xs: rejected later-use: it is read again at 129:19 (<call Early.ints>)\n",
        "  138:10 List.set xs: accepted fresh\n",
        // `chain`.
        "  148:10 List.set xs: rejected later-use: it is read again at 149:19 (<call>)\n",
        "  159:10 List.set xs: accepted fresh\n",
        // `held`, `answered`: the list of closures holds `xs`. Their twins with the
        // functions in written order are refused too: the list loses its closure.
        "  179:10 List.set xs: rejected later-use: it is read again at 180:19 (<call Early.first>)\n",
        "  192:10 List.set xs: rejected later-use: it is read again at 193:19 (<call Early.first>)\n",
        "total 19: accepted 9 (fresh 8, call 0, param 1, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 10\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The first fault of a second blind test of the prototype (research report
// 114 §4.1, §7). In `x ▷ e` lowering numbers the instructions of `x` before
// those of `e`, but JavaScript evaluates `e` first when it is not a name:
// a field of a call, an `if`, a `case`, an item of a tuple, the receiver
// of a method. The write rule compared instruction numbers, so a read in
// `x` looked earlier than a write in `e`, and the write was accepted. Now
// the times of the walk order the reads and the writes, and the walk goes
// in the order of the emitted JavaScript.
//
// - `field`, `ifCallee`, `caseCallee`, `tupleCallee`, `receiver`: the
//   callee or the receiver writes `q`, and the operand reads it after.
//   Each `…Dead` twin reads another list, and is accepted.
// - `fieldBefore`, `receiverBefore`: the callee or the receiver reads `q`,
//   and the operand writes it after. Safe, and accepted.
// - `rows`: a `For` reads its list where the page renders, after each
//   hole, so a hole that writes the list runs first. `rowsDead` is the twin,
//   whose `For` reads a literal; it is refused too, since a lowering may
//   evaluate the hole itself where it renders, from the lists the hole reads
//   (`dom`'s inputs, #2505): the markup holds `q`, and the render reads it
//   after the push (research report 120).
test "ownership v3: the walk reads and writes in the order of the program" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Order.beni",
        \\import Html exposing (Html)
        \\import List
        \\import Maybe
        \\import Ssr
        \\import String
        \\
        \\
        \\show : List Int → String
        \\show l = String.join (List.map l String.fromInt) ","
        \\
        \\
        \\mk : List Int → { f : String → String }
        \\mk w = { f = λs → s ++ "/" ++ show w }
        \\
        \\
        \\mkf : List Int → (String → String)
        \\mkf w = λs → s ++ "/" ++ show w
        \\
        \\
        \\mkT : List Int → (String → String) × Int
        \\mkT w = ( λs → s ++ "/" ++ show w, 1 )
        \\
        \\
        \\pub field : Int → String
        \\field n =
        \\    q = [ n, 2 ]
        \\    show q ▷ (mk (List.push q 9)).f
        \\
        \\
        \\pub fieldDead : Int → String
        \\fieldDead n =
        \\    q = [ n, 2 ]
        \\    show [ 4 ] ▷ (mk (List.push q 9)).f
        \\
        \\
        \\pub fieldBefore : Int → String
        \\fieldBefore n =
        \\    q = [ n, 2 ]
        \\    show (List.push q 9) ▷ (mk2 (show q)).f
        \\
        \\
        \\mk2 : String → { f : String → String }
        \\mk2 s = { f = λt → s ++ "/" ++ t }
        \\
        \\
        \\pub ifCallee : Int → String
        \\ifCallee n =
        \\    q = [ n, 2 ]
        \\    show q ▷ (if n == 0 then mkf (List.push q 9) else mkf [])
        \\
        \\
        \\pub ifCalleeDead : Int → String
        \\ifCalleeDead n =
        \\    q = [ n, 2 ]
        \\    show [ 4 ] ▷ (if n == 0 then mkf (List.push q 9) else mkf [])
        \\
        \\
        \\pub caseCallee : Int → String
        \\caseCallee n =
        \\    q = [ n, 2 ]
        \\    show q
        \\        ▷ (case n of
        \\            0 →
        \\                mkf (List.push q 9)
        \\
        \\            _ →
        \\                mkf []
        \\          )
        \\
        \\
        \\pub caseCalleeDead : Int → String
        \\caseCalleeDead n =
        \\    q = [ n, 2 ]
        \\    show [ 4 ]
        \\        ▷ (case n of
        \\            0 →
        \\                mkf (List.push q 9)
        \\
        \\            _ →
        \\                mkf []
        \\          )
        \\
        \\
        \\pub tupleCallee : Int → String
        \\tupleCallee n =
        \\    q = [ n, 2 ]
        \\    show q ▷ (mkT (List.push q 9)).0
        \\
        \\
        \\pub tupleCalleeDead : Int → String
        \\tupleCalleeDead n =
        \\    q = [ n, 2 ]
        \\    show [ 4 ] ▷ (mkT (List.push q 9)).0
        \\
        \\
        \\pub receiver : Int → String
        \\receiver n =
        \\    q = [ n, 2 ]
        \\    show ([ List.length q ] ▷ (List.push q 9).append)
        \\
        \\
        \\pub receiverDead : Int → String
        \\receiverDead n =
        \\    q = [ n, 2 ]
        \\    show ([ List.length [ 4 ] ] ▷ (List.push q 9).append)
        \\
        \\
        \\pub receiverBefore : Int → String
        \\receiverBefore n =
        \\    q = [ n, 2 ]
        \\    show (List.push q 9 ▷ [ List.length q ].append)
        \\
        \\
        \\pub rows : Int → String
        \\rows n =
        \\    q = [ n, 2 ]
        \\    Ssr.render (<div><ul><For each={q}>{λi → <li>{String.fromInt i}</li>}</For></ul>{show (List.push q 9)}</div>)
        \\
        \\
        \\pub rowsDead : Int → String
        \\rowsDead n =
        \\    q = [ n, 2 ]
        \\    Ssr.render (<div><ul><For each={[ 4 ]}>{λi → <li>{String.fromInt i}</li>}</For></ul>{show (List.push q 9)}</div>)
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Order.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  27:19 List.push q: rejected later-use: it is read again at 27:5 (<call Order.show>)\n",
        "  33:23 List.push q: accepted fresh\n",
        "  39:11 List.push q: accepted fresh\n",
        "  49:35 List.push q: rejected later-use: it is read again at 49:5 (<call Order.show>)\n",
        "  55:39 List.push q: accepted fresh\n",
        "  64:22 List.push q: rejected later-use: it is read again at 61:5 (<call Order.show>)\n",
        "  77:22 List.push q: accepted fresh\n",
        "  87:20 List.push q: rejected later-use: it is read again at 87:5 (<call Order.show>)\n",
        "  93:24 List.push q: accepted fresh\n",
        "  99:32 List.push q: rejected later-use: it is read again at 99:13 (<call List.length>)\n",
        "  99:46 List.append <call List.push>: accepted call\n",
        "  105:36 List.push q: accepted fresh\n",
        "  105:50 List.append <call List.push>: accepted call\n",
        "  111:11 List.push q: accepted fresh\n",
        "  111:44 List.append <literal>: accepted fresh\n",
        "  117:92 List.push q: rejected later-use: it is read again at 117:17 (<expression>)\n",
        "  123:96 List.push q: rejected later-use: it is read again at 123:5 (<call Ssr.render>)\n",
        "total 17: accepted 10 (fresh 8, call 2, param 0, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 7\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The second fault of report 114 (§4.2, §7). The deep level of a recursive
// type is one summary location. One argument of a constructor can put a
// list at two places of it: its own entry level and its own deep level both
// fold into the deep level of the constructor's value. The test for one
// cell at two places ran only between two arguments, so `f` was called
// with `q` twice in that location, wrote one place and read the other.
//
// - `direct`: the value is built at the call.
// - `built`: a callee builds it. `repeated`: a recursive callee puts its
//   parameter in each node.
// - `wrapped`: a callee puts the value one level down.
// - `tree`: the same through a list of children.
//
// Each `…Apart` twin has two lists, and is accepted. A twin with one list
// at two places that writes one and does not read the other is refused:
// the callee's contract does not say which cells of the location it reads.
test "ownership v3: one list twice in a deep level makes the location shared" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Deep.beni",
        \\import List
        \\import String
        \\
        \\
        \\type Lst
        \\    = Cons (List Int) Lst
        \\    | Nil
        \\
        \\
        \\type Tree
        \\    = Tree (List Int) (List Tree)
        \\
        \\
        \\show : List Int → String
        \\show l = String.join (List.map l String.fromInt) ","
        \\
        \\
        \\f : Lst → String
        \\f t =
        \\    case t of
        \\        Cons _ (Cons a (Cons b _)) →
        \\            w = List.set a 0 9
        \\            show w ++ "/" ++ show b
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\pub direct : Int → String
        \\direct n =
        \\    q = [ n, 2 ]
        \\    f (Cons [ 0 ] (Cons q (Cons q Nil)))
        \\
        \\
        \\pub directApart : Int → String
        \\directApart n =
        \\    q = [ n, 2 ]
        \\    f (Cons [ 0 ] (Cons q (Cons [ 5 ] Nil)))
        \\
        \\
        \\lit : List Int → Lst
        \\lit q = Cons [ 0 ] (Cons q (Cons q Nil))
        \\
        \\
        \\pub built : Int → String
        \\built n = f (lit [ n, 2 ])
        \\
        \\
        \\rep : Int, List Int → Lst
        \\rep k x = if k == 0 then Nil else Cons x (rep (k - 1) x)
        \\
        \\
        \\pub repeated : Int → String
        \\repeated n = f (rep 3 [ n, 2 ])
        \\
        \\
        \\wrap : Lst → Lst
        \\wrap t = Cons [ 0 ] t
        \\
        \\
        \\pub wrapped : Int → String
        \\wrapped n =
        \\    q = [ n, 2 ]
        \\    f (wrap (Cons q (Cons q Nil)))
        \\
        \\
        \\pub wrappedApart : Int → String
        \\wrappedApart n =
        \\    q = [ n, 2 ]
        \\    f (wrap (Cons q (Cons [ 5 ] Nil)))
        \\
        \\
        \\g : Tree → String
        \\g t =
        \\    case t of
        \\        Tree _ [ Tree a [ Tree b _ ] ] →
        \\            w = List.set a 0 9
        \\            show w ++ "/" ++ show b
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\pub tree : Int → String
        \\tree n =
        \\    q = [ n, 2 ]
        \\    g (Tree [ 0 ] [ Tree q [ Tree q [] ] ])
        \\
        \\
        \\pub treeApart : Int → String
        \\treeApart n =
        \\    q = [ n, 2 ]
        \\    g (Tree [ 0 ] [ Tree q [ Tree [ 5 ] [] ] ])
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Deep.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  22:17 List.set a: accepted param\n",
        "  32:5 call Deep.f <constructor …>#Cons.0: rejected element: one cell can be at two positions of it\n",
        "  38:5 call Deep.f <constructor …>#Cons.0: accepted fresh\n",
        "  46:11 call Deep.f <call Deep.lit>#Cons.0: rejected element: one cell can be at two positions of it\n",
        "  54:14 call Deep.f <call Deep.rep>#Cons.0: rejected element: one cell can be at two positions of it\n",
        "  64:5 call Deep.f <call Deep.wrap>#Cons.0: rejected element: one cell can be at two positions of it\n",
        "  70:5 call Deep.f <call Deep.wrap>#Cons.0: accepted call\n",
        "  77:17 List.set a: accepted param\n",
        "  87:5 call Deep.g <constructor …>#Tree.0: rejected element: one cell can be at two positions of it\n",
        "  93:5 call Deep.g <constructor …>#Tree.0: accepted fresh\n",
        "total 10: accepted 5 (fresh 2, call 1, param 2, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 5\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// One list at two places of a value keeps its claim (research report 114
// §8). The location of such a list was `shared`, which refuses each write,
// also when nothing reads the other place. Two facts say it now:
//
// - `also`: a callee answers a list that it made at two locations
//   (`make`, and `further` one call away). The caller gives both
//   locations one atom, so a write of one and a read of the other overlap.
// - `twice`: a summary location holds one list at two places (`[ q, q ]`,
//   `makeDeep`). It keeps what it holds, and a part of it is all of it.
//
// Each `…Dead` twin writes one place and does not read the other, and is
// accepted. `deepCallee` hands such a value to a callee that writes one
// place of the location: it is refused, because the callee's contract does
// not say which cells of the location it reads.
test "ownership v3: one list at two places keeps its claim" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Two.beni",
        \\import List
        \\import Maybe
        \\import String
        \\
        \\
        \\type Lst
        \\    = Cons (List Int) Lst
        \\    | Nil
        \\
        \\
        \\show : List Int → String
        \\show l = String.join (List.map l String.fromInt) ","
        \\
        \\
        \\make : Int → List Int × List Int
        \\make n =
        \\    q = [ n, 2 ]
        \\    ( q, q )
        \\
        \\
        \\pub pair : Int → String
        \\pair n =
        \\    r = make n
        \\    w = List.set r.0 0 9
        \\    show w ++ "/" ++ show r.1
        \\
        \\
        \\pub pairDead : Int → String
        \\pairDead n =
        \\    r = make n
        \\    w = List.set r.0 0 9
        \\    show w
        \\
        \\
        \\further : Int → List Int × List Int
        \\further n = make n
        \\
        \\
        \\pub pairFurther : Int → String
        \\pairFurther n =
        \\    r = further n
        \\    w = List.set r.1 0 9
        \\    show w ++ "/" ++ show r.0
        \\
        \\
        \\pub pairFurtherDead : Int → String
        \\pairFurtherDead n =
        \\    r = further n
        \\    w = List.set r.1 0 9
        \\    show w
        \\
        \\
        \\pub elems : Int → String
        \\elems n =
        \\    q = [ n, 2 ]
        \\    case [ q, q ] of
        \\        [ a, b ] →
        \\            w = List.set a 0 9
        \\            show w ++ "/" ++ show b
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\pub elemsDead : Int → String
        \\elemsDead n =
        \\    q = [ n, 2 ]
        \\    case [ q, q ] of
        \\        [ a, _ ] →
        \\            w = List.set a 0 9
        \\            show w
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\makeDeep : Int → Lst
        \\makeDeep n =
        \\    q = [ n, 2 ]
        \\    Cons [ 0 ] (Cons q (Cons q Nil))
        \\
        \\
        \\pub deep : Int → String
        \\deep n =
        \\    case makeDeep n of
        \\        Cons _ (Cons a (Cons b _)) →
        \\            w = List.set a 0 9
        \\            show w ++ "/" ++ show b
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\pub deepDead : Int → String
        \\deepDead n =
        \\    case makeDeep n of
        \\        Cons _ (Cons a (Cons _ _)) →
        \\            w = List.set a 0 9
        \\            show w
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\touch : Lst → String
        \\touch t =
        \\    case t of
        \\        Cons _ (Cons a _) →
        \\            show (List.set a 0 9)
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\pub deepCallee : Int → String
        \\deepCallee n = touch (makeDeep n)
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Two.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  24:9 List.set r.0: rejected later-use: it is read again at 25:22 (<call Two.show>)\n",
        "  31:9 List.set r.0: accepted call\n",
        "  42:9 List.set r.1: rejected later-use: it is read again at 43:22 (<call Two.show>)\n",
        "  49:9 List.set r.1: accepted call\n",
        "  58:17 List.set a: rejected later-use: it is read again at 59:30 (<call Two.show>)\n",
        "  70:17 List.set a: accepted fresh\n",
        "  87:17 List.set a: rejected later-use: it is read again at 88:30 (<call Two.show>)\n",
        "  98:17 List.set a: accepted call\n",
        "  109:19 List.set a: accepted param\n",
        "  116:16 call Two.touch <call Two.makeDeep>#Cons.0: rejected element: one cell can be at two positions of it\n",
        "total 10: accepted 5 (fresh 1, call 3, param 1, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 5\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The faults that the review of the fixes of report 114 found (§9).
//
// - `levels`: `mk3` answers a value whose deep level holds one list
//   twice (`twice`). A part of it goes to `h`, which writes its own top
//   level and reads its deep level. Both are that one location of the
//   caller, so the two operands are one list. `levelsApart` is the twin.
// - `helper`: a hole that calls a function of the top level is a helper:
//   the platform calls it where it renders, after the other holes. So it
//   reads `q` after the push of the next hole. `helperDead` and
//   `helperAfter` are the twins, and `attribute` is no helper; the three
//   are refused now, since a lowering may evaluate any hole where it
//   renders, from the lists the hole reads (`dom`'s inputs, #2505), so
//   the markup holds `q`, which the hole that pushes reads (research
//   report 120).
// - `Page.view`: the browser platform keeps the values of a page's holes
//   in the markup's value, and reads them where it renders, after the
//   frame. So `q` is read again at the frame's end, and the push after
//   the markup is refused.
test "ownership v3: the faults of the review of report 114 are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Review.beni",
        \\import Html exposing (Html)
        \\import List
        \\import Ssr
        \\import String
        \\
        \\
        \\type Lst
        \\    = Cons (List Int) Lst
        \\    | Nil
        \\
        \\
        \\show : List Int → String
        \\show l = String.join (List.map l String.fromInt) ","
        \\
        \\
        \\h : Lst → String
        \\h t =
        \\    case t of
        \\        Cons a (Cons b _) →
        \\            show (List.push a 1) ++ "/" ++ show b
        \\
        \\        _ →
        \\            "-"
        \\
        \\
        \\mk3 : Int → Lst
        \\mk3 n =
        \\    q = [ n, 2 ]
        \\    Cons [ 0 ] (Cons q (Cons q Nil))
        \\
        \\
        \\mkApart : Int → Lst
        \\mkApart n =
        \\    q = [ n, 2 ]
        \\    Cons [ 0 ] (Cons q (Cons [ 5 ] Nil))
        \\
        \\
        \\pub levels : Int → String
        \\levels n =
        \\    case mk3 n of
        \\        Cons _ r →
        \\            h r
        \\
        \\        Nil →
        \\            "-"
        \\
        \\
        \\pub levelsApart : Int → String
        \\levelsApart n =
        \\    case mkApart n of
        \\        Cons _ r →
        \\            h r
        \\
        \\        Nil →
        \\            "-"
        \\
        \\
        \\item : List Int → Html msg
        \\item l = <span>{show l}</span>
        \\
        \\
        \\pub helper : Int → String
        \\helper n =
        \\    q = [ n, 2 ]
        \\    Ssr.render (<div>{item q}{show (List.push q 9)}</div>)
        \\
        \\
        \\pub helperDead : Int → String
        \\helperDead n =
        \\    q = [ n, 2 ]
        \\    Ssr.render (<div>{item [ 4 ]}{show (List.push q 9)}</div>)
        \\
        \\
        \\pub helperAfter : Int → String
        \\helperAfter n =
        \\    q = [ n, 2 ]
        \\    Ssr.render (<div>{show (List.push q 9)}{item [ 4 ]}</div>)
        \\
        \\
        \\pub attribute : Int → String
        \\attribute n =
        \\    q = [ n, 2 ]
        \\    Ssr.render (<div title={show q}>{show (List.push q 9)}</div>)
    );
    {
        const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Review.beni" }, .{ .raw_diagnostics = true });
        try testing.expectEqual(@as(u8, 0), r.exit_code);
        for ([_][]const u8{
            "  20:19 List.push a: accepted param\n",
            "  42:13 call Review.h r#Cons.0: rejected disjoint: another operand of the same operation reaches it\n",
            "  52:13 call Review.h r#Cons.0: accepted call\n",
            "  65:37 List.push q: rejected later-use: it is read again at 65:17 (<expression>)\n",
            "  71:41 List.push q: rejected later-use: it is read again at 71:5 (<call Ssr.render>)\n",
            "  77:29 List.push q: rejected later-use: it is read again at 77:5 (<call Ssr.render>)\n",
            "  83:44 List.push q: rejected later-use: it is read again at 83:5 (<call Ssr.render>)\n",
            "total 7: accepted 2 (fresh 0, call 1, param 1, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 5\n",
        }) |line| {
            if (std.mem.indexOf(u8, r.stdout, line) == null) {
                std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
                return error.TestExpectedLine;
            }
        }
    }
    try w.write("Page.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\import List
        \\import String
        \\
        \\
        \\type Msg
        \\    = Next
        \\
        \\
        \\type alias Model =
        \\    step : Int
        \\    items : List Int
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model = { model | step = model.step + 1 }
        \\
        \\
        \\show : List Int → String
        \\show l = String.join (List.map l String.fromInt) ","
        \\
        \\
        \\pub view : Model → Html Msg
        \\view model =
        \\    q = [ model.step, List.length model.items ]
        \\    v = <ul><For each={q}>{λi → <li>{String.fromInt i}</li>}</For></ul>
        \\    w = List.push q 9
        \\    <div>{v}<p>{show w}</p></div>
        \\
        \\
        \\main : Browser.Program
        \\main = Browser.program { init = λ⊤ → { step = 0, items = [] }, update = update, view = view }
    );
    {
        const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=browser", "Page.beni" }, .{ .raw_diagnostics = true });
        try testing.expectEqual(@as(u8, 0), r.exit_code);
        for ([_][]const u8{
            // `q` reads a list of the model, so the root makes it again on each
            // render and keeps none (kernel §6.14): the refusal is the markup's.
            "  28:9 List.push q: rejected later-use: it is read again at 29:5 (<expression>)\n",
            // `update` writes the model's `step` in place, which the entry accepts (research report 142).
            "total 3: accepted 2 (fresh 0, call 0, param 1, callback-param 0, once 0, entry 1; assumed 0), pending 0, rejected 1\n",
        }) |line| {
            if (std.mem.indexOf(u8, r.stdout, line) == null) {
                std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
                return error.TestExpectedLine;
            }
        }
    }
}

// The faults that the review of the fix of report 113 found (§6). A value
// that the walk cannot follow was read as holding nothing, or as holding its
// cells with a claim and no word that one cell is at two of its locations.
//
// - `aliasFunction`: a record alias's constructor as a function value. The
//   walk had no row for it and gave no function, so the answer of `List.map`
//   held nothing. `aliasFunctionDead` is the safe twin.
// - `aliasTwice`: a record alias's constructor applied to one list two
//   times. Its value was every cell at every location (`smear`), which says
//   nothing of one cell at two places. `aliasTwiceApart` is the safe twin.
// - `tryTwice`: the same through `?`, whose success was a `smear` of the
//   scrutinee. `tryApart` is the safe twin.
test "ownership v3: a value that the walk cannot follow holds its cells" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Unfollowed.beni",
        \\import List
        \\import String
        \\
        \\
        \\ints : List Int → String
        \\ints xs = String.join (List.map xs String.fromInt) ","
        \\
        \\
        \\type alias R =
        \\    zs : List Int
        \\
        \\
        \\type alias P =
        \\    a : List Int
        \\    b : List Int
        \\
        \\
        \\bump : P → P
        \\bump p = { a = List.push p.a 1, b = List.push p.b 2 }
        \\
        \\
        \\pub aliasFunction : Int → String
        \\aliasFunction c =
        \\    xs = [ c, 2, 3 ]
        \\    bs = List.map [ xs ] R
        \\    ys = List.set xs 0 9
        \\    "${ints ys} ${ints (List.concatMap bs .zs)}"
        \\
        \\
        \\pub aliasFunctionDead : Int → String
        \\aliasFunctionDead c =
        \\    xs = [ c, 2, 3 ]
        \\    bs = List.map [ xs ] R
        \\    ys = List.set xs 0 9
        \\    ints ys
        \\
        \\
        \\pub aliasTwice : Int → String
        \\aliasTwice c =
        \\    xs = [ c, 2, 3 ]
        \\    q = bump (P xs xs)
        \\    "${ints q.a} ${ints q.b}"
        \\
        \\
        \\pub aliasTwiceApart : Int → String
        \\aliasTwiceApart c =
        \\    xs = [ c, 2, 3 ]
        \\    q = bump (P xs [ 4 ])
        \\    "${ints q.a} ${ints q.b}"
        \\
        \\
        \\twiceThrough : List Int → Result String String
        \\twiceThrough xs =
        \\    r = Ok { a = xs, b = xs }
        \\    p = r?
        \\    q = bump p
        \\    Ok "${ints q.a} ${ints q.b}"
        \\
        \\
        \\pub tryTwice : Int → String
        \\tryTwice c = Result.withDefault (twiceThrough [ c, 2, 3 ]) ""
        \\
        \\
        \\apartThrough : List Int → Result String String
        \\apartThrough xs =
        \\    r = Ok { a = xs, b = [ 5 ] }
        \\    p = r?
        \\    q = bump p
        \\    Ok "${ints q.a} ${ints q.b}"
        \\
        \\
        \\pub tryApart : Int → String
        \\tryApart c = Result.withDefault (apartThrough [ c, 2, 3 ]) ""
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Unfollowed.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        // `aliasFunction` and its twin: the elements of `bs` hold `xs`.
        "  26:10 List.set xs: rejected later-use: it is read again at 27:25 (<call List.concatMap>)\n",
        "  34:10 List.set xs: accepted fresh\n",
        // `aliasTwice` and its twin.
        "  41:9 call Unfollowed.bump <constructor …>.a: rejected disjoint: another operand of the same operation reaches it\n",
        "  41:9 call Unfollowed.bump <constructor …>.b: rejected disjoint: another operand of the same operation reaches it\n",
        "  48:9 call Unfollowed.bump <constructor …>.a: accepted fresh\n",
        "  48:9 call Unfollowed.bump <constructor …>.b: accepted fresh\n",
        // `tryTwice` and its twin.
        "  56:9 call Unfollowed.bump p.a: rejected disjoint: another operand of the same operation reaches it\n",
        "  56:9 call Unfollowed.bump p.b: rejected disjoint: another operand of the same operation reaches it\n",
        "  68:9 call Unfollowed.bump p.a: accepted param\n",
        "  68:9 call Unfollowed.bump p.b: accepted fresh\n",
        "total 14: accepted 9 (fresh 6, call 0, param 3, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 5\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The faults that a search by hand found after the convergence test of
// research report 112 (§6.3). The test's family has flat lists only, and no
// result in it has two parts. These are about the match between two readings
// of one type, and about a claim of a contract that the callee cannot know.
//
// - `wider`: `idp : a → a` goes to a parameter of the type `List (List Int)
//   → List (List Int)`. Its one location, the type variable, stands for the
//   outer list and for each inner list. The prototype matched the two types
//   in one direction: the inner lists of the answer had no holder.
//   `widerDead` is the safe twin, and it stays accepted.
// - `below`: the holder's type is the wider one (`a → a`), and the function
//   (`List b → List b`) has a variable one level down. The part of the
//   argument that the variable stands for is each list below that place.
//
// A contract says that two sources of a result are two cells: two locations
// are apart, and one summary location holds each cell once. The caller
// trusted that. It rests on what only the caller knows:
//
// - `answerAndArgument`, `answerTwice`: the function that the callee was
//   handed. It answers its parameter, so the two parts are one list.
// - `nestedAnswer`: the same, one function deeper. The handed function
//   answers the answer of a function that it captured.
// - `argumentTwice`: the arguments. No function value: the callee only
//   rearranges what it takes, and the argument has one list at two places.
// - `oneLocation`, `answerOfTwo`: the same two for one summary location:
//   the elements of the result are two parts of one argument, or two parts
//   of one answer of a function that answers one list two times.
// - `oneAnswerTwoArguments`: both. The elements are two answers of one
//   function, which is handed one list as two arguments. `oneAnswerApart`
//   is the safe twin, and it stays accepted.
// - `oneOfSeveral`: the argument with one list at two places is one of
//   several values (an `if`). A review of the pull request found that the
//   check of the arguments did not look into such a value.
//   `oneOfSeveralApart` is the safe twin, and it stays accepted.
//
// The prototype that passed the first gate accepted each of these demands.
test "ownership v3: the faults that a search by hand found are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Hand.beni",
        \\import List
        \\
        \\
        \\idp : a → a
        \\idp v =
        \\    v
        \\
        \\
        \\run2 : (List (List Int) → List (List Int)), List (List Int) → List (List Int)
        \\run2 f v =
        \\    f v
        \\
        \\
        \\pub wider : Int → Int
        \\wider c =
        \\    inner = [ c ]
        \\    qq = [ inner ]
        \\    r = run2 idp qq
        \\    w = List.update r 0 λm → List.push m 9
        \\    List.length w + List.length inner
        \\
        \\
        \\pub widerDead : Int → Int
        \\widerDead c =
        \\    inner = [ c ]
        \\    qq = [ inner ]
        \\    r = run2 idp qq
        \\    w = List.update r 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\app : (a → a), a → a
        \\app f v =
        \\    f v
        \\
        \\
        \\keepL : List b → List b
        \\keepL ys =
        \\    List.take ys 99
        \\
        \\
        \\pub below : Int → Int
        \\below c =
        \\    inner = [ c ]
        \\    r = app keepL [ [ inner ] ]
        \\    w =
        \\        case r of
        \\            [ [ m, …_ ], …_ ] →
        \\                List.push m 9
        \\
        \\            _ →
        \\                []
        \\    List.length w + List.length inner
        \\
        \\
        \\withBoth : (List Int → List Int), List Int → List Int × List Int
        \\withBoth f xs =
        \\    ( f xs, xs )
        \\
        \\
        \\pub answerAndArgument : Int → Int
        \\answerAndArgument c =
        \\    r = withBoth (λl → l) [ c ]
        \\    v = [ r.0, r.1 ]
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\twoCalls : (List Int → List Int), List Int → List Int × List Int
        \\twoCalls f xs =
        \\    a = f xs
        \\    b = f xs
        \\    ( a, b )
        \\
        \\
        \\pub answerTwice : Int → Int
        \\answerTwice c =
        \\    r = twoCalls (λl → l) [ c ]
        \\    v = [ r.0, r.1 ]
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\mkv : (x → a), x → a
        \\mkv build q =
        \\    build q
        \\
        \\
        \\pub nestedAnswer : Int → Int
        \\nestedAnswer c =
        \\    g = λl → l
        \\    r = mkv (λq → ( q, g q )) [ c ]
        \\    v = [ r.0, r.1 ]
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\keep2 : List Int × List Int → List Int × List Int
        \\keep2 p =
        \\    ( p.0, p.1 )
        \\
        \\
        \\pub argumentTwice : Int → Int
        \\argumentTwice c =
        \\    q = [ c ]
        \\    r = keep2 ( q, q )
        \\    v = [ r.0, r.1 ]
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\pack : List Int × List Int → List (List Int)
        \\pack p =
        \\    [ p.0, p.1 ]
        \\
        \\
        \\pub oneLocation : Int → Int
        \\oneLocation c =
        \\    q = [ c ]
        \\    v = pack ( q, q )
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\gather : (List Int → List Int × List Int), List Int → List (List Int)
        \\gather f x =
        \\    r = f x
        \\    [ r.0, r.1 ]
        \\
        \\
        \\pub answerOfTwo : Int → Int
        \\answerOfTwo c =
        \\    v = gather (λl → ( l, l )) [ c ]
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\each : (List Int → List Int), List Int, List Int → List (List Int)
        \\each f x y =
        \\    [ f x, f y ]
        \\
        \\
        \\pub oneAnswerTwoArguments : Int → Int
        \\oneAnswerTwoArguments c =
        \\    q = [ c ]
        \\    v = each (λl → l) q q
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\pub oneAnswerApart : Int → Int
        \\oneAnswerApart c =
        \\    v = each (λl → l) [ c ] [ c ]
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\parts : (List Int → List Int), List Int × List Int → List (List Int)
        \\parts f p =
        \\    [ f p.0, f p.1 ]
        \\
        \\
        \\pub oneOfSeveral : Int → Int
        \\oneOfSeveral c =
        \\    q = [ c ]
        \\    x = if c ≥ 0 then ( q, q ) else ( [ 1 ], [ 2 ] )
        \\    v = parts (λl → l) x
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
        \\
        \\pub oneOfSeveralApart : Int → Int
        \\oneOfSeveralApart c =
        \\    x = if c ≥ 0 then ( [ c ], [ c ] ) else ( [ 1 ], [ 2 ] )
        \\    v = parts (λl → l) x
        \\    w = List.update v 0 λm → List.push m 9
        \\    List.length w
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Hand.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  19:9 call List.update r: accepted call\n",
        "  19:9 call List.update r[*]: rejected later-use: it is read again at 20:21 (<call List.length>)\n",
        "  28:9 call List.update r[*]: accepted call\n",
        "  49:17 List.push m: rejected later-use: it is read again at 53:21 (<call List.length>)\n",
        "  65:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  80:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  94:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  108:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  121:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  134:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  147:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  154:9 call List.update v[*]: accepted call\n",
        "  168:9 call List.update v[*]: rejected element: one cell can be at two positions of it\n",
        "  176:9 call List.update v[*]: accepted call\n",
        "total 37: accepted 27 (fresh 4, call 11, param 0, callback-param 12, once 0, entry 0; assumed 0), pending 0, rejected 10\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The accepted twins of the same fixtures stay accepted: the rules that
// refuse the 19 programs do not refuse the programs beside them, where each
// write is safe.
test "ownership v3 (the step 0 prototype): the accepted twins of the refused fixtures stay accepted" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const twins = [_][]const u8{
        "SanitiserPairCycleFoldApart", "SanitiserPairCycleLoopApart", "SanitiserPairCycleParamApart", "SanitiserPairCrossEdgeFoldApart",
        "SanitiserFoldHandsLabel",     "SanitiserFoldAlternatives",   "SanitiserRecordCallback",      "SanitiserPrependFront",
        "SanitiserFoldAnswerFed",      "SanitiserFoldAccumulator",
    };
    // `SanitiserCellCapture` left this list with research report 142: its
    // `Ref.update` and `Ref.modify` functions update the cell's record, which
    // is written in place now, and a cell's contents are never `own` (#2518).
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(a, &.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node" });
    for (twins) |name| try argv.append(a, try std.fmt.allocPrint(a, "tests/corpus/run/{s}.beni", .{name}));
    const r = try w.runWith(argv.items, .{ .raw_diagnostics = true, .cwd = .inherit });
    if (r.exit_code != 0) std.debug.print("{s}\n", .{r.stderr});
    try testing.expectEqual(@as(u8, 0), r.exit_code);
}

// The two faults that the generator of research report 111 found.
//
// `sameList` (seed 144 of the second family): `callBoth` hands `q` to a
// function that could write it, so the result has a new name for the cells
// of `q`. `ident` does not write, so `q` stays in use; a later write of `q`
// must see the result as a holder (report 111 §3.10).
//
// `twice` (the first family's first run): a list at two positions of a
// literal gives a location with no claim. The location still holds the
// list, so a write of the list while the literal is read is refused
// (report 111 §3.5).
test "ownership v3 (the step 0 prototype): the two faults that the generator found are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Gen.beni",
        \\import List
        \\
        \\
        \\ident : List Int → List Int
        \\ident xs = xs
        \\
        \\
        \\callBoth : (List Int → List Int), (List Int → List Int), List Int → List Int × List Int
        \\callBoth f g xs =
        \\    a = f xs
        \\    ( a, g a )
        \\
        \\
        \\pub sameList : List Int, List Int → Int
        \\sameList p q =
        \\    v0 = { a = q, b = p }
        \\    v1 = (callBoth ident ident q).1
        \\    v2 = { v0 | a = List.push v0.a 1 }
        \\    List.length v1 + List.length v2.a
        \\
        \\
        \\pub twice : List Int → Int
        \\twice q =
        \\    v0 = [ q, q ]
        \\    v3 = [ …q, 8 ]
        \\    List.length v3 + List.length v0
        \\
        \\
        \\pub twiceLive : List Int → Int
        \\twiceLive q =
        \\    v0 = [ q, q ]
        \\    v3 = [ …q, 8 ]
        \\    List.length v3 + List.foldl v0 0 λl n → n + List.length l
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Gen.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  18:21 List.push v0.a: rejected later-use: it is read again at 19:5 (<call List.length>)\n",
        // `twice`: `List.length v0` reads `v0`'s own array, not the list `q` it holds twice, so the push
        // is safe (`List.length` is `borrowed shallow`); `twiceLive` reads `q` through `v0` after it.
        "  25:12 construction q: accepted param\n",
        "  32:12 construction q: rejected later-use: it is read again at 33:22 (<call List.foldl>)\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The three classes of research report 115, each a state of the holder model
// that meant "unknown" and read as "empty" (report 116 §2), closed by the
// kernel of `docs/design/ownership-v3-kernel.md`:
//
// - `twoOf`, `withG`, `both`: a cell a callee made had no name (`fresh` was a
//   flag), so one answer at two places was two cells, a cell handed to a
//   function and answered was apart from the list, and a cell that escaped
//   into a `Ref` escaped nowhere. Now a fresh cell is named by its allocation
//   site (kernel §4.2): `twoOf`'s and `withG`'s writes are refused where the
//   other place is read, and `both`'s cell is escaped at the call. The safe
//   twins of the first two are accepted; `bothDead` stays refused, because an
//   escaped cell is never written (§5, test 3).
// - `eq` with no annotation: `==` dispatches to it, and the method was read
//   by its name as "only reads". Now a method call is a call of the code the
//   dispatch table names (kernel §6.11): `eq`'s write of its operand is a
//   demand at `==`, refused where `q` is read again, accepted where not.
// - `List.sortWith`'s comparator: the worded row handed it `shared`, which
//   escaped nothing. Now a function parameter the words do not describe is
//   handed every cell of every parameter, not `free` (kernel §6.10): the
//   elements escape, and the later writes are refused.
test "ownership v3: the faults of the third blind test are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Third.beni",
        \\import List
        \\import Ref
        \\
        \\
        \\type Bag
        \\    = Bag (List Int)
        \\
        \\
        \\eq a b =
        \\    case a of
        \\        Bag xs →
        \\            List.length (List.set xs 0 9) == 0
        \\
        \\
        \\twoOf : (⊤ → a) → a × a
        \\twoOf g =
        \\    x = g ⊤
        \\    ( x, x )
        \\
        \\
        \\withG : (List Int → a) → a × List Int
        \\withG g =
        \\    x = [ 1 ]
        \\    ( g x, x )
        \\
        \\
        \\both : (List Int → ⊤) → List Int
        \\both h =
        \\    x = [ 1 ]
        \\    h x
        \\    x
        \\
        \\
        \\pub twoOfLive : Int → Int
        \\twoOfLive n =
        \\    p = twoOf λ_ → [ n ]
        \\    w = List.set p.0 0 9
        \\    List.sum w + List.sum p.1
        \\
        \\
        \\pub twoOfDead : Int → Int
        \\twoOfDead n =
        \\    p = twoOf λ_ → [ n ]
        \\    w = List.set p.0 0 9
        \\    List.sum w
        \\
        \\
        \\pub withGLive : Int → Int
        \\withGLive n =
        \\    p = withG λl → l
        \\    w = List.set p.0 0 n
        \\    List.sum w + List.sum p.1
        \\
        \\
        \\pub withGDead : Int → Int
        \\withGDead n =
        \\    p = withG λl → l
        \\    w = List.set p.0 0 n
        \\    List.sum w
        \\
        \\
        \\pub bothLive : Int → Int
        \\bothLive n =
        \\    cell = Ref.make [ 0 ]
        \\    y = both λl → Ref.set cell l
        \\    w = List.set y 0 n
        \\    List.sum w + List.sum (Ref.get cell)
        \\
        \\
        \\pub bothDead : Int → Int
        \\bothDead n =
        \\    cell = Ref.make [ 0 ]
        \\    y = both λl → Ref.set cell l
        \\    w = List.set y 0 n
        \\    List.sum w
        \\
        \\
        \\pub eqLive : Int → Int
        \\eqLive n =
        \\    q = [ n ]
        \\    t = Bag q == Bag []
        \\    if t then 1 else List.sum q
        \\
        \\
        \\pub eqDead : Int → Int
        \\eqDead n =
        \\    q = [ n ]
        \\    t = Bag q == Bag []
        \\    if t then 1 else 2
        \\
        \\
        \\pub sortKeep : Int → Int
        \\sortKeep n =
        \\    cell = Ref.make [ 0 ]
        \\    xss = [ [ n ], [ 2 ] ]
        \\    s = List.sortWith xss λa _ →
        \\        Ref.set cell a
        \\        EQ
        \\    w = List.update xss 0 λm → List.set m 0 9
        \\    List.length s + List.length w + List.sum (Ref.get cell)
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Third.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  37:9 List.set p.0: rejected later-use: it is read again at 38:18 (<call List.sum>)\n",
        "  44:9 List.set p.0: accepted call\n",
        "  51:9 List.set p.0: rejected later-use: it is read again at 52:18 (<call List.sum>)\n",
        "  58:9 List.set p.0: accepted call\n",
        "  66:9 List.set y: rejected escaped: it escaped before the write\n",
        "  74:9 List.set y: rejected escaped: it escaped before the write\n",
        "  81:15 call Third.eq <constructor …>#Bag.0: rejected later-use: it is read again at 82:22 (<call List.sum>)\n",
        "  88:15 call Third.eq <constructor …>#Bag.0: accepted fresh\n",
        "  99:9 call List.update xss[*]: rejected escaped: it escaped before the write\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// The two traps the adversarial review of the kernel proved (research report
// 117 §7), and the fact each needed:
//
// - `twiceRead`: `a` is read out of a list the frame made and put at two
//   places of `ys`. The atom of `a` is "the elements of `r`", read through
//   `r` both times, and `r` holds each cell once; so the two reads were taken
//   for two cells. An atom now records the part it was read through, and two
//   reads of one part are one cell (kernel §4.4, `viaApart`).
// - `answerKept`: `keep` hands `x` to `g`, keeps `g`'s answer in a cell, and
//   writes `x`. The answer of a function parameter can hold what the function
//   was handed, so its escape is an escape of `x` (kernel §5, test 3); and the
//   caller judges its writes after every escape of the call (§6.2). Both the
//   callee's write and the caller's were refused. Since kernel §13 a cell's
//   contents are no escape: `keep`'s store is a renewal of its parameter's
//   cell, which its caller reads after the call, as it reads an answer. So the
//   frame reads what it left in the cell where it answers (`readCells`), and
//   `keep`'s write of `x` is refused there, after the store, by test 4. The
//   caller reads the cell's renewed contents as the new name of `x` that
//   `keep` wrote (§5.1), as it reads an answer of a written parameter: the
//   callee's refusal is the one that a store before a write needs.
test "ownership v3: the faults that the review of the kernel proved are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Fourth.beni",
        \\import List
        \\import Ref exposing (Ref)
        \\
        \\
        \\all : List (List Int) → Int
        \\all xss = List.sum (List.map xss List.sum)
        \\
        \\
        \\keep : Ref (List Int), (List Int → List Int), List Int → List Int
        \\keep cell g x =
        \\    y = g x
        \\    Ref.set cell y
        \\    List.set x 0 9
        \\
        \\
        \\pub twiceRead : Int → Int
        \\twiceRead n =
        \\    r = [ [ n ] ]
        \\    ys =
        \\        case r of
        \\            [ a ] →
        \\                [ a, a ]
        \\
        \\            _ →
        \\                []
        \\    w = List.update ys 0 λm → List.set m 0 9
        \\    all w
        \\
        \\
        \\pub answerKept : Int → Int
        \\answerKept n =
        \\    cell = Ref.make [ 0 ]
        \\    w = keep cell (λl → l) [ n, 2 ]
        \\    List.sum w + List.sum (Ref.get cell)
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Fourth.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  13:5 List.set x: rejected later-use: it is read again at 13:5 (<expression>)\n",
        "  26:9 call List.update ys[*]: rejected element: one cell can be at two positions of it\n",
        "  33:9 call Fourth.keep <literal>: accepted fresh\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// A list literal typed by a callee's type variable (an argument list of
// `Js.call`, the fields of `Js.object`) has no element location. The walk
// put its elements nowhere, so a list handed to JavaScript inside one did
// not escape, and an object that held it did not hold it: `handed` and
// `held` wrote it in place while JavaScript could read it. It is `unknown`
// over its elements now (kernel §3.2, §6.4). `bound` names the literal
// first, which gave it a list type, and was refused before.
test "ownership v3: a list literal with no element location holds its elements" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json",
        \\{ "platform": true, "name": "probe" }
    );
    try w.write("Probe.beni",
        \\import Js
        \\import List
        \\
        \\
        \\pub handed : Js.Value, List Int → List Int
        \\handed store xs =
        \\    _ = Js.call store "push" [ Js.from xs ]
        \\    List.set xs 0 9
        \\
        \\
        \\pub held : List Int → Js.Value
        \\held xs =
        \\    o = Js.object [ ( "v", Js.from xs ) ]
        \\    _ = List.set xs 0 9
        \\    o
        \\
        \\
        \\pub bound : Js.Value, List Int → List Int
        \\bound store xs =
        \\    args = [ Js.from xs ]
        \\    _ = Js.call store "push" args
        \\    List.set xs 0 9
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=.", "Probe.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  8:5 List.set xs: rejected escaped: it escaped before the write\n",
        "  14:9 List.set xs: rejected later-use: it is read again at 15:5 (o)\n",
        "  22:5 List.set xs: rejected escaped: it escaped before the write\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// `Js.lt` and its kin ran no code by their rows (`unused a, unused a`), but
// JavaScript's `<` runs an object operand's `valueOf`, which can keep it.
// So a list handed to a comparison and then written in place could be read
// by what kept it. The operands carry no word now, and escape (kernel
// §6.10). `same` coerces nothing and keeps its row: `identical` is accepted.
test "ownership v3: a JavaScript comparison can keep its operands" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json",
        \\{ "platform": true, "name": "probe" }
    );
    try w.write("Probe.beni",
        \\import Js
        \\import List
        \\
        \\
        \\pub compared : Js.Value, List Int → List Int
        \\compared n xs =
        \\    _ = Js.lt (Js.from xs) n
        \\    List.set xs 0 9
        \\
        \\
        \\pub identical : Js.Value, List Int → List Int
        \\identical n xs =
        \\    _ = Js.same (Js.from xs) n
        \\    List.set xs 0 9
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=.", "Probe.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        "  8:5 List.set xs: rejected escaped: it escaped before the write\n",
        "  14:5 List.set xs: accepted param\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// Research report 118, the fourth blind test (reader A): six programs that v3
// accepted and that then read a list after an in-place write, each with a
// twin that is safe at run time. Every live program is refused. Of the twins,
// `derived-method.dead` is accepted: the derived `eq` of a tuple calls the
// writing `Tm.eq` on its parts, and the call is a demand on each operand
// (kernel §6.11), which nothing reads later. The other twins are the same
// programs with the reader removed from a place the checker does not see
// into, and stay refused (research report 120 §3): a `Ref`'s reads (the
// kernel judges cells at a later stage, §0), a model location that no
// function reads (`entry-fresh-twice`), and the number of clicks
// (`entry-message.dead` is the live program with one click fewer).
test "ownership v3: the faults of the fourth blind test, reader A, are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const dir = "bench/ownership-sweeps/blind4a-faults/";
    const Case = struct { name: []const u8, platform: []const u8, files: []const []const u8 = &.{"Main.beni"}, accepted: bool, why: []const u8 = "" };
    const page = "tests/platforms/page";
    const cases = [_]Case{
        .{ .name = "derived-method.live", .platform = "node", .files = &.{ "Main.beni", "Tm.beni" }, .accepted = false, .why = "later-use" },
        .{ .name = "derived-method.dead", .platform = "node", .files = &.{ "Main.beni", "Tm.beni" }, .accepted = true },
        .{ .name = "entry-escaped-fresh.live", .platform = page, .accepted = false, .why = "entry" },
        .{ .name = "entry-escaped-fresh.dead", .platform = page, .accepted = false, .why = "entry" },
        .{ .name = "entry-escaped-param.live", .platform = page, .accepted = false, .why = "entry" },
        .{ .name = "entry-escaped-param.dead", .platform = page, .accepted = false, .why = "entry" },
        .{ .name = "entry-fresh-twice.live", .platform = page, .accepted = false, .why = "entry" },
        .{ .name = "entry-fresh-twice.dead", .platform = page, .accepted = false, .why = "entry" },
        .{ .name = "entry-message.live", .platform = page, .accepted = false, .why = "msg" },
        .{ .name = "entry-message.dead", .platform = page, .accepted = false, .why = "msg" },
        .{ .name = "fold-escaped-answer.live", .platform = "node", .accepted = false, .why = "supply" },
        .{ .name = "fold-escaped-answer.dead", .platform = "node", .accepted = false, .why = "supply" },
    };
    for (cases) |c| {
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(a, &.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache" });
        try argv.append(a, try std.fmt.allocPrint(a, "--platform={s}", .{c.platform}));
        try argv.append(a, try std.fmt.allocPrint(a, "--root=" ++ dir ++ "{s}", .{c.name}));
        for (c.files) |file| try argv.append(a, try std.fmt.allocPrint(a, dir ++ "{s}/{s}", .{ c.name, file }));
        const r = try w.runWith(argv.items, .{ .raw_diagnostics = true, .cwd = .inherit });
        const ok = if (c.accepted) r.exit_code == 0 else r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, c.why) != null;
        if (!ok) {
            std.debug.print("{s}: wanted {s} ({s}); exit {d}:\n{s}\n", .{ c.name, if (c.accepted) "accepted" else "refused", c.why, r.exit_code, r.stderr });
            return error.TestUnexpectedVerdict;
        }
    }
}

// The siblings of report 118's faults that the sibling audit of research
// report 120 found, each a negative fact that a rule read without deriving:
//
// - `foldHandsOn`: a fold callback hands a cell it made to a function that
//   keeps it, and answers it (kernel §6.8: the cell is in a supply);
// - `nominal`: `==` on a type of the program whose part's type declares a
//   writing `eq` (the derived row's body, through `Edges.termsEdges`);
// - `sortNominal`: the same derived `compare` handed as evidence.
test "ownership v3: the siblings of the fourth blind test are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Tm.beni",
        \\import List
        \\
        \\
        \\pub type T
        \\    = T (List Int)
        \\
        \\
        \\pub eq : T, T → Bool
        \\eq x y =
        \\    case ( x, y ) of
        \\        ( T a, T b ) →
        \\            List.length (List.push a 0) == List.length b
        \\
        \\
        \\pub compare : T, T → Order
        \\compare x y =
        \\    case ( x, y ) of
        \\        ( T a, T b ) →
        \\            Basics.compare (List.length (List.push a 0)) (List.length b)
        \\
    );
    try w.write("Sib.beni",
        \\import List
        \\import Tm exposing (T)
        \\
        \\
        \\type W
        \\    = W T Int
        \\
        \\
        \\pub foldHandsOn : (List Int → ⊤), Int → Int
        \\foldHandsOn g n =
        \\    out = List.foldl [ 1, 2 ] [ n ] λx acc →
        \\        _ = List.push acc x
        \\        k = [ x ]
        \\        g k
        \\        k
        \\    List.sum out
        \\
        \\
        \\pub nominal : Int → Int
        \\nominal n =
        \\    xs = [ n ]
        \\    b = W (T xs) 1 == W (T [ 5 ]) 1
        \\    if b then List.sum xs else 0
        \\
        \\
        \\pub sortNominal : Int → Int
        \\sortNominal n =
        \\    xs = [ n ]
        \\    s = List.sort [ W (T xs) 1, W (T [ 5 ]) 1 ]
        \\    List.length s + List.sum xs
        \\
    );
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "--root=.", "." }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    for ([_][]const u8{
        " value <call List.foldl>: rejected supply: the function answers a cell that it made and let go, and the callee hands it back\n",
        " call <derived method> <constructor …>: rejected later-use: it is read again at ",
        " value <call List.sort>: rejected call: a function that writes its parameter is handed as evidence\n",
    }) |line| {
        if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("missing line: {s}in:\n{s}\n", .{ line, r.stdout });
            return error.TestExpectedLine;
        }
    }
}

// Research report 119, the fourth blind test (reader B): two compiles that
// never ended. A chain of writes, each on the version the last one answered,
// cost time that doubled with each write; each entry of a version's run is
// now visited once (`Frame.markAtom`, `groundOf`, `atomSrcs`). A type whose
// halves repeat at each level has a location for each of its 2³² paths; past
// `Loc.max_layout_entries` the module is refused with a loud limit (kernel §8).
// `EvidenceDagBuildDepth32` is that type, with `==` on it.
test "ownership v3: a chain of writes and a type of repeated halves finish" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const quick: i64 = 10_000;
    const chain = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "bench/ownership-sweeps/blind4b-faults/version-chain.hang/Main.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = quick });
    try testing.expectEqual(@as(u8, 0), chain.exit_code);
    try testing.expect(std.mem.indexOf(u8, chain.stdout, "List.push v39: accepted call") != null);
    const dag = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "bench/ownership-sweeps/blind4b-faults/dag-type.hang/Main.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = quick });
    try testing.expectEqual(@as(u8, 0), dag.exit_code);
    try testing.expect(std.mem.indexOf(u8, dag.stdout, "a type has more than 4096 locations") != null);
    const corpus = try w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "tests/corpus/run/EvidenceDagBuildDepth32.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = quick });
    try testing.expectEqual(@as(u8, 1), corpus.exit_code);
    try testing.expect(std.mem.indexOf(u8, corpus.stderr, "a type has more than 4096 locations") != null);
}

// The siblings of report 118's entry faults that the sibling audit of research
// report 120 found, and two issues of the markup audit (report 117 §9.6). Each
// is accepted by the old entry rule and traps under `--sanitize-lists`:
//
// - `Message`: `update` answers a list of its message into the model and
//   later pushes onto it; the message holds a top-level list (kernel §6.13:
//   the message is never `own`, so neither is a location answered from it);
// - `Handed`: `view` hands a model list to a function it captured, which
//   keeps it in a `Ref` (a hand-on is a holder, `handsOn`);
// - `Cached`: markup stored in the model holds a model list (#2506: the
//   location of the markup is another place of the answer that holds it);
// - `Inputs`: markup holds the lists its holes read, not only the holes'
//   values: the `dom` lowering evaluates the hole where it renders (#2505).
test "ownership v3: the entry's siblings and markup's inputs are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const page = "--platform=tests/platforms/page";
    const Case = struct { name: []const u8, platform: []const u8, text: []const u8, line: []const u8 };
    const cases = [_]Case{
        .{ .name = "Message", .platform = page, .line = "entry Main.update model.items: rejected", .text =
        \\import List
        \\import Page exposing (Node)
        \\
        \\
        \\type Msg
        \\    = Load (List Int)
        \\    | Add Int
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\
        \\
        \\base : List Int
        \\base = [ 5 ]
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Load l →
        \\            { model | items = l }
        \\
        \\        Add n →
        \\            { model | items = List.push model.items n }
        \\
        \\
        \\view : Model → Node Msg
        \\view model =
        \\    Page.element "main" []
        \\        [ Page.element "button" [ Page.attribute "id" "load", Page.onClick (Load base) ] [ Page.text (String.fromInt (List.length base)) ]
        \\        , Page.element "button" [ Page.attribute "id" "add", Page.onClick (Add 7) ] [ Page.text (String.fromInt (List.length model.items)) ]
        \\        ]
        \\
        \\
        \\main : Page.Program
        \\main = Page.sandbox { init = λ⊤ → { items = [ 1 ] }, update = update, view = view }
        },
        .{ .name = "Handed", .platform = page, .line = "entry Main.update model.items: rejected", .text =
        \\import List
        \\import Page exposing (Node)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\
        \\
        \\cell : Ref (List Int)
        \\cell = Ref.make []
        \\
        \\
        \\update : Int, Model → Model
        \\update n model = { model | items = List.push model.items n }
        \\
        \\
        \\mk : (List Int → ⊤) → Page.Program
        \\mk g =
        \\    Page.sandbox
        \\        { init = λ⊤ → { items = [ 1 ] }
        \\        , update = update
        \\        , view =
        \\            λmodel →
        \\                t = String.fromInt (List.length (Ref.get cell))
        \\                g model.items
        \\                Page.element "button" [ Page.attribute "id" "add", Page.onClick 7 ] [ Page.text t ]
        \\        }
        \\
        \\
        \\main : Page.Program
        \\main = mk λl → Ref.set cell l
        },
        .{ .name = "Cached", .platform = "--platform=browser-inline", .line = "entry Main.update model.items: rejected", .text =
        \\import Html exposing (Html)
        \\import List
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Add
        \\    | Snap
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\    cached : Html Msg
        \\    n : Int
        \\
        \\
        \\shown : List Int → Html Msg
        \\shown xs = <p id="c">{List.sum xs}</p>
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Add →
        \\            { model | items = List.push model.items model.n, n = model.n + 1 }
        \\
        \\        Snap →
        \\            { model | cached = shown model.items }
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <button id="add" onClick={Add}>add</button>
        \\        <button id="snap" onClick={Snap}>snap</button>
        \\        {model.cached}
        \\        <p id="n">{List.sum model.items}</p>
        \\    </main>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → { items = [ 1, 2 ], cached = <p>none</p>, n = 3 }, update = update, view = view }
        },
        // `xs` reads a list of the model, so the root makes it again on each
        // render and keeps none (kernel §6.14): the refusal is the hole's.
        .{ .name = "Inputs", .platform = "--platform=browser-inline", .line = "List.push xs: rejected later-use", .text =
        \\import Html exposing (Html)
        \\import List
        \\import Tea
        \\
        \\
        \\helper : { n : Int, items : List Int } → Html Int
        \\helper model =
        \\    xs = List.repeat (model.n + List.length model.items) 1
        \\    m = <p id="a">{List.sum xs}</p>
        \\    ys = List.push xs 9
        \\    <div><button id="add" onClick={1}>add</button>{m}<p id="b">{List.length ys}</p></div>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → { n = 3, items = [] }, update = λd model → { model | n = model.n + d }, view = helper }
        },
    };
    for (cases) |c| {
        const file = try std.fmt.allocPrint(a, "{s}/Main.beni", .{c.name});
        try w.write(file, c.text);
        const main = try std.fs.path.join(a, &.{ try w.projectPath(), file });
        const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", c.platform, main }, .{ .raw_diagnostics = true, .cwd = .inherit });
        if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, c.line) == null) {
            std.debug.print("{s}: missing line {s}; exit {d}:\n{s}{s}\n", .{ c.name, c.line, r.exit_code, r.stdout, r.stderr });
            return error.TestExpectedLine;
        }
    }
}

// The two faults that the adversarial review of research report 120 proved
// (§5), each accepted and a trap under `--sanitize-lists` before:
//
// - `Burst`: a handler closure in a markup hole captures the model and is
//   called after `update` ran (three clicks in one task). Every value at an
//   item that no row names as an attribute is kept by the runtime past the
//   render, so it escapes (kernel §6.12).
// - `Listen`: `Hosted.tap` builds `Js.array [ … ]`, a literal whose place
//   is a type variable with no element step, so the subscription body's
//   captures were dropped. A literal whose place names no part for its
//   items is `unknown` over them (kernel §3.2, §6.4).
test "ownership v3: the faults of the review of report 120 are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const Case = struct { name: []const u8, platform: []const u8, text: []const u8, line: []const u8 };
    const cases = [_]Case{
        // On `browser`'s `dom` lowering, which keeps a handler's closure from
        // the render that made it. `browser-inline` reads such a handler where
        // the event fires (`Lowering.reads_handler_at_event`, `boundary.md`
        // §9.4.8), so there v3 accepts this program: the fault is the `dom`
        // lowering's, and the case stays on `browser` until #966 retires it.
        .{ .name = "Burst", .platform = "--platform=browser", .line = "entry Main.update model: rejected", .text =
        \\import Browser
        \\import Html exposing (Html)
        \\import List
        \\
        \\
        \\type Msg
        \\    = Push
        \\    | Nop
        \\
        \\
        \\update : Msg, List Int → List Int
        \\update msg items =
        \\    case msg of
        \\        Push →
        \\            List.push items 1
        \\
        \\        Nop →
        \\            items
        \\
        \\
        \\view : List Int → Html Msg
        \\view items =
        \\    <main>
        \\        <button id="b" onClick={λ_ → if List.length items < 3 then Push else Nop}>b</button>
        \\        <p id="out">{String.fromInt (List.length items)}</p>
        \\    </main>
        \\
        \\
        \\main : Browser.Program
        \\main = Browser.program { init = λ⊤ → [ 5 ], update = update, view = view }
        },
        // On `browser-inline` since #966's C4: `body`'s `send` is typed
        // `(Int → ⊤)`, where it named `browser`'s `Browser.Send` (plan §5, Q3).
        .{ .name = "Listen", .platform = "--platform=browser-inline", .line = "entry Main.update model.items: rejected", .text =
        \\import Cmd exposing (Cmd)
        \\import Html exposing (Html)
        \\import List
        \\import Sub exposing (Sub)
        \\import Tea
        \\import Time
        \\
        \\
        \\type Msg
        \\    = Push
        \\    | Seen Int
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\    seen : Int
        \\
        \\
        \\update : Msg, Model → Model × Cmd Msg
        \\update msg m =
        \\    case msg of
        \\        Push →
        \\            ( { m | items = List.push m.items 1 }, Cmd.none )
        \\
        \\        Seen n →
        \\            ( { m | seen = n }, Cmd.none )
        \\
        \\
        \\subscriptions : Model → Sub Msg
        \\subscriptions m =
        \\    Sub.listen "k" (λsend → body send m.items) Seen
        \\
        \\
        \\body : (Int → ⊤), List Int → ⊤
        \\body send xs =
        \\    Time.sleep (Time.millis 10)
        \\    send (List.length xs)
        \\
        \\
        \\view : Model → Html Msg
        \\view m =
        \\    <main>
        \\        <p id="out">{String.fromInt m.seen}</p>
        \\        <button id="push" onClick={Push}>push</button>
        \\    </main>
        \\
        \\
        \\main : Tea.Program
        \\main =
        \\    Tea.element
        \\        { init = λ⊤ → ( { items = [ 5 ], seen = 0 }, Cmd.none )
        \\        , update = update
        \\        , view = view
        \\        , subscriptions = subscriptions
        \\        }
        },
    };
    for (cases) |c| {
        const file = try std.fmt.allocPrint(a, "{s}/Main.beni", .{c.name});
        try w.write(file, c.text);
        const main = try std.fs.path.join(a, &.{ try w.projectPath(), file });
        const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", c.platform, main }, .{ .raw_diagnostics = true, .cwd = .inherit });
        if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, c.line) == null) {
            std.debug.print("{s}: missing line {s}; exit {d}:\n{s}{s}\n", .{ c.name, c.line, r.exit_code, r.stdout, r.stderr });
            return error.TestExpectedLine;
        }
    }
}

// A walk that gave up accepts nothing (kernel §3.3), a send included. A send
// asks nothing of the sender, so a send refused for a cause of its own walk
// (here `unknown`: the message holds a top-level list) is accepted on the
// entry rule. Where the walk then gives up (a lambda nested past the frame
// depth), that line was accepted all the same, beside the limit; the module
// authorised no write, but the line said the send was judged. The same where
// the sends' own lambda is walked well and another part of the declaration
// gives up (`Model.beni`): each line of a walk that gave up is refused, and
// only the limit is an error. Its
// safe twin, the same program with no deep lambda, keeps the accepted line.
test "ownership v3: a walk that gave up accepts no send" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var deep: std.ArrayList(u8) = .empty;
    try deep.appendSlice(a, "0");
    const head =
        \\import Cmd exposing (Cmd)
        \\import Html exposing (Html)
        \\import Sub
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Both (List Int)
        \\    | Count Int
        \\
        \\
        \\update : Msg, Int → Int × Cmd Msg
        \\update msg model =
        \\    case msg of
        \\        Both xs →
        \\            ( model + List.length xs, Cmd.none )
        \\
        \\        Count n →
        \\            ( model + n, Cmd.none )
        \\
        \\
        \\top : List Int
        \\top = [ 3, 4 ]
        \\
        \\
        \\main : Tea.Program
        \\main =
        \\    Tea.element
        \\        { init =
        \\            λ⊤ →
        \\                ( 0
    ;
    const mid =
        \\
        \\                , Cmd.perform λsend →
        \\                    send (Both top)
        \\                    send (Count
    ;
    const tail =
        \\)
        \\                )
        \\        , update = update
        \\        , view = λmodel → <p>{String.fromInt model}</p>
        \\        , subscriptions = λ_ → Sub.none
        \\        }
        \\
    ;
    try w.write("Twin.beni", try std.mem.concat(a, u8, &.{ head, mid, " 0", tail }));
    // 210 lambdas, each in the last: past the 200 frames that `solveCodes`
    // walks before the walk gives up (`child.depth > 200`).
    for (0..210) |_| {
        const inner = try a.dupe(u8, deep.items);
        deep.clearRetainingCapacity();
        try deep.print(a, "(λ⊤ → {s}) ⊤", .{inner});
    }
    try w.write("Deep.beni", try std.mem.concat(a, u8, &.{ head, mid, " (", deep.items, ")", tail }));
    try w.write("Model.beni", try std.mem.concat(a, u8, &.{ head, " + (", deep.items, ")", mid, " 0", tail }));
    for ([_]struct { file: []const u8, lines: []const []const u8 }{
        .{ .file = "Twin.beni", .lines = &.{"  33:21 send <constructor …>: accepted entry\n"} },
        .{ .file = "Deep.beni", .lines = &.{
            "  33:21 send <constructor …>: rejected limit: the walk of this declaration gave up\n",
            "  34:21 send <constructor …>: rejected limit: the walk of this declaration gave up\n",
            "  limit main: the walk gave up\n",
        } },
        .{ .file = "Model.beni", .lines = &.{
            "  33:21 send <constructor …>: rejected limit: the walk of this declaration gave up\n",
            "  34:21 send <constructor …>: rejected limit: the walk of this declaration gave up\n",
            "  limit main: the walk gave up\n",
        } },
    }) |c| {
        const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=browser-tea", c.file }, .{ .raw_diagnostics = true });
        try testing.expectEqual(@as(u8, 0), r.exit_code);
        for (c.lines) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
            std.debug.print("{s}: missing line {s}in:\n{s}\n", .{ c.file, line, r.stdout });
            return error.TestExpectedLine;
        };
    }
    // Enforced, the module's limit is its one error: a line refused because
    // the walk gave up is no write of a list, and has no `List.copy` fix.
    const r = try w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=browser-tea", "Model.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expect(std.mem.indexOf(u8, r.stderr, "limit main: the walk gave up") != null);
    try testing.expect(std.mem.indexOf(u8, r.stderr, "List.copy") == null);
}

// Research reports 121 and 122, the fifth blind test (readers C and D): ten
// programs that v3 accepted and that then read a list after an in-place
// write, each with a safe twin. Every live program is refused, and every twin
// is accepted:
//
// - `entry-unknown-view`, `entry-unknown-settle`, `view-no-code`,
//   `settle-no-code`: a function of the entry's record is one of two
//   functions (`if … then a else b`). Each value it can be is applied as a
//   function of the record (kernel §6.13); one with no known code is the
//   default, and then no model location is `own`.
// - `entry-tuple-pair`, `pair-model`: the model is a tuple and `update`
//   answers `model × Cmd msg`. Where an answer has the model is read off the
//   entry's declared type (`Mod.entryShape`), not guessed from locations.
// - `hole-closure`: a closure made in a hole holds what it captured, and the
//   markup holds the closure (kernel §6.12).
// - `row-parameter`, `for-row-message`, `for-row-keeps`: the runtime calls a
//   `For` row with each item of `each`; the row is applied to them as at a
//   call site, so what it keeps of its item escapes (kernel §6.12).
/// One case of the fifth blind test's faults: `check` with v3 of one
/// program of `bench/ownership-sweeps/`. Each test below judges one program
/// and its twin: v3 checks the platform's modules in every process (it has
/// no cache), so each run costs seconds, and twenty in one test came close
/// to its 120-second guard under load (#2603).
const FifthBlindCase = struct { name: []const u8, platform: []const u8, accepted: bool, why: []const u8 = "" };

fn fifthBlindCases(cases: []const FifthBlindCase) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    for (cases) |c| {
        const r = try w.runWith(&.{
            "check",
            "--ownership=v3",
            "--ownership-everywhere",
            "--no-cache",
            try std.fmt.allocPrint(a, "--platform={s}", .{c.platform}),
            try std.fmt.allocPrint(a, "--root=bench/ownership-sweeps/{s}", .{c.name}),
            try std.fmt.allocPrint(a, "bench/ownership-sweeps/{s}/Main.beni", .{c.name}),
        }, .{ .raw_diagnostics = true, .cwd = .inherit });
        const ok = if (c.accepted) r.exit_code == 0 else r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, c.why) != null;
        if (!ok) {
            std.debug.print("{s}: wanted {s} ({s}); exit {d}:\n{s}\n", .{ c.name, if (c.accepted) "accepted" else "refused", c.why, r.exit_code, r.stderr });
            return error.TestUnexpectedVerdict;
        }
    }
}

test "ownership v3: the faults of the fifth blind test are refused: blind5c-faults/entry-tuple-pair" {
    try fifthBlindCases(&.{
        .{ .name = "blind5c-faults/entry-tuple-pair.live", .platform = "platforms/browser-tea", .accepted = false, .why = "entry Main.update model.0" },
        .{ .name = "blind5c-faults/entry-tuple-pair.dead", .platform = "platforms/browser-tea", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5c-faults/entry-unknown-settle" {
    try fifthBlindCases(&.{
        .{ .name = "blind5c-faults/entry-unknown-settle.live", .platform = "platforms/browser", .accepted = false, .why = "entry Main.update model.items" },
        .{ .name = "blind5c-faults/entry-unknown-settle.dead", .platform = "platforms/browser", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5c-faults/entry-unknown-view" {
    try fifthBlindCases(&.{
        .{ .name = "blind5c-faults/entry-unknown-view.live", .platform = "platforms/browser", .accepted = false, .why = "entry Main.update model.items" },
        .{ .name = "blind5c-faults/entry-unknown-view.dead", .platform = "platforms/browser", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5c-faults/hole-closure" {
    try fifthBlindCases(&.{
        .{ .name = "blind5c-faults/hole-closure.live", .platform = "platforms/browser", .accepted = false, .why = "later-use" },
        .{ .name = "blind5c-faults/hole-closure.dead", .platform = "platforms/browser", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5c-faults/row-parameter" {
    try fifthBlindCases(&.{
        .{ .name = "blind5c-faults/row-parameter.live", .platform = "platforms/browser", .accepted = false, .why = "entry Main.update model.rows[*]" },
        .{ .name = "blind5c-faults/row-parameter.dead", .platform = "platforms/browser", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5d-faults/for-row-keeps" {
    try fifthBlindCases(&.{
        .{ .name = "blind5d-faults/for-row-keeps.live", .platform = "node", .accepted = false, .why = "escaped" },
        .{ .name = "blind5d-faults/for-row-keeps.dead", .platform = "node", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5d-faults/for-row-message" {
    try fifthBlindCases(&.{
        .{ .name = "blind5d-faults/for-row-message.live", .platform = "platforms/browser", .accepted = false, .why = "entry Main.update model.rows[*]" },
        .{ .name = "blind5d-faults/for-row-message.dead", .platform = "platforms/browser", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5d-faults/pair-model" {
    try fifthBlindCases(&.{
        .{ .name = "blind5d-faults/pair-model.live", .platform = "platforms/browser-tea", .accepted = false, .why = "entry Main.update model.0" },
        .{ .name = "blind5d-faults/pair-model.dead", .platform = "platforms/browser-tea", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5d-faults/settle-no-code" {
    try fifthBlindCases(&.{
        .{ .name = "blind5d-faults/settle-no-code.live", .platform = "platforms/browser", .accepted = false, .why = "entry Main.update model.items" },
        .{ .name = "blind5d-faults/settle-no-code.dead", .platform = "platforms/browser", .accepted = true },
    });
}

test "ownership v3: the faults of the fifth blind test are refused: blind5d-faults/view-no-code" {
    try fifthBlindCases(&.{
        .{ .name = "blind5d-faults/view-no-code.live", .platform = "platforms/browser", .accepted = false, .why = "entry Main.update model.items" },
        .{ .name = "blind5d-faults/view-no-code.dead", .platform = "platforms/browser", .accepted = true },
    });
}

// The siblings of the fifth blind test's faults that the audit of research
// report 123 found. Each is accepted before and is refused now:
//
// - `ShowBody`: a `Show`'s body keeps the value in `when` in an event's
//   message; the runtime calls the body with it (kernel §6.12).
// - `ForKey`: a `For`'s key function keeps its item in a `Ref`; the runtime
//   calls the key function with each item.
// - `TopField`: `view` is a field of a top-level record, a value with no
//   known code: the default, so no model location is `own` (kernel §6.13).
// - `Children`: a component's children are a value that its code is handed
//   whole, markup that holds what its holes read: the component keeps them
//   in a message here, and `update` keeps that in the model.
test "ownership v3: the siblings of the fifth blind test are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const Case = struct { name: []const u8, text: []const u8, line: []const u8, card: bool = false };
    const cases = [_]Case{
        .{ .name = "ShowBody", .line = "entry Main.update model.pick#Just.0: rejected", .text =
        \\import Browser
        \\import Html exposing (Html)
        \\import List
        \\
        \\
        \\type Msg
        \\    = Add
        \\    | Report (List Int)
        \\
        \\
        \\type alias Model =
        \\    pick : Maybe (List Int)
        \\    seen : Int
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Add →
        \\            { model | pick = Maybe.map model.pick λl → List.push l 9 }
        \\
        \\        Report l →
        \\            { model | seen = List.length l }
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <Show when={model.pick} keyed={λl → List.length l}>
        \\            {λl →
        \\                <div class="outer" onClick={Report l}>
        \\                    <button class="add" onClick={Add}>add</button>
        \\                </div>
        \\            }
        \\        </Show>
        \\        <p id="seen">{model.seen}</p>
        \\    </main>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program
        \\        { init = λ⊤ → { pick = Just (List.copy [ 1, 2 ]), seen = 0 }
        \\        , update = update
        \\        , view = view
        \\        }
        },
        .{ .name = "ForKey", .line = "entry Main.update model.rows[*]: rejected", .text =
        \\import Browser
        \\import Html exposing (Html)
        \\import List
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Msg
        \\    = Add
        \\
        \\
        \\type alias Model =
        \\    rows : List (List Int)
        \\    cell : Ref (List Int)
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Add →
        \\            { model | rows = List.update model.rows 0 λr → List.push r 9 }
        \\
        \\
        \\key : Ref (List Int), List Int → Int
        \\key cell r =
        \\    Ref.set cell r
        \\    List.length r
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <p id="kept">{List.length (Ref.get model.cell)}</p>
        \\        <button class="add" onClick={Add}>add</button>
        \\        <For each={model.rows} keyed={key model.cell _}>{λr → <p>{List.length r}</p>}</For>
        \\    </main>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program
        \\        { init = λ⊤ → { rows = [ List.copy [ 1, 2 ] ], cell = Ref.make [] }
        \\        , update = update
        \\        , view = view
        \\        }
        },
        .{ .name = "TopField", .line = "entry Main.update model.items: rejected", .text =
        \\import Browser
        \\import Html exposing (Html)
        \\import List
        \\
        \\
        \\type Msg
        \\    = Add
        \\    | Snap (List Int)
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\    saved : List Int
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Add →
        \\            { model | items = List.push model.items 3 }
        \\
        \\        Snap xs →
        \\            { model | saved = xs }
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <button id="add" onClick={Add}>add</button>
        \\        <p>{List.length model.saved}</p>
        \\    </main>
        \\
        \\
        \\views : { main : Model → Html Msg }
        \\views =
        \\    { main = view }
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program
        \\        { init = λ⊤ → { items = List.copy [ 1, 2 ], saved = [] }
        \\        , update = update
        \\        , view = views.main
        \\        }
        },
        .{ .name = "Children", .card = true, .line = "entry Main.update model.items: rejected", .text =
        \\import Browser
        \\import Card
        \\import Html exposing (Html)
        \\import List
        \\
        \\
        \\type Msg
        \\    = Add
        \\    | Keep (Html Msg)
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\    saved : Maybe (Html Msg)
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Add →
        \\            { model | items = List.push model.items 3 }
        \\
        \\        Keep h →
        \\            { model | saved = Just h }
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <button id="add" onClick={Add}>add</button>
        \\        <Card.wrap keep={Keep}><p>{List.length model.items}</p></Card.wrap>
        \\        {Maybe.withDefault model.saved (<p>none</p>)}
        \\    </main>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program
        \\        { init = λ⊤ → { items = List.copy [ 1, 2 ], saved = Nothing }
        \\        , update = update
        \\        , view = view
        \\        }
        },
    };
    for (cases) |c| {
        const file = try std.fmt.allocPrint(a, "{s}/Main.beni", .{c.name});
        try w.write(file, c.text);
        const main = try std.fs.path.join(a, &.{ try w.projectPath(), file });
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(a, &.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=browser", main });
        if (c.card) {
            const card = try std.fmt.allocPrint(a, "{s}/Card.beni", .{c.name});
            try w.write(card,
                \\import Html exposing (Html)
                \\
                \\
                \\pub wrap : { children : Html msg, keep : Html msg → msg } → Html msg
                \\wrap { children, keep } =
                \\    <div id="w" onClick={keep children}>{children}</div>
                \\
            );
            const dir = try std.fs.path.join(a, &.{ try w.projectPath(), c.name });
            argv.items[argv.items.len - 1] = dir;
            try argv.append(a, try std.fmt.allocPrint(a, "--root={s}", .{dir}));
        }
        const r = try w.runWith(argv.items, .{ .raw_diagnostics = true, .cwd = .inherit });
        if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, c.line) == null) {
            std.debug.print("{s}: missing line {s}; exit {d}:\n{s}{s}\n", .{ c.name, c.line, r.exit_code, r.stdout, r.stderr });
            return error.TestExpectedLine;
        }
    }
}

// Research report 124, reader E: two faults, each a missing fact read as
// "nothing" (kernel §1), each shown by two programs in
// `bench/ownership-sweeps/blind6e-faults/` that the prototype accepted and
// that then trapped.
//
// - `entry-row-*`: a function of the program's record takes the model as
//   `{ r | n : Int }` and keeps it. The entry matched model locations with
//   the contract's by label path, and the row's location is no prefix of a
//   field's, so the function kept nothing. Every comparison now goes
//   through the call map (kernel §6.13).
// - `top-rewrite*`: a function hands a list to its function parameter,
//   writes it, and goes where the checker does not follow it. The code that
//   runs it hands a function that keeps what it is handed (kernel §6.8).
//
// Each `.live` twin is refused and each `.dead` twin is accepted.
test "ownership v3: the faults of the sixth blind test are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const Case = struct { name: []const u8, platform: []const u8, accepted: bool, why: []const u8 = "" };
    const tea = "platforms/browser-tea";
    const page = "platforms/browser";
    const cases = [_]Case{
        .{ .name = "entry-row-view", .platform = page, .accepted = false, .why = "entry Main.update model.items is refused" },
        .{ .name = "entry-row-view.live", .platform = page, .accepted = false, .why = "entry Main.update model.items is refused" },
        .{ .name = "entry-row-view.dead", .platform = page, .accepted = true },
        .{ .name = "entry-row-update", .platform = page, .accepted = false, .why = "entry Main.settle model.items is refused" },
        .{ .name = "entry-row-update.live", .platform = page, .accepted = false, .why = "entry Main.settle model.items is refused" },
        .{ .name = "entry-row-update.dead", .platform = page, .accepted = true },
        .{ .name = "top-rewrite", .platform = "node", .accepted = false, .why = "value Main.body is refused: supply: the function changes a value" },
        .{ .name = "top-rewrite.live", .platform = "node", .accepted = false, .why = "value <call Main.body> is refused: supply: the function keeps a value" },
        .{ .name = "top-rewrite.dead", .platform = "node", .accepted = true },
        .{ .name = "top-rewrite-send", .platform = tea, .accepted = false, .why = "value <call Cmd.perform> is refused: supply: the function changes a value" },
        .{ .name = "top-rewrite-send.live", .platform = tea, .accepted = false, .why = "value <call Cmd.perform> is refused: supply: the function changes a value" },
        .{ .name = "top-rewrite-send.dead", .platform = tea, .accepted = true },
    };
    // Every case is run, so a run before the fix names each one it gets wrong.
    var bad = false;
    for (cases) |c| {
        const r = try w.runWith(&.{
            "check",
            "--ownership=v3",
            "--ownership-everywhere",
            "--no-cache",
            try std.fmt.allocPrint(a, "--platform={s}", .{c.platform}),
            try std.fmt.allocPrint(a, "--root=bench/ownership-sweeps/blind6e-faults/{s}", .{c.name}),
            try std.fmt.allocPrint(a, "bench/ownership-sweeps/blind6e-faults/{s}/Main.beni", .{c.name}),
        }, .{ .raw_diagnostics = true, .cwd = .inherit });
        const ok = if (c.accepted) r.exit_code == 0 else r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, c.why) != null;
        if (!ok) {
            std.debug.print("{s}: wanted {s} ({s}); exit {d}:\n{s}\n", .{ c.name, if (c.accepted) "accepted" else "refused", c.why, r.exit_code, r.stderr });
            bad = true;
        }
    }
    if (bad) return error.TestUnexpectedVerdict;
}

// The siblings of the sixth blind test's faults that the audit of research
// report 125 found. Each is accepted before and traps; each is refused now,
// and its twin that writes a copy is accepted:
//
// - `HolderRewrite`: a known function runs `body`, and what it hands
//   `body`'s function parameter is a function in the default state, which
//   keeps what it is handed: `body` writes a list after it handed it there
//   (kernel §6.8, `defaultParams`).
// - `HolderAnswer`: the same holder, and `body` answers the list it handed
//   its function parameter: the list escaped there, and the caller writes
//   the answer.
// - `AnswerRow`: a function over `{ r | n : Int }` in a location whose type
//   is `Model`: its answer's row holds the model's `items`, which the
//   composition read as "no object" by label path (`answersAt`, `anyMeets`).
// - `SupplyRow`: the same function keeps its parameter in a fiber: what the
//   holder hands its row is the model's `items` (`slotsOf`).
// - `PartialRewrite`: the same `body` as a partial application, `body 1 _`,
//   kept in a `Ref`: a lambda whose own parameter is `body`'s callback.
// - `CycleAnswer`, `CycleEscape` (found by this round's review): a type
//   argument names the container again (`Tree2 T`, where `T` holds a
//   `List (Tree2 T)`), so the caller's deep level holds lists that the
//   signature `Tree2 a` has under `a`. The call map paired the two deep
//   locations by label path; a function's answer or escape of `a` missed
//   the caller's deep lists (`Loc.cover`, `cycleWider`).
// - `CycleAncestor`, `CycleRow` (the review's second pass): the same, where
//   the caller's deep location is below a wide entry of the signature's
//   deep level, and where the caller's cycle passes through a row, a step
//   the caller's place graph cannot follow.
// - `CycleRowField` (the review's third pass): a field of the caller's deep
//   level that the signature holds in a row inside its own deep level.
// - `CycleNested` (the review's fourth pass): the wider cycle is nested in
//   the deep level of another, which alone was tested.
// - `CycleMerged` (the review's fifth pass): one deep location of the
//   caller stands for two places, two cycles, and a sample path saw one.
//   The map now pairs a deep location only where the signature has no type
//   variable or row in that region (`Loc.cycleWider`).
// - `CycleAboveVariable` (the review's seventh pass): the caller enters its
//   cycle above the signature's variable (`List (Tree2 T)`), so a rule that
//   looked for the argument's objects under the variable's path missed them.
// - `EvidenceRewrite`: a method handed as evidence writes a list after it
//   handed it to its function parameter; the code that runs evidence hands
//   it the default (kernel §6.11, `Contract.Effect.rewrites`).
test "ownership v3: the siblings of the sixth blind test are refused" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const Case = struct { name: []const u8, why: []const u8, text: []const u8, write: []const u8 };
    const cases = [_]Case{
        .{ .name = "HolderRewrite", .why = "value <call Main.runWith> is refused: supply: the function changes a value", .write = "List.push xs", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\body : (List Int → ⊤) → ⊤
        \\body send =
        \\    xs = [ 1 ]
        \\    send xs
        \\    ys = List.push xs 2
        \\    send ys
        \\
        \\
        \\runWith : ((List Int → ⊤) → ⊤), Ref (List (List Int)) → ⊤
        \\runWith b r = b λl → Ref.set r (List.concat [ Ref.get r, [ l ] ])
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    r = Ref.make []
        \\    runWith body r
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "HolderAnswer", .why = "List.push ys is refused: escaped", .write = "List.push ys", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\body : (List Int → ⊤) → List Int
        \\body send =
        \\    xs = [ 1 ]
        \\    send xs
        \\    xs
        \\
        \\
        \\runWith : ((List Int → ⊤) → List Int), Ref (List (List Int)) → List Int
        \\runWith b r = b λl → Ref.set r [ l ]
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    r = Ref.make []
        \\    ys = runWith body r
        \\    zs = List.push ys 2
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (Debug.toString zs) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "AnswerRow", .why = "List.push m0.items is refused: later-use", .write = "List.push m0.items", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\    n : Int
        \\
        \\
        \\bump : { r | n : Int } → { r | n : Int }
        \\bump m = { m | n = m.n + 1 }
        \\
        \\
        \\apply : (Model → Model), Model → Model
        \\apply g m = g m
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    m0 = { items = [ 1 ], n = 0 }
        \\    m1 = apply bump m0
        \\    ys = List.push m0.items 2
        \\    Debug.log (Debug.toString m1.items) ⊤
        \\    Debug.log (Debug.toString ys) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "PartialRewrite", .why = "value <lambda> is refused: supply: the function changes a value", .write = "List.push xs", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\body : Int, (List Int → ⊤) → ⊤
        \\body n send =
        \\    xs = [ n ]
        \\    send xs
        \\    ys = List.push xs 2
        \\    send ys
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    r = Ref.make []
        \\    cell = Ref.make (body 1 _)
        \\    g = Ref.get cell
        \\    g λl → Ref.set r (List.concat [ Ref.get r, [ l ] ])
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "EvidenceRewrite", .why = "value <call Main.walk> is refused: call: a function that changes a value", .write = "List.push xs", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Box
        \\    = Box Int
        \\
        \\
        \\pub each : Box, (List Int → ⊤) → ⊤
        \\each _ f =
        \\    xs = [ 1 ]
        \\    f xs
        \\    ys = List.push xs 2
        \\    f ys
        \\
        \\
        \\walk : a, (List Int → ⊤) → ⊤ where a.each : a, (List Int → ⊤) → ⊤
        \\walk x f = x.each f
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    r = Ref.make []
        \\    walk (Box 1) λl → Ref.set r (List.concat [ Ref.get r, [ l ] ])
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "CycleAnswer", .why = "call Main.grow t⟨List⟩ is refused: later-use", .write = "List.push kids", .text =
        \\import List
        \\import Node exposing (Program)
        \\
        \\
        \\type Tree2 a
        \\    = Node a (List (Tree2 a))
        \\
        \\
        \\type T
        \\    = T (List (Tree2 T))
        \\
        \\
        \\getA : Tree2 a → a
        \\getA t =
        \\    case t of
        \\        Node a _ →
        \\            a
        \\
        \\
        \\grow : Tree2 T → List (Tree2 T)
        \\grow t =
        \\    case getA t of
        \\        T [ Node _ kids ] →
        \\            List.push kids (Node (T []) [])
        \\
        \\        _ →
        \\            []
        \\
        \\
        \\kidsLen : Tree2 T → Int
        \\kidsLen x =
        \\    case x of
        \\        Node _ k →
        \\            List.length k
        \\
        \\
        \\otherKids : Tree2 T → Int
        \\otherKids t =
        \\    case t of
        \\        Node _ l →
        \\            List.foldl l 0 λx acc → acc + kidsLen x
        \\
        \\
        \\use : Tree2 T → String
        \\use t =
        \\    g = grow t
        \\    "${String.fromInt (List.length g)} ${String.fromInt (otherKids t)}"
        \\
        \\
        \\main : Program
        \\main =
        \\    shared = [ Node (T []) [] ]
        \\    inner = Node (T []) shared
        \\    Node.print (use (Node (T [ inner ]) [ inner ]))
        \\
        },
        .{ .name = "CycleEscape", .why = "call Main.grow t⟨List⟩ is refused: later-use", .write = "List.push kids", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree2 a
        \\    = Node a (List (Tree2 a))
        \\
        \\
        \\type T
        \\    = T (List (Tree2 T))
        \\
        \\
        \\keepA : Ref (List a), Tree2 a → ⊤
        \\keepA r t =
        \\    case t of
        \\        Node a _ →
        \\            Ref.set r [ a ]
        \\
        \\
        \\grow : Tree2 T → List (Tree2 T)
        \\grow t =
        \\    case t of
        \\        Node (T [ Node _ kids ]) _ →
        \\            List.push kids (Node (T []) [])
        \\
        \\        _ →
        \\            []
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    t = Node (T [ Node (T []) [ Node (T []) [] ] ]) []
        \\    r = Ref.make []
        \\    keepA r t
        \\    g = grow t
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (String.fromInt (List.length g)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "CycleAncestor", .why = "call Main.grow t#Node.1[*] is refused: later-use", .write = "List.push l", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree2 a b
        \\    = Node a b (List (Tree2 a b))
        \\
        \\
        \\type T
        \\    = T (List (Tree2 T (List (List Int))))
        \\
        \\
        \\keepA : Ref (List a), Tree2 a b → ⊤
        \\keepA r t =
        \\    case t of
        \\        Node a _ _ →
        \\            Ref.set r [ a ]
        \\
        \\
        \\grow : Tree2 T (List (List Int)) → List Int
        \\grow t =
        \\    case t of
        \\        Node (T [ Node _ [ l ] _ ]) _ _ →
        \\            List.push l 9
        \\
        \\        _ →
        \\            []
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    t = Node (T [ Node (T []) [ [ 1 ] ] [] ]) [ [ 0 ] ] []
        \\    r = Ref.make []
        \\    keepA r t
        \\    g = grow t
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (Debug.toString g) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "CycleRow", .why = "call Main.grow t⟨List⟩ is refused: later-use", .write = "List.push kids", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree3 a
        \\    = Node a (List (Tree3 a))
        \\
        \\
        \\type T
        \\    = T (List (Tree3 { n : Int, sub : T }))
        \\
        \\
        \\keepR : Ref (List { r | n : Int }), Tree3 { r | n : Int } → ⊤
        \\keepR r t =
        \\    case t of
        \\        Node a _ →
        \\            Ref.set r [ a ]
        \\
        \\
        \\grow : Tree3 { n : Int, sub : T } → List (Tree3 { n : Int, sub : T })
        \\grow t =
        \\    case t of
        \\        Node top _ →
        \\            case top.sub of
        \\                T [ Node _ kids ] →
        \\                    List.push kids (Node { n = 9, sub = T [] } [])
        \\
        \\                _ →
        \\                    []
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    leaf = Node { n = 2, sub = T [] } []
        \\    t = Node { n = 0, sub = T [ Node { n = 1, sub = T [] } [ leaf ] ] } []
        \\    r = Ref.make []
        \\    keepR r t
        \\    g = grow t
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (String.fromInt (List.length g)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "CycleRowField", .why = "call Main.grow t#Node.1.extra is refused: later-use", .write = "List.push b.extra", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree4 a b
        \\    = Node a b (List (Tree4 a b))
        \\
        \\
        \\type alias Rec =
        \\    n : Int
        \\    extra : List Int
        \\
        \\
        \\type T
        \\    = T (List (Tree4 T Rec))
        \\
        \\
        \\keepA : Ref (List a), Tree4 a { r | n : Int } → ⊤
        \\keepA r t =
        \\    case t of
        \\        Node a _ _ →
        \\            Ref.set r [ a ]
        \\
        \\
        \\grow : Tree4 T Rec → List Int
        \\grow t =
        \\    case t of
        \\        Node (T [ Node _ b _ ]) _ _ →
        \\            List.push b.extra 9
        \\
        \\        _ →
        \\            []
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    t = Node (T [ Node (T []) { n = 1, extra = [ 1 ] } [] ]) { n = 0, extra = [ 0 ] } []
        \\    r = Ref.make []
        \\    keepA r t
        \\    g = grow t
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (Debug.toString g) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "CycleNested", .why = "call Main.grow t#O.1⟨List⟩ is refused: later-use", .write = "List.push kids", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree2 a
        \\    = Node a (List (Tree2 a))
        \\
        \\
        \\type Outer a
        \\    = O (List (Outer a)) (Tree2 a)
        \\
        \\
        \\type T
        \\    = T (List (Tree2 T))
        \\
        \\
        \\keepNested : Ref (List a), Outer a → ⊤
        \\keepNested r t =
        \\    case t of
        \\        O [ O _ (Node a _) ] _ →
        \\            Ref.set r [ a ]
        \\
        \\        _ →
        \\            ⊤
        \\
        \\
        \\grow : Outer T → List (Tree2 T)
        \\grow t =
        \\    case t of
        \\        O [ O _ (Node (T [ Node _ kids ]) _) ] _ →
        \\            List.push kids (Node (T []) [])
        \\
        \\        _ →
        \\            []
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    inner = T [ Node (T []) [ Node (T []) [] ] ]
        \\    t = O [ O [] (Node inner []) ] (Node (T []) [])
        \\    r = Ref.make []
        \\    keepNested r t
        \\    g = grow t
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (String.fromInt (List.length g)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "CycleMerged", .why = "call Main.grow t.x⟨List⟩ is refused: later-use", .write = "List.push kids", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree2 a
        \\    = Node a (List (Tree2 a))
        \\
        \\
        \\type Outer2 a b
        \\    = O { x : Tree2 a, kids : List (Outer2 a b) }
        \\    | P { x : Tree2 b, more : List (Outer2 a b) }
        \\
        \\
        \\type T
        \\    = T (List (Tree2 T))
        \\
        \\
        \\keepB : Ref (List b), Outer2 a b → ⊤
        \\keepB r t =
        \\    case t of
        \\        O o →
        \\            case o.kids of
        \\                [ P p ] →
        \\                    case p.x of
        \\                        Node b _ →
        \\                            Ref.set r [ b ]
        \\
        \\                _ →
        \\                    ⊤
        \\
        \\        P _ →
        \\            ⊤
        \\
        \\
        \\grow : Outer2 Int T → List (Tree2 T)
        \\grow t =
        \\    case t of
        \\        O o →
        \\            case o.kids of
        \\                [ P p ] →
        \\                    case p.x of
        \\                        Node (T [ Node _ kids ]) _ →
        \\                            List.push kids (Node (T []) [])
        \\
        \\                        _ →
        \\                            []
        \\
        \\                _ →
        \\                    []
        \\
        \\        P _ →
        \\            []
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    inner = P { x = Node (T [ Node (T []) [ Node (T []) [] ] ]) [], more = [] }
        \\    t = O { x = Node 0 [], kids = [ inner ] }
        \\    r = Ref.make []
        \\    keepB r t
        \\    g = grow t
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (String.fromInt (List.length g)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "CycleAboveVariable", .why = "call Main.grow l⟨List⟩ is refused: later-use", .write = "List.push ts", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\
        \\
        \\type Tree2 a
        \\    = Node a (List (Tree2 a))
        \\
        \\
        \\type T
        \\    = T (List (Tree2 T))
        \\
        \\
        \\keepA : Ref (List a), List (Tree2 a) → ⊤
        \\keepA r l =
        \\    case l of
        \\        [ Node a _ ] →
        \\            Ref.set r [ a ]
        \\
        \\        _ →
        \\            ⊤
        \\
        \\
        \\grow : List (Tree2 T) → List (Tree2 T)
        \\grow l =
        \\    case l of
        \\        [ Node (T ts) _ ] →
        \\            List.push ts (Node (T []) [])
        \\
        \\        _ →
        \\            []
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    l = [ Node (T [ Node (T []) [] ]) [] ]
        \\    r = Ref.make []
        \\    keepA r l
        \\    g = grow l
        \\    Debug.log (Debug.toString (Ref.get r)) ⊤
        \\    Debug.log (String.fromInt (List.length g)) ⊤
        \\    Node.done
        \\
        },
        .{ .name = "SupplyRow", .why = "List.push m0.items is refused: escaped", .write = "List.push m0.items", .text =
        \\import Io
        \\import List
        \\import Node exposing (Program)
        \\import Task
        \\
        \\
        \\type alias Model =
        \\    items : List Int
        \\    n : Int
        \\
        \\
        \\keep : { r | n : Int } → ⊤
        \\keep m =
        \\    _ = Task.spawn λ⊤ →
        \\        Io.sleep 5
        \\        Debug.log (Debug.toString m) ⊤
        \\    ⊤
        \\
        \\
        \\apply : (Model → ⊤), Model → ⊤
        \\apply g m = g m
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    m0 = { items = [ 1 ], n = 0 }
        \\    apply keep m0
        \\    ys = List.push m0.items 2
        \\    Debug.log (Debug.toString ys) ⊤
        \\    Io.sleep 20
        \\    Node.done
        \\
        },
    };
    // Every case is run, so a run before the fix names each one it gets wrong.
    var bad = false;
    for (cases) |c| {
        // The program, then its twin that writes a copy: refused, then accepted.
        for ([_]bool{ false, true }) |dead| {
            const dir = try std.fmt.allocPrint(a, "{s}{s}", .{ c.name, if (dead) ".dead" else "" });
            const file = try std.fmt.allocPrint(a, "{s}/Main.beni", .{dir});
            var text = c.text;
            if (dead) {
                // `List.push x` becomes `List.push (List.copy x)`.
                const at = std.mem.indexOf(u8, text, c.write).?;
                const arg = c.write["List.push ".len..];
                text = try std.fmt.allocPrint(a, "{s}List.push (List.copy {s}){s}", .{ text[0..at], arg, text[at + c.write.len ..] });
            }
            try w.write(file, text);
            const root = try std.fs.path.join(a, &.{ try w.projectPath(), dir });
            const main = try std.fs.path.join(a, &.{ try w.projectPath(), file });
            const r = try w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", try std.fmt.allocPrint(a, "--root={s}", .{root}), main }, .{ .raw_diagnostics = true, .cwd = .inherit });
            const ok = if (dead) r.exit_code == 0 else r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, c.why) != null;
            if (!ok) {
                std.debug.print("{s}: wanted {s} ({s}); exit {d}:\n{s}\n", .{ dir, if (dead) "accepted" else "refused", c.why, r.exit_code, r.stderr });
                bad = true;
            }
        }
    }
    if (bad) return error.TestUnexpectedVerdict;
}

// Research report 126's fault and the siblings that the audit of research
// report 127 found: walks that reach one function or one value by many
// paths. Each program is 24 levels deep; before the fix each check but one
// did not end (it took 3 to the power of the depth). Each ends in well under
// a second now (kernel §8):
//
// - `closure-dag`: a DAG of closures, three per level, each capturing the
//   three of the level below (`flow` judges each function once per use);
// - `dag-writer`: the same, and the leaf writes its parameter;
// - `record-dag`: a record of three functions per level (`leaves` walks a
//   value once);
// - `join-dag`: a value chosen by `if` among three values of the level below
//   (`leavesOwn` walks a value once for each set of entries);
// - `answers-dag`: each closure answers the answer of one of three captured
//   closures;
// - `climb`: each closure hands its parameter to one of three captured
//   closures, and the leaves write it, so each judgment reads the whole
//   chain above it: the walk ends at its step limit, a loud refusal;
// - `deep-keeper`: the one that ended, wrongly: a list handed down 24
//   closures to one that keeps it in a `Ref`. Past 16 holders the walk sent
//   the function to the default without letting what it was handed escape,
//   so the write was accepted and the `Ref` read the new value.
test "ownership v3: walks that reach one function or value by many paths end" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const Case = struct { dir: []const u8, name: []const u8, accepted: bool, why: []const u8 = "" };
    const f6 = "blind7f-faults";
    const f7 = "bounded-walk-faults";
    const limit = "the walk took more than 33554432 steps";
    const cases = [_]Case{
        .{ .dir = f6, .name = "closure-dag.live", .accepted = false, .why = "List.push xs is refused: later-use" },
        .{ .dir = f6, .name = "closure-dag.dead", .accepted = true },
        .{ .dir = f7, .name = "dag-writer.live", .accepted = false, .why = "List.push xs is refused: later-use" },
        .{ .dir = f7, .name = "dag-writer.dead", .accepted = false, .why = "is refused: supply: the callee hands the function the answer of" },
        .{ .dir = f7, .name = "record-dag.live", .accepted = false, .why = "List.push xs is refused: later-use" },
        .{ .dir = f7, .name = "record-dag.dead", .accepted = true },
        .{ .dir = f7, .name = "join-dag.live", .accepted = false, .why = "List.push x24 is refused: later-use" },
        .{ .dir = f7, .name = "join-dag.dead", .accepted = true },
        .{ .dir = f7, .name = "answers-dag.live", .accepted = false, .why = "is refused: unknown" },
        .{ .dir = f7, .name = "answers-dag.dead", .accepted = false, .why = "is refused: unknown" },
        .{ .dir = f7, .name = "climb.live", .accepted = false, .why = limit },
        .{ .dir = f7, .name = "climb.dead", .accepted = false, .why = limit },
        .{ .dir = f7, .name = "deep-keeper.live", .accepted = false, .why = "List.push xs is refused: escaped" },
        .{ .dir = f7, .name = "deep-keeper.dead", .accepted = true },
    };
    // Every case is run, so a run before the fix names each one it gets wrong.
    var bad = false;
    for (cases) |c| {
        const r = w.runWith(&.{
            "check",
            "--ownership=v3",
            "--ownership-everywhere",
            "--no-cache",
            "--platform=node",
            try std.fmt.allocPrint(a, "--root=bench/ownership-sweeps/{s}/{s}", .{ c.dir, c.name }),
            try std.fmt.allocPrint(a, "bench/ownership-sweeps/{s}/{s}/Main.beni", .{ c.dir, c.name }),
        }, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = 10_000 }) catch |err| {
            std.debug.print("{s}: did not end in 10 s ({s})\n", .{ c.name, @errorName(err) });
            bad = true;
            continue;
        };
        const ok = if (c.accepted) r.exit_code == 0 else r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, c.why) != null;
        if (!ok) {
            std.debug.print("{s}: wanted {s} ({s}); exit {d}:\n{s}\n", .{ c.name, if (c.accepted) "accepted" else "refused", c.why, r.exit_code, r.stderr });
            bad = true;
        }
    }
    if (bad) return error.TestUnexpectedVerdict;
}

// Research report 128's fault and slow checks, and the siblings that
// research report 129 found. Each check ends in well under a second
// (kernel §8, one step budget for each declaration):
//
// - `schema-via*`, `via-*`: a function named in a `schema` declaration's
//   `via` is called by the schema's compiled print worker with a value the
//   program still holds. No walk read a schema declaration, so a write of
//   the function's parameter was accepted. A `via` conversion is now a value
//   in the default location (kernel §6.14): a function in it that writes
//   its parameter is refused, at the `via`, also from another module, as a
//   partial application, as a lambda and in a schema that another one
//   names. `schema-via.dead` is refused too: the default asks nothing of
//   the code that runs the function, so the rule cannot see that nothing
//   reads the printed value after (a precision loss). A conversion that
//   writes a copy is accepted (`via-copy.dead`).
// - `entry-shift-*`: `update` shifts 800 list fields of the model. The
//   entry's largest solution took one round per field over every pair of
//   locations (18.7 s); it reads each fact once now and takes away along a
//   worklist, and every step counts against the declaration's budget.
// - `group-rounds-slow`: a recursive group re-walked its member 60 times,
//   each walk with a fresh step budget (6.5 s). The rounds share one budget
//   now: past it the check stops with the loud limit. Since research report
//   130 the module's budget, in proportion to its size, is the one it
//   passes first.
// - `constant-method.*` (the give-up audit): a method written as a constant,
//   `pub eq = keeper`, called by a derived `eq` with its operands. The
//   constant's contract says what its value holds, and the derived code read
//   it as code that only reads, so `keeper` kept a list that was then written
//   in place. A constant method has no fact now (kernel §6.11).
// - `locals-after-limit` (the review): 200 local functions over a record of
//   2 040 lists. Past the budget, each round still built and compared
//   contracts of the record's size; it stops at the budget now.
test "ownership v3: runtime calls into the program, and one step budget per declaration" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const Case = struct { dir: []const u8, name: []const u8, platform: []const u8 = "node", accepted: bool, why: []const u8 = "" };
    const g = "blind8g-faults";
    const r = "runtime-calls-faults";
    const tea = "platforms/browser-tea";
    const via = "value <call Schema.conversion> is refused: call: a function that writes its";
    const limit = "the walk took more than 33554432 steps";
    const cases = [_]Case{
        .{ .dir = g, .name = "schema-via.live", .accepted = false, .why = via },
        .{ .dir = g, .name = "schema-via.dead", .accepted = false, .why = via },
        .{ .dir = g, .name = "schema-via-tea.live", .platform = tea, .accepted = false, .why = via },
        .{ .dir = g, .name = "schema-via-tea.dead", .platform = tea, .accepted = true },
        .{ .dir = g, .name = "entry-shift-slow.dead", .platform = tea, .accepted = true },
        .{ .dir = g, .name = "entry-shift-control.dead", .platform = tea, .accepted = true },
        // Each round walks a heavy body, and the declaration's rounds
        // spend its own budget (research report 138).
        .{ .dir = g, .name = "group-rounds-slow.dead", .accepted = false, .why = limit },
        .{ .dir = g, .name = "group-rounds-control.dead", .accepted = true },
        .{ .dir = r, .name = "via-module.live", .accepted = false, .why = via },
        .{ .dir = r, .name = "via-partial.live", .accepted = false, .why = via },
        .{ .dir = r, .name = "via-lambda.live", .accepted = false, .why = via },
        .{ .dir = r, .name = "via-nested.live", .accepted = false, .why = via },
        .{ .dir = r, .name = "via-copy.dead", .accepted = true },
        .{ .dir = r, .name = "constant-method.live", .accepted = false, .why = "List.push xs is refused: escaped" },
        .{ .dir = r, .name = "constant-method.dead", .accepted = true },
        .{ .dir = r, .name = "locals-after-limit.dead", .accepted = false, .why = limit },
    };
    // Every case is run, so a run before the fix names each one it gets wrong.
    var bad = false;
    for (cases) |c| {
        const dir = try std.fmt.allocPrint(a, "bench/ownership-sweeps/{s}/{s}", .{ c.dir, c.name });
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(a, &.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", try std.fmt.allocPrint(a, "--platform={s}", .{c.platform}), try std.fmt.allocPrint(a, "--root={s}", .{dir}) });
        try args.append(a, try std.fmt.allocPrint(a, "{s}/Main.beni", .{dir}));
        if (std.mem.eql(u8, c.name, "via-module.live")) try args.append(a, try std.fmt.allocPrint(a, "{s}/Util.beni", .{dir}));
        const res = w.runWith(args.items, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = 10_000 }) catch |err| {
            std.debug.print("{s}: did not end in 10 s ({s})\n", .{ c.name, @errorName(err) });
            bad = true;
            continue;
        };
        const ok = if (c.accepted) res.exit_code == 0 else res.exit_code == 1 and std.mem.indexOf(u8, res.stderr, c.why) != null;
        if (!ok) {
            std.debug.print("{s}: wanted {s} ({s}); exit {d}:\n{s}\n", .{ c.name, if (c.accepted) "accepted" else "refused", c.why, res.exit_code, res.stderr });
            bad = true;
        }
    }
    if (bad) return error.TestUnexpectedVerdict;
}

// Research report 130: the budget was per declaration, so declarations
// that each stayed under it added up without a bound. One module that
// instantiates a record of 2 040 lists (1 000 since research report 142:
// each field's slot, and each element's, is a location too, so the record
// has about 3 000 locations, under the 4 096 of the layout limit), declared
// in another module, at 30 record types, with a small function and its
// caller for each: each
// declaration built and walked layouts of 2 040 locations (about 10 s on an
// LLVM ReleaseSafe compiler, and over a minute on the gates' one, for 240
// lines of its own). A module now does at most `Check.moduleBudget` units
// of work, and each declaration at most what its own instructions earn
// (kernel §8; research report 138). The location table's work counts
// against the module alone. The record updates over 3 000 locations passed
// the module's budget there until research report 145: a projection of one
// field kept an entry for each location of the record, so the projections of
// its fields cost the square of its width. A projection is the size of the
// field's layout now, and the module is accepted, well within the time.
test "ownership v3: one budget for each module, in proportion to its size" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var shared: std.ArrayList(u8) = .empty;
    try shared.appendSlice(a, "pub type alias B a =\n");
    for (0..1000) |i| try shared.appendSlice(a, try std.fmt.allocPrint(a, "    a{d} : List a\n", .{i}));
    try w.write("Shared.beni", shared.items);
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import Io\nimport List\nimport Node exposing (Program)\nimport Shared exposing (B)\n");
    for (0..30) |n| try main.appendSlice(a, try std.fmt.allocPrint(a,
        \\
        \\
        \\type alias K{d} =
        \\    {{ k{d} : Int }}
        \\
        \\
        \\g{d} : B K{d} → B K{d}
        \\g{d} b = {{ b | a{d} = List.push b.a{d} {{ k{d} = {d} }} }}
        \\
        \\
        \\h{d} : B K{d} → B K{d}
        \\h{d} b = g{d} (g{d} b)
        \\
    , .{ n, n, n, n, n, n, n, n, n, n, n, n, n, n, n, n }));
    try main.appendSlice(a, "\n\nmain : Program\nmain = Io.run λ⊤ → Node.done\n");
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni", "Shared.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (!(r.exit_code == 0 and std.mem.indexOf(u8, r.stderr, "limit") == null)) {
        std.debug.print("wanted it accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}
// Research report 130's review: the end of a walk tests each pair of
// locations of the result for a cell that both hold, and counted the test
// by the atoms it compared. A result of 4 096 locations that hold no atom
// cost 8 million pairs and no unit, in each declaration: 1 000 functions
// `gN n = gN n` of nested pairs of 4 096 lists took well over 10 s on the
// gates' compiler before they reached the module's budget. Only
// locations that hold an atom are paired now, and each pair is a unit
// (kernel §8): the check reaches the loud limit at once.
test "ownership v3: the pairs of a result's locations count against the budget" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import Io\nimport Node exposing (Program)\n\n\ntype alias T0 =\n    List Int\n");
    for (1..13) |k| try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ntype alias T{d} =\n    T{d} × T{d}\n", .{ k, k - 1, k - 1 }));
    for (0..1000) |n| try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ng{d} : Int → T12\ng{d} n =\n    g{d} n\n", .{ n, n, n }));
    try main.appendSlice(a, "\n\nmain : Program\nmain = Io.run λ⊤ → Node.done\n");
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (!(r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, "the walks of the module took more than") != null)) {
        std.debug.print("wanted the module's limit; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 130's third review: the facts that a module publishes
// of its derived methods walked, for each derived row, every row below it
// again, so 1 000 types that each hold 32 of the types before them took
// 7 s of v3 with no other code, and no unit counted it. A row's answer is
// kept until a contract that it read changes (`Check.Mod.rowInfo`), and
// an imported fact is found by a binary search.
test "ownership v3: each derived row is read once" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import Io\nimport Node exposing (Program)\n\n\ntype T0\n    = T0 Int\n");
    for (1..1001) |i| {
        try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ntype T{d}\n    = T{d}", .{ i, i }));
        for (1..33) |j| try main.appendSlice(a, try std.fmt.allocPrint(a, " T{d}", .{if (i > j) i - j else 0}));
        try main.appendSlice(a, "\n");
    }
    try main.appendSlice(a, "\n\nmain : Program\nmain =\n    Io.run λ⊤ → Node.done\n");
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 131: 54 of the ownership roots, every one a program that
// names a tagged schema, stopped the safe compiler in `checkCovered`: a
// pattern `Event.Set ev` names the schema's constructor, which the check
// took for code, and no walk evaluates a pattern's constructor. A schema's
// constructor is a constructor (the backend emits `{$: tag, a: payload}`,
// as for a type's): in a pattern a tag test, in a call a value made with
// no code run (kernel §6.14). This module's schema and another module's,
// each matched and built.
test "ownership v3: a tagged schema's constructor is a constructor" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Shapes.beni",
        \\pub schema Tree tagged "kind" of
        \\    Leaf as "leaf"
        \\        value : Int
        \\    Branch as "branch"
        \\        children : List Tree
        \\
    );
    try w.write("Main.beni",
        \\import Io
        \\import Node exposing (Program)
        \\import Schema exposing (Value)
        \\import Shapes exposing (Tree)
        \\
        \\
        \\schema Event tagged "type" of
        \\    Set as "set"
        \\        value : Int
        \\    Scale as "scale"
        \\        times : Int
        \\
        \\
        \\apply : Value, List Int → List Int
        \\apply value xs =
        \\    case Schema.read (Event.schema ⊤) value of
        \\        Ok (Event.Set ev) →
        \\            List.push (List.copy xs) ev.value
        \\
        \\        Ok (Event.Scale ev) →
        \\            List.map xs λx → x * ev.times
        \\
        \\        Err _ →
        \\            xs
        \\
        \\
        \\made : Int → Event.Type
        \\made n =
        \\    Event.Set { value = n }
        \\
        \\
        \\depth : Tree.Type → Int
        \\depth t =
        \\    case t of
        \\        Tree.Leaf r →
        \\            r.value
        \\
        \\        Tree.Branch r →
        \\            List.length r.children
        \\
        \\
        \\leaf : Tree.Type
        \\leaf =
        \\    Tree.Leaf { value = 1 }
        \\
        \\
        \\main : Program
        \\main =
        \\    Io.run λ⊤ → Node.done
        \\
    );
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni", "Shapes.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 130 §10 and report 131: `own2`'s adapter made, for each
// constructor argument it described, a table as long as the module's
// instructions, so 2 000 nominal types that each hold 32 of the types
// before them, and one function over the last, took 9 s of v3 on an LLVM
// compiler against 0.2 s of type check. The table is a sparse map now.
test "ownership v3: a long chain of nominal types is described in linear time" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import Io\nimport Node exposing (Program)\n\n\ntype T0\n    = T0 Int\n");
    for (1..2001) |i| {
        try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ntype T{d}\n    = T{d}", .{ i, i }));
        for (1..33) |j| try main.appendSlice(a, try std.fmt.allocPrint(a, " T{d}", .{if (i > j) i - j else 0}));
        try main.appendSlice(a, "\n");
    }
    try main.appendSlice(a, "\n\nf : T2000 → T2000\nf t =\n    t\n\n\nmain : Program\nmain =\n    Io.run λ⊤ → Node.done\n");
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Issue #2121 and report 131: `own2`'s adapter and its family table read an
// alias again at each place it was named, so a diamond of aliases 64 deep
// (`A{i} a = A{i-1} (A{i-1} a)`) cost 4⁶⁴ readings and v3 never ended on
// `check/good/AliasDiamondChain`. Each reading of an alias under one list of
// arguments is kept now, where a second one would do nothing more.
test "ownership v3: a diamond of aliases is read in time linear in its depth" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const dir = "tests/corpus/check/good/AliasDiamondChain";
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "--root=" ++ dir, dir ++ "/Main.beni", dir ++ "/Chain.beni" }, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 130 §9 and report 131: `own2`'s pre-pass collected each
// declaration's dispatch edges by walking every derived row below its
// sites again, so 1 500 functions that compare two values of the last of
// 300 types, each holding 32 of the types before it, cost v3 about 3 s
// on an LLVM compiler against 0.05 s of type check (a module with no
// constant: the type check's cycle pass, which walks the same rows, does
// not run). Each term's edges are found once now (`own2/TopEdges.zig`).
test "ownership v3: many `==` sites read each derived row once" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "type T0\n    = T0 Int\n");
    for (1..301) |i| {
        try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ntype T{d}\n    = T{d}", .{ i, i }));
        for (1..33) |j| try main.appendSlice(a, try std.fmt.allocPrint(a, " T{d}", .{if (i > j) i - j else 0}));
        try main.appendSlice(a, "\n");
    }
    for (0..1500) |k| try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ng{d} : T300, T300 → Bool\ng{d} x y =\n    x == y\n", .{ k, k }));
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 131's review: a diamond of aliases whose bottom is a
// family head, inside the family's own constructor. Reading a family's
// payload hands each head's arguments on (`contexts`), so a kept reading
// of such an alias was not used there, and each level cost four times the
// one below: 16 levels did not end in 60 s. A kept reading now hands the
// same arguments on again, each at its last place.
test "ownership v3: a diamond of aliases under a family head is read in linear time" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "type Nest a\n    = NNil\n    | NCons (K16 a) (Nest (List a)) (List a)\n\n\ntype alias K0 a =\n    Nest Int\n");
    for (1..17) |i| try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ntype alias K{d} a =\n    K{d} (K{d} a)\n", .{ i, i - 1, i - 1 }));
    try main.appendSlice(a,
        \\
        \\
        \\pub f : Nest Int, List Int → List Int × Nest Int
        \\f n xs =
        \\    case n of
        \\        NNil →
        \\            ( List.push xs 1, n )
        \\
        \\        NCons k _ ys →
        \\            ( List.push ys 1, k )
        \\
    );
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 131's review: 5 000 mutually recursive types, each
// holding a list, and 5 000 `==` sites. A type past the layout limit makes
// the module judge no write, but the walk went on to the module's budget:
// 6.5 s of v3 against 0.08 s of type check on an LLVM compiler, and 11.6 s
// before this work. No declaration is walked after a type passes the limit.
test "ownership v3: a module past the layout limit walks no other declaration" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    const n = 5000;
    for (0..n) |i| try main.appendSlice(a, try std.fmt.allocPrint(a, "{s}type M{d}\n    = A{d} (List Int) M{d}\n    | B{d} (List M{d})\n", .{ if (i == 0) "" else "\n\n", i, i, (i + 1) % n, i, (i * 13 + 5) % n }));
    for (0..n) |k| try main.appendSlice(a, try std.fmt.allocPrint(a, "\n\ng{d} : M{d}, M{d} → Bool\ng{d} x y =\n    x == y\n", .{ k, k % n, k % n, k }));
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (!(r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, "a type has more than 4096 locations") != null)) {
        std.debug.print("wanted the layout limit; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 129: a `--library` build exports its `pub` functions, and
// host JavaScript calls them with arrays that it still holds and reads
// after. An export is a function in the default location (kernel §6.14), so
// one that writes its parameter is refused; one that writes a copy is not.
test "ownership v3: a library's exported function is called by the host" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\pub push3 : List Int → List Int
        \\push3 l = List.push l 3
        \\
    );
    const live = try w.run(&.{ "build", "--no-cache", "--library", "--platform=node", "--ownership=v3", "--ownership-everywhere", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 1), live.exit_code);
    try testing.expect(std.mem.indexOf(u8, live.stderr, "is refused: call: a function that writes its") != null);
    try w.write("Main.beni",
        \\pub push3 : List Int → List Int
        \\push3 l = List.push (List.copy l) 3
        \\
    );
    const dead = try w.run(&.{ "build", "--no-cache", "--library", "--platform=node", "--ownership=v3", "--ownership-everywhere", "--out=out", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), dead.exit_code);
}

// Research report 133, and its fix in report 134: the `dom` lowering keeps
// a `let` that only its root reads in the root's instance, and evaluates it
// again only when a path it reads changed (`backend.md` §15.4, *The `let`
// rule*). A later render reads the value an earlier one made, so a write of
// it in place is seen by the next render. The lowering says which `let`s it
// keeps (`Lowering.keeps_let`), and the checker reads each as held by the
// root (kernel §6.14). A `let` that reads a list of the model is made again
// on every render, so its twin is accepted.
//
// A chain of 400 writes passed its budget and then took 17.8 s (LLVM),
// more than 120 s self-hosted: `markAtomIn` walked the runs of every
// version again for each write, with no unit counted, and the walk went on
// after the budget. Each entry's run is marked once for each flag now, every
// run walked is counted, and the walk stops at the budget (kernel §8). Since
// research report 135 an old run of the chain is read in one step, and the
// chain is accepted.
/// One group of the cases of the test below: `check` with v3 of each
/// program of `bench/ownership-sweeps/blind10i-faults/`. One test per program
/// and its twins: v3 checks the platform's modules in every process (it has
/// no cache), so each run costs seconds, and sixteen in one test came close
/// to its 120-second guard under load (#2603).
const KeptLetCase = struct { name: []const u8, accepted: bool, why: []const u8 = "" };

const kept_let_escaped = "List.push xs is refused: escaped";

fn keptLetCases(cases: []const KeptLetCase) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    // Every case is run, so a run before the fix names each one it gets wrong.
    var bad = false;
    for (cases) |c| {
        const dir = try std.fmt.allocPrint(a, "bench/ownership-sweeps/blind10i-faults/{s}", .{c.name});
        const platform = std.mem.trim(u8, std.Io.Dir.cwd().readFileAlloc(testing.io, try std.fmt.allocPrint(a, "{s}/PLATFORM", .{dir}), a, .limited(256)) catch "node", " \r\n");
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(a, &.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", try std.fmt.allocPrint(a, "--platform={s}", .{platform}), try std.fmt.allocPrint(a, "--root={s}", .{dir}) });
        try args.append(a, try std.fmt.allocPrint(a, "{s}/Main.beni", .{dir}));
        for ([_][]const u8{ "Comp.beni", "Wrap.beni" }) |other| {
            const path = try std.fmt.allocPrint(a, "{s}/{s}", .{ dir, other });
            if (std.Io.Dir.cwd().access(testing.io, path, .{})) |_| try args.append(a, path) else |_| {}
        }
        const res = w.runWith(args.items, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = 10_000 }) catch |err| {
            std.debug.print("{s}: did not end in 10 s ({s})\n", .{ c.name, @errorName(err) });
            bad = true;
            continue;
        };
        const ok = if (c.accepted) res.exit_code == 0 else res.exit_code == 1 and std.mem.indexOf(u8, res.stderr, c.why) != null;
        if (!ok) {
            std.debug.print("{s}: wanted {s} ({s}); exit {d}:\n{s}\n", .{ c.name, if (c.accepted) "accepted" else "refused", c.why, res.exit_code, res.stderr });
            bad = true;
        }
    }
    if (bad) return error.TestUnexpectedVerdict;
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-kept" {
    try keptLetCases(&.{
        .{ .name = "view-let-kept.live", .accepted = false, .why = kept_let_escaped },
        .{ .name = "view-let-kept.kept", .accepted = false, .why = "List.push xs is refused" },
        .{ .name = "view-let-kept.dead", .accepted = true },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-scalar" {
    try keptLetCases(&.{
        .{ .name = "view-let-scalar.live", .accepted = false, .why = kept_let_escaped },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-record" {
    try keptLetCases(&.{
        .{ .name = "view-let-record.live", .accepted = false, .why = "List.push r.l is refused: escaped" },
        .{ .name = "view-let-record.dead", .accepted = true },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-nested" {
    try keptLetCases(&.{
        .{ .name = "view-let-nested.live", .accepted = false, .why = "is refused: escaped" },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-chain" {
    try keptLetCases(&.{
        .{ .name = "view-let-chain.live", .accepted = false, .why = kept_let_escaped },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-helper" {
    try keptLetCases(&.{
        .{ .name = "view-let-helper.live", .accepted = false, .why = kept_let_escaped },
        .{ .name = "view-let-helper.dead", .accepted = true },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-comp" {
    try keptLetCases(&.{
        .{ .name = "view-let-comp.live", .accepted = false, .why = kept_let_escaped },
        .{ .name = "view-let-comp.dead", .accepted = true },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: view-let-wrap" {
    try keptLetCases(&.{
        // Found by the review of report 134: a root that is a component call
        // alone has no row in the markup section of the dispatch table.
        .{ .name = "view-let-wrap.live", .accepted = false, .why = kept_let_escaped },
        .{ .name = "view-let-wrap.dead", .accepted = true },
    });
}

test "ownership v3: a let that a markup lowering keeps, and a long chain of writes: chain-of-writes" {
    try keptLetCases(&.{
        // 400 writes of one list: refused by the module's budget until research
        // report 135, which reads an old run of a chain in one step.
        .{ .name = "chain-of-writes.slow", .accepted = true },
        .{ .name = "chain-of-writes.control", .accepted = true },
    });
}

// Research report 134's review: `compatible` climbs the contexts of two
// arms to their common case, and that climb was not counted. Writes 200
// cases deep, beside 10 000 reads in the other arm of the outermost case,
// cost the depth for each pair of a write and a read and counted 1. The
// climb counts now (kernel §8), so the walk stops at its budget.
test "ownership v3: the contexts that a pair of a write and a read climb are counted" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const depth = 200;
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import List\nimport Node exposing (Program)\nimport String\n\n\ngo : Int → Int\ngo n =\n    case n of\n");
    for (1..depth) |d| try main.print(a, "{[pad]s}{[d]d} →\n{[pad]s}    case n of\n", .{ .pad = try indent(a, 4 * (2 * d)), .d = d });
    const inner = try indent(a, 4 * (2 * depth + 1));
    try main.print(a, "{s}{d} →\n", .{ try indent(a, 4 * (2 * depth)), depth });
    try main.print(a, "{s}l0 = [ n ]\n", .{inner});
    for (1..61) |k| try main.print(a, "{s}l{d} = List.push l{d} {d}\n", .{ inner, k, k - 1, k });
    try main.print(a, "{s}0\n", .{inner});
    var d: usize = depth;
    while (d >= 1) : (d -= 1) {
        const arm = try indent(a, 4 * (2 * d - 1) + 4);
        try main.print(a, "\n{s}_ →\n", .{arm});
        if (d == 1) {
            try main.print(a, "{s}    ys = [ n ]\n{s}    List.sum [ List.length ys", .{ arm, arm });
            for (1..10_000) |_| try main.appendSlice(a, ", List.length ys");
            try main.appendSlice(a, " ]\n");
        } else try main.print(a, "{s}    0\n", .{arm});
    }
    try main.appendSlice(a, "\n\nmain : Program\nmain = Node.print (String.fromInt (go 1))\n");
    try w.write("Main.beni", main.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (!(r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, "limit go: the walk") != null)) {
        std.debug.print("wanted the walk's limit; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr[0..@min(r.stderr.len, 4000)] });
        return error.TestUnexpectedVerdict;
    }
}

fn indent(a: std.mem.Allocator, n: usize) ![]const u8 {
    const s = try a.alloc(u8, n);
    @memset(s, ' ');
    return s;
}

// Research report 135: the work that a unit of the budget stands for. A
// chain of `case`s over a recursive type, each of which can answer the
// value of the `case` before it, makes values that share their parts, and
// `project` copied the shared parts once for each path through them:
// 2ⁿ for n levels, with the copies of the arms uncounted. A part of a
// value at a step is projected once now. A chain of writes read each
// older name of the list at each later read, and the sort of a run of
// atoms and the copy of a run were not counted. Each shape below took 3
// to 4 s of an LLVM compiler before its limit, or was refused at 100
// writes; each now ends well inside 10 s on the gates' compiler, and the
// accepted ones are accepted.
test "ownership v3: chains of case reads and of writes end, and a unit tracks time" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const tree = "import List\nimport Node exposing (Program)\nimport String\n\n\ntype Tree\n    = Node (List Int) (Maybe Tree)\n    | Leaf\n\n\n";
    const read_last = "    case t{d} of\n        Node l _ →\n            List.length (List.push l 1)\n\n        Leaf →\n            0\n";
    const Shape = enum { keep, fib, record, writes };
    const Case = struct { shape: Shape, n: usize, limit: bool };
    const cases = [_]Case{
        // Each level answers the projection or the level before.
        .{ .shape = .keep, .n = 100, .limit = false },
        .{ .shape = .keep, .n = 400, .limit = true },
        // Each level answers the projection or the level two before.
        .{ .shape = .fib, .n = 100, .limit = false },
        .{ .shape = .fib, .n = 400, .limit = true },
        // The tree in a record beside a list.
        .{ .shape = .record, .n = 100, .limit = false },
        .{ .shape = .record, .n = 400, .limit = true },
        // A chain of writes of one list.
        .{ .shape = .writes, .n = 400, .limit = false },
        .{ .shape = .writes, .n = 5000, .limit = true },
    };
    var bad = false;
    for (cases) |c| {
        var src: std.ArrayList(u8) = .empty;
        switch (c.shape) {
            .keep => {
                try src.appendSlice(a, tree);
                try src.appendSlice(a, "go : Tree → Int\ngo t0 =\n");
                for (1..c.n + 1) |k| try src.print(a, "    t{d} =\n        case t{d} of\n            Node _ (Just t) →\n                t\n\n            _ →\n                t{d}\n\n", .{ k, k - 1, k - 1 });
                try src.print(a, read_last, .{c.n});
                try src.appendSlice(a, "\n\nmain : Program\nmain = Node.print (String.fromInt (go Leaf))\n");
            },
            .fib => {
                try src.appendSlice(a, tree);
                try src.appendSlice(a, "go : Tree, Tree → Int\ngo t0 t1 =\n");
                for (2..c.n + 1) |k| try src.print(a, "    t{d} =\n        case t{d} of\n            Node _ (Just t) →\n                t\n\n            _ →\n                t{d}\n\n", .{ k, k - 1, k - 2 });
                try src.print(a, read_last, .{c.n});
                try src.appendSlice(a, "\n\nmain : Program\nmain = Node.print (String.fromInt (go Leaf Leaf))\n");
            },
            .record => {
                try src.appendSlice(a, tree);
                try src.appendSlice(a, "type alias R =\n    { t : Tree, xs : List Int }\n\n\ngo : R → Int\ngo r0 =\n");
                for (1..c.n + 1) |k| try src.print(a, "    r{d} =\n        case r{d}.t of\n            Node l (Just t) →\n                {{ t = t, xs = l }}\n\n            _ →\n                r{d}\n\n", .{ k, k - 1, k - 1 });
                try src.print(a, "    List.length (List.push r{d}.xs 1)\n", .{c.n});
                try src.appendSlice(a, "\n\nmain : Program\nmain = Node.print (String.fromInt (go { t = Leaf, xs = [] }))\n");
            },
            .writes => {
                try src.appendSlice(a, "import List\nimport Node exposing (Program)\nimport String\n\n\ngo : Int → Int\ngo n =\n    l0 = [ n ]\n");
                for (1..c.n + 1) |k| try src.print(a, "    l{d} = List.push l{d} {d}\n", .{ k, k - 1, k });
                try src.print(a, "    List.length l{d}\n\n\nmain : Program\nmain = Node.print (String.fromInt (go 1))\n", .{c.n});
            },
        }
        try w.write("Main.beni", src.items);
        const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
            std.debug.print("{s} {d}: the check did not end in 10 s ({s})\n", .{ @tagName(c.shape), c.n, @errorName(err) });
            bad = true;
            continue;
        };
        const ok = if (c.limit) r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, "limit go: the walk") != null else r.exit_code == 0;
        if (!ok) {
            std.debug.print("{s} {d}: wanted {s}; exit {d}:\n{s}\n", .{ @tagName(c.shape), c.n, if (c.limit) "the walk's limit" else "accepted", r.exit_code, r.stderr[0..@min(r.stderr.len, 2000)] });
            bad = true;
        }
    }
    if (bad) return error.TestUnexpectedVerdict;
}

// The review of research report 135: the module's budget is 16 384 units
// for each token, so a module of a few hundred lines that holds a large
// literal earned a budget of seconds that a few declarations then spent
// (360 lines, 3.2 s of an LLVM compiler to the module's limit). No module
// does more than `Check.module_cap` units now (kernel §8). Eighteen chains
// of 400 writes, each accepted alone, do more than it together, and the
// module's tokens would allow more than that. (Eight did until research
// report 145: a write that names a chain of old names is indexed, so each
// chain costs half its units.)
test "ownership v3: no module does more than the most for any module" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var src: std.ArrayList(u8) = .empty;
    try src.appendSlice(a, "import List\nimport Node exposing (Program)\nimport String\n");
    for (0..18) |d| {
        try src.print(a, "\n\ng{d} : Int → Int\ng{d} n =\n    l0 = [ n ]\n", .{ d, d });
        for (1..401) |k| try src.print(a, "    l{d} = List.push l{d} {d}\n", .{ k, k - 1, k });
        try src.appendSlice(a, "    List.length l400\n");
    }
    try src.appendSlice(a, "\n\nmain : Program\nmain = Node.print (String.fromInt (g0 1))\n");
    try w.write("Main.beni", src.items);
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (!(r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, "took more than 134217728 units of work") != null)) {
        std.debug.print("wanted the limit of every module; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr[0..@min(r.stderr.len, 2000)] });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 136: a module earned 16 384 units for each token of its
// source, so a literal earned far more than its walk costs, and the
// functions beside it spent it. Six modules, each with one literal of 3 000
// tuples of numbers, negated numbers and strings on one line and 30
// functions `f p = p` over nested pairs of 4 096 lists, each reached the
// most for any module: 19.7 s at `--jobs=1` on the gates' compiler. A
// literal now earns about what its walk costs, and each declaration spends
// only what its own instructions earn (kernel §8): the functions cost what
// their layouts earn, about linear in them since research report 138, and
// the program is accepted, with no limit.
test "ownership v3: a literal earns what its walk costs, not what its tokens would" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "--jobs=1", "Main.beni" });
    var main: std.ArrayList(u8) = .empty;
    for (0..6) |k| {
        var src: std.ArrayList(u8) = .empty;
        try src.appendSlice(a, "import List\n\n\ntype alias P0 =\n    List Int\n");
        for (1..13) |d| try src.print(a, "\n\ntype alias P{d} =\n    P{d} × P{d}\n", .{ d, d - 1, d - 1 });
        try src.print(a, "\n\npub xs{d} : List (Int × Int × String)\nxs{d} =\n    [ ( 0, -0, \"s\" )", .{ k, k });
        for (1..3000) |i| try src.print(a, ", ( {d}, -{d}, \"s\" )", .{ i, i });
        try src.appendSlice(a, " ]\n");
        for (0..30) |f| try src.print(a, "\n\nf{d} : P12 → P12\nf{d} p =\n    p\n", .{ f, f });
        const name = try std.fmt.allocPrint(a, "M{d}.beni", .{k});
        try w.write(name, src.items);
        try args.append(a, name);
        try main.print(a, "import M{d}\n", .{k});
    }
    try main.appendSlice(a, "import List\nimport Node exposing (Program)\nimport String\n\n\nmain : Program\nmain = Node.print (String.fromInt (List.length M0.xs0))\n");
    try w.write("Main.beni", main.items);
    const r = w.runWith(args.items, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr[0..@min(r.stderr.len, 3000)] });
        return error.TestUnexpectedVerdict;
    }
}

// The reviews of research report 136: a list whose rows are literal lists
// but one, a name, was no literal, so it earned nothing for the pairs of
// its rows' cells that the walk tests, and 1 400 rows passed the module's
// budget; and so did 8 groups of 250 rows, each headed by the name. A
// construction earns the pairs of the literal cells in it now, at any
// depth, whether or not it is a literal itself (kernel §8).
test "ownership v3: a table of literal rows beside a name is accepted" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    for ([_][2]usize{ .{ 1, 1400 }, .{ 8, 250 } }) |shape| {
        const groups = shape[0];
        var src: std.ArrayList(u8) = .empty;
        try src.appendSlice(a, "import List\nimport Node exposing (Program)\nimport String\n\n\nfirst : List Int\nfirst =\n    [ 0, 0 ]\n\n\n");
        try src.appendSlice(a, if (groups == 1) "table : List (List Int)\ntable =\n" else "table : List (List (List Int))\ntable =\n");
        // One group: `[ first, … ]`; more: `[ [ first, … ], [ first, … ] ]`.
        const pad = if (groups == 1) "    " else "      ";
        for (0..groups) |g| {
            try src.appendSlice(a, if (groups == 1) "    [ first\n" else if (g == 0) "    [ [ first\n" else "    , [ first\n");
            for (0..shape[1]) |i| try src.print(a, "{s}, [ {d}, {d} ]\n", .{ pad, i, i + 1 });
            try src.print(a, "{s}]\n", .{pad});
        }
        if (groups != 1) try src.appendSlice(a, "    ]\n");
        try src.appendSlice(a, "\n\nmain : Program\nmain =\n    Node.print (String.fromInt (List.length table))\n");
        try w.write("Main.beni", src.items);
        const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "--jobs=1", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
            std.debug.print("{d} groups: the check did not end in 10 s ({s})\n", .{ groups, @errorName(err) });
            return err;
        };
        if (r.exit_code != 0) {
            std.debug.print("{d} groups: wanted the table accepted; exit {d}:\n{s}\n", .{ groups, r.exit_code, r.stderr[0..@min(r.stderr.len, 2000)] });
            return error.TestUnexpectedVerdict;
        }
    }
}

// Research report 138: the duplicate test of a value tested each pair of its
// locations, so `f p = p` over nested pairs of 4 096 lists did 8.4 million
// pairs for 4 instructions, and a list of 8 such values tested each pair of
// its parts' cells. The test groups the cells by their root and entry now,
// about linear in them (`Frame.runsShare`), with the same answers: 20 such
// functions and 5 such lists are accepted, with no limit.
test "ownership v3: the duplicate test of a value is linear in its cells" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var src: std.ArrayList(u8) = .empty;
    try src.appendSlice(a, "import List\n\n\ntype alias P0 =\n    List Int\n");
    for (1..13) |d| try src.print(a, "\n\ntype alias P{d} =\n    P{d} × P{d}\n", .{ d, d - 1, d - 1 });
    for (0..20) |f| try src.print(a, "\n\npub f{d} : P12 → P12\nf{d} p =\n    p\n", .{ f, f });
    for (0..5) |g| try src.print(a, "\n\npub g{d} : P11 → List P11\ng{d} p =\n    [ p, p, p, p, p, p, p, p ]\n", .{ g, g });
    try w.write("A.beni", src.items);
    try w.write("Main.beni", "import A\nimport Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.print \"ok\"\n");
    const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "--jobs=1", "Main.beni", "A.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the module accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr[0..@min(r.stderr.len, 2000)] });
        return error.TestUnexpectedVerdict;
    }
}

// Research report 138: a local function's contract from an earlier round of
// its declaration's group started the rounds of the next as a finished
// contract, so the cells of its own recursive call had new names in each
// round, and `chunks` (from `tests/corpus/run/TailModConsBranches`) never
// settled: 66 walks and the limit. That contract is a draft while the rounds
// run (`Frame.solveCodes`), and the group settles.
test "ownership v3: a group whose local function calls itself settles" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import List
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\chunks : List Int, Int → List (List Int)
        \\chunks xs n =
        \\    case xs of
        \\        [] →
        \\            []
        \\
        \\        _ →
        \\            first k ys =
        \\                if k ≤ 0 then
        \\                    []
        \\                else
        \\                    case ys of
        \\                        [] →
        \\                            []
        \\
        \\                        [ y, …rest ] →
        \\                            [ y, …first (k - 1) rest ]
        \\            [ first n xs, …chunks (List.drop xs n) n ]
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (List.length (chunks [ 1, 2, 3, 4, 5 ] 2)))
        \\
    );
    const d = w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the dump did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (std.mem.indexOf(u8, d.stdout, "did not settle") != null or std.mem.indexOf(u8, d.stdout, "summary chunks:") == null) {
        std.debug.print("wanted chunks settled, with a contract:\n{s}\n", .{d.stdout[0..@min(d.stdout.len, 2000)]});
        return error.TestUnexpectedVerdict;
    }
}

// A group that has not settled after 64 rounds is a limit of that group
// only (kernel §3.3 item 9): no member has a contract, and the module goes
// on. A declaration past its budget is another limit: it stops its module,
// which walks no other declaration and publishes no contract (kernel §8).
// So the bound of 64 keeps the limit of a slow group small. PR #2739 took
// the bound away; a function that hands 300 lists on, one place round, then
// worked until its budget ended, and every other verdict and contract of its
// module went with it (the review of that PR, #2513). The two programs
// hold that the rest of the module is judged: a write of another
// declaration of the module, and the writes of an app through two other
// functions of a module that it imports.
test "ownership v3: a group that does not settle is a limit of the group, not of its module" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const n = 300;
    var r: std.ArrayList(u8) = .empty;
    try r.appendSlice(a, "r : ");
    for (0..n) |k| try r.appendSlice(a, if (k == 0) "List Int" else " × List Int");
    try r.appendSlice(a, ", Int → List Int\nr ( ");
    for (0..n) |k| try r.print(a, "{s}a{d}", .{ if (k == 0) "" else ", ", k });
    try r.print(a, " ) k = if k == 0 then a0 else r ( a{d}", .{n - 1});
    for (0..n - 1) |k| try r.print(a, ", a{d}", .{k});
    try r.appendSlice(a, " ) (k - 1)\n");

    // One module: `other` is no member of the group.
    try w.write("Main.beni", try std.fmt.allocPrint(a,
        \\import Node
        \\
        \\
        \\{s}
        \\
        \\other : Int → Int
        \\other k =
        \\    xs = [ 1, 2 ]
        \\    ys = List.push xs k
        \\    List.length ys
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (other 5))
        \\
    , .{r.items}));
    const one = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    for ([_][]const u8{ "limit r: the group did not settle", "List.push xs: accepted fresh" }) |line| if (std.mem.indexOf(u8, one.stdout, line) == null) {
        std.debug.print("one module: wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, one.exit_code, one.stdout[0..@min(one.stdout.len, 3000)], one.stderr });
        return error.TestUnexpectedVerdict;
    };

    // Two modules: the app calls `mk` and `add` of `Lib`, and never `r`.
    try w.write("Lib.beni", try std.fmt.allocPrint(a,
        \\pub {s}
        \\
        \\pub mk : Int → List Int
        \\mk k = [ k, k + 1 ]
        \\
        \\
        \\pub add : List Int, Int → List Int
        \\add xs k = List.push xs k
        \\
    , .{r.items}));
    try w.write("Main.beni",
        \\import Lib
        \\import Node
        \\
        \\
        \\go : Int → Int
        \\go k =
        \\    l = List.push (Lib.mk k) 9
        \\    m = Lib.add [ 1, 2 ] k
        \\    List.length l + List.length m
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (go 3))
        \\
    );
    const two = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "--root=.", "." }, .{ .raw_diagnostics = true });
    for ([_][]const u8{ "limit r: the group did not settle", "List.push xs: accepted param", "List.push <call Lib.mk>: accepted call", "call Lib.add <literal>: accepted fresh" }) |line| if (std.mem.indexOf(u8, two.stdout, line) == null) {
        std.debug.print("two modules: wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, two.exit_code, two.stdout[0..@min(two.stdout.len, 3000)], two.stderr });
        return error.TestUnexpectedVerdict;
    };
}

/// A record of `n` lists and a function `go` that pushes onto each field
/// of its parameter, each push bound to a local; `tail` is the last line of
/// `go` (#2534).
fn pushesOntoParameter(a: std.mem.Allocator, n: u32, tail: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype alias R =\n");
    for (0..n) |i| try out.print(a, "    f{d} : List Int\n", .{i});
    try out.print(a, "\n\ntotal : R → Int\ntotal r = List.length r.f0 + List.length r.f{d}\n\n\ngo : R → Int\ngo r =\n", .{n - 1});
    for (0..n) |i| try out.print(a, "    a{d} = List.push r.f{d} {d}\n", .{ i, i, i });
    try out.print(a, "    {s}\n\n\nmain : Node.Program\nmain = Node.print \"t\"\n", .{tail});
    return out.items;
}

test "ownership v3: a function that writes 1 000 parts of a parameter is judged" {
    // `go` pushes onto each of the 1 000 list fields of its parameter. Each
    // push is tested against the later reads of the other fields: 999 000
    // pairs of a write and a later read, two steps and more for each, 68.6
    // million units where one declaration may do 33.5 million (#2534). A
    // later read of a part of a parameter is settled by the test of the
    // write's atoms of that parameter, with no walk (kernel §8): 12 units
    // and that test, and 8 more for the entry of a masked read. The walk
    // needs 20.7 million units.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try pushesOntoParameter(w.arena.allocator(), 1000, "List.length a0"));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 1000: accepted 1000 (fresh 0, call 0, param 1000,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 1000: accepted 1000 (fresh 0, call 0, param 1000,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a later read of a part of a parameter that reaches a write refuses it" {
    // The pairs that the rule above settles have two answers. `go` reads
    // `r.f5` again after its push, and hands `r` to `total`, which reads
    // `r.f0` and `r.f63`: those three pushes are refused for the later
    // read, and the 61 others are accepted.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try pushesOntoParameter(w.arena.allocator(), 64, "List.length a0 + List.length r.f5 + total r"));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    const want = [_][]const u8{
        "77:10 List.push r.f0: rejected later-use: it is read again at 141:41 (<call Main.total>)",
        "78:10 List.push r.f1: accepted param",
        "82:10 List.push r.f5: rejected later-use: it is read again at 141:22 (<call List.length>)",
        "139:11 List.push r.f62: accepted param",
        "140:11 List.push r.f63: rejected later-use: it is read again at 141:41 (<call Main.total>)",
        "total 64: accepted 61 (fresh 0, call 0, param 61,",
    };
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout[0..@min(r.stdout.len, 4000)], r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

test "ownership v3: 80 records of 30 fields, each written by a helper, are judged" {
    // The second shape of #2534: `upd` updates each of the 80 records of
    // its parameter with `bump`, which writes each of their 30 fields. Each
    // of the 4 800 writes of those calls is tested against the later reads
    // of the other records, parts of the parameter. The walk of `upd`
    // needed 35.1 million units and needs 26.0 million.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const n = 80;
    var src: std.ArrayList(u8) = .empty;
    try src.appendSlice(a, "import Node\n\n\ntype alias In =\n");
    for (0..30) |j| try src.print(a, "    g{d} : Int\n", .{j});
    try src.appendSlice(a, "\n\ntype alias Out =\n");
    for (0..n) |i| try src.print(a, "    r{d} : In\n", .{i});
    try src.appendSlice(a, "\n\nmk : Int → In\nmk k =\n");
    for (0..30) |j| try src.print(a, "    {s} g{d} = k\n", .{ if (j == 0) "{" else ",", j });
    try src.appendSlice(a, "    }\n\n\nbump : In → In\nbump i =\n    { i\n");
    for (0..30) |j| try src.print(a, "        {s} g{d} = i.g{d} + 1\n", .{ if (j == 0) "|" else ",", j, j });
    try src.appendSlice(a, "    }\n\n\nstart : Int → Out\nstart k =\n");
    for (0..n) |i| try src.print(a, "    {s} r{d} = mk k\n", .{ if (i == 0) "{" else ",", i });
    try src.appendSlice(a, "    }\n\n\nupd : Out → Out\nupd o =\n    { o\n");
    for (0..n) |i| try src.print(a, "        {s} r{d} = bump o.r{d}\n", .{ if (i == 0) "|" else ",", i, i });
    try src.appendSlice(a, "    }\n\n\nmain : Node.Program\nmain = Node.print (String.fromInt (upd (start 1)).r0.g0)\n");
    try w.write("Main.beni", src.items);
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 4882: accepted 4882 (fresh 0, call 2480, param 2402,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 4882: accepted 4882 (fresh 0, call 2480, param 2402,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: each entry of a masked later read counts against the budget" {
    // `h` pushes onto 120 list fields of its parameter and then hands the
    // parameter 25 times to `g`, which reads 1 000 other fields: each of
    // the 3 000 pairs of a push and such a call is a masked later read of
    // 2 000 entries, 6 million tests. The pair is settled with no walk
    // (kernel §8), and each entry that it tests is 8 units and the test:
    // 70.7 million units, where one declaration may do 33.5 million. With
    // no price for an entry the walk counted 22 million, and a module of such
    // functions spent its cap in 3 times the time that the cap is sized for
    // (the review of PR #2754).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var src: std.ArrayList(u8) = .empty;
    try src.appendSlice(a, "import Node\n\n\ntype alias R =\n");
    for (0..1000) |i| try src.print(a, "    f{d} : List Int\n", .{i});
    for (0..120) |j| try src.print(a, "    z{d} : List Int\n", .{j});
    try src.appendSlice(a, "\n\ng : R → Int\ng r =\n    List.length r.f0");
    for (1..1000) |i| try src.print(a, "\n        + List.length r.f{d}", .{i});
    try src.appendSlice(a, "\n\n\nh : R → Int\nh r =\n");
    for (0..120) |j| try src.print(a, "    a{d} = List.push r.z{d} {d}\n", .{ j, j, j });
    for (0..25) |j| try src.print(a, "    s{d} = g r\n", .{j});
    try src.appendSlice(a, "    List.length a0 + s0 + s24\n\n\nmain : Node.Program\nmain = Node.print \"m\"\n");
    try w.write("Main.beni", src.items);
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (std.mem.indexOf(u8, r.stdout, "limits 1") == null or std.mem.indexOf(u8, r.stdout, "cause limit") == null) {
        std.debug.print("wanted `limits 1` (the walk of `h` passes its budget); exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a later read of a part of a made record reaches a write through the part's run" {
    // `mk` puts its three lists in a record of 40, so `r` is a root that
    // `go` made, with a list of its runs (more than 32 entries) and a run
    // for each of `f0`, `f1` and `f2`. After the push onto `xs`, `go` reads
    // `r.f2` (no cell of `xs`; this first test makes the list of the root's
    // runs) and then `r.f0`, which is `xs`. That pair is not settled by the
    // facts of the root, because its runs are no old names (kernel §8), and
    // the read of the part tests the run of its own entry, taken from the
    // part's map and not from a scan of the list: the push is refused. The
    // push onto `ys` is tested against both reads, by the map, and is
    // accepted.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var src: std.ArrayList(u8) = .empty;
    try src.appendSlice(a, "import Node\n\n\ntype alias R =\n");
    for (0..40) |i| try src.print(a, "    f{d} : List Int\n", .{i});
    try src.appendSlice(a, "\n\nmk : List Int, List Int, List Int → R\nmk xs ys zs =\n    { f0 = xs\n    , f1 = ys\n    , f2 = zs\n");
    for (3..40) |i| try src.print(a, "    , f{d} = [ {d} ]\n", .{ i, i });
    try src.appendSlice(a,
        \\    }
        \\
        \\
        \\go : List Int, List Int, List Int → Int
        \\go xs ys zs =
        \\    r = mk xs ys zs
        \\    p = List.push xs 1
        \\    q = List.push ys 2
        \\    List.length r.f2 + List.length r.f0 + List.length p + List.length q
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (go [ 1 ] [ 2 ] [ 3 ]))
        \\
    );
    try w.write("Main.beni", src.items);
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    const want = [_][]const u8{
        "95:9 List.push xs: rejected later-use: it is read again at 97:24 (<call List.length>)",
        "96:9 List.push ys: accepted param",
        "total 4: accepted 3 (fresh 2, call 0, param 1,",
    };
    for (want) |line| if (std.mem.indexOf(u8, r.stdout, line) == null) {
        std.debug.print("wanted `{s}`; exit {d}:\n{s}{s}\n", .{ line, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    };
}

test "ownership v3: a record of 600 lists, each pushed by one update, is judged" {
    // The first shape of #2534. The function that pushes reads each field
    // of its parameter after the pushes of the fields before it (the rule
    // of the settled pair: its walk needs 20.7 million units, where one
    // declaration may do 33.5 million). Its caller reads one field of the
    // result after each of the
    // 1 199 writes of the call: each such read tested the runs of that
    // field by a scan of the list of the 1 200 runs of the record, and the
    // caller passed its budget. A part reads the runs of its own entries by
    // its map now (kernel §8): with the first rule alone this is `limit
    // main`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try recordOfLists(w.arena.allocator(), 600));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 1801: accepted 1801 (fresh 0, call 1200, param 601,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 1801: accepted 1801 (fresh 0, call 1200, param 601,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a loop over a chain of 26 states is judged" {
    // #2567. The answer of `loop` can be its input after 0, 1, 2, … steps, so
    // each round of its group learns one more constructor: 27 rounds, each
    // with a larger draft contract. Each round tests the answer for one cell
    // in two of its 26 runs two times, and each test cost a unit for each
    // pair of atoms of one root and entry, though none could be one cell:
    // one test has a selection in which no run is selected, and in the
    // other each run is an entry of the recursive call's result, which
    // holds each cell once. Those pairs are left out now (kernel §8): the
    // walks of `loop` need 1.39 million units of the 1.66 million that it
    // may do. Before, they needed 1.75 million, and the module was a limit.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try chainOfStates(w.arena.allocator(), 26, 1));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 104: accepted 104 (fresh 26, call 0, param 78,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 104: accepted 104 (fresh 26, call 0, param 78,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a walk that holds many items is judged as before where the result of a call copies the write loop's read" {
    // The adversarial review of #2850. `h` hands 20 new records of 60 lists
    // to `touch`, which pushes onto each field and answers a number: the
    // write loop of each call keeps what it read of each field for the
    // call's result, and that result reads none of it. Each kept read is
    // its atoms and one entry of the memo, held with no unit. Then `h`
    // binds 381 empty lists of a type of 2 000 locations. Under the bound
    // of held items before #2847 (no more items than the walk's units and
    // 2^20) that was the most that this program could hold, and the 1 200
    // entries of the kept reads made the walk a limit in the first form of
    // #2850. The bound is in bytes now (kernel §8, *What a walk holds has a
    // bound of its own*), and the walk holds about 10 MB of it. It is
    // judged, as before #2850.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try wideListsAfterPipe(w.arena.allocator(), 60, 0, 0, 381, 600, 20));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 1321: accepted 1321 (fresh 0, call 1200, param 121,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 1321: accepted 1321 (fresh 0, call 1200, param 121,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a part that its root does not name is read again for the result of a call that writes it" {
    // The adversarial review of #2850. The write loop of a call keeps what
    // it read of an argument for the call's result, where the argument is a
    // part of a root, and the result's first read counts a copy: 1 unit and
    // its atoms. One read is not kept: a part with a location that its
    // root's layout does not name gives each entry of the root for one unit
    // an entry, so the arithmetic that puts a copy under a read does not
    // hold for it by construction. Here the root is a record of 40 cells
    // and of a value whose type is recursive at another type; the two lists
    // that `run` hands to `grow` are below the level where the record's
    // layout stops, and the read of each gives 245 atoms and more for a
    // root of 123 entries. The result reads again, as before #2850, and
    // the verdicts are the ones before #2850. This is the fixture of that
    // path on a wide root. It is not the fixture of a fault: in this
    // program each atom is an atom of a run, which a read counts, so a copy
    // would count less than the read here too (measured: 310 units less in
    // the walk of `run`), and no program was found where it counts more.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try wideRootWithUnnamedPart(w.arena.allocator(), 40));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 3: accepted 1 (fresh 0, call 0, param 1, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 2\ncause unknown 2\n") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 3: accepted 1 (…), pending 0, rejected 2`, `cause unknown 2` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a loop over a chain of 29 states of one list is judged" {
    // #2850. Each round of the group of `loop` walks its body again, and the
    // part of a round that is the same in each round is the reads of the
    // operands of its two calls: each test of a call reads each location of
    // an operand by itself. The call's write loop and the call's result read
    // the same entry of the same argument; where the argument is a part of
    // a root, the result copies what the write loop read now (kernel §8).
    // The walks of `loop` need 1 607 084 units of the 1 659 136 that it may
    // do. Before, they passed the budget, and the module was a limit. The
    // test had a chain of 24 states of two lists first (1 659 334 units of
    // 1 671 296): the thinning of the readings of a run (`uniqueThin`,
    // #2965) added about 4 % to each of its later rounds, and that chain is
    // a limit again. Measured on 2026-12-17 with one list: 28 states are
    // judged before and after #2850, 29 are a limit before and judged
    // after, and 30 are a limit before and after.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try chainOfStates(w.arena.allocator(), 29, 1));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 116: accepted 116 (fresh 29, call 0, param 87,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 116: accepted 116 (fresh 29, call 0, param 87,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: one cell in two fields is found among the other atoms of a group" {
    // The adversarial review of #2845. `use` builds a record from the fields
    // of two results of calls, `s` and `u`, where `u` is `s` turned by one
    // place: each of the two holds each cell once, but one cell of `r` can be
    // at a field read through `s` and at a field read through `u`. The set
    // has 112 atoms, so `runsShare` tests it. In a group, the atoms that were
    // read last through `s` are the part atoms, and an atom of `s` at a new
    // field skips them (kernel §8); the atoms read through `u` are the
    // group's other atoms, and it must be compared with them. A change that
    // takes those for part atoms too accepts both writes of `grow`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var src = try turnedRecords(a, 16, 7);
    try src.appendSlice(a, "\n\nturn : R → R\nturn r = ");
    try recordFrom(&src, a, 16, "r.f", 1);
    try src.appendSlice(a,
        \\
        \\
        \\
        \\use : R, Int → R
        \\use r k =
        \\    s = rot r k
        \\    u = turn s
        \\    { f0 = s.f0, f1 = s.f6, f2 = s.f4, f3 = s.f2, f4 = u.f4, f5 = s.f13, f6 = s.f9, f7 = u.f6, f8 = u.f14, f9 = s.f8, f10 = s.f10, f11 = u.f8, f12 = s.f11, f13 = s.f12, f14 = s.f3, f15 = u.f0 }
        \\
        \\
        \\grow : R, Int → R
        \\grow r n = if n ≤ 0 then r else grow { r | f6 = List.push r.f6 n, f11 = List.push r.f11 (n + 10) } (n - 1)
        \\
        \\
        \\main : Node.Program
        \\main =
        \\    r1 = use
    );
    try src.appendSlice(a, " ");
    try recordOfNew(&src, a, 16);
    try src.appendSlice(a, " 7\n    r2 = grow r1 3\n    Node.print (ints r2.f6 ++ \" ; \" ++ ints r2.f11)\n");
    try expectVerdicts(&w, src.items, &.{
        "call Main.grow r1.f11: rejected disjoint: another operand of the same operation reaches it",
        "call Main.grow r1.f6: rejected disjoint: another operand of the same operation reaches it",
    });
}

test "ownership v3: one cell in two fields is found where a run with an answer of a function parameter is selected" {
    // The adversarial review of #2845. The result of `ap` holds an answer of
    // its function parameter at two fields, and the fields of `rot`'s result
    // at the others. The callee's claim covers the pairs of its own sources;
    // the caller tests each pair with an answer (kernel §4.4), by a
    // selection of the runs, in a set of 72 atoms. A selection with no
    // selected run answers no at once (kernel §8); one with a selected run
    // must be tested. A change that answers no for each selection accepts
    // both writes of `grow`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var src = try turnedRecords(a, 9, 8);
    try src.appendSlice(a,
        \\
        \\
        \\ap : R, (List Int, List Int → List Int) → R
        \\ap r g = { f0 = g r.f0 r.f1, f1 = r.f1, f2 = r.f2, f3 = r.f3, f4 = r.f4, f5 = g r.f5 r.f6, f6 = r.f6, f7 = r.f7, f8 = r.f8 }
        \\
        \\
        \\use : R, Int → R
        \\use r k =
        \\    s0 = rot r k
        \\    z = [ 7 ]
        \\    s = ap s0 λx y → z
        \\    s
        \\
        \\
        \\grow : R, Int → R
        \\grow r n = if n ≤ 0 then r else grow { r | f1 = List.push r.f1 n, f4 = List.push r.f4 (n + 10) } (n - 1)
        \\
        \\
        \\main : Node.Program
        \\main =
        \\    r0 =
    );
    try src.appendSlice(a, " ");
    try recordOfNew(&src, a, 9);
    try src.appendSlice(a, "\n    r1 = use r0 8\n    r2 = grow r1 3\n    Node.print (ints r2.f1 ++ \" ; \" ++ ints r2.f4)\n");
    try expectVerdicts(&w, src.items, &.{
        "call Main.grow r1.f1: rejected disjoint: another operand of the same operation reaches it",
        "call Main.grow r1.f4: rejected disjoint: another operand of the same operation reaches it",
    });
}

test "ownership v3: one cell in two fields is found where two atoms were read through one entry of a root" {
    // The adversarial review of #2845. The function that `ap` calls answers
    // a field of `s0`, so the result of `ap` can hold one cell of `s0` at its
    // first field and at the field that it came from: two atoms that were
    // read last through one entry of `s0`. An atom skips the part atoms of
    // its group only where none of them has its entry (kernel §8). A change
    // that skips them at each entry accepts the writes of `growPat`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var src = try turnedRecords(a, 9, 9);
    try src.appendSlice(a,
        \\
        \\
        \\ap : R, (List Int → List Int) → R
        \\ap r g = { f0 = g r.f0, f1 = r.f1, f2 = r.f2, f3 = r.f3, f4 = r.f4, f5 = r.f5, f6 = r.f6, f7 = r.f7, f8 = r.f8 }
        \\
        \\
        \\use : R, Int → R
        \\use r k =
        \\    s0 = rot r k
        \\    z = s0.f6
        \\    s = ap s0 λx → z
        \\    s
        \\
        \\
        \\growPat : R → R
        \\growPat r =
        \\    case r of
        \\        { f0, f1, f2, f3, f4, f5, f6, f7, f8 } →
        \\            { f0 = List.push f0 500, f1 = List.push f1 501, f2 = List.push f2 502, f3 = List.push f3 503, f4 = List.push f4 504, f5 = List.push f5 505, f6 = List.push f6 506, f7 = List.push f7 507, f8 = List.push f8 508 }
        \\
        \\
        \\main : Node.Program
        \\main =
        \\    r0 =
    );
    try src.appendSlice(a, " ");
    try recordOfNew(&src, a, 9);
    try src.appendSlice(a, "\n    r1 = use r0 0\n    r2 = growPat r1\n    Node.print (ints r2.f0 ++ \" ; \" ++ ints r2.f6)\n");
    try expectVerdicts(&w, src.items, &.{
        "call Main.growPat r1.f0: rejected disjoint: another operand of the same operation reaches it",
        "call Main.growPat r1.f6: rejected disjoint: another operand of the same operation reaches it",
    });
}

test "ownership v3: a record of 230 lists through 10 calls in a pipe is judged" {
    // #2746. `go` hands a new record through ten calls of `step`, which
    // pushes onto each field, with no name for a version. Its walk reads the
    // leaves of each location of the record many times, and each read of a
    // location counted two calls: `leaves` counted one and handed the read
    // to `leavesOwn`, which counted one more. The walk passed the 2.48
    // million units that the pipe earns, and the module was a limit; the
    // same chain with a name for each version earns more and was judged. A
    // read of one location is one call now (kernel §8): the walk needs 2.20
    // million units.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try listsThroughCalls(w.arena.allocator(), 230, 10));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 4831: accepted 4831 (fresh 0, call 4600, param 231,") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 4831: accepted 4831 (fresh 0, call 4600, param 231,` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: what a reader holds is trimmed by the read that makes it, and the walk is judged" {
    // The adversarial review of #2847. The bytes that a walk holds never
    // get smaller, and a safe build tests that for each store of a frame
    // (kernel §9, `Frame.heldGrew`). One store did get shorter: the list of
    // what the readers of a frame hold is the list that a walk of values
    // appends to, and that walk removes the repeats of its own atoms at its
    // end. Here the walk keeps 67 200 bytes at once for the 1 400 lists of
    // two cells, which is a test of the bound while the list still has the
    // repeats of `c2`; the next test found it shorter, and the compiler of
    // the gates stopped. That list counts at the largest length that it has
    // at a moment of the count now, as the list of atoms does. The program
    // is judged, as before #2847.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try readerBehindJoins(w.arena.allocator(), 700));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 0: accepted 0 (fresh 0, call 0, param 0, callback-param 0, once 0, entry 0; assumed 0), pending 0, rejected 0") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 0: … pending 0, rejected 0` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr[0..@min(r.stderr.len, 800)] });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: a walk that holds many items is judged as before where a read of a location counts one call" {
    // The adversarial review of #2746. Before #2847 a walk could hold no
    // more items than the units that it had counted and 2^20, tested at
    // each 512th call. Each of the 600 empty lists of `h` is a root with an
    // entry for each of the 2 000 locations of its type, for one call: 2.4
    // million items in all. The read of one location's leaves counts one
    // call for the budget now, not two, so `h` counts fewer units, and with
    // that bound the walk had less room and its test ran at other calls.
    // The bound of what a walk holds is 2^28 bytes now, one number for each
    // walk (kernel §8, *What a walk holds has a bound of its own*): it does
    // not read the units, and the 600 lists are 14 MB of it. Both programs
    // are judged, as before #2746. In the first, the chain is large (230
    // lists, 8 calls) and the walk lost half of its units. In the second,
    // the chain is small and only the calls at which the old test ran
    // moved.
    const cases = [_]struct { nw: u32, calls: u32, pad: u32, lists: u32, more: u32, want: []const u8 }{
        .{ .nw = 230, .calls = 8, .pad = 0, .lists = 600, .more = 600, .want = "total 3911: accepted 3911 (fresh 0, call 3680, param 231," },
        .{ .nw = 6, .calls = 3, .pad = 224, .lists = 600, .more = 0, .want = "total 43: accepted 43 (fresh 0, call 36, param 7," },
    };
    for (cases) |c| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try w.write("Main.beni", try wideListsAfterPipe(w.arena.allocator(), c.nw, c.calls, c.pad, c.lists, c.more, 0));
        const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true });
        if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, c.want) == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
            std.debug.print("{d} lists through {d} calls: wanted `{s}` and no limit; exit {d}:\n{s}{s}\n", .{ c.nw, c.calls, c.want, r.exit_code, r.stdout, r.stderr });
            return error.TestUnexpectedVerdict;
        }
    }
}

test "ownership v3: a comparison of two constants of a type whose platform module passed a limit is accepted" {
    // The adversarial review of #2743. `Big`, a module of the platform, has
    // a type of more than 4 096 locations: it passes the layout limit,
    // which is no error for a module that is not the application's, and it
    // publishes no fact of its derived methods. `Red < Green` in the
    // application then reads the fallback of `Mod.edgeEffect` for a derived
    // method with no fact. That fallback says that the code can host a
    // writer, and not that it can park its fiber (`runs_on`): a derived
    // method calls only `eq` and `compare`, which may not suspend. With
    // `runs_on` there, this build was refused ("a call that can leave this
    // fiber masked or under a scheduler of its own").
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    try w.write("beni.json",
        \\{ "name": "app", "build": { "platform": "plat", "paths": ["src"], "out": "out" } }
        \\
    );
    try w.write("plat/beni.json",
        \\{ "platform": true, "name": "plat", "program": "Base.Program", "runtime": "run.js" }
        \\
    );
    try w.write("plat/Base.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
    );
    try w.write("plat/Base.js", "export const say = (line) => ({ text: line });\n");
    try w.write("plat/run.js", "import process from \"node:process\";\n\nexport const run = (program) => {\n  process.stdout.write(program.text + \"\\n\");\n};\n");
    var big: std.ArrayList(u8) = .empty;
    try big.appendSlice(a, "pub type Color\n    = Red\n    | Green\n    | Blue\n\n\npub type D0\n    = D0 (List Int)\n");
    for (1..14) |i| try big.print(a, "\n\npub type D{d}\n    = D{d} D{d} D{d}\n", .{ i, i, i - 1, i - 1 });
    try big.appendSlice(a, "\n\npub size : D13 → Int\nsize d =\n    case d of\n        D13 x _ →\n            sizeOf x\n\n\nsizeOf : D12 → Int\nsizeOf _ = 1\n");
    try w.write("plat/Big.beni", big.items);
    try w.write("src/Main.beni",
        \\import Base
        \\import Big exposing (Green, Red)
        \\
        \\
        \\main : Base.Program
        \\main = Base.say (if Red < Green then "lt" else "ge")
        \\
    );
    const r = try w.runWith(&.{ "build", "--ownership=v3", "--ownership-everywhere", "--lists-in-place", "--no-cache", "--out=out" }, .{ .raw_diagnostics = true });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stderr, "is refused") != null) {
        std.debug.print("wanted a build with no refusal; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

// Research reports 136 and 138: a module's budget was pooled, so what one
// declaration earned another could spend. Each declaration spends only what
// its own instructions earn now (kernel §8), and a function that holds a
// list of 45 references and answers nested pairs of 4 096 lists costs about
// what its layouts earn: two modules of 30 such functions are accepted,
// with no limit. On `a982e4641d` each module reached its budget.
test "ownership v3: a declaration spends what its own instructions earn" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    var args: std.ArrayList([]const u8) = .empty;
    try args.appendSlice(a, &.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "--jobs=1", "Main.beni" });
    var main: std.ArrayList(u8) = .empty;
    for (0..2) |k| {
        var src: std.ArrayList(u8) = .empty;
        try src.appendSlice(a, "import List\n\n\ntype alias P0 =\n    List Int\n");
        for (1..13) |d| try src.print(a, "\n\ntype alias P{d} =\n    P{d} × P{d}\n", .{ d, d - 1, d - 1 });
        for (0..30) |f| {
            try src.print(a, "\n\npub f{d} : P12, Int → P12\nf{d} p k =\n    xs = [ k", .{ f, f });
            for (1..45) |_| try src.appendSlice(a, ", k");
            try src.appendSlice(a, " ]\n    p\n");
        }
        const name = try std.fmt.allocPrint(a, "M{d}.beni", .{k});
        try w.write(name, src.items);
        try args.append(a, name);
        try main.print(a, "import M{d}\n", .{k});
    }
    try main.appendSlice(a, "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.print \"ok\"\n");
    try w.write("Main.beni", main.items);
    const r = w.runWith(args.items, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
        return err;
    };
    if (r.exit_code != 0) {
        std.debug.print("wanted the program accepted; exit {d}:\n{s}\n", .{ r.exit_code, r.stderr[0..@min(r.stderr.len, 3000)] });
        return error.TestUnexpectedVerdict;
    }
}

// The review of research report 135: a module past its budget published
// the contracts of the declarations walked before the one that passed it,
// so whether an importer's write was accepted depended on the order of the
// module's declarations. The module publishes no contract now (kernel §8).
// The heavy declaration is a literal list nested 200 deep, whose location
// table passes the module's budget (research report 138).
test "ownership v3: a module past its budget publishes no contract, in any order" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    const types = "import List\n";
    const len = "\n\npub len : List Int → Int\nlen l =\n    List.length l\n";
    var heavy: std.ArrayList(u8) = .empty;
    try heavy.appendSlice(a, "\n\nheavy : ");
    for (0..200) |_| try heavy.appendSlice(a, "List (");
    try heavy.appendSlice(a, "Int");
    for (0..200) |_| try heavy.appendSlice(a, ")");
    try heavy.appendSlice(a, "\nheavy =\n    ");
    for (0..200) |_| try heavy.appendSlice(a, "[ ");
    try heavy.appendSlice(a, "0");
    for (0..200) |_| try heavy.appendSlice(a, " ]");
    try heavy.appendSlice(a, "\n");
    try w.write("Main.beni", "import A\nimport List\nimport Node exposing (Program)\nimport String\n\n\ngo : Int → Int\ngo n =\n    l = [ n ]\n    k = A.len l\n    List.length (List.push l k)\n\n\nmain : Program\nmain = Node.print (String.fromInt (go 1))\n");
    var bad = false;
    for ([_]bool{ true, false }) |len_first| {
        const src = if (len_first) try std.mem.concat(a, u8, &.{ types, len, heavy.items }) else try std.mem.concat(a, u8, &.{ types, heavy.items, len });
        try w.write("A.beni", src);
        const r = w.runWith(&.{ "check", "--ownership=v3", "--ownership-everywhere", "--no-cache", "--platform=node", "Main.beni", "A.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
            std.debug.print("the check did not end in 10 s ({s})\n", .{@errorName(err)});
            return err;
        };
        const limit = std.mem.indexOf(u8, r.stderr, "limit heavy: the walks of the module took more than") != null;
        const refused = std.mem.indexOf(u8, r.stderr, "List.push l is refused") != null;
        if (!(r.exit_code == 1 and limit and refused)) {
            std.debug.print("len {s}: wanted A's limit and the push refused; exit {d}:\n{s}\n", .{ if (len_first) "first" else "last", r.exit_code, r.stderr[0..@min(r.stderr.len, 2000)] });
            bad = true;
        }
        // The dump prints the contracts the module publishes: none of a walk.
        const d = w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--platform=node", "A.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
            std.debug.print("the dump did not end in 10 s ({s})\n", .{@errorName(err)});
            return err;
        };
        if (std.mem.indexOf(u8, d.stdout, "took more than") == null or std.mem.indexOf(u8, d.stdout, "summary len") != null) {
            std.debug.print("len {s}: the dump prints a contract that the module does not publish:\n{s}\n", .{ if (len_first) "first" else "last", d.stdout[0..@min(d.stdout.len, 2000)] });
            bad = true;
        }
    }
    if (bad) return error.TestUnexpectedVerdict;
}

// #2599 (`bench/ownership-sweeps/nested-arms.mjs`): `go` makes its own cell
// and nests a two-armed `if` or `case` `depth` deep, the rest of the nesting
// in each arm; each first arm pushes onto the cell's list in place, each
// second stores a new list. After each level the cell's latest version is the
// join of the arms' latest (kernel §13 item 6), so the joins nest. Each
// reading of the cell made them again, uncounted: depth 8 held 4.4 GB, and
// depth 9 ran out of memory before any limit. With `live`, a loan taken
// before the nesting is read after it.
fn nestedArms(a: std.mem.Allocator, depth: u32, case: bool, live: bool) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a,
        \\import Io
        \\import List
        \\import Log
        \\import Node exposing (Program)
        \\import Ref exposing (Ref)
        \\import String
        \\
        \\
        \\ints : List Int → String
        \\ints xs = String.join (List.map xs String.fromInt) ","
        \\
        \\
        \\flag : Int → Bool
        \\flag n = Int.mod n 3 == 0
        \\
        \\
        \\pick : Int → Int
        \\pick n = Int.mod n 3
        \\
        \\
        \\go : ⊤ → String
        \\go ⊤ =
        \\    c = Ref.make [ 0 ]
        \\
    );
    if (live) try out.appendSlice(a, "    old = Ref.get c\n");
    try nestedLevel(a, &out, depth, case, 0, 4);
    try out.appendSlice(a, if (live) "    ints old ++ \";\" ++ ints (Ref.get c)\n" else "    ints (Ref.get c)\n");
    try out.appendSlice(a, "\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (go ⊤)\n");
    return out.items;
}

fn nestedLevel(a: std.mem.Allocator, out: *std.ArrayList(u8), depth: u32, case: bool, i: u32, ind: usize) !void {
    if (i == depth) {
        try out.appendNTimes(a, ' ', ind);
        try out.appendSlice(a, "Log.info \"end\"\n");
        return;
    }
    const at = if (case) ind + 8 else ind + 4;
    try out.appendNTimes(a, ' ', ind);
    if (case) try out.print(a, "case pick {d} of\n", .{i}) else try out.print(a, "if flag {d} then\n", .{i});
    if (case) {
        try out.appendNTimes(a, ' ', ind + 4);
        try out.appendSlice(a, "0 →\n");
    }
    try out.appendNTimes(a, ' ', at);
    try out.print(a, "Ref.update c λl → List.push l {d}\n", .{i});
    try nestedLevel(a, out, depth, case, i + 1, at);
    try out.appendNTimes(a, ' ', if (case) ind + 4 else ind);
    try out.appendSlice(a, if (case) "_ →\n" else "else\n");
    try out.appendNTimes(a, ' ', at);
    try out.print(a, "Ref.set c [ {d} ]\n", .{i});
    try nestedLevel(a, out, depth, case, i + 1, at);
}

/// The totals of v3's dump of `nestedArms(depth, case, live)`, which must
/// end in 10 s and hold `want`.
fn expectNestedArms(depth: u32, case: bool, live: bool, want: []const u8) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try nestedArms(w.arena.allocator(), depth, case, live));
    const r = w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 10_000 }) catch |err| {
        std.debug.print("depth {d}: the dump did not end in 10 s ({s})\n", .{ depth, @errorName(err) });
        return err;
    };
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, want) == null) {
        std.debug.print("depth {d} (case {}, live {}): wanted {s}; exit {d}:\n{s}{s}\n", .{ depth, case, live, want, r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}

test "ownership v3: nested arms 8 deep that write a cell the frame made are judged, each push accepted" {
    try expectNestedArms(8, false, false, "total 510: accepted 510 ");
    try expectNestedArms(8, true, false, "total 510: accepted 510 ");
}

test "ownership v3: nested arms 9 deep are judged, and a loan read after them refuses each push of its list" {
    try expectNestedArms(9, false, false, "total 1022: accepted 1022 ");
    // The pushes on the way through the first arms write the loaned list.
    try expectNestedArms(9, true, true, "rejected 9\ncause later-use 9\n");
}

test "ownership v3: nested `if` arms 10 deep end in a limit" {
    try expectNestedArms(10, false, false, "limits 1\n");
}

test "ownership v3: nested `case` arms 10 deep end in a limit" {
    try expectNestedArms(10, true, false, "limits 1\n");
}

test "ownership v3: a limit is a pending demand in the totals of the dump" {
    // Before #2567 the total said `pending 0, rejected 0` beside `limits 1`,
    // which reads as a program that a build accepts; the build stops on it.
    try expectNestedArms(10, false, false, "total 2047: accepted 0 (fresh 0, call 0, param 0, callback-param 0, once 0, entry 0; assumed 0), pending 1, rejected 2046\nlimits 1\n");
}

/// A loop over a `case` of `n` constructors with two lists each (#2567):
/// `step` moves the lists to the next constructor and swaps them, `loop`
/// applies it `k` times. The contract of `loop` needs as many rounds as the
/// cycle of the 2n list positions is long (n where n is even), and each
/// round's call writes all 2n of them.
fn constructorLoop(a: std.mem.Allocator, n: u32) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(a, "import Node\n\n\ntype T\n");
    for (0..n) |i| try out.print(a, "    {s} C{d} (List Int) (List Int)\n", .{ if (i == 0) "=" else "|", i });
    try out.appendSlice(a, "\n\nstep : T → T\nstep t =\n    case t of\n");
    for (0..n) |i| try out.print(a, "        C{d} a b →\n            C{d} (List.push b {d}) (List.push a {d})\n\n", .{ i, (i + 1) % n, i, i });
    try out.appendSlice(a,
        \\
        \\loop : T, Int → T
        \\loop t k = if k ≤ 0 then t else loop (step t) (k - 1)
        \\
        \\
        \\size : T → Int
        \\size t =
        \\    case t of
        \\
    );
    for (0..n) |i| try out.print(a, "        C{d} a b →\n            List.length a + List.length b\n\n", .{i});
    try out.appendSlice(a, "\nmain : Node.Program\nmain = Node.print (String.fromInt (size (loop (C0 [] []) 5)))\n");
    return out.items;
}

test "ownership v3: a loop over a case of 14 constructors is judged, each push accepted" {
    // Each write of the recursive call read every other location of its
    // argument again: 28 x 28 reads in each of 14 rounds, and the walk of
    // `loop` passed its budget (#2567). A call now reads each location once
    // for all of its writes (kernel §8), and the walks take about half of
    // the budget (871 018 of 1 658 496 units when this was written).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try constructorLoop(w.arena.allocator(), 14));
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership=v3", "--ownership-everywhere", "--ownership-totals", "--platform=node", "Main.beni" }, .{ .raw_diagnostics = true, .timeout_ms = 20_000 });
    if (r.exit_code != 0 or std.mem.indexOf(u8, r.stdout, "total 112: accepted 112 ") == null or std.mem.indexOf(u8, r.stdout, "limits") != null) {
        std.debug.print("wanted `total 112: accepted 112` and no limit; exit {d}:\n{s}{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.TestUnexpectedVerdict;
    }
}
