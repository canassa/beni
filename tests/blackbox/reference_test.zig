//! What `browser-reference`, the oracle for `browser-inline`, may share with
//! it (`docs/design/browser-reference.md` §3). The oracle is worth only what
//! it does not share, so the sharing is held to lists here, read from the
//! sources:
//!
//! - **The lowering** (`tests/platforms/reference/zig/root.zig`) sets only
//!   the `Lowering` fields, and calls only the `Context` and `Tree`
//!   functions, its `allowed` declaration names; every other is an analysis
//!   fact or a helper of `inline`'s.
//! - **The interface** (`src/markup/Interface.zig`): every public function of
//!   `Context` and `Tree`, and every field of `Lowering`, is on that list or
//!   on `denied` below. A name the interface gains later fails here until a
//!   person places it.
//! - **The platform** layers on `browser-base` alone, and none of its modules
//!   imports a module that only `browser-inline`, `browser` or `browser-tea`
//!   has.

const std = @import("std");
const world = @import("world.zig");

const Io = std.Io;
const testing = std.testing;

const lowering_path = "tests/platforms/reference/zig/root.zig";
const interface_path = "src/markup/Interface.zig";
const platform_dir = "tests/platforms/reference";

/// What the lowering must never use: the analysis facts the tree carries for
/// a program lowering, its template, group and piece helpers, and the
/// program hook's whole surface (browser-reference.md §3).
const denied = .{
    .lowering_fields = .{ "parameterised_templates", "groups", "programs", "program", "piece", "placements", "places", "constructs", "arm_fields", "effects", "no_markup_values", "markup_values", "primitives", "prerenders", "keeps_let", "reads_handler_at_event", "evaluates_hole_once", "hands_own" },
    .tree = .{ "pathOf", "identitySafe", "isConstant", "everyRender", "readsOf", "itemOnly", "propsOf", "letReaders", "mayBeProgramView", "valueShape" },
    .context = .{
        "rowValuesApart",           "grouped",                    "bindInputs",                 "bindLet",                      "unbindInputs",
        "rootValues",               "reportTrustedTypes",         "rowTemplate",                "templatePlan",                 "templateHoles",
        "templateCapture",          "templateValue",              "templateScope",              "pieceEventCtor",               "groupBuckets",
        "keyBuckets",               "pieceRoot",                  "pieceArm",                   "pieceRootArg",                 "rootLetReaders",
        "valueReadsLet",            "valueSafe",                  "valuePureTotal",             "pieceExport",                  "pieceArity",
        "pieceViewEnter",           "reachesDebug",               "rowValuesOf",                "programInit",                  "programStart",
        "programRecordField",       "programViewModel",           "programField",               "programSettles",               "programRetitles",
        "programReport",            "programReportAt",            "programKeys",                "programHole",                  "programCalls",
        "programGroupsOf",          "programUpdate",              "programArm",                 "programArmFields",             "programViewEnter",
        "programViewLeave",         "programMessage",             "programRows",                "programRootRow",               "programModelCell",
        "programModelKept",         "programRootArgs",            "programPiece",               "programPieceName",             "programPieceArgs",
        "programPieceKey",          "programPieceMessage",        "programPieceWrap",           "programMessageFields",         "programDispatch",
        "programList",              "programEdits",               "programIndex",               "programRowBake",               "programCallee",
        "programInlineArgs",        "programInlineEnter",         "programInlineLeave",         "programBranch",                "programBranchArm",
        "programBranchEnter",       "programBranchValue",         "programBranchChoose",        "programBranchChooseAll",       "programBranchBind",
        "programBranchStatements",  "programShowFallback",        "programShowFallbackIsText",  "programShowEffect",            "programModelValue",
        "programShowFallbackText",  "programNestedEnter",         "programBranchEager",         "programViewStatements",        "programLet",
        "programViewLetSlots",      "programViewLetsEnter",       "programViewStatementGroups", "programBranchStatementGroups", "programSubscriptions",
        "programSubscriptionStart", "programSubscriptionMessage", "programCommand",             "programPure",                  "programDataSchema",
        "programDataBind",          "openFence",                  "closeFence",                 "programViewStatementsEnter",   "rowLetsPureTotal",
        "pieceEventCall",           "pieceEventArgs",             "programPieceWhole",          "programPieceReaches",          "programDispatchSome",
    },
};

/// The `Context` fields a lowering reads as values, not calls.
const context_fields = [_][]const u8{ "js", "build", "arena" };

/// Fields of the markup tree's records that carry an analysis's facts for
/// a program lowering (read sets, inputs, captures, a helper call, an
/// effect bit): never read, through any accessor (browser-reference.md §3).
const denied_fields = [_][]const u8{ "inputs", "reads", "lets", "reads_index", "captures", "selector", "impure", "item_is_primitive", "value_is_primitive", "call" };

/// The module-level functions of the interface: none is allowed.
const denied_module = [_][]const u8{ "numberText", "checkTargets", "keepsEveryLet", "keepsEveryHandler", "evaluatesNoHoleOnce", "keepsNoLet" };

fn read(arena: std.mem.Allocator, path: []const u8) ![]const u8 {
    return Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(world.max_stream_bytes));
}

/// The quoted names of `.<group> = .{ … }` in `allowed` of the lowering.
fn allowedNames(arena: std.mem.Allocator, source: []const u8, group: []const u8) ![]const []const u8 {
    const decl = std.mem.indexOf(u8, source, "pub const allowed = .{") orelse return error.NoAllowedList;
    const key = try std.fmt.allocPrint(arena, ".{s} = .{{", .{group});
    const at = std.mem.indexOfPos(u8, source, decl, key) orelse return error.NoAllowedGroup;
    const end = std.mem.indexOfScalarPos(u8, source, at + key.len, '}') orelse return error.NoAllowedGroup;
    return quoted(arena, source[at + key.len .. end]);
}

fn quoted(arena: std.mem.Allocator, text: []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfScalarPos(u8, text, i, '"')) |open| {
        const close = std.mem.indexOfScalarPos(u8, text, open + 1, '"') orelse break;
        try out.append(arena, text[open + 1 .. close]);
        i = close + 1;
    }
    return out.items;
}

fn has(list: anytype, name: []const u8) bool {
    inline for (list) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

fn hasSlice(list: []const []const u8, name: []const u8) bool {
    for (list) |x| if (std.mem.eql(u8, x, name)) return true;
    return false;
}

/// The names `<prefix>NAME` the source uses: `cx.value(`, `tree.kind(`.
fn usedAfter(arena: std.mem.Allocator, source: []const u8, prefix: []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, source, i, prefix)) |at| {
        const before_ok = at == 0 or !(std.ascii.isAlphanumeric(source[at - 1]) or source[at - 1] == '_' or source[at - 1] == '.');
        var j = at + prefix.len;
        while (j < source.len and (std.ascii.isAlphanumeric(source[j]) or source[j] == '_')) j += 1;
        if (before_ok and j > at + prefix.len) try out.append(arena, source[at + prefix.len .. j]);
        i = j;
    }
    return out.items;
}

/// The body of `pub const <name> = struct {` in the interface, to its
/// closing `};` at column 0.
fn structBody(source: []const u8, name: []const u8, arena: std.mem.Allocator) ![]const u8 {
    const head = try std.fmt.allocPrint(arena, "\npub const {s} = struct {{\n", .{name});
    const at = std.mem.indexOf(u8, source, head) orelse return error.NoStruct;
    const end = std.mem.indexOfPos(u8, source, at + head.len, "\n};\n") orelse return error.NoStruct;
    return source[at + head.len .. end];
}

/// `    pub fn NAME(` lines at the struct's own depth.
fn publicFunctions(arena: std.mem.Allocator, body: []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, body, '\n');
    while (lines.next()) |line| {
        const p = "    pub fn ";
        if (!std.mem.startsWith(u8, line, p)) continue;
        const rest = line[p.len..];
        const end = std.mem.indexOfScalar(u8, rest, '(') orelse continue;
        var name = rest[0..end];
        if (std.mem.startsWith(u8, name, "@\"")) name = name[2 .. name.len - 1];
        try out.append(arena, name);
    }
    return out.items;
}

/// `    NAME: ` field lines at the struct's own depth.
fn fields(arena: std.mem.Allocator, body: []const u8) ![]const []const u8 {
    var out: std.ArrayList([]const u8) = .empty;
    var lines = std.mem.splitScalar(u8, body, '\n');
    while (lines.next()) |line| {
        if (line.len < 5 or !std.mem.startsWith(u8, line, "    ") or !std.ascii.isLower(line[4])) continue;
        var j: usize = 4;
        while (j < line.len and (std.ascii.isAlphanumeric(line[j]) or line[j] == '_')) j += 1;
        if (j + 1 < line.len and line[j] == ':' and line[j + 1] == ' ') try out.append(arena, line[4..j]);
    }
    return out.items;
}

test "the reference lowering uses only what browser-reference.md §3 allows" {
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const source = try read(arena, lowering_path);
    const ok_tree = try allowedNames(arena, source, "tree");
    const ok_context = try allowedNames(arena, source, "context");
    const ok_fields = try allowedNames(arena, source, "lowering_fields");
    var bad = false;
    for (try usedAfter(arena, source, "cx.")) |name| {
        if (hasSlice(ok_context, name) or hasSlice(&context_fields, name)) continue;
        std.debug.print("{s}: `cx.{s}` is not on `allowed.context` (browser-reference.md §3)\n", .{ lowering_path, name });
        bad = true;
    }
    for (try usedAfter(arena, source, "tree.")) |name| {
        if (hasSlice(ok_tree, name)) continue;
        std.debug.print("{s}: `tree.{s}` is not on `allowed.tree` (browser-reference.md §3)\n", .{ lowering_path, name });
        bad = true;
    }
    // The `Lowering` initialiser's fields.
    const init_at = std.mem.indexOf(u8, source, "m.Lowering{") orelse return error.NoLowering;
    const init_end = std.mem.indexOfPos(u8, source, init_at, "}};") orelse return error.NoLowering;
    var lines = std.mem.splitScalar(u8, source[init_at..init_end], '\n');
    while (lines.next()) |line| {
        const t = std.mem.trimStart(u8, line, " ");
        if (!std.mem.startsWith(u8, t, ".")) continue;
        var j: usize = 1;
        while (j < t.len and (std.ascii.isAlphanumeric(t[j]) or t[j] == '_')) j += 1;
        if (j >= t.len or !std.mem.startsWith(u8, t[j..], " = ")) continue;
        const name = t[1..j];
        if (hasSlice(ok_fields, name)) continue;
        std.debug.print("{s}: the `Lowering` field `{s}` is not on `allowed.lowering_fields`\n", .{ lowering_path, name });
        bad = true;
    }
    // Nothing allowed is also denied.
    for (ok_tree) |n| if (has(denied.tree, n)) {
        std.debug.print("`{s}` is both allowed and denied\n", .{n});
        bad = true;
    };
    for (ok_context) |n| if (has(denied.context, n)) {
        std.debug.print("`{s}` is both allowed and denied\n", .{n});
        bad = true;
    };
    for (ok_fields) |n| if (has(denied.lowering_fields, n)) {
        std.debug.print("`{s}` is both allowed and denied\n", .{n});
        bad = true;
    };
    // A call through the type, or through a name bound to `cx` or `tree`,
    // which the textual scan above would not see.
    for (try usedAfter(arena, source, "m.")) |name| {
        if (name.len == 0 or !std.ascii.isLower(name[0])) continue;
        std.debug.print("{s}: `m.{s}` calls a function of the interface module itself (browser-reference.md §3)\n", .{ lowering_path, name });
        bad = true;
    }
    for ([_][]const u8{ "m.Context.", "m.Tree.", "&cx", "&tree", "@field(" }) |pattern| {
        if (std.mem.indexOf(u8, source, pattern) != null) {
            std.debug.print("{s}: `{s}` reaches the interface around the checked names (browser-reference.md §3)\n", .{ lowering_path, pattern });
            bad = true;
        }
    }
    // A name bound to `cx` or `tree` (`_ = tree;` discards, binds nothing).
    var bindings = std.mem.splitScalar(u8, source, '\n');
    while (bindings.next()) |line| {
        const t = std.mem.trim(u8, line, " ");
        if (!std.mem.startsWith(u8, t, "const ") and !std.mem.startsWith(u8, t, "var ")) continue;
        for ([_][]const u8{ " = cx;", " = tree;", " = cx,", " = tree," }) |end| if (std.mem.endsWith(u8, t, end)) {
            std.debug.print("{s}: `{s}` binds the interface to another name (browser-reference.md §3)\n", .{ lowering_path, t });
            bad = true;
        };
    }
    // A field that carries an analysis fact, read through any accessor: a
    // `.name` not followed by `(`.
    for (denied_fields) |field| {
        const key = try std.fmt.allocPrint(arena, ".{s}", .{field});
        var at: usize = 0;
        while (std.mem.indexOfPos(u8, source, at, key)) |i| {
            const end = i + key.len;
            at = end;
            if (end < source.len and (std.ascii.isAlphanumeric(source[end]) or source[end] == '_' or source[end] == '(')) continue;
            std.debug.print("{s}: reads the field `{s}`, an analysis fact (browser-reference.md §3)\n", .{ lowering_path, field });
            bad = true;
        }
    }
    if (bad) return error.ReferenceSharesWithInline;
}

test "every public name of the markup interface is placed for the reference lowering" {
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const source = try read(arena, lowering_path);
    const interface = try read(arena, interface_path);
    var bad = false;
    const groups = [_]struct { name: []const u8, group: []const u8, functions: bool }{
        .{ .name = "Context", .group = "context", .functions = true },
        .{ .name = "Tree", .group = "tree", .functions = true },
        .{ .name = "Lowering", .group = "lowering_fields", .functions = false },
    };
    inline for (groups) |g| {
        const body = try structBody(interface, g.name, arena);
        const names = if (g.functions) try publicFunctions(arena, body) else try fields(arena, body);
        const ok = try allowedNames(arena, source, g.group);
        const no = @field(denied, g.group);
        for (names) |name| {
            if (hasSlice(ok, name) or has(no, name)) continue;
            std.debug.print("{s}: `{s}.{s}` is on neither the reference lowering's allowed list nor `denied` in tests/blackbox/reference_test.zig: place it (browser-reference.md §3)\n", .{ interface_path, g.name, name });
            bad = true;
        }
    }
    // The interface module's own public functions: each is denied.
    var top = std.mem.splitScalar(u8, interface, '\n');
    while (top.next()) |line| {
        const p = "pub fn ";
        if (!std.mem.startsWith(u8, line, p)) continue;
        const end = std.mem.indexOfScalar(u8, line[p.len..], '(') orelse continue;
        const name = line[p.len..][0..end];
        if (hasSlice(&denied_module, name)) continue;
        std.debug.print("{s}: the module-level `{s}` is not in `denied_module` of tests/blackbox/reference_test.zig: place it (browser-reference.md §3)\n", .{ interface_path, name });
        bad = true;
    }
    if (bad) return error.UnplacedInterfaceName;
}

test "the reference platform layers on browser-base alone and imports nothing of the old or the inline platforms" {
    var arena_state = std.heap.ArenaAllocator.init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const manifest = try read(arena, platform_dir ++ "/beni.json");
    const parsed = try std.json.parseFromSliceLeaky(struct { platforms: []const []const u8 = &.{}, lists: ?[]const u8 = null }, arena, manifest, .{ .ignore_unknown_fields = true });
    try testing.expectEqual(@as(usize, 1), parsed.platforms.len);
    try testing.expectEqualStrings("browser-base", parsed.platforms[0]);
    // No `"lists"`: lists and records are copied (browser-reference.md §2).
    try testing.expect(parsed.lists == null);
    // Modules only `browser-inline`, `browser` or `browser-tea` have.
    const foreign_modules = [_][]const u8{ "Inline", "Rt" };
    var dir = try Io.Dir.cwd().openDir(testing.io, platform_dir, .{ .iterate = true });
    defer dir.close(testing.io);
    var walker = try dir.walk(arena);
    defer walker.deinit();
    var bad = false;
    while (try walker.next(testing.io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".beni")) continue;
        const text = try dir.readFileAlloc(testing.io, entry.path, arena, .limited(world.max_stream_bytes));
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |line| {
            if (!std.mem.startsWith(u8, line, "import ")) continue;
            var words = std.mem.tokenizeScalar(u8, line["import ".len..], ' ');
            const module = words.next() orelse continue;
            for (foreign_modules) |f| if (std.mem.eql(u8, module, f)) {
                std.debug.print("{s}/{s}: imports `{s}`, which the reference must not share (browser-reference.md §3)\n", .{ platform_dir, entry.path, module });
                bad = true;
            };
        }
    }
    if (bad) return error.ReferenceImportsInline;
}
