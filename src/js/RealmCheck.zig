//! Kept-code raw global checks and EntryHost proof over inferred typed summaries,
//! followed by a breadth-first
//! explanation in the entry's existing execution projection. No second native
//! shape graph and no source sidecar is involved.
const std = @import("std");
const Graph = @import("../resolve/Graph.zig");
const Reach = @import("Reach.zig");
const Operations = @import("../native/Operations.zig");
const Bir = @import("../bir/Bir.zig");
const Dispatch = @import("../check/Dispatch.zig");
const JsIntrinsic = @import("JsIntrinsic.zig");
const none = std.math.maxInt(u32);

const Realm = @import("../entry/Plan.zig").Realm;
const WorkerGlobals = @import("WorkerGlobals.zig");
const Minify = @import("Minify.zig");

/// Names the emitter itself defines on a worker's global object before user
/// code runs (`Emit.workerBootstrap`), so they are there in every worker
/// realm though no IDL declares them.
const beni_owned = std.StaticStringMap(void).initComptime(.{
    .{"__beniWorkerFingerprint"},
});

/// The bit of `realm` in `WorkerGlobals.table`, or 0 for a realm that is not
/// a browser worker.
fn workerBit(realm: Realm) u8 {
    return switch (realm) {
        .dedicatedWorker => WorkerGlobals.dedicated,
        .sharedWorker => WorkerGlobals.shared,
        .serviceWorker => WorkerGlobals.service,
        else => 0,
    };
}

/// Whether `realm` is a browser worker's.
pub fn isWorker(realm: Realm) bool {
    return workerBit(realm) != 0;
}

/// Whether `name` is on the global object of the worker realm `realm`
/// (`workers.md` §4, *The worker global allow-list*). False for every realm
/// that is not a browser worker. A release build of a worker writes only
/// these names bare (`Print.bareName`).
pub fn onWorkerGlobal(name: []const u8, realm: Realm) bool {
    const bit = workerBit(realm);
    if (bit == 0) return false;
    if (beni_owned.has(name)) return true;
    return (WorkerGlobals.table.get(name) orelse 0) & bit != 0;
}

/// What a worker build makes of a global name a kept body reads.
const Verdict = enum {
    available,
    /// Not on the realm's global object: `worker_realm_violation`.
    absent,
    /// `Function` or `eval`: code the check cannot see, refused with
    /// `worker_realm_violation` (`workers-api.md` §5).
    dynamic_code,
    /// A module worker has no `importScripts`:
    /// `module_worker_import_scripts` (`workers.md` §6).
    import_scripts,
    /// `setTimeout` or `setInterval` not called at once with a first
    /// argument that is provably a function: a string there is code the
    /// check cannot see (`workers.md` §4, *Sibling scopes and timers*).
    code_string,
};

fn classify(name: []const u8, realm: Realm) Verdict {
    if (std.mem.eql(u8, name, "importScripts")) return .import_scripts;
    if (std.mem.eql(u8, name, "Function") or std.mem.eql(u8, name, "eval")) return .dynamic_code;
    return if (onWorkerGlobal(name, realm)) .available else .absent;
}

/// A timer evaluates a string first argument as code.
fn isTimer(name: []const u8) bool {
    return std.mem.eql(u8, name, "setTimeout") or std.mem.eql(u8, name, "setInterval");
}

/// Whether `list`, a `Js` call's argument list, is a list literal whose
/// first element is provably a function (`workers.md` §4, *Sibling scopes
/// and timers*, amended 2026-11-07): `Js.method …`, or `Js.from x` — or a
/// call of a declaration whose whole body is `Js.from` of its one
/// parameter, given `x` — where `x` is a lambda, a top-level value declared
/// with parameters or as a lambda, or a `let` local declared so
/// (`functions` marks those locals). Anything else — a string, a
/// parameter, a call that returns a `Value` — is not proved.
fn firstIsFunction(e: anytype, m: Graph.Index, b: *const Bir, list: Bir.Inst.Index, functions: *const std.DynamicBitSetUnmanaged) bool {
    if (list.int() >= b.insts.len or b.instTag(list) != .list) return false;
    const elements = b.extraSlice(Bir.inlineRange(b.instData(list)), Bir.Inst.Index);
    if (elements.len == 0 or b.instTag(elements[0]) != .call) return false;
    const call = b.instData(elements[0]);
    const callee: Bir.Inst.Index = @fromBackingInt(@intCast(call.lhs));
    const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(call.rhs))), Bir.Inst.Index);
    if (JsIntrinsic.of(e.graph(), e.session.resolution.interfaces, b, callee, &e.session.interner)) |which| {
        if (which == .method) return true;
        if (which != .from or args.len != 1) return false;
    } else {
        const owner, const decl = declOf(e, m, b, callee) orelse return false;
        if (args.len != 1 or !isFromWrapper(e, owner, decl)) return false;
    }
    const value = args[0];
    return switch (b.instTag(value)) {
        .lambda => true,
        .local => b.instData(value).lhs < functions.bit_length and functions.isSet(b.instData(value).lhs),
        .top, .ext_value => if (declOf(e, m, b, value)) |found| declIsFunction(e.bir(found[0]), found[1]) else false,
        else => false,
    };
}

/// The module and declaration a `top` or `ext_value` reference in `m`'s
/// body `b` names.
fn declOf(e: anytype, m: Graph.Index, b: *const Bir, inst: Bir.Inst.Index) ?struct { Graph.Index, u32 } {
    if (inst.int() >= b.insts.len) return null;
    const data = b.instData(inst);
    switch (b.instTag(inst)) {
        .top => return .{ m, data.lhs },
        .ext_value => {
            if (data.lhs >= e.session.resolution.provenance.len) return null;
            const decl = e.session.resolution.provenance[data.lhs].valueDecl(data.rhs) orelse return null;
            return .{ @fromBackingInt(@intCast(data.lhs)), decl.int() };
        },
        else => return null,
    }
}

/// A declaration of one parameter whose whole body is `Js.from` of it, such
/// as a platform's `host value = Js.from value`: its result is its argument.
fn isFromWrapper(e: anytype, m: Graph.Index, index: u32) bool {
    const b = e.bir(m);
    if (index >= b.decls.len) return false;
    const d = b.decls[index];
    if (d.kind != .value or d.params != 1) return false;
    const body = d.body.unwrap() orelse return false;
    if (body.int() >= b.insts.len or b.instTag(body) != .call) return false;
    const call = b.instData(body);
    if (JsIntrinsic.of(e.graph(), e.session.resolution.interfaces, b, @fromBackingInt(@intCast(call.lhs)), &e.session.interner) != .from) return false;
    const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(call.rhs))), Bir.Inst.Index);
    if (args.len != 1 or b.instTag(args[0]) != .local) return false;
    const local = b.instData(args[0]).lhs;
    // Directly in the body, with no lambda between, a parameter local is
    // the declaration's own, and it has one.
    return local < b.locals.len and b.locals[local].kind == .param;
}

/// A top-level value declared with parameters, a `foreign` whose
/// annotation is a function type (check 4 counts its export's parameters),
/// or a value whose whole definition is a lambda.
fn declIsFunction(b: *const Bir, index: u32) bool {
    if (index >= b.decls.len) return false;
    const d = b.decls[index];
    if (d.kind != .value and d.kind != .foreign_value) return false;
    if (d.params > 0) return true;
    const body = d.body.unwrap() orelse return false;
    return body.int() < b.insts.len and b.instTag(body) == .lambda;
}

/// A kept body's first unproved access. Unknown names and escaping receiver
/// handles are refused rather than followed through an alias or value graph.
fn globalName(e: anytype, b: *const Bir, inst: Bir.Inst.Index) ?[]const u8 {
    if (b.instTag(inst) != .call) return null;
    const d = b.instData(inst);
    if (JsIntrinsic.of(e.graph(), e.session.resolution.interfaces, b, @fromBackingInt(@intCast(d.lhs)), &e.session.interner) != .global) return null;
    const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
    return if (args.len == 1 and b.instTag(args[0]) == .string) b.bytes(args[0]) else null;
}

const Receiver = enum { globalThis, self, location, navigator };

/// Only literal root/member chains; aliases are deliberately not followed.
fn receiver(e: anytype, b: *const Bir, at: Bir.Inst.Index) ?Receiver {
    var current = at;
    var result: ?Receiver = null;
    while (current.int() < b.insts.len and b.instTag(current) == .call) {
        if (globalName(e, b, current)) |name| {
            const root = std.meta.stringToEnum(Receiver, name) orelse return null;
            return if (result) |r| if (root == .globalThis or root == .self) r else null else root;
        }
        const d = b.instData(current);
        if (JsIntrinsic.of(e.graph(), e.session.resolution.interfaces, b, @fromBackingInt(@intCast(d.lhs)), &e.session.interner) != .get) return null;
        const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
        if (args.len != 2 or b.instTag(args[1]) != .string) return null;
        const member = std.meta.stringToEnum(Receiver, b.bytes(args[1])) orelse return null;
        if (result == null) result = member else if (member != .globalThis and member != .self) return null;
        current = args[0];
    }
    return null;
}

// WorkerLocation and WorkerNavigator/mixin members from the pinned Webref IDL.
const location_reads = std.StaticStringMap(void).initComptime(.{
    .{"href"}, .{"origin"},   .{"protocol"}, .{"host"}, .{"hostname"},
    .{"port"}, .{"pathname"}, .{"search"},   .{"hash"}, .{"toString"},
});
const navigator_reads = std.StaticStringMap(void).initComptime(.{
    .{"appCodeName"},        .{"appName"},              .{"appVersion"},    .{"platform"},
    .{"product"},            .{"userAgent"},            .{"language"},      .{"languages"},
    .{"onLine"},             .{"hardwareConcurrency"},  .{"connection"},    .{"mediaCapabilities"},
    .{"permissions"},        .{"serviceWorker"},        .{"storage"},       .{"storageBuckets"},
    .{"crossOriginStorage"}, .{"globalPrivacyControl"}, .{"userAgentData"}, .{"usb"},
    .{"locks"},              .{"gpu"},                  .{"ml"},
});

fn memberAllowed(kind: Receiver, member: []const u8, call: bool, realm: Realm) bool {
    return switch (kind) {
        .globalThis, .self => classify(member, realm) == .available and (!call or std.meta.stringToEnum(Receiver, member) == null),
        .location => if (call) std.mem.eql(u8, member, "toString") else location_reads.has(member),
        .navigator => blk: {
            if (std.mem.eql(u8, member, "setAppBadge") or std.mem.eql(u8, member, "clearAppBadge")) break :blk true;
            if (call) break :blk false;
            if (std.mem.eql(u8, member, "serial")) break :blk realm == .dedicatedWorker;
            if (std.mem.eql(u8, member, "hid")) break :blk realm != .sharedWorker;
            break :blk navigator_reads.has(member);
        },
    };
}

/// The `Js.global "N"` calls under `root` that are existence probes
/// (`workers.md` §4, *Existence probes*): each is the whole value of a
/// local, N is absent from the realm, and every read of the local is the
/// subject of `Js.isUndefined` or of `Js.typeIs` with a literal type other
/// than `"undefined"`, or lies in the arm such a probe proves N present —
/// `False` for the first, `True` for the second. Such a local is read only
/// where N exists, so it cannot throw. Marked in `probed`.
fn markProbes(e: anytype, b: *const Bir, root: Bir.Inst.Index, probed: *std.DynamicBitSetUnmanaged) std.mem.Allocator.Error!void {
    const interner = &e.session.interner;
    const interfaces = e.session.resolution.interfaces;
    const realm = e.options.platform.entry_host;
    const Candidate = struct { local: u32, call: Bir.Inst.Index };
    var candidates: std.ArrayList(Candidate) = .empty;
    var reads: std.ArrayList(Bir.Inst.Index) = .empty;
    var cases: std.ArrayList(Bir.Inst.Index) = .empty;
    var todo: std.ArrayList(Bir.Inst.Index) = .empty;
    try todo.append(e.scratch, root);
    while (todo.pop()) |inst| {
        if (inst.int() >= b.insts.len) continue;
        switch (b.instTag(inst)) {
            .local => try reads.append(e.scratch, inst),
            .case => try cases.append(e.scratch, inst),
            .let_def => {
                const value: Bir.Inst.Index = @fromBackingInt(@intCast(b.instData(inst).rhs));
                const def = b.extraData(@fromBackingInt(@intCast(b.instData(inst).lhs)), Bir.LetDef);
                if (def.params_start == def.params_end and value.int() < b.insts.len) if (globalName(e, b, value)) |name| {
                    if (std.meta.stringToEnum(Receiver, name) == null and classify(name, realm) == .absent) try candidates.append(e.scratch, .{ .local = def.local, .call = value });
                };
            },
            else => {},
        }
        try b.operands(e.scratch, inst, &todo);
    }
    if (candidates.items.len == 0) return;
    var allowed = try std.DynamicBitSetUnmanaged.initEmpty(e.scratch, b.insts.len);
    for (candidates.items) |candidate| {
        allowed.unsetAll();
        for (cases.items) |case| {
            const scrutinee: Bir.Inst.Index = @fromBackingInt(@intCast(b.instData(case).lhs));
            if (scrutinee.int() >= b.insts.len or b.instTag(scrutinee) != .call) continue;
            const which = JsIntrinsic.of(e.graph(), interfaces, b, @fromBackingInt(@intCast(b.instData(scrutinee).lhs)), interner) orelse continue;
            const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(b.instData(scrutinee).rhs))), Bir.Inst.Index);
            if (args.len == 0 or b.instTag(args[0]) != .local or b.instData(args[0]).lhs != candidate.local) continue;
            const present: bool = switch (which) {
                .isUndefined => if (args.len == 1) false else continue,
                .typeIs => if (args.len == 2 and b.instTag(args[1]) == .string and !std.mem.eql(u8, b.bytes(args[1]), "undefined")) true else continue,
                else => continue,
            };
            allowed.set(args[0].int());
            const arm = JsIntrinsic.armOf(e.graph(), interfaces, b, case, interner, present) orelse continue;
            try todo.append(e.scratch, @fromBackingInt(@intCast(b.instData(arm).rhs)));
            while (todo.pop()) |inst| {
                if (inst.int() >= b.insts.len) continue;
                allowed.set(inst.int());
                try b.operands(e.scratch, inst, &todo);
            }
        }
        const guarded = for (reads.items) |read| {
            if (b.instData(read).lhs == candidate.local and !allowed.isSet(read.int())) break false;
        } else true;
        if (guarded) probed.set(candidate.call.int());
    }
}

fn pageGlobal(e: anytype, m: Graph.Index, index: u32, seen: *std.DynamicBitSetUnmanaged, probed: *std.DynamicBitSetUnmanaged, verdict: *Verdict) std.mem.Allocator.Error!?[]const u8 {
    verdict.* = .absent;
    const b = e.bir(m);
    const root = b.decls[index].body.unwrap() orelse return null;
    const interner = &e.session.interner;
    const interfaces = e.session.resolution.interfaces;
    if (e.options.platform.entry_host != .unknown) try markProbes(e, b, root, probed);
    var todo: std.ArrayList(Bir.Inst.Index) = .empty;
    // The `let` locals declared with parameters: functions, whatever they do.
    var functions = try std.DynamicBitSetUnmanaged.initEmpty(e.scratch, b.locals.len);
    if (e.options.platform.entry_host != .unknown) {
        try todo.append(e.scratch, root);
        while (todo.pop()) |inst| {
            if (inst.int() >= b.insts.len) continue;
            if (b.instTag(inst) == .let_def) {
                const def = b.extraData(@fromBackingInt(@intCast(b.instData(inst).lhs)), Bir.LetDef);
                const value: Bir.Inst.Index = @fromBackingInt(@intCast(b.instData(inst).rhs));
                const lambda = value.int() < b.insts.len and b.instTag(value) == .lambda;
                if ((def.params_start != def.params_end or lambda) and def.local < functions.bit_length) functions.set(def.local);
            }
            try b.operands(e.scratch, inst, &todo);
        }
    }
    try todo.append(e.scratch, root);
    while (todo.pop()) |inst| {
        if (inst.int() >= b.insts.len) continue;
        if (seen.isSet(inst.int())) continue;
        seen.set(inst.int());
        const data = b.instData(inst);
        if (b.instTag(inst) == .case) {
            if (JsIntrinsic.droppedArm(e.graph(), interfaces, b, inst, interner, e.options.release, e.options.test_hooks, JsIntrinsic.entryWindow(e.options.platform.entry_host, e.options.library))) |dropped| {
                for (b.extraSlice(b.subRange(@fromBackingInt(@intCast(data.rhs))), Bir.Inst.Index)) |branch| {
                    if (branch != dropped) try todo.append(e.scratch, @fromBackingInt(@intCast(b.instData(branch).rhs)));
                }
                continue;
            }
        }
        if (e.options.platform.entry_host == .unknown) {
            if (JsIntrinsic.of(e.graph(), interfaces, b, inst, interner) == .entryWindow) return "entryWindow";
            try b.operands(e.scratch, inst, &todo);
            continue;
        }
        if (b.instTag(inst) == .ext_value and JsIntrinsic.of(e.graph(), interfaces, b, inst, interner) == .global) return "(computed)";
        if (b.instTag(inst) == .call) {
            const which = JsIntrinsic.of(e.graph(), interfaces, b, @fromBackingInt(@intCast(data.lhs)), interner);
            const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(data.rhs))), Bir.Inst.Index);
            if (which == .global) {
                if (probed.isSet(inst.int())) continue;
                const name = globalName(e, b, inst) orelse return "(computed)";
                if (std.meta.stringToEnum(Receiver, name) != null) return try std.fmt.allocPrint(e.scratch, "{s} (escaping receiver)", .{name});
                verdict.* = classify(name, e.options.platform.entry_host);
                if (verdict.* != .available) return name;
                // A timer passes only as the callee of a `Js.apply` proved
                // below, which marks it in `probed` before reaching it.
                if (isTimer(name)) {
                    verdict.* = .code_string;
                    return name;
                }
                continue;
            }
            // `Js.apply (Js.global "setTimeout") [ f, … ]` with `f` provably
            // a function: the timer is called at once and runs no string.
            if (which == .apply and args.len == 2) if (globalName(e, b, args[0])) |name| {
                if (isTimer(name) and firstIsFunction(e, m, b, args[1], &functions)) probed.set(args[0].int());
            };
            // Existing direct probes of absent globals remain runtime probes;
            // the four restricted receivers cannot be passed even to a probe.
            if (which == .isUndefined and args.len == 1) if (globalName(e, b, args[0])) |name| {
                if (std.meta.stringToEnum(Receiver, name) == null) continue;
            };
            if ((which == .get or which == .call or which == .set) and args.len >= 2) {
                if (receiver(e, b, args[0])) |kind| {
                    if (which == .set) return try std.fmt.allocPrint(e.scratch, "{s} (receiver write)", .{@tagName(kind)});
                    if (b.instTag(args[1]) != .string) return "(computed member)";
                    const member = b.bytes(args[1]);
                    if (!memberAllowed(kind, member, which == .call, e.options.platform.entry_host)) {
                        if (kind == .globalThis or kind == .self) verdict.* = switch (classify(member, e.options.platform.entry_host)) {
                            .available => .absent,
                            else => |v| v,
                        };
                        return try std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ @tagName(kind), member });
                    }
                    if ((kind == .globalThis or kind == .self) and isTimer(member) and !(which == .call and args.len == 3 and firstIsFunction(e, m, b, args[2], &functions))) {
                        verdict.* = .code_string;
                        return try std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ @tagName(kind), member });
                    }
                    if (receiver(e, b, inst)) |escaping| return try std.fmt.allocPrint(e.scratch, "{s} (escaping receiver)", .{@tagName(escaping)});
                    // The checked receiver chain consists only of literal reads.
                    // Do not revisit its global as an escaping standalone value.
                    for (args[2..]) |arg| try todo.append(e.scratch, arg);
                    continue;
                }
            }
        }
        try b.operands(e.scratch, inst, &todo);
    }
    return null;
}

/// How a refusal names the code at fault (`boundary.md` §9.1, *The name a
/// refusal gives*): the last declaration on the path from the entry that a
/// program can name, and a closing sentence that names the declaration at
/// fault when that is another one, else nothing.
const Culprit = struct { name: []const u8, note: []const u8 };

fn culprit(e: anytype, entry: Reach.Node, m: Graph.Index, decl: u32) std.mem.Allocator.Error!Culprit {
    const own = try declName(e, m, decl);
    const named = try lastNamed(e, entry, m, decl) orelse return .{ .name = own, .note = "" };
    if (named.module == m and named.index == decl) return .{ .name = own, .note = "" };
    return .{
        .name = try declName(e, named.module, named.index),
        .note = try std.fmt.allocPrint(e.scratch, "\n\nThe access is in `{s}`, which is private to {s}.", .{ own, if (e.graph().modulePackage(m) == .core) "core" else "the platform" }),
    };
}

fn declName(e: anytype, m: Graph.Index, decl: u32) std.mem.Allocator.Error![]const u8 {
    const b = e.bir(m);
    return std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ e.session.interner.slice(e.graph().moduleName(m)), e.session.interner.slice(b.symbol(b.decls[decl].name)) });
}

fn canName(e: anytype, m: Graph.Index, decl: u32) bool {
    const b = e.bir(m);
    return e.graph().programCanName(&e.session.interner, m, b.symbol(b.decls[decl].name), b.decls[decl].is_pub);
}

/// The last declaration a program can name on a shortest path from the entry
/// to `decl` of `m`, over the edges and the survivors of this entry; from the
/// entry's runtime when the entry itself does not reach it. Shortest is the
/// fewest edges, and of two such paths the first in edge order, which is
/// input-derived. Null when no path passes such a declaration, as a path from
/// a private runtime may. Only a refusal asks.
fn lastNamed(e: anytype, entry: Reach.Node, m: Graph.Index, decl: u32) std.mem.Allocator.Error!?Reach.Node {
    if (canName(e, m, decl)) return .{ .module = m, .kind = .decl, .index = decl };
    const Frame = struct { node: Reach.Node, named: ?Reach.Node };
    const runtime = e.worker_runtime orelse e.session.entry_plan.runtime();
    const roots = [_]?Reach.Node{ entry, if (runtime) |r| .{ .module = r.module, .kind = .decl, .index = r.decl } else null };
    for (roots) |maybe| {
        const root = maybe orelse continue;
        var queue: std.ArrayList(Frame) = .empty;
        var seen: std.AutoHashMapUnmanaged(Reach.Node, void) = .empty;
        for ([_]Reach.Kind{ .decl, .twin }) |kind| {
            const node: Reach.Node = .{ .module = root.module, .kind = kind, .index = root.index };
            try seen.put(e.scratch, node, {});
            try queue.append(e.scratch, .{ .node = node, .named = null });
        }
        var cursor: usize = 0;
        while (cursor < queue.items.len) : (cursor += 1) {
            const node = queue.items[cursor].node;
            var named = queue.items[cursor].named;
            if (node.kind == .decl or node.kind == .twin) {
                if (node.module == m and node.index == decl) return named;
                if (canName(e, node.module, node.index)) named = .{ .module = node.module, .kind = .decl, .index = node.index };
            }
            if (node.module.int() >= e.edges.len) continue;
            const edges = e.edges[node.module.int()];
            for (edges.targets(node)) |edge| {
                const target = edge.node;
                if (target.kind == .decl and !e.live.decl(target.module, target.index)) continue;
                if (target.kind == .twin and !e.live.twin(target.module, target.index)) continue;
                if (edges.blocker(e.live.modules, edge.chain) != null) continue;
                const mark = try seen.getOrPut(e.scratch, target);
                if (mark.found_existing) continue;
                try queue.append(e.scratch, .{ .node = target, .named = named });
            }
        }
    }
    return null;
}

/// The closing sentence of a refusal of a kept sibling file: the last
/// declaration a program can name on the path to the `foreign` whose export
/// holds what is refused. That is the first of `names`, the kept ones of
/// `decls`, which kept alone still shows the read or import at `offset`, or a
/// file that cannot be read when `offset` is null. Empty when none does: no
/// sentence is better than one that names another function.
fn reachedThrough(e: anytype, entry: Reach.Node, m: Graph.Index, bytes: []const u8, names: []const []const u8, decls: []const u32, offset: ?u32) std.mem.Allocator.Error![]const u8 {
    const at = for (0..names.len) |i| {
        const found = try Minify.globalReads(e.scratch, bytes, names[i..][0..1]) orelse {
            if (offset == null) break i;
            continue;
        };
        const wanted = offset orelse continue;
        if (found.import == wanted) break i;
        const reads_it = for (found.reads) |read| {
            if (read.offset == wanted) break true;
        } else false;
        if (reads_it) break i;
    } else return "";
    const named = try lastNamed(e, entry, m, decls[at]) orelse return "";
    return std.fmt.allocPrint(e.scratch, "\n\nThe program reaches it through `{s}`.", .{try declName(e, named.module, named.index)});
}

/// Check retained access in worker entries, or a retained selector in an
/// unknown entry. Window/node entries and libraries have no raw-global check.
fn refusePageGlobals(e: anytype, module: Graph.Index, decl: u32) std.mem.Allocator.Error!bool {
    for (0..e.graph().count()) |mi| {
        const m: Graph.Index = @fromBackingInt(@intCast(mi));
        // One entry context: shared instruction subtrees need checking only once.
        var seen = try std.DynamicBitSetUnmanaged.initEmpty(e.scratch, e.bir(m).insts.len);
        var probed = try std.DynamicBitSetUnmanaged.initEmpty(e.scratch, e.bir(m).insts.len);
        for (0..e.bir(m).decls.len) |di| {
            if (!e.live.decl(m, di) and !e.live.twin(m, di)) continue;
            var verdict: Verdict = .absent;
            const global = try pageGlobal(e, m, @intCast(di), &seen, &probed, &verdict) orelse continue;
            const realm = @tagName(e.options.platform.entry_host);
            if (e.options.platform.entry_host == .unknown) {
                try e.report(.worker_realm_violation, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "`Js.entryWindow` needs a known entry realm. Declare `entryHost` for this platform; an entry cannot use the library fallback.", .{});
                return true;
            }
            const at = try culprit(e, .{ .module = module, .kind = .decl, .index = decl }, m, @intCast(di));
            switch (verdict) {
                .available, .absent => try e.report(.worker_realm_violation, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "`{s}` uses JavaScript access `{s}`, which is not proved available in entry realm `{s}`.{s}", .{ at.name, global, realm, at.note }),
                .dynamic_code => try e.report(.worker_realm_violation, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "`{s}` uses JavaScript access `{s}`, which runs code the realm check cannot see. Dynamic code is refused in entry realm `{s}`.{s}", .{ at.name, global, realm, at.note }),
                .code_string => try e.report(.worker_realm_violation, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "`{s}` uses `{s}` without a first argument that is provably a function. A string there runs code the realm check cannot see. Dynamic code is refused in entry realm `{s}`.{s}", .{ at.name, global, realm, at.note }),
                .import_scripts => try e.report(.module_worker_import_scripts, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "`{s}` uses JavaScript access `{s}`. A module worker has no `importScripts`, so entry realm `{s}` would throw `TypeError`. Use an ordinary static import.{s}", .{ at.name, global, realm, at.note }),
            }
            return true;
        }
    }
    return false;
}

/// What a worker build reads of a kept `foreign`'s sibling: the same rule as
/// kept beni code, applied to the names the file's surviving code reads
/// that no scope around the read binds (`Minify.globalReads`). Check 3
/// (`boundary.md` §4) already refuses a name the file binds nowhere and
/// finds among no standard globals; this reading has scopes, so it also
/// sees a host's name read free in one function and bound in another, a
/// read through `globalThis`, `Function`, a reference inside a template
/// substitution, and a timer that may be handed a string of code.
fn refuseSiblings(e: anytype, entry: Reach.Node) std.mem.Allocator.Error!bool {
    const realm = e.options.platform.entry_host;
    for (0..e.graph().count()) |mi| {
        const m: Graph.Index = @fromBackingInt(@intCast(mi));
        const b = e.bir(m);
        var keep: std.ArrayList([]const u8) = .empty;
        var keep_decls: std.ArrayList(u32) = .empty;
        for (b.decls, 0..) |d, di| {
            if (d.kind != .foreign_value or !e.live.decl(m, di)) continue;
            const name = e.session.interner.slice(b.symbol(d.name));
            // A generated native binding's realm set is its binding metadata,
            // which `check`'s native pass proves (§4, *Generated bindings*).
            if (e.graph().modulePackage(m) == .core and Operations.lookup(e.session.interner.slice(e.graph().moduleName(m)), name) != null) continue;
            try keep.append(e.scratch, name);
            try keep_decls.append(e.scratch, @intCast(di));
        }
        if (keep.items.len == 0) continue;
        const path = try e.siblingPath(e.session.store.path(e.graph().moduleFile(m)));
        // A missing sibling is check 2's to report.
        const bytes = e.readAsset(path) orelse continue;
        const found = try Minify.globalReads(e.scratch, bytes, keep.items) orelse {
            try e.reportInFile(.worker_realm_violation, @TypeOf(e.*).inSibling(path, bytes, 0, 0), "This file is kept in entry realm `{s}`, and I cannot read exactly which globals it uses, so its access is not proved available there.{s}", .{ @tagName(realm), try reachedThrough(e, entry, m, bytes, keep.items, keep_decls.items, null) });
            return true;
        };
        if (found.import) |at| {
            try e.reportInFile(.worker_realm_violation, @TypeOf(e.*).inSibling(path, bytes, at, 6), "This file is kept in entry realm `{s}` and imports a module, whose access the realm check cannot see.{s}", .{ @tagName(realm), try reachedThrough(e, entry, m, bytes, keep.items, keep_decls.items, at) });
            return true;
        }
        for (found.reads) |read| {
            if (read.code_string) {
                const timer = if (read.member) |member| try std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ read.name, member }) else read.name;
                try e.reportInFile(.worker_realm_violation, @TypeOf(e.*).inSibling(path, bytes, read.offset, read.len), "This file is kept in entry realm `{s}`, and it uses `{s}` without a first argument that is provably a function. A string there runs code the realm check cannot see. Dynamic code is refused there.{s}", .{ @tagName(realm), timer, try reachedThrough(e, entry, m, bytes, keep.items, keep_decls.items, read.offset) });
                return true;
            }
            var verdict: Verdict = .absent;
            const access: ?[]const u8 = access: {
                if (std.meta.stringToEnum(Receiver, read.name)) |kind| {
                    // `globalThis.M.bind(globalThis)` with M on the list.
                    if (read.member == null and (kind == .globalThis or kind == .self)) if (read.bound_to) |method| {
                        if (classify(method, realm) == .available and std.meta.stringToEnum(Receiver, method) == null) break :access null;
                    };
                    const member = read.member orelse break :access try std.fmt.allocPrint(e.scratch, "{s} (escaping receiver)", .{read.name});
                    if (kind == .location or kind == .navigator) {
                        if (memberAllowed(kind, member, false, realm)) break :access null;
                        break :access try std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ read.name, member });
                    }
                    if (std.meta.stringToEnum(Receiver, member)) |inner| {
                        const member2 = read.member2 orelse break :access try std.fmt.allocPrint(e.scratch, "{s}.{s} (escaping receiver)", .{ read.name, member });
                        if ((inner == .location or inner == .navigator) and memberAllowed(inner, member2, false, realm)) break :access null;
                        break :access try std.fmt.allocPrint(e.scratch, "{s}.{s}.{s}", .{ read.name, member, member2 });
                    }
                    verdict = classify(member, realm);
                    // A write of one property of the global object cannot
                    // throw; what it writes is the program's.
                    if (verdict == .available or read.probe or (read.write and verdict == .absent)) break :access null;
                    break :access try std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ read.name, member });
                }
                verdict = classify(read.name, realm);
                break :access if (verdict == .available or read.probe) null else read.name;
            };
            const text = access orelse continue;
            const at = @TypeOf(e.*).inSibling(path, bytes, read.offset, read.len);
            const through = try reachedThrough(e, entry, m, bytes, keep.items, keep_decls.items, read.offset);
            switch (verdict) {
                .available, .absent => try e.reportInFile(.worker_realm_violation, at, "This file is kept in entry realm `{s}`, and it uses JavaScript access `{s}`, which is not proved available there.{s}", .{ @tagName(realm), text, through }),
                .dynamic_code, .code_string => try e.reportInFile(.worker_realm_violation, at, "This file is kept in entry realm `{s}`, and it uses JavaScript access `{s}`, which runs code the realm check cannot see. Dynamic code is refused there.{s}", .{ @tagName(realm), text, through }),
                .import_scripts => try e.reportInFile(.module_worker_import_scripts, at, "This file is kept in entry realm `{s}`, and it uses JavaScript access `{s}`. A module worker has no `importScripts`, so it would throw `TypeError`. Use an ordinary static import.{s}", .{ @tagName(realm), text, through }),
            }
            return true;
        }
    }
    return false;
}

pub fn check(e: anytype, module: Graph.Index, decl: u32) std.mem.Allocator.Error!void {
    if (e.options.library) return;
    const realm = e.options.platform.entry_host;
    if ((realm == .dedicatedWorker or realm == .sharedWorker or realm == .serviceWorker or realm == .unknown) and try refusePageGlobals(e, module, decl)) return;
    if ((realm == .dedicatedWorker or realm == .sharedWorker or realm == .serviceWorker) and try refuseSiblings(e, .{ .module = module, .kind = .decl, .index = decl })) return;
    if (!e.graph().has_native_bindings) return;
    const forbidden = Operations.bit(realm);
    const root_mask = e.session.checked.dispatch[module.int()].effectDecl(decl);
    var roots: std.ArrayList(Reach.Node) = .empty;
    if ((root_mask.realms | root_mask.eval_realms) & forbidden != 0) {
        if (e.live.decl(module, decl)) try roots.append(e.scratch, .{ .module = module, .index = decl, .kind = .decl });
        if (e.live.twin(module, decl)) try roots.append(e.scratch, .{ .module = module, .index = decl, .kind = .twin });
    }
    if (e.worker_runtime orelse e.session.entry_plan.runtime()) |runtime| {
        const mask = e.session.checked.dispatch[runtime.module.int()].effectDecl(runtime.decl);
        if ((mask.realms | mask.eval_realms) & forbidden != 0) try roots.append(e.scratch, .{ .module = runtime.module, .index = runtime.decl, .kind = .decl });
    }
    // Initializers that this projection actually evaluates are roots as well.
    for (e.session.checked.dispatch, 0..) |table, mi| {
        const m: Graph.Index = @fromBackingInt(@intCast(mi));
        for (table.effect_decls, 0..) |effect, di| {
            if (effect.eval_realms & forbidden == 0 or (!e.live.decl(m, di) and !e.live.twin(m, di))) continue;
            if (m == module and di == decl) continue;
            try roots.append(e.scratch, .{ .module = m, .index = @intCast(di), .kind = .decl });
        }
    }
    if (roots.items.len == 0) return;
    const native_reachable = for (0..e.graph().count()) |mi| {
        const m: Graph.Index = @fromBackingInt(@intCast(mi));
        if (e.graph().modulePackage(m) != .core) continue;
        const b = e.bir(m);
        for (b.decls, 0..) |d, di| {
            if ((!e.live.decl(m, di) and !e.live.twin(m, di))) continue;
            const op = Operations.lookup(e.session.interner.slice(e.graph().moduleName(m)), e.session.interner.slice(b.symbol(d.name))) orelse continue;
            if (op.allowed & forbidden != forbidden) break;
        } else continue;
        break true;
    } else false;
    if (!native_reachable) return;
    const Frame = struct { node: Reach.Node, parent: u32 };
    var queue: std.ArrayList(Frame) = .empty;
    // Sparse here: diagnostic-only nodes include derived rows as well as values.
    var seen: std.AutoHashMapUnmanaged(Reach.Node, void) = .empty;
    for (roots.items) |root| {
        const mark = try seen.getOrPut(e.scratch, root);
        if (mark.found_existing) continue;
        try queue.append(e.scratch, .{ .node = root, .parent = none });
    }
    var cursor: u32 = 0;
    while (cursor < queue.items.len) : (cursor += 1) {
        const node = queue.items[cursor].node;
        if ((node.kind == .decl or node.kind == .twin) and e.graph().modulePackage(node.module) == .core) {
            const b = e.bir(node.module);
            const name = e.session.interner.slice(b.symbol(b.decls[node.index].name));
            if (Operations.lookup(e.session.interner.slice(e.graph().moduleName(node.module)), name)) |operation| {
                if (operation.allowed & forbidden != forbidden) {
                    var path: std.ArrayList(u32) = .empty;
                    var at = cursor;
                    while (at != none) : (at = queue.items[at].parent) try path.append(e.scratch, at);
                    var chain: std.ArrayList(u8) = .empty;
                    var i = path.items.len;
                    while (i > 0) {
                        i -= 1;
                        const step = queue.items[path.items[i]].node;
                        if (chain.items.len != 0) try chain.appendSlice(e.scratch, " → ");
                        const step_name = if (step.kind == .decl or step.kind == .twin) e.session.interner.slice(e.bir(step.module).symbol(e.bir(step.module).decls[step.index].name)) else "<evidence>";
                        try chain.print(e.scratch, "{s}.{s}", .{ e.session.interner.slice(e.graph().moduleName(step.module)), step_name });
                    }
                    var allowed: std.ArrayList(u8) = .empty;
                    inline for (@typeInfo(@import("../entry/Plan.zig").Realm).@"enum".field_names, @typeInfo(@import("../entry/Plan.zig").Realm).@"enum".field_values) |field_name, field_value| {
                        if (operation.allowed & (@as(u8, 1) << @intCast(field_value)) != 0) {
                            if (allowed.items.len != 0) try allowed.appendSlice(e.scratch, ", ");
                            try allowed.appendSlice(e.scratch, field_name);
                        }
                    }
                    if (realm == .unknown) {
                        try e.report(.worker_realm_violation, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "Native operation `{s}.{s}` requires a known entry realm. This platform chain does not declare `entryHost`. Allowed realms: {s}.\n\nShortest inferred call or evidence chain: {s}.", .{ operation.owner, operation.member, allowed.items, chain.items });
                        return;
                    }
                    try e.report(.worker_realm_violation, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "Native operation `{s}.{s}` is unavailable in entry realm `{s}`. Allowed realms: {s}.\n\nShortest inferred call or evidence chain: {s}.", .{ operation.owner, operation.member, @tagName(realm), allowed.items, chain.items });
                    return;
                }
            }
        }
        if (node.module.int() >= e.edges.len) continue;
        for (e.edges[node.module.int()].targets(node)) |edge| {
            const target = edge.node;
            if (target.kind == .decl and !e.live.decl(target.module, target.index)) continue;
            if (target.kind == .twin and !e.live.twin(target.module, target.index)) continue;
            const mark = try seen.getOrPut(e.scratch, target);
            if (mark.found_existing) continue;
            try queue.append(e.scratch, .{ .node = target, .parent = cursor });
        }
    }
    // A summary cannot lose its native terminal: keep this an explicit compiler
    // defect rather than silently treating an unexplainable obligation as proven.
    try e.report(.worker_realm_violation, e.graph().moduleFile(module), e.bir(module).decls[decl].name_token, "This entry's inferred native availability excludes realm `{s}` (mask {d}). The native call chain could not be reconstructed.", .{ @tagName(realm), root_mask.realms | root_mask.eval_realms });
}
