//! Whether an expression is proven pure and total: it terminates, throws
//! nothing and does nothing, so where it is evaluated, and how often, cannot
//! be seen. The answer rests on the BIR and on what the checker decided
//! (`Dispatch`, the interfaces) alone, so it is the same before a module is
//! lowered and while it is.
//!
//! Two readers must agree on it. A lowering asks it of each argument of a
//! view helper's call (`cx.valuePureTotal`, `HoleFacts.entry_groups`), and
//! `Emit.buildPlans`, which runs before any module is lowered, makes no
//! bucket for the reads of an argument that is
//! (`docs/design/browser-inline.md` §8.4, *Buckets*).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const Graph = @import("../resolve/Graph.zig");
const Interface = @import("../resolve/Interface.zig");
const InternPool = @import("../InternPool.zig");
const Dispatch = @import("../check/Dispatch.zig");
const Convention = @import("../check/Convention.zig");
const Operator = @import("Operator.zig");

const Inst = Bir.Inst;
const PureTotal = @This();

graph: *const Graph,
interfaces: []const Interface,
bir: *const Bir,
/// The module `bir` is.
module: Graph.Index,
dispatch: *const Dispatch,
interner: *const InternPool.Global,

/// Whether evaluating `inst` cannot throw, and with `total`, whether it is
/// proven pure and total too: it terminates, throws nothing and does
/// nothing. False also when the walk runs out of memory.
pub fn safe(p: *const PureTotal, scratch: Allocator, inst: Inst.Index, total: bool) bool {
    var stack: std.ArrayList(Inst.Index) = .empty;
    stack.append(scratch, inst) catch return false;
    // Iterative and uncapped (checker-v2.md §26, the owner 2026-10-21):
    // a BIR expression is a tree, so each node is visited once and
    // expression size alone cannot change the answer.
    while (stack.pop()) |at| {
        const d = p.bir.instData(at);
        switch (p.bir.instTag(at)) {
            // A constructor alone (`Inc`) makes a value and does nothing
            // else (`browser-inline.md` §8.2, *Evaluation order*, amended
            // 2026-12-10, #2686).
            .local, .int, .float, .char, .string, .ctor, .ext_ctor => {},
            // A branch's markup arm: choosing the arm evaluates nothing of it.
            .markup => {},
            .field_access, .tuple_index, .case, .interp => children(p.bir, scratch, at, &stack) catch return false,
            .call => {
                const callee_tag = p.bir.instTag(@fromBackingInt(@intCast(d.lhs)));
                // A constructor applied (`Go 1`): pure and total when its
                // arguments are.
                if (callee_tag == .ctor or callee_tag == .ext_ctor) {} else if (Operator.of(p.graph, p.interfaces, p.bir, p.module, @fromBackingInt(@intCast(d.lhs)), p.interner)) |op| {
                    if (total) {
                        if (Operator.atCall(p.graph, p.interfaces, p.bir, p.module, at, p.dispatch, p.interner) == null) return false;
                        if (!op.pureTotal()) return false;
                    }
                } else if (!p.callsTotal(at)) return false;
                stack.appendSlice(scratch, p.bir.extraSlice(p.bir.subRange(@fromBackingInt(@intCast(d.rhs))), Inst.Index)) catch return false;
            },
            // `==`, `<` and a dot-call: pure and total when the checker
            // proves its callee so (`methodCallTotal`).
            .method_call => {
                if (!p.methodCallTotal(at)) return false;
                children(p.bir, scratch, at, &stack) catch return false;
            },
            else => return false,
        }
    }
    return true;
}

/// Whether `site`, a call instruction, is a saturated call with no
/// hidden evidence of a declaration the checker proved total
/// (checker-v2.md §26: `Dispatch.EffectDecl.total` for this module's,
/// `Interface.Scheme.total` for an import's). Such a call terminates,
/// throws nothing and has no effect once its arguments are evaluated;
/// the arguments are the caller's to prove.
fn callsTotal(p: *const PureTotal, site: Inst.Index) bool {
    const d = p.bir.instData(site);
    const callee: Inst.Index = @fromBackingInt(@intCast(d.lhs));
    const c = p.bir.instData(callee);
    const total = switch (p.bir.instTag(callee)) {
        .top => p.dispatch.effectDecl(c.lhs).total,
        .ext_value => blk: {
            const iface = &p.interfaces[c.lhs];
            const scheme = iface.values[c.rhs].scheme;
            break :blk scheme != .none and iface.schemes[@backingInt(scheme)].total;
        },
        else => false,
    };
    if (!total or p.evidenceOf(site) != 0) return false;
    // `xs ++ ys` on lists is `List.append`, a writer: `Basics.append`'s own bit is for strings too (`Dispatch.appends`).
    if (p.dispatch.isListAppend(site) or p.dispatch.isListAppend(callee)) return false;
    const use = if (p.bir.instTag(callee) == .top)
        Convention.ofDecl(p.dispatch, p.bir, c.lhs)
    else
        Convention.ofImport(p.interfaces, @fromBackingInt(@intCast(c.lhs)), c.rhs);
    return use.evidence == 0 and use.arity != 0 and use.arity == p.bir.subRange(@fromBackingInt(@intCast(d.rhs))).len();
}

/// Whether `site`, a `method_call` (`==`, `≠`, `<`, `x.m y`), runs a
/// callee that terminates, throws nothing and has no effect once its
/// operands are evaluated, with no hidden evidence: the checker's own
/// answer for a method call (checker-v2.md §26, `Totality.termTarget`).
/// A primitive comparison is `===` or a native order; `String`'s and a
/// key's order are `String.compare`, total when the checker proved it;
/// a declaration's method is total when the checker proved it. An
/// evidence parameter, a derived function and a field call are unknown.
fn methodCallTotal(p: *const PureTotal, site: Inst.Index) bool {
    const s = p.dispatch.siteOf(site) orelse return false;
    const callee = s.callee.unwrap() orelse return false;
    if (p.dispatch.argsAt(s.evidence).len != 0) return false;
    return switch (p.dispatch.term(callee)) {
        .primitive => |prim| switch (prim) {
            .strict_eq, .num_compare, .char_compare => true,
            .string_compare, .key_compare => p.coreTotal(.String, .compare),
        },
        .undetermined => true,
        .top => |t| p.dispatch.effectDecl(@backingInt(t.decl)).total,
        .ext => |t| blk: {
            const iface = &p.interfaces[t.module.int()];
            const scheme = iface.values[@backingInt(t.value)].scheme;
            break :blk scheme != .none and iface.schemes[@backingInt(scheme)].total;
        },
        else => false,
    };
}

/// Whether core's `owner.function` is a declaration the checker proved
/// total (checker-v2.md §26), however this module reaches it.
fn coreTotal(p: *const PureTotal, comptime owner: InternPool.WellKnown, function: InternPool.WellKnown) bool {
    const module = p.graph.lookup(.core, owner.symbol()) orelse return false;
    if (module == p.module) {
        for (p.bir.decls, 0..) |d, i| {
            if (p.bir.symbol(d.name) == function.symbol()) return p.dispatch.effectDecl(@intCast(i)).total;
        }
        return false;
    }
    if (module.int() >= p.interfaces.len) return false;
    const iface = &p.interfaces[module.int()];
    const index = iface.findValue(p.interner, function.symbol()) orelse return false;
    const scheme = iface.values[@backingInt(index)].scheme;
    return scheme != .none and iface.schemes[@backingInt(scheme)].total;
}

/// How many evidence arguments the instruction carries.
fn evidenceOf(p: *const PureTotal, inst: Inst.Index) usize {
    const site = p.dispatch.siteOf(inst) orelse return 0;
    return p.dispatch.argsAt(site.evidence).len;
}

/// The instructions an instruction's value is made of; patterns and types
/// are not among them.
pub fn children(b: *const Bir, scratch: Allocator, inst: Inst.Index, out: *std.ArrayList(Inst.Index)) Allocator.Error!void {
    const d = b.instData(inst);
    const one = struct {
        fn of(x: u32) Inst.Index {
            return @fromBackingInt(@intCast(x));
        }
    }.of;
    switch (b.instTag(inst)) {
        .call => {
            try out.append(scratch, one(d.lhs));
            try out.appendSlice(scratch, b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Inst.Index));
        },
        .method_call => {
            try out.append(scratch, one(d.lhs));
            const mc = b.extraData(@fromBackingInt(@intCast(d.rhs)), Bir.MethodCall);
            try out.appendSlice(scratch, b.extraSlice(.{ .start = mc.args_start, .end = mc.args_end }, Inst.Index));
        },
        .type_dispatch => {
            const t = b.extraData(@fromBackingInt(@intCast(d.rhs)), Bir.TypeDispatch);
            try out.appendSlice(scratch, b.extraSlice(.{ .start = t.args_start, .end = t.args_end }, Inst.Index));
        },
        .let => {
            for (b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.lhs))), Inst.Index)) |def| {
                const dd = b.instData(def);
                switch (b.instTag(def)) {
                    .let_def, .let_pattern, .let_stmt => try out.append(scratch, one(dd.rhs)),
                    else => {},
                }
            }
            try out.append(scratch, one(d.rhs));
        },
        .case => {
            try out.append(scratch, one(d.lhs));
            for (b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Inst.Index)) |branch| {
                if (b.instTag(branch) == .branch) try out.append(scratch, one(b.instData(branch).rhs));
            }
        },
        .@"try", .field_access, .tuple_index => try out.append(scratch, one(d.lhs)),
        .tuple, .list, .interp => try out.appendSlice(scratch, b.extraSlice(Bir.inlineRange(d), Inst.Index)),
        .record => for (b.extraSlice(Bir.inlineRange(d), Bir.Field)) |f| try out.append(scratch, f.value),
        .record_update => {
            try out.append(scratch, one(d.lhs));
            for (b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Field)) |f| try out.append(scratch, f.value);
        },
        .lambda => try out.append(scratch, one(d.rhs)),
        else => {},
    }
}
