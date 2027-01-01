//! The check of one module (checker-v2.md §5): named phases, in order, once
//! each, with no re-settling (§15.2). `Driver.checkInner` runs it for
//! every module that is not a cache hit.
//!
//! | Phase | What it does here                                                                       |
//! |-------|-----------------------------------------------------------------------------------------|
//! | P1    | the store, the tables, `Schema.State`, the report                                       |
//! | P2    | every annotated value's published scheme, read at rank `generalized`, with its `where` |
//! |       | and every constructor's arguments, read once for their depth (`noteDeepCtors`)          |
//! | P3    | the own-name index: every value by name, for the module rule                            |
//! | P4    | per top-level group in SCC order, or nested at demand: generate, solve, boundary (`Groups`) |
//! | P5    | every derived context settled (`Contexts`, §11.2), and the eager rows it gives (`Eager`) |
//! | P5½   | the effect bits: every recorded class joined and solved (`Effects.run`, checker-v2 §26) |
//! | P6    | elaboration: the dispatch table's trees (`Elaborate`)                                  |
//! | P7    | exhaustiveness over the declarations whose failure bit is clear                         |
//! | P8    | the interface, through one publication routine (`Publish`); then `nesting_too_deep`s    |
//! | P9    | the table's round trip, `Cycles`, the evidence-count assert, the schema plan (no error in module) |
//!
//! A derived context is computed at the first use that asks for it, even in
//! the middle of P4, and every other one in P5; P8 publishes them (§14.2).
//!
//! A module an earlier phase reported on, or the graph poisoned, is checked
//! silently (checker.md §4.3): `Report` drops its messages, once.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Arena = @import("../Arena.zig");
const Artifacts = @import("../Artifacts.zig");
const Profile = @import("../Profile.zig");
const Bir = @import("../bir/Bir.zig");
const JsIntrinsic = @import("../js/JsIntrinsic.zig");
const InternPool = @import("../InternPool.zig");
const Graph = @import("../resolve/Graph.zig");
const Interface = @import("../resolve/Interface.zig");
const Convention = @import("Convention.zig");
const Cycles = @import("Cycles.zig");
const Diagnostics = @import("Diagnostics.zig");
const Dispatch = @import("Dispatch.zig");
const Boundary = @import("Boundary.zig");
const DebugShape = @import("DebugShape.zig");
const Exhaustive = @import("Exhaustive.zig");
const Scc = @import("Scc.zig");
const Schema = @import("Schema.zig");
const Derivable = @import("Derivable.zig");
const SchemaPlan = @import("SchemaPlan.zig");
const SchemaPlanBuild = @import("SchemaPlanBuild.zig");
const TypeStore = @import("TypeStore.zig");
const Types = @import("Types.zig");
const KeyKinds = @import("KeyKinds.zig");
const dispatch_bytes = @import("../cache/dispatch_bytes.zig");
const schema_plan_bytes = @import("../cache/schema_plan_bytes.zig");
const type_keys_bytes = @import("../cache/type_keys_bytes.zig");
const Check = @import("Check.zig");
const Context = @import("Context.zig");
const Publish = @import("Publish.zig");
const Report = @import("Report.zig");
const Solve = @import("Solve.zig");
const Resolve = @import("Resolve.zig");
const Evidence = @import("Evidence.zig");
const Eager = @import("Eager.zig");
const Tree = @import("constrain/Tree.zig");
const MarkupTexts = @import("MarkupTexts.zig");
const Instances = @import("Instances.zig");
const Key = @import("../cache/Key.zig");
const Elaborate = @import("Elaborate.zig");
const Identity = @import("Identity.zig");
const Groups = @import("Groups.zig");
const Contexts = @import("Contexts.zig");
const Decl = @import("constrain/Decl.zig");
const Walk = @import("Walk.zig");
const Vocab = @import("Vocab.zig");
const Markup = @import("Markup.zig");
const Retained = @import("Retained.zig");
const Effects = @import("Effects.zig");
const Sync = @import("Sync.zig");
const Generalize = @import("Generalize.zig");
const EnvFile = @import("Env.zig");
const CallStyle = @import("CallStyle.zig");
const Prepend = @import("Prepend.zig");
const EffectPlan = @import("EffectPlan.zig");
const Codec = @import("Codec.zig");
const TypeKeys = @import("TypeKeys.zig");

pub const Error = Allocator.Error;
const Var = TypeStore.Var;

/// What `Driver.checkInner` hands the checker for one module.
pub const Input = struct {
    entry_constructors: []const []const u8 = &.{},
    entry_kinds: []const @import("../js/Manifest.zig").EntryKind = &.{},
    gpa: Allocator,
    scratch: *Arena,
    patterns: *Arena,
    graph: *const Graph,
    artifacts: *Artifacts,
    interfaces: []Interface,
    provenance: []const Interface.Provenance,
    interner: *const InternPool.Global,
    types: *Types,
    module: Graph.Index,
    diagnostics: *std.ArrayList(Diagnostics.Item),
    quiet: bool,
    profile: ?*Profile,
    tid: u32 = 0,
    pattern_budget: u32 = Exhaustive.default_budget,
    /// This module's slots of the run's tables, written here.
    dispatch: *Dispatch,
    /// The type-key artifact (checker-v2.md §36).
    type_keys: *TypeKeys.Artifact,
    plan: *SchemaPlan,
    roundtrip_interfaces: bool = false,
    roundtrip_dispatch: bool = false,
    /// Compute the crossing bits (checker-v2.md §36).
    crossing: bool = true,
    /// `ambiguous_method_receiver` is emitted (static-dispatch-spike.md §10.9).
    informational: bool = false,
    /// `unit_discarded` is emitted (checker-v2.md §34).
    explain: bool = false,
    /// This module's slot of `Check.modules`, under `keep_stores`.
    keep: ?*Check.Module = null,
    /// An error reached a dependency, transitively (`Driver.tainted`): an
    /// `err` this module meets may carry that dependency's message.
    dependency_errors: bool = false,
    /// The worker's working lists, lent to this module's solver; null for a
    /// check of its own.
    retained: ?*Retained = null,
};

pub fn check(in: Input) Error!Check.Counters {
    const gpa = in.gpa;
    const file = in.graph.moduleFile(in.module);
    const bir = in.artifacts.birMut(file);
    const token = if (in.profile) |p| p.begin() else null;
    defer if (in.profile) |p| p.end(in.tid, token.?, .check, file.int(), 0);
    const quiet = in.quiet or in.graph.isPoisoned(in.module);
    var own_retained: Retained = .{};
    defer own_retained.deinit(gpa);
    const retained = in.retained orelse &own_retained;

    // P1.
    // An owned store is carved out of the worker's scratch arena, which the
    // driver resets (retaining its largest chunk) after every module: a
    // module's store does not map and unmap its own pages.
    var owned_store: TypeStore = .init(in.scratch.allocator());
    const store = if (in.keep) |k| &k.store else &owned_store;
    defer if (in.keep == null) owned_store.deinit();
    // The checker makes two to three variables per instruction (2.1× on
    // the generated corpora, 3× on a module of 6 000 tuple comparisons, and
    // at most 4.1× in one module): reserving one per instruction would
    // grow the store two or three times, each a copy of every
    // descriptor. The tail a module never touches costs no page.
    try store.reserve(bir.insts.len * 3 + 64, bir.insts.len * 2 + 64);
    // The acyclicity proofs (§8.2).
    store.tracks_proofs = true;
    const scratch = in.scratch.allocator();

    const decl_scheme = try newTable(gpa, bir.decls.len);
    var tables_kept = false;
    defer if (!tables_kept) gpa.free(decl_scheme);
    const decl_display = try newTable(gpa, bir.decls.len);
    defer if (!tables_kept) gpa.free(decl_display);
    const local_type = try newTable(gpa, bir.locals.len);
    defer if (!tables_kept) gpa.free(local_type);
    // A run that keeps the stores reads instruction types
    // (`ownership-checker.md` §2.3), and so does the type-key artifact of a
    // module checked aloud (checker-v2.md §36): its crossing quantifiers in
    // every package, its keys in an app's.
    const keyed = in.graph.modulePackage(in.module) == .app;
    const inst_type: []Var.Optional = if (in.keep != null or !quiet) try newTable(gpa, bir.insts.len) else &.{};
    defer if (!tables_kept) gpa.free(inst_type);

    var schemas = try Schema.State.init(scratch, store, in.types, in.graph, in.artifacts, in.interfaces, in.interner, in.module, bir);
    defer schemas.deinit();
    var key_errors: std.ArrayList(KeyKinds.Issue) = .empty;
    var key_preparation = try KeyKinds.Preparation.init(scratch, store, in.types, in.graph, in.artifacts, in.interfaces, in.interner, in.module, bir, &schemas, &key_errors);
    schemas.key_observer = key_preparation.observer();
    try schemas.buildAll();
    try key_preparation.run();
    schemas.key_observer = null;
    schemas.key_errors = &key_errors;
    var too_deep: std.ArrayList(Context.TooDeep) = .empty;
    defer too_deep.deinit(scratch);
    var wire_readings: std.ArrayList(Context.WireReading) = .empty;
    var cx: Context = .{
        .wire_readings = if (in.entry_kinds.len != 0) &wire_readings else null,
        .gpa = gpa,
        .scratch = scratch,
        .store = store,
        .types = in.types,
        .graph = in.graph,
        .artifacts = in.artifacts,
        .interner = in.interner,
        .interfaces = in.interfaces,
        .module = in.module,
        .bir = bir,
        .schemas = &schemas,
        .too_deep = &too_deep,
        .key_errors = &key_errors,
        .dependency_errors = in.dependency_errors,
        .keep_display = in.keep != null,
        .inst_type = inst_type,
    };
    // Effect inference records beside every phase and solves after P5
    // (transparent-effects-proposal.md §14, checker-v2.md §26).
    var effects: Effects = try .init(gpa, store, in.types, in.interner, bir.decls.len);
    var effects_kept = false;
    defer if (!effects_kept) effects.deinit();
    cx.effects = &effects;
    // Every informational warning is the root package's, `--explain`
    // extends two to every package, and the module's cache key carries the
    // switch only where it reaches (`Key.informationalReaches`): a gate
    // below that read the run's switch instead would make an entry replay
    // warnings its key does not account for.
    const package = in.graph.modulePackage(in.module);
    const root = package == .app;
    const informational = Key.informationalReaches(in.informational, in.explain, package);
    var discards: std.ArrayList(Context.Discard) = .empty;
    defer discards.deinit(scratch);
    // `unit_discarded` (checker-v2.md §34): the root package's, and under
    // `--explain` every package's, which is how the migration reached core.
    if (informational and !quiet) cx.discards = &discards;
    var report: Report = undefined;
    try report.init(&cx, in.diagnostics, quiet, decl_scheme, local_type);
    defer report.deinit();
    for (schemas.recursive_aliases.items) |region| {
        try report.emitText(.recursive_alias, region, null, "This schema endpoint is a structural alias that refers to itself.\n\nUse a tagged schema for recursive data so the endpoint has a nominal constructor.\n");
    }
    for (schemas.errors.items) |e| try report.emitText(e.code, e.region, null, e.message);
    try reportMarkup(&report, bir, in.graph);
    try reportJsObjects(&report, &cx);
    try reportJsModules(&report, &cx);

    // P2: every annotated value's scheme, before any body is checked.
    var syncs: std.ArrayList(Types.Builder.SyncMark) = .empty;
    defer syncs.deinit(scratch);
    for (bir.decls, 0..) |d, i| {
        if (!d.kind.isValue()) continue;
        const annotation = d.annotation.unwrap() orelse continue;
        var b = cx.builder(.flex, TypeStore.generalized);
        defer b.deinit();
        // The `sync`-marked function types (transparent-effects-proposal.md
        // §15.2 item 1), which only the declaration's own signature can hold:
        // a `foreign`'s go to its summary; an ordinary declaration's, which
        // a platform may write since 2026-10-02, are demands in its graph.
        syncs.clearRetainingCapacity();
        b.syncs = &syncs;
        b.sync_bir = bir;
        b.sync_tags = in.artifacts.spans(file).tags;
        const reading_start = store.count();
        decl_scheme[i] = (try cx.readAnnotation(&b, annotation, @intCast(i))).toOptional();
        b.syncs = null;
        for (syncs.items) |m| {
            if (d.kind == .foreign_value) {
                try effects.foreignSync(@intCast(i), m.v, m.pure);
            } else try effects.demand(.{ .v = m.v, .kind = .signature, .site = m.inst, .decl = @intCast(i), .pure = m.pure });
        }
        // The `where` clause is read with the SAME builder, so a variable a
        // requirement names is the annotation's (static-dispatch-spike.md
        // §2.4): the scheme's requirements, which the writer publishes.
        try Decl.attachWhere(&cx, d, &b, @intCast(i));
        effects.schemeReading(@intCast(i), reading_start, store.count());
        // An Elm curried annotation over a definition of as many
        // parameters is one mistake, reported at the body; its callers are
        // not held to a promise the author did not mean (checker.md §8.7).
        const params = bir.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Bir.Inst.Index).len;
        if (cx.store.isCurried(decl_scheme[i].unwrap().?, @intCast(params))) {
            decl_scheme[i] = (try cx.store.freshErr(TypeStore.generalized)).toOptional();
        }
    }

    // P2, the types: every constructor's arguments, read once for their
    // depth, whether or not anything calls the constructor or sees it.
    try noteDeepCtors(&cx);

    // The vocabulary declarations (§25.2), before any value group: they
    // depend on no value but a `via` extractor, whose P2 scheme is all they
    // read, and the module's own markup resolves against them.
    try Vocab.check(&cx, &report, decl_scheme, markupType(in.graph));
    try foreignMarkup(&cx, &report, decl_scheme);
    // The vocabulary this module's markup is typed against, read now that
    // its rows are checked (§25.2) and before any value group.
    const empty_provenance: Interface.Provenance = .empty;
    const provenance = if (in.module.int() < in.provenance.len) &in.provenance[in.module.int()] else &empty_provenance;
    var markup_view: ?Markup = if (bir.uses_markup) try Markup.build(&cx, provenance, &report.failed, decl_scheme) else null;
    if (markup_view) |*view| cx.markup = view;

    // P3: the own-name index (§5): every value by name, once.
    const own_values = try ownIndex(scratch, bir);

    // P4.
    var solver: Solve = undefined;
    solver.init(&cx, &report, retained);
    // The crossing bits' records (checker-v2.md §36), when the run computes them.
    solver.instantiate.track_crossing = in.crossing;
    defer solver.deinit();
    solver.decl_scheme = decl_scheme;
    solver.own_values = own_values;
    solver.informational = informational and root;
    solver.resolver.decl_requirements = try scratch.alloc(Dispatch.Range, bir.decls.len);
    @memset(solver.resolver.decl_requirements, .empty);
    // The derived contexts (§11.2): the type-level units now, each answer
    // when a use first asks for it, and every other one in P5.
    solver.contexts = try Contexts.init(&cx);
    defer solver.contexts.deinit();
    const sccs = try bindingGroups(scratch, bir);
    var groups: Groups = try .init(&cx, sccs, local_type, decl_scheme, decl_display);
    defer groups.deinit();
    groups.profile = in.profile;
    solver.groups = &groups;
    const p4_token = if (in.profile) |p| p.begin() else null;
    try groups.checkAll(&solver);
    // The derived codecs no boundary took, then every one in key order
    // (schema.md §12.10).
    try Codec.finish(&solver);
    try Codec.sortKeys(&solver.codecs, gpa, scratch);
    // A `pub eq`/`compare` written for a type of this module that no use can
    // call is said here, used or not.
    try Instances.ownSignatures(&solver);
    // And each such method is a `sync` boundary (§15.2 item 6).
    try Instances.demandWellKnown(&solver);
    // A record a deferred wanted refused, as P4 left it (checker.md §8.7).
    try report.renderLate();
    const p4_ns: u64 = if (in.profile) |p| p.since(p4_token.?) else 0;
    const constrain_ns = groups.constrain_ns;
    const solve_ns = p4_ns -| constrain_ns;

    // A via conversion is a value: its target can become known only in P4.
    // Finish the parameter facts before publishing any scheme, and validate
    // earlier live applications if a domain narrowed after their formation.
    for (bir.decls) |d| if (d.kind == .schema) {
        var final_keys = try KeyKinds.Preparation.init(scratch, store, in.types, in.graph, in.artifacts, in.interfaces, in.interner, in.module, bir, &schemas, &key_errors);
        try final_keys.run();
        if (final_keys.changed) try KeyKinds.validateFormations(scratch, store, in.types, bir, inst_type, decl_scheme, &key_errors);
        break;
    };

    // What P2 and P4 found too deep, reported now so its declaration's
    // failure bit is set before P7 reads it.
    var reported_deep: std.ArrayList(Bir.Inst.Index) = .empty;
    defer reported_deep.deinit(scratch);
    var reported_keys = try std.DynamicBitSetUnmanaged.initEmpty(scratch, bir.insts.len);
    defer reported_keys.deinit(scratch);
    try reportKeyErrors(&report, key_errors.items, &reported_keys);
    try reportTooDeep(&report, too_deep.items, &reported_deep, scratch);
    const p4_notes = too_deep.items.len;

    // P5 (the derived contexts, settled, and their rows) and P6: the
    // table's trees.
    var eager: Eager = .{};
    defer eager.deinit(gpa);
    const p5_token = if (in.profile) |p| p.begin() else null;
    try eager.build(&solver);
    if (in.profile) |p| p.end(in.tid, p5_token.?, .derived, file.int(), 0);
    // The session-owned, resolved BIR is the checked copy; the frontend
    // artifact was serialized before name resolution. Session.run frees
    // and reloads all artifacts on every run (Artifacts.resize), including
    // a dependency edit in the same Session. Retag only after solving has
    // returned every borrowed extraSlice, before effect planning or any
    // later pass can mistake a call for a field path.
    try @import("Nullary.zig").checked(gpa, bir, &solver.evidence);
    // Every group, nested check and derived context has recorded its
    // edges: the summaries now (§14.4), before P6 and P8 read them.
    try @import("Realms.zig").seed(&effects, &cx, decl_scheme, &report);
    const effects_token = if (in.profile) |p| p.begin() else null;
    var derived_impure: []const bool = &.{};
    // Per declaration, whether its body may make something: its evaluation
    // may make a cell even when it is `pure`, under `Js.pure`
    // (transparent-effects-proposal.md §14.3 rule 3, amended 2026-11-15).
    const expansive = try scratch.alloc(bool, bir.decls.len);
    for (bir.decls, expansive) |d, *x| {
        const body = d.body.unwrap() orelse {
            x.* = false;
            continue;
        };
        x.* = !try makesNothing(&report.env, scratch, body);
    }
    // Per declaration, whether its body runs at its read: a value with no
    // parameters that takes evidence and whose body is no `lambda`, a
    // `thunk` or an `applied` function. It is evaluated at each read (once
    // per evidence where `DeclInfo.memo` keeps it), not once when its module
    // loads, so rule 3 does not fix its classes
    // (transparent-effects-proposal.md §14.3 rule 3, amended 2026-12-30). An annotation's evidence is its `where`
    // clause's, an unannotated value's what promotion kept (`Resolve.close`).
    const at_read = try scratch.alloc(bool, bir.decls.len);
    for (bir.decls, at_read, solver.resolver.decl_requirements, 0..) |d, *x, kept, i| {
        const takes = if (d.annotation != .none) d.where_start != d.where_end else kept.len != 0;
        x.* = d.kind.isValue() and d.params == 0 and takes and !Convention.bodyIsLambda(bir, @intCast(i));
    }
    // A use of an own `foreign` outside core demands `sync` of what its
    // erased classes hold (`boundary.md` §4.2, *A function JavaScript calls
    // cannot wait*).
    const foreign_calls = try scratch.alloc(bool, bir.decls.len);
    for (bir.decls, foreign_calls) |d, *x| x.* = package != .core and d.kind == .foreign_value;
    effects.foreign_calls = foreign_calls;
    const effect_units = try solveEffects(&effects, scratch, bir, in.interfaces, decl_scheme, expansive, at_read, &groups, &solver.evidence, &eager, &solver.contexts, &derived_impure);
    // What the lowering reads of the bits (transparent-effects-proposal.md
    // §16.2), before P8 publishes the sensitive classes it finds.
    const effect_plan = try EffectPlan.build(&effects, .{
        .gpa = gpa,
        .scratch = scratch,
        .bir = bir,
        .decl_scheme = decl_scheme,
        .unit = effect_units,
    });
    var effect_plan_kept = false;
    defer if (!effect_plan_kept) {
        gpa.free(effect_plan.sites);
        gpa.free(effect_plan.decls);
    };
    // The `sync` check (transparent-effects-proposal.md §15.4), in a module
    // with no error so far: a poisoned type says nothing about a bit.
    if (!quiet and report.errors == 0) try Sync.check(&effects, .{ .cx = &cx, .report = &report, .decl_scheme = decl_scheme });
    // The value restriction at the top level (checker-v2.md §8.4, amended
    // 2026-10-26), on the same condition: it reads the bits.
    if (!quiet and report.errors == 0) try Generalize.impureValues(&effects, &cx, &report, decl_scheme);
    // `suspicious_argument_order` (language.md §12.5), a warning for the
    // root package's modules, decided on a module that checked clean.
    if (!quiet and report.errors == 0 and informational and root) {
        try CallStyle.suspiciousOrder(report.staging(), &report);
        try report.flush();
    }
    // `unit_discarded` (checker-v2.md §34), the same way: a `_ =` in front
    // of a `⊤`, under `--explain` until the enforce step.
    if (cx.discards) |list| if (!quiet and report.errors == 0) {
        try unitDiscarded(&report, store, list.items);
    };
    if (in.profile) |p| p.end(in.tid, effects_token.?, .effects, file.int(), 0);
    // Per declaration whose body runs at its read, whether its value is kept
    // per evidence (`Dispatch.DeclInfo.memo`): only when its evaluation is
    // pure, makes nothing and reads no other value that takes evidence. A
    // method of a parameterised type is one function for every type
    // argument, so two reads at two instance types can pass the same
    // evidence; a memo would hand both one value, and a cell inside it
    // would be read at the wrong type (language.md §6's table, amended
    // 2026-12-30; #3415). Any other such value runs its body at each read.
    //
    // And whether that read can be seen (`fresh`): an applied function whose
    // read cannot be seen is called flat, and one whose read can is read
    // through its read entry and called as a read and then a call
    // (`Convention.read`; language.md §6's table, amended 2026-12-31; #3429).
    const fresh = try freshReads(scratch, bir, in.interfaces, &effects, at_read, expansive);
    gpa.free(effects.thunk_reads.fresh);
    effects.thunk_reads.fresh = try gpa.dupe(bool, fresh);
    const memo = try scratch.alloc(bool, bir.decls.len);
    for (memo, 0..) |*m, i| {
        m.* = at_read[i] and !expansive[i] and !fresh[i] and
            @import("ThunkReads.zig").level(&effects, @intCast(i)) == .pure and
            !readsEvidenceValue(bir, in.interfaces, at_read, bir.decls[i]);
    }
    const p6_token = if (in.profile) |p| p.begin() else null;
    const p6 = try elaborate(in, bir, store, decl_scheme, memo, fresh, &groups, &solver, &eager, &report);
    // `prepend_in_loop` (checker-v2.md §35): the root package's, and under
    // `--explain` every package's, on a module that checked clean. After
    // elaboration, which is what says which function a method call runs.
    if (!quiet and report.errors == 0 and informational) {
        try Prepend.check(report.staging(), &report, in.dispatch);
        try report.flush();
    }
    // The markup section (§25.7), for a module that checked clean: every
    // name resolved and every obligation was decided.
    if (cx.markup) |view| if (!quiet and report.errors == 0) {
        in.dispatch.markup = try view.section(gpa, solver.markup_decisions.items);
        if (in.dispatch.markup.len != 0) try @import("RenderIdentity.zig").build(gpa, scratch, store, in.types, inst_type, local_type, in.interner, in.dispatch);
    };
    // The effect answers (§16.2), for a module that checked clean.
    if (!quiet and report.errors == 0) {
        gpa.free(in.dispatch.effect_sites);
        gpa.free(in.dispatch.effect_decls);
        in.dispatch.effect_sites = effect_plan.sites;
        in.dispatch.effect_decls = effect_plan.decls;
        effect_plan_kept = true;
    }
    if (in.profile) |p| p.end(in.tid, p6_token.?, .elaborate, file.int(), 0);

    // P7.
    const exhaustive_token = if (in.profile) |p| p.begin() else null;
    if (!quiet) {
        const skip = try scratch.alloc(bool, bir.decls.len);
        defer scratch.free(skip);
        for (skip, 0..) |*s, i| s.* = report.failed_patterns.isSet(i);
        try Exhaustive.run(gpa, in.patterns, .{
            .graph = in.graph,
            .artifacts = in.artifacts,
            .interfaces = in.interfaces,
            .types = in.types,
            .interner = in.interner,
            .module = in.module,
            .bir = bir,
        }, report.staging(), skip, in.pattern_budget);
        try report.flush();
    }
    if (in.profile) |p| {
        p.record(in.tid, .constrain, file.int(), 0, constrain_ns);
        p.record(in.tid, .solve, file.int(), 0, solve_ns);
        p.end(in.tid, exhaustive_token.?, .exhaustive, file.int(), 0);
    }

    // The type-key artifact (checker-v2.md §36), while the store is alive,
    // and before P8, which publishes each declaration's crossing
    // quantifiers.
    const type_keys: ?TypeKeys.Output = if (!quiet and report.errors == 0 and (keyed or in.crossing)) try TypeKeys.build(.{
        .cx = &cx,
        .gpa = gpa,
        .scratch = scratch,
        .store = store,
        .types = in.types,
        .interner = in.interner,
        .bir = bir,
        .local_type = local_type,
        .inst_type = inst_type,
        .decl_scheme = decl_scheme,
        .decl_display = decl_display,
        .casts = solver.casts.items,
        .uses = solver.instantiate.crossing.items,
        .copies = solver.instantiate.copies.items,
        .schemas = &schemas,
        .dispatch = in.dispatch,
        .keyed = keyed,
        .report = &report,
    }) else null;
    if (type_keys) |t| {
        in.type_keys.deinit(gpa);
        in.type_keys.* = t.artifact;
    }

    var wire_quantifiers: []const bool = &.{};
    var wire_paths: []const @import("Wire.zig").Requirement = &.{};
    if (!quiet and report.errors == 0 and (in.entry_kinds.len != 0 or solver.instantiate.wire.items.len != 0)) {
        const wire = try @import("Wire.zig").build(.{
            .cx = &cx,
            .gpa = gpa,
            .scratch = scratch,
            .store = store,
            .types = in.types,
            .interner = in.interner,
            .bir = bir,
            .local_type = local_type,
            .inst_type = inst_type,
            .decl_scheme = decl_scheme,
            .decl_display = decl_display,
            .casts = &.{},
            .uses = &.{},
            .copies = solver.instantiate.copies.items,
            .schemas = &schemas,
            .dispatch = in.dispatch,
            .keyed = false,
        }, solver.instantiate.wire.items, in.entry_kinds, report.staging().items);
        in.type_keys.wire = wire.artifact;
        wire_quantifiers = wire.quantifiers;
        wire_paths = wire.paths;

        try report.flush();
    }

    // Declaration termination needs
    // the elaborated callees and the solved
    // effect rungs. Publish only a closed, acyclic pure call graph.
    if (!quiet) try @import("Totality.zig").run(&effects, .{
        .scratch = scratch,
        .module = in.module,
        .bir = bir,
        .graph = in.graph,
        .interfaces = in.interfaces,
        .interner = in.interner,
        .dispatch = in.dispatch,
        .decl_scheme = decl_scheme,
        .failed = &report.failed,
    });

    // P8.
    const p8_token = if (in.profile) |p| p.begin() else null;
    const withheld = try Publish.fill(.{
        .cx = &cx,
        .report = &report,
        .stacks = &solver.stacks,
        .iface = &in.interfaces[in.module.int()],
        .provenance = provenance,
        .decl_scheme = decl_scheme,
        .roundtrip = in.roundtrip_interfaces,
        .types = in.types,
        .contexts = &solver.contexts,
        .derived_impure = derived_impure,
        .dispatch = in.dispatch,
        .crossing = if (type_keys) |t| t.crossing else &.{},
        .wire = wire_quantifiers,
        .wire_paths = wire_paths,
    });
    try reportKeyErrors(&report, key_errors.items, &reported_keys);
    try reportTooDeep(&report, too_deep.items[p4_notes..], &reported_deep, scratch);
    if (in.profile) |p| p.end(in.tid, p8_token.?, .publish, file.int(), 0);

    // P9.
    const p9_token = if (in.profile) |p| p.begin() else null;
    if (in.roundtrip_dispatch) try roundtripTable(in, &report);
    if (in.roundtrip_dispatch) try roundtripKeys(in, &report);
    if (!quiet) {
        const deferred = try @import("../entry/Static.zig").definitions(scratch, bir, in.module, in.graph, in.interfaces, in.interner, in.entry_constructors);
        try Cycles.runDeferred(scratch, bir, in.dispatch, in.interner, report.staging(), deferred);
        try report.flush();
        // Last, so every error the module has gates it.
        if (report.errors == 0) try assertEvidence(in, bir, &report, p6);
        if (std.debug.runtime_safety and report.errors == 0 and !in.dependency_errors) try assertErrorsReported(store, scratch, p6, withheld, &.{ decl_scheme, decl_display, local_type });
    }
    // Gated on NO error in the module, after the last pass that can report
    // one.
    in.plan.deinit(gpa);
    in.plan.* = if (!quiet and report.errors == 0) blk: {
        // The endpoints' property bytes, read off the settled contexts
        // (§11.5): nothing settles them in the session table.
        const properties = try scratch.alloc([2]u8, bir.decls.len);
        for (bir.decls, properties, 0..) |d, *p, i| {
            p.* = .{ 0, 0 };
            if (d.kind != .schema or d.schema_body == .none) continue;
            const pair = schemas.endpoints[i];
            p.* = .{ try Derivable.propertyBits(&solver, pair.program), try Derivable.propertyBits(&solver, pair.encoded) };
        }
        var bodies = cx.builder(.flex, TypeStore.generalized);
        defer bodies.deinit();
        bodies.shallow = true;
        break :blk try SchemaPlanBuild.build(gpa, in.module, bir, in.graph, in.interfaces, in.interner, in.types, store, &schemas, properties, &bodies, &solver.codecs);
    } else .empty;
    try reportKeyErrors(&report, key_errors.items, &reported_keys);
    if (in.roundtrip_dispatch) try roundtripPlan(in, &report);
    // A depth that a reader notes after P8's report gets no message. P2
    // notes every constructor first (§7.4), so such a note repeats one.
    if (std.debug.runtime_safety) assertDeepNotesReported(too_deep.items, reported_deep.items);
    if (in.profile) |p| p.end(in.tid, p9_token.?, .finish, file.int(), 0);

    // A declaration with no body shows its scheme.
    for (decl_display, decl_scheme) |*display, scheme| {
        if (display.* == .none) display.* = scheme;
    }
    if (in.keep) |k| {
        k.decl_scheme = decl_scheme;
        k.decl_display = decl_display;
        k.local_type = local_type;
        k.inst_type = inst_type;
        tables_kept = true;
        effects.foreign_calls = &.{};
        k.effects = effects;
        effects_kept = true;
    }
    return .{
        .unifications = solver.unifier.unifications,
        .generalisations = solver.generalisations,
        .instantiations = solver.instantiate.instantiations,
        .derived_context_runs = solver.contexts.runs_total,
    };
}

/// Whether evaluating `inst` makes nothing (transparent-effects-proposal.md
/// §14.3 rule 3, amended 2026-11-15): a value by checker-v2.md §8.4's
/// syntax (`Generalize.isValue`), or a block whose every binding is a
/// function or makes nothing and whose result makes nothing. A statement
/// is work, so a block with one makes something.
fn makesNothing(env: *const EnvFile.Env, scratch: Allocator, inst: Bir.Inst.Index) Error!bool {
    const bir = env.bir;
    var at = inst;
    while (at.int() < bir.insts.len and bir.instTag(at) == .let) {
        const data = bir.instData(at);
        for (bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.lhs))), Bir.Inst.Index)) |item| {
            if (item.int() >= bir.insts.len) return false;
            const item_data = bir.instData(item);
            switch (bir.instTag(item)) {
                .let_def => {
                    const def = bir.extraData(@fromBackingInt(@intCast(item_data.lhs)), Bir.LetDef);
                    if (def.params_start != def.params_end) continue;
                    if (!try makesNothing(env, scratch, @fromBackingInt(@intCast(item_data.rhs)))) return false;
                },
                .let_pattern => if (!try makesNothing(env, scratch, @fromBackingInt(@intCast(item_data.rhs)))) return false,
                else => return false,
            }
        }
        at = @fromBackingInt(@intCast(data.rhs));
    }
    return Generalize.isValue(env, scratch, at);
}

/// Whether declaration `d`'s instructions read a value whose body runs at
/// its read (`at_read`), or an imported value that takes evidence: such a
/// read may make something, so a memo of `d` would share it (`memo` in
/// `check`). A read inside a `lambda` counts too, which costs a memo and
/// never an answer.
fn readsEvidenceValue(bir: *const Bir, interfaces: []const Interface, at_read: []const bool, d: Bir.Decl) bool {
    var at = d.inst_start.int();
    while (at < d.inst_end.int() and at < bir.insts.len) : (at += 1) {
        const inst: Bir.Inst.Index = @fromBackingInt(at);
        const data = bir.instData(inst);
        switch (bir.instTag(inst)) {
            .top => if (data.lhs < at_read.len and at_read[data.lhs]) return true,
            .ext_value => if (Dispatch.extRequirementCount(interfaces, @fromBackingInt(@intCast(data.lhs)), data.rhs) != 0) return true,
            else => {},
        }
    }
    return false;
}

/// Per declaration, whether its body runs at its read and that read can be
/// seen: its evaluation is not pure or calls a method (`ThunkReads.runsAtRead`),
/// it may make something (`expansive`), or it reads a value whose read can be
/// seen — an own one, or an import that publishes `fresh_read`. A read that
/// cannot be seen may run at a call instead, flat, and a pure value may keep
/// its value per evidence; a fresh one is evaluated once per read
/// (`Convention.read`; language.md §6's table, amended 2026-12-31; #3429).
/// A read inside a `lambda` of the body counts too, which costs a flat call
/// and never an answer. Linear: the own reads are edges, walked once from
/// each fresh declaration to its readers.
fn freshReads(scratch: Allocator, bir: *const Bir, interfaces: []const Interface, effects: *Effects, at_read: []const bool, expansive: []const bool) Allocator.Error![]bool {
    const ThunkReads = @import("ThunkReads.zig");
    const fresh = try scratch.alloc(bool, bir.decls.len);
    const Edge = struct { from: u32, to: u32 };
    var edges: std.ArrayList(Edge) = .empty;
    defer edges.deinit(scratch);
    var work: std.ArrayList(u32) = .empty;
    defer work.deinit(scratch);
    for (bir.decls, fresh, 0..) |d, *f, i| {
        f.* = false;
        if (!at_read[i]) continue;
        var seen = expansive[i] or ThunkReads.runsAtRead(effects, @intCast(i));
        var at = d.inst_start.int();
        while (at < d.inst_end.int() and at < bir.insts.len) : (at += 1) {
            const inst: Bir.Inst.Index = @fromBackingInt(at);
            const data = bir.instData(inst);
            switch (bir.instTag(inst)) {
                .top => if (data.lhs < at_read.len and at_read[data.lhs] and data.lhs != i)
                    try edges.append(scratch, .{ .from = @intCast(data.lhs), .to = @intCast(i) }),
                .ext_value => if (Convention.importFresh(interfaces, @fromBackingInt(@intCast(data.lhs)), data.rhs)) {
                    seen = true;
                },
                else => {},
            }
        }
        if (seen) {
            f.* = true;
            try work.append(scratch, @intCast(i));
        }
    }
    const Less = struct {
        fn lessThan(_: void, a: Edge, b: Edge) bool {
            return a.from < b.from or (a.from == b.from and a.to < b.to);
        }
    };
    std.mem.sort(Edge, edges.items, {}, Less.lessThan);
    const starts = try scratch.alloc(u32, bir.decls.len + 1);
    defer scratch.free(starts);
    @memset(starts, 0);
    for (edges.items) |e| starts[e.from + 1] += 1;
    for (1..starts.len) |k| starts[k] += starts[k - 1];
    while (work.pop()) |from| {
        for (edges.items[starts[from]..starts[from + 1]]) |e| {
            if (fresh[e.to]) continue;
            fresh[e.to] = true;
            try work.append(scratch, e.to);
        }
    }
    return fresh;
}

/// Effect inference's solve (transparent-effects-proposal.md §14.4): each
/// declaration's binding group, so the members of one are solved together,
/// and what every answered wanted means for the bits — a derived answer's
/// arguments flow into it (§14.3 rule 7), a joined one is the wanted it
/// names. A derived answer of this module's type also takes its row's
/// positions (P5's body wanteds), whose methods the derived function calls
/// (checker-v2.md §26, amended 2026-11-09); one of another module's type
/// was seeded from the row's published bit when it was answered. After the
/// solve, each row's bit is written to `derived_impure` (per local type ×
/// method) for P8.
fn solveEffects(effects: *Effects, scratch: Allocator, bir: *const Bir, interfaces: []const Interface, decl_scheme: []const Var.Optional, expansive: []const bool, at_read: []const bool, groups: *Groups, evidence: *const Evidence, eager: *const Eager, contexts: *const Contexts, derived_impure: *[]const bool) Error![]const u32 {
    // Each declaration's binding group, kept in `scratch` for `EffectPlan`.
    const unit = try scratch.alloc(u32, bir.decls.len);
    for (unit, 0..) |*u, d| {
        const g = groups.group_of[d];
        u.* = if (g == Groups.none) Groups.none else groups.root(g);
    }
    var edges: std.ArrayList(Effects.Pair) = .empty;
    defer edges.deinit(scratch);
    var joins: std.ArrayList(Effects.Pair) = .empty;
    defer joins.deinit(scratch);
    // Per local type × method, its eager row, or none.
    const row_of = try scratch.alloc(u32, contexts.count * 2);
    @memset(row_of, Contexts.none);
    for (eager.rows.items, 0..) |row, i| {
        const t = contexts.local(row.type_id) orelse continue;
        row_of[t * 2 + @backingInt(row.kind)] = @intCast(i);
    }
    for (evidence.wanteds.items, evidence.answers.items) |w, answer| {
        if (w.state != .answered) continue;
        switch (answer) {
            .derived => |a| {
                for (evidence.argsOf(a.args)) |sub| {
                    try edges.append(scratch, .{ .a = evidence.get(sub).method_type, .b = w.method_type });
                }
                const t = contexts.local(a.type_id) orelse continue;
                const r = row_of[t * 2 + @backingInt(Contexts.kindOf(w.method))];
                if (r == Contexts.none) continue;
                for (evidence.argsOf(eager.rows.items[r].body)) |position| {
                    const p = evidence.get(position);
                    // A position open on a marker is a context entry: the
                    // use's own argument, above.
                    if (p.state != .answered) continue;
                    try edges.append(scratch, .{ .a = p.method_type, .b = w.method_type });
                }
            },
            .codec => |a| for (evidence.argsOf(a.args)) |sub| {
                try edges.append(scratch, .{ .a = evidence.get(sub).method_type, .b = w.method_type });
            },
            .alias => |other| try joins.append(scratch, .{ .a = evidence.get(other).method_type, .b = w.method_type }),
            else => {},
        }
        try @import("ThunkReads.zig").answer(effects, interfaces, evidence, at_read, w, answer);
    }
    try effects.run(.{
        .scratch = scratch,
        .bir = bir,
        .decl_scheme = decl_scheme,
        .expansive = expansive,
        .at_read = at_read,
        .unit = unit,
        .wanted_edges = edges.items,
        .wanted_joins = joins.items,
    });
    const impure = try scratch.alloc(bool, contexts.count * 2);
    @memset(impure, false);
    derived_impure.* = impure;
    for (eager.rows.items) |row| {
        const t = contexts.local(row.type_id) orelse continue;
        for (evidence.argsOf(row.body)) |position| {
            const p = evidence.get(position);
            if (p.state != .answered) continue;
            const node = effects.nodeOf(p.method_type) orelse continue;
            if (effects.levelOf(node) == .pure) continue;
            impure[t * 2 + @backingInt(row.kind)] = true;
        }
    }
    return unit;
}

/// The build's markup type (`boundary.md` §9.2), when the chain names one.
fn markupType(graph: *const Graph) ?Vocab.MarkupType {
    const module = graph.markup.type_module.unwrap() orelse return null;
    const name = graph.markup.type_name.unwrap() orelse return null;
    return .{ .module = module, .name = name };
}

/// A module that writes markup in a build with no vocabulary to type it
/// against (checker-v2.md §25.1): `no_markup_vocabulary`, once, at its first
/// markup root in source order. Every `markup` instruction then types as the
/// error type, so nothing cascades from it.
fn reportMarkup(report: *Report, bir: *const Bir, graph: *const Graph) Error!void {
    if (!bir.uses_markup or graph.markup.status == .ok) return;
    var first: ?Bir.Inst.Index = null;
    const tags = bir.insts.items(.tag);
    const tokens = bir.insts.items(.main_token);
    for (tags, 0..) |tag, i| {
        if (tag != .markup) continue;
        if (first == null or tokens[i] < tokens[first.?.int()]) first = @fromBackingInt(@intCast(i));
    }
    const root = first orelse return;
    const lead =
        \\This module writes markup, but there is no markup vocabulary to check it against.
        \\
        \\Which elements, attributes and events exist is declared by a platform package
        \\(`pub element`, `pub attribute`, `pub event`), and a module's markup is typed
        \\against the vocabulary of the platform its build names with `--platform=<name>`.
        \\
    ;
    switch (graph.markup.status) {
        .ok => {},
        .no_platform => try report.emitText(.no_markup_vocabulary, root, null, lead ++
            \\This run names no platform: pass `--platform=<name>`, where `html` holds the
            \\HTML vocabulary and every platform built on it has it too.
        ),
        .undeclared => try report.emitText(.no_markup_vocabulary, root, null, lead ++
            \\No package of this build's platform names one: none of their manifests has a
            \\`"markup"` `"vocabulary"`.
        ),
        .no_vocabulary_module => try report.emitText(.no_markup_vocabulary, root, null, lead ++
            \\The `"markup"` `"vocabulary"` of this build's platform names no module of the
            \\platform or the platforms it depends on (`docs/design/boundary.md` §9.2).
        ),
        .bad_type => try report.emitText(.no_markup_vocabulary, root, null, lead ++
            \\The `"markup"` `"type"` of this build's platform must name a `pub foreign type`
            \\of one parameter in a module of the platform or the platforms it depends on,
            \\and it names none (`docs/design/boundary.md` §9.2).
        ),
    }
}

/// Every call of core's `Js.object` whose fields are not a list literal of
/// `( "key", value )` pairs with distinct identifier keys
/// (`boundary.md` §4.2): `invalid_js_object`, at the fault. The backend
/// writes the fields as an object literal's syntax, so nothing else of the
/// argument could be written.
fn reportJsObjects(report: *Report, cx: *const Context) Error!void {
    const bir = cx.bir;
    const tags = bir.insts.items(.tag);
    for (tags, 0..) |tag, i| {
        if (tag != .call) continue;
        const d = bir.instData(@fromBackingInt(@intCast(i)));
        const callee: Bir.Inst.Index = @fromBackingInt(@intCast(d.lhs));
        if (callee.int() >= tags.len or tags[callee.int()] != .ext_value) continue;
        if (JsIntrinsic.of(cx.graph, cx.interfaces, bir, callee, cx.interner) != .object) continue;
        const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
        if (args.len != 1) continue;
        const fault = JsIntrinsic.objectFault(bir, args[0]) orelse continue;
        const lead = "`Js.object` writes its fields as an object literal's, so they must be a list\nliteral of pairs, `Js.object [ ( \"key\", value ), … ]`.\n\n";
        const text: []const u8 = switch (fault.kind) {
            .not_a_list => lead ++ "This argument is not written as a list literal.",
            .not_a_pair => lead ++ "This field is not written as a pair `( \"key\", value )`.",
            .key_not_a_string => lead ++ "This key is not a string literal: a key is a property name, written as it\nwill appear in the JavaScript.",
            .key_not_an_identifier => lead ++ "This key is not a JavaScript identifier: letters, digits, `_` and `$`, not\nbeginning with a digit.",
            .proto_key => lead ++ "This key is `__proto__`, which in an object literal sets the object's\nprototype rather than making a field.",
            .duplicate_key => lead ++ "This key is written twice: an object has one field of each name.",
        };
        report.at(null);
        try report.emitText(.invalid_js_object, fault.at, null, text);
    }
}

/// Every call of core's `Js.module` whose specifier is not a string literal
/// naming a `node:` or `cloudflare:` built-in (`boundary.md` §4.2):
/// `invalid_js_module`, at the argument. The backend writes the specifier
/// as a static import's, so nothing else could be written, and any other
/// module could run anything when evaluated.
fn reportJsModules(report: *Report, cx: *const Context) Error!void {
    const bir = cx.bir;
    const tags = bir.insts.items(.tag);
    for (tags, 0..) |tag, i| {
        if (tag != .call) continue;
        const d = bir.instData(@fromBackingInt(@intCast(i)));
        const callee: Bir.Inst.Index = @fromBackingInt(@intCast(d.lhs));
        if (callee.int() >= tags.len or tags[callee.int()] != .ext_value) continue;
        if (JsIntrinsic.of(cx.graph, cx.interfaces, bir, callee, cx.interner) != .module) continue;
        const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
        if (args.len != 1) continue;
        const at = JsIntrinsic.moduleFault(bir, args[0]) orelse continue;
        const text: []const u8 = if (bir.instTag(at) != .string)
            \\`Js.module` writes its specifier as a static import's, so it must be a string
            \\literal written in place: `Js.module "node:path"`.
            \\
            \\This argument is not a string literal.
        else
            \\`Js.module` imports a host built-in, a `node:` or `cloudflare:` module, whose
            \\evaluation the program cannot observe (`docs/design/backend.md` §9, *Host
            \\imports*).
            \\
            \\This specifier names something else. A package could run anything when it is
            \\evaluated, and a path would name a file the output tree does not hold.
        ;
        report.at(null);
        try report.emitText(.invalid_js_module, at, null, text);
    }
}

/// `unit_discarded` (checker-v2.md §34): every `_ = e` the generator
/// recorded whose value is, after solving, `⊤` — through aliases — once per
/// `let_pattern` (a quiet re-generation records one again). A `warning`, at
/// the `_ =`, which `Session` spans.
fn unitDiscarded(report: *Report, store: *TypeStore, discards: []Context.Discard) Error!void {
    std.mem.sort(Context.Discard, discards, {}, struct {
        fn lessThan(_: void, a: Context.Discard, b: Context.Discard) bool {
            return a.inst.int() < b.inst.int();
        }
    }.lessThan);
    var previous: ?Bir.Inst.Index = null;
    for (discards) |d| {
        if (previous == d.inst) continue;
        previous = d.inst;
        var v = store.find(d.v);
        var depth: u32 = 0;
        const unit = while (depth < 64) : (depth += 1) switch (store.content(v)) {
            .alias => |a| v = store.find(a.actual),
            .structure => |s| break s == .unit,
            else => break false,
        } else false;
        if (!unit) continue;
        report.at(null);
        const message = try report.gpa.dupe(u8, "This `_ =` throws away a `⊤`, which a statement line does already. Write the\nline without it.");
        try report.emit(.{ .code = .unit_discarded, .module = report.module, .region = d.inst, .severity = .warning, .message = message });
    }
}

/// A `foreign` of a platform package whose declared type mentions the markup
/// type builds or reads one lowering's representation of markup
/// (checker-v2.md §25.2, `boundary.md` §9.3), so it is legal only when the
/// package's own manifest names a lowering and that lowering is the build's:
/// `markup_type_in_foreign` otherwise, at the declaration.
fn foreignMarkup(cx: *const Context, report: *Report, decl_scheme: []const Var.Optional) Error!void {
    const graph = cx.graph;
    if (graph.modulePackage(cx.module) != .platform) return;
    const t = markupType(graph) orelse return;
    const layer = graph.module(cx.module).layer;
    const own: InternPool.Symbol.Optional = if (layer < graph.markup.layer_lowerings.len) graph.markup.layer_lowerings[layer] else .none;
    const selected = graph.markup.lowering;
    if (own != .none and own == selected) return;
    for (cx.bir.decls, 0..) |d, i| {
        if (d.kind != .foreign_value) continue;
        const v = decl_scheme[i].unwrap() orelse continue;
        if (cx.store.resolvedContent(v) == .err or !try Vocab.mentionsType(cx, v, t)) continue;
        report.at(@intCast(i));
        const name = cx.interner.slice(cx.bir.symbol(d.name));
        const type_text = try std.fmt.allocPrint(cx.scratch, "{s}.{s}", .{ cx.interner.slice(t.module), cx.interner.slice(t.name) });
        const selected_text = if (selected.unwrap()) |s| try std.fmt.allocPrint(cx.scratch, "selects `{s}`", .{cx.interner.slice(s)}) else "selects none";
        const own_text = if (own.unwrap()) |s| try std.fmt.allocPrint(cx.scratch, "names `{s}`", .{cx.interner.slice(s)}) else "names none";
        const message = try std.fmt.allocPrint(cx.scratch,
            \\The `foreign` value `{s}` has a type that mentions the markup type `{s}`.
            \\
            \\Its JavaScript builds or reads the markup of one markup lowering, so it is
            \\legal only in a platform whose own manifest names the lowering the build
            \\selects; under another, it would hand that lowering's runtime a value it
            \\misreads. This build {s}, and this platform {s}.
            \\
            \\Hint: a markup primitive, `pub markup {s} : …` in the vocabulary module, is
            \\implemented by every lowering's runtime and serves them all.
        , .{ name, type_text, selected_text, own_text, name });
        try report.emitText(.markup_type_in_foreign, d.inst_start, d.name_token, message);
    }
    report.at(null);
}

fn newTable(gpa: Allocator, len: usize) Error![]Var.Optional {
    const table = try gpa.alloc(Var.Optional, len);
    @memset(table, .none);
    return table;
}

/// SCC over the module's top-level values and schemas, dependencies first:
/// an edge `d → e` exists when `d` mentions `e` and `e` is an unannotated
/// value or a schema of this module (§4.4).
fn bindingGroups(scratch: Allocator, bir: *const Bir) Error!Scc.IndexGroups {
    const n = bir.decls.len;
    var edges: std.ArrayList(u32) = .empty;
    defer edges.deinit(scratch);
    const edge_start = try scratch.alloc(u32, n + 1);
    for (bir.decls, 0..) |d, i| {
        edge_start[i] = @intCast(edges.items.len);
        if (!d.kind.isValue() and d.kind != .schema) continue;
        for (bir.declRefs(d)) |ref| {
            if (ref.kind != .top_value and ref.kind != .top_schema) continue;
            const target = ref.a;
            if (target >= n or target == i) continue;
            const t = bir.decls[target];
            if ((!t.kind.isValue() and t.kind != .schema) or (t.kind.isValue() and t.annotation != .none)) continue;
            if (std.mem.indexOfScalar(u32, edges.items[edge_start[i]..], target) != null) continue;
            try edges.append(scratch, target);
        }
    }
    edge_start[n] = @intCast(edges.items.len);
    return Scc.sccGroups(scratch, n, edges.items, edge_start);
}

/// Type formation can read one annotation in several passes; report each
/// offending key region once, including errors discovered during publication.
fn reportKeyErrors(report: *Report, issues: []const KeyKinds.Issue, seen: *std.DynamicBitSetUnmanaged) Error!void {
    const previous = report.current;
    report.at(null);
    defer report.at(previous);
    for (issues) |issue| {
        if (seen.isSet(issue.region.int())) continue;
        seen.set(issue.region.int());
        if (issue.incompatible) |kind| {
            try report.kindMismatch(issue.region, kind, issue.required);
        } else if (issue.required != .dict_key and KeyKinds.allows(report.env.store, report.env.types, .dict_key, issue.actual)) {
            try report.keyScalarMismatch(issue.region, issue.required, issue.actual);
        } else try report.invalidDictKey(issue.region, issue.actual);
    }
}

/// Every constructor of this module whose arguments are too deep to read:
/// `nesting_too_deep` at its type's declaration (checker-v2.md §7.4,
/// *amended 2026-12-03*). The message must not depend on a use of the
/// constructor, on its visibility or on the readers that come later: a
/// private constructor that nothing calls had none, and its type checked
/// clean with a hole in it.
///
/// One reader for each constructor, as `Instantiate.ownCtor` and
/// `Publish`'s constructor reading have: it has no memo entry of an earlier
/// constructor to stop it short. The readers after this one that drop such
/// a reading or keep its holes note their own (`Context.noteDeepReading`).
fn noteDeepCtors(cx: *const Context) Error!void {
    const bir = cx.bir;
    // The key-kind messages are the other readers'. The list is here so that
    // this reader shares an expansion exactly as they do (`Builder.apply`
    // does not share one that met a key-kind issue).
    var issues: std.ArrayList(KeyKinds.Issue) = .empty;
    defer issues.deinit(cx.scratch);
    // `noted` only saves readings: two notes at one place are one message.
    var noted: ?Bir.DeclIndex = null;
    for (bir.ctors) |c| {
        if (c.args_start == c.args_end or noted == c.decl) continue;
        var b = cx.builder(.flex, TypeStore.generalized);
        defer b.deinit();
        b.key_errors = &issues;
        for (bir.declTypeParams(bir.decl(c.decl))) |param| {
            try b.bind(param, try cx.store.fresh(.{ .flex = .{ .name = param.toOptional() } }, TypeStore.generalized));
        }
        for (bir.extraSlice(.{ .start = c.args_start, .end = c.args_end }, Bir.Inst.Index)) |arg| _ = try b.read(arg);
        if (try cx.noteDeepReading(&b, c.decl)) noted = c.decl;
    }
}

fn reportTooDeep(report: *Report, notes: []Context.TooDeep, reported: *std.ArrayList(Bir.Inst.Index), scratch: Allocator) Error!void {
    if (notes.len == 0) return;
    std.mem.sort(Context.TooDeep, notes, {}, noteLessThan);
    const before = reported.items.len;
    var previous: Bir.Inst.OptionalIndex = .none;
    for (notes) |note| {
        if (previous == note.region.toOptional()) continue;
        previous = note.region.toOptional();
        if (std.sort.binarySearch(Bir.Inst.Index, reported.items[0..before], note.region, regionOrder) != null) continue;
        report.at(note.decl);
        switch (note.what) {
            .type => try report.nestingTooDeep(note.region, Types.Builder.max_depth),
            .markup => try MarkupTexts.tooDeep(report, note.region, Tree.Generator.max_depth),
        }
        try reported.append(scratch, note.region);
    }
    report.at(null);
    std.mem.sort(Bir.Inst.Index, reported.items, {}, regionLessThan);
}

/// Every note of a type too deep to read has its message: a reader that
/// runs after the last `reportTooDeep` may note a place again, never a new
/// one. Safety builds only, as `assertErrorsReported` is.
fn assertDeepNotesReported(notes: []const Context.TooDeep, reported: []const Bir.Inst.Index) void {
    for (notes) |note| {
        if (std.sort.binarySearch(Bir.Inst.Index, reported, note.region, regionOrder) != null) continue;
        std.debug.panic("a type too deep to read was noted after the last report, so it has no message (checker-v2.md §7.4)", .{});
    }
}

fn noteLessThan(_: void, a: Context.TooDeep, b: Context.TooDeep) bool {
    return a.region.int() < b.region.int();
}

fn regionOrder(key: Bir.Inst.Index, item: Bir.Inst.Index) std.math.Order {
    return std.math.order(key.int(), item.int());
}

fn regionLessThan(_: void, a: Bir.Inst.Index, b: Bir.Inst.Index) bool {
    return a.int() < b.int();
}

fn orderInst(key: Bir.Inst.Index, item: Bir.Inst.Index) std.math.Order {
    return std.math.order(key.int(), item.int());
}

/// What P6 could not write: its own faults, and the sites a `poisoned`
/// wanted left unwritten (ascending), which are no fault.
const P6Faults = struct {
    internals: []const Elaborate.Internal,
    poisoned: []const Bir.Inst.Index,
};

/// P6 (§12.2, §13): the whole dispatch table.
///
///   - one `DeclInfo` per declaration: `value_arity` from the scheme, its
///     requirement list in canonical order (§12.1, `Evidence.requirements`
///     — an annotation's `where` clause, or what promotion kept), and the
///     convention `Convention.of` gives it with that count (§12.5);
///   - each requirement's quantifier root, which `Elaborate` matches a
///     `promoted` answer and a group call against (§12.3): an annotation's
///     givens, on the rigid reading its body was checked against, or what
///     promotion recorded;
///   - the trees, sites and derived rows (`Elaborate.run`), and the `tries`.
fn elaborate(in: Input, bir: *const Bir, store: *TypeStore, decl_scheme: []const Var.Optional, memo: []const bool, fresh: []const bool, groups: *Groups, solver: *Solve, eager: *const Eager, report: *Report) Error!P6Faults {
    const gpa = in.gpa;
    const scratch = in.scratch.allocator();
    const decls = try gpa.alloc(Dispatch.DeclInfo, bir.decls.len);
    errdefer gpa.free(decls);
    var requirements: std.ArrayList(Dispatch.Requirement) = .empty;
    errdefer requirements.deinit(gpa);
    var roots: std.ArrayList(Var) = .empty;
    defer roots.deinit(scratch);
    var reqs: std.ArrayList(Evidence.Requirement) = .empty;
    defer reqs.deinit(scratch);
    for (decls, decl_scheme, 0..) |*info, scheme, i| {
        const arity: u16 = if (scheme.unwrap()) |v| std.math.cast(u16, store.paramCount(v)) orelse std.math.maxInt(u16) else 0;
        // An annotation's list is its `where` clause's; an unannotated
        // declaration's is what promotion kept (`Resolve.close`). Only a
        // `where` clause is walked here, so a dispatch-free module pays nothing.
        const start: u32 = @intCast(requirements.items.len);
        const d = bir.decls[i];
        if (d.kind.isValue() and d.annotation != .none and d.where_start != d.where_end) {
            reqs.clearRetainingCapacity();
            if (scheme.unwrap()) |v| try Evidence.requirements(store, in.interner, v, scratch, &reqs);
            const givens = solver.evidence.givensOf(@intCast(i));
            for (reqs.items, 0..) |r, k| {
                try requirements.append(gpa, .{ .quantified = r.quantified, .var_name = store.flagsOf(r.root).name, .method = r.method });
                // The body met the rigid reading's variables, not the
                // scheme's: its givens are what a group call matches. A
                // declaration with no body — an annotation with no definition
                // (already reported), a `foreign` — has no rigid reading, and
                // nothing inside it calls anything: its scheme's roots.
                if (d.body == .none) {
                    try roots.append(scratch, r.root);
                    continue;
                }
                const given = givens.len == reqs.items.len;
                if (!try solver.expect(given, d.inst_start, "an annotated declaration's `where` clause registered a different number of givens (checker-v2.md §4.2)")) {
                    try roots.append(scratch, r.root);
                    continue;
                }
                // The two readings list one clause in one order: the pair
                // is the same requirement, by position, method and the
                // variable the annotation named.
                const g = givens[k];
                const same = g.k == k and g.method == r.method and store.flagsOf(g.rigid).name == store.flagsOf(r.root).name;
                if (!try solver.expect(same, d.inst_start, "an annotated declaration's requirement and its given disagree (checker-v2.md §12.1)")) {
                    try roots.append(scratch, r.root);
                    continue;
                }
                try roots.append(scratch, g.rigid);
            }
        } else {
            const kept = solver.resolver.decl_requirements[i];
            try requirements.appendSlice(gpa, solver.resolver.requirement_rows.items[kept.start..][0..kept.len]);
            try roots.appendSlice(scratch, solver.resolver.requirement_roots.items[kept.start..][0..kept.len]);
        }
        const count: u32 = @intCast(requirements.items.len - start);
        const convention = Convention.of(bir.decls[i].params, Convention.bodyIsLambda(bir, @intCast(i)), arity, count, fresh[i]);
        info.* = .{
            .requirements = .{ .start = start, .len = count },
            .value_arity = arity,
            .convention = convention,
            .memo = memo[i] and convention != .plain,
        };
    }
    // The promoting `let` function bindings (§8.4),
    // by instruction, their rows after every declaration's.
    const let_rows = try scratch.dupe(Resolve.LetRow, solver.resolver.let_rows.items);
    std.mem.sort(Resolve.LetRow, let_rows, {}, letRowLessThan);
    const lets = try gpa.alloc(Dispatch.LetInfo, let_rows.len);
    errdefer gpa.free(lets);
    const let_schemes = try scratch.alloc(Var, let_rows.len);
    for (let_rows, lets, let_schemes) |row, *info, *scheme| {
        const start: u32 = @intCast(requirements.items.len);
        const kept = row.requirements;
        try requirements.appendSlice(gpa, solver.resolver.requirement_rows.items[kept.start..][0..kept.len]);
        try roots.appendSlice(scratch, solver.resolver.requirement_roots.items[kept.start..][0..kept.len]);
        info.* = .{ .inst = row.inst, .requirements = .{ .start = start, .len = kept.len } };
        scheme.* = row.scheme;
    }
    var out = try Elaborate.run(.{
        .cx = solver.cx,
        .evidence = &solver.evidence,
        .eager = eager,
        .contexts = &solver.contexts,
        .decls = decls,
        .requirements = requirements.items,
        .roots = roots.items,
        .decl_scheme = decl_scheme,
        .lets = lets,
        .let_schemes = let_schemes,
        .group_of = try groupOf(scratch, groups),
        .codec_order = solver.codecs.order,
        .report = report,
        .clean = !report.quiet and report.errors == 0,
    });
    // The type identities (checker-v2.md §33), in a module that has
    // reported nothing: a failed site says nothing of what it would pass.
    const identity: Identity.Result = if (report.errors == 0) try Identity.run(.{
        .cx = solver.cx,
        .report = report,
        .decls = decls,
        .lets = lets,
        .requirements = requirements.items,
        .roots = roots.items,
        .decl_scheme = decl_scheme,
        .let_schemes = let_schemes,
        .out = &out,
    }) else .{};
    in.dispatch.deinit(gpa);
    // Every `?` the solver decided, by instruction (`checker.md` §6.5): the
    // shape is the one thing about a `?` the backend cannot work out.
    const sorted = try gpa.dupe(Dispatch.Try, solver.tries.items);
    std.mem.sort(Dispatch.Try, sorted, {}, tryLessThan);
    // Every `++` whose result solved to a `List` (`Dispatch.appends`): read
    // here, where every type is final, so no order of solving can change
    // which function a `++` calls.
    var appends: std.ArrayList(Bir.Inst.Index) = .empty;
    defer appends.deinit(gpa);
    const list_type = solver.cx.types.well_known.list;
    for (solver.appends.items) |a| {
        if (list_type == .none) break;
        switch (store.resolvedContent(a.result)) {
            .structure => |flat| switch (flat) {
                .app => |app| if (app.type == list_type) try appends.append(gpa, a.inst),
                else => {},
            },
            else => {},
        }
    }
    std.mem.sort(Bir.Inst.Index, appends.items, {}, instLessThan);
    // What JavaScript sees through each `Js.from` and `Js.to`, read here
    // for the same reason (checker-v2.md §28).
    const boundary = try Boundary.rows(gpa, store, &solver.stacks, solver.cx.types, solver.cx.interner, solver.casts.items, solver.instantiate.cast_copies.items);
    errdefer gpa.free(boundary);
    // The type each `Debug.toString` and `Debug.log` prints, read here for
    // the same reason (checker-v2.md §32).
    const debug = try DebugShape.rows(gpa, store, solver.cx.interner, solver.debugs.items);
    errdefer gpa.free(debug.sites);
    errdefer gpa.free(debug.nodes);
    in.dispatch.* = .{
        .boundary = boundary,
        .debug = debug.sites,
        .debug_nodes = debug.nodes,
        .decls = decls,
        .tries = sorted,
        .appends = try appends.toOwnedSlice(gpa),
        .lets = lets,
        .requirements = try requirements.toOwnedSlice(gpa),
        .identities = identity.identities,
        .text = identity.text,
        .terms = out.terms,
        .args = out.args,
        .sites = out.sites,
        .derived = out.derived,
        .contexts = out.contexts,
        .symbols = out.symbols,
    };
    return .{ .internals = out.internals, .poisoned = out.poisoned };
}

/// Each declaration's binding group after P4: the root of its merge class
/// (§10.4), so the members of a merged group are one group to §12.3.
fn groupOf(scratch: Allocator, groups: *Groups) Error![]const u32 {
    const out = try scratch.alloc(u32, groups.group_of.len);
    for (out, groups.group_of) |*o, g| o.* = if (g == Groups.none) g else groups.root(g);
    return out;
}

/// **Every `err` has a message** (§12.2), checked: in
/// a module that reported no error, and whose dependencies reported none
/// (`Input.dependency_errors`), no declaration's or local's type reaches an
/// `err`, no wanted is `poisoned`, and publishing withheld no type of the
/// interface — a scheme or a constructor's arguments — for an `err` inside
/// it (`Publish.Publisher.poisoned`). `err` means "a message was written
/// for this"; a producer that makes one without it turns a wrong program
/// into a silent hole and
/// a `poisoned` wanted into an INTERNAL ERROR at `build`. Only the types the
/// module's declarations and locals HAVE are walked: a derived-context pass
/// (§11.2) rejects a payload's wanted against the variables of its own frame,
/// which it discards, and that rejection is an answer ("not derivable"), not
/// a hole. Safety builds only, as the evidence check's panic is (§13.1):
/// one walk over those types, each node once.
fn assertErrorsReported(store: *TypeStore, scratch: Allocator, p6: P6Faults, withheld: u32, tables: []const []const Var.Optional) Error!void {
    const seen = store.nextMark();
    var stack: std.ArrayList(Var) = .empty;
    defer stack.deinit(scratch);
    for (tables) |table| for (table) |t| if (t.unwrap()) |v| try stack.append(scratch, v);
    var errs: usize = 0;
    while (stack.pop()) |next| {
        const root = store.find(next);
        if (store.mark(root) == seen) continue;
        store.setMark(root, seen);
        if (store.content(root) == .err) errs += 1;
        var n: u32 = 0;
        while (Walk.child(store, root, n, .structural)) |c| : (n += 1) try stack.append(scratch, c);
    }
    if (errs != 0 or p6.poisoned.len != 0 or withheld != 0) std.debug.panic(
        "an `err` without a message: {d} in the types of declarations and locals, {d} poisoned instruction(s), and {d} interface type(s) withheld for an `err`, in a module that reported no error and whose dependencies reported none (checker-v2.md §12.2)",
        .{ errs, p6.poisoned.len, withheld },
    );
}

/// The evidence-count invariant (§2, §13.1) over the finished table, the one
/// the backend will read:
/// `internal` at each instruction whose tree does not add up, and only in a
/// module that reported nothing — so it runs after the last pass that can
/// report. P6's own
/// failures are said here too, under the same gate: one whose
/// message a later pass says is not the compiler's.
///
/// "Nothing reported HERE" is not "no poison reached here": a
/// dependency's `<error>` value is `err` in this module, and a wanted that
/// meets it is `poisoned` with its message in the dependency. P6 wrote no
/// site for such an instruction, and the invariant does not hold it to one —
/// the build that would lower it stops at the dependency's error (§12.2).
fn assertEvidence(in: Input, bir: *const Bir, report: *Report, p6: P6Faults) Error!void {
    for (p6.internals) |x| try report.internal(x.region, x.what);
    const scratch = in.scratch.allocator();
    var bad: std.ArrayList(Bir.Inst.Index) = .empty;
    defer bad.deinit(scratch);
    try in.dispatch.checkI7(bir, in.interfaces, in.types, in.interner, scratch, &bad);
    var kept: usize = 0;
    for (bad.items) |inst| {
        if (std.sort.binarySearch(Bir.Inst.Index, p6.poisoned, inst, orderInst) != null) continue;
        bad.items[kept] = inst;
        kept += 1;
    }
    bad.shrinkRetainingCapacity(kept);
    if (bad.items.len == 0) return;
    // A violation is a checker bug with no known
    // exception, so a safe build stops at it (§13.1); a release build still
    // says `internal` below and writes nothing.
    if (std.debug.runtime_safety) std.debug.panic("evidence count: {d} instruction(s) whose evidence tree does not add up (checker-v2.md §13.1)", .{bad.items.len});
    std.mem.sort(Bir.Inst.Index, bad.items, {}, regionLessThan);
    var previous: ?Bir.Inst.Index = null;
    for (bad.items) |inst| {
        if (previous == inst) continue;
        previous = inst;
        try report.internal(
            inst,
            "the hidden arguments here do not add up — the evidence tree the checker " ++
                "recorded here gives a function a different number of arguments than it has " ++
                "requirements (`docs/design/checker-v2.md` §13.1)",
        );
    }
}

/// `--roundtrip-dispatch` on the table: right
/// after it is finished, before `Cycles` reads it.
fn roundtripTable(in: Input, report: *Report) Error!void {
    const gpa = in.gpa;
    const bytes = try dispatch_bytes.write(gpa, in.dispatch, in.graph, in.types, in.interner);
    defer gpa.free(bytes);
    var loaded = dispatch_bytes.read(gpa, bytes, in.interner) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.BadSidecar => return report.internal(@fromBackingInt(@intCast(0)), "this module's dispatch table did not load back from its own bytes"),
        error.UnknownSymbol => return report.internal(@fromBackingInt(@intCast(0)), "this module's dispatch table names a string the session's interner does not hold"),
    };
    dispatch_bytes.resolve(&loaded, in.graph, in.types);
    in.dispatch.deinit(gpa);
    in.dispatch.* = loaded.table;
    loaded.table = .empty;
    loaded.deinit(gpa);
}

/// The type-key artifact's round trip under the same flag (checker-v2.md
/// §36): bytes, read back, resolved, in place.
fn roundtripKeys(in: Input, report: *Report) Error!void {
    const gpa = in.gpa;
    const bytes = try type_keys_bytes.write(gpa, in.type_keys, in.types, in.interner);
    defer gpa.free(bytes);
    var loaded = type_keys_bytes.read(gpa, bytes, in.interner) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        error.BadSection => return report.internal(@fromBackingInt(@intCast(0)), "this module's type keys did not load back from their own bytes"),
        error.UnknownSymbol => return report.internal(@fromBackingInt(@intCast(0)), "this module's type keys name a string the session's interner does not hold"),
    };
    type_keys_bytes.resolve(&loaded, in.graph, in.types);
    in.type_keys.deinit(gpa);
    in.type_keys.* = loaded.artifact;
    loaded.artifact = .empty;
    loaded.deinit(gpa);
}

/// The plan's canonical round trip under the same flag, once the plan
/// exists (§5).
fn roundtripPlan(in: Input, report: *Report) Error!void {
    const gpa = in.gpa;
    const plan_bytes = try schema_plan_bytes.write(gpa, in.plan, in.interner);
    defer gpa.free(plan_bytes);
    var loaded = schema_plan_bytes.read(gpa, plan_bytes, in.interner) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => return report.internal(@fromBackingInt(@intCast(0)), "this module's schema plan did not load back from its own bytes"),
    };
    errdefer loaded.deinit(gpa);
    const canonical = try schema_plan_bytes.write(gpa, &loaded, in.interner);
    defer gpa.free(canonical);
    if (!std.mem.eql(u8, plan_bytes, canonical)) {
        loaded.deinit(gpa);
        return report.internal(@fromBackingInt(@intCast(0)), "this module's schema plan changed across its canonical round trip");
    }
    in.plan.deinit(gpa);
    in.plan.* = loaded;
}

fn letRowLessThan(_: void, a: Resolve.LetRow, b: Resolve.LetRow) bool {
    return a.inst.int() < b.inst.int();
}

fn tryLessThan(_: void, a: Dispatch.Try, b: Dispatch.Try) bool {
    return a.inst.int() < b.inst.int();
}

fn instLessThan(_: void, a: Bir.Inst.Index, b: Bir.Inst.Index) bool {
    return a.int() < b.int();
}

/// P3 (§5): every value of the module by name, sorted by symbol, so
/// the module rule's lookup is one binary search and never a scan of the
/// declarations per resolution. A name declared twice
/// was refused by resolution; the first declaration wins.
fn ownIndex(scratch: Allocator, bir: *const Bir) Error![]const Solve.OwnValue {
    var list: std.ArrayList(Solve.OwnValue) = .empty;
    for (bir.decls, 0..) |d, i| {
        if (!d.kind.isValue()) continue;
        try list.append(scratch, .{ .name = bir.symbol(d.name), .decl = @intCast(i) });
    }
    std.mem.sort(Solve.OwnValue, list.items, {}, ownLessThan);
    return list.items;
}

fn ownLessThan(_: void, a: Solve.OwnValue, b: Solve.OwnValue) bool {
    if (a.name != b.name) return @backingInt(a.name) < @backingInt(b.name);
    return a.decl < b.decl;
}
