//! The loan rule for cells, behind the hidden flag `--ownership-cell-loans`
//! (`ownership-kernel.md` §13 item 14, *proposed, not decided*; #981). A
//! measuring spike: without the flag nothing here runs.
//!
//! With the flag, §13 item 11's refusal of a closure that writes the contents
//! of a cell it captured and goes to a holder the walk does not follow is
//! lifted (`Frame.flowCode`, `Frame.captureCells`). Such a closure then writes
//! the contents in place at times no frame sees. What keeps that sound is the
//! rule this file checks in every body of a module outside core:
//!
//! 1. **A loan** is a value that may be (part of) a cell's contents: the
//!    answer of `Ref.get`, the parameter of a function `Ref.update` or
//!    `Ref.modify` runs, what `Ref.modify` answers, a value stored in a cell
//!    from the store on, and anything built of one or read out of one.
//! 2. **A holder point** is a call that can run code of another holder of a
//!    cell: every switch point of item 12 (`switchAt`: a call that may be
//!    impure or suspend) but `Ref.get`, `Ref.set`, `Ref.make` and `Debug.log`,
//!    which run no code, and `Ref.update` and `Ref.modify` whose function runs
//!    no holder point itself.
//! 3. A loan may not be read after a holder point (it may have been written in
//!    place there), may not be handed to one, may not be answered (but by the
//!    function that a cell's update runs, whose answer is the new contents, and
//!    by a declaration whose callers read its answer as a loan), and may not be
//!    stored in another cell. A value stored in a cell that another holder can
//!    write must be the body's own: made here, never handed away.
//! 4. A cell the body made and names only as the first argument of the cell's
//!    words, at its own level (no closure captures it), has no other holder: its
//!    loans are judged by the walk as before, and are exempt.
//!
//! What a declaration does with loans is published for its importers (`Summary`
//! in `Contract.Published.loans`): the function parameters it hands a cell's
//! contents, the parameters it stores in a cell, whether its answer can be a
//! loan, whether it is a safe function for a cell's update, and whether it runs a
//! holder point. A declaration used as a value whose summary says any of the
//! first three is refused.
//!
//! The analysis is of the BIR, by type: a value whose type has no location
//! (`Int`, `String`) holds no loan. It is the pessimistic side everywhere: a
//! call's answer holds every loan of its arguments, a pattern binds every loan
//! of its scrutinee, and a closure holds every loan it captured.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const Check = @import("Check.zig");
const Contract = @import("Contract.zig");
const Dispatch = @import("../check/Dispatch.zig");
const Facts = @import("Facts.zig");

const Mod = Check.Mod;
const Inst = Bir.Inst;
const none = std.math.maxInt(u32);

pub const Summary = Contract.LoanSummary;

/// A name the analysis gives a value (`Token`): a loan of a cell's contents, or
/// the identity of a value the body holds (`id`), which a store makes a loan.
const Token = struct {
    loan: bool = false,
    /// The cell is one with no holder but the body (rule 4).
    exempt: bool = false,
    /// The body did not make it: a parameter's, a capture's, a callee's.
    foreign: bool = false,
    /// Handed to code that can keep it.
    escaped: bool = false,
    /// A parameter of the declaration: its index, else `none`.
    param: u32 = none,
    /// The cell's path (`Path`), for a loan.
    path: Path = .{},
    /// The holder point after which a read of it is refused, or `none`.
    stale: u32 = none,
    /// Where it was made: the instruction.
    site: u32 = none,
    /// The analysis level (closure depth) that made it.
    level: u32 = 0,
    /// A part of another token's value (a field, a position a pattern
    /// binds): that token, else `none` (`sub`).
    parent: u32 = none,
    /// The value holds one object at two of its places (`joinParts`).
    dup: bool = false,
    /// A new object whose fields are the parent's (`Record.copy`): a write
    /// of its own slots writes no loan.
    copy: bool = false,
};

/// A cell named by a local and up to four field accesses below it.
const Path = struct {
    local: u32 = none,
    n: u8 = 0,
    fields: [4]u32 = .{ none, none, none, none },

    fn eql(a: Path, b: Path) bool {
        if (a.local == none or b.local == none) return false;
        if (a.local != b.local or a.n != b.n) return false;
        return std.mem.eql(u32, a.fields[0..a.n], b.fields[0..b.n]);
    }
};

/// The tokens a value may hold, deduplicated; past `cap` the analysis keeps
/// the first `cap` and marks the value `many`, which every rule reads as a
/// loan of no exempt cell.
const Val = []const u32;
const cap = 48;

const Mode = enum { report, summary, callback };

/// One closure being analysed: the level its locals are bound at, and the
/// tokens of the outer locals its body reads (what it captures).
const Level = struct {
    caps: std.ArrayList(u32) = .empty,
    /// The body ran a holder point at this level.
    holder: bool = false,
    /// The first token made at this level.
    first_token: u32 = 0,
    /// The token of the contents a cell's update hands this level's
    /// function (`Ref.update`, `Ref.modify`), else `none`.
    own: u32 = none,
    /// The function wrote them in place already (`writtenInPlace`).
    own_written: bool = false,
};

const Body = struct {
    m: *Mod,
    gpa: Allocator,
    arena: Allocator,
    sums: *Sums,
    di: u32,
    d: Bir.Decl,
    mode: Mode,
    tokens: std.ArrayList(Token) = .empty,
    env: []Val,
    bound_level: []u32,
    levels: std.ArrayList(Level) = .empty,
    exempt_local: []bool,
    /// Per instruction of the declaration: a `Ref.make` of a cell with no
    /// other holder (rule 4).
    exempt_make: []bool = &.{},
    param_of_local: []u32,
    /// The decl's own summary, as this analysis finds it.
    out: Summary = .{},
    /// The token of a callback's parameter 0 (`Mode.callback`).
    cb_token: u32 = none,
    refused: u32 = 0,
    seen: std.AutoHashMapUnmanaged([2]u64, void) = .empty,
    /// The token of each part of a token's value made so far, by the token
    /// and the step (`sub`).
    subs: std.AutoHashMapUnmanaged([2]u64, u32) = .empty,
    /// The next closure read is the function a `Ref.modify` runs.
    pair_next: bool = false,
    /// The pairs such functions answer, by instruction: the first part is
    /// the answer and leaves the cell, so it may share with the second.
    pair_tails: std.ArrayList(u32) = .empty,
    /// The evidence terms judged in this body (`judgeTerm`): a tree of
    /// evidence is a DAG, and each node is judged once.
    /// By term index, allocated at the first evidence judged.
    judged: []bool = &.{},
    steps: u64 = 0,
    over: bool = false,

    fn deinit(b: *Body) void {
        b.tokens.deinit(b.gpa);
        for (b.levels.items) |*l| l.caps.deinit(b.gpa);
        b.levels.deinit(b.gpa);
        b.seen.deinit(b.gpa);
        b.subs.deinit(b.gpa);
        b.pair_tails.deinit(b.gpa);
    }
};

/// The summaries of the module's declarations, by declaration.
const Sums = struct {
    of: []Summary,
    /// By instruction: a write in place the walk accepted (`Line`).
    writes: []const bool = &.{},
};

/// Analyse every value declaration of the module: first its summaries to a
/// fixed point, then each body once more, reporting each refusal as a line.
pub fn run(m: *Mod, published: *Contract.Published) Allocator.Error!void {
    const gpa = m.gpa;
    const bir = m.bir;
    const nd = bir.decls.len;
    // The places the analysis reads count no work of the walk (kernel §8):
    // the flag must not move a limit.
    const units = m.loc.units;
    defer m.loc.units = units;
    var sums: Sums = .{ .of = try m.arena.alloc(Summary, nd) };
    @memset(sums.of, .{});
    const writes = try m.arena.alloc(bool, bir.insts.len);
    @memset(writes, false);
    for (m.lines.items) |l| if (!l.refused and l.inst < writes.len) {
        writes[l.inst] = true;
    };
    sums.writes = writes;
    const core = m.in.isCore(m.in.module);
    if (!core) {
        var round: u32 = 0;
        while (round < 16) : (round += 1) {
            var changed = false;
            for (bir.decls, 0..) |d, di| {
                if (!analysed(bir, d)) continue;
                const before = sums.of[di];
                var s = try analyse(m, &sums, @intCast(di), .summary);
                // Whether the declaration is a safe function for a cell's
                // update: analysed with its first parameter a loan.
                if (d.params > 0) {
                    const c = try analyse(m, &sums, @intCast(di), .callback);
                    s.safe0 = c.refused == 0;
                } else s.safe0 = false;
                // Monotone: what a round finds joins what the earlier found.
                s.cb |= before.cb;
                s.stores |= before.stores;
                s.ans = s.ans or before.ans;
                s.runs = s.runs or before.runs;
                s.dup = s.dup or before.dup;
                if (round != 0) s.safe0 = s.safe0 and before.safe0;
                sums.of[di] = .{ .cb = s.cb, .stores = s.stores, .ans = s.ans, .runs = s.runs, .safe0 = s.safe0, .dup = s.dup, .known = true };
                if (!std.meta.eql(sums.of[di], before)) changed = true;
            }
            if (!changed) break;
        } else {
            // No fixed point within the rounds: every declaration is the worst.
            for (sums.of) |*s| s.* = .{ .cb = std.math.maxInt(u64), .stores = std.math.maxInt(u64), .ans = true, .runs = true, .safe0 = false, .dup = true, .known = true };
        }
        // The report: each body once, with the module's summaries. Platform
        // bodies are trusted as their words are (the owner, 2026-12-24).
        const report = m.in.module >= m.platform.len or !m.platform[m.in.module];
        if (report) for (bir.decls, 0..) |d, di| {
            if (!analysed(bir, d)) continue;
            _ = try analyse(m, &sums, @intCast(di), .report);
        };
    }
    published.loans = try published.arena.allocator().dupe(Summary, sums.of);
    _ = gpa;
}

fn analysed(bir: *const Bir, d: Bir.Decl) bool {
    if (d.kind != .value or d.body == .none) return false;
    // A worded declaration's words are its contract, trusted (kernel §6 rule 10).
    if (bir.ownSlotsV2(d).len != 0 or bir.ownSlotsWalk(d).len != 0) return false;
    return true;
}

const Result = struct { cb: u64 = 0, stores: u64 = 0, ans: bool = false, runs: bool = false, safe0: bool = true, dup: bool = false, refused: u32 = 0 };

fn analyse(m: *Mod, sums: *Sums, di: u32, mode: Mode) Allocator.Error!Result {
    const gpa = m.gpa;
    const bir = m.bir;
    const d = bir.decls[di];
    const nl = d.locals_end - d.locals_start;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    var b: Body = .{
        .m = m,
        .gpa = gpa,
        .arena = arena,
        .sums = sums,
        .di = di,
        .d = d,
        .mode = mode,
        .env = try arena.alloc(Val, nl),
        .bound_level = try arena.alloc(u32, nl),
        .exempt_local = try arena.alloc(bool, nl),
        .param_of_local = try arena.alloc(u32, nl),
    };
    defer b.deinit();
    @memset(b.env, &.{});
    @memset(b.bound_level, 0);
    @memset(b.exempt_local, false);
    @memset(b.param_of_local, none);
    try exemptCells(&b);
    try b.levels.append(gpa, .{});
    const params = bir.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Inst.Index);
    for (params, 0..) |p, j| {
        if (m.tags[p.int()] == .pat_var) b.param_of_local[m.datas[p.int()].lhs] = @intCast(j);
        const tok: u32 = if (mode == .callback and j == 0) blk: {
            const t = try newToken(&b, .{ .loan = try writableInst(&b, p.int()), .site = p.int() });
            b.cb_token = t;
            if (b.tokens.items[t].loan) b.levels.items[0].own = t;
            break :blk t;
        } else try newToken(&b, .{ .foreign = true, .param = @intCast(j), .site = p.int() });
        try bindPattern(&b, p.int(), try one(&b, tok), true);
    }
    const body = d.body.unwrap().?.int();
    const v = try ev(&b, body);
    // A function a cell's update runs answers the cell's new contents.
    if (mode == .callback) {
        try checkStale(&b, v, body);
        if (try writableInst(&b, body)) try store(&b, v, .{}, false, b.cb_token, body);
    } else try answer(&b, v, body, true);
    // The answer holds one object at two places: its callers' answer does.
    const dup = for (v) |t| {
        if (b.tokens.items[t].dup) break true;
    } else false;
    var r: Result = .{ .cb = b.out.cb, .stores = b.out.stores, .ans = b.out.ans, .runs = b.levels.items[0].holder, .dup = dup, .refused = b.refused };
    // Past the limit, a body that names no word of a cell and calls no
    // declaration that hands out, keeps or answers a cell's contents holds no
    // loan: the limit refuses nothing there.
    if (b.over and mode != .callback and cellFree(&b)) {
        r = .{ .runs = true, .dup = true, .refused = b.refused };
    } else if (b.over) {
        r = .{ .cb = std.math.maxInt(u64), .stores = std.math.maxInt(u64), .ans = true, .runs = true, .safe0 = false, .dup = true, .refused = 1 };
        if (mode == .report) try refuse(&b, body, "the loan analysis of this declaration passed its limit");
    }
    return r;
}

// ---------------------------------------------------------------------------
// Tokens and values

fn newToken(b: *Body, t: Token) Allocator.Error!u32 {
    var x = t;
    x.level = @intCast(b.levels.items.len -| 1);
    try b.tokens.append(b.gpa, x);
    return @intCast(b.tokens.items.len - 1);
}

fn one(b: *Body, t: u32) Allocator.Error!Val {
    const out = try b.arena.alloc(u32, 1);
    out[0] = t;
    return out;
}

fn join(b: *Body, xs: []const Val) Allocator.Error!Val {
    var n: usize = 0;
    for (xs) |x| n += x.len;
    if (n == 0) return &.{};
    var out: std.ArrayList(u32) = .empty;
    for (xs) |x| for (x) |t| {
        if (std.mem.indexOfScalar(u32, out.items, t) != null) continue;
        if (out.items.len >= cap) {
            b.over = true;
            break;
        }
        try out.append(b.arena, t);
    };
    return out.items;
}

fn join2(b: *Body, x: Val, y: Val) Allocator.Error!Val {
    if (x.len == 0) return y;
    if (y.len == 0) return x;
    return join(b, &.{ x, y });
}

/// The steps of `sub`: a field's symbol, or a position of a tuple, of a
/// constructor's arguments or of a list a pattern names.
const step_tuple: u64 = 1 << 32;
const step_ctor: u64 = 2 << 32;
const step_list: u64 = 3 << 32;
const step_copy: u64 = 4 << 32;

/// The step of a field named `sym`: by its text, since a field access, a
/// record update and a record pattern do not name one field by one symbol.
fn fieldStep(b: *Body, sym: u32) u64 {
    const text = b.m.symbolText(@fromBackingInt(sym));
    return (@as(u64, 1) << 63) | (std.hash.Wyhash.hash(0, text) >> 1);
}

/// The token of the part of `t`'s value at `step`: a loan of the same
/// cell where `t` is one, made once for each token and step, so that two
/// reads of one part are one token and two parts are two.
fn sub(b: *Body, t: u32, step: u64) Allocator.Error!u32 {
    const key: [2]u64 = .{ t, step };
    if (b.subs.get(key)) |x| return x;
    var x = b.tokens.items[t];
    x.parent = t;
    x.dup = false;
    x.copy = false;
    try b.tokens.append(b.gpa, x);
    const id: u32 = @intCast(b.tokens.items.len - 1);
    try b.subs.put(b.gpa, key, id);
    return id;
}

fn subVal(b: *Body, v: Val, step: u64) Allocator.Error!Val {
    if (v.len == 0) return v;
    const out = try b.arena.alloc(u32, v.len);
    for (v, out) |t, *o| o.* = if (b.tokens.items[t].dup) t else try sub(b, t, step);
    return out;
}

/// Whether `x` is `y` or a part of it.
fn within(b: *Body, x: u32, y: u32) bool {
    var u = x;
    var n: u32 = 0;
    while (u != none and n < 64) : (n += 1) {
        if (u == y) return true;
        u = b.tokens.items[u].parent;
    }
    return false;
}

/// Whether the values of `x` and `y` can share an object: one is the other
/// or a part of it.
fn related(b: *Body, x: u32, y: u32) bool {
    if (within(b, x, y) or within(b, y, x)) return true;
    // Two reads of one cell, or of parts of it.
    const rx = root(b, x);
    const ry = root(b, y);
    // Two parts of one value are apart: `within` said all of it.
    if (rx == ry) return false;
    const tx = b.tokens.items[rx];
    const ty = b.tokens.items[ry];
    return tx.loan and ty.loan and tx.path.eql(ty.path);
}

fn root(b: *Body, x: u32) u32 {
    var u = x;
    var n: u32 = 0;
    while (b.tokens.items[u].parent != none and n < 64) : (n += 1) u = b.tokens.items[u].parent;
    return u;
}

/// A value made of `parts` (a tuple, a list, a record, a call's answer):
/// where two parts can share an object, the value holds it twice, and it
/// carries a `dup` token.
fn joinParts(b: *Body, parts: []const Val, inst: u32) Allocator.Error!Val {
    const v = try join(b, parts);
    if (try sharesAcross(b, parts)) return join2(b, v, try one(b, try newToken(b, .{ .dup = true, .site = inst })));
    return v;
}

fn sharesAcross(b: *Body, parts: []const Val) Allocator.Error!bool {
    for (parts, 0..) |pi, i| for (parts[i + 1 ..]) |pj| for (pi) |x| for (pj) |y| {
        if (b.tokens.items[x].dup or b.tokens.items[y].dup) continue;
        if (related(b, x, y)) return true;
    };
    return false;
}

/// The level whose function a cell's update runs, the innermost, or null.
fn ownLevel(b: *Body) ?*Level {
    const lvl = &b.levels.items[b.levels.items.len - 1];
    return if (lvl.own != none) lvl else null;
}

/// Whether some level the body is in is the function a cell's update runs.
fn inUpdate(b: *Body) bool {
    for (b.levels.items) |l| if (l.own != none) return true;
    return false;
}

/// A word of a cell (`get`, `set`, `update`, `modify`) inside the
/// function a cell's update runs: another name of the same cell could be
/// read there after the function wrote the contents in place, or written
/// twice. Refused once the contents are written, and an update or a store
/// anywhere in it.
fn cellInUpdate(b: *Body, inst: u32, w: Word) Allocator.Error!void {
    if (!inUpdate(b)) return;
    if (w == .set or w == .update or w == .modify)
        return refuse(b, inst, "a cell is written inside the function another cell's update runs, where both can be one cell");
    if (ownLevel(b)) |lvl| if (lvl.own_written)
        return refuse(b, inst, "a cell is read after the function its update runs wrote the contents in place, where both can be one cell");
}

/// At `inst`, a write in place the walk accepted (`Sums.writes`), of the
/// values `written`; `trusted`: by core's own code, which neither throws
/// nor runs other code after it writes. A loan of a cell another holder can
/// write is written in place only as the contents the function a cell's
/// update runs was handed; after that write the function may run nothing
/// that can throw or run another holder before it answers (`afterOwn`), and
/// every other loan of a cell is read as stale: its cell can be this one.
fn writtenInPlace(b: *Body, inst: u32, written: []const Val, trusted: bool, slots: bool) Allocator.Error!void {
    if (inst >= b.sums.writes.len or !b.sums.writes[inst]) return;
    const lvl = ownLevel(b);
    for (written) |v| for (v) |t| {
        const x = b.tokens.items[t];
        if (!x.loan or x.exempt) continue;
        // `slots`: the write is of the record's own slots, which a copy's are.
        if (slots and x.copy) continue;
        if (lvl) |l| if (within(b, t, l.own)) {
            if (!trusted) return refuse(b, inst, "the contents a cell's update was handed are written in place by code that can throw or run other code before the update ends");
            if (!l.own_written) {
                l.own_written = true;
                for (b.tokens.items, 0..) |*y, k| if (y.loan and !y.exempt and y.stale == none and !within(b, @intCast(k), l.own)) {
                    y.stale = inst;
                };
            }
            continue;
        };
        return refuse(b, inst, "a value read out of a cell that another holder can write is written in place, outside the function the cell's update runs");
    };
}

/// A call at `inst` in the function a cell's update runs, after that
/// function wrote the contents in place: one that can throw (code not
/// core's, `Debug`) or run another holder would stop the update or show the
/// contents half written.
fn afterOwn(b: *Body, inst: u32, trusted: bool) Allocator.Error!void {
    const lvl = ownLevel(b) orelse return;
    if (!lvl.own_written) return;
    if (!trusted or switchAt(b, inst)) return refuse(b, inst, "after the contents a cell's update was handed are written in place, a call that can throw or run other code runs before the update ends");
}

/// Whether a value of type `t` can hold a loan: a list, a dictionary, a
/// record, a type variable, or a function (which can capture one). A cell's
/// handle and a foreign value alone hold none: no write in place edits them
/// (`writable`), and they capture nothing.
fn carrier(b: *Body, t: @TypeOf(b.m.typeOfInst(0))) Allocator.Error!bool {
    const m = b.m;
    if (t == .none) return true;
    if (m.fnType(t) != null) return true;
    const place = try m.placeOf(t);
    const lay = try m.loc.layoutOf(place);
    for (m.loc.layoutEntries(lay)) |e| switch (e.kind) {
        .list, .field, .@"var", .closure => return true,
        .@"opaque", .cell => {},
    };
    return false;
}

fn carrierInst(b: *Body, inst: u32) Allocator.Error!bool {
    return carrier(b, b.m.typeOfInst(inst));
}

/// Whether a value of type `t` has a part that a write in place edits: a
/// list, a record's field, or a type variable's (any object). A function's,
/// a foreign value's and a cell's handle are no such part: what a closure
/// captured no cell's writer reaches, and a handle's own contents are
/// another cell's. A loan is only of such a value, and only such a value
/// stored in a cell can change under its holder.
fn writable(b: *Body, t: @TypeOf(b.m.typeOfInst(0))) Allocator.Error!bool {
    const m = b.m;
    if (t == .none) return true;
    if (m.fnType(t) != null) return false;
    const place = try m.placeOf(t);
    const lay = try m.loc.layoutOf(place);
    for (m.loc.layoutEntries(lay)) |e| switch (e.kind) {
        .list, .field, .@"var" => return true,
        .closure, .@"opaque", .cell => {},
    };
    return false;
}

fn writableInst(b: *Body, inst: u32) Allocator.Error!bool {
    return writable(b, b.m.typeOfInst(inst));
}

fn liveLoan(b: *Body, t: u32) bool {
    const x = b.tokens.items[t];
    return x.loan and !x.exempt;
}

// ---------------------------------------------------------------------------
// Refusals

fn refuse(b: *Body, inst: u32, detail: []const u8) Allocator.Error!void {
    b.refused += 1;
    if (b.mode != .report) return;
    const m = b.m;
    const key: [2]u64 = .{ inst, std.hash.Wyhash.hash(0, detail) };
    const got = try b.seen.getOrPut(b.gpa, key);
    if (got.found_existing) return;
    try m.lines.append(m.gpa, .{
        .inst = inst,
        .token = m.tokens[inst],
        .kind = .callsite,
        .op = "value",
        .base = try baseText(b, inst),
        .refused = true,
        .cause = .loan,
        .detail = try m.arena.dupe(u8, detail),
    });
}

fn baseText(b: *Body, inst: u32) Allocator.Error![]const u8 {
    const m = b.m;
    const data = m.datas[inst];
    return switch (m.tags[inst]) {
        .local => m.localName(b.d, data.lhs),
        .lambda => "<lambda>",
        .call => "<call>",
        .field_access => std.fmt.allocPrint(m.arena, "{s}.{s}", .{ try baseText(b, data.lhs), m.symbolText(@fromBackingInt(data.rhs)) }),
        else => "<value>",
    };
}

fn posText(b: *Body, inst: u32) Allocator.Error![]const u8 {
    const m = b.m;
    if (inst == none) return "?";
    const pos = m.names.position(m.names.ctx, m.in.module, m.tokens[inst]);
    return std.fmt.allocPrint(b.arena, "{d}:{d}", .{ pos.line, pos.col });
}

/// A read of `v` at `inst`: refused where it holds a loan made stale by a
/// holder point since.
fn checkStale(b: *Body, v: Val, inst: u32) Allocator.Error!void {
    for (v) |t| {
        const x = b.tokens.items[t];
        if (!x.loan or x.exempt or x.stale == none) continue;
        const text = try std.fmt.allocPrint(b.arena, "a value read out of a cell at {s} is read again after the call at {s}, which can run code that writes the cell's contents in place", .{ try posText(b, x.site), try posText(b, x.stale) });
        try refuse(b, inst, text);
        // One refusal for each stale loan: the module is refused, and the
        // reads of it further on would only repeat this one.
        b.tokens.items[t].stale = none;
        return;
    }
}

/// `v` is the answer of the body (or of a closure, `decl` false).
fn answer(b: *Body, v: Val, inst: u32, decl: bool) Allocator.Error!void {
    try checkStale(b, v, inst);
    const lvl = b.levels.items.len - 1;
    for (v) |t| {
        const x = b.tokens.items[t];
        if (!x.loan or x.exempt) continue;
        if (b.mode == .callback and t == b.cb_token and lvl == 0) continue;
        if (decl and lvl == 0) {
            // The callers read the answer as a loan (`Summary.ans`).
            b.out.ans = true;
            continue;
        }
        // A closure: a loan it captured is held by the closure itself; one it
        // made in its run is answered to code that does not know it is one.
        if (x.level < lvl) continue;
        try refuse(b, inst, "a function answers a value read out of a cell, to code that does not know it is one");
        return;
    }
}

/// A holder point at `inst`: every loan alive goes stale.
fn holderPoint(b: *Body, inst: u32) void {
    b.levels.items[b.levels.items.len - 1].holder = true;
    for (b.tokens.items) |*x| if (x.loan and !x.exempt and x.stale == none) {
        x.stale = inst;
    };
}

/// What a holder point is handed: a loan is refused; an identity escapes.
fn handToHolder(b: *Body, v: Val, inst: u32) Allocator.Error!void {
    try checkStale(b, v, inst);
    for (v) |t| {
        const x = &b.tokens.items[t];
        if (x.loan and !x.exempt) {
            try refuse(b, inst, "a value read out of a cell is handed to a call that can run code that writes the cell's contents in place");
            return;
        }
    }
    for (v) |t| b.tokens.items[t].escaped = true;
}

/// `v` is stored in a cell at `path` (`exempt`: one of rule 4), at `inst`;
/// `own`: the token of that cell's own contents, which may be stored back.
fn store(b: *Body, v: Val, path: Path, exempt: bool, own: u32, inst: u32) Allocator.Error!void {
    try checkStale(b, v, inst);
    for (v) |t| {
        const x = b.tokens.items[t];
        // One object at two places of the contents: a write in place of
        // one would show at the other.
        if (x.dup) {
            if (exempt) continue;
            try refuse(b, inst, "a value that holds one object at two places is stored in a cell that another holder can write in place");
            return;
        }
        // The contents, or a part of them, stored back.
        if (own != none and within(b, t, own)) continue;
        if (x.loan) {
            if (exempt and x.exempt) continue;
            if (!exempt and !x.exempt and x.stale == none and path.eql(x.path)) continue;
            if (exempt and !x.exempt) {
                try refuse(b, inst, "a value read out of a cell that another holder can write is stored in another cell");
                return;
            }
            if (!exempt) {
                try refuse(b, inst, "a value read out of a cell is stored in another cell that another holder can write");
                return;
            }
            continue;
        }
        if (exempt) continue;
        if (x.foreign) {
            if (x.param != none and x.level == 0 and x.param < 64) {
                b.out.stores |= @as(u64, 1) << @intCast(x.param);
                continue;
            }
            try refuse(b, inst, "a value the function was handed is stored in a cell that another holder can write in place");
            return;
        }
        if (x.escaped) {
            try refuse(b, inst, "a value handed to code that can keep it is stored in a cell that another holder can write in place");
            return;
        }
    }
    // What is stored, and every part of it made so far, is a loan now: of a
    // cell with no other holder, it may still not go to one with another.
    if (exempt) {
        for (b.tokens.items, 0..) |*x, k| {
            if (x.loan or x.dup) continue;
            const of = for (v) |t| {
                if (within(b, @intCast(k), t)) break true;
            } else false;
            if (!of) continue;
            x.loan = true;
            x.exempt = true;
            x.path = path;
            x.site = inst;
        }
        return;
    }
    // What is stored, and every part of it made so far, is a loan now.
    for (b.tokens.items, 0..) |*x, k| {
        if (x.loan or x.dup) continue;
        const of = for (v) |t| {
            if (within(b, @intCast(k), t)) break true;
        } else false;
        if (!of) continue;
        x.loan = true;
        x.exempt = false;
        x.path = path;
        x.site = inst;
    }
}

// ---------------------------------------------------------------------------
// Cells with no other holder (rule 4)

fn cellFree(b: *Body) bool {
    const m = b.m;
    const lo = b.d.inst_start.int();
    const hi = b.d.inst_end.int();
    var i = lo;
    while (i < hi) : (i += 1) switch (m.tags[i]) {
        .top, .ext_value => {
            switch (word(b, i)) {
                .none, .log, .debug => {},
                else => return false,
            }
            if (m.calleeOf(i)) |t| if (!m.in.isCore(t[0])) {
                const s = summaryOf(b, t);
                if (s.cb != 0 or s.stores != 0 or s.ans or s.dup) return false;
            };
        },
        .method_call, .type_dispatch => {
            const s = methodSummary(b, i);
            if (s.cb != 0 or s.stores != 0 or s.ans or s.dup or !s.known) return false;
        },
        else => {},
    };
    return true;
}

fn exemptCells(b: *Body) Allocator.Error!void {
    const m = b.m;
    const d = b.d;
    const lo = d.inst_start.int();
    const hi = d.inst_end.int();
    const nl = d.locals_end - d.locals_start;
    // The locals a `Ref.make` call is bound to, at their binding.
    var make_of = try b.arena.alloc(u32, nl);
    @memset(make_of, none);
    var ok_pos = try b.arena.alloc(bool, hi - lo);
    @memset(ok_pos, false);
    for (lo..hi) |i| {
        switch (m.tags[i]) {
            .let_def => {
                const def = m.bir.extraData(@fromBackingInt(m.datas[i].lhs), Bir.LetDef);
                if (def.params_start != def.params_end) continue;
                const rhs = m.datas[i].rhs;
                if (word(b, callCallee(b, rhs)) == .make and def.local < nl) make_of[def.local] = rhs;
            },
            .let_pattern => {
                const p = m.datas[i].lhs;
                const rhs = m.datas[i].rhs;
                if (m.tags[p] == .pat_var and word(b, callCallee(b, rhs)) == .make) {
                    const l = m.datas[p].lhs;
                    if (l < nl) make_of[l] = rhs;
                }
            },
            .call => switch (word(b, m.datas[i].lhs)) {
                .get, .set, .update, .modify => {
                    const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[i].rhs)), Inst.Index);
                    if (args.len > 0 and args[0].int() >= lo and args[0].int() < hi) ok_pos[args[0].int() - lo] = true;
                },
                else => {},
            },
            else => {},
        }
    }
    // The closure level of each instruction, from the body down.
    var level = try b.arena.alloc(u32, hi - lo);
    @memset(level, none);
    var stack: std.ArrayList([2]u32) = .empty;
    defer stack.deinit(b.gpa);
    var kids: std.ArrayList(Inst.Index) = .empty;
    defer kids.deinit(b.gpa);
    if (d.body.unwrap()) |body| try stack.append(b.gpa, .{ body.int(), 0 });
    for (m.bir.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Inst.Index)) |p| try stack.append(b.gpa, .{ p.int(), 0 });
    while (stack.pop()) |e| {
        const i = e[0];
        if (i < lo or i >= hi or level[i - lo] != none) continue;
        level[i - lo] = e[1];
        kids.clearRetainingCapacity();
        try m.bir.operands(b.gpa, @fromBackingInt(i), &kids);
        const deeper = m.tags[i] == .lambda or (m.tags[i] == .let_def and blk: {
            const def = m.bir.extraData(@fromBackingInt(m.datas[i].lhs), Bir.LetDef);
            break :blk def.params_start != def.params_end;
        });
        // A `let_def`'s value is at its own level when it has no parameters.
        for (kids.items) |k| try stack.append(b.gpa, .{ k.int(), if (deeper) e[1] + 1 else e[1] });
    }
    const bind_level = try b.arena.alloc(u32, nl);
    @memset(bind_level, none);
    for (make_of, 0..) |mk, l| if (mk != none and mk >= lo and mk < hi) {
        bind_level[l] = level[mk - lo];
    };
    for (0..nl) |l| b.exempt_local[l] = make_of[l] != none and bind_level[l] != none;
    for (lo..hi) |i| {
        if (m.tags[i] != .local) continue;
        const l = m.datas[i].lhs;
        if (l >= nl or !b.exempt_local[l]) continue;
        if (!ok_pos[i - lo] or level[i - lo] != bind_level[l]) b.exempt_local[l] = false;
    }
    b.exempt_make = try b.arena.alloc(bool, hi - lo);
    @memset(b.exempt_make, false);
    for (make_of, 0..) |mk, l| if (mk != none and b.exempt_local[l] and mk >= lo and mk < hi) {
        b.exempt_make[mk - lo] = true;
    };
}

// ---------------------------------------------------------------------------
// Callees

const Word = enum { none, get, set, make, update, modify, log, debug };

fn callCallee(b: *Body, inst: u32) u32 {
    if (inst >= b.m.tags.len or b.m.tags[inst] != .call) return none;
    return b.m.datas[inst].lhs;
}

fn word(b: *Body, callee: u32) Word {
    const m = b.m;
    if (callee == none or callee >= m.tags.len) return .none;
    if (m.tags[callee] != .top and m.tags[callee] != .ext_value) return .none;
    const t = m.calleeOf(callee) orelse return .none;
    return wordOf(b, t);
}

/// The word of a cell that declaration `t` is, if any.
fn wordOf(b: *Body, t: [2]u32) Word {
    const m = b.m;
    if (!m.in.isCore(t[0]) or t[0] >= m.names.module_names.len) return .none;
    const mod = m.names.module_names[t[0]];
    const name = m.names.declName(t[0], t[1]);
    if (std.mem.eql(u8, mod, "Ref")) {
        if (std.mem.eql(u8, name, "get")) return .get;
        if (std.mem.eql(u8, name, "set")) return .set;
        if (std.mem.eql(u8, name, "make")) return .make;
        if (std.mem.eql(u8, name, "update")) return .update;
        if (std.mem.eql(u8, name, "modify")) return .modify;
    }
    if (std.mem.eql(u8, mod, "Debug")) return if (std.mem.eql(u8, name, "log")) .log else .debug;
    return .none;
}

/// The summary of declaration `t`: of this module's, the one the rounds
/// found; of an imported one, what its module published; of core, none.
fn summaryOf(b: *Body, t: [2]u32) Summary {
    const m = b.m;
    if (t[0] == m.in.module) return if (t[1] < b.sums.of.len) b.sums.of[t[1]] else worst;
    if (m.in.isCore(t[0])) return .{ .safe0 = true, .known = true };
    // A platform's declaration that its module did not analyse (one read
    // from the checked core, a worded one) is trusted as its words are.
    const platform = t[0] < m.platform.len and m.platform[t[0]];
    const trusted: Summary = .{ .safe0 = true, .known = true };
    const p = m.publishedOf(t[0]) orelse return if (platform) trusted else worst;
    if (t[1] >= p.loans.len) return if (platform) trusted else worst;
    const s = p.loans[t[1]];
    if (!s.known) return if (platform) trusted else worst;
    return s;
}

const worst: Summary = .{ .cb = std.math.maxInt(u64), .stores = std.math.maxInt(u64), .ans = true, .runs = true, .safe0 = false, .dup = true, .known = true };
/// A method no dispatch names: it may hand each function a cell's contents,
/// store each argument, and answer a loan.
const worst_cb = worst;

/// The summary of the method a `method_call` at `inst` calls: a derived or
/// primitive method (`==`, `compare`, a field's function) does nothing of
/// the rule; one the dispatch names is that declaration's; evidence or one
/// not yet known is the worst.
fn methodSummary(b: *Body, inst: u32) Summary {
    const m = b.m;
    const dt = m.in.dispatch orelse return worst_cb;
    const site = dt.siteOf(@fromBackingInt(inst)) orelse return worst_cb;
    const ti = site.callee.unwrap() orelse return worst_cb;
    switch (dt.term(ti)) {
        .derived, .ext_derived, .primitive, .field, .identity, .text => return .{ .safe0 = true, .known = true },
        .top, .ext => {
            const t = m.methodTarget(inst) orelse return worst_cb;
            if (m.in.isCore(t[0])) return .{ .safe0 = true, .known = true };
            return summaryOf(b, t);
        },
        // Evidence a caller handed (`where`), the number default and a
        // derived codec: each method the evidence can bind was judged where
        // the evidence was bound (`judgeEvidence`), as the walk judges it
        // (`Frame.evidence`). What it can still do is run code, which
        // `switchAt` asks.
        .param, .undetermined, .codec => return .{ .known = true },
    }
}

/// The evidence a site at `inst` binds (`where`): each method of a
/// module outside core in its tree must neither hand a function a cell's
/// contents, nor store a parameter in a cell, nor answer a loan, since the
/// generic code it is handed to does not know it (`methodSummary`).
fn judgeEvidence(b: *Body, inst: u32) Allocator.Error!void {
    const m = b.m;
    const dt = m.in.dispatch orelse return;
    if (dt.sites.len == 0) return;
    const site = dt.siteOf(@fromBackingInt(inst)) orelse return;
    if (site.callee.unwrap()) |ti| for (dt.argsOfTerm(ti)) |a| try judgeTerm(b, inst, a, 0);
    for (dt.argsAt(site.evidence)) |a| try judgeTerm(b, inst, a, 0);
}

fn judgeTerm(b: *Body, inst: u32, ti: Dispatch.TermIndex, depth: u32) Allocator.Error!void {
    const m = b.m;
    const dt = m.in.dispatch.?;
    if (b.judged.len == 0) {
        b.judged = try b.arena.alloc(bool, dt.terms.len);
        @memset(b.judged, false);
    }
    if (ti.int() >= b.judged.len or b.judged[ti.int()]) return;
    b.judged[ti.int()] = true;
    if (depth > 64) return refuse(b, inst, "the evidence this call binds is too deep to judge");
    const t: ?[2]u32 = switch (dt.term(ti)) {
        .top => |u| .{ m.in.module, u.decl.int() },
        .ext => |u| if (m.in.provenance.len > u.module.int()) (if (m.provenanceOf(u.module.int()).valueDecl(@backingInt(u.value))) |d| .{ u.module.int(), d.int() } else null) else null,
        else => null,
    };
    if (t) |x| if (!m.in.isCore(x[0])) {
        const s = summaryOf(b, x);
        if (s.cb != 0 or s.stores != 0 or s.ans) return refuse(b, inst, "a method that hands out or keeps the contents of a cell is bound as evidence, where the code that calls it does not know it");
    };
    for (dt.argsOfTerm(ti)) |a| try judgeTerm(b, inst, a, depth + 1);
}

/// Whether the method a site at `inst` calls is code the compiler derives
/// or a primitive: it throws nothing and runs only the evidence it is
/// handed, each judged as its own call.
fn methodTrusted(b: *Body, inst: u32) bool {
    const m = b.m;
    const dt = m.in.dispatch orelse return false;
    const site = dt.siteOf(@fromBackingInt(inst)) orelse return false;
    const ti = site.callee.unwrap() orelse return false;
    return switch (dt.term(ti)) {
        .derived, .ext_derived, .primitive, .field, .identity, .text, .undetermined, .codec => true,
        .top, .ext, .param => false,
    };
}

fn switchAt(b: *Body, inst: u32) bool {
    const dt = b.m.in.dispatch orelse return true;
    const s = dt.effectAt(@fromBackingInt(inst));
    return s.impure or s.own != .no;
}

fn pathOf(b: *Body, inst: u32) Path {
    const m = b.m;
    var p: Path = .{};
    var fields: [4]u32 = undefined;
    var n: u8 = 0;
    var i = inst;
    while (true) {
        switch (m.tags[i]) {
            .local => {
                p.local = m.datas[i].lhs;
                break;
            },
            .field_access => {
                if (n == 4) return .{};
                fields[n] = m.datas[i].rhs;
                n += 1;
                i = m.datas[i].lhs;
            },
            else => return .{},
        }
    }
    p.n = n;
    for (0..n) |k| p.fields[k] = fields[n - 1 - k];
    return p;
}

fn exemptPath(b: *Body, p: Path) bool {
    return p.local != none and p.n == 0 and p.local < b.exempt_local.len and b.exempt_local[p.local];
}

// ---------------------------------------------------------------------------
// The walk

fn tick(b: *Body) bool {
    b.steps += 1;
    if (b.steps > 2_000_000) b.over = true;
    return b.over;
}

fn ev(b: *Body, inst: u32) Allocator.Error!Val {
    if (tick(b)) return &.{};
    const m = b.m;
    const data = m.datas[inst];
    switch (m.tags[inst]) {
        .call, .method_call, .type_dispatch, .top, .ext_value => try judgeEvidence(b, inst),
        else => {},
    }
    switch (m.tags[inst]) {
        .local => {
            const l = data.lhs;
            if (l >= b.env.len) return &.{};
            const v = b.env[l];
            // A closure captures what it reads of an outer level.
            const bl = b.bound_level[l];
            var k = b.levels.items.len;
            while (k > bl + 1) {
                k -= 1;
                for (v) |t| if (std.mem.indexOfScalar(u32, b.levels.items[k].caps.items, t) == null) try b.levels.items[k].caps.append(b.gpa, t);
            }
            try checkStale(b, v, inst);
            return v;
        },
        .top, .ext_value => {
            // A declaration used as a value: one that hands its function
            // parameters a cell's contents, stores a parameter or answers a
            // loan is called by code that does not know it.
            switch (word(b, inst)) {
                .none, .log, .debug => {},
                .get, .update, .modify => try refuse(b, inst, "a word of a cell that hands out its contents is used as a value"),
                .make, .set => try refuse(b, inst, "a word of a cell that stores a value is used as a value"),
            }
            if (m.calleeOf(inst)) |t| {
                if (!m.in.isCore(t[0])) {
                    const s = summaryOf(b, t);
                    if (s.cb != 0 or s.stores != 0 or s.ans) try refuse(b, inst, "a function that hands out or keeps the contents of a cell is used as a value");
                }
            }
            // A constant of a module is shared by every reader of it: the
            // body did not make it.
            if (m.fnType(m.typeOfInst(inst)) == null and try writableInst(b, inst))
                return one(b, try newToken(b, .{ .foreign = true, .site = inst }));
            return &.{};
        },
        .int, .float, .char, .string, .chunk, .unit, .@"error" => return &.{},
        .interp => {
            for (m.bir.extraSlice(Bir.inlineRange(data), Inst.Index)) |p| _ = try ev(b, p.int());
            return &.{};
        },
        .tuple, .list => {
            var parts: std.ArrayList(Val) = .empty;
            for (m.bir.extraSlice(Bir.inlineRange(data), Inst.Index)) |p| try parts.append(b.arena, try ev(b, p.int()));
            if (m.tags[inst] == .tuple and parts.items.len == 2 and std.mem.indexOfScalar(u32, b.pair_tails.items, inst) != null)
                return join(b, parts.items);
            return joinParts(b, parts.items, inst);
        },
        .record => {
            var parts: std.ArrayList(Val) = .empty;
            for (m.bir.extraSlice(Bir.inlineRange(data), Bir.Field)) |fld| try parts.append(b.arena, try ev(b, fld.value.int()));
            return joinParts(b, parts.items, inst);
        },
        .record_update => {
            const base = try ev(b, data.lhs);
            const fields = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Bir.Field);
            var parts: std.ArrayList(Val) = .empty;
            for (fields) |fld| try parts.append(b.arena, try ev(b, fld.value.int()));
            // The write of the base's slots, where the walk writes it in place.
            try writtenInPlace(b, inst, &.{base}, true, true);
            var dup = try sharesAcross(b, parts.items);
            // A new field's value that is a part of the base is a second
            // place of it, unless it is the part at a field the update
            // replaces.
            if (!dup) for (parts.items) |pv| for (pv) |y| for (base) |x| {
                if (b.tokens.items[x].dup or b.tokens.items[y].dup) continue;
                if (!related(b, x, y)) continue;
                const replaced = for (fields) |fld| {
                    const k = b.subs.get(.{ x, fieldStep(b, @backingInt(fld.name)) }) orelse continue;
                    if (within(b, y, k)) break true;
                } else false;
                if (!replaced) dup = true;
            };
            const v = try join2(b, base, try join(b, parts.items));
            if (dup) return join2(b, v, try one(b, try newToken(b, .{ .dup = true, .site = inst })));
            return v;
        },
        .field_access => {
            const v = try ev(b, data.lhs);
            return if (try carrierInst(b, inst)) try subVal(b, v, fieldStep(b, data.rhs)) else &.{};
        },
        .tuple_index => {
            const v = try ev(b, data.lhs);
            return if (try carrierInst(b, inst)) try subVal(b, v, step_tuple + data.rhs) else &.{};
        },
        .call => return call(b, inst),
        .method_call => {
            // The receiver is the method's first argument. A method the
            // dispatch does not name can be any `pub` value of a module: each
            // function it is handed may be handed a cell's contents.
            const mc = m.bir.extraData(@fromBackingInt(data.rhs), Bir.MethodCall);
            const rest = m.bir.extraSlice(.{ .start = mc.args_start, .end = mc.args_end }, Inst.Index);
            const all = try b.arena.alloc(Inst.Index, rest.len + 1);
            all[0] = @fromBackingInt(data.lhs);
            @memcpy(all[1..], rest);
            // `r.set l`, `r.update f`: the cell's own words, dot-called.
            if (m.methodTarget(inst)) |t| if (try cellCall(b, inst, wordOf(b, t), all)) |v| return v;
            return callWith(b, inst, &.{}, all, methodSummary(b, inst), m.methodTarget(inst), methodTrusted(b, inst));
        },
        .type_dispatch => {
            const td = m.bir.extraData(@fromBackingInt(data.rhs), Bir.TypeDispatch);
            return callWith(b, inst, &.{}, m.bir.extraSlice(.{ .start = td.args_start, .end = td.args_end }, Inst.Index), methodSummary(b, inst), m.methodTarget(inst), methodTrusted(b, inst));
        },
        .lambda => return closure(b, inst, false, .{}, false),
        .let => {
            for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.lhs)), Inst.Index)) |it| try letItem(b, it.int());
            return ev(b, data.rhs);
        },
        .let_def, .let_pattern, .let_stmt => {
            try letItem(b, inst);
            return &.{};
        },
        .case => {
            const s = try ev(b, data.lhs);
            const branches = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            return arms(b, s, branches);
        },
        .branch => {
            try bindPattern(b, data.lhs, &.{}, false);
            return ev(b, data.rhs);
        },
        .@"try" => {
            const v = try ev(b, data.lhs);
            // The failure answers what the scrutinee holds.
            if (data.rhs == @backingInt(Inst.OptionalIndex.none)) try answer(b, v, inst, true) else try answer(b, v, inst, false);
            return v;
        },
        .markup => {
            var vals: std.ArrayList(Inst.Index) = .empty;
            defer vals.deinit(b.gpa);
            try m.bir.markupValues(b.gpa, @fromBackingInt(data.lhs), &vals);
            var parts: std.ArrayList(Val) = .empty;
            for (vals.items) |x| try parts.append(b.arena, try ev(b, x.int()));
            return join(b, parts.items);
        },
        // Constructors and the rest name no value of the body.
        else => return &.{},
    }
}

/// The arms of a `case` each start from the tokens as they are before it;
/// after it each token is the worst of the arms.
fn arms(b: *Body, s: Val, branches: []const Inst.Index) Allocator.Error!Val {
    const m = b.m;
    const n0 = b.tokens.items.len;
    const before = try b.arena.dupe(Token, b.tokens.items);
    const after = try b.arena.dupe(Token, b.tokens.items);
    var outs: std.ArrayList(Val) = .empty;
    for (branches, 0..) |br, k| {
        // Each arm starts from the tokens before the case; a token made in
        // an arm is the arm's.
        @memcpy(b.tokens.items[0..n0], before);
        const bd = m.datas[br.int()];
        try bindPattern(b, bd.lhs, s, false);
        try outs.append(b.arena, try ev(b, bd.rhs));
        for (after, b.tokens.items[0..n0]) |*a, x| {
            if (k == 0) {
                a.* = x;
                continue;
            }
            // The worst of the arms: a loan of a cell with another holder
            // in either, stale in either.
            const a_free = !a.loan or a.exempt;
            const x_free = !x.loan or x.exempt;
            const path_same = a.path.eql(x.path);
            a.loan = a.loan or x.loan;
            a.exempt = a_free and x_free;
            a.escaped = a.escaped or x.escaped;
            if (a.stale == none) a.stale = x.stale;
            if (!path_same) a.path = .{};
        }
    }
    if (branches.len != 0) @memcpy(b.tokens.items[0..n0], after);
    return join(b, outs.items);
}

fn letItem(b: *Body, inst: u32) Allocator.Error!void {
    const m = b.m;
    const data = m.datas[inst];
    switch (m.tags[inst]) {
        .let_def => {
            const def = m.bir.extraData(@fromBackingInt(data.lhs), Bir.LetDef);
            if (def.params_start != def.params_end) {
                // A local function: a closure, bound before its body is
                // read so that it can call itself.
                try bind(b, def.local, &.{}, false);
                const v = try closure(b, inst, false, .{}, false);
                try bind(b, def.local, v, false);
                return;
            }
            const v = try ev(b, data.rhs);
            try bind(b, def.local, v, try carrierLocal(b, def.local));
        },
        .let_pattern => {
            const v = try ev(b, data.rhs);
            try bindPattern(b, data.lhs, v, true);
        },
        .let_stmt => _ = try ev(b, data.rhs),
        else => _ = try ev(b, inst),
    }
}

fn carrierLocal(b: *Body, l: u32) Allocator.Error!bool {
    return carrier(b, b.m.typeOfLocal(b.d, l));
}

/// Bind local `l` to `v`; `id`: a value with no token gets one of its own,
/// the identity a later store makes a loan.
fn bind(b: *Body, l: u32, v: Val, id: bool) Allocator.Error!void {
    if (l >= b.env.len) return;
    b.bound_level[l] = @intCast(b.levels.items.len - 1);
    if (!try carrierLocal(b, l)) {
        b.env[l] = &.{};
        return;
    }
    if (v.len == 0 and id) {
        b.env[l] = try one(b, try newToken(b, .{ .site = b.m.bir.locals[b.d.locals_start + l].inst.int() }));
        return;
    }
    b.env[l] = v;
}

fn bindPattern(b: *Body, pat: u32, v: Val, id: bool) Allocator.Error!void {
    const m = b.m;
    const data = m.datas[pat];
    switch (m.tags[pat]) {
        .pat_var => try bind(b, data.lhs, v, id),
        .pat_as => {
            try bind(b, data.rhs, v, id);
            try bindPattern(b, data.lhs, v, id);
        },
        .pat_spread => try bindPattern(b, data.lhs, v, id),
        // Each position its own part (`sub`): two parts are two values, and
        // a pattern that rebuilds the value from them does not hold one twice.
        .pat_ctor => for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Inst.Index), 0..) |p, k| try bindPattern(b, p.int(), try subVal(b, v, step_ctor + k), id),
        .pat_tuple => for (m.bir.extraSlice(Bir.inlineRange(data), Inst.Index), 0..) |p, k| try bindPattern(b, p.int(), try subVal(b, v, step_tuple + k), id),
        // A list's elements; a spread (`…rest`) is a view of the list itself.
        .pat_list => for (m.bir.extraSlice(Bir.inlineRange(data), Inst.Index), 0..) |p, k| try bindPattern(b, p.int(), if (m.tags[p.int()] == .pat_spread) v else try subVal(b, v, step_list + k), id),
        // Each field its part, as `e.name` reads it: the local's name is
        // the field's.
        .pat_record => for (m.bir.extraSlice(Bir.inlineRange(data), u32)) |l| try bind(b, l, try subVal(b, v, fieldStep(b, @backingInt(m.bir.locals[b.d.locals_start + l].name))), id),
        else => {},
    }
}

/// The pairs the body at `inst` answers: through `let`s and the arms of
/// a `case`.
fn pairTails(b: *Body, inst: u32, depth: u32) Allocator.Error!void {
    if (depth > 64) return;
    const m = b.m;
    const data = m.datas[inst];
    switch (m.tags[inst]) {
        .tuple => try b.pair_tails.append(b.gpa, inst),
        .let, .branch => try pairTails(b, data.rhs, depth + 1),
        .case => for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Inst.Index)) |br| try pairTails(b, br.int(), depth + 1),
        else => {},
    }
}

/// A closure made at `inst` (a `lambda`, or a `let_def` with parameters). Its
/// body is read where it is made, with its parameters the code that runs it
/// hands: a loan for the function a cell's update runs (`cb`, of the cell at
/// `path`), else values the body did not make. The tokens are as they were
/// before it after: the body may not run here. Answers what it captured.
fn closure(b: *Body, inst: u32, cb: bool, path: Path, exempt: bool) Allocator.Error!Val {
    return (try closureRun(b, inst, cb, path, exempt)).v;
}

const Closure = struct { v: Val, holder: bool };

fn closureRun(b: *Body, inst: u32, cb: bool, path: Path, exempt: bool) Allocator.Error!Closure {
    const m = b.m;
    const data = m.datas[inst];
    const pair = cb and b.pair_next;
    b.pair_next = false;
    const tails0 = b.pair_tails.items.len;
    defer b.pair_tails.shrinkRetainingCapacity(tails0);
    var params: []const Inst.Index = &.{};
    var body: u32 = undefined;
    if (m.tags[inst] == .lambda) {
        params = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.lhs)), Inst.Index);
        body = data.rhs;
    } else {
        const def = m.bir.extraData(@fromBackingInt(data.lhs), Bir.LetDef);
        params = m.bir.extraSlice(.{ .start = def.params_start, .end = def.params_end }, Inst.Index);
        body = data.rhs;
    }
    if (pair) try pairTails(b, body, 0);
    const n0 = b.tokens.items.len;
    const stale_before = try b.arena.alloc(u32, n0);
    for (stale_before, b.tokens.items) |*x, t| x.* = t.stale;
    try b.levels.append(b.gpa, .{ .first_token = @intCast(n0) });
    var own: u32 = none;
    for (params, 0..) |p, j| {
        const tok = if (cb and j == 0) blk: {
            own = try newToken(b, .{ .loan = try writableInst(b, body), .exempt = exempt, .path = path, .site = p.int() });
            if (b.tokens.items[own].loan and !exempt) b.levels.items[b.levels.items.len - 1].own = own;
            break :blk own;
        } else try newToken(b, .{ .foreign = true, .site = p.int() });
        try bindPattern(b, p.int(), try one(b, tok), true);
    }
    const v = try ev(b, body);
    if (cb) {
        // What it answers is the cell's new contents.
        try checkStale(b, v, body);
        if (try writableInst(b, body)) try store(b, v, path, exempt, own, body);
    } else try answer(b, v, body, false);
    var lvl = b.levels.pop().?;
    defer lvl.caps.deinit(b.gpa);
    // The body may not run here: no holder point of it made a loan of the
    // frame stale. What it stored stays stored, and what it handed away
    // stays handed (the closure can run at any later time).
    for (stale_before, b.tokens.items[0..n0]) |x, *t| t.stale = x;
    return .{ .v = try b.arena.dupe(u32, lvl.caps.items), .holder = lvl.holder };
}

/// A function handed the contents of a cell at `path` (a cell's update, or a
/// callee's parameter that its summary says is handed them), at `arg`.
/// Answers its value and whether it can run a holder point.
fn callbackArg(b: *Body, arg: u32, path: Path, exempt: bool) Allocator.Error!struct { v: Val, runs: bool } {
    const m = b.m;
    switch (m.tags[arg]) {
        .lambda => {
            const c = try closureRun(b, arg, true, path, exempt);
            return .{ .v = c.v, .runs = c.holder };
        },
        .top, .ext_value => {
            if (word(b, arg) == .log) return .{ .v = &.{}, .runs = false };
            if (m.calleeOf(arg)) |t| {
                const s = summaryOf(b, t);
                if (!s.safe0 and !exempt) try refuse(b, arg, "a function that can run code of another holder of the cell, or keeps a value, while it holds the cell's contents is handed them");
                // It can write the contents in place: every other loan of a
                // cell can be of this one.
                if (!exempt) for (b.tokens.items) |*y| if (y.loan and !y.exempt and y.stale == none) {
                    y.stale = arg;
                };
                return .{ .v = &.{}, .runs = s.runs };
            }
            try refuse(b, arg, "a function handed the contents of a cell is not known here");
            return .{ .v = &.{}, .runs = true };
        },
        .local => {
            const l = m.datas[arg].lhs;
            const v = try ev(b, arg);
            if (l < b.param_of_local.len and b.param_of_local[l] != none and b.param_of_local[l] < 64) {
                b.out.cb |= @as(u64, 1) << @intCast(b.param_of_local[l]);
                return .{ .v = v, .runs = true };
            }
            if (!exempt) try refuse(b, arg, "a function handed the contents of a cell is not known here");
            return .{ .v = v, .runs = true };
        },
        else => {
            const v = try ev(b, arg);
            if (!exempt) try refuse(b, arg, "a function handed the contents of a cell is not known here");
            return .{ .v = v, .runs = true };
        },
    }
}

/// A call of a word of a cell (`w`) at `inst`, handed `args` (a dot-call's
/// receiver first); null when `w` is none.
fn cellCall(b: *Body, inst: u32, w: Word, args: []const Inst.Index) Allocator.Error!?Val {
    switch (w) {
        .get, .set, .update, .modify => try cellInUpdate(b, inst, w),
        else => {},
    }
    switch (w) {
        .get => {
            const h = try ev(b, args[0].int());
            _ = h;
            const p = pathOf(b, args[0].int());
            for (args[1..]) |a| _ = try ev(b, a.int());
            if (!try carrierInst(b, inst)) return &.{};
            // The cell's own contents, read in the function its update runs:
            // the object that function was handed.
            if (ownLevel(b)) |lvl| if (b.tokens.items[lvl.own].path.eql(p)) return try one(b, lvl.own);
            if (!try writableInst(b, inst)) return try one(b, try newToken(b, .{ .site = inst }));
            return try one(b, try newToken(b, .{ .loan = true, .exempt = exemptPath(b, p), .path = p, .site = inst }));
        },
        .set => {
            _ = try ev(b, args[0].int());
            const p = pathOf(b, args[0].int());
            const v = if (args.len > 1) try ev(b, args[1].int()) else &.{};
            if (args.len > 1 and try writableInst(b, args[1].int())) try store(b, v, p, exemptPath(b, p), none, inst) else try checkStale(b, v, inst);
            return &.{};
        },
        .make => {
            const v = if (args.len > 0) try ev(b, args[0].int()) else &.{};
            const lo = b.d.inst_start.int();
            const exempt = inst >= lo and inst - lo < b.exempt_make.len and b.exempt_make[inst - lo];
            if (args.len > 0 and try writableInst(b, args[0].int())) try store(b, v, .{}, exempt, none, inst) else try checkStale(b, v, inst);
            return &.{};
        },
        .update, .modify => {
            _ = try ev(b, args[0].int());
            const p = pathOf(b, args[0].int());
            const exempt = exemptPath(b, p);
            if (args.len < 2) return &.{};
            b.pair_next = w == .modify;
            const r = try callbackArg(b, args[1].int(), p, exempt);
            b.pair_next = false;
            if (r.runs) {
                try handToHolder(b, r.v, inst);
                holderPoint(b, inst);
            }
            if (w == .update or !try carrierInst(b, inst)) return &.{};
            if (!try writableInst(b, inst)) return try one(b, try newToken(b, .{ .site = inst }));
            // What `Ref.modify` answers is a part of what the function
            // answered, which can be the contents.
            return try one(b, try newToken(b, .{ .loan = true, .exempt = exempt, .path = p, .site = inst }));
        },
        .log => {
            var last: Val = &.{};
            for (args) |a| last = try ev(b, a.int());
            return last;
        },
        .none, .debug => {},
    }
    return null;
}

fn call(b: *Body, inst: u32) Allocator.Error!Val {
    const m = b.m;
    const data = m.datas[inst];
    const callee = data.lhs;
    const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Inst.Index);
    switch (m.tags[callee]) {
        .ctor, .ext_ctor, .import_ctor, .qualified_ctor => {
            var parts: std.ArrayList(Val) = .empty;
            for (args) |a| try parts.append(b.arena, try ev(b, a.int()));
            return joinParts(b, parts.items, inst);
        },
        else => {},
    }
    if (try cellCall(b, inst, word(b, callee), args)) |v| return v;
    const target: ?[2]u32 = switch (m.tags[callee]) {
        .top, .ext_value => m.calleeOf(callee),
        else => null,
    };
    // The callee's value (a closure holds what it captured), unless it is a
    // declaration called directly.
    // `Record.copy`: a new object, whose fields are the argument's.
    if (target) |t| if (m.in.isCore(t[0]) and args.len == 1) if (try m.declContract(t)) |c| if (c.record_copy) {
        const v = try ev(b, args[0].int());
        try checkStale(b, v, inst);
        try afterOwn(b, inst, true);
        if (!try carrierInst(b, inst)) return &.{};
        const out = try b.arena.alloc(u32, v.len);
        for (v, out) |t0, *o| {
            if (b.tokens.items[t0].dup) {
                o.* = t0;
                continue;
            }
            o.* = try sub(b, t0, step_copy);
            b.tokens.items[o.*].copy = true;
        }
        return out;
    };
    const callee_val: Val = if (target == null) try ev(b, callee) else &.{};
    const s: Summary = if (target) |t| (if (m.in.isCore(t[0])) Summary{ .safe0 = true, .known = true } else summaryOf(b, t)) else .{};
    return callWith(b, inst, callee_val, args, s, target, false);
}

/// A call at `inst` of a callee with summary `s` (a function value's is
/// empty: such code hands no cell's contents to what it is handed, rule 3),
/// handed the values of `args` in order.
fn callWith(b: *Body, inst: u32, callee_val: Val, args: []const Inst.Index, s: Summary, target: ?[2]u32, trusted_kind: bool) Allocator.Error!Val {
    const m = b.m;
    // Core's own code (but `Debug`'s, which can throw), and a method the
    // compiler derives: it neither throws nor runs code it was not handed.
    const trusted = trusted_kind or if (target) |t| m.in.isCore(t[0]) and !isDebug(b, t) else false;
    var parts: std.ArrayList(Val) = .empty;
    try parts.append(b.arena, callee_val);
    var cb_runs = false;
    for (args, 0..) |a, j| {
        const is_fn = m.fnType(m.typeOfInst(a.int())) != null;
        if (is_fn and j < 64 and s.cb & (@as(u64, 1) << @intCast(j)) != 0) {
            const r = try callbackArg(b, a.int(), .{}, false);
            if (r.runs) cb_runs = true;
            try parts.append(b.arena, r.v);
        } else try parts.append(b.arena, try ev(b, a.int()));
    }
    try afterOwn(b, inst, trusted);
    // What the call writes in place: the arguments at the parameters its
    // contract writes, every argument where it has none.
    {
        const wmask: u64 = if (target) |t| (try writtenMask(b, t, args.len)) orelse std.math.maxInt(u64) else std.math.maxInt(u64);
        // A declaration of the program's that is a safe function for a
        // cell's update (`Summary.safe0`: its body, handed the contents as
        // its first parameter, runs nothing that can throw or run another
        // holder after it writes them) may write its first argument.
        const safe_first = if (target) |t| !m.in.isCore(t[0]) and summaryOf(b, t).safe0 else false;
        var written: std.ArrayList(Val) = .empty;
        for (parts.items[1..], 0..) |part, j| if (j >= 64 or wmask & (@as(u64, 1) << @intCast(j)) != 0) {
            if (j == 0 and safe_first and !trusted) try writtenInPlace(b, inst, &.{part}, true, false) else try written.append(b.arena, part);
        };
        try writtenInPlace(b, inst, written.items, trusted, false);
    }
    // What the callee stores in a cell another holder can write.
    for (args, 0..) |a, j| if (j < 64 and s.stores & (@as(u64, 1) << @intCast(j)) != 0) {
        if (!try writableInst(b, a.int())) continue;
        try store(b, parts.items[j + 1], .{}, false, none, a.int());
    };
    // A declaration's contract says which arguments its answer can hold
    // (`Contract.res`): an argument none of whose cells it answers holds no
    // loan the answer has.
    // Whether the callee can place one object of what it is handed at two
    // places of its answer: its contract says so (`nonlinear`); code with
    // no contract that says what it answers can, unless it is core's or a
    // method the compiler derives.
    var callee_twice = !trusted;
    if (target) |t| if (try m.declContract(t)) |c| {
        // `Record.copy`'s worded row is pessimistic about the places of
        // its answer; it holds each field's object at that field only.
        callee_twice = c.nonlinear and !c.record_copy;
    };
    var known_answer = false;
    if (target) |t| if (try answerMask(b, t, args)) |mask| {
        known_answer = true;
        for (parts.items[1..], 0..) |*part, j| if (j >= 64 or mask & (@as(u64, 1) << @intCast(j)) == 0) {
            try checkStale(b, part.*, inst);
            if (cb_runs or switchAt(b, inst)) try handToHolder(b, part.*, inst);
            part.* = &.{};
        };
    };
    var v = try finishCall(b, inst, parts.items, cb_runs);
    // The answer holds one object twice where two of the parts it holds can
    // share one, or where the callee can place one twice: its contract says
    // so (`nonlinear`), or it has none and is not core's.
    if (!known_answer and !trusted) callee_twice = true;
    // A declaration of the program's whose answer holds one object twice,
    // made by it or not.
    const made_twice = if (target) |t| !m.in.isCore(t[0]) and summaryOf(b, t).dup else false;
    // Code the rule does not know can answer an object it made at two
    // places, whatever it was handed.
    const unknown_twice = callee_twice and !trusted and !known_answer;
    if ((v.len != 0 and (callee_twice or try sharesAcross(b, parts.items))) or ((made_twice or unknown_twice) and try carrierInst(b, inst)))
        v = try join2(b, v, try one(b, try newToken(b, .{ .dup = true, .site = inst })));
    if (s.ans and try writableInst(b, inst)) v = try join2(b, v, try one(b, try newToken(b, .{ .loan = true, .site = inst })));
    // An answer that can be a value from outside the call (a module's
    // constant) is not the body's own.
    if (target) |t| if (!m.in.isCore(t[0]) and try answersOutside(b, t) and try writableInst(b, inst)) {
        v = try join2(b, v, try one(b, try newToken(b, .{ .foreign = true, .site = inst })));
    };
    return v;
}

fn isDebug(b: *Body, t: [2]u32) bool {
    const m = b.m;
    if (t[0] >= m.names.module_names.len) return false;
    return std.mem.eql(u8, m.names.module_names[t[0]], "Debug") and !std.mem.eql(u8, m.names.declName(t[0], t[1]), "log");
}

/// The parameters a call of `t` with `n` arguments writes in place, by
/// its contract (`flag_w`): bit `j` for parameter `j`; null when it has
/// none of that arity.
fn writtenMask(b: *Body, t: [2]u32, n: usize) Allocator.Error!?u64 {
    if (n > 64) return null;
    const c = (try b.m.declContract(t)) orelse return null;
    if (c.arity != n) return null;
    var mask: u64 = 0;
    for (0..n) |j| for (c.flags[c.off[j]..c.off[j + 1]]) |f| if (f & Contract.flag_w != 0) {
        mask |= @as(u64, 1) << @intCast(j);
    };
    return mask;
}

/// The arguments whose cells the answer of a call of declaration `t`
/// with `n` arguments can hold, by its contract: bit `j` for argument
/// `j`. Null when the contract cannot say (none, another arity, a cast, the
/// answer of a function it was handed): every argument.
fn answersOutside(b: *Body, t: [2]u32) Allocator.Error!bool {
    const c = (try b.m.declContract(t)) orelse return true;
    for (c.res) |srcs| for (srcs) |src| switch (src.kind) {
        .outside, .answer, .held, .twice => return true,
        else => {},
    };
    return false;
}

fn answerMask(b: *Body, t: [2]u32, args: []const Inst.Index) Allocator.Error!?u64 {
    const n = args.len;
    if (n > 64) return null;
    const m = b.m;
    const c = (try m.declContract(t)) orelse return null;
    if (c.arity != n or c.casts) return null;
    var mask: u64 = 0;
    for (c.res) |srcs| for (srcs) |src| switch (src.kind) {
        .param => {
            if (src.a >= n) return null;
            // A part below a list the contract's parameter is (its elements,
            // `List.copy`'s), where the argument is a list whose elements
            // have no part a write edits and hold no function: nothing of a
            // loan there.
            if (src.e != 0) {
                const generic = m.loc.layoutEntries(c.layouts[src.a]);
                if (generic.len > 0 and generic[0].kind == .list and try onlyRootList(b, args[src.a].int())) continue;
            }
            mask |= @as(u64, 1) << @intCast(src.a);
        },
        .outside, .fresh, .decoded => {},
        .answer, .held, .twice => return null,
    };
    return mask;
}

/// Whether the value at `inst` is a list whose elements have no part that a
/// write edits or that holds a function (`List Int`, `List String`).
fn onlyRootList(b: *Body, inst: u32) Allocator.Error!bool {
    const m = b.m;
    const t = m.typeOfInst(inst);
    if (t == .none or m.fnType(t) != null) return false;
    const entries = m.loc.layoutEntries(try m.loc.layoutOf(try m.placeOf(t)));
    if (entries.len == 0 or entries[0].kind != .list) return false;
    for (entries[1..]) |e| switch (e.kind) {
        .@"opaque" => {},
        else => return false,
    };
    return true;
}

/// A call at `inst` of code the analysis does not follow further, handed
/// `parts`: a holder point where it can run another holder's code; its
/// answer can hold each loan it was handed.
fn finishCall(b: *Body, inst: u32, parts: []const Val, cb_runs: bool) Allocator.Error!Val {
    const all = try join(b, parts);
    if (cb_runs or switchAt(b, inst)) {
        try handToHolder(b, all, inst);
        holderPoint(b, inst);
    } else try checkStale(b, all, inst);
    return if (try carrierInst(b, inst)) all else &.{};
}
