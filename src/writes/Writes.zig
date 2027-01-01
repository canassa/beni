//! The read-only write-set pass (`docs/design/write-sets.md`, normative).
//!
//! For a program's `update`, per message key (§4.4), the write set: the
//! paths into the model at which the returned model may not be the same
//! JavaScript value as the old one (§1.3); for its `view`, per hole, the
//! model paths it reads (§3.6) and its class (§8.1). Nothing reads the
//! result yet: `beni dump --stage=writes` prints it (§8.1), and R3 and R4
//! will consume it (§9).
//!
//! **The domain** (§2–§3): paths, index symbols, tag facts, abstract values
//! (terms) and write sets are interned into flat word tables, so equal
//! things are one id — the hash-consing §3.1 asks for (*Terms are shared*),
//! which is what keeps a chain of `if`s a DAG and makes a fixpoint's
//! stability one integer compare.
//!
//! **The interpreter** (§3.3) walks a declaration's `Bir` with an
//! environment of terms. A top-level function is SUMMARISED once — its body
//! with each parameter a root `πᵢ` of its own — and a call instantiates the
//! summary by substitution (§4.1–§4.2); a recursive component is iterated
//! to a fixpoint (§4.3). A key is one walk of `update`'s body under the
//! key's message facts; a key is split where the walk meets a `case` on an
//! undecided path of the message (§4.4). `view` is walked with every call of
//! the program's own functions inlined, so each hole is seen with the
//! anchors of its call site (§3.6).
//!
//! **Determinism** (§7): ids are assigned in the order the walk meets
//! things, and the walk is a function of the program's text — it starts at
//! `update`, `view` and `init` and follows calls, so neither the order of
//! declarations nor `--jobs` moves it. Everything printed is sorted by text
//! or by a structural order of paths, never by an id.
//!
//! Every cap of §6.1 yields the top of its lattice — `Fresh`, `value` where
//! it lands — and never a diagnostic; the pass produces none (§0 rules).

const std = @import("std");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const IntKey = @import("../bir/IntKey.zig");
const InternPool = @import("../InternPool.zig");
const Graph = @import("../resolve/Graph.zig");
const Interface = @import("../resolve/Interface.zig");
const Dispatch = @import("../check/Dispatch.zig");
const SourceStore = @import("../SourceStore.zig");
pub const Core = @import("Core.zig");
const Lift = @import("../js/Lift.zig");

const Inst = Bir.Inst;
const Symbol = InternPool.Symbol;

const Writes = @This();

// ---------------------------------------------------------------------------
// The caps (§6.1, owner's decision O2: the recommended values)
// ---------------------------------------------------------------------------

/// k: path and value depth (§2.2, O1).
pub const k_limit: u32 = 8;
/// A: alternatives in one plain `Alt`.
pub const cap_alt: usize = 16;
/// D: nested instantiation depth.
pub const cap_inst_depth: u32 = 8;
/// I: rounds of a recursive component.
pub const cap_rounds: u32 = 4;
/// S: DAG nodes in any term.
pub const cap_size: u32 = 4096;
/// W: node visits per summary or per key; `--writes-work` lowers it.
pub const default_work: u64 = 1 << 20;
/// L: leaves of a program's key tree.
pub const cap_leaves: u32 = 256;

pub const none: u32 = std.math.maxInt(u32);

pub const Error = Allocator.Error || error{WorkCap};

pub const Input = struct {
    gpa: Allocator,
    graph: *const Graph,
    /// Per module index.
    birs: []const *const Bir,
    provenance: []const Interface.Provenance,
    /// Per module index; shorter when a module was not checked.
    dispatch: []const Dispatch,
    interner: *const InternPool.Global,
    /// Per module index.
    module_names: []const []const u8,
    packages: []const SourceStore.Package,
    /// Per module index: whether it is the program's own code, walked as
    /// an app module is — an app module, or a module of a project's
    /// platform layer above the one that owns the lowering
    /// (`browser-inline.md` §8.3, amended 2026-10-19). Empty: the app
    /// modules alone. The constructors' own modules are still recognised by
    /// `packages`. `Session.programCode` makes it.
    own: []const bool = &.{},
    /// Per module index: whether its `main` is a program the dump prints.
    targets: []const bool,
    work_cap: u64 = default_work,
    /// Whether the view walk shares the facts of two calls that give the
    /// same ones (write-sets.md, amended 2026-12-27); false walks every
    /// call, with the same result (`--writes-no-share`).
    share: bool = true,
    /// `browser-inline.md` §3–§4: the platform values a program's
    /// subscriptions and commands are read through, for a lowering that
    /// compiles them away; null for every other build, whose results do
    /// not move.
    effects: ?Effects = null,
    /// `write-sets.md`, *The caps* (the owner, 2026-10-17): the leaf cap
    /// `L`, the alternative cap `A` and the size cap `S` do not apply, for
    /// a platform whose lowering refuses a capped key; `k` and `I` stay.
    lift_caps: bool = false,
    /// A message part of a type of one constructor is split on, into its
    /// one child, for a lowering whose handlers take a key's leaf fields.
    follow_single: bool = false,
    /// Per module index: whether its record updates are written in place
    /// (`ownership-checker.md` §31.10: a clean module, in a build that
    /// enforces). Empty: no consumer reads object identity. What tells a
    /// key's `Rec` of its own base, which keeps the base's object, from a
    /// spread (`Key.replaced`, `browser-inline.md` §8.4, amended
    /// 2026-10-22).
    in_place: []const bool = &.{},
};

/// The values of a platform's `Sub` and `Cmd` the pass recognises by name
/// (`browser-inline.md` §3–§4), each `(module, declaration)` or `none`.
/// Under them the platform's other functions are walked like the
/// program's own rather than taken as opaque.
pub const Effects = struct {
    command_context: bool = false,
    sub_none: Ref = .{},
    sub_batch: Ref = .{},
    sub_map: Ref = .{},
    sub_on: Ref = .{},
    sub_listen: Ref = .{},
    cmd_none: Ref = .{},
    cmd_batch: Ref = .{},
    cmd_perform: Ref = .{},
    cmd_after_render: Ref = .{},
    /// `browser-inline.md` §4, amended 2026-11-23 (keyed commands).
    cmd_keyed: Ref = .{},
    cmd_cancel: Ref = .{},
    cmd_cancel_all: Ref = .{},
    cmd_map: Ref = .{},

    pub const Ref = struct {
        m: u32 = none,
        d: u32 = none,

        fn is(r: Ref, m: u32, d: u32) bool {
            return r.m == m and r.d == d;
        }
    };
};

/// What a key's command — or `init`'s — is (`browser-inline.md` §4).
pub const Command = struct {
    class: Class = .unknown,
    /// For `runs`: every body, a function term. For `suspends`: where the
    /// body that may suspend is, a lambda's instruction or a declaration's
    /// first in `module`.
    module: u32 = none,
    inst: u32 = none,

    pub const Class = enum { none, runs, suspends, unknown };
};

/// What a program's subscription set is (`browser-inline.md` §3).
pub const Subscriptions = struct {
    class: Class = .unknown,
    decls: []const Declaration = &.{},
    /// `no_key`: the declaration whose tagger resolves to no key.
    bad: u32 = none,

    pub const Class = enum {
        /// Read: `decls`.
        set,
        /// The set reads the model.
        model,
        /// The pass could not read the value as a set of declarations.
        unknown,
        /// A declaration's tagger gives no constructor of the message.
        no_key,
        /// A declaration's tagger gives a constructor whose key splits on
        /// the payload's own shape, or a field that is not the payload: a
        /// limit of the compiler (`browser-inline.md` §5, class 4).
        limit,
        /// A declaration's tagger, or a function a `map` composed onto it, is
        /// not proven total, so a direct send, which calls no tagger, would
        /// drop what it does (#644): the set is made where the page runs, as
        /// for `limit`, and refused where it cannot be.
        effect,
    };
};

/// One `Sub.on` declaration of a set.
pub const Declaration = struct {
    /// The key, a term: two declarations with equal keys have equal terms.
    key: u32,
    /// The index of the first declaration of the set with the same key.
    first: u32,
    /// The start, a function term.
    start: u32,
    /// A scoped body (`Sub.listen`), rather than a synchronous installer.
    waits: bool = false,
    /// The constructor the tagger gives, and the key of `Program.keys` it is.
    ctor: u32 = none,
    key_index: u32 = none,
    /// The key tree splits the constructor again on the value: the value
    /// reaches its key through the program's dispatcher, as the message the
    /// constructor makes of it (`browser-inline.md` §10.3), and `key_index`
    /// is none.
    message: bool = false,
    /// The key `key_index` names has no step that names the constructor —
    /// no step at all, or a default step last — so its handler takes the
    /// message itself, not the constructor's fields: the value reaches it
    /// as the message the tagger makes of it (`browser-inline.md` §3,
    /// amended 2026-11-09, #2258).
    whole: bool = false,
    /// Per field of the constructor: `payload` or a literal term.
    fields: []const u32 = &.{},
    /// Where the start is: its lambda's instruction or its declaration's
    /// first, in `module`.
    module: u32 = none,
    inst: u32 = none,
};

/// `Declaration.fields`: the value the start sends.
pub const field_payload: u32 = none - 1;

// ---------------------------------------------------------------------------
// Interned word tables
// ---------------------------------------------------------------------------

const Table = struct {
    words: std.ArrayList(u32) = .empty,
    starts: std.ArrayList(u32) = .empty,
    map: std.HashMapUnmanaged(Interned, void, SlotCtx, std.hash_map.default_max_load_percentage) = .empty,

    const Interned = struct { id: u32 };

    const SlotCtx = struct {
        t: *const Table,
        pub fn hash(c: SlotCtx, k: Interned) u64 {
            return hashWords(c.t.get(k.id));
        }
        pub fn eql(_: SlotCtx, a: Interned, b: Interned) bool {
            return a.id == b.id;
        }
    };

    const Adapter = struct {
        t: *const Table,
        pub fn hash(_: Adapter, s: []const u32) u64 {
            return hashWords(s);
        }
        pub fn eql(c: Adapter, s: []const u32, k: Interned) bool {
            return std.mem.eql(u32, s, c.t.get(k.id));
        }
    };

    fn hashWords(s: []const u32) u64 {
        return std.hash.Wyhash.hash(0x5157, std.mem.sliceAsBytes(s));
    }

    fn deinit(t: *Table, gpa: Allocator) void {
        t.words.deinit(gpa);
        t.starts.deinit(gpa);
        t.map.deinit(gpa);
    }

    fn get(t: *const Table, id: u32) []const u32 {
        return t.words.items[t.starts.items[id]..t.starts.items[id + 1]];
    }

    fn word(t: *const Table, id: u32, k: usize) u32 {
        return t.words.items[t.starts.items[id] + k];
    }

    fn len(t: *const Table, id: u32) u32 {
        return t.starts.items[id + 1] - t.starts.items[id];
    }

    fn count(t: *const Table) u32 {
        return if (t.starts.items.len == 0) 0 else @intCast(t.starts.items.len - 1);
    }

    /// The id of `s`, interning it. `s` must not alias `t.words`.
    fn intern(t: *Table, gpa: Allocator, s: []const u32) Allocator.Error!u32 {
        if (t.starts.items.len == 0) try t.starts.append(gpa, 0);
        const gop = try t.map.getOrPutContextAdapted(gpa, s, Adapter{ .t = t }, SlotCtx{ .t = t });
        if (gop.found_existing) return gop.key_ptr.id;
        const id: u32 = @intCast(t.starts.items.len - 1);
        try t.words.appendSlice(gpa, s);
        try t.starts.append(gpa, @intCast(t.words.items.len));
        gop.key_ptr.* = .{ .id = id };
        return id;
    }
};

// ---------------------------------------------------------------------------
// Paths (§2.1)
// ---------------------------------------------------------------------------

/// Path words: `[parent, kind, a, b]`.
pub const PathKind = enum(u32) {
    /// ρ, the old model.
    rho,
    /// μ, the message.
    mu,
    /// πᵢ of a function: `a` the function id, `b` the parameter.
    pi,
    /// εⱼ: `a` the root's id.
    eps,
    /// ιⱼ, an index parameter, as a value: `a` the root's id.
    iota,
    /// `.f`: `a` the field's symbol.
    field,
    /// `.i`: `a` the index.
    tuple,
    /// `C#i`: `a` the constructor id, `b` the argument.
    ctor,
    /// `[κ]`: `a` the index symbol.
    index,
    /// `[*]`.
    star,
    /// A **tag read** (write-sets.md, amended 2026-10-09: tag reads): not a
    /// step into the value but the read of which constructor the parent path
    /// holds. Only reads carry it — a `case`'s scrutiny, a tag fact's path —
    /// and it is exempt from the k-limit, since it goes no deeper.
    tag,
    /// Host-dependent view input, selected on every render.
    omega,
};

pub const rho_path: u32 = 0;
/// `term_origin` of a term made where no instruction was being evaluated.
pub const no_origin: u64 = std.math.maxInt(u64);
pub const mu_path: u32 = 1;

// Index symbols (§2.3): words `[kind, a, b, c]`.
pub const SymKind = enum(u32) {
    /// `[*]`'s symbol: some position.
    star,
    /// `[?]`: unknown.
    unknown,
    /// An integer literal: `a`, `b` its two halves.
    lit,
    /// A handler-evaluable expression: `a` module, `b` instruction, `c` its
    /// term — the same instruction under the same substitution (A4, N5).
    expr,
};

pub const sym_star: u32 = 0;
pub const sym_unknown: u32 = 1;

// Tag and index facts (§3.2, §3.3 *guards*): gamma words are triples
// `[kind, key, value]`, sorted.
const FactKind = enum(u32) { pos, neg, ieq, ineq };

// ---------------------------------------------------------------------------
// Terms (§3.1)
// ---------------------------------------------------------------------------

pub const Tag = enum(u32) {
    /// `[tag, path]`.
    same,
    /// `[tag, kind, x, y]`: 0 int (x, y the value's halves), 1 float (x a
    /// bytes id), 2 char (x), 3 string (x a bytes id), 4 unit.
    lit,
    /// `[tag, base, rest, (field, term)*]`, fields sorted by symbol. `base`
    /// a path or `none`; `rest`: 0 every field named (a literal), 1 the
    /// base's, 2 + deps id: every field not named is `Fresh(deps)` (B2).
    rec,
    /// `[tag, ctor, parts*]`; a nullary constructor is a literal (§3.3).
    con,
    /// `[tag, parts*]`.
    tup,
    /// `[tag, base, edit, s1, s2, (index, eps, term)*]`.
    lst,
    /// `[tag, elements*]`: a list literal, its elements kept for `init`.
    lst_lit,
    /// `[tag, deps]`.
    fresh,
    /// `[tag, kind, module, x, inst, env*]` (`FunKind`).
    fun,
    /// `[tag, scrutinee, keyed, reads, (gamma, term)*]`: `reads` is what
    /// deciding the choice read (a deps id: a `case`'s pattern reads), or
    /// `none` for the scrutinee's dependencies.
    alt,
    /// `[tag, fn, args*]`: a call through a function-valued parameter.
    app,
    /// `[tag, iota, sym, deps]`: `ι == e`, a guard on an index (§3.3).
    ixeq,
};

const FunKind = enum(u32) { top, ctor, lambda, letdef };

pub const Edit = enum(u32) {
    none,
    kept,
    append,
    prepend,
    clear,
    remove_some,
    insert,
    remove_at,
    swap,
    set,
    permute,
    replaced,
    // A `Dict`'s tags (write-sets.md, amended 2026-10-25): what the storage's
    // keys and order became. Kept apart from a list's, whose joins differ.
    d_kept,
    /// `at κ`, kind `ins`: κ appended if absent, or its value replaced.
    d_at_ins,
    /// `at κ`, kind `del`: κ removed, or nothing.
    d_at_del,
    /// `at κ`, kind `any`.
    d_at_any,
    d_swap,
    d_grow,
    d_prune,
    d_permute,
    d_clear,
    d_replaced,

    pub fn isDict(e: Edit) bool {
        return @backingInt(e) >= @backingInt(Edit.d_kept);
    }

    pub fn isAt(e: Edit) bool {
        return e == .d_at_ins or e == .d_at_del or e == .d_at_any;
    }
};

const lit_int: u32 = 0;
const lit_float: u32 = 1;
const lit_char: u32 = 2;
const lit_string: u32 = 3;
const lit_unit: u32 = 4;

// ---------------------------------------------------------------------------
// Write sets (§2.4): words `[path, kind, edit, s1, s2]*` sorted by path.
// ---------------------------------------------------------------------------

pub const WKind = enum(u32) { node, value };

pub const Write = struct {
    path: u32,
    kind: WKind,
    edit: Edit = .none,
    s1: u32 = none,
    s2: u32 = none,
    /// The write is the pass's approximation (write-sets.md, amended
    /// 2026-10-18): a value it could not see into — an opaque call's
    /// result, an application through a parameter, a record of a type it
    /// could not read — and not one it knows exactly: the term it could not
    /// see into, whose `term_origin` names where it was made, or `none`.
    /// Joined keeping the first in source order, the lower term id first
    /// among terms one instruction made; `lost_set` is every such term
    /// joined, interned and sorted by id (`lostMore` counts their places).
    lost: u32 = none,
    lost_set: u32 = none,
};

// ---------------------------------------------------------------------------
// Results
// ---------------------------------------------------------------------------

pub const Caps = packed struct(u8) {
    k: bool = false,
    a: bool = false,
    d: bool = false,
    i: bool = false,
    s: bool = false,
    w: bool = false,
    l: bool = false,
    _pad: u1 = 0,

    pub fn any(c: Caps) bool {
        return @as(u8, @bitCast(c)) & 0x7f != 0;
    }

    fn join(a: Caps, b: Caps) Caps {
        return @bitCast(@as(u8, @bitCast(a)) | @as(u8, @bitCast(b)));
    }
};

pub const ProgramKind = enum {
    sandbox,
    program,
    element,
    document,
    application,

    /// Whether `init` and `update` give a `model × Cmd msg`.
    pub fn commands(k: ProgramKind) bool {
        return k == .element or k == .document or k == .application;
    }
};

pub const KeyStep = struct {
    /// The message path split.
    path: u32,
    /// The constructor, or `none` for the default child.
    ctor: u32,
    /// How many constructors of the split type the step stands for: 1 for
    /// a named one, the unnamed siblings for the default child.
    covers: u32 = 1,
    /// A constructor of the split type, for its module (browser-direct.md,
    /// amended 2026-10-09 for S0: `constructors`).
    type_ctor: u32 = none,
};

pub const Key = struct {
    steps: []const KeyStep,
    writes: []const Write,
    caps: Caps,
    /// The model paths at which the key's result may hold another object
    /// than the old model did, minimal and sorted: a path the result does
    /// not keep as `Same`, nor as an update of its own object, which a
    /// record update written in place keeps (`browser-inline.md` §8.4,
    /// amended 2026-10-22: what a held slice rests on). A path below none
    /// of them keeps its object on every run of the key. `replaced_strict`
    /// is the same with no update trusted to keep its object, for a build
    /// in which some record update the pass walked is a spread
    /// (`Writes.spreads`).
    replaced: []const u32 = &.{},
    replaced_strict: []const u32 = &.{},
    /// `Input.effects` only: what the key's command is.
    command: Command = .{},
};

pub const HoleKind = enum { child, attribute, each };

/// What a hole of kind `each` is the list, or the value, of.
pub const Form = enum { none, for_keyed, for_positional, show };

/// A markup root's class (browser-direct.md §5.2, and its S0 amendment).
pub const SiteClass = enum { unique, shared, instanced, value };

/// Why a site is on the value path.
pub const ValueWhy = enum { none, list, recursive };

pub const Site = struct {
    module: u32,
    token: u32,
    class: SiteClass,
    /// Visits of the view walk: its call sites, with helpers inlined.
    calls: u32,
    why: ValueWhy,
};

/// An `Html.map` whose function is not a constructor's shape (§9.1); the
/// module is `none` where the call is not in the program's own modules.
pub const MapSite = struct { module: u32, token: u32 };

/// Why a program's messages are run-time values (browser-direct.md §11).
pub const Carriers = struct {
    commands: bool = false,
    maps: []const MapSite = &.{},
    msg_whole: bool = false,
};

pub const Hole = struct {
    module: u32,
    token: u32,
    kind: HoleKind,
    /// Anchored model reads, sorted, deduplicated.
    reads: []const u32,
    /// Bake-eligible (§9.1, as amended: O8 widened): every visit's
    /// expression is exactly the model path `literal_path`, whose `init`
    /// value is a string or an exact `Int` (`bake_text`), or a string
    /// literal; and the hole is an attribute, or stands alone under an
    /// allowlisted parent.
    bake: bool,
    /// The model path every visit read, or `none` (a string literal), when
    /// `bake`.
    literal_path: u32,
    /// The hole sits in a keyed `For`'s row whose key path is this.
    key_paths: []const u32,
    /// The index of the site holding it, into `Program.sites`.
    site: u32 = none,
    /// For an `each` hole: the form it is the list or the value of.
    form: Form = .none,
    /// For an `each` hole: the model path the value is exactly, on every
    /// visit, or `none` (a derived list).
    each_path: u32 = none,
    /// When `bake`: the text the template holds in the hole's place — the
    /// plain string `init` gives `literal_path`, or the literal itself
    /// (`browser-direct.md` §5.1, write-sets.md §9.1).
    bake_text: []const u8 = "",
    /// Per read, how many enclosing `For` rows it is bound through
    /// (write-sets.md, amended 2026-10-09 for S2: *which `[*]` is a row's
    /// own*): 0 for a read of the model, `d` for a read of the item of the
    /// row `d` levels deep, or of what that item holds.
    bound: []const u8 = &.{},
    /// The `each` hole of the innermost `For` whose row holds this hole —
    /// for an `each` hole, the `For` its own `For` is in — as an index into
    /// `Program.holes`, or `none` at the view's top level.
    list: u32 = none,
    /// For a hole of a `For` row whose expression is exactly a path of the
    /// row's item: that path, anchored (`ρ.rows[*].label`); `none`
    /// otherwise. What K3 bakes a row's text from.
    row_path: u32 = none,
    /// For an `each` hole K3 bakes (browser-direct.md §6, as amended for
    /// S2): `init`'s rows, each a term; empty otherwise.
    init_rows: []const u32 = &.{},
    /// For the `each` hole of a `For` keyed by a function: the anchored
    /// path of the row's item its key is exactly (`ρ.rows[*].id`), or
    /// `none` — a key computed otherwise, or the item itself.
    key_path: u32 = none,
    /// A text hole standing alone under an allowlisted parent (§9.1's
    /// rule), on every visit.
    alone: bool = false,
    /// `Program.vholes` only (write-sets.md, *a hole's facts per call*):
    /// the call path the visits came through — each the markup hole or
    /// component node whose evaluation reached it, as `module << 32 |
    /// token`, outermost first.
    path: []const u64 = &.{},
    /// A child hole whose value is a `case` (an `if` too) on every visit:
    /// the anchored reads of choosing its arm alone — the scrutinee and the
    /// facts each arm is taken under, not what the arms' values read
    /// (`browser-inline.md` §8.2, amended 2026-10-24) — sorted, with their
    /// bound depths in `selector_bound`. Null for any other hole.
    selector: ?[]const u32 = null,
    selector_bound: []const u8 = &.{},
};

/// A hole at `token` of `module` whose value is the call `inst`.
pub const HoleCall = struct { module: u32, token: u32, inst: u32 };

/// Whether any view visit takes this body on this exact call path.
pub const ViewArm = struct { module: u32, body: u32, path: []const u64, live: bool };

/// One arm of a `case` between `main` and a program: which `case`, in the
/// order the trace meets them, and which of its arms.
pub const Branch = struct { choice: u32, branch: u32 };

pub const Program = struct {
    /// The branches the page must take to mount it, outermost first
    /// (`run`): two programs of one `choice` and two arms are never both
    /// mounted (write-sets.md §8.1, amended 2026-12-31).
    when: []const Branch = &.{},
    module: u32,
    /// The declaration holding the program call.
    decl: u32,
    /// Position in `Browser.programs [ … ]`, or null.
    index: ?u32,
    kind: ProgramKind,
    recognised: bool,
    /// The model type's annotation instruction (update's second parameter),
    /// in `type_module`, or `none`.
    type_module: u32,
    type_inst: u32,
    init_literals: []const u32,
    keys: []const Key,
    summaries: []const Capped,
    holes: []Hole,
    /// The same holes once per call path (write-sets.md, *a hole's facts
    /// per call*): the consumer's, which no dump prints. `Hole.list` here
    /// indexes `vholes`.
    vholes: []Hole = &.{},
    varms: []const ViewArm = &.{},
    /// Each constant `let` the view walk evaluated, once per call path, as
    /// a hole whose `token` is the `let`'s value instruction in `module`:
    /// what a derived value reads (browser-direct.md §5.4). The consumer's;
    /// no dump prints it.
    vlets: []Hole = &.{},
    /// Each call path whose facts are another's (write-sets.md, amended
    /// 2026-12-27, *two calls that give the same facts*): no hole, edge,
    /// argument, `let`, arm, parameter or map is recorded on it or on a path
    /// that extends it. A path `from ++ s` has the facts of `to ++ s`, which
    /// may in turn be another's. The consumer's; no dump prints it.
    path_aliases: []const PathAlias = &.{},
    vedges: []Hole = &.{},
    /// Argument evaluation reads, keyed by argument index on its call path.
    vargs: []Hole = &.{},
    /// Each hole whose value is a call, and the call: whose arguments
    /// `vargs` holds the reads of, for every path that ends at the hole and
    /// for one that shares another's facts. In the order the walk met them.
    hole_calls: []const HoleCall = &.{},
    view_reads: []const u32 = &.{rho_path},
    /// The view's walk reached W: every hole reads ρ, and the dump says so.
    view_capped: bool = false,
    subscription_reads: []const u32 = &.{rho_path},
    /// A document's or an application's title: the model paths the `title`
    /// field of the view's result reads (`browser-inline.md` §10.2, amended
    /// 2026-11-10). ρ for every other kind, and when the view's walk was
    /// cut short: the top, never a partial read set.
    title_reads: []const u32 = &.{rho_path},
    /// `Input.effects` only: the subscription set and `init`'s command.
    subscriptions: Subscriptions = .{},
    /// The record's `subscriptions` field, the instruction its value is in
    /// `subscriptions_module`, or `none`: what a program site never
    /// evaluates (`browser-inline.md` §7).
    subscriptions_module: u32 = none,
    subscriptions_inst: u32 = none,
    init_command: Command = .{},
    /// The markup roots the view walk reached, in the order it met them
    /// (`Hole.site` indexes this; the dump sorts by position).
    sites: []const Site = &.{},
    carriers: Carriers = .{},
    /// The message type's constructor count, or 0 when unknown.
    msg_ctors: u32 = 0,
    /// The name of the message type's one constructor, when it has one: what a
    /// key of no steps, `(any)` in the dump, is to the program's author.
    msg_only: []const u8 = "",
    /// The model's record fields, by its type; 0 when the model is not a
    /// record, `none` when its type is not known. What tells a model of one value
    /// from a record of several (`browser-inline.md` §5, the owner,
    /// 2026-10-17).
    model_fields: u32 = 0,
    /// The top-level declaration `update` names, or `none` for an `update`
    /// that is not one: where its annotation is, whose message type a
    /// `--fuzz` build keeps as JavaScript sees it (`js/Emit.zig`).
    update_module: u32 = none,
    update_decl: u32 = none,
    /// The record's `update` field, the instruction its value is in
    /// `fields_module`, or `none` where the call's record is not found: whose
    /// type, as the checker records it, has the message type (`dump --stage=writes
    /// --msg-types`, browser-direct.md §8.3, amended 2026-12-31). Set for a
    /// program the pass does not recognise too.
    fields_module: u32 = none,
    update_inst: u32 = none,
    /// Each parameter of a function the view walk called, per call path, and
    /// what the walk handed it: one exact model path every time, a value
    /// closed over nothing the model holds, or neither (`browser-inline.md`
    /// §8.4, amended 2026-10-22: how a root reaches its arguments). Sorted by
    /// module, parameter instruction and call path.
    view_params: []const ViewParam = &.{},
    /// Each `Html.map` of a constructor the view walk evaluated, with its
    /// call path — the markup hole it is in — and the constructor, in the
    /// order the walk met them: an inner map before the one around it.
    map_ctors: []const MapCtor = &.{},
    /// `browser-inline.md` §8.4, amended 2026-10-22: the pushed-state routes
    /// of `update`'s arms (`findRoutes`), when the program's records are
    /// written in place.
    routes: Routes = .{},
};

pub const MapCtor = struct { path: []const u64, ctor: u32 };

/// The routes (§8.4, amended 2026-10-22, *Program-owned keys and pushed
/// state*): places in `update`'s arms, each a tail of the arm, where a field
/// of the model is given `F x model.f` — `F` a function whose result is the
/// old value it is handed or a value made from `x` alone, with no part of the
/// old value — and nothing on the way to the tail holds any part of the
/// model. Each such place is lowered as a copy of the result into the old
/// object, which keeps its identity: `Routes.rows` are the fields and their
/// functions, `sites` the places.
pub const Routes = struct {
    rows: []const RouteRow = &.{},
    sites: []const RouteSite = &.{},
};

pub const RouteRow = struct {
    /// The model's field, a symbol.
    field: u32,
    /// The function `F`, `(module, declaration)`.
    fn_module: u32,
    fn_decl: u32,
    /// The record type's fields at the field, those that are records of
    /// their own each with its own plan: what the copy writes.
    plan: []const PlanItem,
    /// The tail's call `F x model.f`, an instruction of `module`.
    module: u32 = none,
    call: u32 = none,
    /// When `F`'s body is exactly `Result.withDefault (Json.decodeValue x)
    /// old`, or `case Json.decodeValue x of Ok new → { … }; Err _ → old`
    /// (`case_form`): the `decodeValue` call, an instruction of
    /// `fn_module`; `none` otherwise (§8.4, amended 2026-10-24).
    decode: u32 = none,
    /// The `case` form's record (§8.4, amended 2026-10-24, #946): the
    /// fields it gives a constant, each with the constant's instruction of
    /// `fn_module`, and the fields it copies from `new` under their own
    /// names, as symbols.
    case_form: bool = false,
    consts: []const RowConst = &.{},
    copied: []const u32 = &.{},
    /// Set by the emitter once the program's shapes are decided: the codec,
    /// in `fn_module`'s plan, of a `decode` that is a shape run, whose
    /// shape the row holds in place of `F`; `none` otherwise.
    shape: u32 = none,
};

pub const PlanItem = struct { field: u32, sub: ?[]const PlanItem = null };
pub const RowConst = struct { field: u32, value: u32 };

pub const RouteSite = struct {
    module: u32,
    /// The instruction: a `record_update` of the model (`update`), a record
    /// of every field of the model (`record`), or a `case` on a key whose
    /// branches are `update`s of one field each and whose default is the
    /// model (`keyed`).
    inst: u32,
    kind: enum { update, record, keyed },
    /// `update`, `record`: one row per field written, with the instruction
    /// of its `x`. `keyed`: one row per branch, `raws` its one `x`, `keys`
    /// the branches' literals.
    rows: []const u32,
    raws: []const u32,
    keys: []const []const u8 = &.{},
    /// The model's local in the site's declaration.
    model: u32,
};

pub const ViewParam = struct {
    module: u32,
    /// The parameter pattern's instruction.
    param: u32,
    path: []const u64,
    /// The model path the argument is exactly, with no choice controlling
    /// it, or `none`.
    exact: u32 = none,
    /// The argument is closed over nothing the model holds: the same value
    /// on every evaluation.
    constant: bool = false,
};

pub const Capped = struct { module: u32, decl: u32, caps: Caps };

// ---------------------------------------------------------------------------
// State
// ---------------------------------------------------------------------------

const Mode = enum { summary, key, view, init, closed };

const SummaryState = union(enum) {
    absent,
    active: struct { depth: u32, approx: u32 },
    done: u32,
};

const SummaryFrame = struct {
    fn_id: u32,
    low: u32,
    hit: bool = false,
    members: std.ArrayList(u32) = .empty,
};

const Ctx = struct {
    mode: Mode,
    work: u64 = 0,
    caps: Caps = .{},
    /// Key mode: the message path the next split is at, `none` while none.
    split_path: u32 = none,
    /// View mode: the key path of the keyed `For` row being walked.
    row_key: u32 = none,
    /// View mode: how many `For` rows, and list elements, the walk is in.
    in_row: u32 = 0,
    in_list: u32 = 0,
    /// View mode: the `each` hole (an index into `holes`) of the innermost
    /// `For` row being walked, or `none`.
    each: u32 = none,
    /// View mode: the innermost `For` row's item root, or `none`.
    row_item: u32 = none,
    /// View mode: the call path the walk is on (an index into
    /// `call_paths`; 0, the empty path, in `view`'s own markup), and the
    /// innermost `For`'s `each` hole among the holes per path.
    call_path: u32 = 0,
    veach: u32 = none,
    /// View mode: `call_path` or a path it extends is shared (*two calls
    /// that give the same facts*): a fact recorded on it is checked
    /// (`touch`).
    guarded: bool = false,
};

/// A call of the view walk whose facts another call shares (write-sets.md,
/// amended 2026-12-27, *two calls that give the same facts*): what it was
/// handed, what its walk asked of the walk around it, and what it gave.
const MemoEntry = struct {
    m: u32,
    d: u32,
    args: []const u32,
    g: u32,
    row_item: u32,
    in_row: u32,
    in_list: u32,
    row_key: u32,
    each: u32,
    veach: u32,
    cur_site: u32,
    let_live: bool,
    /// The innermost holder (`holders`) and `walk_platform`.
    holder: u64,
    loop_sig: u64,
    walk_platform: bool,
    /// `inst_depth` at the call, and the deepest check of the depth cap its
    /// walk made, relative to it (`none`: none).
    depth: u32,
    rmax: u32,
    /// The functions whose being entered its walk asked, and whether each
    /// was entered around the call.
    queries: []const Query,
    /// The call path its facts are on; `none` once a later fact changed
    /// them.
    node: u32,
    result: u32,
    lets: u32,
    ticks: u64,
    caps: Caps,
    /// Per markup root, its visits.
    sites: []const [2]u32,
    /// What the call's walk added to the holes by position (`holes`), per
    /// hole: the visits' facts, as `mergeHole` adds them.
    holes: []const HoleSum,

    const Query = struct { key: u64, outside: bool };
};

/// A walk being recorded as a `MemoEntry`.
const MemoFrame = struct {
    node: u32,
    active_len: usize,
    depth: u32,
    rmax: u32 = none,
    queries: std.AutoArrayHashMapUnmanaged(u64, void) = .empty,
    sites: std.AutoArrayHashMapUnmanaged(u32, u32) = .empty,
    holes: std.AutoArrayHashMapUnmanaged(u32, HoleAcc) = .empty,
    /// The walk recorded a fact by position that names a root of its own
    /// or of its arguments: another call's would name another root, so no
    /// call shares this one's facts.
    impure: bool = false,

    fn deinit(fr: *MemoFrame, gpa: Allocator) void {
        fr.queries.deinit(gpa);
        fr.sites.deinit(gpa);
        for (fr.holes.values()) |*h| h.deinit(gpa);
        fr.holes.deinit(gpa);
    }
};

const HoleSum = struct { hole: u32, acc: HoleAcc };

/// A call path that shares another's facts, and the roots its call was
/// handed that stand for the other's (`AliasRec.pairs`), whose meanings must
/// agree once the walk is done.
const AliasRec = struct { from: u32, to: u32, pairs_start: u32, pairs_end: u32 };

/// `Program.path_aliases`: a call path, and the call path whose facts it has.
pub const PathAlias = struct { from: []const u64, to: []const u64 };

const SiteAcc = struct {
    module: u32,
    token: u32,
    visits: u32 = 0,
    row: bool = false,
    list: bool = false,
    /// The functions holding the root on each visit, as `active` keys: the
    /// top-level declaration's and the innermost function's.
    holders: std.ArrayList(u64) = .empty,
};

const HoleAcc = struct {
    module: u32,
    token: u32,
    kind: HoleKind,
    reads: std.ArrayList(u32) = .empty,
    alone: bool,
    /// `none` until visited; `none - 1` once two visits disagree.
    literal_path: u32 = unvisited,
    literal_ok: bool = true,
    in_row: bool = true,
    key_paths: std.ArrayList(u32) = .empty,
    site: u32 = none,
    form: Form = .none,
    /// `unvisited`, the one model path every visit's value is, or `none`.
    each_path: u32 = unvisited,
    /// The string literal's term, when the hole's expression is one.
    lit_term: u32 = none,
    /// Per read (`reads`), its bound depth (`Hole.bound`), the least over
    /// every visit.
    bound: std.ArrayList(u8) = .empty,
    /// `unvisited`, the innermost enclosing `each` hole, or `none` — and
    /// `none` too once two visits disagree.
    list: u32 = unvisited,
    /// `unvisited`, the anchored item path every visit's expression is
    /// exactly (`Hole.row_path`), or `none`.
    row_path: u32 = unvisited,
    /// An `each` hole's: `unvisited`, its row's key path (`Hole.key_path`),
    /// or `none`.
    key_path: u32 = unvisited,
    /// A hole per path's call path (`call_paths`).
    path: u32 = 0,
    /// The reads of choosing a branch hole's arm (`Hole.selector`), while
    /// every visit was a `case` the pass chose by an `Alt`.
    sel_reads: std.ArrayList(u32) = .empty,
    sel_bound: std.ArrayList(u8) = .empty,
    sel: enum { unvisited, branch, other } = .unvisited,

    const unvisited: u32 = none - 2;
    const string_literal: u32 = none;

    /// No visit yet, of the hole `h` is.
    fn blank(h: *const HoleAcc) HoleAcc {
        return .{ .module = h.module, .token = h.token, .kind = h.kind, .alone = h.alone, .site = h.site, .path = h.path };
    }

    fn deinit(h: *HoleAcc, gpa: Allocator) void {
        h.reads.deinit(gpa);
        h.key_paths.deinit(gpa);
        h.bound.deinit(gpa);
        h.sel_reads.deinit(gpa);
        h.sel_bound.deinit(gpa);
    }
};

gpa: Allocator,
arena_state: std.heap.ArenaAllocator,
in: Input,

paths: Table = .{},
path_len: std.ArrayList(u8) = .empty,
syms: Table = .{},
gammas: Table = .{},
deps_t: Table = .{},
terms: Table = .{},
term_depth: std.ArrayList(u8) = .empty,
term_deps: std.ArrayList(u32) = .empty,
/// Per term: the instruction being evaluated when it was first made,
/// `module << 32 | inst`, or `no_origin` — where an approximation came
/// from, for a diagnostic that names it (`Write.lost`).
term_origin: std.ArrayList(u64) = .empty,
/// The instruction `eval` is in, as `term_origin` spells it.
cur_origin: u64 = no_origin,
wsets: Table = .{},
/// `Write.lost_set`s: sorted term ids.
lost_sets: Table = .{},
bytes: std.ArrayList(u8) = .empty,
bytes_t: Table = .{},
scratch: std.ArrayList(u32) = .empty,

/// Dense function and constructor ids: per module, the first id.
fn_base: []u32 = &.{},
ctor_base: []u32 = &.{},
/// Per constructor id: its module and `Bir.ctors` index.
ctor_module: []u32 = &.{},
summaries: []SummaryState = &.{},
summary_caps: []Caps = &.{},
summary_stack: std.ArrayList(SummaryFrame) = .empty,
top_values: []u32 = &.{},

/// Per ε/ι root id: the model path (or deps) it anchors to (§3.6).
root_base: std.ArrayList(u32) = .empty,
root_base_is_deps: std.ArrayList(bool) = .empty,
/// Per root id: for a `For` row's item root, how many rows deep it is
/// (1 for a row of the view's own `For`); 0 for any other root.
root_row: std.ArrayList(u8) = .empty,
root_control: std.ArrayList(bool) = .empty,
resolve_view_controls: bool = false,
/// Caller instruction identity; nested markup holes save/replace their own collector.
entry_call: ?struct { module: u32, inst: u32 } = null,
view_args: std.HashMapUnmanaged(VHoleKey, ViewArg, std.hash_map.AutoContext(VHoleKey), std.hash_map.default_max_load_percentage) = .empty,

/// Each `Html.map` of a constructor the view walk evaluated, by its call
/// path, in the order met (`Program.map_ctors`).
map_ctor_acc: std.ArrayList([2]u32) = .empty,
view_arms: std.HashMapUnmanaged(VHoleKey, bool, std.hash_map.AutoContext(VHoleKey), std.hash_map.default_max_load_percentage) = .empty,

next_root: u32 = 0,

ctx: Ctx = .{ .mode = .closed },
command_probe: ?*CommandProbe = null,
inst_depth: u32 = 0,
active: std.ArrayList(u64) = .empty,
split_ctors: std.ArrayList(u32) = .empty,
diff_memo: std.HashMapUnmanaged(DiffKey, u32, std.hash_map.AutoContext(DiffKey), std.hash_map.default_max_load_percentage) = .empty,
/// `gammaAdd`'s and `gammaJoin`'s scratch, kept across their calls.
gamma_list: std.ArrayList(Fact) = .empty,
gamma_join_list: std.ArrayList(Fact) = .empty,
subst_memo: std.HashMapUnmanaged(SubstKey, u32, std.hash_map.AutoContext(SubstKey), std.hash_map.default_max_load_percentage) = .empty,
cut_memo: std.HashMapUnmanaged(SubstKey, u32, std.hash_map.AutoContext(SubstKey), std.hash_map.default_max_load_percentage) = .empty,
next_inst_id: u32 = 0,
holes: std.ArrayList(HoleAcc) = .empty,
hole_index: std.HashMapUnmanaged(HoleKey, u32, std.hash_map.AutoContext(HoleKey), std.hash_map.default_max_load_percentage) = .empty,
/// The holes per call path (write-sets.md, *a hole's facts per call*),
/// and the call paths: each one's entries, and its extensions by one entry.
vedges: std.ArrayList(HoleAcc) = .empty,
vedge_index: std.HashMapUnmanaged(VHoleKey, u32, std.hash_map.AutoContext(VHoleKey), std.hash_map.default_max_load_percentage) = .empty,
vargs: std.ArrayList(HoleAcc) = .empty,
/// `Program.hole_calls`: by `module << 32 | token`, the call's instruction.
hole_calls: std.AutoArrayHashMapUnmanaged(u64, u32) = .empty,
varg_index: std.HashMapUnmanaged(VHoleKey, u32, std.hash_map.AutoContext(VHoleKey), std.hash_map.default_max_load_percentage) = .empty,
vholes: std.ArrayList(HoleAcc) = .empty,
vhole_index: std.HashMapUnmanaged(VHoleKey, u32, std.hash_map.AutoContext(VHoleKey), std.hash_map.default_max_load_percentage) = .empty,
/// Each constant `let` the view walk evaluated, per call path, as a hole
/// whose token is its value's instruction (`Program.vlets`).
vlets: std.ArrayList(HoleAcc) = .empty,
vlet_index: std.HashMapUnmanaged(VHoleKey, u32, std.hash_map.AutoContext(VHoleKey), std.hash_map.default_max_load_percentage) = .empty,
/// The reads of every effect the view walk has run since the innermost
/// `evalCounted` began (`countCall`, `countChoice`): what a value's
/// evaluation reads that its term may drop — an unread binding, a field
/// projected away, `Debug.log`'s message, in the value or in a function it
/// calls — and that the lowering runs all the same (`browser-inline.md`
/// §8.2, amended 2026-12-26).
let_reads: u32 = 0,
/// How many `evalCounted`s are open: outside every one, no site reads
/// `let_reads`, and nothing is counted.
let_depth: u32 = 0,
/// `mayHaveEffect` per instruction, by `(module << 32) | inst`.
effect_memo: std.AutoHashMapUnmanaged(u64, bool) = .empty,
call_paths: std.ArrayList([]const u64) = .empty,
call_path_next: std.HashMapUnmanaged(PathStep, u32, std.hash_map.AutoContext(PathStep), std.hash_map.default_max_load_percentage) = .empty,
/// Per call path: the one it extends (`none` for the empty path).
call_path_parent: std.ArrayList(u32) = .empty,
/// The view walk's shared calls (write-sets.md, amended 2026-12-27, *two
/// calls that give the same facts*). Per call path: a fact is recorded on
/// it; the entry whose facts it holds; the path whose facts it shares; how
/// many paths share its facts.
node_used: std.ArrayList(bool) = .empty,
node_memo: std.ArrayList(u32) = .empty,
node_alias: std.ArrayList(u32) = .empty,
node_shared: std.ArrayList(u32) = .empty,
/// Per call path: how many calls the walk made on it (a `case` on an
/// `Alt` walks its arms once per alternative), and how many of them are
/// being walked in a frame now.
node_visits: std.ArrayList(u32) = .empty,
node_open: std.ArrayList(u32) = .empty,
/// By `path << 32 | k`: the entry of the k-th call (from 0) on a path
/// another path may share, for k > 0.
visit_entries: std.AutoHashMapUnmanaged(u64, u32) = .empty,
memo: std.ArrayList(MemoEntry) = .empty,
/// Entries by `memoHash`.
memo_index: std.AutoHashMapUnmanaged(u64, std.ArrayList(u32)) = .empty,
memo_frames: std.ArrayList(MemoFrame) = .empty,
alias_recs: std.ArrayList(AliasRec) = .empty,
alias_pairs: std.ArrayList([2]u32) = .empty,
/// Call paths no call may share: one whose facts changed after another
/// shared them, or whose sharers' roots turned out to mean otherwise. The
/// walk is made again without them (`viewWalk`).
memo_poison: std.ArrayList(bool) = .empty,
/// The calls (`MemoKey.hash`) of the paths in `memo_poison`: no call
/// like them is shared either, since its walk may well fail the same way.
memo_poison_keys: std.AutoHashMapUnmanaged(u64, void) = .empty,
/// Per call path a hole's call was made on: the call's `MemoKey.hash`.
node_key: std.ArrayList(?u64) = .empty,
memo_bad: bool = false,
/// The arms of `case`s on an `Alt` the walk is in, each walked once per
/// alternative: a hash of each such `case` and arm, outermost first. Two
/// calls share facts only under the same arms, so a path's calls and the
/// calls of the path that shares its facts are made again together.
loop_sig: u64 = 0,
/// The `case` on an `Alt` whose alternative `caseOn` is about to match.
alt_loop: u32 = none,
alt_loops: u32 = 0,
memo_off: bool = false,
/// The calls of this round's walk `memoCall` shared, and the walks it
/// framed to share.
memo_hits: u32 = 0,
memo_misses: u32 = 0,
/// `memoHash`'s per-id caches: a term's, a path's, a deps set's and a
/// gamma's shape.
shape_terms: std.ArrayList(?u64) = .empty,
shape_paths: std.ArrayList(?u64) = .empty,
shape_deps: std.ArrayList(?u64) = .empty,
shape_gammas: std.ArrayList(?u64) = .empty,
/// The S0 stats (browser-direct.md §11): the markup roots the view walk
/// visits and the one it is in, the functions it is in (`active` keys) and
/// those that re-entered themselves.
sites: std.ArrayList(SiteAcc) = .empty,
site_index: std.HashMapUnmanaged(HoleKey, u32, std.hash_map.AutoContext(HoleKey), std.hash_map.default_max_load_percentage) = .empty,
cur_site: u32 = none,
holders: std.ArrayList(u64) = .empty,
recursive: std.ArrayList(u64) = .empty,
/// Message paths a key's walk let out whole (§11's `msg whole`), and the
/// `Html.map`s whose function is not a constructor's shape.
mu_escapes: std.ArrayList(u32) = .empty,
map_sites: std.ArrayList(MapSite) = .empty,
/// Per term id: the number of the last `noteMu` walk that visited it.
mu_seen: std.ArrayList(u32) = .empty,
mu_walk: u32 = 0,
/// `Input.effects`: the marker terms a subscription set, a declaration
/// and a command are tuples headed by (`effectTerm`), made on first use.
markers: [5]u32 = .{ none, none, none, none, none },
/// `Input.effects`: the last value `direct` walked in a key, before the
/// k-limit cut it (`evalKey`).
uncut: u32 = none,
/// `Input.effects`: while the subscription set is read, platform functions
/// are walked as the program's own are (`browser-inline.md` §3).
walk_platform: bool = false,
/// `Input.in_place`: a record update of a module whose updates are not
/// written in place was walked, so no update is trusted to keep its
/// object (`Key.replaced_strict`).
spread_seen: bool = false,
/// The current program's route sites (`findRoutes`), by `module << 32 |
/// instruction`: what `eval` writes as a copy into the old object.
route_sites: std.AutoHashMapUnmanaged(u64, RouteSite) = .empty,
route_rows: []const RouteRow = &.{},
/// `carriedFunctions`: per constructor and field, the functions the program
/// puts there, or null (write-sets.md §4.2, amended 2026-12-11).
carried: std.AutoHashMapUnmanaged(u64, ?[]const u32) = .empty,

/// `Maybe` and `Basics` constructors the rows build.
ctor_just: u32 = none,
ctor_nothing: u32 = none,
ctor_true: u32 = none,
ctor_false: u32 = none,
/// `core/Set`'s one constructor, `Set (Dict t ⊤)`, which the `Set` rows see
/// through.
ctor_set: u32 = none,

/// The program being analysed: its model type, for §3.4's full-record row.
model_type: ?TyRef = null,

const DiffKey = struct { term: u32, path: u32, gamma: u32 };
const SubstKey = struct { inst: u32, term: u32 };
const HoleKey = struct { module: u32, token: u32 };
const ViewArg = struct {
    root: u32 = none,
    controls: u32 = 0,
    paths: ?[]const u32 = null,
    closed: u32 = none,
    varied: bool = false,
    /// A `Same` argument some choice controls (`ViewParam.exact`).
    controlled: bool = false,
};

const VHoleKey = struct { module: u32, token: u32, path: u32 };
const PathStep = struct { from: u32, entry: u64 };

fn arena(a: *Writes) Allocator {
    return a.arena_state.allocator();
}

pub fn init(in: Input) Allocator.Error!*Writes {
    const a = try in.gpa.create(Writes);
    a.* = .{ .gpa = in.gpa, .arena_state = .init(in.gpa), .in = in };
    const n = in.graph.count();
    a.fn_base = try a.arena().alloc(u32, n + 1);
    a.ctor_base = try a.arena().alloc(u32, n + 1);
    var fns: u32 = 0;
    var ctors: u32 = 0;
    for (0..n) |m| {
        a.fn_base[m] = fns;
        a.ctor_base[m] = ctors;
        fns += @intCast(in.birs[m].decls.len);
        ctors += @intCast(in.birs[m].ctors.len);
    }
    a.fn_base[n] = fns;
    a.ctor_base[n] = ctors;
    a.ctor_module = try a.arena().alloc(u32, ctors);
    for (0..n) |m| {
        for (a.ctor_base[m]..a.ctor_base[m + 1]) |c| a.ctor_module[c] = @intCast(m);
    }
    a.summaries = try a.arena().alloc(SummaryState, fns);
    @memset(a.summaries, .absent);
    a.summary_caps = try a.arena().alloc(Caps, fns);
    @memset(a.summary_caps, .{});
    a.top_values = try a.arena().alloc(u32, fns);
    @memset(a.top_values, none);
    // The fixed ids: ρ and μ, `[*]` and `[?]`, the empty set and Γ.
    _ = try a.mkPath(none, .rho, 0, 0);
    _ = try a.mkPath(none, .mu, 0, 0);
    _ = try a.syms.intern(a.gpa, &.{ @backingInt(SymKind.star), 0, 0, 0 });
    _ = try a.syms.intern(a.gpa, &.{ @backingInt(SymKind.unknown), 0, 0, 0 });
    _ = try a.gammas.intern(a.gpa, &.{});
    _ = try a.deps_t.intern(a.gpa, &.{});
    _ = try a.wsets.intern(a.gpa, &.{});
    a.ctor_just = a.findCtor("Maybe", "Just");
    a.ctor_nothing = a.findCtor("Maybe", "Nothing");
    a.ctor_true = a.findCtor("Basics", "True");
    a.ctor_false = a.findCtor("Basics", "False");
    a.ctor_set = a.findCtor("Set", "Set");
    return a;
}

pub fn deinit(a: *Writes) void {
    const gpa = a.gpa;
    a.paths.deinit(gpa);
    a.path_len.deinit(gpa);
    a.syms.deinit(gpa);
    a.gammas.deinit(gpa);
    a.deps_t.deinit(gpa);
    a.terms.deinit(gpa);
    a.term_depth.deinit(gpa);
    a.term_deps.deinit(gpa);
    a.term_origin.deinit(gpa);
    a.wsets.deinit(gpa);
    a.lost_sets.deinit(gpa);
    a.bytes.deinit(gpa);
    a.bytes_t.deinit(gpa);
    a.scratch.deinit(gpa);
    for (a.summary_stack.items) |*f| f.members.deinit(gpa);
    a.summary_stack.deinit(gpa);
    a.root_base.deinit(gpa);
    a.root_base_is_deps.deinit(gpa);
    a.root_row.deinit(gpa);
    a.root_control.deinit(gpa);
    a.view_args.deinit(gpa);
    a.map_ctor_acc.deinit(gpa);
    a.route_sites.deinit(gpa);
    a.carried.deinit(gpa);
    a.view_arms.deinit(gpa);
    a.active.deinit(gpa);
    a.split_ctors.deinit(gpa);
    a.diff_memo.deinit(gpa);
    a.effect_memo.deinit(gpa);
    a.subst_memo.deinit(gpa);
    a.gamma_list.deinit(gpa);
    a.gamma_join_list.deinit(gpa);
    a.cut_memo.deinit(gpa);
    for (a.holes.items) |*h| {
        h.reads.deinit(gpa);
        h.key_paths.deinit(gpa);
        h.bound.deinit(gpa);
        h.sel_reads.deinit(gpa);
        h.sel_bound.deinit(gpa);
    }
    a.holes.deinit(gpa);
    a.hole_index.deinit(gpa);
    for (a.vholes.items) |*h| {
        h.reads.deinit(gpa);
        h.key_paths.deinit(gpa);
        h.bound.deinit(gpa);
        h.sel_reads.deinit(gpa);
        h.sel_bound.deinit(gpa);
    }
    a.vholes.deinit(gpa);
    a.vhole_index.deinit(gpa);
    for (a.vedges.items) |*h| {
        h.reads.deinit(gpa);
        h.key_paths.deinit(gpa);
        h.bound.deinit(gpa);
        h.sel_reads.deinit(gpa);
        h.sel_bound.deinit(gpa);
    }
    a.vedges.deinit(gpa);
    a.vedge_index.deinit(gpa);
    for (a.vargs.items) |*h| {
        h.reads.deinit(gpa);
        h.key_paths.deinit(gpa);
        h.bound.deinit(gpa);
        h.sel_reads.deinit(gpa);
        h.sel_bound.deinit(gpa);
    }
    a.vargs.deinit(gpa);
    a.varg_index.deinit(gpa);
    a.hole_calls.deinit(gpa);
    for (a.vlets.items) |*h| {
        h.reads.deinit(gpa);
        h.key_paths.deinit(gpa);
        h.bound.deinit(gpa);
        h.sel_reads.deinit(gpa);
        h.sel_bound.deinit(gpa);
    }
    a.vlets.deinit(gpa);
    a.vlet_index.deinit(gpa);
    for (a.call_paths.items) |p| gpa.free(p);
    a.call_paths.deinit(gpa);
    a.call_path_next.deinit(gpa);
    a.call_path_parent.deinit(gpa);
    a.node_used.deinit(gpa);
    a.node_memo.deinit(gpa);
    a.node_alias.deinit(gpa);
    a.node_shared.deinit(gpa);
    a.node_visits.deinit(gpa);
    a.node_open.deinit(gpa);
    a.memoClear();
    a.visit_entries.deinit(gpa);
    a.memo.deinit(gpa);
    a.memo_index.deinit(gpa);
    a.memo_frames.deinit(gpa);
    a.alias_recs.deinit(gpa);
    a.alias_pairs.deinit(gpa);
    a.memo_poison.deinit(gpa);
    a.memo_poison_keys.deinit(gpa);
    a.node_key.deinit(gpa);
    a.shape_terms.deinit(gpa);
    a.shape_paths.deinit(gpa);
    a.shape_deps.deinit(gpa);
    a.shape_gammas.deinit(gpa);
    for (a.sites.items) |*st| st.holders.deinit(gpa);
    a.sites.deinit(gpa);
    a.site_index.deinit(gpa);
    a.holders.deinit(gpa);
    a.recursive.deinit(gpa);
    a.mu_escapes.deinit(gpa);
    a.map_sites.deinit(gpa);
    a.mu_seen.deinit(gpa);
    a.arena_state.deinit();
    gpa.destroy(a);
}

// ---------------------------------------------------------------------------
// Modules, declarations, constructors
// ---------------------------------------------------------------------------

fn bir(a: *const Writes, m: u32) *const Bir {
    return a.in.birs[m];
}

fn moduleNamed(a: *const Writes, package: SourceStore.Package, name: []const u8) ?u32 {
    for (a.in.module_names, 0..) |n, m| {
        if (a.in.packages[m] == package and std.mem.eql(u8, n, name)) return @intCast(m);
    }
    return null;
}

fn findCtor(a: *const Writes, module: []const u8, name: []const u8) u32 {
    const m = a.moduleNamed(.core, module) orelse return none;
    const b = a.bir(m);
    for (b.ctors, 0..) |c, i| {
        if (std.mem.eql(u8, a.in.interner.slice(b.symbol(c.name)), name)) return a.ctor_base[m] + @as(u32, @intCast(i));
    }
    return none;
}

fn ctorId(a: *const Writes, m: u32, index: u32) u32 {
    return a.ctor_base[m] + index;
}

fn ctorOf(a: *const Writes, c: u32) Bir.Ctor {
    const m = a.ctor_module[c];
    return a.bir(m).ctors[c - a.ctor_base[m]];
}

pub fn ctorName(a: *const Writes, c: u32) []const u8 {
    const m = a.ctor_module[c];
    return a.in.interner.slice(a.bir(m).symbol(a.ctorOf(c).name));
}

pub fn ctorArity(a: *const Writes, c: u32) u32 {
    const ct = a.ctorOf(c);
    return @backingInt(ct.args_end) - @backingInt(ct.args_start);
}

/// The constructors of `c`'s type, as ids, in declaration order.
fn siblings(a: *const Writes, c: u32) struct { first: u32, count: u32 } {
    const m = a.ctor_module[c];
    const b = a.bir(m);
    const d = b.decls[a.ctorOf(c).decl.int()];
    return .{ .first = a.ctor_base[m] + d.ctors_start, .count = d.ctors_end - d.ctors_start };
}

fn isRecordAliasCtor(a: *const Writes, c: u32) bool {
    const m = a.ctor_module[c];
    return a.bir(m).decls[a.ctorOf(c).decl.int()].kind == .type_alias;
}

fn fnId(a: *const Writes, m: u32, d: u32) u32 {
    return a.fn_base[m] + d;
}

fn fnModule(a: *const Writes, id: u32) u32 {
    var lo: usize = 0;
    var hi: usize = a.in.graph.count();
    while (hi - lo > 1) {
        const mid = (lo + hi) / 2;
        if (a.fn_base[mid] <= id) lo = mid else hi = mid;
    }
    return @intCast(lo);
}

fn declName(a: *const Writes, m: u32, d: u32) []const u8 {
    const b = a.bir(m);
    return a.in.interner.slice(b.symbol(b.decls[d].name));
}

fn dispatchOf(a: *const Writes, m: u32) ?*const Dispatch {
    return if (m < a.in.dispatch.len) &a.in.dispatch[m] else null;
}

/// The declaration a resolved value reference names: `(module, decl)`.
fn valueTarget(a: *const Writes, m: u32, inst: Inst.Index) ?struct { m: u32, d: u32 } {
    const b = a.bir(m);
    const data = b.instData(inst);
    switch (b.instTag(inst)) {
        .top => return .{ .m = m, .d = data.lhs },
        .ext_value => {
            const m2 = data.lhs;
            if (m2 >= a.in.provenance.len) return null;
            const d = a.in.provenance[m2].valueDecl(data.rhs) orelse return null;
            return .{ .m = m2, .d = d.int() };
        },
        else => return null,
    }
}

/// The constructor a `ctor` or `ext_ctor` instruction of module `m` names.
pub fn ctorOfInst(a: *const Writes, m: u32, inst: Inst.Index) ?u32 {
    return a.ctorTarget(m, inst);
}

fn ctorTarget(a: *const Writes, m: u32, inst: Inst.Index) ?u32 {
    const b = a.bir(m);
    const data = b.instData(inst);
    switch (b.instTag(inst)) {
        .ctor => return a.ctorId(m, data.lhs),
        .ext_ctor => {
            const m2 = data.lhs;
            if (m2 >= a.in.provenance.len) return null;
            const i = a.in.provenance[m2].ctorIndex(data.rhs) orelse return null;
            return a.ctorId(m2, i);
        },
        else => return null,
    }
}

// ---------------------------------------------------------------------------
// Paths
// ---------------------------------------------------------------------------

fn mkPath(a: *Writes, parent: u32, kind: PathKind, x: u32, y: u32) Allocator.Error!u32 {
    const before = a.paths.count();
    const id = try a.paths.intern(a.gpa, &.{ parent, @backingInt(kind), x, y });
    if (id == before) {
        const l: u8 = if (parent == none) 0 else a.path_len.items[parent] + 1;
        try a.path_len.append(a.gpa, l);
    }
    return id;
}

pub fn pathParent(a: *const Writes, p: u32) u32 {
    return a.paths.word(p, 0);
}

pub fn pathKind(a: *const Writes, p: u32) PathKind {
    return @fromBackingInt(a.paths.word(p, 1));
}

pub fn pathA(a: *const Writes, p: u32) u32 {
    return a.paths.word(p, 2);
}

pub fn pathB(a: *const Writes, p: u32) u32 {
    return a.paths.word(p, 3);
}

pub fn pathLen(a: *const Writes, p: u32) u32 {
    return a.path_len.items[p];
}

/// How many paths the pass has made: every path id is below it.
pub fn pathCount(a: *const Writes) u32 {
    return @intCast(a.path_len.items.len);
}

pub fn rootOf(a: *const Writes, p: u32) u32 {
    var q = p;
    while (a.pathParent(q) != none) q = a.pathParent(q);
    return q;
}

/// `p` extended by one step, or null past k (§2.2).
fn extend(a: *Writes, p: u32, kind: PathKind, x: u32, y: u32) Allocator.Error!?u32 {
    if (kind != .tag and a.pathLen(p) >= k_limit) {
        if (a.ctx.mode == .key) a.ctx.caps.k = true;
        return null;
    }
    return try a.mkPath(p, kind, x, y);
}

/// The tag read at `p` (write-sets.md, amended 2026-10-09: tag reads).
fn tagRead(a: *Writes, p: u32) Allocator.Error!u32 {
    if (a.isTagRead(p)) return p;
    return a.mkPath(p, .tag, 0, 0);
}

/// Whether `p` is a tag read: the read of which constructor its parent holds.
pub fn isTagRead(a: *const Writes, p: u32) bool {
    return a.pathParent(p) != none and a.pathKind(p) == .tag;
}

fn hasStarOrUnknown(a: *const Writes, p: u32) bool {
    var q = p;
    while (a.pathParent(q) != none) : (q = a.pathParent(q)) {
        switch (a.pathKind(q)) {
            .star => return true,
            .index => if (a.pathA(q) == sym_unknown) return true,
            else => {},
        }
    }
    return false;
}

fn mintRoot(a: *Writes, kind: PathKind, base: u32, base_is_deps: bool) Allocator.Error!u32 {
    const id = a.next_root;
    a.next_root += 1;
    try a.root_base.append(a.gpa, base);
    try a.root_base_is_deps.append(a.gpa, base_is_deps);
    try a.root_row.append(a.gpa, 0);
    try a.root_control.append(a.gpa, false);
    return a.mkPath(none, kind, id, 0);
}

/// The steps of `p` from its root, outermost first, into `out`.
pub fn steps(a: *const Writes, p: u32, out: *[k_limit + 1]u32) []u32 {
    var n: usize = 0;
    var q = p;
    while (a.pathParent(q) != none) : (q = a.pathParent(q)) {
        out[n] = q;
        n += 1;
    }
    std.mem.reverse(u32, out[0..n]);
    return out[0..n];
}

/// `base` followed by the steps of `p` below its root, cut at k.
fn rebase(a: *Writes, p: u32, base: u32) Allocator.Error!u32 {
    var buf: [k_limit + 1]u32 = undefined;
    var q = base;
    for (a.steps(p, &buf)) |s| {
        q = (try a.extend(q, a.pathKind(s), a.pathA(s), a.pathB(s))) orelse return q;
    }
    return q;
}

// ---------------------------------------------------------------------------
// Index symbols
// ---------------------------------------------------------------------------

pub fn symKind(a: *const Writes, s: u32) SymKind {
    return @fromBackingInt(a.syms.word(s, 0));
}

pub fn symWord(a: *const Writes, s: u32, k: usize) u32 {
    return a.syms.word(s, k);
}

fn mkLitSym(a: *Writes, v: i64) Allocator.Error!u32 {
    const u: u64 = @bitCast(v);
    return a.syms.intern(a.gpa, &.{ @backingInt(SymKind.lit), @truncate(u), @truncate(u >> 32), 0 });
}

pub fn symLit(a: *const Writes, s: u32) i64 {
    const u: u64 = @as(u64, a.symWord(s, 1)) | (@as(u64, a.symWord(s, 2)) << 32);
    return @bitCast(u);
}

/// The index symbol of an argument (§2.3): an integer literal, or a read of
/// the message, the old model or a summary's parameter — a `Same` of a
/// path rooted at μ, ρ or π with no `[*]` or `[?]` in it, which an R4
/// handler can evaluate before it patches. Anything computed (`i + 1`, a
/// `foreign`'s result) is `?`: coarser than §2.3, never wider (research 63).
fn mkSym(a: *Writes, m: u32, inst: Inst.Index, t: u32) Error!u32 {
    if (a.termTag(t) == .lit and a.termWord(t, 1) == lit_int) {
        // The number the program indexes by: past 2^53 two integers can be
        // one double, and so one position or one key (#2763).
        const x = a.litNumber(t);
        if (x >= 0x1p63) return sym_unknown;
        return a.mkLitSym(@intFromFloat(x));
    }
    if (a.termTag(t) != .same) return sym_unknown;
    const p = a.termWord(t, 1);
    switch (a.pathKind(a.rootOf(p))) {
        .rho, .mu, .pi => {},
        else => return sym_unknown,
    }
    if (!a.factPath(p)) return sym_unknown;
    return a.syms.intern(a.gpa, &.{ @backingInt(SymKind.expr), m, inst.int(), t });
}

/// Whether two index symbols may stand for one position (§2.1's
/// may-coincide): unless both are literals and differ.
fn symMayCoincide(a: *const Writes, s1: u32, s2: u32) bool {
    if (s1 == s2) return true;
    if (a.symKind(s1) == .lit and a.symKind(s2) == .lit) return a.symLit(s1) == a.symLit(s2);
    return true;
}

// ---------------------------------------------------------------------------
// Dependency sets
// ---------------------------------------------------------------------------

fn mkDeps(a: *Writes, items: []u32) Allocator.Error!u32 {
    std.mem.sort(u32, items, {}, std.sort.asc(u32));
    var n: usize = 0;
    for (items) |p| {
        if (n == 0 or items[n - 1] != p) {
            items[n] = p;
            n += 1;
        }
    }
    return a.deps_t.intern(a.gpa, items[0..n]);
}

fn depsUnion(a: *Writes, x: u32, y: u32) Allocator.Error!u32 {
    if (x == y or a.deps_t.len(y) == 0) return x;
    if (a.deps_t.len(x) == 0) return y;
    const mark = a.scratch.items.len;
    defer a.scratch.shrinkRetainingCapacity(mark);
    try a.scratch.appendSlice(a.gpa, a.deps_t.get(x));
    try a.scratch.appendSlice(a.gpa, a.deps_t.get(y));
    return a.mkDeps(a.scratch.items[mark..]);
}

fn depsOfPath(a: *Writes, p: u32) Allocator.Error!u32 {
    var one = [_]u32{p};
    return a.mkDeps(&one);
}

// ---------------------------------------------------------------------------
// Γ: tag facts and index facts
// ---------------------------------------------------------------------------

const Fact = struct { kind: FactKind, key: u32, val: u32 };

fn factLess(_: void, x: Fact, y: Fact) bool {
    const gx: u32 = if (x.kind == .pos or x.kind == .neg) 0 else 1;
    const gy: u32 = if (y.kind == .pos or y.kind == .neg) 0 else 1;
    if (gx != gy) return gx < gy;
    if (x.key != y.key) return x.key < y.key;
    if (x.kind != y.kind) return @backingInt(x.kind) < @backingInt(y.kind);
    return x.val < y.val;
}

fn gammaFacts(a: *const Writes, g: u32) []const u32 {
    return a.gammas.get(g);
}

fn factAt(words: []const u32, i: usize) Fact {
    return .{ .kind = @fromBackingInt(words[3 * i]), .key = words[3 * i + 1], .val = words[3 * i + 2] };
}

fn gammaLen(a: *const Writes, g: u32) usize {
    return a.gammas.len(g) / 3;
}

fn gammaFact(a: *const Writes, g: u32, i: usize) Fact {
    const s = a.gammas.starts.items[g] + 3 * i;
    const w = a.gammas.words.items;
    return .{ .kind = @fromBackingInt(w[s]), .key = w[s + 1], .val = w[s + 2] };
}

/// `g ∪ facts`, or null on a contradiction.
fn gammaAdd(a: *Writes, g: u32, facts: []const Fact) Allocator.Error!?u32 {
    if (facts.len == 0) return g;
    // The pass's own buffer, kept across calls: a gamma is rebuilt here
    // tens of thousands of times a build, each list a few facts long.
    var list = a.gamma_list;
    list.clearRetainingCapacity();
    defer a.gamma_list = list;
    for (0..a.gammaLen(g)) |i| try list.append(a.gpa, a.gammaFact(g, i));
    for (facts) |f| {
        if (!try a.addFact(&list, f)) return null;
    }
    std.mem.sort(Fact, list.items, {}, factLess);
    const mark = a.scratch.items.len;
    defer a.scratch.shrinkRetainingCapacity(mark);
    for (list.items) |f| try a.scratch.appendSlice(a.gpa, &.{ @backingInt(f.kind), f.key, f.val });
    return try a.gammas.intern(a.gpa, a.scratch.items[mark..]);
}

fn gammaJoin(a: *Writes, g: u32, h: u32) Allocator.Error!?u32 {
    if (h == 0) return g;
    if (g == 0) return h;
    var facts = a.gamma_join_list;
    facts.clearRetainingCapacity();
    defer a.gamma_join_list = facts;
    for (0..a.gammaLen(h)) |i| try facts.append(a.gpa, a.gammaFact(h, i));
    return a.gammaAdd(g, facts.items);
}

/// Add `f` to `list`; false on a contradiction.
fn addFact(a: *Writes, list: *std.ArrayList(Fact), f: Fact) Allocator.Error!bool {
    switch (f.kind) {
        .pos => {
            var i: usize = 0;
            while (i < list.items.len) {
                const e = list.items[i];
                if (e.key == f.key and (e.kind == .pos or e.kind == .neg)) {
                    if (e.kind == .pos) {
                        if (e.val != f.val) return false;
                        return true;
                    }
                    if (e.val == f.val) return false;
                    _ = list.swapRemove(i);
                    continue;
                }
                i += 1;
            }
            try list.append(a.gpa, f);
        },
        .neg => {
            var negs: u32 = 0;
            for (list.items) |e| {
                if (e.key != f.key) continue;
                if (e.kind == .pos) return e.val != f.val;
                if (e.kind == .neg) {
                    if (e.val == f.val) return true;
                    negs += 1;
                }
            }
            try list.append(a.gpa, f);
            if (negs + 1 >= a.siblings(f.val).count) return false;
        },
        .ieq => {
            for (list.items) |e| {
                if (e.key != f.key) continue;
                if (e.kind == .ineq and e.val == f.val) return false;
                if (e.kind == .ieq) {
                    if (e.val == f.val) return true;
                    if (a.symKind(e.val) == .lit and a.symKind(f.val) == .lit) return false;
                }
            }
            try list.append(a.gpa, f);
        },
        .ineq => {
            for (list.items) |e| {
                if (e.key != f.key) continue;
                if (e.kind == .ieq and e.val == f.val) return false;
                if (e.kind == .ineq and e.val == f.val) return true;
            }
            try list.append(a.gpa, f);
        },
    }
    return true;
}

/// What Γ says of the tag at `p`: the constructor it must be, if decided
/// (a positive fact, or negation leaving one, §3.2), and whether `c` is
/// excluded.
fn tagKnown(a: *const Writes, g: u32, p: u32) ?u32 {
    var neg_any: u32 = none;
    var negs: u32 = 0;
    for (0..a.gammaLen(g)) |i| {
        const f = a.gammaFact(g, i);
        if (f.key != p) continue;
        if (f.kind == .pos) return f.val;
        if (f.kind == .neg) {
            neg_any = f.val;
            negs += 1;
        }
    }
    if (neg_any == none) return null;
    const sib = a.siblings(neg_any);
    if (negs + 1 != sib.count) return null;
    var c = sib.first;
    while (c < sib.first + sib.count) : (c += 1) {
        if (!a.gammaExcludes(g, p, c)) return c;
    }
    return null;
}

fn gammaExcludes(a: *const Writes, g: u32, p: u32, c: u32) bool {
    for (0..a.gammaLen(g)) |i| {
        const f = a.gammaFact(g, i);
        if (f.key != p) continue;
        if (f.kind == .neg and f.val == c) return true;
        if (f.kind == .pos and f.val != c) return true;
    }
    return false;
}

/// `Γ ⊢ tag(p) = c` (§3.4): a fact, the single-constructor rule, or
/// negation leaving `c`.
fn knowsTag(a: *const Writes, g: u32, p: u32, c: u32) bool {
    if (a.siblings(c).count == 1) return true;
    if (!a.factPath(p)) return false;
    if (a.tagKnown(g, p)) |k| return k == c;
    return false;
}

/// Whether a tag fact may be kept at `p`: not when `p` holds a `[*]` or
/// `[?]` step, which stands for SOME element and is equal to nothing,
/// itself included (§2.3) — a fact about one such element is no fact about
/// another that interns to the same path.
fn factPath(a: *const Writes, p: u32) bool {
    return !a.hasStarOrUnknown(p);
}

fn contradicts(a: *const Writes, g: u32, p: u32, c: u32) bool {
    if (!a.factPath(p)) return false;
    if (a.gammaExcludes(g, p, c)) return true;
    if (a.tagKnown(g, p)) |k| return k != c;
    return false;
}

// ---------------------------------------------------------------------------
// Terms
// ---------------------------------------------------------------------------

pub fn termTag(a: *const Writes, t: u32) Tag {
    return @fromBackingInt(a.terms.word(t, 0));
}

pub fn termWord(a: *const Writes, t: u32, k: usize) u32 {
    return a.terms.word(t, k);
}

pub fn termLen(a: *const Writes, t: u32) u32 {
    return a.terms.len(t);
}

fn termDepth(a: *const Writes, t: u32) u8 {
    return a.term_depth.items[t];
}

/// Intern a term built in `scratch[mark..]`, with its height. Nothing is cut
/// here: `capSize` cuts a finished term top-down below level k (§3.1, *Depth*,
/// as amended), and the height only tells it whether to look.
fn finish(a: *Writes, mark: usize, depth: u32) Error!u32 {
    defer a.scratch.shrinkRetainingCapacity(mark);
    const before = a.terms.count();
    const id = try a.terms.intern(a.gpa, a.scratch.items[mark..]);
    if (id == before) {
        try a.term_depth.append(a.gpa, @intCast(@min(depth, 255)));
        try a.term_deps.append(a.gpa, none);
        try a.term_origin.append(a.gpa, a.cur_origin);
    }
    return id;
}

fn mkSame(a: *Writes, p: u32) Error!u32 {
    return a.mkSameControlled(p, 0);
}

fn mkSameControlled(a: *Writes, p: u32, control: u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.same), p, control });
    return a.finish(mark, 0);
}

// Function terms are interned with their module, declaration/body and
// captures: equal captures alone never identify different function bodies.
fn closedIdentity(a: *Writes, term_: u32) u32 {
    var at_ = term_;
    while (a.termTag(at_) == .alt and a.termWord(at_, 1) == none and a.termWord(at_, 2) == 0 and a.altLen(at_) == 1) {
        const item = a.altItem(at_, 0);
        if (item.gamma != 0) break;
        at_ = item.term;
    }
    return at_;
}

fn closedArgument(a: *Writes, term_: u32) bool {
    const constant = a.closedIdentity(term_);
    if (a.termTag(constant) != .fun) return a.isLiteral(constant);
    var i: u32 = 5;
    while (i < a.termLen(constant)) : (i += 1) {
        const captured = a.termWord(constant, i);
        if (captured != none and !a.closedArgument(captured)) return false;
    }
    return true;
}

/// Resolve whether a formal's path substitution varies across choices.
/// Deferred roots survive through computed expressions until the view walk ends.
fn viewArgument(a: *Writes, frame: *Frame, param: Inst.Index, arg: u32, g: u32) Error!u32 {
    if (a.ctx.mode != .view) return arg;
    const same = a.termTag(arg) == .same;
    const closed = !same and a.closedArgument(arg);
    const known = same or closed;
    var paths: std.ArrayList(u32) = .empty;
    defer paths.deinit(a.gpa);
    if (same) try a.anchorPath(a.termWord(arg, 1), &paths, 0);
    try a.touch();
    const entry = try a.view_args.getOrPut(a.gpa, .{ .module = frame.m, .token = param.int(), .path = a.ctx.call_path });
    if (!entry.found_existing) entry.value_ptr.* = .{
        .paths = if (same) try a.arena().dupe(u32, paths.items) else null,
        .closed = if (closed) a.closedIdentity(arg) else none,
        .varied = !known,
    };
    const witness = entry.value_ptr;
    if (same and a.termWord(arg, 2) != 0) witness.controlled = true;
    if (same) {
        if (witness.paths == null or !std.mem.eql(u32, witness.paths.?, paths.items)) witness.varied = true;
    } else if (!closed or witness.closed != a.closedIdentity(arg)) witness.varied = true;
    witness.controls = try a.depsUnion(witness.controls, try a.gammaDeps(g));
    if (known and witness.controls != 0 and witness.root == none) {
        witness.root = try a.mintRoot(.eps, 0, true);
        a.root_control.items[a.pathA(witness.root)] = true;
    }
    if (witness.root != none) a.root_base.items[a.pathA(witness.root)] = if (witness.varied) witness.controls else 0;
    if (!known) return if (g == 0) arg else a.mkAlt(none, false, none, &.{.{ .gamma = g, .term = arg }});
    return if (witness.root == none) arg else a.withReadControl(arg, try a.depsOfPath(witness.root));
}

fn withReadControl(a: *Writes, term_: u32, control: u32) Error!u32 {
    if (control == 0) return term_;
    if (a.termTag(term_) == .same) return a.mkSameControlled(a.termWord(term_, 1), try a.depsUnion(a.termWord(term_, 2), control));
    return a.mkAlt(none, false, control, &.{.{ .gamma = 0, .term = term_ }});
}

/// `Same(p.step)`, or `Fresh({p})` past k (B4).
fn mkSameStep(a: *Writes, p: u32, kind: PathKind, x: u32, y: u32) Error!u32 {
    if (try a.extend(p, kind, x, y)) |q| return a.mkSame(q);
    return a.mkFresh(try a.depsOfPath(p));
}

fn mkFresh(a: *Writes, d: u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.fresh), d });
    return a.finish(mark, 0);
}

fn freshEmpty(a: *Writes) Error!u32 {
    return a.mkFresh(0);
}

fn mkLit(a: *Writes, kind: u32, x: u32, y: u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.lit), kind, x, y });
    return a.finish(mark, 0);
}

fn internBytes(a: *Writes, s: []const u8) Allocator.Error!u32 {
    // Bytes as words: length, then the bytes four to a word.
    const mark = a.scratch.items.len;
    defer a.scratch.shrinkRetainingCapacity(mark);
    try a.scratch.append(a.gpa, @intCast(s.len));
    var i: usize = 0;
    while (i < s.len) : (i += 4) {
        var w: u32 = 0;
        for (0..4) |j| {
            if (i + j < s.len) w |= @as(u32, s[i + j]) << @intCast(8 * j);
        }
        try a.scratch.append(a.gpa, w);
    }
    return a.bytes_t.intern(a.gpa, a.scratch.items[mark..]);
}

pub fn bytesOf(a: *const Writes, id: u32, buf: []u8) []const u8 {
    const words = a.bytes_t.get(id);
    const n = @min(words[0], buf.len);
    for (0..n) |i| buf[i] = @truncate(words[1 + i / 4] >> @intCast(8 * (i % 4)));
    return buf[0..n];
}

fn mkCon(a: *Writes, c: u32, parts: []const u32) Error!u32 {
    if (a.isRecordAliasCtor(c)) return a.recordAliasValue(c, parts);
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.con), c });
    var depth: u32 = 0;
    for (parts) |p| depth = @max(depth, a.termDepth(p));
    try a.scratch.appendSlice(a.gpa, parts);
    return a.finish(mark, if (parts.len == 0) 0 else depth + 1);
}

/// A record alias's constructor applied: the record, its fields in
/// declaration order.
fn recordAliasValue(a: *Writes, c: u32, parts: []const u32) Error!u32 {
    const m = a.ctor_module[c];
    const b = a.bir(m);
    const d = b.decls[a.ctorOf(c).decl.int()];
    const body = d.annotation.unwrap() orelse return a.freshOfAll(parts);
    if (b.instTag(body) != .type_record) return a.freshOfAll(parts);
    const fields = b.extraSlice(Bir.inlineRange(b.instData(body)), Bir.Field);
    if (fields.len != parts.len) return a.freshOfAll(parts);
    var pairs: std.ArrayList([2]u32) = .empty;
    defer pairs.deinit(a.gpa);
    for (fields, parts) |f, p| try pairs.append(a.gpa, .{ @backingInt(b.symbol(f.name)), p });
    return a.mkRec(none, 0, pairs.items);
}

fn freshOfAll(a: *Writes, parts: []const u32) Error!u32 {
    var d: u32 = 0;
    for (parts) |p| d = try a.depsUnion(d, try a.deps(p));
    return a.mkFresh(d);
}

fn mkTup(a: *Writes, parts: []const u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.append(a.gpa, @backingInt(Tag.tup));
    var depth: u32 = 0;
    for (parts) |p| depth = @max(depth, a.termDepth(p));
    try a.scratch.appendSlice(a.gpa, parts);
    return a.finish(mark, depth + 1);
}

/// `Rec(base, fields)` with `rest` as `Tag.rec` documents; `pairs` are
/// `(symbol, term)` and are sorted here.
fn mkRec(a: *Writes, base: u32, rest: u32, pairs: [][2]u32) Error!u32 {
    std.mem.sort([2]u32, pairs, {}, struct {
        fn less(_: void, x: [2]u32, y: [2]u32) bool {
            return x[0] < y[0];
        }
    }.less);
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.rec), base, rest });
    var depth: u32 = 0;
    for (pairs) |p| {
        try a.scratch.appendSlice(a.gpa, &p);
        depth = @max(depth, a.termDepth(p[1]));
    }
    return a.finish(mark, depth + 1);
}

const Elem = struct { index: u32, eps: u32, term: u32 };

fn mkLst(a: *Writes, base: u32, edit: Edit, s1: u32, s2: u32, elems: []const Elem) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.lst), base, @backingInt(edit), s1, s2 });
    var depth: u32 = 0;
    for (elems) |e| {
        try a.scratch.appendSlice(a.gpa, &.{ e.index, e.eps, e.term });
        depth = @max(depth, a.termDepth(e.term));
    }
    return a.finish(mark, depth + 1);
}

fn lstElems(a: *const Writes, t: u32) u32 {
    return (a.termLen(t) - 5) / 3;
}

fn lstElem(a: *const Writes, t: u32, i: u32) Elem {
    return .{ .index = a.termWord(t, 5 + 3 * i), .eps = a.termWord(t, 6 + 3 * i), .term = a.termWord(t, 7 + 3 * i) };
}

fn mkLstLit(a: *Writes, elems: []const u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.append(a.gpa, @backingInt(Tag.lst_lit));
    var depth: u32 = 0;
    for (elems) |p| depth = @max(depth, a.termDepth(p));
    try a.scratch.appendSlice(a.gpa, elems);
    return a.finish(mark, depth + 1);
}

fn mkFun(a: *Writes, kind: FunKind, m: u32, x: u32, inst: u32, env: []const u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.fun), @backingInt(kind), m, x, inst });
    try a.scratch.appendSlice(a.gpa, env);
    return a.finish(mark, 0);
}

fn mkApp(a: *Writes, f: u32, args: []const u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.app), f });
    try a.scratch.appendSlice(a.gpa, args);
    return a.finish(mark, 0);
}

fn mkIxeq(a: *Writes, iota: u32, sym: u32, d: u32) Error!u32 {
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.ixeq), iota, sym, d });
    return a.finish(mark, 0);
}

const AltItem = struct { gamma: u32, term: u32 };

/// An `Alt`. A plain one wider than A is `Fresh` of everything it reads
/// (§3.1); a keyed one is bounded by its type. Keyed `Alt`s do not count
/// toward the depth (write-sets.md, amended 2026-10-08 by research 63).
fn mkAlt(a: *Writes, scrut: u32, keyed: bool, reads_in: u32, items_in: []const AltItem) Error!u32 {
    var reads = reads_in;
    // Normal form: a plain alternative that is itself a plain `Alt` on the
    // same choice (or on none) is its alternatives, under both sets of
    // facts; ⊥ (`Alt([])`) joins as nothing; equal alternatives are one.
    // This is the join a fixpoint's rounds climb (§4.3), so a recursion
    // that adds nothing new is seen to be stable.
    var flat: std.ArrayList(AltItem) = .empty;
    defer flat.deinit(a.gpa);
    for (items_in) |it| {
        const t = it.term;
        if (keyed) {
            try flat.append(a.gpa, it);
            continue;
        }
        if (a.termTag(t) == .alt and a.termWord(t, 2) == 0 and (a.termWord(t, 1) == none or a.termWord(t, 1) == scrut)) {
            const inner_reads = a.termWord(t, 3);
            if (inner_reads != reads) reads = try a.depsUnion(try a.altReadsOf(scrut, reads), try a.altReadsOf(a.termWord(t, 1), inner_reads));
            for (0..a.altLen(t)) |i| {
                const inner = a.altItem(t, @intCast(i));
                const g = (try a.gammaJoin(it.gamma, inner.gamma)) orelse continue;
                try appendAlt(a, &flat, .{ .gamma = g, .term = inner.term });
            }
            continue;
        }
        try appendAlt(a, &flat, it);
    }
    const items = flat.items;
    if (scrut == none and (reads == none or reads == 0) and items.len == 1 and items[0].gamma == 0) return items[0].term;
    if (!keyed and !a.in.lift_caps and items.len > cap_alt) {
        a.ctx.caps.a = true;
        var d: u32 = try a.altReadsOf(scrut, reads);
        for (items) |it| {
            d = try a.depsUnion(d, try a.deps(it.term));
            d = try a.depsUnion(d, try a.gammaDeps(it.gamma));
        }
        return a.mkFresh(d);
    }
    const mark = a.scratch.items.len;
    try a.scratch.appendSlice(a.gpa, &.{ @backingInt(Tag.alt), scrut, @intFromBool(keyed), reads });
    var depth: u32 = 0;
    for (items) |it| {
        try a.scratch.appendSlice(a.gpa, &.{ it.gamma, it.term });
        depth = @max(depth, a.termDepth(it.term));
    }
    return a.finish(mark, if (keyed) depth else depth + 1);
}

fn appendAlt(a: *Writes, list: *std.ArrayList(AltItem), it: AltItem) Allocator.Error!void {
    for (list.items) |e| if (e.gamma == it.gamma and e.term == it.term) return;
    try list.append(a.gpa, it);
}

fn altLen(a: *const Writes, t: u32) u32 {
    return (a.termLen(t) - 4) / 2;
}

fn altItem(a: *const Writes, t: u32, i: u32) AltItem {
    return .{ .gamma = a.termWord(t, 4 + 2 * i), .term = a.termWord(t, 5 + 2 * i) };
}

/// What deciding an `Alt`'s choice read: its own `reads`, or, when it has
/// none, its scrutinee's dependencies (§3.6, A6).
fn altReadsOf(a: *Writes, scrut: u32, reads: u32) Allocator.Error!u32 {
    if (reads != none) return reads;
    return if (scrut == none) 0 else a.deps(scrut);
}

fn bottom(a: *Writes) Error!u32 {
    return a.mkAlt(none, false, none, &.{});
}

// ---- deps (§3.6, *Dependencies*) -------------------------------------------

fn gammaDeps(a: *Writes, g: u32) Allocator.Error!u32 {
    const mark = a.scratch.items.len;
    defer a.scratch.shrinkRetainingCapacity(mark);
    for (0..a.gammaLen(g)) |i| {
        const f = a.gammaFact(g, i);
        // A tag fact's path is read for its tag only (amended 2026-10-09).
        if (f.kind == .pos or f.kind == .neg) try a.scratch.append(a.gpa, try a.tagRead(f.key));
    }
    return a.mkDeps(a.scratch.items[mark..]);
}

fn deps(a: *Writes, t: u32) Allocator.Error!u32 {
    if (a.term_deps.items[t] != none) return a.term_deps.items[t];
    var d: u32 = 0;
    switch (a.termTag(t)) {
        .same => d = try a.depsUnion(try a.depsOfPath(a.termWord(t, 1)), a.termWord(t, 2)),
        .lit => {},
        .fresh => d = a.termWord(t, 1),
        .ixeq => d = a.termWord(t, 3),
        .rec => {
            const base = a.termWord(t, 1);
            const rest = a.termWord(t, 2);
            if (base != none) d = try a.depsOfPath(base);
            if (rest >= 2) d = try a.depsUnion(d, rest - 2);
            var i: u32 = 3;
            while (i < a.termLen(t)) : (i += 2) d = try a.depsUnion(d, try a.deps(a.termWord(t, i + 1)));
        },
        .con, .app => {
            var i: u32 = if (a.termTag(t) == .con) 2 else 1;
            while (i < a.termLen(t)) : (i += 1) d = try a.depsUnion(d, try a.deps(a.termWord(t, i)));
        },
        .tup, .lst_lit => {
            var i: u32 = 1;
            while (i < a.termLen(t)) : (i += 1) d = try a.depsUnion(d, try a.deps(a.termWord(t, i)));
        },
        .lst => {
            const base = a.termWord(t, 1);
            if (base != none) d = try a.depsOfPath(base);
            for (0..a.lstElems(t)) |i| d = try a.depsUnion(d, try a.deps(a.lstElem(t, @intCast(i)).term));
        },
        .fun => {
            var i: u32 = 5;
            while (i < a.termLen(t)) : (i += 1) {
                const e = a.termWord(t, i);
                if (e != none) d = try a.depsUnion(d, try a.deps(e));
            }
        },
        .alt => {
            d = try a.altReadsOf(a.termWord(t, 1), a.termWord(t, 3));
            for (0..a.altLen(t)) |i| {
                const it = a.altItem(t, @intCast(i));
                d = try a.depsUnion(d, try a.gammaDeps(it.gamma));
                d = try a.depsUnion(d, try a.deps(it.term));
            }
        },
    }
    a.term_deps.items[t] = d;
    return d;
}

/// The DAG node count of `t`, stopping past `limit`.
fn termSize(a: *Writes, t: u32, limit: u32) Allocator.Error!u32 {
    var seen: std.AutoHashMapUnmanaged(SubstKey, void) = .empty;
    defer seen.deinit(a.gpa);
    var stack: std.ArrayList(u32) = .empty;
    defer stack.deinit(a.gpa);
    try stack.append(a.gpa, t);
    var n: u32 = 0;
    while (stack.pop()) |x| {
        const gop = try seen.getOrPut(a.gpa, .{ .inst = 0, .term = x });
        if (gop.found_existing) continue;
        n += 1;
        if (n > limit) return n;
        switch (a.termTag(x)) {
            .rec => {
                var i: u32 = 3;
                while (i < a.termLen(x)) : (i += 2) try stack.append(a.gpa, a.termWord(x, i + 1));
            },
            .con, .app => {
                var i: u32 = if (a.termTag(x) == .con) 2 else 1;
                while (i < a.termLen(x)) : (i += 1) try stack.append(a.gpa, a.termWord(x, i));
            },
            .tup, .lst_lit => {
                var i: u32 = 1;
                while (i < a.termLen(x)) : (i += 1) try stack.append(a.gpa, a.termWord(x, i));
            },
            .lst => for (0..a.lstElems(x)) |i| try stack.append(a.gpa, a.lstElem(x, @intCast(i)).term),
            .fun => {
                var i: u32 = 5;
                while (i < a.termLen(x)) : (i += 1) if (a.termWord(x, i) != none) try stack.append(a.gpa, a.termWord(x, i));
            },
            .alt => {
                if (a.termWord(x, 1) != none) try stack.append(a.gpa, a.termWord(x, 1));
                for (0..a.altLen(x)) |i| try stack.append(a.gpa, a.altItem(x, @intCast(i)).term);
            },
            else => {},
        }
    }
    return n;
}

/// The S cap and the depth cut (§3.1, *Depth*; §6.1): the part of a term
/// nested more than k structures deep (a plain `Alt` a level, a keyed one
/// not) is `Fresh` of what it reads, and a term of more than S nodes is
/// `Fresh`. Applied to every finished term — a summary, a key's result, a
/// call's value — top-down, so the cut is below the k-th level and never at
/// the root.
fn capSize(a: *Writes, t0: u32) Error!u32 {
    const t = if (a.termDepth(t0) > k_limit) try a.cut(t0, 0) else t0;
    if (!a.in.lift_caps and try a.termSize(t, cap_size) > cap_size) {
        a.ctx.caps.s = true;
        return a.mkFresh(try a.deps(t));
    }
    return t;
}

fn cut(a: *Writes, t: u32, level: u32) Error!u32 {
    if (level + a.termDepth(t) <= k_limit) return t;
    if (a.cut_memo.get(.{ .inst = level, .term = t })) |r| return r;
    const r = try a.cutNode(t, level);
    try a.cut_memo.put(a.gpa, .{ .inst = level, .term = t }, r);
    return r;
}

fn cutNode(a: *Writes, t: u32, level: u32) Error!u32 {
    const tag = a.termTag(t);
    const keyed = tag == .alt and a.termWord(t, 2) == 1;
    if (level >= k_limit and !keyed) {
        if (a.ctx.mode == .key) a.ctx.caps.k = true;
        return a.mkFresh(try a.deps(t));
    }
    const next = if (keyed) level else level + 1;
    switch (tag) {
        .con => {
            const n = a.termLen(t) - 2;
            const parts = try a.arena().alloc(u32, n);
            for (parts, 0..) |*p, i| p.* = try a.cut(a.termWord(t, 2 + i), next);
            return a.mkCon(a.termWord(t, 1), parts);
        },
        .tup, .lst_lit => {
            const n = a.termLen(t) - 1;
            const parts = try a.arena().alloc(u32, n);
            for (parts, 0..) |*p, i| p.* = try a.cut(a.termWord(t, 1 + i), next);
            return if (tag == .tup) a.mkTup(parts) else a.mkLstLit(parts);
        },
        .rec => {
            const n = (a.termLen(t) - 3) / 2;
            const pairs = try a.arena().alloc([2]u32, n);
            for (pairs, 0..) |*p, i| p.* = .{ a.termWord(t, 3 + 2 * i), try a.cut(a.termWord(t, 4 + 2 * i), next) };
            return a.mkRec(a.termWord(t, 1), a.termWord(t, 2), pairs);
        },
        .lst => {
            const n = a.lstElems(t);
            const elems = try a.arena().alloc(Elem, n);
            for (elems, 0..) |*e, i| {
                e.* = a.lstElem(t, @intCast(i));
                e.term = try a.cut(e.term, next);
            }
            return a.mkLst(a.termWord(t, 1), @fromBackingInt(a.termWord(t, 2)), a.termWord(t, 3), a.termWord(t, 4), elems);
        },
        .alt => {
            const n = a.altLen(t);
            const items = try a.arena().alloc(AltItem, n);
            for (items, 0..) |*it, i| {
                it.* = a.altItem(t, @intCast(i));
                it.term = try a.cut(it.term, next);
            }
            return a.mkAlt(a.termWord(t, 1), keyed, a.termWord(t, 3), items);
        },
        else => return t,
    }
}

// ---------------------------------------------------------------------------
// Work (W)
// ---------------------------------------------------------------------------

fn tick(a: *Writes) error{WorkCap}!void {
    a.ctx.work += 1;
    if (a.ctx.work > a.in.work_cap) return error.WorkCap;
}

// ---------------------------------------------------------------------------
// proj (§3.3, *Field access*)
// ---------------------------------------------------------------------------

fn proj(a: *Writes, t: u32, kind: PathKind, x: u32, y: u32) Error!u32 {
    switch (a.termTag(t)) {
        .same => return a.withReadControl(try a.mkSameStep(a.termWord(t, 1), kind, x, y), a.termWord(t, 2)),
        .rec => if (kind == .field) {
            var i: u32 = 3;
            while (i < a.termLen(t)) : (i += 2) {
                if (a.termWord(t, i) == x) return a.termWord(t, i + 1);
            }
            const base = a.termWord(t, 1);
            if (base != none) return a.mkSameStep(base, .field, x, 0);
            const rest = a.termWord(t, 2);
            if (rest >= 2) return a.mkFresh(rest - 2);
        },
        .tup => if (kind == .tuple and x + 1 < a.termLen(t)) return a.termWord(t, 1 + x),
        .con => if (kind == .ctor and a.termWord(t, 1) == x and y + 2 < a.termLen(t)) return a.termWord(t, 2 + y),
        .lst_lit => if (kind == .index and a.symKind(x) == .lit) {
            const i = a.symLit(x);
            if (i >= 0 and i + 1 < a.termLen(t)) return a.termWord(t, @intCast(1 + i));
        },
        .fresh => return t,
        .alt => {
            var items: std.ArrayList(AltItem) = .empty;
            defer items.deinit(a.gpa);
            const n = a.altLen(t);
            for (0..n) |i| {
                const it = a.altItem(t, @intCast(i));
                try items.append(a.gpa, .{ .gamma = it.gamma, .term = try a.proj(it.term, kind, x, y) });
            }
            return a.mkAlt(a.termWord(t, 1), a.termWord(t, 2) == 1, a.termWord(t, 3), items.items);
        },
        else => {},
    }
    return a.mkFresh(try a.deps(t));
}

fn projField(a: *Writes, t: u32, field: Symbol) Error!u32 {
    return a.proj(t, .field, @backingInt(field), 0);
}

// ---------------------------------------------------------------------------
// Frames
// ---------------------------------------------------------------------------

const Frame = struct {
    m: u32,
    decl: u32,
    env: []u32,
    /// What a local the walk has not bound reads: the function's roots, or ρ.
    unknown: u32,
    /// `?` in this body: what an early return may carry.
    try_deps: u32 = 0,
};

fn newFrame(a: *Writes, m: u32, d: u32, unknown: u32) Allocator.Error!Frame {
    const decl = a.bir(m).decls[d];
    const env = try a.arena().alloc(u32, decl.locals_end - decl.locals_start);
    @memset(env, none);
    return .{ .m = m, .decl = d, .env = env, .unknown = unknown };
}

fn unknownLocal(a: *Writes, f: *Frame) Error!u32 {
    return a.mkFresh(f.unknown);
}

// ---------------------------------------------------------------------------
// Patterns (§3.2)
// ---------------------------------------------------------------------------

/// Bind the variables `pat` holds to the parts of `v`, by projection.
fn bind(a: *Writes, f: *Frame, pat: Inst.Index, v: u32) Error!void {
    const b = a.bir(f.m);
    const data = b.instData(pat);
    switch (b.instTag(pat)) {
        .pat_var => f.env[data.lhs] = v,
        .pat_as => {
            f.env[data.rhs] = v;
            try a.bind(f, @fromBackingInt(data.lhs), v);
        },
        .pat_ctor => {
            const c = a.ctorTarget(f.m, @fromBackingInt(data.lhs));
            const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            for (args, 0..) |arg, j| {
                const part = if (c) |cc| try a.proj(v, .ctor, cc, @intCast(j)) else try a.mkFresh(try a.deps(v));
                try a.bind(f, arg, part);
            }
        },
        .pat_tuple => {
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            for (items, 0..) |item, j| try a.bind(f, item, try a.proj(v, .tuple, @intCast(j), 0));
        },
        .pat_record => {
            const locals = b.extraSlice(Bir.inlineRange(data), u32);
            const decl = b.decls[f.decl];
            for (locals) |l| {
                const name = b.locals[decl.locals_start + l].name;
                const part = if (name.unwrap()) |s| try a.projField(v, b.symbols[s]) else try a.mkFresh(try a.deps(v));
                f.env[l] = part;
            }
        },
        .pat_list => {
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            const base: ?u32 = if (a.termTag(v) == .same) a.termWord(v, 1) else null;
            var after_spread = false;
            for (items, 0..) |item, j| {
                if (b.instTag(item) == .pat_spread) {
                    after_spread = true;
                    const part = if (base) |p| try a.mkLst(p, .remove_some, none, none, &.{}) else try a.mkFresh(try a.deps(v));
                    try a.bind(f, @fromBackingInt(b.instData(item).lhs), part);
                    continue;
                }
                const part = if (base) |p| blk: {
                    const s = if (after_spread) sym_unknown else try a.mkLitSym(@intCast(j));
                    break :blk try a.mkSameStep(p, .index, s, 0);
                } else try a.mkFresh(try a.deps(v));
                try a.bind(f, item, part);
            }
        },
        else => {},
    }
}

const Match = struct {
    ok: bool = true,
    facts: std.ArrayList(Fact) = .empty,
};

/// The positive tag facts of `pat` against `v` under `g`, nested ones
/// included, or `ok = false` when the pattern contradicts a known shape or
/// a fact that holds (§3.2's one rule for skipping an arm).
fn matchFacts(a: *Writes, f: *Frame, pat: Inst.Index, v: u32, g: u32, out: *Match) Error!void {
    if (!out.ok) return;
    const b = a.bir(f.m);
    const data = b.instData(pat);
    switch (b.instTag(pat)) {
        .pat_as => try a.matchFacts(f, @fromBackingInt(data.lhs), v, g, out),
        .pat_ctor => {
            const c = a.ctorTarget(f.m, @fromBackingInt(data.lhs)) orelse return;
            const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            switch (a.termTag(v)) {
                .same => {
                    const p = a.termWord(v, 1);
                    if (a.contradicts(g, p, c)) {
                        out.ok = false;
                        return;
                    }
                    // A constructor of a type of one: no test, and no fact —
                    // but a key the program's handlers take the fields of
                    // follows it (`follow_single`): the key tree splits there
                    // into its one child, so the key's leaf is that
                    // constructor (`browser-inline.md` §8.4).
                    const single = a.siblings(c).count == 1;
                    // A summary keeps the fact too: the key that instantiates it
                    // splits where the path is the message's (`noteSplit`).
                    const follow = single and a.in.follow_single;
                    if ((!single or follow) and a.factPath(p)) try out.facts.append(a.gpa, .{ .kind = .pos, .key = p, .val = c });
                },
                .con => if (a.termWord(v, 1) != c) {
                    out.ok = false;
                    return;
                },
                else => return,
            }
            for (args, 0..) |arg, j| try a.matchFacts(f, arg, try a.proj(v, .ctor, c, @intCast(j)), g, out);
        },
        .pat_tuple => {
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            if (a.termTag(v) != .same and a.termTag(v) != .tup) return;
            for (items, 0..) |item, j| try a.matchFacts(f, item, try a.proj(v, .tuple, @intCast(j), 0), g, out);
        },
        .pat_int => if (a.termTag(v) == .lit and a.termWord(v, 1) == lit_int) {
            // By the number the program compares, as the decision tree and the
            // checker do: an arm that can match is never skipped (#2763).
            if (IntKey.numberOf(b.bytes(pat))) |n| {
                if (n != a.litNumber(v)) out.ok = false;
            }
        },
        .pat_string => if (a.termTag(v) == .lit and a.termWord(v, 1) == lit_string) {
            if (a.termWord(v, 2) != try a.internBytes(b.bytes(pat))) out.ok = false;
        },
        else => {},
    }
}

fn irrefutable(a: *Writes, m: u32, pat: Inst.Index) bool {
    const b = a.bir(m);
    const data = b.instData(pat);
    return switch (b.instTag(pat)) {
        .pat_wild, .pat_var, .pat_unit, .pat_record => true,
        .pat_as => a.irrefutable(m, @fromBackingInt(data.lhs)),
        .pat_tuple => {
            for (b.extraSlice(Bir.inlineRange(data), Inst.Index)) |i| if (!a.irrefutable(m, i)) return false;
            return true;
        },
        .pat_ctor => {
            const c = a.ctorTarget(m, @fromBackingInt(data.lhs)) orelse return false;
            if (a.siblings(c).count != 1) return false;
            for (b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index)) |i| if (!a.irrefutable(m, i)) return false;
            return true;
        },
        else => false,
    };
}

/// The negation an arm gives the arms after it (A1–A2): only for a
/// single-path, irrefutable-below constructor test on a path.
fn negationOf(a: *Writes, m: u32, pat: Inst.Index, v: u32) Error!?Fact {
    const b = a.bir(m);
    const data = b.instData(pat);
    switch (b.instTag(pat)) {
        .pat_as => return a.negationOf(m, @fromBackingInt(data.lhs), v),
        .pat_ctor => {
            if (a.termTag(v) != .same or !a.factPath(a.termWord(v, 1))) return null;
            const c = a.ctorTarget(m, @fromBackingInt(data.lhs)) orelse return null;
            if (a.siblings(c).count == 1) return null;
            for (b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index)) |i| if (!a.irrefutable(m, i)) return null;
            return .{ .kind = .neg, .key = a.termWord(v, 1), .val = c };
        },
        .pat_tuple => {
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            var found: ?Fact = null;
            for (items, 0..) |item, j| {
                if (a.irrefutable(m, item)) continue;
                if (found != null) return null;
                found = (try a.negationOf(m, item, try a.proj(v, .tuple, @intCast(j), 0))) orelse return null;
            }
            return found;
        },
        else => return null,
    }
}

/// What matching `pat` against `v` reads (write-sets.md, amended 2026-10-09:
/// tag reads): a constructor pattern on a path reads the tag there and
/// nothing more, its sub-patterns read below it; a literal or list pattern
/// reads the value it tests; a value that is not a path (`Fresh`, an `Alt`,
/// one the k-limit cut) is read whole. A known constructor reads nothing.
fn patReads(a: *Writes, f: *Frame, pat: Inst.Index, v: u32, out: *u32) Error!void {
    const b = a.bir(f.m);
    const data = b.instData(pat);
    switch (b.instTag(pat)) {
        .pat_wild, .pat_var, .pat_unit, .pat_record => {},
        .pat_as => try a.patReads(f, @fromBackingInt(data.lhs), v, out),
        .pat_ctor => {
            const c = a.ctorTarget(f.m, @fromBackingInt(data.lhs)) orelse {
                out.* = try a.depsUnion(out.*, try a.deps(v));
                return;
            };
            switch (a.termTag(v)) {
                .same => if (a.siblings(c).count > 1) {
                    out.* = try a.depsUnion(out.*, try a.depsOfPath(try a.tagRead(a.termWord(v, 1))));
                },
                .con => if (a.termWord(v, 1) != c) return,
                else => {
                    out.* = try a.depsUnion(out.*, try a.deps(v));
                    return;
                },
            }
            const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            for (args, 0..) |arg, j| try a.patReads(f, arg, try a.proj(v, .ctor, c, @intCast(j)), out);
        },
        .pat_tuple => {
            if (a.termTag(v) != .same and a.termTag(v) != .tup) {
                out.* = try a.depsUnion(out.*, try a.deps(v));
                return;
            }
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            for (items, 0..) |item, j| try a.patReads(f, item, try a.proj(v, .tuple, @intCast(j), 0), out);
        },
        else => out.* = try a.depsUnion(out.*, try a.deps(v)),
    }
}

/// The JavaScript number a `lit_int` term is: the nearest double to the
/// integer it holds.
fn litNumber(a: *const Writes, t: u32) f64 {
    const n: i64 = @bitCast(@as(u64, a.termWord(t, 2)) | (@as(u64, a.termWord(t, 3)) << 32));
    return @floatFromInt(n);
}

fn parseInt(text: []const u8) ?i64 {
    var t = text;
    var neg = false;
    if (t.len > 0 and t[0] == '-') {
        neg = true;
        t = t[1..];
    }
    const v = if (std.mem.startsWith(u8, t, "0x") or std.mem.startsWith(u8, t, "0X"))
        std.fmt.parseInt(i64, t[2..], 16) catch return null
    else
        std.fmt.parseInt(i64, t, 10) catch return null;
    return if (neg) -v else v;
}

// ---------------------------------------------------------------------------
// Evaluation (§3.3)
// ---------------------------------------------------------------------------

fn eval(a: *Writes, f: *Frame, inst: Inst.Index, g: u32) Error!u32 {
    try a.tick();
    const saved_origin = a.cur_origin;
    a.cur_origin = (@as(u64, f.m) << 32) | inst.int();
    defer a.cur_origin = saved_origin;
    const b = a.bir(f.m);
    const data = b.instData(inst);
    switch (b.instTag(inst)) {
        .local => {
            const v = f.env[data.lhs];
            return if (v == none) a.unknownLocal(f) else v;
        },
        .top, .ext_value => {
            const t = a.valueTarget(f.m, inst) orelse return a.freshEmpty();
            return a.topRef(t.m, t.d, g);
        },
        .ctor, .ext_ctor => {
            const c = a.ctorTarget(f.m, inst) orelse return a.freshEmpty();
            if (a.ctorArity(c) == 0) return a.mkCon(c, &.{});
            return a.mkFun(.ctor, a.ctor_module[c], c, none, &.{});
        },
        .int => {
            const n = parseInt(b.bytes(inst)) orelse return a.mkLit(lit_float, try a.internBytes(b.bytes(inst)), 0);
            const u: u64 = @bitCast(n);
            return a.mkLit(lit_int, @truncate(u), @truncate(u >> 32));
        },
        .float => return a.mkLit(lit_float, try a.internBytes(b.bytes(inst)), 0),
        .char => return a.mkLit(lit_char, data.lhs, 0),
        .string => return a.mkLit(lit_string, try a.internBytes(b.bytes(inst)), 0),
        .unit => return a.mkLit(lit_unit, 0, 0),
        .interp => {
            var d: u32 = 0;
            for (b.extraSlice(Bir.inlineRange(data), Inst.Index)) |part| {
                if (b.instTag(part) == .chunk) continue;
                d = try a.depsUnion(d, try a.deps(try a.eval(f, part, g)));
            }
            return a.mkFresh(d);
        },
        .tuple => {
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            const vals = try a.arena().alloc(u32, items.len);
            for (items, vals) |item, *v| v.* = try a.eval(f, item, g);
            return a.mkTup(vals);
        },
        .list => {
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            if (items.len == 0) return a.mkLst(none, .clear, none, none, &.{});
            const vals = try a.arena().alloc(u32, items.len);
            // Markup written as a list's element is a `List Html` value.
            a.ctx.in_list += 1;
            defer a.ctx.in_list -= 1;
            for (items, vals) |item, *v| v.* = try a.eval(f, item, g);
            return a.mkLstLit(vals);
        },
        .record => {
            if (a.route_sites.get((@as(u64, f.m) << 32) | inst.int())) |site| if (site.kind == .record) return a.routeValue(f, site, g);
            const fields = b.extraSlice(Bir.inlineRange(data), Bir.Field);
            const pairs = try a.arena().alloc([2]u32, fields.len);
            for (fields, pairs) |fld, *p| p.* = .{ @backingInt(b.symbol(fld.name)), try a.eval(f, fld.value, g) };
            return a.mkRec(none, 0, pairs);
        },
        .record_update => {
            if (a.route_sites.get((@as(u64, f.m) << 32) | inst.int())) |site| if (site.kind == .update) return a.routeValue(f, site, g);
            if (a.in.in_place.len != 0 and (f.m >= a.in.in_place.len or !a.in.in_place[f.m])) a.spread_seen = true;
            const base = try a.eval(f, @fromBackingInt(data.lhs), g);
            const fields = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Bir.Field);
            const pairs = try a.arena().alloc([2]u32, fields.len);
            for (fields, pairs) |fld, *p| p.* = .{ @backingInt(b.symbol(fld.name)), try a.eval(f, fld.value, g) };
            return a.recordUpdate(base, pairs);
        },
        .field_access => return a.projField(try a.eval(f, @fromBackingInt(data.lhs), g), b.symbol(@fromBackingInt(data.rhs))),
        .tuple_index => return a.proj(try a.eval(f, @fromBackingInt(data.lhs), g), .tuple, data.rhs, 0),
        .call => return a.evalCall(f, inst, g),
        .method_call => return a.evalMethod(f, inst, g),
        .type_dispatch => {
            const md = b.extraData(@fromBackingInt(data.rhs), Bir.TypeDispatch);
            const args = b.extraSlice(.{ .start = md.args_start, .end = md.args_end }, Inst.Index);
            var d: u32 = 0;
            for (args) |arg| d = try a.depsUnion(d, try a.deps(try a.eval(f, arg, g)));
            const t = try a.mkFresh(d);
            // The walk does not enter the method it dispatches to (`countCall`).
            try a.countCall(f.m, inst, &.{t});
            return t;
        },
        .lambda => return a.mkFun(.lambda, f.m, f.decl, inst.int(), f.env),
        .let => {
            const items = b.extraSlice(b.subRange(@fromBackingInt(data.lhs)), Inst.Index);
            for (items) |item| {
                const idata = b.instData(item);
                switch (b.instTag(item)) {
                    .let_def => {
                        const ld = b.extraData(@fromBackingInt(idata.lhs), Bir.LetDef);
                        if (ld.params_start == ld.params_end) {
                            const r = try a.evalCounted(f, @fromBackingInt(idata.rhs), g);
                            f.env[ld.local] = r.term;
                            try a.recordLet(f, @fromBackingInt(idata.rhs), r.term, r.lets);
                        } else {
                            f.env[ld.local] = try a.mkFun(.letdef, f.m, f.decl, item.int(), f.env);
                        }
                    },
                    .let_pattern => {
                        const r = try a.evalCounted(f, @fromBackingInt(idata.rhs), g);
                        try a.bind(f, @fromBackingInt(idata.lhs), r.term);
                        // A `view`'s statement `_ = e` too: its reads, as a
                        // `let`'s (`browser-inline.md` §8.2, amended 2026-11-23).
                        try a.recordLet(f, @fromBackingInt(idata.rhs), r.term, r.lets);
                    },
                    .let_stmt => {
                        const r = try a.evalCounted(f, @fromBackingInt(idata.rhs), g);
                        try a.recordLet(f, @fromBackingInt(idata.rhs), r.term, r.lets);
                    },
                    else => {},
                }
            }
            return a.eval(f, @fromBackingInt(data.rhs), g);
        },
        .case => {
            const s = try a.eval(f, @fromBackingInt(data.lhs), g);
            const branches = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            // Whether an effect under the `case` runs is the arms' choice,
            // which a term may drop: what their patterns read (`countChoice`).
            if (try a.choiceCounts(f.m, inst)) {
                var reads: u32 = 0;
                for (branches) |br| try a.patReads(f, @fromBackingInt(b.instData(br).lhs), s, &reads);
                a.let_reads = try a.depsUnion(a.let_reads, reads);
            }
            return a.caseOn(f, s, branches, g);
        },
        .@"try" => {
            const s = try a.eval(f, @fromBackingInt(data.lhs), g);
            // Whether what follows runs is the operand's choice.
            // The `?` may sit in a local function, so every function the
            // declaration makes is looked into.
            if (a.ctx.mode == .view and a.let_depth > 0) if (b.decls[f.decl].body.unwrap()) |body| {
                if (try a.mayHaveEffectDeep(f.m, body)) a.let_reads = try a.depsUnion(a.let_reads, try a.deps(s));
            };
            f.try_deps = try a.depsUnion(f.try_deps, try a.deps(s));
            return a.mkFresh(try a.deps(s));
        },
        .markup => return a.evalMarkup(f, inst, g),
        else => return a.freshEmpty(),
    }
}

fn recordUpdate(a: *Writes, base: u32, pairs: [][2]u32) Error!u32 {
    switch (a.termTag(base)) {
        .same => return a.withReadControl(try a.mkRec(a.termWord(base, 1), 1, pairs), a.termWord(base, 2)),
        .rec => {
            var all: std.ArrayList([2]u32) = .empty;
            defer all.deinit(a.gpa);
            try all.appendSlice(a.gpa, pairs);
            var i: u32 = 3;
            while (i < a.termLen(base)) : (i += 2) {
                const name = a.termWord(base, i);
                var named = false;
                for (pairs) |p| if (p[0] == name) {
                    named = true;
                };
                if (!named) try all.append(a.gpa, .{ name, a.termWord(base, i + 1) });
            }
            return a.mkRec(a.termWord(base, 1), a.termWord(base, 2), all.items);
        },
        // An update of a value chosen by control flow is the update of each
        // choice, as `proj` of one is (research 63: an amendment to §3.3).
        .alt => {
            var items: std.ArrayList(AltItem) = .empty;
            defer items.deinit(a.gpa);
            for (0..a.altLen(base)) |i| {
                const it = a.altItem(base, @intCast(i));
                const copy = try a.arena().dupe([2]u32, pairs);
                try items.append(a.gpa, .{ .gamma = it.gamma, .term = try a.recordUpdate(it.term, copy) });
            }
            return a.mkAlt(a.termWord(base, 1), a.termWord(base, 2) == 1, a.termWord(base, 3), items.items);
        },
        else => return a.mkRec(none, 2 + try a.deps(base), pairs),
    }
}

// ---- case ----------------------------------------------------------------

fn caseOn(a: *Writes, f: *Frame, s: u32, branches: []const Inst.Index, g: u32) Error!u32 {
    const b = a.bir(f.m);
    if (a.termTag(s) == .alt) {
        // Each alternative of the scrutinee is matched under its own facts
        // and the results joined (§3.2).
        var items: std.ArrayList(AltItem) = .empty;
        defer items.deinit(a.gpa);
        const n = a.altLen(s);
        const loop = a.alt_loops;
        a.alt_loops += 1;
        for (0..n) |i| {
            const it = a.altItem(s, @intCast(i));
            const g2 = (try a.gammaJoin(g, it.gamma)) orelse continue;
            a.alt_loop = loop;
            try items.append(a.gpa, .{ .gamma = it.gamma, .term = try a.caseOn(f, it.term, branches, g2) });
        }
        // Plain: a keyed `Alt` is a `case` on a path (§3.1); this one is a join
        // over another `Alt`'s alternatives, which counts against A and depth.
        return a.mkAlt(s, false, none, items.items);
    }
    var items: std.ArrayList(AltItem) = .empty;
    defer items.deinit(a.gpa);
    var negs: std.ArrayList(Fact) = .empty;
    defer negs.deinit(a.gpa);
    var keyed = false;
    const ixeq = a.termTag(s) == .ixeq;
    const loop = a.alt_loop;
    a.alt_loop = none;
    const saved_sig = a.loop_sig;
    defer a.loop_sig = saved_sig;
    if (a.ctx.mode == .view) try a.touch();
    if (a.ctx.mode == .view) for (branches) |br| {
        const entry = try a.view_arms.getOrPut(a.gpa, .{ .module = f.m, .token = b.instData(br).rhs, .path = a.ctx.call_path });
        if (!entry.found_existing) entry.value_ptr.* = false;
    };
    for (branches) |br| {
        const pat: Inst.Index = @fromBackingInt(b.instData(br).lhs);
        const body: Inst.Index = @fromBackingInt(b.instData(br).rhs);
        const g_negs = (try a.gammaAdd(g, negs.items)) orelse break;
        var m: Match = .{};
        defer m.facts.deinit(a.gpa);
        try a.matchFacts(f, pat, s, g_negs, &m);
        if (!m.ok) continue;
        if (ixeq) if (a.boolPattern(f.m, pat)) |truth| {
            try m.facts.append(a.gpa, .{ .kind = if (truth) .ieq else .ineq, .key = a.termWord(s, 1), .val = a.termWord(s, 2) });
        };
        if (b.instTag(pat) == .pat_ctor or b.instTag(pat) == .pat_as) keyed = keyed or a.termTag(s) == .same;
        const gi = (try a.gammaAdd(g_negs, m.facts.items)) orelse continue;
        if (a.ctx.mode == .key) try a.noteSplit(m.facts.items, g);
        if (a.ctx.mode == .view) a.view_arms.getPtr(.{ .module = f.m, .token = body.int(), .path = a.ctx.call_path }).?.* = true;
        try a.bind(f, pat, s);
        if (loop != none) a.loop_sig = std.hash.Wyhash.hash(saved_sig, std.mem.asBytes(&[2]u32{ loop, body.int() }));
        const r = try a.eval(f, body, gi);
        a.loop_sig = saved_sig;
        // The alternative's own facts: the negations so far and the arm's.
        var own: std.ArrayList(Fact) = .empty;
        defer own.deinit(a.gpa);
        try own.appendSlice(a.gpa, negs.items);
        try own.appendSlice(a.gpa, m.facts.items);
        const og = (try a.gammaAdd(0, own.items)) orelse continue;
        try items.append(a.gpa, .{ .gamma = og, .term = r });
        if (try a.negationOf(f.m, pat, s)) |neg| try negs.append(a.gpa, neg);
    }
    if (a.termTag(s) != .same) keyed = false;
    // What choosing the arm read: the tag at each path a constructor
    // pattern tests, the whole value where a pattern tests more (amended
    // 2026-10-09: tag reads).
    var reads: u32 = 0;
    for (branches) |br| try a.patReads(f, @fromBackingInt(b.instData(br).lhs), s, &reads);
    // A proven closed choice has no run-time selector left to carry.
    // Preserve its literal result so constructor helpers such as Duration
    // can feed a static subscription key through a clamp or conversion.
    if (a.in.effects != null and a.ctx.mode == .closed and a.isConstantTerm(s) and
        items.items.len == 1 and items.items[0].gamma == 0)
        return items.items[0].term;
    return a.mkAlt(s, keyed, reads, items.items);
}

fn boolPattern(a: *Writes, m: u32, pat: Inst.Index) ?bool {
    const b = a.bir(m);
    if (b.instTag(pat) != .pat_ctor) return null;
    const c = a.ctorTarget(m, @fromBackingInt(b.instData(pat).lhs)) orelse return null;
    if (c == a.ctor_true) return true;
    if (c == a.ctor_false) return false;
    return null;
}

/// Key mode: a positive fact on a path of the message that the key has not
/// decided is where the key splits (§4.4). The first such path met is the
/// split; every constructor named at it, here or later in the walk, is a
/// child.
fn noteSplit(a: *Writes, facts: []const Fact, g: u32) Allocator.Error!void {
    // The shortest undecided message path among these facts.
    var best: u32 = none;
    for (facts) |fact| {
        if (fact.kind != .pos) continue;
        if (a.pathKind(a.rootOf(fact.key)) != .mu) continue;
        if (a.tagKnown(g, fact.key) != null) continue;
        if (best == none or a.pathLen(fact.key) < a.pathLen(best)) best = fact.key;
    }
    if (a.ctx.split_path == none) {
        if (best == none) return;
        a.ctx.split_path = best;
    }
    for (facts) |fact| {
        if (fact.kind != .pos or fact.key != a.ctx.split_path) continue;
        if (a.tagKnown(g, fact.key) != null) continue;
        if (std.mem.indexOfScalar(u32, a.split_ctors.items, fact.val) == null) try a.split_ctors.append(a.gpa, fact.val);
    }
}

// ---- references and calls ---------------------------------------------------

fn topRef(a: *Writes, m: u32, d: u32, g: u32) Error!u32 {
    const decl = a.bir(m).decls[d];
    if (decl.kind == .foreign_value) {
        if (decl.params == 0) return a.freshEmpty();
        return a.mkFun(.top, m, d, none, &.{});
    }
    if (!decl.kind.isValue()) return a.freshEmpty();
    if (decl.params > 0) return a.mkFun(.top, m, d, none, &.{});
    return a.topValue(m, d, g);
}

/// A top-level value: its body, closed, analysed once (B3). In `view` it is
/// walked again, so the holes of a markup constant are seen.
fn topValue(a: *Writes, m: u32, d: u32, g: u32) Error!u32 {
    _ = g;
    // core's empty `Dict` is the empty storage, not its representation
    // (write-sets.md, amended 2026-10-25: `Dict.empty`).
    if (a.in.packages[m] == .core and std.mem.eql(u8, a.in.module_names[m], "Dict") and std.mem.eql(u8, a.declName(m, d), "empty"))
        return a.mkLst(none, .d_clear, none, none, &.{});
    if (a.in.effects) |fx| {
        if (fx.sub_none.is(m, d)) return a.effectTerm(.sub, &.{});
        if (fx.cmd_none.is(m, d)) return a.effectTerm(.cmd, &.{});
        if (fx.cmd_cancel_all.is(m, d)) return a.effectTerm(.cmd, &.{try a.marker(.cancel)});
    }
    const id = a.fnId(m, d);
    if (a.ctx.mode != .view) {
        if (a.top_values[id] != none) return a.top_values[id];
    } else if (!a.isOwn(m)) {
        if (a.top_values[id] != none) return a.top_values[id];
    }
    const body = a.bir(m).decls[d].body.unwrap() orelse return a.freshEmpty();
    const key: u64 = (@as(u64, 1) << 63) | (@as(u64, m) << 32) | d;
    try a.noteActive(key);
    if (std.mem.indexOfScalar(u64, a.active.items, key) != null) return a.freshEmpty();
    try a.active.append(a.gpa, key);
    defer _ = a.active.pop();
    if (a.ctx.mode == .view and a.isOwn(m)) {
        var f = try a.newFrame(m, d, 0);
        return a.eval(&f, body, 0);
    }
    const saved = a.ctx;
    a.ctx = .{ .mode = .closed, .work = 0 };
    defer a.ctx = saved;
    var f = try a.newFrame(m, d, 0);
    const v = a.eval(&f, body, 0) catch |err| switch (err) {
        error.WorkCap => try a.freshEmpty(),
        else => |e| return e,
    };
    a.top_values[id] = v;
    return v;
}

fn evalArgs(a: *Writes, f: *Frame, args: []const Inst.Index, g: u32) Error![]u32 {
    const vals = try a.arena().alloc(u32, args.len);
    for (args, vals) |arg, *v| v.* = try a.eval(f, arg, g);
    return vals;
}

/// `evalCall`'s hole call, walked: its arguments' reads, then the call.
fn plainCall(a: *Writes, f: *Frame, inst: Inst.Index, m: u32, d: u32, args: []const u32, g: u32) Error!u32 {
    for (args, 0..) |arg, i| try a.recordArgument(f, @intCast(i), arg);
    return a.callTop(m, d, args, f.m, inst, g);
}

fn evalCall(a: *Writes, f: *Frame, inst: Inst.Index, g: u32) Error!u32 {
    const b = a.bir(f.m);
    const data = b.instData(inst);
    const callee: Inst.Index = @fromBackingInt(data.lhs);
    const args = try a.evalArgs(f, b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index), g);
    if (a.entry_call) |*entry| if (entry.module == f.m and entry.inst == inst.int()) {
        // A hole's call of a function of the program the walk enters: its
        // facts may be another call's (`memoCall`).
        if (a.valueTarget(f.m, callee)) |t| if (a.ctx.mode == .view and a.isOwn(f.m) and a.isOwn(t.m) and a.command_probe == null and
            a.entersTop(t.m, t.d, args.len) and !(if (a.dispatchOf(f.m)) |dt| dt.isListAppend(inst) or dt.isListAppend(callee) else false))
            return a.memoCall(f, inst, t.m, t.d, args, g);
        for (args, 0..) |arg, i| try a.recordArgument(f, @intCast(i), arg);
    };
    if (a.valueTarget(f.m, callee)) |t| {
        // `++` on lists is `List.append` by the dispatch table.
        if (a.dispatchOf(f.m)) |dt| if (dt.isListAppend(inst) or dt.isListAppend(callee)) {
            if (args.len == 2) return a.applyRow(.append, f.m, inst, args, g);
        };
        // `-42` is `Basics.negate 42`: a negative integer literal, kept a
        // literal so `init` can give it (§3.5, §9.1 as amended).
        if (args.len == 1 and a.in.packages[t.m] == .core and a.termTag(args[0]) == .lit and a.termWord(args[0], 1) == lit_int and
            std.mem.eql(u8, a.in.module_names[t.m], "Basics") and std.mem.eql(u8, a.declName(t.m, t.d), "negate"))
        {
            const u = @as(u64, a.termWord(args[0], 2)) | (@as(u64, a.termWord(args[0], 3)) << 32);
            const n: i64 = @bitCast(u);
            if (n != std.math.minInt(i64)) {
                const neg: u64 = @bitCast(-n);
                return a.mkLit(lit_int, @truncate(neg), @truncate(neg >> 32));
            }
        }
        return a.callTop(t.m, t.d, args, f.m, inst, g);
    }
    if (a.ctorTarget(f.m, callee)) |c| return a.mkCon(c, args);
    const fun = try a.eval(f, callee, g);
    // A function the walk does not enter — a value of the model or the
    // message, a choice of functions, another package's or core's function
    // handed as a value — is an effect whose reads are its arguments' and,
    // for a choice, the callee's own (`countCall`).
    if (!a.entersFun(fun, args.len)) {
        try a.countCall(f.m, inst, args);
        try a.countCall(f.m, inst, &.{fun});
    }
    return a.apply(fun, args, g);
}

fn evalMethod(a: *Writes, f: *Frame, inst: Inst.Index, g: u32) Error!u32 {
    const b = a.bir(f.m);
    const data = b.instData(inst);
    const mc = b.extraData(@fromBackingInt(data.rhs), Bir.MethodCall);
    const recv = try a.eval(f, @fromBackingInt(data.lhs), g);
    const arg_insts = b.extraSlice(.{ .start = mc.args_start, .end = mc.args_end }, Inst.Index);
    const rest = try a.evalArgs(f, arg_insts, g);
    // A guard on an index: `ι == e` with `e` handler-evaluable (§3.3).
    if (mc.origin == .eq and rest.len == 1) {
        if (try a.indexGuard(f, recv, rest[0], arg_insts[0])) |t| return t;
        if (try a.indexGuard(f, rest[0], recv, @fromBackingInt(data.lhs))) |t| return t;
    }
    var all = try a.arena().alloc(u32, rest.len + 1);
    all[0] = recv;
    @memcpy(all[1..], rest);
    const dt = a.dispatchOf(f.m) orelse return a.freshCall(all);
    const site = dt.siteOf(inst) orelse return a.freshCall(all);
    const ci = site.callee.unwrap() orelse return a.freshCall(all);
    // A method the walk does not enter (`callTop` counts the others).
    switch (dt.term(ci)) {
        .top, .ext => {},
        else => try a.countCall(f.m, inst, all),
    }
    if (a.in.effects != null and a.ctx.mode == .closed and all.len == 2) {
        const primitive = switch (dt.term(ci)) {
            .primitive => |p| p == .num_compare or p == .strict_eq,
            else => false,
        };
        if (primitive) if (a.effectInteger(all[0])) |left| if (a.effectInteger(all[1])) |right| {
            const yes: ?bool = switch (mc.origin) {
                .eq => left == right,
                .neq => left != right,
                .lt => left < right,
                .le => left <= right,
                .gt => left > right,
                .ge => left >= right,
                .none => null,
            };
            if (yes) |answer| return a.mkCon(if (answer) a.ctor_true else a.ctor_false, &.{});
        };
    }
    switch (dt.term(ci)) {
        .top => |t| return a.callTop(f.m, t.decl.int(), all, f.m, inst, g),
        .ext => |t| {
            const m2 = t.module.int();
            if (m2 >= a.in.provenance.len) return a.freshCall(all);
            const d = a.in.provenance[m2].valueDecl(@backingInt(t.value)) orelse return a.freshCall(all);
            return a.callTop(m2, d.int(), all, f.m, inst, g);
        },
        .field => {
            const fun = try a.projField(recv, b.symbol(mc.name));
            return a.apply(fun, rest, g);
        },
        // A derived or primitive `eq`/`compare` returns a `Bool` or an
        // `Order`, and reads its operands; evidence passed as a parameter
        // is not resolved through a summary in this slice (research 63).
        else => return a.freshCall(all),
    }
}

fn indexGuard(a: *Writes, f: *Frame, iota: u32, other: u32, other_inst: Inst.Index) Error!?u32 {
    if (a.termTag(iota) != .same) return null;
    const p = a.termWord(iota, 1);
    if (a.pathParent(p) != none or a.pathKind(p) != .iota) return null;
    const s = try a.mkSym(f.m, other_inst, other);
    if (s == sym_unknown) return null;
    return try a.mkIxeq(p, s, try a.depsUnion(try a.deps(iota), try a.deps(other)));
}

/// `Fresh` of the arguments; in `view`, each function argument is applied
/// to `Fresh` arguments first so that the holes it holds are seen.
fn freshCall(a: *Writes, args: []const u32) Error!u32 {
    return a.freshCallReading(args, 0);
}

/// `freshCall` of a call the walk stops entering — a recursion, one past
/// the depth cap, one whose arity is not the function's — of the closure
/// `fun`: its answer reads, besides its arguments, all `fun` captures,
/// since the body it does not walk may read any of them (write-sets.md
/// §6.1: a cut yields the top, never less). `fun` is not applied again:
/// it is the call that is not entered.
fn freshUnentered(a: *Writes, fun: u32, args: []const u32) Error!u32 {
    return a.freshCallReading(args, try a.deps(fun));
}

fn freshCallReading(a: *Writes, args: []const u32, extra: u32) Error!u32 {
    var d: u32 = extra;
    for (args) |x| d = try a.depsUnion(d, try a.deps(x));
    if (a.ctx.mode == .key) for (args) |x| try a.noteMu(x);
    if (a.ctx.mode == .view) {
        const fr = try a.mkFresh(d);
        for (args) |x| {
            if (a.termTag(x) != .fun) continue;
            const n = a.funArity(x);
            if (n == 0) continue;
            const xs = try a.arena().alloc(u32, n);
            @memset(xs, fr);
            _ = try a.apply(x, xs, 0);
        }
    }
    return a.mkFresh(d);
}

fn funArity(a: *Writes, t: u32) u32 {
    const kind: FunKind = @fromBackingInt(a.termWord(t, 1));
    const m = a.termWord(t, 2);
    const b = a.bir(m);
    return switch (kind) {
        .top => b.decls[a.termWord(t, 3)].params,
        .ctor => a.ctorArity(a.termWord(t, 3)),
        .lambda => b.subRange(@fromBackingInt(b.instData(@fromBackingInt(a.termWord(t, 4))).lhs)).len(),
        .letdef => blk: {
            const ld = b.extraData(@fromBackingInt(b.instData(@fromBackingInt(a.termWord(t, 4))).lhs), Bir.LetDef);
            break :blk @backingInt(ld.params_end) - @backingInt(ld.params_start);
        },
    };
}

// ---------------------------------------------------------------------------
// Subscriptions and commands (`browser-inline.md` §3–§4)
// ---------------------------------------------------------------------------
//
// Under `Input.effects` the platform's `Sub` and `Cmd` values are terms of
// their own: a set is a tuple headed by the set marker whose parts are its
// declarations, a declaration one headed by the declaration marker —
// `key, start, tag`, then each function a `Sub.map` composed onto the tag —
// and a command one headed by the command marker whose parts are its
// bodies — a cancellation (`Cmd.cancel`, `cancelAll`), which has none, is
// the cancel marker itself among them. A marker is a string literal no
// program can write (its second half is not 0), so no other value is one
// of these.

const Marker = enum(u3) { sub = 0, decl = 1, cmd = 2, work = 3, cancel = 4 };

fn marker(a: *Writes, which: Marker) Error!u32 {
    const i = @backingInt(which);
    if (a.markers[i] == none) {
        const names = [_][]const u8{ "sub", "decl", "cmd", "work", "cancel" };
        a.markers[i] = try a.mkLit(lit_string, try a.internBytes(names[i]), 0xffff_ffff);
    }
    return a.markers[i];
}

fn effectTerm(a: *Writes, which: Marker, parts: []const u32) Error!u32 {
    const all = try a.arena().alloc(u32, parts.len + 1);
    all[0] = try a.marker(which);
    @memcpy(all[1..], parts);
    return a.mkTup(all);
}

/// The parts of an effect term of kind `which`, or null for any other term.
fn effectParts(a: *const Writes, t: u32, which: Marker) ?[]const u32 {
    if (a.termTag(t) != .tup or a.termLen(t) < 2) return null;
    const m = a.markers[@backingInt(which)];
    if (m == none or a.termWord(t, 1) != m) return null;
    const start = a.terms.starts.items[t] + 2;
    return a.terms.words.items[start .. start + a.termLen(t) - 2];
}

/// Whether `t` is an effect term of kind `which`, or alternatives each of
/// which is one; ⊥ is not.
fn allEffect(a: *const Writes, t: u32, which: Marker) bool {
    if (a.effectParts(t, which) != null) return true;
    if (a.termTag(t) != .alt or a.altLen(t) == 0) return false;
    for (0..a.altLen(t)) |i| {
        if (!a.allEffect(a.altItem(t, @intCast(i)).term, which)) return false;
    }
    return true;
}

/// A list of effect terms of kind `which` joined into one, or null when
/// the list is not a literal of them.
fn effectConcat(a: *Writes, list: u32, which: Marker) Error!?u32 {
    // Only `[]` is empty (`.clear`): a list substitution lost, `replaced`
    // with no elements, is unknown (browser-inline.md §4, amended 2026-11-23).
    if (a.termTag(list) == .lst and a.lstElems(list) == 0 and a.termWord(list, 1) == none and
        @as(Edit, @fromBackingInt(a.termWord(list, 2))) == .clear) return try a.effectTerm(which, &.{});
    // `List.map`'s list of commands (`applyRow`): every element's command,
    // its alternatives' bodies joined, and the reads of the list it walked
    // skipped. It has an element at `*`, the callback's command, so a list
    // that summary substitution lost, `replaced` with none, stays unread
    // (browser-inline.md §4, amended 2026-11-23, #2641).
    if (which == .cmd and a.termTag(list) == .lst and a.termWord(list, 1) == none and
        @as(Edit, @fromBackingInt(a.termWord(list, 2))) == .replaced)
    {
        var parts: std.ArrayList(u32) = .empty;
        var mapped = false;
        for (0..a.lstElems(list)) |i| {
            const e = a.lstElem(list, @intCast(i));
            if (e.eps == none and a.termTag(e.term) == .fresh) continue;
            if (e.index != sym_star or !a.allEffect(e.term, .cmd)) return null;
            if (!try a.commandParts(e.term, &parts)) return null;
            mapped = true;
        }
        if (!mapped) return null;
        return try a.effectTerm(which, parts.items);
    }
    if (a.termTag(list) != .lst_lit) return null;
    var parts: std.ArrayList(u32) = .empty;
    var i: u32 = 1;
    while (i < a.termLen(list)) : (i += 1) {
        const item = a.termWord(list, i);
        if (which == .cmd) {
            if (!try a.commandParts(item, &parts)) return null;
            continue;
        }
        const ps = a.effectParts(item, which) orelse return null;
        try parts.appendSlice(a.arena(), ps);
    }
    return try a.effectTerm(which, parts.items);
}

/// The bodies of command term `t` appended to `parts`; false when `t` is
/// not a command. A command chosen when it is made — `Cmd.batch [ if c then
/// x else y ]`, `Cmd.map (if c then x else y) …` — has the bodies of each
/// alternative: the reader asks only whether one may suspend
/// (`write-sets.md`, amended 2026-11-23). A set of subscriptions that is
/// chosen is not one, so only commands are read so.
fn commandParts(a: *Writes, t: u32, parts: *std.ArrayList(u32)) Error!bool {
    if (a.termTag(t) == .alt) {
        for (0..a.altLen(t)) |k| {
            if (!try a.commandParts(a.altItem(t, @intCast(k)).term, parts)) return false;
        }
        return true;
    }
    const ps = a.effectParts(t, .cmd) orelse return false;
    try parts.appendSlice(a.arena(), ps);
    return true;
}

/// A call of one of `Input.effects`' functions, as its term; null for any
/// other call.
fn effectCall(a: *Writes, fx: Effects, m: u32, d: u32, args: []const u32) Error!?u32 {
    if (fx.sub_on.is(m, d) and args.len == 3) return try a.effectTerm(.sub, &.{try a.effectTerm(.decl, args)});
    if (fx.sub_listen.is(m, d) and args.len == 3) return try a.effectTerm(.sub, &.{try a.effectTerm(.work, args)});
    if (fx.cmd_perform.is(m, d) and args.len == 1) return try a.effectTerm(.cmd, args);
    if (fx.cmd_after_render.is(m, d) and args.len == 1) return try a.effectTerm(.cmd, args);
    // A keyed body is the body it runs: its key and policy are the
    // runtime's table's, and a cancellation runs no body (`browser-inline.md`
    // §4, amended 2026-11-23).
    if (fx.cmd_keyed.is(m, d) and args.len == 3) return try a.effectTerm(.cmd, args[2..3]);
    if (fx.cmd_cancel.is(m, d) and args.len == 1) return try a.effectTerm(.cmd, &.{try a.marker(.cancel)});
    if (fx.cmd_map.is(m, d) and args.len == 3) {
        // The segment goes in front of each key path and the tagger onto
        // each body's sends, both when the command runs: its bodies are
        // the command's own.
        var parts: std.ArrayList(u32) = .empty;
        if (!try a.commandParts(args[0], &parts)) return try a.freshCall(args);
        return try a.effectTerm(.cmd, parts.items);
    }
    if (fx.sub_batch.is(m, d) and args.len == 1) return try a.effectConcat(args[0], .sub) orelse try a.freshCall(args);
    if (fx.cmd_batch.is(m, d) and args.len == 1) return try a.effectConcat(args[0], .cmd) orelse try a.freshCall(args);
    if (fx.sub_map.is(m, d) and args.len == 2) {
        // Copied: the term table grows, and moves, as the loop interns.
        const decls = try a.arena().dupe(u32, a.effectParts(args[0], .sub) orelse return try a.freshCall(args));
        const mapped = try a.arena().alloc(u32, decls.len);
        for (decls, mapped) |x, *y| {
            const kind: Marker = if (a.effectParts(x, .work) != null) .work else .decl;
            const ps = try a.arena().dupe(u32, a.effectParts(x, kind) orelse return try a.freshCall(args));
            const more = try a.arena().alloc(u32, ps.len + 1);
            @memcpy(more[0..ps.len], ps);
            more[ps.len] = args[1];
            y.* = try a.effectTerm(kind, more);
        }
        return try a.effectTerm(.sub, mapped);
    }
    return null;
}

/// What a command term is (`browser-inline.md` §4).
/// What the command half of a `model × Cmd msg` value is: `commandIn` on
/// each alternative's second component, every shared subterm visited once.
fn commandOf(a: *Writes, t: u32) Allocator.Error!Command {
    var memo: std.AutoHashMapUnmanaged(u64, Command) = .empty;
    return a.commandIn(t, true, &memo);
}

fn commandIn(a: *Writes, t: u32, pair: bool, memo: *std.AutoHashMapUnmanaged(u64, Command)) Allocator.Error!Command {
    const key = (@as(u64, t) << 1) | @intFromBool(pair);
    if (memo.get(key)) |c| return c;
    const c = try a.commandAt(t, pair, memo);
    try memo.put(a.arena(), key, c);
    return c;
}

fn commandAt(a: *Writes, t: u32, pair: bool, memo: *std.AutoHashMapUnmanaged(u64, Command)) Allocator.Error!Command {
    if (a.termTag(t) == .alt) {
        var out: Command = .{ .class = .none };
        for (0..a.altLen(t)) |i| {
            const c = try a.commandIn(a.altItem(t, @intCast(i)).term, pair, memo);
            switch (c.class) {
                // Any unread alternative makes the command unread, even beside
                // one that suspends (browser-inline.md §4, amended 2026-11-23).
                .unknown => return c,
                .suspends => if (out.class != .suspends) {
                    out = c;
                },
                .runs => if (out.class == .none) {
                    out = c;
                },
                .none => {},
            }
        }
        return out;
    }
    if (pair) {
        if (a.termTag(t) != .tup or a.termLen(t) < 3) return .{ .class = .unknown };
        return a.commandIn(a.termWord(t, 2), false, memo);
    }
    const bodies = try a.arena().dupe(u32, a.effectParts(t, .cmd) orelse return .{ .class = .unknown });
    if (bodies.len == 0) return .{ .class = .none };
    const cancel = a.markers[@backingInt(Marker.cancel)];
    for (bodies) |body| {
        // A cancellation runs, with no body to ask whether it suspends.
        if (body == cancel) continue;
        if (a.termTag(body) != .fun) return .{ .class = .unknown };
        const at = a.funSite(body);
        if (try a.commandBodySuspends(body)) return .{ .class = .suspends, .module = at.m, .inst = at.inst };
    }
    return .{ .class = .runs };
}

/// Where a function term is: its lambda's or `let`'s instruction, or its
/// declaration's first.
fn funSite(a: *const Writes, t: u32) struct { m: u32, inst: u32 } {
    const kind: FunKind = @fromBackingInt(a.termWord(t, 1));
    const m = a.termWord(t, 2);
    return switch (kind) {
        .top => .{ .m = m, .inst = a.bir(m).decls[a.termWord(t, 3)].inst_start.int() },
        .ctor => .{ .m = m, .inst = none },
        .lambda, .letdef => .{ .m = m, .inst = a.termWord(t, 4) },
    };
}

/// Whether calling the function term may suspend, by the checker's answer
/// (`checker-v2.md` §26): `yes`, or `poly` — yes in the body that suspends.
fn funSuspendMode(a: *const Writes, t: u32) Dispatch.Suspend {
    const kind: FunKind = @fromBackingInt(a.termWord(t, 1));
    const m = a.termWord(t, 2);
    const dt = a.dispatchOf(m) orelse return .yes;
    return switch (kind) {
        .top => dt.effectDecl(a.termWord(t, 3)).own,
        .ctor => .no,
        .lambda, .letdef => dt.effectAt(@fromBackingInt(a.termWord(t, 4))).own,
    };
}

/// A skipped core-row argument may be a callback. Unknown function values
/// and alternatives are conservative; the command's sender is synchronous.
fn argumentMaySuspend(a: *const Writes, t: u32, depth: u32) bool {
    if (depth == 0) return true;
    if (a.command_probe) |probe| if (t == probe.sender) return false;
    return switch (a.termTag(t)) {
        .fun => a.funSuspendMode(t) != .no,
        .alt => for (0..a.altLen(t)) |i| {
            if (a.argumentMaySuspend(a.altItem(t, @intCast(i)).term, depth - 1)) break true;
        } else false,
        .same, .fresh, .app => true,
        else => false,
    };
}

const CommandProbe = struct { sender: u32, suspends: bool = false };

/// Resolve a polymorphic command with its real synchronous sender. Reuse the
/// value evaluator so captured callbacks and helper arguments keep their values.
fn commandBodySuspends(a: *Writes, body: u32) Allocator.Error!bool {
    switch (a.funSuspendMode(body)) {
        .no => return false,
        .yes => return true,
        .poly => {},
    }
    const sender = a.mkSame(try a.mintRoot(.eps, 0, true)) catch |err| switch (err) {
        error.WorkCap => return true,
        error.OutOfMemory => return error.OutOfMemory,
    };
    var probe: CommandProbe = .{ .sender = sender };
    const saved_probe = a.command_probe;
    const saved_ctx = a.ctx;
    a.command_probe = &probe;
    a.ctx = .{ .mode = .closed };
    defer {
        a.command_probe = saved_probe;
        a.ctx = saved_ctx;
    }
    _ = a.apply(body, &.{probe.sender}, 0) catch |err| switch (err) {
        error.WorkCap => return true,
        error.OutOfMemory => return error.OutOfMemory,
    };
    return probe.suspends;
}

/// Whether a term is made of literals and constructors alone.
fn isConstantTerm(a: *const Writes, t: u32) bool {
    return switch (a.termTag(t)) {
        .lit => true,
        .con => for (2..a.termLen(t)) |k| {
            if (!a.isConstantTerm(a.termWord(t, k))) break false;
        } else true,
        .tup => for (1..a.termLen(t)) |k| {
            if (!a.isConstantTerm(a.termWord(t, k))) break false;
        } else true,
        else => false,
    };
}

/// A function term, as a lowering emits one: a lambda's or a `let`'s
/// instruction in declaration `d` of module `m`, with the locals of `d`
/// it was made with a value of (its frame at that point); or a top-level
/// function `d`.
pub const FunInfo = struct {
    kind: enum { lambda, top, other },
    m: u32,
    d: u32,
    inst: u32,
    /// The locals, numbered within `d`, the closure's frame holds.
    bound: []const u32,
};

pub fn funInfo(a: *Writes, t: u32) Allocator.Error!FunInfo {
    if (a.termTag(t) != .fun) return .{ .kind = .other, .m = none, .d = none, .inst = none, .bound = &.{} };
    const kind: FunKind = @fromBackingInt(a.termWord(t, 1));
    const m = a.termWord(t, 2);
    const x = a.termWord(t, 3);
    switch (kind) {
        .top => return .{ .kind = .top, .m = m, .d = x, .inst = none, .bound = &.{} },
        .lambda => {
            var bound: std.ArrayList(u32) = .empty;
            for (5..a.termLen(t)) |k| if (a.termWord(t, k) != none) try bound.append(a.arena(), @intCast(k - 5));
            return .{ .kind = .lambda, .m = m, .d = x, .inst = a.termWord(t, 4), .bound = bound.items };
        },
        else => return .{ .kind = .other, .m = m, .d = x, .inst = none, .bound = &.{} },
    }
}

/// The leaf of the key tree a message of constructor `c` reaches, its
/// payload unknown (`browser-inline.md` §3): the key each of whose steps
/// it satisfies — a step naming `c`, or a default step that no sibling
/// naming `c` takes from it — every step on the message itself. `deeper`:
/// the leaf `c` reaches splits again on the payload, which only the
/// handler can tell.
fn leafOf(keys: []const Key, c: u32) union(enum) { key: u32, deeper, none } {
    for (keys, 0..) |k, ki| {
        const ok = for (k.steps, 0..) |s, si| {
            if (s.path != mu_path) break true;
            if (s.ctor != none) {
                if (s.ctor != c) break false;
                continue;
            }
            // A default step: no sibling with the same steps before it
            // names `c` here.
            const named = for (keys) |other| {
                if (other.steps.len <= si) continue;
                if (!samePrefix(other.steps[0..si], k.steps[0..si])) continue;
                if (other.steps[si].path == s.path and other.steps[si].ctor == c) break true;
            } else false;
            if (named) break false;
        } else true;
        if (!ok) continue;
        // Matched on the message; a step past it splits on the payload.
        for (k.steps) |s| if (s.path != mu_path) return .deeper;
        return .{ .key = @intCast(ki) };
    }
    return .none;
}

/// The number of fields of the model's type by `view`'s annotation — its
/// one parameter, a record's fields or 0 for any other type — or null when
/// `view` is not a function of the program's with an annotation
/// (`browser-inline.md` §8.7, amended 2026-12-10). Read only for the count:
/// `model_type` stays `update`'s, which the rest of the pass reads.
fn viewModelFields(a: *Writes, fs: Fields) Allocator.Error!?u32 {
    const vi = fs.view orelse return null;
    const t = a.valueTarget(fs.m, vi) orelse return null;
    const b = a.bir(t.m);
    const ann = b.decls[t.d].annotation.unwrap() orelse return null;
    if (b.instTag(ann) != .type_fn) return null;
    const ps = b.extraSlice(b.subRange(@fromBackingInt(b.instData(ann).lhs)), Inst.Index);
    if (ps.len != 1) return null;
    const saved = a.model_type;
    defer a.model_type = saved;
    a.model_type = .{ .m = t.m, .inst = ps[0].int(), .env = &.{} };
    return if (try a.fieldsAt(rho_path)) |model_fields| @intCast(model_fields.len) else 0;
}

/// Whether `init`, a lambda of `⊤` written in the program record, makes
/// its model — the first of the pair for a program with commands — with a
/// call of a `Basics` function whose annotation answers `number` (`a + b`,
/// `negate n`, `max a b`), after any `let`s: the model is a number, one
/// value (`browser-inline.md` §8.7, amended 2026-12-10). Read from the
/// source, as the annotations are.
fn initNumber(a: *Writes, fs: Fields, kind: ProgramKind) bool {
    const b = a.bir(fs.m);
    var at = a.unitLambdaBody(fs.m, fs.init orelse return false) orelse return false;
    while (b.instTag(at) == .let) at = @fromBackingInt(b.instData(at).rhs);
    if (kind.commands()) {
        if (b.instTag(at) != .tuple) return false;
        const parts = b.extraSlice(Bir.inlineRange(b.instData(at)), Inst.Index);
        if (parts.len != 2) return false;
        at = parts[0];
    }
    if (b.instTag(at) != .call) return false;
    const target = a.valueTarget(fs.m, @fromBackingInt(b.instData(at).lhs)) orelse return false;
    if (a.in.packages[target.m] != .core or !std.mem.eql(u8, a.in.module_names[target.m], "Basics")) return false;
    const tb = a.bir(target.m);
    const ann = tb.decls[target.d].annotation.unwrap() orelse return false;
    if (tb.instTag(ann) != .type_fn) return false;
    const result: Inst.Index = @fromBackingInt(tb.instData(ann).rhs);
    if (tb.instTag(result) != .type_var) return false;
    return std.mem.eql(u8, a.in.interner.slice(tb.symbol(@fromBackingInt(tb.instData(result).lhs))), "number");
}

fn samePrefix(x: []const KeyStep, y: []const KeyStep) bool {
    if (x.len != y.len) return false;
    for (x, y) |p, q| if (p.path != q.path or p.ctor != q.ctor) return false;
    return true;
}

/// What a program's subscription value is (`browser-inline.md` §3).
fn readSubscriptions(a: *Writes, result: u32, keys: []const Key) Error!Subscriptions {
    if (result == none) return .{ .class = .unknown };
    for (a.deps_t.get(try a.deps(result))) |p| if (a.rootOf(p) == rho_path) return .{ .class = .model };
    // Copied: the term table grows, and moves, as the taggers are applied.
    const decls = try a.arena().dupe(u32, a.effectParts(result, .sub) orelse return .{ .class = .unknown });
    const out = try a.arena().alloc(Declaration, decls.len);
    const payload = try a.mkSame(mu_path);
    // The first declaration whose taggers are not proven total.
    var effect: u32 = none;
    for (decls, out, 0..) |x, *o, i| {
        const waits = a.effectParts(x, .work) != null;
        const ps = try a.arena().dupe(u32, a.effectParts(x, if (waits) .work else .decl) orelse return .{ .class = .unknown });
        if (ps.len < 3) return .{ .class = .unknown };
        if (!a.isConstantTerm(ps[0]) or a.termTag(ps[1]) != .fun) return .{ .class = .unknown };
        const at = a.funSite(ps[1]);
        o.* = .{ .key = ps[0], .first = @intCast(i), .start = ps[1], .module = at.m, .inst = at.inst, .waits = waits };
        for (out[0..i], 0..) |before, j| if (before.key == ps[0]) {
            o.first = @intCast(j);
            break;
        };
        // The tagger, and each function a `map` composed onto it, applied
        // to the value the start sends.
        var v = a.apply(ps[2], &.{payload}, 0) catch |err| switch (err) {
            error.WorkCap => return .{ .class = .unknown },
            else => |e| return e,
        };
        for (ps[3..]) |f| v = a.apply(f, &.{v}, 0) catch |err| switch (err) {
            error.WorkCap => return .{ .class = .unknown },
            else => |e| return e,
        };
        if (a.termTag(v) != .con) return .{ .class = .no_key, .bad = @intCast(i), .decls = out[0 .. i + 1] };
        const c = a.termWord(v, 1);
        o.ctor = c;
        switch (leafOf(keys, c)) {
            .key => |ki| {
                o.key_index = ki;
                const ks = keys[ki].steps;
                o.whole = ks.len == 0 or ks[ks.len - 1].ctor == none;
            },
            // The key tree splits the message again on the value itself:
            // which key it is is known only when the value is, so it goes
            // through the dispatcher as the message (`browser-inline.md`
            // §10.3).
            .deeper => o.message = true,
            .none => {},
        }
        const fields = try a.arena().alloc(u32, a.termLen(v) - 2);
        for (fields, 2..) |*fld, k| fld.* = if (a.termWord(v, k) == payload) field_payload else a.termWord(v, k);
        o.fields = fields;
        for (fields) |fld| if (fld != field_payload) return .{ .class = .limit, .bad = @intCast(i), .decls = out[0 .. i + 1] };
        if (o.key_index == none and !o.message) return .{ .class = .no_key, .bad = @intCast(i), .decls = out[0 .. i + 1] };
        // A direct send calls no tagger: only one proven to terminate,
        // throw nothing and have no effect may be left out (#644); a write
        // in place it makes may be left out too, as it is not seen (#3468).
        // Not `mayHaveEffect`'s answer, which the markup lowering asks of a
        // value it evaluates in one binding function or more (#3467): that
        // one takes a value that may not end, and a tagger never called
        // would drop the hang, as an argument no binding evaluates would
        // (`argsOnce`). Every declaration is still read, so a later one's
        // refusal stands.
        if (effect == none) {
            const proven = for (ps[2..]) |f| {
                if (!try a.funTotal(f)) break false;
            } else true;
            if (!proven) effect = @intCast(i);
        }
    }
    if (effect != none) return .{ .class = .effect, .bad = effect, .decls = out };
    return .{ .class = .set, .decls = out };
}

/// Whether applying function term `fun` to its arguments is proven total:
/// it terminates, throws nothing and has no effect once they are evaluated
/// (`transparent-effects-proposal.md` §14.9), but for the writes in place
/// it may make: the direct send leaves the call out, and a write left out
/// is not seen. A constructor is; a declaration is when the checker proved
/// it total or its body is proven (`declProven`); a lambda or a local
/// function is when its body is (`bodyTotal`). Anything else is not proven.
fn funTotal(a: *Writes, fun: u32) Allocator.Error!bool {
    if (a.termTag(fun) != .fun) return false;
    const kind: FunKind = @fromBackingInt(a.termWord(fun, 1));
    const m = a.termWord(fun, 2);
    const d = a.termWord(fun, 3);
    var decls: DeclProofs = .{};
    defer decls.states.deinit(a.gpa);
    switch (kind) {
        .ctor => return true,
        .top => return a.declProven(m, d, &decls),
        .lambda, .letdef => {
            const b = a.bir(m);
            if (d >= b.decls.len) return false;
            // One state per local of the declaration: every function the
            // walk reaches by a local is one of its `let`s.
            const locals = try a.gpa.alloc(LocalProof, b.declLocals(b.decls[d]).len);
            defer a.gpa.free(locals);
            @memset(locals, .unseen);
            const inst: Inst.Index = @fromBackingInt(a.termWord(fun, 4));
            // A local function is walked as a call of it is (`localTotal`),
            // so a body that calls itself is no proof.
            if (kind == .letdef) return a.localTotal(m, d, inst, locals, &decls);
            return a.bodyTotal(m, d, @fromBackingInt(b.instData(inst).rhs), locals, &decls);
        },
    }
}

/// Per local of a declaration that names a local function: whether its
/// body is proven total, or `busy` while it is being walked.
const LocalProof = enum { unseen, busy, yes, no };

/// The declarations whose bodies one proof walks (`declProven`): per
/// `(module << 32) | decl`, its state as `LocalProof`'s, and how many are
/// being walked now, one inside another.
const DeclProofs = struct {
    states: std.AutoHashMapUnmanaged(u64, LocalProof) = .empty,
    depth: u32 = 0,

    /// How many declaration bodies a proof walks one inside another: the
    /// walk recurses once per level, and one past this is no proof. A
    /// resource limit, far beyond a tagger's helpers.
    const max_depth = 256;
};

/// The checker's totality bit of declaration `d` of module `m`
/// (`Dispatch.EffectDecl.total`); false for a module it did not check.
fn declTotal(a: *const Writes, m: u32, d: u32) bool {
    const dispatch = a.dispatchOf(m) orelse return false;
    return dispatch.effectDecl(d).total;
}

/// Whether calling declaration `d` of module `m` is proven total but for
/// the writes in place it makes: the checker proved it total
/// (`declTotal`), or it is a `foreign pure`, or a function whose body
/// `bodyTotal` proves. The checker's walk calls a declaration that writes
/// in place not total (`Dispatch.writesInPlace`, and core's writers by
/// name, `Totality.isCoreWriter`), for it asks whether a call may run ahead
/// of its branch or twice. The direct send asks whether leaving the call
/// out can be seen, which a write the ownership checker accepts is not
/// (#3514): so a declaration tagger that updates a record it made, and a
/// call of core's `List.push`, are proven here as a lambda's are. Core's
/// writers are `Js.pure` bodies, `foreign pure` rows or calls of them, as
/// the checker would prove them but for the writer rule; one that calls a
/// function it is given (`List.update`, `Dict.update`, a `sortBy`) is
/// not proven. A declaration on a cycle of calls is no proof, as a
/// recursive declaration is none to the checker.
fn declProven(a: *Writes, m: u32, d: u32, decls: *DeclProofs) Allocator.Error!bool {
    if (a.declTotal(m, d)) return true;
    if (m >= a.in.birs.len) return false;
    const b = a.bir(m);
    if (d >= b.decls.len) return false;
    const decl = b.decls[d];
    // A `foreign pure` is total to the checker (`Totality.run`), a writer
    // among them too but for the writer rule.
    if (decl.kind == .foreign_value) return decl.rung == .pure;
    if (decl.kind != .value) return false;
    var body = decl.body.unwrap() orelse return false;
    // `f = λx → …` is that function. A declaration with no parameters
    // whose value is no lambda is called through what it evaluates to,
    // code this walk does not see.
    if (decl.params == 0) {
        if (b.instTag(body) != .lambda) return false;
        body = @fromBackingInt(b.instData(body).rhs);
    }
    const key = (@as(u64, m) << 32) | d;
    if (decls.states.get(key)) |state| return state == .yes;
    if (decls.depth == DeclProofs.max_depth) return false;
    try decls.states.put(a.gpa, key, .busy);
    decls.depth += 1;
    defer decls.depth -= 1;
    const locals = try a.gpa.alloc(LocalProof, b.declLocals(decl).len);
    defer a.gpa.free(locals);
    @memset(locals, .unseen);
    const proven = try a.bodyTotal(m, d, body, locals, decls);
    try decls.states.put(a.gpa, key, if (proven) .yes else .no);
    return proven;
}

/// Whether calling the local function that `let_def` instruction `def`
/// of declaration `d` defines is proven total: its body is, and no call
/// on the way reaches it again — a recursive local function, or one of a
/// cycle, is no proof, as a recursive declaration is none to the checker.
fn localTotal(a: *Writes, m: u32, d: u32, def: Inst.Index, locals: []LocalProof, decls: *DeclProofs) Allocator.Error!bool {
    const b = a.bir(m);
    const li = b.extraData(@fromBackingInt(b.instData(def).lhs), Bir.LetDef).local;
    if (li >= locals.len) return false;
    switch (locals[li]) {
        .unseen => {},
        .yes => return true,
        .busy, .no => return false,
    }
    locals[li] = .busy;
    const proven = try a.bodyTotal(m, d, @fromBackingInt(b.instData(def).rhs), locals, decls);
    locals[li] = if (proven) .yes else .no;
    return proven;
}

/// Whether evaluating `body`, of declaration `d` of module `m`, is proven
/// total: a conservative subset of what the checker's walk of a
/// declaration's body proves (`check/Totality.zig`). Every call is of a
/// constructor, of a declaration proven total but for its writes in place
/// (`declProven`) or of a local function whose body is proven total
/// (`localTotal`); every method call's callee is a primitive comparison of
/// numbers, characters or by `===`, or a declaration proven as a call's;
/// and every declaration read is proven total by the checker, a function's
/// reference too. A list `++` and a record update are taken
/// (`Dispatch.writesInPlace`, where the checker's walk says "not total"):
/// they end, throw nothing, and leaving one out is not seen, which is all
/// the direct send needs of a tagger it does not call. A function the body
/// makes is not run by making it. False is no proof.
fn bodyTotal(a: *Writes, m: u32, d: u32, body: Inst.Index, locals: []LocalProof, decls: *DeclProofs) Allocator.Error!bool {
    const b = a.bir(m);
    const dispatch = a.dispatchOf(m) orelse return false;
    if (d >= b.decls.len) return false;
    var stack: std.ArrayList(Inst.Index) = .empty;
    defer stack.deinit(a.gpa);
    var ops: std.ArrayList(Inst.Index) = .empty;
    defer ops.deinit(a.gpa);
    try stack.append(a.gpa, body);
    while (stack.pop()) |at| {
        // A list `++` or a record update outside core (`Dispatch.writesInPlace`,
        // the instructions for which the checker's walk, `Totality.run`,
        // says "not total"). The two walks ask different questions on
        // purpose. Totality asks whether a call may be run ahead of its
        // branch or again, and a write in place may not. The direct send
        // asks whether leaving the call out can be seen: a write the
        // ownership checker accepts edits a value nothing else holds, so a
        // write left out is not seen. It terminates and throws nothing, so
        // only its operands are asked (#3468; `browser-inline.md` §3,
        // amended 2026-12-31).
        if (dispatch.writesInPlace(b, a.in.packages[m], at)) {
            if (b.instTag(at) == .call) {
                try stack.appendSlice(a.gpa, b.extraSlice(b.subRange(@fromBackingInt(b.instData(at).rhs)), Inst.Index));
                continue;
            }
        }
        const data = b.instData(at);
        switch (b.instTag(at)) {
            .lambda => continue,
            .let_def => {
                const def = b.extraData(@fromBackingInt(data.lhs), Bir.LetDef);
                if (def.params_start != def.params_end) continue;
            },
            .markup => return false,
            .call => {
                const callee: Inst.Index = @fromBackingInt(data.lhs);
                switch (b.instTag(callee)) {
                    .ctor, .ext_ctor => {},
                    .top, .ext_value => {
                        const t = a.valueTarget(m, callee) orelse return false;
                        if (!try a.declProven(t.m, t.d, decls)) return false;
                    },
                    // A local function a `let` defines: proven by its body.
                    // A parameter, a pattern's variable or a `let` constant
                    // holding a function is code this walk cannot see.
                    .local => {
                        const ls = b.declLocals(b.decls[d]);
                        const li = b.instData(callee).lhs;
                        if (li >= ls.len or ls[li].kind != .let or b.instTag(ls[li].inst) != .let_def) return false;
                        const def = b.extraData(@fromBackingInt(b.instData(ls[li].inst).lhs), Bir.LetDef);
                        if (def.params_start == def.params_end) return false;
                        if (!try a.localTotal(m, d, ls[li].inst, locals, decls)) return false;
                    },
                    else => return false,
                }
                try stack.appendSlice(a.gpa, b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index));
                continue;
            },
            .method_call, .type_dispatch => {
                const proven = switch (dispatch.calleeOf(at) orelse return false) {
                    .primitive => |p| switch (p) {
                        .strict_eq, .num_compare, .char_compare => true,
                        else => false,
                    },
                    .top => |t| try a.declProven(m, t.decl.int(), decls),
                    .ext => |t| blk: {
                        const m2 = t.module.int();
                        if (m2 >= a.in.provenance.len) break :blk false;
                        const vd = a.in.provenance[m2].valueDecl(@backingInt(t.value)) orelse break :blk false;
                        break :blk try a.declProven(m2, vd.int(), decls);
                    },
                    else => false,
                };
                if (!proven) return false;
            },
            .top, .ext_value => {
                const t = a.valueTarget(m, at) orelse return false;
                if (!a.declTotal(t.m, t.d)) return false;
            },
            else => {},
        }
        ops.clearRetainingCapacity();
        try Bir.operands(b, a.gpa, at, &ops);
        try stack.appendSlice(a.gpa, ops.items);
    }
    return true;
}

/// An application's subscription set (`browser-inline.md` §10.3): `sub`'s
/// declarations, then those of the platform's `Navigation.onUrlRequest`
/// and `Navigation.hookUrlChange` applied to the record's fields
/// `onUrlRequest` and `onUrlChange`, read as any declaration is. The hook
/// has a key of its own: a program's own `Navigation.onUrlChange` shares
/// no listener, and no `Url`, with it (`boundary.md` §9.4.8, amended
/// 2026-12-28). Null-valued (`none`) when a part is
/// not a set, which `readSubscriptions` refuses as unknown.
fn applicationSubscriptions(a: *Writes, frame: *Frame, fs: Fields, sub: u32) Error!u32 {
    const nav = a.moduleNamed(.platform, "Browser.Navigation") orelse return none;
    var parts: std.ArrayList(u32) = .empty;
    try parts.appendSlice(a.arena(), a.effectParts(sub, .sub) orelse return none);
    const fields = [_]struct { name: []const u8, inst: ?Inst.Index }{
        .{ .name = "onUrlRequest", .inst = fs.on_url_request },
        .{ .name = "hookUrlChange", .inst = fs.on_url_change },
    };
    for (fields) |field| {
        const inst = field.inst orelse return none;
        const d = for (a.bir(nav).decls, 0..) |decl, di| {
            if (decl.kind == .value and std.mem.eql(u8, a.declName(nav, @intCast(di)), field.name)) break @as(u32, @intCast(di));
        } else return none;
        const tag = try a.eval(frame, inst, 0);
        const declared = try a.callTop(nav, d, &.{tag}, fs.m, inst, 0);
        // Copied at once: the term table grows, and moves, as it interns.
        try parts.appendSlice(a.arena(), a.effectParts(declared, .sub) orelse return none);
    }
    return a.effectTerm(.sub, parts.items);
}

/// A call of the top-level `(m, d)`: a core row, `Fresh` for a `foreign` or
/// a platform function without one, the body inlined in `view` for the
/// program's own functions, and otherwise its summary instantiated.
/// Exact integer operations while reading a static effect description.
/// Outside the double's exact integer range the ordinary conservative
/// summary applies. No host code is evaluated to recover a constant key.
fn effectInteger(a: *Writes, t: u32) ?i64 {
    if (a.termTag(t) != .lit or a.termWord(t, 1) != lit_int) return null;
    const bits = @as(u64, a.termWord(t, 2)) | (@as(u64, a.termWord(t, 3)) << 32);
    const n: i64 = @bitCast(bits);
    return if (n >= -9007199254740991 and n <= 9007199254740991) n else null;
}

fn effectIntegerCall(a: *Writes, name: []const u8, args: []const u32) Error!?u32 {
    if (args.len != 2) return null;
    const x = a.effectInteger(args[0]) orelse return null;
    const y = a.effectInteger(args[1]) orelse return null;
    if (std.mem.eql(u8, name, "max")) return if (x > y) args[0] else args[1];
    if (std.mem.eql(u8, name, "min")) return if (x < y) args[0] else args[1];
    const yes: ?bool = if (std.mem.eql(u8, name, "gt")) x > y else if (std.mem.eql(u8, name, "ge")) x >= y else if (std.mem.eql(u8, name, "lt")) x < y else if (std.mem.eql(u8, name, "le")) x <= y else null;
    if (yes) |v| return try a.mkCon(if (v) a.ctor_true else a.ctor_false, &.{});
    // `//` as `Basics.idiv` answers it: truncated towards zero, 0 for a zero
    // divisor. `Duration`'s constructors divide before they multiply (#1992).
    if (std.mem.eql(u8, name, "idiv")) {
        const q: i64 = if (y == 0) 0 else @divTrunc(x, y);
        const bits: u64 = @bitCast(q);
        return try a.mkLit(lit_int, @truncate(bits), @truncate(bits >> 32));
    }
    const calculated: i128 = if (std.mem.eql(u8, name, "add")) @as(i128, x) + y else if (std.mem.eql(u8, name, "sub")) @as(i128, x) - y else if (std.mem.eql(u8, name, "mul")) @as(i128, x) * y else return null;
    if (calculated < -9007199254740991 or calculated > 9007199254740991) return null;
    const bits: u64 = @bitCast(@as(i64, @intCast(calculated)));
    return try a.mkLit(lit_int, @truncate(bits), @truncate(bits >> 32));
}

fn callTop(a: *Writes, m: u32, d: u32, args: []const u32, site_m: u32, site: Inst.Index, g: u32) Error!u32 {
    const decl = a.bir(m).decls[d];
    // A call the view walk does not enter — a core row, a platform's or a
    // `foreign` function, another package's summary — is an effect whose
    // reads are its arguments' (`countCall`). One it enters counts the
    // effects of the body it walks.
    const entered = a.entersTop(m, d, args.len);
    if (!entered) try a.countCall(site_m, site, args);
    // `&&` and `||`: whether the right operand runs is the left one's
    // choice (`countChoice`).
    if (a.ctx.mode == .view and args.len == 2 and a.in.packages[m] == .core and std.mem.eql(u8, a.in.module_names[m], "Basics") and
        a.isOwn(site_m) and site.int() < a.bir(site_m).insts.len)
    {
        const name = a.declName(m, d);
        if (std.mem.eql(u8, name, "and") or std.mem.eql(u8, name, "or")) try a.countChoice(site_m, site, args[0]);
    }
    if (a.in.effects != null and a.ctx.mode == .closed and a.in.packages[m] == .core and std.mem.eql(u8, a.in.module_names[m], "Basics")) {
        if (try a.effectIntegerCall(a.declName(m, d), args)) |constant| return constant;
    }
    if (a.command_probe) |probe| {
        const dispatch = a.dispatchOf(m);
        const own = if (dispatch) |dt| dt.effectDecl(d).own else .yes;
        if (own == .yes) probe.suspends = true;
        if (own == .poly) {
            // Only these rows apply every callback, including alternatives.
            // Other write summaries can skip calls, so cannot prove that a
            // command body is synchronous.
            const row = if (a.in.packages[m] == .core) Core.row(a.in.module_names[m], a.declName(m, d)) else null;
            if (row) |r| {
                switch (r) {
                    .map, .update, .indexed_map, .filter_map, .log_scope => {},
                    else => for (args) |arg| {
                        if (a.argumentMaySuspend(arg, 64)) probe.suspends = true;
                    },
                }
            } else if (decl.kind == .foreign_value) {
                probe.suspends = true;
            } else if (decl.params > 0) return a.direct(m, d, args, g);
        }
    }
    if (a.in.effects) |fx| if (try a.effectCall(fx, m, d, args)) |t| return t;
    if (!a.isOwn(m)) {
        // The rows are core's: a platform module of the same name is not `List`.
        if (a.in.packages[m] == .core) if (Core.row(a.in.module_names[m], a.declName(m, d))) |r| {
            // Markup a `List` function's callback builds is a list's element.
            const in_list = a.ctx.mode == .view and std.mem.eql(u8, a.in.module_names[m], "List");
            if (in_list) a.ctx.in_list += 1;
            defer if (in_list) {
                a.ctx.in_list -= 1;
            };
            return a.applyRow(r, site_m, site, args, g);
        };
        if (a.in.packages[m] == .platform) {
            if (a.ctx.mode == .view and args.len == 2 and std.mem.eql(u8, a.in.module_names[m], "Html") and
                std.mem.eql(u8, a.declName(m, d), "map") and !a.ctorShape(args[1]))
            {
                const at: MapSite = if (a.isOwn(site_m) and site.int() < a.bir(site_m).insts.len)
                    .{ .module = site_m, .token = a.bir(site_m).insts.items(.main_token)[site.int()] }
                else
                    .{ .module = none, .token = 0 };
                try a.map_sites.append(a.gpa, at);
            }
            if (a.ctx.mode == .view and args.len == 2 and std.mem.eql(u8, a.in.module_names[m], "Html") and
                std.mem.eql(u8, a.declName(m, d), "map") and a.termTag(args[1]) == .fun and
                @as(FunKind, @fromBackingInt(a.termWord(args[1], 1))) == .ctor)
            {
                try a.touch();
                try a.map_ctor_acc.append(a.gpa, .{ a.ctx.call_path, a.termWord(args[1], 3) });
            }
            // While the subscription set is read (`Input.effects`), a platform
            // function is walked as the program's own are: what a layer's
            // `Push.onPush` declares is read through it (`browser-inline.md` §3).
            if (!a.walk_platform) return a.opaqueCall(args, m, site_m, site);
        }
    }
    if (decl.kind == .foreign_value or !decl.kind.isValue()) return a.opaqueCall(args, m, site_m, site);
    if (decl.params == 0) return a.apply(try a.topValue(m, d, g), args, g);
    if (args.len != decl.params) return a.opaqueCall(args, m, site_m, site);
    // A static subscription's constructor is read with its actual
    // captures, not a summary that has already forgotten their literals.
    // Duration is pure beni code; its constructors/clamps are read the
    // same way, and its numerical operations above retain exact literals.
    if (a.in.effects != null and a.ctx.mode == .closed and a.walk_platform and
        (a.in.packages[m] != .core or std.mem.eql(u8, a.in.module_names[m], "Duration")))
        return a.direct(m, d, args, g);
    if (a.ctx.mode == .view and a.isOwn(m)) return a.direct(m, d, args, g);
    // A function of the program handed a command — `updateWith toModel
    // toMsg ( sub, cmd )`, which maps `cmd` — is walked with its arguments,
    // as `update` is: its summary, made before any call, holds the command
    // it builds from a parameter as `Fresh`, which the command reader cannot
    // read (write-sets.md, amended 2026-12-11).
    // A recursive call of one walked so keeps the summary, whose fixpoint
    // holds the command it is handed (`direct` would make it `Fresh`).
    if (a.in.effects != null and a.isOwn(m) and std.mem.indexOfScalar(u64, a.active.items, directKey(m, d)) == null) {
        for (args) |x| if (a.holdsCommand(x, 4)) return a.direct(m, d, args, g);
    }
    const s = try a.summary(m, d);
    return a.instantiate(s, a.fnId(m, d), args, g);
}

/// Whether term `t` is a command, or holds one in a tuple's component or
/// an alternative, `depth` levels down at most.
fn holdsCommand(a: *Writes, t: u32, depth: u32) bool {
    if (depth == 0) return false;
    // An effect term is a tuple headed by its marker (`effectTerm`), so it
    // is asked first; any other tuple's components are its words `1 ..
    // termLen` (word 0 is the tag), the first included: `( cmd, model )`
    // holds a command.
    if (a.effectParts(t, .cmd) != null) return true;
    return switch (a.termTag(t)) {
        .tup => for (1..a.termLen(t)) |i| {
            if (a.holdsCommand(a.termWord(t, @intCast(i)), depth - 1)) break true;
        } else false,
        .alt => for (0..a.altLen(t)) |i| {
            if (a.holdsCommand(a.altItem(t, @intCast(i)).term, depth - 1)) break true;
        } else false,
        else => false,
    };
}

/// Opaque impure host results vary independently of model writes.
fn opaqueCall(a: *Writes, args: []const u32, m: u32, site_m: u32, site: Inst.Index) Error!u32 {
    const result = try a.freshCall(args);
    if (a.ctx.mode != .view or std.mem.eql(u8, a.in.module_names[m], "Debug")) return result;
    const dispatch = a.dispatchOf(site_m) orelse {
        // Checked app call sites must have a dispatch table. Missing host
        // metadata is conservatively volatile, never assumed pure.
        std.debug.assert(!a.isOwn(site_m));
        const host = try a.mkPath(none, .omega, 0, 0);
        return a.withReadControl(result, try a.depsOfPath(host));
    };
    const effects = dispatch.effectAt(site);
    if (!effects.impure and effects.own == .no) return result;
    const host = try a.mkPath(none, .omega, 0, 0);
    return a.withReadControl(result, try a.depsOfPath(host));
}

/// Apply a function value (§4.2's reductions).
fn apply(a: *Writes, fun: u32, args: []const u32, g: u32) Error!u32 {
    if (a.command_probe) |probe| if (fun == probe.sender) return a.mkLit(lit_unit, 0, 0);
    switch (a.termTag(fun)) {
        .fun => {
            const kind: FunKind = @fromBackingInt(a.termWord(fun, 1));
            const m = a.termWord(fun, 2);
            const x = a.termWord(fun, 3);
            switch (kind) {
                .top => return a.callTop(m, x, args, m, @fromBackingInt(0), g),
                .ctor => {
                    if (args.len != a.ctorArity(x)) return a.freshCall(args);
                    return a.mkCon(x, args);
                },
                .lambda, .letdef => return a.applyClosure(fun, args, g),
            }
        },
        .alt => {
            var items: std.ArrayList(AltItem) = .empty;
            defer items.deinit(a.gpa);
            // Each alternative may walk the same function again: under its
            // own signature (`loop_sig`), as a `case` on an `Alt`'s arms.
            const loop = a.alt_loops;
            a.alt_loops += 1;
            const saved_sig = a.loop_sig;
            defer a.loop_sig = saved_sig;
            for (0..a.altLen(fun)) |i| {
                const it = a.altItem(fun, @intCast(i));
                const g2 = (try a.gammaJoin(g, it.gamma)) orelse continue;
                const code: [4]u32 = if (a.termTag(it.term) == .fun) .{ a.termWord(it.term, 1), a.termWord(it.term, 2), a.termWord(it.term, 3), a.termWord(it.term, 4) } else .{ none, none, none, it.term };
                a.loop_sig = std.hash.Wyhash.hash(saved_sig, std.mem.asBytes(&[5]u32{ loop, code[0], code[1], code[2], code[3] }));
                try items.append(a.gpa, .{ .gamma = it.gamma, .term = try a.apply(it.term, args, g2) });
                a.loop_sig = saved_sig;
            }
            return a.mkAlt(a.termWord(fun, 1), a.termWord(fun, 2) == 1, a.termWord(fun, 3), items.items);
        },
        .same => {
            const p = a.termWord(fun, 1);
            const r = a.rootOf(p);
            if (a.pathKind(r) == .pi) {
                if (a.command_probe) |probe| probe.suspends = true;
                return a.mkApp(fun, args);
            }
            // A function the message carries, in field `i` of constructor
            // `C`: each function the program puts there, applied, one
            // alternative each (write-sets.md §4.2, amended 2026-12-11).
            if (a.pathKind(r) == .mu and a.pathKind(p) == .ctor) {
                if (try a.carriedFunctions(a.pathA(p), a.pathB(p))) |funs| {
                    if (a.ctx.mode == .key) try a.noteMu(fun);
                    var items: std.ArrayList(AltItem) = .empty;
                    defer items.deinit(a.gpa);
                    for (funs) |x| try items.append(a.gpa, .{ .gamma = 0, .term = try a.apply(x, args, g) });
                    if (items.items.len == 1) return items.items[0].term;
                    return a.mkAlt(none, false, none, items.items);
                }
            }
        },
        else => {},
    }
    if (a.command_probe) |probe| probe.suspends = true;
    var all = try a.arena().alloc(u32, args.len + 1);
    all[0] = fun;
    @memcpy(all[1..], args);
    return a.freshCall(all);
}

/// The functions the program puts in field `field` of constructor `c`, each
/// a `Fun` closed over nothing — what it closes over is `Fresh` of nothing
/// where its body reads it — or null when the program puts there anything
/// else, or uses `c` other than applied to all its fields
/// (write-sets.md §4.2, amended 2026-12-11). Every place a value of `c` is
/// made is in the program's own modules, since only they can name `c`;
/// none is if `c` is not the program's.
fn carriedFunctions(a: *Writes, c: u32, field: u32) Error!?[]const u32 {
    const key = (@as(u64, c) << 32) | field;
    if (a.carried.get(key)) |known| return known;
    const found = try a.findCarried(c, field);
    try a.carried.put(a.gpa, key, found);
    return found;
}

fn findCarried(a: *Writes, c: u32, field: u32) Error!?[]const u32 {
    if (!a.isOwn(a.ctor_module[c]) or field >= a.ctorArity(c)) return null;
    var out: std.ArrayList(u32) = .empty;
    defer out.deinit(a.gpa);
    const n = a.in.graph.count();
    for (0..n) |mi| {
        const m: u32 = @intCast(mi);
        if (!a.isOwn(m)) continue;
        const b = a.bir(m);
        const tags = b.insts.items(.tag);
        // Every naming of `c` must be the callee of a call of all its
        // fields: one handed on as a function, a constructor of a value
        // nothing here sees.
        var named: usize = 0;
        var applied: usize = 0;
        // A pattern names its constructor too, and makes no value.
        var patterns: usize = 0;
        for (tags, 0..) |tag, ii| {
            const inst: Inst.Index = @fromBackingInt(@intCast(ii));
            switch (tag) {
                .ctor, .ext_ctor => if (a.ctorTarget(m, inst) == c) {
                    named += 1;
                },
                .pat_ctor => if (a.ctorTarget(m, @fromBackingInt(b.instData(inst).lhs)) == c) {
                    patterns += 1;
                },
                .call => {
                    const data = b.instData(inst);
                    const callee: Inst.Index = @fromBackingInt(data.lhs);
                    if (a.ctorTarget(m, callee) != c) continue;
                    const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
                    if (args.len != a.ctorArity(c)) return null;
                    applied += 1;
                    const arg = args[field];
                    switch (b.instTag(arg)) {
                        .lambda => {
                            const d = a.declAt(m, arg) orelse return null;
                            try out.append(a.gpa, try a.mkFun(.lambda, m, d, arg.int(), &.{}));
                        },
                        .top, .ext_value => {
                            const t = a.valueTarget(m, arg) orelse return null;
                            const decl = a.bir(t.m).decls[t.d];
                            if (decl.params == 0 or (decl.kind != .value and decl.kind != .foreign_value)) return null;
                            try out.append(a.gpa, try a.mkFun(.top, t.m, t.d, none, &.{}));
                        },
                        else => return null,
                    }
                },
                else => {},
            }
        }
        if (named != applied + patterns) return null;
    }
    if (out.items.len == 0) return null;
    return try a.arena().dupe(u32, out.items);
}

/// The declaration of module `m` whose instructions hold `inst`.
fn declAt(a: *const Writes, m: u32, inst: Inst.Index) ?u32 {
    const b = a.bir(m);
    for (b.decls, 0..) |d, i| {
        if (inst.int() >= d.inst_start.int() and inst.int() < d.inst_end.int()) return @intCast(i);
    }
    return null;
}

fn applyClosure(a: *Writes, fun: u32, args: []const u32, g: u32) Error!u32 {
    if (a.command_probe) |probe| if (a.funSuspendMode(fun) == .yes) {
        probe.suspends = true;
    };
    const kind: FunKind = @fromBackingInt(a.termWord(fun, 1));
    const m = a.termWord(fun, 2);
    const d = a.termWord(fun, 3);
    const inst: Inst.Index = @fromBackingInt(a.termWord(fun, 4));
    const b = a.bir(m);
    const key: u64 = (@as(u64, m) << 32) | inst.int();
    try a.noteActive(key);
    a.noteDepth();
    if (std.mem.indexOfScalar(u64, a.active.items, key) != null or a.inst_depth >= cap_inst_depth) {
        if (a.command_probe) |probe| probe.suspends = true;
        // A call the walk does not enter again: its effects' reads are its
        // arguments', as `callTop`'s for a call it does not enter.
        try a.countUnentered(m, @fromBackingInt(b.instData(inst).rhs), args);
        try a.countUnentered(m, @fromBackingInt(b.instData(inst).rhs), &.{fun});
        if (a.inst_depth >= cap_inst_depth) a.ctx.caps.d = true else try a.noteRecursive(key);
        return a.freshUnentered(fun, args);
    }
    try a.active.append(a.gpa, key);
    defer _ = a.active.pop();
    try a.holders.append(a.gpa, key);
    defer _ = a.holders.pop();
    a.inst_depth += 1;
    defer a.inst_depth -= 1;
    var f = try a.newFrame(m, d, 0);
    const n_env = a.termLen(fun) - 5;
    for (0..@min(n_env, f.env.len)) |i| f.env[i] = a.termWord(fun, 5 + i);
    f.unknown = try a.deps(fun);
    const data = b.instData(inst);
    var params: []const Inst.Index = undefined;
    var body: Inst.Index = undefined;
    if (kind == .lambda) {
        params = b.extraSlice(b.subRange(@fromBackingInt(data.lhs)), Inst.Index);
        body = @fromBackingInt(data.rhs);
    } else {
        const ld = b.extraData(@fromBackingInt(data.lhs), Bir.LetDef);
        params = b.extraSlice(.{ .start = ld.params_start, .end = ld.params_end }, Inst.Index);
        body = @fromBackingInt(data.rhs);
        f.env[ld.local] = fun;
    }
    if (params.len != args.len) {
        try a.countUnentered(m, body, args);
        try a.countUnentered(m, body, &.{fun});
        return a.freshUnentered(fun, args);
    }
    for (params, args) |p, v| {
        // A caller's choice still controls an argument after passing it
        // through a producer (write-sets.md, 2026-10-15 amendment).
        const bound = try a.viewArgument(&f, p, v, g);
        try a.bind(&f, p, bound);
    }
    var r = try a.eval(&f, body, g);
    r = try a.joinTry(&f, r);
    return a.capSize(r);
}

fn joinTry(a: *Writes, f: *Frame, r: u32) Error!u32 {
    if (f.try_deps == 0) return r;
    return a.mkAlt(none, false, none, &.{ .{ .gamma = 0, .term = r }, .{ .gamma = 0, .term = try a.mkFresh(f.try_deps) } });
}

fn directKey(m: u32, d: u32) u64 {
    return (@as(u64, m) << 32) | (@as(u64, 1) << 62) | d;
}

/// A function the view walk re-entered: the markup it holds is on the
/// value path (browser-direct.md §5.2: a recursive helper).
fn noteRecursive(a: *Writes, key: u64) Allocator.Error!void {
    if (a.ctx.mode != .view) return;
    if (std.mem.indexOfScalar(u64, a.recursive.items, key) == null) try a.recursive.append(a.gpa, key);
}

/// Walk `(m, d)`'s body with `args` bound: the key's walk of `update`, the
/// view's inlining, `init`.
fn direct(a: *Writes, m: u32, d: u32, args: []const u32, g: u32) Error!u32 {
    const key = directKey(m, d);
    try a.noteActive(key);
    a.noteDepth();
    if (std.mem.indexOfScalar(u64, a.active.items, key) != null or a.inst_depth >= cap_inst_depth) {
        if (a.command_probe) |probe| probe.suspends = true;
        if (a.bir(m).decls[d].body.unwrap()) |body| try a.countUnentered(m, body, args);
        if (a.inst_depth >= cap_inst_depth) a.ctx.caps.d = true else try a.noteRecursive(key);
        return a.freshCall(args);
    }
    try a.active.append(a.gpa, key);
    defer _ = a.active.pop();
    try a.holders.append(a.gpa, key);
    defer _ = a.holders.pop();
    a.inst_depth += 1;
    defer a.inst_depth -= 1;
    const b = a.bir(m);
    const decl = b.decls[d];
    var f = try a.newFrame(m, d, if (a.ctx.mode == .summary) 0 else try a.depsOfPath(rho_path));
    const params = b.extraSlice(.{ .start = decl.params_start, .end = decl.params_end }, Inst.Index);
    if (params.len != args.len) {
        if (decl.body.unwrap()) |body| try a.countUnentered(m, body, args);
        return a.freshCall(args);
    }
    for (params, args) |p, v| {
        // A caller's choice still controls an argument after passing it
        // through a producer (write-sets.md, 2026-10-15 amendment).
        const bound = try a.viewArgument(&f, p, v, g);
        try a.bind(&f, p, bound);
    }
    const body = decl.body.unwrap() orelse return a.freshCall(args);
    var r = try a.eval(&f, body, g);
    r = try a.joinTry(&f, r);
    // The value before the k-limit cuts it: what a key's command is read
    // from (`browser-inline.md` §4), since a deep `case` in `update` would
    // otherwise leave only `Fresh` of it.
    if (a.in.effects != null and a.ctx.mode == .key) a.uncut = r;
    return a.capSize(r);
}

// ---------------------------------------------------------------------------
// Summaries and the fixpoint (§4.1, §4.3)
// ---------------------------------------------------------------------------

fn paramDeps(a: *Writes, m: u32, d: u32) Allocator.Error!u32 {
    const n = a.bir(m).decls[d].params;
    const mark = a.scratch.items.len;
    defer a.scratch.shrinkRetainingCapacity(mark);
    const id = a.fnId(m, d);
    for (0..n) |i| try a.scratch.append(a.gpa, try a.mkPath(none, .pi, id, @intCast(i)));
    return a.mkDeps(a.scratch.items[mark..]);
}

fn summary(a: *Writes, m: u32, d: u32) Error!u32 {
    const id = a.fnId(m, d);
    switch (a.summaries[id]) {
        .done => |t| return t,
        .active => |s| {
            // A recursion: the current approximation, and the lowest frame
            // it reaches back to (Tarjan's low link).
            const top = &a.summary_stack.items[a.summary_stack.items.len - 1];
            top.low = @min(top.low, s.depth);
            a.summary_stack.items[s.depth].hit = true;
            return s.approx;
        },
        .absent => {},
    }
    const depth: u32 = @intCast(a.summary_stack.items.len);
    try a.summary_stack.append(a.gpa, .{ .fn_id = id, .low = depth });
    var approx = try a.bottom();
    a.summaries[id] = .{ .active = .{ .depth = depth, .approx = approx } };
    // Roots minted from here on are this recursion's own, compared up to
    // their names (#998).
    const floor = a.next_root;
    var round: u32 = 0;
    var result: u32 = undefined;
    var caps: Caps = .{};
    while (true) {
        round += 1;
        a.summary_stack.items[depth].hit = false;
        const saved = a.ctx;
        const saved_depth = a.inst_depth;
        a.ctx = .{ .mode = .summary };
        a.inst_depth = 0;
        result = a.summaryBody(m, d) catch |err| switch (err) {
            error.WorkCap => blk: {
                a.ctx.caps.w = true;
                break :blk try a.mkFresh(try a.paramDeps(m, d));
            },
            else => |e| return e,
        };
        result = try a.capSize(result);
        caps = a.ctx.caps;
        a.ctx = saved;
        a.inst_depth = saved_depth;
        if (!a.summary_stack.items[depth].hit or result == approx) break;
        if (blk: {
            var al: Alpha = .{ .floor = floor };
            defer al.deinit(a.gpa);
            break :blk try a.alphaTerm(&al, result, approx);
        }) break;
        if (round >= cap_rounds) {
            caps.i = true;
            result = try a.mkFresh(try a.paramDeps(m, d));
            break;
        }
        approx = result;
        a.summaries[id] = .{ .active = .{ .depth = depth, .approx = approx } };
    }
    var frame = a.summary_stack.pop().?;
    defer frame.members.deinit(a.gpa);
    a.summary_caps[id] = a.summary_caps[id].join(caps);
    if (frame.low < depth) {
        // A member of a cycle whose head is below: provisional.
        a.summaries[id] = .absent;
        const parent = &a.summary_stack.items[a.summary_stack.items.len - 1];
        parent.low = @min(parent.low, frame.low);
        try a.summary_stack.items[frame.low].members.append(a.gpa, id);
        return result;
    }
    a.summaries[id] = .{ .done = result };
    if (caps.i) {
        // Every summary of a component that did not settle is `Fresh`.
        for (frame.members.items) |member| {
            const mm = a.fnModule(member);
            a.summaries[member] = .{ .done = try a.mkFresh(try a.paramDeps(mm, member - a.fn_base[mm])) };
            a.summary_caps[member].i = true;
        }
    }
    return result;
}

fn summaryBody(a: *Writes, m: u32, d: u32) Error!u32 {
    const b = a.bir(m);
    const decl = b.decls[d];
    const id = a.fnId(m, d);
    var f = try a.newFrame(m, d, try a.paramDeps(m, d));
    const params = b.extraSlice(.{ .start = decl.params_start, .end = decl.params_end }, Inst.Index);
    for (params, 0..) |p, i| try a.bind(&f, p, try a.mkSame(try a.mkPath(none, .pi, id, @intCast(i))));
    const body = decl.body.unwrap() orelse return a.mkFresh(try a.paramDeps(m, d));
    const r = try a.eval(&f, body, 0);
    return a.joinTry(&f, r);
}

// ---------------------------------------------------------------------------
// Instantiation (§4.2)
// ---------------------------------------------------------------------------

const Subst = struct {
    id: u32,
    fn_id: u32,
    args: []const u32,
    g: u32,
};

fn instantiate(a: *Writes, s: u32, fn_id: u32, args: []const u32, g: u32) Error!u32 {
    a.noteDepth();
    if (a.inst_depth >= cap_inst_depth) {
        a.ctx.caps.d = true;
        return a.freshCall(args);
    }
    a.inst_depth += 1;
    defer a.inst_depth -= 1;
    const sub: Subst = .{ .id = a.next_inst_id, .fn_id = fn_id, .args = args, .g = g };
    a.next_inst_id += 1;
    return a.capSize(try a.subst(&sub, s));
}

fn substRoot(a: *Writes, sub: *const Subst, root: u32) ?u32 {
    if (a.pathKind(root) != .pi or a.pathA(root) != sub.fn_id) return null;
    const i = a.pathB(root);
    return if (i < sub.args.len) sub.args[i] else null;
}

/// A path under the substitution: `proj` of the argument through the
/// suffix when its root is the callee's, else the path with its index
/// symbols rewritten.
fn substPath(a: *Writes, sub: *const Subst, p: u32) Error!u32 {
    var buf: [k_limit + 1]u32 = undefined;
    const st = a.steps(p, &buf);
    const root = a.rootOf(p);
    if (a.substRoot(sub, root)) |arg| {
        var v = arg;
        for (st) |s| {
            var x = a.pathA(s);
            if (a.pathKind(s) == .index) x = try a.substSym(sub, x);
            v = try a.proj(v, a.pathKind(s), x, a.pathB(s));
        }
        return v;
    }
    var q = root;
    for (st) |s| {
        var x = a.pathA(s);
        if (a.pathKind(s) == .index) x = try a.substSym(sub, x);
        q = try a.mkPath(q, a.pathKind(s), x, a.pathB(s));
    }
    return a.mkSame(q);
}

fn substPathId(a: *Writes, sub: *const Subst, p: u32) Error!?u32 {
    const v = try a.substPath(sub, p);
    return if (a.termTag(v) == .same) a.termWord(v, 1) else null;
}

fn substSym(a: *Writes, sub: *const Subst, s: u32) Error!u32 {
    if (a.symKind(s) != .expr) return s;
    const t = a.symWord(s, 3);
    const t2 = try a.subst(sub, t);
    if (t2 == t) return s;
    return a.mkSym(a.symWord(s, 1), @fromBackingInt(a.symWord(s, 2)), t2);
}

fn substDeps(a: *Writes, sub: *const Subst, d: u32) Error!u32 {
    var out: u32 = 0;
    const n = a.deps_t.len(d);
    for (0..n) |i| {
        const p = a.deps_t.word(d, i);
        if (a.substRoot(sub, a.rootOf(p)) != null) {
            if (a.isTagRead(p)) {
                out = try a.depsUnion(out, try a.tagDeps(try a.substPath(sub, a.pathParent(p))));
                continue;
            }
            out = try a.depsUnion(out, try a.deps(try a.substPath(sub, p)));
        } else {
            out = try a.depsUnion(out, try a.depsOfPath(p));
        }
    }
    return out;
}

/// Γ under the substitution: facts on the callee's roots move to the
/// argument's path, are decided by a known shape (an alternative whose fact
/// is false is dropped: null), or are dropped (§4.2).
/// What reading the tag of a value reads: the tag at its path, nothing for
/// a value whose constructor is known, everything it depends on otherwise.
fn tagDeps(a: *Writes, v: u32) Allocator.Error!u32 {
    return switch (a.termTag(v)) {
        .same => a.depsUnion(try a.depsOfPath(try a.tagRead(a.termWord(v, 1))), a.termWord(v, 2)),
        .con, .lit => 0,
        else => a.deps(v),
    };
}

fn substGamma(a: *Writes, sub: *const Subst, g: u32) Error!?u32 {
    if (g == 0) return 0;
    var facts: std.ArrayList(Fact) = .empty;
    defer facts.deinit(a.gpa);
    for (0..a.gammaLen(g)) |i| {
        const f = a.gammaFact(g, i);
        switch (f.kind) {
            .pos, .neg => {
                const v = try a.substPath(sub, f.key);
                switch (a.termTag(v)) {
                    .same => if (a.factPath(a.termWord(v, 1))) try facts.append(a.gpa, .{ .kind = f.kind, .key = a.termWord(v, 1), .val = f.val }),
                    .con => {
                        const is = a.termWord(v, 1) == f.val;
                        if ((f.kind == .pos) != is) return null;
                    },
                    // An argument chosen by control flow (write-sets.md
                    // §4.2, amended 2026-12-11): decided by the alternatives
                    // the context leaves when each is a `Con`, or replaced by
                    // the facts of the one alternative that satisfies it.
                    .alt => switch (try a.altFact(v, f.val, f.kind == .pos, sub.g)) {
                        .false_ => return null,
                        .true_, .unknown => {},
                        .implied => |h| for (0..a.gammaLen(h)) |j| try facts.append(a.gpa, a.gammaFact(h, j)),
                    },
                    else => {},
                }
            },
            .ieq, .ineq => try facts.append(a.gpa, .{ .kind = f.kind, .key = f.key, .val = try a.substSym(sub, f.val) }),
        }
    }
    return a.gammaAdd(0, facts.items);
}

/// What the alternatives of `v`, an `Alt`, that context `g` does not
/// contradict say of the fact "the tag of `v` is `c`" (`pos`) or "is not
/// `c`" (write-sets.md §4.2, amended 2026-12-11). When each is a `Con`:
/// false when none satisfies it, true when every one does, and, when one
/// alone does, the facts of that alternative, which hold whenever the fact
/// does.
const AltFact = union(enum) { false_, true_, implied: u32, unknown };

fn altFact(a: *Writes, v: u32, c: u32, pos: bool, g: u32) Allocator.Error!AltFact {
    var left: u32 = 0;
    var satisfied: u32 = 0;
    var last: u32 = 0;
    for (0..a.altLen(v)) |i| {
        const it = a.altItem(v, @intCast(i));
        if ((try a.gammaJoin(g, it.gamma)) == null) continue;
        if (a.termTag(it.term) != .con) return .unknown;
        left += 1;
        if ((a.termWord(it.term, 1) == c) == pos) {
            satisfied += 1;
            last = it.gamma;
        }
    }
    if (left == 0) return .unknown;
    if (satisfied == 0) return .false_;
    if (satisfied == left) return .true_;
    if (satisfied == 1) return .{ .implied = last };
    return .unknown;
}

fn subst(a: *Writes, sub: *const Subst, t: u32) Error!u32 {
    try a.tick();
    if (a.subst_memo.get(.{ .inst = sub.id, .term = t })) |r| return r;
    const r = try a.substNode(sub, t);
    try a.subst_memo.put(a.gpa, .{ .inst = sub.id, .term = t }, r);
    return r;
}

fn substNode(a: *Writes, sub: *const Subst, t: u32) Error!u32 {
    switch (a.termTag(t)) {
        .same => return a.withReadControl(try a.substPath(sub, a.termWord(t, 1)), try a.substDeps(sub, a.termWord(t, 2))),
        .lit => return t,
        .fresh => return a.mkFresh(try a.substDeps(sub, a.termWord(t, 1))),
        .con => {
            const n = a.termLen(t) - 2;
            const parts = try a.arena().alloc(u32, n);
            for (parts, 0..) |*p, i| p.* = try a.subst(sub, a.termWord(t, 2 + i));
            return a.mkCon(a.termWord(t, 1), parts);
        },
        .tup, .lst_lit => {
            const n = a.termLen(t) - 1;
            const parts = try a.arena().alloc(u32, n);
            for (parts, 0..) |*p, i| p.* = try a.subst(sub, a.termWord(t, 1 + i));
            return if (a.termTag(t) == .tup) a.mkTup(parts) else a.mkLstLit(parts);
        },
        .app => {
            const fun = try a.subst(sub, a.termWord(t, 1));
            const n = a.termLen(t) - 2;
            const args = try a.arena().alloc(u32, n);
            for (args, 0..) |*p, i| p.* = try a.subst(sub, a.termWord(t, 2 + i));
            // What the application makes was made at the call of the
            // parameter, `g m`, and not where the summary is used.
            const saved = a.cur_origin;
            a.cur_origin = a.term_origin.items[t];
            defer a.cur_origin = saved;
            return a.apply(fun, args, sub.g);
        },
        .fun => {
            const n = a.termLen(t) - 5;
            const env = try a.arena().alloc(u32, n);
            for (env, 0..) |*e, i| {
                const x = a.termWord(t, 5 + i);
                e.* = if (x == none) none else try a.subst(sub, x);
            }
            return a.mkFun(@fromBackingInt(a.termWord(t, 1)), a.termWord(t, 2), a.termWord(t, 3), a.termWord(t, 4), env);
        },
        .ixeq => {
            const s = try a.substSym(sub, a.termWord(t, 2));
            return a.mkIxeq(a.termWord(t, 1), s, try a.substDeps(sub, a.termWord(t, 3)));
        },
        .rec => {
            const n = (a.termLen(t) - 3) / 2;
            const pairs = try a.arena().alloc([2]u32, n);
            for (pairs, 0..) |*p, i| p.* = .{ a.termWord(t, 3 + 2 * i), try a.subst(sub, a.termWord(t, 4 + 2 * i)) };
            const base = a.termWord(t, 1);
            var rest = a.termWord(t, 2);
            if (base == none) {
                if (rest >= 2) rest = 2 + try a.substDeps(sub, rest - 2);
                return a.mkRec(none, rest, pairs);
            }
            // B2: a base that is not a path.
            const bv = try a.substPath(sub, base);
            return a.recordUpdate(bv, pairs);
        },
        .lst => {
            const base = a.termWord(t, 1);
            const edit: Edit = @fromBackingInt(a.termWord(t, 2));
            const s1 = try a.substSymOpt(sub, a.termWord(t, 3));
            const s2 = try a.substSymOpt(sub, a.termWord(t, 4));
            const n = a.lstElems(t);
            const elems = try a.arena().alloc(Elem, n);
            for (elems, 0..) |*e, i| {
                const el = a.lstElem(t, @intCast(i));
                e.* = .{ .index = try a.substSymOpt(sub, el.index), .eps = el.eps, .term = try a.subst(sub, el.term) };
            }
            if (base == none) return a.mkLst(none, edit, s1, s2, elems);
            const bv = try a.substPath(sub, base);
            if (edit.isDict()) {
                if (a.dictBase(bv)) |db| return a.dictStep(db, edit, s1, s2, elems);
                return a.mkLst(none, .d_replaced, none, none, &.{});
            }
            switch (a.termTag(bv)) {
                .same => return a.mkLst(a.termWord(bv, 1), edit, s1, s2, elems),
                .lst => if (edit == .kept and @as(Edit, @fromBackingInt(a.termWord(bv, 2))) == .kept) {
                    // Each element once (#998): a recursion that repeats an
                    // update then reaches its fixpoint (§4.3).
                    var all: std.ArrayList(Elem) = .empty;
                    defer all.deinit(a.gpa);
                    const n_arg = a.lstElems(bv);
                    for (0..n_arg) |i| try all.append(a.gpa, a.lstElem(bv, @intCast(i)));
                    for (elems) |el| {
                        for (all.items, 0..) |*x, k| {
                            if (try a.sameElem(x.*, el)) break;
                            // Over one of the argument's own (#1004).
                            if (k < n_arg and try a.foldFreshElem(bv, x, el)) break;
                        } else try all.append(a.gpa, el);
                    }
                    return a.mkLst(a.termWord(bv, 1), .kept, none, none, all.items);
                },
                else => {},
            }
            return a.mkLst(none, .replaced, none, none, &.{});
        },
        .alt => {
            const scrut = a.termWord(t, 1);
            const s2 = if (scrut == none) none else try a.subst(sub, scrut);
            const reads = a.termWord(t, 3);
            const reads2 = if (reads == none) none else try a.substDeps(sub, reads);
            var items: std.ArrayList(AltItem) = .empty;
            defer items.deinit(a.gpa);
            const n = a.altLen(t);
            for (0..n) |i| {
                const it = a.altItem(t, @intCast(i));
                // Selection (§3.1, N1): an alternative whose facts a known
                // shape or the context contradicts is dropped.
                const g2 = (try a.substGamma(sub, it.gamma)) orelse continue;
                const joined = (try a.gammaJoin(sub.g, g2)) orelse continue;
                if (a.ctx.mode == .key) try a.noteSplitGamma(g2, sub.g);
                // A narrower context is a substitution of its own: what is
                // substituted under it depends on it (`altFact`, `apply`),
                // and the memo is keyed by the substitution's id alone
                // (write-sets.md §4.2, amended 2026-12-11).
                var sub2: Subst = .{ .id = sub.id, .fn_id = sub.fn_id, .args = sub.args, .g = joined };
                if (joined != sub.g) {
                    sub2.id = a.next_inst_id;
                    a.next_inst_id += 1;
                }
                try items.append(a.gpa, .{ .gamma = g2, .term = try a.subst(&sub2, it.term) });
            }
            return a.mkAlt(s2, a.termWord(t, 2) == 1, reads2, items.items);
        },
    }
}

fn substSymOpt(a: *Writes, sub: *const Subst, s: u32) Error!u32 {
    return if (s == none) none else a.substSym(sub, s);
}

fn noteSplitGamma(a: *Writes, g: u32, ctx_g: u32) Allocator.Error!void {
    var facts: std.ArrayList(Fact) = .empty;
    defer facts.deinit(a.gpa);
    for (0..a.gammaLen(g)) |i| try facts.append(a.gpa, a.gammaFact(g, i));
    try a.noteSplit(facts.items, ctx_g);
}

// ---------------------------------------------------------------------------
// Core rows (§3.7)
// ---------------------------------------------------------------------------

fn listBase(a: *Writes, xs: u32) ?u32 {
    return if (a.termTag(xs) == .same) a.termWord(xs, 1) else null;
}

/// A callback's element root, anchored to the list it walks.
fn mintEps(a: *Writes, xs: u32) Error!u32 {
    if (a.listBase(xs)) |p| {
        const star = (try a.extend(p, .star, 0, 0)) orelse p;
        return a.mintRoot(.eps, star, false);
    }
    return a.mintRoot(.eps, try a.deps(xs), true);
}

fn mintIota(a: *Writes, xs: u32) Error!u32 {
    if (a.listBase(xs)) |p| return a.mintRoot(.iota, p, false);
    return a.mintRoot(.iota, try a.deps(xs), true);
}

// ---------------------------------------------------------------------------
// Equality up to the renaming of minted roots (#998)
// ---------------------------------------------------------------------------
//
// A callback's element root (ε, ι) is a bound name: minted afresh at each
// evaluation, so that two evaluations never share one (N5). Two terms that
// differ only in the names of such roots minted since `floor` mean the same,
// and a recursion's rounds (§4.3) are compared so, as are two elements of a
// composed update (each element's writes are its term's against its own root).
// A comparison that cannot decide is `false`: the cost is precision, never
// soundness.

const Alpha = struct {
    floor: u32,
    /// Two roots renamed into each other whatever the floor: two elements' own.
    pair: [2]u32 = .{ none, none },
    /// The renaming so far, as pairs: a recursion mints few roots.
    pairs: std.ArrayList([2]u32) = .empty,
    work: u32 = 0,

    fn deinit(al: *Alpha, gpa: Allocator) void {
        al.pairs.deinit(gpa);
    }
};

const alpha_work: u32 = 1 << 16;

fn renamable(a: *const Writes, al: *const Alpha, root: u32) bool {
    if (root == al.pair[0] or root == al.pair[1]) return true;
    const k = a.pathKind(root);
    return (k == .eps or k == .iota) and a.pathA(root) >= al.floor;
}

fn alphaRoot(a: *Writes, al: *Alpha, r1: u32, r2: u32) Allocator.Error!bool {
    const x = a.renamable(al, r1);
    const y = a.renamable(al, r2);
    if (x != y) return false;
    if (!x) return r1 == r2;
    if (a.pathKind(r1) != a.pathKind(r2)) return false;
    for (al.pairs.items) |q| {
        if (q[0] == r1) return q[1] == r2;
        if (q[1] == r2) return false;
    }
    try al.pairs.append(a.gpa, .{ r1, r2 });
    // Two names for one root: what it stands for must agree too, under the
    // same renaming (the review of #1002). A base is minted before its root.
    const x1 = a.pathA(r1);
    const x2 = a.pathA(r2);
    if (a.root_base_is_deps.items[x1] != a.root_base_is_deps.items[x2] or
        a.root_row.items[x1] != a.root_row.items[x2] or
        a.root_control.items[x1] != a.root_control.items[x2]) return false;
    const b1 = a.root_base.items[x1];
    const b2 = a.root_base.items[x2];
    if (a.root_base_is_deps.items[x1]) return a.alphaDeps(al, b1, b2);
    if (b1 == b2) return true;
    if (b1 == none or b2 == none) return false;
    return a.alphaPath(al, b1, b2);
}

fn alphaPath(a: *Writes, al: *Alpha, p1: u32, p2: u32) Allocator.Error!bool {
    if (p1 == none or p2 == none) return p1 == p2;
    if (a.pathLen(p1) != a.pathLen(p2)) return false;
    var b1: [k_limit + 1]u32 = undefined;
    var b2: [k_limit + 1]u32 = undefined;
    // A tag read is a step of its own, not counted by `steps`.
    if (a.isTagRead(p1) != a.isTagRead(p2)) return false;
    const q1 = if (a.isTagRead(p1)) a.pathParent(p1) else p1;
    const q2 = if (a.isTagRead(p2)) a.pathParent(p2) else p2;
    if (!try a.alphaRoot(al, a.rootOf(q1), a.rootOf(q2))) return false;
    const s1 = a.steps(q1, &b1);
    const s2 = a.steps(q2, &b2);
    if (s1.len != s2.len) return false;
    for (s1, s2) |x, y| {
        if (a.pathKind(x) != a.pathKind(y) or a.pathB(x) != a.pathB(y)) return false;
        if (a.pathKind(x) == .index) {
            if (!try a.alphaSym(al, a.pathA(x), a.pathA(y))) return false;
        } else if (a.pathA(x) != a.pathA(y)) return false;
    }
    return true;
}

fn alphaSym(a: *Writes, al: *Alpha, s1: u32, s2: u32) Allocator.Error!bool {
    if (s1 == none or s2 == none) return s1 == s2;
    if (a.symKind(s1) != a.symKind(s2)) return false;
    if (a.symKind(s1) != .expr) return s1 == s2;
    if (a.symWord(s1, 1) != a.symWord(s2, 1) or a.symWord(s1, 2) != a.symWord(s2, 2)) return false;
    return a.alphaTerm(al, a.symWord(s1, 3), a.symWord(s2, 3));
}

fn alphaDeps(a: *Writes, al: *Alpha, d1: u32, d2: u32) Allocator.Error!bool {
    if (d1 == none or d2 == none) return d1 == d2;
    const x = a.deps_t.get(d1);
    const y = a.deps_t.get(d2);
    if (x.len != y.len) return false;
    for (x, y) |p, q| if (!try a.alphaPath(al, p, q)) return false;
    return true;
}

fn alphaGamma(a: *Writes, al: *Alpha, g1: u32, g2: u32) Allocator.Error!bool {
    const x = a.gammaFacts(g1);
    const y = a.gammaFacts(g2);
    if (x.len != y.len) return false;
    var i: usize = 0;
    while (i < x.len) : (i += 3) {
        if (x[i] != y[i]) return false;
        const kind: FactKind = @fromBackingInt(x[i]);
        if (!try a.alphaPath(al, x[i + 1], y[i + 1])) return false;
        switch (kind) {
            .pos, .neg => if (x[i + 2] != y[i + 2]) return false,
            .ieq, .ineq => if (!try a.alphaSym(al, x[i + 2], y[i + 2])) return false,
        }
    }
    return true;
}

fn alphaTerm(a: *Writes, al: *Alpha, t1: u32, t2: u32) Allocator.Error!bool {
    if (t1 == none or t2 == none) return t1 == t2;
    al.work += 1;
    if (al.work > alpha_work) return false;
    const tag = a.termTag(t1);
    if (tag != a.termTag(t2) or a.termLen(t1) != a.termLen(t2)) return false;
    const n = a.termLen(t1);
    const w = struct {
        fn at(aa: *const Writes, t: u32, k: usize) u32 {
            return aa.termWord(t, k);
        }
    }.at;
    switch (tag) {
        .same => return try a.alphaPath(al, w(a, t1, 1), w(a, t2, 1)) and try a.alphaDeps(al, w(a, t1, 2), w(a, t2, 2)),
        .lit => {
            for (1..n) |k| if (w(a, t1, k) != w(a, t2, k)) return false;
            return true;
        },
        .rec => {
            if (!try a.alphaPath(al, w(a, t1, 1), w(a, t2, 1))) return false;
            const r1 = w(a, t1, 2);
            const r2 = w(a, t2, 2);
            if ((r1 < 2) != (r2 < 2)) return false;
            if (r1 < 2) {
                if (r1 != r2) return false;
            } else if (!try a.alphaDeps(al, r1 - 2, r2 - 2)) return false;
            var k: usize = 3;
            while (k < n) : (k += 2) {
                if (w(a, t1, k) != w(a, t2, k)) return false;
                if (!try a.alphaTerm(al, w(a, t1, k + 1), w(a, t2, k + 1))) return false;
            }
            return true;
        },
        .con => {
            if (w(a, t1, 1) != w(a, t2, 1)) return false;
            for (2..n) |k| if (!try a.alphaTerm(al, w(a, t1, k), w(a, t2, k))) return false;
            return true;
        },
        .tup, .lst_lit, .app => {
            for (1..n) |k| if (!try a.alphaTerm(al, w(a, t1, k), w(a, t2, k))) return false;
            return true;
        },
        .lst => {
            if (!try a.alphaPath(al, w(a, t1, 1), w(a, t2, 1))) return false;
            if (w(a, t1, 2) != w(a, t2, 2)) return false;
            if (!try a.alphaSym(al, w(a, t1, 3), w(a, t2, 3))) return false;
            if (!try a.alphaSym(al, w(a, t1, 4), w(a, t2, 4))) return false;
            var k: usize = 5;
            while (k < n) : (k += 3) {
                if (!try a.alphaSym(al, w(a, t1, k), w(a, t2, k))) return false;
                if (!try a.alphaPath(al, w(a, t1, k + 1), w(a, t2, k + 1))) return false;
                if (!try a.alphaTerm(al, w(a, t1, k + 2), w(a, t2, k + 2))) return false;
            }
            return true;
        },
        .fresh => return a.alphaDeps(al, w(a, t1, 1), w(a, t2, 1)),
        .fun => {
            for (1..5) |k| if (w(a, t1, k) != w(a, t2, k)) return false;
            for (5..n) |k| if (!try a.alphaTerm(al, w(a, t1, k), w(a, t2, k))) return false;
            return true;
        },
        .alt => {
            if (!try a.alphaTerm(al, w(a, t1, 1), w(a, t2, 1))) return false;
            if (w(a, t1, 2) != w(a, t2, 2)) return false;
            if (!try a.alphaDeps(al, w(a, t1, 3), w(a, t2, 3))) return false;
            var k: usize = 4;
            while (k < n) : (k += 2) {
                if (!try a.alphaGamma(al, w(a, t1, k), w(a, t2, k))) return false;
                if (!try a.alphaTerm(al, w(a, t1, k + 1), w(a, t2, k + 1))) return false;
            }
            return true;
        },
        .ixeq => return try a.alphaPath(al, w(a, t1, 1), w(a, t2, 1)) and try a.alphaSym(al, w(a, t1, 2), w(a, t2, 2)) and try a.alphaDeps(al, w(a, t1, 3), w(a, t2, 3)),
    }
}

/// Whether two elements of a list or dictionary edit write the same: the
/// same index, and terms equal once each element's own root is the other's.
fn sameElem(a: *Writes, x: Elem, y: Elem) Allocator.Error!bool {
    if (x.index == y.index and x.eps == y.eps and x.term == y.term) return true;
    if (x.eps == none or y.eps == none) return false;
    // Only the two elements' own roots are renamed, and only into each other.
    const r1 = a.rootOf(x.eps);
    const r2 = a.rootOf(y.eps);
    if (a.pathKind(r1) != a.pathKind(r2)) return false;
    // The roots minted from the first of the two on — the elements' own, and
    // those their callbacks minted inside them — are renamed (the review of
    // #1002: a nested callback's root differs in every round too).
    var al: Alpha = .{ .floor = @min(a.pathA(r1), a.pathA(r2)), .pair = .{ r1, r2 } };
    defer al.deinit(a.gpa);
    if (!try a.alphaRoot(&al, r1, r2)) return false;
    return try a.alphaSym(&al, x.index, y.index) and try a.alphaPath(&al, x.eps, y.eps) and try a.alphaTerm(&al, x.term, y.term);
}

/// A callee's element over an argument's element, both at `*` and both
/// `Fresh`, in a composed `kept` update (#1004): one element, `x`. The
/// callee's element root stands for an element of the argument list `bv`,
/// so its paths are replaced by what `bv`'s elements depend on.
fn foldFreshElem(a: *Writes, bv: u32, x: *Elem, el: Elem) Error!bool {
    if (x.index != sym_star or el.index != sym_star) return false;
    if (x.eps == none or el.eps == none) return false;
    if (a.termTag(x.term) != .fresh or a.termTag(el.term) != .fresh) return false;
    const r = a.rootOf(el.eps);
    var d = a.termWord(x.term, 1);
    var replaced = false;
    const de = a.termWord(el.term, 1);
    for (0..a.deps_t.len(de)) |i| {
        const q = a.deps_t.word(de, i);
        if (a.rootOf(q) == r) {
            replaced = true;
            continue;
        }
        d = try a.depsUnion(d, try a.depsOfPath(q));
    }
    if (replaced) for (0..a.lstElems(bv)) |i| {
        d = try a.depsUnion(d, try a.deps(a.lstElem(bv, @intCast(i)).term));
    };
    x.term = try a.mkFresh(d);
    return true;
}

/// Whether every alternative of `r` is the element itself.
fn isIdentity(a: *Writes, r: u32, eps: u32) bool {
    switch (a.termTag(r)) {
        .same => return a.termWord(r, 1) == eps,
        .alt => {
            if (a.altLen(r) == 0) return false;
            for (0..a.altLen(r)) |i| if (!a.isIdentity(a.altItem(r, @intCast(i)).term, eps)) return false;
            return true;
        },
        else => return false,
    }
}

fn argSym(a: *Writes, m: u32, site: Inst.Index, which: usize, t: u32) Error!u32 {
    const b = a.bir(m);
    if (site.int() < b.insts.len and b.instTag(site) == .call) {
        const args = b.extraSlice(b.subRange(@fromBackingInt(b.instData(site).rhs)), Inst.Index);
        if (which < args.len) return a.mkSym(m, args[which], t);
    }
    if (a.termTag(t) == .lit and a.termWord(t, 1) == lit_int) return a.mkSym(m, site, t);
    return sym_unknown;
}

// `Dict` rows (write-sets.md, amended 2026-10-25)

/// What a dictionary argument already is: a path, and the edit a call before
/// this one in the arm made of it (`none` for the path itself).
const DictBase = struct { path: u32, edit: Edit, s1: u32, s2: u32, elems: []const Elem };

fn dictBase(a: *Writes, d: u32) ?DictBase {
    switch (a.termTag(d)) {
        .same => return .{ .path = a.termWord(d, 1), .edit = .none, .s1 = none, .s2 = none, .elems = &.{} },
        .lst => {
            const e: Edit = @fromBackingInt(a.termWord(d, 2));
            const base = a.termWord(d, 1);
            if (!e.isDict() or base == none) return null;
            const n = a.lstElems(d);
            const elems = a.arena().alloc(Elem, n) catch return null;
            for (elems, 0..) |*x, i| x.* = a.lstElem(d, @intCast(i));
            return .{ .path = base, .edit = e, .s1 = a.termWord(d, 3), .s2 = a.termWord(d, 4), .elems = elems };
        },
        else => return null,
    }
}

/// `b` followed by an edit `e`: the sequence of the two, the writes below
/// the dictionary kept beside it.
fn dictStep(a: *Writes, b: DictBase, e: Edit, s1: u32, s2: u32, elems: []const Elem) Error!u32 {
    const r = seqDict(b.edit, b.s1, e, s1);
    // The second symbol is a `swap`'s; it goes with whichever edit stands.
    const t2 = if (r[0] != .d_swap) none else if (b.edit == .none or b.edit == .d_kept) s2 else b.s2;
    // The writes below stay, each once; what the steps read is one element,
    // so a recursion that repeats an edit reaches its fixpoint (§4.3).
    var all: std.ArrayList(Elem) = .empty;
    defer all.deinit(a.gpa);
    var read: u32 = 0;
    for ([_][]const Elem{ b.elems, elems }) |es| for (es) |el| {
        if (el.index == none) {
            read = try a.depsUnion(read, try a.deps(el.term));
            continue;
        }
        for (all.items) |x| {
            if (try a.sameElem(x, el)) break;
        } else try all.append(a.gpa, el);
    };
    if (a.deps_t.len(read) != 0) try all.append(a.gpa, .{ .index = none, .eps = none, .term = try a.mkFresh(read) });
    return a.mkLst(b.path, r[0], r[1], t2, all.items);
}

/// An element that writes nothing and carries what a `Dict` edit read: the
/// value it stored, the callback's results, a fold's list (corrected
/// 2026-10-25, the review of #986: a term made from them read them).
fn dictReads(a: *Writes, p: u32, xs: []const u32) Error![]const Elem {
    var read: u32 = 0;
    for (xs) |x| read = try a.depsUnion(read, try a.deps(x));
    if (a.deps_t.len(read) == 0) return &.{};
    const out = try a.arena().alloc(Elem, 1);
    _ = p;
    out[0] = .{ .index = none, .eps = none, .term = try a.mkFresh(read) };
    return out;
}

/// A callback's value root, anchored to the dictionary's `{*}`.
fn mintEpsDict(a: *Writes, p: u32) Error!u32 {
    const star = (try a.extend(p, .star, 0, 1)) orelse p;
    return a.mintRoot(.eps, star, false);
}

const MaybeShape = packed struct(u8) { just: bool = false, nothing: bool = false, other: bool = false, _: u5 = 0 };

/// Which `Maybe` constructors the alternatives of `r` are.
fn maybeShape(a: *Writes, r: u32) MaybeShape {
    switch (a.termTag(r)) {
        .con => {
            const c = a.termWord(r, 1);
            if (c == a.ctor_just and a.termLen(r) == 3) return .{ .just = true };
            if (c == a.ctor_nothing) return .{ .nothing = true };
            return .{ .other = true };
        },
        .alt => {
            if (a.altLen(r) == 0) return .{ .other = true };
            var out: MaybeShape = .{};
            for (0..a.altLen(r)) |i| {
                const x = a.maybeShape(a.altItem(r, @intCast(i)).term);
                out.just = out.just or x.just;
                out.nothing = out.nothing or x.nothing;
                out.other = out.other or x.other;
            }
            return out;
        },
        else => return .{ .other = true },
    }
}

/// The value inside every `Just` alternative of `r` (all of which are).
fn justPayload(a: *Writes, r: u32) Error!u32 {
    if (a.termTag(r) == .con) return a.termWord(r, 2);
    var items: std.ArrayList(AltItem) = .empty;
    defer items.deinit(a.gpa);
    for (0..a.altLen(r)) |i| {
        const it = a.altItem(r, @intCast(i));
        try items.append(a.gpa, .{ .gamma = it.gamma, .term = try a.justPayload(it.term) });
    }
    const scrut = a.termWord(r, 1);
    return a.mkAlt(scrut, a.termWord(r, 2) == 1, a.termWord(r, 3), items.items);
}

/// `at κ` with an unknown key, as write-sets.md's `at ?` row says.
fn atUnknown(e: Edit) Edit {
    return switch (e) {
        .d_at_ins => .d_grow,
        .d_at_del => .d_prune,
        else => .d_replaced,
    };
}

/// Whether the type at path `p` — a model path, or a summarised function's
/// parameter by its annotation — is core's `Dict`.
fn isDictPath(a: *Writes, p: u32) Allocator.Error!bool {
    const root = a.rootOf(p);
    const start: TyRef = switch (a.pathKind(root)) {
        .rho => a.model_type orelse return false,
        .pi => blk: {
            const id = a.pathA(root);
            const m = a.fnModule(id);
            const d = id - a.fn_base[m];
            const b = a.bir(m);
            if (d >= b.decls.len) return false;
            const ann = b.decls[d].annotation.unwrap() orelse return false;
            if (b.instTag(ann) != .type_fn) return false;
            const ps = b.extraSlice(b.subRange(@fromBackingInt(b.instData(ann).lhs)), Inst.Index);
            if (a.pathB(root) >= ps.len) return false;
            break :blk .{ .m = m, .inst = ps[a.pathB(root)].int(), .env = &.{} };
        },
        else => return false,
    };
    const ty = (try a.tyWalk(try a.tyResolve(start), p)) orelse return false;
    return switch (ty) {
        .nominal => |n| a.in.packages[n.m] == .core and std.mem.eql(u8, a.in.module_names[n.m], "Dict") and std.mem.eql(u8, a.declName(n.m, n.d), "Dict"),
        else => false,
    };
}

fn applyDictRow(a: *Writes, row: Core.Row, m: u32, site: Inst.Index, args: []const u32, g: u32) Error!u32 {
    if (row == .dict_empty) return a.mkLst(none, .d_clear, none, none, &.{});
    if (args.len == 0) return a.freshCall(args);
    const b = a.dictBase(args[0]) orelse return a.freshCall(args);
    switch (row) {
        .dict_insert, .dict_remove => {
            if (row == .dict_insert and args.len != 3) return a.freshCall(args);
            if (row == .dict_remove and args.len != 2) return a.freshCall(args);
            const k = try a.argSym(m, site, 1, args[1]);
            const e: Edit = if (row == .dict_insert) .d_at_ins else .d_at_del;
            const reads = try a.dictReads(b.path, args[1..]);
            if (k == sym_unknown) return a.dictStep(b, atUnknown(e), none, none, reads);
            return a.dictStep(b, e, k, none, reads);
        },
        .dict_update => {
            if (args.len != 3 or a.ctor_just == none or a.ctor_nothing == none) return a.freshCall(args);
            const k = try a.argSym(m, site, 1, args[1]);
            const eps = try a.mintEpsDict(b.path);
            const present = try a.apply(args[2], &.{try a.mkCon(a.ctor_just, &.{try a.mkSame(eps)})}, g);
            const absent = try a.apply(args[2], &.{try a.mkCon(a.ctor_nothing, &.{})}, g);
            const p1 = a.maybeShape(present);
            const p0 = a.maybeShape(absent);
            if (!p1.other and !p0.other and p1.just and !p1.nothing and p0.nothing and !p0.just) {
                // `Nothing ↦ Nothing` writes nothing: the storage is kept,
                // and only the value at κ is written.
                const v = try a.justPayload(present);
                if (a.isIdentity(v, eps)) return args[0];
                return a.dictStep(b, .d_kept, none, none, &.{.{ .index = k, .eps = eps, .term = v }});
            }
            const e: Edit = if (p1.other or p0.other) .d_at_any else if (!p1.nothing) .d_at_ins else if (!p1.just and !p0.just) .d_at_del else .d_at_any;
            const reads = try a.dictReads(b.path, &.{ args[1], present, absent });
            if (k == sym_unknown) return a.dictStep(b, atUnknown(e), none, none, reads);
            return a.dictStep(b, e, k, none, reads);
        },
        .dict_swap => {
            if (args.len != 3) return a.freshCall(args);
            const s1 = try a.argSym(m, site, 1, args[1]);
            const s2 = try a.argSym(m, site, 2, args[2]);
            const reads = try a.dictReads(b.path, args[1..]);
            if (s1 == sym_unknown or s2 == sym_unknown) return a.dictStep(b, .d_permute, none, none, reads);
            return a.dictStep(b, .d_swap, s1, s2, reads);
        },
        .dict_insert_at => return a.dictStep(b, .d_replaced, none, none, try a.dictReads(b.path, args[1..])),
        .dict_sort_by, .dict_filter => {
            // What decides the order or the kept keys is read (as `List`'s rows).
            if (args.len != 2) return a.freshCall(args);
            const eps = try a.mintEpsDict(b.path);
            var read: u32 = 0;
            if (a.termTag(args[1]) == .fun) {
                const key = try a.freshEmpty();
                const r = try a.apply(args[1], &.{ key, try a.mkSame(eps) }, g);
                read = try a.deps(r);
            } else read = try a.deps(args[1]);
            const elems: []const Elem = if (a.deps_t.len(read) == 0) &.{} else &.{.{ .index = none, .eps = eps, .term = try a.mkFresh(read) }};
            return a.dictStep(b, if (row == .dict_sort_by) .d_permute else .d_prune, none, none, elems);
        },
        .dict_map => {
            if (args.len != 2) return a.freshCall(args);
            const eps = try a.mintEpsDict(b.path);
            const key = try a.freshEmpty();
            const r = try a.apply(args[1], &.{ key, try a.mkSame(eps) }, g);
            if (a.isIdentity(r, eps)) return a.dictStep(b, .d_kept, none, none, &.{});
            return a.dictStep(b, .d_kept, none, none, &.{.{ .index = sym_star, .eps = eps, .term = r }});
        },
        .dict_get => {
            if (args.len != 2 or b.edit != .none) return a.freshCall(args);
            const k = try a.argSym(m, site, 1, args[1]);
            if (k == sym_unknown) {
                const at = try a.mkSameStep(b.path, .star, 0, 1);
                return a.maybeOf(try a.mkFresh(try a.depsUnion(try a.deps(at), try a.deps(args[1]))));
            }
            return a.maybeOf(try a.mkSameStep(b.path, .index, k, 1));
        },
        else => return a.freshCall(args),
    }
}

/// A `Set` writer: its `Dict` row through the wrapper (write-sets.md, amended
/// 2026-12-23). The storage is the set's `Set#0` — `Same(p.Set#0)` of a set
/// at `p`, or the storage an edit before this one in the arm made — and the
/// answer is `Set` of the `Dict` row's answer, so a write of a model set is
/// `node p; node p.Set#0 ⟨tag⟩`, as a `Dict`'s is with one step more (§2.6).
/// The argument positions of the call site are the `Dict` call's: the value
/// is the key, at 1 (and the second key of `swap` at 2).
fn applySetRow(a: *Writes, row: Core.Row, m: u32, site: Inst.Index, args: []const u32, g: u32) Error!u32 {
    if (a.ctor_set == none or args.len == 0) return a.freshCall(args);
    const want: usize = switch (row) {
        .set_insert, .set_remove, .set_sort_by => 2,
        .set_swap, .set_insert_at => 3,
        else => unreachable,
    };
    if (args.len != want) return a.freshCall(args);
    const inner = try a.proj(args[0], .ctor, a.ctor_set, 0);
    const b = a.dictBase(inner) orelse return a.freshCall(args);
    const unit = try a.mkLit(lit_unit, 0, 0);
    const r = switch (row) {
        .set_insert => try a.applyDictRow(.dict_insert, m, site, &.{ inner, args[1], unit }, g),
        .set_remove => try a.applyDictRow(.dict_remove, m, site, &.{ inner, args[1] }, g),
        .set_swap => try a.applyDictRow(.dict_swap, m, site, &.{ inner, args[1], args[2] }, g),
        .set_insert_at => try a.applyDictRow(.dict_insert_at, m, site, &.{ inner, args[1], args[2], unit }, g),
        .set_sort_by => blk: {
            // `Dict.sortBy`'s row with the callback `λkey _ → f key`: what
            // decides the order is read; the key is no read of the model.
            const read = if (a.termTag(args[1]) == .fun) try a.apply(args[1], &.{try a.freshEmpty()}, g) else args[1];
            break :blk try a.dictStep(b, .d_permute, none, none, try a.dictReads(b.path, &.{read}));
        },
        else => unreachable,
    };
    return a.mkCon(a.ctor_set, &.{r});
}

/// `List.foldl ℓ acc f` (and `foldr`) whose accumulator is a dictionary path:
/// the callback's edit of its accumulator, every key made `?`, sequenced
/// with itself, its writes below the dictionary moved to `{*}`
/// (write-sets.md, amended 2026-10-25, *A fold that edits its accumulator*).
/// Any other fold is `Fresh`, as before, and its callback is not walked.
fn applyFold(a: *Writes, args: []const u32, g: u32) Error!u32 {
    if (args.len != 3 or a.termTag(args[1]) != .same or a.termTag(args[2]) != .fun) return a.freshCall(args);
    const p = a.termWord(args[1], 1);
    if (!try a.isDictPath(p)) return a.freshCall(args);
    const eps = try a.mintEps(args[0]);
    const r = try a.apply(args[2], &.{ try a.mkSame(eps), args[1] }, g);
    var edit: Edit = .d_kept;
    var elems: std.ArrayList(Elem) = .empty;
    defer elems.deinit(a.gpa);
    const n: u32 = if (a.termTag(r) == .alt) a.altLen(r) else 1;
    if (n == 0) return a.freshCall(args);
    for (0..n) |i| {
        const x = if (a.termTag(r) == .alt) a.altItem(r, @intCast(i)).term else r;
        if (a.termTag(x) == .same and a.termWord(x, 1) == p) continue;
        if (a.termTag(x) != .lst) return a.freshCall(args);
        const e: Edit = @fromBackingInt(a.termWord(x, 2));
        if (!e.isDict() or a.termWord(x, 1) != p) return a.freshCall(args);
        const e2: Edit = switch (e) {
            .d_at_ins, .d_at_del, .d_at_any => atUnknown(e),
            .d_kept, .d_grow, .d_prune => e,
            else => .d_replaced,
        };
        edit = joinEdit(edit, e2);
        for (0..a.lstElems(x)) |j| {
            var el = a.lstElem(x, @intCast(j));
            if (el.index != none) el.index = sym_star;
            try elems.append(a.gpa, el);
        }
    }
    try elems.appendSlice(a.gpa, try a.dictReads(p, &.{args[0]}));
    // Sequenced with itself: `kept`, `grow` and `prune` repeat to themselves.
    if (edit != .d_kept and edit != .d_grow and edit != .d_prune) edit = .d_replaced;
    return a.mkLst(p, edit, none, none, elems.items);
}

fn applyRow(a: *Writes, row: Core.Row, m: u32, site: Inst.Index, args: []const u32, g: u32) Error!u32 {
    const xs = if (args.len > 0) args[0] else none;
    switch (row) {
        .fold => return a.applyFold(args, g),
        .dict_insert, .dict_remove, .dict_update, .dict_swap, .dict_insert_at, .dict_sort_by, .dict_filter, .dict_map, .dict_get, .dict_empty => return a.applyDictRow(row, m, site, args, g),
        .set_insert, .set_remove, .set_swap, .set_insert_at, .set_sort_by => return a.applySetRow(row, m, site, args, g),
        .fresh => return a.freshCall(args),
        .debug_todo => return a.bottom(),
        .task_bracket, .task_on_exit => {
            const n: usize = if (row == .task_bracket) 3 else 2;
            if (args.len != n) return a.freshCall(args);
            const unit = try a.mkLit(lit_unit, 0, 0);
            const resource = if (row == .task_bracket) try a.apply(args[0], &.{unit}, g) else unit;
            // `bracket`'s use is its last argument, `onExit`'s work its first.
            const use = if (row == .task_bracket) args[2] else args[0];
            const r = try a.apply(use, if (row == .task_bracket) &.{resource} else &.{unit}, g);
            // The release, or the cleanup, answers `⊤`: walked for what it
            // reads, its answer dropped.
            const exit = try a.freshEmpty();
            if (row == .task_bracket) _ = try a.apply(args[1], &.{ resource, exit }, g) else _ = try a.apply(args[1], &.{exit}, g);
            return r;
        },
        .log_scope => {
            if (args.len < 2) return a.freshCall(args);
            const r = try a.apply(args[args.len - 1], &.{try a.mkLit(lit_unit, 0, 0)}, g);
            const keeps_context = if (a.in.effects) |fx| fx.command_context else false;
            return if (!keeps_context and a.scopedBodies(r, 64)) a.freshEmpty() else r;
        },
        .debug_log => {
            if (args.len != 2) return a.freshCall(args);
            // Logged whole, a message is a value (browser-direct.md §11).
            if (a.ctx.mode == .key) try a.noteMu(args[1]);
            return args[1];
        },
        .map, .update => {
            if (row == .map and args.len != 2) return a.freshCall(args);
            if (row == .update and args.len != 3) return a.freshCall(args);
            const fun = args[args.len - 1];
            const eps = try a.mintEps(xs);
            const r = try a.apply(fun, &.{try a.mkSame(eps)}, g);
            // A list of commands, one for each element (`Cmd.batch (List.map
            // xs λx → Cmd.perform …)`): a list built afresh whose every
            // element is the callback's command, which is all `Cmd.batch`
            // needs, and which reads what `xs` reads, as `readsOf` keeps it
            // (browser-inline.md §4, amended 2026-11-23, #2641).
            if (row == .map and a.allEffect(r, .cmd)) {
                // As `freshCall` notes it: the list a key reads of its message.
                if (a.ctx.mode == .key) try a.noteMu(xs);
                var elems: std.ArrayList(Elem) = .empty;
                try elems.append(a.arena(), .{ .index = sym_star, .eps = eps, .term = r });
                try elems.appendSlice(a.arena(), try a.readsOf(xs, &.{xs}));
                return a.mkLst(none, .replaced, none, none, elems.items);
            }
            const p = a.listBase(xs) orelse return a.freshCall(args);
            if (a.isIdentity(r, eps)) return xs;
            const index = if (row == .map) sym_star else try a.argSym(m, site, 1, args[1]);
            return a.mkLst(p, .kept, none, none, &.{.{ .index = index, .eps = eps, .term = r }});
        },
        .indexed_map => {
            if (args.len != 2) return a.freshCall(args);
            const eps = try a.mintEps(xs);
            const iota = try a.mintIota(xs);
            const r = try a.apply(args[1], &.{ try a.mkSame(iota), try a.mkSame(eps) }, g);
            const p = a.listBase(xs) orelse return a.freshCall(args);
            return a.indexedResult(p, xs, eps, iota, r);
        },
        .filter, .remove_some, .permute => {
            // Which elements are kept, and in what order, is what the
            // callback answers and what the counts say: the result reads
            // those too (write-sets.md §3.6, amended 2026-10-09 for S0).
            var read: u32 = 0;
            var eps: u32 = none;
            for (args[1..]) |x| {
                if (row != .remove_some and a.termTag(x) == .fun) {
                    eps = try a.mintEps(xs);
                    const e = try a.mkSame(eps);
                    const xs2 = [_]u32{ e, e };
                    read = try a.depsUnion(read, try a.deps(try a.apply(x, xs2[0..@min(2, a.funArity(x))], g)));
                } else read = try a.depsUnion(read, try a.deps(x));
            }
            const p = a.listBase(xs) orelse return a.freshCall(args);
            return a.mkLst(p, if (row == .permute) .permute else .remove_some, none, none, try a.readsElem(xs, eps, read));
        },
        .filter_map => {
            if (args.len != 2) return a.freshCall(args);
            const eps = try a.mintEps(xs);
            const r = try a.apply(args[1], &.{try a.mkSame(eps)}, g);
            const p = a.listBase(xs) orelse return a.freshCall(args);
            if (a.keepsOrDrops(r, eps)) return a.mkLst(p, .remove_some, none, none, try a.readsElem(xs, eps, try a.deps(r)));
            return a.freshCall(args);
        },
        .set => {
            if (args.len != 3) return a.freshCall(args);
            const p = a.listBase(xs) orelse return a.freshCall(args);
            const eps = try a.mintEps(xs);
            const index = try a.argSym(m, site, 1, args[1]);
            return a.mkLst(p, .kept, none, none, &.{.{ .index = index, .eps = eps, .term = args[2] }});
        },
        .swap => {
            if (args.len != 3) return a.freshCall(args);
            const p = a.listBase(xs) orelse return a.freshCall(args);
            return a.mkLst(p, .swap, try a.argSym(m, site, 1, args[1]), try a.argSym(m, site, 2, args[2]), try a.readsOf(xs, args[1..]));
        },
        // An edit that is not `kept` carries what it read beside the list
        // it edits: the values it adds, the indices it was given. `diff`
        // never reads that element; `deps` does, so a term made in `view`
        // reads them (#989, found by the review of #986).
        .push => {
            const p = a.listBase(xs) orelse return a.freshCall(args);
            return a.mkLst(p, .append, none, none, try a.readsOf(xs, args[1..]));
        },
        .append => {
            if (args.len != 2) return a.freshCall(args);
            if (a.listBase(args[0])) |p| return a.mkLst(p, .append, none, none, try a.readsOf(args[0], args[1..2]));
            if (a.listBase(args[1])) |q| return a.mkLst(q, .prepend, none, none, try a.readsOf(args[1], args[0..1]));
            return a.freshCall(args);
        },
        .cons => {
            if (args.len != 2) return a.freshCall(args);
            const q = a.listBase(args[1]) orelse return a.freshCall(args);
            return a.mkLst(q, .prepend, none, none, try a.readsOf(args[1], args[0..1]));
        },
        .tail => {
            const p = a.listBase(xs) orelse return a.freshCall(args);
            return a.maybeOf(try a.mkLst(p, .remove_some, none, none, &.{}));
        },
        .insert_at, .remove_at => {
            const p = a.listBase(xs) orelse return a.freshCall(args);
            if (args.len < 2) return a.freshCall(args);
            const s = try a.argSym(m, site, 1, args[1]);
            return a.mkLst(p, if (row == .insert_at) .insert else .remove_at, s, none, try a.readsOf(xs, args[1..]));
        },
        .get, .head, .last => {
            const p = a.listBase(xs) orelse return a.freshCall(args);
            const s = switch (row) {
                .get => if (args.len == 2) try a.argSym(m, site, 1, args[1]) else return a.freshCall(args),
                .head => try a.mkLitSym(0),
                else => sym_unknown,
            };
            const at = try a.mkSameStep(p, .index, s, 0);
            // An index the program computes is `[?]`, and the element read
            // reads what the index read (§3.6, amended 2026-10-09 for S0);
            // a model path's own index is anchored by `anchorPath`.
            if (row == .get and s == sym_unknown) return a.maybeOf(try a.mkFresh(try a.depsUnion(try a.deps(at), try a.deps(args[1]))));
            return a.maybeOf(at);
        },
    }
}

/// The one element a non-`kept` list carries for its reads: a `Fresh` of
/// what deciding its shape read, which `diff` never reads (an edit other
/// than `kept` is a `value` write of the list) and `deps` does.
fn readsElem(a: *Writes, xs: u32, eps0: u32, read: u32) Error![]const Elem {
    if (a.deps_t.len(read) == 0) return &.{};
    const eps = if (eps0 == none) try a.mintEps(xs) else eps0;
    const out = try a.arena().alloc(Elem, 1);
    out[0] = .{ .index = sym_star, .eps = eps, .term = try a.mkFresh(read) };
    return out;
}

/// `readsElem` of what the arguments `xs` read.
/// It mints no element root: `diff` never reads the element, and a root minted
/// at each evaluation would keep a recursion's rounds from ever meeting
/// (§4.3).
fn readsOf(a: *Writes, list: u32, xs: []const u32) Error![]const Elem {
    _ = list;
    var read: u32 = 0;
    for (xs) |x| read = try a.depsUnion(read, try a.deps(x));
    if (a.deps_t.len(read) == 0) return &.{};
    const out = try a.arena().alloc(Elem, 1);
    out[0] = .{ .index = sym_star, .eps = none, .term = try a.mkFresh(read) };
    return out;
}

/// `Alt([ Just v, Nothing ])`.
fn maybeOf(a: *Writes, v: u32) Error!u32 {
    if (a.ctor_just == none or a.ctor_nothing == none) return a.mkFresh(try a.deps(v));
    const just = try a.mkCon(a.ctor_just, &.{v});
    const nothing = try a.mkCon(a.ctor_nothing, &.{});
    return a.mkAlt(none, false, none, &.{ .{ .gamma = 0, .term = just }, .{ .gamma = 0, .term = nothing } });
}

fn keepsOrDrops(a: *Writes, r: u32, eps: u32) bool {
    switch (a.termTag(r)) {
        .con => {
            const c = a.termWord(r, 1);
            if (c == a.ctor_nothing) return true;
            if (c == a.ctor_just and a.termLen(r) == 3) {
                const x = a.termWord(r, 2);
                return a.termTag(x) == .same and a.termWord(x, 1) == eps;
            }
            return false;
        },
        .alt => {
            if (a.altLen(r) == 0) return false;
            for (0..a.altLen(r)) |i| if (!a.keepsOrDrops(a.altItem(r, @intCast(i)).term, eps)) return false;
            return true;
        },
        else => return false,
    }
}

/// `indexedMap`'s result with the index facts of §3.3: when the callback is
/// the element wherever its facts do not fix ι, and something else only
/// where they fix ι to e₁ … eₘ, the writes are at `[e₁] … [eₘ]`.
fn indexedResult(a: *Writes, p: u32, xs: u32, eps: u32, iota: u32, r: u32) Error!u32 {
    if (a.isIdentity(r, eps)) return xs;
    var leaves: std.ArrayList(AltItem) = .empty;
    defer leaves.deinit(a.gpa);
    const exact = try a.collectLeaves(r, 0, &leaves);
    if (exact) {
        var elems: std.ArrayList(Elem) = .empty;
        defer elems.deinit(a.gpa);
        var ok = true;
        for (leaves.items) |leaf| {
            var fixed: u32 = none;
            for (0..a.gammaLen(leaf.gamma)) |i| {
                const fct = a.gammaFact(leaf.gamma, i);
                if (fct.kind == .ieq and fct.key == iota) fixed = fct.val;
            }
            if (fixed == none) {
                if (!(a.termTag(leaf.term) == .same and a.termWord(leaf.term, 1) == eps)) ok = false;
                continue;
            }
            try elems.append(a.gpa, .{ .index = fixed, .eps = eps, .term = leaf.term });
        }
        if (ok and elems.items.len > 0) return a.mkLst(p, .kept, none, none, elems.items);
    }
    return a.mkLst(p, .kept, none, none, &.{.{ .index = sym_star, .eps = eps, .term = r }});
}

/// The leaves of nested `Alt`s with their accumulated facts; false past 64.
fn collectLeaves(a: *Writes, t: u32, g: u32, out: *std.ArrayList(AltItem)) Allocator.Error!bool {
    if (out.items.len > 64) return false;
    if (a.termTag(t) != .alt) {
        try out.append(a.gpa, .{ .gamma = g, .term = t });
        return true;
    }
    for (0..a.altLen(t)) |i| {
        const it = a.altItem(t, @intCast(i));
        const g2 = (try a.gammaJoin(g, it.gamma)) orelse continue;
        if (!try a.collectLeaves(it.term, g2, out)) return false;
    }
    return true;
}

// ---------------------------------------------------------------------------
// diff (§3.4)
// ---------------------------------------------------------------------------

/// A write set being built: its writes, one per path, and where each
/// path's is, so a join finds it in constant time (compile linear in the
/// set, `plans/direct-rewrite.md` §3).
const WsBuilder = struct {
    items: std.ArrayList(Write) = .empty,
    at: std.AutoHashMapUnmanaged(u32, u32) = .empty,

    const empty: WsBuilder = .{};

    fn deinit(b: *WsBuilder, gpa: Allocator) void {
        b.items.deinit(gpa);
        b.at.deinit(gpa);
    }

    /// Add `w`, whose path has no write yet.
    fn append(b: *WsBuilder, gpa: Allocator, w: Write) Allocator.Error!void {
        try b.at.put(gpa, w.path, @intCast(b.items.items.len));
        try b.items.append(gpa, w);
    }

    fn clearRetainingCapacity(b: *WsBuilder) void {
        b.items.clearRetainingCapacity();
        b.at.clearRetainingCapacity();
    }
};

fn wsGet(a: *const Writes, id: u32, out: *std.ArrayList(Write), gpa: Allocator) Allocator.Error!void {
    const words = a.wsets.get(id);
    var i: usize = 0;
    while (i < words.len) : (i += 7) {
        try out.append(gpa, .{ .path = words[i], .kind = @fromBackingInt(words[i + 1]), .edit = @fromBackingInt(words[i + 2]), .s1 = words[i + 3], .s2 = words[i + 4], .lost = words[i + 5], .lost_set = words[i + 6] });
    }
}

/// How many places other than `w.lost`'s the terms of `w.lost_set` were
/// made at: the "N more" of a diagnostic.
pub fn lostMore(a: *const Writes, w: Write) u32 {
    if (w.lost_set == none) return 0;
    const set = a.lost_sets.get(w.lost_set);
    var n: u32 = 0;
    for (set, 0..) |x, i| {
        const o = a.term_origin.items[x];
        if (o == a.term_origin.items[w.lost]) continue;
        // Each place once: the first term of the set made there.
        const seen = for (set[0..i]) |y| {
            if (a.term_origin.items[y] == o) break true;
        } else false;
        if (!seen) n += 1;
    }
    return n;
}

/// Whether lost term `x` names the write before `y`: the earlier in
/// source order, the lower id among terms one instruction made.
fn lostBefore(a: *const Writes, x: u32, y: u32) bool {
    const ox = a.term_origin.items[x];
    const oy = a.term_origin.items[y];
    if (ox != oy) return ox < oy;
    return x < y;
}

fn joinEdit(x: Edit, y: Edit) Edit {
    if (x == y) return x;
    if (x.isDict() or y.isDict()) return joinDict(x, y);
    if (x == .none or y == .none) return .replaced;
    if (x == .kept) return y;
    if (y == .kept) return x;
    return .replaced;
}

/// Two alternatives' `Dict` tags (write-sets.md, amended 2026-10-25,
/// *Joins*). The symbols are compared by the caller.
fn joinDict(x: Edit, y: Edit) Edit {
    if (x == y) return x;
    if (x == .d_kept) return y;
    if (y == .d_kept) return x;
    if (x.isAt() and y.isAt()) return .d_at_any;
    // An insertion's promise is `grow`'s, a removal's `prune`'s (#989).
    if ((x == .d_at_ins and y == .d_grow) or (x == .d_grow and y == .d_at_ins)) return .d_grow;
    if ((x == .d_at_del and y == .d_prune) or (x == .d_prune and y == .d_at_del)) return .d_prune;
    const lo: Edit = if (@backingInt(x) < @backingInt(y)) x else y;
    const hi: Edit = if (lo == x) y else x;
    if (lo == .d_prune and hi == .d_clear) return .d_prune;
    if (lo == .d_swap and hi == .d_permute) return .d_permute;
    return .d_replaced;
}

/// A sequence of two `Dict` tags in one arm (write-sets.md, amended
/// 2026-10-25, *Sequences*), `s` and `t` their key symbols.
fn seqDict(x: Edit, s: u32, y: Edit, t: u32) struct { Edit, u32 } {
    if (x == .none or x == .d_kept) return .{ y, t };
    if (y == .d_kept) return .{ x, s };
    if (x == y and (x == .d_at_ins or x == .d_at_del) and s == t) return .{ x, s };
    if (x == y and (x == .d_grow or x == .d_prune)) return .{ x, none };
    if ((x == .d_at_ins or x == .d_grow) and (y == .d_at_ins or y == .d_grow)) return .{ .d_grow, none };
    if ((x == .d_at_del or x == .d_prune) and (y == .d_at_del or y == .d_prune)) return .{ .d_prune, none };
    return .{ .d_replaced, none };
}

/// Add `w` to `ws`, joining a write already at its path (§2.4).
fn wsAdd(a: *Writes, ws: *WsBuilder, w: Write) Allocator.Error!void {
    if (ws.at.get(w.path)) |i| {
        const e = &ws.items.items[i];
        if (w.kind == .value) e.kind = .value;
        if (w.lost != none) {
            if (e.lost == none) {
                e.lost = w.lost;
                e.lost_set = w.lost_set;
            } else if (e.lost_set != w.lost_set) {
                // The union of the two sets: the first names it, every other
                // place is counted (`lostMore`).
                e.lost_set = try a.lostUnion(e.lost_set, w.lost_set);
                if (a.lostBefore(w.lost, e.lost)) e.lost = w.lost;
            }
        }
        if (e.edit.isAt() and w.edit.isAt() and e.s1 != w.s1) {
            // Two keys: as `at ?` joins, so the join is the same whatever
            // the order of the alternatives (the review of #992).
            e.edit = if (e.edit == .d_at_ins and w.edit == .d_at_ins) .d_grow else if (e.edit == .d_at_del and w.edit == .d_at_del) .d_prune else .d_replaced;
            e.s1 = none;
            e.s2 = none;
        } else if (e.edit.isAt() and w.edit.isAt()) {
            e.edit = joinEdit(e.edit, w.edit);
        } else if (e.edit != w.edit) {
            const j = joinEdit(e.edit, w.edit);
            if (j != e.edit) {
                e.s1 = if (j == w.edit) w.s1 else none;
                e.s2 = if (j == w.edit) w.s2 else none;
            }
            e.edit = j;
        } else if (e.s1 != w.s1 or e.s2 != w.s2) {
            e.edit = if (e.edit == .d_swap) .d_permute else if (e.edit.isDict()) .d_replaced else .replaced;
            e.s1 = none;
            e.s2 = none;
        }
        // A dictionary whose tag the join made `replaced` or `clear` is a
        // `value` write of it (write-sets.md, amended 2026-10-25).
        if (e.edit == .d_replaced or e.edit == .d_clear) e.kind = .value;
        return;
    }
    try ws.append(a.gpa, w);
}

/// The union of two `lost_sets`, interned.
fn lostUnion(a: *Writes, x: u32, y: u32) Allocator.Error!u32 {
    const mark = a.scratch.items.len;
    defer a.scratch.shrinkRetainingCapacity(mark);
    const xs = a.lost_sets.get(x);
    const ys = a.lost_sets.get(y);
    var i: usize = 0;
    var j: usize = 0;
    while (i < xs.len or j < ys.len) {
        var v: u32 = undefined;
        if (j >= ys.len or (i < xs.len and xs[i] < ys[j])) {
            v = xs[i];
            i += 1;
        } else if (i >= xs.len or ys[j] < xs[i]) {
            v = ys[j];
            j += 1;
        } else {
            v = xs[i];
            i += 1;
            j += 1;
        }
        try a.scratch.append(a.gpa, v);
    }
    // `get` reads the table the intern may grow: copied first.
    const words = try a.gpa.dupe(u32, a.scratch.items[mark..]);
    defer a.gpa.free(words);
    return a.lost_sets.intern(a.gpa, words);
}

fn wsIntern(a: *Writes, ws: []Write) Allocator.Error!u32 {
    std.mem.sort(Write, ws, {}, struct {
        fn less(_: void, x: Write, y: Write) bool {
            return x.path < y.path;
        }
    }.less);
    const mark = a.scratch.items.len;
    defer a.scratch.shrinkRetainingCapacity(mark);
    for (ws) |w| try a.scratch.appendSlice(a.gpa, &.{ w.path, @backingInt(w.kind), @backingInt(w.edit), w.s1, w.s2, w.lost, w.lost_set });
    return a.wsets.intern(a.gpa, a.scratch.items[mark..]);
}

fn value(p: u32) Write {
    return .{ .path = p, .kind = .value };
}

/// `value p`, an approximation of term `t` (`Write.lost`).
fn lost(a: *Writes, p: u32, t: u32) Allocator.Error!Write {
    return .{ .path = p, .kind = .value, .lost = t, .lost_set = try a.lost_sets.intern(a.gpa, &.{t}) };
}

/// Where term `t` was first made: a module and an instruction of it, or
/// null for a term no instruction made.
pub fn termOrigin(a: *const Writes, t: u32) ?struct { module: u32, inst: u32 } {
    if (t >= a.term_origin.items.len) return null;
    const o = a.term_origin.items[t];
    if (o == no_origin) return null;
    return .{ .module = @intCast(o >> 32), .inst = @truncate(o) };
}

/// The write set of placing `t` at `p` under `g`, memoised on `(t, p, Γ)`
/// (C1). Prefix closure and nothing past k: a step past k is `value` at the
/// k-prefix.
fn diff(a: *Writes, t: u32, p: u32, g: u32) Error!u32 {
    try a.tick();
    if (a.diff_memo.get(.{ .term = t, .path = p, .gamma = g })) |r| return r;
    var ws: WsBuilder = .empty;
    defer ws.deinit(a.gpa);
    try a.diffInto(t, p, g, &ws);
    const id = try a.wsIntern(ws.items.items);
    try a.diff_memo.put(a.gpa, .{ .term = t, .path = p, .gamma = g }, id);
    return id;
}

/// A dictionary's edit read off its value (write-sets.md, amended
/// 2026-10-25): a `node` write of the dictionary carrying its tag, beside the
/// writes below it — `value p{κ}` for the key an `at` names, `value p{*}`
/// for `grow` and `prune`, and a `kept`'s own value writes. `clear` and
/// `replaced` are `value` writes of the dictionary, as a list's are.
fn diffDict(a: *Writes, t: u32, p: u32, g: u32, ws: *WsBuilder) Error!void {
    const base = a.termWord(t, 1);
    const edit: Edit = @fromBackingInt(a.termWord(t, 2));
    const s1 = a.termWord(t, 3);
    const s2 = a.termWord(t, 4);
    if (base != p) {
        if (base == none and edit == .d_clear) return a.wsAdd(ws, .{ .path = p, .kind = .value, .edit = .d_clear });
        return a.wsAdd(ws, .{ .path = p, .kind = .value, .edit = .d_replaced });
    }
    switch (edit) {
        .d_clear, .d_replaced => return a.wsAdd(ws, .{ .path = p, .kind = .value, .edit = edit }),
        else => {},
    }
    try a.wsAdd(ws, .{ .path = p, .kind = .node, .edit = edit, .s1 = s1, .s2 = s2 });
    switch (edit) {
        .d_at_ins, .d_at_del, .d_at_any => {
            const at = (try a.extend(p, .index, s1, 1)) orelse return a.wsAdd(ws, try a.lost(p, t));
            try a.wsAdd(ws, value(at));
        },
        .d_grow, .d_prune => {
            const at = (try a.extend(p, .star, 0, 1)) orelse return a.wsAdd(ws, try a.lost(p, t));
            try a.wsAdd(ws, value(at));
        },
        else => {},
    }
    // Every step's writes below the dictionary stay beside the tag, whatever
    // a sequence made of it (corrected 2026-10-25, the review of #986). An
    // element with no index only carries what the edit read.
    for (0..a.lstElems(t)) |i| {
        const e = a.lstElem(t, @intCast(i));
        if (e.index == none) continue;
        const at: u32 = (if (e.index == sym_star) try a.extend(p, .star, 0, 1) else try a.extend(p, .index, e.index, 1)) orelse {
            try a.wsAdd(ws, try a.lost(p, t));
            continue;
        };
        var sub: std.ArrayList(Write) = .empty;
        defer sub.deinit(a.gpa);
        try a.wsGet(try a.diff(e.term, e.eps, g), &sub, a.gpa);
        for (sub.items) |w| {
            var w2 = w;
            w2.path = try a.rebase(w.path, at);
            if (a.pathLen(w2.path) < a.pathLen(at) + a.pathLen(w.path)) w2.kind = .value;
            try a.wsAdd(ws, w2);
        }
    }
}

fn diffChild(a: *Writes, t: u32, p: u32, kind: PathKind, x: u32, y: u32, g: u32, ws: *WsBuilder) Error!void {
    // The invariant tag reads rest on (write-sets.md, amended 2026-10-09:
    // tag reads, item 3): a write descends through a constructor step only
    // from the `Con` row, which has written `node p` under `Γ ⊢ tag(p) = C`.
    if (std.debug.runtime_safety and kind == .ctor) {
        if (!a.knowsTag(g, p, x)) std.debug.panic("writes: a descent below {d} through a constructor whose tag is not known", .{p});
        const i = ws.at.get(p);
        if (i == null or ws.items.items[i.?].kind != .node) std.debug.panic("writes: a descent below {d} through a constructor with no `node` written there", .{p});
    }
    // Past the depth limit the cap cut it (`extend`): an approximation.
    const q = (try a.extend(p, kind, x, y)) orelse return a.wsAdd(ws, try a.lost(p, t));
    var sub: std.ArrayList(Write) = .empty;
    defer sub.deinit(a.gpa);
    try a.wsGet(try a.diff(t, q, g), &sub, a.gpa);
    for (sub.items) |w| try a.wsAdd(ws, w);
}

fn diffInto(a: *Writes, t: u32, p: u32, g: u32, ws: *WsBuilder) Error!void {
    switch (a.termTag(t)) {
        .same => {
            const q = a.termWord(t, 1);
            if (q == p and !a.hasStarOrUnknown(q)) return;
            // The value a `[*]` or `[?]` path names is one the pass cannot
            // tell is the one already there: an approximation. Another
            // path's value moved here is a whole write, exactly.
            try a.wsAdd(ws, if (q == p) try a.lost(p, t) else value(p));
        },
        .rec => {
            const base = a.termWord(t, 1);
            const rest = a.termWord(t, 2);
            const n = (a.termLen(t) - 3) / 2;
            var extra_fields: ?[]const u32 = null;
            if (base != p) {
                if (base != none) return a.wsAdd(ws, value(p));
                if (rest >= 2) {
                    // B2/N7: every other field of the type at `p` is Fresh.
                    extra_fields = (try a.fieldsAt(p)) orelse return a.wsAdd(ws, try a.lost(p, t));
                }
            }
            try a.wsAdd(ws, .{ .path = p, .kind = .node });
            for (0..n) |i| try a.diffChild(a.termWord(t, @intCast(4 + 2 * i)), p, .field, a.termWord(t, @intCast(3 + 2 * i)), 0, g, ws);
            if (extra_fields) |fields| {
                for (fields) |fld| {
                    var named = false;
                    for (0..n) |i| if (a.termWord(t, @intCast(3 + 2 * i)) == fld) {
                        named = true;
                    };
                    if (named) continue;
                    const q = (try a.extend(p, .field, fld, 0)) orelse return a.wsAdd(ws, try a.lost(p, t));
                    try a.wsAdd(ws, value(q));
                }
            }
        },
        .con => {
            const c = a.termWord(t, 1);
            const n = a.termLen(t) - 2;
            // A constructor of no fields is a whole write, exactly; one whose
            // tag the facts do not know at `p` is the pass's approximation.
            if (n == 0) return a.wsAdd(ws, value(p));
            if (!a.knowsTag(g, p, c)) return a.wsAdd(ws, try a.lost(p, t));
            try a.wsAdd(ws, .{ .path = p, .kind = .node });
            for (0..n) |i| try a.diffChild(a.termWord(t, @intCast(2 + i)), p, .ctor, c, @intCast(i), g, ws);
        },
        .tup => {
            try a.wsAdd(ws, .{ .path = p, .kind = .node });
            for (0..a.termLen(t) - 1) |i| try a.diffChild(a.termWord(t, @intCast(1 + i)), p, .tuple, @intCast(i), 0, g, ws);
        },
        .lst => {
            const base = a.termWord(t, 1);
            const edit: Edit = @fromBackingInt(a.termWord(t, 2));
            if (edit.isDict()) return a.diffDict(t, p, g, ws);
            if (base == p) {
                if (edit != .kept) return a.wsAdd(ws, .{ .path = p, .kind = .value, .edit = edit, .s1 = a.termWord(t, 3), .s2 = a.termWord(t, 4) });
                try a.wsAdd(ws, .{ .path = p, .kind = .node, .edit = .kept });
                for (0..a.lstElems(t)) |i| {
                    const e = a.lstElem(t, @intCast(i));
                    // N2: the element's result diffed against its own root,
                    // and every write rebased to `p[κ]`.
                    const at: u32 = (if (e.index == sym_star) try a.extend(p, .star, 0, 0) else try a.extend(p, .index, e.index, 0)) orelse {
                        try a.wsAdd(ws, try a.lost(p, t));
                        continue;
                    };
                    var sub: std.ArrayList(Write) = .empty;
                    defer sub.deinit(a.gpa);
                    try a.wsGet(try a.diff(e.term, e.eps, g), &sub, a.gpa);
                    for (sub.items) |w| {
                        var w2 = w;
                        w2.path = try a.rebase(w.path, at);
                        if (a.pathLen(w2.path) < a.pathLen(at) + a.pathLen(w.path)) w2.kind = .value;
                        try a.wsAdd(ws, w2);
                    }
                }
                return;
            }
            if (base == none and edit == .clear) return a.wsAdd(ws, .{ .path = p, .kind = .value, .edit = .clear });
            try a.wsAdd(ws, .{ .path = p, .kind = .value, .edit = .replaced });
        },
        .lst_lit => try a.wsAdd(ws, .{ .path = p, .kind = .value, .edit = .replaced }),
        // What the pass could not see into is an approximation.
        .fresh, .app => try a.wsAdd(ws, try a.lost(p, t)),
        .alt => {
            for (0..a.altLen(t)) |i| {
                const it = a.altItem(t, @intCast(i));
                const g2 = (try a.gammaJoin(g, it.gamma)) orelse continue;
                var sub: std.ArrayList(Write) = .empty;
                defer sub.deinit(a.gpa);
                try a.wsGet(try a.diff(it.term, p, g2), &sub, a.gpa);
                for (sub.items) |w| try a.wsAdd(ws, w);
            }
        },
        // A literal, a function and an index guard's `Bool` are values the
        // pass knows: a whole write, exactly. Every tag is named, so a new
        // one is decided here.
        .lit, .fun, .ixeq => try a.wsAdd(ws, value(p)),
    }
}

/// The prefix closure (§2.4): `node` at every proper prefix.
fn closure(a: *Writes, ws: *WsBuilder) Allocator.Error!void {
    ws.at.clearRetainingCapacity();
    for (ws.items.items, 0..) |w, j| try ws.at.put(a.gpa, w.path, @intCast(j));
    var i: usize = 0;
    while (i < ws.items.items.len) : (i += 1) {
        var child = ws.items.items[i].path;
        var q = a.pathParent(child);
        while (q != none) : ({
            child = q;
            q = a.pathParent(q);
        }) {
            if (ws.at.contains(q)) continue;
            // A `node` the closure adds above a constructor step would claim
            // a tag kept that no `Con` row proved (write-sets.md, amended
            // 2026-10-09: tag reads, item 3).
            if (std.debug.runtime_safety and a.pathKind(child) == .ctor) std.debug.panic("writes: the prefix closure would write `node` above a constructor step at {d}", .{q});
            try ws.append(a.gpa, .{ .path = q, .kind = .node });
        }
    }
}

// ---------------------------------------------------------------------------
// The model's type, for §3.4's full-record row (B2, N7)
// ---------------------------------------------------------------------------

const TyRef = struct {
    m: u32,
    inst: u32,
    /// Type arguments, for the declaring type's parameters.
    env: []const TyRef,
};

const Ty = union(enum) {
    record: TyRef,
    tuple: TyRef,
    nominal: struct { m: u32, d: u32, args: []const TyRef },
    other,
};

fn tyResolve(a: *Writes, r0: TyRef) Allocator.Error!Ty {
    var r = r0;
    var fuel: u32 = 64;
    while (fuel > 0) : (fuel -= 1) {
        const b = a.bir(r.m);
        const inst: Inst.Index = @fromBackingInt(r.inst);
        const data = b.instData(inst);
        switch (b.instTag(inst)) {
            .type_var => {
                const info = Bir.TypeVarInfo.unpack(data.rhs);
                if (info.param == Bir.TypeVarInfo.param_none or info.param >= r.env.len) return .other;
                r = r.env[info.param];
            },
            .type_record => return .{ .record = r },
            .type_tuple => return .{ .tuple = r },
            .type_top, .ext_type => {
                const t = a.typeTarget(r.m, inst) orelse return .other;
                return a.tyDecl(t.m, t.d, &.{}) orelse .other;
            },
            .type_app => {
                const head: Inst.Index = @fromBackingInt(data.lhs);
                const t = a.typeTarget(r.m, head) orelse return .other;
                const arg_insts = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
                const args = try a.arena().alloc(TyRef, arg_insts.len);
                for (arg_insts, args) |ai, *x| x.* = .{ .m = r.m, .inst = ai.int(), .env = r.env };
                const decl = a.bir(t.m).decls[t.d];
                if (decl.kind == .type_alias) {
                    const body = decl.annotation.unwrap() orelse return .other;
                    r = .{ .m = t.m, .inst = body.int(), .env = args };
                    continue;
                }
                return .{ .nominal = .{ .m = t.m, .d = t.d, .args = args } };
            },
            else => return .other,
        }
        if (b.instTag(@fromBackingInt(r.inst)) == .type_top or b.instTag(@fromBackingInt(r.inst)) == .ext_type) {}
    }
    return .other;
}

fn tyDecl(a: *Writes, m: u32, d: u32, args: []const TyRef) ?Ty {
    const decl = a.bir(m).decls[d];
    if (decl.kind == .type_alias) {
        const body = decl.annotation.unwrap() orelse return null;
        return a.tyResolve(.{ .m = m, .inst = body.int(), .env = args }) catch null;
    }
    return .{ .nominal = .{ .m = m, .d = d, .args = args } };
}

fn typeTarget(a: *const Writes, m: u32, inst: Inst.Index) ?struct { m: u32, d: u32 } {
    const b = a.bir(m);
    const data = b.instData(inst);
    switch (b.instTag(inst)) {
        .type_top => return .{ .m = m, .d = data.lhs },
        .ext_type => {
            if (data.lhs >= a.in.provenance.len) return null;
            const d = a.in.provenance[data.lhs].typeDecl(data.rhs) orelse return null;
            return .{ .m = data.lhs, .d = d.int() };
        },
        else => return null,
    }
}

/// The type at model path `p`, or null.
fn tyAt(a: *Writes, p: u32) Allocator.Error!?Ty {
    const model = a.model_type orelse return null;
    if (a.rootOf(p) != rho_path) return null;
    return a.tyWalk(try a.tyResolve(model), p);
}

/// The type reached from `ty0`, the type at `p`'s root, along `p`'s steps.
fn tyWalk(a: *Writes, ty0: Ty, p: u32) Allocator.Error!?Ty {
    var ty = ty0;
    var buf: [k_limit + 1]u32 = undefined;
    for (a.steps(p, &buf)) |s| {
        const next: TyRef = switch (a.pathKind(s)) {
            .field => blk: {
                const rr = switch (ty) {
                    .record => |rr| rr,
                    else => return null,
                };
                const b = a.bir(rr.m);
                const fields = b.extraSlice(Bir.inlineRange(b.instData(@fromBackingInt(rr.inst))), Bir.Field);
                for (fields) |fld| {
                    if (@backingInt(b.symbol(fld.name)) == a.pathA(s)) break :blk .{ .m = rr.m, .inst = fld.value.int(), .env = rr.env };
                }
                return null;
            },
            .tuple => blk: {
                const rr = switch (ty) {
                    .tuple => |rr| rr,
                    else => return null,
                };
                const b = a.bir(rr.m);
                const items = b.extraSlice(Bir.inlineRange(b.instData(@fromBackingInt(rr.inst))), Inst.Index);
                if (a.pathA(s) >= items.len) return null;
                break :blk .{ .m = rr.m, .inst = items[a.pathA(s)].int(), .env = rr.env };
            },
            .ctor => blk: {
                const n = switch (ty) {
                    .nominal => |n| n,
                    else => return null,
                };
                const c = a.pathA(s);
                if (a.ctor_module[c] != n.m) return null;
                const ct = a.ctorOf(c);
                const b = a.bir(n.m);
                const arg_types = b.extraSlice(.{ .start = ct.args_start, .end = ct.args_end }, Inst.Index);
                if (a.pathB(s) >= arg_types.len) return null;
                break :blk .{ .m = n.m, .inst = arg_types[a.pathB(s)].int(), .env = n.args };
            },
            .index, .star => blk: {
                const n = switch (ty) {
                    .nominal => |n| n,
                    else => return null,
                };
                // A `Dict`'s key step (write-sets.md, amended 2026-10-25)
                // reaches its value type.
                if (a.pathB(s) == 1) {
                    if (n.args.len != 2 or !std.mem.eql(u8, a.declName(n.m, n.d), "Dict")) return null;
                    break :blk n.args[1];
                }
                if (n.args.len != 1 or !std.mem.eql(u8, a.declName(n.m, n.d), "List")) return null;
                break :blk n.args[0];
            },
            else => return null,
        };
        ty = try a.tyResolve(next);
    }
    return ty;
}

/// The field symbols of the record type at `p`, or null.
fn fieldsAt(a: *Writes, p: u32) Allocator.Error!?[]const u32 {
    const ty = (try a.tyAt(p)) orelse return null;
    const rr = switch (ty) {
        .record => |rr| rr,
        else => return null,
    };
    const b = a.bir(rr.m);
    const fields = b.extraSlice(Bir.inlineRange(b.instData(@fromBackingInt(rr.inst))), Bir.Field);
    const out = try a.arena().alloc(u32, fields.len);
    for (fields, out) |fld, *o| o.* = @backingInt(b.symbol(fld.name));
    return out;
}

// ---------------------------------------------------------------------------
// Markup and holes (§3.6)
// ---------------------------------------------------------------------------

/// The parents under which a hole may be baked (§9.1, amended).
const allowlist = [_][]const u8{
    "div",        "span",   "p",      "h1",      "h2",      "h3",      "h4",      "h5",     "h6",   "li",
    "a",          "button", "label",  "td",      "th",      "caption", "summary", "strong", "em",   "b",
    "i",          "small",  "code",   "section", "article", "header",  "footer",  "nav",    "main", "aside",
    "figcaption", "legend", "option", "dt",      "dd",
};

fn evalMarkup(a: *Writes, f: *Frame, inst: Inst.Index, g: u32) Error!u32 {
    const b = a.bir(f.m);
    const root: Bir.ExtraIndex = @fromBackingInt(b.instData(inst).lhs);
    const saved = a.cur_site;
    defer a.cur_site = saved;
    if (a.ctx.mode == .view and a.isOwn(f.m)) try a.visitSite(f, b.insts.items(.main_token)[inst.int()]);
    var d: u32 = 0;
    try a.walkMarkup(f, root, g, &d, null);
    return a.mkFresh(d);
}

/// One visit of the view walk to a markup root (browser-direct.md §5.2).
fn visitSite(a: *Writes, f: *Frame, token: u32) Allocator.Error!void {
    const gop = try a.site_index.getOrPut(a.gpa, .{ .module = f.m, .token = token });
    if (!gop.found_existing) {
        gop.value_ptr.* = @intCast(a.sites.items.len);
        try a.sites.append(a.gpa, .{ .module = f.m, .token = token });
    }
    const s = &a.sites.items[gop.value_ptr.*];
    s.visits += 1;
    if (a.memo_frames.items.len != 0) (try a.memo_frames.items[a.memo_frames.items.len - 1].sites.getOrPutValue(a.gpa, gop.value_ptr.*, 0)).value_ptr.* += 1;
    if (a.ctx.in_row > 0) s.row = true;
    if (a.ctx.in_list > 0) s.list = true;
    const top = directKey(f.m, f.decl);
    if (std.mem.indexOfScalar(u64, s.holders.items, top) == null) try s.holders.append(a.gpa, top);
    if (a.holders.items.len > 0) {
        const inner = a.holders.items[a.holders.items.len - 1];
        if (std.mem.indexOfScalar(u64, s.holders.items, inner) == null) try s.holders.append(a.gpa, inner);
    }
    a.cur_site = gop.value_ptr.*;
}

fn isEvent(a: *Writes, m: u32, node: u32) bool {
    const dt = a.dispatchOf(m) orelse return false;
    for (dt.markup) |row| {
        if (row.node == node) return row.kind == .event;
    }
    return false;
}

const Parent = struct { name: []const u8, children: []const Bir.ExtraIndex, index: usize };

fn walkMarkup(a: *Writes, f: *Frame, node: Bir.ExtraIndex, g: u32, d: *u32, parent: ?Parent) Error!void {
    const b = a.bir(f.m);
    switch (b.markupKind(node)) {
        .element => {
            const e = b.extraData(node, Bir.MarkupElement);
            for (b.extraSlice(.{ .start = e.items_start, .end = e.items_end }, Bir.ExtraIndex)) |at| {
                const item = b.extraData(at, Bir.MarkupItem);
                const v = item.value.unwrap() orelse continue;
                const r = try a.evalCounted(f, v, g);
                const t = r.term;
                d.* = try a.depsUnion(d.*, try a.deps(t));
                // A handler is no hole, but markup that is a value holds
                // it: what it reads is the markup's (write-sets.md, *a
                // handler's reads*), so a `let` or a value slot holding it
                // is made again when they change.
                if (a.isEvent(f.m, @backingInt(at))) continue;
                try a.recordHole(f, item.token, .attribute, v, t, r.lets, false);
            }
            const children = b.extraSlice(.{ .start = e.children_start, .end = e.children_end }, Bir.ExtraIndex);
            const name = a.in.interner.slice(b.symbol(e.name));
            for (children, 0..) |c, i| try a.walkMarkup(f, c, g, d, .{ .name = name, .children = children, .index = i });
        },
        .fragment => {
            const fr = b.extraData(node, Bir.MarkupFragment);
            for (b.extraSlice(.{ .start = fr.children_start, .end = fr.children_end }, Bir.ExtraIndex)) |c| try a.walkMarkup(f, c, g, d, null);
        },
        .text => {},
        .hole => {
            const h = b.extraData(node, Bir.MarkupHole);
            // What the hole's value calls is walked on the call path this
            // hole extends (write-sets.md, *a hole's facts per call*).
            const outer = a.ctx.call_path;
            const outer_guarded = a.ctx.guarded;
            defer a.ctx.guarded = outer_guarded;
            if (a.ctx.mode == .view) a.enterPath(try a.extendPath(outer, f.m, h.token));
            const saved_entry = a.entry_call;
            a.entry_call = if (a.ctx.mode == .view and b.instTag(h.value) == .call) .{ .module = f.m, .inst = h.value.int() } else null;
            if (a.entry_call != null) try a.hole_calls.put(a.gpa, (@as(u64, f.m) << 32) | h.token, h.value.int());
            const r = a.evalCounted(f, h.value, g) catch |err| {
                a.entry_call = saved_entry;
                a.ctx.call_path = outer;
                return err;
            };
            const t = r.term;
            const entry = a.entry_call;
            a.entry_call = saved_entry;
            a.ctx.call_path = outer;
            if (entry != null) try a.recordEdge(f, h.token, t, r.lets);
            d.* = try a.depsUnion(d.*, try a.deps(t));
            var alone = false;
            if (parent) |par| {
                alone = for (allowlist) |n| {
                    if (std.mem.eql(u8, n, par.name)) break true;
                } else false;
                // Its two neighbours alone, not a scan of every sibling: a
                // page of n holes in one element was quadratic (#3280).
                if (par.index > 0 and b.markupKind(par.children[par.index - 1]) != .element) alone = false;
                if (par.index + 1 < par.children.len and b.markupKind(par.children[par.index + 1]) != .element) alone = false;
            }
            try a.recordHole(f, h.token, .child, h.value, t, r.lets, alone);
        },
        .component => {
            const c = b.extraData(node, Bir.MarkupComponent);
            // What the props and the component's body run is the edge's
            // to watch, as a hole's value's is the hole's (`evalCounted`).
            const saved_lets = a.let_reads;
            a.let_reads = 0;
            a.let_depth += 1;
            defer a.let_depth -= 1;
            errdefer a.let_reads = saved_lets;
            const callee = try a.eval(f, c.callee, g);
            var pairs: std.ArrayList([2]u32) = .empty;
            defer pairs.deinit(a.gpa);
            for (b.extraSlice(.{ .start = c.props_start, .end = c.props_end }, Bir.ExtraIndex)) |at| {
                const item = b.extraData(at, Bir.MarkupItem);
                const v = if (item.value.unwrap()) |vi| try a.eval(f, vi, g) else try a.freshEmpty();
                if (item.name.unwrap() != null) try pairs.append(a.gpa, .{ @backingInt(b.symbol(item.name)), v });
            }
            var cd: u32 = 0;
            for (b.extraSlice(.{ .start = c.children_start, .end = c.children_end }, Bir.ExtraIndex)) |ch| try a.walkMarkup(f, ch, g, &cd, null);
            const props = if (c.spread.unwrap()) |s| try a.recordUpdate(try a.eval(f, s, g), pairs.items) else try a.mkRec(none, 2 + cd, pairs.items);
            // The component's markup is walked on the call path this node
            // extends (write-sets.md, *a hole's facts per call*).
            const outer = a.ctx.call_path;
            const outer_guarded = a.ctx.guarded;
            defer a.ctx.guarded = outer_guarded;
            if (a.ctx.mode == .view) a.enterPath(try a.extendPath(outer, f.m, c.token));
            const r = a.apply(callee, &.{props}, g) catch |err| {
                a.ctx.call_path = outer;
                return err;
            };
            a.ctx.call_path = outer;
            const lets = (try a.counted(saved_lets, r)).lets;
            try a.recordEdge(f, c.token, r, lets);
            d.* = try a.depsUnion(d.*, try a.deps(r));
        },
        .@"for", .show => {
            const fm = b.extraData(node, Bir.MarkupForm);
            // What the form's list, fallback, key and rows run is its edge's
            // to watch (`evalCounted`).
            const saved_lets = a.let_reads;
            a.let_reads = 0;
            a.let_depth += 1;
            defer a.let_depth -= 1;
            errdefer a.let_reads = saved_lets;
            var entry_deps: u32 = 0;
            var list: u32 = try a.freshEmpty();
            if (fm.list.unwrap()) |l| {
                const r = try a.evalCounted(f, l, g);
                list = r.term;
                entry_deps = try a.depsUnion(entry_deps, try a.deps(list));
                d.* = try a.depsUnion(d.*, try a.deps(list));
                try a.recordHole(f, fm.token, .each, l, list, r.lets, false);
                const form: Form = if (b.markupKind(node) == .show) .show else if (fm.mode == .literal_false) .for_positional else .for_keyed;
                try a.noteEach(f, fm.token, form, list);
            }
            const is_show = b.markupKind(node) == .show;
            if (fm.fallback.unwrap()) |fb| {
                const fr = try a.evalCounted(f, fb, g);
                const ft = fr.term;
                entry_deps = try a.depsUnion(entry_deps, try a.deps(ft));
                d.* = try a.depsUnion(d.*, try a.deps(ft));
                // A `Show`'s fallback is one of its arms: what it reads is
                // the `Show`'s too (write-sets.md, *a `Show`'s arms*).
                if (is_show and fm.list.unwrap() != null) try a.recordHole(f, fm.token, .each, fm.list.unwrap().?, ft, fr.lets, false);
            }
            if (fm.row == Bir.none_extra) {
                const t = try a.mkFresh(entry_deps);
                try a.recordEdge(f, fm.token, t, (try a.counted(saved_lets, t)).lets);
                return;
            }
            const row = b.extraData(@fromBackingInt(fm.row), Bir.MarkupRow);
            const fun = try a.eval(f, row.function, g);
            const is_for = b.markupKind(node) == .@"for";
            // A `For` row's item is a root of its own, anchored to the
            // list's `[*]` as a callback's element root is, so a read through
            // it is known to be the row's own (write-sets.md, amended
            // 2026-10-09 for S2): a write at `p[κ]` changes it in row `κ`
            // only. A `Show`'s value is the `Just`'s payload, as before.
            const depth: u8 = @intCast(@min(a.ctx.in_row + 1, std.math.maxInt(u8)));
            const item_root: u32 = if (is_for) blk: {
                const r = if (a.listBase(list)) |p|
                    try a.mintRoot(.eps, (try a.extend(p, .star, 0, 0)) orelse p, false)
                else
                    try a.mintRoot(.eps, try a.deps(list), true);
                a.root_row.items[a.pathA(r)] = depth;
                break :blk r;
            } else none;
            const item = if (is_for) try a.mkSame(item_root) else try a.proj(list, .ctor, a.ctor_just, 0);
            // A keyed row's key path (§8.1's static-key), anchored.
            var key_path: u32 = none;
            if (is_for) if (fm.keyed.unwrap()) |k| if (fm.mode == .key_function) {
                const kf = try a.eval(f, k, g);
                const kv = try a.apply(kf, &.{item}, g);
                if (a.termTag(kv) == .same) {
                    var anchored: std.ArrayList(u32) = .empty;
                    defer anchored.deinit(a.gpa);
                    try a.anchorPath(a.termWord(kv, 1), &anchored, 0);
                    if (anchored.items.len == 1) key_path = anchored.items[0];
                }
            };
            const saved = a.ctx.row_key;
            a.ctx.row_key = key_path;
            defer a.ctx.row_key = saved;
            const saved_each = a.ctx.each;
            const saved_veach = a.ctx.veach;
            const saved_item = a.ctx.row_item;
            if (is_for) {
                a.ctx.each = if (fm.list.unwrap() != null) (a.hole_index.get(.{ .module = f.m, .token = fm.token }) orelse none) else none;
                a.ctx.veach = if (fm.list.unwrap() != null) (a.vhole_index.get(.{ .module = f.m, .token = fm.token, .path = a.ctx.call_path }) orelse none) else none;
                a.ctx.row_item = item_root;
                if (a.ctx.each != none and a.ctx.mode == .view) {
                    var ev = a.holes.items[a.ctx.each].blank();
                    defer ev.deinit(a.gpa);
                    ev.key_path = key_path;
                    try a.positionVisit(a.ctx.each, &ev);
                }
                if (a.ctx.veach != none and a.ctx.mode == .view) {
                    try a.touch();
                    const eh = &a.vholes.items[a.ctx.veach];
                    if (eh.key_path == HoleAcc.unvisited) eh.key_path = key_path else if (eh.key_path != key_path) eh.key_path = none;
                }
            }
            defer {
                a.ctx.each = saved_each;
                a.ctx.veach = saved_veach;
                a.ctx.row_item = saved_item;
            }
            const arity = if (a.termTag(fun) == .fun) a.funArity(fun) else 1;
            const index = try a.mkFresh(try a.deps(list));
            const args = [_]u32{ item, index };
            if (is_for) a.ctx.in_row += 1;
            defer if (is_for) {
                a.ctx.in_row -= 1;
            };
            const body = try a.applyCounted(fun, args[0..@min(arity, 2)], g);
            const r = body.term;
            entry_deps = try a.depsUnion(entry_deps, try a.deps(r));
            // The entry belongs to the enclosing row, never its own rows.
            a.ctx.veach = saved_veach;
            const inner_depth = a.ctx.in_row;
            {
                defer a.ctx.in_row = inner_depth;
                if (is_for) a.ctx.in_row -= 1;
                const t = try a.mkFresh(entry_deps);
                try a.recordEdge(f, fm.token, t, (try a.counted(saved_lets, t)).lets);
                // A `Show` keyed by identity: what its value's identity reads
                // alone, the `Just`'s payload, as the edge's selector. A key
                // whose writes conflict with it may make the payload another
                // object (§1.3), so its body is a new one (write-sets.md,
                // amended 2026-11-27, *a `Show` keyed by identity*).
                if (is_show and fm.mode == .literal_true) try a.recordEdgeSelector(f, fm.token, item);
            }
            d.* = try a.depsUnion(d.*, try a.deps(r));
            // A `Show`'s body is its other arm (*a `Show`'s arms*).
            if (is_show and fm.list.unwrap() != null) try a.recordHole(f, fm.token, .each, fm.list.unwrap().?, r, body.lets, false);
        },
    }
}

/// The model paths a value reads (§3.6): its dependencies, with each
/// callback root replaced by the list position it stands for.
fn anchors(a: *Writes, t: u32, out: *std.ArrayList(u32)) Error!void {
    const d = try a.deps(t);
    for (0..a.deps_t.len(d)) |i| try a.anchorPath(a.deps_t.word(d, i), out, 0);
}

fn anchorPath(a: *Writes, p: u32, out: *std.ArrayList(u32), depth: u32) Error!void {
    const root = a.rootOf(p);
    switch (a.pathKind(root)) {
        .omega => if (std.mem.indexOfScalar(u32, out.items, p) == null) try out.append(a.gpa, p),
        .rho => {
            if (std.mem.indexOfScalar(u32, out.items, p) == null) try out.append(a.gpa, p);
            // `ρ.rows[model.sel]` also reads `ρ.sel`: which element is shown
            // is what the index says (write-sets.md §3.6, amended
            // 2026-10-09 for S0).
            if (depth > 16) return;
            var buf: [k_limit + 1]u32 = undefined;
            for (a.steps(p, &buf)) |s| {
                if (a.pathKind(s) != .index or a.symKind(a.pathA(s)) != .expr) continue;
                const d = try a.deps(a.symWord(a.pathA(s), 3));
                for (0..a.deps_t.len(d)) |i| try a.anchorPath(a.deps_t.word(d, i), out, depth + 1);
            }
        },
        .eps, .iota => {
            if (depth > 16) return a.anchorPath(rho_path, out, depth);
            const id = a.pathA(root);
            if (a.root_control.items[id] and !a.resolve_view_controls) {
                if (std.mem.indexOfScalar(u32, out.items, root) == null) try out.append(a.gpa, root);
                return;
            }
            const base = a.root_base.items[id];
            if (a.root_base_is_deps.items[id]) {
                for (0..a.deps_t.len(base)) |i| try a.anchorPath(a.deps_t.word(base, i), out, depth + 1);
                return;
            }
            if (a.pathKind(root) == .iota) return a.anchorPath(base, out, depth + 1);
            try a.anchorPath(try a.rebase(p, base), out, depth + 1);
        },
        else => {},
    }
}

/// `anchors`, with each anchored read's bound depth (write-sets.md, amended
/// 2026-10-09 for S2): how many enclosing `For` rows the read came through
/// the item root of. Through a row's item root, the read is that row's —
/// and its enclosing rows', since the item's base is anchored through them;
/// through a callback's element root, only what the callback's list was
/// bound through; through ρ, nothing.
fn anchorsBound(a: *Writes, t: u32, out: *std.ArrayList(u32), bounds: *std.ArrayList(u8)) Error!void {
    const d = try a.deps(t);
    for (0..a.deps_t.len(d)) |i| try a.anchorPathBound(a.deps_t.word(d, i), out, bounds, 0, 0);
}

fn anchorPathBound(a: *Writes, p: u32, out: *std.ArrayList(u32), bounds: *std.ArrayList(u8), bound: u8, depth: u32) Error!void {
    const root = a.rootOf(p);
    switch (a.pathKind(root)) {
        .omega => try a.addBound(out, bounds, p, 0),
        .rho => {
            try addBound(a, out, bounds, p, bound);
            if (depth > 16) return;
            var buf: [k_limit + 1]u32 = undefined;
            for (a.steps(p, &buf)) |s| {
                if (a.pathKind(s) != .index or a.symKind(a.pathA(s)) != .expr) continue;
                // The index's own reads are the model's, bound to no row.
                const dd = try a.deps(a.symWord(a.pathA(s), 3));
                for (0..a.deps_t.len(dd)) |i| try a.anchorPathBound(a.deps_t.word(dd, i), out, bounds, 0, depth + 1);
            }
        },
        .eps, .iota => {
            if (depth > 16) return a.anchorPathBound(rho_path, out, bounds, 0, depth);
            const id = a.pathA(root);
            if (a.root_control.items[id] and !a.resolve_view_controls) {
                try a.addBound(out, bounds, root, 0);
                return;
            }
            const base = a.root_base.items[id];
            const b = @max(bound, a.root_row.items[id]);
            if (a.root_base_is_deps.items[id]) {
                for (0..a.deps_t.len(base)) |i| try a.anchorPathBound(a.deps_t.word(base, i), out, bounds, b, depth + 1);
                return;
            }
            if (a.pathKind(root) == .iota) return a.anchorPathBound(base, out, bounds, b, depth + 1);
            try a.anchorPathBound(try a.rebase(p, base), out, bounds, b, depth + 1);
        },
        else => {},
    }
}

/// Add read `p` bound `b` deep, or lower the bound an earlier one had.
fn addBound(a: *Writes, out: *std.ArrayList(u32), bounds: *std.ArrayList(u8), p: u32, b: u8) Allocator.Error!void {
    if (std.mem.indexOfScalar(u32, out.items, p)) |i| {
        bounds.items[i] = @min(bounds.items[i], b);
        return;
    }
    try out.append(a.gpa, p);
    try bounds.append(a.gpa, b);
}

/// Whether the hole's expression is exactly a model path (§9.1:
/// `tree.pathOf`, a local read through field and tuple accesses).
fn isPathExpr(a: *Writes, m: u32, inst: Inst.Index) bool {
    const b = a.bir(m);
    return switch (b.instTag(inst)) {
        .local => true,
        .field_access, .tuple_index => a.isPathExpr(m, @fromBackingInt(b.instData(inst).lhs)),
        else => false,
    };
}

fn recordEdge(a: *Writes, f: *Frame, token: u32, t: u32, lets: u32) Error!void {
    if (a.ctx.mode != .view or !a.isOwn(f.m)) return;
    try a.touch();
    const gop = try a.vedge_index.getOrPut(a.gpa, .{ .module = f.m, .token = token, .path = a.ctx.call_path });
    if (!gop.found_existing) {
        gop.value_ptr.* = @intCast(a.vedges.items.len);
        try a.vedges.append(a.gpa, .{ .module = f.m, .token = token, .kind = .child, .alone = false, .site = a.cur_site, .path = a.ctx.call_path, .literal_ok = false, .in_row = a.ctx.in_row > 0, .list = a.ctx.veach, .row_path = none, .key_path = none });
    }
    const edge = &a.vedges.items[gop.value_ptr.*];
    var reads: std.ArrayList(u32) = .empty;
    defer reads.deinit(a.gpa);
    var bounds: std.ArrayList(u8) = .empty;
    defer bounds.deinit(a.gpa);
    try a.anchorsBound(t, &reads, &bounds);
    for (reads.items, bounds.items) |r, bound| try a.addBound(&edge.reads, &edge.bound, r, bound);
    try a.accumulateLets(edge, lets);
}

/// The selector of the edge `recordEdge` recorded at `token` on this call
/// path: the anchored reads of `t` alone (`Hole.selector`), apart from the
/// edge's own reads.
fn recordEdgeSelector(a: *Writes, f: *Frame, token: u32, t: u32) Error!void {
    if (a.ctx.mode != .view or !a.isOwn(f.m)) return;
    try a.touch();
    const at = a.vedge_index.get(.{ .module = f.m, .token = token, .path = a.ctx.call_path }) orelse return;
    const edge = &a.vedges.items[at];
    edge.sel = .branch;
    var reads: std.ArrayList(u32) = .empty;
    defer reads.deinit(a.gpa);
    var bounds: std.ArrayList(u8) = .empty;
    defer bounds.deinit(a.gpa);
    try a.anchorsBound(t, &reads, &bounds);
    for (reads.items, bounds.items) |r, bound| try a.addBound(&edge.sel_reads, &edge.sel_bound, r, bound);
}

fn recordArgument(a: *Writes, f: *Frame, token: u32, t: u32) Error!void {
    if (a.ctx.mode != .view or !a.isOwn(f.m)) return;
    try a.touch();
    const gop = try a.varg_index.getOrPut(a.gpa, .{ .module = f.m, .token = token, .path = a.ctx.call_path });
    if (!gop.found_existing) {
        gop.value_ptr.* = @intCast(a.vargs.items.len);
        try a.vargs.append(a.gpa, .{ .module = f.m, .token = token, .kind = .child, .alone = false, .site = a.cur_site, .path = a.ctx.call_path, .literal_ok = false, .in_row = a.ctx.in_row > 0, .list = a.ctx.veach, .row_path = none, .key_path = none });
    }
    const edge = &a.vargs.items[gop.value_ptr.*];
    var reads: std.ArrayList(u32) = .empty;
    defer reads.deinit(a.gpa);
    var bounds: std.ArrayList(u8) = .empty;
    defer bounds.deinit(a.gpa);
    try a.anchorsBound(t, &reads, &bounds);
    for (reads.items, bounds.items) |r, bound| try a.addBound(&edge.reads, &edge.bound, r, bound);
}

fn recordHole(a: *Writes, f: *Frame, token: u32, kind: HoleKind, inst: Inst.Index, t: u32, lets: u32, alone: bool) Error!void {
    if (a.ctx.mode != .view) return;
    if (!a.isOwn(f.m)) return;
    try a.touch();
    const gop = try a.hole_index.getOrPut(a.gpa, .{ .module = f.m, .token = token });
    if (!gop.found_existing) {
        gop.value_ptr.* = @intCast(a.holes.items.len);
        try a.holes.append(a.gpa, .{ .module = f.m, .token = token, .kind = kind, .alone = alone, .site = a.cur_site });
    }
    {
        // One visit's facts, then added to the hole's (`mergeHole`): what a
        // shared call adds again (`memoReplay`).
        var ev = a.holes.items[gop.value_ptr.*].blank();
        defer ev.deinit(a.gpa);
        try a.accumulate(&ev, f, kind, inst, t, a.ctx.each, false);
        try a.accumulateLets(&ev, lets);
        try a.positionVisit(gop.value_ptr.*, &ev);
    }
    // Once per call path too (write-sets.md, *a hole's facts per call*).
    const vgop = try a.vhole_index.getOrPut(a.gpa, .{ .module = f.m, .token = token, .path = a.ctx.call_path });
    if (!vgop.found_existing) {
        vgop.value_ptr.* = @intCast(a.vholes.items.len);
        try a.vholes.append(a.gpa, .{ .module = f.m, .token = token, .kind = kind, .alone = alone, .site = a.cur_site, .path = a.ctx.call_path });
    }
    try a.accumulate(&a.vholes.items[vgop.value_ptr.*], f, kind, inst, t, a.ctx.veach, true);
    try a.accumulateLets(&a.vholes.items[vgop.value_ptr.*], lets);
}

/// A constant `let` of the view walk, its value `t` at value instruction
/// `inst`: its reads, once per call path, as a hole's are (`Program.vlets`),
/// and `lets`, those of the bindings its value's evaluation ran.
fn recordLet(a: *Writes, f: *Frame, inst: Inst.Index, t: u32, lets: u32) Error!void {
    if (a.ctx.mode != .view) return;
    if (!a.isOwn(f.m)) return;
    try a.touch();
    const gop = try a.vlet_index.getOrPut(a.gpa, .{ .module = f.m, .token = inst.int(), .path = a.ctx.call_path });
    if (!gop.found_existing) {
        gop.value_ptr.* = @intCast(a.vlets.items.len);
        try a.vlets.append(a.gpa, .{ .module = f.m, .token = inst.int(), .kind = .child, .alone = false, .site = a.cur_site, .path = a.ctx.call_path });
    }
    try a.accumulate(&a.vlets.items[gop.value_ptr.*], f, .child, inst, t, a.ctx.veach, true);
    try a.accumulateLets(&a.vlets.items[gop.value_ptr.*], lets);
}

/// A value's term and the reads of the effects its evaluation ran
/// (`let_reads`): an effect is run where the value is even when the term
/// drops it, so what it reads is the value's site's to watch, or the site
/// runs it at the first pass alone (`browser-inline.md` §8.2, amended
/// 2026-12-26). The enclosing count keeps them too.
const Counted = struct { term: u32, lets: u32 };

fn evalCounted(a: *Writes, f: *Frame, inst: Inst.Index, g: u32) Error!Counted {
    const saved = a.let_reads;
    a.let_reads = 0;
    a.let_depth += 1;
    defer a.let_depth -= 1;
    errdefer a.let_reads = saved;
    const t = try a.eval(f, inst, g);
    return a.counted(saved, t);
}

/// `evalCounted` of an application: a `Show`'s body.
fn applyCounted(a: *Writes, fun: u32, args: []const u32, g: u32) Error!Counted {
    const saved = a.let_reads;
    a.let_reads = 0;
    a.let_depth += 1;
    defer a.let_depth -= 1;
    errdefer a.let_reads = saved;
    const t = try a.apply(fun, args, g);
    return a.counted(saved, t);
}

/// The end of an `evalCounted` whose value is `t`: what it counted, kept
/// in the enclosing one's count too when there is one.
fn counted(a: *Writes, saved: u32, t: u32) Error!Counted {
    const lets = a.let_reads;
    a.let_reads = if (a.let_depth > 1) try a.depsUnion(saved, lets) else 0;
    return .{ .term = t, .lets = lets };
}

/// A call at `site` of module `site_m` whose callee the view walk does
/// not enter, its arguments `args`: counted when the checker marks the
/// call impure or suspending, `Debug`'s included. What the effect reads is
/// what it is handed, and a term may drop it — `Debug.log`'s message, an
/// argument a callee ignores. A pure call adds nothing: a site watches no
/// more than it did where nothing it runs has an effect.
fn entersTop(a: *Writes, m: u32, d: u32, n_args: usize) bool {
    const decl = a.bir(m).decls[d];
    return a.ctx.mode == .view and a.isOwn(m) and decl.kind.isValue() and decl.kind != .foreign_value and decl.params > 0 and n_args == decl.params;
}

/// Whether `apply` walks function term `fun` applied to `n_args`
/// arguments: a lambda or a local function (`applyClosure` counts the
/// calls it stops at), a constructor, or a function `callTop` enters.
fn entersFun(a: *Writes, fun: u32, n_args: usize) bool {
    if (a.termTag(fun) != .fun) return false;
    const kind: FunKind = @fromBackingInt(a.termWord(fun, 1));
    return switch (kind) {
        .lambda, .letdef, .ctor => true,
        .top => a.entersTop(a.termWord(fun, 2), a.termWord(fun, 3), n_args),
    };
}

fn countCall(a: *Writes, site_m: u32, site: Inst.Index, args: []const u32) Error!void {
    if (a.ctx.mode != .view or a.let_depth == 0) return;
    const dispatch = a.dispatchOf(site_m) orelse return;
    const at = dispatch.effectAt(site);
    if (!at.impure and at.own == .no) return;
    for (args) |t| a.let_reads = try a.depsUnion(a.let_reads, try a.deps(t));
}

/// A call the view walk stops entering — a recursive one, one past the
/// depth cap, one whose arity is not the function's — of a function whose
/// body, `body` of module `m`, may have an effect: its arguments' reads,
/// as `countCall` counts them.
fn countUnentered(a: *Writes, m: u32, body: Inst.Index, args: []const u32) Error!void {
    if (a.ctx.mode != .view or a.let_depth == 0) return;
    if (!try a.mayHaveEffect(m, body)) return;
    for (args) |t| a.let_reads = try a.depsUnion(a.let_reads, try a.deps(t));
}

/// The choice `s` of a construct at `inst` of module `m` — a `?`'s
/// operand, the left of `&&` or `||`; a `case` counts what its patterns
/// read — counted when what it chooses may have an effect: whether the
/// effect runs is read there, and a term may drop it.
fn countChoice(a: *Writes, m: u32, inst: Inst.Index, s: u32) Error!void {
    if (!try a.choiceCounts(m, inst)) return;
    a.let_reads = try a.depsUnion(a.let_reads, try a.deps(s));
}

/// Whether a choice at `inst` of module `m` counts: in a site's count,
/// with an effect under it.
fn choiceCounts(a: *Writes, m: u32, inst: Inst.Index) Error!bool {
    if (a.ctx.mode != .view or a.let_depth == 0) return false;
    return a.mayHaveEffect(m, inst);
}

/// Whether evaluating `inst` of module `m` may have an effect: a call
/// under it, outside any function it makes, that the checker marks impure
/// or suspending, `Debug`'s included (`MarkupTree.impure`'s question).
fn mayHaveEffect(a: *Writes, m: u32, inst: Inst.Index) Allocator.Error!bool {
    return a.effectUnder(m, inst, 0, false);
}

/// `mayHaveEffect` including the functions `inst` makes: for a `?`, which
/// may sit in a local function the declaration hands back uncalled.
fn mayHaveEffectDeep(a: *Writes, m: u32, inst: Inst.Index) Allocator.Error!bool {
    return a.effectUnder(m, inst, 0, true);
}

fn effectUnder(a: *Writes, m: u32, inst: Inst.Index, depth: u32, deep: bool) Allocator.Error!bool {
    const key = (@as(u64, @intFromBool(deep)) << 63) | (@as(u64, m) << 32) | inst.int();
    if (a.effect_memo.get(key)) |known| return known;
    // Too deep to walk: may, which counts more reads, never fewer.
    if (depth > 256) return true;
    const dispatch = a.dispatchOf(m) orelse return true;
    const b = a.bir(m);
    const found = found: switch (b.instTag(inst)) {
        .lambda => if (deep) try a.operandsEffect(m, inst, depth, deep) else false,
        .let_def => {
            const def = b.extraData(@fromBackingInt(b.instData(inst).lhs), Bir.LetDef);
            if (!deep and def.params_end != def.params_start) break :found false;
            break :found try a.operandsEffect(m, inst, depth, deep);
        },
        .call, .method_call, .type_dispatch => {
            const site = dispatch.effectAt(inst);
            if (site.impure or site.own != .no) break :found true;
            break :found try a.operandsEffect(m, inst, depth, deep);
        },
        else => try a.operandsEffect(m, inst, depth, deep),
    };
    try a.effect_memo.put(a.gpa, key, found);
    return found;
}

fn operandsEffect(a: *Writes, m: u32, inst: Inst.Index, depth: u32, deep: bool) Allocator.Error!bool {
    var ops: std.ArrayList(Inst.Index) = .empty;
    defer ops.deinit(a.gpa);
    try Bir.operands(a.bir(m), a.gpa, inst, &ops);
    for (ops.items) |o| if (try a.effectUnder(m, o, depth + 1, deep)) return true;
    return false;
}

/// Visit `ev` (a `HoleAcc.blank` one visit made) of hole `hi` by position:
/// into the hole's facts, and into the shared call being walked.
fn positionVisit(a: *Writes, hi: u32, ev: *const HoleAcc) Allocator.Error!void {
    try a.mergeHole(&a.holes.items[hi], ev);
    if (a.memo_frames.items.len == 0) return;
    // A path another call's walk would name with a root of its own.
    for ([_]u32{ ev.row_path, ev.each_path, ev.key_path }) |p| {
        if (p == none or p == HoleAcc.unvisited) continue;
        const k = a.pathKind(a.rootOf(p));
        if (k == .eps or k == .iota) for (a.memo_frames.items) |*fr| {
            fr.impure = true;
        };
    }
    try a.frameHole(hi, ev);
}

fn frameHole(a: *Writes, hi: u32, ev: *const HoleAcc) Allocator.Error!void {
    if (a.memo_frames.items.len == 0) return;
    const fr = &a.memo_frames.items[a.memo_frames.items.len - 1];
    const gop = try fr.holes.getOrPut(a.gpa, hi);
    if (!gop.found_existing) gop.value_ptr.* = a.holes.items[hi].blank();
    try a.mergeHole(gop.value_ptr, ev);
}

/// Add `s`, the facts of visits made in order from none (`HoleAcc.blank`),
/// to `h`'s: what those visits would have made of `h` one by one.
fn mergeHole(a: *Writes, h: *HoleAcc, s: *const HoleAcc) Allocator.Error!void {
    for (s.reads.items, s.bound.items) |r, bd| try a.addBound(&h.reads, &h.bound, r, bd);
    if (s.sel != .unvisited and h.sel != .other) {
        for (s.sel_reads.items, s.sel_bound.items) |r, bd| try a.addBound(&h.sel_reads, &h.sel_bound, r, bd);
        h.sel = s.sel;
    }
    const join = struct {
        fn of(x: u32, y: u32) u32 {
            if (y == HoleAcc.unvisited) return x;
            if (x == HoleAcc.unvisited) return y;
            return if (x == y) x else none;
        }
    }.of;
    h.list = join(h.list, s.list);
    h.row_path = join(h.row_path, s.row_path);
    h.each_path = join(h.each_path, s.each_path);
    h.key_path = join(h.key_path, s.key_path);
    if (s.literal_path != HoleAcc.unvisited) {
        if (!s.literal_ok or (h.literal_path != HoleAcc.unvisited and h.literal_path != s.literal_path)) h.literal_ok = false;
        if (h.literal_path == HoleAcc.unvisited) h.literal_path = s.literal_path;
    } else if (!s.literal_ok) h.literal_ok = false;
    if (s.lit_term != none) h.lit_term = s.lit_term;
    if (!s.in_row) h.in_row = false;
    for (s.key_paths.items) |k| if (std.mem.indexOfScalar(u32, h.key_paths.items, k) == null) try h.key_paths.append(a.gpa, k);
    if (s.form != .none) h.form = s.form;
}

/// The reads of deps `d` into hole `h`'s, as `accumulate` adds a term's.
fn accumulateLets(a: *Writes, h: *HoleAcc, d: u32) Error!void {
    if (a.deps_t.len(d) == 0) return;
    var reads: std.ArrayList(u32) = .empty;
    defer reads.deinit(a.gpa);
    var bounds: std.ArrayList(u8) = .empty;
    defer bounds.deinit(a.gpa);
    for (0..a.deps_t.len(d)) |i| try a.anchorPathBound(a.deps_t.word(d, i), &reads, &bounds, 0, 0);
    for (reads.items, bounds.items) |r, bd| try a.addBound(&h.reads, &h.bound, r, bd);
}

/// One visit's facts into a hole's: its reads and their bound depths, its
/// list, its row path, bake eligibility, its key paths. `each` is the
/// innermost `For`'s `each` hole in the hole's own list; `per_path`, a hole
/// per call path, which bakes any literal the visit computed (write-sets.md,
/// *a hole's facts per call*).
fn accumulate(a: *Writes, h: *HoleAcc, f: *Frame, kind: HoleKind, inst: Inst.Index, t: u32, each: u32, per_path: bool) Error!void {
    var reads: std.ArrayList(u32) = .empty;
    defer reads.deinit(a.gpa);
    var bounds: std.ArrayList(u8) = .empty;
    defer bounds.deinit(a.gpa);
    try a.anchorsBound(t, &reads, &bounds);
    for (reads.items, bounds.items) |r, bd| {
        if (std.mem.indexOfScalar(u32, h.reads.items, r)) |i| {
            h.bound.items[i] = @min(h.bound.items[i], bd);
        } else {
            try h.reads.append(a.gpa, r);
            try h.bound.append(a.gpa, bd);
        }
    }
    // A branch hole: what choosing its arm reads, apart from what the arms
    // read (`Hole.selector`).
    if (h.sel != .other) {
        if (kind == .child and a.bir(f.m).instTag(inst) == .case and a.termTag(t) == .alt) {
            h.sel = .branch;
            reads.clearRetainingCapacity();
            bounds.clearRetainingCapacity();
            const sd = try a.selectorDeps(t, 0);
            for (0..a.deps_t.len(sd)) |i| try a.anchorPathBound(a.deps_t.word(sd, i), &reads, &bounds, 0, 0);
            for (reads.items, bounds.items) |r, bd| {
                if (std.mem.indexOfScalar(u32, h.sel_reads.items, r)) |i| {
                    h.sel_bound.items[i] = @min(h.sel_bound.items[i], bd);
                } else {
                    try h.sel_reads.append(a.gpa, r);
                    try h.sel_bound.append(a.gpa, bd);
                }
            }
        } else h.sel = .other;
    }
    // The innermost `For` whose row holds it (an `each` hole is recorded
    // before its own row is walked, so this is the `For` around its own).
    if (h.list == HoleAcc.unvisited) h.list = each else if (h.list != each) h.list = none;
    // Exactly a path of the innermost row's item (K3's per-row text).
    var rp: u32 = none;
    if ((kind == .child or kind == .attribute) and a.ctx.row_item != none and a.isPathExpr(f.m, inst) and a.termTag(t) == .same and a.rootOf(a.termWord(t, 1)) == a.ctx.row_item) {
        var anchored: std.ArrayList(u32) = .empty;
        defer anchored.deinit(a.gpa);
        try a.anchorPath(a.termWord(t, 1), &anchored, 0);
        if (anchored.items.len == 1) rp = anchored.items[0];
    }
    if (h.row_path == HoleAcc.unvisited) h.row_path = rp else if (h.row_path != rp) h.row_path = none;
    // Bake eligibility, per visit.
    const b = a.bir(f.m);
    var lp: u32 = none - 1;
    if ((kind == .child or kind == .attribute) and a.isPathExpr(f.m, inst) and a.termTag(t) == .same and a.rootOf(a.termWord(t, 1)) == rho_path) {
        lp = a.termWord(t, 1);
    } else if (kind == .child and b.instTag(inst) == .string) {
        lp = HoleAcc.string_literal;
        h.lit_term = t;
    } else if (per_path and (kind == .child or kind == .attribute) and a.isPathExpr(f.m, inst) and a.termTag(t) == .lit) {
        // A literal argument a helper's parameter is bound to, read as a
        // path, on the one visit a path has.
        lp = HoleAcc.string_literal;
        h.lit_term = t;
    }
    if (lp == none - 1) h.literal_ok = false;
    if (h.literal_path == HoleAcc.unvisited) h.literal_path = lp else if (h.literal_path != lp) h.literal_ok = false;
    if (a.ctx.row_key == none) h.in_row = false else if (std.mem.indexOfScalar(u32, h.key_paths.items, a.ctx.row_key) == null) try h.key_paths.append(a.gpa, a.ctx.row_key);
}

/// The deps of choosing an arm of `Alt` `t`: its scrutinee's (or the tag
/// reads its patterns make) and the facts each alternative is taken under,
/// and of an alternative that is itself an `Alt` — a join over a scrutinee's
/// own alternatives — the same again; not what the alternatives' values
/// read. Too deep is all of `t`'s deps, the safe answer.
fn selectorDeps(a: *Writes, t: u32, depth: u32) Allocator.Error!u32 {
    if (a.termTag(t) != .alt) return 0;
    if (depth > 16) return a.deps(t);
    var d = try a.altReadsOf(a.termWord(t, 1), a.termWord(t, 3));
    for (0..a.altLen(t)) |i| {
        const it = a.altItem(t, @intCast(i));
        d = try a.depsUnion(d, try a.gammaDeps(it.gamma));
        d = try a.depsUnion(d, try a.selectorDeps(it.term, depth + 1));
    }
    return d;
}

/// Call path `from` with one more entry, the node at `token` of module `m`
/// (write-sets.md, *a hole's facts per call*), interned.
fn extendPath(a: *Writes, from: u32, m: u32, token: u32) Allocator.Error!u32 {
    try a.rootCallPath();
    const entry = (@as(u64, m) << 32) | token;
    const gop = try a.call_path_next.getOrPut(a.gpa, .{ .from = from, .entry = entry });
    if (gop.found_existing) return gop.value_ptr.*;
    const base = a.call_paths.items[from];
    const full = try a.gpa.alloc(u64, base.len + 1);
    @memcpy(full[0..base.len], base);
    full[base.len] = entry;
    gop.value_ptr.* = @intCast(a.call_paths.items.len);
    try a.call_paths.append(a.gpa, full);
    try a.call_path_parent.append(a.gpa, from);
    try a.node_visits.append(a.gpa, 0);
    try a.node_open.append(a.gpa, 0);
    try a.node_used.append(a.gpa, false);
    try a.node_memo.append(a.gpa, none);
    try a.node_alias.append(a.gpa, none);
    try a.node_shared.append(a.gpa, 0);
    return gop.value_ptr.*;
}

/// The empty call path, `view`'s own markup's: path 0.
fn rootCallPath(a: *Writes) Allocator.Error!void {
    if (a.call_paths.items.len != 0) return;
    try a.call_paths.append(a.gpa, try a.gpa.dupe(u64, &.{}));
    try a.call_path_parent.append(a.gpa, none);
    try a.node_visits.append(a.gpa, 0);
    try a.node_open.append(a.gpa, 0);
    try a.node_used.append(a.gpa, false);
    try a.node_memo.append(a.gpa, none);
    try a.node_alias.append(a.gpa, none);
    try a.node_shared.append(a.gpa, 0);
}

// ---------------------------------------------------------------------------
// Shared calls (write-sets.md, amended 2026-12-27, *two calls that give the
// same facts*)
// ---------------------------------------------------------------------------

/// Whether a fact recorded on call path `n` must be checked: `n` or a path
/// it extends holds an entry's facts, shares another's, or is shared.
fn nodeGuards(a: *const Writes, n: u32) bool {
    return a.node_memo.items[n] != none or a.node_alias.items[n] != none or a.node_shared.items[n] != 0;
}

/// The view walk enters call path `n` (a hole's or a component's).
fn enterPath(a: *Writes, n: u32) void {
    a.ctx.call_path = n;
    if (!a.ctx.guarded and a.ctx.mode == .view) a.ctx.guarded = a.nodeGuards(n);
}

/// A fact is about to be recorded on the current call path. A path whose
/// facts an entry holds no longer holds them: the entry is dropped. A path
/// whose facts another shares, or that shares another's, cannot change: the
/// walk is made again with that path never shared (`viewWalk`).
fn touch(a: *Writes) Allocator.Error!void {
    if (a.memo_off) return;
    const n = a.ctx.call_path;
    a.node_used.items[n] = true;
    if (!a.ctx.guarded) return;
    var at = n;
    while (at != none) : (at = a.call_path_parent.items[at]) {
        // A call on the path being walked: its facts are the call's entry's.
        if (a.node_open.items[at] != 0) continue;
        if (a.node_shared.items[at] != 0) {
            a.memo_bad = true;
            try a.poison(at);
        }
        if (a.node_alias.items[at] != none) {
            a.memo_bad = true;
            try a.poison(a.node_alias.items[at]);
            try a.poison(at);
        }
        a.unregister(at);
    }
}

/// Path `n` is never shared again, nor any call like its own.
fn poison(a: *Writes, n: u32) Allocator.Error!void {
    (try column(bool, a.gpa, &a.memo_poison, n, false)).* = true;
    if (columnGet(?u64, a.node_key.items, n, null)) |h| try a.memo_poison_keys.put(a.gpa, h, {});
}

fn poisoned(a: *const Writes, n: u32) bool {
    return columnGet(bool, a.memo_poison.items, n, false);
}

/// Slot `i` of a column indexed by a dense id, grown with `fill` to hold it.
fn column(comptime T: type, gpa: Allocator, list: *std.ArrayList(T), i: u32, fill: T) Allocator.Error!*T {
    if (i >= list.items.len) {
        const old = list.items.len;
        try list.resize(gpa, @as(usize, i) + 1);
        @memset(list.items[old..], fill);
    }
    return &list.items[i];
}

fn columnGet(comptime T: type, items: []const T, i: u32, fill: T) T {
    return if (i < items.len) items[i] else fill;
}

fn holderTop(a: *const Writes) u64 {
    return if (a.holders.items.len == 0) std.math.maxInt(u64) else a.holders.items[a.holders.items.len - 1];
}

fn memoClear(a: *Writes) void {
    for (a.memo.items) |e| {
        a.gpa.free(e.args);
        a.gpa.free(e.queries);
        a.gpa.free(e.sites);
        for (e.holes) |hs| {
            var acc = hs.acc;
            acc.deinit(a.gpa);
        }
        a.gpa.free(e.holes);
    }
    a.memo.clearRetainingCapacity();
    var it = a.memo_index.valueIterator();
    while (it.next()) |l| l.deinit(a.gpa);
    a.memo_index.clearRetainingCapacity();
    for (a.memo_frames.items) |*fr| fr.deinit(a.gpa);
    a.memo_frames.clearRetainingCapacity();
    a.alias_recs.clearRetainingCapacity();
    a.alias_pairs.clearRetainingCapacity();
    a.visit_entries.clearRetainingCapacity();
}

/// The walk asked whether function `key` is being entered (`active`).
fn noteActive(a: *Writes, key: u64) Allocator.Error!void {
    if (a.memo_frames.items.len == 0 or a.ctx.mode != .view) return;
    try a.memo_frames.items[a.memo_frames.items.len - 1].queries.put(a.gpa, key, {});
}

/// The walk asked whether `inst_depth` reached `cap_inst_depth`.
fn noteDepth(a: *Writes) void {
    if (a.memo_frames.items.len == 0 or a.ctx.mode != .view) return;
    const fr = &a.memo_frames.items[a.memo_frames.items.len - 1];
    const r = a.inst_depth -| fr.depth;
    if (fr.rmax == none or r > fr.rmax) fr.rmax = r;
}

/// A shape of a term, a path, a deps set and a gamma that names no root
/// that two calls may each have their own of (`alphaRoot` with every `ε`
/// and `ι` renamable): equal when `alphaTerm` says the terms are.
fn shapePath(a: *Writes, p: u32) Allocator.Error!u64 {
    if (p == none) return 0x9e37_79b9;
    if (columnGet(?u64, a.shape_paths.items, p, null)) |h| return h;
    var h = std.hash.Wyhash.init(1);
    const tag = a.isTagRead(p);
    const q = if (tag) a.pathParent(p) else p;
    std.hash.autoHash(&h, tag);
    const root = a.rootOf(q);
    const k = a.pathKind(root);
    std.hash.autoHash(&h, @backingInt(k));
    switch (k) {
        .eps, .iota => {
            const id = a.pathA(root);
            std.hash.autoHash(&h, .{ a.root_row.items[id], a.root_control.items[id], a.root_base_is_deps.items[id] });
            // A control root's base may still change: `alphaRoot` compares
            // it, and `viewWalk` again once the walk is done.
            if (!a.root_control.items[id]) {
                const b = a.root_base.items[id];
                std.hash.autoHash(&h, if (a.root_base_is_deps.items[id]) try a.shapeDeps(b) else try a.shapePath(b));
            }
        },
        else => std.hash.autoHash(&h, root),
    }
    var buf: [k_limit + 1]u32 = undefined;
    for (a.steps(q, &buf)) |s| {
        std.hash.autoHash(&h, .{ @backingInt(a.pathKind(s)), a.pathB(s) });
        if (a.pathKind(s) == .index) std.hash.autoHash(&h, try a.shapeSym(a.pathA(s))) else std.hash.autoHash(&h, a.pathA(s));
    }
    const r = h.final();
    (try column(?u64, a.gpa, &a.shape_paths, p, null)).* = r;
    return r;
}

fn shapeSym(a: *Writes, s: u32) Allocator.Error!u64 {
    if (s == none) return 0x5555;
    if (a.symKind(s) != .expr) return s;
    var h = std.hash.Wyhash.init(9);
    std.hash.autoHash(&h, .{ a.symWord(s, 1), a.symWord(s, 2), try a.shapeTerm(a.symWord(s, 3)) });
    return h.final();
}

fn shapeDeps(a: *Writes, d: u32) Allocator.Error!u64 {
    if (d == none) return 0x9999;
    if (columnGet(?u64, a.shape_deps.items, d, null)) |h| return h;
    // Order-free: renaming roots may reorder a sorted set.
    var sum: u64 = a.deps_t.len(d);
    for (a.deps_t.get(d)) |p| sum +%= try a.shapePath(p);
    (try column(?u64, a.gpa, &a.shape_deps, d, null)).* = sum;
    return sum;
}

fn shapeGamma(a: *Writes, g: u32) Allocator.Error!u64 {
    if (columnGet(?u64, a.shape_gammas.items, g, null)) |h| return h;
    const x = a.gammaFacts(g);
    var sum: u64 = x.len;
    var i: usize = 0;
    while (i < x.len) : (i += 3) {
        const kind: FactKind = @fromBackingInt(x[i]);
        const v: u64 = switch (kind) {
            .pos, .neg => x[i + 2],
            .ieq, .ineq => try a.shapeSym(x[i + 2]),
        };
        var h = std.hash.Wyhash.init(3);
        std.hash.autoHash(&h, .{ x[i], try a.shapePath(x[i + 1]), v });
        sum +%= h.final();
    }
    (try column(?u64, a.gpa, &a.shape_gammas, g, null)).* = sum;
    return sum;
}

fn shapeTerm(a: *Writes, t: u32) Allocator.Error!u64 {
    if (t == none) return 0x7777;
    if (columnGet(?u64, a.shape_terms.items, t, null)) |h| return h;
    var h = std.hash.Wyhash.init(2);
    const tag = a.termTag(t);
    const n = a.termLen(t);
    std.hash.autoHash(&h, .{ @backingInt(tag), n });
    const w = struct {
        fn at(aa: *const Writes, tt: u32, k: usize) u32 {
            return aa.termWord(tt, k);
        }
    }.at;
    switch (tag) {
        .same => std.hash.autoHash(&h, .{ try a.shapePath(w(a, t, 1)), try a.shapeDeps(w(a, t, 2)) }),
        .lit => for (1..n) |k| std.hash.autoHash(&h, w(a, t, k)),
        .rec => {
            std.hash.autoHash(&h, try a.shapePath(w(a, t, 1)));
            const r = w(a, t, 2);
            std.hash.autoHash(&h, if (r < 2) r else try a.shapeDeps(r - 2));
            var k: usize = 3;
            while (k < n) : (k += 2) std.hash.autoHash(&h, .{ w(a, t, k), try a.shapeTerm(w(a, t, k + 1)) });
        },
        .con => {
            std.hash.autoHash(&h, w(a, t, 1));
            for (2..n) |k| std.hash.autoHash(&h, try a.shapeTerm(w(a, t, k)));
        },
        .tup, .lst_lit, .app => for (1..n) |k| std.hash.autoHash(&h, try a.shapeTerm(w(a, t, k))),
        .lst => {
            std.hash.autoHash(&h, .{ try a.shapePath(w(a, t, 1)), w(a, t, 2), try a.shapeSym(w(a, t, 3)), try a.shapeSym(w(a, t, 4)) });
            var k: usize = 5;
            while (k < n) : (k += 3) std.hash.autoHash(&h, .{ try a.shapeSym(w(a, t, k)), try a.shapePath(w(a, t, k + 1)), try a.shapeTerm(w(a, t, k + 2)) });
        },
        .fresh => std.hash.autoHash(&h, try a.shapeDeps(w(a, t, 1))),
        .fun => {
            for (1..5) |k| std.hash.autoHash(&h, w(a, t, k));
            for (5..n) |k| std.hash.autoHash(&h, try a.shapeTerm(w(a, t, k)));
        },
        .alt => {
            std.hash.autoHash(&h, .{ try a.shapeTerm(w(a, t, 1)), w(a, t, 2), try a.shapeDeps(w(a, t, 3)) });
            var k: usize = 4;
            while (k < n) : (k += 2) std.hash.autoHash(&h, .{ try a.shapeGamma(w(a, t, k)), try a.shapeTerm(w(a, t, k + 1)) });
        },
        .ixeq => std.hash.autoHash(&h, .{ try a.shapePath(w(a, t, 1)), try a.shapeSym(w(a, t, 2)), try a.shapeDeps(w(a, t, 3)) }),
    }
    const r = h.final();
    (try column(?u64, a.gpa, &a.shape_terms, t, null)).* = r;
    return r;
}

/// What a call's facts may depend on, as `MemoEntry` keeps it, before the
/// call is matched against an entry.
const MemoKey = struct {
    m: u32,
    d: u32,
    args: []const u32,
    g: u32,
    hash: u64,
};

fn memoKey(a: *Writes, m: u32, d: u32, args: []const u32, g: u32) Allocator.Error!MemoKey {
    var h = std.hash.Wyhash.init(0);
    std.hash.autoHash(&h, .{ m, d, args.len, try a.shapeGamma(g), try a.shapePath(a.ctx.row_item) });
    std.hash.autoHash(&h, .{ a.ctx.in_row, a.ctx.in_list, a.ctx.row_key, a.ctx.each, a.ctx.veach, a.cur_site, a.let_depth > 0, a.holderTop(), a.walk_platform, a.loop_sig });
    for (args) |x| std.hash.autoHash(&h, try a.shapeTerm(x));
    return .{ .m = m, .d = d, .args = args, .g = g, .hash = h.final() };
}

/// Whether entry `e` was made by a call this one is, but for the names of
/// its roots: its walk would ask and record the same, the roots renamed. The
/// renaming, into `pairs`.
fn memoMatches(a: *Writes, e: *const MemoEntry, k: MemoKey, pairs: *std.ArrayList([2]u32)) Allocator.Error!bool {
    if (e.node == none or e.m != k.m or e.d != k.d or e.args.len != k.args.len) return false;
    if (e.in_row != a.ctx.in_row or e.in_list != a.ctx.in_list or e.row_key != a.ctx.row_key or e.each != a.ctx.each or
        e.veach != a.ctx.veach or e.cur_site != a.cur_site or e.let_live != (a.let_depth > 0) or
        e.holder != a.holderTop() or e.walk_platform != a.walk_platform or e.loop_sig != a.loop_sig) return false;
    // The depth cap: every check it made comes out the same.
    if (e.rmax != none and e.depth != a.inst_depth and
        (e.depth + e.rmax >= cap_inst_depth or a.inst_depth + e.rmax >= cap_inst_depth)) return false;
    for (e.queries) |q| if ((std.mem.indexOfScalar(u64, a.active.items, q.key) != null) != q.outside) return false;
    var al: Alpha = .{ .floor = 0 };
    defer al.deinit(a.gpa);
    if ((e.row_item == none) != (a.ctx.row_item == none)) return false;
    if (e.row_item != none and !try a.alphaPath(&al, e.row_item, a.ctx.row_item)) return false;
    if (!try a.alphaGamma(&al, e.g, k.g)) return false;
    for (e.args, k.args) |x, y| if (!try a.alphaTerm(&al, x, y)) return false;
    pairs.clearRetainingCapacity();
    // A root renamed to itself is kept: the renaming must be one at every
    // call of the path (`memoCheck`).
    try pairs.appendSlice(a.gpa, al.pairs.items);
    return true;
}

/// A hole's call of a function of the program the view walk enters
/// (`callTop`'s `direct`), on the call path the hole extends: its facts
/// shared with an earlier call it is, but for the names of its roots, and
/// otherwise walked (write-sets.md, amended 2026-12-27).
fn memoCall(a: *Writes, f: *Frame, inst: Inst.Index, m: u32, d: u32, args: []const u32, g: u32) Error!u32 {
    const node = a.ctx.call_path;
    if (a.memo_off or node == 0 or node >= a.node_used.items.len) return a.plainCall(f, inst, m, d, args, g);
    const k = a.node_visits.items[node];
    a.node_visits.items[node] += 1;
    // Where calls are seldom alike, a call's key and the frame of its walk
    // cost more than sharing saves: past `memo_probe` framed walks, while
    // fewer than one in `memo_yield` calls was shared, a call no path
    // shares is walked, and kept for none. A call that is walked is the
    // walk's own, so this changes no fact.
    if (a.memo_misses >= memo_probe and a.memo_hits * memo_yield < a.memo_misses and
        a.node_alias.items[node] == none and a.node_shared.items[node] == 0)
    {
        a.unregister(node);
        return a.plainCall(f, inst, m, d, args, g);
    }
    const key = try a.memoKey(m, d, args, g);
    var pairs: std.ArrayList([2]u32) = .empty;
    defer pairs.deinit(a.gpa);
    if (k > 0) {
        // A path that shares another's: its k-th call must be the other's.
        const to = a.node_alias.items[node];
        if (to != none) {
            if (a.visit_entries.get((@as(u64, to) << 32) | k)) |ei| {
                if (try a.memoMatches(&a.memo.items[ei], key, &pairs) and a.ctx.work + a.memo.items[ei].ticks <= a.in.work_cap) {
                    try a.aliasRecord(node, to, pairs.items);
                    a.memo_hits += 1;
                    return a.memoReplay(ei);
                }
            }
            // Not called as the other was: walked, and shared no more.
            a.memo_bad = true;
            try a.poison(to);
            try a.poison(node);
            return a.plainCall(f, inst, m, d, args, g);
        }
        // A path another may share: its k-th call is kept for the sharers.
        if (a.node_memo.items[node] != none or a.node_shared.items[node] != 0) {
            a.memo_misses += 1;
            const w = try a.memoWalk(f, inst, m, d, args, g, node);
            if (!w.impure) {
                a.memo.items[w.entry].node = node;
                try a.visit_entries.put(a.gpa, (@as(u64, node) << 32) | k, w.entry);
            } else if (a.node_shared.items[node] != 0) {
                a.memo_bad = true;
                try a.poison(node);
            } else a.unregister(node);
            return w.result;
        }
        return a.plainCall(f, inst, m, d, args, g);
    }
    (try column(?u64, a.gpa, &a.node_key, node, null)).* = key.hash;
    const fresh = !a.node_used.items[node] and !a.poisoned(node) and !a.memo_poison_keys.contains(key.hash);
    if (!fresh) return a.plainCall(f, inst, m, d, args, g);
    if (a.memo_index.get(key.hash)) |list| for (list.items) |ei| {
        const e = &a.memo.items[ei];
        if (e.node == none or a.poisoned(e.node)) continue;
        if (!try a.memoMatches(e, key, &pairs)) continue;
        // A walk the work cap would cut short inside the call is cut where
        // the call's own walk would cut it: walked.
        if (a.ctx.work + e.ticks > a.in.work_cap) break;
        a.node_alias.items[node] = e.node;
        a.node_shared.items[e.node] += 1;
        a.memo_hits += 1;
        try a.aliasRecord(node, e.node, pairs.items);
        return a.memoReplay(ei);
    };
    // Walked, and kept for the calls to come.
    a.memo_misses += 1;
    const w = try a.memoWalk(f, inst, m, d, args, g, node);
    if (!w.impure and a.node_memo.items[node] == none) {
        a.memo.items[w.entry].node = node;
        a.node_memo.items[node] = w.entry;
        const gop = try a.memo_index.getOrPut(a.gpa, key.hash);
        if (!gop.found_existing) gop.value_ptr.* = .empty;
        try gop.value_ptr.append(a.gpa, w.entry);
    }
    return w.result;
}

fn aliasRecord(a: *Writes, from: u32, to: u32, pairs: []const [2]u32) Allocator.Error!void {
    const start: u32 = @intCast(a.alias_pairs.items.len);
    try a.alias_pairs.appendSlice(a.gpa, pairs);
    try a.alias_recs.append(a.gpa, .{ .from = from, .to = to, .pairs_start = start, .pairs_end = @intCast(a.alias_pairs.items.len) });
}

/// Path `n` holds no entry's facts any more.
fn unregister(a: *Writes, n: u32) void {
    const e = a.node_memo.items[n];
    if (e == none) return;
    a.memo.items[e].node = none;
    a.node_memo.items[n] = none;
}

/// `plainCall` in a frame, which makes it an entry (`MemoEntry`, its
/// `node` none): what the walk recorded outside the path, and asked.
fn memoWalk(a: *Writes, f: *Frame, inst: Inst.Index, m: u32, d: u32, args: []const u32, g: u32, node: u32) Error!struct { result: u32, entry: u32, impure: bool } {
    const saved_caps = a.ctx.caps;
    const saved_lets = a.let_reads;
    const work = a.ctx.work;
    a.ctx.caps = .{};
    a.let_reads = 0;
    try a.memo_frames.append(a.gpa, .{ .node = node, .active_len = a.active.items.len, .depth = a.inst_depth });
    a.node_open.items[node] += 1;
    const result = a.plainCall(f, inst, m, d, args, g) catch |err| {
        a.node_open.items[node] -= 1;
        var fr = a.memo_frames.pop().?;
        fr.deinit(a.gpa);
        a.ctx.caps = saved_caps.join(a.ctx.caps);
        a.let_reads = saved_lets;
        return err;
    };
    a.node_open.items[node] -= 1;
    var fr = a.memo_frames.pop().?;
    defer fr.deinit(a.gpa);
    const caps = a.ctx.caps;
    const lets = a.let_reads;
    a.ctx.caps = saved_caps.join(caps);
    a.let_reads = try a.depsUnion(saved_lets, lets);
    // What the walk asked and visited is the enclosing walk's too.
    if (a.memo_frames.items.len != 0) {
        const outer = &a.memo_frames.items[a.memo_frames.items.len - 1];
        for (fr.queries.keys()) |q| try outer.queries.put(a.gpa, q, {});
        if (fr.rmax != none) {
            const r = fr.rmax + (fr.depth - outer.depth);
            if (outer.rmax == none or r > outer.rmax) outer.rmax = r;
        }
        var it = fr.sites.iterator();
        while (it.next()) |s| (try outer.sites.getOrPutValue(a.gpa, s.key_ptr.*, 0)).value_ptr.* += s.value_ptr.*;
        for (fr.holes.keys(), fr.holes.values()) |hi, *acc| try a.frameHole(hi, acc);
    }
    const queries = try a.gpa.alloc(MemoEntry.Query, fr.queries.count());
    for (fr.queries.keys(), queries) |q, *o| o.* = .{ .key = q, .outside = std.mem.indexOfScalar(u64, a.active.items[0..fr.active_len], q) != null };
    const sites = try a.gpa.alloc([2]u32, fr.sites.count());
    {
        var it = fr.sites.iterator();
        var i: usize = 0;
        while (it.next()) |s| : (i += 1) sites[i] = .{ s.key_ptr.*, s.value_ptr.* };
    }
    const holes = try a.gpa.alloc(HoleSum, fr.holes.count());
    for (fr.holes.keys(), fr.holes.values(), holes) |hi, acc, *o| o.* = .{ .hole = hi, .acc = acc };
    // The entry owns them now.
    fr.holes.clearRetainingCapacity();
    const ei: u32 = @intCast(a.memo.items.len);
    try a.memo.append(a.gpa, .{
        .m = m,
        .d = d,
        .args = try a.gpa.dupe(u32, args),
        .g = g,
        .row_item = a.ctx.row_item,
        .in_row = a.ctx.in_row,
        .in_list = a.ctx.in_list,
        .row_key = a.ctx.row_key,
        .each = a.ctx.each,
        .veach = a.ctx.veach,
        .cur_site = a.cur_site,
        .let_live = a.let_depth > 0,
        .holder = a.holderTop(),
        .loop_sig = a.loop_sig,
        .walk_platform = a.walk_platform,
        .depth = a.inst_depth,
        .rmax = fr.rmax,
        .queries = queries,
        .node = none,
        .result = result,
        .lets = lets,
        .ticks = a.ctx.work - work,
        .caps = caps,
        .sites = sites,
        .holes = holes,
    });
    return .{ .result = result, .entry = ei, .impure = fr.impure };
}

/// What a call that shares entry `ei`'s facts adds besides them: its
/// work, caps and counted reads, its markup roots' visits, and what it asked
/// for the enclosing entry being recorded.
fn memoReplay(a: *Writes, ei: u32) Error!u32 {
    const e = a.memo.items[ei];
    a.ctx.work += e.ticks;
    if (a.ctx.work > a.in.work_cap) return error.WorkCap;
    a.ctx.caps = a.ctx.caps.join(e.caps);
    if (a.let_depth > 0) a.let_reads = try a.depsUnion(a.let_reads, e.lets);
    for (e.sites) |s| a.sites.items[s[0]].visits += s[1];
    for (e.holes) |hs| {
        try a.mergeHole(&a.holes.items[hs.hole], &hs.acc);
        try a.frameHole(hs.hole, &hs.acc);
    }
    if (a.memo_frames.items.len != 0) {
        const outer = &a.memo_frames.items[a.memo_frames.items.len - 1];
        for (e.queries) |q| try outer.queries.put(a.gpa, q.key, {});
        if (e.rmax != none) {
            const r = e.rmax + (a.inst_depth -| outer.depth);
            if (outer.rmax == none or r > outer.rmax) outer.rmax = r;
        }
        for (e.sites) |s| (try outer.sites.getOrPutValue(a.gpa, s[0], 0)).value_ptr.* += s[1];
    }
    return e.result;
}

/// Whether every shared call's roots mean what the roots of the call it
/// shares meant, now that every control root's base is final: their
/// anchors agree. A call whose do not is never shared again.
fn memoCheck(a: *Writes) Error!bool {
    var ok = true;
    // A path that shares another's was called as often.
    for (a.node_alias.items, 0..) |to, from| if (to != none and a.node_visits.items[from] != a.node_visits.items[to]) {
        ok = false;
        try a.poison(to);
        try a.poison(@intCast(from));
    };
    // A path with several calls renames its roots the same way at each:
    // the walk compares a path's roots between its calls (a witness that
    // varied, the joins of a hole's paths), so two calls renamed apart
    // would compare otherwise than the other path's.
    {
        var there: std.AutoHashMapUnmanaged(u64, u32) = .empty;
        defer there.deinit(a.gpa);
        var back: std.AutoHashMapUnmanaged(u64, u32) = .empty;
        defer back.deinit(a.gpa);
        for (a.alias_recs.items) |rec| for (a.alias_pairs.items[rec.pairs_start..rec.pairs_end]) |p| {
            const x = try there.getOrPut(a.gpa, (@as(u64, rec.from) << 32) | p[0]);
            const y = try back.getOrPut(a.gpa, (@as(u64, rec.from) << 32) | p[1]);
            if (x.found_existing and x.value_ptr.* != p[1] or y.found_existing and y.value_ptr.* != p[0]) {
                ok = false;
                try a.poison(rec.to);
                try a.poison(rec.from);
                break;
            }
            x.value_ptr.* = p[1];
            y.value_ptr.* = p[0];
        };
    }
    const saved = a.resolve_view_controls;
    a.resolve_view_controls = true;
    defer a.resolve_view_controls = saved;
    var r1: std.ArrayList(u32) = .empty;
    defer r1.deinit(a.gpa);
    var b1: std.ArrayList(u8) = .empty;
    defer b1.deinit(a.gpa);
    var r2: std.ArrayList(u32) = .empty;
    defer r2.deinit(a.gpa);
    var b2: std.ArrayList(u8) = .empty;
    defer b2.deinit(a.gpa);
    for (a.alias_recs.items) |rec| for (a.alias_pairs.items[rec.pairs_start..rec.pairs_end]) |p| {
        if (p[0] == p[1]) continue;
        r1.clearRetainingCapacity();
        b1.clearRetainingCapacity();
        r2.clearRetainingCapacity();
        b2.clearRetainingCapacity();
        try a.anchorPathBound(p[0], &r1, &b1, 0, 0);
        try a.anchorPathBound(p[1], &r2, &b2, 0, 0);
        if (!sameAnchors(r1.items, b1.items, r2.items, b2.items)) {
            ok = false;
            try a.poison(rec.to);
            try a.poison(rec.from);
            break;
        }
    };
    return ok;
}

fn sameAnchors(r1: []const u32, b1: []const u8, r2: []const u32, b2: []const u8) bool {
    if (r1.len != r2.len) return false;
    for (r1, b1) |r, b| {
        const i = std.mem.indexOfScalar(u32, r2, r) orelse return false;
        if (b2[i] != b) return false;
    }
    return true;
}

/// An `each` hole's form, and the one model path its value is on every
/// visit (browser-direct.md §6.2: the scripts apply to a `For` whose `each`
/// is exactly a model path) — in the holes and the holes per call path.
fn noteEach(a: *Writes, f: *Frame, token: u32, form: Form, t: u32) Error!void {
    if (a.ctx.mode != .view) return;
    if (!a.isOwn(f.m)) return;
    try a.touch();
    var p: u32 = none;
    if (a.termTag(t) == .same) {
        var reads: std.ArrayList(u32) = .empty;
        defer reads.deinit(a.gpa);
        // Control reads select the producer; the collection identity is
        // still this path. Different paths across visits join to `none`.
        try a.anchorPath(a.termWord(t, 1), &reads, 0);
        if (reads.items.len == 1) p = reads.items[0];
    }
    if (a.hole_index.get(.{ .module = f.m, .token = token })) |i| {
        var ev = a.holes.items[i].blank();
        defer ev.deinit(a.gpa);
        ev.form = form;
        ev.each_path = p;
        try a.positionVisit(i, &ev);
    }
    if (a.vhole_index.get(.{ .module = f.m, .token = token, .path = a.ctx.call_path })) |i| {
        const h = &a.vholes.items[i];
        h.form = form;
        if (h.each_path == HoleAcc.unvisited) h.each_path = p else if (h.each_path != p) h.each_path = none;
    }
}

/// Whether `t` is a function §9.1 composes at compile time: a constructor,
/// a constructor under a placeholder (`λx → C a x`), or a choice of those.
fn ctorShape(a: *Writes, t: u32) bool {
    switch (a.termTag(t)) {
        .fun => {
            const kind: FunKind = @fromBackingInt(a.termWord(t, 1));
            switch (kind) {
                .ctor => return true,
                .lambda => {
                    const m = a.termWord(t, 2);
                    const b = a.bir(m);
                    const body: Inst.Index = @fromBackingInt(b.instData(@fromBackingInt(a.termWord(t, 4))).rhs);
                    if (b.instTag(body) != .call) return false;
                    return a.ctorTarget(m, @fromBackingInt(b.instData(body).lhs)) != null;
                },
                else => return false,
            }
        },
        .alt => {
            if (a.altLen(t) == 0) return false;
            for (0..a.altLen(t)) |i| if (!a.ctorShape(a.altItem(t, @intCast(i)).term)) return false;
            return true;
        },
        else => return false,
    }
}

/// Record the message paths `t` holds whole — a `Same` of one, inside the
/// structures `t` builds — where the key's walk lets the value out
/// (browser-direct.md §11's `msg whole`). A `Fresh` is not looked into: a
/// closure's environment is its whole frame, `msg` included, so its deps
/// name the message whether or not the closure reads it.
fn noteMu(a: *Writes, t: u32) Allocator.Error!void {
    // A walk's visited terms: a column stamped with this walk's number.
    a.mu_walk +%= 1;
    if (a.mu_walk == 0) {
        @memset(a.mu_seen.items, 0);
        a.mu_walk = 1;
    }
    try a.noteMuIn(t);
}

fn noteMuIn(a: *Writes, t: u32) Allocator.Error!void {
    if (t >= a.mu_seen.items.len) try a.mu_seen.appendNTimes(a.gpa, 0, t + 1 - a.mu_seen.items.len);
    if (a.mu_seen.items[t] == a.mu_walk) return;
    a.mu_seen.items[t] = a.mu_walk;
    switch (a.termTag(t)) {
        .same => try a.noteMuPath(a.termWord(t, 1)),
        .rec => {
            var i: u32 = 3;
            while (i < a.termLen(t)) : (i += 2) try a.noteMuIn(a.termWord(t, i + 1));
        },
        .con, .app => {
            var i: u32 = if (a.termTag(t) == .con) 2 else 1;
            while (i < a.termLen(t)) : (i += 1) try a.noteMuIn(a.termWord(t, i));
        },
        .tup, .lst_lit => for (1..a.termLen(t)) |i| try a.noteMuIn(a.termWord(t, i)),
        .lst => for (0..a.lstElems(t)) |i| try a.noteMuIn(a.lstElem(t, @intCast(i)).term),
        .alt => for (0..a.altLen(t)) |i| try a.noteMuIn(a.altItem(t, @intCast(i)).term),
        else => {},
    }
}

fn noteMuPath(a: *Writes, p: u32) Allocator.Error!void {
    if (a.pathKind(a.rootOf(p)) != .mu) return;
    if (std.mem.indexOfScalar(u32, a.mu_escapes.items, p) == null) try a.mu_escapes.append(a.gpa, p);
}

// ---------------------------------------------------------------------------
// Conflict (§2.5)
// ---------------------------------------------------------------------------

fn stepMayCoincide(a: *const Writes, x: u32, y: u32) bool {
    if (x == y) return true;
    const kx = a.pathKind(x);
    const ky = a.pathKind(y);
    const lx = kx == .index or kx == .star;
    const ly = ky == .index or ky == .star;
    if (lx and ly) {
        if (kx == .star or ky == .star) return true;
        return a.symMayCoincide(a.pathA(x), a.pathA(y));
    }
    return kx == ky and a.pathA(x) == a.pathA(y) and a.pathB(x) == a.pathB(y);
}

/// `p ⊑̃ q`: `p` may be a prefix of `q`.
pub fn mayPrefix(a: *const Writes, p: u32, q: u32) bool {
    const lp = a.pathLen(p);
    const lq = a.pathLen(q);
    if (lp > lq) return false;
    if (a.rootOf(p) != a.rootOf(q)) return false;
    var bp: [k_limit + 1]u32 = undefined;
    var bq: [k_limit + 1]u32 = undefined;
    const sp = a.steps(p, &bp);
    const sq = a.steps(q, &bq);
    for (sp, 0..) |s, i| if (!a.stepMayCoincide(s, sq[i])) return false;
    return true;
}

pub fn conflicts(a: *const Writes, r: u32, ws: []const Write) bool {
    if (a.pathKind(a.rootOf(r)) == .omega) return true;
    // A tag read at `p` conflicts with a `value` write at `p` or at a
    // prefix of it, and with nothing else: a `node` write keeps the tag, and
    // a write below `p` is under a `node` at `p` (amended 2026-10-09).
    if (a.isTagRead(r)) {
        const p = a.pathParent(r);
        for (ws) |w| if (w.kind == .value and a.mayPrefix(w.path, p)) return true;
        return false;
    }
    for (ws) |w| {
        switch (w.kind) {
            .value => if (a.mayPrefix(w.path, r) or a.mayPrefix(r, w.path)) return true,
            .node => if (a.pathLen(w.path) == a.pathLen(r) and a.mayPrefix(w.path, r)) return true,
        }
    }
    return false;
}

// ---------------------------------------------------------------------------
// Programs (§1.1)
// ---------------------------------------------------------------------------

const Fields = struct { m: u32, frame_decl: u32, init: ?Inst.Index = null, update: ?Inst.Index = null, view: ?Inst.Index = null, subscriptions: ?Inst.Index = null, on_url_request: ?Inst.Index = null, on_url_change: ?Inst.Index = null };

/// The platform modules that declare a program constructor or a placement.
pub const program_modules = [_][]const u8{ "Tea", "Browser" };

fn programKind(a: *Writes, m: u32, inst: Inst.Index) ?ProgramKind {
    const t = a.valueTarget(m, inst) orelse return null;
    if (a.in.packages[t.m] != .platform) return null;
    const mod = a.in.module_names[t.m];
    const name = a.declName(t.m, t.d);
    if (std.mem.eql(u8, mod, "Tea")) {
        if (std.mem.eql(u8, name, "sandbox")) return .sandbox;
        if (std.mem.eql(u8, name, "element")) return .element;
        if (std.mem.eql(u8, name, "document")) return .document;
        if (std.mem.eql(u8, name, "application")) return .application;
    }
    if (std.mem.eql(u8, mod, "Browser") and std.mem.eql(u8, name, "program")) return .program;
    return null;
}

fn isPlatformCall(a: *Writes, m: u32, inst: Inst.Index) bool {
    const b = a.bir(m);
    if (b.instTag(inst) != .call) return false;
    const t = a.valueTarget(m, @fromBackingInt(b.instData(inst).lhs)) orelse return false;
    if (a.in.packages[t.m] != .platform) return false;
    for (program_modules) |mod| if (std.mem.eql(u8, a.in.module_names[t.m], mod)) return true;
    return false;
}

/// The record of a program call's argument: inline, or a top-level value
/// whose body is that literal.
fn programRecord(a: *Writes, m: u32, d: u32, arg: Inst.Index) ?Fields {
    const b = a.bir(m);
    if (b.instTag(arg) == .record) {
        var out: Fields = .{ .m = m, .frame_decl = d };
        for (b.extraSlice(Bir.inlineRange(b.instData(arg)), Bir.Field)) |fld| {
            const name = a.in.interner.slice(b.symbol(fld.name));
            if (std.mem.eql(u8, name, "init")) out.init = fld.value;
            if (std.mem.eql(u8, name, "update")) out.update = fld.value;
            if (std.mem.eql(u8, name, "view")) out.view = fld.value;
            if (std.mem.eql(u8, name, "subscriptions")) out.subscriptions = fld.value;
            if (std.mem.eql(u8, name, "onUrlRequest")) out.on_url_request = fld.value;
            if (std.mem.eql(u8, name, "onUrlChange")) out.on_url_change = fld.value;
        }
        return out;
    }
    if (b.instTag(arg) == .top) {
        const d2 = b.instData(arg).lhs;
        const decl = b.decls[d2];
        if (decl.kind != .value or decl.params != 0) return null;
        const body = decl.body.unwrap() orelse return null;
        if (b.instTag(body) != .record) return null;
        return a.programRecord(m, d2, body);
    }
    return null;
}

/// The body of `inst` when it is a lambda of one `⊤` parameter, `λ⊤ → e`.
fn unitLambdaBody(a: *Writes, m: u32, inst: Inst.Index) ?Inst.Index {
    const b = a.bir(m);
    if (b.instTag(inst) != .lambda) return null;
    const d = b.instData(inst);
    const params = b.extraSlice(b.subRange(@fromBackingInt(d.lhs)), Inst.Index);
    if (params.len != 1 or b.instTag(params[0]) != .pat_unit) return null;
    return @fromBackingInt(d.rhs);
}

fn isFunctionField(a: *Writes, m: u32, inst: Inst.Index) bool {
    const b = a.bir(m);
    if (b.instTag(inst) == .lambda) return true;
    const t = a.valueTarget(m, inst) orelse return false;
    const decl = a.bir(t.m).decls[t.d];
    return decl.kind == .value and decl.params > 0;
}

pub const Run = struct {
    programs: []const Program,
};

/// Analyse every program whose `main` is in a target module, in module
/// index order.
pub fn run(a: *Writes) Allocator.Error!Run {
    var trace: Trace = .{};
    defer trace.within.deinit(a.gpa);
    defer trace.when.deinit(a.gpa);
    const n = a.in.graph.count();
    for (0..n) |mi| {
        const m: u32 = @intCast(mi);
        if (!a.in.targets[m] or a.in.packages[m] != .app) continue;
        const b = a.bir(m);
        for (b.decls, 0..) |decl, di| {
            if (decl.kind != .value or decl.params != 0) continue;
            if (!std.mem.eql(u8, a.declName(m, @intCast(di)), "main")) continue;
            const body = decl.body.unwrap() orelse continue;
            trace.left = max_trace;
            _ = a.traceBody(&trace, .{ .m = m, .d = @intCast(di), .inst = body }) catch |err| switch (err) {
                // `programOfCall` turns W into the top program; nothing else spends it.
                error.WorkCap => unreachable,
                else => |e| return e,
            };
        }
    }
    const programs = trace.out.items;
    // Several programs written in one declaration are numbered in order.
    for (programs, 0..) |*p, i| {
        var same: u32 = 0;
        var at: u32 = 0;
        for (programs, 0..) |q, j| {
            if (q.module != p.module or q.decl != p.decl) continue;
            if (j < i) at += 1;
            same += 1;
        }
        p.index = if (same > 1) at else null;
    }
    return .{ .programs = programs };
}

/// How many expressions the trace from one `main` looks at: functions that
/// each call the next one twice would double it at every step.
const max_trace: u32 = 4096;

/// An expression of declaration `d` of module `m`.
const Place = struct { m: u32, d: u32, inst: Inst.Index };

/// The walk from a `main` to the programs it is (write-sets.md §8.1,
/// amended 2026-12-31).
const Trace = struct {
    out: std.ArrayList(Program) = .empty,
    /// The bodies the walk is in: one that reaches itself is no program.
    within: std.ArrayList(Place) = .empty,
    /// The branches the walk is in, outermost first (`Program.when`).
    when: std.ArrayList(Branch) = .empty,
    choices: u32 = 0,
    left: u32 = 0,
};

/// The programs the expression at `at` is, in the order the page mounts
/// them, through what the program's own code names, holds in a local,
/// chooses or returns from a function. False when the trace cannot follow
/// it; an empty `Browser.programs []` is followed, and is none.
fn traceProgram(a: *Writes, t: *Trace, at: Place) Error!bool {
    if (t.left == 0) return false;
    t.left -= 1;
    const b = a.bir(at.m);
    const data = b.instData(at.inst);
    switch (b.instTag(at.inst)) {
        .top, .ext_value, .local => {
            const named = a.definition(at) orelse return false;
            return !named.function and try a.traceBody(t, named.body);
        },
        .let => return a.traceProgram(t, .{ .m = at.m, .d = at.d, .inst = @fromBackingInt(data.rhs) }),
        .case => {
            const branches = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            const bodies = try a.arena().alloc(Inst.Index, branches.len);
            for (branches, bodies) |br, *body| body.* = @fromBackingInt(b.instData(br).rhs);
            return a.traceEach(t, at, bodies, bodies.len > 1);
        },
        .list => return a.traceEach(t, at, b.extraSlice(Bir.inlineRange(data), Inst.Index), false),
        .call => {
            const callee: Inst.Index = @fromBackingInt(data.lhs);
            const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            if (a.valueTarget(at.m, callee)) |f| if (a.in.packages[f.m] == .platform and std.mem.eql(u8, a.in.module_names[f.m], "Browser")) {
                const name = a.declName(f.m, f.d);
                // `Browser.programs [ … ]`: each mounted program on its own;
                // `Browser.mountAt p id`: the program `p`, mounted elsewhere.
                if ((std.mem.eql(u8, name, "programs") and args.len == 1) or (std.mem.eql(u8, name, "mountAt") and args.len == 2))
                    return a.traceProgram(t, .{ .m = at.m, .d = at.d, .inst = args[0] });
            };
            if (a.isPlatformCall(at.m, at.inst)) {
                var prog = try a.programOfCall(at.m, at.d, at.inst);
                prog.when = try a.arena().dupe(Branch, t.when.items);
                try t.out.append(a.arena(), prog);
                return true;
            }
            const f = a.definition(.{ .m = at.m, .d = at.d, .inst = callee }) orelse return false;
            if (f.function) return a.traceBody(t, f.body);
            // A value that is a lambda.
            const fb = a.bir(f.body.m);
            if (fb.instTag(f.body.inst) != .lambda) return false;
            return a.traceBody(t, .{ .m = f.body.m, .d = f.body.d, .inst = @fromBackingInt(fb.instData(f.body.inst).rhs) });
        },
        else => return false,
    }
}

/// `traceProgram` of the body of a declaration or a local definition.
fn traceBody(a: *Writes, t: *Trace, body: Place) Error!bool {
    for (t.within.items) |w| if (std.meta.eql(w, body)) return false;
    try t.within.append(a.gpa, body);
    defer _ = t.within.pop();
    return a.traceProgram(t, body);
}

/// `traceProgram` of each of `items`, expressions of `at`'s declaration: a
/// list's elements, or — a `choice` — a `case`'s arms, of which the page
/// takes one. Where it can follow one, each it cannot is an unrecognised
/// program in its place, so the others keep theirs.
fn traceEach(a: *Writes, t: *Trace, at: Place, items: []const Inst.Index, choice: bool) Error!bool {
    const id = t.choices;
    if (choice) t.choices += 1;
    // Where the unrecognised program of an item not followed goes.
    const places = try a.arena().alloc(?usize, items.len);
    var followed = items.len == 0;
    for (items, places, 0..) |item, *place, i| {
        if (choice) try t.when.append(a.gpa, .{ .choice = id, .branch = @intCast(i) });
        defer if (choice) {
            _ = t.when.pop();
        };
        const known = try a.traceProgram(t, .{ .m = at.m, .d = at.d, .inst = item });
        followed = followed or known;
        place.* = if (known) null else t.out.items.len;
    }
    if (!followed) return false;
    // From the last, so an insertion moves no place still to be used.
    var i = items.len;
    while (i > 0) {
        i -= 1;
        const place = places[i] orelse continue;
        var prog = try a.topProgram(at.m, at.d, .sandbox, false);
        prog.view_capped = false;
        const when = try a.arena().alloc(Branch, t.when.items.len + @intFromBool(choice));
        @memcpy(when[0..t.when.items.len], t.when.items);
        if (choice) when[when.len - 1] = .{ .choice = id, .branch = @intCast(i) };
        prog.when = when;
        try t.out.insert(a.arena(), place, prog);
    }
    return true;
}

/// What the name at `at` defines in the program's own code — a top-level
/// value or a local definition: whether it has parameters, and its body.
fn definition(a: *const Writes, at: Place) ?struct { function: bool, body: Place } {
    const b = a.bir(at.m);
    if (b.instTag(at.inst) == .local) {
        const local = b.locals[b.decls[at.d].locals_start..b.decls[at.d].locals_end][b.instData(at.inst).lhs];
        if (b.instTag(local.inst) != .let_def) return null;
        const data = b.instData(local.inst);
        const def = b.extraData(@fromBackingInt(data.lhs), Bir.LetDef);
        return .{ .function = def.params_start != def.params_end, .body = .{ .m = at.m, .d = at.d, .inst = @fromBackingInt(data.rhs) } };
    }
    const t = a.valueTarget(at.m, at.inst) orelse return null;
    if (!a.isOwn(t.m)) return null;
    const decl = a.bir(t.m).decls[t.d];
    if (decl.kind != .value) return null;
    return .{ .function = decl.params != 0, .body = .{ .m = t.m, .d = t.d, .inst = decl.body.unwrap() orelse return null } };
}

/// The program nothing is known of: one key writing ρ, its view cut short.
fn topProgram(a: *Writes, m: u32, d: u32, kind: ProgramKind, recognised: bool) Allocator.Error!Program {
    return .{
        .module = m,
        .decl = d,
        .index = null,
        .kind = kind,
        .recognised = recognised,
        .type_module = none,
        .type_inst = none,
        .init_literals = &.{},
        .keys = try a.arena().dupe(Key, &.{.{ .steps = &.{}, .writes = try a.arena().dupe(Write, &.{value(rho_path)}), .caps = .{ .w = true } }}),
        .summaries = &.{},
        .holes = &.{},
        .view_capped = true,
    };
}

/// The program a call of a platform's program constructor makes, analysed
/// (§1.1): unrecognised when the constructor or the record is not of the
/// required shape.
fn programOfCall(a: *Writes, m: u32, d: u32, body: Inst.Index) Error!Program {
    const b = a.bir(m);
    const data = b.instData(body);
    const callee: Inst.Index = @fromBackingInt(data.lhs);
    const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
    const kind = a.programKind(m, callee);
    const fields: ?Fields = if (kind != null and args.len == 1) a.programRecord(m, d, args[0]) else null;
    var recognised = kind != null and fields != null;
    if (fields) |fs| {
        if (fs.update == null or fs.view == null or fs.init == null) recognised = false;
        if (fs.update) |u| if (!a.isFunctionField(fs.m, u)) {
            recognised = false;
        };
        if (fs.view) |v| if (!a.isFunctionField(fs.m, v)) {
            recognised = false;
        };
    }
    var prog = a.analyseProgram(m, kind orelse .sandbox, if (recognised) fields else null, fields) catch |err| switch (err) {
        // Every walk catches W itself; should one ever not, the program is
        // the top — one key writing ρ, its view cut short — never an error.
        error.WorkCap => try a.topProgram(m, d, kind orelse .sandbox, recognised),
        else => |e| return e,
    };
    prog.decl = d;
    if (fields) |fs| if (fs.update) |u| {
        prog.fields_module = fs.m;
        prog.update_inst = u.int();
    };
    return prog;
}

/// One program constructor's call, found where it stands, and its program.
pub const Call = struct { module: u32, inst: u32, program: Program };

/// Every call of a program constructor in a value declaration of an
/// application module, in module index and instruction order, each
/// analysed as a program of its own: what a markup lowering that compiles
/// programs whole consumes (`browser-direct.md` §11.1). Unlike `run`, it
/// does not start from `main`, so a program a function builds is found too.
/// Whether module `m` is the program's own code (`Input.own`).
fn isOwn(a: *const Writes, m: u32) bool {
    if (a.in.own.len != 0) return a.in.own[m];
    return a.in.packages[m] == .app;
}

pub fn runCalls(a: *Writes) Allocator.Error![]const Call {
    var calls: std.ArrayList(Call) = .empty;
    const n = a.in.graph.count();
    for (0..n) |mi| {
        const m: u32 = @intCast(mi);
        if (!a.isOwn(m)) continue;
        const b = a.bir(m);
        const tags = b.insts.items(.tag);
        const data = b.insts.items(.data);
        for (b.decls, 0..) |decl, di| {
            if (!decl.kind.isValue()) continue;
            var at = decl.inst_start.int();
            while (at < decl.inst_end.int()) : (at += 1) {
                if (tags[at] != .call) continue;
                if (a.programKind(m, @fromBackingInt(data[at].lhs)) == null) continue;
                const prog = a.programOfCall(m, @intCast(di), @fromBackingInt(@intCast(at))) catch |err| switch (err) {
                    error.WorkCap => unreachable,
                    else => |e| return e,
                };
                try calls.append(a.arena(), .{ .module = m, .inst = @intCast(at), .program = prog });
            }
        }
    }
    return calls.items;
}

/// A constructor id's module and its index among that module's `Bir.ctors`.
pub fn ctorPlace(a: *const Writes, c: u32) struct { module: u32, index: u32 } {
    const m = a.ctor_module[c];
    return .{ .module = m, .index = c - a.ctor_base[m] };
}

fn analyseProgram(a: *Writes, m: u32, kind: ProgramKind, fields: ?Fields, view_fields: ?Fields) Error!Program {
    // Each program is analysed as if it were alone (§7): a write set depends
    // on the program's model type (§3.4's full-record row), and a summary's
    // caps are listed for the program that reached it.
    a.diff_memo.clearRetainingCapacity();
    a.view_args.clearRetainingCapacity();
    a.map_ctor_acc.clearRetainingCapacity();
    a.view_arms.clearRetainingCapacity();
    a.resolve_view_controls = false;
    @memset(a.summaries, .absent);
    @memset(a.summary_caps, .{});
    @memset(a.top_values, none);
    a.ctx = .{ .mode = .closed };
    a.inst_depth = 0;
    for (a.holes.items) |*h| {
        h.reads.deinit(a.gpa);
        h.key_paths.deinit(a.gpa);
        h.bound.deinit(a.gpa);
        h.sel_reads.deinit(a.gpa);
        h.sel_bound.deinit(a.gpa);
    }
    a.holes.clearRetainingCapacity();
    a.hole_index.clearRetainingCapacity();
    for (a.vholes.items) |*h| {
        h.reads.deinit(a.gpa);
        h.key_paths.deinit(a.gpa);
        h.bound.deinit(a.gpa);
        h.sel_reads.deinit(a.gpa);
        h.sel_bound.deinit(a.gpa);
    }
    a.vholes.clearRetainingCapacity();
    a.vhole_index.clearRetainingCapacity();
    for (a.vedges.items) |*h| {
        h.reads.deinit(a.gpa);
        h.key_paths.deinit(a.gpa);
        h.bound.deinit(a.gpa);
        h.sel_reads.deinit(a.gpa);
        h.sel_bound.deinit(a.gpa);
    }
    a.vedges.clearRetainingCapacity();
    a.vedge_index.clearRetainingCapacity();
    for (a.vargs.items) |*h| {
        h.reads.deinit(a.gpa);
        h.key_paths.deinit(a.gpa);
        h.bound.deinit(a.gpa);
        h.sel_reads.deinit(a.gpa);
        h.sel_bound.deinit(a.gpa);
    }
    a.vargs.clearRetainingCapacity();
    a.varg_index.clearRetainingCapacity();
    for (a.vlets.items) |*h| {
        h.reads.deinit(a.gpa);
        h.key_paths.deinit(a.gpa);
        h.bound.deinit(a.gpa);
        h.sel_reads.deinit(a.gpa);
        h.sel_bound.deinit(a.gpa);
    }
    a.vlets.clearRetainingCapacity();
    a.vlet_index.clearRetainingCapacity();
    for (a.sites.items) |*st| st.holders.deinit(a.gpa);
    a.sites.clearRetainingCapacity();
    a.site_index.clearRetainingCapacity();
    a.cur_site = none;
    a.recursive.clearRetainingCapacity();
    a.mu_escapes.clearRetainingCapacity();
    a.map_sites.clearRetainingCapacity();
    a.model_type = null;
    var prog: Program = .{
        .module = m,
        .decl = 0,
        .index = null,
        .kind = kind,
        .recognised = fields != null,
        .type_module = none,
        .type_inst = none,
        .init_literals = &.{},
        .keys = &.{},
        .summaries = &.{},
        .holes = &.{},
    };
    var init_model: u32 = none;
    if (fields) |fs| {
        var frame = try a.newFrame(fs.m, fs.frame_decl, 0);
        // The model type: `update`'s second parameter, as annotated.
        const upd = fs.update.?;
        if (a.valueTarget(fs.m, upd)) |t| {
            prog.update_module = t.m;
            prog.update_decl = t.d;
            const decl = a.bir(t.m).decls[t.d];
            if (decl.annotation.unwrap()) |ann| {
                const ab = a.bir(t.m);
                if (ab.instTag(ann) == .type_fn) {
                    const ps = ab.extraSlice(ab.subRange(@fromBackingInt(ab.instData(ann).lhs)), Inst.Index);
                    if (ps.len == 2) {
                        prog.type_module = t.m;
                        prog.type_inst = ps[1].int();
                        a.model_type = .{ .m = t.m, .inst = ps[1].int(), .env = &.{} };
                        // The message type's constructors, for `(any)`.
                        switch (try a.tyResolve(.{ .m = t.m, .inst = ps[0].int(), .env = &.{} })) {
                            .nominal => |n| {
                                const ctors = a.bir(n.m).declCtors(a.bir(n.m).decls[n.d]);
                                prog.msg_ctors = @intCast(ctors.len);
                                if (ctors.len == 1) prog.msg_only = a.in.interner.slice(a.bir(n.m).symbol(ctors[0].name));
                            },
                            else => {},
                        }
                    }
                }
            }
        }
        // The pushed-state routes (`findRoutes`), before any key is read.
        if (a.in.in_place.len != 0 and prog.update_decl != none and prog.update_module == fs.m and a.model_type != null) prog.routes = try a.findRoutes(fs.m, prog.update_decl, kind);
        // Under `Input.effects`, `init` and each key are read through the
        // platform's functions, as the subscriptions are: a command a
        // layer's function makes — `Navigation.pushUrl` — is read as its
        // `Cmd.perform` (`browser-inline.md` §10.4).
        a.walk_platform = a.in.effects != null;
        defer a.walk_platform = false;
        // init (§3.5).
        a.ctx = .{ .mode = .init };
        init_model = blk: {
            // `init` is a function: of the address and the key for an
            // application, of `⊤` for every other kind (`boundary.md`
            // §9.8.16). A lambda of `⊤` written in the record is its body,
            // evaluated where the record is, as the mount evaluates it
            // (`Lower.programInit`); any other function is applied, to
            // arguments that hold nothing the program wrote.
            if (a.unitLambdaBody(fs.m, fs.init.?)) |body| if (kind != .application) {
                var r = a.eval(&frame, body, 0) catch |err| switch (err) {
                    error.WorkCap => break :blk try a.freshEmpty(),
                    else => |e| return e,
                };
                if (a.in.effects != null and kind.commands()) prog.init_command = try a.commandOf(r);
                if (kind == .element or kind == .document) r = try a.proj(r, .tuple, 0, 0);
                break :blk r;
            };
            const v = a.eval(&frame, fs.init.?, 0) catch |err| switch (err) {
                error.WorkCap => break :blk try a.freshEmpty(),
                else => |e| return e,
            };
            const fe = try a.freshEmpty();
            const args: []const u32 = if (kind == .application) &.{ fe, fe } else &.{fe};
            var r = a.apply(v, args, 0) catch |err| switch (err) {
                error.WorkCap => break :blk try a.freshEmpty(),
                else => |e| return e,
            };
            if (a.in.effects != null and kind.commands()) prog.init_command = try a.commandOf(r);
            if (kind == .element or kind == .document or kind == .application) r = try a.proj(r, .tuple, 0, 0);
            break :blk r;
        };
        var lits: std.ArrayList(u32) = .empty;
        try a.literalPaths(init_model, rho_path, &lits);
        prog.init_literals = lits.items;
        // What `init` spent is its own: the keys start with a budget of theirs.
        a.ctx = .{ .mode = .closed };
        // Keys (§4.4).
        const update_fun = try a.eval(&frame, upd, 0);
        var keys: std.ArrayList(Key) = .empty;
        var leaves: u32 = 1;
        var path_steps: std.ArrayList(KeyStep) = .empty;
        defer path_steps.deinit(a.gpa);
        try a.keyTree(kind, update_fun, 0, &path_steps, &keys, &leaves);
        prog.keys = keys.items;
        // The model's fields: by `update`'s annotation, or else by what
        // `init` makes — a record literal of every field, a literal, a
        // constructor — and unknown when neither says (an error, never a
        // guess: `browser-inline.md` §5).
        prog.model_fields = if (a.model_type != null)
            (if (try a.fieldsAt(rho_path)) |model_fields| @intCast(model_fields.len) else 0)
        else if (try a.viewModelFields(fs)) |n|
            n
        else switch (a.termTag(init_model)) {
            .rec => if (a.termWord(init_model, 1) == none and a.termWord(init_model, 2) == 0) (a.termLen(init_model) - 3) / 2 else none,
            // *Amended 2026-12-10 (`browser-inline.md` §8.7):* a list, and a
            // number `Basics` computes, are one value too.
            .lit, .con, .lst, .lst_lit => 0,
            else => if (a.initNumber(fs, kind)) 0 else none,
        };
    }
    // Subscription values include the captures of their taggers.
    if (view_fields) |fs| if (fs.subscriptions) |si| {
        prog.subscriptions_module = fs.m;
        prog.subscriptions_inst = si.int();
        var frame = try a.newFrame(fs.m, fs.frame_decl, 0);
        a.ctx = .{ .mode = .closed };
        a.walk_platform = a.in.effects != null;
        defer a.walk_platform = false;
        const fun = try a.eval(&frame, si, 0);
        var result = a.applyDirect(fun, &.{try a.mkSame(rho_path)}, 0) catch |err| switch (err) {
            error.WorkCap => none,
            else => |e| return e,
        };
        // An application's set is the program's followed by
        // `Navigation.onUrlRequest onUrlRequest` and
        // `Navigation.hookUrlChange onUrlChange`, as `browser-tea`'s
        // `Tea.application` batches them (`browser-inline.md` §10.3).
        // A set that reads the model is answered as one (`browser-inline.md`
        // §3, amended 2026-11-23), which the lowering refuses for an
        // application, rather than as a set the pass could not read.
        const own_reads_model = result != none and for (a.deps_t.get(try a.deps(result))) |p| {
            if (a.rootOf(p) == rho_path) break true;
        } else false;
        if (kind == .application and a.in.effects != null and result != none and !own_reads_model) result = a.applicationSubscriptions(&frame, fs, result) catch |err| switch (err) {
            error.WorkCap => none,
            else => |e| return e,
        };
        if (result != none) prog.subscription_reads = try a.arena().dupe(u32, a.deps_t.get(try a.deps(result)));
        if (a.in.effects != null) prog.subscriptions = try a.readSubscriptions(result, prog.keys);
    };
    // The view (§3.6).
    var view_complete = false;
    // A walk that shared a call it may not is made again, never sharing
    // that call (write-sets.md, amended 2026-12-27, *two calls that give the
    // same facts*): each round never shares one more call path, and past
    // `memo_rounds` it shares none.
    const spread_before = a.spread_seen;
    var round: u32 = 0;
    a.memo_poison.clearRetainingCapacity();
    a.memo_poison_keys.clearRetainingCapacity();
    a.node_key.clearRetainingCapacity();
    a.memo_off = !a.in.share;
    while (true) : (round += 1) {
        if (round >= memo_rounds) a.memo_off = true;
        try a.resetView();
        a.spread_seen = spread_before;
        view_complete = false;
        prog.view_capped = false;
        prog.view_reads = &.{rho_path};
        prog.title_reads = &.{rho_path};
        a.memo_hits = 0;
        a.memo_misses = 0;
        try a.viewWalk(&prog, kind, view_fields, &view_complete);
        if (a.memo_off) break;
        if (!a.memo_bad and try a.memoCheck()) break;
        // A walk the work cap cut short stops at another call each time a
        // round shares less, and a path that shares another's may have been
        // called fewer times than the other only because the cut came
        // between them: the next round shares nothing.
        if (prog.view_capped) a.memo_off = true;
    }
    a.ctx = .{ .mode = .closed };
    a.resolve_view_controls = true;
    prog.path_aliases = try a.finishAliases();
    prog.holes = try a.finishHoles(a.holes.items, init_model, false);
    prog.vholes = try a.finishHoles(a.vholes.items, init_model, true);
    prog.vedges = try a.finishHoles(a.vedges.items, init_model, true);
    prog.vargs = try a.finishHoles(a.vargs.items, init_model, true);
    prog.vlets = try a.finishHoles(a.vlets.items, none, true);
    const hole_calls = try a.arena().alloc(HoleCall, a.hole_calls.count());
    for (a.hole_calls.keys(), a.hole_calls.values(), hole_calls) |at, inst, *o| o.* = .{ .module = @intCast(at >> 32), .token = @truncate(at), .inst = inst };
    prog.hole_calls = hole_calls;
    // A cut-short walk cannot prove an unvisited arm unreachable.
    if (view_complete and !prog.view_capped) {
        const arms = try a.arena().alloc(ViewArm, a.view_arms.count());
        var entries = a.view_arms.iterator();
        var i: usize = 0;
        while (entries.next()) |entry| : (i += 1) {
            const key = entry.key_ptr.*;
            arms[i] = .{ .module = key.module, .body = key.token, .path = try a.arena().dupe(u64, if (key.path == 0) &.{} else a.call_paths.items[key.path]), .live = entry.value_ptr.* };
        }
        prog.varms = arms;
    }
    return a.finishProgram(&prog, kind);
}

/// `memoCall` stops sharing past this many framed walks when fewer than
/// one in `memo_yield` calls was shared.
const memo_probe: u32 = 4096;
const memo_yield: u32 = 4;

/// The most rounds `analyseProgram` makes the view walk in sharing calls.
const memo_rounds: u32 = 16;

/// Each call path that shares another's facts, both spelled.
fn finishAliases(a: *Writes) Error![]const PathAlias {
    var out: std.ArrayList(PathAlias) = .empty;
    for (a.node_alias.items, 0..) |to, from| if (to != none) try out.append(a.arena(), .{
        .from = try a.arena().dupe(u64, a.call_paths.items[from]),
        .to = try a.arena().dupe(u64, a.call_paths.items[to]),
    });
    return out.items;
}

fn clearHoles(a: *Writes, list: *std.ArrayList(HoleAcc)) void {
    for (list.items) |*h| h.deinit(a.gpa);
    list.clearRetainingCapacity();
}

/// Everything a view walk records, empty again.
fn resetView(a: *Writes) Allocator.Error!void {
    a.clearHoles(&a.holes);
    a.hole_index.clearRetainingCapacity();
    a.clearHoles(&a.vholes);
    a.vhole_index.clearRetainingCapacity();
    a.clearHoles(&a.vedges);
    a.vedge_index.clearRetainingCapacity();
    a.clearHoles(&a.vargs);
    a.varg_index.clearRetainingCapacity();
    a.hole_calls.clearRetainingCapacity();
    a.clearHoles(&a.vlets);
    a.vlet_index.clearRetainingCapacity();
    for (a.sites.items) |*st| st.holders.deinit(a.gpa);
    a.sites.clearRetainingCapacity();
    a.site_index.clearRetainingCapacity();
    a.cur_site = none;
    a.recursive.clearRetainingCapacity();
    a.map_sites.clearRetainingCapacity();
    a.view_args.clearRetainingCapacity();
    a.map_ctor_acc.clearRetainingCapacity();
    a.view_arms.clearRetainingCapacity();
    a.resolve_view_controls = false;
    a.entry_call = null;
    a.let_reads = 0;
    a.let_depth = 0;
    a.inst_depth = 0;
    a.loop_sig = 0;
    a.alt_loop = none;
    a.alt_loops = 0;
    a.memoClear();
    a.memo_bad = false;
    try a.rootCallPath();
    @memset(a.node_used.items, false);
    @memset(a.node_memo.items, none);
    @memset(a.node_alias.items, none);
    @memset(a.node_shared.items, 0);
    @memset(a.node_visits.items, 0);
    @memset(a.node_open.items, 0);
}

/// One walk of the view (§3.6).
fn viewWalk(a: *Writes, prog: *Program, kind: ProgramKind, view_fields: ?Fields, view_complete: *bool) Error!void {
    if (view_fields) |fs| if (fs.view) |vi| if (a.isFunctionField(fs.m, vi)) {
        var frame = try a.newFrame(fs.m, fs.frame_decl, 0);
        a.ctx = .{ .mode = .view };
        const view_fun = try a.eval(&frame, vi, 0);
        const result = a.applyDirect(view_fun, &.{try a.mkSame(rho_path)}, 0) catch |err| switch (err) {
            error.WorkCap => cap: {
                prog.view_capped = true;
                break :cap none;
            },
            else => |e| return e,
        };
        view_complete.* = result != none and !a.ctx.caps.any();
        a.resolve_view_controls = true;
        if (result != none) {
            var reads: std.ArrayList(u32) = .empty;
            defer reads.deinit(a.gpa);
            try a.anchors(result, &reads);
            prog.view_reads = try a.arena().dupe(u32, reads.items);
            if (view_complete.* and (kind == .document or kind == .application)) {
                reads.clearRetainingCapacity();
                try a.anchors(a.titleOf(result), &reads);
                prog.title_reads = try a.arena().dupe(u32, reads.items);
            }
        }
    };
}

/// The rest of a program's facts, once its view walk is done.
fn finishProgram(a: *Writes, prog_: *Program, kind: ProgramKind) Error!Program {
    var prog = prog_.*;
    // A view cut short says so, and every hole it met reads ρ: the top,
    // never a partial read set (§6.1).
    if (prog.view_capped) for ([_][]Hole{ prog.holes, prog.vholes, prog.vlets }) |list| for (list) |*h| {
        h.reads = try a.arena().dupe(u32, &.{rho_path});
        h.bound = try a.arena().dupe(u8, &.{0});
        h.selector = null;
        h.bake = false;
        h.key_paths = &.{};
        h.each_path = none;
        h.row_path = none;
        h.init_rows = &.{};
    };
    prog.sites = try a.finishSites(prog.holes);
    prog.carriers = .{
        .commands = kind == .element or kind == .document or kind == .application,
        .maps = try a.finishMaps(),
        .msg_whole = a.msgWhole(prog.keys),
    };
    var capped: std.ArrayList(Capped) = .empty;
    for (a.summary_caps, 0..) |c, id| {
        if (!c.w and !c.s and !c.i) continue;
        const mm = a.fnModule(@intCast(id));
        try capped.append(a.arena(), .{ .module = mm, .decl = @as(u32, @intCast(id)) - a.fn_base[mm], .caps = c });
    }
    prog.summaries = capped.items;
    prog.view_params = try a.finishViewParams();
    const maps = try a.arena().alloc(MapCtor, a.map_ctor_acc.items.len);
    for (maps, a.map_ctor_acc.items) |*mc, x| mc.* = .{ .path = try a.arena().dupe(u64, if (x[0] == 0 or x[0] >= a.call_paths.items.len) &.{} else a.call_paths.items[x[0]]), .ctor = x[1] };
    prog.map_ctors = maps;
    return prog;
}

/// The `title` of a document view's result: the field's term when the
/// result is the record the view wrote, and otherwise the whole result,
/// which reads no less.
fn titleOf(a: *const Writes, result: u32) u32 {
    if (a.termTag(result) != .rec) return result;
    var i: u32 = 3;
    while (i < a.termLen(result)) : (i += 2) {
        const name = a.in.interner.slice(@fromBackingInt(a.termWord(result, i)));
        if (std.mem.eql(u8, name, "title")) return a.termWord(result, i + 1);
    }
    return result;
}

fn finishViewParams(a: *Writes) Error![]const ViewParam {
    var out: std.ArrayList(ViewParam) = .empty;
    var it = a.view_args.iterator();
    while (it.next()) |entry| {
        const k = entry.key_ptr.*;
        const v = entry.value_ptr.*;
        var vp: ViewParam = .{ .module = k.module, .param = k.token, .path = try a.arena().dupe(u64, if (k.path == 0 or k.path >= a.call_paths.items.len) &.{} else a.call_paths.items[k.path]) };
        if (!v.varied and v.controls == 0 and !v.controlled) {
            if (v.paths) |ps| {
                if (ps.len == 1 and a.rootOf(ps[0]) == rho_path and !a.hasStarOrUnknown(ps[0])) vp.exact = ps[0];
            } else if (v.closed != none) vp.constant = true;
        }
        try out.append(a.arena(), vp);
    }
    std.mem.sort(ViewParam, out.items, {}, struct {
        fn less(_: void, x: ViewParam, y: ViewParam) bool {
            if (x.module != y.module) return x.module < y.module;
            if (x.param != y.param) return x.param < y.param;
            return std.mem.order(u64, x.path, y.path) == .lt;
        }
    }.less);
    return out.items;
}

// ---------------------------------------------------------------------------
// Routes (`browser-inline.md` §8.4, amended 2026-10-22)
// ---------------------------------------------------------------------------

const RouteWalk = struct {
    rows: std.ArrayList(RouteRow) = .empty,
    sites: std.ArrayList(RouteSite) = .empty,
    /// Per declaration of the program's module, the calls the walk took.
    calls: []u32,
    ok: bool = true,
    /// `Tea.element`: `update`'s tails are pairs, each walked at its model
    /// when its command is `Cmd.none`.
    element: bool = false,
};

/// The routes of `update`, declaration `d` of module `m`: its body walked to
/// its tails through `case`s, `let`s and calls of the module's functions that
/// hand the model on, nothing on the way reading the model. A tail that
/// gives a field of the model `F x model.f`, `F` a function whose body is
/// `Result.withDefault D old` with `D` not reading `old`, is a route; every
/// declaration the walk entered must be called only where the walk called it,
/// or there are none.
fn findRoutes(a: *Writes, m: u32, d: u32, kind: ProgramKind) Error!Routes {
    const b = a.bir(m);
    const decl = b.decls[d];
    const params = b.extraSlice(.{ .start = decl.params_start, .end = decl.params_end }, Inst.Index);
    if (params.len != 2 or b.instTag(params[1]) != .pat_var) return .{};
    const body = decl.body.unwrap() orelse return .{};
    if (kind != .element and kind != .sandbox) return .{};
    var walk: RouteWalk = .{ .calls = try a.arena().alloc(u32, b.decls.len), .element = kind == .element };
    @memset(walk.calls, 0);
    walk.calls[d] = 1;
    try a.routeWalk(&walk, m, b.instData(params[1]).lhs, body, 0);
    if (!walk.ok or walk.sites.items.len == 0) return .{};
    // Every declaration the walk entered is called only where it did: its
    // references in its own module, and those of every other module, which
    // name it by its interface row.
    const refs = try a.arena().alloc(u32, b.decls.len);
    @memset(refs, 0);
    for (a.in.birs, 0..) |ob, om| {
        const tags = ob.insts.items(.tag);
        const data = ob.insts.items(.data);
        for (tags, data) |tag, x| switch (tag) {
            .top => if (om == m and x.lhs < refs.len) {
                refs[x.lhs] += 1;
            },
            .ext_value => if (x.lhs == m and m < a.in.provenance.len) {
                const d2 = a.in.provenance[m].valueDecl(x.rhs) orelse continue;
                if (d2.int() < refs.len) refs[d2.int()] += 1;
            },
            else => {},
        };
    }
    for (walk.calls, refs) |c, r| if (c != 0 and c != r) return .{};
    // A function the walk entered from two tails was walked twice, so its
    // sites are listed twice; one is kept. Rows a tail began and abandoned
    // (a record with a field no route gives) name no site and are unused.
    var unique: std.ArrayList(RouteSite) = .empty;
    for (walk.sites.items) |site| {
        const gop = try a.route_sites.getOrPut(a.gpa, (@as(u64, site.module) << 32) | site.inst);
        if (gop.found_existing) continue;
        gop.value_ptr.* = site;
        try unique.append(a.arena(), site);
    }
    a.route_rows = walk.rows.items;
    return .{ .rows = walk.rows.items, .sites = unique.items };
}

fn readsModel(a: *Writes, m: u32, inst: Inst.Index, local: u32) Error!bool {
    return Lift.readsLocal(a.bir(m), a.arena(), inst.int(), local);
}

fn routeWalk(a: *Writes, w: *RouteWalk, m: u32, model: u32, body: Inst.Index, depth: u32) Error!void {
    if (!w.ok) return;
    if (depth > 16) {
        w.ok = false;
        return;
    }
    const b = a.bir(m);
    const data = b.instData(body);
    switch (b.instTag(body)) {
        .local => {},
        .let => {
            for (b.extraSlice(b.subRange(@fromBackingInt(data.lhs)), Inst.Index)) |item| {
                switch (b.instTag(item)) {
                    .let_def, .let_pattern, .let_stmt => if (try a.readsModel(m, @fromBackingInt(b.instData(item).rhs), model)) {
                        w.ok = false;
                        return;
                    },
                    else => {},
                }
            }
            try a.routeWalk(w, m, model, @fromBackingInt(data.rhs), depth + 1);
        },
        .case => {
            if (try a.readsModel(m, @fromBackingInt(data.lhs), model)) {
                w.ok = false;
                return;
            }
            if (try a.keyedRoute(w, m, model, body)) return;
            for (b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index)) |br| {
                if (b.instTag(br) != .branch) continue;
                try a.routeWalk(w, m, model, @fromBackingInt(b.instData(br).rhs), depth + 1);
            }
        },
        .call => {
            const callee: Inst.Index = @fromBackingInt(data.lhs);
            const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            var at: ?usize = null;
            for (args, 0..) |arg, i| {
                if (b.instTag(arg) == .local and b.instData(arg).lhs == model) {
                    if (at != null) {
                        w.ok = false;
                        return;
                    }
                    at = i;
                } else if (try a.readsModel(m, arg, model)) {
                    w.ok = false;
                    return;
                }
            }
            const i = at orelse return;
            // A function of the module handed the model: walked in turn.
            if (b.instTag(callee) != .top) {
                w.ok = false;
                return;
            }
            const d2 = b.instData(callee).lhs;
            const decl = b.decls[d2];
            const params = b.extraSlice(.{ .start = decl.params_start, .end = decl.params_end }, Inst.Index);
            if (params.len != args.len or b.instTag(params[i]) != .pat_var) {
                w.ok = false;
                return;
            }
            w.calls[d2] += 1;
            try a.routeWalk(w, m, b.instData(params[i]).lhs, decl.body.unwrap() orelse return, depth + 1);
        },
        .record_update => {
            const base: Inst.Index = @fromBackingInt(data.lhs);
            if (b.instTag(base) != .local or b.instData(base).lhs != model) {
                if (try a.readsModel(m, body, model)) w.ok = false;
                return;
            }
            const fields = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Bir.Field);
            var rows: std.ArrayList(u32) = .empty;
            var raws: std.ArrayList(u32) = .empty;
            for (fields) |fld| {
                const row = (try a.routeRow(w, m, model, @backingInt(b.symbol(fld.name)), fld.value)) orelse return;
                try rows.append(a.arena(), row.row);
                try raws.append(a.arena(), row.raw);
            }
            try w.sites.append(a.arena(), .{ .module = m, .inst = body.int(), .kind = .update, .rows = rows.items, .raws = raws.items, .model = model });
        },
        .record => {
            // Every field of the model, each a route.
            const model_fields = (try a.fieldsAt(rho_path)) orelse return;
            const fields = b.extraSlice(Bir.inlineRange(data), Bir.Field);
            if (fields.len != model_fields.len) return;
            var rows: std.ArrayList(u32) = .empty;
            var raws: std.ArrayList(u32) = .empty;
            for (fields) |fld| {
                const row = (try a.routeRow(w, m, model, @backingInt(b.symbol(fld.name)), fld.value)) orelse return;
                try rows.append(a.arena(), row.row);
                try raws.append(a.arena(), row.raw);
            }
            try w.sites.append(a.arena(), .{ .module = m, .inst = body.int(), .kind = .record, .rows = rows.items, .raws = raws.items, .model = model });
        },
        .tuple => if (w.element) {
            // `update`'s pair: its model walked, when its command is
            // `Cmd.none`; a tail with another command is no route.
            const items = b.extraSlice(Bir.inlineRange(data), Inst.Index);
            if (items.len != 2) return;
            const fx = a.in.effects orelse return;
            const t = a.valueTarget(m, items[1]) orelse return;
            if (t.m != fx.cmd_none.m or t.d != fx.cmd_none.d) return;
            try a.routeWalk(w, m, model, items[0], depth + 1);
        },
        // Any other tail is no route, and is lowered as written: what it
        // returns, the model or a value that holds part of it, is no copy,
        // so the routes' copies never meet it.
        else => {},
    }
}

/// A `case` on a key whose branches are each a string literal giving one
/// field `F x model.f`, the same `x` in each, and a default that is the
/// model: a keyed route, one row per branch.
fn keyedRoute(a: *Writes, w: *RouteWalk, m: u32, model: u32, case: Inst.Index) Error!bool {
    const b = a.bir(m);
    const data = b.instData(case);
    var rows: std.ArrayList(u32) = .empty;
    var keys: std.ArrayList([]const u8) = .empty;
    var raw: ?Inst.Index = null;
    var default = false;
    // Each branch is an `update` site too, which the pass reads as the copy
    // it is (`routeValue`); the lowering writes the `case` whole.
    var inner: std.ArrayList(RouteSite) = .empty;
    for (b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index)) |br| {
        if (b.instTag(br) != .branch) return false;
        const pattern: Inst.Index = @fromBackingInt(b.instData(br).lhs);
        const arm_body: Inst.Index = @fromBackingInt(b.instData(br).rhs);
        switch (b.instTag(pattern)) {
            .pat_wild => {
                if (default or b.instTag(arm_body) != .local or b.instData(arm_body).lhs != model) return false;
                default = true;
            },
            .pat_string => {
                if (default or b.instTag(arm_body) != .record_update) return false;
                const vd = b.instData(arm_body);
                const base: Inst.Index = @fromBackingInt(vd.lhs);
                if (b.instTag(base) != .local or b.instData(base).lhs != model) return false;
                const fields = b.extraSlice(b.subRange(@fromBackingInt(vd.rhs)), Bir.Field);
                if (fields.len != 1) return false;
                const mark = w.rows.items.len;
                const row = (try a.routeRow(w, m, model, @backingInt(b.symbol(fields[0].name)), fields[0].value)) orelse {
                    w.rows.shrinkRetainingCapacity(mark);
                    return false;
                };
                const x: Inst.Index = @fromBackingInt(row.raw);
                if (b.instTag(x) != .local) return false;
                if (raw) |r| {
                    if (b.instData(r).lhs != b.instData(x).lhs) return false;
                } else raw = x;
                for (rows.items) |other| if (w.rows.items[other].field == w.rows.items[row.row].field) return false;
                try rows.append(a.arena(), row.row);
                try keys.append(a.arena(), b.bytes(pattern));
                try inner.append(a.arena(), .{ .module = m, .inst = arm_body.int(), .kind = .update, .rows = try a.arena().dupe(u32, &.{row.row}), .raws = try a.arena().dupe(u32, &.{row.raw}), .model = model });
            },
            else => return false,
        }
    }
    if (!default or rows.items.len == 0) return false;
    try w.sites.appendSlice(a.arena(), inner.items);
    try w.sites.append(a.arena(), .{ .module = m, .inst = case.int(), .kind = .keyed, .rows = rows.items, .raws = try a.arena().dupe(u32, &.{raw.?.int()}), .keys = keys.items, .model = model });
    return true;
}

/// Field `field` given `arm_body`: a route row when `arm_body` is `F x
/// model.field`, `F` a route function and the field's type a record; null
/// otherwise.
fn routeRow(a: *Writes, w: *RouteWalk, m: u32, model: u32, field: u32, given: Inst.Index) Error!?struct { row: u32, raw: u32 } {
    const b = a.bir(m);
    if (b.instTag(given) != .call) return null;
    const vd = b.instData(given);
    const args = b.extraSlice(b.subRange(@fromBackingInt(vd.rhs)), Inst.Index);
    if (args.len != 2) return null;
    // `x` a path of locals, which reads nothing that can run: the loader
    // reads every route's `x` before its first function runs.
    if (!a.isPathExpr(m, args[0]) or try a.readsModel(m, args[0], model)) return null;
    if (b.instTag(args[1]) != .field_access) return null;
    const fa = b.instData(args[1]);
    const read: Inst.Index = @fromBackingInt(fa.lhs);
    if (b.instTag(read) != .local or b.instData(read).lhs != model) return null;
    if (@backingInt(b.symbol(@fromBackingInt(fa.rhs))) != field) return null;
    const t = a.valueTarget(m, @fromBackingInt(vd.lhs)) orelse return null;
    // Another module's function: the route's row, a constant of the
    // program's module, names it before the module's own declarations.
    if (t.m == m or !try a.routeFunction(t.m, t.d)) return null;
    const at = try a.mkPath(rho_path, .field, field, 0);
    const plan = (try a.copyPlan(at, 0)) orelse return null;
    var row: RouteRow = .{ .field = field, .fn_module = t.m, .fn_decl = t.d, .plan = plan, .module = m, .call = given.int(), .decode = a.decodeOrKeep(t.m, t.d) };
    if (row.decode == none) if (try a.decodeOrKeepCase(m, t.m, t.d)) |form| {
        row.decode = form.decode;
        row.case_form = true;
        row.consts = form.consts;
        row.copied = form.copied;
    };
    try w.rows.append(a.arena(), row);
    return .{ .row = @intCast(w.rows.items.len - 1), .raw = args[0].int() };
}

/// Whether `(m, d)` is `λx old → e` whose result is `old` itself or a value
/// that holds nothing of `old`: `old` is read only as a whole tail of `e` —
/// through `let`s and `case`s none of whose definitions or scrutinees read
/// it — or as the default of a tail `Result.withDefault D old`; every other
/// tail reads nothing of `old` (§8.4, amended 2026-10-23, #896).
fn routeFunction(a: *Writes, m: u32, d: u32) Error!bool {
    const b = a.bir(m);
    const decl = b.decls[d];
    if (decl.kind != .value) return false;
    const params = b.extraSlice(.{ .start = decl.params_start, .end = decl.params_end }, Inst.Index);
    if (params.len != 2 or b.instTag(params[1]) != .pat_var) return false;
    const old = b.instData(params[1]).lhs;
    const body = decl.body.unwrap() orelse return false;
    return a.oldAtTails(m, body, old, 0);
}

/// The `Json.decodeValue x` call of `(m, d)` when its body is exactly
/// `Result.withDefault (Json.decodeValue x) old`, `x` and `old` its two
/// parameters: what the source writes as "the decoded value, or the old one
/// when it does not decode" (§8.4, amended 2026-10-24); `none` otherwise.
fn decodeOrKeep(a: *const Writes, m: u32, d: u32) u32 {
    const b = a.bir(m);
    const decl = b.decls[d];
    const params = b.extraSlice(.{ .start = decl.params_start, .end = decl.params_end }, Inst.Index);
    if (params.len != 2 or b.instTag(params[0]) != .pat_var or b.instTag(params[1]) != .pat_var) return none;
    const body = decl.body.unwrap() orelse return none;
    if (!a.callsCore(m, body, "Result", "withDefault")) return none;
    const args = b.extraSlice(b.subRange(@fromBackingInt(b.instData(body).rhs)), Inst.Index);
    if (args.len != 2 or b.instTag(args[1]) != .local or b.instData(args[1]).lhs != b.instData(params[1]).lhs) return none;
    const decode = args[0];
    if (!a.callsCore(m, decode, "Json", "decodeValue")) return none;
    const decode_args = b.extraSlice(b.subRange(@fromBackingInt(b.instData(decode).rhs)), Inst.Index);
    if (decode_args.len != 1 or b.instTag(decode_args[0]) != .local or b.instData(decode_args[0]).lhs != b.instData(params[0]).lhs) return none;
    return decode.int();
}

/// The `Json.decodeValue x` call of `(m, d)` when its body is exactly
/// `case Json.decodeValue x of Ok new → { … }; Err _ → old`, `x` and `old`
/// its two parameters, each field of the record `new`'s field of the same
/// name or a constant: what the source writes as "the decoded value with
/// these constants, or the old one when it does not decode" (§8.4, amended
/// 2026-10-24, #946); null otherwise. A constant is an integer, float or
/// string literal, or a constructor of another module than `program`'s
/// and `m` (one of `m`'s own is a `.ctor`, and refused), which the emitter
/// asks further (`Emit.shapeRoutes`).
fn decodeOrKeepCase(a: *Writes, program: u32, m: u32, d: u32) Error!?struct { decode: u32, consts: []const RowConst, copied: []const u32 } {
    const b = a.bir(m);
    const decl = b.decls[d];
    const params = b.extraSlice(.{ .start = decl.params_start, .end = decl.params_end }, Inst.Index);
    if (params.len != 2 or b.instTag(params[0]) != .pat_var or b.instTag(params[1]) != .pat_var) return null;
    const body = decl.body.unwrap() orelse return null;
    if (b.instTag(body) != .case) return null;
    const scrutinee: Inst.Index = @fromBackingInt(b.instData(body).lhs);
    if (!a.callsCore(m, scrutinee, "Json", "decodeValue")) return null;
    const decode_args = b.extraSlice(b.subRange(@fromBackingInt(b.instData(scrutinee).rhs)), Inst.Index);
    if (decode_args.len != 1 or b.instTag(decode_args[0]) != .local or b.instData(decode_args[0]).lhs != b.instData(params[0]).lhs) return null;
    const ok = a.findCtor("Result", "Ok");
    const err = a.findCtor("Result", "Err");
    if (ok == none or err == none) return null;
    const branches = b.extraSlice(b.subRange(@fromBackingInt(b.instData(body).rhs)), Inst.Index);
    if (branches.len != 2) return null;
    var record: ?Inst.Index = null;
    var new_local: u32 = none;
    var kept = false;
    for (branches) |br| {
        if (b.instTag(br) != .branch) return null;
        const pat: Inst.Index = @fromBackingInt(b.instData(br).lhs);
        const arm: Inst.Index = @fromBackingInt(b.instData(br).rhs);
        if (b.instTag(pat) != .pat_ctor) return null;
        const c = a.ctorTarget(m, @fromBackingInt(b.instData(pat).lhs)) orelse return null;
        const subs = b.extraSlice(b.subRange(@fromBackingInt(b.instData(pat).rhs)), Inst.Index);
        if (subs.len != 1) return null;
        if (c == ok) {
            if (b.instTag(subs[0]) != .pat_var or b.instTag(arm) != .record) return null;
            new_local = b.instData(subs[0]).lhs;
            record = arm;
        } else if (c == err) {
            if (b.instTag(subs[0]) != .pat_wild and b.instTag(subs[0]) != .pat_var) return null;
            if (b.instTag(arm) != .local or b.instData(arm).lhs != b.instData(params[1]).lhs) return null;
            kept = true;
        } else return null;
    }
    const rec = record orelse return null;
    if (!kept) return null;
    var consts: std.ArrayList(RowConst) = .empty;
    var copied: std.ArrayList(u32) = .empty;
    for (b.extraSlice(Bir.inlineRange(b.instData(rec)), Bir.Field)) |fld| {
        const name = @backingInt(b.symbol(fld.name));
        const v = fld.value;
        switch (b.instTag(v)) {
            .field_access => {
                const fa = b.instData(v);
                const base: Inst.Index = @fromBackingInt(fa.lhs);
                if (b.instTag(base) != .local or b.instData(base).lhs != new_local) return null;
                if (@backingInt(b.symbol(@fromBackingInt(fa.rhs))) != name) return null;
                try copied.append(a.arena(), name);
            },
            .int, .float, .string => try consts.append(a.arena(), .{ .field = name, .value = v.int() }),
            .ext_ctor => {
                const owner = b.instData(v).lhs;
                if (owner == program) return null;
                try consts.append(a.arena(), .{ .field = name, .value = v.int() });
            },
            else => return null,
        }
    }
    return .{ .decode = scrutinee.int(), .consts = consts.items, .copied = copied.items };
}

/// Whether `e` of module `m` is a call of core's `module.name`.
fn callsCore(a: *const Writes, m: u32, e: Inst.Index, module: []const u8, name: []const u8) bool {
    const b = a.bir(m);
    if (b.instTag(e) != .call) return false;
    const t = a.valueTarget(m, @fromBackingInt(b.instData(e).lhs)) orelse return false;
    return a.in.packages[t.m] == .core and std.mem.eql(u8, a.in.module_names[t.m], module) and std.mem.eql(u8, a.declName(t.m, t.d), name);
}

fn oldAtTails(a: *Writes, m: u32, e: Inst.Index, old: u32, depth: u32) Error!bool {
    if (depth > 16) return false;
    const b = a.bir(m);
    const data = b.instData(e);
    switch (b.instTag(e)) {
        // `old` itself, or another local, which no definition or scrutinee
        // on the way bound from `old`.
        .local => return true,
        .let => {
            for (b.extraSlice(b.subRange(@fromBackingInt(data.lhs)), Inst.Index)) |item| switch (b.instTag(item)) {
                .let_def, .let_pattern, .let_stmt => if (try a.readsModel(m, @fromBackingInt(b.instData(item).rhs), old)) return false,
                else => {},
            };
            return a.oldAtTails(m, @fromBackingInt(data.rhs), old, depth + 1);
        },
        .case => {
            if (try a.readsModel(m, @fromBackingInt(data.lhs), old)) return false;
            for (b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index)) |br| {
                if (b.instTag(br) != .branch) continue;
                if (!try a.oldAtTails(m, @fromBackingInt(b.instData(br).rhs), old, depth + 1)) return false;
            }
            return true;
        },
        .call => if (a.valueTarget(m, @fromBackingInt(data.lhs))) |t| {
            if (a.in.packages[t.m] == .core and std.mem.eql(u8, a.in.module_names[t.m], "Result") and std.mem.eql(u8, a.declName(t.m, t.d), "withDefault")) {
                const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
                if (args.len == 2 and b.instTag(args[1]) == .local and b.instData(args[1]).lhs == old)
                    return !try a.readsModel(m, args[0], old);
            }
        },
        else => {},
    }
    return !try a.readsModel(m, e, old);
}

/// What a copy into the record at `p` writes: its fields, each record field
/// with a plan of its own; null when `p` is not a record.
fn copyPlan(a: *Writes, p: u32, depth: u32) Error!?[]const PlanItem {
    if (depth > k_limit) return null;
    const fields = (try a.fieldsAt(p)) orelse return null;
    const out = try a.arena().alloc(PlanItem, fields.len);
    for (fields, out) |fld, *o| {
        o.* = .{ .field = fld };
        if (a.pathLen(p) + 1 < k_limit) {
            const q = try a.mkPath(p, .field, fld, 0);
            o.sub = try a.copyPlan(q, depth + 1);
        }
    }
    return out;
}

/// The value a route site gives the model (§8.4, amended 2026-10-22): the
/// model's object, each routed field the old field's object with every
/// field of the plan written — what the copy does — from the function's
/// result.
fn routeValue(a: *Writes, f: *Frame, site: RouteSite, g: u32) Error!u32 {
    const b = a.bir(f.m);
    const data = b.instData(@fromBackingInt(site.inst));
    const model = f.env[site.model];
    var pairs: std.ArrayList([2]u32) = .empty;
    const fields: []const Bir.Field = switch (site.kind) {
        .update => b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Bir.Field),
        .record => b.extraSlice(Bir.inlineRange(data), Bir.Field),
        .keyed => unreachable,
    };
    for (fields, site.rows) |fld, row| {
        const v = try a.eval(f, fld.value, g);
        const old = try a.projField(model, b.symbol(fld.name));
        try pairs.append(a.gpa, .{ @backingInt(b.symbol(fld.name)), try a.copyTerm(old, a.route_rows[row].plan, try a.deps(v)) });
    }
    defer pairs.deinit(a.gpa);
    return a.recordUpdate(model, try a.arena().dupe([2]u32, pairs.items));
}

fn copyTerm(a: *Writes, old: u32, plan: []const PlanItem, d: u32) Error!u32 {
    if (a.termTag(old) != .same) return a.mkFresh(d);
    const p = a.termWord(old, 1);
    const pairs = try a.arena().alloc([2]u32, plan.len);
    for (plan, pairs) |item, *pair| {
        const part = if (item.sub) |sub| try a.copyTerm(try a.proj(old, .field, item.field, 0), sub, d) else try a.mkFresh(d);
        pair.* = .{ item.field, part };
    }
    return a.mkRec(p, 1, pairs);
}

/// Apply a function value directly: walk a top-level function's body rather
/// than instantiate its summary, so the key's facts select arms and the
/// view's holes are seen.
fn applyDirect(a: *Writes, fun: u32, args: []const u32, g: u32) Error!u32 {
    if (a.termTag(fun) == .fun and @as(FunKind, @fromBackingInt(a.termWord(fun, 1))) == .top) {
        return a.direct(a.termWord(fun, 2), a.termWord(fun, 3), args, g);
    }
    return a.apply(fun, args, g);
}

fn evalKey(a: *Writes, kind: ProgramKind, update_fun: u32, g: u32) Error!struct { writes: []Write, caps: Caps, split: u32, command: Command, replaced: []const u32, replaced_strict: []const u32 } {
    a.ctx = .{ .mode = .key };
    a.split_ctors.clearRetainingCapacity();
    a.inst_depth = 0;
    var ws: WsBuilder = .empty;
    defer ws.deinit(a.gpa);
    var command: Command = .{};
    var replaced: []const u32 = &.{rho_path};
    var replaced_strict: []const u32 = &.{rho_path};
    const msg = try a.mkSame(mu_path);
    const model = try a.mkSame(rho_path);
    const ok = blk: {
        a.uncut = none;
        var r = a.applyDirect(update_fun, &.{ msg, model }, g) catch |err| switch (err) {
            error.WorkCap => break :blk false,
            else => |e| return e,
        };
        if (a.in.effects != null and kind.commands()) command = try a.commandOf(if (a.uncut != none) a.uncut else r);
        if (kind == .element or kind == .document or kind == .application) r = try a.proj(r, .tuple, 0, 0);
        r = try a.capSize(r);
        // A message placed in the model is a value (browser-direct.md §11).
        try a.noteMu(r);
        if (a.in.in_place.len != 0) {
            replaced = try a.identityBreaks(r, true);
            replaced_strict = try a.identityBreaks(r, false);
        }
        const id = a.diff(r, rho_path, g) catch |err| switch (err) {
            error.WorkCap => break :blk false,
            else => |e| return e,
        };
        try a.wsGet(id, &ws.items, a.gpa);
        break :blk true;
    };
    if (!ok) {
        a.ctx.caps.w = true;
        ws.clearRetainingCapacity();
        try ws.append(a.gpa, value(rho_path));
        replaced = &.{rho_path};
        replaced_strict = &.{rho_path};
    }
    try a.closure(&ws);
    const caps = a.ctx.caps;
    const split = if (ok) a.ctx.split_path else none;
    a.ctx = .{ .mode = .closed };
    return .{ .writes = try a.arena().dupe(Write, ws.items.items), .caps = caps, .split = split, .command = command, .replaced = replaced, .replaced_strict = replaced_strict };
}

/// The model paths at which `r`, a key's result placed at ρ, may hold
/// another object than the old model (`Key.replaced`): minimal, sorted. A
/// path keeps its object where the result is `Same` of it, or `Rec` over it
/// as its own base — a record update, which is written into the object it
/// updates — when `trust_updates`; any other term, a record literal among
/// them, may be a new object, and so is everything below it.
fn identityBreaks(a: *Writes, r: u32, trust_updates: bool) Error![]const u32 {
    var out: std.ArrayList(u32) = .empty;
    defer out.deinit(a.gpa);
    var seen: std.AutoHashMapUnmanaged([2]u32, void) = .empty;
    defer seen.deinit(a.gpa);
    try a.breaksAt(r, rho_path, trust_updates, &out, &seen);
    // Minimal: a path under another is implied by it.
    const all = try a.arena().dupe(u32, out.items);
    std.mem.sort(u32, all, a, struct {
        fn less(w: *Writes, x: u32, y: u32) bool {
            return w.pathLess(x, y);
        }
    }.less);
    var kept: std.ArrayList(u32) = .empty;
    for (all) |p| {
        const covered = for (kept.items) |q| {
            if (a.mayPrefix(q, p)) break true;
        } else false;
        if (!covered) try kept.append(a.arena(), p);
    }
    return kept.items;
}

fn breaksAt(a: *Writes, t: u32, p: u32, trust: bool, out: *std.ArrayList(u32), seen: *std.AutoHashMapUnmanaged([2]u32, void)) Error!void {
    if ((try seen.getOrPut(a.gpa, .{ t, p })).found_existing) return;
    switch (a.termTag(t)) {
        .same => {
            const q = a.termWord(t, 1);
            if (q == p and !a.hasStarOrUnknown(q)) return;
        },
        .rec => if (trust and a.termWord(t, 1) == p) {
            const n = (a.termLen(t) - 3) / 2;
            for (0..n) |i| {
                const field = a.termWord(t, @intCast(3 + 2 * i));
                const child = a.termWord(t, @intCast(4 + 2 * i));
                // Past the depth limit the field is a new value as far as
                // the pass can say.
                const q = (try a.mkPathCapped(p, .field, field)) orelse {
                    try out.append(a.gpa, p);
                    return;
                };
                try a.breaksAt(child, q, trust, out, seen);
            }
            return;
        },
        .alt => {
            for (0..a.altLen(t)) |i| try a.breaksAt(a.altItem(t, @intCast(i)).term, p, trust, out, seen);
            return;
        },
        else => {},
    }
    try out.append(a.gpa, p);
}

/// `p.field`, or null past k; unlike `extend`, no cap is noted.
fn mkPathCapped(a: *Writes, p: u32, kind: PathKind, x: u32) Allocator.Error!?u32 {
    if (a.pathLen(p) >= k_limit) return null;
    return try a.mkPath(p, kind, x, 0);
}

/// Whether a record update the pass walked is not written in place
/// (`Input.in_place`): then only `Key.replaced_strict` holds.
pub fn spreads(a: *const Writes) bool {
    return a.spread_seen;
}

/// `parent.f`, interned: a model path by its steps, for a consumer that
/// names a path the pass may not have made.
pub fn fieldPath(a: *Writes, parent: u32, field: u32) Allocator.Error!u32 {
    return a.mkPath(parent, .field, field, 0);
}

fn keyTree(a: *Writes, kind: ProgramKind, update_fun: u32, g: u32, path_steps: *std.ArrayList(KeyStep), keys: *std.ArrayList(Key), leaves: *u32) Error!void {
    const res = try a.evalKey(kind, update_fun, g);
    if (res.split != none) {
        const ctors = try a.arena().dupe(u32, a.split_ctors.items);
        const sib = a.siblings(ctors[0]);
        const default = ctors.len < sib.count;
        const children: u32 = @as(u32, @intCast(ctors.len)) + @intFromBool(default);
        if (a.in.lift_caps or leaves.* - 1 + children <= cap_leaves) {
            leaves.* = leaves.* - 1 + children;
            for (ctors) |c| {
                const g2 = (try a.gammaAdd(g, &.{.{ .kind = .pos, .key = res.split, .val = c }})) orelse continue;
                try path_steps.append(a.gpa, .{ .path = res.split, .ctor = c, .type_ctor = c });
                try a.keyTree(kind, update_fun, g2, path_steps, keys, leaves);
                _ = path_steps.pop();
            }
            if (default) {
                var negs: std.ArrayList(Fact) = .empty;
                defer negs.deinit(a.gpa);
                for (ctors) |c| try negs.append(a.gpa, .{ .kind = .neg, .key = res.split, .val = c });
                if (try a.gammaAdd(g, negs.items)) |g2| {
                    try path_steps.append(a.gpa, .{ .path = res.split, .ctor = none, .covers = sib.count - @as(u32, @intCast(ctors.len)), .type_ctor = ctors[0] });
                    try a.keyTree(kind, update_fun, g2, path_steps, keys, leaves);
                    _ = path_steps.pop();
                }
            }
            return;
        }
        var caps = res.caps;
        caps.l = true;
        try keys.append(a.arena(), .{ .steps = try a.arena().dupe(KeyStep, path_steps.items), .writes = res.writes, .caps = caps, .command = res.command, .replaced = res.replaced, .replaced_strict = res.replaced_strict });
        return;
    }
    try keys.append(a.arena(), .{ .steps = try a.arena().dupe(KeyStep, path_steps.items), .writes = res.writes, .caps = res.caps, .command = res.command, .replaced = res.replaced, .replaced_strict = res.replaced_strict });
}

// ---------------------------------------------------------------------------
// init and literals (§3.5)
// ---------------------------------------------------------------------------

fn isLiteral(a: *Writes, t: u32) bool {
    switch (a.termTag(t)) {
        .lit => return true,
        .con => {
            for (2..a.termLen(t)) |i| if (!a.isLiteral(a.termWord(t, i))) return false;
            return true;
        },
        .tup, .lst_lit => {
            for (1..a.termLen(t)) |i| if (!a.isLiteral(a.termWord(t, i))) return false;
            return true;
        },
        .rec => {
            if (a.termWord(t, 1) != none or a.termWord(t, 2) != 0) return false;
            var i: u32 = 3;
            while (i < a.termLen(t)) : (i += 2) if (!a.isLiteral(a.termWord(t, i + 1))) return false;
            return true;
        },
        .lst => {
            const e: Edit = @fromBackingInt(a.termWord(t, 2));
            return a.termWord(t, 1) == none and (e == .clear or e == .d_clear);
        },
        else => return false,
    }
}

/// The maximal paths `literal(p)` holds at.
fn literalPaths(a: *Writes, t: u32, p: u32, out: *std.ArrayList(u32)) Error!void {
    if (a.isLiteral(t)) return out.append(a.arena(), p);
    switch (a.termTag(t)) {
        .rec => {
            if (a.termWord(t, 1) != none) return;
            var i: u32 = 3;
            while (i < a.termLen(t)) : (i += 2) {
                const q = (try a.mkPathOpt(p, .field, a.termWord(t, i), 0)) orelse continue;
                try a.literalPaths(a.termWord(t, i + 1), q, out);
            }
        },
        .tup => for (1..a.termLen(t)) |i| {
            const q = (try a.mkPathOpt(p, .tuple, @intCast(i - 1), 0)) orelse continue;
            try a.literalPaths(a.termWord(t, i), q, out);
        },
        .con => for (2..a.termLen(t)) |i| {
            const q = (try a.mkPathOpt(p, .ctor, a.termWord(t, 1), @intCast(i - 2))) orelse continue;
            try a.literalPaths(a.termWord(t, i), q, out);
        },
        else => {},
    }
}

fn mkPathOpt(a: *Writes, p: u32, kind: PathKind, x: u32, y: u32) Allocator.Error!?u32 {
    if (a.pathLen(p) >= k_limit) return null;
    return try a.mkPath(p, kind, x, y);
}

/// `init`'s value at a model path, projected through what `init` built.
fn initAt(a: *Writes, t0: u32, p: u32) Error!?u32 {
    var buf: [k_limit + 1]u32 = undefined;
    var t = t0;
    for (a.steps(p, &buf)) |s| {
        switch (a.pathKind(s)) {
            .field, .tuple, .ctor => {},
            else => return null,
        }
        t = try a.proj(t, a.pathKind(s), a.pathA(s), a.pathB(s));
        if (a.termTag(t) == .fresh) return null;
    }
    return t;
}

fn finishHoles(a: *Writes, list: []HoleAcc, init_model: u32, per_path: bool) Error![]Hole {
    const out = try a.arena().alloc(Hole, list.len);
    for (list, out) |*h, *o| {
        try a.finishReads(&h.reads, &h.bound);
        if (h.sel == .branch) try a.finishReads(&h.sel_reads, &h.sel_bound);
        // Bake-eligible (§9.1 as amended — O8 widened, the owner,
        // 2026-10-09): a text hole alone under an allowlisted parent, or an
        // attribute, every visit's expression the same model path whose
        // `init` value the template can hold exactly — a string, an `Int`
        // in the exact range — or, for a text hole, a string literal.
        // Per call path, an attribute's literal too: an argument given to a
        // helper's parameter (write-sets.md, *a hole's facts per call*).
        const shape = h.literal_ok and h.literal_path != HoleAcc.unvisited and
            ((h.kind == .child and h.alone) or (h.kind == .attribute and (per_path or h.literal_path != HoleAcc.string_literal)));
        var bake_text: ?[]const u8 = null;
        if (shape) {
            if (h.literal_path == HoleAcc.string_literal) {
                if (h.reads.items.len == 0) bake_text = try a.bakeText(h.lit_term, h.kind);
            } else if (init_model != none) if (try a.initAt(init_model, h.literal_path)) |v| {
                bake_text = try a.bakeText(v, h.kind);
            };
        }
        o.* = .{
            .module = h.module,
            .token = h.token,
            .kind = h.kind,
            .reads = try a.arena().dupe(u32, h.reads.items),
            .bake = bake_text != null,
            .literal_path = h.literal_path,
            .key_paths = if (h.in_row) try a.arena().dupe(u32, h.key_paths.items) else &.{},
            .site = h.site,
            .form = h.form,
            .each_path = if (h.each_path == HoleAcc.unvisited) none else h.each_path,
            .bake_text = bake_text orelse "",
            .bound = try a.arena().dupe(u8, h.bound.items),
            .list = if (h.list == HoleAcc.unvisited) none else h.list,
            .row_path = if (h.row_path == HoleAcc.unvisited) none else h.row_path,
            .init_rows = if (h.kind == .each and h.each_path != HoleAcc.unvisited and h.each_path != none and init_model != none) try a.initRows(init_model, h.each_path) else &.{},
            .key_path = if (h.key_path == HoleAcc.unvisited) none else h.key_path,
            .alone = h.alone,
            .path = if (per_path and h.path < a.call_paths.items.len) try a.arena().dupe(u64, a.call_paths.items[h.path]) else &.{},
            .selector = if (h.sel == .branch) try a.arena().dupe(u32, h.sel_reads.items) else null,
            .selector_bound = if (h.sel == .branch) try a.arena().dupe(u8, h.sel_bound.items) else &.{},
        };
    }
    return out;
}

/// A hole's reads (`Hole.reads`, `Hole.selector`) made final in place, each
/// keeping its bound depth: anchored, a tag read under a whole read of its
/// path or a prefix of it left out, and sorted.
fn finishReads(a: *Writes, reads: *std.ArrayList(u32), bound: *std.ArrayList(u8)) Error!void {
    var resolved_reads: std.ArrayList(u32) = .empty;
    defer resolved_reads.deinit(a.gpa);
    var resolved_bounds: std.ArrayList(u8) = .empty;
    defer resolved_bounds.deinit(a.gpa);
    for (reads.items, bound.items) |r, bd| try a.anchorPathBound(r, &resolved_reads, &resolved_bounds, bd, 0);
    reads.clearRetainingCapacity();
    bound.clearRetainingCapacity();
    try reads.appendSlice(a.gpa, resolved_reads.items);
    try bound.appendSlice(a.gpa, resolved_bounds.items);
    // A tag read under a whole read of its path or a prefix of it adds
    // nothing: the whole read conflicts with every write the tag read does.
    var n: usize = 0;
    for (reads.items, bound.items) |r, bd| {
        if (a.isTagRead(r) and a.wholeReadAbove(reads.items, a.pathParent(r))) continue;
        reads.items[n] = r;
        bound.items[n] = bd;
        n += 1;
    }
    reads.shrinkRetainingCapacity(n);
    bound.shrinkRetainingCapacity(n);
    // Sorted, each read keeping its bound depth.
    const order = try a.arena().alloc(u32, n);
    for (order, 0..) |*slot, i| slot.* = @intCast(i);
    std.mem.sort(u32, order, reads.items, struct {
        fn less(rs: []const u32, x: u32, y: u32) bool {
            return rs[x] < rs[y];
        }
    }.less);
    const sorted_reads = try a.arena().alloc(u32, n);
    const sorted_bound = try a.arena().alloc(u8, n);
    for (order, sorted_reads, sorted_bound) |i, *r, *bd| {
        r.* = reads.items[i];
        bd.* = bound.items[i];
    }
    @memcpy(reads.items, sorted_reads);
    @memcpy(bound.items, sorted_bound);
}

/// `init`'s rows of the list at model path `p`, when `init` writes it as a
/// list literal (K3, browser-direct.md §6 as amended for S2); empty
/// otherwise.
fn initRows(a: *Writes, init_model: u32, p: u32) Error![]const u32 {
    if (a.rootOf(p) != rho_path) return &.{};
    const t = (try a.initAt(init_model, p)) orelse return &.{};
    if (a.termTag(t) != .lst_lit) return &.{};
    const rows = try a.arena().alloc(u32, a.termLen(t) - 1);
    for (rows, 0..) |*r, i| r.* = a.termWord(t, @intCast(1 + i));
    return rows;
}

/// The text the template holds for a row of a list K3 bakes: `init`'s row
/// `row` at the item path `row_path` (`ρ.rows[*].label`) a hole shows, by
/// §9.1's rule, or null.
pub fn rowBake(a: *Writes, row: u32, row_path: u32, kind: HoleKind) Error!?[]const u8 {
    var buf: [k_limit + 1]u32 = undefined;
    const all = a.steps(row_path, &buf);
    // The steps below the list's `[*]`: the last star of the path.
    var from: usize = all.len;
    while (from > 0) : (from -= 1) if (a.pathKind(all[from - 1]) == .star) break;
    if (from == 0) return null;
    var t = row;
    for (all[from..]) |s| {
        switch (a.pathKind(s)) {
            .field, .tuple, .ctor => {},
            else => return null,
        }
        t = try a.proj(t, a.pathKind(s), a.pathA(s), a.pathB(s));
        if (a.termTag(t) == .fresh) return null;
    }
    return a.bakeText(t, kind);
}

/// The text a template holds for literal term `t` shown by a hole of kind
/// `kind`, or null when it cannot hold it exactly (§9.1 as amended, O8
/// widened). A string is any string but one holding NUL, which the HTML
/// parser replaces; the lowering escapes the rest (`&`, `<`, a carriage
/// return; in an attribute `"` too). An empty string is an attribute's
/// value, but no text: a text hole's node exists empty, and a template
/// holding nothing has no node there. An `Int` is printed in decimal when
/// its magnitude is at most 2⁵³: every such integer is a double exactly,
/// and JavaScript prints such a double as exactly these digits, so the page
/// shows what the mount's `String(n)` would. A `Float` is never baked.
fn bakeText(a: *Writes, t: u32, kind: HoleKind) Allocator.Error!?[]const u8 {
    if (t == none or a.termTag(t) != .lit) return null;
    switch (a.termWord(t, 1)) {
        lit_string => {
            const id = a.termWord(t, 2);
            const buf = try a.arena().alloc(u8, a.bytes_t.word(id, 0));
            const text = a.bytesOf(id, buf);
            if (std.mem.indexOfScalar(u8, text, 0) != null) return null;
            if (text.len == 0 and kind != .attribute) return null;
            return text;
        },
        lit_int => {
            const u = @as(u64, a.termWord(t, 2)) | (@as(u64, a.termWord(t, 3)) << 32);
            const n: i64 = @bitCast(u);
            if (@abs(n) > (1 << 53)) return null;
            return try std.fmt.allocPrint(a.arena(), "{d}", .{n});
        },
        else => return null,
    }
}

fn wholeReadAbove(a: *const Writes, reads: []const u32, p: u32) bool {
    for (reads) |r| {
        if (a.isTagRead(r)) continue;
        var q = p;
        while (true) {
            if (q == r) return true;
            q = a.pathParent(q);
            if (q == none) break;
        }
    }
    return false;
}

/// Each site's class (browser-direct.md §5.2, and its S0 amendment), in the
/// order the walk met them; `Hole.site` indexes this.
fn finishSites(a: *Writes, holes: []const Hole) Error![]Site {
    const out = try a.arena().alloc(Site, a.sites.items.len);
    for (a.sites.items, out, 0..) |*s, *o, i| {
        var recursive = false;
        for (s.holders.items) |k| if (std.mem.indexOfScalar(u64, a.recursive.items, k) != null) {
            recursive = true;
        };
        var reads_model = false;
        for (holes) |h| if (h.site == i and h.reads.len > 0) {
            reads_model = true;
        };
        const why: ValueWhy = if (s.list) .list else if (recursive) .recursive else .none;
        const class: SiteClass = if (why != .none)
            .value
        else if (s.row)
            .instanced
        else if (s.visits > 1 and reads_model)
            .shared
        else
            .unique;
        o.* = .{ .module = s.module, .token = s.token, .class = class, .calls = s.visits, .why = why };
    }
    return out;
}

fn finishMaps(a: *Writes) Error![]MapSite {
    var out: std.ArrayList(MapSite) = .empty;
    for (a.map_sites.items) |m| {
        for (out.items) |x| {
            if (x.module == m.module and x.token == m.token) break;
        } else try out.append(a.arena(), m);
    }
    return out.items;
}

/// Whether some key let the message, or a sub-message the key tree splits,
/// out whole (browser-direct.md §11's `msg whole`).
fn msgWhole(a: *Writes, keys: []const Key) bool {
    for (a.mu_escapes.items) |p| {
        if (p == mu_path) return true;
        for (keys) |k| for (k.steps) |s| {
            if (s.path == p) return true;
        };
    }
    return false;
}

// ---------------------------------------------------------------------------
// The S0 stats (browser-direct.md §11, and its S0 amendment)
// ---------------------------------------------------------------------------

/// The program's message constructors, and those under a `*` key.
pub const Constructors = struct { total: u32, star: u32 };

pub fn constructorShare(a: *const Writes, gpa: Allocator, prog: *const Program) Allocator.Error!Constructors {
    if (!prog.recognised) return .{ .total = 1, .star = 1 };
    // Each message constructor as the (split path, constructor) of the last
    // step a module of the program's own package declares.
    const Entry = struct { path: u32, ctor: u32, covers: u32, star: bool };
    var list: std.ArrayList(Entry) = .empty;
    defer list.deinit(gpa);
    for (prog.keys) |k| {
        const star = a.keyClass(k.writes) == .star;
        var e: Entry = .{ .path = none, .ctor = none, .covers = @max(prog.msg_ctors, 1), .star = star };
        var i = k.steps.len;
        while (i > 0) {
            i -= 1;
            const s = k.steps[i];
            if (s.type_ctor == none or a.in.packages[a.ctor_module[s.type_ctor]] != .app) continue;
            e = .{ .path = s.path, .ctor = s.ctor, .covers = s.covers, .star = star };
            break;
        }
        for (list.items) |*x| {
            if (x.path == e.path and x.ctor == e.ctor) {
                x.star = x.star or e.star;
                break;
            }
        } else try list.append(gpa, e);
    }
    var out: Constructors = .{ .total = 0, .star = 0 };
    for (list.items) |e| {
        out.total += e.covers;
        if (e.star) out.star += e.covers;
    }
    return out;
}

/// The (key, group) pairs (§5.2): groups are a site's holes by anchored read
/// set, over holes that read something; pairs are summed over bounded keys.
pub const Pairs = struct { pairs: u32, keys: u32, groups: u32, every: u32 };

pub fn pairCount(a: *const Writes, gpa: Allocator, prog: *const Program) Allocator.Error!Pairs {
    // The groups: one representative hole each.
    var groups: std.ArrayList(usize) = .empty;
    defer groups.deinit(gpa);
    for (prog.holes, 0..) |h, i| {
        if (h.reads.len == 0) continue;
        for (groups.items) |j| {
            const g = prog.holes[j];
            if (g.site == h.site and std.mem.eql(u32, g.reads, h.reads)) break;
        } else try groups.append(gpa, i);
    }
    var out: Pairs = .{ .pairs = 0, .keys = 0, .groups = @intCast(groups.items.len), .every = 0 };
    const calls = try gpa.alloc(u32, groups.items.len);
    defer gpa.free(calls);
    @memset(calls, 0);
    if (prog.recognised) for (prog.keys) |k| {
        if (a.keyClass(k.writes) == .star) continue;
        out.keys += 1;
        for (groups.items, calls) |j, *c| {
            for (prog.holes[j].reads) |r| if (a.conflicts(r, k.writes)) {
                c.* += 1;
                out.pairs += 1;
                break;
            };
        }
    };
    if (out.keys > 0) for (calls) |c| {
        if (c == out.keys) out.every += 1;
    };
    return out;
}

/// Why a key reaches a list's reconciler (§6.3).
pub const Why = union(enum) { tag: Edit, value, prefix: u32, derived, star };

pub const Reach = struct { key: u32, why: Why };

/// The keys that reach the reconciler for `For` hole `h`: by the write at
/// the list's path, a `value` write above it, a conflict with a derived
/// list's reads, or a `*` key.
pub fn reconcilerKeys(a: *const Writes, gpa: Allocator, prog: *const Program, h: *const Hole) Allocator.Error![]Reach {
    var out: std.ArrayList(Reach) = .empty;
    for (prog.keys, 0..) |k, ki| {
        const key: u32 = @intCast(ki);
        if (a.keyClass(k.writes) == .star) {
            try out.append(gpa, .{ .key = key, .why = .star });
            continue;
        }
        if (h.each_path == none) {
            for (h.reads) |r| if (a.conflicts(r, k.writes)) {
                try out.append(gpa, .{ .key = key, .why = .derived });
                break;
            };
            continue;
        }
        const p = h.each_path;
        for (k.writes) |w| {
            if (!a.mayPrefix(w.path, p)) continue;
            if (a.pathLen(w.path) < a.pathLen(p)) {
                if (w.kind == .value) {
                    try out.append(gpa, .{ .key = key, .why = .{ .prefix = w.path } });
                    break;
                }
                continue;
            }
            if (w.kind != .value) continue;
            switch (w.edit) {
                .permute, .replaced => {
                    try out.append(gpa, .{ .key = key, .why = .{ .tag = w.edit } });
                    break;
                },
                .none => {
                    try out.append(gpa, .{ .key = key, .why = .value });
                    break;
                },
                else => {},
            }
        }
    }
    return out.toOwnedSlice(gpa);
}

// ---------------------------------------------------------------------------
// Classes (§8.1)
// ---------------------------------------------------------------------------

pub const KeyClass = enum { exact, indexed, structural, star };

pub fn keyClass(a: *const Writes, ws: []const Write) KeyClass {
    var class: KeyClass = .exact;
    for (ws) |w| {
        if (w.path == rho_path and w.kind == .value) return .star;
    }
    for (ws) |w| {
        switch (w.edit) {
            .remove_some, .permute, .d_grow, .d_prune, .d_permute => class = .structural,
            .none, .kept, .d_kept => {},
            else => if (class == .exact) {
                class = .indexed;
            },
        }
        var q = w.path;
        while (a.pathParent(q) != none) : (q = a.pathParent(q)) {
            switch (a.pathKind(q)) {
                .star => class = .structural,
                .index => if (a.pathA(q) == sym_unknown) {
                    class = .structural;
                } else if (class == .exact) {
                    class = .indexed;
                },
                else => {},
            }
        }
    }
    return class;
}

pub const HoleClass = enum { static, literal, static_key, dynamic };

pub fn holeClass(a: *const Writes, prog: *const Program, h: *const Hole) HoleClass {
    if (!prog.recognised or prog.view_capped) return .dynamic;
    var static = true;
    for (prog.keys) |k| {
        for (h.reads) |r| if (a.conflicts(r, k.writes)) {
            static = false;
        };
        if (!static) break;
    }
    if (static) return if (h.bake) .literal else .static;
    if (h.key_paths.len == 1 and h.reads.len > 0) {
        for (h.reads) |r| if (r != h.key_paths[0]) return .dynamic;
        return .static_key;
    }
    return .dynamic;
}

// ---------------------------------------------------------------------------
// Printing helpers
// ---------------------------------------------------------------------------

/// A structural order of paths (§7): parents first, then steps by text.
pub fn pathLess(a: *const Writes, x: u32, y: u32) bool {
    var bx: [k_limit + 1]u32 = undefined;
    var by: [k_limit + 1]u32 = undefined;
    const sx = a.steps(x, &bx);
    const sy = a.steps(y, &by);
    const rx = a.rootOf(x);
    const ry = a.rootOf(y);
    if (rx != ry) return @backingInt(a.pathKind(rx)) < @backingInt(a.pathKind(ry));
    const n = @min(sx.len, sy.len);
    for (0..n) |i| {
        const o = a.stepOrder(sx[i], sy[i]);
        if (o != .eq) return o == .lt;
    }
    return sx.len < sy.len;
}

fn stepOrder(a: *const Writes, x: u32, y: u32) std.math.Order {
    if (x == y) return .eq;
    const kx = a.pathKind(x);
    const ky = a.pathKind(y);
    if (kx != ky) {
        // A tag read sorts right after its path.
        if (kx == .tag) return .lt;
        if (ky == .tag) return .gt;
        return std.math.order(@backingInt(kx), @backingInt(ky));
    }
    switch (kx) {
        .field => return std.mem.order(u8, a.in.interner.slice(@fromBackingInt(a.pathA(x))), a.in.interner.slice(@fromBackingInt(a.pathA(y)))),
        .tuple => return std.math.order(a.pathA(x), a.pathA(y)),
        .ctor => {
            const o = std.math.order(a.pathA(x), a.pathA(y));
            return if (o != .eq) o else std.math.order(a.pathB(x), a.pathB(y));
        },
        .index => {
            const sx = a.pathA(x);
            const sy = a.pathA(y);
            const kx2 = a.symKind(sx);
            const ky2 = a.symKind(sy);
            if (kx2 != ky2) return std.math.order(@backingInt(kx2), @backingInt(ky2));
            if (kx2 == .lit) return std.math.order(a.symLit(sx), a.symLit(sy));
            if (kx2 == .expr) {
                const o = std.math.order(a.symWord(sx, 1), a.symWord(sy, 1));
                return if (o != .eq) o else std.math.order(a.symWord(sx, 2), a.symWord(sy, 2));
            }
            return .eq;
        },
        else => return .eq,
    }
}

pub fn writePath(a: *const Writes, w: *std.Io.Writer, p: u32) std.Io.Writer.Error!void {
    if (a.isTagRead(p)) {
        try w.writeAll("tag ");
        return a.writePath(w, a.pathParent(p));
    }
    var buf: [k_limit + 1]u32 = undefined;
    const root = a.rootOf(p);
    switch (a.pathKind(root)) {
        .rho => try w.writeAll("ρ"),
        .mu => try w.writeAll("μ"),
        .omega => try w.writeAll("ω"),
        else => try w.writeAll("?"),
    }
    for (a.steps(p, &buf)) |s| {
        switch (a.pathKind(s)) {
            .field => try w.print(".{s}", .{a.in.interner.slice(@fromBackingInt(a.pathA(s)))}),
            .tuple => try w.print(".{d}", .{a.pathA(s)}),
            .ctor => try w.print(".{s}#{d}", .{ a.ctorName(a.pathA(s)), a.pathB(s) }),
            .index => {
                const dict = a.pathB(s) == 1;
                try w.writeByte(if (dict) '{' else '[');
                try a.writeSym(w, a.pathA(s));
                try w.writeByte(if (dict) '}' else ']');
            },
            .star => try w.writeAll(if (a.pathB(s) == 1) "{*}" else "[*]"),
            else => {},
        }
    }
}

pub fn writeSym(a: *const Writes, w: *std.Io.Writer, s: u32) std.Io.Writer.Error!void {
    switch (a.symKind(s)) {
        .star => try w.writeByte('*'),
        .unknown => try w.writeByte('?'),
        .lit => try w.print("{d}", .{a.symLit(s)}),
        .expr => try a.writeExpr(w, a.symWord(s, 1), @fromBackingInt(a.symWord(s, 2)), 0),
    }
}

/// An index expression in its source spelling, as far as the instructions
/// show it.
fn writeExpr(a: *const Writes, w: *std.Io.Writer, m: u32, inst: Inst.Index, depth: u32) std.Io.Writer.Error!void {
    const b = a.bir(m);
    if (depth > 6) return w.writeAll("…");
    const data = b.instData(inst);
    switch (b.instTag(inst)) {
        .local => {
            const decl = for (b.decls) |d| {
                if (inst.int() >= d.inst_start.int() and inst.int() < d.inst_end.int()) break d;
            } else return w.writeAll("…");
            const l = b.locals[decl.locals_start + data.lhs];
            if (l.name.unwrap()) |s| return w.writeAll(a.in.interner.slice(b.symbols[s]));
            return w.writeAll("_");
        },
        .int => return w.writeAll(b.bytes(inst)),
        .field_access => {
            try a.writeExpr(w, m, @fromBackingInt(data.lhs), depth + 1);
            return w.print(".{s}", .{a.in.interner.slice(b.symbol(@fromBackingInt(data.rhs)))});
        },
        .tuple_index => {
            try a.writeExpr(w, m, @fromBackingInt(data.lhs), depth + 1);
            return w.print(".{d}", .{data.rhs});
        },
        .top, .ext_value => if (a.valueTarget(m, inst)) |t| return w.writeAll(a.declName(t.m, t.d)),
        .call => {
            const args = b.extraSlice(b.subRange(@fromBackingInt(data.rhs)), Inst.Index);
            if (a.valueTarget(m, @fromBackingInt(data.lhs))) |t| if (args.len == 2 and a.in.packages[t.m] == .core) {
                const name = a.declName(t.m, t.d);
                const op: ?[]const u8 = if (std.mem.eql(u8, name, "add")) "+" else if (std.mem.eql(u8, name, "sub")) "-" else if (std.mem.eql(u8, name, "mul")) "*" else null;
                if (op) |o| {
                    try a.writeExpr(w, m, args[0], depth + 1);
                    try w.print(" {s} ", .{o});
                    return a.writeExpr(w, m, args[1], depth + 1);
                }
            };
        },
        else => {},
    }
    return w.writeAll("…");
}

pub fn writeEdit(a: *const Writes, w: *std.Io.Writer, wr: Write) std.Io.Writer.Error!void {
    const name: []const u8 = switch (wr.edit) {
        .none => return,
        .kept => "kept",
        .append => "append",
        .prepend => "prepend",
        .clear => "clear",
        .remove_some => "removeSome",
        .insert => "insert",
        .remove_at => "removeAt",
        .swap => "swap",
        .set => "set",
        .permute => "permute",
        .replaced => "replaced",
        .d_kept => "kept",
        .d_at_ins, .d_at_del, .d_at_any => "at",
        .d_swap => "swap",
        .d_grow => "grow",
        .d_prune => "prune",
        .d_permute => "permute",
        .d_clear => "clear",
        .d_replaced => "replaced",
    };
    try w.print(" ⟨{s}", .{name});
    if (wr.s1 != none) {
        try w.writeByte(' ');
        try a.writeSym(w, wr.s1);
    }
    if (wr.s2 != none) {
        try w.writeByte(' ');
        try a.writeSym(w, wr.s2);
    }
    switch (wr.edit) {
        .d_at_ins => try w.writeAll(" ins"),
        .d_at_del => try w.writeAll(" del"),
        .d_at_any => try w.writeAll(" any"),
        else => {},
    }
    try w.writeAll("⟩");
}

pub fn moduleName(a: *const Writes, m: u32) []const u8 {
    return a.in.module_names[m];
}

/// The model type's name, as `update`'s annotation writes its head.
pub fn writeModelType(a: *const Writes, w: *std.Io.Writer, prog: *const Program) std.Io.Writer.Error!void {
    if (prog.type_module == none) return w.writeAll("?");
    const m = prog.type_module;
    const b = a.bir(m);
    var inst: Inst.Index = @fromBackingInt(prog.type_inst);
    if (b.instTag(inst) == .type_app) inst = @fromBackingInt(b.instData(inst).lhs);
    if (a.typeTarget(m, inst)) |t| return w.print("{s}.{s}", .{ a.in.module_names[t.m], a.declName(t.m, t.d) });
    return switch (b.instTag(inst)) {
        .type_record => w.writeAll("{ … }"),
        .type_tuple => w.writeAll("( … )"),
        else => w.writeAll("?"),
    };
}

pub fn programKindName(k: ProgramKind) []const u8 {
    return switch (k) {
        .sandbox => "Tea.sandbox",
        .program => "Browser.program",
        .element => "Tea.element",
        .document => "Tea.document",
        .application => "Tea.application",
    };
}

pub fn declNameOf(a: *const Writes, m: u32, d: u32) []const u8 {
    return a.declName(m, d);
}

test {
    _ = Core;
}

/// A literal term as JavaScript spells it, or null for any other term: what
/// a program site passes for a lifted piece's capture (`browser-inline.md`
/// §7).
pub fn literalSpelling(a: *Writes, t: u32, out: *std.ArrayList(u8)) Allocator.Error!bool {
    if (a.termTag(t) != .lit) return false;
    const kind = a.termWord(t, 1);
    switch (kind) {
        lit_int => {
            const u = @as(u64, a.termWord(t, 2)) | (@as(u64, a.termWord(t, 3)) << 32);
            const n: i64 = @bitCast(u);
            try out.print(a.arena(), "{d}", .{n});
        },
        lit_string => {
            if (a.termWord(t, 3) != 0) return false;
            var buf: [256]u8 = undefined;
            const words = a.bytes_t.get(a.termWord(t, 2));
            if (words[0] > buf.len) return false;
            const s = a.bytesOf(a.termWord(t, 2), &buf);
            // Printable ASCII with nothing to escape; anything else is not
            // spelled here.
            for (s) |c| if (c < 0x20 or c > 0x7e or c == '"' or c == '\\') return false;
            try out.append(a.arena(), '"');
            try out.appendSlice(a.arena(), s);
            try out.append(a.arena(), '"');
        },
        lit_unit => try out.appendSlice(a.arena(), "null"),
        else => return false,
    }
    return true;
}

/// The value a closure term's frame held for local `local` of its
/// declaration, or `none`.
pub fn closureLocal(a: *const Writes, t: u32, local: u32) u32 {
    if (a.termTag(t) != .fun) return none;
    const k = 5 + @as(usize, local);
    if (k >= a.termLen(t)) return none;
    return a.termWord(t, k);
}

/// Whether a log scope's result (`Core.Row.log_scope`) may hold a command
/// with a body: one would run with the scope's log context, which
/// `browser-inline`'s commands do not keep yet (#751, #1003), so such a
/// result is read as before the row, `Fresh`, and an arm returning it is
/// refused, a limit of the compiler. Only the shapes below are proved
/// free of one; any other term may hold one, through a function or a list
/// it builds, and so may any term deeper than `depth`.
fn scopedBodies(a: *const Writes, t: u32, depth: u32) bool {
    if (depth == 0) return true;
    if (a.effectParts(t, .cmd)) |bodies| return for (bodies) |body| {
        if (body != a.markers[@backingInt(Marker.cancel)]) break true;
    } else false;
    return switch (a.termTag(t)) {
        .same, .lit, .fresh, .ixeq => false,
        .tup => for (1..a.termLen(t)) |k| {
            if (a.scopedBodies(a.termWord(t, k), depth - 1)) break true;
        } else false,
        .con => for (2..a.termLen(t)) |k| {
            if (a.scopedBodies(a.termWord(t, k), depth - 1)) break true;
        } else false,
        .lst_lit => for (1..a.termLen(t)) |k| {
            if (a.scopedBodies(a.termWord(t, k), depth - 1)) break true;
        } else false,
        .rec => blk: {
            var k: usize = 4;
            while (k < a.termLen(t)) : (k += 2) if (a.scopedBodies(a.termWord(t, k), depth - 1)) break :blk true;
            break :blk false;
        },
        .alt => for (0..a.altLen(t)) |i| {
            if (a.scopedBodies(a.altItem(t, @intCast(i)).term, depth - 1)) break true;
        } else false,
        else => true,
    };
}
