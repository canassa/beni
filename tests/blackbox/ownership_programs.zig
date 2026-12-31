//! The programs of the ownership checks whose claim is a bound on time.
//!
//! Each one is checked twice. `check_test.zig` asserts its verdict in the
//! gates, under the 120-second hang guard only. `perf_test.zig` asserts
//! that it ends within a bound of CPU time on the ReleaseFast compiler
//! (`zorg build test-perf`), where a bound on time belongs (CLAUDE.md,
//! *Every test has a 120-second wall-clock hang guard*). Before, the gates
//! gave each of them 10 s of wall time on the ReleaseSafe compiler, and on
//! a loaded runner they used half of it or more (#2737, #3064).
//!
//! A generator writes its files into a `World` and returns the arguments of
//! `beni` that check them. Every check is `--no-cache`.

const std = @import("std");
const world = @import("world.zig");
const World = world.World;

/// The flags of every check here.
pub const own: []const []const u8 = &.{ "--records-in-place", "--no-cache", "--platform=node" };

/// What a check must answer: accepted, or refused with a text in its
/// diagnostics.
pub const Verdict = union(enum) {
    accepted,
    refused: []const u8,
};

/// A program, the paths of `beni check` after `own`, and its verdict.
pub const Program = struct {
    /// For a message.
    name: []const u8,
    /// The source files after `own`; relative to the world's directory.
    files: []const []const u8,
    verdict: Verdict,
};

/// The text of the limit of one declaration's walk: the budget that it
/// earns, below `max_walk_steps` (kernel §8, amended 2026-12-31).
pub const step_limit = "units of work (what the declaration";

/// A sweep's program: its directory under `bench/ownership-sweeps/`, and
/// whether its limit is an error.
pub const SweepLimit = struct { dir: []const u8, refused: bool };

/// The sweeps' programs whose walks reach the budget of their declaration
/// (research report 129 §10, report 138; what it earns, since
/// `max_walk_steps` is 2²⁷). The limit is an
/// error only in a module that writes (kernel §8, amended 2026-12-23):
/// `locals-after-limit.dead` writes nothing, so it is accepted, as
/// `check_test.zig` asserts, and the claim is the time.
pub const sweep_limits = [_]SweepLimit{
    .{ .dir = "blind8g-faults/group-rounds-slow.dead", .refused = true },
    .{ .dir = "runtime-calls-faults/locals-after-limit.dead", .refused = false },
};

/// Copy a sweep's program into the world, as `<dir>/Main.beni`.
pub fn sweep(w: *World, limit: SweepLimit) !Program {
    const dir = limit.dir;
    const a = w.arena.allocator();
    const from = try std.fmt.allocPrint(a, "bench/ownership-sweeps/{s}/Main.beni", .{dir});
    const text = try std.Io.Dir.cwd().readFileAlloc(w.io, from, a, .limited(1 << 24));
    const name = std.fs.path.basename(dir);
    const to = try std.fmt.allocPrint(a, "{s}/Main.beni", .{name});
    try w.write(to, text);
    return .{ .name = name, .files = try a.dupe([]const u8, &.{ try std.fmt.allocPrint(a, "--root={s}", .{name}), to }), .verdict = if (limit.refused) .{ .refused = step_limit } else .accepted };
}

/// Research report 130: one module instantiates a record of 1 000 lists,
/// declared in another module, at 30 record types, with a small function
/// and its caller for each. Accepted, with no limit.
pub fn budgetModule(w: *World) !Program {
    const a = w.arena.allocator();
    var shared: std.ArrayList(u8) = .empty;
    try shared.appendSlice(a, "pub type alias B a =\n");
    for (0..1000) |i| try shared.print(a, "    a{d} : List a\n", .{i});
    try w.write("Shared.beni", shared.items);
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import Io\nimport List\nimport Node exposing (Program)\nimport Shared exposing (B)\n");
    for (0..30) |n| try main.print(a,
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
    , .{ n, n, n, n, n, n, n, n, n, n, n, n, n, n, n, n });
    try main.appendSlice(a, "\n\nmain : Program\nmain = Io.run λ⊤ → Node.done\n");
    try w.write("Main.beni", main.items);
    return .{ .name = "one budget for each module", .files = &.{ "Main.beni", "Shared.beni" }, .verdict = .accepted };
}

/// Research report 130's review: 1 000 functions `gN n = gN n` whose
/// result is nested pairs of 4 096 lists. The module's limit.
pub fn resultPairs(w: *World) !Program {
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import Io\nimport Node exposing (Program)\n\n\ntype alias T0 =\n    List Int\n");
    for (1..13) |k| try main.print(a, "\n\ntype alias T{d} =\n    T{d} × T{d}\n", .{ k, k - 1, k - 1 });
    for (0..1000) |n| try main.print(a, "\n\ng{d} : Int → T12\ng{d} n =\n    g{d} n\n", .{ n, n, n });
    try main.appendSlice(a, "\n\nmain : Program\nmain = Io.run λ⊤ → Node.done\n");
    try w.write("Main.beni", main.items);
    // The module writes nothing: its limit is no error (kernel §8, amended
    // 2026-12-23), and the claim is the time.
    return .{ .name = "the pairs of a result's locations", .files = &.{"Main.beni"}, .verdict = .accepted };
}

/// The shapes of research report 135's chains.
pub const Shape = enum { keep, fib, record, writes };

/// One chain of research report 135, and whether its walk reaches its
/// limit.
pub const Chain = struct { shape: Shape, n: usize, limit: bool };

pub const chains = [_]Chain{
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

/// Write chain `c` as `Main.beni`.
pub fn chain(w: *World, c: Chain) !Program {
    const a = w.arena.allocator();
    const tree = "import List\nimport Node exposing (Program)\nimport String\n\n\ntype Tree\n    = Node (List Int) (Maybe Tree)\n    | Leaf\n\n\n";
    const read_last = "    case t{d} of\n        Node l _ →\n            List.length (List.push l 1)\n\n        Leaf →\n            0\n";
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
    return .{
        .name = try std.fmt.allocPrint(a, "{s} {d}", .{ @tagName(c.shape), c.n }),
        .files = &.{"Main.beni"},
        .verdict = if (c.limit) .{ .refused = "limit go: the walk" } else .accepted,
    };
}

/// The review of research report 135: seventy-two chains of 400 writes,
/// each accepted alone, do more than `Check.module_cap` together.
pub fn moduleCap(w: *World) !Program {
    const a = w.arena.allocator();
    var src: std.ArrayList(u8) = .empty;
    try src.appendSlice(a, "import List\nimport Node exposing (Program)\nimport String\n");
    for (0..72) |d| {
        try src.print(a, "\n\ng{d} : Int → Int\ng{d} n =\n    l0 = [ n ]\n", .{ d, d });
        for (1..401) |k| try src.print(a, "    l{d} = List.push l{d} {d}\n", .{ k, k - 1, k });
        try src.appendSlice(a, "    List.length l400\n");
    }
    try src.appendSlice(a, "\n\nmain : Program\nmain = Node.print (String.fromInt (g0 1))\n");
    try w.write("Main.beni", src.items);
    return .{ .name = "the most for any module", .files = &.{"Main.beni"}, .verdict = .{ .refused = "took more than 134217728 units of work" } };
}

/// Research report 136: six modules, each with a literal of 3 000 tuples
/// and 30 functions `f p = p` over nested pairs of 4 096 lists. Accepted.
/// Checked at `--jobs=1`.
pub fn literals(w: *World) !Program {
    const a = w.arena.allocator();
    var files: std.ArrayList([]const u8) = .empty;
    try files.appendSlice(a, &.{ "--jobs=1", "Main.beni" });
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
        try files.append(a, name);
        try main.print(a, "import M{d}\n", .{k});
    }
    try main.appendSlice(a, "import List\nimport Node exposing (Program)\nimport String\n\n\nmain : Program\nmain = Node.print (String.fromInt (List.length M0.xs0))\n");
    try w.write("Main.beni", main.items);
    return .{ .name = "a literal earns what its walk costs", .files = files.items, .verdict = .accepted };
}

/// Research report 130 §10 and report 131: 2 000 nominal types that each
/// hold 32 of the types before them, and one function over the last.
/// Accepted.
pub fn nominalChain(w: *World) !Program {
    const a = w.arena.allocator();
    var main: std.ArrayList(u8) = .empty;
    try main.appendSlice(a, "import Io\nimport Node exposing (Program)\n\n\ntype T0\n    = T0 Int\n");
    for (1..2001) |i| {
        try main.print(a, "\n\ntype T{d}\n    = T{d}", .{ i, i });
        for (1..33) |j| try main.print(a, " T{d}", .{if (i > j) i - j else 0});
        try main.appendSlice(a, "\n");
    }
    try main.appendSlice(a, "\n\nf : T2000 → T2000\nf t =\n    t\n\n\nmain : Program\nmain =\n    Io.run λ⊤ → Node.done\n");
    try w.write("Main.beni", main.items);
    return .{ .name = "a long chain of nominal types", .files = &.{"Main.beni"}, .verdict = .accepted };
}

/// `beni check` of `p`, after `own`.
pub fn args(w: *World, p: Program) ![]const []const u8 {
    const a = w.arena.allocator();
    var list: std.ArrayList([]const u8) = .empty;
    try list.append(a, "check");
    try list.appendSlice(a, own);
    try list.appendSlice(a, p.files);
    return list.items;
}

/// Whether `r` is the verdict of `p`.
pub fn holds(p: Program, r: world.Result) bool {
    return switch (p.verdict) {
        .accepted => r.exit_code == 0 and std.mem.indexOf(u8, r.stderr, "limit") == null,
        .refused => |why| r.exit_code == 1 and std.mem.indexOf(u8, r.stderr, why) != null,
    };
}
