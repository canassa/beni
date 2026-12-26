//! L12: a nominal type applied in a template (`Groups.Adapter`'s place graph),
//! split from `Groups`: an alias expanded under its arguments, each expansion
//! kept, and a schema's record endpoint read from the plan term the checker
//! expands it by (`docs/design/ownership-kernel.md` §4.1, *A schema's
//! record*). Only the checker's input has the module graph; v2's (deleted) had
//! none, so v2 read every endpoint as a `var` place, as before the split.
//!
//! Obligations kept here: none of §2.14's directly (the type's structure, as
//! `Groups.Adapter.ofVar` reads it from the store).

const std = @import("std");
const Interface = @import("../resolve/Interface.zig");
const SchemaPlan = @import("../check/SchemaPlan.zig");
const Bir = @import("../bir/Bir.zig");
const Place = @import("Place.zig");
const Ids = @import("Ids.zig");

const Step = Place.Step;
const none = Ids.none_int;

/// A nominal type applied in a template: an alias expanded under its arguments.
///
/// Each expansion of an alias under an argument list is kept
/// (`alias_memo`), and a second expansion answers the kept id where it
/// would do nothing the first did not. Every node an expansion names is
/// interned, so a second finds each again; a test of the account passes
/// again unless the account failed since, and then the kept one fails
/// as the first test would. An expansion that met a family head hands
/// the head's arguments to `contexts` while a payload is read: a kept
/// id hands them again, each at its last place. `payloadSteps` reads
/// `contexts` as a stack and skips what it has seen, so an earlier
/// copy of an id that comes again later is never read, and dropping it
/// changes nothing. An expansion that reserved a record's row counts
/// against the account, so it is expanded again unless the adapter
/// keeps reservations (`repeat_reservations`). A kept id adds what it
/// did to the counts of the expansion around it, so that one is judged
/// the same. So a diamond `A{i} a = A{i-1} (A{i-1} a)` costs its depth, not
/// 4 to its depth (#2121), and nothing the adapter answers changes.
pub fn applied(a: anytype, t: anytype, args: []const u32) Ids.ChargeError!u32 {
    if (t == .none or t.int() >= a.in.types.entries.len) return a.leaf(&a.var_id, .@"var");
    const e = a.in.types.entries[t.int()];
    if (e.kind == .alias) {
        // A schema's record endpoint has no annotation: its body is a plan term.
        const body: AliasBody = if (!e.schema_endpoint) .{
            .bir = a.in.birs.at(e.module.int()).decl(e.decl).annotation.unwrap() orelse return a.leaf(&a.var_id, .@"var"),
        } else .{ .plan = schemaRoot(a, t.int()) orelse return a.nominal(t, args) };
        const env = try a.listOf(args);
        const key: [2]u32 = .{ t.int(), env };
        if (a.alias_memo.get(key)) |kept| {
            if (!kept.reserved or !a.repeat_reservations) {
                if (kept.tested or kept.reserved) if (a.account.failed) |f| return f.err();
                const log = a.kept_logs.items[kept.log[0]..kept.log[1]];
                if (a.alias_depth != 0) try a.family_log.appendSlice(a.gpa, log);
                if (a.contexts) |c| try c.appendSlice(a.gpa, log);
                a.term_reserves += @intFromBool(kept.reserved);
                a.term_tests += @intFromBool(kept.tested);
                return kept.id;
            }
        }
        const from = a.family_log.items.len;
        const reserves = a.term_reserves;
        const tests = a.term_tests;
        a.alias_depth += 1;
        const expanded = switch (body) {
            .bir => |inst| a.ofTerm(e.module.int(), inst, env),
            .plan => |root| ofSchema(a, e.module.int(), t.int(), root, env),
        };
        const id = expanded catch |err| {
            a.alias_depth -= 1;
            a.family_log.shrinkRetainingCapacity(from);
            return err;
        };
        a.alias_depth -= 1;
        // The arguments it handed on, each at its last place, in order.
        a.log_seen.clear();
        const start: u32 = @intCast(a.kept_logs.items.len);
        var k = a.family_log.items.len;
        while (k > from) {
            k -= 1;
            const x = a.family_log.items[k];
            if ((try a.log_seen.getOrPut(a.gpa, x)).found_existing) continue;
            try a.kept_logs.append(a.gpa, x);
        }
        std.mem.reverse(u32, a.kept_logs.items[start..]);
        a.family_log.shrinkRetainingCapacity(from);
        if (a.alias_depth != 0) try a.family_log.appendSlice(a.gpa, a.kept_logs.items[start..]);
        try a.alias_memo.put(a.gpa, key, .{ .id = id, .tested = a.term_tests != tests, .reserved = a.term_reserves != reserves, .log = .{ start, @intCast(a.kept_logs.items.len) } });
        return id;
    }
    return a.nominal(t, args);
}

/// What an alias expands: an annotation of the BIR, or a schema endpoint's plan term.
const AliasBody = union(enum) { bir: Bir.Inst.Index, plan: Interface.TermIndex };

/// The term of schema endpoint `t` in its declaring module's resolved
/// plan, an `alias` term whose row has the body: the term the checker
/// expands the endpoint by (`Types.planEndpoint`), so the place has the
/// structure that a store variable of the type has (`ofVar`): a
/// record's fields, and so its slots (kernel §4.1, *A schema's
/// record*). Null, so the endpoint stays a `var` leaf, where the input
/// has no graph (v2), the module has no plan, the endpoint is tagged
/// (an `app` term: its constructors are no row of the plan's terms), or
/// it is already being expanded (a schema that names itself).
fn schemaRoot(a: anytype, t: u32) ?Interface.TermIndex {
    if (a.in.graph == null) return null;
    const e = a.in.types.entries[t];
    const m = e.module.int();
    if (m >= a.in.types.plans.len) return null;
    if (a.schema_open.contains(t)) return null;
    // What this reads of a plan, and `ofSchema` after it, is in the walk
    // digest of its module (`Surface.planDigest`; `ownership-kernel.md`
    // §7.1 rule 1, (d)).
    a.in.birs.note(m);
    const plan = &a.in.types.plans[m];
    const Ctx = struct {
        fn order(want: Bir.DeclIndex, def: SchemaPlan.Definition) std.math.Order {
            return std.math.order(want.int(), def.decl.int());
        }
    };
    const at = std.sort.lowerBound(SchemaPlan.Definition, plan.definitions, e.decl, Ctx.order);
    if (at >= plan.definitions.len or plan.definitions[at].decl != e.decl) return null;
    const def = plan.definitions[at];
    const root = if (a.in.types.ofSchemaDecl(e.module, e.decl, .type).int() == t) def.program_term else def.encoded_term;
    const view = planView(plan);
    const r = view.term(root);
    if (r.tag != .alias or view.aliasBody(r.lhs) == .none) return null;
    return root;
}

fn planView(plan: *const SchemaPlan) Interface {
    var view = Interface.empty;
    view.terms = plan.terms;
    view.extra = plan.type_extra;
    view.type_refs = plan.type_refs;
    view.symbols = plan.symbols;
    return view;
}

/// Endpoint `t`'s alias term `root` of module `m`'s plan under `env`, its
/// arguments: the row's body, its `var(i)` the term's argument `i`.
fn ofSchema(a: anytype, m: u32, t: u32, root: Interface.TermIndex, env: u32) Ids.ChargeError!u32 {
    try a.schema_open.put(a.gpa, t, {});
    defer a.schema_open.remove(t);
    const view = planView(&a.in.types.plans[m]);
    const r = view.term(root);
    const words = view.range(r.rhs);
    const actual = try a.gpa.alloc(u32, words.len);
    defer a.gpa.free(actual);
    for (words, actual) |w, *x| x.* = try ofPlanTerm(a, &view, @fromBackingInt(w), env);
    return ofPlanTerm(a, &view, view.aliasBody(r.lhs), try a.listOf(actual));
}

/// The id of a plan's term `ti` under `env`, as `close` reads the same
/// type of the store: a record's fields along its extension and a row
/// where it is open, a tuple's items, a nominal type applied (`applied`,
/// which expands an alias, a schema endpoint among them). A term that
/// names no type this build has is a `var` leaf, which may hold anything.
fn ofPlanTerm(a: anytype, view: *const Interface, ti: Interface.TermIndex, env: u32) Ids.ChargeError!u32 {
    const Kid = @typeInfo(@TypeOf(a.kids.items)).pointer.child;
    const t = view.term(ti);
    switch (t.tag) {
        .@"var" => {
            const id = a.listAt(env, t.lhs);
            return if (id == none) a.leaf(&a.var_id, .@"var") else id;
        },
        .err => return a.leaf(&a.var_id, .@"var"),
        .unit => return a.leaf(&a.cross_id, .cross),
        .func => return a.leaf(&a.closure_id, .closure),
        .empty_record => return a.structural(.record, 0, &.{}),
        .tuple => {
            var kids: std.ArrayList(Kid) = .empty;
            defer kids.deinit(a.gpa);
            for (view.range(t.lhs), 0..) |w, k| {
                a.term_tests += 1;
                try kids.append(a.gpa, .{ .step = try Step.index(a.account, @intCast(k)), .id = try ofPlanTerm(a, view, @fromBackingInt(w), env) });
            }
            return a.structural(.tuple, @intCast(kids.items.len), kids.items);
        },
        .record => {
            var kids: std.ArrayList(Kid) = .empty;
            defer kids.deinit(a.gpa);
            const words = view.range(t.lhs);
            var i: usize = 0;
            while (i + 1 < words.len) : (i += 2) {
                a.term_tests += 1;
                const name = view.symbol(@fromBackingInt(words[i]));
                try kids.append(a.gpa, .{ .step = try Step.field(a.account, a.rank(name)), .id = try ofPlanTerm(a, view, @fromBackingInt(words[i + 1]), env) });
            }
            const ext = a.recordKids(try ofPlanTerm(a, view, @fromBackingInt(t.rhs), env));
            for (ext orelse &.{}) |ek| if (ek.step.kind == .field) try kids.append(a.gpa, ek);
            @TypeOf(a.*).sortKids(kids.items);
            if (ext == null or (ext.?.len != 0 and ext.?[ext.?.len - 1].step.isRow())) {
                a.term_reserves += 1;
                try kids.append(a.gpa, .{ .step = try a.places.rowOf(a.gpa, a.account, kids.items), .id = try a.leaf(&a.var_id, .@"var") });
            }
            return a.structural(.record, 0, kids.items);
        },
        .app, .alias => {
            const ref = view.typeRef(@fromBackingInt(t.lhs)) orelse return a.leaf(&a.var_id, .@"var");
            const id = a.in.types.find(a.in.graph.?, ref.package, view.symbol(ref.module), view.symbol(ref.name));
            if (id == .none) return a.leaf(&a.var_id, .@"var");
            const words = view.range(t.rhs);
            const args = try a.gpa.alloc(u32, words.len);
            defer a.gpa.free(args);
            for (words, args) |w, *x| x.* = try ofPlanTerm(a, view, @fromBackingInt(w), env);
            return applied(a, id, args);
        },
    }
}
