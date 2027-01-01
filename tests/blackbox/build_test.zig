//! `beni build` end to end (docs/design/backend.md §2, boundary.md §4–§5).
//!
//! Two boundaries in one file. Most scenarios are boundary 1 — the installed
//! binary against a temp project, asserting diagnostics and what landed on
//! disk — and the first one is boundary 2: compile, run the emitted
//! JavaScript under Node, assert what it printed. The `run/` corpus carries
//! the bulk of boundary 2; what is here is the scenarios that need more than
//! one file, or that assert something about the OUTPUT TREE rather than about
//! a program's answer.
//!
//! Nothing here imports a compiler internal: `std`, the harness and the
//! public diagnostic schema, which the build graph enforces.

const std = @import("std");
const diagnostic = @import("diagnostic");
const world = @import("world.zig");
const World = world.World;
const testing = std.testing;

/// A platform package written by a user rather than shipped in the box —
/// boundary.md §2's whole point, that privilege is a role anyone may take
/// and not an author list. Written into the project by the scenarios that
/// need one.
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

test "a program computes something and prints the right answer" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import List
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (List.sum (List.range 1 10)))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{"Main.beni"}, .{ .stdout = "55\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // One `.mjs` per source module, mirroring the source tree, packages in
    // directories of their own, plus each sibling next to its module and the
    // platform's runtime (backend.md §5, boundary.md §5.2). `Node` has no
    // sibling since 2026-10-23 (#877): its values are beni over `Js`, and
    // since 2026-11-03 the runtime is the module `Rt`, not a copied file.
    for ([_][]const u8{
        "out/Main.mjs",
        "out/_main.mjs",
        "out/_core/Basics.mjs",
        "out/_core/List.mjs",
        "out/_platform/Node.mjs",
        "out/_platform/Rt.mjs",
    }) |path| {
        if (!w.exists(path)) {
            std.debug.print("expected {s} to exist\n", .{path});
            return error.MissingOutput;
        }
    }
    try expectEveryFileIsEsm(&w, "out");
}

test "a module in a subdirectory comes out in a subdirectory of out/" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // backend.md §5, boundary.md §5.2: one `.mjs` per source module,
    // MIRRORING the source tree, because a module's name comes from its
    // path and `Util/Math.beni` is `Util.Math`.
    //
    // The assertion used to ride on core's own `Dict.Int`, which was
    // deleted with the comparator argument
    // (`docs/design/static-dispatch-spike.md` §5.7). The claim is about the
    // emitter and not about core, so the test owns its nested module now —
    // and it also gets a proper subject: an import ACROSS the subdirectory
    // boundary, which the old assertion never had, since nothing in the
    // project imported `Dict.Int`.
    //
    // It is a RELOCATION and not a fail-first pin: no defect of this slice
    // is caught here, and nothing in it failed before the slice — every
    // S6b defect is pinned by a fixture under `tests/corpus/dispatch/` or
    // `tests/corpus/run/` instead.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Util/Math.beni",
        \\pub double : Int → Int
        \\double n =
        \\    n * 2
        \\
    );
    try w.write("src/Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\import Util.Math
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (Util.Math.double 21))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--root=src", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "42\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    for ([_][]const u8{ "out/Main.mjs", "out/Util/Math.mjs" }) |path| {
        if (!w.exists(path)) {
            std.debug.print("expected {s} to exist\n", .{path});
            return error.MissingOutput;
        }
    }
    // The importer reaches it down a relative specifier, not a bare one.
    const main_mjs = try w.read("out/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, main_mjs, "./Util/Math.mjs") != null);
}

test "every emitted file is .mjs, the hand-written ones included" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // backend.md §2: "File extension is `.mjs`, so nothing depends on a
    // `package.json` the user owns." A sibling copied out as `.js` is an ES
    // module with no module type declared, so Node reparses it and warns —
    // MODULE_TYPELESS_PACKAGE_JSON, whose own remedy is "add `type: module`
    // to package.json", which is exactly the dependency the rule forbids.
    // The claim is about the WHOLE tree, so the assertion walks it.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("Main.beni",
        \\import List
        \\import Prog exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say (String.fromInt (List.sum (List.range 1 4)))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Node warns on stderr, it does not fail — so a stray `.js` would pass
    // an exit-code assertion. Both halves are checked: the tree has no `.js`
    // in it, and running the program says nothing at all.
    try w.expectProgram(world.entry_file, .{ .stdout = "10!\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try expectEveryFileIsEsm(&w, "out");
}

test "a non-zero exit code from the platform reaches the process" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The Node platform is "worker-shaped, plus an exit code"
    // (boundary.md §5.3). A program that says it failed has to fail: the
    // `run/` corpus asserts stdout for programs that exit 0, and this is
    // the other half.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.exitWith "could not read the file" 3
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{"Main.beni"}, .{ .exit_code = 3, .stdout = "could not read the file\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
}

test "a build is byte-identical at every --jobs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\type Colour
        \\    = Red
        \\    | Blue
        \\
        \\
        \\name : Colour → String
        \\name c =
        \\    case c of
        \\        Red →
        \\            "red"
        \\
        \\        Blue →
        \\            "blue"
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (name Red ++ name Blue)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const one = try w.runWith(&.{ "build", "--platform=node", "--out=one", "--jobs=1", "Main.beni" }, .{ .raw_diagnostics = true });
    const many = try w.runWith(&.{ "build", "--platform=node", "--out=many", "--jobs=8", "Main.beni" }, .{ .raw_diagnostics = true });
    // The `--release` pair (`backend.md` §9's *Testing*): renaming assigns
    // from a counter in emission order, so a name that came from completion
    // order instead would move here and nowhere else.
    const one_r = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=one-rel", "--jobs=1", "Main.beni" }, .{ .raw_diagnostics = true });
    const many_r = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=many-rel", "--jobs=8", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(one);
    try expectBuilt(many);
    try expectBuilt(one_r);
    try expectBuilt(many_r);
    try expectSameTree(&w, "one-rel", "many-rel");
    // The WHOLE tree, file for file, rather than a hand-written list of
    // four names. Elimination (`backend.md` §9) decides which modules a
    // build writes at all, so a fixed list either names a file that is no
    // longer there — `core/List.mjs` was, until this program stopped
    // reaching it — or quietly stops covering the ones that are. The set of
    // paths is itself part of what must not move with `--jobs`.
    const written = try treeOf(&w, "one");
    try testing.expectEqualDeep(written, try treeOf(&w, "many"));
    try testing.expect(written.len >= 4);
    for (written) |name| {
        const a = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "one/{s}", .{name}));
        const b = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "many/{s}", .{name}));
        try testing.expectEqualStrings(a, b);
    }
}

test "a build is byte-identical wherever the project lives" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `fast-compiler.md` §10, as amended 2026-10-02: module order must not
    // depend on where the project is. One project in three places, named
    // from one working directory, so the paths the compiler sees put the
    // project's modules before the embedded `core/…` (`aaa/`), between it
    // and `platforms/…` (`d/e/zzz/`, one level deeper too) and after both
    // (`zzz/`). Module order was path order until then, so the three were
    // three programs to every pass that walks modules in order: a
    // specialiser defect showed on one side of `core` and not the other.
    // Each output lives inside its project, so even a source map's
    // relative `sources` path is the same in all three.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const homes = [_][]const u8{ "aaa/app", "zzz/app", "d/e/zzz/app" };
    for (homes) |home| {
        const arena = w.arena.allocator();
        try w.write(try std.fmt.allocPrint(arena, "{s}/Main.beni", .{home}),
            \\import Bits
            \\import Int32
            \\import List
            \\import Node exposing (Program)
            \\import Text.Pad
            \\
            \\
            \\main : Program
            \\main =
            \\    Node.printLines (List.map (List.range 1 3) (λi → Text.Pad.left (Bits.show (Bits.mix (Int32.fromInt i)))))
            \\
        );
        try w.write(try std.fmt.allocPrint(arena, "{s}/Bits.beni", .{home}),
            \\import Int32 exposing (Int32)
            \\import String
            \\
            \\
            \\pub show : Int32 → String
            \\show n = String.fromInt (Int32.toInt n)
            \\
            \\
            \\pub mix : Int32 → Int32
            \\mix n = Int32.xor (Int32.rotateLeft n 5) (Int32.mul n (Int32.fromInt 0x9e3779b9))
            \\
        );
        try w.write(try std.fmt.allocPrint(arena, "{s}/Text/Pad.beni", .{home}),
            \\import String
            \\
            \\
            \\pub left : String → String
            \\left s = String.padLeft s 12 ' '
            \\
        );
    }

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    for (homes) |home| {
        const arena = w.arena.allocator();
        try expectBuilt(try w.runWith(&.{ "build", "--platform=node", try std.fmt.allocPrint(arena, "--out={s}/out", .{home}), home }, .{ .raw_diagnostics = true }));
        try expectBuilt(try w.runWith(&.{ "build", "--platform=node", "--release", try std.fmt.allocPrint(arena, "--out={s}/rel", .{home}), home }, .{ .raw_diagnostics = true }));
    }

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Every file, the manifest and the source maps included: the manifest
    // lists modules in module order, which is what moved.
    for (homes[1..]) |home| {
        const arena = w.arena.allocator();
        try expectSameTree(&w, "aaa/app/out", try std.fmt.allocPrint(arena, "{s}/out", .{home}));
        try expectSameTree(&w, "aaa/app/rel", try std.fmt.allocPrint(arena, "{s}/rel", .{home}));
    }
    try testing.expect((try w.read("aaa/app/out/_manifest.txt")).len > 0);
    try testing.expect((try w.read("aaa/app/out/Text/Pad.mjs.map")).len > 0);
}

test "a release build writes a constant where it is read whichever module comes first" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *Whole-program specialisation*: one program twice,
    // its constant's module named `Aaa` (numbered before `Main`) and `Zzz`
    // (after it), so the specialiser patches the constant before its
    // reader in one and after it in the other. The constant folds to a
    // literal too long to write at more than one read; the second read
    // folds away with `+ 1`, leaving one. Before, the first order kept
    // `const c=-2147483648` (a refusal by the count before the fold), and
    // the second wrote `c+1` (the reader patched before the constant was a
    // literal, and no round after). Both must write the literal at the
    // read and fold the sum, as the facts at their fixpoint allow.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const names = [_][]const u8{ "Aaa", "Zzz" };
    for (names) |name| {
        const arena = w.arena.allocator();
        try w.write(try std.fmt.allocPrint(arena, "{s}/{s}.beni", .{ name, name }),
            \\pub big : Int
            \\big = 0 - 2147483648
            \\
        );
        try w.write(try std.fmt.allocPrint(arena, "{s}/Main.beni", .{name}), try std.fmt.allocPrint(arena,
            \\import {s}
            \\import Node exposing (Program)
            \\import String
            \\
            \\
            \\twice : Int → Int
            \\twice n = n * 2 + 1
            \\
            \\
            \\main : Program
            \\main =
            \\    Node.printLines
            \\        [ String.fromInt (twice 3)
            \\        , String.fromInt (twice 5)
            \\        , String.fromInt (twice {s}.big)
            \\        , String.fromInt ({s}.big + 1)
            \\        ]
            \\
        , .{ name, name, name }));
    }

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    for (names) |name| {
        const arena = w.arena.allocator();
        try expectBuilt(try w.runWith(&.{ "build", "--platform=node", "--release", try std.fmt.allocPrint(arena, "--out={s}/rel", .{name}), name }, .{ .raw_diagnostics = true }));
    }

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    const first = try w.read("Aaa/rel/_main.mjs");
    try testing.expectEqualStrings(first, try w.read("Zzz/rel/_main.mjs"));
    try testing.expect(std.mem.indexOf(u8, first, "(-2147483648)") != null);
    try testing.expect(std.mem.indexOf(u8, first, "(-2147483647)") != null);
    try testing.expect(std.mem.indexOf(u8, first, "=-2147483648") == null);
}

/// A view module and the program that renders it through the `ssr`
/// lowering: a component in the other module, a `For` compiled in place,
/// a `Show`, and holes and attributes of several kinds — enough roots,
/// hoisted kinds and fresh names across two modules that anything the
/// markup lowering named from completion order would show.
fn writeMarkupProject(w: *World) !void {
    try w.write("View.beni",
        \\import Html exposing (Html)
        \\
        \\
        \\pub type alias Row =
        \\    { id : Int, label : String }
        \\
        \\
        \\pub row : { item : Row, selected : Int } → Html msg
        \\row props =
        \\    <tr class={[ ( "row", True ), ( "danger", props.item.id == props.selected ) ]}><td>{props.item.id}</td><td>{props.item.label}</td></tr>
        \\
    );
    try w.write("Main.beni",
        \\import Html exposing (Html)
        \\import Node exposing (Program)
        \\import Ssr
        \\import View
        \\
        \\
        \\page : List View.Row, Maybe String → Html msg
        \\page rows title =
        \\    <main>
        \\        <Show when={title} keyed fallback={<h1>Untitled</h1>}>{λt → <h1 title={t}>{t} &amp; co</h1>}</Show>
        \\        <table>
        \\            <tbody>
        \\                <For each={rows} keyed={.id}>{λr → <View.row item={r} selected={2} />}</For>
        \\            </tbody>
        \\        </table>
        \\    </main>
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (Ssr.render (page [ { id = 1, label = "a" }, { id = 2, label = "<b>" } ] (Just "T")))
        \\
    );
}

const markup_page = "<main><h1 title=\"T\">T &amp; co</h1><table><tbody><tr class=\"row\"><td>1</td><td>a</td></tr><tr class=\"row danger\"><td>2</td><td>&lt;b></td></tr></tbody></table></main>\n";

test "a markup program builds byte-identical at every --jobs, and runs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §9.6: a lowering names what it hoists and what it binds
    // from the module's site and a counter of the module's own lowering,
    // never one shared between workers, and start data is sorted — so the
    // markup rule-5 test is the ordinary one with markup in it.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeMarkupProject(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const one = try w.runWith(&.{ "build", "--platform=node", "--out=one", "--jobs=1", "Main.beni", "View.beni" }, .{ .raw_diagnostics = true });
    const many = try w.runWith(&.{ "build", "--platform=node", "--out=many", "--jobs=8", "Main.beni", "View.beni" }, .{ .raw_diagnostics = true });
    const one_r = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=one-rel", "--jobs=1", "Main.beni", "View.beni" }, .{ .raw_diagnostics = true });
    const many_r = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=many-rel", "--jobs=8", "Main.beni", "View.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(one);
    try expectBuilt(many);
    try expectBuilt(one_r);
    try expectBuilt(many_r);
    try w.expectProgram("one/_main.mjs", .{ .stdout = markup_page });
    try w.expectProgram("one-rel/_main.mjs", .{ .stdout = markup_page });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try expectSameTree(&w, "one", "many");
    try expectSameTree(&w, "one-rel", "many-rel");
    // The markup runtime is the module `Rt`, written because a module
    // imports it (and the entry file its `run`).
    try testing.expect(w.exists("one/_platform/Rt.mjs"));
}

test "a --fuzz build of a browser-tea page installs the fuzz hook and keeps string tags and unbuilt arms in release" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The platform-independent half of `--fuzz`'s contract (the page
    // fuzzer, `tests/browser/fuzz.mjs`): the hidden flag is accepted with
    // and without `--release`, both builds install the hook the fuzzer
    // sends messages through, and the release build keeps the message
    // type's string tags, which the fuzzer's values are written in, and
    // the arm of `Unbuilt`, which nothing builds but the fuzzer sends. A
    // build without the flag ships none of this.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Inc
        \\    | Unbuilt Int
        \\
        \\
        \\update : Msg, Int → Int
        \\update msg n =
        \\    case msg of
        \\        Inc →
        \\            n + 1
        \\
        \\        Unbuilt k →
        \\            k
        \\
        \\
        \\view : Int → Html Msg
        \\view n = <button onClick={Inc}>{String.fromInt n}</button>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → 0, update = update, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const fuzz = try w.runWith(&.{ "build", "--platform=browser-tea", "--fuzz", "--out=fuzz", "Main.beni" }, .{ .raw_diagnostics = true });
    const fuzz_r = try w.runWith(&.{ "build", "--platform=browser-tea", "--fuzz", "--release", "--out=fuzz-rel", "Main.beni" }, .{ .raw_diagnostics = true });
    const plain = try w.runWith(&.{ "build", "--platform=browser-tea", "--out=plain", "Main.beni" }, .{ .raw_diagnostics = true });
    const plain_r = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=plain-rel", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(fuzz);
    try expectBuilt(fuzz_r);
    try expectBuilt(plain);
    try expectBuilt(plain_r);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(std.mem.indexOf(u8, try w.read("fuzz/Main.mjs"), "fuzzInstall") != null);
    try testing.expect(std.mem.indexOf(u8, try w.read("plain/Main.mjs"), "fuzzInstall") == null);
    const released = try w.read("fuzz-rel/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, released, "__beniFuzz") != null);
    try testing.expect(std.mem.indexOf(u8, released, "\"Inc\"") != null);
    const shipped = try w.read("plain-rel/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, shipped, "__beniFuzz") == null);
    try testing.expect(std.mem.indexOf(u8, shipped, "\"Inc\"") == null);
    // `update` keeps both arms: the test of `Inc` and, after it, the
    // `Unbuilt` arm that returns the payload (`… === "Inc" ? n + 1 : msg.a`).
    const test_at = std.mem.indexOf(u8, released, "===\"Inc\"?") orelse return error.NoIncTest;
    const rest = released[test_at..];
    const arm_end = std.mem.indexOfAny(u8, rest, ",;") orelse rest.len;
    try testing.expect(std.mem.indexOfScalar(u8, rest[0..arm_end], ':') != null);
}

test "a browser-inline page whose calls the write-set pass shares builds as when it walks every call" {
    // write-sets.md, amended 2026-12-27, *two calls that give the same
    // facts*: the view walk walks one of two calls of a piece with the same
    // arguments, up to their roots' names, and shares its facts with the
    // other. Here pieces are called several times alike (`Cell.cell`), with
    // arguments of other roots (`model.a`, `model.b`), inside a `For`
    // row, and in the arms of a `case` on a value of two alternatives,
    // which the walk walks once per alternative. `Cell`'s pieces are shown
    // at several places, so they are components; `Main`'s own helpers are
    // inlined, so the lowering looks their calls up through the shared
    // paths: `block` twice, under an `if` on the model, and `pick` twice,
    // a `case` with a `_` arm on a value of two alternatives. Each build
    // must be the one that shares nothing (`--writes-no-share`), byte for
    // byte, in development and in release.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Cell.beni",
        \\import Html exposing (Html)
        \\import String
        \\
        \\
        \\pub cell : Int, String → Html msg
        \\cell n label =
        \\    <span class={label}>{String.fromInt n}</span>
        \\
        \\
        \\pub pair : Int, Int → Html msg
        \\pair x y =
        \\    <p>{cell x "x"}{cell y "y"}{cell x "x"}</p>
        \\
        \\
        \\pub pick : Maybe Int, Int → Html msg
        \\pick m k =
        \\    case m of
        \\        Just v →
        \\            <b>{pair v k}{cell k "k"}</b>
        \\
        \\        Nothing →
        \\            <i>{pair k k}{cell k "k"}</i>
        \\
    );
    try w.write("Main.beni",
        \\import Cell
        \\import Html exposing (Html)
        \\import List
        \\import String
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = IncA
        \\    | IncB
        \\    | Push
        \\
        \\
        \\type alias Model =
        \\    a : Int
        \\    b : Int
        \\    xs : List Int
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        IncA →
        \\            { model | a = model.a + 1 }
        \\
        \\        IncB →
        \\            { model | b = model.b + 1 }
        \\
        \\        Push →
        \\            { model | xs = List.push model.xs model.a }
        \\
        \\
        \\row : Int → Html Msg
        \\row x =
        \\    <em>{String.fromInt x}</em>
        \\
        \\
        \\block : Model → Html Msg
        \\block model =
        \\    if model.a > 1 then
        \\        <div>{row model.a}{row model.b}{row model.a}</div>
        \\    else
        \\        <span>{row model.b}{row model.b}</span>
        \\
        \\
        \\pick : Maybe Int, Model → Html Msg
        \\pick m model =
        \\    case m of
        \\        Just v →
        \\            <b>{row v}{row model.a}</b>
        \\
        \\        _ →
        \\            <i>{row model.a}{row model.b}</i>
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    m = if model.a > 2 then Just model.b else Nothing
        \\    <div>
        \\        <button onClick={IncA}>a</button>
        \\        <button onClick={IncB}>b</button>
        \\        <button onClick={Push}>p</button>
        \\        {Cell.pair model.a model.b}
        \\        {Cell.pair model.b model.a}
        \\        {Cell.pair model.a model.a}
        \\        {Cell.pick m model.a}
        \\        {Cell.pick m model.b}
        \\        {block model}
        \\        {block model}
        \\        {pick m model}
        \\        {pick m model}
        \\        <ul><For each={model.xs} keyed={False}>{λx → <li>{Cell.pair x model.a}{Cell.pair x model.b}</li>}</For></ul>
        \\    </div>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, xs = [ 1, 2 ] }, update = update, view = view }
        \\
    );
    const shared = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=shared", "--self-profile=shared.json", "Cell.beni", "Main.beni" }, .{ .raw_diagnostics = true });
    const walked = try w.runWith(&.{ "build", "--platform=browser-inline", "--writes-no-share", "--out=walked", "Cell.beni", "Main.beni" }, .{ .raw_diagnostics = true });
    const shared_r = try w.runWith(&.{ "build", "--platform=browser-inline", "--release", "--out=shared-rel", "Cell.beni", "Main.beni" }, .{ .raw_diagnostics = true });
    const walked_r = try w.runWith(&.{ "build", "--platform=browser-inline", "--release", "--writes-no-share", "--out=walked-rel", "Cell.beni", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(shared);
    try expectBuilt(walked);
    try expectBuilt(shared_r);
    try expectBuilt(walked_r);
    try expectSameTree(&w, "shared", "walked");
    try expectSameTree(&w, "shared-rel", "walked-rel");
    // The comparison means something only if the walk shared calls: the
    // trace's `writes_shared` counter says how many paths it shared.
    const Event = struct { ph: []const u8, args: struct { writes_shared: ?u64 = null } = .{} };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read("shared.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var shared_paths: u64 = 0;
    for (parsed.value.traceEvents) |e| if (std.mem.eql(u8, e.ph, "C")) if (e.args.writes_shared) |v| {
        shared_paths = v;
    };
    try testing.expect(shared_paths > 0);
}

test "a --fuzz build of a browser-inline page hands the fuzzer its dispatcher, in release too, and a plain build ships none of it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `browser-inline.md` §8.3, amended 2026-12-10: a page whose events
    // need no dispatcher has one in a `--fuzz` build, handed to
    // `Inline.fuzzMount` first thing in the mount, and the release build
    // keeps the string tag it tests a message value by. `Unbuilt` is
    // built by nothing: only the dispatcher reaches its arm.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Inc
        \\    | Unbuilt Int
        \\
        \\
        \\update : Msg, Int → Int
        \\update msg n =
        \\    case msg of
        \\        Inc →
        \\            n + 1
        \\
        \\        Unbuilt k →
        \\            k
        \\
        \\
        \\view : Int → Html Msg
        \\view n = <button onClick={Inc}>{String.fromInt n}</button>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → 0, update = update, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const fuzz = try w.runWith(&.{ "build", "--platform=browser-inline", "--fuzz", "--out=fuzz", "Main.beni" }, .{ .raw_diagnostics = true });
    const fuzz_r = try w.runWith(&.{ "build", "--platform=browser-inline", "--fuzz", "--release", "--out=fuzz-rel", "Main.beni" }, .{ .raw_diagnostics = true });
    const plain = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=plain", "Main.beni" }, .{ .raw_diagnostics = true });
    const plain_r = try w.runWith(&.{ "build", "--platform=browser-inline", "--release", "--out=plain-rel", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(fuzz);
    try expectBuilt(fuzz_r);
    try expectBuilt(plain);
    try expectBuilt(plain_r);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The mount's first statement hands the dispatcher over.
    const mount = try w.read("fuzz/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, mount, "=> {\n  Inline$fuzzMount(") != null);
    try testing.expect(std.mem.indexOf(u8, try w.read("plain/Main.mjs"), "fuzzMount") == null);
    const released = try w.read("fuzz-rel/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, released, "__beniFuzz") != null);
    try testing.expect(std.mem.indexOf(u8, released, "\"Inc\"") != null);
    const shipped = try w.read("plain-rel/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, shipped, "__beniFuzz") == null);
}

test "a page that launches a worker hands it the renderer's defect stop, not the unmount" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `workers.md` §1, amended 2026-12-10 (#2794): a worker's defect reaches
    // the page's fatal path through the entry's bridge, which hands
    // `Browser.Worker` the runtime's `workerStop` and `workerStopped`. On
    // `browser-inline` the runtime's `stop` is the unmount: handed that, a
    // worker's defect emptied the page instead of showing the crash screen.
    // happy-dom has no `Worker`, so only Chrome runs the pages; this pins
    // the bridge in the gates.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Browser
        \\import Browser.Worker as Worker
        \\import Cmd exposing (Cmd)
        \\import Sub
        \\import Task
        \\import Tea
        \\
        \\
        \\doubler : Worker.Program ⊤ ⊤ (Worker.Protocol Int Int ⊥ String ⊥ ⊥)
        \\doubler = Worker.program { init = λ_ _ → Ok ⊤, start = λ_ _ → ⊤, handle = λ_ _ n → Ok (n * 2) }
        \\
        \\
        \\double : Int → Int
        \\double n = Task.scope λowner →
        \\    case Worker.open owner doubler ⊤ (Worker.options ⊤) of
        \\        Ok handle →
        \\            Result.withDefault (Worker.call handle n) 0
        \\
        \\        Err _ →
        \\            0
        \\
        \\
        \\type Msg
        \\    = Go
        \\    | Got Int
        \\
        \\
        \\update : Msg, Int → Int × Cmd Msg
        \\update msg n =
        \\    case msg of
        \\        Go →
        \\            ( n, Cmd.task (λ⊤ → double n) Got )
        \\
        \\        Got d →
        \\            ( d, Cmd.none )
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Tea.element
        \\        { init = λ⊤ → ( 0, Cmd.none )
        \\        , update = update
        \\        , view = λn → <button onClick={Go}>{String.fromInt n}</button>
        \\        , subscriptions = λ_ → Sub.none
        \\        }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const dev = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=dev", "Main.beni" }, .{ .raw_diagnostics = true });
    const rel = try w.runWith(&.{ "build", "--platform=browser-inline", "--release", "--out=rel", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(dev);
    try expectBuilt(rel);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    const entry = try w.read("dev/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, entry, "Inline$workerStop as __beniWorkerStop,Inline$workerStopped as __beniWorkerStopped") != null);
    try testing.expect(std.mem.indexOf(u8, entry, "Inline$stop as __beniWorkerStop") == null);
    try testing.expect(std.mem.indexOf(u8, entry, "__beniInstallWorkerStop(__beniWorkerStop,__beniWorkerStopped);") != null);
}

test "a view formatted renders the page the view rendered" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The formatter never changes what a page says (language.md §11.15):
    // whitespace between children keeps its newlines, and text keeps its
    // characters. The view is written unformatted — attributes past the
    // line, spaces the page shows between children on one line, and a run
    // holding a newline, which shows nothing — and must render the same
    // string before and after `fmt`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Html exposing (Html)
        \\import Node exposing (Program)
        \\import Ssr
        \\
        \\
        \\view : String → Html msg
        \\view name =
        \\    <div class="card" id="main-card" title="A title long enough to push these attributes past the line"><p>Hello,   <b>{name}</b> <i>and</i>
        \\          welcome&nbsp;back</p><ul>
        \\    <li>one</li>  <li>two</li></ul></div>
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (Ssr.render (view "you"))
        \\
    );
    const page = "<div class=\"card\" id=\"main-card\" title=\"A title long enough to push these attributes past the line\"><p>Hello, <b>you</b> <i>and</i>welcome\u{a0}back</p><ul><li>one</li> <li>two</li></ul></div>\n";

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const before = try w.runWith(&.{ "build", "--platform=node", "--out=before", "Main.beni" }, .{ .raw_diagnostics = true });
    const formatted = try w.runWith(&.{ "fmt", "--stdout", "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), formatted.exit_code);
    try w.write("Main.beni", formatted.stdout);
    const after = try w.runWith(&.{ "build", "--platform=node", "--out=after", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(before);
    try expectBuilt(after);
    try w.expectProgram("before/_main.mjs", .{ .stdout = page });
    try w.expectProgram("after/_main.mjs", .{ .stdout = page });
}

/// Two output trees must hold the same paths and the same bytes. The WHOLE
/// tree, not a chosen list: the set of paths is itself part of what must not
/// move (CLAUDE.md rule 5).
fn expectSameTree(w: *World, a_dir: []const u8, b_dir: []const u8) !void {
    const arena = w.arena.allocator();
    const written = try treeOf(w, a_dir);
    try testing.expectEqualDeep(written, try treeOf(w, b_dir));
    // Not an empty tree: a module and the entry, or under `--release` the one
    // scope-hoisted file (`backend.md` §9), and the manifest.
    try testing.expect(written.len >= 2);
    for (written) |name| {
        const a = try w.read(try std.fmt.allocPrint(arena, "{s}/{s}", .{ a_dir, name }));
        const b = try w.read(try std.fmt.allocPrint(arena, "{s}/{s}", .{ b_dir, name }));
        try testing.expectEqualStrings(a, b);
    }
}

/// Every file under one output directory of the world, as sorted paths
/// relative to it.
fn treeOf(w: *World, out_dir: []const u8) ![]const []const u8 {
    const arena = w.arena.allocator();
    var dir = try w.tmp.dir.openDir(testing.io, out_dir, .{ .iterate = true });
    defer dir.close(testing.io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    var out: std.ArrayList([]const u8) = .empty;
    while (try walker.next(testing.io)) |entry| {
        if (entry.kind != .file) continue;
        try out.append(arena, try arena.dupe(u8, entry.path));
    }
    std.mem.sort([]const u8, out.items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lessThan);
    return out.items;
}

test "a build with cross-module evidence is byte-identical at every --jobs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // CLAUDE.md rule 5 and static-dispatch-spike.md §10, applied to the
    // dispatch: the arguments a call passes are a function of what
    // the CHECKER decided, and the checker runs the module DAG in parallel.
    // A site resolved against a module that happened to finish first, an
    // evidence order taken from variable identity rather than from the
    // scheme record (§7.2), or a `needed` import list built in completion
    // order would all show up here and nowhere else — the emitted bytes
    // would move with `--jobs` while every other test stayed green.
    //
    // Three modules and two edges of evidence: `Main.twice` is constrained,
    // `Boxes.scale` answers it and is constrained ITSELF, and `Metres.scale`
    // answers that — so the call in `grow` passes an eta-expanded closure
    // whose own argument comes from a third module (§8.2, A.25).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Metres.beni",
        \\pub type Metre
        \\    = Metre Int
        \\
        \\
        \\pub scale : Metre, Int → Metre
        \\scale m factor =
        \\    case m of
        \\        Metre n →
        \\            Metre (n * factor)
        \\
    );
    try w.write("src/Boxes.beni",
        \\pub type Box a
        \\    = Box a
        \\
        \\
        \\pub scale : Box a, Int → Box a
        \\    where a.scale : a, Int → a
        \\scale b factor =
        \\    case b of
        \\        Box inner →
        \\            Box (inner.scale factor)
        \\
    );
    try w.write("src/Main.beni",
        \\import Boxes exposing (Box)
        \\import Metres exposing (Metre)
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\twice : a, Int → a
        \\    where a.scale : a, Int → a
        \\twice x factor =
        \\    (x.scale factor).scale factor
        \\
        \\
        \\grow : Box Metre → Box Metre
        \\grow b =
        \\    twice b 2
        \\
        \\
        \\width : Box Metre → Int
        \\width b =
        \\    case b of
        \\        Boxes.Box m →
        \\            case m of
        \\                Metres.Metre n →
        \\                    n
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (width (grow (Boxes.Box (Metres.Metre 3)))))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const one = try w.runWith(&.{ "build", "--platform=node", "--out=one", "--jobs=1", "src" }, .{ .raw_diagnostics = true });
    const many = try w.runWith(&.{ "build", "--platform=node", "--out=many", "--jobs=8", "src" }, .{ .raw_diagnostics = true });
    // The `--release` pair (`backend.md` §9's *Testing*). This is the
    // scenario that matters most for renaming: the whole-program namespace
    // has to give `Boxes$scale` the same short name in the module that
    // declares it and in the two that import it, whatever order the checker
    // finished those modules in.
    const one_r = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=one-rel", "--jobs=1", "src" }, .{ .raw_diagnostics = true });
    const many_r = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=many-rel", "--jobs=8", "src" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(one);
    try expectBuilt(many);
    try expectBuilt(one_r);
    try expectBuilt(many_r);
    try expectSameTree(&w, "one-rel", "many-rel");
    try w.expectProgram("one-rel/_main.mjs", .{ .stdout = "12\n" });
    // Every file, not a chosen few: the point is that NOTHING moved, and a
    // list of names is a list of the places somebody thought to look.
    const files = try w.listFiles("one");
    try testing.expect(files.len != 0);
    var saw_evidence = false;
    for (files) |name| {
        const a = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "one/{s}", .{name}));
        const b = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "many/{s}", .{name}));
        const a_hex = digest(a);
        const b_hex = digest(b);
        try testing.expectEqualStrings(&a_hex, &b_hex);
        if (std.mem.indexOf(u8, a, "$m$0") != null) saw_evidence = true;
    }
    // The build really does carry evidence, so a green run means the bytes
    // matched rather than that there was nothing to match.
    try testing.expect(saw_evidence);
    const main_js = try w.read("one/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, main_js, "Main$twice(($p") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY STATE                            │
    // └─────────────────────────────────────────┘
    try w.expectProgram("one/_main.mjs", .{ .stdout = "12\n" });
}

test "names several emit workers invent for one type agree, and the build is byte-identical at every --jobs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Modules are lowered and printed on several threads, each inventing
    // names in a pool of its own (`InternPool.Overlay`). Here three modules
    // compare values of one type declared in a fourth, so each of them
    // invents, on its own worker, the name of `Shapes`' derived `eq` and
    // `compare` — the same TEXT under a different symbol in every pool. Under
    // `--release` the import in each module and the export in `Shapes` must
    // still come out with ONE short name, which only holds if the names are
    // merged by text before they are numbered; a program whose names were
    // numbered by symbol would fail to load. And none of it may move with
    // the thread count, so every tree is built twice at each `--jobs`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Shapes.beni",
        \\pub type Point
        \\    = Point Int Int
        \\
        \\
        \\pub type Shape
        \\    = Dot Point
        \\    | Line Point Point
        \\
    );
    const user =
        \\import Shapes exposing (Point, Shape, Dot, Line)
        \\
        \\
        \\pub same : Shape, Shape → Bool
        \\same a b =
        \\    a == b
        \\
        \\
        \\pub before : Shape, Shape → Bool
        \\before a b =
        \\    a < b
        \\
    ;
    for ([_][]const u8{ "src/A.beni", "src/B.beni", "src/C.beni" }) |path| try w.write(path, user);
    try w.write("src/Main.beni",
        \\import A
        \\import B
        \\import C
        \\import Node exposing (Program)
        \\import Shapes exposing (Point, Shape, Dot, Line)
        \\import String
        \\
        \\
        \\flag : Bool → String
        \\flag b =
        \\    if b then
        \\        "y"
        \\
        \\    else
        \\        "n"
        \\
        \\
        \\main : Program
        \\main =
        \\    p =
        \\        Dot (Point 1 2)
        \\
        \\    q =
        \\        Line (Point 1 2) (Point 3 4)
        \\    Node.print (flag (A.same p p) ++ flag (B.same p q) ++ flag (C.before p q) ++ flag (A.before q p))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const Build = struct { out: []const u8, jobs: []const u8, release: bool };
    const builds = [_]Build{
        .{ .out = "dev-1a", .jobs = "--jobs=1", .release = false },
        .{ .out = "dev-8a", .jobs = "--jobs=8", .release = false },
        .{ .out = "dev-1b", .jobs = "--jobs=1", .release = false },
        .{ .out = "dev-8b", .jobs = "--jobs=8", .release = false },
        .{ .out = "rel-1a", .jobs = "--jobs=1", .release = true },
        .{ .out = "rel-8a", .jobs = "--jobs=8", .release = true },
        .{ .out = "rel-1b", .jobs = "--jobs=1", .release = true },
        .{ .out = "rel-8b", .jobs = "--jobs=8", .release = true },
    };
    for (builds) |b| {
        const out = try std.fmt.allocPrint(w.arena.allocator(), "--out={s}", .{b.out});
        const r = if (b.release)
            try w.runWith(&.{ "build", "--platform=node", "--release", "--no-cache", out, b.jobs, "src" }, .{ .raw_diagnostics = true })
        else
            try w.runWith(&.{ "build", "--platform=node", "--no-cache", out, b.jobs, "src" }, .{ .raw_diagnostics = true });
        try expectBuilt(r);
    }

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for (builds[1..4]) |b| try expectSameTree(&w, "dev-1a", b.out);
    for (builds[5..8]) |b| try expectSameTree(&w, "rel-1a", b.out);
    // The derived functions really are named from three importing modules,
    // so a green run means their names were merged rather than that there
    // was nothing to merge.
    for ([_][]const u8{ "dev-1a/A.mjs", "dev-1a/B.mjs", "dev-1a/C.mjs" }) |path| {
        const js = try w.read(path);
        try testing.expect(std.mem.indexOf(u8, js, "Shapes$Shape$$") != null);
    }

    // ┌─────────────────────────────────────────┐
    // │ VERIFY STATE                            │
    // └─────────────────────────────────────────┘
    try w.expectProgram("dev-8a/_main.mjs", .{ .stdout = "ynyn\n" });
    try w.expectProgram("rel-8a/_main.mjs", .{ .stdout = "ynyn\n" });
}

test "a prerendered page is byte-identical at every --jobs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `prerender.md` §5.4: the page is a function of the program, the shell
    // and the base, so the tree a prerendering build writes, the page among
    // it, does not move with the worker count. Two modules, so the other's
    // view is a piece with a render function of its own, and arms the
    // first model hides, so the page holds their comments.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", "{ \"html\": \"shell.html\" }\n");
    try w.write("shell.html", "<!doctype html><script type=\"module\" src=\"{{entry}}\"></script><body>{{view}}</body>\n");
    try w.write("src/Panel.beni",
        \\import Html exposing (Html)
        \\
        \\
        \\pub view : Int → Html msg
        \\view n =
        \\    <section>
        \\        <output>{n}</output>
        \\        {if n > 2 then <strong>many</strong> else <></>}
        \\    </section>
        \\
    );
    try w.write("src/Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\import Panel
        \\import Tea
        \\
        \\
        \\type alias Model =
        \\    n : Int
        \\    open : Bool
        \\
        \\
        \\type Msg
        \\    = Grow
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Grow →
        \\            { model | n = model.n + 1, open = True }
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <button onClick={Grow}>{model.n} & more</button>
        \\        {if model.open then <p>open</p> else <></>}
        \\        {Panel.view model.n}
        \\    </main>
        \\
        \\
        \\main : Tea.Program
        \\main =
        \\    Browser.prerender
        \\        (Tea.sandbox { init = λ⊤ → { n = 1, open = False }, update = update, view = view })
        \\        [ "/", "/about", "/blog/" ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const Build = struct { out: []const u8, jobs: []const u8, release: bool };
    const builds = [_]Build{
        .{ .out = "dev-1a", .jobs = "--jobs=1", .release = false },
        .{ .out = "dev-8a", .jobs = "--jobs=8", .release = false },
        .{ .out = "dev-1b", .jobs = "--jobs=1", .release = false },
        .{ .out = "dev-8b", .jobs = "--jobs=8", .release = false },
        .{ .out = "rel-1a", .jobs = "--jobs=1", .release = true },
        .{ .out = "rel-8a", .jobs = "--jobs=8", .release = true },
        .{ .out = "rel-1b", .jobs = "--jobs=1", .release = true },
        .{ .out = "rel-8b", .jobs = "--jobs=8", .release = true },
    };
    for (builds) |b| {
        const out = try std.fmt.allocPrint(w.arena.allocator(), "--out={s}", .{b.out});
        const options: world.RunOptions = .{ .raw_diagnostics = true, .path = try w.nodePath() };
        const r = if (b.release)
            try w.runWith(&.{ "build", "--platform=browser-inline", "--release", "--no-cache", out, b.jobs, "src" }, options)
        else
            try w.runWith(&.{ "build", "--platform=browser-inline", "--no-cache", out, b.jobs, "src" }, options);
        try expectBuilt(r);
    }

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for (builds[1..4]) |b| try expectSameTree(&w, "dev-1a", b.out);
    for (builds[5..8]) |b| try expectSameTree(&w, "rel-1a", b.out);
    // Each page is the first render, the same in both modes, with its
    // route (`prerender.md` §7.4), after the capture script of its one
    // listener's kind (§6.5, amended 2026-10-29).
    for ([_][2][]const u8{ .{ "index.html", "/" }, .{ "about.html", "/about" }, .{ "blog/index.html", "/blog/" } }) |pair| {
        const page = try std.fmt.allocPrint(w.arena.allocator(), "<!doctype html><script type=\"module\" src=\"/_main.mjs\"></script><body><script>(()=>{{let d=document,r=[],k=[\"click\"],f=e=>{{let t=e.target;t.closest?.(\"[data-beni]\")&&r.push([e,t.value,t.checked,t.selectedIndex])}};for(let n of k)d.addEventListener(n,f,!0);window.$beni=()=>{{for(let n of k)d.removeEventListener(n,f,!0);return r}};d.currentScript.remove()}})()</script><main data-beni=\"{s}\"><button>1 &amp; more</button><!--0--><section><output>1</output><!--1--></section></main></body>\n", .{pair[1]});
        for ([_][]const u8{ "dev-1a", "rel-1a" }) |out| {
            try testing.expectEqualStrings(page, try w.read(try std.fs.path.join(w.arena.allocator(), &.{ out, pair[0] })));
        }
    }
}

/// A data site under `dir` (`prerender.md` §8), its site `Main.beni` and
/// `Post.beni` at the project root, its data program in `data/`: one that reads
/// `posts/hello.txt`, says `Debug.log`, and gives two routes; a site that
/// shows each page's text.
fn writeDataSite(w: *World, dir: []const u8) !void {
    const a = w.arena.allocator();
    try w.write(try std.fs.path.join(a, &.{ dir, "beni.json" }),
        \\{ "html": "shell.html", "build": { "data": { "paths": ["data", "Post.beni"], "inputs": ["posts"] } } }
        \\
    );
    try w.write(try std.fs.path.join(a, &.{ dir, "shell.html" }), "<!doctype html><script type=\"module\" src=\"{{entry}}\"></script><body>{{view}}</body>\n");
    try w.write(try std.fs.path.join(a, &.{ dir, "posts/hello.txt" }), "Hello");
    try w.write(try std.fs.path.join(a, &.{ dir, "Post.beni" }),
        \\pub schema Post =
        \\    body : String
        \\
    );
    try w.write(try std.fs.path.join(a, &.{ dir, "data/Main.beni" }),
        \\import Io
        \\import Node exposing (Program)
        \\import Post exposing (Post)
        \\import Prerender
        \\
        \\
        \\main : Program
        \\main = Prerender.pages (Post.schema ⊤) λ⊤ →
        \\    case Io.readFile "posts/hello.txt" of
        \\        Ok body →
        \\            Ok [ ( "/", Debug.log "post" { body = body } ), ( "/about", { body = "About" } ) ]
        \\
        \\        Err _ →
        \\            Err "no post"
        \\
    );
    try w.write(try std.fs.path.join(a, &.{ dir, "Main.beni" }),
        \\import Browser
        \\import Html exposing (Html)
        \\import Post exposing (Post)
        \\import Tea
        \\
        \\
        \\view : String → Html String
        \\view text = <p>{text}</p>
        \\
        \\
        \\main : Tea.Program
        \\main = Browser.prerenderData (Post.schema ⊤) λpost →
        \\    Tea.sandbox { init = λ⊤ → post.body, update = λm _ → m, view = view }
        \\
    );
}

test "a data program runs at its project's root, and may say Debug.log under --release" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `prerender.md` §8.3: the data program runs with its working directory
    // at the project root, wherever `beni` was started, so `Io.readFile
    // "posts/hello.txt"` names the project's file; and it is built in
    // development mode in every build, so a `Debug.log` in it does not
    // refuse a `--release` build, which `--allow-debug` is not given.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeDataSite(&w, "site");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=browser-inline", "--release", "--root=site", "--out=site/out", "site/Main.beni", "site/Post.beni" }, .{ .raw_diagnostics = true, .path = try w.nodePath() });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    // What the data program logged is passed on to the build's standard
    // error (§5.1), and nothing else is said.
    try testing.expect(std.mem.indexOf(u8, r.stderr, "post:") != null);
    try testing.expectEqualStrings(
        "<!doctype html><script type=\"module\" src=\"/_main.mjs\"></script><body><script type=\"application/json\" data-beni-data=\"/\">{\"body\":\"Hello\"}</script><p data-beni=\"/\">Hello</p></body>\n",
        try w.read("site/out/index.html"),
    );
    try testing.expect(w.exists("site/out/about.html"));
    try testing.expect(!w.exists("site/.out.data") and !w.exists("site/.out.prerender"));
}

test "a data build leaves a directory of the user's alone, and reads no records an old run left" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `prerender.md` §8.3: the data program is built into `.<out>.data`,
    // which the build removes; a directory of that name beni did not write
    // is the user's, refused and kept, as the prerender tree's is (§5.1).
    // And a records file a killed build left there is not the next run's.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeDataSite(&w, ".");
    try w.write(".out.data/keep.txt", "precious");
    const options: world.RunOptions = .{ .raw_diagnostics = true, .path = try w.nodePath() };

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const kept = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=out", "Main.beni", "Post.beni" }, options);
    const still = try w.read(".out.data/keep.txt");
    try w.tmp.dir.deleteTree(w.io, ".out.data");
    // A tree beni wrote, the data program's built by hand there, whose
    // `main` writes no record, beside a records file an old run left.
    try w.write("data/Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main = Node.print "hello"
        \\
    );
    const by_hand = try w.runWith(&.{ "build", "--platform=node", "--out=.out.data", "--no-source-maps", "data", "Post.beni" }, options);
    try w.write(".out.data/_records.jsonl", "{\"route\":\"/\",\"data\":\"{\\\"body\\\":\\\"stale\\\"}\"}\n{\"end\":1}\n");
    const stale = try w.runWith(&.{ "build", "--platform=browser-inline", "--diagnostics=json", "--out=out", "Main.beni", "Post.beni" }, options);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), kept.exit_code);
    try testing.expect(std.mem.indexOf(u8, kept.stderr, "is not a data program's tree beni wrote") != null);
    try testing.expectEqualStrings("precious", still);
    try testing.expectEqual(@as(u8, 0), by_hand.exit_code);
    try testing.expectEqual(@as(u8, 1), stale.exit_code);
    try testing.expect(std.mem.indexOf(u8, stale.stderr, "\"code\":\"prerender_data_failed\"") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
    try testing.expect(!w.exists(".out.data"));
}

test "a data site's pages are byte-identical at every --jobs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `prerender.md` §8.9: the pages are a function of the site, the shell,
    // the base and the data program's records; nothing depends on `--jobs`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeDataSite(&w, ".");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const outs = [_][]const u8{ "out-1a", "out-8a", "out-1b", "out-8b" };
    for (outs, 0..) |out, i| {
        const jobs = if (i % 2 == 0) "--jobs=1" else "--jobs=8";
        const flag = try std.fmt.allocPrint(w.arena.allocator(), "--out={s}", .{out});
        const r = try w.runWith(&.{ "build", "--platform=browser-inline", "--no-cache", flag, jobs, "Main.beni", "Post.beni" }, .{ .raw_diagnostics = true, .path = try w.nodePath() });
        try testing.expectEqual(@as(u8, 0), r.exit_code);
    }

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for (outs[1..]) |out| try expectSameTree(&w, "out-1a", out);
}

/// The SHA-256 of `bytes`, hex, in a per-call buffer.
fn digest(bytes: []const u8) [64]u8 {
    var raw: [32]u8 = undefined;
    std.crypto.hash.sha2.Sha256.hash(bytes, &raw, .{});
    var hex: [64]u8 = undefined;
    _ = std.fmt.bufPrint(&hex, "{x}", .{&raw}) catch unreachable;
    return hex;
}

test "a saturated n-ary call emits a direct JavaScript call" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §6: there is no calling convention. A 2-ary beni call
    // emits `f(a, b)` — no adapter, no arity tag, no call-site curry
    // wrapper — and a function used as a VALUE is the binding itself.
    // `tests/corpus/run/SaturatedCalls.beni` is the other half of this
    // assertion: that the emitted program behaves.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\add : Int, Int → Int
        \\add a b =
        \\    a + b
        \\
        \\
        \\apply : (Int, Int → Int), Int, Int → Int
        \\apply f a b =
        \\    f a b
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (apply add 20 22))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--root=src", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "42\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    const main_mjs = try w.read("out/Main.mjs");
    // The 2-ary definition is a 2-ary function expression, the call through
    // a parameter passes both arguments at once, and `add` handed on as a
    // value is the bare name.
    try testing.expect(std.mem.indexOf(u8, main_mjs, "(a$1, b$2) =>") != null);
    try testing.expect(std.mem.indexOf(u8, main_mjs, "f$1(a$2, b$3)") != null);
    try testing.expect(std.mem.indexOf(u8, main_mjs, "Main$apply(Main$add, 20, 22)") != null);
    // Nothing anywhere in the build curries: no `(x) => (y) =>` chain, and
    // no call of a call one argument at a time.
    try testing.expect(std.mem.indexOf(u8, main_mjs, ") => (") == null);
}

test "modules import each other through ESM, and the program runs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Geometry/Area.beni",
        \\pub type Shape
        \\    = Square Int
        \\
        \\
        \\pub areaOf : Shape → Int
        \\areaOf shape =
        \\    case shape of
        \\        Square side →
        \\            abs (side * side)
        \\
    );
    try w.write("src/Main.beni",
        \\import Geometry.Area as Area exposing (Shape)
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (Area.areaOf (Area.Square 7)))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--root=src", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "49\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The importing module is one directory deep, so its specifier for a
    // sibling module climbs out of it.
    const main_mjs = try w.read("out/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, main_mjs, "from \"./Geometry/Area.mjs\"") != null);
    const area_mjs = try w.read("out/Geometry/Area.mjs");
    try testing.expect(std.mem.indexOf(u8, area_mjs, "from \"../_core/Basics.mjs\"") != null);
}

test "a platform anyone may publish: a package that declares itself one in its manifest" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §2: privilege is a manifest key and a checked contract,
    // not an author list. Nothing about this platform is in the compiler.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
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
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "hello!\n" });
}

test "a user module may be called `Core.List` or `Platform.Node`, because the reserved directories begin with `_`" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // backend.md §2, rule 1: `_core/` and `_platform/` are names no module
    // path can reach, because every segment of a module name is an upper
    // identifier. They used to be `core/` and `platform/`, which `Core.List`
    // and `Platform.Node` land on exactly — two files on Linux and ONE on
    // macOS, where core's `List` and the app's would overwrite each other.
    // The proof is the program running with BOTH in it.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Core/List.beni",
        \\pub twice : Int → Int
        \\twice n =
        \\    n * 2
        \\
    );
    try w.write("src/Platform/Node.beni",
        \\pub thrice : Int → Int
        \\thrice n =
        \\    n * 3
        \\
    );
    try w.write("src/Main.beni",
        \\import Core.List
        \\import List
        \\import Node exposing (Program)
        \\import Platform.Node
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (Core.List.twice (Platform.Node.thrice (List.sum (List.range 1 3)))))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--root=src", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // 1 + 2 + 3 = 6, thrice 18, twice 36. A `Core.List` that had overwritten
    // core's own `List` could not have produced it.
    try w.expectProgram(world.entry_file, .{ .stdout = "36\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // Four distinct files, and they stay distinct when the names are folded
    // — which `world.runWith` has already asserted over the whole tree.
    for ([_][]const u8{
        "out/Core/List.mjs",
        "out/Platform/Node.mjs",
        "out/_core/List.mjs",
        "out/_platform/Node.mjs",
    }) |path| {
        if (!w.exists(path)) {
            std.debug.print("expected {s} to exist\n", .{path});
            return error.MissingOutput;
        }
    }
}

test "a platform may declare the entry file's name, and that is what the build writes" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §5.2: the entry file's NAME is part of the output shape a
    // platform declares, and it was the one part the emitter still
    // hardcoded. `"entry"` finishes the key set — subject to backend.md §2's
    // rule 1, which is the next test.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/beni.json",
        \\{ "platform": true, "name": "mine", "program": "Prog.Program", "runtime": "run.js", "entry": "_start.mjs" }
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
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram("out/_start.mjs", .{ .stdout = "hello!\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The default name is not written as well: a platform declares ONE
    // entry file.
    try testing.expect(!w.exists("out/_main.mjs"));
}

test "a declared entry file name that a module could take is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §5.2: moving the name into the manifest is not on its own
    // the fix, because a platform could declare `main.mjs` and put back the
    // collision with the module `Main` that rule 1 exists to make
    // unreachable. So the declared name is checked, and `Index.mjs` — which
    // has no leading `_` — is refused for the same reason `main.mjs` is.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/beni.json",
        \\{ "platform": true, "name": "mine", "program": "Prog.Program", "runtime": "run.js", "entry": "Index.mjs" }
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
    const built = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), built.exit_code);
    try testing.expectEqual(@as(usize, 1), built.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .invalid_entry_file,
        .severity = .@"error",
        .span = .{ .file = "myplat/beni.json", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
        .title = "INVALID ENTRY FILE NAME",
        .message = "This platform declares its entry file as `Index.mjs`, which is a name a module\n" ++
            "could take.\n" ++
            "\n" ++
            "A module is named by its path and every segment is an upper identifier\n" ++
            "(`docs/design/language.md` §5), so a name beginning with `_` is one no module\n" ++
            "can ever occupy — on macOS and Windows included, where `Index.mjs` and a module\n" ++
            "`Index`'s own file are one and the same. An entry file name is one path segment,\n" ++
            "begins with `_`, ends in `.mjs`, and has ASCII letters, digits, `_` or `-`\n" ++
            "between (`docs/design/boundary.md` §5.2).",
    }, built.diagnostics[0]);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "an app package may declare itself a platform, and then `foreign` is legal in it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Prim.beni", "pub foreign pure double : Int → Int\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const ordinary = try w.run(&.{ "check", "Prim.beni" });
    try w.write("beni.json",
        \\{ "platform": true, "name": "mine" }
    );
    const privileged = try w.run(&.{ "check", "Prim.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), ordinary.exit_code);
    try testing.expectEqual(@as(usize, 1), ordinary.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .foreign_outside_platform,
        .severity = .@"error",
        .span = .{ .file = "Prim.beni", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 24 } },
        .title = "FOREIGN OUTSIDE PLATFORM",
        .message = "This `foreign` declaration is outside a platform package.\n" ++
            "\n" ++
            "`foreign` declares a value or type implemented in JavaScript. It is legal in the\n" ++
            "core package and in a package whose manifest says `\"platform\": true`\n" ++
            "(`docs/design/boundary.md` §2), and nowhere else. Write the definition in beni,\n" ++
            "or move it into a platform package of your own.",
    }, ordinary.diagnostics[0]);
    try testing.expectEqual(@as(u8, 0), privileged.exit_code);
    try testing.expectEqualStrings("", privileged.stderr);
}

test "check 2: the sibling file must export exactly the declared names" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say "hello"
        \\
    );
    // One declared name missing, and one export nobody declared.
    try w.write("myplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure shout : String → Program
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\export const whisper = (line) => ({ text: line });
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 2), r.diagnostics.len);
    for (r.diagnostics) |d| {
        try testing.expectEqual(diagnostic.Code.foreign_export_mismatch, d.code);
        try testing.expectEqualStrings("FOREIGN EXPORT MISMATCH", d.title);
    }
    // **The two arms point at different files** (`boundary.md` §4, check 2,
    // *a diagnostic points at the file whose text is wrong*). A declaration
    // with no export is a promise the `.beni` made and did not keep, so the
    // caret is there; an export nothing declares is the `.js` file's own
    // surplus, so the caret is THERE, under the name. Both used to land on
    // `Prog.beni`, the second of them on whichever `foreign` came first —
    // an arbitrary line with nothing to do with `whisper`.
    var missing = false;
    var extra = false;
    for (r.diagnostics) |d| {
        if (std.mem.indexOf(u8, d.message, "does not export `shout`") != null) {
            missing = true;
            try testing.expectEqualStrings("myplat/Prog.beni", d.span.file);
        }
        if (std.mem.indexOf(u8, d.message, "exports `whisper`") != null) {
            extra = true;
            try testing.expectEqualStrings("myplat/Prog.js", d.span.file);
            // Line 2, column 14: under `whisper` itself.
            try testing.expectEqual(@as(u32, 2), d.span.start.line);
            try testing.expectEqual(@as(u32, 14), d.span.start.col);
        }
    }
    try testing.expect(missing);
    try testing.expect(extra);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "check 3: a sibling file may not reach a name it never imported" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §7.1: one export per foreign value is one graph node per
    // foreign value, and what recovers the DEPENDENCY half is the file's own
    // imports. A name from nowhere is an edge the compiler cannot see.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line + process.pid });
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
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.foreign_unbound_reference, r.diagnostics[0].code);
    try testing.expectEqualStrings("UNBOUND JAVASCRIPT REFERENCE", r.diagnostics[0].title);
    try testing.expect(std.mem.indexOf(u8, r.diagnostics[0].message, "uses `process`") != null);
    // **The caret is in the `.js`** (`boundary.md` §4): line 1, column 46,
    // under `process` itself. It used to be on `Prog.beni`'s first
    // `foreign`, an arbitrary declaration with nothing to do with the fault.
    try testing.expectEqualStrings("myplat/Prog.js", r.diagnostics[0].span.file);
    try testing.expectEqual(@as(u32, 1), r.diagnostics[0].span.start.line);
    try testing.expectEqual(@as(u32, 46), r.diagnostics[0].span.start.col);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "a fault in a PACKAGE sibling names that package's file, with its own excerpt" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §4's rule is that a diagnostic points at the file whose
    // text is wrong — including a file the user never wrote and the
    // `SourceStore` does not hold. Core's siblings are the case: they are
    // ASSETS, carried in the binary or, as here, read from `--core-root`,
    // and the renderer's excerpt lookup only knows beni sources. A fault in
    // one used to land on a `foreign` declaration in the `.beni` beside it.
    //
    // `--core-root` is what makes this reachable at all: the copy embedded
    // in the compiler is checked clean by `js/Sibling.zig`'s own test over
    // `core_package.assets`, so a broken embedded sibling cannot be built
    // from a test. The only difference between the two is which branch of
    // `Emit.readAsset` produced the bytes; everything after it — the
    // scanner's offsets, the position, the excerpt — is the same code on
    // the same bytes.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("mycore/Basics.beni", "pub equatable foreign type Int\n\n\npub type Bool\n    = True\n    | False\n");
    try w.write("mycore/Basics.js", "export {};\n");
    try w.write("mycore/String.beni", "pub equatable foreign type String\n");
    try w.write("mycore/String.js", "export {};\n");
    try w.write("mycore/List.beni", "pub equatable foreign type List a\n\n\npub foreign pure length : List a → Int\n");
    try w.write("mycore/List.js", "export const length = (xs) => xs.length + process.pid;\n");
    try writeUserPlatform(&w);
    try w.write("Main.beni", "pub x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(
        &.{ "check", "--core-root=mycore", "--platform=myplat", "Main.beni" },
        .{ .raw_diagnostics = true },
    );

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    // The whole rendering, because the excerpt is the point: the header
    // names the `.js`, and the line under it is that file's own text.
    try testing.expectEqualStrings(
        "-- UNBOUND JAVASCRIPT REFERENCE ---------------------------- mycore/List.js:1:43\n" ++
            "\n" ++
            "This file uses `process`, which it never imports.\n" ++
            "\n" ++
            "A sibling file's references have to be covered by its own `import`\n" ++
            "statements (`docs/design/boundary.md` §4, check 3). That is what keeps dead\n" ++
            "code elimination declaration-granular: the compiler reads the imports to\n" ++
            "learn the file's dependencies, and a name that comes from nowhere is an edge\n" ++
            "it cannot see. Write `import process from \"node:process\";` — or whatever module\n" ++
            "really provides it — at the top of this file.\n" ++
            "\n" ++
            "1|export const length = (xs) => xs.length + process.pid;\n" ++
            "                                            ^^^^^^^\n",
        r.stderr,
    );
}

test "a sibling that imports another file is refused, not silently broken" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A sibling is renamed as it is copied out (backend.md §2 wants every
    // emitted file to be `.mjs`), so `./Other.js` written against the source
    // name would point at nothing once copied. A build that succeeded and
    // produced a program that cannot load is the worst of both.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.js",
        \\import { helper } from "./helper.js";
        \\
        \\export const say = (line) => ({ text: helper(line) });
        \\
    );
    try w.write("myplat/helper.js", "export const helper = (s) => s;\n");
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
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.not_implemented, r.diagnostics[0].code);
    try testing.expect(std.mem.indexOf(u8, r.diagnostics[0].message, "\"./helper.js\"") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "a sibling may import a package, because the copy does not touch a bare specifier" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // This is also boundary.md §4's check 3 working as designed: the
    // platform's runtime reaches `process` and says where it comes from.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.js",
        \\import process from "node:process";
        \\
        \\export const say = (line) => ({ text: `${line} on ${process.platform.length > 0 ? "a host" : "nothing"}` });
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
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "hello on a host!\n" });
    try expectEveryFileIsEsm(&w, "out");
}

test "the sibling file must exist at all" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("beni.json",
        \\{ "platform": true }
    );
    try w.write("Extra.beni", "pub foreign pure helper : Int → Int\n");
    try w.write("Main.beni",
        \\import Extra
        \\import Prog exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say (String.fromInt (Extra.helper 1))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Extra.beni", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.foreign_sibling_missing, r.diagnostics[0].code);
    try testing.expectEqualStrings("MISSING JAVASCRIPT FILE", r.diagnostics[0].title);
    try testing.expect(std.mem.indexOf(u8, r.diagnostics[0].message, "Extra.js") != null);
    try testing.expect(!w.exists("out"));
}

test "check 1: a foreign value must be a function or a concrete value" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("beni.json",
        \\{ "platform": true }
    );
    try w.write("Bad.beni", "pub foreign pure anything : a\n");
    try w.write("Bad.js", "export const anything = null;\n");
    try w.write("Main.beni",
        \\import Bad
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say Bad.anything
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Bad.beni", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.foreign_bad_shape, r.diagnostics[0].code);
    try testing.expectEqualStrings("BAD FOREIGN TYPE", r.diagnostics[0].title);
    try testing.expect(!w.exists("out"));
}

test "a concrete foreign constant is allowed, because core's own `pi` is one" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §4 says all 65 of core's foreign values are shape (a), "a
    // total pure function". `Basics.e` and `Basics.pi` are not functions, so
    // the rule as written rejects core. What the compiler enforces is the
    // property it can actually check: no type variables.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("beni.json",
        \\{ "platform": true }
    );
    try w.write("Tau.beni", "pub foreign pure tau : Float\n");
    try w.write("Tau.js", "export const tau = 6.283185307179586;\n");
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\import String
        \\import Tau
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say (String.fromFloat Tau.tau)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni", "Tau.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "6.283185307179586!\n" });
}

test "check 4: a constrained foreign whose sibling forgot the evidence parameter" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The defect this check was added for (boundary.md §4 check 4,
    // static-dispatch-spike.md §5.2, A.84). A `pub foreign` with a `where`
    // clause takes its evidence parameters FIRST, and nothing used to count
    // them: this project used to build, exit 0, and then compare the
    // evidence function against a list at run time.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure allEq : List a, List a → Bool
        \\    where a.eq : a, a → Bool
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\
        \\export const allEq = (xs, ys) => xs.$ === ys.$;
        \\
    );
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    if Prog.allEq [ 1, 2 ] [ 1, 2 ] then
        \\        Prog.say "same"
        \\
        \\    else
        \\        Prog.say "different"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    const d = r.diagnostics[0];
    try testing.expectEqual(diagnostic.Code.foreign_arity_mismatch, d.code);
    try testing.expectEqualStrings("FOREIGN ARITY MISMATCH", d.title);
    // The span is the DECLARATION, not the module: the beni side is where
    // the expected count is written down.
    try testing.expectEqualStrings("myplat/Prog.beni", d.span.file);
    try testing.expect(std.mem.indexOf(u8, d.message, "with 2 parameters, and `allEq` takes 3") != null);
    // The message has to say where the third one came from, because nothing
    // in the sibling shows it.
    try testing.expect(std.mem.indexOf(u8, d.message, "1 for the `where` clause") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "check 4: a foreign typed through an alias counts the alias's parameters, as its calls do" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // checker-v2.md §12.5, boundary.md §4 check 4 as amended. `isPos :
    // IntPred` spells no arrow, but `IntPred` IS `Int -> Bool`, and every
    // call of it is lowered by `Convention` as `isPos(x)`. Check 4 must not
    // read the annotation's spelling, call it a VALUE, and refuse the one
    // sibling that works, `(x) => …`, as "written as a function"; it asks
    // the same `Convention`: one parameter.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub type alias IntPred =
        \\    Int → Bool
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure isPos : IntPred
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\
        \\export const isPos = (x) => x > 0;
        \\
    );
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    if List.all [ 1, 2 ] Prog.isPos && not (Prog.isPos (0 - 3)) then
        \\        Prog.say "same"
        \\
        \\    else
        \\        Prog.say "different"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 0), built.diagnostics.len);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "same!\n" });

    // And the count is the alias's: two parameters are one too many.
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\
        \\export const isPos = (x, y) => x > 0;
        \\
    );
    const wide = try w.run(&.{ "build", "--platform=myplat", "--out=out2", "Main.beni" });
    try testing.expectEqual(@as(u8, 1), wide.exit_code);
    try testing.expectEqual(@as(usize, 1), wide.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.foreign_arity_mismatch, wide.diagnostics[0].code);
    try testing.expect(std.mem.indexOf(u8, wide.diagnostics[0].message, "with 2 parameters, and `isPos` takes 1") != null);
    try testing.expect(!w.exists("out2"));
}

test "check 4: a plain arity mismatch is the same defect and the same diagnostic" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // An unconstrained `foreign` is checked too: every emitted call is
    // saturated (backend.md §6), so a parameter that is never filled is the
    // same `undefined` arriving in the same place.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String, String → Program
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\
    );
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say "hello" "world"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.foreign_arity_mismatch, r.diagnostics[0].code);
    try testing.expect(std.mem.indexOf(u8, r.diagnostics[0].message, "with 1 parameter, and `say` takes 2") != null);
    // No `where` clause, so no evidence paragraph.
    try testing.expect(std.mem.indexOf(u8, r.diagnostics[0].message, "`where` clause") == null);
    try testing.expect(!w.exists("out"));
}

test "check 4: a foreign that is not a function may not be written as one" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The other direction of the same rule. `foreign pi : Float` binds to a
    // VALUE (`core/Basics.js` writes `Math.PI`); a `() => …` would put a
    // function where the type says a number.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("beni.json",
        \\{ "platform": true }
    );
    try w.write("Tau.beni", "pub foreign pure tau : Float\n");
    try w.write("Tau.js", "export const tau = () => 6.283185307179586;\n");
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\import String
        \\import Tau
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say (String.fromFloat Tau.tau)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni", "Tau.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.foreign_arity_mismatch, r.diagnostics[0].code);
    try testing.expect(std.mem.indexOf(u8, r.diagnostics[0].message, "writes `tau` as a function") != null);
    try testing.expect(!w.exists("out"));
}

test "check 4: a parameter list that is not at the export is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The two forms boundary.md §4 refuses rather than guessing at. Both
    // are legal JavaScript and neither is used by `core/` or
    // `platforms/node`: a sibling is privileged code, so the rule is that
    // the parameter list is written where the arity can be counted against
    // the declaration.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure shout : String → Program
        \\
    );
    try w.write("myplat/Prog.js",
        \\const impl = (line) => ({ text: line });
        \\
        \\export const say = impl;
        \\export const shout = (...parts) => ({ text: parts.join("") });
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
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 2), r.diagnostics.len);
    var aliased = false;
    var spread = false;
    for (r.diagnostics) |d| {
        try testing.expectEqual(diagnostic.Code.foreign_arity_mismatch, d.code);
        if (std.mem.indexOf(u8, d.message, "exports `say` as a value") != null) aliased = true;
        if (std.mem.indexOf(u8, d.message, "writes `shout` with a rest parameter") != null) spread = true;
    }
    try testing.expect(aliased);
    try testing.expect(spread);
    try testing.expect(!w.exists("out"));
}

test "check 4: every export form a sibling may use, at the right arity, builds and runs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The accepted set of boundary.md §4 check 4, each one at the arity its
    // declaration promises: an arrow, a bare-parameter arrow, a `function`
    // declaration, a `function` expression, a renamed `export { … }`, and a
    // constant for a `foreign` that is not a function. The evidence-carrying
    // one is last and is the reason the check exists.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure zero : Int
        \\
        \\
        \\pub foreign pure twice : Int → Int
        \\
        \\
        \\pub foreign pure plus : Int, Int → Int
        \\
        \\
        \\pub foreign pure pick : Int → Int
        \\
        \\
        \\pub foreign pure thrice : Int → Int
        \\
        \\
        \\pub foreign pure allEq : List a, List a → Bool
        \\    where a.eq : a, a → Bool
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\export const zero = 0;
        \\export function twice(n) {
        \\  return n + n;
        \\}
        \\export const plus = function (a, b) {
        \\  return a + b;
        \\};
        \\export const pick = n => n;
        \\
        \\const triple = (n) => n * 3;
        \\export { triple as thrice };
        \\
        \\export const allEq = (m0, xs, ys) => {
        \\  const a = Array.isArray(xs) ? xs : xs.$plain();
        \\  const b = Array.isArray(ys) ? ys : ys.$plain();
        \\  if (a.length !== b.length) return false;
        \\  for (let i = 0; i < a.length; i++) if (!m0(a[i], b[i])) return false;
        \\  return true;
        \\};
        \\
    );
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    if Prog.allEq [ 1, 2 ] [ 1, 2 ] then
        \\        Prog.say (String.fromInt (Prog.plus (Prog.twice 2) (Prog.thrice (Prog.pick 5))))
        \\
        \\    else
        \\        Prog.say (String.fromInt Prog.zero)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // `twice 2` is 4 and `thrice (pick 5)` is 15, so the sum is 19 — which
    // is only reached when `allEq` received its evidence parameter in front
    // and compared elements rather than a function against a list.
    try w.expectProgram(world.entry_file, .{ .stdout = "19!\n" });
}

test "a constrained `foreign` in value position inside its own module keeps its declared arity" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // static-dispatch-spike.md §8.2: a target that takes evidence, used as
    // a VALUE, is `(a, b) => name(evidence…, a, b)` over the target's own
    // beni arity. A `foreign` had no arity to expand over — `bir/Lower`
    // took `params` from a DEFINITION's parameter list and a `foreign` has
    // none — so `js/Lower.targetArity` said 0 and the evidence slot was
    // handed `() => Prog$eq(Prog$eq$prim)`, a nullary closure where a
    // binary method was promised. The build exited 0 and the program
    // crashed; the same expression in any module that did not DECLARE the
    // `foreign` compiled correctly, which is why `core/List.beni`'s own doc
    // examples were the only thing that caught it.
    //
    // Both ways a value position is reached, in one module:
    //
    //   1. `asEvidence` — the derived `eq` of `Maybe` is handed this
    //      module's `eq` for its element (§9.4);
    //   2. `asValue` — a bare reference passed as an ordinary function
    //      argument (§8.2's "a constrained value used as a value is its
    //      eta-expansion").
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.beni",
        \\import List
        \\import Maybe exposing (Maybe)
        \\
        \\
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub type Bag a
        \\    = Bag (List a)
        \\
        \\
        \\pub foreign pure eq : Bag a, Bag a → Bool
        \\    where a.eq : a, a → Bool
        \\
        \\
        \\apply : Bag Int, Bag Int, (Bag Int, Bag Int → Bool) → Bool
        \\apply left right f =
        \\    f left right
        \\
        \\
        \\pub asEvidence : List Int, List Int → Bool
        \\asEvidence xs ys =
        \\    (Just (Bag xs)) == (Just (Bag ys))
        \\
        \\
        \\pub asValue : List Int, List Int → Bool
        \\asValue xs ys =
        \\    apply (Bag xs) (Bag ys) eq
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\
        \\export const eq = (m0, left, right) => {
        \\  const a = Array.isArray(left.a) ? left.a : left.a.$plain();
        \\  const b = Array.isArray(right.a) ? right.a : right.a.$plain();
        \\  if (a.length !== b.length) return false;
        \\  for (let i = 0; i < a.length; i++) if (!m0(a[i], b[i])) return false;
        \\  return true;
        \\};
        \\
    );
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\import String
        \\
        \\
        \\yn : Bool → String
        \\yn b =
        \\    if b then
        \\        "T"
        \\
        \\    else
        \\        "F"
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say
        \\        (String.concat
        \\            [ yn (Prog.asEvidence [ 1, 2 ] [ 1, 2 ])
        \\            , yn (Prog.asEvidence [ 1, 2 ] [ 1, 3 ])
        \\            , yn (Prog.asValue [ 1, 2 ] [ 1, 2 ])
        \\            , yn (Prog.asValue [ 1, 2 ] [ 9 ])
        \\            ]
        \\        )
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Both answers both ways round: the defect crashed on the first, and a
    // sibling forgiving enough to survive it would have answered the second
    // wrong, which is the failure mode worth guarding.
    try w.expectProgram(world.entry_file, .{ .stdout = "TFTF!\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The shape claim the run can only prove by crashing: no evidence slot
    // in the module holds a nullary closure over a binary method. Narrow on
    // purpose — the parameter names are `$p$N` counters and goldening the
    // whole arrow would churn on any change to them.
    const prog_mjs = try w.read("out/_platform/Prog.mjs");
    try testing.expect(std.mem.indexOf(u8, prog_mjs, "() => Prog$eq(") == null);
}

test "an unconstrained `foreign` in value position inside its own module is the bare name" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The other half of §8.2's rule, and the guard on the fix above: a
    // target that takes NO evidence is the bare name, eta-expanding it
    // would be wrong, and a `foreign` now carries a `params` that says how
    // wide the expansion WOULD be. Both positions, so the guard covers the
    // one that reaches `targetValue`:
    //
    //   1. `doubled` — an ordinary function argument;
    //   2. `boxed` — an evidence slot, where `Box`'s `eq` is this module's
    //      own unconstrained `foreign` and §8.2's table says bare name.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/Prog.beni",
        \\import List
        \\import Maybe exposing (Maybe)
        \\
        \\
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure twice : Int → Int
        \\
        \\
        \\pub type Box
        \\    = Box Int
        \\
        \\
        \\pub foreign pure eq : Box, Box → Bool
        \\
        \\
        \\pub doubled : List Int → List Int
        \\doubled xs =
        \\    List.map xs twice
        \\
        \\
        \\pub boxed : Int, Int → Bool
        \\boxed left right =
        \\    (Just (Box left)) == (Just (Box right))
        \\
    );
    try w.write("myplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\export const twice = (n) => n + n;
        \\export const eq = (left, right) => left.a === right.a;
        \\
    );
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\import List
        \\import String
        \\
        \\
        \\yn : Bool → String
        \\yn b =
        \\    if b then
        \\        "T"
        \\
        \\    else
        \\        "F"
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say
        \\        (String.concat
        \\            [ String.fromInt (List.sum (Prog.doubled [ 1, 2, 3 ]))
        \\            , yn (Prog.boxed 1 1)
        \\            , yn (Prog.boxed 1 2)
        \\            ]
        \\        )
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "12TF!\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // Both uses name the import directly; neither is wrapped.
    const prog_mjs = try w.read("out/_platform/Prog.mjs");
    try testing.expect(std.mem.indexOf(u8, prog_mjs, "List$map(xs$1, Prog$twice)") != null);
    try testing.expect(std.mem.indexOf(u8, prog_mjs, "Maybe$Maybe$$eq(Prog$eq,") != null);
}

test "--library needs no main, writes no entry file, and roots at the exported surface" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §2 and §9's third root bullet. A library has no `main`
    // and its callers are not in the build, so its public surface is its
    // root set — and `--library` is not in `--release`'s and
    // `--source-maps`' company: it lands with §9 and does something the day
    // it lands.
    //
    // Three claims in one build, and each of them is a thing an
    // application build does differently:
    //
    //   1. `missing_main` does not fire, though nothing here declares one;
    //   2. no `out/_main.mjs` is written — it is the entry file and there is
    //      no entry;
    //   3. `exported` survives although nothing in the build calls it,
    //      while `private`, which is not exported and which nothing
    //      reaches, does not. `helper` is the control in the other
    //      direction: not exported either, but reached FROM `exported`, so
    //      it stays.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Lib.beni",
        \\import String
        \\
        \\
        \\helper : Int → Int
        \\helper n =
        \\    n + 1
        \\
        \\
        \\pub exported : Int → String
        \\exported n =
        \\    String.fromInt (helper n)
        \\
        \\
        \\private : Int → Int
        \\private n =
        \\    n * 2
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--library", "--out=out", "Lib.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expectEqual(@as(usize, 0), r.diagnostics.len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists(world.entry_file));
    const js = try w.read("out/Lib.mjs");
    try testing.expect(std.mem.indexOf(u8, js, "Lib$exported") != null);
    try testing.expect(std.mem.indexOf(u8, js, "Lib$helper") != null);
    try testing.expect(std.mem.indexOf(u8, js, "Lib$private") == null);
    // The same program built as an APPLICATION is the contrast, and it is
    // the whole reason the flag exists: with no `main` there is nothing to
    // root at, so the build refuses rather than emitting an empty tree.
    const app = try w.run(&.{ "build", "--platform=node", "--out=app", "Lib.beni" });
    try testing.expectEqual(@as(u8, 1), app.exit_code);
    try testing.expectEqual(diagnostic.Code.missing_main, app.diagnostics[0].code);
}

test "a --library --release build keeps every core/Schema value it exports, even one called once" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `core/Schema` exports each core-private value the specialised path
    // calls from other modules (`schema.md` §6) when it survives. Inside
    // `core/Schema` one may be called once: a composed maker's worker calls
    // `belowBackward` once. A release build writes a function called from
    // one place where it is called (`backend.md` §9), and it did that to
    // such a value too, so no declaration was left. A `--library` build,
    // whose modules are files of their own, then exported a name its file
    // never declared, and Node refused to load the module at all.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Lib.beni",
        \\import Schema
        \\
        \\
        \\pub schema Point =
        \\    x : Int
        \\    y : Int
        \\
        \\
        \\pub shown : Point.Type → String
        \\shown p =
        \\    case Point.print p of
        \\        Ok text →
        \\            text
        \\
        \\        Err _ →
        \\            "failed"
        \\
    );
    try w.write("check.mjs",
        \\await import("./out/Lib.mjs");
        \\console.log("loaded");
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--library", "--release", "--out=out", "Lib.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try w.expectProgram("check.mjs", .{ .stdout = "loaded\n" });
}

test "`main` is resolved per platform: it must exist and have the platform's Program type" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    try w.write("Main.beni", "pub x : Int\nx =\n    1\n");
    const absent = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    try w.write("Main.beni", "main : Int\nmain =\n    1\n");
    const wrong = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    try w.write("Main.beni", "import Node\n\n\nmain =\n    Node.print \"x\"\n");
    const unannotated = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), absent.exit_code);
    try testing.expectEqual(@as(usize, 1), absent.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.missing_main, absent.diagnostics[0].code);
    try testing.expect(std.mem.indexOf(u8, absent.diagnostics[0].message, "Node.Program") != null);
    // An absence has no token (`boundary.md` §5): the whole-file 1:1 of the
    // first app module by path, and no excerpt. It used to underline the
    // file's FIRST TOKEN, which in the corpus golden is an `import`.
    try testing.expectEqualStrings("Main.beni", absent.diagnostics[0].span.file);
    try testing.expectEqual(@as(u32, 1), absent.diagnostics[0].span.start.line);
    try testing.expectEqual(@as(u32, 1), absent.diagnostics[0].span.start.col);

    try testing.expectEqual(@as(u8, 1), wrong.exit_code);
    try testing.expectEqual(@as(usize, 1), wrong.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.main_not_program, wrong.diagnostics[0].code);
    // **The type is named as the author could write it** (`checker.md`
    // §8.2): the user wrote `Int`, so the message says `Int`. It used to
    // print the resolver's `Basics.Int`, which is a name no beni source may
    // contain. `Node.Program` keeps its qualifier, because this module has
    // no import that would let `Program` be read bare.
    try testing.expect(std.mem.indexOf(u8, wrong.diagnostics[0].message, "annotated `Int`") != null);
    try testing.expect(std.mem.indexOf(u8, wrong.diagnostics[0].message, "Basics.Int") == null);
    try testing.expect(std.mem.indexOf(u8, wrong.diagnostics[0].message, "`Node.Program`") != null);

    try testing.expectEqual(@as(u8, 1), unannotated.exit_code);
    try testing.expectEqual(@as(usize, 1), unannotated.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.main_not_program, unannotated.diagnostics[0].code);
    try testing.expect(std.mem.indexOf(u8, unannotated.diagnostics[0].message, "needs a type annotation") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "two `main`s are TWO MAINS, naming both modules and both locations" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A build is a pair of ONE entry point and ONE platform
    // (`boundary.md` §5.3), so a project with two `main`s is two builds. It
    // used to be reported under `missing_main`, whose title — MISSING MAIN —
    // says the opposite of the message printed underneath it, and whose code
    // told a tool routing on it that the project had no entry point when it
    // had two.
    //
    // This cannot be a corpus fixture: the corpus walker passes no
    // `--platform`, and a build that must FAIL has no kind (`plans/
    // coverage-audit.md` Part A).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "main"
        \\
    );
    try w.write("Other.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "other"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni", "Other.beni" });
    // The same project with the two paths the other way round. Module index
    // comes from the SORTED path and never from argument or completion order
    // (CLAUDE.md rule 5), so which of the two is "the first" must not move.
    const swapped = try w.run(&.{ "build", "--platform=node", "--out=out", "Other.beni", "Main.beni" });
    // `--library` turns off the requirement for a `main`, and a second one
    // with it (`backend.md` §2): both are exported and neither is an entry
    // point.
    const library = try w.run(&.{ "build", "--platform=node", "--library", "--out=lib", "Main.beni", "Other.beni" });
    // `check --platform` is handed paths rather than a build pair, so it
    // does not look for an entry point at all (`boundary.md` §5.3).
    const checked = try w.run(&.{ "check", "--platform=node", "Main.beni", "Other.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .duplicate_main,
        .severity = .@"error",
        .span = .{
            .file = "Other.beni",
            .start = .{ .line = 5, .col = 1 },
            .end = .{ .line = 5, .col = 5 },
        },
        .title = "TWO MAINS",
        .message =
        \\This project has more than one `main`.
        \\
        \\`Main` declares one at `Main.beni:5:1` and `Other` another at
        \\`Other.beni:5:1`. A build is a pair of ONE entry point and ONE platform
        \\(`docs/design/boundary.md` §5.3), so two entry points are two builds: give
        \\each its own, or pass `--library` if this project is not a program.
        ,
    }, r.diagnostics[0]);
    try testing.expectEqualStrings(r.stderr, swapped.stderr);

    try testing.expectEqual(@as(u8, 0), library.exit_code);
    try testing.expectEqualStrings("", library.stderr);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqualStrings("", checked.stderr);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
    try testing.expect(w.exists("lib/Main.mjs"));
    try testing.expect(w.exists("lib/Other.mjs"));
    try testing.expect(!w.exists("lib/_main.mjs"));
}

test "a `?` nothing reaches is not lowered, so nothing it needs is emitted" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §5: elimination decides what is WRITTEN, never what is
    // CHECKED, and a declaration nobody reaches is never lowered at all.
    //
    // This scenario was written when `?` was the construct that made that
    // observable — it raised a LOWERING diagnostic, and an unreachable
    // declaration containing one still built clean, which is the sharpest
    // possible proof that nothing lowered it. `?` compiles now, so
    // what is left to observe is the emitted file: `parse` is the only
    // thing in this module that imports `String.toInt`, and neither the
    // declaration, nor its `?`, nor the import survives. The claim is
    // unchanged and one of its two witnesses is gone.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\pub parse : String → Maybe Int
        \\parse text =
        \\    Just (String.toInt text? + 1)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "x"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expectEqual(@as(usize, 0), r.diagnostics.len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // And `pub` bought `parse` nothing: §9 roots an application build at
    // `main` alone, because `pub` is a MODULE boundary and not a PROGRAM
    // one, and rooting at it would pin all of core forever.
    const js = try w.read("out/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, js, "parse") == null);
    // Nothing the `?` would have emitted is there either: no import of the
    // value it calls, and no early return of a `Nothing` (`backend.md` §4).
    try testing.expect(std.mem.indexOf(u8, js, "toInt") == null);
    try testing.expect(std.mem.indexOf(u8, js, "Nothing") == null);
}

test "a project that does not check writes nothing" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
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
    const r = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.kind_mismatch, r.diagnostics[0].code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // Nothing is emitted until the whole project checks clean: a stale
    // `out/` that looks fresh is what a watch process would serve.
    try testing.expect(!w.exists("out"));
    try testing.expectEqualStrings("", r.stdout);
}

// `build --out` must not only ever add to the directory, or a module the
// program stopped using would stay in `out/` beside it. `backend.md` §2, *The output directory holds what the last
// build wrote*: a build removes what the previous one wrote and it did not,
// through `_manifest.txt`, and touches nothing it never wrote.
test "a rebuild into the same --out holds exactly a fresh build's files, and a user's file survives" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Half.beni", "pub half : Int → Int\nhalf n =\n    n // 2\n");
    try w.write("src/Deep/Half.beni", "pub quarter : Int → Int\nquarter n =\n    n // 4\n");
    try w.write("src/Main.beni", "import Node exposing (Program)\nimport Dict\nimport Half\nimport Deep.Half\nimport String\n\n\nmain : Program\nmain =\n    Node.printLines [ String.fromInt (Deep.Half.quarter (Half.half (Dict.size (Dict.singleton 1 2)))) ]\n");
    const first = try w.run(&.{ "build", "--platform=node", "--out=out", "--root=src", "src" });
    try testing.expectEqual(@as(u8, 0), first.exit_code);
    try testing.expect(w.exists("out/Half.mjs"));
    try testing.expect(w.exists("out/Deep/Half.mjs"));
    try testing.expect(w.exists("out/_core/Dict.mjs"));
    // Files beni never wrote: one beside its output, one inside a directory
    // it writes into.
    try w.write("out/README.txt", "mine\n");
    try w.write("out/_core/notes.txt", "also mine\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    try w.write("src/Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines [ \"x\" ]\n");
    const second = try w.run(&.{ "build", "--platform=node", "--out=out", "--root=src", "src/Main.beni" });
    const fresh = try w.run(&.{ "build", "--platform=node", "--out=fresh", "--root=src", "src/Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), second.exit_code);
    try testing.expectEqualStrings("", second.stderr);
    try testing.expectEqual(@as(u8, 0), fresh.exit_code);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "x\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // `out/` is `fresh/` plus the two files beni never wrote, and the
    // directory `Deep/` its removal emptied is gone too.
    const want = try w.listFiles("fresh");
    var expected: std.ArrayList([]const u8) = .empty;
    defer expected.deinit(testing.allocator);
    try expected.appendSlice(testing.allocator, want);
    try expected.appendSlice(testing.allocator, &.{ "README.txt", "_core/notes.txt" });
    std.mem.sort([]const u8, expected.items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lessThan);
    const got = try w.listFiles("out");
    try testing.expectEqual(expected.items.len, got.len);
    for (expected.items, got) |e, g| try testing.expectEqualStrings(e, g);
    try testing.expect(!w.exists("out/Deep"));
    try testing.expectEqualStrings("mine\n", try w.read("out/README.txt"));
    try testing.expectEqualStrings("also mine\n", try w.read("out/_core/notes.txt"));
    // The record lists what this build wrote, and only that.
    try testing.expectEqualStrings(try w.read("fresh/_manifest.txt"), try w.read("out/_manifest.txt"));
}

test "a file beni wrote and the user then edited, or a record line leaving --out, is never removed" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Half.beni", "pub half : Int → Int\nhalf n =\n    n // 2\n");
    try w.write("Main.beni", "import Node exposing (Program)\nimport Half\n\n\nmain : Program\nmain =\n    Node.printLines [ String.fromInt (Half.half 4) ]\n");
    const first = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni", "Half.beni" });
    try testing.expectEqual(@as(u8, 0), first.exit_code);
    // The user edits a file beni wrote, and someone appends a line to the
    // record naming a file outside `--out`.
    try w.write("out/Half.mjs", "// edited by hand\n");
    try w.write("victim.txt", "outside\n");
    const record = try w.read("out/_manifest.txt");
    try w.write("out/_manifest.txt", try std.mem.concat(w.arena.allocator(), u8, &.{ record, "0000000000000000 ../victim.txt\n" }));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    try w.write("Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines [ \"x\" ]\n");
    const second = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), second.exit_code);
    try testing.expectEqualStrings("", second.stderr);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("// edited by hand\n", try w.read("out/Half.mjs"));
    try testing.expectEqualStrings("outside\n", try w.read("victim.txt"));
    try testing.expect(std.mem.indexOf(u8, try w.read("out/_manifest.txt"), "Half.mjs") == null);
}

test "a refused build removes nothing and leaves the record as it was" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Half.beni", "pub half : Int → Int\nhalf n =\n    n // 2\n");
    try w.write("Main.beni", "import Node exposing (Program)\nimport Half\n\n\nmain : Program\nmain =\n    Node.printLines [ String.fromInt (Half.half 4) ]\n");
    const first = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni", "Half.beni" });
    try testing.expectEqual(@as(u8, 0), first.exit_code);
    const before = try w.listFiles("out");
    const record = try w.read("out/_manifest.txt");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    try w.write("Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.print 7\n");
    const r = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(diagnostic.Code.kind_mismatch, r.diagnostics[0].code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    const after = try w.listFiles("out");
    try testing.expectEqual(before.len, after.len);
    for (before, after) |b, a| try testing.expectEqualStrings(b, a);
    try testing.expectEqualStrings(record, try w.read("out/_manifest.txt"));
}

// The stale pass must not compare an old record's paths with the new
// build's byte for byte. A build writing `Zz.mjs`, then one writing
// `ZZ.mjs`: on APFS and NTFS those names are ONE file, the second build's
// write lands in it, and a byte-for-byte pass would read the file just
// written, find the first build's hash (a `--release` module of identical
// content has it) and delete it. Linux cannot fold case, so the
// case-folding file system is simulated the way it behaves: `ZZ.mjs` is made
// a second name (a hard link) of `Zz.mjs` before the second build, so the
// write goes into the one file under either name. `--out` is absolute so
// that the harness's own folding check (`world.zig`), which would see the
// two names, leaves this tree to the scenario.
test "a stale path that is the same file as a written one under case folding is not removed" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeCaseRename(&w);
    const out = try std.fmt.allocPrint(w.arena.allocator(), "--out={s}/out", .{try w.projectPath()});
    const first = try w.run(&.{ "build", "--platform=node", "--release", "--library", out, "--root=one", "one" });
    try testing.expectEqual(@as(u8, 0), first.exit_code);
    try w.hardLink("out/Zz.mjs", "out/ZZ.mjs");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const second = try w.run(&.{ "build", "--platform=node", "--release", "--library", out, "--root=two", "two" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), second.exit_code);
    try testing.expectEqualStrings("", second.stderr);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The one file keeps both of its names: on APFS, the one name it has.
    try testing.expect(w.exists("out/Zz.mjs"));
    try testing.expectEqual(@as(u64, 2), try w.linkCount("out/ZZ.mjs"));
    const record = try w.read("out/_manifest.txt");
    try testing.expect(std.mem.indexOf(u8, record, " ZZ.mjs\n") != null);
    try testing.expect(std.mem.indexOf(u8, record, " Zz.mjs\n") == null);
}

// The other half: where the two names are two files — Linux, and any
// case-sensitive file system — the older is stale like any other and goes,
// so `--out` is still exactly what a fresh build writes.
test "a stale path equal to a written one under case folding but another file is removed" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeCaseRename(&w);
    const first = try w.run(&.{ "build", "--platform=node", "--release", "--library", "--out=out", "--root=one", "one" });
    try testing.expectEqual(@as(u8, 0), first.exit_code);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const second = try w.run(&.{ "build", "--platform=node", "--release", "--library", "--out=out", "--root=two", "two" });
    const fresh = try w.run(&.{ "build", "--platform=node", "--release", "--library", "--out=fresh", "--root=two", "two" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), second.exit_code);
    try testing.expectEqualStrings("", second.stderr);
    try testing.expectEqual(@as(u8, 0), fresh.exit_code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    const want = try w.listFiles("fresh");
    const got = try w.listFiles("out");
    try testing.expectEqual(want.len, got.len);
    for (want, got) |a, b| try testing.expectEqualStrings(a, b);
    try testing.expect(!w.exists("out/Zz.mjs"));
}

/// Two projects that differ only by the case of one module's name, `Zz` and
/// `ZZ`, with byte-identical `--release --library` output for it. Both sort
/// after `Main`, so their one export gets the same short name; `Ab` and `AB`
/// do not (`const b` against `const c`), and a hash would then tell them
/// apart where APFS does not. `--library`, because a release APPLICATION is
/// one scope-hoisted file and writes no module file to collide
/// (`backend.md` §9).
fn writeCaseRename(w: *World) !void {
    const lib = "pub one : Int\none =\n    1\n";
    try w.write("one/Zz.beni", lib);
    try w.write("one/Main.beni", "import Node exposing (Program)\nimport Zz\nimport String\n\n\nmain : Program\nmain =\n    Node.printLines [ String.fromInt Zz.one ]\n");
    try w.write("two/ZZ.beni", lib);
    try w.write("two/Main.beni", "import Node exposing (Program)\nimport ZZ\nimport String\n\n\nmain : Program\nmain =\n    Node.printLines [ String.fromInt ZZ.one ]\n");
}

// A `_manifest.txt` in `--out` that beni did not write must not read as an
// empty record and be overwritten. `backend.md` §2: a file of that name that does not parse as
// beni's record refuses the build before anything is written.
test "a _manifest.txt beni did not write refuses the build and nothing is written" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines [ \"x\" ]\n");
    try w.write("out/_manifest.txt", "my own notes\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .unknown_output_record,
        .severity = .@"error",
        .span = .{ .file = "out/_manifest.txt", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
        .title = "UNKNOWN FILE IN THE OUTPUT DIRECTORY",
        .message = "The output directory already holds a `_manifest.txt` that beni did not write.\n" ++
            "\n" ++
            "A build records the files it writes in `out/_manifest.txt` and, on the next\n" ++
            "build, removes the ones that build no longer writes (`docs/design/backend.md`\n" ++
            "§2). This file does not begin with `beni-manifest 1`, or has a line that is not\n" ++
            "a record line, so it is somebody else's, and writing the record would overwrite\n" ++
            "it. Nothing was written. Move the file, or build into another directory with\n" ++
            "`--out`.",
    }, r.diagnostics[0]);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("my own notes\n", try w.read("out/_manifest.txt"));
    const left = try w.listFiles("out");
    try testing.expectEqual(@as(usize, 1), left.len);
    try testing.expectEqualStrings("_manifest.txt", left[0]);
}

// A `_manifest.txt` in `--out` that cannot be read (mode 000) says nothing
// about whose it is: the build reports the read failure, as it does for a
// source it cannot read, and writes nothing. It was reported as a file
// "that does not begin with `beni-manifest 1`", which nobody could tell.
test "an unreadable _manifest.txt refuses the build as a read failure and nothing is written" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines [ \"x\" ]\n");
    try w.write("out/_manifest.txt", "beni-manifest 1\n");
    if (!try w.makeUnreadable("out/_manifest.txt")) {
        std.debug.print("skipping: chmod 000 did not make the file unreadable (running as root?)\n", .{});
        return;
    }

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--diagnostics=json", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), r.exit_code);
    try testing.expectEqualStrings("beni: cannot read 'out/_manifest.txt': AccessDenied\n", r.stderr);
    try testing.expectEqualStrings("", r.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    const left = try w.listFiles("out");
    try testing.expectEqual(@as(usize, 1), left.len);
    try testing.expectEqualStrings("_manifest.txt", left[0]);
}

// beni makes no symbolic link in `--out`, so one there is somebody else's,
// and writing its path would write wherever it points. A dangling
// `_manifest.txt` link read as "no record", and the build wrote the record
// through it, creating the link's target outside `--out`. The link is
// refused, named, before anything is written.
test "a _manifest.txt that is a symbolic link refuses the build and nothing is written through it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines [ \"x\" ]\n");
    try w.createDir("elsewhere");
    try w.symlink("../elsewhere/manifest", "out/_manifest.txt");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqualDeep(&[_]diagnostic.Diagnostic{.{
        .code = .unknown_output_record,
        .severity = .@"error",
        .span = .{ .file = "out/_manifest.txt", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
        .title = "UNKNOWN FILE IN THE OUTPUT DIRECTORY",
        .message = "`out/_manifest.txt` is a symbolic link, and beni never makes one in the output\n" ++
            "directory, so it is somebody else's.\n" ++
            "\n" ++
            "This build writes that file, and writing through the link would write into\n" ++
            "whatever it points at, which may be outside the output directory altogether.\n" ++
            "Nothing was written. Remove the link, or build into another directory with\n" ++
            "`--out`.",
    }}, r.diagnostics);
    try testing.expectEqualStrings("", r.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("elsewhere/manifest"));
    try testing.expectEqual(@as(usize, 0), (try w.listFiles("elsewhere")).len);
    // The link is left as it was, and nothing else is in `--out`
    // (`listFiles` lists regular files only).
    try testing.expectEqual(std.Io.File.Kind.sym_link, try w.kind("out/_manifest.txt"));
    try testing.expectEqual(@as(usize, 0), (try w.listFiles("out")).len);
}

// The same rule for a directory the build writes into: `out/_platform` a
// link to a directory elsewhere would put the platform's runtime there. The
// link is named, with the file the build would have written through it.
test "an output directory that is a symbolic link refuses the build and nothing is written through it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines [ \"x\" ]\n");
    try w.createDir("elsewhere");
    try w.symlink("../elsewhere", "out/_platform");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqualDeep(&[_]diagnostic.Diagnostic{.{
        .code = .unknown_output_record,
        .severity = .@"error",
        .span = .{ .file = "out/_platform", .start = .{ .line = 1, .col = 1 }, .end = .{ .line = 1, .col = 1 } },
        .title = "UNKNOWN FILE IN THE OUTPUT DIRECTORY",
        .message = "`out/_platform` is a symbolic link, and beni never makes one in the output\n" ++
            "directory, so it is somebody else's.\n" ++
            "\n" ++
            "This build writes `out/_platform/Node.mjs` inside it, and writing through the\n" ++
            "link would write into whatever it points at, which may be outside the output\n" ++
            "directory altogether. Nothing was written. Remove the link, or build into\n" ++
            "another directory with `--out`.",
    }}, r.diagnostics);
    try testing.expectEqualStrings("", r.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(usize, 0), (try w.listFiles("elsewhere")).len);
    try testing.expectEqual(std.Io.File.Kind.sym_link, try w.kind("out/_platform"));
    try testing.expect(!w.exists("out/_main.mjs"));
    try testing.expect(!w.exists("out/Main.mjs"));
    try testing.expect(!w.exists("out/_manifest.txt"));
}

// A record that cannot be written is reported by its own path, as every
// other output is: an `--out` whose mode forbids creating files failed as
// "cannot write 'out'", the directory's name, which says nothing of which
// file the build was writing.
test "a _manifest.txt that cannot be written is reported by its own path" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines [ \"x\" ]\n");
    try w.createDir("out");
    defer w.restoreDirMode("out");
    if (!try w.makeDirUnwritable("out")) {
        std.debug.print("skipping: chmod 555 did not make the directory unwritable (running as root?)\n", .{});
        return;
    }

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=node", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), r.exit_code);
    try testing.expectEqualStrings("beni: cannot write 'out/_manifest.txt': AccessDenied\n", r.stderr);
    try testing.expectEqualStrings("", r.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(usize, 0), (try w.listFiles("out")).len);
}

test "--release writes a map only when asked, and asking changes no byte of the code" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §2, §11.2: `--release` alone writes no map and no
    // comment line, and `--no-source-maps` says so. `--source-maps` writes
    // the same code: each file it maps has one comment line more and a map
    // beside it, and every other file is byte for byte the same. Both
    // layouts: an application is one scope-hoisted file, a library one
    // file per module. The maps do not depend on `--jobs` (rule 5).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Aid.beni",
        \\import String
        \\
        \\
        \\pub label : Int → String
        \\label n =
        \\    doubled =
        \\        n * 2
        \\    "n = " ++ String.fromInt (doubled + doubled)
        \\
    );
    try w.write("Main.beni",
        \\import Aid
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines [ Aid.label 1, Aid.label 20 ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=plain", "Main.beni", "Aid.beni" }, .{ .raw_diagnostics = true });
    const stated = try w.runWith(&.{ "build", "--platform=node", "--release", "--no-source-maps", "--out=stated", "Main.beni", "Aid.beni" }, .{ .raw_diagnostics = true });
    const many = try w.runWith(&.{ "build", "--platform=node", "--release", "--source-maps", "--jobs=8", "--out=mapped", "Main.beni", "Aid.beni" }, .{ .raw_diagnostics = true });
    const one = try w.runWith(&.{ "build", "--platform=node", "--release", "--source-maps", "--jobs=1", "--out=one", "Main.beni", "Aid.beni" }, .{ .raw_diagnostics = true });
    const lib = try w.runWith(&.{ "build", "--platform=node", "--release", "--library", "--out=lib", "Aid.beni" }, .{ .raw_diagnostics = true });
    const lib_mapped = try w.runWith(&.{ "build", "--platform=node", "--release", "--library", "--source-maps", "--out=lib-mapped", "Aid.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for ([_]world.Result{ plain, stated, many, one, lib, lib_mapped }) |r| try expectBuilt(r);
    try w.expectProgram("plain/_main.mjs", .{ .stdout = "n = 4\nn = 80\n" });
    try w.expectProgram("mapped/_main.mjs", .{ .stdout = "n = 4\nn = 80\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    for ([_][]const u8{ "plain", "lib" }) |dir| for (try w.listFiles(dir)) |path| {
        try testing.expect(!std.mem.endsWith(u8, path, ".map"));
        const bytes = try w.read(try std.fmt.allocPrint(w.arena.allocator(), "{s}/{s}", .{ dir, path }));
        try testing.expect(std.mem.indexOf(u8, bytes, "sourceMappingURL") == null);
    };
    try expectSameTree(&w, "plain", "stated");
    // The application's one map is the hoisted file's; the library's, one
    // per emitted module.
    try testing.expectEqual(@as(usize, 1), try expectMappedTree(&w, "plain", "mapped"));
    try testing.expect(try expectMappedTree(&w, "lib", "lib-mapped") >= 2);
    try expectSameTree(&w, "mapped", "one");
}

/// `mapped_dir` is `plain_dir` built with `--source-maps` (`backend.md`
/// §11.2): the same files, a mapped one with its comment line after its
/// last byte and its map beside it, and nothing else. The manifest, which
/// lists the maps too, is the one file that differs otherwise. Returns how
/// many maps there are.
fn expectMappedTree(w: *World, plain_dir: []const u8, mapped_dir: []const u8) !usize {
    const arena = w.arena.allocator();
    const plain = try treeOf(w, plain_dir);
    const mapped = try treeOf(w, mapped_dir);
    var maps: usize = 0;
    for (mapped) |name| {
        if (!std.mem.endsWith(u8, name, ".map")) continue;
        maps += 1;
        var beside = false;
        for (plain) |p| beside = beside or std.mem.eql(u8, p, name[0 .. name.len - ".map".len]);
        try testing.expect(beside);
    }
    try testing.expectEqual(plain.len + maps, mapped.len);
    for (plain) |name| {
        if (std.mem.eql(u8, name, "_manifest.txt")) continue;
        const a = try w.read(try std.fmt.allocPrint(arena, "{s}/{s}", .{ plain_dir, name }));
        const b = try w.read(try std.fmt.allocPrint(arena, "{s}/{s}", .{ mapped_dir, name }));
        if (!w.exists(try std.fmt.allocPrint(arena, "{s}/{s}.map", .{ mapped_dir, name }))) {
            try testing.expectEqualStrings(a, b);
            continue;
        }
        const comment = try std.fmt.allocPrint(arena, "//# sourceMappingURL={s}.map\n", .{std.fs.path.basenamePosix(name)});
        try testing.expectEqualStrings(try std.mem.concat(arena, u8, &.{ a, comment }), b);
    }
    return maps;
}

test "a release application is one file with no import or export; --library keeps every module and export" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Twice.twice` is `pub` and reachable, and so is `Twice.inc`, which
    // only `twice` calls. In a development build both are exported. Under
    // `--release` an application's output tree is the whole program, and it
    // is ONE scope-hoisted file (`backend.md` §9): no module imports another,
    // so nothing is exported at all, and the runtime's `node:process` is the
    // only `import`. A `--library` build's exports are its public surface
    // (`backend.md` §9's *Roots*) and are all kept, one module to a file.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Twice.beni",
        \\pub inc : Int → Int
        \\inc n =
        \\    n + 1
        \\
        \\
        \\pub twice : Int → Int
        \\twice n =
        \\    inc (inc n)
        \\
    );
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\import Twice
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (Twice.twice 40))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=node", "--release", "--out=out", "Main.beni", "Twice.beni" }, .{ .raw_diagnostics = true });
    const lib = try w.runWith(&.{ "build", "--platform=node", "--release", "--library", "--out=lib", "Main.beni", "Twice.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
    try expectBuilt(lib);
    const tree = try treeOf(&w, "out");
    try testing.expectEqual(@as(usize, 2), tree.len);
    try testing.expectEqualStrings("_main.mjs", tree[0]);
    try testing.expectEqualStrings("_manifest.txt", tree[1]);
    const one = try w.read("out/_main.mjs");
    // No import at all since the `node` runtime is beni (2026-11-03): the
    // hand-written runtime imported `node:process`, the module reads the
    // global.
    try testing.expect(std.mem.startsWith(u8, one, "const ") or std.mem.startsWith(u8, one, "let "));
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, one, "\n"));
    try testing.expectEqual(@as(usize, 0), std.mem.count(u8, one, "import"));
    try testing.expect(std.mem.indexOf(u8, one, "export") == null);
    try testing.expect(std.mem.endsWith(u8, try w.read("lib/Twice.mjs"), ";export{e,c};\n"));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "42\n" });
}

/// A platform whose hand-written JavaScript has what a release build must
/// keep exactly — a regular expression with spaces in it, a template literal
/// nesting another, a helper named only inside a substitution — and what
/// it may drop: comments, an export the program never imports and the
/// helper only that export uses (backend.md §9, *Hand-written JavaScript
/// under `--release`*).
fn writeHandPlatform(w: *World) !void {
    try w.write("hand/beni.json",
        \\{ "platform": true, "name": "hand", "program": "Hand.Program", "runtime": "run.js" }
    );
    try w.write("hand/Hand.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure shout : String → Program
        \\
    );
    try w.write("hand/Hand.js", hand_sibling);
    try w.write("hand/run.js", hand_runtime);
    try w.write("Main.beni",
        \\import Hand exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Hand.say "a  b   c"
        \\
    );
}

const hand_sibling =
    \\// The sibling of `Hand.beni`.
    \\
    \\const spaces = / +/g;
    \\
    \\/* Named only inside a substitution below. */
    \\const upper = (s) => s.toUpperCase();
    \\
    \\// Used only by `shout`, which the program never calls.
    \\const exclaim = (s) => `${s}!`;
    \\
    \\export const say = (line) => ({
    \\  text: `[${ upper(line.replace(spaces, " ")) }] ${ `(${ line.length })` }`,
    \\});
    \\
    \\export const shout = (line) => ({ text: exclaim(line) });
    \\
;

const hand_runtime =
    \\import process from "node:process";
    \\
    \\// Writes the program's one line.
    \\export const run = (program) => {
    \\  process.stdout.write(program.text + "\n");
    \\};
    \\
    \\export const unused = () => process.exit(3);
    \\
;

test "a release build compacts hand-written JavaScript and cuts it to what the program imports" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHandPlatform(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=hand", "--release", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
    // One scope-hoisted file (`backend.md` §9, *One scope-hoisted file
    // under `--release`*), in the order ES would evaluate the multi-file
    // layout: the runtime, which the entry file imports first, then the
    // sibling, then `Main`, then the entry's own call.
    //
    // Names: the emitted modules' first — `say` as `Main` imports it, `a`,
    // and `main`, `b` — then the hand-written files' top-level bindings in
    // file order and source order: the runtime's `run`, `c`, the sibling's
    // `spaces` and `upper`, `d` and `e`. Every other name of a hand-written
    // file is renamed around its file's (research 40's A2).
    //
    // The runtime: `run` is what the entry file calls; `unused` is nobody's.
    // Its `import` of `node:process` goes to the top of the file, and
    // `process`, bound by it, keeps its name. The block loses its last `;`
    // (A3).
    //
    // The sibling: the regular expression and both template literals are
    // as written; `upper` survives because a substitution names it; `shout`,
    // `exclaim` and every comment are gone; `text`, an object key, is not a
    // binding.
    try testing.expectEqualStrings(
        \\import process from"node:process";const c=a=>{process.stdout.write(a.text+"\n")};const d=/ +/g;const e=c=>c.toUpperCase();const a=b=>({text:`[${e(b.replace(d," "))}] ${`(${b.length})`}`,});const b=a("a  b   c");c(b);
        \\
    , try w.read("out/_main.mjs"));
    try testing.expectEqual(@as(usize, 2), (try treeOf(&w, "out")).len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "[A B C] (8)\n" });
}

test "a sibling whose names cannot move keeps its own module in a release application" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A sibling that mentions `class` is one A2 renames nothing in
    // (research 40 §7), so its top-level names could collide with the one
    // scope's. It is declined: written as the multi-file layout writes it,
    // and imported by the one file. Evaluating it does nothing (every
    // top-level statement is a function), so evaluating it before the rest
    // of the program rather than where it stood is invisible (`backend.md`
    // §9, *One scope-hoisted file under `--release`*).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHandPlatform(&w);
    try w.write("hand/Hand.js",
        \\export const say = (line) => {
        \\  const Line = class {};
        \\  return Object.assign(new Line(), { text: `<${line}>` });
        \\};
        \\
        \\export const shout = (line) => ({ text: line });
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=hand", "--release", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
    try testing.expectEqualStrings(
        \\import process from"node:process";import{say as a}from"./_platform/Hand.foreign.mjs";const c=a=>{process.stdout.write(a.text+"\n")};const b=a("a  b   c");c(b);
        \\
    , try w.read("out/_main.mjs"));
    try testing.expect(w.exists("out/_platform/Hand.foreign.mjs"));
    try testing.expectEqual(@as(usize, 3), (try treeOf(&w, "out")).len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "<a  b   c>\n" });
}

test "a sibling that must keep its module and does something when evaluated keeps the multi-file layout" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // As above, but the sibling's `started` calls a function when the
    // sibling is evaluated. A module of its own is evaluated before the
    // whole of the one file, which moves that call; `backend.md` §9 then
    // writes the program as it would without hoisting, one module per file.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHandPlatform(&w);
    try w.write("hand/Hand.js",
        \\const started = Date.now();
        \\
        \\export const say = (line) => {
        \\  const Line = class {};
        \\  return Object.assign(new Line(), { text: started > 0 ? line : "" });
        \\};
        \\
        \\export const shout = (line) => ({ text: line });
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=hand", "--release", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
    try testing.expect(w.exists("out/Main.mjs"));
    try testing.expect(w.exists("out/_platform/run.foreign.mjs"));
    try testing.expect(std.mem.startsWith(u8, try w.read("out/_main.mjs"), "import{run}from\"./_platform/run.foreign.mjs\";\n"));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "a  b   c\n" });
}

test "a sibling export that is also an object key keeps its name and is aliased in a release application" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `say` stands before `:` as a key, where renaming the name would rename
    // the key, so A2 keeps it as written (research 40 §7). In the one scope
    // it is `say`, and `Main`, which imports it under a short name, reads it
    // through `let <short>=say;` after the sibling (`backend.md` §9) — a
    // copy, sound because nothing assigns `say`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHandPlatform(&w);
    try w.write("hand/Hand.js",
        \\const table = { say: "!" };
        \\
        \\export const say = (line) => ({ text: line + table.say });
        \\
        \\export const shout = (line) => ({ text: line });
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=hand", "--release", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
    try testing.expectEqualStrings(
        \\import process from"node:process";const c=a=>{process.stdout.write(a.text+"\n")};const d={say:"!"};const say=a=>({text:a+d.say});const a=say;const b=a("a  b   c");c(b);
        \\
    , try w.read("out/_main.mjs"));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "a  b   c!\n" });
}

test "a release page ships the browser runtime's map only when it maps" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Html.map`'s runtime export is cut from a program that never maps
    // (backend.md §9; research 41 §5.4): no other binding of the runtime
    // may share its name, since a lexical pass counts every mention of a
    // name as a use. The page has a keyed list, so the reconciler that
    // once declared a local `map` is kept.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const page =
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\view : List Int → Html msg
        \\view xs =
        \\    <ul><For each={xs}>{λx → <li>{x}</li>}</For></ul>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program { init = λ⊤ → [ 1, 2 ], update = λmsg model → model, view = view }
        \\
    ;
    try w.write("plain/Main.beni", page);
    try w.write("mapped/Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\view : List Int → Html msg
        \\view xs =
        \\    Html.map (<ul><For each={xs}>{λx → <li>{x}</li>}</For></ul>) λmsg → msg
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program { init = λ⊤ → [ 1, 2 ], update = λmsg model → model, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.runWith(&.{ "build", "--platform=browser", "--release", "--out=plain-out", "plain/Main.beni" }, .{ .raw_diagnostics = true });
    const mapped = try w.runWith(&.{ "build", "--platform=browser", "--release", "--out=mapped-out", "mapped/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(plain);
    try expectBuilt(mapped);
    // A release application is one scope-hoisted file, so names are gone;
    // `Html.map`'s kind is the one object literal with an `up` key.
    const plain_js = try w.read("plain-out/_main.mjs");
    const mapped_js = try w.read("mapped-out/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, plain_js, "up:") == null);
    try testing.expect(std.mem.indexOf(u8, mapped_js, "up:") != null);
}

test "a release page ships the hosted program's loop only when it mounts one" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The dispatcher, the after-render phase and `flush`'s guards are a
    // hosted program's (`boundary.md` §9.8): a page that mounts only
    // `Browser.program` must not ship them, so the runtime's always-kept
    // loop may not name them (research 40 §8, rule 2). Each of them
    // guards with `try`/`finally`, which nothing else an empty page keeps
    // writes.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("plain/Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\view : Int → Html msg
        \\view _ =
        \\    <></>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program { init = λ⊤ → 0, update = λmsg model → model, view = view }
        \\
    );
    try w.write("hosted/Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\view : Int → Html msg
        \\view _ =
        \\    <></>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.hosted { init = λhost → 0, update = λhost msg model → model, settle = λhost model → model, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.runWith(&.{ "build", "--platform=browser", "--release", "--out=plain-out", "plain/Main.beni" }, .{ .raw_diagnostics = true });
    const hosted = try w.runWith(&.{ "build", "--platform=browser", "--release", "--out=hosted-out", "hosted/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(plain);
    try expectBuilt(hosted);
    const plain_js = try w.read("plain-out/_main.mjs");
    const hosted_js = try w.read("hosted-out/_main.mjs");
    // Every page guards `run` and `flush` with a `try … finally` that stops
    // it on a defect (`boundary.md` §9.8.10 (c)); the hosted loop adds its
    // own three latches, the dispatcher's, the render's and the
    // after-render phase's. The last two only clear `busy`, which nothing
    // of this page reads: their cleanup folds away, and a `try` whose
    // `finally` is empty is its guarded statements (`backend.md` §9,
    // amended 2026-11-06). So the dispatcher's is the one the loop adds.
    try testing.expectEqual(@as(usize, 2), std.mem.count(u8, plain_js, "finally"));
    try testing.expectEqual(@as(usize, 3), std.mem.count(u8, hosted_js, "finally"));
}

test "a page with no delegated event calls no start and ships no listener" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Start data with no pair is no call (`boundary.md` §9.4.5, amended
    // 2026-10-02): `start({})` did nothing, and kept the delegated
    // listener that `start` names, the one `addEventListener` of an
    // empty page.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const head =
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\type Msg
        \\    = Clicked
        \\
        \\
        \\view : Int → Html Msg
        \\view _ =
        \\
    ;
    const tail =
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program { init = λ⊤ → 0, update = λmsg model → model + 1, view = view }
        \\
    ;
    try w.write("quiet/Main.beni", head ++ "    <p>still</p>" ++ tail);
    try w.write("clicks/Main.beni", head ++ "    <button onClick={Clicked}>go</button>" ++ tail);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const quiet = try w.runWith(&.{ "build", "--platform=browser", "--release", "--out=quiet-out", "quiet/Main.beni" }, .{ .raw_diagnostics = true });
    const clicks = try w.runWith(&.{ "build", "--platform=browser", "--release", "--out=clicks-out", "clicks/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(quiet);
    try expectBuilt(clicks);
    try testing.expect(std.mem.indexOf(u8, try w.read("quiet-out/_main.mjs"), "addEventListener") == null);
    try testing.expect(std.mem.indexOf(u8, try w.read("clicks-out/_main.mjs"), "addEventListener") != null);
}

test "a `via` that is not `pub` ships only when a surviving root names its event" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `checker-v2.md` §25.8, amended 2026-10-21: an extractor that is not
    // `pub` is kept by the vocabulary row's name, so it is exported, and
    // its sibling export kept, only when a root that survives names its
    // event. Two such extractors in one vocabulary; the page names one.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("platform/beni.json",
        \\{
        \\  "platform": true,
        \\  "name": "probe",
        \\  "platforms": ["browser"],
        \\  "reexports": ["Html", "Browser"],
        \\  "markup": { "vocabulary": "Probe", "type": "Html.Html" }
        \\}
        \\
    );
    try w.write("platform/Probe.beni",
        \\import Html exposing (Html)
        \\
        \\
        \\pub foreign type Event
        \\
        \\
        \\pub markup text : String → Html msg
        \\
        \\
        \\pub markup map : Html a, (a → b) → Html b
        \\
        \\
        \\pub element "*"
        \\
        \\
        \\pub attribute "*" : String
        \\
        \\
        \\pub event "onProbe" name "probe" via probe : String
        \\
        \\
        \\pub event "onOther" name "other" via other : String
        \\
        \\
        \\foreign impure probe : Event → String
        \\
        \\
        \\foreign impure other : Event → String
        \\
    );
    try w.write("platform/Probe.js",
        \\export const probe = (e) => `dropped ${e.detail}`;
        \\export const other = (e) => `kept ${e.detail}`;
        \\
    );
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\view : String → Html String
        \\view text =
        \\    <button onOther={λvalue → value}>{text}</button>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program { init = λ⊤ → "none", update = λnext _ → next, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const dev = try w.runWith(&.{ "build", "--platform=platform", "--out=dev", "Main.beni" }, .{ .raw_diagnostics = true });
    const release = try w.runWith(&.{ "build", "--platform=platform", "--release", "--out=release", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(dev);
    try expectBuilt(release);
    const vocabulary = try w.read("dev/_platform/Probe.mjs");
    try testing.expect(std.mem.indexOf(u8, vocabulary, "Probe$other") != null);
    try testing.expect(std.mem.indexOf(u8, vocabulary, "Probe$probe") == null);
    const shipped = try w.read("release/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, shipped, "`kept ") != null);
    try testing.expect(std.mem.indexOf(u8, shipped, "`dropped ") == null);
}

/// A page on `Tea.element` whose `update` returns `cmd`, for the two tests
/// below.
fn elementPage(comptime cmd: []const u8) []const u8 {
    return
    \\import Browser
    \\import Cmd
    \\import Html exposing (Html)
    \\import Random
    \\import Sub
    \\import Tea
    \\import Time
    \\
    \\
    \\view : Int → Html msg
    \\view _ =
    \\    <></>
    \\
    \\
    \\main : Browser.Program
    \\main =
    \\    Tea.element { init = λ⊤ → ( 0, Cmd.none ), update = λmsg model → ( model,
    ++ cmd ++
        \\ ), view = view, subscriptions = λ_ → Sub.none }
        \\
    ;
}

test "an element whose commands are all Cmd.none ships no fiber runtime" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Tea.element`'s command table and subscription diff name the fiber
    // runtime only in the arms for `Cmd`'s items and `Sub.Listen`, which a
    // program that never asks for work never builds (`backend.md` §9, *A
    // `case` arm on a constructor nothing builds*). A fiber's record is the
    // one place the runtime writes `interrupted`; the page that performs a
    // command that may wait ships it.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("none/Main.beni", elementPage("Cmd.none"));
    try w.write("waits/Main.beni", elementPage("Cmd.do λ⊤ → Time.sleep (Time.millis 1)"));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const none = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=none-out", "none/Main.beni" }, .{ .raw_diagnostics = true });
    const waits = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=waits-out", "waits/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(none);
    try expectBuilt(waits);
    try testing.expect(std.mem.indexOf(u8, try w.read("none-out/_main.mjs"), "interrupted") == null);
    try testing.expect(std.mem.indexOf(u8, try w.read("waits-out/_main.mjs"), "interrupted") != null);
}

test "an element whose commands never wait ships no fiber runtime" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A command whose body never waits runs with no fiber (`boundary.md`
    // §9.8.11): `Cmd.perform` and `Cmd.keyed` build `Now` and `KeyedNow`
    // for it, decided where the command is made, and the arms that start a
    // fiber are on `Perform` and `Keyed`, which these pages never build.
    // `Random.generate` is `Cmd.task` over `Random.value`, which never
    // waits; the keyed body only sends.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("random/Main.beni", elementPage("Random.generate (Random.int 1 6) λn → n"));
    try w.write("keyed/Main.beni", elementPage("Cmd.keyed ⊤ Cmd.Restart λsend → send 1"));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const random = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=random-out", "random/Main.beni" }, .{ .raw_diagnostics = true });
    const keyed = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=keyed-out", "keyed/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(random);
    try expectBuilt(keyed);
    try testing.expect(std.mem.indexOf(u8, try w.read("random-out/_main.mjs"), "interrupted") == null);
    try testing.expect(std.mem.indexOf(u8, try w.read("keyed-out/_main.mjs"), "interrupted") == null);
}

fn taskPage(comptime cmd: []const u8) []const u8 {
    return
    \\import Browser
    \\import Cmd
    \\import Html exposing (Html)
    \\import Sub
    \\import Task
    \\import Tea
    \\import Time
    \\
    \\
    \\view : Int → Html msg
    \\view _ =
    \\    <></>
    \\
    \\
    \\main : Browser.Program
    \\main =
    \\    Tea.element { init = λ⊤ → ( 0, Cmd.none ), update = λmsg model → ( model,
    ++ cmd ++
        \\ ), view = view, subscriptions = λ_ → Sub.none }
        \\
    ;
}

test "a page whose fibers only wait ships no finaliser walk and no children" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The fiber runtime keeps each capability behind a cell only its entry
    // point writes (`core/Task.beni`): a fiber gets children only from
    // `Task.spawn`, and holds finalisers only once something registers one
    // (`bracket`, `scope`). A page whose body only sleeps uses neither, so
    // its release build keeps `finalizers` only as the fiber record's key,
    // and never makes a fiber's set of children; the pages that bracket and
    // that spawn keep each.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("waits/Main.beni", taskPage("Cmd.do λ⊤ → Time.sleep (Time.millis 1)"));
    try w.write("brackets/Main.beni", taskPage("Cmd.do λ⊤ → Task.bracket (λ⊤ → ⊤) (λ_ _ → ⊤) λ_ → Time.sleep (Time.millis 1)"));
    try w.write("spawns/Main.beni", taskPage("Cmd.do λ⊤ → Task.join (Task.spawn λ⊤ → Time.sleep (Time.millis 1))"));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const waits = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=waits-out", "waits/Main.beni" }, .{ .raw_diagnostics = true });
    const brackets = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=brackets-out", "brackets/Main.beni" }, .{ .raw_diagnostics = true });
    const spawns = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=spawns-out", "spawns/Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(waits);
    try expectBuilt(brackets);
    try expectBuilt(spawns);
    const only_waits = try w.read("waits-out/_main.mjs");
    try testing.expectEqual(@as(usize, 1), std.mem.count(u8, only_waits, "finalizers"));
    try testing.expect(std.mem.indexOf(u8, only_waits, "children=new Set") == null);
    try testing.expect(std.mem.count(u8, try w.read("brackets-out/_main.mjs"), "finalizers") > 1);
    try testing.expect(std.mem.indexOf(u8, try w.read("spawns-out/_main.mjs"), "children=new Set") != null);
}

test "a development build copies hand-written JavaScript byte for byte" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHandPlatform(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=hand", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
    try testing.expectEqualStrings(hand_sibling, try w.read("out/_platform/Hand.foreign.mjs"));
    try testing.expectEqualStrings(hand_runtime, try w.read("out/_platform/run.foreign.mjs"));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "[A B C] (8)\n" });
}

test "--release refuses a build that reaches Debug; the same program builds and logs without the flag" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9's *`Debug` is refused, not pinned* (the owner's
    // decision, 2026-09-19, which is Elm's `--optimize` rule). Three builds
    // of ONE program, which is what makes this a claim about the flag:
    // development builds and logs, `--release` is refused, and the hidden
    // `--allow-debug` builds and logs again.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\report : Int → Int
        \\report n =
        \\    Debug.log "report" (n + 1)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines [ String.fromInt (report 2) ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const dev = try w.run(&.{ "build", "--platform=node", "--out=dev", "Main.beni" });
    const rel = try w.run(&.{ "build", "--platform=node", "--release", "--out=rel", "Main.beni" });
    const allowed = try w.run(&.{ "build", "--platform=node", "--release", "--allow-debug", "--out=allow", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), dev.exit_code);
    try testing.expectEqual(@as(usize, 0), dev.diagnostics.len);

    try testing.expectEqual(@as(u8, 1), rel.exit_code);
    try testing.expectEqual(@as(usize, 1), rel.diagnostics.len);
    // The whole diagnostic: the region is the REFERENCE and not the
    // declaration, and the message names the module, the declaration and
    // which `Debug` value was used.
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .debug_in_release,
        .severity = .@"error",
        .span = .{ .file = "Main.beni", .start = .{ .line = 7, .col = 5 }, .end = .{ .line = 7, .col = 14 } },
        .title = "DEBUG IN A RELEASE BUILD",
        .message =
        \\This `--release` build reaches `Debug`.
        \\
        \\- `Main.beni:7:5` — `Main.report` uses `Debug.log`
        \\
        \\`Debug` is for developing: `toString` reads a value's runtime representation,
        \\which a release build is free to change; a `Debug.log` in a binding nothing
        \\reads is dropped along with the binding; and `todo` crashes. A release build
        \\must behave exactly as the development build does, so it may not reach `Debug`
        \\at all. Remove the call, or build without `--release`.
        ,
    }, rel.diagnostics[0]);

    try testing.expectEqual(@as(u8, 0), allowed.exit_code);
    try testing.expectEqual(@as(usize, 0), allowed.diagnostics.len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // A refused build writes nothing at all — the refusal runs before
    // lowering, so there is not even a half-written tree to clean up.
    try testing.expect(!w.exists("rel"));

    try w.expectProgram("dev/_main.mjs", .{ .stdout = "report: 3\n3\n" });
    try w.expectProgram("allow/_main.mjs", .{ .stdout = "report: 3\n3\n" });
}

test "a Debug call that reachability drops does not refuse the release build" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The other half of the rule (`backend.md` §9): **reachability is the
    // definition of "this build uses it"**, and nothing softer is. `unused`
    // holds a `Debug.log` and nothing reaches it, so §9's walk drops the
    // whole declaration and the build ships no `Debug` — which is exactly
    // what the refusal is about. A source-text test would refuse this
    // program, and would be wrong to.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\unused : Int → Int
        \\unused n =
        \\    Debug.log "unused" n
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "x"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.run(&.{ "build", "--platform=node", "--release", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    try testing.expectEqual(@as(usize, 0), r.diagnostics.len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try w.expectProgram(world.entry_file, .{ .stdout = "x\n" });
    // And the proof that it really was dropped rather than merely quiet:
    // core's `Debug` module is not in the output tree at all.
    try testing.expect(!w.exists("out/_core/Debug.mjs"));
}

test "--release --library refuses Debug reachable from the exported surface, and not below it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9: the rule is the same rule with the same root set as
    // everything else `--library` changes — every name the root package's
    // modules export is a root, so a `Debug` reached from `exported`
    // refuses the build while one under a `private` nothing exports does
    // not. Two libraries, one flag pair, so the difference is the roots and
    // nothing else.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Lib.beni",
        \\pub exported : Int → String
        \\exported n =
        \\    Debug.toString n
        \\
    );
    try w.write("Quiet.beni",
        \\private : Int → String
        \\private n =
        \\    Debug.toString n
        \\
        \\
        \\pub exported : Int → Int
        \\exported n =
        \\    n + 1
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const reached = try w.run(&.{ "build", "--platform=node", "--release", "--library", "--out=lib", "Lib.beni" });
    const quiet = try w.run(&.{ "build", "--platform=node", "--release", "--library", "--out=quiet", "Quiet.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), reached.exit_code);
    try testing.expectEqual(@as(usize, 1), reached.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .debug_in_release,
        .severity = .@"error",
        .span = .{ .file = "Lib.beni", .start = .{ .line = 3, .col = 5 }, .end = .{ .line = 3, .col = 19 } },
        .title = "DEBUG IN A RELEASE BUILD",
        .message =
        \\This `--release` build reaches `Debug`.
        \\
        \\- `Lib.beni:3:5` — `Lib.exported` uses `Debug.toString`
        \\
        \\`Debug` is for developing: `toString` reads a value's runtime representation,
        \\which a release build is free to change; a `Debug.log` in a binding nothing
        \\reads is dropped along with the binding; and `todo` crashes. A release build
        \\must behave exactly as the development build does, so it may not reach `Debug`
        \\at all. Remove the call, or build without `--release`.
        ,
    }, reached.diagnostics[0]);

    try testing.expectEqual(@as(u8, 0), quiet.exit_code);
    try testing.expectEqual(@as(usize, 0), quiet.diagnostics.len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("lib"));
    try testing.expect(w.exists("quiet/Quiet.mjs"));
}

test "the debug_in_release site list does not depend on thread count or argument order" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // CLAUDE.md rule 5, applied to a diagnostic that walks EVERY module of
    // the build and lists what it found. The order is modules by
    // `Graph.Index` — sorted path — then source order, so `Aid.beni`'s
    // sites precede `Main.beni`'s whichever way the arguments are written
    // and however many workers ran.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Aid.beni",
        \\pub help : Int → String
        \\help n =
        \\    Debug.toString (Debug.log "help" n)
        \\
    );
    try w.write("Main.beni",
        \\import Aid
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (Aid.help 1)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const one = try w.runWith(
        &.{ "build", "--platform=node", "--release", "--jobs=1", "--out=a", "Aid.beni", "Main.beni" },
        .{ .raw_diagnostics = true },
    );
    const many = try w.runWith(
        &.{ "build", "--platform=node", "--release", "--jobs=8", "--out=b", "Aid.beni", "Main.beni" },
        .{ .raw_diagnostics = true },
    );
    const reversed = try w.runWith(
        &.{ "build", "--platform=node", "--release", "--jobs=8", "--out=c", "Main.beni", "Aid.beni" },
        .{ .raw_diagnostics = true },
    );

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), one.exit_code);
    try testing.expectEqual(@as(u8, 1), many.exit_code);
    try testing.expectEqual(@as(u8, 1), reversed.exit_code);
    // Byte for byte, all three: the rendered text, list and caret included.
    try testing.expectEqualStrings(one.stderr, many.stderr);
    try testing.expectEqualStrings(one.stderr, reversed.stderr);
    // And the list really is in sorted-path order, `toString` before the
    // `log` it is applied to, which is instruction order inside one
    // declaration.
    try testing.expect(std.mem.indexOf(u8, one.stderr, "- `Aid.beni:3:5` — `Aid.help` uses `Debug.toString`\n- `Aid.beni:3:21` — `Aid.help` uses `Debug.log`\n") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("a"));
    try testing.expect(!w.exists("b"));
    try testing.expect(!w.exists("c"));
}

/// Read a module's source map with a decoder written from the format
/// (ECMA-426) and nothing else, and print where each needle of the module
/// maps to: the segment covering its first occurrence, which is the last
/// on its line at or before it. Then run the program under Node with
/// `--enable-source-maps` and print the `.beni` frames of its crash —
/// Node's own reading of the same map.
///
/// usage: node check-map.mjs <module.mjs> <source.beni> <needle>...
const check_map_script =
    \\import { readFileSync, realpathSync } from "node:fs";
    \\import { spawnSync } from "node:child_process";
    \\import { basename } from "node:path";
    \\import { fileURLToPath, pathToFileURL } from "node:url";
    \\
    \\const [modulePath, sourcePath, ...needles] = process.argv.slice(2);
    \\const code = readFileSync(modulePath, "utf8");
    \\const comment = /\n\/\/# sourceMappingURL=([^\n]+)\n$/.exec(code);
    \\if (!comment) throw new Error("no sourceMappingURL line at the end of " + modulePath);
    \\const mapUrl = new URL(comment[1], pathToFileURL(modulePath));
    \\const map = JSON.parse(readFileSync(mapUrl, "utf8"));
    \\const source = fileURLToPath(new URL(map.sources[0], mapUrl));
    \\console.log(`version ${map.version}, file ${map.file}, sources ${map.sources.join(" ")}`);
    \\console.log(`source is the file: ${realpathSync(source) === realpathSync(sourcePath)}`);
    \\console.log(`sourcesContent is its text: ${map.sourcesContent[0] === readFileSync(sourcePath, "utf8")}`);
    \\
    \\const digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    \\const lines = [];
    \\const state = [0, 0, 0, 0, 0];
    \\for (const line of map.mappings.split(";")) {
    \\  const segments = [];
    \\  state[0] = 0;
    \\  for (const text of line ? line.split(",") : []) {
    \\    const fields = [];
    \\    let value = 0, shift = 0;
    \\    for (const ch of text) {
    \\      const d = digits.indexOf(ch);
    \\      if (d < 0) throw new Error("not a base64 digit: " + ch);
    \\      value += (d & 31) << shift;
    \\      if (d & 32) { shift += 5; continue; }
    \\      fields.push(value & 1 ? -(value >>> 1) : value >>> 1);
    \\      value = 0; shift = 0;
    \\    }
    \\    if (fields.length !== 4 && fields.length !== 5) throw new Error("a segment of " + fields.length + " fields: " + text);
    \\    fields.forEach((delta, i) => { state[i] += delta; });
    \\    segments.push({ column: state[0], source: state[1], line: state[2], sourceColumn: state[3], name: fields.length === 5 ? map.names[state[4]] : null });
    \\  }
    \\  lines.push(segments);
    \\}
    \\
    \\for (const needle of needles) {
    \\  const at = code.indexOf(needle);
    \\  if (at < 0) throw new Error("not in the module: " + needle);
    \\  const before = code.slice(0, at).split("\n");
    \\  const line = before.length - 1, column = before[line].length;
    \\  const hit = (lines[line] ?? []).filter((s) => s.column <= column).pop();
    \\  const where = hit ? `${basename(map.sources[hit.source])}:${hit.line + 1}:${hit.sourceColumn + 1}` : "unmapped";
    \\  console.log(`${needle} -> ${where}${hit?.name ? " " + hit.name : ""}`);
    \\}
    \\
    \\const run = spawnSync(process.execPath, ["--enable-source-maps", "out/_main.mjs"], { encoding: "utf8" });
    \\for (const frame of run.stderr.matchAll(/^\s+at (\S+) \((?:.*\/)?([^\/]+\.beni:\d+:\d+)\)$/gm)) {
    \\  console.log(`frame ${frame[1]} ${frame[2]}`);
    \\}
    \\console.log(`exit ${run.status}`);
    \\
;

test "a development build maps a crash in a case arm back to the beni line and column" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11: every module of a development build has a map
    // beside it, and a frame of a crash, a call in a `case` arm, an arm's
    // test and a declaration's name each map to the token that wrote them.
    // The source is under `src/` and the output under `out/`, so the map's
    // `sources` climbs out of the output tree to the file itself.
    // `Debug.todo` is beni (`core/Debug.beni`), so the crash's first frame
    // is its `throw`, mapped into core's own source.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\type Step
        \\    = Go Int
        \\    | Stop
        \\
        \\
        \\describe : Step → String
        \\describe step =
        \\    case step of
        \\        Go n →
        \\            String.fromInt (twice n)
        \\
        \\        Stop →
        \\            Debug.todo "stop is not done"
        \\
        \\
        \\twice : Int → Int
        \\twice n =
        \\    n * 2
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines [ describe (Go 21), describe Stop ]
        \\
    );
    try w.write("check-map.mjs", check_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--out=out", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{
        "check-map.mjs",
        "out/Main.mjs",
        "src/Main.beni",
        "Debug$todo(",
        "String$fromInt(",
        "Main$twice(n",
        "if (step$1",
        "const Main$twice",
        "Main$twice =",
        "(n$1) =>",
        "n$1 * 2",
        "Main$describe(Main$Stop",
    });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file Main.mjs, sources ../src/Main.beni
        \\source is the file: true
        \\sourcesContent is its text: true
        \\Debug$todo( -> Main.beni:17:13
        \\String$fromInt( -> Main.beni:14:13
        \\Main$twice(n -> Main.beni:14:29
        \\if (step$1 -> Main.beni:13:9
        \\const Main$twice -> Main.beni:21:1
        \\Main$twice = -> Main.beni:21:1 twice
        \\(n$1) => -> Main.beni:22:7 twice
        \\n$1 * 2 -> Main.beni:22:5
        \\Main$describe(Main$Stop -> Main.beni:27:41
        \\frame todo Debug.beni:43:15
        \\frame describe Main.beni:17:13
        \\frame <anonymous> Main.beni:27:41
        \\exit 1
        \\
    , checked.stdout);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // A map beside every emitted module, core's and the platform's
    // included, whose source is embedded and named `beni:///`; none beside
    // the hand-written siblings, which are what the debugger shows as they
    // are, nor beside the entry file, which no beni line wrote.
    const files = try w.listFiles("out");
    for (files) |path| {
        const is_module = std.mem.endsWith(u8, path, ".mjs") and !std.mem.endsWith(u8, path, ".foreign.mjs") and !std.mem.eql(u8, path, "_main.mjs");
        const map = try std.fmt.allocPrint(w.arena.allocator(), "{s}.map", .{path});
        var has_map = false;
        for (files) |other| has_map = has_map or std.mem.eql(u8, other, map);
        try testing.expectEqual(is_module, has_map);
    }
    const core_map = try w.read("out/_core/String.mjs.map");
    try testing.expect(std.mem.startsWith(u8, core_map, "{\"version\":3,\"file\":\"String.mjs\",\"sources\":[\"beni:///core/String.beni\"],\"sourcesContent\":[\""));
}

/// `check_map_script` for a release map (`backend.md` §11.2): any number
/// of sources, each said to be its file's text or embedded, and one-field
/// segments, which print `unmapped`. A needle is found by its text without
/// its `|` and looked up at the `|`, or at its start when it has none,
/// since a short name alone is rarely unique. A segment that starts before
/// the needle's spot says by how many columns: a name in `names` belongs to
/// a binding only at the binding's own column. Each spot is also looked up
/// with Node's own reader, `node:module`'s `SourceMap`, which is what
/// `--enable-source-maps` uses, and a line says where it disagrees. With
/// `run` as the second argument the module itself runs under
/// `--enable-source-maps`.
///
/// usage: node check-release-map.mjs <module.mjs> run|no <needle>...
const check_release_map_script =
    \\import { readFileSync } from "node:fs";
    \\import { SourceMap } from "node:module";
    \\import { spawnSync } from "node:child_process";
    \\import { basename } from "node:path";
    \\import { fileURLToPath, pathToFileURL } from "node:url";
    \\
    \\const [modulePath, run, ...needles] = process.argv.slice(2);
    \\const code = readFileSync(modulePath, "utf8");
    \\const comment = /\n\/\/# sourceMappingURL=([^\n]+)\n$/.exec(code);
    \\if (!comment) throw new Error("no sourceMappingURL line at the end of " + modulePath);
    \\const mapUrl = new URL(comment[1], pathToFileURL(modulePath));
    \\const map = JSON.parse(readFileSync(mapUrl, "utf8"));
    \\console.log(`version ${map.version}, file ${map.file}`);
    \\map.sources.forEach((s, i) => {
    \\  const url = new URL(s, mapUrl);
    \\  const text = url.protocol === "file:" ? readFileSync(fileURLToPath(url), "utf8") : null;
    \\  console.log(`source ${s}: ${text === null ? "embedded" : text === map.sourcesContent[i] ? "its text" : "not its text"}`);
    \\});
    \\
    \\const digits = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    \\const lines = [];
    \\const state = [0, 0, 0, 0, 0];
    \\for (const line of map.mappings.split(";")) {
    \\  const segments = [];
    \\  state[0] = 0;
    \\  for (const text of line ? line.split(",") : []) {
    \\    const fields = [];
    \\    let value = 0, shift = 0;
    \\    for (const ch of text) {
    \\      const d = digits.indexOf(ch);
    \\      if (d < 0) throw new Error("not a base64 digit: " + ch);
    \\      value += (d & 31) << shift;
    \\      if (d & 32) { shift += 5; continue; }
    \\      fields.push(value & 1 ? -(value >>> 1) : value >>> 1);
    \\      value = 0; shift = 0;
    \\    }
    \\    if (![1, 4, 5].includes(fields.length)) throw new Error("a segment of " + fields.length + " fields: " + text);
    \\    fields.forEach((delta, i) => { state[i] += delta; });
    \\    const prev = segments[segments.length - 1];
    \\    if (prev && prev.column >= state[0]) throw new Error("segments out of order at column " + state[0]);
    \\    segments.push(fields.length === 1
    \\      ? { column: state[0], source: null }
    \\      : { column: state[0], source: state[1], line: state[2], sourceColumn: state[3], name: fields.length === 5 ? map.names[state[4]] : null });
    \\  }
    \\  lines.push(segments);
    \\}
    \\
    \\const nodeMap = new SourceMap(map);
    \\for (const needle of needles) {
    \\  const bar = needle.indexOf("|");
    \\  const text = needle.replace("|", "");
    \\  const found = code.indexOf(text);
    \\  if (found < 0) throw new Error("not in the module: " + text);
    \\  const before = code.slice(0, found + Math.max(bar, 0)).split("\n");
    \\  const line = before.length - 1, column = before[line].length;
    \\  const hit = (lines[line] ?? []).filter((s) => s.column <= column).pop();
    \\  const where = hit && hit.source !== null ? `${basename(map.sources[hit.source])}:${hit.line + 1}:${hit.sourceColumn + 1}` : "unmapped";
    \\  const early = hit && hit.column < column ? ` (${column - hit.column} before)` : "";
    \\  console.log(`${needle} -> ${where}${hit?.name ? " " + hit.name : ""}${early}`);
    \\  const n = nodeMap.findEntry(line, column);
    \\  const nodeWhere = n.originalSource ? `${basename(n.originalSource)}:${n.originalLine + 1}:${n.originalColumn + 1}` : "unmapped";
    \\  const nodeName = n.originalSource && n.name ? " " + n.name : "";
    \\  if (`${nodeWhere}${nodeName}` !== `${where}${hit?.name && where !== "unmapped" ? " " + hit.name : ""}`) console.log(`  node:module reads ${nodeWhere}${nodeName}`);
    \\}
    \\
    \\if (run === "run") {
    \\  const r = spawnSync(process.execPath, ["--enable-source-maps", modulePath], { encoding: "utf8" });
    \\  for (const frame of r.stderr.matchAll(/^\s+at (\S+) \((?:.*\/)?([^\/]+\.(?:beni|js):\d+:\d+)\)$/gm)) {
    \\    console.log(`frame ${frame[1]} ${frame[2]}`);
    \\  }
    \\  console.log(`exit ${r.status}`);
    \\}
    \\
;

test "a release build maps the one hoisted file back to each module's beni source" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2: an application's release build is one file, and
    // its one map has a source per module the file holds. Each spot below
    // is one rule of *What the marks survive*: `spread`'s `doubled` is a
    // renamed local, `total`'s `rest` an initialiser the optimiser writes
    // at its one use (since the trie went, 2026-12-23, `List.view` is a
    // body copied there too, so its test maps to the line of `List.beni` it
    // came from), every top-level function's first byte carries its beni
    // name and maps to its parameter, which is that byte (*Parameters*,
    // amended 2026-11-05), and `Debug.todo` is a body copied from `core/Debug` to its call,
    // so its `throw` maps to the line of `Debug.beni` it came from
    // (*Deferred* item 2, amended 2026-11-04), and `Debug.beni` is a source
    // of the map after `Main.beni`, where its first mark is. `report` is
    // written with `countDown` in it, a loop
    // whose variable the printer declares in a `for` head (item 4). The
    // runtime's `process.stdout` is hand-written and the entry's
    // `run(main)` the link step's: both unmapped, under Node's own reader
    // too, for which the map's last segment must end with its line. So is
    // the runtime's `import` at the top, before the first stretch, which is
    // where a file §9 declines to hoist is imported too. Under Node's
    // `--enable-source-maps`, the crash is in `describe`, at the line of
    // `Debug.beni` that throws. `--allow-debug` is the hidden
    // flag that lets a release build reach `Debug`, for the crash.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\type Step
        \\    = Go Int
        \\    | Stop
        \\
        \\
        \\describe : Step → String
        \\describe step =
        \\    case step of
        \\        Go n →
        \\            String.fromInt (spread n)
        \\
        \\        Stop →
        \\            Debug.todo "stop is not done"
        \\
        \\
        \\spread : Int → Int
        \\spread n =
        \\    doubled =
        \\        n * 7919
        \\    doubled + doubled * 3
        \\
        \\
        \\total : List Int → Int
        \\total xs =
        \\    case xs of
        \\        [] →
        \\            0
        \\
        \\        [ x, …rest ] →
        \\            x + total rest
        \\
        \\
        \\countDown : Int, Int → Int
        \\countDown i acc =
        \\    if i ≥ 0 then
        \\        countDown (i - 1) (acc + i * 3)
        \\
        \\    else
        \\        acc
        \\
        \\
        \\report : Int → String
        \\report n =
        \\    sum =
        \\        countDown n 0
        \\    String.fromInt sum
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines [ describe (Go 21), describe (Go 5), String.fromInt (total [ 1, 2, 3 ]), report 4, report 9, describe Stop ]
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--release", "--allow-debug", "--source-maps", "--out=out", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{
        "check-release-map.mjs",
        "out/_main.mjs",
        "run",
        "g=|a=>{",
        "let b=a*7919",
        "let |b=a*7919",
        "b=|a*7919",
        "b+b*3",
        "h=|a=>{if",
        "return b(g(",
        "throw new Error",
        "i=|a=>a.length",
        "i(1>=a.length",
        "i(|1>=a.length",
        "j=|a=>{let d=0",
        "for(let c=a",
        "for(let |c=a",
        "let |d=0",
        // The runtime is the module `Rt` since 2026-11-03 (#1810): its
        // `run` is beni, mapped to `Rt.beni`, and the entry's call of it
        // is the one unmapped text.
        "globalThis.process",
        "process.stdout",
        "a(k)",
    });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file _main.mjs
        \\source beni:///platforms/node/Rt.beni: embedded
        \\source beni:///core/String.beni: embedded
        \\source beni:///core/List.beni: embedded
        \\source beni:///platforms/node/Node.beni: embedded
        \\source ../src/Main.beni: its text
        \\source beni:///core/Debug.beni: embedded
        \\g=|a=>{ -> Main.beni:21:8 spread
        \\let b=a*7919 -> Main.beni:22:5
        \\let |b=a*7919 -> Main.beni:22:5 doubled
        \\b=|a*7919 -> Main.beni:23:9
        \\b+b*3 -> Main.beni:24:5
        \\h=|a=>{if -> Main.beni:11:10 describe
        \\return b(g( -> Main.beni:14:13
        \\throw new Error -> Debug.beni:43:5
        \\i=|a=>a.length -> Main.beni:28:7 total
        \\i(1>=a.length -> Main.beni:34:17
        \\i(|1>=a.length -> List.beni:392:13
        \\j=|a=>{let d=0 -> Main.beni:47:8 report
        \\for(let c=a -> Main.beni:49:9
        \\for(let |c=a -> Main.beni:49:9 i
        \\let |d=0 -> Main.beni:49:9 acc
        \\globalThis.process -> Rt.beni:22:30
        \\process.stdout -> Rt.beni:22:30 (11 before)
        \\a(k) -> unmapped
        \\frame describe Debug.beni:43:15
        \\frame <anonymous> Main.beni:55:114
        \\exit 1
        \\
    , checked.stdout);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // One file and one map: the hoisted file holds every module.
    try testing.expectEqualDeep(@as([]const []const u8, &.{ "_main.mjs", "_main.mjs.map", "_manifest.txt" }), try w.listFiles("out"));
}

test "a branch that specialisation decides maps to the code it keeps" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2, item 6, and *Deferred* item 2 (amended
    // 2026-11-04). `crash 500` takes its `then` branch, and whole-program
    // specialisation writes the call it keeps, `Aid.boom n`, in place of the
    // `if`. That call is a body copied from `Aid`, so it maps to the line of
    // `Aid.beni` it came from, 8:5, and so does the crash frame: `Aid` is a
    // source of the map. `Aid.twice n` is a copy too: its `n` is `Main`'s
    // argument, in UTF-16 columns after `é😀`, and its `2` is `Aid.beni`'s.
    // `and/` holds item 6 with no copy: `Aid.bad` has two calls, so it is
    // not copied, and `check 500` keeps the call `Aid.bad n`, which maps to
    // 8:16 and not to the `&&` at 8:13.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Aid.beni",
        \\pub twice : Int → Int
        \\twice n =
        \\    n * 2
        \\
        \\
        \\pub boom : Int → Int
        \\boom n =
        \\    Debug.todo "boom é😀"
        \\
    );
    try w.write("src/Main.beni",
        \\import Aid
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\label : Int → String
        \\label n =
        \\    "é😀 " ++ String.fromInt (Aid.twice n) ++ " ✓"
        \\
        \\
        \\crash : Int → Int
        \\crash n =
        \\    if n > 100 then
        \\        Aid.boom n
        \\
        \\    else
        \\        n
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines [ label 1, "😀😀" ++ label 2, String.fromInt (crash 500) ]
        \\
    );
    try w.write("and/Aid.beni",
        \\pub bad : Int → Bool
        \\bad n =
        \\    Debug.todo "bad"
        \\
        \\
        \\pub boom : Int → Int
        \\boom n =
        \\    Debug.todo "boom"
        \\
    );
    try w.write("and/Main.beni",
        \\import Aid
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\check : Int → Bool
        \\check n =
        \\    n > 100 && Aid.bad n
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines
        \\        [ if check 500 then
        \\            "y"
        \\
        \\          else
        \\            "n"
        \\        , if Aid.bad 7 then
        \\            "a"
        \\
        \\          else
        \\            "b"
        \\        ]
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--release", "--allow-debug", "--source-maps", "--out=out", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{ "check-release-map.mjs", "out/_main.mjs", "run", "b(|c())", "b(|a*2)", "a*|2)" });
    const and_built = try w.runWith(&.{ "build", "--platform=node", "--release", "--allow-debug", "--source-maps", "--out=and-out", "and" }, .{ .raw_diagnostics = true });
    try expectBuilt(and_built);
    const and_checked = try w.runNode(&.{ "check-release-map.mjs", "and-out/_main.mjs", "no", "b()?\"y\"" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file _main.mjs
        \\source beni:///platforms/node/Rt.beni: embedded
        \\source beni:///core/String.beni: embedded
        \\source beni:///core/Debug.beni: embedded
        \\source beni:///platforms/node/Node.beni: embedded
        \\source ../src/Main.beni: its text
        \\source ../src/Aid.beni: its text
        \\b(|c()) -> Aid.beni:8:5
        \\b(|a*2) -> Main.beni:8:41
        \\a*|2) -> Aid.beni:3:9
        \\frame todo Debug.beni:43:15
        \\frame <anonymous> Aid.beni:8:5
        \\exit 1
        \\
    , checked.stdout);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqualStrings("", and_checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file _main.mjs
        \\source beni:///platforms/node/Rt.beni: embedded
        \\source ../and/Aid.beni: its text
        \\source beni:///core/Debug.beni: embedded
        \\source beni:///platforms/node/Node.beni: embedded
        \\source beni:///core/String.beni: embedded
        \\source ../and/Main.beni: its text
        \\b()?"y" -> Main.beni:8:16
        \\
    , and_checked.stdout);
}

test "a release library build writes a map beside every module" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2: a `--library` release build is one file per
    // module (§9), and each module lowered from beni gets its own map, as
    // in development, and so does each compacted hand-written file
    // (*Hand-written JavaScript*, amended 2026-11-04). In `Lib.mjs`: two
    // exported functions carry their beni
    // names at their first byte, which is their parameter and maps to it
    // (*Parameters*, amended 2026-11-05), a renamed local its own, and two calls in
    // `label` map to their first tokens. The `export` is covered by the
    // last segment, which has no name: Node's own reader takes the name
    // before it unless the map ends the line (§11.2, *The join*).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Lib.beni",
        \\import String
        \\
        \\
        \\pub spread : Int → Int
        \\spread n =
        \\    doubled =
        \\        n * 7919
        \\    doubled + doubled * 3
        \\
        \\
        \\pub label : List Int → String
        \\label xs =
        \\    String.join (List.map xs (λx → String.fromInt (spread x))) ", "
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--release", "--library", "--source-maps", "--out=lib", "Lib.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{ "check-release-map.mjs", "lib/Lib.mjs", "no", "d=|a=>", "let |b", "b+b*3", "e=|f=>", "a(|c(f", "b(d(f))", "export{" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file Lib.mjs
        \\source ../Lib.beni: its text
        \\d=|a=> -> Lib.beni:5:8 spread
        \\let |b -> Lib.beni:6:5 doubled
        \\b+b*3 -> Lib.beni:8:5
        \\e=|f=> -> Lib.beni:12:7 label
        \\a(|c(f -> Lib.beni:13:18
        \\b(d(f)) -> Lib.beni:13:36
        \\export{ -> Lib.beni:13:59 (6 before)
        \\
    , checked.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // A map beside every module lowered from beni, core's included, and
    // beside every compacted hand-written file; none beside the
    // derived-comparison engine, which no person wrote.
    const files = try w.listFiles("lib");
    var maps: usize = 0;
    for (files) |path| {
        const is_module = std.mem.endsWith(u8, path, ".mjs") and !std.mem.endsWith(u8, path, "_derived.mjs");
        const map = try std.fmt.allocPrint(w.arena.allocator(), "{s}.map", .{path});
        var has_map = false;
        for (files) |other| has_map = has_map or std.mem.eql(u8, other, map);
        try testing.expectEqual(is_module, has_map);
        maps += @intFromBool(has_map);
    }
    try testing.expect(maps >= 2);
    try testing.expect(w.exists("lib/_platform/Rt.mjs"));
    try testing.expect(w.exists("lib/_platform/Rt.mjs.map"));
    const core_map = try w.read("lib/_core/List.mjs.map");
    try testing.expect(std.mem.startsWith(u8, core_map, "{\"version\":3,\"file\":\"List.mjs\",\"sources\":[\"beni:///core/List.beni\"],\"sourcesContent\":[\""));
}

/// The `hand` platform of the hand-written map tests (`backend.md` §11.2,
/// *Hand-written JavaScript*, amended 2026-11-04): a sibling with a
/// function declaration that throws, an arrow that calls it, and a second
/// export of one binding, which the link step aliases; a runtime that
/// writes the program's one line.
fn writeMappedHandPlatform(w: *World) !void {
    try w.write("hand/beni.json",
        \\{ "platform": true, "name": "hand", "program": "Hand.Program", "runtime": "run.js" }
    );
    try w.write("hand/Hand.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
        \\
        \\pub foreign pure shout : String → Program
        \\
        \\
        \\pub foreign pure crash : Program, Program → Program
        \\
    );
    try w.write("hand/Hand.js",
        \\// The sibling of `Hand.beni`.
        \\
        \\const spaces = / +/g;
        \\
        \\/* Named only inside a substitution below. */
        \\const upper = (s) => s.toUpperCase();
        \\
        \\export const say = (line) => ({
        \\  text: `[${ upper(line.replace(spaces, " ")) }]`,
        \\});
        \\
        \\function explode(reason) {
        \\  throw new Error(reason);
        \\}
        \\
        \\export const crash = (first, second) => ({
        \\  text: [first, second].map((part) => explode(part.text)).join(""),
        \\});
        \\
        \\export { say as shout };
        \\
    );
    try w.write("hand/run.js",
        \\import process from "node:process";
        \\
        \\// Writes the program's one line.
        \\export const run = (program) => {
        \\  process.stdout.write(program.text + "\n");
        \\};
        \\
    );
    try w.write("Main.beni",
        \\import Hand exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Hand.crash (Hand.say "a  b") (Hand.shout "c")
        \\
    );
}

test "a release build maps hand-written JavaScript back to the file it is written in" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2, *Hand-written JavaScript*, amended 2026-11-04.
    // In the one hoisted file, each hand-written piece is a stretch of its
    // own, and its `.js` file a source, by its path from the map. Each token
    // maps to its token as written: `f`, `g` and `h` carry the names they
    // are written with, `h`'s `function` too, and each arrow's first token
    // the name of the function it begins — `run`'s `a` carries `run`, not
    // `program`, and `crash`'s `(` carries `crash`. The callback's `k`
    // begins an arrow with no name, so it carries none: Node would name
    // the frame `part`. Its other `k` carries `part`. The `import` at the top,
    // the alias `shout` takes (`const b=a`) and the entry's `e(d)` are the
    // link step's, and unmapped. Under `--enable-source-maps` the crash
    // names `explode`, the callback and `crash` at their lines in
    // `Hand.js`. A second
    // program reaches `core/Record.js`, which is embedded: `beni:///` and
    // its path. It hands `Record.copy` on as a value: a call of it is
    // written in place and needs no file (`backend.md` §4, *`Record.copy`
    // is a spread*).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeMappedHandPlatform(&w);
    try w.write("rec/Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\type alias Point =
        \\    x : Int
        \\    y : Int
        \\
        \\
        \\moved : Point, (Point → Point) → Int
        \\moved p f = (f p).x + 10
        \\
        \\
        \\main : Program
        \\main = Node.print (String.fromInt (moved { x = 1, y = 2 } Record.copy))
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=hand", "--release", "--source-maps", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{
        "check-release-map.mjs",
        "out/_main.mjs",
        "run",
        "import process",
        "e=|a=>{",
        "process.stdout",
        "const |f=/ +/g",
        "g=|b=>b.toUpperCase",
        "function h(e)",
        "function |h(e)",
        "h(|e){throw",
        "throw new Error",
        "c=|(i,j)=>",
        "(|i,j)=>",
        "map(|k=>",
        "h(|k.text)",
        "const |b=a;",
        "c(a(\"a  b\")",
        "e(d);",
    });
    const rec_built = try w.runWith(&.{ "build", "--platform=node", "--release", "--source-maps", "--out=rec-out", "rec" }, .{ .raw_diagnostics = true });
    try expectBuilt(rec_built);
    const rec_checked = try w.runNode(&.{ "check-release-map.mjs", "rec-out/_main.mjs", "no", "d=|a=>({...a})", "({...|a})" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file _main.mjs
        \\source ../hand/run.js: its text
        \\source ../hand/Hand.js: its text
        \\source ../Main.beni: its text
        \\import process -> unmapped
        \\e=|a=>{ -> run.js:4:21 run
        \\process.stdout -> run.js:5:3
        \\const |f=/ +/g -> Hand.js:3:7 spaces
        \\g=|b=>b.toUpperCase -> Hand.js:6:16 upper
        \\function h(e) -> Hand.js:12:1 explode
        \\function |h(e) -> Hand.js:12:10 explode
        \\h(|e){throw -> Hand.js:12:18 reason
        \\throw new Error -> Hand.js:13:3
        \\c=|(i,j)=> -> Hand.js:16:22 crash
        \\(|i,j)=> -> Hand.js:16:23 first
        \\map(|k=> -> Hand.js:17:30
        \\h(|k.text) -> Hand.js:17:47 part
        \\const |b=a; -> unmapped (6 before)
        \\c(a("a  b") -> Main.beni:6:5
        \\e(d); -> unmapped
        \\frame explode Hand.js:13:9
        \\frame <anonymous> Hand.js:17:39
        \\frame crash Hand.js:17:25
        \\frame <anonymous> Main.beni:6:5
        \\exit 1
        \\
    , checked.stdout);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expectEqualStrings("", rec_checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file _main.mjs
        \\source beni:///platforms/node/Rt.beni: embedded
        \\source beni:///platforms/node/Node.beni: embedded
        \\source beni:///core/String.beni: embedded
        \\source beni:///core/Record.js: embedded
        \\source ../rec/Main.beni: its text
        \\d=|a=>({...a}) -> Record.js:6:22 copy
        \\({...|a}) -> Record.js:6:34 r
        \\
    , rec_checked.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualDeep(@as([]const []const u8, &.{ "_main.mjs", "_main.mjs.map", "_manifest.txt" }), try w.listFiles("out"));
}

test "a release library build maps each compacted hand-written file, and not one it copies" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2, *Hand-written JavaScript*, amended 2026-11-04: in
    // the multi-file layout, a compacted hand-written file gets a map of its
    // own beside it, one source, and its comment line; nothing else of the
    // file changes. `say` and `crash` are exported and keep their names,
    // and their first tokens carry them. The runtime has a `/` after `++`,
    // which `Minify` cannot read, so it is copied as written: it IS its
    // source, and it has no map.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeMappedHandPlatform(&w);
    const runtime =
        \\import process from "node:process";
        \\
        \\// Writes the program's one line.
        \\export const run = (program) => {
        \\  let n = 0;
        \\  n++ / 2;
        \\  process.stdout.write(program.text + "\n");
        \\};
        \\
    ;
    try w.write("hand/run.js", runtime);
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.runWith(&.{ "build", "--platform=hand", "--release", "--library", "--out=plain", "Main.beni" }, .{ .raw_diagnostics = true });
    const built = try w.runWith(&.{ "build", "--platform=hand", "--release", "--library", "--source-maps", "--out=lib", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(plain);
    try expectBuilt(built);
    const checked = try w.runNode(&.{
        "check-release-map.mjs",
        "lib/_platform/Hand.foreign.mjs",
        "no",
        "const |a=/ +/g",
        "say=|d=>",
        "function |e(f)",
        "crash=|(g,h)",
        "export{say as shout}",
    });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file Hand.foreign.mjs
        \\source ../../hand/Hand.js: its text
        \\const |a=/ +/g -> Hand.js:3:7 spaces
        \\say=|d=> -> Hand.js:8:21 say
        \\function |e(f) -> Hand.js:12:10 explode
        \\crash=|(g,h) -> Hand.js:16:22 crash
        \\export{say as shout} -> Hand.js:20:1
        \\
    , checked.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The sibling and the two modules have maps; the runtime is the file.
    try testing.expectEqual(@as(usize, 3), try expectMappedTree(&w, "plain", "lib"));
    try testing.expect(w.exists("lib/_platform/Hand.foreign.mjs.map"));
    try testing.expect(!w.exists("lib/_platform/run.foreign.mjs.map"));
    try testing.expectEqualStrings(runtime, try w.read("lib/_platform/run.foreign.mjs"));
}

test "a markup runtime the build rewrites maps back to the file as written" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2, *Hand-written JavaScript*, amended 2026-11-04.
    // The platform `views` names `ssr` with a runtime split between
    // `markup.js` and the module `Views` (`boundary.md` §9.2). Its top-level
    // assignment is a statement the one file cannot hoist, so the
    // application keeps the multi-file layout, where the build rewrites the
    // file's three-line `import` of `beni:Views` to one line before
    // `Minify` reads it. The marks move back: each token of the rewritten
    // `import` maps to the statement's first byte, line 4, so the map has
    // one segment for all of it, and what follows maps to its line as
    // written, two lines further down than in the text `Minify` read.
    // Under `--enable-source-maps`, `run`'s crash names `run` at line 20.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("views/beni.json",
        \\{ "platform": true, "name": "views", "platforms": ["node"], "reexports": ["Node"], "runtime": "markup.js", "markup": { "lowering": "ssr", "runtime": "markup.js", "module": "Views" } }
    );
    try w.write("views/Views.beni",
        \\pub escape : String → String
        \\escape text = text
        \\
        \\
        \\pub list : String, String, String → String
        \\list items row empty = items
        \\
    );
    try w.write("views/markup.js",
        \\// The `ssr` runtime's hand-written half: everything but `escape` and
        \\// `list`, which the module `Views` supplies.
        \\import process from "node:process";
        \\import {
        \\  escape,
        \\} from "beni:Views";
        \\
        \\// A top-level statement that is not a declaration: the one file declines it.
        \\globalThis.viewsLoaded = true;
        \\
        \\export const escapeAttr = (value) => escape(value);
        \\export const safeUrl = (url) => url;
        \\export const classes = (entries) => "";
        \\export const styles = (entries) => "";
        \\export const rawText = (text, tag) => text;
        \\export const text = (s) => ({ t: s });
        \\export const map = (html, f) => html;
        \\export const run = (program) => {
        \\  process.stdout.write(escape(program.$o));
        \\  throw new Error("done");
        \\};
        \\
    );
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "hello"
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=views", "--release", "--source-maps", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{
        "check-release-map.mjs",
        "out/_platform/markup.foreign.mjs",
        "no",
        "import{",
        "escape}from",
        "globalThis.viewsLoaded",
        "export const escapeAttr",
        "run=|",
        "throw new Error",
    });
    const ran = try w.runNode(&.{ "--enable-source-maps", "out/_main.mjs" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file markup.foreign.mjs
        \\source ../../views/markup.js: its text
        \\import{ -> markup.js:4:1
        \\escape}from -> markup.js:4:1 (12 before)
        \\globalThis.viewsLoaded -> markup.js:9:1
        \\export const escapeAttr -> markup.js:11:1
        \\run=| -> markup.js:18:21 run
        \\throw new Error -> markup.js:20:3
        \\
    , checked.stdout);
    try testing.expectEqualStrings("hello\n", ran.stdout);
    try testing.expect(std.mem.indexOf(u8, ran.stderr, "    at run (") != null);
    try testing.expect(std.mem.indexOf(u8, ran.stderr, "views/markup.js:20:9)\n") != null);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The multi-file layout: the entry file, which no person wrote, has no
    // map.
    try testing.expect(w.exists("out/_platform/markup.foreign.mjs.map"));
    try testing.expect(!w.exists("out/_main.mjs.map"));
}

test "a release library keeps the runtime module import that the kept run uses" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Issue #1877. The platform `views` names `ssr` with a program runtime
    // split between `markup.js` and the module `Views` (`boundary.md`
    // §9.2). A build with `--library` has no entry file, but it keeps the
    // file's `run` and `start` (`backend.md` §9), so it must also keep
    // their imports of `beni:Views`. Here only `run` calls `escape`: the
    // ssr exports the program does not reach are cut, and with them every
    // other use of the name. `escape` is also JavaScript's legacy global,
    // so a lost import does not throw: `run` calls the global and prints
    // `hello` with no brackets.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("views/beni.json",
        \\{ "platform": true, "name": "views", "platforms": ["node"], "reexports": ["Node"], "runtime": "markup.js", "markup": { "lowering": "ssr", "runtime": "markup.js", "module": "Views" } }
    );
    try w.write("views/Views.beni",
        \\pub escape : String → String
        \\escape text = "<" ++ text ++ ">"
        \\
        \\
        \\pub list : String, String, String → String
        \\list items row empty = items
        \\
    );
    try w.write("views/markup.js",
        \\import process from "node:process";
        \\import { escape } from "beni:Views";
        \\
        \\export const escapeAttr = (value) => value;
        \\export const safeUrl = (url) => url;
        \\export const classes = (entries) => "";
        \\export const styles = (entries) => "";
        \\export const rawText = (text, tag) => text;
        \\export const text = (s) => ({ t: s });
        \\export const map = (html, f) => html;
        \\export const run = (program) => {
        \\  process.stdout.write(escape(program.$o) + "\n");
        \\};
        \\
    );
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "hello"
        \\
    );
    try w.write("call-run.mjs",
        \\import { run } from "./lib/_platform/markup.foreign.mjs";
        \\run({ $o: "hello" });
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=views", "--release", "--library", "--out=lib", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const ran = try w.runNode(&.{"call-run.mjs"});

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", ran.stderr);
    try testing.expectEqualStrings("<hello>\n", ran.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The kept file imports `escape` from the module's file.
    const kept = try w.read("lib/_platform/markup.foreign.mjs");
    try testing.expect(std.mem.indexOf(u8, kept, "as escape}from") != null);
}

test "a release library map names the module a copied body came from" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2, *Deferred* item 2 (amended 2026-11-04), in the
    // multi-file layout: whole-program specialisation writes `Aid.twice`'s
    // body in place of `label`'s call of it. So `Lib.mjs.map` has a second
    // source, `Aid.beni`: the copy's `2` maps there, and its `n`, `label`'s
    // own argument, to `Lib.beni`. `Aid.mjs.map` has its own source only.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Aid.beni",
        \\pub twice : Int → Int
        \\twice n =
        \\    n * 2
        \\
    );
    try w.write("Lib.beni",
        \\import Aid
        \\import String
        \\
        \\
        \\pub label : Int → String
        \\label n =
        \\    "n = " ++ String.fromInt (Aid.twice n)
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--release", "--library", "--source-maps", "--out=lib", "Lib.beni", "Aid.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{ "check-release-map.mjs", "lib/Lib.mjs", "no", "b(|a*2)", "a*|2)" });
    const aid = try w.runNode(&.{ "check-release-map.mjs", "lib/Aid.mjs", "no" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file Lib.mjs
        \\source ../Lib.beni: its text
        \\source ../Aid.beni: its text
        \\b(|a*2) -> Lib.beni:7:41
        \\a*|2) -> Aid.beni:3:9
        \\
    , checked.stdout);
    try testing.expectEqualStrings(
        \\version 3, file Aid.mjs
        \\source ../Aid.beni: its text
        \\
    , aid.stdout);
}

test "a release map gives each parameter the place where it is written and its beni name" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2, *Parameters* (amended 2026-11-05). `before` and
    // `after` each have a parameter `x`, at another place. `JsIr` holds one
    // `NameIndex` for the two, because the tag of a local's name starts
    // again in each declaration, so a table keyed by the name could not tell
    // them apart. Each `x` maps to its own place, with `x` in `names` (one
    // entry for the two), and so does each `y`. `twice`'s one parameter is
    // its arrow's first token, `a=>`: its mark keeps the function's name,
    // `twice`, and not `x`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Lib.beni",
        \\pub before : Int, Int → Int
        \\before x y =
        \\    x - y
        \\
        \\
        \\pub after : Int, Int → Int
        \\after x y =
        \\    y - x
        \\
        \\
        \\pub twice : Int → Int
        \\twice x =
        \\    x * 2
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--release", "--library", "--source-maps", "--out=lib", "Lib.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{ "check-release-map.mjs", "lib/Lib.mjs", "no", "a=(|b,c)=>b-c", "a=(b,|c)=>b-c", "b=(|a,c)=>c-a", "b=(a,|c)=>c-a", "c=|a=>a*2" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file Lib.mjs
        \\source ../Lib.beni: its text
        \\a=(|b,c)=>b-c -> Lib.beni:2:8 x
        \\a=(b,|c)=>b-c -> Lib.beni:2:10 y
        \\b=(|a,c)=>c-a -> Lib.beni:7:7 x
        \\b=(a,|c)=>c-a -> Lib.beni:7:9 y
        \\c=|a=>a*2 -> Lib.beni:12:7 twice
        \\
    , checked.stdout);
    // One `names` entry for the two `x`, and one for the two `y`.
    try testing.expect(std.mem.indexOf(u8, try w.read("lib/Lib.mjs.map"), "\"names\":[\"before\",\"x\",\"y\",\"after\",\"twice\"]") != null);
}

test "a development map puts each binding of a group at its own name" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.1: a `const` a `let` binding emits maps to the
    // binding's name. The three bindings of one group each map to their
    // own line. Before #3507 every binding of a group had the first
    // binding's token, so `beta` and `gamma` mapped to `alpha` (3:5).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Lib.beni",
        \\pub f : Int → Int
        \\f n =
        \\    alpha = n + 1
        \\    beta = alpha * 2
        \\    gamma = beta - 3
        \\    gamma
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--library", "--out=lib", "Lib.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{ "check-release-map.mjs", "lib/Lib.mjs", "no", "const |alpha", "const |beta", "const |gamma" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file Lib.mjs
        \\source ../Lib.beni: its text
        \\const |alpha -> Lib.beni:3:5 alpha
        \\const |beta -> Lib.beni:4:5 beta
        \\const |gamma -> Lib.beni:5:5 gamma
        \\
    , checked.stdout);
}

test "a release map gives a copied lambda's parameters their places in the module they came from" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §11.2, *Parameters* (amended 2026-11-05), with *Copied
    // bodies*: whole-program specialisation writes `Aid.bumpAll`'s body in
    // `main`, and the lambda in it with it. `List.indexedMap` has a second
    // call, so it stays one function, and the body is small enough to copy.
    // The copy's parameters `i` and `v` map to the place in `Aid.beni` where
    // they are written; `main`'s own lambda's to `Main.beni`, with their
    // names. A copy gives each local a fresh `$i` name, which has no `names`
    // entry (item 5), so the copy's parameters have none (#1962).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("src/Aid.beni",
        \\pub bumpAll : List Int, Int → List Int
        \\bumpAll xs n =
        \\    List.indexedMap xs (λi v → v + i * n)
        \\
    );
    try w.write("src/Main.beni",
        \\import Aid
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines (List.indexedMap (Aid.bumpAll [ 1, 2, 3 ] 3) (λi v → String.fromInt (i + v)))
        \\
    );
    try w.write("check-release-map.mjs", check_release_map_script);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--release", "--source-maps", "--out=out", "src" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);
    const checked = try w.runNode(&.{
        "check-release-map.mjs",
        "out/_main.mjs",
        "no",
        "[1,2,3],|(a,d)=>d+a*3",
        "[1,2,3],(|a,d)=>d+a*3",
        "[1,2,3],(a,|d)=>d+a*3",
        "(a,d)=>|d+a*3",
        ",(|a,d)=>b(a+d)",
        ",(a,|d)=>b(a+d)",
    });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings("", checked.stderr);
    try testing.expectEqualStrings(
        \\version 3, file _main.mjs
        \\source beni:///platforms/node/Rt.beni: embedded
        \\source beni:///core/String.beni: embedded
        \\source beni:///platforms/node/Node.beni: embedded
        \\source beni:///core/List.beni: embedded
        \\source ../src/Main.beni: its text
        \\source ../src/Aid.beni: its text
        \\[1,2,3],|(a,d)=>d+a*3 -> Aid.beni:3:25
        \\[1,2,3],(|a,d)=>d+a*3 -> Aid.beni:3:26
        \\[1,2,3],(a,|d)=>d+a*3 -> Aid.beni:3:28
        \\(a,d)=>|d+a*3 -> Aid.beni:3:32
        \\,(|a,d)=>b(a+d) -> Main.beni:8:68 i
        \\,(a,|d)=>b(a+d) -> Main.beni:8:70 v
        \\
    , checked.stdout);
}

test "--no-source-maps writes no map and no comment, and contradicting it is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print "x"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const off = try w.runWith(&.{ "build", "--platform=node", "--no-source-maps", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    const both = try w.runWith(&.{ "build", "--platform=node", "--no-source-maps", "--source-maps", "--out=both", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(off);
    try testing.expectEqual(@as(u8, 2), both.exit_code);
    try testing.expectEqualStrings("beni: --source-maps and --no-source-maps contradict each other\n", both.stderr);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    for (try w.listFiles("out")) |path| try testing.expect(!std.mem.endsWith(u8, path, ".map"));
    try testing.expect(std.mem.indexOf(u8, try w.read("out/Main.mjs"), "sourceMappingURL") == null);
    try testing.expect(!w.exists("both"));
}

test "Debug.todo compiles as anything and crashes with its message when reached" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `core/Debug.beni`: "It type-checks as anything at all, so the rest of
    // the module still compiles, and it crashes with the message if it is
    // ever reached." Both halves had no test anywhere — `todo` was the one
    // `pub` value in `core/` that no corpus fixture executed, and it cannot
    // become one: a `run/` fixture asserts stdout at exit 0 and this ends
    // the process at exit 1.
    //
    // The type claim is the half worth pinning. `unfinished : Int -> String`
    // returns a `Debug.todo` in one branch and a `String` in the other, so
    // if `todo`'s `a` ever stopped being fully polymorphic the build would
    // fail here rather than at some user's keyboard.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\unfinished : Int → String
        \\unfinished n =
        \\    if n > 0 then
        \\        String.fromInt n
        \\    else
        \\        Debug.todo "the negative case"
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines [ unfinished 1, unfinished (negate 1) ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=node", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // The reachable branch never prints: `printLines` needs the whole list
    // before it writes anything, so the throw comes first.
    try w.expectProgram(world.entry_file, .{ .exit_code = 1, .stdout = "", .stderr = .{ .contains = "Error: TODO: the negative case" } });
}

test "an unknown platform is a usage failure that names the ones that ship" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", "pub x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=zx-spectrum", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), r.exit_code);
    try testing.expect(std.mem.indexOf(u8, r.stderr, "unknown platform 'zx-spectrum'") != null);
    try testing.expect(std.mem.indexOf(u8, r.stderr, "node") != null);
    try testing.expect(!w.exists("out"));
}

test "a directory that is not a platform package says so" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/beni.json",
        \\{ "name": "mine", "program": "Prog.Program", "runtime": "run.js" }
    );
    try w.write("Main.beni", "pub x : Int\nx =\n    1\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), r.exit_code);
    try testing.expect(std.mem.indexOf(u8, r.stderr, "is not a platform package") != null);
    try testing.expect(!w.exists("out"));
}

test "a platform whose manifest names a runtime file that is not there is refused" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §5.2: the manifest's `"runtime"` is the file the entry
    // point hands `main` to, and `copyAssets` is the only place that reads
    // it. That is the SECOND site of `foreign_sibling_missing`
    // (`src/js/Emit.zig:906`) and it had no test at all — every other
    // scenario for that code exercises a module's own missing `.js`
    // sibling, which is a different branch a hundred lines earlier.
    //
    // It is build-only: `check --platform` runs §4's sibling checks but
    // writes nothing, so it never asks for the runtime.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("myplat/beni.json",
        \\{ "platform": true, "name": "mine", "program": "Prog.Program", "runtime": "gone.js" }
    );
    try w.write("Main.beni",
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
    const r = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });
    const checked = try w.run(&.{ "check", "--platform=myplat", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // The span names the MANIFEST. The fault is in the platform package's
    // `beni.json` and in no source file, and it used to land on file 0,
    // token 0 — the first token of the user's own `Main.beni`, inviting the
    // reader to think their `import` was wrong. A manifest has no tokens, so
    // the position is the whole-file 1:1 that `invalid_module_path` already
    // uses for a fault that is about a file rather than a place in one, and
    // nothing renders an excerpt because the manifest is not in the source
    // store.
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
    try testing.expectEqualDeep(diagnostic.Diagnostic{
        .code = .foreign_sibling_missing,
        .severity = .@"error",
        .span = .{
            .file = "myplat/beni.json",
            .start = .{ .line = 1, .col = 1 },
            .end = .{ .line = 1, .col = 1 },
        },
        .title = "MISSING JAVASCRIPT FILE",
        .message =
        \\I cannot find the platform's runtime file `myplat/gone.js`.
        \\
        \\A platform declares its output shape in its manifest (`"runtime"`), and that
        \\file is what the entry point hands `main` to
        \\(`docs/design/boundary.md` §5.2).
        ,
    }, r.diagnostics[0]);
    // And nothing points into the user's source.
    try testing.expect(std.mem.indexOf(u8, r.stderr, "Main.beni") == null);

    // `check` does not copy assets, so the missing runtime is invisible to
    // it and the module's own siblings are all present: it passes.
    try testing.expectEqual(@as(u8, 0), checked.exit_code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out"));
}

test "a declaration's compiler-made names do not depend on which declarations before it survive" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §4, *A compiler-made name is numbered within its
    // top-level declaration* (Cesar's decision, 2026-10-15): the counter
    // behind `$p$N` restarts at 1 for each top-level declaration. `first`
    // and `second` each destructure a tuple parameter, which makes a `$p`
    // name. One program keeps `first`, the other drops it. With one counter
    // per module, `second`'s parameter was `$p$2` in the first program and
    // `$p$1` in the second.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const module =
        \\import Node exposing (Program)
        \\
        \\
        \\first : Int × Int → Int
        \\first ( a, b ) =
        \\    a + b
        \\
        \\
        \\second : Int × Int → Int
        \\second ( c, d ) =
        \\    c * d
        \\
        \\
        \\main : Program
        \\main =
        \\
    ;
    try w.write("both/Main.beni", module ++ "    Node.print (String.fromInt (first ( 1, 2 ) + second ( 3, 4 )))\n");
    try w.write("one/Main.beni", module ++ "    Node.print (String.fromInt (second ( 3, 4 )))\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    try expectBuilt(try w.run(&.{ "build", "--platform=node", "--no-source-maps", "--root=both", "--out=both-out", "both/Main.beni" }));
    try expectBuilt(try w.run(&.{ "build", "--platform=node", "--no-source-maps", "--root=one", "--out=one-out", "one/Main.beni" }));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    const both = try w.read("both-out/Main.mjs");
    const one = try w.read("one-out/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, both, "const Main$first = ") != null);
    try testing.expect(std.mem.indexOf(u8, one, "const Main$first = ") == null);
    const second_both = try statementOf(both, "const Main$second = ");
    const second_one = try statementOf(one, "const Main$second = ");
    try testing.expectEqualStrings(second_one, second_both);
    try testing.expect(std.mem.indexOf(u8, second_one, "$p$1") != null);
}

test "a dropped declaration leaves the module's bytes exactly as a build that never wrote it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *The embedded modules' printed text, in the pack*:
    // a module's bytes are its survivor set's statements in the module's
    // order — one concatenation of runs the lowering made, with no
    // separator owned by a neighbour. A declaration the walk drops must
    // leave no trace: no blank line, no renumbered tag, no moved import.
    // `dies` keeps `gone` between two declarations `main` reaches and
    // `plain` never writes it; the two `Main.mjs` files are one file.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("dies/Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\first : Int × Int → Int
        \\first ( a, b ) =
        \\    a + b
        \\
        \\
        \\gone : Int → Int
        \\gone n =
        \\    n * 1000
        \\
        \\
        \\second : Int × Int → Int
        \\second ( c, d ) =
        \\    c * d
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (first ( 1, 2 ) + second ( 3, 4 )))
        \\
    );
    try w.write("plain/Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\first : Int × Int → Int
        \\first ( a, b ) =
        \\    a + b
        \\
        \\
        \\second : Int × Int → Int
        \\second ( c, d ) =
        \\    c * d
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (first ( 1, 2 ) + second ( 3, 4 )))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    try expectBuilt(try w.run(&.{ "build", "--platform=node", "--no-source-maps", "--root=dies", "--out=dies-out", "dies/Main.beni" }));
    try expectBuilt(try w.run(&.{ "build", "--platform=node", "--no-source-maps", "--root=plain", "--out=plain-out", "plain/Main.beni" }));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    const dies = try w.read("dies-out/Main.mjs");
    const plain = try w.read("plain-out/Main.mjs");
    // Dropped by name, its neighbours there with their tags, and the whole
    // file — head, order, every byte — the file of a build that never
    // wrote it.
    try testing.expect(std.mem.indexOf(u8, dies, "gone") == null);
    try testing.expect(std.mem.indexOf(u8, dies, "$p$1") != null);
    try testing.expectEqualStrings(plain, dies);
}

/// The top-level statement of `text` that starts with `head`: its first
/// line and every line after it that is indented or closes it.
fn statementOf(text: []const u8, head: []const u8) ![]const u8 {
    const start = std.mem.indexOf(u8, text, head) orelse return error.NoStatement;
    var end = std.mem.indexOfScalarPos(u8, text, start, '\n') orelse text.len;
    while (end + 1 < text.len) {
        const c = text[end + 1];
        if (c != ' ' and c != '}' and c != ')' and c != ']') break;
        end = std.mem.indexOfScalarPos(u8, text, end + 1, '\n') orelse text.len;
    }
    return text[start..end];
}

/// A build that succeeded: exit 0 and NOTHING on either stream.
///
/// `frontend.md` §1 gives stdout to the product and stderr to diagnostics
/// and nothing else. A build's product is the files it wrote, so there is no
/// stream left for a summary line — `check` sets the same precedent, and
/// what was written is a `--self-profile` counter instead.
fn expectBuilt(r: world.Result) !void {
    if (r.exit_code != 0) {
        std.debug.print("build failed ({d})\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ r.exit_code, r.stdout, r.stderr });
        return error.BuildFailed;
    }
    try testing.expectEqualStrings("", r.stdout);
    try testing.expectEqualStrings("", r.stderr);
}

/// Every file under `dir` is an ES module by extension. The whole tree, not
/// a list a test happens to name: the rule is about what a build may write
/// at all, so a new kind of output file has to satisfy it too.
fn expectEveryFileIsEsm(w: *World, dir: []const u8) !void {
    const files = try w.listFiles(dir);
    if (files.len == 0) {
        std.debug.print("{s} is empty, so the rule was checked against nothing\n", .{dir});
        return error.NoOutput;
    }
    for (files) |path| {
        if (std.mem.endsWith(u8, path, ".mjs")) continue;
        // The build's record of what it wrote is the one file that is not a
        // module and is never loaded (§2, *The output directory holds what
        // the last build wrote*).
        if (std.mem.eql(u8, path, "_manifest.txt")) continue;
        // A module's source map (§11) is not loaded as a module either; it
        // is named for the `.mjs` beside it, which must be there.
        if (std.mem.endsWith(u8, path, ".mjs.map")) {
            if (for (files) |other| {
                if (std.mem.eql(u8, other, path[0 .. path.len - ".map".len])) break true;
            } else false) continue;
            std.debug.print("{s}/{s} is a map with no module beside it (backend.md §11)\n", .{ dir, path });
            return error.NotAnEsModule;
        }
        std.debug.print("{s}/{s} is not a .mjs file (backend.md §2)\n", .{ dir, path });
        return error.NotAnEsModule;
    }
}

test "an unannotated pub function constant with a constraint builds and runs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // static-dispatch-spike.md §10.10 as amended. The
    // program of `check/good/ConstrainedPubFunctionConstant/`, built and
    // run: it cannot be a `run/` fixture, because every unannotated
    // constrained `pub` prints the informational `ambiguous_method_receiver`
    // warning and a `run/` build must be silent. None of the three `pub`
    // values may be refused as `constrained_constant`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("M.beni",
        \\maxOf : a, a → a
        \\    where a.compare : a, a → Order
        \\maxOf a b =
        \\    if a < b then
        \\        b
        \\
        \\    else
        \\        a
        \\
        \\
        \\pub equals =
        \\    (==)
        \\
        \\
        \\pub eqs =
        \\    λa b → a == b
        \\
        \\
        \\pub bigger =
        \\    maxOf
        \\
    );
    try w.write("Main.beni",
        \\import M
        \\import Node exposing (Program)
        \\
        \\
        \\tf : Bool → String
        \\tf b =
        \\    if b then
        \\        "t"
        \\
        \\    else
        \\        "f"
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines
        \\        [ tf (M.equals 1 2)
        \\        , tf (M.eqs "a" "a")
        \\        , tf (List.all [ 3, 3 ] (M.equals 3 _))
        \\        , String.fromInt (List.length (List.filter [ 1, 2, 1 ] (M.eqs 1 _)))
        \\        , String.fromInt (List.foldl [ 4, 9, 2 ] 0 M.bigger)
        \\        , M.bigger "a" "b"
        \\        , String.fromInt (M.bigger 1 2)
        \\        ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{ "Main.beni", "M.beni" }, .{ .stdout = "f\nt\nt\n2\n9\nb\n2\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), r.exit_code);
    // Three warnings and no error: the inferred interface carries a `where`.
    try testing.expectEqual(@as(usize, 3), std.mem.count(u8, r.stderr, "CONSTRAINT IN AN INFERRED INTERFACE"));
    try testing.expect(std.mem.indexOf(u8, r.stderr, "CONSTRAINED CONSTANT") == null);
}

// ─────────────────────────────────────────────────────────────────────────
// `bench/corpus` stays valid (its README; `frontend.md` §9.3).
//
// The corpus is what the throughput numbers of `bench/README.md` and the
// output sizes of `bench/size.mjs` are stated against, and both assume it
// checks and builds. It rotted once — a JSON module imported a library core
// does not have, and a view imported HTML functions no platform declares —
// and every check number over it then timed the error path while the size
// benchmark silently left both modules out. These two scenarios are the
// guard. The corpus is copied, so it runs from its own root exactly as the
// README's commands do and nothing is written into the repository.
// ─────────────────────────────────────────────────────────────────────────

/// Print a failed run's diagnostics, so a red scenario names the file.
fn reportUnclean(what: []const u8, r: world.Result) void {
    if (r.exit_code != 0 or !onlyPrependWarnings(r)) {
        std.debug.print("bench/corpus did not {s} clean:\n{s}\n", .{ what, r.stderr });
    }
}

/// Whether every diagnostic of `r` is a `prepend_in_loop` warning. The
/// corpus keeps its Elm-shaped prepend loops on purpose (the owner,
/// 2026-10-11: benchmark programs stay as they are, so what they measure
/// stays comparable), and since a prepend copies (`language.md` §6.8) the
/// checker warns at each; any other diagnostic is still a failure.
fn onlyPrependWarnings(r: world.Result) bool {
    for (r.diagnostics) |d| {
        if (d.code != .prepend_in_loop or d.severity != .warning) return false;
    }
    return true;
}

test "bench/corpus type-checks with no diagnostic and no platform" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTree("bench/corpus", "_expected.");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "." });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // No diagnostic of any severity but `prepend_in_loop`: a warning is
    // something every reader of the corpus steps past, and the corpus is
    // meant to be idiomatic — except for the prepend loops it keeps as they
    // were (`onlyPrependWarnings`).
    reportUnclean("check", checked);
    try testing.expectEqual(@as(u8, 0), checked.exit_code);
    try testing.expect(onlyPrependWarnings(checked));
}

test "bench/corpus builds as a library for the node platform" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTree("bench/corpus", "_expected.");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // The build `bench/size.mjs` makes of it: the corpus declares no `main`,
    // so it is a library, rooted at every exported name.
    const built = try w.run(&.{ "build", "--platform=node", "--library", "--out=out", "." });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    reportUnclean("build", built);
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expect(onlyPrependWarnings(built));

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(w.exists("out/JsonCodecs.mjs"));
    try testing.expect(w.exists("out/NotesApp.mjs"));
}

test "core List's loops read and write their arrays in place" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // backend.md §4, *`List.beni`'s loops read and write in place*: the
    // core-private `at`, `put`, `identical`, `kept` and `half`, and
    // `List.length` anywhere, are the JavaScript they compute and never a
    // call — a call of one shared function from every loop of a program is
    // what made `map2` 3.5× the cons list's. The claim is about the OUTPUT
    // TREE (core's emitted module and the one `--release` file), so it is
    // here and not in `emit/`, whose goldens are of the root package; the
    // program's answer proves the loops still compute what they did.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import List
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    xs =
        \\        List.range 1 10
        \\
        \\    kept =
        \\        List.map xs λx → x
        \\
        \\    sorted =
        \\        List.sortWith (List.filter xs λx → x > 2) λa b → Basics.compare b a
        \\    Node.print (String.join (List.map (List.map2 kept sorted (+)) String.fromInt) "," ++ " " ++ String.fromInt (List.length xs))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{"Main.beni"}, .{ .stdout = "11,11,11,11,11,11,11,11 10\n" });
    try expectBuilt(r);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // No call, and — since nothing names one as a value — no import of the
    // sibling's export either, which is what `Reach` keeps a declaration
    // alive by, so `--release` ships none of them.
    const list_mjs = try w.read("out/_core/List.mjs");
    const main_mjs = try w.read("out/Main.mjs");
    const arena = w.arena.allocator();
    for ([_][]const u8{ "List$at", "List$put", "List$identical", "List$kept", "List$half", "List$length" }) |name| {
        inline for (.{ "{s}(", "as {s},", "as {s} }}" }) |shape| {
            const needle = try std.fmt.allocPrint(arena, shape, .{name});
            for ([_][]const u8{ list_mjs, main_mjs }) |text| {
                if (std.mem.indexOf(u8, text, needle) != null) {
                    std.debug.print("expected no `{s}`, found one in:\n{s}\n", .{ needle, text });
                    return error.NotWrittenInPlace;
                }
            }
        }
    }
}

test "a schema program's issues get short fields and integer tags under --release" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `core/Schema` keeps a conversion's two functions in a host pair. Handed
    // over with `Js.from` at their own type, `b -> Result (List Issue) a`,
    // they made `Issue` — and `Direction`, `Endpoint`, `IssueCode` and
    // `PathSegment` with it — types JavaScript can see (`backend.md` §9,
    // *Item 4, taken up*), so every schema program kept their field names
    // and string tags. No JavaScript calls them: the engine reads them back
    // and calls them from beni, so they cross at a type variable, as every
    // other value the engine parks in the host does.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import Schema
        \\
        \\
        \\positive : Schema.Schema Int Int
        \\positive =
        \\    Schema.converted
        \\        Schema.int
        \\        (Schema.conversion (λn → if n > 0 then Ok n else Err []) λn → Ok n)
        \\
        \\
        \\main : Program
        \\main =
        \\    case Schema.parse positive "0" of
        \\        Ok n →
        \\            Node.print (String.fromInt n)
        \\
        \\        Err issues →
        \\            Node.print (String.join (List.map issues λi → i.message) ",")
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{ "--release", "Main.beni" }, .{ .stdout = "the conversion failed without an issue\n" });
    try expectBuilt(r);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    const out = try w.read(world.entry_file);
    for ([_][]const u8{ "direction:", "endpoint:", "\"ConversionFailed\"", "\"Decoding\"", "\"Field\"" }) |needle| {
        if (std.mem.indexOf(u8, out, needle) != null) {
            std.debug.print("expected no `{s}` in the release build, found one in:\n{s}\n", .{ needle, out });
            return error.KeptForJavaScript;
        }
    }
}

test "a program that suspends keeps Task.andThen, which core writes in beni" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Reach` added the edge from a body that may suspend to `Task.andThen`
    // only when it was a `foreign` declaration (`backend.md` §4,
    // *`Js.suspending` is its body*): written in beni, it was dropped, and
    // `Main` imported a name the build never wrote. `Main`'s own code
    // suspends, but it calls no kernel function that calls `andThen`:
    // `yieldNow` parks in tail position.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Io
        \\import Node exposing (Program)
        \\import Task
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    Task.yieldNow ⊤
        \\    Node.print "yielded"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{"Main.beni"}, .{ .stdout = "yielded\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
}

test "Io.run writes each log line to standard error as logfmt, in both builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `boundary.md` §9.8.15 (b): `Io.run` installs a sink that writes one
    // `Log.logfmt` line per entry to standard error, so standard output
    // holds only what the `Program` prints. A virtual clock fixes the
    // time (transparent-effects-proposal.md §17.11, *Fixtures*), and
    // `Debug` is below the default minimum. A line carries the fiber's
    // log spans and annotations. `--release` keeps every call.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Clock
        \\import Io
        \\import Log
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    Clock.run (Clock.virtual 1760000000000) λ⊤ →
        \\        Log.info "listening"
        \\        Log.debug "not written"
        \\        Log.warn "slow \"disk\""
        \\        Log.annotate "user" "7" λ⊤ →
        \\            Log.span "save" λ⊤ →
        \\                Log.error "failed"
        \\    Node.print "done"
        \\
    );
    const expected: world.Expected = .{
        .stdout = "done\n",
        .stderr = .{ .exact =
        \\timestamp=2025-10-09T08:53:20.000Z level=INFO message=listening
        \\timestamp=2025-10-09T08:53:20.000Z level=WARN message="slow \"disk\""
        \\timestamp=2025-10-09T08:53:20.000Z level=ERROR message=failed save=0ms user=7
        \\
        },
    };

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const dev = try w.buildAndRun(&.{"Main.beni"}, expected);
    const release = try w.buildAndRun(&.{ "--release", "Main.beni" }, expected);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(dev);
    try expectBuilt(release);
}

test "a node program without Io.run logs Warn and Error to standard error, through the console" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A program that never calls `Io.run` logs through core's default sink
    // (transparent-effects-proposal.md §17.11): the console method for the
    // level. On Node, `console.info` writes standard output, and
    // `console.warn` and `console.error` write standard error. `Debug` is
    // below the default minimum. `--release` keeps every call.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Log
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Log.debug "not written"
        \\    Log.info "an info line"
        \\    Log.warn "a warning"
        \\    Log.error "an error"
        \\    Node.print "done"
        \\
    );
    const expected: world.Expected = .{
        .stdout = "an info line\ndone\n",
        .stderr = .{ .exact = "a warning\nan error\n" },
    };

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const dev = try w.buildAndRun(&.{"Main.beni"}, expected);
    const release = try w.buildAndRun(&.{ "--release", "Main.beni" }, expected);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(dev);
    try expectBuilt(release);
}

test "a log line written just before a defect is on standard error before the defect's report" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The sink `Io.run` installs writes each line at once (`boundary.md`
    // §9.8.15 (b)): a line that a buffer held would be lost when the defect
    // stops the program, and the line that says what went wrong is the one
    // a program writes last.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Clock
        \\import Io
        \\import Log
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    Clock.run (Clock.virtual 0) λ⊤ →
        \\        Log.error "about to fail"
        \\        Debug.todo "the defect"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=node", "--out=" ++ world.default_out, "Main.beni" });
    try expectBuilt(built);
    const r = try w.nodeWith(world.entry_file, world.default_timeout_ms);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Node's report names the build's own paths and lines, so only the
    // order of the two is asserted.
    try testing.expectEqual(@as(u8, 1), r.exit_code);
    try testing.expectEqualStrings("", r.stdout);
    const line = std.mem.indexOf(u8, r.stderr, "timestamp=1970-01-01T00:00:00.000Z level=ERROR message=\"about to fail\"\n") orelse {
        std.debug.print("no log line on standard error:\n{s}\n", .{r.stderr});
        return error.LogLineMissing;
    };
    const report = std.mem.indexOf(u8, r.stderr, "TODO: the defect") orelse {
        std.debug.print("no report of the defect on standard error:\n{s}\n", .{r.stderr});
        return error.DefectReportMissing;
    };
    try testing.expect(line < report);
}

/// A program whose building loop's exit calls `List`'s core-private `close`,
/// one of the values the emitter calls from other modules (`backend.md` §4,
/// *The emitter's imports of the core-private exports*). Since the list
/// runtime moved to beni, the shipped core's `close` has a beni body; while
/// all five were `foreign`, that hid that `Lower` treated a beni-bodied one
/// as a value nobody calls. Its body is an `if`, so `--release` keeps it a
/// function of its own rather than writing it into its one caller.
fn writeCloseProgram(w: *World) !void {
    // A building loop whose exit hands `close` a non-empty rest.
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\above : List Int → List Int
        \\above xs =
        \\    case xs of
        \\        [ x, …rest ] →
        \\            if x > 2 then
        \\                [ x, …above rest ]
        \\
        \\            else
        \\                above rest
        \\
        \\        [] →
        \\            [ 99, 100 ]
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.join (List.map (above [ 1, 2, 3, 4 ]) String.fromInt) ",")
        \\
    );
}

test "a core-private List value the emitter calls is exported when it has a beni body" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Main`'s loop calls `List$close`, which `core/List` exported only
    // when it was `foreign`: with a beni body the program failed to load,
    // `… does not provide an export named 'List$close'`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeCloseProgram(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{"Main.beni"}, .{ .stdout = "3,4,99,100\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
}

test "a core-private List value the emitter calls keeps its result under --release" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `--release` writes a private function whose every caller discards
    // its result without a `return` (§4, *A result nothing reads*). The
    // emitter's calls of `close` are in no BIR, so a beni-bodied `close`
    // looked uncalled and returned `undefined`: `Main` then read
    // `undefined.length`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeCloseProgram(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.buildAndRun(&.{ "--release", "Main.beni" }, .{ .stdout = "3,4,99,100\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
}

test "a --core-root core without a core-private List value the emitter calls is refused where a module needs it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A list pattern's `rest` is `List$view`, which the emitter imports
    // from `core/List` by its printed name (`backend.md` §4, *The
    // emitter's imports of the core-private exports*). A core without it
    // built with no diagnostic and exit 0, and the program then failed to
    // load: `… does not provide an export named 'List$view'`. Here the
    // value is renamed `viewAt`, so `core/List` itself still builds — its
    // own code names it and never binds a `rest` — and lacks only the name
    // the emitter imports.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try w.copyTreeInto("core", "mycore", "_");
    var beni = try w.read("mycore/List.beni");
    for ([_][]const u8{ "\nview : ", "view xs " }) |old| {
        if (std.mem.count(u8, beni, old) == 0) return error.CoreChanged;
        const new = try std.mem.replaceOwned(u8, arena, old, "view", "viewAt");
        beni = try std.mem.replaceOwned(u8, arena, beni, old, new);
    }
    try w.write("mycore/List.beni", beni);
    // Not a tail call, so `rest` is a list of its own: a view.
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\count : List Int → Int
        \\count xs =
        \\    case xs of
        \\        [] →
        \\            0
        \\
        \\        [ _, …rest ] →
        \\            1 + count rest
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (count [ 1, 2, 3 ]))
        \\
    );
    // The same core builds a program that binds no `rest`.
    try w.write("Other.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (List.length [ 1, 2, 3 ]))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const refused = try w.run(&.{ "build", "--platform=node", "--core-root=mycore", "--out=refused", "Main.beni" });
    const other = try w.buildAndRun(&.{ "--core-root=mycore", "Other.beni" }, .{ .stdout = "3\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 1), refused.exit_code);
    try testing.expectEqual(@as(usize, 1), refused.diagnostics.len);
    const d = refused.diagnostics[0];
    try testing.expectEqual(diagnostic.Code.core_contract_violation, d.code);
    try testing.expect(std.mem.endsWith(u8, d.span.file, "Main.beni"));
    try testing.expect(std.mem.indexOf(u8, d.message, "`List.view`") != null);
    try expectBuilt(other);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY STATE                            │
    // └─────────────────────────────────────────┘
    // A refused build writes nothing (backend.md §2).
    try testing.expect(!w.exists("refused/Main.mjs"));
}

test "the release specialiser's list sweeps do not grow with lists they cannot act on" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *Whole-program specialisation*, dated note
    // 2026-10-02: the statement-list sweeps (scalar replacement, constructor
    // folding, `x = x`) walk the whole program after every round, and a
    // list holding nothing they could act on is left uncopied. One program
    // at two sizes of a `case` whose arms hold no candidate — a literal
    // `return` each — must copy the same number of lists: the count is
    // `--self-profile`'s `spec_lists_examined`, which every list the sweeps
    // copied once counted.
    const small = try specListsExamined(64);
    const large = try specListsExamined(1024);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(small, large);
}

/// `spec_lists_examined` of a `--release` build of a `case` of `arms`
/// literal arms beside a `main` that calls it through `List.map`.
fn specListsExamined(arms: usize) !u64 {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    var source: std.Io.Writer.Allocating = .init(testing.allocator);
    defer source.deinit();
    const out = &source.writer;
    try out.writeAll("import Node exposing (Program)\n\n\ng : Int → Int\ng k =\n    case k of\n");
    for (0..arms) |i| try out.print("        {d} →\n            {d}\n\n", .{ i, i + 1 });
    try out.writeAll(
        \\        _ →
        \\            -1
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines (List.map [ 0, 1 ] λk → String.fromInt (g k))
        \\
    );
    try w.write("Main.beni", source.written());
    const r = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--no-cache", "--release", "--self-profile=trace.json", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(r);
    const Event = struct {
        ph: []const u8,
        args: struct { spec_lists_examined: ?u64 = null } = .{},
    };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read("trace.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    for (parsed.value.traceEvents) |e| {
        if (std.mem.eql(u8, e.ph, "C")) if (e.args.spec_lists_examined) |v| return v;
    }
    return error.NoCounter;
}

test "the release specialiser keeps fact 3 for an analysis after a change fact 3 does not read" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // #575 (`backend.md` §9, *As built 2026-10-21 — an analysis keeps fact
    // 3 when nothing it reads changed*): `run/ReleaseReadAcrossWrite`'s
    // `const n = h.cell.v` is kept by lowering for `Js.read`, and released
    // once fact 3 shows `h.cell` is an object of the program
    // (`releaseKeeps`). The facts are asked once more, of a program in
    // which nothing fact 3 reads changed since its last solve: that
    // analysis keeps the state instead of solving again. The ReleaseSafe
    // compiler the tests run solves anyway and compares on a program this
    // small (`Pts.checkKept`), and the corpus runs the program in both
    // builds.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("tests/corpus/run/ReleaseReadAcrossWrite", ".", "_");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=./platform", "--out=out", "--no-cache", "--release", "--self-profile=trace.json", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectBuilt(r);
    const Event = struct {
        ph: []const u8,
        args: struct {
            spec_solves: ?u64 = null,
            spec_points_to_runs: ?u64 = null,
            spec_points_to_reused: ?u64 = null,
        } = .{},
    };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read("trace.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var analyses: ?u64 = null;
    var runs: ?u64 = null;
    var reused: ?u64 = null;
    for (parsed.value.traceEvents) |e| {
        if (!std.mem.eql(u8, e.ph, "C")) continue;
        if (e.args.spec_solves) |v| analyses = v;
        if (e.args.spec_points_to_runs) |v| runs = v;
        if (e.args.spec_points_to_reused) |v| reused = v;
    }
    // Since slice 6 (#676) a solve follows only a structural pass, and
    // `releaseKeeps` and the solve after it are gone: a kept binding the
    // facts release is the liveness read-off's, in the same rewrite. The
    // rounds that asked the facts again of a program fact 3 had not seen
    // change are gone with them, so no solve keeps the state here; the
    // pass loop's solves still may (`fact3Kept`). Every solve solved.
    // Since the structural passes run before the first solve (#781), the
    // pass after it finds nothing in this program, and it solves once.
    try testing.expectEqual(@as(?u64, 0), reused);
    try testing.expectEqual(@as(?u64, 1), analyses);
    try testing.expect(runs.? >= analyses.? - reused.?);
}

test "the release specialiser solves a call chain deeper than the sweeps' old cap" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Research 52's E1 (`emit/release/app/SpecDeepChain`): each function
    // passes its parameter to the next, fact 1 runs from caller to callee
    // and the sweeps walked callees first, so each level cost a sweep, and
    // 24 levels hit the cap of 24 sweeps: the first analysis rewrote
    // nothing. The combined solver (`backend.md` §9, *The combined
    // solver*, slice 4) has no sweep to run out of: 22 levels and 24 are
    // alike, and no solve reaches its work budget.
    const shallow = try specCounters(22);
    const deep = try specCounters(24);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for ([_]SpecCounters{ shallow, deep }) |c| {
        try testing.expect(c.analyses >= 1);
        try testing.expect(c.constraints > 0);
        try testing.expectEqual(@as(u64, 0), c.budget_hit);
    }
}

test "the release specialiser counts fact 3's sets, edges and load cells, and names its largest set" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `plans/type-directed-points-to.md` slice 0: what fact 3's sets cost
    // is four `--self-profile` counters — the most sites one var held, the
    // site words the sets allocated, the copy edges and the load cells —
    // and the hidden `--points-to-largest` names the var that held the
    // most, so that a merge that is still there can be found in the
    // source. Points through a record update, a member read and a
    // `List.map`: a spread, a load cell and a copy each.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\type alias Point =
        \\    { x : Int, y : Int }
        \\
        \\
        \\move : Point, Int → Point
        \\move p d =
        \\    { p | x = p.x + d }
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines (List.map [ { x = 1, y = 2 }, { x = 3, y = 4 } ] λp → String.fromInt (move p 5).x)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.runWith(&.{ "build", "--platform=node", "--out=plain", "--no-cache", "--release", "--self-profile=trace.json", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(plain);
    const counters = try ptsCounters(&w);
    const traced = try w.runWith(&.{ "build", "--platform=node", "--out=traced", "--no-cache", "--release", "--points-to-largest", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expect(counters.max_set >= 1);
    // Every set of `max_set` sites was allocated, and more besides.
    try testing.expect(counters.set_words >= counters.max_set);
    try testing.expect(counters.edges >= 1);
    try testing.expect(counters.load_cells >= 1);
    // On stderr: a line that names the largest set by its size and a
    // place in the program, then a line per file its sites were made in.
    try testing.expectEqual(@as(u8, 0), traced.exit_code);
    try testing.expectEqualStrings("", traced.stdout);
    const head = try std.fmt.allocPrint(w.arena.allocator(), "beni: points-to: the largest set holds {d} sites: ", .{counters.max_set});
    try testing.expect(std.mem.startsWith(u8, traced.stderr, head));
    try testing.expect(std.mem.endsWith(u8, traced.stderr, "\n"));
    var lines = std.mem.splitScalar(u8, traced.stderr[0 .. traced.stderr.len - 1], '\n');
    var count: usize = 0;
    while (lines.next()) |line| : (count += 1) try testing.expect(std.mem.startsWith(u8, line, "beni: points-to: "));
    try testing.expect(count >= 2);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The instrument changes no byte.
    try expectSameTree(&w, "plain", "traced");
}

const PtsCounters = struct { max_set: u64 = 0, set_words: u64 = 0, edges: u64 = 0, load_cells: u64 = 0 };

/// Fact 3's counters from the `--self-profile` trace a build wrote to
/// `trace.json`: all four must be there.
fn ptsCounters(w: *World) !PtsCounters {
    const Event = struct {
        ph: []const u8,
        args: struct {
            spec_pts_max_set: ?u64 = null,
            spec_pts_set_words: ?u64 = null,
            spec_pts_edges: ?u64 = null,
            spec_pts_load_cells: ?u64 = null,
        } = .{},
    };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read("trace.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var counters: PtsCounters = .{};
    var seen: u32 = 0;
    for (parsed.value.traceEvents) |e| {
        if (!std.mem.eql(u8, e.ph, "C")) continue;
        if (e.args.spec_pts_max_set) |v| {
            counters.max_set = v;
            seen += 1;
        }
        if (e.args.spec_pts_set_words) |v| {
            counters.set_words = v;
            seen += 1;
        }
        if (e.args.spec_pts_edges) |v| {
            counters.edges = v;
            seen += 1;
        }
        if (e.args.spec_pts_load_cells) |v| {
            counters.load_cells = v;
            seen += 1;
        }
    }
    if (seen != 4) return error.NoCounter;
    return counters;
}

test "a page build makes each module's edge lists once and lowers and prints each module once" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A `browser-tea` page has a runtime module, so its build walks the
    // declaration graph two times and lowers the modules that are not core
    // or the runtime module before the second walk (`backend.md` §15.1,
    // *The runtime module*, amended 2026-10-15 and 2026-10-21). The second
    // walk reads the edge lists the first made, and the second lowering
    // takes each module of the first whose answers the second walk left
    // alone (#608): here every one, so each module is lowered once and
    // printed once. Before #94, `edge_lists` was two times the modules of
    // the graph and every module the first lowering took was printed two
    // times; before #608, it was lowered two times.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Inc
        \\
        \\
        \\view : Int → Html Msg
        \\view count =
        \\    <button onClick={Inc}>{String.fromInt count}</button>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → 0, update = λ_ n → n + 1, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=browser-tea", "--out=out", "--no-cache", "--self-profile=trace.json", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(r);
    const counters = try emitCounters(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Every module of the graph is checked here or installed from the
    // embedded core. Each module the binary carries reads its edge lists
    // from the checked core, and each other module has its lists made
    // once (`fast-compiler.md` §8, *The checked core, embedded*, amended
    // 2026-10-15).
    // A development build writes a source map beside every module it
    // printed, and nothing else ends in `.mjs.map`.
    var maps: u64 = 0;
    for (try w.listFiles("out")) |path| {
        if (std.mem.endsWith(u8, path, ".mjs.map")) maps += 1;
    }
    try testing.expect(maps != 0);
    try testing.expectEqualDeep(EmitCounters{
        .embedded_modules = counters.embedded_modules,
        .modules_checked = counters.modules_checked,
        .edge_lists = counters.modules_checked,
        .edge_lists_embedded = counters.embedded_modules,
        .reach_walks = 2,
        .modules_lowered = maps,
        .modules_printed = maps,
        .emit_units_embedded = counters.emit_units_embedded,
        .emit_units_lowered = counters.emit_units_lowered,
    }, counters);
}

test "a release page build lowers each module once" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The same page under `--release`, which keeps every lowering for
    // whole-program specialisation (`backend.md` §9) and prints the modules
    // of its one file. The first lowering takes the page's own module and
    // the platform modules that are not the runtime module; the walk from
    // the narrower roots changes no answer any of them read, so the second
    // lowering lowers only core and the runtime module (#608). Before, it
    // lowered every module again: 9 lowerings of 6 modules.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Inc
        \\
        \\
        \\view : Int → Html Msg
        \\view count =
        \\    <button onClick={Inc}>{String.fromInt count}</button>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → 0, update = λ_ n → n + 1, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "build", "--platform=browser-tea", "--release", "--out=out", "--no-cache", "--self-profile=trace.json", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(r);
    const counters = try emitCounters(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // One file, and each module in it lowered once: none is lowered two
    // times, and none is lowered that the file does not hold.
    var files: u64 = 0;
    for (try w.listFiles("out")) |path| {
        if (std.mem.endsWith(u8, path, ".mjs")) files += 1;
    }
    try testing.expectEqual(1, files);
    try testing.expectEqual(2, counters.reach_walks);
    try testing.expect(counters.modules_printed > 1);
    try testing.expectEqual(counters.modules_printed, counters.modules_lowered);
}

test "a program builds the same with the edge lists the binary carries as with lists it builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A build reads the edge lists of the modules the binary carries from
    // the checked core, keyed by the module key and `--release` and
    // (`fast-compiler.md` §8, *The checked core,
    // embedded*, amended 2026-10-15). A core read through `--core-root`
    // installs nothing from it, so the same program then builds every
    // module's lists. The two trees must be the same, in development and
    // under `--release`: a row that differs from the list a build would
    // make is an input its key does not cover. `run/ReleaseEverything`
    // reaches `Dict`, `List` and `String` and their patterns and derived
    // comparisons. Source maps name the core's path, which `--core-root`
    // moves, so neither build writes them.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "mycore", "_");
    try copyFixture(&w, "tests/corpus/run/ReleaseEverything.beni", "Main.beni");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    _ = try expectSameWithBuiltEdges(&w, "--platform=node", "dev", &.{"Main.beni"}, false);
    _ = try expectSameWithBuiltEdges(&w, "--platform=node", "release", &.{ "--release", "Main.beni" }, false);
}

test "a development build's cached units write the same source maps as a core built here" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The join splices a cached unit's text and its marks, and numbers the
    // row's name identities into this module's one source map. A map that
    // differs from the one the same module lowers to is the finding: the
    // names array's order is first-occurrence order, so a dead canonical
    // unit must not put a name behind a live one. `--core-root=mycore`
    // changes only how a map spells the core's path; the helper normalizes
    // that spelling.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "mycore", "_");
    try copyFixture(&w, "tests/corpus/run/Arithmetic.beni", "Main.beni");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    _ = try expectSameWithBuiltEdges(&w, "--platform=node", "maps", &.{"Main.beni"}, true);
}

test "a program that suspends builds the same with the edge lists the binary carries as with lists it builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The previous test for a suspendable body, a node of its own in an
    // edge list: `run/SuspendLoopClosure` sleeps in a loop, so it reaches
    // `Task` and the bodies of `core` that may suspend.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "mycore", "_");
    try copyFixture(&w, "tests/corpus/run/SuspendLoopClosure.beni", "Main.beni");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    _ = try expectSameWithBuiltEdges(&w, "--platform=node", "dev", &.{"Main.beni"}, false);
}

test "a page builds the same with the edge lists the binary carries as with lists it builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The previous test for the platform modules: a `browser-tea` page
    // reaches `browser`'s runtime module, `Http`, the markup vocabulary
    // and core's `Schema`, whose rows are keyed by a chain with markup.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "mycore", "_");
    try copyFixture(&w, "tests/corpus/browser/tea/ApiItems.beni", "Main.beni");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    const counters = try expectSameWithBuiltEdges(&w, "--platform=browser-tea", "page", &.{"Main.beni"}, false);
    // §9's other side: this page's build lowers 41 units it cannot take — a
    // platform unit falls back — and the trees above still match.
    try testing.expect(counters.emit_units_lowered > 0);
}

test "a program over the schema-shape threshold builds the same with the edge lists the binary carries as with lists it builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `schema.md` §6's fork gives a program over `SchemaValid.shape_threshold`
    // validator runs the shapes side, and `run/SchemaShapeThreshold` has
    // thirty. The answer is a fact a row must carry (`backend.md` §9, issue
    // #432): the rows the binary carries were made under the canonical
    // answer, and a build's own modules are on the other side of the
    // threshold only as far as their own bytes can see it. The two trees
    // must agree, at the default answer and at `--schema-shapes=never` —
    // and the two defaults must differ, or the fixture stopped crossing the
    // threshold and neither comparison says anything about the fork.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "mycore", "_");
    try copyFixture(&w, "tests/corpus/run/SchemaShapeThreshold.beni", "Main.beni");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    _ = try expectSameWithBuiltEdges(&w, "--platform=node", "shapes", &.{"Main.beni"}, false);
    _ = try expectSameWithBuiltEdges(&w, "--platform=node", "shapes-never", &.{ "--schema-shapes=never", "Main.beni" }, false);
    try expectDifferentTrees(&w, "shapes-embedded", "shapes-never-embedded");
}

test "a page builds the same under --release with the edge lists the binary carries as with lists it builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The `--release` rows of the platform modules, which drop the other
    // arm of each `if Js.development`: `browser/tea/SettlesManyFibers`
    // runs keyed commands as fibers, so it reaches `Tea`, `core/Task` and
    // their suspendable bodies.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "mycore", "_");
    try copyFixture(&w, "tests/corpus/browser/tea/SettlesManyFibers.beni", "Main.beni");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    _ = try expectSameWithBuiltEdges(&w, "--platform=browser-tea", "page", &.{ "--release", "Main.beni" }, false);
}

/// One fixture of the corpus, copied into the project at `to`.
fn copyFixture(w: *World, from: []const u8, to: []const u8) !void {
    const bytes = try std.Io.Dir.cwd().readFileAlloc(w.io, from, w.arena.allocator(), .limited(1 << 20));
    try w.write(to, bytes);
}

/// Build `args` for `platform` three times and expect three builds that
/// succeed with the same diagnostics and the same tree: into
/// `<out>-embedded` with the edge lists read from the checked core, into
/// `<out>-jobs1` the same on one thread, and into `<out>-built` with the
/// project's copy of core under `--core-root`, which reads no row and
/// builds every module's lists. The one-thread build holds the rows and the
/// walk to CLAUDE.md rule 5: workers read rows in whatever order they take
/// modules, and the tree must not show it.
fn expectSameWithBuiltEdges(w: *World, platform: []const u8, out: []const u8, args: []const []const u8, mapped: bool) !EmitCounters {
    const arena = w.arena.allocator();
    const hows = [_][]const u8{ "embedded", "jobs1", "built" };
    var dirs: [hows.len][]const u8 = undefined;
    var stderrs: [hows.len][]const u8 = undefined;
    var embedded_counters: EmitCounters = .{};
    for (hows, &dirs, &stderrs) |how, *dir, *stderr| {
        dir.* = try std.fmt.allocPrint(arena, "{s}-{s}", .{ out, how });
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(arena, &.{ "build", platform, "--no-cache", "--self-profile=trace.json" });
        if (!mapped) try argv.append(arena, "--no-source-maps");
        try argv.append(arena, try std.fmt.allocPrint(arena, "--out={s}", .{dir.*}));
        if (std.mem.eql(u8, how, "jobs1")) try argv.append(arena, "--jobs=1");
        if (std.mem.eql(u8, how, "built")) try argv.append(arena, "--core-root=mycore");
        try argv.appendSlice(arena, args);
        const r = try w.runWith(argv.items, .{ .raw_diagnostics = true });
        try testing.expectEqual(@as(u8, 0), r.exit_code);
        try testing.expectEqualStrings("", r.stdout);
        stderr.* = r.stderr;
        const counters = try emitCounters(w);
        if (std.mem.eql(u8, how, "embedded")) embedded_counters = counters;
        const release = blk: {
            for (args) |a| if (std.mem.eql(u8, a, "--release")) break :blk true;
            break :blk false;
        };
        if (std.mem.eql(u8, how, "built")) {
            try testing.expectEqual(@as(u64, 0), counters.edge_lists_embedded);
            try testing.expectEqual(@as(u64, 0), counters.emit_units_embedded);
        } else {
            try testing.expect(counters.edge_lists_embedded != 0);
            // A development build prints the units of the rows it reads; a
            // release build's bytes come from the release optimiser, so it
            // reads none (`backend.md` §9, *The join*).
            if (release) {
                try testing.expectEqual(@as(u64, 0), counters.emit_units_embedded);
            } else {
                try testing.expect(counters.emit_units_embedded != 0);
            }
        }
    }
    const want = try w.listFiles(dirs[0]);
    try testing.expect(want.len > 1);
    for (dirs[1..], stderrs[1..]) |dir, stderr| {
        try testing.expectEqualStrings(stderrs[0], stderr);
        const got = try w.listFiles(dir);
        try testing.expectEqual(want.len, got.len);
        for (want, got) |a, b| {
            try testing.expectEqualStrings(a, b);
            const want_bytes = try w.read(try std.fs.path.join(arena, &.{ dirs[0], a }));
            const got_bytes = try w.read(try std.fs.path.join(arena, &.{ dir, b }));
            // A source map names the core's path, and the two builds spell
            // it differently: the embedded core is `beni:///core/…`, a core
            // read through `--core-root=mycore` is the relative path from
            // the map to the file. That spelling is the only expected
            // difference; the rest — every generated position, every mapping
            // and the whole `names` array — must be byte-identical, cached
            // units included. The manifest hashes those maps, so its map
            // lines are masked; the map bytes themselves are compared here.
            const want_cmp = if (mapped and std.mem.endsWith(u8, a, ".mjs.map"))
                try comparableMapSources(arena, want_bytes)
            else if (mapped and std.mem.eql(u8, a, "_manifest.txt"))
                try comparableManifestHashes(arena, want_bytes)
            else
                want_bytes;
            const got_cmp = if (mapped and std.mem.endsWith(u8, b, ".mjs.map"))
                try comparableMapSources(arena, got_bytes)
            else if (mapped and std.mem.eql(u8, b, "_manifest.txt"))
                try comparableManifestHashes(arena, got_bytes)
            else
                got_bytes;
            testing.expectEqualStrings(want_cmp, got_cmp) catch |err| {
                std.debug.print("{s} differs between {s} and {s}\n", .{ a, dirs[0], dir });
                return err;
            };
        }
    }
    return embedded_counters;
}

/// A map's `sources` names the core two ways: `beni:///core/…` when the
/// binary carries it, the relative path from the map's directory to
/// `mycore/…` when `--core-root` reads it. Both become `core/…`, so the
/// comparison is about the map's positions rather than where its source
/// came from. The same two substitutions run on both trees, whose sources
/// are the same inputs; a source that contained either spelling would be
/// rewritten on both sides, so the rewrite cannot make two different
/// sources equal.
fn comparableMapSources(arena: std.mem.Allocator, bytes: []const u8) ![]const u8 {
    const embedded = try std.mem.replaceOwned(u8, arena, bytes, "beni:///core/", "core/");
    return std.mem.replaceOwned(u8, arena, embedded, "../../mycore/", "core/");
}

/// A manifest hashes every file, its maps included, and a core map's hash
/// covers the source spelling `comparableMapSources` normalizes. Zero those
/// hashes on both sides: the maps themselves are compared, so the manifest
/// still holds every other file's bytes and every path. A line is the hash
/// and the path, with no size column that the two spellings could move.
fn comparableManifestHashes(arena: std.mem.Allocator, bytes: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var rest = bytes;
    var first = true;
    while (rest.len > 0) {
        const end = std.mem.indexOfScalar(u8, rest, '\n') orelse rest.len;
        const line = rest[0..end];
        if (!first) try out.append(arena, '\n');
        first = false;
        if (std.mem.endsWith(u8, line, ".mjs.map")) {
            if (std.mem.indexOfScalar(u8, line, ' ')) |space| {
                try out.appendSlice(arena, "0000000000000000");
                try out.appendSlice(arena, line[space..]);
            } else try out.appendSlice(arena, line);
        } else try out.appendSlice(arena, line);
        rest = if (end < rest.len) rest[end + 1 ..] else rest[rest.len..];
    }
    return out.toOwnedSlice(arena);
}

/// Expect two output trees of the same project under different flags to
/// differ somewhere. Used to prove a fixture still sits on one side of a
/// threshold: if the two builds agreed, a comparison across the threshold
/// would say nothing about it.
fn expectDifferentTrees(w: *World, a: []const u8, b: []const u8) !void {
    const arena = w.arena.allocator();
    const left = try w.listFiles(a);
    const right = try w.listFiles(b);
    // A file one build writes and the other does not is already a
    // difference; the shape-run and worker sides of the threshold reach
    // different core modules, so their trees may hold different files.
    if (left.len != right.len) return;
    for (left, right) |fa, fb| {
        if (!std.mem.eql(u8, fa, fb)) return;
        const x = try w.read(try std.fs.path.join(arena, &.{ a, fa }));
        const y = try w.read(try std.fs.path.join(arena, &.{ b, fb }));
        if (!std.mem.eql(u8, x, y)) return;
    }
    return error.ExpectedDifference;
}

const EmitCounters = struct {
    embedded_modules: u64 = 0,
    modules_checked: u64 = 0,
    edge_lists: u64 = 0,
    edge_lists_embedded: u64 = 0,
    reach_walks: u64 = 0,
    modules_lowered: u64 = 0,
    modules_printed: u64 = 0,
    emit_units_embedded: u64 = 0,
    emit_units_lowered: u64 = 0,
};

/// Reachability's and lowering's counters (`backend.md` §9, §15.1) from
/// the `--self-profile` trace a build wrote to `trace.json`, and what they
/// are compared with.
fn emitCounters(w: *World) !EmitCounters {
    const Event = struct {
        ph: []const u8,
        args: struct {
            embedded_modules: ?u64 = null,
            modules_checked: ?u64 = null,
            edge_lists: ?u64 = null,
            edge_lists_embedded: ?u64 = null,
            reach_walks: ?u64 = null,
            modules_lowered: ?u64 = null,
            modules_printed: ?u64 = null,
            emit_units_embedded: ?u64 = null,
            emit_units_lowered: ?u64 = null,
        } = .{},
    };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read("trace.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var counters: EmitCounters = .{};
    var seen: u32 = 0;
    for (parsed.value.traceEvents) |e| {
        if (!std.mem.eql(u8, e.ph, "C")) continue;
        inline for (@typeInfo(EmitCounters).@"struct".field_names) |name| {
            if (@field(e.args, name)) |v| {
                @field(counters, name) = v;
                seen += 1;
            }
        }
    }
    if (seen != @typeInfo(EmitCounters).@"struct".field_names.len) return error.NoCounter;
    return counters;
}

const SpecCounters = struct {
    analyses: u64 = 0,
    constraints: u64 = 0,
    budget_hit: u64 = 0,
};

/// The specialiser's counters of a `--release` build of research 52's E1
/// chain of `levels` functions.
fn specCounters(levels: usize) !SpecCounters {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    var source: std.Io.Writer.Allocating = .init(testing.allocator);
    defer source.deinit();
    const out = &source.writer;
    try out.writeAll("import Node exposing (Program)\n\n\n");
    for (1..levels + 1) |k| {
        try out.print("f{d} : Int → Int\nf{d} x =\n    if x * 3 > 1000 then\n        x\n    else\n", .{ k, k });
        if (k < levels) {
            try out.print("        f{d} x * 2 + f{d} x\n\n\n", .{ k + 1, k + 1 });
        } else try out.writeAll("        x + 1\n\n\n");
    }
    try out.writeAll("main : Program\nmain =\n    Node.print (String.fromInt (f1 7))\n");
    try w.write("Main.beni", source.written());
    const r = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--no-cache", "--release", "--self-profile=trace.json", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(r);
    const Event = struct {
        ph: []const u8,
        args: struct {
            spec_solves: ?u64 = null,
            spec_solve_constraints: ?u64 = null,
            spec_solve_budget_hit: ?u64 = null,
        } = .{},
    };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read("trace.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var counters: SpecCounters = .{};
    var seen: u32 = 0;
    for (parsed.value.traceEvents) |e| {
        if (!std.mem.eql(u8, e.ph, "C")) continue;
        if (e.args.spec_solves) |v| {
            counters.analyses = v;
            seen += 1;
        }
        if (e.args.spec_solve_constraints) |v| {
            counters.constraints = v;
            seen += 1;
        }
        if (e.args.spec_solve_budget_hit) |v| {
            counters.budget_hit = v;
            seen += 1;
        }
    }
    if (seen != 3) return error.NoCounter;
    return counters;
}

test "the release specialiser writes every independent function called once in one count of the program" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *A function called once is written where it is
    // called*, *As built — one count writes every independent candidate*
    // (#576): 260 `pub` functions of another module, each called once from
    // its own binding. Each is a candidate no write touches, so the first
    // count writes all of them and the second finds none: one structural
    // pass. Before, the pass wrote 256 and stopped at its cap
    // (`spec_inline_capped` 1), and a second pass, with its analysis, wrote
    // the rest.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const n = 260;
    var lib: std.Io.Writer.Allocating = .init(testing.allocator);
    defer lib.deinit();
    for (1..n + 1) |i| try lib.writer.print(
        "pub f{d} : Int → Int\nf{d} x =\n    y = x * {d}\n    z = y + x\n    case z of\n        0 →\n            1\n\n        _ →\n            z * y + {d}\n\n\n",
        .{ i, i, i, i },
    );
    try w.write("Lib.beni", lib.written());
    var main: std.Io.Writer.Allocating = .init(testing.allocator);
    defer main.deinit();
    try main.writer.writeAll("import Lib\nimport Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.printLines (List.map [ 1, 2, 3 ] λn → String.fromInt (total n))\n\n\ntotal : Int → Int\ntotal n =\n");
    for (1..n + 1) |i| try main.writer.print("    a{d} = Lib.f{d} n\n", .{ i, i });
    try main.writer.writeAll("    a1");
    for (2..n + 1) |i| try main.writer.print(" + a{d}", .{i});
    try main.writer.writeAll("\n");
    try w.write("Main.beni", main.written());

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const c = try inlineCounters(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // And `total`, called once, and since slice 6 (#676) core `List`'s
    // length setter, written into the loop that calls it once the liveness
    // read-off has left that loop's body small; and since 2026-10-23 (#877)
    // the two single-call functions the `node` platform's beni `printLines`
    // reaches, `String.join` and the list reader it calls; and since the
    // trie went (2026-12-23, #2569), `List.base`, which only `List.map`
    // calls here, written into it: `c(a)?a:a.b`.
    try testing.expectEqual(@as(u64, n + 5), c.spec_inlined);
    try testing.expectEqual(@as(u64, 0), c.spec_inline_capped);
    try testing.expectEqual(@as(u64, 0), c.spec_inline_waits);
    // Since #781 the 260 are written before the first solve. The length
    // setter waits for the liveness read-off, so it takes the pass after
    // that solve, with a solve of its own and its two counts; then the
    // count of the pass that found nothing to do.
    try testing.expectEqual(@as(u64, 1), c.spec_passes);
    try testing.expectEqual(@as(u64, 2), c.spec_solves);
    try testing.expectEqual(@as(u64, 5), c.spec_inline_scans);
}

test "the release specialiser leaves a function whose call a write just copied for the next pass" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *As built — one count writes every independent
    // candidate* (#576): `k` calls `g` once and `g` calls `Zed.h` once, so
    // both `g` and `h` are called from inside another candidate and are
    // taken first, in order of whole-program id — `g` before `h`, whose
    // module comes later. Writing `g` into `k` copies `g`'s body, `h`'s
    // call with it: `h` is now called twice (from the copy, and from
    // `g`'s declaration, which `prune` drops only after the pass), so the
    // count leaves it (`spec_inline_waits`) and the next pass writes it.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Zed.beni",
        \\pub h : Int → Int
        \\h x =
        \\    c = x * 5
        \\    case c of
        \\        0 →
        \\            3
        \\
        \\        _ →
        \\            c + x
        \\
    );
    try w.write("Lib.beni",
        \\import Zed
        \\
        \\
        \\pub k : Int → Int
        \\k x =
        \\    a = g x
        \\    case a of
        \\        0 →
        \\            1
        \\
        \\        _ →
        \\            a * 2
        \\
        \\
        \\pub g : Int → Int
        \\g x =
        \\    b = Zed.h x
        \\    case b of
        \\        0 →
        \\            2
        \\
        \\        _ →
        \\            b * 3
        \\
    );
    try w.write("Main.beni",
        \\import Lib
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines (List.map [ 1, 2, 3 ] λn → String.fromInt (twice n))
        \\
        \\
        \\twice : Int → Int
        \\twice n =
        \\    a = Lib.k n
        \\    a * 2
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const c = try inlineCounters(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u64, 1), c.spec_inline_waits);
    // Since #781 the first pass runs before the first solve, so `h`'s
    // pass is the one pass after it.
    try testing.expectEqual(@as(u64, 1), c.spec_passes);
    // `g`, `k`, `twice` and, a pass later, `h`: every one of them; and since
    // slice 6 (#676) core `List`'s length setter, written into the loop
    // that calls it (647 → 631 bytes). Since 2026-10-23 (#877) the `node`
    // platform's `printLines` is beni over `Js`, and the two single-call
    // functions it reaches — `String.join` and the list reader it calls —
    // are written into it: 5 → 7. Since the trie went (2026-12-23, #2569),
    // `List.base` is one more, written into `List.map`: 7 → 8.
    try testing.expectEqual(@as(u64, 8), c.spec_inlined);
}

test "the release specialiser does not ask a declined call again while neither module changed" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *As built — one count writes every independent
    // candidate* (#576): `R.r` is called once, in an expression, and its
    // body is statements, so `inlineAt` declines it; `Lib.f`, written into
    // `Main` in the same count, makes the pass count the program again.
    // Neither `R` nor anything else `r`'s refusal read changed, so the
    // second count does not ask it again.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("R.beni",
        \\pub r : Int → Int
        \\r x =
        \\    y = x * 3
        \\    case y of
        \\        0 →
        \\            1
        \\
        \\        _ →
        \\            y * y
        \\
        \\
        \\pub useR : Int → Int
        \\useR x =
        \\    1 + r x
        \\
    );
    try w.write("Lib.beni",
        \\pub f : Int → Int
        \\f x =
        \\    y = x * 5
        \\    case y of
        \\        0 →
        \\            3
        \\
        \\        _ →
        \\            y + x
        \\
    );
    try w.write("Main.beni",
        \\import Lib
        \\import Node exposing (Program)
        \\import R
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.printLines (List.map [ 1, 2, 3 ] λn → String.fromInt (total n))
        \\
        \\
        \\total : Int → Int
        \\total n =
        \\    a = Lib.f n
        \\    b = R.useR n
        \\    c = R.useR (n + 1)
        \\    a + b + c
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const c = try inlineCounters(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expect(c.spec_inlined >= 1);
    try testing.expect(c.spec_inline_scans >= 2);
    try testing.expect(c.spec_inline_refusals_kept >= 1);
}

test "the release specialiser folds a run of bindings before a return in one structural pass" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *Slice 9*, *As built — a fold steps back* (#589):
    // `step`'s five bindings are each read once, in order, by the record it
    // returns. Folding the last into the `return` makes the one before it
    // a binding before a `return` that reads it once and first, and the
    // fold takes it in the same walk of the list. Before, the walk went on
    // forward, so each structural pass took one binding, with an analysis
    // after each, and `max_passes` stopped the third with two left
    // (`spec_passes` 3, `spec_passes_capped` 1, `spec_solves` 4).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\type alias Box =
        \\    a : Int
        \\    b : Int
        \\    c : Int
        \\    d : Int
        \\    e : Int
        \\
        \\
        \\bump : Int → Int
        \\bump n = n * 3 + 1
        \\
        \\
        \\step : Box → Box
        \\step box =
        \\    va = bump box.a
        \\    vb = bump box.b
        \\    vc = bump box.c
        \\    vd = bump box.d
        \\    ve = bump box.e
        \\    { a = va, b = vb, c = vc, d = vd, e = ve }
        \\
        \\
        \\main : Program
        \\main =
        \\    s = step (step { a = 1, b = 2, c = 3, d = 4, e = 5 })
        \\    Node.printLines [ String.fromInt s.a, String.fromInt s.e ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const c = try inlineCounters(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Since #781 the structural passes run before the first solve, and
    // take all five there: the pass after the solve finds nothing.
    try testing.expectEqual(@as(u64, 0), c.spec_passes);
    try testing.expectEqual(@as(u64, 0), c.spec_passes_capped);
    try testing.expectEqual(@as(u64, 1), c.spec_solves);
}

test "the release specialiser still folds in a second pass what the first pass's scalar replacement made" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §9, *As built — a fold steps back* (#589): stepping
    // back takes only what the walk could already see. `use`'s record is
    // read only by its fields, so the first pass's scalar replacement,
    // which runs after constructor folding, makes it one binding per field
    // — and the second pass folds `p.y`'s binding into the `return` that
    // reads it first. The third finds nothing: no cap.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\type alias Pt =
        \\    x : Int
        \\    y : Int
        \\
        \\
        \\pair : Int → Pt
        \\pair n = { x = n + 1, y = n * 2 }
        \\
        \\
        \\use : Int → Int
        \\use n =
        \\    p = pair n
        \\    p.y * p.x
        \\
        \\
        \\main : Program
        \\main = Node.printLines [ String.fromInt (use 1), String.fromInt (use 5) ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const c = try inlineCounters(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Since #781 the first pass runs before the first solve: the fold is
    // the one pass after it.
    try testing.expectEqual(@as(u64, 1), c.spec_passes);
    try testing.expectEqual(@as(u64, 0), c.spec_passes_capped);
    try testing.expectEqual(@as(u64, 2), c.spec_solves);
    const js = try w.read("out/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, js, "return a*2*b") != null);
}

/// Slice 5's counters and the structural loop's, from a `--release`
/// build of the project in `w`.
const InlineCounters = struct {
    spec_passes: u64 = 0,
    spec_passes_capped: u64 = 0,
    spec_solves: u64 = 0,
    spec_inline_capped: u64 = 0,
    spec_inline_scans: u64 = 0,
    spec_inlined: u64 = 0,
    spec_inline_waits: u64 = 0,
    spec_inline_refusals_kept: u64 = 0,
};

fn inlineCounters(w: *World) !InlineCounters {
    const r = try w.runWith(&.{ "build", "--platform=node", "--out=out", "--no-cache", "--release", "--self-profile=trace.json", "." }, .{ .raw_diagnostics = true });
    try expectBuilt(r);
    const Event = struct {
        ph: []const u8,
        args: struct {
            spec_passes: ?u64 = null,
            spec_passes_capped: ?u64 = null,
            spec_solves: ?u64 = null,
            spec_inline_capped: ?u64 = null,
            spec_inline_scans: ?u64 = null,
            spec_inlined: ?u64 = null,
            spec_inline_waits: ?u64 = null,
            spec_inline_refusals_kept: ?u64 = null,
        } = .{},
    };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read("trace.json"), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var counters: InlineCounters = .{};
    var seen: u32 = 0;
    for (parsed.value.traceEvents) |e| {
        if (!std.mem.eql(u8, e.ph, "C")) continue;
        inline for (@typeInfo(InlineCounters).@"struct".field_names) |name| {
            if (@field(e.args, name)) |v| {
                @field(counters, name) = v;
                seen += 1;
            }
        }
    }
    if (seen != @typeInfo(InlineCounters).@"struct".field_names.len) return error.NoCounter;
    return counters;
}

/// A platform whose manifest declares `"exports": "program"` (boundary.md
/// §5.2, amended 2026-10-20; §9.12 (c)): its `run` returns what the entry
/// file exports, and prints each call so the program's output pins the
/// order.
fn writeExportingPlatform(w: *World) !void {
    try w.write("xplat/beni.json",
        \\{ "platform": true, "name": "exporting", "program": "Prog.Program", "runtime": "run.js", "exports": "program" }
    );
    try w.write("xplat/Prog.beni",
        \\pub foreign type Program
        \\
        \\
        \\pub foreign pure say : String → Program
        \\
    );
    try w.write("xplat/Prog.js",
        \\export const say = (line) => ({ text: line });
        \\
    );
    try w.write("xplat/run.js",
        \\import process from "node:process";
        \\
        \\export const run = (program) => {
        \\  process.stdout.write(`run: ${program.text}\n`);
        \\  return {
        \\    default: { text: program.text },
        \\    exports: (name) => {
        \\      process.stdout.write(`export ${name}\n`);
        \\      return { name };
        \\    },
        \\  };
        \\};
        \\
    );
}

test "a platform that declares exports gets an entry file that exports what run returns, in both builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §9.12 (c): the entry holds `run(main)`'s result as
    // `$beniProgram`, exports its `default`, and exports each name the
    // app's beni.json lists as `export { $beniExport<N> as Name }`, in the
    // list's order. Both builds export the same names, and a Node import of
    // either sees `Arena`, `Lobby` and `default`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeExportingPlatform(&w);
    try w.write("beni.json",
        \\{ "name": "arena", "exports": ["Arena", "Lobby", "$beniProgram"] }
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
    // `$beniProgram` is the entry's own binding: an export name is a
    // namespace of its own, so the listed name is legal and loads.
    try w.write("check.mjs",
        \\import * as dev from "./out/_main.mjs";
        \\import * as rel from "./rel/_main.mjs";
        \\process.stdout.write(`${Object.keys(dev).sort().join(",")} ${dev.default.text} ${dev.Arena.name}\n`);
        \\process.stdout.write(`${Object.keys(rel).sort().join(",")} ${rel.default.text} ${rel.Lobby.name} ${rel.$beniProgram.name}\n`);
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const dev = try w.runWith(&.{ "build", "--platform=xplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(dev);
    const rel = try w.runWith(&.{ "build", "--platform=xplat", "--release", "--out=rel", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(rel);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(
        \\// Generated by `beni build` (docs/design/boundary.md §5.2): the entry file
        \\// the platform's output shape asks for.
        \\import { run as $run } from "./_platform/run.foreign.mjs";
        \\import { Main$main as $main } from "./Main.mjs";
        \\
        \\const $beniProgram = $run($main);
        \\export default $beniProgram.default;
        \\const $beniExport0 = $beniProgram.exports("Arena");
        \\export { $beniExport0 as Arena };
        \\const $beniExport1 = $beniProgram.exports("Lobby");
        \\export { $beniExport1 as Lobby };
        \\const $beniExport2 = $beniProgram.exports("$beniProgram");
        \\export { $beniExport2 as $beniProgram };
        \\
    , try w.read("out/_main.mjs"));
    // The hoisted release file ends in the same exports, compact.
    const hoisted = try w.read("rel/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, hoisted, "export default $beniProgram.default;") != null);
    try testing.expect(std.mem.indexOf(u8, hoisted, "export{$beniExport0 as Arena};") != null);
    try testing.expect(std.mem.indexOf(u8, hoisted, "export{$beniExport1 as Lobby};") != null);
    try testing.expect(std.mem.indexOf(u8, hoisted, "export{$beniExport2 as $beniProgram};") != null);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "run: hello\nexport Arena\nexport Lobby\nexport $beniProgram\n" });
    try w.expectProgram("rel/_main.mjs", .{ .stdout = "run: hello\nexport Arena\nexport Lobby\nexport $beniProgram\n" });
    try w.expectProgram("check.mjs", .{
        .stdout = "run: hello\nexport Arena\nexport Lobby\nexport $beniProgram\nrun: hello\nexport Arena\nexport Lobby\nexport $beniProgram\n$beniProgram,Arena,Lobby,default hello Arena\n$beniProgram,Arena,Lobby,default hello Lobby $beniProgram\n",
    });
}

test "a chain whose runtime is a module may not declare exports: check and a release build refuse it as the development build does" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §9.12 (c): `unknown_exports_mode` is known from the chain
    // alone (a lowering plus a markup module), so `checkEntryExports` runs
    // it for `check` and for both builds before anything is written. The
    // corpus's `build/bad/` kind runs a development build only
    // (`build/bad/ExportsWithRuntimeModule`), so the other two paths are
    // pinned here: at `ef6b6bb46` both exited 0, and the release build
    // wrote `_main.mjs`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("page/beni.json",
        \\{ "platform": true, "name": "page", "platforms": ["browser"], "reexports": ["Browser", "Html"], "exports": "program" }
    );
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\type Msg
        \\    = Inc
        \\
        \\
        \\view : Int → Html Msg
        \\view count = <p id="count">{String.fromInt count}</p>
        \\
        \\
        \\main : Browser.Program
        \\main = Browser.program { init = λ⊤ → 0, update = λInc count → count + 1, view = view }
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const checked = try w.run(&.{ "check", "--platform=page", "Main.beni" });
    const rel = try w.run(&.{ "build", "--platform=page", "--release", "--out=rel", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for ([_]world.Result{ checked, rel }) |r| {
        try testing.expectEqual(@as(u8, 1), r.exit_code);
        try testing.expectEqual(@as(usize, 1), r.diagnostics.len);
        try testing.expectEqual(diagnostic.Code.unknown_exports_mode, r.diagnostics[0].code);
        try testing.expectEqualStrings("page/beni.json", r.diagnostics[0].span.file);
    }
    try testing.expect(!w.exists("rel"));
}

test "a platform that declares exports and a project that lists none exports only default" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeExportingPlatform(&w);
    try w.write("Main.beni",
        \\import Prog exposing (Program)
        \\
        \\
        \\main : Program
        \\main =
        \\    Prog.say "alone"
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.runWith(&.{ "build", "--platform=xplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(built);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    const entry = try w.read("out/_main.mjs");
    try testing.expect(std.mem.endsWith(u8, entry, "const $beniProgram = $run($main);\nexport default $beniProgram.default;\n"));
    try w.expectProgram("out/_main.mjs", .{ .stdout = "run: alone\n" });
}

test "a project that lists exports for a platform without the key gets a warning and a build" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §5.2 (amended 2026-10-20): a list that does nothing is
    // almost always a mistake, so it is `exports_ignored`, a warning
    // (CLAUDE.md rule 7). The build goes on and exits 0.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeUserPlatform(&w);
    try w.write("beni.json",
        \\{ "name": "arena", "exports": ["Arena"] }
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
    const built = try w.run(&.{ "build", "--platform=myplat", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expectEqual(@as(usize, 1), built.diagnostics.len);
    try testing.expectEqual(diagnostic.Code.exports_ignored, built.diagnostics[0].code);
    try testing.expectEqual(diagnostic.Severity.warning, built.diagnostics[0].severity);
    try testing.expectEqualStrings("beni.json", built.diagnostics[0].span.file);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "hello!\n" });
}

test "a project's exports list that is a string is the manifest's exit-2 failure" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // frontend.md §10.1: a key of the wrong JSON type is an exit-2 line
    // before any source is read, as every other app-manifest fault is.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeExportingPlatform(&w);
    try w.write("beni.json",
        \\{ "name": "arena", "exports": "Arena" }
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
    const built = try w.runWith(&.{ "build", "--platform=xplat", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), built.exit_code);
    try testing.expectEqualStrings("beni: beni.json's \"exports\" must be a list of names, not a string\n", built.stderr);
    try testing.expect(!w.exists("out"));
}

test "the hidden --test-hooks flag: an if on Js.testHooks keeps the hooks' arm with the flag and drops it without, in both builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // backend.md §4, *`Js.testHooks` is the build's test hooks*: the flag
    // the corpus passes to every `workers/` build (boundary.md §9.12 (k)).
    // A test platform's module reads it; the arm the build does not take is
    // not written, so its text is absent from the output.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("hooked/beni.json",
        \\{ "platform": true, "name": "hooked", "platforms": ["node"], "reexports": ["Node"] }
    );
    try w.write("hooked/Hooks.beni",
        \\import Js
        \\
        \\
        \\--| What the build holds of the test hooks.
        \\pub probe : ⊤ → String
        \\probe ⊤ = if Js.testHooks ⊤ then "the hooks are compiled in" else "no hooks in this build"
        \\
    );
    try w.write("Main.beni",
        \\import Hooks
        \\import Node exposing (Program)
        \\
        \\
        \\main : Program
        \\main = Node.print (Hooks.probe ⊤)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.run(&.{ "build", "--platform=hooked", "--out=plain", "Main.beni" });
    const hooked = try w.run(&.{ "build", "--platform=hooked", "--test-hooks", "--out=hooked", "Main.beni" });
    const release = try w.run(&.{ "build", "--platform=hooked", "--test-hooks", "--release", "--out=rel", "Main.beni" });
    const plain_release = try w.run(&.{ "build", "--platform=hooked", "--release", "--out=plain-rel", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for ([_]world.Result{ plain, hooked, release, plain_release }) |r| try testing.expectEqual(@as(u8, 0), r.exit_code);
    try w.expectProgram("plain/_main.mjs", .{ .stdout = "no hooks in this build\n" });
    try w.expectProgram("hooked/_main.mjs", .{ .stdout = "the hooks are compiled in\n" });
    try w.expectProgram("rel/_main.mjs", .{ .stdout = "the hooks are compiled in\n" });
    try w.expectProgram("plain-rel/_main.mjs", .{ .stdout = "no hooks in this build\n" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The dropped arm's text is in no file of the build that dropped it.
    const plain_module = try w.read("plain/_platform/Hooks.mjs");
    try testing.expect(std.mem.indexOf(u8, plain_module, "the hooks are compiled in") == null);
    try testing.expect(std.mem.indexOf(u8, plain_module, "no hooks in this build") != null);
    const hooked_module = try w.read("hooked/_platform/Hooks.mjs");
    try testing.expect(std.mem.indexOf(u8, hooked_module, "no hooks in this build") == null);
    const hoisted = try w.read("rel/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, hoisted, "no hooks in this build") == null);
    const plain_hoisted = try w.read("plain-rel/_main.mjs");
    try testing.expect(std.mem.indexOf(u8, plain_hoisted, "the hooks are compiled in") == null);
}

test "a Worker built without --test-hooks holds no hook text, in both builds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // boundary.md §9.12 (k): the Worker's test hooks — `/__beni/mark/<n>`
    // and `/__beni/schedulers` — are in a `--test-hooks` build only; the
    // test on `Js.testHooks` is nested, not joined with `&&`, so the hook
    // code is dropped from a build without the flag (backend.md §4).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Worker exposing (Context, Request, Response)
        \\
        \\
        \\main : Worker.Program
        \\main = Worker.program { fetch = route, objects = [] }
        \\
        \\
        \\route : Context, Request → Response
        \\route _ request = Worker.text 200 (Worker.path request)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.run(&.{ "build", "--platform=cloudflare", "--out=plain", "Main.beni" });
    const hooked = try w.run(&.{ "build", "--platform=cloudflare", "--test-hooks", "--out=hooked", "Main.beni" });
    const release = try w.run(&.{ "build", "--platform=cloudflare", "--release", "--out=rel", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    for ([_]world.Result{ plain, hooked, release }) |r| try testing.expectEqual(@as(u8, 0), r.exit_code);
    const plain_worker = try w.read("plain/_platform/Worker.mjs");
    try testing.expect(std.mem.indexOf(u8, plain_worker, "beni:mark") == null);
    try testing.expect(std.mem.indexOf(u8, plain_worker, "/__beni/") == null);
    const plain_task = try w.read("plain/_core/Task.mjs");
    try testing.expect(std.mem.indexOf(u8, plain_task, "schedulersListed") == null);
    const hooked_worker = try w.read("hooked/_platform/Worker.mjs");
    try testing.expect(std.mem.indexOf(u8, hooked_worker, "beni:mark") != null);
    const hoisted = try w.read("rel/_worker.mjs");
    try testing.expect(std.mem.indexOf(u8, hoisted, "beni:mark") == null);
    try testing.expect(std.mem.indexOf(u8, hoisted, "/__beni/") == null);
}
test "Tea keyed tables do not reach core Dict" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Cmd
        \\import Html
        \\import Sub
        \\import Tea
        \\
        \\main : Tea.Program
        \\main = Tea.element
        \\    { init = λ⊤ → ( 0, Cmd.keyed "job" Cmd.Restart (λsend → send 1) )
        \\    , update = λmsg _ → ( msg, Cmd.cancelAll )
        \\    , view = λn → <p>{n}</p>
        \\    , subscriptions = λ_ → Sub.listen "subscription" (λsend → send 2) identity
        \\    }
    );
    const r = try w.runWith(&.{ "build", "--platform=browser-tea", "Main.beni" }, .{ .raw_diagnostics = true });
    try expectBuilt(r);
    try testing.expect(!w.exists("out/_core/Dict.mjs"));
}

// ---- Root closures and the caches (`browser-inline.md` §8.4, amended
// 2026-10-22, *Incremental lowering and the emit cache*) --------------------

const roots_w1_base =
    \\import Html exposing (Html)
    \\
    \\
    \\pub type alias Model =
    \\    cups : Int
    \\    label : String
    \\
    \\
    \\pub init : ⊤ → Model
    \\init ⊤ = { cups = -1, label = "cups" }
    \\
    \\
    \\pub type Msg
    \\    = MakeFour
    \\
    \\
    \\pub update : Msg, Model → Model
    \\update msg model =
    \\    case msg of
    \\        MakeFour →
    \\            { model | cups = 4 }
    \\
    \\
    \\pub view : Model → Html Msg
    \\view model =
    \\    <section data-role="w1">
    \\        <button data-role="four" onClick={MakeFour}>Make it 4</button>
    \\        <p>{model.cups}</p>
    \\    </section>
    \\
;

const roots_w2_base =
    \\import Html exposing (Html)
    \\import W1
    \\
    \\
    \\pub type alias Model =
    \\    venue : String
    \\
    \\
    \\pub init : ⊤ → Model
    \\init ⊤ = { venue = "" }
    \\
    \\
    \\pub type Msg
    \\    = Write String
    \\
    \\
    \\pub update : Msg, Model → Model
    \\update msg model =
    \\    case msg of
    \\        Write typed →
    \\            { model | venue = typed }
    \\
    \\
    \\pub view : Model, W1.Model → Html Msg
    \\view model first =
    \\    <section data-role="w2">
    \\        <input data-role="venue" value={model.venue} onInput={Write} />
    \\        <output>{first.cups}</output>
    \\    </section>
    \\
;

const roots_main_base =
    \\import Browser
    \\import Html exposing (Html)
    \\import Tea
    \\import W1
    \\import W2
    \\
    \\
    \\main : Tea.Program
    \\main =
    \\    Browser.mountAt
    \\        (Tea.sandbox { init = λ⊤ → { w1 = W1.init ⊤, w2 = W2.init ⊤ }, update = update, view = view })
    \\        "root"
    \\
    \\
    \\type alias Model =
    \\    w1 : W1.Model
    \\    w2 : W2.Model
    \\
    \\
    \\type Msg
    \\    = W1Msg W1.Msg
    \\    | W2Msg W2.Msg
    \\
    \\
    \\update : Msg, Model → Model
    \\update msg model =
    \\    case msg of
    \\        W1Msg sub →
    \\            { model | w1 = W1.update sub model.w1 }
    \\
    \\        W2Msg sub →
    \\            { model | w2 = W2.update sub model.w2 }
    \\
    \\
    \\view : Model → Html Msg
    \\view model =
    \\    <div data-role="app">
    \\        {Html.map (W1.view model.w1) W1Msg}
    \\        {Html.map (W2.view model.w2 model.w1) W2Msg}
    \\    </div>
    \\
;

test "root closures: warm, cold and cache-less builds agree after each owner, reader and program edit, at every --jobs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `browser-inline.md` §8.4, amended 2026-10-22: a root's factory is
    // written by its own module from the program's root plan, and the plan
    // moves with edits the interface does not see — the writer's markup and
    // buckets, a reader's read path, the program's forwarding arm, and
    // whether a slice keeps its object. Each stage below changes one of them
    // and keeps every interface: a build that reuses the cache of the stage
    // before must write what a cold build and a build with no cache write,
    // at one job and at eight, in development and release.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    const Stage = struct { w1: []const u8, w2: []const u8, main: []const u8 };
    // The writer's markup and its buckets: a second hole, of `label`.
    const w1_html = try std.mem.replaceOwned(u8, arena, roots_w1_base, "<p>{model.cups}</p>", "<p>{model.cups}</p>\n        <small>{model.label}</small>");
    // A reader's read path: `W2` reads `first.label`, not `first.cups`.
    const w2_path = try std.mem.replaceOwned(u8, arena, roots_w2_base, "{first.cups}", "{first.label}");
    // The program's forwarding arm: no longer a pure forward, so the key's
    // handler leaves `W1`'s root for the program.
    const main_arm = try std.mem.replaceOwned(u8, arena, roots_main_base, "{ model | w1 = W1.update sub model.w1 }", "{ model | w1 = W1.update sub model.w1, w2 = model.w2 }");
    // Whether the slice keeps its object: the arm rebuilds `W1`'s record.
    const w1_fresh = try std.mem.replaceOwned(u8, arena, w1_html, "{ model | cups = 4 }", "{ cups = 4, label = model.label }");
    const stages = [_]Stage{
        .{ .w1 = roots_w1_base, .w2 = roots_w2_base, .main = roots_main_base },
        .{ .w1 = w1_html, .w2 = roots_w2_base, .main = roots_main_base },
        .{ .w1 = w1_html, .w2 = w2_path, .main = roots_main_base },
        .{ .w1 = w1_html, .w2 = w2_path, .main = main_arm },
        .{ .w1 = w1_fresh, .w2 = w2_path, .main = main_arm },
    };

    for (stages, 0..) |stage, si| {
        try w.write("W1.beni", stage.w1);
        try w.write("W2.beni", stage.w2);
        try w.write("Main.beni", stage.main);
        for ([_][]const u8{ "dev", "rel" }) |mode| for ([_][]const u8{ "1", "8" }) |jobs| {
            const release = std.mem.eql(u8, mode, "rel");
            const jobs_arg = try std.fmt.allocPrint(arena, "--jobs={s}", .{jobs});
            // ┌─────────────────────────────────────────┐
            // │ EXECUTE                                 │
            // └─────────────────────────────────────────┘
            var outs: [3][]const u8 = undefined;
            for ([_][]const u8{ "warm", "cold", "none" }, &outs) |kind, *out| {
                out.* = try std.fmt.allocPrint(arena, "{s}-{d}-{s}-{s}", .{ kind, si, mode, jobs });
                var args: std.ArrayList([]const u8) = .empty;
                try args.appendSlice(arena, &.{ "build", "--platform=browser-inline", jobs_arg, try std.fmt.allocPrint(arena, "--out={s}", .{out.*}) });
                if (release) try args.append(arena, "--release");
                if (std.mem.eql(u8, kind, "warm")) {
                    // One cache directory per mode and job count, kept across
                    // the stages.
                    try args.append(arena, try std.fmt.allocPrint(arena, "--cache-dir=cache-warm-{s}-{s}", .{ mode, jobs }));
                } else if (std.mem.eql(u8, kind, "cold")) {
                    try args.append(arena, try std.fmt.allocPrint(arena, "--cache-dir=cache-cold-{d}-{s}-{s}", .{ si, mode, jobs }));
                } else try args.append(arena, "--no-cache");
                try args.appendSlice(arena, &.{ "Main.beni", "W1.beni", "W2.beni" });
                try expectBuilt(try w.runWith(args.items, .{ .raw_diagnostics = true }));
            }
            // ┌─────────────────────────────────────────┐
            // │ VERIFY OUTPUT                           │
            // └─────────────────────────────────────────┘
            try expectSameTree(&w, outs[0], outs[1]);
            try expectSameTree(&w, outs[0], outs[2]);
        };
        // ┌─────────────────────────────────────────┐
        // │ VERIFY SIDE EFFECTS                     │
        // └─────────────────────────────────────────┘
        // One job and eight write the same tree.
        try expectSameTree(&w, try std.fmt.allocPrint(arena, "none-{d}-dev-1", .{si}), try std.fmt.allocPrint(arena, "none-{d}-dev-8", .{si}));
        try expectSameTree(&w, try std.fmt.allocPrint(arena, "none-{d}-rel-1", .{si}), try std.fmt.allocPrint(arena, "none-{d}-rel-8", .{si}));
    }
    // The stages moved the output: the first stage's handler is `W1`'s own,
    // the fourth's the program's, and the last one's root reads its slice
    // through the model.
    const first = try w.read("none-0-dev-1/W1.mjs");
    try testing.expect(std.mem.indexOf(u8, first, "W1$update$$arm$0($model$") != null);
    const fourth = try w.read("none-3-dev-1/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, fourth, "W1$update$$arm$0(") != null);
}

test "the list sanitiser runs only where ownership is enforced, and writes its runtime only there" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `ownership-v2.md` §7.3: the sanitiser judges the writes the checker
    // accepted. A build that does not enforce accepts nothing, so the flag
    // there would pass every program and check none: it is refused. Where
    // the build enforces, the program prints what the plain build prints.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import List
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    Node.print (String.fromInt (List.length (List.push [ 1, 2 ] 3)))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const raw: world.RunOptions = .{ .raw_diagnostics = true };
    const refused = try w.runWith(&.{ "build", "--platform=browser", "--sanitize-lists", "--out=refused", "Main.beni" }, raw);
    const plain = try w.run(&.{ "build", "--platform=node", "--records-in-place", "--out=plain", "Main.beni" });
    const sanitised = try w.run(&.{ "build", "--platform=node", "--records-in-place", "--sanitize-lists", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), refused.exit_code);
    try testing.expectEqualStrings("beni: --sanitize-lists needs a build that enforces ownership, which a chain on browser's dom lowering does only with --records-in-place\n", refused.stderr);
    try testing.expectEqual(@as(u8, 0), plain.exit_code);
    try testing.expectEqual(@as(u8, 0), sanitised.exit_code);
    try w.expectProgram("out/_main.mjs", .{ .stdout = "3\n" });
    // ┌─────────────────────────────────────────┐
    // │ VERIFY FILES                            │
    // └─────────────────────────────────────────┘
    try testing.expect(std.mem.indexOf(u8, try w.read("out/Main.mjs"), "_core/_sanitize.mjs") != null);
    try testing.expect(std.mem.indexOf(u8, try w.read("plain/Main.mjs"), "_sanitize") == null);
    _ = try w.read("out/_core/_sanitize.mjs");
    for (try w.listFiles("plain")) |rel| try testing.expect(std.mem.indexOf(u8, rel, "_sanitize") == null);
}

test "a build edits an accepted write's own array" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Each list write the checker accepted edits its base's array, as
    // `backend.md` §4 (*Every platform edits in place*, amended 2026-12-23,
    // item 3) lowers it. A test platform keeps the list behind the checker's
    // back (its words are trusted), so the write is accepted and the kept
    // list shows whether it was edited in place. The in-place oracle,
    // `--lists-in-place`, emulated this and is gone.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("platform/beni.json",
        \\{ "platform": true, "name": "keeper", "platforms": ["node"], "reexports": ["Node"] }
        \\
    );
    try w.write("platform/Keeper.js",
        \\let kept = [];
        \\export const keep = (xs) => {
        \\  kept = xs;
        \\  return 0;
        \\};
        \\export const last = (_) => kept[kept.length - 1];
        \\export const first = (_) => kept[0];
        \\
    );
    try w.write("platform/Keeper.beni",
        \\--| Keeps the list it is lent, a holder the checker cannot see.
        \\pub foreign pure keep : borrowed List Int → fresh Int
        \\
        \\
        \\--| The last element of the list `keep` kept.
        \\pub foreign pure last : borrowed Int → fresh Int
        \\
        \\
        \\--| The first element of the list `keep` kept.
        \\pub foreign pure first : borrowed Int → fresh Int
        \\
    );
    try w.write("Main.beni",
        \\import Keeper
        \\import List
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main =
        \\    xs = List.range 1 3
        \\    k = Keeper.keep xs
        \\    ys = List.update (List.push xs 4) 0 λx → x + 10
        \\    zs = [ 0, …ys, 5 ]
        \\    Node.print (String.fromInt (Keeper.last k) ++ " " ++ String.fromInt (Keeper.first k) ++ " " ++ String.fromInt (List.length zs))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const plain = try w.run(&.{ "build", "--platform=platform", "--out=plain", "Main.beni" });
    const records = try w.run(&.{ "build", "--platform=platform", "--records-in-place", "--out=out", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), plain.exit_code);
    try testing.expectEqual(@as(u8, 0), records.exit_code);
    // `push`, `update` and the construction's `5` each edit `xs`'s array.
    // The item in front, `0`, is `List.cons`'s, which copies: the array
    // `xs` holds does not take it.
    try w.expectProgram("plain/_main.mjs", .{ .stdout = "5 11 6\n" });
    try w.expectProgram("out/_main.mjs", .{ .stdout = "5 11 6\n" });
    // ┌─────────────────────────────────────────┐
    // │ VERIFY FILES                            │
    // └─────────────────────────────────────────┘
    for (try w.listFiles("plain")) |rel| try testing.expect(std.mem.indexOf(u8, rel, "_sanitize") == null);
}

test "no build carries the trie, and the code the compiler writes calls no list writer" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `backend.md` §4, *Every platform edits in place*, amended 2026-12-23:
    // the trie is gone from every runtime (item 3), and code the compiler
    // writes — a derived `==` and `compare`, a derived codec, a schema's
    // parse and print, `Debug.toString` — builds what it answers in fresh
    // storage and never calls a public writer on a value the program holds
    // (*No writer call is unjudged*, *Code the compiler writes*). The
    // program calls no writer itself, so a writer named in its module is
    // one the compiler wrote.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Json
        \\import List
        \\import Node exposing (Program)
        \\import Schema
        \\
        \\
        \\type alias Box =
        \\    xs : List Int
        \\    rows : List { n : Int, tags : List Int }
        \\
        \\
        \\type Tree
        \\    = Leaf
        \\    | Node (List Tree) (List Int)
        \\
        \\
        \\schema Pair =
        \\    left : List Int
        \\    right : List (List Int)
        \\
        \\
        \\box : Box
        \\box = { xs = [ 1, 2 ], rows = [ { n = 1, tags = [ 5 ] } ] }
        \\
        \\
        \\text : String
        \\text = "{\"xs\":[1,2],\"rows\":[{\"n\":1,\"tags\":[5]}]}"
        \\
        \\
        \\main : Program
        \\main =
        \\    t = Node [ Leaf, Node [] [ 1 ] ] [ 2, 3 ]
        \\    decoded : Result (List Schema.Issue) Box
        \\    decoded = Json.decode text
        \\    pair = Schema.parse (Pair.schema ⊤) "{\"left\":[7],\"right\":[[8]]}"
        \\    Node.printLines
        \\        [ Debug.toString (Result.map decoded λb → b == box)
        \\        , Debug.toString (t < Node [] [ 9 ])
        \\        , Debug.toString (t == Node [] [])
        \\        , Debug.toString (Result.map pair λp → Schema.print (Pair.schema ⊤) p)
        \\        , Debug.toString box
        \\        ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const dev = try w.run(&.{ "build", "--platform=node", "--out=dev", "Main.beni" });
    const release = try w.run(&.{ "build", "--platform=node", "--release", "--allow-debug", "--out=rel", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), dev.exit_code);
    try testing.expectEqual(@as(u8, 0), release.exit_code);
    // ┌─────────────────────────────────────────┐
    // │ VERIFY FILES                            │
    // └─────────────────────────────────────────┘
    const main_js = try w.read("dev/Main.mjs");
    for ([_][]const u8{ "set", "update", "swap", "push", "pop", "insertAt", "removeAt", "append", "focus" }) |writer| {
        const name = try std.fmt.allocPrint(testing.allocator, "List${s}", .{writer});
        defer testing.allocator.free(name);
        if (std.mem.indexOf(u8, main_js, name)) |at| {
            std.debug.print("dev/Main.mjs calls {s}: {s}\n", .{ name, main_js[at -| 80..@min(main_js.len, at + 80)] });
            return error.CompilerWrittenWrite;
        }
    }
    // The trie's header and tree fields (`hc`, `tc`), read or made, in
    // every module the two builds write.
    for ([_][]const u8{ "dev", "rel" }) |out| for (try w.listFiles(out)) |rel| {
        if (!std.mem.endsWith(u8, rel, ".mjs")) continue;
        const path = try std.fs.path.join(testing.allocator, &.{ out, rel });
        defer testing.allocator.free(path);
        const bytes = try w.read(path);
        for ([_][]const u8{ ".hc", "hc:", ".tc", "tc:", "\"hc\"", "\"tc\"" }) |field| if (std.mem.indexOf(u8, bytes, field)) |at| {
            std.debug.print("{s} reads the trie's {s}: {s}\n", .{ path, field, bytes[at -| 80..@min(bytes.len, at + 80)] });
            return error.TrieShipped;
        };
    };
}

// §2.9's tower families counted at the default allowance (§4.1, Appendix B
// *Counted recursive families*). Each size runs twice (the warm and the cold
// walk), so the sizes are what a test budget of 1 s holds: 10 / 40 / 160
// levels (#1426). Their records per n·log₂(n + 2) fall with n in every
// family. `Rose [ r, r ]` is counted below, but not in n log n (#1420).

test "the list sanitiser on a chain that copies records needs --records-in-place" {
    // The sanitiser writes the record updates the checker accepted in place,
    // and `bump`'s is accepted, relying on its callers. `bump a` is
    // refused, since `a` is read again, but a record's refusal stops no
    // build on `node`, which copies records (`backend.md` §4, amended
    // 2026-12-23). So the sanitiser ran `bump` in place and printed 2. Now
    // the build is refused, and with `--records-in-place` the checker
    // refuses `bump a`.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\type alias R =
        \\    n : Int
        \\
        \\
        \\bump : R → R
        \\bump r = { r | n = r.n + 1 }
        \\
        \\
        \\main : Program
        \\main =
        \\    a = { n = 1 }
        \\    b = bump a
        \\    Node.print (String.fromInt (a.n + b.n * 0))
        \\
    );
    const raw: world.RunOptions = .{ .raw_diagnostics = true };
    for ([_][]const u8{"--sanitize-lists"}) |flag| {
        const refused = try w.runWith(&.{ "build", "--platform=node", flag, "--out=out", "Main.beni" }, raw);
        try testing.expectEqual(@as(u8, 2), refused.exit_code);
        const want = try std.fmt.allocPrint(testing.allocator, "beni: {s} writes records in place, so on a chain that copies records it needs --records-in-place\n", .{flag});
        defer testing.allocator.free(want);
        try testing.expectEqualStrings(want, refused.stderr);
        const checked = try w.runWith(&.{ "build", "--platform=node", "--records-in-place", flag, "--out=out", "Main.beni" }, .{});
        try testing.expectEqual(@as(u8, 1), checked.exit_code);
        try testing.expectEqual(@as(usize, 1), checked.diagnostics.len);
        try testing.expectEqual(diagnostic.Code.record_still_used, checked.diagnostics[0].code);
    }
    const plain = try w.run(&.{ "build", "--platform=node", "--out=plain", "Main.beni" });
    try testing.expectEqual(@as(u8, 0), plain.exit_code);
    try w.expectProgram("plain/_main.mjs", .{ .stdout = "1\n" });
}

test "a sanitised write of a function's answer says whether every caller was checked" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `push1` writes what its parameter answers: each caller hands the
    // answer, so the sanitiser's note names the callers, and in a program
    // every caller is checked.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Node exposing (Program)
        \\
        \\
        \\push1 : (⊤ → List Int) → List Int
        \\push1 f = List.push (f ⊤) 1
        \\
        \\
        \\main : Program
        \\main = Node.print (String.fromInt (List.length (push1 λ⊤ → [ 1 ])))
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--records-in-place", "--sanitize-lists", "--platform=node", "--out=o", "Main.beni" });
    const emitted = try w.read("o/Main.mjs");

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), built.exit_code);
    try testing.expect(std.mem.indexOf(u8, emitted, "every caller checked") != null);
    try testing.expect(std.mem.indexOf(u8, emitted, "whatever its callers") == null);
    try testing.expect(std.mem.indexOf(u8, emitted, "a caller may be unchecked") == null);
}

test "the record sanitiser traps a stale read that a false platform word lets through, and needs records written in place" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A negative control of `--sanitize-records`: the platform's words say
    // that `Keep.hold` only reads its record, and its JavaScript keeps it.
    // Platform words are trusted (`ownership-kernel.md` §7), so under
    // `--records-in-place` the update runs in place and the kept record is
    // stale. The sanitiser must trap at the read of it. On `node`, which
    // copies records, the flag alone would judge nothing: it is refused.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("platform/beni.json",
        \\{ "platform": true, "name": "falseword", "platforms": ["node"], "reexports": ["Node", "Io"] }
        \\
    );
    try w.write("platform/Keep.beni",
        \\pub foreign impure hold : borrowed { x : Int } → ⊤
        \\
        \\
        \\pub foreign impure back : ⊤ → { x : Int }
        \\
        \\
        \\pub foreign impure say : String → ⊤
        \\
    );
    try w.write("platform/Keep.js",
        \\let kept = null;
        \\export const hold = (r) => {
        \\  kept = r;
        \\};
        \\export const back = (u) => kept;
        \\export const say = (s) => {
        \\  console.log(s);
        \\};
        \\
    );
    try w.write("Main.beni",
        \\import Io
        \\import Keep
        \\import Node exposing (Program)
        \\import String
        \\
        \\
        \\main : Program
        \\main = Io.run λ⊤ →
        \\    r = { x = 1 }
        \\    Keep.hold r
        \\    s = { r | x = 9 }
        \\    Keep.say (String.fromInt s.x)
        \\    Keep.say (String.fromInt (Keep.back ⊤).x)
        \\    Node.done
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const raw: world.RunOptions = .{ .raw_diagnostics = true };
    const refused = try w.runWith(&.{ "build", "--platform=platform", "--sanitize-records", "--out=refused", "Main.beni" }, raw);
    const plain = try w.run(&.{ "build", "--platform=platform", "--out=plain", "Main.beni" });
    const sanitised = try w.run(&.{ "build", "--platform=platform", "--records-in-place", "--sanitize-records", "--out=sanitised", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 2), refused.exit_code);
    try testing.expectEqualStrings("beni: --sanitize-records judges records written in place, so on a chain that copies records it needs --records-in-place\n", refused.stderr);
    try testing.expectEqual(@as(u8, 0), plain.exit_code);
    try testing.expectEqual(@as(u8, 0), sanitised.exit_code);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("refused"));
    // The copying build does not see the lie; the sanitised one traps.
    try w.expectProgram("plain/_main.mjs", .{ .stdout = "9\n1\n" });
    try w.expectProgram("sanitised/_main.mjs", .{
        .stdout = "9\n",
        .exit_code = 1,
        .stderr = .{ .contains = "beni: a stale read of the record field `x`, which an update in Main changed in place" },
    });
}

test "the ownership checker treats core read with --core-root as core, not as user code" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A copy of core under `--core-root` is core as well: the report of a
    // program is the same with either.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.copyTreeInto("core", "mycore", "_");
    try w.write("Main.beni", "pub f : List Int → Bool × List Int\nf xs = ( xs == [ 1 ], List.push xs 2 )\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const embedded = try w.run(&.{ "dump", "--stage=ownership", "Main.beni" });
    const copied = try w.run(&.{ "dump", "--stage=ownership", "--core-root=mycore", "Main.beni" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(@as(u8, 0), embedded.exit_code);
    try testing.expectEqual(@as(u8, 0), copied.exit_code);
    try testing.expect(std.mem.indexOf(u8, embedded.stdout, "List.push xs: accepted param") != null);
    try testing.expectEqualStrings(embedded.stdout, copied.stdout);
}
