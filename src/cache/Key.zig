//! The persistent cache's key (docs/design/fast-compiler.md §8, *The
//! persistent cache, and its key*): 128 bits over everything that can reach
//! one module's check.
//!
//! ```
//! "BENIKEY\x00"           8       magic
//! key_version: u32                7 — text imports in source_hash (6:
//!                                 core_surface over the implicit core
//!                                 modules; 5: no checker id; 4: `v2` checks core;
//!                                 3: the checker id; 2: the cutoff)
//! build_id: [16]u8                the compiler build id (`src/build_id.zig`),
//!                                 the compiler-identity component
//! package: u8                     SourceStore.Package — app, core or platform
//! name_len: u32, name             the DOTTED module name ("Json.Decode"), UTF-8
//! options_len: u32, options       the canonical option string, below
//! source_hash: [16]u8             over the module's source bytes, and over
//!                                 its text imports' paths and bytes when
//!                                 it has any (`textSourceHash`)
//! sibling_hash: [16]u8            over its sibling .js, or 16 zero bytes when
//!                                 it declares no `foreign`
//! core_surface: [16]u8            over the implicit core modules' sorted
//!                                 (module name, interface hash, digest) list
//!                                 (`Graph.implicit_core`); 16 zero bytes for a
//!                                 core module itself
//! import_count: u32
//!   per direct import, sorted by (package, name), duplicates removed:
//!     package: u8, name_len: u32, name,
//!     iface_hash: [16]u8,         `iface_bytes.hash` over the import's record
//!     digest: [16]u8              the import's dependency digest
//! ```
//!
//! **An import contributes its `(interface hash, dependency digest)` PAIR, and
//! that pair replaces its key.** It is the slice `fast-compiler.md` §8.1 has
//! been pointing at since the document was written: a module is re-checked only
//! when something it can OBSERVE about one of its imports changed. The first recipe keyed on
//! the import's own key, which is inductively every source byte that can reach
//! the check — correct, and so coarse that **a comment in one leaf re-checked
//! 624 of 634 modules** while moving 0 of 634 interface hashes.
//!
//! What the record does not say, the digest does (`checker.md` §7): the settled
//! `equatable`/`comparable`/`has_function` bits of a type no `types` row
//! describes, an alias expansion no scheme mentions, and the set of derived
//! functions the module emits. Two gaps are demonstrated rather than argued, and
//! either is a wrong program without it (`plans/m4-3.md` §6).
//!
//! **The transitive recipe survives as `finishTransitive`**, under version 1 and
//! stored nowhere, for `--cutoff-compare`'s invariant alone: old key equal ⇒ new
//! key equal.
//!
//! **The DOTTED MODULE NAME, never a path and never a `Graph.Index`.** A path
//! depends on the cwd the compiler was run from and on `--root`; an index
//! depends on which files were named on the command line. A key that carried
//! either would miss for a build that is identical in every way that matters,
//! which is a cache that does nothing — and, worse, would make the fixtures
//! that assert "these keys moved and no others" pass for the wrong reason.
//!
//! **`core` is an unconditional input of every module's check**, with no
//! import edge to say so: the solver reaches `core/Basics` directly, the
//! well-known types come from core's interfaces, and `Reach` reads core's
//! `Bir`. `core_surface`, one hash over the sorted `(module name, interface
//! hash, digest)` list of the core package, is how the key says so — and it is
//! `core_epoch` with its term changed and nothing else, which buys the property
//! that an edit to core no module can observe re-checks nothing outside core.
//! *Amended 2026-10-01:* the list is the implicit core modules' — the prelude
//! and `Task`, the ones the compiler names with no edge — and not the whole
//! package's, because a build checks only the core modules it reaches
//! (checker.md §4.1). Every other core module a check reads is an edge of it,
//! which the import terms cover, and `reads.zig`'s self-check holds every
//! check to that.
//!
//! **Keys are finished ON THE DAG**, by the worker that claimed the module
//! (`check/Incremental.zig`'s `claim`): an import's pair exists only once that import has
//! been checked or loaded. What is still serial here is the part with no import
//! term — `writeOwn`'s middle — and the propagation of uncacheability.
//!
//! **Uncacheability propagates.** A module the graph poisoned, or one an
//! earlier phase already reported on, has no well-founded key: it is marked
//! uncacheable, contributes 16 zero bytes to its importers, and marks them
//! uncacheable too. One `bool` beside the key.
//!
//! The hash is `iface_bytes.hash` — `SipHash128(1, 3)` with an all-zero key —
//! so there is one hash function in the compiler. It is **not a MAC**; the
//! threat model is accident.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Io = std.Io;
const Artifacts = @import("../Artifacts.zig");
const Bir = @import("../bir/Bir.zig");
const InternPool = @import("../InternPool.zig");
const SourceStore = @import("../SourceStore.zig");
const Graph = @import("../resolve/Graph.zig");
const iface_bytes = @import("../resolve/iface_bytes.zig");
const fs_read = @import("../fs_read.zig");

/// First eight bytes of every key's byte string.
pub const magic = "BENIKEY\x00";

/// Bumped whenever the meaning of any byte of the recipe changes. Every
/// entry written by an older recipe then misses, which is the only
/// migration a cache ever needs. **2**: an import contributes its `(interface hash, dependency
/// digest)` pair in place of its key, and `core_epoch` becomes `core_surface`
/// — the firewall cutoff (`fast-compiler.md` §8).
/// **3**: the checker id follows the build id (`checker-v2.md` §14.3), so an
/// entry one checker wrote is never read by the other.
/// **4** (`checker-v2.md` §14.3): the text `v2` changed
/// meaning, from "v2 checks the root package, v1 checks `core`" to "v2
/// checks every package", and a `--cache-build-id` pins the build id across
/// that change — so a `core` entry v1 wrote under `v2` must not be read by a
/// v2 that checks `core`.
/// **5**: v1 and `--checker` are deleted, and the checker id with
/// them (`checker-v2.md` §14.3). The build id alone is the compiler identity
/// again; the bump keeps a key without the term from ever equalling one
/// written with it.
/// **6** (`fast-compiler.md` §8, amended 2026-10-01): `core_surface` is over
/// the implicit core modules (`Graph.implicit_core`) rather than all of core,
/// because a build checks only the core modules it reaches.
/// **7** (`fast-compiler.md` §8, amended 2026-12-03): a module with a
/// compile-time text import (`language.md` §5.5) hashes its text files into
/// `source_hash` (`textSourceHash`).
pub const key_version: u32 = 7;

/// The first recipe: an import contributes its own KEY, and the
/// core term is `core_epoch` over core's keys. **Nothing is stored under it.**
/// It survives only for `--cutoff-compare`'s invariant, which needs both keys
/// of one run (`finishTransitive`).
pub const transitive_key_version: u32 = 1;

/// 128 bits, so that an accidental collision has to be impossible rather
/// than unlikely: a collision here is a wrong answer that depends on
/// history.
pub const Key = [16]u8;

/// What a term contributes when there is nothing to contribute: a module
/// with no `foreign`, a core module's `core_epoch`, an uncacheable import.
pub const none: Key = @splat(0);

/// The 32 lowercase hex digits `--cache-keys` prints, through the one hex
/// renderer in the compiler.
pub fn hex(k: Key) [32]u8 {
    return iface_bytes.hashHex(k);
}

/// One direct import's contribution. The caller sorts and deduplicates.
pub const Import = struct {
    package: SourceStore.Package,
    /// The dotted module name.
    name: []const u8,
    /// The import's own KEY, or `none` when it is uncacheable.
    key: Key,
};

/// Everything the recipe reads about one module.
pub const Terms = struct {
    build_id: [16]u8,
    package: SourceStore.Package,
    name: []const u8,
    options: []const u8,
    source_hash: [16]u8,
    sibling_hash: Key = none,
    core_epoch: Key = none,
    /// Sorted by `(package, name)`, duplicates removed.
    imports: []const Import = &.{},
};

/// **The TRANSITIVE recipe's byte string** — the first one, which `finishTransitive`
/// implements and `--cutoff-compare` still computes. The recipe in use is
/// `finish`, whose import term is a pair rather than a key; it takes the same
/// `writeOwn` middle and differs in the version word and in the terms after it.
pub fn writeBytes(gpa: Allocator, out: *std.ArrayList(u8), t: Terms) Allocator.Error!void {
    try out.appendSlice(gpa, magic);
    try appendInt(gpa, out, u32, transitive_key_version);
    try writeOwn(gpa, out, t);
    try writeRest(gpa, out, t.core_epoch, t.imports);
}

/// The middle with NO import term: build id, package, name, option string,
/// source hash, sibling hash.
///
/// **It is a slice of the byte string and not a hash of one**, which is the
/// whole point: the key's bytes are one string, and the part that depends on
/// nothing else in the project can be produced serially, once, while the rest
/// is appended on the DAG by the worker that claimed the module. `writeBytes`
/// is magic, version, this and `writeRest`, in that order, and a test asserts
/// that it still is.
///
/// The magic and the version are deliberately NOT here: `--cutoff-compare`
/// computes both recipes from one blob, and the two differ in their version.
pub fn writeOwn(gpa: Allocator, out: *std.ArrayList(u8), t: Terms) Allocator.Error!void {
    try out.appendSlice(gpa, &t.build_id);
    try out.append(gpa, @backingInt(t.package));
    try appendInt(gpa, out, u32, @intCast(t.name.len));
    try out.appendSlice(gpa, t.name);
    try appendInt(gpa, out, u32, @intCast(t.options.len));
    try out.appendSlice(gpa, t.options);
    try out.appendSlice(gpa, &t.source_hash);
    try out.appendSlice(gpa, &t.sibling_hash);
}

/// Everything `writeOwn` left out: the core term, then the import terms.
pub fn writeRest(gpa: Allocator, out: *std.ArrayList(u8), core: Key, imports: []const Import) Allocator.Error!void {
    try out.appendSlice(gpa, &core);
    try appendInt(gpa, out, u32, @intCast(imports.len));
    for (imports) |i| {
        try out.append(gpa, @backingInt(i.package));
        try appendInt(gpa, out, u32, @intCast(i.name.len));
        try out.appendSlice(gpa, i.name);
        try out.appendSlice(gpa, &i.key);
    }
}

/// `m`'s key, from its `own_terms` blob and the terms only the DAG knows.
///
/// This is the function the worker that claimed `m` calls. `scratch` holds one
/// module's byte string and may be reset the moment it returns.
pub fn finishTransitive(scratch: Allocator, own: []const u8, core: Key, imports: []const Import) Allocator.Error!Key {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(scratch);
    try bytes.appendSlice(scratch, magic);
    try appendInt(scratch, &bytes, u32, transitive_key_version);
    try bytes.appendSlice(scratch, own);
    try writeRest(scratch, &bytes, core, imports);
    return iface_bytes.hash(bytes.items);
}

// ---------------------------------------------------------------------------
// The CUTOFF recipe (`fast-compiler.md` §8, *The firewall cutoff*)
// ---------------------------------------------------------------------------

/// The recipe in which an import contributes its `(interface hash, dependency
/// digest)` pair in place of its key, and `core_epoch` becomes `core_surface`.
///
/// **The new key is COARSER than the old one and never finer**, and that is the
/// invariant `--cutoff-compare` asserts: old key equal ⇒ new key equal. The old
/// key is inductively every source byte that can reach this module's check, so
/// two builds with equal old keys have identical sources for the whole reachable
/// set — and identical sources give identical records and identical digests.
/// The OTHER direction is the cutoff itself, and what validates it is output
/// identity, not an assertion.
/// One direct import's contribution under the cutoff recipe.
pub const ImportPair = struct {
    package: SourceStore.Package,
    name: []const u8,
    iface_hash: [16]u8,
    digest: [16]u8,
};

/// `m`'s key: the recipe in use, the firewall cutoff.
pub fn finish(
    scratch: Allocator,
    own: []const u8,
    core_surface: Key,
    imports: []const ImportPair,
) Allocator.Error!Key {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(scratch);
    try bytes.appendSlice(scratch, magic);
    try appendInt(scratch, &bytes, u32, key_version);
    try bytes.appendSlice(scratch, own);
    try bytes.appendSlice(scratch, &core_surface);
    try appendInt(scratch, &bytes, u32, @intCast(imports.len));
    for (imports) |i| {
        try bytes.append(scratch, @backingInt(i.package));
        try appendInt(scratch, &bytes, u32, @intCast(i.name.len));
        try bytes.appendSlice(scratch, i.name);
        try bytes.appendSlice(scratch, &i.iface_hash);
        try bytes.appendSlice(scratch, &i.digest);
    }
    return iface_bytes.hash(bytes.items);
}

/// One edge's walk digest (`ownership-kernel.md` §7.1 rule 1; `own/Surface.zig`).
pub const WalkImport = struct {
    package: SourceStore.Package,
    name: []const u8,
    walk: [16]u8,
};

/// `m`'s key in a run that checks ownership (`ownership-kernel.md` §7.1
/// rule 1): the cutoff recipe's byte string, then `walk_core` (over the walk
/// digest of each implicit core module; `none` for a core module), then the
/// walk digest of each edge, sorted and deduplicated as `imports` is. The
/// option string of such a run has an ownership term, so no key of this
/// recipe equals one of `finish`'s, and the marker says so again.
pub fn finishWalked(
    scratch: Allocator,
    own: []const u8,
    core_surface: Key,
    imports: []const ImportPair,
    walk_core: Key,
    walks: []const WalkImport,
) Allocator.Error!Key {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(scratch);
    try bytes.appendSlice(scratch, magic);
    try appendInt(scratch, &bytes, u32, key_version);
    try bytes.appendSlice(scratch, own);
    try bytes.appendSlice(scratch, &core_surface);
    try appendInt(scratch, &bytes, u32, @intCast(imports.len));
    for (imports) |i| {
        try bytes.append(scratch, @backingInt(i.package));
        try appendInt(scratch, &bytes, u32, @intCast(i.name.len));
        try bytes.appendSlice(scratch, i.name);
        try bytes.appendSlice(scratch, &i.iface_hash);
        try bytes.appendSlice(scratch, &i.digest);
    }
    try bytes.appendSlice(scratch, "WALK");
    try appendInt(scratch, &bytes, u32, walk_key_version);
    try bytes.appendSlice(scratch, &walk_core);
    try appendInt(scratch, &bytes, u32, @intCast(walks.len));
    for (walks) |w| {
        try bytes.append(scratch, @backingInt(w.package));
        try appendInt(scratch, &bytes, u32, @intCast(w.name.len));
        try bytes.appendSlice(scratch, w.name);
        try bytes.appendSlice(scratch, &w.walk);
    }
    return iface_bytes.hash(bytes.items);
}

/// Bumped when the meaning of a byte of `finishWalked`'s walk term changes.
pub const walk_key_version: u32 = 1;

pub fn sortWalks(walks: *std.ArrayList(WalkImport)) void {
    const Less = struct {
        fn f(_: void, a: WalkImport, b: WalkImport) bool {
            if (a.package != b.package) return @backingInt(a.package) < @backingInt(b.package);
            return std.mem.lessThan(u8, a.name, b.name);
        }
    };
    std.mem.sort(WalkImport, walks.items, {}, Less.f);
    var unique: usize = 0;
    for (walks.items, 0..) |i, at| {
        if (at != 0 and walks.items[unique - 1].package == i.package and
            std.mem.eql(u8, walks.items[unique - 1].name, i.name)) continue;
        walks.items[unique] = i;
        unique += 1;
    }
    walks.shrinkRetainingCapacity(unique);
}

pub fn sortPairs(imports: *std.ArrayList(ImportPair)) void {
    const Less = struct {
        fn f(_: void, a: ImportPair, b: ImportPair) bool {
            if (a.package != b.package) return @backingInt(a.package) < @backingInt(b.package);
            return std.mem.lessThan(u8, a.name, b.name);
        }
    };
    std.mem.sort(ImportPair, imports.items, {}, Less.f);
    var unique: usize = 0;
    for (imports.items, 0..) |i, at| {
        if (at != 0 and imports.items[unique - 1].package == i.package and
            std.mem.eql(u8, imports.items[unique - 1].name, i.name)) continue;
        imports.items[unique] = i;
        unique += 1;
    }
    imports.shrinkRetainingCapacity(unique);
}

pub fn compute(gpa: Allocator, t: Terms) Allocator.Error!Key {
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    try writeBytes(gpa, &bytes, t);
    return iface_bytes.hash(bytes.items);
}

fn appendInt(gpa: Allocator, out: *std.ArrayList(u8), comptime T: type, value: T) Allocator.Error!void {
    var word: [@sizeOf(T)]u8 = undefined;
    std.mem.writeInt(T, &word, value, .little);
    try out.appendSlice(gpa, &word);
}

/// One hash over the core package's `(module name, key)` list, sorted by
/// name text — the key's way of saying that every module's check reads core
/// whether or not it has an edge to it.
pub fn coreEpoch(gpa: Allocator, entries: []const CoreEntry) Allocator.Error!Key {
    if (entries.len == 0) return none;
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    for (entries) |e| {
        try appendInt(gpa, &bytes, u32, @intCast(e.name.len));
        try bytes.appendSlice(gpa, e.name);
        try bytes.appendSlice(gpa, &e.key);
    }
    return iface_bytes.hash(bytes.items);
}

pub const CoreEntry = struct { name: []const u8, key: Key };

// ---------------------------------------------------------------------------
// The canonical option string
// ---------------------------------------------------------------------------

/// The flags that change what a module produces, and only those
/// (`fast-compiler.md` §8): `Lower.Options`' two permission bits, the
/// informational-warning switch, and the usefulness budget whose exhaustion
/// is an error of that module.
///
/// **The two permission bits are per MODULE, not per run**, because that is
/// what `Lower.Options` is: `Session.fileIsCore` and
/// `Session.fileMayDeclareForeign` are asked per file. Writing the run's
/// `--core` instead would say that `--core` changed what a core module
/// produces, which it does not — a core module is core either way — and
/// would invalidate core's entries for every corpus fixture that passes the
/// flag. The spec's string is reproduced exactly; only the source of the two
/// bits is sharpened, and sharper is a smaller key, never a wronger one.
///
/// Everything else on `Cli.Common`, `Cli.Check` and `Cli.Build` is OUT, each
/// for a reason `fast-compiler.md` §8 gives: `--jobs` because output is
/// identical for every `n` and keying on it would hide the bug that rule
/// forbids; `--root` and `--core-root` because they reach the key through
/// the module name and through `core_epoch`; `--platform` because what it
/// changes is what an import resolves to, which the import terms carry;
/// `--diagnostics`, `--self-profile`, `--explain`, `--iface-hash`,
/// `--positions` because they select a rendering; `--roundtrip-interfaces`
/// and `--roundtrip-dispatch` because a run with either must produce the
/// same record, and exempting them would excuse them from the round-trip
/// tests; `--out`, `--library`, `--release` because they are the backend's
/// and no emitted byte is cached.
pub const OptionBits = struct {
    /// `Lower.Options.core` for this module's file.
    core: bool,
    /// `Lower.Options.platform` for this module's file.
    platform: bool,
    /// The informational switch as it reaches THIS module
    /// (`informationalReaches`), not the run's.
    informational: bool,
    /// `--explain` (frontend.md §11.9): a module's cached warnings differ.
    explain: bool = false,
    pattern_budget: u32,
    /// Whether the run computes the crossing bits (checker-v2.md §36): every
    /// run that keys an app module, and the checked core'"'"'s. A run of core or
    /// a platform alone does not, and its records carry no bit, so its key
    /// says so and no run that reads the bits installs them.
    crossing: bool = true,
};

/// Whether the run's informational switch reaches a module of `package`:
/// every warning it turns on is the root package's, and `--explain` extends
/// two of them (`unit_discarded`, `prepend_in_loop`) to every package
/// (`check/Module.zig`, which asks this same function). So a core or a
/// platform module produces the same record with the switch on or off unless
/// `--explain` is given, and its key carries the bit only then — which is
/// what lets `dump`, run without the switch, hit the checked core
/// (`fast-compiler.md` §8, *The option string*, amended 2026-10-11). The
/// permission bits' argument, again: a sharper key is smaller, never wronger.
pub fn informationalReaches(informational: bool, explain: bool, package: SourceStore.Package) bool {
    return informational and (explain or package == .app);
}

/// Room for `core=0;platform=0;informational=0;explain=0;pattern_budget=` and ten
/// digits, with slack.
pub const options_buffer_len = 96;

pub fn writeOptions(buffer: *[options_buffer_len]u8, bits: OptionBits) []const u8 {
    // `crossing=0` only when it is off: a run that computes the bits keeps
    // the option string it always had.
    return std.fmt.bufPrint(buffer, "core={d};platform={d};informational={d};explain={d};pattern_budget={d}{s}", .{
        @intFromBool(bits.core),
        @intFromBool(bits.platform),
        @intFromBool(bits.informational),
        @intFromBool(bits.explain),
        bits.pattern_budget,
        if (bits.crossing) "" else ";crossing=0",
    }) catch unreachable; // `options_buffer_len` is the bound, asserted below
}

// ---------------------------------------------------------------------------
// The serial pass
// ---------------------------------------------------------------------------

/// One key and one cacheability bit per graph module, in module index order.
pub const Keys = struct {
    keys: []Key,
    /// True when this module has no well-founded key: the graph poisoned it,
    /// an earlier phase already reported on it, or one of its imports is
    /// itself uncacheable.
    uncacheable: []bool,
    /// Owned, one blob per module: `writeOwn`'s prefix, the part of the key
    /// that depends on nothing else in the project.
    ///
    /// **This is what the serial pass produces.** An import's
    /// contribution exists only once that import has been checked or loaded,
    /// so the serial pass cannot finish a key it can no longer see the terms
    /// of; what it can still do — reading and hashing every source and every
    /// sibling `.js` — is all of it, and it keeps the `cache_key` row.
    own: [][]u8 = &.{},
    /// The core term every non-core module's key takes. Computed by the serial
    /// pass while the recipe is `core_epoch` over core's KEYS, which a serial
    /// pass can still see because a core module imports nothing outside core.
    core_epoch: Key = none,
    /// Owned, per module: whether its key names the chain's markup settings
    /// (`ownTermsOf`, `reads_markup`): a walk of a module that it does not
    /// name reads none of them, which a safe build asserts
    /// (`own/Check.Options.markup_reached`).
    reads_markup: []bool = &.{},

    pub const empty: Keys = .{ .keys = &.{}, .uncacheable = &.{} };

    pub fn deinit(k: *Keys, gpa: Allocator) void {
        gpa.free(k.keys);
        gpa.free(k.uncacheable);
        gpa.free(k.reads_markup);
        for (k.own) |blob| gpa.free(blob);
        gpa.free(k.own);
        k.* = empty;
    }

    /// `m`'s `own_terms` blob, or empty when the run computed none.
    pub fn ownTerms(k: *const Keys, m: Graph.Index) []const u8 {
        if (m.int() >= k.own.len) return &.{};
        return k.own[m.int()];
    }

    /// Record the key the DAG finished for `m`. One writer per slot: the
    /// worker that claimed the module.
    pub fn set(k: *Keys, m: Graph.Index, key: Key) void {
        if (m.int() >= k.keys.len) return;
        k.keys[m.int()] = key;
    }

    pub fn len(k: *const Keys) usize {
        return k.keys.len;
    }

    /// `m`'s key, or `none` when the run computed none.
    pub fn of(k: *const Keys, m: Graph.Index) Key {
        if (m.int() >= k.keys.len) return none;
        return k.keys[m.int()];
    }

    pub fn isCacheable(k: *const Keys, m: Graph.Index) bool {
        if (m.int() >= k.uncacheable.len) return false;
        return !k.uncacheable[m.int()];
    }
};

/// A file the compiler carries rather than reads: core's siblings and the
/// chosen platform's. Its own type rather than `js/Emit.zig`'s `Asset`, so
/// that the cache does not depend on the backend to compute a key.
pub const Asset = struct { path: []const u8, bytes: []const u8 };

pub const Options = struct {
    entry_roles: []const u8 = "",
    entry_constructors: []const []const u8 = &.{},
    build_id: [16]u8,
    informational: bool,
    explain: bool = false,
    pattern_budget: u32,
    /// `native/Operations.tableDigest`, in the option string of each native
    /// module and of no other.
    native_table: [16]u8,
    /// `OptionBits.crossing`, for every module of the run.
    crossing: bool = true,
    /// Per FILE index: `Lower.Options`' two bits as that file's lowering
    /// actually ran with them.
    lower_core: []const bool,
    lower_platform: []const bool,
    /// Modules an earlier phase already reported on (`Check.Options.quiet`),
    /// per graph module. Such a module's interface is a guess the parser or
    /// the resolver made, so it has no well-founded key.
    reported: []const bool,
    embedded: []const Asset,
    io: Io,
    /// The run checks ownership (`ownership-kernel.md` §7.1):
    /// each module's option string names the checker and what its walk
    /// reads of the run. Null for every other run, whose option strings do
    /// not change.
    ownership_context: ?Ownership3 = null,
};

/// What a walk of the ownership checker reads of the run and not of a
/// source (`own/Enforce.checkModule`) and that every walk reads: whether
/// the run enforces. The build's markup type and lowering are the graph's.
/// Whether the run enforces record demands and whether host JavaScript
/// calls what a module of the root package exports are read by some walks
/// only, and the block says which (`own/Block.Module.records_read`,
/// `library_read`; kernel §7.1 rule 2, amended 2026-12-23).
pub const Ownership3 = struct {
    enforce: bool,
};

/// Every module's `own_terms` blob and cacheability bit — everything about a
/// key that depends on nothing else in the project.
///
/// **No key is finished here any more.** An import contributes its
/// `(interface hash, dependency digest)` pair, which exists only once that
/// import has been CHECKED or LOADED, so every key is finished on the DAG by
/// the worker that claimed the module (`check/Incremental.zig`'s `claim`). What stays is
/// what this pass was always the expensive part of: reading and hashing every
/// source and every sibling `.js`, and propagating uncacheability along the
/// import edges, which needs no key at all.
///
/// `scratch` is reset by the caller.
pub fn build(
    gpa: Allocator,
    scratch: Allocator,
    graph: *const Graph,
    store: *const SourceStore,
    artifacts: *const Artifacts,
    interner: *const InternPool.Global,
    options: Options,
) Allocator.Error!Keys {
    const n = graph.count();
    var out: Keys = .{
        .keys = try gpa.alloc(Key, n),
        .uncacheable = try gpa.alloc(bool, n),
        .own = try gpa.alloc([]u8, n),
        .reads_markup = try gpa.alloc(bool, n),
    };
    errdefer out.deinit(gpa);
    @memset(out.reads_markup, false);
    @memset(out.keys, none);
    @memset(out.uncacheable, true);
    @memset(out.own, &.{});

    // Whether each module imports a module of a platform at some depth
    // (`ownTermsOf`'s ownership term), along the same order.
    const platform_reach = try scratch.alloc(bool, n);
    @memset(platform_reach, false);
    // Every module's own terms, and its cacheability. Uncacheability
    // propagates along import edges and needs no key at all, so it stays
    // serial: `graph.order` visits an import before its importer.
    for (graph.order) |m| {
        for (graph.dependencies(m)) |dep| {
            if (dep == m) continue;
            if (graph.modulePackage(dep) == .platform or platform_reach[dep.int()]) platform_reach[m.int()] = true;
        }
        out.own[m.int()] = try ownTermsOf(gpa, scratch, graph, store, artifacts, interner, options, m, platform_reach);
        out.reads_markup[m.int()] = readsMarkup(graph, artifacts, interner, m, platform_reach);
        var cacheable = !graph.isPoisoned(m) and
            !(m.int() < options.reported.len and options.reported[m.int()]);
        for (graph.dependencies(m)) |dep| {
            if (dep == m) continue;
            if (!out.isCacheable(dep)) cacheable = false;
        }
        out.uncacheable[m.int()] = !cacheable;
    }

    return out;
}

/// Sort by `(package, name)` and drop duplicates, in place.
///
/// `graph.dependencies` is already deduplicated per module, but the sort is
/// what a duplicate would have to survive, so the removal is here.
pub fn sortImports(imports: *std.ArrayList(Import)) void {
    std.mem.sort(Import, imports.items, {}, importLessThan);
    var unique: usize = 0;
    for (imports.items, 0..) |i, at| {
        if (at != 0 and sameImport(imports.items[unique - 1], i)) continue;
        imports.items[unique] = i;
        unique += 1;
    }
    imports.shrinkRetainingCapacity(unique);
}

fn coreEntryLessThan(_: void, a: CoreEntry, b: CoreEntry) bool {
    return std.mem.lessThan(u8, a.name, b.name);
}

/// Whether a walk of `m` can read the chain's markup settings (`ownTermsOf`).
fn readsMarkup(graph: *const Graph, artifacts: *const Artifacts, interner: *const InternPool.Global, m: Graph.Index, platform_reach: []const bool) bool {
    const bir = artifacts.bir(graph.moduleFile(m));
    return graph.modulePackage(m) == .platform or bir.uses_markup or graph.markup.vocabulary == m or
        (m.int() < platform_reach.len and platform_reach[m.int()]) or hasViewField(bir, interner);
}

/// Whether module `bir` builds a record with a field named `view`. A
/// lowering that keeps a program's `view` slots finds the program by its
/// shape alone (`MarkupTree.viewLetSlots`: a call whose one argument is
/// such a record), in a module that need reach no platform, so the walk of
/// such a module reads the chain's lowering. A superset.
fn hasViewField(bir: *const Bir, interner: *const InternPool.Global) bool {
    for (0..bir.insts.len) |i| {
        const at: Bir.Inst.Index = @fromBackingInt(@intCast(i));
        if (bir.instTag(at) != .record) continue;
        for (bir.extraSlice(Bir.inlineRange(bir.instData(at)), Bir.Field)) |field| {
            if (std.mem.eql(u8, interner.slice(bir.symbol(field.name)), "view")) return true;
        }
    }
    return false;
}

fn ownTermsOf(
    gpa: Allocator,
    scratch: Allocator,
    graph: *const Graph,
    store: *const SourceStore,
    artifacts: *const Artifacts,
    interner: *const InternPool.Global,
    options: Options,
    m: Graph.Index,
    platform_reach: []const bool,
) Allocator.Error![]u8 {
    const file = graph.moduleFile(m);
    const module = graph.module(m);

    var options_buffer: [options_buffer_len]u8 = undefined;
    const base_options = writeOptions(&options_buffer, .{
        .core = file.int() < options.lower_core.len and options.lower_core[file.int()],
        .platform = file.int() < options.lower_platform.len and options.lower_platform[file.int()],
        .informational = informationalReaches(options.informational, options.explain, graph.modulePackage(m)),
        .explain = options.explain,
        .pattern_budget = options.pattern_budget,
        .crossing = options.crossing,
    });
    const constructor_options = if (options.entry_constructors.len != 0)
        try std.fmt.allocPrint(scratch, "{s};entry_constructors={s}", .{ base_options, try std.mem.join(scratch, ",", options.entry_constructors) })
    else
        base_options;
    const role_options = if (options.entry_roles.len != 0) try std.fmt.allocPrint(scratch, "{s};entry_roles={s}", .{ constructor_options, options.entry_roles }) else constructor_options;
    // The native table (workers-native-bindings.md, *The table digest*): a
    // native module is checked against it and its record holds the digest,
    // so without this term an entry would keep the digest of an old table.
    // Its importers see the change through the record.
    const option_string = if (graph.isNative(m))
        try std.fmt.allocPrint(scratch, "{s};native={s}", .{ role_options, iface_bytes.hashHex(options.native_table) })
    else
        role_options;
    // The markup term (`frontend.md` §9.8):
    // a module that writes markup, and
    // the vocabulary module, are checked against the chain's markup
    // settings, which reach them through no import — why a module has no
    // vocabulary, and which type is the markup type. Every other module's
    // option string is unchanged, so its key is too.
    const markup = graph.markup;
    const markup_text = if (artifacts.bir(file).uses_markup or markup.vocabulary == m)
        try std.fmt.allocPrint(scratch, "{s};markup={t},{s}.{s}", .{
            option_string,
            markup.status,
            if (markup.type_module.unwrap()) |s| interner.slice(s) else "",
            if (markup.type_name.unwrap()) |s| interner.slice(s) else "",
        })
    else
        option_string;
    // A platform module's `foreign` values are refused when their type
    // mentions the markup type and the package's own lowering is not the
    // build's (`checker-v2.md` §25.2): both lowerings reach it through no
    // import, so a platform module that declares a `foreign` carries them.
    const option_text = if (module.package == .platform and markup.type_name != .none and declaresForeign(artifacts.bir(file))) blk: {
        const own = if (module.layer < markup.layer_lowerings.len) markup.layer_lowerings[module.layer] else .none;
        break :blk try std.fmt.allocPrint(scratch, "{s};lowering={s},{s}", .{
            markup_text,
            if (own.unwrap()) |s| interner.slice(s) else "",
            if (markup.lowering.unwrap()) |s| interner.slice(s) else "",
        });
    } else markup_text;
    // The ownership checker's term (`ownership-kernel.md` §7.1), only
    // when ownership is checked: an entry then holds the checker's block, which no
    // other run reads, and a walk reads these of the run. Every module has
    // the chain's markup settings (its status, its vocabulary module, its
    // markup type and its lowering): a value of the markup type goes
    // through modules that write no markup, and the `let`s that a lowering
    // keeps are read off the vocabulary (`own/Enforce.keptLets`).
    // `--library` changes the walk of a module of the root package only,
    // and the block says whether it did (below).
    // Whether another module imports a module of the root package changes
    // its walk's message facts (`Graph.readsAsImported`, kernel §6 rule
    // 13, fact 1); a module of core or of a platform reads as imported.
    //
    // *Amended 2026-12-23 (kernel §7.1 rule 2):* the term names only what the
    // walk reads. The chain's markup settings are read where a value can be
    // of a platform's type or the module writes markup: a module of a
    // platform, one that imports one at some depth (`platform_reach`), the
    // vocabulary module, one that writes markup, or one that builds a record
    // with a `view` field (`hasViewField`). A type is declared in a
    // module of the import closure, and the walk reads the settings only of
    // such a value (`Check.Mod.isMarkup`, its program's `view` slots, its
    // markup roots), so a module of core or of an application that reaches
    // no platform walks the same under every chain and has one key for all.
    // Whether the run enforces record demands is read only by a verdict
    // with a refused record line or a limit that it makes an error, and
    // `--library` by a walk of an export that host JavaScript calls, a view
    // root, a constant read once or a message no other module builds: the
    // block says so and holds the value it read (`Block.Module.records_read`,
    // `library_read`), and no key holds either.
    const reads_markup = readsMarkup(graph, artifacts, interner, m, platform_reach);
    const final_text = if (options.ownership_context) |o| (if (!reads_markup)
        try std.fmt.allocPrint(scratch, "{s};ownership,enforce={d},imported={d}", .{
            option_text,
            @intFromBool(o.enforce),
            @intFromBool(graph.readsAsImported(m)),
        })
    else
        try std.fmt.allocPrint(scratch, "{s};ownership,enforce={d},imported={d},markup={t},{s},{s}.{s},lowering={s}", .{
            option_text,
            @intFromBool(o.enforce),
            @intFromBool(graph.readsAsImported(m)),
            markup.status,
            if (markup.vocabulary) |v| interner.slice(graph.moduleName(v)) else "",
            if (markup.type_module.unwrap()) |s| interner.slice(s) else "",
            if (markup.type_name.unwrap()) |s| interner.slice(s) else "",
            if (markup.lowering.unwrap()) |s| interner.slice(s) else "",
        })) else option_text;

    var bytes: std.ArrayList(u8) = .empty;
    errdefer bytes.deinit(gpa);
    try writeOwn(gpa, &bytes, .{
        .build_id = options.build_id,
        .package = module.package,
        .name = interner.slice(module.name),
        .options = final_text,
        .source_hash = try textSourceHash(scratch, store.bytes(file), artifacts.bir(file)),
        .sibling_hash = try siblingHash(scratch, store, artifacts, options, file),
    });
    return bytes.toOwnedSlice(gpa);
}

fn declaresForeign(bir: *const Bir) bool {
    for (bir.decls) |d| {
        if (d.kind == .foreign_value) return true;
    }
    return false;
}

fn importLessThan(_: void, a: Import, b: Import) bool {
    if (a.package != b.package) return @backingInt(a.package) < @backingInt(b.package);
    return std.mem.lessThan(u8, a.name, b.name);
}

fn sameImport(a: Import, b: Import) bool {
    return a.package == b.package and std.mem.eql(u8, a.name, b.name);
}

/// The content hash of a module's sibling JavaScript (`boundary.md` §7.3), or
/// `none` when it declares no `foreign` value.
///
/// **`foreign_value`, not `foreign_type`**, exactly as `Emit.checkSiblings`
/// decides it: a module of `foreign type` declarations alone binds to no
/// JavaScript and has no sibling to read.
///
/// A sibling the compiler carries is read from the embedded table; anything
/// else is read from disk, and a sibling that cannot be read hashes as the
/// empty string rather than failing the run. That is conservative in the
/// right direction: `boundary.md` §4's `foreign_sibling_missing` is an error
/// of the build, so a module whose sibling is unreadable never gets an entry
/// anyway.
fn siblingHash(
    scratch: Allocator,
    store: *const SourceStore,
    artifacts: *const Artifacts,
    options: Options,
    file: SourceStore.Index,
) Allocator.Error!Key {
    const bir = artifacts.bir(file);
    var declares = false;
    for (bir.decls) |d| {
        if (d.kind == .foreign_value) {
            declares = true;
            break;
        }
    }
    if (!declares) return none;

    const source_path = store.path(file);
    if (!std.mem.endsWith(u8, source_path, SourceStore.extension)) return none;
    const stem = source_path[0 .. source_path.len - SourceStore.extension.len];
    const sibling_path = try std.fmt.allocPrint(scratch, "{s}.js", .{stem});
    defer scratch.free(sibling_path);
    return siblingFileHash(scratch, options.io, options.embedded, sibling_path);
}

/// The content hash of the sibling at `sibling_path`: the embedded copy
/// when the compiler carries one, else the file on disk, else the empty
/// string.
fn siblingFileHash(scratch: Allocator, io: Io, embedded: []const Asset, sibling_path: []const u8) Allocator.Error!Key {
    for (embedded) |asset| {
        if (std.mem.eql(u8, asset.path, sibling_path)) return iface_bytes.hash(asset.bytes);
    }
    const bytes = fs_read.readFileAlloc(io, Io.Dir.cwd(), sibling_path, scratch, .limited(max_sibling_bytes)) catch
        return iface_bytes.hash("");
    defer scratch.free(bytes);
    return iface_bytes.hash(bytes);
}

/// The same bound `js/Emit.zig` reads a sibling with.
const max_sibling_bytes = 16 * 1024 * 1024;

// ---------------------------------------------------------------------------
// Tests
// ---------------------------------------------------------------------------

const testing = std.testing;

const sample_build_id: [16]u8 = .{ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16 };

/// `a`'s key differs from `b`'s. Named rather than inlined so the failure
/// message says which pair, and so the two keys are values rather than
/// temporaries taken by reference.
fn expectDifferentKeys(a: Terms, b: Terms) !void {
    const ka = try compute(testing.allocator, a);
    const kb = try compute(testing.allocator, b);
    if (std.mem.eql(u8, &ka, &kb)) {
        std.debug.print("two different inputs produced the same key {s}\n", .{&hex(ka)});
        return error.KeysCollided;
    }
}

fn sampleTerms() Terms {
    return .{
        .build_id = sample_build_id,
        .package = .app,
        .name = "Mid",
        .options = "core=0;platform=0;informational=1;pattern_budget=1000000",
        .source_hash = @splat(0xAA),
    };
}

test "the option string is the five flags and nothing else, and it fits its buffer" {
    var buffer: [options_buffer_len]u8 = undefined;
    try testing.expectEqualStrings(
        "core=0;platform=0;informational=1;explain=0;pattern_budget=1000000",
        writeOptions(&buffer, .{ .core = false, .platform = false, .informational = true, .pattern_budget = 1_000_000 }),
    );
    try testing.expectEqualStrings(
        "core=1;platform=1;informational=0;explain=1;pattern_budget=4294967295",
        writeOptions(&buffer, .{ .core = true, .platform = true, .informational = false, .explain = true, .pattern_budget = std.math.maxInt(u32) }),
    );
}

test "the key's byte string is the recipe, field by field" {
    // The BYTES and not only the digest: a recipe that dropped a term would
    // still produce 16 plausible bytes, and a test that compared only keys
    // would pass on every input that happened not to collide.
    const gpa = testing.allocator;
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    var t = sampleTerms();
    t.sibling_hash = @splat(0xBB);
    t.core_epoch = @splat(0xCC);
    t.imports = &.{
        .{ .package = .app, .name = "Leaf", .key = @splat(0xDD) },
    };
    try writeBytes(gpa, &bytes, t);

    var at: usize = 0;
    try testing.expectEqualStrings(magic, bytes.items[at..][0..8]);
    at += 8;
    try testing.expectEqual(transitive_key_version, std.mem.readInt(u32, bytes.items[at..][0..4], .little));
    at += 4;
    try testing.expectEqualSlices(u8, &sample_build_id, bytes.items[at..][0..16]);
    at += 16;
    try testing.expectEqual(@as(u8, @backingInt(SourceStore.Package.app)), bytes.items[at]);
    at += 1;
    try testing.expectEqual(@as(u32, 3), std.mem.readInt(u32, bytes.items[at..][0..4], .little));
    at += 4;
    try testing.expectEqualStrings("Mid", bytes.items[at..][0..3]);
    at += 3;
    const options_len = std.mem.readInt(u32, bytes.items[at..][0..4], .little);
    at += 4;
    try testing.expectEqualStrings(t.options, bytes.items[at..][0..options_len]);
    at += options_len;
    try testing.expectEqualSlices(u8, &@as([16]u8, @splat(0xAA)), bytes.items[at..][0..16]);
    at += 16;
    try testing.expectEqualSlices(u8, &@as([16]u8, @splat(0xBB)), bytes.items[at..][0..16]);
    at += 16;
    try testing.expectEqualSlices(u8, &@as([16]u8, @splat(0xCC)), bytes.items[at..][0..16]);
    at += 16;
    try testing.expectEqual(@as(u32, 1), std.mem.readInt(u32, bytes.items[at..][0..4], .little));
    at += 4;
    try testing.expectEqual(@as(u8, @backingInt(SourceStore.Package.app)), bytes.items[at]);
    at += 1;
    try testing.expectEqual(@as(u32, 4), std.mem.readInt(u32, bytes.items[at..][0..4], .little));
    at += 4;
    try testing.expectEqualStrings("Leaf", bytes.items[at..][0..4]);
    at += 4;
    try testing.expectEqualSlices(u8, &@as([16]u8, @splat(0xDD)), bytes.items[at..][0..16]);
    at += 16;
    try testing.expectEqual(bytes.items.len, at);
}

test "every term of the recipe moves the key" {
    // The test that would catch a term the writer forgot: change one field
    // at a time and require a different key each time. A recipe missing a
    // term is a stale entry, which is a wrong answer that depends on
    // history — the worst kind, because it is unreproducible from a clean
    // checkout.
    {
        var t = sampleTerms();
        t.build_id = @splat(0);
        try expectDifferentKeys(sampleTerms(), t);
    }
    {
        var t = sampleTerms();
        t.package = .core;
        try expectDifferentKeys(sampleTerms(), t);
    }
    {
        var t = sampleTerms();
        t.name = "Mid2";
        try expectDifferentKeys(sampleTerms(), t);
    }
    {
        var t = sampleTerms();
        t.options = "core=1;platform=0;informational=1;pattern_budget=1000000";
        try expectDifferentKeys(sampleTerms(), t);
    }
    {
        var t = sampleTerms();
        t.source_hash = @splat(0xAB);
        try expectDifferentKeys(sampleTerms(), t);
    }
    {
        var t = sampleTerms();
        t.sibling_hash = @splat(1);
        try expectDifferentKeys(sampleTerms(), t);
    }
    {
        var t = sampleTerms();
        t.core_epoch = @splat(1);
        try expectDifferentKeys(sampleTerms(), t);
    }
    {
        var with_import = sampleTerms();
        with_import.imports = &.{.{ .package = .app, .name = "Leaf", .key = none }};
        try expectDifferentKeys(sampleTerms(), with_import);

        // An import whose KEY moved moves the importer's key, which is the
        // whole inductive claim.
        var moved_key = sampleTerms();
        moved_key.imports = &.{.{ .package = .app, .name = "Leaf", .key = @splat(1) }};
        try expectDifferentKeys(with_import, moved_key);
        // As does one whose NAME moved, at the same key.
        var moved_name = sampleTerms();
        moved_name.imports = &.{.{ .package = .app, .name = "Leaves", .key = @splat(1) }};
        try expectDifferentKeys(moved_key, moved_name);
        // As does one whose PACKAGE moved.
        var moved_package = sampleTerms();
        moved_package.imports = &.{.{ .package = .core, .name = "Leaf", .key = @splat(1) }};
        try expectDifferentKeys(moved_key, moved_package);
    }
}

test "the recipe is length-prefixed, so two different splits cannot agree" {
    // Without the length words, `name = "AB", options = "C"` and
    // `name = "A", options = "BC"` would hash the same bytes — and two
    // modules would share one cache entry.
    var a = sampleTerms();
    a.name = "AB";
    a.options = "C";
    var b = sampleTerms();
    b.name = "A";
    b.options = "BC";
    try expectDifferentKeys(a, b);

    // The same for two imports whose names concatenate alike.
    var c = sampleTerms();
    c.imports = &.{
        .{ .package = .app, .name = "AB", .key = none },
        .{ .package = .app, .name = "C", .key = none },
    };
    var d = sampleTerms();
    d.imports = &.{
        .{ .package = .app, .name = "A", .key = none },
        .{ .package = .app, .name = "BC", .key = none },
    };
    try expectDifferentKeys(c, d);
}

test "the key's byte string is its own terms followed by the rest, exactly" {
    // What makes finishing a key on the DAG the SAME key the serial pass
    // produced: `writeBytes` is `writeOwn` then `writeRest`, so the split is a
    // split of one byte string and not a second recipe. A commit that let the
    // two drift would be a cache that misses everything, or worse.
    const gpa = testing.allocator;
    var t = sampleTerms();
    t.sibling_hash = @splat(0xBB);
    t.core_epoch = @splat(0xCC);
    t.imports = &.{.{ .package = .app, .name = "Leaf", .key = @splat(0xDD) }};

    var whole: std.ArrayList(u8) = .empty;
    defer whole.deinit(gpa);
    try writeBytes(gpa, &whole, t);

    var own: std.ArrayList(u8) = .empty;
    defer own.deinit(gpa);
    try writeOwn(gpa, &own, t);
    var split: std.ArrayList(u8) = .empty;
    defer split.deinit(gpa);
    try split.appendSlice(gpa, magic);
    try appendInt(gpa, &split, u32, transitive_key_version);
    try split.appendSlice(gpa, own.items);
    try writeRest(gpa, &split, t.core_epoch, t.imports);

    try testing.expectEqualSlices(u8, whole.items, split.items);
    try testing.expectEqual(try compute(gpa, t), try finishTransitive(gpa, own.items, t.core_epoch, t.imports));
}

test "the cutoff recipe is a different key, and every one of its terms moves it" {
    const gpa = testing.allocator;
    var own: std.ArrayList(u8) = .empty;
    defer own.deinit(gpa);
    try writeOwn(gpa, &own, sampleTerms());

    const pairs: []const ImportPair = &.{
        .{ .package = .app, .name = "Leaf", .iface_hash = @splat(1), .digest = @splat(2) },
    };
    const base = try finish(gpa, own.items, none, pairs);
    // Same own terms, same import NAME, a different version word: the two
    // recipes may never agree, or an entry written by one would be read by
    // the other.
    try testing.expect(!std.mem.eql(u8, &base, &try finishTransitive(gpa, own.items, none, &.{
        .{ .package = .app, .name = "Leaf", .key = @splat(1) },
    })));
    try testing.expectEqual(base, try finish(gpa, own.items, none, pairs));

    // An import's HASH and its DIGEST each move it: the first is the firewall
    // and the second is what the firewall alone cannot see.
    try testing.expect(!std.mem.eql(u8, &base, &try finish(gpa, own.items, none, &.{
        .{ .package = .app, .name = "Leaf", .iface_hash = @splat(9), .digest = @splat(2) },
    })));
    try testing.expect(!std.mem.eql(u8, &base, &try finish(gpa, own.items, none, &.{
        .{ .package = .app, .name = "Leaf", .iface_hash = @splat(1), .digest = @splat(9) },
    })));
    // And `core_surface`.
    try testing.expect(!std.mem.eql(u8, &base, &try finish(gpa, own.items, @splat(7), pairs)));
}

test "the key is a pure function: the same terms twice give the same bytes" {
    const gpa = testing.allocator;
    try testing.expectEqual(try compute(gpa, sampleTerms()), try compute(gpa, sampleTerms()));
}

test "the core epoch is a function of the sorted list, and empty core is `none`" {
    const gpa = testing.allocator;
    try testing.expectEqual(none, try coreEpoch(gpa, &.{}));
    const a: []const CoreEntry = &.{
        .{ .name = "Basics", .key = @splat(1) },
        .{ .name = "List", .key = @splat(2) },
    };
    const first = try coreEpoch(gpa, a);
    try testing.expectEqual(first, try coreEpoch(gpa, a));
    // One core module's key moving moves the epoch, which is what makes
    // "core changed" reach every module in the project.
    const moved = try coreEpoch(gpa, &.{
        .{ .name = "Basics", .key = @splat(1) },
        .{ .name = "List", .key = @splat(3) },
    });
    try testing.expect(!std.mem.eql(u8, &first, &moved));
    // And a core module appearing moves it too.
    const grown = try coreEpoch(gpa, &.{
        .{ .name = "Basics", .key = @splat(1) },
        .{ .name = "List", .key = @splat(2) },
        .{ .name = "Set", .key = @splat(2) },
    });
    try testing.expect(!std.mem.eql(u8, &first, &grown));
}

test "a sibling that grows or shrinks while it is read hashes as its whole contents" {
    // An editor or a formatter can rewrite a sibling `.js` file while a
    // build hashes it, so the size a `stat` reports may be smaller or larger
    // than what the reads return. The hash is of what the file holds, and
    // the build does not crash.
    var tmp = testing.tmpDir(.{});
    defer tmp.cleanup();
    var bytes: [4096]u8 = undefined;
    try fs_read.StaleStat.writeSample(tmp.dir, "Mod.js", &bytes);
    const sibling_path = ".zig-cache/tmp/" ++ tmp.sub_path ++ "/Mod.js";
    const want = iface_bytes.hash(&bytes);
    const io = fs_read.StaleStat.io();
    for (fs_read.StaleStat.sizes(bytes.len)) |size| {
        fs_read.StaleStat.reported = size;
        try testing.expectEqual(want, try siblingFileHash(testing.allocator, io, &.{}, sibling_path));
    }
}

/// Syntax-only frontend cache entries can survive asset edits; checked entries
/// cannot. Hash fixed-width content hashes in declaration order, without cwd paths.
fn textSourceHash(scratch: Allocator, source: []const u8, bir: *const Bir) Allocator.Error!iface_bytes.Hash {
    const source_hash = iface_bytes.hash(source);
    var parts: std.ArrayList(u8) = .empty;
    defer parts.deinit(scratch);
    for (bir.decls) |decl| {
        const path = decl.text_import.unwrap() orelse continue;
        if (parts.items.len == 0) try parts.appendSlice(scratch, &source_hash);
        const p = bir.instData(path);
        const b = bir.instData(decl.body.unwrap().?);
        try parts.appendSlice(scratch, &iface_bytes.hash(bir.string_bytes[p.lhs..][0..p.rhs]));
        try parts.appendSlice(scratch, &iface_bytes.hash(bir.string_bytes[b.lhs..][0..b.rhs]));
    }
    return if (parts.items.len == 0) source_hash else iface_bytes.hash(parts.items);
}
