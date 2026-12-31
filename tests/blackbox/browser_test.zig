//! The `browser/` corpus kind's harness (`browser.zig`), through the corpus
//! walker itself: the walker binary (`BENI_CORPUS_TEST_EXE`, installed by
//! `build.zig`) is run against a corpus of the scenario's own, a `browser/`
//! directory in the world's project, and what it did is read from its exit
//! code, its report of the failure, the digests in its run-hash cache (the
//! world's `cache/`) and the counts `BENI_RUN_HASH_REPORT` makes it write.
//!
//! The walker runs in the repository root, as every run the build makes
//! does, so it finds the driver, the DOM and the `page` platform where the
//! corpus's own fixtures find them. `BENI_CORPUS_PART=browser` keeps it to
//! the one kind.
//!
//! A passing page is what `tests/corpus/browser/` shows; these are the ways
//! a page fails, each of which must fail the case and say why in terms of
//! the fixture, and the run hash's one input a `run/` build does not have.

const std = @import("std");
const testing = std.testing;
const world = @import("world.zig");
const World = world.World;
const browser = @import("browser.zig");
const Io = std.Io;

/// A button whose message `update` cannot handle: clicking it throws.
const button =
    \\import Page exposing (Node)
    \\
    \\
    \\type Msg
    \\    = Pressed
    \\
    \\
    \\update : Msg, Int → Int
    \\update msg count =
    \\    case msg of
    \\        Pressed →
    \\            Debug.todo "the button broke"
    \\
    \\
    \\view : Int → Node Msg
    \\view count =
    \\    Page.element "button" [ Page.attribute "id" "boom", Page.onClick Pressed ] [ Page.text (String.fromInt count) ]
    \\
    \\
    \\main : Page.Program
    \\main =
    \\    Page.sandbox { init = λ⊤ → 0, update = update, view = view }
    \\
;

/// What `button` shows once loaded.
const loaded =
    \\-- load
    \\<body>
    \\  <button id="boom">"0"</button>
    \\</body>
    \\
;

/// Run the corpus walker over `corpus/` in the world's project, from the
/// repository root, on the project's `cache/`, writing its counts into
/// `counts/`.
fn walker(w: *World) !world.Result {
    return walkerIn(w, .inherit);
}

/// `walker` from `root` instead of the repository root: where the walker
/// finds the driver, the DOM and the `page` platform.
fn walkerIn(w: *World, root: std.process.Child.Cwd) !world.Result {
    return walkerWith(w, root, false);
}

/// `walker` with `BENI_WRITE_EXPECTED=1`: the goldens are blessed.
fn walkerBless(w: *World) !world.Result {
    return walkerWith(w, .inherit, true);
}

fn walkerWith(w: *World, root: std.process.Child.Cwd, bless: bool) !world.Result {
    const arena = w.arena.allocator();
    const project = try w.projectPath();
    var env = std.process.Environ.Map.init(arena);
    // The walker finds Node on `PATH`, as the build's own runs of it do.
    try env.put("PATH", try testing.environ.getAlloc(arena, "PATH"));
    try env.put("BENI_EXE", w.exe);
    // The compiler that builds side b of a `browser/inline/` page's run
    // against `browser-reference` (`browser-reference.md` §7.1).
    try env.put("BENI_REFERENCE_EXE", try testing.environ.getAlloc(arena, "BENI_REFERENCE_EXE"));
    try env.put("BENI_CORPUS_ROOT", try std.fmt.allocPrint(arena, "{s}/corpus", .{project}));
    try env.put("BENI_CORPUS_PART", "browser");
    try env.put("BENI_PORT_PLAN", try std.fmt.allocPrint(arena, "{s}/plans/966-port.md", .{project}));
    try env.put("BENI_RUN_HASH_DIR", try std.fmt.allocPrint(arena, "{s}/cache", .{project}));
    try env.put("BENI_RUN_HASH_REPORT", try std.fmt.allocPrint(arena, "{s}/counts", .{project}));
    if (bless) try env.put("BENI_WRITE_EXPECTED", "1");
    const argv = try arena.dupe([]const u8, &.{try testing.environ.getAlloc(arena, "BENI_CORPUS_TEST_EXE")});
    return world.spawnAndCaptureIn(arena, w.io, argv, root, world.default_timeout_ms, &env);
}

fn expectExit(want: u8, r: world.Result) !void {
    if (r.exit_code != want) std.debug.print("--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ r.stdout, r.stderr });
    try testing.expectEqual(want, r.exit_code);
}

/// Assert that the walker's report holds `text`.
fn expectReported(r: world.Result, text: []const u8) !void {
    if (std.mem.indexOf(u8, r.stderr, text) == null) {
        std.debug.print("the walker's report lacks:\n{s}\n--- stderr ---\n{s}\n", .{ text, r.stderr });
        return error.NotReported;
    }
}

fn expectCounts(w: *World, skipped: u32, stale: u32) !void {
    const want = try std.fmt.allocPrint(w.arena.allocator(), "skipped {d}\nstale {d}\n", .{ skipped, stale });
    try testing.expectEqualStrings(want, try w.read("counts/browser.txt"));
}

/// The cache's entries, sorted: each an empty file named by a SHA-256 in
/// lower-case hex.
fn digests(w: *World) ![]const []const u8 {
    const files = try w.listFiles("cache");
    for (files) |name| {
        try testing.expectEqual(64, name.len);
        for (name) |ch| try testing.expect(std.ascii.isDigit(ch) or (ch >= 'a' and ch <= 'f'));
        try testing.expectEqualStrings("", try w.read(try std.fmt.allocPrint(w.arena.allocator(), "cache/{s}", .{name})));
    }
    return files;
}

test "a page that no longer shows its golden fails the case with both transcripts" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/Button.beni", button);
    const stale_golden =
        \\-- load
        \\<body>
        \\  <button id="boom">"1"</button>
        \\</body>
        \\
    ;
    try w.write("corpus/browser/Button.expected", stale_golden);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, r);
    try expectReported(r, "Button.beni: output differs from ");
    try expectReported(r, "/corpus/browser/Button.expected; set BENI_WRITE_EXPECTED=1 to bless\n--- expected ---\n" ++ stale_golden ++ "\n--- actual ---\n" ++ loaded);
    try expectReported(r, "/corpus/browser/Button.beni: GoldenMismatch\n");
    // The development build's page ran for want of a verified digest,
    // failed, and ended the case.
    try expectCounts(&w, 0, 1);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(stale_golden, try w.read("corpus/browser/Button.expected"));
    // A failed page writes no digest.
    try testing.expectEqual(0, (try digests(&w)).len);
}

test "an exception the page throws fails the case with its message and the step that threw it" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/Button.beni", button);
    try w.write("corpus/browser/Button.steps", "click #boom\n");
    try w.write("corpus/browser/Button.expected", loaded);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, r);
    // The step, the exception and where it was thrown, then the page as it
    // was before the step.
    try expectReported(r,
        \\Button.beni [dev]: the page failed in happy-dom-20.14.5
        \\click #boom: the page threw an uncaught exception:
        \\Error: TODO: the button broke
        \\at Debug$todo (file:///
    );
    try expectReported(r, "/out/_core/Debug.mjs:");
    try expectReported(r, "--- the page until then ---\n" ++ loaded ++ "-- click #boom\n");
    try expectReported(r, "/corpus/browser/Button.beni: PageFailed\n");

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualStrings(loaded, try w.read("corpus/browser/Button.expected"));
}

test "a step whose selector matches nothing fails the case with the step's line" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/Button.beni", button);
    try w.write("corpus/browser/Button.steps", "# The button is #boom.\nclick #bang\n");
    try w.write("corpus/browser/Button.expected", loaded);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, r);
    try expectReported(r,
        \\Button.beni [dev]: the page failed in happy-dom-20.14.5
        \\Button.steps:2: click #bang: no element matches `#bang`
        \\--- the page until then ---
        \\
    ++ loaded ++ "-- click #bang\n");
    try expectReported(r, "/corpus/browser/Button.beni: PageFailed\n");
}

// A `browser-tea` page whose one socket offers the protocol `v1`
// (`boundary.md` §9.11 (b)).
const offering =
    \\import Cmd exposing (Cmd)
    \\import Html exposing (Html)
    \\import Tea
    \\import WebSocket
    \\
    \\
    \\type Msg
    \\    = Socket WebSocket.Event
    \\
    \\
    \\update : Msg, Int → Int × Cmd Msg
    \\update _ n = ( n + 1, Cmd.none )
    \\
    \\
    \\view : Int → Html Msg
    \\view n = <p>{String.fromInt n}</p>
    \\
    \\
    \\main : Tea.Program
    \\main =
    \\    Tea.element
    \\        { init = λ⊤ → ( 0, Cmd.none )
    \\        , update = update
    \\        , view = view
    \\        , subscriptions = λ_ → WebSocket.listen "/chat" [ "v1" ] Socket
    \\        }
    \\
;

test "a socket opened with a protocol the page did not offer fails the case" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A host fails the handshake when the server picks a protocol the page
    // did not offer (RFC 6455 §4.1), so no golden may show that page.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/tea/Offer.beni", offering);
    try w.write("corpus/browser/tea/Offer.steps", "socket 1 open \"v9\"\n");
    try w.write("corpus/browser/tea/Offer.expected", "");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, r);
    try expectReported(r, "Offer.steps:1: socket 1 open \"v9\": socket 1 offered [\"v1\"], not \"v9\": a host fails that handshake\n");
    try expectReported(r, "/corpus/browser/tea/Offer.beni: PageFailed\n");
}

test "a socket opened with no protocol when the page offered some fails the case" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A host fails the handshake when the page offered protocols and the
    // server picked none (the Fetch standard's "establish a WebSocket
    // connection").
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/tea/Offer.beni", offering);
    try w.write("corpus/browser/tea/Offer.steps", "socket 1 open\n");
    try w.write("corpus/browser/tea/Offer.expected", "");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, r);
    try expectReported(r, "Offer.steps:1: socket 1 open: socket 1 offered [\"v1\"]: `open` names the one the server picked, since a host fails a handshake that picks none\n");
    try expectReported(r, "/corpus/browser/tea/Offer.beni: PageFailed\n");
}

/// `tests/corpus/browser/tea/Hello`, a static `browser-tea` page, copied
/// into the world as the page `corpus/browser/tea/Hello`.
fn writeHello(w: *World) !void {
    for ([_][]const u8{ "beni", "steps", "expected" }) |ext| {
        const name = try std.fmt.allocPrint(w.arena.allocator(), "tests/corpus/browser/tea/Hello.{s}", .{ext});
        const text = try Io.Dir.cwd().readFileAlloc(w.io, name, w.arena.allocator(), .limited(world.max_stream_bytes));
        try w.write(try std.fmt.allocPrint(w.arena.allocator(), "corpus/browser/tea/Hello.{s}", .{ext}), text);
    }
}

test "every browser/tea page is a value-fuzz case, unless no-value-fuzz.txt names it with its reason" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The owner, 2026-10-28 (#881): a page is fuzzed with messages as
    // values unless someone wrote down why it cannot be. The page case
    // writes three digests (its two pages and its fuzz of view events);
    // the value-fuzz case writes a fourth.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHello(&w);
    try w.write("corpus/browser/tea/no-value-fuzz.txt", "# pages with no value fuzz\nHello: a static page, nothing to send it\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const excluded = try walker(&w);
    try expectExit(0, excluded);
    const three = try digests(&w);
    try w.tmp.dir.deleteFile(w.io, "corpus/browser/tea/no-value-fuzz.txt");
    const fuzzed = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, fuzzed);
    try testing.expectEqual(3, three.len);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // The page case's three were verified; the value fuzz ran and recorded.
    try expectCounts(&w, 3, 1);
    try testing.expectEqual(4, (try digests(&w)).len);
}

test "a no-value-fuzz.txt line that names no page, or gives no reason, fails the walk" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Fail closed: a stale line would excuse a page that comes back under
    // that name, and a line with no reason is an opt-out nobody argued.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHello(&w);
    try w.write("corpus/browser/tea/no-value-fuzz.txt", "Hello: a static page\nGone: it left\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const stale = try walker(&w);
    try w.write("corpus/browser/tea/no-value-fuzz.txt", "Hello\n");
    const bare = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, stale);
    try expectReported(stale, "corpus/browser/tea/no-value-fuzz.txt:2: `Gone` names no page of browser/tea: delete the line");
    try expectExit(1, bare);
    try expectReported(bare, "corpus/browser/tea/no-value-fuzz.txt:1: `Hello`: a line is `<page>: <reason>`, and the reason says why the page cannot be fuzzed");

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // Both walks stopped before any page ran.
    try testing.expect(!w.exists("cache"));
}

test "a browser/inline page is fuzzed three times, its page fuzz, its value fuzz and its run against browser-reference, unless no-fuzz.txt names it, and a stale line fails the walk" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `browser-inline.md` §8.3, amended 2026-12-10: a `browser/inline/`
    // page is fuzzed as a `browser/tea/` one is. Named in `no-fuzz.txt` it
    // is neither fuzzed in its page case nor a value-fuzz case: each fuzz
    // that runs leaves a digest of its own, so the page fuzzed leaves three
    // more than the page named — the third its run against
    // `browser-reference` (`browser-reference.md` §8), a spec of its own in
    // the value-fuzz case.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    for ([_][]const u8{ "beni", "steps", "expected" }) |ext| {
        const name = try std.fmt.allocPrint(w.arena.allocator(), "tests/corpus/browser/inline/Hello.{s}", .{ext});
        const text = try Io.Dir.cwd().readFileAlloc(w.io, name, w.arena.allocator(), .limited(world.max_stream_bytes));
        try w.write(try std.fmt.allocPrint(w.arena.allocator(), "corpus/browser/inline/Hello.{s}", .{ext}), text);
    }
    try w.write("corpus/browser/inline/no-fuzz.txt", "# pages not fuzzed\nHello: a static page\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const excluded = try walker(&w);
    const unfuzzed = (try digests(&w)).len;
    try w.write("corpus/browser/inline/no-fuzz.txt", "Hello: a static page\nGone: it left\n");
    const stale = try walker(&w);
    try w.tmp.dir.deleteFile(w.io, "corpus/browser/inline/no-fuzz.txt");
    const fuzzed = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, excluded);
    try expectExit(1, stale);
    try expectReported(stale, "corpus/browser/inline/no-fuzz.txt:2: `Gone` names no page of browser/inline: delete the line");
    try expectExit(0, fuzzed);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(unfuzzed + 3, (try digests(&w)).len);
}

test "a page with no value-fuzz case is played on browser-reference in a case of its own, and no-oracle.txt fails on a stale line and an unanchored pattern" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `browser-reference.md` §7.5, §8 (amended 2026-12-11). A page that
    // `no-value-fuzz.txt` names has its page fuzz and a run against the
    // reference with no message as a value: two digests more than the page
    // that `no-fuzz.txt` names. A stale line and an unanchored pattern are
    // refused while the walk collects its cases.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    for ([_][]const u8{ "beni", "steps", "expected" }) |ext| {
        const name = try std.fmt.allocPrint(w.arena.allocator(), "tests/corpus/browser/inline/Hello.{s}", .{ext});
        const text = try Io.Dir.cwd().readFileAlloc(w.io, name, w.arena.allocator(), .limited(world.max_stream_bytes));
        try w.write(try std.fmt.allocPrint(w.arena.allocator(), "corpus/browser/inline/Hello.{s}", .{ext}), text);
    }

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    try w.write("corpus/browser/inline/no-fuzz.txt", "Hello: a static page\n");
    const excluded = try walker(&w);
    const unfuzzed = (try digests(&w)).len;
    try w.tmp.dir.deleteFile(w.io, "corpus/browser/inline/no-fuzz.txt");
    try w.write("corpus/browser/inline/no-value-fuzz.txt", "Hello: no message type\n");
    const alone = try walker(&w);
    const played = (try digests(&w)).len;
    try w.write("corpus/browser/inline/no-oracle.txt", "Gone: it left\n");
    const stale = try walker(&w);
    try w.write("corpus/browser/inline/no-oracle.txt", "Hello (log view: ): a view line\n");
    const unanchored = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, excluded);
    try expectExit(0, alone);
    try expectExit(1, stale);
    try expectReported(stale, "corpus/browser/inline/no-oracle.txt:1: `Gone` names no page of browser/inline that the run against browser-reference would play: delete the line");
    try expectExit(1, unanchored);
    try expectReported(unanchored, "corpus/browser/inline/no-oracle.txt:1: `Hello (log view: ): a view line`: a line is");

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqual(unfuzzed + 2, played);
}

/// The part of `plans/966-port.md` the port ledger reads: the first column of
/// its slice tables.
const port_plan =
    \\| Slice | Gap |
    \\|---|---|
    \\| A1 | markup values |
    \\| **C1** | move groups A and B |
    \\| **B1, B2, B3** | the examples |
    \\| **A1–A8** | the gaps |
    \\| **D1** | the fuzz |
    \\
    \\## 1. What is decided
    \\
;

test "the port ledger fails the walk on every line and every item that breaks its rules" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // `Hello` is built for `browser-tea`, so it needs a line. The other
    // keys name files that exist, so each bad line fails for its own reason.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try writeHello(&w);
    try w.write("plans/966-port.md", port_plan);
    try w.write("docs/design/browser-inline.md", "# browser-inline\n");
    for ([_][]const u8{ "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten" }) |name| {
        try w.write(try std.fmt.allocPrint(w.arena.allocator(), "corpus/emit/inline/{s}.beni", .{name}), "");
    }
    // A page's target is a transcript: this one has no golden.
    try w.write("corpus/browser/inline/Hello.beni", "");
    try w.write("corpus/emit/Plain.beni", "");
    try w.write("corpus/browser/tea/inline/Probe.beni", "");
    try w.write("corpus/browser/ported.txt",
        \\# every way a line is wrong
        \\corpus/emit/inline/One | passes | blocked Z9
        \\corpus/emit/inline/Two | passes | blocked C1
        \\corpus/emit/inline/Two | passes | blocked C1
        \\corpus/emit/inline/Three | passes | moved corpus/emit/inline/Gone
        \\corpus/emit/inline/Four | passes | moved
        \\corpus/emit/inline/Five | passes | moved corpus/browser/tea/Hello
        \\corpus/emit/inline/Six | passes | retired because
        \\corpus/emit/inline/Seven |  | blocked C1
        \\corpus/emit/inline/Seven | passes | done C1
        \\corpus/browser/Gone | passes | blocked C1
        \\corpus/emit/inline/One | passes | blocked
        \\corpus/emit/inline/Eight | passes | moved corpus/emit/inline/../Plain
        \\corpus/emit/inline/Nine | passes | moved corpus/emit/Plain
        \\corpus/emit/inline/Ten | passes | blocked D1
        \\corpus/emit/inline/Eleven | passes | retired nothing.md §1
        \\corpus/browser/tea/Hello | passes | moved corpus/browser/inline/Hello
        \\corpus/browser/Twelve | passes | moved corpus/browser/tea/inline/Probe
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const broken = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, broken);
    try expectReported(broken, "corpus/browser/ported.txt:2: `corpus/emit/inline/One`: `Z9` is not a slice of plans/966-port.md");
    try expectReported(broken, "corpus/browser/ported.txt:4: `corpus/emit/inline/Two` is already on line 3");
    try expectReported(broken, "corpus/browser/ported.txt:5: `corpus/emit/inline/Three`: the `moved` target `corpus/emit/inline/Gone` is not a fixture");
    try expectReported(broken, "corpus/browser/ported.txt:6: `corpus/emit/inline/Four`: `moved` names nothing");
    try expectReported(broken, "corpus/browser/ported.txt:7: `corpus/emit/inline/Five`: the `moved` target `corpus/browser/tea/Hello` is not in the item's own kind of fixture");
    try expectReported(broken, "corpus/browser/ported.txt:8: `corpus/emit/inline/Six`: `because` is not `<document> §<section>`");
    try expectReported(broken, "corpus/browser/ported.txt:9: `corpus/emit/inline/Seven`: a line is `<key> | <state> | <status> <reference>`");
    try expectReported(broken, "corpus/browser/ported.txt:10: `corpus/emit/inline/Seven`: the status is `moved`, `blocked` or `retired`, not `done`");
    try expectReported(broken, "corpus/browser/ported.txt:11: `corpus/browser/Gone` names nothing");
    try expectReported(broken, "corpus/browser/ported.txt:12: `corpus/emit/inline/One` is already on line 2");
    try expectReported(broken, "corpus/browser/ported.txt:13: `corpus/emit/inline/Eight`: the `moved` target `corpus/emit/inline/../Plain` has a `..` in it");
    try expectReported(broken, "corpus/browser/ported.txt:14: `corpus/emit/inline/Nine`: the `moved` target `corpus/emit/Plain` is not under an `inline` directory");
    try expectReported(broken, "corpus/browser/ported.txt:15: `corpus/emit/inline/Ten`: slice `D1` moves no fixture");
    try expectReported(broken, "corpus/browser/ported.txt:16: `corpus/emit/inline/Eleven`: `nothing.md §1` is not `<document> §<section>`");
    try expectReported(broken, "corpus/browser/ported.txt:17: `corpus/browser/tea/Hello`: the `moved` target `corpus/browser/inline/Hello` has no `.expected` golden");
    try expectReported(broken, "corpus/browser/ported.txt:18: `corpus/browser/Twelve`: the `moved` target `corpus/browser/tea/inline/Probe` is under a directory of an old platform");

    // A ledger that is right: a slice that moves fixtures, a section of a
    // document that exists, a target that is an inline fixture of its own
    // kind, and a line kept for an item that is gone and went somewhere. Then
    // the page runs. Without Hello's line the walk fails again.
    try w.tmp.dir.deleteFile(w.io, "corpus/browser/inline/Hello.beni");
    try w.write("corpus/browser/ported.txt",
        \\corpus/browser/tea/Hello | passes | blocked C1
        \\corpus/emit/inline/One | passes | blocked B2
        \\corpus/emit/inline/Two | passes | blocked A5
        \\corpus/emit/inline/Three | passes | retired 966-port.md §1
        \\corpus/emit/inline/Four | passes | retired browser-inline.md §1
        \\corpus/emit/inline/Five | passes | moved corpus/emit/inline/Six
        \\corpus/emit/Gone | passes | moved corpus/emit/inline/Six
        \\corpus/emit/inline/Seven | passes | moved corpus/emit/inline/Seven
        \\
    );
    const kept = try walker(&w);
    try expectExit(0, kept);
    try w.write("corpus/browser/ported.txt", "corpus/emit/inline/One | passes | blocked B2\n");
    const missing = try walker(&w);
    try expectExit(1, missing);
    try expectReported(missing, "corpus/browser/ported.txt: `corpus/browser/tea/Hello` has no line");
    // Moved where it is holds only for an item that names no old platform.
    try w.write("corpus/browser/ported.txt", "corpus/browser/tea/Hello | passes | moved corpus/browser/tea/Hello\n");
    const itself = try walker(&w);
    try expectExit(1, itself);
    try expectReported(itself, "corpus/browser/ported.txt:1: `corpus/browser/tea/Hello` is `moved` to itself, but it still names `browser` or `browser-tea`");
    // And only for an item that is there.
    try w.write("corpus/browser/ported.txt", "corpus/browser/tea/Hello | passes | blocked C1\ncorpus/emit/inline/Gone | passes | moved corpus/emit/inline/Gone\n");
    const vanished = try walker(&w);
    try expectExit(1, vanished);
    try expectReported(vanished, "corpus/browser/ported.txt:2: `corpus/emit/inline/Gone` is `moved` to itself, but it names nothing");

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // Only the walk whose ledger held up ran the page: its three digests
    // and its value fuzz's.
    try testing.expectEqual(4, (try digests(&w)).len);
}

test "a malformed step fails the case before the page loads" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/Button.beni", button);
    // `input` takes a JSON string, and this one is bare.
    try w.write("corpus/browser/Button.steps", "input #boom Ada\n");
    try w.write("corpus/browser/Button.expected", loaded);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(1, r);
    // Nothing was shown: the script was refused before the load.
    try expectReported(r,
        \\Button.beni [dev]: the driver refused to run the page
        \\driver: Button.steps:1: `input` takes a selector and a JSON string
        \\usage: node driver.mjs
    );
    try expectReported(r, "/corpus/browser/Button.beni: PageFailed\n");
}

/// Verify `Button`'s two pages, with `steps` as its script, on an empty
/// cache, and return the two digests they left.
fn verifyButton(w: *World, steps: []const u8) ![]const []const u8 {
    try w.write("corpus/browser/Button.beni", button);
    try w.write("corpus/browser/Button.steps", steps);
    try w.write("corpus/browser/Button.expected", loaded);
    try expectExit(0, try walker(w));
    // Both pages ran for want of a verified digest.
    try expectCounts(w, 0, 2);
    const found = try digests(w);
    // One digest per build.
    try testing.expectEqual(2, found.len);
    return found;
}

test "a browser page whose run hash is verified is not loaded again" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const verified = try verifyButton(&w, "# Nothing is clicked.\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, r);
    // Both builds skipped, neither page loaded.
    try expectCounts(&w, 2, 0);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // A skipped page writes nothing.
    try testing.expectEqualDeep(verified, try digests(&w));
}

test "a page verified in one checkout is not loaded again in a checkout at another path" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The same corpus, verified from the repository root, then checked
    // from a second checkout: another directory holding the same driver,
    // fuzzer, DOM and `page` platform. The platform is copied, not linked,
    // so its absolute path is the second checkout's. Nothing the page runs
    // differs, so neither may its output tree nor its digest.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const verified = try verifyButton(&w, "# Nothing is clicked.\n");
    var checkout = try World.init(testing.allocator, testing.io);
    defer checkout.deinit();
    const arena = w.arena.allocator();
    for ([_][]const u8{ browser.driver_path, browser.fuzz_path, browser.dom_path, browser.parser_path }) |path| {
        try checkout.symlink(try Io.Dir.cwd().realPathFileAlloc(testing.io, path, arena), path);
    }
    var platform = try Io.Dir.cwd().openDir(testing.io, browser.platform_path, .{ .iterate = true });
    defer platform.close(testing.io);
    var files = platform.iterate();
    while (try files.next(testing.io)) |entry| {
        const from = try std.fs.path.join(arena, &.{ browser.platform_path, entry.name });
        try checkout.write(from, try Io.Dir.cwd().readFileAlloc(testing.io, from, arena, .limited(world.max_stream_bytes)));
    }

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walkerIn(&w, .{ .dir = checkout.tmp.dir });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, r);
    // Both builds skipped: the second checkout built the same bytes.
    try expectCounts(&w, 2, 0);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expectEqualDeep(verified, try digests(&w));
}

test "a page that does not show its golden writes no digest" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/Button.beni", button);
    try w.write("corpus/browser/Button.steps", "# Nothing is clicked.\n");
    try w.write("corpus/browser/Button.expected", "-- load\n<body>\n  <p>not what the page shows</p>\n</body>\n");
    try expectExit(1, try walker(&w));
    // No digest: the cache is empty or was never made.
    const found: []const []const u8 = if (w.exists("cache")) try digests(&w) else &.{};
    try testing.expectEqual(0, found.len);
}

test "a blessing run records the release page's digest against the golden it showed" {
    // The page twin of run_hash_test's "a blessed build looks nothing up
    // and writes no digest; the pass compared with its golden is
    // recorded". The golden is wrong. A blessing run writes the development
    // page's transcript over it, and the release page is compared with the
    // golden the development page just wrote; so its digest must cover
    // that golden, not the wrong one the walker read before the pages ran.
    // Then an ordinary walk, with the same builds and the same golden, must
    // skip the release page and leave two digests. A digest of the wrong
    // golden would be a verdict no page gave: with that golden restored,
    // the release page would skip Node and pass.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("corpus/browser/Button.beni", button);
    try w.write("corpus/browser/Button.steps", "# Nothing is clicked.\n");
    try w.write("corpus/browser/Button.expected", "-- load\n<body>\n  <p>not what the page shows</p>\n</body>\n");
    try expectExit(0, try walkerBless(&w));
    try testing.expectEqualStrings(loaded, try w.read("corpus/browser/Button.expected"));
    // Only the release page was looked up, and it ran.
    try expectCounts(&w, 0, 1);
    try testing.expectEqual(1, (try digests(&w)).len);

    const r = try walker(&w);

    try expectExit(0, r);
    // The development page runs; the release page was verified already.
    try expectCounts(&w, 1, 1);
    try testing.expectEqual(2, (try digests(&w)).len);
}

test "a changed step script loads a verified page again though its golden still matches" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const verified = try verifyButton(&w, "# Nothing is clicked.\n");
    // The same page, from another script: only the script changed.
    try w.write("corpus/browser/Button.steps", "# Still nothing is clicked.\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try walker(&w);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, r);
    try expectCounts(&w, 0, 2);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    // Two new digests beside the two the first script left.
    const now = try digests(&w);
    try testing.expectEqual(4, now.len);
    for (verified) |d| {
        var found = false;
        for (now) |n| found = found or std.mem.eql(u8, n, d);
        try testing.expect(found);
    }
}

test "a library build's page delivers the events its markup delegates, with no program start" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // A `--library` build writes no entry file, so nothing calls the
    // runtime's `start` with the events to listen for: each kind registers
    // the names it delegates when it mounts (backend.md §15.3). The page's
    // own entry mounts the exported program, with the `run` the platform's
    // runtime module supplies (backend.md §15.1, *The runtime module*).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\
        \\
        \\view : Int → Html Int
        \\view count =
        \\    <button id="inc" onClick={count + 1}>{count}</button>
        \\
        \\
        \\main : Browser.Program
        \\main =
        \\    Browser.program { init = λ⊤ → 0, update = λn _ → n, view = view }
        \\
    );
    try w.write("page.steps", "click #inc\nclick #inc\n");

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const built = try w.run(&.{ "build", "--platform=browser", "--library", "--out=out", "Main.beni" });
    try expectExit(0, built);
    try w.write("out/page.mjs",
        \\import { Rt$run as run } from "./_platform/Rt.mjs";
        \\import { Main$main } from "./Main.mjs";
        \\
        \\run(Main$main);
        \\
    );
    const h = try browser.harness(testing.io);
    const shown = try browser.drive(&w, h, null, "out/page.mjs", "page.steps", world.default_timeout_ms);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, shown);
    try testing.expectEqualStrings(
        \\-- load
        \\<body>
        \\  <button id="inc">"0"</button>
        \\</body>
        \\-- click #inc
        \\<body>
        \\  <button id="inc">"1"</button>
        \\</body>
        \\-- click #inc
        \\<body>
        \\  <button id="inc">"2"</button>
        \\</body>
        \\
    , shown.stdout);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY SIDE EFFECTS                     │
    // └─────────────────────────────────────────┘
    try testing.expect(!w.exists("out/_main.mjs"));
}

test "the driver waits for a finite data fetch and its body outside the scheduler queue" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // The host completes fetch on turn two and its body on turn
    // four, through MessagePorts instead of the tracked Immediate queue.
    // There is no elapsed-time threshold and no fixed sleep.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    for ([_][2][]const u8{
        .{ "tests/browser/driver.mjs", "tests/browser/driver.mjs" },
        .{ "tests/browser/compile-cache.mjs", "tests/browser/compile-cache.mjs" },
        .{ "tests/browser/happy-dom.mjs", "dom.mjs" },
    }) |file| {
        const bytes = try Io.Dir.cwd().readFileAlloc(testing.io, file[0], arena, .limited(world.max_stream_bytes));
        try w.write(try std.fmt.allocPrint(arena, "run/{s}", .{file[1]}), bytes);
    }
    try w.write("run/host.mjs",
        \\import { GlobalWindow as HostWindow } from "./dom.mjs";
        \\import { MessageChannel } from "node:worker_threads";
        \\
        \\export class GlobalWindow extends HostWindow {
        \\  constructor(options) {
        \\    super(options);
        \\    let turn = 0;
        \\    let fetched;
        \\    let consumed;
        \\    const response = new this.Response("hello");
        \\    response.text = () => new Promise((done) => { consumed = done; });
        \\    this.fetch = () => new Promise((done) => { fetched = done; });
        \\    // Deliver native host work outside Node's Immediate queue. Each turn
        \\    // is a real MessagePort task; no timer or fixed sleep controls it.
        \\    this.setImmediate = (done) => {
        \\      const channel = new MessageChannel();
        \\      channel.port1.once("message", () => {
        \\        channel.port1.close();
        \\        channel.port2.close();
        \\        turn += 1;
        \\        if (turn === 2) fetched(response);
        \\        if (turn === 4) consumed("hello");
        \\        done();
        \\      });
        \\      channel.port2.postMessage(null);
        \\    };
        \\  }
        \\}
        \\
    );
    try w.write("run/out/_main.mjs",
        \\document.body.innerHTML = "<output>loading</output>";
        \\fetch("data:text/plain,hello").then((response) => response.text()).then((text) => {
        \\  document.querySelector("output").textContent = text;
        \\});
        \\
    );
    try w.write("run/check.mjs",
        \\import { resolve } from "node:path";
        \\import { fileURLToPath, pathToFileURL } from "node:url";
        \\process.chdir(fileURLToPath(new URL(".", import.meta.url)));
        \\process.argv = [process.argv[0], resolve("tests/browser/driver.mjs"), "--dom=" + resolve("host.mjs"), resolve("out/_main.mjs")];
        \\await import(pathToFileURL(resolve("tests/browser/driver.mjs")).href);
        \\
    );

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE AND VERIFY OUTPUT                │
    // └─────────────────────────────────────────┘
    // The first snapshot includes both completed
    // native promises, rather than the initial loading placeholder.
    try w.expectProgram("run/check.mjs", .{ .stdout =
        \\-- load
        \\<body>
        \\  <output>"hello"</output>
        \\</body>
        \\
    });
}

/// Fills `cache/v1` with `argv[3]` entries, `argv[4]` seconds old, prunes it
/// as the driver does, and prints how many entries are left.
const prune_script =
    \\import { mkdirSync, readdirSync, utimesSync, writeFileSync } from "node:fs";
    \\import { pathToFileURL } from "node:url";
    \\const { pruneCompileCache } = await import(pathToFileURL(process.argv[2]).href);
    \\const count = Number(process.argv[3]);
    \\const when = new Date(Date.now() - Number(process.argv[4]) * 1000);
    \\mkdirSync("cache/v1", { recursive: true });
    \\for (let i = 0; i < count; i++) {
    \\  const path = `cache/v1/${i.toString(16).padStart(8, "0")}`;
    \\  writeFileSync(path, "");
    \\  utimesSync(path, when, when);
    \\}
    \\pruneCompileCache("cache");
    \\console.log(readdirSync("cache/v1").length);
    \\
;

/// How many of `count` entries `age` seconds old a prune leaves.
fn entriesLeft(w: *World, count: u32, age: u32) !u32 {
    const arena = w.arena.allocator();
    try w.write("prune.mjs", prune_script);
    const module = try Io.Dir.cwd().realPathFileAlloc(testing.io, "tests/browser/compile-cache.mjs", arena);
    const r = try w.runNode(&.{
        "prune.mjs",
        module,
        try std.fmt.allocPrint(arena, "{d}", .{count}),
        try std.fmt.allocPrint(arena, "{d}", .{age}),
    });
    try expectExit(0, r);
    return std.fmt.parseInt(u32, std.mem.trim(u8, r.stdout, "\n"), 10);
}

test "the driver's cache pruning is bounded however many entries a fuzz sweep left" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // Just over the 1 024-entry cap plus the 128-entry examination budget:
    // an unbounded prune to the cap would remove at least 129 entries.
    // This reaches the same branch without creating thousands of files.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const count = 1024 + 128 + 1;
    const left = try entriesLeft(&w, count, 2 * 3600);

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Some old entries went, but only the few a run looks at.
    try testing.expect(left < count);
    try testing.expect(left >= count - 128);
}

test "the driver's cache pruning leaves a cache of 1 024 entries or fewer alone" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try testing.expectEqual(@as(u32, 1024), try entriesLeft(&w, 1024, 2 * 3600));
}

/// Many fuzzer processes at once on one root of page copies (`page-copies.mjs`).
const pages_race_script =
    \\// Starts argv[4] processes, which in each of argv[5] rounds all take two
    \\// pages of one build at once, from fresh page copies (a fresh fuzzer each)
    \\// on one root, then read every file of both a moment later. The clock
    \\// moves on by an age a round, give or take a tenth, so every round's
    \\// first pages prune the rounds before it. Prints the faults.
    \\import { fork } from "node:child_process";
    \\import { mkdirSync, readFileSync, writeFileSync } from "node:fs";
    \\import { resolve } from "node:path";
    \\import { pathToFileURL } from "node:url";
    \\const [module, role] = process.argv.slice(2);
    \\const age = 1000;
    \\if (role === "child") {
    \\  const { pageCopies } = await import(pathToFileURL(module).href);
    \\  process.on("message", async ({ now }) => {
    \\    const pagePath = pageCopies(resolve("pages"), { age, clock: () => now });
    \\    let fault = null;
    \\    try {
    \\      await new Promise((done) => setTimeout(done, Math.random() * 4));
    \\      const pages = [pagePath("build/main.mjs"), pagePath("build/main.mjs")];
    \\      await new Promise((done) => setTimeout(done, 10));
    \\      for (const page of pages) {
    \\        readFileSync(page, "utf8");
    \\        readFileSync(page.replace(/main\.mjs$/, "lib/part.mjs"), "utf8");
    \\      }
    \\    } catch (error) {
    \\      fault = String(error);
    \\    }
    \\    process.send(fault);
    \\  });
    \\} else {
    \\  mkdirSync("build/lib", { recursive: true });
    \\  writeFileSync("build/main.mjs", "import './lib/part.mjs';\n");
    \\  writeFileSync("build/lib/part.mjs", "export const part = 1;\n");
    \\  for (let i = 0; i < 64; i++) writeFileSync(`build/lib/f${i}.mjs`, "x".repeat(2048));
    \\  const children = Array.from({ length: Number(process.argv[4]) }, () => fork(process.argv[1], [module, "child"]));
    \\  const base = Math.ceil((Date.now() + 1000 * age) / age) * age;
    \\  const faults = [];
    \\  for (let round = 0; round < Number(process.argv[5]); round++) {
    \\    const answers = children.map((child) => new Promise((done) => child.once("message", done)));
    \\    for (const child of children) child.send({ now: base + round * age + Math.floor((Math.random() - 0.5) * age / 5) });
    \\    for (const fault of await Promise.all(answers)) if (fault !== null) faults.push(fault);
    \\  }
    \\  for (const child of children) child.disconnect();
    \\  console.log(`${faults.length} faults`);
    \\  if (faults.length > 0) console.log(faults[0]);
    \\}
;

test "the page fuzzer's copies stay readable while many processes copy and prune one root" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    // #2167, #2189: a fuzzer pruned a copy another process was making or
    // had just handed to its page (ENOTEMPTY, or a page whose files went).
    // Six processes, forty rounds: before the fix every run had faults.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try w.write("race.mjs", pages_race_script);
    const module = try Io.Dir.cwd().realPathFileAlloc(testing.io, "tests/browser/page-copies.mjs", arena);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runNode(&.{ "race.mjs", module, "parent", "6", "40" });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    try expectExit(0, r);
    try testing.expectEqualStrings("0 faults\n", r.stdout);
}

/// One prune of a root of page copies, in hour 1000 of a 1-second age.
const pages_prune_script =
    \\// Fills `pages` with the hours 998 to 1000, a prune's trash from each of
    \\// the hours 998 and 999, and a copy in the layout before the hours, then
    \\// takes one page in hour 1000 and prints what the root holds.
    \\import { mkdirSync, readdirSync, writeFileSync } from "node:fs";
    \\import { resolve } from "node:path";
    \\import { pathToFileURL } from "node:url";
    \\const { pageCopies } = await import(pathToFileURL(process.argv[2]).href);
    \\for (const name of ["998", "999", "1000", ".trash.998.7.0", ".trash.999.7.0", "0123456789abcdef0123456789abcdef"]) {
    \\  mkdirSync(`pages/${name}/k/0`, { recursive: true });
    \\  writeFileSync(`pages/${name}/k/0/main.mjs`, "");
    \\}
    \\// What a prune of this process's id left when it died: its name is the
    \\// first this one would take.
    \\mkdirSync(`pages/.trash.1000.${process.pid}.0/k`, { recursive: true });
    \\mkdirSync("build");
    \\writeFileSync("build/main.mjs", "");
    \\pageCopies(resolve("pages"), { age: 1000, clock: () => 1000500 })("build/main.mjs");
    \\console.log(readdirSync("pages").sort().join("\n").replace(`.${process.pid}.`, ".PID."));
;

test "the page fuzzer's prune removes only what an hour two back or older holds" {
    // ┌─────────────────────────────────────────┐
    // │ PREPARE                                 │
    // └─────────────────────────────────────────┘
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    try w.write("prune.mjs", pages_prune_script);
    const module = try Io.Dir.cwd().realPathFileAlloc(testing.io, "tests/browser/page-copies.mjs", arena);

    // ┌─────────────────────────────────────────┐
    // │ EXECUTE                                 │
    // └─────────────────────────────────────────┘
    const r = try w.runNode(&.{ "prune.mjs", module });

    // ┌─────────────────────────────────────────┐
    // │ VERIFY OUTPUT                           │
    // └─────────────────────────────────────────┘
    // Hour 999 may still be in use and stays, with the trash a prune in it
    // may still be removing; hour 998, its trash, and the old layout go. The
    // dead prune's trash is in hour 1000 and stays too: this prune took the
    // next name.
    try expectExit(0, r);
    try testing.expectEqualStrings(
        \\.trash.1000.PID.0
        \\.trash.999.7.0
        \\1000
        \\999
        \\
    , r.stdout);
}

test "the driver's cache pruning keeps the entries of the last hour" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try testing.expectEqual(@as(u32, 1025), try entriesLeft(&w, 1025, 60));
}

test "a partial primitive helper argument is bound only in its selected arm" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    // Expose the real primitive in this isolated core only. Public List.get
    // is an ordinary call and would not exercise the safety-predicate split.
    try w.copyTreeInto("core", "mycore", "_");
    const list = try w.read("mycore/List.beni");
    const private = "foreign pure at :";
    if (std.mem.count(u8, list, private) != 1) return error.CoreChanged;
    try w.write("mycore/List.beni", try std.mem.replaceOwned(u8, arena, list, private, "pub foreign pure at :"));
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\type alias Model = { values : List { n : Int }, shown : Bool, picked : Int }
        \\type Msg = Fill | Toggle | Pick Int
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Fill → { model | values = [ { n = 7 } ] }
        \\        Toggle → { model | shown = not model.shown }
        \\        Pick n → { model | picked = n }
        \\
        \\helper : Int → Html Msg
        \\helper n = <button id="pick" onClick={Pick n}>{n}</button>
        \\
        \\view : Model → Html Msg
        \\view model =
        \\    <main>
        \\        {if model.shown then
        \\            <section>{helper (List.at model.values 0).n}</section>
        \\         else
        \\            <></>
        \\        }
        \\        <p>{model.picked}</p>
        \\        <button id="fill" onClick={Fill}>Fill</button>
        \\        <button id="toggle" onClick={Toggle}>Toggle</button>
        \\    </main>
        \\
        \\main : Tea.Program
        \\main = Browser.mountAt (Tea.sandbox { init = λ⊤ → { values = [], shown = False, picked = 0 }, update = update, view = view }) "root"
        \\
    );
    try w.write("page.steps", "element \"root\"\nclick #fill\nclick #toggle\nclick #pick\n");
    const h = try browser.harness(testing.io);
    // The empty list would throw on its field read if evaluated while hidden.
    // A reveal must bind the newly filled list, and dispatch must use that 7.
    const built = try w.run(&.{ "build", "--core-root=mycore", "--platform=browser-inline", "--no-cache", "--out=out", "Main.beni" });
    try expectExit(0, built);
    const shown = try browser.drive(&w, h, null, "out/_main.mjs", "page.steps", world.default_timeout_ms);
    try expectExit(0, shown);
    try testing.expect(std.mem.indexOf(u8, shown.stdout, "<button id=\"pick\">\"7\"</button>") != null);
    try testing.expect(std.mem.indexOf(u8, shown.stdout, "<p>\"7\"</p>") != null);
}

test "a public library markup helper is a run-time markup value" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("Main.beni",
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\pub helper : Int → Html msg
        \\helper n = <p>{n}</p>
        \\
        \\
        \\view : Int → Html Int
        \\view n = <div>{helper n}</div>
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → 0, update = λn _ → n, view = view }
        \\
    );
    // Warm the same module cache as an application first. Public roots
    // must change the recorded consumed decision for the library build:
    // there the exposed helper is a function whose markup is a block
    // (`browser-inline.md` §8.2, amended 2026-12-10).
    const app = try w.run(&.{ "build", "--platform=browser-inline", "--out=appout", "Main.beni" });
    try expectExit(0, app);
    try testing.expectEqualStrings("", app.stdout);
    try testing.expectEqualStrings("", app.stderr);
    const r = try w.run(&.{ "build", "--library", "--platform=browser-inline", "--out=out", "Main.beni" });
    try expectExit(0, r);
    try testing.expectEqualStrings("", r.stdout);
    try testing.expectEqualStrings("", r.stderr);
    try testing.expect(w.exists("out"));
}

test "a prerendering build with no node on PATH is refused, and writes nothing" {
    // `docs/design/prerender.md` §5.1: the
    // prerender tree runs under the `node` on `PATH`; the harness gives the
    // compiler an empty environment, so there is none. Zig's own search
    // would fall back to `/usr/local/bin:/bin:/usr/bin` (`Io.Threaded`'s
    // `default_PATH`), where a runner may have one.
    try expectNeedsNode(false);
}

test "a prerendering build whose PATH holds no node is refused, and writes nothing" {
    try expectNeedsNode(true);
}

fn expectNeedsNode(empty_dir_on_path: bool) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", "{ \"html\": \"shell.html\" }\n");
    try w.write("shell.html", "<!doctype html><script type=\"module\" src=\"{{entry}}\"></script><body>{{view}}</body>\n");
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\view : Int → Html Int
        \\view n = <p>{n}</p>
        \\
        \\
        \\main : Tea.Program
        \\main = Browser.prerender (Tea.sandbox { init = λ⊤ → 0, update = λn _ → n, view = view }) [ "/" ]
        \\
    );
    var path: ?[]const u8 = null;
    defer if (path) |p| testing.allocator.free(p);
    if (empty_dir_on_path) {
        try w.createDir("bin");
        path = try w.projectSubPath(testing.allocator, "bin");
    }
    const r = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=out", "Main.beni" }, .{ .path = path });
    try expectExit(1, r);
    const diagnostic = @import("diagnostic");
    try testing.expectEqualStrings("", r.stdout);
    try testing.expectEqualDeep(@as([]const diagnostic.Diagnostic, &.{.{
        .code = .prerender_needs_node,
        .severity = .@"error",
        .span = .{ .file = "Main.beni", .start = .{ .line = 11, .col = 1 }, .end = .{ .line = 11, .col = 5 } },
        .title = "PRERENDER NEEDS NODE",
        .message = "This program prerenders, and the build runs its prerender tree with Node, but\nthere is no `node` on `PATH`. Install Node 24 or later, or put it on `PATH`\n(`docs/design/prerender.md` §5.1).",
    }}), r.diagnostics);
    try testing.expect(!w.exists("out"));
    try testing.expect(!w.exists(".out.prerender"));
}

test "a prerendering build refuses a relative base, which a page below the root cannot load from" {
    // `docs/design/prerender.md` §5.3, §7.3: `blog/hello.html` names its
    // entry by a path from the base, and a route's `Url` has the base in
    // its path, so `"base": "./"` would make a page that loads nothing.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", "{ \"html\": \"shell.html\", \"build\": { \"base\": \"./\" } }\n");
    try w.write("shell.html", "<!doctype html><script type=\"module\" src=\"{{entry}}\"></script><body>{{view}}</body>\n");
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\view : Int → Html Int
        \\view n = <p>{n}</p>
        \\
        \\
        \\main : Tea.Program
        \\main = Browser.prerender (Tea.sandbox { init = λ⊤ → 0, update = λn _ → n, view = view }) [ "/blog/hello" ]
        \\
    );
    const r = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true, .path = try w.nodePath() });
    try expectExit(2, r);
    try testing.expectEqualStrings("beni: this program prerenders, and beni.json's \"build\" \"base\" must then be an absolute URL path, beginning with '/', not './'\n", r.stderr);
    try testing.expect(!w.exists("out"));
}

test "staged init builds with a Node host-read guard" {
    // browser-capability-base.md §4.2–4.3: metadata and body are client-only.
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const a = w.arena.allocator();
    try w.write("beni.json", "{ \"html\": \"shell.html\" }\n");
    try w.write("shell.html", "<!doctype html><script type=\"module\" src=\"{{entry}}\"></script><body>{{view}}</body>\n");
    try w.write("Main.beni",
        \\import Browser
        \\import Cmd exposing (Cmd)
        \\import Html exposing (Html)
        \\import Sub
        \\import Tea
        \\import Time
        \\
        \\
        \\init : ⊤ → Int × Cmd Int
        \\init ⊤ = ( 7, Cmd.perform λsend → send (Time.toMillis (Time.now ⊤)) )
        \\
        \\
        \\update : Int, Int → Int × Cmd Int
        \\update stamp _ = ( stamp, Cmd.none )
        \\
        \\
        \\view : Int → Html Int
        \\view n = <p>{n}</p>
        \\
        \\
        \\main : Tea.Program
        \\main = Browser.prerender (Tea.element { init = init, update = update, view = view, subscriptions = λ_ → Sub.none }) [ "/" ]
    );
    try w.write("guard.mjs",
        \\const fail=()=>{throw Error("prerender host read")};
        \\Date.now=fail;
        \\for(const name of ["window","document","requestAnimationFrame"])
        \\  Object.defineProperty(globalThis,name,{get:fail});
    );
    try w.write("guard-bin/node", try std.fmt.allocPrint(
        a,
        "#!/bin/sh\n: > '{s}'\nexec '{s}' --import '{s}' \"$@\"\n",
        .{ try w.projectSubPath(a, "node-started"), w.node_exe.?, try w.projectSubPath(a, "guard.mjs") },
    ));
    try w.makeExecutable("guard-bin/node");
    const path = try w.projectSubPath(a, "guard-bin");
    for ([_]bool{ false, true }) |release| {
        const args: []const []const u8 = if (release)
            &.{ "build", "--release", "--platform=browser-inline", "--out=release", "Main.beni" }
        else
            &.{ "build", "--platform=browser-inline", "--out=out", "Main.beni" };
        const r = try w.runWith(args, .{ .path = path });
        try expectExit(0, r);
        try testing.expect(w.exists("node-started"));
        try w.tmp.dir.deleteFile(w.io, "node-started");
        try testing.expectEqualStrings("", r.stderr);
        const html = try w.read(if (release) "release/index.html" else "out/index.html");
        try testing.expectEqualStrings("<!doctype html><script type=\"module\" src=\"/_main.mjs\"></script><body><p data-beni=\"/\">7</p></body>\n", html);
    }
    // Both eager host reads are refused before Node or any output starts,
    // even with a working Node available. Reuse the captured exact refusal.
    const diagnostic = @import("diagnostic");
    for ([_][]const u8{ "BaseInitEagerClock", "BaseInitOpaqueCommand" }) |fixture| {
        const base = try std.fmt.allocPrint(a, "tests/corpus/build/bad/prerender/{s}", .{fixture});
        const source = try Io.Dir.cwd().readFileAlloc(w.io, try std.fmt.allocPrint(a, "{s}/Main.beni", .{base}), a, .limited(1 << 20));
        try w.write("Main.beni", source);
        const expected = try std.json.parseFromSlice([]const diagnostic.Diagnostic, a, try Io.Dir.cwd().readFileAlloc(w.io, try std.fmt.allocPrint(a, "{s}/_expected.diag", .{base}), a, .limited(1 << 20)), .{});
        defer expected.deinit();
        for ([_]bool{ false, true }) |release| {
            const args: []const []const u8 = if (release)
                &.{ "build", "--release", "--platform=browser-inline", "--out=refused", "Main.beni" }
            else
                &.{ "build", "--platform=browser-inline", "--out=refused", "Main.beni" };
            const r = try w.runWith(args, .{ .path = path });
            try expectExit(1, r);
            try testing.expectEqualDeep(expected.value, r.diagnostics);
            try testing.expect(!w.exists("node-started"));
            try testing.expect(!w.exists("refused") and !w.exists(".refused.prerender"));
        }
    }
}

test "a Debug.log in a prerendered view is allowed, and what Node wrote reaches stderr as text" {
    // `docs/design/prerender.md` §3.1: `Debug.log` is the one exempt call,
    // directly and in a function of the program's module; its line goes to
    // Node's standard output, which the build passes on to its own standard
    // error under text diagnostics, and drops under JSON ones (§5.1,
    // amended).
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    try w.write("beni.json", "{ \"html\": \"shell.html\" }\n");
    try w.write("shell.html", "<!doctype html><script type=\"module\" src=\"{{entry}}\"></script><body>{{view}}</body>\n");
    try w.write("Main.beni",
        \\import Browser
        \\import Html exposing (Html)
        \\import Tea
        \\
        \\
        \\shown : Int → Int
        \\shown n = Debug.log "shown" n
        \\
        \\
        \\view : Int → Html Int
        \\view n = <p>{shown (Debug.log "view" n)}</p>
        \\
        \\
        \\main : Tea.Program
        \\main = Browser.prerender (Tea.sandbox { init = λ⊤ → 7, update = λn _ → n, view = view }) [ "/" ]
        \\
    );
    const path = try w.nodePath();
    const text = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=out", "Main.beni" }, .{ .raw_diagnostics = true, .path = path });
    try expectExit(0, text);
    try testing.expectEqualStrings("view: 7\nshown: 7\n", text.stderr);
    try testing.expectEqualStrings("<!doctype html><script type=\"module\" src=\"/_main.mjs\"></script><body><p data-beni=\"/\">7</p></body>\n", try w.read("out/index.html"));
    const json = try w.runWith(&.{ "build", "--platform=browser-inline", "--out=json", "Main.beni" }, .{ .path = path });
    try expectExit(0, json);
    try testing.expectEqualStrings("", json.stderr);
    try testing.expect(!w.exists(".out.prerender") and !w.exists(".json.prerender"));
}

// A development build declares a local for each value and each argument of
// each call a binding function enters, and V8 keeps a function's locals in
// its frame. Every hole of n calls of a helper tree reads the same field,
// so one binding function writes them all: at n = 400 and six levels it
// declared 142 613 locals, and the page threw `RangeError: Maximum call
// stack size exceeded` at load where its release build mounted (#3279). A
// function bigger than `chunk_size` is written as pieces, each an arrow of
// its own frame (`browser-inline`'s `writeFunction`). Node's stack is cut
// to 100 kB here, so 16 calls of a five-level tree, about 9 000 locals in
// one function before, overflow it as 400 calls did on the default stack.
test "a development build of a page of many helper calls mounts on a small stack" {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const arena = w.arena.allocator();
    var src: std.ArrayList(u8) = .empty;
    try src.appendSlice(arena,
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
        \\    sub : Sub
        \\
        \\
        \\update : Msg, Model → Model
        \\update msg model =
        \\    case msg of
        \\        Inc →
        \\            s = model.sub
        \\            { model | sub = { s | p = s.p + 1 } }
        \\
        \\
        \\main : Tea.Program
        \\main = Tea.sandbox { init = λ⊤ → { sub = { p = 0, q = 1 } }, update = update, view = view }
        \\
        \\
        \\h4 : Model, Sub, Int → Html Msg
        \\h4 m s k =
        \\    <span>{s.q + k}</span>
        \\
        \\
        \\
    );
    for (0..4) |j| try src.print(arena,
        \\h{d} : Model, Sub, Int → Html Msg
        \\h{d} m s k =
        \\    <span>{{s.p + k}}{{h{d} m s (k + 1)}}{{h{d} m m.sub k}}<b>{{h{d} m s 0}}</b></span>
        \\
        \\
        \\
    , .{ j, j, j + 1, j + 1, j + 1 });
    try src.appendSlice(arena, "view : Model → Html Msg\nview model =\n    <main>\n        <button id=\"inc\" onClick={Inc}>inc</button>\n");
    for (0..16) |i| try src.print(arena, "        {{h0 model model.sub {d}}}\n", .{i});
    try src.appendSlice(arena, "    </main>\n");
    try w.write("Main.beni", src.items);
    try w.write("page.steps", "click #inc\n");
    const h = try browser.harness(testing.io);
    try expectExit(0, try w.run(&.{ "build", "--platform=browser-inline", "--no-cache", "--out=out", "Main.beni" }));
    const node = w.node_exe orelse return error.NodeNotOnPath;
    const shown = try world.spawnAndCapture(arena, w.gpa, w.io, &.{
        node,
        "--stack-size=100",
        h.driver,
        try std.fmt.allocPrint(arena, "--dom={s}", .{h.dom}),
        try std.fmt.allocPrint(arena, "--parser={s}", .{h.parser}),
        "out/_main.mjs",
        "page.steps",
    }, .{ .dir = w.tmp.dir }, world.default_timeout_ms);
    if (std.mem.indexOf(u8, shown.stdout, "RangeError") != null) {
        std.debug.print("{s}\n", .{shown.stdout[0..@min(shown.stdout.len, 600)]});
        return error.PageOverflowedTheStack;
    }
    try expectExit(0, shown);
    // The first call's text after the click: `s.p + k` with p = 1, k = 0.
    const clicked = std.mem.indexOf(u8, shown.stdout, "-- click #inc") orelse return error.NoClick;
    try testing.expect(std.mem.indexOf(u8, shown.stdout[clicked..], "<span>\n      \"1\"\n      <span>\n        \"2\"") != null);
}
