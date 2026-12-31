//! The page fuzzer (`tests/browser/fuzz.mjs`, docs/design/browser-direct.md
//! §8.3, amended 2026-10-09) proved on a program of its own: the message
//! types it reads from the checker (`beni dump --stage=writes
//! --msg-types`), two clean builds that agree, and builds with one write
//! broken, each of which it must catch — a fuzzer that never fails proves
//! nothing. The corpus walker runs the same fuzzer on every `browser/tea/`
//! and `browser/inline/` page (`corpus_test.zig`, `fuzzPair`).
//!
//! The builds are `browser-inline`'s, whose `--fuzz` build hands the
//! fuzzer its dispatcher (`browser-inline.md` §8.3, amended 2026-12-10).
//! The two tests named `browser-tea:` keep what only that platform has —
//! several programs on one page, and a guarded send installed once — until
//! it retires (`plans/966-port.md`, F2).
//!
//! A broken build is a copy of a development build with one write
//! skipped, the stale page the fuzzer exists to find: a text hole's when
//! the count is negative — which no view event of `program` makes, so
//! only a message drawn from the message type reaches it — and, in
//! `document`, every write after the first of an attribute hole, a
//! controlled input's `.value`, a keyed list, and the page's title.
//!
//! Each fuzz run goes through the run-hash cache like a scenario's program
//! run (`run_hash.checkDigested`): Node runs only when the builds, the
//! harness or the expectation changed, and a fuzz that did what the test
//! expects puts its digest in.

const std = @import("std");
const testing = std.testing;
const world = @import("world.zig");
const World = world.World;
const browser = @import("browser.zig");
const run_hash = @import("run_hash.zig");

/// The platform every test builds for but the two named `browser-tea:`.
const inline_platform = "--platform=browser-inline";

/// Every constructor of `Msg` is built by a button, so `update` keeps every
/// arm (backend.md §9, *A `case` arm on a constructor nothing builds*); a
/// message no code builds would reach no arm of its own.
const program =
    \\import Html exposing (Html)
    \\import Tea
    \\
    \\
    \\type Color
    \\    = Red
    \\    | Green
    \\
    \\
    \\type Msg
    \\    = Inc
    \\    | Add Int
    \\    | Name String
    \\    | Paint Color
    \\    | Set { count : Int, flag : Bool }
    \\    | Many (List Int)
    \\    | Pair (Int × String)
    \\    | Pick (Maybe Color)
    \\
    \\
    \\type alias Model =
    \\    color : Color
    \\    flag : Bool
    \\    n : Int
    \\    name : String
    \\
    \\
    \\update : Msg, Model → Model
    \\update msg m =
    \\    case msg of
    \\        Inc →
    \\            { m | n = m.n + 1 }
    \\
    \\        Add k →
    \\            { m | n = m.n + k }
    \\
    \\        Name s →
    \\            { m | name = s }
    \\
    \\        Paint c →
    \\            { m | color = c }
    \\
    \\        Set r →
    \\            { m | flag = r.flag, n = r.count }
    \\
    \\        Many xs →
    \\            { m | n = List.length xs }
    \\
    \\        Pair ( k, s ) →
    \\            { m | n = k, name = s }
    \\
    \\        Pick (Just c) →
    \\            { m | color = c }
    \\
    \\        Pick Nothing →
    \\            m
    \\
    \\
    \\view : Model → Html Msg
    \\view m =
    \\    <main>
    \\        <p id="n">{m.n}</p>
    \\        <p id="name">{m.name}</p>
    \\        <p id="color">{if m.color == Red then "red" else "green"}</p>
    \\        <p id="flag">{if m.flag then "on" else "off"}</p>
    \\        <button onClick={Inc}>inc</button>
    \\        <button onClick={Add 2}>add</button>
    \\        <button onClick={Name "x"}>name</button>
    \\        <button onClick={Paint Green}>paint</button>
    \\        <button onClick={Set { count = 7, flag = True }}>set</button>
    \\        <button onClick={Many [ 1, 2 ]}>many</button>
    \\        <button onClick={Pair ( 3, "p" )}>pair</button>
    \\        <button onClick={Pick (Just Red)}>pick</button>
    \\    </main>
    \\
    \\
    \\main : Tea.Program
    \\main =
    \\    Tea.sandbox
    \\        { init = λ⊤ → { color = Red, flag = False, n = 0, name = "" }, update = update, view = view }
    \\
;

/// `program`'s message type, as the dump writes it.
const program_types =
    \\{"program":"Main.main","index":null,"kind":"Tea.sandbox","msg":[["n",0],[{"Inc":[],"Add":["i"],"Name":["s"],"Paint":[["n",1]],"Set":[{"count":"i","flag":"b"}],"Many":[["l","i"]],"Pair":[["t","i","s"]],"Pick":[["n",2,["n",1]]]},{"Red":[],"Green":[]},{"Just":[0],"Nothing":[]}]]}
    \\
;

/// A document program whose every message writes one other kind of
/// thing: a controlled input's value, the title, an attribute, a keyed
/// list. Every constructor is built by a button or a row.
const document =
    \\import Cmd exposing (Cmd)
    \\import Html exposing (Html)
    \\import Sub
    \\import Tea
    \\
    \\
    \\type Msg
    \\    = Typed String
    \\    | Retitle String
    \\    | Mark Bool
    \\    | Push Int
    \\    | Remove Int
    \\
    \\
    \\type alias Model =
    \\    marked : Bool
    \\    rows : List Int
    \\    text : String
    \\    title : String
    \\
    \\
    \\update : Msg, Model → Model × Cmd Msg
    \\update msg m =
    \\    case msg of
    \\        Typed s →
    \\            ( { m | text = s }, Cmd.none )
    \\
    \\        Retitle s →
    \\            ( { m | title = s }, Cmd.none )
    \\
    \\        Mark b →
    \\            ( { m | marked = b }, Cmd.none )
    \\
    \\        Push k →
    \\            ( { m | rows = [ …m.rows, k ] }, Cmd.none )
    \\
    \\        Remove k →
    \\            ( { m | rows = List.filter m.rows λr → r ≠ k }, Cmd.none )
    \\
    \\
    \\view : Model → Tea.Document Msg
    \\view m =
    \\    { title = m.title
    \\    , body =
    \\        <main>
    \\            <input id="text" value={m.text} onInput={Typed} />
    \\            <p id="mark" class={if m.marked then "on" else "off"}>mark</p>
    \\            <ul>
    \\                <For each={m.rows} keyed={String.fromInt}>
    \\                    {λr → <li onClick={Remove r}>{r}</li>}
    \\                </For>
    \\            </ul>
    \\            <button onClick={Retitle "x"}>retitle</button>
    \\            <button onClick={Mark True}>mark</button>
    \\            <button onClick={Push 1}>push</button>
    \\        </main>
    \\    }
    \\
    \\
    \\main : Tea.Program
    \\main =
    \\    Tea.document
    \\        { init = λ⊤ → ( { marked = False, rows = [ 1, 2, 3 ], text = "", title = "start" }, Cmd.none )
    \\        , update = update
    \\        , view = view
    \\        , subscriptions = λ_ → Sub.none
    \\        }
    \\
;

/// Write `source`, build it twice for `platform` in development with
/// `--fuzz` (messages go as values only between `--fuzz` builds), into
/// `a/` and `b/`, and dump its message types into `types.jsonl`.
fn setUp(w: *World, source: []const u8, platform: []const u8) !void {
    try w.write("Main.beni", source);
    for ([_][]const u8{ "--out=a", "--out=b" }) |out| {
        const built = try w.runWith(&.{ "build", platform, "--fuzz", out, "Main.beni" }, .{ .raw_diagnostics = true });
        if (built.exit_code != 0 or built.stderr.len != 0) {
            std.debug.print("beni build {s} exited {d}\n{s}\n", .{ out, built.exit_code, built.stderr });
            return error.BuildFailed;
        }
    }
    const dumped = try w.runWith(&.{ "dump", "--stage=writes", "--msg-types", platform, "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqual(@as(u8, 0), dumped.exit_code);
    try w.write("types.jsonl", dumped.stdout);
}

/// Break `b/`: the count's hole — the first text hole the mount writes,
/// `<p id="n">` — is written only when the count is not negative.
fn breakCountHole(w: *World) !void {
    const arena = w.arena.allocator();
    const js = try w.read("b/Main.mjs");
    // `    Inline$text($elements$8[0], `${$t$10}`);`: the first `Inline$text(`
    // call is the first hole's, its value the template's one name.
    const at = std.mem.indexOf(u8, js, "  Inline$text(") orelse return error.NoHoleWrite;
    const start = (std.mem.lastIndexOfScalar(u8, js[0..at], '\n') orelse return error.NoHoleWrite) + 1;
    const end = std.mem.indexOfScalarPos(u8, js, at, '\n') orelse return error.NoHoleWrite;
    const line = js[start..end];
    const write = std.mem.trimStart(u8, line, " ");
    const open = (std.mem.indexOf(u8, write, "${") orelse return error.NoHoleWrite) + 2;
    const close = std.mem.indexOfScalarPos(u8, write, open, '}') orelse return error.NoHoleWrite;
    const guarded = try std.fmt.allocPrint(arena, "{s}if ({s} >= 0) {s}", .{ line[0 .. line.len - write.len], write[open..close], write });
    try w.write("b/Main.mjs", try std.mem.concat(arena, u8, &.{ js[0..start], guarded, js[end..] }));
}

/// Break `b/Main.mjs`: the runtime function `callee` is called once, at
/// mount, and never again — every later write it would make is missed. For
/// a call whose arguments span lines, which `breakAfterMount` cannot wrap.
fn breakCallAfterMount(w: *World, callee: []const u8) !void {
    const arena = w.arena.allocator();
    const js = try w.read("b/Main.mjs");
    // The import line names `callee` too: only the calls after it change.
    const body = (std.mem.indexOfScalar(u8, js, '\n') orelse return error.NoWriteToBreak) + 1;
    const call = try std.mem.concat(arena, u8, &.{ callee, "(" });
    if (std.mem.indexOf(u8, js[body..], call) == null) {
        std.debug.print("b/Main.mjs calls no `{s}`: the emitted write this test breaks moved\n", .{callee});
        return error.NoWriteToBreak;
    }
    const calls = try std.mem.replaceOwned(u8, arena, js[body..], call, "broken$(");
    try w.write("b/Main.mjs", try std.mem.concat(arena, u8, &.{
        js[0..body],
        calls,
        try std.fmt.allocPrint(arena, "let calls$ = 0;\nfunction broken$(...args) {{\n  if (calls$++ === 0) return {s}(...args);\n}}\n", .{callee}),
    }));
}

/// Break `b/`'s file `path`: the statement on the first line holding
/// `needle` runs once, at mount, and never again — every later write it
/// would make is missed.
fn breakAfterMount(w: *World, path: []const u8, needle: []const u8) !void {
    const arena = w.arena.allocator();
    const js = try w.read(path);
    const at = std.mem.indexOf(u8, js, needle) orelse {
        std.debug.print("{s} holds no `{s}`: the emitted write this test breaks moved\n", .{ path, needle });
        return error.NoWriteToBreak;
    };
    const start = (std.mem.lastIndexOfScalar(u8, js[0..at], '\n') orelse 0) + 1;
    const end = std.mem.indexOfScalarPos(u8, js, at, '\n') orelse js.len;
    const line = js[start..end];
    const statement = std.mem.trimStart(u8, line, " ");
    try w.write(path, try std.mem.concat(arena, u8, &.{
        "let broken$ = false;\n",
        js[0..start],
        line[0 .. line.len - statement.len],
        "if (!broken$) { broken$ = true; ",
        statement,
        " }",
        js[end..],
    }));
}

/// The fuzz of `f`, expected to end with `code` and print `stdout`, unless
/// the cache holds this exact run (`run_hash.checkDigested`).
fn expectFuzz(w: *World, given: browser.Fuzz, code: u8, stdout: []const u8) !void {
    return expectFuzzReport(w, given, code, stdout, null);
}

/// `expectFuzz`, and with `stderr` not null, the fuzz prints that on
/// stderr too.
fn expectFuzzReport(w: *World, given: browser.Fuzz, code: u8, stdout: []const u8, stderr: ?[]const u8) !void {
    const arena = w.arena.allocator();
    // Two seeds of fifteen steps, whatever the gates' corpus fuzz runs.
    var f = given;
    f.seeds = "1,2";
    f.steps = 15;
    const h = try browser.harness(testing.io);
    const fuzz_digest = try browser.fuzzDigest(arena, w, h, f);
    const digest = if (stderr) |e|
        try run_hash.digestOf(arena, &.{ fuzz_digest, &.{code}, stdout, "stderr", e })
    else
        try run_hash.digestOf(arena, &.{ fuzz_digest, &.{code}, stdout });
    const Run = struct {
        w: *World,
        h: browser.Harness,
        f: browser.Fuzz,
        code: u8,
        stdout: []const u8,
        stderr: ?[]const u8,
        fn go(r: @This()) anyerror!bool {
            const got = try browser.fuzz(r.w, r.h, null, r.f, world.default_timeout_ms);
            const stderr_ok = if (r.stderr) |e| std.mem.eql(u8, got.stderr, e) else true;
            if (got.exit_code == r.code and std.mem.eql(u8, got.stdout, r.stdout) and stderr_ok) return true;
            std.debug.print("the fuzz did not do what the test expects\n--- stdout ---\n{s}--- stderr ---\n{s}--- code {d} ---\n", .{ got.stdout, got.stderr, got.exit_code });
            try testing.expectEqualStrings(r.stdout, got.stdout);
            if (r.stderr) |e| try testing.expectEqualStrings(e, got.stderr);
            try testing.expectEqual(r.code, got.exit_code);
            return false;
        }
    };
    // A verdict that may be recorded proves the page replays itself.
    var replayed = f;
    replayed.replay = true;
    if (try run_hash.checkDigested(w, digest, Run{ .w = w, .h = h, .f = replayed, .code = code, .stdout = stdout, .stderr = stderr }, Run.go)) |ok| {
        if (!ok) return error.FuzzMismatch;
    }
}

test "the message type the fuzzer draws from is the checker's: every constructor and its payload's types" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", program);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "dump", "--stage=writes", "--msg-types", "--platform=browser-inline", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // A record's fields by name, a tuple, a list, a `Maybe` of another of
    // the program's types: `Debug.toString`'s descriptor of the type.
    try testing.expectEqualStrings(program_types, r.stdout);
    try testing.expectEqualStrings("", r.stderr);
    try testing.expectEqual(@as(u8, 0), r.exit_code);
}

test "browser-tea: a lambda's update has its parameter's type, and each of several programs its own" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Shape
        \\    = Dot
        \\    | Box Int Int
        \\
        \\
        \\counter : Int → Html Int
        \\counter n = <button onClick={1}>{n}</button>
        \\
        \\
        \\shapes : List Shape → Html Shape
        \\shapes all = <p onClick={Box 1 2}>{List.length all}</p>
        \\
        \\
        \\main : Tea.Program
        \\main =
        \\    Browser.programs
        \\        [ Tea.sandbox { init = λ⊤ → 0, update = λstep n → n + step, view = counter }
        \\        , Browser.mountAt
        \\            (Tea.sandbox { init = λ⊤ → [], update = λs all → [ s, …all ], view = shapes })
        \\            "shapes"
        \\        ]
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "dump", "--stage=writes", "--msg-types", "--platform=browser-tea", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // In the order `Browser.programs` mounts them, which is the order the
    // fuzzer numbers the mounts it sends messages to.
    try testing.expectEqualStrings(
        \\{"program":"Main.main","index":0,"kind":"Tea.sandbox","msg":["i",[]]}
        \\{"program":"Main.main","index":1,"kind":"Tea.sandbox","msg":[["n",0],[{"Dot":[],"Box":["i","i"]}]]}
        \\
    , r.stdout);
    try testing.expectEqual(@as(u8, 0), r.exit_code);
}

test "a program in the project's platform layer is listed, with its message type" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("platform/beni.json",
        \\{ "platform": true, "name": "layer", "platforms": ["browser-inline"], "reexports": ["Browser", "Html", "Tea"] }
        \\
    );
    try w.write("platform/Demo.beni",
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Msg
        \\    = Add Int
        \\    | Reset
        \\
        \\
        \\view : Int → Html Msg
        \\view n = <button onClick={Add 1}>{n}</button>
        \\
        \\
        \\update : Msg, Int → Int
        \\update msg n =
        \\    case msg of
        \\        Add k →
        \\            n + k
        \\
        \\        Reset →
        \\            0
        \\
        \\
        \\pub demo : Tea.Program
        \\demo = Tea.sandbox { init = λ⊤ → 0, update = update, view = view }
        \\
        \\
        \\--| A program whose record holds a parameter: the pass does not
        \\--| recognise it, and its messages are known.
        \\pub viewed : (Int → Html Msg) → Tea.Program
        \\viewed v = Tea.sandbox { init = λ⊤ → 0, update = update, view = v }
        \\
        \\
        \\pub blank : Int → Html Msg
        \\blank _ = <p />
        \\
    );
    try w.write("Main.beni",
        \\import Browser
        \\import Demo
        \\import Tea
        \\
        \\
        \\main : Tea.Program
        \\main = Browser.mountAt Demo.demo "root"
        \\
    );
    try w.write("Viewed.beni",
        \\import Demo
        \\import Tea
        \\
        \\
        \\main : Tea.Program
        \\main = Demo.viewed Demo.blank
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const demo = try w.runWith(&.{ "dump", "--stage=writes", "--msg-types", "--platform=platform", "Main.beni" }, .{ .raw_diagnostics = true });
    const viewed = try w.runWith(&.{ "dump", "--stage=writes", "--msg-types", "--platform=platform", "Viewed.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(
        \\{"program":"Demo.demo","index":null,"kind":"Tea.sandbox","msg":[["n",0],[{"Add":["i"],"Reset":[]}]]}
        \\
    , demo.stdout);
    try testing.expectEqualStrings("", demo.stderr);
    try testing.expectEqual(@as(u8, 0), demo.exit_code);
    try testing.expectEqualStrings(
        \\{"program":"Demo.viewed","index":null,"kind":null,"msg":[["n",0],[{"Add":["i"],"Reset":[]}]]}
        \\
    , viewed.stdout);
    try testing.expectEqualStrings("", viewed.stderr);
    try testing.expectEqual(@as(u8, 0), viewed.exit_code);
}

/// A page whose program an `if` chooses, on `browser-tea`: `first` and
/// `second` are the types of its two arms' messages.
fn chosenProgram(w: *World, first: []const u8, second: []const u8) ![]const u8 {
    return std.fmt.allocPrint(w.arena.allocator(),
        \\import Browser
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\type Step
        \\    = Up
        \\    | Down Int
        \\
        \\
        \\left : Int → Html {s}
        \\left n = <p>{{n}}</p>
        \\
        \\
        \\right : Int → Html {s}
        \\right n = <b>{{n}}</b>
        \\
        \\
        \\program : Bool → Tea.Program
        \\program first =
        \\    if first then
        \\        Tea.sandbox {{ init = λ⊤ → 0, update = λ_ n → n + 1, view = left }}
        \\
        \\    else
        \\        Tea.sandbox {{ init = λ⊤ → 0, update = λ_ n → n + 2, view = right }}
        \\
        \\
        \\main : Tea.Program
        \\main =
        \\    held = Tea.sandbox {{ init = λ⊤ → "", update = λtext _ → text, view = λtext → <i onClick={{"x"}}>{{text}}</i> }}
        \\    Browser.programs [ Browser.mountAt held "held", program False ]
        \\
    , .{ first, second });
}

test "a program an `if` chooses is listed once per arm, with the arm, and one in a local where it is mounted" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni", try chosenProgram(&w, "Step", "Int"));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "dump", "--stage=writes", "--msg-types", "--platform=browser-tea", "Main.beni" }, .{ .raw_diagnostics = true });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // `update`'s first parameter is `_` in both arms: its type is the
    // checker's all the same.
    try testing.expectEqualStrings(
        \\{"program":"Main.main","index":null,"kind":"Tea.sandbox","msg":["s",[]]}
        \\{"program":"Main.program","index":0,"kind":"Tea.sandbox","msg":[["n",0],[{"Up":[],"Down":["i"]}]],"when":[[0,0]]}
        \\{"program":"Main.program","index":1,"kind":"Tea.sandbox","msg":["i",[]],"when":[[0,1]]}
        \\
    , r.stdout);
    try testing.expectEqualStrings("", r.stderr);
    try testing.expectEqual(@as(u8, 0), r.exit_code);
}

test "functions that each call the next twice end the trace, not the machine's patience" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    var source: std.ArrayList(u8) = .empty;
    try source.appendSlice(arena, "import Tea\n\n\nmain : Tea.Program\nmain = f0 1\n");
    // 2^40 paths, none of which ends in a program.
    for (0..40) |i| try source.print(arena, "\n\nf{d} : Int → Tea.Program\nf{d} n = if n > {d} then f{d} n else f{d} (n + 1)\n", .{ i, i, i, i + 1, i + 1 });
    try source.appendSlice(arena, "\n\nf40 : Int → Tea.Program\nf40 n = f40 n\n");
    try w.write("Main.beni", source.items);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    const r = try w.runWith(&.{ "dump", "--stage=writes", "--msg-types", "--platform=browser-inline", "Main.beni" }, .{ .raw_diagnostics = true });
    try testing.expectEqualStrings("", r.stdout);
    try testing.expectEqualStrings("", r.stderr);
    try testing.expectEqual(@as(u8, 0), r.exit_code);
}

test "messages go to a program an `if` chose when its arms' message types agree, and a page whose arms differ is a fault" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE / EXECUTE / VERIFY OUTPUT       │
    // └─────────────────────────────────────────┘
    {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try setUp(&w, try chosenProgram(&w, "Step", "Step"), "--platform=browser-tea");
        try w.write("page.steps", "element \"held\"\n");
        try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl", .script = "page.steps" }, 0,
            \\program 0: 1 constructor sent
            \\program 1: 2 constructors sent
            \\seed 1: 15 steps agree (6 view events, 6 messages, 3 host steps)
            \\seed 2: 15 steps agree (9 view events, 5 messages, 1 host step)
            \\
        );
    }
    {
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        try setUp(&w, try chosenProgram(&w, "Step", "Int"), "--platform=browser-tea");
        try expectFuzzReport(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl" }, 2, "",
            \\fuzz: the message types dump (types.jsonl) lists programs a choice gives whose message types differ, so which to send is not known
            \\
        );
    }
}

test "two development builds of one program agree on every seed, messages and events alike" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, program, inline_platform);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    // Every constructor can be made, and the first eight messages of a
    // sequence send each in turn.
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl" }, 0,
        \\the program: 8 constructors sent
        \\seed 1: 15 steps agree (5 view events, 7 messages, 3 host steps)
        \\seed 2: 15 steps agree (7 view events, 7 messages, 1 host step)
        \\
    );
}

test "a build that misses one hole's write is caught, at the message that shows it, and shrunk to it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, program, inline_platform);
    try breakCountHole(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    // The seed, the step and its message; the sequence shrunk to the one
    // message that shows the stale count; the element where the pages
    // differ.
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "broken", .types = "types.jsonl" }, 1,
        \\the program: 8 constructors sent
        \\seed 1: 15 steps agree (5 view events, 7 messages, 3 host steps)
        \\development and broken differ: seed 2, step 11 of 15, message Set { count = -3, flag = False } ×39
        \\shrunk from 11 steps to 1:
        \\  message Set { count = -3, flag = False } ×39
        \\(a `message` line is a value sent to the program; the others are `.steps` lines)
        \\after message Set { count = -3, flag = False } ×39, the body differs:
        \\--- development ---
        \\    <p id="n">"-3"</p>
        \\--- broken ---
        \\    <p id="n">"0"</p>
        \\
    );
}

/// A page whose one handler is for `contextmenu`: no other event changes it.
const menu =
    \\import Html exposing (Html)
    \\import Tea
    \\
    \\
    \\type Msg
    \\    = Menu
    \\
    \\
    \\update : Msg, Int → Int
    \\update msg n =
    \\    case msg of
    \\        Menu →
    \\            n + 1
    \\
    \\
    \\view : Int → Html Msg
    \\view n =
    \\    <main>
    \\        <p id="n">{n}</p>
    \\        <div id="pad" onContextMenu={λ_ → Menu}>pad</div>
    \\    </main>
    \\
    \\
    \\main : Tea.Program
    \\main =
    \\    Tea.sandbox { init = λ⊤ → 0, update = update, view = view }
    \\
;

test "a write that only a contextmenu makes is caught, at the element that has the handler" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, menu, inline_platform);
    try breakCallAfterMount(&w, "Inline$text");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    // View events alone, no message as a value: the fuzzer must send the
    // event itself (#2693).
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "broken" }, 1,
        \\development and broken differ: seed 1, step 1 of 15, pointer body>main:nth-child(1)>div:nth-child(2) contextmenu 108 107 type:pen button:2 buttons:2
        \\  pointer body>main:nth-child(1)>div:nth-child(2) contextmenu 108 107 type:pen button:2 buttons:2
        \\after pointer body>main:nth-child(1)>div:nth-child(2) contextmenu 108 107 type:pen button:2 buttons:2, the body differs:
        \\--- development ---
        \\    <p id="n">"1"</p>
        \\--- broken ---
        \\    <p id="n">"0"</p>
        \\
    );
}

test "view events alone never reach the broken hole: no button makes the count negative" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, program, inline_platform);
    try breakCountHole(&w);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    // Why messages are drawn from the type: the same seeds with no message
    // as a value agree on the broken build.
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "broken" }, 0,
        \\seed 1: 15 steps agree (13 view events, 0 messages, 2 host steps)
        \\seed 2: 15 steps agree (13 view events, 0 messages, 2 host steps)
        \\
    );
}

test "a missed attribute write is caught at the message that changes the attribute" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, document, inline_platform);
    try breakAfterMount(&w, "b/Main.mjs", "setAttribute(\"class\"");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "broken", .types = "types.jsonl" }, 1,
        \\the program: 5 constructors sent
        \\development and broken differ: seed 1, step 6 of 15, message Mark True
        \\shrunk from 6 steps to 1:
        \\  message Mark True
        \\(a `message` line is a value sent to the program; the others are `.steps` lines)
        \\after message Mark True, the body differs:
        \\--- development ---
        \\    <p id="mark" class="on">"mark"</p>
        \\--- broken ---
        \\    <p id="mark" class="off">"mark"</p>
        \\
    );
}

test "a missed write of a controlled input's value is caught" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, document, inline_platform);
    try breakCallAfterMount(&w, "Inline$prop");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    // `.value` is the control's live value, not its attribute.
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "broken", .types = "types.jsonl" }, 1,
        \\the program: 5 constructors sent
        \\development and broken differ: seed 1, step 4 of 15, message Typed "1"
        \\shrunk from 4 steps to 1:
        \\  message Typed "1"
        \\(a `message` line is a value sent to the program; the others are `.steps` lines)
        \\after message Typed "1", the body differs:
        \\--- development ---
        \\    <input id="text" .value="1">
        \\--- broken ---
        \\    <input id="text" .value="">
        \\
    );
}

test "a keyed list that misses a change is caught, its element the list" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, document, inline_platform);
    try breakCallAfterMount(&w, "Inline$forRows");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "broken", .types = "types.jsonl" }, 1,
        \\the program: 5 constructors sent
        \\development and broken differ: seed 1, step 7 of 15, message Push 1
        \\shrunk from 7 steps to 1:
        \\  message Push 1
        \\(a `message` line is a value sent to the program; the others are `.steps` lines)
        \\after message Push 1, the body differs:
        \\--- development ---
        \\    <ul>
        \\      <li>"1"</li>
        \\      <li>"2"</li>
        \\      <li>"3"</li>
        \\      <li>"1"</li>
        \\    </ul>
        \\--- broken ---
        \\    <ul>
        \\      <li>"1"</li>
        \\      <li>"2"</li>
        \\      <li>"3"</li>
        \\    </ul>
        \\
    );
}

test "a missed title write is caught though the body is the same" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, document, inline_platform);
    // The title is written by the platform (`Hosted.title`), not the program.
    try breakAfterMount(&w, "b/_platform/Inline.mjs", ".title = ");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "broken", .types = "types.jsonl" }, 1,
        \\the program: 5 constructors sent
        \\development and broken differ: seed 1, step 5 of 15, message Retitle "ab"
        \\shrunk from 5 steps to 1:
        \\  message Retitle "ab"
        \\(a `message` line is a value sent to the program; the others are `.steps` lines)
        \\after message Retitle "ab", document.title differs:
        \\--- development ---
        \\ab
        \\--- broken ---
        \\start
        \\
    );
}

/// A program whose `Boom` throws in `update`.
const throwing =
    \\import Html exposing (Html)
    \\import Tea
    \\
    \\
    \\type Msg
    \\    = Inc
    \\    | Boom
    \\
    \\
    \\update : Msg, Int → Int
    \\update msg n =
    \\    case msg of
    \\        Inc →
    \\            n + 1
    \\
    \\        Boom →
    \\            Debug.todo "update threw"
    \\
    \\
    \\view : Int → Html Msg
    \\view n = <button onClick={Inc}>{n}</button>
    \\
    \\
    \\main : Tea.Program
    \\main =
    \\    Tea.sandbox { init = λ⊤ → 0, update = update, view = view }
    \\
;

test "a page that stopped hands nothing to the next: a message that throws in update replays" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    // Every page of one run shares Node's global object, where a `--fuzz`
    // build sets `__beniFuzz`. The first seed's page stops at `Boom`; its
    // replay, and build `b`'s page, must each send through their own
    // runtime, never through the stopped one that set it.
    try setUp(&w, throwing, inline_platform);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl" }, 0,
        \\the program: 2 constructors sent
        \\seed 1: both threw at step 6, message Boom, so 6 of 15 steps ran (2 view events, 2 messages, 2 host steps): Error: TODO: update threw
        \\seed 2: both threw at step 5, message Boom, so 5 of 15 steps ran (3 view events, 2 messages, 0 host steps): Error: TODO: update threw
        \\
    );
}

test "browser-tea: a page that stopped hands nothing to the next, though its guarded send is installed once" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    // `browser-tea`'s `--fuzz` markup installs `__beniFuzzSend` once, when
    // the page has none (`Rt.fuzzInstall`): the driver must clear it with
    // the page that set it. Its pages are fuzzed until `browser-tea`
    // retires (`plans/966-port.md`, F2), and this test with them.
    try setUp(&w, throwing, "--platform=browser-tea");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl" }, 0,
        \\the program: 2 constructors sent
        \\seed 1: both threw at step 6, message Boom, so 6 of 15 steps ran (2 view events, 2 messages, 2 host steps): Error: TODO: update threw
        \\seed 2: both threw at step 5, message Boom, so 5 of 15 steps ran (3 view events, 2 messages, 0 host steps): Error: TODO: update threw
        \\
    );
}

test "a page that does not replay itself is a fault of the fuzzer, reported with the steps and both plays" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, program, inline_platform);
    // Every page of one run shares happy-dom's classes, so a count kept on
    // `Node.prototype` tells a page how many loads came before it: the first play of
    // `a/` shows the title "1", its replay "2". The gates once saw such a
    // fault with only its seed, step and part (#2144); a replay of it
    // needs the actions and what each play showed.
    const arena = w.arena.allocator();
    const js = try w.read("a/Main.mjs");
    try w.write("a/Main.mjs", try std.mem.concat(arena, u8, &.{ js, "Node.prototype.beniLoads = (Node.prototype.beniLoads ?? 0) + 1;\ndocument.title = `load ${Node.prototype.beniLoads}`;\n" }));

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzzReport(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl" }, 2,
        \\the program: 8 constructors sent
        \\
    ,
        \\fuzz: development does not replay itself: seed 1, step 0 of 15 (the load)
        \\  (none: the pages differ once loaded)
        \\once loaded, document.title differs:
        \\--- development, first play ---
        \\load 1
        \\--- development, replay ---
        \\load 2
        \\
    );
}

test "messages as values with a dump that lists no program is a fault of the fuzzer, never a pass" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, program, inline_platform);
    // What the dump prints for a program it cannot find: nothing.
    try w.write("types.jsonl", "");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    // Without the fault the sequences would send no message and agree, a
    // second fuzz of view events reported as a value fuzz.
    try expectFuzzReport(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl" }, 2, "",
        \\fuzz: the message types dump (types.jsonl) lists no program, so no message could be sent
        \\
    );
}

test "a page that mounted another number of programs than the dump lists is a fault of the fuzzer" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, program, inline_platform);
    // A dump that lists the page's one program twice: a message for the
    // second would throw in `__beniFuzz.send` on both builds alike, and
    // pass as "both threw", unless `__beniFuzz.programs` is compared.
    // The fault's stderr, `… mounted 1 program, and the message types list
    // 2`, carries a stack: the code and the report's first lines are pinned.
    try w.write("types.jsonl", program_types ++ program_types);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, .{ .a = "a", .b = "b", .label_a = "development", .label_b = "again", .types = "types.jsonl" }, 2,
        \\program 0: 8 constructors sent
        \\program 1: 8 constructors sent
        \\
    );
}

/// A page whose markup has a class list, a style and a text, for the
/// oracle's normal form (browser-reference.md §7.3, amended 2026-12-11).
const forms =
    \\import Html exposing (Html)
    \\import Tea
    \\
    \\
    \\type Msg
    \\    = Inc
    \\
    \\
    \\update : Msg, Int → Int
    \\update msg n =
    \\    case msg of
    \\        Inc →
    \\            n + 1
    \\
    \\
    \\view : Int → Html Msg
    \\view n =
    \\    <main>
    \\        <p id="c" class="x y" style="color: red; margin: 0px">one</p>
    \\        <i id="e">{n}</i>
    \\        <button id="inc" onClick={Inc}>inc</button>
    \\    </main>
    \\
    \\
    \\main : Tea.Program
    \\main =
    \\    Tea.sandbox { init = λ⊤ → 0, update = update, view = view }
    \\
;

/// Write `b/Main.mjs` with every pair of `edits` (the text, its
/// replacement) made once: a build that writes the page another way.
fn editB(w: *World, edits: []const [2][]const u8) !void {
    const arena = w.arena.allocator();
    var js = try w.read("b/Main.mjs");
    for (edits) |e| {
        if (std.mem.count(u8, js, e[0]) != 1) {
            std.debug.print("b/Main.mjs holds `{s}` {d} times, not once: the emitted template this test edits moved\n", .{ e[0], std.mem.count(u8, js, e[0]) });
            return error.NoTemplateToEdit;
        }
        js = try std.mem.replaceOwned(u8, arena, js, e[0], e[1]);
    }
    try w.write("b/Main.mjs", js);
}

/// The oracle's spec between `a` and `b`, two builds of one program.
fn oracleOf(ignore: []const []const u8, script: ?[]const u8) browser.Fuzz {
    return .{ .a = "a", .b = "b", .label_a = "browser-inline", .label_b = "other", .types = "types.jsonl", .oracle = true, .ignore = ignore, .script = script };
}

test "oracle: two ways of writing one page agree in normal form" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, forms, inline_platform);
    // What a lowering may write otherwise (§7.3): the attributes in
    // another order, the class names in another order and one twice, the
    // style's declarations in another order and spaced, an empty class, a
    // text split by a comment and an empty text.
    try editB(&w, &.{
        .{ "<p id=c class=\\\"x y\\\" style=\\\"color: red; margin: 0px\\\">one", "<p style=\\\"margin:0px;color: red;\\\" class=\\\" y x  y\\\" id=c>o<!--hole-->ne" },
        .{ "<i id=e>", "<i class=\\\"\\\" id=e>" },
    });

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, oracleOf(&.{}, null), 0,
        \\the program: 1 constructor sent
        \\the script: 0 steps agree
        \\seed 1: 15 steps agree (6 view events, 5 messages, 4 host steps)
        \\seed 2: 15 steps agree (9 view events, 4 messages, 2 host steps)
        \\
    );
}

test "oracle: a class name the other build lacks still differs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, forms, inline_platform);
    try editB(&w, &.{.{ "class=\\\"x y\\\"", "class=\\\"y z\\\"" }});

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, oracleOf(&.{}, null), 1,
        \\the program: 1 constructor sent
        \\browser-inline and other differ: the script, step 0 of 0 (the load)
        \\  (none: the pages differ once loaded)
        \\once loaded, the body differs:
        \\--- browser-inline ---
        \\    <p class="x y" id="c" style="color: red; margin-bottom: 0px; margin-left: 0px; margin-right: 0px; margin-top: 0px">"one"</p>
        \\--- other ---
        \\    <p class="y z" id="c" style="color: red; margin-bottom: 0px; margin-left: 0px; margin-right: 0px; margin-top: 0px">"one"</p>
        \\
    );
}

test "oracle: a property's other value still differs" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, forms, inline_platform);
    try editB(&w, &.{.{ "margin: 0px", "margin: 1px" }});

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, oracleOf(&.{}, null), 1,
        \\the program: 1 constructor sent
        \\browser-inline and other differ: the script, step 0 of 0 (the load)
        \\  (none: the pages differ once loaded)
        \\once loaded, the body differs:
        \\--- browser-inline ---
        \\    <p class="x y" id="c" style="color: red; margin-bottom: 0px; margin-left: 0px; margin-right: 0px; margin-top: 0px">"one"</p>
        \\--- other ---
        \\    <p class="x y" id="c" style="color: red; margin-bottom: 1px; margin-left: 1px; margin-right: 1px; margin-top: 1px">"one"</p>
        \\
    );
}

test "oracle: the page's script is played on both builds before the seeds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, document, inline_platform);
    try breakAfterMount(&w, "b/Main.mjs", "setAttribute(\"class\"");
    // An action, a probe (not played) and an expectation (played as its
    // step; the errors are compared, and none is thrown here).
    try w.write("page.steps",
        \\listeners window
        \\throws click main>button:nth-of-type(2)
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzz(&w, oracleOf(&.{}, "page.steps"), 1,
        \\the program: 5 constructors sent
        \\browser-inline and other differ: the script, step 1 of 1, click main>button:nth-of-type(2)
        \\  click main>button:nth-of-type(2)
        \\after click main>button:nth-of-type(2), the body differs:
        \\--- browser-inline ---
        \\    <p class="on" id="mark">"mark"</p>
        \\--- other ---
        \\    <p class="off" id="mark">"mark"</p>
        \\
    );
}

test "oracle: a log pattern that takes out no line of either build is a fault" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try setUp(&w, forms, inline_platform);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE / VERIFY OUTPUT                 │
    // └─────────────────────────────────────────┘
    try expectFuzzReport(&w, oracleOf(&.{"^view drew"}, null), 2,
        \\the program: 1 constructor sent
        \\the script: 0 steps agree
        \\seed 1: 15 steps agree (6 view events, 5 messages, 4 host steps)
        \\seed 2: 15 steps agree (9 view events, 4 messages, 2 host steps)
        \\ignored /^view drew/: 0 lines of browser-inline, 0 lines of other
        \\
    ,
        \\fuzz: the pattern /^view drew/ took out no log line of either build, so nothing needs it: delete it
        \\
    );
}
