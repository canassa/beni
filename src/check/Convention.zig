//! One calling convention for a constrained value (docs/design/checker-v2.md
//! §12.5; `static-dispatch-spike.md` §8.1–§8.2 and §9.2 *The wide
//! form*).
//!
//! A value that takes evidence has hidden leading parameters, and four passes
//! have to agree about what they mean: `js/Lower` DEFINES the value and CALLS
//! it and REFERENCES it in value position, and `check/Cycles` decides whether
//! its initialiser RUNS at module load. Each reading is a function of this
//! file, so they cannot disagree: were each to read the declaration's
//! parameter count on its own, a zero-parameter value of function type,
//! `h = maxOf` under a `where`, could be defined `($m) => value`, called
//! `h(ev, 1, 2)` and, imported, eta-expanded over its type's arity — three
//! conventions for one value — and an evidence-only constant could count as
//! deferring though every read runs it.
//!
//! **The four conventions.** A value is
//!
//!   - `plain` — it takes no evidence. Defined, called and referenced as
//!     `backend.md` §4 and §6 always did;
//!   - `function` — it takes evidence and is a function: it has parameters,
//!     its entire body is a `lambda`, or its TYPE is a function (a
//!     zero-parameter `h = maxOf`). Defined `($m…, p1…pn) => …` with `n` its
//!     type's arity, called flat `f(ev…, args…)`, and in value position
//!     eta-expanded over `n` (A.25);
//!   - `thunk` — it takes evidence, has no parameters and its type is not a
//!     function (`blank : List a where a.eq …`). Defined `($m…) => value`, and
//!     every read is `f(ev…)`: the body RUNS at each read (A.85);
//!   - `read` — an applied function (no parameters, evidence, a function
//!     type and a body that is no `lambda`) whose evaluation can be seen: it
//!     is not pure, it makes something or it reads a value that does
//!     (`fresh`). Defined `($m…) => value` as a thunk is: a read in value
//!     position is `f(ev…)` and runs the body once, and the closure it
//!     answers is called as often as the program calls it; a call is
//!     `f(ev…)(args…)`, a read and then a call (`language.md` §6's table,
//!     amended 2026-12-31; #3429). An applied function whose evaluation
//!     cannot be seen stays `function`, called flat.
//!
//! **Where the answer comes from.** The checker computes it once per
//! declaration with `of` and stores it in `Dispatch.DeclInfo.convention`
//! beside `requirements` and `value_arity` (§13.1); `ofDecl` reads it back.
//! An IMPORTED value has no `DeclInfo` here, so `ofImport` computes it with
//! the same `of` from the three facts its interface publishes, the requirement
//! count, the type's arity and `Interface.Scheme.fresh_read`. That is the
//! same answer the exporter stored, because for a module that checked a
//! value's parameter count, and a
//! `lambda` body's, IS its type's arity — which is why a definition with
//! parameters and one without agree across a module boundary.
//!
//! **The wide form** is a fifth reading and lives here for the same reason:
//! whether a DERIVED function takes its evidence one parameter per entry or
//! as one array is decided by the entry count, and the definition and every
//! caller must decide it alike (`derivedEvidence`, A.87).

const std = @import("std");
const Bir = @import("../bir/Bir.zig");
const Graph = @import("../resolve/Graph.zig");
const Interface = @import("../resolve/Interface.zig");
const Dispatch = @import("Dispatch.zig");

/// The `DeclInfo.convention` column (§13.1). Its counts are not repeated in
/// it: the evidence is `DeclInfo.requirements.len` and the arity
/// `DeclInfo.value_arity`, one source each.
pub const Convention = enum(u8) {
    plain,
    function,
    thunk,
    read,
};

/// The convention of a value from what its declaration looks like: its
/// written parameter count, whether its entire body is a `lambda`, its
/// type's arity (0 for a non-function), its evidence count and `fresh`:
/// whether the evaluation of a value whose body runs at its read can be
/// seen (`Module.zig`'s `fresh`, published as `Interface.Scheme.fresh_read`).
///
/// The ONE function the question is answered by, for a declaration of this
/// module (the checker stores the answer) and for an import (`ofImport`,
/// which knows no parameters and no body and passes 0 and `false`).
pub fn of(decl_params: u32, body_is_lambda: bool, value_arity: u32, evidence: u32, fresh: bool) Convention {
    if (evidence == 0) return .plain;
    if (decl_params != 0 or body_is_lambda) return .function;
    if (value_arity != 0) return if (fresh) .read else .function;
    return .thunk;
}

/// A value as a CALLER sees it: its convention and the two counts that go
/// with it.
pub const Use = struct {
    convention: Convention,
    /// How many hidden leading parameters it takes.
    evidence: u32,
    /// Its beni arity: the parameters a `function` is defined over after
    /// its evidence. 0 for a `thunk` and for a non-function.
    arity: u32,
};

/// A declaration of THIS module, from its `DeclInfo`. The arity is the
/// written parameter count when there is one — the parameters the
/// definition really has — and the type's arity otherwise.
pub fn ofDecl(dispatch: *const Dispatch, bir: *const Bir, decl: u32) Use {
    const params: u32 = if (decl < bir.decls.len) bir.decls[decl].params else 0;
    if (decl >= dispatch.decls.len) return .{ .convention = .plain, .evidence = 0, .arity = params };
    const info = dispatch.decls[decl];
    return .{
        .convention = info.convention,
        .evidence = info.requirements.len + info.identities.len,
        .arity = if (params != 0) params else info.value_arity,
    };
}

/// A generalised `let` function binding (`Dispatch.lets[i]`,
/// checker-v2.md §8.4): only a FUNCTION binding — written
/// parameters, or a `lambda` right-hand side — ever takes evidence, so its
/// convention is `function`, over those parameters (the value restriction
/// keeps a `thunk` from arising at a `let`).
pub fn ofLet(dispatch: *const Dispatch, bir: *const Bir, i: u32) Use {
    if (i >= dispatch.lets.len) return .{ .convention = .plain, .evidence = 0, .arity = 0 };
    const inst = dispatch.lets[i].inst;
    const evidence = dispatch.lets[i].requirements.len + dispatch.lets[i].identities.len;
    const data = bir.instData(inst);
    const def = bir.extraData(@fromBackingInt(@intCast(data.lhs)), Bir.LetDef);
    var arity: u32 = @intCast(bir.extraSlice(.{ .start = def.params_start, .end = def.params_end }, Bir.Inst.Index).len);
    const rhs: Bir.Inst.Index = @fromBackingInt(@intCast(data.rhs));
    if (arity == 0 and bir.instTag(rhs) == .lambda) arity = bir.subRange(@fromBackingInt(@intCast(bir.instData(rhs).lhs))).len();
    return .{ .convention = of(arity, false, arity, evidence, false), .evidence = evidence, .arity = arity };
}

/// Whether declaration `decl`'s ENTIRE body is a `lambda` — the one place
/// the question is asked, by `Dispatch.finish` (for `of`), `Cycles` and
/// `Lower` (for `definition`). False for a declaration with no body.
pub fn bodyIsLambda(bir: *const Bir, decl: u32) bool {
    if (decl >= bir.decls.len) return false;
    const body = bir.decls[decl].body.unwrap() orelse return false;
    return bir.instTag(body) == .lambda;
}

/// `definition` of declaration `decl` of this module, from its stored
/// convention, its written parameters and `bodyIsLambda`.
pub fn definitionOf(dispatch: *const Dispatch, bir: *const Bir, decl: u32) Definition {
    const params: u32 = if (decl < bir.decls.len) bir.decls[decl].params else 0;
    return definition(ofDecl(dispatch, bir, decl).convention, params, bodyIsLambda(bir, decl));
}

/// A value of ANOTHER module, from its interface scheme: the requirement
/// count `Dispatch.extRequirementCount` gives every consumer, and the arity
/// of the scheme's body through any alias (`importArity`), and whether a read
/// of it can be seen (`importFresh`).
pub fn ofImport(interfaces: []const Interface, module: Graph.Index, value: u32) Use {
    const evidence = Dispatch.extRequirementCount(interfaces, module, value) + Dispatch.extIdentityCount(interfaces, module, value);
    const arity = importArity(interfaces, module, value);
    return .{ .convention = of(0, false, arity, evidence, importFresh(interfaces, module, value)), .evidence = evidence, .arity = arity };
}

/// Whether an imported value's scheme says that its body runs at each read
/// and that the read can be seen (`Interface.Scheme.fresh_read`).
pub fn importFresh(interfaces: []const Interface, module: Graph.Index, value: u32) bool {
    if (module.int() >= interfaces.len) return false;
    const iface = &interfaces[module.int()];
    if (value >= iface.values.len) return false;
    const index = iface.values[value].scheme;
    if (index == .none or @backingInt(index) >= iface.schemes.len) return false;
    return iface.scheme(index).fresh_read;
}

/// The beni arity of an imported value: the parameter count of its scheme's
/// body when that body is a function type, looking through `alias` terms as
/// `TypeStore.paramCount` does for the exporter's `value_arity` — so
/// `pub same : Pred a` with `type alias Pred a = a -> Bool` has arity 1 on
/// both sides of the boundary. Zero for a non-function.
pub fn importArity(interfaces: []const Interface, module: Graph.Index, value: u32) u32 {
    if (module.int() >= interfaces.len) return 0;
    const iface = &interfaces[module.int()];
    if (value >= iface.values.len) return 0;
    const index = iface.values[value].scheme;
    if (index == .none or @backingInt(index) >= iface.schemes.len) return 0;
    // Through the aliases at the root, their bodies on their rows
    // (checker-v2.md §14.2).
    const Count = struct {
        fn visit(record: *const Interface, seen: Interface.Seen) u32 {
            return if (seen.term.tag == .func) @intCast(record.range(seen.term.lhs).len) else 0;
        }
    };
    return iface.through(iface.scheme(index).body, null, iface, Count.visit);
}

// ---------------------------------------------------------------------------
// The readings
// ---------------------------------------------------------------------------

/// How `Lower.declaration` DEFINES a value with a body.
pub const Definition = enum {
    /// `const f = value;` — plain, no parameters, a body that is not a
    /// `lambda`. Evaluated once, at load.
    constant,
    /// `($m…, p1…pn) => body` over the written parameters.
    params,
    /// `($m…, x…) => e` for a body `\x… -> e`: the lambda's own parameters,
    /// which is what makes `f x = e` and `f = \x -> e` one program (§8's
    /// narrow rule in `backend.md`, and with evidence too).
    lambda,
    /// `($m…, $p1…$pn) => body($p1…$pn)`: a zero-parameter `function` whose
    /// body is not a lambda, applied to fresh parameters over its type's
    /// arity. Its evaluation cannot be seen (`read` is the other case), so
    /// the body is computed at each call, or once per evidence where
    /// `DeclInfo.memo` keeps it (`Lower.memoArrow`, `language.md` §6),
    /// and for `Cycles` it is still a VALUE (`defers`).
    applied,
    /// `($m…) => value`, its value kept per evidence.
    thunk,
    /// `($m…) => value` for the `read` convention: the read entry of an
    /// applied function whose evaluation can be seen. Each read runs the
    /// body once and answers the closure; a call reads and then calls.
    read,
};

pub fn definition(c: Convention, decl_params: u32, body_is_lambda: bool) Definition {
    if (decl_params != 0) return .params;
    if (body_is_lambda) return .lambda;
    return switch (c) {
        .plain => .constant,
        .function => .applied,
        .thunk => .thunk,
        .read => .read,
    };
}

/// Whether the value is a FUNCTION for `language.md` §7's initialisation
/// rule — the `Cycles` reading (`checker.md` §6.7). The rule is stated over
/// the SOURCE: a value written with parameters or with a `lambda` as its
/// whole body is a function and defers; every other value is a value, and
/// may not be reachable from its own initialiser, whether or not a `where`
/// gives it evidence. So `constant`, `thunk` (every read runs it)
/// and `applied` and `read` (`h = compose h g` under a `where`: the emitter
/// makes it an arrow, but the source wrote a value, and its twin without the
/// `where` is refused) all RUN: a `where` is a type annotation and must not
/// change which programs are accepted.
pub fn defers(d: Definition) bool {
    return switch (d) {
        .params, .lambda => true,
        .constant, .thunk, .applied, .read => false,
    };
}

/// How a CALL of the value passes its evidence: `flat`, `f(ev…, args…)`,
/// or `applied`, `f(ev…)(args…)` — a thunk's evidence yields the value, and
/// only then can it be applied. A thunk's type is not a function, so no
/// checked program calls one; the answer is still the one its definition
/// implies. A `read` value's call is a read and then a call of what it
/// answers (#3429).
pub const Call = enum { flat, applied };

pub fn call(c: Convention) Call {
    return switch (c) {
        .plain, .function => .flat,
        .thunk, .read => .applied,
    };
}

/// A REFERENCE in value position (spike §8.2, A.25, A.85): `null` is the
/// bare name (no evidence to bind), 0 is the evidence applied — the read
/// of a thunk or of a `read` value — and `n` the eta-expansion
/// `(p1…pn) => f(ev…, p1…pn)`.
pub fn referenceArity(u: Use) ?u32 {
    return switch (u.convention) {
        .plain => null,
        .function => u.arity,
        .thunk, .read => 0,
    };
}

// ---------------------------------------------------------------------------
// The wide form (spike §9.2, A.87)
// ---------------------------------------------------------------------------

/// The widest derived function that takes its evidence one parameter per
/// position; a wider one, of any shape, takes one array. An ABI number of
/// the BACKEND's, deliberately not tied to the checker: it equals the
/// checker's cap on a record `==` today, and lifting that cap must not
/// change the calling convention with it. Under Node 24: a
/// 60 002-argument call from inside another function
/// overflows the default stack, and a function of more than 65 535
/// parameters is a `SyntaxError` in V8. In browsers
/// (`backend.md` §4): an n-parameter function called with n arguments loads
/// up to 59 610 in Chrome, 65 078 in Firefox and past 70 000 in WebKit, so
/// 4 096 is fourteen times under the scarcest for one call; under recursion
/// a call that wide overflows Node about 13 levels deep
/// (`static-dispatch-spike.md` §9.2).
pub const max_positional_evidence: usize = 4096;

/// How a derived function with `count` evidence entries takes them, and so
/// how every caller passes them. Decided by the COUNT, which the declaring
/// module and every caller agree on (the row's context length either way),
/// so a cross-module nominal needs no flag in any table.
pub const DerivedEvidence = enum { positional, array };

pub fn derivedEvidence(count: usize) DerivedEvidence {
    return if (count > max_positional_evidence) .array else .positional;
}

test "of: evidence decides plain, the type decides function or thunk" {
    const t = std.testing;
    try t.expectEqual(Convention.plain, of(0, false, 0, 0, false));
    try t.expectEqual(Convention.plain, of(2, false, 2, 0, false));
    try t.expectEqual(Convention.function, of(2, false, 2, 1, false));
    try t.expectEqual(Convention.function, of(0, true, 2, 1, false));
    // `h = maxOf`, no parameters, a function TYPE.
    try t.expectEqual(Convention.function, of(0, false, 2, 1, false));
    // `nextId = (r = Ref.make 0; \x -> …)`: its evaluation can be seen.
    try t.expectEqual(Convention.read, of(0, false, 2, 1, true));
    // Only an applied function: a written parameter or a lambda body stays
    // `function`, and a thunk stays a thunk.
    try t.expectEqual(Convention.function, of(1, false, 1, 1, true));
    try t.expectEqual(Convention.function, of(0, true, 1, 1, true));
    try t.expectEqual(Convention.thunk, of(0, false, 0, 1, true));
    // `zs : List a where a.eq …`.
    try t.expectEqual(Convention.thunk, of(0, false, 0, 1, false));
}

test "definition and defers agree for every convention" {
    const t = std.testing;
    try t.expectEqual(Definition.constant, definition(.plain, 0, false));
    try t.expectEqual(Definition.lambda, definition(.plain, 0, true));
    try t.expectEqual(Definition.params, definition(.function, 1, false));
    try t.expectEqual(Definition.lambda, definition(.function, 0, true));
    try t.expectEqual(Definition.applied, definition(.function, 0, false));
    try t.expectEqual(Definition.thunk, definition(.thunk, 0, false));
    try t.expectEqual(Definition.read, definition(.read, 0, false));
    try t.expect(!defers(.constant));
    try t.expect(!defers(.thunk));
    try t.expect(!defers(.applied));
    try t.expect(!defers(.read));
    try t.expect(defers(.lambda));
    try t.expect(defers(.params));
}

test "a reference is the bare name, the applied thunk, or the eta-expansion" {
    const t = std.testing;
    try t.expectEqual(@as(?u32, null), referenceArity(.{ .convention = .plain, .evidence = 0, .arity = 2 }));
    try t.expectEqual(@as(?u32, 0), referenceArity(.{ .convention = .thunk, .evidence = 1, .arity = 0 }));
    try t.expectEqual(@as(?u32, 2), referenceArity(.{ .convention = .function, .evidence = 1, .arity = 2 }));
    try t.expectEqual(Call.flat, call(.function));
    try t.expectEqual(Call.applied, call(.thunk));
    try t.expectEqual(@as(?u32, 0), referenceArity(.{ .convention = .read, .evidence = 1, .arity = 1 }));
    try t.expectEqual(Call.applied, call(.read));
}

test "the wide form starts past the positional limit" {
    const t = std.testing;
    try t.expectEqual(DerivedEvidence.positional, derivedEvidence(max_positional_evidence));
    try t.expectEqual(DerivedEvidence.array, derivedEvidence(max_positional_evidence + 1));
}
