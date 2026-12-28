//! The module cache of a run that checks ownership, black-box
//! (`docs/design/ownership-kernel.md` §7.1; #2549).
//!
//! Before #2549 a run of the checker read and wrote no cache. Now a
//! module that the cache gives is not walked, and what its walk made is read
//! back from the entry's block. **One claim, in every scenario: a run with
//! the cache says what a run with `--no-cache` says**: the exit code, the
//! diagnostics and every byte of the emitted JavaScript. A stale verdict
//! here is an unsound write in place, so the scenarios are the edits that
//! change a verdict and no interface:
//!
//! - an import's body changes its contract and not its type, in both
//!   directions; an alias of an import changes its target and not its
//!   interface; an alias chain runs through a module that the importer does
//!   not import; and, the other way, a comment, a body that keeps its
//!   contract and a private type that nothing names judge no importer again
//!   (the cutoff, kernel §7.1 rule 1);
//! - a type error in another module hides a refusal, and is then corrected;
//! - one directory serves a run that enforces lists alone and one that
//!   enforces records too,
//!   `--library` and a program;
//! - a block is damaged;
//! - a module has a long chain of nested types (the block's size);
//! - a record is written in place with a read that is read first (the
//!   lowering channel and the hoisted reads of an installed module), and a
//!   read first at a call of another module's writer, in an importer
//!   checked again against the installed writer;
//! - a module that importers read is installed in a session with other
//!   symbols and other types than the one that stored it;
//! - a module whose contract answers one of its own declarations is installed
//!   in a session where it has another module index;
//! - a platform that chooses the checker in its manifest, with no ownership flag: the
//!   record writes that the lowering reads off the walk, and the corpus's own
//!   page for a write inside a callee under `--release`.
//!
//! The counters of `--self-profile` say whether the cache did anything: a
//! scenario that compared two cold runs would pass with no cache at all.

const std = @import("std");
const world = @import("world.zig");
const World = world.World;
const testing = std.testing;

// ---------------------------------------------------------------------------
// The project
// ---------------------------------------------------------------------------

const manifest =
    \\{ "name": "ownershipcache", "build": { "platform": "node", "paths": ["src"], "out": "out" } }
    \\
;

/// `grow` answers a new list: a write of its answer is no write of its argument.
const util_fresh =
    \\pub grow : List Int → List Int
    \\grow xs = List.copy xs
    \\
;

/// `grow` answers its argument: a write of its answer writes the argument.
/// The type is the same, and so is each other fact of the module's
/// interface: the two versions have one interface hash (`interfaceHash`),
/// so the cutoff key of an importer does not see the edit.
const util_same =
    \\pub grow : List Int → List Int
    \\grow xs = xs
    \\
;

/// Writes the answer of `Util.grow` and reads the argument after: accepted
/// where the answer is a new list, refused where it is the argument.
const main_source =
    \\import Node
    \\import Util
    \\
    \\
    \\main : Node.Program
    \\main =
    \\    xs = [ 1, 2, 3 ]
    \\    ys = List.push (Util.grow xs) 4
    \\    Node.print (String.fromInt (List.sum xs + List.sum ys))
    \\
;

fn writeProject(w: *World, util: []const u8) !void {
    try w.write("beni.json", manifest);
    try w.write("src/Util.beni", util);
    try w.write("src/Main.beni", main_source);
}

const enforced = [_][]const u8{ "build", "--records-in-place" };

// ---------------------------------------------------------------------------
// Running
// ---------------------------------------------------------------------------

const Counters = struct { hits: u64 = 0, misses: u64 = 0, checked: u64 = 0, frontend_hits: u64 = 0, modules: u64 = 0, embedded: u64 = 0 };

const Run = struct { result: world.Result, counters: Counters };

var trace_number: u32 = 0;

/// `beni <base> <extra> --self-profile=<trace>`, with the cache counters read back.
fn run(w: *World, arena: std.mem.Allocator, base: []const []const u8, extra: []const []const u8) !Run {
    trace_number += 1;
    const trace = try std.fmt.allocPrint(arena, "trace-{d}.json", .{trace_number});
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(arena, base);
    try argv.appendSlice(arena, extra);
    try argv.append(arena, try std.fmt.allocPrint(arena, "--self-profile={s}", .{trace}));
    const r = try w.runWith(argv.items, .{ .raw_diagnostics = true });
    const Event = struct {
        ph: []const u8,
        args: struct {
            cache_hits: ?u64 = null,
            cache_misses: ?u64 = null,
            modules_checked: ?u64 = null,
            frontend_hits: ?u64 = null,
            modules: ?u64 = null,
            embedded_modules: ?u64 = null,
        } = .{},
    };
    const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, testing.allocator, try w.read(trace), .{ .ignore_unknown_fields = true });
    defer parsed.deinit();
    var counters: Counters = .{};
    for (parsed.value.traceEvents) |e| {
        if (!std.mem.eql(u8, e.ph, "C")) continue;
        if (e.args.cache_hits) |v| counters.hits = v;
        if (e.args.cache_misses) |v| counters.misses = v;
        if (e.args.modules_checked) |v| counters.checked = v;
        if (e.args.frontend_hits) |v| counters.frontend_hits = v;
        if (e.args.modules) |v| counters.modules = v;
        if (e.args.embedded_modules) |v| counters.embedded = v;
    }
    return .{ .result = r, .counters = counters };
}

/// The interface hash of module `Util` under the checker's enforced run.
fn interfaceHash(w: *World, arena: std.mem.Allocator) ![]const u8 {
    return interfaceHashOf(w, arena, "Util");
}

/// The interface hash of module `name` under the checker's enforced run.
fn interfaceHashOf(w: *World, arena: std.mem.Allocator, name: []const u8) ![]const u8 {
    const r = try w.runWith(&.{ "check", "--iface-hash", "--no-cache", "--records-in-place", "--platform=node", "src" }, .{ .raw_diagnostics = true });
    const prefix = try std.fmt.allocPrint(arena, "app:{s} ", .{name});
    var lines = std.mem.splitScalar(u8, r.stdout, '\n');
    while (lines.next()) |l| if (std.mem.startsWith(u8, l, prefix)) return arena.dupe(u8, l);
    std.debug.print("--iface-hash printed no line for {s}:\n{s}\n{s}\n", .{ name, r.stdout, r.stderr });
    return error.NoInterfaceHash;
}

/// Every file of output directory `dir`, as `path\0bytes` after one another:
/// two trees are the same when their texts are.
fn tree(w: *World, arena: std.mem.Allocator, dir: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (try w.listFiles(dir)) |f| {
        try out.appendSlice(arena, f);
        try out.append(arena, 0);
        try out.appendSlice(arena, try w.read(try std.fs.path.join(arena, &.{ dir, f })));
        try out.append(arena, 0);
    }
    return out.items;
}

/// A run with the cache says what the run with no cache says.
fn expectSame(w: *World, arena: std.mem.Allocator, oracle: Run, oracle_out: []const u8, got: Run, got_out: []const u8) !void {
    try testing.expectEqual(oracle.result.exit_code, got.result.exit_code);
    try testing.expectEqualStrings(oracle.result.stdout, got.result.stdout);
    try testing.expectEqualStrings(oracle.result.stderr, got.result.stderr);
    try testing.expectEqualStrings(try tree(w, arena, oracle_out), try tree(w, arena, got_out));
}

// ---------------------------------------------------------------------------
// Scenarios
// ---------------------------------------------------------------------------

test "a second build that enforces installs every module and writes the same JavaScript" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProject(&w, util_fresh);

    const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
    const cold = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-cold" });
    const warm = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-warm" });

    try testing.expectEqual(@as(u8, 0), oracle.result.exit_code);
    try expectSame(&w, arena, oracle, "out-oracle", cold, "out-cold");
    try expectSame(&w, arena, oracle, "out-oracle", warm, "out-warm");
    // The write is in place in all three: the lowering channel of an
    // installed module is the walked one's, so the push is the plain call
    // and no copy is made at it. A write no line judged would copy its
    // base there (`backend.md` §4). Every build edits lists in place, so a
    // build with no flag writes the same module.
    const warm_main = try w.read("out-warm/Main.mjs");
    try testing.expect(std.mem.indexOf(u8, warm_main, "List$push(") != null);
    try testing.expect(std.mem.indexOf(u8, warm_main, "List$copy") == null);
    const plain = try run(&w, arena, &.{"build"}, &.{ "--no-cache", "--out=out-plain" });
    try testing.expectEqual(@as(u8, 0), plain.result.exit_code);
    try testing.expectEqualStrings(warm_main, try w.read("out-plain/Main.mjs"));

    // Cold: nothing to install but core, and every module of the program is
    // checked. Core comes from the checked core: no walk of core reads
    // whether the run enforces record demands, so `--records-in-place` moves
    // no key of it (`ownership-kernel.md` §7.1 rule 2, amended 2026-12-23;
    // until then the checked core held no row of such a run, and core was
    // checked here too). Warm: every module is installed and none is checked or walked.
    try testing.expectEqual(@as(u64, 0), cold.counters.hits);
    try testing.expect(cold.counters.embedded > 0);
    try testing.expectEqual(cold.counters.modules - cold.counters.embedded, cold.counters.checked);
    try testing.expect(cold.counters.checked >= 2);
    try testing.expectEqual(warm.counters.modules, warm.counters.hits + warm.counters.embedded);
    try testing.expectEqual(@as(u64, 0), warm.counters.misses);
    try testing.expectEqual(@as(u64, 0), warm.counters.checked);
    try testing.expect(warm.counters.frontend_hits > 0);
}

test "an import whose body changes its contract and not its type: the importer is judged again" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    // Both directions: accepted then refused, and refused then accepted.
    for ([_][2][]const u8{ .{ util_fresh, util_same }, .{ util_same, util_fresh } }, 0..) |pair, round| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeProject(&w, pair[0]);
        const hash_before = try interfaceHash(&w, arena);
        const before = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-before" });
        const before_oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-before-oracle" });
        try expectSame(&w, arena, before_oracle, "out-before-oracle", before, "out-before");

        try w.write("src/Util.beni", pair[1]);
        // The edit moves no byte of the interface: only the walk digest of
        // `Util`, in the key of `Main`, sees it (kernel §7.1 rule 1, (a)).
        try testing.expectEqualStrings(hash_before, try interfaceHash(&w, arena));
        const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
        const after = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-after" });
        try expectSame(&w, arena, oracle, "out-oracle", after, "out-after");
        // The verdict did change with the edit, or the scenario shows nothing.
        try testing.expect(before_oracle.result.exit_code != oracle.result.exit_code);
        const refused: Run = if (round == 0) oracle else before_oracle;
        try testing.expectEqual(@as(u8, 1), refused.result.exit_code);
        try testing.expect(refusal(refused.result.stderr));
        // `Util` and `Main` are checked again; core is installed.
        try testing.expectEqual(@as(u64, 2), after.counters.checked);
        try testing.expect(after.counters.hits + after.counters.embedded > 0);

        // And back: the first build's answer again.
        try w.write("src/Util.beni", pair[0]);
        const back = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-back" });
        try expectSame(&w, arena, before_oracle, "out-before-oracle", back, "out-back");
    }
}

test "a comment, a body that keeps its contract and a private type, in an import: the importer is not judged again" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProject(&w, util_fresh);
    const cold = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-cold" });
    try testing.expectEqual(@as(u8, 0), cold.result.exit_code);

    // The cutoff of a run that checks ownership (kernel §7.1 rule 1): what
    // `Main`'s walk reads of `Util` is its contracts and the declarations
    // that it can reach, and no edit moves them: a type that nothing names
    // is `Util`'s alone. Only `Util` is checked again.
    const edits = [_][]const u8{
        util_fresh ++ "\n-- a comment\n",
        \\pub grow : List Int → List Int
        \\grow ys = List.copy ys
        \\
        ,
        util_fresh ++
            \\
            \\
            \\type Hidden
            \\    = Hidden Int
            \\
        ,
    };
    for (edits, 0..) |edit, i| {
        try w.write("src/Util.beni", edit);
        const oracle_out = try std.fmt.allocPrint(arena, "out-oracle-{d}", .{i});
        const out = try std.fmt.allocPrint(arena, "out-{d}", .{i});
        const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", try std.fmt.allocPrint(arena, "--out={s}", .{oracle_out}) });
        const got = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", try std.fmt.allocPrint(arena, "--out={s}", .{out}) });
        try expectSame(&w, arena, oracle, oracle_out, got, out);
        try testing.expectEqual(@as(u64, 1), got.counters.checked);
        try testing.expectEqual(got.counters.modules - 1, got.counters.hits + got.counters.embedded);
    }
}

/// `grow` names a declaration of its module: an alias, whose target is a
/// fact of the module's declarations (kernel §7.1 rule 1, (b)). The two
/// targets have one type, so the two versions have one interface.
const util_alias_keep =
    \\pub grow : List Int → List Int
    \\grow = keep
    \\
    \\
    \\keep : List Int → List Int
    \\keep xs = xs
    \\
    \\
    \\copied : List Int → List Int
    \\copied xs = List.copy xs
    \\
;

const util_alias_copied =
    \\pub grow : List Int → List Int
    \\grow = copied
    \\
    \\
    \\keep : List Int → List Int
    \\keep xs = xs
    \\
    \\
    \\copied : List Int → List Int
    \\copied xs = List.copy xs
    \\
;

test "an alias whose target changes and whose interface does not: the importer is judged again" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][2][]const u8{ .{ util_alias_copied, util_alias_keep }, .{ util_alias_keep, util_alias_copied } }) |pair| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeProject(&w, pair[0]);
        const hash_before = try interfaceHash(&w, arena);
        const before_oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-before-oracle" });
        const before = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-before" });
        try expectSame(&w, arena, before_oracle, "out-before-oracle", before, "out-before");

        try w.write("src/Util.beni", pair[1]);
        try testing.expectEqualStrings(hash_before, try interfaceHash(&w, arena));
        const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
        const after = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-after" });
        try expectSame(&w, arena, oracle, "out-oracle", after, "out-after");
        try testing.expect(before_oracle.result.exit_code != oracle.result.exit_code);
        try testing.expectEqual(@as(u64, 2), after.counters.checked);
    }
}

/// `Util.grow` names `Inner.fresh`, and `Main` does not import `Inner`:
/// `Main`'s walk follows the alias into `Inner` (`Prepass.aliasStep`),
/// which only the walk digest of `Util` holds, through its edge to `Inner`
/// (kernel §7.1 rule 1, (e)).
const util_through =
    \\import Inner
    \\
    \\
    \\pub grow : List Int → List Int
    \\grow = Inner.fresh
    \\
;

const inner_fresh =
    \\pub fresh : List Int → List Int
    \\fresh xs = List.copy xs
    \\
;

const inner_same =
    \\pub fresh : List Int → List Int
    \\fresh xs = xs
    \\
;

test "an alias chain through a module that the importer does not import: the importer is judged again" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    for ([_][2][]const u8{ .{ inner_fresh, inner_same }, .{ inner_same, inner_fresh } }) |pair| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try writeProject(&w, util_through);
        try w.write("src/Inner.beni", pair[0]);
        const util_before = try interfaceHash(&w, arena);
        const inner_before = try interfaceHashOf(&w, arena, "Inner");
        const before_oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-before-oracle" });
        const before = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-before" });
        try expectSame(&w, arena, before_oracle, "out-before-oracle", before, "out-before");

        try w.write("src/Inner.beni", pair[1]);
        try testing.expectEqualStrings(util_before, try interfaceHash(&w, arena));
        try testing.expectEqualStrings(inner_before, try interfaceHashOf(&w, arena, "Inner"));
        const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
        const after = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-after" });
        try expectSame(&w, arena, oracle, "out-oracle", after, "out-after");
        try testing.expect(before_oracle.result.exit_code != oracle.result.exit_code);
        // `Inner`, `Util` and `Main` are checked again; core is installed.
        try testing.expectEqual(@as(u64, 3), after.counters.checked);
    }
}

test "a refusal that a type error in another module hid is shown when the error is corrected" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProject(&w, util_same);
    // `Other` is imported by no module, and has a type error. The check
    // drops each ownership diagnostic while a type error stands
    // (`Check.run`), so `Main` looks clean in this build.
    try w.write("src/Other.beni",
        \\pub n : Int
        \\n = "one"
        \\
    );
    const broken = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-broken" });
    try testing.expectEqual(@as(u8, 1), broken.result.exit_code);
    try testing.expect(!refusal(broken.result.stderr));

    try w.write("src/Other.beni",
        \\pub n : Int
        \\n = 1
        \\
    );
    const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
    const fixed = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-fixed" });
    try testing.expectEqual(@as(u8, 1), oracle.result.exit_code);
    try testing.expect(refusal(oracle.result.stderr));
    try expectSame(&w, arena, oracle, "out-oracle", fixed, "out-fixed");
    // And every later build: the module with the refusal is never stored.
    const again = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-again" });
    try expectSame(&w, arena, oracle, "out-oracle", again, "out-again");
}

test "one cache directory: a run that enforces lists alone, then one that enforces records too" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProject(&w, util_fresh);
    // `node` enforces list demands and no record demand (`backend.md` §4,
    // amended 2026-12-23); `--records-in-place` enforces both, a term of
    // the key of its own, so the two runs' entries live side by side.
    const lists = [_][]const u8{"build"};
    const loose = try run(&w, arena, &lists, &.{ "--cache-dir=cache", "--out=out-loose" });
    try testing.expectEqual(@as(u8, 0), loose.result.exit_code);
    const loose_warm = try run(&w, arena, &lists, &.{ "--cache-dir=cache", "--out=out-loose-warm" });
    // The program's two modules come from the cache, and core from the
    // checked core, which holds the rows of a run that enforces lists on
    // `node` (`ownership-kernel.md` §7.1, *The checked core*).
    try testing.expectEqual(loose_warm.counters.modules, loose_warm.counters.hits + loose_warm.counters.embedded);
    try testing.expectEqual(@as(u64, 2), loose_warm.counters.hits);
    try testing.expect(loose_warm.counters.embedded > 0);
    try expectSame(&w, arena, loose, "out-loose", loose_warm, "out-loose-warm");
    try writeProject(&w, util_same);

    const strict = [_][]const u8{ "build", "--records-in-place" };
    const oracle = try run(&w, arena, &strict, &.{ "--no-cache", "--out=out-oracle" });
    const got = try run(&w, arena, &strict, &.{ "--cache-dir=cache", "--out=out-strict" });
    try testing.expectEqual(@as(u8, 1), oracle.result.exit_code);
    try expectSame(&w, arena, oracle, "out-oracle", got, "out-strict");
}

test "one cache directory: a check on node, then a page that keeps a `let` of a module that imports no platform" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", inline_manifest);
    // `browser-inline` keeps a `let` with an effect of a function that a
    // record's `view` field holds, found by its shape alone
    // (`MarkupTree.viewLetSlots`), in `Helper`, which imports no platform:
    // the walk of `Helper` reads the chain's lowering, so its key names it.
    try w.write("src/Helper.beni",
        \\import Ref exposing (Ref)
        \\
        \\
        \\pub type alias Shape =
        \\    view : ⊤ → List Int
        \\
        \\
        \\pub run : Shape → List Int
        \\run shape = shape.view ⊤
        \\
        \\
        \\pub go : Ref (List Int) → List Int
        \\go r =
        \\    run
        \\        { view =
        \\            λ⊤ →
        \\                xs = List.push (List.copy (Ref.get r)) 0
        \\                List.push xs 2
        \\        }
        \\
    );
    try w.write("src/Main.beni",
        \\import Helper
        \\import Html exposing (Html)
        \\import Ref
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Add
        \\
        \\
        \\update : Msg, Int → Int
        \\update Add n = n + List.length (Helper.go (Ref.make [ 1 ]))
        \\
        \\
        \\view : Int → Html Msg
        \\view n =
        \\    <main>
        \\        <button onClick={Add}>add</button>
        \\        <p>{n}</p>
        \\    </main>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → 0, update = update, view = view }
        \\
    );
    const page = [_][]const u8{"build"};
    const oracle = try run(&w, arena, &page, &.{ "--no-cache", "--out=out-oracle" });
    // The page keeps `xs`, so its write is refused there; `node` keeps none.
    try testing.expectEqual(@as(u8, 1), oracle.result.exit_code);
    try testing.expect(std.mem.indexOf(u8, oracle.result.stderr, "`List.push` changes `xs` in place") != null);
    const node = try run(&w, arena, &.{ "check", "--platform=node" }, &.{ "--cache-dir=cache", "src/Helper.beni" });
    try testing.expectEqual(@as(u8, 0), node.result.exit_code);
    const got = try run(&w, arena, &page, &.{ "--cache-dir=cache", "--out=out-got" });
    try expectSame(&w, arena, oracle, "out-oracle", got, "out-got");
}

test "one cache directory: --library and a program" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", manifest);
    // Under `--library` host JavaScript calls `push` with a list that it may
    // still hold (kernel §6.14); in a program each caller is checked.
    try w.write("src/Lib.beni",
        \\pub push : List Int → List Int
        \\push xs = List.push xs 1
        \\
    );
    const program = [_][]const u8{ "check", "--platform=node", "--records-in-place" };
    const library = [_][]const u8{ "build", "--library", "--records-in-place" };
    const program_oracle = try run(&w, arena, &program, &.{ "--no-cache", "src" });
    const library_oracle = try run(&w, arena, &library, &.{ "--no-cache", "--out=out-oracle" });
    for (0..2) |i| {
        const p = try run(&w, arena, &program, &.{ "--cache-dir=cache", "src" });
        try testing.expectEqual(program_oracle.result.exit_code, p.result.exit_code);
        try testing.expectEqualStrings(program_oracle.result.stderr, p.result.stderr);
        const out = try std.fmt.allocPrint(arena, "out-{d}", .{i});
        const l = try run(&w, arena, &library, &.{ "--cache-dir=cache", try std.fmt.allocPrint(arena, "--out={s}", .{out}) });
        try expectSame(&w, arena, library_oracle, "out-oracle", l, out);
    }
}

test "a damaged block is a miss: the module is checked and walked again" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProject(&w, util_fresh);
    const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
    const cold = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-cold" });
    try expectSame(&w, arena, oracle, "out-oracle", cold, "out-cold");

    // Each entry's block starts with its magic. Four kinds of damage, each
    // in every entry: the version, a byte of the digest, the last bytes cut
    // off (the entry's table still names them, so the entry itself is bad),
    // and one bit of the body. The last one decoded as another contract
    // before the block had a digest: a flag of a contract is one bit (the
    // review of #2549).
    const block_magic = "OWN3BLK\x00";
    var damaged: usize = 0;
    for ([_]u8{ 0, 1, 2, 3 }) |kind| {
        for (try w.listFiles("cache")) |f| {
            if (!std.mem.endsWith(u8, f, ".bec")) continue;
            const path = try std.fs.path.join(arena, &.{ "cache", f });
            const bytes = try w.read(path);
            const at = std.mem.indexOf(u8, bytes, block_magic) orelse continue;
            const copy = try arena.dupe(u8, bytes);
            switch (kind) {
                0 => copy[at + block_magic.len] ^= 0xff,
                1 => copy[at + block_magic.len + 9] ^= 0xff,
                3 => {
                    // The entry's table of sections (`cache/entry_bytes.zig`:
                    // 56 bytes of header, then an offset and a length for
                    // each): the block is the fifth, and the bit is inside it.
                    const len = std.mem.readInt(u32, copy[56 + 4 * 8 + 4 ..][0..4], .little);
                    try testing.expectEqual(@as(u32, @intCast(at)), std.mem.readInt(u32, copy[56 + 4 * 8 ..][0..4], .little));
                    copy[at + @min(73, len - 1)] ^= 1;
                },
                else => {},
            }
            // The entry's body hash covers the damage, so it is recomputed:
            // the block's own digest is what these kinds test. The cut
            // entry has the wrong length and is a miss by that.
            resealEntry(copy);
            try w.write(path, if (kind == 2) copy[0 .. copy.len - 3] else copy);
            damaged += 1;
        }
        const out = try std.fmt.allocPrint(arena, "out-damaged-{d}", .{kind});
        const got = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", try std.fmt.allocPrint(arena, "--out={s}", .{out}) });
        try expectSame(&w, arena, oracle, "out-oracle", got, out);
        try testing.expectEqual(@as(u64, 0), got.counters.hits);
        try testing.expectEqual(got.counters.modules - got.counters.embedded, got.counters.checked);
        // The run stored good entries in place of the damaged ones.
        const repaired = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-repaired" });
        try testing.expectEqual(repaired.counters.modules, repaired.counters.hits + repaired.counters.embedded);
    }
    // Each kind damaged each module of the program; core is the checked
    // core's, which no cache directory holds (kernel §7.1 rule 2, amended
    // 2026-12-23).
    try testing.expect(damaged >= 4 * 2);
}

/// A module of `depth` record aliases, each with three lists and the next
/// alias, and one function for each alias.
fn deepSource(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (0..depth) |i| {
        try out.appendSlice(arena, try std.fmt.allocPrint(arena, "pub type alias T{d} =\n    {{ f0 : List Int\n    , f1 : List Int\n    , f2 : List Int\n", .{i}));
        if (i + 1 < depth) try out.appendSlice(arena, try std.fmt.allocPrint(arena, "    , next : T{d}\n", .{i + 1}));
        try out.appendSlice(arena, "    }\n\n\n");
    }
    for (0..depth) |i| {
        try out.appendSlice(arena, try std.fmt.allocPrint(arena, "pub g{d} : T{d} → Int\ng{d} r = List.length r.f0\n", .{ i, i, i }));
        if (i + 1 < depth) try out.appendSlice(arena, "\n\n");
    }
    return out.items;
}

test "a chain of nested record types: an entry that a build reads back, and twice the depth is not six times the bytes" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", manifest);
    // The layout of alias `i` has an entry for each list below it, and the
    // path of an entry is as long as its depth. With each path written whole
    // the block grew with the cube of the depth: 83 MB at 240 levels, above
    // what the cache reads, so each build wrote the entry and none read it
    // (the review of #2549). The entries of a layout share their first labels
    // now, and a layout whose last entries are the next level's layout under
    // `next` names that layout (`Block.Writer.tailOf`). The two depths here gave
    // 81 kB and 476 kB (5.9 times) with whole paths; with shared labels,
    // 44 kB and 140 kB (3.2 times), the layouts growing with the square of
    // the depth; with tails, 25 kB and 61 kB (2.4 times). (Until 2026-12-23
    // the largest entry here was a core module's, the same at both depths:
    // the bound read that, not `Deep`.)
    const library = [_][]const u8{ "build", "--library", "--records-in-place" };
    var largest: [2]usize = .{ 0, 0 };
    for ([_]usize{ 20, 40 }, 0..) |depth, i| {
        try w.write("src/Deep.beni", try deepSource(arena, depth));
        const cache = try std.fmt.allocPrint(arena, "cache-{d}", .{depth});
        const cache_flag = try std.fmt.allocPrint(arena, "--cache-dir={s}", .{cache});
        const outs = [_][]const u8{
            try std.fmt.allocPrint(arena, "out-oracle-{d}", .{depth}),
            try std.fmt.allocPrint(arena, "out-cold-{d}", .{depth}),
            try std.fmt.allocPrint(arena, "out-warm-{d}", .{depth}),
        };
        const oracle = try run(&w, arena, &library, &.{ "--no-cache", try std.fmt.allocPrint(arena, "--out={s}", .{outs[0]}) });
        try testing.expectEqual(@as(u8, 0), oracle.result.exit_code);
        const cold = try run(&w, arena, &library, &.{ cache_flag, try std.fmt.allocPrint(arena, "--out={s}", .{outs[1]}) });
        try expectSame(&w, arena, oracle, outs[0], cold, outs[1]);
        const warm = try run(&w, arena, &library, &.{ cache_flag, try std.fmt.allocPrint(arena, "--out={s}", .{outs[2]}) });
        try expectSame(&w, arena, oracle, outs[0], warm, outs[2]);
        try testing.expectEqual(warm.counters.modules, warm.counters.hits + warm.counters.embedded);
        for (try w.listFiles(cache)) |f| {
            if (!std.mem.endsWith(u8, f, ".bec")) continue;
            largest[i] = @max(largest[i], (try w.read(try std.fs.path.join(arena, &.{ cache, f }))).len);
        }
    }
    try testing.expect(largest[0] > 0);
    try testing.expect(largest[1] < 3 * largest[0]);
}

test "a warm build that enforces is the same at --jobs=1 and --jobs=8" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeProject(&w, util_fresh);
    const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--jobs=1", "--out=out-oracle" });
    const cold = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--jobs=8", "--out=out-cold" });
    try expectSame(&w, arena, oracle, "out-oracle", cold, "out-cold");
    for ([_][]const u8{ "--jobs=1", "--jobs=8" }) |jobs| {
        const out = try std.fmt.allocPrint(arena, "out{s}", .{jobs});
        const warm = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", jobs, try std.fmt.allocPrint(arena, "--out={s}", .{out}) });
        try expectSame(&w, arena, oracle, "out-oracle", warm, out);
        try testing.expectEqual(warm.counters.modules, warm.counters.hits + warm.counters.embedded);
    }
}

test "a record written in place, with a read that is read first: an installed module writes the same JavaScript" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", manifest);
    // `p.x` is read after the update of `p` through the older name: the
    // lowering reads it before the update's stores and writes the record in
    // place (kernel §11, *A read of a written field, read first*). The
    // accepted update is in the module's lowering channel and the read in
    // its hoisted reads: an installed module has both from its block.
    try w.write("src/Points.beni",
        \\pub type alias P =
        \\    x : Int
        \\    y : Int
        \\
        \\
        \\pub inLet : P, Int → Int
        \\inLet p n =
        \\    q = { p | x = n }
        \\    q.x * 100 + p.x
        \\
    );
    try w.write("src/Main.beni",
        \\import Node
        \\import Points
        \\
        \\
        \\main : Node.Program
        \\main = Node.print (String.fromInt (Points.inLet { x = 3, y = 4 } 6))
        \\
    );
    const in_place = [_][]const u8{ "build", "--records-in-place" };
    const oracle = try run(&w, arena, &in_place, &.{ "--no-cache", "--out=out-oracle" });
    const cold = try run(&w, arena, &in_place, &.{ "--cache-dir=cache", "--out=out-cold" });
    const warm = try run(&w, arena, &in_place, &.{ "--cache-dir=cache", "--out=out-warm" });
    try testing.expectEqual(@as(u8, 0), oracle.result.exit_code);
    try expectSame(&w, arena, oracle, "out-oracle", cold, "out-cold");
    try expectSame(&w, arena, oracle, "out-oracle", warm, "out-warm");
    try testing.expectEqual(warm.counters.modules, warm.counters.hits + warm.counters.embedded);
    // The warm build wrote the record in place, with the read first: a
    // store into `p`, and no copy of it. A plain build copies.
    const points = try w.read("out-warm/Points.mjs");
    try testing.expect(std.mem.indexOf(u8, points, ".x = n") != null);
    try testing.expect(std.mem.indexOf(u8, points, "...p") == null);
    const plain = try run(&w, arena, &.{"build"}, &.{ "--no-cache", "--out=out-plain" });
    try testing.expectEqual(@as(u8, 0), plain.result.exit_code);
    try testing.expect(std.mem.indexOf(u8, try w.read("out-plain/Points.mjs"), "...p") != null);
}

test "a read first at a call of another module's writer: an importer checked against an installed writer binds it before the call" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", manifest);
    // `bump` writes the record it is handed in place. `Main` updates no
    // record of its own: its only write is the call, and the read of `q0.k`
    // in a closure made after it is read first, before the call (kernel §11
    // item 10, *a call that writes a record it was handed*). The channel
    // published that row only where the module wrote something itself, so
    // the read was bound after the call (#2827).
    try w.write("src/Q.beni",
        \\pub type alias Q =
        \\    xs : List Int
        \\    k : Int
        \\
        \\
        \\pub bump : Q → Q
        \\bump q = { q | k = q.k + 1 }
        \\
    );
    const main_text =
        \\import Node
        \\import Q
        \\
        \\
        \\main : Node.Program
        \\main =
        \\    q0 = { xs = [ 1 ], k = 3 }
        \\    q1 = Q.bump q0
        \\    f = λ⊤ → q0.k
        \\    Node.print (String.fromInt (f ⊤) ++ " " ++ String.fromInt q1.k)
        \\
    ;
    try w.write("src/Main.beni", main_text);
    const in_place = [_][]const u8{ "build", "--records-in-place" };
    const oracle = try run(&w, arena, &in_place, &.{ "--no-cache", "--out=out-oracle" });
    const cold = try run(&w, arena, &in_place, &.{ "--cache-dir=cache", "--out=out-cold" });
    try testing.expectEqual(@as(u8, 0), oracle.result.exit_code);
    try expectSame(&w, arena, oracle, "out-oracle", cold, "out-cold");
    // `Main` edited, `Q` installed: `Main` is checked again against `Q`'s
    // block, and lowered with its own rows.
    try w.write("src/Main.beni", try std.mem.concat(arena, u8, &.{ "-- edited\n", main_text }));
    const edited_oracle = try run(&w, arena, &in_place, &.{ "--no-cache", "--out=out-edited-oracle" });
    const edited = try run(&w, arena, &in_place, &.{ "--cache-dir=cache", "--out=out-edited" });
    try expectSame(&w, arena, edited_oracle, "out-edited-oracle", edited, "out-edited");
    try testing.expect(edited.counters.hits > 0);
    try testing.expectEqual(@as(u64, 1), edited.counters.checked);
    // Then every module installed, `Main`'s rows from its block.
    const warm = try run(&w, arena, &in_place, &.{ "--cache-dir=cache", "--out=out-warm" });
    try expectSame(&w, arena, edited_oracle, "out-edited-oracle", warm, "out-warm");
    try testing.expectEqual(warm.counters.modules, warm.counters.hits + warm.counters.embedded);
    for ([_][]const u8{ "out-oracle/Main.mjs", "out-edited/Main.mjs", "out-warm/Main.mjs" }) |path| {
        const js = try w.read(path);
        const read = std.mem.indexOf(u8, js, ".k;") orelse return error.ReadNotFound;
        const call = std.mem.indexOf(u8, js, "Q$bump(") orelse return error.CallNotFound;
        try testing.expect(read < call);
    }
}

// ---------------------------------------------------------------------------
// Another session's ids
// ---------------------------------------------------------------------------

const shapes_source =
    \\pub type alias Box =
    \\    { items : List Int
    \\    , label : String
    \\    , spare : List Int
    \\    }
    \\
    \\
    \\pub type Pair
    \\    = Pair (List Int) (List Int)
    \\
;

/// Contracts over a record's fields and a constructor's arguments:
/// `itemsOf` answers the list at `items`, `leftOf` and `rightOf` the first
/// and the second list of a pair.
const lookup_source =
    \\import Shapes exposing (Box, Pair)
    \\
    \\
    \\pub itemsOf : Box → List Int
    \\itemsOf box = box.items
    \\
    \\
    \\pub leftOf : Pair → List Int
    \\leftOf pair =
    \\    case pair of
    \\        Pair left _ →
    \\            left
    \\
    \\
    \\pub rightOf : Pair → List Int
    \\rightOf pair =
    \\    case pair of
    \\        Pair _ right →
    \\            right
    \\
;

/// A write of what `Lookup` answers (`written`), then a read (`read`) of
/// the value that it was taken from.
fn userSource(arena: std.mem.Allocator, written: []const u8, read: []const u8, comment: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena,
        \\{s}import Lookup
        \\import Node
        \\import Shapes exposing (Box, Pair)
        \\
        \\
        \\main : Node.Program
        \\main =
        \\    box = {{ items = [ 1, 2 ], label = "b", spare = [ 3 ] }}
        \\    pair = Pair [ 4 ] [ 5 ]
        \\    written = List.push ({s}) 6
        \\    Node.print (String.fromInt (List.sum written + List.sum ({s})))
        \\
    , .{ comment, written, read });
}

/// A module that no other imports, with fields and types whose names sort
/// before, between and after those of `Shapes`: with it in the build, each
/// field of `Shapes` has another text rank and each type another `TypeId`.
const decoy_source =
    \\pub type alias Aardvark =
    \\    { aaa : List Int
    \\    , itemz : List Int
    \\    , j : Int
    \\    , labek : String
    \\    , spara : List Int
    \\    , zzz : Int
    \\    }
    \\
    \\
    \\pub type Ant
    \\    = Ant (List Int)
    \\    | Bee Ant Ant
    \\
    \\
    \\pub type Zebra
    \\    = Zebra (List Int)
    \\
;

test "a block read in a session with other text ranks and type ids gives the importer the same verdicts" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // A write is accepted where the contract of `Lookup` names the one
    // location that the answer holds, and the later read is of another: a
    // label with the rank of another field, or the id of another type, names
    // no location of the argument, the answer then holds every cell of it,
    // and the write is refused. A write with a later read of the same
    // location is refused in every session.
    const cases = [_]struct { written: []const u8, read: []const u8, exit: u8 }{
        .{ .written = "Lookup.itemsOf box", .read = "box.spare", .exit = 0 },
        .{ .written = "Lookup.itemsOf box", .read = "box.items", .exit = 1 },
        .{ .written = "Lookup.leftOf pair", .read = "Lookup.rightOf pair", .exit = 0 },
        .{ .written = "Lookup.leftOf pair", .read = "Lookup.leftOf pair", .exit = 1 },
    };
    for (cases) |case| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try w.write("beni.json", manifest);
        try w.write("src/Shapes.beni", shapes_source);
        try w.write("src/Lookup.beni", lookup_source);
        try w.write("src/Main.beni", try userSource(arena, case.written, case.read, ""));
        // Stores `Shapes` and `Lookup` (and `Main` where it is accepted).
        const first = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-first" });
        try testing.expectEqual(case.exit, first.result.exit_code);

        // Another session: the decoy's symbols and types, and `Main` changed
        // by a comment, so it is walked against the blocks of `Shapes` and
        // `Lookup` that the first session stored.
        try w.write("src/Aardvark.beni", decoy_source);
        try w.write("src/Main.beni", try userSource(arena, case.written, case.read, "-- walked again\n"));
        const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
        const got = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-got" });
        try testing.expectEqual(case.exit, oracle.result.exit_code);
        try expectSame(&w, arena, oracle, "out-oracle", got, "out-got");
        // `Main` and the decoy are checked; `Shapes`, `Lookup` and core are installed.
        try testing.expectEqual(@as(u64, 2), got.counters.checked);
    }
}

/// `samer` and `copier` answer a declaration of this module: the contract of
/// each names the module and the declaration (`Contract.Made`). `same`
/// answers its argument, `copy` a new list.
const pick_source =
    \\pub same : List Int → List Int
    \\same xs = xs
    \\
    \\
    \\pub copy : List Int → List Int
    \\copy xs = List.copy xs
    \\
    \\
    \\pub samer : ⊤ → (List Int → List Int)
    \\samer _ = same
    \\
    \\
    \\pub copier : ⊤ → (List Int → List Int)
    \\copier _ = copy
    \\
;

/// The same declarations in the same order, with the two bodies exchanged.
/// Its path is between `Main` and `Pick`, so in a session that has it, it
/// has the module index that `Pick` had without it.
const mirror_source =
    \\pub same : List Int → List Int
    \\same xs = List.copy xs
    \\
    \\
    \\pub copy : List Int → List Int
    \\copy xs = xs
    \\
    \\
    \\pub samer : ⊤ → (List Int → List Int)
    \\samer _ = same
    \\
    \\
    \\pub copier : ⊤ → (List Int → List Int)
    \\copier _ = copy
    \\
;

fn pickUser(arena: std.mem.Allocator, maker: []const u8, note: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena,
        \\{s}import Node
        \\import Pick
        \\
        \\
        \\main : Node.Program
        \\main =
        \\    xs = [ 1, 2, 3 ]
        \\    f = Pick.{s} ⊤
        \\    ys = List.push (f xs) 4
        \\    Node.print (String.fromInt (List.sum xs + List.sum ys))
        \\
    , .{ note, maker });
}

test "a block whose contract answers a declaration of its module, read in a session with other module indexes" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // `Main` pushes onto what the function that `Pick.samer` or
    // `Pick.copier` answers gives for `xs`, and reads `xs` again. The walk of
    // `Main` reads the contract of the answered declaration by its module
    // index and its declaration index (`Frame.madeVal`). With the module
    // index of the session that stored the block, the second session reads
    // the declaration of `Mirror` at the same index: a copy where `Pick`
    // answers its argument, so the push onto a list that is read again is
    // accepted, and the argument where `Pick` copies.
    const cases = [_]struct { maker: []const u8, exit: u8 }{
        .{ .maker = "samer", .exit = 1 },
        .{ .maker = "copier", .exit = 0 },
    };
    for (cases) |case| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try w.write("beni.json", manifest);
        try w.write("src/Pick.beni", pick_source);
        try w.write("src/Main.beni", try pickUser(arena, case.maker, ""));
        const first = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-first" });
        try testing.expectEqual(case.exit, first.result.exit_code);

        // Another session: `Mirror` moves the index of `Pick`, and `Main`,
        // changed by a comment, is walked against the block of `Pick` that
        // the first session stored.
        try w.write("src/Mirror.beni", mirror_source);
        try w.write("src/Main.beni", try pickUser(arena, case.maker, "-- walked again\n"));
        const oracle = try run(&w, arena, &enforced, &.{ "--no-cache", "--out=out-oracle" });
        const got = try run(&w, arena, &enforced, &.{ "--cache-dir=cache", "--out=out-got" });
        try testing.expectEqual(case.exit, oracle.result.exit_code);
        try expectSame(&w, arena, oracle, "out-oracle", got, "out-got");
        // `Main` and `Mirror` are checked; `Pick` and core are installed.
        try testing.expectEqual(@as(u64, 2), got.counters.checked);
    }
}

const inline_manifest =
    \\{ "name": "ownershipcache", "build": { "platform": "browser-inline", "paths": ["src"], "out": "out" } }
    \\
;

/// `bump` updates its parameter: accepted, and written in place.
const inline_step =
    \\pub type alias Model =
    \\    n : Int
    \\    log : List Int
    \\
    \\
    \\pub bump : Model → Model
    \\bump model = { model | n = model.n + 1 }
    \\
;

/// `update` updates the model and hands the result to `Step.bump`, a call
/// that writes a record argument in place.
fn inlineMain(arena: std.mem.Allocator, note: []const u8) ![]const u8 {
    return std.fmt.allocPrint(arena,
        \\{s}import Html exposing (Html)
        \\import Step exposing (Model)
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Add
        \\
        \\
        \\update : Msg, Model → Model
        \\update Add model = Step.bump {{ model | log = List.push model.log model.n }}
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <button onClick={{Add}}>add</button>
        \\        <p>{{model.n}}</p>
        \\    </main>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox {{ init = λ⊤ → {{ n = 0, log = [] }}, update = update, view = view }}
        \\
    , .{note});
}

test "a platform that edits lists in place: a build with no ownership flag writes the same JavaScript from the cache" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // `browser-inline` names the checker in its manifest and writes
    // records in place where the checker accepts each update of a module. The walk
    // tells the lowering two things of a module beyond its channel: whether
    // each of its record updates is accepted (`Driver.records_in_place`,
    // read off the channel), and the calls that write a record argument
    // (`Driver.record_calls`, which the release optimiser must not drop). A
    // module that the cache gives has both from its block.
    for ([_][]const []const u8{ &.{"build"}, &.{ "build", "--release" } }) |base| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try w.write("beni.json", inline_manifest);
        try w.write("src/Step.beni", inline_step);
        try w.write("src/Main.beni", try inlineMain(arena, ""));
        const oracle = try run(&w, arena, base, &.{ "--no-cache", "--out=out-oracle" });
        try testing.expectEqual(@as(u8, 0), oracle.result.exit_code);
        const cold = try run(&w, arena, base, &.{ "--cache-dir=cache", "--out=out-cold" });
        try expectSame(&w, arena, oracle, "out-oracle", cold, "out-cold");
        try testing.expectEqual(@as(u64, 0), cold.counters.hits);
        // Each module comes from the cache.
        const warm = try run(&w, arena, base, &.{ "--cache-dir=cache", "--out=out-warm" });
        try expectSame(&w, arena, oracle, "out-oracle", warm, "out-warm");
        try testing.expectEqual(warm.counters.modules, warm.counters.hits + warm.counters.embedded);
        // `Main` is walked again, against the block of `Step`.
        try w.write("src/Main.beni", try inlineMain(arena, "-- walked again\n"));
        const oracle2 = try run(&w, arena, base, &.{ "--no-cache", "--out=out-oracle2" });
        const edited = try run(&w, arena, base, &.{ "--cache-dir=cache", "--out=out-edited" });
        try expectSame(&w, arena, oracle2, "out-oracle2", edited, "out-edited");
        try testing.expectEqual(@as(u64, 1), edited.counters.checked);
    }
}

test "the page of a write inside a callee: a release build from the cache keeps each call that writes" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // `browser/inline/ReleaseCalleeWrite` (#2642): a handler's call writes a
    // record inside its callee and the model's slot has no read, so the
    // release optimiser keeps the call only because the lowering marks it as
    // a store, from the calls that the walk publishes
    // (`Driver.record_calls`). A module that the cache gives has them from
    // its block. Without them the warm release build drops writes that the
    // build with no cache keeps.
    const dir = "tests/corpus/browser/inline/ReleaseCalleeWrite/";
    const main = try std.Io.Dir.cwd().readFileAlloc(testing.io, dir ++ "Main.beni", arena, .limited(1 << 20));
    const notes = try std.Io.Dir.cwd().readFileAlloc(testing.io, dir ++ "Notes.beni", arena, .limited(1 << 20));
    for ([_][]const []const u8{ &.{"build"}, &.{ "build", "--release" } }) |base| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try w.write("beni.json", inline_manifest);
        try w.write("src/Notes.beni", notes);
        try w.write("src/Main.beni", main);
        const oracle = try run(&w, arena, base, &.{ "--no-cache", "--out=out-oracle" });
        try testing.expectEqual(@as(u8, 0), oracle.result.exit_code);
        const cold = try run(&w, arena, base, &.{ "--cache-dir=cache", "--out=out-cold" });
        try expectSame(&w, arena, oracle, "out-oracle", cold, "out-cold");
        const warm = try run(&w, arena, base, &.{ "--cache-dir=cache", "--out=out-warm" });
        try expectSame(&w, arena, oracle, "out-oracle", warm, "out-warm");
        try testing.expectEqual(warm.counters.modules, warm.counters.hits + warm.counters.embedded);
        // `Notes` is walked again, and `Main` with it: each comes from a
        // walk, against the blocks of core and the platform.
        try w.write("src/Notes.beni", try std.mem.concat(arena, u8, &.{ notes, "\n-- walked again\n" }));
        const oracle2 = try run(&w, arena, base, &.{ "--no-cache", "--out=out-oracle2" });
        const edited = try run(&w, arena, base, &.{ "--cache-dir=cache", "--out=out-edited" });
        try expectSame(&w, arena, oracle2, "out-oracle2", edited, "out-edited");
    }
}

/// Recompute an entry's body hash (`cache/entry_bytes.zig`: SipHash128(1,3)
/// with a zero key over everything after the 56-byte header), so a test that
/// damages a block is refused by the block's own digest and not by the hash.
fn resealEntry(bytes: []u8) void {
    var digest: [16]u8 = undefined;
    std.hash.SipHash128(1, 3).create(&digest, bytes[56..], &@as([16]u8, @splat(0)));
    @memcpy(bytes[40..56], &digest);
}

test "the checked core under the ownership checker: a cold build installs core and the platform and writes what a build that walks them writes" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // The checked core holds each embedded module's entry, with the
    // checker's block under the key an enforcing run computes (`ownership-kernel.md` §7.1,
    // *The checked core*). A core read with `--core-root` reads no row, of
    // core or of the platform, so that build checks and walks each module:
    // it is the oracle. Two runs, each with no cache directory: a program on
    // `node`, whose build walks no ownership, and a page of `browser-inline`,
    // whose build enforces.
    const Case = struct { manifest: []const u8, base: []const []const u8 };
    const cases = [_]Case{
        .{ .manifest = manifest, .base = &.{"build"} },
        .{ .manifest = inline_manifest, .base = &.{"build"} },
    };
    for (cases) |case| {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try w.copyTreeInto("core", "mycore", "_");
        try w.write("beni.json", case.manifest);
        if (case.manifest.ptr == inline_manifest.ptr) {
            try w.write("src/Step.beni", inline_step);
            try w.write("src/Main.beni", try inlineMain(arena, ""));
        } else {
            try w.write("src/Util.beni", util_fresh);
            try w.write("src/Main.beni", main_source);
        }
        const walked = try run(&w, arena, case.base, &.{ "--no-cache", "--no-source-maps", "--core-root=mycore", "--out=out-walked" });
        const packed_run = try run(&w, arena, case.base, &.{ "--no-cache", "--no-source-maps", "--out=out-packed" });
        try testing.expectEqual(@as(u8, 0), walked.result.exit_code);
        try expectSame(&w, arena, walked, "out-walked", packed_run, "out-packed");
        // The oracle walked each module; the build with the checked core
        // walked the two modules of the project and installed every other.
        try testing.expectEqual(@as(u64, 0), walked.counters.embedded);
        try testing.expectEqual(walked.counters.modules, walked.counters.checked);
        try testing.expectEqual(walked.counters.modules, packed_run.counters.modules);
        try testing.expectEqual(@as(u64, 2), packed_run.counters.checked);
        try testing.expectEqual(packed_run.counters.modules - 2, packed_run.counters.embedded);
    }
}

/// Whether a build's text diagnostics hold an ownership refusal: the title
/// of `list_still_used` and of `record_still_used`.
fn refusal(stderr: []const u8) bool {
    return std.mem.indexOf(u8, stderr, "CHANGED WHILE STILL IN USE") != null;
}
