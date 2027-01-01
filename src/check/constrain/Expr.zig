//! Constraint generation for expressions (checker-v2.md §6; `checker.md`
//! §6.1's per-form rules).
//!
//! **Expected types are pushed down**, as in Elm: a sub-expression is handed
//! the variable its context already knows about, which is what lets §8.3's
//! arity messages see what a call's result was wanted for.
//!
//! What differs from Elm's generator:
//!
//!   - a `.local` or `.top` reference is resolved to its variable here
//!     (§6.2: the solver reads no generation-time context), and every
//!     other reference is left to the solver as a
//!     `reference` node read from the Bir or an interface;
//!   - a lambda's parameters and a `case` branch's pattern variables are
//!     binders, occurs-checked by a `binders_end` node when the lambda or
//!     branch ends (§6.3);
//!   - the obligation forms (`e.i`, `${…}`, `e?`) emit a node the solver
//!     decides at once or turns into an obligation riding on its variables
//!     (§4.5, §8.6); a record literal's fields and its meeting with the
//!     expectation are one node, whose order the solver chooses (§6.5);
//!   - a method call, an operator comparison and a `type_dispatch` emit a
//!     `method` node between the receiver's constraints and the arguments'
//!     (Rule U0), whose wanted the resolver answers (§9); an operator
//!     section's lambda is typed `a, a -> Bool` before its body (for the
//!     message), but a saturated section is an ordinary call of the lambda,
//!     with no call shim (§6.4);
//!   - a form with no rule here is `internal`, never a silent poison.

const std = @import("std");
const Bir = @import("../../bir/Bir.zig");
const TypeStore = @import("../TypeStore.zig");
const Tree = @import("Tree.zig");
const Pattern = @import("Pattern.zig");
const Decl = @import("Decl.zig");
const Markup = @import("Markup.zig");
const Walk = @import("../Walk.zig");
const Evidence = @import("../Evidence.zig");
const InternPool = @import("../../InternPool.zig");
const Graph = @import("../../resolve/Graph.zig");
const JsIntrinsic = @import("../../js/JsIntrinsic.zig");
const Convention = @import("../Convention.zig");
const Effects = @import("../Effects.zig");

const Generator = Tree.Generator;
const Constraint = Tree.Constraint;
const Category = Tree.Category;
const Var = Tree.Var;
const Error = Tree.Error;

/// Record the variable `inst` was generated against, for
/// `dump --stage=ownership` only (`ownership-checker.md` §2.3).
fn noteType(g: *Generator, inst: Bir.Inst.Index, expected: Var) void {
    if (inst.int() < g.cx.inst_type.len) g.cx.inst_type[inst.int()] = expected.toOptional();
}

/// Constrain `inst` to have type `expected`.
pub fn expr(g: *Generator, inst: Bir.Inst.Index, expected: Var, category: Category) Error!Constraint {
    g.depth += 1;
    defer g.depth -= 1;
    // Reachable from a file the parser accepted only through markup's holes
    // (`Generator.depth`); noted, never silent. What was not read is
    // poisoned, so nothing that meets it says a second thing about it.
    if (g.depth > Generator.max_depth) {
        try g.cx.noteTooDeepAs(inst, @backingInt(g.decl), if (g.markup_roots != 0) .markup else .type);
        return g.equal(expected, try g.fresh(.err), inst, category);
    }

    noteType(g, inst, expected);
    const bir = g.cx.bir;
    const wk = g.cx.types.well_known;
    const data = bir.instData(inst);
    switch (bir.instTag(inst)) {
        // A literal integer is `number` (`fast-compiler.md` §3.1).
        .int => return g.equal(expected, try g.freshKind(.number), inst, category),
        .float => return g.equal(expected, try g.primitive(wk.float), inst, category),
        .char => return g.equal(expected, try g.primitive(wk.char), inst, category),
        .string, .chunk => return g.equal(expected, try g.primitive(wk.string), inst, category),
        .unit => return g.equal(expected, try g.fresh(.{ .structure = .unit }), inst, category),

        // Resolved here, never by the solver: the binder's variable
        // was made before this reference was generated (§6.2).
        .local => {
            const v = g.localVar(data.lhs) orelse return g.equal(expected, try g.fresh(.err), inst, category);
            return g.instantiate(expected, v, inst, category);
        },
        .top => {
            // A value with no parameters whose body is no `lambda` runs its
            // body at the read where it takes evidence (`Solve.thunkRead`).
            if (data.lhs < bir.decls.len and bir.decls[data.lhs].kind == .value and bir.decls[data.lhs].params == 0 and !Convention.bodyIsLambda(bir, data.lhs)) try thunkRead(g, inst, data.lhs, .pure, 0);
            // A group checked out of SCC order (nested, §10.2) may name one
            // that is not `done`: the solver demands it at this node.
            if (g.demands(data.lhs)) return g.add(.demand, inst, @backingInt(expected), data.lhs, category);
            const scheme = if (data.lhs < g.decl_scheme.len) g.decl_scheme[data.lhs].unwrap() else null;
            const v = scheme orelse return g.equal(expected, try g.fresh(.err), inst, category);
            return g.instantiate(expected, v, inst, category);
        },
        .schema_member_top, .schema_ctor_top => {
            if (g.demands(data.lhs)) return g.add(.demand, inst, @backingInt(expected), data.lhs, category);
            return g.add(.reference, inst, @backingInt(expected), 0, category);
        },
        .ctor, .ext_value, .ext_ctor, .ext_schema_member, .ext_schema_ctor => {
            if (bir.instTag(inst) == .ext_value) {
                const module: Graph.Index = @fromBackingInt(@intCast(data.lhs));
                if (module.int() < g.cx.interfaces.len) {
                    const iface = g.cx.iface(module);
                    const scheme = iface.values[data.rhs].scheme;
                    if (scheme != .none and @backingInt(scheme) < iface.schemes.len) {
                        const row = iface.schemes[@backingInt(scheme)];
                        if (row.runs_at_read) try thunkRead(g, inst, Effects.none, @fromBackingInt(@intCast(row.eval_level)), row.eval_methods);
                    }
                }
            }
            return g.add(.reference, inst, @backingInt(expected), 0, category);
        },

        .tuple => {
            const elements = bir.extraSlice(Bir.inlineRange(data), Bir.Inst.Index);
            const vars = try g.cx.scratch.alloc(Var, elements.len);
            defer g.cx.scratch.free(vars);
            for (vars) |*v| v.* = try g.freshFlex();
            const range = try g.cx.store.addVars(vars);
            var parts: std.ArrayList(Constraint) = .empty;
            defer parts.deinit(g.cx.scratch);
            try parts.append(g.cx.scratch, try g.equal(expected, try g.fresh(.{ .structure = .{ .tuple = range } }), inst, category));
            for (elements, vars, 0..) |el, v, i| {
                try parts.append(g.cx.scratch, try expr(g, el, v, .{ .tag = .tuple_element, .index = @intCast(i + 1) }));
            }
            return g.conj(parts.items);
        },

        .list => {
            const elements = bir.extraSlice(Bir.inlineRange(data), Bir.Inst.Index);
            const element = try g.freshFlex();
            var parts: std.ArrayList(Constraint) = .empty;
            defer parts.deinit(g.cx.scratch);
            try parts.append(g.cx.scratch, try g.equal(expected, try g.applied(wk.list, &.{element}), inst, category));
            for (elements, 0..) |el, i| {
                try parts.append(g.cx.scratch, try expr(g, el, element, .{ .tag = .list_entry, .index = @intCast(i + 1) }));
            }
            return g.conj(parts.items);
        },

        // The fields, and the literal meeting the expectation, in the order
        // the solver chooses (§6.5): the fields first
        // when the expectation cannot take this literal's field names, so a
        // missing or unexpected field shows the literal's own field types;
        // the expectation first otherwise, so each field is checked against
        // the type the context wants for it.
        .record => {
            const written = bir.extraSlice(Bir.inlineRange(data), Bir.Field);
            const pairs = try g.cx.scratch.alloc(TypeStore.Field, written.len);
            defer g.cx.scratch.free(pairs);
            for (written, pairs) |f, *p| p.* = .{ .name = bir.symbol(f.name), .value = try g.freshFlex() };
            const range = try g.cx.store.addFields(pairs);
            const closed = try g.fresh(.{ .structure = .empty_record });
            const record_var = try g.fresh(.{ .structure = .{ .record = .{ .fields = range, .ext = closed } } });
            var parts: std.ArrayList(Constraint) = .empty;
            defer parts.deinit(g.cx.scratch);
            for (written) |f| {
                const name = bir.symbol(f.name);
                const v = Walk.fieldIn(g.cx.store, range, name) orelse try g.freshFlex();
                try parts.append(g.cx.scratch, try expr(g, f.value, v, .{ .tag = .record_field, .index = @backingInt(name) }));
            }
            const fields = try g.conj(parts.items);
            const payload = try g.addExtra(Tree.RecordLiteral{ .expected = expected, .record = record_var, .fields = fields });
            return g.add(.record, inst, payload, 0, category);
        },

        .record_update => {
            const written = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Bir.Field);
            const base = try g.freshFlex();
            const pairs = try g.cx.scratch.alloc(TypeStore.Field, written.len);
            defer g.cx.scratch.free(pairs);
            for (written, pairs) |f, *p| p.* = .{ .name = bir.symbol(f.name), .value = try g.freshFlex() };
            const range = try g.cx.store.addFields(pairs);
            const ext = try g.freshFlex();
            const required = try g.fresh(.{ .structure = .{ .record = .{ .fields = range, .ext = ext } } });
            var parts: std.ArrayList(Constraint) = .empty;
            defer parts.deinit(g.cx.scratch);
            try parts.append(g.cx.scratch, try expr(g, @fromBackingInt(@intCast(data.lhs)), base, .{ .tag = .general }));
            // The base must HAVE every updated field; the result is the
            // base's own type, so an update never widens a record.
            try parts.append(g.cx.scratch, try g.updateBase(required, base, inst));
            try parts.append(g.cx.scratch, try g.equal(expected, base, inst, category));
            for (written) |f| {
                const name = bir.symbol(f.name);
                const v = Walk.fieldIn(g.cx.store, range, name) orelse try g.freshFlex();
                try parts.append(g.cx.scratch, try expr(g, f.value, v, .{ .tag = .record_update, .index = @backingInt(name) }));
            }
            return g.conj(parts.items);
        },

        .field_access => {
            const recv = try g.freshFlex();
            var edge: u32 = @import("../Effects.zig").none;
            if (g.ambient) |ambient| if (g.cx.effects) |effects| {
                edge = @intCast(effects.edges.items.len);
                // Reserve the original call-site order, but a field read
                // contributes no effect edge or function class.
                try effects.call(@import("../Effects.zig").deferred_callee, ambient, .{ .call = @backingInt(inst), .ambient = g.ambient_site });
            };
            const payload = try g.addExtra(Tree.FieldDot{
                .receiver = recv,
                .result = expected,
                .name = bir.symbol(@fromBackingInt(@intCast(data.rhs))),
                .effect_edge = edge,
            });
            return g.conj(&.{
                try expr(g, @fromBackingInt(@intCast(data.lhs)), recv, .{ .tag = .general }),
                try g.add(.field_dot, inst, payload, 0, category),
            });
        },

        // A `${…}` string: `String`, and each part an `interpolatable`
        // obligation on its own variable (§4.5).
        .interp => {
            var parts: std.ArrayList(Constraint) = .empty;
            defer parts.deinit(g.cx.scratch);
            try parts.append(g.cx.scratch, try g.equal(expected, try g.primitive(wk.string), inst, category));
            for (bir.extraSlice(Bir.inlineRange(data), Bir.Inst.Index)) |part| {
                if (bir.instTag(part) == .chunk) continue;
                const t = try g.freshFlex();
                try parts.append(g.cx.scratch, try expr(g, part, t, .{ .tag = .interp_part }));
                try parts.append(g.cx.scratch, try g.add(.interpolatable, part, @backingInt(t), 0, .{ .tag = .interp_part }));
            }
            return g.conj(parts.items);
        },

        // `e.i`: the tuple first, then the obligation on it (§4.5).
        .tuple_index => {
            const target = try g.freshFlex();
            const payload = try g.addExtra(Tree.TupleIndex{ .index = data.rhs, .result = expected });
            return g.conj(&.{
                try expr(g, @fromBackingInt(@intCast(data.lhs)), target, .{ .tag = .general }),
                try g.add(.tuple_index, inst, @backingInt(target), payload, category),
            });
        },

        // `e?`: the subject first, then the obligation on it and on the
        // result of the definition it returns from (§8.6).
        .@"try" => {
            const subject = try g.freshFlex();
            const target = g.targetResult(@fromBackingInt(@intCast(data.rhs))) orelse try g.fresh(.err);
            const payload = try g.addExtra(Tree.Try{ .subject = subject, .target = target, .value = expected });
            return g.conj(&.{
                try expr(g, @fromBackingInt(@intCast(data.lhs)), subject, .{ .tag = .general }),
                try g.add(.try_, inst, payload, 0, category),
            });
        },

        .method_call => return methodCall(g, inst, data, expected, category),
        .type_dispatch => return typeDispatch(g, inst, data, expected, category),
        .call => return call(g, inst, data, expected, category),
        .lambda => return lambda(g, inst, data, expected, category),
        .let => return Decl.letExpr(g, data, expected, category),
        .case => return caseExpr(g, data, expected, category),

        // A name that did not resolve, or a parser placeholder: it has a
        // diagnostic already, so poison and stay quiet.
        .@"error", .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref => {
            return g.equal(expected, try g.fresh(.err), inst, category);
        },
        // Markup, typed against the build's vocabulary (checker-v2.md §25).
        .markup => return Markup.root(g, inst, expected, category),
        // A form the generator has no rule for, or no expression at all:
        // the compiler says so, never a silent poison: no failure to decide
        // is answered as success.
        else => return g.add(.internal, inst, @backingInt(expected), 0, category),
    }
}

// ---------------------------------------------------------------------------
// Method calls (static-dispatch-spike.md §1, §3.1, §4; checker-v2.md §6.4)
// ---------------------------------------------------------------------------

/// `x.m a b` and the six comparison operators: the receiver's constraints,
/// then the `method` node, then the arguments' — the order IS Rule U0 (a
/// receiver already known is resolved before the arguments are checked).
fn methodCall(g: *Generator, inst: Bir.Inst.Index, data: Bir.Inst.Data, expected: Var, category: Category) Error!Constraint {
    const bir = g.cx.bir;
    const m = bir.extraData(@fromBackingInt(@intCast(data.rhs)), Bir.MethodCall);
    return dotCall(g, inst, data, m, expected, category);
}

fn dotCall(g: *Generator, inst: Bir.Inst.Index, data: Bir.Inst.Data, m: Bir.MethodCall, expected: Var, category: Category) Error!Constraint {
    const bir = g.cx.bir;
    const args = bir.extraSlice(.{ .start = m.args_start, .end = m.args_end }, Bir.Inst.Index);
    const receiver: Bir.Inst.Index = @fromBackingInt(@intCast(data.lhs));
    if (m.origin != .none) return wellKnownCall(g, inst, receiver, args, m.origin, expected, category);

    const recv = try g.freshFlex();
    const arg_vars = try g.cx.scratch.alloc(Var, args.len);
    defer g.cx.scratch.free(arg_vars);
    for (arg_vars) |*v| v.* = try g.freshFlex();
    // The receiver FIRST: `x.m a b` means `M.m x a b` (§1.2).
    const params = try g.cx.scratch.alloc(Var, args.len + 1);
    defer g.cx.scratch.free(params);
    params[0] = recv;
    @memcpy(params[1..], arg_vars);
    const method_type = try g.func(params, expected);
    try g.called(method_type, inst);
    const payload = try g.addExtra(Tree.Method{
        .name = bir.symbol(m.name),
        .receiver = recv,
        .method_type = method_type,
        .kind = @backingInt(Evidence.Kind.dot_call),
        .var_name = @backingInt(Tree.Symbol.Optional.none),
    });
    var parts: std.ArrayList(Constraint) = .empty;
    defer parts.deinit(g.cx.scratch);
    try parts.append(g.cx.scratch, try expr(g, receiver, recv, .{ .tag = .general }));
    try parts.append(g.cx.scratch, try g.add(.method, inst, payload, 0, category));
    for (args, arg_vars, 0..) |arg, v, i| {
        try parts.append(g.cx.scratch, try expr(g, arg, v, .{
            .tag = .call_arg,
            .index = @intCast(i + 1),
            .owner = inst.toOptional(),
        }));
    }
    return g.conj(parts.items);
}

/// `a == b` and the four orderings (§3.1): ONE operand variable for the
/// receiver, the argument and the method type, so `same a b = a == b` is
/// `a, a -> Bool where a.eq : a, a -> Bool`; the instruction is `Bool`.
fn wellKnownCall(
    g: *Generator,
    inst: Bir.Inst.Index,
    receiver: Bir.Inst.Index,
    args: []const Bir.Inst.Index,
    origin: Bir.WellKnown,
    expected: Var,
    category: Category,
) Error!Constraint {
    const wk = g.cx.types.well_known;
    const operand = try g.freshFlex();
    const method_result = switch (origin) {
        .none, .eq, .neq => try g.primitive(wk.bool),
        else => try g.primitive(wk.order),
    };
    const method_type = try g.func(&.{ operand, operand }, method_result);
    try g.called(method_type, inst);
    const name = (origin.method() orelse InternPool.WellKnown.eq).symbol();
    const payload = try g.addExtra(Tree.Method{
        .name = name,
        .receiver = operand,
        .method_type = method_type,
        .kind = @backingInt(Evidence.Kind.well_known),
        .var_name = @backingInt(Tree.Symbol.Optional.none),
    });
    var parts: std.ArrayList(Constraint) = .empty;
    defer parts.deinit(g.cx.scratch);
    try parts.append(g.cx.scratch, try g.equal(expected, try g.primitive(wk.bool), inst, category));
    try parts.append(g.cx.scratch, try expr(g, receiver, operand, .{
        .tag = .call_arg,
        .index = 1,
        .owner = inst.toOptional(),
    }));
    try parts.append(g.cx.scratch, try g.add(.method, inst, payload, 0, category));
    for (args, 0..) |arg, i| {
        try parts.append(g.cx.scratch, try expr(g, arg, operand, .{
            .tag = .call_arg,
            .index = @intCast(i + 2),
            .owner = inst.toOptional(),
        }));
    }
    return g.conj(parts.items);
}

/// `a.decode s` (§4): a dispatch on a TYPE. The variable is the rigid the
/// declaration's annotation introduced for it; lowering refused every other
/// case, and a poisoned annotation poisons the expression here.
fn typeDispatch(g: *Generator, inst: Bir.Inst.Index, data: Bir.Inst.Data, expected: Var, category: Category) Error!Constraint {
    const bir = g.cx.bir;
    const t = bir.extraData(@fromBackingInt(@intCast(data.rhs)), Bir.TypeDispatch);
    const args = bir.extraSlice(.{ .start = t.args_start, .end = t.args_end }, Bir.Inst.Index);
    const var_symbol = bir.symbols[data.lhs];
    const rigid = blk: {
        for (g.decl_rigids) |scoped| {
            if (scoped.name == var_symbol) break :blk scoped.v;
        }
        break :blk try g.fresh(.err);
    };
    const arg_vars = try g.cx.scratch.alloc(Var, args.len);
    defer g.cx.scratch.free(arg_vars);
    for (arg_vars) |*v| v.* = try g.freshFlex();
    // No receiver: the method's type is `arg₁, …, argₙ -> result` (§4.2).
    const method_type = try g.func(arg_vars, expected);
    try g.called(method_type, inst);
    const payload = try g.addExtra(Tree.Method{
        .name = bir.symbol(t.name),
        .receiver = rigid,
        .method_type = method_type,
        .kind = @backingInt(Evidence.Kind.type_dispatch),
        .var_name = @backingInt(var_symbol.toOptional()),
    });
    var parts: std.ArrayList(Constraint) = .empty;
    defer parts.deinit(g.cx.scratch);
    try parts.append(g.cx.scratch, try g.add(.method, inst, payload, 0, category));
    for (args, arg_vars, 0..) |arg, v, i| {
        try parts.append(g.cx.scratch, try expr(g, arg, v, .{
            .tag = .call_arg,
            .index = @intCast(i + 1),
            .owner = inst.toOptional(),
        }));
    }
    return g.conj(parts.items);
}

/// A reference `inst` that may read a thunk, own declaration `target` or
/// an imported one (`Effects.none`; `impure`: its evaluation class is
/// above `pure`), noted with the class of the code it is in
/// (transparent-effects-proposal.md §14.3 rule 1, amended 2026-12-30).
fn thunkRead(g: *Generator, inst: Bir.Inst.Index, target: u32, level: Effects.Level, methods: u16) Error!void {
    const ambient = g.ambient orelse return;
    const effects = g.cx.effects orelse return;
    try effects.thunk_reads.add(effects.gpa, g.cx.bir.insts.len, .{ .inst = @backingInt(inst), .target = target, .ambient = ambient, .ambient_site = g.ambient_site, .level = level, .called = @as(u64, methods) | ~@as(u64, 0xffff) });
}

/// A call's constraints: the callee, the call, then the arguments.
///
/// **The left spine is walked without recursion.** An operator chain
/// `x + x + … + x` nests one call per operator in its FIRST argument, and the
/// parser accepts it `Parse.max_depth` levels deep. A recursive walk of it
/// would use one native frame pair (`expr`, `call`) per operator, which
/// exhausts the engine's stack of a WebAssembly compiler (about 1 MB in V8,
/// `playground.md` §2.3) on a chain the native compiler checks (#2090). So a
/// first argument that is itself a call is begun here, on `open`, exactly as
/// `expr` would begin it: the same `depth`, the same refusal past
/// `Generator.max_depth` (left to `expr`), and every variable and node made
/// in the same order, so the tree is the one the recursion built. Every other
/// argument, and the callee, still goes through `expr`.
fn call(g: *Generator, inst: Bir.Inst.Index, data: Bir.Inst.Data, expected: Var, category: Category) Error!Constraint {
    const bir = g.cx.bir;
    const scratch = g.cx.scratch;
    // The calls begun and not finished, outermost first; each after the
    // first is its parent's first argument, entered with one `depth`.
    var open: std.ArrayList(OpenCall) = .empty;
    defer open.deinit(scratch);
    var entered: u32 = 0;
    errdefer {
        g.depth -= entered;
        var i = open.items.len;
        while (i > 0) {
            i -= 1;
            open.items[i].deinit(g);
        }
    }
    try open.append(scratch, try OpenCall.begin(g, inst, data, expected, category));
    while (true) {
        const top = open.items[open.items.len - 1];
        if (top.args.len == 0) break;
        const first = top.args[0];
        // `expr`'s own entry, for a call; past the limit, `expr` refuses it.
        if (bir.instTag(first) != .call or g.depth >= Generator.max_depth) break;
        g.depth += 1;
        entered += 1;
        noteType(g, first, top.arg_vars[0]);
        try open.ensureUnusedCapacity(scratch, 1);
        open.appendAssumeCapacity(try OpenCall.begin(g, first, bir.instData(first), top.arg_vars[0], argCategory(top.inst, 0)));
    }
    // Finish from the innermost: its arguments from the first, then each
    // parent's from the second, after the call just finished.
    var from: usize = 0;
    var result: Constraint = undefined;
    while (open.items.len != 0) {
        const top = &open.items[open.items.len - 1];
        if (from == 1) try top.parts.append(scratch, result);
        result = try top.finish(g, from);
        top.deinit(g);
        open.items.len -= 1;
        if (open.items.len != 0) {
            g.depth -= 1;
            entered -= 1;
        }
        from = 1;
    }
    return result;
}

/// The category of argument `i` of the call at `owner`.
fn argCategory(owner: Bir.Inst.Index, i: usize) Category {
    return .{ .tag = .call_arg, .index = @intCast(i + 1), .owner = owner.toOptional() };
}

/// A call `call` has begun and not finished: its callee and its `call` node
/// are generated, its arguments are not.
const OpenCall = struct {
    inst: Bir.Inst.Index,
    /// The arguments still to generate; empty for a `Js.method` call typed
    /// by its lambda's count, which `begin` finishes whole.
    args: []const Bir.Inst.Index,
    arg_vars: []Var,
    parts: std.ArrayList(Constraint),
    which: ?JsIntrinsic.Which,
    in_place: u8,

    fn begin(g: *Generator, inst: Bir.Inst.Index, data: Bir.Inst.Data, expected: Var, category: Category) Error!OpenCall {
        const bir = g.cx.bir;
        const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Bir.Inst.Index);
        const callee = try g.freshFlex();
        try g.called(callee, inst);
        const arg_vars = try g.cx.scratch.alloc(Var, args.len);
        errdefer g.cx.scratch.free(arg_vars);
        for (arg_vars) |*v| v.* = try g.freshFlex();

        const args_start: u32 = @intCast(g.tree.extra.items.len);
        try g.tree.extra.appendSlice(g.gpa, @ptrCast(arg_vars));
        const payload = try g.addExtra(Tree.Call{
            .callee = callee,
            .args_start = args_start,
            .args_len = @intCast(args.len),
            .result = expected,
            .flavor = .call,
        });

        var parts: std.ArrayList(Constraint) = .empty;
        errdefer parts.deinit(g.cx.scratch);
        // The callee first, so the solver knows its arrows; then the call, so
        // §8.3 sees both the arrows and what the result was wanted for; then
        // the arguments, against a callee that is already concrete.
        const which = jsIntrinsic(g, @fromBackingInt(@intCast(data.lhs)));
        // `Js.method` with a lambda of parameters after its receiver is typed
        // by the lambda's count (`methodLambda`): the declaration is generated
        // against a variable of its own, so the use is recorded, and `callee`
        // takes the shape the lambda gives it.
        const by_count = which == .method and methodLambdaCount(g, args) != null;
        try parts.append(g.cx.scratch, try expr(g, @fromBackingInt(@intCast(data.lhs)), if (by_count) try g.freshFlex() else callee, .{ .tag = .general }));
        try parts.append(g.cx.scratch, try g.add(.call, inst, payload, 0, category));
        if (by_count) try parts.append(g.cx.scratch, try methodLambda(g, inst, @fromBackingInt(@intCast(data.lhs)), args, callee, expected, category));
        return .{
            .inst = inst,
            .args = if (by_count) &.{} else args,
            .arg_vars = arg_vars,
            .parts = parts,
            .which = which,
            .in_place = if (which) |w| JsIntrinsic.inPlaceLiterals(w) else 0,
        };
    }

    /// The arguments from `from` on, then the conjunction of every part.
    /// A first argument that is a call never takes the in-place path:
    /// `objectFields` and `inPlaceLiteral` read only lists and strings.
    fn finish(c: *OpenCall, g: *Generator, from: usize) Error!Constraint {
        for (c.args[from..], c.arg_vars[from..c.args.len], from..) |arg, v, i| {
            if (i < 8 and c.in_place & (@as(u8, 1) << @intCast(i)) != 0) {
                const reference: u32 = g.cx.bir.instData(c.inst).lhs;
                if (c.which == .object) if (try objectFields(g, arg, reference, @intCast(i))) |part| {
                    try c.parts.append(g.cx.scratch, part);
                    continue;
                };
                if (try inPlaceLiteral(g, arg, reference, @intCast(i))) |part| {
                    try c.parts.append(g.cx.scratch, part);
                    continue;
                }
            }
            try c.parts.append(g.cx.scratch, try expr(g, arg, v, argCategory(c.inst, i)));
        }
        return g.conj(c.parts.items);
    }

    fn deinit(c: *OpenCall, g: *Generator) void {
        c.parts.deinit(g.cx.scratch);
        g.cx.scratch.free(c.arg_vars);
    }
};

/// `Js.method`'s lambda, written in place with parameters after its
/// receiver (`boundary.md` §4.2, amended 2026-11-04; checker-v2.md §30):
/// the call is typed as `(Value, …, Value → a) → Value`, the arrow of the
/// lambda's own count, in place of the declaration's `sync (Value → a) →
/// Value`, and that arrow is demanded `sync` as the declaration's callback
/// is, so a body that may suspend is `sync_boundary` at the call.
/// `methodLambdaCount` says when: a lambda of two or more parameters; one
/// of one parameter meets the declaration as before, and any other
/// argument is generated as usual (the backend refuses it).
fn methodLambdaCount(g: *Generator, args: []const Bir.Inst.Index) ?usize {
    const bir = g.cx.bir;
    if (args.len != 1 or bir.instTag(args[0]) != .lambda) return null;
    const lam = bir.instData(args[0]);
    const count = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(lam.lhs))), Bir.Inst.Index).len;
    if (count < 2) return null;
    const js = g.cx.interner.find("Js") orelse return null;
    const value_name = g.cx.interner.find("Value") orelse return null;
    if (g.cx.types.find(g.cx.graph, .core, js, value_name) == .none) return null;
    return count;
}

fn methodLambda(g: *Generator, inst: Bir.Inst.Index, reference: Bir.Inst.Index, args: []const Bir.Inst.Index, callee: Var, expected: Var, category: Category) Error!Constraint {
    const count = methodLambdaCount(g, args).?;
    const value = try g.primitive(g.cx.types.find(g.cx.graph, .core, g.cx.interner.find("Js").?, g.cx.interner.find("Value").?));
    const params = try g.cx.scratch.alloc(Var, count);
    defer g.cx.scratch.free(params);
    @memset(params, value);
    const arrow = try g.func(params, try g.freshFlex());
    const shape = try g.func(&.{arrow}, value);
    var parts: std.ArrayList(Constraint) = .empty;
    defer parts.deinit(g.cx.scratch);
    try parts.append(g.cx.scratch, try g.equal(callee, shape, inst, category));
    try parts.append(g.cx.scratch, try g.equal(expected, value, inst, category));
    try parts.append(g.cx.scratch, try expr(g, args[0], arrow, .{ .tag = .call_arg, .index = 1, .owner = inst.toOptional() }));
    // The site is the reference to `Js.method`, which the report names.
    if (g.cx.effects) |e| try e.demand(.{ .v = arrow, .kind = .argument, .site = @backingInt(reference) });
    return try g.conj(parts.items);
}

/// Which of core's `Js` declarations `callee` is, if any: what tells the
/// argument positions where a call writes a literal in place
/// (`JsIntrinsic.inPlaceLiterals`; checker-v2.md §30). Keyed on the core
/// package and the module and value names, as §28's casts are.
fn jsIntrinsic(g: *Generator, callee: Bir.Inst.Index) ?JsIntrinsic.Which {
    const bir = g.cx.bir;
    if (callee.int() >= bir.insts.len or bir.instTag(callee) != .ext_value) return null;
    const d = bir.instData(callee);
    const module: Graph.Index = @fromBackingInt(@intCast(d.lhs));
    if (module.int() >= g.cx.graph.count()) return null;
    if (g.cx.graph.modulePackage(module) != .core) return null;
    if (!std.mem.eql(u8, g.cx.interner.slice(g.cx.graph.moduleName(module)), "Js")) return null;
    const iface = g.cx.iface(module);
    if (d.rhs >= iface.values.len) return null;
    return JsIntrinsic.named(g.cx.interner.slice(iface.symbols[@backingInt(iface.values[d.rhs].name)]));
}

/// `Js.object`'s fields, written in place (checker-v2.md §30, amended
/// 2026-10-02): the list, its pairs and their keys name no type, and each
/// value is generated against a fresh variable of its own. Null when the
/// argument is malformed (`JsIntrinsic.objectFault`), which `Module`
/// reports as `invalid_js_object`; it is then generated as usual.
fn objectFields(g: *Generator, arg: Bir.Inst.Index, reference: u32, param: u32) Error!?Constraint {
    const bir = g.cx.bir;
    if (JsIntrinsic.objectFault(bir, arg) != null) return null;
    const fields = bir.extraSlice(Bir.inlineRange(bir.instData(arg)), Bir.Inst.Index);
    var parts: std.ArrayList(Constraint) = .empty;
    defer parts.deinit(g.cx.scratch);
    for (fields, 0..) |field, i| {
        const value = try g.freshFlex();
        try received(g, value, reference, param);
        try parts.append(g.cx.scratch, try expr(g, JsIntrinsic.objectValue(bir, field), value, .{ .tag = .list_entry, .index = @intCast(i + 1) }));
    }
    return try g.conj(parts.items);
}

/// A literal a `Js` call writes in place (checker-v2.md §30): a string is
/// left its fresh argument variable, and a list's elements are generated
/// against one fresh element variable while the list itself names no type.
/// Null for any other argument, which is generated as usual.
fn inPlaceLiteral(g: *Generator, arg: Bir.Inst.Index, reference: u32, param: u32) Error!?Constraint {
    const bir = g.cx.bir;
    switch (bir.instTag(arg)) {
        .string => return try g.true_(),
        .list => {
            const elements = bir.extraSlice(Bir.inlineRange(bir.instData(arg)), Bir.Inst.Index);
            const element = try g.freshFlex();
            try received(g, element, reference, param);
            var parts: std.ArrayList(Constraint) = .empty;
            defer parts.deinit(g.cx.scratch);
            for (elements, 0..) |el, i| {
                try parts.append(g.cx.scratch, try expr(g, el, element, .{ .tag = .list_entry, .index = @intCast(i + 1) }));
            }
            return try g.conj(parts.items);
        },
        else => return null,
    }
}

fn lambda(g: *Generator, inst: Bir.Inst.Index, data: Bir.Inst.Data, expected: Var, category: Category) Error!Constraint {
    const bir = g.cx.bir;
    const params = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.lhs))), Bir.Inst.Index);
    const param_vars = try g.cx.scratch.alloc(Var, params.len);
    defer g.cx.scratch.free(param_vars);
    for (param_vars) |*v| v.* = try g.freshFlex();
    var result = try g.freshFlex();
    // An operator section (`(==)`, `(<)`, …) is a lambda over one marked
    // `method_call` (static-dispatch-spike.md §3.1, A.22), and its type is
    // known exactly: `a, a -> Bool`. Pinned before the body, so
    // `List.foldl [ 1 ] 0 (<)` says "this argument is `Int, Int -> Bool`" at
    // the section and not "`Bool` is not `b`" inside it (a message rule,
    // not a call shim: §6.4 has none).
    if (bir.operatorSection(inst, g.locals_base) != null) {
        const operand = try g.freshFlex();
        for (param_vars) |*v| v.* = operand;
        result = try g.primitive(g.cx.types.well_known.bool);
    }

    var parts: std.ArrayList(Constraint) = .empty;
    defer parts.deinit(g.cx.scratch);
    const arrow = try g.func(param_vars, result);
    try parts.append(g.cx.scratch, try g.equal(expected, arrow, inst, category));
    const binders: u32 = @intCast(g.tree.binders.items.len);
    for (params, param_vars) |p, v| try parts.append(g.cx.scratch, try Pattern.pattern(g, p, v));
    // The body's calls join the lambda's own arrow, never the enclosing
    // function's (§14.3 rule 1): passing a lambda along calls nothing.
    const outer = g.ambient;
    const outer_site = g.ambient_site;
    g.ambient = arrow;
    g.ambient_site = @backingInt(inst);
    if (g.cx.effects) |e| try e.function(@backingInt(inst), arrow);
    defer {
        g.ambient = outer;
        g.ambient_site = outer_site;
    }
    try parts.append(g.cx.scratch, try expr(g, @fromBackingInt(@intCast(data.rhs)), result, .{ .tag = .general }));
    // Elm's placement: the lambda's own header, checked before anything
    // outside it meets the lambda's type (§6.3).
    if (try g.bindersEnd(binders)) |end| try parts.append(g.cx.scratch, end);
    return g.conj(parts.items);
}

/// Whether a `case`'s branches are an `if` without `else`'s: two, the
/// second's body the `unit` lowering marks with `lhs` 1 (frontend.md §11.9).
fn missingElse(bir: *const Bir, branches: []const Bir.Inst.Index) bool {
    if (branches.len != 2) return false;
    const body: Bir.Inst.Index = @fromBackingInt(@intCast(bir.instData(branches[1]).rhs));
    return bir.instTag(body) == .unit and bir.instData(body).lhs == 1;
}

fn caseExpr(g: *Generator, data: Bir.Inst.Data, expected: Var, category: Category) Error!Constraint {
    const bir = g.cx.bir;
    const branches = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Bir.Inst.Index);
    const scrutinee = try g.freshFlex();
    var parts: std.ArrayList(Constraint) = .empty;
    defer parts.deinit(g.cx.scratch);
    try parts.append(g.cx.scratch, try expr(g, @fromBackingInt(@intCast(data.lhs)), scrutinee, .{ .tag = .general }));
    if (missingElse(bir, branches)) {
        // An `if` without `else` (checker-v2.md §34): the `then` body is
        // checked on its own, then held to `⊤` under `if_without_else`, so
        // a failure inside it reports first and once; then the `if`, whose
        // type is its branch's, against the context — silent when the
        // branch already failed, its type poisoned (§15.2). A `True` or
        // `False` pattern binds nothing and can fail no constraint but the
        // scrutinee's.
        for (branches) |b| try parts.append(g.cx.scratch, try Pattern.patternAgainst(g, @fromBackingInt(@intCast(bir.instData(b).lhs)), scrutinee));
        const then_body: Bir.Inst.Index = @fromBackingInt(@intCast(bir.instData(branches[0]).rhs));
        const missing: Bir.Inst.Index = @fromBackingInt(@intCast(bir.instData(branches[1]).rhs));
        const t = try g.freshFlex();
        try parts.append(g.cx.scratch, try expr(g, then_body, t, .{}));
        const unit = try g.fresh(.{ .structure = .unit });
        try parts.append(g.cx.scratch, try g.equal(unit, t, then_body, .{ .tag = .if_without_else, .owner = then_body.toOptional() }));
        // The missing branch is an instruction like any other, and gets its
        // type: `⊤`, which `t` already is unless the branch failed.
        try parts.append(g.cx.scratch, try expr(g, missing, t, .{}));
        try parts.append(g.cx.scratch, try g.equal(expected, t, missing, category));
        return g.conj(parts.items);
    }
    for (branches, 0..) |b, i| {
        const bd = bir.instData(b);
        const binders: u32 = @intCast(g.tree.binders.items.len);
        try parts.append(g.cx.scratch, try Pattern.patternAgainst(g, @fromBackingInt(@intCast(bd.lhs)), scrutinee));
        // The FIRST branch is measured against the context, every later one
        // against the branches before it (Elm's split).
        try parts.append(g.cx.scratch, try expr(g, @fromBackingInt(@intCast(bd.rhs)), expected, if (i == 0) category else .{
            .tag = .case_branch,
            .index = @intCast(i + 1),
        }));
        if (try g.bindersEnd(binders)) |end| try parts.append(g.cx.scratch, end);
    }
    return g.conj(parts.items);
}

/// A value a `Js` call writes in place, typed against a variable of its own
/// that names no parameter of the `foreign`: the host receives it as it
/// receives the `foreign`'s erased argument, so each function it is or holds
/// must not suspend (`boundary.md` §4.2, *A function JavaScript calls cannot
/// wait*). `reference` is the `Js` reference, `param` the argument.
fn received(g: *Generator, v: Var, reference: u32, param: u32) Error!void {
    const e = g.cx.effects orelse return;
    try e.erasures.append(e.gpa, .{ .v = v, .bits = @import("../Erasure.zig").receives, .demand = .{ .v = v, .kind = .argument, .site = reference, .param = param } });
}
