//! The corpus walker (docs/design/frontend.md §7): the directory is the
//! assertion. One case per `.beni` under `tests/corpus/`, named by its path,
//! so adding a test is dropping in a file.
//!
//!   parse/good/X.beni + X.ast       `dump --stage=ast` equals the golden and
//!                                   stderr is empty (no diagnostic at all)
//!   parse/bad/X.beni  + X.diag      `check --diagnostics=json` equals the golden;
//!                                   a `.beni` WITHOUT `.diag` is a failure
//!   parse/*/X.beni    + X.tokens    optional, either kind: `dump --stage=tokens`
//!                                   equals it too (the lexer's own golden)
//!   fmt/X.beni        + X.expected  `fmt --stdout` equals the golden, formatting
//!                                   the golden again is a fixed point, both parse
//!                                   to the same AST, and both carry the same
//!                                   comments in the same order
//!   bir/X.beni        + X.bir       `dump --stage=bir` equals the golden
//!   dispatch/X.beni   + X.dispatch  `dump --stage=dispatch` equals the golden
//!   typekeys/X.beni   + X.typekeys  `check` exits 0 silently and `dump --stage=typekeys`
//!                                   equals the golden (checker-v2.md §36)
//!   repkeys/X.beni    + X.repkeys   `build --release --rep-keys` exits 0 silently and
//!                                   its stdout equals the golden (`js/RepKeys.zig`)
//!   check/good/X.beni + X.iface     `check` exits 0 and `dump --stage=interface`
//!                                   equals the golden; an optional X.diag holds
//!                                   the `warning`s it is allowed to print
//!   check/args/X.beni + X.diag      the arity suite (checker.md §8.3)
//!   run/X.beni        + X.expected  `build --platform=node`, then the emitted
//!                                   program under Node; its stdout is the golden.
//!                                   Built and run TWICE — once as today and once
//!                                   with `--release` — against the same golden,
//!                                   unless X.release-expected exists (backend.md
//!                                   §9's *Testing*, §12). With X.crash, the
//!                                   program must instead exit 1 with that text
//!                                   on stderr: a defect (boundary.md §4.1)
//!   browser/X.beni    + X.expected  built like `run/` for the `page` test
//!                                   platform, then loaded into a page and
//!                                   driven by X.steps (when it exists); the
//!                                   golden is the page after the load and
//!                                   after every step (`browser.zig`); a
//!                                   development build with listener
//!                                   subscriptions runs a third time with
//!                                   them in fibers, against the same
//!                                   golden (boundary.md §9.8.5)
//!   emit/X.beni       + X.js        `build --platform=node`, then the module's
//!                                   own `.mjs` is the golden (backend.md §12)
//!   emit/release/X.beni + X.js      the same, with `--release` added: the golden
//!                                   is a shape claim about the optimiser (§9)
//!   emit/release/app/X.beni + X.js  a release APPLICATION: the golden is its
//!                                   one scope-hoisted file, `_main.mjs` (§9)
//!   emit/release/tea/X.beni + X.js  the same, built for `browser-tea`
//!   check/depth/XOk.beni            checks clean: one level UNDER a guard
//!   check/depth/XDeep.beni + .diag  one level OVER it, and says so
//!   build/bad/X/ (a directory)      a whole project that must FAIL to build:
//!                                   exit 1, `_expected.diag` is the whole
//!                                   diagnostic list, and no `out/` is written
//!   build/bad-release/X/            the same, with `--release` added — and
//!                                   without `--allow-debug` (backend.md §9)
//!   regress/X.beni    + .diag|.ast  behaves as bad or good by which golden exists
//!
//! A fixture under a `core/` subdirectory of its kind (`bir/core/Foreign.beni`)
//! is run with `--core` added to the argv (language.md §5.4); its goldens sit
//! next to it in that subdirectory. Every kind has this. A `check/good/`,
//! `check/bad/` or `dispatch/` fixture under `markup/` is run with
//! `--platform=html`, so its markup is typed against the HTML vocabulary.
//!
//! `BENI_WRITE_EXPECTED=1` blesses: goldens are (re)written from the actual
//! output, which is fully materialised before any file is touched. The
//! failure message says so. `BENI_BLESS_ONLY=<substring>` limits blessing to
//! the fixtures whose repo-relative path contains the substring (the rest
//! are compared as usual), so one kind — or one file — can be pinned while
//! the goldens a later milestone owns stay unwritten. Exit codes are asserted exactly and never
//! special-cased: a command that is not implemented returns 2, and any
//! fixture of a kind that runs it fails — which is correct, and why such a
//! kind's directory holds only its README until the command exists.
//!
//! The same walker runs `tests/pending/` (`plans/checker-rewrite.md` §2):
//! `BENI_CORPUS_ROOT` moves the root, `BENI_CORPUS_MODE=pending` reports
//! RED/GREEN per fixture instead of failing on it, and `BENI_CASE_TIMEOUT_MS`
//! bounds each run. Unset (or empty), each is today's strict corpus run; see
//! `Config`, and `tests/pending/README.md` for `.codes` and `RED`.
//! `BENI_CORPUS_PART` runs one part of `corpus_parts.zig` only, which is how
//! `test-blackbox` spreads the corpus over parallel processes.
//! `BENI_CORPUS_ONLY=<substring>` (`zig build … -Dcorpus=<substring>`) runs
//! only the fixtures whose repo-relative path contains it, in either mode;
//! one that matches no fixture at all is a failure.
//!
//! A `run/` build's digest (`run_hash.zig`) — the emitted output tree, the
//! golden and the Node version — is looked up in the run-hash cache
//! (`BENI_RUN_HASH_DIR`) before Node runs: a verified digest means that
//! JavaScript ran and matched before, and the build is not run again; any
//! other build runs exactly as without the cache, and a build that ran and
//! matched puts its digest into the cache. `BENI_RUN_HASH_REPORT=<dir>`
//! makes each process write its counts there — how many programs ran for
//! want of a verified digest — which the build prints as one line.
//! `browser/` pages and `workers/` Workers use the cache the same way, their
//! digests covering their page or driver as well (`browser.zig`,
//! `workers.zig`), and are counted with them.
//!
//! `BENI_BROWSER=chrome` (`zig build test-browser`) walks `browser/` alone
//! and runs every page in one headless Chrome instead of happy-dom, against
//! the same goldens — or a fixture's `.chrome-expected`, where the two DOMs
//! are known to differ — never skipping a page and never recording. It runs
//! no page fuzz and no value-fuzz case: those run under happy-dom in the
//! gates alone (the owner, 2026-11-09, #2340).

const std = @import("std");
const world = @import("world.zig");
const diagnostic = @import("diagnostic");
const World = world.World;
const Io = std.Io;
const testing = std.testing;
const Part = @import("corpus_parts.zig").Part;
const run_hash = @import("run_hash.zig");
const port_ledger = @import("port_ledger.zig");

/// The file beside `browser/tea/`'s pages, and beside `browser/inline/`'s
/// (`fuzzCases`), that names each page with no
/// value-fuzz case and why, one per line, `<page>: <reason>` (the owner,
/// 2026-10-28, #881: every other page of the directory is one, so a page
/// is fuzzed unless someone wrote down why it cannot be). A line that names
/// no page, or gives no reason, fails the walk.
const no_value_fuzz = "no-value-fuzz.txt";
/// The file beside `browser/inline/`'s pages (and `browser/tea/`'s, which has
/// none) that names each page not fuzzed at all — no page fuzz in its page
/// case, and no value-fuzz case — `<page>: <reason>` per line, failing
/// closed as `no_value_fuzz` does (`fuzzCases`).
const no_fuzz = "no-fuzz.txt";
/// The file beside `browser/inline/`'s pages that names each page left out
/// of the differential run against `browser-reference`
/// (`docs/design/browser-reference.md` §7.5), `<page>: <reason>`, or only
/// the page's log lines a pattern matches, `<page> (log <pattern>):
/// <reason>`. It fails closed as `no_value_fuzz` does, and a page with no
/// value-fuzz case, in which the run is played, must be named in it (§8,
/// amended 2026-12-11).
const no_oracle = "no-oracle.txt";
const browser = @import("browser.zig");
const serve = @import("serve.zig");
const worker_harness = @import("workers.zig");

/// The root every `Kind` directory is joined onto unless
/// `BENI_CORPUS_ROOT` says otherwise (see `Config`).
const default_root = "tests/corpus";

/// The one directory whose fixtures may carry a `.codes` golden.
const pending_root = "tests/pending";

const Kind = enum {
    parse_good,
    parse_bad,
    fmt,
    bir,
    dispatch,
    typekeys,
    repkeys,
    writes,
    ownership,
    check_good,
    check_bad,
    check_args,
    check_depth,
    build_bad,
    build_bad_release,
    run,
    browser,
    workers,
    emit,
    regress,

    /// The kind's directory relative to the corpus root.
    fn sub(kind: Kind) []const u8 {
        return switch (kind) {
            .parse_good => "parse/good",
            .parse_bad => "parse/bad",
            .fmt => "fmt",
            .bir => "bir",
            .dispatch => "dispatch",
            .typekeys => "typekeys",
            .repkeys => "repkeys",
            .writes => "writes",
            .ownership => "ownership",
            .check_good => "check/good",
            .check_bad => "check/bad",
            .check_args => "check/args",
            .check_depth => "check/depth",
            .build_bad => "build/bad",
            .build_bad_release => "build/bad-release",
            .run => "run",
            .browser => "browser",
            .workers => "workers",
            .emit => "emit",
            .regress => "regress",
        };
    }

    /// The golden a fixture of this kind must carry, for pending mode's
    /// rule (a). A kind whose golden is a diagnostic list may carry a
    /// `.codes` instead under `tests/pending/` (`takesCodes`).
    fn golden(kind: Kind) ?[]const u8 {
        return switch (kind) {
            .parse_good => "ast",
            .parse_bad, .check_bad, .check_args, .build_bad, .build_bad_release => "diag",
            .fmt, .run, .browser, .workers => "expected",
            .bir => "bir",
            .dispatch => "dispatch",
            .typekeys => "typekeys",
            .repkeys => "repkeys",
            .writes => "writes",
            .ownership => "ownership",
            .check_good => "iface",
            .emit => "js",
            .check_depth, .regress => null,
        };
    }

    /// The kinds whose `.diag` may be a `.codes` in pending mode
    /// (`plans/checker-rewrite.md` §2.3): the ones `Case.bad` runs.
    fn takesCodes(kind: Kind) bool {
        return kind == .parse_bad or kind == .check_bad or kind == .check_args;
    }

    /// Whether a subdirectory of the kind is a PROJECT fixture rather than
    /// the `core/` flag directory every kind has.
    fn hasProjects(kind: Kind) bool {
        return kind == .check_good or kind == .check_bad or kind == .dispatch or kind == .typekeys or kind == .repkeys or kind == .writes or kind == .ownership or
            kind == .build_bad or kind == .build_bad_release or kind == .run or kind == .browser or kind == .workers;
    }

    /// Whether the kind runs what it builds, and so has run hashes.
    fn runs(kind: Kind) bool {
        return kind == .run or kind == .browser or kind == .workers;
    }

    /// Whether the build this kind runs carries `--release` (and, for the
    /// same reason the kind exists, NOT `--allow-debug`).
    fn isRelease(kind: Kind) bool {
        return kind == .build_bad_release;
    }

    /// The part (`corpus_parts.zig`) that runs this kind — for `run/`, the
    /// part that runs one of its two passes. Exhaustive on purpose: a new
    /// kind does not compile until it is given to a part, so no kind can
    /// fall out of every `test-blackbox` process.
    fn partOf(kind: Kind, pass: RunPass) Part {
        return switch (kind) {
            .parse_good, .parse_bad, .fmt, .bir, .regress => .parse,
            .check_good, .check_bad, .check_args, .check_depth, .dispatch, .typekeys, .writes, .ownership => .check,
            .build_bad, .build_bad_release, .emit, .repkeys => .build,
            .run => switch (pass) {
                .dev, .dev_fiber => .run_dev,
                .release => .run_release,
            },
            .browser => .browser,
            .workers => .workers,
        };
    }
};

/// `run/`'s two builds of one fixture. Every other kind has one pass,
/// which `partOf` is asked about as `.dev`.
/// Independent development, release and fiber-schedule runs.
const RunPass = enum { dev, release, dev_fiber };

test "corpus: parse/good" {
    try walk(.parse_good);
}

test "corpus: parse/bad" {
    try walk(.parse_bad);
}

test "corpus: fmt" {
    try walk(.fmt);
}

test "corpus: bir" {
    try walk(.bir);
}

// The checker→backend side table (static-dispatch-spike.md §7). Its own
// kind for the reason `bir/` is one: it is an OUTPUT of a phase, printed
// with no ids and no positions, and a golden here is the contract the
// backend lowers against. A method call that resolved to the wrong function is
// invisible in `--stage=types` and obvious here.
test "corpus: dispatch" {
    try walk(.dispatch);
}

// The checker's type keys (checker-v2.md §36), for `dispatch/`'s reason: an
// output of a phase, printed with no ids, and the artifact the points-to
// analysis will read (`plans/type-directed-points-to.md` slice 2).
test "corpus: typekeys" {
    try walk(.typekeys);
}

// The representation keys a release build lowers with
// (`js/RepKeys.zig`): the build's table, its wild
// set, and per module the key of every name and node lowering keyed —
// pinned here because nothing reads them yet, so no emitted byte can.
test "corpus: repkeys" {
    try walk(.repkeys);
}

// The write-set pass's dump (`write-sets.md` §8.1): per message key the
// write set, per view hole its class. Its own kind for `dispatch/`'s reason:
// an output of a pass, printed with no ids, and the contract R3 and R4 will
// read. Every fixture is read on `browser-inline`, whose lowering reads
// the write sets.
test "corpus: writes" {
    try walk(.writes);
}

// The ownership checker's report (`ownership-checker.md` §9, §11): one line per
// demand with its verdict. Its own kind for `dispatch/`'s reason: an output of
// a pass, printed with no ids, which only people and tests read.
test "corpus: ownership" {
    try walk(.ownership);
}

test "corpus: check/good" {
    try walk(.check_good);
}

test "corpus: check/bad" {
    try walk(.check_bad);
}

// The arity suite (checker.md §8.3). Its own kind so its size and its pass
// rate are visible on their own: an arity mistake is the class currying
// could not localise, these are the messages that replaced it, and a number
// buried in `check/bad` is a number nobody looks at.
test "corpus: check/args" {
    try walk(.check_args);
}

// The depth sweep (checker.md §5, §7). Its own kind because the assertion
// is a PAIR, not a file: every guard that can stop the checker reading a
// type gets a fixture one level under it that must check clean and one
// level over it that must produce a diagnostic. Each of those guards used
// to poison the type and say nothing, and a poisoned type unifies with
// anything — so the declaration became a hole and a caller's mistake
// compiled clean, which is the one failure mode a compiler may not have.
//
// The pairing is enforced mechanically below rather than left to whoever
// adds a fixture: a `…Ok` file with a golden, or a `…Deep` file without
// one, is a failure. `generate.sh` in the directory rebuilds them all and
// records the measured boundary of each guard.
test "corpus: check/depth" {
    try walk(.check_depth);
}

// The second boundary (backend.md §12, and the whole reason boundary.md §8
// puts the Node platform before the optimiser): compile the fixture, run the
// emitted JavaScript under Node, and assert what it PRINTED. This is what
// Elm's deleted suite never had. A change that alters emitted shape but not
// behaviour leaves every one of these green; a change that alters behaviour
// fails one, by name.
// A BUILD that must fail (`boundary.md` §4, §5). Its own kind because two
// things no other kind can say are said here: the fixture carries its own
// PLATFORM PACKAGE, which is what makes §4's four sibling checks reachable
// at all, and the assertion is a build rather than a check — `check
// --platform` deliberately does not look for `main`, so `missing_main`,
// `main_not_program` and `duplicate_main` have no other kind to live in.
// Nine diagnostic codes were blackbox-only for exactly these two reasons
// (`plans/coverage-audit.md` Part A).
test "corpus: build/bad" {
    try walk(.build_bad);
}

// The same kind with `--release` and WITHOUT `--allow-debug` (`backend.md`
// §9's *The release optimiser*). Its own directory rather than a flag file
// in `build/bad/`, because the flag is the whole assertion: every fixture
// here builds clean in development and is refused in release, which is a
// claim no other kind can make — `run/` passes `--allow-debug` on its
// release pass so that `Debug.log` keeps working as its instrument, and
// `build/bad/` never passes `--release` at all.
test "corpus: build/bad-release" {
    try walk(.build_bad_release);
}

test "corpus: run" {
    try walk(.run);
}

// The second boundary in a page (`browser.zig`, `backend.md` §15.10): the
// program is loaded into a DOM, driven by a script of clicks, input and
// keys, and what the page showed after each step is the golden. What a
// browser program does is mostly what it does to the DOM, which printing
// cannot show.
test "corpus: browser" {
    try walk(.browser);
}

// A Worker under Miniflare (`workers.zig`, `boundary.md` §9.12 (k)): each
// build of a `cloudflare` program, driven by a script of requests, and the
// transcript of its answers is the golden. Not a gate: `zig build
// test-workers` in `nix develop .#workers`.
test "corpus: workers" {
    try walk(.workers);
}

// The shape corpus (backend.md §12): what the emitter WROTE, for claims
// running cannot observe — that a `where`-constrained declaration grew a
// hidden parameter, that a call passed one, that `<` on `Int` is `<` and on
// `String` is a call. `run/` stays the default and proves behaviour; a
// fixture belongs here only when two different emissions would behave the
// same and the difference is the point.
//
// The golden is the module's own `.mjs` and not the whole build: core and
// the platform are somebody else's output, and a golden that held them
// would fail on every unrelated change to `core/`. §12 asks for an
// extracted declaration; one module of one tiny fixture is that extract
// with no extractor to get wrong.
test "corpus: emit" {
    try walk(.emit);
}

test "corpus: regress" {
    try walk(.regress);
}

/// `tests/blackbox/ownership-v2-known.txt`, the justified v1/v2 differences,
/// read once per process: each entry's key (`<root> <module> <line:col> ::
/// <demand> :: <v1> :: <v2>`) and whether a case used it, for `walk`'s
/// stale check.
const Known = struct {
    keys: []const []const u8,
    used: []std.atomic.Value(bool),

    fn use(k: *const Known, key: []const u8) bool {
        for (k.keys, k.used) |e, *u| if (std.mem.eql(u8, e, key)) {
            u.store(true, .monotonic);
            return true;
        };
        return false;
    }
};
var known_state: ?Known = null;
var known_mutex: std.Io.Mutex = .init;

fn knownDifferences() !*const Known {
    known_mutex.lockUncancelable(testing.io);
    defer known_mutex.unlock(testing.io);
    if (known_state == null) {
        const gpa = std.heap.page_allocator;
        const text = Io.Dir.cwd().readFileAlloc(testing.io, "tests/blackbox/ownership-v2-known.txt", gpa, .limited(1 << 24)) catch |err| switch (err) {
            // A missing file names no difference; one past the limit is a
            // defect of the harness, not an empty list (it read as one at 4 MiB).
            error.FileNotFound => "",
            else => return err,
        };
        var keys: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |l| {
            const t = std.mem.trim(u8, l, " ");
            if (t.len == 0 or t[0] == '#') continue;
            // A merge's leftovers key nothing, so no stale check can see them.
            for ([_][]const u8{ "<<<<<<<", "|||||||", "=======", ">>>>>>>" }) |m| if (std.mem.startsWith(u8, t, m)) {
                std.debug.print("ownership-v2-known.txt: a conflict marker: {s}\n", .{t});
                return error.ConflictMarkerInKnownDifferences;
            };
            const end = std.mem.indexOf(u8, t, "  ") orelse t.len;
            try keys.append(gpa, t[0..end]);
        }
        const used = try gpa.alloc(std.atomic.Value(bool), keys.items.len);
        for (used) |*u| u.* = .init(false);
        known_state = .{ .keys = keys.items, .used = used };
    }
    return &known_state.?;
}

/// `dump --stage=ownership --ownership-both`'s two reports: v1's, then v2's.
fn splitBoth(out: []const u8) ![2][]const u8 {
    const marker = "== ownership v2\n";
    const at = std.mem.indexOf(u8, out, marker) orelse return error.NoV2Report;
    return .{ out[0..at], out[at + marker.len ..] };
}

/// Core's own verdicts, v1 against v2 (§7.2), keyed `core …` as
/// `bench/ownership-everywhere.mjs --diff=v1,v2` keys them: run once with
/// the ownership kind, before its stale-entry check.
fn coreParity(arena: std.mem.Allocator, cfg: *const Config) !void {
    var w = try World.init(testing.allocator, testing.io);
    defer w.deinit();
    const r = try w.runWith(&.{ "dump", "--stage=ownership", "--ownership-both", "--ownership-everywhere", "core" }, .{ .raw_diagnostics = true, .cwd = .inherit });
    if (r.exit_code != 0) {
        std.debug.print("core: dump exited {d}\n{s}\n", .{ r.exit_code, r.stderr });
        return error.CoreDumpFailed;
    }
    const both = try splitBoth(try arena.dupe(u8, r.stdout));
    // Core's unchecked declarations are pinned as a fixture's are, and a
    // limit in core is a failure (§7.2).
    const golden = try std.fmt.allocPrint(arena, "{s}/ownership/core.v2.unchecked", .{cfg.root});
    const text = try Case.uncheckedText(arena, "core", "core", both[1], false);
    const bless = blessing(arena) and (blessOnly(arena) == null or std.mem.indexOf(u8, golden, blessOnly(arena).?) != null);
    if (bless) {
        try Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = golden, .data = text });
    } else {
        const expected = Io.Dir.cwd().readFileAlloc(testing.io, golden, arena, .limited(world.max_stream_bytes)) catch |err| {
            std.debug.print("core: cannot read {s} ({t}); set BENI_WRITE_EXPECTED=1 to create it\n", .{ golden, err });
            return error.MissingGolden;
        };
        if (!std.mem.eql(u8, expected, text)) {
            std.debug.print("core: v2's unchecked declarations differ from {s}; set BENI_WRITE_EXPECTED=1 to bless\n--- expected ---\n{s}\n--- actual ---\n{s}\n", .{ golden, expected, text });
            return error.GoldenMismatch;
        }
    }
    try Case.parityOf(arena, "core", "core", both[0], both[1]);
}

/// The known differences of `kind`'s fixtures (and, with the ownership
/// kind, core's) that no case of a whole walk used: stale, a failure (the
/// list never outlives what it excuses).
fn staleKnown(kind: Kind, cfg: *const Config) !void {
    if (kind != .ownership and kind != .run and kind != .browser) return;
    // Chrome runs pages and no parity (`runPage`).
    if (cfg.chrome != null) return;
    if (cfg.only != null) return;
    if (kind == .ownership) {
        var arena: std.heap.ArenaAllocator = .init(testing.allocator);
        defer arena.deinit();
        try coreParity(arena.allocator(), cfg);
    }
    const k = try knownDifferences();
    const prefix = try std.fmt.allocPrint(testing.allocator, "{s}/{s}/", .{ cfg.root, kind.sub() });
    defer testing.allocator.free(prefix);
    var stale: usize = 0;
    for (k.keys, k.used) |key, *u| {
        const mine = std.mem.startsWith(u8, key, prefix) or (kind == .ownership and std.mem.startsWith(u8, key, "core "));
        if (!mine or u.load(.monotonic)) continue;
        std.debug.print("STALE ownership-v2-known.txt: {s}\n", .{key});
        stale += 1;
    }
    if (stale != 0) return error.StaleKnownDifferences;
}
/// Run every `.beni` directly under `kind.dir()` and under its `core/`
/// subdirectory (both sorted). The kind directory must exist; `core/` is
/// optional; an empty kind is reported, not failed.
fn walk(kind: Kind) !void {
    const gpa = testing.allocator;
    const io = testing.io;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();

    const cfg = try Config.read(arena);
    // Another process runs this kind (`corpus_parts.zig`): nothing to do.
    if (!cfg.runs(kind.partOf(.dev)) and !cfg.runs(kind.partOf(.release))) return;
    // Chrome runs pages, and only pages.
    if (cfg.chrome != null and kind != .browser) return;
    // The ledger of the port to `browser-inline` (`port_ledger.zig`), once
    // per process: the `browser/` kind owns it.
    if (kind == .browser) try portLedger(arena, &cfg);
    // Written whatever the cases say, so the build's summary never reads
    // counts left over from an earlier run.
    defer if (kind.runs()) if (cfg.report_dir) |dir| run_counts.report(arena, dir, cfg.part) catch |err| {
        std.debug.print("BENI_RUN_HASH_REPORT: cannot write into {s}: {t}\n", .{ dir, err });
    };
    quiet = cfg.mode != .strict and !cfg.verbose;
    world.announce_timeouts = !quiet;
    defer world.announce_timeouts = true;
    defer quiet = false;
    const kind_dir = try std.fs.path.join(arena, &.{ cfg.root, kind.sub() });
    const all = try fixturesOf(arena, &cfg, kind);
    if (all.len == 0) {
        if (cfg.is_default_root) std.debug.print("corpus {s} is empty\n", .{kind_dir});
        return;
    }
    // `BENI_CORPUS_ONLY`: the fixtures whose path holds the text, and none
    // of this kind's when none does — but a filter that matches no fixture
    // of ANY kind fails, so a mistyped one cannot pass by running nothing.
    var fixtures = if (cfg.only) |text| blk: {
        if (!try anyFixtureMatches(arena, &cfg, text)) {
            std.debug.print("BENI_CORPUS_ONLY (-Dcorpus) `{s}` matches no fixture under {s}\n", .{ text, cfg.root });
            return error.CorpusFilterMatchesNothing;
        }
        var kept: std.ArrayList(Fixture) = .empty;
        for (all) |fixture| {
            if (try fixture.matches(arena, text)) try kept.append(arena, fixture);
        }
        break :blk kept.items;
    } else all;
    // `BENI_CORPUS_EXCEPT`: fixtures left out, and the net stays on (`only` turns it off).
    if (cfg.except) |list| {
        var kept: std.ArrayList(Fixture) = .empty;
        for (fixtures) |fixture| {
            var it = std.mem.splitScalar(u8, list, ',');
            const out = while (it.next()) |text| {
                if (try fixture.matches(arena, text)) break true;
            } else false;
            if (!out) try kept.append(arena, fixture);
        }
        fixtures = kept.items;
    }
    if (fixtures.len == 0) return;

    // Pending mode never blesses: a golden there is the CORRECT output,
    // written by hand, and the binary under test is the one known to be
    // wrong. Blessing happens after promotion, under `tests/corpus/`.
    var walker: Walker = .{
        .kind = kind,
        .cfg = &cfg,
        .fixtures = fixtures,
        .bless = blessing(gpa) and cfg.mode != .pending,
        .bless_only = blessOnly(arena),
    };
    // Every case is independent — its own world, its own arena — so the
    // cases are spread over a pool of workers, each pulling the next from
    // one counter. Pending mode stays on one thread: its report is one line
    // per fixture, read in order.
    const workers: usize = if (cfg.mode == .pending) 1 else @min(8, @max(1, std.Thread.getCpuCount() catch 1));
    // One Chrome for every page of the walk, each page a target of its own.
    browser.webgpu = cfg.webgpu;
    var chrome: ?browser.Chrome = if (cfg.chrome) |exe| try browser.Chrome.launch(gpa, io, exe, cfg.webgpu) else null;
    defer if (chrome) |*c| c.deinit(io);
    chrome_endpoint = if (chrome) |c| c.endpoint else null;
    defer chrome_endpoint = null;
    {
        var threads: std.ArrayList(std.Thread) = .empty;
        defer threads.deinit(gpa);
        defer for (threads.items) |t| t.join();
        for (1..workers) |_| try threads.append(gpa, try std.Thread.spawn(.{}, Walker.work, .{ &walker, io }));
        walker.work(io);
    }
    const failures = walker.failures.load(.monotonic);
    if (cfg.webgpu) {
        browser.reportWebGpu();
        // A run that passed no page proved nothing about WebGPU: no adapter,
        // or every page skipped, is a failure of the run.
        if (failures == 0 and browser.webgpu_tally.passed.load(.monotonic) == 0) {
            std.debug.print("test-webgpu: no page passed\n", .{});
            return error.WebGpuNothingPassed;
        }
    }
    if (walker.fatal.load(.monotonic)) return error.CorpusWorkerFailed;
    // Only on failure: anything a passing test writes to stderr makes the
    // build runner print `failed command` next to a step that succeeded,
    // which reads as a broken suite to everyone who sees it.
    if (failures != 0) {
        std.debug.print("corpus {s}: {d} cases, {d} failures\n", .{ kind_dir, fixtures.len, failures });
        return error.CorpusFailures;
    }
    // A justified difference no case of the whole kind used is stale.
    if (cfg.v2Net() and cfg.runs(kind.partOf(.dev))) try staleKnown(kind, &cfg);
}

/// The Chrome `BENI_BROWSER=chrome` runs every page in, while a walk of
/// `browser/` has it open.
var chrome_endpoint: ?[]const u8 = null;

fn fixtureGoldenPath(arena: std.mem.Allocator, fixture: Fixture, ext: []const u8) ![]const u8 {
    if (fixture.project) return std.fmt.allocPrint(arena, "{s}/{s}/_expected.{s}", .{ fixture.dir, fixture.name, ext });
    const stem = fixture.name[0 .. fixture.name.len - ".beni".len];
    return std.fmt.allocPrint(arena, "{s}/{s}.{s}", .{ fixture.dir, stem, ext });
}

/// Whether the platform chain `spelling` names edits lists in place
/// (`boundary.md` §5.2, `ownership-checker.md` §28.2): its first `"lists"`,
/// depth first down the chain, as the compiler's `Chain.inPlace` reads it.
/// The whole-program lowerings are the platforms that say so. A platform
/// that ships with the compiler is read from `platforms/<name>/`, the
/// manifest it embeds; any other spelling is a directory, relative to the
/// working directory (the repository root).
fn chainInPlace(arena: std.mem.Allocator, spelling: []const u8) !bool {
    return (try chainLists(arena, spelling, null, 0)) orelse false;
}

fn chainLists(arena: std.mem.Allocator, spelling: []const u8, from: ?[]const u8, depth: u32) !?bool {
    // The compiler's own limit on a chain is far below this; a cycle the
    // compiler would refuse must not hang the harness.
    if (depth > 32) return error.PlatformChainTooDeep;
    const shipped = try std.fs.path.join(arena, &.{ "platforms", spelling });
    const embedded = std.mem.indexOfScalar(u8, spelling, '/') == null and
        if (Io.Dir.cwd().statFile(testing.io, try std.fs.path.join(arena, &.{ shipped, "beni.json" }), .{})) |_| true else |_| false;
    const root = if (embedded) shipped else if (from) |f| try std.fs.path.join(arena, &.{ f, spelling }) else spelling;
    const bytes = try Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(arena, &.{ root, "beni.json" }), arena, .limited(64 * 1024));
    const manifest = try std.json.parseFromSliceLeaky(struct {
        lists: ?[]const u8 = null,
        platforms: []const []const u8 = &.{},
    }, arena, bytes, .{ .ignore_unknown_fields = true });
    if (manifest.lists) |l| return std.mem.eql(u8, l, "in-place");
    for (manifest.platforms) |dep| {
        if (try chainLists(arena, dep, root, depth + 1)) |found| return found;
    }
    return null;
}

/// Write into `w` the copying twin of the shipped platform `name`
/// (`ownership-checker.md` §28.10, amended 2026-12-10): a copy of
/// `platforms/<name>/` whose manifest has no `"lists"` key, so that its
/// chain does not enforce and its lowering copies every list and record it
/// writes. It is made from the platform as this checkout has it and never
/// kept, so it cannot drift from it. The answer is the `--platform`
/// spelling, a directory of the project. A platform whose manifest has no
/// `"lists"` key, or a twin whose chain still edits in place, is an error:
/// the twin would not be the copying build the checks rest on.
fn writeCopyingTwin(arena: std.mem.Allocator, w: *World, name: []const u8) ![]const u8 {
    const shipped = try std.fs.path.join(arena, &.{ "platforms", name });
    const dest = try std.fmt.allocPrint(arena, "_copying/{s}", .{name});
    try w.copyTreeInto(shipped, dest, null);
    const bytes = try Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(arena, &.{ shipped, "beni.json" }), arena, .limited(64 * 1024));
    var manifest = try std.json.parseFromSliceLeaky(std.json.Value, arena, bytes, .{});
    if (manifest != .object or !manifest.object.orderedRemove("lists")) {
        std.debug.print("platforms/{s}/beni.json has no \"lists\" key, so it has no copying twin\n", .{name});
        return error.NoCopyingTwin;
    }
    const twin = try std.json.Stringify.valueAlloc(arena, manifest, .{ .whitespace = .indent_2 });
    try w.write(try std.fs.path.join(arena, &.{ dest, "beni.json" }), twin);
    const deps = try std.json.parseFromSliceLeaky(struct { platforms: []const []const u8 = &.{} }, arena, twin, .{ .ignore_unknown_fields = true });
    for (deps.platforms) |dep| if (try chainInPlace(arena, dep)) {
        std.debug.print("the copying twin of {s} layers on {s}, which edits lists in place\n", .{ name, dep });
        return error.NoCopyingTwin;
    };
    return dest;
}

/// The platform an enforcing `build/bad/` project's `_expected.copying`
/// names for its copying build, or null when it has none
/// (`ownership-checker.md` §28.10, amended 2026-12-10): its first word that
/// is not on a `#` line. The other lines say why the copying twin cannot
/// build the program. Without the file the copying build is the twin.
fn copyingPlatform(arena: std.mem.Allocator, fixture: Fixture) !?[]const u8 {
    const text = Io.Dir.cwd().readFileAlloc(testing.io, try fixtureGoldenPath(arena, fixture, "copying"), arena, .limited(4096)) catch |err| switch (err) {
        error.FileNotFound => return null,
        else => return err,
    };
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |line| {
        const t = std.mem.trim(u8, line, " \t\r");
        if (t.len == 0 or t[0] == '#') continue;
        return t;
    }
    std.debug.print("{s}/{s}/_expected.copying names no platform: give the copying build's platform on a line that is not a # line\n", .{ fixture.dir, fixture.name });
    return error.EmptyCopyingFile;
}

/// Whether the platform chain `spelling` names `browser` or `browser-tea`
/// anywhere, as `chainLists` walks it: the two platforms #966 retires, and
/// every test platform layered on either (`tests/platforms/oracle`; `gpu`
/// was until A10 of `plans/966-port.md` re-based it on `browser-inline`).
/// A platform is named by its spelling or by the `name` of its manifest, so
/// a chain written as a path to `platforms/browser` is found too. A manifest
/// that cannot be read is an error, never a platform that names neither.
/// The test-only oracle platform (`docs/design/browser-reference.md`), which
/// only the compiler `BENI_REFERENCE_EXE` names carries.
const reference_platform = "browser-reference";
/// Its directory, where `chainLists` reads its manifest.
const reference_platform_dir = "tests/platforms/reference";

/// The compiler that carries `browser-reference` (`BENI_REFERENCE_EXE`),
/// which the build hands the corpus walker.
fn referenceCompiler(arena: std.mem.Allocator) ![]const u8 {
    const exe = std.testing.environ.getAlloc(arena, "BENI_REFERENCE_EXE") catch return error.NoReferenceCompiler;
    if (exe.len == 0) return error.NoReferenceCompiler;
    return try Io.Dir.cwd().realPathFileAlloc(testing.io, exe, arena);
}

fn chainNamesOld(arena: std.mem.Allocator, spelling: []const u8, from: ?[]const u8, depth: u32) !bool {
    if (depth > 32) return error.PlatformChainTooDeep;
    if (std.mem.eql(u8, spelling, "browser") or std.mem.eql(u8, spelling, "browser-tea")) return true;
    if (std.mem.eql(u8, spelling, reference_platform)) return false;
    const shipped = try std.fs.path.join(arena, &.{ "platforms", spelling });
    const embedded = std.mem.indexOfScalar(u8, spelling, '/') == null and
        if (Io.Dir.cwd().statFile(testing.io, try std.fs.path.join(arena, &.{ shipped, "beni.json" }), .{})) |_| true else |_| false;
    const root = if (embedded) shipped else if (from) |f| try std.fs.path.join(arena, &.{ f, spelling }) else spelling;
    const path = try std.fs.path.join(arena, &.{ root, "beni.json" });
    const bytes = Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(64 * 1024)) catch |err| {
        std.debug.print("the port ledger cannot read the platform manifest {s}: {t}\n", .{ path, err });
        return err;
    };
    const manifest = std.json.parseFromSliceLeaky(struct {
        name: []const u8 = "",
        platforms: []const []const u8 = &.{},
    }, arena, bytes, .{ .ignore_unknown_fields = true }) catch |err| {
        std.debug.print("the port ledger cannot parse the platform manifest {s}: {t}\n", .{ path, err });
        return err;
    };
    if (std.mem.eql(u8, manifest.name, "browser") or std.mem.eql(u8, manifest.name, "browser-tea")) return true;
    for (manifest.platforms) |dep| {
        if (try chainNamesOld(arena, dep, root, depth + 1)) return true;
    }
    return false;
}

/// The registries that name an old platform in their rows, which no fixture
/// walk finds: `plans/966-port.md` §2.3, keyed as the ledger keys them.
const port_registries = [_][]const u8{
    "corpus/ownership/trusted-surface.txt",
    "corpus/ownership/p-sync.txt",
    "corpus/ownership/word-bodies.txt",
    "blackbox/ownership-v2-known.txt",
};

/// A fixture's key in the ledger: its path from the directory above the
/// corpus root, its `.beni` left off.
fn portKey(arena: std.mem.Allocator, cfg: *const Config, fixture: Fixture) ![]const u8 {
    const path = try std.fs.path.join(arena, &.{ fixture.dir, fixture.name });
    const stem = if (std.mem.endsWith(u8, path, ".beni")) path[0 .. path.len - ".beni".len] else path;
    const parent = std.fs.path.dirname(cfg.root) orelse ".";
    return stem[@min(stem.len, parent.len + 1)..];
}

/// Whether the `.platform` file text of an ownership fixture has a token
/// whose platform names an old one: tokens are split as the walker splits
/// them, and a token's `+everywhere` is not part of the platform.
fn platformFileNamesOld(arena: std.mem.Allocator, text: []const u8) !bool {
    var tokens = std.mem.tokenizeAny(u8, text, " \t\r\n");
    while (tokens.next()) |token| {
        const spelling = token[0 .. std.mem.indexOfScalar(u8, token, '+') orelse token.len];
        if (spelling.len != 0 and try chainNamesOld(arena, spelling, null, 0)) return true;
    }
    return false;
}

/// Whether `fixture` is built for, or layered on, `browser` or `browser-tea`:
/// the platform its directory names, its own `platform/`, an ownership
/// fixture's `.platform` file. A `writes/` fixture is read on
/// `browser-inline` since C4 (`writeSets`).
fn namesOldPlatform(arena: std.mem.Allocator, kind: Kind, fixture: Fixture) !bool {
    if (fixture.platform) |p| {
        if (p.len != 0 and try chainNamesOld(arena, p, null, 0)) return true;
    }
    if (fixture.project) {
        const own = try std.fs.path.join(arena, &.{ fixture.dir, fixture.name, "platform" });
        // A project with no `platform/` is built for the kind's own.
        if (Io.Dir.cwd().statFile(testing.io, own, .{})) |_| {
            if (try chainNamesOld(arena, own, null, 0)) return true;
        } else |_| {}
    }
    // A `build/bad/` project's copying build that names one
    // (`_expected.copying`).
    if (kind == .build_bad) if (try copyingPlatform(arena, fixture)) |named| {
        if (try chainNamesOld(arena, named, null, 0)) return true;
    };
    if (kind == .ownership) {
        const text = Io.Dir.cwd().readFileAlloc(testing.io, try fixtureGoldenPath(arena, fixture, "platform"), arena, .limited(4096)) catch |err| switch (err) {
            error.FileNotFound => return false,
            else => return err,
        };
        if (try platformFileNamesOld(arena, text)) return true;
    }
    return false;
}

/// Whether a build diagnostic golden names an old platform in its text: it
/// tells a developer to build for `browser-tea` (F0 changes it).
/// `Browser.Worker` is no longer one: since A9 it is a module of
/// `browser-base` (`workers.md` §1, amended 2026-12-10).
fn diagNamesOld(text: []const u8) bool {
    return std.mem.indexOf(u8, text, "browser-tea") != null;
}

/// `tests/pending/`'s fixtures that name an old platform, appended by key:
/// every ownership fixture, file or project, read on one, and every
/// `build/` diagnostic golden that names one in its text.
fn pendingPortItems(arena: std.mem.Allocator, parent: []const u8, items: *std.ArrayList([]const u8)) !void {
    const ownership_path = try std.fs.path.join(arena, &.{ parent, "pending", "ownership" });
    if (Io.Dir.cwd().openDir(testing.io, ownership_path, .{ .iterate = true })) |opened| {
        var dir = opened;
        defer dir.close(testing.io);
        var it = dir.iterate();
        while (try it.next(testing.io)) |entry| {
            const project = entry.kind == .directory;
            if (!project and !(entry.kind == .file and std.mem.endsWith(u8, entry.name, ".beni"))) continue;
            const fixture: Fixture = .{ .dir = ownership_path, .name = try arena.dupe(u8, entry.name), .core = false, .project = project };
            if (!try namesOldPlatform(arena, .ownership, fixture)) continue;
            const stem = if (project) entry.name else entry.name[0 .. entry.name.len - ".beni".len];
            try items.append(arena, try std.fmt.allocPrint(arena, "pending/ownership/{s}", .{stem}));
        }
    } else |_| {}
    const build_path = try std.fs.path.join(arena, &.{ parent, "pending", "build" });
    if (Io.Dir.cwd().openDir(testing.io, build_path, .{ .iterate = true })) |opened| {
        var dir = opened;
        defer dir.close(testing.io);
        var walk_it = try dir.walk(arena);
        while (try walk_it.next(testing.io)) |entry| {
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.path, ".diag")) continue;
            const text = try dir.readFileAlloc(testing.io, entry.path, arena, .limited(world.max_stream_bytes));
            if (!diagNamesOld(text)) continue;
            // `<fixture>/_expected.diag` (a project) or `<fixture>.diag`.
            const without = entry.path[0 .. entry.path.len - ".diag".len];
            const stem = if (std.mem.endsWith(u8, without, "/_expected")) without[0 .. without.len - "/_expected".len] else without;
            try items.append(arena, try std.fmt.allocPrint(arena, "pending/build/{s}", .{stem}));
        }
    } else |_| {}
}

/// The port ledger (`plans/966-port.md` §4, C0; `port_ledger.zig`): every
/// page of `browser/tea/` and `browser/dom/` and every fixture or registry
/// that names `browser` or `browser-tea` has a line in
/// `browser/ported.txt`, and every line is well formed. Under a root that
/// is not the default one the check runs only where a ledger exists.
fn portLedger(arena: std.mem.Allocator, cfg: *const Config) !void {
    if (cfg.mode != .strict) return;
    const ledger_path = try std.fs.path.join(arena, &.{ cfg.root, "browser", "ported.txt" });
    const ledger = Io.Dir.cwd().readFileAlloc(testing.io, ledger_path, arena, .limited(4 * 1024 * 1024)) catch |err| switch (err) {
        error.FileNotFound => {
            if (!cfg.is_default_root) return;
            std.debug.print("{s} must exist: one line for each page and fixture that names an old platform (tests/corpus/README.md, *The port ledger*)\n", .{ledger_path});
            return error.PortLedgerMissing;
        },
        else => return err,
    };
    const plan_path = envOr(arena, "BENI_PORT_PLAN") orelse "plans/966-port.md";
    const plan = Io.Dir.cwd().readFileAlloc(testing.io, plan_path, arena, .limited(4 * 1024 * 1024)) catch |err| {
        std.debug.print("the port ledger needs the plan it names its slices from, {s}: {t}\n", .{ plan_path, err });
        return error.PortPlanMissing;
    };
    const parent = std.fs.path.dirname(cfg.root) orelse ".";

    var items: std.ArrayList([]const u8) = .empty;
    for (std.enums.values(Kind)) |kind| {
        for (try collectFixtures(arena, cfg, kind)) |fixture| {
            // A page's value-fuzz case is the same page.
            if (fixture.values or fixture.release_case) continue;
            var old = try namesOldPlatform(arena, kind, fixture);
            // `build/bad/` goldens that name an old platform in their text.
            if (!old and kind == .build_bad) {
                const diag = Io.Dir.cwd().readFileAlloc(testing.io, try fixtureGoldenPath(arena, fixture, "diag"), arena, .limited(world.max_stream_bytes)) catch "";
                old = diagNamesOld(diag);
            }
            if (old) try items.append(arena, try portKey(arena, cfg, fixture));
        }
    }
    for (port_registries) |key| {
        const path = try std.fs.path.join(arena, &.{ parent, key });
        if (Io.Dir.cwd().statFile(testing.io, path, .{})) |_| try items.append(arena, key) else |_| {}
    }
    // `tests/pending/` and `tests/oracle/dom/`, beside the root.
    try pendingPortItems(arena, parent, &items);
    const oracle_path = try std.fs.path.join(arena, &.{ parent, "oracle", "dom" });
    if (Io.Dir.cwd().openDir(testing.io, oracle_path, .{ .iterate = true })) |opened| {
        var dir = opened;
        defer dir.close(testing.io);
        var it = dir.iterate();
        while (try it.next(testing.io)) |entry| {
            if (entry.kind == .directory) try items.append(arena, try std.fmt.allocPrint(arena, "oracle/dom/{s}", .{entry.name}));
        }
    } else |_| {}

    const problems = try port_ledger.verify(arena, testing.io, .{
        .ledger_path = ledger_path,
        .ledger = ledger,
        .plan = plan,
        .parent = parent,
        .repo = std.fs.path.dirname(std.fs.path.dirname(plan_path) orelse ".") orelse ".",
        .items = items.items,
    });
    if (problems != 0) {
        std.debug.print("port ledger: {d} problem{s}\n", .{ problems, if (problems == 1) "" else "s" });
        return error.PortLedgerFailed;
    }
}

/// Whether `text` is in the path of any fixture of any kind under the root.
fn anyFixtureMatches(arena: std.mem.Allocator, cfg: *const Config, text: []const u8) !bool {
    for (std.enums.values(Kind)) |kind| {
        for (try fixturesOf(arena, cfg, kind)) |fixture| {
            if (try fixture.matches(arena, text)) return true;
        }
    }
    return false;
}

/// Every fixture of `kind` under the root, in the order the walker runs
/// them. A run-hash record file anywhere the collection walks, or the old
/// index beside the root, fails it before any program runs, every one of
/// them named (`isRecordFile`).
fn fixturesOf(arena: std.mem.Allocator, cfg: *const Config, kind: Kind) ![]const Fixture {
    record_files = 0;
    try reportIndex(arena, cfg.root);
    const fixtures = try collectFixtures(arena, cfg, kind);
    if (record_files != 0) {
        std.debug.print("{d} stale run-hash file{s} left in the corpus (`git ls-files '*run-hash' '*.value-fuzz' tests/blackbox/run-hashes.txt` lists them): delete every one\n", .{ record_files, if (record_files == 1) "" else "s" });
        return error.RecordFileInCorpus;
    }
    return fixtures;
}

fn collectFixtures(arena: std.mem.Allocator, cfg: *const Config, kind: Kind) ![]const Fixture {
    const kind_dir = try std.fs.path.join(arena, &.{ cfg.root, kind.sub() });
    const core_dir = try std.fs.path.join(arena, &.{ kind_dir, "core" });
    var fixtures: std.ArrayList(Fixture) = .empty;
    // Under a root that is not the default one, a kind that does not exist
    // there is simply not part of it: `tests/pending/` holds only the kinds
    // its red fixtures need (`plans/checker-rewrite.md` §2.1).
    try collect(arena, kind_dir, false, cfg.is_default_root, &fixtures, kind.hasProjects());
    // Projects under `core/` too, and for the same reason they exist above
    // it: a fixture about what one module may say to ANOTHER cannot be one
    // file, and `--core` is what lets a fixture write `foreign` at all
    // (`boundary.md` §2). Without this a two-module `--core` fixture could
    // not exist, and the one that wanted to be one carried an unrelated
    // `foreign_outside_platform` in its golden.
    try collect(arena, core_dir, true, false, &fixtures, kind.hasProjects());
    // Dedicated module workers are exercised on a test-only platform.
    if (kind == .build_bad or kind == .check_good) {
        const worker_dir = try std.fs.path.join(arena, &.{ kind_dir, "dedicated" });
        const start = fixtures.items.len;
        try collect(arena, worker_dir, false, false, &fixtures, true);
        const worker_platform = if (fixtures.items.len == start) "" else try Io.Dir.cwd().realPathFileAlloc(testing.io, "tests/platforms/worker", arena);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = worker_platform;
        }
    }
    if (kind == .browser) {
        const worker_dir = try std.fs.path.join(arena, &.{ kind_dir, "dedicated" });
        const start = fixtures.items.len;
        try collect(arena, worker_dir, false, false, &fixtures, true);
        const worker_platform = if (fixtures.items.len == start) "" else try Io.Dir.cwd().realPathFileAlloc(testing.io, "tests/platforms/worker", arena);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = worker_platform;
        }
    }
    // `browser/gpu/`: the WebGPU pages (docs/design/webgpu.md §10), built for
    // the `gpu-test` platform (`tests/platforms/gpu`): a fake host in the
    // gates and under `test-browser`, Chrome's own under `test-webgpu`.
    if (kind == .browser) {
        const gpu_dir = try std.fs.path.join(arena, &.{ kind_dir, "gpu" });
        const start = fixtures.items.len;
        try collect(arena, gpu_dir, false, false, &fixtures, true);
        const gpu_platform = if (fixtures.items.len == start) "" else try Io.Dir.cwd().realPathFileAlloc(testing.io, browser.gpu_platform_path, arena);
        for (fixtures.items[start..]) |*fixture| fixture.platform = gpu_platform;
    }
    if (kind == .browser or kind == .build_bad) {
        const managed_dir = try std.fs.path.join(arena, &.{ kind_dir, "managed" });
        const start = fixtures.items.len;
        try collect(arena, managed_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = "browser";
        }
    }
    if (kind == .emit) {
        for ([_]bool{ false, true }) |release| {
            const worker_dir = try std.fs.path.join(arena, &.{ kind_dir, if (release) "release/dedicated" else "dedicated" });
            const start = fixtures.items.len;
            try collect(arena, worker_dir, false, false, &fixtures, true);
            const worker_platform = if (fixtures.items.len == start) "" else try Io.Dir.cwd().realPathFileAlloc(testing.io, "tests/platforms/worker", arena);
            for (fixtures.items[start..]) |*fixture| {
                fixture.platform = worker_platform;
                fixture.app = true;
                fixture.release = release;
            }
        }
    }
    // `repkeys/inline/`: release applications built for `browser-inline`,
    // whose lifted pieces are where a lifted arm's parameter takes its
    // local's key.
    if (kind == .repkeys) {
        const inline_dir = try std.fs.path.join(arena, &.{ kind_dir, "inline" });
        const start = fixtures.items.len;
        try collect(arena, inline_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = "browser-inline";
    }
    // `markup/`: the fixtures that write markup, checked against the `html`
    // platform's vocabulary (`checker-v2.md` §25), which a module sees only
    // under `--platform`. The same mechanism as `core/`, for the check kinds.
    if (kind == .check_good or kind == .check_bad or kind == .dispatch) {
        const markup_dir = try std.fs.path.join(arena, &.{ kind_dir, "markup" });
        const start = fixtures.items.len;
        try collect(arena, markup_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.markup = true;
    }
    // `emit/app/`: the goldens whose claim IS what elimination removes
    // (`backend.md` §9, §12). Everything else under `emit/` is built with
    // `--library`, so a golden is a claim about the shape of a declaration
    // and not about whether the fixture's own `main` happens to call it;
    // these are the application builds that `--library` would hide. It
    // takes PROJECTS as well as files, because "a module vanishes" needs a
    // second module to vanish.
    if (kind == .emit) {
        const app_dir = try std.fs.path.join(arena, &.{ kind_dir, "app" });
        const start = fixtures.items.len;
        try collect(arena, app_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.app = true;

        // `emit/release/`: the same mechanism a third time (`backend.md`
        // §9's *Testing*, §12). These keep `--library` and gain
        // `--release`, so a golden here is a shape claim about names,
        // whitespace and inlining — the things `run/` cannot observe
        // because they do not change what a program prints.
        const release_dir = try std.fs.path.join(arena, &.{ kind_dir, "release" });
        const release_start = fixtures.items.len;
        try collect(arena, release_dir, false, false, &fixtures, true);
        for (fixtures.items[release_start..]) |*fixture| fixture.release = true;
        // `emit/release/core/`: the same again with `--core`, for the shapes
        // of code only core and platforms may write (`Js`), under the
        // release optimiser.
        const release_core = try std.fs.path.join(arena, &.{ kind_dir, "release", "core" });
        const release_core_start = fixtures.items.len;
        try collect(arena, release_core, true, false, &fixtures, true);
        for (fixtures.items[release_core_start..]) |*fixture| fixture.release = true;

        // `emit/release/app/`: release APPLICATIONS, which are one
        // scope-hoisted file (`backend.md` §9, *One scope-hoisted file under
        // `--release`*). The golden is that file, `_main.mjs`, whole: the
        // claim is the order the pieces are joined in and the names they
        // are given in one scope, which only the whole file shows.
        const release_app = try std.fs.path.join(arena, &.{ kind_dir, "release", "app" });
        const release_app_start = fixtures.items.len;
        try collect(arena, release_app, false, false, &fixtures, true);
        for (fixtures.items[release_app_start..]) |*fixture| {
            fixture.app = true;
            fixture.release = true;
        }
    }
    // `dom/`: the fixtures built for the `browser` platform, whose markup
    // the `dom` lowering compiles (`backend.md` §15.10) — `emit/dom/` and
    // `emit/release/dom/` for its shapes, `browser/dom/` for its pages.
    if (kind == .emit or kind == .browser) {
        const dom_dir = try std.fs.path.join(arena, &.{ kind_dir, "dom" });
        const start = fixtures.items.len;
        try collect(arena, dom_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = "browser";
        if (kind == .emit) {
            const release_dom = try std.fs.path.join(arena, &.{ kind_dir, "release", "dom" });
            const release_start = fixtures.items.len;
            try collect(arena, release_dom, false, false, &fixtures, false);
            for (fixtures.items[release_start..]) |*fixture| {
                fixture.platform = "browser";
                fixture.release = true;
            }
        }
    }
    // `browser/tea/`: pages built for `browser-tea`, whose programs are
    // The Elm Architecture written in beni over `browser`'s `Program`.
    if (kind == .browser) {
        const tea_dir = try std.fs.path.join(arena, &.{ kind_dir, "tea" });
        const start = fixtures.items.len;
        try collect(arena, tea_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = "browser-tea";
        try fuzzCases(arena, cfg, tea_dir, &fixtures, start, false);
    }
    // `workers/`: each project is two cases, the development build and the
    // release build, each run under Miniflare once (`Fixture.release_case`).
    if (kind == .workers) {
        const end = fixtures.items.len;
        for (0..end) |i| {
            var release = fixtures.items[i];
            release.release_case = true;
            try fixtures.append(arena, release);
        }
    }
    // `inline/`: built for `browser-inline`, whose `inline` lowering
    // compiles a program whole with no task kernel (`browser-inline.md`) —
    // `emit/inline/` and `emit/release/inline/` application builds, their
    // goldens in tea-inline's shape, `build/bad/inline/` projects for what
    // it refuses, `browser/inline/` pages.
    if (kind == .emit) {
        const inline_dir = try std.fs.path.join(arena, &.{ kind_dir, "inline" });
        const start = fixtures.items.len;
        try collect(arena, inline_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = "browser-inline";
            fixture.app = true;
        }
        const release_inline = try std.fs.path.join(arena, &.{ kind_dir, "release", "inline" });
        const release_start = fixtures.items.len;
        try collect(arena, release_inline, false, false, &fixtures, true);
        for (fixtures.items[release_start..]) |*fixture| {
            fixture.platform = "browser-inline";
            fixture.app = true;
            fixture.release = true;
        }
        // `emit/prerender/` and `emit/release/prerender/`: the same, each a
        // program whose `main` says `Browser.prerender` — the client of a
        // prerendering build, whose mount takes the page over (`prerender.md` §6).
        for ([_]bool{ false, true }) |release| {
            const prerender_dir = try std.fs.path.join(arena, if (release) &.{ kind_dir, "release", "prerender" } else &.{ kind_dir, "prerender" });
            const prerender_start = fixtures.items.len;
            try collect(arena, prerender_dir, false, false, &fixtures, true);
            for (fixtures.items[prerender_start..]) |*fixture| {
                fixture.platform = "browser-inline";
                fixture.app = true;
                fixture.release = release;
                fixture.prerender = true;
            }
        }
    }
    // `build/bad-release/inline/`: applications for `browser-inline` that a
    // release build refuses after the write-set pass has run.
    if (kind == .build_bad_release) {
        const inline_dir = try std.fs.path.join(arena, &.{ kind_dir, "inline" });
        const start = fixtures.items.len;
        try collect(arena, inline_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = "browser-inline";
    }
    if (kind == .build_bad or kind == .check_bad or kind == .browser) {
        const inline_dir = try std.fs.path.join(arena, &.{ kind_dir, "inline" });
        const start = fixtures.items.len;
        try collect(arena, inline_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = "browser-inline";
        // A `browser/inline/` page is fuzzed as a `browser/tea/` one is
        // (`browser-inline.md` §8.3, amended 2026-12-10).
        if (kind == .browser) try fuzzCases(arena, cfg, inline_dir, &fixtures, start, true);
    }
    // `browser/reference/`: pages of the test-only oracle platform
    // (`browser-reference.md` §9), built by the compiler that carries it and
    // read against the normative sections, not against `browser-inline`.
    if (kind == .browser) {
        const reference_dir = try std.fs.path.join(arena, &.{ kind_dir, "reference" });
        const start = fixtures.items.len;
        try collect(arena, reference_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = reference_platform;
    }
    // `build/bad/tea/`: refusals of a program built for `browser-tea` itself,
    // so that what its re-exports hide is what is tested.
    if (kind == .build_bad) {
        const tea_dir = try std.fs.path.join(arena, &.{ kind_dir, "tea" });
        const start = fixtures.items.len;
        try collect(arena, tea_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = "browser-tea";
    }
    // `prerender/`: projects built for `browser-inline` whose `main` says
    // `Browser.prerender` (`prerender.md` §7.2) — `browser/prerender/`
    // pages, whose pages are goldens and whose steps run on the
    // page the build wrote, and `build/bad/prerender/` refusals.
    if (kind == .build_bad or kind == .browser) {
        const prerender_dir = try std.fs.path.join(arena, &.{ kind_dir, "prerender" });
        const start = fixtures.items.len;
        try collect(arena, prerender_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = "browser-inline";
            fixture.prerender = true;
        }
    }
    // `emit/release/tea/`: release applications built for `browser-tea`,
    // their golden `_main.mjs` whole — what a page of The Elm Architecture
    // ships once its program, `Tea` and the `browser` layer are one file
    // (`backend.md` §9): which arms of a platform module the optimiser
    // folds away, and which tags stay integers.
    if (kind == .emit) {
        const tea_dir = try std.fs.path.join(arena, &.{ kind_dir, "release", "tea" });
        const start = fixtures.items.len;
        try collect(arena, tea_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = "browser-tea";
            fixture.app = true;
            fixture.release = true;
        }
    }
    // `build/bad/everywhere/`: projects built for `browser-inline`'s copying
    // twin with the hidden `--ownership-everywhere` (`ownership-checker.md`
    // §30.7), so the ownership checker enforces on a chain that edits no
    // list in place: its refusals, apart from any whole-program lowering's
    // (§28.10, amended 2026-12-10). A project with a `platform/` of its own
    // is built on that, as every `build/bad/` project is.
    if (kind == .build_bad) {
        const everywhere_dir = try std.fs.path.join(arena, &.{ kind_dir, "everywhere" });
        const start = fixtures.items.len;
        try collect(arena, everywhere_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = "browser-inline";
            fixture.everywhere = true;
            fixture.copying = true;
        }
    }
    // `build/bad/workers/`: projects built for `cloudflare`, whose refusals
    // are that platform's own marks — an object's `tick` that may wait
    // (`boundary.md` §9.12 (e.5)); the `workers/` kind cannot hold a build
    // that fails.
    if (kind == .build_bad) {
        const workers_dir = try std.fs.path.join(arena, &.{ kind_dir, "workers" });
        const start = fixtures.items.len;
        try collect(arena, workers_dir, false, false, &fixtures, true);
        for (fixtures.items[start..]) |*fixture| fixture.platform = "cloudflare";
    }
    // `emit/release/split/`: release applications built for `browser`,
    // whose markup runtime is a beni module and a hand-written file together
    // (`boundary.md` §9.2, *A runtime module*), their golden the one file
    // whole: what a page ships once the program and the runtime are
    // specialised together (`backend.md` §9).
    if (kind == .emit) {
        const split_dir = try std.fs.path.join(arena, &.{ kind_dir, "release", "split" });
        const start = fixtures.items.len;
        try collect(arena, split_dir, false, false, &fixtures, false);
        for (fixtures.items[start..]) |*fixture| {
            fixture.platform = "browser";
            fixture.app = true;
            fixture.release = true;
        }
    }
    // An ownership fixture beside a `.platform` file is a case per platform
    // it names (`Fixture.token`), each guarded on its own: every dump
    // re-checks core from source (`ownership-checker.md` §16.9), so a
    // fixture's cost grows with the platforms it is read on.
    if (kind == .ownership) {
        var expanded: std.ArrayList(Fixture) = .empty;
        for (fixtures.items) |fixture| {
            const text = Io.Dir.cwd().readFileAlloc(testing.io, try fixtureGoldenPath(arena, fixture, "platform"), arena, .limited(4096)) catch |err| switch (err) {
                error.FileNotFound => {
                    try expanded.append(arena, fixture);
                    continue;
                },
                else => return err,
            };
            var names = std.mem.tokenizeAny(u8, text, " \t\r\n");
            var any = false;
            while (names.next()) |name| {
                any = true;
                var one = fixture;
                one.token = name;
                one.label = try std.fmt.allocPrint(arena, " [{s}]", .{name});
                try expanded.append(arena, one);
            }
            // An empty `.platform` is one case, which reports it.
            if (!any) try expanded.append(arena, fixture);
        }
        return expanded.items;
    }
    // `test-webgpu` runs the WebGPU pages alone: `browser/gpu/`, and each
    // `browser/prerender/` project that holds `_expected.webgpu` (its
    // reason), a `browser-inline` page whose GPU work needs a real adapter
    // (`browser-capability-base.md` §6).
    if (cfg.webgpu) {
        var kept: std.ArrayList(Fixture) = .empty;
        for (fixtures.items) |fixture| {
            const prerendered = std.mem.endsWith(u8, fixture.dir, "/prerender") and blk: {
                const marker = try fixtureGoldenPath(arena, fixture, "webgpu");
                Io.Dir.cwd().access(testing.io, marker, .{}) catch break :blk false;
                break :blk true;
            };
            if (std.mem.endsWith(u8, fixture.dir, "/gpu") or prerendered) try kept.append(arena, fixture);
        }
        return kept.items;
    }
    return fixtures.items;
}

/// One kind's fixtures, pulled by the workers of `walk` from one counter.
const Walker = struct {
    kind: Kind,
    cfg: *const Config,
    fixtures: []const Fixture,
    bless: bool,
    bless_only: ?[]const u8,
    next: std.atomic.Value(usize) = .init(0),
    failures: std.atomic.Value(usize) = .init(0),
    /// A worker that could not run a case at all (out of memory, a world
    /// it could not create): the kind fails whatever the cases said.
    fatal: std.atomic.Value(bool) = .init(false),
    fn work(wk: *Walker, io: std.Io) void {
        wk.cases(io) catch |err| {
            std.debug.print("corpus worker: {t}\n", .{err});
            wk.fatal.store(true, .monotonic);
        };
    }

    fn cases(wk: *Walker, io: std.Io) !void {
        const gpa = testing.allocator;
        var arena_state: std.heap.ArenaAllocator = .init(gpa);
        defer arena_state.deinit();
        const arena = arena_state.allocator();
        var w = try World.init(gpa, io);
        defer w.deinit();
        while (true) {
            const i = wk.next.fetchAdd(1, .monotonic);
            if (i >= wk.fixtures.len) return;
            const fixture = wk.fixtures[i];
            const path = try std.fs.path.join(arena, &.{ fixture.dir, fixture.name });
            const bless_this = wk.bless and (wk.bless_only == null or std.mem.indexOf(u8, path, wk.bless_only.?) != null);
            const case: Case = .{ .arena = arena, .w = &w, .kind = wk.kind, .fixture = fixture, .bless = bless_this, .cfg = wk.cfg };
            // Timing (`tests/timing.zig`): the case's own record, and its
            // name on every child it spawns.
            const timed: ?[2]std.Io.Timestamp = if (world.timing.enabled()) .{ world.timing.now(), world.timing.threadCpu() } else null;
            // Keyed by case, not by fixture: a page's value fuzz and an ownership
            // fixture's token cases each have a record of their own.
            const case_name = try std.fmt.allocPrint(arena, "{s}{s}", .{ path, fixture.suffix() });
            var guard: @import("root").HangGuard = .{};
            try guard.start(case_name);
            defer guard.finish();
            world.timing.current_fixture = case_name;
            defer {
                world.timing.current_fixture = "";
                if (timed) |t| world.timing.write(.{ .fixture = .{
                    .@"test" = world.timing.current_test,
                    .kind = @tagName(wk.kind),
                    .path = case_name,
                    .wall_us = world.timing.sinceUs(t[0]),
                    .thread_cpu_us = world.timing.durationUs(t[1].durationTo(world.timing.threadCpu())),
                } });
            }
            switch (wk.cfg.mode) {
                .strict => {
                    case.run() catch |err| {
                        std.debug.print("FAIL {s}/{s}{s}: {t}\n", .{ fixture.dir, fixture.name, fixture.suffix(), err });
                        _ = wk.failures.fetchAdd(1, .monotonic);
                    };
                },
                .pending => if (!try case.pending(path)) {
                    _ = wk.failures.fetchAdd(1, .monotonic);
                },
            }
        }
    }
};

/// How this run of the walker behaves, read once per kind from the
/// environment (`plans/checker-rewrite.md` §2.4). Every variable defaults to
/// the corpus's own strict behaviour, and an EMPTY value counts as unset:
/// `build.zig` pins them on every run (the defaults for `test-blackbox`), so a
/// variable exported in a shell cannot change what a gate means (S11).
const Config = struct {
    /// `BENI_CORPUS_ROOT`, default `tests/corpus`.
    root: []const u8,
    is_default_root: bool,
    mode: Mode,
    /// `BENI_CASE_TIMEOUT_MS`: the bound on one compiler run. Pending mode
    /// defaults to 20 s so a hang is a fast RED(timeout).
    timeout_ms: i64,
    /// `BENI_PENDING_VERBOSE`: keep each failing case's full detail in
    /// pending mode, where by default only its one-line reason
    /// is printed.
    verbose: bool,
    /// `BENI_CORPUS_PART`: the one part (`corpus_parts.zig`) this process
    /// runs, or null for every part. `test-blackbox` runs each part in its
    /// own process, in parallel.
    part: ?Part,
    /// `BENI_NO_V2_PARITY` (`zig build -Dno-v2-parity`): no v1/v2 parity net, so a
    /// mutant is judged by what a fixture says and not by v1 (`test-own2-mutations`).
    no_parity: bool = false,
    /// `BENI_CORPUS_EXCEPT` (`zig build -Dcorpus-except=<a,b>`): fixtures left out.
    except: ?[]const u8 = null,
    /// `BENI_CORPUS_ONLY` (`zig build -Dcorpus=<text>`): run only the
    /// fixtures whose repo-relative path contains the text, or every
    /// fixture when null. Strict and pending mode alike.
    only: ?[]const u8,
    /// `tests/pending/RED` (§2.4 rule (d)): the recorded red signature of
    /// each fixture, pending mode only.
    red: []const world.pending.RedLine,
    /// `BENI_RUN_HASH_REPORT`: the directory this process writes its
    /// run counts into (`RunCounts.report`), or null for none.
    report_dir: ?[]const u8,
    /// `BENI_BROWSER=chrome`: the Chrome every `browser/` page runs in
    /// (`browser.findChrome`), or null for happy-dom.
    chrome: ?[]const u8,
    /// `BENI_BROWSER=webgpu` (`zig build test-webgpu`): Chrome with a real
    /// WebGPU adapter, running the `browser/gpu/` pages alone against the
    /// native host (`browser.webgpu`).
    webgpu: bool = false,
    /// `BENI_FUZZ_SEEDS` (`1,2,…`) and `BENI_FUZZ_STEPS`: a longer page
    /// fuzz than the gates' (`browser.gate_seeds`, `browser.gate_steps`),
    /// for `zig build fuzz`; such a run is never skipped for a record.
    fuzz_seeds: ?[]const u8 = null,
    fuzz_steps: ?u32 = null,
    /// `BENI_IN_PLACE`: the differential passes every `run/` fixture and
    /// every `browser/inline/` page gets, whatever its tokens say; those
    /// the ownership checker refuses under the pass's flags are skipped.
    /// `all` (`zig build test-records-in-place`): the three passes a
    /// `.in-place` fixture has, records written in place
    /// (`ownership-checker.md` §31.12 slice 3). `lists`
    /// (`zig build test-lists-in-place`): the pass a `.sanitize-lists`
    /// fixture has, under the list sanitiser (`ownership-v2.md` §7.3);
    /// `lists-v2` (`zig build test-lists-in-place-v2`) its v2 twin.
    in_place: InPlace = .none,

    const InPlace = enum { none, records, lists, lists_v2, lists_v3 };

    const Mode = enum {
        /// Unset: every fixture must pass (today's behaviour).
        strict,
        /// `pending`: every fixture is reported RED or GREEN, and the step
        /// fails only for rules (a), (b) and (d).
        pending,
    };

    fn read(arena: std.mem.Allocator) !Config {
        const root = envOr(arena, "BENI_CORPUS_ROOT") orelse default_root;
        const mode_text = envOr(arena, "BENI_CORPUS_MODE");
        const mode: Mode = if (mode_text == null)
            .strict
        else if (std.mem.eql(u8, mode_text.?, "pending"))
            .pending
        else {
            std.debug.print("BENI_CORPUS_MODE must be `pending` (or unset), not `{s}`\n", .{mode_text.?});
            return error.BadCorpusMode;
        };
        const timeout_ms: i64 = if (envOr(arena, "BENI_CASE_TIMEOUT_MS")) |text|
            std.fmt.parseInt(i64, text, 10) catch {
                std.debug.print("BENI_CASE_TIMEOUT_MS must be a number of milliseconds, not `{s}`\n", .{text});
                return error.BadCaseTimeout;
            }
        else if (mode == .pending) 20_000 else world.default_timeout_ms;
        const part: ?Part = if (envOr(arena, "BENI_CORPUS_PART")) |text|
            std.meta.stringToEnum(Part, text) orelse {
                std.debug.print("BENI_CORPUS_PART must name a part of tests/blackbox/corpus_parts.zig, not `{s}`\n", .{text});
                return error.BadCorpusPart;
            }
        else
            null;
        // A pending `run/` fixture's red signature names the pass that failed
        // FIRST (`dev: …` before `release: …`), so a process that ran one
        // pass could record another signature than the whole fixture has.
        // Pending mode runs whole fixtures, in one process.
        if (part != null and mode == .pending) {
            std.debug.print("BENI_CORPUS_PART is refused in pending mode: rule (d) compares whole fixtures\n", .{});
            return error.BadCorpusPart;
        }
        const chrome: ?[]const u8 = if (envOr(arena, "BENI_BROWSER")) |text| chrome: {
            if (!std.mem.eql(u8, text, "chrome") and !std.mem.eql(u8, text, "webgpu")) {
                std.debug.print("BENI_BROWSER must be `chrome` or `webgpu` (or unset), not `{s}`\n", .{text});
                return error.BadBrowser;
            }
            if (mode == .pending) {
                std.debug.print("BENI_BROWSER=chrome is not a pending run\n", .{});
                return error.BadBrowser;
            }
            break :chrome browser.findChrome(arena, testing.io) orelse {
                std.debug.print(
                    "BENI_BROWSER=chrome needs Chrome: `nix develop .#browser` puts Chromium on PATH, or set BENI_CHROME (`-Dchrome=`) to one\n",
                    .{},
                );
                return error.ChromeNotFound;
            };
        } else null;
        const fuzz_steps: ?u32 = if (envOr(arena, "BENI_FUZZ_STEPS")) |text|
            std.fmt.parseUnsigned(u32, text, 10) catch {
                std.debug.print("BENI_FUZZ_STEPS must be a number of steps, not `{s}`\n", .{text});
                return error.BadFuzzSteps;
            }
        else
            null;
        const in_place: InPlace = if (envOr(arena, "BENI_IN_PLACE")) |text| blk: {
            if (std.mem.eql(u8, text, "all")) break :blk .records;
            if (std.mem.eql(u8, text, "lists")) break :blk .lists;
            if (std.mem.eql(u8, text, "lists-v2")) break :blk .lists_v2;
            std.debug.print("BENI_IN_PLACE must be `all`, `lists` or `lists-v2` (or unset), not `{s}`\n", .{text});
            return error.BadInPlace;
        } else .none;
        var cfg: Config = .{
            .fuzz_seeds = envOr(arena, "BENI_FUZZ_SEEDS"),
            .in_place = in_place,
            .fuzz_steps = fuzz_steps,
            .chrome = chrome,
            .webgpu = if (envOr(arena, "BENI_BROWSER")) |text| std.mem.eql(u8, text, "webgpu") else false,
            .report_dir = envOr(arena, "BENI_RUN_HASH_REPORT"),
            .root = std.mem.trimEnd(u8, root, "/"),
            .part = part,
            .only = envOr(arena, "BENI_CORPUS_ONLY"),
            .no_parity = envOr(arena, "BENI_NO_V2_PARITY") != null,
            .except = envOr(arena, "BENI_CORPUS_EXCEPT"),
            .is_default_root = std.mem.eql(u8, std.mem.trimEnd(u8, root, "/"), default_root),
            .mode = mode,
            .timeout_ms = timeout_ms,
            .verbose = envOr(arena, "BENI_PENDING_VERBOSE") != null,
            .red = &.{},
        };
        if (mode == .pending) cfg.red = try world.pending.readRed(arena, testing.io, cfg.root);
        return cfg;
    }

    /// The signature `RED` records for `repo_path`, or null.
    fn redSignature(cfg: *const Config, repo_path: []const u8) ?[]const u8 {
        for (cfg.red) |line| {
            if (std.mem.eql(u8, line.path, repo_path)) return line.signature;
        }
        return null;
    }

    /// Whether the v1/v2 parity net runs (ownership-v2.md §7.2): on the
    /// repository's own corpus, whose roots the known list names, and never
    /// in pending mode. A harness test's corpus in a temporary root is about
    /// the harness, not about either checker.
    fn v2Net(cfg: *const Config) bool {
        return cfg.mode != .pending and std.mem.eql(u8, cfg.root, default_root) and !cfg.no_parity;
    }

    /// Whether this process runs `part`.
    fn runs(cfg: *const Config, part: Part) bool {
        return cfg.part == null or cfg.part.? == part;
    }
};

/// An environment variable, or null when it is unset or empty.
fn envOr(arena: std.mem.Allocator, name: []const u8) ?[]const u8 {
    const value = testing.environ.getAlloc(arena, name) catch return null;
    return if (value.len == 0) null else value;
}

/// What this process's program runs did with the run-hash cache, summed
/// over every worker.
const RunCounts = struct {
    /// Not run: the cache held the digest.
    skipped: std.atomic.Value(u32) = .init(0),
    /// Run under Node, because it did not.
    stale: std.atomic.Value(u32) = .init(0),

    fn add(counter: *std.atomic.Value(u32)) void {
        _ = counter.fetchAdd(1, .monotonic);
    }

    /// Write `<dir>/<part>.txt` (`all.txt` without a part), one
    /// `<counter> <value>` line each, for `tests/run_hash_summary.zig`.
    fn report(counts: *const RunCounts, arena: std.mem.Allocator, dir: []const u8, part: ?Part) !void {
        const io = testing.io;
        try Io.Dir.cwd().createDirPath(io, dir);
        const path = try std.fmt.allocPrint(arena, "{s}/{s}.txt", .{ dir, if (part) |p| @tagName(p) else "all" });
        const text = try std.fmt.allocPrint(arena, "skipped {d}\nstale {d}\n", .{
            counts.skipped.load(.monotonic),
            counts.stale.load(.monotonic),
        });
        try Io.Dir.cwd().writeFile(io, .{ .sub_path = path, .data = text });
    }
};
var run_counts: RunCounts = .{};

/// Pending mode prints one line per fixture and keep the detail
/// of each failure to themselves, so `Case` writes its detail through
/// `detail` and records a one-line reason through `because`.
var quiet: bool = false;
threadlocal var reason_buf: [480]u8 = undefined;
threadlocal var reason_len: usize = 0;
/// Owns the text `expectExit` summarises; failures only, never freed.
threadlocal var scratch: std.heap.ArenaAllocator = .init(std.heap.page_allocator);

fn detail(comptime fmt: []const u8, args: anytype) void {
    if (quiet) return;
    std.debug.print(fmt, args);
}

/// Record why the current case failed, if nothing more specific has.
fn because(comptime fmt: []const u8, args: anytype) void {
    if (reason_len != 0) return;
    const text = std.fmt.bufPrint(&reason_buf, fmt, args) catch blk: {
        const dots = "…";
        @memcpy(reason_buf[reason_buf.len - dots.len ..], dots);
        break :blk reason_buf[0..];
    };
    reason_len = text.len;
}

fn reasonFor(err: anyerror, cfg: *const Config) []const u8 {
    if (err == error.CompilerTimeout) {
        return std.fmt.bufPrint(&reason_buf, "timeout after {d} ms", .{cfg.timeout_ms}) catch "timeout";
    }
    if (reason_len != 0) return reason_buf[0..reason_len];
    return @errorName(err);
}

/// The RED SIGNATURE of a failing case (`plans/checker-rewrite.md` §2.4
/// rule (d), S13): what the compiler and the program did, in a form
/// `tests/pending/RED` records per fixture, so pending mode can tell a
/// fixture that is red for its bug from one that has drifted into being red
/// for another reason — a typo, a malformed program, a different bug.
///
///   timeout                              the compiler did not finish
///   crash=<signal>                       the compiler died of a signal
///   exit=<n> codes=<code>×<k>,…          the compiler exited n; every code
///                                        it reported, sorted, with its count
///                                        (`codes=none` when there were none)
///   … why=<code|count|position|message|diag|stdout>
///                                        a bad fixture whose compiler exited
///                                        as expected: WHICH part of its
///                                        `.codes` (or `.diag`) disagreed —
///                                        the codes, their number, their
///                                        positions or their text
///   <pass>: …                            a `run/` fixture: `dev` or
///                                        `release`, the pass that failed
///   exit=0 program-exit=<n>              the emitted program exited n
///   exit=0 stdout-differs                it printed something else
///   exit=0 <ext>-differs                 a whole golden (`iface`, `ast`, …)
///
/// The `why=` suffix refines S13's signature for `.codes` fixtures: without
/// it a fixture red for its message and the same fixture red for a typo in
/// a line number would sign the same.
threadlocal var class_buf: [256]u8 = undefined;
threadlocal var class_len: usize = 0;

/// Record the failure's signature, if nothing has yet: the FIRST failure of
/// a case is the one it stops on.
fn classify(comptime fmt: []const u8, args: anytype) void {
    if (class_len != 0) return;
    const text = std.fmt.bufPrint(&class_buf, fmt, args) catch return;
    class_len = text.len;
}

fn classFor(err: anyerror) []const u8 {
    if (err == error.CompilerTimeout) return "timeout";
    if (class_len != 0) return class_buf[0..class_len];
    return @errorName(err);
}

/// `exit=<n> codes=<code>×<count>,…` for a finished compiler run (the codes
/// sorted by name, `none` when there are none, `unparsed` when stderr is
/// not a JSON diagnostic list), or `crash=<signal>`. The whole multiset and
/// not only the first code: a second bug, or a typo that
/// adds one more diagnostic behind the first, changes the signature.
fn failSignature(arena: std.mem.Allocator, r: world.Result) []const u8 {
    return switch (r.term) {
        .exited => |n| std.fmt.allocPrint(arena, "exit={d} codes={s}", .{ n, codeCounts(arena, r.stderr) }) catch "exit",
        .signal => |sig| std.fmt.allocPrint(arena, "crash={t}", .{sig}) catch "crash",
        else => "crash=unknown",
    };
}

fn codeCounts(arena: std.mem.Allocator, stderr: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, stderr, " \r\n");
    if (trimmed.len == 0) return "none";
    const diags = std.json.parseFromSliceLeaky([]diagnostic.Diagnostic, arena, trimmed, .{}) catch return "unparsed";
    if (diags.len == 0) return "none";
    var names: std.ArrayList([]const u8) = .empty;
    for (diags) |d| names.append(arena, @tagName(d.code)) catch return "unparsed";
    std.mem.sort([]const u8, names.items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lessThan);
    var out: std.ArrayList(u8) = .empty;
    var i: usize = 0;
    while (i < names.items.len) {
        var j = i;
        while (j < names.items.len and std.mem.eql(u8, names.items[j], names.items[i])) j += 1;
        if (i != 0) out.append(arena, ',') catch return "unparsed";
        out.print(arena, "{s}×{d}", .{ names.items[i], j - i }) catch return "unparsed";
        i = j;
    }
    return out.items;
}

/// Every `.html` file below `dir`, by its path with `/` between segments,
/// sorted: the pages of a prerendered build (`prerender.md` §7.4).
fn htmlPages(arena: std.mem.Allocator, io: Io, dir: Io.Dir) ![]const []const u8 {
    var pages: std.ArrayList([]const u8) = .empty;
    var walker = try dir.walk(arena);
    defer walker.deinit();
    while (try walker.next(io)) |entry| {
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".html")) continue;
        const rel = try arena.dupe(u8, entry.path);
        std.mem.replaceScalar(u8, rel, '\\', '/');
        try pages.append(arena, rel);
    }
    std.mem.sort([]const u8, pages.items, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lessThan);
    return pages.items;
}

/// A stderr stream in a few words: the codes and start positions of a JSON
/// diagnostic list, the titles of a rendered one, or its first line.
fn summarize(arena: std.mem.Allocator, stderr: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, stderr, " \r\n");
    if (trimmed.len == 0) return "(no stderr)";
    var out: std.ArrayList(u8) = .empty;
    if (trimmed[0] == '[') {
        if (std.json.parseFromSliceLeaky([]diagnostic.Diagnostic, arena, trimmed, .{})) |diags| {
            for (diags, 0..) |d, i| {
                if (i != 0) out.appendSlice(arena, ", ") catch return trimmed;
                out.print(arena, "{t} {d}:{d}", .{ d.code, d.span.start.line, d.span.start.col }) catch return trimmed;
            }
            return out.items;
        } else |_| {}
    }
    // The rendered form: every `-- TITLE ----- file` header.
    var lines = std.mem.splitScalar(u8, trimmed, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "-- ")) continue;
        const end = std.mem.indexOf(u8, line, " --") orelse line.len;
        if (out.items.len != 0) out.appendSlice(arena, ", ") catch return trimmed;
        out.appendSlice(arena, line[3..end]) catch return trimmed;
    }
    if (out.items.len != 0) return out.items;
    // A JavaScript error: its `SomethingError: …` line, else the first line.
    var js = std.mem.splitScalar(u8, trimmed, '\n');
    while (js.next()) |line| {
        if (std.mem.indexOf(u8, line, "Error") != null and std.mem.indexOf(u8, line, "    at ") == null) return line;
    }
    return trimmed[0 .. std.mem.indexOfScalar(u8, trimmed, '\n') orelse trimmed.len];
}

/// The first diagnostic's message, first line only: what a pending-mode RED
/// line adds to `summarize`'s codes, so a failed build says WHY without a
/// re-run by hand. Empty when there is none.
fn messageHead(arena: std.mem.Allocator, stderr: []const u8) []const u8 {
    const trimmed = std.mem.trim(u8, stderr, " \r\n");
    if (trimmed.len != 0 and trimmed[0] == '[') {
        if (std.json.parseFromSliceLeaky([]diagnostic.Diagnostic, arena, trimmed, .{})) |diags| {
            if (diags.len == 0) return "";
            const m = diags[0].message;
            return m[0 .. std.mem.indexOfScalar(u8, m, '\n') orelse m.len];
        } else |_| {}
    }
    // The rendered form: the first non-blank line after the first header.
    var lines = std.mem.splitScalar(u8, trimmed, '\n');
    while (lines.next()) |line| {
        if (!std.mem.startsWith(u8, line, "-- ")) continue;
        while (lines.next()) |next| {
            const t = std.mem.trim(u8, next, " \r");
            if (t.len != 0) return t;
        }
    }
    return "";
}

/// A stream on one line: newlines as ` | `, capped.
fn oneLine(arena: std.mem.Allocator, text: []const u8) []const u8 {
    const t = std.mem.trimEnd(u8, text, "\n");
    const capped = t[0..@min(t.len, 160)];
    const out = std.mem.replaceOwned(u8, arena, capped, "\n", " | ") catch return capped;
    return out;
}

/// One fixture under a corpus directory: a `.beni` file, or — for the
/// `check` kinds — a directory that is a whole project.
const Fixture = struct {
    dir: []const u8,
    name: []const u8,
    /// Under `<kind>/core/`: run with `--core`.
    core: bool,
    /// `name` is a directory holding a multi-module project (checker.md §3).
    project: bool = false,
    /// Under `emit/app/`: built as an APPLICATION, rooted at `main`, so the
    /// golden can be a claim about what elimination removes (backend.md
    /// §9). Everything else under `emit/` gets `--library`.
    app: bool = false,
    /// Under `emit/release/`: `--release` is added to the argv, so the
    /// golden is a shape claim about §9's release optimiser.
    release: bool = false,
    /// Under `<kind>/markup/`: `--platform=html` is added to the argv, so
    /// the fixture's markup is typed against the HTML vocabulary.
    markup: bool = false,
    /// The embedded platform the fixture is built for, when its directory
    /// names one: `browser` under `emit/dom/`, `emit/release/dom/` or
    /// `browser/dom/`, whose `dom` lowering compiles the markup, and
    /// `browser-tea` under `browser/tea/` and `emit/release/tea/`, the same
    /// lowering beneath The Elm Architecture.
    platform: ?[]const u8 = null,
    /// A `browser/tea/` or `browser/inline/` page (`fuzzCases`): its page
    /// case fuzzes its development build against its release build
    /// (`fuzzPair`).
    fuzzed: bool = false,
    /// A fuzzed page's second case, unless `no-value-fuzz.txt` beside it
    /// names it (`no_value_fuzz`): its page fuzz alone, with
    /// messages as values (`browser-direct.md` §8.3, amended for S2). The
    /// two `--fuzz` builds, the message types dump and the fuzz are a case
    /// of their own, guarded on their own, so that no page's value fuzz
    /// waits for the sweep; the first case builds and runs the pages.
    values: bool = false,
    /// A `browser/inline/` page's value-fuzz case that also plays the page
    /// on `browser-reference` (`browser-reference.md` §7): the patterns of
    /// the log lines not compared, from its `no-oracle.txt` lines. Null for
    /// every other case and for a page `no-oracle.txt` leaves out.
    oracle: ?[]const []const u8 = null,
    /// A `browser/inline/` page that `no-value-fuzz.txt` names: its case
    /// is the run against `browser-reference` alone, with no messages as
    /// values (`browser-reference.md` §8: "a case of its own for the
    /// oracle").
    oracle_only: bool = false,
    /// Under `build/bad/everywhere/`: built with the hidden
    /// `--ownership-everywhere`, so the ownership checker enforces on a
    /// platform that edits no list in place (`ownership-checker.md` §30.7).
    everywhere: bool = false,
    /// Under `build/bad/everywhere/`: built on the copying twin of
    /// `platform` (`writeCopyingTwin`), that platform with no `"lists"` key,
    /// so that nothing is edited in place unless a flag says so
    /// (`ownership-checker.md` §28.10, amended 2026-12-10).
    copying: bool = false,
    /// Under `browser/prerender/` and `build/bad/prerender/`: a program that
    /// prerenders, built for `browser-inline` (`prerender.md` §7.2, §11),
    /// with a `PATH` that finds the suite's `node`.
    prerender: bool = false,
    /// A `workers/` fixture's second case: its `--release` build, run under
    /// Miniflare as the first case runs the development build. Two cases,
    /// each starting Miniflare once (`boundary.md` §9.12 (k)); the per-test
    /// budget that first set the split is gone (#744), the split stays as
    /// the kind's shape. Each case has a digest of its own.
    release_case: bool = false,
    /// An ownership fixture's case for one token of its `.platform` file,
    /// which alone it checks and dumps; null for a fixture without one.
    token: ?[]const u8 = null,
    /// What a report adds after the path for a token's case: ` [<token>]`.
    label: []const u8 = "",

    /// What a report names the case by after its path: which of a page's
    /// two cases failed, or which platform an ownership case read.
    fn suffix(fixture: Fixture) []const u8 {
        return if (fixture.oracle_only) " [oracle]" else if (fixture.values) " [value fuzz]" else if (fixture.release_case) " [release]" else fixture.label;
    }

    /// Whether `text` is in the fixture's repo-relative path, the path
    /// `BENI_CORPUS_ONLY` and `BENI_BLESS_ONLY` are matched against.
    fn matches(fixture: Fixture, arena: std.mem.Allocator, text: []const u8) !bool {
        const path = try std.fs.path.join(arena, &.{ fixture.dir, fixture.name });
        return std.mem.indexOf(u8, path, text) != null;
    }
};

/// Append the `.beni` files directly under `dir`, sorted by name — plus,
/// for a kind that has them, the project subdirectories.
fn collect(arena: std.mem.Allocator, dir_path: []const u8, core: bool, required: bool, out: *std.ArrayList(Fixture), projects: bool) !void {
    const io = testing.io;
    var dir = Io.Dir.cwd().openDir(io, dir_path, .{ .iterate = true }) catch |err| {
        if (!required and err == error.FileNotFound) return;
        std.debug.print("corpus directory {s} must exist: {t}\n", .{ dir_path, err });
        return err;
    };
    defer dir.close(io);

    const start = out.items.len;
    var it = dir.iterate();
    while (try it.next(io)) |entry| {
        if (entry.kind == .directory and projects and !std.mem.eql(u8, entry.name, "core") and !std.mem.eql(u8, entry.name, "gpu") and !std.mem.eql(u8, entry.name, "markup") and !std.mem.eql(u8, entry.name, "dom") and !std.mem.eql(u8, entry.name, "tea") and !std.mem.eql(u8, entry.name, "app") and !std.mem.eql(u8, entry.name, "split") and !std.mem.eql(u8, entry.name, "inline") and !std.mem.eql(u8, entry.name, "everywhere") and !std.mem.eql(u8, entry.name, "workers") and !std.mem.eql(u8, entry.name, "managed") and !std.mem.eql(u8, entry.name, "dedicated") and !std.mem.eql(u8, entry.name, "prerender") and !std.mem.eql(u8, entry.name, "reference")) {
            try refuseRecordsIn(try std.fs.path.join(arena, &.{ dir_path, entry.name }));
            try out.append(arena, .{ .dir = dir_path, .name = try arena.dupe(u8, entry.name), .core = core, .project = true });
            continue;
        }
        if (entry.kind == .file and isRecordFile(entry.name)) {
            reportRecord(dir_path, entry.name);
            continue;
        }
        if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
        try out.append(arena, .{ .dir = dir_path, .name = try arena.dupe(u8, entry.name), .core = core });
    }
    std.mem.sort(Fixture, out.items[start..], {}, struct {
        fn lessThan(_: void, a: Fixture, b: Fixture) bool {
            return std.mem.lessThan(u8, a.name, b.name);
        }
    }.lessThan);
}

/// Whether `name` is a run-hash record file — `<fixture>.run-hash`,
/// `.release-run-hash` or `.fuzz-run-hash` (`_expected.…` in a project) —
/// or a `.value-fuzz` marker. The records left git for the run-hash cache
/// (#881, `run_hash.zig`); one that comes back — a pull request from
/// before the change, a rebase that kept a modified record — would be
/// ignored by every reader, and a `browser/tea` page's `.fuzz-run-hash`,
/// once its opt-in to the value fuzz, would say nothing of whether the
/// page is excluded now. The marker was the opt-in between 2026-10-23 and
/// 2026-10-28 (`no_value_fuzz`), and is as dead. So the walk refuses every
/// one of them, by name, with the fix (`fixturesOf`).
fn isRecordFile(name: []const u8) bool {
    return std.mem.endsWith(u8, name, ".run-hash") or std.mem.endsWith(u8, name, "-run-hash") or std.mem.endsWith(u8, name, ".value-fuzz");
}

/// The record files, markers and the index `fixturesOf`'s collection found
/// so far: each is named as it is met, and the count fails the collection
/// at its end, so one walk names every one a rebase left.
var record_files: usize = 0;

fn reportRecord(dir_path: []const u8, name: []const u8) void {
    if (std.mem.endsWith(u8, name, ".value-fuzz")) {
        std.debug.print(
            "{s}/{s}: a value-fuzz marker; every browser/tea page is a value-fuzz case now (the owner, 2026-10-28, #881): delete it, and to exclude the page name it with its reason in `no-value-fuzz.txt` beside the pages\n",
            .{ dir_path, name },
        );
    } else {
        const fuzz = std.mem.endsWith(u8, name, ".fuzz-run-hash");
        std.debug.print(
            "{s}/{s}: a run-hash record file; the records left git for the run-hash cache (#881): delete it{s}\n",
            .{ dir_path, name, if (fuzz) ", and the page's value fuzz needs no opt-in now (to exclude it, name it with its reason in `no-value-fuzz.txt` beside the pages)" else "" },
        );
    }
    record_files += 1;
}

/// The pages under `dir`, `fixtures.items[start..]`, made fuzz cases
/// (browser-direct.md §8.3, `browser-inline.md` §8.3, amended
/// 2026-12-10): each page case fuzzes its development build against its
/// release build on view and host events (`Fixture.fuzzed`), and every
/// page is a value-fuzz case of its own as well (`Fixture.values`): the
/// same pair, both with `--fuzz`, messages as values. `no-fuzz.txt` under
/// `dir` names the pages that are neither, and `no-value-fuzz.txt` those
/// that are only the first, each with its reason; both fail closed: a
/// line that names no page is stale and fails the walk. Chrome has no
/// value-fuzz cases: the fuzz runs under happy-dom in the gates alone (the
/// owner, 2026-11-09, #2340).
///
/// With `oracle` (`browser/inline/`), each value-fuzz case also plays the
/// page on `browser-reference` (`Fixture.oracle`) unless `no-oracle.txt`
/// leaves it out. A page with no value-fuzz case gets a case of its own
/// for the run (`Fixture.oracle_only`, §8); a page in `no-fuzz.txt` is
/// out for the reason given there, so a line that names one is stale
/// (`browser-reference.md` §7.5, §8).
fn fuzzCases(arena: std.mem.Allocator, cfg: *const Config, dir: []const u8, fixtures: *std.ArrayList(Fixture), start: usize, oracle: bool) !void {
    const end = fixtures.items.len;
    var unfuzzed = try exclusions(arena, dir, no_fuzz);
    for (fixtures.items[start..end]) |*fixture| fixture.fuzzed = !unfuzzed.use(pageKey(fixture.*));
    try unfuzzed.checkUsed(dir);
    if (cfg.mode != .strict or cfg.chrome != null) return;
    var excluded = try exclusions(arena, dir, no_value_fuzz);
    var unchecked: OracleExcluded = if (oracle) try oracleExclusions(arena, dir) else .{ .path = "", .entries = &.{} };
    for (start..end) |i| {
        const fixture = fixtures.items[i];
        const page = pageKey(fixture);
        const no_values = excluded.use(page);
        if (!fixture.fuzzed) continue;
        const out_of_oracle = oracle and unchecked.out(page);
        if (no_values and (!oracle or out_of_oracle)) continue;
        var values = fixture;
        values.values = true;
        values.oracle_only = no_values;
        if (oracle and !out_of_oracle) values.oracle = try unchecked.patterns(arena, page);
        try fixtures.append(arena, values);
    }
    try excluded.checkUsed(dir);
    if (oracle) try unchecked.checkUsed(dir);
}

/// `no-oracle.txt`'s lines (`no_oracle`): a page left out of the run, or a
/// pattern of its log lines not compared.
const OracleExcluded = struct {
    path: []const u8,
    entries: []Entry,

    const Entry = struct { page: []const u8, line: usize, log: ?[]const u8, used: bool = false };

    /// Whether `page` is out of the run. Every line naming it is used.
    fn out(e: *OracleExcluded, page: []const u8) bool {
        var whole = false;
        for (e.entries) |*entry| if (std.mem.eql(u8, entry.page, page)) {
            entry.used = true;
            if (entry.log == null) whole = true;
        };
        return whole;
    }

    /// The log patterns of `page`, a page in the run.
    fn patterns(e: OracleExcluded, arena: std.mem.Allocator, page: []const u8) ![]const []const u8 {
        var found: std.ArrayList([]const u8) = .empty;
        for (e.entries) |entry| if (std.mem.eql(u8, entry.page, page)) if (entry.log) |p| try found.append(arena, p);
        return found.items;
    }

    /// A line that names no page the run would play is stale: a page of
    /// `no-fuzz.txt` is out already, and a line naming no page would excuse
    /// a page that comes back under that name without a look at it.
    fn checkUsed(e: OracleExcluded, dir: []const u8) !void {
        var stale = false;
        for (e.entries) |entry| if (!entry.used) {
            std.debug.print("{s}:{d}: `{s}` names no page of browser/{s} that the run against browser-reference would play: delete the line\n", .{ e.path, entry.line, entry.page, std.fs.path.basename(dir) });
            stale = true;
        };
        if (stale) return error.StaleOracleExclusion;
    }
};

/// `no-oracle.txt` under `dir`: `<page>: <reason>` or `<page> (log
/// <pattern>): <reason>` per line, `#` a comment. A line with no page or
/// no reason, or whose pattern does not begin with `^`, fails the walk
/// (`browser-reference.md` §7.5).
fn oracleExclusions(arena: std.mem.Allocator, dir: []const u8) !OracleExcluded {
    const path = try std.fs.path.join(arena, &.{ dir, no_oracle });
    const text = Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(1 << 20)) catch |err| switch (err) {
        error.FileNotFound => "",
        else => return err,
    };
    var entries: std.ArrayList(OracleExcluded.Entry) = .empty;
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        n += 1;
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        var page: []const u8 = "";
        var log: ?[]const u8 = null;
        var reason: []const u8 = "";
        const opens = " (log ";
        if (std.mem.indexOf(u8, line, opens)) |at| {
            // The pattern ends at the `)` that closes `(log`: its own groups
            // are balanced, and a `\` escapes the character after it.
            var depth: usize = 0;
            var i = at + opens.len;
            const closes: ?usize = while (i < line.len) : (i += 1) switch (line[i]) {
                '\\' => i += 1,
                '(' => depth += 1,
                ')' => if (depth == 0) break i else {
                    depth -= 1;
                },
                else => {},
            } else null;
            if (closes) |c| if (std.mem.startsWith(u8, line[c..], "): ")) {
                page = line[0..at];
                log = line[at + opens.len .. c];
                reason = std.mem.trim(u8, line[c + 3 ..], " \t");
            };
        } else if (std.mem.indexOfScalar(u8, line, ':')) |colon| {
            page = std.mem.trim(u8, line[0..colon], " \t");
            reason = std.mem.trim(u8, line[colon + 1 ..], " \t");
        }
        const anchored = if (log) |p| p.len > 1 and p[0] == '^' else true;
        if (page.len == 0 or reason.len == 0 or std.mem.indexOfAny(u8, page, " \t") != null or !anchored) {
            std.debug.print("{s}:{d}: `{s}`: a line is `<page>: <reason>` or `<page> (log ^<pattern>): <reason>`, and the reason names a decision, a section or an issue\n", .{ path, n, line });
            return error.MalformedOracleExclusion;
        }
        try entries.append(arena, .{ .page = page, .line = n, .log = log });
    }
    return .{ .path = path, .entries = entries.items };
}

/// The pages `no-value-fuzz.txt` excludes from the value fuzz
/// (`no_value_fuzz`), each line's page and whether a page of the walk
/// took it.
const Excluded = struct {
    path: []const u8,
    entries: []Entry,

    const Entry = struct { page: []const u8, line: usize, used: bool = false };

    fn use(e: *Excluded, page: []const u8) bool {
        for (e.entries) |*entry| if (std.mem.eql(u8, entry.page, page)) {
            entry.used = true;
            return true;
        };
        return false;
    }

    /// A line that names no page is stale: it would excuse a page that
    /// comes back under that name without a look at it.
    fn checkUsed(e: Excluded, dir: []const u8) !void {
        var stale = false;
        for (e.entries) |entry| if (!entry.used) {
            std.debug.print("{s}:{d}: `{s}` names no page of browser/{s}: delete the line\n", .{ e.path, entry.line, entry.page, std.fs.path.basename(dir) });
            stale = true;
        };
        if (stale) return error.StaleValueFuzzExclusion;
    }
};

/// The list `name` under `dir` (`no_value_fuzz`, `no_fuzz`), or no exclusion when there is
/// none: `<page>: <reason>` per line, `#` a comment. A line without a
/// page or without a reason fails the walk.
fn exclusions(arena: std.mem.Allocator, dir: []const u8, name: []const u8) !Excluded {
    const path = try std.fs.path.join(arena, &.{ dir, name });
    const text = Io.Dir.cwd().readFileAlloc(testing.io, path, arena, .limited(1 << 20)) catch |err| switch (err) {
        error.FileNotFound => "",
        else => return err,
    };
    var entries: std.ArrayList(Excluded.Entry) = .empty;
    var n: usize = 0;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        n += 1;
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        const colon = std.mem.indexOfScalar(u8, line, ':') orelse 0;
        const page = std.mem.trim(u8, line[0..colon], " \t");
        const reason = if (colon == 0) "" else std.mem.trim(u8, line[colon + 1 ..], " \t");
        if (page.len == 0 or reason.len == 0) {
            std.debug.print("{s}:{d}: `{s}`: a line is `<page>: <reason>`, and the reason says why the page cannot be fuzzed\n", .{ path, n, line });
            return error.MalformedValueFuzzExclusion;
        }
        try entries.append(arena, .{ .page = page, .line = n });
    }
    return .{ .path = path, .entries = entries.items };
}

/// A page's name in `no-value-fuzz.txt`: the file's stem, or the project's
/// directory.
fn pageKey(fixture: Fixture) []const u8 {
    return if (fixture.project) fixture.name else fixture.name[0 .. fixture.name.len - ".beni".len];
}

/// `reportRecord` for the files directly under a project directory, where
/// a project's records were.
fn refuseRecordsIn(project_path: []const u8) !void {
    const io = testing.io;
    var dir = Io.Dir.cwd().openDir(io, project_path, .{ .iterate = true }) catch return;
    defer dir.close(io);
    var it = dir.iterate();
    while (try it.next(io)) |entry| if (entry.kind == .file and isRecordFile(entry.name)) reportRecord(project_path, entry.name);
}

/// The old run-hash index, `tests/blackbox/run-hashes.txt` beside the
/// corpus root, is reported for the same reason as a record file.
fn reportIndex(arena: std.mem.Allocator, root: []const u8) !void {
    const path = try std.fs.path.join(arena, &.{ root, "..", "blackbox", "run-hashes.txt" });
    Io.Dir.cwd().access(testing.io, path, .{}) catch |err| switch (err) {
        error.FileNotFound => return,
        else => return err,
    };
    std.debug.print("{s}: the run-hash index; it left git for the run-hash cache (#881): delete it\n", .{path});
    record_files += 1;
}

/// The `BENI_BLESS_ONLY` substring, if set and non-empty.
fn blessOnly(arena: std.mem.Allocator) ?[]const u8 {
    const value = testing.environ.getAlloc(arena, "BENI_BLESS_ONLY") catch return null;
    return if (value.len == 0) null else value;
}

fn blessing(gpa: std.mem.Allocator) bool {
    const value = testing.environ.getAlloc(gpa, "BENI_WRITE_EXPECTED") catch return false;
    defer gpa.free(value);
    return value.len != 0 and !std.mem.eql(u8, value, "0");
}

const Case = struct {
    arena: std.mem.Allocator,
    w: *World,
    kind: Kind,
    fixture: Fixture,
    bless: bool,
    cfg: *const Config,

    /// Pending mode's verdict on one fixture (`plans/checker-rewrite.md`
    /// §2.4): print RED or GREEN, and return false only when the fixture
    /// breaks a rule — (a) it is malformed, (b) it is GREEN and so must be
    /// promoted, (d) it is red for another reason than `RED` records.
    fn pending(c: Case, path: []const u8) !bool {
        const rel = if (std.mem.startsWith(u8, path, c.cfg.root) and path.len > c.cfg.root.len)
            path[c.cfg.root.len + 1 ..]
        else
            path;

        // Rule (a): a finding named, and exactly the golden its kind needs.
        const ck = c.findingId() catch |err| {
            std.debug.print("PENDING  MALFORMED  {s}: {t} — the first line of a pending fixture (or of the first `.beni` of a project) is `-- CK-NN: <what it proves>`\n", .{ rel, err });
            return false;
        };
        if (c.malformedGolden()) |what| {
            std.debug.print("PENDING  MALFORMED  {s}  {s}  {s}\n", .{ ck, rel, what });
            return false;
        }
        const repo_path = std.mem.trimEnd(u8, path, "/");
        // Rule (d)'s record: the signature `tests/pending/RED` holds for this
        // fixture, so a change cannot drift it from "red for the bug" to "red
        // for a typo" unseen.
        // An ownership case for one platform token is recorded as
        // `<path>#<token>` when its line differs from the fixture's.
        const recorded = if (c.fixture.token) |token|
            c.cfg.redSignature(try std.fmt.allocPrint(c.arena, "{s}#{s}", .{ repo_path, token })) orelse c.cfg.redSignature(repo_path)
        else
            c.cfg.redSignature(repo_path);

        reason_len = 0;
        class_len = 0;
        const verdict: ?[]const u8 = if (c.run()) |_| null else |err| blk: {
            const signature = classFor(err);
            std.debug.print("PENDING  RED    {s}  {s}  [{s}]  {s}\n", .{ ck, rel, signature, reasonFor(err, c.cfg) });
            break :blk signature;
        };
        const green = verdict == null;
        if (green) std.debug.print("PENDING  GREEN  {s}  {s}\n", .{ ck, rel });

        // Rule (a), the record half: red with no `RED` line at all.
        if (verdict) |signature| if (recorded == null) {
            std.debug.print("PENDING  MALFORMED  {s}  {s}  no line in {s}/RED: add `{s} {s}` once the reason is checked against the finding (tests/pending/README.md)\n", .{ ck, rel, c.cfg.root, repo_path, signature });
            return false;
        };
        // Rule (d): red, but not for the recorded reason — a defect of the
        // fixture or a change in the bug. Either way `RED` is updated
        // deliberately, in the same commit, and never silently.
        if (verdict) |signature| if (!std.mem.eql(u8, signature, recorded.?)) {
            std.debug.print("PENDING  RULE (d)  {s}  {s} is red as [{s}], and {s}/RED records [{s}]\n", .{ ck, rel, signature, c.cfg.root, recorded.? });
            return false;
        };
        // Rule (b): fixed on the checker the gates run, so it belongs in the
        // corpus now, where the gates keep it fixed.
        if (green) {
            std.debug.print(
                "PENDING  RULE (b)  {s}  {s} is GREEN: promote it now — `git mv {s} {s}/{s}` (with its goldens), and bless a `.diag` for any `.codes` (plans/checker-rewrite.md §2.6)\n",
                .{ ck, rel, path, default_root, rel },
            );
            return false;
        }
        return true;
    }

    /// The `CK-NN` a pending fixture names on its first line: the fixture's
    /// own, or the alphabetically first `.beni` of a project.
    fn findingId(c: Case) ![]const u8 {
        var file = try c.fixturePath();
        if (c.fixture.project) {
            var dir = try Io.Dir.cwd().openDir(testing.io, file, .{ .iterate = true });
            defer dir.close(testing.io);
            var first: ?[]const u8 = null;
            var it = dir.iterate();
            while (try it.next(testing.io)) |entry| {
                if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
                if (first == null or std.mem.lessThan(u8, entry.name, first.?)) first = try c.arena.dupe(u8, entry.name);
            }
            file = try std.fs.path.join(c.arena, &.{ file, first orelse return error.ProjectHasNoModule });
        }
        const text = try Io.Dir.cwd().readFileAlloc(testing.io, file, c.arena, .limited(world.max_stream_bytes));
        const line = text[0 .. std.mem.indexOfScalar(u8, text, '\n') orelse text.len];
        const prefix = "-- CK-";
        if (!std.mem.startsWith(u8, line, prefix)) return error.NoFindingLine;
        // Two digits or more: finding IDs are never renumbered, and a
        // three-digit one parses like a two-digit one.
        var end = prefix.len;
        while (end < line.len and std.ascii.isDigit(line[end])) end += 1;
        if (end - prefix.len < 2) return error.NoFindingLine;
        if (!std.mem.startsWith(u8, line[end..], ": ")) return error.NoFindingLine;
        return line[3..end];
    }

    /// Why the fixture's goldens are malformed for pending mode, or null.
    fn malformedGolden(c: Case) ?[]const u8 {
        const has_codes = c.goldenExists("codes");
        const ext = c.kind.golden() orelse return if (has_codes) "a `.codes` golden on a kind that runs no `check`" else null;
        // An ownership fixture beside a `.platform` file has one golden per
        // platform it names (`X.browser-inline.ownership`), read where it runs.
        const has_golden = c.goldenExists(ext) or (c.kind == .ownership and c.goldenExists("platform"));
        if (has_codes and !c.kind.takesCodes()) return "a `.codes` golden on a kind whose golden is not a diagnostic list";
        if (has_codes and has_golden) return "both a `.diag` and a `.codes`: keep one";
        if (!has_codes and !has_golden) return "no golden";
        if (has_codes) {
            const text = Io.Dir.cwd().readFileAlloc(testing.io, c.goldenPath("codes") catch return "unreadable .codes", c.arena, .limited(world.max_stream_bytes)) catch return "unreadable .codes";
            _ = parseCodes(c.arena, text) catch |err| return if (err == error.UnknownDiagnosticCode)
                "a `.codes` line names a code that `diagnostic.Code` does not have"
            else
                "a `.codes` line that does not parse: `code [file:]line:col|line:*|* [contains \"…\"|lacks \"…\"]…`";
        }
        return null;
    }

    /// The path the compiler is pointed at: the `.beni` file, or the
    /// project directory.
    fn fixturePath(c: Case) ![]const u8 {
        return std.fs.path.join(c.arena, &.{ c.fixture.dir, c.fixture.name });
    }

    /// `<dir>/<stem>.<ext>` next to the fixture, or
    /// `<dir>/<project>/_expected.<ext>` inside a project (checker.md §3).
    fn goldenPath(c: Case, ext: []const u8) ![]const u8 {
        return fixtureGoldenPath(c.arena, c.fixture, ext);
    }

    fn run(c: Case) !void {
        switch (c.kind) {
            .parse_good => try c.good(),
            .parse_bad => try c.bad(),
            .fmt => try c.format(),
            .bir => try c.lowering(),
            .dispatch => try c.dispatching(),
            .typekeys => try c.typeKeys(),
            .repkeys => try c.repKeys(),
            .writes => try c.writeSets(),
            .ownership => try c.ownershipReport(),
            .check_good => try c.checkGood(),
            .check_bad, .check_args => try c.bad(),
            .check_depth => try c.depth(),
            .build_bad, .build_bad_release => try c.buildBad(),
            .run => try c.runProgram(),
            .browser => try c.runPage(),
            .workers => try c.runWorker(),
            .emit => try c.emitted(),
            .regress => {
                const has_diag = c.goldenExists("diag");
                const has_ast = c.goldenExists("ast");
                if (has_diag) return c.bad();
                if (has_ast) return c.good();
                if (c.bless) return c.good(); // blessing a regress fixture pins it as good
                detail("{s}: a regress fixture needs a .diag or a .ast golden\n", .{c.fixture.name});
                return error.MissingGolden;
            },
        }
    }

    /// Every schema runs compiled (schema.md A.14). The marker also checks
    /// runtime-composed builders: descriptions are metadata, never validators.
    /// Its explanatory text is not a golden and is never blessed.
    fn checkCompiledSchemas(c: Case, out_dir: []const u8) !void {
        if (!c.goldenExists("compiled-schemas")) return;
        const path = try std.fmt.allocPrint(c.arena, "{s}/_core/Schema.mjs", .{out_dir});
        if (!c.w.exists(path)) {
            detail("{s} [{s}]: a .compiled-schemas fixture ships no core/Schema at all\n", .{ c.fixture.name, out_dir });
            because("[{s}] no _core/Schema.mjs in the output", .{out_dir});
            return error.CompiledSchemasNoSchema;
        }
        const text = try c.w.read(path);
        const banned = [_][]const u8{ "const Schema$run = ", "const Schema$box = " };
        for (banned) |b| {
            if (std.mem.indexOf(u8, text, b) == null) continue;
            detail("{s} [{s}]: the build must compile every schema, but ships the interpreter: `{s}` is in _core/Schema.mjs\n", .{ c.fixture.name, out_dir, b });
            because("[{s}] ships the schema interpreter ({s})", .{ out_dir, b });
            return error.ShipsSchemaInterpreter;
        }
    }

    fn goldenExists(c: Case, ext: []const u8) bool {
        const p = c.goldenPath(ext) catch return false;
        Io.Dir.cwd().access(testing.io, p, .{}) catch return false;
        return true;
    }

    /// Whether the diagnostics a build or check of a fixture that must
    /// compile printed, `stderr`, are accounted for. A `warning` is
    /// legitimate output from a program that compiles, so a `run/`,
    /// `emit/`, `browser/` or `writes/` fixture MAY carry a `.diag` golden
    /// and then its warnings are compared with it byte for byte, as a
    /// `check/good` fixture's are — the case it exists for is a fixture that
    /// prepends in a loop on purpose and so meets `prepend_in_loop`
    /// (checker-v2.md §35). Without the golden it must be silent, and a
    /// golden on a silent fixture is refused, so a fixture can neither start
    /// warning unnoticed nor keep a golden that says nothing.
    fn warningsAccounted(c: Case, stderr: []const u8) !bool {
        if (stderr.len == 0) {
            if (c.goldenExists("diag") and !c.bless) {
                detail("{s}: a fixture that compiles silently must not have a .diag golden\n", .{c.fixture.name});
                return error.UnexpectedDiagGolden;
            }
            return true;
        }
        if (!c.goldenExists("diag") and !c.bless) return false;
        try c.expectGolden("diag", stderr);
        return true;
    }

    /// Run the compiler in the repo root (fixtures are referenced by their
    /// repo-relative path, which is also what appears in diagnostics).
    fn compiler(c: Case, args: []const []const u8) !world.Result {
        return c.w.runWith(try c.argv(args), .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = c.cfg.timeout_ms });
    }

    /// Same as `compiler`, in the world's project directory (for files the
    /// case wrote itself).
    fn inProject(c: Case, args: []const []const u8) !world.Result {
        return c.w.runWith(try c.argv(args), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .exe = try c.referenceExe() });
    }

    /// The compiler that carries `tests/platforms/reference`, for a page
    /// built for `browser-reference` (`browser-reference.md` §2), or null
    /// for the compiler under test.
    fn referenceExe(c: Case) !?[]const u8 {
        const p = c.fixture.platform orelse return null;
        if (!std.mem.eql(u8, p, reference_platform)) return null;
        const exe = std.testing.environ.getAlloc(c.arena, "BENI_REFERENCE_EXE") catch return error.NoReferenceCompiler;
        if (exe.len == 0) return error.NoReferenceCompiler;
        return try Io.Dir.cwd().realPathFileAlloc(testing.io, exe, c.arena);
    }

    /// `args`, plus `--core` for a fixture under `core/`, plus `--no-cache`
    /// for the two commands that take it.
    ///
    /// **`--no-cache` is not tidiness, it is the corpus's premise.** The cache
    /// is on by default and these cases run with cwd = the REPO
    /// ROOT, so without the flag every one of ~576 fixtures would share one
    /// `.beni-cache/` that survives between suite runs — and a golden compared
    /// against a run that may have hit an entry written by a different case,
    /// or by yesterday's build, is a golden compared against history. The
    /// cached path is covered where it can be controlled, by `cache_test.zig`
    /// and `cutoff_test.zig`, each on a project of its own with a fresh cache
    /// directory.
    ///
    /// `fmt` and `dump` are left alone: neither takes a cache flag at all
    /// (`frontend.md` §1), so passing one would be `unknown option` and exit 2.
    fn argv(c: Case, args: []const []const u8) ![]const []const u8 {
        var list: std.ArrayList([]const u8) = .empty;
        try list.appendSlice(c.arena, args);
        if (c.fixture.core) try list.append(c.arena, "--core");
        // Enforcement refusals use the same platform as their ownership dump.
        if ((c.kind == .check_bad or c.kind == .check_good) and args.len != 0 and !std.mem.eql(u8, args[0], "fmt")) {
            if (c.fixture.platform) |name| try list.append(c.arena, try std.fmt.allocPrint(c.arena, "--platform={s}", .{name}));
            if (c.goldenExists("ownership-v1")) try list.append(c.arena, "--ownership=v1");
        }
        if (c.fixture.markup and args.len != 0 and !std.mem.eql(u8, args[0], "fmt")) try list.append(c.arena, "--platform=html");
        if (args.len != 0 and (std.mem.eql(u8, args[0], "check") or std.mem.eql(u8, args[0], "build"))) {
            try list.append(c.arena, "--no-cache");
        }
        return list.items;
    }

    fn good(c: Case) !void {
        const r = try c.compiler(&.{ "dump", "--stage=ast", try c.fixturePath() });
        try expectExit(0, r);
        // `dump` exits 0 even with syntax errors (the tree is its product);
        // "parses clean" means no diagnostic at all.
        if (r.stderr.len != 0) {
            detail("{s}: a good fixture must produce no diagnostics\n--- stderr ---\n{s}\n", .{ c.fixture.name, r.stderr });
            because("diagnostics where none are allowed: {s}", .{summarize(c.arena, r.stderr)});
            classify("{s}", .{failSignature(c.arena, r)});
            return error.GoodFixtureHasDiagnostics;
        }
        try c.expectGolden("ast", r.stdout);
        try c.tokens(0);
    }

    /// The optional token golden of a `parse/` fixture: when `X.tokens`
    /// exists, `dump --stage=tokens` must print it exactly. It is how the
    /// lexer's own decisions — which `<` opens markup, where a text run
    /// ends — are pinned where the AST cannot show them. A fixture opts in
    /// by carrying the file; blessing rewrites it. `exit_code` is the one
    /// the dump owes: 1 when the file has diagnostics, as a bad one has.
    fn tokens(c: Case, exit_code: u8) !void {
        if (!c.goldenExists("tokens")) return;
        const r = try c.compiler(&.{ "dump", "--stage=tokens", try c.fixturePath() });
        try expectExit(exit_code, r);
        try c.expectGolden("tokens", r.stdout);
    }

    fn bad(c: Case) !void {
        if (c.goldenExists("codes")) {
            // Keyed on WHERE the fixture is, not on the mode: a `.codes` is a
            // red fixture's stand-in for a `.diag`, and a fixture under the
            // gated corpus must pin the whole diagnostic, whatever mode a hand
            // run happens to use.
            const path = try c.fixturePath();
            if (!std.mem.startsWith(u8, path, pending_root ++ "/")) {
                detail("{s}: a `.codes` golden is accepted only under tests/pending/ (plans/checker-rewrite.md §2.3); bless the full `.diag`\n", .{c.fixture.name});
                because("a `.codes` golden outside tests/pending/", .{});
                return error.CodesOutsidePending;
            }
            return c.badCodes();
        }
        const golden = try c.goldenPath("diag");
        if (!c.goldenExists("diag") and !c.bless) {
            detail("{s}: a bad fixture without {s} is a failure, not a pass; set BENI_WRITE_EXPECTED=1 to create it\n", .{ c.fixture.name, golden });
            return error.MissingDiagGolden;
        }
        const r = try c.compiler(&.{ "check", "--diagnostics=json", try c.fixturePath() });
        try expectExit(1, r);
        c.expectGolden("diag", r.stderr) catch |err| {
            classify("{s} why=diag", .{failSignature(c.arena, r)});
            return err;
        };
        try c.tokens(1);
    }

    /// The pending form of `bad` (`plans/checker-rewrite.md` §2.3): the
    /// `.codes` golden names each diagnostic's code and start, and any
    /// substrings its message must or must not hold. Exit 1, nothing on
    /// stdout, and exactly as many diagnostics as lines, warnings included.
    fn badCodes(c: Case) !void {
        const text = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath("codes"), c.arena, .limited(world.max_stream_bytes));
        const codes = try parseCodes(c.arena, text);
        const wanted = codes;
        const r = try c.compiler(&.{ "check", "--diagnostics=json", try c.fixturePath() });
        const got = summarize(c.arena, r.stderr);
        if (r.exit_code != 1) {
            detail("{s}: expected exit 1, got {d}\n--- stderr ---\n{s}\n", .{ c.fixture.name, r.exit_code, r.stderr });
            because("exit {d}, expected 1: {s}", .{ r.exit_code, got });
            classify("{s}", .{failSignature(c.arena, r)});
            return error.UnexpectedExitCode;
        }
        if (r.stdout.len != 0) {
            because("stdout is not empty: {s}", .{oneLine(c.arena, r.stdout)});
            classify("{s} why=stdout", .{failSignature(c.arena, r)});
            return error.UnexpectedStdout;
        }
        const trimmed = std.mem.trim(u8, r.stderr, " \r\n");
        const diags = std.json.parseFromSliceLeaky([]diagnostic.Diagnostic, c.arena, trimmed, .{}) catch {
            because("stderr is not a diagnostics array: {s}", .{got});
            classify("{s}", .{failSignature(c.arena, r)});
            return error.DiagnosticsNotJson;
        };

        // Whether the codes the run produced are the ones the golden lists:
        // if not, the fixture is red as `why=code`; if so, the difference is
        // in the count, the positions or the text.
        const sig = failSignature(c.arena, r);
        const same_set = std.mem.eql(u8, try codeSet(c.arena, diags), try wantedSet(c.arena, wanted));

        if (diags.len != wanted.len) {
            detail("{s}: expected {d} diagnostics, got {d}\n--- stderr ---\n{s}\n", .{ c.fixture.name, wanted.len, diags.len, r.stderr });
            because("{d} diagnostics, expected {d}: {s}", .{ diags.len, wanted.len, got });
            classify("{s} why={s}", .{ sig, if (same_set) "count" else "code" });
            return error.DiagnosticCount;
        }
        for (wanted, diags, 1..) |want, d, n| {
            const code = @tagName(d.code);
            if (!want.matchesAt(d)) {
                const expected_at = try want.at(c.arena);
                detail("{s}: diagnostic {d} is {s} at {s}:{d}:{d}, expected {s} at {s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, n, code, d.span.file, d.span.start.line, d.span.start.col, want.code, expected_at, r.stderr });
                because("diagnostic {d} is {s} {d}:{d}, expected {s} {s} (all: {s})", .{ n, code, d.span.start.line, d.span.start.col, want.code, expected_at, got });
                classify("{s} why={s}", .{ sig, if (same_set) "position" else "code" });
                return error.DiagnosticMismatch;
            }
            for (want.contains) |needle| {
                if (std.mem.indexOf(u8, d.message, needle) == null) {
                    detail("{s}: diagnostic {d}'s message lacks \"{s}\"\n--- message ---\n{s}\n", .{ c.fixture.name, n, needle, d.message });
                    because("{s} {d}:{d} message lacks \"{s}\"", .{ code, d.span.start.line, d.span.start.col, needle });
                    classify("{s} why=message", .{sig});
                    return error.DiagnosticMismatch;
                }
            }
            for (want.lacks) |needle| {
                if (std.mem.indexOf(u8, d.message, needle) != null) {
                    detail("{s}: diagnostic {d}'s message contains \"{s}\"\n--- message ---\n{s}\n", .{ c.fixture.name, n, needle, d.message });
                    because("{s} {d}:{d} message contains \"{s}\"", .{ code, d.span.start.line, d.span.start.col, needle });
                    classify("{s} why=message", .{sig});
                    return error.DiagnosticMismatch;
                }
            }
        }
    }

    /// One arm of the depth sweep. The suffix of the NAME says which:
    /// `…Ok` must check clean and have no golden, `…Deep` must fail with
    /// the whole diagnostic as its golden. Anything else is a failure —
    /// a fixture that names neither would pass by not being looked at,
    /// which is the decay this kind exists to prevent.
    fn depth(c: Case) !void {
        const stem = c.fixture.name[0 .. c.fixture.name.len - ".beni".len];
        if (std.mem.endsWith(u8, stem, "Deep")) {
            if (!c.goldenExists("diag") and !c.bless) {
                detail("{s}: a check/depth `Deep` fixture needs a .diag golden\n", .{c.fixture.name});
                return error.MissingDiagGolden;
            }
            return c.bad();
        }
        if (!std.mem.endsWith(u8, stem, "Ok")) {
            detail("{s}: a check/depth fixture must be named `…Ok.beni` or `…Deep.beni`\n", .{c.fixture.name});
            return error.UnpairedDepthFixture;
        }
        if (c.goldenExists("diag")) {
            detail("{s}: a check/depth `Ok` fixture must check CLEAN, so it must have no .diag\n", .{c.fixture.name});
            return error.UnexpectedDiagGolden;
        }
        const r = try c.compiler(&.{ "check", try c.fixturePath() });
        try expectExit(0, r);
        if (r.stderr.len != 0) {
            detail("{s}: one level under the guard must produce no diagnostic\n--- stderr ---\n{s}\n", .{ c.fixture.name, r.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
    }

    /// A whole project that must FAIL to build (`boundary.md` §4, §5).
    ///
    /// The fixture directory IS the project: every file under it is copied
    /// into the world (not only the `.beni`s, because a platform package is
    /// a manifest, modules and their sibling `.js`), and the `.beni` files
    /// at its top level, sorted, are the build's arguments.
    ///
    /// **The platform is a convention, not a flag file.** A `platform/`
    /// subdirectory means `--platform=platform`, which is how a fixture
    /// carries the package `boundary.md` §4's four sibling checks are
    /// checks OF; without one the build takes the embedded `--platform=node`,
    /// which is all the entry-point codes need. Nothing else is
    /// configurable, so a fixture is still one directory and one golden.
    ///
    /// Three assertions, and the third is the point of a *build* kind: exit
    /// 1, the whole diagnostic list as `_expected.diag`, and **no `out/`** —
    /// a refused build leaves nothing behind, which is the half of §4 a
    /// diagnostic golden cannot state.
    ///
    /// A world of its own per fixture, unlike every other kind: these
    /// fixtures write whole trees rather than one file, so the previous
    /// fixture's platform package would still be sitting in a shared one and
    /// its modules would be compiled into this build.
    ///
    /// **`build/bad-release/` is the same three assertions with `--release`
    /// added** (`backend.md` §9), plus a fourth that only this kind can
    /// make: the very same project must build CLEAN without the flag. That
    /// is what makes a fixture here a claim about `--release` and not about
    /// the program — `debug_in_release` is the one code in the catalogue
    /// that a development build does not have.
    fn buildBad(c: Case) !void {
        if (!c.fixture.project) {
            detail("{s}: a build/bad fixture is a DIRECTORY holding a whole project\n", .{c.fixture.name});
            return error.NotAProjectFixture;
        }
        var w = try World.init(testing.allocator, testing.io);
        defer w.deinit();
        const dir_path = try c.fixturePath();
        try w.copyTree(dir_path, "_expected.");

        var sources: std.ArrayList([]const u8) = .empty;
        var dir = try Io.Dir.cwd().openDir(testing.io, dir_path, .{ .iterate = true });
        defer dir.close(testing.io);
        var has_platform = false;
        var it = dir.iterate();
        while (try it.next(testing.io)) |entry| {
            if (entry.kind == .directory and std.mem.eql(u8, entry.name, "platform")) has_platform = true;
            if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
            try sources.append(c.arena, try c.arena.dupe(u8, entry.name));
        }
        std.mem.sort([]const u8, sources.items, {}, struct {
            fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                return std.mem.lessThan(u8, a, b);
            }
        }.lessThan);

        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(c.arena, &.{
            "build",
            "--diagnostics=json",
            if (has_platform)
                "--platform=platform"
            else if (c.fixture.platform) |name|
                try std.fmt.allocPrint(c.arena, "--platform={s}", .{if (c.fixture.copying) try writeCopyingTwin(c.arena, &w, name) else name})
            else
                "--platform=node",
        });
        if (c.fixture.everywhere) try args.append(c.arena, "--ownership-everywhere");
        // A fixture of the checker v1 on a chain that names v3 (`.ownership-v1`,
        // its reason): v1 judges it, as `--ownership=v1` says.
        if (c.goldenExists("ownership-v1")) try args.append(c.arena, "--ownership=v1");
        // A prerendering build, whose `main` says `Browser.prerender`, runs
        // the suite's `node` (`prerender.md` §5.1, §5.2).
        const path: ?[]const u8 = if (c.fixture.prerender) try w.nodePath() else null;
        // The command, its diagnostics and its platform: what every other
        // build of the fixture below shares.
        const head_len = args.items.len;
        try args.append(c.arena, "--out=out");
        if (c.kind.isRelease()) try args.append(c.arena, "--release");
        try args.appendSlice(c.arena, sources.items);
        // Whether the build enforces the ownership checker: its platform's
        // chain edits lists in place (`ownership-checker.md` §28.2), as the
        // whole-program lowerings' do, or `--ownership-everywhere` says so.
        const enforcing = c.fixture.everywhere or if (has_platform)
            try chainInPlace(c.arena, try std.fs.path.join(c.arena, &.{ dir_path, "platform" }))
        else
            try chainInPlace(c.arena, c.fixture.platform orelse "node");

        // The fourth assertion, and it is `build/bad-release/`'s alone: the
        // same sources, same platform, no `--release`, must build clean.
        // Without it a fixture that is simply broken would pass here and
        // claim to be about the flag.
        if (c.kind.isRelease()) {
            var dev: std.ArrayList([]const u8) = .empty;
            try dev.appendSlice(c.arena, args.items[0..head_len]);
            try dev.append(c.arena, "--out=dev");
            try dev.appendSlice(c.arena, sources.items);
            const ok = try w.runWith(try c.argv(dev.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms });
            if (ok.exit_code != 0 or ok.stderr.len != 0) {
                detail(
                    "{s}: a build/bad-release fixture must build CLEAN without --release; it exited {d}\n--- stderr ---\n{s}\n",
                    .{ c.fixture.name, ok.exit_code, ok.stderr },
                );
                because("the build without --release exited {d}: {s}: {s}", .{ ok.exit_code, summarize(c.arena, ok.stderr), messageHead(c.arena, ok.stderr) });
                return error.DevBuildFailed;
            }
        }

        const built = try w.runWith(try c.argv(args.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .path = path });
        if (built.exit_code != 1) {
            detail(
                "{s}: a build/bad fixture must FAIL the build; it exited {d}\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n",
                .{ c.fixture.name, built.exit_code, built.stdout, built.stderr },
            );
            return error.BuildDidNotFail;
        }
        if (w.exists("out")) {
            detail("{s}: a refused build must write no out/ (boundary.md §4)\n", .{c.fixture.name});
            return error.RefusedBuildWroteOutput;
        }
        // Nor is the prerender tree left beside it (`prerender.md` §5.1
        // item 4).
        if (w.exists(".out.prerender")) {
            detail("{s}: a refused prerendering build must remove its prerender tree\n", .{c.fixture.name});
            return error.PrerenderTreeLeft;
        }
        // Nor its data program's (§8.3).
        if (w.exists(".out.data")) {
            detail("{s}: a refused prerendering build must remove its data program's tree\n", .{c.fixture.name});
            return error.PrerenderTreeLeft;
        }
        if (!c.goldenExists("diag") and !c.bless) {
            detail("{s}: a build/bad fixture without its _expected.diag is a failure, not a pass; set BENI_WRITE_EXPECTED=1 to create it\n", .{c.fixture.name});
            return error.MissingDiagGolden;
        }
        // A shared test platform is passed by its absolute path (`tests/platforms/worker`),
        // so a diagnostic in one of its files names the checkout: the golden holds the
        // path from the repository root, which does not depend on where it lives (rule 5).
        const repo_root = try std.fmt.allocPrint(c.arena, "{s}/", .{try Io.Dir.cwd().realPathFileAlloc(testing.io, ".", c.arena)});
        const shared = if (c.fixture.platform) |p| std.fs.path.isAbsolute(p) else false;
        const diag = if (shared) try std.mem.replaceOwned(u8, c.arena, built.stderr, repo_root, "") else built.stderr;
        try c.expectGolden("diag", diag);

        // `ownership-checker.md` §28.10 (amended 2026-12-10): an enforcing
        // fixture whose golden holds only the ownership checker's codes
        // fails because lists are edited in place there (or
        // `--ownership-everywhere` says they are). Its copying build, where
        // nothing is, must build the same project with no diagnostic at all:
        // under `build/bad/everywhere/` the same build without the flag, and
        // on an in-place chain the copying twin of its platform, the same
        // lowering with no `"lists"` key. So the refusal is the checker's
        // alone: the lowering it stops in front of takes the program.
        if (enforcing and ownershipOnly(built.stderr)) {
            var copying: std.ArrayList([]const u8) = .empty;
            // The compiler of the copying build: the one under test, or for
            // `browser-reference` the one that carries it.
            var copying_exe: ?[]const u8 = null;
            if (c.fixture.everywhere) {
                for (args.items[0..head_len]) |arg| {
                    if (!std.mem.eql(u8, arg, "--ownership-everywhere")) try copying.append(c.arena, arg);
                }
            } else if (has_platform) {
                detail("{s}: an ownership fixture whose own platform/ edits lists in place has no copying build; put it under build/bad/everywhere/ (ownership-checker.md §28.10)\n", .{c.fixture.name});
                return error.NoCopyingBuild;
            } else if (try copyingPlatform(c.arena, c.fixture)) |named| {
                // `_expected.copying`: the twin's lowering refuses this
                // program for another reason, so its copying build is the
                // platform the file names, which must not edit in place.
                // `browser-reference`, the test-only oracle platform
                // (`browser-reference.md`), is the copying build of a program
                // that `browser-inline` refuses by a rule of its own (C4).
                const reference = std.mem.eql(u8, named, reference_platform);
                if (reference) copying_exe = try referenceCompiler(c.arena);
                if (try chainInPlace(c.arena, if (reference) reference_platform_dir else named)) {
                    detail("{s}: _expected.copying names {s}, which edits lists in place: it is no copying build\n", .{ c.fixture.name, named });
                    return error.NoCopyingBuild;
                }
                // The file's reason must still hold: the twin refuses the
                // program, and not for ownership. Once it takes it, the
                // file goes and the twin is the copying build again.
                const twin = try writeCopyingTwin(c.arena, &w, c.fixture.platform orelse "node");
                var on_twin: std.ArrayList([]const u8) = .empty;
                try on_twin.appendSlice(c.arena, &.{ "build", "--diagnostics=json", try std.fmt.allocPrint(c.arena, "--platform={s}", .{twin}), "--out=twin" });
                try on_twin.appendSlice(c.arena, sources.items);
                const refused = try w.runWith(try c.argv(on_twin.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .path = path });
                if (refused.exit_code != 1 or refused.stderr.len == 0 or ownershipOnly(refused.stderr)) {
                    detail("{s}: _expected.copying says the copying twin refuses this program for another reason, but on the twin it exited {d}; delete the file and its port-ledger line\n--- stderr ---\n{s}\n", .{ c.fixture.name, refused.exit_code, refused.stderr });
                    return error.StaleCopyingFile;
                }
                try copying.appendSlice(c.arena, &.{ "build", "--diagnostics=json", try std.fmt.allocPrint(c.arena, "--platform={s}", .{named}) });
            } else {
                const twin = try writeCopyingTwin(c.arena, &w, c.fixture.platform orelse "node");
                try copying.appendSlice(c.arena, &.{ "build", "--diagnostics=json", try std.fmt.allocPrint(c.arena, "--platform={s}", .{twin}) });
            }
            try copying.append(c.arena, "--out=copying");
            try copying.appendSlice(c.arena, sources.items);
            const ok = try w.runWith(try c.argv(copying.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .path = path, .exe = copying_exe });
            if (ok.exit_code != 0 or ok.stderr.len != 0) {
                detail(
                    "{s}: an ownership fixture must build CLEAN on its copying build, where nothing is edited in place; it exited {d}\n--- stderr ---\n{s}\n",
                    .{ c.fixture.name, ok.exit_code, ok.stderr },
                );
                return error.CopyingBuildFailed;
            }
        }

        // An enforcing build's refusal is a whole-program lowering's, met
        // while modules are lowered, or the ownership checker's; under
        // `--release` the build must stop there too, with the same report,
        // and never go on to spell a runtime nothing rooted (it panicked
        // doing so for a refused `Tea.element` on `browser-direct`).
        // `--allow-debug`, as `run/`'s release pass has it: a fixture that
        // reaches `Debug` is refused for that first under `--release`, which
        // is `build/bad-release/`'s claim and not this one.
        if (!c.kind.isRelease() and enforcing) {
            var rel: std.ArrayList([]const u8) = .empty;
            try rel.appendSlice(c.arena, args.items[0..head_len]);
            try rel.appendSlice(c.arena, &.{ "--out=out", "--release", "--allow-debug" });
            try rel.appendSlice(c.arena, sources.items);
            const r = try w.runWith(try c.argv(rel.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .path = path });
            if (r.exit_code != 1 or !std.mem.eql(u8, r.stderr, built.stderr) or w.exists("out")) {
                detail(
                    "{s}: under --release an enforcing build's refusal must be the same refusal, nothing written; it exited {d}\n--- stderr ---\n{s}\n",
                    .{ c.fixture.name, r.exit_code, r.stderr },
                );
                return error.ReleaseRefusalDiffers;
            }
        }
    }

    /// Whether an ownership report has a rejected or pending line, for a
    /// list or, since §31.9's codes, for a record update.
    fn ownershipRefusal(report: []const u8) bool {
        var lines = std.mem.splitScalar(u8, report, '\n');
        while (lines.next()) |line| {
            if (std.mem.indexOf(u8, line, ": rejected ") == null and std.mem.indexOf(u8, line, ": pending") == null) continue;
            return true;
        }
        return false;
    }

    /// Whether a JSON diagnostic list names the ownership checker's codes
    /// and no others (`ownership-checker.md` §28.6).
    /// Whether the ownership checker refuses the fixture's program when it
    /// is built with `flags`, which make the build enforce, and for nothing
    /// else: a differential pass has then nothing to run.
    /// The list sanitiser's passes of a `run/` fixture (`ownership-v2.md`
    /// §7.3): under v1, and under v2 through its channel. Each has its
    /// reason golden, its crash golden, its run-hash line and its
    /// `BENI_IN_PLACE` mode.
    const ListsPass = struct {
        golden: []const u8,
        crash: []const u8,
        refuses: []const u8,
        out: []const u8,
        flags: []const []const u8,
        mode: Config.InPlace,
        slot: usize,
        checker: []const u8,
    };
    const lists_passes = [_]ListsPass{
        .{ .golden = "sanitize-lists", .crash = "sanitize-lists-crash", .refuses = "sanitize-lists-refuses", .out = "out-lists", .flags = &.{"--ownership-everywhere"}, .mode = .lists, .slot = 7, .checker = "v1" },
        .{ .golden = "sanitize-lists-v2", .crash = "sanitize-lists-v2-crash", .refuses = "sanitize-lists-v2-refuses", .out = "out-lists-v2", .flags = &.{ "--ownership=v2", "--ownership-everywhere" }, .mode = .lists_v2, .slot = 8, .checker = "v2" },
        .{ .golden = "sanitize-lists-v3", .crash = "sanitize-lists-v3-crash", .refuses = "sanitize-lists-v3-refuses", .out = "out-lists-v3", .flags = &.{ "--ownership=v3", "--ownership-everywhere" }, .mode = .lists_v3, .slot = 9, .checker = "v3" },
    };

    fn ownershipRefuses(c: Case, platform_arg: []const u8, flags: []const []const u8, sources: []const []const u8) !bool {
        return (try c.ownershipRefusals(platform_arg, flags, sources)) != null;
    }

    /// The refusals of a build that only the ownership checker refuses, one
    /// `line:col code writer` line each in the order printed (the writer is
    /// the first word of the message); null when the build is accepted, or
    /// fails for any other reason.
    fn ownershipRefusals(c: Case, platform_arg: []const u8, flags: []const []const u8, sources: []const []const u8) !?[]const u8 {
        var probe: std.ArrayList([]const u8) = .empty;
        try probe.appendSlice(c.arena, &.{ "build", platform_arg });
        try probe.appendSlice(c.arena, flags);
        try probe.appendSlice(c.arena, &.{ "--diagnostics=json", "--out=out-probe" });
        try probe.appendSlice(c.arena, try buildPaths(c.arena, sources));
        const tried = try c.inProject(probe.items);
        if (!(tried.exit_code == 1 and ownershipOnly(tried.stderr))) return null;
        const diags = try std.json.parseFromSliceLeaky([]diagnostic.Diagnostic, c.arena, std.mem.trim(u8, tried.stderr, " \r\n"), .{});
        var text: std.ArrayList(u8) = .empty;
        for (diags) |d| {
            const writer = d.message[0 .. std.mem.indexOfAny(u8, d.message, " \n") orelse d.message.len];
            try text.print(c.arena, "{d}:{d} {t} {s}\n", .{ d.span.start.line, d.span.start.col, d.code, writer });
        }
        return text.items;
    }

    /// The lines of a `.sanitize-lists-v2-refuses` file that name a refusal
    /// (`line:col code writer`); a line that starts with `#` is the reason.
    fn expectedRefusals(c: Case, ext: []const u8) ![]const u8 {
        const text = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(ext), c.arena, .limited(1 << 20));
        var out: std.ArrayList(u8) = .empty;
        var lines = std.mem.splitScalar(u8, text, '\n');
        while (lines.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \r");
            if (line.len == 0 or line[0] == '#') continue;
            try out.print(c.arena, "{s}\n", .{line});
        }
        return out.items;
    }

    /// The list sanitiser's coverage, checked against the checker that
    /// accepted (`checker`, v1 or v2; `ownership-v2.md` §7.3): in every
    /// module the sanitised build in `out` wrote, every list
    /// write it accepted — a `List.<writer>`, `construction` or `++` line of
    /// the ownership dump whose base is the operand itself, or a
    /// `value List.<writer>` one — must be a site the build wraps, at the
    /// same position and for the same writer, and every wrapped site must be
    /// such a line. A construct the sanitiser misses is then a mismatch here,
    /// never silence. A line whose base is a path into the elements
    /// (`rows[*].1`) is a write the callback or callee makes at its own site,
    /// which this module's other lines cover. `flags` are the build's own, so
    /// the dump reports under its rows. A module the build did not write is
    /// not compared.
    fn checkSanitisedSites(c: Case, platform_arg: []const u8, flags: []const []const u8, sources: []const []const u8, out: []const u8, checker: []const u8) !void {
        // The program's own modules, alone in a directory: the project's
        // may hold an earlier fixture's files, which a dump of it would read.
        const dir = "sanitised-sites";
        try c.w.tmp.dir.deleteTree(c.w.io, dir);
        for (sources) |source| if (std.mem.endsWith(u8, source, ".beni"))
            try c.w.write(try std.fs.path.join(c.arena, &.{ dir, source }), try c.w.read(source));
        // A module's text imports (`language.md` §5.5) are read by the dump
        // too: the files `writeSources` put beside the modules, at their
        // paths, except a platform of the fixture's own.
        if (c.fixture.project) {
            const roots = if (c.goldenExists("sources")) try c.sourceDirs() else &.{try c.fixturePath()};
            for (roots) |root| {
                var asset_dir = try Io.Dir.cwd().openDir(testing.io, root, .{ .iterate = true });
                defer asset_dir.close(testing.io);
                var assets = try asset_dir.walk(c.arena);
                defer assets.deinit();
                while (try assets.next(testing.io)) |entry| {
                    if (entry.kind != .file or std.mem.endsWith(u8, entry.basename, ".beni") or std.mem.startsWith(u8, entry.basename, "_expected.")) continue;
                    if (std.mem.startsWith(u8, entry.path, "platform" ++ std.fs.path.sep_str)) continue;
                    try c.w.write(try std.fs.path.join(c.arena, &.{ dir, entry.path }), try c.w.read(entry.path));
                }
            }
        }
        var dump: std.ArrayList([]const u8) = .empty;
        try dump.appendSlice(c.arena, &.{ "dump", "--stage=ownership", platform_arg });
        try dump.appendSlice(c.arena, flags);
        try dump.appendSlice(c.arena, &.{ "--root=" ++ dir, dir });
        const dumped = try c.inProject(dump.items);
        if (dumped.exit_code != 0) {
            detail("{s}: dump --stage=ownership failed\n{s}", .{ c.fixture.name, dumped.stderr });
            return error.SanitisedSitesUnchecked;
        }
        var failed = false;
        // The dump's modules: each `module <Name>` line and the lines up to
        // the next.
        var starts: std.ArrayList(usize) = .empty;
        var at_line: usize = 0;
        while (at_line < dumped.stdout.len) {
            if (std.mem.startsWith(u8, dumped.stdout[at_line..], "module ")) try starts.append(c.arena, at_line + "module ".len);
            at_line = if (std.mem.indexOfScalarPos(u8, dumped.stdout, at_line, '\n')) |nl| nl + 1 else dumped.stdout.len;
        }
        for (starts.items, 0..) |start, si| {
            const end = if (si + 1 < starts.items.len) starts.items[si + 1] - "module ".len else dumped.stdout.len;
            const section = dumped.stdout[start..end];
            const header_end = std.mem.indexOfScalar(u8, section, '\n') orelse continue;
            const module = section[0..header_end];
            if (std.mem.indexOfScalar(u8, module, ' ') != null) continue; // "(not checked)"
            // Module `A.B` is `A/B.beni`, written as `<out>/A/B.mjs`.
            const path = try c.arena.dupe(u8, module);
            std.mem.replaceScalar(u8, path, '.', '/');
            const source = try std.fmt.allocPrint(c.arena, "{s}.beni", .{path});
            const bytes = c.w.read(source) catch continue;
            const written = c.w.read(try std.fmt.allocPrint(c.arena, "{s}/{s}.mjs", .{ out, path })) catch continue;
            // The checker's accepted list writes, by "line:col [value ]List.<writer>".
            var wanted: std.StringArrayHashMapUnmanaged(u32) = .empty;
            // v3's accepted `call` lines, by "line:col": a walked writer
            // called method-style or through an alias (`call upd xs`), and a
            // call that hands a writer on as a value (`call Main.apply xs`),
            // each wrapped at its call (ownership-v3-kernel.md §12).
            var calls: std.StringArrayHashMapUnmanaged(void) = .empty;
            var lines = std.mem.splitScalar(u8, section[header_end + 1 ..], '\n');
            while (lines.next()) |raw| {
                const line = std.mem.trimStart(u8, raw, " ");
                const space = std.mem.indexOfScalar(u8, line, ' ') orelse continue;
                const at = line[0..space];
                const colon = std.mem.indexOfScalar(u8, at, ':') orelse continue;
                _ = std.fmt.parseUnsigned(u32, at[0..colon], 10) catch continue;
                _ = std.fmt.parseUnsigned(u32, at[colon + 1 ..], 10) catch continue;
                const verdict = std.mem.indexOf(u8, line, ": accepted") orelse continue;
                // v2's `callback-param` is a callsite demand: what a known
                // callback's code writes, said at the call that hands it the
                // value (`List.map <call List.map>`). The write is the code's
                // own, which has a line of its own. v1 says `callback-param`
                // at the write itself.
                if (std.mem.eql(u8, checker, "v2") and std.mem.startsWith(u8, line[verdict..], ": accepted callback-param")) continue;
                var rest = line[space + 1 .. verdict];
                if (std.mem.eql(u8, checker, "v3") and std.mem.startsWith(u8, rest, "call ")) try calls.put(c.arena, at, {});
                var value = false;
                if (std.mem.startsWith(u8, rest, "value ")) {
                    value = true;
                    rest = rest["value ".len..];
                }
                // v3 says `List.update`, which has no words, at the call
                // (`call List.update xs`); the build wraps it as a writer.
                if (std.mem.eql(u8, checker, "v3") and std.mem.startsWith(u8, rest, "call List.update ")) rest = rest["call ".len..];
                // And a walked writer of `Dict` or `Set` (`call Dict.update d`),
                // whose sites v3's oracle wraps beside `Dict`'s and `Set`'s
                // primitives (ownership-v3-kernel.md §12).
                if (std.mem.eql(u8, checker, "v3") and (std.mem.startsWith(u8, rest, "call Dict.") or std.mem.startsWith(u8, rest, "call Set."))) rest = rest["call ".len..];
                const op_end = std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len;
                const op = rest[0..op_end];
                if (std.mem.indexOf(u8, rest[op_end..], "[*]") != null) continue;
                const keyed = std.mem.eql(u8, checker, "v3") and keyedWriter(op);
                const writer: []const u8 = if (std.mem.startsWith(u8, op, "List.") or keyed)
                    op
                else if (!value and (std.mem.eql(u8, op, "construction") or std.mem.eql(u8, op, "++")))
                    "List.append"
                else
                    continue;
                const k = try std.fmt.allocPrint(c.arena, "{s} {s}{s}", .{ at, if (value) "value " else "", writer });
                const slot = try wanted.getOrPut(c.arena, k);
                slot.value_ptr.* = if (slot.found_existing) slot.value_ptr.* + 1 else 1;
            }
            // The build's sites: "`List.<w>`[ value] in M (at byte N)".
            var got: std.StringArrayHashMapUnmanaged(u32) = .empty;
            var it = std.mem.splitSequence(u8, written, "(\"`");
            _ = it.next();
            while (it.next()) |piece| {
                const tick = std.mem.indexOfScalar(u8, piece, '`') orelse continue;
                // A site of `List`, or under v3 of `Dict` or `Set`.
                if (!std.mem.startsWith(u8, piece, "List.") and !(std.mem.eql(u8, checker, "v3") and keyedWriter(piece[0..tick]))) continue;
                const value = std.mem.startsWith(u8, piece[tick + 1 ..], " value in ");
                const at = std.mem.indexOf(u8, piece, "(at byte ") orelse continue;
                const digits = piece[at + "(at byte ".len ..];
                // v2 notes after the byte whether a caller was checked.
                const offset = std.fmt.parseUnsigned(u32, digits[0 .. std.mem.indexOfAny(u8, digits, "),") orelse continue], 10) catch continue;
                // Line and column as a diagnostic counts them: from 1, a
                // column in code points.
                var l_no: u32 = 1;
                var c_no: u32 = 1;
                for (bytes[0..@min(offset, bytes.len)]) |b| {
                    if (b == '\n') {
                        l_no += 1;
                        c_no = 1;
                    } else if (b & 0xC0 != 0x80) c_no += 1;
                }
                const k = try std.fmt.allocPrint(c.arena, "{d}:{d} {s}{s}", .{ l_no, c_no, if (value) "value " else "", piece[0..tick] });
                const slot = try got.getOrPut(c.arena, k);
                slot.value_ptr.* = if (slot.found_existing) slot.value_ptr.* + 1 else 1;
            }
            // As sets: a lowering may write one site twice (a `browser-inline`
            // arm is also its lifted piece), each a wrap of the one write.
            for (wanted.keys(), wanted.values()) |k, n| if (!got.contains(k)) {
                detail("{s}: {s}: {s} accepts the list write {s} ({d}), which the sanitised build does not wrap\n", .{ c.fixture.name, source, checker, k, n });
                failed = true;
            };
            for (got.keys(), got.values()) |k, n| if (!wanted.contains(k)) {
                if (calls.contains(k[0 .. std.mem.indexOfScalar(u8, k, ' ') orelse k.len])) continue;
                detail("{s}: {s}: the sanitised build wraps {s} ({d}), which is no list write {s} accepted\n", .{ c.fixture.name, source, k, n, checker });
                failed = true;
            };
        }
        if (failed) {
            because("[{s}] the sanitised sites are not {s}'s accepted list writes", .{ out, checker });
            return error.SanitisedSitesMismatch;
        }
    }

    /// Whether `op` names a writer of core's `Dict` or `Set`, whose
    /// accepted calls v3's oracle wraps (`Lower.listWriterAt`).
    fn keyedWriter(op: []const u8) bool {
        const writers = [_][]const u8{ "Dict.insert", "Dict.remove", "Dict.update", "Dict.swap", "Dict.insertAt", "Dict.sortBy", "Set.insert", "Set.remove", "Set.swap", "Set.insertAt", "Set.sortBy" };
        for (writers) |w| if (std.mem.eql(u8, w, op)) return true;
        return false;
    }

    fn ownershipOnly(stderr: []const u8) bool {
        const codes = [_][]const u8{ "list_still_used", "top_level_list_changed", "view_changes_model", "list_may_be_shared", "record_still_used", "top_level_record_changed", "record_may_be_shared", "ownership_limit", "comparison_changes_value", "false_ownership_word", "writing_function_refused" };
        var any = false;
        var it = std.mem.splitSequence(u8, stderr, "\"code\":\"");
        _ = it.next();
        while (it.next()) |rest| {
            const end = std.mem.indexOfScalar(u8, rest, '"') orelse return false;
            const code = rest[0..end];
            var known = false;
            for (codes) |k| if (std.mem.eql(u8, k, code)) {
                known = true;
            };
            if (!known) return false;
            any = true;
        }
        return any;
    }

    fn format(c: Case) !void {
        const fixture = try c.fixturePath();
        const r = try c.compiler(&.{ "fmt", "--stdout", fixture });
        try expectExit(0, r);
        try c.expectGolden("expected", r.stdout);

        // Fixed point: formatting the formatted text changes nothing.
        try c.w.write("Fixed.beni", r.stdout);
        const again = try c.inProject(&.{ "fmt", "--stdout", "Fixed.beni" });
        try expectExit(0, again);
        if (!std.mem.eql(u8, r.stdout, again.stdout)) {
            detail("{s}: formatter output is not a fixed point\n--- first ---\n{s}\n--- second ---\n{s}\n", .{ c.fixture.name, r.stdout, again.stdout });
            return error.NotAFixedPoint;
        }

        // Structure-preserving: both parse to the same AST. The formatter
        // sorts imports (language.md §9), so the dumps are compared with
        // their import entries in sorted order, and with a last-argument
        // lambda's parentheses or `<|` undone (`withoutLambdaSpelling`):
        // the formatter writes a trailing lambda bare where that reads the
        // same, and in parentheses where it would not (language.md §12.5).
        // Markup's text runs are left out of the comparison: the formatter
        // re-indents them and may break a line where the page shows
        // nothing (language.md §11.15), so their bytes move while what
        // they say does not — which the lowered file, whose text is
        // trimmed and decoded, is compared for below.
        const before = try c.compiler(&.{ "dump", "--stage=ast", fixture });
        const after = try c.inProject(&.{ "dump", "--stage=ast", "Fixed.beni" });
        try expectExit(0, before);
        try expectExit(0, after);
        if (!std.mem.eql(u8, try withoutMarkupText(c.arena, try sortImports(c.arena, try withoutLambdaSpelling(c.arena, before.stdout))), try withoutMarkupText(c.arena, try sortImports(c.arena, try withoutLambdaSpelling(c.arena, after.stdout))))) {
            detail("{s}: formatting changed the AST\n--- before ---\n{s}\n--- after ---\n{s}\n", .{ c.fixture.name, before.stdout, after.stdout });
            return error.AstChanged;
        }

        // Page-preserving: markup says the same after formatting as before
        // (language.md §11.15's governing rule), which the lowered trees
        // show, text as the page shows it.
        if (std.mem.indexOf(u8, before.stdout, "(markup_") != null) {
            const bir_before = try c.compiler(&.{ "dump", "--stage=bir", fixture });
            const bir_after = try c.inProject(&.{ "dump", "--stage=bir", "Fixed.beni" });
            if (bir_before.exit_code != bir_after.exit_code or !std.mem.eql(u8, bir_before.stdout, bir_after.stdout)) {
                detail("{s}: formatting changed what the markup says\n--- before ---\n{s}\n--- after ---\n{s}\n", .{ c.fixture.name, bir_before.stdout, bir_after.stdout });
                return error.PageChanged;
            }
        }

        // Comment-preserving: the same comments, in the same order. The AST
        // dump carries a doc comment as `(doc …)` and drops a plain `--` one
        // entirely, so every claim above is blind to a comment the formatter
        // lost, moved past its neighbour or rewrote — which is the data loss
        // this kind exists to prevent, and it would have shown up only as a
        // golden diff at bless time. The tokens dump lists every comment
        // with its kind and its text (`frontend.md` §1.2).
        const before_comments = try c.compiler(&.{ "dump", "--stage=tokens", fixture });
        const after_comments = try c.inProject(&.{ "dump", "--stage=tokens", "Fixed.beni" });
        try expectExit(0, before_comments);
        try expectExit(0, after_comments);
        const kept = try commentTrailer(c.arena, before_comments.stdout);
        const printed = try commentTrailer(c.arena, after_comments.stdout);
        if (!std.mem.eql(u8, kept, printed)) {
            detail("{s}: formatting changed the comments\n--- before ---\n{s}\n--- after ---\n{s}\n", .{ c.fixture.name, kept, printed });
            return error.CommentsChanged;
        }
    }

    /// A `run/` program checked by both checkers with the check enforced
    /// everywhere (§7.2's differential, in the gates): v2's demands against
    /// v1's, fail-closed, and its unchecked declarations against the
    /// fixture's `.v2.unchecked`.
    fn runV2Parity(case: Case, platform_arg: []const u8, sources: anytype, own_platform: bool, page: ?browser.Harness) !void {
        // One file is dumped as that file, a project as its directory, in a
        // world of its own (no other fixture's files in it).
        var c = case;
        var own: ?World = null;
        defer if (own) |*w| w.deinit();
        if (sources.len > 1 and !own_platform) {
            own = try World.init(testing.allocator, testing.io);
            c.w = &own.?;
            _ = try c.writeSources();
            // A page's test platform, written beside it as `runPage` writes it.
            if (page) |h| if (std.mem.eql(u8, platform_arg, "--platform=" ++ browser.platform_dir)) try browser.writePlatform(c.arena, c.w, h);
        }
        const paths: []const []const u8 = if (sources.len == 1) try buildPaths(c.arena, sources) else &.{ "--root=.", "." };
        // Both reports from one check (`--ownership-both`).
        const r = try c.inProject(try std.mem.concat(c.arena, []const u8, &.{ &.{ "dump", "--stage=ownership", "--ownership-both", "--ownership-everywhere", platform_arg }, paths }));
        try expectExit(0, r);
        const both = try splitBoth(r.stdout);
        try c.v2Unchecked("v2.unchecked", both[1], false);
        try c.v2Parity(try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ c.fixture.dir, c.fixture.name }), both[0], both[1]);
    }

    /// Compile the fixture for the Node platform and run what came out.
    ///
    /// The fixture is COPIED into the world's project directory rather than
    /// compiled in place, for two reasons: the module name comes from the
    /// path (`tests/corpus/run/Arithmetic.beni` would be the module
    /// `Tests.Corpus.Run.Arithmetic`, which is not what the fixture writes
    /// `main` in), and a build writes an `out/` directory that has no
    /// business appearing in the repository.
    /// Both passes. **The whole `run/` corpus is built and run a second
    /// time under `--release`**, not a marked subset (`backend.md` §9's
    /// *Testing*, §12): the failure mode of a minifier is a wrong answer in
    /// a program nobody thought to mark, so the guard has to be the corpus
    /// and not a guess. Measured cost: about 7 seconds, +11% of
    /// `zig build test-blackbox`.
    ///
    /// The two builds go to different `--out` directories so that neither
    /// can read the other's `out/`, and the release pass asserts the SAME
    /// `.expected` — unless the fixture carries a `.release-expected`, which
    /// exists for the one claim §9 makes that the two outputs legitimately
    /// differ on: a dead local binding holding a `Debug.log` is dropped in
    /// release and kept in dev.
    ///
    /// **The release pass carries `--allow-debug`, uniformly** (`backend.md`
    /// §9's *The release optimiser*). Since 2026-09-19 a `--release` build
    /// that reaches `Debug` is REFUSED, and `Debug.log` is this corpus's
    /// only instrument for observing evaluation order: 24 of the 121
    /// fixtures use it, among them every `EvalOrder*`, `CallbackOrder*`,
    /// `QuestionOrder` and `SortByKeyOnce` — the very fixtures whose
    /// `--release` run proved the wide inliner unsafe. Without the flag the
    /// second pass would silently stop running them, which is the decay
    /// this pass exists to prevent. Uniformly rather than per fixture,
    /// because a fixture can reach `Debug` through a module it imports and
    /// no grep over its own text would know. That the refusal itself works
    /// is `build/bad-release/`'s, where no flag is passed.
    ///
    /// **A build is run under Node only when its run hash is not
    /// verified** (`run_hash.zig`). Both builds happen every time and must
    /// be clean; then the digest of the output tree, the golden and the
    /// Node version is looked up in the run-hash cache, and a verified
    /// digest means Node already ran exactly this JavaScript and it printed
    /// exactly this golden. Anything else — a changed emitter, runtime or
    /// golden, another Node — runs the program as if there were no cache,
    /// and a run that matched puts its digest in.
    fn runProgram(case: Case) !void {
        // A project with a `platform/` directory builds for that platform,
        // as a `build/bad/` fixture does: a test platform layered on `node`
        // is how a program observes what only a platform may write
        // (`backend.md` §15.8's `refEq`). It gets a world of its own, so no
        // other fixture's platform files are in it.
        var c = case;
        var own: ?World = null;
        defer if (own) |*w| w.deinit();
        const platform = c.fixture.project and hasPlatformDir(try c.fixturePath());
        if (platform) {
            own = try World.init(testing.allocator, testing.io);
            c.w = &own.?;
            try c.w.copyTree(try c.fixturePath(), "_expected.");
        }
        const platform_arg = if (platform) "--platform=platform" else "--platform=node";
        const sources = try c.writeSources();
        if (c.cfg.v2Net() and c.cfg.runs(Kind.run.partOf(.dev))) try c.runV2Parity(platform_arg, sources, platform, null);

        var dev: std.ArrayList([]const u8) = .empty;
        try dev.appendSlice(c.arena, &.{ "build", platform_arg, "--out=out" });
        // Pending mode reads the codes of a refused build, to classify why a
        // red fixture is red (`classify`); the corpus keeps the rendered form.
        if (c.cfg.mode == .pending) try dev.append(c.arena, "--diagnostics=json");
        try dev.appendSlice(c.arena, try buildPaths(c.arena, sources));

        // Each pass runs in the process of its part (`corpus_parts.zig`):
        // the two build to different `--out` directories and compare with
        // their own golden, so neither reads anything the other wrote.
        if (c.cfg.runs(Kind.run.partOf(.dev))) {
            try c.runOnce("out", .dev, dev.items, "expected", c.bless);
            try c.checkCompiledSchemas("out");
            // A fixture of the records' differential corpus (`.in-place`,
            // its reason; `ownership-checker.md` §31.12 slice 3) is built
            // three times more with its records written in place
            // (`--records-in-place`) — under the hidden stale-read
            // sanitiser, then the stores as they ship, then as a release
            // ships them (§31.10, *The form*) — and each must print the same
            // golden, which was recorded under spreads. Their digests go to
            // the run-hash cache, as the other passes' do; under
            // `BENI_IN_PLACE=all` they look nothing up, record nothing and
            // run every one (`runOnceCrash`).
            if (c.cfg.in_place == .records or c.goldenExists("in-place")) in_place: {
                // Every fixture, under `BENI_IN_PLACE=all`: one the ownership
                // checker refuses under the flag has nothing to run in place.
                if (c.cfg.in_place == .records and !c.goldenExists("in-place")) {
                    if (try c.ownershipRefuses(platform_arg, &.{"--records-in-place"}, sources)) break :in_place;
                }
                var in_place: std.ArrayList([]const u8) = .empty;
                try in_place.appendSlice(c.arena, &.{ "build", platform_arg, "--records-in-place", "--sanitize-records", "--out=out-in-place" });
                if (c.cfg.mode == .pending) try in_place.append(c.arena, "--diagnostics=json");
                try in_place.appendSlice(c.arena, try buildPaths(c.arena, sources));
                var stores: std.ArrayList([]const u8) = .empty;
                try stores.appendSlice(c.arena, &.{ "build", platform_arg, "--records-in-place", "--out=out-stores" });
                if (c.cfg.mode == .pending) try stores.append(c.arena, "--diagnostics=json");
                try stores.appendSlice(c.arena, try buildPaths(c.arena, sources));
                // The sanitiser first: a stale read traps there, naming its field.
                try c.runOnce("out-in-place", .dev, in_place.items, "expected", false);
                try c.runOnce("out-stores", .dev, stores.items, "expected", false);
                // And the stores as a release ships them: the specialiser and the
                // optimiser over records written in place (`backend.md` §9;
                // `ownership-checker.md` §31.10, *The optimiser barrier*).
                var release_stores: std.ArrayList([]const u8) = .empty;
                try release_stores.appendSlice(c.arena, &.{ "build", platform_arg, "--records-in-place", "--release", "--allow-debug", "--check-call-graph", "--out=release-stores" });
                if (c.cfg.mode == .pending) try release_stores.append(c.arena, "--diagnostics=json");
                try release_stores.appendSlice(c.arena, try buildPaths(c.arena, sources));
                try c.runOnce("release-stores", .release, release_stores.items, if (c.goldenExists("release-expected")) "release-expected" else "expected", false);
            }
            // A fixture of the lists' differential corpus (`.sanitize-lists`,
            // its reason; `ownership-v2.md` §7.3) is built once more under
            // the list sanitiser, with the ownership check enforced as an
            // in-place platform enforces it: every accepted list write runs
            // on a copy and poisons the list it wrote, so a holder older
            // than the write traps. It must print the same golden, or crash
            // as its `.sanitize-lists-crash` says. Lists are not written in
            // place yet, so this is the one list pass (§8, S8b adds the
            // stores). Under `BENI_IN_PLACE=lists` it looks nothing up,
            // records nothing and runs every one (`runOnceCrash`).
            // Its v2 twin (`.sanitize-lists-v2`, `BENI_IN_PLACE=lists-v2`)
            // builds under `--ownership=v2`, whose channel names the writes
            // to wrap (`own2/Hoists.zig`, §3.7).
            // A red twin has no marker, only its `-refuses` golden; that
            // golden alone puts the fixture in the pass, so every refusals
            // golden is read by the gates and a twin that stops refusing fails.
            for (lists_passes) |lp| if (c.cfg.in_place == lp.mode or c.goldenExists(lp.golden) or c.goldenExists(lp.refuses)) lists: {
                // A fixture whose `.sanitize-lists-v2-refuses` says the checker
                // must refuse it: a fixed soundness defect, whose program the
                // sanitiser catches when the checker accepts it again. Refused,
                // the pass is done; accepted, the sanitised run is the evidence,
                // and the case fails whatever it prints.
                const refuses = c.goldenExists(lp.refuses);
                if (refuses) if (try c.ownershipRefusals(platform_arg, lp.flags, sources)) |got| {
                    const want = try c.expectedRefusals(lp.refuses);
                    if (std.mem.eql(u8, got, want)) break :lists;
                    detail("{s}: {s} refuses, but not what {s} names\n--- expected ---\n{s}--- refused ---\n{s}", .{ c.fixture.name, lp.checker, lp.refuses, want, got });
                    because("[{s}] {s} refuses other writes than {s} names", .{ lp.out, lp.checker, lp.refuses });
                    return error.SanitisedRefusalDiffers;
                };
                if (c.cfg.in_place == lp.mode and !c.goldenExists(lp.golden)) {
                    if (try c.ownershipRefuses(platform_arg, lp.flags, sources)) break :lists;
                }
                var lists: std.ArrayList([]const u8) = .empty;
                try lists.appendSlice(c.arena, &.{ "build", platform_arg });
                try lists.appendSlice(c.arena, lp.flags);
                try lists.appendSlice(c.arena, &.{ "--sanitize-lists", try std.fmt.allocPrint(c.arena, "--out={s}", .{lp.out}) });
                if (c.cfg.mode == .pending) try lists.append(c.arena, "--diagnostics=json");
                try lists.appendSlice(c.arena, try buildPaths(c.arena, sources));
                const crash = if (c.goldenExists(lp.crash)) lp.crash else "crash";
                if (refuses) {
                    c.runOnceCrash(lp.out, .dev, lists.items, "expected", false, crash) catch |err| {
                        detail("{s}: {s} accepts a program it must refuse, and the sanitised run above shows the stale read\n", .{ c.fixture.name, lp.checker });
                        return err;
                    };
                    detail("{s}: {s} accepts a program it must refuse ({s}), and the sanitised run prints its golden\n", .{ c.fixture.name, lp.checker, lp.refuses });
                    because("[{s}] {s} accepts a program it must refuse", .{ lp.out, lp.checker });
                    return error.SanitisedRefusalAccepted;
                }
                try c.runOnceCrash(lp.out, .dev, lists.items, "expected", false, crash);
                // And it wrapped exactly the writes the checker accepted.
                try c.checkSanitisedSites(platform_arg, lp.flags, sources, lp.out, lp.checker);
            };
        }

        if (c.cfg.runs(Kind.run.partOf(.release))) {
            // The release pass never blesses `expected`: it is the DEV pass's
            // golden and a release build that disagrees with it is the finding
            // this pass exists to make. A fixture that is allowed to differ says
            // so by carrying its own `.release-expected`, which does bless.
            const separate = c.goldenExists("release-expected");
            var release: std.ArrayList([]const u8) = .empty;
            try release.appendSlice(c.arena, &.{ "build", platform_arg, "--release", "--allow-debug", "--check-call-graph", "--out=release" });
            if (c.cfg.mode == .pending) try release.append(c.arena, "--diagnostics=json");
            try release.appendSlice(c.arena, try buildPaths(c.arena, sources));
            try c.runOnce(
                "release",
                .release,
                release.items,
                if (separate) "release-expected" else "expected",
                c.bless and separate,
            );
            // A fixture of v3's list pass (`.sanitize-lists-v3`) is built
            // once more as a release with its accepted list writes edited
            // in place (`--lists-in-place`): the specialiser and the
            // optimiser over the in-place lowering, which keeps a call
            // where a plain release has a read it drops (research report
            // 152). It must print the release golden; a fixture whose
            // sanitised run must crash has no such golden.
            if (c.goldenExists("sanitize-lists-v3") and !c.goldenExists("sanitize-lists-v3-crash")) {
                var lists: std.ArrayList([]const u8) = .empty;
                try lists.appendSlice(c.arena, &.{ "build", platform_arg, "--ownership=v3", "--ownership-everywhere", "--lists-in-place", "--release", "--allow-debug", "--check-call-graph", "--out=release-lists-v3" });
                if (c.cfg.mode == .pending) try lists.append(c.arena, "--diagnostics=json");
                try lists.appendSlice(c.arena, try buildPaths(c.arena, sources));
                try c.runOnce("release-lists-v3", .release, lists.items, if (separate) "release-expected" else "expected", false);
            }
        }
    }

    fn hasPlatformDir(dir_path: []const u8) bool {
        return hasDir(dir_path, "platform");
    }

    fn hasDir(dir_path: []const u8, name: []const u8) bool {
        var dir = Io.Dir.cwd().openDir(testing.io, dir_path, .{}) catch return false;
        defer dir.close(testing.io);
        const stat = dir.statFile(testing.io, name, .{}) catch return false;
        return stat.kind == .directory;
    }

    /// The paths a build of `sources` takes: the names themselves, after
    /// `--root=.` when one is in a subdirectory, so that `Math/Vector2.beni`
    /// is the module `Math.Vector2` and not `Vector2` (`frontend.md` §1: a
    /// file argument's own directory is its root without `--root`).
    fn buildPaths(arena: std.mem.Allocator, sources: []const []const u8) ![]const []const u8 {
        for (sources) |name| {
            if (std.mem.indexOfScalar(u8, name, '/') == null) continue;
            const paths = try arena.alloc([]const u8, sources.len + 1);
            paths[0] = "--root=.";
            @memcpy(paths[1..], sources);
            return paths;
        }
        return sources;
    }

    /// The repo-relative directories a project's `_expected.sources` lists,
    /// one per line, blank lines skipped (`tests/corpus/README.md`).
    fn sourceDirs(c: Case) ![]const []const u8 {
        const listed = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath("sources"), c.arena, .limited(4096));
        var dirs: std.ArrayList([]const u8) = .empty;
        var lines = std.mem.splitScalar(u8, listed, '\n');
        while (lines.next()) |raw| {
            const dir_path = std.mem.trim(u8, raw, " \t\r");
            if (dir_path.len != 0) try dirs.append(c.arena, dir_path);
        }
        if (dirs.items.len == 0) {
            detail("{s}: _expected.sources names no directory\n", .{c.fixture.name});
            return error.NoSourceDirectory;
        }
        return dirs.items;
    }

    /// The one directory a check kind's project reads its modules from: its
    /// own, or the single line of its `_expected.sources`. The `check`
    /// kinds hand one path to the compiler, so a file with several lines —
    /// which `run/` and `browser/` take — is refused here (issue #359).
    fn oneSourceDir(c: Case) ![]const u8 {
        if (!c.goldenExists("sources")) return c.fixturePath();
        const dirs = try c.sourceDirs();
        if (dirs.len != 1) {
            detail("{s}: _expected.sources lists {d} directories, and this kind reads one\n", .{ c.fixture.name, dirs.len });
            return error.SeveralSourceDirectories;
        }
        return dirs[0];
    }

    /// Copy the fixture's modules into the world's project: the file, or
    /// every `.beni` directly in a project fixture. Returns their names,
    /// sorted, as a build takes them.
    fn writeSources(c: Case) ![]const []const u8 {
        var sources: std.ArrayList([]const u8) = .empty;
        if (c.fixture.project) {
            // Text imports are compiler inputs too. Preserve their directory
            // layout alongside the modules, without treating them as modules.
            const roots = if (c.goldenExists("sources")) try c.sourceDirs() else &.{try c.fixturePath()};
            for (roots) |root| {
                var asset_dir = try Io.Dir.cwd().openDir(testing.io, root, .{ .iterate = true });
                defer asset_dir.close(testing.io);
                var assets = try asset_dir.walk(c.arena);
                defer assets.deinit();
                while (try assets.next(testing.io)) |entry| {
                    if (entry.kind != .file or std.mem.endsWith(u8, entry.basename, ".beni") or std.mem.startsWith(u8, entry.basename, "_expected.")) continue;
                    const from = try std.fs.path.join(c.arena, &.{ root, entry.path });
                    try c.w.write(entry.path, try Io.Dir.cwd().readFileAlloc(testing.io, from, c.arena, .limited(world.max_stream_bytes)));
                }
            }
            // A project may take its modules from elsewhere in the repository:
            // `_expected.sources` holds one repo-relative directory per line,
            // so several scripts can drive one program kept outside the corpus
            // (`examples/conduit/src`; `tests/corpus/README.md`), and a
            // program whose modules live in two directories — one shared with
            // another program through each manifest's `"paths"`,
            // `examples/todo` — is one fixture too. Such a program may keep
            // modules in subdirectories (an external port's
            // `Math/Vector2.beni`, `examples/bike-wars/src`): every line's
            // files are copied at their relative path, and `buildPaths` names
            // the world the source root, so two directories are one module
            // tree, as the build sees them. A fixture's own directory is read
            // flat, since its `platform/` holds `.beni` files that are not the
            // program's.
            if (c.goldenExists("sources")) {
                // Two listed directories that hold one relative name would
                // write one file over the other: refused, loudly (rule 5).
                var seen: std.StringHashMapUnmanaged(void) = .empty;
                for (try c.sourceDirs()) |dir_path| {
                    var dir = try Io.Dir.cwd().openDir(testing.io, dir_path, .{ .iterate = true });
                    defer dir.close(testing.io);
                    var walker = try dir.walk(c.arena);
                    defer walker.deinit();
                    while (try walker.next(testing.io)) |entry| {
                        if (entry.kind != .file or !std.mem.endsWith(u8, entry.basename, ".beni")) continue;
                        const name = try c.arena.dupe(u8, entry.path);
                        if ((try seen.getOrPut(c.arena, name)).found_existing) {
                            detail("{s}: {s} is in two of the directories _expected.sources lists\n", .{ c.fixture.name, name });
                            return error.DuplicateSourceName;
                        }
                        const path = try std.fs.path.join(c.arena, &.{ dir_path, name });
                        try c.w.write(name, try Io.Dir.cwd().readFileAlloc(testing.io, path, c.arena, .limited(world.max_stream_bytes)));
                        try sources.append(c.arena, name);
                    }
                }
            } else {
                const dir_path = try c.fixturePath();
                var dir = try Io.Dir.cwd().openDir(testing.io, dir_path, .{ .iterate = true });
                defer dir.close(testing.io);
                var it = dir.iterate();
                while (try it.next(testing.io)) |entry| {
                    if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
                    const name = try c.arena.dupe(u8, entry.name);
                    const path = try std.fs.path.join(c.arena, &.{ dir_path, name });
                    try c.w.write(name, try Io.Dir.cwd().readFileAlloc(testing.io, path, c.arena, .limited(world.max_stream_bytes)));
                    try sources.append(c.arena, name);
                }
            }
            std.mem.sort([]const u8, sources.items, {}, struct {
                fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                    return std.mem.lessThan(u8, a, b);
                }
            }.lessThan);
        } else {
            const source = try Io.Dir.cwd().readFileAlloc(testing.io, try c.fixturePath(), c.arena, .limited(world.max_stream_bytes));
            try c.w.write(c.fixture.name, source);
            try sources.append(c.arena, c.fixture.name);
        }
        return sources.items;
    }

    /// A `browser/` fixture (`browser.zig`): built twice, as a `run/` one
    /// is — in development and with `--release --allow-debug` — for the
    /// `page` test platform or the fixture's own `platform/`, and each build
    /// loaded into a page and driven by the fixture's `.steps`. The page
    /// is happy-dom under Node, or Chrome under `BENI_BROWSER=chrome`.
    /// A `workers/` fixture: a project with `wrangler.jsonc` and an
    /// `_expected.steps` script, built for `cloudflare` and run under
    /// Miniflare by `tests/workers/driver.mjs` (`workers.zig`); the
    /// transcript is the golden. A fixture with a `host-faults.mjs` starts
    /// from that wrapper entry, which makes a host call fail
    /// (`worker_harness.host_faults`). The case is one build — development, or
    /// `--release --allow-debug` for `Fixture.release_case` — with a digest
    /// of its own.
    fn runWorker(case: Case) !void {
        var c = case;
        var own = try World.init(testing.allocator, testing.io);
        defer own.deinit();
        c.w = &own;
        // The whole project: the modules, `beni.json` and `wrangler.jsonc`.
        try c.w.copyTree(try c.fixturePath(), "_expected.");
        const h = try worker_harness.harness(testing.io);
        if (h.miniflare.len == 0) {
            detail("{s}: a workers/ fixture needs Miniflare: `nix develop .#workers` sets BENI_MINIFLARE, or give `-Dminiflare=`\n", .{c.fixture.name});
            return error.MiniflareNotFound;
        }
        const sources = try c.writeSources();
        const steps_path = try c.goldenPath("steps");
        const steps = Io.Dir.cwd().readFileAlloc(testing.io, steps_path, c.arena, .limited(world.max_stream_bytes)) catch |err| switch (err) {
            error.FileNotFound => {
                detail("{s}: a workers/ fixture needs an _expected.steps script\n", .{c.fixture.name});
                return error.MissingGolden;
            },
            else => return err,
        };
        const steps_name = std.fs.path.basename(steps_path);
        try c.w.write(steps_name, steps);
        const config = Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(c.arena, &.{ try c.fixturePath(), "wrangler.jsonc" }), c.arena, .limited(world.max_stream_bytes)) catch |err| switch (err) {
            error.FileNotFound => "",
            else => return err,
        };

        const release = c.fixture.release_case;
        const pass: RunPass = if (release) .release else .dev;
        const out_dir = if (release) "out-release" else "out";
        var args: std.ArrayList([]const u8) = .empty;
        // The corpus passes the hidden flag, so the fixtures can drive an
        // object's tick and alarm (`boundary.md` §9.12 (k)), except to a
        // fixture whose script begins `{"hooks": false}`: that one is
        // built as a user builds it (`worker_harness.withoutHooks`).
        try args.appendSlice(c.arena, &.{ "build", "--platform=cloudflare" });
        if (!worker_harness.withoutHooks(steps)) try args.append(c.arena, "--test-hooks");
        if (c.cfg.mode == .pending) try args.append(c.arena, "--diagnostics=json");
        if (release) try args.appendSlice(c.arena, &.{ "--release", "--allow-debug" });
        try args.append(c.arena, try std.fmt.allocPrint(c.arena, "--out={s}", .{out_dir}));
        try args.appendSlice(c.arena, try buildPaths(c.arena, sources));

        const built = try c.inProject(args.items);
        if (built.exit_code != 0) {
            detail("{s} [{s}]: build failed\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, out_dir, built.stdout, built.stderr });
            because("[{s}] build exit {d}: {s}: {s}", .{ out_dir, built.exit_code, summarize(c.arena, built.stderr), messageHead(c.arena, built.stderr) });
            classify("{s}: {s}", .{ passName(out_dir), failSignature(c.arena, built) });
            return error.BuildFailed;
        }
        if (!try c.warningsAccounted(built.stderr)) {
            detail("{s} [{s}]: a workers fixture must compile with no diagnostics but those of its .diag\n--- stderr ---\n{s}\n", .{ c.fixture.name, out_dir, built.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
        // A fixture's host faults (`worker_harness.host_faults`): its
        // wrapper entry goes into the output tree, where the driver finds
        // it and the digest below covers it.
        if (c.w.exists(worker_harness.host_faults)) {
            const entry = try std.fs.path.join(c.arena, &.{ out_dir, worker_harness.host_faults_entry });
            if (c.w.exists(entry)) {
                detail("{s} [{s}]: the build wrote {s}, the name of a fixture's host faults\n", .{ c.fixture.name, out_dir, entry });
                return error.HostFaultsEntryTaken;
            }
            try c.w.write(entry, try c.w.read(worker_harness.host_faults));
        }
        const golden = "expected";
        // Skip Miniflare when this exact output tree, golden, driver and
        // script were verified together before; else remember the digest
        // to record once the run matched.
        var digest: ?[]const u8 = null;
        if (c.cfg.mode == .strict and !c.bless) {
            if (Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(golden), c.arena, .limited(world.max_stream_bytes))) |bytes| {
                const d = try run_hash.digestWith(c.arena, c.w, out_dir, @tagName(pass), golden, bytes, try worker_harness.inputs(c.arena, h, steps, config));
                if (try run_hash.verified(testing.io, d)) {
                    RunCounts.add(&run_counts.skipped);
                    return;
                }
                RunCounts.add(&run_counts.stale);
                digest = d;
            } else |_| {}
        }
        const program = c.w.runNode(&.{
            h.driver,
            try std.fmt.allocPrint(c.arena, "--miniflare={s}", .{h.miniflare}),
            out_dir,
            steps_name,
        }) catch |err| {
            detail("{s} [{s}]: cannot run the driver ({t}); is node on PATH?\n", .{ c.fixture.name, out_dir, err });
            return err;
        };
        if (program.exit_code != 0) {
            detail("{s} [{s}]: the driver exited {d}\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, out_dir, program.exit_code, program.stdout, program.stderr });
            because("[{s}] driver exit {d}: {s}", .{ out_dir, program.exit_code, summarize(c.arena, program.stderr) });
            return error.ProgramFailed;
        }
        try c.expectGoldenMaybeBless(golden, program.stdout, c.bless);
        // Verified: the golden holds exactly what the Worker printed. The
        // digest recorded is of those bytes, not of the golden read before
        // the run: a blessing run of another pass may rewrite the golden
        // between the two reads, and the cache must say what this run
        // showed.
        if (digest != null) try run_hash.record(testing.io, try run_hash.digestWith(c.arena, c.w, out_dir, @tagName(pass), golden, program.stdout, try worker_harness.inputs(c.arena, h, steps, config)));
    }

    /// A `browser/prerender/` project (`prerender.md` §11, slice P1;
    /// `tests/corpus/README.md`): built four times for `browser-inline`,
    /// development and release, each prerendering — its `main` says
    /// `Browser.prerender` — and with the hidden `--no-prerender`, each into
    /// a directory of its own. Every page a prerendering build writes is a
    /// golden under `_expected/`, the same for both modes; every build's
    /// page opens on the file it wrote for the script's address and runs
    /// the steps against the one `.expected`, so the page
    /// from the shell with no view and the prerendered page give one
    /// transcript. The project carries its own shell, named by its
    /// `beni.json`.
    fn runPrerender(case: Case) !void {
        var c = case;
        var own = try World.init(testing.allocator, testing.io);
        defer own.deinit();
        c.w = &own;
        const dir_path = try c.fixturePath();
        try c.w.copyTree(dir_path, "_expected.");
        const h = try browser.harness(testing.io);
        var sources: std.ArrayList([]const u8) = .empty;
        {
            var dir = try Io.Dir.cwd().openDir(testing.io, dir_path, .{ .iterate = true });
            defer dir.close(testing.io);
            var it = dir.iterate();
            while (try it.next(testing.io)) |entry| {
                if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
                try sources.append(c.arena, try c.arena.dupe(u8, entry.name));
            }
        }
        std.mem.sort([]const u8, sources.items, {}, struct {
            fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                return std.mem.lessThan(u8, a, b);
            }
        }.lessThan);
        const steps_path = try c.goldenPath("steps");
        const steps = try Io.Dir.cwd().readFileAlloc(testing.io, steps_path, c.arena, .limited(world.max_stream_bytes));
        const steps_name = std.fs.path.basename(steps_path);
        try c.w.write(steps_name, steps);
        const script: Script = .{ .name = steps_name, .bytes = steps };
        const page_goldens = try std.fs.path.join(c.arena, &.{ dir_path, "_expected" });

        const Build = struct { pass: RunPass, out: []const u8, prerender: bool };
        const builds = [_]Build{
            .{ .pass = .dev, .out = "out", .prerender = false },
            .{ .pass = .dev, .out = "out-pre", .prerender = true },
            .{ .pass = .release, .out = "release", .prerender = false },
            .{ .pass = .release, .out = "release-pre", .prerender = true },
        };
        // A prerendering build whose page differs from the page with no view
        // on purpose (`tests/corpus/README.md`, *Prerendered pages*) has its
        // own golden, `.dev-prerender-expected` or
        // `.release-prerender-expected`, and may have its own steps beside
        // it, `.dev-prerender-steps`: a development build that warns, or
        // whose mount faults.
        var goldens: [builds.len][]const u8 = @splat("expected");
        // Under `test-webgpu` every build of a page with a real adapter has
        // one golden of its own, `_expected.webgpu-expected`, which a
        // blessing run there writes from the first build.
        const webgpu = c.cfg.webgpu and (c.bless or c.goldenExists("webgpu-expected"));
        var scripts: [builds.len]Script = @splat(script);
        for (builds, &goldens, &scripts) |b, *golden, *own_script| {
            // A data site's `--no-prerender` build may have its own golden
            // too, `.dev-noprerender-expected` or
            // `.release-noprerender-expected`: a page whose script a host
            // changed stops in every build, each mode in its own words
            // (`prerender.md` §8.6).
            if (!b.prerender) {
                const ext = try std.fmt.allocPrint(c.arena, "{s}-noprerender-expected", .{@tagName(b.pass)});
                if (Io.Dir.cwd().access(testing.io, try c.goldenPath(ext), .{})) |_| golden.* = ext else |_| {}
                continue;
            }
            const ext = try std.fmt.allocPrint(c.arena, "{s}-prerender-expected", .{@tagName(b.pass)});
            if (Io.Dir.cwd().access(testing.io, try c.goldenPath(ext), .{})) |_| golden.* = ext else |_| {}
            const steps_ext = try std.fmt.allocPrint(c.arena, "{s}-prerender-steps", .{@tagName(b.pass)});
            const own_path = try c.goldenPath(steps_ext);
            if (Io.Dir.cwd().readFileAlloc(testing.io, own_path, c.arena, .limited(world.max_stream_bytes))) |bytes| {
                const name = std.fs.path.basename(own_path);
                try c.w.write(name, bytes);
                own_script.* = .{ .name = name, .bytes = bytes };
            } else |_| {}
        }
        if (webgpu) goldens = @splat("webgpu-expected");
        var plans: [builds.len]PagePlan = undefined;
        for (builds, &plans, 0..) |b, *plan, i| {
            var args: std.ArrayList([]const u8) = .empty;
            try args.appendSlice(c.arena, &.{ "build", "--platform=browser-inline" });
            // A build that does not prerender is the same program built as if
            // its `main` did not say `Browser.prerender` (`--no-prerender`).
            if (!b.prerender) try args.append(c.arena, "--no-prerender");
            if (b.pass == .release) try args.appendSlice(c.arena, &.{ "--release", "--allow-debug", "--check-call-graph" });
            try args.append(c.arena, try std.fmt.allocPrint(c.arena, "--out={s}", .{b.out}));
            try args.appendSlice(c.arena, sources.items);
            const built = try c.w.runWith(try c.argv(args.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .path = try c.w.nodePath() });
            // A project whose build warns has its warnings in `_expected.diag`,
            // the same for every build (`tests/corpus/README.md`,
            // *Prerendered pages*): a data program `main` does not use.
            if (built.exit_code == 0 and c.goldenExists("diag")) {
                if (c.bless and i == 0) try c.expectGolden("diag", built.stderr);
                const want = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath("diag"), c.arena, .limited(world.max_stream_bytes));
                if (!std.mem.eql(u8, want, built.stderr)) {
                    detail("{s} [{s}]: the build's warnings differ from its _expected.diag\n--- stderr ---\n{s}\n", .{ c.fixture.name, b.out, built.stderr });
                    return error.GoldenMismatch;
                }
            } else if (built.exit_code != 0 or built.stderr.len != 0) {
                detail("{s} [{s}]: a browser/prerender project must build silently; it exited {d}\n--- stderr ---\n{s}\n", .{ c.fixture.name, b.out, built.exit_code, built.stderr });
                because("[{s}] build exit {d}: {s}", .{ b.out, built.exit_code, summarize(c.arena, built.stderr) });
                return error.BuildFailed;
            }
            if (c.w.exists(try std.fmt.allocPrint(c.arena, ".{s}.prerender", .{b.out})) or c.w.exists(try std.fmt.allocPrint(c.arena, ".{s}.data", .{b.out}))) {
                detail("{s} [{s}]: the build left its prerender tree or its data program's\n", .{ c.fixture.name, b.out });
                return error.PrerenderTreeLeft;
            }
            if (b.prerender) {
                // Every page the build wrote is a golden under `_expected/`,
                // by its path below `--out`, and there is no other
                // (`prerender.md` §7.4).
                var out_dir = try c.w.tmp.dir.openDir(c.w.io, b.out, .{ .iterate = true });
                defer out_dir.close(c.w.io);
                const written = try htmlPages(c.arena, c.w.io, out_dir);
                // The development build blesses; the release build's pages
                // are the same files.
                if (c.bless and b.pass == .dev) {
                    Io.Dir.cwd().deleteTree(testing.io, page_goldens) catch {};
                    for (written) |rel| {
                        const page = try out_dir.readFileAlloc(c.w.io, rel, c.arena, .limited(world.max_stream_bytes));
                        const golden = try std.fs.path.join(c.arena, &.{ page_goldens, rel });
                        try Io.Dir.cwd().createDirPath(testing.io, std.fs.path.dirname(golden).?);
                        try Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = golden, .data = page });
                        detail("blessed {s}\n", .{golden});
                    }
                } else {
                    var golden_dir = Io.Dir.cwd().openDir(testing.io, page_goldens, .{ .iterate = true }) catch |err| {
                        detail("{s}: cannot read goldens {s} ({t}); set BENI_WRITE_EXPECTED=1 to create them\n", .{ c.fixture.name, page_goldens, err });
                        return error.MissingGolden;
                    };
                    defer golden_dir.close(testing.io);
                    const expected_pages = try htmlPages(c.arena, testing.io, golden_dir);
                    const same_set = expected_pages.len == written.len and for (expected_pages, written) |x, y| {
                        if (!std.mem.eql(u8, x, y)) break false;
                    } else true;
                    if (!same_set) {
                        detail("{s} [{s}]: the build wrote the pages {s}, and {s} holds {s}\n", .{ c.fixture.name, b.out, try std.mem.join(c.arena, ", ", written), page_goldens, try std.mem.join(c.arena, ", ", expected_pages) });
                        because("[{s}] the pages differ", .{b.out});
                        return error.GoldenMismatch;
                    }
                    for (written) |rel| {
                        const page = try out_dir.readFileAlloc(c.w.io, rel, c.arena, .limited(world.max_stream_bytes));
                        const expected = try golden_dir.readFileAlloc(testing.io, rel, c.arena, .limited(world.max_stream_bytes));
                        if (!std.mem.eql(u8, expected, page)) {
                            detail("{s} [{s}]: the page {s} differs from {s}\n--- expected ---\n{s}\n--- actual ---\n{s}\n", .{ c.fixture.name, b.out, rel, page_goldens, expected, page });
                            because("[{s}] {s} differs", .{ b.out, rel });
                            return error.GoldenMismatch;
                        }
                    }
                }
            }
            const own_golden = !std.mem.eql(u8, goldens[i], "expected");
            plan.* = try c.checkedPlan(.{
                .pass = b.pass,
                .golden = goldens[i],
                .bless = c.bless and (i == 0 or (own_golden and !webgpu)),
                .out = b.out,
                .entry = try std.fmt.allocPrint(c.arena, "{s}/_main.mjs", .{b.out}),
                .skip = false,
            }, h, scripts[i]);
        }
        // The pages of one script run in one driver; a build with steps of
        // its own runs in a driver of its own.
        var shown: [builds.len]?world.Result = @splat(null);
        var runs: [builds.len]world.Result = undefined;
        var done: [builds.len]bool = @splat(false);
        for (0..builds.len) |first| {
            if (done[first]) continue;
            var entries: std.ArrayList(browser.Entry) = .empty;
            var members: std.ArrayList(usize) = .empty;
            for (first..builds.len) |j| {
                if (done[j] or !std.mem.eql(u8, scripts[j].name.?, scripts[first].name.?)) continue;
                done[j] = true;
                if (plans[j].skip) continue;
                try entries.append(c.arena, .{ .path = plans[j].entry, .html = true });
                try members.append(c.arena, j);
            }
            if (entries.items.len == 0) continue;
            const got = browser.driveAll(c.w, h, chrome_endpoint, entries.items, scripts[first].name, c.cfg.timeout_ms) catch |err| {
                detail("{s}: cannot run the pages ({t}); is node on PATH?\n", .{ c.fixture.name, err });
                return err;
            };
            for (members.items, 0..) |j, k| {
                shown[j] = got.pages[k];
                runs[j] = got.run;
            }
        }
        for (plans, 0..) |p, j| {
            if (p.digest != null) RunCounts.add(if (p.skip) &run_counts.skipped else &run_counts.stale);
            if (p.skip) continue;
            try c.pageVerdict(p, runs[j], shown[j]);
            // Verified: recorded from the transcript the verdict compared,
            // as `runPage` records its pages (its note on a blessing run).
            if (p.digest != null) try run_hash.record(testing.io, try run_hash.digestWith(c.arena, c.w, p.out, @tagName(p.pass), p.golden, (shown[j] orelse runs[j]).stdout, try browser.page(c.arena, h, scripts[j].bytes)));
        }
    }

    fn runPage(case: Case) !void {
        var c = case;
        // A page `test-webgpu` cannot run in a real browser, with its reason.
        if (c.cfg.webgpu and c.goldenExists("webgpu-skip")) {
            _ = browser.webgpu_tally.skipped.fetchAdd(1, .monotonic);
            return;
        }
        if (c.fixture.prerender) return c.runPrerender();
        var own: ?World = null;
        defer if (own) |*w| w.deinit();
        const platform = c.fixture.project and hasPlatformDir(try c.fixturePath());
        if (platform) {
            own = try World.init(testing.allocator, testing.io);
            c.w = &own.?;
            try c.w.copyTree(try c.fixturePath(), "_expected.");
        }
        const h = try browser.harness(testing.io);
        const platform_arg = if (platform)
            "--platform=platform"
        else if (c.fixture.platform) |name|
            try std.fmt.allocPrint(c.arena, "--platform={s}", .{name})
        else blk: {
            try browser.writePlatform(c.arena, c.w, h);
            break :blk "--platform=" ++ browser.platform_dir;
        };
        const sources = try c.writeSources();
        // The v1/v2 parity of the page's program (§7.2), from one dump. Its
        // value-fuzz case (`Fixture.values`) is the same program on the same
        // platform, and its page case has made this dump already.
        if (c.cfg.v2Net() and c.cfg.chrome == null and !c.fixture.values and c.cfg.runs(Kind.browser.partOf(.dev))) try c.runV2Parity(platform_arg, sources, platform, h);

        // The steps, copied into the project under the name the driver
        // reports a step by.
        const steps_path = try c.goldenPath("steps");
        const steps: ?[]const u8 = Io.Dir.cwd().readFileAlloc(testing.io, steps_path, c.arena, .limited(world.max_stream_bytes)) catch |err| switch (err) {
            error.FileNotFound => null,
            else => return err,
        };
        const steps_name = std.fs.path.basename(steps_path);
        if (steps) |bytes| try c.w.write(steps_name, bytes);
        const script: Script = .{ .name = if (steps != null) steps_name else null, .bytes = steps orelse "" };

        // A page that v3 must refuse (`.sanitize-lists-v3-refuses`), on a
        // chain v3 judges (`"ownership": "v3"`, `boundary.md` §5.2): its
        // plain build is refused, with exactly the writes the file names,
        // and there is no page to run. On any other chain the page runs.
        if (c.goldenExists("sanitize-lists-v3-refuses")) if (try c.ownershipRefusals(platform_arg, &.{}, sources)) |got| {
            const want = try c.expectedRefusals("sanitize-lists-v3-refuses");
            if (!std.mem.eql(u8, got, want)) {
                detail("{s}: its build refuses, but not what sanitize-lists-v3-refuses names\n--- expected ---\n{s}--- refused ---\n{s}", .{ c.fixture.name, want, got });
                because("[out] the build refuses other writes than sanitize-lists-v3-refuses names", .{});
                return error.SanitisedRefusalDiffers;
            }
            _ = try c.v3Page(platform_arg, sources);
            return;
        };

        if (c.fixture.values) return c.valueFuzz(h, script, sources, platform_arg);

        // Both builds first, then every page that must run in one Node
        // process (`browser.driveAll`), then each page's verdict.
        // A failure is reported in the order a page at a time would meet
        // it: a release build that fails waits for the development page.
        // The third page is the development build again with its listener
        // subscriptions in fibers (`fiberPlan`), when it has any.
        var pages: [3]?PagePlan = @splat(null);
        var release_error: ?anyerror = null;
        const passes = [_]RunPass{ .dev, .release };
        const slots = [_]usize{ 0, 1 };
        for (passes, slots) |pass, slot| {
            const release = pass == .release;
            var args: std.ArrayList([]const u8) = .empty;
            try args.appendSlice(c.arena, &.{ "build", platform_arg });
            if (c.cfg.mode == .pending) try args.append(c.arena, "--diagnostics=json");
            if (release) try args.appendSlice(c.arena, &.{ "--release", "--allow-debug", "--check-call-graph" });
            try args.append(c.arena, try std.fmt.allocPrint(c.arena, "--out={s}", .{pageOut(pass)}));
            try args.appendSlice(c.arena, try buildPaths(c.arena, sources));
            pages[slot] = c.pagePlan(pass, args.items, h, script) catch |err| blk: {
                if (pass == .dev) return err;
                if (release_error == null) release_error = err;
                break :blk null;
            };
        }
        if (pages[0]) |dev| pages[2] = try c.fiberPlan(dev, h, script);
        // `BENI_IN_PLACE`'s pages, for a page of `browser-inline`.
        const in_browser_inline = !platform and c.fixture.platform != null and std.mem.eql(u8, c.fixture.platform.?, "browser-inline");
        const differential: [4]?PagePlan = if (pages[0] != null and in_browser_inline) try c.differentialPages(platform_arg, sources) else @splat(null);
        // A page with a `.sanitize-lists-v3` file (its reason), on any
        // platform: built under the ownership prototype and the list
        // sanitiser (`v3Page`), against the same golden.
        const v3_pages = [1]?PagePlan{if (pages[0] != null and (c.goldenExists("sanitize-lists-v3") or c.goldenExists("sanitize-lists-v3-refuses"))) try c.v3Page(platform_arg, sources) else null};
        if (pages[0] != null and c.goldenExists("sanitize-lists-refuses")) try c.v1Refuses(platform_arg, sources);
        if (pages[0] != null) try c.checkCompiledSchemas(pageOut(.dev));
        // The page fuzzer (browser-direct.md §8.3): the fixture's two builds
        // replayed against each other on random sequences, in the same Node
        // process, after the pages.
        const fuzz_plan: ?FuzzPlan = if (try c.fuzzPair(pages, script, sources, platform_arg)) |pair| try c.fuzzPlan(pair, h, FuzzPlan.pair_spec) else null;
        var entries: std.ArrayList(browser.Entry) = .empty;
        for (pages) |plan| if (plan) |p| if (!p.skip) try entries.append(c.arena, .{ .path = p.entry, .fiber = p.pass == .dev_fiber });
        for (differential) |plan| if (plan) |p| try entries.append(c.arena, .{ .path = p.entry });
        for (v3_pages) |plan| if (plan) |p| try entries.append(c.arena, .{ .path = p.entry });
        if (fuzz_plan) |f| if (!f.skip) try entries.append(c.arena, .{ .path = FuzzPlan.pair_spec, .fuzz = true });
        var shown: browser.Pages = .{ .run = undefined, .pages = &.{} };
        if (entries.items.len != 0) {
            shown = browser.driveAll(c.w, h, chrome_endpoint, entries.items, script.name, c.cfg.timeout_ms) catch |err| {
                detail("{s}: cannot run the pages ({t}); is node on PATH?\n", .{ c.fixture.name, err });
                return err;
            };
        }
        var next: usize = 0;
        for (pages) |plan| {
            const p = plan orelse continue;
            if (p.digest != null) RunCounts.add(if (p.skip) &run_counts.skipped else &run_counts.stale);
            if (p.skip) continue;
            const page = shown.pages[next];
            next += 1;
            try c.pageVerdict(p, shown.run, page);
            // Verified: the golden holds exactly what the page showed. The
            // digest recorded is of the transcript the verdict compared, not
            // of the golden `checkedPlan` read before the pages ran: a
            // blessing run writes the development page's golden first, and
            // the release page is compared with that one, so its digest must
            // cover the golden it showed, not the one the blessing replaced.
            if (p.digest != null) try run_hash.record(testing.io, try run_hash.digestWith(c.arena, c.w, p.out, @tagName(p.pass), p.golden, (page orelse shown.run).stdout, try browser.page(c.arena, h, script.bytes)));
        }
        for (differential) |plan| {
            const p = plan orelse continue;
            const page = shown.pages[next];
            next += 1;
            try c.pageVerdict(p, shown.run, page);
        }
        for (v3_pages) |plan| {
            const p = plan orelse continue;
            const page = shown.pages[next];
            next += 1;
            try c.pageVerdict(p, shown.run, page);
        }
        if (release_error) |err| return err;
        if (fuzz_plan) |f| {
            if (f.checked) RunCounts.add(if (f.skip) &run_counts.skipped else &run_counts.stale);
            if (!f.skip) {
                try c.fuzzVerdict(f, shown.run, shown.pages[next]);
                if (f.checked) try run_hash.record(testing.io, f.digest);
            }
        }
    }

    /// A `browser/` fixture's steps: the file's name in the project, null
    /// when it has none, and its bytes (empty then).
    const Script = struct { name: ?[]const u8, bytes: []const u8 };

    /// Where a page's build is written: one directory per build, since the
    /// driver's one Node process answers a second import of a file from
    /// the first.
    fn pageOut(pass: RunPass) []const u8 {
        return switch (pass) {
            .release => "release",
            else => "out",
        };
    }

    /// One build of a `browser/` fixture, ready for its page: what the
    /// page is checked against, and whether it need not run at all.
    const PagePlan = struct {
        pass: RunPass,
        golden: []const u8,
        bless: bool,
        out: []const u8,
        entry: []const u8,
        /// The cache holds this build's digest: the page is not run.
        skip: bool = false,
        /// The digest looked up (`checkedPlan`), counted `skipped` or
        /// `stale` when the page's turn comes and recorded once the page
        /// matched; null when none was — a blessing run, pending mode, no
        /// golden — and then nothing is counted or recorded.
        digest: ?[]const u8 = null,
    };

    /// One build of a `browser/` fixture. The golden is `.expected`, or the
    /// build's own `.release-expected`, or under Chrome the fixture's
    /// `.chrome-expected` when it has one. The page is skipped when the
    /// cache holds this build's digest.
    fn pagePlan(c: Case, pass: RunPass, args: []const []const u8, h: browser.Harness, script: Script) !PagePlan {
        const plan = try c.builtPage(pass, pageOut(pass), args);
        return c.checkedPlan(plan, h, script);
    }

    /// `pagePlan`'s build, written to `out`, and its page's golden: the
    /// plan before its digest is looked for.
    fn builtPage(c: Case, pass: RunPass, out: []const u8, args: []const []const u8) !PagePlan {
        const pass_name = @tagName(pass);
        const built = try c.inProject(args);
        if (built.exit_code != 0) {
            if (c.cfg.mode == .pending) classify("{s}: {s}", .{ pass_name, failSignature(c.arena, built) });
            detail("{s} [{s}]: build failed\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, pass_name, built.stdout, built.stderr });
            because("[{s}] build exit {d}: {s}: {s}", .{ pass_name, built.exit_code, summarize(c.arena, built.stderr), messageHead(c.arena, built.stderr) });
            return error.BuildFailed;
        }
        if (!try c.warningsAccounted(built.stderr)) {
            detail("{s} [{s}]: a browser fixture must compile with no diagnostics but those of its .diag\n--- stderr ---\n{s}\n", .{ c.fixture.name, pass_name, built.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
        const chrome = c.cfg.chrome != null;
        const golden = if (c.cfg.webgpu and c.goldenExists("webgpu-expected"))
            "webgpu-expected"
        else if (chrome and c.goldenExists("chrome-expected"))
            "chrome-expected"
        else if (pass == .release and c.goldenExists("release-expected"))
            "release-expected"
        else
            "expected";
        // `expected` is the development build's golden: a release build
        // that disagrees with it is the finding, so only a build's own
        // golden is blessed by it.
        const bless = c.bless and (std.mem.eql(u8, golden, "chrome-expected") or std.mem.eql(u8, golden, "webgpu-expected") or
            (!chrome and (pass == .dev or !std.mem.eql(u8, golden, "expected"))));
        return .{
            .pass = pass,
            .golden = golden,
            .bless = bless,
            .out = out,
            .entry = try std.fmt.allocPrint(c.arena, "{s}/_main.mjs", .{out}),
            .skip = false,
        };
    }

    /// A page with a `.sanitize-lists-refuses` file: a fixed soundness
    /// defect, as `.sanitize-lists-v3-refuses` is, for the ownership
    /// checker v1. It must refuse exactly the writes the file names. The
    /// page of the default build runs as every page does.
    fn v1Refuses(c: Case, platform_arg: []const u8, sources: []const []const u8) !void {
        const flags: []const []const u8 = &.{"--ownership-everywhere"};
        if (try c.ownershipRefusals(platform_arg, flags, sources)) |got| {
            const want = try c.expectedRefusals("sanitize-lists-refuses");
            if (std.mem.eql(u8, got, want)) return;
            detail("{s}: v1 refuses, but not what sanitize-lists-refuses names\n--- expected ---\n{s}--- refused ---\n{s}", .{ c.fixture.name, want, got });
            because("[v1] refuses other writes than sanitize-lists-refuses names", .{});
            return error.SanitisedRefusalDiffers;
        }
        detail("{s}: v1 accepts a page it must refuse (sanitize-lists-refuses)\n", .{c.fixture.name});
        because("[v1] accepts a page it must refuse", .{});
        return error.SanitisedRefusalAccepted;
    }

    /// The page of a fixture with a `.sanitize-lists-v3` file (its reason):
    /// the program built under the ownership prototype with its check
    /// enforced (`--ownership=v3 --ownership-everywhere`) and under the list
    /// stale-read sanitiser, against `.expected`. Every list write the
    /// prototype accepts runs on a copy and poisons the list it wrote, so a
    /// runtime that kept a list from a hole and reads it after `update`
    /// wrote it traps (`boundary.md` §9.4.8). The build must wrap a list
    /// write, or the page tests nothing. Never blessed, never cached.
    ///
    /// A page with a `.sanitize-lists-v3-refuses` file instead is a fixed
    /// soundness defect: the prototype must refuse exactly the writes it
    /// names, and there is no page to run. When the prototype accepts the
    /// program, the case fails.
    fn v3Page(c: Case, platform_arg: []const u8, sources: []const []const u8) !?PagePlan {
        const out = "out-lists-v3";
        const flags: []const []const u8 = &.{ "--ownership=v3", "--ownership-everywhere" };
        if (c.goldenExists("sanitize-lists-v3-refuses")) {
            if (try c.ownershipRefusals(platform_arg, flags, sources)) |got| {
                const want = try c.expectedRefusals("sanitize-lists-v3-refuses");
                if (std.mem.eql(u8, got, want)) return null;
                detail("{s}: v3 refuses, but not what sanitize-lists-v3-refuses names\n--- expected ---\n{s}--- refused ---\n{s}", .{ c.fixture.name, want, got });
                because("[" ++ out ++ "] v3 refuses other writes than sanitize-lists-v3-refuses names", .{});
                return error.SanitisedRefusalDiffers;
            }
            detail("{s}: v3 accepts a page it must refuse (sanitize-lists-v3-refuses)\n", .{c.fixture.name});
            because("[" ++ out ++ "] v3 accepts a page it must refuse", .{});
            return error.SanitisedRefusalAccepted;
        }
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(c.arena, &.{ "build", platform_arg, "--ownership=v3", "--ownership-everywhere", "--sanitize-lists", "--out=" ++ out });
        try args.appendSlice(c.arena, try buildPaths(c.arena, sources));
        var plan = try c.builtPage(.dev, out, args.items);
        plan.bless = false;
        if (!c.w.exists(out ++ "/_core/_sanitize.mjs")) {
            detail("{s}: its .sanitize-lists-v3 build writes no list in place, so its page tests nothing\n", .{c.fixture.name});
            because("[" ++ out ++ "] no list written in place", .{});
            return error.SanitisedNothing;
        }
        return plan;
    }

    /// The differential pages of `BENI_IN_PLACE` (`Config.in_place`) for a
    /// page built for `browser-inline`, the one browser platform whose
    /// records and lists are judged in place (`ownership-v2.md` §8, S0):
    /// the records written in place under the record sanitiser, as they
    /// ship and as a release ships them, or the lists under the list
    /// sanitiser. Each is a build of its own directory, run whatever the
    /// run-hash cache says, and never blessed. None when the ownership
    /// checker refuses the program under the pass's flags.
    fn differentialPages(c: Case, platform_arg: []const u8, sources: []const []const u8) ![4]?PagePlan {
        var plans: [4]?PagePlan = @splat(null);
        const Pass = struct { pass: RunPass, out: []const u8, flags: []const []const u8 };
        const passes: []const Pass = switch (c.cfg.in_place) {
            .none => return plans,
            .records => blk: {
                if (try c.ownershipRefuses(platform_arg, &.{"--records-in-place"}, sources)) return plans;
                break :blk &.{
                    .{ .pass = .dev, .out = "out-in-place", .flags = &.{ "--records-in-place", "--sanitize-records" } },
                    .{ .pass = .dev, .out = "out-stores", .flags = &.{"--records-in-place"} },
                    .{ .pass = .release, .out = "release-stores", .flags = &.{ "--records-in-place", "--release", "--allow-debug", "--check-call-graph" } },
                };
            },
            // `browser-inline` enforces as an in-place platform: no flag
            // makes it.
            .lists => &.{.{ .pass = .dev, .out = "out-lists", .flags = &.{"--sanitize-lists"} }},
            .lists_v2 => &.{.{ .pass = .dev, .out = "out-lists-v2", .flags = &.{ "--ownership=v2", "--sanitize-lists" } }},
            // No sweep: a page asks for its v3 page with a file (`v3Page`).
            .lists_v3 => return plans,
        };
        for (passes, 0..) |d, i| {
            var args: std.ArrayList([]const u8) = .empty;
            try args.appendSlice(c.arena, &.{ "build", platform_arg });
            try args.appendSlice(c.arena, d.flags);
            try args.append(c.arena, try std.fmt.allocPrint(c.arena, "--out={s}", .{d.out}));
            try args.appendSlice(c.arena, try buildPaths(c.arena, sources));
            var plan = try c.builtPage(d.pass, d.out, args.items);
            plan.bless = false;
            if (c.cfg.in_place == .lists) try c.checkSanitisedSites(platform_arg, &.{}, sources, d.out, "v1");
            if (c.cfg.in_place == .lists_v2) try c.checkSanitisedSites(platform_arg, &.{"--ownership=v2"}, sources, d.out, "v2");
            plans[i] = plan;
        }
        return plans;
    }

    /// The development build's page again, its test hook set so every
    /// listener subscription runs in a fiber (`boundary.md` §9.8.5), against
    /// the same golden, which it never blesses — or null when the build
    /// carries no hook: it has no listener subscription. The build is
    /// copied to a directory of its own first, because the driver's one
    /// Node process has already loaded the development build's modules
    /// once, and an import of the same files would answer from that.
    fn fiberPlan(c: Case, dev: PagePlan, h: browser.Harness, script: Script) !?PagePlan {
        const out = "out-fiber";
        // A project may be one an earlier fixture used: nothing of its copy
        // may stay in this one's.
        try c.w.tmp.dir.deleteTree(c.w.io, out);
        const files = try c.w.listFiles(dev.out);
        var hooked = false;
        for (files) |rel| {
            const bytes = try c.w.tmp.dir.readFileAlloc(c.w.io, try std.fs.path.join(c.arena, &.{ dev.out, rel }), c.arena, .limited(world.max_stream_bytes));
            if (std.mem.endsWith(u8, rel, ".mjs") and std.mem.indexOf(u8, bytes, browser.fiber_hook) != null) hooked = true;
            try c.w.write(try std.fs.path.join(c.arena, &.{ out, rel }), bytes);
        }
        if (!hooked) return null;
        var plan = dev;
        plan.pass = .dev_fiber;
        plan.out = out;
        plan.entry = out ++ "/_main.mjs";
        plan.bless = false;
        plan.skip = false;
        plan.digest = null;
        return try c.checkedPlan(plan, h, script);
    }

    /// `plan` with its digest, skipped when its output tree, golden, DOM,
    /// driver and script were verified together before. Chrome always
    /// runs; a blessing run and pending mode look nothing up.
    fn checkedPlan(c: Case, plan: PagePlan, h: browser.Harness, script: Script) !PagePlan {
        // happy-dom has no Worker implementation; both builds still run.
        if (c.cfg.chrome == null and c.goldenExists("chrome-only")) {
            var skipped = plan;
            skipped.skip = true;
            return skipped;
        }
        if (c.cfg.mode == .strict and !plan.bless and c.cfg.chrome == null) {
            if (Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(plan.golden), c.arena, .limited(world.max_stream_bytes))) |bytes| {
                var checked = plan;
                checked.digest = try run_hash.digestWith(c.arena, c.w, plan.out, @tagName(plan.pass), plan.golden, bytes, try browser.page(c.arena, h, script.bytes));
                checked.skip = try run_hash.verified(testing.io, checked.digest.?);
                return checked;
            } else |_| {
                // No golden: the comparison below reports it.
            }
        }
        return plan;
    }

    /// The two builds the page fuzzer replays against each other
    /// (browser-direct.md §8.3), or null: a `browser/tea/` or
    /// `browser/inline/` page's (`Fixture.fuzzed`) development and release
    /// builds, which must behave alike (backend.md
    /// §9) — in its page case, and with messages as values in its
    /// value-fuzz case.
    ///
    /// Messages go as values only between two `--fuzz` builds
    /// (browser-direct.md §8.3, amended 2026-10-09): such a build keeps
    /// every constructor of the message type and takes the development
    /// representation, in release too. So when the compiler has the flag,
    /// the pair is two more builds made with it, and the message types are
    /// dumped; until then it is two development builds, and the fuzz is
    /// view and host events.
    ///
    /// Null under Chrome (`zig build test-browser`), which fuzzes nothing.
    fn fuzzPair(c: Case, pages: [3]?PagePlan, script: Script, sources: []const []const u8, platform_arg: []const u8) !?browser.Fuzz {
        // Chrome runs a page case's pages and no fuzz: the fuzz runs under
        // happy-dom in the gates alone (the owner, 2026-11-09, #2340).
        if (c.cfg.chrome != null) return null;
        if (!c.fixture.fuzzed) return null;
        // A page case fuzzes the two pages it built; a value-fuzz case
        // (every page's second, `no_value_fuzz`) built none and builds its pair.
        if (!c.fixture.values and (pages[0] == null or pages[1] == null)) return null;
        var pair: browser.Fuzz = .{ .a = pageOut(.dev), .b = pageOut(.release), .label_a = "development", .label_b = "release" };
        // What each side is built with: the fixture's own platform,
        // `platform/` when it has one.
        const sides = [2][]const []const u8{ &.{platform_arg}, &.{ platform_arg, "--release", "--allow-debug", "--check-call-graph" } };
        pair.script = script.name;
        // Messages as values cost a page two more builds and a dump
        // (browser-direct.md §8.3, amended for S1): the gates send them on
        // a `browser/tea/` pair in its value-fuzz case, and in `zig build
        // fuzz`'s sweep.
        const sweep = c.cfg.fuzz_seeds != null or c.cfg.fuzz_steps != null;
        if (!c.fixture.values and !sweep) return pair;
        const flag = try fuzzFlag(c);
        // Without the flag a `browser/tea/` pair is the page case's own two
        // builds; a value-fuzz case built no pages, so it builds its pair.
        if (!flag and !c.fixture.values) return pair;
        for (sides, [_][]const u8{ "fuzz-a", "fuzz-b" }) |side, out| {
            var args: std.ArrayList([]const u8) = .empty;
            try args.appendSlice(c.arena, &.{"build"});
            try args.appendSlice(c.arena, side);
            if (flag) try args.append(c.arena, "--fuzz");
            try args.append(c.arena, try std.fmt.allocPrint(c.arena, "--out={s}", .{out}));
            try args.appendSlice(c.arena, try buildPaths(c.arena, sources));
            const built = try c.inProject(args.items);
            if (built.exit_code != 0) {
                detail("{s} [fuzz]: the fuzz build failed\n{s}\n", .{ c.fixture.name, built.stderr });
                because("[fuzz] build exit {d}: {s}", .{ built.exit_code, summarize(c.arena, built.stderr) });
                return error.BuildFailed;
            }
        }
        pair.a = "fuzz-a";
        pair.b = "fuzz-b";
        if (!flag) return pair;
        var dump: std.ArrayList([]const u8) = .empty;
        // One path: a project's directory, whose modules import each other,
        // or the one file.
        try dump.appendSlice(c.arena, &.{ "dump", "--stage=writes", "--msg-types", platform_arg });
        // A project with a platform of its own and one module names it:
        // `.` would take the platform's files for the project's.
        // Any other project's modules are dumped from a directory holding
        // only them: the world is the worker's, shared by every case it
        // runs, so `.` would also take the modules earlier cases left (and
        // `dump` takes one path).
        if (c.fixture.project and sources.len == 1 and hasPlatformDir(try c.fixturePath())) {
            try dump.appendSlice(c.arena, sources);
        } else if (c.fixture.project) {
            const dir = "_msg-types";
            try c.w.tmp.dir.deleteTree(c.w.io, dir);
            for (sources) |name| try c.w.write(try std.fs.path.join(c.arena, &.{ dir, name }), try c.w.read(name));
            // And the files a module imports as text
            // (`import "./assets/words.txt"`): every file of the project
            // that is no module, no golden and not in its `platform/`.
            {
                const root = try c.fixturePath();
                var top = try Io.Dir.cwd().openDir(testing.io, root, .{ .iterate = true });
                defer top.close(testing.io);
                var walker = try top.walk(testing.allocator);
                defer walker.deinit();
                while (try walker.next(testing.io)) |entry| {
                    if (entry.kind != .file or std.mem.endsWith(u8, entry.basename, ".beni") or std.mem.startsWith(u8, entry.basename, "_expected.")) continue;
                    if (std.mem.startsWith(u8, entry.path, "platform" ++ std.fs.path.sep_str)) continue;
                    const bytes = try Io.Dir.cwd().readFileAlloc(testing.io, try std.fs.path.join(c.arena, &.{ root, entry.path }), c.arena, .limited(world.max_stream_bytes));
                    try c.w.write(try std.fs.path.join(c.arena, &.{ dir, entry.path }), bytes);
                }
            }
            try dump.append(c.arena, dir);
        } else try dump.append(c.arena, sources[0]);
        const dumped = try c.inProject(dump.items);
        // Gone once read, so no later case finds its copies; deleted
        // before writing too, after a run stopped in between.
        try c.w.tmp.dir.deleteTree(c.w.io, "_msg-types");
        if (dumped.exit_code != 0) {
            detail("{s} [fuzz]: the message types dump failed\n{s}\n", .{ c.fixture.name, dumped.stderr });
            return error.MsgTypesDumpFailed;
        }
        try c.w.write("_types.jsonl", dumped.stdout);
        pair.types = "_types.jsonl";
        return pair;
    }

    /// A page's value-fuzz case (`Fixture.values`): the pair `fuzzPair`
    /// builds, fuzzed in one Node process, with a digest of its own beside
    /// the page case's. A `browser/inline/` page's case also plays the page
    /// on `browser-reference` (`Fixture.oracle`, `oraclePlan`): a second
    /// spec with a digest of its own, in the same Node process.
    fn valueFuzz(c: Case, h: browser.Harness, script: Script, sources: []const []const u8, platform_arg: []const u8) !void {
        if (c.fixture.oracle_only) return c.oracleOnly(h, script, sources, platform_arg);
        const pair = try c.fuzzPair(@splat(null), script, sources, platform_arg) orelse return;
        return c.fuzzSpecs(h, script, .{
            try c.fuzzPlan(pair, h, FuzzPlan.pair_spec),
            if (c.fixture.oracle) |ignore| try c.oraclePlan(pair, ignore, h, sources) else null,
        });
    }

    /// The case of a page with no value-fuzz case (`Fixture.oracle_only`):
    /// its development `--fuzz` build, side a, and the run against
    /// `browser-reference` alone, on view and host events and the page's
    /// script, with no message as a value (`browser-reference.md` §8).
    fn oracleOnly(c: Case, h: browser.Harness, script: Script, sources: []const []const u8, platform_arg: []const u8) !void {
        if (c.cfg.chrome != null) return;
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(c.arena, &.{ "build", platform_arg });
        if (try fuzzFlag(c)) try args.append(c.arena, "--fuzz");
        try args.append(c.arena, "--out=fuzz-a");
        try args.appendSlice(c.arena, try buildPaths(c.arena, sources));
        const built = try c.inProject(args.items);
        if (built.exit_code != 0) {
            detail("{s} [oracle]: the fuzz build failed\n{s}\n", .{ c.fixture.name, built.stderr });
            because("[oracle] build exit {d}: {s}", .{ built.exit_code, summarize(c.arena, built.stderr) });
            return error.BuildFailed;
        }
        const pair: browser.Fuzz = .{ .a = "fuzz-a", .b = "fuzz-a", .label_a = "development", .label_b = "development", .script = script.name };
        return c.fuzzSpecs(h, script, .{ null, try c.oraclePlan(pair, c.fixture.oracle orelse &.{}, h, sources) });
    }

    /// Play the specs of `plans` that the cache does not hold in one Node
    /// process, and record each that agreed.
    fn fuzzSpecs(c: Case, h: browser.Harness, script: Script, plans: [2]?FuzzPlan) !void {
        var entries: std.ArrayList(browser.Entry) = .empty;
        var running: std.ArrayList(FuzzPlan) = .empty;
        for (plans) |maybe| if (maybe) |plan| {
            if (plan.checked) RunCounts.add(if (plan.skip) &run_counts.skipped else &run_counts.stale);
            if (plan.skip) continue;
            try entries.append(c.arena, .{ .path = plan.spec, .fuzz = true });
            try running.append(c.arena, plan);
        };
        if (entries.items.len == 0) return;
        // The sweep's fifty seeds of sixty steps are a hundred times the
        // gates' one of thirty: the time a run may take grows with them.
        const sweep = c.cfg.fuzz_seeds != null or c.cfg.fuzz_steps != null;
        const timeout_ms = if (sweep) c.cfg.timeout_ms * 10 else c.cfg.timeout_ms;
        const shown = browser.driveAll(c.w, h, chrome_endpoint, entries.items, script.name, timeout_ms) catch |err| {
            detail("{s}: cannot run the page fuzzer ({t}); is node on PATH?\n", .{ c.fixture.name, err });
            return err;
        };
        // Each spec's verdict, and the record of each that agreed, before
        // the first failure is returned.
        var failed: ?anyerror = null;
        for (running.items, 0..) |plan, k| {
            c.fuzzVerdict(plan, shown.run, if (k < shown.pages.len) shown.pages[k] else null) catch |err| {
                if (failed == null) failed = err;
                continue;
            };
            if (plan.checked) try run_hash.record(testing.io, plan.digest);
        }
        if (failed) |err| return err;
    }

    /// The run against `browser-reference` (`browser-reference.md` §7):
    /// side a is `pair`'s development `--fuzz` build of `browser-inline`,
    /// side b a development `--fuzz` build of the same sources by the
    /// compiler that carries the reference (`BENI_REFERENCE_EXE`, §2), for
    /// `browser-reference` or, for a project with a platform layer of its
    /// own, for a copy of that layer that names `browser-reference` where
    /// it names `browser-inline` (§7.1). The message types are side a's
    /// dump; `ignore` the page's log patterns (§7.5).
    fn oraclePlan(c: Case, pair: browser.Fuzz, ignore: []const []const u8, h: browser.Harness, sources: []const []const u8) !FuzzPlan {
        const exe_path = std.testing.environ.getAlloc(c.arena, "BENI_REFERENCE_EXE") catch return error.NoReferenceCompiler;
        if (exe_path.len == 0) return error.NoReferenceCompiler;
        const exe = try Io.Dir.cwd().realPathFileAlloc(testing.io, exe_path, c.arena);
        var platform_arg: []const u8 = "--platform=" ++ reference_platform;
        if (c.fixture.project and hasPlatformDir(try c.fixturePath())) {
            const layer = "platform-reference";
            try c.w.tmp.dir.deleteTree(c.w.io, layer);
            try c.w.copyTreeInto(try std.fs.path.join(c.arena, &.{ try c.fixturePath(), "platform" }), layer, "_expected.");
            const manifest = try std.fs.path.join(c.arena, &.{ layer, "beni.json" });
            const named = try c.w.read(manifest);
            const inline_name = "\"browser-inline\"";
            // Exactly once, the layer's `platforms`: a second mention would be
            // rewritten too, unseen.
            if (std.mem.count(u8, named, inline_name) != 1) {
                detail("{s} [oracle]: its platform layer names `browser-inline` {d} times, and the run puts `browser-reference` in the place of the one its `platforms` names: list it in {s} with why it cannot be retargeted (browser-reference.md §7.1)\n", .{ c.fixture.name, std.mem.count(u8, named, inline_name), no_oracle });
                return error.OracleLayerNotRetargeted;
            }
            try c.w.write(manifest, try std.mem.replaceOwned(u8, c.arena, named, inline_name, "\"" ++ reference_platform ++ "\""));
            platform_arg = "--platform=" ++ layer;
        }
        const out = "fuzz-reference";
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(c.arena, &.{ "build", platform_arg, "--fuzz", "--out=" ++ out });
        try args.appendSlice(c.arena, try buildPaths(c.arena, sources));
        const built = try c.w.runWith(try c.argv(args.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .exe = exe });
        if (built.exit_code != 0) {
            detail("{s} [oracle]: the browser-reference build failed\n{s}\n", .{ c.fixture.name, built.stderr });
            because("[oracle] build exit {d}: {s}", .{ built.exit_code, summarize(c.arena, built.stderr) });
            return error.BuildFailed;
        }
        var oracle = pair;
        oracle.b = out;
        oracle.label_a = "browser-inline";
        oracle.label_b = reference_platform;
        oracle.ignore = ignore;
        oracle.crash = .own;
        oracle.oracle = true;
        // A page whose page case runs in Chrome only (happy-dom has no
        // `Worker`): its script waits for what happy-dom cannot do, so only
        // its seed is played (§7.2, amended 2026-12-11).
        oracle.play_script = !c.goldenExists("chrome-only");
        var plan = try c.fuzzPlan(oracle, h, FuzzPlan.oracle_spec);
        // Side a replays itself: the value fuzz beside it proves that of
        // the same build, so the oracle does not play its seed twice.
        plan.pair.replay = false;
        try browser.writeFuzzSpec(c.arena, c.w, plan.pair, FuzzPlan.oracle_spec);
        return plan;
    }

    var fuzz_flag_mutex: Io.Mutex = .init;
    var fuzz_flag: ?bool = null;

    /// Whether the compiler under test has `build --fuzz`: asked once per
    /// process, of a build with no path, which the flag's parser answers
    /// before it looks for one.
    fn fuzzFlag(c: Case) !bool {
        fuzz_flag_mutex.lockUncancelable(testing.io);
        defer fuzz_flag_mutex.unlock(testing.io);
        if (fuzz_flag) |known| return known;
        const r = try c.inProject(&.{ "build", "--platform=browser-tea", "--fuzz" });
        fuzz_flag = std.mem.indexOf(u8, r.stderr, "unknown option '--fuzz'") == null;
        return fuzz_flag.?;
    }

    /// A fixture's page fuzz: what it compares, its digest, and whether the
    /// cache holds it (then it does not run).
    const FuzzPlan = struct {
        pair: browser.Fuzz,
        digest: []const u8,
        skip: bool,
        /// Its digest was looked up (counted `skipped` or `stale`, and
        /// recorded once the fuzz agreed).
        checked: bool,

        /// Its spec's file in the project (`browser.writeFuzzSpec`).
        spec: []const u8,

        /// The spec files: a pair's, and an oracle's (`oraclePlan`).
        const pair_spec = "_fuzz.json";
        const oracle_spec = "_oracle.json";
    };

    /// The fuzz of `gate`, at the gates' length unless `BENI_FUZZ_SEEDS`
    /// or `BENI_FUZZ_STEPS` asks for a longer one, which no digest covers.
    fn fuzzPlan(c: Case, gate: browser.Fuzz, h: browser.Harness, spec: []const u8) !FuzzPlan {
        var pair = gate;
        if (c.cfg.fuzz_seeds) |s| pair.seeds = s;
        if (c.cfg.fuzz_steps) |n| pair.steps = n;
        const sweep = c.cfg.fuzz_seeds != null or c.cfg.fuzz_steps != null;
        const checking = c.cfg.mode == .strict and c.cfg.chrome == null and !sweep;
        // A verdict that may be recorded, or a sweep's, proves the page
        // replays itself first.
        pair.replay = checking or sweep;
        try browser.writeFuzzSpec(c.arena, c.w, pair, spec);
        const digest = try browser.fuzzDigest(c.arena, c.w, h, pair);
        return .{ .pair = pair, .digest = digest, .skip = checking and try run_hash.verified(testing.io, digest), .checked = checking, .spec = spec };
    }

    /// The fuzz's report (`report`, null when the driver's `run` stopped
    /// before it): nothing for a run that agreed; a difference fails the
    /// case with the fuzzer's report — the seed, the step, the sequence
    /// and where the two DOMs differ.
    fn fuzzVerdict(c: Case, plan: FuzzPlan, driver: world.Result, report: ?world.Result) !void {
        const r = report orelse {
            detail("{s}: the page fuzzer did not finish\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, driver.stdout, driver.stderr });
            because("[fuzz] the driver stopped", .{});
            return error.FuzzDidNotFinish;
        };
        if (r.exit_code != 0) {
            detail("{s}: the page fuzzer ({s} against {s}) ended with {d}\n{s}{s}", .{
                c.fixture.name, plan.pair.label_a, plan.pair.label_b, r.exit_code, r.stdout, r.stderr,
            });
            because("[fuzz] {s} and {s} differ", .{ plan.pair.label_a, plan.pair.label_b });
            return error.FuzzDifference;
        }
    }

    /// One build's page, as `browser.driveAll` ran it (`page`, null when
    /// the driver's `run` stopped before it), against its golden.
    fn pageVerdict(c: Case, plan: PagePlan, driver: world.Result, page: ?world.Result) !void {
        const pass_name = @tagName(plan.pass);
        const chrome = c.cfg.chrome != null;
        const golden = plan.golden;
        const bless = plan.bless;
        // No report: the driver stopped before the page ran — it refused its
        // arguments or the steps, or ran out of time — and says why as it
        // would have for this page alone.
        const shown = page orelse driver;
        // `test-webgpu` on a host with no adapter: the driver ran no step.
        if (c.cfg.webgpu and shown.exit_code == 0 and std.mem.startsWith(u8, shown.stdout, browser.webgpu_unsupported)) {
            _ = browser.webgpu_tally.unsupported.fetchAdd(1, .monotonic);
            return;
        }
        // Exit 1 is the page failing (an uncaught exception, a step that
        // could not run), with the page until then on stdout; anything else
        // is the driver refusing its arguments or the steps.
        if (shown.exit_code == 1) {
            detail(
                "{s} [{s}]: the page failed in {s}\n{s}\n--- the page until then ---\n{s}",
                .{ c.fixture.name, pass_name, if (chrome) "Chrome" else browser.dom_id, std.mem.trimEnd(u8, shown.stderr, "\n"), shown.stdout },
            );
        } else if (shown.exit_code != 0) {
            detail("{s} [{s}]: the driver refused to run the page\n{s}", .{ c.fixture.name, pass_name, shown.stderr });
        }
        if (shown.exit_code != 0) {
            because("[{s}] page exit {d}: {s}", .{ pass_name, shown.exit_code, oneLine(c.arena, shown.stderr) });
            return error.PageFailed;
        }
        try c.expectGoldenMaybeBless(golden, shown.stdout, bless);
        if (c.cfg.webgpu) _ = browser.webgpu_tally.passed.fetchAdd(1, .monotonic);
    }

    /// One build-and-run of a `run/` fixture, against `golden`. Node is not
    /// run when the cache holds this build's digest; a build that Node ran
    /// and that matched puts its digest into the cache.
    fn runOnce(c: Case, out_dir: []const u8, pass: RunPass, args: []const []const u8, golden: []const u8, bless: bool) !void {
        return c.runOnceCrash(out_dir, pass, args, golden, bless, "crash");
    }

    /// `runOnce`, the program's crash text read from the golden `crash_golden`
    /// names: a pass that must crash where the others do not has one of its
    /// own (`.sanitize-lists-crash`).
    fn runOnceCrash(c: Case, out_dir: []const u8, pass: RunPass, args: []const []const u8, golden: []const u8, bless: bool, crash_golden: []const u8) !void {
        const built = try c.inProject(args);
        if (built.exit_code != 0) {
            detail("{s} [{s}]: build failed\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, out_dir, built.stdout, built.stderr });
            because("[{s}] build exit {d}: {s}: {s}", .{ out_dir, built.exit_code, summarize(c.arena, built.stderr), messageHead(c.arena, built.stderr) });
            classify("{s}: {s}", .{ passName(out_dir), failSignature(c.arena, built) });
            return error.BuildFailed;
        }
        if (!try c.warningsAccounted(built.stderr)) {
            detail("{s} [{s}]: a run fixture must compile with no diagnostics but those of its .diag\n--- stderr ---\n{s}\n", .{ c.fixture.name, out_dir, built.stderr });
            because("[{s}] diagnostics on a build that must be clean: {s}", .{ out_dir, summarize(c.arena, built.stderr) });
            classify("{s}: {s}", .{ passName(out_dir), failSignature(c.arena, built) });
            return error.GoodFixtureHasDiagnostics;
        }

        // A defect the program must die of (`tests/corpus/README.md`, *A
        // program that must crash*): exit 1 and this text on stderr. Never
        // blessed: a crash is written down by hand, never recorded.
        const crash: ?[]const u8 = if (Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(crash_golden), c.arena, .limited(world.max_stream_bytes))) |bytes|
            std.mem.trimEnd(u8, bytes, "\n")
        else |err| switch (err) {
            error.FileNotFound => null,
            else => return err,
        };

        // A server program's script (`serve.zig`): the fixture is driven
        // rather than run, and its digest covers the script.
        const requests: ?[]const u8 = if (Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath("requests"), c.arena, .limited(world.max_stream_bytes))) |bytes|
            bytes
        else |err| switch (err) {
            error.FileNotFound => null,
            else => return err,
        };

        // Skip Node when this exact output tree, golden and Node were
        // verified together before; else remember the digest, to record
        // once the run matched. Pending mode looks nothing up, a
        // blessing run exists to look at the output, and the in-place
        // sweeps (`BENI_IN_PLACE=all`, `=lists`, `=lists-v2`) run every
        // pass of theirs.
        var digest: ?[]const u8 = null;
        const sweep = (c.cfg.in_place == .records and
            (std.mem.eql(u8, out_dir, "out-in-place") or std.mem.eql(u8, out_dir, "out-stores") or
                std.mem.eql(u8, out_dir, "release-stores"))) or
            (c.cfg.in_place == .lists and std.mem.eql(u8, out_dir, "out-lists")) or
            (c.cfg.in_place == .lists_v2 and std.mem.eql(u8, out_dir, "out-lists-v2"));
        if (c.cfg.mode == .strict and !bless and !sweep) {
            if (Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(golden), c.arena, .limited(world.max_stream_bytes))) |bytes| {
                const d = try c.runDigest(out_dir, @tagName(pass), golden, try withCrash(c.arena, bytes, crash), requests);
                if (try run_hash.verified(testing.io, d)) {
                    RunCounts.add(&run_counts.skipped);
                    return;
                }
                RunCounts.add(&run_counts.stale);
                digest = d;
            } else |_| {
                // No golden: the comparison below reports it.
            }
        }

        const entry = try std.fmt.allocPrint(c.arena, "{s}/_main.mjs", .{out_dir});
        // A server program is run by the driver, which starts it, sends it
        // the script's requests and prints the transcript (`serve.zig`).
        const program = (if (requests != null)
            c.w.runNode(&.{
                (try serve.harness(testing.io)).driver,
                entry,
                // Absolute: the driver runs in the project directory.
                try Io.Dir.cwd().realPathFileAlloc(testing.io, try c.goldenPath("requests"), c.arena),
            })
        else
            c.w.nodeWith(entry, c.cfg.timeout_ms)) catch |err| {
            detail("{s} [{s}]: cannot run the emitted program ({t}); is node on PATH?\n", .{ c.fixture.name, out_dir, err });
            return err;
        };
        if (crash) |text| {
            if (program.term != .exited or program.exit_code != 1 or std.mem.indexOf(u8, program.stderr, text) == null) {
                detail(
                    "{s} [{s}]: the emitted program must crash, exit 1 with `{s}` on stderr; it exited {d}\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n",
                    .{ c.fixture.name, out_dir, text, program.exit_code, program.stdout, program.stderr },
                );
                because("[{s}] expected a crash with `{s}`, got exit {d}: {s}", .{ out_dir, text, program.exit_code, oneLine(c.arena, program.stderr) });
                classify("{s}: exit=0 program-exit={d}", .{ passName(out_dir), program.exit_code });
                return error.ProgramFailed;
            }
        } else if (program.exit_code != 0) {
            detail(
                "{s} [{s}]: the emitted program exited {d}\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n",
                .{ c.fixture.name, out_dir, program.exit_code, program.stdout, program.stderr },
            );
            because("[{s}] program exit {d}: {s}", .{ out_dir, program.exit_code, summarize(c.arena, program.stderr) });
            classify("{s}: exit=0 program-exit={d}", .{ passName(out_dir), program.exit_code });
            return error.ProgramFailed;
        }
        c.expectGoldenMaybeBless(golden, program.stdout, bless) catch |err| {
            classify("{s}: exit=0 stdout-differs", .{passName(out_dir)});
            return err;
        };
        // Verified: the golden holds exactly what the program printed. The
        // digest recorded is of those bytes, not of the golden read before
        // the run: the release pass runs in another process than the
        // development pass, and under `BENI_WRITE_EXPECTED=1` that one may
        // rewrite the golden between the two reads.
        if (digest != null) try run_hash.record(testing.io, try c.runDigest(out_dir, @tagName(pass), golden, try withCrash(c.arena, program.stdout, crash), requests));
    }

    /// A build's digest: a plain `run/` one's, or, for a server program,
    /// one that also covers the driver, the preload and the script.
    fn runDigest(c: Case, out_dir: []const u8, pass: []const u8, golden: []const u8, expected: []const u8, requests: ?[]const u8) ![]const u8 {
        const script = requests orelse return run_hash.digest(c.arena, c.w, out_dir, pass, golden, expected);
        return run_hash.digestWith(c.arena, c.w, out_dir, pass, golden, expected, try serve.inputs(c.arena, try serve.harness(testing.io), script));
    }

    /// What a `run/` build's digest covers of its goldens: the stdout, and
    /// after it the crash text when the fixture has one. A fixture without
    /// one is digested exactly as before `.crash` existed.
    fn withCrash(arena: std.mem.Allocator, stdout: []const u8, crash: ?[]const u8) ![]const u8 {
        const text = crash orelse return stdout;
        return std.mem.concat(arena, u8, &.{ stdout, "\x00crash\x00", text });
    }

    /// Compile the fixture for the Node platform and golden the module it
    /// produced. Copied into the world's project directory for the same two
    /// reasons `run/` copies: the module name comes from the path, and a
    /// build writes an `out/` directory that has no business in the repo.
    ///
    /// **Built with `--library` unless it is under `emit/app/`**
    /// (`backend.md` §9, §12, the same per-fixture mechanism `core/` uses
    /// for `--core`). An `emit/` golden is a claim about the SHAPE of a
    /// declaration and must not be contingent on something calling it: with
    /// `main` as the only root, all seventeen goldens here would be gutted
    /// and `DerivedCompareNominal.js` — 115 lines of which 114 are derived
    /// code and one is `main` — would lose the very evidence its intent
    /// comment is about. `emit/app/` is where elimination's own goldens go,
    /// because their claim IS what an application build removes.
    ///
    /// A fixture that is a DIRECTORY is a multi-module project: every
    /// `.beni` in it is copied and passed to one build, the entry is the
    /// module named after the directory, and `_expected.js` is that
    /// module's emitted file. `_expected.absent`, if present, lists output
    /// paths the build must NOT have written, one per line — which is how
    /// "a module vanishes" is asserted, there being no other way to golden
    /// a file that is not there.
    fn emitted(case: Case) !void {
        var sources: std.ArrayList([]const u8) = .empty;
        // A project with a `platform/` directory builds for that platform,
        // as a `run/` project does — how a golden shows, inside an
        // application, what only a platform may write (`Js`) — in a world
        // of its own, so no other fixture's platform files are in it.
        var c = case;
        var own: ?World = null;
        defer if (own) |*w| w.deinit();
        const own_platform = c.fixture.project and hasPlatformDir(try c.fixturePath());
        if (own_platform) {
            own = try World.init(testing.allocator, testing.io);
            c.w = &own.?;
            try c.w.copyTree(try c.fixturePath(), "_expected.");
        }
        if (c.fixture.project) {
            const dir_path = try c.fixturePath();
            var dir = try Io.Dir.cwd().openDir(testing.io, dir_path, .{ .iterate = true });
            defer dir.close(testing.io);
            var it = dir.iterate();
            while (try it.next(testing.io)) |entry| {
                if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
                try sources.append(c.arena, try c.arena.dupe(u8, entry.name));
            }
            std.mem.sort([]const u8, sources.items, {}, struct {
                fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                    return std.mem.lessThan(u8, a, b);
                }
            }.lessThan);
            for (sources.items) |name| {
                const path = try std.fs.path.join(c.arena, &.{ dir_path, name });
                try c.w.write(name, try Io.Dir.cwd().readFileAlloc(testing.io, path, c.arena, .limited(world.max_stream_bytes)));
            }
        } else {
            const source = try Io.Dir.cwd().readFileAlloc(testing.io, try c.fixturePath(), c.arena, .limited(world.max_stream_bytes));
            try c.w.write(c.fixture.name, source);
            try sources.append(c.arena, c.fixture.name);
        }

        var args: std.ArrayList([]const u8) = .empty;
        const platform = if (own_platform) "platform" else c.fixture.platform orelse "node";
        try args.appendSlice(c.arena, &.{ "build", try std.fmt.allocPrint(c.arena, "--platform={s}", .{platform}), "--out=out" });
        if (c.goldenExists("ownership-v1")) try args.append(c.arena, "--ownership=v1");
        if (!c.fixture.app) try args.append(c.arena, "--library");
        // `--allow-debug` rides with `--release` here for `run/`'s reason:
        // one rule for the whole corpus, so that a shape golden can be about
        // a `Debug`-using program the day one is wanted.
        if (c.fixture.release) try args.appendSlice(c.arena, &.{ "--release", "--allow-debug" });
        // A prerendering build runs the suite's `node` (`prerender.md` §5.1):
        // its `main` says `Browser.prerender` (§5.2).
        try args.appendSlice(c.arena, sources.items);

        const built = if (c.fixture.prerender)
            try c.w.runWith(try c.argv(args.items), .{ .raw_diagnostics = true, .timeout_ms = c.cfg.timeout_ms, .path = try c.w.nodePath() })
        else
            try c.inProject(args.items);
        if (built.exit_code != 0) {
            detail("{s}: build failed\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, built.stdout, built.stderr });
            because("build exit {d}: {s}: {s}", .{ built.exit_code, summarize(c.arena, built.stderr), messageHead(c.arena, built.stderr) });
            return error.BuildFailed;
        }
        if (!try c.warningsAccounted(built.stderr)) {
            detail("{s}: an emit fixture must compile with no diagnostics but those of its .diag\n--- stderr ---\n{s}\n", .{ c.fixture.name, built.stderr });
            return error.GoodFixtureHasDiagnostics;
        }

        const stem = if (c.fixture.project)
            c.fixture.name
        else
            c.fixture.name[0 .. c.fixture.name.len - ".beni".len];
        // A release application is one file, the entry (`backend.md` §9).
        const emitted_path = if (c.fixture.app and c.fixture.release)
            "out/_main.mjs"
        else
            try std.fmt.allocPrint(c.arena, "out/{s}.mjs", .{stem});
        const js = c.w.read(emitted_path) catch |err| {
            detail("{s}: the build wrote no {s} ({t})\n", .{ c.fixture.name, emitted_path, err });
            return err;
        };
        try c.expectGolden("js", js);
        if (c.goldenExists("files")) {
            const files = try c.w.listFiles("out");
            try c.expectGolden("files", try std.fmt.allocPrint(c.arena, "{s}\n", .{try std.mem.join(c.arena, "\n", files)}));
            for (files) |path| {
                if (std.mem.startsWith(u8, path, "_workers/") and std.mem.endsWith(u8, path, "/_main.mjs")) {
                    try c.expectGolden("worker-entry.js", try c.w.read(try std.fmt.allocPrint(c.arena, "out/{s}", .{path})));
                }
            }
        }
        try c.expectAbsent();
    }

    /// The `_expected.absent` half of a project fixture: every non-empty,
    /// non-comment line is an output path the build must not have written.
    /// It is never blessed — a file that should not exist cannot be
    /// captured from a run, only asserted.
    fn expectAbsent(c: Case) !void {
        if (!c.fixture.project or !c.goldenExists("absent")) return;
        const text = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath("absent"), c.arena, .limited(world.max_stream_bytes));
        var it = std.mem.splitScalar(u8, text, '\n');
        while (it.next()) |raw| {
            const line = std.mem.trim(u8, raw, " \t\r");
            if (line.len == 0 or line[0] == '#') continue;
            if (c.w.read(line)) |_| {
                detail("{s}: the build wrote {s}, which elimination should have removed\n", .{ c.fixture.name, line });
                return error.UnexpectedOutputFile;
            } else |_| {}
        }
    }

    fn lowering(c: Case) !void {
        const r = try c.compiler(&.{ "dump", "--stage=bir", try c.fixturePath() });
        try expectExit(0, r);
        try c.expectGolden("bir", r.stdout);
    }

    /// The dispatch table of one module (§7.3). Both halves matter: the
    /// fixture must check CLEAN — a diagnostic means the table describes a
    /// program the compiler rejected — and the table is the golden.
    fn dispatching(c: Case) !void {
        const path = try c.fixturePath();
        const checked = try c.compiler(&.{ "check", path });
        try expectExit(0, checked);
        if (checked.stderr.len != 0) {
            detail("{s}: a dispatch fixture must produce no diagnostics\n--- stderr ---\n{s}\n", .{ c.fixture.name, checked.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
        const r = try c.compiler(&.{ "dump", "--stage=dispatch", path });
        try expectExit(0, r);
        try c.expectGolden("dispatch", r.stdout);
    }

    /// The type keys of one module or project (checker-v2.md §36): the
    /// fixture must check clean, and the keys are the golden.
    fn typeKeys(c: Case) !void {
        const path = try c.fixturePath();
        const checked = try c.compiler(&.{ "check", path });
        try expectExit(0, checked);
        if (checked.stderr.len != 0) {
            detail("{s}: a typekeys fixture must produce no diagnostics\n--- stderr ---\n{s}\n", .{ c.fixture.name, checked.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
        const r = try c.compiler(&.{ "dump", "--stage=typekeys", path });
        try expectExit(0, r);
        try c.expectGolden("typekeys", r.stdout);
    }

    /// The representation keys of a release application
    /// (`build --rep-keys`, `js/RepKeys.zig`): a
    /// file or a project — with a `platform/` of its own, built for it, as
    /// `emit/` builds one — that builds clean; its stdout is the golden.
    fn repKeys(case: Case) !void {
        var c = case;
        var own: ?World = null;
        defer if (own) |*w| w.deinit();
        const own_platform = c.fixture.project and hasPlatformDir(try c.fixturePath());
        if (own_platform) {
            own = try World.init(testing.allocator, testing.io);
            c.w = &own.?;
            try c.w.copyTree(try c.fixturePath(), "_expected.");
        }
        var sources: std.ArrayList([]const u8) = .empty;
        if (c.fixture.project) {
            const dir_path = try c.fixturePath();
            var dir = try Io.Dir.cwd().openDir(testing.io, dir_path, .{ .iterate = true });
            defer dir.close(testing.io);
            var it = dir.iterate();
            while (try it.next(testing.io)) |entry| {
                if (entry.kind != .file or !std.mem.endsWith(u8, entry.name, ".beni")) continue;
                try sources.append(c.arena, try c.arena.dupe(u8, entry.name));
            }
            std.mem.sort([]const u8, sources.items, {}, struct {
                fn lessThan(_: void, a: []const u8, b: []const u8) bool {
                    return std.mem.lessThan(u8, a, b);
                }
            }.lessThan);
            for (sources.items) |name| {
                const path = try std.fs.path.join(c.arena, &.{ dir_path, name });
                try c.w.write(name, try Io.Dir.cwd().readFileAlloc(testing.io, path, c.arena, .limited(world.max_stream_bytes)));
            }
        } else {
            const source = try Io.Dir.cwd().readFileAlloc(testing.io, try c.fixturePath(), c.arena, .limited(world.max_stream_bytes));
            try c.w.write(c.fixture.name, source);
            try sources.append(c.arena, c.fixture.name);
        }
        const platform = if (own_platform) "platform" else c.fixture.platform orelse "node";
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(c.arena, &.{ "build", try std.fmt.allocPrint(c.arena, "--platform={s}", .{platform}), "--out=out", "--release", "--rep-keys" });
        try args.appendSlice(c.arena, sources.items);
        const built = try c.inProject(args.items);
        if (built.exit_code != 0) {
            detail("{s}: build failed\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, built.stdout, built.stderr });
            return error.BuildFailed;
        }
        if (built.stderr.len != 0) {
            detail("{s}: a repkeys fixture must build with no diagnostics\n--- stderr ---\n{s}\n", .{ c.fixture.name, built.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
        try c.expectGolden("repkeys", built.stdout);
    }

    /// The ownership report of a module or a project (`ownership-checker.md`
    /// §9, §11): the fixture must check clean, and `dump --stage=ownership`
    /// is the golden. It prints verdicts, never diagnostics, so its exit is
    /// 0 whatever it rejects.
    ///
    /// A fixture beside a `.platform` file is checked and dumped under each
    /// platform it names, one golden per platform (`X.browser-inline.ownership`):
    /// the entry protocol's verdicts are the build's platform's
    /// (ownership-checker.md §20.2, §20.10). A token `<platform>+everywhere`
    /// is that platform with the hidden `--ownership-everywhere` (§30.7),
    /// its golden `X.<platform>+everywhere.ownership`.
    fn ownershipReport(c: Case) !void {
        const path = try c.oneSourceDir();
        if (c.goldenExists("platform")) {
            const text = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath("platform"), c.arena, .limited(4096));
            var names = std.mem.tokenizeAny(u8, text, " \t\r\n");
            var any = false;
            while (names.next()) |name| {
                if (c.fixture.token) |only| if (!std.mem.eql(u8, name, only)) continue;
                any = true;
                // `<platform>+everywhere`: that platform with the hidden
                // `--ownership-everywhere` (`ownership-checker.md` §30.7),
                // which enforces as an in-place chain does.
                const everywhere_suffix = "+everywhere";
                const everywhere = std.mem.endsWith(u8, name, everywhere_suffix);
                const platform = if (everywhere) name[0 .. name.len - everywhere_suffix.len] else name;
                const flag = try std.fmt.allocPrint(c.arena, "--platform={s}", .{platform});
                const flags: []const []const u8 = if (everywhere) &.{ flag, "--ownership-everywhere" } else &.{flag};
                // The report is v1's (`dump` prints the checker its flags
                // name), so the check is v1's too, on a chain that names v3
                // as on any other (`"ownership"`, `boundary.md` §5.2).
                const checked = try c.compiler(try std.mem.concat(c.arena, []const u8, &.{ &.{ "check", "--diagnostics=json", "--ownership=v1" }, flags, &.{path} }));
                const r = try c.compiler(try std.mem.concat(c.arena, []const u8, &.{ &.{ "dump", "--stage=ownership" }, flags, &.{path} }));
                try expectExit(0, r);
                try c.ownershipCached(flags, path, checked);
                // `ownership-checker.md` §28.10, the dump against the build:
                // on a platform that edits lists in place `check` fails
                // exactly when the report has a rejected or pending list line,
                // with the ownership checker's codes and no others, and
                // elsewhere it is silent whatever the report says.
                const enforces = everywhere or try chainInPlace(c.arena, platform);
                // A limit the checker reached is an error too (§16.7).
                const refused = enforces and (ownershipRefusal(r.stdout) or std.mem.indexOf(u8, r.stdout, "\n  limit ") != null);
                if (refused) {
                    try expectExit(1, checked);
                    if (!ownershipOnly(checked.stderr)) {
                        detail("{s}: under {s}, the report's rejections must be the check's only errors\n--- stderr ---\n{s}\n", .{ c.fixture.name, name, checked.stderr });
                        return error.OwnershipErrorsDisagree;
                    }
                } else {
                    try expectExit(0, checked);
                    if (!std.mem.eql(u8, std.mem.trim(u8, checked.stderr, " \r\n"), "[]") and checked.stderr.len != 0) {
                        detail("{s}: an ownership fixture must check clean under {s}\n--- stderr ---\n{s}\n", .{ c.fixture.name, name, checked.stderr });
                        return error.GoodFixtureHasDiagnostics;
                    }
                }
                // A test platform is named by its directory
                // (`tests/platforms/page`); its golden by the last part.
                try c.expectGolden(try std.fmt.allocPrint(c.arena, "{s}.ownership", .{std.fs.path.basename(name)}), r.stdout);
                try c.ownershipV2(flags, path, try std.fmt.allocPrint(c.arena, "{s}.ownership", .{std.fs.path.basename(name)}), enforces, name);
            }
            if (!any) return error.PlatformFileEmpty;
            return;
        }
        const checked = try c.compiler(&.{ "check", path });
        try expectExit(0, checked);
        if (!try c.warningsAccounted(checked.stderr)) {
            detail("{s}: an ownership fixture must produce no diagnostics but those of its .diag\n--- stderr ---\n{s}\n", .{ c.fixture.name, checked.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
        const r = try c.compiler(&.{ "dump", "--stage=ownership", path });
        try expectExit(0, r);
        try c.expectGolden("ownership", r.stdout);
        try c.ownershipV2(&.{}, path, "ownership", false, "node");
    }

    /// An ownership fixture with a `.v2` file is reported by the checker v2
    /// as well (`ownership-v2.md` §8, R-8.1): `dump --stage=ownership
    /// --ownership=v2` must give the golden's verdict and count lines (its
    /// `module`, demand, `demands`, `total`, `records`, `limits` and `cause`
    /// lines; the `summary` and `limit` lines are each checker's own,
    /// R-7.15). The `.v2` file says why the fixture is one of v2's.
    fn ownershipV2(c: Case, flags: []const []const u8, path: []const u8, golden: []const u8, enforces: bool, token: []const u8) !void {
        if (!c.goldenExists("v2")) return c.ownershipParity(flags, path, golden, token);
        const r = try c.compiler(try std.mem.concat(c.arena, []const u8, &.{ &.{ "dump", "--stage=ownership", "--ownership=v2" }, flags, &.{path} }));
        try expectExit(0, r);
        try c.v2Unchecked(if (flags.len == 0) "v2.unchecked" else try std.fmt.allocPrint(c.arena, "{s}.v2.unchecked", .{std.fs.path.basename(token)}), r.stdout, true);
        // `check --ownership=v2` agrees with v2's own report as v1's does with
        // v1's: on an enforcing chain it fails exactly when the report has a
        // rejected or pending list line or a limit, with ownership codes only.
        // A single-file fixture has no chain of its own: it is checked on
        // `node` with the check enforced everywhere, so its refusals must be
        // the exit code too.
        const single = flags.len == 0;
        const check_flags: []const []const u8 = if (single) &.{ "--platform=node", "--ownership-everywhere" } else flags;
        const checked = try c.compiler(try std.mem.concat(c.arena, []const u8, &.{ &.{ "check", "--diagnostics=json", "--ownership=v2" }, check_flags, &.{path} }));
        if ((enforces or single) and (ownershipRefusal(r.stdout) or std.mem.indexOf(u8, r.stdout, "\n  limit ") != null)) {
            try expectExit(1, checked);
            if (!ownershipOnly(checked.stderr)) {
                detail("{s}: under --ownership=v2 the report's rejections must be the check's only errors\n--- stderr ---\n{s}\n", .{ c.fixture.name, checked.stderr });
                return error.OwnershipErrorsDisagree;
            }
        } else try expectExit(0, checked);
        // A `.v2.diag` pins that check's diagnostics whole, code, span and
        // message, where v2 refuses with a code of its own
        // (`comparison_changes_value`, R-5.13.1).
        if (c.goldenExists("v2.diag")) try c.expectGolden("v2.diag", checked.stderr);
        // A `.v2.ownership` is v2's own verdict lines where they differ from
        // v1's on purpose (a red twin v1 gets wrong, a holder named more
        // precisely), the `.v2` file saying why.
        const own = c.goldenExists("v2.ownership");
        const expected = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(if (own) "v2.ownership" else golden), c.arena, .limited(world.max_stream_bytes));
        // Where v2's verdicts differ from v1's on purpose, each difference
        // is still one the known list names.
        if (own) {
            const v1 = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(golden), c.arena, .limited(world.max_stream_bytes));
            try c.v2Parity(try std.fmt.allocPrint(c.arena, "{s}/{s} [{s}]", .{ c.fixture.dir, c.fixture.name, token }), v1, r.stdout);
        }
        const want = try verdictLines(c.arena, expected);
        const got = try verdictLines(c.arena, r.stdout);
        if (!std.mem.eql(u8, want, got)) {
            detail("{s}: the checker v2's verdict lines differ from {s}\n--- expected ---\n{s}\n--- actual ---\n{s}\n", .{ c.fixture.name, golden, want, got });
            return error.OwnershipV2Differs;
        }
        // A `.v2-short` (its reason): every candidate short on purpose
        // (`--ownership-short-candidates`: the groups validated from ⊥), so
        // §2.12's validation round must find the defects, join them and
        // validate again, and give the same verdict lines (`ownership-v2.md`
        // §2.12 step 3, §8 S4).
        if (c.goldenExists("v2-short")) {
            const s = try c.compiler(try std.mem.concat(c.arena, []const u8, &.{ &.{ "dump", "--stage=ownership", "--ownership=v2", "--ownership-short-candidates" }, flags, &.{path} }));
            try expectExit(0, s);
            const short = try verdictLines(c.arena, s.stdout);
            if (!std.mem.eql(u8, want, short)) {
                detail("{s}: with every candidate short on purpose, the checker v2's verdict lines differ from {s}\n--- expected ---\n{s}\n--- actual ---\n{s}\n", .{ c.fixture.name, golden, want, short });
                return error.OwnershipV2ShortDiffers;
            }
            if (std.mem.indexOf(u8, s.stdout, ", inference defects ") == null) {
                detail("{s}: with every candidate short on purpose, no validation round found a defect\n", .{c.fixture.name});
                return error.OwnershipV2ShortUnseen;
            }
        }
    }

    /// An ownership fixture with no `.v2` is still checked by v2 (§7.2's
    /// whole-corpus parity, fail-closed): v2's dump against v1's golden.
    fn ownershipParity(c: Case, flags: []const []const u8, path: []const u8, golden: []const u8, token: []const u8) !void {
        const r = try c.compiler(try std.mem.concat(c.arena, []const u8, &.{ &.{ "dump", "--stage=ownership", "--ownership=v2" }, flags, &.{path} }));
        try expectExit(0, r);
        const v1 = try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath(golden), c.arena, .limited(world.max_stream_bytes));
        try c.v2Unchecked(if (flags.len == 0) "v2.unchecked" else try std.fmt.allocPrint(c.arena, "{s}.v2.unchecked", .{std.fs.path.basename(token)}), r.stdout, false);
        try c.v2Parity(try std.fmt.allocPrint(c.arena, "{s}/{s} [{s}]", .{ c.fixture.dir, c.fixture.name, token }), v1, r.stdout);
    }

    /// The declarations v2 says it does not check (`unchecked …`), against
    /// the fixture's committed `.v2.unchecked` (none when there are none):
    /// a construct marked not built, or no longer, changes the golden, so
    /// the parity never passes on an over-reported "not built". A limit is
    /// a failure, never an exemption, unless the fixture is about limits.
    fn v2Unchecked(c: Case, ext: []const u8, dump: []const u8, limits_allowed: bool) !void {
        const root = try std.fmt.allocPrint(c.arena, "{s}/{s}", .{ c.fixture.dir, c.fixture.name });
        const text = try uncheckedText(c.arena, c.fixture.name, root, dump, limits_allowed);
        // Nothing unchecked is no golden at all: blessing removes one that
        // empties.
        if (text.len == 0 and c.bless and c.goldenExists(ext)) try Io.Dir.cwd().deleteFile(testing.io, try c.goldenPath(ext));
        if (text.len == 0 and !c.goldenExists(ext)) return;
        try c.expectGolden(ext, text);
    }

    /// A v2 dump's `unchecked` lines as a `.v2.unchecked` golden holds them,
    /// `<module> <name>: lines a-b (<why>)`; a limit fails unless allowed,
    /// or unless `tests/blackbox/ownership-v2-known.txt` lists it as
    /// `<root> <module> limit <name>` with its owner: a known limit.
    fn uncheckedText(arena: std.mem.Allocator, name: []const u8, root: []const u8, dump: []const u8, limits_allowed: bool) ![]const u8 {
        var text: std.ArrayList(u8) = .empty;
        var lines = std.mem.splitScalar(u8, dump, '\n');
        var module: []const u8 = "";
        while (lines.next()) |l| {
            if (std.mem.startsWith(u8, l, "module ")) module = l["module ".len..];
            const t = std.mem.trim(u8, l, " ");
            if (!std.mem.startsWith(u8, t, "unchecked ")) continue;
            if (!limits_allowed and std.mem.endsWith(u8, t, "(limit)")) known: {
                const decl = t["unchecked ".len..][0 .. std.mem.indexOfScalar(u8, t["unchecked ".len..], ':') orelse 0];
                // Only the summary-size limit is ever known: an accounting
                // invariant is a defect and always fails.
                const size = std.mem.indexOf(u8, dump, try std.fmt.allocPrint(arena, "limit {s}: ownership_summary_size\n", .{decl})) != null;
                if (size and (try knownDifferences()).use(try std.fmt.allocPrint(arena, "{s} {s} limit {s}", .{ root, module, decl }))) break :known;
                detail("{s}: the checker v2 reached a limit: {s}\n", .{ name, t });
                return error.OwnershipV2Limit;
            }
            try text.print(arena, "{s} {s}\n", .{ module, t["unchecked ".len..] });
        }
        return text.items;
    }

    /// v2's demands against v1's, demand by demand (§7.2, fail-closed):
    /// each alike in a declaration both check, or a justified difference of
    /// `tests/blackbox/ownership-v2-known.txt`, keyed by position, demand
    /// and both verdicts as `bench/ownership-everywhere.mjs --diff=v1,v2`
    /// keys them. An entry no fixture uses is stale (`walk`).
    fn v2Parity(c: Case, root: []const u8, v1: []const u8, v2: []const u8) !void {
        return parityOf(c.arena, c.fixture.name, root, v1, v2);
    }

    fn parityOf(arena: std.mem.Allocator, name: []const u8, root: []const u8, v1: []const u8, v2: []const u8) !void {
        const known = try knownDifferences();
        const a = try parityVerdicts(arena, v1);
        const b = try parityVerdicts(arena, v2);
        var wrong: std.ArrayList(u8) = .empty;
        for ([_]ParityDump{ a, b }, [_]ParityDump{ b, a }, 0..) |x, y, side| {
            for (x.demands.items) |d| {
                const other = y.find(d);
                if (other) |o| {
                    if (side == 1 or o.refused == d.refused) continue;
                } else if (y.unchecked(d.module, d.line)) continue;
                // v1's record-update demands: v2 makes none, since an
                // in-place record update is a later slice and the emitter
                // copies (`ownership-v2.md` §2.11.5). By demand kind only.
                if (other == null and side == 0 and std.mem.startsWith(u8, d.demand, "update ")) continue;
                const v1_verdict = if (side == 0) d.verdict else if (other) |o| o.verdict else "absent";
                const v2_verdict = if (side == 1) d.verdict else if (other) |o| o.verdict else "absent";
                const key = try std.fmt.allocPrint(arena, "{s} {s} {s} #{d} :: {s} :: {s} :: {s}", .{ root, d.module, d.pos, d.k, d.demand, v1_verdict, v2_verdict });
                if (known.use(key)) continue;
                try wrong.print(arena, "{s}\n", .{key});
            }
        }
        if (wrong.items.len != 0) {
            detail("{s}: the checker v2 disagrees with v1, outside what v2 does not check and tests/blackbox/ownership-v2-known.txt:\n{s}", .{ name, wrong.items });
            return error.OwnershipV2Differs;
        }
    }

    const ParityDemand = struct { module: []const u8, pos: []const u8, line: u32, demand: []const u8, k: u32, refused: bool, verdict: []const u8, text: []const u8 };
    const ParityDump = struct {
        demands: std.ArrayList(ParityDemand) = .empty,
        spans: std.ArrayList(struct { module: []const u8, from: u32, to: u32 }) = .empty,

        fn find(p: ParityDump, d: ParityDemand) ?ParityDemand {
            for (p.demands.items) |e| if (std.mem.eql(u8, e.module, d.module) and std.mem.eql(u8, e.pos, d.pos) and std.mem.eql(u8, e.demand, d.demand) and e.k == d.k) return e;
            return null;
        }

        fn unchecked(p: ParityDump, module: []const u8, line: u32) bool {
            for (p.spans.items) |s| if (std.mem.eql(u8, s.module, module) and s.from <= line and line <= s.to) return true;
            return false;
        }
    };

    /// A dump's demands, keyed as the verdict diff keys them (`call X` as
    /// `X`, a `<call …>` base as `<call>`), and its unchecked spans.
    fn parityVerdicts(arena: std.mem.Allocator, out: []const u8) !ParityDump {
        var p: ParityDump = .{};
        var module: []const u8 = "";
        var lines = std.mem.splitScalar(u8, out, '\n');
        while (lines.next()) |l| {
            if (std.mem.startsWith(u8, l, "module ")) {
                module = std.mem.trim(u8, l["module ".len..], " ");
                continue;
            }
            const t = std.mem.trim(u8, l, " ");
            if (std.mem.startsWith(u8, t, "unchecked ")) {
                const at = std.mem.lastIndexOf(u8, t, ": lines ") orelse continue;
                var nums = std.mem.tokenizeAny(u8, t[at + ": lines ".len ..], "- ");
                const from = try std.fmt.parseInt(u32, nums.next() orelse continue, 10);
                const to = try std.fmt.parseInt(u32, nums.next() orelse continue, 10);
                try p.spans.append(arena, .{ .module = module, .from = from, .to = to });
                continue;
            }
            if (l.len < 3 or l[0] != ' ' or l[1] != ' ' or !std.ascii.isDigit(l[2])) continue;
            const sp = std.mem.indexOfScalar(u8, t, ' ') orelse continue;
            const pos = t[0..sp];
            const rest = t[sp + 1 ..];
            const verdict = for ([_][]const u8{ ": accepted", ": rejected", ": pending" }) |v| {
                if (std.mem.indexOf(u8, rest, v)) |i| break .{ i, v };
            } else continue;
            var demand: std.ArrayList(u8) = .empty;
            var raw = rest[0..verdict[0]];
            if (std.mem.startsWith(u8, raw, "call ")) raw = raw["call ".len..];
            var i: usize = 0;
            while (i < raw.len) {
                if (std.mem.startsWith(u8, raw[i..], "<call")) {
                    const end = std.mem.indexOfScalarPos(u8, raw, i, '>') orelse raw.len - 1;
                    try demand.appendSlice(arena, "<call>");
                    i = end + 1;
                } else {
                    try demand.append(arena, raw[i]);
                    i += 1;
                }
            }
            var e: ParityDemand = .{ .module = module, .pos = pos, .line = try std.fmt.parseInt(u32, pos[0 .. std.mem.indexOfScalar(u8, pos, ':') orelse pos.len], 10), .demand = demand.items, .k = 0, .refused = !std.mem.eql(u8, verdict[1], ": accepted"), .verdict = verdict[1][2..], .text = t };
            while (p.find(e) != null) e.k += 1;
            try p.demands.append(arena, e);
        }
        return p;
    }

    /// The lines of a report R-7.15 requires of every checker.
    fn verdictLines(arena: std.mem.Allocator, report: []const u8) ![]const u8 {
        var out: std.ArrayList(u8) = .empty;
        var lines = std.mem.splitScalar(u8, report, '\n');
        while (lines.next()) |l| {
            const keep = std.mem.startsWith(u8, l, "module ") or std.mem.startsWith(u8, l, "  demands ") or std.mem.startsWith(u8, l, "total ") or
                std.mem.startsWith(u8, l, "records ") or std.mem.startsWith(u8, l, "limits ") or std.mem.startsWith(u8, l, "cause ") or
                (l.len > 2 and l[0] == ' ' and l[1] == ' ' and std.ascii.isDigit(l[2]));
            if (!keep) continue;
            try out.appendSlice(arena, l);
            try out.append(arena, '\n');
        }
        return out.items;
    }
    /// An ownership fixture with a `.cached` file is also checked with a cache
    /// directory of its own, twice: the first run writes every module's cache
    /// entry and its summary block (`ownership-checker.md` §28.4), the second
    /// installs them. Each must agree with the `--no-cache` check, exit code
    /// and diagnostics. The `.cached` file holds why the fixture needs it.
    fn ownershipCached(c: Case, flags: []const []const u8, path: []const u8, checked: world.Result) !void {
        if (!c.goldenExists("cached")) return;
        const project = try c.w.projectPath();
        // The platform flag's last part, and `+everywhere` after it with
        // `--ownership-everywhere`: one directory per `.platform` token.
        const name = try std.fmt.allocPrint(c.arena, "{s}{s}", .{ std.fs.path.basename(flags[0]), if (flags.len > 1) "+everywhere" else "" });
        const dir = try std.fmt.allocPrint(c.arena, "--cache-dir={s}/ownership-cache-{s}", .{ project, name });
        const trace = try std.fmt.allocPrint(c.arena, "ownership-trace-{s}.json", .{name});
        const profile = try std.fmt.allocPrint(c.arena, "--self-profile={s}/{s}", .{ project, trace });
        for ([_][]const u8{ "writes", "reads" }) |pass| {
            const cmd = try std.mem.concat(c.arena, []const u8, &.{ &.{ "check", "--diagnostics=json", "--ownership=v1" }, flags, if (c.fixture.core) &.{"--core"} else &.{}, &.{ dir, profile, path } });
            const r = try c.w.runWith(cmd, .{ .raw_diagnostics = true, .cwd = .inherit, .timeout_ms = c.cfg.timeout_ms });
            if (r.exit_code != checked.exit_code or !std.mem.eql(u8, r.stderr, checked.stderr)) {
                detail("{s}: the check that {s} the cache disagrees with --no-cache (exit {d}, not {d})\n--- stderr ---\n{s}\n", .{ c.fixture.name, pass, r.exit_code, checked.exit_code, r.stderr });
                return error.CachedCheckDisagrees;
            }
        }
        // The second run must have installed every entry, blocks and all: a
        // miss would leave the reading of the blocks untested.
        const Event = struct { ph: []const u8, args: struct { cache_hits: ?u64 = null, cache_misses: ?u64 = null } = .{} };
        const parsed = try std.json.parseFromSlice(struct { traceEvents: []Event }, c.arena, try c.w.read(trace), .{ .ignore_unknown_fields = true });
        var hits: u64 = 0;
        var misses: u64 = 0;
        for (parsed.value.traceEvents) |e| {
            if (!std.mem.eql(u8, e.ph, "C")) continue;
            if (e.args.cache_hits) |v| hits = v;
            if (e.args.cache_misses) |v| misses = v;
        }
        if (hits == 0 or misses != 0) {
            detail("{s}: the check that reads the cache installed {d} entries and missed {d}\n", .{ c.fixture.name, hits, misses });
            return error.CachedCheckMissed;
        }
    }

    /// The write sets of a program (`write-sets.md` §8.1): the fixture must
    /// check clean on the copying twin of `browser-inline`, and
    /// `dump --stage=writes` on `browser-inline`, whose lowering reads the
    /// write sets, is the golden. The check is the twin's so that it asks
    /// what the dump reads, a program that type-checks with no warning, and
    /// not whether the ownership checker would let it edit in place there:
    /// `browser-tea`, where these were checked until the port (#966, C4),
    /// edited nothing in place either (`ownership-checker.md` §28.10,
    /// amended 2026-12-10). A project may take its modules from elsewhere
    /// (`_expected.sources`, Conduit's gate) and may carry a `.writes-work`
    /// holding the hidden `--writes-work` cap (§6.1, N6). A fixture with a
    /// `.gate` is the gate of §8.2: its `keys` lines must show two thirds
    /// bounded, a second assertion on the same output, so a regression in
    /// precision fails even when the golden is re-blessed.
    fn writeSets(c: Case) !void {
        const path = try c.oneSourceDir();
        const twin = try c.w.projectSubPath(c.arena, try writeCopyingTwin(c.arena, c.w, "browser-inline"));
        const checked = try c.compiler(&.{ "check", try std.fmt.allocPrint(c.arena, "--platform={s}", .{twin}), path });
        try expectExit(0, checked);
        if (!try c.warningsAccounted(checked.stderr)) {
            detail("{s}: a writes fixture must produce no diagnostics but those of its .diag\n--- stderr ---\n{s}\n", .{ c.fixture.name, checked.stderr });
            return error.GoodFixtureHasDiagnostics;
        }
        var args: std.ArrayList([]const u8) = .empty;
        try args.appendSlice(c.arena, &.{ "dump", "--stage=writes", "--platform=browser-inline" });
        if (c.goldenExists("writes-work")) {
            const n = std.mem.trim(u8, try Io.Dir.cwd().readFileAlloc(testing.io, try c.goldenPath("writes-work"), c.arena, .limited(64)), " \t\r\n");
            try args.append(c.arena, try std.fmt.allocPrint(c.arena, "--writes-work={s}", .{n}));
        }
        try args.append(c.arena, path);
        const r = try c.compiler(args.items);
        try expectExit(0, r);
        try c.expectGolden("writes", r.stdout);
        if (c.goldenExists("gate")) {
            var lines = std.mem.splitScalar(u8, r.stdout, '\n');
            var seen = false;
            while (lines.next()) |line| {
                const prefix = "  keys ";
                if (!std.mem.startsWith(u8, line, prefix)) continue;
                seen = true;
                const colon = std.mem.indexOfScalar(u8, line, ':') orelse return error.GateLineMalformed;
                const total = try std.fmt.parseUnsigned(u32, line[prefix.len..colon], 10);
                const b_at = (std.mem.indexOf(u8, line, "bounded ") orelse return error.GateLineMalformed) + "bounded ".len;
                const b_end = std.mem.indexOfScalarPos(u8, line, b_at, ' ') orelse return error.GateLineMalformed;
                const bounded = try std.fmt.parseUnsigned(u32, line[b_at..b_end], 10);
                if (3 * bounded < 2 * total) {
                    detail("{s}: the gate needs two thirds of the keys bounded (§8.2): {s}\n", .{ c.fixture.name, line });
                    return error.WriteSetGateFailed;
                }
            }
            if (!seen) return error.GateLineMissing;
        }
    }

    /// A module — or a project — that resolves clean: exit 0, no
    /// `error`-severity diagnostic, and its interface(s) are the golden
    /// (checker.md §3). Both halves matter: the exit code says the names
    /// resolved, the golden says what the module now offers its dependents.
    ///
    /// A `warning` is legitimate output from a fixture that compiles, so a
    /// `check/good` fixture MAY carry a `.diag` golden and then its
    /// warnings are compared against it byte for byte — the same golden
    /// discipline `check/bad` gets, applied to the one `warning` the
    /// compiler has (`static-dispatch-spike.md` §10.9, A.83). Without the
    /// golden it must still be silent, so a fixture cannot start warning
    /// unnoticed.
    fn checkGood(c: Case) !void {
        const path = try c.fixturePath();
        // Pending mode reads the codes of a refusal to sign it (`classify`).
        const checked = try c.compiler(if (c.cfg.mode == .pending) &.{ "check", "--diagnostics=json", path } else &.{ "check", path });
        try expectExit(0, checked);
        if (checked.stderr.len != 0 or c.goldenExists("diag")) {
            const json = try c.compiler(&.{ "check", "--diagnostics=json", path });
            try expectExit(0, json);
            if (json.stderr.len == 0 and !c.bless) {
                detail("{s}: a silent check/good fixture must not have a .diag golden\n", .{c.fixture.name});
                return error.UnexpectedDiagGolden;
            }
            try c.expectGolden("diag", json.stderr);
        }
        const r = try c.compiler(&.{ "dump", "--stage=interface", path });
        try expectExit(0, r);
        try c.expectGolden("iface", r.stdout);
    }

    /// Compare `actual` (fully materialised by the caller) with the golden,
    /// or write it when blessing.
    fn expectGolden(c: Case, ext: []const u8, actual: []const u8) !void {
        return c.expectGoldenMaybeBless(ext, actual, c.bless);
    }

    fn expectGoldenMaybeBless(c: Case, ext: []const u8, actual: []const u8, bless: bool) !void {
        const golden = try c.goldenPath(ext);
        if (bless) {
            try Io.Dir.cwd().writeFile(testing.io, .{ .sub_path = golden, .data = actual });
            detail("blessed {s}\n", .{golden});
            return;
        }
        const expected = Io.Dir.cwd().readFileAlloc(testing.io, golden, c.arena, .limited(world.max_stream_bytes)) catch |err| {
            detail("{s}: cannot read golden {s} ({t}); set BENI_WRITE_EXPECTED=1 to create it\n", .{ c.fixture.name, golden, err });
            return error.MissingGolden;
        };
        if (!std.mem.eql(u8, expected, actual)) {
            detail("{s}: output differs from {s}; set BENI_WRITE_EXPECTED=1 to bless\n--- expected ---\n{s}\n--- actual ---\n{s}\n", .{ c.fixture.name, golden, expected, actual });
            because("{s} differs: expected `{s}`, got `{s}`", .{ ext, oneLine(c.arena, expected), if (std.mem.eql(u8, ext, "diag")) summarize(c.arena, actual) else oneLine(c.arena, actual) });
            // `expected` is a `run/` stdout, which `runOnce` signs with its pass.
            if (!std.mem.eql(u8, ext, "diag") and !std.mem.eql(u8, ext, "expected") and !std.mem.eql(u8, ext, "release-expected")) classify("exit=0 {s}-differs", .{ext});
            return error.GoldenMismatch;
        }
    }
};

/// One line of a `.codes` golden (`plans/checker-rewrite.md` §2.3):
///
///   code [file:]line:col [contains "…" | lacks "…"]…
///   code [file:]line:*   [contains "…" | lacks "…"]…
///   code [file:]*        [contains "…" | lacks "…"]…
///
/// `file`, when given, must equal the span's file or be a path suffix of
/// it, which is how a project fixture names a diagnostic in one module.
///
/// `*` leaves the column (`line:*`) or the whole position open. It exists
/// for the one case a red fixture
/// cannot avoid: the finding fixes the code but the spec has not yet said
/// which region carries it. Each use says so in the fixture's intent
/// comment, and the slice that turns the fixture green blesses the real
/// `.diag`, which pins the position.
const CodeLine = struct {
    code: []const u8,
    file: ?[]const u8,
    /// Null: `*`, any position; a line with a null `col`: `line:*`.
    line: ?u32,
    col: ?u32,
    contains: []const []const u8,
    lacks: []const []const u8,

    /// The code, the file and the position agree (the text is checked
    /// separately, so a wrong text is reported as such).
    fn matchesAt(want: CodeLine, d: diagnostic.Diagnostic) bool {
        if (!std.mem.eql(u8, @tagName(d.code), want.code)) return false;
        if (want.file) |file| {
            const exact = std.mem.eql(u8, d.span.file, file);
            const suffix = std.mem.endsWith(u8, d.span.file, file) and d.span.file.len > file.len and
                d.span.file[d.span.file.len - file.len - 1] == '/';
            if (!exact and !suffix) return false;
        }
        if (want.line) |line| {
            if (d.span.start.line != line) return false;
        }
        if (want.col) |col| {
            if (d.span.start.col != col) return false;
        }
        return true;
    }

    fn at(want: CodeLine, arena: std.mem.Allocator) ![]const u8 {
        const line = want.line orelse return "*";
        const col = want.col orelse return std.fmt.allocPrint(arena, "{d}:*", .{line});
        return std.fmt.allocPrint(arena, "{d}:{d}", .{ line, col });
    }
};

/// `code:<a>,<b>…` over `diags`: their codes, sorted and unique.
fn codeSet(arena: std.mem.Allocator, diags: []const diagnostic.Diagnostic) ![]const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    for (diags) |d| try names.append(arena, @tagName(d.code));
    return joinSet(arena, names.items);
}

fn wantedSet(arena: std.mem.Allocator, wanted: []const CodeLine) ![]const u8 {
    var names: std.ArrayList([]const u8) = .empty;
    for (wanted) |w| try names.append(arena, w.code);
    return joinSet(arena, names.items);
}

fn joinSet(arena: std.mem.Allocator, names: [][]const u8) ![]const u8 {
    std.mem.sort([]const u8, names, {}, struct {
        fn lessThan(_: void, a: []const u8, b: []const u8) bool {
            return std.mem.lessThan(u8, a, b);
        }
    }.lessThan);
    var unique: std.ArrayList([]const u8) = .empty;
    for (names) |name| {
        if (unique.items.len != 0 and std.mem.eql(u8, unique.items[unique.items.len - 1], name)) continue;
        try unique.append(arena, name);
    }
    return std.mem.join(arena, ",", unique.items);
}

fn parseCodes(arena: std.mem.Allocator, text: []const u8) ![]const CodeLine {
    var out: std.ArrayList(CodeLine) = .empty;
    var lines = std.mem.splitScalar(u8, text, '\n');
    while (lines.next()) |raw| {
        const line = std.mem.trim(u8, raw, " \t\r");
        if (line.len == 0 or line[0] == '#') continue;
        var rest = line;
        const code = try word(&rest);
        // A misspelt code would keep a fixture red forever, signed as if
        // the finding were the reason: refuse it as malformed instead.
        if (std.meta.stringToEnum(diagnostic.Code, code) == null) return error.UnknownDiagnosticCode;
        const where = try word(&rest);
        // `[file:]line:col`, `[file:]line:*` (the line is fixed and the
        // column is open), or `[file:]*` (the position is open).
        var file: ?[]const u8 = null;
        var row: ?u32 = null;
        var col: ?u32 = null;
        const last = std.mem.lastIndexOfScalar(u8, where, ':');
        const tail = if (last) |l| where[l + 1 ..] else where;
        const head = if (last) |l| where[0..l] else "";
        if (std.mem.eql(u8, tail, "*")) {
            if (last != null) {
                // `line:*`, `file:line:*` or `file:*`.
                const mid = std.mem.lastIndexOfScalar(u8, head, ':');
                const piece = if (mid) |m| head[m + 1 ..] else head;
                if (std.fmt.parseInt(u32, piece, 10)) |n| {
                    row = n;
                    if (mid) |m| file = head[0..m];
                } else |_| file = head;
            }
        } else {
            if (last == null) return error.BadCodesLine;
            col = try std.fmt.parseInt(u32, tail, 10);
            const mid = std.mem.lastIndexOfScalar(u8, head, ':');
            row = try std.fmt.parseInt(u32, if (mid) |m| head[m + 1 ..] else head, 10);
            if (mid) |m| file = head[0..m];
        }
        var contains: std.ArrayList([]const u8) = .empty;
        var lacks: std.ArrayList([]const u8) = .empty;
        while (true) {
            rest = std.mem.trimStart(u8, rest, " \t");
            if (rest.len == 0) break;
            const verb = try word(&rest);
            rest = std.mem.trimStart(u8, rest, " \t");
            if (rest.len < 2 or rest[0] != '"') return error.BadCodesLine;
            const close = std.mem.indexOfScalarPos(u8, rest, 1, '"') orelse return error.BadCodesLine;
            const needle = rest[1..close];
            rest = rest[close + 1 ..];
            if (std.mem.eql(u8, verb, "contains")) {
                try contains.append(arena, needle);
            } else if (std.mem.eql(u8, verb, "lacks")) {
                try lacks.append(arena, needle);
            } else return error.BadCodesLine;
        }
        try out.append(arena, .{
            .code = code,
            .file = file,
            .line = row,
            .col = col,
            .contains = contains.items,
            .lacks = lacks.items,
        });
    }
    if (out.items.len == 0) return error.EmptyCodes;
    return out.items;
}

/// The next space-delimited word of `rest`, advancing past it.
fn word(rest: *[]const u8) ![]const u8 {
    const s = std.mem.trimStart(u8, rest.*, " \t");
    if (s.len == 0) return error.BadCodesLine;
    const end = std.mem.indexOfAny(u8, s, " \t") orelse s.len;
    rest.* = s[end..];
    return s[0..end];
}

/// The `-- comments` trailer of a tokens dump, one line per comment as
/// `<kind> <body>`.
///
/// Two things are dropped on the way, because the formatter is allowed to
/// change them: the POSITION, which is the whole point of moving a comment
/// onto its own line, and the whitespace between the marker and the body,
/// because `fmt/DocNoSpace` pins that `--|x` becomes `--| x`. The kind stays
/// — a doc block turning into a plain comment is a change of meaning — and
/// so does every byte of the body.
fn commentTrailer(arena: std.mem.Allocator, dump: []const u8) ![]const u8 {
    const heading = "-- comments\n";
    const at = std.mem.indexOf(u8, dump, heading) orelse return "";
    var out: std.ArrayList(u8) = .empty;
    var lines = std.mem.splitScalar(u8, dump[at + heading.len ..], '\n');
    while (lines.next()) |line| {
        if (line.len == 0) continue;
        // `<line>:<col> <kind> <text>`, and the text runs to the end.
        const after_position = std.mem.indexOfScalar(u8, line, ' ') orelse continue;
        const rest = line[after_position + 1 ..];
        const after_kind = std.mem.indexOfScalar(u8, rest, ' ') orelse rest.len;
        const kind = rest[0..after_kind];
        var body = std.mem.trimStart(u8, rest[@min(after_kind + 1, rest.len)..], "-");
        if (body.len != 0 and (body[0] == '|' or body[0] == '!')) body = body[1..];
        try out.appendSlice(arena, kind);
        try out.append(arena, ' ');
        try out.appendSlice(arena, std.mem.trimStart(u8, body, " \t"));
        try out.append(arena, '\n');
    }
    return out.items;
}

/// An AST dump with its top-level `(import …)` entries (each with the
/// `(exposed …)` lines under it) reordered by their text.
/// An AST dump without its markup text nodes: every `(markup_text "…")`
/// child is cut out with the line break and indentation before it, so the
/// parentheses after it close where they would have had it not been there.
fn withoutMarkupText(arena: std.mem.Allocator, dump: []const u8) ![]const u8 {
    const marker = "(markup_text \"";
    var out: std.ArrayList(u8) = .empty;
    var pos: usize = 0;
    while (std.mem.indexOfPos(u8, dump, pos, marker)) |at| {
        // Back over the indentation to the line break before the node.
        var cut = at;
        while (cut > pos and dump[cut - 1] == ' ') cut -= 1;
        if (cut > pos and dump[cut - 1] == '\n') cut -= 1;
        try out.appendSlice(arena, dump[pos..cut]);
        // Past the quoted text, its escapes included, and the `)`.
        var i = at + marker.len;
        while (i < dump.len and dump[i] != '"') : (i += 1) {
            if (dump[i] == '\\') i += 1;
        }
        pos = @min(i + 2, dump.len);
    }
    try out.appendSlice(arena, dump[pos..]);
    return out.items;
}

/// An AST dump with the spelling of every last-argument lambda undone:
/// `(paren (lambda …))` is the lambda, and `(pipe_left f (lambda …))` is
/// `f`'s callee applied to its arguments and the lambda. Those are the three
/// spellings `beni fmt` moves a trailing lambda between (language.md §12.3,
/// §12.5), and the parser builds the same application from each but for
/// the `paren` and the `pipe_left`, which lower to nothing.
fn withoutLambdaSpelling(arena: std.mem.Allocator, dump: []const u8) ![]const u8 {
    var out: std.ArrayList(u8) = .empty;
    var pos: usize = 0;
    while (std.mem.indexOfScalarPos(u8, dump, pos, '(')) |at| {
        pos = at;
        const node = try Sexp.parse(arena, dump, &pos);
        try node.write(arena, &out, 0);
        try out.append(arena, '\n');
    }
    return out.items;
}

/// A node of an AST dump: its head (the tag and its atoms) and children.
const Sexp = struct {
    head: std.ArrayList(u8) = .empty,
    children: std.ArrayList(*Sexp) = .empty,

    fn parse(arena: std.mem.Allocator, s: []const u8, pos: *usize) !*Sexp {
        const node = try arena.create(Sexp);
        node.* = .{};
        pos.* += 1; // `(`
        while (pos.* < s.len) {
            switch (s[pos.*]) {
                '(' => try node.children.append(arena, try parse(arena, s, pos)),
                ')' => {
                    pos.* += 1;
                    break;
                },
                ' ', '\n' => pos.* += 1,
                else => {
                    const start = pos.*;
                    if (s[start] == '"') {
                        pos.* += 1;
                        while (pos.* < s.len and s[pos.*] != '"') : (pos.* += 1) {
                            if (s[pos.*] == '\\') pos.* += 1;
                        }
                        pos.* = @min(pos.* + 1, s.len);
                    } else {
                        while (pos.* < s.len and std.mem.indexOfScalar(u8, " \n()", s[pos.*]) == null) pos.* += 1;
                    }
                    if (node.head.items.len != 0) try node.head.append(arena, ' ');
                    try node.head.appendSlice(arena, s[start..pos.*]);
                },
            }
        }
        const children = node.children.items;
        const is = struct {
            fn tag(n: *const Sexp, t: []const u8) bool {
                return std.mem.eql(u8, n.head.items, t);
            }
        };
        if (is.tag(node, "paren") and children.len == 1 and is.tag(children[0], "lambda")) return children[0];
        if (is.tag(node, "pipe_left") and children.len == 2 and is.tag(children[1], "lambda")) {
            if (is.tag(children[0], "apply")) {
                try children[0].children.append(arena, children[1]);
                return children[0];
            }
            node.head.clearRetainingCapacity();
            try node.head.appendSlice(arena, "apply");
        }
        return node;
    }

    fn write(node: *const Sexp, arena: std.mem.Allocator, out: *std.ArrayList(u8), depth: usize) !void {
        try out.appendNTimes(arena, ' ', 2 * depth);
        try out.append(arena, '(');
        try out.appendSlice(arena, node.head.items);
        for (node.children.items) |child| {
            try out.append(arena, '\n');
            try child.write(arena, out, depth + 1);
        }
        try out.append(arena, ')');
    }
};

fn sortImports(arena: std.mem.Allocator, dump: []const u8) ![]const u8 {
    // Each import block as `[start, end)` offsets into `dump`.
    var blocks: std.ArrayList([2]usize) = .empty;
    var out: std.ArrayList(u8) = .empty;
    var first_import: ?usize = null;
    var in_import = false;
    var pos: usize = 0;
    while (pos < dump.len) {
        const nl = std.mem.indexOfScalarPos(u8, dump, pos, '\n') orelse dump.len;
        const line_end = @min(nl + 1, dump.len);
        const line = dump[pos..nl];
        if (std.mem.startsWith(u8, line, "  (import")) {
            if (first_import == null) first_import = out.items.len;
            try blocks.append(arena, .{ pos, line_end });
            in_import = true;
        } else if (in_import and std.mem.startsWith(u8, line, "    ")) {
            blocks.items[blocks.items.len - 1][1] = line_end; // a continuation of the import above
        } else {
            try out.appendSlice(arena, dump[pos..line_end]);
            in_import = false;
        }
        pos = line_end;
    }
    const at = first_import orelse return dump;
    std.mem.sort([2]usize, blocks.items, dump, struct {
        fn lessThan(d: []const u8, a: [2]usize, b: [2]usize) bool {
            return std.mem.lessThan(u8, d[a[0]..a[1]], d[b[0]..b[1]]);
        }
    }.lessThan);
    var sorted: std.ArrayList(u8) = .empty;
    try sorted.appendSlice(arena, out.items[0..at]);
    for (blocks.items) |b| try sorted.appendSlice(arena, dump[b[0]..b[1]]);
    try sorted.appendSlice(arena, out.items[at..]);
    return sorted.items;
}

fn expectExit(expected: u8, r: world.Result) !void {
    if (r.exit_code != expected) {
        detail("expected exit {d}, got {d}\n--- stdout ---\n{s}\n--- stderr ---\n{s}\n", .{ expected, r.exit_code, r.stdout, r.stderr });
        because("exit {d}, expected {d}: {s}: {s}", .{ r.exit_code, expected, summarize(scratch.allocator(), r.stderr), messageHead(scratch.allocator(), r.stderr) });
        classify("{s}", .{failSignature(scratch.allocator(), r)});
        return error.UnexpectedExitCode;
    }
}

/// The pass a `run/` fixture's build belongs to, by its `--out`: `dev` or
/// `release`.
fn passName(out_dir: []const u8) []const u8 {
    if (std.mem.eql(u8, out_dir, "out-in-place")) return "dev-in-place";
    if (std.mem.eql(u8, out_dir, "out-stores")) return "dev-stores";
    if (std.mem.eql(u8, out_dir, "release-stores")) return "release-stores";
    if (std.mem.eql(u8, out_dir, "release-lists-v3")) return "release-lists-v3";
    if (std.mem.eql(u8, out_dir, "release-library")) return "release-library";
    if (std.mem.eql(u8, out_dir, "out-library")) return "dev-library";
    return if (std.mem.eql(u8, out_dir, "release")) "release" else "dev";
}
