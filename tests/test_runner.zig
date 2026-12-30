//! The test runner of every beni test binary: std's default runner, cut
//! down to what the build graph uses, plus sharding.
//!
//! One test binary is run as several processes, each of which runs only its
//! share of the tests: `BENI_TEST_SHARD=k/n` selects the tests whose index
//! `i` satisfies `i % n == k`, so neighbours in a file (often of a similar
//! cost) land in different processes. Unset or empty, the process runs every
//! test. `build.zig` sets it on each run, so the shards of one binary
//! partition its tests exactly, and a test cannot be left out of every
//! process.
//!
//! Two ways in, like std's runner:
//!   - `--listen=-`: the `std.zig.Server` protocol the build runner speaks,
//!     reporting the shard's tests as the binary's whole list.
//!   - no argument: run the shard and print one line per test with its wall
//!     and CPU time in milliseconds (`zorg build` does not show them),
//!     then a summary; exit 1 on any
//!     failure, leak or logged error.
//!
//! `--node-version=<text>` hands the black-box harness the Node version the
//! build asked for once (`node_version`).
//!
//! `BENI_TEST_TIMING=<dir>` makes the process record each test's wall and
//! CPU time, and everything the black-box harness spawns, into `<dir>`
//! (`timing.zig`); `zorg build test-time-report` reads the records.
//!
//! Each test gets a fresh `std.testing.allocator` (leaks are reported per
//! test), a fresh `std.testing.io`, and `std.testing.environ`. Fuzz tests run
//! their corpus and the empty input, as std's runner does in a build that is
//! not `-ffuzz`; this runner refuses `-ffuzz` builds.

pub const HangGuard = @import("hang_guard.zig");

const builtin = @import("builtin");
const std = @import("std");
const Io = std.Io;
const testing = std.testing;
/// The recorder, reached by the black-box harness as `@import("root").timing`.
pub const timing = @import("timing.zig");

/// `--node-version=<text>`: what `node --version` printed, asked once by
/// the build for every test process (`build.zig`), so a black-box process
/// does not start Node to learn it (`tests/blackbox/run_hash.zig`). Empty
/// when not given, and then the harness asks Node itself.
pub var node_version: []const u8 = "";

/// The executable used by subprocess smoke tests.
pub var executable: []const u8 = "";

/// `--cache-dir=<dir>`: the build's local cache, which the build runner
/// hands every test. A test that runs a child `zorg build` passes it on, so
/// the child reuses what this build compiled
/// (`tests/blackbox/gates_test.zig`). Empty when not given.
pub var cache_dir: []const u8 = "";

comptime {
    if (builtin.fuzz) @compileError("tests/test_runner.zig does not support -ffuzz builds");
}

pub const std_options: std.Options = .{
    // `attachCrashHandler` instead: std's handler can deadlock (#1197).
    .enable_segfault_handler = false,
    .logFn = log,
};

var log_err_count: usize = 0;
var fba_buffer: [16 * 1024]u8 = undefined;
var fba: std.heap.FixedBufferAllocator = .init(&fba_buffer);
var stdin_buffer: [4096]u8 = undefined;
var stdout_buffer: [4096]u8 = undefined;
const runner_io: Io = Io.Threaded.global_single_threaded.io();

/// The indices into `builtin.test_functions` this process runs, ascending.
var selected: []u32 = &.{};

pub fn main(init: std.process.Init.Minimal) void {
    attachCrashHandler();
    const args = init.args.toSlice(fba.allocator()) catch @panic("unable to parse command line arguments");
    executable = args[0];
    var listen = false;
    for (args[1..]) |arg| {
        if (std.mem.eql(u8, arg, "--budget-probe")) {
            readBudget(init.environ);
            timing.open(runner_io, init.environ, args[0]);
            budgetProbe();
            return;
        } else if (std.mem.startsWith(u8, arg, "--crash-probe=")) {
            crashProbe(arg["--crash-probe=".len..]);
            return;
        } else if (std.mem.startsWith(u8, arg, "--hang-guard-probe=")) {
            hangGuardProbe(arg["--hang-guard-probe=".len..]);
            return;
        } else if (std.mem.eql(u8, arg, "--listen=-")) {
            listen = true;
        } else if (std.mem.startsWith(u8, arg, "--seed=")) {
            testing.random_seed = std.fmt.parseUnsigned(u32, arg["--seed=".len..], 0) catch
                @panic("unable to parse --seed command line argument");
        } else if (std.mem.startsWith(u8, arg, "--node-version=")) {
            node_version = arg["--node-version=".len..];
        } else if (std.mem.startsWith(u8, arg, "--cache-dir=")) {
            cache_dir = arg["--cache-dir=".len..];
        } else {
            std.debug.panic("unrecognized command line argument: {s}", .{arg});
        }
    }
    selectShard(init.environ);
    readBudget(init.environ);
    timing.open(runner_io, init.environ, args[0]);
    // The tests run on a thread with a stack of their own rather than on the
    // main thread, whose size is whatever the shell's limit is: `zorg build`
    // raises that limit for everything it spawns and a shell does not, so
    // the deep-tree tests passed under the build and overflowed when the
    // binary was run by hand.
    const thread = std.Thread.spawn(.{ .stack_size = test_stack_size }, runAll, .{ init, listen }) catch
        return runAll(init, listen);
    thread.join();
}

/// The stack every test runs on. The compiler walks trees by recursion on
/// threads of 64 MiB; a Debug test binary's frames are several times a
/// release build's, and the deepest unit tests walk the deepest trees the
/// parser admits. Only the pages a test touches are ever mapped in.
const test_stack_size = 256 * 1024 * 1024;

fn runAll(init: std.process.Init.Minimal, listen: bool) void {
    if (listen) {
        mainServer(init) catch |err| std.debug.panic("internal test runner failure: {t}", .{err});
    } else {
        mainTerminal(init);
    }
}

/// Fill `selected` from `BENI_TEST_SHARD`.
fn selectShard(environ: std.process.Environ) void {
    const all = builtin.test_functions.len;
    var k: u32 = 0;
    var n: u32 = 1;
    const text = environ.getAlloc(std.heap.page_allocator, "BENI_TEST_SHARD") catch |err| switch (err) {
        error.EnvironmentVariableMissing => "",
        else => std.debug.panic("cannot read BENI_TEST_SHARD: {t}", .{err}),
    };
    if (text.len != 0) {
        const slash = std.mem.indexOfScalar(u8, text, '/') orelse
            std.debug.panic("BENI_TEST_SHARD must be k/n, got '{s}'", .{text});
        k = std.fmt.parseUnsigned(u32, text[0..slash], 10) catch
            std.debug.panic("BENI_TEST_SHARD must be k/n, got '{s}'", .{text});
        n = std.fmt.parseUnsigned(u32, text[slash + 1 ..], 10) catch
            std.debug.panic("BENI_TEST_SHARD must be k/n, got '{s}'", .{text});
        if (n == 0 or k >= n) std.debug.panic("BENI_TEST_SHARD must be k/n with k < n, got '{s}'", .{text});
    }
    const count = (all + n - 1 - k) / n;
    selected = std.heap.page_allocator.alloc(u32, count) catch @panic("out of memory");
    for (selected, 0..) |*s, j| s.* = @intCast(k + j * n);
}

const Outcome = struct {
    status: enum { pass, skip, fail },
    /// Allocations the test left behind in `std.testing.allocator`.
    leaks: usize,
    /// The CPU the test spent, its own and its children's.
    cpu_us: u64,
};

/// Set up the per-test globals std's runner sets, run test `index`, tear
/// down.
fn runOne(init: std.process.Init.Minimal, index: u32) Outcome {
    testing.environ = init.environ;
    testing.allocator_instance = .init(std.heap.page_allocator, .{
        .canary = 0xc3a701ba,
        .check_write_after_free = true,
    });
    testing.io_instance = .init(testing.allocator, .{
        .argv0 = .init(init.args),
        .environ = init.environ,
    });
    testing.log_level = .warn;
    log_err_count = 0;
    const test_fn = builtin.test_functions[index];
    timing.current_test = test_fn.name;
    crash_name.store(&builtin.test_functions[index].name, .release);
    const started: Started = .now();
    var guard: HangGuard = .{};
    // Corpus kinds and the playground's parts are suites: they guard each
    // individual case or program themselves.
    const suite = std.mem.startsWith(u8, test_fn.name, "corpus_test.test.corpus:") or
        std.mem.startsWith(u8, test_fn.name, "playground_test.test.part ");
    if (!suite) guard.start(test_fn.name) catch @panic("cannot start test hang guard");
    defer if (!suite) guard.finish();
    var status: @FieldType(Outcome, "status") = if (test_fn.func()) |_|
        .pass
    else |err| switch (err) {
        error.SkipZigTest => .skip,
        else => s: {
            std.debug.print("{s}: FAIL ({t})\n", .{ test_fn.name, err });
            if (@errorReturnTrace()) |trace| std.debug.dumpErrorReturnTrace(trace);
            break :s .fail;
        },
    };
    testing.io_instance.deinit();
    const leaks = testing.allocator_instance.deinit();
    const cpu_us = started.cpuUs();
    if (status == .pass and !suite and overBudget(test_fn.name, cpu_us)) status = .fail;
    if (timing.enabled()) started.record(test_fn.name, status);
    timing.current_test = "";
    crash_name.store(null, .release);
    return .{ .status = status, .leaks = leaks, .cpu_us = cpu_us };
}

/// The clocks at the start of a test, for its `timing.Test` record.
const Started = struct {
    at: Io.Timestamp,
    self: timing.Usage,
    children: timing.Usage,

    fn now() Started {
        return .{ .at = timing.now(), .self = timing.usage(.self), .children = timing.usage(.children) };
    }

    /// The CPU the process and its reaped children spent since `s`.
    fn cpuUs(s: Started) u64 {
        const self = timing.usage(.self);
        const children = timing.usage(.children);
        return (self.user_us -| s.self.user_us) + (self.sys_us -| s.self.sys_us) +
            (children.user_us -| s.children.user_us) + (children.sys_us -| s.children.sys_us);
    }

    fn record(s: Started, name: []const u8, status: @FieldType(Outcome, "status")) void {
        const self = timing.usage(.self);
        const children = timing.usage(.children);
        timing.write(.{ .@"test" = .{
            .name = name,
            .status = @tagName(status),
            .wall_us = timing.sinceUs(s.at),
            .user_us = self.user_us -| s.self.user_us,
            .sys_us = self.sys_us -| s.self.sys_us,
            .child_user_us = children.user_us -| s.children.user_us,
            .child_sys_us = children.sys_us -| s.children.sys_us,
        } });
    }
};

fn mainServer(init: std.process.Init.Minimal) !void {
    var stdin_reader: Io.File.Reader = .initStreaming(.stdin(), runner_io, &stdin_buffer);
    var stdout_writer: Io.File.Writer = .initStreaming(.stdout(), runner_io, &stdout_buffer);
    var server: std.zig.Server = .{
        .in = &stdin_reader.interface,
        .out = &stdout_writer.interface,
    };
    try server.serveStringMessage(.zig_version, builtin.zig_version_string);

    while (true) {
        const hdr = try server.receiveMessage();
        switch (hdr.tag) {
            .exit => {
                timing.close(@intCast(selected.len));
                return std.process.exit(0);
            },
            .query_test_metadata => {
                var gpa_state: std.heap.DebugAllocator(.{}) = .init;
                defer _ = gpa_state.deinit();
                const gpa = gpa_state.allocator();

                var string_bytes: std.ArrayList(u8) = .empty;
                defer string_bytes.deinit(gpa);
                try string_bytes.append(gpa, 0); // 0 is the null string.
                const names = try gpa.alloc(u32, selected.len);
                defer gpa.free(names);
                const expected_panic_msgs = try gpa.alloc(u32, selected.len);
                defer gpa.free(expected_panic_msgs);
                for (selected, names, expected_panic_msgs) |index, *name, *panic_msg| {
                    const test_name = builtin.test_functions[index].name;
                    name.* = @intCast(string_bytes.items.len);
                    try string_bytes.appendSlice(gpa, test_name);
                    try string_bytes.append(gpa, 0);
                    panic_msg.* = 0;
                }
                try server.serveTestMetadata(.{
                    .names = names,
                    .expected_panic_msgs = expected_panic_msgs,
                    .string_bytes = string_bytes.items,
                });
            },
            .run_test => {
                const position = try server.receiveBody_u32();
                try server.serveStringMessage(.test_started, &.{});
                const outcome = runOne(init, selected[position]);
                const Flags = std.zig.Server.Message.TestResults.Flags;
                try server.serveTestResults(.{
                    .index = position,
                    .flags = .{
                        .status = switch (outcome.status) {
                            .pass => .pass,
                            .skip => .skip,
                            .fail => .fail,
                        },
                        .fuzz = false,
                        .log_err_count = std.math.lossyCast(@FieldType(Flags, "log_err_count"), log_err_count),
                        .leak_count = std.math.lossyCast(@FieldType(Flags, "leak_count"), outcome.leaks),
                    },
                });
            },
            else => {
                std.debug.print("unsupported message: {x}\n", .{@backingInt(hdr.tag)});
                std.process.exit(1);
            },
        }
    }
}

fn mainTerminal(init: std.process.Init.Minimal) void {
    var passed: usize = 0;
    var skipped: usize = 0;
    var failed: usize = 0;
    var leaked: usize = 0;
    var logged: usize = 0;
    for (selected) |index| {
        const start = Io.Clock.awake.now(runner_io);
        const outcome = runOne(init, index);
        const elapsed = start.durationTo(Io.Clock.awake.now(runner_io));
        const ms = @as(f64, @floatFromInt(elapsed.nanoseconds)) / std.time.ns_per_ms;
        const cpu_ms = @as(f64, @floatFromInt(outcome.cpu_us)) / std.time.us_per_ms;
        std.debug.print("{d:>10.1} ms  {d:>10.1} ms CPU  {t}  {s}\n", .{ ms, cpu_ms, outcome.status, builtin.test_functions[index].name });
        switch (outcome.status) {
            .pass => passed += 1,
            .skip => skipped += 1,
            .fail => failed += 1,
        }
        if (outcome.leaks != 0) leaked += 1;
        if (log_err_count != 0) logged += 1;
    }
    timing.close(@intCast(selected.len));
    std.debug.print("{d} passed; {d} skipped; {d} failed; {d} leaked; {d} logged errors.\n", .{ passed, skipped, failed, leaked, logged });
    if (failed != 0 or leaked != 0 or logged != 0) std.process.exit(1);
}

pub fn log(
    comptime level: std.log.Level,
    comptime scope: @EnumLiteral(),
    comptime format: []const u8,
    args: anytype,
) void {
    if (@backingInt(level) <= @backingInt(std.log.Level.err)) log_err_count +|= 1;
    if (@backingInt(level) <= @backingInt(testing.log_level)) {
        std.debug.print("[" ++ @tagName(scope) ++ "] (" ++ @tagName(level) ++ "): " ++ format ++ "\n", args);
    }
}

/// `std.testing.fuzz` lands here: run the corpus, then the empty input.
pub fn fuzz(
    context: anytype,
    comptime testOne: fn (context: @TypeOf(context), *testing.Smith) anyerror!void,
    options: testing.FuzzInputOptions,
) anyerror!void {
    for (options.corpus) |input| {
        var smith: testing.Smith = .{ .in = input };
        try testOne(context, &smith);
    }
    var smith: testing.Smith = .{ .in = "" };
    try testOne(context, &smith);
}

fn hangGuardProbe(mode: []const u8) void {
    var guard: HangGuard = .{};
    guard.startFor("hang guard probe", .fromMilliseconds(25)) catch @panic("cannot start probe");
    if (std.mem.eql(u8, mode, "cancel")) {
        guard.finish();
        Io.sleep(runner_io, .fromMilliseconds(100), .awake) catch unreachable;
        return;
    }
    // `locked`: the test holds stderr's lock as it hangs; the guard reports anyway.
    if (std.mem.eql(u8, mode, "locked")) _ = std.debug.lockStderr(&.{}) else if (!std.mem.eql(u8, mode, "timeout")) @panic("unknown hang guard probe");
    while (true) Io.sleep(runner_io, .fromSeconds(1), .awake) catch unreachable;
}

/// `--crash-probe=<mode>`: a test that crashes, for the runner's own tests
/// (`tests/blackbox/gates_test.zig`). Each must fail at once, naming the
/// test. On a thread of 64 KiB, as a test's `small_stack` thread is:
///   - `segv` writes through a bad pointer;
///   - `overflow` recurses until the stack is gone;
///   - `locked` crashes while another thread holds stderr's lock, as a test
///     that is printing does;
///   - `selfinfo` overflows while it holds std's debug-info lock, as a thread
///     does inside a stack-trace capture: std's handler waited for that lock
///     forever, and the gates hung to their timeout with no line (#1171).
/// On the main thread: `main-segv` and `main-overflow`.
const CrashProbe = enum { segv, overflow, locked, selfinfo, @"main-segv", @"main-overflow" };

const probe_names: std.enums.EnumArray(CrashProbe, []const u8) = .init(.{
    .segv = "crash probe segv",
    .overflow = "crash probe overflow",
    .locked = "crash probe locked",
    .selfinfo = "crash probe selfinfo",
    .@"main-segv" = "crash probe main-segv",
    .@"main-overflow" = "crash probe main-overflow",
});

/// The test running now, for `onCrash`: a pointer to its name, stored and
/// loaded whole, so a crash never reads a name half written.
var crash_name: std.atomic.Value(?*const []const u8) = .init(null);

fn crashProbe(mode: []const u8) void {
    const probe = std.meta.stringToEnum(CrashProbe, mode) orelse @panic("unknown crash probe");
    const name = probe_names.getPtrConst(probe);
    crash_name.store(name, .release);
    var guard: HangGuard = .{};
    guard.start(name.*) catch @panic("cannot start probe guard");
    defer guard.finish();
    switch (probe) {
        .segv => Probe.onSmallThread(Probe.segv),
        .overflow => Probe.onSmallThread(Probe.overflow),
        .locked => {
            _ = std.Thread.spawn(.{}, Probe.holdStderr, .{}) catch @panic("cannot start probe thread");
            Io.sleep(runner_io, .fromMilliseconds(50), .awake) catch {};
            Probe.onSmallThread(Probe.segv);
        },
        .selfinfo => Probe.onSmallThread(Probe.overflowHoldingDebugInfo),
        .@"main-segv" => Probe.segv(),
        .@"main-overflow" => {
            Probe.boundMainStack();
            Probe.overflow();
        },
    }
}

/// The crashes `crashProbe` makes.
const Probe = struct {
    fn onSmallThread(comptime crash: fn () void) void {
        const t = std.Thread.spawn(.{ .stack_size = 64 << 10 }, crash, .{}) catch @panic("cannot start probe thread");
        t.join();
    }
    fn segv() void {
        const p: *volatile u32 = @ptrFromInt(64);
        p.* = 1;
    }
    fn deep(n: u64) u64 {
        var buf: [512]u8 = undefined;
        buf[n % buf.len] = @truncate(n);
        return @call(.never_inline, deep, .{n + 1}) +% buf[(n * 7) % buf.len];
    }
    fn overflow() void {
        std.mem.doNotOptimizeAway(deep(0));
    }
    fn holdStderr() void {
        _ = std.debug.lockStderr(&.{});
        while (true) Io.sleep(runner_io, .fromSeconds(1), .awake) catch {};
    }
    /// Take the lock std's stack-trace writer takes first
    /// (`SelfInfo.findModule`), and keep it.
    fn overflowHoldingDebugInfo() void {
        const SelfInfo = std.debug.SelfInfo;
        if (SelfInfo != void) {
            const info = std.debug.getSelfDebugInfo() catch unreachable;
            const io = std.Options.debug_io;
            if (@hasField(SelfInfo, "rwlock")) info.rwlock.lockUncancelable(io) else if (@hasField(SelfInfo, "mutex")) info.mutex.lockUncancelable(io) else info.lock.lockUncancelable(io);
        }
        overflow();
    }
    /// The main thread's stack grows on demand up to the soft stack limit,
    /// which `zorg build` raises and a shell can lift: hold the probe to 8 MiB.
    /// Linux reads the limit at each growth; macOS fixes the main stack at
    /// exec, 8 MiB unless the limit was raised, and may refuse the call.
    fn boundMainStack() void {
        const most = 8 << 20;
        const limits = std.posix.getrlimit(.STACK) catch @panic("cannot read the stack limit");
        if (limits.cur <= most) return;
        std.posix.setrlimit(.STACK, .{ .cur = most, .max = limits.max }) catch |err| switch (err) {
            error.LimitTooBig => {},
            error.PermissionDenied, error.Unexpected => @panic("cannot lower the stack limit"),
        };
    }
};

/// A crash (a bad pointer, a stack overflow, an illegal instruction) fails
/// the process at once, naming the test (#1197). std's handler prints a
/// stack trace under stderr's lock: a test thread holding that lock, or the
/// hang guard waiting on it, left every thread asleep and the guard silent.
/// This one takes no lock and allocates nothing: it writes one line with
/// `write(2)`, kills the test's child process groups and `_exit`s. It runs on
/// the per-thread alternate signal stack std sets up, so an overflowed
/// stack can still report. For a stack trace, run the one test under a
/// debugger.
fn attachCrashHandler() void {
    if (builtin.os.tag == .windows) return;
    const act: std.posix.Sigaction = .{
        .handler = .{ .sigaction = onCrash },
        .mask = std.posix.sigemptyset(),
        .flags = std.posix.SA.SIGINFO | std.posix.SA.RESETHAND | std.posix.SA.ONSTACK,
    };
    for ([_]std.posix.SIG{ .SEGV, .ILL, .BUS, .FPE }) |sig| std.posix.sigaction(sig, &act, null);
}

fn onCrash(sig: std.posix.SIG, _: *const std.posix.siginfo_t, _: ?*anyopaque) callconv(.c) void {
    const what = switch (sig) {
        .SEGV => "segmentation fault",
        .ILL => "illegal instruction",
        .BUS => "bus error",
        .FPE => "arithmetic exception",
        else => "signal",
    };
    rawWrite("FAIL: test crashed (");
    rawWrite(what);
    rawWrite("): ");
    rawWrite(if (crash_name.load(.acquire)) |name| name.* else "(between tests)");
    rawWrite("\n");
    HangGuard.killChildrenNow();
    HangGuard.hardExit(1);
}

/// `s` to stderr with `write(2)` alone: no lock, no buffer.
pub fn rawWrite(s: []const u8) void {
    var rest = s;
    while (rest.len > 0) {
        const rc = std.posix.system.write(2, rest.ptr, rest.len);
        const n: isize = if (@TypeOf(rc) == usize) @bitCast(rc) else rc;
        if (n <= 0) return;
        rest = rest[@intCast(n)..];
    }
}

/// `BENI_TEST_BUDGET_MS`: the CPU one test may spend, in milliseconds; a
/// test that spends more fails, naming itself and its cost (#1197). Unset:
/// no budget. `build.zig` sets 1 000 for the unit tests; the black-box
/// suites guard each case themselves. CPU, not wall: a loaded machine slows
/// every test's wall clock alike, and that is no test's fault.
var budget_us: ?u64 = null;

fn readBudget(environ: std.process.Environ) void {
    const text = environ.getAlloc(std.heap.page_allocator, "BENI_TEST_BUDGET_MS") catch |err| switch (err) {
        error.EnvironmentVariableMissing => return,
        else => std.debug.panic("cannot read BENI_TEST_BUDGET_MS: {t}", .{err}),
    };
    if (text.len == 0) return;
    const ms = std.fmt.parseUnsigned(u64, text, 10) catch std.debug.panic("BENI_TEST_BUDGET_MS must be a number of milliseconds, got '{s}'", .{text});
    budget_us = ms * std.time.us_per_ms;
}

/// Whether a test that spent `cpu_us` is over the budget; says so if it is.
fn overBudget(name: []const u8, cpu_us: u64) bool {
    const budget = budget_us orelse return false;
    if (cpu_us <= budget) return false;
    std.debug.print("FAIL: test over its CPU budget ({d} ms, budget {d} ms): {s}\n", .{ cpu_us / std.time.us_per_ms, budget / std.time.us_per_ms, name });
    return true;
}

/// `--budget-probe`: a test that spins past the budget, for the runner's own
/// tests (`tests/blackbox/gates_test.zig`); fails (exit 1) when over it.
fn budgetProbe() void {
    const started: Started = .now();
    var x: u64 = 0;
    while (started.cpuUs() < 50 * std.time.us_per_ms) x +%= 1;
    std.mem.doNotOptimizeAway(x);
    if (overBudget("budget probe", started.cpuUs())) std.process.exit(1);
}
