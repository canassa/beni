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
//! (a) its contracts (`Shared.published[X]`, through `Check.Mod.publishedOf`)
//!     of the declarations of (b), and its derived facts but those of a type
//!     outside (b), as `Block.reachedHash` writes them (`Enforce.walkDigest`);
//! (b) the declarations that another module can read (`Reach`), with no
//!     position (`digest`, read through `View`);
//! (c) its provenance (`digest`): which declaration each value, constructor,
//!     type, schema and vocabulary row of its interface is;
//! (d) its schema plan as a walk reads it (`planDigest`), where it has a
//!     definition or a codec (`Applied.schemaRoot`, `js/SchemaGraph.zig`,
//!     which has no guard and is read here through its own functions);
//! (e) the same of each module that `X` has an edge to, at any depth (the walk
//!     digest of each edge of `X`);
//! (f) the implicit core modules, with no edge (`walk_core`, `Key.finishWalked`).
//!
//! A walk reads the names of declarations (`Message.Names.declName`), which
//! (b) holds. The text and the position of a line read more, and a module
//! with a line is never stored (kernel §7.1 rule 4). Restoring a block checks
//! counts of another module's BIR (`Enforce.fitsBir`): that can only turn a
//! hit into a miss. `View.declCount` is read as a bound alone.
//!
//! **The guard.** In a safe build each `View` of another module than the one
//! walked carries the module's `Cover`: the instructions whose tag, and those
//! whose data too, `digest` hashed. A read of another instruction panics, as
//! does a view of a module outside the walk's `Guard.reach`, and a read of a
//! declaration or a constructor outside `Reach`; a declaration read through a
//! view has the fields that `digest` does not hash poisoned, and so has the
//! name of a type variable that is a parameter of its declaration.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const Inst = Bir.Inst;
const Graph = @import("../resolve/Graph.zig");
const Interface = @import("../resolve/Interface.zig");
const InternPool = @import("../InternPool.zig");
const iface_bytes = @import("../resolve/iface_bytes.zig");
const SchemaGraph = @import("../js/SchemaGraph.zig");
const SchemaPlan = @import("../check/SchemaPlan.zig");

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
    /// The declarations that `digest` hashed (`reach`), and their
    /// constructors.
    decls: std.DynamicBitSetUnmanaged = .{},
    ctors: std.DynamicBitSetUnmanaged = .{},
    /// The instructions of `whole` whose `lhs` `digest` did not hash: a
    /// type variable that is a parameter of its declaration, hashed by its
    /// place and not by its name.
    no_lhs: std.DynamicBitSetUnmanaged = .{},

    pub fn deinit(c: *Cover, gpa: Allocator) void {
        c.tags.deinit(gpa);
        c.whole.deinit(gpa);
        c.decls.deinit(gpa);
        c.ctors.deinit(gpa);
        c.no_lhs.deinit(gpa);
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

    /// Panics where declaration `decl` of module `x` is outside what the
    /// walk's key holds: of another module, one that `digest` did not hash.
    pub fn declaration(g: *const Guard, x: usize, decl: usize) void {
        if (x == g.own) return;
        const c = g.cover(x);
        if (decl >= c.decls.bit_length or !c.decls.isSet(decl)) std.debug.panic(
            "ownership: the walk of module {s} read declaration {d} of module {s}, which its walk digest does not hold (ownership-kernel.md §7.1 rule 1)",
            .{ g.nameOf(g.own), decl, g.nameOf(x) },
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

    fn failDecl(v: View, what: []const u8, i: usize) noreturn {
        const g = v.guard.?;
        std.debug.panic(
            "ownership: the walk of module {s} read {s} {d} of module {s}, which its walk digest does not hold (ownership-kernel.md §7.1 rule 1)",
            .{ g.nameOf(g.own), what, i, g.nameOf(v.module) },
        );
    }

    pub fn instTag(v: View, i: Inst.Index) Inst.Tag {
        if (v.cover) |c| if (!c.hasTag(i.int())) v.fail("tag", i.int());
        return v.bir.instTag(i);
    }

    /// Instruction `i`'s data. Of another module, in a safe build, with an
    /// `lhs` that `digest` did not hash poisoned.
    pub fn instData(v: View, i: Inst.Index) Inst.Data {
        var d = v.bir.instData(i);
        const c = v.cover orelse return d;
        if (!c.hasWhole(i.int())) v.fail("data", i.int());
        if (c.no_lhs.isSet(i.int())) d.lhs = poison;
        return d;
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
        const c = v.cover orelse return d;
        if (i >= c.decls.bit_length or !c.decls.isSet(i)) v.failDecl("declaration", i);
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
        // Hashed by their count or by whether they are there: the count
        // stays, and a read of a name or an instruction is out of bounds.
        const type_params = d.type_params_end -| d.type_params_start;
        d.type_params_start = poison - type_params;
        d.type_params_end = poison;
        if (d.schema_body != .none) d.schema_body = @fromBackingInt(@intCast(poison - 1));
        if (d.text_import != .none) d.text_import = @fromBackingInt(@intCast(poison - 1));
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
        const cv = v.cover orelse return c;
        if (i >= cv.ctors.bit_length or !cv.ctors.isSet(i)) v.failDecl("constructor", i);
        c.name_token = poison;
        return c;
    }

    /// The constructors of declaration `d` (read through `declAt`, so one
    /// that `digest` hashed); of another module, read whole but for their
    /// tokens, which no walk reads.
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

/// A declaration of a module by its name's symbol, for a sorted lookup.
const ByName = struct {
    name: u32,
    decl: u32,

    fn less(_: void, a: ByName, b: ByName) bool {
        return a.name < b.name or (a.name == b.name and a.decl < b.decl);
    }

    fn order(name: u32, t: ByName) std.math.Order {
        return std.math.order(name, t.name);
    }
};

/// Bumped when the meaning of a byte of `digest` changes.
const version: u32 = 2;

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
            // A parameter of its declaration by its place, so that a
            // parameter renamed is the same type; a variable of an
            // annotation by its name.
            .type_var => {
                w.markWhole(root);
                if (Bir.TypeVarInfo.unpack(d.rhs).param == Bir.TypeVarInfo.param_none)
                    try w.symbol(@fromBackingInt(d.lhs))
                else if (w.cover) |c| c.no_lhs.set(root.int());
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
        // Its type parameters by their number: a type reads each by its
        // place (`typeTree`).
        try w.int(@intCast(d.type_params_end -| d.type_params_start));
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
        try w.int(d.ctors_start);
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

/// The declarations of a module that a walk of another module can read
/// (kernel §7.1 rule 1, (b)): each that declares a value, a schema or a
/// vocabulary row, and each type that one of these, a row of the module's
/// interface or a type reached names, at any depth. A type that none names is
/// the module's alone: no other module can hold a value of it or name it.
pub const Reach = struct {
    decls: std.DynamicBitSetUnmanaged = .{},
    ctors: std.DynamicBitSetUnmanaged = .{},

    pub fn deinit(r: *Reach, gpa: Allocator) void {
        r.decls.deinit(gpa);
        r.ctors.deinit(gpa);
        r.* = .{};
    }
};

fn isType(kind: Bir.Decl.Kind) bool {
    return kind == .type or kind == .type_alias or kind == .foreign_type;
}

/// The module's identity as its interface names it.
pub const Self = struct {
    package: u8,
    name: []const u8,
    iface: *const Interface,
    /// The type terms of the module's schema plan (`planDigest`'s view):
    /// `Applied.ofPlanTerm` reads each type that one names.
    plan_terms: ?*const Interface = null,
};

fn reachOf(gpa: Allocator, bir: *const Bir, provenance: *const Interface.Provenance, self: Self, names: Names) Allocator.Error!Reach {
    var r: Reach = .{};
    errdefer r.deinit(gpa);
    r.decls = try .initEmpty(gpa, bir.decls.len);
    r.ctors = try .initEmpty(gpa, bir.ctors.len);
    // The declaration of each constructor.
    const owner = try gpa.alloc(u32, bir.ctors.len);
    defer gpa.free(owner);
    @memset(owner, poison);
    for (bir.decls, 0..) |d, i| {
        if (d.ctors_start > d.ctors_end or d.ctors_end > bir.ctors.len) continue;
        for (d.ctors_start..d.ctors_end) |c| owner[c] = @intCast(i);
    }
    var stack: std.ArrayList(u32) = .empty;
    defer stack.deinit(gpa);
    for (bir.decls, 0..) |d, i| if (!isType(d.kind)) try stack.append(gpa, @intCast(i));
    for (provenance.type_decl) |t| try stack.append(gpa, t.int());
    for (provenance.ctor_index) |c| if (c < owner.len) try stack.append(gpa, owner[c]);
    // A type of this module that the interface or the plan names, private
    // or not: looked up by name in the module's types, sorted once, so the
    // work is n log n in the module's size and not quadratic.
    var types: std.ArrayList(ByName) = .empty;
    defer types.deinit(gpa);
    for (bir.decls, 0..) |d, i| {
        if (!isType(d.kind)) continue;
        const n = d.name.unwrap() orelse continue;
        if (n < bir.symbols.len) try types.append(gpa, .{ .name = @backingInt(bir.symbols[n]), .decl = @intCast(i) });
    }
    std.mem.sort(ByName, types.items, {}, ByName.less);
    for ([_]?*const Interface{ self.iface, self.plan_terms }) |maybe| {
        const iface = maybe orelse continue;
        for (iface.type_refs) |t| {
            if (@backingInt(t.package) != self.package) continue;
            if (@backingInt(t.module) >= iface.symbols.len or @backingInt(t.name) >= iface.symbols.len) continue;
            if (!std.mem.eql(u8, names.interner.slice(iface.symbol(t.module)), self.name)) continue;
            const name = @backingInt(iface.symbol(t.name));
            var k = std.sort.lowerBound(ByName, types.items, name, ByName.order);
            while (k < types.items.len and types.items[k].name == name) : (k += 1) try stack.append(gpa, types.items[k].decl);
        }
    }
    var trees: std.ArrayList(Inst.Index) = .empty;
    defer trees.deinit(gpa);
    while (stack.pop()) |i| {
        if (i >= bir.decls.len or r.decls.isSet(i)) continue;
        r.decls.set(i);
        const d = bir.decls[i];
        trees.clearRetainingCapacity();
        if (d.annotation.unwrap()) |a| try trees.append(gpa, a);
        for (bir.declWhere(d)) |c| try trees.append(gpa, c.type_inst);
        if (d.ctors_start <= d.ctors_end and d.ctors_end <= bir.ctors.len) {
            for (d.ctors_start..d.ctors_end) |c| {
                r.ctors.set(c);
                const ctor = bir.ctors[c];
                try trees.appendSlice(gpa, bir.extraSlice(.{ .start = ctor.args_start, .end = ctor.args_end }, Inst.Index));
            }
        }
        // A body that is a constructor names its type.
        if (d.body.unwrap()) |b| if (b.int() < bir.insts.len and bir.instTag(b) == .ctor) {
            const c = bir.instData(b).lhs;
            if (c < owner.len) try stack.append(gpa, owner[c]);
        };
        for (trees.items) |t| try typesOf(gpa, bir, t, &stack, 0);
    }
    return r;
}

/// Each declaration of this module that type `root` names.
fn typesOf(gpa: Allocator, bir: *const Bir, root: Inst.Index, out: *std.ArrayList(u32), depth: u32) Allocator.Error!void {
    if (root.int() >= bir.insts.len or depth > 256) return;
    const d = bir.instData(root);
    switch (bir.instTag(root)) {
        .type_top, .schema_type_top, .schema_member_top, .schema_ctor_top => try out.append(gpa, d.lhs),
        .type_app => {
            try typesOf(gpa, bir, @fromBackingInt(d.lhs), out, depth + 1);
            for (bir.extraSlice(bir.subRange(@fromBackingInt(d.rhs)), Inst.Index)) |a| try typesOf(gpa, bir, a, out, depth + 1);
        },
        .type_fn => {
            for (bir.extraSlice(bir.subRange(@fromBackingInt(d.lhs)), Inst.Index)) |p| try typesOf(gpa, bir, p, out, depth + 1);
            try typesOf(gpa, bir, @fromBackingInt(d.rhs), out, depth + 1);
        },
        .type_tuple => for (bir.extraSlice(Bir.inlineRange(d), Inst.Index)) |x| try typesOf(gpa, bir, x, out, depth + 1),
        .type_record => for (bir.extraSlice(Bir.inlineRange(d), Bir.Field)) |f| try typesOf(gpa, bir, f.value, out, depth + 1),
        .type_record_ext => {
            try typesOf(gpa, bir, @fromBackingInt(d.lhs), out, depth + 1);
            for (bir.extraSlice(bir.subRange(@fromBackingInt(d.rhs)), Bir.Field)) |f| try typesOf(gpa, bir, f.value, out, depth + 1);
        },
        else => {},
    }
}

/// Items (b) and (c) of module `bir`, whose provenance is `provenance`: the
/// declarations that a walk of another module can read (`reachOf`), each
/// with its index and no position, and which declaration each row of its
/// interface is. Leaves in `reach` the declarations hashed; with `cover`,
/// notes each instruction it hashed.
pub fn digest(gpa: Allocator, bir: *const Bir, provenance: *const Interface.Provenance, self: Self, names: Names, cover: ?*Cover, reach: *Reach) Allocator.Error!Digest {
    reach.* = try reachOf(gpa, bir, provenance, self, names);
    if (cover) |c| {
        c.tags = try .initEmpty(gpa, bir.insts.len);
        c.whole = try .initEmpty(gpa, bir.insts.len);
        c.no_lhs = try .initEmpty(gpa, bir.insts.len);
        c.decls = try reach.decls.clone(gpa);
        c.ctors = try reach.ctors.clone(gpa);
    }
    var w: Writer = .{ .gpa = gpa, .bir = bir, .names = names, .cover = cover };
    defer w.out.deinit(gpa);
    try w.out.appendSlice(gpa, "BENISURF");
    try w.int(version);
    try w.int(@intCast(reach.decls.count()));
    for (bir.decls, 0..) |d, i| {
        if (!reach.decls.isSet(i)) continue;
        try w.int(@intCast(i));
        try w.decl(d);
    }
    try w.indexes(provenance.value_decl);
    try w.indexes(provenance.type_decl);
    try w.indexes(provenance.ctor_index);
    try w.indexes(provenance.schema_decl);
    try w.indexes(provenance.vocab_decl);
    return iface_bytes.hash(w.out.items);
}

// ---------------------------------------------------------------------------
// The plan
// ---------------------------------------------------------------------------

/// Item (d) of module `m`: its schema plan as a walk of another module reads
/// it. `Applied.schemaRoot` and `ofSchema` read each definition's
/// declaration and its two endpoint terms, through alias bodies;
/// `SchemaGraph.buildsFresh` reads each definition's parameter count and
/// the tags of the nodes below its root, the arguments of a reference and
/// the declaration that it names (`SchemaGraph.target`), and a derived
/// codec's virtual declaration (`codecTarget`). A conversion's expression,
/// a parameter's name, a token and a literal's text are read by none.
/// A plan's type terms as an interface (`Applied.planView`).
pub fn planTerms(plan: *const SchemaPlan) Interface {
    var view = Interface.empty;
    view.terms = plan.terms;
    view.extra = plan.type_extra;
    view.type_refs = plan.type_refs;
    view.symbols = plan.symbols;
    return view;
}

pub fn planDigest(gpa: Allocator, g: SchemaGraph, m: Graph.Index) Allocator.Error!Digest {
    const plan = g.planOf(m);
    const view = planTerms(plan);
    const targets = try resolveTargets(gpa, g, m);
    defer gpa.free(targets);
    var w: PlanWriter = .{ .gpa = gpa, .g = g, .m = m, .plan = plan, .view = &view, .targets = targets };
    defer w.deinit();
    w.bodies = try .initEmpty(gpa, plan.type_refs.len);
    try w.out.appendSlice(gpa, "BENIPLAN");
    try w.int(version);
    try w.int(@intCast(g.birOf(m).decls.len));
    for ([_][]const SchemaPlan.Definition{ plan.definitions, plan.codecs }) |defs| {
        try w.int(@intCast(defs.len));
        for (defs) |d| {
            try w.int(@backingInt(d.decl));
            try w.int(d.params_end -| d.params_start);
            try w.int(d.program_properties);
            try w.int(d.encoded_properties);
            try w.term(d.program_term, 0);
            try w.term(d.encoded_term, 0);
            try w.node(d.root);
        }
    }
    return iface_bytes.hash(w.out.items);
}

/// Each schema target of `m`'s plan, resolved as `SchemaGraph.target`
/// resolves it, but a target in `m` itself by a sorted lookup of its
/// schemas, not a scan of its declarations: a plan has a reference for each
/// field that names a schema, so a scan each would be quadratic.
fn resolveTargets(gpa: Allocator, g: SchemaGraph, m: Graph.Index) Allocator.Error![]?SchemaGraph.Ref {
    const plan = g.planOf(m);
    const bir = g.birOf(m);
    var local: std.ArrayList(ByName) = .empty;
    defer local.deinit(gpa);
    for (bir.decls, 0..) |d, di| {
        if (d.kind == .schema) try local.append(gpa, .{ .name = @backingInt(bir.symbol(d.name)), .decl = @intCast(di) });
    }
    std.mem.sort(ByName, local.items, {}, ByName.less);
    const out = try gpa.alloc(?SchemaGraph.Ref, plan.schema_targets.len);
    for (plan.schema_targets, 0..) |t, i| {
        const module_name = SchemaGraph.symbol(plan, t.module);
        const here = (g.graph.moduleName(m) == module_name and g.graph.modulePackage(m) == t.package) or
            if (g.graph.lookup(t.package, module_name)) |o| o == m else false;
        if (!here) {
            out[i] = g.target(m, @fromBackingInt(@intCast(i)));
            continue;
        }
        const name = @backingInt(SchemaGraph.symbol(plan, t.schema));
        const k = std.sort.lowerBound(ByName, local.items, name, ByName.order);
        out[i] = if (k < local.items.len and local.items[k].name == name) .{ .module = m, .decl = local.items[k].decl } else null;
    }
    return out;
}

const PlanWriter = struct {
    gpa: Allocator,
    g: SchemaGraph,
    m: Graph.Index,
    plan: *const SchemaPlan,
    view: *const Interface,
    /// `resolveTargets`, by target index.
    targets: []const ?SchemaGraph.Ref,
    out: std.ArrayList(u8) = .empty,
    /// The alias rows whose body is written, each once, by row.
    bodies: std.DynamicBitSetUnmanaged = .{},
    nodes: std.ArrayList(SchemaPlan.NodeIndex) = .empty,

    fn deinit(w: *PlanWriter) void {
        w.out.deinit(w.gpa);
        w.bodies.deinit(w.gpa);
        w.nodes.deinit(w.gpa);
    }

    fn int(w: *PlanWriter, v: u32) Allocator.Error!void {
        var b: [4]u8 = undefined;
        std.mem.writeInt(u32, &b, v, .little);
        try w.out.appendSlice(w.gpa, &b);
    }

    fn text(w: *PlanWriter, s: []const u8) Allocator.Error!void {
        try w.int(@intCast(s.len));
        try w.out.appendSlice(w.gpa, s);
    }

    fn symbol(w: *PlanWriter, s: Interface.SymbolIndex) Allocator.Error!void {
        if (@backingInt(s) >= w.view.symbols.len) return w.int(poison);
        try w.text(w.g.interner.slice(w.view.symbol(s)));
    }

    /// A term, as a tree: per node its tag, a variable by its number, a
    /// type by its package, module and name, a field by its name; an alias's
    /// body once.
    fn term(w: *PlanWriter, t: Interface.TermIndex, depth: u32) Allocator.Error!void {
        if (t == .none or t.int() >= w.view.terms.len or depth > 256) return w.int(poison);
        const x = w.view.term(t);
        try w.int(@backingInt(x.tag));
        switch (x.tag) {
            .@"var" => try w.int(x.lhs),
            .func => {
                const ps = w.view.range(x.lhs);
                try w.int(@intCast(ps.len));
                for (ps) |p| try w.term(@fromBackingInt(p), depth + 1);
                try w.term(@fromBackingInt(x.rhs), depth + 1);
            },
            .app, .alias => {
                if (w.view.typeRef(@fromBackingInt(x.lhs))) |r| {
                    try w.int(@backingInt(r.package));
                    try w.symbol(r.module);
                    try w.symbol(r.name);
                } else try w.int(poison);
                const args = w.view.range(x.rhs);
                try w.int(@intCast(args.len));
                for (args) |a| try w.term(@fromBackingInt(a), depth + 1);
                if (x.tag == .alias) {
                    const seen = x.lhs >= w.bodies.bit_length or w.bodies.isSet(x.lhs);
                    try w.int(@intFromBool(seen));
                    if (!seen) {
                        w.bodies.set(x.lhs);
                        try w.term(w.view.aliasBody(x.lhs), depth + 1);
                    }
                }
            },
            .tuple => {
                const xs = w.view.range(x.lhs);
                try w.int(@intCast(xs.len));
                for (xs) |e| try w.term(@fromBackingInt(e), depth + 1);
            },
            .record => {
                const words = w.view.range(x.lhs);
                try w.int(@intCast(words.len / 2));
                var i: usize = 0;
                while (i + 1 < words.len) : (i += 2) {
                    try w.symbol(@fromBackingInt(words[i]));
                    try w.term(@fromBackingInt(words[i + 1]), depth + 1);
                }
                try w.term(@fromBackingInt(x.rhs), depth + 1);
            },
            .unit, .empty_record, .err => {},
        }
    }

    /// The nodes below `root` in `SchemaGraph.subtree`'s order: per node
    /// its tag; for a reference, its argument count and the declaration it
    /// names; for a derived codec's reference, its argument count and its
    /// virtual declaration.
    fn node(w: *PlanWriter, root: SchemaPlan.NodeIndex) Allocator.Error!void {
        w.nodes.clearRetainingCapacity();
        try SchemaGraph.subtree(w.plan, w.gpa, root, &w.nodes);
        try w.int(@intCast(w.nodes.items.len));
        for (w.nodes.items) |n| {
            const tag = SchemaGraph.tag(w.plan, n);
            try w.int(@backingInt(tag));
            switch (tag) {
                .reference => {
                    try w.int(@intCast(SchemaGraph.args(w.plan, n).len));
                    const i = SchemaGraph.lhs(w.plan, n);
                    if (if (i < w.targets.len) w.targets[i] else null) |r| {
                        try w.int(@backingInt(w.g.graph.modulePackage(r.module)));
                        try w.text(w.g.interner.slice(w.g.graph.moduleName(r.module)));
                        try w.int(r.decl);
                    } else try w.int(poison);
                },
                .codec_ref => {
                    try w.int(@intCast(SchemaGraph.args(w.plan, n).len));
                    try w.int(w.g.codecTarget(w.m, SchemaGraph.lhs(w.plan, n)).decl);
                },
                else => {},
            }
        }
    }
};
