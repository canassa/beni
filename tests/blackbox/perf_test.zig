//! The performance scenarios that are FIXED: timing claims promoted out of
//! `pending_test.zig` once they turned green. Run only by `zorg build
//! test-perf`, on the ReleaseFast compiler `zig-out/perf/bin/beni`
//! (`BENI_EXE`), never by the three gates: rule 4 names those, and a timing
//! claim measured on the ReleaseSafe binary the gates run measures a
//! different compiler than the one its sizes were calibrated on.
//!
//! The method is `pending_test.zig`'s, so a scenario moves between the two
//! files verbatim, with one change of unit:
//!
//!   * **a ratio**, cost(2n) / cost(n) ≤ 2.5 — linear with head-room;
//!     quadratic is about 4 and cubic about 8 — because a ratio holds across
//!     machines where an absolute bound does not;
//!   * **cost is the retired user-space instructions** of the child
//!     compiler (`Perf.Unit`), every run `--jobs=1`: they repeat run to run
//!     whatever else shares the cores, so one run is a point. Where no
//!     counter opens it is the child's CPU time (user + system, `wait4`'s
//!     rusage), and each point the best of 3 runs, since a loaded machine
//!     only ever ADDS time; the wall clock only kills a run, at twice the
//!     bound.
//!
//! The scenarios judged on a ratio of counts run in several processes at
//! once (a `--jobs=1` child's count is its own work, whatever runs beside
//! it); the few judged on the wall time of a `--self-profile` event, or on a
//! small difference of two counts, which in CPU time would be load's, run
//! alone, after them (`Run`, `inShard`).
//!
//! Unlike a pending scenario, a red verdict here FAILS the step: the
//! scenario was green when it was promoted, and red is a regression.

const std = @import("std");
const world = @import("world.zig");
const abuse_support = @import("abuse_support.zig");
const ownership_programs = @import("ownership_programs.zig");
const World = world.World;
const Io = std.Io;
const testing = std.testing;

// ┌─────────────────────────────────────────────────────────────────────────┐
// │ SCENARIOS                                                               │
// └─────────────────────────────────────────────────────────────────────────┘

// `fillCtorTerms` grows the store before every constructor, so a scheme
// writer whose memo is reallocated and cleared to the store's EXACT size
// whenever the store grows is O(constructors × store). `Schemes.Writer` keeps
// its memo on epoch marks with amortised growth. ONE `pub` type with n
// constructors isolates it — a chain of n types also carries per-type work
// that the declaration-count scenario below measures. Calibration
// (ReleaseFast, CPU): the exact-size memo took 115 / 234 / 390 / 820 /
// 1 416 ms at 2 000 / 3 000 / 4 000 / 6 000 / 8 000 constructors, a ratio of
// 3.4 to 3.6 from 2 000 on; with amortised growth 2 000 / 4 000 / 8 000 /
// 16 000 / 32 000 take 9 / 13 / 18 / 30 / 54 ms, 1.4 to 1.8. n = 4 000.
test "interface writing is linear in the number of constructors" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("C.beni", try bigType(s.arena(), 4_000));
    try s.w.write("C2.beni", try bigType(s.arena(), 8_000));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const verdict = try s.ratio("C.beni", "C2.beni", 4_000);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try s.finish("interface writing per constructor", verdict);
}

// Initially unknown bare-dot receivers retain all reads until the owning
// boundary. Each local binding used to revisit the accumulated pending rows.
// A single receiver with twice as many reads must cost linearly, even when
// no annotation can decide it early (issue #131).
test "pending field reads scale linearly per receiver" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Fields.beni", try pendingFields(s.arena(), 4_000));
    try s.w.write("Fields2.beni", try pendingFields(s.arena(), 8_000));
    const verdict = try s.ratio("Fields.beni", "Fields2.beni", 4_000);
    try s.finish("pending field reads per receiver", verdict);
}

// A read of a field that is not a leaf — a record in a record — built a
// temporary open record, bound its extension to a fresh copy of the rest of
// the receiver's row and merged a third row back into it, so one read of a
// record of n fields cost O(n), and reading each of them O(n²) (issue #795).
// It now unifies the result with the field directly (checker-v2.md,
// *Deferred field-read optimisation*, amended 2026-10-22). Calibration
// (ReleaseFast, instructions): the copying reads 255M / 996M / 4 452M at
// 500 / 1 000 / 2 000 fields, a ratio of 3.9 and 4.5; the direct ones 23M /
// 34M / 57M, 1.5 and 1.7. n = 1 000.
test "reading every field of a wide record of records is linear in its width" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Wide.beni", try wideReads(s.arena(), 1_000));
    try s.w.write("Wide2.beni", try wideReads(s.arena(), 2_000));
    const verdict = try s.ratio("Wide.beni", "Wide2.beni", 1_000);
    try s.finish("field reads of a wide record of records", verdict);
}

/// `type alias Wide` of `count` fields `fi : { a : Int }`, and one function
/// reading each of them: `[ m.f0.a, m.f1.a, … ]`.
fn wideReads(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias Wide =\n");
    for (0..count) |i| try out.print(arena, "    f{d} : {{ a : Int }}\n", .{i});
    try out.appendSlice(arena, "\n\ntotal : Wide → List Int\ntotal m =\n    [ m.f0.a\n");
    for (1..count) |i| try out.print(arena, "    , m.f{d}.a\n", .{i});
    try out.appendSlice(arena, "    ]\n");
    return out.toOwnedSlice(arena);
}

// The same quadratic where the type wanted is known before the read, as a
// call's argument is once its callee is: only a read into a plain variable
// took the direct path, so `List.length m.f1` over a record of n fields still
// copied the row, and so did a call of a field, `m.f1 1` (issue #2759; 14
// functions over 2 000 fields took 3.1 GB). Calibration (ReleaseFast,
// instructions) at 500 / 1 000 / 2 000 fields: the copying reads 154M /
// 493M / 1 842M, a ratio of 3.2 and 3.7, and the direct ones 51M / 85M /
// 163M, 1.7 and 1.9; the copying calls 152M / 485M / 1 820M, 3.2 and 3.8,
// and the direct ones 54M / 96M / 207M, 1.8 and 2.2. n = 1 000.
test "reading every field of a wide record where the type is known is linear in its width" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Known.beni", try wideUses(s.arena(), 1_000, "List Int", "List.length m.f{d}"));
    try s.w.write("Known2.beni", try wideUses(s.arena(), 2_000, "List Int", "List.length m.f{d}"));
    const verdict = try s.ratio("Known.beni", "Known2.beni", 1_000);
    try s.finish("field reads of a wide record at a known type", verdict);
}

test "calling every field of a wide record is linear in its width" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Called.beni", try wideUses(s.arena(), 1_000, "Int → Int", "m.f{d} 1"));
    try s.w.write("Called2.beni", try wideUses(s.arena(), 2_000, "Int → Int", "m.f{d} 1"));
    const verdict = try s.ratio("Called.beni", "Called2.beni", 1_000);
    try s.finish("calls of a wide record's fields", verdict);
}

/// `type alias Wide` of `count` fields `fi : field`, and one function whose
/// list holds `use` of each.
fn wideUses(arena: std.mem.Allocator, count: usize, field: []const u8, comptime use: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias Wide =\n");
    for (0..count) |i| try out.print(arena, "    f{d} : {s}\n", .{ i, field });
    try out.appendSlice(arena, "\n\ntotal : Wide → List Int\ntotal m =\n    [ ");
    for (0..count) |i| {
        if (i != 0) try out.appendSlice(arena, "    , ");
        try out.print(arena, use ++ "\n", .{i});
    }
    try out.appendSlice(arena, "    ]\n");
    return out.toOwnedSlice(arena);
}

fn pendingFields(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub project r =\n");
    for (0..count) |i| try out.print(arena, "    v{d} = r.a\n", .{i});
    try out.appendSlice(arena, "    r.a\n");
    return out.toOwnedSlice(arena);
}

/// `pub type Big = C0 Int | C1 Int | … ` with `count` constructors.
fn bigType(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub type Big\n    = C0 Int\n");
    for (1..count) |i| try out.print(arena, "    | C{d} Int\n", .{i});
    return out.items;
}

// Obligation rows riding on ONE variable. Every `${p}` and `p.0` attaches a
// row to `p`; joining `p`'s whole set, and lowering every row on it, at each
// attach and each merge with a fresh variable would be O(rows²) (8 000 `${p}`
// took 31 s that way, where a linear checker takes 0.15 s).
test "obligation rows on one variable cost linear time" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("R.beni", try rowsOnOne(s.arena(), 2_000));
    try s.w.write("R2.beni", try rowsOnOne(s.arena(), 4_000));
    const verdict = try s.ratioWith("R.beni", "R2.beni", 2_000, &.{});
    try s.finish("obligation rows on one variable", verdict);
}

/// `pub f p = "${p}…" ++ …` and `pub g q = ( [ q.0, … ], snd q )`, `n` of
/// each (a declaration holds fewer than 4 096 list elements: the parser's
/// nesting bound).
fn rowsOnOne(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "snd : Int × Int → Int\nsnd ( _, b ) =\n    b\n\n\npub f p =\n    \"");
    for (0..n) |_| try out.appendSlice(arena, "${p}");
    try out.appendSlice(arena, "\" ++ String.fromInt p\n\n\npub g q =\n    ( [ q.0");
    for (1..n) |_| try out.appendSlice(arena, ", q.0");
    try out.appendSlice(arena, " ]\n    , snd q\n    )\n");
    return out.items;
}

// A chain of merges of variables that each carry rows. `[ p1, …, pn, … ]`
// merges a set of i rows into one of 1, n times; copying both sets and
// re-lowering every row of the survivor at every merge would be
// O(rows × merges).
test "merging variables that carry obligation rows is linear" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("M.beni", try mergeChain(s.arena(), 2_000));
    try s.w.write("M2.beni", try mergeChain(s.arena(), 4_000));
    const verdict = try s.ratioWith("M.beni", "M2.beni", 2_000, &.{});
    try s.finish("merging variables that carry rows", verdict);
}

/// `pub f x1 … xn = ( [ "${x1}", … ], [ x1, …, xn, 1 ] )`.
fn mergeChain(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub f");
    for (1..n + 1) |i| try out.print(arena, " x{d}", .{i});
    try out.appendSlice(arena, " =\n    ( [ \"${x1}\"");
    for (2..n + 1) |i| try out.print(arena, ", \"${{x{d}}}\"", .{i});
    try out.appendSlice(arena, " ], [ x1");
    for (2..n + 1) |i| try out.print(arena, ", x{d}", .{i});
    try out.appendSlice(arena, ", 1 ] )\n");
    return out.items;
}

// §8.1 step 3 must not scan every open `?` of the module at every boundary,
// or a declaration of n `let` bindings each holding an undecided `u?` costs
// O(n²). Step 3 reads the frame's own list, and a row that escaped moves
// down once.
test "the `?` default step is linear in the open `?`s and the boundaries" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("D.beni", try openTries(s.arena(), 1_500));
    try s.w.write("D2.beni", try openTries(s.arena(), 3_000));
    const verdict = try s.ratioWith("D.beni", "D2.beni", 1_500, &.{});
    try s.finish("the ? default step", verdict);
}

/// `pub f u =` a block of `a1 = u?` … `an = u?`, then `Ok [ a1, …, an ]`.
fn openTries(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub f u =\n");
    for (1..n + 1) |i| try out.print(arena, "    a{d} =\n        u?\n\n", .{i});
    try out.appendSlice(arena, "    Ok [ a1");
    for (2..n + 1) |i| try out.print(arena, ", a{d}", .{i});
    try out.appendSlice(arena, " ]\n");
    return out.items;
}

// `( y, y ) == y` makes the receiver cyclic. The eager drain runs the
// resolver's cycle-safe derivability walk right after the node that closes
// the cycle (checker-v2.md §9.5), so it is ONE `infinite_type` at the `==`
// and the check ends: under 10 ms (ReleaseFast, CPU), where a checker without
// that walk never finishes. The bound is 500 ms.
test "a cyclic receiver in a `let` reports infinite_type within 500 ms" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Cyclic.beni",
        \\f : Int → Int
        \\f z =
        \\    k y =
        \\        ( y, y ) == y
        \\    z
        \\
    );
    const verdict = try s.bounded(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "Cyclic.beni" }, 500, "infinite_type");
    try s.finish("a cyclic receiver", verdict);
}

// `abuse_test.zig`'s recursive aliases (`A = A × A`, and `A` met again
// through `B`) are one RECURSIVE ALIAS each. The builder refuses an alias met
// inside its own expansion and reads one already expanded as one variable,
// so nothing doubles per level: the check takes milliseconds. Without both
// it does not finish. The gates bounded it at 3 s of wall time until #2272;
// here it is 3 s of CPU time.
test "a recursive alias in an annotation is refused within 3 s" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    for (abuse_support.recursive_alias_sources) |source| {
        try s.w.write("Main.beni", source);
        const verdict = try s.bounded(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "Main.beni" }, 3_000, "recursive_alias");
        try s.finish("a recursive alias", verdict);
    }
}

// `abuse_test.zig`'s case over a 2 000-constructor type: every constructor,
// all but the last (one `missing_patterns`), one redundant branch more (one
// `redundant_pattern`), and literal arguments with a default. A constructor
// with arguments is a key of the lookup table, so none of the four
// specialises the whole matrix per branch. The gates bounded each at 20 s
// of wall time until #2272; here it is 20 s of CPU time.
test "a case over 2 000 constructors is checked within 20 s in every variant" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    for (std.enums.values(abuse_support.WideCaseVariant)) |variant| {
        try s.w.write("Main.beni", try abuse_support.wideCaseSource(s.arena(), variant, 2_000));
        const code: ?[]const u8 = switch (variant) {
            .every, .literals_then_default => null,
            .missing_last => "missing_patterns",
            .redundant => "redundant_pattern",
        };
        const id = try std.fmt.allocPrint(s.arena(), "a 2 000-constructor case, {t}", .{variant});
        const verdict = try s.bounded(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "Main.beni" }, 20_000, code);
        try s.finish(id, verdict);
    }
}

// n declarations, each comparing its own nominal type with `==`. The checker
// finds a method by P3's index (one binary search), not a scan of the
// declarations, and keeps no site lists. Its control (`x == x` on an `Int`)
// is linear too — nothing re-settles capabilities per group — so the
// scenario is the plain ratio of the nominal program. Calibration
// (ReleaseFast, CPU): the module's `check` event is 34 / 69 / 136 ms at
// 8 000 / 16 000 / 32 000 declarations, and the control 23 / 46 / 93 ms, so n
// = 8 000 keeps the build clear of start-up.
test "nominal dispatch is linear in the number of declarations" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const nominal = "type T{d}\n    = T{d} Int\n\n\nf{d} : Int → Bool\nf{d} x =\n    T{d} x == T{d} x\n\n\n";
    try s.w.write("E.beni", try generate(s.arena(), 8_000, nominal, 6));
    try s.w.write("E2.beni", try generate(s.arena(), 16_000, nominal, 6));
    const verdict = try s.ratioWith("E.beni", "E2.beni", 8_000, &.{});
    try s.finish("nominal dispatch per declaration", verdict);
}

// A module of `n` schemas. Settling every endpoint's properties after every
// group holding a schema, each settle over the whole module, is cubic. The
// checker settles them when they are next READ, if a schema group finished
// since (`Solve.settleSchemas`) — never after each group — so a module that
// compares nothing settles twice in all. (ReleaseFast, CPU) 300 / 600
// schemas take 13 / 25 ms (ratio 1.9), where settling after every group
// took 295 ms and over 737.
test "schema property settling is linear in the number of schemas" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("S.beni", try generate(s.arena(), 300, "pub schema S{d} = Int\n\n\n", 1));
    try s.w.write("S2.beni", try generate(s.arena(), 600, "pub schema S{d} = Int\n\n\n", 1));
    const verdict = try s.ratioWith("S.beni", "S2.beni", 300, &.{});
    try s.finish("schema property settling", verdict);
}

// n declarations, each a `type` and a function comparing two `Int`s.
// Capability settling per module and after every method group, and an eager
// derivation block, made this super-linear; the checker settles nothing, and
// computes each type's derived contexts once, by a unit's fixpoint, in P5
// (checker-v2.md §11.2). (ReleaseFast, CPU) 6 000 / 12 000 take 64 / 121 ms
// (ratio 1.9), where the settling checker took 206 / 744. The module's
// `check` event is 44 / 87 ms, `solve` and `constrain` 8 / 15 ms each — all
// linear — and `dep_digest` is too small to show. The cache store's share is
// the next scenario's.
test "checking is linear in the number of declarations" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const control = "type T{d}\n    = T{d} Int\n\n\nf{d} : Int → Bool\nf{d} x =\n    x == x\n\n\n";
    try s.w.write("X.beni", try generate(s.arena(), 6_000, control, 4));
    try s.w.write("X2.beni", try generate(s.arena(), 12_000, control, 4));
    const verdict = try s.ratioWith("X.beni", "X2.beni", 6_000, &.{});
    try s.finish("checking per declaration", verdict);
}

// Writing a module's cache entry must not search the dispatch sidecar's
// `type_refs` table linearly once per derived row's shape
// (`dispatch_bytes.Writer.typeRef`), or a module of n types writes its entry
// in O(n²). The two reference tables are indexed by a hash map, in
// first-occurrence order. The previous scenario's program, with a fresh
// cache directory per run, timing the `cache_store` event. Calibration
// (ReleaseFast, wall time of the event): a linear search took 20 / 72 ms at
// 6 000 / 12 000 (ratio 3.6); the index 4.4 / 8.1 ms (1.8). n = 12 000, so
// the event is long enough to time.
test "writing a module's cache entry is linear in its types" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    const control = "type T{d}\n    = T{d} Int\n\n\nf{d} : Int → Bool\nf{d} x =\n    x == x\n\n\n";
    try s.w.write("X.beni", try generate(s.arena(), 12_000, control, 4));
    try s.w.write("X2.beni", try generate(s.arena(), 24_000, control, 4));
    try s.finish("writing a cache entry", try s.storeRatio("X.beni", "X2.beni", 12_000));
}

// `==` on a value whose type is a DAG — `f x = ( x, [ x ] )` applied n deep —
// must cost its n distinct nodes, not its 2^n leaves. The derivability
// verdict walks each `(node, method)` pair once, and a wanted on a receiver
// already given a DERIVED answer for the same method is an alias of it
// (checker-v2.md §9). Calibration (ReleaseFast, CPU): depth 9 / 18 / 36 / 72
// all under 10 ms; a checker walking the tree takes 190 ms at 18.
test "== on a value whose type is a doubling DAG is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("N9.beni", try nestedPair(s.arena(), 9));
    try s.w.write("N18.beni", try nestedPair(s.arena(), 18));
    const verdict = try s.ratioWith("N9.beni", "N18.beni", 9, &.{});
    try s.finish("== on a doubling DAG", verdict);
}

// The same doubling DAG, BUILT. P6 writes each distinct answer of a site once
// (checker-v2.md §13.1), and `Lower` binds a shared evidence closure to a
// `const` once and reads it by name, so the emitted JavaScript — and the time
// to write it — is linear in the depth. Expanding every shared term at every
// use writes 487 KB of JavaScript at depth 12 and 144 MB at 20 (×4 every two
// levels). Calibration (ReleaseFast, CPU): depth 9 / 18 build in 6 / 11 ms;
// with the binding off, 8 / 873 ms (ratio 109).
test "building == on a value whose type is a doubling DAG is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("N9.beni", try nestedPairApp(s.arena(), 9));
    try s.w.write("N18.beni", try nestedPairApp(s.arena(), 18));
    const build: []const []const u8 = &.{ "build", "--no-cache", "--jobs=1", "--diagnostics=json", "--platform=node", "--out=out" };
    const verdict = try s.ratioOf(build, "N9.beni", "N18.beni", 9, &.{});
    try s.finish("building == on a doubling DAG", verdict);
}

// The same doubling DAG with both halves ONE type, `( x, x )` per level, so
// every level of the table is one shared term named twice.
// `Lower.derivedBodiesExist` — the re-check that every derived body a site
// names exists, which the build runs before lowering it — and
// `dump --stage=dispatch` each judge a shared term once (`readTable`, and
// labels in the dump); walked as a tree, it is 2^depth visits. Calibration
// (ReleaseFast, CPU, this generator): walked as a tree, `build` takes 21 / 57
// / 196 ms at depth 20 / 22 / 24, ×4 every two levels, so depth 32 is about
// 50 s; judged once, depth 32 / 64 build in 8 / 9 ms and dump in 22 / 22 ms,
// the process floor.
test "building and dumping == on a doubling DAG of one shared term is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("D32.beni", try sharedPairApp(s.arena(), 32));
    try s.w.write("D64.beni", try sharedPairApp(s.arena(), 64));
    const build: []const []const u8 = &.{ "build", "--no-cache", "--jobs=1", "--diagnostics=json", "--platform=node", "--out=out" };
    try s.finish("building a DAG of one shared term", try s.ratioOf(build, "D32.beni", "D64.beni", 32, &.{}));
    const dump: []const []const u8 = &.{ "dump", "--stage=dispatch", "--platform=node" };
    try s.finish("dumping a DAG of one shared term", try s.ratioOf(dump, "D32.beni", "D64.beni", 32, &.{}));
}

/// `d1 x = ( x, x )`, `dk x = d1 (d(k-1) x)` to `depth`, and a `main` that
/// compares two values of the deepest: a type `depth` levels deep whose two
/// halves are one type at every level.
fn sharedPairApp(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Node exposing (Program)\n\n\nd1 x =\n    ( x, x )\n\n\n");
    for (2..depth + 1) |k| try out.print(arena, "d{d} x =\n    d1 (d{d} x)\n\n\n", .{ k, k - 1 });
    try out.print(arena, "main : Program\nmain =\n    Node.print (if d{d} 1 == d{d} 2 then \"T\" else \"F\")\n", .{ depth, depth });
    return out.items;
}

// A static page whose model is an n-long chain `v_k = if c then v_(k-1)
// else { a = k }`, BUILT for the browser platform. The DOM root proof of
// #2026, on the deleted `workers-hostfree` branch, ran with no site cap and
// kept that for the final solve, so this page cost 1.6 / 7.1 / 44 s at 8 000
// / 16 000 / 32 000 links, a ratio of 4.4 and 6.2 (issue #2089). That proof
// never reached master; the scenario guards the build when a root proof
// lands. Calibration (ReleaseFast, wall, master 9d5a878494): 4 000 / 8 000
// / 16 000 / 32 000 links build in 45 / 75 / 141 / 258 ms. n = 8 000.
test "building a static page whose model is a long conditional chain is linear in its length" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Chain.beni", try staticPageChain(s.arena(), 8_000));
    try s.w.write("Chain2.beni", try staticPageChain(s.arena(), 16_000));
    const build: []const []const u8 = &.{ "build", "--no-cache", "--jobs=1", "--diagnostics=json", "--platform=browser", "--out=out" };
    try s.finish("building a static page over a conditional chain", try s.ratioOf(build, "Chain.beni", "Chain2.beni", 8_000, &.{}));
}

// A `browser-inline` page that shows a tree of pieces `copies` times: the
// pieces of `perf/shown-pieces/` (blind round S's generated page, #3236),
// each of which branches at its top and shows other modules' pieces and its
// own helpers in each arm and in `For` rows, with list-valued `let`s passed
// on. The write-set pass gives each `For` and each row hole per call path,
// and the emitter's row edits scanned every hole of the page for each `For`
// and each key, so the build was quadratic in the holes the tree shows: 1.1 /
// 5.1 / 22 s at 1 / 2 / 4 copies. It reads each `For`'s own holes, once
// (`DirectLists.in_list`). Calibration (ReleaseFast, wall, azathoth): after,
// 267 / 425 / 787 ms. n = 1 copy against 2.
test "building a page that shows a tree of pieces is linear in the copies it shows" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const modules = .{ "Types", "M1", "M2", "M3", "M4", "M5", "M6", "Shown" };
    var files: std.ArrayList([]const u8) = .empty;
    inline for (modules) |name| {
        try s.w.write(name ++ ".beni", @embedFile("perf/shown-pieces/" ++ name ++ ".beni"));
        try files.append(s.arena(), name ++ ".beni");
    }
    try s.w.write("One.beni", try shownPiecesEntry(s.arena(), 1));
    try s.w.write("Two.beni", try shownPiecesEntry(s.arena(), 2));
    const build: []const []const u8 = &.{ "build", "--no-cache", "--jobs=1", "--diagnostics=json", "--platform=browser-inline", "--out=out" };
    try s.finish("building a page that shows a tree of pieces", try s.ratioOf(build, "One.beni", "Two.beni", 1, files.items));
}

// `browser-inline` pages of n sites of one kind, BUILT (#3250, #3251): n
// eager `if`s whose arms log (`armsPage`), n `For`s in arms hidden at
// load whose rows may throw (`hiddenArmRowsPage`), and a helper whose
// handler reads a `Debug.log` `let`, shown n times (`handlerLetPage`).
// Each site's facts are its own, so the emitter's work is linear in the
// sites. Calibration (ReleaseFast, instructions, azathoth, 2026-12-27):
// before the fix the ratios were 6.82 (arms, 1 446 M at n=200), 5.61
// (hidden rows, 716 M at n=200) and 5.45 (handler lets, 491 M at n=250);
// after it 1.81, 1.79 and 1.91 at 240 M, 259 M and 197 M.
test "building a page of eager arms that log is linear in its arms" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Arms.beni", try inlineSites(s.arena(), .arms, 200));
    try s.w.write("Arms2.beni", try inlineSites(s.arena(), .arms, 400));
    try s.finish("building a page of eager arms that log", try s.ratioOf(inline_build, "Arms.beni", "Arms2.beni", 200, &.{}));
}

test "building a page of Fors in hidden arms whose rows may throw is linear in its Fors" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Hidden.beni", try inlineSites(s.arena(), .hidden, 200));
    try s.w.write("Hidden2.beni", try inlineSites(s.arena(), .hidden, 400));
    try s.finish("building a page of Fors in hidden arms", try s.ratioOf(inline_build, "Hidden.beni", "Hidden2.beni", 200, &.{}));
}

test "building a page that shows a helper with a handler-read logging let is linear in its calls" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Panels.beni", try inlineSites(s.arena(), .handler, 250));
    try s.w.write("Panels2.beni", try inlineSites(s.arena(), .handler, 500));
    try s.finish("building a page of helpers with a kept let", try s.ratioOf(inline_build, "Panels.beni", "Panels2.beni", 250, &.{}));
}

// A `browser-inline` page of n arms, each `{if model.on > 0 then plain
// (model.a + i) else <i>i</i>}` with `plain k = <span>{String.fromInt k}</span>`,
// BUILT under `--release` (#3268, found by blind round U). Each arm makes a
// row function `() => { const n = t.cloneNode(true); const row = { n: n };
// return row; }` in `main`, one top-level statement, and the specialiser's
// constructor folding writes each `return row` as `return { n: … }`. After
// each list it folded, the statement's name scan was thrown away and the
// next fold walked the whole statement again, and each fold made two tables
// as long as the module's names, which every fold grows: time and memory
// grew with n² (blind round U: 3.3 GB at n = 400, 11.8 GB and 41 s at 800).
// The scan is now brought up to date by the statements a fold replaced, as
// scalar replacement's is (`Spec.retract`, `extend`), the fold's tables are
// one pool (`Spec.foldTables`), and a summary of a summary's var folds the
// sites it holds rather than linking one summary per site's field
// (`Pts.linksAcross`). Both instructions and peak memory are judged.
// Calibration (ReleaseFast, azathoth, 2026-12-27): before, 815 M instructions
// at n = 100 and the 2n run killed at 1 s of wall time on 3 of 3 runs (blind
// round U's page: 228 MB and 856 MB of peak memory at 100 and 200); after,
// 242 M / 429 M instructions, a ratio of 1.76, and 35 / 53 MB, 1.49.
test "a release page of arms that call a helper builds in time and memory linear in its arms" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Helper.beni", try inlineSites(s.arena(), .helper_arms, 100));
    try s.w.write("Helper2.beni", try inlineSites(s.arena(), .helper_arms, 200));
    const release = inline_build ++ [_][]const u8{"--release"};
    try s.finish("a release page of arms that call a helper", try s.ratioOf(release, "Helper.beni", "Helper2.beni", 100, &.{}));
    try s.finish("the memory of a release page of arms that call a helper", try s.memoryRatio(release, "Helper.beni", "Helper2.beni", 100));
}

// `browser-inline` pages of n calls of view helpers, BUILT in development
// (#3280, found by blind round V): `{cell model i}` n times, and a tree of
// helpers five deep, each calling the next three times, from n holes. Each
// call is a context of the page's one binding function, and the build
// asked of each call, or each hole, something it answered by a scan of all
// of them: the emitter filtered the function's writes for each context
// (`functionReads`, `writeFunction`) and a prepared function walked every
// context of the page (`writePrepared`); `Lower` scanned every hole for a
// parameter's read and an argument's slot (`markupParamRead`,
// `markupArgSlot`) and every edge and argument of the pass for a hole's
// facts (`directHole`); `MarkupTree` asked the lowering of each hole
// whether it is evaluated once, which walked the root again
// (`evaluatesHoleOnce`); write sets scanned a hole's siblings for its
// neighbours (`walkMarkup`). Each is an index, a memo or a neighbour read
// now. Calibration (ReleaseFast, instructions, azathoth, 2026-12-28):
// before, 6 915 M / 25 838 M at 4 000 / 8 000 calls of `cell`, a ratio of
// 3.73, and 869 M / 2 405 M at 30 / 60 calls of the tree, 2.76; after,
// 909 M / 1 768 M, 1.94, peak memory 102 / 193 MB, 1.88, and 459 M /
// 839 M, 1.82, peak memory 56 / 96 MB, 1.72.
test "building a page of n calls of one view helper is linear in n" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Flat.beni", try helperPage(s.arena(), .flat, 4_000));
    try s.w.write("Flat2.beni", try helperPage(s.arena(), .flat, 8_000));
    try s.finish("building a page of calls of one view helper", try s.ratioOf(inline_build, "Flat.beni", "Flat2.beni", 4_000, &.{}));
    try s.finish("the memory of a page of calls of one view helper", try s.memoryRatio(inline_build, "Flat.beni", "Flat2.beni", 4_000));
}

test "building a page of n calls of a tree of view helpers is linear in n" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Tree.beni", try helperPage(s.arena(), .tree, 30));
    try s.w.write("Tree2.beni", try helperPage(s.arena(), .tree, 60));
    try s.finish("building a page of calls of a tree of view helpers", try s.ratioOf(inline_build, "Tree.beni", "Tree2.beni", 30, &.{}));
    try s.finish("the memory of a page of calls of a tree of view helpers", try s.memoryRatio(inline_build, "Tree.beni", "Tree2.beni", 30));
}

/// A `browser-inline` page whose `view` shows `n` calls of a view helper:
/// `cell`, one element, or `h0`, the top of a tree of helpers five deep
/// in which each calls the next three times.
fn helperPage(arena: std.mem.Allocator, kind: enum { flat, tree }, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena,
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Inc
        \\
        \\
        \\type alias Sub =
        \\    p : Int
        \\    q : Int
        \\
        \\
        \\type alias Model =
        \\    a : Int
        \\    sub : Sub
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Inc →
        \\            s = model.sub
        \\            { model | a = model.a + 1, sub = { s | p = s.p + 1 } }
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → { a = 0, sub = { p = 0, q = 1 } }, update = update, view = view }
        \\
        \\
        \\cell : Model, Int → Html Msg
        \\cell m k =
        \\    <p>{m.a + k}</p>
        \\
        \\
        \\h4 : Model, Sub, Int → Html Msg
        \\h4 m s k =
        \\    <span>{s.q + k}</span>
        \\
        \\
    );
    for (0..4) |j| try out.print(arena,
        \\h{d} : Model, Sub, Int → Html Msg
        \\h{d} m s k =
        \\    <span>{{s.p + k}}{{h{d} m s (k + 1)}}{{h{d} m m.sub k}}<b>{{h{d} m s 0}}</b></span>
        \\
        \\
        \\
    , .{ j, j, j + 1, j + 1, j + 1 });
    try out.appendSlice(arena,
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <button id="inc" onClick={Inc}>inc</button>
        \\
    );
    for (0..n) |i| switch (kind) {
        .flat => try out.print(arena, "        {{cell model {d}}}\n", .{i}),
        .tree => try out.print(arena, "        {{h0 model model.sub {d}}}\n", .{i}),
    };
    try out.appendSlice(arena, "    </main>\n");
    return out.items;
}

// `browser-inline` pages that show a tree of pieces: module `S{i}`'s
// piece shows `S{i+1}`'s `b` times with the same arguments, in one markup
// (`.tree`) or in each arm of an `if` whose other arm holds a `For`
// (`.branch`), seven or five levels deep (under the depth cap D = 8 and the
// work cap W), so the view walks b^7 or b^5 calls of pieces. The write-set
// pass walked each call, and everything after it read the facts of each
// (#3240): about 380 000 hole facts for a 489-line generated page. Two calls
// with the same arguments, but for the names of their roots, give the same
// facts, and the pass now walks one and shares its facts with the others
// (write-sets.md, amended 2026-12-27, *two calls that give the same facts*),
// so the walk is linear in b. Both builds hold both trees (b = 3 and b = 6),
// so they check the same code. Calibration (ReleaseFast, instructions,
// azathoth, 2026-12-27): before the change, the tree's ratio was 19.98 and
// the branches' 7.29; after it, 1.01 and 1.02.
test "building a page that shows a tree of pieces is linear in its width" {
    try pieceTree(.tree, "building a page that shows a tree of pieces, by width");
}

test "building a page whose pieces branch to other pieces is linear in its width" {
    try pieceTree(.branch, "building a page whose pieces branch to other pieces, by width");
}

fn pieceTree(comptime shape: enum { tree, branch }, id: []const u8) !void {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const levels = if (shape == .tree) 7 else 5;
    const n = 3;
    var files: std.ArrayList([]const u8) = .empty;
    try s.w.write("Types.beni",
        \\import List
        \\
        \\
        \\pub type Msg
        \\    = IncA
        \\    | PushX
        \\
        \\
        \\pub type alias Model =
        \\    a : Int
        \\    xs : List Int
        \\
        \\
        \\pub update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        IncA →
        \\            { model | a = model.a + 1 }
        \\
        \\        PushX →
        \\            { model | xs = List.push model.xs (List.length model.xs) }
        \\
    );
    try files.append(s.arena(), "Types.beni");
    for ([_][]const u8{ "S", "L" }, [_]usize{ n, 2 * n }) |tree, b| for (1..levels + 1) |i| {
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(s.arena(), "import Html exposing (Html)\nimport String\nimport Types exposing (Msg)\n");
        if (i < levels) try out.print(s.arena(), "import {s}{d}\n", .{ tree, i + 1 });
        try out.print(s.arena(), "\n\npub p : Int, List Int → Html Msg\np k zs =\n", .{});
        var calls: std.ArrayList(u8) = .empty;
        for (0..b) |_| try calls.print(s.arena(), "<i>{{{s}{d}.p k zs}}</i>", .{ tree, i + 1 });
        if (i == levels) {
            try out.print(s.arena(), "    <b class=\"{s}{d}\">{{String.fromInt k}}</b>\n", .{ tree, i });
        } else switch (shape) {
            .tree => try out.print(s.arena(), "    <div class=\"{s}{d}\">{s}</div>\n", .{ tree, i, calls.items }),
            .branch => try out.print(s.arena(),
                \\    if k > 2 then
                \\        <div class="{s}{d}"><b>{{String.fromInt k}}</b>{s}</div>
                \\    else
                \\        <div class="{s}{d}"><ul><For each={{zs}} keyed={{False}}>{{λq → <li>{{String.fromInt q}}</li>}}</For></ul>{s}</div>
                \\
            , .{ tree, i, calls.items, tree, i, calls.items }),
        }
        const name = try std.fmt.allocPrint(s.arena(), "{s}{d}.beni", .{ tree, i });
        try s.w.write(name, out.items);
        try files.append(s.arena(), name);
    };
    for ([_][]const u8{ "Small", "Large" }, [_][]const u8{ "S", "L" }) |name, tree| {
        try s.w.write(try std.fmt.allocPrint(s.arena(), "{s}.beni", .{name}), try std.fmt.allocPrint(s.arena(),
            \\import Html exposing (Html)
            \\import Tea
            \\import {s}1
            \\import Types exposing (Model, Msg, IncA, PushX)
            \\
            \\
            \\view : Model → Html Msg
            \\view model =
            \\    <div><button onClick={{IncA}}>a</button><button onClick={{PushX}}>p</button>{{{s}1.p model.a model.xs}}</div>
            \\
            \\
            \\main : Tea.Program
            \\main = Tea.sandbox {{ init = λ⊤ → {{ a = 0, xs = [ 1, 2, 3 ] }}, update = Types.update, view = view }}
            \\
        , .{ tree, tree }));
    }
    try s.finish(id, try s.ratioOf(inline_build, "Small.beni", "Large.beni", n, files.items));
}

const inline_build: []const []const u8 = &.{ "build", "--no-cache", "--jobs=1", "--diagnostics=json", "--platform=browser-inline", "--out=out" };

/// A `browser-inline` page whose `view` is a `<main>` of `n` sites of
/// one kind, after one button.
fn inlineSites(arena: std.mem.Allocator, kind: enum { arms, hidden, handler, helper_arms }, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena,
        \\import Debug
        \\import Html exposing (Html)
        \\import List
        \\import String
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = IncA
        \\    | Push
        \\
        \\
        \\type alias Model =
        \\    a : Int
        \\    b : Int
        \\    on : Int
        \\    xs : List Int
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        IncA →
        \\            { model | a = model.a + 1, on = 1 }
        \\
        \\        Push →
        \\            { model | xs = List.push model.xs (List.length model.xs + 1) }
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, on = 0, xs = [ 1, 2 ] }, update = update, view = view }
        \\
        \\
        \\panel : Model, Int → Html Msg
        \\panel model k =
        \\    x = Debug.log "x" (model.a + k)
        \\    <div><button onClick={pick x}>b</button>{String.fromInt k}</div>
        \\
        \\
        \\pick : Int → Msg
        \\pick v = IncA
        \\
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        <button id="a" onClick={IncA}>a</button>
        \\
    );
    for (0..n) |i| switch (kind) {
        .arms => try out.print(arena, "        {{if model.a > {d} then <ul><li>{{String.fromInt (Debug.log \"r{d}\" model.a)}}</li></ul> else <i>{{String.fromInt (Debug.log \"e{d}\" model.b)}}</i>}}\n", .{ i % 3, i, i }),
        .hidden => try out.print(arena, "        {{if model.on > 0 then <ul><For each={{model.xs}}>{{λq → <li>{{String.fromInt (if model.on == 0 then Debug.todo \"hidden\" else q)}}</li>}}</For></ul> else <i>{d}</i>}}\n", .{i}),
        .handler => try out.print(arena, "        {{panel model {d}}}\n", .{i}),
        .helper_arms => try out.print(arena, "        {{if model.on > 0 then plain (model.a + {d}) else <i>{d}</i>}}\n", .{ i, i }),
    };
    try out.appendSlice(arena, "    </main>\n");
    if (kind == .helper_arms) try out.appendSlice(arena, "\n\nplain : Int → Html Msg\nplain k =\n    <span>{String.fromInt k}</span>\n");
    return out.items;
}

/// The entry of `perf/shown-pieces/`: a `view` that shows `Shown.mh0`
/// `copies` times.
fn shownPiecesEntry(arena: std.mem.Allocator, copies: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Html exposing (Html)\nimport Shown\nimport Tea\nimport Types exposing (Model, Msg, IncA, IncB, PushX, SetX)\n\n\nview : Model → Html Msg\nview model =\n    <div>\n        <nav><button id=\"IncA\" onClick={IncA}>a</button><button id=\"IncB\" onClick={IncB}>b</button><button id=\"PushX\" onClick={PushX}>p</button><button id=\"SetX\" onClick={SetX}>s</button></nav>\n");
    for (0..copies) |k| try out.print(arena, "        {{Shown.mh0 (model.a + {d}) model.xs}}\n", .{k});
    try out.appendSlice(arena, "    </div>\n\n\nmain : Tea.Program\nmain = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, xs = [ 1, 2, 3 ] }, update = Shown.update, view = view }\n");
    return out.items;
}

/// A `browser` program whose `view` is static markup and whose `init` is
/// `pick True`: `v0 = { a = 0 }`, then `vk = if c then v(k-1) else { a = k }`
/// to `count`.
fn staticPageChain(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Browser\nimport Html exposing (Html)\n\n\ntype alias R =\n    a : Int\n\n\npick : Bool → R\npick c =\n    v0 = { a = 0 }\n");
    for (1..count + 1) |k| try out.print(arena, "    v{d} = if c then v{d} else {{ a = {d} }}\n", .{ k, k - 1, k });
    try out.print(arena, "    v{d}\n\n\nview : R → Html ⊤\nview r =\n    <p>Hello</p>\n\n\n", .{count});
    try out.appendSlice(arena, "main : Browser.Program\nmain = Browser.program { init = λ⊤ → pick True, update = λ_ m → m, view = view }\n");
    return out.items;
}

// An alias DAG must not be expanded as a tree. `A0 = Int`,
// `A{i} = ( A{i-1}, A{i-1} )` and one `f : A{n} -> A{n}`: reading each
// alias's body once per USE is 2^n expansions for n declarations.
// `Builder.aliases` expands each `(alias, argument roots)` once per read
// (checker-v2.md §7.4). Calibration (ReleaseFast, CPU): expanded per use,
// depth 9 / 18 check in 7 / 535 ms (ratio 76; 18 s at 18 in Debug); once
// per read, both at the floor.
test "an annotation over a doubling alias DAG is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("D9.beni", try aliasDag(s.arena(), 9));
    try s.w.write("D18.beni", try aliasDag(s.arena(), 18));
    try s.finish("an annotation over an alias DAG", try s.ratio("D9.beni", "D18.beni", 9));
}

/// `type alias A0 = Int`, `type alias A{i} = A{i-1} × A{i-1}` up to
/// `depth`, and `f : A{depth} → A{depth}`.
fn aliasDag(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias A0 =\n    Int\n\n\n");
    for (1..depth + 1) |i| try out.print(arena, "type alias A{d} =\n    A{d} × A{d}\n\n\n", .{ i, i - 1, i - 1 });
    try out.print(arena, "f : A{d} → A{d}\nf x =\n    x\n", .{ depth, depth });
    return out.items;
}

// An alias DAG whose uses differ in their arguments: `A0 a = Maybe a`, `A{i}
// a = ( A{i-1} a, A{i-1} (List a) )`, read by one `f : A{n} Int -> Int`. Its
// distinct types are the `A{i} (List^k Int)`, about n²/2 of them. Expanding
// once per `(alias, argument roots)` is not enough when every body read
// builds its `List a` afresh: no pair repeats, and the DAG is read as a tree,
// 2^n. `Builder.apply` builds each applied type once per `(type, argument
// roots)` in a read, as it expands each alias once. Calibration (ReleaseFast,
// CPU): depth 16 checks in 144 ms and depth 32 does not finish within 360
// ms, when the applications are built afresh; 6 / 6 ms, the floor, when
// they are shared.
test "an annotation over an alias DAG whose uses differ in their arguments is not exponential" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("D16.beni", try argumentDag(s.arena(), 16));
    try s.w.write("D32.beni", try argumentDag(s.arena(), 32));
    try s.finish("an annotation over an alias DAG with arguments", try s.ratio("D16.beni", "D32.beni", 16));
}

// Three diamonds of aliases, each `depth` deep: `A{i} a = A{i-1} (A{i-1}
// a)` over `A0 a = a`, the same over `K0 a = String`, and `P{i} a b =
// P{i-1} a (P{i-1} a b)` over `P0 a b = { value : a }` (#1475). Each names
// 2^depth applications, and its type is `Int`, `String` or `{ value : a }`.
// The outer application's argument is the inner alias variable, a new root
// at every level, so a read that keys an alias by all its arguments' roots
// expanded 2^depth bodies. It keys one by the arguments its type shows
// (checker-v2.md §7.4, amended 2026-11-06), so each level costs one
// expansion. `Chain` reads them in its own module, in a private constructor
// nothing calls (the issue's form) and in public declarations; `Main` reads
// them through `Chain`'s interface and through its declarations.
// Calibration (ReleaseFast): see `diamondChain`.
test "checking a diamond of aliases is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    for ([_]usize{ 100, 200 }) |depth| {
        try s.w.write(try std.fmt.allocPrint(s.arena(), "D{d}/Chain.beni", .{depth}), try diamondChain(s.arena(), depth));
        try s.w.write(try std.fmt.allocPrint(s.arena(), "D{d}/Main.beni", .{depth}), try diamondMain(s.arena(), depth));
    }
    try s.finish("a diamond of aliases", try s.ratio("D100", "D200", 100));
}

/// The three diamonds of the scenario above, `depth` deep, and the
/// declarations that read them.
fn diamondChain(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias A0 a =\n    a\n\n\ntype alias K0 a =\n    String\n\n\ntype alias P0 a b =\n    value : a\n\n\n");
    for (1..depth + 1) |i| {
        try out.print(arena, "type alias A{d} a =\n    A{d} (A{d} a)\n\n\n", .{ i, i - 1, i - 1 });
        try out.print(arena, "type alias K{d} a =\n    K{d} (K{d} a)\n\n\n", .{ i, i - 1, i - 1 });
        try out.print(arena, "type alias P{d} a b =\n    P{d} a (P{d} a b)\n\n\n", .{ i, i - 1, i - 1 });
    }
    try out.print(arena,
        \\pub type alias Deep a =
        \\    A{d} a
        \\
        \\
        \\type Unused
        \\    = Unused (A{d} Int)
        \\
        \\
        \\pub type Hidden
        \\    = Hidden (A{d} Int)
        \\
        \\
        \\pub name : K{d} Bool
        \\name = "K"
        \\
        \\
        \\pub boxed : P{d} Int (A{d} String)
        \\boxed = {{ value = 41 }}
        \\
    , .{ depth, depth, depth, depth, depth, depth });
    return out.items;
}

fn diamondMain(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    _ = depth;
    return try arena.dupe(u8,
        \\import Chain exposing (Hidden)
        \\
        \\
        \\pub six : Chain.Deep Int
        \\six =
        \\    case Hidden 5 of
        \\        Hidden n →
        \\            n + Chain.boxed.value
        \\
    );
}

// The diamond `A{i} a = A{i-1} (A{i-1} a)` again, deeper than the type
// reader's bound (#2124). The body of an inner application is two of the
// reader's levels below its alias and the body of an outer one is one, so
// a read of `A{depth} Int` passes `Types.Builder.max_depth`, 512, when
// `depth` is more than 255, and a path of the diamond fits only after
// `2 × depth − 510` outer steps. An expansion that ran out of depth is not
// shared (checker-v2.md §7.4, amended 2026-11-06), so each level above
// that point was expanded again: about 2^(2 × depth − 510) expansions. A
// read that ran out of depth now expands no more aliases (§7.4, amended
// 2026-11-27): a read costs the bound whatever the depth, and the check
// costs its declarations. The module reads the diamond in a private
// constructor nothing calls (no message), in a public constructor and in an
// annotation (`nesting_too_deep` each). Calibration: see `deepDiamond`.
test "checking a diamond of aliases deeper than the reader's bound is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    s.refusable = .nesting_too_deep;
    try s.w.write("D300.beni", try deepDiamond(s.arena(), 300));
    try s.w.write("D600.beni", try deepDiamond(s.arena(), 600));
    try s.finish("a diamond of aliases past the reader's bound", try s.ratio("D300.beni", "D600.beni", 300));
}

// The diamond once more, over `A0 a = K (Dict (Int → Int) Int) a`, whose
// body has a key that is refused (#2716). An expansion that met a key-kind
// issue was not shared, so `A{depth} Int` expanded 2^depth bodies: depth 22
// did not end in 60 s (Debug). It is shared inside one region now
// (checker-v2.md §7.4, amended 2026-12-31). The annotation has two regions,
// and each reads the diamond for its own message. Calibration
// (ReleaseFast, instructions): 29.0 M / 40.0 M at depth 100 / 200, a ratio
// of 1.37.
test "checking a diamond of aliases over a refused key is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    s.refusable = .invalid_dict_key;
    try s.w.write("D100.beni", try keyIssueDiamond(s.arena(), 100));
    try s.w.write("D200.beni", try keyIssueDiamond(s.arena(), 200));
    try s.finish("a diamond of aliases over a refused key", try s.ratio("D100.beni", "D200.beni", 100));
}

fn keyIssueDiamond(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Dict exposing (Dict)\n\n\ntype alias K x a =\n    a\n\n\ntype alias A0 a =\n    K (Dict (Int → Int) Int) a\n\n\n");
    for (1..depth + 1) |i| try out.print(arena, "type alias A{d} a =\n    A{d} (A{d} a)\n\n\n", .{ i, i - 1, i - 1 });
    try out.print(arena, "pub f : A{d} Int → A{d} Int\nf x =\n    x\n", .{ depth, depth });
    return out.items;
}

/// `type alias A0 a = a`, `type alias A{i} a = A{i-1} (A{i-1} a)` up to
/// `depth`, and three readers of `A{depth} Int`: a private constructor
/// nothing calls, a public constructor and an annotation. Calibration
/// (ReleaseFast, instructions): 33.4 M / 38.0 M at depth 300 / 600, a ratio
/// of 1.13. Before the change the private constructor alone took 20.1 M /
/// 44.2 M at depth 250 / 260, and depth 300 did not end in 15 s (#2124).
fn deepDiamond(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias A0 a =\n    a\n\n\n");
    for (1..depth + 1) |i| try out.print(arena, "type alias A{d} a =\n    A{d} (A{d} a)\n\n\n", .{ i, i - 1, i - 1 });
    try out.print(arena,
        \\type Unused
        \\    = Unused (A{d} Int)
        \\
        \\
        \\pub type Shown
        \\    = Shown (A{d} Int)
        \\
        \\
        \\pub f : A{d} Int → Int
        \\f _ =
        \\    1
        \\
    , .{ depth, depth, depth });
    return out.items;
}

/// `type alias A0 a = Maybe a`, `type alias A{i} a = A{i-1} a × A{i-1}
/// (List a)` up to `depth`, and `f : A{depth} Int → Int`.
fn argumentDag(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias A0 a =\n    Maybe a\n\n\n");
    for (1..depth + 1) |i| try out.print(arena, "type alias A{d} a =\n    A{d} a × A{d} (List a)\n\n\n", .{ i, i - 1, i - 1 });
    try out.print(arena, "f : A{d} Int → Int\nf _ =\n    1\n", .{depth});
    return out.items;
}

// A record that doubles, `w{i} = { a = w{i-1}, b = w{i-1} }`, each value
// annotated with its `type alias W{i}` (#1238). Its type is a DAG of `depth`
// aliases and its value a DAG of `depth` records, so checking it must not
// cost the 2^depth leaves of the tree: an alias is expanded once per read
// (checker-v2.md §7.4), and each value's type is its annotation's. It is not
// linear either: each of the `depth` annotations expands its own chain of
// aliases, so the cost grows about ×3 when the depth doubles (×4 in the limit). That cost is
// accepted (checker-v2.md §7.4, *Amended 2026-11-08*, #2074).
// Ownership v1, the default checker, walks the value's 2^depth paths and
// grows ×4 a level (pending_test.zig's "the default checker's check of a
// doubling record is not exponential in its depth"), so this claim is the
// type checker's and the ownership checker's (until v2 was deleted it
// was v2's; the calibration is that run's). Calibration
// (ReleaseFast, master 2350de11b1, instructions above an empty module's
// 16.1 M): 4.8 / 14.1 / 47 / 171 / 502 / 1 533 M at depth 16 / 32 / 64 /
// 128 / 256 / 512, so 16 / 32 is a ratio of 1.45 with the floor; under v1,
// `check` takes 2.9 s at depth 13 and 9.9 s at 16, where v1's summary limit
// stops it.
test "checking a doubling record under annotations is not exponential in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("R16.beni", try doublingRecord(s.arena(), 16, .annotated));
    try s.w.write("R32.beni", try doublingRecord(s.arena(), 32, .annotated));
    try s.finish("a doubling record under annotations", try s.ratioWith("R16.beni", "R32.beni", 16, &.{}));
}

// The same record with no annotation, inside one function, from `xs = [ 1 ]`.
// `1` is a `number`, so `xs` is generalised, and each use of a let-bound
// `w{i-1}` takes fresh variables: `w1 : { a : { items : List number3 }, b : {
// items : List number4 } }`. The principal type of `w{depth}` has 2^depth
// distinct variables, as in Elm, and no sharing can make it smaller. The
// claim is that checking costs that type's size: one level more doubles the
// type, and must cost at most 2.5 times as much. `n` counts the type's
// leaves. Until v2 was deleted it ran under v2.
// Calibration (ReleaseFast, master 2350de11b1, `--ownership=v2`):
// 235 / 454 M instructions at depth 13 / 14, a ratio of 1.93; the `check`
// event takes 13 / 59 / 100 / 175 ms at depth 12 / 14 / 15 / 16, and `dump
// --stage=types` prints 289 / 575 KB at depth 12 / 13. Under v1, `check`
// takes 2.4 s at depth 13 and 198 s at 16.
test "checking an unannotated doubling record is linear in the size of its type" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("L13.beni", try doublingRecord(s.arena(), 13, .local));
    try s.w.write("L14.beni", try doublingRecord(s.arena(), 14, .local));
    try s.finish("an unannotated doubling record", try s.ratioWith("L13.beni", "L14.beni", 1 << 13, &.{}));
}

// A chain of functions over tuples, `d{i} ( a, b ) = d{i-1} a + d{i-1} b`,
// whose leaves are each their own type (`List.length xs`) — with `d0 x = x`,
// `+` makes them one variable, and the sharing pass makes the type a DAG. The
// principal type of `d{depth}` has 2^depth leaves, each a class of its own in
// the effect solver, so `n` counts leaves. The solver scanned a scheme's
// classes per variable (`schemeNodes`) and per 64 classes (`dependencies`),
// ×3.6 per level in the limit (#2332). Calibration (ReleaseFast, master
// ed29920a9f, instructions): 571 / 1 536 / 4 873 / 17 190 M at depth 14 / 15 /
// 16 / 17 before, 304 / 532 / 987 / 1 901 M after.
test "checking a doubling tuple chain is linear in the size of its type" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("T15.beni", try doublingTuples(s.arena(), 15, "", list_leaf));
    try s.w.write("T16.beni", try doublingTuples(s.arena(), 16, "", list_leaf));
    try s.finish("a doubling tuple chain", try s.ratioWith("T15.beni", "T16.beni", 1 << 15, &.{}));
}

// The same chain, every declaration `pub`: writing a scheme's effect block
// scanned the scheme's classes per site (`EffectsBlock.write`, #2332).
// Calibration (as above): 1 133 / 3 917 / 14 671 / 56 915 M at depth 13 / 14 /
// 15 / 16 before, 252 / 427 / 778 / 1 482 M after.
test "writing the interface of a doubling tuple chain is linear in the size of its type" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("U14.beni", try doublingTuples(s.arena(), 14, "pub ", list_leaf));
    try s.w.write("U15.beni", try doublingTuples(s.arena(), 15, "pub ", list_leaf));
    try s.finish("a doubling tuple chain's interface", try s.ratioWith("U14.beni", "U15.beni", 1 << 14, &.{}));
}

// The same chain with a `sync` demand on each leaf: a use of `d{i}` looked for
// each demanded class's copy by a scan of its pairs, each looked up by a scan
// of the classes, which is cubic (#3409). Calibration (as above): 1 404 /
// 10 226 / 79 820 M at depth 10 / 11 / 12 before, 178 / 278 M at 12 / 13 after.
test "checking a doubling tuple chain with a sync demand on each leaf is linear in the size of its type" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const leaf = "import Schema\n\n\nd0 f =\n    m = Schema.mapping f f\n    0\n";
    try s.w.write("V12.beni", try doublingTuples(s.arena(), 12, "", leaf));
    try s.w.write("V13.beni", try doublingTuples(s.arena(), 13, "", leaf));
    try s.finish("a doubling tuple chain of sync leaves", try s.ratioWith("V12.beni", "V13.beni", 1 << 12, &.{}));
}

// The same chain where a leaf is called through a local generic function, so
// the module has realm edges: the class of `d{i}` depends on every leaf, and
// `Realms.dependencies` scanned that list per realm dependency (#3409).
// Calibration (as above): 692 / 2 005 / 6 778 M at depth 14 / 15 / 16 before.
test "checking a doubling tuple chain of called leaves is linear in the size of its type" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const leaf = "d0 f =\n    g = λh → h ⊤\n    g f + 1\n";
    try s.w.write("W15.beni", try doublingTuples(s.arena(), 15, "", leaf));
    try s.w.write("W16.beni", try doublingTuples(s.arena(), 16, "", leaf));
    try s.finish("a doubling tuple chain of called leaves", try s.ratioWith("W15.beni", "W16.beni", 1 << 15, &.{}));
}

const list_leaf = "d0 xs =\n    List.length xs\n";

/// `leaf`, which declares `d0`, and `d{i} ( a, b ) = d{i-1} a + d{i-1} b` up
/// to `depth`, unannotated, each `d` after `head` (`""` or `"pub "`; a `leaf`
/// with an `import` takes no `head`).
fn doublingTuples(arena: std.mem.Allocator, depth: usize, head: []const u8, leaf: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.print(arena, "{s}{s}", .{ head, leaf });
    for (1..depth + 1) |i| try out.print(arena, "\n\n{s}d{d} ( a, b ) =\n    d{d} a + d{d} b\n", .{ head, i, i - 1, i - 1 });
    return out.items;
}

// Appendix B's CallbackWrapperDag in its tuple form, unannotated: `w0 f =
// ( f ⊤, f ⊤ )`, `wk f = ( w(k-1) f, w(k-1) f )`. The type of `wk` has
// 2^(k+1) leaves, and each use of `w(k-1)` copies its scheme. The sharing
// pass makes equal young nodes one node at generalisation (checker-v2.md
// §8.4, amended 2026-11-09), so each scheme is k + 1 tuple nodes and every
// walk over it — instantiation, rank adjustment, occurs, the type keys,
// effect summaries — is linear in the program (#2034). Calibration
// (ReleaseFast, wall): without it, depth 16 / 18 / 20 take 0.06 / 0.22 /
// 3.3 s and 70 / 208 / 723 MB, ×3 in memory every two levels; with it,
// depth 12 / 24 / 200 each take 10 to 20 ms, the process floor.
test "checking CallbackWrapperDag's tuple form is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("D12.beni", try wrapperDag(s.arena(), 12));
    try s.w.write("D24.beni", try wrapperDag(s.arena(), 24));
    try s.finish("CallbackWrapperDag's tuple form", try s.ratioWith("D12.beni", "D24.beni", 12, &.{}));
}

fn wrapperDag(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "w0 f = ( f ⊤, f ⊤ )\n");
    for (1..depth + 1) |k| try out.print(arena, "\n\nw{d} f = ( w{d} f, w{d} f )\n", .{ k, k - 1, k - 1 });
    return out.items;
}

/// `w0 = { items = … }` and `w{i} = { a = w{i-1}, b = w{i-1} }` up to
/// `depth`, read once at the end of the left spine: `.annotated` as top-level
/// values, each with its `type alias W{i}`; `.local` as the bindings of one
/// function, from `xs = [ 1 ]`, with no annotation. `pending_test.zig`
/// keeps a copy of the `.annotated` form: change both together.
fn doublingRecord(arena: std.mem.Allocator, depth: usize, form: enum { annotated, local }) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    switch (form) {
        .annotated => {
            try out.appendSlice(arena, "type alias W0 =\n    items : List Int\n\n\n");
            for (1..depth + 1) |i| try out.print(arena, "type alias W{d} =\n    a : W{d}\n    b : W{d}\n\n\n", .{ i, i - 1, i - 1 });
            try out.appendSlice(arena, "w0 : W0\nw0 =\n    { items = [ 1 ] }\n\n\n");
            for (1..depth + 1) |i| try out.print(arena, "w{d} : W{d}\nw{d} =\n    {{ a = w{d}, b = w{d} }}\n\n\n", .{ i, i, i, i - 1, i - 1 });
            try out.print(arena, "pub doubled : ⊤ → Int\ndoubled ⊤ =\n    List.length w{d}.", .{depth});
        },
        .local => {
            try out.appendSlice(arena, "pub doubled : ⊤ → Int\ndoubled ⊤ =\n    xs = [ 1 ]\n    w0 = { items = xs }\n");
            for (1..depth + 1) |i| try out.print(arena, "    w{d} = {{ a = w{d}, b = w{d} }}\n", .{ i, i - 1, i - 1 });
            try out.print(arena, "    List.length w{d}.", .{depth});
        },
    }
    for (0..depth) |_| try out.appendSlice(arena, "a.");
    try out.appendSlice(arena, "items\n");
    return out.items;
}

// `==` on a doubling DAG whose every level passes two method boundaries that
// alternate the method — `A`'s `eq` asks its payload for `compare`, `B`'s
// `compare` asks for `eq`. The derivability verdict walks `(node, method)`
// pairs, each once per walk, so the cost is the distinct pairs
// (checker-v2.md §9, §18). A checker that recurses once per boundary with
// fresh marks does not finish at depth 9. Calibration (ReleaseFast, CPU):
// depth 9 / 18, 6 / 6 ms.
test "== across alternating method boundaries on a doubling DAG is linear in its depth" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    for ([_][]const u8{ "A9", "A18" }) |dir| {
        try s.w.write(try std.fmt.allocPrint(s.arena(), "{s}/Pa.beni", .{dir}), alternating_a);
        try s.w.write(try std.fmt.allocPrint(s.arena(), "{s}/Pb.beni", .{dir}), alternating_b);
    }
    try s.w.write("A9/Main.beni", try alternatingDag(s.arena(), 9));
    try s.w.write("A18/Main.beni", try alternatingDag(s.arena(), 18));
    const verdict = try s.ratioWith("A9", "A18", 9, &.{});
    try s.finish("== across alternating method boundaries", verdict);
}

const alternating_a =
    \\pub type A a = A a
    \\
    \\pub eq : A a, A a → Bool
    \\    where a.compare : a, a → Order
    \\eq l r =
    \\    case ( l, r ) of
    \\        ( A x, A y ) →
    \\            x.compare y == EQ
    \\
;

const alternating_b =
    \\pub type B a = B a
    \\
    \\pub compare : B a, B a → Order
    \\    where a.eq : a, a → Bool
    \\compare l r =
    \\    case ( l, r ) of
    \\        ( B x, B y ) →
    \\            if x.eq y then EQ else LT
    \\
;

/// `w = f (f (… (f 1)))`, `depth` applications of `f x = ( A (B x), [ A (B x) ] )`,
/// and `w == w`.
fn alternatingDag(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Pa exposing (A)\nimport Pb exposing (B)\n\n\nf x =\n    ( A (B x), [ A (B x) ] )\n\n\nv =\n    w =\n        ");
    for (0..depth) |_| try out.appendSlice(arena, "f (");
    try out.append(arena, '1');
    for (0..depth) |_| try out.append(arena, ')');
    try out.appendSlice(arena, "\n    w == w\n");
    return out.items;
}
/// `count` copies of `template`,
/// `{d}` the index, `per` holes in each.
fn generate(arena: std.mem.Allocator, count: usize, comptime template: []const u8, comptime per: usize) ![]const u8 {
    comptime std.debug.assert(std.mem.count(u8, template, "{d}") == per);
    var out: std.ArrayList(u8) = .empty;
    for (0..count) |i| {
        var rest: []const u8 = template;
        while (std.mem.indexOf(u8, rest, "{d}")) |at| {
            try out.appendSlice(arena, rest[0..at]);
            try out.print(arena, "{d}", .{i});
            rest = rest[at + 3 ..];
        }
        try out.appendSlice(arena, rest);
    }
    return out.items;
}

/// `w = f (f (… (f 1)))`, `depth` applications of `f x = ( x, [ x ] )`, and
/// `w == w`.
fn nestedPair(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "f x =\n    ( x, [ x ] )\n\n\nv =\n    w =\n        ");
    for (0..depth) |_| try out.appendSlice(arena, "f (");
    try out.append(arena, '1');
    for (0..depth) |_| try out.append(arena, ')');
    try out.appendSlice(arena, "\n    w == w\n");
    return out.items;
}
// ┌─────────────────────────────────────────────────────────────────────────┐
// │ HARNESS                                                                 │
// └─────────────────────────────────────────────────────────────────────────┘

const Verdict = struct {
    green: bool,
    detail: []const u8,
};

/// Whether a scenario may share the machine with others. A ratio of two
/// `--jobs=1` children's costs (`Perf.Unit`) is their own work, whatever
/// runs beside them, so `.concurrent` scenarios are spread over several
/// processes at once. The duration of a `--self-profile` event is wall time
/// inside the child, which a busy machine stretches, and a small difference
/// of two large costs, where they fall back to CPU time, is within the noise
/// that cores shared with other work add to each; those scenarios are
/// `.alone`, in a process of their own after the others.
const Run = enum { concurrent, alone };

/// `.concurrent` scenarios met so far in this process, in declaration order.
var concurrent_seen: usize = 0;

/// Whether this process runs a scenario of `run`, from `BENI_PERF_SHARD`:
/// `cpu:<k>/<n>` runs the `.concurrent` scenarios whose position in
/// declaration order is k modulo n, `wall` runs the `.alone` ones, and unset
/// or empty runs every scenario (a hand run).
fn inShard(arena: std.mem.Allocator, run: Run) !bool {
    const position = if (run == .concurrent) concurrent_seen else 0;
    if (run == .concurrent) concurrent_seen += 1;
    const text = testing.environ.getAlloc(arena, "BENI_PERF_SHARD") catch return true;
    if (text.len == 0) return true;
    if (std.mem.eql(u8, text, "wall")) return run == .alone;
    if (!std.mem.startsWith(u8, text, "cpu:")) return error.BadPerfShard;
    const slash = std.mem.indexOfScalar(u8, text, '/') orelse return error.BadPerfShard;
    const k = try std.fmt.parseInt(usize, text["cpu:".len..slash], 10);
    const n = try std.fmt.parseInt(usize, text[slash + 1 ..], 10);
    if (n == 0 or k >= n) return error.BadPerfShard;
    return run == .concurrent and position % n == k;
}

const Perf = struct {
    w: World,
    arena_state: std.heap.ArenaAllocator,
    /// A code `ratioOf` accepts as an answer: a run that exits 1
    /// with every diagnostic of this code is timed like a clean one. Null:
    /// every run must be clean.
    refusable: ?@import("diagnostic").Code = null,

    fn init(comptime run: Run) !Perf {
        {
            var scratch: std.heap.ArenaAllocator = .init(testing.allocator);
            defer scratch.deinit();
            if (!try inShard(scratch.allocator(), run)) return error.SkipZigTest;
            // A timing scenario on any other binary would measure another
            // compiler than the one its sizes were calibrated on.
            const exe = world.exePath(scratch.allocator());
            if (!std.mem.endsWith(u8, exe, "perf/bin/beni")) {
                std.debug.print("perf_test.zig times the ReleaseFast compiler `zorg build test-perf` installs (BENI_EXE), never {s}\n", .{exe});
                return error.PerfScenarioOnWrongBinary;
            }
        }
        return .{
            .w = try World.init(testing.allocator, testing.io),
            .arena_state = .init(testing.allocator),
        };
    }

    fn deinit(s: *Perf) void {
        s.w.deinit();
        s.arena_state.deinit();
    }

    fn arena(s: *Perf) std.mem.Allocator {
        return s.arena_state.allocator();
    }

    /// What a run's cost is counted in. Retired user-space instructions
    /// (`InstructionCounter`) repeat
    /// run to run within a few parts in a million, whatever else shares the
    /// cores: one run is a point, and a ratio or a difference of two is
    /// exact. Where no counter opens (`perf_event_paranoid` above 2, no PMU,
    /// not Linux), the cost is CPU time in milliseconds, which load moves: each
    /// point is then the best of 3.
    const Unit = enum { instructions, cpu_ms };

    /// One compiler run: its cost (`Unit`) and its CPU time, or null when it
    /// was killed at `kill_ms` of WALL time. The counter also counts this
    /// thread from the spawn to the reap, a constant well under a million
    /// beside the child's tens of millions. The wall clock stands in for CPU
    /// time only where the platform reports no rusage.
    fn timed(s: *Perf, args: []const []const u8, kill_ms: i64) !?struct { cost: u64, unit: Unit, ms: i64, result: world.Result } {
        const counter = InstructionCounter.open();
        defer if (counter) |c| {
            _ = std.os.linux.close(c.fd);
        };
        const start = Io.Timestamp.now(testing.io, .awake);
        const result = s.w.runWith(args, .{ .raw_diagnostics = true, .timeout_ms = kill_ms }) catch |err| switch (err) {
            error.CompilerTimeout => return null,
            else => return err,
        };
        const wall_ms = start.durationTo(Io.Timestamp.now(testing.io, .awake)).toMilliseconds();
        const ms = result.cpu_ms orelse wall_ms;
        if (counter) |c| return .{ .cost = c.read(), .unit = .instructions, .ms = ms, .result = result };
        return .{ .cost = @intCast(@max(ms, 0)), .unit = .cpu_ms, .ms = ms, .result = result };
    }

    /// `amount` of `unit`, for a detail line.
    fn show(s: *Perf, amount: u64, unit: Unit) ![]const u8 {
        return switch (unit) {
            .instructions => std.fmt.allocPrint(s.arena(), "{d}.{d} M instructions", .{ amount / 1_000_000, amount / 100_000 % 10 }),
            .cpu_ms => std.fmt.allocPrint(s.arena(), "{d} ms of CPU", .{amount}),
        };
    }

    /// cost(2n) / cost(n) ≤ 2.5 of `check --jobs=1` runs (`Unit`):
    /// `pending_test.zig`'s `ratioOf`, judged in instructions where they
    /// can be counted, with a failed compile an error rather than a red
    /// signature.
    fn ratio(s: *Perf, small: []const u8, large: []const u8, n: usize) !Verdict {
        return s.ratioWith(small, large, n, &.{});
    }

    /// `ratio` with extra flags on every run.
    fn ratioWith(s: *Perf, small: []const u8, large: []const u8, n: usize, extra: []const []const u8) !Verdict {
        return s.ratioOf(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json" }, small, large, n, extra);
    }

    /// `ratioWith` for any command: `prefix` comes first, then `extra`, then
    /// the file.
    fn ratioOf(s: *Perf, prefix: []const []const u8, small: []const u8, large: []const u8, n: usize, extra: []const []const u8) !Verdict {
        var small_list: std.ArrayList([]const u8) = .empty;
        try small_list.appendSlice(s.arena(), prefix);
        try small_list.appendSlice(s.arena(), extra);
        try small_list.append(s.arena(), small);
        var large_list: std.ArrayList([]const u8) = .empty;
        try large_list.appendSlice(s.arena(), prefix);
        try large_list.appendSlice(s.arena(), extra);
        try large_list.append(s.arena(), large);
        const small_args = small_list.items;
        const large_args = large_list.items;
        var small_cost: u64 = std.math.maxInt(u64);
        var small_ms: i64 = std.math.maxInt(i64);
        var unit: Unit = .instructions;
        for (0..3) |_| {
            const run = try s.timed(small_args, world.bulk_timeout_ms) orelse {
                std.debug.print("n={d} did not finish within {d} ms\n", .{ n, world.bulk_timeout_ms });
                return error.PerfRunTimedOut;
            };
            try s.expectAnswered(run.result);
            small_cost = @min(small_cost, run.cost);
            small_ms = @min(small_ms, run.ms);
            unit = run.unit;
            if (unit == .instructions) break;
        }
        // Killed at twice the bound, in wall time from n's CPU time: a run
        // far past the bound is cut short, and judged red if every one is.
        const bound = small_cost * 5 / 2;
        const kill_ms = @max(@divTrunc(small_ms * 5, 2) * 2, 1_000);
        var best_large: ?u64 = null;
        for (0..3) |_| {
            const run = try s.timed(large_args, kill_ms) orelse continue;
            try s.expectAnswered(run.result);
            if (run.unit != unit) return error.PerfCounterLost;
            best_large = @min(best_large orelse run.cost, run.cost);
            if (unit == .instructions or run.cost <= bound) break;
        }
        const large_cost = best_large orelse return .{
            .green = false,
            .detail = try std.fmt.allocPrint(s.arena(), "n={d}: {s}; 2n killed at {d} ms of wall time on 3 of 3 runs", .{ n, try s.show(small_cost, unit), kill_ms }),
        };
        const hundredths = large_cost * 100 / @max(small_cost, 1);
        return .{
            .green = large_cost <= bound,
            .detail = try std.fmt.allocPrint(s.arena(), "n={d}: {s}; 2n: {s}; ratio {d}.{d:0>2}", .{ n, try s.show(small_cost, unit), try s.show(large_cost, unit), hundredths / 100, hundredths % 100 }),
        };
    }

    /// The retired instructions of one run of `args` then `target`, which
    /// must answer (`expectAnswered`). Null where no counter opens.
    fn work(s: *Perf, args: []const []const u8, target: []const u8) !?u64 {
        var argv: std.ArrayList([]const u8) = .empty;
        try argv.appendSlice(s.arena(), args);
        try argv.append(s.arena(), target);
        const run = try s.timed(argv.items, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
        try s.expectAnswered(run.result);
        return if (run.unit == .instructions) run.cost else null;
    }

    /// The growth of a stage's work from `small` to `large`, the program at
    /// 8n against n (`StageGrowth`). The work of a target is the
    /// instructions of `stage.args` on it less those on `empty`, a program
    /// of one small declaration, so the fixed cost of a run (core, the
    /// platform, the process) does not dilute the ratio. With `stage.prev`,
    /// the command that runs every stage before this one, the stage's own
    /// work is that difference again less `prev`'s: what the stage adds.
    /// Judged in instructions only: a ratio of differences of CPU times is
    /// the load's, so with no counter the scenario is skipped.
    fn growth(s: *Perf, stage: Stage, empty: []const u8, small: []const u8, large: []const u8) !?Growth {
        var cost: [3]u64 = undefined;
        for ([_][]const u8{ empty, small, large }, &cost) |target, *slot| {
            slot.* = try s.work(stage.args, target) orelse return null;
            if (stage.prev) |prev| {
                const before = try s.work(prev, target) orelse return null;
                // A stage adds work: its command runs `prev`'s and more.
                slot.* -|= before;
            }
        }
        const small_work = cost[1] -| cost[0];
        const large_work = cost[2] -| cost[0];
        return .{ .small = small_work, .large = large_work, .hundredths = large_work * 100 / @max(small_work, 1) };
    }

    /// `growth`, judged: green when the ratio is at most `gate.ceiling`
    /// hundredths. A stage that is superlinear today names its issue,
    /// and its ceiling is today's growth.
    fn growthVerdict(s: *Perf, stage: Stage, gate: Gate, empty: []const u8, small: []const u8, large: []const u8, n: usize) !?Verdict {
        const g = try s.growth(stage, empty, small, large) orelse return null;
        return .{
            .green = g.hundredths <= gate.ceiling,
            .detail = try std.fmt.allocPrint(s.arena(), "n={d}: {s}; 8n: {s}; ratio {d}.{d:0>2}, ceiling {d}.{d:0>2}{s}{s}", .{
                n,                  try s.show(g.small, .instructions),                       try s.show(g.large, .instructions),
                g.hundredths / 100, g.hundredths % 100,                                       gate.ceiling / 100,
                gate.ceiling % 100, if (gate.issue.len != 0) ", superlinear today: " else "", gate.issue,
            }),
        };
    }

    /// The peak memory of a run of `args` and `large` against one of
    /// `small`, the program at 2n against n: at most 2.5 times. Peak memory
    /// is the process's own, whatever runs beside it, and repeats, so one
    /// run each. Green where the platform reports none.
    fn memoryRatio(s: *Perf, args: []const []const u8, small: []const u8, large: []const u8, n: usize) !Verdict {
        var kb: [2]u64 = undefined;
        for ([_][]const u8{ small, large }, &kb) |file, *slot| {
            var argv: std.ArrayList([]const u8) = .empty;
            try argv.appendSlice(s.arena(), args);
            try argv.append(s.arena(), file);
            const run = try s.timed(argv.items, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
            try s.expectAnswered(run.result);
            slot.* = run.result.max_rss_kb orelse return .{ .green = true, .detail = "no peak memory on this platform" };
        }
        const hundredths = kb[1] * 100 / @max(kb[0], 1);
        return .{
            .green = kb[1] * 2 <= kb[0] * 5,
            .detail = try std.fmt.allocPrint(s.arena(), "n={d}: {d} MB at its peak; 2n: {d} MB; ratio {d}.{d:0>2}", .{ n, kb[0] / 1024, kb[1] / 1024, hundredths / 100, hundredths % 100 }),
        };
    }

    /// One run under `bound_ms` of CPU time, the best of 3, that exits 1 and
    /// reports `code`, or exits 0 when `code` is null: `pending_test.zig`'s
    /// `bounded`, a failed compile an expected outcome here.
    fn bounded(s: *Perf, args: []const []const u8, bound_ms: i64, code: ?[]const u8) !Verdict {
        for (0..3) |_| {
            // Killed at twice the bound of WALL time, judged on CPU time.
            const run = try s.timed(args, bound_ms * 2) orelse continue;
            if (run.ms > bound_ms) continue;
            const answered = if (code) |c| run.result.exit_code == 1 and
                std.mem.indexOf(u8, run.result.stderr, try std.fmt.allocPrint(s.arena(), "\"code\":\"{s}\"", .{c})) != null else run.result.exit_code == 0;
            if (!answered) {
                std.debug.print("a bounded run exited {d}:\n{s}\n", .{ run.result.exit_code, run.result.stderr[0..@min(run.result.stderr.len, 400)] });
                return error.PerfRunFailed;
            }
            return .{ .green = true, .detail = try std.fmt.allocPrint(s.arena(), "{s} in {d} ms, CPU time", .{ code orelse "clean", run.ms }) };
        }
        return .{ .green = false, .detail = try std.fmt.allocPrint(s.arena(), "no run of 3 finished within {d} ms of CPU time", .{bound_ms}) };
    }

    /// The summed duration of `file`'s `event` in a `--self-profile=trace.json`
    /// run of `args` (the trace path is the caller's), against `bound_ms`. The
    /// event's duration is wall time, so the best of up to 3, and the
    /// scenario runs `.alone`; every run must exit 0.
    fn eventBound(s: *Perf, args: []const []const u8, file: []const u8, event: []const u8, bound_ms: f64) !Verdict {
        var best: f64 = std.math.inf(f64);
        for (0..3) |_| {
            const run = try s.timed(args, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
            try expectClean(run.result);
            best = @min(best, try s.fileEvent("trace.json", event, file));
            if (best <= bound_ms) break;
        }
        return .{
            .green = best <= bound_ms,
            .detail = try std.fmt.allocPrint(s.arena(), "{d:.1} ms of the `{s}` event, bound {d:.0} ms", .{ best, event, bound_ms }),
        };
    }
    /// The summed duration of `file`'s `event` against that of `control`'s,
    /// each in a `--self-profile=trace.json` run of `args` and the file; the
    /// best of 3 each, the two files in turn. For a claim about one part of
    /// a walk where `control` spends the same budget with none of that
    /// part: the ratio does not move with the load of the machine as a
    /// bound in ms does. Every run must exit 0.
    fn eventAgainst(s: *Perf, args: []const []const u8, file: []const u8, control: []const u8, event: []const u8, max_ratio: f64) !Verdict {
        var ms = [2]f64{ std.math.inf(f64), std.math.inf(f64) };
        for (0..3) |_| {
            for ([_][]const u8{ file, control }, &ms) |target, *best| {
                var argv: std.ArrayList([]const u8) = .empty;
                try argv.appendSlice(s.arena(), args);
                try argv.append(s.arena(), target);
                const run = try s.timed(argv.items, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
                try expectClean(run.result);
                best.* = @min(best.*, try s.fileEvent("trace.json", event, target));
            }
        }
        const r = ms[0] / @max(ms[1], 0.001);
        return .{
            .green = r <= max_ratio,
            .detail = try std.fmt.allocPrint(s.arena(), "{d:.1} ms against {d:.1} ms of the control: ratio {d:.2}, bound {d:.2}, `{s}` event", .{ ms[0], ms[1], r, max_ratio, event }),
        };
    }

    /// `ratioWith` on one `--self-profile` event of the file's own module
    /// rather than the process: for a claim about one phase whose program
    /// also carries another phase's cost. The event's duration is wall time, of a `--jobs=1` run; each
    /// point the best of 3.
    fn eventRatio(s: *Perf, small: []const u8, large: []const u8, n: usize, event: []const u8, extra: []const []const u8) !Verdict {
        return s.eventRatioOf(small, large, n, event, extra, small, large);
    }

    /// `eventRatio` where what is checked (a file or a directory) and the
    /// file whose event is timed differ (a project directory, and its
    /// `Main`).
    fn eventRatioOf(s: *Perf, small: []const u8, large: []const u8, n: usize, event: []const u8, extra: []const []const u8, small_file: []const u8, large_file: []const u8) !Verdict {
        var ms: [2]f64 = undefined;
        for ([_][]const u8{ small, large }, [_][]const u8{ small_file, large_file }, &ms) |target, file, *slot| {
            var args: std.ArrayList([]const u8) = .empty;
            try args.appendSlice(s.arena(), &.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--self-profile=trace.json" });
            try args.appendSlice(s.arena(), extra);
            try args.append(s.arena(), target);
            var best: f64 = std.math.inf(f64);
            for (0..3) |_| {
                const run = try s.timed(args.items, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
                try expectClean(run.result);
                const Event = struct { name: []const u8, ph: []const u8, dur: f64 = 0, args: struct { file: ?[]const u8 = null } = .{} };
                const text = try s.w.read("trace.json");
                const parsed = try std.json.parseFromSliceLeaky(struct { traceEvents: []Event }, s.arena(), text, .{ .ignore_unknown_fields = true });
                var total: ?f64 = null;
                for (parsed.traceEvents) |e| {
                    if (!std.mem.eql(u8, e.ph, "X") or !std.mem.eql(u8, e.name, event)) continue;
                    if (!std.mem.eql(u8, e.args.file orelse continue, file)) continue;
                    total = (total orelse 0) + e.dur / 1000.0;
                }
                best = @min(best, total orelse return error.PerfEventMissing);
            }
            slot.* = best;
        }
        const r = ms[1] / @max(ms[0], 0.001);
        return .{
            .green = r <= 2.5,
            .detail = try std.fmt.allocPrint(s.arena(), "n={d}: {d:.1} ms; 2n: {d:.1} ms; ratio {d:.2}, `{s}` event", .{ n, ms[0], ms[1], r, event }),
        };
    }

    /// `eventRatio` for a `--release` library build of the file: the
    /// summed duration of every `event` of the trace, whichever module or
    /// none it names (`specialise` is one serial pass over the program).
    /// The event's duration is wall time, of a `--jobs=1` run; each point
    /// the best of 3.
    fn releaseEventRatio(s: *Perf, small: []const u8, large: []const u8, n: usize, event: []const u8) !Verdict {
        var ms: [2]f64 = undefined;
        for ([_][]const u8{ small, large }, &ms) |file, *slot| {
            const args = [_][]const u8{ "build", "--release", "--library", "--platform=node", "--out=out", "--no-cache", "--jobs=1", "--diagnostics=json", "--self-profile=trace.json", file };
            var best: f64 = std.math.inf(f64);
            for (0..3) |_| {
                const run = try s.timed(&args, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
                try expectClean(run.result);
                const Event = struct { name: []const u8, ph: []const u8, dur: f64 = 0 };
                const text = try s.w.read("trace.json");
                const parsed = try std.json.parseFromSliceLeaky(struct { traceEvents: []Event }, s.arena(), text, .{ .ignore_unknown_fields = true });
                var total: ?f64 = null;
                for (parsed.traceEvents) |e| {
                    if (!std.mem.eql(u8, e.ph, "X") or !std.mem.eql(u8, e.name, event)) continue;
                    total = (total orelse 0) + e.dur / 1000.0;
                }
                best = @min(best, total orelse return error.PerfEventMissing);
            }
            slot.* = best;
        }
        const r = ms[1] / @max(ms[0], 0.001);
        return .{
            .green = r <= 2.5,
            .detail = try std.fmt.allocPrint(s.arena(), "n={d}: {d:.1} ms; 2n: {d:.1} ms; ratio {d:.2}, `{s}` event", .{ n, ms[0], ms[1], r, event }),
        };
    }

    /// `eventRatio` on the `cache_store` event: a `--jobs=1` check
    /// into a FRESH cache directory every run, so every run writes the
    /// module's entry. The event is the whole serial store pass, not one
    /// file's. Each point the best of 3, wall time of the event.
    fn storeRatio(s: *Perf, small: []const u8, large: []const u8, n: usize) !Verdict {
        var ms: [2]f64 = undefined;
        var fresh: usize = 0;
        for ([_][]const u8{ small, large }, &ms) |file, *slot| {
            var best: f64 = std.math.inf(f64);
            for (0..3) |_| {
                fresh += 1;
                const dir = try std.fmt.allocPrint(s.arena(), "--cache-dir=store-{d}", .{fresh});
                const args = [_][]const u8{ "check", dir, "--jobs=1", "--diagnostics=json", "--self-profile=trace.json", file };
                const run = try s.timed(&args, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
                try expectClean(run.result);
                const Event = struct { name: []const u8, ph: []const u8, dur: f64 = 0 };
                const text = try s.w.read("trace.json");
                const parsed = try std.json.parseFromSliceLeaky(struct { traceEvents: []Event }, s.arena(), text, .{ .ignore_unknown_fields = true });
                var total: ?f64 = null;
                for (parsed.traceEvents) |e| {
                    if (!std.mem.eql(u8, e.ph, "X") or !std.mem.eql(u8, e.name, "cache_store")) continue;
                    total = (total orelse 0) + e.dur / 1000.0;
                }
                best = @min(best, total orelse return error.PerfEventMissing);
            }
            slot.* = best;
        }
        const r = ms[1] / @max(ms[0], 0.001);
        return .{
            .green = r <= 2.5,
            .detail = try std.fmt.allocPrint(s.arena(), "n={d}: {d:.1} ms; 2n: {d:.1} ms; ratio {d:.2}, `cache_store` event", .{ n, ms[0], ms[1], r }),
        };
    }

    /// The file's own `check` event over its CONTROL's, the same number of
    /// declarations each doing the cheapest form of the same work: not a
    /// ratio of sizes, so a constant factor added
    /// per use is what it sees. Each file the best of `runs`, interleaved (a
    /// loaded machine only adds time, and to both alike); green when the
    /// file costs ≤ `bound_pct` % of its control.
    fn controlRatio(s: *Perf, file: []const u8, control: []const u8, runs: usize, bound_pct: u64) !Verdict {
        var best = [2]f64{ std.math.inf(f64), std.math.inf(f64) };
        for (0..runs) |_| {
            for ([_][]const u8{ control, file }, &best) |one, *slot| {
                const run = try s.timed(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--self-profile=trace.json", one }, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
                try expectClean(run.result);
                slot.* = @min(slot.*, try fileEvent(s, "trace.json", "check", one));
            }
        }
        const pct: u64 = @intFromFloat(@round(best[1] * 100.0 / @max(best[0], 0.001)));
        return .{
            .green = pct <= bound_pct,
            .detail = try std.fmt.allocPrint(s.arena(), "{s} {d:.1} ms, {s} {d:.1} ms ({d} % of it, bound {d} %), `check` event, best of {d}", .{ file, best[1], control, best[0], pct, bound_pct, runs }),
        };
    }

    /// The summed duration of `event`'s events for `file` in a trace, in ms.
    fn fileEvent(s: *Perf, trace: []const u8, event: []const u8, file: []const u8) !f64 {
        const Event = struct { name: []const u8, ph: []const u8, dur: f64 = 0, args: struct { file: ?[]const u8 = null } = .{} };
        const text = try s.w.read(trace);
        const parsed = try std.json.parseFromSliceLeaky(struct { traceEvents: []Event }, s.arena(), text, .{ .ignore_unknown_fields = true });
        var total: ?f64 = null;
        for (parsed.traceEvents) |e| {
            if (!std.mem.eql(u8, e.ph, "X") or !std.mem.eql(u8, e.name, event)) continue;
            if (!std.mem.eql(u8, e.args.file orelse continue, file)) continue;
            total = (total orelse 0) + e.dur / 1000.0;
        }
        return total orelse error.PerfEventMissing;
    }

    /// `expectClean`, or a refusal of exactly the `refusable` code.
    fn expectAnswered(s: *Perf, r: world.Result) !void {
        const code = s.refusable orelse return expectClean(r);
        if (r.exit_code == 1) refused: {
            const trimmed = std.mem.trim(u8, r.stderr, " \r\n");
            const diags = std.json.parseFromSliceLeaky([]@import("diagnostic").Diagnostic, s.arena(), trimmed, .{}) catch break :refused;
            if (diags.len == 0) break :refused;
            for (diags) |d| if (d.code != code) break :refused;
            return;
        }
        return expectClean(r);
    }

    fn expectClean(r: world.Result) !void {
        if (r.exit_code == 0) return;
        std.debug.print("a timed run exited {d}:\n{s}\n", .{ r.exit_code, r.stderr[0..@min(r.stderr.len, 400)] });
        return error.PerfRunFailed;
    }

    /// Print the verdict; red fails the step.
    fn finish(_: *Perf, id: []const u8, v: Verdict) !void {
        std.debug.print("PERF  {s}  {s}  {s}\n", .{ if (v.green) "GREEN" else "RED  ", id, v.detail });
        if (!v.green) return error.PerfRegression;
    }
};

// 6 000 declarations each comparing `( a, [ b ] ) < ( b, [ a ] )` over `Int`
// (`s_tup6000`, checker-v2.md §18), against its control, `s_int6000`
// (`a < b`): a constant factor per derived position is exactly what it sees.
// Per derived position a checker can make and step a wanted, unify its
// method type again, instantiate `List.compare`'s scheme from its interface,
// and walk the derivability of a shape it proved in the declaration before;
// this one answers a table primitive whose method type already has the
// table's shape directly, takes a plain imported method's requirements
// without instantiating it, and keeps the derivability of a ground shape by
// its structure (§18). Calibration (ReleaseFast, this scenario on an idle
// machine, three rounds): the checker without those fixes 287 / 292 / 299 %;
// with them 217 / 213 / 224 %; the old checker's 178–190 %. The bound,
// 250 %, is the old checker's ratio with §18's 1.25 of room over it, near
// enough, about 12 % over today's and 12 % under the unfixed one.
test "a derived comparison per declaration checks within 2.5× its a < b control" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("Tup.beni", try generate(s.arena(), 6_000, "f{d} : Int, Int → Bool\nf{d} a b =\n    ( a, [ b ] ) < ( b, [ a ] )\n\n\n", 2));
    try s.w.write("IntLt.beni", try generate(s.arena(), 6_000, "f{d} : Int, Int → Bool\nf{d} a b =\n    a < b\n\n\n", 2));
    try s.finish("a derived comparison per declaration", try s.controlRatio("Tup.beni", "IntLt.beni", 5, 250));
}

// A body that runs each of its `n` function parameters once: each run is a
// moment kind of the contract (`ownership-kernel.md` §13 item 11, (B)),
// and the kinds before each event were found by comparing every kind with
// every event, cubic in `n` and charged to no budget: 600 parameters took
// 27 s of ReleaseFast (#3009). They are read off the events before it, one
// comparison per pair of events. `check --records-in-place`, n = 300.
test "the moments of a body that runs n function parameters are near linear in n" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("F.beni", try manyRuns(s.arena(), 300));
    try s.w.write("F2.beni", try manyRuns(s.arena(), 600));
    try s.finish("a body that runs n function parameters", try s.ratioWith("F.beni", "F2.beni", 300, &.{"--records-in-place"}));
}

/// `f k0 … k(n-1) = (k0 ⊤; …; k(n-1) ⊤; ⊤)`.
fn manyRuns(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "f : ");
    for (0..n) |i| try out.appendSlice(arena, if (i == 0) "(⊤ → ⊤)" else ", (⊤ → ⊤)");
    try out.appendSlice(arena, " → ⊤\nf");
    for (0..n) |i| try out.print(arena, " k{d}", .{i});
    try out.appendSlice(arena, " =\n");
    for (0..n) |i| try out.print(arena, "    k{d} ⊤\n", .{i});
    try out.appendSlice(arena, "    ⊤\n");
    return out.items;
}

// A chain of the body's own lambdas, each running a function parameter and
// writing in place what the lambda before it answered: `h_i = λ⊤ →
// List.push (h_(i-1) ⊤) (List.length (k_i ⊤))`. Each park of a played
// lambda named the answers it holds (`ans_held`), and the moments read them
// with a scan of every entry for each run kind before each park: quartic in
// n (blind round IL: 400 → 1.5 s, 800 → 21.6 s then the limit, ReleaseFast;
// #3021). `check --records-in-place`, n = 200; the writes are refused.
test "a chain of n of the body's own lambdas over n function parameters is near linear in n" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    // Each write of the chain is refused (`supply`: too deep to follow), as
    // it was before; the time is what is measured.
    s.refusable = .list_still_used;
    try s.w.write("L.beni", try lambdaChain(s.arena(), 200));
    try s.w.write("L2.beni", try lambdaChain(s.arena(), 400));
    try s.finish("a chain of lambdas over n function parameters", try s.ratioWith("L.beni", "L2.beni", 200, &.{"--records-in-place"}));
}

/// `f k0 … k(n-1)`, `h0 = λ⊤ → k0 ⊤`, `h_i = λ⊤ → List.push (h_(i-1) ⊤)
/// (List.length (k_i ⊤))`, answering `String.fromInt (List.length (h(n-1) ⊤))`.
fn lambdaChain(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import List\nimport String\n\n\nf : ");
    for (0..n) |i| try out.appendSlice(arena, if (i == 0) "(⊤ → List Int)" else ", (⊤ → List Int)");
    try out.appendSlice(arena, " → String\nf");
    for (0..n) |i| try out.print(arena, " k{d}", .{i});
    try out.appendSlice(arena, " =\n    h0 = λ⊤ → k0 ⊤\n");
    for (1..n) |i| try out.print(arena, "    h{d} = λ⊤ → List.push (h{d} ⊤) (List.length (k{d} ⊤))\n", .{ i, i - 1, i });
    try out.print(arena, "    String.fromInt (List.length (h{d} ⊤))\n", .{n - 1});
    return out.items;
}

// The write-set pass over the first review's C1 (`write-sets.md` §3.1,
// §6.1, §8.3 item 9): `n` lines `aᵢ = if … then aᵢ₋₁ else bᵢ₋₁` (and `bᵢ`
// the other way round) in a helper `update` calls, each reading both of the
// line before — a DAG of 2n nodes and a tree of 2ⁿ. Hash-consed terms, a
// flattened join and `diff` memoised on (term, path, Γ) make it linear; a
// pass that expanded the tree could not finish at n = 30, and §8.3 asked
// for this scenario before the pass existed (it was red then: the stage did
// not exist). `dump --stage=writes`, whose `check` is linear too.
// Calibration (ReleaseFast): see the detail line. n = 1 000.
test "the write-set pass over a chain of n doubly-read lets is linear in n" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("C.beni", try chainProgram(s.arena(), 1_000));
    try s.w.write("C2.beni", try chainProgram(s.arena(), 2_000));
    const dump = [_][]const u8{ "dump", "--stage=writes", "--jobs=1", "--platform=browser-tea" };
    const verdict = try s.ratioOf(&dump, "C.beni", "C2.beni", 1_000, &.{});
    try s.finish("the write-set pass over C1's chain", verdict);
}

/// C1's program: a `pick` helper of `n` chained `if` lines, called from a
/// `Tea.sandbox`'s `update`.
fn chainProgram(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena,
        \\import Browser
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type alias Model =
        \\    count : Int
        \\    pick : Int
        \\
        \\
        \\type Msg
        \\    = Go
        \\
        \\
        \\pick : Int, Int, Int → Int
        \\pick c x y =
        \\    a0 = x
        \\    b0 = y
        \\
    );
    for (1..n + 1) |i| try out.print(arena,
        \\    a{d} = if c == {d} then a{d} else b{d}
        \\    b{d} = if c == {d} then b{d} else a{d}
        \\
    , .{ i, i, i - 1, i - 1, i, i + n, i - 1, i - 1 });
    try out.print(arena,
        \\    a{d}
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Go →
        \\            {{ model | count = pick model.pick model.count 1 }}
        \\
        \\
        \\view : Model → Html Msg
        \\view model = <p>{{model.count}}</p>
        \\
        \\
        \\main : Browser.Program
        \\main = Tea.sandbox {{ init = λ⊤ → {{ count = 0, pick = 0 }}, update = update, view = view }}
        \\
    , .{n});
    return out.items;
}

/// `nestedPair` as a program: `main` prints whether `v` holds.
fn nestedPairApp(arena: std.mem.Allocator, depth: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Node exposing (Program)\n\n\n");
    try out.appendSlice(arena, try nestedPair(arena, depth));
    try out.appendSlice(arena, "\n\nmain : Program\nmain =\n    Node.print (if v then \"T\" else \"F\")\n");
    return out.items;
}

// A ring of `n` types closed through one schema's `via` conversion:
// `M0 → M1 → … → M(n-1) → S.Type`, and `S`'s `via` target is `M0`, with `==`
// on `M0` and `<` on `S.Type`. The ring's last link is a mention only the
// `via` target makes. A unit graph blind to it makes every `M_i` its own
// unit; a run that reads the approximation of a run below it makes the runs
// above it `partial`, and a partial run is never memoised, so each level
// re-runs the one above it — exponential (Debug: 1.3 s at n = 5, 8.4 s at 6,
// and from 7 on the step budget ran out inside a quiet run, which said a
// FALSE `not_equatable`). `Contexts.complete` adds the `via` target's
// mentions as edges before the unit runs, so the ring is one unit and one
// joint fixpoint (checker-v2.md §11.5). Calibration (ReleaseFast, CPU): see
// the scenario's detail line.
test "a ring of types closed through a `via` is one joint fixpoint, in linear time" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("V.beni", try viaRing(s.arena(), 4_000));
    try s.w.write("V2.beni", try viaRing(s.arena(), 8_000));
    const verdict = try s.ratioWith("V.beni", "V2.beni", 4_000, &.{});
    try s.finish("a ring through a via", verdict);
}

/// The ring of types closed through a `via`.
fn viaRing(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Schema exposing (Conversion)\n\n\nconv : Conversion Int M0\nconv =\n    Debug.todo \"x\"\n\n\n");
    for (0..n) |i| {
        if (i + 1 < n) {
            try out.print(arena, "type M{d}\n    = M{d} Int\n    | B{d} M{d}\n\n\n", .{ i, i, i, i + 1 });
        } else {
            try out.print(arena, "type M{d}\n    = M{d} Int\n    | B{d} S.Type\n\n\n", .{ i, i, i });
        }
    }
    try out.appendSlice(arena, "pub schema S tagged \"kind\" of\n    A as \"a\"\n        p : Int via conv\n\n\nsame : M0, M0 → Bool\nsame a b =\n    a == b\n\n\ncmp : S.Type, S.Type → Bool\ncmp a b =\n    a < b\n");
    return out.items;
}

// Not a ratio: an answer that must not depend on declaration order, measured
// here because a Debug build takes 26 s per order. `g` makes 262 comparisons
// of a 4 000-field record — about the per-group step budget (2²⁰) — and then
// `t == u` on `T = T R`; `h` is just `t == u`. A derived-context run that
// shared its asker's step budget would, with `g` first, run `T`'s context
// out inside `g`, memoise it permanently as `absent_budget`, and refuse `h` —
// three lines — with `nesting_too_deep` too; with `h` first both check. A
// run has a budget of its own and a budget run out is never memoised
// (checker-v2.md §11.5).
test "a derived context's step budget is its own, in either declaration order" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("G.beni", try budgetOrders(s.arena(), true));
    try s.w.write("H.beni", try budgetOrders(s.arena(), false));
    for ([_][]const u8{ "G.beni", "H.beni" }) |file| {
        const run = (try s.timed(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", file }, world.bulk_timeout_ms)) orelse return error.PerfRunTimedOut;
        try Perf.expectClean(run.result);
        try testing.expectEqualStrings("", std.mem.trim(u8, run.result.stderr, " \r\n"));
    }
    try s.finish("a derived context's own step budget", .{ .green = true, .detail = "both declaration orders check clean" });
}

/// The step-budget program, `g` written first or `h`.
fn budgetOrders(arena: std.mem.Allocator, g_first: bool) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias R =\n    { f0 : Int\n");
    for (1..4_000) |i| try out.print(arena, "    , f{d} : Int\n", .{i});
    try out.appendSlice(arena, "    }\n\n\ntype T\n    = T R\n\n\n");
    var g: std.ArrayList(u8) = .empty;
    try g.appendSlice(arena, "g : ");
    for (0..262) |_| try g.appendSlice(arena, "R, R, ");
    try g.appendSlice(arena, "T, T → Bool\ng");
    for (0..262) |i| try g.print(arena, " a{d} b{d}", .{ i, i });
    try g.appendSlice(arena, " t u =\n    ");
    for (0..262) |i| try g.print(arena, "(a{d} == b{d}) && ", .{ i, i });
    try g.appendSlice(arena, "(t == u)\n\n\n");
    const h = "h : T, T → Bool\nh t u =\n    t == u\n\n\n";
    if (g_first) {
        try out.appendSlice(arena, g.items);
        try out.appendSlice(arena, h);
    } else {
        try out.appendSlice(arena, h);
        try out.appendSlice(arena, g.items);
    }
    return out.items;
}

// The ring's second shape: `n` schemas, each with a `via` to its own `type`,
// each compared by its own function. Every comparison reaches one new schema,
// so rebuilding every unit once per comparison is O(n²) time and memory
// (8 000 schemas: 10.7 s and 11.6 GB, ReleaseFast). `Contexts.complete` walks
// only the types not yet completed and merges units locally, so each type and
// each `via` target is read once (checker-v2.md §11.5). The frontend's own
// cost at this size is not this scenario's.
test "many schemas with `via`s, each compared, cost linear time" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    const head = "import Schema exposing (Conversion)\n\n\n";
    const measured = "conv{d} : Conversion Int W{d}\nconv{d} =\n    Debug.todo \"c\"\n\n\ntype W{d}\n    = W{d} Int\n\n\npub schema S{d} tagged \"k\" of\n    A as \"a\"\n        p : Int via conv{d}\n\n\nf{d} : S{d}.Type, S{d}.Type → Bool\nf{d} a b =\n    a == b\n\n\n";
    const control = "conv{d} : Conversion Int W{d}\nconv{d} =\n    Debug.todo \"c\"\n\n\ntype W{d}\n    = W{d} Int\n\n\npub schema S{d} tagged \"k\" of\n    A as \"a\"\n        p : Int via conv{d}\n\n\nf{d} : S{d}.Type, S{d}.Type → Bool\nf{d} a b =\n    True\n\n\n";
    for ([_][]const u8{ "M.beni", "M2.beni", "X.beni", "X2.beni" }, [_]usize{ 4_000, 8_000, 4_000, 8_000 }, [_]bool{ true, true, false, false }) |file, n, cmp| {
        const body = if (cmp) try generate(s.arena(), n, measured, 11) else try generate(s.arena(), n, control, 11);
        try s.w.write(file, try std.mem.concat(s.arena(), u8, &.{ head, body }));
    }
    // Counted in instructions, one run of each file is exact. In CPU time
    // each file is the best of 3, the four interleaved: a load that comes
    // and goes adds time to a file and its control alike, where four blocks
    // of three runs would hand it to one of them.
    var cost: [4]u64 = @splat(std.math.maxInt(u64));
    var unit: Perf.Unit = .instructions;
    for (0..3) |_| {
        for ([_][]const u8{ "M.beni", "X.beni", "M2.beni", "X2.beni" }, &cost) |file, *slot| {
            const run = (try s.timed(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", file }, world.bulk_timeout_ms)) orelse return error.PerfRunTimedOut;
            try Perf.expectClean(run.result);
            slot.* = @min(slot.*, run.cost);
            unit = run.unit;
        }
        if (unit == .instructions) break;
    }
    // The comparisons' own cost — `complete`, the runs — over a control with
    // the same schemas and no comparison, whose frontend cost at this size
    // is super-linear and not this scenario's. That extra is a few percent
    // of each run — 13 to 26 ms of CPU beside 170 to 400 — and the noise in
    // a difference of two CPU times is of its size: judged in CPU time the
    // verdict went red about once in three runs, so a CPU-time verdict also
    // calls anything within 5 % of the control noise, and green.
    // In instructions the difference is exact: 58.5 M at n and 118.2 M at
    // 2n (2.02), and with a unit rebuild at each schema met put back,
    // 5 044 M and 20 047 M (3.97), the control unmoved (ReleaseFast).
    const small = @max(cost[0] -| cost[1], 1);
    const large = cost[2] -| cost[3];
    const green = large * 2 <= small * 5 or (unit == .cpu_ms and large * 20 <= cost[3]);
    const hundredths = large * 100 / small;
    try s.finish("many schemas with vias", .{ .green = green, .detail = try std.fmt.allocPrint(s.arena(), "extra at n=4000: {s}; at 2n: {s}; ratio {d}.{d:0>2}", .{ try s.show(small, unit), try s.show(large, unit), hundredths / 100, hundredths % 100 }) });
}

// `==` on a record literal nested d deep, `uses` times. Each use resolves d
// nested positions; walking each position's whole subtree twice more — the
// derivability walk (a `number` leaf keeps every position non-ground, so
// nothing is memoised) and the occurs walk `Resolve.step` runs on every
// structure — is quadratic. A position's walks read its parent's:
// `Resolve.State.derivable_open` holds a verdict proved over variables until
// a variable is bound, and `State.proofs` carries the parent's acyclicity
// proof to its positions. Calibration (ReleaseFast, CPU, 64 uses): walking
// every subtree takes 9.6 s at d = 1 000 and 40 s at 2 000, a ratio of 4.2;
// reading the parent's walks 0.25 / 0.52 s, 2.1. d stays under 2 100, the
// depth bound the abuse test holds.
test "derived == on a deeply nested record is linear per use" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("R.beni", try nestedRecord(s.arena(), 1_000, 64));
    try s.w.write("R2.beni", try nestedRecord(s.arena(), 2_000, 64));
    const verdict = try s.ratioWith("R.beni", "R2.beni", 1_000, &.{});
    try s.finish("derived == on a nested record", verdict);
}

// A record update unified its required record `{ ρ | f : v }` with the
// whole base: `ρ` bound to a fresh copy of the rest of the base's row and a
// merged row of every field written back, so one update of a record of n
// fields cost O(n), and n updates O(n²) — the shape of an Elm Architecture
// `update` whose model has a field per widget (issue #800). The written
// fields now meet the base's directly (checker-v2.md §6.5, amended
// 2026-10-22). Calibration (ReleaseFast, instructions): the full
// unification took 248M / 947M / 4 365M at 500 / 1 000 / 2 000 fields, a
// ratio of 3.8 and 4.6; the direct one 20M / 28M / 45M, 1.4 and 1.6.
// n = 1 000.
test "updating every field of a wide record is linear in its width" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Upd.beni", try wideUpdates(s.arena(), 1_000));
    try s.w.write("Upd2.beni", try wideUpdates(s.arena(), 2_000));
    const verdict = try s.ratio("Upd.beni", "Upd2.beni", 1_000);
    try s.finish("record updates of a wide record", verdict);
}

// Research report 145: a literal of n number fields and one update that
// writes all n cost the ownership check n²: the budget read the
// instance of the record type that the type check made for each reference,
// whole, and every later read of a field projected the record by a scan of
// its parts and compared its slot with every slot written. Each is a
// lookup now (ownership-kernel.md §8). Calibration (ReleaseFast, the
// `ownership_module` event of the file): before, 184.5 / 810.8 ms at
// 1 500 / 3 000 fields, a ratio of 4.4; after, 3.2 / 6.3 ms, 2.0. The type
// check of the same file takes 4.3 s at 3 000 and is not timed here.
// n = 1 500, and the 3 000 of the fault within 200 ms.
test "the ownership check of an update of every field of a wide record is linear in its width" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("W.beni", try wholeUpdate(s.arena(), 1_500));
    try s.w.write("W2.beni", try wholeUpdate(s.arena(), 3_000));
    const own: []const []const u8 = &.{"--records-in-place"};
    try s.finish("the checker on an update of every field", try s.eventRatio("W.beni", "W2.beni", 1_500, "ownership_module", own));
    try s.finish("the checker on an update of 3 000 fields", try s.eventBound(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--self-profile=trace.json", "--records-in-place", "W2.beni" }, "W2.beni", "ownership_module", 200));
}

// #2762: a later read of a written field that the lowering reads first
// makes a row for each pair of an update and such a read. For each field
// read of each row, `hoistsApart` scanned the list of all rows, and
// `runsBefore` copied the operands of the block for each row, so `n` rows
// cost n² with 64 units counted for each. Each is a lookup now
// (ownership-kernel.md §11). Calibration (ReleaseFast, the
// `ownership_module` event of the file, 100 updates): before, 656.2 /
// 2 629.1 ms at 1 000 / 2 000 reads, a ratio of 4.0; after, 31.4 /
// 51.4 ms, 1.6. n = 1 000 reads.
test "the ownership check of reads that are read first is linear in their number" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("H.beni", try rowsOfReads(s.arena(), 100, 1_000));
    try s.w.write("H2.beni", try rowsOfReads(s.arena(), 100, 2_000));
    const own: []const []const u8 = &.{"--records-in-place"};
    try s.finish("the checker on reads that are read first", try s.eventRatio("H.beni", "H2.beni", 1_000, "ownership_module", own));
}

// #2847: what a walk of the checker holds has a bound of its own, 2^28 bytes for the
// walk of one declaration, whatever the declaration earns
// (ownership-kernel.md §8, *What a walk holds has a bound of its own*).
// Each empty list of `h` is a root with an entry for each of the 2 001
// locations of its type, with no unit of work for them: 24 092 bytes of the
// count for one list. `h` does almost no work, so only this bound stops it.
// The largest `lists` that is judged is 11 132, and 11 133 is a limit (the
// count of bytes is exact, and it is the same number in each build). The
// two programs here are 32 and 47 lists from that edge, so that a small
// change of what a walk keeps moves no answer. It is here and not in the gates
// because of its memory: the process holds about 900 MB at the bound, 3.5
// times the bytes of the count, because the arena of a walk keeps each old
// buffer of a list that grew.
test "an ownership walk that holds more than 2^28 bytes is a limit, and one under them is judged" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    const limit_line = "limit h: the walk holds more than 268435456 bytes";
    const cases = [_]struct { lists: usize, limit: bool }{ .{ .lists = 11_100, .limit = false }, .{ .lists = 11_180, .limit = true } };
    for (cases) |c| {
        try s.w.write("Main.beni", try wideEmptyLists(s.arena(), c.lists));
        const run = try s.timed(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "Main.beni" }, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
        const at_bound = std.mem.indexOf(u8, run.result.stdout, limit_line) != null;
        const any_limit = std.mem.indexOf(u8, run.result.stdout, "limit ") != null;
        if (run.result.exit_code != 0 or at_bound != c.limit or any_limit != c.limit) {
            std.debug.print("{d} lists: wanted {s}; exit {d}:\n{s}{s}\n", .{ c.lists, if (c.limit) "the limit of the bound of what a walk holds" else "no limit", run.result.exit_code, run.result.stdout[0..@min(run.result.stdout.len, 600)], run.result.stderr[0..@min(run.result.stderr.len, 600)] });
            return error.PerfRunFailed;
        }
    }
    try s.finish("the bound of what an ownership walk holds", .{ .green = true, .detail = "11 100 wide empty lists are judged, 11 180 are a limit" });
}

// #2847, the third pass of the adversarial review: a function parameter
// `g` is handed `big`, a list of 5 000 lists, `calls` times. Each call
// adds about 780 kB to what the walk of `h` keeps: the atoms that the
// answer was handed (`Answer.base`) and the sources and the given atoms of
// the slot of `g`'s draft (`FnDraft.supply`, `FnDraft.given`), which are in
// lists behind an element. The last two were not counted before the
// review, and 556 calls were judged with 1.5 GB of peak memory. Counted,
// the largest `calls` that is judged is 342 and 343 is a limit; the two
// programs here are 22 and 28 calls from that edge.
test "an ownership walk whose function parameter is handed a large list many times is a limit of the bytes it holds" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    const limit_line = "limit h: the walk holds more than 268435456 bytes";
    const cases = [_]struct { calls: usize, limit: bool }{ .{ .calls = 320, .limit = false }, .{ .calls = 370, .limit = true } };
    for (cases) |c| {
        try s.w.write("Main.beni", try paramHandedMany(s.arena(), c.calls));
        const run = try s.timed(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "Main.beni" }, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
        const at_bound = std.mem.indexOf(u8, run.result.stdout, limit_line) != null;
        const any_limit = std.mem.indexOf(u8, run.result.stdout, "limit ") != null;
        if (run.result.exit_code != 0 or at_bound != c.limit or any_limit != c.limit) {
            std.debug.print("{d} calls: wanted {s}; exit {d}:\n{s}{s}\n", .{ c.calls, if (c.limit) "the limit of the bound of what a walk holds" else "no limit", run.result.exit_code, run.result.stdout[0..@min(run.result.stdout.len, 600)], run.result.stderr[0..@min(run.result.stderr.len, 600)] });
            return error.PerfRunFailed;
        }
    }
    try s.finish("the bytes of a function parameter's draft", .{ .green = true, .detail = "320 calls are judged, 370 are a limit" });
}

/// `h` makes `big`, a list of 5 000 lists, and hands it to its function
/// parameter `g` `calls` times.
fn paramHandedMany(arena: std.mem.Allocator, calls: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Node\n\n\nh : (List (List Int) → Int), Int → Int\nh g k =\n");
    for (0..5000) |i| try out.print(arena, "    l{d} = [ {d} ]\n", .{ i, i });
    try out.appendSlice(arena, "    big = [ ");
    for (0..5000) |i| try out.print(arena, "{s}l{d}", .{ if (i == 0) "" else ", ", i });
    try out.appendSlice(arena, " ]\n");
    for (0..calls) |i| try out.print(arena, "    p{d} = g big\n", .{i});
    try out.appendSlice(arena, "    k + p0\n\n\ncount : List (List Int) → Int\ncount xs = List.length xs\n\n\nmain : Node.Program\nmain = Node.print (String.fromInt (h count 1))\n");
    return out.items;
}

/// `h` binds `lists` empty lists of a type of 2 001 locations, and answers
/// its number: a walk that holds many bytes for almost no work.
fn wideEmptyLists(arena: std.mem.Allocator, lists: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Node\n\n\ntype alias BigR =\n");
    for (0..1000) |i| try out.print(arena, "    b{d} : List Int\n", .{i});
    try out.appendSlice(arena, "\n\ntype Big\n    = Big BigR\n\n\nh : Int → Int\nh k =\n");
    for (0..lists) |i| try out.print(arena, "    a{d} : List Big\n    a{d} = []\n", .{ i, i });
    try out.appendSlice(arena, "    k\n\n\nmain : Node.Program\nmain = Node.print (String.fromInt (h 1))\n");
    return out.items;
}

/// The command helper of #3293 over a `Ref` of a record of `fields`
/// number fields: `knob world turn = Cmd.perform λ_ → Ref.update world turn`.
fn wideCellHelper(arena: std.mem.Allocator, fields: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Cmd exposing (Cmd)\nimport Ref exposing (Ref)\n\n\ntype alias World =\n");
    for (0..fields) |i| try out.print(arena, "    f{d} : Int\n", .{i});
    try out.appendSlice(arena, "\n\npub knob : Ref World, (World → World) → Cmd ()\nknob world turn = Cmd.perform λ_ → Ref.update world turn\n");
    return out.items;
}

// #3293: a command helper over a `Ref` of a record of n fields. The
// closure renews every field of the cell with the answer of the `turn`
// it captured, and `Cmd.perform` is a holder the walk does not follow.
// Each field read every entry of the answer, so the supply of each slot and
// each later read cost n² and the walk n³: 32 fields were a limit
// (ownership-kernel.md §8, *A renewal that a holder the walk does not
// follow makes*). Now 256 fields are judged with no limit line, and the
// walk is about linear. Calibration (ReleaseFast, the `ownership_module`
// event of the file, best of 3): before, a limit from 32 fields on, reached
// in 14.4 ms at 256; after, 5.8 ms at 256 with no limit. The bound is
// 60 ms.
test "the ownership check of a command helper over a cell of a wide record is judged within its budget" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("W.beni", try wideCellHelper(s.arena(), 256));
    const args = [_][]const u8{ "dump", "--stage=ownership", "--jobs=1", "--platform=browser-inline", "--self-profile=trace.json", "W.beni" };
    const run = try s.timed(&args, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
    if (run.result.exit_code != 0 or std.mem.indexOf(u8, run.result.stdout, "limit ") != null) {
        std.debug.print("256 fields: wanted no limit; exit {d}:\n{s}{s}\n", .{ run.result.exit_code, run.result.stdout[0..@min(run.result.stdout.len, 600)], run.result.stderr[0..@min(run.result.stderr.len, 600)] });
        return error.PerfRunFailed;
    }
    try s.finish("the checker on a command helper over a cell of 256 fields", try s.eventBound(&args, "W.beni", "ownership_module", 60));
}

// #2711: the writers of a cell run to a fixed point at each switch point
// (`runWritersFix`), and between two runs the state of each cell is made
// again (`cellAtoms`): the atoms of its latest version, each once, in one
// order. A version that many runs made names each cell many times, and all
// the atoms were sorted before the repeats went: 2 700 atoms for 60 that
// differ at 20 fibers, three quarters of the instructions of the walk. The
// repeats go first now. The walk spends its whole budget and ends as a
// limit, so the time is that of one budget. Calibration (ReleaseFast, the
// `ownership_module` event of the file): before, 481 ms; after, 162 ms.
// The bound is 300 ms.
test "the ownership check of fibers that write one cell does not sort the repeats of an atom" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("F.beni", try fibersOfOneCell(s.arena(), 20));
    try s.finish("the checker on 20 fibers that turn the lists of one cell", try s.eventBound(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json", "F.beni" }, "F.beni", "ownership_module", 300));
}

// The other side of #2711's change (its adversarial review): a cell that
// fibers only read has a state with no repeat, so the pass that drops them
// is extra work, and the sort must stay the stable one. The atoms come
// almost in order, a few rising runs, which a merge sort joins cheaply; an
// unstable sort moved these 48-byte atoms nine times as much. 60 cells of 40
// lists, a fiber that reads each, and one switch point: the walk ends as a
// limit. Calibration (ReleaseFast, the `ownership_module` event of the
// file): with an unstable sort after the pass, 466.5 ms; with the stable
// sort after the pass, 124.0 ms. Before the change the walk took 111 ms.
// The bound is 300 ms.
test "the ownership check of cells that fibers only read sorts their states as before" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("G.beni", try cellsOnlyRead(s.arena(), 60, 40));
    try s.finish("the checker on 60 cells that fibers only read", try s.eventBound(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json", "G.beni" }, "G.beni", "ownership_module", 300));
}

// #2981: n fibers that each read one cell, spawned one after another. Each
// spawn is a switch point, where every earlier reader ran again, and the
// check of each writer and reader made and compared the states of every
// writer's cell: n² reader runs, n² reads for each later write, n³ slices.
// A reader whose capture reads as it did at its last run, in the same
// context, with no write and no probe since, does not run again now
// (`readerSame`), and a state is kept once by its number. Calibration
// (ReleaseFast, the `ownership_module` event of the file, two runs each):
// before, 6 975 and 6 844 ms, a limit (the budget ran out); after, 26.7 ms
// twice, wholly accepted. The bound is 300 ms.
test "the ownership check of many fibers that read one cell does not run each reader at each spawn" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("R.beni", try readersOfOneCell(s.arena(), 640));
    try s.finish("the checker on 640 fibers that read one cell", try s.eventBound(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json", "R.beni" }, "R.beni", "ownership_module", 300));
}

/// `n` fibers that each read the one list of a cell, each spawned on a line
/// of its own, then joined (blind round GZ's `sp640`, #2981).
fn readersOfOneCell(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Io\nimport List\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\nimport Task\n\n\nrun : ⊤ → Int\nrun ⊤ =\n    r = Ref.make [ 0 ]\n");
    for (0..n) |i| try out.print(arena, "    g{d} = Task.spawn λ⊤ → Ref.with r List.length\n", .{i});
    try out.appendSlice(arena, "    ");
    for (0..n) |i| try out.print(arena, "{s}Task.join g{d}", .{ if (i == 0) "" else " + ", i });
    try out.appendSlice(arena, "\n\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (String.fromInt (run ⊤))\n");
    return out.items;
}

/// `cells` cells that each hold a record of `fields` lists, a fiber for
/// each cell that reads one list of it, and one switch point.
fn cellsOnlyRead(arena: std.mem.Allocator, cells: usize, fields: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Io\nimport List\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\nimport Task\n\n\ntype alias W =\n");
    for (0..fields) |i| try out.print(arena, "    g{d} : List Int\n", .{i});
    try out.appendSlice(arena, "\n\nrun : ⊤ → Int\nrun ⊤ =\n");
    for (0..cells) |c| {
        try out.print(arena, "    r{d} = Ref.make", .{c});
        for (0..fields) |i| try out.print(arena, "{s} g{d} = [ {d} ]", .{ if (i == 0) " {" else ",", i, i });
        try out.appendSlice(arena, " }\n");
    }
    for (0..cells) |c| try out.print(arena, "    f{d} = Task.spawn λ⊤ → Ref.with r{d} λx → List.length x.g{d}\n", .{ c, c, c % fields });
    try out.appendSlice(arena, "    Task.yieldNow ⊤\n    ");
    for (0..cells) |c| try out.print(arena, "{s}Task.join f{d}", .{ if (c == 0) "" else " + ", c });
    try out.appendSlice(arena, "\n\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (String.fromInt (run ⊤))\n");
    return out.items;
}

// The second uncounted sort of #2711: each write of more than 32 atoms is
// indexed by root and entry (`indexWrite`), and the index sorted the write's
// atoms. The writes of fibers that push onto one list of a cell name their
// atoms newest first, the exact reverse of that order: 1 400 atoms a write
// at 100 fibers, and the sort was three tenths of the instructions of the
// walk. Each run in reverse is turned now, and a list in order by then is
// not sorted. The walk spends its whole budget and ends as a limit; so does
// the control, 60 fibers that turn the lists of one cell, which index no
// write. The scenario bounds the one against the other, because the change
// takes a quarter of the time and a bound in ms that near moves with the
// load of the machine (the review of the change). Calibration (ReleaseFast,
// the `ownership_module` event, two runs each): before, 630.2 ms against
// 411.7 ms and 633.7 against 393.6, ratios 1.53 and 1.61; after, 479.0
// against 400.2 and 493.4 against 431.3, ratios 1.20 and 1.14. The bound is
// 1.38.
test "the ownership check of fibers that push onto one list does not sort a write that comes in reverse" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("P.beni", try fibersThatPush(s.arena(), 100));
    try s.w.write("C.beni", try fibersOfOneCell(s.arena(), 60));
    try s.finish("the checker on 100 fibers that push onto one list of a cell", try s.eventAgainst(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json" }, "P.beni", "C.beni", "ownership_module", 1.38));
}

/// `n` fibers that each push onto the one list of a cell (#2711).
fn fibersThatPush(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Io\nimport List\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\nimport Task\n\n\nrun : ⊤ → Int\nrun ⊤ =\n    log = Ref.make [ 0 ]\n");
    for (0..n) |i| try out.print(arena, "    f{d} = Task.spawn λ⊤ → Ref.update log λl → List.push l {d}\n", .{ i, i });
    for (0..n) |i| try out.print(arena, "    Task.join f{d}\n", .{i});
    try out.appendSlice(arena, "    Ref.with log List.length\n\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (String.fromInt (run ⊤))\n");
    return out.items;
}

/// `n` fibers that each turn the two lists of one cell and push onto one
/// of them (#2711).
fn fibersOfOneCell(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Io\nimport List\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\nimport Task\n\n\nrun : ⊤ → Int\nrun ⊤ =\n    r = Ref.make ( [ 0 ], [ 1 ] )\n");
    for (0..n) |i| try out.print(arena, "    f{d} = Task.spawn λ⊤ → Ref.update r λ( a, b ) → ( b, List.push a {d} )\n", .{ i, i });
    for (0..n) |i| try out.print(arena, "    Task.join f{d}\n", .{i});
    try out.appendSlice(arena, "    Ref.with r λp →\n        case p of\n            ( a, b ) →\n                List.length a + List.length b\n\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (String.fromInt (run ⊤))\n");
    return out.items;
}

// #3036: a write that takes a function (`Ref.update`), then an `if` whose
// `then` arm holds the next level, nested n deep: the cell's version after
// each level is a join of the one below and the one before, so the walk of
// the read at the end met, at each join, every atom of the joins below it
// again, and climbed each one's context to the arm (ownership-kernel.md
// §8, *A climb of the arms is a few steps*, *A join keeps the run of an arm
// that is a join of arms inside it*). The two forms of the fault, an `if`
// on an `Int` 400 deep and a `case` on a list 300 deep. Calibration
// (ReleaseFast, the `ownership_module` event of the file): before, 6 673 ms
// and 3 286 ms, each a limit; after, 160 ms and 125 ms, each a limit of steps
// (at 100 deep the `if` is judged, in 0.1 s), and 281 ms and 136 ms on a
// loaded machine. The bound is 1 500 ms.
test "the ownership check of writes before arms nested deep is bounded in time" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("I.beni", try nestedArmWrites(s.arena(), 400, false));
    try s.w.write("L.beni", try nestedArmWrites(s.arena(), 300, true));
    const args = [_][]const u8{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json" };
    try s.finish("the checker on writes before ifs 400 deep", try s.eventBound(&(args ++ [_][]const u8{"I.beni"}), "I.beni", "ownership_module", 1_500));
    try s.finish("the checker on writes before cases on a list 300 deep", try s.eventBound(&(args ++ [_][]const u8{"L.beni"}), "L.beni", "ownership_module", 1_500));
}

/// `go` writes the cell `r` with `Ref.update` and then holds the next level
/// in an arm, `n` deep: an `if k > i` whose `then` arm holds it, or
/// (`list`) a `case` on a list whose `[ y, …rest ]` arm holds it and reads
/// `rest` next. The other arm answers a number.
fn nestedArmWrites(arena: std.mem.Allocator, n: usize, list: bool) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import List\nimport Io\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\n\n\n");
    try out.appendSlice(arena, if (list) "go : Ref (List Int), List Int → Int\ngo r xs0 =\n" else "go : Ref (List Int), Int → Int\ngo r k =\n");
    const step: usize = if (list) 8 else 4;
    for (1..n + 1) |i| {
        const ind = 4 + (i - 1) * step;
        try out.appendNTimes(arena, ' ', ind);
        try out.print(arena, "Ref.update r λl → List.push l {d}\n", .{i});
        try out.appendNTimes(arena, ' ', ind);
        if (list) {
            try out.print(arena, "case xs{d} of\n", .{i - 1});
            try out.appendNTimes(arena, ' ', ind + 4);
            try out.print(arena, "[ y{d}, …xs{d} ] →\n", .{ i, i });
        } else try out.print(arena, "if k > {d} then\n", .{i});
    }
    try out.appendNTimes(arena, ' ', 4 + n * step);
    try out.appendSlice(arena, "Ref.with r List.length\n");
    var i = n;
    while (i >= 1) : (i -= 1) {
        const ind = 4 + (i - 1) * step;
        try out.appendSlice(arena, "\n");
        try out.appendNTimes(arena, ' ', if (list) ind + 4 else ind);
        try out.appendSlice(arena, if (list) "[] →\n" else "else\n");
        try out.appendNTimes(arena, ' ', if (list) ind + 8 else ind + 4);
        try out.print(arena, "{d}\n", .{i});
    }
    try out.print(arena, "\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (String.fromInt (go (Ref.make []) {s}))\n", .{if (list) try std.fmt.allocPrint(arena, "(List.range 1 {d})", .{n}) else "3"});
    return out.items;
}

// #3277: sequential `case`s, each on the answer of a helper that writes the
// record it is handed (`b{i+1} = case apply{i} b{i} k of Ok nb → nb; Err p
// → { b{i} | log = List.push b{i}.log p }`). Each line's record is a new
// name whose run holds every older name of its cells, and each later read
// of a part copied that run for each write before it: n³ units. A run that
// is old for the write is a unit now (ownership-kernel.md §8, *A later read
// leaves out the runs that are old for the write*); what is left is
// quadratic (#3298). A later read whose floor holds no name of the write is
// a unit too (*A later read that holds no name the write can have is no
// pair*). Four forms: a `Result`, a `Maybe`, helpers of another module,
// and a page's `update`. Calibration (ReleaseFast, the `ownership_module`
// event of the file's module): before the old-run rule, each a limit from
// about 34 lines; after it, 60 lines of each form in 87, 78, 80 and 84 ms,
// and 80 lines a limit (129-137 ms to it; 64 lines in 103-109 ms). With
// the floors, 80 lines of each form in 127-137 ms, 64 in 79-83 ms. The
// bound is 250 ms.
test "the ownership check of sequential cases on helpers that write is bounded in time" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("R.beni", try sequentialCases(s.arena(), 80, .result));
    try s.w.write("M.beni", try sequentialCases(s.arena(), 80, .maybe));
    try s.w.write("C/Main.beni", try sequentialCases(s.arena(), 80, .other_module));
    try s.w.write("C/Helpers.beni", try sequentialCases(s.arena(), 80, .helpers));
    try s.w.write("P.beni", try sequentialCases(s.arena(), 80, .page));
    const args = [_][]const u8{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--self-profile=trace.json" };
    try s.finish("the checker on 80 cases on a Result", try s.eventBound(&(args ++ [_][]const u8{ "--platform=node", "R.beni" }), "R.beni", "ownership_module", 250));
    try s.finish("the checker on 80 cases on a Maybe", try s.eventBound(&(args ++ [_][]const u8{ "--platform=node", "M.beni" }), "M.beni", "ownership_module", 250));
    try s.finish("the checker on 80 cases on helpers of another module", try s.eventBound(&(args ++ [_][]const u8{ "--platform=node", "C" }), "C/Main.beni", "ownership_module", 250));
    try s.finish("the checker on 80 cases in a page's update", try s.eventBound(&(args ++ [_][]const u8{ "--platform=browser-inline", "P.beni" }), "P.beni", "ownership_module", 250));
}

// #3343: the same chain on a `Result`, 108 lines. `fewReadings` left out no
// reading of any run of it and counted a lookup for each atom of each run
// it read; one pass now keeps a run's names and finds the groups of its
// readings (ownership-kernel.md §8, *A run keeps few readings of a name*,
// amended 2026-12-29). Calibration (ReleaseFast, the `ownership_module`
// event, azathoth): before, 104 lines were judged and 106 a limit; after,
// 112 lines are judged and 114 a limit, and 108 lines take 190 ms on a
// loaded machine. The run must exit 0, so a limit fails the scenario. The
// bound is 400 ms.
test "the ownership check of 108 sequential cases on a Result is judged in bounded time" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("R.beni", try sequentialCases(s.arena(), 108, .result));
    const args = [_][]const u8{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--self-profile=trace.json", "--platform=node", "R.beni" };
    try s.finish("the checker on 108 cases on a Result", try s.eventBound(&args, "R.beni", "ownership_module", 400));
}

// #3298: the same chain, 200 lines of each form, judged. The owner took
// n² for these chains on 2026-12-31 and raised the budget of a declaration
// from 2²⁵ to 2²⁷ units (ownership-kernel.md §8, amended 2026-12-31), so
// that 200 lines are judged in about a second; an escape of a write is read
// by its roots and the test that a value's parts are apart is made once.
// Calibration (ReleaseFast LLVM, the `ownership_module` event, lowest of 3):
// before, each form a limit from about 110 lines, and 200 lines past the
// budget in 660-710 ms on a quiet machine (1 000-1 070 ms with no budget on a
// loaded one); after, judged in 990-1 020 ms on that loaded machine, 96 to
// 102 million units of the 134 million. #3474 (the memos of a run met or
// deduplicated again): the Result form at 200 lines in 9.3% fewer
// instructions (5.36 G against 5.91 G), and about 8% less time (552 ms
// against master's 600 on a machine of load 20). The runs must exit 0, so
// a limit fails the scenario. The bound is 1 400 ms.
test "the ownership check of 200 sequential cases is judged in bounded time" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("R.beni", try sequentialCases(s.arena(), 200, .result));
    try s.w.write("M.beni", try sequentialCases(s.arena(), 200, .maybe));
    try s.w.write("C/Main.beni", try sequentialCases(s.arena(), 200, .other_module));
    try s.w.write("C/Helpers.beni", try sequentialCases(s.arena(), 200, .helpers));
    try s.w.write("P.beni", try sequentialCases(s.arena(), 200, .page));
    const args = [_][]const u8{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--self-profile=trace.json" };
    try s.finish("the checker on 200 cases on a Result", try s.eventBound(&(args ++ [_][]const u8{ "--platform=node", "R.beni" }), "R.beni", "ownership_module", 1_400));
    try s.finish("the checker on 200 cases on a Maybe", try s.eventBound(&(args ++ [_][]const u8{ "--platform=node", "M.beni" }), "M.beni", "ownership_module", 1_400));
    try s.finish("the checker on 200 cases on helpers of another module", try s.eventBound(&(args ++ [_][]const u8{ "--platform=node", "C" }), "C/Main.beni", "ownership_module", 1_400));
    try s.finish("the checker on 200 cases in a page's update", try s.eventBound(&(args ++ [_][]const u8{ "--platform=browser-inline", "P.beni" }), "P.beni", "ownership_module", 1_400));
}

const CasesForm = enum { result, maybe, other_module, helpers, page };

/// `n` sequential `case`s on the answers of helpers that write the record
/// they are handed (#3277), in one of four forms; `.helpers` is the other
/// module of `.other_module`.
fn sequentialCases(arena: std.mem.Allocator, n: usize, form: CasesForm) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    const bank = "type alias Bank =\n    log : List String\n    n : Int\n\n\n";
    const chk = "chk : Int → Result String Int\nchk k = if k > 0 then Ok k else Err \"bad\"\n\n\n";
    switch (form) {
        .result => try out.print(arena, "import List\nimport Node exposing (Program)\nimport String\n\n\n{s}{s}", .{ bank, chk }),
        .maybe => try out.print(arena, "import List\nimport Node exposing (Program)\nimport String\n\n\n{s}look : Bank, Int → Maybe Bank\nlook bank k = if k > 0 then Just {{ bank | log = List.push bank.log \"w\", n = k }} else Nothing\n\n\n", .{bank}),
        .other_module => try out.appendSlice(arena, "import Helpers exposing (Bank)\nimport List\nimport Node exposing (Program)\nimport String\n\n\n"),
        .helpers => try out.print(arena, "import List\n\n\npub {s}{s}", .{ bank, chk }),
        .page => try out.print(arena, "import Html exposing (Html)\nimport List\nimport String\nimport Tea\n\n\ntype Msg\n    = Step Int\n\n\n{s}type alias Model =\n    bank : Bank\n    clicks : Int\n\n\n{s}", .{ bank, chk }),
    }
    if (form != .helpers) {
        const ind: usize = if (form == .page) 12 else 4;
        if (form == .page) {
            try out.appendSlice(arena, "update : Msg, Model → Model\nupdate msg m =\n    case msg of\n        Step k →\n            b0 = m.bank\n");
        } else {
            try out.appendSlice(arena, "step : Bank, Int → Bank\nstep b0 k =\n");
        }
        for (0..n) |i| {
            const callee = switch (form) {
                .maybe => try std.fmt.allocPrint(arena, "look b{d}", .{i}),
                .other_module => try std.fmt.allocPrint(arena, "Helpers.apply{d} b{d}", .{ i, i }),
                else => try std.fmt.allocPrint(arena, "apply{d} b{d}", .{ i, i }),
            };
            const maybe = form == .maybe;
            const ok: []const u8 = if (maybe) "Just" else "Ok";
            const err: []const u8 = if (maybe) "Nothing" else try std.fmt.allocPrint(arena, "Err p{d}", .{i});
            const pushed: []const u8 = if (maybe) "\"none\"" else try std.fmt.allocPrint(arena, "p{d}", .{i});
            try out.appendNTimes(arena, ' ', ind);
            try out.print(arena, "b{d} =\n", .{i + 1});
            try out.appendNTimes(arena, ' ', ind + 4);
            try out.print(arena, "case {s} (k - {d}) of\n", .{ callee, i % 4 });
            try out.appendNTimes(arena, ' ', ind + 8);
            try out.print(arena, "{s} nb{d} →\n", .{ ok, i });
            try out.appendNTimes(arena, ' ', ind + 12);
            try out.print(arena, "nb{d}\n\n", .{i});
            try out.appendNTimes(arena, ' ', ind + 8);
            try out.print(arena, "{s} →\n", .{err});
            try out.appendNTimes(arena, ' ', ind + 12);
            try out.print(arena, "{{ b{d} | log = List.push b{d}.log {s} }}\n", .{ i, i, pushed });
        }
        try out.appendNTimes(arena, ' ', ind);
        if (form == .page) {
            try out.print(arena, "{{ m | bank = b{d}, clicks = m.clicks + 1 }}\n\n\n", .{n});
            try out.appendSlice(arena, "view : Model → Html Msg\nview m =\n    <main>\n        <button id=\"a\" onClick={Step 1}>a</button>\n        <p id=\"out\">{String.join m.bank.log \",\" ++ \" \" ++ String.fromInt m.clicks}</p>\n    </main>\n\n\nmain : Tea.Program\nmain = Tea.sandbox { init = λ⊤ → { bank = { log = [], n = 0 }, clicks = 0 }, update = update, view = view }\n");
        } else {
            try out.print(arena, "b{d}\n\n\n", .{n});
            try out.appendSlice(arena, "show : Bank → String\nshow b = String.join b.log \",\" ++ \" \" ++ String.fromInt b.n\n\n\nmain : Program\nmain = Node.printLines (List.map [ 1, 3, 5 ] λk → show (step { log = [], n = 0 } k))\n");
        }
    }
    if (form == .maybe or form == .other_module) return out.items;
    for (0..n) |i| try out.print(arena, "\n\n{s}apply{d} : Bank, Int → Result String Bank\napply{d} bank k =\n    a = (chk (k - {d}))?\n    Ok {{ bank | log = List.push bank.log \"w{d}\", n = a }}\n", .{ if (form == .helpers) "pub " else "", i, i, i % 3, i });
    return out.items;
}

// #3039: two chained wide joins. `j0` is a `case` 60 wide nested two deep
// (3 600 leaves, each a list), `j1` the same with every third leaf `j0`,
// then a write of `j1`: the run of `j1` is about 1.2 million atoms, each
// met with its arm. The write's index sorted that run, and counted
// nothing for it (seven tenths of the walk); the work done after the
// budget was passed made a run of the whole anyway; and the arena kept
// each old buffer of the lists that grew (ownership-kernel.md §8, *A
// write of more than 32 atoms is indexed*, *Work past the budget is not
// done*, *What it is not*). Calibration (ReleaseFast, the
// `ownership_module` event of the file, and the peak memory of the
// process, on a loaded machine): before, 3 582 ms and 1.1 GB, a limit of
// the bytes the walk holds; after, 839 ms and 395 MB, the same limit. The
// bounds are 1 500 ms and 700 MB.
test "the ownership check of chained wide joins reaches its limit in bounded time and memory" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("J.beni", try chainedWideJoins(s.arena(), 60));
    const args = [_][]const u8{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json", "J.beni" };
    try s.finish("the checker on two chained joins 60 wide", try s.eventBound(&args, "J.beni", "ownership_module", 1_500));
    const run = try s.timed(&args, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
    try Perf.expectClean(run.result);
    const bound_kb = 700 * 1024;
    const kb = run.result.max_rss_kb orelse {
        try s.finish("the memory of the checker on two chained joins 60 wide", .{ .green = true, .detail = "no peak memory on this platform" });
        return;
    };
    try s.finish("the memory of the checker on two chained joins 60 wide", .{
        .green = kb <= bound_kb,
        .detail = try std.fmt.allocPrint(s.arena(), "{d} MB at its peak, bound {d} MB", .{ kb / 1024, bound_kb / 1024 }),
    });
}

// #3040: the same shape 140 wide. Each inner join of `j1` is a run of
// about 920 000 atoms, 47 of its arms the run of `j0` met with their arm,
// made unique and thinned in two tables keyed by the 48-byte atoms (111 MB
// each) and 108 bytes of state for each name, none of it counted toward the
// bytes the walk holds, and each lookup hashed by Wyhash. The tables hold the
// places of the atoms now, a state is made only for a name of two readings
// or more, and they count (ownership-kernel.md §8, *The tables of a run
// hold its places, and the walk counts them*). Calibration (ReleaseFast, the
// `ownership_module` event, the peak memory of the process, a quiet
// machine): before, 985 ms and 789 MB, a limit of the walk's bytes; after,
// 437 ms and 406 MB, the same limit. The bounds are 850 ms and 560 MB.
test "the ownership check of chained joins 140 wide reaches its limit in bounded time and memory" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("J.beni", try chainedWideJoins(s.arena(), 140));
    const args = [_][]const u8{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json", "J.beni" };
    try s.finish("the checker on two chained joins 140 wide", try s.eventBound(&args, "J.beni", "ownership_module", 850));
    const run = try s.timed(&args, world.bulk_timeout_ms) orelse return error.PerfRunTimedOut;
    try Perf.expectClean(run.result);
    const bound_kb = 560 * 1024;
    const kb = run.result.max_rss_kb orelse {
        try s.finish("the memory of the checker on two chained joins 140 wide", .{ .green = true, .detail = "no peak memory on this platform" });
        return;
    };
    try s.finish("the memory of the checker on two chained joins 140 wide", .{
        .green = kb <= bound_kb,
        .detail = try std.fmt.allocPrint(s.arena(), "{d} MB at its peak, bound {d} MB", .{ kb / 1024, bound_kb / 1024 }),
    });
}

/// `f` binds 60 lists, then `j0`, a `case` `width` wide nested two deep
/// whose leaves are the lists, then `j1`, the same with every third leaf
/// `j0`, and pushes onto `j1`.
fn chainedWideJoins(arena: std.mem.Allocator, width: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Io\nimport List\nimport Maybe\nimport Node exposing (Program)\nimport String\n\n\nf : List Int → Int\nf sel =\n");
    for (0..60) |k| try out.print(arena, "    v{d} = [ {d}, {d} ]\n", .{ k, k, k + 1 });
    var leaf: usize = 0;
    for (0..2) |q| {
        try out.print(arena, "    j{d} =\n        case Maybe.withDefault (List.get sel 0) 0 of\n", .{q});
        for (0..width) |a| {
            if (a == width - 1) try out.appendSlice(arena, "            _ →\n") else try out.print(arena, "            {d} →\n", .{a});
            try out.appendSlice(arena, "                case Maybe.withDefault (List.get sel 1) 0 of\n");
            for (0..width) |b| {
                if (b == width - 1) try out.appendSlice(arena, "                    _ →\n") else try out.print(arena, "                    {d} →\n", .{b});
                if (q == 1 and leaf % 3 == 0) try out.appendSlice(arena, "                        j0\n") else try out.print(arena, "                        v{d}\n", .{leaf % 60});
                leaf += 1;
                if (b != width - 1) try out.appendSlice(arena, "\n");
            }
            if (a != width - 1) try out.appendSlice(arena, "\n");
        }
    }
    try out.appendSlice(arena, "    w = List.push j1 9\n    List.sum w\n\n\nmain : Program\nmain = Io.run λ⊤ → Node.print (String.fromInt (f [ 1, 1 ]))\n");
    return out.items;
}

// #2962: a chain of calls that each write a record in one arm of a callee
// and answer it as it was in the other, `rᵢ = Maybe.withDefault
// (Maybe.map k (bump rᵢ₋₁ _)) rᵢ₋₁` (ownership-kernel.md §6 rule 7, *A
// callee's arms*), held each cell once for each later write that made its
// name old: the n-th line's value held about n²/2 atoms, and the walk grew
// as n³. A run keeps each name of a cell once now (§8, *A run keeps each
// name of a cell once*). The control is the same chain with no arms,
// `rᵢ = bump rᵢ₋₁ i`. Calibration (ReleaseFast, the `ownership_module`
// event, 240 lines): before, the walk passed its budget (712 ms, a limit)
// against 14 ms of the control; after, 110 ms against 15 ms, a ratio of
// 7.3. At 120 lines: 409 ms before, 31 ms after.
test "the ownership check of a chain of calls applied by their arms is not cubic in its length" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("A.beni", try armsChain(s.arena(), 240, true));
    try s.w.write("B.beni", try armsChain(s.arena(), 240, false));
    try s.finish("the checker on a chain of 240 calls applied by their arms", try s.eventAgainst(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json" }, "A.beni", "B.beni", "ownership_module", 20));
}

/// A function of `lines` lines, each of which writes the record of the
/// line before: through `Maybe.map` and `Maybe.withDefault`, whose arms
/// the caller applies (`arms`), or by a direct call.
fn armsChain(arena: std.mem.Allocator, lines: usize, arms: bool) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Maybe\nimport Node exposing (Program)\nimport String\n\n\ntype alias R =\n    n : Int\n    xs : List Int\n\n\nbump : R, Int → R\nbump r k = { r | n = r.n + k }\n\n\nstep : Maybe Int, R → R\nstep k r0 =\n");
    for (1..lines + 1) |i| {
        if (arms) {
            try out.print(arena, "    r{d} = Maybe.withDefault (Maybe.map k (bump r{d} _)) r{d}\n", .{ i, i - 1, i - 1 });
        } else {
            try out.print(arena, "    r{d} = bump r{d} {d}\n", .{ i, i - 1, i });
        }
    }
    try out.print(arena, "    r{d}\n\n\nmain : Program\nmain = Node.printLines [ String.fromInt (step (Just 2) {{ n = 1, xs = [ 1 ] }}).n ]\n", .{lines});
    return out.toOwnedSlice(arena);
}

// #2965: a chain of value-giving `if`s that each write the value in one arm
// and answer it as it was in the other, `eᵢ = if k > i then List.push eᵢ₋₁ i
// else eᵢ₋₁` (or a record update in the arm), read each older name through
// each later version on some way, and walked each join of the chain again at
// each line and for each write: the walk grew about 2× every 4 lines, and 40
// lines of lists (20 of records) passed the budget. A run keeps few readings
// of a name, a join is walked once, and the later reads of a write walk each
// value once now (ownership-kernel.md §8). And a chain of `if k > i then
// Ref.set r [ i ] else ⊤` statements, whose version of the cell after the
// chain is a join as deep as the chain, gave the walk up at 65 lines
// (`readCapsNow`, §13 item 5): it reads each value once at no depth bound
// now. The control is a list chain of 40 lines, and `check` exits 1 at a
// limit, so each chain must be judged and accepted. Calibration (ReleaseFast,
// the `ownership_module` event): before, each passed its budget (160 lists
// 463 ms, 40 records 185 ms, 80 stores 272 ms); after, 112 ms, 101 ms and
// 39 ms against 6 ms of the control.
test "the ownership check of a chain of value-giving ifs that write is not exponential in its length" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("L.beni", try ifChain(s.arena(), .list, 160, true));
    try s.w.write("LD.beni", try ifChain(s.arena(), .list, 160, false));
    try s.w.write("R.beni", try ifChain(s.arena(), .record, 40, true));
    try s.w.write("L40.beni", try ifChain(s.arena(), .list, 40, true));
    try s.w.write("S.beni", try ifChain(s.arena(), .store, 80, true));
    // `check` exits 1 at a limit or a refusal: each chain must be judged and accepted.
    const args: []const []const u8 = &.{ "check", "--no-cache", "--records-in-place", "--jobs=1", "--platform=node", "--self-profile=trace.json" };
    try s.finish("the checker on a chain of 160 ifs that push", try s.eventAgainst(args, "L.beni", "LD.beni", "ownership_module", 40));
    try s.finish("the checker on a chain of 40 ifs that update a record", try s.eventAgainst(args, "R.beni", "L40.beni", "ownership_module", 30));
    try s.finish("the checker on a chain of 80 ifs that store into a cell", try s.eventAgainst(args, "S.beni", "L40.beni", "ownership_module", 20));
}

/// A function of `lines` lines, each of which writes the value of the line
/// before in one arm of an `if` and answers it as it was in the other
/// (`arms`), or writes it with no `if`: a push onto a list, an update of a
/// record, or a store into a cell (a statement; the value is the cell).
fn ifChain(arena: std.mem.Allocator, kind: enum { list, record, store }, lines: usize, arms: bool) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Io\nimport List\nimport Node exposing (Program)\nimport Ref exposing (Ref)\nimport String\n\n\ntype alias E =\n    size : Int\n    t : Int\n\n\nt : Int → String\nt k =\n");
    switch (kind) {
        .list => try out.appendSlice(arena, "    e0 = [ k ]\n"),
        .record => try out.appendSlice(arena, "    e0 = { size = 1, t = k }\n"),
        .store => try out.appendSlice(arena, "    r = Ref.make [ 1, 2 ]\n"),
    }
    for (1..lines + 1) |i| switch (kind) {
        .list => if (arms) {
            try out.print(arena, "    e{d} = if k > {d} then List.push e{d} {d} else e{d}\n", .{ i, i, i - 1, i, i - 1 });
        } else {
            try out.print(arena, "    e{d} = List.push e{d} {d}\n", .{ i, i - 1, i });
        },
        .record => if (arms) {
            try out.print(arena, "    e{d} = if k > {d} then {{ e{d} | t = e{d}.t + 1 }} else e{d}\n", .{ i, i, i - 1, i - 1, i - 1 });
        } else {
            try out.print(arena, "    e{d} = {{ e{d} | t = e{d}.t + 1 }}\n", .{ i, i - 1, i - 1 });
        },
        .store => if (arms) {
            try out.print(arena, "    if k > {d} then Ref.set r [ {d} ] else ⊤\n", .{ i, i });
        } else {
            try out.print(arena, "    Ref.set r [ {d} ]\n", .{i});
        },
    };
    switch (kind) {
        .list => try out.print(arena, "    String.fromInt (List.length e{d})\n", .{lines}),
        .record => try out.print(arena, "    String.fromInt e{d}.t\n", .{lines}),
        .store => try out.appendSlice(arena, "    String.fromInt (Ref.with r List.length)\n"),
    }
    try out.appendSlice(arena, "\n\nmain : Program\nmain = Io.run λ⊤ → Node.printLines [ t 3, t 200 ]\n");
    return out.toOwnedSlice(arena);
}

// #2769: each frame that asked for the parents of its body's instructions
// (a read that is read first, a captured field path, a constant read once,
// markup in an arm) made a column as long as the module's instructions, so
// `n` such declarations in one module cost n² with nothing counted. The
// column is as long as the declaration now. Calibration (the gates' safe
// compiler, the `ownership_module` event, 1 500 declarations in a module
// of a million instructions): 3 864 ms before, 555 ms after. n = 4 000
// declarations with two rows each.
test "the ownership check of many declarations with a read that is read first is linear in their number" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("D.beni", try declsWithRows(s.arena(), 4_000));
    try s.w.write("D2.beni", try declsWithRows(s.arena(), 8_000));
    const own: []const []const u8 = &.{"--records-in-place"};
    try s.finish("the checker on declarations with rows", try s.eventRatio("D.beni", "D2.beni", 4_000, "ownership_module", own));
}

/// `count` functions that each update their parameter and then read the
/// written field two times: two rows in each.
fn declsWithRows(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias R =\n    f0 : Int\n    f1 : Int\n");
    for (0..count) |k| try out.print(arena, "\n\nh{d} : R → Int\nh{d} p =\n    q =\n        {{ p\n            | f0 = {d}\n        }}\n    q.f0 + p.f0 + p.f0\n", .{ k, k, k });
    return out.toOwnedSlice(arena);
}

// #2769: a field path that closures capture after an update of a local is
// read first, a row for each closure, and the test that the local is bound
// where the update runs copied the operands of the block for each row.
// Calibration (the gates' safe compiler, the `ownership_module` event):
// 111.0 / 273.9 / 741.8 ms at 2 000 / 4 000 / 8 000 closures before. n =
// 4 000 closures.
test "the ownership check of captured field paths that are read first is linear in their number" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("C.beni", try capturedPaths(s.arena(), 4_000));
    try s.w.write("C2.beni", try capturedPaths(s.arena(), 8_000));
    const own: []const []const u8 = &.{"--records-in-place"};
    try s.finish("the checker on captured field paths", try s.eventRatio("C.beni", "C2.beni", 4_000, "ownership_module", own));
}

// #2986: a cell nested `n` deep in one expression, `Ref.make (Ref.make (…
// [ 1 ]))`, has a layout for each level, up to `n` entries `n` deep, and
// each entry climbed the location trie: to each handle above it for the
// entries in a cell's contents (`Frame.innerOf`), and to the root for the
// entry of the signature that covers it (`Loc.Table.cover`), and each kept a
// copy of its path (`Loc.Table.reps`). The work grew as n³ and more beside
// the units the walk counted. Each layout climbs each location once now
// (ownership-kernel.md §8, *A layout's locations are climbed once*). Both
// files end as a limit. Calibration (ReleaseFast, the `ownership_module`
// event of `check`, 600 deep): before, 9 378 ms nested (the whole check of
// the record form took 54 s, #2986); after, 400 to 700 ms each, up to 900 ms
// on a loaded machine. The bound is 2 000 ms.
test "the ownership check of a cell nested deep in one expression is not cubic in its depth" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("N.beni", try nestedCells(s.arena(), 600, false));
    try s.w.write("R.beni", try nestedCells(s.arena(), 600, true));
    try s.finish("the checker on a cell nested 600 deep", try s.eventBound(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json", "N.beni" }, "N.beni", "ownership_module", 2_000));
    try s.finish("the checker on a cell nested 600 deep, each level in a record", try s.eventBound(&.{ "dump", "--stage=ownership", "--jobs=1", "--platform=node", "--self-profile=trace.json", "R.beni" }, "R.beni", "ownership_module", 2_000));
}

/// `c = Ref.make (Ref.make (… [ 1 ]))`, `depth` cells deep in one
/// expression, or with each cell's value a record, `Ref.make { a = …, k = i }`
/// (`record`).
fn nestedCells(arena: std.mem.Allocator, depth: usize, record: bool) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Io\nimport Node exposing (Program)\nimport Ref exposing (Ref)\n\n\nsession : ⊤ → String\nsession ⊤ =\n    c = ");
    for (0..depth) |_| try out.appendSlice(arena, if (record) "Ref.make { a = " else "Ref.make (");
    try out.appendSlice(arena, "[ 1 ]");
    for (0..depth) |i| {
        if (record) try out.print(arena, ", k = {d} }}", .{i}) else try out.append(arena, ')');
    }
    try out.appendSlice(arena, "\n    \"x\"\n\n\nmain : Program\nmain = Io.run λ⊤ → Node.printLines [ session ⊤ ]\n");
    return out.toOwnedSlice(arena);
}

/// One function: an update of a local record, then `count` closures that
/// each capture the written field, and their calls.
fn capturedPaths(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias R =\n    f0 : Int\n    f1 : Int\n\n\nbump : R → R\nbump r =\n    { r\n        | f0 = r.f0 + 1\n    }\n\n\nh : R, Int → Int\nh p c =\n    w = bump p\n    q =\n        { w\n            | f1 = 7\n        }\n");
    for (0..count) |k| try out.print(arena, "    g{d} = λx → x + w.f1\n", .{k});
    var groups: usize = 0;
    var j: usize = 0;
    while (j < count) : (j += 25) {
        try out.print(arena, "    s{d} = g{d} c", .{ groups, j });
        for (j + 1..@min(j + 25, count)) |x| try out.print(arena, " + g{d} c", .{x});
        try out.appendSlice(arena, "\n");
        groups += 1;
    }
    var sums: usize = 0;
    j = 0;
    while (j < groups) : (j += 25) {
        try out.print(arena, "    u{d} = s{d}", .{ sums, j });
        for (j + 1..@min(j + 25, groups)) |x| try out.print(arena, " + s{d}", .{x});
        try out.appendSlice(arena, "\n");
        sums += 1;
    }
    try out.appendSlice(arena, "    q.f1 * 100");
    for (0..sums) |x| try out.print(arena, " + u{d}", .{x});
    try out.appendSlice(arena, "\n");
    return out.toOwnedSlice(arena);
}

// #2776: fifteen helpers of two arms, `nilI k = if k > I then nil(I-1)
// (k + 1) else nil(I-1) k`, a fresh list at the bottom, and `run` pushes onto
// `nil15 i` at 150 call sites. The location of each call's answer has many
// parts and few answers, and the test of its parts in pairs scanned every
// pair and skipped the ones with no answer with no unit: the square of the
// parts, uncounted. The pairs with an answer are enumerated now, with the
// same units (ownership-kernel.md §8). Calibration (ReleaseFast, the
// whole `check`): before, 19.6 s and 396 G instructions to the limit of
// `run`; after, 1.0 s and 4.0 G. The bound is 3 s of CPU time.
test "a chain of two-arm helpers read at many call sites reaches its ownership limit within 3 s" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Main.beni", try helperChain(s.arena(), 15, 150));
    const verdict = try s.bounded(&.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--records-in-place", "--platform=node", "Main.beni" }, 3_000, "ownership_limit");
    try s.finish("a chain of two-arm helpers at many call sites", verdict);
}

// The checker's checks of `check_test.zig` whose claim is a bound on time
// (`ownership_programs.zig`): two sweeps' programs that walk to their step limit
// (research reports 129, 138), a module of 30 records of 1 000 lists (130),
// 1 000 results of nested pairs of 4 096 lists (130), the chains of case
// reads and writes (135), seventy-two chains of 400 writes against the most
// for any module (135), six literals beside wide pairs (136) and 2 000
// nominal types (130, 131). The gates gave each 10 s of wall time on their
// ReleaseSafe compiler, where they took 1 to 6 s on a quiet machine and
// failed on loaded runners (#2737, #3064); the gates now assert their
// verdicts only. The bound here is that claim on this compiler: 2 s of CPU
// time, the 10 s over the 5 times ReleaseFast is faster than the gates'
// compiler on `locals-after-limit.dead` (1.0 s against 4.9 s). Each run
// also gives its verdict: the limit, or a clean check.
test "the ownership checks whose claim is a bound on time end within 2 s" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    // Several programs write `Main.beni`, so each is written just before
    // it runs.
    var red = false;
    for (ownership_programs.sweep_limits) |l| red = !try boundOwnership(&s, try ownership_programs.sweep(&s.w, l)) or red;
    red = !try boundOwnership(&s, try ownership_programs.budgetModule(&s.w)) or red;
    red = !try boundOwnership(&s, try ownership_programs.resultPairs(&s.w)) or red;
    red = !try boundOwnership(&s, try ownership_programs.moduleCap(&s.w)) or red;
    red = !try boundOwnership(&s, try ownership_programs.literals(&s.w)) or red;
    red = !try boundOwnership(&s, try ownership_programs.nominalChain(&s.w)) or red;
    for (ownership_programs.chains) |c| red = !try boundOwnership(&s, try ownership_programs.chain(&s.w, c)) or red;
    if (red) return error.PerfRegression;
}

/// `Perf.bounded` of one of `ownership_programs`: within 2 s of CPU time, with
/// its verdict. False when red, after printing the line.
fn boundOwnership(s: *Perf, p: ownership_programs.Program) !bool {
    var argv: std.ArrayList([]const u8) = .empty;
    try argv.appendSlice(s.arena(), try ownership_programs.args(&s.w, p));
    try argv.append(s.arena(), "--diagnostics=json");
    for (p.files) |f| {
        if (std.mem.eql(u8, f, "--jobs=1")) break;
    } else try argv.append(s.arena(), "--jobs=1");
    const v = try s.bounded(argv.items, 2_000, switch (p.verdict) {
        .accepted => null,
        .refused => "ownership_limit",
    });
    s.finish(try std.fmt.allocPrint(s.arena(), "ownership: {s}", .{p.name}), v) catch return false;
    return true;
}

/// `depth` helpers of two arms over a fresh list, and `run` that pushes onto
/// the answer of the top one at `sites` call sites.
fn helperChain(arena: std.mem.Allocator, depth: usize, sites: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import List\nimport Node\n\n\nnil0 : Int → List Int\nnil0 k = [ k ]\n\n\n");
    for (1..depth + 1) |i| try out.print(arena, "nil{d} : Int → List Int\nnil{d} k = if k > {d} then nil{d} (k + 1) else nil{d} k\n\n\n", .{ i, i, i, i - 1, i - 1 });
    try out.appendSlice(arena, "run : Int → Int\nrun i =\n");
    for (0..sites) |j| try out.print(arena, "    a{d} = List.push (nil{d} (i + {d})) {d}\n", .{ j, depth, j, j });
    try out.appendSlice(arena, "    ");
    for (0..sites) |j| try out.print(arena, "{s}List.length a{d}", .{ if (j == 0) "" else " + ", j });
    try out.appendSlice(arena, "\n\n\nmain : Node.Program\nmain = Node.print (String.fromInt (run 1))\n");
    return out.items;
}

/// One function with a chain of `updates` record updates of `p.a`, and then
/// `reads` reads of `p.a.g0`: each read reaches each update and is read
/// first, a row for each pair.
fn rowsOfReads(arena: std.mem.Allocator, updates: usize, reads: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias In =\n    g0 : Int\n    g1 : Int\n\n\ntype alias R =\n    f0 : Int\n    a : In\n\n\nh : R → Int\nh p =\n");
    for (0..updates) |i| {
        if (i == 0) try out.appendSlice(arena, "    q0 =\n        { (p.a)\n") else try out.print(arena, "    q{d} =\n        {{ q{d}\n", .{ i, i - 1 });
        try out.print(arena, "            | g0 = {d}\n        }}\n", .{i});
    }
    for (0..reads) |j| try out.print(arena, "    v{d} = p.a.g0\n", .{j});
    try out.print(arena, "    q{d}.g0 + v0 + v{d}\n", .{ updates - 1, reads - 1 });
    return out.toOwnedSlice(arena);
}

/// A literal of `count` number fields and one update that writes each
/// field with the next one's value (the blind round's fault).
fn wholeUpdate(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "go : Int → Int\ngo n =\n    r0 = { f0 = 0");
    for (1..count) |i| try out.print(arena, ", f{d} = {d}", .{ i, i });
    try out.appendSlice(arena, " }\n    r1 = { r0 | f0 = r0.f1");
    for (1..count) |i| try out.print(arena, ", f{d} = r0.f{d}", .{ i, (i + 1) % count });
    try out.print(arena, " }}\n    r1.f0 + r1.f{d}\n", .{count - 1});
    return out.toOwnedSlice(arena);
}

/// `type alias Wide` of `count` `Int` fields, and one function updating
/// each of them: `[ { m | f0 = 0 }, { m | f1 = 1 }, … ]`.
fn wideUpdates(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias Wide =\n");
    for (0..count) |i| try out.print(arena, "    f{d} : Int\n", .{i});
    try out.appendSlice(arena, "\n\nall : Wide → List Wide\nall m =\n    [ { m | f0 = 0 }\n");
    for (1..count) |i| try out.print(arena, "    , {{ m | f{d} = {d} }}\n", .{ i, i });
    try out.appendSlice(arena, "    ]\n");
    return out.toOwnedSlice(arena);
}

// `==` on a type whose constructors are all nullary is `===` on the tag,
// and resolving each one read every constructor again, so n comparisons of
// an enumeration of n constructors cost O(n²) (issue #808). The verdict is
// now kept per type (checker-v2.md §18, amended 2026-10-22). Calibration
// (ReleaseFast, instructions): read at every comparison 56.6M / 119.4M /
// 299.1M / 877.3M at 1 000 / 2 000 / 4 000 / 8 000, a ratio climbing from
// 2.1 to 2.9; kept per type 47.6M / 83.5M / 155.2M / 301.6M, 1.8 to 1.9.
// n = 4 000.
test "== on an enumeration once per declaration is linear in the enumeration" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Enum.beni", try enumComparisons(s.arena(), 4_000));
    try s.w.write("Enum2.beni", try enumComparisons(s.arena(), 8_000));
    const verdict = try s.ratio("Enum.beni", "Enum2.beni", 4_000);
    try s.finish("== on a wide enumeration", verdict);
}

/// `type Msg = M0 | M1 | …` of `count` constructors, and `count`
/// declarations `fi m = m == Mi`.
fn enumComparisons(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type Msg\n    = M0\n");
    for (1..count) |i| try out.print(arena, "    | M{d}\n", .{i});
    try out.appendSlice(arena, "\n\n");
    for (0..count) |i| try out.print(arena, "f{d} : Msg → Bool\nf{d} m = m == M{d}\n\n\n", .{ i, i, i });
    return out.toOwnedSlice(arena);
}

// A `case` read branch by branch judged each branch against a matrix of
// the branches above it specialised afresh, so n branches
// `[ Just ( k, y ), …rest ] →` cost O(n²) before the literal threw the rows
// away (issue #812). Usefulness now walks a tree of the specialised matrices
// kept for the whole `case` (checker-v2.md §16, amended 2026-10-23).
// Calibration (ReleaseFast, instructions): afresh 128.3M / 448.2M at 500 /
// 1 000 branches, a ratio of 3.5, and 2 000 refused by the default pattern
// budget; on the tree 27.2M / 42.4M / 72.9M / 133.8M / 255.6M at 500 /
// 1 000 / 2 000 / 4 000 / 8 000, 1.6 to 1.9. n = 2 000.
test "a case of nested literal patterns is linear in its branches" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Arms.beni", try nestedLiteralArms(s.arena(), 2_000));
    try s.w.write("Arms2.beni", try nestedLiteralArms(s.arena(), 4_000));
    const verdict = try s.ratio("Arms.beni", "Arms2.beni", 2_000);
    try s.finish("a case of nested literal arms", verdict);
}

/// One `case` on a `List (Maybe (Int × Int))` of `count` branches
/// `[ Just ( k, y ), …rest ] → y` and a trailing `_`.
fn nestedLiteralArms(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "f : List (Maybe (Int × Int)) → Int\nf xs =\n    case xs of\n");
    for (0..count) |i| try out.print(arena, "        [ Just ( {d}, y ), …rest ] →\n            y\n\n", .{i});
    try out.appendSlice(arena, "        _ →\n            0\n");
    return out.toOwnedSlice(arena);
}

/// `mk` a record literal nested `depth` deep, and `uses` declarations
/// comparing it with itself.
fn nestedRecord(arena: std.mem.Allocator, depth: usize, uses: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "mk =\n    ");
    for (0..depth) |_| try out.appendSlice(arena, "{ x = ");
    try out.append(arena, '1');
    for (0..depth) |_| try out.appendSlice(arena, ", y = 0 }");
    try out.appendSlice(arena, "\n\n\n");
    for (0..uses) |j| try out.print(arena, "u{d} =\n    mk == mk\n\n\n", .{j});
    return out.items;
}

// A type of n parameters. Looking each type variable up by a scan of the
// declaration's parameters when lowering, and by a scan of its scope in the
// type reader (`Types.Builder.typeVar`), is O(n²). Lowering indexes a
// declaration of more than 8 parameters by name, and the reader takes a
// parameter's slot from the index lowering recorded. Calibration
// (ReleaseFast, CPU): the scans take 0.21 s at 16 000 and 0.8 s at 32 000;
// the index 40 / 70 ms.
test "a type of n parameters costs linear time" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("W.beni", try manyParams(s.arena(), 16_000));
    try s.w.write("W2.beni", try manyParams(s.arena(), 32_000));
    const verdict = try s.ratioWith("W.beni", "W2.beni", 16_000, &.{});
    try s.finish("a type of n parameters", verdict);
}

/// `pub type W p0 … pn = W p0 … pn`.
fn manyParams(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub type W");
    for (0..n) |i| try out.print(arena, " p{d}", .{i});
    try out.appendSlice(arena, "\n    = W");
    for (0..n) |i| try out.print(arena, " p{d}", .{i});
    try out.append(arena, '\n');
    return out.items;
}

// `foo x0 = let x1 = [ x0 ] … xN = [ xN-1 ] in List.length xN`. Every `let`
// boundary occurs-checks its header, and xi's type holds the whole chain
// below it: O(N²) unless a boundary's run stamps what it proves (`Walk.Stacks.acyclic`) — the root and every flex in
// the proved graph — and a later walk stops at a stamped root, until a
// stamped flex is bound (the one change that can close a cycle). Each link
// binds a fresh element variable, so the proofs hold down the chain.
//
// Measured on the module's `check` event, not the process: lowering the
// `let` itself is quadratic in its bindings (`bir.Lower.lowerBindings`, a
// scope scan per name), which is the frontend's and timed below, not here.
// Calibration (ReleaseFast, the event's wall time at --jobs=1): without the
// stamps 635 / 2 520 ms at N = 8 000 / 16 000 (4.0); with them 9 / 15 ms
// (1.7).
test "a let chain whose types grow is linear to check" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("L.beni", try letChain(s.arena(), 8_000));
    try s.w.write("L2.beni", try letChain(s.arena(), 16_000));
    const verdict = try s.eventRatio("L.beni", "L2.beni", 8_000, "check", &.{});
    try s.finish("a let chain whose types grow", verdict);
}

// A chain of top-level bindings, each wrapping the one before (`x0 = 0`,
// `x{i} = Just x{i-1}`), builds an i-deep polymorphic type, which every link
// copies and walks. Checking must stay linear in the chain's length, or
// refuse the first binder past `Unify.max_depth` once with
// `nesting_too_deep` and the rest in silence (checker-v2.md §7.3); it may
// never run out of memory. 5 000 and 10 000 links, cost(2n) / cost(n) ≤
// 2.5 (`Perf.Unit`).
test "a chain of ever deeper bindings is linear or nesting_too_deep" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    s.refusable = .nesting_too_deep;
    const n = 5000;
    try s.w.write("Small.beni", try justChain(s.arena(), n));
    try s.w.write("Large.beni", try justChain(s.arena(), 2 * n));
    try s.finish("a chain of ever deeper bindings", try s.ratio("Small.beni", "Large.beni", n));
}

/// `x0 = 0`, then `x{i} = Just x{i-1}` up to `count`.
fn justChain(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "x0 =\n    0\n\n\n");
    for (1..count + 1) |i| try out.print(arena, "x{d} =\n    Just x{d}\n\n\n", .{ i, i - 1 });
    return out.items;
}

fn letChain(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "foo x0 =\n");
    for (1..n + 1) |i| try out.print(arena, "    x{d} =\n        [ x{d} ]\n\n", .{ i, i - 1 });
    try out.print(arena, "    List.length x{d}\n", .{n});
    return out.items;
}

// The nesting scenario (checker-v2.md §10.2): chains of own methods
// `m0 … mn` on one type, each calling the next, written in REVERSE
// dependency order (`m0`, which needs `m1`, first), so checking `m0`
// nests `m1`, which nests `m2`, and so on. 40 chains of 250 and of 500
// links, below the nesting budget, check in linear time. Each chain's depth
// doubles with n; a nesting cost that grew with the depth — a queue or a
// frame walk per nesting — reads as 4. Calibration (ReleaseFast, CPU):
// 77 / 151 ms, a ratio of 1.96.
test "a reverse-ordered chain of own methods checks in linear time" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("C.beni", try chains(s.arena(), 40, 250));
    try s.w.write("C2.beni", try chains(s.arena(), 40, 500));
    const verdict = try s.ratioWith("C.beni", "C2.beni", 250, &.{});
    try s.finish("a reverse-ordered chain of own methods", verdict);
}

/// `count` chains of `n + 1` own methods, chain `c` on type `Tc`:
/// `pub mc_0 (Tc x) u = (Tc x).mc_1 ()` … `pub mc_n (Tc x) u = x`, each
/// written BEFORE the one it calls.
fn chains(arena: std.mem.Allocator, count: usize, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    for (0..count) |c| {
        try out.print(arena, "type T{d}\n    = T{d} Int\n\n\n", .{ c, c });
        for (0..n) |i| try out.print(arena, "pub m{d}_{d} (T{d} x) u =\n    (T{d} x).m{d}_{d} ()\n\n\n", .{ c, i, c, c, c, i + 1 });
        try out.print(arena, "pub m{d}_{d} (T{d} x) u =\n    x\n\n\n", .{ c, n, c });
    }
    return out.items;
}

// One `case` of n integer literal branches must emit in time linear in n.
// `js/Decision.zig` groups rows by head in one pass; comparing every row with
// every other, three times over (the key set, the column choice's distinct
// count, the specialisation), made `build` take 2.2 s at 10 000 branches and
// 8.6 s at 20 000 (ReleaseFast) while `check` took 18 ms. n = 3 000 / 6 000.
// (ReleaseFast, CPU): 190 / 800 ms with the pairwise comparison (ratio 4.2);
// grouped, both points are the process floor, and 20 000 branches build in
// 0.04 s. The shape half, the `switch` SpiderMonkey refused past 65 046
// labels, is `abuse_wide_test.zig`'s.
test "a case of n literal branches builds in time linear in n" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("C.beni", try bigCase(s.arena(), 3_000));
    try s.w.write("C2.beni", try bigCase(s.arena(), 6_000));
    const build = [_][]const u8{ "build", "--no-cache", "--jobs=1", "--library", "--platform=node", "--out=out", "--diagnostics=json" };
    const verdict = try s.ratioOf(&build, "C.beni", "C2.beni", 3_000, &.{});
    try s.finish("a case of n literal branches", verdict);
}

/// `pub g k = case k of 0 -> 0; 1 -> 1; … _ -> -1` with `count` literal
/// branches.
fn bigCase(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub g : Int → Int\ng k =\n    case k of\n");
    for (0..count) |i| try out.print(arena, "        {d} →\n            {d}\n\n", .{ i, i });
    try out.appendSlice(arena, "        _ →\n            -1\n");
    return out.items;
}

// Lowering a `let` to Bir must be linear in its binding count, before the
// checker sees it. Four scans of the whole block per binding would make it
// quadratic: the shadowing check and every name lookup walking the scope
// stack, which holds every binding of the block from phase 1 on;
// `localOfInst` searching the declaration's locals backwards for each
// `let_def`; and §7's initialisation check resetting its visited set and
// scanning every edge once per binding. The scope is indexed by name past 64
// entries, the local is recorded where it is bound, and the order check walks
// each binding's own edges. The let-chain program above (a bracket per
// binding, which the parser's depth guard releases; an operator in every
// binding would be charged to the declaration, `Parse.depth`), timed on the
// module's `lower` event. Calibration (ReleaseFast): see the detail line; the
// whole `check` was 0.12 / 0.45 s CPU at 10 000 / 20 000 with the scans
// (ratio 3.8).
test "a let of n chained bindings lowers in time linear in n" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("L.beni", try letChain(s.arena(), 20_000));
    try s.w.write("L2.beni", try letChain(s.arena(), 40_000));
    const verdict = try s.eventRatio("L.beni", "L2.beni", 20_000, "lower", &.{});
    try s.finish("lowering a let of chained bindings", verdict);
}

// `Digest.collect` looks up every exported type (`Types.find`) and
// deduplicates the set, and the dependency digest runs with or without a
// cache. With a linear scan for the lookup and a linear `contains` for the
// set it is quadratic in a module's `pub` types; `find` is a binary search of
// a per-module name index (`Types.by_name`), and the digest's type set a bit
// per type of the module. Independent `pub type A{i} = A{i} Int | B{i}`, the
// `dep_digest` event of the file. Calibration (ReleaseFast): with the scans,
// 38 / 149 ms at 8 000 / 16 000 types (ratio 3.9); indexed, 5.1 / 10.1 ms.
// n = 8 000.
test "the dependency digest is linear in a module's pub types" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    const template = "pub type A{d}\n    = A{d} Int\n    | B{d}\n\n\n";
    try s.w.write("I.beni", try generate(s.arena(), 8_000, template, 3));
    try s.w.write("I2.beni", try generate(s.arena(), 16_000, template, 3));
    try s.finish("the dependency digest per pub type", try s.eventRatio("I.beni", "I2.beni", 8_000, "dep_digest", &.{}));
}

// The publication half: `Types.resolveRefs` calls the same `find` once per
// `type_refs` row, in P8 for every miss and in `install` for every hit, so a
// linear `find` makes publishing a CHAIN `pub type A{i} = A{i} Int A{i-1} |
// B{i}` quadratic. The `publish` event of the file. Calibration
// (ReleaseFast): with a linear `find`, 53 / 183 ms at 16 000 / 32 000 (ratio
// 3.5); indexed, 15.0 / 31.4 ms. n = 16 000.
test "publishing a chain of pub types is linear" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("C.beni", try typeChain(s.arena(), 16_000));
    try s.w.write("C2.beni", try typeChain(s.arena(), 32_000));
    try s.finish("publishing a chain of pub types", try s.eventRatio("C.beni", "C2.beni", 16_000, "publish", &.{}));
}

// An interface term that wrote every alias it named with its whole
// expansion made a chain of nested record aliases quadratic in BYTES:
// `pub type alias R{i} = { x : Int, p : R{i-1} }` with one `pub get{i} :
// R{i} -> Int` each. An alias is named in a term now and its body written
// once per record, on its `type_refs` row (checker-v2.md §14.2). The claim is
// the size of `dump --stage=raw` (the interface as written), which is exact,
// so one run of each size. Calibration: expanded, 1 021 435 / 4 140 731
// bytes at 60 / 120 links (ratio 4.05; 240: 17.3 MB); by name, 49 507 /
// 101 460 (2.04; 240: 209 385).
test "an alias chain's interface is linear in its length" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("R.beni", try aliasChain(s.arena(), 60));
    try s.w.write("R2.beni", try aliasChain(s.arena(), 120));
    var bytes: [2]usize = undefined;
    for ([_][]const u8{ "R.beni", "R2.beni" }, &bytes) |file, *slot| {
        const run = try s.timed(&.{ "dump", "--stage=raw", "--diagnostics=json", file }, world.bulk_timeout_ms) orelse
            return error.PerfRunFailed;
        try Perf.expectClean(run.result);
        slot.* = run.result.stdout.len;
    }
    const hundredths = bytes[1] * 100 / @max(bytes[0], 1);
    try s.finish("interface bytes of an alias chain", .{
        .green = hundredths <= 250,
        .detail = try std.fmt.allocPrint(s.arena(), "60 aliases: {d} bytes; 120: {d} bytes; ratio {d}.{d:0>2}", .{ bytes[0], bytes[1], hundredths / 100, hundredths % 100 }),
    });
}

/// `pub type alias R0 = { x : Int }`, then `R{i} = { x : Int, p : R{i-1} }`
/// with a `pub get{i} : R{i} -> Int` each, up to `count`.
fn aliasChain(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub type alias R0 =\n    { x : Int }\n\n\n");
    for (1..count + 1) |i| try out.print(arena, "pub type alias R{d} =\n    {{ x : Int, p : R{d} }}\n\n\npub get{d} : R{d} → Int\nget{d} r =\n    r.x\n\n\n", .{ i, i - 1, i, i, i });
    return out.items;
}

// The frontend's `resolve` asks, for EVERY qualified reference, whether its
// root names a schema; answered by a scan of the module's declarations and of
// every import's `exposing` list, a module's resolution is quadratic in its
// size. `Resolve.Tables` answers from per-module sorted name tables, and
// `Graph.lookup` is an array load rather than three hash probes. `pub s{i} :
// List Int -> List Int` / `s{i} xs = List.map xs negate`, the file's
// `resolve` event. Calibration (ReleaseFast): with the scans, 51.9 / 204.8 ms
// at 8 000 / 16 000 (ratio 3.9); with the tables, 3.5 / 6.5 ms. n = 8 000.
test "resolving qualified references is linear in their number" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    const template = "pub s{d} : List Int → List Int\ns{d} xs =\n    List.map xs negate\n\n\n";
    try s.w.write("Q.beni", try generate(s.arena(), 8_000, template, 2));
    try s.w.write("Q2.beni", try generate(s.arena(), 16_000, template, 2));
    try s.finish("resolving qualified references", try s.eventRatio("Q.beni", "Q2.beni", 8_000, "resolve", &.{}));
}

// Looking a qualified reference's alias up by scanning the import table, and
// deduplicating a declaration's import edges by scanning the edges it has,
// makes a `Main` importing n modules and naming each n². Lowering keeps the
// imports by alias and by module, and a declaration past 64 edges indexes
// them; the graph's per-module edge sets are stamps. A `Main` importing n
// one-value modules `M{i}` and listing each `M{i}.v` once; `Main`'s own
// `lower` event. Calibration (ReleaseFast): with the scans, 24.4 / 121.3 ms
// at 2 000 / 4 000 modules (ratio 5.0); indexed, 0.8 / 1.5 ms. n = 2 000.
test "lowering a module is linear in its imports and their uses" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    for ([_]usize{ 2_000, 4_000 }) |n| {
        for (0..n) |i| {
            try s.w.write(try std.fmt.allocPrint(s.arena(), "D{d}/M{d}.beni", .{ n, i }), try std.fmt.allocPrint(s.arena(), "pub v : Int\nv =\n    {d}\n", .{i}));
        }
        var main: std.ArrayList(u8) = .empty;
        for (0..n) |i| try main.print(s.arena(), "import M{d}\n", .{i});
        try main.appendSlice(s.arena(), "\n\nall : List Int\nall =\n    [ M0.v\n");
        for (1..n) |i| try main.print(s.arena(), "    , M{d}.v\n", .{i});
        try main.appendSlice(s.arena(), "    ]\n");
        try s.w.write(try std.fmt.allocPrint(s.arena(), "D{d}/Main.beni", .{n}), main.items);
    }
    try s.finish("lowering a module's imports", try s.eventRatioOf("D2000", "D4000", 2_000, "lower", &.{}, "D2000/Main.beni", "D4000/Main.beni"));
}

/// `pub type A0 = A0 Int | B0`, then `pub type A{i} = A{i} Int A{i-1} | B{i}`
/// up to `count`.
fn typeChain(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "pub type A0\n    = A0 Int\n    | B0\n\n\n");
    for (1..count + 1) |i| try out.print(arena, "pub type A{d}\n    = A{d} Int A{d}\n    | B{d}\n\n\n", .{ i, i, i - 1, i });
    return out.items;
}

// The release optimiser's structural passes (`backend.md` §9, #492): a
// function called once is written where it is called, one at a time, and a
// local object only read by its keys is its keys. A page's `update` holds
// every widget's call in ONE top-level statement, so each pass that walked
// the whole statement again after each function it wrote — counting
// mentions (`inlineScan`), naming (`occurrences`), asking a binding's every
// mention (`replaceScalars`, `onlyInspected`, `declCount`) — was quadratic in
// the calls it held: at N = 64 widgets they were 65% of `specialise`. What is
// kept of a statement is now kept per statement and brought up to date by the
// subtrees a change replaces (`Spec.NameScan`, `retract`, `extend`). The
// shape: one `case` of n arms, each binding a call of its own function,
// called nowhere else and too big to be small, whose record the arm reads by
// its keys; the arms' values are numbers, so points-to merges nothing. The
// `specialise` event of a `--release` library build. Calibration (ReleaseFast,
// dagon): before, 4.8 / 15.6 ms at 64 / 128 arms (ratio 3.3, red); after, 2.2 /
// 4.5 ms (ratio 2.1). n = 64, the dashboard's N.
test "specialisation writes n calls of one statement in time linear in n" {
    var s = try Perf.init(.alone);
    defer s.deinit();
    try s.w.write("C.beni", try callsInOneStatement(s.arena(), 64));
    try s.w.write("C2.beni", try callsInOneStatement(s.arena(), 128));
    try s.finish("specialising n calls of one statement", try s.releaseEventRatio("C.beni", "C2.beni", 64, "specialise"));
}

/// `pub run msg x = case msg of M1 → r = h1 x; r.a + … + r.h | …` with `n`
/// arms, each `hK` returning an eight-key record of `x`.
fn callsInOneStatement(arena: std.mem.Allocator, n: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "type alias R =\n    { a : Int, b : Int, c : Int, d : Int, e : Int, f : Int, g : Int, h : Int }\n\n\npub type Msg\n    = M1\n");
    for (2..n + 1) |i| try out.print(arena, "    | M{d}\n", .{i});
    try out.appendSlice(arena, "\n\n");
    for (1..n + 1) |i| try out.print(arena, "h{d} : Int → R\nh{d} x =\n    {{ a = x + {d}, b = x * {d}, c = x - {d}, d = x + {d}, e = x * {d}, f = x - {d}, g = x + {d}, h = x * {d} }}\n\n\n", .{ i, i, i, i, i, i + 1, i + 2, i + 3, i + 4, i + 5 });
    try out.appendSlice(arena, "pub run : Msg, Int → Int\nrun msg x =\n    case msg of\n");
    for (1..n + 1) |i| try out.print(arena, "        M{d} →\n            r = h{d} x\n            r.a + r.b + r.c + r.d + r.e + r.f + r.g + r.h\n\n", .{ i, i });
    return out.items;
}

// `--release` writes a function called once where it is called, and `Lower`
// lowers every declaration where it stands, so a candidate's body is lowered
// again in each caller (`backend.md` §9, *A function called once is written
// where it is called*). In a chain of n functions, each calling the one
// before it, the own part of link i then held the i links under it: n²/2
// bodies, every part dropped but the last, and the specialiser sized its
// tables by the dead nodes (issue #2744; 4 000 links took 28 s and 9 GiB).
// The own part of a candidate that is dropped now leaves a call standing
// where it would write again a body written before (*A chain of functions
// called once*). Three chains of n links: values, declared callee first and
// caller first, and tail calls after a `let`. The whole `--release` build of
// the application. Calibration (ReleaseFast, instructions): before, 456M /
// 1 675M / 6 545M at 200 / 400 / 800 links, a ratio of 3.7 and 3.9; after,
// 109M / 197M at 200 / 400, a ratio of 1.8; the development build 74M /
// 128M / 243M. n = 200.
test "chains of functions called once build under --release in time linear in their length" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Chain.beni", try callChains(s.arena(), 200));
    try s.w.write("Chain2.beni", try callChains(s.arena(), 400));
    const build = [_][]const u8{ "build", "--release", "--no-cache", "--jobs=1", "--platform=node", "--out=out", "--diagnostics=json" };
    try s.finish("chains of functions called once", try s.ratioOf(&build, "Chain.beni", "Chain2.beni", 200, &.{}));
}

/// Three chains of `count` functions, each called once by the next, and a
/// `main` that prints the sum of their ends: `u{i} x = u{i-1} x + 1`
/// declared from `u0` up, `d{i} x = d{i-1} x + 1` declared from the top
/// down, and `l{i} a b = c = a + i; l{i-1} c b`.
fn callChains(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import Node exposing (Program)\n\n\nu0 : Int → Int\nu0 x =\n    x + 1\n\n\n");
    for (1..count) |i| try out.print(arena, "u{d} : Int → Int\nu{d} x =\n    u{d} x + 1\n\n\n", .{ i, i, i - 1 });
    var i = count - 1;
    while (i >= 1) : (i -= 1) try out.print(arena, "d{d} : Int → Int\nd{d} x =\n    d{d} x + 1\n\n\n", .{ i, i, i - 1 });
    try out.appendSlice(arena, "d0 : Int → Int\nd0 x =\n    x + 1\n\n\nl0 : Int, Int → Int\nl0 a b =\n    a - b\n\n\n");
    for (1..count) |k| try out.print(arena, "l{d} : Int, Int → Int\nl{d} a b =\n    c = a + {d}\n    l{d} c b\n\n\n", .{ k, k, k, k - 1 });
    try out.print(arena, "main : Program\nmain =\n    Node.print (String.fromInt (u{d} 0 + d{d} 0 + l{d} 0 0))\n", .{ count - 1, count - 1, count - 1 });
    return out.items;
}

// `--release` writes a function whose every call is cased on into each of
// its calls (`backend.md` §9, *Slice 9 across a call*, `Spec.fuseCalls`).
// The program was counted again after each function it wrote, and every
// function it had declined was asked again each time: n copies of one small
// program of two `?`s, independent of each other, took time and memory
// growing with n³ (issue #3254's machine: 0.19 s and 0.9 GB at 60 copies,
// 5.4 s and 3.9 GB at 90, 24.7 s and 12.4 GB at 120; the development build
// 0.03 s).
// A count now writes every function it still holds for (`fuseBatch`). The
// whole `--release` build of the application. Calibration (ReleaseFast,
// azathoth, wall): before, 0.21 s / 2.75 s at 60 / 90 copies. n = 40.
test "copies of a function of two ?s build under --release in time linear in their number" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("Tries.beni", try twoTriesCopies(s.arena(), 40));
    try s.w.write("Tries2.beni", try twoTriesCopies(s.arena(), 80));
    const build = [_][]const u8{ "build", "--release", "--no-cache", "--jobs=1", "--platform=node", "--out=out", "--diagnostics=json" };
    try s.finish("copies of a function of two ?s", try s.ratioOf(&build, "Tries.beni", "Tries2.beni", 40, &.{}));
}

/// `count` copies of one program, each name suffixed by its copy: `subRead`
/// reads a field of its record before its `?` answers, `apply` makes two
/// `?`s, the first on `subRead`, and `step` cases on what `apply` answers;
/// `main` prints every copy's answers.
fn twoTriesCopies(arena: std.mem.Allocator, count: usize) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    try out.appendSlice(arena, "import List\nimport Node exposing (Program)\nimport String\n\n\n");
    for (0..count) |i| try out.print(arena,
        \\type alias Bank{d} =
        \\    {{ log : List String, n : Int }}
        \\
        \\
        \\chk{d} : Int → Result String Int
        \\chk{d} k =
        \\    if k > 0 then Ok k else Err "bad"
        \\
        \\
        \\subRead{d} : Bank{d}, Int → Result String Int
        \\subRead{d} b k =
        \\    a = (chk{d} k)?
        \\    Ok (List.length b.log + a)
        \\
        \\
        \\apply{d} : Bank{d}, Int → Result String Bank{d}
        \\apply{d} bank k =
        \\    a0 = (subRead{d} bank (k - 6))?
        \\    a1 = (chk{d} (k - 2))?
        \\    Ok {{ log = [ "t" ], n = a0 + a1 }}
        \\
        \\
        \\step{d} : Bank{d}, Int → String
        \\step{d} bank k =
        \\    case apply{d} bank k of
        \\        Ok nb →
        \\            String.fromInt nb.n
        \\
        \\        Err _ →
        \\            String.join bank.log ","
        \\
        \\
        \\
    , .{ i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i, i });
    try out.appendSlice(arena, "main : Program\nmain =\n    Node.printLines\n        [ step0 { log = [ \"s\" ], n = 0 } 9\n");
    for (1..count) |i| try out.print(arena, "        , step{d} {{ log = [ \"s\" ], n = 0 }} {d}\n", .{ i, i % 12 });
    try out.appendSlice(arena, "        ]\n");
    return out.items;
}

// ┌─────────────────────────────────────────────────────────────────────────┐
// │ THE GROWTH OF EACH STAGE                                                │
// └─────────────────────────────────────────────────────────────────────────┘
//
// One scenario per stage of the compiler, so that a stage whose work grows
// faster than its input is found by a test, not by hand (#3298's quadratic
// chains were found late). Each runs inputs of several shapes at n and at
// 8n, where the cost models differ (a long file and many files, deep
// nesting and wide, a long chain and many declarations), and judges the
// growth of the WORK (`Perf.growth`): retired instructions, less those of a
// run on a program of one small declaration, and less the stages before
// where a command can run them alone (`Stage.prev`). A stage that is linear
// or n log n costs at most 9.5 times as much at 8n. A stage that is
// superlinear today has today's growth as its ceiling, rounded up by about
// a tenth, and names its issue: it cannot get worse unnoticed, and the
// issue lowers the ceiling to 9.5 when it is fixed. The sizes put the 8n
// run under about 1.5 G instructions (half a second). Calibration
// (ReleaseFast, 2026-12-30) is the ratio beside each case.
//
// What a green verdict says: no LARGE superlinear term at this n. A
// quadratic term under about 2.7% of the work at n stays under 9.5 at 8n,
// so the sizes put each 1x run at millions of instructions of the stage's
// own work. The count includes this test's thread, which reads the child's
// output (linear in it): an output that is itself superlinear, such as a
// dump that indents by depth, is not a stage's growth, and is left out.
//
// The scenario "the growth gate rejects a quadratic input" is the negative
// control: an input whose size is n², through the same gate, must be red.

/// What a growth scenario runs: the command, and the command that runs the
/// stages before it alone (null where none does).
const Stage = struct {
    args: []const []const u8,
    prev: ?[]const []const u8 = null,
};

/// The work of a stage on n and on 8n (`Perf.growth`), and their ratio.
const Growth = struct { small: u64, large: u64, hundredths: u64 };

/// A growth gate: the ceiling of the ratio, in hundredths, and the issue of
/// a stage that is superlinear today (empty for a linear one).
const Gate = struct {
    ceiling: u64 = linear_ceiling,
    issue: []const u8 = "",
};

/// 9.5: a linear stage at 8n with room for an n log n term.
const linear_ceiling = 950;

const lex_stage: Stage = .{ .args = &.{ "dump", "--stage=tokens" } };
const parse_stage: Stage = .{ .args = &.{ "dump", "--stage=ast" } };
const lower_stage: Stage = .{ .args = &.{ "dump", "--stage=bir" } };
const check_stage: Stage = .{ .args = &.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json" } };
const check_node_stage: Stage = .{ .args = &.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--platform=node" } };
const fmt_stage: Stage = .{ .args = &.{ "fmt", "--stdout" } };
const emit_stage: Stage = .{
    .args = &.{ "build", "--library", "--platform=node", "--out=out", "--no-cache", "--jobs=1", "--diagnostics=json" },
    .prev = &.{ "check", "--no-cache", "--jobs=1", "--diagnostics=json", "--platform=node" },
};
const release_stage: Stage = .{
    .args = &.{ "build", "--release", "--library", "--platform=node", "--out=out", "--no-cache", "--jobs=1", "--diagnostics=json" },
    .prev = &.{ "build", "--library", "--platform=node", "--out=out", "--no-cache", "--jobs=1", "--diagnostics=json", "--no-source-maps" },
};

/// The inputs of the growth scenarios. Each is one module `M.beni`, except
/// `modules`, a project of n.
const Shape = enum {
    /// n declarations `pub fK : Int, Int → Int` of one line of arithmetic.
    decls,
    /// `shape_copies` lists of n elements `K + 7K`, one per line (a list holds fewer
    /// than 4 096: the parser's nesting bound).
    long_list,
    /// `shape_copies` expressions of n nested parentheses.
    deep,
    /// One function of n `xK = xK-1 + K` bindings.
    let_chain,
    /// n modules, each calling the one before it.
    modules,
    /// n declarations, each a `case` of four arms on a pair of patterns.
    small_cases,
    /// A private type of n constructors with an `Int`, and one `case` of n
    /// arms over it.
    wide_case,
    /// The same with constructors that take nothing.
    wide_enum_case,
    /// A `pub` type of n constructors, and nothing else.
    pub_constructors,
    /// n declarations, each pushing twice onto a list it makes.
    pushes,
    /// A record alias of n `Int` fields, and one push of a record onto a list.
    wide_record_push,
    /// One function of n `lK = List.push lK-1 K` bindings.
    push_chain,
    /// n declarations, each updating two fields of a record.
    record_updates,
    /// `sequentialCases(.result)`: one function of n `case`s on helpers that
    /// write the record they are handed (#3298), checked for `node`.
    sequential_cases,
    /// The negative control: n declarations of a list of n elements, an
    /// input of n² elements.
    quadratic,
};

/// How many declarations `long_list` and `deep` repeat, whose n the
/// parser bounds: enough work at n that the test's own share of a count (it
/// reads the child's output) is small.
const shape_copies = 8;

/// Write `shape` at `n` as `<name>/…` and return what a command is run on.
fn writeShape(s: *Perf, shape: Shape, n: usize, name: []const u8) ![]const u8 {
    const a = s.arena();
    const file = try std.fmt.allocPrint(a, "{s}/M.beni", .{name});
    var out: std.ArrayList(u8) = .empty;
    switch (shape) {
        .decls => for (0..n) |i| try out.print(a, "pub f{d} : Int, Int → Int\nf{d} a b =\n    a * {d} + b - (a + {d})\n\n\n", .{ i, i, i, i }),
        .long_list => for (0..shape_copies) |c| {
            try out.print(a, "pub xs{d} : List Int\nxs{d} =\n    [ 0\n", .{ c, c });
            for (1..n) |i| try out.print(a, "    , {d} + {d}\n", .{ i, i * 7 });
            try out.appendSlice(a, "    ]\n\n\n");
        },
        .deep => for (0..shape_copies) |c| {
            try out.print(a, "pub x{d} : Int\nx{d} =\n    ", .{ c, c });
            try out.appendNTimes(a, '(', n);
            try out.append(a, '1');
            for (0..n) |_| try out.appendSlice(a, " + 1)");
            try out.appendSlice(a, "\n\n\n");
        },
        .let_chain => {
            try out.appendSlice(a, "pub f : Int → Int\nf x0 =\n");
            for (1..n + 1) |i| try out.print(a, "    x{d} = x{d} + {d}\n", .{ i, i - 1, i });
            try out.print(a, "    x{d}\n", .{n});
        },
        .modules => {
            for (0..n) |i| {
                var m: std.ArrayList(u8) = .empty;
                if (i == 0) {
                    try m.appendSlice(a, "pub g0 : Int → Int\ng0 x =\n    x\n");
                } else {
                    try m.print(a, "import M{d}\n\n\npub g{d} : Int → Int\ng{d} x =\n    M{d}.g{d} x + 1\n", .{ i - 1, i, i, i - 1, i - 1 });
                }
                try s.w.write(try std.fmt.allocPrint(a, "{s}/M{d}.beni", .{ name, i }), m.items);
            }
            return name;
        },
        .small_cases => {
            try out.appendSlice(a, "pub type T\n    = A Int\n    | B (Maybe Int)\n    | C\n\n\n");
            for (0..n) |i| try out.print(a, "pub f{d} : T, T → Int\nf{d} t u =\n    case ( t, u ) of\n        ( A x, B (Just y) ) →\n            x + y\n\n        ( B Nothing, _ ) →\n            {d}\n\n        ( C, C ) →\n            1\n\n        _ →\n            0\n\n\n", .{ i, i, i });
        },
        .wide_case, .wide_enum_case => {
            const arg: []const u8 = if (shape == .wide_case) " Int" else "";
            try out.print(a, "type T\n    = C0{s}\n", .{arg});
            for (1..n) |i| try out.print(a, "    | C{d}{s}\n", .{ i, arg });
            try out.appendSlice(a, "\n\nf : T → Int\nf t =\n    case t of\n");
            for (0..n) |i| try out.print(a, "        C{d}{s} →\n            {s}{d}\n\n", .{ i, if (shape == .wide_case) " x" else "", if (shape == .wide_case) "x + " else "", i });
            try out.print(a, "\npub g : Int → Int\ng x =\n    f {s}\n", .{if (shape == .wide_case) "(C0 x)" else "C0 + x"});
        },
        .pub_constructors => {
            try out.appendSlice(a, "pub type T\n    = C0 Int\n");
            for (1..n) |i| try out.print(a, "    | C{d} Int\n", .{i});
        },
        .pushes => {
            try out.appendSlice(a, "import List\n\n\n");
            for (0..n) |i| try out.print(a, "pub f{d} : Int → List Int\nf{d} k =\n    ys = List.push [ k ] {d}\n    List.push ys {d}\n\n\n", .{ i, i, i, i + 1 });
        },
        .push_chain => {
            try out.appendSlice(a, "import List\n\n\npub f : Int → List Int\nf k =\n    l0 = [ k ]\n");
            for (1..n + 1) |i| try out.print(a, "    l{d} = List.push l{d} {d}\n", .{ i, i - 1, i });
            try out.print(a, "    l{d}\n", .{n});
        },
        .wide_record_push => {
            try out.appendSlice(a, "import List\n\n\ntype alias R =\n");
            for (0..n) |i| try out.print(a, "    f{d} : Int\n", .{i});
            try out.appendSlice(a, "\n\npub g : List R, R → List R\ng rs r =\n    List.push (List.copy rs) r\n");
        },
        .record_updates => {
            try out.appendSlice(a, "type alias R =\n    a : Int\n    b : Int\n\n\n");
            for (0..n) |i| try out.print(a, "pub f{d} : R → R\nf{d} r =\n    {{ r | a = r.a + {d}, b = r.b * 2 }}\n\n\n", .{ i, i, i });
        },
        .sequential_cases => try out.appendSlice(a, try sequentialCases(a, n, .result)),
        .quadratic => for (0..n) |j| {
            try out.print(a, "pub q{d} : List Int\nq{d} =\n    [ 0", .{ j, j });
            for (1..n) |i| try out.print(a, ", {d}", .{i});
            try out.appendSlice(a, " ]\n\n\n");
        },
    }
    try s.w.write(file, out.items);
    return file;
}

/// One case of a growth scenario: a shape, its n, and its gate.
const GrowthCase = struct {
    shape: Shape,
    n: usize,
    gate: Gate = .{},
};

/// Run every case of `stage` and print each verdict: whether all are green.
/// One `Perf` per test, made by the test, so that every process counts the
/// same scenarios (`inShard`).
fn stageGrowth(s: *Perf, name: []const u8, stage: Stage, cases: []const GrowthCase) !bool {
    try s.w.write("empty/M.beni", "pub x : Int\nx =\n    1\n");
    var green = true;
    for (cases) |c| {
        const small = try writeShape(s, c.shape, c.n, try std.fmt.allocPrint(s.arena(), "{t}-{d}", .{ c.shape, c.n }));
        const large = try writeShape(s, c.shape, c.n * 8, try std.fmt.allocPrint(s.arena(), "{t}-{d}", .{ c.shape, c.n * 8 }));
        const empty: []const u8 = if (c.shape == .modules) "empty" else "empty/M.beni";
        const id = try std.fmt.allocPrint(s.arena(), "the growth of {s}, {t}", .{ name, c.shape });
        const verdict = try s.growthVerdict(stage, c.gate, empty, small, large, c.n) orelse {
            std.debug.print("PERF  SKIP   {s}  no instruction counter on this host\n", .{id});
            return error.SkipZigTest;
        };
        s.finish(id, verdict) catch |err| switch (err) {
            error.PerfRegression => green = false,
        };
    }
    return green;
}

/// Red when a growth scenario was.
fn expectGrowth(green: bool) !void {
    if (!green) return error.PerfRegression;
}

// Lexing: a token stream as long as its input, one module or one line.
// Calibration: decls 8.2, long_list 8.1, deep 8.0.
test "the lexer's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try expectGrowth(try stageGrowth(&s, "lexing", lex_stage, &.{
        .{ .shape = .decls, .n = 1_000 },
        .{ .shape = .long_list, .n = 500 },
        .{ .shape = .deep, .n = 500 },
    }));
}

// Parsing. `deep` is parsed by `dump --stage=bir`, not `--stage=ast`: the
// AST dump indents each level of nesting by its depth, so its OUTPUT is n²
// for n levels (25 at 8n), and the lowering after the parse is linear.
// Calibration: decls 8.1, long_list 8.0, let_chain 8.1, deep 8.0.
test "the parser's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const wide = try stageGrowth(&s, "parsing", parse_stage, &.{
        .{ .shape = .decls, .n = 1_000 },
        .{ .shape = .long_list, .n = 500 },
        .{ .shape = .let_chain, .n = 2_000 },
    });
    const deep = try stageGrowth(&s, "parsing nested input", lower_stage, &.{
        .{ .shape = .deep, .n = 500 },
    });
    try expectGrowth(wide and deep);
}

// Lowering to BIR. Calibration: decls 8.0, let_chain 8.1, wide_case 8.1.
test "BIR lowering's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try expectGrowth(try stageGrowth(&s, "lowering", lower_stage, &.{
        .{ .shape = .decls, .n = 1_000 },
        .{ .shape = .let_chain, .n = 2_000 },
        .{ .shape = .wide_case, .n = 1_000 },
    }));
}

// The type checker: constrain and solve, the interface, over many
// declarations, a long chain of bindings, many modules and record updates.
// A `pub` type of n constructors is quadratic today (#3320, the interface
// writer). Calibration: decls 8.0, let_chain 7.9, modules 8.7,
// record_updates 8.0, pub_constructors 26.1.
test "the type checker's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try expectGrowth(try stageGrowth(&s, "type checking", check_stage, &.{
        .{ .shape = .decls, .n = 1_000 },
        .{ .shape = .let_chain, .n = 500 },
        .{ .shape = .modules, .n = 50 },
        .{ .shape = .record_updates, .n = 500 },
        .{ .shape = .pub_constructors, .n = 250, .gate = .{ .ceiling = 2_900, .issue = "#3320" } },
    }));
}

// Exhaustiveness and redundancy: many small cases, and one case of n arms
// over a type of n constructors, which is superlinear today (#3403). The
// type is private, so the interface writer of #3320 is not in it.
// Calibration: small_cases 8.0, wide_case 10.0, wide_enum_case 14.0.
test "exhaustiveness checking's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try expectGrowth(try stageGrowth(&s, "exhaustiveness", check_stage, &.{
        .{ .shape = .small_cases, .n = 300 },
        .{ .shape = .wide_case, .n = 250, .gate = .{ .ceiling = 1_100, .issue = "#3403" } },
        .{ .shape = .wide_enum_case, .n = 250, .gate = .{ .ceiling = 1_550, .issue = "#3403" } },
    }));
}

// The ownership checker: many declarations that write; one function of n
// writes in a straight line, quadratic today (#3169; at 2 000 writes the walk
// passes its held-bytes limit); one push of a record of n fields (#3405);
// and #3298's chain of n `case`s on helpers that write, checked for `node`.
// Calibration: pushes 8.0, push_chain 45.9, wide_record_push 16.4,
// sequential_cases 49.4; since #3474 (the memos of a run met or deduplicated
// again), 44.8, from 47.4 on master the same day.
test "the ownership checker's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    const module = try stageGrowth(&s, "the ownership check", check_stage, &.{
        .{ .shape = .pushes, .n = 500 },
        .{ .shape = .push_chain, .n = 125, .gate = .{ .ceiling = 5_100, .issue = "#3169" } },
        .{ .shape = .wide_record_push, .n = 50, .gate = .{ .ceiling = 1_800, .issue = "#3405" } },
    });
    const program = try stageGrowth(&s, "the ownership check of a program", check_node_stage, &.{
        .{ .shape = .sequential_cases, .n = 10, .gate = .{ .ceiling = 4_950, .issue = "#3298" } },
    });
    try expectGrowth(module and program);
}

// JavaScript emission with source maps, less the check of the same build.
// One case over n constructors is superlinear today (#3408).
// Calibration: decls 8.1, let_chain 8.2, wide_case 11.6.
test "JavaScript emission's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try expectGrowth(try stageGrowth(&s, "emission", emit_stage, &.{
        .{ .shape = .decls, .n = 1_000 },
        .{ .shape = .let_chain, .n = 500 },
        .{ .shape = .wide_case, .n = 250, .gate = .{ .ceiling = 1_300, .issue = "#3408" } },
    }));
}

// The release optimiser, less the development build of the same program.
// Many independent declarations are superlinear today (#3404).
// Calibration: let_chain 7.9, decls 14.8, record_updates 13.2.
test "the release optimiser's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try expectGrowth(try stageGrowth(&s, "the release optimiser", release_stage, &.{
        .{ .shape = .let_chain, .n = 500 },
        .{ .shape = .decls, .n = 500, .gate = .{ .ceiling = 1_650, .issue = "#3404" } },
        .{ .shape = .record_updates, .n = 500, .gate = .{ .ceiling = 1_450, .issue = "#3404" } },
    }));
}

// The formatter. Not `deep`: the formatter breaks a nesting it cannot fit
// on a line and indents each level by its depth, so its OUTPUT is n² for n
// levels (167 kB at 400 levels, 2.6 MB at 1 600). Calibration: decls 8.1,
// let_chain 8.1, long_list 8.1.
test "the formatter's work grows linearly with its input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try expectGrowth(try stageGrowth(&s, "formatting", fmt_stage, &.{
        .{ .shape = .decls, .n = 1_000 },
        .{ .shape = .let_chain, .n = 2_000 },
        .{ .shape = .long_list, .n = 500 },
    }));
}

// The negative control: an input of n² elements, through the same gate on
// two stages, must be red, or the gate could not see a quadratic stage.
// Calibration: 60 at 8n parsing, 45 checking.
test "the growth gate rejects a quadratic input" {
    var s = try Perf.init(.concurrent);
    defer s.deinit();
    try s.w.write("empty/M.beni", "pub x : Int\nx =\n    1\n");
    const small = try writeShape(&s, .quadratic, 30, "small");
    const large = try writeShape(&s, .quadratic, 240, "large");
    for ([_]Stage{ parse_stage, check_stage }) |stage| {
        const verdict = try s.growthVerdict(stage, .{}, "empty/M.beni", small, large, 30) orelse return error.SkipZigTest;
        // Green here is the control's failure: the gate let n² through.
        try s.finish(try std.fmt.allocPrint(s.arena(), "the negative control, {s}, is rejected", .{stage.args[0]}), .{
            .green = !verdict.green,
            .detail = verdict.detail,
        });
    }
}

/// Optional performance instrumentation, used only by test-perf.
const InstructionCounter = struct {
    fd: i32,

    pub fn open() ?InstructionCounter {
        if (@import("builtin").os.tag != .linux) return null;
        const linux = std.os.linux;
        var attr: linux.perf_event_attr = .{
            .type = .HARDWARE,
            .config = @backingInt(linux.PERF.COUNT.HW.INSTRUCTIONS),
            .flags = .{ .inherit = true, .exclude_kernel = true, .exclude_hv = true },
        };
        const rc = linux.perf_event_open(&attr, 0, -1, -1, linux.PERF.FLAG.FD_CLOEXEC);
        if (linux.errno(rc) != .SUCCESS) return null;
        return .{ .fd = @intCast(rc) };
    }

    pub fn read(c: InstructionCounter) u64 {
        var value: u64 = 0;
        _ = std.os.linux.read(c.fd, @ptrCast(&value), @sizeOf(u64));
        return value;
    }
};
