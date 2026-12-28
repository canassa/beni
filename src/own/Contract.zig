//! The ownership checker, layer 2: contracts (`ownership-kernel.md` §4; research report
//! 110 §6.4, §6.5; report 111 §2).
//!
//! A contract is a table over the locations of a signature:
//!
//! - for each parameter location, whether the body **reads** it, **writes**
//!   it (the caller must hand it `own`) and lets it **escape**;
//! - for each result location, its **sources**: the cells it can hold, each
//!   a named, positive fact (`Src`);
//! - for each function parameter, what the body hands it (`Fn`).
//!
//! A location with no source holds no cell: the body's frame had no atom
//! there (a recursion that never ends, `Nil`'s lists). That is a positive
//! fact of the body's walk, never a default. A walk that gives up publishes
//! no contract at all (`Check.walkDecl`), and a caller reads a callee with
//! no contract as unknown code: each argument escapes and the answer holds
//! every argument.
//!
//! Layout numbers are those of the module that owns the contract
//! (`Loc.Table`). `Published` holds the layouts as label paths, so another
//! module reads a contract into its own table (`import`).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Loc = @import("Loc.zig");

pub const none = Loc.none;

/// No constructor, or any (`Contract.arm_sel`, `arm_ans`).
pub const arm_any: u16 = std.math.maxInt(u16);

/// One source of a result location, or of what a body hands a function
/// parameter. Every kind names cells (`ownership-kernel.md` §4.2):
///
/// - `outside`: a cell that is outside every frame of the program's walk —
///   a top-level value's, a cell's contents, JavaScript's. No frame may
///   write it, and it holds no cell of any frame: what went into a cell or
///   to JavaScript escaped in the frame that put it there.
/// - `fresh`: a cell the body made, named by its allocation site `a` in the
///   body's frame. Two sources with one `a` may be one cell. `e` is 1 when
///   the body let that cell escape (a cell, a task, unknown code holds it).
/// - `param`: the cells of parameter `a` at entry `e` of its layout.
/// - `answer`: the cells that the function at parameter `a` answers at
///   entry `e` of its result layout.
/// - `twice`: the location is a summary location, and one of its cells can
///   be at two of its places. It keeps its claim; its parts are not apart,
///   so a part of it is all of it, and a callee that writes it is refused.
/// - `held`: the cells that the functions held at parameter location `a`
///   (an index of `Contract.flags`: a location of a function type below a
///   parameter, a list's elements, a field, a closure's capture) answer at
///   entry `e` of their result layout (kernel §6 rule 2, *A function held
///   in a value*). `Contract.held[a]` is what the body does with them.
/// - `decoded`: the cell that a decoding run of the schema at parameter
///   `a` answers at this location (kernel §6 rule 14, *A decoding run of a
///   parameter's schema*): a new cell of site `e` where the caller's
///   argument there decodes to new cells (`Frame.freshSchema`), else
///   `outside`. `p` is 1 when the body let the cell escape, as `fresh`'s `e`.
pub const Src = struct {
    kind: Kind,
    a: u16 = 0,
    e: u16 = 0,
    /// A `param` source whose cells are at positions of the list that
    /// parameter `a` is (kernel §6 rule 10, *A position*): 0 for none, else
    /// `1 + 2·q + k`, where parameter `q` names one position of that list
    /// and `k` is 0 for the element at it, 1 for every other element. A
    /// caller reads the cells of its argument there at those positions of
    /// its own match for the argument and the index (`Frame.posKey`). A
    /// reader that does not read it reads the cells with no position: the
    /// pessimistic side.
    p: u8 = 0,
    /// A `param` or an `answer` source of a type variable's location of a
    /// walked body's result, or of what it hands a function parameter, whose
    /// cells there are the source's value at the same place, as it is: no
    /// call of the body can answer a new value of that variable (kernel §3.4,
    /// *a walked body's own type variables*, `Frame.taintCall`). A caller
    /// reads it as a cell's row's: the part at that place, not every cell
    /// below the variable. False reads every cell below: the pessimistic side.
    same_place: bool = false,

    pub const Kind = enum(u8) { outside, fresh, param, answer, twice, held, decoded };
    pub const outside: Src = .{ .kind = .outside };
    pub const twice: Src = .{ .kind = .twice };

    pub fn fresh(k: u32, escaped: bool) Src {
        return .{ .kind = .fresh, .a = @intCast(@min(k, std.math.maxInt(u16))), .e = @intFromBool(escaped) };
    }

    /// `p` for parameter `q` and position `k` (0 or 1), or 0 when `q` cannot be named.
    pub fn posOf(q: usize, k: u32) u8 {
        if (q >= 127) return 0;
        return @intCast(1 + 2 * q + k);
    }

    pub fn key(s: Src) u64 {
        return (@as(u64, @intFromBool(s.same_place)) << 48) | (@as(u64, s.p) << 40) | (@as(u64, @backingInt(s.kind)) << 32) | (@as(u64, s.a) << 16) | s.e;
    }
    pub fn eql(x: Src, y: Src) bool {
        return x.key() == y.key();
    }
};

/// The kind of a point where code of the caller can run inside a call
/// (kernel §13 item 11, amended 2026-12-16, #3005): a switch point, a run of
/// the function at a location, a fork of it.
pub const MomentKind = enum(u8) { park, run, fork };

/// A source a moment's cell holds at contents location `loc` (an index of
/// `Contract.flags`), and whether a write before the moment wrote it in
/// place after the cell took it under the name it holds it by (`stale`).
pub const Held = struct {
    loc: u32,
    src: Src,
    stale: bool = false,
    /// A write before the moment wrote the cell, and the cell holds it
    /// under a name given after the write (a store of the written value):
    /// what code of the caller reads there is the new value.
    renamed: bool = false,

    fn key(h: Held) [2]u64 {
        return .{ (@as(u64, h.loc) << 2) | (@as(u64, @intFromBool(h.renamed)) << 1) | @intFromBool(h.stale), h.src.key() };
    }
    fn less(_: void, x: Held, y: Held) bool {
        const a = x.key();
        const b = y.key();
        return a[0] < b[0] or (a[0] == b[0] and a[1] < b[1]);
    }
};

/// One moment of a handle (kernel §13 item 11, (B)): the join over every
/// event of one kind of point on every way of the body of what the cell
/// holds there (`held`), the sources a write after it writes in place
/// (`after`, `stale` false), the locations a write before it reaches
/// (`wrote`, indices of `flags`), and the kinds of the events before it
/// (`pre`, `kindCode`s). Each list is sorted, each entry once.
pub const Moment = struct {
    /// The handle, an index of `flags`; `none` for a park of no handle
    /// (kernel §13 item 11, (B)), which has only `pre`.
    h: u32,
    kind: MomentKind,
    /// The function location of a run or a fork, an index of `flags`; 0 for a park.
    k: u32 = 0,
    held: []const Held = &.{},
    after: []const Held = &.{},
    wrote: []const u32 = &.{},
    pre: []const u32 = &.{},

    /// Whether a holder that is not followed refuses the call at this
    /// moment (kernel §13 item 11, (C) 3): a park whose cell holds a value
    /// the body stored there (not the cell's own old contents at their own
    /// location, which a write of the caller's judges: item 12, *What the
    /// body stored*) and wrote in place before the park or after it.
    /// `off` is the contract's.
    pub fn parksWrite(m: Moment, off: []const u32) bool {
        if (m.kind != .park or m.h == none) return false;
        for ([_][]const Held{ m.held, m.after }, 0..) |hs, which| for (hs) |x| {
            if (which == 0 and !x.stale) continue;
            if (x.src.kind == .param and x.src.a + 1 < off.len and off[x.src.a] <= m.h and m.h < off[x.src.a + 1] and off[x.src.a] + x.src.e == x.loc) continue;
            return true;
        };
        return false;
    }
};

/// The code of a kind of point, as `Moment.pre` lists it.
pub fn kindCode(kind: MomentKind, k: u32) u32 {
    return switch (kind) {
        .park => 0,
        .run => 1 + 2 * k,
        .fork => 2 + 2 * k,
    };
}

/// `xs` sorted, each once.
pub fn normalHeld(arena: Allocator, xs: []const Held) Allocator.Error![]const Held {
    if (xs.len == 0) return &.{};
    const out = try arena.dupe(Held, xs);
    std.mem.sort(Held, out, {}, Held.less);
    var n: usize = 0;
    for (out) |x| {
        if (n != 0 and std.mem.eql(u64, &out[n - 1].key(), &x.key())) continue;
        out[n] = x;
        n += 1;
    }
    return out[0..n];
}

/// `xs` sorted, each once.
pub fn normalU32(arena: Allocator, xs: []const u32) Allocator.Error![]const u32 {
    if (xs.len == 0) return &.{};
    const out = try arena.dupe(u32, xs);
    std.mem.sort(u32, out, {}, std.sort.asc(u32));
    var n: usize = 0;
    for (out) |x| {
        if (n != 0 and out[n - 1] == x) continue;
        out[n] = x;
        n += 1;
    }
    return out[0..n];
}

/// The join of two moments of one handle and kind.
pub fn joinMoment(arena: Allocator, a: Moment, b: Moment) Allocator.Error!Moment {
    return .{
        .h = a.h,
        .kind = a.kind,
        .k = a.k,
        .held = try normalHeld(arena, try std.mem.concat(arena, Held, &.{ a.held, b.held })),
        .after = try normalHeld(arena, try std.mem.concat(arena, Held, &.{ a.after, b.after })),
        .wrote = try normalU32(arena, try std.mem.concat(arena, u32, &.{ a.wrote, b.wrote })),
        .pre = try normalU32(arena, try std.mem.concat(arena, u32, &.{ a.pre, b.pre })),
    };
}

fn momentLess(_: void, x: Moment, y: Moment) bool {
    if (x.h != y.h) return x.h < y.h;
    if (x.kind != y.kind) return @backingInt(x.kind) < @backingInt(y.kind);
    return x.k < y.k;
}

/// Moments joined by handle and kind, in that order.
pub fn normalMoments(arena: Allocator, xs: []const Moment) Allocator.Error![]const Moment {
    if (xs.len == 0) return &.{};
    const tmp = try arena.dupe(Moment, xs);
    std.mem.sort(Moment, tmp, {}, momentLess);
    var out: std.ArrayList(Moment) = .empty;
    for (tmp) |x| {
        if (out.items.len != 0) {
            const l = &out.items[out.items.len - 1];
            if (l.h == x.h and l.kind == x.kind and l.k == x.k) {
                l.* = try joinMoment(arena, l.*, x);
                continue;
            }
        }
        try out.append(arena, x);
    }
    return out.items;
}

/// The flags of a location (`Contract.flags`), sixteen bits since the
/// amendment of 2026-12-13 to kernel §13 item 12 (#2977).
pub const Flags = u16;

/// The body writes the location: the caller must hand it `own`.
pub const flag_w: Flags = 1;
/// The body lets the location escape.
pub const flag_e: Flags = 2;
/// The body reads the location, answers it or hands it on. A location with
/// no flag is one that the body does not look at.
pub const flag_r: Flags = 4;
/// The body hands the location to a function parameter that can write it.
pub const flag_s: Flags = 8;
/// The body answers the location: its cells are in the result. Another
/// operand of a call that writes is every location the callee reads or
/// answers (kernel §5, test 2): an answered cell that the callee writes
/// through another parameter is the written cell under the answer's name.
/// Alone it is no read at the call: the caller holds the answer and reads
/// its cells where it reads them (`reads`). That holds of a record's field
/// slot (kernel §11); every other location the body answers is read as well
/// (`flag_r`), as the checker has judged lists from the start.
pub const flag_a: Flags = 16;
/// On a cell's handle (kernel §13 item 12): the body holds a value taken out
/// of the cell's contents across a call where another fiber can run (a read
/// of it after such a call, an escape of it, or an answer of it that a later
/// switch point precedes), or hands the contents to a function that can run
/// other fibers while it holds them. No read at the call: the caller marks
/// its own holder of the handle, and a function that writes the contents in
/// another fiber is refused where a holder of the cell has the mark.
pub const flag_m: Flags = 32;
/// The body lets the location escape before a write of it, on a run that
/// makes both (kernel §6 rule 2, *A write before the escape*): a demand of
/// the body met an escape of its cells that can be on its run, or the
/// demand was refused. A location with `flag_w` and `flag_e` and no
/// `flag_b` escapes only after each write of it, so the caller notes its
/// escape after the call's writes. No read at the call.
pub const flag_b: Flags = 128;
// Bits 64 and 256 were `flag_p` and `flag_q` before 2026-12-16 (kernel §13
// item 11, amended that day, #3005): no flag has them in block version 9.

/// Whether the flags `x` of a location say the body reads it at the call:
/// any flag but the answer's and the marks.
pub fn reads(x: Flags) bool {
    return x & ~(flag_a | flag_m | flag_b) != 0;
}

/// What a body does with a function parameter: the use of that location
/// (research report 112 §2.1).
pub const Fn = struct {
    arity: u32,
    /// The function type's parameter layouts as the owner sees them, then its result layout.
    layouts: []const u32,
    /// Per parameter `k`, where its entries start in `supply`; one more for the end.
    off: []const u32,
    /// Per `(k, entry)`: what the owner hands there. A worded row that does
    /// not say what it hands a function hands it every cell of every
    /// parameter, not `free` (`Check.wordedFn`): a missing fact is the
    /// pessimistic one.
    supply: []const []const Src,
    /// Per `(k, entry)`: the owner does not read what it handed after the
    /// call, and nothing else that it handed can reach it. So the function
    /// can write there when each source is `own`.
    free: []const bool,
    /// The owner calls it, or hands it to a function that does.
    called: bool = false,
    /// The value goes where no contract describes its holder (the default):
    /// nothing above holds, and a function that writes its parameter cannot go here.
    lost: bool = false,
    /// The owner lets the function's answer escape, or a cell keeps it. So
    /// each cell that the answer can hold escapes at the call that gives the
    /// function.
    ans_escapes: bool = false,
    /// The entries of the answer that escape, one for each entry of
    /// `layouts[arity]`, where the owner knows which (a walked body's
    /// escapes of a function held in a value, kernel §6 rule 2, *Handed to
    /// a callee that runs it*). Empty: every entry, where `ans_escapes`.
    ans_escapes_at: []const bool = &.{},
    /// The owner writes a cell after it handed that cell to the function. So
    /// a function that keeps what it is handed cannot go here.
    rewrites: bool = false,
    /// The owner runs the function at most once in each call (a cell's
    /// callback, `cellupdate` and `cellmodify`): two runs of it in one call
    /// never answer one captured cell (kernel §13 item 2).
    once: bool = false,
    /// The owner's walk calls the function at most once in each call, and
    /// hands it to no other holder (kernel §12 item 8): a walked body only,
    /// whose answer holds what the function answers at the places its own
    /// walk put it, so a captured cell that the function answers is at one
    /// place of the owner's answer for each call, and a caller that reads
    /// two such answers compares their cells as atoms. A row's `once` is
    /// not this: what a cell's row keeps outlives the call.
    single: bool = false,
    /// The owner's walk runs the function at most once in each call: by
    /// one call of its own, or by handing it to one holder that runs it once
    /// (`once`, a cell's callback), and it hands it to no other holder
    /// and keeps it nowhere. What the words `once`, `cellupdate` and
    /// `cellmodify` say, compared with the walk (`Check.falseFnUse`;
    /// kernel §6 rule 10, *Below*, amended 2026-12-24; #3160). No caller
    /// reads it; a row's is what its words say.
    runs_once: bool = false,
    /// A defect can run the function (kernel §13 item 12, *A defect*): the
    /// owner keeps it where a throw at any point of any fiber runs it, not
    /// only a switch point (`Task.onDefect`, `Task.scheduler`'s hook, and
    /// a function that hands its parameter to one).
    defect: bool = false,
    /// The owner can run the function while the fiber that runs it is
    /// masked or lent to a scheduler of its own (kernel §13 item 12, *A
    /// defect*, (d)): `Task.uninterruptible`'s and `uninterruptibleMask`'s
    /// work, `Task.withScheduler`'s, and a function that hands its
    /// parameter to one. A throw in another fiber does not stop it there.
    runs_on: bool = false,
    /// The owner only starts the function in a new fiber of the scheduler
    /// it runs under, unmasked, and hands it to nothing else (`Task.spawn`,
    /// `spawnIn`, `spawnDetached`; a function that loses its parameter to
    /// one only): a writer can go here (kernel §13 item 12, *A defect*, (d)).
    forks: bool = false,
    /// The owner starts the function in a new root fiber, unmasked, of the
    /// program's scheduler, and hands it to nothing else (`Task.start`'s
    /// work; named). Not `forks`: the fiber is not of the scheduler the
    /// frame runs under, whose stop would stop it, so no writer goes here;
    /// but nothing masks it or lends it, so a hosting function can (kernel
    /// §13 item 12, *A defect*, (d), *Up*; #2622).
    starts: bool = false,
    /// The owner can hold the function past the call and run it where no
    /// call runs it within, at a holder that does not start it in a fiber of
    /// its own (`Frame.startedAt`): a list, a cell, unknown code, a wrapper
    /// it answers. A hosting function is refused there (kernel §13 item 12,
    /// *A defect*, (d), *Up*; #2622).
    kept_out: bool = false,
    /// The owner runs the function after a call of another of its own
    /// function parameters or captures that the owner's walk could not
    /// judge (its holder does): where that one can park the fiber masked or
    /// lend it, this one runs in the window (`Frame.siblingRunsOn`; kernel
    /// §13 item 12, *A defect*, (d), *After such a call*; #2622).
    after_call: bool = false,
    /// The owner can run the function within the call, in the fiber that
    /// makes it: its body calls it, or hands it to a holder that runs it
    /// within a call of the body, also where it loses it or keeps it as well
    /// (`lost`, a location with `flag_e` or `flag_a`). A function the owner
    /// only runs in a fiber it starts is not run within. Where the caller
    /// hands a function that can park the fiber masked or lend it, the call
    /// can (`Frame.ranWithin`; kernel §13 item 12, *A defect*, (d), *In the
    /// frame*, amended 2026-12-23; #3108).
    within: bool = false,
    /// The owner hands what the function answers to a function that writes
    /// it in place (kernel §6 rule 2, *A function held in a value*), or
    /// writes it itself (kernel §6 rule 8, *A write of what a function
    /// parameter answers*): each answer must be the function's own, as a
    /// fold's callback's is (kernel §6 rule 8, `answerOwn`). The caller that
    /// knows the function judges it.
    ans_own: bool = false,
    /// The entries of the answer that `ans_own` asks, one for each entry of
    /// `layouts[arity]`: each the owner writes, each above one of those,
    /// and each below a wide one (kernel §6 rule 8, *A write of what a
    /// function parameter answers*, amended 2026-12-23; #2821). Empty:
    /// every entry, where `ans_own`.
    ans_own_at: []const bool = &.{},
    /// The owner calls a function held here as a method of the parameter's
    /// record (`r.f a`, which JavaScript runs with `r` as `this`): a host
    /// function there can read and keep the record, so the caller lets the
    /// argument escape unless each function there is beni code (kernel §6
    /// rule 2, *A function held in a value*, *A field called as a method*).
    receiver: bool = false,
    /// Per parameter `k` of the owner (bit `k`): every run of the function
    /// ends before any run of the function at `k` starts, and the owner keeps
    /// it nowhere, answers it nowhere and hands it to nothing that can run it
    /// later (kernel §11 item 11, *The order of a callee's runs*). A row's is 0.
    before: u64 = 0,
    /// Per parameter `k` of the function, or empty for no fact: the known
    /// functions the owner hands it at `k` that no source of `supply` names
    /// (a top-level `same`, its own `λx → x`), each over the owner's
    /// parameters as `Contract.answers` names them (`Made`); null at `k`
    /// where one is not such a code (kernel §6 rule 2, *A function the
    /// holder knows*). A caller reads the answer of the function at `k`
    /// off them, handed what the function it knows hands there.
    hands: []const ?[]const Made = &.{},
};

pub const Contract = struct {
    arity: u32,
    /// The parameter layouts, then the result layout.
    layouts: []const u32,
    /// Per parameter, where its entries start in `flags`; one more for the end.
    off: []const u32,
    flags: []const Flags,
    /// Per result entry.
    res: []const []const Src,
    /// Per parameter: its function contract. Each parameter of a function
    /// type has one, also when the body does nothing with the function.
    /// Null for a parameter of a function type says that the checker does
    /// not follow it: a caller hands it a function as to the default
    /// (research report 112 §2.2).
    fns: []const ?*const Fn,
    /// Per parameter location (as `flags`), or empty: what the body does with
    /// every function that a location of a function type below a parameter
    /// can hold (a list's elements, a field, a capture), where the body calls
    /// one of them or hands it on (kernel §6 rule 2, *A function held in a
    /// value*). Null elsewhere: the flags say all the body does there.
    held: []const ?*const Fn = &.{},
    /// Parameter 0 has the word `entry`: the argument is a program's record.
    entry: bool = false,
    /// The result has the word `taken`: an element taken out of parameter 0,
    /// which the body's own frame reads as apart from the list (a trusted row
    /// of a loop of `core/` that hands each element once).
    taken: bool = false,
    /// A cell of a parameter can be at two locations of the result, or twice
    /// at one. When false, the result only rearranges what it takes: two
    /// parts of it are apart.
    nonlinear: bool = false,
    /// Where `nonlinear`, the entries of the result's layout at which a
    /// cell can be at two places: an entry that is `twice`, or that holds a
    /// cell another entry holds, in some value of the result's join
    /// (`Frame.markShared`). Empty: every entry (a worded row, a pessimistic
    /// contract). A fold's answer is refused only where its write reaches
    /// such an entry (kernel §6 rule 8, *One cell at two places of the
    /// answer, where the write reaches it*).
    dup_at: []const bool = &.{},
    /// The result can be an object that was there before the call. When
    /// false, each answer is a record, a tuple or a list that the body made
    /// where it answers it, so it is no element of an array that exists.
    old_result: bool = true,
    /// The result has the word `copyof` and is a record (`Record.copy`,
    /// kernel §11): a new object whose fields hold parameter 0's values. A
    /// direct call is applied as that (`Frame.recordCopy`); `res` says it
    /// for every other use, on the pessimistic side.
    record_copy: bool = false,
    /// The body reads a value at a type variable of its result that is not
    /// the value's own type (a cast, `Js.to (Js.from x)` at `b`; or the
    /// answer of a callee that does): a caller that fills the variable in
    /// with a type that has a part of no location reads, there, cells that
    /// no reader can name, so they escape at its call (kernel §3.4,
    /// `Frame.escapeHidden`; research report 150).
    casts: bool = false,
    /// Every answer of the walked body is parameter 0 itself, whole (through
    /// identities only): a call answers its argument as it is, whatever type
    /// the body read it at (`Frame.identityCall`; research report 151).
    exact: bool = false,
    /// The parameter (a capture of a code included, by its index in the
    /// contract) that every answer of the walked body is, whole (through
    /// identities only), or `none`: a caller that reads the answer as one
    /// function reads it as that argument itself, the function it is (kernel
    /// §6 rule 2, *A function that comes back out of its holder*; #3047).
    whole: u32 = none,
    /// A row of a cell's words (`Check.cellRow`: `Ref`, `Deferred`,
    /// `Task`): what it answers, stores and hands at a type variable is the
    /// value there as it is, so each part of it is at its own place below
    /// the variable (kernel §3.4, `Frame.paired_exact`).
    cell_row: bool = false,
    /// The body makes a call where another fiber can run (kernel §13 item
    /// 12): one whose callee may be impure or may suspend. A worded row's is
    /// true: its words say nothing of it.
    switches: bool = false,
    /// A run of the body can park its own fiber while it is masked or lent
    /// to a scheduler of its own (kernel §13 item 12, *A defect*, (d)): a
    /// throw in another fiber does not stop it. A worded row's is false:
    /// only `core/Task.beni` masks a fiber or lends it, and it is walked.
    runs_on: bool = false,
    /// A writer of a cell the body made runs at its switch points, or a
    /// callee or a function the body runs within a call has the bit
    /// (kernel §13 item 12, *A defect*, (d)): the body may not run masked.
    hosts: bool = false,
    /// A fiber the body started (a fork, a race's branch, `Task.start`)
    /// in which a writer or a reader of a cell runs can still run where
    /// the body returns: a mask or a lend of an ancestor of it while it is
    /// parked keeps it running after a throw, so no call after this one may
    /// park the fiber masked or lent (kernel §13 item 12, *A defect*, (d),
    /// *Descendants of a masked fiber*; #2638). Also where the body calls,
    /// or runs within a call, code with `hosts`: the writers and readers
    /// that code started outlive the call (#2653). Implies `hosts`.
    hosts_forked: bool = false,
    /// What a call leaves in a parameter's cells (kernel §13, *Renewal*):
    /// per parameter location, as `flags` is, null where the call leaves
    /// the location as it was, or the sources it holds from the call on. A
    /// location below a cell's contents step (`◆`) is renewed where the call
    /// stores into the cell (`Ref.set`, `update`, `modify`, a body that calls
    /// them): every location of the contents is, and each then holds its
    /// sources and nothing else. Empty where no location is renewed. A
    /// source `param` names the argument's cells as they were at the call.
    renew: []const ?[]const Src = &.{},
    /// A run of the call can leave one cell at two locations of a renewed
    /// parameter's cells (kernel §13 item 5, *One value of the renewal at a
    /// time*). When false, each run leaves each cell of a parameter at one
    /// location of it, though the arms of the body leave it at different ones
    /// and `renew` is their union: two locations of the version a caller makes
    /// are apart. A worded row's is true: its words state no count.
    renew_shared: bool = false,
    /// What the cell of each handle of a parameter holds at each kind of
    /// point where code of the caller can run inside the call (kernel §13
    /// item 11, amended 2026-12-16, #3005), sorted by handle and kind, one
    /// moment each (`normalMoments`). Empty: no such point. A caller plays
    /// them (`Frame.playMoments`).
    moments: []const Moment = &.{},
    /// The body's paths (kernel §13 item 13): one per arm of the `case`
    /// that answers it, each with what a run through that arm writes and
    /// renews. Empty where the body has fewer than two, or where no path
    /// says less than the union. Every other fact is the union's.
    paths: []const Path = &.{},
    /// The functions the body can answer as its whole result, where its
    /// result is of a function type, each a known code whose every capture
    /// is a whole parameter of the body or holds no cell (kernel §6 rule 2,
    /// *A function held in a value*, *A function a body answers*). Null: no
    /// fact; a caller reads the answer as a function it does not know. A
    /// group's rounds start from none (`Check.emptyContract`).
    answers: ?[]const Made = null,
    /// Per result entry, or empty for none: every function the body answers
    /// at that entry (a location of a function type) is beni code, or the
    /// function at a parameter location that it passes on, which a `param`
    /// source there names (kernel §6 rule 2, *A field called as a method*).
    /// No host function is there unless an argument holds one.
    fn_known: []const bool = &.{},
    /// Per result entry, or empty for none: the functions the body answers
    /// at that entry, a location of a function type below the whole result
    /// that names one value, each a known code as `answers` names them
    /// (kernel §6 rule 2, *A function held in a value a callee answers*).
    /// Null at an entry: no fact.
    answers_at: []const ?[]const Made = &.{},
    /// The body is a schema value whose decoding runs answer new cells
    /// (kernel §6 rule 14, *A schema value that decodes to new cells*): a
    /// top-level value's, read where it is named (`Frame.freshSchema`).
    fresh_schema: bool = false,
    /// The body's arms (kernel §6 rule 7, *A callee's arms*): where the
    /// body is a `case` on its parameter `arm_param` whose arms each match
    /// one constructor or whatever an arm before did not, the contract of a
    /// run through each arm (`Made.contract`; its other fields name no
    /// code). Empty where the body has none, or where no arm says less than
    /// the union and the arms answer no constructors that tell them apart.
    arms: []const Made = &.{},
    /// Per arm: the ordinal of the constructor its pattern matches, or
    /// `arm_any` for an arm that matches whatever no arm before it did.
    arm_sel: []const u16 = &.{},
    /// Per arm: the ordinal of the constructor that every value it answers
    /// is made with, or `arm_any` where no fact says.
    arm_ans: []const u16 = &.{},
    /// The parameter whose value the arms' `case` matches.
    arm_param: u16 = arm_any,

    /// The functions the body answers at result entry `e` (`answers_at`), or null.
    pub fn answersAtEntry(c: *const Contract, e: usize) ?[]const Made {
        if (c.answers_at.len == 0) return null;
        return c.answers_at[e];
    }

    /// The renewal of location `i` of `flags`, or null.
    pub fn renewAt(c: *const Contract, i: usize) ?[]const Src {
        if (c.renew.len == 0) return null;
        return c.renew[i];
    }

    /// The use of the functions held at location `i` of `flags`, or null.
    pub fn heldAt(c: *const Contract, i: usize) ?*const Fn {
        if (c.held.len == 0) return null;
        return c.held[i];
    }

    pub fn hasHeld(c: *const Contract) bool {
        for (c.held) |h| if (h != null) return true;
        return false;
    }

    pub fn renews(c: *const Contract) bool {
        for (c.renew) |r| if (r != null) return true;
        return false;
    }

    /// The body writes what a function it is handed, or one held in a value
    /// it is handed, answers, and asks its caller to hand it functions that
    /// answer their own (`Fn.ans_own`; kernel §6 rule 2, *What the holder
    /// hands back*). Code that calls it and follows no such function cannot
    /// say so: for that code the body writes what it is handed.
    pub fn asksOwn(c: *const Contract) bool {
        for (c.fns) |fo| if (fo) |x| if (x.ans_own) return true;
        for (c.held) |fo| if (fo) |x| if (x.ans_own) return true;
        return false;
    }

    pub fn writes(c: *const Contract) bool {
        for (c.flags) |f| if (f & flag_w != 0) return true;
        return false;
    }

    pub fn escapes(c: *const Contract) bool {
        for (c.flags) |f| if (f & flag_e != 0) return true;
        return false;
    }
};

/// A function a body answers (`Contract.answers`): a lambda or a local
/// function `inst` of the module that owns the contract, or of module
/// `decl[0]` where that is not `none` (a lambda a callee of another module
/// answered, `decl[1]` `none`), with its contract, or the named declaration
/// `decl` (`inst` is `none`). `caps[k]`: the
/// parameter of the answering body that capture `k` is, whole, or `none`
/// for a capture of no cell.
/// `Made.caps`: a capture that is a schema whose decoding runs answer new
/// cells and that holds no cell of the frame (kernel §6 rule 14): a caller
/// makes such a value there (`Frame.madeOf`).
pub const cap_fresh_schema: u32 = none - 1;

pub const Made = struct {
    contract: *const Contract,
    inst: u32,
    decl: [2]u32,
    own_params: u32,
    caps: []const u32,
};

/// Each list of known codes that contract `c` names at its own level:
/// `answers`, each entry's `answers_at`, the `Fn.hands` of each `fns`
/// and `held`, and the contracts of its `arms`. It is the one list of the places where a contract holds
/// another (kernel §7): the export and the import of layouts
/// (`eachLayout`), the cache block's index checks (`Block.valid`) and
/// `Enforce.madeFits` reach the nested contracts through it, so a place
/// added here is walked by each. Before, each kept its own list, and the
/// import's had no `Fn.hands` (#2920).
pub const Nested = struct {
    c: *const Contract,
    stage: u8 = 0,
    i: usize = 0,
    j: usize = 0,

    pub fn next(it: *Nested) ?[]const Made {
        while (true) switch (it.stage) {
            0 => {
                it.stage = 1;
                if (it.c.answers) |xs| return xs;
            },
            1 => {
                while (it.i < it.c.answers_at.len) {
                    const x = it.c.answers_at[it.i];
                    it.i += 1;
                    if (x) |xs| return xs;
                }
                it.stage = 2;
                it.i = 0;
            },
            2, 3 => {
                const fs = if (it.stage == 2) it.c.fns else it.c.held;
                while (it.i < fs.len) {
                    if (fs[it.i]) |g| while (it.j < g.hands.len) {
                        const x = g.hands[it.j];
                        it.j += 1;
                        if (x) |xs| return xs;
                    };
                    it.i += 1;
                    it.j = 0;
                }
                it.stage += 1;
                it.i = 0;
                it.j = 0;
            },
            4 => {
                it.stage = 5;
                if (it.c.arms.len != 0) return it.c.arms;
            },
            else => return null,
        };
    }
};

pub fn nested(c: *const Contract) Nested {
    return .{ .c = c };
}

/// The type below the slices, optionals and pointers of `T`.
fn Base(comptime T: type) type {
    return switch (@typeInfo(T)) {
        .optional => |o| Base(o.child),
        .pointer => |p| Base(p.child),
        else => T,
    };
}

/// The fields of `T` that hold a contract, a function contract or a known
/// code are exactly `names`.
fn nestingFields(comptime T: type, comptime names: []const []const u8) void {
    var got: []const []const u8 = &.{};
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types) |name, F| {
        const B = Base(F);
        if (B == Contract or B == Fn or B == Made) got = got ++ &[_][]const u8{name};
    }
    const text = "own/Contract.zig: a field of " ++ @typeName(T) ++ " that holds another contract changed. Walk it in `Nested` and `eachLayout`, then correct this list (kernel §7, *A contract crosses a module whole*).";
    if (got.len != names.len) @compileError(text);
    for (got, names) |g, n| if (!std.mem.eql(u8, g, n)) @compileError(text);
}

/// The fields of `T` that are lists of numbers (`[]const u32`) are exactly
/// `names`: a layout number is one of them, and a new one is a choice of
/// whether `eachLayout` converts it.
fn numberFields(comptime T: type, comptime names: []const []const u8) void {
    var got: []const []const u8 = &.{};
    const info = @typeInfo(T).@"struct";
    inline for (info.field_names, info.field_types) |name, F| {
        if (F == []const u32) got = got ++ &[_][]const u8{name};
    }
    const text = "own/Contract.zig: a list of numbers of " ++ @typeName(T) ++ " changed. If it holds layout numbers, `eachLayout` converts it; then correct this list (kernel §7, *A contract crosses a module whole*).";
    if (got.len != names.len) @compileError(text);
    for (got, names) |g, n| if (!std.mem.eql(u8, g, n)) @compileError(text);
}

comptime {
    // `Nested` and `eachLayout` walk these; `eachLayout` converts the
    // `layouts` of `Contract` and `Fn`, and no other list of numbers.
    nestingFields(Contract, &.{ "fns", "held", "answers", "answers_at", "arms" });
    nestingFields(Fn, &.{"hands"});
    nestingFields(Made, &.{"contract"});
    nestingFields(Path, &.{});
    numberFields(Contract, &.{ "layouts", "off" });
    numberFields(Fn, &.{ "layouts", "off" });
    numberFields(Made, &.{"caps"});
    numberFields(Path, &.{});
}

/// Every slice of layout numbers that contract `c` holds, at every depth:
/// its own, those of each `Fn` of `fns` and `held`, and those of each
/// contract that `nested` names, each handed once to `ctx.layouts`. A
/// layout number is of the module that made the contract (`Loc.Table`), so
/// whatever moves a contract to another module's table walks this.
pub fn eachLayout(c: *const Contract, ctx: anytype) Allocator.Error!void {
    try ctx.layouts(c.layouts);
    for ([_][]const ?*const Fn{ c.fns, c.held }) |fs| for (fs) |fo| if (fo) |g| try ctx.layouts(g.layouts);
    var it = nested(c);
    while (it.next()) |xs| for (xs) |x| try eachLayout(x.contract, ctx);
}

fn madeEql(ao: ?[]const Made, bo: ?[]const Made) bool {
    const a = ao orelse return bo == null;
    const b = bo orelse return false;
    if (a.len != b.len) return false;
    for (a, b) |x, y| {
        if (x.inst != y.inst or x.decl[0] != y.decl[0] or x.decl[1] != y.decl[1] or x.own_params != y.own_params) return false;
        if (!std.mem.eql(u32, x.caps, y.caps)) return false;
        if (!eql(x.contract, y.contract)) return false;
    }
    return true;
}

/// The answers of a join (`join`): each code of either, a code of both by
/// the join of its two contracts; none where either has none (no fact).
fn joinMade(arena: Allocator, ao: ?[]const Made, bo: ?[]const Made) Allocator.Error!?[]const Made {
    const a = ao orelse return null;
    const b = bo orelse return null;
    var out: std.ArrayList(Made) = .empty;
    try out.appendSlice(arena, a);
    for (b) |y| {
        const at = for (out.items, 0..) |x, i| {
            if (x.inst == y.inst and x.decl[0] == y.decl[0] and x.decl[1] == y.decl[1]) break i;
        } else null;
        if (at) |i| {
            const x = out.items[i];
            if (x.own_params != y.own_params or !std.mem.eql(u32, x.caps, y.caps) or x.contract.arity != y.contract.arity) return null;
            // Other layouts at one arity: no join, and no fact (#2979).
            out.items[i].contract = (try join(arena, x.contract, y.contract)) orelse return null;
        } else try out.append(arena, y);
    }
    return out.items;
}

/// `answers_at` of a join: per entry, as `joinMade`; none where either
/// names none (a bottom contract names none: a group's rounds then keep no
/// fact below the result until two rounds agree).
fn joinMadeAt(arena: Allocator, a: []const ?[]const Made, b: []const ?[]const Made) Allocator.Error![]const ?[]const Made {
    if (a.len == 0 or b.len == 0 or a.len != b.len) return &.{};
    const out = try arena.alloc(?[]const Made, a.len);
    for (out, a, b) |*o, x, y| o.* = try joinMade(arena, x, y);
    return out;
}

/// `fn_known` of a join: where both say so. A bottom contract (a group's
/// rounds start there) answers no function, so each of its entries is known.
fn joinKnown(arena: Allocator, a: []const bool, b: []const bool) Allocator.Error![]const bool {
    if (a.len != b.len) return &.{};
    const out = try arena.alloc(bool, a.len);
    for (out, a, b) |*o, x, y| o.* = x and y;
    return out;
}

/// One path of a body (kernel §13 item 13): a run through one arm of the
/// `case` that answers it.
pub const Path = struct {
    /// Per location of `flags`: a run through the path writes it.
    writes: []const bool,
    /// As `Contract.renew`, for a run through the path: empty where it
    /// renews nothing.
    renew: []const ?[]const Src = &.{},

    pub fn renewAt(p: *const Path, i: usize) ?[]const Src {
        if (p.renew.len == 0) return null;
        return p.renew[i];
    }
};

fn pathEql(a: Path, b: Path) bool {
    if (!std.mem.eql(bool, a.writes, b.writes)) return false;
    for (0..a.writes.len) |i| {
        const x = a.renewAt(i);
        const y = b.renewAt(i);
        if ((x == null) != (y == null)) return false;
        if (x) |xs| if (!srcsEql(xs, y.?)) return false;
    }
    return true;
}

/// Path `k` of `c` as a path: its own, or the union where `c` has none.
fn pathOf(c: *const Contract, k: usize) Path {
    if (c.paths.len != 0) return c.paths[k];
    return .{ .writes = &.{}, .renew = c.renew };
}

/// Whether path `p` of `c` writes location `i` (a contract with no paths: the union's flag).
fn pathWrites(c: *const Contract, p: Path, i: usize) bool {
    if (p.writes.len == 0) return c.flags[i] & flag_w != 0;
    return p.writes[i];
}

/// The renewal of two contracts at one location of parameter `j`: null
/// where neither renews it, else either's sources, or the location's own
/// cells where one leaves it as it was (kernel §13).
fn joinRenew(arena: Allocator, a: *const Contract, x: ?[]const Src, y: ?[]const Src, j: usize, i: usize) Allocator.Error!?[]const Src {
    if (x == null and y == null) return null;
    const self = [1]Src{.{ .kind = .param, .a = @intCast(j), .e = @intCast(i - a.off[j]) }};
    return try normal(arena, try std.mem.concat(arena, Src, &.{ x orelse &self, y orelse &self }));
}

/// The paths of the join of `a` and `b` (kernel §13 item 13): path by path,
/// a contract with none read as each path being its union; none where both
/// have none, or where they have other numbers of them.
fn joinPaths(arena: Allocator, a: *const Contract, b: *const Contract) Allocator.Error![]const Path {
    if (a.paths.len == 0 and b.paths.len == 0) return &.{};
    if (a.paths.len != 0 and b.paths.len != 0 and a.paths.len != b.paths.len) return &.{};
    const n = @max(a.paths.len, b.paths.len);
    const out = try arena.alloc(Path, n);
    for (out, 0..) |*o, k| {
        const p = pathOf(a, k);
        const q = pathOf(b, k);
        const writes = try arena.alloc(bool, a.flags.len);
        for (writes, 0..) |*w, i| w.* = pathWrites(a, p, i) or pathWrites(b, q, i);
        var renew: []const ?[]const Src = &.{};
        if (p.renew.len != 0 or q.renew.len != 0) {
            const rn = try arena.alloc(?[]const Src, a.flags.len);
            for (0..a.arity) |j| for (a.off[j]..a.off[j + 1]) |i| {
                rn[i] = try joinRenew(arena, a, p.renewAt(i), q.renewAt(i), j, i);
            };
            renew = rn;
        }
        o.* = .{ .writes = writes, .renew = renew };
    }
    return out;
}

fn dupPaths(a: Allocator, ps: []const Path) Allocator.Error![]const Path {
    const out = try a.alloc(Path, ps.len);
    for (out, ps) |*o, p| {
        const renew = try a.alloc(?[]const Src, p.renew.len);
        for (renew, p.renew) |*r, x| r.* = if (x) |xs| try a.dupe(Src, xs) else null;
        o.* = .{ .writes = try a.dupe(bool, p.writes), .renew = renew };
    }
    return out;
}

fn srcLess(_: void, x: Src, y: Src) bool {
    return x.key() < y.key();
}

/// `xs` sorted, each source once.
pub fn normal(arena: Allocator, xs: []const Src) Allocator.Error![]const Src {
    if (xs.len == 0) return &.{};
    const out = try arena.dupe(Src, xs);
    std.mem.sort(Src, out, {}, srcLess);
    var n: usize = 1;
    for (out[1..]) |x| {
        if (x.eql(out[n - 1])) continue;
        out[n] = x;
        n += 1;
    }
    return out[0..n];
}

fn srcsEql(a: []const Src, b: []const Src) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (!x.eql(y)) return false;
    return true;
}

fn union2(arena: Allocator, a: []const Src, b: []const Src) Allocator.Error![]const Src {
    if (a.len == 0) return b;
    if (b.len == 0 or srcsEql(a, b)) return a;
    const both = try arena.alloc(Src, a.len + b.len);
    @memcpy(both[0..a.len], a);
    @memcpy(both[a.len..], b);
    return normal(arena, both);
}

fn fnEql(a: ?*const Fn, b: ?*const Fn) bool {
    const x = a orelse return b == null;
    const y = b orelse return false;
    if (x.arity != y.arity or x.called != y.called or x.lost != y.lost or x.ans_escapes != y.ans_escapes or !std.mem.eql(bool, x.ans_escapes_at, y.ans_escapes_at) or x.rewrites != y.rewrites or x.once != y.once or x.single != y.single or x.runs_once != y.runs_once or x.defect != y.defect or x.runs_on != y.runs_on or x.forks != y.forks or x.starts != y.starts or x.kept_out != y.kept_out or x.after_call != y.after_call or x.within != y.within or x.ans_own != y.ans_own or !std.mem.eql(bool, x.ans_own_at, y.ans_own_at) or x.receiver != y.receiver or x.before != y.before) return false;
    if (!std.mem.eql(u32, x.layouts, y.layouts) or !std.mem.eql(bool, x.free, y.free)) return false;
    for (x.supply, y.supply) |s, t| if (!srcsEql(s, t)) return false;
    if (x.hands.len != y.hands.len) return false;
    for (x.hands, y.hands) |p, q| if (!madeEql(p, q)) return false;
    return true;
}

/// Whether a cell can be at two places of the result at entry `e` of its
/// layout (`dup_at`; every entry where the contract names none).
pub fn dupAt(c: *const Contract, e: usize) bool {
    if (!c.nonlinear) return false;
    return c.dup_at.len == 0 or c.dup_at[e];
}

/// The join of two contracts' `dup_at`: an entry either names, and every
/// entry where either names none.
fn joinDup(arena: Allocator, a: *const Contract, b: *const Contract) Allocator.Error![]const bool {
    if (!a.nonlinear) return if (b.nonlinear) b.dup_at else &.{};
    if (!b.nonlinear) return a.dup_at;
    if (a.dup_at.len == 0 or b.dup_at.len == 0 or a.dup_at.len != b.dup_at.len) return &.{};
    const out = try arena.alloc(bool, a.dup_at.len);
    for (out, a.dup_at, b.dup_at) |*o, x, y| o.* = x or y;
    return out;
}

fn heldEql(x: []const Held, y: []const Held) bool {
    if (x.len != y.len) return false;
    for (x, y) |p, q| if (!std.mem.eql(u64, &p.key(), &q.key())) return false;
    return true;
}

fn momentsEql(x: []const Moment, y: []const Moment) bool {
    if (x.len != y.len) return false;
    for (x, y) |p, q| {
        if (p.h != q.h or p.kind != q.kind or p.k != q.k) return false;
        if (!heldEql(p.held, q.held) or !heldEql(p.after, q.after)) return false;
        if (!std.mem.eql(u32, p.wrote, q.wrote) or !std.mem.eql(u32, p.pre, q.pre)) return false;
    }
    return true;
}

fn dupMoments(a: Allocator, xs: []const Moment) Allocator.Error![]const Moment {
    const out = try a.alloc(Moment, xs.len);
    for (out, xs) |*o, x| o.* = .{ .h = x.h, .kind = x.kind, .k = x.k, .held = try a.dupe(Held, x.held), .after = try a.dupe(Held, x.after), .wrote = try a.dupe(u32, x.wrote), .pre = try a.dupe(u32, x.pre) };
    return out;
}

pub fn eql(a: *const Contract, b: *const Contract) bool {
    if (a.arity != b.arity or a.entry != b.entry or a.taken != b.taken or a.nonlinear != b.nonlinear or !std.mem.eql(bool, a.dup_at, b.dup_at) or a.old_result != b.old_result or a.record_copy != b.record_copy or a.casts != b.casts or a.exact != b.exact or a.whole != b.whole or a.switches != b.switches or a.runs_on != b.runs_on or a.hosts != b.hosts or a.hosts_forked != b.hosts_forked or a.cell_row != b.cell_row or a.renew_shared != b.renew_shared) return false;
    if (!std.mem.eql(u32, a.layouts, b.layouts) or !std.mem.eql(Flags, a.flags, b.flags)) return false;
    if (a.res.len != b.res.len) return false;
    for (a.res, b.res) |s, t| if (!srcsEql(s, t)) return false;
    for (a.fns, b.fns) |f, g| if (!fnEql(f, g)) return false;
    for (0..a.flags.len) |i| if (!fnEql(a.heldAt(i), b.heldAt(i))) return false;
    for (0..a.flags.len) |i| {
        const x = a.renewAt(i);
        const y = b.renewAt(i);
        if ((x == null) != (y == null)) return false;
        if (x) |xs| if (!srcsEql(xs, y.?)) return false;
    }
    if (a.paths.len != b.paths.len) return false;
    for (a.paths, b.paths) |p, q| if (!pathEql(p, q)) return false;
    if (!momentsEql(a.moments, b.moments)) return false;
    if (!madeEql(a.answers, b.answers)) return false;
    if (!std.mem.eql(bool, a.fn_known, b.fn_known)) return false;
    if (a.fresh_schema != b.fresh_schema) return false;
    if (a.answers_at.len != b.answers_at.len) return false;
    for (a.answers_at, b.answers_at) |x, y| if (!madeEql(x, y)) return false;
    if (a.arm_param != b.arm_param or !std.mem.eql(u16, a.arm_sel, b.arm_sel) or !std.mem.eql(u16, a.arm_ans, b.arm_ans)) return false;
    if (!madeEql(a.arms, b.arms)) return false;
    return true;
}

/// Whether contract `c` says each function it answers at result entry `e` is known (`fn_known`).
pub fn fnKnownAt(c: *const Contract, e: usize) bool {
    return e < c.fn_known.len and c.fn_known[e];
}

/// `joinFn`'s answer where two readings of one function parameter's type
/// have other arities or layouts: no join keeps the facts of both.
const JoinError = Allocator.Error || error{Mismatch};

fn joinFn(arena: Allocator, a: ?*const Fn, b: ?*const Fn) JoinError!?*const Fn {
    const x = a orelse return b;
    const y = b orelse return a;
    // Two readings of one type do not agree: a supply names the locations
    // of one reading, which the other's indices do not name, so no union of
    // the two keeps both (`escapeSupplies` and `applyMarks` read it). The
    // join gives the walk up, loudly, as `join` does where the contracts'
    // own layouts differ (#2979, #2991). Before, every other fact took its
    // pessimistic side and `supply` was `x`'s alone, so a source of `y`'s
    // was a cell that did not escape or a handle that was not marked. No
    // program is known to reach it.
    if (x.arity != y.arity or !std.mem.eql(u32, x.layouts, y.layouts)) return error.Mismatch;
    const supply = try arena.alloc([]const Src, x.supply.len);
    const free = try arena.alloc(bool, x.free.len);
    for (supply, x.supply, y.supply) |*s, p, q| s.* = try union2(arena, p, q);
    for (free, x.free, y.free) |*f, p, q| f.* = p and q;
    // The entries that escape in either; every entry where either says
    // so without naming them.
    const esc_at: []const bool = if ((x.ans_escapes and x.ans_escapes_at.len == 0) or (y.ans_escapes and y.ans_escapes_at.len == 0)) &.{} else if (x.ans_escapes_at.len == 0) y.ans_escapes_at else if (y.ans_escapes_at.len == 0 or x.ans_escapes_at.len != y.ans_escapes_at.len) (if (y.ans_escapes_at.len == 0) x.ans_escapes_at else &.{}) else blk: {
        const both = try arena.alloc(bool, x.ans_escapes_at.len);
        for (both, x.ans_escapes_at, y.ans_escapes_at) |*o, p, q| o.* = p or q;
        break :blk both;
    };
    // The entries either asks own; every entry where either asks without
    // naming them (`Fn.ans_own_at`).
    const own_at: []const bool = if (!x.ans_own) (if (y.ans_own) y.ans_own_at else &.{}) else if (!y.ans_own) x.ans_own_at else if (x.ans_own_at.len == 0 or x.ans_own_at.len != y.ans_own_at.len) &.{} else blk: {
        const both = try arena.alloc(bool, x.ans_own_at.len);
        for (both, x.ans_own_at, y.ans_own_at) |*o, p, q| o.* = p or q;
        break :blk both;
    };
    const out = try arena.create(Fn);
    out.* = .{ .arity = x.arity, .layouts = x.layouts, .off = x.off, .supply = supply, .free = free, .called = x.called or y.called, .lost = x.lost or y.lost, .ans_escapes = x.ans_escapes or y.ans_escapes, .ans_escapes_at = esc_at, .rewrites = x.rewrites or y.rewrites, .once = x.once and y.once, .single = x.single and y.single, .runs_once = x.runs_once and y.runs_once, .defect = x.defect or y.defect, .runs_on = x.runs_on or y.runs_on, .forks = x.forks and y.forks, .starts = x.starts and y.starts, .kept_out = x.kept_out or y.kept_out, .after_call = x.after_call or y.after_call, .within = x.within or y.within, .ans_own = x.ans_own or y.ans_own, .ans_own_at = own_at, .receiver = x.receiver or y.receiver, .before = x.before & y.before, .hands = try joinHands(arena, x.hands, y.hands) };
    return out;
}

/// The join of two contracts of one signature: every flag and every source of both.
/// Null where the two have one arity and other layouts, or read one function
/// parameter, or one function held below a parameter, at two (`joinFn`,
/// #2991): no join keeps the
/// facts of both, and the caller gives the walk up, loudly, in every build
/// (`Frame.solveCodes`, `Check.solveGroup`).
pub fn join(arena: Allocator, a: *const Contract, b: *const Contract) Allocator.Error!?*const Contract {
    // Two contracts of one code have one set of layouts for one arity. A
    // local function's arity is its parameters and its captures, and a walk
    // can find a capture an earlier one did not (its bottom contract has
    // none; a function called before its binding): a contract of another
    // arity is of no use to the rounds, which walk again to a fixed point at
    // the new one. A join of two contracts of one arity and other layouts
    // would drop facts the rounds need (research report 148, kernel §9). No
    // program is known to reach it, and nothing rules it out by
    // construction: a local function's captures are listed in the order its
    // walk meets them. So it answers no contract, and the caller gives the
    // walk up (#2979). Before, a safe build panicked where the first had a
    // flag or a source (and dropped its other facts, a renewal, a function
    // parameter's supply, `switches`, silently), and every other build
    // answered the second and dropped the first's facts, a flag among them.
    if (a.arity != b.arity) return b;
    if (!std.mem.eql(u32, a.layouts, b.layouts)) return null;
    const flags = try arena.alloc(Flags, a.flags.len);
    for (flags, a.flags, b.flags) |*f, x, y| f.* = x | y;
    const res = try arena.alloc([]const Src, a.res.len);
    for (res, a.res, b.res) |*r, x, y| r.* = try union2(arena, x, y);
    const fns = try arena.alloc(?*const Fn, a.fns.len);
    // A function parameter read at two layouts: no join, as above (#2991).
    for (fns, a.fns, b.fns) |*f, x, y| f.* = joinFn(arena, x, y) catch |e| return if (e == error.Mismatch) null else error.OutOfMemory;
    var held: []const ?*const Fn = &.{};
    if (a.hasHeld() or b.hasHeld()) {
        const hs = try arena.alloc(?*const Fn, a.flags.len);
        for (hs, 0..) |*h, i| h.* = joinFn(arena, a.heldAt(i), b.heldAt(i)) catch |e| return if (e == error.Mismatch) null else error.OutOfMemory;
        held = hs;
    }
    // A location that one contract renews and the other leaves as it was
    // holds the renewal's sources or its own cells as they were (kernel §13).
    var renew: []const ?[]const Src = &.{};
    if (a.renews() or b.renews()) {
        const rn = try arena.alloc(?[]const Src, a.flags.len);
        for (0..a.arity) |j| for (a.off[j]..a.off[j + 1]) |i| {
            const x = a.renewAt(i);
            const y = b.renewAt(i);
            const self = [1]Src{.{ .kind = .param, .a = @intCast(j), .e = @intCast(i - a.off[j]) }};
            rn[i] = if (x == null and y == null) null else try normal(arena, try std.mem.concat(arena, Src, &.{ x orelse &self, y orelse &self }));
        };
        renew = rn;
    }
    const out = try arena.create(Contract);
    out.* = .{ .arity = a.arity, .layouts = a.layouts, .off = a.off, .flags = flags, .res = res, .fns = fns, .held = held, .entry = a.entry or b.entry, .taken = a.taken or b.taken, .nonlinear = a.nonlinear or b.nonlinear, .dup_at = try joinDup(arena, a, b), .old_result = a.old_result or b.old_result, .record_copy = a.record_copy and b.record_copy, .casts = a.casts or b.casts, .exact = a.exact and b.exact, .whole = if (a.whole == b.whole) a.whole else none, .switches = a.switches or b.switches, .runs_on = a.runs_on or b.runs_on, .hosts = a.hosts or b.hosts, .hosts_forked = a.hosts_forked or b.hosts_forked, .cell_row = a.cell_row and b.cell_row, .renew = renew, .renew_shared = a.renew_shared or b.renew_shared, .moments = try normalMoments(arena, try std.mem.concat(arena, Moment, &.{ a.moments, b.moments })), .paths = try joinPaths(arena, a, b), .answers = try joinMade(arena, a.answers, b.answers), .fn_known = try joinKnown(arena, a.fn_known, b.fn_known), .answers_at = try joinMadeAt(arena, a.answers_at, b.answers_at), .fresh_schema = a.fresh_schema and b.fresh_schema };
    return out;
}

// ---- across modules ----------------------------------------------------------

pub const ExEntry = struct { labels: []const u64, kind: Loc.Kind };

/// What the constructions of one constructor give up (kernel §6.13, *A
/// message a command builds*; `Check.Mod.ctorSites`): the label paths below
/// its argument where a construction of a call is not given up (`call_bad`)
/// and where a bare reference's is not (`bare_bad`), whether some bare
/// reference gives up nothing of its own (`bare_any`: it puts a value it is
/// handed in the message), and whether the constructor has one argument.
pub const MsgCtor = struct {
    type: u32,
    ordinal: u32,
    one_arg: bool,
    bare_any: bool,
    call_bad: []const []const u64,
    bare_bad: []const []const u64,
};

/// What a declaration does with loans of a cell's contents (`Loans.zig`,
/// under `--ownership-cell-loans`).
pub const LoanSummary = struct {
    /// The function parameters it hands a cell's contents.
    cb: u64 = 0,
    /// The parameters it stores (a part of) in a cell another holder can write.
    stores: u64 = 0,
    /// Its answer can be a loan.
    ans: bool = false,
    /// It runs a call that can run another holder's code.
    runs: bool = false,
    /// It may be the function a cell's update runs: with its first parameter
    /// a loan, nothing of it is refused.
    safe0: bool = false,
    /// Its answer can hold one object at two of its places.
    dup: bool = false,
    /// The module analysed it.
    known: bool = false,
};

/// What a module hands its importers: read-only once it is published.
pub const Published = struct {
    arena: std.heap.ArenaAllocator,
    /// By the module's layout number; a layout that no contract names is not filled.
    layouts: []?[]const ExEntry = &.{},
    /// By declaration.
    contracts: []?*const Contract = &.{},
    /// Each derived `eq` or `compare` of a nominal type that the module emits,
    /// and what the methods it calls, at any depth, can do (kernel §6.11). A
    /// row that is not here has no fact: an importer reads it as code that
    /// writes and keeps what it is handed.
    derived: []const DerivedFact = &.{},
    /// By declaration: its body reaches JavaScript (`Check.reachesJs`,
    /// kernel §6 rule 10, *A worded body is checked against its walk*). A
    /// declaration past the end is read as one that does.
    js: []const bool = &.{},
    /// A function of the module, or of a module it imports, can keep a
    /// message it is handed (`Check.Mod.keepsMessages`; kernel §6.13, *A
    /// message a command builds*, fact 4). Read by the modules that import
    /// it, each of which is checked after it.
    keeps_messages: bool = true,
    /// By declaration: the module reads it as a view's root that no entry
    /// of its own names (`Check.Mod.viewRoots`, kernel §6 rule 12, *A
    /// handler read at the event*, fact 1 (b)): an importer may name it only
    /// as a piece of a view's markup (`Check.Mod.checkPieces`).
    views: []const bool = &.{},
    /// Kernel §6.13, *A message a command builds*, across modules (*amended
    /// 2026-12-28*, #3284): each constructor of a type of the module with no
    /// type parameter, in a module with no decoder, whose every
    /// construction the walks saw given up or as a bare reference
    /// (`Check.Mod.ctorSites`). A constructor that is not here gives up
    /// nothing.
    msg_ctors: []const MsgCtor = &.{},
    /// The nominal types at which a function of the module, or of a module
    /// it imports, keeps a value it is handed (`Check.Mod.keptTypes`), by
    /// `TypeId`, sorted.
    msg_kept: []const u32 = &.{},
    /// The nominal types of other modules whose constructors the module, or
    /// a module it imports, writes outside a pattern (`Check.Mod.madeTypes`),
    /// by `TypeId`, sorted.
    msg_made: []const u32 = &.{},
    /// The module, or a module it imports, has a derived codec, which can
    /// build a value of any type with no construction.
    msg_decodes: bool = true,
    /// By declaration: what it does with loans of a cell's contents, under
    /// the hidden flag `--ownership-cell-loans` (`Loans.zig`; kernel §13
    /// item 14, proposed). Empty without the flag; never in a block: a run
    /// with the flag reads and writes no cache.
    loans: []const LoanSummary = &.{},

    pub fn deinit(p: *Published, gpa: Allocator) void {
        p.arena.deinit();
        gpa.destroy(p);
    }
};

fn exportLayout(p: *Published, loc: *const Loc.Table, gpa: Allocator, id: u32) Allocator.Error!void {
    if (p.layouts[id] != null) return;
    const a = p.arena.allocator();
    const es = loc.layoutEntries(id);
    const out = try a.alloc(ExEntry, es.len);
    var labels: std.ArrayList(u64) = .empty;
    defer labels.deinit(gpa);
    for (out, es) |*o, e| {
        labels.clearRetainingCapacity();
        try loc.labels(e.loc, &labels, gpa);
        o.* = .{ .labels = try a.dupe(u64, labels.items), .kind = e.kind };
    }
    p.layouts[id] = out;
}

/// The join of two `Fn.hands`: per parameter, the codes of either
/// (`joinMade`); no fact where either has none.
fn joinHands(arena: Allocator, a: []const ?[]const Made, b: []const ?[]const Made) Allocator.Error![]const ?[]const Made {
    if (a.len == 0 or b.len == 0 or a.len != b.len) return &.{};
    const out = try arena.alloc(?[]const Made, a.len);
    for (out, a, b) |*o, x, y| o.* = try joinMade(arena, x, y);
    return out;
}

fn dupMades(a: Allocator, xs: []const Made) Allocator.Error![]const Made {
    const ys = try a.alloc(Made, xs.len);
    for (ys, xs) |*y, x| y.* = .{ .contract = try dupContract(a, x.contract), .inst = x.inst, .decl = x.decl, .own_params = x.own_params, .caps = try a.dupe(u32, x.caps) };
    return ys;
}

fn dupHands(a: Allocator, hs: []const ?[]const Made) Allocator.Error![]const ?[]const Made {
    const out = try a.alloc(?[]const Made, hs.len);
    for (out, hs) |*o, xo| o.* = if (xo) |xs| try dupMades(a, xs) else null;
    return out;
}

fn dupFn(a: Allocator, f: *const Fn) Allocator.Error!*const Fn {
    const supply = try a.alloc([]const Src, f.supply.len);
    for (supply, f.supply) |*s, x| s.* = try a.dupe(Src, x);
    const out = try a.create(Fn);
    out.* = .{ .arity = f.arity, .layouts = try a.dupe(u32, f.layouts), .off = try a.dupe(u32, f.off), .supply = supply, .free = try a.dupe(bool, f.free), .called = f.called, .lost = f.lost, .ans_escapes = f.ans_escapes, .ans_escapes_at = try a.dupe(bool, f.ans_escapes_at), .rewrites = f.rewrites, .once = f.once, .single = f.single, .runs_once = f.runs_once, .defect = f.defect, .runs_on = f.runs_on, .forks = f.forks, .starts = f.starts, .kept_out = f.kept_out, .after_call = f.after_call, .within = f.within, .ans_own = f.ans_own, .ans_own_at = try a.dupe(bool, f.ans_own_at), .receiver = f.receiver, .before = f.before, .hands = try dupHands(a, f.hands) };
    return out;
}

fn dupContract(a: Allocator, c: *const Contract) Allocator.Error!*Contract {
    const res = try a.alloc([]const Src, c.res.len);
    for (res, c.res) |*r, x| r.* = try a.dupe(Src, x);
    const fns = try a.alloc(?*const Fn, c.fns.len);
    for (fns, c.fns) |*f, x| f.* = if (x) |g| try dupFn(a, g) else null;
    const held = try a.alloc(?*const Fn, c.held.len);
    for (held, c.held) |*h, x| h.* = if (x) |g| try dupFn(a, g) else null;
    const renew = try a.alloc(?[]const Src, c.renew.len);
    for (renew, c.renew) |*r, x| r.* = if (x) |xs| try a.dupe(Src, xs) else null;
    var answers: ?[]const Made = null;
    if (c.answers) |xs| {
        const ys = try a.alloc(Made, xs.len);
        for (ys, xs) |*o, x| o.* = .{ .contract = try dupContract(a, x.contract), .inst = x.inst, .decl = x.decl, .own_params = x.own_params, .caps = try a.dupe(u32, x.caps) };
        answers = ys;
    }
    const answers_at = try a.alloc(?[]const Made, c.answers_at.len);
    for (answers_at, c.answers_at) |*o, xo| {
        const xs = xo orelse {
            o.* = null;
            continue;
        };
        const ys = try a.alloc(Made, xs.len);
        for (ys, xs) |*y, x| y.* = .{ .contract = try dupContract(a, x.contract), .inst = x.inst, .decl = x.decl, .own_params = x.own_params, .caps = try a.dupe(u32, x.caps) };
        o.* = ys;
    }
    const out = try a.create(Contract);
    out.* = .{ .arity = c.arity, .layouts = try a.dupe(u32, c.layouts), .off = try a.dupe(u32, c.off), .flags = try a.dupe(Flags, c.flags), .res = res, .fns = fns, .held = held, .entry = c.entry, .taken = c.taken, .nonlinear = c.nonlinear, .dup_at = try a.dupe(bool, c.dup_at), .old_result = c.old_result, .record_copy = c.record_copy, .casts = c.casts, .exact = c.exact, .whole = c.whole, .switches = c.switches, .runs_on = c.runs_on, .hosts = c.hosts, .hosts_forked = c.hosts_forked, .cell_row = c.cell_row, .renew = renew, .renew_shared = c.renew_shared, .moments = try dupMoments(a, c.moments), .paths = try dupPaths(a, c.paths), .answers = answers, .fn_known = try a.dupe(bool, c.fn_known), .answers_at = answers_at, .fresh_schema = c.fresh_schema, .arms = try dupMades(a, c.arms), .arm_sel = try a.dupe(u16, c.arm_sel), .arm_ans = try a.dupe(u16, c.arm_ans), .arm_param = c.arm_param };
    return out;
}

/// Every layout `c` names, at every depth (`eachLayout`).
fn exportLayouts(p: *Published, loc: *const Loc.Table, gpa: Allocator, c: *const Contract) Allocator.Error!void {
    const Ex = struct {
        p: *Published,
        loc: *const Loc.Table,
        gpa: Allocator,
        fn layouts(e: @This(), ls: []const u32) Allocator.Error!void {
            for (ls) |l| try exportLayout(e.p, e.loc, e.gpa, l);
        }
    };
    try eachLayout(c, Ex{ .p = p, .loc = loc, .gpa = gpa });
}

/// What code that a walk does not follow can do with what it is handed: a
/// derived method through the methods of its parts, or a function handed
/// as evidence (kernel §6.11). `no_contract`: some of it is unknown code.
pub const Effect = struct {
    writes: bool = false,
    keeps: bool = false,
    no_contract: bool = false,
    /// The function writes a cell after it handed the cell to one of its
    /// function parameters (`Fn.rewrites`). The code that runs it hands
    /// that parameter a function in the default state, which keeps what it
    /// is handed (`ownership-kernel.md` §6.8).
    rewrites: bool = false,
    /// The code can park its fiber masked or lent to a scheduler of its own,
    /// or hosts a writer (`Contract.runs_on`, `hosts`; kernel §13 item 12,
    /// *A defect*, (d)). Code the compiler derives is a well-known method,
    /// which cannot suspend: neither.
    runs_on: bool = false,
    hosts: bool = false,
    hosts_forked: bool = false,

    pub fn join(x: Effect, y: Effect) Effect {
        return .{ .writes = x.writes or y.writes, .keeps = x.keeps or y.keeps, .no_contract = x.no_contract or y.no_contract, .rewrites = x.rewrites or y.rewrites, .runs_on = x.runs_on or y.runs_on, .hosts = x.hosts or y.hosts, .hosts_forked = x.hosts_forked or y.hosts_forked };
    }
    pub fn any(x: Effect) bool {
        return x.writes or x.keeps or x.no_contract or x.rewrites;
    }
};

/// Whether a function parameter of `c` has `rewrites`.
pub fn rewritesFn(c: *const Contract) bool {
    for (c.fns) |fo| if (fo) |g| if (g.rewrites) return true;
    return false;
}

/// What a module says of one derived method it emits (`Published.derived`):
/// the type (a `TypeId`), the method (`Dispatch.Derived.Kind`), and what
/// the methods it calls through the parts of the type can do.
pub const DerivedFact = struct { type: u32, kind: u8, effect: Effect };

/// The order of a module's derived facts: by type, then by method
/// (`derivedFact` searches it). The types are a session's ids, so a block
/// read in another session is put in this order again (`Block.read`).
pub fn derivedBefore(_: void, x: DerivedFact, y: DerivedFact) bool {
    return x.type < y.type or (x.type == y.type and x.kind < y.kind);
}

/// The first fact of `p` for derived method `kind` of type `ty`, or null.
pub fn derivedFact(p: *const Published, ty: u32, kind: u8) ?Effect {
    var lo: usize = 0;
    var hi: usize = p.derived.len;
    while (lo < hi) {
        const mid = (lo + hi) / 2;
        const f = p.derived[mid];
        if (f.type < ty or (f.type == ty and f.kind < kind)) lo = mid + 1 else hi = mid;
    }
    if (lo < p.derived.len and p.derived[lo].type == ty and p.derived[lo].kind == kind) return p.derived[lo].effect;
    return null;
}

/// The module's contracts, by declaration, as its importers read them.
pub fn publish(gpa: Allocator, loc: *const Loc.Table, contracts: []const ?*const Contract, derived: []const DerivedFact, js: []const bool) Allocator.Error!*Published {
    const p = try gpa.create(Published);
    p.* = .{ .arena = .init(gpa) };
    errdefer p.deinit(gpa);
    const a = p.arena.allocator();
    // Sorted by type and method, so that an importer finds a fact in
    // logarithmic time (`derivedFact`); the sort is stable.
    const facts = try a.dupe(DerivedFact, derived);
    std.mem.sort(DerivedFact, facts, {}, derivedBefore);
    p.derived = facts;
    p.js = try a.dupe(bool, js);
    p.layouts = try a.alloc(?[]const ExEntry, loc.layouts.items.len);
    @memset(p.layouts, null);
    p.contracts = try a.alloc(?*const Contract, contracts.len);
    for (p.contracts, contracts) |*to, from| {
        const c = from orelse {
            to.* = null;
            continue;
        };
        try exportLayouts(p, loc, gpa, c);
        to.* = try dupContract(a, c);
    }
    return p;
}

/// The reader's side of one imported module: its layouts in this module's table.
pub const Reader = struct {
    from: *const Published,
    layouts: []u32,
    contracts: []?*const Contract,
    tried: []bool,
    /// Safe builds: each layout of this module's table that `layout` gave,
    /// which `importLayouts` checks the imported contracts against.
    made: std.DynamicBitSetUnmanaged = .{},
    arena: Allocator,

    pub fn init(arena: Allocator, from: *const Published) Allocator.Error!Reader {
        const layouts = try arena.alloc(u32, from.layouts.len);
        @memset(layouts, none);
        const contracts = try arena.alloc(?*const Contract, from.contracts.len);
        @memset(contracts, null);
        const tried = try arena.alloc(bool, from.contracts.len);
        @memset(tried, false);
        return .{ .from = from, .layouts = layouts, .contracts = contracts, .tried = tried, .arena = arena };
    }

    fn layout(r: *Reader, gpa: Allocator, loc: *Loc.Table, id: u32) Allocator.Error!u32 {
        if (r.layouts[id] != none) return r.layouts[id];
        const es = r.from.layouts[id] orelse &.{};
        var out: std.ArrayList(Loc.Entry) = .empty;
        defer out.deinit(gpa);
        // The locations of the labels of the entry before: an entry shares
        // a prefix of its labels with the one before it, and only the labels
        // after that prefix are looked up. Each comparison and each lookup is
        // work of the module that reads the contract (kernel §8).
        var prev: []const u64 = &.{};
        var path: std.ArrayList(u32) = .empty;
        defer path.deinit(gpa);
        for (es) |e| {
            var same: usize = 0;
            while (same < prev.len and same < e.labels.len and prev[same] == e.labels[same]) same += 1;
            path.shrinkRetainingCapacity(same);
            loc.units +|= Loc.scanUnits(same) + (e.labels.len - same) * Loc.lookup_units;
            var at: u32 = if (same == 0) 0 else path.items[same - 1];
            for (e.labels[same..]) |l| {
                at = try loc.extend(at, @bitCast(l));
                try path.append(gpa, at);
            }
            prev = e.labels;
            try out.append(gpa, .{ .loc = at, .kind = e.kind, .single = !loc.loc_summary.items[at] });
        }
        const got = if (out.items.len == 0) loc.empty_layout else try loc.addLayout(out.items);
        r.layouts[id] = got;
        if (std.debug.runtime_safety) {
            if (got >= r.made.bit_length) try r.made.resize(r.arena, @max(got + 1, 2 * r.made.bit_length), false);
            r.made.set(got);
        }
        return got;
    }

    /// Declaration `decl`'s contract with this module's layout numbers, or null.
    pub fn contract(r: *Reader, gpa: Allocator, arena: Allocator, loc: *Loc.Table, decl: u32) Allocator.Error!?*const Contract {
        if (decl >= r.contracts.len) return null;
        if (r.tried[decl]) return r.contracts[decl];
        r.tried[decl] = true;
        const from = r.from.contracts[decl] orelse return null;
        const c = try dupContract(arena, from);
        try r.importLayouts(gpa, loc, c);
        r.contracts[decl] = c;
        return c;
    }

    /// Every layout of `c`, at every depth (`eachLayout`), in this module's
    /// table. `c` is the reader's own copy (`dupContract`), a tree, so each
    /// slice is converted once. A safe build checks that each layout the
    /// contract then names is one this reader gave (`made`): a number that no
    /// walk converted is caught unless it happens to equal one of those.
    /// Before, the layouts of `Fn.hands` kept the exporter's numbers, which
    /// indexed this module's table (#2920).
    fn importLayouts(r: *Reader, gpa: Allocator, loc: *Loc.Table, c: *const Contract) Allocator.Error!void {
        const Im = struct {
            r: *Reader,
            gpa: Allocator,
            loc: *Loc.Table,
            fn layouts(e: @This(), ls: []const u32) Allocator.Error!void {
                for (@constCast(ls)) |*l| l.* = try e.r.layout(e.gpa, e.loc, l.*);
            }
        };
        try eachLayout(c, Im{ .r = r, .gpa = gpa, .loc = loc });
        if (std.debug.runtime_safety) {
            const Ck = struct {
                made: *const std.DynamicBitSetUnmanaged,
                fn layouts(e: @This(), ls: []const u32) Allocator.Error!void {
                    for (ls) |l| if (l >= e.made.bit_length or !e.made.isSet(l))
                        std.debug.panic("ownership: an imported contract names layout {d}, which its reader did not make", .{l});
                }
            };
            try eachLayout(c, Ck{ .made = &r.made });
        }
    }
};

// #2979: two contracts of one arity and other layouts have no join, in every
// build; the first one's flag (`flag_b` here) is never dropped for the
// second. No program is known to reach the case, so this test calls the
// join itself.
test "a join of two contracts of one arity and other layouts answers no contract" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const off = [_]u32{ 0, 1 };
    const flags_a = [_]Flags{flag_b};
    const flags_b = [_]Flags{0};
    const fns = [_]?*const Fn{null};
    const a: Contract = .{ .arity = 1, .layouts = &.{ 1, 0 }, .off = &off, .flags = &flags_a, .res = &.{}, .fns = &fns };
    const b: Contract = .{ .arity = 1, .layouts = &.{ 2, 0 }, .off = &off, .flags = &flags_b, .res = &.{}, .fns = &fns };
    try std.testing.expect((try join(arena, &a, &b)) == null);
    // One set of layouts: the join keeps the first one's flag.
    const c: Contract = .{ .arity = 1, .layouts = &.{ 1, 0 }, .off = &off, .flags = &flags_b, .res = &.{}, .fns = &fns };
    const j = (try join(arena, &a, &c)).?;
    try std.testing.expect(j.flags[0] & flag_b != 0);
    // Another arity: the second, and the rounds walk again at it.
    const d: Contract = .{ .arity = 0, .layouts = &.{0}, .off = &.{0}, .flags = &.{}, .res = &.{}, .fns = &.{} };
    try std.testing.expect((try join(arena, &a, &d)).? == &d);
}

// #2991: one function parameter read at two layouts has no join either: a
// supply names the locations of one reading, so the join answers no contract
// and the walk gives up, never one side's supply alone. No program is known
// to reach the case, so this test calls the join itself.
test "a join of two contracts whose function parameter has other layouts answers no contract" {
    var arena_state = std.heap.ArenaAllocator.init(std.testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const off = [_]u32{ 0, 1 };
    const flags = [_]Flags{0};
    const fn_off = [_]u32{ 0, 1 };
    const supply_x = [_][]const Src{&.{.{ .kind = .param, .a = 0 }}};
    const supply_y = [_][]const Src{&.{Src.outside}};
    const free = [_]bool{false};
    const fx: Fn = .{ .arity = 1, .layouts = &.{ 3, 0 }, .off = &fn_off, .supply = &supply_x, .free = &free };
    const fy: Fn = .{ .arity = 1, .layouts = &.{ 4, 0 }, .off = &fn_off, .supply = &supply_y, .free = &free };
    const fns_x = [_]?*const Fn{&fx};
    const fns_y = [_]?*const Fn{&fy};
    const a: Contract = .{ .arity = 1, .layouts = &.{ 1, 0 }, .off = &off, .flags = &flags, .res = &.{}, .fns = &fns_x };
    const b: Contract = .{ .arity = 1, .layouts = &.{ 1, 0 }, .off = &off, .flags = &flags, .res = &.{}, .fns = &fns_y };
    try std.testing.expect((try join(arena, &a, &b)) == null);
    // One layout: the join keeps both supplies.
    const fz: Fn = .{ .arity = 1, .layouts = &.{ 3, 0 }, .off = &fn_off, .supply = &supply_y, .free = &free };
    const fns_z = [_]?*const Fn{&fz};
    const c: Contract = .{ .arity = 1, .layouts = &.{ 1, 0 }, .off = &off, .flags = &flags, .res = &.{}, .fns = &fns_z };
    const j = (try join(arena, &a, &c)).?;
    try std.testing.expectEqual(@as(usize, 2), j.fns[0].?.supply[0].len);
    // Held below a parameter: the same.
    const held_x = [_]?*const Fn{&fx};
    const held_y = [_]?*const Fn{&fy};
    const fns_none = [_]?*const Fn{null};
    const d: Contract = .{ .arity = 1, .layouts = &.{ 1, 0 }, .off = &off, .flags = &flags, .res = &.{}, .fns = &fns_none, .held = &held_x };
    const e: Contract = .{ .arity = 1, .layouts = &.{ 1, 0 }, .off = &off, .flags = &flags, .res = &.{}, .fns = &fns_none, .held = &held_y };
    try std.testing.expect((try join(arena, &d, &e)) == null);
}
