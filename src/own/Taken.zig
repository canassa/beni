//! The obligation of a `taken` row's caller (`ownership-kernel.md` §6 rule
//! 10, *The obligation of a taken row's caller is checked*, amended
//! 2026-12-24, #3107). A `taken` row's element is apart from every other
//! position of its list, and the row's obligation says that the body reads
//! the list only through the row, once for each position. A frame leaves the
//! run's atoms of the list's own root out of its tests (`REntry.own_n`) only
//! at a call that meets it; `meets` reads that fact off the declaration's
//! code. Every other call is judged on its whole run, the pessimistic side.
//!
//! A call meets the obligation when all of these hold:
//!
//! 1. The row has two arguments, the list and the position.
//! 2. The call is in the body of a top-level declaration, in no lambda and
//!    no local function, and its list is a parameter `p` of that
//!    declaration, bound by a variable pattern and named as it is.
//! 3. Every other mention of `p` in the body, in no lambda and no local
//!    function, is the argument of a row whose contract only reads it, at
//!    locations that name one value, and answers no cell of it (`borrowed
//!    shallow`), or `p`'s own argument of a direct call of the declaration
//!    itself.
//! 4. A run of the body calls the declaration at most once, and each such
//!    call moves the position one way: the position is a parameter `i`, or
//!    `o + i`, `i + o`, `o - i`, `i - o` of two parameters, and each call
//!    passes `i + 1` or `i - 1` for `i` and `o` as it is, all of them moving
//!    the position the same way.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const Check = @import("Check.zig");
const CMod = @import("Contract.zig");
const Loc = @import("Loc.zig");

const Mod = Check.Mod;
const Inst = Bir.Inst;
const none = Loc.none;

/// The most instructions `meets` reads before it answers no: the
/// pessimistic side, for a body past it (kernel §8).
pub const max_insts = 1 << 16;

/// The answer of `meets`, and the instructions it read (the frame counts
/// them as work, kernel §8).
pub const Answer = struct { meets: bool, read: u32 };

/// Whether the call `call` of a `taken` row in top-level declaration
/// `decl` (`d`) of module `m` meets the row's obligation (the file's
/// comment).
pub fn meets(m: *Mod, d: Bir.Decl, decl: u32, call: u32) Allocator.Error!Answer {
    var w: Walker = .{ .m = m, .d = d, .decl = decl, .call = call };
    const ok = try w.check();
    return .{ .meets = ok and !w.failed, .read = w.read };
}

/// A parameter of the declaration in the position, and how the position
/// moves with it: `+1` where it is added, `-1` where it is subtracted.
const Term = struct { param: u32, local: u32, sign: i8 };

const Walker = struct {
    m: *Mod,
    d: Bir.Decl,
    decl: u32,
    call: u32,
    /// The local of the list parameter `p`, and its index.
    p_local: u32 = none,
    p_index: u32 = none,
    /// The parameters of the position (at most two), `terms[0..n_terms]`.
    terms: [2]Term = undefined,
    n_terms: u32 = 0,
    /// The way every call of the declaration itself moves the position:
    /// 0 before the first.
    dir: i8 = 0,
    /// How many times the walk met the call.
    found: u32 = 0,
    failed: bool = false,
    read: u32 = 0,
    depth: u32 = 0,

    fn check(w: *Walker) Allocator.Error!bool {
        const m = w.m;
        if (m.tags[w.call] != .call) return false;
        const data = m.datas[w.call];
        const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Inst.Index);
        if (args.len != 2) return false;
        // The callee is a row that says `taken`, whose position is its
        // second parameter (kernel §6 rule 10).
        const t = m.calleeOf(data.lhs) orelse return false;
        if (!m.isWorded(t)) return false;
        const c = (try m.declContract(t)) orelse return false;
        if (!c.taken or c.arity != 2) return false;
        const list = args[0].int();
        if (m.tags[list] != .local) return false;
        w.p_local = m.datas[list].lhs;
        w.p_index = w.paramOf(w.p_local) orelse return false;
        w.position(args[1].int());
        const body = w.d.body.unwrap() orelse return false;
        const runs = try w.visit(body.int(), false);
        if (w.failed or w.found != 1) return false;
        // A call of itself with a position that names no parameter takes
        // the same position in every run.
        if (runs != 0 and w.n_terms == 0) return false;
        return runs <= 1;
    }

    /// The index of the declaration's parameter that binds `local` with a
    /// variable pattern, or null.
    fn paramOf(w: *const Walker, local: u32) ?u32 {
        const m = w.m;
        const ps = m.bir.extraSlice(.{ .start = w.d.params_start, .end = w.d.params_end }, Inst.Index);
        for (ps, 0..) |p, k| {
            if (m.tags[p.int()] == .pat_var and m.datas[p.int()].lhs == local) return @intCast(k);
        }
        return null;
    }

    /// Read the position `e` into `terms`: a parameter, or the sum or the
    /// difference of two others than `p`. Anything else names no parameter.
    fn position(w: *Walker, e: u32) void {
        const m = w.m;
        if (w.termOf(e, 1)) |t| {
            w.terms[0] = t;
            w.n_terms = 1;
            return;
        }
        if (m.tags[e] != .call) return;
        const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[e].rhs)), Inst.Index);
        if (args.len != 2) return;
        const op = w.arith(m.datas[e].lhs) orelse return;
        const a = w.termOf(args[0].int(), 1) orelse return;
        const b = w.termOf(args[1].int(), if (op == .add) 1 else -1) orelse return;
        if (a.param == b.param) return;
        w.terms = .{ a, b };
        w.n_terms = 2;
    }

    fn termOf(w: *const Walker, e: u32, sign: i8) ?Term {
        const m = w.m;
        if (m.tags[e] != .local) return null;
        const local = m.datas[e].lhs;
        if (local == w.p_local) return null;
        const k = w.paramOf(local) orelse return null;
        return .{ .param = k, .local = local, .sign = sign };
    }

    const Arith = enum { add, sub };

    /// `Basics.add` or `Basics.sub`, as callee `callee` names it.
    fn arith(w: *const Walker, callee: u32) ?Arith {
        const m = w.m;
        const t = m.calleeOf(callee) orelse return null;
        if (t[0] >= m.names.module_names.len or !m.in.isCore(t[0])) return null;
        if (!std.mem.eql(u8, m.names.module_names[t[0]], "Basics")) return null;
        const name = m.names.declName(t[0], t[1]);
        if (std.mem.eql(u8, name, "add")) return .add;
        if (std.mem.eql(u8, name, "sub")) return .sub;
        return null;
    }

    /// How a call of the declaration itself passes a parameter of the
    /// position: as it is, one more, one less, or anything else.
    const Step = enum { same, up, down, other };

    /// How a call of the declaration itself passes the position's
    /// parameter `t` as its argument `arg`.
    fn stepOf(w: *const Walker, arg: u32, t: Term) Step {
        const m = w.m;
        if (m.tags[arg] == .local and m.datas[arg].lhs == t.local) return .same;
        if (m.tags[arg] != .call) return .other;
        const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[arg].rhs)), Inst.Index);
        if (args.len != 2) return .other;
        const op = w.arith(m.datas[arg].lhs) orelse return .other;
        const x = args[0].int();
        const one = args[1].int();
        if (!(m.tags[x] == .local and m.datas[x].lhs == t.local)) return .other;
        if (m.tags[one] != .int or !std.mem.eql(u8, m.bir.bytes(@fromBackingInt(one)), "1")) return .other;
        return if (op == .add) .up else .down;
    }

    /// A call of the declaration itself, `args` its arguments: it hands `p`
    /// on as it is, and moves the position one way, the way of every other.
    fn selfCall(w: *Walker, args: []const Inst.Index) void {
        const m = w.m;
        const pa = args[w.p_index].int();
        if (!(m.tags[pa] == .local and m.datas[pa].lhs == w.p_local)) {
            w.failed = true;
            return;
        }
        if (w.n_terms == 0) return; // `check` refuses it
        var dir: i8 = 0;
        for (w.terms[0..w.n_terms]) |t| {
            const s: i8 = switch (w.stepOf(args[t.param].int(), t)) {
                .same => continue,
                .up => 1,
                .down => -1,
                .other => {
                    w.failed = true;
                    return;
                },
            };
            // Both parameters of the position move: no way is known.
            if (dir != 0) {
                w.failed = true;
                return;
            }
            dir = if (s == t.sign) 1 else -1;
        }
        if (dir == 0 or (w.dir != 0 and w.dir != dir)) {
            w.failed = true;
            return;
        }
        w.dir = dir;
    }

    /// Whether the contract of the row that `callee` names reads its
    /// parameter `k` only, and only at locations that name one value: no
    /// element of the list (`borrowed shallow`). Its answer holds no cell of
    /// any parameter (a new value or none): `copyof` of a `shallow` storage
    /// holds the list's elements, which a later read of the copy reads.
    fn shallowAt(w: *Walker, callee: u32, k: usize, n_args: usize) Allocator.Error!bool {
        const m = w.m;
        const t = m.calleeOf(callee) orelse return false;
        if (!m.isWorded(t)) return false;
        const c = (try m.declContract(t)) orelse return false;
        if (c.arity != n_args or k >= c.arity or c.fns[k] != null) return false;
        if (c.renews() or c.asksOwn()) return false;
        for (c.res) |srcs| for (srcs) |s| switch (s.kind) {
            .fresh, .outside => {},
            .param, .answer, .twice, .held, .decoded => return false,
        };
        const es = m.loc.layoutEntries(c.layouts[k]);
        for (c.flags[c.off[k]..c.off[k + 1]], 0..) |x, e| {
            if (x == 0) continue;
            if (x != CMod.flag_r or e >= es.len or !es[e].single) return false;
        }
        return true;
    }

    /// The most calls of the declaration itself on a run of `inst`.
    /// `in_fn`: `inst` is in a lambda or a local function, which can run
    /// any number of times.
    fn visit(w: *Walker, inst: u32, in_fn: bool) Allocator.Error!u32 {
        if (w.failed) return 0;
        w.read += 1;
        if (w.read > max_insts or w.depth > 4096) {
            w.failed = true;
            return 0;
        }
        w.depth += 1;
        defer w.depth -= 1;
        const m = w.m;
        const data = m.datas[inst];
        switch (m.tags[inst]) {
            // A mention of `p` that no case below allowed.
            .local => if (data.lhs == w.p_local) {
                w.failed = true;
            },
            // The declaration as a value: it can run any number of times.
            .top => if (data.lhs == w.decl) {
                w.failed = true;
            },
            .lambda => {
                try w.operands(inst, true);
                return 0;
            },
            .let_def => {
                const def = m.bir.extraData(@fromBackingInt(data.lhs), Bir.LetDef);
                const local_fn = def.params_end != def.params_start;
                return w.sum(inst, in_fn or local_fn);
            },
            .case => {
                var runs = try w.visit(data.lhs, in_fn);
                var most: u32 = 0;
                for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Inst.Index)) |b| most = @max(most, try w.visit(b.int(), in_fn));
                runs +|= most;
                return runs;
            },
            .call => return w.callOf(inst, in_fn),
            else => return w.sum(inst, in_fn),
        }
        return 0;
    }

    fn callOf(w: *Walker, inst: u32, in_fn: bool) Allocator.Error!u32 {
        const m = w.m;
        const data = m.datas[inst];
        const callee = data.lhs;
        const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Inst.Index);
        if (inst == w.call) {
            if (in_fn) w.failed = true;
            w.found += 1;
            return w.visit(args[1].int(), in_fn);
        }
        var runs: u32 = 0;
        if (m.tags[callee] == .top and m.datas[callee].lhs == w.decl and args.len == w.d.params) {
            if (in_fn) w.failed = true;
            w.selfCall(args);
            for (args, 0..) |a, k| if (k != w.p_index) {
                runs +|= try w.visit(a.int(), in_fn);
            };
            return runs +| 1;
        }
        runs +|= try w.visit(callee, in_fn);
        for (args, 0..) |a, k| {
            const ai = a.int();
            if (!in_fn and m.tags[ai] == .local and m.datas[ai].lhs == w.p_local and try w.shallowAt(callee, k, args.len)) continue;
            runs +|= try w.visit(ai, in_fn);
        }
        return runs;
    }

    fn sum(w: *Walker, inst: u32, in_fn: bool) Allocator.Error!u32 {
        var kids: std.ArrayList(Inst.Index) = .empty;
        defer kids.deinit(w.m.gpa);
        try w.m.bir.operands(w.m.gpa, @fromBackingInt(inst), &kids);
        var runs: u32 = 0;
        for (kids.items) |k| runs +|= try w.visit(k.int(), in_fn);
        return runs;
    }

    fn operands(w: *Walker, inst: u32, in_fn: bool) Allocator.Error!void {
        _ = try w.sum(inst, in_fn);
    }
};
