//! What a walk reads of another module (`ownership-kernel.md` §7.1 rule 1,
//! *What a walk reads of another module, the closed list*), and the guard
//! that holds a walk to it.
//!
//! A run that checks ownership keys a module on the cutoff key of
//! `fast-compiler.md` §8 and on the **walk digest** of each edge
//! (`Key.finishWalked`). A walk digest is a hash of the list below, of one
//! module, and of the walk digest of each of its edges, so it holds the list
//! of every module that the module reaches through its edges. Of a module
//! `X` that is not the module walked, a walk reads:
//!
//! (a) its contracts (`Shared.published[X]`, through `Check.Mod.publishedOf`):
//!     their bytes as `Block.write` writes the published section, made by
//!     `Enforce.walkDigest`;
//! (b) its declarations with no position (`digest`, read through `View`);
//! (c) its provenance (`digest`): which declaration each value, constructor,
//!     type, schema and vocabulary row of its interface is;
//! (d) its schema plan, where it has a definition or a codec
//!     (`Applied.schemaRoot`, `js/SchemaGraph.zig`): the term is then its key
//!     in use, which holds each input of the check that made the plan
//!     (`Enforce.walkDigest`). `SchemaGraph` reads no module without one;
//!     it has no guard;
//! (e) the same of each module that `X` has an edge to, at any depth (the walk
//!     digest of each edge of `X`);
//! (f) the implicit core modules, with no edge (`walk_core`, `Key.finishWalked`).
//!
//! A walk reads the names of declarations (`Message.Names.declName`), which
//! (b) holds. The text and the position of a line read more, and a module
//! with a line is never stored (kernel §7.1 rule 4). Restoring a block checks counts of another module's BIR
//! (`Enforce.fitsBir`): that can only turn a hit into a miss.
//!
//! **The guard.** In a safe build each `View` of another module than the one
//! walked carries the module's `Cover`: the instructions whose tag, and those
//! whose data too, `digest` hashed. A read of another instruction panics, as
//! does a view of a module outside the walk's `Guard.reach`; a declaration
//! read through a view has the fields that `digest` does not hash poisoned.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const Inst = Bir.Inst;
const Graph = @import("../resolve/Graph.zig");
const Interface = @import("../resolve/Interface.zig");
const InternPool = @import("../InternPool.zig");
const iface_bytes = @import("../resolve/iface_bytes.zig");

pub const Digest = [16]u8;

/// The digest of nothing: a slot not yet written.
pub const none: Digest = @splat(0);

/// Whether views check what they read (safe builds).
pub const guarded = std.debug.runtime_safety;

/// The value a poisoned field of a declaration reads as.
const poison: u32 = std.math.maxInt(u32);

/// The instructions of one module that its digest hashed: `tags`, whose tag
/// only (the root of a body that is no name), and `whole`, whose tag and
/// data (each node of a type, a body that is a name).
pub const Cover = struct {
    tags: std.DynamicBitSetUnmanaged = .{},
    whole: std.DynamicBitSetUnmanaged = .{},

    pub fn deinit(c: *Cover, gpa: Allocator) void {
        c.tags.deinit(gpa);
        c.whole.deinit(gpa);
        c.* = .{};
    }

    fn hasTag(c: *const Cover, i: u32) bool {
        return i < c.whole.bit_length and (c.whole.isSet(i) or c.tags.isSet(i));
    }

    fn hasWhole(c: *const Cover, i: u32) bool {
        return i < c.whole.bit_length and c.whole.isSet(i);
    }
};

/// What one walk may read of other modules (safe builds): per module of the
/// session, whether it is the module walked, an edge of it at some depth,
/// or an implicit core module or an edge of one (kernel §7.1 rule 1, (e) and
/// (f)), and per module its cover, or null where none was made.
pub const Guard = struct {
    own: u32,
    reach: []const bool,
    covers: []const ?Cover,
    names: []const []const u8,

    /// Panics where module `x` is outside what the walk's key holds.
    pub fn module(g: *const Guard, x: usize) void {
        if (x == g.own) return;
        if (x >= g.reach.len or !g.reach[x]) std.debug.panic(
            "ownership: the walk of module {s} read module {s}, which its key does not hold (ownership-kernel.md §7.1 rule 1)",
            .{ g.nameOf(g.own), g.nameOf(x) },
        );
    }

    fn cover(g: *const Guard, x: usize) *const Cover {
        g.module(x);
        if (x >= g.covers.len or g.covers[x] == null) std.debug.panic(
            "ownership: the walk of module {s} read module {s} before its walk digest was made (ownership-kernel.md §7.1 rule 1)",
            .{ g.nameOf(g.own), g.nameOf(x) },
        );
        return &g.covers[x].?;
    }

    fn nameOf(g: *const Guard, x: usize) []const u8 {
        return if (x < g.names.len) g.names[x] else "?";
    }
};

/// The session's BIR of each module, as a walk reads it.
pub const Birs = struct {
    all: []const *const Bir,
    len: usize,
    /// Null outside a safe build, and for a reader that is no walk.
    guard: ?*const Guard = null,

    pub fn of(all: []const *const Bir, guard: ?*const Guard) Birs {
        return .{ .all = all, .len = all.len, .guard = if (guarded) guard else null };
    }

    /// Module `x`'s BIR.
    pub fn at(b: Birs, x: anytype) View {
        const i: usize = @intCast(x);
        const g = b.guard orelse return .{ .bir = b.all[i] };
        if (i == g.own) return .{ .bir = b.all[i] };
        return .{ .bir = b.all[i], .cover = g.cover(i), .module = @intCast(i), .guard = g };
    }

    /// Note a read of module `x` that is no read of its BIR: its provenance,
    /// its contracts, its plan.
    pub fn note(b: Birs, x: anytype) void {
        if (b.guard) |g| g.module(@intCast(x));
    }
};

/// One module's BIR as a walk reads it: every method of `Bir` that a walk
/// calls on another module's, each checked against the module's cover.
pub const View = struct {
    bir: *const Bir,
    /// Null: the module walked, or no guard.
    cover: ?*const Cover = null,
    module: u32 = 0,
    guard: ?*const Guard = null,

    /// The module walked's own BIR, with no guard.
    pub fn own(bir: *const Bir) View {
        return .{ .bir = bir };
    }

    fn fail(v: View, what: []const u8, i: u32) noreturn {
        const g = v.guard.?;
        std.debug.panic(
            "ownership: the walk of module {s} read the {s} of instruction {d} of module {s}, which its walk digest does not hold (ownership-kernel.md §7.1 rule 1)",
            .{ g.nameOf(g.own), what, i, g.nameOf(v.module) },
        );
    }

    pub fn instTag(v: View, i: Inst.Index) Inst.Tag {
        if (v.cover) |c| if (!c.hasTag(i.int())) v.fail("tag", i.int());
        return v.bir.instTag(i);
    }

    pub fn instData(v: View, i: Inst.Index) Inst.Data {
        if (v.cover) |c| if (!c.hasWhole(i.int())) v.fail("data", i.int());
        return v.bir.instData(i);
    }

    pub fn operands(v: View, gpa: Allocator, i: Inst.Index, out: *std.ArrayList(Inst.Index)) Allocator.Error!void {
        if (v.cover) |c| if (!c.hasWhole(i.int())) v.fail("operands", i.int());
        return v.bir.operands(gpa, i, out);
    }

    pub fn instCount(v: View) usize {
        return v.bir.insts.len;
    }

    pub fn extraSlice(v: View, range: Bir.SubRange, comptime T: type) []const T {
        return v.bir.extraSlice(range, T);
    }

    pub fn subRange(v: View, index: Bir.ExtraIndex) Bir.SubRange {
        return v.bir.subRange(index);
    }

    pub fn symbol(v: View, index: Bir.SymbolIndex) InternPool.Symbol {
        return v.bir.symbol(index);
    }

    pub fn declCount(v: View) usize {
        return v.bir.decls.len;
    }

    /// Declaration `i`. Of another module, in a safe build, with each field
    /// that `digest` does not hash poisoned.
    pub fn declAt(v: View, i: usize) Bir.Decl {
        var d = v.bir.decls[i];
        if (v.cover == null) return d;
        d.name_token = poison;
        d.doc_start = poison;
        d.doc_end = poison;
        d.params_start = @fromBackingInt(poison);
        d.params_end = @fromBackingInt(poison);
        d.spreads_start = poison;
        d.spreads_end = poison;
        d.inst_start = @fromBackingInt(poison);
        d.inst_end = @fromBackingInt(poison);
        d.locals_start = poison;
        d.locals_end = poison;
        d.refs_start = poison;
        d.refs_end = poison;
        return d;
    }

    pub fn decl(v: View, i: Bir.DeclIndex) Bir.Decl {
        return v.declAt(i.int());
    }

    pub fn ctorCount(v: View) usize {
        return v.bir.ctors.len;
    }

    pub fn ctorAt(v: View, i: usize) Bir.Ctor {
        var c = v.bir.ctors[i];
        if (v.cover != null) c.name_token = poison;
        return c;
    }

    /// The constructors of declaration `d`; of another module, read whole
    /// but for their tokens, which no walk reads.
    pub fn declCtors(v: View, d: Bir.Decl) []const Bir.Ctor {
        return v.bir.declCtors(d);
    }

    pub fn ownSlots(v: View, d: Bir.Decl) []const [2]u32 {
        return v.bir.ownSlots(d);
    }

    pub fn ownSlotsV2(v: View, d: Bir.Decl) []const [2]u32 {
        return v.bir.ownSlotsV2(d);
    }

    pub fn ownSlotsWalk(v: View, d: Bir.Decl) []const [2]u32 {
        return v.bir.ownSlotsWalk(d);
    }
};

// ---------------------------------------------------------------------------
// The digest
// ---------------------------------------------------------------------------

/// Bumped when the meaning of a byte of `digest` changes.
const version: u32 = 1;

/// How a module and a name print in a digest: as text, never as an id.
pub const Names = struct {
    graph: *const Graph,
    interner: *const InternPool.Global,
};

const Writer = struct {
    gpa: Allocator,
    bir: *const Bir,
    names: Names,
    cover: ?*Cover,
    out: std.ArrayList(u8) = .empty,

    fn int(w: *Writer, v: u32) Allocator.Error!void {
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, v, .little);
        try w.out.appendSlice(w.gpa, &b);
    }

    fn text(w: *Writer, s: []const u8) Allocator.Error!void {
        try w.int(@intCast(s.len));
        try w.out.appendSlice(w.gpa, s);
    }

    fn symbol(w: *Writer, s: Bir.SymbolIndex) Allocator.Error!void {
        const i = s.unwrap() orelse return w.int(poison);
        if (i >= w.bir.symbols.len) return w.int(poison - 1);
        try w.text(w.names.interner.slice(w.bir.symbols[i]));
    }

    /// A module index as its package and its name.
    fn module(w: *Writer, x: u32) Allocator.Error!void {
        if (x >= w.names.graph.count()) return w.int(poison);
        const m: Graph.Index = @fromBackingInt(@intCast(x));
        try w.int(@backingInt(w.names.graph.modulePackage(m)));
        try w.text(w.names.interner.slice(w.names.graph.moduleName(m)));
    }

    fn pairs(w: *Writer, xs: []const [2]u32) Allocator.Error!void {
        try w.int(@intCast(xs.len));
        for (xs) |p| {
            try w.int(p[0]);
            try w.int(p[1]);
        }
    }

    fn markTag(w: *Writer, i: Inst.Index) void {
        if (w.cover) |c| c.tags.set(i.int());
    }

    fn markWhole(w: *Writer, i: Inst.Index) void {
        if (w.cover) |c| c.whole.set(i.int());
    }

    fn inRange(w: *const Writer, i: Inst.Index) bool {
        return i.int() < w.bir.insts.len;
    }

    /// A type, as a tree: per node its tag and its data, its names as text.
    /// A node of a tag that no type has is its tag alone.
    fn typeTree(w: *Writer, root: Inst.Index, depth: u32) Allocator.Error!void {
        if (!w.inRange(root) or depth > 256) return w.int(poison);
        const bir = w.bir;
        const tag = bir.instTag(root);
        const d = bir.instData(root);
        try w.int(@backingInt(tag));
        switch (tag) {
            .type_var => {
                w.markWhole(root);
                try w.symbol(@fromBackingInt(d.lhs));
                try w.int(d.rhs);
            },
            .type_top, .schema_type_top, .schema_member_top, .schema_ctor_top => {
                w.markWhole(root);
                try w.int(d.lhs);
                try w.int(d.rhs);
            },
            .ext_type, .ext_schema_type, .ext_schema_member, .ext_schema_ctor => {
                w.markWhole(root);
                try w.module(d.lhs);
                try w.int(d.rhs);
            },
            .type_import, .type_qualified => {
                w.markWhole(root);
                try w.symbol(@fromBackingInt(d.lhs));
                try w.symbol(@fromBackingInt(d.rhs));
            },
            .type_unit => w.markWhole(root),
            .type_app => {
                w.markWhole(root);
                try w.typeTree(@fromBackingInt(d.lhs), depth + 1);
                const args = bir.extraSlice(bir.subRange(@fromBackingInt(d.rhs)), Inst.Index);
                try w.int(@intCast(args.len));
                for (args) |a| try w.typeTree(a, depth + 1);
            },
            .type_fn => {
                w.markWhole(root);
                const ps = bir.extraSlice(bir.subRange(@fromBackingInt(d.lhs)), Inst.Index);
                try w.int(@intCast(ps.len));
                for (ps) |p| try w.typeTree(p, depth + 1);
                try w.typeTree(@fromBackingInt(d.rhs), depth + 1);
            },
            .type_tuple => {
                w.markWhole(root);
                const xs = bir.extraSlice(Bir.inlineRange(d), Inst.Index);
                try w.int(@intCast(xs.len));
                for (xs) |x| try w.typeTree(x, depth + 1);
            },
            .type_record => {
                w.markWhole(root);
                try w.fields(bir.extraSlice(Bir.inlineRange(d), Bir.Field), depth);
            },
            .type_record_ext => {
                w.markWhole(root);
                try w.typeTree(@fromBackingInt(d.lhs), depth + 1);
                try w.fields(bir.extraSlice(bir.subRange(@fromBackingInt(d.rhs)), Bir.Field), depth);
            },
            // A tag that no type has: its data as it is, which can only
            // make the digest move where nothing a walk reads moved.
            else => {
                w.markWhole(root);
                try w.int(d.lhs);
                try w.int(d.rhs);
            },
        }
    }

    fn fields(w: *Writer, fs: []const Bir.Field, depth: u32) Allocator.Error!void {
        try w.int(@intCast(fs.len));
        for (fs) |f| {
            try w.symbol(f.name);
            try w.typeTree(f.value, depth + 1);
        }
    }

    /// The root of a body: its tag, and for a name the name.
    fn bodyRoot(w: *Writer, root: Inst.Index) Allocator.Error!void {
        if (!w.inRange(root)) return w.int(poison);
        const tag = w.bir.instTag(root);
        const d = w.bir.instData(root);
        try w.int(@backingInt(tag));
        switch (tag) {
            .top, .ctor => {
                w.markWhole(root);
                try w.int(d.lhs);
                try w.int(d.rhs);
            },
            .ext_value, .ext_ctor => {
                w.markWhole(root);
                try w.module(d.lhs);
                try w.int(d.rhs);
            },
            else => w.markTag(root),
        }
    }

    fn optional(w: *Writer, i: Inst.OptionalIndex) Allocator.Error!?Inst.Index {
        const x = i.unwrap() orelse {
            try w.int(0);
            return null;
        };
        try w.int(1);
        return x;
    }

    fn decl(w: *Writer, d: Bir.Decl) Allocator.Error!void {
        const bir = w.bir;
        try w.int(@backingInt(d.kind));
        try w.symbol(d.name);
        try w.int(@as(u32, @intFromBool(d.is_pub)) | @as(u32, @intFromBool(d.is_opaque)) << 1 | @as(u32, @intFromBool(d.is_equatable)) << 2);
        try w.int(@backingInt(d.rung));
        try w.int(d.params);
        try w.int(@backingInt(d.own_kind));
        try w.int(d.summary_size);
        const tps = bir.declTypeParams(d);
        try w.int(@intCast(tps.len));
        for (tps) |s| try w.text(w.names.interner.slice(s));
        try w.pairs(bir.ownSlots(d));
        try w.pairs(bir.ownSlotsV2(d));
        try w.pairs(bir.ownSlotsWalk(d));
        const wh = bir.declWhere(d);
        try w.int(@intCast(wh.len));
        for (wh) |c| {
            try w.symbol(c.variable);
            try w.symbol(c.method);
            try w.typeTree(c.type_inst, 0);
        }
        if (try w.optional(d.annotation)) |a| try w.typeTree(a, 0);
        if (try w.optional(d.body)) |b| try w.bodyRoot(b);
        _ = try w.optional(d.schema_body);
        _ = try w.optional(d.text_import);
        const cs = bir.declCtors(d);
        try w.int(@intCast(cs.len));
        for (cs) |c| {
            try w.symbol(c.name);
            try w.int(@intFromBool(c.failure));
            const args = bir.extraSlice(.{ .start = c.args_start, .end = c.args_end }, Inst.Index);
            try w.int(@intCast(args.len));
            for (args) |a| try w.typeTree(a, 0);
        }
    }

    fn indexes(w: *Writer, xs: anytype) Allocator.Error!void {
        try w.int(@intCast(xs.len));
        for (xs) |x| try w.int(switch (@typeInfo(@TypeOf(x))) {
            .int => x,
            else => @backingInt(x),
        });
    }
};

/// Items (b) and (c) of module `bir`, whose provenance is `provenance`: its
/// declarations with no position, and which declaration each row of its
/// interface is. With `cover`, notes each instruction it hashed.
pub fn digest(gpa: Allocator, bir: *const Bir, provenance: *const Interface.Provenance, names: Names, cover: ?*Cover) Allocator.Error!Digest {
    if (cover) |c| {
        c.tags = try .initEmpty(gpa, bir.insts.len);
        c.whole = try .initEmpty(gpa, bir.insts.len);
    }
    var w: Writer = .{ .gpa = gpa, .bir = bir, .names = names, .cover = cover };
    defer w.out.deinit(gpa);
    try w.out.appendSlice(gpa, "BENISURF");
    try w.int(version);
    try w.int(@intCast(bir.decls.len));
    for (bir.decls) |d| try w.decl(d);
    try w.int(@intCast(bir.ctors.len));
    try w.indexes(provenance.value_decl);
    try w.indexes(provenance.type_decl);
    try w.indexes(provenance.ctor_index);
    try w.indexes(provenance.schema_decl);
    try w.indexes(provenance.vocab_decl);
    return iface_bytes.hash(w.out.items);
}
