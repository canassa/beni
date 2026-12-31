//! `beni build`'s back half (docs/design/backend.md §2, §5;
//! boundary.md §4, §5): the platform contract's build-time checks, then one
//! `.mjs` per source module plus the sibling JavaScript the modules bind to
//! and the platform's entry file.
//!
//! **Development output is one ESM file per source module, mirroring the
//! source tree** (§2). Nothing is eliminated and every name is readable,
//! because this is the mode the §2 warm-rebuild budget of 15 ms is measured
//! against: one edit rewrites one small file. A `--release` APPLICATION is
//! one scope-hoisted file instead (§9; `planHoist` and after), the one-entry
//! case of the chunks §10 will make.
//!
//! Layout under `--out`:
//!
//! ```
//! out/Main.mjs                       the app's modules, mirroring their names
//! out/Main.mjs.map                   a development build's source map of each (§11.1)
//! out/_core/List.mjs                 core, and its hand-written half beside it
//! out/_core/List.foreign.mjs
//! out/_platform/Node.mjs             the platform, its sibling, and its runtime
//! out/_platform/Node.foreign.mjs
//! out/_platform/runtime.foreign.mjs
//! out/_main.mjs                      the entry file: imports `main`, hands it to `run`
//! ```
//!
//! Packages get a directory each because a module's identity is
//! `(package, name)` (checker.md §4.1) and an app may perfectly well have
//! its own `List`.
//!
//! **Every name the compiler reserves in that tree begins with `_`, and
//! nothing else may collide with anything under case folding** (§2, *The
//! output tree does not depend on the file system's case sensitivity*).
//! A module is named by its path and every segment is an upper identifier,
//! so `_` is the one region of the name space no module can reach — which
//! is the whole reason the prefix is there. `core/`, `platform/` and
//! `main.mjs` were all reachable: `Core.List` lands on `Core/List.mjs`,
//! `Platform.Node` on `Platform/Node.mjs`, and `Main.beni` on `Main.mjs`,
//! which on APFS and NTFS IS `main.mjs`. The last of those was a live
//! defect and not a hazard — the entry shim was written second, so it
//! overwrote the module and then imported itself.
//!
//! `checkOutputPaths` is the backstop for what the prefix does not reach
//! (two modules `Json.Decode` and `JSON.Decode`, say): every produced path
//! is folded with ASCII lower-casing and a duplicate is
//! `output_path_collision`, before a byte is written.
//!
//! **Every emitted file is `.mjs`, the hand-written ones included** (§2:
//! "so nothing depends on a `package.json` the user owns"). A sibling that
//! landed as `.js` would be an ES module with no module type declared, and
//! Node reparses it and warns on every start — which is exactly the
//! dependency on a user-owned `package.json` the rule exists to avoid. The
//! source keeps its `.js` name, because that is what a hand-written
//! JavaScript file is called and `language.md` §5.4 fixes the sibling's NAME
//! and not its extension; only the copy is renamed.
//!
//! The copy cannot simply keep its stem — `out/_core/List.mjs` is already the
//! generated module — so it gains `.foreign.mjs`, which reads as what it is
//! and can never collide: a generated module's file name is its module name
//! with `.` turned into `/`, and every segment of a module name is an upper
//! identifier, so no generated file has two dots in its base name.
//!
//! **The four checks of boundary.md §4 run before a byte is written**, and
//! all four are things Elm does not do. Check 1 (the two-shape type rule)
//! is here because it reads the `Bir` annotation; checks 2 and 3 are
//! `js/Sibling.zig`'s, because they read JavaScript. Check 4 — the sibling
//! export's arity — is split: `Sibling.zig` counts what is written and
//! `checkArity` below compares it against evidence count + declared arity,
//! because only the `Bir` and the dispatch table know the second number.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const diagnostic = @import("diagnostic");
const emit_options = @import("emit_options");
const Bir = @import("../bir/Bir.zig");
const Edges = @import("../check/Edges.zig");
const Graph = @import("../resolve/Graph.zig");
const InternPool = @import("../InternPool.zig");
const Session = @import("../Session.zig");
const SourceStore = @import("../SourceStore.zig");
const fs_read = @import("../fs_read.zig");
const Lower = @import("Lower.zig");
const CheckedTypes = @import("../check/Types.zig");
const Dispatch = @import("../check/Dispatch.zig");
const MarkupTree = @import("MarkupTree.zig");
const Convention = @import("../check/Convention.zig");
const EntryPlan = @import("../entry/Plan.zig");
const JsIr = @import("JsIr.zig");
const Join = @import("Join.zig");
const Opt = @import("Opt.zig");
const Print = @import("Print.zig");
const SourceMap = @import("SourceMap.zig");
const Rename = @import("Rename.zig");
const JsIntrinsic = @import("JsIntrinsic.zig");
const Fields = @import("Fields.zig");
const DebugShape = @import("DebugShape.zig");
const Arena = @import("../Arena.zig");
const Profile = @import("../Profile.zig");
const Reach = @import("Reach.zig");
const EdgePack = @import("EdgePack.zig");
const EmitPack = @import("EmitPack.zig");
const SchemaGraph = @import("SchemaGraph.zig");
const SchemaValid = @import("SchemaValid.zig");
const SchemaPlan = @import("../check/SchemaPlan.zig");
const SchemaShare = @import("SchemaShare.zig");
const SchemaCtor = @import("SchemaCtor.zig");
const Spec = @import("Spec.zig");
const RepKeys = @import("RepKeys.zig");
const Sibling = @import("Sibling.zig");
const Minify = @import("Minify.zig");
const Manifest = @import("Manifest.zig");
const OutputRecord = @import("OutputRecord.zig");
const prelude = @import("../bir/prelude.zig");
const beni_markup = @import("beni_markup");
const Interface = @import("../resolve/Interface.zig");
const Writes = @import("../writes/Writes.zig");
const Lift = @import("Lift.zig");
const PureTotal = @import("PureTotal.zig");
const WorkerEntry = @import("WorkerEntry.zig");

const Emit = @This();

/// A diagnostic this phase produces, before rendering: a file, a token and
/// the message. Same shape as `Graph.Item` and for the same reason — the
/// session turns a token into a span and nothing else here needs positions.
pub const Item = struct {
    code: diagnostic.Code,
    file: SourceStore.Index,
    token: u32,
    /// The span's last token, when it covers more than `token`.
    end_token: ?u32 = null,
    /// Owned by the caller's allocator.
    message: []const u8,
    /// Where to report INSTEAD of `file`'s token, for a fault whose text is
    /// not in a beni source file: a sibling `.js`, a platform's
    /// `beni.json`, or a beni file this names without pointing inside it.
    /// Scratch-owned, so it lives as long as the arena the caller passed to
    /// `run`, which outlives the render. `file` and `token` are ignored
    /// when this is set.
    at: ?Session.At = null,
    /// An error, unless the code is a `warning` (`exports_ignored`).
    severity: diagnostic.Severity = .@"error",
};

/// A platform manifest's `"exports"` (`boundary.md` §5.2, amended
/// 2026-10-20; §9.12 (c)): the mode it declares, or a list, which only an
/// app's manifest may hold (`unknown_exports_mode` either way, unless the
/// mode is `program`).
pub const ExportsDecl = union(enum) { none, mode: []const u8, list };

/// The one mode the compiler knows: the entry file's `default` export and
/// its named exports are what `run(main)` returns.
pub const exports_program = "program";

/// The entry file's own bindings under that mode (`boundary.md` §9.12 (c)),
/// longer than any short name `Rename` spells, so no hoisted declaration
/// can take them (`emitEntryExporting` asserts it). A listed name is
/// written only as an export name, a namespace of its own that a binding
/// never meets, and inside `exports("…")`, where `exportNameIsLegal`'s
/// ASCII identifier needs no escaping; widen the name rule and that call
/// needs `jsString`.
const entry_program_binding = "$beniProgram";
const entry_export_binding = "$beniExport";

/// What the platform chain tells the emitter (boundary.md §5.2, §9.1): each
/// output key taken from the first package of the chain that declares it.
pub const EntryKind = struct {
    definition: Manifest.EntryKind,
    root: []const u8,
    layer: u32,
};

pub const Platform = struct {
    entry_kinds: []const EntryKind = &.{},
    entry_host: EntryPlan.Realm = .unknown,
    obsolete_host_root: ?[]const u8 = null,
    /// Module-qualified name of the opaque `Program` type `main` must have.
    /// Null for a chain that declares none, which only a library builds for.
    program: ?[]const u8 = null,
    /// The runtime file, relative to `runtime_root`, whose `run` export is
    /// handed `main`'s value. Null as `program` is.
    runtime: ?[]const u8 = null,
    /// The root of the package that declares `runtime`, and the directory of
    /// the output tree its files go to.
    runtime_root: []const u8 = "",
    runtime_dir: []const u8 = platform_dir,
    /// The entry file's name in the output tree (`boundary.md` §5.2's
    /// `"entry"`), already defaulted to `default_entry_file` by
    /// `platform.load`. Checked by `checkEntryFileName` before anything
    /// is built: it is data a platform author writes, and §2's rule 1 has
    /// to hold for a declared name exactly as it does for the default.
    entry: []const u8 = default_entry_file,
    /// The root of the package whose manifest declared `entry`, or the top
    /// platform's when none did: where a fault in the name is reported.
    entry_root: []const u8 = "",
    /// The selected (top) platform package's root, as paths in the
    /// `SourceStore` spell it.
    root: []const u8,
    /// Per package of the chain, the output directory of its modules,
    /// siblings and runtime (`platform.Layer.out_dir`).
    layer_dirs: []const []const u8 = &.{platform_dir},
    /// Per file, the chain index of a platform file's package
    /// (`Session.file_layers`); empty when every platform file is the top's.
    file_layers: []const u8 = &.{},
    /// The selected platform's name, for messages.
    name: []const u8 = "",
    /// The chain's `"markup".lowering` (`boundary.md` §9.2) and the root of
    /// the package that names it; null when no package names one.
    lowering: ?[]const u8 = null,
    lowering_root: []const u8 = "",
    /// The chain's `"markup".runtime`, relative to `lowering_root` — the
    /// same package's, `platform.resolveChain` sees to that — and the
    /// output directory of that package (`boundary.md` §9.2).
    markup_runtime: ?[]const u8 = null,
    markup_runtime_dir: []const u8 = platform_dir,
    /// The chain's `"markup".module` (`boundary.md` §9.2, *A runtime
    /// module*): a module of the runtime's package whose `pub` values supply
    /// runtime exports in the file's place.
    markup_module: ?[]const u8 = null,
    /// The chain's top-level `"module"` (`boundary.md` §5.2, *A runtime
    /// module without markup*, 2026-11-04): a module of the package that
    /// declares it, which supplies `run` and nothing else, since the chain
    /// has no lowering. `platform.resolveChain` has refused it beside a
    /// `"runtime"` of its package and beside a lowering of the chain.
    program_module: ?[]const u8 = null,
    program_module_root: []const u8 = "",
    /// The page shell (§2, *The page shell*): a template relative to
    /// `html_root` whose `{{entry}}` becomes the entry file, written as
    /// `index.html`. The chain's `"html"`, or the app manifest's, which
    /// replaces it (`frontend.md` §10.1); null writes no page.
    html: ?[]const u8 = null,
    /// The directory holding the `beni.json` that named `html`.
    html_root: []const u8 = "",
    /// The URL path the output is served under (`frontend.md` §10.1): a
    /// page shell's `{{base}}`, and what `{{entry}}` begins with.
    base: []const u8 = "/",
    /// The chain's `"exports"` (`boundary.md` §5.2, amended 2026-10-20), and
    /// the root of the package that declared it, where a fault in it is
    /// reported. Checked by `checkEntryExports` before anything is built.
    exports: ExportsDecl = .none,
    exports_root: []const u8 = "",
    /// The chain always runs in a page: its first `"host"`, down the chain
    /// (`boundary.md` §5.2, added 2026-10-24). A release build then writes
    /// `Rename.page_globals` bare (§9, item 8).
    page: bool = false,
    /// The app manifest's `"exports"` list (`frontend.md` §10.1): the entry
    /// file's named exports, in this order, each the answer of the runtime's
    /// `exports(name)`. Empty when the app lists none; `app_root` is the
    /// directory of the manifest that listed them.
    entry_exports: []const []const u8 = &.{},
    app_root: []const u8 = ".",
};

/// The page shell's output name (§2, *The page shell*). No `_`: every
/// module's output ends in `.mjs`, so no module can reach a `.html` name.
pub const html_file = "index.html";

/// What a page shell writes for the entry file.
pub const html_placeholder = "{{entry}}";
/// What a page shell writes for the URL path the output is served under.
pub const base_placeholder = "{{base}}";

/// The markup lowerings compiled into this binary (`boundary.md` §9.5),
/// sorted by name: the registry `build.zig` generates from every platform's
/// Zig module.
pub const lowerings: []const beni_markup.Lowering = @import("markup_lowerings").all;

/// The lowering this binary has under `name`, or null.
pub fn findLowering(name: []const u8) ?*const beni_markup.Lowering {
    for (lowerings) |*l| {
        if (std.mem.eql(u8, l.name, name)) return l;
    }
    return null;
}

/// What `main` says of prerendering (`prerender.md` §5.2, §7.2): it
/// prerenders when its body is a call of the lowering's `prerender`
/// placement, or reaches one through the first arguments of `first`
/// placements; `routed` when the program it prerenders is a
/// `Named.routed` constructor's, which needs the project's origin.
pub const Prerenders = struct {
    routed: bool,
    /// The outermost call is `Browser.prerenderData`'s (`prerender.md`
    /// §8.4): the routes and each page's value come from the project's data
    /// program.
    data: bool = false,
    /// The outermost `prerender` call on the spine, and its module.
    module: Graph.Index,
    call: Bir.Inst.Index,
};

/// `Prerenders` of the checked program, or null when it does not
/// prerender: no lowering that prerenders, no `main`, two of them (the
/// emit reports that), or a `main` that does not say so. Read from the
/// checked BIR before anything is emitted, so the build knows whether to
/// build the prerender tree.
pub fn prerenders(session: *const Session, lowering: *const beni_markup.Lowering) ?Prerenders {
    if (!lowering.prerenders) return null;
    var entry: ?struct { module: Graph.Index, decl: usize } = null;
    for (0..session.graph.count()) |i| {
        const m: Graph.Index = @fromBackingInt(@intCast(i));
        if (session.store.package(session.graph.moduleFile(m)) != .app) continue;
        const b = session.artifacts.bir(session.graph.moduleFile(m));
        for (b.decls, 0..) |d, index| {
            if (d.kind != .value or b.symbol(d.name) != InternPool.WellKnown.main.symbol()) continue;
            if (entry != null) return null;
            entry = .{ .module = m, .decl = index };
        }
    }
    const found = entry orelse return null;
    const b = session.artifacts.bir(session.graph.moduleFile(found.module));
    var at = b.decls[found.decl].body.unwrap() orelse return null;
    var call: ?Bir.Inst.Index = null;
    var data = false;
    var depth: u32 = 0;
    while (depth < 64) : (depth += 1) {
        // The program may be a top-level value of `main`'s module that the
        // spine names: its body is what is prerendered.
        if (call != null and b.instTag(at) == .top) {
            const td = b.instData(at).lhs;
            if (td < b.decls.len and b.decls[td].kind == .value and b.decls[td].params == 0) {
                if (b.decls[td].body.unwrap()) |body| {
                    at = body;
                    continue;
                }
            }
        }
        if (b.instTag(at) != .call) break;
        const d = b.instData(at);
        const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
        const callee = platformValueOf(session, found.module, b, @fromBackingInt(@intCast(d.lhs))) orelse break;
        const placement = for (lowering.placements) |p| {
            if (std.mem.eql(u8, p.module, callee.module) and std.mem.eql(u8, p.name, callee.name)) break p;
        } else {
            // The program the spine ends at.
            const c = call orelse return null;
            for (lowering.programs) |p| {
                if (std.mem.eql(u8, p.module, callee.module) and std.mem.eql(u8, p.name, callee.name)) return .{ .routed = p.routed, .data = data, .module = found.module, .call = c };
            }
            return .{ .routed = false, .data = data, .module = found.module, .call = c };
        };
        switch (placement.places) {
            .prerender => if (call == null) {
                call = at;
            },
            // `prerender.md` §8.4: the spine goes on through the lambda's
            // body, the program the page's value makes.
            .prerender_data => {
                if (call == null) {
                    call = at;
                    data = true;
                }
                if (args.len != 2 or b.instTag(args[1]) != .lambda) break;
                at = @fromBackingInt(@intCast(b.instData(args[1]).rhs));
                continue;
            },
            .first => {},
            else => break,
        }
        if (args.len == 0) break;
        at = args[0];
    }
    return if (call) |c| .{ .routed = false, .data = data, .module = found.module, .call = c } else null;
}

/// Where the app's one `main` is declared: its file and its name's token;
/// null with none, or two.
pub const MainPlace = struct { file: SourceStore.Index, token: u32 };

pub fn mainPlace(session: *const Session) ?MainPlace {
    var found: ?MainPlace = null;
    for (0..session.graph.count()) |i| {
        const m: Graph.Index = @fromBackingInt(@intCast(i));
        if (session.store.package(session.graph.moduleFile(m)) != .app) continue;
        const b = session.artifacts.bir(session.graph.moduleFile(m));
        for (b.decls) |d| {
            if (d.kind != .value or b.symbol(d.name) != InternPool.WellKnown.main.symbol()) continue;
            if (found != null) return null;
            found = .{ .file = session.graph.moduleFile(m), .token = d.name_token };
        }
    }
    return found;
}

/// Whether the app's one `main` is a call of the platform value `name` of
/// module `module`: a data program's `Prerender.pages` (`prerender.md`
/// §8.5 item 1).
pub fn mainCalls(session: *const Session, module: []const u8, name: []const u8) bool {
    for (0..session.graph.count()) |i| {
        const m: Graph.Index = @fromBackingInt(@intCast(i));
        if (session.store.package(session.graph.moduleFile(m)) != .app) continue;
        const b = session.artifacts.bir(session.graph.moduleFile(m));
        for (b.decls) |d| {
            if (d.kind != .value or b.symbol(d.name) != InternPool.WellKnown.main.symbol()) continue;
            const body = d.body.unwrap() orelse return false;
            if (b.instTag(body) != .call) return false;
            const callee = platformValueOf(session, m, b, @fromBackingInt(@intCast(b.instData(body).lhs))) orelse return false;
            return std.mem.eql(u8, callee.module, module) and std.mem.eql(u8, callee.name, name);
        }
    }
    return false;
}

/// The platform value instruction `at` of module `m` names, by its
/// module's name and its own (`Lowerer.platformValue`'s two shapes).
fn platformValueOf(session: *const Session, m: Graph.Index, b: *const Bir, at: Bir.Inst.Index) ?struct { module: []const u8, name: []const u8 } {
    const d = b.instData(at);
    switch (b.instTag(at)) {
        .ext_value => {
            const other: Graph.Index = @fromBackingInt(@intCast(d.lhs));
            if (other.int() >= session.resolution.interfaces.len) return null;
            if (session.graph.modulePackage(other) != .platform) return null;
            const iface = &session.resolution.interfaces[other.int()];
            if (d.rhs >= iface.values.len) return null;
            return .{
                .module = session.interner.slice(session.graph.moduleName(other)),
                .name = session.interner.slice(iface.symbols[@backingInt(iface.values[d.rhs].name)]),
            };
        },
        .top => {
            if (session.graph.modulePackage(m) != .platform) return null;
            if (d.lhs >= b.decls.len) return null;
            return .{
                .module = session.interner.slice(session.graph.moduleName(m)),
                .name = session.interner.slice(b.symbol(b.decls[d.lhs].name)),
            };
        },
        else => return null,
    }
}

/// The entry file a platform gets when its manifest does not name one
/// (`backend.md` §2, rule 1; `boundary.md` §5.2).
///
/// The leading `_` is load-bearing and not a style: a module path segment
/// must be an upper identifier (`SourceStore.isUpperIdent`), so no module
/// can ever be written to a file whose name starts with `_`. It used to be
/// `main.mjs`, which the module `Main` folds onto exactly.
pub const default_entry_file = "_main.mjs";

/// Output directory of the `core` package. Reserved, and `_`-prefixed for
/// `default_entry_file`'s reason: a user module `Core.List` is legal and
/// lands on `Core/List.mjs`.
pub const core_dir = "_core/";
/// The build's one derived-comparison engine. A `_` name inside
/// `_core/`, which no module file can take (§2, rule 1).
pub const derived_runtime_path = core_dir ++ "_derived.mjs";
const derived_runtime_source = @embedFile("derived_runtime.mjs");
const derived_runtime_compact = @embedFile("derived_runtime.min.mjs");
/// `_core/_sanitize.mjs`: the list sanitiser (`src/js/sanitize_runtime.mjs`,
/// `ownership-v2.md` §7.3), written only under `--sanitize-lists` and only
/// when a module written imports it.
pub const sanitize_runtime_path = core_dir ++ "_sanitize.mjs";
const sanitize_runtime_source = @embedFile("sanitize_runtime.mjs");

/// Output directory of the platform package, its siblings and its runtime.
/// Reserved for `core_dir`'s reason: `Platform.Node` is a legal module name.
pub const platform_dir = "_platform/";

/// A file the build must copy out verbatim: a sibling `.js`, or a
/// platform's runtime. Embedded copies come from the binary; anything else
/// is read from disk.
pub const Asset = struct {
    /// Path as the `SourceStore` spells it (`core/Basics.js`).
    path: []const u8,
    bytes: []const u8,
};

pub const Options = struct {
    out_dir: []const u8,
    platform: Platform,
    /// Files embedded in the compiler binary, by store path.
    embedded: []const Asset,
    /// `--library` (§2): no `main` is required and no entry file is
    /// written, and §9's root set is every name the root package's modules
    /// export rather than `main` alone. It is not a second output mode — a
    /// library build emits the same `.mjs` per module as any other — and it
    /// never changes WHETHER elimination runs, only what it starts from.
    library: bool = false,
    /// `--release` (§2, §9's *The release optimiser*): local dead-binding
    /// elimination, short names, compact printing and joined `const` runs,
    /// all four between `Lower.lower` and `Print.print`. **Development
    /// output does not move by one byte**, which is what makes "a golden
    /// moved" a finding rather than a blessing for the whole slice.
    release: bool = false,
    /// `--allow-debug`, the hidden test-only flag (`src/Cli.zig`): turn off
    /// §9's refusal of a `--release` build that reaches `core/Debug`, and
    /// nothing else. It changes no emitted byte in either mode; it exists so
    /// that the corpus's `--release` second pass can keep running the
    /// fixtures whose instrument is `Debug.log`.
    allow_debug: bool = false,
    /// `--writes-no-share`, hidden and test-only (`src/Cli.zig`): the
    /// write-set pass shares no call's facts (`Writes.Input.share`).
    writes_no_share: bool = false,
    /// `--test-hooks`, the hidden test-only flag (`src/Cli.zig`): what
    /// `Js.testHooks ()` is (`backend.md` §4, *`Js.testHooks` is the
    /// build's test hooks*); a platform's test hooks are in the build only
    /// with it.
    test_hooks: bool = false,
    /// `--sanitize-records`, the hidden test-only flag (`src/Cli.zig`,
    /// `Lower.Input.sanitize_records`).
    sanitize_records: bool = false,
    /// `--sanitize-lists`, the hidden test-only flag (`src/Cli.zig`,
    /// `Lower.Input.sanitize_lists`, `ownership-v2.md` §7.3).
    sanitize_lists: bool = false,
    /// `--schema-shapes`: shapes for every validator run with one (true),
    /// or for none (false), whatever the count; null, the count decides.
    schema_shapes: ?bool = null,
    /// `--fuzz`, the hidden test-only flag (`src/Cli.zig`;
    /// `browser-direct.md` §8.3): a program lowering makes each mounted
    /// program's messages reachable as values from outside the page
    /// (`beni_markup.Build.fuzz`). Nothing else changes.
    fuzz: bool = false,
    /// `--points-to-largest`, the hidden flag (`src/Cli.zig`): after the
    /// release specialiser, one line naming the var of fact 3 that held the
    /// most sites (`Result.points_to`). No emitted byte changes.
    /// `--check-call-graph`, the hidden flag (`src/Cli.zig`): the release
    /// specialiser poisons every function body its call graph did not reach
    /// (`Spec.Input.check_call_graph`). Tests only.
    check_call_graph: bool = false,
    points_to_largest: bool = false,
    /// `--rep-keys`, the hidden flag (`src/Cli.zig`): under `--release`, the
    /// representation keys lowering wrote (`Result.rep_keys`). No emitted
    /// byte changes.
    rep_keys: bool = false,
    /// §11: a `.mjs.map` beside every module this build emits, and the
    /// `//# sourceMappingURL=` line that names it. On by default in a
    /// development build; under `release` only when asked for, and then
    /// the one scope-hoisted file has one map of its own (§11.2).
    source_maps: bool = false,
    /// Which tree of a prerendering build this is (`prerender.md` §5.1; a
    /// program prerenders when its `main` says so, §5.2): none, the
    /// prerender tree, or the client tree with what running the prerender
    /// tree gave.
    prerender: Prerender = .none,
    /// A prerendering build's: the project's `"build"."origin"`, null when
    /// it names none (`prerender.md` §7.3), and the lowering's
    /// `Build.address`, the origin with the base after it, its last `/`
    /// left out.
    origin: ?[]const u8 = null,
    address: []const u8 = "",
    /// The project's `"trustedTypes": true` (`frontend.md` §10.1), handed
    /// to the lowering as `Build.trusted_types` (`boundary.md` §9.4.7).
    trusted_types: bool = false,
    /// A prerendering build's: whether the program `main` prerenders is a
    /// `Named.routed` constructor's, which needs `origin`
    /// (`prerender_needs_origin`).
    routed: bool = false,
    /// The app's root, whose `beni.json` `prerender_needs_origin` is
    /// reported against.
    app_root: []const u8 = ".",
    /// A prerendering build's: `main` says `Browser.prerenderData`, so the
    /// routes and each page's value are the data program's (`prerender.md`
    /// §8): each page holds its value's script, and `index.html` is the
    /// page of `/` or not written.
    data: bool = false,
};

/// The trees of a prerendering build (`prerender.md` §5.1).
pub const Prerender = union(enum) {
    /// A build that does not prerender: the page shell's `{{view}}` is
    /// replaced with nothing.
    none,
    /// The prerender tree (§5.1 item 1): the lowering writes each program
    /// site's render function in place of its mount, the entry file is
    /// `prerender_entry`, which exports the routes and the render function
    /// and runs nothing, and no page is written — the shell is read and
    /// checked, so a shell the client build would refuse is refused first.
    tree,
    /// The client tree (§5.1 item 3), and what running the prerender tree
    /// gave: the page's view, or why there is none, which is the build's
    /// failure.
    client: Outcome,
    /// A data site built with the hidden `--no-prerender` (`prerender.md`
    /// §8.10): each route's page holds its value and no view, and the client
    /// is the one a program that does not prerender gets, which mounts
    /// fresh from the value.
    fresh: Outcome,

    pub const Outcome = union(enum) {
        /// Each route's page, in the list's order (`prerender.md` §5.4).
        pages: []const Page,
        /// No `node` on `PATH` (§5.1, `prerender_needs_node`).
        needs_node,
        /// The run failed (§5.5, `prerender_failed`): the route with no
        /// record (null: the route list), and why, in prose.
        failed: struct { route: ?[]const u8, why: []const u8 },
        /// The site's schema cannot decode a route's text (§8.5 item 5,
        /// `prerender_data_invalid`): the route, and each issue as a line.
        invalid: struct { route: []const u8, issues: []const []const u8 },
    };

    /// A route's page: the route, the HTML of its first render for the
    /// shell's `{{view}}`, and a document's title for `{{title}}`, null for
    /// a program that has none (`prerender.md` §7.5); a data site's, the
    /// text of its value, as the page holds it (§8.6).
    pub const Page = struct { route: []const u8, html: []const u8, title: ?[]const u8 = null, data: ?[]const u8 = null };

    pub fn mode(p: Prerender) beni_markup.Build.Prerender {
        return switch (p) {
            .none, .fresh => .none,
            .tree => .tree,
            .client => .client,
        };
    }
};

/// The prerender tree's entry file (`prerender.md` §5.1 item 2): an ES
/// module that exports `routes`, the list of routes in order, and
/// `render`, the program's render function, and runs nothing, so an engine
/// that runs ES modules and nothing else can run it. `_` begins it, as every
/// name the compiler reserves in an output tree (`backend.md` §2, rule 1).
pub const prerender_entry = "_prerender.mjs";

/// What a page shell writes where the program's prerendered view goes
/// (`prerender.md` §5.3).
pub const view_placeholder = "{{view}}";

/// What a page shell writes where a prerendered page's title goes
/// (`prerender.md` §7.5).
pub const title_placeholder = "{{title}}";

/// Why `route` breaks `prerender.md` §7.4's rules, in prose, or null.
pub fn routeFault(route: []const u8) ?[]const u8 {
    if (route.len == 0 or route[0] != '/') return "it does not begin with `/`";
    for (route) |c| if (c >= 0x80) return "it holds a character outside ASCII, whose case a file system may fold in ways the build cannot check";
    var segments = std.mem.splitScalar(u8, route[1..], '/');
    var first = true;
    while (segments.next()) |segment| {
        const last = segments.peek() == null;
        if (segment.len == 0 and !last) return "it has an empty segment";
        if (segment.len == 0 and last and !first) break;
        if (std.mem.eql(u8, segment, ".") or std.mem.eql(u8, segment, "..")) return "it has a segment `.` or `..`";
        for (segment) |c| {
            if (std.ascii.isAlphanumeric(c) or c == '-' or c == '.' or c == '_' or c == '~') continue;
            return "it holds a character a URL path escapes";
        }
        if (first and segment.len != 0 and segment[0] == '_') return "its first segment begins with `_`";
        first = false;
    }
    return null;
}

/// The file under `--out` a checked route's page is written to
/// (`prerender.md` §7.4): a route ending in `/` is the directory's
/// `index.html`, any other its path with `.html` after it.
pub fn routeFile(a: Allocator, route: []const u8) Allocator.Error![]const u8 {
    const path = route[1..];
    if (path.len == 0 or path[path.len - 1] == '/') return std.fmt.allocPrint(a, "{s}index.html", .{path});
    return std.fmt.allocPrint(a, "{s}.html", .{path});
}

pub const Result = struct {
    /// Owned; messages are gpa-owned.
    diagnostics: []const Item,
    /// Files written, for the profile counter and the summary line.
    files_written: u32,
    bytes_written: u64,
    /// Owned. `Options.points_to_largest`'s lines, for stderr; empty else.
    points_to: []const u8 = &.{},
    /// Owned. `Options.rep_keys`' text, for stdout; empty else.
    rep_keys: []const u8 = &.{},

    pub fn deinit(r: *Result, gpa: Allocator) void {
        gpa.free(r.points_to);
        gpa.free(r.rep_keys);
        for (r.diagnostics) |d| gpa.free(d.message);
        gpa.free(r.diagnostics);
        r.* = undefined;
    }
};

pub const Error = error{
    /// A file could not be written. `io_failure` says which.
    OutputPath,
    /// `--out`'s record exists and could not be read. `io_failure` says
    /// why.
    OutputRecordUnreadable,
} || Allocator.Error;

/// Check the platform contract and emit. `scratch` is an arena the caller
/// resets afterwards; nothing here frees individually.
pub fn run(
    gpa: Allocator,
    scratch: Allocator,
    session: *Session,
    options: Options,
    io_failure: *?Session.IoFailure,
) Error!Result {
    session.entry_plan.reset();
    var e: Emitter = .{
        .gpa = gpa,
        .scratch = scratch,
        .session = session,
        .options = options,
        .io_failure = io_failure,
    };
    errdefer for (e.diagnostics.items) |d| gpa.free(d.message);
    defer {
        // The write-set pass is freed by `buildDirect`; a refusal before it
        // leaves the pass alive.
        if (e.writes) |w| w.deinit();
        for (e.owned.items) |text| gpa.free(text);
        e.owned.deinit(gpa);
        for (e.piece_arenas.items) |arena| arena.deinit();
        e.piece_arenas.deinit(gpa);
    }

    // §2's rule 1, on the one part of the output shape a platform declares
    // (`boundary.md` §5.2). First, and before the entry-point search: a
    // platform whose manifest names an impossible entry file is broken
    // whatever the program does, and `--library` — which writes no entry
    // file at all — must not be the way to find out it is fine.
    if (options.platform.obsolete_host_root) |root| try e.reportInFile(.obsolete_host_promise, .{ .path = try std.fmt.allocPrint(scratch, "{s}/beni.json", .{root}) }, "The platform-wide `host: page` promise is obsolete. Declare `entryHost: window` for the page entry; entryKinds supply each worker realm. EntryHost checks every entry separately.", .{});
    try e.checkEntryFileName();
    try e.checkEntryExports();
    try e.checkLowering();
    try e.checkForeignShapes();
    try e.checkSiblings();
    try e.checkMarkupRuntime();
    try e.checkEntryKinds();
    // A library has no entry point and is not asked for one (§2): the
    // search is off, so `missing_main` does not fire and a `main` that
    // happens to be there is not type-checked against the platform's
    // `Program`. It is still EXPORTED and still a root, because §5's export
    // list has the entry declaration in it and §9 roots a library at its
    // export list — `Reach.collectRoots` says why at length.
    const entry = if (options.library) null else try e.findEntry();
    if (e.hasErrors() or (entry == null and !options.library)) return e.nothingWritten(gpa);
    if (session.entry_plan.selected != .none) {
        e.options.platform.entry_host = session.entry_plan.kinds.get(@backingInt(session.entry_plan.selected)).realm;
        e.options.platform.page = false;
    }

    // §9's reachability walk, between `findEntry` and `emitModules` and
    // BEFORE lowering: an unreachable declaration is then never lowered at
    // all, so the pass pays for itself in emit time rather than costing
    // anything.
    var pool: Emitter.Workers = try .init(gpa, session.io, e.workerCount());
    defer pool.deinit();
    e.pool = &pool;
    e.extra_roots = try e.withFuzzRoots(try e.coarseRuntimeRoots());
    // Which of `core/List`'s core-private values this build's core
    // declares: every module that would import one it lacks says so.
    {
        var declared: Lower.CorePrivate = @splat(false);
        for ([_]InternPool.WellKnown{ .List, .Ref }) |owner| {
            if (e.graph().lookup(.core, owner.symbol())) |m| Lower.corePrivateDeclared(&declared, owner, e.bir(m));
        }
        e.core_private = declared;
    }
    // Which modules write their record updates in place (§31.10).
    {
        const clean = try e.scratch.alloc(bool, e.session.graph.count());
        for (clean, 0..) |*c, i| c.* = e.recordsInPlaceChecked(i);
        e.clean_modules = clean;
    }
    // Whether the checker checked every module of the program whole: then every
    // caller of every write was checked (§7.3, the sanitiser's trap says so).
    e.callers_checked = for (e.session.checked.channels) |c| {
        if (!c.clean) break false;
    } else true;
    // The write-set pass, for a lowering that compiles programs whole
    // (`boundary.md` §9.4.6, version 1.7), before reachability: the pieces
    // it lifts are nodes of the walk (`browser-inline.md` §7).
    if (options.platform.lowering) |name| if (findLowering(name)) |lw| if (lw.program != null) {
        try e.runWrites();
        try e.findLifts();
        try e.cutPrerender();
        if (lw.constructs) try e.cutConstructors(lw);
    };
    try e.workerDiscoveryReach(entry);
    try e.planWorkers(entry);
    try e.directWorkerWire(entry);
    if (e.workerHostModule() != null) {
        e.extra_roots = try e.withFuzzRoots(try e.coarseRuntimeRoots());
        try e.walk();
    }
    if (entry) |root| try e.checkEntryRealm(root);
    if (e.hasErrors()) return e.nothingWritten(gpa);
    try e.shareValidators();

    // `boundary.md` §9.2: a markup primitive that survives needs the markup
    // runtime of a lowering, and a chain that names none has nothing to
    // bind it to.
    try e.refuseMarkupWithoutLowering();
    if (e.hasErrors()) return e.nothingWritten(gpa);

    // §9's *The release optimiser*: a `--release` build that still reaches
    // `Debug` is refused (the owner's decision, 2026-09-19). Here and not
    // earlier, because reachability is what "this build uses it" means; here
    // and not later, because nothing may be lowered or written.
    if (options.release and !options.allow_debug) {
        try e.refuseDebug();
        if (e.hasErrors()) return e.nothingWritten(gpa);
    }

    try e.openDebugContext();

    // Everything is produced into `pending` first and written afterwards.
    // A diagnostic can still appear here — `?` is not compiled yet
    // (backend.md §1) and says so — and a build that wrote half its modules
    // before finding out would leave an `out/` that looks fresh and is not.
    // Nothing is emitted until the whole project is known to emit.
    try e.emitModules(entry);
    // `prerender.md` §8.4: the schema of a page's value, statically known and
    // pure.
    try e.checkDataSchema();
    // A module the lowering refused (`not_implemented`) roots none of the
    // runtime the entry would import, so a release build cannot spell it.
    if (e.hasErrors()) return e.nothingWritten(gpa);
    // A scope-hoisted build wrote the hand-written files and the entry into
    // its one file already (§9, *One scope-hoisted file under `--release`*).
    if (!e.hoisted) {
        try e.copyAssets();
        if (entry) |at| try e.emitEntry(at);
    }
    // §2's page shell, beside the entry file, in either layout.
    if (entry) |at| try e.emitShell(at);
    try e.emitDirectPlan();
    try e.emitWorkers();
    if (e.hasErrors()) return e.nothingWritten(gpa);
    // §2's rule 2, with everything produced and nothing written yet.
    try e.checkOutputPaths();
    if (e.hasErrors()) return e.nothingWritten(gpa);
    // A symbolic link where the build would write is somebody else's, and
    // writing its path would write wherever it points.
    try e.refuseLinks();
    if (e.hasErrors()) return e.nothingWritten(gpa);
    // §2's record, read before the first byte is written: a
    // `_manifest.txt` that is not beni's is somebody's file.
    const previous = try e.readRecord();
    if (e.hasErrors()) return e.nothingWritten(gpa);

    const write_token = session.profile.begin();
    try e.flush(previous);
    session.profile.end(0, write_token, .write, Profile.Event.no_file, 0);
    return .{
        .diagnostics = try e.diagnostics.toOwnedSlice(gpa),
        .files_written = e.files_written,
        .bytes_written = e.bytes_written,
        .points_to = try e.points_to.toOwnedSlice(gpa),
        .rep_keys = try e.rep_key_text.toOwnedSlice(gpa),
    };
}

/// `boundary.md` §4's four checks with nothing emitted: what
/// `beni check --platform=<name>` runs after the check phases
/// (`frontend.md` §1).
///
/// It is the front half of `run` and nothing else — no entry-point search,
/// no elimination, no lowering, no output directory. The entry point is half
/// of a BUILD pair (§5.3) and `check` is handed paths; the four checks are
/// not, because a `foreign_arity_mismatch` is a defect of the module and its
/// sibling wherever it is found, and it is exactly what a pre-commit check
/// exists to catch. `options.out_dir` is unused here and nothing is written.
///
/// Diagnostics are owned by the caller, messages included, like `run`'s.
pub fn checkContract(gpa: Allocator, scratch: Allocator, session: *Session, options: Options) Allocator.Error![]const Item {
    var io_failure: ?Session.IoFailure = null;
    session.entry_plan.reset();
    var e: Emitter = .{
        .gpa = gpa,
        .scratch = scratch,
        .session = session,
        .options = options,
        .io_failure = &io_failure,
    };
    errdefer for (e.diagnostics.items) |d| gpa.free(d.message);
    // A broken platform is broken for `check` too, and this is the check a
    // platform author runs before committing (`frontend.md` §1).
    if (options.platform.obsolete_host_root) |root| try e.reportInFile(.obsolete_host_promise, .{ .path = try std.fmt.allocPrint(scratch, "{s}/beni.json", .{root}) }, "The platform-wide `host: page` promise is obsolete. Declare `entryHost: window` for the page entry; entryKinds supply each worker realm. EntryHost checks every entry separately.", .{});
    try e.checkEntryFileName();
    try e.checkEntryExports();
    try e.checkLowering();
    try e.checkForeignShapes();
    try e.checkSiblings();
    try e.checkMarkupRuntime();
    try e.checkEntryKinds();
    // Entry reachability is needed only when this check can reach a worker
    // launch. Ordinary checks keep their existing declaration-only path.
    if (!e.hasErrors() and session.entry_plan.launches.len != 0) {
        var entry: ?Emitter.Entry = null;
        var multiple = false;
        for (0..e.graph().count()) |mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            if (e.graph().modulePackage(m) != .app) continue;
            const b = e.bir(m);
            for (b.decls, 0..) |d, di| {
                if (d.kind != .value or b.symbol(d.name) != InternPool.WellKnown.main.symbol()) continue;
                if (entry != null) multiple = true else entry = .{ .module = m, .decl = @fromBackingInt(@intCast(di)) };
            }
        }
        if (multiple) entry = null;
        e.options.library = entry == null;
        var pool: Emitter.Workers = try .init(gpa, session.io, e.workerCount());
        defer pool.deinit();
        e.pool = &pool;
        e.extra_roots = try e.coarseRuntimeRoots();
        try e.workerDiscoveryReach(entry);
        var found: std.ArrayList(u32) = .empty;
        try e.discoverWorkers(entry, &found);
    }
    return e.diagnostics.toOwnedSlice(gpa);
}

/// Version 1.8 of the program hook (`boundary.md` §9.4.6): each `For` of one
/// program's `view`, and what each key's write set does to its rows
/// (`browser-direct.md` §6.2, as amended for S2), read off the write-set
/// pass while it is alive. A row group is called at one row for a read
/// bound to the row's own item, on every row otherwise (`write-sets.md`'s
/// amendment *which `[*]` is a row's own*).
/// A program's read sets, numbered in the order they are met: equal reads
/// and equal bound depths are one group, found by a hash of both.
const GroupNumbers = struct {
    a: std.mem.Allocator,
    reads: std.ArrayList([]const u32) = .empty,
    by: std.StringHashMapUnmanaged(u32) = .empty,

    fn of(g: *GroupNumbers, reads: []const u32, bounds: []const u8) !u32 {
        // The key: the reads' count, the reads, then the bounds, so no two
        // pairs spell one key.
        const len: u32 = @intCast(reads.len);
        const key = try std.mem.concat(g.a, u8, &.{ std.mem.asBytes(&len), std.mem.sliceAsBytes(reads), bounds });
        const slot = try g.by.getOrPut(g.a, key);
        if (!slot.found_existing) {
            slot.value_ptr.* = @intCast(g.reads.items.len);
            try g.reads.append(g.a, reads);
        }
        return slot.value_ptr.*;
    }
};

/// Per key, the groups its write set conflicts with (`write-sets.md` §2.5),
/// and per group whether any key's does — found from an index of the reads
/// by their first step, so a key is checked against the groups that read
/// under what it writes and not against every group: linear in the pairs
/// that may conflict, where the matrix was `groups × keys`.
fn sparseConflicts(a: std.mem.Allocator, w: *const Writes, groups: []const []const u32, key_writes: []const []const Writes.Write) !struct { key_groups: []const []const u32, written: []const bool } {
    // Where a read can be met: under one first step from ρ, at ρ itself, or
    // anywhere (a read of the host, of another root, or one whose first step
    // is a position, which may coincide with any).
    // The groups under each first step, by the step's path: a column of
    // the pass's paths, each a bucket's number or `none`.
    const bucket_of = try a.alloc(u32, w.pathCount());
    @memset(bucket_of, Writes.none);
    var under: std.ArrayList(std.ArrayList(u32)) = .empty;
    var at_root: std.ArrayList(u32) = .empty;
    var anywhere: std.ArrayList(u32) = .empty;
    for (groups, 0..) |g, gi| {
        const group: u32 = @intCast(gi);
        for (g) |r| switch (readPlace(w, r)) {
            .step => |s| {
                if (bucket_of[s] == Writes.none) {
                    bucket_of[s] = @intCast(under.items.len);
                    try under.append(a, .empty);
                }
                try under.items[bucket_of[s]].append(a, group);
            },
            .root => try at_root.append(a, group),
            .anywhere => try anywhere.append(a, group),
        };
    }
    const key_groups = try a.alloc([]const u32, key_writes.len);
    const written = try a.alloc(bool, groups.len);
    @memset(written, false);
    // Per group, the last key it was checked for: each pair once.
    const seen = try a.alloc(u32, groups.len);
    @memset(seen, std.math.maxInt(u32));
    var found: std.ArrayList(u32) = .empty;
    for (key_writes, key_groups, 0..) |kw, *out, ki| {
        const k: u32 = @intCast(ki);
        found.clearRetainingCapacity();
        const check = struct {
            fn group(ww: *const Writes, all: []const []const u32, ws: []const Writes.Write, gi: u32, key: u32, seen_: []u32, into: *std.ArrayList(u32), al: std.mem.Allocator) !void {
                if (seen_[gi] == key) return;
                seen_[gi] = key;
                for (all[gi]) |r| if (ww.conflicts(r, ws)) return into.append(al, gi);
            }
        }.group;
        for (anywhere.items) |gi| try check(w, groups, kw, gi, k, seen, &found, a);
        for (kw) |wr| {
            const place = writePlace(w, wr.path);
            // A `value` write conflicts with a read of ρ whole, which it is
            // under; a `node` write only with a read of its own length.
            if (place == .root or wr.kind == .value) for (at_root.items) |gi| try check(w, groups, kw, gi, k, seen, &found, a);
            switch (place) {
                .step => |s| if (bucket_of[s] != Writes.none) for (under.items[bucket_of[s]].items) |gi| try check(w, groups, kw, gi, k, seen, &found, a),
                // A `value` write of ρ, or one under a position: every group.
                .root => if (wr.kind == .value) for (0..groups.len) |gi| try check(w, groups, kw, @intCast(gi), k, seen, &found, a),
                .anywhere => for (0..groups.len) |gi| try check(w, groups, kw, @intCast(gi), k, seen, &found, a),
            }
        }
        std.mem.sort(u32, found.items, {}, std.sort.asc(u32));
        out.* = try a.dupe(u32, found.items);
        for (found.items) |gi| written[gi] = true;
    }
    return .{ .key_groups = key_groups, .written = written };
}

const Place = union(enum) { step: u32, root, anywhere };

/// Where read `r` is, for `sparseConflicts`: a tag read is where the path it
/// reads the tag of is.
fn readPlace(w: *const Writes, r: u32) Place {
    const p = if (w.isTagRead(r)) w.pathParent(r) else r;
    return writePlace(w, p);
}

/// The first step of path `p` from ρ, when it is a field, a component or a
/// constructor — steps two paths share exactly when their first steps are
/// one interned path — else ρ itself, or anywhere.
fn writePlace(w: *const Writes, p: u32) Place {
    if (w.rootOf(p) != Writes.rho_path) return .anywhere;
    if (w.pathLen(p) == 0) return .root;
    var first = p;
    while (w.pathLen(first) > 1) first = w.pathParent(first);
    return switch (w.pathKind(first)) {
        .field, .tuple, .ctor => .{ .step = first },
        else => .anywhere,
    };
}

const DirectLists = struct {
    e: *Emitter,
    w: *Writes,
    prog: *const Writes.Program,
    key_writes: []const []const Writes.Write,
    /// Per hole of `prog`: its group number.
    group_of: []const u32,
    /// Per hole of `prog`, in its order: what the lowering reads.
    holes: []Lower.Direct.Hole,
    /// Per group: some key conflicts with it, as `Lower.Direct.Program.written`.
    written: []const bool,
    out: std.ArrayList(Lower.Direct.List) = .empty,
    indices: std.ArrayList(Lower.Direct.IndexRecipe) = .empty,
    /// The pass's index symbol each of `indices` is.
    index_syms: std.ArrayList(u32) = .empty,
    /// Version 1.9: per edit of the `editsOf` being built, the reads that
    /// make a visit of every row (`Lower.Direct.List.causes`).
    causes: std.ArrayList(std.ArrayList(?[]const Lower.Direct.IndexStep)) = .empty,
    /// Per hole of `prog`: the holes whose `list` it is, in order. Made
    /// once by `build`, so that each `For`'s edits read its own holes and
    /// not every hole of the program: on a page that shows a tree of
    /// pieces, a scan of thousands of holes per `For` per key (#3236).
    in_list: []const []const u32 = &.{},
    /// `meets`'s answers, by read, key and write.
    met: std.AutoHashMapUnmanaged([3]u32, bool) = .empty,

    const Index = beni_markup.Program.Index;
    const Edit = beni_markup.Program.Edit;
    const none = Writes.none;

    fn arena(d: *DirectLists) Allocator {
        return d.e.scratch;
    }

    fn build(d: *DirectLists) !void {
        const holes = d.prog.vholes;
        const counts = try d.arena().alloc(u32, holes.len);
        @memset(counts, 0);
        for (holes) |h| if (h.list < holes.len) {
            counts[h.list] += 1;
        };
        const in_list = try d.arena().alloc([]u32, holes.len);
        for (in_list, counts) |*x, c| x.* = try d.arena().alloc(u32, c);
        @memset(counts, 0);
        for (holes, 0..) |h, hi| if (h.list < holes.len) {
            in_list[h.list][counts[h.list]] = @intCast(hi);
            counts[h.list] += 1;
        };
        d.in_list = in_list;
        for (holes, 0..) |h, li| {
            if (h.kind != .each or (h.form != .for_keyed and h.form != .for_positional)) continue;
            // The `For`s around this one, outermost first, then this one.
            var chain: std.ArrayList(u32) = .empty;
            var at: u32 = @intCast(li);
            while (at != none and chain.items.len <= 16) : (at = holes[at].list) try chain.insert(d.arena(), 0, at);
            const per_key = try d.arena().alloc([]const Edit, d.key_writes.len);
            const per_key_causes = try d.arena().alloc([]const []const ?[]const Lower.Direct.IndexStep, d.key_writes.len);
            for (per_key, per_key_causes, 0..) |*edits, *causes, k| {
                edits.* = try d.editsOf(chain.items, k);
                const out = try d.arena().alloc([]const ?[]const Lower.Direct.IndexStep, d.causes.items.len);
                for (out, d.causes.items) |*o, c| o.* = c.items;
                causes.* = out;
            }
            try d.out.append(d.arena(), .{
                .module = h.module,
                .token = h.token,
                .path = try d.arena().dupe(u64, h.path),
                .exact = h.each_path != none,
                .baked = try d.bake(@intCast(li), chain.items.len),
                .edits = per_key,
                .causes = per_key_causes,
            });
        }
        std.mem.sort(Lower.Direct.List, d.out.items, {}, struct {
            fn less(_: void, x: Lower.Direct.List, y: Lower.Direct.List) bool {
                return Lower.Direct.placeLess(x.module, x.token, x.path, y.module, y.token, y.path);
            }
        }.less);
    }

    /// The `Program.Index` of index symbol `s`.
    fn index(d: *DirectLists, s: u32) !Index {
        if (s == Writes.sym_star) return .every;
        if (s == Writes.sym_unknown) return .unknown;
        for (d.index_syms.items, 0..) |x, i| if (x == s) return @fromBackingInt(@intCast(i));
        try d.index_syms.append(d.arena(), s);
        try d.indices.append(d.arena(), try d.recipe(s));
        return @fromBackingInt(@intCast(d.indices.items.len - 1));
    }

    /// How a handler evaluates index symbol `s` (`browser-direct.md` §6.2,
    /// as amended for S2): an integer; a path of the message's constructor
    /// fields, then fields and tuple components; a path of the old model
    /// through fields and tuple components. Anything else it cannot.
    fn recipe(d: *DirectLists, s: u32) !Lower.Direct.IndexRecipe {
        const w = d.w;
        switch (w.symKind(s)) {
            .lit => return .{ .literal = w.symLit(s) },
            .expr => {},
            else => return .unknown,
        }
        const t = w.symWord(s, 3);
        if (w.termTag(t) != .same) return .unknown;
        const p = w.termWord(t, 1);
        var buf: [Writes.k_limit + 1]u32 = undefined;
        const all = w.steps(p, &buf);
        var out: std.ArrayList(Lower.Direct.IndexStep) = .empty;
        var first: usize = 0;
        var field: u32 = 0;
        const root = w.pathKind(w.rootOf(p));
        switch (root) {
            .mu => {
                if (all.len == 0 or w.pathKind(all[0]) != .ctor) return .unknown;
                field = w.pathB(all[0]);
                first = 1;
            },
            .rho => {},
            else => return .unknown,
        }
        for (all[first..]) |st| switch (w.pathKind(st)) {
            .field => try out.append(d.arena(), .{ .field = w.pathA(st) }),
            .tuple => try out.append(d.arena(), .{ .tuple = w.pathA(st) }),
            else => return .unknown,
        };
        return if (root == .mu) .{ .message = .{ .field = field, .steps = out.items } } else .{ .model = out.items };
    }

    /// The index `w` takes at list path `p`'s element step — when it
    /// passes through an element of the list — or null.
    fn through(d: *DirectLists, path: u32, p: u32) !?Index {
        const w = d.w;
        if (p == none) return null;
        if (w.pathLen(path) <= w.pathLen(p) or !w.mayPrefix(p, path)) return null;
        var buf: [Writes.k_limit + 1]u32 = undefined;
        const st = w.steps(path, &buf)[w.pathLen(p)];
        return switch (w.pathKind(st)) {
            .index => try d.index(w.pathA(st)),
            .star => .every,
            else => null,
        };
    }

    /// Key `k`'s edits of the last `For` of `chain`.
    fn editsOf(d: *DirectLists, chain: []const u32, k: usize) ![]const Edit {
        const w = d.w;
        const holes = d.prog.vholes;
        const n = chain.len;
        const li = chain[n - 1];
        const list = holes[li];
        const writes = d.key_writes[k];
        var out: std.ArrayList(Edit) = .empty;
        // Whether every `For` of the chain is exact: only then can a write
        // name the rows it is in by index.
        var addressed = true;
        for (chain) |c| if (holes[c].each_path == none) {
            addressed = false;
        };
        const keyed = list.form == .for_keyed;
        d.causes = .empty;
        // The list's own shape, and its elements' writes.
        if (addressed) for (writes, 0..) |wr, j| {
            var outer: std.ArrayList(Index) = .empty;
            var inside = true;
            var set_above = false;
            for (chain[0 .. n - 1]) |c| {
                const x = try d.through(wr.path, holes[c].each_path) orelse {
                    // `List.set` on a list around this one: the row it
                    // sets shows another item, whose list this is.
                    const pc = holes[c].each_path;
                    if (wr.kind == .value and wr.edit == .set and wr.s1 != none and w.pathLen(wr.path) == w.pathLen(pc) and w.mayPrefix(pc, wr.path)) {
                        try outer.append(d.arena(), try d.index(wr.s1));
                        set_above = true;
                    } else inside = false;
                    break;
                };
                try outer.append(d.arena(), x);
            }
            if (!inside) continue;
            if (set_above) {
                while (outer.items.len < n - 1) try outer.append(d.arena(), .every);
                try d.addEdit(&out, outer.items, .{ .shape = .{ .tag = .replaced } }, null);
                continue;
            }
            const p = list.each_path;
            const lw = w.pathLen(wr.path);
            const lp = w.pathLen(p);
            if (lw == lp and w.mayPrefix(p, wr.path)) {
                if (wr.kind != .value) continue;
                try d.addShape(&out, outer.items, wr);
            } else if (lw < lp and w.mayPrefix(wr.path, p)) {
                if (wr.kind != .value) continue;
                try d.addEdit(&out, outer.items, .{ .shape = .{ .tag = .replaced } }, null);
            } else if (try d.through(wr.path, p)) |at| {
                // An element write: its row's groups whose bound reads it
                // changes, and the key where it may change.
                var groups: std.ArrayList(u32) = .empty;
                for (d.in_list[li]) |hi| {
                    const h = holes[hi];
                    if (h.kind == .each) continue;
                    for (h.reads, h.bound) |r, b| {
                        if (b < n) continue;
                        if (try d.meets(r, k, j, wr)) {
                            try addGroup(d.arena(), &groups, d.group_of[hi]);
                            break;
                        }
                    }
                }
                const rekey = keyed and (list.key_path == none or w.conflicts(list.key_path, &.{wr}));
                const every = at == .every or at == .unknown;
                if (every) try d.addEdit(&out, outer.items, .{ .shape = .{ .tag = .all } }, null);
                // Even with no group to call: the row's item is what its
                // listener bodies read at the event (Q1), so it is kept current.
                // At every row it is the identity walk's (1.9's `changed`).
                try d.addEdit(&out, outer.items, .{ .rows = .{ .at = if (every) .every else at, .groups = groups.items, .rekey = rekey, .changed = every } }, null);
            }
        };
        // A derived list, or one under a derived `For`: replaced whenever a
        // write meets what its `each` reads.
        if (!addressed) for (list.reads, list.bound) |r, b| for (writes, 0..) |wr, j| {
            if (!try d.meets(r, k, j, wr)) continue;
            const outer = try d.outerOf(chain, wr, b) orelse continue;
            try d.addEdit(&out, outer, .{ .shape = .{ .tag = .replaced } }, null);
        };
        // Every row, for a row group's read not bound to the row.
        for (d.in_list[li]) |hi| {
            const h = holes[hi];
            if (h.kind == .each) continue;
            for (h.reads, h.bound) |r, b| {
                if (b >= n) continue;
                for (writes, 0..) |wr, j| {
                    if (!try d.meets(r, k, j, wr)) continue;
                    const outer = try d.outerOf(chain, wr, b) orelse continue;
                    var groups: std.ArrayList(u32) = .empty;
                    try groups.append(d.arena(), d.group_of[hi]);
                    try d.addEdit(&out, outer, .{ .rows = .{ .at = .every, .groups = groups.items } }, r);
                }
            }
        }
        return out.items;
    }

    /// Whether key `k`'s write `j`, `wr`, meets read `r`
    /// (`Writes.conflicts`), asked once per pair: a page that shows many
    /// `For`s reads the same paths in each.
    fn meets(d: *DirectLists, r: u32, k: usize, j: usize, wr: Writes.Write) !bool {
        const gop = try d.met.getOrPut(d.arena(), .{ r, @intCast(k), @intCast(j) });
        if (!gop.found_existing) gop.value_ptr.* = d.w.conflicts(r, &.{wr});
        return gop.value_ptr.*;
    }

    /// The enclosing `For`s' rows a write that meets a read bound `b` deep
    /// is in: the write's index at each of the first `b`, every row past
    /// them; null when the write is at or above one of those lists — its
    /// own edit, which makes those rows again.
    fn outerOf(d: *DirectLists, chain: []const u32, wr: Writes.Write, b: u8) !?[]const Index {
        const holes = d.prog.vholes;
        var outer: std.ArrayList(Index) = .empty;
        for (chain[0 .. chain.len - 1], 0..) |c, j| {
            if (j < b and holes[c].each_path != none) {
                try outer.append(d.arena(), try d.through(wr.path, holes[c].each_path) orelse return null);
            } else try outer.append(d.arena(), .every);
        }
        return outer.items;
    }

    fn addShape(d: *DirectLists, out: *std.ArrayList(Edit), outer: []const Index, wr: Writes.Write) !void {
        const Tag = beni_markup.Program.Tag;
        const tag: Tag = switch (wr.edit) {
            .set => .set,
            .append => .append,
            .prepend => .prepend,
            .clear => .clear,
            .insert => .insert,
            .remove_at => .remove_at,
            .swap => .swap,
            .remove_some => .remove_some,
            .permute => .permute,
            // `kept` names no shape: its element writes are their own.
            .kept, .d_kept => return,
            // A dictionary's tags (write-sets.md, amended 2026-10-25) reach
            // no `List` row: a `For` walks a `List`.
            .none, .replaced, .d_at_ins, .d_at_del, .d_at_any, .d_swap, .d_grow, .d_prune, .d_permute, .d_clear, .d_replaced => .replaced,
        };
        const one: Index = if (wr.s1 != none) try d.index(wr.s1) else .unknown;
        const two: Index = if (wr.s2 != none) try d.index(wr.s2) else .unknown;
        try d.addEdit(out, outer, .{ .shape = .{ .tag = tag, .a = one, .b = two } }, null);
    }

    /// Add an edit, merging rows at the same index under the same rows —
    /// a visit of the rows whose item changed (1.9's `changed`) only with
    /// another — and recording `cause`, the read path that makes a visit
    /// of every row, beside it (`causes`).
    fn addEdit(d: *DirectLists, out: *std.ArrayList(Edit), outer: []const Index, what: Edit.What, cause: ?u32) !void {
        for (out.items, 0..) |*x, i| {
            if (!std.mem.eql(Index, x.outer, outer)) continue;
            switch (what) {
                .shape => |s| if (x.what == .shape and std.meta.eql(x.what.shape, s)) return,
                .rows => |r| if (x.what == .rows and x.what.rows.at == r.at and x.what.rows.changed == r.changed) {
                    var groups: std.ArrayList(u32) = .empty;
                    try groups.appendSlice(d.arena(), x.what.rows.groups);
                    for (r.groups) |g| try addGroup(d.arena(), &groups, g);
                    x.what.rows.groups = groups.items;
                    x.what.rows.rekey = x.what.rows.rekey or r.rekey;
                    if (cause) |c| try d.causes.items[i].append(d.arena(), try d.causeSteps(c));
                    return;
                },
            }
        }
        try out.append(d.arena(), .{ .outer = try d.arena().dupe(Index, outer), .what = what });
        try d.causes.append(d.arena(), .empty);
        if (cause) |c| try d.causes.items[d.causes.items.len - 1].append(d.arena(), try d.causeSteps(c));
    }

    /// A read's model path as steps from ρ — fields and tuple components —
    /// or null when it is not such a path.
    fn causeSteps(d: *DirectLists, p: u32) !?[]const Lower.Direct.IndexStep {
        const w = d.w;
        if (w.rootOf(p) != Writes.rho_path) return null;
        var buf: [Writes.k_limit + 1]u32 = undefined;
        var out: std.ArrayList(Lower.Direct.IndexStep) = .empty;
        for (w.steps(p, &buf)) |st| switch (w.pathKind(st)) {
            .field => try out.append(d.arena(), .{ .field = w.pathA(st) }),
            .tuple => try out.append(d.arena(), .{ .tuple = w.pathA(st) }),
            else => return null,
        };
        return out.items;
    }

    fn addGroup(a: Allocator, groups: *std.ArrayList(u32), g: u32) !void {
        if (std.mem.indexOfScalar(u32, groups.items, g) != null) return;
        const at = for (groups.items, 0..) |x, i| {
            if (x > g) break i;
        } else groups.items.len;
        try groups.insert(a, at, g);
    }

    /// K3 (`browser-direct.md` §6, as amended for S2): the rows `init` gives
    /// a list of the view's own that no key writes, each of whose row holes
    /// no key writes either and bakes for every row — their texts set on
    /// the holes — or null.
    fn bake(d: *DirectLists, li: u32, depth: usize) !?u32 {
        const holes = d.prog.vholes;
        const list = holes[li];
        if (depth != 1 or list.each_path == none or list.init_rows.len == 0) return null;
        if (!d.static(li)) return null;
        for (d.in_list[li]) |hi| {
            const h = holes[hi];
            if (h.kind == .each or h.row_path == none or (h.kind == .child and !h.alone) or !d.static(hi)) return null;
        }
        for (d.in_list[li]) |hi| {
            const h = holes[hi];
            const texts = try d.arena().alloc(?[]const u8, list.init_rows.len);
            for (texts, list.init_rows) |*text, row| {
                // Into the build's memory: the pass's is freed before lowering.
                text.* = try d.arena().dupe(u8, (d.w.rowBake(row, h.row_path, h.kind) catch return null) orelse return null);
            }
            d.holes[hi].rows = texts;
        }
        return @intCast(list.init_rows.len);
    }

    /// No key's write set conflicts with the hole's reads.
    fn static(d: *DirectLists, hi: u32) bool {
        return !d.written[d.group_of[hi]];
    }
};

const Emitter = struct {
    gpa: Allocator,
    scratch: Allocator,
    session: *Session,
    options: Options,
    io_failure: *?Session.IoFailure,
    diagnostics: std.ArrayList(Item) = .empty,
    /// §9's answer: which declarations and derived rows this build ships.
    /// Scratch-owned, filled by `eliminate` before the first module is
    /// lowered.
    live: Reach.Result = .empty,
    worker_fingerprint: []const u8 = "",
    worker_candidates: []const WorkerEntry.Descriptor = &.{},
    deferred: []const Reach.Node = &.{},
    worker_entries: []const WorkerEntry.Descriptor = &.{},
    worker_runtime: ?EntryPlan.Value = null,
    worker_kind: EntryPlan.KindIndex = .none,
    worker_events: ?bool = null,
    output_prefix: []const u8 = "",
    /// `Lower.Input.core_private`, the same for every module of the build.
    core_private: Lower.CorePrivate = @splat(true),
    /// `Lower.Input.clean_modules`, the same for every module of the build.
    clean_modules: []const bool = &.{},
    /// `Lower.Input.callers_checked`, the same for every module.
    callers_checked: bool = false,
    /// §9 item 2's whole-program namespace: one table for the BUILD, so that
    /// an `import` specifier in one file and the `export` in another are
    /// given the same short name. Empty and unused in a dev build.
    globals: Rename.Globals = .{},
    /// `--release` of an application: the ordinals of `globals` that some
    /// file of the build imports — another module's `import`, or the entry
    /// file's of `main` (`markImported`). A module's `export` list is cut
    /// to them. Scratch-owned; empty and unused otherwise.
    imported: Print.Imported = .{},
    /// `--release`: the whole-program ordinals of names the build imports
    /// from a hand-written file — a `foreign`'s sibling export, the platform's
    /// runtime — which `Print.resolve` never writes in place of an arrow
    /// (`backend.md` §9 item 6; `markHandWritten`).
    hand_written: Print.Imported = .{},
    /// What the build produced, path and bytes, before any of it reaches
    /// the disk. Scratch-owned.
    pending: std.ArrayList(Output) = .empty,
    /// Whether a module written imports the markup runtime, which the
    /// build then copies (`backend.md` §15.1).
    uses_markup_runtime: bool = false,
    /// The runtime module (`boundary.md` §9.2, *A runtime module*), the
    /// exports it supplies, and what the markup runtime imports from it:
    /// every name, and the names its kept part mentions. Found by
    /// `checkMarkupRuntime` and `preciseRuntimeRoots`; scratch-owned.
    runtime_module: ?Graph.Index = null,
    /// The write-set pass, between `runWrites` and `buildDirect`.
    writes: ?*Writes = null,
    writes_calls: []const Writes.Call = &.{},
    writes_effects: ?Writes.Effects = null,
    writes_birs: []const *const Bir = &.{},
    /// `browser-inline.md` §7: every lifted piece of the build, and the
    /// instruction ranges reachability does not follow.
    lifts: []const Lift.Piece = &.{},
    /// `browser-inline.md` §8.4: the arenas the owners of view pieces write
    /// their facts with, one per piece, freed with the emitter.
    piece_arenas: std.ArrayList(*std.heap.ArenaAllocator) = .empty,
    cuts: []const Reach.Cut = &.{},
    lift_roots: []const Reach.Node = &.{},
    supplied: []const Lower.Markup.Supplied = &.{},
    program_names: []const []const u8 = &.{},
    program_uses: []const []const u8 = &.{},
    /// The supplied exports some module's lowering took, by name.
    module_uses: std.ArrayList([]const u8) = .empty,
    /// Reachability's roots beside the build's own (`Reach.Input`).
    extra_roots: []const Reach.Node = &.{},
    /// The validators the build shares across its schemas, as roots
    /// (`SchemaShare`): decided after the first walk, kept by every walk
    /// after it (`withShareRoots`).
    share_roots: []const Reach.Node = &.{},
    /// What every walk of the build reads (`walk`): the input `eliminate`
    /// built the edge lists from, and the lists, in the workers' `edges`
    /// arenas. A walk from other roots reads the same lists (§9,
    /// *Incrementality (M4) and chunking (§10)*).
    reach: Reach.Input = undefined,
    edges: []const Reach.ModuleEdges = &.{},
    /// Per module, whether its edge list was read from the embedded pack,
    /// which is made with no shape run (`Reach.Input.schema_shapes`).
    edges_read: []const bool = &.{},
    forwarding_foreigns: [][]Reach.ForeignProof = &.{},
    /// `--release` of an application that does not reach `Debug`: what
    /// JavaScript sees, closed before lowering (§9, *Item 4, taken up*).
    /// Null renames no field and gives no type integer tags.
    boundary: ?Fields.Boundary = null,
    /// What a typed `Debug.toString` reads its type's constructors from
    /// (§4, *`Debug.toString` reads the argument's type*): set before
    /// lowering when some module has a debug row, null otherwise.
    debug_context: ?DebugShape.Context = null,
    /// What a program lowering reads of the write-set pass
    /// (`Lower.Direct`), when the build's lowering compiles programs whole.
    direct: ?Lower.Direct = null,
    /// `--fuzz --release`: the message types JavaScript sees (`fuzzSeeds`).
    fuzz_seeds: []const Fields.Seed = &.{},
    /// The fields' short spellings, assigned after the optimiser.
    field_table: ?Fields.Table = null,
    wire_names: ?*const Fields.Table = null,
    worker_wire_direct_module: ?Graph.Index = null,
    worker_wire_direct_calls: []const Bir.Inst.Index = &.{},
    /// Whether this build is one scope-hoisted file (§9, *One scope-hoisted
    /// file under `--release`*), decided after lowering.
    hoisted: bool = false,
    /// §11: where the output tree is, in a build with maps. The hoisted
    /// file's map is placed against it at the join (§11.2).
    map_root: ?MapRoot = null,
    /// The host globals a hoisted hand-written file binds as written, which
    /// emitted code may not then write bare (`bareBlocked`).
    bare_blocked: []const []const u8 = &.{},
    /// What specialisation took as its roots, by name: `pruneOptimised`'s.
    spec_roots: []const Rename.Globals.Key = &.{},
    /// The markup runtime's exports the modules written import, in
    /// module order and with repeats: what `--release` cuts the runtime file
    /// to (§9, *Hand-written JavaScript under `--release`*). Scratch-owned.
    markup_exports: std.ArrayList([]const u8) = .empty,
    /// The program start data every module's markup lowering contributed
    /// (`boundary.md` §9.4.5), in module order. Scratch-owned.
    start: std.ArrayList(Lower.StartPair) = .empty,
    /// The printed modules in `pending`, gpa-owned: they are handed over
    /// rather than copied, and freed when the phase ends.
    owned: std.ArrayList([]u8) = .empty,
    /// The threads of every parallel step from reachability on, made by
    /// `run` before the first of them.
    pool: *Workers = undefined,
    /// The build's schema plans, read by reachability and by every
    /// module's lowering (`schema.md` §6). Set by `eliminate`.
    schema_graph: ?SchemaGraph = null,
    files_written: u32 = 0,
    bytes_written: u64 = 0,
    /// `Result.points_to`, as it is written (gpa).
    points_to: std.ArrayList(u8) = .empty,
    /// `Result.rep_keys`, as it is written (gpa).
    rep_key_text: std.ArrayList(u8) = .empty,
    /// `--release`: the build's representation keys (`RepKeys`), made
    /// once before lowering from every module's type-key artifact and
    /// read by every lowering.
    rep_keys: ?RepKeys = null,

    /// One file the build will write. `origin` is the SOURCE file the
    /// output was produced for — a module's `.beni`, a sibling's or the
    /// runtime's `.js`, or, for the entry file that no source declares, the
    /// platform's manifest. It exists for `checkOutputPaths`: a collision
    /// is a fault of two inputs and naming only the output paths would
    /// leave the reader to work out which files to rename.
    const Output = struct { path: []const u8, bytes: []const u8, origin: []const u8 };

    fn nothingWritten(e: *Emitter, gpa: Allocator) Allocator.Error!Result {
        return .{
            .diagnostics = try e.diagnostics.toOwnedSlice(gpa),
            .files_written = 0,
            .bytes_written = 0,
            .points_to = try e.points_to.toOwnedSlice(gpa),
            .rep_keys = try e.rep_key_text.toOwnedSlice(gpa),
        };
    }

    /// A `foreign` value's name and the token that declared it, so a
    /// mismatch points at the declaration and not at the module.
    const Declared = struct {
        name: []const u8,
        token: u32,
        /// Check 4's right-hand side: the hidden leading parameters of
        /// `static-dispatch-spike.md` §8.1, one per entry of this
        /// declaration's evidence list.
        evidence: u32,
        /// The parameters the annotation lists, or `null` when there is no
        /// annotation to read — the parser has already reported that, and a
        /// second diagnostic about the sibling would be noise.
        params: ?u32,
        /// Whether the annotation is a function type at all. A `foreign`
        /// that is not one binds to a VALUE, so `() => …` is wrong for it
        /// even though both sides count zero parameters.
        is_function: bool,
        /// How many of the annotation's parameters, counted from the last,
        /// are written `()`. The export may leave them out (`boundary.md`
        /// §4, check 4, as amended 2026-10-02): every call passes `null`
        /// for one, which a function that does not take it ignores.
        unit_tail: u32 = 0,

        /// Whether a function export of `written` parameters takes what
        /// the declaration promises: all of them, or all but some of its
        /// trailing `()` ones.
        fn takes(d: Declared, written: u32) bool {
            const expected = d.evidence + (d.params orelse return true);
            return written <= expected and expected - written <= d.unit_tail;
        }

        /// Whether the export has to be written as a function: a function
        /// type, or a `where` clause, which gives even a non-function one
        /// leading parameters.
        fn wantsFunction(d: Declared) bool {
            return d.is_function or d.evidence != 0;
        }
    };

    fn resolvedValue(e: *Emitter, m: Graph.Index, at: Bir.Inst.Index) ?Reach.Node {
        const b = e.bir(m);
        const d = b.instData(at);
        return switch (b.instTag(at)) {
            .top => .{ .module = m, .kind = .decl, .index = d.lhs },
            .ext_value => blk: {
                const other: Graph.Index = @fromBackingInt(d.lhs);
                if (other.int() >= e.session.resolution.provenance.len) return null;
                const p = e.session.resolution.provenance[other.int()];
                if (d.rhs >= p.value_decl.len) return null;
                break :blk .{ .module = other, .kind = .decl, .index = p.value_decl[d.rhs].int() };
            },
            else => null,
        };
    }

    fn constructorKind(e: *Emitter, m: Graph.Index, at: Bir.Inst.Index) ?EntryPlan.KindIndex {
        const b = e.bir(m);
        if (b.instTag(at) != .call) return null;
        const callee = e.resolvedValue(m, @fromBackingInt(b.instData(at).lhs)) orelse return null;
        const plan = &e.session.entry_plan;
        for (0..plan.kinds.len) |ki| {
            const k = plan.kinds.get(ki);
            if (k.launches.len == 0) continue;
            for (k.constructors.start..k.constructors.start + k.constructors.len) |ci| {
                const c = plan.constructors.get(ci).value;
                if (callee.module == c.module and callee.index == c.decl) return @fromBackingInt(@intCast(ki));
            }
        }
        return null;
    }

    // Browser workers share the page's existing private fatal path. Keep the
    // bridge in worker-bearing entries, so Rt's source (including source maps)
    // and every ordinary page remain byte-for-byte unchanged. The lowering's
    // runtime module names that path `workerStop` (stop the page as a defect
    // does) and `workerStopped` (handed how many cleanups were cut short): its
    // `stop` is not it on every platform — `browser-inline`'s unmounts the
    // page (#2794).
    fn workerHostModule(e: *const Emitter) ?Graph.Index {
        if (e.worker_runtime != null or e.worker_entries.len == 0) return null;
        if (!std.mem.eql(u8, e.options.platform.program orelse return null, "Browser.Program")) return null;
        return e.runtime_module;
    }

    fn workerHostClient(e: *Emitter) ?Graph.Index {
        if (e.workerHostModule() == null) return null;
        return e.graph().find(.platform, e.session.interner.find("Browser.Worker") orelse return null);
    }

    fn workerHostRoots(e: *Emitter, out: *std.ArrayList(Reach.Node)) !void {
        const module = e.workerHostModule() orelse return;
        const b = e.bir(module);
        for (b.decls, 0..) |d, di| {
            const name = e.session.interner.slice(b.symbol(d.name));
            if (std.mem.eql(u8, name, "workerStop") or std.mem.eql(u8, name, "workerStopped"))
                try out.append(e.scratch, .{ .module = module, .kind = .decl, .index = @intCast(di) });
        }
        if (e.workerHostClient()) |client| for (e.bir(client).decls, 0..) |d, di| {
            if (std.mem.eql(u8, e.session.interner.slice(e.bir(client).symbol(d.name)), "installHostStop"))
                try out.append(e.scratch, .{ .module = client, .kind = .decl, .index = @intCast(di) });
        };
    }

    fn workerHostBridge(e: *Emitter, text: *std.ArrayList(u8), hoisted: bool) !void {
        const module = e.workerHostModule() orelse return;
        const client = e.workerHostClient() orelse return;
        const install = try e.moduleSpelling(client, "installHostStop");
        const stop = try e.moduleSpelling(module, "workerStop");
        const stopped = try e.moduleSpelling(module, "workerStopped");
        if (hoisted) {
            try text.print(e.scratch, "{s}({s},{s});", .{ install, stop, stopped });
        } else {
            try text.print(e.scratch, "import{{{s} as __beniWorkerStop,{s} as __beniWorkerStopped}}from\"./{s}\";\nimport{{{s} as __beniInstallWorkerStop}}from\"./{s}\";\n__beniInstallWorkerStop(__beniWorkerStop,__beniWorkerStopped);\n", .{ stop, stopped, try e.outputPath(module), install, try e.outputPath(client) });
        }
    }

    fn workerDiscoveryReach(e: *Emitter, entry: ?Entry) !void {
        try e.eliminate(entry);
        if (e.hasWorkerLaunch() or e.session.entry_plan.selected != .none) {
            try e.workerCandidates();
            e.reach.deferred = e.deferred;
            var wire_types: std.ArrayList(Dispatch.TypeId) = .empty;
            for (e.worker_candidates) |descriptor| {
                if (descriptor.wire) |wire| try wire_types.appendSlice(e.scratch, wire.types);
            }
            e.reach.wire_types = wire_types.items;
            try e.walk();
        }
    }

    fn hasWorkerLaunch(e: *const Emitter) bool {
        const plan = &e.session.entry_plan;
        for (0..plan.constructors.len) |ci| {
            const value = plan.constructors.get(ci).value;
            if (e.live.decl(value.module, value.decl) or e.live.twin(value.module, value.decl)) return true;
        }
        for (0..plan.launches.len) |li| {
            const value = plan.launches.get(li).value;
            if (e.live.decl(value.module, value.decl) or e.live.twin(value.module, value.decl)) return true;
        }
        return false;
    }

    fn builtinWorkerWire(e: *Emitter) ?Graph.Index {
        const worker = e.graph().find(.platform, e.session.interner.find("Browser.Worker") orelse return null) orelse return null;
        const normalizer = e.graph().find(.platform, e.session.interner.find("Browser.WorkerWire") orelse return null) orelse return null;
        // A user-supplied platform with these module names is still user code.
        if (!e.session.store.isEmbedded(e.graph().moduleFile(worker)) or !e.session.store.isEmbedded(e.graph().moduleFile(normalizer))) return null;
        return worker;
    }

    fn encodeWorkerPrivate(e: *Emitter) bool {
        if (!e.options.release or e.worker_candidates.len == 0) return false;
        for (e.worker_candidates) |descriptor| if (!e.workerWirePlanOptional(descriptor.kind)) return false;
        return true;
    }

    fn privateWorkerModule(e: *Emitter, module: Graph.Index) bool {
        return e.encodeWorkerPrivate() and e.builtinWorkerWire() == module;
    }

    fn workerWirePlanOptional(e: *Emitter, kind: EntryPlan.KindIndex) bool {
        const runtime = e.session.entry_plan.kinds.get(@backingInt(kind)).runtime;
        const module = e.graph().find(.platform, e.session.interner.find("Browser.WorkerRuntime") orelse return false) orelse return false;
        return runtime.module == module and e.session.store.isEmbedded(e.graph().moduleFile(module)) and e.builtinWorkerWire() != null;
    }

    // A runtime shared by several connections needs the interpreter if any
    // connection in this entry can cross a representation that needs a walk.
    // Keep shared wire naming independent of this entry-local omission.
    fn directWorkerWire(e: *Emitter, entry: ?Entry) !void {
        if (e.worker_candidates.len == 0) return;
        var found = false;
        for (e.worker_candidates) |descriptor| {
            if (!e.live.decl(descriptor.module, descriptor.decl) and !e.live.twin(descriptor.module, descriptor.decl)) continue;
            const wire = descriptor.wire orelse return;
            const root = for (wire.roots) |root| {
                if (root.decl == descriptor.decl) break root;
            } else return;
            const needs = try @import("../check/Wire.zig").normalization(e.scratch, wire);
            for (wire.roles[root.roles.start..][0..root.roles.len]) |role| if (needs[role.node]) return;
            found = true;
        }
        if (!found) return;
        const worker = e.builtinWorkerWire() orelse return;
        const normalizer = e.graph().find(.platform, e.session.interner.find("Browser.WorkerWire") orelse return) orelse return;
        const normalize = for (e.bir(normalizer).decls, 0..) |d, i| {
            if (std.mem.eql(u8, e.session.interner.slice(e.bir(normalizer).symbol(d.name)), "normalize")) break i;
        } else return;
        const b = e.bir(worker);
        var calls: std.ArrayList(Bir.Inst.Index) = .empty;
        var cuts: std.ArrayList(Reach.Cut) = .empty;
        try cuts.appendSlice(e.scratch, e.cuts);
        for (b.insts.items(.tag), b.insts.items(.data), 0..) |tag, d, i| {
            if (tag != .call) continue;
            const callee = e.resolvedValue(worker, @fromBackingInt(d.lhs)) orelse continue;
            if (callee.module != normalizer or callee.index != normalize) continue;
            try calls.append(e.scratch, @fromBackingInt(@intCast(i)));
            try cuts.append(e.scratch, .{ .module = worker, .lo = d.lhs, .hi = d.lhs });
        }
        if (calls.items.len == 0) return;
        e.worker_wire_direct_module = worker;
        e.worker_wire_direct_calls = calls.items;
        e.cuts = cuts.items;
        try e.eliminate(entry);
    }

    fn workerCandidates(e: *Emitter) !void {
        if (e.session.entry_plan.launches.len == 0) return;
        var fingerprint = std.hash.Wyhash.init(1);
        fingerprint.update(if (e.options.release) "release" else "development");
        if (e.options.release and e.builtinWorkerWire() != null) fingerprint.update(@import("WorkerEncoding.zig").version);
        for (e.options.platform.entry_kinds) |kind| fingerprint.update(try std.json.Stringify.valueAlloc(e.scratch, kind.definition, .{}));
        for (0..e.graph().count()) |mi| {
            const module: Graph.Index = @fromBackingInt(@intCast(mi));
            const file = e.graph().moduleFile(module);
            fingerprint.update(e.session.interner.slice(e.graph().moduleName(module)));
            fingerprint.update(&.{0});
            fingerprint.update(e.session.store.bytes(file));
            for (e.bir(module).decls) |decl| if (decl.kind == .foreign_value) {
                if (e.readAsset(try e.siblingPath(e.session.store.path(file)))) |bytes| fingerprint.update(bytes);
                break;
            };
        }
        e.worker_fingerprint = try std.fmt.allocPrint(e.scratch, "{x:0>16}", .{fingerprint.final()});
        var out: std.ArrayList(WorkerEntry.Descriptor) = .empty;
        for (0..e.graph().count()) |mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            const b = e.bir(m);
            for (b.decls, 0..) |d, di| {
                if (d.kind != .value or d.params_start != d.params_end) continue;
                const body = d.body.unwrap() orelse continue;
                const kind = e.constructorKind(m, body) orelse continue;
                const identity = try std.fmt.allocPrint(e.scratch, "{s}/{s}/{s}", .{
                    try e.outputPath(m), e.session.interner.slice(e.graph().moduleName(m)), e.session.interner.slice(b.symbol(d.name)),
                });
                // Input-derived identity, independent of discovery order and jobs.
                const id = try std.fmt.allocPrint(e.scratch, "{x:0>16}", .{std.hash.Wyhash.hash(0, identity)});
                try out.append(e.scratch, .{ .module = m, .decl = @intCast(di), .kind = kind, .identity = identity, .id = id, .wire = &e.session.checked.type_keys[m.int()].wire, .elide_stable_wire = e.workerWirePlanOptional(kind), .fingerprint = try std.fmt.allocPrint(e.scratch, "{s}-{s}", .{ e.worker_fingerprint, id }) });
            }
        }
        std.mem.sort(WorkerEntry.Descriptor, out.items, {}, struct {
            fn less(_: void, a: WorkerEntry.Descriptor, b: WorkerEntry.Descriptor) bool {
                return std.mem.lessThan(u8, a.identity, b.identity);
            }
        }.less);
        e.worker_candidates = out.items;
        const deferred = try e.scratch.alloc(Reach.Node, out.items.len);
        for (deferred, out.items) |*n, d| n.* = .{ .module = d.module, .kind = .decl, .index = d.decl };
        e.deferred = deferred;
    }

    fn staticPrograms(e: *Emitter, m: Graph.Index, at: Bir.Inst.Index, kind: EntryPlan.KindIndex, found: *std.ArrayList(u32), allowed: ?[][]bool, depth: u32) Allocator.Error!bool {
        if (depth > max_alias_depth) return false;
        const b = e.bir(m);
        if (e.resolvedValue(m, at)) |n| {
            for (e.worker_candidates, 0..) |candidate, i| {
                if (candidate.module == n.module and candidate.decl == n.index and candidate.kind == kind) {
                    if (std.mem.indexOfScalar(u32, found.items, @intCast(i)) == null) try found.append(e.scratch, @intCast(i));
                    if (allowed) |refs| refs[m.int()][at.int()] = true;
                    return true;
                }
            }
            const target = e.bir(n.module).decls[n.index];
            if (target.params_start != target.params_end) return false;
            const ok = try e.staticPrograms(n.module, target.body.unwrap() orelse return false, kind, found, allowed, depth + 1);
            if (ok) if (allowed) |refs| {
                refs[m.int()][at.int()] = true;
            };
            return ok;
        }
        const d = b.instData(at);
        switch (b.instTag(at)) {
            .case => {
                const branches = b.extraSlice(b.subRange(@fromBackingInt(d.rhs)), Bir.Inst.Index);
                for (branches) |branch| {
                    if (!try e.staticPrograms(m, @fromBackingInt(b.instData(branch).rhs), kind, found, allowed, depth + 1)) return false;
                }
                return branches.len != 0;
            },
            else => return false,
        }
    }

    fn isDeferred(e: *Emitter, m: Graph.Index, di: usize, selected: ?Entry) bool {
        for (e.deferred) |n| {
            if (n.module == m and n.index == di) return selected == null or selected.?.module != m or selected.?.decl.int() != di;
        }
        return false;
    }

    fn discoverWorkers(e: *Emitter, selected: ?Entry, found: *std.ArrayList(u32)) !void {
        if (e.session.entry_plan.launches.len == 0) return;
        const plan = &e.session.entry_plan;
        const allowed = try e.scratch.alloc([]bool, e.graph().count());
        for (allowed, 0..) |*refs, mi| {
            refs.* = try e.scratch.alloc(bool, e.bir(@fromBackingInt(@intCast(mi))).insts.len);
            @memset(refs.*, false);
        }
        for (0..e.graph().count()) |mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            const b = e.bir(m);
            for (b.decls, 0..) |decl, di| {
                if (!e.live.decl(m, di) and !e.live.twin(m, di)) continue;
                if (e.isDeferred(m, di, selected)) continue;
                for (decl.inst_start.int()..decl.inst_end.int()) |ii| {
                    const at: Bir.Inst.Index = @fromBackingInt(@intCast(ii));
                    if (b.instTag(at) != .call) continue;
                    const data = b.instData(at);
                    const callee = e.resolvedValue(m, @fromBackingInt(data.lhs)) orelse continue;
                    for (0..plan.kinds.len) |ki| {
                        const k = plan.kinds.get(ki);
                        for (k.launches.start..k.launches.start + k.launches.len) |li| {
                            const launch = plan.launches.get(li);
                            if (callee.module != launch.value.module or callee.index != launch.value.decl) continue;
                            allowed[mi][data.lhs] = true;
                            if (e.options.library) {
                                try e.report(.not_implemented, e.graph().moduleFile(m), b.insts.items(.main_token)[ii], "Worker launches in `--library` builds are not implemented yet.", .{});
                                continue;
                            }
                            const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Bir.Inst.Index);
                            if (launch.parameter >= args.len or !try e.staticPrograms(m, args[launch.parameter], @fromBackingInt(@intCast(ki)), found, allowed, 0)) {
                                try e.report(.worker_entry_not_static, e.graph().moduleFile(m), b.insts.items(.main_token)[ii], "This launch needs a top-level Program declaration, or a finite choice between such references. A runtime factory cannot define a worker entry.", .{});
                            }
                        }
                    }
                }
            }
        }

        // Only the callee position of a direct call is a supported launch
        // reference. Passing it to a callback or alias would hide the edge.
        for (0..e.graph().count()) |mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            const b = e.bir(m);
            for (b.decls, 0..) |decl, di| {
                if (!e.live.decl(m, di) and !e.live.twin(m, di)) continue;
                if (e.isDeferred(m, di, selected)) continue;
                for (decl.inst_start.int()..decl.inst_end.int()) |ii| {
                    if (allowed[mi][ii]) continue;
                    const at: Bir.Inst.Index = @fromBackingInt(@intCast(ii));
                    const value = e.resolvedValue(m, at) orelse continue;
                    for (0..plan.launches.len) |li| {
                        const launch = plan.launches.get(li).value;
                        if (value.module != launch.module or value.index != launch.decl) continue;
                        try e.report(.worker_entry_not_static, e.graph().moduleFile(m), b.insts.items(.main_token)[ii], "Use this worker launch as a direct call. Passing or aliasing the launch function hides its worker entry.", .{});
                    }
                }
            }
        }
        if (e.hasErrors()) return;
        // Program bodies belong to their own realm. Only references reached
        // through a launch argument may become descriptors in this realm.
        for (0..e.graph().count()) |mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            const b = e.bir(m);
            for (b.decls, 0..) |decl, di| {
                if (!(e.live.decl(m, di) or e.live.twin(m, di)) or e.isDeferred(m, di, selected)) continue;
                for (decl.inst_start.int()..decl.inst_end.int()) |ii| {
                    if (allowed[mi][ii]) continue;
                    const at: Bir.Inst.Index = @fromBackingInt(@intCast(ii));
                    if (e.resolvedValue(m, at) == null) continue;
                    for (0..plan.kinds.len) |ki| {
                        var candidates: std.ArrayList(u32) = .empty;
                        if (!try e.staticPrograms(m, at, @fromBackingInt(@intCast(ki)), &candidates, null, 0) or candidates.items.len == 0) continue;
                        try e.report(.worker_entry_not_static, e.graph().moduleFile(m), b.insts.items(.main_token)[ii], "Use this Program only as a worker launch argument, directly or through an alias or finite choice. Its body runs only in its own worker.", .{});
                        break;
                    }
                }
            }
        }
    }

    fn descriptorsFor(e: *Emitter, module: Graph.Index) ![]const WorkerEntry.Descriptor {
        if (e.worker_candidates.len == 0) return &.{};
        const out = try e.scratch.dupe(WorkerEntry.Descriptor, e.worker_candidates);
        const from = try std.fmt.allocPrint(e.scratch, "{s}{s}", .{ e.output_prefix, try e.outputPath(module) });
        for (out) |*d| {
            const to = try std.fmt.allocPrint(e.scratch, "_workers/{s}/_main.mjs", .{d.id});
            d.url = try relativeSpecifier(e.scratch, from, to);
        }
        return out;
    }

    fn selectedRuntime(e: *const Emitter) ?EntryPlan.Value {
        return e.worker_runtime orelse e.session.entry_plan.runtime();
    }

    fn workerPrelude(e: *Emitter, text: *std.ArrayList(u8)) !void {
        // Install the realm listeners before any emitted or imported initializer.
        try text.print(e.scratch, "globalThis.__beniWorkerFingerprint = \"{s}\";\n", .{e.worker_fingerprint});
        try text.appendSlice(e.scratch,
            \\const report = event => {
            \\  const cause = event.error ?? event.reason;
            \\  globalThis.postMessage({worker: 1, kind: "Defect", payload: {
            \\    name: typeof cause?.name === "string" ? cause.name.slice(0, 64) : null,
            \\    message: String(cause?.message ?? event.message ?? cause ?? "Worker defect").slice(0, 4096),
            \\    stack: String(cause?.stack ?? "").slice(0, 16384)
            \\  }});
            \\};
            \\globalThis.addEventListener("error", report);
            \\globalThis.addEventListener("unhandledrejection", report);
            \\const pending = [];
            \\const hold = event => {
            \\  event.stopImmediatePropagation();
            \\  if (pending.length === 64) {
            \\    for (const port of event.ports ?? []) port.close();
            \\    throw new RangeError("Worker startup message queue is full");
            \\  }
            \\  pending.push(event);
            \\};
            \\globalThis.addEventListener("message", hold);
            \\globalThis.addEventListener("messageerror", hold);
            \\
        );
    }

    fn workerFinally(e: *Emitter, text: *std.ArrayList(u8)) !void {
        try text.appendSlice(e.scratch,
            \\} finally {
            \\  globalThis.removeEventListener("message", hold);
            \\  globalThis.removeEventListener("messageerror", hold);
            \\}
            \\for (const event of pending) globalThis.dispatchEvent(new MessageEvent(event.type, {
            \\  data: event.data, origin: event.origin, lastEventId: event.lastEventId,
            \\  source: event.source, ports: event.ports
            \\}));
            \\
        );
    }

    fn workerBootstrap(e: *Emitter, entry: Entry) !void {
        const runner = e.worker_runtime.?;
        const runtime_path = try e.outputPath(runner.module);
        const main_path = try e.outputPath(entry.module);
        const run_name = try e.moduleSpelling(runner.module, "run");
        const main_name = e.entryName(entry) orelse try e.moduleSpelling(entry.module, e.session.interner.slice(e.bir(entry.module).symbol(e.bir(entry.module).decl(entry.decl).name)));
        var text: std.ArrayList(u8) = .empty;
        try e.workerPrelude(&text);
        try text.print(e.scratch,
            \\try {{
            \\  const runtime = await import("./{s}");
            \\  const program = await import("./{s}");
            \\  runtime.{s}(program.{s});
            \\
        , .{ runtime_path, main_path, run_name, main_name });
        try e.workerFinally(&text);
        try e.produce(default_entry_file, text.items, e.session.store.path(e.graph().moduleFile(entry.module)));
    }
    fn workerEventCapability(e: *Emitter, descriptor: WorkerEntry.Descriptor) Allocator.Error!?bool {
        const parameters = e.options.platform.entry_kinds[@backingInt(descriptor.kind)].definition.parameters;
        const wire = &e.session.checked.type_keys[descriptor.module.int()].wire;
        for (parameters, 0..) |parameter, pi| {
            if (!std.mem.eql(u8, parameter.role, "wire") or parameter.path.len != 1 or !std.mem.eql(u8, parameter.path[0], "event")) continue;
            for (wire.roots) |root| {
                if (root.decl != descriptor.decl) continue;
                for (wire.roles[root.roles.start..][0..root.roles.len]) |role| {
                    if (role.index != pi) continue;
                    const has_value = try @import("../check/Wire.zig").inhabited(e.scratch, wire);
                    return has_value[role.node];
                }
            }
            return true;
        }
        return null;
    }

    fn workerProjection(e: *Emitter, descriptor: WorkerEntry.Descriptor) !Emitter {
        var options = e.options;
        options.platform.entry_host = e.session.entry_plan.kinds.get(@backingInt(descriptor.kind)).realm;
        options.platform.page = false;
        options.platform.lowering = null;
        options.platform.markup_runtime = null;
        options.platform.markup_module = null;
        options.platform.runtime = null;
        options.platform.html = null;
        options.platform.exports = .none;
        options.platform.entry_exports = &.{};
        options.platform.entry = default_entry_file;
        options.fuzz = false;
        return .{
            .gpa = e.gpa,
            .scratch = e.scratch,
            .session = e.session,
            .options = options,
            .io_failure = e.io_failure,
            .pool = e.pool,
            .core_private = e.core_private,
            .clean_modules = e.clean_modules,
            .callers_checked = e.callers_checked,
            .forwarding_foreigns = e.forwarding_foreigns,
            .worker_fingerprint = descriptor.fingerprint,
            .worker_kind = descriptor.kind,
            .worker_events = try e.workerEventCapability(descriptor),
            .worker_candidates = e.worker_candidates,
            .deferred = e.deferred,
            .worker_entries = e.worker_entries,
            .wire_names = e.wire_names,
            .worker_runtime = e.session.entry_plan.kinds.get(@backingInt(descriptor.kind)).runtime,
            .output_prefix = try std.fmt.allocPrint(e.scratch, "_workers/{s}/", .{descriptor.id}),
        };
    }

    fn planWorkers(e: *Emitter, entry: ?Entry) !void {
        if (e.worker_candidates.len == 0 and !e.hasWorkerLaunch()) return;
        var found: std.ArrayList(u32) = .empty;
        try e.discoverWorkers(entry, &found);
        if (e.options.library) {
            for (e.worker_candidates) |d| if (e.live.decl(d.module, d.decl) or e.live.twin(d.module, d.decl)) {
                try e.report(.not_implemented, e.graph().moduleFile(d.module), e.bir(d.module).decls[d.decl].name_token, "Worker Program exports in `--library` builds are not implemented yet.", .{});
            };
            return;
        }
        var at: usize = 0;
        while (at < found.items.len and !e.hasErrors()) : (at += 1) {
            const descriptor = e.worker_candidates[found.items[at]];
            var projection = try e.workerProjection(descriptor);
            projection.extra_roots = try projection.coarseRuntimeRoots();
            const root: Entry = .{ .module = descriptor.module, .decl = @fromBackingInt(descriptor.decl) };
            try projection.eliminate(root);
            try projection.checkEntryRealm(root);
            try projection.discoverWorkers(root, &found);
            try e.diagnostics.appendSlice(e.gpa, projection.diagnostics.items);
            projection.diagnostics.deinit(e.gpa);
        }
        const selected = try e.scratch.alloc(bool, e.worker_candidates.len);
        @memset(selected, false);
        for (found.items) |i| selected[i] = true;
        var entries: std.ArrayList(WorkerEntry.Descriptor) = .empty;
        for (e.worker_candidates, selected) |d, keep| if (keep) try entries.append(e.scratch, d);
        if (e.hasErrors()) return;
        e.worker_entries = entries.items;
        try e.planWireNames();
        for (entries.items) |d| try e.session.entry_plan.entries.append(e.gpa, .{
            .module = d.module,
            .decl = d.decl,
            .kind = d.kind,
            .id = std.hash.Wyhash.hash(0, d.identity),
        });
    }

    fn emitWorkers(e: *Emitter) !void {
        const plan = &e.session.entry_plan;
        for (0..plan.entries.len) |i| {
            const root_entry = plan.entries.get(i);
            const descriptor: WorkerEntry.Descriptor = .{
                .module = root_entry.module,
                .decl = root_entry.decl,
                .kind = root_entry.kind,
                .identity = "",
                .id = try std.fmt.allocPrint(e.scratch, "{x:0>16}", .{root_entry.id}),
                .fingerprint = try std.fmt.allocPrint(e.scratch, "{s}-{x:0>16}", .{ e.worker_fingerprint, root_entry.id }),
            };
            var projection = try e.workerProjection(descriptor);
            defer {
                for (projection.owned.items) |bytes| e.gpa.free(bytes);
                projection.owned.deinit(e.gpa);
                projection.points_to.deinit(e.gpa);
                projection.rep_key_text.deinit(e.gpa);
            }
            const root: Entry = .{ .module = descriptor.module, .decl = @fromBackingInt(descriptor.decl) };
            projection.extra_roots = try projection.coarseRuntimeRoots();
            try projection.eliminate(root);
            try projection.directWorkerWire(root);
            try projection.shareValidators();
            try projection.refuseMarkupWithoutLowering();
            if (e.options.release and !e.options.allow_debug) try projection.refuseDebug();
            if (!projection.hasErrors()) {
                try projection.openDebugContext();
                try projection.emitModules(root);
                if (!projection.hasErrors()) {
                    if (!projection.hoisted) {
                        try projection.copyAssets();
                        try projection.workerBootstrap(root);
                    }
                }
            }
            try e.diagnostics.appendSlice(e.gpa, projection.diagnostics.items);
            projection.diagnostics.deinit(e.gpa);
            // Produce copies before freeing this projection's print buffers.
            for (projection.pending.items) |out| try e.produce(out.path, out.bytes, out.origin);
            if (e.hasErrors()) return;
        }
    }

    fn checkEntryRealm(e: *Emitter, entry: Entry) !void {
        try @import("RealmCheck.zig").check(e, entry.module, entry.decl.int());
    }

    pub fn graph(e: *Emitter) *const Graph {
        return &e.session.graph;
    }

    pub fn bir(e: *Emitter, m: Graph.Index) *const Bir {
        return e.session.artifacts.bir(e.graph().moduleFile(m));
    }

    /// `boundary.md` §9.2: a `"markup".lowering` names a lowering compiled
    /// into this binary, checked when the platform is loaded — by `check
    /// --platform` as by `build` — against the manifest that names it.
    fn checkLowering(e: *Emitter) !void {
        const name = e.options.platform.lowering orelse return;
        if (findLowering(name) != null) return;
        var known: std.ArrayList(u8) = .empty;
        for (lowerings, 0..) |l, i| {
            if (i != 0) try known.appendSlice(e.scratch, ", ");
            try known.print(e.scratch, "`{s}`", .{l.name});
        }
        try e.reportInFile(
            .unknown_markup_lowering,
            .{ .path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.platform.lowering_root, Manifest.file_name }) },
            \\This platform names the markup lowering `{s}`, which this beni does not have.
            \\
            \\A markup lowering is Zig compiled into the compiler (`docs/design/boundary.md`
            \\§9.5), and this build of beni has {s}.
        ,
            .{ name, if (lowerings.len == 0) "none" else known.items },
        );
    }

    /// A markup primitive or a markup root that survives elimination, in a
    /// build whose chain names no lowering, is `unknown_markup_lowering`
    /// against the selected platform's manifest (`boundary.md` §9.2): the
    /// primitive's implementation is the lowering's runtime, the root's
    /// compilation is the lowering's, and there is none.
    fn refuseMarkupWithoutLowering(e: *Emitter) !void {
        if (e.options.platform.lowering != null) return;
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
            const b = e.bir(m);
            for (b.decls, 0..) |d, index| {
                if (!e.live.decl(m, index)) continue;
                if (d.kind.isValue() and writesMarkup(b, d)) return e.reportInFile(
                    .unknown_markup_lowering,
                    .{ .path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.platform.root, Manifest.file_name }) },
                    \\This build writes markup in `{s}.{s}`, but the platform `{s}` names no markup
                    \\lowering to compile it.
                    \\
                    \\Markup compiles through the build's markup lowering (`docs/design/boundary.md`
                    \\§9.4), which a platform names in its manifest's `"markup"` `"lowering"`, or
                    \\inherits from a platform it depends on.
                ,
                    .{ e.session.store.moduleName(e.graph().moduleFile(m)), e.session.interner.slice(b.symbol(d.name)), e.options.platform.name },
                );
                if (d.kind != .vocab_markup) continue;
                return e.reportInFile(
                    .unknown_markup_lowering,
                    .{ .path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.platform.root, Manifest.file_name }) },
                    \\This build uses the markup primitive `{s}.{s}`, but the platform `{s}` names no
                    \\markup lowering to implement it.
                    \\
                    \\A markup primitive is implemented by the runtime of the build's markup lowering
                    \\(`docs/design/boundary.md` §9.3), which a platform names in its manifest's
                    \\`"markup"` `"lowering"`, or inherits from a platform it depends on.
                ,
                    .{ e.session.store.moduleName(e.graph().moduleFile(m)), e.session.interner.slice(b.symbol(d.name)), e.options.platform.name },
                );
            }
        }
    }

    fn writesMarkup(b: *const Bir, d: Bir.Decl) bool {
        const tags = b.insts.items(.tag);
        for (tags[d.inst_start.int()..d.inst_end.int()]) |tag| {
            if (tag == .markup) return true;
        }
        return false;
    }

    /// The 1-based line and column of `token` in `file`.
    ///
    /// Nothing else in this phase needs positions — the session turns the
    /// reported token into a span. A message that has to name a SECOND
    /// location is the exception, the way `duplicate_declaration` names the
    /// first of two by line; two `main`s are in different modules, so the
    /// path is named with it.
    /// The first and last tokens of expression `inst` of `b`, in `file`: its
    /// instructions' main tokens, and the closing brackets after the last
    /// that its text leaves open (a record's `}`, a call's `)`, which no
    /// instruction's main token is).
    fn exprTokens(e: *Emitter, b: *const Bir, file: SourceStore.Index, inst: u32) !struct { u32, u32 } {
        const tokens = b.insts.items(.main_token);
        const lo = try Lift.low(b, e.scratch, inst);
        var first = tokens[inst];
        var last = first;
        for (lo..inst + 1) |at| {
            first = @min(first, tokens[at]);
            last = @max(last, tokens[at]);
        }
        const spans = e.session.artifacts.spans(file);
        const src = e.session.store.bytes(file);
        if (first >= spans.len()) return .{ first, last };
        var open: i32 = 0;
        var t = first;
        while (t <= last and t < spans.len()) : (t += 1) open += bracketOf(src, spans.starts[t]);
        while (open > 0 and last + 1 < spans.len() and bracketOf(src, spans.starts[last + 1]) < 0) {
            last += 1;
            open -= 1;
        }
        return .{ first, last };
    }

    fn tokenPosition(e: *Emitter, file: SourceStore.Index, token: u32) diagnostic.Position {
        const line_starts = e.session.store.lineStarts(file);
        if (line_starts.len == 0) return .{ .line = 1, .col = 1 };
        const tokens = e.session.artifacts.spans(file);
        if (token >= tokens.len()) return .{ .line = 1, .col = 1 };
        return diagnostic.position(line_starts, e.session.store.bytes(file), tokens.starts[token]);
    }

    pub fn report(e: *Emitter, code: diagnostic.Code, file: SourceStore.Index, token: u32, comptime fmt: []const u8, args: anytype) !void {
        const message = try std.fmt.allocPrint(e.gpa, fmt, args);
        errdefer e.gpa.free(message);
        try e.diagnostics.append(e.gpa, .{ .code = code, .file = file, .token = token, .message = message });
    }

    /// Report against a PATH rather than a source file. The one caller is
    /// the platform's missing runtime: the `"runtime"` key of a manifest
    /// names a file that is not on disk, which is a fault of the platform
    /// package and of no beni module. It used to be reported on file 0,
    /// token 0 — the first token of whatever source the run happened to
    /// enumerate first, which is the user's own — and a caret under an
    /// `import` the reader wrote is worse than no caret at all. Every other
    /// manifest failure is an exit-2 line naming the path
    /// (`src/platform.zig`), and this is the same honesty inside a
    /// diagnostic.
    pub fn reportInFile(e: *Emitter, code: diagnostic.Code, at: Session.At, comptime fmt: []const u8, args: anytype) !void {
        return e.reportInFileAs(code, .@"error", at, fmt, args);
    }

    /// `reportInFile` with the severity given: a `warning` never refuses
    /// the build (`hasErrors`).
    fn reportInFileAs(e: *Emitter, code: diagnostic.Code, severity: diagnostic.Severity, at: Session.At, comptime fmt: []const u8, args: anytype) !void {
        const message = try std.fmt.allocPrint(e.gpa, fmt, args);
        errdefer e.gpa.free(message);
        try e.diagnostics.append(e.gpa, .{
            .code = code,
            .file = @fromBackingInt(@intCast(0)),
            .token = 0,
            .message = message,
            .at = at,
            .severity = severity,
        });
    }

    /// Whether a diagnostic that refuses the build has been reported. A
    /// `warning` (`exports_ignored`) never refuses one: the build goes on
    /// and writes what it would have written (CLAUDE.md rule 7).
    fn hasErrors(e: *const Emitter) bool {
        for (e.diagnostics.items) |d| if (d.severity == .@"error") return true;
        return false;
    }

    /// `boundary.md` §4's *a diagnostic points at the file whose text is
    /// wrong*: an `At` covering `length` bytes of `source` from `offset`,
    /// which is what `js/Sibling.zig` hands back for every export,
    /// reference and specifier it reads.
    pub fn inSibling(path: []const u8, source: []const u8, offset: u32, length: u32) Session.At {
        return .{
            .path = path,
            .start = positionIn(source, offset),
            .end = positionIn(source, offset + length),
            .source = source,
        };
    }

    /// 1-based line and column (in code points, language.md §12.7) of
    /// `offset` in `text`.
    ///
    /// A sibling `.js` has no token list and no line table — it is not beni
    /// source and nothing but a diagnostic ever asks it for a position — so
    /// this counts newlines rather than building one. It runs once per
    /// diagnostic, on the error path, over a file `max_asset_bytes` bounds.
    fn positionIn(text: []const u8, offset: u32) diagnostic.Position {
        const end = @min(offset, text.len);
        var line: u32 = 1;
        var line_start: usize = 0;
        var at: usize = 0;
        while (std.mem.indexOfScalarPos(u8, text[0..end], at, '\n')) |nl| {
            line += 1;
            line_start = nl + 1;
            at = nl + 1;
        }
        return .{ .line = line, .col = diagnostic.column(text, @intCast(line_start), offset) };
    }

    // ---- boundary.md §4, check 1: the two-shape type rule -----------------

    /// Either (a) a function over admitted types, or (b) an effect value.
    ///
    /// There are no effect types yet (`Task`, `Cmd` and `Sub` are still to
    /// come), so shape (b) is approximated by its structural property: a
    /// CONCRETE type, with no type variable anywhere in it. That admits
    /// `foreign pi : Float` and `foreign type Program`'s values, and
    /// refuses `foreign xs : List a` and `foreign anything : a`, which are
    /// the shapes that would let a `foreign` invent a value of a type the
    /// caller chose.
    ///
    /// **This is weaker than §4 as written, and §4 as written is wrong.**
    /// §4 says "all 65 of core's current foreign values are shape (a)";
    /// `Basics.e` and `Basics.pi` are not functions and never were, so the
    /// rule as stated rejects core. The rule the compiler can actually
    /// enforce is about the TYPE, and the dangerous case §4 names —
    /// `foreign now : Float` — is indistinguishable from `pi` by type
    /// alone. What the check buys is real but narrower than advertised: no
    /// `foreign` may be polymorphic in a way that lets it fabricate a value.
    fn checkForeignShapes(e: *Emitter) !void {
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const file = e.graph().moduleFile(m);
            const b = e.bir(m);
            for (b.decls) |d| {
                if (d.kind != .foreign_value) continue;
                const annotation = d.annotation.unwrap() orelse continue;
                if (b.instTag(annotation) == .type_fn) continue;
                const offender = try firstTypeVar(e.scratch, b, annotation) orelse continue;
                _ = offender;
                try e.report(
                    .foreign_bad_shape,
                    file,
                    d.name_token,
                    \\This `foreign` value is neither a function nor a concrete value.
                    \\
                    \\A `foreign` declaration binds to JavaScript, and the type is all the compiler
                    \\can check about it (`docs/design/boundary.md` §4). It must be a function, or a
                    \\value of a type with no variables in it. A polymorphic value like this one
                    \\claims to produce whatever the caller asks for, which nothing in JavaScript
                    \\can honour.
                ,
                    .{},
                );
            }
        }
    }

    // ---- boundary.md §4, checks 2, 3 and 4 --------------------------------

    fn checkSiblings(e: *Emitter) !void {
        e.forwarding_foreigns = try e.scratch.alloc([]Reach.ForeignProof, e.graph().count());
        @memset(e.forwarding_foreigns, &.{});
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const file = e.graph().moduleFile(m);
            const b = e.bir(m);
            const dispatch = e.dispatchOf(m);

            var declared: std.ArrayList(Declared) = .empty;
            for (b.decls, 0..) |d, index| {
                if (d.kind != .foreign_value) continue;
                // This private selector has no sibling: even library output
                // writes its fallback inline, so unrelated Js.js users pay nothing.
                if (e.graph().modulePackage(m) == .core and
                    std.mem.eql(u8, e.session.interner.slice(e.graph().moduleName(m)), "Js") and
                    std.mem.eql(u8, e.session.interner.slice(b.symbol(d.name)), "entryWindow")) continue;
                // The calling convention every call of this `foreign` is
                // lowered with (`check/Convention.zig`, checker-v2.md §12.5),
                // so check 4 and the call sites cannot disagree: the arity is
                // the TYPE's, through any alias, and not the annotation's
                // spelling (`pub foreign p : Pred a where …` takes evidence
                // and one argument).
                const use = Convention.ofDecl(dispatch, b, @intCast(index));
                try declared.append(e.scratch, .{
                    .name = e.session.interner.slice(b.symbol(d.name)),
                    .token = d.name_token,
                    .evidence = use.evidence,
                    .params = if (d.annotation == .none) null else use.arity,
                    .is_function = use.arity != 0,
                    .unit_tail = unitTail(b, d.annotation, use.arity),
                });
            }
            if (declared.items.len == 0) continue;
            const first_token = declared.items[0].token;

            const source_path = e.session.store.path(file);
            const sibling_path = try e.siblingPath(source_path);
            const bytes = e.readAsset(sibling_path) orelse {
                try e.report(
                    .foreign_sibling_missing,
                    file,
                    first_token,
                    \\I cannot find `{s}`.
                    \\
                    \\A module with `foreign` declarations binds them to a sibling JavaScript file
                    \\of the same name, one export per foreign value
                    \\(`docs/design/boundary.md` §4). Write that file next to `{s}`.
                ,
                    .{ sibling_path, source_path },
                );
                continue;
            };

            const found = try Sibling.scan(e.scratch, bytes);
            for (found.exports) |export_| if (found.only_inert_exports and export_.forwards) {
                var occurrences: u32 = 0;
                for (found.exports) |other| if (std.mem.eql(u8, other.name, export_.name)) {
                    occurrences += 1;
                };
                if (occurrences != 1) continue;
                const plain = for (declared.items) |entry| {
                    if (std.mem.eql(u8, entry.name, export_.name)) break entry.evidence == 0;
                } else false;
                for (b.decls, 0..) |decl, di| {
                    if (decl.kind == .foreign_value and std.mem.eql(u8, export_.name, e.session.interner.slice(b.symbol(decl.name)))) {
                        if (e.forwarding_foreigns[m.int()].len == 0) {
                            e.forwarding_foreigns[m.int()] = try e.scratch.alloc(Reach.ForeignProof, b.decls.len);
                            @memset(e.forwarding_foreigns[m.int()], .{});
                        }
                        e.forwarding_foreigns[m.int()][di] = .{ .inert = true, .parameter = if (plain) export_.forwarded_parameter else null };
                    }
                }
            };
            try e.compareExports(file, sibling_path, bytes, declared.items, found.exports);
            // The next two faults are the `.js` file's own, so they are
            // reported IN it: path, line, column and an excerpt with the
            // caret under the specifier or the name (`boundary.md` §4, *a
            // diagnostic points at the file whose text is wrong*). They
            // used to land on this module's first `foreign` declaration,
            // which is an arbitrary line that has nothing to do with either.
            for (found.relative_imports) |specifier| {
                try e.reportInFile(
                    .not_implemented,
                    inSibling(sibling_path, bytes, specifier.offset, @intCast(specifier.text.len)),
                    \\This file imports {s}, and I cannot relocate that yet.
                    \\
                    \\A sibling file is RENAMED as it is copied into the output — `{s}` becomes
                    \\`<Module>{s}`, so that every emitted file is an ES module by extension
                    \\(`docs/design/backend.md` §2). A specifier that names a file would then point
                    \\at a name that no longer exists, and the build would succeed while the program
                    \\failed to load. Beni cannot rewrite them yet; for now, import a package
                    \\(`node:process`, a dependency) or inline the helper.
                ,
                    .{ specifier.text, std.fs.path.basename(sibling_path), foreign_extension },
                );
            }
            for (found.unbound) |reference| {
                try e.reportInFile(
                    .foreign_unbound_reference,
                    inSibling(sibling_path, bytes, reference.offset, @intCast(reference.text.len)),
                    \\This file uses `{s}`, which it never imports.
                    \\
                    \\A sibling file's references have to be covered by its own `import`
                    \\statements (`docs/design/boundary.md` §4, check 3). That is what keeps dead
                    \\code elimination declaration-granular: the compiler reads the imports to
                    \\learn the file's dependencies, and a name that comes from nowhere is an edge
                    \\it cannot see. Write `import {s} from "node:{s}";` — or whatever module
                    \\really provides it — at the top of this file.
                ,
                    .{ reference.text, reference.text, reference.text },
                );
            }
        }
    }

    /// Check 2, whose two arms point at DIFFERENT files, because they are
    /// two different mistakes (`boundary.md` §4).
    ///
    /// A declaration with no export is the beni file's promise gone
    /// unkept — the promise is written there, so the caret goes there and
    /// the message names the `.js`. An export nothing declares is the
    /// `.js` file's own surplus, so the caret goes THERE and the message
    /// names the module.
    fn compareExports(
        e: *Emitter,
        file: SourceStore.Index,
        sibling_path: []const u8,
        sibling_source: []const u8,
        declared: []const Declared,
        exported: []const Sibling.Export,
    ) !void {
        for (declared) |entry| {
            const name = entry.name;
            if (find(exported, name)) |found| {
                try e.checkArity(file, sibling_path, sibling_source, entry, found);
                continue;
            }
            try e.report(
                .foreign_export_mismatch,
                file,
                entry.token,
                \\`{s}` does not export `{s}`.
                \\
                \\A sibling JavaScript file exports exactly the `foreign` values its module
                \\declares — no more, no fewer (`docs/design/boundary.md` §4, check 2). Add
                \\`export const {s} = …;` to it, or delete the `foreign` declaration.
            ,
                .{ sibling_path, name, name },
            );
        }
        const module_path = e.session.store.path(file);
        for (exported) |entry| {
            const name = entry.name;
            if (containsDeclared(declared, name)) continue;
            try e.reportInFile(
                .foreign_export_mismatch,
                inSibling(sibling_path, sibling_source, entry.offset, @intCast(name.len)),
                \\This file exports `{s}`, and `{s}` declares no `foreign {s}`.
                \\
                \\A sibling JavaScript file exports exactly the `foreign` values its module
                \\declares — no more, no fewer (`docs/design/boundary.md` §4, check 2). One
                \\export per foreign value is one node in the dependency graph per foreign value,
                \\which is what keeps elimination declaration-granular; an extra export is a node
                \\nothing can reach. Declare `foreign {s} : …` in `{s}`, or stop exporting it here.
            ,
                .{ name, module_path, name, name, module_path },
            );
        }
    }

    /// Check 4: the export takes evidence count + declared arity
    /// parameters, and a `foreign` that is not a function is not written as
    /// one. A declaration with no annotation is skipped — the parser
    /// reported that already and the sibling is not the problem.
    ///
    /// **This one keeps the beni declaration as its region** (`boundary.md`
    /// §4, check 4), because the expected count is written there and the
    /// export is only where it was miscounted. The message names the `.js`
    /// with its LINE AND COLUMN, so the other half is one jump away.
    fn checkArity(
        e: *Emitter,
        file: SourceStore.Index,
        sibling_path: []const u8,
        sibling_source: []const u8,
        entry: Declared,
        found: Sibling.Export,
    ) !void {
        const arity = found.arity;
        const params = entry.params orelse return;
        const expected = entry.evidence + params;
        // The export agrees, which is every export of a sibling that builds:
        // done before `positionIn`, which reads the file from its start and
        // would make checking a sibling quadratic in its exports.
        const agrees = if (!entry.wantsFunction()) arity == .opaque_value else switch (arity) {
            .function => |written| entry.takes(written),
            else => false,
        };
        if (agrees) return;
        const at = positionIn(sibling_source, found.offset);
        const site = try std.fmt.allocPrint(e.scratch, "{s}:{d}:{d}", .{ sibling_path, at.line, at.col });
        // A `foreign` that is not a function binds to a VALUE, so any
        // function literal is wrong for it and the count never comes into
        // it — `() => …` and `(...xs) => …` are the same mistake.
        if (!entry.wantsFunction()) {
            if (arity == .opaque_value) return;
            try e.report(
                .foreign_arity_mismatch,
                file,
                entry.token,
                \\`{s}` writes `{s}` as a function, and `{s}` is not one.
                \\
                \\This declaration's type is a value, not a function, so the export is the
                \\value itself — `export const {s} = …;` and never `() => …`
                \\(`docs/design/boundary.md` §4, check 4). `core/Basics.js` writes `pi` as
                \\`Math.PI` for exactly this reason.
            ,
                .{ site, entry.name, entry.name, entry.name },
            );
            return;
        }
        switch (arity) {
            .function => |written| {
                if (entry.takes(written)) return;
                try e.report(
                    .foreign_arity_mismatch,
                    file,
                    entry.token,
                    \\`{s}` writes `{s}` with {d} parameter{s}, and `{s}` takes {d}.
                    \\
                    \\{s}
                ,
                    .{
                        site,
                        entry.name,
                        written,
                        plural(written),
                        entry.name,
                        expected,
                        try e.arityRule(entry),
                    },
                );
            },
            .opaque_value => {
                try e.report(
                    .foreign_arity_mismatch,
                    file,
                    entry.token,
                    \\`{s}` exports `{s}` as a value, and `{s}` takes {d} parameter{s}.
                    \\
                    \\{s}
                    \\
                    \\The parameter list has to be written AT the export, so that a reader can
                    \\count it against the declaration. `export const {s} = other;` does not say
                    \\how many parameters `other` has, and neither does re-exporting an import:
                    \\write `export const {s} = (…) => other(…);` instead.
                ,
                    .{
                        site,
                        entry.name,
                        entry.name,
                        expected,
                        plural(expected),
                        try e.arityRule(entry),
                        entry.name,
                        entry.name,
                    },
                );
            },
            .uncountable => {
                try e.report(
                    .foreign_arity_mismatch,
                    file,
                    entry.token,
                    \\`{s}` writes `{s}` with a rest parameter, so I cannot count its parameters.
                    \\
                    \\{s}
                    \\
                    \\A sibling is privileged code and its exports are checked by counting, so a
                    \\parameter list with no fixed length is refused rather than trusted
                    \\(`docs/design/boundary.md` §4, check 4). Write the {d} parameter{s} out.
                ,
                    .{ site, entry.name, try e.arityRule(entry), expected, plural(expected) },
                );
            },
        }
    }

    /// The paragraph that says where the expected count comes from. A
    /// declaration with a `where` clause has hidden leading parameters and
    /// nothing in its own text shows them, so the split is spelled out;
    /// one without needs only the rule.
    /// How many of a `foreign`'s `arity` parameters, counted from the last,
    /// its annotation writes as `()` — read off the annotation as written,
    /// so a `()` behind an alias does not count and its parameter must be
    /// taken.
    fn unitTail(b: *const Bir, annotation: Bir.Inst.OptionalIndex, arity: u32) u32 {
        const ty = annotation.unwrap() orelse return 0;
        if (b.instTag(ty) != .type_fn) return 0;
        const params = b.extraSlice(b.subRange(@fromBackingInt(@intCast(b.instData(ty).lhs))), Bir.Inst.Index);
        if (params.len != arity) return 0;
        var n: u32 = 0;
        var i = params.len;
        while (i != 0 and b.instTag(params[i - 1]) == .type_unit) : (i -= 1) n += 1;
        return n;
    }

    fn arityRule(e: *Emitter, entry: Declared) ![]const u8 {
        if (entry.evidence == 0) return
        \\A sibling export takes exactly the parameters its `foreign` declaration promises
        \\(`docs/design/boundary.md` §4, check 4). Every call the compiler emits is
        \\saturated (`docs/design/backend.md` §6), so a miscount is never a partial
        \\application: it is an argument that arrives nowhere.
        ;
        return std.fmt.allocPrint(e.scratch,
            \\`{s}`'s annotation carries a `where` clause, so its export takes the EVIDENCE
            \\parameters first and the declared ones after
            \\(`docs/design/static-dispatch-spike.md` §8.1): {d} for the `where` clause and
            \\{d} declared, {d} in all. `core/List.js` writes a 2-ary `eq` with one
            \\constraint as `(m0, xs, ys)` for exactly this reason.
        , .{ entry.name, entry.evidence, entry.params.?, entry.evidence + entry.params.? });
    }

    // ---- boundary.md §9.4.5: the markup runtime's exports ----------------

    /// The markup runtime's source path, when the chain names a lowering
    /// this binary has and a runtime for it.
    fn markupRuntimePath(e: *Emitter) !?[]const u8 {
        const name = e.options.platform.lowering orelse return null;
        if (findLowering(name) == null) return null;
        const rel = e.options.platform.markup_runtime orelse return null;
        return try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.platform.lowering_root, rel });
    }

    /// Whether the chain names no runtime file at all, program or markup,
    /// and a runtime module and a lowering this binary has: the module is
    /// then the whole runtime, and supplies every export, `run` among them
    /// (`boundary.md` §5.2 and §9.2, amended 2026-10-02).
    fn moduleIsRuntime(e: *const Emitter) bool {
        const p = e.options.platform;
        if (p.runtime != null or p.markup_runtime != null) return false;
        // A runtime module without markup (`boundary.md` §5.2, amended
        // 2026-11-03): the chain has no lowering, and the module is the
        // whole runtime, `run` its one export.
        if (p.program_module != null) return true;
        if (p.markup_module == null) return false;
        return findLowering(p.lowering orelse return false) != null;
    }

    /// The runtime module the chain names, under `"markup"` or at the top
    /// level, or null.
    fn runtimeModuleName(e: *const Emitter) ?[]const u8 {
        const p = e.options.platform;
        return p.markup_module orelse p.program_module;
    }

    /// The manifest that named the runtime module: the lowering package's,
    /// or the package's that declares the top-level `"module"`.
    fn runtimeModuleManifest(e: *Emitter) ![]const u8 {
        const p = e.options.platform;
        const root = if (p.markup_module != null) p.lowering_root else p.program_module_root;
        return std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ root, Manifest.file_name });
    }

    /// Whether the markup runtime is also the program runtime (§9.2): one
    /// file, copied once, whose exports include `run` — or no file, the
    /// runtime module being both (`moduleIsRuntime`).
    fn markupRuntimeIsProgramRuntime(e: *Emitter) bool {
        if (e.genericRuntimeSelected()) return false;
        const p = e.options.platform;
        if (e.moduleIsRuntime()) return true;
        const markup = p.markup_runtime orelse return false;
        const program = p.runtime orelse return false;
        return std.mem.eql(u8, markup, program) and std.mem.eql(u8, p.lowering_root, p.runtime_root);
    }

    /// One export the markup runtime must have: a lowering's well-known
    /// one, a markup primitive of the vocabulary (with the declaration it
    /// answers to), or `run`.
    const Expected = struct {
        name: []const u8,
        arity: u32,
        primitive: ?struct { file: SourceStore.Index, token: u32, declared: Declared } = null,
    };

    /// `boundary.md` §9.4.5: the markup runtime is held to §4's checks 2, 3
    /// and 4 against the union of the lowering's declared exports, one per
    /// markup primitive of the vocabulary, and `run` when it is also the
    /// program runtime — as a sibling is against its module's `foreign`s.
    fn checkMarkupRuntime(e: *Emitter) !void {
        const runtime_file = try e.markupRuntimePath();
        if (runtime_file == null and !e.moduleIsRuntime()) return;
        // A runtime module without markup (§5.2, amended 2026-11-03) has no
        // lowering to ask for a list: `run` is its one export.
        const lowering: ?*const beni_markup.Lowering = if (e.options.platform.lowering) |name| findLowering(name) else null;
        const lowering_name = if (lowering) |l| l.name else "";
        var expected: std.ArrayList(Expected) = .empty;
        if (lowering) |l| for (l.runtime) |r| try expected.append(e.scratch, .{ .name = r.name, .arity = r.arity });
        // With no runtime file, `run` is asked of the module only when the
        // chain declares a `program` for it to run.
        const runs = e.markupRuntimeIsProgramRuntime() and (!e.moduleIsRuntime() or e.options.platform.program != null);
        if (runs) try expected.append(e.scratch, .{ .name = "run", .arity = 1 });
        // A lowering with no run-time value of the markup type refuses
        // every use of a primitive (§9.4.6, version 1.6), so its runtime
        // implements none — unless it has run-time markup values after all
        // (`Lowering.markup_values`, version 1.47), each primitive then the
        // export `Lowering.primitives` names for it.
        if (e.graph().markup.vocabulary) |vocabulary| if (lowering != null and (lowering.?.no_markup_values == null or lowering.?.markup_values)) {
            const b = e.bir(vocabulary);
            const file = e.graph().moduleFile(vocabulary);
            const dispatch = e.dispatchOf(vocabulary);
            for (b.decls, 0..) |d, index| {
                if (d.kind != .vocab_markup) continue;
                // A copy: `supplied` keeps the name past `Lower.internFixedNames`,
                // which grows the pool, and a slice of it would then point at
                // the pool's old storage — a primitive no lowering finds.
                const own_name = e.session.interner.slice(b.symbol(d.name));
                const renamed = for (lowering.?.primitives) |x| {
                    if (std.mem.eql(u8, x.name, own_name)) break x.runtime;
                } else own_name;
                const name = try e.scratch.dupe(u8, renamed);
                // A primitive named like one of the lowering's own exports
                // would be two exports of one name.
                var clash = false;
                for (lowering.?.runtime) |r| clash = clash or std.mem.eql(u8, r.name, name);
                if (clash) {
                    try e.report(
                        .duplicate_declaration,
                        file,
                        d.name_token,
                        \\The markup primitive `{s}` has the name of an export the markup lowering `{s}`
                        \\imports from its runtime.
                        \\
                        \\A markup primitive is the markup runtime's export of its name, beside the
                        \\lowering's own exports (`docs/design/boundary.md` §9.4.5), so the two would be
                        \\one export. Rename the primitive.
                    ,
                        .{ name, lowering_name },
                    );
                    continue;
                }
                const use = Convention.ofDecl(dispatch, b, @intCast(index));
                try expected.append(e.scratch, .{
                    .name = name,
                    .arity = use.evidence + use.arity,
                    .primitive = .{ .file = file, .token = d.name_token, .declared = .{
                        .name = name,
                        .token = d.name_token,
                        .evidence = use.evidence,
                        .params = if (d.annotation == .none) null else use.arity,
                        .is_function = use.arity != 0,
                    } },
                });
            }
        };
        // The runtime module supplies what it declares; the file, the rest.
        try e.takeSupplied(&expected, lowering_name);

        const path = runtime_file orelse return e.reportUnsupplied(expected.items, lowering_name);
        const bytes = e.readAsset(path) orelse {
            try e.reportInFile(
                .foreign_sibling_missing,
                .{ .path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.platform.lowering_root, Manifest.file_name }) },
                \\I cannot find the markup runtime `{s}`.
                \\
                \\A platform that names a markup lowering names the JavaScript file its emitted
                \\code imports in its manifest's `"markup"` `"runtime"`
                \\(`docs/design/boundary.md` §9.2).
            ,
                .{path},
            );
            return;
        };
        const found = try Sibling.scan(e.scratch, bytes);
        try e.checkProgramImports(path, bytes);
        for (expected.items) |want| {
            const got = find(found.exports, want.name) orelse {
                if (want.primitive) |p| {
                    try e.report(
                        .foreign_export_mismatch,
                        p.file,
                        p.token,
                        \\The markup runtime `{s}` does not export `{s}`.
                        \\
                        \\A markup primitive is implemented by the build's markup runtime, one export of
                        \\its name (`docs/design/boundary.md` §9.3, §9.4.5). Add
                        \\`export const {s} = …;` to it.
                    ,
                        .{ path, want.name, want.name },
                    );
                } else try e.reportInFile(
                    .foreign_export_mismatch,
                    .{ .path = path, .source = bytes },
                    \\This markup runtime does not export `{s}`, which the markup lowering `{s}` imports.
                    \\
                    \\A markup runtime exports exactly what its lowering declares, the vocabulary's
                    \\markup primitives and, when it is the program runtime too, `run`
                    \\(`docs/design/boundary.md` §9.4.5). Add `export const {s} = …;` taking {d}
                    \\parameter{s}.
                ,
                    .{ want.name, lowering_name, want.name, want.arity, plural(want.arity) },
                );
                continue;
            };
            if (want.primitive) |p| {
                try e.checkArity(p.file, path, bytes, p.declared, got);
                continue;
            }
            const written: ?u32 = switch (got.arity) {
                .function => |n| n,
                else => null,
            };
            if (written == want.arity) continue;
            try e.reportInFile(
                .foreign_arity_mismatch,
                inSibling(path, bytes, got.offset, @intCast(want.name.len)),
                \\`{s}` is written {s}, and the markup lowering `{s}` calls it with {d} argument{s}.
                \\
                \\Every call emitted code makes is saturated (`docs/design/backend.md` §6), so a
                \\miscounted export takes an argument that never arrives
                \\(`docs/design/boundary.md` §4, check 4; §9.4.5). Write its parameter list at the
                \\export: {d} parameter{s}.
            ,
                .{
                    want.name,
                    if (written) |n| try std.fmt.allocPrint(e.scratch, "with {d} parameter{s}", .{ n, plural(n) }) else "so that its parameters cannot be counted",
                    lowering_name,
                    want.arity,
                    plural(want.arity),
                    want.arity,
                    plural(want.arity),
                },
            );
        }
        for (found.exports) |got| {
            var known = false;
            for (expected.items) |want| known = known or std.mem.eql(u8, want.name, got.name);
            if (known) continue;
            try e.reportInFile(
                .foreign_export_mismatch,
                inSibling(path, bytes, got.offset, @intCast(got.name.len)),
                \\This markup runtime exports `{s}`, which neither the markup lowering `{s}` nor the
                \\vocabulary declares.
                \\
                \\A markup runtime exports exactly the lowering's declared exports and one per
                \\markup primitive (`docs/design/boundary.md` §9.4.5), so that every export is a
                \\node elimination can see. Stop exporting it, or declare the primitive.
            ,
                .{ got.name, lowering_name },
            );
        }
        for (found.unbound) |reference| {
            try e.reportInFile(
                .foreign_unbound_reference,
                inSibling(path, bytes, reference.offset, @intCast(reference.text.len)),
                \\This file uses `{s}`, which it never imports.
                \\
                \\A markup runtime's references are covered by its own `import` statements, as a
                \\sibling's are (`docs/design/boundary.md` §4, check 3; §9.4.5).
            ,
                .{reference.text},
            );
        }
        for (found.relative_imports) |specifier| {
            try e.reportInFile(
                .not_implemented,
                inSibling(path, bytes, specifier.offset, @intCast(specifier.text.len)),
                \\This file imports {s}, and I cannot relocate that yet.
                \\
                \\A markup runtime is renamed as it is copied into the output, as a sibling is
                \\(`docs/design/backend.md` §2), so a specifier that names a file would name
                \\nothing. Import a package, or inline the helper.
            ,
                .{specifier.text},
            );
        }
    }

    /// A chain with no runtime file (`moduleIsRuntime`): every export the
    /// runtime module does not supply has nowhere else to come from, so
    /// each is reported — a markup primitive at its declaration, the rest
    /// against the manifest that named the module.
    fn reportUnsupplied(e: *Emitter, unsupplied: []const Expected, lowering_name: []const u8) !void {
        // A module that is not there was reported by `takeSupplied`.
        if (e.runtime_module == null) return;
        const module_name = e.runtimeModuleName().?;
        for (unsupplied) |want| {
            if (want.primitive) |p| {
                try e.report(
                    .foreign_export_mismatch,
                    p.file,
                    p.token,
                    \\The runtime module `{s}` declares no `pub` value `{s}`, and this platform names no
                    \\markup runtime file to supply it.
                    \\
                    \\A markup primitive is implemented by the build's markup runtime
                    \\(`docs/design/boundary.md` §9.3, §9.4.5), which here is the module alone (§9.2).
                    \\Declare `{s}` in it.
                ,
                    .{ module_name, want.name, want.name },
                );
                continue;
            }
            try e.reportInFile(
                .foreign_export_mismatch,
                .{ .path = try e.runtimeModuleManifest() },
                \\The runtime module `{s}` declares no `pub` value `{s}`, which {s}, and this
                \\platform names no runtime file to supply it.
                \\
                \\A platform whose manifest names no `"runtime"` has its runtime module as its whole
                \\runtime (`docs/design/boundary.md` §5.2, §9.2), so the module must declare every
                \\export: here `{s}`, taking {d} parameter{s}.
            ,
                .{
                    module_name,
                    want.name,
                    if (std.mem.eql(u8, want.name, "run"))
                        "the entry file hands `main` to"
                    else
                        try std.fmt.allocPrint(e.scratch, "the markup lowering `{s}` imports", .{lowering_name}),
                    want.name,
                    want.arity,
                    plural(want.arity),
                },
            );
        }
    }

    /// Checked interface view, including alias arguments. No checker inference
    /// runs in emit: this reads the immutable schemes it already proved.
    fn genericRuntimeSelected(e: *const Emitter) bool {
        if (e.session.entry_plan.validated) return e.selectedRuntime() != null;
        // Before validation this selects the legacy markup export request,
        // not an executable or trusted runtime. Publication follows below.
        const program = e.options.platform.program orelse return false;
        for (e.options.platform.entry_kinds) |kind| {
            if (std.mem.eql(u8, program, kind.definition.programType)) return true;
        }
        return false;
    }

    fn entryRun(e: *const Emitter) ?struct { module: Graph.Index, decl: u32 } {
        if (e.selectedRuntime()) |runner| return .{ .module = runner.module, .decl = runner.decl };
        const module = e.runtime_module orelse return null;
        const runner = e.suppliedAs("run") orelse return null;
        return .{ .module = module, .decl = runner.decl };
    }

    const RuntimeType = struct {
        iface: *const Interface,
        at: Interface.TermIndex,
        bindings: []const RuntimeType = &.{},
    };

    fn expandRuntimeType(e: *Emitter, original: RuntimeType) !RuntimeType {
        var view = original;
        for (0..max_alias_depth) |_| {
            const term = view.iface.term(view.at);
            switch (term.tag) {
                .@"var" => {
                    if (term.lhs >= view.bindings.len) return view;
                    view = view.bindings[term.lhs];
                },
                .alias => {
                    const ref = view.iface.typeRef(@fromBackingInt(@intCast(term.lhs))) orelse return view;
                    if (ref.body == .none) return view;
                    const args = view.iface.range(term.rhs);
                    const bindings = try e.scratch.alloc(RuntimeType, args.len);
                    for (args, bindings) |arg, *binding| binding.* = .{ .iface = view.iface, .at = @fromBackingInt(@intCast(arg)), .bindings = view.bindings };
                    view = .{ .iface = view.iface, .at = ref.body, .bindings = bindings };
                },
                else => return view,
            }
        }
        return view;
    }

    fn runtimeNamesProgram(e: *Emitter, original: RuntimeType, qualified: []const u8, arity: u32, generic: ?Interface.Scheme) !bool {
        const view = try e.expandRuntimeType(original);
        const term = view.iface.term(view.at);
        if (term.tag != .app) return false;
        const ref = view.iface.typeRef(@fromBackingInt(@intCast(term.lhs))) orelse return false;
        if (ref.package != .platform or
            !std.mem.eql(u8, e.session.interner.slice(view.iface.symbol(ref.module)), platformModule(qualified)) or
            !std.mem.eql(u8, e.session.interner.slice(view.iface.symbol(ref.name)), shortName(qualified))) return false;
        const args = view.iface.range(term.rhs);
        if (args.len != arity) return false;
        if (generic) |scheme| {
            const seen = try e.scratch.alloc(u32, args.len);
            for (args, 0..) |arg, i| {
                const argument = try e.expandRuntimeType(.{ .iface = view.iface, .at = @fromBackingInt(@intCast(arg)), .bindings = view.bindings });
                const t = argument.iface.term(argument.at);
                if (t.tag != .@"var" or t.lhs >= scheme.quantified_count) return false;
                const quantified = view.iface.quantified(scheme, t.lhs);
                if ((quantified.flags() & ~(Interface.Quantified.wire_bit | Interface.Quantified.crosses_bit)) != 0 or quantified.constraints_len != 0) return false;
                for (seen[0..i]) |previous| if (previous == t.lhs) return false;
                seen[i] = t.lhs;
            }
        }
        return true;
    }

    fn entryKindError(e: *Emitter, kind: EntryKind, comptime fmt: []const u8, args: anytype) !void {
        try e.reportInFile(.invalid_entry_kind, .{ .path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ kind.root, Manifest.file_name }) }, fmt, args);
    }

    fn entryKindModule(e: *Emitter, name: []const u8) !?Graph.Index {
        return e.graph().find(.platform, try e.session.interner.getOrPut(e.gpa, name));
    }

    const RuntimeValue = struct { module: Graph.Index, decl: u32, iface: *const Interface, scheme: Interface.Scheme, scheme_index: Interface.SchemeIndex };

    fn entryKindValue(e: *Emitter, qualified: []const u8) !?RuntimeValue {
        const module = try e.entryKindModule(platformModule(qualified)) orelse return null;
        const decl = e.moduleValue(module, shortName(qualified)) orelse return null;
        if (module.int() >= e.session.resolution.interfaces.len) return null;
        const iface = &e.session.resolution.interfaces[module.int()];
        const b = e.bir(module);
        const value = iface.findValue(&e.session.interner, b.symbol(b.decls[decl].name)) orelse return null;
        const scheme_index = iface.values[@backingInt(value)].scheme;
        if (scheme_index == .none or @backingInt(scheme_index) >= iface.schemes.len) return null;
        return .{ .module = module, .decl = decl, .iface = iface, .scheme = iface.schemes[@backingInt(scheme_index)], .scheme_index = scheme_index };
    }

    /// A concrete record exposes its field path now. Generic variables retain
    /// the path obligation in the entry row for instantiation; they are not
    /// certified Wire merely because this structural check succeeds.
    fn entryRolesFit(e: *Emitter, original: RuntimeType, row: Manifest.EntryKind) !bool {
        const root = try e.expandRuntimeType(original);
        const term = root.iface.term(root.at);
        if (term.tag != .app) return false;
        const args = root.iface.range(term.rhs);
        for (row.parameters) |parameter| {
            if (parameter.index >= args.len) return false;
            var view: RuntimeType = .{ .iface = root.iface, .at = @fromBackingInt(@intCast(args[parameter.index])), .bindings = root.bindings };
            for (parameter.path) |field_name| {
                view = try e.expandRuntimeType(view);
                const field_type = view.iface.term(view.at);
                if (field_type.tag == .@"var") break;
                if (field_type.tag != .record) return false;
                const fields = view.iface.range(field_type.lhs);
                var found: ?Interface.TermIndex = null;
                var i: usize = 0;
                while (i < fields.len) : (i += 2) {
                    const symbol = view.iface.symbol(@fromBackingInt(@intCast(fields[i])));
                    if (std.mem.eql(u8, e.session.interner.slice(symbol), field_name)) {
                        found = @fromBackingInt(@intCast(fields[i + 1]));
                        break;
                    }
                }
                view.at = found orelse return false;
            }
        }
        return true;
    }

    fn checkConstructorRecord(e: *Emitter, original: RuntimeType, machine: bool) !bool {
        const view = try e.expandRuntimeType(original);
        const term = view.iface.term(view.at);
        if (term.tag != .record) return false;
        const extension = try e.expandRuntimeType(.{
            .iface = view.iface,
            .at = @fromBackingInt(@intCast(term.rhs)),
            .bindings = view.bindings,
        });
        if (extension.iface.term(extension.at).tag != .empty_record) return false;
        const fields = view.iface.range(term.lhs);
        const names: []const []const u8 = if (machine) &.{ "init", "update", "subscriptions", "request" } else &.{ "init", "start", "handle" };
        const arities: []const u32 = if (machine) &.{ 2, 3, 1, 2 } else &.{ 2, 2, 3 };
        if (fields.len != names.len * 2) return false;
        for (names, arities) |name, arity| {
            var found = false;
            var field_index: usize = 0;
            while (field_index < fields.len) : (field_index += 2) {
                const symbol = view.iface.symbol(@fromBackingInt(@intCast(fields[field_index])));
                if (!std.mem.eql(u8, e.session.interner.slice(symbol), name)) continue;
                const field = try e.expandRuntimeType(.{ .iface = view.iface, .at = @fromBackingInt(@intCast(fields[field_index + 1])), .bindings = view.bindings });
                const function = field.iface.term(field.at);
                if (function.tag != .func or field.iface.range(function.lhs).len != arity) return false;
                found = true;
            }
            if (!found) return false;
        }
        return true;
    }

    fn checkEntryKinds(e: *Emitter) !void {
        const plan = &e.session.entry_plan;
        plan.reset();
        if (e.options.platform.entry_kinds.len == 0) return;
        errdefer plan.reset();
        var active: std.ArrayList(EntryKind) = .empty;
        for (e.options.platform.entry_kinds) |kind| {
            const name = platformModule(kind.definition.programType);
            const symbol = try e.session.interner.getOrPut(e.gpa, name);
            if (e.graph().find(.platform, symbol) == null) {
                const waiting = for (0..e.session.store.count()) |fi| {
                    const file: SourceStore.Index = @fromBackingInt(@intCast(fi));
                    if (e.session.store.package(file) == .platform and e.session.store.isEmbedded(file) and
                        std.mem.eql(u8, e.session.store.moduleName(file), name)) break true;
                } else false;
                if (waiting) continue;
            }
            try active.append(e.scratch, kind);
        }
        e.options.platform.entry_kinds = active.items;
        const Identity = struct { module: Graph.Index, type: Interface.TypeIndex };
        const identities = try e.scratch.alloc(?Identity, e.options.platform.entry_kinds.len);
        @memset(identities, null);
        for (e.options.platform.entry_kinds, 0..) |kind, kind_index| {
            const row = kind.definition;
            const errors_before = e.diagnostics.items.len;
            const realm = std.meta.stringToEnum(EntryPlan.Realm, row.realm);
            if (realm == null) {
                try e.entryKindError(kind, "The entry kind `{s}` names unknown realm `{s}`.", .{ row.programType, row.realm });
                continue;
            }
            const program_module = try e.entryKindModule(platformModule(row.programType)) orelse {
                try e.entryKindError(kind, "I cannot find the entry kind's Program module `{s}`.", .{platformModule(row.programType)});
                continue;
            };
            if (program_module.int() >= e.session.resolution.interfaces.len) continue;
            const program_iface = &e.session.resolution.interfaces[program_module.int()];
            const program_name = try e.session.interner.getOrPut(e.gpa, shortName(row.programType));
            const type_index = program_iface.findType(&e.session.interner, program_name) orelse {
                try e.entryKindError(kind, "The entry kind `{s}` must name a public nominal Program type.", .{row.programType});
                continue;
            };
            const identity: Identity = .{ .module = program_module, .type = type_index };
            const duplicate = for (identities[0..kind_index]) |previous| {
                if (previous) |actual| if (actual.module == identity.module and actual.type == identity.type) break true;
            } else false;
            identities[kind_index] = identity;
            if (duplicate) {
                try e.entryKindError(kind, "The entry kind `{s}` is declared more than once. A Program type identifies one entry kind.", .{row.programType});
                continue;
            }
            const program_type = program_iface.types[@backingInt(type_index)];
            if (program_type.kind == .alias) {
                try e.entryKindError(kind, "The entry kind `{s}` names an alias. Name its nominal Program type instead.", .{row.programType});
                continue;
            }
            for (row.parameters, 0..) |parameter, parameter_index| {
                if (parameter.index >= program_type.arity or (!std.mem.eql(u8, parameter.role, "wire") and !std.mem.eql(u8, parameter.role, "local"))) {
                    try e.entryKindError(kind, "The entry kind `{s}` has an invalid type-parameter role at index {d}.", .{ row.programType, parameter.index });
                    continue;
                }
                for (parameter.path) |field| if (field.len == 0) {
                    try e.entryKindError(kind, "The entry kind `{s}` has an empty field in a type-role path.", .{row.programType});
                };
                for (row.parameters[0..parameter_index]) |previous| {
                    if (previous.index != parameter.index) continue;
                    const prefix = @min(previous.path.len, parameter.path.len);
                    var overlap = true;
                    for (previous.path[0..prefix], parameter.path[0..prefix]) |a, b| overlap = overlap and std.mem.eql(u8, a, b);
                    if (overlap) try e.entryKindError(kind, "The entry kind `{s}` has overlapping type roles at index {d}.", .{ row.programType, parameter.index });
                }
            }
            for (0..program_type.arity) |parameter_index| {
                const covered = for (row.parameters) |parameter| {
                    if (parameter.index == parameter_index) break true;
                } else false;
                if (!covered) try e.entryKindError(kind, "The entry kind `{s}` has no role for type parameter {d}.", .{ row.programType, parameter_index });
            }
            var constructors: std.ArrayList(EntryPlan.Constructor) = .empty;
            for (row.constructors) |constructor| {
                const protocol_known = std.mem.eql(u8, constructor.callbackProtocol, "handlers") or std.mem.eql(u8, constructor.callbackProtocol, "machine");
                const value = try e.entryKindValue(constructor.name);
                if (!protocol_known or value == null) {
                    try e.entryKindError(kind, "The entry constructor `{s}` must resolve to a public beni function and name callbackProtocol handlers or machine.", .{constructor.name});
                    continue;
                }
                const root = try e.expandRuntimeType(.{ .iface = value.?.iface, .at = value.?.scheme.body });
                const term = root.iface.term(root.at);
                if (term.tag != .func or constructor.parameter >= root.iface.range(term.lhs).len or
                    !try e.runtimeNamesProgram(.{ .iface = root.iface, .at = @fromBackingInt(@intCast(term.rhs)), .bindings = root.bindings }, row.programType, program_type.arity, null))
                {
                    try e.entryKindError(kind, "The entry constructor `{s}` has an invalid callback parameter index or Program result.", .{constructor.name});
                    continue;
                }
                if (!try e.entryRolesFit(.{ .iface = root.iface, .at = @fromBackingInt(@intCast(term.rhs)), .bindings = root.bindings }, row)) {
                    try e.entryKindError(kind, "The entry constructor `{s}` has a Program result that does not contain the declared type-role paths.", .{constructor.name});
                }
                const callback = root.iface.range(term.lhs)[constructor.parameter];
                if (!try e.checkConstructorRecord(.{ .iface = root.iface, .at = @fromBackingInt(@intCast(callback)), .bindings = root.bindings }, std.mem.eql(u8, constructor.callbackProtocol, "machine"))) {
                    try e.entryKindError(kind, "The entry constructor `{s}` needs a closed `{s}` callback record with the protocol's field arities.", .{ constructor.name, constructor.callbackProtocol });
                }
                try constructors.append(e.scratch, .{
                    .value = .{ .module = value.?.module, .decl = value.?.decl, .scheme = value.?.scheme_index },
                    .parameter = constructor.parameter,
                    .protocol = std.meta.stringToEnum(EntryPlan.Protocol, constructor.callbackProtocol).?,
                });
            }
            var launches: std.ArrayList(EntryPlan.Launch) = .empty;
            for (row.launches) |launch| {
                const value = try e.entryKindValue(launch.name) orelse {
                    try e.entryKindError(kind, "I cannot find the public beni entry launch `{s}`.", .{launch.name});
                    continue;
                };
                const root = try e.expandRuntimeType(.{ .iface = value.iface, .at = value.scheme.body });
                const term = root.iface.term(root.at);
                const args = if (term.tag == .func) root.iface.range(term.lhs) else &.{};
                if (launch.parameter >= args.len or
                    !try e.runtimeNamesProgram(.{ .iface = root.iface, .at = @fromBackingInt(@intCast(args[launch.parameter])), .bindings = root.bindings }, row.programType, program_type.arity, null))
                {
                    try e.entryKindError(kind, "The entry launch `{s}` has an invalid Program parameter index or type.", .{launch.name});
                    continue;
                }
                if (!try e.entryRolesFit(.{ .iface = root.iface, .at = @fromBackingInt(@intCast(args[launch.parameter])), .bindings = root.bindings }, row)) {
                    try e.entryKindError(kind, "The entry launch `{s}` has a Program parameter that does not contain the declared type-role paths.", .{launch.name});
                }
                try launches.append(e.scratch, .{
                    .value = .{ .module = value.module, .decl = value.decl, .scheme = value.scheme_index },
                    .parameter = launch.parameter,
                });
            }
            const run_name = try std.fmt.allocPrint(e.scratch, "{s}.run", .{row.runtime});
            const runner = try e.entryKindValue(run_name) orelse {
                try e.entryKindError(kind, "The entry kind `{s}` needs runtime module `{s}` with a public beni `run` value.", .{ row.programType, row.runtime });
                continue;
            };
            const file = e.graph().moduleFile(runner.module);
            if (file.int() >= e.session.file_layers.len or e.session.file_layers[file.int()] != kind.layer) {
                try e.entryKindError(kind, "The runtime module `{s}` must belong to the platform package declaring entry kind `{s}`.", .{ row.runtime, row.programType });
                continue;
            }
            const root = try e.expandRuntimeType(.{ .iface = runner.iface, .at = runner.scheme.body });
            const term = root.iface.term(root.at);
            if (term.tag != .func) {
                try e.report(.invalid_entry_kind, file, e.bir(runner.module).decls[runner.decl].name_token, "`{s}.run` must take exactly one `{s}` and return `⊤`, with no evidence parameters or specialized type arguments.", .{ row.runtime, row.programType });
                continue;
            }
            const args = root.iface.range(term.lhs);
            const result = try e.expandRuntimeType(.{ .iface = root.iface, .at = @fromBackingInt(@intCast(term.rhs)), .bindings = root.bindings });
            const convention = Convention.ofDecl(e.dispatchOf(runner.module), e.bir(runner.module), runner.decl);
            if (term.tag != .func or args.len != 1 or convention.arity != 1 or convention.evidence != 0 or result.iface.term(result.at).tag != .unit or
                !try e.runtimeNamesProgram(.{ .iface = root.iface, .at = @fromBackingInt(@intCast(args[0])), .bindings = root.bindings }, row.programType, program_type.arity, runner.scheme))
            {
                try e.report(.invalid_entry_kind, file, e.bir(runner.module).decls[runner.decl].name_token, "`{s}.run` must take exactly one `{s}` and return `⊤`, with no evidence parameters or specialized type arguments.", .{ row.runtime, row.programType });
                continue;
            }
            var may_suspend = false;
            if (runner.iface.effectBlock(runner.scheme)) |effects| {
                var sites = effects.sites();
                while (sites.next()) |site| {
                    if (site.root != 0) continue;
                    // Alias expansions still name run's own arrow. Structural
                    // steps enter a parameter/result or another nested value.
                    const own_arrow = for (site.steps) |step| {
                        if (Interface.EffectBlock.stepKind(step) != @backingInt(@import("../check/Walk.zig").StepKind.expansion) or
                            Interface.EffectBlock.stepIndex(step) != 0) break false;
                    } else true;
                    if (!own_arrow) continue;
                    const class = effects.class(site.class);
                    const effect_dependency = for (class.deps) |dependency| {
                        if (dependency & Interface.EffectBlock.realm_only == 0) break true;
                    } else false;
                    may_suspend = may_suspend or class.rung == 2 or (effect_dependency and !class.sync);
                }
            }
            if (may_suspend) {
                try e.report(.entry_runtime_suspends, file, e.bir(runner.module).decls[runner.decl].name_token, "`{s}.run` may suspend, but the generated entry calls it synchronously. Install listeners, start an owned root fiber, then return; initialization may suspend inside that fiber.", .{row.runtime});
                continue;
            }
            if (e.options.platform.program) |program| if (std.mem.eql(u8, program, row.programType)) {
                if (e.exportsProgram()) {
                    try e.entryKindError(kind, "The generic entry runtime for `{s}` returns `⊤`, so it cannot also supply the result required by exports program.", .{row.programType});
                    continue;
                }
            };
            if (e.diagnostics.items.len != errors_before) continue;
            const constructor_start: u32 = @intCast(plan.constructors.len);
            for (constructors.items) |constructor| try plan.constructors.append(e.gpa, constructor);
            const launch_start: u32 = @intCast(plan.launches.len);
            for (launches.items) |launch| try plan.launches.append(e.gpa, launch);
            const role_start: u32 = @intCast(plan.roles.len);
            for (row.parameters) |parameter| {
                const symbols = try e.scratch.alloc(InternPool.Symbol, parameter.path.len);
                for (parameter.path, symbols) |field, *symbol| symbol.* = try e.session.interner.getOrPut(e.gpa, field);
                try plan.appendRole(e.gpa, parameter.index, std.meta.stringToEnum(EntryPlan.RoleKind, parameter.role).?, symbols);
            }
            const resolved = try plan.appendKind(e.gpa, .{
                .program = e.session.checked.types.find(e.graph(), .platform, try e.session.interner.getOrPut(e.gpa, platformModule(row.programType)), program_name),
                .module = program_module,
                .interface_type = type_index,
                .arity = program_type.arity,
                .realm = realm.?,
                .layer = kind.layer,
                .runtime = .{ .module = runner.module, .decl = runner.decl, .scheme = runner.scheme_index },
                .constructors = .{ .start = constructor_start, .len = @intCast(constructors.items.len) },
                .launches = .{ .start = launch_start, .len = @intCast(launches.items.len) },
                .roles = .{ .start = role_start, .len = @intCast(row.parameters.len) },
            });
            if (e.options.platform.program) |program| if (std.mem.eql(u8, program, row.programType)) {
                plan.selected = resolved;
            };
        }
        if (!e.options.library and !e.hasErrors() and e.options.platform.entry_kinds.len != 0 and e.options.platform.runtime == null and !e.moduleIsRuntime() and plan.selected == .none) {
            if (e.options.platform.program) |program| try e.reportInFile(.invalid_entry_kind, .{ .path = try e.manifestPath() }, "The platform has no runtime file or entryKinds row for its top Program `{s}`.", .{program});
        }
        if (e.hasErrors()) plan.reset() else plan.finish();
    }

    // ---- boundary.md §9.2: the runtime module -----------------------------

    /// The runtime module the chain names, or null (`boundary.md` §9.2, *A
    /// runtime module*).
    fn markupModule(e: *Emitter) !?Graph.Index {
        const name = e.runtimeModuleName() orelse return null;
        return e.graph().find(.platform, try e.session.interner.getOrPut(e.gpa, name));
    }

    /// `beni:<Module>`, the specifier the markup runtime imports it by.
    fn programSpecifier(e: *Emitter) !?[]const u8 {
        const name = e.runtimeModuleName() orelse return null;
        return try std.fmt.allocPrint(e.scratch, "beni:{s}", .{name});
    }

    /// The declaration of the runtime module's `pub` value `name` that has
    /// a body, or null.
    fn moduleValue(e: *Emitter, module: Graph.Index, name: []const u8) ?u32 {
        const b = e.bir(module);
        for (b.decls, 0..) |d, index| {
            if (d.kind != .value or !d.is_pub or d.body == .none) continue;
            if (std.mem.eql(u8, e.session.interner.slice(b.symbol(d.name)), name)) return @intCast(index);
        }
        return null;
    }

    /// Take out of `expected` every export the runtime module supplies, held
    /// to its count (`boundary.md` §9.2): no evidence, and the declared
    /// count of parameters, a trailing run of `()` counted or not, as check
    /// 4 counts a sibling's. A markup primitive is supplied likewise, and
    /// its uses then read the module's value (`Lower.primitiveName`).
    fn takeSupplied(e: *Emitter, expected: *std.ArrayList(Expected), lowering_name: []const u8) !void {
        const name = e.runtimeModuleName() orelse return;
        const module = try e.markupModule() orelse {
            if (e.options.platform.markup_module != null) try e.reportInFile(
                .foreign_sibling_missing,
                .{ .path = try e.runtimeModuleManifest() },
                \\I cannot find the runtime module `{s}`.
                \\
                \\A platform's manifest may name, in `"markup"` `"module"`, a beni module of its
                \\own whose `pub` values stand in for markup runtime exports
                \\(`docs/design/boundary.md` §9.2), and this platform has no module of that name.
            ,
                .{name},
            ) else try e.reportInFile(
                .foreign_sibling_missing,
                .{ .path = try e.runtimeModuleManifest() },
                \\I cannot find the runtime module `{s}`.
                \\
                \\A platform's manifest may name, in a top-level `"module"`, a beni module of its
                \\own whose `pub` value `run` the entry file hands `main` to
                \\(`docs/design/boundary.md` §5.2), and this platform has no module of that name.
            ,
                .{name},
            );
            return;
        };
        if (module.int() >= e.session.resolution.interfaces.len) return;
        const b = e.bir(module);
        const file = e.graph().moduleFile(module);
        const dispatch = e.dispatchOf(module);
        const iface = &e.session.resolution.interfaces[module.int()];
        var supplied: std.ArrayList(Lower.Markup.Supplied) = .empty;
        var k: usize = 0;
        while (k < expected.items.len) {
            const want = expected.items[k];
            const decl = e.moduleValue(module, want.name);
            const index = decl orelse {
                k += 1;
                continue;
            };
            _ = expected.orderedRemove(k);
            const d = b.decls[index];
            const use = Convention.ofDecl(dispatch, b, index);
            const units = unitTail(b, d.annotation, use.arity);
            if (use.evidence != 0 or want.arity > use.arity or want.arity + units < use.arity) {
                try e.report(
                    .foreign_arity_mismatch,
                    file,
                    d.name_token,
                    \\`{s}` stands in for the markup runtime's export of that name, and the markup
                    \\lowering `{s}` calls it with {d} argument{s}.
                    \\
                    \\Every call emitted code makes is saturated (`docs/design/backend.md` §6), so a
                    \\runtime module's value must take exactly what its lowering passes, and no
                    \\`where` evidence (`docs/design/boundary.md` §9.2).
                ,
                    .{ want.name, lowering_name, want.arity, plural(want.arity) },
                );
                continue;
            }
            const value = iface.findValue(&e.session.interner, b.symbol(d.name)) orelse continue;
            try supplied.append(e.scratch, .{ .name = want.name, .decl = index, .value = @backingInt(value) });
        }
        e.runtime_module = module;
        e.supplied = supplied.items;
    }

    /// The runtime module's export `name` supplies, or null.
    fn suppliedAs(e: *const Emitter, name: []const u8) ?Lower.Markup.Supplied {
        for (e.supplied) |s| if (std.mem.eql(u8, s.name, name)) return s;
        return null;
    }

    /// The markup runtime's `import { … } from "beni:<Module>"`: every name
    /// must be one of the module's `pub` values, written as it declares it
    /// (`boundary.md` §9.2). The names are the file's coarse roots.
    fn checkProgramImports(e: *Emitter, path: []const u8, bytes: []const u8) !void {
        const spec = try e.programSpecifier() orelse return;
        const module = e.runtime_module orelse return;
        const tokens = Minify.tokenize(e.scratch, bytes) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            // Copied as written; an import it holds is then check 3's.
            error.Unsupported => return,
        };
        var names: std.ArrayList([]const u8) = .empty;
        for (try Minify.programImports(e.scratch, bytes, tokens, spec)) |imp| {
            if (imp.renamed) |offset| try e.reportInFile(
                .not_implemented,
                inSibling(path, bytes, offset, 2),
                \\This file imports from its runtime module under a name of its own.
                \\
                \\The runtime module's values are written in the markup runtime by the names the
                \\module declares (`docs/design/boundary.md` §9.2). Drop the `as`.
            ,
                .{},
            );
            for (imp.names) |n| {
                if (e.moduleValue(module, n.name) == null) {
                    try e.reportInFile(
                        .foreign_unbound_reference,
                        inSibling(path, bytes, n.offset, @intCast(n.name.len)),
                        \\This file imports `{s}` from `{s}`, whose module declares no `pub` value of that name.
                        \\
                        \\A markup runtime may import the `pub` values of its runtime module
                        \\(`docs/design/boundary.md` §9.2).
                    ,
                        .{ n.name, spec },
                    );
                    continue;
                }
                try names.append(e.scratch, n.name);
            }
        }
        e.program_names = names.items;
    }

    /// The runtime module's roots (`backend.md` §15.1, *The runtime
    /// module*), coarse: every export it supplies and every value the file
    /// imports from it.
    fn coarseRuntimeRoots(e: *Emitter) ![]const Reach.Node {
        var out: std.ArrayList(Reach.Node) = .empty;
        try e.workerHostRoots(&out);
        if (e.selectedRuntime()) |runner| try out.append(e.scratch, .{ .module = runner.module, .kind = .decl, .index = runner.decl });
        const module = e.runtime_module orelse return out.items;
        for (e.supplied) |s| try out.append(e.scratch, .{ .module = module, .kind = .decl, .index = s.decl });
        for (e.program_names) |n| if (e.moduleValue(module, n)) |decl| {
            try out.append(e.scratch, .{ .module = module, .kind = .decl, .index = decl });
        };
        return out.items;
    }

    /// The runtime module's roots once every module is lowered: the values
    /// a lowering imported, `run` and `start` where the entry file calls
    /// them, and the values the kept part of the file imports.
    fn preciseRuntimeRoots(e: *Emitter, entry: ?Entry) ![]const Reach.Node {
        var out: std.ArrayList(Reach.Node) = .empty;
        try e.workerHostRoots(&out);
        if (e.selectedRuntime()) |runner| try out.append(e.scratch, .{ .module = runner.module, .kind = .decl, .index = runner.decl });
        const module = e.runtime_module orelse return out.items;
        var names: std.ArrayList([]const u8) = .empty;
        try names.appendSlice(e.scratch, e.module_uses.items);
        if (entry != null) {
            if (e.suppliedAs("run") != null) try names.append(e.scratch, "run");
            if (e.suppliedAs("start") != null and try e.startData() != null) try names.append(e.scratch, "start");
            // The page's unmount (`boundary.md` §9.4.5, amended 2026-10-17):
            // the page may call it whatever the program reached.
            if (e.suppliedAs("stop") != null) try names.append(e.scratch, "stop");
            // What a development entry calls when the program's modules
            // throw while they load (`boundary.md` §9.8.10 (c), #1994).
            if (e.loadGuard() != null) try names.append(e.scratch, load_failed);
        } else {
            // A build with no entry file (`--library`): the page's own
            // entry mounts the exported program, so the program runtime's
            // exports are written as the hand-written file's are, whole.
            for ([_][]const u8{ "run", "start", "flush", "stop" }) |w| {
                if (e.suppliedAs(w) != null) try names.append(e.scratch, w);
            }
        }
        const uses = try e.programUses();
        try names.appendSlice(e.scratch, uses);
        e.program_uses = uses;

        for (names.items) |n| if (e.moduleValue(module, n)) |decl| {
            try out.append(e.scratch, .{ .module = module, .kind = .decl, .index = decl });
        };
        return out.items;
    }

    /// The values of the runtime module the markup runtime's kept part
    /// imports: all of them when the file is copied whole, none when it is
    /// not written.
    fn programUses(e: *Emitter) ![]const []const u8 {
        const spec = try e.programSpecifier() orelse return &.{};
        const source = try e.markupRuntimePath() orelse return &.{};
        const program_runtime = e.markupRuntimeIsProgramRuntime();
        if (!e.uses_markup_runtime and !program_runtime) return &.{};
        const bytes = e.readAsset(source) orelse return &.{};
        if (!e.options.release) return e.program_names;
        return try Minify.programUses(e.scratch, bytes, spec, try e.markupRuntimeKeep()) orelse e.program_names;
    }

    /// The exports `--release` keeps of the markup runtime: what the
    /// modules import, and, when it is the program runtime too, `run` and
    /// `start`. A build with an entry file imports them there; a build with
    /// no entry file (`--library`) keeps them all the same, as it keeps the
    /// file's other exports whole (issue #1877). `copyAssets` cuts the file
    /// to these, and `programUses` reads the imports of the same kept part,
    /// so the two cannot disagree.
    ///
    /// The names are the file's OWN exports to keep, never imports: when the
    /// module supplies `run` or `start`, keeping a file export of that name
    /// is a no-op if the file has none, and if it has one, `copyAssets`
    /// writes it, so its imports must be listed. `rewriteProgramImports`
    /// writes only names of the file's own `import … from "beni:<Module>"`,
    /// so a name the file declares never enters an import.
    fn markupRuntimeKeep(e: *Emitter) ![]const []const u8 {
        var keep: std.ArrayList([]const u8) = .empty;
        if (e.markupRuntimeIsProgramRuntime()) try keep.appendSlice(e.scratch, &.{ "run", "start" });
        try keep.appendSlice(e.scratch, e.markup_exports.items);
        return keep.items;
    }

    /// The whole-program name of the runtime module's value `name`.
    fn moduleName(e: *Emitter, module: Graph.Index, name: []const u8) !JsIr.Name {
        return .{
            .module = e.graph().moduleName(module).toOptional(),
            .base = try e.session.interner.getOrPut(e.gpa, name),
            .tag = JsIr.Name.no_tag,
        };
    }

    /// How the build spells the runtime module's value `name` where another
    /// file imports it: `Rt$first` in a development build, its short name
    /// under `--release`.
    fn moduleSpelling(e: *Emitter, module: Graph.Index, name: []const u8) ![]const u8 {
        if (e.options.release) {
            // Rooted, so live, so its module named it and the table has it.
            const ordinal = e.globals.lookup(try e.moduleName(module, name)).?;
            var buf: [8]u8 = undefined;
            return try e.scratch.dupe(u8, Rename.spell(ordinal, &buf));
        }
        var text: std.ArrayList(u8) = .empty;
        for (e.session.interner.slice(e.graph().moduleName(module))) |c| try text.append(e.scratch, if (c == '.') '$' else c);
        try text.append(e.scratch, '$');
        try text.appendSlice(e.scratch, name);
        return text.items;
    }

    /// The markup runtime as it is written in a build that is not one file:
    /// each `import { … } from "beni:<Module>"` an import of the names the
    /// kept part of the file mentions, spelled as the build spells them,
    /// from the module's file (`backend.md` §15.1, *The runtime module*).
    /// The edits go with the text, for its map (§11.2, *Hand-written
    /// JavaScript*, amended 2026-11-04).
    fn rewriteProgramImports(e: *Emitter, bytes: []const u8, out: []const u8) !HandText {
        const spec = try e.programSpecifier() orelse return .{ .text = bytes };
        const module = e.runtime_module orelse return .{ .text = bytes };
        const tokens = Minify.tokenize(e.scratch, bytes) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            error.Unsupported => return .{ .text = bytes },
        };
        const imports = try Minify.programImports(e.scratch, bytes, tokens, spec);
        if (imports.len == 0) return .{ .text = bytes };
        const target = try relativeSpecifier(e.scratch, out, try e.outputPath(module));
        var text: std.ArrayList(u8) = .empty;
        var edits: std.ArrayList(HandText.Edit) = .empty;
        var at: usize = 0;
        for (imports) |imp| {
            try text.appendSlice(e.scratch, bytes[at..imp.bytes_start]);
            const start = text.items.len;
            var first = true;
            for (imp.names) |n| {
                const used = for (e.program_uses) |u| {
                    if (std.mem.eql(u8, u, n.name)) break true;
                } else false;
                if (!used) continue;
                try text.appendSlice(e.scratch, if (first) "import { " else ", ");
                first = false;
                try text.print(e.scratch, "{s} as {s}", .{ try e.moduleSpelling(module, n.name), n.name });
            }
            if (!first) try text.print(e.scratch, " }} from \"{s}\";", .{target});
            try edits.append(e.scratch, .{ .text_start = @intCast(start), .text_end = @intCast(text.items.len), .file_start = imp.bytes_start, .file_end = imp.bytes_end });
            at = imp.bytes_end;
        }
        try text.appendSlice(e.scratch, bytes[at..]);
        return .{ .text = text.items, .file = bytes, .edits = edits.items };
    }

    fn dispatchOf(e: *Emitter, m: Graph.Index) *const Dispatch {
        if (m.int() >= e.session.checked.dispatch.len) return &Dispatch.empty;
        return &e.session.checked.dispatch[m.int()];
    }

    // ---- boundary.md §5: `main`, resolved per platform --------------------

    /// The module that declares `main`, and the declaration's index.
    ///
    /// The entry point is found rather than named on the command line: a
    /// build is a pair of entry point and platform (§5.3), and in a project
    /// with one `main` the entry point is not information the user should
    /// have to repeat. A project with two would be two builds, which is
    /// exactly §5.3's full-stack case, and the build says so rather than guessing.
    fn findEntry(e: *Emitter) !?Entry {
        var found: ?Entry = null;
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const file = e.graph().moduleFile(m);
            if (e.session.store.package(file) != .app) continue;
            const b = e.bir(m);
            for (b.decls, 0..) |d, index| {
                if (d.kind != .value) continue;
                if (b.symbol(d.name) != InternPool.WellKnown.main.symbol()) continue;
                if (found) |previous| {
                    // Which of the two is "the first" is the lower MODULE
                    // INDEX, which comes from the file index and never
                    // from argument or completion order (CLAUDE.md rule 5),
                    // so the message is the same however the build was
                    // invoked.
                    const first_file = e.graph().moduleFile(previous.module);
                    const first_token = e.bir(previous.module).decl(previous.decl).name_token;
                    const first = e.tokenPosition(first_file, first_token);
                    const second = e.tokenPosition(file, d.name_token);
                    try e.report(
                        .duplicate_main,
                        file,
                        d.name_token,
                        \\This project has more than one `main`.
                        \\
                        \\`{s}` declares one at `{s}:{d}:{d}` and `{s}` another at
                        \\`{s}:{d}:{d}`. A build is a pair of ONE entry point and ONE platform
                        \\(`docs/design/boundary.md` §5.3), so two entry points are two builds: give
                        \\each its own, or pass `--library` if this project is not a program.
                    ,
                        .{
                            e.session.store.moduleName(first_file),
                            e.session.store.path(first_file),
                            first.line,
                            first.col,
                            e.session.store.moduleName(file),
                            e.session.store.path(file),
                            second.line,
                            second.col,
                        },
                    );
                    return null;
                }
                found = .{ .module = m, .decl = @fromBackingInt(@intCast(@as(u32, @intCast(index)))) };
            }
        }
        const entry = found orelse {
            // **An absence has no token** (§5). It used to be reported on
            // file 0, token 0 — whatever the run enumerated first, which in
            // the corpus golden was an `import` and read as if the import
            // were the mistake. There is no honest thing to underline, so
            // nothing is: the diagnostic is reported against a FILE at 1:1
            // with no excerpt, and the message says which file and why.
            // Which file is `rule 5` deterministic — the first app module
            // by module index, which comes from the file index and never
            // from argument or completion order.
            const app = e.firstAppModule();
            const path = if (app) |a| e.session.store.path(e.graph().moduleFile(a)) else "";
            try e.reportInFile(
                .missing_main,
                .{ .path = path, .source = null },
                \\I cannot find `main` in this project.
                \\
                \\A program's entry point is a declaration called `main` whose type is the
                \\`Program` the platform owns — here `{s}` (`docs/design/boundary.md` §5). Add
                \\one to any module of this project.
                \\
                \\There is nothing to underline, because the mistake is an absence: this is
                \\reported against `{s}`, {s}.
            ,
                .{
                    try e.writtenProgramName(null),
                    path,
                    try e.entryFileRule(),
                },
            );
            return null;
        };
        try e.checkMainType(entry);
        return entry;
    }

    const Entry = struct { module: Graph.Index, decl: Bir.DeclIndex };

    /// `main`'s type is a platform fact (§5), so it is checked against the
    /// platform's declared `Program` rather than against a hardcoded name.
    ///
    /// The check reads the ANNOTATION and requires there to be one. That is
    /// a real rule and worth stating: `main` is where the program meets the
    /// platform, and an inferred type there would let a build succeed with
    /// `main` bound to something the runtime cannot run. With the annotation
    /// present the checker has already proved the body matches it, so
    /// comparing the annotation is a complete check and costs no inference.
    /// The annotation is compared through its aliases (`expandedTypeName`):
    /// an alias of the `Program` is the `Program`.
    fn checkMainType(e: *Emitter, entry: Entry) !void {
        const file = e.graph().moduleFile(entry.module);
        const b = e.bir(entry.module);
        const d = b.decl(entry.decl);
        const annotation = d.annotation.unwrap() orelse return e.report(
            .main_not_program,
            file,
            d.name_token,
            \\`main` needs a type annotation.
            \\
            \\It is where your program meets the platform, and the platform decides what type
            \\it has (`docs/design/boundary.md` §5). Write:
            \\
            \\    main : {s}
            \\
            \\above the definition.
        ,
            .{try e.writtenProgramName(entry.module)},
        );
        const program = e.options.platform.program orelse "";
        const expected = try e.platformProgramType(program);
        if (e.expandedTypeName(entry.module, b, annotation, null, 0)) |t| {
            if (expected != .none and t.id == expected) return;
            if (expected != .none and
                std.mem.eql(u8, t.module, e.session.interner.slice(e.session.checked.types.entry(expected).module_name)) and
                std.mem.eql(u8, t.name, e.session.interner.slice(e.session.checked.types.entry(expected).name)))
            {
                return e.report(.main_not_program, file, d.name_token,
                    \\`main` must use the platform's `{s}`.
                    \\
                    \\This annotation names `{s}` from a different package. Matching names
                    \\are not the same nominal type. Rename the local module so it does not shadow
                    \\the platform module.
                , .{ try e.writtenProgramName(entry.module), e.writtenTypeName(entry.module, t) });
            }
        }
        // The message names the type as it was WRITTEN, alias and all: that
        // is the name the reader can find above the definition.
        const actual = e.typeName(b, annotation);
        try e.report(
            .main_not_program,
            file,
            d.name_token,
            \\`main` must be a `{s}`.
            \\
            \\This one is annotated `{s}`. The platform owns the type of the entry point and
            \\hands out the only values of it (`docs/design/boundary.md` §5); a `Program` is
            \\what you get back from one of its functions.
        ,
            .{
                try e.writtenProgramName(entry.module),
                if (actual) |t| e.writtenTypeName(entry.module, t) else "something else",
            },
        );
    }

    /// Resolve the manifest's platform-owned type through the same aliases as
    /// the entry annotation. A missing type has no identity to impersonate.
    fn platformProgramType(e: *Emitter, program: []const u8) !CheckedTypes.TypeId {
        const types = &e.session.checked.types;
        const id = types.find(
            e.graph(),
            .platform,
            try e.session.interner.getOrPut(e.gpa, platformModule(program)),
            try e.session.interner.getOrPut(e.gpa, shortName(program)),
        );
        if (id == .none) return .none;
        const named = types.entry(id);
        if (named.kind != .alias) return id;
        const b = e.bir(named.module);
        const body = b.decl(named.decl).annotation.unwrap() orelse return .none;
        const expanded = e.expandedTypeName(named.module, b, body, null, 0) orelse return .none;
        return expanded.id;
    }

    /// A resolved type reference, split into the two halves a message needs.
    const TypeRef = struct { module: []const u8, name: []const u8, id: CheckedTypes.TypeId = .none };

    /// An alias being looked through by `expandedTypeName`: its parameters,
    /// and the arguments of the use being expanded, which are instructions
    /// of the USE's module and mean what they mean under the use's own
    /// frame.
    const AliasFrame = struct {
        params: []const InternPool.Symbol,
        args: []const Bir.Inst.Index,
        use_module: Graph.Index,
        use_bir: *const Bir,
        use_frame: ?*const AliasFrame,
    };

    /// Deeper than any alias chain the checker lets through: a recursive
    /// alias is `recursive_alias` before a build gets here.
    const max_alias_depth = 256;

    /// The nominal type a written type names once every alias at its root
    /// is looked through (`boundary.md` §5: an alias is the same type, so
    /// `main : App` with `type alias App = Node.Program` is a program), or
    /// null for anything that is not a named type — a function, a record,
    /// an unbound parameter. An applied nominal Program is accepted when
    /// entryKinds supplies its checked generic runtime contract; legacy
    /// platform program declarations retain their zero-argument contract.
    fn expandedTypeName(
        e: *Emitter,
        module: Graph.Index,
        b: *const Bir,
        inst: Bir.Inst.Index,
        frame: ?*const AliasFrame,
        depth: u32,
    ) ?TypeRef {
        if (depth > max_alias_depth) return null;
        const d = b.instData(inst);
        const tag = b.instTag(inst);
        const head_tag, const head_data, const args = switch (tag) {
            .type_var => {
                const f = frame orelse return null;
                const symbol = b.symbol(@fromBackingInt(@intCast(d.lhs)));
                for (f.params, 0..) |p, i| {
                    if (p != symbol) continue;
                    if (i >= f.args.len) return null;
                    return e.expandedTypeName(f.use_module, f.use_bir, f.args[i], f.use_frame, depth + 1);
                }
                return null;
            },
            .type_top, .ext_type => .{ tag, d, &[_]Bir.Inst.Index{} },
            .type_app => blk: {
                const head: Bir.Inst.Index = @fromBackingInt(@intCast(d.lhs));
                break :blk .{ b.instTag(head), b.instData(head), b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index) };
            },
            else => return null,
        };
        const types = &e.session.checked.types;
        const id = types.headId(module, head_tag, head_data);
        if (id == .none) return null;
        const named = types.entry(id);
        if (named.kind != .alias) {
            if (args.len != 0 and !e.genericRuntimeSelected()) return null;
            return .{
                .module = e.session.interner.slice(named.module_name),
                .name = e.session.interner.slice(named.name),
                .id = id,
            };
        }
        const alias_bir = e.bir(named.module);
        const decl = alias_bir.decl(named.decl);
        const body = decl.annotation.unwrap() orelse return null;
        const inner: AliasFrame = .{
            .params = alias_bir.declTypeParams(decl),
            .args = args,
            .use_module = module,
            .use_bir = b,
            .use_frame = frame,
        };
        return e.expandedTypeName(named.module, alias_bir, body, &inner, depth + 1);
    }

    /// The type a reference names, or null for anything else (a function, a
    /// record, an application).
    fn typeName(e: *Emitter, b: *const Bir, inst: Bir.Inst.Index) ?TypeRef {
        const d = b.instData(inst);
        switch (b.instTag(inst)) {
            .ext_type => {
                const m: Graph.Index = @fromBackingInt(@intCast(d.lhs));
                if (m.int() >= e.session.resolution.interfaces.len) return null;
                const iface = &e.session.resolution.interfaces[m.int()];
                if (d.rhs >= iface.types.len) return null;
                return .{
                    .module = e.session.interner.slice(e.graph().moduleName(m)),
                    .name = e.session.interner.slice(iface.symbols[@backingInt(iface.types[d.rhs].name)]),
                };
            },
            .type_top => {
                if (d.lhs >= b.decls.len) return null;
                return .{
                    .module = e.session.store.moduleName(e.graph().moduleFile(e.currentModuleOf(b))),
                    .name = e.session.interner.slice(b.symbol(b.decls[d.lhs].name)),
                };
            },
            else => return null,
        }
    }

    /// **A type is printed the way the reader could write it** where the
    /// diagnostic points (`checker.md` §8.2's rule, applied to a message
    /// the checker does not raise).
    ///
    /// `Render.zig` prints every type name bare because it prints from a
    /// type store, where a name has no module attached; this message reads
    /// a BIR annotation instead, and used to print the resolver's internal
    /// `Module.Name` — so a user who wrote `main : Int` was told about
    /// `Basics.Int`, which is a name no beni source may contain. The rule
    /// here is the conservative one: bare when `scope` can read it bare —
    /// the prelude (`language.md` Appendix A), the module's own types, and
    /// a name an import exposes — and `Alias.Name` otherwise, which is
    /// always writable given the import that is already there.
    fn writtenTypeName(e: *Emitter, scope: Graph.Index, t: TypeRef) []const u8 {
        if (e.readsBare(scope, t)) return t.name;
        const b = e.bir(scope);
        for (b.imports) |imp| {
            if (!std.mem.eql(u8, e.session.interner.slice(b.symbol(imp.module)), t.module)) continue;
            const alias = e.session.interner.slice(b.symbol(imp.alias));
            return std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ alias, t.name }) catch t.name;
        }
        return std.fmt.allocPrint(e.scratch, "{s}.{s}", .{ t.module, t.name }) catch t.name;
    }

    /// Whether `scope` may write `t` with no qualifier at all.
    fn readsBare(e: *Emitter, scope: Graph.Index, t: TypeRef) bool {
        // The module's own declarations.
        if (std.mem.eql(u8, e.session.store.moduleName(e.graph().moduleFile(scope)), t.module)) return true;
        const symbol = e.session.interner.find(t.name) orelse return false;
        // The prelude (Appendix A): in scope in every module, with no
        // import to qualify it by.
        if (prelude.wellKnown(symbol)) |w| {
            if (prelude.typeModule(w)) |owner| {
                if (std.mem.eql(u8, e.session.interner.slice(owner.symbol()), t.module)) return true;
            }
        }
        const b = e.bir(scope);
        for (b.imports) |imp| {
            if (!std.mem.eql(u8, e.session.interner.slice(b.symbol(imp.module)), t.module)) continue;
            for (b.importExposed(imp)) |name| {
                if (b.symbol(name.name) == symbol) return true;
            }
        }
        return false;
    }

    /// The platform's `Program` as the module the diagnostic points at
    /// could write it. `scope` is null when there is no module to ask —
    /// `missing_main` before an entry module exists — and the answer is
    /// then the manifest's own module-qualified spelling, which is always
    /// readable.
    fn writtenProgramName(e: *Emitter, scope: ?Graph.Index) ![]const u8 {
        const qualified = e.options.platform.program orelse "";
        const at = scope orelse e.firstAppModule() orelse return qualified;
        return e.writtenTypeName(at, .{
            .module = platformModule(qualified),
            .name = shortName(qualified),
        });
    }

    /// The first module of the ROOT package by module index — the sorted
    /// path, never argument or completion order (CLAUDE.md rule 5). It is
    /// the file `missing_main` is reported against, because an absence has
    /// no file of its own and this one is the same however the build was
    /// invoked.
    fn firstAppModule(e: *Emitter) ?Graph.Index {
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            if (e.session.store.package(e.graph().moduleFile(m)) == .app) return m;
        }
        return null;
    }

    /// Why `missing_main` names the file it names, in a form that can be
    /// finished with a full stop.
    fn entryFileRule(e: *Emitter) ![]const u8 {
        var count: u32 = 0;
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            if (e.session.store.package(e.graph().moduleFile(m)) == .app) count += 1;
        }
        if (count <= 1) return "this project's only module";
        return std.fmt.allocPrint(
            e.scratch,
            "the first of this project's {d} modules by path",
            .{count},
        );
    }

    fn currentModuleOf(e: *Emitter, b: *const Bir) Graph.Index {
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            if (e.bir(m) == b) return m;
        }
        return @fromBackingInt(@intCast(0));
    }

    /// `--fuzz --release`: each program's message type, written as the
    /// annotation of the `update` it names (`Fields.Seed`), for the boundary
    /// to keep; false when a program's `update` has none — a lambda — and
    /// the build must then keep every name.
    fn fuzzSeeds(e: *Emitter) !bool {
        const n = e.graph().count();
        const a = e.scratch;
        const birs = try a.alloc(*const Bir, n);
        const names = try a.alloc([]const u8, n);
        const packages = try a.alloc(SourceStore.Package, n);
        const targets = try a.alloc(bool, n);
        for (0..n) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            birs[i] = e.bir(m);
            names[i] = e.session.store.moduleName(e.graph().moduleFile(m));
            packages[i] = e.graph().modulePackage(m);
            targets[i] = false;
        }
        const w = try Writes.init(.{
            .gpa = e.gpa,
            .graph = e.graph(),
            .birs = birs,
            .provenance = e.session.resolution.provenance,
            .dispatch = e.session.checked.dispatch,
            .interner = &e.session.interner,
            .module_names = names,
            .packages = packages,
            .own = try e.ownCode(a, names),
            .targets = targets,
        });
        defer w.deinit();
        var seeds: std.ArrayList(Fields.Seed) = .empty;
        for (try w.runCalls()) |call| {
            const prog = call.program;
            if (prog.update_decl == Writes.none) return false;
            const b = e.bir(@fromBackingInt(@intCast(prog.update_module)));
            const annotation = b.decls[prog.update_decl].annotation.unwrap() orelse return false;
            if (b.instTag(annotation) != .type_fn) return false;
            const params = b.extraSlice(b.subRange(@fromBackingInt(@intCast(b.instData(annotation).lhs))), Bir.Inst.Index);
            if (params.len == 0) return false;
            try seeds.append(a, .{ .module = @fromBackingInt(@intCast(prog.update_module)), .inst = params[0] });
        }
        e.fuzz_seeds = seeds.items;
        return true;
    }

    /// `--fuzz` (`browser-direct.md` §8.3, the contract's item 1): every
    /// constructor of every module is reached, so no `case` arm is dropped
    /// for a constructor nothing builds (`backend.md` §9): a fuzzer sends
    /// messages the program itself never makes, of its message type and of
    /// every type the payloads name, and both platforms must run the arms.
    /// `roots`, and the shared validators' (`share_roots`).
    fn withShareRoots(e: *Emitter, roots: []const Reach.Node) ![]const Reach.Node {
        if (e.share_roots.len == 0) return roots;
        var out: std.ArrayList(Reach.Node) = .empty;
        try out.appendSlice(e.scratch, roots);
        try out.appendSlice(e.scratch, e.share_roots);
        return out.items;
    }

    /// Which validators the build shares (`SchemaShare.decide`), from the
    /// workers the first walk kept; the helpers it shares become roots, and
    /// the walk is taken again over the same edge lists. Sharing adds
    /// `core/Schema` values and nothing that reaches a worker, so the
    /// decision the second walk would make is the first's.
    fn shareValidators(e: *Emitter) !void {
        const sg = if (e.schema_graph) |*g| g else return;
        // A size optimisation, priced on what ships: a development build
        // writes every branch in place, as it did.
        if (!e.options.release) return;
        sg.share = try SchemaShare.decide(e.scratch, sg, &e.live);
        e.share_roots = try SchemaShare.roots(e.scratch, sg, sg.share);
        if (e.share_roots.len == 0) return;
        e.extra_roots = try e.withShareRoots(e.extra_roots);
        try e.walk();
    }

    /// `shareValidators` again, after a walk from narrower roots: true when
    /// the decision changed and `share_roots` with it. A narrower walk can
    /// only drop worker sets, so the new set is a subset of the old and one
    /// more walk settles it.
    fn reshareValidators(e: *Emitter) !bool {
        const sg = if (e.schema_graph) |*g| g else return false;
        if (!e.options.release) return false;
        const again = try SchemaShare.decide(e.scratch, sg, &e.live);
        if (again.set.eql(sg.share.set)) return false;
        sg.share = again;
        e.share_roots = try SchemaShare.roots(e.scratch, sg, again);
        return true;
    }

    fn withFuzzRoots(e: *Emitter, roots: []const Reach.Node) ![]const Reach.Node {
        if (!e.options.fuzz) return roots;
        var out: std.ArrayList(Reach.Node) = .empty;
        try out.appendSlice(e.scratch, roots);
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            for (0..e.bir(m).ctors.len) |c| try out.append(e.scratch, .{ .module = m, .kind = .ctor, .index = @intCast(c) });
        }
        return out.items;
    }

    // ---- The write-set pass, for a program lowering (version 1.7) ---------

    /// `Lower.Direct`: every program constructor's call the write-set pass
    /// finds (`Writes.runCalls`), with its keys, their steps, its holes by
    /// read set and which key's writes conflict with which read set
    /// (`write-sets.md` §2.5); and, in a development build, which
    /// declarations reach `Debug` (`browser-direct.md` §8.3). Serial, in
    /// module and instruction order: nothing here depends on `--jobs`.
    /// The write-set pass over the whole program, run before reachability
    /// so that the pieces a program site lifts (`browser-inline.md` §7) are
    /// nodes of the walk; `buildDirect` reads what it found.
    /// Per module: whether the write-set pass reads it as the program's own
    /// code (`Writes.Input.own`): an app module, or a module of a platform
    /// layer that is not the platform — not the layer that owns the
    /// lowering, nor one that declares a program constructor or placement
    /// the lowering names, nor anything those layers depend on. That is a
    /// project's own layers above the platform, whether the platform is
    /// read from the binary or from a directory (`browser-inline.md` §8.3,
    /// amended 2026-10-19).
    fn ownCode(e: *Emitter, a: std.mem.Allocator, names: []const []const u8) ![]bool {
        const n = e.graph().count();
        const own = try a.alloc(bool, n);
        const layers = e.options.platform.file_layers;
        const chain = e.session.options.chain;
        var platform: u64 = 0;
        if (chain) |c| {
            if (c.firstMarkup("lowering")) |lw| platform |= c.layers[lw.layer].sees;
            if (findLowering(e.options.platform.lowering orelse "")) |lowering| {
                for (0..n) |i| {
                    const m: Graph.Index = @fromBackingInt(@intCast(i));
                    if (e.graph().modulePackage(m) != .platform) continue;
                    const f = e.graph().moduleFile(m).int();
                    if (f >= layers.len) continue;
                    const named = for (lowering.programs) |p| {
                        if (std.mem.eql(u8, p.module, names[i])) break true;
                    } else for (lowering.placements) |p| {
                        if (std.mem.eql(u8, p.module, names[i])) break true;
                    } else false;
                    if (named) platform |= c.layers[layers[f]].sees;
                }
            }
        }
        for (own, 0..) |*o, i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            o.* = switch (e.graph().modulePackage(m)) {
                .app => true,
                .core => false,
                .platform => blk: {
                    const f = e.graph().moduleFile(m).int();
                    if (chain == null or f >= layers.len) break :blk false;
                    break :blk (platform & (@as(u64, 1) << @intCast(layers[f]))) == 0;
                },
            };
        }
        return own;
    }

    fn runWrites(e: *Emitter) !void {
        const profile_token = e.session.profile.begin();
        defer e.session.profile.end(0, profile_token, .writes, Profile.Event.no_file, 0);
        const n = e.graph().count();
        const a = e.scratch;
        const birs = try a.alloc(*const Bir, n);
        const names = try a.alloc([]const u8, n);
        const packages = try a.alloc(SourceStore.Package, n);
        const targets = try a.alloc(bool, n);
        for (0..n) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const f = e.graph().moduleFile(m);
            birs[i] = e.bir(m);
            names[i] = e.session.store.moduleName(f);
            packages[i] = e.graph().modulePackage(m);
            targets[i] = false;
        }
        // Version 1.14: the platform's `Sub` and `Cmd` values, by name.
        var effects: ?Writes.Effects = null;
        if (findLowering(e.options.platform.lowering.?).?.effects) |fx| {
            var found: Writes.Effects = .{ .command_context = fx.command_context };
            for (0..n) |i| {
                if (packages[i] != .platform) continue;
                const m: Graph.Index = @fromBackingInt(@intCast(i));
                const ref = struct {
                    fn of(em: *Emitter, mod: Graph.Index, name: []const u8) Writes.Effects.Ref {
                        const d = em.moduleValue(mod, name) orelse return .{};
                        return .{ .m = mod.int(), .d = d };
                    }
                }.of;
                if (std.mem.eql(u8, names[i], fx.sub)) {
                    found.sub_none = ref(e, m, "none");
                    found.sub_batch = ref(e, m, "batch");
                    found.sub_map = ref(e, m, "map");
                    found.sub_on = ref(e, m, "on");
                    found.sub_listen = ref(e, m, "listen");
                }
                if (std.mem.eql(u8, names[i], fx.cmd)) {
                    found.cmd_none = ref(e, m, "none");
                    found.cmd_batch = ref(e, m, "batch");
                    found.cmd_perform = ref(e, m, "perform");
                    if (fx.after_render) found.cmd_after_render = ref(e, m, "afterRender");
                    if (fx.keyed) {
                        found.cmd_keyed = ref(e, m, "keyed");
                        found.cmd_cancel = ref(e, m, "cancel");
                        found.cmd_cancel_all = ref(e, m, "cancelAll");
                        found.cmd_map = ref(e, m, "map");
                    }
                }
            }
            effects = found;
        }
        // A lowering whose handlers take a key's leaf fields (`Lowering.arm_fields`).
        const arm_fields = if (e.options.platform.lowering) |name| (if (findLowering(name)) |lw| lw.arm_fields else false) else false;
        // Per module, whether its record updates are written in place
        // (`ownership-checker.md` §31.10), for a lowering that holds a root's
        // slice (`browser-inline.md` §8.4, amended 2026-10-22).
        const in_place = try a.alloc(bool, n);
        for (in_place, 0..) |*x, i| x.* = arm_fields and !e.options.sanitize_records and e.recordsInPlaceChecked(i);
        const w = try Writes.init(.{
            .gpa = e.gpa,
            .graph = e.graph(),
            .birs = birs,
            .provenance = e.session.resolution.provenance,
            .dispatch = e.session.checked.dispatch,
            .interner = &e.session.interner,
            .module_names = names,
            .packages = packages,
            .own = try e.ownCode(a, names),
            .targets = targets,
            .share = !e.options.writes_no_share,
            .effects = effects,
            // `browser-inline` refuses a capped key, so the caps that only
            // bound precision are lifted for it (`write-sets.md`, *The caps*);
            // its handlers take a key's leaf fields, so a message of one
            // constructor is followed to its arm. Both are the one fact.
            .lift_caps = arm_fields,
            .follow_single = arm_fields,
            .in_place = if (arm_fields) in_place else &.{},
        });
        e.writes = w;
        e.writes_calls = try w.runCalls();
        e.writes_effects = effects;
        e.writes_birs = birs;
    }

    /// Whether module `i`'s record updates are all written in place by the
    /// checker's verdicts (`Check.records_in_place`): a build of a chain
    /// the checker judges, with no oracle (`Lower.Input.records_checked_plain`), of a
    /// module whose every update the checker accepted (§31.10).
    fn recordsInPlaceChecked(e: *const Emitter, i: usize) bool {
        const s = e.session;
        if (!s.enforce_records) return false;
        if (e.options.sanitize_lists or e.options.sanitize_records) return false;
        return i < s.checked.records_in_place.len and s.checked.records_in_place[i];
    }

    /// `browser-inline.md` §7: the pieces program sites lift — every
    /// subscription start that is a lambda of another module than its
    /// program's — each once, in program and declaration order; and the
    /// `subscriptions` fields no program site evaluates. Each piece is a
    /// root of reachability.
    /// `prerender.md` §7.2: in every tree but the prerender tree, `main`'s
    /// `Browser.prerender` call is compiled as its program, so neither the
    /// callee nor the route list is reached through it: a client page ships
    /// neither, nor what only the list names.
    /// `prerender.md` §8.4: `Browser.prerenderData`'s call is compiled as its
    /// lambda's body in every tree, so its callee is cut in each; its schema
    /// is the one the program decodes its value with, and stays.
    fn cutPrerender(e: *Emitter) !void {
        const lowering = findLowering(e.options.platform.lowering orelse return) orelse return;
        const spine = prerenders(e.session, lowering) orelse return;
        if (e.options.prerender == .tree and !spine.data) return;
        const b = e.bir(spine.module);
        const d = b.instData(spine.call);
        const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
        if (args.len != 2) return;
        var cuts: std.ArrayList(Reach.Cut) = .empty;
        try cuts.appendSlice(e.scratch, e.cuts);
        try cuts.append(e.scratch, .{ .module = spine.module, .lo = d.lhs, .hi = d.lhs });
        if (spine.data) {
            e.cuts = cuts.items;
            return;
        }
        try cuts.append(e.scratch, .{ .module = spine.module, .lo = try Lift.low(b, e.scratch, args[1].int()), .hi = args[1].int() });
        e.cuts = cuts.items;
    }

    /// `boundary.md` §9.4.6, version 1.14: a lowering that sets `constructs`
    /// compiles a program constructor's call as the mount alone, and
    /// `Lower.programCall` writes no callee. So the callee's edge is not
    /// followed: nothing imports the constructor, and a development build
    /// writes no module for it (`browser-inline.md` §10.5, amended
    /// 2026-11-09, #2106). The calls are those `Lower.findPrograms` finds:
    /// every `call` in a value declaration whose callee is one of the
    /// lowering's `programs`, in any module but core's, as every module is
    /// lowered with the lowering.
    fn cutConstructors(e: *Emitter, lowering: *const beni_markup.Lowering) !void {
        if (lowering.programs.len == 0) return;
        var cuts: std.ArrayList(Reach.Cut) = .empty;
        try cuts.appendSlice(e.scratch, e.cuts);
        const before = cuts.items.len;
        for (0..e.graph().count()) |mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            // Core imports no platform module, so it calls no constructor.
            if (e.graph().modulePackage(m) == .core) continue;
            const b = e.bir(m);
            const tags = b.insts.items(.tag);
            const data = b.insts.items(.data);
            for (b.decls) |decl| {
                if (!decl.kind.isValue()) continue;
                var at = decl.inst_start.int();
                while (at < decl.inst_end.int()) : (at += 1) {
                    if (tags[at] != .call) continue;
                    if (!e.isProgramConstructor(m, @fromBackingInt(data[at].lhs), lowering)) continue;
                    try cuts.append(e.scratch, .{ .module = m, .lo = data[at].lhs, .hi = data[at].lhs });
                }
            }
        }
        if (cuts.items.len != before) e.cuts = cuts.items;
    }

    /// Whether instruction `at` of module `m` names one of the lowering's
    /// program constructors: `Lower.programConstructorOf`'s rule, a value of
    /// a platform module whose module and name are one of `programs`.
    fn isProgramConstructor(e: *Emitter, m: Graph.Index, at: Bir.Inst.Index, lowering: *const beni_markup.Lowering) bool {
        const v = e.resolvedValue(m, at) orelse return false;
        if (e.graph().modulePackage(v.module) != .platform) return false;
        const module = e.session.interner.slice(e.graph().moduleName(v.module));
        const vb = e.bir(v.module);
        if (v.index >= vb.decls.len) return false;
        const name = e.session.interner.slice(vb.symbol(vb.decls[v.index].name));
        for (lowering.programs) |p| {
            if (std.mem.eql(u8, p.module, module) and std.mem.eql(u8, p.name, name)) return true;
        }
        return false;
    }

    /// `prerender.md` §8.4: the schema `Browser.prerenderData` is handed is
    /// statically known — a `schema` declaration's `S.schema ⊤`,
    /// `Schema.derived ⊤`, a primitive, or a composition of those by
    /// `Schema.list`, `Schema.nullable`, `Schema.converted` and generic
    /// arguments — or the build is refused, `program_shape`: a schema the
    /// library's builders make when the page runs holds its conversions as
    /// values no walk can read. In the prerender tree, each conversion and
    /// check of the plans it reaches, in whichever module, must be pure by
    /// the checker's answers at the calls its code makes, or the build is
    /// refused, `prerender_impure`, at the conversion.
    fn checkDataSchema(e: *Emitter) !void {
        const lowering = findLowering(e.options.platform.lowering orelse return) orelse return;
        const spine = prerenders(e.session, lowering) orelse return;
        if (!spine.data) return;
        const b = e.bir(spine.module);
        const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(b.instData(spine.call).rhs))), Bir.Inst.Index);
        if (args.len != 2) return;
        const count = e.graph().count();
        const birs = try e.scratch.alloc(*const Bir, count);
        for (birs, 0..) |*slot, i| slot.* = e.bir(@fromBackingInt(@intCast(@as(u32, @intCast(i)))));
        const sg: SchemaGraph = .{
            .graph = e.graph(),
            .plans = e.session.checked.plans,
            .birs = birs,
            .interfaces = e.session.resolution.interfaces,
            .provenance = e.session.resolution.provenance,
            .interner = &e.session.interner,
        };
        var refs: std.ArrayList(SchemaGraph.Ref) = .empty;
        var convs: std.ArrayList(Bir.Inst.Index) = .empty;
        const file = e.graph().moduleFile(spine.module);
        if (try e.staticSchema(&sg, spine.module, b, args[0], &refs, &convs, 0)) |at| {
            return e.report(.program_shape, file, b.insts.items(.main_token)[at.int()],
                \\A limit of the compiler: the schema a page's value is decoded with must be one the
                \\compiler can see whole — a `schema` declaration's `Page.schema ⊤`, `Schema.derived ⊤`,
                \\or those composed by `Schema.list`, `Schema.nullable` and `Schema.converted`, written
                \\here or in a constant of this module — and this is a schema made when the program
                \\runs, or a value of another module the build does not follow. A schema's conversions
                \\are values inside it that no walk of the program can read, so the build could not
                \\tell that decoding the value is pure (`docs/design/prerender.md` §8.4;
                \\`docs/design/browser-inline.md` §5, class 4). Declare it with `schema`, and name it
                \\here.
            , .{});
        }
        if (e.options.prerender != .tree) return;
        // Each `Schema.converted`'s conversion the schema's expression hands it:
        // its makers compute nothing else.
        for (convs.items) |c| if (try e.impureIn(spine.module, c)) return e.reportImpureConversion(spine.module, b.insts.items(.main_token)[c.int()]);
        // A `Schema.derived ⊤` is one of the derived codecs of `main`'s
        // module (`schema.md` §12.10): each joins the walk, which follows
        // what they reach, a nominal type's own `codec` among it.
        const codecs = sg.planOf(spine.module).codecs;
        for (0..codecs.len) |k| try refs.append(e.scratch, sg.codecTarget(spine.module, @intCast(k)));
        // Every definition the schema reaches, through references.
        var at: usize = 0;
        while (at < refs.items.len) : (at += 1) {
            const r = refs.items[at];
            const def = sg.definition(r.module, r.decl) orelse continue;
            const plan = sg.planOf(r.module);
            var nodes: std.ArrayList(SchemaPlan.NodeIndex) = .empty;
            try SchemaGraph.subtree(plan, e.scratch, def.root, &nodes);
            for (nodes.items) |n| {
                switch (SchemaGraph.tag(plan, n)) {
                    .reference => if (sg.target(r.module, @fromBackingInt(@intCast(SchemaGraph.lhs(plan, n))))) |t| {
                        const known = for (refs.items) |k| {
                            if (k.module == t.module and k.decl == t.decl) break true;
                        } else false;
                        if (!known) try refs.append(e.scratch, t);
                    },
                    .codec_ref => {
                        const t = sg.codecTarget(r.module, SchemaGraph.lhs(plan, n));
                        const known = for (refs.items) |k| {
                            if (k.module == t.module and k.decl == t.decl) break true;
                        } else false;
                        if (!known) try refs.append(e.scratch, t);
                    },
                    // A type's own `codec` (§12.10): its body, a schema the
                    // library's builders may make, and what it calls when
                    // it decodes.
                    .codec_value => {
                        const target = plan.value_targets[SchemaGraph.lhs(plan, n)];
                        const owner = e.graph().find(target.package, SchemaGraph.symbol(plan, target.module)) orelse continue;
                        const name = SchemaGraph.symbol(plan, target.name);
                        const ob = e.bir(owner);
                        for (ob.decls) |d| {
                            if (!d.kind.isValue() or ob.symbol(d.name) != name) continue;
                            const body = d.body.unwrap() orelse continue;
                            if (try e.impureIn(owner, body)) return e.reportImpureConversion(r.module, plan.nodes.items(.token)[@backingInt(n)]);
                        }
                    },
                    .conversion => {
                        const index = SchemaGraph.rhs(plan, n);
                        if (index >= plan.conversions.len) continue;
                        const c = plan.conversions[index];
                        if (try e.impureIn(r.module, c.expr)) return e.reportImpureConversion(r.module, c.token);
                    },
                    .check => {
                        const index = SchemaGraph.rhs(plan, n);
                        if (index >= plan.checks.len) continue;
                        const c = plan.checks[index];
                        const call = c.call.unwrap() orelse continue;
                        if (try e.impureIn(r.module, call)) return e.reportImpureConversion(r.module, c.token);
                    },
                    else => {},
                }
            }
        }
    }

    fn reportImpureConversion(e: *Emitter, m: Graph.Index, token: u32) !void {
        try e.report(.prerender_impure, e.graph().moduleFile(m), token,
            \\This program prerenders from each page's value, and decoding the value runs this
            \\conversion, which may have an effect or wait: it may read or change something outside
            \\the program. The build decodes each page's value with the schema, and the browser
            \\decodes the same text with it again before `init`, so a read of the host, the clock or
            \\randomness could make the two values differ (`docs/design/prerender.md` §8.4, §3.1).
            \\Make the conversion pure.
        , .{});
    }

    /// The instruction of `inst`'s subtree that makes the schema it is not
    /// statically known, or null when it is; each `schema` declaration it
    /// names appended to `refs` (`checkDataSchema`).
    fn staticSchema(e: *Emitter, sg: *const SchemaGraph, m: Graph.Index, b: *const Bir, inst: Bir.Inst.Index, refs: *std.ArrayList(SchemaGraph.Ref), convs: *std.ArrayList(Bir.Inst.Index), depth: u32) !?Bir.Inst.Index {
        if (depth > 64) return inst;
        const d = b.instData(inst);
        switch (b.instTag(inst)) {
            // A top-level schema of this module, `pageSchema = Page.schema ⊤`.
            .top => {
                if (d.lhs >= b.decls.len or b.decls[d.lhs].params != 0) return inst;
                const body = b.decls[d.lhs].body.unwrap() orelse return inst;
                return e.staticSchema(sg, m, b, body, refs, convs, depth + 1);
            },
            // `Schema.string`, `Schema.int`, … — core's primitives.
            .ext_value => {
                const name = e.coreSchemaValue(inst, b) orelse return inst;
                for ([_][]const u8{ "string", "bool", "int", "float", "finiteFloat", "null", "value" }) |p| {
                    if (std.mem.eql(u8, name, p)) return null;
                }
                return inst;
            },
            .call => {
                const callee: Bir.Inst.Index = @fromBackingInt(@intCast(d.lhs));
                const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
                const cd = b.instData(callee);
                switch (b.instTag(callee)) {
                    // `S.schema a₁ … aₙ`: the declaration, and each argument.
                    .schema_member_top, .ext_schema_member => {
                        const ref: SchemaGraph.Ref = if (b.instTag(callee) == .schema_member_top) blk: {
                            if (std.enums.fromInt(Interface.SchemaMember.Kind, cd.rhs) != .schema) return inst;
                            break :blk .{ .module = m, .decl = cd.lhs };
                        } else blk: {
                            const other: Graph.Index = @fromBackingInt(@intCast(cd.lhs));
                            if (other.int() >= sg.interfaces.len or other.int() >= sg.provenance.len) return inst;
                            const iface = &sg.interfaces[other.int()];
                            if (cd.rhs >= iface.schema_members.len) return inst;
                            const member = iface.schema_members[cd.rhs];
                            if (member.kind != .schema) return inst;
                            const decl = sg.provenance[other.int()].schemaDecl(@backingInt(member.schema)) orelse return inst;
                            break :blk .{ .module = other, .decl = decl.int() };
                        };
                        try refs.append(e.scratch, ref);
                        for (args) |a| {
                            if (b.instTag(a) == .unit) continue;
                            if (try e.staticSchema(sg, m, b, a, refs, convs, depth + 1)) |bad| return bad;
                        }
                        return null;
                    },
                    .ext_value => {
                        const name = e.coreSchemaValue(callee, b) orelse return inst;
                        if (std.mem.eql(u8, name, "derived")) return null;
                        // `converted`'s conversion runs when the value is
                        // decoded: walked for its purity.
                        if (std.mem.eql(u8, name, "converted") and args.len == 2) try convs.append(e.scratch, args[1]);
                        if ((std.mem.eql(u8, name, "list") or std.mem.eql(u8, name, "nullable") or std.mem.eql(u8, name, "converted")) and args.len >= 1)
                            return e.staticSchema(sg, m, b, args[0], refs, convs, depth + 1);
                        return inst;
                    },
                    else => return inst,
                }
            },
            else => return inst,
        }
    }

    /// The name of the core `Schema` value `inst` of `b` names, or null.
    fn coreSchemaValue(e: *Emitter, inst: Bir.Inst.Index, b: *const Bir) ?[]const u8 {
        if (b.instTag(inst) != .ext_value) return null;
        const d = b.instData(inst);
        const other: Graph.Index = @fromBackingInt(@intCast(d.lhs));
        if (other.int() >= e.session.resolution.interfaces.len) return null;
        if (e.graph().modulePackage(other) != .core) return null;
        if (!std.mem.eql(u8, e.session.interner.slice(e.graph().moduleName(other)), "Schema")) return null;
        const iface = &e.session.resolution.interfaces[other.int()];
        if (d.rhs >= iface.values.len) return null;
        return e.session.interner.slice(iface.symbols[@backingInt(iface.values[d.rhs].name)]);
    }

    /// Whether evaluating `root` of module `m`, or calling a function it
    /// names, may have an effect or wait, by the checker's answers at the
    /// calls (`checker-v2.md` §26): the walk enters lambdas, and the bodies
    /// of the app's and the platform's declarations `root` names, in their
    /// own modules, each once; a call of `Debug`'s is exempt (§3.1), and
    /// core's functions are answered at their calls.
    fn impureIn(e: *Emitter, m: Graph.Index, root: Bir.Inst.Index) !bool {
        const debug = e.graph().lookup(.core, InternPool.WellKnown.Debug.symbol());
        const Visit = struct { m: Graph.Index, inst: Bir.Inst.Index };
        var stack: std.ArrayList(Visit) = .empty;
        var seen: std.ArrayList(struct { m: Graph.Index, decl: u32 }) = .empty;
        try stack.append(e.scratch, .{ .m = m, .inst = root });
        var children: std.ArrayList(Bir.Inst.Index) = .empty;
        while (stack.pop()) |item| {
            const b = e.bir(item.m);
            const d = b.instData(item.inst);
            switch (b.instTag(item.inst)) {
                .call, .method_call, .type_dispatch => {
                    const site = e.dispatchOf(item.m).effectAt(item.inst);
                    if (site.impure or site.own != .no) {
                        const callee: Bir.Inst.Index = @fromBackingInt(@intCast(d.lhs));
                        const is_debug = b.instTag(item.inst) == .call and b.instTag(callee) == .ext_value and debug != null and b.instData(callee).lhs == debug.?.int();
                        // Core `Schema`'s makers build a schema, with `Js`,
                        // and decode nothing: the functions they are handed
                        // are walked as the call's arguments.
                        const is_maker = b.instTag(item.inst) == .call and e.coreSchemaValue(callee, b) != null;
                        if (!is_debug and !is_maker) return true;
                    }
                },
                .top => if (d.lhs < b.decls.len) {
                    const known = for (seen.items) |s| {
                        if (s.m == item.m and s.decl == d.lhs) break true;
                    } else false;
                    if (!known) {
                        try seen.append(e.scratch, .{ .m = item.m, .decl = d.lhs });
                        if (b.decls[d.lhs].body.unwrap()) |body| try stack.append(e.scratch, .{ .m = item.m, .inst = body });
                    }
                },
                .ext_value => {
                    const other: Graph.Index = @fromBackingInt(@intCast(d.lhs));
                    const package = e.graph().modulePackage(other);
                    if ((package == .app or package == .platform) and other.int() < e.session.resolution.provenance.len) {
                        const prov = &e.session.resolution.provenance[other.int()];
                        if (d.rhs < prov.value_decl.len) {
                            const decl = prov.value_decl[d.rhs].int();
                            const known = for (seen.items) |s| {
                                if (s.m == other and s.decl == decl) break true;
                            } else false;
                            const ob = e.bir(other);
                            if (!known and decl < ob.decls.len) {
                                try seen.append(e.scratch, .{ .m = other, .decl = decl });
                                if (ob.decls[decl].body.unwrap()) |body| try stack.append(e.scratch, .{ .m = other, .inst = body });
                            }
                        }
                    }
                },
                else => {},
            }
            children.clearRetainingCapacity();
            try b.operands(e.scratch, item.inst, &children);
            for (children.items) |c| try stack.append(e.scratch, .{ .m = item.m, .inst = c });
        }
        return false;
    }

    fn findLifts(e: *Emitter) !void {
        if (e.writes_effects == null) return;
        const w = e.writes.?;
        var pieces: std.ArrayList(Lift.Piece) = .empty;
        var cuts: std.ArrayList(Reach.Cut) = .empty;
        var roots: std.ArrayList(Reach.Node) = .empty;
        // Each module's piece per instruction, made the first time one of
        // its lambdas is a start: a per-module index, so finding a lambda's
        // piece again is one read, and the walk is linear in the number of
        // subscriptions (CLAUDE.md rule 5: the pieces stay in the order they
        // are met).
        const piece_at = try e.scratch.alloc([]u32, e.writes_birs.len);
        @memset(piece_at, &.{});
        for (e.writes_calls) |call| {
            const prog = &call.program;
            // A set that reads the model is evaluated where the page runs
            // (`browser-inline.md` §3, amended 2026-11-23): its field is not cut.
            if (prog.subscriptions_inst != Writes.none and !runtimeSet(prog)) {
                const b = e.writes_birs[prog.subscriptions_module];
                try cuts.append(e.scratch, .{ .module = @fromBackingInt(@intCast(prog.subscriptions_module)), .lo = try Lift.low(b, e.scratch, prog.subscriptions_inst), .hi = prog.subscriptions_inst });
            }
            if (prog.subscriptions.class != .set) continue;
            for (prog.subscriptions.decls) |dcl| {
                const info = try w.funInfo(dcl.start);
                // The constructor its handler stands for: the program site
                // calls the handler with no message built, and the arm of
                // `update` on that constructor must survive.
                if (dcl.ctor != Writes.none) {
                    const place = w.ctorPlace(dcl.ctor);
                    try roots.append(e.scratch, .{ .module = @fromBackingInt(@intCast(place.module)), .kind = .ctor, .index = place.index });
                }
                // A top-level start is reached from the program site.
                if (info.kind == .top) try roots.append(e.scratch, .{ .module = @fromBackingInt(@intCast(info.m)), .kind = .decl, .index = info.d });
                if (info.kind != .lambda) continue;
                // One piece per lambda; it is lowered in place only while every
                // program that uses it is in the lambda's own module, and
                // lifted and exported as soon as one is in another.
                const b = e.writes_birs[info.m];
                if (piece_at[info.m].len == 0) {
                    piece_at[info.m] = try e.scratch.alloc(u32, b.insts.len);
                    @memset(piece_at[info.m], Writes.none);
                }
                const slot = &piece_at[info.m][info.inst];
                if (slot.* != Writes.none) {
                    if (info.m != call.module) pieces.items[slot.*].in_place = false;
                    continue;
                }
                slot.* = @intCast(pieces.items.len);
                const n = Lift.ordinal(b, info.d, info.inst);
                var captures: std.ArrayList(u32) = .empty;
                for (info.bound) |local| if (try Lift.readsLocal(b, e.scratch, info.inst, local)) try captures.append(e.scratch, local);
                try roots.append(e.scratch, .{ .module = @fromBackingInt(@intCast(info.m)), .kind = .lift, .index = @intCast(pieces.items.len) });
                try pieces.append(e.scratch, .{
                    .module = info.m,
                    .decl = info.d,
                    .inst = info.inst,
                    .lo = try Lift.low(b, e.scratch, info.inst),
                    .ordinal = n,
                    .name = try Lift.base(e.scratch, e.session.interner.slice(b.symbol(b.decls[info.d].name)), n),
                    .captures = captures.items,
                    .in_place = info.m == call.module,
                });
            }
        }
        try e.findArmPieces(&pieces, &roots);
        e.lifts = pieces.items;
        e.cuts = cuts.items;
        e.lift_roots = roots.items;
    }

    /// `browser-inline.md` §8.4: the arm pieces every program's keys need —
    /// one per branch of a `case` at which a key splits its message inside
    /// a function of a module other than the program's, the function's
    /// first parameter the message and its body that `case`. Each is a
    /// branch of a named constructor, found by the constructor of the key's
    /// step; the program site calls it in place of the function. Lowered by
    /// the module that declares it, after its declaration, and a root of
    /// reachability: the program site calls it.
    fn findArmPieces(e: *Emitter, pieces: *std.ArrayList(Lift.Piece), roots: *std.ArrayList(Reach.Node)) !void {
        const w = e.writes.?;
        // Each constructor a key steps on in a module other than its
        // program's, once: sorted and deduplicated, so a constructor many
        // keys share is looked for once.
        var ctors: std.ArrayList(u32) = .empty;
        for (e.writes_calls) |call| {
            const prog = &call.program;
            if (!prog.recognised) continue;
            for (prog.keys) |k| for (k.steps) |s| {
                if (s.ctor == Writes.none) continue;
                if (w.ctorPlace(s.ctor).module == call.module) continue;
                try ctors.append(e.scratch, s.ctor);
            };
        }
        std.mem.sort(u32, ctors.items, {}, std.sort.asc(u32));
        var unique: usize = 0;
        for (ctors.items) |c| {
            if (unique != 0 and ctors.items[unique - 1] == c) continue;
            ctors.items[unique] = c;
            unique += 1;
        }
        {
            for (ctors.items[0..unique]) |sc| {
                const s = .{ .ctor = sc };
                const place = w.ctorPlace(s.ctor);
                const b = e.writes_birs[place.module];
                for (b.decls, 0..) |d, di| {
                    if (d.kind != .value or d.params < 1) continue;
                    const params = b.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Bir.Inst.Index);
                    if (params.len != d.params) continue;
                    const body = d.body.unwrap() orelse continue;
                    if (b.instTag(params[0]) != .pat_var or b.instTag(body) != .case) continue;
                    const msg_local = b.instData(params[0]).lhs;
                    const cd = b.instData(body);
                    const scrutinee: Bir.Inst.Index = @fromBackingInt(@intCast(cd.lhs));
                    if (b.instTag(scrutinee) != .local or b.instData(scrutinee).lhs != msg_local) continue;
                    const branches = b.extraSlice(b.subRange(@fromBackingInt(@intCast(cd.rhs))), Bir.Inst.Index);
                    for (branches, 0..) |br, bi| {
                        if (b.instTag(br) != .branch) continue;
                        const pattern: Bir.Inst.Index = @fromBackingInt(@intCast(b.instData(br).lhs));
                        if (b.instTag(pattern) != .pat_ctor) continue;
                        const pd = b.instData(pattern);
                        const c = w.ctorOfInst(place.module, @fromBackingInt(@intCast(pd.lhs))) orelse continue;
                        if (c != s.ctor) continue;
                        const branch_inst: u32 = b.instData(br).rhs;
                        // The branch's variables, then the other parameters.
                        var captures: std.ArrayList(u32) = .empty;
                        var fields: std.ArrayList(u32) = .empty;
                        const subs = b.extraSlice(b.subRange(@fromBackingInt(@intCast(pd.rhs))), Bir.Inst.Index);
                        const plain = for (subs, 0..) |sub, fi| switch (b.instTag(sub)) {
                            .pat_var => {
                                try captures.append(e.scratch, b.instData(sub).lhs);
                                try fields.append(e.scratch, @intCast(fi));
                            },
                            .pat_wild, .pat_unit => {},
                            else => break false,
                        } else true;
                        if (!plain) break;
                        const others = for (params[1..]) |pp| {
                            if (b.instTag(pp) != .pat_var) break false;
                            try captures.append(e.scratch, b.instData(pp).lhs);
                        } else true;
                        if (!others) break;
                        // A branch that reads the message whole needs it: the program
                        // site builds it there (D-e), and no piece takes its place.
                        if (try Lift.readsLocal(b, e.scratch, branch_inst, msg_local)) break;
                        var value: u32 = Lower.Direct.Ctor.none;
                        if (place.module < e.session.resolution.provenance.len) {
                            for (e.session.resolution.provenance[place.module].value_decl, 0..) |vd, vi| if (vd.int() == di) {
                                value = @intCast(vi);
                                break;
                            };
                        }
                        if (value == Lower.Direct.Ctor.none) break;
                        try roots.append(e.scratch, .{ .module = @fromBackingInt(@intCast(place.module)), .kind = .lift, .index = @intCast(pieces.items.len) });
                        try pieces.append(e.scratch, .{
                            .module = place.module,
                            .decl = @intCast(di),
                            .inst = branch_inst,
                            .lo = try Lift.low(b, e.scratch, branch_inst),
                            .ordinal = @intCast(bi),
                            .name = try Lift.armBase(e.scratch, e.session.interner.slice(b.symbol(d.name)), @intCast(bi)),
                            .captures = captures.items,
                            .arm = .{ .ctor_module = place.module, .ctor_index = place.index, .value = value, .fields = fields.items },
                        });
                        break;
                    }
                }
            }
        }
    }
    /// A lowering names its own entry-capture helper. If source
    /// reachability cannot reach it, no subscription can retain the entry
    /// and the registration context is unnecessary. This is build-wide:
    /// uncertain or mixed starts keep the context, never lose a guard.
    fn subscriptionEntryNeeded(e: *Emitter) bool {
        const lowering = findLowering(e.options.platform.lowering orelse return true) orelse return true;
        const effects = lowering.effects orelse return true;
        const capture = effects.entry_capture orelse return true;
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            if (e.session.store.package(e.graph().moduleFile(m)) != .platform) continue;
            if (!std.mem.eql(u8, e.session.interner.slice(e.graph().moduleName(m)), capture.module)) continue;
            const decl = e.moduleValue(m, capture.name) orelse return true;
            return e.live.decl(m, decl);
        }
        return false;
    }

    /// The lowering owns the complete writer set. A private declaration is
    /// still a dependency: the application cannot import it, but can reach
    /// it through a public wrapper. Unknown descriptions remain guarded.
    fn updateContextNeeded(e: *Emitter) bool {
        const lowering = findLowering(e.options.platform.lowering orelse return true) orelse return true;
        const effects = lowering.effects orelse return true;
        const writers = effects.update_writers orelse return true;
        for (writers) |writer| {
            for (0..e.graph().count()) |i| {
                const m: Graph.Index = @fromBackingInt(@intCast(i));
                const package = e.session.store.package(e.graph().moduleFile(m));
                if ((writer.package == .core and package != .core) or
                    (writer.package == .platform and package != .platform)) continue;
                if (!std.mem.eql(u8, e.session.interner.slice(e.graph().moduleName(m)), writer.module)) continue;
                const b = e.bir(m);
                const live = for (b.decls, 0..) |decl, index| {
                    if (!decl.kind.isValue()) continue;
                    if (!std.mem.eql(u8, e.session.interner.slice(b.symbol(decl.name)), writer.name)) continue;
                    break e.live.decl(m, @intCast(index));
                } else return true;
                if (live) return true;
                break;
            }
        }
        return false;
    }

    fn buildDirect(e: *Emitter) !void {
        const a = e.scratch;
        const w = e.writes.?;
        defer {
            w.deinit();
            e.writes = null;
        }
        const calls = e.writes_calls;
        const effects = e.writes_effects;
        const subscription_entry = e.subscriptionEntryNeeded();
        const update_context = e.updateContextNeeded();
        const birs = e.writes_birs;
        const programs = try a.alloc(Lower.Direct.Program, calls.len);
        // Per program, its read sets and its keys' writes, for the root plan.
        const plan_groups = try a.alloc([]const []const u32, calls.len);
        const plan_writes = try a.alloc([]const []const Writes.Write, calls.len);
        const plan_joined = try a.alloc([]const bool, calls.len);
        var text: std.Io.Writer.Allocating = .init(a);
        for (calls, programs, plan_groups, plan_writes, plan_joined) |call, *out, *pg_out, *pw_out, *pj_out| {
            const prog = &call.program;
            out.* = .{ .update_context = update_context, .module = call.module, .inst = call.inst, .keys = &.{}, .steps = &.{}, .holes = &.{}, .groups = 0, .key_groups = &.{}, .written = &.{} };
            // The keys: the pass's leaves, or the one `*` key of a program
            // it does not recognise (`write-sets.md` §1.1).
            const star_writes = [_]Writes.Write{.{ .path = Writes.rho_path, .kind = .value }};
            const key_writes = try a.alloc([]const Writes.Write, if (prog.recognised) prog.keys.len else 1);
            const keys = try a.alloc(beni_markup.Program.Key, key_writes.len);
            const steps = try a.alloc([]const Lower.Direct.Step, key_writes.len);
            if (!prog.recognised) {
                key_writes[0] = &star_writes;
                keys[0] = .{ .name = "*", .params = 1, .star = true };
                steps[0] = &.{};
            } else for (prog.keys, keys, steps, key_writes) |k, *key, *key_steps, *kw| {
                kw.* = k.writes;
                text.clearRetainingCapacity();
                @import("../dump/writes.zig").writeKeyName(&text.writer, w, k) catch return error.OutOfMemory;
                const one = k.steps.len == 1 and k.steps[0].ctor != Writes.none;
                key.* = .{
                    .name = try a.dupe(u8, text.written()),
                    .params = if (one) w.ctorArity(k.steps[0].ctor) else 1,
                    .star = w.keyClass(k.writes) == .star,
                };
                const list = try a.alloc(Lower.Direct.Step, k.steps.len);
                for (k.steps, list) |s, *step| {
                    const named = s.ctor != Writes.none;
                    step.* = .{
                        .ctor = e.directCtor(w, if (named) s.ctor else s.type_ctor),
                        .named = named,
                        .access = try e.directAccess(w, s.path),
                    };
                }
                key_steps.* = list;
            }
            out.keys = keys;
            out.steps = steps;
            const settles = try a.alloc(bool, keys.len);
            for (key_writes, settles) |kw, *settles_key| {
                settles_key.* = for (prog.subscription_reads) |r| {
                    if (w.conflicts(r, kw)) break true;
                } else false;
            }
            out.settles = settles;
            const retitles = try a.alloc(bool, keys.len);
            for (key_writes, retitles) |kw, *retitles_key| {
                retitles_key.* = for (prog.title_reads) |r| {
                    if (w.conflicts(r, kw)) break true;
                } else false;
            }
            out.retitles = retitles;
            // Version 1.14: the subscription set and the commands.
            if (effects != null) {
                const where = struct {
                    fn of(em: *Emitter, al: std.mem.Allocator, module: u32, inst: u32) ![]const u8 {
                        if (module == Writes.none or inst == Writes.none) return "";
                        const mi: Graph.Index = @fromBackingInt(@intCast(module));
                        const b = em.bir(mi);
                        if (inst >= b.insts.len) return "";
                        const file = em.graph().moduleFile(mi);
                        const at = em.tokenPosition(file, b.insts.items(.main_token)[inst]);
                        return std.fmt.allocPrint(al, "{s}:{d}:{d}", .{ std.fs.path.basename(em.session.store.path(file)), at.line, at.col });
                    }
                }.of;
                const command = struct {
                    fn of(em: *Emitter, al: std.mem.Allocator, c: Writes.Command) !beni_markup.Program.Command {
                        return switch (c.class) {
                            .none => .none,
                            .runs => .runs,
                            .suspends => .{ .suspends = try where(em, al, c.module, c.inst) },
                            .unknown => .unknown,
                        };
                    }
                }.of;
                const commands = try a.alloc(beni_markup.Program.Command, keys.len);
                for (commands, 0..) |*c, k| c.* = if (prog.recognised) try command(e, a, prog.keys[k].command) else .unknown;
                out.commands = commands;
                out.init_command = try command(e, a, prog.init_command);
                const subs = prog.subscriptions;
                if (runtimeSet(prog)) out.subscriptions = .model else switch (subs.class) {
                    .model => out.subscriptions = .model,
                    .unknown => out.subscriptions = .unknown,
                    .no_key => out.subscriptions = .{ .no_key = try where(e, a, subs.decls[subs.bad].module, subs.decls[subs.bad].inst) },
                    .limit => out.subscriptions = .{ .limit = try where(e, a, subs.decls[subs.bad].module, subs.decls[subs.bad].inst) },
                    .effect => out.subscriptions = .{ .tagger_effect = try where(e, a, subs.decls[subs.bad].module, subs.decls[subs.bad].inst) },
                    .set => {
                        const set = try a.alloc(beni_markup.Program.Subscription, subs.decls.len);
                        const starts = try a.alloc(Lower.Direct.Start, subs.decls.len);
                        for (subs.decls, set, starts) |dcl, *s, *st| {
                            s.* = .{ .handler = dcl.key_index, .fields = @intCast(dcl.fields.len), .first = dcl.first, .where = try where(e, a, dcl.module, dcl.inst), .message = dcl.message, .whole = dcl.whole, .entry = subscription_entry, .waits = dcl.waits };
                            const info = try w.funInfo(dcl.start);
                            st.* = .{
                                .kind = switch (info.kind) {
                                    .lambda => .lambda,
                                    .top => .top,
                                    .other => .other,
                                },
                                .module = info.m,
                                .decl = info.d,
                                .inst = info.inst,
                                .bound = try a.dupe(u32, info.bound),
                                .message = if (dcl.message or dcl.whole) e.directCtor(w, dcl.ctor) else null,
                            };
                            // A lambda of another module: the piece it is
                            // lifted as, and its captures' values here.
                            if (info.kind == .lambda and info.m != call.module) {
                                for (e.lifts, 0..) |pc, pi| if (pc.module == info.m and pc.inst == info.inst) {
                                    st.lift = @intCast(pi);
                                    const spelled = try a.alloc([]const u8, pc.captures.len);
                                    for (pc.captures, spelled) |local, *sp| {
                                        var text_: std.ArrayList(u8) = .empty;
                                        if (!try w.literalSpelling(w.closureLocal(dcl.start, local), &text_)) {
                                            st.captures = null;
                                            const lb = e.writes_birs[pc.module];
                                            const locals = lb.declLocals(lb.decls[pc.decl]);
                                            if (local < locals.len and locals[local].name != .none) st.computed = try a.dupe(u8, e.session.interner.slice(lb.symbol(locals[local].name)));
                                            break;
                                        }
                                        sp.* = try a.dupe(u8, text_.items);
                                    } else st.captures = spelled;
                                    break;
                                };
                            }
                            if (info.kind == .top and info.m < e.session.resolution.provenance.len) {
                                const prov = &e.session.resolution.provenance[info.m];
                                for (prov.value_decl, 0..) |vd, vi| if (vd.int() == info.d) {
                                    st.value = @intCast(vi);
                                    break;
                                };
                            }
                        }
                        out.subscriptions = .{ .set = set };
                        out.starts = starts;
                    },
                }
            }
            out.view_capped = prog.view_capped;
            const sites = try a.alloc(Lower.Direct.Site, prog.sites.len);
            for (prog.sites, sites) |site_, *to| to.* = .{
                .module = site_.module,
                .token = site_.token,
                .unique = site_.class == .unique,
                .fallback = if (site_.class != .value) "" else switch (site_.why) {
                    .list => "List Html uses value reconciliation without a row edit plan",
                    .recursive => "recursive producer beyond the finite summary",
                    .none => "unresolved markup value producer",
                },
            };
            out.sites = sites;

            // The holes, by read set: equal sets are one group — and, since
            // version 1.8, equal bound depths (a row's own read and the
            // whole list's are two groups). Numbered by a hash of the set,
            // so a hole costs one lookup and not a scan of every group.
            var groups: GroupNumbers = .{ .a = a };
            // The call paths whose facts are another's (`Writes.PathAlias`).
            for (prog.path_aliases) |pa| try out.aliases.add(a, try a.dupe(u64, pa.from), try a.dupe(u64, pa.to));
            e.session.profile.addCounter(.writes_shared, prog.path_aliases.len);
            // Producer entry sets participate in row edits as consumer facts,
            // while the public S0 dump continues to count only leaf holes.
            var consumers = prog.*;
            consumers.vholes = try std.mem.concat(a, Writes.Hole, &.{ prog.vholes, prog.vedges });
            const grouped = try std.mem.concat(a, Writes.Hole, &.{ consumers.vholes, prog.vargs });
            const all_holes = try a.alloc(Lower.Direct.Hole, grouped.len);
            const holes = all_holes[0..prog.vholes.len];
            const group_of = try a.alloc(u32, grouped.len);
            const rho = [_]u32{Writes.rho_path};
            const unbound = [_]u8{0};
            for (grouped, all_holes, group_of) |h, *o, *go| {
                const reads: []const u32 = if (prog.view_capped) &rho else h.reads;
                const bounds: []const u8 = if (prog.view_capped) &unbound else h.bound;
                const group = try groups.of(reads, bounds);
                go.* = group;
                const file = e.graph().moduleFile(@fromBackingInt(@intCast(h.module)));
                const at = e.tokenPosition(file, h.token);
                // Version 1.19: a branch hole's selector, a group of its own.
                const selector: u32 = if (prog.view_capped) group else if (h.selector) |sel| try groups.of(sel, h.selector_bound) else std.math.maxInt(u32);
                o.* = .{
                    .module = h.module,
                    .token = h.token,
                    .group = group,
                    .selector_group = selector,
                    .bake = if (h.bake) try a.dupe(u8, h.bake_text) else null,
                    .where = try std.fmt.allocPrint(a, "{s}:{d}:{d}", .{ std.fs.path.basename(e.session.store.path(file)), at.line, at.col }),
                    .path = try a.dupe(u64, h.path),
                };
            }
            out.edges = try Lower.Direct.byPlace(a, all_holes[prog.vholes.len..][0..prog.vedges.len]);
            out.arguments = try Lower.Direct.byPlace(a, all_holes[prog.vholes.len + prog.vedges.len ..]);
            // Version 1.10: each `let`'s read set, a group as a hole's is.
            const lets = try a.alloc(Lower.Direct.Let, prog.vlets.len);
            for (prog.vlets, lets) |h, *o| {
                const reads: []const u32 = if (prog.view_capped) &rho else h.reads;
                const bounds: []const u8 = if (prog.view_capped) &unbound else h.bound;
                o.* = .{ .module = h.module, .inst = h.token, .path = try a.dupe(u64, h.path), .group = try groups.of(reads, bounds) };
            }
            out.lets = lets;
            const entry_reads: []const u32 = if (prog.view_capped) &rho else prog.view_reads;
            const entry_bounds = try a.alloc(u8, entry_reads.len);
            @memset(entry_bounds, 0);
            out.root_group = try groups.of(entry_reads, entry_bounds);
            const conflicts = try sparseConflicts(a, w, groups.reads.items, key_writes);
            // Version 1.15: each key as the program spells it — a key of no
            // steps is the message type's one constructor — and which `*`
            // each `*` key is (`browser-inline.md` §5, the owner,
            // 2026-10-17). A model whose type is not a record of several
            // fields is one value, written whole and exactly. Of a record,
            // or a model of a type the pass could not read: a key whose write
            // of the whole model the pass marked an approximation
            // (`Writes.Write.lost`), or cut by a cap, lost precision, and its
            // first approximation in source order is named; any other is an
            // exact inferred whole write.
            var lost_sites: std.ArrayList(Lower.Direct.LostSite) = .empty;
            for (keys, 0..) |*key, ki| {
                key.spelled = if (prog.recognised and prog.keys[ki].steps.len == 0 and prog.msg_only.len != 0) try a.dupe(u8, prog.msg_only) else key.name;
                if (prog.recognised and prog.keys[ki].steps.len != 0) {
                    const last = prog.keys[ki].steps[prog.keys[ki].steps.len - 1];
                    key.fields = if (last.ctor != Writes.none) w.ctorArity(last.ctor) else 1;
                    // Version 1.35: a path through a constructor of other than
                    // one field, a record or a tuple — the leaf's fields would
                    // lose the rest of the message — hands the handler the
                    // message itself (`browser-inline.md` §8.4, amended
                    // 2026-11-23).
                    if (keyTakesMessage(w, last.path)) {
                        key.message = true;
                        key.fields = 1;
                    }
                }
                if (prog.recognised) {
                    const c = prog.keys[ki].caps;
                    key.cap = if (c.k) .depth else if (c.a) .alternatives else if (c.d) .instantiation else if (c.i) .rounds else if (c.s) .size else if (c.w) .work else if (c.l) .leaves else .none;
                }
                if (!key.star) continue;
                if (prog.recognised and prog.model_fields != Writes.none and prog.model_fields <= 1) {
                    key.star_kind = .single_value;
                    continue;
                }
                const lost_write: ?Writes.Write = if (!prog.recognised) null else for (prog.keys[ki].writes) |wr| {
                    if (wr.path == Writes.rho_path and wr.kind == .value and wr.lost != Writes.none) break wr;
                } else null;
                const capped = !prog.recognised or prog.keys[ki].caps.any();
                key.star_kind = if (lost_write != null or capped or prog.model_fields == Writes.none) .precision else .whole_record;
                const lw = lost_write orelse continue;
                const origin = w.termOrigin(lw.lost) orelse continue;
                const mi: Graph.Index = @fromBackingInt(@intCast(origin.module));
                const b = e.bir(mi);
                if (origin.inst >= b.insts.len) continue;
                const file = e.graph().moduleFile(mi);
                const first, const last = try e.exprTokens(b, file, origin.inst);
                const at = e.tokenPosition(file, first);
                const spans = e.session.artifacts.spans(file);
                const src = e.session.store.bytes(file);
                var src_text: []const u8 = "";
                if (last + 1 < spans.len()) {
                    const t = std.mem.trim(u8, src[spans.starts[first]..spans.starts[last + 1]], " \t\r\n");
                    // Its first line, and `…` for the rest of a longer one.
                    const line_end = std.mem.indexOfScalar(u8, t, '\n') orelse t.len;
                    const head = std.mem.trimEnd(u8, t[0..line_end], " \t\r");
                    if (head.len <= 60) src_text = if (line_end == t.len) try a.dupe(u8, head) else try std.fmt.allocPrint(a, "{s} …", .{head});
                }
                key.lost = .{
                    .kind = kind: {
                        if (w.termTag(lw.lost) == .rec) break :kind .record;
                        // A call of a local: a parameter of its declaration, or a
                        // value it bound.
                        const oi: Bir.Inst.Index = @fromBackingInt(origin.inst);
                        if (b.instTag(oi) != .call) break :kind .call;
                        const callee: Bir.Inst.Index = @fromBackingInt(b.instData(oi).lhs);
                        // Version 1.49: a call of a `foreign` value, which no
                        // pass can see into (`browser-inline.md` §8.7,
                        // amended 2026-12-11).
                        if (e.valueDeclOf(b, origin.module, callee)) |md| {
                            const cb = e.bir(@fromBackingInt(@intCast(md[0])));
                            if (md[1] < cb.decls.len and cb.decls[md[1]].kind == .foreign_value) break :kind .foreign;
                        }
                        if (b.instTag(callee) != .local) break :kind .call;
                        const decl = for (b.decls) |dd| {
                            if (origin.inst >= dd.inst_start.int() and origin.inst < dd.inst_end.int()) break dd;
                        } else break :kind .call;
                        const locals = b.declLocals(decl);
                        const li = b.instData(callee).lhs;
                        if (li >= locals.len) break :kind .call;
                        break :kind if (locals[li].kind == .param) .parameter else .local;
                    },
                    .where = try std.fmt.allocPrint(a, "{s}:{d}:{d}", .{ std.fs.path.basename(e.session.store.path(file)), at.line, at.col }),
                    .text = src_text,
                    .more = w.lostMore(lw),
                    .site = @intCast(lost_sites.items.len),
                };
                try lost_sites.append(a, .{ .module = origin.module, .inst = origin.inst });
            }
            out.lost_sites = lost_sites.items;
            // Version 1.8: the lists, and K3's per-row texts.
            var lists: DirectLists = .{ .e = e, .w = w, .prog = &consumers, .key_writes = key_writes, .group_of = group_of[0..consumers.vholes.len], .holes = all_holes[0..consumers.vholes.len], .written = conflicts.written };
            try lists.build();
            std.mem.sort(Lower.Direct.Hole, holes, {}, struct {
                fn less(_: void, x: Lower.Direct.Hole, y: Lower.Direct.Hole) bool {
                    return Lower.Direct.placeLess(x.module, x.token, x.path, y.module, y.token, y.path);
                }
            }.less);
            out.holes = holes;
            const arms = try a.alloc(Lower.Direct.ViewArm, prog.varms.len);
            for (arms, prog.varms) |*arm, visit| arm.* = .{ .module = visit.module, .body = visit.body, .path = try a.dupe(u64, visit.path), .live = visit.live };
            std.mem.sort(Lower.Direct.ViewArm, arms, {}, struct {
                fn less(_: void, x: Lower.Direct.ViewArm, y: Lower.Direct.ViewArm) bool {
                    return Lower.Direct.placeLess(x.module, x.body, x.path, y.module, y.body, y.path);
                }
            }.less);
            out.arms = arms;
            out.groups = @intCast(groups.reads.items.len);
            pg_out.* = groups.reads.items;
            pw_out.* = key_writes;
            pj_out.* = try e.joinedGroups(prog, out, all_holes[0..consumers.vholes.len], birs);
            out.key_groups = conflicts.key_groups;
            out.written = conflicts.written;
            out.lists = lists.out.items;
            out.indices = lists.indices.items;
        }
        var roots: std.ArrayList(Lower.Direct.Site) = .empty;
        for (birs, 0..) |bir_, mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            if (e.graph().modulePackage(m) != .app) continue;
            for (bir_.decls, 0..) |decl, di| {
                if (!e.live.decl(m, di)) continue;
                for (decl.inst_start.int()..decl.inst_end.int()) |inst| {
                    if (bir_.instTag(@fromBackingInt(@intCast(inst))) != .markup) continue;
                    try roots.append(a, .{ .module = @intCast(mi), .token = bir_.insts.items(.main_token)[inst] });
                }
            }
        }
        e.direct = .{ .programs = programs, .source_roots = roots.items, .lifts = e.lifts, .arm_order = try armOrder(a, e.lifts) };
        // Only a lowering that writes pieces has them (`Lowering.piece`).
        const pieces = if (e.options.platform.lowering) |name| (if (findLowering(name)) |lw| lw.piece != null else false) else false;
        if (pieces) e.direct.?.view_pieces = try e.findViewPieces(w, calls, programs, birs);
        if (pieces) try e.buildPlans(w, calls, programs, @constCast(e.direct.?.view_pieces), plan_groups, plan_joined, plan_writes, birs);
        if (!e.options.release) try e.debugReach();
    }

    /// Per group of the program, whether a binding may read it
    /// (`browser-inline.md` §8.4, *Buckets*): the group of a hole, of what
    /// a hole calls, of a selector, of a `let` or of the `view`, and of an
    /// argument of a view helper's call that is not proven pure and total,
    /// which the lowering evaluates in the call's bindings
    /// (`HoleFacts.entry_groups`). `consumers` are the program's holes and
    /// producers, as the lowering is handed them.
    fn joinedGroups(e: *Emitter, prog: *const Writes.Program, out: *const Lower.Direct.Program, consumers: []const Lower.Direct.Hole, birs: []const *const Bir) ![]const bool {
        const a = e.scratch;
        const joined = try a.alloc(bool, out.groups);
        @memset(joined, false);
        joined[out.root_group] = true;
        for (consumers) |h| {
            joined[h.group] = true;
            if (h.selector_group < joined.len) joined[h.selector_group] = true;
        }
        for (out.lets) |let| joined[let.group] = true;
        // Per hole that calls, by its place on a call path, which of its
        // arguments are not proven pure and total.
        var impure: std.AutoHashMapUnmanaged(u64, []const u32) = .empty;
        for (prog.hole_calls) |hc| {
            const m: Graph.Index = @fromBackingInt(@intCast(hc.module));
            const facts: PureTotal = .{
                .graph = e.graph(),
                .interfaces = e.session.resolution.interfaces,
                .bir = birs[hc.module],
                .module = m,
                .dispatch = e.dispatchOf(m),
                .interner = &e.session.interner,
            };
            const b = facts.bir;
            const d = b.instData(@fromBackingInt(hc.inst));
            var list: std.ArrayList(u32) = .empty;
            for (b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index), 0..) |arg, i| {
                if (!facts.safe(a, arg, true)) try list.append(a, @intCast(i));
            }
            try impure.put(a, (@as(u64, hc.module) << 32) | hc.token, list.items);
        }
        const mark = struct {
            /// The arguments of the call the last hole of `path` makes, whose
            /// facts are those the pass recorded for `facts_path`.
            fn of(o: *const Lower.Direct.Program, by_hole: *const std.AutoHashMapUnmanaged(u64, []const u32), path: []const u64, facts_path: []const u64, into: []bool) void {
                const hole = path[path.len - 1];
                const list = by_hole.get(hole) orelse {
                    // A call the walk did not name: every argument is kept.
                    var i: u32 = 0;
                    while (Lower.Direct.placeAt(o.arguments, @intCast(hole >> 32), i, facts_path)) |arg| : (i += 1) into[arg.group] = true;
                    return;
                };
                for (list) |i| {
                    const arg = Lower.Direct.placeAt(o.arguments, @intCast(hole >> 32), i, facts_path) orelse continue;
                    into[arg.group] = true;
                }
            }
        }.of;
        // Each call the pass recorded arguments for, once: `Writes.plainCall`
        // records a call's arguments in order, so none is there without the
        // first.
        for (out.arguments) |arg| if (arg.token == 0 and arg.path.len != 0) mark(out, &impure, arg.path, arg.path, joined);
        // A call that shares another's facts has arguments of its own: alike
        // in what they read, and not in whether they are pure and total.
        for (prog.path_aliases) |pa| {
            if (pa.from.len == 0) continue;
            if (impure.get(pa.from[pa.from.len - 1])) |list| if (list.len == 0) continue;
            mark(out, &impure, pa.from, try out.aliases.canonical(a, pa.from), joined);
        }
        return joined;
    }

    /// The root plan of every program (`browser-inline.md` §8.4, amended
    /// 2026-10-22), serial, before any module is lowered: its roots — the
    /// program's own `view` and each root another module writes as pieces,
    /// in placement order — which keep their objects, how each reaches the
    /// arguments of its function, the buckets of each root's row, keyed by
    /// the read paths the root owns, and which buckets each read set and
    /// each key selects. Every number is input-derived (CLAUDE.md rule 5).
    fn buildPlans(e: *Emitter, w: *Writes, calls: []const Writes.Call, programs: []Lower.Direct.Program, vps: []Lower.Direct.ViewPiece, group_reads: []const []const []const u32, group_joined: []const []const bool, key_writes: []const []const []const Writes.Write, birs: []const *const Bir) !void {
        const a = e.scratch;
        const rho = Writes.rho_path;
        const none = Writes.none;
        const effects_on = e.writes_effects != null;
        for (calls, programs, 0..) |call, *out, pi_| {
            const pi: u32 = @intCast(pi_);
            const prog = &call.program;
            // The pieces of this program, by placement: the call path into
            // the root, then the root's token.
            var pieces: std.ArrayList(u32) = .empty;
            for (vps, 0..) |vp, i| if (vp.program == pi and vp.refusal == null) try pieces.append(a, @intCast(i));
            std.mem.sort(u32, pieces.items, vps, struct {
                fn less(v: []Lower.Direct.ViewPiece, x: u32, y: u32) bool {
                    const o = std.mem.order(u64, v[x].path, v[y].path);
                    if (o != .eq) return o == .lt;
                    if (v[x].module != v[y].module) return v[x].module < v[y].module;
                    return v[x].token < v[y].token;
                }
            }.less);
            // The paths some run of some key may give another object.
            var replaced: std.ArrayList(u32) = .empty;
            if (!prog.recognised) {
                try replaced.append(a, rho);
            } else for (prog.keys) |k| try replaced.appendSlice(a, if (w.spreads()) k.replaced_strict else k.replaced);
            // A program whose commands run keeps no route: a command's
            // closure made in an earlier dispatch may hold a field's old
            // object, which a copy into it would change. Each route's site is
            // then lowered as written, which gives its fields — and the model,
            // for a record of every field — new values.
            const routed = prog.recognised and !commandsRun(prog);
            if (!routed) for (prog.routes.sites) |site| {
                if (site.kind == .record) try replaced.append(a, rho);
                for (site.rows) |row| try replaced.append(a, try w.fieldPath(rho, prog.routes.rows[row].field));
            };
            const stable = struct {
                fn of(ww: *const Writes, rs: []const u32, p: u32) bool {
                    for (rs) |q| if (ww.mayPrefix(q, p)) return false;
                    return true;
                }
            }.of;
            // Each piece's arguments, and its slice: its first argument's
            // exact path.
            const slices = try a.alloc(u32, pieces.items.len);
            var model_cell = false;
            for (pieces.items, slices) |vi, *slice| {
                const vp = &vps[vi];
                slice.* = none;
                const b = birs[vp.module];
                const d = b.decls[vp.decl];
                const params = b.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Bir.Inst.Index);
                // A root with no hole has no call path from its holes
                // (`findViewPieces`): the view walk's one call of its
                // function gives it.
                if (vp.path.len == 0 and params.len != 0) {
                    var found: ?[]const u64 = null;
                    var seen: u32 = 0;
                    for (prog.view_params) |x| if (x.module == vp.module and x.param == params[0].int()) {
                        found = x.path;
                        seen += try out.aliases.count(a, x.path, 2);
                    };
                    if (seen == 1) vp.path = try a.dupe(u64, found.?);
                }
                const args = try a.alloc(Lower.Direct.RootArg, params.len);
                for (params, args, 0..) |param, *arg, k| {
                    const fact = viewParam(prog.view_params, vp.module, param.int(), vp.path);
                    arg.* = .{ .kind = .constant };
                    if (fact) |f| if (f.exact != none) {
                        if (k == 0) slice.* = f.exact;
                        if (try fieldSteps(a, w, rho, f.exact)) |all| {
                            if (stable(w, replaced.items, f.exact)) {
                                arg.* = .{ .kind = .held, .holder = all };
                                continue;
                            }
                            // The deepest prefix every key keeps.
                            var h = w.pathParent(f.exact);
                            var depth: usize = all.len;
                            while (h != none) : (h = w.pathParent(h)) {
                                depth -= 1;
                                if (stable(w, replaced.items, h)) break;
                            }
                            if (h == none) {
                                model_cell = true;
                                arg.* = .{ .kind = .cell, .steps = all };
                            } else arg.* = .{ .kind = .through, .holder = all[0..depth], .steps = all[depth..] };
                            continue;
                        }
                    };
                    if (fact != null and fact.?.constant) continue;
                    // Neither one exact path nor a constant: a limit of the
                    // compiler, reported at the program's hole.
                    vp.refusal =
                        \\A limit of the compiler: this program hands another module's markup an argument that is
                        \\neither a path of the model nor a constant, and `browser-inline` writes that markup's
                        \\bindings to read each argument where the model holds it
                        \\(`docs/design/browser-inline.md` §8.4; §5, class 4). Hand the function a field of the
                        \\model, and compute the value in it.
                    ;
                }
                vp.args = args;
            }
            // The groups a binding may read, alone: a group that is only a
            // pure, total argument's has no bucket.
            const joined = group_joined[pi];
            // Who owns each read: the root whose slice is the longest prefix
            // of it, the first placed among equals; the program's own `view`
            // owns the rest.
            const reads = group_reads[pi];
            // Columns of the pass's paths: whether a read was placed, and its
            // bucket.
            const placed = try a.alloc(bool, w.pathCount());
            @memset(placed, false);
            const local: u32 = std.math.maxInt(u32);
            const owned = try a.alloc(std.ArrayList(u32), pieces.items.len + 1);
            @memset(owned, .empty);
            for (reads, joined) |set, has_bucket| if (has_bucket) for (set) |r| {
                if (placed[r]) continue;
                placed[r] = true;
                var best: u32 = local;
                var best_len: u32 = 0;
                if (w.rootOf(r) == rho) for (slices, 0..) |s, j| {
                    if (s == none or !exactPrefix(w, s, r)) continue;
                    const len = w.pathLen(s) + 1;
                    if (len > best_len) {
                        best = @intCast(j);
                        best_len = len;
                    }
                };
                try owned[if (best == local) 0 else best + 1].append(a, r);
            };
            // Rows, in placement order: the program's own `view`, then the
            // pieces; a root with no bucket has none.
            var rows: std.ArrayList(u32) = .empty;
            const row_of = try a.alloc(u32, owned.len);
            const bucket_of = try a.alloc(Lower.Direct.BucketRef, w.pathCount());
            var flat: std.ArrayList([]const u32) = .empty;
            var flat_refs: std.ArrayList(Lower.Direct.BucketRef) = .empty;
            for (owned, row_of) |*list, *row| {
                row.* = none;
                if (list.items.len == 0) continue;
                std.mem.sort(u32, list.items, w, struct {
                    fn less(ww: *Writes, x: u32, y: u32) bool {
                        if (ww.pathLess(x, y)) return true;
                        if (ww.pathLess(y, x)) return false;
                        return x < y;
                    }
                }.less);
                row.* = @intCast(rows.items.len);
                try rows.append(a, @intCast(list.items.len));
                for (list.items, 0..) |r, bi| {
                    const ref: Lower.Direct.BucketRef = .{ .row = row.*, .bucket = @intCast(bi) };
                    bucket_of[r] = ref;
                    try flat.append(a, try a.dupe(u32, &.{r}));
                    try flat_refs.append(a, ref);
                }
            }
            for (pieces.items, row_of[1..]) |vi, row| vps[vi].row = row;
            // The keys a root handles itself (§8.4, amended 2026-10-22, the
            // owner's decision 2): a key of two steps, its first the
            // constructor the root's one `Html.map` applies, whose arm in the
            // program's `update` is a pure forward — the model's field the
            // root holds updated with the root's module's function of the
            // inner message and that field, and `Cmd.none` — whose second
            // step's arm piece writes the field in place, and whose handler
            // nothing but the root's events names: no subscription and no
            // dispatcher of commands.
            const dispatcher = if (!prog.recognised) true else if (prog.kind == .sandbox) false else blk: {
                if (prog.init_command.class == .runs) break :blk true;
                for (prog.keys) |k| if (k.command.class == .runs) break :blk true;
                break :blk false;
            };
            if (prog.recognised and !dispatcher) for (pieces.items) |vi| {
                const vp = &vps[vi];
                if (vp.args.len == 0 or vp.args[0].kind != .held) continue;
                const slice = slices[std.mem.indexOfScalar(u32, pieces.items, vi).?];
                if (w.pathLen(slice) != 1 or w.pathKind(slice) != .field) continue;
                var map_ctor: u32 = none;
                var maps: u32 = 0;
                for (prog.map_ctors) |mc| if (std.mem.eql(u64, mc.path, vp.path)) {
                    map_ctor = mc.ctor;
                    maps += 1;
                };
                if (maps != 1) continue;
                var moved: std.ArrayList(Lower.Direct.Moved) = .empty;
                for (prog.keys, 0..) |k, ki| {
                    if (k.steps.len != 2 or k.steps[0].ctor != map_ctor or k.steps[1].ctor == none) continue;
                    if (k.caps.any() or w.keyClass(k.writes) == .star) continue;
                    if (prog.kind != .sandbox and (!effects_on or k.command.class != .none)) continue;
                    if (subscribed(prog, @intCast(ki))) continue;
                    const fwd = e.forwardOf(w, prog, birs, map_ctor) orelse continue;
                    if (fwd.field != w.pathA(slice)) continue;
                    const leaf = w.ctorPlace(k.steps[1].ctor);
                    if (leaf.module != vp.module or fwd.module != vp.module) continue;
                    const lift = for (e.lifts, 0..) |pc, li| {
                        const arm = pc.arm orelse continue;
                        if (pc.module == fwd.module and arm.value == fwd.value and arm.ctor_module == leaf.module and arm.ctor_index == leaf.index) break li;
                    } else continue;
                    // The arm piece takes the branch's variables and the
                    // function's one other parameter, the field.
                    if (e.lifts[lift].captures.len != e.lifts[lift].arm.?.fields.len + 1) continue;
                    try moved.append(a, .{ .key = @intCast(ki), .ctor = .{ .module = leaf.module, .index = leaf.index, .iface = Lower.Direct.Ctor.none }, .lift = @intCast(lift) });
                }
                vp.moved = moved.items;
            };
            const group_buckets = try a.alloc(?[]const Lower.Direct.BucketRef, reads.len);
            for (reads, joined, group_buckets) |set, has_bucket, *gb| {
                if (!has_bucket) {
                    gb.* = null;
                    continue;
                }
                var refs: std.ArrayList(Lower.Direct.BucketRef) = .empty;
                for (set) |r| {
                    const ref = bucket_of[r];
                    for (refs.items) |x| {
                        if (x.row == ref.row and x.bucket == ref.bucket) break;
                    } else try refs.append(a, ref);
                }
                std.mem.sort(Lower.Direct.BucketRef, refs.items, {}, refLess);
                gb.* = refs.items;
            }
            const conflicts = try sparseConflicts(a, w, flat.items, key_writes[pi]);
            const key_buckets = try a.alloc([]const Lower.Direct.BucketRef, conflicts.key_groups.len);
            for (conflicts.key_groups, key_buckets) |gs, *kb| {
                const refs = try a.alloc(Lower.Direct.BucketRef, gs.len);
                for (gs, refs) |g, *ref| ref.* = flat_refs.items[g];
                kb.* = refs;
            }
            // The routes, in the lowering's terms.
            const routes: Writes.Routes = if (routed) prog.routes else .{};
            const rrows = try a.alloc(Lower.Direct.RouteRow, routes.rows.len);
            for (rrows, routes.rows) |*o, r| o.* = .{ .field = @fromBackingInt(r.field), .fn_module = r.fn_module, .fn_decl = r.fn_decl, .plan = try planOf(a, r.plan), .module = r.module, .call = r.call, .shape = if (r.shape == Writes.none) null else r.shape, .consts = try constsOf(a, r) };
            const rsites = try a.alloc(Lower.Direct.RouteSite, routes.sites.len);
            for (rsites, routes.sites) |*o, st| o.* = .{
                .module = st.module,
                .inst = st.inst,
                .kind = switch (st.kind) {
                    .update => .update,
                    .record => .record,
                    .keyed => .keyed,
                },
                .rows = try a.dupe(u32, st.rows),
                .raws = try a.dupe(u32, st.raws),
                .keys = keys: {
                    const ks = try a.alloc([]const u8, st.keys.len);
                    for (ks, st.keys) |*k, x| k.* = try a.dupe(u8, x);
                    break :keys ks;
                },
                .model = st.model,
            };
            out.routes = .{ .rows = rrows, .sites = rsites };
            out.plan = .{
                .rows = rows.items,
                .local_row = row_of[0],
                .group_buckets = group_buckets,
                .key_buckets = key_buckets,
                .model_cell = model_cell,
                .model_kept = prog.recognised and stable(w, replaced.items, rho),
            };
        }
    }

    /// Whether the program runs a command: `init`'s, or a key's, of a
    /// `Tea.element`.
    fn commandsRun(prog: *const Writes.Program) bool {
        if (prog.kind == .sandbox) return false;
        if (prog.init_command.class != .none) return true;
        for (prog.keys) |k| if (k.command.class != .none) return true;
        return false;
    }

    /// Whether the program's subscription set is made where the page runs
    /// and diffed (`browser-inline.md` §3, amended 2026-11-23): a set that
    /// reads the model, and, amended 2026-12-10, a fixed set whose values
    /// the pass cannot hand a key chosen when the program is built — a
    /// tagger whose key splits on its payload, or a set the pass cannot
    /// read as `Sub.on` declarations of constant keys, and, amended
    /// 2026-12-30 (#644), a tagger not proven total. Every message of
    /// such a set goes through the dispatcher, and the set is made again
    /// only by a key whose writes conflict with what it reads. Not for an
    /// application, whose set the pass alone gives its navigation
    /// subscriptions (§10.3).
    fn runtimeSet(prog: *const Writes.Program) bool {
        return switch (prog.subscriptions.class) {
            .model => true,
            .limit, .unknown, .effect => prog.subscriptions_inst != Writes.none and prog.kind != .application,
            else => false,
        };
    }

    /// Whether key `k` is the handler of one of the program's
    /// subscriptions.
    fn subscribed(prog: *const Writes.Program, k: u32) bool {
        if (prog.subscriptions.class != .set) return false;
        // A value that reaches its key as a message (`browser-inline.md`
        // §10.3) names no key here: it goes through the dispatcher, whose
        // handler of each key is the program's own, so a root may still
        // handle that key for its events (`browser/inline/MessageIntoMovedKey`).
        for (prog.subscriptions.decls) |dcl| if (dcl.key_index == k) return true;
        return false;
    }

    const Forward = struct { field: u32, module: u32, value: u32 };

    /// The forward of `update`'s arm for messages of constructor `ctor`
    /// (§8.4, amended 2026-10-22): `{ model | f = W.fn sub model.f }`, the
    /// branch of `case msg of` for `ctor`, reached from `update`'s body
    /// through calls of the program module's functions handed the message
    /// and the model, and for `Tea.element` the first part of a pair whose
    /// second is `Cmd.none`; null for an arm of any other shape. Nothing
    /// else runs on the way, so the forward has no write, condition,
    /// command or effect of its own.
    fn forwardOf(e: *Emitter, w: *Writes, prog: *const Writes.Program, birs: []const *const Bir, ctor: u32) ?Forward {
        if (prog.update_module == Writes.none or prog.update_decl == Writes.none) return null;
        const b = birs[prog.update_module];
        const d = b.decls[prog.update_decl];
        const params = b.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Bir.Inst.Index);
        if (params.len != 2 or b.instTag(params[0]) != .pat_var or b.instTag(params[1]) != .pat_var) return null;
        const body = d.body.unwrap() orelse return null;
        return e.forwardIn(w, b, prog.update_module, b.instData(params[0]).lhs, b.instData(params[1]).lhs, body, ctor, 0, prog.kind == .element);
    }

    fn forwardIn(e: *Emitter, w: *Writes, b: *const Bir, m: u32, msg: u32, model: u32, body: Bir.Inst.Index, ctor: u32, depth: u32, pair: bool) ?Forward {
        if (depth > 8) return null;
        const data = b.instData(body);
        switch (b.instTag(body)) {
            .tuple => {
                // `Tea.element`'s pair: its model, when its command is
                // `Cmd.none`.
                if (!pair) return null;
                const items = b.extraSlice(Bir.inlineRange(data), Bir.Inst.Index);
                if (items.len != 2) return null;
                const fx = e.writes_effects orelse return null;
                const t = e.valueDeclOf(b, m, items[1]) orelse return null;
                if (t[0] != fx.cmd_none.m or t[1] != fx.cmd_none.d) return null;
                return e.forwardIn(w, b, m, msg, model, items[0], ctor, depth + 1, false);
            },
            .call => {
                // A function of the program's module handed the message and
                // the model, each once, as its two parameters.
                const callee: Bir.Inst.Index = @fromBackingInt(data.lhs);
                if (b.instTag(callee) != .top) return null;
                const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Bir.Inst.Index);
                const fd = b.decls[b.instData(callee).lhs];
                const params = b.extraSlice(.{ .start = fd.params_start, .end = fd.params_end }, Bir.Inst.Index);
                if (args.len != 2 or params.len != 2) return null;
                var next_msg: u32 = Writes.none;
                var next_model: u32 = Writes.none;
                for (args, params) |arg, param| {
                    if (b.instTag(arg) != .local or b.instTag(param) != .pat_var) return null;
                    if (b.instData(arg).lhs == msg) next_msg = b.instData(param).lhs else if (b.instData(arg).lhs == model) next_model = b.instData(param).lhs else return null;
                }
                if (next_msg == Writes.none or next_model == Writes.none) return null;
                return e.forwardIn(w, b, m, next_msg, next_model, fd.body.unwrap() orelse return null, ctor, depth + 1, pair);
            },
            .case => {
                const scrutinee: Bir.Inst.Index = @fromBackingInt(data.lhs);
                if (b.instTag(scrutinee) != .local or b.instData(scrutinee).lhs != msg) return null;
                for (b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Bir.Inst.Index)) |br| {
                    if (b.instTag(br) != .branch) return null;
                    const pattern: Bir.Inst.Index = @fromBackingInt(b.instData(br).lhs);
                    if (b.instTag(pattern) != .pat_ctor) continue;
                    const pd = b.instData(pattern);
                    if (w.ctorOfInst(m, @fromBackingInt(pd.lhs)) != ctor) continue;
                    const subs = b.extraSlice(b.subRange(@fromBackingInt(pd.rhs)), Bir.Inst.Index);
                    if (subs.len != 1 or b.instTag(subs[0]) != .pat_var) return null;
                    var arm: Bir.Inst.Index = @fromBackingInt(b.instData(br).rhs);
                    if (pair) {
                        // The branch is the pair: its model the forward.
                        if (b.instTag(arm) != .tuple) return null;
                        const items = b.extraSlice(Bir.inlineRange(b.instData(arm)), Bir.Inst.Index);
                        if (items.len != 2) return null;
                        const fx = e.writes_effects orelse return null;
                        const t = e.valueDeclOf(b, m, items[1]) orelse return null;
                        if (t[0] != fx.cmd_none.m or t[1] != fx.cmd_none.d) return null;
                        arm = items[0];
                    }
                    return e.forwardUpdate(b, m, b.instData(subs[0]).lhs, model, arm);
                }
                return null;
            },
            else => return null,
        }
    }

    /// `{ model | f = W.fn sub model.f }`, exactly.
    fn forwardUpdate(e: *Emitter, b: *const Bir, m: u32, sub: u32, model: u32, body: Bir.Inst.Index) ?Forward {
        _ = m;
        _ = e;
        if (b.instTag(body) != .record_update) return null;
        const data = b.instData(body);
        const base: Bir.Inst.Index = @fromBackingInt(data.lhs);
        if (b.instTag(base) != .local or b.instData(base).lhs != model) return null;
        const fields = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Bir.Field);
        if (fields.len != 1) return null;
        const field = b.symbol(fields[0].name);
        const value = fields[0].value;
        if (b.instTag(value) != .call) return null;
        const vd = b.instData(value);
        const callee: Bir.Inst.Index = @fromBackingInt(vd.lhs);
        if (b.instTag(callee) != .ext_value) return null;
        const args = b.extraSlice(b.subRange(@fromBackingInt(vd.rhs)), Bir.Inst.Index);
        if (args.len != 2) return null;
        if (b.instTag(args[0]) != .local or b.instData(args[0]).lhs != sub) return null;
        if (b.instTag(args[1]) != .field_access) return null;
        const fa = b.instData(args[1]);
        const read: Bir.Inst.Index = @fromBackingInt(fa.lhs);
        if (b.instTag(read) != .local or b.instData(read).lhs != model) return null;
        if (b.symbol(@fromBackingInt(fa.rhs)) != field) return null;
        return .{ .field = @backingInt(field), .module = b.instData(callee).lhs, .value = b.instData(callee).rhs };
    }

    /// The `(module, declaration)` a value reference names.
    fn valueDeclOf(e: *Emitter, b: *const Bir, m: u32, inst: Bir.Inst.Index) ?[2]u32 {
        const data = b.instData(inst);
        return switch (b.instTag(inst)) {
            .top => .{ m, data.lhs },
            .ext_value => blk: {
                if (data.lhs >= e.session.resolution.provenance.len) break :blk null;
                const decl = e.session.resolution.provenance[data.lhs].valueDecl(data.rhs) orelse break :blk null;
                break :blk .{ data.lhs, decl.int() };
            },
            else => null,
        };
    }

    /// A row's constants, when it holds its run's shape (`caseRowFits`).
    fn constsOf(a: std.mem.Allocator, r: Writes.RouteRow) ![]const Lower.Direct.RowConst {
        if (r.shape == Writes.none) return &.{};
        const out = try a.alloc(Lower.Direct.RowConst, r.consts.len);
        for (out, r.consts) |*o, c| o.* = .{ .field = @fromBackingInt(c.field), .value = c.value };
        return out;
    }

    fn planOf(a: std.mem.Allocator, plan: []const Writes.PlanItem) ![]const Lower.Direct.PlanItem {
        const out = try a.alloc(Lower.Direct.PlanItem, plan.len);
        for (out, plan) |*o, item| o.* = .{ .field = @fromBackingInt(item.field), .sub = if (item.sub) |sub| try planOf(a, sub) else null };
        return out;
    }

    fn refLess(_: void, x: Lower.Direct.BucketRef, y: Lower.Direct.BucketRef) bool {
        if (x.row != y.row) return x.row < y.row;
        return x.bucket < y.bucket;
    }

    /// Whether path `s` is `r` or a prefix of it, step for step.
    fn exactPrefix(w: *const Writes, s: u32, r: u32) bool {
        var q = r;
        while (true) {
            if (q == s) return true;
            if (w.pathLen(q) <= w.pathLen(s)) return false;
            q = w.pathParent(q);
        }
    }

    /// The fields from `from` down to `p`, each a symbol; null when a step
    /// between them is not a field.
    fn fieldSteps(a: std.mem.Allocator, w: *const Writes, from: u32, p: u32) !?[]const InternPool.Symbol {
        var out: std.ArrayList(InternPool.Symbol) = .empty;
        var q = p;
        while (q != from) {
            if (q == Writes.none or w.pathKind(q) != .field) return null;
            try out.append(a, @fromBackingInt(w.pathA(q)));
            q = w.pathParent(q);
        }
        std.mem.reverse(InternPool.Symbol, out.items);
        return out.items;
    }

    /// The view walk's fact about parameter `param` of module `module` on
    /// call path `path` (`Writes.Program.view_params`, sorted).
    fn viewParam(params: []const Writes.ViewParam, module: u32, param: u32, path: []const u64) ?Writes.ViewParam {
        for (params) |vp| {
            if (vp.module == module and vp.param == param and std.mem.eql(u64, vp.path, path)) return vp;
        }
        return null;
    }

    /// The arm pieces among `lifts`, by index, sorted by their owner, the
    /// function's interface row and the constructor (`Lower.armPiece`).
    fn armOrder(a: Allocator, lifts: []const Lift.Piece) ![]const u32 {
        var out: std.ArrayList(u32) = .empty;
        for (lifts, 0..) |pc, i| if (pc.arm != null) try out.append(a, @intCast(i));
        std.mem.sort(u32, out.items, lifts, struct {
            fn less(ls: []const Lift.Piece, x: u32, y: u32) bool {
                return Lower.Direct.armLess(ls[x], ls[y].module, ls[y].arm.?.value, ls[y].arm.?.ctor_module, ls[y].arm.?.ctor_index);
            }
        }.less);
        return out.items;
    }

    /// `browser-inline.md` §8.4: each markup root of a module other than a
    /// program's that the program's view walk reached — the body of a
    /// function the program's `view` calls — written as pieces by its own
    /// module. Serial, before any module is lowered; the facts are the
    /// owner's to write when it is lowered (`emitModules`' first wave).
    fn findViewPieces(e: *Emitter, w: *const Writes, calls: []const Writes.Call, programs: []const Lower.Direct.Program, birs: []const *const Bir) ![]const Lower.Direct.ViewPiece {
        const a = e.scratch;
        // A lowering with run-time markup values writes a component as one.
        const values = if (e.options.platform.lowering) |name| (if (findLowering(name)) |l| l.markup_values else false) else false;
        var out: std.ArrayList(Lower.Direct.ViewPiece) = .empty;
        for (programs, 0..) |prog, pi| {
            const first = out.items.len;
            for (prog.sites) |site_| {
                if (site_.module == prog.module or site_.module >= birs.len) continue;
                const b = birs[site_.module];
                // The declaration whose body, past its `let`s, is the root.
                const tokens = b.insts.items(.main_token);
                const decl: u32 = for (b.decls, 0..) |d, di| {
                    if (d.kind != .value) continue;
                    var body = d.body.unwrap() orelse continue;
                    while (b.instTag(body) == .let) body = @fromBackingInt(b.instData(body).rhs);
                    if (b.instTag(body) == .markup and tokens[body.int()] == site_.token) break @intCast(di);
                } else continue;
                var value: u32 = Lower.Direct.Ctor.none;
                if (site_.module < e.session.resolution.provenance.len) {
                    for (e.session.resolution.provenance[site_.module].value_decl, 0..) |vd, vi| if (vd.int() == decl) {
                        value = @intCast(vi);
                        break;
                    };
                }
                // A function the module does not expose is no program site's
                // call: its root is the module's to write, a markup value
                // (`no_markup_values`).
                if (value == Lower.Direct.Ctor.none) continue;
                // The call path the root's holes are on: one, for a root one
                // call reaches. The holes are sorted by module: the root's
                // module's are one run.
                var lo: usize = 0;
                var hi: usize = prog.holes.len;
                while (lo < hi) {
                    const mid = (lo + hi) / 2;
                    if (prog.holes[mid].module < site_.module) lo = mid + 1 else hi = mid;
                }
                var path: ?[]const u64 = null;
                var paths: u32 = 0;
                const Into = struct {
                    module: u32,
                    path: *?[]const u64,
                    paths: *u32,
                    /// Only whether there are two calls is read: past two,
                    /// the rest are not counted.
                    early: bool,
                    /// The call into the root: the path up to its first entry
                    /// of the root's own module, a branch of its markup entered.
                    fn visit(cx: @This(), p: []const u64) std.mem.Allocator.Error!bool {
                        const into = for (p, 0..) |entry, k| {
                            if (entry >> 32 == cx.module) break p[0..k];
                        } else p;
                        if (cx.path.* == null or !std.mem.eql(u64, cx.path.*.?, into)) cx.paths.* += 1;
                        cx.path.* = into;
                        return !cx.early or cx.paths.* < 2;
                    }
                };
                for (prog.holes[lo..]) |h| {
                    if (h.module != site_.module) break;
                    // Each path that has the hole's facts is a call of its own
                    // (`Lower.Direct.Aliases`).
                    try prog.aliases.spellings(a, h.path, Into{ .module = site_.module, .path = &path, .paths = &paths, .early = values }, Into.visit);
                    if (values and paths > 1) break;
                }
                // A root shown at more than one place, or one that holds
                // what pieces do not write, is a component: its own kind,
                // made once per place it is shown, as a markup value is
                // (`browser-inline.md` §8.4, amended 2026-12-10, A3). Its
                // declaration stays code, and each hole that shows it is a
                // value hole.
                // The root's `markup` instruction: the body past its `let`s,
                // which the search above found (so the body is there).
                var root_body = b.decls[decl].body.unwrap().?;
                while (b.instTag(root_body) == .let) root_body = @fromBackingInt(b.instData(root_body).rhs);
                // A root whose call some hole shows where the lowering
                // shows markup as a value is a component too: that hole
                // calls the declaration, so it stays code (§8.4, amended
                // 2026-12-26).
                const component = values and (!site_.unique or paths > 1 or
                    componentRoot(b, e.dispatchOf(@fromBackingInt(site_.module)), root_body) or
                    try unreadEffectLet(a, b, e.dispatchOf(@fromBackingInt(site_.module)), b.decls[decl]) or
                    !try e.shownAsPieces(a, birs[prog.module], prog.inst, site_.module, value) or
                    !try heldArguments(a, w, calls[pi].program.view_params, &prog.aliases, site_.module, b, b.decls[decl], path orelse &.{}));
                if (component) continue;
                const refusal: ?[]const u8 = if (!site_.unique or paths > 1)
                    \\A limit of the compiler: this program shows another module's markup at more than one
                    \\place, and `browser-inline` writes another module's markup as pieces for one place only
                    \\(`docs/design/browser-inline.md` §8.4; §5, class 1). Show that markup at one place.
                else
                    null;
                const arena = try a.create(std.heap.ArenaAllocator);
                arena.* = .init(e.gpa);
                try e.piece_arenas.append(e.gpa, arena);
                const facts = try a.create(beni_markup.PieceFacts);
                facts.* = .{};
                try out.append(a, .{
                    .program = @intCast(pi),
                    .module = site_.module,
                    .token = site_.token,
                    .decl = decl,
                    .value = value,
                    .ordinal = 0,
                    .path = path orelse &.{},
                    .consumed = false,
                    .refusal = refusal,
                    .facts = facts,
                    .arena = arena.allocator(),
                    .arena_state = arena,
                });
            }
            // A refused root is consumed too: the program site reports why,
            // and the build writes nothing.
            try e.markConsumed(birs, prog, out.items[first..]);
        }
        // Each piece's ordinal among its declaration's, in the order found:
        // its index among the pieces of its declaration, sorted stably.
        const order = try a.alloc(u32, out.items.len);
        for (order, 0..) |*o, i| o.* = @intCast(i);
        std.mem.sort(u32, order, out.items, struct {
            fn less(vps: []Lower.Direct.ViewPiece, x: u32, y: u32) bool {
                const p = vps[x];
                const q = vps[y];
                if (p.module != q.module) return p.module < q.module;
                if (p.decl != q.decl) return p.decl < q.decl;
                return x < y;
            }
        }.less);
        for (order, 0..) |o, k| {
            const prev = if (k == 0) null else out.items[order[k - 1]];
            const same = if (prev) |p| p.module == out.items[o].module and p.decl == out.items[o].decl else false;
            out.items[o].ordinal = if (same) out.items[order[k - 1]].ordinal + 1 else 0;
        }
        // Sorted by program, module and interface row, which a program site
        // looks a piece up by (`Lower.holePiece`).
        std.mem.sort(Lower.Direct.ViewPiece, out.items, {}, struct {
            fn less(_: void, x: Lower.Direct.ViewPiece, y: Lower.Direct.ViewPiece) bool {
                if (x.program != y.program) return x.program < y.program;
                if (x.module != y.module) return x.module < y.module;
                return x.value < y.value;
            }
        }.less);
        return out.items;
    }

    /// Whether declaration `d` has a `let` no code of it reads whose value
    /// may have an effect, `Debug`'s included (`MarkupTree.effectStatements`):
    /// a statement, which runs once per call, and which a root written as
    /// pieces has no place to run (`Lower.viewLets`). Such a root is a component: its declaration stays
    /// code, and each call runs the statement (`browser-inline.md` §8.4,
    /// amended 2026-12-26).
    fn unreadEffectLet(a: std.mem.Allocator, b: *const Bir, dispatch: *const Dispatch, d: Bir.Decl) !bool {
        const body = d.body.unwrap() orelse return false;
        return (try MarkupTree.effectStatements(a, b, dispatch, d, body)).set.count() != 0;
    }

    /// Whether every call of value `value` of module `module` that a
    /// markup tree of the program's module, `b`, makes (`markupCalls`, the
    /// walk `holeCallees` reads: a hole's, a prop's, an attribute's, a
    /// form's value, or an operand of a markup primitive one calls) is the
    /// value of a hole of the program's page root, the `view`'s body: among its
    /// elements and fragments, outside any branch arm, helper, `For`, `Show`
    /// or component. Only there does the lowering write another module's
    /// root as pieces (`browser-inline.md` §8.4, *A piece is written at the
    /// page's own level*); anywhere else it shows the call's markup as a
    /// value, and that calls the declaration, which must then stay code.
    /// `prog_inst` is the program constructor's call. A view whose page root
    /// this cannot find has none here: every such hole counts as a value's,
    /// which is always correct, only slower.
    fn shownAsPieces(e: *Emitter, a: std.mem.Allocator, b: *const Bir, prog_inst: u32, module: u32, value: u32) !bool {
        const tags = b.insts.items(.tag);
        const data = b.insts.items(.data);
        // The values of the page root's holes: the one place a call of the
        // root's function is written as its pieces.
        var page: std.ArrayList(Bir.ExtraIndex) = .empty;
        if (e.pageRoot(b, prog_inst)) |root| try pageRootHoles(b, a, @fromBackingInt(data[root.int()].lhs), &page);
        const page_values = try a.alloc(u32, page.items.len);
        for (page.items, page_values) |h, *v| v.* = b.extraData(h, Bir.MarkupHole).value.int();
        std.mem.sort(u32, page_values, {}, std.sort.asc(u32));
        var calls: std.ArrayList(MarkupCall) = .empty;
        for (tags, 0..) |tag, j| {
            if (tag != .markup) continue;
            calls.clearRetainingCapacity();
            try e.markupCalls(a, b, @intCast(j), &calls);
            for (calls.items) |c| {
                if (tags[c.callee] != .ext_value or data[c.callee].lhs != module or data[c.callee].rhs != value) continue;
                if (std.sort.binarySearch(u32, page_values, c.value, orderU32) == null) return false;
            }
        }
        return true;
    }

    fn orderU32(x: u32, y: u32) std.math.Order {
        return std.math.order(x, y);
    }

    /// A call a markup tree's values make that may show another module's
    /// root: `callee`, the instruction it calls, and `value`, the value of
    /// the tree it is — a hole's, an attribute's, a component's callee,
    /// spread or prop, a `For`'s or a `Show`'s list, key or fallback — or an
    /// operand of, when that value calls a markup primitive
    /// (`{Html.map (W.view m) Wrap}`, whose piece the hole writes too).
    const MarkupCall = struct { value: u32, callee: u32 };

    /// The calls of the tree of markup instruction `j`: each value
    /// `Bir.markupValues` gives that is a call, and each call that is an
    /// operand of one of a markup primitive. The one walk both decisions
    /// about a root written as pieces read — which calls the program writes
    /// the pieces at (`holeCallees`, for `markConsumed`) and whether each
    /// of those is at the page's own level (`shownAsPieces`) — so the two
    /// cannot disagree about a value one of them does not walk.
    fn markupCalls(e: *Emitter, a: std.mem.Allocator, b: *const Bir, j: u32, out: *std.ArrayList(MarkupCall)) !void {
        const tags = b.insts.items(.tag);
        const data = b.insts.items(.data);
        var values: std.ArrayList(Bir.Inst.Index) = .empty;
        var operands: std.ArrayList(Bir.Inst.Index) = .empty;
        try Bir.markupValues(b, a, @fromBackingInt(data[j].lhs), &values);
        for (values.items) |v| {
            if (tags[v.int()] != .call) continue;
            const callee = data[v.int()].lhs;
            try out.append(a, .{ .value = v.int(), .callee = callee });
            if (tags[callee] != .ext_value) continue;
            const module = data[callee].lhs;
            if (module >= e.session.resolution.interfaces.len) continue;
            const iface = &e.session.resolution.interfaces[module];
            if (data[callee].rhs >= iface.values.len or !iface.values[data[callee].rhs].is_markup_primitive) continue;
            operands.clearRetainingCapacity();
            try Bir.operands(b, a, v, &operands);
            for (operands.items) |o| if (tags[o.int()] == .call) try out.append(a, .{ .value = v.int(), .callee = data[o.int()].lhs });
        }
    }

    /// The `markup` instruction that is the page root of the program whose
    /// constructor `prog_inst` calls: its record's `view`, a top-level
    /// function or a lambda, whose body past its `let`s is markup — or, for
    /// a document, a record whose `body` is (`Lower.programShape`). Null for
    /// any other `view`.
    fn pageRoot(e: *Emitter, b: *const Bir, prog_inst: u32) ?Bir.Inst.Index {
        const call: Bir.Inst.Index = @fromBackingInt(prog_inst);
        if (b.instTag(call) != .call) return null;
        const args = b.extraSlice(b.subRange(@fromBackingInt(@intCast(b.instData(call).rhs))), Bir.Inst.Index);
        if (args.len != 1) return null;
        var record = args[0];
        if (b.instTag(record) == .top) {
            const target = b.instData(record).lhs;
            if (target >= b.decls.len) return null;
            const d = b.decls[target];
            if (d.kind != .value or d.params != 0) return null;
            record = d.body.unwrap() orelse return null;
        }
        if (b.instTag(record) != .record) return null;
        const view = for (b.extraSlice(Bir.inlineRange(b.instData(record)), Bir.Field)) |field| {
            if (std.mem.eql(u8, e.session.interner.slice(b.symbol(field.name)), "view")) break field.value;
        } else return null;
        var at: Bir.Inst.Index = switch (b.instTag(view)) {
            .lambda => @fromBackingInt(@intCast(b.instData(view).rhs)),
            .top => blk: {
                const target = b.instData(view).lhs;
                if (target >= b.decls.len) return null;
                const d = b.decls[target];
                if (d.kind != .value or d.params == 0) return null;
                break :blk d.body.unwrap() orelse return null;
            },
            else => return null,
        };
        while (b.instTag(at) == .let) at = @fromBackingInt(@intCast(b.instData(at).rhs));
        if (b.instTag(at) == .record) {
            at = for (b.extraSlice(Bir.inlineRange(b.instData(at)), Bir.Field)) |field| {
                if (std.mem.eql(u8, e.session.interner.slice(b.symbol(field.name)), "body")) break field.value;
            } else return null;
        }
        return if (b.instTag(at) == .markup) at else null;
    }

    /// `pageHoles` of a page root, `node`. A root that is a fragment of
    /// several nodes past its nested fragments is a `view` of several
    /// top-level nodes, and the lowering writes no pieces at a hole among
    /// those (`topLevel`, which refuses one): such a hole is a value's, as
    /// any hole off the page's own level is, and only the elements' holes
    /// count (`browser-inline.md` §8.4, amended 2026-12-26).
    fn pageRootHoles(b: *const Bir, a: std.mem.Allocator, node: Bir.ExtraIndex, out: *std.ArrayList(Bir.ExtraIndex)) !void {
        if (b.markupKind(node) != .fragment) return pageHoles(b, a, node, out);
        var nodes: std.ArrayList(Bir.ExtraIndex) = .empty;
        try flattenFragment(b, a, node, &nodes);
        if (nodes.items.len == 1) return pageHoles(b, a, node, out);
        for (nodes.items) |n| if (b.markupKind(n) == .element) try pageHoles(b, a, n, out);
    }

    /// The nodes of fragment `node`, each nested fragment's in its place
    /// (`inline.zig`'s `flatten`).
    fn flattenFragment(b: *const Bir, a: std.mem.Allocator, node: Bir.ExtraIndex, out: *std.ArrayList(Bir.ExtraIndex)) !void {
        const f = b.extraData(node, Bir.MarkupFragment);
        for (b.extraSlice(.{ .start = f.children_start, .end = f.children_end }, Bir.ExtraIndex)) |c| {
            if (b.markupKind(c) == .fragment) try flattenFragment(b, a, c, out) else try out.append(a, c);
        }
    }

    /// The holes among the elements and fragments of the markup node at
    /// `node`: what the lowering writes at the level of the page that node
    /// is the top of, past no `For`, `Show` or component.
    fn pageHoles(b: *const Bir, a: std.mem.Allocator, node: Bir.ExtraIndex, out: *std.ArrayList(Bir.ExtraIndex)) !void {
        switch (b.markupKind(node)) {
            .element => {
                const el = b.extraData(node, Bir.MarkupElement);
                for (b.extraSlice(.{ .start = el.children_start, .end = el.children_end }, Bir.ExtraIndex)) |c| try pageHoles(b, a, c, out);
            },
            .fragment => {
                const f = b.extraData(node, Bir.MarkupFragment);
                for (b.extraSlice(.{ .start = f.children_start, .end = f.children_end }, Bir.ExtraIndex)) |c| try pageHoles(b, a, c, out);
            },
            .hole => try out.append(a, node),
            .text, .component, .@"for", .show => {},
        }
    }

    /// Whether every argument the program hands the function of another
    /// module's root, `d`, on call path `path`, is a path of the model or a
    /// constant, which its pieces read where the model holds it
    /// (`buildPlans`). One that is neither — a value a call computes, such
    /// as the time — makes the root a component (`browser-inline.md` §8.4,
    /// amended 2026-12-10, A3).
    fn heldArguments(a: std.mem.Allocator, w: *const Writes, view_params: []const Writes.ViewParam, aliases: *const Lower.Direct.Aliases, module: u32, b: *const Bir, d: Bir.Decl, path: []const u64) !bool {
        const params = b.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Bir.Inst.Index);
        var at = path;
        // A root with no hole has no call path from its holes: the view
        // walk's one call of its function gives it, as `buildPlans` reads.
        if (at.len == 0 and params.len != 0) {
            var seen: u32 = 0;
            for (view_params) |x| if (x.module == module and x.param == params[0].int()) {
                at = x.path;
                seen += try aliases.count(a, x.path, 2);
            };
            // Not one call: the holes' path stays, and a parameter with no
            // fact there makes the root a component below, which is always
            // correct, only slower.
            if (seen != 1) at = path;
        }
        for (params) |param| {
            const fact = viewParam(view_params, module, param.int(), at) orelse return false;
            if (fact.exact != Writes.none and try fieldSteps(a, w, Writes.rho_path, fact.exact) != null) continue;
            if (fact.constant) continue;
            return false;
        }
        return true;
    }

    /// Whether markup root `body` (a `markup` instruction) of another
    /// module holds what that module's pieces do not write: a `For`, a
    /// `Show`, a hole whose value is a `Maybe` or a list of
    /// markup, or one whose markup another module's function makes
    /// (`browser-inline.md` §8.4, amended 2026-12-10, A3). Such a
    /// root is a component: its own kind, shown as a value.
    fn componentRoot(b: *const Bir, dispatch: *const Dispatch, body: Bir.Inst.Index) bool {
        for (dispatch.markup) |mk| {
            if (mk.root != body) continue;
            switch (mk.kind) {
                .@"for", .show => return true,
                .hole => switch (@as(Dispatch.Markup.Hole, @fromBackingInt(@intCast(mk.detail)))) {
                    .maybe_html, .list_html => return true,
                    // Markup another module's function makes — `Html.map`,
                    // `Html.text`, a component of a third module — is a
                    // value in the root.
                    // The match is syntactic: markup another module makes
                    // through a `let` or a helper of this module leaves the
                    // root pieces, which refuse it (class 4, #2688).
                    .html => {
                        const value = b.extraData(@fromBackingInt(mk.node), Bir.MarkupHole).value;
                        const callee = if (b.instTag(value) == .call) @as(Bir.Inst.Index, @fromBackingInt(@intCast(b.instData(value).lhs))) else value;
                        if (b.instTag(callee) == .ext_value) return true;
                    },
                    else => {},
                },
                else => {},
            }
        }
        return false;
    }

    /// Mark each of `pieces`, program `prog`'s, consumed when no code but
    /// the program's markup functions names its declaration: what the
    /// program site writes in place, so nothing evaluates the declaration
    /// itself. One pass over every module's instructions, each reference
    /// looked up among the pieces sorted by owner.
    fn markConsumed(e: *Emitter, birs: []const *const Bir, prog: Lower.Direct.Program, pieces: []Lower.Direct.ViewPiece) !void {
        if (pieces.len == 0) return;
        const a = e.scratch;
        const values = if (e.options.platform.lowering) |name| (if (findLowering(name)) |l| l.markup_values else false) else false;
        // The pieces by (module, value) and by (module, decl).
        const by_value = try a.alloc(u32, pieces.len);
        const by_decl = try a.alloc(u32, pieces.len);
        for (by_value, by_decl, 0..) |*x, *y, i| {
            x.* = @intCast(i);
            y.* = @intCast(i);
        }
        const Order = struct {
            fn value(vps: []Lower.Direct.ViewPiece, x: u32, y: u32) bool {
                if (vps[x].module != vps[y].module) return vps[x].module < vps[y].module;
                return vps[x].value < vps[y].value;
            }
            fn decl(vps: []Lower.Direct.ViewPiece, x: u32, y: u32) bool {
                if (vps[x].module != vps[y].module) return vps[x].module < vps[y].module;
                return vps[x].decl < vps[y].decl;
            }
        };
        std.mem.sort(u32, by_value, pieces, Order.value);
        std.mem.sort(u32, by_decl, pieces, Order.decl);
        const named_elsewhere = try a.alloc(bool, pieces.len);
        @memset(named_elsewhere, false);
        // The program's sites, sorted, for "is this declaration one the
        // program writes in place".
        const sites = try a.dupe(Lower.Direct.Site, prog.sites);
        std.mem.sort(Lower.Direct.Site, sites, {}, struct {
            fn less(_: void, x: Lower.Direct.Site, y: Lower.Direct.Site) bool {
                if (x.module != y.module) return x.module < y.module;
                return x.token < y.token;
            }
        }.less);
        const lookup = struct {
            fn f(vps: []Lower.Direct.ViewPiece, idx: []const u32, module: u32, key: u32, by_value_: bool) []const u32 {
                var lo: usize = 0;
                var hi: usize = idx.len;
                while (lo < hi) {
                    const mid = (lo + hi) / 2;
                    const v = vps[idx[mid]];
                    const k = if (by_value_) v.value else v.decl;
                    if (v.module < module or (v.module == module and k < key)) lo = mid + 1 else hi = mid;
                }
                var end = lo;
                while (end < idx.len) : (end += 1) {
                    const v = vps[idx[end]];
                    if (v.module != module or (if (by_value_) v.value else v.decl) != key) break;
                }
                return idx[lo..end];
            }
        }.f;
        for (birs, 0..) |b, mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(mi));
            const tags = b.insts.items(.tag);
            const data = b.insts.items(.data);
            const tokens = b.insts.items(.main_token);
            for (b.decls, 0..) |d, di| {
                if (!e.live.decl(m, di)) continue;
                // Whether this declaration holds one of the program's
                // roots, decided the first time it names a piece.
                var holder: ?bool = null;
                // The hole callees of the declaration, when the holder names
                // a piece in it and the lowering has run-time markup values.
                var callees: ?[]const u32 = null;
                for (d.inst_start.int()..d.inst_end.int()) |i| {
                    const hits = switch (tags[i]) {
                        .ext_value => lookup(pieces, by_value, data[i].lhs, data[i].rhs, true),
                        .top => lookup(pieces, by_decl, @intCast(mi), data[i].lhs, false),
                        else => continue,
                    };
                    if (hits.len == 0) continue;
                    if (holder == null) {
                        holder = mi == prog.module and for (d.inst_start.int()..d.inst_end.int()) |j| {
                            if (tags[j] != .markup) continue;
                            const want: Lower.Direct.Site = .{ .module = @intCast(mi), .token = tokens[j] };
                            var lo: usize = 0;
                            var hi: usize = sites.len;
                            while (lo < hi) {
                                const mid = (lo + hi) / 2;
                                const s = sites[mid];
                                if (s.module < want.module or (s.module == want.module and s.token < want.token)) lo = mid + 1 else hi = mid;
                            }
                            if (lo < sites.len and sites[lo].module == want.module and sites[lo].token == want.token) break true;
                        } else false;
                    }
                    // With run-time markup values (`Lowering.markup_values`,
                    // `browser-inline.md` §8.2, amended 2026-12-10), the
                    // holder names a piece as a value too, unless the name is
                    // the callee of a call that is a value of its markup: a
                    // hole the program writes the piece at.
                    if (values and holder.? and callees == null) callees = try e.holeCallees(a, b, d);
                    const as_value = values and holder.? and std.sort.binarySearch(u32, callees.?, @as(u32, @intCast(i)), struct {
                        fn order(x: u32, y: u32) std.math.Order {
                            return std.math.order(x, y);
                        }
                    }.order) == null;
                    if (!holder.? or as_value) for (hits) |h| {
                        named_elsewhere[h] = true;
                    };
                }
            }
        }
        for (pieces, named_elsewhere) |*vp, named| vp.consumed = !named;
    }

    /// The callees of the calls of `d`'s markup trees (`markupCalls`),
    /// sorted: computed once per declaration.
    fn holeCallees(e: *Emitter, a: std.mem.Allocator, b: *const Bir, d: Bir.Decl) ![]const u32 {
        const tags = b.insts.items(.tag);
        var out: std.ArrayList(u32) = .empty;
        var calls: std.ArrayList(MarkupCall) = .empty;
        for (d.inst_start.int()..d.inst_end.int()) |j| {
            if (tags[j] != .markup) continue;
            calls.clearRetainingCapacity();
            try e.markupCalls(a, b, @intCast(j), &calls);
            for (calls.items) |c| try out.append(a, c.callee);
        }
        std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
        return out.items;
    }

    fn emitDirectPlan(e: *Emitter) !void {
        const d = e.direct orelse return;
        const lowering_name = e.options.platform.lowering orelse return;
        const lowering = findLowering(lowering_name) orelse return;
        if (!lowering.parameterised_templates) return;
        const Site = struct { module: u32, token: u32, mode: []const u8, reason: []const u8 };
        // The plan's key record is format 1's: what 1.15 added to `Key` is
        // not written.
        const PlanKey = struct { name: []const u8, params: u32, star: bool };
        const Program = struct {
            module: u32,
            inst: u32,
            keys: []const PlanKey,
            holes: []const Lower.Direct.Hole,
            producer_edges: []const Lower.Direct.Hole,
            groups: u32,
            conflicts: []const bool,
            sites: []const Site,
        };
        const programs = try e.scratch.alloc(Program, d.programs.len);
        for (d.programs, programs) |program_, *to| {
            const sites = try e.scratch.alloc(Site, d.source_roots.len);
            for (d.source_roots, sites) |root_, *site_| {
                const reason = if (program_.view_capped) "analysis view cap" else for (program_.sites) |known| {
                    if (known.module == root_.module and known.token == root_.token) break known.fallback;
                } else "producer not resolved by the view walk (for example markup stored in the model)";
                site_.* = .{ .module = root_.module, .token = root_.token, .mode = if (reason.len == 0) "parameterised" else "fallback", .reason = reason };
            }
            // The plan's record is the matrix, `groups × keys`: written from the
            // sparse pairs for this one consumer, which asks for it.
            const dense = try e.scratch.alloc(bool, @as(usize, program_.groups) * program_.keys.len);
            @memset(dense, false);
            for (program_.key_groups, 0..) |gs, k| for (gs) |g| {
                dense[g * program_.keys.len + k] = true;
            };
            const plan_keys = try e.scratch.alloc(PlanKey, program_.keys.len);
            for (program_.keys, plan_keys) |k, *pk| pk.* = .{ .name = k.name, .params = k.params, .star = k.star };
            to.* = .{ .module = program_.module, .inst = program_.inst, .keys = plan_keys, .holes = try program_.spelled(e.scratch, program_.holes), .producer_edges = try program_.spelled(e.scratch, program_.edges), .groups = program_.groups, .conflicts = dense, .sites = sites };
        }
        const text = try std.json.Stringify.valueAlloc(e.gpa, .{ .format = @as(u32, 1), .unbound_values_fallback = "Each placement gates entry by its slot read mask; entered unbound values visit every dynamic group. Bound uses retain parameter substitution.", .programs = programs }, .{ .whitespace = .indent_2 });
        try e.produceOwned("_direct-plan.json", text, try e.manifestPath());
    }

    /// A constructor id of the write-set pass, as `Lower.Direct.Ctor`.
    fn directCtor(e: *Emitter, w: *const Writes, c: u32) Lower.Direct.Ctor {
        const place = w.ctorPlace(c);
        var iface: u32 = Lower.Direct.Ctor.none;
        if (place.module < e.session.resolution.provenance.len) {
            for (e.session.resolution.provenance[place.module].ctor_index, 0..) |index, i| {
                if (index == place.index) {
                    iface = @intCast(i);
                    break;
                }
            }
        }
        return .{ .module = place.module, .index = place.index, .iface = iface };
    }

    /// The constructor steps from the message's root to message path `p`:
    /// what a dispatcher reads to reach the value a key's step tests.
    /// Whether a key whose last step splits the message at path `p` must
    /// take the message whole (`Program.Key.message`): some step on the way
    /// is a constructor of other than one field, a record or a tuple, whose
    /// other fields a handler of the leaf's fields would not be handed.
    fn keyTakesMessage(w: *const Writes, p: u32) bool {
        var q = p;
        while (q != Writes.none and w.pathParent(q) != Writes.none) : (q = w.pathParent(q)) switch (w.pathKind(q)) {
            .ctor => if (w.ctorArity(w.pathA(q)) != 1) return true,
            .tag => {},
            else => return true,
        };
        return false;
    }

    fn directAccess(e: *Emitter, w: *const Writes, p: u32) ![]const Lower.Direct.Access {
        var chain: std.ArrayList(u32) = .empty;
        var q = p;
        while (q != Writes.none and w.pathParent(q) != Writes.none) : (q = w.pathParent(q)) try chain.append(e.scratch, q);
        std.mem.reverse(u32, chain.items);
        var out: std.ArrayList(Lower.Direct.Access) = .empty;
        for (chain.items) |s| switch (w.pathKind(s)) {
            .ctor => try out.append(e.scratch, .{ .ctor = .{ .ctor = e.directCtor(w, w.pathA(s)), .field = w.pathB(s) } }),
            .field => try out.append(e.scratch, .{ .record = @fromBackingInt(w.pathA(s)) }),
            .tuple => try out.append(e.scratch, .{ .tuple = w.pathA(s) }),
            .tag => {},
            else => return &.{},
        };
        return out.items;
    }

    /// `Lower.Direct.debug_decls` and `debug_values`: the declarations from
    /// which a call of `core/Debug` is reachable, over the same edges
    /// reachability walks (`check/Edges.zig`), by a breadth-first walk of
    /// the reversed graph from `Debug`'s own declarations.
    fn debugReach(e: *Emitter) !void {
        const n = e.graph().count();
        const a = e.scratch;
        const decls = try a.alloc([]bool, n);
        var base = try a.alloc(u32, n + 1);
        var total: u32 = 0;
        for (0..n) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            decls[i] = try a.alloc(bool, e.bir(m).decls.len);
            @memset(decls[i], false);
            base[i] = total;
            total += @intCast(e.bir(m).decls.len);
        }
        base[n] = total;
        // The reversed edges, as (to, from) pairs over dense ids.
        var pairs: std.ArrayList([2]u32) = .empty;
        var stream: std.ArrayList(Edges.Edge) = .empty;
        for (0..n) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const b = e.bir(m);
            if (i >= e.session.checked.dispatch.len) continue;
            for (b.decls, 0..) |d, di| {
                if (!d.kind.isValue()) continue;
                stream.clearRetainingCapacity();
                try Edges.declEdges(&stream, a, b, e.dispatchOf(m), @intCast(di));
                for (stream.items) |edge| {
                    const to: ?u32 = switch (edge) {
                        .top => |t| if (t < b.decls.len) base[i] + t else null,
                        .ext => |x| blk: {
                            if (x.module.int() >= e.session.resolution.provenance.len) break :blk null;
                            const decl = e.session.resolution.provenance[x.module.int()].valueDecl(x.value) orelse break :blk null;
                            break :blk base[x.module.int()] + decl.int();
                        },
                        else => null,
                    };
                    if (to) |t| try pairs.append(a, .{ t, base[i] + @as(u32, @intCast(di)) });
                }
            }
        }
        std.mem.sort([2]u32, pairs.items, {}, struct {
            fn less(_: void, x: [2]u32, y: [2]u32) bool {
                return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]);
            }
        }.less);
        const reached = try a.alloc(bool, total);
        @memset(reached, false);
        var queue: std.ArrayList(u32) = .empty;
        if (e.graph().lookup(.core, InternPool.WellKnown.Debug.symbol())) |debug| {
            for (base[debug.int()]..base[debug.int() + 1]) |id| {
                reached[id] = true;
                try queue.append(a, @intCast(id));
            }
        }
        var head: usize = 0;
        while (head < queue.items.len) : (head += 1) {
            const to = queue.items[head];
            // The pairs whose target is `to`, by binary search.
            var lo: usize = 0;
            var hi: usize = pairs.items.len;
            while (lo < hi) {
                const mid = (lo + hi) / 2;
                if (pairs.items[mid][0] < to) lo = mid + 1 else hi = mid;
            }
            while (lo < pairs.items.len and pairs.items[lo][0] == to) : (lo += 1) {
                const from = pairs.items[lo][1];
                if (reached[from]) continue;
                reached[from] = true;
                try queue.append(a, from);
            }
        }
        const values = try a.alloc([]bool, n);
        for (0..n) |i| {
            for (decls[i], 0..) |*x, di| x.* = reached[base[i] + di];
            const provenance = if (i < e.session.resolution.provenance.len) &e.session.resolution.provenance[i] else null;
            const count = if (provenance) |p| p.value_decl.len else 0;
            values[i] = try a.alloc(bool, count);
            for (values[i], 0..) |*x, vi| x.* = if (provenance.?.valueDecl(vi)) |d| decls[i][d.int()] else false;
        }
        e.direct.?.debug_decls = decls;
        e.direct.?.debug_values = values;
    }

    // ---- backend.md §9: reachability elimination --------------------------

    /// Walk §9's declaration graph and keep the answer. **Always on, for
    /// every `beni build`** (§9): not release-only, because eager
    /// derivation is the difference between an empty program shipping 70 kB
    /// and shipping 2 kB, and a development build that ships fifty times
    /// what it needs is not a development build anyone would run.
    /// §9, *Item 4, taken up*: what JavaScript sees, for a `--release`
    /// application, once elimination has said what ships. A `--library`
    /// build's consumer is hand-written JavaScript reading its records by
    /// name, and a build that reaches `Debug` — only under the harness's
    /// `--allow-debug` — prints field names and tags: neither renames a
    /// field or gives a type integer tags.
    /// Union the real entry boundaries before assigning the wire palette.
    /// Complete solved row facts supply interference, including private fields
    /// that will be shortened independently in each projection.
    fn planWireNames(e: *Emitter) !void {
        if (!e.options.release or e.worker_entries.len == 0) return;
        var wire_fields: std.StringArrayHashMapUnmanaged(void) = .empty;
        for (e.worker_entries) |descriptor| {
            const plan = descriptor.wire orelse continue;
            const kind = e.options.platform.entry_kinds[@backingInt(descriptor.kind)].definition;
            for (kind.parameters) |parameter| {
                if (!std.mem.eql(u8, parameter.role, "wire")) continue;
                for (parameter.path) |field| try wire_fields.put(e.scratch, field, {});
            }
            for (plan.nodes) |node| {
                if (node.kind != .record and node.kind != .open_record) continue;
                for (plan.edges[node.edges.start..][0..node.edges.len]) |edge| {
                    const label = edge.label.unwrap() orelse continue;
                    try wire_fields.put(e.scratch, try e.scratch.dupe(u8, e.session.interner.slice(label)), {});
                }
            }
        }
        if (wire_fields.count() == 0) return;
        var pinned: std.StringHashMapUnmanaged(void) = .empty;
        var plain: std.StringHashMapUnmanaged(void) = .empty;
        // Constructor slots and representation/runtime properties are plain
        // JavaScript properties, not record fields.
        for ("abcdefghijklmnopqrstuvwxyz") |ch| {
            const text = try e.scratch.dupe(u8, &.{ch});
            try plain.put(e.scratch, text, {});
        }
        for ([_][]const u8{ "$", "$wire", "$plain", "$b", "$o", "length", "id", "url" }) |text| try plain.put(e.scratch, text, {});
        try e.closeBoundary();
        if (e.boundary) |boundary| {
            var it = boundary.pinned.keyIterator();
            while (it.next()) |text| try pinned.put(e.scratch, text.*, {});
        } else for (wire_fields.keys()) |text| try pinned.put(e.scratch, text, {});
        for (e.worker_entries) |descriptor| {
            var projection = try e.workerProjection(descriptor);
            projection.extra_roots = try projection.coarseRuntimeRoots();
            try projection.eliminate(.{ .module = descriptor.module, .decl = @fromBackingInt(descriptor.decl) });
            try projection.closeBoundary();
            if (projection.boundary) |boundary| {
                var it = boundary.pinned.keyIterator();
                while (it.next()) |text| try pinned.put(e.scratch, text.*, {});
            } else for (wire_fields.keys()) |text| try pinned.put(e.scratch, text, {});
            projection.diagnostics.deinit(e.gpa);
        }
        var it = pinned.keyIterator();
        while (it.next()) |text| try plain.put(e.scratch, text.*, {});
        const counts = try e.scratch.alloc(Fields.Count, wire_fields.count());
        for (counts, wire_fields.keys()) |*count, text| count.* = .{ .text = text, .uses = 1 };
        var conflicts = try e.fieldConflicts(counts);
        const table = try e.scratch.create(Fields.Table);
        table.* = try Fields.assignReserved(e.scratch, counts, &pinned, &plain, &conflicts, &plain);
        e.wire_names = table;
    }

    /// A JavaScript platform runtime receives the manifest's Program in its
    /// development representation, even when the app has no worker entries.
    /// Keep the same seed when specialization refines the field boundary.
    fn jsRuntimeProgramType(e: *Emitter) !Dispatch.TypeId {
        if (e.options.platform.runtime == null) return .none;
        const qualified = e.options.platform.program orelse return .none;
        return e.session.checked.types.find(e.graph(), .platform, try e.session.interner.getOrPut(e.gpa, platformModule(qualified)), try e.session.interner.getOrPut(e.gpa, shortName(qualified)));
    }

    fn closeBoundary(e: *Emitter) !void {
        e.boundary = null;
        if (!e.options.release or e.options.library or e.reachesDebug()) return;
        // `--fuzz`: every program's message type, and what its payloads
        // name, is a type JavaScript sees (`browser-direct.md` §8.3, the
        // contract's item 2) — a message a fuzzer builds in the development
        // representation is one this build reads. A program whose message
        // type has no written annotation keeps every name.
        if (e.options.fuzz and !try e.fuzzSeeds()) return;
        const count = e.graph().count();
        const birs = try e.scratch.alloc(*const Bir, count);
        const tables = try e.scratch.alloc(*const Dispatch, count);
        for (birs, tables, 0..) |*b, *d, i| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
            b.* = e.bir(m);
            d.* = e.dispatchOf(m);
        }
        const runtime_types = [_]Dispatch.TypeId{try e.jsRuntimeProgramType()};
        e.boundary = try Fields.close(.{
            .observed_types = &runtime_types,

            .arena = e.scratch,
            .graph = e.graph(),
            .birs = birs,
            .dispatch = tables,
            .live = &e.live,
            .types = &e.session.checked.types,
            .interner = &e.session.interner,
            .seeds = e.fuzz_seeds,
        });
        if (e.boundary) |*boundary| for (e.worker_entries) |descriptor| {
            const plan = descriptor.wire orelse continue;
            for (plan.types) |id| if (id != .none and id.int() < boundary.integer_tags.bit_length) boundary.integer_tags.unset(id.int());
        };
    }

    /// `backend.md` §3, *Amended 2026-10-20*, and §9, *Declared-type
    /// filtering of fact 3*: under `--release`, every module's type-key
    /// artifact merged into one table of representation keys, in module
    /// order on the calling thread, with the wild set closed
    /// (`RepKeys.build`). Lowering writes them into its two key columns, and
    /// nothing it emits depends on them.
    fn buildRepKeys(e: *Emitter) !void {
        e.rep_keys = null;
        if (!e.options.release) return;
        const count = e.graph().count();
        const artifacts = e.session.checked.type_keys;
        if (artifacts.len != count) return;
        const birs = try e.scratch.alloc(*const Bir, count);
        for (birs, 0..) |*b, i| b.* = e.bir(@fromBackingInt(@intCast(@as(u32, @intCast(i)))));
        e.rep_keys = try RepKeys.build(.{
            .arena = e.scratch,
            .graph = e.graph(),
            .birs = birs,
            .artifacts = artifacts,
            .types = &e.session.checked.types,
            .interner = &e.session.interner,
            .boundary = if (e.boundary) |*b| b else null,
            .live = &e.live,
            .plans = e.session.checked.plans,
        });
    }

    /// §4, *`Debug.toString` reads the argument's type*: every module's
    /// `Bir`, for the typed printer's descriptors, when any module has a
    /// debug row (checker-v2.md §32). Read-only, so the lowering workers
    /// share it.
    fn openDebugContext(e: *Emitter) !void {
        const count = e.graph().count();
        const any = for (0..count) |i| {
            if (e.dispatchOf(@fromBackingInt(@intCast(@as(u32, @intCast(i))))).debug.len != 0) break true;
        } else false;
        if (!any) return;
        const birs = try e.scratch.alloc(*const Bir, count);
        for (birs, 0..) |*b, i| b.* = e.bir(@fromBackingInt(@intCast(@as(u32, @intCast(i)))));
        e.debug_context = .{ .birs = birs, .types = &e.session.checked.types, .interner = &e.session.interner };
    }

    /// Whether any declaration of core's `Debug` survived elimination.
    fn reachesDebug(e: *Emitter) bool {
        const debug = e.graph().lookup(.core, InternPool.WellKnown.Debug.symbol()) orelse return false;
        for (0..e.bir(debug).decls.len) |i| {
            if (e.live.decl(debug, i)) return true;
        }
        return false;
    }

    /// Complete record facts, independent of reachability of object literals.
    /// Checker rows include nested/instantiated records and ctor payloads;
    /// BIR supplies embedded core/platforms and alias constructors; plans
    /// supply shape copies and validator workers. Unknown updates extend
    /// nothing safely colourable: every written field conflicts globally.
    fn fieldConflicts(e: *Emitter, counts: []const Fields.Count) !Fields.Conflicts {
        var g = try Fields.Conflicts.init(e.scratch, counts);
        var names: std.ArrayList([]const u8) = .empty;
        for (e.session.checked.type_keys) |*a| {
            for (a.records) |r| {
                names.clearRetainingCapacity();
                for (a.record_labels[r.fields.start..][0..r.fields.len]) |name| try names.append(e.scratch, e.session.interner.slice(name));
                try g.record(names.items, r.open);
            }
        }
        if (e.rep_keys) |*r| for (r.nodes.items) |n| {
            if (n.kind != .record) continue;
            names.clearRetainingCapacity();
            for (r.labels.items[n.value..][0..n.len]) |name| try names.append(e.scratch, e.session.interner.slice(name));
            try g.record(names.items, false);
        };
        for (0..e.graph().count()) |mi| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(mi))));
            const module_bir = e.bir(m);
            for (module_bir.insts.items(.tag), 0..) |tag, ii| {
                const inst: Bir.Inst.Index = @fromBackingInt(@intCast(ii));
                const d = module_bir.instData(inst);
                const fs = switch (tag) {
                    .record, .type_record => module_bir.extraSlice(Bir.inlineRange(d), Bir.Field),
                    .record_update, .type_record_ext => module_bir.extraSlice(module_bir.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Field),
                    else => continue,
                };
                names.clearRetainingCapacity();
                for (fs) |field| try names.append(e.scratch, e.session.interner.slice(module_bir.symbol(field.name)));
                var open = tag == .record_update or tag == .type_record_ext;
                if (tag == .record_update and mi < e.session.checked.type_keys.len) {
                    const a = &e.session.checked.type_keys[mi];
                    if (a.instKey(inst)) |ik| if (ik.key != .wild and a.nodes[ik.key.int()].kind == .record) {
                        names.clearRetainingCapacity();
                        for (a.labelsOf(ik.key)) |name| try names.append(e.scratch, e.session.interner.slice(name));
                        open = false;
                    };
                }
                try g.record(names.items, open);
            }
        }
        for (e.session.checked.plans) |*plan| {
            for (plan.nodes.items(.tag), 0..) |tag, ni| {
                if (tag != .record) continue;
                names.clearRetainingCapacity();
                for (SchemaGraph.fields(plan, @fromBackingInt(@intCast(ni)))) |field| try names.append(e.scratch, e.session.interner.slice(SchemaGraph.symbol(plan, field.name)));
                try g.record(names.items, false);
            }
        }
        return g;
    }

    /// §9, *Item 4, taken up*: every record field's short spelling, from the
    /// optimised trees of every module, in module order. A field keeps its
    /// text when the boundary pins it or when the build also writes it as a
    /// property that is not a field — one walk of every `member` and
    /// `property` node the module's statements still reach. Specialisation
    /// rewrites in place and leaves what it cut in the node array, where a
    /// read it removed would still pin a field (§9, *Field names are
    /// decided after specialisation*).
    fn assignFields(e: *Emitter, slots: []const ModuleSlot, todo: []const u32) !void {
        e.field_table = null;
        const boundary = &(e.boundary orelse return);
        const ObjectFields = struct { names: []const []const u8, open: bool };
        var object_fields: std.ArrayList(ObjectFields) = .empty;
        var uses: std.StringArrayHashMapUnmanaged(u32) = .empty;
        var plain: std.StringHashMapUnmanaged(void) = .empty;
        var stack: std.ArrayList(JsIr.Node.Index) = .empty;
        for (todo) |i| {
            const slot = &slots[i];
            const lowered = &(slot.lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            const ir = &lowered.ir;
            // Each node once: a fold may leave two parents sharing a child.
            var seen: std.DynamicBitSetUnmanaged = try .initEmpty(e.scratch, ir.nodes.len);
            stack.clearRetainingCapacity();
            try JsIr.pushOperandSlice(e.scratch, &stack, ir.extraSlice(ir.body, JsIr.Node.Index));
            while (JsIr.popOperand(&stack)) |node| {
                if (seen.isSet(node.int())) continue;
                seen.set(node.int());
                try Spec.pushChildren(e.scratch, ir, node, &stack);
                const d = ir.data(node);
                if (ir.tag(node) == .object) {
                    var spread = false;
                    var names: std.ArrayList([]const u8) = .empty;
                    for (ir.extraSlice(JsIr.inlineRange(d), JsIr.Node.Index)) |prop| {
                        if (ir.tag(prop) == .spread_property) spread = true;
                        if (ir.tag(prop) != .property) continue;
                        const name = ir.name(@fromBackingInt(@intCast(ir.data(prop).lhs)));
                        if (name.module == .none and name.isField()) try names.append(e.scratch, try e.scratch.dupe(u8, slot.overlay.slice(name.base)));
                    }
                    const key = ir.nodeKey(node);
                    const closed = if (e.rep_keys) |*r| key != .wild and key.int() < r.nodes.items.len and r.nodes.items[key.int()].kind == .record else false;
                    try object_fields.append(e.scratch, .{ .names = names.items, .open = spread and !closed });
                }
                const index: JsIr.NameIndex = switch (ir.tag(node)) {
                    .member => @fromBackingInt(@intCast(d.rhs)),
                    .property, .field_name => @fromBackingInt(@intCast(d.lhs)),
                    else => continue,
                };
                const n = ir.name(index);
                if (n.module != .none) continue;
                const text = slot.overlay.slice(n.base);
                if (n.isField()) {
                    const gop = try uses.getOrPut(e.scratch, text);
                    if (!gop.found_existing) {
                        gop.key_ptr.* = try e.scratch.dupe(u8, text);
                        gop.value_ptr.* = 0;
                    }
                    gop.value_ptr.* += 1;
                } else if (!plain.contains(text)) {
                    try plain.put(e.scratch, try e.scratch.dupe(u8, text), {});
                }
            }
        }
        const counts = try e.scratch.alloc(Fields.Count, uses.count());
        for (counts, uses.keys(), uses.values()) |*c, text, n| c.* = .{ .text = text, .uses = n };
        var conflicts = try e.fieldConflicts(counts);
        for (object_fields.items) |obj| try conflicts.record(obj.names, obj.open);
        var reserved: std.StringHashMapUnmanaged(void) = .empty;
        // Reserve the wire palette before assigning entry-local names. A
        // page-private field can never steal a wire spelling in this entry.
        if (e.wire_names) |wire| {
            var kept = wire.kept.keyIterator();
            while (kept.next()) |text| {
                try boundary.pinned.put(e.scratch, text.*, {});
                try reserved.put(e.scratch, text.*, {});
            }
            var names = wire.map.iterator();
            while (names.next()) |entry| {
                try boundary.pinned.put(e.scratch, entry.key_ptr.*, {});
                try reserved.put(e.scratch, entry.value_ptr.*, {});
            }
        }
        e.field_table = try Fields.assignReserved(e.scratch, counts, &boundary.pinned, &plain, &conflicts, &reserved);
        if (e.wire_names) |wire| {
            var names = wire.map.iterator();
            while (names.next()) |entry| {
                _ = e.field_table.?.kept.remove(entry.key_ptr.*);
                try e.field_table.?.map.put(e.scratch, entry.key_ptr.*, entry.value_ptr.*);
            }
        }
    }

    /// `browser-inline.md` §8.4, amended 2026-10-24: a route whose function
    /// is `Result.withDefault (Json.decodeValue x) old`, the run a shape run,
    /// holds its codec's shape in its row in place of the function, and the
    /// loader runs `validShape` of it as the function's body does. So the
    /// tail's call of the function is not followed — the function is reached
    /// only if something else names it — and the shape and `validShape` are
    /// roots.
    fn shapeRoutes(e: *Emitter, in: *Reach.Input, birs: []const *const Bir, tables: []const *const Dispatch) !void {
        if (e.writes == null) return;
        const sg = &(e.schema_graph orelse return);
        const runner = in.coreDeclNamed(.Schema, "validShape") orelse return;
        var cuts: std.ArrayList(Reach.Cut) = .empty;
        try cuts.appendSlice(e.scratch, in.cuts);
        var pinned: std.ArrayList(Reach.Node) = .empty;
        try pinned.appendSlice(e.scratch, in.pinned);
        var any = false;
        for (e.writes_calls) |*call| {
            const prog = &call.program;
            // Only a program whose routes are lowered as routes (`buildPlans`).
            if (!prog.recognised or commandsRun(prog)) continue;
            for (@constCast(prog.routes.rows)) |*row| {
                if (row.decode == Writes.none) continue;
                const fm: Graph.Index = @fromBackingInt(@intCast(row.fn_module));
                const sites = try SchemaValid.sites(e.scratch, e.graph(), in.interfaces, in.provenance, &e.session.interner, birs[row.fn_module], tables[row.fn_module], fm, sg, true);
                const k = sites.shapeCodecOfCall(row.decode) orelse continue;
                if (row.case_form and !caseRowFits(in, sg, birs[row.fn_module], fm, k, row)) continue;
                row.shape = k;
                // The row's constructors are built where the table is made,
                // not by the function, whose call is not followed: so they
                // are roots (`backend.md` §9, *A `case` arm on a
                // constructor nothing builds*).
                for (row.consts) |c| {
                    const v: Bir.Inst.Index = @fromBackingInt(c.value);
                    if (birs[row.fn_module].instTag(v) != .ext_ctor) continue;
                    const d = birs[row.fn_module].instData(v);
                    const index = in.provenance[d.lhs].ctorIndex(d.rhs) orelse continue;
                    try pinned.append(e.scratch, .{ .module = @fromBackingInt(@intCast(d.lhs)), .kind = .ctor, .index = index });
                }
                const callee = birs[row.module].instData(@fromBackingInt(row.call)).lhs;
                try cuts.append(e.scratch, .{ .module = @fromBackingInt(@intCast(row.module)), .lo = callee, .hi = callee });
                try pinned.append(e.scratch, Reach.schemaNode(sg.codecTarget(fm, k), .shape));
                any = true;
            }
        }
        if (!any) return;
        try pinned.append(e.scratch, runner);
        in.cuts = cuts.items;
        in.pinned = pinned.items;
    }

    /// `browser-inline.md` §8.4, amended 2026-10-24 (#946): a route whose
    /// function is `case Json.decodeValue x of Ok new → { … }; Err _ → old`
    /// holds its run's shape and its constants when the decoded record's
    /// fields are exactly those the record copies from `new`, and each
    /// constant is a literal or a nullary constructor of a `type`, not a
    /// schema's.
    fn caseRowFits(in: *const Reach.Input, sg: *const SchemaGraph, fb: *const Bir, fm: Graph.Index, k: u32, row: *const Writes.RouteRow) bool {
        const target = sg.codecTarget(fm, k);
        const def = sg.definition(fm, target.decl) orelse return false;
        const plan = sg.planOf(fm);
        if (SchemaGraph.tag(plan, def.root) != .record) return false;
        const fields = SchemaGraph.fields(plan, def.root);
        if (fields.len != row.copied.len) return false;
        for (fields) |f| {
            const name = @backingInt(SchemaGraph.symbol(plan, f.name));
            if (std.mem.indexOfScalar(u32, row.copied, name) == null) return false;
        }
        for (row.consts) |c| {
            const v: Bir.Inst.Index = @fromBackingInt(c.value);
            if (fb.instTag(v) != .ext_ctor) continue;
            if (SchemaCtor.of(fb, fm, in.interfaces, v) != null) return false;
            const d = fb.instData(v);
            if (d.lhs >= in.interfaces.len) return false;
            const ctors = in.interfaces[d.lhs].ctors;
            if (d.rhs >= ctors.len or ctors[d.rhs].arity != 0) return false;
        }
        return true;
    }

    /// §9's elimination: every module's edge lists, on the workers, then
    /// the walk from the build's roots. Once per build; a second walk reads
    /// the same lists (`walk`).
    fn eliminate(e: *Emitter, entry: ?Entry) !void {
        const token = e.session.profile.begin();
        defer e.session.profile.end(0, token, .eliminate, Profile.Event.no_file, 0);
        const count = e.graph().count();
        const birs = try e.scratch.alloc(*const Bir, count);
        const tables = try e.scratch.alloc(*const Dispatch, count);
        for (birs, tables, 0..) |*b, *d, i| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
            b.* = e.bir(m);
            d.* = e.dispatchOf(m);
        }
        // Entry roles are bidirectional boundary types: their constructors
        // may arrive from a peer even when this projection never builds one.
        var wire_types: std.ArrayList(Dispatch.TypeId) = .empty;
        for (e.worker_candidates) |descriptor| {
            const wire = descriptor.wire orelse continue;
            try wire_types.appendSlice(e.scratch, wire.types);
        }
        var in: Reach.Input = .{
            .entry_window = JsIntrinsic.entryWindow(e.options.platform.entry_host, e.options.library),
            .wire_types = wire_types.items,
            .graph = e.graph(),
            .store = &e.session.store,
            .birs = birs,
            .dispatch = tables,
            .interfaces = e.session.resolution.interfaces,
            .provenance = e.session.resolution.provenance,
            .types = &e.session.checked.types,
            .interner = &e.session.interner,
            .entry = if (entry) |at| .{ .module = at.module, .kind = .decl, .index = at.decl.int() } else null,
            .library = e.options.library,
            .release = e.options.release,
            .vocabulary = e.graph().markup.vocabulary,
            .extra_roots = e.extra_roots,
            .deferred = e.deferred,
            .plans = e.session.checked.plans,
            .test_hooks = e.options.test_hooks,
            .forwarding_foreigns = e.forwarding_foreigns,
            .cuts = e.cuts,
            .pinned = e.lift_roots,
            .channels = if (e.session.options.ownership_walk and e.session.enforce_ownership) e.session.checked.channels else &.{},
        };
        // What each lifted piece reaches (`browser-inline.md` §7).
        if (e.lifts.len != 0) {
            var builder: Reach.Builder = .init(in, e.scratch);
            const targets = try e.scratch.alloc([]const Reach.Target, e.lifts.len);
            for (e.lifts, targets) |p, *t| t.* = try builder.liftTargets(@fromBackingInt(@intCast(p.module)), p.decl, p.lo, p.inst);
            in.lift_targets = targets;
        }
        e.schema_graph = .{
            .graph = e.graph(),
            .plans = e.session.checked.plans,
            .birs = birs,
            .interfaces = e.session.resolution.interfaces,
            .provenance = e.session.resolution.provenance,
            .interner = &e.session.interner,
        };
        // A module the binary carries has its edge lists in the checked
        // core, under its module key and the two options they depend on
        // (`EdgePack`; `fast-compiler.md` §8, *The checked core, embedded*).
        const rows = try e.scratch.alloc(?[]const u8, count);
        const options: EdgePack.Options = .{ .release = e.options.release };
        var built_insts: usize = 0;
        for (rows, birs, 0..) |*row, b, i| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
            row.* = null;
            // No packed row holds `--test-hooks`: that build makes every
            // edge list afresh (`backend.md` §4, *`Js.testHooks` is the
            // build's test hooks*).
            // Embedded edge rows were made without a concrete entry realm.
            const realm_sensitive = JsIntrinsic.entryWindow(e.options.platform.entry_host, e.options.library) != null and JsIntrinsic.hasEntryWindow(e.graph(), e.session.resolution.interfaces, b, &e.session.interner);
            if (!realm_sensitive and !e.options.test_hooks and e.session.packCovers(e.graph().moduleFile(m)) and e.session.keys.isCacheable(m)) {
                row.* = e.session.pack.find(.edges, EdgePack.key(e.session.keys.of(m), options));
            }
            if (row.* == null) built_insts += b.insts.len;
        }
        // Shapes or workers, for the whole program (`schema.md` §6, *How a
        // program chooses between shapes and workers*): the count of shape
        // runs over the modules whose edges are built here, in module order,
        // serially, before any edge list is made, so it is input-derived
        // (CLAUDE.md rule 5).
        {
            var runs: usize = 0;
            for (rows, birs, 0..) |row, b, i| {
                if (row != null) continue;
                const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
                const s = try SchemaValid.sites(e.scratch, e.graph(), in.interfaces, in.provenance, &e.session.interner, b, tables[i], m, &e.schema_graph.?, true);
                runs += SchemaValid.shapeRunCount(s);
            }
            in.schema_shapes = e.options.schema_shapes orelse (runs >= SchemaValid.shape_threshold);
            if (in.schema_shapes) try e.shapeRoutes(&in, birs, tables);
        }
        // Every module's edges on the workers, each into its own slot and
        // its worker's `edges` arena — read from its row, or built — then
        // the walk here.
        const edges = try e.scratch.alloc(Reach.ModuleEdges, count);
        const read = try e.scratch.alloc(bool, count);
        const builders = try e.scratch.alloc(Reach.Builder, e.pool.workers.len);
        for (builders, e.pool.workers) |*b, *w| b.* = .init(in, w.edges.allocator());
        const all = try e.scratch.alloc(u32, count);
        for (all, 0..) |*slot, i| slot.* = @intCast(i);
        try e.pool.run(all, EdgeTask{ .edges = edges, .builders = builders, .rows = rows, .read = read, .in = in }, EdgeTask.build, e.wanted(built_insts, insts_per_edge_builder));
        const from_pack: u64 = @intCast(std.mem.count(bool, read, &.{true}));
        e.session.profile.addCounter(.edge_lists, count - from_pack);
        e.session.profile.addCounter(.edge_lists_embedded, from_pack);
        e.reach = in;
        e.edges = edges;
        e.edges_read = read;
        e.live = try Reach.walk(e.scratch, in, edges);
        e.session.profile.addCounter(.reach_walks, 1);
    }

    /// The walk again, from `extra_roots` as they are now, over the edge
    /// lists `eliminate` built. An edge list is a function of its module's
    /// `Bir` and dispatch table and of the build's options, and the roots
    /// are the walk's alone (`Reach.Builder` reads none of them), so a
    /// second walk from other roots has nothing to rebuild (§9,
    /// *Incrementality (M4) and chunking (§10)*; §15.1, *The runtime
    /// module*).
    fn walk(e: *Emitter) !void {
        const token = e.session.profile.begin();
        defer e.session.profile.end(0, token, .eliminate, Profile.Event.no_file, 0);
        var in = e.reach;
        in.extra_roots = e.extra_roots;
        e.live = try Reach.walk(e.scratch, in, e.edges);
        e.session.profile.addCounter(.reach_walks, 1);
    }

    /// Per module, whether the second lowering of a build with a runtime
    /// module (`emitModules`) may take the first's as it is (#608): true
    /// when every answer that lowering read is the same after the walk
    /// from the narrower roots, so that lowering it again would make the
    /// same tree.
    ///
    /// The first lowering ran against the coarse walk, `coarse`; the second
    /// would run against `e.live`, and against nothing else that moved:
    /// the boundary, the representation keys, the write-set pass and the
    /// specifiers are made once, before either. What a module's lowering
    /// reads of the walk is the funnel's questions (`Lowerer.ask`, `backend.md`
    /// §9, *The funnel*), and of those only these name another module:
    ///
    /// - its own six survivor sets (`decl`, `derived`, `twin`, `lift`,
    ///   `ctor`, `schema`), and what follows from them (`arm_dead`,
    ///   `probe`, the declarations `MarkupTree` builds);
    /// - whether another module's constructor is built, at each `ext_ctor`
    ///   a pattern names (`Lowerer.patternDead`);
    /// - whether a schema member of another module survived
    ///   (`Lowerer.liveSchema`);
    /// - whether a value of `core/Schema` survived
    ///   (`Lowerer.coreSchemaAlive`), which a module's compiled schema
    ///   workers read: `compiledClaim` can be alive under the coarse roots
    ///   and dead under the narrow ones, and a kept worker would then call
    ///   a value core no longer exports (#2168);
    /// - the shared validators (`SchemaShare`), when `reshareValidators`
    ///   decided them again.
    ///
    /// The debug wall's reads (`requireLive`) decide no byte. And a module
    /// that reads the facts of another's view pieces (`pieceWaves`) read
    /// what that module's first lowering wrote, so it is taken only when
    /// that one is. `-Demit-lower-reuse-cross-check` lowers every module
    /// taken again and compares.
    fn reusableLowerings(e: *Emitter, first: []const ModuleSlot, lowered: []const u32, coarse: *const Reach.Result, reshared: bool) ![]const bool {
        const keep = try e.scratch.alloc(bool, first.len);
        @memset(keep, false);
        if (reshared) return keep;
        for (0..first.len) |k| {
            const m: Graph.Index = @fromBackingInt(@intCast(k));
            if (!coarse.of(m).schemas.eql(e.live.of(m).schemas)) return keep;
        }
        const schema_core = e.graph().lookup(.core, InternPool.WellKnown.Schema.symbol());
        const core_moved = if (schema_core) |s| !coarse.of(s).decls.eql(e.live.of(s).decls) else false;
        for (lowered) |i| {
            if (first[i].lowered == null) continue;
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            if (!sameLive(coarse.of(m), e.live.of(m))) continue;
            if (core_moved and e.live.of(m).schemas.count() != 0) continue;
            const b = e.bir(m);
            const tags = b.insts.items(.tag);
            const data = b.insts.items(.data);
            const same_ctors = for (tags, data) |tag, d| {
                if (tag != .ext_ctor) continue;
                const other: Graph.Index = @fromBackingInt(@intCast(d.lhs));
                if (coarse.extCtor(other, d.rhs) != e.live.extCtor(other, d.rhs)) break false;
            } else true;
            keep[i] = same_ctors;
        }
        if (e.direct) |*d| {
            var changed = true;
            while (changed) {
                changed = false;
                for (d.view_pieces) |vp| {
                    const reader = d.programs[vp.program].module;
                    if (reader == vp.module or !keep[reader] or keep[vp.module]) continue;
                    keep[reader] = false;
                    changed = true;
                }
            }
        }
        return keep;
    }

    /// No walk is left to read the edge lists.
    fn dropEdges(e: *Emitter) void {
        e.edges = &.{};
        for (e.pool.workers) |*w| w.edges.reset(.free_all);
    }

    /// One module's reachability edges (`Reach.Builder.module`).
    const EdgeTask = struct {
        edges: []Reach.ModuleEdges,
        builders: []Reach.Builder,
        /// Per module, its row in the checked core, and whether the row was
        /// read: a row that cannot be used leaves the module to be built.
        rows: []const ?[]const u8,
        read: []bool,
        in: Reach.Input,

        fn build(t: EdgeTask, w: *Worker, i: u32) Allocator.Error!void {
            t.read[i] = false;
            if (t.rows[i]) |bytes| {
                if (try EdgePack.decode(w.edges.allocator(), bytes, t.in, @fromBackingInt(@intCast(i)))) |edges| {
                    t.edges[i] = edges;
                    t.read[i] = true;
                    return;
                }
            }
            t.edges[i] = try t.builders[w.tid].module(@fromBackingInt(@intCast(i)));
        }
    };

    // ---- backend.md §9: `--release` refuses `Debug` ----------------------

    /// One live declaration's reference to a `pub` value of `core/Debug`.
    /// Flat, and ordered by construction: modules in `Graph.Index` order,
    /// which is the file index (CLAUDE.md rule 5), then declarations in source
    /// order, then references in instruction order.
    const DebugSite = struct {
        file: SourceStore.Index,
        /// The reference itself where the instruction stream has one, and
        /// the referring declaration's name otherwise.
        token: u32,
        /// The referring module and declaration, for the message.
        module: []const u8,
        decl: []const u8,
        /// `log`, `toString` or `todo`.
        used: []const u8,
    };

    /// How many sites the message lists before it counts the rest. A program
    /// full of logs prints a diagnostic, not a wall.
    const max_debug_sites = 5;

    /// **A `--release` build that reaches `Debug` is refused** (§9's *The
    /// release optimiser*; the owner's decision, 2026-09-19, which is Elm's
    /// rule for `--optimize`).
    ///
    /// **The rule is reachability and nothing softer.** A `Debug` call in a
    /// declaration §9's walk drops — an unused helper — does not refuse the
    /// build, because the build does not ship it; reachability is the honest
    /// definition of "this build uses it" and it is already computed, so
    /// there is no second notion of use to disagree with the first. A
    /// development build is untouched.
    ///
    /// **Why it is refused rather than tolerated.** `Debug.toString` reads a
    /// value's runtime representation — field names, constructor tags —
    /// which is exactly the surface a release optimiser must be free to
    /// change: §9's *Item 4* had to carry "if `Debug` survives reachability,
    /// renaming is off for the build", and integer constructor tags
    /// (`fast-compiler.md` §9.5) want the same pin. And a `Debug.log` inside
    /// a binding nothing reads is dropped whole by item 1
    /// (`language.md` §6's *What an optimiser may assume*), which is the one
    /// place the two builds print different things. With the refusal, "a
    /// release build behaves exactly as the development build does" holds
    /// with no exception and no pinned set.
    ///
    /// **The sites.** The `Live` set says WHETHER, and the instruction
    /// stream says WHERE: an `ext_value` naming a `Debug` value inside a
    /// live declaration's contiguous range is a use site with a token of its
    /// own. `Edges.declEdges` — the shared walk §9 and `check/Cycles.zig`
    /// both read — is then consulted for the same declaration, so a
    /// reference through a leg the instruction scan cannot see (leg 3's
    /// dispatch targets) still refuses the build; it has no token, so that
    /// site falls back to the declaration's name.
    fn refuseDebug(e: *Emitter) !void {
        const debug = e.graph().lookup(.core, InternPool.WellKnown.Debug.symbol()) orelse return;
        if (debug.int() >= e.session.resolution.provenance.len) return;
        const debug_bir = e.bir(debug);
        const provenance = &e.session.resolution.provenance[debug.int()];

        // The fast path, and it is nearly every build: nothing of `Debug`
        // survived, so there is nothing to look for.
        var survived = false;
        for (0..debug_bir.decls.len) |i| {
            if (e.live.decl(debug, i)) survived = true;
        }
        if (!survived) return;

        var sites: std.ArrayList(DebugSite) = .empty;
        var stream: std.ArrayList(Edges.Edge) = .empty;
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
            if (m == debug) continue;
            const b = e.bir(m);
            const file = e.graph().moduleFile(m);
            const tags = b.insts.items(.tag);
            const data = b.insts.items(.data);
            const tokens = b.insts.items(.main_token);
            for (b.decls, 0..) |d, index| {
                if (d.kind != .value or !e.live.decl(m, index)) continue;
                const before = sites.items.len;
                const start = @min(d.inst_start.int(), b.insts.len);
                const end = @min(d.inst_end.int(), b.insts.len);
                for (tags[start..end], data[start..end], tokens[start..end]) |tag, payload, token| {
                    if (tag != .ext_value or payload.lhs != debug.int()) continue;
                    const target = provenance.valueDecl(payload.rhs) orelse continue;
                    try sites.append(e.scratch, e.debugSite(b, d, file, token, debug_bir, target.int()));
                }
                if (sites.items.len != before) continue;
                // Nothing in the instructions, so ask the shared walk: leg 3
                // is the only other way to name another module's value, and
                // it carries no token.
                stream.clearRetainingCapacity();
                try Edges.declEdges(&stream, e.scratch, b, e.dispatchOf(m), @intCast(index));
                for (stream.items) |edge| {
                    const ext = switch (edge) {
                        .ext => |x| x,
                        else => continue,
                    };
                    if (ext.module != debug) continue;
                    const target = provenance.valueDecl(ext.value) orelse continue;
                    try sites.append(e.scratch, e.debugSite(b, d, file, d.name_token, debug_bir, target.int()));
                    break;
                }
            }
        }
        if (sites.items.len == 0) return;

        // One diagnostic with a list, the shape `duplicate_main` set: two
        // locations in one message rather than two messages. The list is
        // `-` lines, which `checker.md` §8.4's wrap leaves alone.
        var list: std.ArrayList(u8) = .empty;
        for (sites.items[0..@min(sites.items.len, max_debug_sites)]) |site| {
            const at = e.tokenPosition(site.file, site.token);
            try list.print(e.scratch, "- `{s}:{d}:{d}` — `{s}.{s}` uses `Debug.{s}`\n", .{
                e.session.store.path(site.file),
                at.line,
                at.col,
                site.module,
                site.decl,
                site.used,
            });
        }
        if (sites.items.len > max_debug_sites) {
            try list.print(e.scratch, "- … and {d} more.\n", .{sites.items.len - max_debug_sites});
        }

        const first = sites.items[0];
        try e.report(
            .debug_in_release,
            first.file,
            first.token,
            \\This `--release` build reaches `Debug`.
            \\
            \\{s}
            \\`Debug` is for developing: `toString` reads a value's runtime representation,
            \\which a release build is free to change; a `Debug.log` in a binding nothing
            \\reads is dropped along with the binding; and `todo` crashes. A release build
            \\must behave exactly as the development build does, so it may not reach `Debug`
            \\at all. Remove the call, or build without `--release`.
        ,
            .{list.items},
        );
    }

    fn debugSite(
        e: *Emitter,
        b: *const Bir,
        d: Bir.Decl,
        file: SourceStore.Index,
        token: u32,
        debug_bir: *const Bir,
        target: usize,
    ) DebugSite {
        return .{
            .file = file,
            .token = token,
            .module = e.session.store.moduleName(file),
            .decl = e.session.interner.slice(b.symbol(d.name)),
            .used = e.session.interner.slice(debug_bir.symbol(debug_bir.decls[target].name)),
        };
    }

    /// The declaration a module exports as its entry point (§5): `main` of
    /// the build's entry module in an application build, and every root
    /// module's own `main` in a library one, where there is no single entry
    /// and a `main` is just another exported name.
    fn entryDeclOf(e: *Emitter, m: Graph.Index, entry: ?Entry) ?u32 {
        if (entry) |at| return if (at.module == m) at.decl.int() else null;
        if (!e.options.library) return null;
        if (e.session.store.package(e.graph().moduleFile(m)) != .app) return null;
        return Reach.mainOf(e.bir(m));
    }

    // ---- Emission ---------------------------------------------------------

    /// Lower and print every live module, on as many workers as the build
    /// has and the work can keep busy, and produce the files in module
    /// order.
    ///
    /// **The output is the serial walk's, byte for byte, at every
    /// `--jobs`** (CLAUDE.md rule 5). Each module is lowered into its own
    /// `ModuleSlot` through its own overlay on the session's pool
    /// (`InternPool.Overlay`), so no worker writes anything another reads;
    /// a name is printed from its text, never from a symbol id, so which
    /// pool held it does not reach a byte. Everything the modules share is
    /// decided serially, in module order, before or between the parallel
    /// steps: the specifier tables before, and under `--release` the
    /// whole-program names in between (`numberGlobals`).
    fn emitModules(e: *Emitter, entry: ?Entry) !void {
        const count = e.graph().count();
        // The output path of every module, so a specifier is a string join
        // and not a second walk.
        const paths = try e.scratch.alloc([]const u8, count);
        for (paths, 0..) |*slot, i| slot.* = try e.outputPath(@fromBackingInt(@intCast(@as(u32, @intCast(i)))));
        // Every module's specifier table, one per importer DEPTH: a specifier
        // depends on the target's path and on nothing of the importer but its
        // directory depth, so the modules at one depth share one table. One
        // table per module was count² strings in an arena nothing frees —
        // 8.7 % of a 100k-line build's cycles and half its page faults
        // (plans/perf-study-2026-09-27.md, item 1).
        var by_depth: std.ArrayList(?[]const []const u8) = .empty;
        // The build's markup lowering, with what every module's lowering of
        // its markup needs (`boundary.md` §9.4).
        const markup_output = try e.markupRuntimeOutputPath();
        const lowering: ?*const beni_markup.Lowering = if (e.options.platform.lowering) |name| findLowering(name) else null;
        const vocabulary: ?*const Interface = if (e.graph().markup.vocabulary) |v|
            (if (v.int() < e.session.resolution.interfaces.len) &e.session.resolution.interfaces[v.int()] else null)
        else
            null;
        // The write-set pass, for a lowering that compiles programs whole
        // (`boundary.md` §9.4.6, version 1.7): run once, before any module
        // is lowered, and read-only while they lower in parallel.
        if (lowering) |lw| if (lw.program != null) try e.buildDirect();

        // §11: where the output tree is, absolutely, for the source URLs.
        const maps: ?MapRoot = if (e.options.source_maps) try e.mapRoot() else null;
        e.map_root = maps;

        var slots: []ModuleSlot = &.{};
        var todo: std.ArrayList(u32) = .empty;
        var insts: usize = 0;
        var uses_runtime = false;
        var uses_sanitizer = false;
        var lowered_clean = true;
        // §9, *Item 4, taken up*: closed on the first, coarser elimination,
        // so a second lowering below reads the same answer — a superset of
        // what ships, which only ever keeps more names and more tags.
        try e.closeBoundary();
        // `--release`: the representation keys, made once from the checker's
        // artifacts and the boundary just closed, before any worker lowers.
        try e.buildRepKeys();
        // A build with a runtime module lowers a second time when what the
        // first lowering used of the module reaches less than the coarse
        // roots did (`backend.md` §15.1, *The runtime module*).
        var refined = false;
        // The first lowering only finds what the program uses of the
        // runtime module, which neither that module's own lowering nor
        // core's can tell: they are left to the second, which then always
        // runs. Lowering them twice was most of what a build of a page
        // cost beyond its own modules (research 70).
        var skipped = false;
        // The first lowering's slots, and per module whether the second
        // takes its lowering as it is (`reusableLowerings`, #608).
        var first_slots: []ModuleSlot = &.{};
        var reused: []const bool = &.{};
        while (true) {
            // What each worker needs of the shared arena is made here, first:
            // the arena is the calling thread's alone.
            slots = try e.scratch.alloc(ModuleSlot, count);
            @memset(slots, .{ .overlay = .init(&e.session.interner) });
            todo = .empty;
            insts = 0;
            var lower_insts: usize = 0;
            for (slots, 0..) |*slot, i| {
                const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
                // §5: a module with nothing reachable is not written at all,
                // and nothing imports it, because imports are use-driven and a
                // use is an edge.
                if (!e.live.of(m).any() or e.onlyPrimitivesLive(m)) continue;
                if (!refined and e.runtime_module != null and (m == e.runtime_module.? or e.graph().modulePackage(m) == .core)) {
                    skipped = true;
                    continue;
                }
                const source_path = e.session.store.path(e.graph().moduleFile(m));
                slot.specifiers = try specifierTable(e.scratch, &by_depth, paths, paths[i]);
                slot.sibling = try e.siblingSpecifier(source_path);
                slot.worker_descriptors = try e.descriptorsFor(m);
                slot.derived_runtime = try relativeSpecifier(e.scratch, paths[i], derived_runtime_path);
                if (e.options.sanitize_lists) slot.sanitize_runtime = try relativeSpecifier(e.scratch, paths[i], sanitize_runtime_path);
                if (maps) |root| try e.planMap(slot, root, paths[i], e.graph().moduleFile(m));
                // With no runtime file the module supplies every export, and
                // nothing is imported from the file's specifier.
                if (lowering != null and vocabulary != null and (markup_output != null or e.moduleIsRuntime())) slot.markup = .{
                    .lowering = lowering.?,
                    .vocabulary = vocabulary.?,
                    .runtime = if (markup_output) |o| try relativeSpecifier(e.scratch, paths[i], o) else "",
                    .build = .{ .release = e.options.release, .library = e.options.library, .fuzz = e.options.fuzz, .prerender = e.options.prerender.mode(), .address = e.options.address, .trusted_types = e.options.trusted_types },
                    .module = e.runtime_module,
                    .supplied = e.supplied,
                };
                try todo.append(e.scratch, @intCast(i));
                insts += e.bir(m).insts.len;
                if (i < reused.len and reused[i]) {
                    slot.adopt(&first_slots[i]);
                } else lower_insts += e.bir(m).insts.len;
            }
            // What the first lowering left in a slot the second did not
            // take: the module is lowered again, or not written.
            for (first_slots) |*slot| slot.deinit(e.gpa);
            first_slots = &.{};

            // The last write to the session's pool until every module is
            // lowered: from here on the workers only read it.
            try Lower.internFixedNames(e.gpa, &e.session.interner);
            // A first lowering that left a module out is followed by a
            // second: it has to tell the build what it uses of the runtime
            // module, and it prints nothing. The second lowers the modules
            // it left out and every module whose first lowering read an
            // answer the narrower walk changed; it takes the rest as they
            // are (`reusableLowerings`, #608).
            const context: Task = .{ .e = e, .slots = slots, .entry = entry, .lower_only = !refined and skipped };
            // `browser-inline.md` §8.4: a module that owns view pieces is
            // lowered before the program modules that read their facts —
            // in waves, each module one past every owner it reads, so a
            // program site never reads facts a worker is still writing.
            const waves = try e.pieceWaves();
            var wave: u32 = 0;
            while (wave <= waves.last) : (wave += 1) {
                var batch: std.ArrayList(u32) = .empty;
                for (todo.items) |i| if (waves.of[i] == wave) try batch.append(e.scratch, i);
                if (batch.items.len != 0) try e.pool.run(batch.items, context, Task.lower, e.wanted(lower_insts, insts_per_emitter));
            }
            e.countLowered(slots, todo.items);

            // What the lowerings report beyond their trees, in module order,
            // whatever order the workers finished in.
            uses_runtime = false;
            uses_sanitizer = false;
            lowered_clean = true;
            e.uses_markup_runtime = false;
            e.markup_exports.clearRetainingCapacity();
            e.start.clearRetainingCapacity();
            e.module_uses.clearRetainingCapacity();
            for (todo.items) |i| {
                const slot = &slots[i];
                if (slot.lowered) |*lowered| if (lowered.diagnostics.len != 0) {
                    lowered_clean = false;
                    continue;
                };
                uses_runtime = uses_runtime or slot.uses_runtime;
                uses_sanitizer = uses_sanitizer or slot.uses_sanitizer;
                e.uses_markup_runtime = e.uses_markup_runtime or slot.uses_markup_runtime;
                try e.markup_exports.appendSlice(e.scratch, slot.markup_exports);
                for (slot.markup_module_uses) |name| {
                    var known = false;
                    for (e.module_uses.items) |u| known = known or std.mem.eql(u8, u, name);
                    if (!known) try e.module_uses.append(e.scratch, try e.scratch.dupe(u8, name));
                }
                for (slot.start) |pair| try e.start.append(e.scratch, .{
                    .key = try e.scratch.dupe(u8, pair.key),
                    .value = try e.scratch.dupe(u8, pair.value),
                });
            }
            if (refined or e.runtime_module == null or !lowered_clean) break;
            refined = true;
            const precise = try e.withShareRoots(try e.withFuzzRoots(try e.preciseRuntimeRoots(entry)));
            if (sameNodes(precise, e.extra_roots) and !skipped) break;
            e.extra_roots = precise;
            const coarse = e.live;
            try e.walk();
            // The narrower roots may leave fewer worker sets alive, and then
            // fewer calls of a shared validator: decided again, so a helper
            // the count no longer pays for is not kept (`SchemaShare`).
            const reshared = try e.reshareValidators();
            if (reshared) {
                e.extra_roots = try e.withShareRoots(try e.withFuzzRoots(try e.preciseRuntimeRoots(entry)));
                try e.walk();
            }
            first_slots = slots;
            reused = try e.reusableLowerings(first_slots, todo.items, &coarse, reshared);
        }
        e.dropEdges();
        defer for (slots) |*slot| slot.deinit(e.gpa);
        // `--rep-keys` (hidden): what lowering keyed, before any pass
        // rewrites a node.
        if (e.options.rep_keys and lowered_clean) if (e.rep_keys) |*keys| try e.writeRepKeys(keys, slots, todo.items);
        const context: Task = .{ .e = e, .slots = slots, .entry = entry };

        var hoist: ?Hoist = null;
        if (e.options.release) {
            // §9's *Whole-program specialisation*: an application's modules,
            // all at once, before the per-module optimiser plans any.
            // Whether the build will be one file is asked first: a name of
            // one module may then be written in another (`Spec.nameIn`).
            // Specialisation only cuts what the hand-written files must
            // keep, so a build that is one file before it is one after.
            var one_scope = false;
            if (!e.options.library and lowered_clean) if (entry) |at| {
                one_scope = try e.planHoist(slots, todo.items, paths, at, uses_runtime, uses_sanitizer) != null;
                try e.specialise(slots, todo.items, at, one_scope);
            };
            // A library is a whole program too, but for its surface: what
            // the root package's modules export is called by code the
            // build does not see, so each such name escapes, and core and
            // the platform behind it are specialised to what the library's
            // own code makes of them (§9, *Whole-program specialisation*,
            // amended 2026-10-02).
            if (e.options.library and lowered_clean) try e.specialise(slots, todo.items, null, false);
            try e.pool.run(todo.items, context, Task.optimise, e.wanted(insts, insts_per_emitter));
            if (one_scope) try e.pruneOptimised(slots, todo.items);
            // §9's *One scope-hoisted file under `--release`*: an
            // application whose every hand-written file can join one scope
            // is written as one file, and its names are numbered in that
            // file's order. Anything else is the multi-file layout.
            if (!e.options.library and lowered_clean) if (entry) |at| {
                hoist = try e.planHoist(slots, todo.items, paths, at, uses_runtime, uses_sanitizer);
            };
            if (one_scope and hoist == null) @panic("a build that is one file before specialisation is one after it");
            if (hoist) |*h| {
                try e.numberHoisted(slots, h);
            } else {
                try e.numberGlobals(slots, todo.items);
                if (!e.options.library) try e.markImported(slots, todo.items, entry);
            }
            e.hoisted = hoist != null;
            if (lowered_clean) try e.markHandWritten(slots, todo.items);
            if (hoist) |*h| e.bare_blocked = try e.bareBlocked(h);
            try e.assignFields(slots, todo.items);
            // A hoisted build writes only the modules its one file holds:
            // a module nothing imports — `core/List` when every list
            // comparison went to `_derived` — is not in it, has no names
            // numbered, and is not printed.
            var printed: std.ArrayList(u32) = .empty;
            if (hoist) |*h| {
                for (h.order) |p| switch (p) {
                    .module => |i| try printed.append(e.scratch, i),
                    .file => {},
                };
                std.mem.sort(u32, printed.items, {}, std.sort.asc(u32));
            }
            const print_items = if (hoist != null) printed.items else todo.items;
            try e.pool.run(print_items, context, Task.print, e.wanted(insts, insts_per_emitter));
            for (print_items) |i| {
                if (slots[i].text != null) e.session.profile.addCounter(.modules_printed, 1);
            }
        }

        try checkLinks(e.scratch, slots, todo.items, paths);

        // Diagnostics and files in module order, whatever order the workers
        // finished in.
        for (todo.items) |i| {
            const slot = &slots[i];
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const file = e.graph().moduleFile(m);
            if (slot.lowered) |*lowered| if (lowered.diagnostics.len != 0) {
                for (lowered.diagnostics) |d| {
                    // A site of another module (`Lower.Item.region_module`):
                    // its file, and its whole expression.
                    const rm = d.region_module orelse m;
                    const tokens = e.bir(rm).insts.items(.main_token);
                    const token = d.token orelse if (d.region.int() < tokens.len) tokens[d.region.int()] else 0;
                    var end = d.end_token;
                    if (d.region_module != null and d.region.int() < tokens.len) {
                        const first, const last = try e.exprTokens(e.bir(rm), e.graph().moduleFile(rm), d.region.int());
                        if (last != first) end = last;
                        try e.diagnostics.append(e.gpa, .{ .code = d.code, .file = e.graph().moduleFile(rm), .token = first, .end_token = end, .message = d.message });
                        continue;
                    }
                    try e.diagnostics.append(e.gpa, .{ .code = d.code, .file = file, .token = token, .end_token = end, .message = d.message });
                }
                // The messages are the diagnostics' now.
                e.gpa.free(lowered.diagnostics);
                lowered.diagnostics = &.{};
                continue;
            };
            if (slot.rename_failure) |failure| try e.reportRenameFailure(&slot.lowered.?.ir, &slot.overlay, file, failure);
            if (slot.unbound_name) |name| try e.report(
                .internal,
                file,
                0,
                \\this development build names `{s}` where no enclosing scope declares it,
                \\which throws a `ReferenceError` when that code runs.
                \\
                \\Every binding a lowering evaluates is evaluated where everything it reads is
                \\bound (`docs/design/backend.md` §4, amended 2026-12-25). That is a compiler
                \\bug, not a mistake in this program. Please report it.
            ,
                .{name},
            );
            if (slot.missing_import) |miss| try e.report(
                .internal,
                file,
                0,
                \\this build's module imports `{s}` from `{s}`, which that module does not
                \\export, so the page fails to load.
                \\
                \\Every name a module imports from another one the build writes is one that
                \\module exports (`docs/design/backend.md` §2, amended 2026-12-26). That is a
                \\compiler bug, not a mistake in this program. Please report it.
            ,
                .{ miss.name, miss.from },
            );
            if (slot.undeclared_global) |name| try e.report(
                .internal,
                file,
                0,
                \\this build's module names `{s}`, which neither its top level declares nor an
                \\import binds, so that code throws a `ReferenceError` when it runs.
                \\
                \\Every module-qualified name a module mentions is declared at its top level or
                \\imported (`docs/design/backend.md` §2, amended 2026-12-26). That is a compiler
                \\bug, not a mistake in this program. Please report it.
            ,
                .{name},
            );
            // A hoisted module's bytes are a piece of the one file, joined
            // below; the slot keeps them until then.
            if (hoist != null) continue;
            const text = slot.text orelse continue;
            slot.text = null;
            try e.produceOwned(paths[i], text, e.session.store.path(file));
            if (slot.map) |map| {
                slot.map = null;
                try e.produceOwned(slot.map_file, map, e.session.store.path(file));
            }
        }
        if (hoist) |*h| {
            if (!e.hasErrors()) try e.linkHoisted(slots, h);
        } else if (uses_runtime) try e.emitDerivedRuntime();
        // Only a development build is sanitised, and it is never hoisted.
        // Core's siblings and `_derived.mjs` import it too, whatever the
        // modules do.
        if ((e.options.sanitize_lists or uses_sanitizer) and hoist == null) try e.produce(sanitize_runtime_path, sanitize_runtime_source, sanitize_runtime_path);
    }

    /// One module's way from `Bir` to bytes. Written by the one worker that
    /// took the module, read by the calling thread once every worker is done.
    const ModuleSlot = struct {
        worker_descriptors: []const WorkerEntry.Descriptor = &.{},
        specifiers: []const []const u8 = &.{},
        sibling: []const u8 = "",
        derived_runtime: []const u8 = "",
        /// `_core/_sanitize.mjs`, relative to this module's output file,
        /// under `--sanitize-lists`.
        sanitize_runtime: []const u8 = "",
        /// What the build's markup lowering needs of this module, when it
        /// has one (`boundary.md` §9.4).
        markup: ?Lower.Markup = null,
        /// The names this module's lowering invents, and the printer's way
        /// to spell every name.
        overlay: InternPool.Overlay,
        /// Kept past printing only under `--release`, and for a module whose
        /// lowering reported, whose diagnostics are read in module order.
        lowered: ?Lower.Result = null,
        /// Whether the module imports the derived-comparison engine, and
        /// the markup runtime.
        uses_runtime: bool = false,
        uses_markup_runtime: bool = false,
        /// Whether the module imports the list sanitiser.
        uses_sanitizer: bool = false,
        /// The markup runtime's exports it imports, by name, in the
        /// lowering worker's `kept` arena.
        markup_exports: []const []const u8 = &.{},
        /// The runtime exports it took from the runtime module instead,
        /// likewise (`Lower.Result.markup_module_uses`).
        markup_module_uses: []const []const u8 = &.{},
        /// The program start data its markup lowering contributed, in the
        /// lowering worker's `kept` arena.
        start: []const Lower.StartPair = &.{},
        /// `--release` only: §9 item 1's plan, and the whole-program names
        /// the module mentions in print order (`Rename.collectGlobals`),
        /// both in the lowering worker's `kept` arena.
        plan: Opt.Plan = .none,
        met: []const JsIr.NameIndex = &.{},
        /// `--release` only: `Lower.Result.unobserved`, in the worker's
        /// `kept` arena, which outlives the lowering's scratch.
        unobserved: []const JsIr.Node.Index = &.{},
        /// `--release` only: `Lower.Result`'s `effect_keep`,
        /// `pure_discards` and `mutable`, likewise.
        effect_keep: []const JsIr.Node.Index = &.{},
        pure_discards: []const JsIr.Node.Index = &.{},
        mutable: []const JsIr.NameIndex = &.{},
        /// Units this module spliced from its emit row, and units it lowered
        /// while the row was available (`Lower.Result`, `backend.md` §9,
        /// *What the counters say*). Kept here because a development build
        /// frees the lowering after printing; tallied in module order by
        /// `countLowered`.
        embedded_units: u32 = 0,
        lowered_units: u32 = 0,
        /// The module's bytes, gpa-owned until `produceOwned` takes them.
        text: ?[]u8 = null,
        rename_failure: ?Rename.Failure = null,
        /// A safety build's development module: the name of a reference
        /// that no enclosing scope declares (`developmentUnbound`).
        unbound_name: ?[]const u8 = null,
        /// What the module exports and what its `import`s of another written
        /// module take, each as a `module$base#tag` key (`recordLink`), in
        /// the printing worker's `kept` arena; null until it is printed.
        link: ?Link = null,
        /// `checkLinks`: a name the module imports from another written
        /// module that the other does not export.
        missing_import: ?struct { name: []const u8, from: []const u8 } = null,
        /// A safety build's `recordLink`, of a development module: a
        /// module-qualified name the module mentions that neither its top
        /// level declares nor an import binds.
        undeclared_global: ?[]const u8 = null,
        /// §11, in a build with maps: the map's path in the output tree
        /// (empty for no map), the line that names it at the end of the
        /// module, and the source's URL relative to it. Scratch-owned.
        map_file: []const u8 = "",
        map_footer: []const u8 = "",
        source_url: []const u8 = "",
        /// The map's bytes, gpa-owned until `produceOwned` takes them.
        map: ?[]u8 = null,
        /// A hoisted build with maps (§11.2, *The join*): the module's marks
        /// and the text of its `names`, kept until the one file is joined.
        /// In the printing worker's `kept` arena.
        marks: []const SourceMap.Mapping = &.{},
        mark_names: []const []const u8 = &.{},
        /// The module's `JsIr.far`, for the rows `marks` name: the IR is
        /// gone when the one file is linked.
        mark_far: []const JsIr.FarPos = &.{},
        /// The lowering is the first lowering's, taken as it is (#608):
        /// `Task.lower` does not lower the module again.
        adopted: bool = false,
        /// A development build's first lowering, kept for the second to
        /// print (`Lower.Result`'s `units`, `head_len` and `tail_len`), in
        /// the lowering worker's `kept` arena.
        units: []const Lower.Unit = &.{},
        head_len: u32 = 0,
        tail_len: u32 = 0,

        /// Take what `from`, a slot of the first lowering, holds of the
        /// module's lowering, leaving it nothing to free. The rest of
        /// `slot` is planned anew, from the same inputs.
        fn adopt(slot: *ModuleSlot, from: *ModuleSlot) void {
            slot.overlay = from.overlay;
            slot.lowered = from.lowered;
            slot.uses_runtime = from.uses_runtime;
            slot.uses_sanitizer = from.uses_sanitizer;
            slot.uses_markup_runtime = from.uses_markup_runtime;
            slot.markup_exports = from.markup_exports;
            slot.markup_module_uses = from.markup_module_uses;
            slot.start = from.start;
            slot.unobserved = from.unobserved;
            slot.effect_keep = from.effect_keep;
            slot.pure_discards = from.pure_discards;
            slot.mutable = from.mutable;
            slot.units = from.units;
            slot.head_len = from.head_len;
            slot.tail_len = from.tail_len;
            slot.adopted = true;
            from.lowered = null;
            from.overlay = .init(from.overlay.global);
        }

        fn deinit(slot: *ModuleSlot, gpa: Allocator) void {
            if (slot.lowered) |*lowered| lowered.deinit(gpa);
            if (slot.text) |text| gpa.free(text);
            if (slot.map) |map| gpa.free(map);
            slot.overlay.deinit(gpa);
            slot.* = undefined;
        }
    };

    /// Per module, the wave it is lowered in (`emitModules`): one past the
    /// latest wave of a module whose view pieces it reads, 0 for the rest.
    fn pieceWaves(e: *Emitter) !struct { of: []u32, last: u32 } {
        const of = try e.scratch.alloc(u32, e.graph().count());
        @memset(of, 0);
        const d = e.direct orelse return .{ .of = of, .last = 0 };
        if (d.view_pieces.len == 0) return .{ .of = of, .last = 0 };
        var last: u32 = 0;
        // Modules form a DAG of imports, and a program module imports the
        // owner of every piece it reads: as many rounds as there are modules
        // settle it.
        var changed = true;
        var rounds: usize = 0;
        while (changed and rounds <= of.len) : (rounds += 1) {
            changed = false;
            for (d.view_pieces) |vp| {
                const reader = d.programs[vp.program].module;
                if (reader == vp.module) continue;
                if (of[reader] <= of[vp.module]) {
                    of[reader] = of[vp.module] + 1;
                    last = @max(last, of[reader]);
                    changed = true;
                }
            }
        }
        return .{ .of = of, .last = last };
    }

    /// `modules_lowered` and `modules_printed` for one round of `Task.lower`:
    /// a development build prints in the same round.
    /// A module whose first lowering the second took (`ModuleSlot.adopted`)
    /// is not lowered again, and is not counted again (#608).
    fn countLowered(e: *Emitter, slots: []const ModuleSlot, todo: []const u32) void {
        var embedded: u64 = 0;
        var lowered: u64 = 0;
        for (todo) |i| {
            if (!slots[i].adopted) {
                e.session.profile.addCounter(.modules_lowered, 1);
                embedded += slots[i].embedded_units;
                lowered += slots[i].lowered_units;
            }
            if (slots[i].text != null) e.session.profile.addCounter(.modules_printed, 1);
        }
        e.session.profile.addCounter(.emit_units_embedded, embedded);
        e.session.profile.addCounter(.emit_units_lowered, lowered);
    }

    /// One unit spliced from an emit row (`backend.md` §9, *The join*): its
    /// text and marks are the row's; its name identities are numbered into
    /// the module's one map here, in the order printing the unit would have
    /// numbered them (the marks' order, then any identity only the row's
    /// `introduced` list names).
    fn cachedPiece(context: *Print.Context, lowered: *const Lower.Result, at: u32, scratch: Allocator) Allocator.Error!Join.Piece {
        const row = lowered.row.?;
        const unit = row.units[at];
        // Number the names in the order the unit prints them. A source map
        // mark names the declaration whose name the printer gave, so the
        // mark order is the first-occurrence order the uncached module
        // numbers in; `introduced` is the same list (Context's name delta),
        // and the second loop catches a name that has no mark this build
        // prints. Numbering `introduced` first would put a name whose
        // canonical first unit is dead behind one whose first unit is still
        // here, and the map's `names` array would not be byte-identical.
        const marks = try scratch.alloc(SourceMap.Mapping, unit.marks.len);
        for (marks, unit.marks) |*mark, encoded| {
            mark.* = .{
                .generated = encoded.generated,
                .source = encoded.source,
                .name = if (encoded.name == EmitPack.no_name)
                    SourceMap.Mapping.no_name
                else
                    try context.numberName(lowered.row_names[encoded.name]),
            };
        }
        for (unit.introduced) |ident| _ = try context.numberName(lowered.row_names[ident]);
        return .{ .text = row.text[unit.start..][0..unit.len], .mappings = marks };
    }

    /// What a worker runs per module.
    const Task = struct {
        e: *Emitter,
        slots: []ModuleSlot,
        entry: ?Entry,
        /// A first lowering that a second will follow (`emitModules`): what
        /// the module uses of the runtime module is all it is for, so it
        /// stops there, and nothing of it is printed.
        lower_only: bool = false,

        /// `Bir` → `JsIr`, and in a development build straight on to the
        /// bytes. Under `--release`, the plan and the module's whole-program
        /// names instead: its bytes wait for `numberGlobals`.
        fn lower(t: Task, w: *Worker, i: u32) Allocator.Error!void {
            const e = t.e;
            const slot = &t.slots[i];
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const file = e.graph().moduleFile(m);
            // The first lowering's, taken as it is: under `--release` there
            // is nothing left to do here, and a development build prints it.
            if (slot.adopted) {
                if (emit_options.lower_reuse_cross_check and std.debug.runtime_safety) try t.crossCheck(w, i);
                if (e.options.release) return;
            }
            const token = e.session.profile.begin();
            defer e.session.profile.end(w.tid, token, .emit_module, file.int(), 0);
            const scratch = w.module.allocator();
            if (slot.adopted) {
                const first = &slot.lowered.?;
                return t.printDevelopment(w, i, first, slot.units, slot.head_len, slot.tail_len, slot.unobserved);
            }
            slot.lowered = try t.lowerModule(scratch, i, &slot.overlay, true);
            const lowered = &slot.lowered.?;
            if (lowered.diagnostics.len != 0) return;
            slot.embedded_units = lowered.embedded_units;
            slot.lowered_units = lowered.lowered_units;
            slot.uses_runtime = lowered.uses_runtime;
            slot.uses_sanitizer = lowered.uses_sanitizer;
            slot.uses_markup_runtime = lowered.uses_markup_runtime;
            const exports = try w.kept.allocator().alloc([]const u8, lowered.markup_exports.len);
            for (exports, lowered.markup_exports) |*to, name| to.* = try w.kept.allocator().dupe(u8, name);
            slot.markup_exports = exports;
            const module_uses = try w.kept.allocator().alloc([]const u8, lowered.markup_module_uses.len);
            for (module_uses, lowered.markup_module_uses) |*to, name| to.* = try w.kept.allocator().dupe(u8, name);
            slot.markup_module_uses = module_uses;
            // Read in module order once every module is lowered; the
            // lowering's own copy goes with its tree.
            const start = try w.kept.allocator().alloc(Lower.StartPair, lowered.start.len);
            for (start, lowered.start) |*to, pair| to.* = .{
                .key = try w.kept.allocator().dupe(u8, pair.key),
                .value = try w.kept.allocator().dupe(u8, pair.value),
            };
            slot.start = start;
            const kept = w.kept.allocator();
            if (!e.options.release) {
                // A first lowering a second follows prints nothing: the
                // second prints this one if it takes it (#608).
                if (t.lower_only) {
                    slot.units = try kept.dupe(Lower.Unit, lowered.units);
                    slot.head_len = lowered.head_len;
                    slot.tail_len = lowered.tail_len;
                    slot.unobserved = try kept.dupe(JsIr.Node.Index, lowered.unobserved);
                    // The counters were set above, from this lowering; the
                    // second round counts an adopted slot once (its first
                    // lowering), not again (`countLowered`).
                    return;
                }
                return t.printDevelopment(w, i, lowered, lowered.units, lowered.head_len, lowered.tail_len, lowered.unobserved);
            }
            // What the release optimiser needs of the lowering, kept past
            // this item's scratch: whole-program specialisation runs first,
            // on every module at once (§9, *Whole-program specialisation*),
            // and `optimise` after it.
            slot.effect_keep = try kept.dupe(JsIr.Node.Index, lowered.effect_keep);
            slot.pure_discards = try kept.dupe(JsIr.Node.Index, lowered.pure_discards);
            slot.mutable = try kept.dupe(JsIr.NameIndex, lowered.mutable);
            slot.unobserved = try kept.dupe(JsIr.Node.Index, lowered.unobserved);
        }

        /// `-Demit-lower-reuse-cross-check` (#608): module `i`'s lowering,
        /// which the build took from its first lowering, made again from
        /// the build as it is now, and the build stopped if the two differ.
        /// What `reusableLowerings` claims, checked on every module it
        /// claims it for.
        fn crossCheck(t: Task, w: *Worker, i: u32) Allocator.Error!void {
            const e = t.e;
            const slot = &t.slots[i];
            const scratch = w.module.allocator();
            var overlay: InternPool.Overlay = .init(&e.session.interner);
            defer overlay.deinit(e.gpa);
            var again = try t.lowerModule(scratch, i, &overlay, false);
            defer again.deinit(e.gpa);
            const kept = &slot.lowered.?;
            const same = again.diagnostics.len == 0 and kept.diagnostics.len == 0 and
                sameIr(&kept.ir, &slot.overlay, &again.ir, &overlay) and
                again.uses_runtime == slot.uses_runtime and
                again.uses_sanitizer == slot.uses_sanitizer and
                again.uses_markup_runtime == slot.uses_markup_runtime and
                sameStrings(again.markup_exports, slot.markup_exports) and
                sameStrings(again.markup_module_uses, slot.markup_module_uses) and
                sameStart(again.start, slot.start) and
                std.mem.eql(JsIr.Node.Index, again.unobserved, slot.unobserved) and
                (!e.options.release or (std.mem.eql(JsIr.Node.Index, again.effect_keep, slot.effect_keep) and
                    std.mem.eql(JsIr.Node.Index, again.pure_discards, slot.pure_discards) and
                    std.mem.eql(JsIr.NameIndex, again.mutable, slot.mutable))) and
                (e.options.release or (again.head_len == slot.head_len and again.tail_len == slot.tail_len and
                    std.mem.eql(u8, std.mem.sliceAsBytes(again.units), std.mem.sliceAsBytes(slot.units))));
            if (!same) std.debug.panic("#608: the first lowering of `{s}` that the build kept differs from a lowering made now", .{
                e.session.store.path(e.graph().moduleFile(@fromBackingInt(@intCast(i)))),
            });
        }

        /// `Bir` → `JsIr` for module `i`, into `overlay`. `read_rows` is
        /// false for a lowering made only to compare with the one the build
        /// took (`crossCheck`): it must have the same fresh units.
        fn lowerModule(t: Task, scratch: Allocator, i: u32, overlay: *InternPool.Overlay, read_rows: bool) Allocator.Error!Lower.Result {
            const e = t.e;
            const slot = &t.slots[i];
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const file = e.graph().moduleFile(m);
            // A development build reads the row the binary carries for this
            // module, if it has one (`backend.md` §9, *The join*). A
            // release build reads no row: its bytes come from the release
            // optimiser, not from development text.
            var event_constructors: std.ArrayList(u32) = .empty;
            if (e.worker_events != null and e.worker_kind != .none) {
                const range = e.session.entry_plan.kinds.get(@backingInt(e.worker_kind)).constructors;
                for (range.start..range.start + range.len) |ci| {
                    const ctor = e.session.entry_plan.constructors.get(ci);
                    if (ctor.value.module == m) try event_constructors.append(scratch, ctor.value.decl);
                }
            }
            var reuse: ?*const EmitPack.Row = null;
            // Walk 1 is untouched (`lower_only`): its one purpose is what
            // the module uses of the runtime module, and it prints nothing.
            // The cross-check (`crossCheck`) lowers a module again only to
            // compare trees, so it reads no row either: its units are fresh
            // and must compare with the first lowering's.
            // A guarded module must be lowered for this entry, not from the unknown-realm pack.
            // Under the sanitiser a module's `Js.same` is its trap, which no pack row holds.
            // A run that enforces record demands lowers with its record facts,
            // which no row holds: the maker writes rows only from a run that
            // does not (`core_pack_main`), and a module's key no longer names
            // the setting (kernel §7.1 rule 2, amended 2026-12-23).
            const realm_sensitive = JsIntrinsic.entryWindow(e.options.platform.entry_host, e.options.library) != null and JsIntrinsic.hasEntryWindow(e.graph(), e.session.resolution.interfaces, e.bir(m), &e.session.interner);
            if (!realm_sensitive and !e.options.sanitize_lists and !e.session.enforce_records and read_rows and event_constructors.items.len == 0 and e.worker_wire_direct_module != m and e.workerHostModule() != m and (e.workerHostClient()) != m and !t.lower_only and !e.options.release and !e.options.test_hooks and e.session.packCovers(file) and e.session.keys.isCacheable(m)) {
                const key = EmitPack.key(e.session.keys.of(m), .{});
                if (e.session.pack.find(.emit, key)) |bytes| {
                    if (try EmitPack.decode(scratch, bytes)) |decoded| {
                        const row = try scratch.create(EmitPack.Row);
                        row.* = decoded;
                        reuse = row;
                    }
                }
            }
            return Lower.lower(e.gpa, scratch, overlay, .{
                .entry_window = JsIntrinsic.entryWindow(e.options.platform.entry_host, e.options.library),
                .encode_worker_private = e.privateWorkerModule(m),
                .worker_events = e.worker_events,
                .worker_event_constructors = event_constructors.items,
                .bir = e.bir(m),
                .worker_host = e.workerHostModule() == m,
                .worker_host_client = (e.workerHostClient()) == m,
                .worker_kinds = e.options.platform.entry_kinds,
                .worker_wire = &e.session.checked.type_keys[m.int()].wire,
                .worker_wire_direct_calls = if (e.worker_wire_direct_module == m) e.worker_wire_direct_calls else &.{},
                .worker_descriptors = slot.worker_descriptors,
                .worker_definition = if (t.entry != null and t.entry.?.module == m) t.entry.?.decl.int() else null,
                .birs = e.reach.birs,
                .provenance = e.session.resolution.provenance,
                .token_starts = e.session.artifacts.spans(file).starts,
                .token_tags = if (e.options.sanitize_lists) e.session.artifacts.spans(file).tags else &.{},
                .module = m,
                .graph = e.graph(),
                .interfaces = e.session.resolution.interfaces,
                .dispatch = e.dispatchOf(m),
                .dispatches = e.session.checked.dispatch,
                // The checker's channel (`own/Hoists.zig`): the list writes the checker
                // accepted, in a build that enforces, for the sanitiser.
                .list_writes = if (e.session.options.ownership_walk and e.session.enforce_ownership and m.int() < e.session.checked.channels.len)
                    &e.session.checked.channels[m.int()]
                else
                    null,
                .callers_checked = e.callers_checked,
                .types = &e.session.checked.types,
                .specifiers = slot.specifiers,
                .sibling = slot.sibling,
                .entry_decl = e.entryDeclOf(m, t.entry),
                .public_roots = e.options.library and e.session.store.package(file) == .app,
                .live = &e.live,
                .derived_runtime = slot.derived_runtime,
                .markup = slot.markup,
                .direct = if (e.direct) |*d| d else null,
                .inline_once = e.options.release,
                .unit_results = e.options.release,
                .development = !e.options.release,
                .test_hooks = e.options.test_hooks,
                .sanitize_records = e.options.sanitize_records,
                .sanitize_lists = e.options.sanitize_lists,
                .identity_trap = e.options.sanitize_lists,
                .records_checked = e.session.options.ownership_walk and (e.options.sanitize_lists or (e.session.enforce_records)),
                .records_checked_plain = e.session.enforce_records and !e.options.sanitize_lists,
                .records_clean = e.recordsInPlaceChecked(m.int()),
                .checked_record_calls = if (e.session.enforce_records and !e.options.sanitize_lists and m.int() < e.session.checked.record_calls.len) e.session.checked.record_calls[m.int()] else &.{},
                .checked_reads = if (e.session.options.ownership_walk and e.session.enforce_ownership and m.int() < e.session.checked.hoist_reads.len) e.session.checked.hoist_reads[m.int()] else &.{},
                .sanitize_runtime = slot.sanitize_runtime,
                .clean_modules = e.clean_modules,
                .boundary = if (e.boundary) |*b| b else null,
                .schemas = if (e.schema_graph) |*g| g else null,
                .schema_shapes = e.reach.schema_shapes and m.int() < e.edges_read.len and !e.edges_read[m.int()],
                .core_private = e.core_private,
                .debug = if (e.debug_context) |*cx| cx else null,
                .rep_keys = if (e.rep_keys) |*k| k else null,
                .reuse = reuse,
            }) catch |err| switch (err) {
                // No recorder is set here, so no ask can overflow one
                // (`Funnel.Recorder`); the pack maker, the only caller that
                // records, reads this error and fails its build.
                error.UnitRecordOverflow => unreachable,
                else => |other| return other,
            };
        }

        /// A development build's bytes and map of module `i`, from its
        /// lowering, and then the lowering freed: the bytes are what is
        /// left of the module.
        fn printDevelopment(
            t: Task,
            w: *Worker,
            i: u32,
            lowered: *Lower.Result,
            units: []const Lower.Unit,
            head_len: u32,
            tail_len: u32,
            unobserved: []const JsIr.Node.Index,
        ) Allocator.Error!void {
            const e = t.e;
            const slot = &t.slots[i];
            const file = e.graph().moduleFile(@fromBackingInt(@intCast(i)));
            const scratch = w.module.allocator();
            const names: Print.Names = .fromOverlay(&slot.overlay);
            const mapped = slot.map_file.len != 0;
            // The module is printed in its pieces — the head, the units
            // the walk kept, the tail — and joined (`backend.md` §9, *The
            // join*): one walk's bytes, one `SourceMap.write`.
            var context = try Print.Context.init(scratch, &lowered.ir, names, unobserved, mapped);
            var pieces: std.ArrayList(Join.Piece) = .empty;
            try pieces.ensureTotalCapacity(scratch, units.len + 2);
            pieces.appendAssumeCapacity(try context.printRange(0, head_len));
            for (units) |unit| {
                // A unit the plan took whole is the row's bytes and marks;
                // every other one is printed from this lowering.
                if (unit.row) |at| {
                    pieces.appendAssumeCapacity(try cachedPiece(&context, lowered, at, scratch));
                } else {
                    pieces.appendAssumeCapacity(try context.printRange(unit.start, unit.end));
                }
            }
            const body = context.bodyLen();
            pieces.appendAssumeCapacity(try context.printRange(body - tail_len, body));
            // A safety build asks of what this lowering printed what
            // `--release` asks of every build: that each reference names a
            // local some enclosing scope declares (`browser-inline.md` §8.2
            // and `backend.md` §4, amended 2026-12-25, *Every binding
            // evaluated once, its reads bound*). A unit taken from a row was
            // asked when it was made.
            if (std.debug.runtime_safety) {
                var ranges: std.ArrayList([2]u32) = .empty;
                try ranges.append(scratch, .{ 0, head_len });
                for (units) |unit| if (unit.row == null) try ranges.append(scratch, .{ unit.start, unit.end });
                try ranges.append(scratch, .{ body - tail_len, body });
                if (try developmentUnbound(scratch, &lowered.ir, ranges.items)) |failure| {
                    slot.unbound_name = if (failure.name.unwrap()) |n| try w.kept.allocator().dupe(u8, slot.overlay.slice(lowered.ir.names[n].base)) else "a name";
                }
            }
            const joined = try Join.join(e.gpa, scratch, pieces.items, slot.map_footer);
            slot.text = joined.text;
            // §11: the map, from the bytes just printed and the marks
            // the printer recorded on the way.
            if (mapped) {
                const store = &e.session.store;
                slot.map = try SourceMap.write(e.gpa, scratch, .{
                    .file = std.fs.path.basenamePosix(slot.map_file[0 .. slot.map_file.len - ".map".len]),
                    .source_url = slot.source_url,
                    .source = store.bytes(file),
                    .line_starts = store.lineStarts(file),
                    .generated = slot.text.?,
                    .mappings = joined.mappings,
                    .names = context.names_out.items,
                    .name_text = names.forMap(),
                });
            }
            const whole = for (units) |unit| {
                if (unit.row != null) break false;
            } else true;
            try recordLink(w.kept.allocator(), slot, &lowered.ir, &slot.plan, whole);
            // Nothing after this reads the tree or the overlay: the bytes
            // are what is left of the module.
            lowered.deinit(e.gpa);
            slot.lowered = null;
            slot.overlay.deinit(e.gpa);
            slot.overlay = .init(&e.session.interner);
        }

        /// `--release`: §9's release optimiser, between `Lower.lower` and
        /// `Print.print` — item 1 plans, item 2 names, the printer spends
        /// both.
        fn optimise(t: Task, w: *Worker, i: u32) Allocator.Error!void {
            const e = t.e;
            const slot = &t.slots[i];
            const lowered = &(slot.lowered orelse return);
            if (lowered.diagnostics.len != 0) return;
            const scratch = w.module.allocator();
            try Spec.peephole(scratch, &lowered.ir);
            const plan = try Opt.runKeeping(scratch, &lowered.ir, slot.effect_keep, slot.pure_discards, slot.mutable);
            const kept = w.kept.allocator();
            slot.plan = .{
                .dropped = try kept.dupe(u32, plan.dropped),
                .inlined = try kept.dupe(JsIr.Node.OptionalIndex, plan.inlined),
                .repeated = try kept.dupe(u32, plan.repeated),
            };
            slot.met = try kept.dupe(JsIr.NameIndex, try Rename.collectGlobals(scratch, &lowered.ir, &slot.plan));
            _ = e;
        }

        /// `--release`'s second step: short names and compact bytes, once
        /// every whole-program name has its ordinal.
        fn print(t: Task, w: *Worker, i: u32) Allocator.Error!void {
            const e = t.e;
            const slot = &t.slots[i];
            const token = e.session.profile.begin();
            defer e.session.profile.end(w.tid, token, .emit_module, e.graph().moduleFile(@fromBackingInt(@intCast(i))).int(), 0);
            const lowered = &(slot.lowered orelse return);
            if (lowered.diagnostics.len != 0) return;
            try recordLink(w.kept.allocator(), slot, &lowered.ir, &slot.plan, false);
            const scratch = w.module.allocator();
            var renamer = try Rename.begin(scratch, &lowered.ir, &e.globals);
            const names: Print.Names = .fromOverlay(&slot.overlay);
            // §11.2: the marks of a module with a map. A hoisted module's
            // bytes are a piece of the one file, which has the comment line
            // and the map; the join rebases these marks into it.
            var marks: SourceMap.Marks = .init(scratch);
            const mapped = slot.map_file.len != 0;
            slot.text = try Print.print(e.gpa, scratch, &lowered.ir, names, .{
                .plan = &slot.plan,
                .unobserved = slot.unobserved,
                .rename = &renamer,
                .compact = true,
                .artifact_path = if (e.worker_entries.len != 0) try std.fmt.allocPrint(scratch, "{s}{s}", .{ e.output_prefix, if (e.hoisted) e.options.platform.entry else try e.outputPath(@fromBackingInt(@intCast(i))) }) else "",
                .imported = if (e.options.library or e.hoisted) null else &e.imported,
                .hand_written = &e.hand_written,
                .hoisted = e.hoisted,
                .bare_globals = true,
                .bare_blocked = e.bare_blocked,
                .page = e.options.platform.page,
                .realm = e.options.platform.entry_host,
                .fields = if (e.field_table) |*table| table else null,
                .marks = if (mapped) &marks else null,
                .footer = if (mapped and !e.hoisted) slot.map_footer else "",
            });
            slot.rename_failure = renamer.failure;
            if (!mapped) return;
            const file = e.graph().moduleFile(@fromBackingInt(@intCast(i)));
            if (e.hoisted) {
                const kept = w.kept.allocator();
                slot.marks = try kept.dupe(SourceMap.Mapping, marks.list.items);
                const texts = try kept.alloc([]const u8, marks.names.items.len);
                for (texts, marks.names.items) |*text, symbol| text.* = try kept.dupe(u8, names.text(symbol));
                slot.mark_names = texts;
                slot.mark_far = try kept.dupe(JsIr.FarPos, lowered.ir.far);
                return;
            }
            const store = &e.session.store;
            // §11.2, *Deferred* item 2 (amended 2026-11-04): a body copied
            // from another module maps to that module's source, one more
            // entry of the map's `sources` after the module's own.
            var others: std.ArrayList(SourceMap.Source) = .empty;
            var far_sources: FarSources = .{ .alloc = scratch, .sources = &others, .base = 1, .of = try scratch.alloc(u32, e.graph().count()), .map_file = slot.map_file };
            @memset(far_sources.of, SourceMap.Stretch.unmapped);
            far_sources.of[i] = 0;
            const far = try e.farRows(&far_sources, lowered.ir.far, marks.list.items);
            slot.map = try SourceMap.write(e.gpa, scratch, .{
                .file = std.fs.path.basenamePosix(slot.map_file[0 .. slot.map_file.len - ".map".len]),
                .source_url = slot.source_url,
                .source = store.bytes(file),
                .line_starts = store.lineStarts(file),
                .generated = slot.text.?,
                .mappings = marks.list.items,
                .names = marks.names.items,
                .name_text = names.forMap(),
                .end_line = true,
                .others = others.items,
                .far = far,
            });
        }
    };

    /// `backend.md` §9, *Whole-program specialisation*: every lowered module
    /// of an application, rewritten to what the program's own calls make of
    /// it (`Spec`). On the calling thread, in module order: the facts are
    /// whole-program. A whole-program name is identified by its text, so each
    /// is moved into the session's pool first, as `numberModule` does.
    fn specialise(e: *Emitter, slots: []ModuleSlot, todo: []const u32, entry_or_library: ?Entry, one_scope: bool) !void {
        // Worker target paths remain symbolic until final artifact printing (#1627).
        const token = e.session.profile.begin();
        defer e.session.profile.end(0, token, .specialise, 0, 0);
        var ids: std.AutoHashMapUnmanaged(Rename.Globals.Key, u32) = .empty;
        // Property names, by text: a key or a member's name is a plain name
        // of its module, possibly in the module's overlay.
        var props: std.StringHashMapUnmanaged(u32) = .empty;
        var modules: std.ArrayList(Spec.Module) = .empty;
        // Per module of `modules`, its slot: `--points-to-largest` names a
        // module by its file.
        var spec_slots: std.ArrayList(u32) = .empty;
        for (todo) |i| {
            const slot = &slots[i];
            const lowered = &(slot.lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            const ir = &lowered.ir;
            const global = try e.scratch.alloc(u32, ir.names.len);
            const prop = try e.scratch.alloc(u32, ir.names.len);
            for (global, prop, 0..) |*g, *pr, n| {
                g.* = Spec.none;
                pr.* = Spec.none;
                if (ir.names[n].module == .none) {
                    // A record field's name is a property too, numbered by
                    // its text like a plain one (§9, *Item 4, taken up*).
                    const tag = ir.names[n].tag;
                    if (tag != JsIr.Name.no_tag and tag != JsIr.Name.field) continue;
                    // Copied: moving a name into the session's pool (below)
                    // may move the bytes this slice points at.
                    const text = slot.overlay.slice(ir.names[n].base);
                    const gop = try props.getOrPut(e.scratch, text);
                    if (!gop.found_existing) {
                        gop.key_ptr.* = try e.scratch.dupe(u8, text);
                        gop.value_ptr.* = props.count() - 1;
                    }
                    pr.* = gop.value_ptr.*;
                    // A plain name in the session's pool, so that a body
                    // copied into another module (§9, *Once the whole
                    // program is in view*) names the same property there.
                    if (InternPool.Overlay.isOverlay(ir.names[n].base)) ir.setName(@fromBackingInt(@intCast(@as(u32, @intCast(n)))), .{
                        .module = .none,
                        .base = try e.session.interner.getOrPut(e.gpa, gop.key_ptr.*),
                        .tag = tag,
                    });
                    continue;
                }
                const name = try e.poolName(slot, @fromBackingInt(@intCast(@as(u32, @intCast(n)))));
                const gop = try ids.getOrPut(e.scratch, Rename.Globals.key(name));
                if (!gop.found_existing) gop.value_ptr.* = ids.count() - 1;
                g.* = gop.value_ptr.*;
            }
            // What lowering handed the optimiser, as lists a copied body
            // extends; written back to the slot after the pass.
            const tables = try e.scratch.create(Spec.Tables);
            tables.* = .{};
            try tables.keep.appendSlice(e.scratch, slot.effect_keep);
            try tables.discards.appendSlice(e.scratch, slot.pure_discards);
            try tables.unobserved.appendSlice(e.scratch, slot.unobserved);
            try tables.mutable.appendSlice(e.scratch, slot.mutable);
            try modules.append(e.scratch, .{
                .ir = ir,
                .global = global,
                .prop = prop,
                .tables = tables,
                .self = e.graph().moduleName(@fromBackingInt(@intCast(i))).toOptional(),
                .id = @intCast(i),
            });
            try spec_slots.append(e.scratch, i);
        }
        // What files the pass cannot see read or call: the entry file's
        // `start` and `flush`, and what the markup runtime imports from the
        // runtime module (`markImported`'s list). The entry's `run(main)`
        // is handed over as the call it is when `run` is the module's
        // (backend.md §9, *The entry's call is a call*); otherwise both
        // names escape.
        var escaping: std.ArrayList(u32) = .empty;
        var run_id: ?u32 = null;
        if (e.runtime_module) |module| {
            var names: std.ArrayList([]const u8) = .empty;
            try names.appendSlice(e.scratch, e.program_uses);
            if (e.workerHostModule() == module) try names.appendSlice(e.scratch, &.{ "workerStop", "workerStopped" });
            for ([_][]const u8{ "start", "flush", "stop" }) |w| {
                if (e.suppliedAs(w) != null) try names.append(e.scratch, w);
            }
            for (names.items) |n| {
                if (ids.get(Rename.Globals.key(try e.moduleName(module, n)))) |g| try escaping.append(e.scratch, g);
            }
            if (e.suppliedAs("run") != null) run_id = ids.get(Rename.Globals.key(try e.moduleName(module, "run")));
        }
        if (e.selectedRuntime()) |runner| run_id = ids.get(Rename.Globals.key(try e.moduleName(runner.module, "run")));
        if (e.workerHostClient()) |client| {
            if (ids.get(Rename.Globals.key(try e.moduleName(client, "installHostStop")))) |g| try escaping.append(e.scratch, g);
        }
        var main_id: ?u32 = null;
        if (entry_or_library) |entry| {
            const b = e.bir(entry.module);
            if (entry.decl.int() < b.decls.len) {
                const main: JsIr.Name = .{
                    .module = e.graph().moduleName(entry.module).toOptional(),
                    .base = b.symbol(b.decls[entry.decl.int()].name),
                    .tag = JsIr.Name.no_tag,
                };
                main_id = ids.get(Rename.Globals.key(main));
            }
        } else {
            // A library: every name a root-package module exports is its
            // surface (`Reach`'s roots), called by code outside the build.
            for (todo) |i| {
                const module: Graph.Index = @fromBackingInt(@intCast(i));
                if (e.session.store.package(e.graph().moduleFile(module)) != .app) continue;
                const lowered = &(slots[i].lowered orelse continue);
                if (lowered.diagnostics.len != 0) continue;
                const ir = &lowered.ir;
                for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
                    if (ir.tag(stmt) != .export_stmt) continue;
                    for (ir.extraSlice(JsIr.inlineRange(ir.data(stmt)), JsIr.NameIndex)) |n| {
                        const name = try e.poolName(&slots[i], n);
                        if (ids.get(Rename.Globals.key(name))) |g| try escaping.append(e.scratch, g);
                    }
                }
            }
        }
        var entry_call: ?Spec.Entry = null;
        // Under `"exports": "program"` the entry file reads `run`'s result
        // (`boundary.md` §9.12 (c)), which the pass cannot see, so both
        // names escape as at any unknown call (backend.md §9, *The entry's
        // call is a call*, amended 2026-11-04).
        if (run_id != null and main_id != null and !e.exportsProgram()) {
            entry_call = .{ .callee = run_id.?, .args = try e.scratch.dupe(u32, &.{main_id.?}) };
        } else {
            if (run_id) |g| try escaping.append(e.scratch, g);
            if (main_id) |g| try escaping.append(e.scratch, g);
        }
        {
            var root_ids: std.ArrayList(u32) = .empty;
            try root_ids.appendSlice(e.scratch, escaping.items);
            if (entry_call) |c| {
                try root_ids.append(e.scratch, c.callee);
                try root_ids.appendSlice(e.scratch, c.args);
            }
            var keys: std.ArrayList(Rename.Globals.Key) = .empty;
            var it = ids.iterator();
            while (it.next()) |kv| if (std.mem.indexOfScalar(u32, root_ids.items, kv.value_ptr.*) != null) try keys.append(e.scratch, kv.key_ptr.*);
            e.spec_roots = keys.items;
        }
        var builtin: std.ArrayList(u32) = .empty;
        for (Spec.prototype_names) |n| if (props.get(n)) |id| try builtin.append(e.scratch, id);
        var implicit: std.ArrayList(u32) = .empty;
        for (Spec.implicit_host_keys) |n| if (props.get(n)) |id| try implicit.append(e.scratch, id);
        const proto_prop = props.get(Spec.prototype_assign) orelse Spec.none;
        var makers: std.ArrayList(u32) = .empty;
        for (Spec.node_makers) |n| if (props.get(n)) |id| try makers.append(e.scratch, id);
        // Each property name's length, for the size of a read (slice 8).
        const prop_len = try e.scratch.alloc(u8, props.count());
        var props_it = props.iterator();
        while (props_it.next()) |kv| prop_len[kv.value_ptr.*] = @intCast(@min(kv.key_ptr.len, 255));
        // Which whole-program names a module declares at its top level
        // before the pass: what was dropped is what declared them before
        // and does not after (`refineBoundary`).
        const declared_before = try e.scratch.alloc(bool, ids.count());
        @memset(declared_before, false);
        for (modules.items) |mod| topDeclared(mod.ir, mod.global, declared_before);
        // Per record representation and property of the program, the key of
        // that field (`backend.md` §9, *Declared-type filtering of fact 3*,
        // amended for #722): what a site of the record holds under the key.
        var field_keys: std.ArrayList(Spec.FieldKey) = .empty;
        if (e.rep_keys) |*r| for (r.nodes.items, 0..) |n, i| {
            if (n.kind != .record or i >= r.reps.items.len or r.reps.items[i] != i) continue;
            for (r.labels.items[n.value..][0..n.len], r.args.items[n.start..][0..n.len]) |label, child| {
                // A function is keyed by what it returns (`RepKeys`), so a
                // field of function type filters nothing.
                if (child >= r.nodes.items.len or r.nodes.items[child].kind == .function) continue;
                const id = props.get(e.session.interner.slice(label)) orelse continue;
                try field_keys.append(e.scratch, .{ .record = @intCast(i), .prop = id, .key = @fromBackingInt(child) });
            }
        };
        std.mem.sortUnstable(Spec.FieldKey, field_keys.items, {}, Spec.FieldKey.lessThan);
        var spec_workers: SpecWorkers = .{ .e = e };
        const stats = try Spec.run(e.gpa, e.scratch, .{
            .fold_worker_metadata = e.worker_runtime != null,
            .parallel = .{ .context = &spec_workers, .run = SpecWorkers.run },
            .modules = modules.items,
            .globals = ids.count(),
            .props = props.count(),
            .prop_len = prop_len,
            .tag_prop = props.get("$") orelse Spec.none,
            .builtin_props = builtin.items,
            .implicit_props = implicit.items,
            .proto_prop = proto_prop,
            .node_makers = makers.items,
            .escaping = escaping.items,
            .entry = entry_call,
            .one_scope = one_scope,
            .trace_largest = e.options.points_to_largest,
            .check_call_graph = e.options.check_call_graph,
            .rep_keys = if (e.rep_keys) |*k| k else null,
            .field_keys = field_keys.items,
            .fresh = (try e.session.interner.getOrPut(e.gpa, "$i")).toOptional(),
            .insert_before = if (props.get("insertBefore")) |id| .{
                .insert_before = id,
                .append_child = try e.session.interner.getOrPut(e.gpa, "appendChild"),
            } else null,
        });
        const profile = &e.session.profile;
        profile.addCounter(.spec_lists_examined, stats.lists_examined);
        profile.addCounter(.spec_solves, stats.solves);
        profile.addCounter(.spec_points_to_runs, stats.points_to_runs);
        profile.addCounter(.spec_points_to_reused, stats.points_to_reused);
        profile.addCounter(.spec_points_to_sweeps, stats.points_to_sweeps);
        profile.addCounter(.spec_passes, stats.passes);
        profile.addCounter(.spec_passes_capped, stats.passes_capped);
        profile.addCounter(.spec_init_capped, stats.init_capped);
        profile.addCounter(.spec_inline_capped, stats.inline_capped);
        profile.addCounter(.spec_inline_scans, stats.inline_scans);
        profile.addCounter(.spec_inlined, stats.inlined);
        profile.addCounter(.spec_inline_waits, stats.inline_waits);
        profile.addCounter(.spec_inline_refusals_kept, stats.inline_refusals_kept);
        profile.maxCounter(.spec_pts_max_set, stats.pts_max_set);
        profile.addCounter(.spec_pts_set_words, stats.pts_set_words);
        profile.addCounter(.spec_pts_edges, stats.pts_edges);
        profile.addCounter(.spec_pts_load_cells, stats.pts_load_cells);
        profile.addCounter(.spec_pts_joins, stats.pts_joins);
        profile.addCounter(.spec_pts_joins_empty, stats.pts_joins_empty);
        profile.addCounter(.spec_solve_extracted, stats.solve_extracted);
        profile.addCounter(.spec_solve_kept, stats.solve_kept);
        profile.addCounter(.spec_solve_constraints, stats.solve_constraints);
        profile.addCounter(.spec_solve_evaluations, stats.solve_evaluations);
        profile.addCounter(.spec_solve_budget_hit, stats.solve_budget_hit);
        profile.addCounter(.spec_solve_stmts_walked, stats.solve_stmts_walked);
        profile.addCounter(.spec_solve_stmts_kept, stats.solve_stmts_kept);
        if (stats.pts_largest) |o| try e.reportLargest(o, stats.pts_largest_sites, slots, spec_slots.items, &ids, &props);
        var k: usize = 0;
        for (todo) |i| {
            const slot = &slots[i];
            const lowered = &(slot.lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            const tables = modules.items[k].tables.?;
            k += 1;
            slot.effect_keep = tables.keep.items;
            slot.pure_discards = tables.discards.items;
            slot.unobserved = tables.unobserved.items;
            slot.mutable = tables.mutable.items;
        }
        try e.refineBoundary(slots, todo, modules.items, &ids, declared_before, stats);
    }

    /// §9, *Reachability after the optimiser*: in a
    /// one-file build, a top-level function or inert value that only
    /// bindings the per-module optimiser dropped mentioned goes as well.
    /// Specialisation's reachability (`Spec.prune`) runs before the
    /// optimiser, which drops an unread binding whose initialiser does
    /// nothing — `const t = endpointOf(src)` of a context whose field
    /// nothing reads — and with it the last mention of `endpointOf`. The
    /// roots are specialisation's: what files the pass cannot see read or
    /// call (`spec_roots`) and every top-level statement that is not such a
    /// declaration; a name an `export` statement names is kept. The walk
    /// reads what the printer writes: a dropped binding is skipped, and a
    /// single use the plan substitutes is read as its value.
    fn pruneOptimised(e: *Emitter, slots: []ModuleSlot, todo: []const u32) Allocator.Error!void {
        var ids: std.AutoHashMapUnmanaged(Rename.Globals.Key, u32) = .empty;
        const gids = try e.scratch.alloc([]u32, todo.len);
        for (todo, gids) |i, *gid| {
            gid.* = &.{};
            const slot = &slots[i];
            const lowered = &(slot.lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            const ir = &lowered.ir;
            gid.* = try e.scratch.alloc(u32, ir.names.len);
            for (gid.*, 0..) |*g, n| {
                g.* = Spec.none;
                if (ir.names[n].module == .none) continue;
                const name = try e.poolName(slot, @fromBackingInt(@intCast(@as(u32, @intCast(n)))));
                const gop = try ids.getOrPut(e.scratch, Rename.Globals.key(name));
                if (!gop.found_existing) gop.value_ptr.* = ids.count() - 1;
                g.* = gop.value_ptr.*;
            }
        }
        const count = ids.count();
        const Decl = struct { at: u32, stmt: JsIr.Node.Index };
        const decl = try e.scratch.alloc(?Decl, count);
        @memset(decl, null);
        const many = try e.scratch.alloc(bool, count);
        @memset(many, false);
        const live = try e.scratch.alloc(bool, count);
        @memset(live, false);
        var work: std.ArrayList(u32) = .empty;
        for (e.spec_roots) |key| if (ids.get(key)) |g| {
            live[g] = true;
            try work.append(e.scratch, g);
        };
        // The declarations that may go, and the statements that are roots.
        var roots: std.ArrayList(Decl) = .empty;
        for (todo, gids, 0..) |i, gid, at| {
            const lowered = &(slots[i].lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            const ir = &lowered.ir;
            const plan = &slots[i].plan;
            for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
                if (plan.isDropped(stmt)) continue;
                const d = ir.data(stmt);
                switch (ir.tag(stmt)) {
                    .import_stmt => continue,
                    .export_stmt => {
                        for (ir.extraSlice(JsIr.inlineRange(d), JsIr.NameIndex)) |n| {
                            const g = gid[n.int()];
                            if (g != Spec.none and !live[g]) {
                                live[g] = true;
                                try work.append(e.scratch, g);
                            }
                        }
                        continue;
                    },
                    .const_decl => {
                        const n: JsIr.NameIndex = @fromBackingInt(@intCast(d.lhs));
                        const g = if (n.unwrap()) |x| gid[x] else Spec.none;
                        if (g != Spec.none and Spec.isInert(ir, @fromBackingInt(@intCast(d.rhs)))) {
                            if (decl[g] != null) many[g] = true;
                            decl[g] = .{ .at = @intCast(at), .stmt = stmt };
                            continue;
                        }
                    },
                    else => {},
                }
                try roots.append(e.scratch, .{ .at = @intCast(at), .stmt = stmt });
            }
        }
        for (many, 0..) |m, g| if (m and !live[g]) {
            live[g] = true;
            try work.append(e.scratch, @intCast(g));
        };
        var stack: std.ArrayList(JsIr.Node.Index) = .empty;
        for (roots.items) |r| try e.mentionsOf(slots, todo, gids, r.at, r.stmt, &stack, live, &work);
        while (work.pop()) |g| {
            const at = decl[g] orelse continue;
            try e.mentionsOf(slots, todo, gids, at.at, at.stmt, &stack, live, &work);
        }
        const touched = try e.scratch.alloc(bool, todo.len);
        @memset(touched, false);
        for (decl, 0..) |maybe, g| {
            const at = maybe orelse continue;
            if (live[g]) continue;
            const slot = &slots[todo[at.at]];
            const i = at.stmt.int();
            const words: []u32 = @constCast(slot.plan.dropped);
            if (i / 32 >= words.len) continue;
            words[i / 32] |= @as(u32, 1) << @intCast(i % 32);
            touched[at.at] = true;
        }
        // The names each module still mentions, once per module that lost a
        // declaration.
        for (todo, touched) |i, t| if (t) {
            slots[i].met = try Rename.collectGlobals(e.scratch, &slots[i].lowered.?.ir, &slots[i].plan);
        };
    }

    /// `pruneOptimised`'s walk of one statement as the printer writes it:
    /// every whole-program name it mentions, marked live and queued.
    fn mentionsOf(
        e: *Emitter,
        slots: []ModuleSlot,
        todo: []const u32,
        gids: []const []u32,
        at: u32,
        stmt: JsIr.Node.Index,
        stack: *std.ArrayList(JsIr.Node.Index),
        live: []bool,
        work: *std.ArrayList(u32),
    ) Allocator.Error!void {
        const slot = &slots[todo[at]];
        const ir = &slot.lowered.?.ir;
        const plan = &slot.plan;
        const gid = gids[at];
        const a = e.scratch;
        stack.clearRetainingCapacity();
        try stack.append(a, stmt);
        while (stack.pop()) |node| {
            const t = ir.tag(node);
            const d = ir.data(node);
            if (t.isStatement() and node != stmt and plan.isDropped(node)) continue;
            switch (t) {
                .ident => {
                    if (plan.replacement(node)) |v| {
                        try stack.append(a, v);
                        continue;
                    }
                    const n: JsIr.NameIndex = @fromBackingInt(@intCast(d.lhs));
                    if (n.unwrap()) |x| if (x < gid.len and gid[x] != Spec.none and !live[gid[x]]) {
                        live[gid[x]] = true;
                        try work.append(a, gid[x]);
                    };
                },
                .arrow => {
                    const f = ir.extraData(@fromBackingInt(@intCast(d.lhs)), JsIr.Func);
                    for (ir.extraSlice(f.body(), JsIr.Node.Index)) |b| try stack.append(a, b);
                },
                .import_stmt, .export_stmt, .break_stmt, .continue_stmt => {},
                .const_decl => try stack.append(a, @fromBackingInt(@intCast(d.rhs))),
                .let_decl => if (@as(JsIr.Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap()) |v| try stack.append(a, v),
                .func_decl, .gen_decl => {
                    const f = ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.Func);
                    for (ir.extraSlice(f.body(), JsIr.Node.Index)) |b| try stack.append(a, b);
                },
                .assign_stmt => {
                    try stack.append(a, @fromBackingInt(@intCast(d.lhs)));
                    try stack.append(a, @fromBackingInt(@intCast(d.rhs)));
                },
                .return_stmt => if (@as(JsIr.Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |v| try stack.append(a, v),
                .if_stmt => {
                    try stack.append(a, @fromBackingInt(@intCast(d.lhs)));
                    const branches = ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.If);
                    for (ir.extraSlice(branches.thenBody(), JsIr.Node.Index)) |b| try stack.append(a, b);
                    for (ir.extraSlice(branches.elseBody(), JsIr.Node.Index)) |b| try stack.append(a, b);
                },
                .while_true, .block_stmt, .switch_case => {
                    if (t == .switch_case) if (@as(JsIr.Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |c| try stack.append(a, c);
                    for (ir.extraSlice(ir.subRange(@fromBackingInt(@intCast(d.rhs))), JsIr.Node.Index)) |b| try stack.append(a, b);
                },
                .for_of => {
                    const f = ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.ForOf);
                    try stack.append(a, f.iterable);
                    for (ir.extraSlice(f.body(), JsIr.Node.Index)) |b| try stack.append(a, b);
                },
                .switch_stmt => {
                    try stack.append(a, @fromBackingInt(@intCast(d.lhs)));
                    for (ir.extraSlice(ir.subRange(@fromBackingInt(@intCast(d.rhs))), JsIr.Node.Index)) |c| try stack.append(a, c);
                },
                .expr_stmt, .throw_stmt => try stack.append(a, @fromBackingInt(@intCast(d.lhs))),
                .try_stmt => {
                    const tr = ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.Try);
                    for (ir.extraSlice(tr.body(), JsIr.Node.Index)) |b| try stack.append(a, b);
                    for (ir.extraSlice(tr.finalBody(), JsIr.Node.Index)) |b| try stack.append(a, b);
                    for (ir.extraSlice(tr.catchBody(), JsIr.Node.Index)) |b| try stack.append(a, b);
                },
                else => if (t.isStatement()) {
                    // A statement this walk does not know: everything it
                    // could mention is kept.
                    @memset(live, true);
                    return;
                } else try ir.pushOperands(a, stack, node),
            }
        }
    }
    /// Every whole-program name `ir` declares at its top level, or imports:
    /// set in `out`, by the ids `global` gives its names.
    fn topDeclared(ir: *const JsIr, global: []const u32, out: []bool) void {
        for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
            const d = ir.data(stmt);
            switch (ir.tag(stmt)) {
                .const_decl, .let_decl, .func_decl, .gen_decl => {
                    const n: JsIr.NameIndex = @fromBackingInt(@intCast(d.lhs));
                    if (n.unwrap()) |at| if (at < global.len and global[at] < out.len) {
                        out[global[at]] = true;
                    };
                },
                .import_stmt => {
                    const imp = ir.extraData(@fromBackingInt(@intCast(d.lhs)), JsIr.Import);
                    for (ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| {
                        if (spec.local.unwrap()) |at| if (at < global.len and global[at] < out.len) {
                            out[global[at]] = true;
                        };
                    }
                },
                else => {},
            }
        }
    }

    /// §9, *Field names are decided after specialisation*: the boundary's
    /// pinned fields again, from the declarations whose code is still in
    /// the output. A declaration is gone when every body lowering wrote for
    /// it — its own and its suspendable twin — was declared before the pass
    /// and is not after, and the pass copied nothing out of it into another
    /// statement (`Spec.Stats.copied`): then nothing it cast to or from
    /// JavaScript is printed, and the fields only it pinned may be renamed.
    /// Integer tags stay as lowering wrote them.
    fn refineBoundary(
        e: *Emitter,
        slots: []ModuleSlot,
        todo: []const u32,
        modules: []const Spec.Module,
        ids: *const std.AutoHashMapUnmanaged(Rename.Globals.Key, u32),
        declared_before: []const bool,
        stats: Spec.Stats,
    ) !void {
        const boundary = &(e.boundary orelse return);
        const declared_after = try e.scratch.alloc(bool, declared_before.len);
        @memset(declared_after, false);
        for (modules) |mod| topDeclared(mod.ir, mod.global, declared_after);
        const count = e.graph().count();
        const gone = try e.scratch.alloc(std.DynamicBitSetUnmanaged, count);
        for (gone) |*g| g.* = .{};
        var any = false;
        var k: usize = 0;
        for (todo) |i| {
            const lowered = &(slots[i].lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            defer k += 1;
            if (k < stats.copied_modules.len and stats.copied_modules[k]) continue;
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const b = e.bir(m);
            const module = e.graph().moduleName(m).toOptional();
            gone[i] = try .initEmpty(e.scratch, b.decls.len);
            for (b.decls, 0..) |d, di| {
                const direct = e.live.decl(m, di);
                const twin = e.live.twin(m, di);
                if (!direct and !twin) continue;
                const base = b.symbol(d.name);
                const dropped = direct_body: {
                    if (!direct) break :direct_body true;
                    const g = ids.get(Rename.Globals.key(.{ .module = module, .base = base, .tag = JsIr.Name.no_tag })) orelse break :direct_body false;
                    break :direct_body declared_before[g] and !declared_after[g] and !(g < stats.copied.len and stats.copied[g]);
                } and twin_body: {
                    if (!twin) break :twin_body true;
                    const spelled = try std.fmt.allocPrint(e.scratch, "{s}$s", .{e.session.interner.slice(base)});
                    const twin_base = try e.session.interner.getOrPut(e.gpa, spelled);
                    const g = ids.get(Rename.Globals.key(.{ .module = module, .base = twin_base, .tag = JsIr.Name.no_tag })) orelse break :twin_body false;
                    break :twin_body declared_before[g] and !declared_after[g] and !(g < stats.copied.len and stats.copied[g]);
                };
                if (dropped) {
                    gone[i].set(di);
                    any = true;
                }
            }
        }
        if (!any) return;
        const birs = try e.scratch.alloc(*const Bir, count);
        const tables = try e.scratch.alloc(*const Dispatch, count);
        for (birs, tables, 0..) |*bb, *dt, i| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
            bb.* = e.bir(m);
            dt.* = e.dispatchOf(m);
        }
        const runtime_types = [_]Dispatch.TypeId{try e.jsRuntimeProgramType()};
        const refined = try Fields.close(.{
            .observed_types = &runtime_types,
            .arena = e.scratch,
            .graph = e.graph(),
            .birs = birs,
            .dispatch = tables,
            .live = &e.live,
            .types = &e.session.checked.types,
            .interner = &e.session.interner,
            .gone = gone,
            .seeds = e.fuzz_seeds,
        }) orelse return;
        boundary.pinned = refined.pinned;
    }

    /// §9 item 2's whole-program namespace, numbered serially and in module
    /// order from each module's names in print order — the order a serial
    /// build meets them in while printing one module after another. Each
    /// name is moved out of its module's overlay into the session's pool
    /// first, because two modules name one function by the same TEXT and
    /// the table is keyed by symbol.
    fn numberGlobals(e: *Emitter, slots: []ModuleSlot, todo: []const u32) Allocator.Error!void {
        for (todo) |i| try e.numberModule(&slots[i]);
    }

    /// One module's turn of `numberGlobals`.
    fn numberModule(e: *Emitter, slot: *ModuleSlot) Allocator.Error!void {
        const lowered = &(slot.lowered orelse return);
        if (lowered.diagnostics.len != 0) return;
        for (slot.met) |n| _ = try e.globals.intern(e.scratch, try e.poolName(slot, n));
    }

    /// `--rep-keys`' text (`Options.rep_keys`): the table, then per module
    /// that keyed anything, in module order, each keyed name by its text and
    /// disambiguator and each keyed node by its tag and source line and
    /// column, with its key.
    fn writeRepKeys(e: *Emitter, keys: *const RepKeys, slots: []ModuleSlot, todo: []const u32) Allocator.Error!void {
        var text: std.Io.Writer.Allocating = .init(e.scratch);
        e.writeRepKeysTo(&text.writer, keys, slots, todo) catch return error.OutOfMemory;
        try e.rep_key_text.appendSlice(e.gpa, text.written());
    }

    fn writeRepKeysTo(e: *Emitter, w: *std.Io.Writer, keys: *const RepKeys, slots: []ModuleSlot, todo: []const u32) std.Io.Writer.Error!void {
        try keys.writeTable(w);
        for (todo) |i| {
            const slot = &slots[i];
            const lowered = &(slot.lowered orelse continue);
            const ir = &lowered.ir;
            var any = false;
            for (ir.node_keys) |row| any = any or row.key != .wild;
            for (ir.name_key) |k| any = any or k != .wild;
            if (!any) continue;
            const file = e.graph().moduleFile(@fromBackingInt(@intCast(i)));
            try w.print("module {s}\n", .{e.session.store.moduleName(file)});
            const names: Print.Names = .fromOverlay(&slot.overlay);
            for (ir.name_key, ir.names) |k, n| {
                if (k == .wild) continue;
                try w.print("  name {s}${d} #{d}\n", .{ names.text(n.base), n.tag, k.int() });
            }
            const starts = e.session.store.lineStarts(file);
            for (ir.node_keys) |row| {
                const k = row.key;
                if (k == .wild) continue;
                const node = row.node;
                try w.print("  node {t} ", .{ir.tag(node)});
                const p = ir.pos(node);
                if (p == JsIr.Node.no_pos) {
                    try w.writeAll("-");
                } else {
                    // The last line that starts at or before `p`.
                    var lo: usize = 0;
                    var hi: usize = starts.len;
                    while (hi - lo > 1) {
                        const mid = lo + (hi - lo) / 2;
                        if (starts[mid] <= p) lo = mid else hi = mid;
                    }
                    const col = if (starts.len == 0) p else p - starts[lo];
                    try w.print("{d}:{d}", .{ lo + 1, col + 1 });
                }
                try w.print(" #{d}\n", .{k.int()});
            }
        }
    }

    /// `--points-to-largest`'s lines (`Options`): what the var that held
    /// the most sites is and where its node is in the source; then where
    /// those sites were made, a line per file, by source line (how many on
    /// a line, when more than one).
    fn reportLargest(
        e: *Emitter,
        o: Spec.VarOrigin,
        sites: []const Spec.SiteOrigin,
        slots: []ModuleSlot,
        spec_slots: []const u32,
        ids: *const std.AutoHashMapUnmanaged(Rename.Globals.Key, u32),
        props: *const std.StringHashMapUnmanaged(u32),
    ) Allocator.Error!void {
        var text: std.Io.Writer.Allocating = .init(e.scratch);
        e.writeLargest(&text.writer, o, sites, slots, spec_slots, ids, props) catch return error.OutOfMemory;
        try e.points_to.appendSlice(e.gpa, text.written());
    }

    fn writeLargest(
        e: *Emitter,
        w: *std.Io.Writer,
        o: Spec.VarOrigin,
        sites: []const Spec.SiteOrigin,
        slots: []ModuleSlot,
        spec_slots: []const u32,
        ids: *const std.AutoHashMapUnmanaged(Rename.Globals.Key, u32),
        props: *const std.StringHashMapUnmanaged(u32),
    ) !void {
        try w.print("beni: points-to: the largest set holds {d} sites: ", .{o.sites});
        switch (o.kind) {
            .summary_any => try w.writeAll("what is written under an unknown key of the field summary of "),
            .summary_prop => try w.print("property {f} of the field summary of ", .{PropName{ .id = o.prop, .props = props }}),
            .load => try w.print("the read of {f} from ", .{PropName{ .id = o.prop, .props = props }}),
            else => {},
        }
        const made_of = o.kind == .summary_any or o.kind == .summary_prop or o.kind == .load;
        const kind = if (made_of) o.of else o.kind;
        const prop = if (made_of) o.of_prop else o.prop;
        switch (kind) {
            .global => {
                var it = ids.iterator();
                while (it.next()) |kv| if (kv.value_ptr.* == o.global) {
                    const module: JsIr.Symbol.Optional = @fromBackingInt(kv.key_ptr.module);
                    try w.writeAll("top-level `");
                    if (module.unwrap()) |m| try w.print("{s}$", .{e.session.interner.slice(m)});
                    try w.print("{s}`", .{e.session.interner.slice(@fromBackingInt(kv.key_ptr.base))});
                    break;
                };
            },
            .local => {
                const name = o.name.?;
                try w.print("local `{s}", .{slots[spec_slots[o.module]].overlay.slice(name.base)});
                if (name.tag != JsIr.Name.no_tag and name.tag != JsIr.Name.field) try w.print("${d}", .{name.tag});
                try w.writeAll("` of the statement");
            },
            .site_any => try w.writeAll("what is written under an unknown key of the site"),
            .site_prop => try w.print("property {f} of the site", .{PropName{ .id = prop, .props = props }}),
            .ret => try w.writeAll("the return of the function"),
            .summary_any, .summary_prop, .load => try w.writeAll("the expression"),
        }
        if (o.module != Spec.none) {
            const file = e.graph().moduleFile(@fromBackingInt(@intCast(spec_slots[o.module])));
            const store = &e.session.store;
            try w.print(" at {s}", .{store.path(file)});
            if (o.pos == JsIr.Node.no_pos) {
                try w.print(" (node {d})", .{o.node});
            } else {
                const bytes = store.bytes(file);
                const start = if (std.mem.lastIndexOfScalar(u8, bytes[0..@min(o.pos, bytes.len)], '\n')) |nl| nl + 1 else 0;
                const column = 1 + (std.unicode.utf8CountCodepoints(bytes[start..@min(o.pos, bytes.len)]) catch 0);
                try w.print(":{d}:{d}", .{ lineOf(bytes, o.pos), column });
            }
        }
        try w.writeAll("\n");
        const sorted = try e.scratch.dupe(Spec.SiteOrigin, sites);
        std.mem.sortUnstable(Spec.SiteOrigin, sorted, {}, struct {
            fn lessThan(_: void, a: Spec.SiteOrigin, b: Spec.SiteOrigin) bool {
                if (a.module != b.module) return a.module < b.module;
                if (a.pos != b.pos) return a.pos < b.pos;
                return a.node < b.node;
            }
        }.lessThan);
        var at: usize = 0;
        while (at < sorted.len) {
            var end = at;
            while (end < sorted.len and sorted[end].module == sorted[at].module) end += 1;
            const file = e.graph().moduleFile(@fromBackingInt(@intCast(spec_slots[sorted[at].module])));
            const bytes = e.session.store.bytes(file);
            try w.print("beni: points-to:   {d} made in {s}, on lines", .{ end - at, e.session.store.path(file) });
            var k = at;
            while (k < end) {
                const line = lineOf(bytes, sorted[k].pos);
                var same = k;
                while (same < end and lineOf(bytes, sorted[same].pos) == line) same += 1;
                if (line == 0) try w.writeAll(" ?") else try w.print(" {d}", .{line});
                if (same - k > 1) try w.print(" (×{d})", .{same - k});
                k = same;
            }
            try w.writeAll("\n");
            at = end;
        }
    }

    /// The line of byte `pos` of `bytes`, or 0 for a node with no position.
    fn lineOf(bytes: []const u8, pos: u32) u32 {
        if (pos == JsIr.Node.no_pos) return 0;
        return @intCast(1 + std.mem.count(u8, bytes[0..@min(pos, bytes.len)], "\n"));
    }

    /// Property `id` of `props`, by its text.
    const PropName = struct {
        id: u32,
        props: *const std.StringHashMapUnmanaged(u32),

        pub fn format(n: PropName, w: *std.Io.Writer) std.Io.Writer.Error!void {
            if (n.id == Spec.none) return w.writeAll("an unknown key");
            // `Pts.elem_prop`: an array's elements.
            if (n.id == std.math.maxInt(u32) - 1) return w.writeAll("an element");
            var it = n.props.iterator();
            while (it.next()) |kv| if (kv.value_ptr.* == n.id) return w.print("`{s}`", .{kv.key_ptr.*});
        }
    };

    /// A whole-program name of `slot`'s module, moved out of the module's
    /// overlay into the session's pool when the lowering invented it there:
    /// the table is keyed by symbol, and two modules that name one function
    /// spell it with the same text.
    fn poolName(e: *Emitter, slot: *ModuleSlot, n: JsIr.NameIndex) Allocator.Error!JsIr.Name {
        const interner = &e.session.interner;
        const ir = &slot.lowered.?.ir;
        var name = ir.name(n);
        var moved = false;
        if (name.module.unwrap()) |module| if (InternPool.Overlay.isOverlay(module)) {
            name.module = (try interner.getOrPut(e.gpa, slot.overlay.slice(module))).toOptional();
            moved = true;
        };
        if (InternPool.Overlay.isOverlay(name.base)) {
            name.base = try interner.getOrPut(e.gpa, slot.overlay.slice(name.base));
            moved = true;
        }
        if (moved) ir.setName(n, name);
        return name;
    }

    // ---- One scope-hoisted file (§9) -------------------------------------
    //
    // `backend.md` §9, *One scope-hoisted file under `--release`*: an
    // application's release build is every file of the multi-file layout —
    // the modules, the siblings, the derived-comparison engine, the markup
    // and program runtimes — in ES module evaluation order, in one module
    // scope. `planHoist` reads the files and decides, `numberHoisted` gives
    // every top-level name of the one scope its spelling, and `linkHoisted`
    // writes the file. A chunk of §10 is one such file; this is the case of
    // one entry, and the three steps take the pieces they join as a list so
    // that a chunker can hand them a subset.

    /// The text of a hand-written file that the build writes, and where it
    /// came from: the file as written, or that file with its `import`s of
    /// the runtime module rewritten (`rewriteProgramImports`).
    const HandText = struct {
        text: []const u8,
        /// The file as written, when `text` is not it.
        file: ?[]const u8 = null,
        /// Each rewritten `import`, in order: its bytes in `text` and in
        /// `file`.
        edits: []const Edit = &.{},
        /// Whether a person wrote it, so that a map can name it
        /// (`HandFile.mapped`).
        mapped: bool = true,

        const Edit = struct { text_start: u32, text_end: u32, file_start: u32, file_end: u32 };

        /// A byte of `text` as a byte of the file as written (§11.2,
        /// *Hand-written JavaScript*, amended 2026-11-04): past an edit it
        /// moves by the difference of the two lengths, and inside one it is
        /// the `import`'s first byte.
        fn fileOffset(h: HandText, at: u32) u32 {
            var moved = at;
            for (h.edits) |edit| {
                if (at < edit.text_start) break;
                moved = if (at < edit.text_end) edit.file_start else at - edit.text_end + edit.file_end;
            }
            return moved;
        }
    };

    /// A hand-written file's line table for its map (§11.2, *Hand-written
    /// JavaScript*, amended 2026-11-04): a line ends at `\n`, at `\r\n` and
    /// at a `\r` alone, as an editor counts them.
    fn handLineStarts(scratch: Allocator, text: []const u8) Allocator.Error![]const u32 {
        var starts: std.ArrayList(u32) = .empty;
        try starts.append(scratch, 0);
        for (text, 0..) |c, i| {
            const ends = c == '\n' or (c == '\r' and (i + 1 == text.len or text[i + 1] != '\n'));
            if (ends) try starts.append(scratch, @intCast(i + 1));
        }
        return starts.items;
    }

    /// The URL of the hand-written file at `path` in the map at `map_file`:
    /// §11.1's rule for a `.beni` file (`sourceUrl`), by the asset's path.
    fn assetUrl(e: *Emitter, root: MapRoot, map_file: []const u8, path: []const u8) Allocator.Error![]const u8 {
        for (e.options.embedded) |asset| {
            if (std.mem.eql(u8, asset.path, path)) return std.fmt.allocPrint(e.scratch, "beni:///{s}", .{path});
        }
        const map_path = try SourceMap.absolute(e.scratch, root.cwd, try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.out_dir, map_file }));
        return SourceMap.relativeUrl(e.scratch, map_path, try SourceMap.absolute(e.scratch, root.cwd, path));
    }

    /// A hand-written file of a scope-hoisted build.
    const HandFile = struct {
        /// Where the multi-file layout writes it, and what it is read from.
        out: []const u8,
        origin: []const u8,
        bytes: []const u8,
        /// The exports the build imports, with repeats: what it is cut to.
        keep: std.ArrayList([]const u8) = .empty,
        /// Every import of one of its exports by an emitted module, in
        /// module order: the export and the whole-program name it is
        /// imported as.
        uses: std.ArrayList(Use) = .empty,
        read: Minify.Hoisted = undefined,
        /// It keeps a module of its own, imported by the one file.
        declined: bool = false,
        /// Its renamed top-level bindings' spellings in the one scope.
        forced: Minify.Forced = .empty,
        /// Whether a person wrote it, so that its stretch of the one file
        /// maps to it: not the derived-comparison engine, whose compacted
        /// text the compiler holds (§11.2, *Hand-written JavaScript*,
        /// amended 2026-11-04).
        mapped: bool = true,

        const Use = struct { name: []const u8, local: JsIr.Name };

        /// The first use of the binding an export names: the import whose
        /// name the binding itself is given. Every other is an alias.
        fn primary(f: *const HandFile, binding: []const u8) ?JsIr.Name {
            for (f.uses.items) |u| {
                const b = f.read.exportBinding(u.name) orelse continue;
                if (std.mem.eql(u8, b, binding)) return u.local;
            }
            return null;
        }

        /// A binding's spelling in the one scope.
        fn spelling(f: *const HandFile, binding: []const u8) []const u8 {
            return f.forced.get(binding) orelse binding;
        }
    };

    /// One piece of the one file: an emitted module (its index) or a
    /// hand-written file (its index in `Hoist.files`).
    const Piece = union(enum) { module: u32, file: u32 };

    const Hoist = struct {
        entry: Entry,
        files: []HandFile,
        /// ES module evaluation order of the multi-file layout.
        order: []const Piece,
        /// The program runtime file, or null when the runtime module is the
        /// whole runtime (`moduleIsRuntime`).
        runtime: ?u32,
        /// The program start call (`boundary.md` §9.4.5): the file whose
        /// `start` it calls, and its argument.
        start: ?struct { file: ?u32, data: []const u8 },
        /// Spellings no whole-program name may take (`Rename.Globals.skip`).
        skip: Rename.Globals.Spellings = .empty,
        /// Per module slot, the host built-ins its `Js.module` calls import
        /// (`boundary.md` §4.2): the specifier and the binding's whole-program
        /// name, written at the top of the one file (`backend.md` §9, *Host
        /// imports*). Empty for a module with none.
        host_imports: []const []const HostImport = &.{},

        const HostImport = struct { specifier: []const u8, name: JsIr.Name };
    };

    /// Read every hand-written file the build writes and decide whether the
    /// build is one scope-hoisted file. Null keeps the multi-file layout:
    /// a file that cannot be read exactly, or one that must keep a module
    /// of its own and might do something when it is evaluated.
    fn planHoist(e: *Emitter, slots: []ModuleSlot, todo: []const u32, paths: []const []const u8, entry: Entry, uses_runtime: bool, uses_sanitizer: bool) !?Hoist {
        // Worker bindings are inside the bootstrap try block; none may
        // be exported by the module-level footer after its finally.
        if (e.worker_runtime != null and
            (e.exportsProgram() or e.suppliedAs("flush") != null or e.suppliedAs("stop") != null)) return null;
        const scratch = e.scratch;
        var files: std.ArrayList(HandFile) = .empty;

        // What `copyAssets` writes: each sibling with a surviving `foreign`,
        // the program runtime, the markup runtime when it is another file,
        // and the derived-comparison engine when a module imports it.
        const sibling_of = try scratch.alloc(?u32, slots.len);
        @memset(sibling_of, null);
        for (todo) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(i));
            const b = e.bir(m);
            var surviving = false;
            for (b.decls, 0..) |d, index| surviving = surviving or (d.kind == .foreign_value and e.live.decl(m, index));
            if (!surviving) continue;
            const source = try e.siblingPath(e.session.store.path(e.graph().moduleFile(m)));
            const bytes = e.readAsset(source) orelse return null;
            sibling_of[i] = @intCast(files.items.len);
            try files.append(scratch, .{ .out = try e.siblingOutputPath(m), .origin = source, .bytes = bytes });
        }
        // No runtime file when the runtime module is the whole runtime
        // (`moduleIsRuntime`): it supplies `run`, `start` and `flush`.
        var runtime_index: ?u32 = null;
        if (e.options.platform.runtime) |runtime| {
            const runtime_source = try std.fmt.allocPrint(scratch, "{s}/{s}", .{ e.options.platform.runtime_root, runtime });
            runtime_index = @intCast(files.items.len);
            try files.append(scratch, .{
                .out = try e.runtimeOutputPath(),
                .origin = runtime_source,
                .bytes = e.readAsset(runtime_source) orelse return null,
            });
            // `run` and `start` are the file's unless the runtime module
            // supplies them (`backend.md` §15.1, *The runtime module*).
            if (e.suppliedAs("run") == null) try files.items[runtime_index.?].keep.appendSlice(scratch, &.{"run"});
        } else if (e.entryRun() == null) return null;
        var markup_index: ?u32 = null;
        if (e.markupRuntimeIsProgramRuntime()) {
            markup_index = runtime_index;
        } else if (e.uses_markup_runtime) if (try e.markupRuntimePath()) |source| {
            markup_index = @intCast(files.items.len);
            try files.append(scratch, .{
                .out = (try e.markupRuntimeOutputPath()).?,
                .origin = source,
                .bytes = e.readAsset(source) orelse return null,
            });
        };
        var derived_index: ?u32 = null;
        if (uses_runtime) {
            derived_index = @intCast(files.items.len);
            try files.append(scratch, .{ .out = derived_runtime_path, .origin = derived_runtime_path, .bytes = derived_runtime_compact, .mapped = false });
        }
        // `--sanitize-lists` is refused with `--release` (`Cli`), so no
        // module of a hoisted build imports the sanitiser.
        std.debug.assert(!uses_sanitizer);

        var module_at: std.StringHashMapUnmanaged(u32) = .empty;
        for (todo) |i| try module_at.put(scratch, paths[i], i);
        var file_at: std.StringHashMapUnmanaged(u32) = .empty;
        for (files.items, 0..) |f, x| try file_at.put(scratch, f.out, @intCast(x));

        // Each module's imports, in the order its statements are printed,
        // which is the order ES evaluates what they name.
        const module_edges = try scratch.alloc([]const Piece, slots.len);
        @memset(module_edges, &.{});
        const module_hosts = try scratch.alloc([]const Hoist.HostImport, slots.len);
        @memset(module_hosts, &.{});
        for (todo) |i| {
            const slot = &slots[i];
            const ir = &slot.lowered.?.ir;
            var edges: std.ArrayList(Piece) = .empty;
            var hosts: std.ArrayList(Hoist.HostImport) = .empty;
            for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
                if (ir.tag(stmt) != .import_stmt or slot.plan.isDropped(stmt)) continue;
                const imp = ir.extraData(@fromBackingInt(@intCast(ir.data(stmt).lhs)), JsIr.Import);
                const source = ir.string_bytes[imp.source_start..][0..imp.source_len];
                // A host built-in `Js.module` imports (`boundary.md` §4.2)
                // is no piece: the one file writes it at its top, by the
                // binding's whole-program name (`backend.md` §9, *Host
                // imports*).
                if (JsIntrinsic.isHostBuiltin(source)) {
                    for (ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| {
                        try hosts.append(scratch, .{ .specifier = try scratch.dupe(u8, source), .name = try e.poolName(slot, spec.local) });
                    }
                    continue;
                }
                const target: ?u32 = if (std.mem.eql(u8, source, slot.sibling))
                    sibling_of[i]
                else if (std.mem.eql(u8, source, slot.derived_runtime))
                    derived_index
                else if (slot.markup != null and std.mem.eql(u8, source, slot.markup.?.runtime))
                    markup_index
                else
                    null;
                if (target) |x| {
                    try edges.append(scratch, .{ .file = x });
                    const f = &files.items[x];
                    for (ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| {
                        const name = try scratch.dupe(u8, slot.overlay.slice(ir.name(spec.imported).base));
                        try f.keep.append(scratch, name);
                        try f.uses.append(scratch, .{ .name = name, .local = try e.poolName(slot, spec.local) });
                    }
                    continue;
                }
                // Another emitted module: its output path, behind the
                // `./` or the `../`s that climb to the root (`relativeSpecifier`).
                var rest = source;
                if (std.mem.startsWith(u8, rest, "./")) rest = rest[2..];
                while (std.mem.startsWith(u8, rest, "../")) rest = rest[3..];
                const m = module_at.get(rest) orelse return null;
                try edges.append(scratch, .{ .module = m });
            }
            module_edges[i] = edges.items;
            module_hosts[i] = hosts.items;
        }

        // The entry file's own imports, in `emitEntry`'s order.
        var entry_edges: std.ArrayList(Piece) = .empty;
        if (runtime_index) |x| try entry_edges.append(scratch, .{ .file = x });
        const module_piece: ?Piece = if (e.runtime_module) |rt|
            (if (module_at.get(paths[rt.int()]) != null) .{ .module = rt.int() } else null)
        else
            null;
        if (e.selectedRuntime()) |runner| {
            if (module_at.get(paths[runner.module.int()]) == null) return null;
            try entry_edges.append(scratch, .{ .module = runner.module.int() });
        } else if (e.suppliedAs("run") != null) try entry_edges.append(scratch, module_piece orelse return null);
        var start: @FieldType(Hoist, "start") = null;
        if (try e.startData()) |s| {
            if (e.suppliedAs("start") != null) {
                try entry_edges.append(scratch, module_piece orelse return null);
                start = .{ .file = null, .data = s.data };
            } else {
                const x = file_at.get(s.path) orelse return null;
                if (runtime_index != x) try entry_edges.append(scratch, .{ .file = x });
                try files.items[x].keep.append(scratch, "start");
                start = .{ .file = x, .data = s.data };
            }
        }
        try entry_edges.append(scratch, .{ .module = @backingInt(entry.module) });

        const program = try e.programSpecifier();
        for (files.items, 0..) |*f, x| {
            const of_markup = markup_index != null and markup_index.? == x;
            f.read = try Minify.hoistableWith(scratch, f.bytes, f.keep.items, if (of_markup) program else null) orelse return null;
            for (f.keep.items) |name| if (f.read.exportBinding(name) == null) return null;
            f.declined = f.read.declines() != null;
        }
        // A file that reads the runtime module's values is evaluated after
        // the module (`backend.md` §15.1).
        const file_edges = try scratch.alloc([]const Piece, files.items.len);
        @memset(file_edges, &.{});
        for (files.items, 0..) |*f, x| {
            if (f.read.program.len == 0) continue;
            const piece = module_piece orelse return null;
            file_edges[x] = try scratch.dupe(Piece, &.{piece});
        }

        // Post-order, depth first, from the entry file: each piece after
        // everything it imports, each once — ES module evaluation order.
        var order: std.ArrayList(Piece) = .empty;
        {
            const seen_module = try scratch.alloc(bool, slots.len);
            @memset(seen_module, false);
            const seen_file = try scratch.alloc(bool, files.items.len);
            @memset(seen_file, false);
            const Frame = struct { piece: ?Piece, edges: []const Piece, next: usize = 0 };
            var stack: std.ArrayList(Frame) = .empty;
            try stack.append(scratch, .{ .piece = null, .edges = entry_edges.items });
            while (stack.items.len != 0) {
                const top = &stack.items[stack.items.len - 1];
                if (top.next == top.edges.len) {
                    if (top.piece) |p| try order.append(scratch, p);
                    _ = stack.pop();
                    continue;
                }
                const p = top.edges[top.next];
                top.next += 1;
                switch (p) {
                    .module => |i| {
                        if (seen_module[i]) continue;
                        seen_module[i] = true;
                        try stack.append(scratch, .{ .piece = p, .edges = module_edges[i] });
                    },
                    .file => |x| {
                        if (seen_file[x]) continue;
                        seen_file[x] = true;
                        try stack.append(scratch, .{ .piece = p, .edges = file_edges[x] });
                    },
                }
            }
        }

        // Names the one scope holds as written: a top-level binding A2 may
        // not rename, and what a host `import` binds. Each must be unique,
        // and none may be a name another file reads unbound; a file whose
        // would not be keeps a module of its own. Declining a file only
        // removes names, so this settles.
        var settled = false;
        while (!settled) {
            settled = true;
            var owner: std.StringHashMapUnmanaged(struct { file: u32, statement: ?[]const u8 }) = .empty;
            for (order.items) |p| {
                const x = switch (p) {
                    .file => |x| x,
                    .module => continue,
                };
                const f = &files.items[x];
                if (f.declined) continue;
                const refused = try e.claimNames(f, x, &owner);
                if (refused) {
                    f.declined = true;
                    settled = false;
                    break;
                }
            }
            if (!settled) continue;
            var it = owner.iterator();
            while (it.next()) |claimed| {
                for (order.items) |p| {
                    const y = switch (p) {
                        .file => |y| y,
                        .module => continue,
                    };
                    if (y == claimed.value_ptr.file or files.items[y].declined) continue;
                    if (!files.items[y].read.free.contains(claimed.key_ptr.*)) continue;
                    files.items[claimed.value_ptr.file].declined = true;
                    settled = false;
                    break;
                }
                if (!settled) break;
            }
        }

        // A declined file is evaluated before the whole of the one file,
        // not where it stood: that is invisible only when evaluating it does
        // nothing (`Minify.shake`'s roots) and it imports only `node:`
        // built-ins.
        var skip: Rename.Globals.Spellings = .empty;
        for (files.items, 0..) |*f, x| {
            if (!f.declined) {
                var it = f.read.free.keyIterator();
                while (it.next()) |k| try skip.put(scratch, k.*, {});
                for (f.read.tops) |top| if (!top.renamable) try skip.put(scratch, top.name, {});
                for (f.read.imports) |imp| for (imp.names) |n| try skip.put(scratch, n, {});
                continue;
            }
            if (!f.read.inert) return null;
            // A host built-in, as `Minify.Hoisted.declines` reads it
            // (backend.md §9, *Host imports*, amended 2026-10-23).
            for (f.read.imports) |imp| if (!std.mem.startsWith(u8, imp.specifier, "node:") and !std.mem.startsWith(u8, imp.specifier, "cloudflare:")) return null;
            // `run` and `start` are imported from a declined runtime as
            // written, for the harness that reads the entry file's import.
            if (runtime_index == @as(?u32, @intCast(x)) or (start != null and start.?.file == @as(?u32, @intCast(x)))) {
                for ([_][]const u8{ "run", "start" }) |w| {
                    for (files.items) |g| if (!g.declined and g.read.free.contains(w)) return null;
                    try skip.put(scratch, w, {});
                }
            }
        }

        if (e.worker_runtime != null) for (files.items, 0..) |f, i| {
            if (f.declined or f.read.imports.len != 0) return null;
            if (runtime_index == @as(?u32, @intCast(i)) and f.read.exportBinding("flush") != null) return null;
            // The bootstrap lives outside the body's try scope. Its bindings
            // must not shadow a hand-written file's free host names.
            for ([_][]const u8{ "report", "pending", "hold" }) |name| {
                if (f.read.free.contains(name)) return null;
            }
        };

        return .{
            .entry = entry,
            .files = files.items,
            .order = order.items,
            .runtime = runtime_index,
            .start = start,
            .skip = skip,
            .host_imports = module_hosts,
        };
    }

    /// The bare host globals (`Rename.bare_globals`) some file joining the
    /// one scope binds at its top level as written — a declaration A2 may
    /// not rename, or what a host `import` binds (`import process from
    /// "node:process"`). Emitted code writes those as `globalThis.x`, since
    /// its bare name would be that binding. A renamed binding is an ordinal,
    /// and no ordinal spells a bare global.
    fn bareBlocked(e: *Emitter, h: *const Hoist) ![]const []const u8 {
        var out: std.ArrayList([]const u8) = .empty;
        for (h.files) |f| {
            if (f.declined) continue;
            for (f.read.tops) |top| {
                if (!top.renamable and Rename.isBareGlobal(top.name)) try out.append(e.scratch, top.name);
            }
            for (f.read.imports) |imp| for (imp.names) |n| {
                if (Rename.isBareGlobal(n)) try out.append(e.scratch, n);
            };
        }
        return out.items;
    }

    /// Put the names hoisted file `f` holds as written into `owner`, or say
    /// that it cannot join the one scope: one is already another file's, or
    /// an alias would copy a binding the file assigns.
    fn claimNames(e: *Emitter, f: *const HandFile, x: u32, owner: anytype) !bool {
        const scratch = e.scratch;
        for (f.read.tops) |top| {
            if (!top.renamable) {
                if (owner.get(top.name)) |o| if (o.file != x) return true;
                try owner.put(scratch, top.name, .{ .file = x, .statement = null });
            }
        }
        // An import of an export under a name the binding does not take is
        // `let <name>=<binding>` after the file: a copy, which a binding
        // the file assigns would not track.
        for (f.uses.items) |u| {
            const binding = f.read.exportBinding(u.name).?;
            const renamed = for (f.read.tops) |top| {
                if (std.mem.eql(u8, top.name, binding)) break top.renamable;
            } else false;
            const aliased = !renamed or !f.primary(binding).?.eql(u.local);
            if (!aliased) continue;
            const assigned = f.read.assigned orelse return true;
            if (assigned.contains(binding)) return true;
        }
        for (f.read.imports) |imp| {
            const t = f.read.tokens;
            const statement = f.bytes[t[imp.unit.start].start..t[imp.unit.end - 1].end];
            for (imp.names) |n| {
                if (owner.get(n)) |o| if (o.file != x and !(o.statement != null and std.mem.eql(u8, o.statement.?, statement))) return true;
                try owner.put(scratch, n, .{ .file = x, .statement = statement });
            }
        }
        return false;
    }

    /// §9 item 2's whole-program table for a scope-hoisted build. The
    /// emitted modules' names first, module by module in the one file's
    /// order and each in print order, exactly as a multi-file build numbers
    /// them; then each hand-written file's top-level bindings, file by file
    /// in that order and each file in source order. A binding an emitted
    /// module imports is spelled as the name it is imported as, and that
    /// name, numbered with its importer, avoids every name the binding's
    /// file keeps as written (`Globals.internAvoiding`), as every other
    /// binding of the file does. Measured on the benchmark app, emitted
    /// names first is 30 brotli bytes smaller than numbering every piece in
    /// place, and a file's own order 30 smaller than A2's most-used-first
    /// (research 41 §8).
    fn numberHoisted(e: *Emitter, slots: []ModuleSlot, h: *Hoist) !void {
        e.globals.skip = &h.skip;
        const shared = try e.shareNullaries(slots, h);
        var avoid: std.AutoHashMapUnmanaged(Rename.Globals.Key, *const Rename.Globals.Spellings) = .empty;
        for (h.files) |*f| {
            if (f.declined) continue;
            for (f.read.tops) |top| {
                if (!top.renamable) continue;
                if (f.primary(top.name)) |n| try avoid.put(e.scratch, Rename.Globals.key(n), &f.read.taken);
            }
            // A runtime module's value the file reads by its own name is
            // spelled in the file as the declaration is in the one scope,
            // so it avoids what the file keeps as written, too.
            if (e.runtime_module) |module| for (f.read.program) |imp| for (imp.names) |n| {
                try avoid.put(e.scratch, Rename.Globals.key(try e.moduleName(module, n.name)), &f.read.taken);
            };
        }
        for (h.order) |p| switch (p) {
            .module => |i| {
                const slot = &slots[i];
                for (slot.met) |n| {
                    const name = try e.poolName(slot, n);
                    // A nullary constant another module declared first is
                    // that constant (`shareNullaries`): its name's ordinal.
                    // A module may meet a later module's copy of it before
                    // the first module is numbered, when a copy across
                    // modules (`backend.md` §9, *Slice 9 across a call*)
                    // wrote that name into it (#947): the first is numbered
                    // then.
                    if (shared.get(Rename.Globals.key(name))) |first| {
                        const ordinal = try e.globals.internAvoiding(e.scratch, first, avoid.get(Rename.Globals.key(first)));
                        try e.globals.map.put(e.scratch, Rename.Globals.key(name), ordinal);
                        continue;
                    }
                    _ = try e.globals.internAvoiding(e.scratch, name, avoid.get(Rename.Globals.key(name)));
                }
            },
            .file => {},
        };
        for (h.order) |p| switch (p) {
            .module => {},
            .file => |x| {
                const f = &h.files[x];
                if (f.declined) continue;
                if (e.runtime_module) |module| for (f.read.program) |imp| for (imp.names) |n| {
                    const ordinal = e.globals.lookup(try e.moduleName(module, n.name)) orelse continue;
                    var buf: [8]u8 = undefined;
                    try f.forced.put(e.scratch, n.name, try e.scratch.dupe(u8, Rename.spell(ordinal, &buf)));
                };
                for (f.read.tops) |top| {
                    if (!top.renamable) continue;
                    const name = f.primary(top.name) orelse try e.hoistedName(x, top.name);
                    const ordinal = try e.globals.internAvoiding(e.scratch, name, &f.read.taken);
                    var buf: [8]u8 = undefined;
                    try f.forced.put(e.scratch, top.name, try e.scratch.dupe(u8, Rename.spell(ordinal, &buf)));
                }
            },
        };
    }

    /// `backend.md` §4, *A nullary constructor is one object*, amended
    /// 2026-10-24 (#916): in the one scope-hoisted file, the constant of an
    /// imported nullary constructor — `<Module>$<Declaring$Module>$<Ctor>`,
    /// which each module that builds one declares — is declared once, by the
    /// first module in the file's order that keeps it, and every later
    /// module's declaration of it is dropped and its name is the first one's.
    /// The kept literal covers every copy (including after field pruning),
    /// the first is evaluated before every later module,
    /// and values are immutable, so each use reads an equal value, as one
    /// module's uses already share one. The answer maps each dropped name's
    /// key to the first declaration's name.
    fn shareNullaries(e: *Emitter, slots: []ModuleSlot, h: *const Hoist) !std.AutoHashMapUnmanaged(Rename.Globals.Key, JsIr.Name) {
        const Copy = struct { name: JsIr.Name, module: usize, stmt: JsIr.Node.Index, value: JsIr.Node.Index };
        const interner = &e.session.interner;
        var groups: std.StringHashMapUnmanaged(std.ArrayList(Copy)) = .empty;
        var shared: std.AutoHashMapUnmanaged(Rename.Globals.Key, JsIr.Name) = .empty;
        for (h.order) |p| switch (p) {
            .file => {},
            .module => |i| {
                const slot = &slots[i];
                const lowered = &(slot.lowered orelse continue);
                const ir = &lowered.ir;
                for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
                    if (ir.tag(stmt) != .const_decl or slot.plan.isDropped(stmt)) continue;
                    const d = ir.data(stmt);
                    const value: JsIr.Node.Index = @fromBackingInt(@intCast(d.rhs));
                    if (!nullaryLiteral(ir, value)) continue;
                    const name = try e.poolName(slot, @fromBackingInt(@intCast(d.lhs)));
                    if (name.module == .none or !importedNullaryBase(interner.slice(name.base))) continue;
                    // Property names must compare in the shared pool too.
                    for (ir.extraSlice(JsIr.inlineRange(ir.data(value)), JsIr.Node.Index)) |prop| {
                        _ = try e.poolName(slot, @fromBackingInt(@intCast(ir.data(prop).lhs)));
                    }
                    const group = try groups.getOrPut(e.scratch, interner.slice(name.base));
                    if (!group.found_existing) group.value_ptr.* = .empty;
                    try group.value_ptr.append(e.scratch, .{ .name = name, .module = i, .stmt = stmt, .value = value });
                }
            },
        };
        var it = groups.valueIterator();
        while (it.next()) |group| {
            const copies = group.items;
            if (copies.len < 2) continue;
            var fullest: usize = 0;
            var most_fields: usize = 0;
            for (copies, 0..) |candidate, ci| {
                const ir = &slots[candidate.module].lowered.?.ir;
                const count = ir.extraSlice(JsIr.inlineRange(ir.data(candidate.value)), JsIr.Node.Index).len;
                // A covering copy must be one of the largest. Two largest
                // copies can cover each other only if their fields agree,
                // so one deterministic choice and one coverage pass suffice.
                if (count > most_fields or (count == most_fields and std.mem.order(u8, interner.slice(candidate.name.module.unwrap().?), interner.slice(copies[fullest].name.module.unwrap().?)) == .lt)) {
                    fullest = ci;
                    most_fields = count;
                }
            }
            const chosen = copies[fullest];
            const chosen_ir = &slots[chosen.module].lowered.?.ir;
            const covered = for (copies) |other| {
                if (!nullaryCovers(chosen_ir, chosen.value, &slots[other.module].lowered.?.ir, other.value)) break false;
            } else true;
            if (!covered) continue;
            const kept = copies[0];
            // Keep the earliest declaration's position, so an earlier use
            // cannot read a later module's uninitialised constant. Its
            // initializer is the deterministically chosen covering literal.
            if (chosen.module != kept.module or chosen.value != kept.value) {
                try e.copyNullaryLiteral(&slots[kept.module], kept.value, &slots[chosen.module], chosen.value);
            }
            const kept_ir = &slots[kept.module].lowered.?.ir;
            for (copies[1..]) |copy| {
                const slot = &slots[copy.module];
                if (std.debug.runtime_safety) std.debug.assert(nullaryCovers(kept_ir, kept.value, &slot.lowered.?.ir, copy.value));
                const words: []u32 = @constCast(slot.plan.dropped);
                if (copy.stmt.int() / 32 >= words.len) continue;
                try shared.put(e.scratch, Rename.Globals.key(copy.name), kept.name);
                words[copy.stmt.int() / 32] |= @as(u32, 1) << @intCast(copy.stmt.int() % 32);
            }
        }
        return shared;
    }

    /// Move a small literal between modules, keeping every index and byte
    /// offset local to its owner. Allocate each column once for the copy.
    fn copyNullaryLiteral(e: *Emitter, dst: *ModuleSlot, target: JsIr.Node.Index, src: *ModuleSlot, value: JsIr.Node.Index) !void {
        const ir = &dst.lowered.?.ir;
        const source = &src.lowered.?.ir;
        const props = source.extraSlice(JsIr.inlineRange(source.data(value)), JsIr.Node.Index);
        const names_at = ir.names.len;
        const bytes_at = ir.string_bytes.len;
        const extra_at = ir.extra.len;
        var bytes_len: usize = 0;
        for (props) |prop| {
            const v: JsIr.Node.Index = @fromBackingInt(@intCast(source.data(prop).rhs));
            if (source.tag(v) == .string or source.tag(v) == .number) bytes_len += source.bytes(v).len;
        }
        ir.names = try e.gpa.realloc(@constCast(ir.names), names_at + props.len);
        ir.string_bytes = try e.gpa.realloc(@constCast(ir.string_bytes), bytes_at + bytes_len);
        ir.extra = try e.gpa.realloc(@constCast(ir.extra), extra_at + props.len);
        var nodes = ir.nodes.toMultiArrayList();
        try nodes.ensureUnusedCapacity(e.gpa, props.len * 2);
        defer ir.nodes = nodes.slice();
        var at = bytes_at;
        for (props, 0..) |prop, i| {
            const d = source.data(prop);
            @constCast(ir.names)[names_at + i] = source.name(@fromBackingInt(@intCast(d.lhs)));
            const v: JsIr.Node.Index = @fromBackingInt(@intCast(d.rhs));
            var data: JsIr.Node.Data = .{ .lhs = 0, .rhs = 0 };
            if (source.tag(v) == .string or source.tag(v) == .number) {
                const bytes = source.bytes(v);
                @memcpy(@constCast(ir.string_bytes)[at..][0..bytes.len], bytes);
                data = .{ .lhs = @intCast(at), .rhs = @intCast(bytes.len) };
                at += bytes.len;
            }
            const vi: u32 = @intCast(nodes.len);
            nodes.appendAssumeCapacity(.{ .tag = source.tag(v), .pos = JsIr.Node.no_pos, .data = data });
            @constCast(ir.extra)[extra_at + i] = @intCast(nodes.len);
            nodes.appendAssumeCapacity(.{ .tag = .property, .pos = JsIr.Node.no_pos, .data = .{ .lhs = @intCast(names_at + i), .rhs = vi } });
        }
        nodes.items(.data)[target.int()] = .{ .lhs = @intCast(extra_at), .rhs = @intCast(extra_at + props.len) };
    }

    /// The table's key for a hand-written top-level binding nothing imports:
    /// qualified by `$hoist$<file>`, which no module name can spell.
    fn hoistedName(e: *Emitter, x: u32, binding: []const u8) !JsIr.Name {
        const interner = &e.session.interner;
        const module = try interner.getOrPut(e.gpa, try std.fmt.allocPrint(e.scratch, "$hoist${d}", .{x}));
        return JsIr.Name.qualified(module, try interner.getOrPut(e.gpa, binding));
    }

    /// Write the one file: host `import`s, then an `import` of each declined
    /// file, then every piece in evaluation order — a hoisted file followed
    /// by the aliases its imports need — then the entry file's own calls,
    /// then an `export` of whatever else of the program runtime survived.
    fn linkHoisted(e: *Emitter, slots: []ModuleSlot, h: *Hoist) !void {
        const scratch = e.scratch;
        const mapped = e.map_root != null;
        const printed = try scratch.alloc(?Minify.Printed, h.files.len);
        @memset(printed, null);
        const marks = try scratch.alloc(Minify.Marks, h.files.len);
        @memset(marks, .{});
        for (h.order) |p| switch (p) {
            .file => |x| if (!h.files[x].declined) {
                const f = &h.files[x];
                printed[x] = try Minify.printHoisted(scratch, &f.read, &f.forced, if (mapped and f.mapped) &marks[x] else null);
            },
            .module => {},
        };

        var out: std.ArrayList(u8) = .empty;
        var seen: std.StringHashMapUnmanaged(void) = .empty;
        for (h.order) |p| switch (p) {
            .file => |x| if (printed[x]) |pr| for (pr.imports) |text| {
                if ((try seen.getOrPut(scratch, text)).found_existing) continue;
                try appendJoined(scratch, &out, text, false);
            },
            // An emitted module's `Js.module` imports (`boundary.md` §4.2),
            // spelled as the one scope spells the binding.
            .module => |i| for (h.host_imports[i]) |imp| {
                const ordinal = e.globals.lookup(imp.name) orelse unreachable;
                var short: [8]u8 = undefined;
                const text = try std.fmt.allocPrint(scratch, "import*as {s} from\"{s}\";", .{ Rename.spell(ordinal, &short), imp.specifier });
                if ((try seen.getOrPut(scratch, text)).found_existing) continue;
                try appendJoined(scratch, &out, text, false);
            },
        };
        for (h.order) |p| switch (p) {
            .file => |x| if (h.files[x].declined) try e.importDeclined(&out, h, x),
            .module => {},
        };

        if (e.worker_runtime != null) {
            try e.workerPrelude(&out);
            try out.appendSlice(scratch, "try {\n");
        }

        // §11.2, *The join*: each module's marks become a stretch of the
        // one file's map, and everything else the file holds is unmapped.
        var stretches: std.ArrayList(SourceMap.Stretch) = .empty;
        var sources: std.ArrayList(SourceMap.Source) = .empty;
        var far_sources: FarSources = .{
            .alloc = scratch,
            .sources = &sources,
            .base = 0,
            .of = try scratch.alloc(u32, slots.len),
            .map_file = try std.fmt.allocPrint(scratch, "{s}.map", .{e.options.platform.entry}),
        };
        @memset(far_sources.of, SourceMap.Stretch.unmapped);
        for (h.order) |p| switch (p) {
            .module => |i| if (slots[i].text) |text| {
                if (mapped) try e.mapStretch(&stretches, &far_sources, &slots[i], i, out.items.len);
                try appendJoined(scratch, &out, text, true);
            },
            .file => |x| if (printed[x]) |pr| {
                const f = &h.files[x];
                if (mapped) try e.mapHandStretch(&stretches, &sources, f, &marks[x], out.items.len);
                try appendJoined(scratch, &out, pr.body, false);
                var aliased: std.ArrayList(JsIr.Name) = .empty;
                for (f.uses.items) |u| {
                    const binding = f.read.exportBinding(u.name).?;
                    if (f.forced.contains(binding) and f.primary(binding).?.eql(u.local)) continue;
                    const already = for (aliased.items) |a| {
                        if (a.eql(u.local)) break true;
                    } else false;
                    if (already) continue;
                    // The aliases are the link step's bytes, unmapped.
                    if (mapped and aliased.items.len == 0) try stretches.append(scratch, .{ .start = @intCast(out.items.len), .source = SourceMap.Stretch.unmapped });
                    try out.appendSlice(scratch, if (aliased.items.len == 0) "const " else ",");
                    try aliased.append(scratch, u.local);
                    var buf: [8]u8 = undefined;
                    try out.appendSlice(scratch, Rename.spell(e.globals.lookup(u.local).?, &buf));
                    try out.append(scratch, '=');
                    try out.appendSlice(scratch, f.spelling(binding));
                }
                if (aliased.items.len != 0) try out.appendSlice(scratch, ";");
            },
        };

        // The entry file's calls, by the names the bindings have here.
        if (mapped) try stretches.append(scratch, .{ .start = @intCast(out.items.len), .source = SourceMap.Stretch.unmapped });
        const runtime: ?*HandFile = if (h.runtime) |x| &h.files[x] else null;
        // `main` is a declaration of an emitted module, so the table has it.
        const main_name = e.entryName(h.entry) orelse unreachable;
        // The prerender tree's entry runs nothing (`prerender.md` §5.1).
        if (e.options.prerender == .tree) {
            try out.appendSlice(scratch, try e.prerenderExports(main_name));
        } else if (h.start) |s| {
            const callee = if (s.file) |x| blk: {
                const f = &h.files[x];
                break :blk if (f.declined) "start" else f.spelling(f.read.exportBinding("start").?);
            } else try e.moduleSpelling(e.runtime_module.?, "start");
            try out.print(scratch, "{s}({s});", .{ callee, s.data });
        }
        try e.workerHostBridge(&out, true);
        if (e.options.prerender != .tree) {
            const run_name = if (e.entryRun()) |runner|
                try e.moduleSpelling(runner.module, "run")
            else if (runtime.?.declined) "run" else runtime.?.spelling(runtime.?.read.exportBinding("run").?);
            if (e.exportsProgram()) {
                // `boundary.md` §9.12 (c): the hoisted file exports what `run`
                // returns. The bindings are longer than any short name `Rename`
                // spells (8 characters at most), so no hoisted declaration can
                // take them.
                const prog = entry_program_binding;
                const exp = entry_export_binding;
                try out.print(scratch, "const {s}={s}({s});export default {s}.default;", .{ prog, run_name, main_name, prog });
                for (e.options.platform.entry_exports, 0..) |name, i| {
                    try out.print(scratch, "const {s}{d}={s}.exports(\"{s}\");export{{{s}{d} as {s}}};", .{ exp, i, prog, name, exp, i, name });
                }
            } else try out.print(scratch, "{s}({s});", .{ run_name, main_name });
        }

        if (e.worker_runtime != null) {
            try out.appendSlice(scratch, "\n");
            try e.workerFinally(&out);
        }

        // The program runtime's `flush` (§15.11) is the page's to call, not
        // the program's: a test harness (`tests/browser/driver.mjs`) or an
        // embedding page flushes a render at once through it. It stays an
        // export of the module the page loads, which is now this one, when
        // the runtime's render loop kept it — or the runtime module's, when
        // it supplies `flush` and something reached it. A listed name may
        // therefore not be `flush` (`checkEntryExports`): the two exports
        // would share the file, and a module that exports one name twice
        // does not load.
        if (e.suppliedAs("flush") != null) {
            if (e.globals.lookup(try e.moduleName(e.runtime_module.?, "flush"))) |ordinal| {
                var buf: [8]u8 = undefined;
                try out.print(scratch, "export{{{s} as flush}};", .{Rename.spell(ordinal, &buf)});
            }
        } else if (runtime) |r| if (!r.declined) if (r.read.exportBinding("flush")) |binding| {
            const spelled = r.spelling(binding);
            if (std.mem.eql(u8, spelled, "flush"))
                try out.appendSlice(scratch, "export{flush};")
            else
                try out.print(scratch, "export{{{s} as flush}};", .{spelled});
        };
        // The page's unmount (`boundary.md` §9.4.5, amended 2026-10-17),
        // the runtime module's, exported as `flush` is. Only a markup
        // runtime module supplies `stop`, and the exports mode refuses a
        // markup runtime module, so no listed name can meet it: `stop`
        // stays listable.
        if (e.suppliedAs("stop") != null) {
            if (e.globals.lookup(try e.moduleName(e.runtime_module.?, "stop"))) |ordinal| {
                var buf: [8]u8 = undefined;
                try out.print(scratch, "export{{{s} as stop}};", .{Rename.spell(ordinal, &buf)});
            }
        }
        // One line, the pieces joined with no newline between them
        // (`appendJoined`), and a newline at the end of the file.
        if (out.items.len != 0 and out.items[out.items.len - 1] != '\n') try out.append(scratch, '\n');
        if (mapped) {
            const entry = e.options.platform.entry;
            try out.print(scratch, "//# sourceMappingURL={s}.map\n", .{std.fs.path.basenamePosix(entry)});
            const map = try SourceMap.writeJoined(e.gpa, scratch, .{
                .file = std.fs.path.basenamePosix(entry),
                .generated = out.items,
                .sources = sources.items,
                .stretches = stretches.items,
                .end_line = true,
            });
            try e.produceOwned(try std.fmt.allocPrint(scratch, "{s}.map", .{entry}), map, try e.manifestPath());
        }
        try e.produce(e.options.platform.entry, out.items, try e.manifestPath());
    }

    /// §11.2, *The join*: the stretch of the one file that module `i`'s
    /// bytes take from `start`, and its sources, named from the entry
    /// file's map. A module has an entry in `sources` when a mark maps to
    /// it: its own, or a row of another module's `far` (*Deferred* item 2,
    /// amended 2026-11-04). A module with no mark maps nothing, so its bytes
    /// are an unmapped stretch.
    fn mapStretch(
        e: *Emitter,
        stretches: *std.ArrayList(SourceMap.Stretch),
        far_sources: *FarSources,
        slot: *const ModuleSlot,
        i: u32,
        start: usize,
    ) Allocator.Error!void {
        if (slot.marks.len == 0) return stretches.append(e.scratch, .{ .start = @intCast(start), .source = SourceMap.Stretch.unmapped });
        var own: u32 = SourceMap.Stretch.unmapped;
        for (slot.marks) |m| if (m.source & SourceMap.Mapping.far_bit == 0) {
            own = try e.mapSource(far_sources, i);
            break;
        };
        try stretches.append(e.scratch, .{
            .start = @intCast(start),
            .source = own,
            .mappings = slot.marks,
            .names = slot.mark_names,
            .far = try e.farRows(far_sources, slot.mark_far, slot.marks),
        });
    }

    /// The sources of one map that a module's marks name (§11.2, *Deferred*
    /// item 2, amended 2026-11-04): each module's entry, added the first
    /// time a mark maps to it.
    const FarSources = struct {
        alloc: Allocator,
        sources: *std.ArrayList(SourceMap.Source),
        /// The map's index of `sources.items[0]`.
        base: u32,
        /// Per module (graph index): its index in the map, or `unmapped`.
        of: []u32,
        /// The map's path in the output tree, which the URLs are relative to.
        map_file: []const u8,
    };

    /// Module `module`'s index in the map of `fs`, its entry added when it
    /// has none.
    fn mapSource(e: *Emitter, fs: *FarSources, module: u32) Allocator.Error!u32 {
        if (fs.of[module] != SourceMap.Stretch.unmapped) return fs.of[module];
        const store = &e.session.store;
        const file = e.graph().moduleFile(@fromBackingInt(module));
        try fs.sources.append(fs.alloc, .{
            .url = try e.sourceUrlWith(fs.alloc, e.map_root.?, fs.map_file, file),
            .text = store.bytes(file),
            .line_starts = store.lineStarts(file),
        });
        fs.of[module] = fs.base + @as(u32, @intCast(fs.sources.items.len - 1));
        return fs.of[module];
    }

    /// `far`'s rows as `SourceMap.Stretch.far`: each row a mark names, by
    /// its module's entry in the map; every other row `unmapped`.
    fn farRows(e: *Emitter, fs: *FarSources, far: []const JsIr.FarPos, marks: []const SourceMap.Mapping) Allocator.Error![]const SourceMap.Stretch.Far {
        if (far.len == 0) return &.{};
        const rows = try fs.alloc.alloc(SourceMap.Stretch.Far, far.len);
        @memset(rows, .{});
        for (marks) |m| {
            if (m.source & SourceMap.Mapping.far_bit == 0) continue;
            const row = m.source & ~SourceMap.Mapping.far_bit;
            if (rows[row].source != SourceMap.Stretch.unmapped) continue;
            rows[row] = .{ .source = try e.mapSource(fs, far[row].module), .offset = far[row].offset };
        }
        return rows;
    }

    /// §11.2, *Hand-written JavaScript* (amended 2026-11-04): the stretch of
    /// the one file that hand-written file `f`'s body takes from `start`,
    /// and its `.js` source. A body with no mark, or the derived-comparison
    /// engine's, is an unmapped stretch with no source.
    fn mapHandStretch(
        e: *Emitter,
        stretches: *std.ArrayList(SourceMap.Stretch),
        sources: *std.ArrayList(SourceMap.Source),
        f: *const HandFile,
        marks: *const Minify.Marks,
        start: usize,
    ) Allocator.Error!void {
        if (marks.list.items.len == 0) return stretches.append(e.scratch, .{ .start = @intCast(start), .source = SourceMap.Stretch.unmapped });
        const map_file = try std.fmt.allocPrint(e.scratch, "{s}.map", .{e.options.platform.entry});
        try sources.append(e.scratch, .{
            .url = try e.assetUrl(e.map_root.?, map_file, f.origin),
            .text = f.bytes,
            .line_starts = try handLineStarts(e.scratch, f.bytes),
        });
        try stretches.append(e.scratch, .{
            .start = @intCast(start),
            .source = @intCast(sources.items.len - 1),
            .mappings = marks.list.items,
            .names = marks.names.items,
        });
    }

    /// Append one piece of the one file without the newline it ends with,
    /// when nothing can read that newline: after a `;`, and after the `}`
    /// of an emitted module, whose every statement the printer ends
    /// explicitly (`backend.md` §9 item 3, amended 2026-10-02). A
    /// hand-written file's last `}` may end an expression that automatic
    /// semicolon insertion ends at that newline, and keeps it.
    fn appendJoined(scratch: Allocator, out: *std.ArrayList(u8), text: []const u8, emitted: bool) Allocator.Error!void {
        var piece = text;
        if (piece.len >= 2 and piece[piece.len - 1] == '\n') {
            const last = piece[piece.len - 2];
            if (last == ';' or (emitted and last == '}')) piece = piece[0 .. piece.len - 1];
        }
        try out.appendSlice(scratch, piece);
    }

    /// A declined file keeps its module, written as the multi-file layout
    /// writes it, and the one file imports from it what the build uses.
    fn importDeclined(e: *Emitter, out: *std.ArrayList(u8), h: *const Hoist, x: u32) !void {
        const scratch = e.scratch;
        const f = &h.files[x];
        try e.produceHandWritten(f.out, .{ .text = f.bytes, .mapped = f.mapped }, f.origin, f.keep.items);
        // `run` and `start` in a statement of their own, in the form the
        // multi-file entry file writes and `tests/browser/driver.mjs` reads.
        const runs = h.runtime == x;
        const starts = h.start != null and h.start.?.file == x;
        // On a line of its own, which is how the driver finds it.
        if ((runs or starts) and out.items.len != 0 and out.items[out.items.len - 1] != '\n') try out.append(scratch, '\n');
        if (runs or starts) try out.print(scratch, "import{{{s}{s}{s}}}from\"./{s}\";\n", .{
            if (runs) "run" else "",
            if (runs and starts) "," else "",
            if (starts) "start" else "",
            f.out,
        });
        var done: std.ArrayList(JsIr.Name) = .empty;
        for (f.uses.items) |u| {
            const already = for (done.items) |d| {
                if (d.eql(u.local)) break true;
            } else false;
            if (already) continue;
            try out.appendSlice(scratch, if (done.items.len == 0) "import{" else ",");
            try done.append(scratch, u.local);
            var buf: [8]u8 = undefined;
            try out.print(scratch, "{s} as {s}", .{ u.name, Rename.spell(e.globals.lookup(u.local).?, &buf) });
        }
        if (done.items.len != 0) try out.print(scratch, "}}from\"./{s}\";", .{f.out});
    }

    /// Every whole-program name some file of the build imports, into
    /// `imported`: each `import` of another EMITTED module (a specifier
    /// whose two halves are one name; a sibling's are not, and its exports
    /// are hand-written), and `main`, which the entry file imports by hand
    /// (`emitEntry`). In an application build nothing else can import a
    /// module — the output tree is the program — so an export outside this
    /// set is bytes no one can ask for. After `numberGlobals`, so every
    /// name has its ordinal and its session symbol.
    /// The names the build imports from a hand-written file: an `import`
    /// specifier whose imported name is not its local one is a sibling's
    /// export (`import { add as Basics$add } from "./Basics.foreign.mjs"`)
    /// or the platform runtime's; an import from an emitted module carries
    /// the one name on both sides. §9 item 6 prints no such name in place
    /// of a forwarding arrow: a hand-written function may read `arguments`
    /// or `this`, and a host holding the value may call it with more
    /// arguments than the lambda took (`Print.resolve`). Every release
    /// path, hoisted or not, `--library` or not.
    fn markHandWritten(e: *Emitter, slots: []ModuleSlot, todo: []const u32) Allocator.Error!void {
        e.hand_written = try .initEmpty(e.scratch, e.globals.next);
        for (todo) |i| {
            const slot = &slots[i];
            const lowered = &(slot.lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            const ir = &lowered.ir;
            for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
                if (ir.tag(stmt) != .import_stmt) continue;
                const imp = ir.extraData(@fromBackingInt(@intCast(ir.data(stmt).lhs)), JsIr.Import);
                for (ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| {
                    if (spec.imported == spec.local) continue;
                    const ordinal = e.globals.lookup(ir.name(spec.local)) orelse continue;
                    e.hand_written.set(ordinal);
                }
            }
        }
    }

    fn markImported(e: *Emitter, slots: []ModuleSlot, todo: []const u32, entry: ?Entry) Allocator.Error!void {
        e.imported = try .initEmpty(e.scratch, e.globals.next);
        for (todo) |i| {
            const slot = &slots[i];
            const lowered = &(slot.lowered orelse continue);
            if (lowered.diagnostics.len != 0) continue;
            const ir = &lowered.ir;
            for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
                if (ir.tag(stmt) != .import_stmt) continue;
                const imp = ir.extraData(@fromBackingInt(@intCast(ir.data(stmt).lhs)), JsIr.Import);
                for (ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| {
                    if (spec.imported != spec.local) continue;
                    const ordinal = e.globals.lookup(ir.name(spec.local)) orelse continue;
                    e.imported.set(ordinal);
                }
            }
        }
        if (entry != null) if (e.selectedRuntime()) |runner| {
            if (e.globals.lookup(try e.moduleName(runner.module, "run"))) |ordinal| e.imported.set(ordinal);
        };
        if (e.workerHostClient()) |client| {
            if (e.globals.lookup(try e.moduleName(client, "installHostStop"))) |ordinal| e.imported.set(ordinal);
        }
        // What the markup runtime and the entry file import from the
        // runtime module (`backend.md` §15.1, *The runtime module*).
        if (e.runtime_module) |module| {
            var names: std.ArrayList([]const u8) = .empty;
            try names.appendSlice(e.scratch, e.program_uses);
            if (e.workerHostModule() == module) try names.appendSlice(e.scratch, &.{ "workerStop", "workerStopped" });
            if (entry != null) for ([_][]const u8{ "run", "start", "flush", "stop" }) |w| {
                if (e.suppliedAs(w) != null) try names.append(e.scratch, w);
            };
            for (names.items) |n| {
                if (e.globals.lookup(try e.moduleName(module, n))) |ordinal| e.imported.set(ordinal);
            }
        }
        if (entry) |at| {
            const b = e.bir(at.module);
            if (at.decl.int() < b.decls.len) {
                if (e.globals.lookup(.{
                    .module = e.graph().moduleName(at.module).toOptional(),
                    .base = b.symbol(b.decls[at.decl.int()].name),
                    .tag = JsIr.Name.no_tag,
                })) |ordinal| e.imported.set(ordinal);
            }
        }
    }

    /// Whether a module's only survivors are markup primitives: each is the
    /// markup runtime's export and not the module's (`boundary.md` §9.3),
    /// so the module has nothing to write and nothing imports it.
    fn onlyPrimitivesLive(e: *Emitter, m: Graph.Index) bool {
        const live = e.live.of(m);
        // A suspendable twin is a body to write, even when its direct body
        // is not.
        if (live.derived.count() != 0 or live.schemas.count() != 0 or live.twins.count() != 0) return false;
        for (e.bir(m).decls, 0..) |d, index| {
            if (live.decl(index) and d.kind != .vocab_markup) return false;
        }
        return true;
    }

    /// The most threads emit may use: the build's `--jobs`, but no more
    /// than there are modules.
    fn workerCount(e: *Emitter) usize {
        return @min(e.session.options.jobs, @max(e.graph().count(), 1));
    }

    /// The threads one round can keep busy: one per `per` units of `work`,
    /// so a small project does not pay for threads it cannot keep busy.
    /// An explicit `--jobs` above 1 still gets two, so that asking for a
    /// parallel emit always runs one, whatever the project's size.
    fn wanted(e: *const Emitter, work: usize, per: usize) usize {
        const by_work = std.math.divCeil(usize, work, per) catch unreachable;
        return @max(@as(usize, if (e.session.options.size_by_work) 1 else 2), by_work);
    }

    /// `Spec.Parallel` on the emit workers: the combined solver's
    /// extraction (`backend.md` §9, *The combined solver — Where it runs*),
    /// one module per item, in the worker's `module` arena.
    const SpecWorkers = struct {
        e: *Emitter,

        fn run(
            context: *anyopaque,
            items: []const u32,
            work: usize,
            task: *const anyopaque,
            call: *const fn (task: *const anyopaque, scratch: Allocator, item: u32) Allocator.Error!void,
        ) Allocator.Error!void {
            const sw: *SpecWorkers = @ptrCast(@alignCast(context));
            const Job = struct {
                task: *const anyopaque,
                call: *const fn (task: *const anyopaque, scratch: Allocator, item: u32) Allocator.Error!void,

                fn each(j: @This(), w: *Worker, item: u32) Allocator.Error!void {
                    return j.call(j.task, w.module.allocator(), item);
                }
            };
            // Threads by the nodes to extract, as the other rounds size
            // theirs: each keeps its scratch for the rest of the phase.
            try sw.e.pool.run(items, Job{ .task = task, .call = call }, Job.each, sw.e.wanted(work, nodes_per_extractor));
        }
    };

    /// One emit worker's own memory. Nothing in it is shared: a worker
    /// reads the session and writes the slot of the item it took.
    const Worker = struct {
        /// Index into the profile's per-thread buffers.
        tid: u32,
        /// One item's working memory, reset before the next: nothing a
        /// module builds on the way to its bytes outlives it.
        module: Arena = .init(std.heap.page_allocator),
        /// What one round hands a later one: what a lowering reports beyond
        /// its tree, and under `--release` what lowering hands printing.
        kept: Arena = .init(std.heap.page_allocator),
        /// The reachability edges this worker built, until the build's
        /// last walk (`Emitter.walk`).
        edges: Arena = .init(std.heap.page_allocator),
        failure: ?Allocator.Error = null,
    };

    /// The emit phase's threads: the calling one and up to `jobs - 1` more,
    /// spawned the first time a round wants them, and kept for every
    /// round of the phase — the reachability edges, lowering, `--release`'s
    /// printing and the writes. Each is spawned with the stack every tree
    /// walk in the compiler gets (`Session.check_stack_size`), because
    /// lowering and printing recurse on expression depth.
    const Workers = struct {
        gpa: Allocator,
        io: Io,
        workers: []Worker,
        threads: std.ArrayList(std.Thread) = .empty,
        /// A spawn failed once: the phase goes on with the threads it has.
        spawn_failed: bool = false,
        mutex: Io.Mutex = .init,
        /// Signalled when a round starts, and to leave.
        start: Io.Condition = .init,
        /// Signalled by the last spawned thread to finish a round.
        done: Io.Condition = .init,
        /// Bumped once per round: a thread that has done round `r` waits
        /// for `r + 1`.
        round: u32 = 0,
        /// Spawned threads still in the current round.
        busy: usize = 0,
        quit: bool = false,
        job: Job = undefined,

        const Job = struct {
            context: *const anyopaque,
            call: *const fn (context: *const anyopaque, w: *Worker, item: u32) Allocator.Error!void,
            items: []const u32,
            next: std.atomic.Value(u32),
        };

        fn init(gpa: Allocator, io: Io, n: usize) Allocator.Error!Workers {
            const workers = try gpa.alloc(Worker, @max(n, 1));
            for (workers, 0..) |*w, tid| w.* = .{ .tid = @intCast(tid) };
            return .{ .gpa = gpa, .io = io, .workers = workers };
        }

        fn deinit(p: *Workers) void {
            p.mutex.lockUncancelable(p.io);
            p.quit = true;
            p.start.broadcast(p.io);
            p.mutex.unlock(p.io);
            if (!@import("builtin").single_threaded) for (p.threads.items) |t| t.join();
            p.threads.deinit(p.gpa);
            for (p.workers) |*w| {
                w.module.deinit();
                w.kept.deinit();
                w.edges.deinit();
            }
            p.gpa.free(p.workers);
        }

        /// `task(context, worker, item)` for every item of `items`, claimed
        /// in order by whichever thread is free. Which thread ran an item
        /// changes nothing but the time: a task writes only its item's slot.
        fn run(
            p: *Workers,
            items: []const u32,
            context: anytype,
            comptime task: fn (@TypeOf(context), *Worker, u32) Allocator.Error!void,
            want: usize,
        ) Allocator.Error!void {
            const Context = @TypeOf(context);
            const Thunk = struct {
                fn call(cx: *const anyopaque, w: *Worker, item: u32) Allocator.Error!void {
                    const c: *const Context = @ptrCast(@alignCast(cx));
                    return task(c.*, w, item);
                }
            };
            p.job = .{ .context = &context, .call = Thunk.call, .items = items, .next = .init(0) };
            for (p.workers) |*w| w.failure = null;
            // Threads are spawned the first time a round wants them and kept
            // for the rounds after; a round that wants fewer still wakes
            // them all, and the extra ones find nothing to claim.
            const threads = @min(want, p.workers.len) -| 1;
            // A build with no threads spawns none, and the calling thread
            // takes every item (fast-compiler.md §10, *A build with no
            // threads*).
            if (!@import("builtin").single_threaded and !p.spawn_failed and p.threads.items.len < threads) {
                try p.threads.ensureTotalCapacity(p.gpa, p.workers.len - 1);
                for (p.workers[1 + p.threads.items.len .. 1 + threads]) |*w| {
                    const t = std.Thread.spawn(.{ .stack_size = Session.check_stack_size }, loop, .{ p, w, p.round }) catch {
                        // Fewer threads is a slower emit, not a failed one:
                        // the ones there are take every item.
                        p.spawn_failed = true;
                        break;
                    };
                    p.threads.appendAssumeCapacity(t);
                }
            }
            p.mutex.lockUncancelable(p.io);
            p.round += 1;
            p.busy = p.threads.items.len;
            p.start.broadcast(p.io);
            p.mutex.unlock(p.io);

            p.drain(&p.workers[0]);

            // No worker is still writing a slot once this returns.
            p.mutex.lockUncancelable(p.io);
            while (p.busy != 0) p.done.waitUncancelable(p.io, &p.mutex);
            p.mutex.unlock(p.io);
            for (p.workers) |*w| {
                if (w.failure) |err| return err;
            }
        }

        fn drain(p: *Workers, w: *Worker) void {
            while (true) {
                const k = p.job.next.fetchAdd(1, .monotonic);
                if (k >= p.job.items.len) return;
                w.module.reset(.keep_all);
                p.job.call(p.job.context, w, p.job.items[k]) catch |err| {
                    w.failure = err;
                    return;
                };
            }
        }

        fn loop(p: *Workers, w: *Worker, done_round: u32) void {
            // A thread is spawned before its first round is announced, so it
            // starts as having done the round before and waits for the bump.
            var seen = done_round;
            while (true) {
                p.mutex.lockUncancelable(p.io);
                while (p.round == seen and !p.quit) p.start.waitUncancelable(p.io, &p.mutex);
                if (p.quit) {
                    p.mutex.unlock(p.io);
                    return;
                }
                seen = p.round;
                p.mutex.unlock(p.io);

                p.drain(w);

                p.mutex.lockUncancelable(p.io);
                p.busy -= 1;
                if (p.busy == 0) p.done.signal(p.io);
                p.mutex.unlock(p.io);
            }
        }
    };

    /// `_core/_derived.mjs`, written iff a module written imports it
    /// (`backend.md` §4, *Derived comparisons do not grow the native stack*):
    /// the compiler's own JavaScript, `src/js/derived_runtime.mjs`, or its
    /// compact copy under `--release`. Importers name its exports by their
    /// fixed names (`import { deep as _derived$deep }`), as they name a
    /// sibling's, so renaming touches only the local side.
    fn emitDerivedRuntime(e: *Emitter) !void {
        var text: []const u8 = if (e.options.release) derived_runtime_compact else derived_runtime_source;
        if (e.options.sanitize_lists) text = try e.trapLengthReads(derived_runtime_path, text);
        try e.produce(derived_runtime_path, text, derived_runtime_path);
    }

    /// `source`, a hand-written file of the compiler's own, with every
    /// `x.length` it reads through the list sanitiser's `len`
    /// (`Lower.trapLengthReads` does the same for what it lowers). `out` is
    /// the file's output path, which the import is relative to.
    fn trapLengthReads(e: *Emitter, out: []const u8, source: []const u8) ![]const u8 {
        const rewritten = (try lengthsThroughLen(e.scratch, source)) orelse return source;
        const specifier = try relativeSpecifier(e.scratch, out, sanitize_runtime_path);
        return std.fmt.allocPrint(e.scratch, "import {{ len as _sanitize$len }} from \"{s}\";\n{s}", .{ specifier, rewritten });
    }

    /// §9 item 2's self-check, in the spirit of `Lower`'s `requireLive`: in a
    /// safety build the renamer asserts that no two names in one scope share a
    /// spelling, that no spelling is a reserved word or a host global, and
    /// that every reference resolved to something. A failure is `internal`
    /// with the offending name in it, because the alternative is a
    /// `SyntaxError` at load — or, worse, a silently wrong value — in a
    /// program nobody thought to test.
    fn reportRenameFailure(e: *Emitter, ir: *const JsIr, overlay: *const InternPool.Overlay, file: SourceStore.Index, failure: Rename.Failure) !void {
        const base = if (failure.name.unwrap()) |i|
            overlay.slice(ir.names[i].base)
        else
            "a name";
        try e.report(
            .internal,
            file,
            0,
            \\`--release` renaming went wrong on `{s}`: {s}.
            \\
            \\`docs/design/backend.md` §9 item 2 gives every top-level declaration's locals a
            \\fresh alphabet, skipping the short names the globals that declaration mentions
            \\were given. This build produced a name that breaks that promise, which would
            \\have loaded as a `SyntaxError` or read the wrong binding at run time.
            \\
            \\That is a compiler bug, not a mistake in this program. Please report it, and
            \\build without `--release` in the meantime.
        ,
            .{ base, failure.kind.text() },
        );
    }

    /// Sibling `.js` files and the platform runtime, copied verbatim next to
    /// the modules that import them.
    fn copyAssets(e: *Emitter) !void {
        for (0..e.graph().count()) |i| {
            const m: Graph.Index = @fromBackingInt(@intCast(@as(u32, @intCast(i))));
            const b = e.bir(m);
            // §5: a sibling file is copied iff the module has a SURVIVING
            // `foreign_value`, which replaces the old "declares any
            // `foreign`" test. A sibling is hand-written JavaScript copied
            // whole, so the unit is the file and not the export — §9 leaves
            // per-export elimination on the table deliberately, with the
            // number.
            // Under `--release` the surviving `foreign`s are also what the
            // sibling is cut to: the module imports exactly those.
            var surviving: std.ArrayList([]const u8) = .empty;
            for (b.decls, 0..) |d, index| {
                if (d.kind == .foreign_value and e.live.decl(m, index)) try surviving.append(e.scratch, e.session.interner.slice(b.symbol(d.name)));
            }
            if (surviving.items.len == 0) continue;
            const source_path = e.session.store.path(e.graph().moduleFile(m));
            const sibling_source = try e.siblingPath(source_path);
            const bytes = e.readAsset(sibling_source) orelse continue;
            const out = try e.siblingOutputPath(m);
            // Core's siblings read lengths of their own (`List.length` as a
            // function value, `Dict.permute`'s keys); the sanitiser's
            // `len` is what traps on a stale list.
            const text = if (e.options.sanitize_lists and e.graph().modulePackage(m) == .core)
                try e.trapLengthReads(out, bytes)
            else
                bytes;
            try e.produceHandWritten(out, .{ .text = text }, sibling_source, surviving.items);
        }
        try e.copyMarkupRuntime();
        // The platform's runtime (§5.2). It is not a sibling of any module,
        // so nothing above would have copied it. A chain with none is one
        // only a library builds for, and a library has no entry to run it.
        const runtime = e.options.platform.runtime orelse return;
        const runtime_source = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{
            e.options.platform.runtime_root,
            runtime,
        });
        const bytes = e.readAsset(runtime_source) orelse {
            const manifest_path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.platform.runtime_root, Manifest.file_name });
            try e.reportInFile(
                .foreign_sibling_missing,
                .{ .path = manifest_path },
                \\I cannot find the platform's runtime file `{s}`.
                \\
                \\A platform declares its output shape in its manifest (`"runtime"`), and that
                \\file is what the entry point hands `main` to
                \\(`docs/design/boundary.md` §5.2).
            ,
                .{runtime_source},
            );
            return;
        };
        // What the entry file imports from it (`emitEntry`), and, when it is
        // the markup runtime too, what the modules do.
        const out = try e.runtimeOutputPath();
        if (e.markupRuntimeIsProgramRuntime()) {
            return e.produceHandWritten(out, try e.rewriteProgramImports(bytes, out), runtime_source, try e.markupRuntimeKeep());
        }
        try e.produceHandWritten(out, .{ .text = bytes }, runtime_source, &.{ "run", "start" });
    }

    /// A hand-written file — a sibling, a runtime: copied as written, or
    /// under `--release` compacted and cut to the exports `keep` names
    /// (§9, *Hand-written JavaScript under `--release`*). A file `Minify`
    /// cannot read exactly is copied as written in either mode.
    ///
    /// With `--source-maps`, a compacted file gets a map beside it, back to
    /// the file as written (§11.2, *Hand-written JavaScript*, amended
    /// 2026-11-04). A copied file IS its source and gets none.
    fn produceHandWritten(e: *Emitter, out: []const u8, file: HandText, origin: []const u8, keep: []const []const u8) !void {
        if (e.options.release) {
            const root = if (file.mapped) e.map_root else null;
            var marks: Minify.Marks = .{};
            if (try Minify.minifyMarked(e.scratch, file.text, keep, Minify.release, if (root != null) &marks else null)) |compact| {
                if (root == null or marks.list.items.len == 0) return e.produce(out, compact, origin);
                const scratch = e.scratch;
                for (marks.list.items) |*m| m.source = file.fileOffset(m.source);
                const written = file.file orelse file.text;
                const map_file = try std.fmt.allocPrint(scratch, "{s}.map", .{out});
                const map = try SourceMap.writeJoined(e.gpa, scratch, .{
                    .file = std.fs.path.basenamePosix(out),
                    .generated = compact,
                    .sources = &.{.{ .url = try e.assetUrl(root.?, map_file, origin), .text = written, .line_starts = try handLineStarts(scratch, written) }},
                    .stretches = &.{.{ .start = 0, .source = 0, .mappings = marks.list.items, .names = marks.names.items }},
                    .end_line = true,
                });
                const footer = try std.fmt.allocPrint(scratch, "//# sourceMappingURL={s}.map\n", .{std.fs.path.basenamePosix(out)});
                try e.produce(out, try std.mem.concat(scratch, u8, &.{ compact, footer }), origin);
                return e.produceOwned(map_file, map, origin);
            }
        }
        try e.produce(out, file.text, origin);
    }

    /// The markup runtime, copied iff a module written imports it
    /// (`backend.md` §15.1) — and not a second time when it is the program
    /// runtime, which is one file (`boundary.md` §9.2).
    fn copyMarkupRuntime(e: *Emitter) !void {
        if (!e.uses_markup_runtime or e.markupRuntimeIsProgramRuntime()) return;
        const source = try e.markupRuntimePath() orelse return;
        // A missing file was reported by `checkMarkupRuntime` already.
        const bytes = e.readAsset(source) orelse return;
        const out = (try e.markupRuntimeOutputPath()).?;
        try e.produceHandWritten(out, try e.rewriteProgramImports(bytes, out), source, try e.markupRuntimeKeep());
    }

    /// Where the markup runtime is written: its package's output directory,
    /// under `.foreign.mjs`, as a sibling is.
    fn markupRuntimeOutputPath(e: *Emitter) !?[]const u8 {
        if (try e.markupRuntimePath() == null) return null;
        if (e.markupRuntimeIsProgramRuntime()) return try e.runtimeOutputPath();
        const base = std.fs.path.basename(e.options.platform.markup_runtime.?);
        return try std.fmt.allocPrint(e.scratch, "{s}{s}{s}", .{ e.options.platform.markup_runtime_dir, stripExtension(base, ".js"), foreign_extension });
    }

    /// The entry file. A platform declares how `main` is invoked (§5.2) and
    /// this is the smallest honest form of that: import the runtime's `run`,
    /// import `main`, apply one to the other.
    fn emitEntry(e: *Emitter, entry: Entry) !void {
        const module_path = try e.outputPath(entry.module);
        const runtime_path = try e.runtimeOutputPath();
        const module_name = e.session.store.moduleName(e.graph().moduleFile(entry.module));
        var qualified: std.ArrayList(u8) = .empty;
        for (module_name) |c| try qualified.append(e.scratch, if (c == '.') '$' else c);
        try qualified.appendSlice(e.scratch, "$main");
        // Under `--release` the exporting module spelled `main` short, and
        // both ends of an `import` must agree (§9 item 2). `run` does NOT
        // move: it is the platform manifest's runtime export, read by
        // hand-written JavaScript (`boundary.md` §5.2).
        const imported = e.entryName(entry) orelse qualified.items;
        if (e.options.prerender == .tree) return e.emitPrerenderEntry(module_path, imported);
        const start = try e.startData();
        // `checkEntryExports` has refused the one chain this cannot serve,
        // a markup runtime module, so `exportsProgram` here means a runtime
        // file or a runtime module without markup (§5.2, 2026-11-04).
        if (e.exportsProgram()) return e.emitEntryExporting(entry, runtime_path, module_path, imported, start);
        if (e.selectedRuntime()) |runner| return e.emitEntryWithModule(entry, runner.module, imported, start);
        if (e.runtime_module) |module| return e.emitEntryWithModule(entry, module, imported, start);

        // The header comment is a development affordance: it says which
        // document decided the shape of a file the user did not write. Under
        // `--release` it is 135 bytes of the floor's 2 009 — **7%** — and a
        // release build is not where anyone reads it (§9 item 3: whitespace
        // and anything that is only there to be read goes).
        // And when `start` is the program runtime's own export, as the
        // browser platforms' is, one `import` names both (research 40).
        const text = if (e.options.release and start != null and std.mem.eql(u8, start.?.path, runtime_path))
            try std.fmt.allocPrint(e.scratch,
                \\import{{run,start}}from"./{s}";
                \\import{{{s}}}from"./{s}";
                \\start({s});
                \\run({s});
                \\
            , .{ runtime_path, imported, module_path, start.?.data, imported })
        else if (e.options.release)
            try std.fmt.allocPrint(e.scratch,
                \\import{{run}}from"./{s}";
                \\{s}import{{{s}}}from"./{s}";
                \\{s}run({s});
                \\
            , .{
                runtime_path,
                if (start) |s| try std.fmt.allocPrint(e.scratch, "import{{start}}from\"./{s}\";\n", .{s.path}) else "",
                imported,
                module_path,
                if (start) |s| try std.fmt.allocPrint(e.scratch, "start({s});\n", .{s.data}) else "",
                imported,
            })
        else
            try std.fmt.allocPrint(e.scratch,
                \\// Generated by `beni build` (docs/design/boundary.md §5.2): the entry file
                \\// the platform's output shape asks for.
                \\import {{ run }} from "./{s}";
                \\{s}import {{ {s} }} from "./{s}";
                \\
                \\{s}run({s});
                \\
            , .{
                runtime_path,
                if (start) |s| try std.fmt.allocPrint(e.scratch, "import {{ start }} from \"./{s}\";\n", .{s.path}) else "",
                imported,
                module_path,
                if (start) |s| try std.fmt.allocPrint(e.scratch, "start({s});\n", .{s.data}) else "",
                imported,
            });
        // The NAME is the platform's (`boundary.md` §5.2's `"entry"`,
        // defaulted to `default_entry_file` by `platform.finish` and checked
        // by `checkEntryFileName`), so the manifest is what a collision
        // would have to name: no beni source asked for this file.
        try e.produce(e.options.platform.entry, text, try e.manifestPath());
    }

    /// The prerender tree's entry file (`prerender.md` §5.1 item 2), named
    /// `prerender_entry`: `main`, which the lowering made the render
    /// function, and the routes, exported. It starts nothing: the program
    /// runtime is not called, so nothing of a page runs.
    fn emitPrerenderEntry(e: *Emitter, module_path: []const u8, imported: []const u8) !void {
        const text = if (e.options.release)
            try std.fmt.allocPrint(e.scratch,
                \\import{{{s}}}from"./{s}";
                \\{s}
                \\
            , .{ imported, module_path, try e.prerenderExports(imported) })
        else
            try std.fmt.allocPrint(e.scratch,
                \\// Generated by `beni build` (docs/design/prerender.md §5.1): the prerender
                \\// tree's entry, which runs nothing.
                \\import {{ {s} }} from "./{s}";
                \\
                \\{s}
                \\
            , .{ imported, module_path, try e.prerenderExports(imported) });
        try e.produce(e.options.platform.entry, text, try e.manifestPath());
    }

    /// The prerender entry's exports, `main` spelled `main_name`: the
    /// render function and the routes, an array of strings, which is what
    /// `main` is in the prerender tree (`Placement.Places.prerender`).
    fn prerenderExports(e: *Emitter, main_name: []const u8) ![]const u8 {
        // A data site's `main` is the render function itself, of a route and
        // its page's text; its routes are the data program's (`prerender.md`
        // §8.5).
        if (e.options.data) return if (e.options.release)
            std.fmt.allocPrint(e.scratch, "export const render={s};", .{main_name})
        else
            std.fmt.allocPrint(e.scratch, "export const render = {s};", .{main_name});
        return if (e.options.release)
            std.fmt.allocPrint(e.scratch, "export const render={s}[0],routes={s}[1];", .{ main_name, main_name })
        else
            std.fmt.allocPrint(e.scratch, "export const render = {s}[0];\nexport const routes = {s}[1];", .{ main_name, main_name });
    }

    /// Whether the chain declares `"exports": "program"` (`boundary.md`
    /// §5.2, amended 2026-10-20): the entry file then exports what
    /// `run(main)` returns. `checkEntryExports` has refused any other mode.
    fn exportsProgram(e: *Emitter) bool {
        return switch (e.options.platform.exports) {
            .mode => |mode| std.mem.eql(u8, mode, exports_program),
            else => false,
        };
    }

    /// The entry file of a chain that declares `"exports": "program"`
    /// (`boundary.md` §9.12 (c)): `run(main)`'s result is held, its
    /// `default` is the default export, and each name the app's manifest
    /// lists is the answer of its `exports(name)`, called once at load. The
    /// entry's own bindings begin with `$`, which no listed name may hold,
    /// and are longer than any short name `Rename` spells; a listed name is
    /// written only in an `export { … as Name }` clause, where any
    /// identifier name is legal — so no name collides with `run`, `main`, a
    /// release build's short name, or a reserved word.
    fn emitEntryExporting(e: *Emitter, entry: Entry, runtime_path: []const u8, module_path: []const u8, imported: []const u8, start: ?StartData) !void {
        _ = entry;
        // The bindings must be longer than any short name `Rename.spell`
        // writes into its `[8]u8` buffer, since the hoisted release file
        // puts them in one scope with the short names.
        comptime std.debug.assert(entry_program_binding.len > 8 and entry_export_binding.len > 8);
        const release = e.options.release;
        var text: std.ArrayList(u8) = .empty;
        if (!release) try text.appendSlice(e.scratch,
            \\// Generated by `beni build` (docs/design/boundary.md §5.2): the entry file
            \\// the platform's output shape asks for.
            \\
        );
        // A runtime module without markup (`boundary.md` §5.2, amended
        // 2026-11-04) supplies `run`, and nothing else the entry calls.
        if (e.runtime_module != null and e.suppliedAs("run") != null) {
            const module = e.runtime_module.?;
            const spelled = try e.moduleSpelling(module, "run");
            const from = try e.outputPath(module);
            if (release)
                try text.print(e.scratch, "import{{{s} as $run}}from\"./{s}\";\n", .{ spelled, from })
            else
                try text.print(e.scratch, "import {{ {s} as $run }} from \"./{s}\";\n", .{ spelled, from });
            if (start) |s| {
                if (release)
                    try text.print(e.scratch, "import{{start as $start}}from\"./{s}\";\n", .{s.path})
                else
                    try text.print(e.scratch, "import {{ start as $start }} from \"./{s}\";\n", .{s.path});
            }
        } else if (start) |s| if (std.mem.eql(u8, s.path, runtime_path)) {
            // The program runtime's own `start`: one import names both.
            if (release)
                try text.print(e.scratch, "import{{run as $run,start as $start}}from\"./{s}\";\n", .{runtime_path})
            else
                try text.print(e.scratch, "import {{ run as $run, start as $start }} from \"./{s}\";\n", .{runtime_path});
        } else {
            if (release)
                try text.print(e.scratch, "import{{run as $run}}from\"./{s}\";\nimport{{start as $start}}from\"./{s}\";\n", .{ runtime_path, s.path })
            else
                try text.print(e.scratch, "import {{ run as $run }} from \"./{s}\";\nimport {{ start as $start }} from \"./{s}\";\n", .{ runtime_path, s.path });
        } else {
            if (release)
                try text.print(e.scratch, "import{{run as $run}}from\"./{s}\";\n", .{runtime_path})
            else
                try text.print(e.scratch, "import {{ run as $run }} from \"./{s}\";\n", .{runtime_path});
        }
        if (release)
            try text.print(e.scratch, "import{{{s} as $main}}from\"./{s}\";\n", .{ imported, module_path })
        else
            try text.print(e.scratch, "import {{ {s} as $main }} from \"./{s}\";\n\n", .{ imported, module_path });
        if (start) |s| try text.print(e.scratch, "$start({s});\n", .{s.data});
        const prog = entry_program_binding;
        const exp = entry_export_binding;
        if (release)
            try text.print(e.scratch, "const {s}=$run($main);\nexport default {s}.default;\n", .{ prog, prog })
        else
            try text.print(e.scratch, "const {s} = $run($main);\nexport default {s}.default;\n", .{ prog, prog });
        for (e.options.platform.entry_exports, 0..) |name, i| {
            if (release)
                try text.print(e.scratch, "const {s}{d}={s}.exports(\"{s}\");\nexport{{{s}{d} as {s}}};\n", .{ exp, i, prog, name, exp, i, name })
            else
                try text.print(e.scratch, "const {s}{d} = {s}.exports(\"{s}\");\nexport {{ {s}{d} as {s} }};\n", .{ exp, i, prog, name, exp, i, name });
        }
        try e.produce(e.options.platform.entry, text.items, try e.manifestPath());
    }

    /// `emitEntry` for a build with a runtime module (`backend.md` §15.1):
    /// `run` and `start` are imported from the module when it supplies
    /// them, one statement per file, `run`'s first.
    fn emitEntryWithModule(e: *Emitter, entry: Entry, module: Graph.Index, imported: []const u8, start: ?StartData) !void {
        const release = e.options.release;
        const module_path = try e.outputPath(module);
        const runtime_path = try e.runtimeOutputPath();
        const Import = struct { path: []const u8, names: std.ArrayList(u8) = .empty };
        var imports: std.ArrayList(Import) = .empty;
        const Add = struct {
            fn one(em: *Emitter, list: *std.ArrayList(Import), path: []const u8, name: []const u8) !void {
                for (list.items) |*i| if (std.mem.eql(u8, i.path, path)) {
                    try i.names.appendSlice(em.scratch, if (em.options.release) "," else ", ");
                    try i.names.appendSlice(em.scratch, name);
                    return;
                };
                var names: std.ArrayList(u8) = .empty;
                try names.appendSlice(em.scratch, name);
                try list.append(em.scratch, .{ .path = path, .names = names });
            }
        };
        const as = " as ";
        if (e.entryRun() != null) {
            try Add.one(e, &imports, module_path, try std.fmt.allocPrint(e.scratch, "{s}{s}run", .{ try e.moduleSpelling(module, "run"), as }));
        } else try Add.one(e, &imports, runtime_path, "run");
        if (start) |s| {
            if (e.suppliedAs("start") != null) {
                try Add.one(e, &imports, try e.outputPath(e.runtime_module.?), try std.fmt.allocPrint(e.scratch, "{s}{s}start", .{ try e.moduleSpelling(e.runtime_module.?, "start"), as }));
            } else try Add.one(e, &imports, s.path, "start");
        }
        const guarded = e.loadGuard() != null;
        if (guarded) try Add.one(e, &imports, try e.outputPath(e.runtime_module.?), try std.fmt.allocPrint(e.scratch, "{s}{s}{s}", .{ try e.moduleSpelling(e.runtime_module.?, load_failed), as, load_failed }));
        var text: std.ArrayList(u8) = .empty;
        if (!release) try text.appendSlice(e.scratch,
            \\// Generated by `beni build` (docs/design/boundary.md §5.2): the entry file
            \\// the platform's output shape asks for.
            \\
        );
        for (imports.items) |i| {
            if (release)
                try text.print(e.scratch, "import{{{s}}}from\"./{s}\";\n", .{ i.names.items, i.path })
            else
                try text.print(e.scratch, "import {{ {s} }} from \"./{s}\";\n", .{ i.names.items, i.path });
        }
        if (guarded) {
            // A top-level value that throws stops the page as any other
            // defect does (`boundary.md` §9.8.10 (c), #1994). A static
            // `import` would throw before this file's body ran, out of
            // reach of any guard; this one is a `finally`, so the throw
            // goes on to the host, which reports it, and nothing is caught.
            try text.print(e.scratch,
                \\
                \\let loaded = false;
                \\let program;
                \\try {{
                \\  program = await import("./{s}");
                \\  loaded = true;
                \\}} finally {{
                \\  if (!loaded) {s}();
                \\}}
                \\const {{ {s} }} = program;
                \\
                \\
            , .{ try e.outputPath(entry.module), load_failed, imported });
        } else if (release)
            try text.print(e.scratch, "import{{{s}}}from\"./{s}\";\n", .{ imported, try e.outputPath(entry.module) })
        else
            try text.print(e.scratch, "import {{ {s} }} from \"./{s}\";\n\n", .{ imported, try e.outputPath(entry.module) });
        try e.workerHostBridge(&text, false);
        if (start) |s| try text.print(e.scratch, "start({s});\n", .{s.data});
        try text.print(e.scratch, "run({s});\n", .{imported});
        // The page's `flush` (§15.11), from the module the page loads when
        // the runtime module supplies it: the entry file imports `run` from
        // no program runtime, so it is the one a harness reads.
        if (e.suppliedAs("flush")) |s| if (e.live.decl(e.runtime_module.?, s.decl)) {
            const spelled = try e.moduleSpelling(e.runtime_module.?, "flush");
            if (release)
                try text.print(e.scratch, "export{{{s} as flush}}from\"./{s}\";\n", .{ spelled, try e.outputPath(e.runtime_module.?) })
            else
                try text.print(e.scratch, "export {{ {s} as flush }} from \"./{s}\";\n", .{ spelled, try e.outputPath(e.runtime_module.?) });
        };
        // The page's unmount (`boundary.md` §9.4.5, amended 2026-10-17).
        if (e.suppliedAs("stop")) |s| if (e.live.decl(e.runtime_module.?, s.decl)) {
            const spelled = try e.moduleSpelling(e.runtime_module.?, "stop");
            if (release)
                try text.print(e.scratch, "export{{{s} as stop}}from\"./{s}\";\n", .{ spelled, try e.outputPath(e.runtime_module.?) })
            else
                try text.print(e.scratch, "export {{ {s} as stop }} from \"./{s}\";\n", .{ spelled, try e.outputPath(e.runtime_module.?) });
        };
        try e.produce(e.options.platform.entry, text.items, try e.manifestPath());
    }

    /// The runtime module's value a development entry calls when a module
    /// of the program throws while it loads (`boundary.md` §9.8.10 (c),
    /// amended 2026-11-17, #1994).
    const load_failed = "loadFailed";

    /// The declaration of the runtime module's `loadFailed`, when this is a
    /// development build and the module declares one: then the entry file
    /// loads the program's module with `import()` inside a `try … finally`
    /// that names no catch (CLAUDE.md rule 9), and calls it when the load did
    /// not complete. A release build is one hoisted file whose top-level
    /// values run before `run` as they always did, and a stop there adds
    /// nothing a page shows, so it keeps its static `import`.
    fn loadGuard(e: *Emitter) ?u32 {
        if (e.options.release) return null;
        const module = e.runtime_module orelse return null;
        return e.moduleValue(module, load_failed);
    }

    const StartData = struct { path: []const u8, data: []const u8 };

    /// The program start call's import path and its argument, when the
    /// build's markup lowering declares a `start` export and a module
    /// written imports the markup runtime (`boundary.md` §9.4.5): one object
    /// whose keys are sorted, each an array of its sorted, distinct values.
    /// A build with no markup, or a lowering with no `start`, calls none,
    /// so its entry file does not move by a byte.
    fn startData(e: *Emitter) !?StartData {
        if (!e.uses_markup_runtime and e.module_uses.items.len == 0) return null;
        const lowering = findLowering(e.options.platform.lowering orelse return null) orelse return null;
        var declares = false;
        for (lowering.runtime) |r| declares = declares or std.mem.eql(u8, r.name, "start");
        if (!declares) return null;
        const pairs = e.start.items;
        // No pair, no call (`boundary.md` §9.4.5, amended 2026-10-02): a
        // lowering is already correct without `start`, since a `--library`
        // build never calls it, so `start({})` does nothing a lowering may
        // rely on — and it keeps whatever the runtime's `start` names.
        if (pairs.len == 0) return null;
        std.mem.sort(Lower.StartPair, pairs, {}, struct {
            fn lessThan(_: void, x: Lower.StartPair, y: Lower.StartPair) bool {
                return switch (std.mem.order(u8, x.key, y.key)) {
                    .lt => true,
                    .gt => false,
                    .eq => std.mem.order(u8, x.value, y.value) == .lt,
                };
            }
        }.lessThan);
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(e.scratch, "{");
        var i: usize = 0;
        while (i < pairs.len) {
            const key = pairs[i].key;
            if (i != 0) try out.appendSlice(e.scratch, if (e.options.release) "," else ", ");
            try jsString(e.scratch, &out, key);
            try out.appendSlice(e.scratch, if (e.options.release) ":[" else ": [");
            var first = true;
            var previous: ?[]const u8 = null;
            while (i < pairs.len and std.mem.eql(u8, pairs[i].key, key)) : (i += 1) {
                if (previous) |p| if (std.mem.eql(u8, p, pairs[i].value)) continue;
                previous = pairs[i].value;
                if (!first) try out.appendSlice(e.scratch, if (e.options.release) "," else ", ");
                first = false;
                try jsString(e.scratch, &out, pairs[i].value);
            }
            try out.append(e.scratch, ']');
        }
        try out.appendSlice(e.scratch, "}");
        // No path when the runtime module is the whole runtime: it supplies
        // `start` (`moduleIsRuntime`).
        return .{ .path = try e.markupRuntimeOutputPath() orelse "", .data = out.items };
    }

    /// §2's *The page shell*: the template the chain or the app names,
    /// every `{{entry}}` replaced by `<base><entry file>` and every
    /// `{{base}}` by the base (`frontend.md` §10.1, `/` unless the project
    /// says otherwise), written as
    /// `index.html`. A template that cannot be read is reported against
    /// the manifest that named it; one that never names the entry, against
    /// itself — a page that loads nothing is a build that does nothing.
    fn emitShell(e: *Emitter, entry: Entry) !void {
        const p = e.options.platform;
        const html = p.html orelse {
            // A prerendering build writes its page into a shell
            // (`prerender.md` §5.3): with none, it would write nothing.
            if (e.options.prerender != .none) return e.reportAtEntry(entry, .invalid_html_shell,
                \\This program prerenders, and neither its platform nor its `beni.json` names a
                \\page shell in "html", so the build has no page to write its first render into
                \\(`docs/design/prerender.md` §5.3).
            , .{});
            return;
        };
        // The app's own root is usually `.`, and a message says `index.html`
        // rather than `./index.html`.
        const here = p.html_root.len == 0 or std.mem.eql(u8, p.html_root, ".");
        const path = if (here) html else try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ p.html_root, html });
        const manifest_path = if (here) Manifest.file_name else try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ p.html_root, Manifest.file_name });
        const template = e.readAsset(path) orelse return e.reportInFile(
            .invalid_html_shell,
            .{ .path = manifest_path },
            \\I cannot read the page shell `{s}` this manifest names in "html".
            \\
            \\A program build writes it as `{s}`, with `{s}` replaced by the entry file
            \\(`docs/design/backend.md` §2, *The page shell*).
        ,
            .{ path, html_file, html_placeholder },
        );
        const replacement = try std.fmt.allocPrint(e.scratch, "{s}{s}", .{ p.base, p.entry });
        const count = std.mem.count(u8, template, html_placeholder);
        if (count == 0) return e.reportInFile(
            .invalid_html_shell,
            .{ .path = path },
            \\This page shell never says `{s}`, so the page it makes would not load the
            \\program.
            \\
            \\Write `<script type="module" src="{s}"></script>` where the program should
            \\load; the build replaces `{s}` with the entry file, `{s}`
            \\(`docs/design/backend.md` §2, *The page shell*).
        ,
            .{ html_placeholder, html_placeholder, html_placeholder, replacement },
        );
        // `prerender.md` §5.3: a prerendering build's shell says `{{view}}`
        // once, where the program mounts; a build that does not prerender
        // replaces any with nothing.
        const views = std.mem.count(u8, template, view_placeholder);
        if (e.options.prerender != .none and views != 1) return e.reportInFile(
            .invalid_html_shell,
            .{ .path = path },
            \\This program prerenders, and its page shell says `{s}` {s}: the build writes
            \\the program's first render where the shell says `{s}`, once.
            \\
            \\Write `{s}` once, inside the element the program mounts at, as its last
            \\content (`docs/design/prerender.md` §5.3).
        ,
            .{ view_placeholder, if (views == 0) "nowhere" else "more than once", view_placeholder, view_placeholder },
        );
        const pages: []const Prerender.Page = switch (e.options.prerender) {
            .none => &.{},
            // The shell is checked and no page written: the client tree
            // writes them. An application's routes are `Url`s made with the
            // project's origin, which it must name (`prerender.md` §7.3).
            .tree => return e.needsOrigin(),
            // A data site built with `--no-prerender` has no tree, and its
            // application's `init` is handed its route's `Url` all the same
            // (§8.6).
            .fresh => |outcome| if (e.options.routed and e.options.origin == null) return e.needsOrigin() else switch (outcome) {
                .pages => |all| all,
                .needs_node => return e.reportAtEntry(entry, .prerender_needs_node,
                    \\This program prerenders, and the build runs its data program with Node, but there
                    \\is no `node` on `PATH`. Install Node 24 or later, or put it on `PATH`
                    \\(`docs/design/prerender.md` §5.1, §8.5).
                , .{}),
                // No tree renders: nothing else fails here.
                else => return,
            },
            .client => |outcome| switch (outcome) {
                .pages => |all| all,
                .invalid => |bad| {
                    const issues = try std.mem.join(e.scratch, "\n", bad.issues);
                    const at = e.dataCallAt() orelse SourcePlace{ .file = e.graph().moduleFile(entry.module), .token = e.bir(entry.module).decl(entry.decl).name_token };
                    return e.report(.prerender_data_invalid, at.file, at.token,
                        \\This program prerenders from each page's value, and its schema cannot decode the
                        \\text the data program gave for the route `{s}`, so the build has no value to
                        \\render the page from (`docs/design/prerender.md` §8.5):
                        \\
                        \\{s}
                        \\
                        \\The data program encodes each value with its schema, and this program decodes it
                        \\with its own: the two must agree.
                    , .{ bad.route, issues });
                },
                .needs_node => return e.reportAtEntry(entry, .prerender_needs_node,
                    \\This program prerenders, and the build runs its prerender tree with Node, but
                    \\there is no `node` on `PATH`. Install Node 24 or later, or put it on `PATH`
                    \\(`docs/design/prerender.md` §5.1).
                , .{}),
                .failed => |f| if (f.route) |route| return e.reportAtEntry(entry, .prerender_failed,
                    \\This program prerenders, and its render of the route `{s}` failed, so the build
                    \\has no page for it (`docs/design/prerender.md` §5.5):
                    \\
                    \\{s}
                , .{ route, f.why }) else return e.reportAtEntry(entry, .prerender_failed,
                    \\This program prerenders, and the run of its prerender tree failed before it
                    \\rendered any route, so the build has no page (`docs/design/prerender.md` §5.5):
                    \\
                    \\{s}
                , .{f.why}),
            },
        };
        const with_entry = try std.mem.replaceOwned(u8, e.scratch, template, html_placeholder, replacement);
        const with_base = try std.mem.replaceOwned(u8, e.scratch, with_entry, base_placeholder, p.base);
        // Each route's file (`prerender.md` §7.4), checked before any page is
        // made: a route that breaks a rule, and two that write one file.
        const files = try e.scratch.alloc([]const u8, pages.len);
        var bad = false;
        for (pages, files) |page, *file| {
            if (routeFault(page.route)) |why| {
                if (e.options.data) try e.reportAtEntry(entry, .invalid_route,
                    \\This program prerenders the route `{s}`, which its data program gave, and {s}.
                    \\
                    \\A route is a path below the base that names the file its page is written to:
                    \\it begins with `/`, its segments are not empty (but for the last, in a route
                    \\ending in `/`), not `.` and not `..`, and hold only ASCII letters, digits, `-`,
                    \\`.`, `_` and `~`; and the first segment does not begin with `_`, which names
                    \\the compiler's own files (`docs/design/prerender.md` §7.4, §8.5).
                , .{ page.route, why }) else try e.reportAtEntry(entry, .invalid_route,
                    \\This program prerenders the route `{s}`, and {s}.
                    \\
                    \\A route is a path below the base that names the file its page is written to:
                    \\it begins with `/`, its segments are not empty (but for the last, in a route
                    \\ending in `/`), not `.` and not `..`, and hold only ASCII letters, digits, `-`,
                    \\`.`, `_` and `~`; and the first segment does not begin with `_`, which names
                    \\the compiler's own files (`docs/design/prerender.md` §7.4).
                , .{ page.route, why });
                bad = true;
                continue;
            }
            file.* = try routeFile(e.scratch, page.route);
        }
        if (bad) return;
        // The shell with no view is `index.html` unless a route's page is.
        const index_is_a_page = for (files) |f| {
            if (std.ascii.eqlIgnoreCase(f, html_file)) break true;
        } else false;
        // A data site's page with no value could not start, so it writes
        // none (`prerender.md` §8.6).
        if (!index_is_a_page and !e.options.data) try e.produce(html_file, try fillShell(e.scratch, with_base, "", null), path);
        if (try e.routesCollide(entry, pages, files)) return;
        for (pages, files) |page, file| {
            // A data site's page holds its value's text in a script, then
            // the view (§8.6).
            const view = if (page.data) |text|
                try std.fmt.allocPrint(e.scratch, "<script type=\"application/json\" data-beni-data=\"{s}\">{s}</script>{s}", .{ page.route, text, page.html })
            else
                page.html;
            try e.produce(file, try fillShell(e.scratch, with_base, view, page.title), path);
        }
    }

    /// `prerender_needs_origin` (`prerender.md` §7.3): a prerendered
    /// application, whose routes are `Url`s, in a project that names no
    /// origin to make them with.
    fn needsOrigin(e: *Emitter) !void {
        if (!e.options.routed or e.options.origin != null) return;
        const root = e.options.app_root;
        const app_manifest = if (root.len == 0 or std.mem.eql(u8, root, ".")) Manifest.file_name else try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ root, Manifest.file_name });
        return e.reportInFile(
            .prerender_needs_origin,
            .{ .path = app_manifest },
            \\This program prerenders a `Tea.application`, whose `init` is handed the `Url` of
            \\each page's route, and this project names no origin to make it with.
            \\
            \\Add the address the site is served at to `"build"`:
            \\`"build": {{ "origin": "https://example.com" }}`. Each page's `init` is then
            \\handed `https://example.com` with the base and the route after it
            \\(`docs/design/prerender.md` §7.3).
        ,
            .{},
        );
    }

    const SourcePlace = struct { file: SourceStore.Index, token: u32 };

    /// Where `main`'s `Browser.prerenderData` call is (`prerender.md`
    /// §8.5), which `prerender_data_invalid` points at.
    fn dataCallAt(e: *Emitter) ?SourcePlace {
        const lowering = findLowering(e.options.platform.lowering orelse return null) orelse return null;
        const spine = prerenders(e.session, lowering) orelse return null;
        if (!spine.data) return null;
        const b = e.bir(spine.module);
        return .{ .file = e.graph().moduleFile(spine.module), .token = b.insts.items(.main_token)[spine.call.int()] };
    }

    /// The shell with its `{{title}}` and its `{{view}}` filled: the title
    /// escaped for a text and for a quoted attribute, and both last, so that what the
    /// program writes is never read as a placeholder (`prerender.md` §5.3,
    /// §7.5). No title, or none given, is nothing.
    fn fillShell(a: Allocator, shell: []const u8, view: []const u8, title: ?[]const u8) Allocator.Error![]const u8 {
        var escaped: std.ArrayList(u8) = .empty;
        for (title orelse "") |c| switch (c) {
            '&' => try escaped.appendSlice(a, "&amp;"),
            '<' => try escaped.appendSlice(a, "&lt;"),
            '\r' => try escaped.appendSlice(a, "&#13;"),
            // A shell may write `{{title}}` in a quoted attribute too
            // (`<meta content="{{title}}">`), whose quote must not end it.
            '"' => try escaped.appendSlice(a, "&quot;"),
            '\'' => try escaped.appendSlice(a, "&#39;"),
            else => try escaped.append(a, c),
        };
        // One pass over the shell, so a title that says `{{view}}` stays text.
        var out: std.ArrayList(u8) = .empty;
        var i: usize = 0;
        while (i < shell.len) {
            if (std.mem.startsWith(u8, shell[i..], title_placeholder)) {
                try out.appendSlice(a, escaped.items);
                i += title_placeholder.len;
            } else if (std.mem.startsWith(u8, shell[i..], view_placeholder)) {
                try out.appendSlice(a, view);
                i += view_placeholder.len;
            } else {
                try out.append(a, shell[i]);
                i += 1;
            }
        }
        return out.items;
    }

    /// `output_path_collision` for two routes whose files are one file, or
    /// one of whose files is a directory of another or of a file the build
    /// writes, under rule 2's ASCII folding (`prerender.md` §7.4; `backend.md`
    /// §2): `/a/` and `/a/index`, `/About` and `/about`, a route listed
    /// twice. Each pair is named by its routes. True when one was found.
    fn routesCollide(e: *Emitter, entry: Entry, pages: []const Prerender.Page, files: []const []const u8) !bool {
        var found = false;
        const folded = try e.scratch.alloc([]const u8, files.len);
        for (files, folded) |f, *slot| slot.* = try std.ascii.allocLowerString(e.scratch, f);
        // Each folded page file by its first page, and each folded file the
        // build writes besides: one pass over every path's directories, so
        // a site of many routes costs what its paths' length does.
        var by_file: std.StringHashMapUnmanaged(usize) = .empty;
        var others: std.StringHashMapUnmanaged(usize) = .empty;
        const other_folded = try e.scratch.alloc([]const u8, e.pending.items.len);
        for (e.pending.items, other_folded, 0..) |output, *slot, k| {
            slot.* = try std.ascii.allocLowerString(e.scratch, output.path);
            try others.put(e.scratch, slot.*, k);
        }
        for (folded, 0..) |f, i| {
            const got = try by_file.getOrPut(e.scratch, f);
            if (!got.found_existing) got.value_ptr.* = i;
        }
        for (folded, 0..) |f, i| {
            // The page whose file this one is, or one whose file is a
            // directory of this one's.
            var clash: ?usize = null;
            if (by_file.get(f)) |j| if (j != i) {
                clash = j;
            };
            var at: usize = 0;
            while (clash == null) {
                const slash = std.mem.indexOfScalarPos(u8, f, at, '/') orelse break;
                if (by_file.get(f[0..slash])) |j| clash = j;
                if (others.get(f[0..slash])) |k| {
                    const output = e.pending.items[k];
                    try e.reportAtEntry(entry, .output_path_collision,
                        \\This program prerenders the route `{s}`, whose page `{s}` and the file `{s}`,
                        \\written for `{s}`, are a file and a directory of the same name on a file
                        \\system that folds case (`docs/design/prerender.md` §7.4;
                        \\`docs/design/backend.md` §2). Rename the route.
                    , .{ pages[i].route, files[i], output.path, output.origin });
                    found = true;
                }
                at = slash + 1;
            }
            // A file the build writes inside this page's file, as a
            // directory.
            for (other_folded, 0..) |g, k| {
                if (!isDirOf(f, g)) continue;
                const output = e.pending.items[k];
                try e.reportAtEntry(entry, .output_path_collision,
                    \\This program prerenders the route `{s}`, whose page `{s}` and the file `{s}`,
                    \\written for `{s}`, are a file and a directory of the same name on a file
                    \\system that folds case (`docs/design/prerender.md` §7.4;
                    \\`docs/design/backend.md` §2). Rename the route.
                , .{ pages[i].route, files[i], output.path, output.origin });
                found = true;
                break;
            }
            const j = clash orelse continue;
            // Each pair once: an exact match is reported at its later page.
            if (std.mem.eql(u8, f, folded[j]) and j > i) continue;
            const g = folded[j];
            try e.reportAtEntry(entry, .output_path_collision,
                \\This program prerenders the routes `{s}` and `{s}`, whose pages are {s} on a
                \\file system that folds case, as macOS (APFS) and Windows (NTFS) do:
                \\
                \\- `{s}`, written for `{s}`
                \\- `{s}`, written for `{s}`
                \\
                \\A build's output is the same set of files on every file system, so this is
                \\refused and nothing is written (`docs/design/prerender.md` §7.4;
                \\`docs/design/backend.md` §2). List each page once, under one spelling.
            , .{ pages[j].route, pages[i].route, if (std.mem.eql(u8, f, g)) "one file" else "a file and a directory of the same name", files[j], pages[j].route, files[i], pages[i].route });
            found = true;
        }
        return found;
    }

    /// Whether `dir` names a directory `path` is inside: `path` begins with
    /// `dir` and a `/`.
    fn isDirOf(dir: []const u8, path: []const u8) bool {
        return path.len > dir.len and std.mem.startsWith(u8, path, dir) and path[dir.len] == '/';
    }

    /// `code` at the entry declaration's name: a fault of the program as a
    /// whole, which no expression of it names (`prerender.md` §9).
    fn reportAtEntry(e: *Emitter, entry: Entry, code: diagnostic.Code, comptime fmt: []const u8, args: anytype) !void {
        try e.report(code, e.graph().moduleFile(entry.module), e.bir(entry.module).decl(entry.decl).name_token, fmt, args);
    }

    /// `<platform root>/beni.json` of the package that declared the entry
    /// file, the file a fault in that declaration is reported against
    /// (`boundary.md` §5.2).
    fn manifestPath(e: *Emitter) ![]const u8 {
        return std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.platform.entry_root, Manifest.file_name });
    }

    /// The short name `--release` gave the entry declaration, or null when
    /// this is a development build. Looked up by the `Name` VALUE, which is
    /// the only thing the entry file and the module that exports `main` have
    /// in common: `Lower.topName` builds it from the module's name symbol and
    /// the declaration's own, both of which are in the session interner.
    fn entryName(e: *Emitter, entry: Entry) ?[]const u8 {
        if (!e.options.release) return null;
        const b = e.bir(entry.module);
        if (entry.decl.int() >= b.decls.len) return null;
        const ordinal = e.globals.lookup(.{
            .module = e.graph().moduleName(entry.module).toOptional(),
            .base = b.symbol(b.decls[entry.decl.int()].name),
            .tag = JsIr.Name.no_tag,
        }) orelse return null;
        var buf: [8]u8 = undefined;
        return e.scratch.dupe(u8, Rename.spell(ordinal, &buf)) catch null;
    }

    // ---- Paths and files --------------------------------------------------

    /// `<package prefix>/<module name with dots as directories>.mjs`.
    fn outputPath(e: *Emitter, m: Graph.Index) ![]const u8 {
        const file = e.graph().moduleFile(m);
        const prefix: []const u8 = switch (e.session.store.package(file)) {
            .app => "",
            .core => core_dir,
            .platform => e.platformDir(file),
        };
        const name = e.session.store.moduleName(file);
        var out: std.ArrayList(u8) = .empty;
        try out.appendSlice(e.scratch, prefix);
        for (name) |c| try out.append(e.scratch, if (c == '.') '/' else c);
        try out.appendSlice(e.scratch, ".mjs");
        return out.items;
    }

    /// Where a module's sibling JavaScript is WRITTEN: beside the module,
    /// under `.foreign.mjs`. See the header for why it is not `.js`.
    fn siblingOutputPath(e: *Emitter, m: Graph.Index) ![]const u8 {
        const mjs = try e.outputPath(m);
        return std.fmt.allocPrint(e.scratch, "{s}{s}", .{ mjs[0 .. mjs.len - ".mjs".len], foreign_extension });
    }

    /// Where a module's sibling JavaScript is READ from: next to the source,
    /// under its own name. `core/Basics.beni` becomes `core/Basics.js`.
    pub fn siblingPath(e: *Emitter, source_path: []const u8) ![]const u8 {
        return std.fmt.allocPrint(e.scratch, "{s}.js", .{stripExtension(source_path, SourceStore.extension)});
    }

    /// What the emitted module writes in its `import`: the sibling sits in
    /// the same output directory, so it is `./Name.foreign.mjs`.
    fn siblingSpecifier(e: *Emitter, source_path: []const u8) ![]const u8 {
        const base = std.fs.path.basename(source_path);
        return std.fmt.allocPrint(e.scratch, "./{s}{s}", .{ stripExtension(base, SourceStore.extension), foreign_extension });
    }

    /// Where the platform's runtime is written. It is not a sibling of any
    /// module, but it is hand-written JavaScript all the same, so it takes
    /// the same extension — and that is also what keeps a platform whose
    /// runtime is called `Node.js` from overwriting the module `Node`.
    fn runtimeOutputPath(e: *Emitter) ![]const u8 {
        const base = std.fs.path.basename(e.options.platform.runtime orelse "");
        return std.fmt.allocPrint(e.scratch, "{s}{s}{s}", .{ e.options.platform.runtime_dir, stripExtension(base, ".js"), foreign_extension });
    }

    /// The output directory of a platform file: the top platform's modules
    /// go to `_platform/`, a dependency's to `_platform/_<name>/`
    /// (`boundary.md` §9.1), so a one-platform build's tree does not move.
    fn platformDir(e: *Emitter, file: SourceStore.Index) []const u8 {
        const layers = e.options.platform.file_layers;
        const dirs = e.options.platform.layer_dirs;
        if (file.int() >= layers.len) return platform_dir;
        const layer = layers[file.int()];
        return if (layer < dirs.len) dirs[layer] else platform_dir;
    }

    /// The bytes of an asset: the embedded copy when the compiler carries
    /// one, else the file on disk.
    pub fn readAsset(e: *Emitter, path: []const u8) ?[]const u8 {
        for (e.options.embedded) |asset| {
            if (std.mem.eql(u8, asset.path, path)) return asset.bytes;
        }
        return fs_read.readFileAlloc(e.session.io, Io.Dir.cwd(), path, e.scratch, .limited(max_asset_bytes)) catch null;
    }

    /// Record one output file. `bytes` is copied into the scratch arena
    /// because the printer's buffer is freed as soon as the module is done.
    /// `produce` for bytes the build already owns, gpa-allocated: they are
    /// taken rather than copied, and freed when the phase ends.
    /// What every module's map is placed against (§11): the working
    /// directory, which turns `--out` and a source path into absolute ones.
    /// Without one, `/` stands in for it, which gives the same relative URL
    /// for any two paths that do not climb above it.
    const MapRoot = struct { cwd: []const u8 };

    fn mapRoot(e: *Emitter) Allocator.Error!MapRoot {
        const cwd = std.process.currentPathAlloc(e.session.io, e.scratch) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => return .{ .cwd = "/" },
        };
        return .{ .cwd = cwd };
    }

    /// §11: the map a module's `.mjs` at `path` gets — `path.map` beside
    /// it, the `//# sourceMappingURL=` line naming it by its base name, and
    /// the URL of `file` relative to it. A file read from disk is named by
    /// its own path, so a stack trace under Node points at the file the
    /// developer edits; an embedded one has no path on disk and is
    /// `beni:///` and its store path (`beni:///core/List.beni`). Either way
    /// the map carries the text, so nothing is fetched.
    fn planMap(e: *Emitter, slot: *ModuleSlot, root: MapRoot, path: []const u8, file: SourceStore.Index) Allocator.Error!void {
        slot.map_file = try std.fmt.allocPrint(e.scratch, "{s}.map", .{path});
        slot.map_footer = try std.fmt.allocPrint(e.scratch, "//# sourceMappingURL={s}.map\n", .{std.fs.path.basenamePosix(path)});
        slot.source_url = try e.sourceUrl(root, try std.fmt.allocPrint(e.scratch, "{s}{s}", .{ e.output_prefix, slot.map_file }), file);
    }

    /// The URL of `file` in the map at `map_file`, a path in the output
    /// tree (§11.1's `sources`).
    fn sourceUrl(e: *Emitter, root: MapRoot, map_file: []const u8, file: SourceStore.Index) Allocator.Error![]const u8 {
        return e.sourceUrlWith(e.scratch, root, map_file, file);
    }

    /// `sourceUrl` into `alloc`, which a worker may call: it reads the
    /// store and the options, and writes nothing of the emitter.
    fn sourceUrlWith(e: *Emitter, alloc: Allocator, root: MapRoot, map_file: []const u8, file: SourceStore.Index) Allocator.Error![]const u8 {
        const store = &e.session.store;
        if (store.isEmbedded(file)) return std.fmt.allocPrint(alloc, "beni:///{s}", .{store.path(file)});
        const map_path = try SourceMap.absolute(alloc, root.cwd, try std.fmt.allocPrint(alloc, "{s}/{s}", .{ e.options.out_dir, map_file }));
        const source_path = try SourceMap.absolute(alloc, root.cwd, store.path(file));
        return SourceMap.relativeUrl(alloc, map_path, source_path);
    }

    fn produceOwned(e: *Emitter, relative_path: []const u8, bytes: []u8, origin: []const u8) Allocator.Error!void {
        {
            errdefer e.gpa.free(bytes);
            try e.owned.append(e.gpa, bytes);
        }
        try e.pending.append(e.scratch, .{
            .path = try std.fmt.allocPrint(e.scratch, "{s}{s}", .{ e.output_prefix, relative_path }),
            .bytes = bytes,
            .origin = try e.scratch.dupe(u8, origin),
        });
    }

    fn produce(e: *Emitter, relative_path: []const u8, bytes: []const u8, origin: []const u8) Allocator.Error!void {
        try e.pending.append(e.scratch, .{
            .path = try std.fmt.allocPrint(e.scratch, "{s}{s}", .{ e.output_prefix, relative_path }),
            .bytes = try e.scratch.dupe(u8, bytes),
            .origin = try e.scratch.dupe(u8, origin),
        });
    }

    /// **Rule 1's half that is data** (§2, *The output tree does not depend
    /// on the file system's case sensitivity*; `boundary.md` §5.2): a
    /// platform may name its own entry file, and a name a module could take
    /// puts back the very collision the `_` prefix exists to prevent. So a
    /// declared name is checked, and that check is the only reason `"entry"`
    /// was safe to add at all.
    ///
    /// One path segment, a leading `_`, a trailing `.mjs`, ASCII letters,
    /// digits, `_` or `-` between. A separator is refused rather than
    /// resolved: `_a/_b.mjs` would put the entry inside a directory subject
    /// to the same rule, and one segment is all any platform has wanted.
    fn checkEntryFileName(e: *Emitter) !void {
        const name = e.options.platform.entry;
        if (entryNameIsLegal(name)) return;
        try e.reportInFile(
            .invalid_entry_file,
            .{ .path = try e.manifestPath() },
            \\This platform declares its entry file as `{s}`, which is a name a module
            \\could take.
            \\
            \\A module is named by its path and every segment is an upper identifier
            \\(`docs/design/language.md` §5), so a name beginning with `_` is one no module
            \\can ever occupy — on macOS and Windows included, where `{s}` and a module
            \\`{s}`'s own file are one and the same. An entry file name is one path segment,
            \\begins with `_`, ends in `.mjs`, and has ASCII letters, digits, `_` or `-`
            \\between (`docs/design/boundary.md` §5.2).
        ,
            .{ name, name, try e.collidingModuleName(name) },
        );
    }

    /// The module a rejected entry file name would fold onto, for the
    /// message: the stem with its first letter upper-cased, because a module
    /// name segment always begins with a capital. `main.mjs` names `Main`
    /// and not `main`, which is not a name any module can have — the point
    /// of the sentence is the file the two would share.
    fn collidingModuleName(e: *Emitter, name: []const u8) ![]const u8 {
        const stem = stripExtension(std.fs.path.basename(name), ".mjs");
        const out = try e.scratch.dupe(u8, stem);
        if (out.len != 0) out[0] = std.ascii.toUpper(out[0]);
        return out;
    }

    /// `boundary.md` §5.2's `"exports"` key (amended 2026-10-20; §9.12 (c)):
    /// a platform may declare `"exports": "program"` and nothing else; the
    /// app's listed names must each be a name the entry file can export; and
    /// a list on a chain that declares no mode does nothing, which is almost
    /// always a mistake, so it is a `warning` (CLAUDE.md rule 7). Each fault
    /// is reported against the manifest that holds it, at 1:1 with no
    /// excerpt, as `invalid_entry_file` is.
    fn checkEntryExports(e: *Emitter) !void {
        const p = e.options.platform;
        const platform_manifest = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ p.exports_root, Manifest.file_name });
        switch (p.exports) {
            .none => {
                if (p.entry_exports.len == 0) return;
                try e.reportInFileAs(
                    .exports_ignored,
                    .warning,
                    .{ .path = try e.appManifestPath() },
                    \\This project lists {d} export{s} under `"exports"`, but the platform `{s}` declares no
                    \\`"exports"`, so the list does nothing.
                    \\
                    \\The entry file exports a name only for a platform whose manifest declares
                    \\`"exports": "program"` (`docs/design/boundary.md` §5.2). Remove the list, or
                    \\build for a platform that declares it.
                ,
                    .{ p.entry_exports.len, if (p.entry_exports.len == 1) "" else "s", p.name },
                );
                return;
            },
            .list => {
                try e.reportInFile(
                    .unknown_exports_mode,
                    .{ .path = platform_manifest },
                    \\This platform declares `"exports"` as a list, which only an app's `beni.json` may
                    \\hold.
                    \\
                    \\A platform declares the mechanism, `"exports": "program"`, and the app lists the
                    \\names (`docs/design/boundary.md` §5.2).
                ,
                    .{},
                );
                return;
            },
            .mode => |mode| if (!std.mem.eql(u8, mode, exports_program)) {
                try e.reportInFile(
                    .unknown_exports_mode,
                    .{ .path = platform_manifest },
                    \\This platform declares `"exports": "{s}"`, which the compiler does not know.
                    \\
                    \\The one mode is `"program"`: the entry file then exports what `run(main)`
                    \\returns — its `default`, and each name the app's `beni.json` lists under
                    \\`"exports"` (`docs/design/boundary.md` §5.2).
                ,
                    .{mode},
                );
                return;
            } else if (p.lowering != null and p.markup_module != null) {
                // A chain whose runtime is a markup module (`boundary.md`
                // §9.2, amended 2026-10-02) has no `run` result the entry
                // file could hold: not in this slice. Known from the chain
                // alone, so `check`, a development build and a release build
                // refuse it alike, before anything is built. A runtime
                // module without markup (§5.2, amended 2026-11-04) supplies
                // `run` alone, and the key takes it.
                try e.reportInFile(
                    .unknown_exports_mode,
                    .{ .path = platform_manifest },
                    \\This platform declares `"exports": "program"` and a runtime module, and the entry
                    \\file of a runtime module exports nothing of `run`'s result yet
                    \\(`docs/design/boundary.md` §9.12 (c)).
                ,
                    .{},
                );
                return;
            },
        }
        for (p.entry_exports, 0..) |name, i| {
            const fault: ?[]const u8 = if (!exportNameIsLegal(name))
                "is not an identifier name of ASCII letters, digits, `_` and `$` that does not begin with a digit"
            else if (std.mem.eql(u8, name, "default"))
                "is the name of the entry file's default export"
            else if (std.mem.eql(u8, name, "flush"))
                "is the name the entry file keeps for a runtime's `flush`, which a release build can write beside it"
            else if (listedBefore(p.entry_exports[0..i], name))
                "is listed twice"
            else
                null;
            if (fault) |why| try e.reportInFile(
                .invalid_entry_export,
                .{ .path = try e.appManifestPath() },
                \\This project lists `{s}` under `"exports"`, which {s}.
                \\
                \\Each name is one the entry file exports as `export {{ … as Name }}`: an ASCII
                \\identifier name, not `default` or `flush`, listed once
                \\(`docs/design/boundary.md` §9.12 (c)).
            ,
                .{ name, why },
            );
        }
    }

    /// `<app root>/beni.json`, the file an app manifest fault is reported
    /// against.
    fn appManifestPath(e: *Emitter) ![]const u8 {
        const root = e.options.platform.app_root;
        if (root.len == 0 or std.mem.eql(u8, root, ".")) return Manifest.file_name;
        return std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ root, Manifest.file_name });
    }

    /// **Rule 2** (§2): two files this build would write whose paths are
    /// equal under ASCII case folding. On APFS and NTFS they are ONE file,
    /// the second write wins, and the build exits 0 having shipped
    /// something that throws at load.
    ///
    /// Folding is `std.ascii.toLower` and nothing else. Every module name
    /// segment is an ASCII upper identifier (`SourceStore.isUpperIdent`) and
    /// every name the compiler reserves is ASCII, so there is no Unicode
    /// case folding to perform and none is performed.
    ///
    /// It runs over `pending`, which is everything the build produced and
    /// nothing it dropped, and it runs BEFORE `flush`, so a refused build
    /// leaves nothing behind exactly as `boundary.md` §4's checks do.
    /// `pending` is filled in module order — file index, never completion
    /// order — and the comparison below breaks a tie on that index, so the
    /// pair reported is the same at every `--jobs` (CLAUDE.md rule 5).
    ///
    /// It is a check of what is WRITTEN and not of what exists, which is the
    /// one place it differs from §4: a module the reachability walk dropped
    /// cannot collide with anything, because it is not there.
    fn checkOutputPaths(e: *Emitter) !void {
        const Folded = struct { key: []const u8, index: u32 };
        // A build a diagnostic stopped may have produced nothing at all.
        if (e.pending.items.len < 2) return;
        const folded = try e.scratch.alloc(Folded, e.pending.items.len);
        for (e.pending.items, folded, 0..) |output, *slot, index| {
            const key = try e.scratch.dupe(u8, output.path);
            for (key) |*c| c.* = std.ascii.toLower(c.*);
            slot.* = .{ .key = key, .index = @intCast(index) };
        }
        std.mem.sort(Folded, folded, {}, struct {
            fn lessThan(_: void, x: Folded, y: Folded) bool {
                return switch (std.mem.order(u8, x.key, y.key)) {
                    .lt => true,
                    .gt => false,
                    .eq => x.index < y.index,
                };
            }
        }.lessThan);
        for (1..folded.len) |i| {
            if (!std.mem.eql(u8, folded[i - 1].key, folded[i].key)) continue;
            const first = e.pending.items[folded[i - 1].index];
            const second = e.pending.items[folded[i].index];
            try e.reportInFile(
                .output_path_collision,
                .{ .path = first.origin },
                \\Two files this build would write have the same name on a case-insensitive
                \\file system:
                \\
                \\- `{s}`, written for `{s}`
                \\- `{s}`, written for `{s}`
                \\
                \\macOS (APFS) and Windows (NTFS) fold case, so those are ONE file there and
                \\the second would overwrite the first — the build would exit 0 and the program
                \\would throw at load. A build's output is the same set of files on every file
                \\system (`docs/design/backend.md` §2), so this is refused and nothing is
                \\written. Rename one of the two sources.
            ,
                .{ first.path, first.origin, second.path, second.origin },
            );
        }
    }

    /// Write everything, in the order it was produced. The first failure
    /// stops the build; a half-written `out/` is the price of a disk that
    /// filled up, not of a diagnostic.
    ///
    /// Around the writes, §2's *The output directory holds what the last
    /// build wrote*: the record of the previous build is read, rewritten as
    /// the union of both builds (so a build killed halfway still lists
    /// everything either may have written), the outputs are written, what
    /// only the previous build wrote is removed, and the record is rewritten
    /// with this build's files alone. An old path equal to a new
    /// one under case folding is removed only when it is another file
    /// (`OutputRecord.removeStale`).
    fn flush(e: *Emitter, old: []const OutputRecord.Entry) Error!void {
        const io = e.session.io;
        const out_dir = e.options.out_dir;
        const new = try e.scratch.alloc(OutputRecord.Entry, e.pending.items.len);
        for (e.pending.items, new) |output, *entry| entry.* = .{ .hash = OutputRecord.hash(output.bytes), .path = output.path };
        const both = try std.mem.concat(e.scratch, OutputRecord.Entry, &.{ old, new });
        try e.writeRecord(both);
        try e.writeOutputs();
        _ = try OutputRecord.removeStale(e.scratch, io, out_dir, old, new);
        try e.writeRecord(new);
    }

    /// The previous build's record, or a refusal when `--out` holds a
    /// `_manifest.txt` that is not one (`backend.md` §2). Reading such a
    /// file as an empty record would overwrite it: a user's notes of that
    /// name would be lost without a word. Refused rather
    /// than renamed around, because the name is the record's by §2's rule 1
    /// and a build that silently wrote its record elsewhere could never find
    /// it again.
    fn readRecord(e: *Emitter) Error![]const OutputRecord.Entry {
        switch (try OutputRecord.read(e.scratch, e.session.io, e.options.out_dir)) {
            .none => return &.{},
            .record => |entries| return entries,
            // A file that cannot be read says nothing about whose it is:
            // the read failure is the answer, as for any file beni reads,
            // and nothing is written.
            .unreadable => |err| {
                e.io_failure.* = .{ .path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.out_dir, OutputRecord.file_name }), .err = err };
                return error.OutputRecordUnreadable;
            },
            .unrecognised => {
                const path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.out_dir, OutputRecord.file_name });
                try e.reportInFile(
                    .unknown_output_record,
                    .{ .path = path },
                    \\The output directory already holds a `{s}` that beni did not write.
                    \\
                    \\A build records the files it writes in `{s}` and, on the next build,
                    \\removes the ones that build no longer writes (`docs/design/backend.md` §2).
                    \\This file does not begin with `beni-manifest 1`, or has a line that is not
                    \\a record line, so it is somebody else's, and writing the record would
                    \\overwrite it. Nothing was written. Move the file, or build into another
                    \\directory with `--out`.
                ,
                    .{ OutputRecord.file_name, path },
                );
                return &.{};
            },
        }
    }

    /// §2's *beni writes through no link it did not make*: every path this
    /// build would write — the record and each output — is looked at under
    /// `--out`, component by component, without following links, and the
    /// first link on each is refused, before anything is written. beni
    /// makes no links, so one there is somebody else's: a dangling
    /// `_manifest.txt` link read as no record, and the build wrote the
    /// record wherever it pointed. Each link is named once, in the order of
    /// the paths (the record first, then `pending`, which is module order).
    fn refuseLinks(e: *Emitter) !void {
        const io = e.session.io;
        const out_dir = e.options.out_dir;
        var named: std.StringHashMapUnmanaged(void) = .empty;
        const paths = try e.scratch.alloc([]const u8, e.pending.items.len + 1);
        paths[0] = OutputRecord.file_name;
        for (e.pending.items, paths[1..]) |output, *p| p.* = output.path;
        for (paths) |path| {
            const link = try OutputRecord.firstLink(e.scratch, io, out_dir, path) orelse continue;
            if ((try named.getOrPut(e.scratch, link)).found_existing) continue;
            const full = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ out_dir, path });
            const what = if (std.mem.eql(u8, full, link))
                "This build writes that file"
            else
                try std.fmt.allocPrint(e.scratch, "This build writes `{s}` inside it", .{full});
            try e.reportInFile(
                .unknown_output_record,
                .{ .path = link },
                \\`{s}` is a symbolic link, and beni never makes one in the output directory,
                \\so it is somebody else's.
                \\
                \\{s}, and writing through the link would write into whatever it points at,
                \\which may be outside the output directory altogether. Nothing was written.
                \\Remove the link, or build into another directory with `--out`.
            ,
                .{ link, what },
            );
        }
    }

    fn writeRecord(e: *Emitter, entries: []const OutputRecord.Entry) Error!void {
        const io = e.session.io;
        Io.Dir.cwd().createDirPath(io, e.options.out_dir) catch |err| {
            e.io_failure.* = .{ .path = e.options.out_dir, .err = err };
            return error.OutputPath;
        };
        const path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.out_dir, OutputRecord.file_name });
        OutputRecord.write(e.scratch, io, path, entries) catch |err| switch (err) {
            error.OutOfMemory => return error.OutOfMemory,
            else => {
                e.io_failure.* = .{ .path = path, .err = err };
                return error.OutputPath;
            },
        };
    }

    fn writeOutputs(e: *Emitter) Error!void {
        // Each directory once, and not once per file: a tree of 600 modules
        // in a dozen directories made 600 `mkdirat` calls, almost all of
        // them answered "exists". In the order the files come, so a
        // directory that cannot be made is the one the first file needing
        // it would have named.
        var made: std.StringHashMapUnmanaged(void) = .empty;
        for (e.pending.items) |output| {
            const dir = std.fs.path.dirname(output.path) orelse continue;
            if ((try made.getOrPut(e.scratch, dir)).found_existing) continue;
            const path = try std.fmt.allocPrint(e.scratch, "{s}/{s}", .{ e.options.out_dir, dir });
            Io.Dir.cwd().createDirPath(e.session.io, path) catch |err| {
                e.io_failure.* = .{ .path = path, .err = err };
                return error.OutputPath;
            };
        }
        // The files on the emit workers: every one has its own path, so no
        // two writes touch one file, and the failure reported is the first
        // in `pending` order whichever worker met it.
        const failures = try e.scratch.alloc(?anyerror, e.pending.items.len);
        @memset(failures, null);
        const all = try e.scratch.alloc(u32, e.pending.items.len);
        for (all, 0..) |*slot, i| slot.* = @intCast(i);
        try e.pool.run(all, WriteTask{ .e = e, .failures = failures }, WriteTask.write, e.wanted(all.len, files_per_writer));
        for (e.pending.items, failures) |output, failure| {
            if (failure) |err| {
                e.io_failure.* = .{ .path = try e.outputFilePath(e.scratch, output.path), .err = err };
                return error.OutputPath;
            }
            e.files_written += 1;
            e.bytes_written += output.bytes.len;
        }
    }

    fn outputFilePath(e: *const Emitter, arena: Allocator, relative: []const u8) Allocator.Error![]const u8 {
        return std.fmt.allocPrint(arena, "{s}/{s}", .{ e.options.out_dir, relative });
    }

    /// Write one of `pending`, recording a failure rather than stopping:
    /// which one is reported is decided afterwards, in `pending` order.
    const WriteTask = struct {
        e: *Emitter,
        failures: []?anyerror,

        fn write(t: WriteTask, w: *Worker, i: u32) Allocator.Error!void {
            const output = t.e.pending.items[i];
            const path = try t.e.outputFilePath(w.module.allocator(), output.path);
            Io.Dir.cwd().writeFile(t.e.session.io, .{ .sub_path = path, .data = output.bytes }) catch |err| {
                t.failures[i] = err;
            };
        }
    };
};

/// What a hand-written JavaScript file is called once the build has copied
/// it into the output tree. `backend.md` §2 requires every emitted file to be
/// `.mjs`; the `.foreign` part keeps the copy from colliding with the
/// generated module of the same name and says which half of the module it is.
pub const foreign_extension = ".foreign.mjs";

/// `source` with each `a.b.length` written `_sanitize$len(a.b)`, or null
/// where it reads none. It takes no other shape, and `source` is core's own
/// JavaScript: the test below reads every one of those files and fails on a
/// read or a store this does not take.
fn lengthsThroughLen(gpa: Allocator, source: []const u8) Allocator.Error!?[]const u8 {
    const needle = ".length";
    var out: std.ArrayList(u8) = .empty;
    var done: usize = 0;
    var at: usize = 0;
    while (std.mem.findPos(u8, source, at, needle)) |dot| {
        at = dot + needle.len;
        if (at < source.len and isIdentifierByte(source[at])) continue;
        var start = dot;
        while (start > done and (isIdentifierByte(source[start - 1]) or source[start - 1] == '.')) start -= 1;
        if (start == dot or (start > 0 and (source[start - 1] == ')' or source[start - 1] == ']'))) continue;
        try out.appendSlice(gpa, source[done..start]);
        try out.appendSlice(gpa, "_sanitize$len(");
        try out.appendSlice(gpa, source[start..dot]);
        try out.append(gpa, ')');
        done = at;
    }
    if (done == 0) return null;
    try out.appendSlice(gpa, source[done..]);
    return out.items;
}

fn isIdentifierByte(c: u8) bool {
    return std.ascii.isAlphanumeric(c) or c == '_' or c == '$';
}

test "the length rewrite takes a read of a name or a chain of them" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    const got = (try lengthsThroughLen(arena.allocator(), "const n = xs.length;\nf(d.entries.length, a.lengthy);")).?;
    try std.testing.expectEqualStrings("const n = _sanitize$len(xs);\nf(_sanitize$len(d.entries), a.lengthy);", got);
}

test "every length read of core's JavaScript goes through the sanitiser's len" {
    var arena: std.heap.ArenaAllocator = .init(std.testing.allocator);
    defer arena.deinit();
    var sources: std.ArrayList([]const u8) = .empty;
    try sources.append(arena.allocator(), derived_runtime_source);
    for (@import("core_package").assets) |asset| try sources.append(arena.allocator(), asset.bytes);
    for (sources.items) |source| {
        const got = (try lengthsThroughLen(arena.allocator(), source)) orelse source;
        // No read left, and no store turned into a call.
        var at: usize = 0;
        while (std.mem.findPos(u8, got, at, ".length")) |dot| {
            at = dot + ".length".len;
            try std.testing.expect(at < got.len and isIdentifierByte(got[at]));
        }
        at = 0;
        while (std.mem.findPos(u8, got, at, "_sanitize$len(")) |call| {
            at = std.mem.findScalarPos(u8, got, call, ')').? + 1;
            const rest = std.mem.trimStart(u8, got[at..], " ");
            try std.testing.expect(!std.mem.startsWith(u8, rest, "=") or std.mem.startsWith(u8, rest, "=="));
        }
    }
}

/// `Bir` instructions one emit worker is worth spawning for (`wanted`).
/// Lowering and printing get through about ten thousand instructions a millisecond,
/// so this is some 1.5 ms of work per thread, against a spawn and a
/// `Session.check_stack_size` mapping.
pub const insts_per_emitter = 16 * 1024;
/// Nodes one thread of the release specialiser's extraction takes before
/// another helps (`Spec.Parallel`).
pub const nodes_per_extractor = 64 * 1024;

/// The same for building the reachability edges (`Reach.Builder`), which
/// gets through about a hundred thousand instructions a millisecond.
pub const insts_per_edge_builder = 128 * 1024;

/// Output files one writing thread is worth, under the same rule: a file is
/// an open, a write and a close, some 20 µs.
pub const files_per_writer = 64;

/// The base of an imported nullary constructor's constant,
/// `<Declaring$Module>$<Ctor>` (`Lower.coreCtorApplied`, `nullaryDecls`):
/// two segments or more, each an upper-case name, so no declaration
/// (lower-case), derived function or piece (`$$`) is spelled so.
fn importedNullaryBase(base: []const u8) bool {
    var segments: u32 = 0;
    var it = std.mem.splitScalar(u8, base, '$');
    while (it.next()) |seg| {
        if (seg.len == 0 or !std.ascii.isUpper(seg[0])) return false;
        segments += 1;
    }
    return segments >= 2;
}

/// Every field of a dropped copy must exist in the kept literal with
/// exactly the same value. Conflicting or incomparable copies are not shared.
fn nullaryCovers(a: *const JsIr, av: JsIr.Node.Index, b: *const JsIr, bv: JsIr.Node.Index) bool {
    const ap = a.extraSlice(JsIr.inlineRange(a.data(av)), JsIr.Node.Index);
    const bp = b.extraSlice(JsIr.inlineRange(b.data(bv)), JsIr.Node.Index);
    for (bp) |y| {
        const by = b.data(y);
        const vb: JsIr.Node.Index = @fromBackingInt(@intCast(by.rhs));
        for (ap) |x| {
            const ax = a.data(x);
            if (!a.name(@fromBackingInt(@intCast(ax.lhs))).eql(b.name(@fromBackingInt(@intCast(by.lhs))))) continue;
            const va: JsIr.Node.Index = @fromBackingInt(@intCast(ax.rhs));
            if (a.tag(va) != b.tag(vb)) return false;
            switch (a.tag(va)) {
                .number, .string => if (!std.mem.eql(u8, a.bytes(va), b.bytes(vb))) return false,
                else => {},
            }
            break;
        } else return false;
    }
    return true;
}

/// Whether `value` is an object literal of plain properties whose values
/// are literals: what a padded nullary constructor's constant is.
fn nullaryLiteral(ir: *const JsIr, value: JsIr.Node.Index) bool {
    if (ir.tag(value) != .object) return false;
    for (ir.extraSlice(JsIr.inlineRange(ir.data(value)), JsIr.Node.Index)) |prop| {
        if (ir.tag(prop) != .property) return false;
        switch (ir.tag(@fromBackingInt(@intCast(ir.data(prop).rhs)))) {
            .null_lit, .number, .string, .true_lit, .false_lit => {},
            else => return false,
        }
    }
    return true;
}

/// Whether `name` is a legal entry file name (§2's rule 1, `boundary.md`
/// §5.2's `"entry"`): one path segment, a leading `_`, a trailing `.mjs`,
/// and ASCII letters, digits, `_` or `-` between.
///
/// The leading `_` is what does the work. A module path segment must be an
/// upper identifier, so it begins with an ASCII capital letter
/// (`SourceStore.isUpperIdent`) — and a name beginning with `_` is
/// therefore one no module can ever be written to, on a case-insensitive
/// file system included.
/// `text` as a double-quoted JavaScript string literal.
fn jsString(scratch: Allocator, out: *std.ArrayList(u8), text: []const u8) Allocator.Error!void {
    try out.append(scratch, '"');
    for (text) |c| switch (c) {
        '"' => try out.appendSlice(scratch, "\\\""),
        '\\' => try out.appendSlice(scratch, "\\\\"),
        0...0x1f => try out.print(scratch, "\\x{x:0>2}", .{c}),
        else => try out.append(scratch, c),
    };
    try out.append(scratch, '"');
}

/// An ASCII identifier name — letters, digits, `_` and `$`, not beginning
/// with a digit — written as an `export { … as Name }` clause's name and
/// inside `exports("…")` (`boundary.md` §9.12 (c)). The check is ASCII only
/// because the name is printed without escaping, as `entryNameIsLegal`'s
/// is; an export name may be any identifier name, a reserved word included.
fn exportNameIsLegal(name: []const u8) bool {
    if (name.len == 0) return false;
    if (std.ascii.isDigit(name[0])) return false;
    for (name) |c| if (!(std.ascii.isAlphanumeric(c) or c == '_' or c == '$')) return false;
    return true;
}

fn listedBefore(earlier: []const []const u8, name: []const u8) bool {
    for (earlier) |n| if (std.mem.eql(u8, n, name)) return true;
    return false;
}

fn entryNameIsLegal(name: []const u8) bool {
    if (!std.mem.startsWith(u8, name, "_")) return false;
    if (!std.mem.endsWith(u8, name, ".mjs")) return false;
    const stem = name["_".len .. name.len - ".mjs".len];
    if (stem.len == 0) return false;
    for (stem) |c| if (!(std.ascii.isAlphanumeric(c) or c == '_' or c == '-')) return false;
    return true;
}

/// `name` without `extension`, or `name` when it does not end in one.
/// Whether two root lists name the same nodes, repeats aside.
/// Whether two walks left module's survivors alike, set by set
/// (`Emitter.reusableLowerings`).
fn sameLive(a: *const Reach.Live, b: *const Reach.Live) bool {
    return a.decls.eql(b.decls) and a.derived.eql(b.derived) and a.twins.eql(b.twins) and
        a.lifts.eql(b.lifts) and a.ctors.eql(b.ctors) and a.schemas.eql(b.schemas);
}

/// `-Demit-lower-reuse-cross-check`: whether two lowerings of one module,
/// each into its own overlay, made the same tree. A name is compared by its
/// text, as the printer and `Spec` read it: the session's pool may have
/// grown between the two, so one text can be an overlay's symbol in one and
/// the pool's in the other.
fn sameIr(a: *const JsIr, ao: *const InternPool.Overlay, b: *const JsIr, bo: *const InternPool.Overlay) bool {
    const bytes = std.mem.sliceAsBytes;
    if (a.nodes.len != b.nodes.len or a.names.len != b.names.len) return false;
    if (!std.mem.eql(u8, bytes(a.nodes.items(.tag)), bytes(b.nodes.items(.tag)))) return false;
    if (!std.mem.eql(u8, bytes(a.nodes.items(.pos)), bytes(b.nodes.items(.pos)))) return false;
    if (!std.mem.eql(u8, bytes(a.nodes.items(.data)), bytes(b.nodes.items(.data)))) return false;
    if (!std.mem.eql(u32, a.extra, b.extra) or !std.mem.eql(u8, a.string_bytes, b.string_bytes)) return false;
    if (!std.meta.eql(a.body, b.body)) return false;
    if (!std.mem.eql(u8, bytes(a.node_keys), bytes(b.node_keys)) or !std.mem.eql(u8, bytes(a.name_key), bytes(b.name_key))) return false;
    if (!std.mem.eql(u8, bytes(a.far), bytes(b.far))) return false;
    for (a.names, b.names) |x, y| {
        if (x.tag != y.tag or (x.module == .none) != (y.module == .none)) return false;
        if (!std.mem.eql(u8, ao.slice(x.base), bo.slice(y.base))) return false;
        if (x.module.unwrap()) |xm| if (!std.mem.eql(u8, ao.slice(xm), bo.slice(y.module.unwrap().?))) return false;
    }
    return true;
}

fn sameStart(a: []const Lower.StartPair, b: []const Lower.StartPair) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (!std.mem.eql(u8, x.key, y.key) or !std.mem.eql(u8, x.value, y.value)) return false;
    return true;
}

fn sameStrings(a: []const []const u8, b: []const []const u8) bool {
    if (a.len != b.len) return false;
    for (a, b) |x, y| if (!std.mem.eql(u8, x, y)) return false;
    return true;
}

fn sameNodes(a: []const Reach.Node, b: []const Reach.Node) bool {
    const Of = struct {
        fn in(x: Reach.Node, list: []const Reach.Node) bool {
            for (list) |y| if (std.meta.eql(x, y)) return true;
            return false;
        }
    };
    for (a) |x| if (!Of.in(x, b)) return false;
    for (b) |x| if (!Of.in(x, a)) return false;
    return true;
}

fn stripExtension(name: []const u8, extension: []const u8) []const u8 {
    return if (std.mem.endsWith(u8, name, extension))
        name[0 .. name.len - extension.len]
    else
        name;
}

/// Largest sibling or runtime file read. Privileged JavaScript is small by
/// construction — one export per foreign value — and a file past this is a
/// mistake worth failing on rather than allocating for.
pub const max_asset_bytes = 8 * 1024 * 1024;

fn find(haystack: []const Sibling.Export, needle: []const u8) ?Sibling.Export {
    for (haystack) |item| {
        if (std.mem.eql(u8, item.name, needle)) return item;
    }
    return null;
}

fn plural(n: u32) []const u8 {
    return if (n == 1) "" else "s";
}

/// How many parameters a `foreign` declaration's annotation lists, or null
/// when it has none to read. A non-function annotation is zero: `foreign pi
/// : Float` binds to a value and not to a `() => …`.
///
/// **It is `params`, read back.** `bir/Lower` counts a `foreign`'s
/// parameters off exactly this annotation and records them there
/// (`frontend.md` §3.6), so check 4 and `js/Lower.termArity` measure the
/// sibling against ONE number. Computing it a second time here is how the
/// two came to disagree: the backend eta-expanded `List.eq` at arity 0
/// while this check happily accepted its binary sibling.
fn containsDeclared(haystack: []const Emitter.Declared, needle: []const u8) bool {
    for (haystack) |item| {
        if (std.mem.eql(u8, item.name, needle)) return true;
    }
    return false;
}

fn shortName(qualified: []const u8) []const u8 {
    const dot = std.mem.lastIndexOfScalar(u8, qualified, '.') orelse return qualified;
    return qualified[dot + 1 ..];
}

/// The module half of a manifest's `"program"` key (`Node.Program` →
/// `Node`), or the whole string when it names no module.
fn platformModule(qualified: []const u8) []const u8 {
    const dot = std.mem.lastIndexOfScalar(u8, qualified, '.') orelse return qualified;
    return qualified[0..dot];
}

/// The first type variable reachable from `inst`, or null when the type is
/// concrete. Iterative: a type is a tree the parser bounds, but the bound is
/// 4096 levels (language.md §10) and recursion here would be bounded by the
/// C stack instead of by the input.
///
/// **Total**: a fixed-size stack or a node budget would have to answer null
/// — "concrete", the ADMITTING answer — when it ran out, so a `foreign` value
/// of a record with 65 fields, one of them `a`, could pass the shape check.
/// The stack grows in `scratch` and the walk visits every node once, a type
/// being a tree.
fn firstTypeVar(scratch: Allocator, b: *const Bir, root: Bir.Inst.Index) Allocator.Error!?Bir.Inst.Index {
    var stack: std.ArrayList(Bir.Inst.Index) = .empty;
    defer stack.deinit(scratch);
    try stack.append(scratch, root);
    while (stack.pop()) |inst| {
        if (inst.int() >= b.insts.len) continue;
        const d = b.instData(inst);
        switch (b.instTag(inst)) {
            .type_var => return inst,
            .type_fn => {
                try stack.appendSlice(scratch, b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.lhs))), Bir.Inst.Index));
                try stack.append(scratch, @fromBackingInt(@intCast(d.rhs)));
            },
            .type_app => try stack.appendSlice(scratch, b.extraSlice(b.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index)),
            .type_tuple => try stack.appendSlice(scratch, b.extraSlice(Bir.inlineRange(d), Bir.Inst.Index)),
            .type_record => for (b.extraSlice(Bir.inlineRange(d), Bir.Field)) |f| try stack.append(scratch, f.value),
            .type_record_ext => return @fromBackingInt(@intCast(d.lhs)),
            else => {},
        }
    }
    return null;
}

/// The ESM specifier for `to` as written inside `from`. Both are paths under
/// the output root, so the answer is `../` once per directory `from` sits
/// in, then `to`. It always starts with `./` or `../`, because a bare
/// specifier is a package name in ESM and not a relative path.
/// The specifier of every module in `paths` as the file at `from` imports
/// it: built once per directory depth of `from` and cached in `by_depth`,
/// since `relativeSpecifier` reads nothing else of `from`.
fn specifierTable(
    arena: Allocator,
    by_depth: *std.ArrayList(?[]const []const u8),
    paths: []const []const u8,
    from: []const u8,
) Allocator.Error![]const []const u8 {
    const depth = std.mem.count(u8, from, "/");
    while (by_depth.items.len <= depth) try by_depth.append(arena, null);
    if (by_depth.items[depth]) |table| return table;
    const table = try arena.alloc([]const u8, paths.len);
    for (table, paths) |*slot, to| slot.* = try relativeSpecifier(arena, from, to);
    by_depth.items[depth] = table;
    return table;
}

/// What one written module exports, and what its `import`s of another
/// written module take (`recordLink`, `checkLinks`).
const Link = struct {
    exports: []const []const u8,
    imports: []const Import,

    /// An import of `key` from the module written at `path`, a path of
    /// the output tree.
    const Import = struct { path: []const u8, key: []const u8 };
};

/// The key a name of `ir` is matched by across modules: its module, base
/// and tag as text, since each module's names are its own overlay's.
fn linkKey(a: Allocator, slot: *Emitter.ModuleSlot, ir: *const JsIr, n: JsIr.NameIndex) Allocator.Error![]const u8 {
    const name = ir.name(n);
    const module = if (name.module.unwrap()) |m| slot.overlay.slice(m) else "";
    return std.fmt.allocPrint(a, "{s}${s}#{d}", .{ module, slot.overlay.slice(name.base), name.tag });
}

/// Record what module `slot`'s lowering `ir` exports and imports, before
/// the lowering is freed: its `export` statement's names, and each name
/// an `import` takes from another emitted module under its own name — not
/// a sibling's export, which a hand-written file supplies under its bare
/// name, nor a namespace import (`JsIr.Specifier`).
fn recordLink(a: Allocator, slot: *Emitter.ModuleSlot, ir: *const JsIr, plan: *const Opt.Plan, whole: bool) Allocator.Error!void {
    var exports: std.ArrayList([]const u8) = .empty;
    var imports: std.ArrayList(Link.Import) = .empty;
    for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| switch (ir.tag(stmt)) {
        .export_stmt => for (ir.extraSlice(JsIr.inlineRange(ir.data(stmt)), JsIr.NameIndex)) |n| {
            try exports.append(a, try linkKey(a, slot, ir, n));
        },
        .import_stmt => {
            const imp = ir.extraData(@fromBackingInt(@intCast(ir.data(stmt).lhs)), JsIr.Import);
            // The path in the output tree: a specifier is `./` or the `../`s
            // that climb to the root, then the path (`relativeSpecifier`).
            var path = ir.string_bytes[imp.source_start..][0..imp.source_len];
            if (std.mem.startsWith(u8, path, "./")) path = path[2..];
            while (std.mem.startsWith(u8, path, "../")) path = path[3..];
            for (ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| {
                if (spec.imported == .none or spec.imported != spec.local) continue;
                try imports.append(a, .{ .path = try a.dupe(u8, path), .key = try linkKey(a, slot, ir, spec.local) });
            }
        },
        else => {},
    };
    slot.link = .{ .exports = exports.items, .imports = imports.items };
    // A safety build asks one thing more of a development module: that
    // every module-qualified name it mentions is declared at its top level
    // or bound by one of its imports, which `developmentUnbound` leaves to
    // this, as a whole-program name. Asked only of a lowering that holds
    // every statement printed (`whole`): a unit spliced from an emit row is
    // not in it. A `--release` module is not asked: a name of one module
    // may be written in another (`Spec.nameIn`), and the optimiser meets
    // names it then prints no reference to (#3216).
    if (!std.debug.runtime_safety or !whole) return;
    var declared = try std.DynamicBitSetUnmanaged.initEmpty(a, ir.names.len);
    for (ir.extraSlice(ir.body, JsIr.Node.Index)) |stmt| {
        if (plan.isDropped(stmt)) continue;
        const d = ir.data(stmt);
        switch (ir.tag(stmt)) {
            .import_stmt => {
                const imp = ir.extraData(@fromBackingInt(@intCast(d.lhs)), JsIr.Import);
                for (ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| declared.set(spec.local.int());
            },
            .const_decl, .let_decl, .func_decl, .gen_decl => declared.set(d.lhs),
            else => {},
        }
    }
    for (try Rename.collectGlobals(a, ir, plan)) |n| {
        if (ir.name(n).module == .none or declared.isSet(n.int())) continue;
        const key = try linkKey(a, slot, ir, n);
        slot.undeclared_global = key[0 .. std.mem.lastIndexOfScalar(u8, key, '#') orelse key.len];
        return;
    }
}

/// The link check (`backend.md` §2, amended 2026-12-26): every name a
/// written module imports from another written module is one that module
/// exports. A development build would fail to load with a `SyntaxError`, a
/// hoisted `--release` file throw a `ReferenceError`, as a lowering that
/// called another module's declaration its module did not write once did
/// (`browser-inline.md` §8.4, amended 2026-12-26). A module this build
/// printed nothing of — a hand-written file, a module whose lowering
/// failed — has no record and is not asked. The first miss of each module
/// is kept for its report.
fn checkLinks(a: Allocator, slots: []Emitter.ModuleSlot, todo: []const u32, paths: []const []const u8) Allocator.Error!void {
    var written: std.StringHashMapUnmanaged(void) = .empty;
    var exported: std.StringHashMapUnmanaged(void) = .empty;
    for (todo) |i| {
        const link = slots[i].link orelse continue;
        try written.put(a, paths[i], {});
        for (link.exports) |key| try exported.put(a, try std.fmt.allocPrint(a, "{s}\x00{s}", .{ paths[i], key }), {});
    }
    for (todo) |i| {
        const link = slots[i].link orelse continue;
        for (link.imports) |imp| {
            if (!written.contains(imp.path)) continue;
            if (exported.contains(try std.fmt.allocPrint(a, "{s}\x00{s}", .{ imp.path, imp.key }))) continue;
            const end = std.mem.lastIndexOfScalar(u8, imp.key, '#') orelse imp.key.len;
            slots[i].missing_import = .{ .name = imp.key[0..end], .from = imp.path };
            break;
        }
    }
}

/// The first reference in `ranges` of `ir`'s body that names a local no
/// enclosing scope declares, as `--release`'s renamer finds it (`Rename`'s
/// `enter`, its safety-build `verifyBound`), or null. A development build
/// prints such a name as written, and it throws a `ReferenceError` when the
/// code runs; this is how a safety build stops it at build time
/// (`backend.md` §4 and `browser-inline.md` §8.2, amended 2026-12-25,
/// *Every binding evaluated once, its reads bound*). The renamer's other
/// findings are about short spellings, which a development build has none
/// of, so each is cleared and the walk goes on.
fn developmentUnbound(scratch: Allocator, ir: *const JsIr, ranges: []const [2]u32) Allocator.Error!?Rename.Failure {
    const met = try Rename.collectGlobals(scratch, ir, &.{});
    var globals: Rename.Globals = .{};
    for (met) |n| _ = try globals.intern(scratch, ir.name(n));
    var m = try Rename.begin(scratch, ir, &globals);
    const body = ir.extraSlice(ir.body, JsIr.Node.Index);
    for (ranges) |r| for (body[r[0]..r[1]]) |stmt| {
        try m.enter(stmt);
        if (m.failure) |f| {
            if (f.kind == .unbound) return f;
            m.failure = null;
        }
    };
    return null;
}

fn relativeSpecifier(arena: Allocator, from: []const u8, to: []const u8) Allocator.Error![]const u8 {
    const depth = std.mem.count(u8, from, "/");
    var out: std.ArrayList(u8) = .empty;
    if (depth == 0) {
        try out.appendSlice(arena, "./");
    } else {
        for (0..depth) |_| try out.appendSlice(arena, "../");
    }
    try out.appendSlice(arena, to);
    return out.items;
}

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

test "an ESM specifier is relative to the importing file's directory" {
    var a: std.heap.ArenaAllocator = .init(testing.allocator);
    defer a.deinit();
    const arena = a.allocator();
    try testing.expectEqualStrings("./_core/List.mjs", try relativeSpecifier(arena, "Main.mjs", "_core/List.mjs"));
    try testing.expectEqualStrings("../_core/List.mjs", try relativeSpecifier(arena, "Dict/Int.mjs", "_core/List.mjs"));
    try testing.expectEqualStrings("../../Main.mjs", try relativeSpecifier(arena, "a/b/C.mjs", "Main.mjs"));
    try testing.expectEqualStrings("./Main.mjs", try relativeSpecifier(arena, "Other.mjs", "Main.mjs"));
}

test "an entry file name is one `_`-prefixed segment ending in .mjs" {
    // §2's rule 1: the leading `_` is the whole guarantee, because a module
    // path segment must start with an ASCII capital.
    try testing.expect(entryNameIsLegal("_main.mjs"));
    try testing.expect(entryNameIsLegal("_start.mjs"));
    try testing.expect(entryNameIsLegal("_index-2.mjs"));
    try testing.expect(entryNameIsLegal("__.mjs"));
    // The name the emitter used to hardcode, and the module it folded onto.
    try testing.expect(!entryNameIsLegal("main.mjs"));
    try testing.expect(!entryNameIsLegal("Main.mjs"));
    // A separator would put the entry under a directory subject to the same
    // rule, so it is refused rather than resolved.
    try testing.expect(!entryNameIsLegal("_a/_b.mjs"));
    try testing.expect(!entryNameIsLegal("../_main.mjs"));
    // Extension and stem.
    try testing.expect(!entryNameIsLegal("_main.js"));
    try testing.expect(!entryNameIsLegal("_main"));
    try testing.expect(!entryNameIsLegal(".mjs"));
    try testing.expect(!entryNameIsLegal("_.mjs"));
    try testing.expect(!entryNameIsLegal(""));
}

test "a qualified platform type shortens to its own name for the hint" {
    try testing.expectEqualStrings("Program", shortName("Node.Program"));
    try testing.expectEqualStrings("Program", shortName("Program"));
}

/// +1 for a token that opens a bracket, -1 for one that closes one, 0 else.
fn bracketOf(src: []const u8, start: u32) i32 {
    if (start >= src.len) return 0;
    return switch (src[start]) {
        '(', '{', '[' => 1,
        ')', '}', ']' => -1,
        else => 0,
    };
}

test "a shared nullary literal covers all fields and rejects conflicts" {
    var b: JsIr.Builder = .init(testing.allocator);
    defer b.deinit();
    const make = struct {
        fn object(builder: *JsIr.Builder, fields: []const u32) !JsIr.Node.Index {
            var props: std.ArrayList(JsIr.Node.Index) = .empty;
            defer props.deinit(builder.gpa);
            for (fields, 0..) |v, i| {
                const name = try builder.intern(JsIr.Name.local(@fromBackingInt(@intCast(i))));
                const number = try builder.addString(if (v == 0) "0" else "1");
                const value = try builder.addParts(.number, JsIr.Node.no_pos, number[0], number[1]);
                try props.append(builder.gpa, try builder.addParts(.property, JsIr.Node.no_pos, name.int(), value.int()));
            }
            const range = try builder.addRange(props.items);
            return builder.addParts(.object, JsIr.Node.no_pos, @backingInt(range.start), @backingInt(range.end));
        }
    }.object;
    const empty = try make(&b, &.{});
    const tag = try make(&b, &.{0});
    const full = try make(&b, &.{ 0, 1 });
    const equal = try make(&b, &.{ 0, 1 });
    const conflict = try make(&b, &.{ 1, 1 });
    var ir = try b.toOwned(.empty);
    defer ir.deinit(testing.allocator);
    try testing.expect(nullaryCovers(&ir, full, &ir, empty));
    try testing.expect(nullaryCovers(&ir, full, &ir, tag));
    try testing.expect(nullaryCovers(&ir, full, &ir, equal));
    try testing.expect(!nullaryCovers(&ir, empty, &ir, tag));
    try testing.expect(!nullaryCovers(&ir, tag, &ir, full));
    try testing.expect(!nullaryCovers(&ir, full, &ir, conflict));
    try testing.expect(!nullaryCovers(&ir, conflict, &ir, full));
}
