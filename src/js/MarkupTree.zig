//! One module's typed markup tree (docs/design/boundary.md §9.4.2), built
//! from its `Bir`, the markup section of its dispatch table
//! (checker-v2.md §25.7) and the vocabulary module's interface rows: what
//! the build's markup lowering is handed, and beside it what the compiler
//! keeps to answer the lowering's questions — which instruction each value
//! is, which lambda each row is, which token each node was written at.
//!
//! **A value is a handle.** The lowering never sees the beni code behind an
//! attribute or a hole; each is a slot here, and the compiler evaluates the
//! instruction slots of a root, in the order `language.md` §6 gives, where
//! the program evaluates the root (`js/Lower.zig`). The other slots are
//! reads that evaluate nothing — a captured local, a field path through
//! one, a class list written in place rebuilt from its entries' values, a
//! constant prop — and are spelled where the lowering asks for them.
//!
//! Only the markup of declarations that survive reachability is here, so a
//! lowering meets exactly the roots the build ships.

const std = @import("std");
const Allocator = std.mem.Allocator;
const m = @import("beni_markup");
const Bir = @import("../bir/Bir.zig");
const Dispatch = @import("../check/Dispatch.zig");
const Interface = @import("../resolve/Interface.zig");
const InternPool = @import("../InternPool.zig");

const Inst = Bir.Inst;

pub const Input = struct {
    bir: *const Bir,
    /// The module's index, for the tree's sites.
    module: u32,
    dispatch: *const Dispatch,
    /// The vocabulary module's interface: the rows the dispatch table's
    /// markup section indexes.
    vocabulary: *const Interface,
    interner: *const InternPool.Global,
    /// The declarations that survive, in declaration order.
    live: []const u32,
    /// Every module's interface, indexed by module: whether an imported
    /// value a hole calls is a markup primitive.
    interfaces: []const Interface = &.{},
    /// What an `==` compares, which only the emitter's view of types can
    /// say: no selector is recognised without it (language.md §11.9).
    comparison: ?Comparison = null,
    /// `Debug`'s module index: a call of one of its values is no effect
    /// that keeps a grouped root's value from being skipped (language.md
    /// §11.11, made precise 2026-10-04). Null: no call is exempt.
    debug_module: ?u32 = null,
    parameterised_templates: bool = false,
    /// The lowering has no run-time markup value
    /// (`Lowering.no_markup_values`): a `let` whose value is markup written
    /// in place is a name for that root, entered where a hole names it, and
    /// is never moved into another root as a value it evaluates
    /// (`browser-inline.md` §8.2, amended 2026-11-23, *A markup value*).
    named_markup_lets: bool = false,
    /// The lowering has run-time markup values too
    /// (`Lowering.markup_values`): a `let` whose value is markup written in
    /// place names its root only when every read of it shows or returns
    /// that markup — a hole's whole value, the result of a branch's arm or
    /// of a `let`'s body. A `let` with any other read (an element of a
    /// list, an argument, a local function's result) is a markup value,
    /// evaluated once where it stands (`browser-inline.md` §8.2, amended
    /// 2026-12-11, *A markup `let` that code reads*).
    markup_value_lets: bool = false,
    /// The instruction of every demand the ownership checker accepted in
    /// this module (`own/Hoists.Table.demands`), ascending: each place
    /// where its code may write a value in place. A `let` is moved into a
    /// root only when no demand can run after it (`movedLets`,
    /// `writtenAfter`; `browser-inline.md` §8.2, amended 2026-12-25, *A
    /// `let` moved into a root*). Null: no write is known, and a `let` is
    /// moved by its readers alone — a build with no channel writes nothing
    /// in place, and the checker's own tree, which it reads before its walk
    /// (`Enforce.keptByLowering`), so moves a superset of the `let`s the
    /// emitted tree moves, and keeps a superset of those the lowering
    /// keeps.
    demands: ?[]const u32 = null,
};

/// How an `==` or `/=` compares (language.md §11.9, *a selector*).
pub const Comparison = struct {
    ctx: *anyopaque,
    /// `cmp` is the method call; `other` is its operand that is not the
    /// selector.
    classify: *const fn (ctx: *anyopaque, cmp: Inst.Index, other: Inst.Index) Test,

    pub const Test = union(enum) {
        /// Neither of the two below.
        none,
        /// `===` on the two operands (`strict_eq`).
        strict,
        /// `other` applies this constructor, of one field, and the
        /// comparison is its tag and `===` on that field (backend.md §4).
        ctor: Inst.Index,
    };
};

/// What one value slot stands for.
pub const Value = union(enum) {
    /// An instruction the compiler evaluates where the root is evaluated.
    inst: Inst.Index,
    /// A captured local, read whole.
    capture: u32,
    /// A field path through a captured local: a `Bir.MarkupInput` record.
    input: Bir.ExtraIndex,
    /// A class or style list written in place, as the list: rebuilt from
    /// its entries in `Tree.entries`.
    entries: m.Range,
    /// A prop with no instruction: a quoted value's text, or a bare name.
    string: []const u8,
    true,
    /// A reference to the top-level function a hole calls (`Hole.call`):
    /// spelled wherever it is asked for, and evaluates nothing.
    callee: Inst.Index,
    /// That hole's call, made of its callee's slot and its arguments' —
    /// instruction slots of the root — where it is asked for.
    call: struct { callee: u32, args: m.Value.Range, inst: Inst.Index },
    /// A selector's probe (`Row.selector`): the input the `Bir.MarkupInput`
    /// record reads, itself, or — when `ctor` is set — its field when it
    /// is that constructor and itself otherwise.
    probe: struct { input: Bir.ExtraIndex, ctor: Inst.OptionalIndex },
    /// 1.5: a path through a local of the enclosing declaration that a
    /// grouped root's values read (`Root.reads`).
    read: Read,
    /// 1.5: a `let` read only by a grouped root's values (`Root.lets`):
    /// its local, and the expression it binds, which the root evaluates.
    let_value: struct { local: u32, inst: Inst.Index },
};

/// A `let` the analysis moved into a root (`Root.lets`), by its
/// `let_def` instruction.
pub const MovedLet = struct { def: u32, root: u32 };

/// A path through a local: `len` links, each a field's global symbol or a
/// tuple slot with `Bir.tuple_link` set.
pub const Read = struct {
    local: u32,
    len: u8 = 0,
    links: [Bir.max_input_links]u32 = @splat(0),

    fn prefixOf(a: Read, b: Read) bool {
        return a.local == b.local and a.len <= b.len and std.mem.eql(u32, a.links[0..a.len], b.links[0..a.len]);
    }

    fn eql(a: Read, b: Read) bool {
        return a.local == b.local and a.len == b.len and std.mem.eql(u32, a.links[0..a.len], b.links[0..a.len]);
    }

    fn key(r: Read) [2 + Bir.max_input_links]u32 {
        var k: [2 + Bir.max_input_links]u32 = @splat(0);
        k[0] = r.local;
        k[1] = r.len;
        @memcpy(k[2..][0..r.len], r.links[0..r.len]);
        return k;
    }

    fn append(r: Read, link: u32) Read {
        var q = r;
        if (q.len < Bir.max_input_links) {
            q.links[q.len] = link;
            q.len += 1;
        }
        return q;
    }

    fn concat(r: Read, links: []const u32) Read {
        var q = r;
        for (links) |k| q = q.append(k);
        return q;
    }
};

/// What the compiler needs to place a row: the lambda, what `lowering`
/// peeled off its body, and the body.
pub const RowSource = struct {
    function: Inst.Index,
    shape: Bir.RowShape,
    lets: Bir.SubRange,
    body: Inst.OptionalIndex,
};

/// What the compiler needs to call a component.
pub const ComponentSource = struct {
    callee: Inst.Index,
    /// The written props, as `Bir.MarkupItem` records.
    props: Bir.SubRange,
    children_token: ?u32 = null,
};

pub const Built = struct {
    tree: m.Tree,
    /// Parallel to `tree.roots`: the root's instruction, ascending.
    root_insts: []const u32,
    /// Parallel to `tree.nodes`: the token each node was written at.
    node_tokens: []const u32,
    values: []const Value,
    /// Parallel to `tree.rows`.
    rows: []const RowSource,
    /// Parallel to `tree.components`.
    components: []const ComponentSource,
    /// Parallel to `tree.items`: the token each item was written at.
    item_tokens: []const u32 = &.{},
    /// Parallel to `tree.items`: an event's payload extractor, as a value
    /// of the vocabulary module's interface, or `Dispatch.Markup.no_row`.
    extractors: []const u32,
    /// Parallel to `tree.items`: an event's row in the vocabulary module's
    /// record when `extractors` is `no_row`, so that a `via` that is not
    /// `pub` can be found by it (`Reach.privateExtractor`), or `no_row`.
    extractor_rows: []const u32,
    /// Parallel to `tree.roots`: the declaration the root is in, or none.
    root_decls: []const u32,
    /// Parallel to `tree.roots`: whether the root's values can be
    /// evaluated outside the function that encloses it as far as the tree
    /// can tell — an `expression` root none of whose values holds a `?`.
    /// The declaration's own conditions are the emitter's.
    groupable: []const bool,
    /// The `let`s moved into a root, by `def`, ascending.
    moved_lets: []const MovedLet,
    /// Ascending: the `let_def`s whose value is markup written in place
    /// that hold a markup value rather than name their root
    /// (`Input.markup_value_lets`).
    value_lets: []const u32 = &.{},

    /// Whether `let_def` `def` holds a markup value rather than naming its
    /// root (`Input.markup_value_lets`).
    pub fn valueLet(b: *const Built, def: u32) bool {
        return containsSorted(b.value_lets, def);
    }

    /// The root a `let_def` was moved into, if any.
    pub fn movedLet(b: *const Built, def: u32) ?u32 {
        var lo: usize = 0;
        var hi: usize = b.moved_lets.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (b.moved_lets[mid].def < def) lo = mid + 1 else hi = mid;
        }
        if (lo < b.moved_lets.len and b.moved_lets[lo].def == def) return b.moved_lets[lo].root;
        return null;
    }

    /// The root whose instruction is `inst`.
    pub fn rootAt(b: *const Built, inst: u32) ?m.Root.Index {
        var lo: usize = 0;
        var hi: usize = b.root_insts.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (b.root_insts[mid] < inst) lo = mid + 1 else hi = mid;
        }
        if (lo < b.root_insts.len and b.root_insts[lo] == inst) return @fromBackingInt(@intCast(lo));
        return null;
    }
};

/// Whether ascending `items` holds `x`.
fn containsSorted(items: []const u32, x: u32) bool {
    return std.sort.binarySearch(u32, items, x, struct {
        fn order(key: u32, item: u32) std.math.Order {
            return std.math.order(key, item);
        }
    }.order) != null;
}

/// The tree of a module with no markup root, which the program hook is
/// handed where a module calls a program constructor and writes no markup
/// of its own (`boundary.md` §9.4.6, version 1.6).
pub const empty: Built = .{
    .tree = .{
        .roots = &.{},
        .rows = &.{},
        .nodes = &.{},
        .elements = &.{},
        .fragments = &.{},
        .texts = &.{},
        .holes = &.{},
        .components = &.{},
        .fors = &.{},
        .shows = &.{},
        .items = &.{},
        .entries = &.{},
        .props = &.{},
        .children = &.{},
        .strings = .{ .bytes = &.{}, .spans = &.{} },
        .vocabulary = .{ .elements = &.{}, .attributes = &.{}, .events = &.{} },
        .requires = m.gated,
    },
    .root_insts = &.{},
    .node_tokens = &.{},
    .values = &.{},
    .rows = &.{},
    .components = &.{},
    .extractors = &.{},
    .extractor_rows = &.{},
    .root_decls = &.{},
    .groupable = &.{},
    .moved_lets = &.{},
};

/// Build the tree of every markup root in `input.live`'s declarations.
/// Null when there is none. Everything is allocated in `arena`.
pub fn build(arena: Allocator, input: Input) Allocator.Error!?Built {
    var b: Builder = .{ .arena = arena, .in = input };
    try b.sortRows();
    try b.findRoots();
    if (b.root_insts.items.len == 0) return null;
    try b.findValueLets();
    // A markup root's slot in `roots` is its instruction's rank, fixed
    // before any is built, because a row finds its body's root by it.
    b.roots = try arena.alloc(m.Root, b.root_insts.items.len);
    for (0..b.roots.len) |i| try b.buildRoot(@intCast(i), @fromBackingInt(@intCast(b.root_insts.items[i])));
    try b.lambdaRoots();
    try b.selectors();
    const reads = try b.rootReads();
    const item_only = try b.itemOnly();
    const constant = try b.constants();
    const identity_safe = try b.identityFacts();
    return .{
        .tree = .{
            .roots = b.roots,
            .rows = b.tree_rows.items,
            .nodes = b.nodes.items,
            .elements = b.elements.items,
            .fragments = b.fragments.items,
            .texts = b.texts.items,
            .holes = b.holes.items,
            .components = b.components.items,
            .fors = b.fors.items,
            .shows = b.shows.items,
            .items = b.items.items,
            .entries = b.entries.items,
            .props = b.props.items,
            .children = b.children.items,
            .strings = .{ .bytes = b.string_bytes.items, .spans = b.spans.items },
            .vocabulary = .{
                .elements = b.element_facts.items,
                .attributes = b.attribute_facts.items,
                .events = b.event_facts.items,
            },
            .requires = m.gated,
            .item_only = item_only,
            .identity_safe = identity_safe,
            .constant = constant,
            .value_reads = reads.value_reads,
            .read_sets = reads.read_sets,
            .every_render = reads.every_render,
            .value_paths = reads.value_paths,
            .let_readers = reads.let_readers,
            .let_reader_values = reads.let_reader_values,
            .program_views = try b.programViews(),
            .value_shapes = try b.valueShapes(),
        },
        .root_insts = b.root_insts.items,
        .node_tokens = b.node_tokens.items,
        .values = b.values.items,
        .rows = b.row_sources.items,
        .components = b.component_sources.items,
        .extractors = b.extractors.items,
        .extractor_rows = b.extractor_rows.items,
        .item_tokens = b.item_tokens.items,
        .root_decls = reads.root_decls,
        .groupable = reads.groupable,
        .moved_lets = reads.moved_lets,
        .value_lets = b.value_lets.items,
    };
}

/// The `let_def` instructions whose values `lowering` keeps beyond the call
/// of the function that made them (`Lowering.keeps_let`, `boundary.md`
/// §9.4.8, *What a lowering keeps*): each `let` the tree moved into a root,
/// when the lowering evaluates the root's values itself (`groups`) and says
/// it keeps that one. Ascending; empty for a lowering that does not group.
/// The ownership checker reads each as held by the root (kernel §6.14). It
/// is a superset of what the emitter keeps: a root that the emitter does not
/// group after all (`Lower.markupGrouped`) evaluates its `let`s in place.
pub fn keptLets(arena: Allocator, built: *const Built, bir: *const Bir, lowering: *const m.Lowering) Allocator.Error![]const u32 {
    if (!lowering.groups) return &.{};
    var out: std.ArrayList(u32) = .empty;
    for (built.tree.roots, 0..) |root, ri| {
        if (root.lets.len == 0) continue;
        const decl = built.root_decls[ri];
        if (decl >= bir.decls.len) continue;
        const d = bir.decls[decl];
        for (0..root.lets.len) |k| {
            if (!lowering.keeps_let(&built.tree, @fromBackingInt(@intCast(ri)), @intCast(k))) continue;
            const lv = built.values[@backingInt(root.lets.at(@intCast(k)))].let_value;
            try out.append(arena, bir.locals[d.locals_start + lv.local].inst.int());
        }
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.items;
}

/// The `let_def` instructions whose values the compiler may keep in a slot
/// of the mount for a lowering that asks for them (`Context.programViewLetSlots`,
/// interface 1.49, `browser-inline.md` §8.2, amended 2026-12-11): computed
/// once per pass and read by every other binding entry of the pass, each of
/// which evaluates the `view`'s other `let`s again. A superset of
/// `Lower.directViewLetSlots`' choice, which a safe build checks at each
/// slot: every `let` that binds a value (no parameters, no lambda) at the top
/// of the function written as the `view` field of a record literal that is
/// the one argument of a call, or the body of a top-level value that is, the
/// function a lambda or a top-level of the module, whose body past its `let`s
/// is no markup written in place, and whose value may have an effect or holds
/// markup (`mayKeepEffect`). Ascending. The ownership checker reads each as
/// kept (kernel §5.3, §6.14).
pub fn viewLetSlots(arena: Allocator, bir: *const Bir, dispatch: *const Dispatch, interner: anytype) Allocator.Error![]const u32 {
    var out: std.ArrayList(u32) = .empty;
    for (try viewBodies(arena, bir, interner)) |body| {
        var end = body;
        while (bir.instTag(end) == .let) end = @fromBackingInt(@intCast(bir.instData(end).rhs));
        if (bir.instTag(end) == .markup) continue;
        var let_at = body;
        while (bir.instTag(let_at) == .let) : (let_at = @fromBackingInt(@intCast(bir.instData(let_at).rhs))) {
            for (bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(bir.instData(let_at).lhs))), Inst.Index)) |def| {
                if (bir.instTag(def) != .let_def) continue;
                const payload = bir.extraData(@fromBackingInt(@intCast(bir.instData(def).lhs)), Bir.LetDef);
                const rhs: Inst.Index = @fromBackingInt(@intCast(bir.instData(def).rhs));
                if (payload.params_end != payload.params_start or bir.instTag(rhs) == .lambda) continue;
                if (try mayKeepEffect(arena, bir, dispatch, rhs)) try out.append(arena, def.int());
            }
        }
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.items;
}

/// `effectStatements`, with the instruction its bits count from.
pub const Statements = struct {
    start: u32,
    set: std.DynamicBitSetUnmanaged,

    pub fn has(s: Statements, def: Inst.Index) bool {
        const i = def.int();
        return i >= s.start and i - s.start < s.set.bit_length and s.set.isSet(i - s.start);
    }
};

/// The `let`s of declaration `d` that run where they are written because no
/// code reads them, though their value may have an effect. Each is one of
/// the `let`s at the top of `body`, a body of `d`'s (past its lambdas),
/// that binds a value (no parameters, no lambda, no markup), that no code
/// reads but the value of another such `let` no code reads, and whose
/// value may have an effect, `Debug`'s included — a call outside any
/// function it makes that the checker says may be impure or suspend — or
/// reads one that does (`browser-inline.md` §8.2, amended 2026-12-26).
/// `x = Debug.log "x" n` is one, and so is `y = x + 1` beside it when
/// nothing reads `y`. A read anywhere else counts, a function's body and a
/// nested `let` included: such code may run where a root takes it, and
/// there a statement is not bound. A root takes none of them (`movedLets`);
/// at the top of a `view` each is a statement (`Lower.viewLets`), in another
/// module's view helper a reason to be a component (`Emit.findViewPieces`).
/// Linear in `d`'s instructions.
pub fn effectStatements(arena: Allocator, bir: *const Bir, dispatch: *const Dispatch, d: Bir.Decl, body: Inst.Index) Allocator.Error!Statements {
    const tags = bir.insts.items(.tag);
    const datas = bir.insts.items(.data);
    const start = d.inst_start.int();
    const end = d.inst_end.int();
    var out: Statements = .{ .start = start, .set = try std.DynamicBitSetUnmanaged.initEmpty(arena, end - start) };
    var defs: std.ArrayList(u32) = .empty;
    var max_local: u32 = 0;
    // `helper = λm → …` is written as `helper m = …` is.
    var at = body;
    while (tags[at.int()] == .lambda) at = @fromBackingInt(@intCast(datas[at.int()].rhs));
    while (tags[at.int()] == .let) : (at = @fromBackingInt(@intCast(datas[at.int()].rhs))) {
        for (bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(datas[at.int()].lhs))), Inst.Index)) |def| {
            const i = def.int();
            if (tags[i] != .let_def or i < start or i >= end) continue;
            const payload = bir.extraData(@fromBackingInt(@intCast(datas[i].lhs)), Bir.LetDef);
            const rhs = datas[i].rhs;
            if (payload.params_end != payload.params_start or tags[rhs] == .lambda or tags[rhs] == .markup) continue;
            try defs.append(arena, i);
            max_local = @max(max_local, payload.local + 1);
        }
    }
    if (defs.items.len == 0) return out;
    const none = std.math.maxInt(u32);
    const of_local = try arena.alloc(u32, max_local);
    @memset(of_local, none);
    for (defs.items, 0..) |def, k| {
        of_local[bir.extraData(@fromBackingInt(@intCast(datas[def].lhs)), Bir.LetDef).local] = @intCast(k);
    }
    // Per instruction, the `let` whose value holds it: the values of the
    // body's top `let`s are apart, so there is at most one. And per `let`,
    // whether its value may have an effect: under a function the value makes
    // (a lambda, a `let` with parameters), an effect is not the value's.
    const holder = try arena.alloc(u32, end - start);
    @memset(holder, none);
    const effect = try arena.alloc(bool, defs.items.len);
    @memset(effect, false);
    const Walk = struct { inst: Inst.Index, lambda: bool };
    var stack: std.ArrayList(Walk) = .empty;
    var found: std.ArrayList(Inst.Index) = .empty;
    for (defs.items, 0..) |def, k| {
        try stack.append(arena, .{ .inst = @fromBackingInt(@intCast(datas[def].rhs)), .lambda = false });
        while (stack.pop()) |w| {
            const i = w.inst.int();
            if (i < start or i >= end or holder[i - start] != none) continue;
            holder[i - start] = @intCast(k);
            const lambda = w.lambda or tags[i] == .lambda or (tags[i] == .let_def and blk: {
                const p = bir.extraData(@fromBackingInt(@intCast(datas[i].lhs)), Bir.LetDef);
                break :blk p.params_end != p.params_start;
            });
            if (!lambda) switch (tags[i]) {
                .call, .method_call, .type_dispatch => {
                    const site = dispatch.effectAt(w.inst);
                    if (site.impure or site.own != .no) effect[k] = true;
                },
                else => {},
            };
            found.clearRetainingCapacity();
            try Bir.operands(bir, arena, w.inst, &found);
            for (found.items) |o| try stack.append(arena, .{ .inst = o, .lambda = lambda });
        }
    }
    // Each read of one `let` in the value of another: `readers` of `k` are
    // the `let`s whose values read it, `reads` of `h` the `let`s it reads.
    const unread = try arena.alloc(bool, defs.items.len);
    @memset(unread, true);
    const Edge = struct { reader: u32, read: u32 };
    var edges: std.ArrayList(Edge) = .empty;
    for (start..end) |i| {
        if (tags[i] != .local) continue;
        const local = datas[i].lhs;
        if (local >= of_local.len or of_local[local] == none) continue;
        const k = of_local[local];
        const h = holder[i - start];
        if (h == none or h == k) unread[k] = false else try edges.append(arena, .{ .reader = h, .read = k });
    }
    const reads = try groupBy(arena, Edge, edges.items, defs.items.len, "reader", "read");
    const readers = try groupBy(arena, Edge, edges.items, defs.items.len, "read", "reader");
    // Unread: every read is in the value of another unread one (the largest
    // such set). A read `let` makes each it reads read.
    var work: std.ArrayList(u32) = .empty;
    for (unread, 0..) |u, k| if (!u) try work.append(arena, @intCast(k));
    while (work.pop()) |h| for (reads.of(h)) |k| if (unread[k]) {
        unread[k] = false;
        try work.append(arena, k);
    };
    // Statements: unread, and with an effect or a read of a statement (the
    // smallest such set).
    const statement = try arena.alloc(bool, defs.items.len);
    for (statement, unread, effect, 0..) |*s, u, e, k| {
        s.* = u and e;
        if (s.*) try work.append(arena, @intCast(k));
    }
    while (work.pop()) |k| for (readers.of(k)) |h| if (unread[h] and !statement[h]) {
        statement[h] = true;
        try work.append(arena, h);
    };
    for (defs.items, statement) |def, s| if (s) out.set.set(def - start);
    return out;
}

/// Numbers below `n`, each with a list of numbers (`groupBy`).
const Grouped = struct {
    starts: []const u32,
    values: []const u32,

    fn of(g: Grouped, k: u32) []const u32 {
        return g.values[g.starts[k]..g.starts[k + 1]];
    }
};

/// `edges` grouped by their field `key`: for each key, their fields `value`.
fn groupBy(arena: Allocator, comptime T: type, edges: []const T, n: usize, comptime key: []const u8, comptime value: []const u8) Allocator.Error!Grouped {
    const starts = try arena.alloc(u32, n + 1);
    @memset(starts, 0);
    for (edges) |e| starts[@field(e, key) + 1] += 1;
    for (1..n + 1) |k| starts[k] += starts[k - 1];
    const fill = try arena.dupe(u32, starts[0..n]);
    const values = try arena.alloc(u32, edges.len);
    for (edges) |e| {
        values[fill[@field(e, key)]] = @field(e, value);
        fill[@field(e, key)] += 1;
    }
    return .{ .starts = starts, .values = values };
}

/// The `markup` instructions that may be the root of a program's `view`
/// (`Lower.programShape`'s root, which `browser-inline` makes a page of and
/// keeps memo nodes for): of each function `viewBodies` names, the markup
/// its body is past its `let`s, a field's value of a record it is (a
/// document's `body`), and the value of each of those `let`s that is
/// markup (a `let` that names the root). Ascending, a superset.
fn programViewMarkup(arena: Allocator, bir: *const Bir, interner: anytype) Allocator.Error![]const u32 {
    var out: std.ArrayList(u32) = .empty;
    for (try viewBodies(arena, bir, interner)) |body| {
        var at = body;
        while (bir.instTag(at) == .let) : (at = @fromBackingInt(@intCast(bir.instData(at).rhs))) {
            for (bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(bir.instData(at).lhs))), Inst.Index)) |def| {
                if (bir.instTag(def) != .let_def) continue;
                const rhs: Inst.Index = @fromBackingInt(@intCast(bir.instData(def).rhs));
                if (bir.instTag(rhs) == .markup) try out.append(arena, rhs.int());
            }
        }
        switch (bir.instTag(at)) {
            .markup => try out.append(arena, at.int()),
            .record => for (bir.extraSlice(Bir.inlineRange(bir.instData(at)), Bir.Field)) |f| {
                if (bir.instTag(f.value) == .markup) try out.append(arena, f.value.int());
            },
            else => {},
        }
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.items;
}

/// The bodies of the functions written as the `view` field of a record
/// literal that is the one argument of a call, or the body of a top-level
/// value of no parameters that is: a lambda's body, or a top-level
/// function's of this module (past its lambda). A superset of the `view`s
/// of the program calls `Lower` finds (`programCallOf`, `fieldFunction`),
/// which ask nothing of the callee. Each once.
fn viewBodies(arena: Allocator, bir: *const Bir, interner: anytype) Allocator.Error![]const Inst.Index {
    var out: std.ArrayList(Inst.Index) = .empty;
    var done = try std.DynamicBitSetUnmanaged.initEmpty(arena, bir.insts.len);
    for (0..bir.insts.len) |i| {
        const at: Inst.Index = @fromBackingInt(@intCast(i));
        if (bir.instTag(at) != .call) continue;
        const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(bir.instData(at).rhs))), Inst.Index);
        if (args.len != 1) continue;
        var record = args[0];
        if (bir.instTag(record) == .top) {
            const target = bir.instData(record).lhs;
            if (target >= bir.decls.len) continue;
            const d = bir.decls[target];
            if (d.kind != .value or d.params != 0) continue;
            record = d.body.unwrap() orelse continue;
        }
        if (bir.instTag(record) != .record) continue;
        for (bir.extraSlice(Bir.inlineRange(bir.instData(record)), Bir.Field)) |field| {
            if (!std.mem.eql(u8, interner.slice(bir.symbol(field.name)), "view")) continue;
            var body: Inst.Index = switch (bir.instTag(field.value)) {
                .lambda => @fromBackingInt(@intCast(bir.instData(field.value).rhs)),
                .top => blk: {
                    const target = bir.instData(field.value).lhs;
                    if (target >= bir.decls.len) continue;
                    break :blk bir.decls[target].body.unwrap() orelse continue;
                },
                else => continue,
            };
            if (bir.instTag(body) == .lambda) body = @fromBackingInt(@intCast(bir.instData(body).rhs));
            if (done.isSet(body.int())) continue;
            done.set(body.int());
            try out.append(arena, body);
        }
    }
    return out.items;
}

/// Whether evaluating `inst` may have an effect or holds markup: an
/// instruction below it (lambdas' bodies included) that is markup, or a
/// call, a method call or a type dispatch that the dispatch table says may
/// be impure or suspend (`Lower.mayHaveEffect`'s test, read over more).
fn mayKeepEffect(arena: Allocator, bir: *const Bir, dispatch: *const Dispatch, inst: Inst.Index) Allocator.Error!bool {
    var stack: std.ArrayList(Inst.Index) = .empty;
    try stack.append(arena, inst);
    while (stack.pop()) |i| {
        switch (bir.instTag(i)) {
            .markup => return true,
            .call, .method_call, .type_dispatch => {
                const site = dispatch.effectAt(i);
                if (site.impure or site.own != .no) return true;
            },
            else => {},
        }
        try bir.operands(arena, i, &stack);
    }
    return false;
}

/// The instructions of the handlers that `lowering` reads where their event
/// fires (`Lowering.reads_handler_at_event`, `boundary.md` §9.4.8, *A
/// handler read at the event*): of each root, every event of an element its
/// markup reaches through elements and fragments, whose handler is an
/// instruction of the root, that the lowering says it reads at the event.
/// Ascending. The ownership checker reads each as a call made where the
/// event fires only in a root that is the whole body of a function its
/// module names only as a program's `view` (kernel §6 rule 12): the
/// lowering's answer is for such a root.
pub fn handlersAtEvent(arena: Allocator, built: *const Built, lowering: *const m.Lowering) Allocator.Error![]const u32 {
    var out: std.ArrayList(u32) = .empty;
    for (built.tree.roots, 0..) |root, ri| {
        if (root.kind != .expression) continue;
        try handlersBelow(arena, built, lowering, @fromBackingInt(@intCast(ri)), root.node, &out);
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.items;
}

/// The instructions of the hole values that `lowering` evaluates at most
/// once in each evaluation of the function a root is the body of
/// (`Lowering.evaluates_hole_once`, `boundary.md` §9.4.8, *A hole evaluated
/// once*): of each root, every hole its markup reaches through elements and
/// fragments whose value is an instruction, that the lowering names.
/// Ascending. The ownership checker reads each so only where the root is
/// the whole body of a function, or an arm's markup of such a root's hole
/// (kernel §6 rule 12, *A hole evaluated once*).
pub fn holesOnce(arena: Allocator, built: *const Built, lowering: *const m.Lowering) Allocator.Error![]const u32 {
    var out: std.ArrayList(u32) = .empty;
    for (built.tree.roots, 0..) |root, ri| {
        if (root.kind != .expression) continue;
        try holesBelow(arena, built, lowering, @fromBackingInt(@intCast(ri)), root.node, &out);
    }
    std.mem.sort(u32, out.items, {}, std.sort.asc(u32));
    return out.items;
}

fn holesBelow(arena: Allocator, built: *const Built, lowering: *const m.Lowering, ri: m.Root.Index, n: m.Node.Index, out: *std.ArrayList(u32)) Allocator.Error!void {
    const tree = &built.tree;
    const children = switch (tree.kind(n)) {
        .element => tree.element(n).children,
        .fragment => tree.fragment(n).children,
        else => return,
    };
    for (tree.childrenOf(children)) |c| {
        if (tree.kind(c) == .hole) {
            const inst = switch (built.values[@backingInt(tree.hole(c).value)]) {
                .inst => |i| i,
                .call => |c2| c2.inst,
                else => continue,
            };
            if (lowering.evaluates_hole_once(tree, ri, c)) try out.append(arena, inst.int());
            continue;
        }
        try holesBelow(arena, built, lowering, ri, c, out);
    }
}

fn handlersBelow(arena: Allocator, built: *const Built, lowering: *const m.Lowering, ri: m.Root.Index, n: m.Node.Index, out: *std.ArrayList(u32)) Allocator.Error!void {
    const tree = &built.tree;
    switch (tree.kind(n)) {
        .element => {
            const e = tree.element(n);
            for (0..e.items.len) |k| {
                const at: u32 = e.items.start + @as(u32, @intCast(k));
                const it = tree.items[at];
                if (it.kind != .event or it.value.kind != .dynamic) continue;
                const v = it.value.dynamic orelse continue;
                const inst = switch (built.values[@backingInt(v)]) {
                    .inst => |i| i,
                    else => continue,
                };
                if (lowering.reads_handler_at_event(tree, ri, at)) try out.append(arena, inst.int());
            }
            for (tree.childrenOf(e.children)) |c| try handlersBelow(arena, built, lowering, ri, c, out);
        },
        .fragment => for (tree.childrenOf(tree.fragment(n).children)) |c| try handlersBelow(arena, built, lowering, ri, c, out),
        else => {},
    }
}

const Builder = struct {
    arena: Allocator,
    in: Input,
    /// The dispatch table's markup rows, by record: a record's index in
    /// `Bir.extra` is unique in the module.
    by_node: []const Dispatch.Markup = &.{},
    root_insts: std.ArrayList(u32) = .empty,
    /// `Built.value_lets`.
    value_lets: std.ArrayList(u32) = .empty,
    /// Per root instruction that is the body of a row compiled in place,
    /// the row: marks it `row_markup`.
    row_bodies: std.ArrayList(u32) = .empty,
    /// The `lambda` rows, each a `row_lambda` root of its own once every
    /// markup root is built.
    pending_lambdas: std.ArrayList(u32) = .empty,
    roots: []m.Root = &.{},
    tree_rows: std.ArrayList(m.Row) = .empty,
    row_sources: std.ArrayList(RowSource) = .empty,
    nodes: std.ArrayList(m.Node) = .empty,
    node_tokens: std.ArrayList(u32) = .empty,
    elements: std.ArrayList(m.Element) = .empty,
    fragments: std.ArrayList(m.Fragment) = .empty,
    texts: std.ArrayList(m.Text) = .empty,
    holes: std.ArrayList(m.Hole) = .empty,
    components: std.ArrayList(m.Component) = .empty,
    component_sources: std.ArrayList(ComponentSource) = .empty,
    fors: std.ArrayList(m.For) = .empty,
    shows: std.ArrayList(m.Show) = .empty,
    items: std.ArrayList(m.Item) = .empty,
    /// Parallel to `items`: an event's payload extractor, as a value of the
    /// vocabulary module's interface, or `Dispatch.Markup.no_row`.
    extractors: std.ArrayList(u32) = .empty,
    /// Parallel to `items`: an event's vocabulary row when its extractor is
    /// no interface value, or `Dispatch.Markup.no_row`.
    extractor_rows: std.ArrayList(u32) = .empty,
    item_tokens: std.ArrayList(u32) = .empty,
    entries: std.ArrayList(m.Entry) = .empty,
    props: std.ArrayList(m.Prop) = .empty,
    children: std.ArrayList(m.Node.Index) = .empty,
    values: std.ArrayList(Value) = .empty,
    string_bytes: std.ArrayList(u8) = .empty,
    spans: std.ArrayList(m.Strings.Span) = .empty,
    /// The vocabulary rows named, re-indexed densely: per row of the
    /// interface's table, its index here, or `none`.
    element_rows: []u32 = &.{},
    attribute_rows: []u32 = &.{},
    event_rows: []u32 = &.{},
    element_facts: std.ArrayList(m.ElementFacts) = .empty,
    attribute_facts: std.ArrayList(m.AttributeFacts) = .empty,
    event_facts: std.ArrayList(m.EventFacts) = .empty,

    /// Per declaration, once the selector search walked it, each
    /// instruction's parent (`parentsOf`); empty until the first.
    parent_maps: []?[]const Parent = &.{},
    /// `runStart` of each instruction asked, `none` until asked: the pass
    /// asks it of each value several times, and each answer walks the
    /// value's expression into a list of its own (#3280).
    run_starts: []u32 = &.{},
    /// `effectStatements` of each declaration, made on first use.
    statement_maps: []?Statements = &.{},
    /// `viewBodies`, made on first use.
    view_bodies: ?[]const Inst.Index = null,
    /// Per declaration, `declEffectful`'s answer: 0 not asked, 1 being
    /// asked, 2 no, 3 yes; empty until the first.
    decl_effects: []u8 = &.{},

    const none = std.math.maxInt(u32);

    fn bir(b: *const Builder) *const Bir {
        return b.in.bir;
    }

    fn sortRows(b: *Builder) !void {
        const rows = try b.arena.dupe(Dispatch.Markup, b.in.dispatch.markup);
        std.mem.sort(Dispatch.Markup, rows, {}, struct {
            fn lessThan(_: void, x: Dispatch.Markup, y: Dispatch.Markup) bool {
                return x.node < y.node;
            }
        }.lessThan);
        b.by_node = rows;
        b.element_rows = try b.arena.alloc(u32, b.in.vocabulary.elements.len);
        @memset(b.element_rows, none);
        b.attribute_rows = try b.arena.alloc(u32, b.in.vocabulary.attributes.len);
        @memset(b.attribute_rows, none);
        b.event_rows = try b.arena.alloc(u32, b.in.vocabulary.events.len);
        @memset(b.event_rows, none);
    }

    /// The dispatch row of the record at `node`, if the checker wrote one.
    fn rowOf(b: *const Builder, record: u32) ?Dispatch.Markup {
        var lo: usize = 0;
        var hi: usize = b.by_node.len;
        while (lo < hi) {
            const mid = (lo + hi) / 2;
            if (b.by_node[mid].node < record) lo = mid + 1 else hi = mid;
        }
        if (lo < b.by_node.len and b.by_node[lo].node == record) return b.by_node[lo];
        return null;
    }

    fn groupedRoot(b: *const Builder, kind: m.Root.Kind) bool {
        return kind == .expression or (b.in.parameterised_templates and kind == .row_markup);
    }

    /// Every markup instruction of a surviving declaration, ascending, and
    /// which of them are the bodies of rows compiled in place.
    fn findRoots(b: *Builder) !void {
        const tags = b.bir().insts.items(.tag);
        for (b.in.live) |index| {
            const d = b.bir().decls[index];
            if (!d.kind.isValue()) continue;
            for (d.inst_start.int()..d.inst_end.int()) |i| {
                if (tags[i] != .markup) continue;
                try b.root_insts.append(b.arena, @intCast(i));
            }
        }
        std.mem.sort(u32, b.root_insts.items, {}, std.sort.asc(u32));
    }

    /// The `let`s whose value is markup written in place and which code
    /// reads as a value (`Input.markup_value_lets`): one read whose parent
    /// is not markup (a hole), a branch (its arm's result) or a `let` (its
    /// body's result) is enough.
    fn findValueLets(b: *Builder) !void {
        if (!b.in.named_markup_lets or !b.in.markup_value_lets) return;
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        for (b.in.live) |index| {
            const d = bir_.decls[index];
            if (!d.kind.isValue()) continue;
            const start = d.inst_start.int();
            const locals = bir_.declLocals(d);
            // Per local: a `let` of markup written in place (1), and one
            // that code reads (2); 0 for every other local.
            const state = try b.arena.alloc(u8, locals.len);
            @memset(state, 0);
            var any = false;
            for (locals, state) |local, *st| {
                if (local.kind != .let) continue;
                const def = local.inst.int();
                if (def < start or def >= d.inst_end.int() or tags[def] != .let_def) continue;
                const payload = bir_.extraData(@fromBackingInt(@intCast(datas[def].lhs)), Bir.LetDef);
                if (payload.params_end != payload.params_start) continue;
                if (tags[datas[def].rhs] != .markup) continue;
                st.* = 1;
                any = true;
            }
            if (!any) continue;
            // One pass over the declaration's reads.
            const parents = try b.parentsOf(index);
            for (start..d.inst_end.int()) |i| {
                if (tags[i] != .local) continue;
                const li = datas[i].lhs;
                if (li >= state.len or state[li] != 1) continue;
                // Up through the results of branches and `let` bodies to
                // what takes the value: markup (a hole), or nothing (the
                // declaration's result) shows it; anything else is code.
                var cur: u32 = @intCast(i);
                const shown = while (true) {
                    const at = parents[cur - start];
                    if (at.inst == none) break true;
                    switch (tags[at.inst]) {
                        .markup => break true,
                        .branch => if (at.pos != 1) break false,
                        .case => if (at.pos == 0) break false,
                        .let => if (datas[at.inst].rhs != cur) break false,
                        else => break false,
                    }
                    cur = at.inst;
                };
                if (!shown) state[li] = 2;
            }
            for (locals, state) |local, st| if (st == 2) try b.value_lets.append(b.arena, local.inst.int());
        }
        std.mem.sort(u32, b.value_lets.items, {}, std.sort.asc(u32));
    }

    fn isValueLet(b: *const Builder, def: u32) bool {
        return containsSorted(b.value_lets.items, def);
    }

    fn rootIndexOf(b: *const Builder, inst: u32) ?u32 {
        const found = std.sort.binarySearch(u32, b.root_insts.items, inst, struct {
            fn order(key: u32, item: u32) std.math.Order {
                return std.math.order(key, item);
            }
        }.order) orelse return null;
        return @intCast(found);
    }

    fn buildRoot(b: *Builder, index: u32, inst: Inst.Index) !void {
        const start: u32 = @intCast(b.values.items.len);
        // A root that is the body of a row compiled in place is placed by
        // the lowering in the row's function; every other one is evaluated
        // where it stands.
        const top = try b.node(@fromBackingInt(@intCast(b.bir().instData(inst).lhs)));
        b.roots[index] = .{
            .site = .{ .module = b.in.module, .inst = inst.int() },
            .kind = if (std.mem.indexOfScalar(u32, b.row_bodies.items, inst.int()) != null) .row_markup else .expression,
            .node = top,
            .values = .{ .start = start, .len = @as(u32, @intCast(b.values.items.len)) - start },
        };
    }

    /// Each `lambda` row's root, after every markup root: one value, the
    /// lambda's body, which is the row's result. Its instruction is past
    /// every markup root's, so `root_insts` stays ascending.
    fn lambdaRoots(b: *Builder) !void {
        const pending = b.pending_lambdas.items;
        if (pending.len == 0) return;
        const grown = try b.arena.alloc(m.Root, b.roots.len + pending.len);
        @memcpy(grown[0..b.roots.len], b.roots);
        for (pending, b.roots.len..) |row_index, at| {
            const start: u32 = @intCast(b.values.items.len);
            _ = try b.value(.{ .inst = b.row_sources.items[row_index].body.unwrap().? });
            grown[at] = .{
                .site = b.tree_rows.items[row_index].site,
                .kind = .row_lambda,
                .node = .none,
                .values = .{ .start = start, .len = 1 },
            };
            try b.root_insts.append(b.arena, none);
            b.tree_rows.items[row_index].body = @fromBackingInt(@intCast(at));
        }
        b.roots = grown;
    }

    fn identityFacts(b: *Builder) ![]const bool {
        const facts = try b.arena.alloc(bool, b.values.items.len);
        @memset(facts, false);
        for (b.roots, 0..) |root, ri| {
            const decl = b.declOf(b.root_insts.items[ri]) orelse continue;
            const base = b.bir().decls[decl].locals_start;
            for (0..root.values.len) |k| {
                const vi = @backingInt(root.values.at(@intCast(k)));
                facts[vi] = b.identityValue(b.values.items[vi], base);
            }
            for (0..root.inputs.len) |k| {
                const vi = @backingInt(root.inputs.at(@intCast(k)));
                facts[vi] = b.identityValue(b.values.items[vi], base);
            }
            for (0..root.reads.len) |k| {
                const vi = @backingInt(root.reads.at(@intCast(k)));
                facts[vi] = b.identityValue(b.values.items[vi], base);
            }
            for (0..root.lets.len) |k| {
                const vi = @backingInt(root.lets.at(@intCast(k)));
                facts[vi] = b.identityValue(b.values.items[vi], base);
            }
        }
        for (b.tree_rows.items) |row| {
            const decl = b.declOf(row.site.inst) orelse continue;
            const base = b.bir().decls[decl].locals_start;
            for (0..row.inputs.len) |k| {
                const vi = @backingInt(row.inputs.at(@intCast(k)));
                facts[vi] = b.identityValue(b.values.items[vi], base);
            }
        }
        return facts;
    }

    fn identityValue(b: *Builder, v: Value, base: u32) bool {
        const d = b.in.dispatch;
        return switch (v) {
            .inst => |i| d.renderStable(false, i.int(), &.{}),
            .call => |c| d.renderStable(false, c.inst.int(), &.{}),
            .let_value => |lv| d.renderStable(false, lv.inst.int(), &.{}),
            .capture => |k| d.renderStable(true, base + k, &.{}),
            .input => |at| blk: {
                const in = b.bir().extraData(at, Bir.MarkupInput);
                var links: [Bir.max_input_links]u32 = undefined;
                // The input paths have BIR's bounded representation. No
                // traversal or type precision is truncated here.
                for (0..in.len) |k| links[k] = if (in.link(k) & Bir.tuple_link != 0) in.link(k) else @backingInt(b.bir().symbols[in.link(k)]);
                break :blk d.renderStable(true, base + in.local, links[0..in.len]);
            },
            .read => |r| d.renderStable(true, base + r.local, r.links[0..r.len]),
            .string, .true, .callee => true,
            else => false,
        };
    }

    fn value(b: *Builder, v: Value) !m.Value.Index {
        const at: u32 = @intCast(b.values.items.len);
        try b.values.append(b.arena, v);
        return @fromBackingInt(@intCast(at));
    }

    fn string(b: *Builder, bytes: []const u8) !m.Strings.Index {
        const at: u32 = @intCast(b.spans.items.len);
        try b.spans.append(b.arena, .{ .start = @intCast(b.string_bytes.items.len), .len = @intCast(bytes.len) });
        try b.string_bytes.appendSlice(b.arena, bytes);
        return @fromBackingInt(@intCast(at));
    }

    fn symbolText(b: *const Builder, s: Bir.SymbolIndex) []const u8 {
        return b.in.interner.slice(b.bir().symbol(s));
    }

    fn ifaceText(b: *const Builder, s: Interface.SymbolIndex) []const u8 {
        return b.in.interner.slice(b.in.vocabulary.symbols[@backingInt(s)]);
    }

    fn addNode(b: *Builder, kind: m.Node.Kind, payload: usize, token: u32) !m.Node.Index {
        const at: u32 = @intCast(b.nodes.items.len);
        try b.nodes.append(b.arena, .{ .kind = kind, .payload = @intCast(payload) });
        try b.node_tokens.append(b.arena, token);
        return @fromBackingInt(@intCast(at));
    }

    fn childList(b: *Builder, start: Bir.ExtraIndex, end: Bir.ExtraIndex) !m.Range {
        const records = b.bir().extraSlice(.{ .start = start, .end = end }, Bir.ExtraIndex);
        // The children's own nodes first, depth first, so the range of
        // this list's indices is contiguous in `children`.
        const indices = try b.arena.alloc(m.Node.Index, records.len);
        for (records, indices) |r, *slot| slot.* = try b.node(r);
        const range_start: u32 = @intCast(b.children.items.len);
        try b.children.appendSlice(b.arena, indices);
        return .{ .start = range_start, .len = @intCast(indices.len) };
    }

    fn node(b: *Builder, at: Bir.ExtraIndex) Allocator.Error!m.Node.Index {
        const bir_ = b.bir();
        switch (bir_.markupKind(at)) {
            .element => {
                const e = bir_.extraData(at, Bir.MarkupElement);
                const row = b.rowOf(@backingInt(at));
                const element_row = if (row) |r| try b.elementRow(r.row, b.symbolText(e.name)) else .none;
                const items = try b.itemList(e.items_start, e.items_end);
                const children = try b.childList(e.children_start, e.children_end);
                try b.elements.append(b.arena, .{ .row = element_row, .items = items, .children = children });
                return b.addNode(.element, b.elements.items.len - 1, e.token);
            },
            .fragment => {
                const f = bir_.extraData(at, Bir.MarkupFragment);
                const children = try b.childList(f.children_start, f.children_end);
                try b.fragments.append(b.arena, .{ .children = children });
                return b.addNode(.fragment, b.fragments.items.len - 1, f.token);
            },
            .text => {
                const t = bir_.extraData(at, Bir.MarkupText);
                try b.texts.append(b.arena, .{ .text = try b.string(b.symbolText(t.text)) });
                return b.addNode(.text, b.texts.items.len - 1, t.token);
            },
            .hole => {
                const h = bir_.extraData(at, Bir.MarkupHole);
                const kind: m.HoleKind = if (b.rowOf(@backingInt(at))) |r| @fromBackingInt(@intCast(r.detail)) else .html;
                if (kind == .html) if (b.helperCallee(h.value)) |callee| {
                    // The arguments are the root's values, evaluated where
                    // the call's would have been; the call is made where
                    // the lowering asks for the hole's value (§11.6).
                    const d = bir_.instData(h.value);
                    const args = bir_.extraSlice(bir_.subRange(@fromBackingInt(@intCast(d.rhs))), Inst.Index);
                    const args_start: u32 = @intCast(b.values.items.len);
                    for (args) |arg| _ = try b.value(.{ .inst = arg });
                    const range: m.Value.Range = .{ .start = args_start, .len = @intCast(args.len) };
                    const callee_value = try b.value(.{ .callee = callee });
                    const call = try b.value(.{ .call = .{ .callee = @backingInt(callee_value), .args = range, .inst = h.value } });
                    try b.holes.append(b.arena, .{ .value = call, .kind = kind, .call = .{ .callee = callee_value, .args = range } });
                    return b.addNode(.hole, b.holes.items.len - 1, h.token);
                };
                try b.holes.append(b.arena, .{ .value = try b.value(.{ .inst = h.value }), .kind = kind });
                return b.addNode(.hole, b.holes.items.len - 1, h.token);
            },
            .component => {
                const c = bir_.extraData(at, Bir.MarkupComponent);
                const spread: ?m.Value.Index = if (c.spread.unwrap()) |s| try b.value(.{ .inst = s }) else null;
                const props_start: u32 = @intCast(b.props.items.len);
                for (bir_.extraSlice(.{ .start = c.props_start, .end = c.props_end }, Bir.ExtraIndex)) |item_at| {
                    const item = bir_.extraData(item_at, Bir.MarkupItem);
                    if (item.kind == .spread) continue;
                    const v: Value = if (item.constant != .none and item.value == .none)
                        (if (item.constant == .string) Value{ .string = b.bir().string_bytes[item.constant_offset..][0..item.constant_len] } else Value.true)
                    else if (item.value.unwrap()) |vi| .{ .inst = vi } else .true;
                    try b.props.append(b.arena, .{ .field = try b.string(b.symbolText(item.name)), .value = try b.value(v) });
                }
                const props: m.Range = .{ .start = props_start, .len = @as(u32, @intCast(b.props.items.len)) - props_start };
                var children_value: ?m.Value.Index = null;
                var children_token: ?u32 = null;
                var children_nodes: m.Range = .{ .start = 0, .len = 0 };
                switch (c.children_form) {
                    .absent => {},
                    .hole => {
                        const records = bir_.extraSlice(.{ .start = c.children_start, .end = c.children_end }, Bir.ExtraIndex);
                        for (records) |r| {
                            if (bir_.markupKind(r) != .hole) continue;
                            const child_hole = bir_.extraData(r, Bir.MarkupHole);
                            children_value = try b.value(.{ .inst = child_hole.value });
                            children_token = child_hole.token;
                        }
                    },
                    .fragment => children_nodes = try b.childList(c.children_start, c.children_end),
                }
                try b.components.append(b.arena, .{ .props = props, .spread = spread, .children = children_value, .children_nodes = children_nodes, .impure = b.callImpure(c.callee.int(), c.callee.int()) });
                try b.component_sources.append(b.arena, .{ .callee = c.callee, .props = .{ .start = c.props_start, .end = c.props_end }, .children_token = children_token });
                return b.addNode(.component, b.components.items.len - 1, c.token);
            },
            .@"for", .show => {
                const is_for = bir_.markupKind(at) == .@"for";
                const f = bir_.extraData(at, Bir.MarkupForm);
                const row = b.rowOf(@backingInt(at));
                const list = try b.value(.{ .inst = f.list.unwrap().? });
                const key: ?m.Value.Index = if (f.mode == .key_function) try b.value(.{ .inst = f.keyed.unwrap().? }) else null;
                const fallback: ?m.Value.Index = if (f.fallback.unwrap()) |v| try b.value(.{ .inst = v }) else null;
                const arity: u8 = if (row) |r| @max(r.arity, 1) else 1;
                const row_index = try b.formRow(f.row, arity);
                if (is_for) {
                    try b.fors.append(b.arena, .{
                        .each = list,
                        .fallback = fallback,
                        .mode = if (row) |r| @fromBackingInt(@intCast(r.detail)) else .reference,
                        .key = key,
                        .item_is_primitive = if (row) |r| r.primitive else false,
                        .row = row_index,
                    });
                    return b.addNode(.for_, b.fors.items.len - 1, f.token);
                }
                try b.shows.append(b.arena, .{
                    .when = list,
                    .fallback = fallback,
                    .mode = if (row) |r| @fromBackingInt(@intCast(r.detail)) else .identity,
                    .key = key,
                    .value_is_primitive = if (row) |r| r.primitive else false,
                    .body = row_index,
                });
                return b.addNode(.show, b.shows.items.len - 1, f.token);
            },
        }
    }

    // ---- Selectors (language.md §11.9, backend.md §15.5) -----------------
    //
    // A keyed `markup` row's input is a selector when every read of it in
    // the row — through field accesses, and into the same-module functions
    // it is passed to, as the row's inputs are followed — is one operand of
    // an `==` or `/=` whose other operand is the row's list key: the key
    // function's field path written through the row's item, or a
    // one-field constructor applied to it, compared as `===` or as a tag
    // and a `===` field (`Input.comparison`). Anything else — a read inside
    // the input, a `let`, a `case`, a record, another module's function, a
    // key that is not the list key — and the row has no selector, which is
    // always correct: a selector only lets a render skip more rows.

    /// A field (`Bir` symbol) or a tuple slot, one step of a path.
    const Link = u64;
    const tuple_bit: Link = 1 << 32;
    const max_links = 8;

    const Path = struct {
        len: u8 = 0,
        links: [max_links]Link = undefined,

        fn append(p: Path, l: Link) ?Path {
            if (p.len == max_links) return null;
            var q = p;
            q.links[q.len] = l;
            q.len += 1;
            return q;
        }

        fn slice(p: *const Path) []const Link {
            return p.links[0..p.len];
        }

        fn eql(p: Path, q: Path) bool {
            return std.mem.eql(Link, p.slice(), q.slice());
        }
    };

    /// A local of the frame being searched that reads the selector's
    /// captured local (`item` false) or the row's item (`item` true)
    /// through `path`.
    const Bind = struct { local: u32, item: bool, path: Path };

    const Parent = struct { inst: u32 = none, pos: u32 = 0 };

    const Hunt = struct {
        /// The input's path through its captured local.
        target: Path,
        /// The list key's path through the item.
        key: Path,
        /// How the comparisons seen so far compare: null before the first.
        strict: ?bool = null,
        /// The constructor they compare against, when not strict.
        ctor: ?Inst.Index = null,
        /// Frames searched, bounded so a deep or recursive helper chain
        /// gives up rather than costs.
        frames: u32 = 0,
    };

    const max_frames = 64;
    const max_depth = 8;

    fn selectors(b: *Builder) Allocator.Error!void {
        if (b.in.comparison == null) return;
        const bir_ = b.bir();
        for (b.fors.items) |f| {
            const row_index = @backingInt(f.row);
            const row = &b.tree_rows.items[row_index];
            if (row.kind != .markup or row.inputs.len == 0) continue;
            const key: Path = switch (f.mode) {
                .reference => .{},
                .key => b.keyPath(f.key orelse continue) orelse continue,
                else => continue,
            };
            const source = b.row_sources.items[row_index];
            const decl = b.declOf(source.function.int()) orelse continue;
            const lambda = bir_.instData(source.function);
            const params = bir_.extraSlice(bir_.subRange(@fromBackingInt(@intCast(lambda.lhs))), Inst.Index);
            if (params.len == 0) continue;
            // The row function's instructions: the run from the lowest its
            // operands reach to the function itself, as `readsOnly` finds
            // an expression's, so an operand the walk did not know is
            // still searched.
            var walked: std.ArrayList(u32) = .empty;
            try b.subtree(source.function, &walked);
            var lo = source.function.int();
            for (walked.items) |i| lo = @min(lo, i);
            var frame: std.ArrayList(u32) = .empty;
            for (lo..source.function.int() + 1) |i| try frame.append(b.arena, @intCast(i));
            for (0..row.inputs.len) |k| {
                const record = switch (b.values.items[row.inputs.start + k]) {
                    .input => |r| r,
                    else => continue,
                };
                const input = bir_.extraData(record, Bir.MarkupInput);
                var target: Path = .{};
                for (0..input.len) |j| target = target.append(b.inputLink(input.link(j))) orelse break;
                if (target.len != input.len) continue;
                var env: std.ArrayList(Bind) = .empty;
                try env.append(b.arena, .{ .local = input.local, .item = false, .path = .{} });
                _ = try b.bindPattern(&env, decl, params[0].int(), true, .{});
                var search: Hunt = .{ .target = target, .key = key };
                if (!try b.hunt(&search, decl, frame.items, env.items, 0)) continue;
                if (search.strict == null) continue;
                const probe = try b.value(.{ .probe = .{
                    .input = record,
                    .ctor = if (search.ctor) |c| c.toOptional() else .none,
                } });
                row.selector = .{ .input = @intCast(k), .probe = probe };
                break;
            }
        }
    }

    fn inputLink(b: *const Builder, link: u32) Link {
        if (link & Bir.tuple_link != 0) return tuple_bit | (link & ~Bir.tuple_link);
        return @backingInt(b.bir().symbols[link]);
    }

    /// The declaration an instruction belongs to.
    fn declOf(b: *const Builder, inst: u32) ?u32 {
        for (b.bir().decls, 0..) |d, i| {
            if (d.inst_start.int() <= inst and inst < d.inst_end.int()) return @intCast(i);
        }
        return null;
    }

    /// A key function's path through its item: `\r -> r.a.b`, or `.a`.
    fn keyPath(b: *Builder, v: m.Value.Index) ?Path {
        const bir_ = b.bir();
        const inst = switch (b.values.items[@backingInt(v)]) {
            .inst => |i| i,
            else => return null,
        };
        if (bir_.instTag(inst) != .lambda) return null;
        const d = bir_.instData(inst);
        const params = bir_.extraSlice(bir_.subRange(@fromBackingInt(@intCast(d.lhs))), Inst.Index);
        if (params.len != 1 or bir_.instTag(params[0]) != .pat_var) return null;
        const env = [_]Bind{.{ .local = bir_.instData(params[0]).lhs, .item = true, .path = .{} }};
        return b.itemPath(d.rhs, &env);
    }

    /// The path through the row's item `inst` reads — a local bound to it,
    /// then field and tuple accesses — or null when it reads anything else.
    fn itemPath(b: *const Builder, inst: u32, env: []const Bind) ?Path {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        var links: [max_links]Link = undefined;
        var n: usize = 0;
        var cur = inst;
        while (true) : (cur = datas[cur].lhs) {
            const link: Link = switch (tags[cur]) {
                .field_access => @backingInt(bir_.symbols[datas[cur].rhs]),
                .tuple_index => tuple_bit | datas[cur].rhs,
                else => break,
            };
            if (n == max_links) return null;
            links[n] = link;
            n += 1;
        }
        if (tags[cur] != .local) return null;
        const bind = for (env) |e| {
            if (e.local == datas[cur].lhs) break e;
        } else return null;
        if (!bind.item) return null;
        var path = bind.path;
        while (n > 0) {
            n -= 1;
            path = path.append(links[n]) orelse return null;
        }
        return path;
    }

    /// Bind the locals `pattern` (of declaration `decl`) binds to `path`
    /// through the item or the captured local. False for a pattern whose
    /// locals it cannot follow; an item's are then simply not bound, so
    /// no comparison against them is its key.
    fn bindPattern(b: *Builder, env: *std.ArrayList(Bind), decl: u32, pattern: u32, item: bool, path: Path) Allocator.Error!bool {
        const bir_ = b.bir();
        const d = bir_.instData(@fromBackingInt(@intCast(pattern)));
        switch (bir_.instTag(@fromBackingInt(@intCast(pattern)))) {
            .pat_var => try env.append(b.arena, .{ .local = d.lhs, .item = item, .path = path }),
            .pat_wild => {},
            .pat_record => {
                const base = bir_.decls[decl].locals_start;
                for (bir_.extraSlice(Bir.inlineRange(d), u32)) |local| {
                    if (base + local >= bir_.locals.len) return item;
                    const name = bir_.locals[base + local].name.unwrap() orelse return item;
                    const field = path.append(@backingInt(bir_.symbols[name])) orelse return item;
                    try env.append(b.arena, .{ .local = local, .item = item, .path = field });
                }
            },
            else => return item,
        }
        return true;
    }

    /// Every instruction's parent in declaration `decl`, and the operand
    /// position it has there.
    /// `effectStatements` of declaration `decl`, once.
    fn statementsOf(b: *Builder, decl: u32) Allocator.Error!*const Statements {
        if (b.statement_maps.len == 0) {
            b.statement_maps = try b.arena.alloc(?Statements, b.bir().decls.len);
            @memset(b.statement_maps, null);
        }
        if (b.statement_maps[decl] == null) {
            // The declaration's body, and each `view` lambda's in it.
            const d = b.bir().decls[decl];
            var s: Statements = .{ .start = d.inst_start.int(), .set = try std.DynamicBitSetUnmanaged.initEmpty(b.arena, d.inst_end.int() - d.inst_start.int()) };
            if (b.view_bodies == null) b.view_bodies = try viewBodies(b.arena, b.bir(), b.in.interner);
            if (d.body.unwrap()) |body| s.set.setUnion((try effectStatements(b.arena, b.bir(), b.in.dispatch, d, body)).set);
            for (b.view_bodies.?) |body| {
                if (body.int() < d.inst_start.int() or body.int() >= d.inst_end.int() or d.body.unwrap() == body) continue;
                s.set.setUnion((try effectStatements(b.arena, b.bir(), b.in.dispatch, d, body)).set);
            }
            b.statement_maps[decl] = s;
        }
        return &b.statement_maps[decl].?;
    }

    fn parentsOf(b: *Builder, decl: u32) Allocator.Error![]const Parent {
        if (b.parent_maps.len == 0) {
            b.parent_maps = try b.arena.alloc(?[]const Parent, b.bir().decls.len);
            @memset(b.parent_maps, null);
        }
        if (b.parent_maps[decl]) |p| return p;
        const d = b.bir().decls[decl];
        const base = d.inst_start.int();
        const map = try b.arena.alloc(Parent, d.inst_end.int() - base);
        @memset(map, .{});
        var found: std.ArrayList(u32) = .empty;
        for (base..d.inst_end.int()) |i| {
            found.clearRetainingCapacity();
            try b.operands(@intCast(i), &found);
            for (found.items, 0..) |o, pos| {
                if (o >= base and o < d.inst_end.int()) map[o - base] = .{ .inst = @intCast(i), .pos = @intCast(pos) };
            }
        }
        b.parent_maps[decl] = map;
        return map;
    }

    /// Whether every read of the selector in `insts` (of `decl`, its
    /// locals bound by `env`) is a comparison with the list key.
    fn hunt(b: *Builder, h: *Hunt, decl: u32, insts: []const u32, env: []const Bind, depth: u32) Allocator.Error!bool {
        h.frames += 1;
        if (depth > max_depth or h.frames > max_frames) return false;
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const parents = try b.parentsOf(decl);
        const base = bir_.decls[decl].inst_start.int();
        for (insts) |i| {
            if (tags[i] != .local) continue;
            const bind = for (env) |e| {
                if (e.local == datas[i].lhs) break e;
            } else continue;
            if (bind.item) continue;
            // Up through the accesses, to where the value read is used.
            var top = i;
            var path = bind.path;
            while (true) {
                const p = parents[top - base];
                if (p.inst == none or p.pos != 0) break;
                path = switch (tags[p.inst]) {
                    .field_access => path.append(@backingInt(bir_.symbols[datas[p.inst].rhs])),
                    .tuple_index => path.append(tuple_bit | datas[p.inst].rhs),
                    else => break,
                } orelse return false;
                top = p.inst;
            }
            const at = parents[top - base];
            const shorter = @min(path.len, h.target.len);
            if (!std.mem.eql(Link, path.slice()[0..shorter], h.target.slice()[0..shorter])) continue;
            if (path.len > h.target.len) return false;
            if (at.inst == none) return false;
            if (path.len == h.target.len and tags[at.inst] == .method_call) {
                if (!b.compared(h, at, env)) return false;
            } else if (!try b.passed(h, at, path, env, depth)) return false;
        }
        return true;
    }

    /// The selector's read is operand `at.pos` of `at.inst`: an `==` or
    /// `/=` against the list key.
    fn compared(b: *Builder, h: *Hunt, at: Parent, env: []const Bind) bool {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        if (tags[at.inst] != .method_call or at.pos > 1) return false;
        const d = datas[at.inst];
        const mc = bir_.extraData(@fromBackingInt(@intCast(d.rhs)), Bir.MethodCall);
        if (mc.origin != .eq and mc.origin != .neq) return false;
        const args = bir_.extraSlice(.{ .start = mc.args_start, .end = mc.args_end }, Inst.Index);
        if (args.len != 1) return false;
        const other: u32 = if (at.pos == 0) args[0].int() else d.lhs;
        const c = b.in.comparison.?;
        const operand: u32 = switch (c.classify(c.ctx, @fromBackingInt(@intCast(at.inst)), @fromBackingInt(@intCast(other)))) {
            .none => return false,
            .strict => blk: {
                if (h.strict == false) return false;
                h.strict = true;
                break :blk other;
            },
            .ctor => |ctor| blk: {
                if (h.strict == true or tags[other] != .call or datas[other].lhs != ctor.int()) return false;
                const fields = bir_.extraSlice(bir_.subRange(@fromBackingInt(@intCast(datas[other].rhs))), Inst.Index);
                if (fields.len != 1) return false;
                if (h.ctor) |first| {
                    if (tags[first.int()] != tags[ctor.int()] or datas[first.int()].lhs != datas[ctor.int()].lhs or
                        datas[first.int()].rhs != datas[ctor.int()].rhs) return false;
                } else h.ctor = ctor;
                h.strict = false;
                break :blk fields[0].int();
            },
        };
        const key = b.itemPath(operand, env) orelse return false;
        return key.eql(h.key);
    }

    /// A read of a record holding the selector is argument `at.pos` of
    /// `at.inst`: a saturated call of a function of this module, whose
    /// body is searched with its parameters bound.
    fn passed(b: *Builder, h: *Hunt, at: Parent, path: Path, env: []const Bind, depth: u32) Allocator.Error!bool {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        if (tags[at.inst] != .call or at.pos == 0) return false;
        const callee = datas[at.inst].lhs;
        if (tags[callee] != .top) return false;
        const f = datas[callee].lhs;
        if (f >= bir_.decls.len) return false;
        const fd = bir_.decls[f];
        if (fd.kind != .value) return false;
        const args = bir_.extraSlice(bir_.subRange(@fromBackingInt(@intCast(datas[at.inst].rhs))), Inst.Index);
        const params = bir_.extraSlice(.{ .start = fd.params_start, .end = fd.params_end }, Inst.Index);
        if (args.len != params.len or at.pos - 1 >= params.len) return false;
        var inner: std.ArrayList(Bind) = .empty;
        for (args, params, 0..) |arg, param, k| {
            if (k == at.pos - 1) {
                if (!try b.bindPattern(&inner, f, param.int(), false, path)) return false;
            } else if (b.itemPath(arg.int(), env)) |through| {
                _ = try b.bindPattern(&inner, f, param.int(), true, through);
            }
        }
        var body: std.ArrayList(u32) = .empty;
        for (fd.inst_start.int()..fd.inst_end.int()) |i| try body.append(b.arena, @intCast(i));
        return b.hunt(h, f, body.items, inner.items, depth + 1);
    }

    // ---- What a root's values read (boundary.md §9.4.6, 1.5) -------------
    //
    // A value of an `expression` root reads each local of its declaration
    // that one of its instructions uses and binds outside it, through a
    // path: the chain of field accesses and tuple indices the use is the
    // target of, or — where the use is an argument of a call of a top-level
    // function of this module — what that function's summary says its body
    // reads of the parameter, by the same rule, iterated to a fixpoint;
    // every other use reads the local whole (language.md §11.9's analysis,
    // which `bir/Lower.zig` makes for a row's inputs, made here for every
    // value). A local function is itself a local, so a value calling one
    // reads it whole. The slots that evaluate nothing read what they spell:
    // a capture its local, an input or a probe its path, a class list and
    // a helper call what their values read.

    const Reads = struct {
        value_reads: []const m.Range,
        read_sets: []const u32,
        every_render: []const bool,
        value_paths: []const u32,
        root_decls: []const u32,
        groupable: []const bool,
        moved_lets: []const MovedLet,
        let_readers: []const m.Range,
        let_reader_values: []const m.Value.Index,
    };

    /// A `let` moved into a root: its local, its `let_def`, its expression
    /// and the paths that expression reads.
    const Moved = struct { local: u32, def: u32, inst: Inst.Index, reads: std.ArrayList(Read) = .empty };

    /// Per function of the module the analysis reached, per parameter, the
    /// paths its body reads it through (relative to the parameter).
    const Summaries = struct {
        /// Per declaration of the module, its parameters' paths, once the
        /// analysis reached it.
        of: []?[]std.ArrayList(Read),
        /// The declarations reached, in the order they were.
        reached: std.ArrayList(u32) = .empty,

        fn reach(sm: *Summaries, a: Allocator, f: u32, params: u32) Allocator.Error![]std.ArrayList(Read) {
            if (sm.of[f]) |x| return x;
            const fresh = try a.alloc(std.ArrayList(Read), params);
            for (fresh) |*x| x.* = .empty;
            sm.of[f] = fresh;
            try sm.reached.append(a, f);
            return fresh;
        }
    };

    fn rootReads(b: *Builder) Allocator.Error!Reads {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const root_count = b.roots.len;
        const root_decls = try b.arena.alloc(u32, root_count);
        const groupable = try b.arena.alloc(bool, root_count);
        @memset(groupable, false);
        // Every value slot added below is past the roots' own.
        var per_value: std.ArrayList(std.ArrayList(Read)) = .empty;
        try per_value.resize(b.arena, b.values.items.len);
        for (per_value.items) |*x| x.* = .empty;
        var every: std.ArrayList(bool) = .empty;
        try every.resize(b.arena, b.values.items.len);
        @memset(every.items, false);
        // Per value, the path it is exactly, when it is one.
        const exact = try b.arena.alloc(?Read, b.values.items.len);
        @memset(exact, null);
        var summaries: Summaries = .{ .of = try b.arena.alloc(?[]std.ArrayList(Read), bir_.decls.len) };
        @memset(summaries.of, null);
        const moved = try b.arena.alloc([]Moved, root_count);
        for (moved) |*x| x.* = &.{};
        // Each root's declaration, whether its values hold a `?`, and the
        // values evaluated on every render. Markup nested in a value that a
        // render skips is kept current by the runtime (`Rt.restate`,
        // backend.md §15.4), not by evaluating the value again.
        var bad_decls = try std.DynamicBitSetUnmanaged.initEmpty(b.arena, bir_.decls.len);
        for (b.roots, 0..) |*root, ri| {
            const inst = b.root_insts.items[ri];
            root_decls[ri] = if (inst == none) none else (b.declOf(inst) orelse none);
            const grouped_root = b.groupedRoot(root.kind);
            // Ordinary rows also need their every-render facts, even
            // though only parameterised rows use grouped input templates.
            if ((!grouped_root and root.kind != .row_markup) or root_decls[ri] == none) continue;
            var ok = true;
            for (0..root.values.len) |k| {
                const v = root.values.start + k;
                every.items[v] = switch (b.values.items[v]) {
                    .inst => |vi| blk: {
                        const lo = try b.runStart(vi);
                        for (lo..vi.int() + 1) |i| if (tags[i] == .@"try") {
                            ok = false;
                        };
                        break :blk b.effectful(vi);
                    },
                    .call => |c| blk: {
                        if (b.effectful(c.inst)) break :blk true;
                        for (0..c.args.len) |j| if (every.items[c.args.start + j]) break :blk true;
                        break :blk false;
                    },
                    .entries => |range| blk: {
                        for (b.entries.items[range.start..][0..range.len]) |e| {
                            if (e.value.dynamic) |dv| if (every.items[@backingInt(dv)]) break :blk true;
                        }
                        break :blk false;
                    },
                    else => false,
                };
            }
            groupable[ri] = grouped_root and ok;
            if (grouped_root and !ok) bad_decls.set(root_decls[ri]);
        }
        // One answer per declaration: a root inside another's value, or in
        // a `let` moved into another, is lowered with it.
        for (b.roots, 0..) |root, ri| {
            if (root.kind == .expression and root_decls[ri] != none and bad_decls.isSet(root_decls[ri])) groupable[ri] = false;
        }

        // The `let`s each root takes: only a root inside no other root's
        // value takes any, and a `let` two roots could take goes to the
        // first in instruction order — the innermost, since a root nested
        // in another's `let` comes before it. One owner per `let`.
        var in_value = try std.DynamicBitSetUnmanaged.initEmpty(b.arena, bir_.insts.len);
        for (b.roots) |root| {
            if (root.kind != .expression) continue;
            for (0..root.values.len) |k| switch (b.values.items[root.values.start + k]) {
                .inst => |vi| in_value.setRangeValue(.{ .start = try b.runStart(vi), .end = vi.int() + 1 }, true),
                else => {},
            };
        }
        var owned = try std.DynamicBitSetUnmanaged.initEmpty(b.arena, bir_.insts.len);
        // Per declaration, how many of its roots may take `let`s: with two,
        // a `let` no code reads may go to either (`movedLets`). A root in a
        // branch's arm has the choice beside it, which runs such a `let` as
        // a statement (`Lower.armStatements`), however many arms are roots. Asked of
        // the code alone, never of the demands, so the checker's tree, built
        // with none, counts the same.
        const takers = try b.arena.alloc(u32, bir_.decls.len);
        @memset(takers, 0);
        for (b.roots, 0..) |root, ri| {
            if (root.kind != .expression or root_decls[ri] == none) continue;
            const inst = b.root_insts.items[ri];
            if (in_value.isSet(inst)) continue;
            if (try b.takesLets(root_decls[ri], inst)) takers[root_decls[ri]] += 1;
        }
        for (b.roots, 0..) |root, ri| {
            if (root.kind != .expression or root_decls[ri] == none) continue;
            const inst = b.root_insts.items[ri];
            if (in_value.isSet(inst)) continue;
            const in_arm = try b.inArm(root_decls[ri], inst);
            const all = try b.movedLets(&summaries, root_decls[ri], root, inst, takers[root_decls[ri]] > 1 or in_arm, in_arm);
            var mine: std.ArrayList(Moved) = .empty;
            for (all) |mv| {
                if (owned.isSet(mv.def)) continue;
                owned.set(mv.def);
                try mine.append(b.arena, mv);
            }
            moved[ri] = mine.items;
        }
        if (std.debug.runtime_safety) try b.checkOwned(root_decls, moved);

        // What each value reads, through the `let`s its own root took.
        for (b.roots, 0..) |root, ri| {
            if (!b.groupedRoot(root.kind) or root_decls[ri] == none) continue;
            const decl = root_decls[ri];
            for (0..root.values.len) |k| {
                const v = root.values.start + k;
                switch (b.values.items[v]) {
                    .inst => |vi| {
                        try b.instReads(&summaries, decl, vi, try b.runStart(vi), &per_value.items[v]);
                        exact[v] = b.exactPath(decl, vi, moved[ri]);
                    },
                    .capture => |local| try addRead(b.arena, &per_value.items[v], .{ .local = local }),
                    .input => |record| try addRead(b.arena, &per_value.items[v], b.readOfInput(record)),
                    .probe => |probe| try addRead(b.arena, &per_value.items[v], b.readOfInput(probe.input)),
                    .entries => |range| for (b.entries.items[range.start..][0..range.len]) |e| {
                        if (e.value.dynamic) |dv| for (per_value.items[@backingInt(dv)].items) |r| try addRead(b.arena, &per_value.items[v], r);
                    },
                    .call => |c| for (0..c.args.len) |j| {
                        for (per_value.items[c.args.start + j].items) |r| try addRead(b.arena, &per_value.items[v], r);
                    },
                    else => {},
                }
                try substitute(b.arena, moved[ri], &per_value.items[v]);
            }
        }

        // The reads, and the inputs they are through, each a slot of its
        // root, distinct, in first-use order.
        var value_reads = try b.arena.alloc(m.Range, b.values.items.len);
        @memset(value_reads, .{ .start = 0, .len = 0 });
        var read_sets: std.ArrayList(u32) = .empty;
        // Per value of a root, the read it is exactly, plus one.
        const paths_at = try b.arena.alloc(u32, b.values.items.len);
        @memset(paths_at, 0);
        // Each let slot's reads, in slot order, and the lets moved.
        var let_reads: std.ArrayList(m.Range) = .empty;
        var moved_lets: std.ArrayList(MovedLet) = .empty;
        for (b.roots, 0..) |*root, ri| {
            if (!b.groupedRoot(root.kind) or root_decls[ri] == none) continue;
            var distinct: std.ArrayList(Read) = .empty;
            var locals: std.ArrayList(u32) = .empty;
            var position: std.AutoHashMapUnmanaged([2 + Bir.max_input_links]u32, u32) = .empty;
            const decl_locals = bir_.decls[root_decls[ri]].locals_end - bir_.decls[root_decls[ri]].locals_start;
            const seen_locals = try b.arena.alloc(bool, decl_locals);
            @memset(seen_locals, false);
            var all_reads: std.ArrayList([]const Read) = .empty;
            for (moved[ri]) |mv| try all_reads.append(b.arena, mv.reads.items);
            for (0..root.values.len) |k| try all_reads.append(b.arena, per_value.items[root.values.start + k].items);
            for (all_reads.items) |list| for (list) |r| {
                const gop = try position.getOrPut(b.arena, r.key());
                if (!gop.found_existing) {
                    gop.value_ptr.* = @intCast(distinct.items.len);
                    try distinct.append(b.arena, r);
                }
                if (r.local >= seen_locals.len) {
                    if (std.mem.indexOfScalar(u32, locals.items, r.local) == null) try locals.append(b.arena, r.local);
                } else if (!seen_locals[r.local]) {
                    seen_locals[r.local] = true;
                    try locals.append(b.arena, r.local);
                }
            };
            // A local a value names but reads nothing of — the argument of a
            // same-module function whose body never reads that parameter,
            // `{Html.map (child model.a) Set}` with `child k = <i>x</i>` —
            // is still evaluated where the value is, so it is an input too,
            // after the ones read, with no read of its own: what the root
            // binds is every local its values name (backend.md §15.4,
            // amended 2026-12-26). A `let` the root took binds itself, and
            // what its expression names is asked instead.
            {
                const tags_ = bir_.insts.items(.tag);
                const datas_ = bir_.insts.items(.data);
                const dl = bir_.decls[root_decls[ri]];
                // A `let` the root takes is bound in it: never an input.
                for (moved[ri]) |mv| if (mv.local < seen_locals.len) {
                    seen_locals[mv.local] = true;
                };
                var runs: std.ArrayList([2]u32) = .empty;
                for (moved[ri]) |mv| try runs.append(b.arena, .{ try b.runStart(mv.inst), mv.inst.int() });
                for (0..root.values.len) |k| switch (b.values.items[root.values.start + k]) {
                    .inst => |vi| try runs.append(b.arena, .{ try b.runStart(vi), vi.int() }),
                    else => {},
                };
                for (runs.items) |run| for (run[0]..run[1] + 1) |at| {
                    if (tags_[at] != .local) continue;
                    const local = datas_[at].lhs;
                    if (local >= seen_locals.len or seen_locals[local]) continue;
                    const binder = bir_.locals[dl.locals_start + local].inst.int();
                    if (binder >= run[0] and binder <= run[1]) continue;
                    seen_locals[local] = true;
                    try locals.append(b.arena, local);
                };
            }
            const inputs_start: u32 = @intCast(b.values.items.len);
            for (locals.items) |local| _ = try b.value(.{ .capture = local });
            const reads_start: u32 = @intCast(b.values.items.len);
            for (distinct.items) |r| _ = try b.value(.{ .read = r });
            const lets_start: u32 = @intCast(b.values.items.len);
            for (moved[ri]) |mv| {
                _ = try b.value(.{ .let_value = .{ .local = mv.local, .inst = mv.inst } });
                const start: u32 = @intCast(read_sets.items.len);
                for (mv.reads.items) |r| try read_sets.append(b.arena, position.get(r.key()).?);
                try let_reads.append(b.arena, .{ .start = start, .len = @as(u32, @intCast(read_sets.items.len)) - start });
                try moved_lets.append(b.arena, .{ .def = mv.def, .root = @intCast(ri) });
            }
            root.inputs = .{ .start = inputs_start, .len = @intCast(locals.items.len) };
            root.reads = .{ .start = reads_start, .len = @intCast(distinct.items.len) };
            root.lets = .{ .start = lets_start, .len = @intCast(moved[ri].len) };
            for (0..root.values.len) |k| {
                const v = root.values.start + k;
                const start: u32 = @intCast(read_sets.items.len);
                for (per_value.items[v].items) |r| try read_sets.append(b.arena, position.get(r.key()).?);
                if (exact[v]) |r| if (position.get(r.key())) |at| {
                    paths_at[v] = at + 1;
                };
                value_reads[v] = .{ .start = start, .len = @as(u32, @intCast(read_sets.items.len)) - start };
            }
        }
        // The slots just added read nothing of their own.
        const grown = try b.arena.alloc(m.Range, b.values.items.len);
        @memset(grown, .{ .start = 0, .len = 0 });
        @memcpy(grown[0..value_reads.len], value_reads);
        value_reads = grown;
        var at_let: usize = 0;
        for (b.roots) |root| for (0..root.lets.len) |k| {
            value_reads[root.lets.start + k] = let_reads.items[at_let];
            at_let += 1;
        };
        std.mem.sort(MovedLet, moved_lets.items, {}, struct {
            fn lessThan(_: void, x: MovedLet, y: MovedLet) bool {
                return x.def < y.def;
            }
        }.lessThan);
        const let_readers, const let_reader_values = try b.letReaders(moved, root_decls);
        const value_paths = try b.arena.alloc(u32, b.values.items.len);
        @memset(value_paths, 0);
        @memcpy(value_paths[0..paths_at.len], paths_at);
        const every_all = try b.arena.alloc(bool, b.values.items.len);
        @memset(every_all, false);
        @memcpy(every_all[0..every.items.len], every.items);
        return .{
            .value_reads = value_reads,
            .read_sets = read_sets.items,
            .every_render = every_all,
            .value_paths = value_paths,
            .root_decls = root_decls,
            .groupable = groupable,
            .moved_lets = moved_lets.items,
            .let_readers = let_readers,
            .let_reader_values = let_reader_values,
        };
    }

    /// Per value, what its expression holds (`Tree.value_shapes`): an
    /// instruction's or a call's run, a `case` or a lambda in it, and for a
    /// call, whether its callee is a top-level function of this module.
    fn valueShapes(b: *Builder) Allocator.Error![]const m.ValueShape {
        const tags = b.bir().insts.items(.tag);
        const out = try b.arena.alloc(m.ValueShape, b.values.items.len);
        for (out, b.values.items) |*x, v| {
            x.* = .{};
            const top: Inst.Index = switch (v) {
                .inst => |i| i,
                .call => |c| blk: {
                    x.own_call = switch (b.values.items[c.callee]) {
                        .callee => |ci| tags[ci.int()] == .top,
                        else => true,
                    };
                    break :blk c.inst;
                },
                else => continue,
            };
            for (try b.runStart(top)..top.int() + 1) |i| switch (tags[i]) {
                .case => x.branch = true,
                .lambda => x.lambda = true,
                else => {},
            };
        }
        return out;
    }

    /// Per root, whether it may be the markup of a program's `view`
    /// (`Tree.program_views`, `programViewMarkup`).
    fn programViews(b: *Builder) Allocator.Error![]const bool {
        const marks = try programViewMarkup(b.arena, b.bir(), b.in.interner);
        const out = try b.arena.alloc(bool, b.roots.len);
        for (out, 0..) |*x, ri| {
            const inst = b.root_insts.items[ri];
            x.* = inst != none and containsSorted(marks, inst);
        }
        return out;
    }

    /// Per value that is a root's moved `let` (`Root.lets`), the values of
    /// the root (`Root.values`) that read it, directly or through a later
    /// moved `let` (`Tree.letReaders`, interface 1.50), as ranges of the
    /// second list. Every use of a moved `let` is in a value of its root or
    /// in another moved `let`'s expression (`movedLets`), so these are all
    /// of its readers: a `.local` in a value's run, or a value that
    /// captures the local whole. A hole's call is not one: its arguments
    /// are (`Value.call`). A value with no instruction of its own reads
    /// every `let`, as `Lower.valueReadsLet` answers.
    fn letReaders(b: *Builder, moved: []const []Moved, root_decls: []const u32) Allocator.Error!struct { []const m.Range, []const m.Value.Index } {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const ranges = try b.arena.alloc(m.Range, b.values.items.len);
        @memset(ranges, .{ .start = 0, .len = 0 });
        var out: std.ArrayList(m.Value.Index) = .empty;
        for (b.roots, 0..) |root, ri| {
            const mv = moved[ri];
            if (mv.len == 0 or root_decls[ri] == none) continue;
            std.debug.assert(root.lets.len == mv.len);
            const d = bir_.decls[root_decls[ri]];
            const n_locals = d.locals_end - d.locals_start;
            const of_local = try b.arena.alloc(u32, n_locals);
            @memset(of_local, none);
            for (mv, 0..) |x, k| of_local[x.local] = @intCast(k);
            const nv = root.values.len;
            const sets = try b.arena.alloc(std.DynamicBitSetUnmanaged, mv.len);
            for (sets) |*set| set.* = try .initEmpty(b.arena, nv);
            for (0..nv) |vk| {
                const top: Inst.Index = switch (b.values.items[root.values.start + vk]) {
                    .inst => |x| x,
                    // A call's arguments are values of their own, which
                    // read what it reads; its callee reads nothing.
                    .call => continue,
                    // A value of no instruction of its own (a capture, a
                    // path, a probe, entries, a constant, a callee) reads
                    // every `let`, as `Lower`'s `valueReadsLet` answers for
                    // it: a superset of what a lowering asks.
                    .let_value => continue,
                    else => {
                        for (sets) |*set| set.set(vk);
                        continue;
                    },
                };
                for (try b.runStart(top)..top.int() + 1) |i| {
                    if (tags[i] != .local) continue;
                    const local = datas[i].lhs;
                    if (local < n_locals and of_local[local] != none) sets[of_local[local]].set(vk);
                }
            }
            // A `let` reads only earlier ones: from the last, each one's
            // readers are final before an earlier one takes them.
            const order = try b.arena.alloc(u32, mv.len);
            for (order, 0..) |*o, k| o.* = @intCast(k);
            std.mem.sort(u32, order, mv, struct {
                fn lessThan(f: []const Moved, x: u32, y: u32) bool {
                    return f[x].def < f[y].def;
                }
            }.lessThan);
            var j = order.len;
            while (j > 0) {
                j -= 1;
                const at = order[j];
                for (try b.runStart(mv[at].inst)..mv[at].inst.int() + 1) |i| {
                    if (tags[i] != .local) continue;
                    const local = datas[i].lhs;
                    if (local >= n_locals or of_local[local] == none or of_local[local] == at) continue;
                    sets[of_local[local]].setUnion(sets[at]);
                }
            }
            for (sets, 0..) |set, k| {
                const start: u32 = @intCast(out.items.len);
                var it = set.iterator(.{});
                while (it.next()) |vk| try out.append(b.arena, @fromBackingInt(@intCast(root.values.start + vk)));
                ranges[root.lets.start + k] = .{ .start = start, .len = @as(u32, @intCast(out.items.len)) - start };
            }
        }
        return .{ ranges, out.items };
    }

    /// Replace each read through a moved `let`'s local by what that `let`
    /// reads.
    fn substitute(a: Allocator, moved: []const Moved, set: *std.ArrayList(Read)) Allocator.Error!void {
        if (moved.len == 0) return;
        var through = false;
        for (set.items) |r| for (moved) |mv| {
            if (r.local == mv.local) through = true;
        };
        if (!through) return;
        const old = try a.dupe(Read, set.items);
        set.clearRetainingCapacity();
        for (old) |r| {
            const mv = for (moved) |x| {
                if (x.local == r.local) break x;
            } else {
                try addRead(a, set, r);
                continue;
            };
            for (mv.reads.items) |q| try addRead(a, set, q);
        }
    }

    /// The constant `let`s of declaration `decl` that only root `root`
    /// (at instruction `root_inst`) reads — every use of each inside one of
    /// the root's values, or inside another such `let`'s expression — when
    /// the `let` binds no function, its expression holds no `?`, has no
    /// effect but `Debug`'s, and no function lies
    /// between it and the root. In source order, each with what it reads, a
    /// `let` it uses replaced by what that one reads. Linear in the
    /// declaration: a `let` reads only earlier ones, so whether one is kept
    /// is decided after every later one, in one pass from the last.
    fn movedLets(b: *Builder, summaries: *Summaries, decl: u32, root: m.Root, root_inst: u32, siblings: bool, in_arm: bool) Allocator.Error![]Moved {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const d = bir_.decls[decl];
        const start = d.inst_start.int();
        const len = d.inst_end.int() - start;
        // The root's own value runs, as a set of the declaration's
        // instructions.
        var mine = try std.DynamicBitSetUnmanaged.initEmpty(b.arena, len);
        var any = false;
        for (0..root.values.len) |k| switch (b.values.items[root.values.start + k]) {
            .inst => |vi| {
                mine.setRangeValue(.{ .start = (try b.runStart(vi)) - start, .end = vi.int() + 1 - start }, true);
                any = true;
            },
            else => {},
        };
        if (!any) return &.{};
        const parents = try b.parentsOf(decl);
        if (!try b.takesLets(decl, root_inst)) return &.{};
        var found: std.ArrayList(Moved) = .empty;
        var runs: std.ArrayList(u32) = .empty;
        const locals = bir_.locals[d.locals_start..d.locals_end];
        for (locals, 0..) |local, li| {
            if (local.kind != .let) continue;
            const def = local.inst.int();
            if (def < start or def >= d.inst_end.int() or tags[def] != .let_def) continue;
            const payload = bir_.extraData(@fromBackingInt(@intCast(datas[def].lhs)), Bir.LetDef);
            if (payload.params_end != payload.params_start) continue;
            const rhs: Inst.Index = @fromBackingInt(@intCast(datas[def].rhs));
            if (tags[rhs.int()] == .lambda) continue;
            // A name for a markup root is never moved; a markup value is,
            // as any `let` (`findValueLets`).
            if (b.in.named_markup_lets and tags[rhs.int()] == .markup and !b.isValueLet(def)) continue;
            // Outside the root, and the root within its scope with no
            // function between.
            if (mine.isSet(def - start)) continue;
            const let_inst = parents[def - start].inst;
            if (let_inst == none or tags[let_inst] != .let) continue;
            var cur = root_inst;
            const reaches = while (true) {
                const p = parents[cur - start];
                if (p.inst == none) break false;
                if (p.inst == let_inst) break true;
                // A root in the `let`'s own expression evaluates when the
                // `let` does: it cannot evaluate the `let` too.
                if (p.inst == def) break false;
                if (tags[p.inst] == .lambda) break false;
                if (tags[p.inst] == .let_def) {
                    const pd = bir_.extraData(@fromBackingInt(@intCast(datas[p.inst].lhs)), Bir.LetDef);
                    if (pd.params_end != pd.params_start) break false;
                }
                cur = p.inst;
            };
            if (!reaches) continue;
            const lo = try b.runStart(rhs);
            var bad = false;
            for (lo..rhs.int() + 1) |i| if (tags[i] == .@"try") {
                bad = true;
            };
            if (bad or b.effectful(rhs)) continue;
            try found.append(b.arena, .{ .local = @intCast(li), .def = def, .inst = rhs });
            try runs.append(b.arena, lo);
        }
        if (found.items.len == 0) return &.{};
        // In definition order.
        const order = try b.arena.alloc(u32, found.items.len);
        for (order, 0..) |*o, k| o.* = @intCast(k);
        std.mem.sort(u32, order, found.items, struct {
            fn lessThan(f: []const Moved, x: u32, y: u32) bool {
                return f[x].def < f[y].def;
            }
        }.lessThan);
        // Per instruction, the candidate whose expression holds it; per
        // local, the candidate it is.
        const holder = try b.arena.alloc(u32, len);
        @memset(holder, none);
        for (order) |k| {
            @memset(holder[runs.items[k] - start .. found.items[k].inst.int() + 1 - start], k);
        }
        const of_local = try b.arena.alloc(u32, locals.len);
        @memset(of_local, none);
        for (found.items, 0..) |mv, k| of_local[mv.local] = @intCast(k);
        const kept = try b.arena.alloc(bool, found.items.len);
        @memset(kept, true);
        const statements = try b.statementsOf(decl);
        // Every use of each candidate, in one walk.
        var uses: std.ArrayList(std.ArrayList(u32)) = .empty;
        try uses.resize(b.arena, found.items.len);
        for (uses.items) |*u| u.* = .empty;
        for (start..d.inst_end.int()) |i| {
            if (tags[i] != .local) continue;
            const local = datas[i].lhs;
            if (local >= of_local.len or of_local[local] == none) continue;
            try uses.items[of_local[local]].append(b.arena, @intCast(i));
        }
        var j = order.len;
        while (j > 0) {
            j -= 1;
            const k = order[j];
            // In an arm, the branch's choice runs a `let` no code reads as
            // a statement (`Lower.armStatements`), before the root's `let`s
            // are evaluated; taken, it would let an earlier `let` move past
            // a write it makes in place (`writtenAfter`). It stays where it
            // is written (`browser-inline.md` §8.2, amended 2026-12-25).
            if (in_arm and uses.items[k].items.len == 0) {
                kept[k] = false;
                continue;
            }
            // A `let` whose only effect is `Debug`'s — the others are no
            // candidates — is evaluated where it is written when no code
            // reads it, or none but another such `let` at the top of the
            // body (`effectStatements`), or when the root is an arm's: a root evaluates the `let`s it took only
            // with a value that reads them, which an unread `let`, or an arm
            // not shown, never is, and the language evaluates it in every run
            // of its scope (language.md §6, *What
            // an optimiser may assume*; browser-inline.md §8.2, amended
            // 2026-12-26). It is the view's statement, or its slot.
            if (((in_arm or uses.items[k].items.len == 0) and b.impure(found.items[k].inst)) or statements.has(@fromBackingInt(found.items[k].def))) {
                kept[k] = false;
                continue;
            }
            for (uses.items[k].items) |u| {
                if (mine.isSet(u - start)) continue;
                const h = holder[u - start];
                // A `let` no code reads is kept without a reader, so every
                // root may take it, and the root that does evaluates it
                // nowhere. Where another root of the declaration may take it
                // first (`siblings`), it holds nothing it reads: a `let` it
                // reads taken into this root would be bound only here, and
                // read unbound where the other root's statement runs it
                // (`browser-inline.md` §8.2, amended 2026-12-25, *Every
                // binding evaluated once, its reads bound*).
                if (h == none or h == k or !kept[h] or (siblings and uses.items[h].items.len == 0)) {
                    kept[k] = false;
                    break;
                }
            }
            // The root evaluates its `let`s where it is: after every
            // instruction written below the `let`, but its later `let`s
            // and its values (`Evaluated`). None is moved past code that
            // may write in place what it reads (`writtenAfter`); one kept
            // where it is written keeps there, in turn, each earlier `let`
            // it reads.
            if (kept[k] and try b.writtenAfter(decl, runs.items[k], found.items[k].inst.int(), .{
                .mine = &mine,
                .holder = holder,
                .kept = kept,
                .found = found.items,
                .def = found.items[k].def,
            })) kept[k] = false;
        }
        var out: std.ArrayList(Moved) = .empty;
        for (order) |k| if (kept[k]) try out.append(b.arena, found.items[k]);
        if (std.debug.runtime_safety) try b.checkMoved(decl, &mine, out.items);
        // What each reads; a `let` it uses, what that one reads — final
        // already, since it comes before.
        for (out.items, 0..) |*mv, k| {
            try b.instReads(summaries, decl, mv.inst, try b.runStart(mv.inst), &mv.reads);
            try substitute(b.arena, out.items[0..k], &mv.reads);
        }
        return out.items;
    }

    /// Whether the root at `root_inst` of declaration `decl` is evaluated
    /// in an arm of a branch of its scope (a function's body is a scope of
    /// its own).
    fn inArm(b: *Builder, decl: u32, root_inst: u32) Allocator.Error!bool {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const start = bir_.decls[decl].inst_start.int();
        const parents = try b.parentsOf(decl);
        var cur = root_inst;
        while (true) {
            const p = parents[cur - start];
            if (p.inst == none) return false;
            switch (tags[p.inst]) {
                .lambda => return false,
                .branch, .case => return true,
                .let_def => {
                    const pd = bir_.extraData(@fromBackingInt(@intCast(datas[p.inst].lhs)), Bir.LetDef);
                    if (pd.params_end != pd.params_start) return false;
                },
                else => {},
            }
            cur = p.inst;
        }
    }

    /// Whether the root at `root_inst` of declaration `decl` may take
    /// `let`s (`movedLets`).
    fn takesLets(b: *Builder, decl: u32, root_inst: u32) Allocator.Error!bool {
        // A root in a `let`'s expression is evaluated where that `let` is,
        // so it takes none: each `let` it reads stays where it is written or
        // goes with that `let` to the root that takes it. A root it took
        // `let`s into would evaluate them where the root's enclosing root, or
        // the choice that runs the `let` as a statement, does not bind them,
        // or would run them a second time (`browser-inline.md` §8.2, amended
        // 2026-12-25, *Every binding evaluated once, its reads bound*). A
        // name for a markup root is entered where a hole reads it, and keeps
        // its `let`s as before, but for one no code reads: that is evaluated
        // nowhere, and a `let` its root took that a statement reads would be
        // bound nowhere. A function's body is a scope of its own.
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const d = bir_.decls[decl];
        const start = d.inst_start.int();
        const parents = try b.parentsOf(decl);
        {
            var cur = root_inst;
            while (true) {
                const p = parents[cur - start];
                if (p.inst == none) break;
                if (tags[p.inst] == .lambda) break;
                if (tags[p.inst] == .let_def) {
                    const pd = bir_.extraData(@fromBackingInt(@intCast(datas[p.inst].lhs)), Bir.LetDef);
                    if (pd.params_end != pd.params_start) break;
                    const named = b.in.named_markup_lets and tags[datas[p.inst].rhs] == .markup and !b.isValueLet(p.inst);
                    if (!named) return false;
                    const read = for (start..d.inst_end.int()) |i| {
                        if (tags[i] == .local and datas[i].lhs == pd.local) break true;
                    } else false;
                    if (!read) return false;
                }
                cur = p.inst;
            }
        }
        return true;
    }

    /// The other half of the invariant `checkMoved` checks, asked once each
    /// `let` two roots could take is the first one's (`rootReads`): every
    /// read of a `let` a root took is evaluated with the root — in its
    /// values, in a `let` it took too, or in a root those hold, with that
    /// root's `let`s. A `let` read elsewhere would be bound only in this
    /// root and read unbound there (`browser-inline.md` §8.2 and
    /// `backend.md` §4, amended 2026-12-25, *Every binding evaluated once,
    /// its reads bound*). A rule that breaks it stops a safe build here.
    fn checkOwned(b: *Builder, root_decls: []const u32, moved: []const []Moved) Allocator.Error!void {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const taken = try b.arena.alloc(bool, b.roots.len);
        for (b.roots, 0..) |root, ri| {
            if (moved[ri].len == 0) continue;
            const decl = root_decls[ri];
            const d = bir_.decls[decl];
            const start = d.inst_start.int();
            const end = d.inst_end.int();
            var scope = try std.DynamicBitSetUnmanaged.initEmpty(b.arena, end - start);
            @memset(taken, false);
            taken[ri] = true;
            try b.addEvaluated(&scope, start, root, moved[ri]);
            // Each root the scope holds is evaluated with it, and its own
            // `let`s with it.
            var changed = true;
            while (changed) {
                changed = false;
                for (b.roots, 0..) |inner, rj| {
                    if (taken[rj] or root_decls[rj] != decl) continue;
                    const at = b.root_insts.items[rj];
                    if (at < start or at >= end or !scope.isSet(at - start)) continue;
                    taken[rj] = true;
                    try b.addEvaluated(&scope, start, inner, moved[rj]);
                    changed = true;
                }
            }
            const locals = d.locals_end - d.locals_start;
            const is_moved = try b.arena.alloc(bool, locals);
            @memset(is_moved, false);
            for (moved[ri]) |mv| if (mv.local < locals) {
                is_moved[mv.local] = true;
            };
            for (start..end) |i| {
                if (tags[i] != .local) continue;
                const local = datas[i].lhs;
                if (local >= locals or !is_moved[local]) continue;
                if (!scope.isSet(i - start)) std.debug.panic("markup: a root took the `let` of local {d}, read at instruction {d} where the root does not evaluate it (browser-inline.md §8.2, amended 2026-12-25)", .{ local, i });
            }
        }
    }

    /// Into `scope`, a set of a declaration's instructions from `start`, the
    /// runs root `root` evaluates: its values' and its `let`s'.
    fn addEvaluated(b: *Builder, scope: *std.DynamicBitSetUnmanaged, start: u32, root: m.Root, lets: []const Moved) Allocator.Error!void {
        for (0..root.values.len) |k| switch (b.values.items[root.values.start + k]) {
            .inst => |vi| scope.setRangeValue(.{ .start = (try b.runStart(vi)) - start, .end = vi.int() + 1 - start }, true),
            else => {},
        };
        for (lets) |mv| scope.setRangeValue(.{ .start = (try b.runStart(mv.inst)) - start, .end = mv.inst.int() + 1 - start }, true);
    }

    /// The invariant of every `let` moved away from where it is written
    /// (`browser-inline.md` §8.2 and `backend.md` §4, amended 2026-12-25),
    /// checked of each root's moves as this pass decides them, before a
    /// `let` goes to an inner root: no demand of the declaration comes
    /// after a moved `let`'s expression but in the root's values or in a
    /// later `let` of the root's. (A demand inside a function above the
    /// `let` is not checked again.) A rule that moves a
    /// `let` past code that may write in place stops a safe build here.
    fn checkMoved(b: *Builder, decl: u32, mine: *const std.DynamicBitSetUnmanaged, moved: []const Moved) Allocator.Error!void {
        const all = b.in.demands orelse return;
        const d = b.bir().decls[decl];
        const start = d.inst_start.int();
        // The declaration's own demands, and each moved `let`'s run start
        // once: the check stays linear in the declaration per moved `let`.
        const demands = all[std.sort.lowerBound(u32, all, start, orderU32)..std.sort.lowerBound(u32, all, d.inst_end.int(), orderU32)];
        if (demands.len == 0) return;
        const starts = try b.arena.alloc(u32, moved.len);
        for (moved, starts) |mv, *s| s.* = try b.runStart(mv.inst);
        for (moved) |mv| {
            for (demands) |w| {
                if (w <= mv.inst.int() or mine.isSet(w - start)) continue;
                const later = for (moved, starts) |other, lo| {
                    if (other.def > mv.def and w >= lo and w <= other.inst.int()) break true;
                } else false;
                if (!later) std.debug.panic("markup: the `let` at instruction {d} is moved into a root past the demand at instruction {d} (browser-inline.md §8.2, amended 2026-12-25)", .{ mv.def, w });
            }
        }
    }

    /// What `writtenAfter` leaves out. The expressions of the later `let`s
    /// the root takes (`holder`, `kept`, `def`): every function that
    /// evaluates this `let` evaluates them after it, in source order. And
    /// the root's own values (`mine`, offsets from the declaration's first
    /// instruction): one may run before the `let` (a program view binds
    /// in each hole's function only the `let`s it needs), but a hole that
    /// writes in place what the root reads, its `let`s' reads included,
    /// is refused: the checker reads all of it at the root (`later-use`,
    /// `escaped`), a `let` two functions read is a memo node, kept, and
    /// each function evaluates the view's other `let`s afresh. If those
    /// refusals are relaxed, `mine` must count (`browser-inline.md` §8.2,
    /// amended 2026-12-25).
    const Evaluated = struct {
        mine: *const std.DynamicBitSetUnmanaged,
        holder: []const u32,
        kept: []const bool,
        found: []const Moved,
        def: u32,

        fn has(e: Evaluated, rel: u32) bool {
            if (e.mine.isSet(rel)) return true;
            const h = e.holder[rel];
            return h != none and e.kept[h] and e.found[h].def > e.def;
        }
    };

    /// Whether code of declaration `decl` may write in place, after the
    /// `let` whose expression is the run `lo..rhs` and before the root that
    /// takes it, something that `let` reads: a demand (`Input.demands`)
    /// outside the run, and outside what the root evaluates after the `let`
    /// anyway (`after`), that comes after the run in the declaration or is
    /// inside a function — a lambda, a local function — which can be run
    /// after it wherever it is written. Such a `let` stays where it is
    /// written, so it reads what the ownership checker judged it to read, at
    /// the time it judged it (kernel §5.3): moved into the root it would
    /// read after the write (`browser-inline.md` §8.2, amended 2026-12-25,
    /// *A `let` moved into a root*). What the demand writes is not asked:
    /// the checker accepted it as written, with the `let` before it.
    pub fn writtenAfter(b: *Builder, decl: u32, lo: u32, rhs: u32, after: Evaluated) Allocator.Error!bool {
        const demands = b.in.demands orelse return false;
        const d = b.bir().decls[decl];
        const start = d.inst_start.int();
        const end = d.inst_end.int();
        const from = std.sort.lowerBound(u32, demands, start, orderU32);
        const to = std.sort.lowerBound(u32, demands, end, orderU32);
        const mine = demands[from..to];
        if (mine.len == 0) return false;
        const tags = b.bir().insts.items(.tag);
        const datas = b.bir().insts.items(.data);
        const parents = try b.parentsOf(decl);
        for (mine) |w| {
            if (w >= lo and w <= rhs) continue;
            if (after.has(w - start)) continue;
            if (w > rhs) return true;
            // Before the `let`: a write there runs after it only from
            // inside a function, which a call below may run.
            var cur = w;
            while (true) {
                const p = parents[cur - start].inst;
                if (p == none or (p >= lo and p <= rhs) or after.has(p - start)) break;
                if (tags[p] == .lambda) return true;
                if (tags[p] == .let_def) {
                    const pd = b.bir().extraData(@fromBackingInt(@intCast(datas[p].lhs)), Bir.LetDef);
                    if (pd.params_end != pd.params_start) return true;
                }
                cur = p;
            }
        }
        return false;
    }

    fn orderU32(key: u32, x: u32) std.math.Order {
        return std.math.order(key, x);
    }

    /// The path value `inst` is exactly — a local of `decl` that no moved
    /// `let` binds, read through at most four field or tuple accesses —
    /// or null.
    fn exactPath(b: *Builder, decl: u32, inst: Inst.Index, moved: []const Moved) ?Read {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        var links: [Bir.max_input_links]u32 = undefined;
        var n: usize = 0;
        var cur = inst.int();
        while (true) : (cur = datas[cur].lhs) {
            const link: u32 = switch (tags[cur]) {
                .field_access => @backingInt(bir_.symbols[datas[cur].rhs]),
                .tuple_index => @min(datas[cur].rhs, Bir.tuple_link - 1) | Bir.tuple_link,
                else => break,
            };
            if (n == Bir.max_input_links) return null;
            links[n] = link;
            n += 1;
        }
        if (tags[cur] != .local) return null;
        const local = datas[cur].lhs;
        for (moved) |mv| if (mv.local == local) return null;
        if (bir_.decls[decl].locals_start + local >= bir_.locals.len) return null;
        var r: Read = .{ .local = local };
        while (n > 0) {
            n -= 1;
            r = r.append(links[n]);
        }
        return r;
    }

    /// A path set kept minimal: one with a prefix in the set adds nothing,
    /// and one that is a prefix of others replaces them, in first-use order.
    fn addRead(a: Allocator, set: *std.ArrayList(Read), r: Read) Allocator.Error!void {
        for (set.items) |q| if (q.prefixOf(r)) return;
        var i: usize = 0;
        var placed = false;
        while (i < set.items.len) {
            if (r.prefixOf(set.items[i])) {
                if (!placed) {
                    set.items[i] = r;
                    placed = true;
                    i += 1;
                } else _ = set.orderedRemove(i);
            } else i += 1;
        }
        if (!placed) try set.append(a, r);
    }

    fn readOfInput(b: *const Builder, record: Bir.ExtraIndex) Read {
        const bir_ = b.bir();
        const input = bir_.extraData(record, Bir.MarkupInput);
        var r: Read = .{ .local = input.local };
        for (0..input.len) |k| {
            const link = input.link(k);
            r = r.append(if (link & Bir.tuple_link != 0) link else @backingInt(bir_.symbols[link]));
        }
        return r;
    }

    /// The first instruction of the contiguous run that ends at `inst` and
    /// holds every instruction of its expression (`readsOnly`'s run).
    fn runStart(b: *Builder, inst: Inst.Index) Allocator.Error!u32 {
        if (b.run_starts.len == 0) {
            b.run_starts = try b.arena.alloc(u32, b.bir().insts.len);
            @memset(b.run_starts, none);
        }
        if (b.run_starts[inst.int()] != none) return b.run_starts[inst.int()];
        var walked: std.ArrayList(u32) = .empty;
        try b.subtree(inst, &walked);
        var lo = inst.int();
        for (walked.items) |i| lo = @min(lo, i);
        b.run_starts[inst.int()] = lo;
        return lo;
    }

    /// The paths value `inst` (of declaration `decl`, its run starting at
    /// `lo`) reads through locals bound outside it.
    fn instReads(b: *Builder, summaries: *Summaries, decl: u32, inst: Inst.Index, lo: u32, out: *std.ArrayList(Read)) Allocator.Error!void {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const d = bir_.decls[decl];
        var i = lo;
        while (i <= inst.int()) : (i += 1) {
            if (tags[i] != .local) continue;
            const local = datas[i].lhs;
            if (d.locals_start + local >= bir_.locals.len) {
                try addRead(b.arena, out, .{ .local = local });
                continue;
            }
            const binder = bir_.locals[d.locals_start + local].inst.int();
            if (binder >= lo and binder <= inst.int()) continue;
            try b.pathsOfUse(summaries, decl, i, inst.int(), .{ .local = local }, out);
        }
    }

    /// Add to `out` the paths the use `u` (a `local` instruction of
    /// `decl`) reads, each `base` extended: the accesses it is the target
    /// of, up to `limit`, then a same-module function's summary when it is
    /// that function's argument.
    fn pathsOfUse(b: *Builder, summaries: *Summaries, decl: u32, u: u32, limit: u32, base: Read, out: *std.ArrayList(Read)) Allocator.Error!void {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const parents = try b.parentsOf(decl);
        const start = bir_.decls[decl].inst_start.int();
        var path = base;
        var cur = u;
        while (true) {
            const p = parents[cur - start];
            if (p.inst == none or p.pos != 0 or p.inst > limit) break;
            switch (tags[p.inst]) {
                .field_access => path = path.append(@backingInt(bir_.symbols[datas[p.inst].rhs])),
                .tuple_index => path = path.append(@min(datas[p.inst].rhs, Bir.tuple_link - 1) | Bir.tuple_link),
                else => break,
            }
            cur = p.inst;
        }
        const p = parents[cur - start];
        if (p.inst != none and p.inst <= limit and tags[p.inst] == .call and p.pos >= 1) {
            const callee = datas[p.inst].lhs;
            if (tags[callee] == .top) {
                const f = datas[callee].lhs;
                if (f < bir_.decls.len) {
                    const fd = bir_.decls[f];
                    if (fd.kind == .value and p.pos - 1 < fd.params and fd.params_end != fd.params_start) {
                        const params = try b.summaryOf(summaries, f);
                        for (params[p.pos - 1].items) |q| try addRead(b.arena, out, path.concat(q.links[0..q.len]));
                        return;
                    }
                }
            }
        }
        try addRead(b.arena, out, path);
    }

    /// Function `f`'s parameter summaries, computed to a fixpoint the
    /// first time they are asked for: each grows from nothing, and the sets
    /// only grow and are finite.
    fn summaryOf(b: *Builder, summaries: *Summaries, f: u32) Allocator.Error![]std.ArrayList(Read) {
        if (summaries.of[f]) |x| return x;
        _ = try summaries.reach(b.arena, f, b.bir().decls[f].params);
        var changed = true;
        while (changed) {
            changed = false;
            var k: usize = 0;
            while (k < summaries.reached.items.len) : (k += 1) {
                const g = summaries.reached.items[k];
                const next = try b.computeSummary(summaries, g);
                const current = summaries.of[g].?;
                for (next, current) |n, c| {
                    if (!sameReads(n.items, c.items)) changed = true;
                }
                summaries.of[g] = next;
            }
        }
        return summaries.of[f].?;
    }

    fn sameReads(a: []const Read, c: []const Read) bool {
        if (a.len != c.len) return false;
        for (a) |r| {
            for (c) |q| {
                if (r.eql(q)) break;
            } else return false;
        }
        return true;
    }

    fn computeSummary(b: *Builder, summaries: *Summaries, f: u32) Allocator.Error![]std.ArrayList(Read) {
        const bir_ = b.bir();
        const d = bir_.decls[f];
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const params = bir_.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Inst.Index);
        const out = try b.arena.alloc(std.ArrayList(Read), d.params);
        for (out) |*x| x.* = .empty;
        for (params, 0..) |param, k| {
            if (k >= out.len) break;
            switch (tags[param.int()]) {
                .pat_record => {
                    for (bir_.extraSlice(Bir.inlineRange(datas[param.int()]), u32)) |local| {
                        if (d.locals_start + local >= bir_.locals.len) {
                            try addRead(b.arena, &out[k], .{ .local = 0 });
                            continue;
                        }
                        const name = bir_.locals[d.locals_start + local].name.unwrap() orelse {
                            try addRead(b.arena, &out[k], .{ .local = 0 });
                            continue;
                        };
                        try addRead(b.arena, &out[k], (Read{ .local = 0 }).append(@backingInt(bir_.symbols[name])));
                    }
                },
                .pat_var => {
                    const local = datas[param.int()].lhs;
                    var i = d.inst_start.int();
                    while (i < d.inst_end.int()) : (i += 1) {
                        if (tags[i] == .local and datas[i].lhs == local) {
                            // Through a summary as it stands: the fixpoint
                            // asks again until none changes.
                            try b.pathsOfUseIn(summaries, f, i, .{ .local = 0 }, &out[k]);
                        }
                    }
                },
                else => try addRead(b.arena, &out[k], .{ .local = 0 }),
            }
        }
        return out;
    }

    /// `pathsOfUse` inside a summary: no limit, and a callee's summary as it
    /// stands (registering it when first met, empty, for the fixpoint).
    fn pathsOfUseIn(b: *Builder, summaries: *Summaries, decl: u32, u: u32, base: Read, out: *std.ArrayList(Read)) Allocator.Error!void {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const parents = try b.parentsOf(decl);
        const start = bir_.decls[decl].inst_start.int();
        var path = base;
        var cur = u;
        while (true) {
            const p = parents[cur - start];
            if (p.inst == none or p.pos != 0) break;
            switch (tags[p.inst]) {
                .field_access => path = path.append(@backingInt(bir_.symbols[datas[p.inst].rhs])),
                .tuple_index => path = path.append(@min(datas[p.inst].rhs, Bir.tuple_link - 1) | Bir.tuple_link),
                else => break,
            }
            cur = p.inst;
        }
        const p = parents[cur - start];
        if (p.inst != none and tags[p.inst] == .call and p.pos >= 1) {
            const callee = datas[p.inst].lhs;
            if (tags[callee] == .top) {
                const f = datas[callee].lhs;
                if (f < bir_.decls.len) {
                    const fd = bir_.decls[f];
                    if (fd.kind == .value and p.pos - 1 < fd.params and fd.params_end != fd.params_start) {
                        const params = try summaries.reach(b.arena, f, fd.params);
                        for (params[p.pos - 1].items) |q| try addRead(b.arena, out, path.concat(q.links[0..q.len]));
                        return;
                    }
                }
            }
        }
        try addRead(b.arena, out, path);
    }

    /// Whether evaluating `inst` may have any effect, `Debug`'s included: a
    /// call or a method call under it, outside any function it makes, that
    /// the checker says may be impure or suspend. `effectful` is the same
    /// question with `Debug` left out.
    fn impure(b: *Builder, inst: Inst.Index) bool {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        var stack: std.ArrayList(u32) = .empty;
        stack.append(b.arena, inst.int()) catch return true;
        var found: std.ArrayList(u32) = .empty;
        while (stack.pop()) |i| {
            switch (tags[i]) {
                .lambda => continue,
                .let_def => {
                    const def = bir_.extraData(@fromBackingInt(@intCast(datas[i].lhs)), Bir.LetDef);
                    if (def.params_end != def.params_start) continue;
                },
                .call, .method_call, .type_dispatch => {
                    const site = b.in.dispatch.effectAt(@fromBackingInt(@intCast(i)));
                    if (site.impure or site.own != .no) return true;
                },
                else => {},
            }
            found.clearRetainingCapacity();
            b.operands(i, &found) catch return true;
            stack.appendSlice(b.arena, found.items) catch return true;
        }
        return false;
    }

    /// Whether evaluating `inst` may have an effect other than `Debug`'s:
    /// a call under it, outside any function it makes, whose callee may be
    /// impure or suspend (`js/Lower.zig`'s `mayHaveEffect`).
    fn effectful(b: *Builder, inst: Inst.Index) bool {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        var stack: std.ArrayList(u32) = .empty;
        stack.append(b.arena, inst.int()) catch return true;
        var found: std.ArrayList(u32) = .empty;
        while (stack.pop()) |i| {
            switch (tags[i]) {
                .lambda => continue,
                .let_def => {
                    const def = bir_.extraData(@fromBackingInt(@intCast(datas[i].lhs)), Bir.LetDef);
                    if (def.params_end != def.params_start) continue;
                },
                .call => if (b.callImpure(i, datas[i].lhs)) return true,
                .method_call, .type_dispatch => {
                    const site = b.in.dispatch.effectAt(@fromBackingInt(@intCast(i)));
                    if (site.impure or site.own != .no) return true;
                },
                else => {},
            }
            found.clearRetainingCapacity();
            b.operands(i, &found) catch return true;
            stack.appendSlice(b.arena, found.items) catch return true;
        }
        return false;
    }

    /// Whether the call at `i`, of `callee` — a call instruction, or a
    /// component's callee reference — may have an effect other than
    /// `Debug`'s: the checker's answer, except that a call of `Debug`'s and
    /// a call of a function of this module whose body has no other effect
    /// (`declEffectful`) are not. A function of another module, or one
    /// reached through a value, is taken at the checker's word.
    fn callImpure(b: *Builder, i: u32, callee: u32) bool {
        const bir_ = b.bir();
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        const site = b.in.dispatch.effectAt(@fromBackingInt(@intCast(i)));
        if (!site.impure and site.own == .no) return false;
        switch (tags[callee]) {
            .ext_value => return !(b.in.debug_module != null and datas[callee].lhs == b.in.debug_module.?),
            .top => {
                if (site.own != .no) return true;
                const f = datas[callee].lhs;
                if (f >= bir_.decls.len or !bir_.decls[f].kind.isValue()) return true;
                return b.declEffectful(f);
            },
            else => return true,
        }
    }

    /// Whether declaration `f`'s body may have an effect other than
    /// `Debug`'s (`effectful`), answered once; a cycle is taken to.
    fn declEffectful(b: *Builder, f: u32) bool {
        const bir_ = b.bir();
        if (b.decl_effects.len == 0) {
            b.decl_effects = b.arena.alloc(u8, bir_.decls.len) catch return true;
            @memset(b.decl_effects, 0);
        }
        switch (b.decl_effects[f]) {
            1 => return true,
            2 => return false,
            3 => return true,
            else => {},
        }
        b.decl_effects[f] = 1;
        const body = bir_.decls[f].body.unwrap() orelse {
            b.decl_effects[f] = 3;
            return true;
        };
        const answer = b.effectful(body);
        b.decl_effects[f] = if (answer) 3 else 2;
        return answer;
    }

    // ---- Values that are the same on every evaluation (boundary.md §9.4.6, 1.4)
    //
    // A literal, a constructor of no fields — one shared object, a bare tag
    // or a boolean (backend.md §4) — and a reference to a top-level value
    // or function: none can be a different JavaScript value on the next
    // render, so a lowering need not keep or compare it.

    fn constants(b: *Builder) Allocator.Error![]const bool {
        const out = try b.arena.alloc(bool, b.values.items.len);
        for (b.values.items, out) |v, *c| c.* = switch (v) {
            .inst => |inst| b.constantInst(inst),
            .string, .true, .callee => true,
            else => false,
        };
        return out;
    }

    fn constantInst(b: *const Builder, inst: Inst.Index) bool {
        const bir_ = b.bir();
        const d = bir_.instData(inst);
        return switch (bir_.instTag(inst)) {
            .int, .float, .char, .string => true,
            .top => d.lhs < bir_.decls.len and bir_.decls[d.lhs].kind.isValue(),
            .ext_value => true,
            .ctor => blk: {
                if (d.lhs >= bir_.ctors.len) break :blk false;
                const c = bir_.ctors[d.lhs];
                break :blk Bir.SubRange.len(.{ .start = c.args_start, .end = c.args_end }) == 0;
            },
            .ext_ctor => d.lhs < b.in.interfaces.len and d.rhs < b.in.interfaces[d.lhs].ctors.len and
                b.in.interfaces[d.lhs].ctors[d.rhs].arity == 0,
            else => false,
        };
    }

    // ---- Values that read only the item (language.md §11.11) -------------
    //
    // A value of a `markup` row's root is item-only when every local its
    // expression reads is bound inside that expression or by the row's
    // item pattern: no capture, no `let` the row peeled off, no position.
    // It is then the same whenever the item is, so a lowering may leave it,
    // and what it writes, alone on a patch whose item did not change.
    //
    // The expression's instructions are found twice, and a local must pass
    // both: by its operands, and as the contiguous run from the lowest of
    // those to the value itself, which is how lowering lays an expression
    // out. An operand the walk did not know would still be in the run.

    fn itemOnly(b: *Builder) Allocator.Error![]const bool {
        const out = try b.arena.alloc(bool, b.values.items.len);
        @memset(out, false);
        const bir_ = b.bir();
        for (b.tree_rows.items, b.row_sources.items) |row, source| {
            if (row.kind != .markup) continue;
            const f = source.function.int();
            const decl = for (bir_.decls) |d| {
                if (d.inst_start.int() <= f and f < d.inst_end.int()) break d;
            } else continue;
            const lambda = bir_.instData(source.function);
            const params = bir_.extraSlice(bir_.subRange(@fromBackingInt(@intCast(lambda.lhs))), Inst.Index);
            if (params.len == 0) continue;
            var item: std.ArrayList(u32) = .empty;
            try b.subtree(params[0], &item);
            const body = b.roots[@backingInt(row.body)];
            for (0..body.values.len) |k| {
                const v = body.values.start + k;
                out[v] = switch (b.values.items[v]) {
                    .inst => |inst| try b.readsOnly(decl, inst, item.items),
                    .callee, .string, .true => true,
                    else => false,
                };
            }
            // A helper's call reads what its arguments read.
            for (0..body.values.len) |k| {
                const v = body.values.start + k;
                switch (b.values.items[v]) {
                    .call => |c| {
                        var all = true;
                        for (0..c.args.len) |j| all = all and out[c.args.start + j];
                        out[v] = all;
                    },
                    else => {},
                }
            }
        }
        return out;
    }

    fn readsOnly(b: *Builder, decl: Bir.Decl, inst: Inst.Index, item: []const u32) Allocator.Error!bool {
        const bir_ = b.bir();
        var walked: std.ArrayList(u32) = .empty;
        try b.subtree(inst, &walked);
        var lo = inst.int();
        for (walked.items) |i| lo = @min(lo, i);
        const tags = bir_.insts.items(.tag);
        const datas = bir_.insts.items(.data);
        var i = lo;
        while (i <= inst.int()) : (i += 1) {
            if (tags[i] != .local) continue;
            const local = datas[i].lhs;
            if (decl.locals_start + local >= bir_.locals.len) return false;
            const binder = bir_.locals[decl.locals_start + local].inst.int();
            if (binder >= lo and binder <= inst.int()) continue;
            if (std.mem.indexOfScalar(u32, item, binder) != null) continue;
            return false;
        }
        return true;
    }

    /// Every instruction of the expression or pattern at `root`.
    fn subtree(b: *Builder, root: Inst.Index, out: *std.ArrayList(u32)) Allocator.Error!void {
        var stack: std.ArrayList(u32) = .empty;
        try stack.append(b.arena, root.int());
        while (stack.pop()) |i| {
            try out.append(b.arena, i);
            try b.operands(i, &stack);
        }
    }

    /// The instructions `inst` has as operands (`bir/Lower.zig`'s
    /// `operandsOf`, with a markup item's class and style entries).
    fn operands(b: *Builder, inst: u32, out: *std.ArrayList(u32)) Allocator.Error!void {
        const bir_ = b.bir();
        const d = bir_.insts.items(.data)[inst];
        const extra = bir_.extra;
        switch (bir_.insts.items(.tag)[inst]) {
            .tuple, .list, .interp, .pat_tuple, .pat_list => try out.appendSlice(b.arena, extra[d.lhs..d.rhs]),
            .record => {
                var f = d.lhs;
                while (f < d.rhs) : (f += 2) try out.append(b.arena, extra[f + 1]);
            },
            .record_update => {
                try out.append(b.arena, d.lhs);
                var f = extra[d.rhs];
                while (f < extra[d.rhs + 1]) : (f += 2) try out.append(b.arena, extra[f + 1]);
            },
            .field_access, .tuple_index, .@"try", .pat_as, .pat_spread => try out.append(b.arena, d.lhs),
            .call, .pat_ctor => {
                try out.append(b.arena, d.lhs);
                try out.appendSlice(b.arena, extra[extra[d.rhs]..extra[d.rhs + 1]]);
            },
            .method_call => {
                try out.append(b.arena, d.lhs);
                const mc = bir_.extraData(@fromBackingInt(@intCast(d.rhs)), Bir.MethodCall);
                try out.appendSlice(b.arena, extra[@backingInt(mc.args_start)..@backingInt(mc.args_end)]);
            },
            .type_dispatch => {
                const t = bir_.extraData(@fromBackingInt(@intCast(d.rhs)), Bir.TypeDispatch);
                try out.appendSlice(b.arena, extra[@backingInt(t.args_start)..@backingInt(t.args_end)]);
            },
            .lambda, .let => {
                try out.appendSlice(b.arena, extra[extra[d.lhs]..extra[d.lhs + 1]]);
                try out.append(b.arena, d.rhs);
            },
            .let_def => {
                const def = bir_.extraData(@fromBackingInt(@intCast(d.lhs)), Bir.LetDef);
                try out.appendSlice(b.arena, extra[@backingInt(def.params_start)..@backingInt(def.params_end)]);
                try out.append(b.arena, d.rhs);
            },
            .case => {
                try out.append(b.arena, d.lhs);
                try out.appendSlice(b.arena, extra[extra[d.rhs]..extra[d.rhs + 1]]);
            },
            .let_pattern, .branch => {
                try out.append(b.arena, d.lhs);
                try out.append(b.arena, d.rhs);
            },
            .let_stmt => try out.append(b.arena, d.rhs),
            .markup => {
                var values: std.ArrayList(Inst.Index) = .empty;
                try bir_.markupValues(b.arena, @fromBackingInt(@intCast(d.lhs)), &values);
                for (values.items) |v| try out.append(b.arena, v.int());
                try b.entryValues(@fromBackingInt(@intCast(d.lhs)), out);
            },
            else => {},
        }
    }

    /// The class and style entries' values of the markup tree at `at`.
    fn entryValues(b: *Builder, at: Bir.ExtraIndex, out: *std.ArrayList(u32)) Allocator.Error!void {
        const bir_ = b.bir();
        const items: Bir.SubRange, const children: Bir.SubRange = switch (bir_.markupKind(at)) {
            .element => blk: {
                const e = bir_.extraData(at, Bir.MarkupElement);
                break :blk .{ .{ .start = e.items_start, .end = e.items_end }, .{ .start = e.children_start, .end = e.children_end } };
            },
            .fragment => blk: {
                const f = bir_.extraData(at, Bir.MarkupFragment);
                break :blk .{ .{ .start = f.children_start, .end = f.children_start }, .{ .start = f.children_start, .end = f.children_end } };
            },
            .component => blk: {
                const c = bir_.extraData(at, Bir.MarkupComponent);
                break :blk .{ .{ .start = c.props_start, .end = c.props_end }, .{ .start = c.children_start, .end = c.children_end } };
            },
            else => return,
        };
        for (bir_.extraSlice(items, Bir.ExtraIndex)) |it| {
            const item = bir_.extraData(it, Bir.MarkupItem);
            for (bir_.extraSlice(.{ .start = item.entries_start, .end = item.entries_end }, Bir.ExtraIndex)) |e| {
                try out.append(b.arena, bir_.extraData(e, Bir.MarkupEntry).value.int());
            }
        }
        for (bir_.extraSlice(children, Bir.ExtraIndex)) |c| try b.entryValues(c, out);
    }

    /// The callee of a hole's value when it is a helper call a platform may
    /// skip (language.md §11.6): a call of a top-level function — of any
    /// module, not a constructor, not a markup primitive — whose site passes
    /// no evidence. A local function could capture what its arguments do
    /// not show, and evidence is an argument no identity test sees.
    fn helperCallee(b: *const Builder, inst: Inst.Index) ?Inst.Index {
        const bir_ = b.bir();
        if (bir_.instTag(inst) != .call) return null;
        const callee: Inst.Index = @fromBackingInt(@intCast(bir_.instData(inst).lhs));
        const d = bir_.instData(callee);
        switch (bir_.instTag(callee)) {
            .top => {
                if (d.lhs >= bir_.decls.len) return null;
                const decl = bir_.decls[d.lhs];
                if (!decl.kind.isValue() or decl.kind == .vocab_markup) return null;
            },
            .ext_value => {
                if (d.lhs >= b.in.interfaces.len) return null;
                const iface = &b.in.interfaces[d.lhs];
                if (d.rhs >= iface.values.len or iface.values[d.rhs].is_markup_primitive) return null;
            },
            else => return null,
        }
        for ([_]Inst.Index{ inst, callee }) |at| {
            if (b.in.dispatch.siteOf(at)) |site| {
                if (b.in.dispatch.argsAt(site.evidence).len != 0) return null;
            }
        }
        return callee;
    }

    /// A `For`'s row or a `Show`'s body: its function a value of the
    /// enclosing root when it is called per item, its captures and inputs
    /// values of that root otherwise; its body a root of its own.
    fn formRow(b: *Builder, record: u32, arity: u8) !m.Row.Index {
        const r = b.bir().extraData(@fromBackingInt(@intCast(record)), Bir.MarkupRow);
        const index: u32 = @intCast(b.tree_rows.items.len);
        const site: m.Site = .{ .module = b.in.module, .inst = r.function.int() };
        var row: m.Row = .{
            .site = site,
            .kind = switch (r.shape) {
                .markup => .markup,
                .lambda => .lambda,
                .function => .function,
            },
            .body = @fromBackingInt(@intCast(0)),
            .function = null,
            .arity = arity,
            .reads_index = arity == 2,
            .captures = .{ .start = 0, .len = 0 },
            .inputs = .{ .start = 0, .len = 0 },
        };
        switch (r.shape) {
            .function => {
                const f = try b.value(.{ .inst = r.function });
                row.function = f;
                row.inputs = .{ .start = @backingInt(f), .len = 1 };
            },
            .markup, .lambda => {
                const captures_start: u32 = @intCast(b.values.items.len);
                for (b.bir().extraSlice(.{ .start = r.captures_start, .end = r.captures_end }, u32)) |local| {
                    _ = try b.value(.{ .capture = local });
                }
                row.captures = .{ .start = captures_start, .len = @as(u32, @intCast(b.values.items.len)) - captures_start };
                const inputs_start: u32 = @intCast(b.values.items.len);
                var at = @backingInt(r.inputs_start);
                while (at < @backingInt(r.inputs_end)) : (at += Bir.extraLen(Bir.MarkupInput)) {
                    _ = try b.value(.{ .input = @fromBackingInt(@intCast(at)) });
                }
                row.inputs = .{ .start = inputs_start, .len = @as(u32, @intCast(b.values.items.len)) - inputs_start };
            },
        }
        const lambda_body: Inst.OptionalIndex = if (r.shape == .lambda) blk: {
            const d = b.bir().instData(r.function);
            break :blk @as(Inst.Index, @fromBackingInt(@intCast(d.rhs))).toOptional();
        } else r.body;
        try b.tree_rows.append(b.arena, row);
        try b.row_sources.append(b.arena, .{
            .function = r.function,
            .shape = r.shape,
            .lets = .{ .start = r.lets_start, .end = r.lets_end },
            .body = lambda_body,
        });
        switch (r.shape) {
            .markup => {
                const body = r.body.unwrap().?;
                try b.row_bodies.append(b.arena, body.int());
                b.tree_rows.items[index].body = @fromBackingInt(@intCast(b.rootIndexOf(body.int()).?));
                // A body's instruction comes before its row's, so its root
                // is usually built already; one built later reads
                // `row_bodies`.
                b.roots[b.rootIndexOf(body.int()).?].kind = .row_markup;
            },
            .lambda => try b.pending_lambdas.append(b.arena, index),
            .function => {},
        }
        return @fromBackingInt(@intCast(index));
    }

    fn itemList(b: *Builder, start: Bir.ExtraIndex, end: Bir.ExtraIndex) !m.Range {
        const bir_ = b.bir();
        const range_start: u32 = @intCast(b.items.items.len);
        for (bir_.extraSlice(.{ .start = start, .end = end }, Bir.ExtraIndex)) |at| {
            const item = bir_.extraData(at, Bir.MarkupItem);
            if (item.kind == .spread) continue;
            const row = b.rowOf(@backingInt(at));
            const kind: m.Item.Kind = if (row) |r| switch (r.kind) {
                .event => .event,
                .escape => .escape,
                else => .attribute,
            } else if (item.kind == .escape) .escape else .attribute;
            var out: m.Item = .{
                .kind = kind,
                .name = try b.string(b.symbolText(item.name)),
                .attribute = .none,
                .event = .none,
                .class = if (row) |r| (if (kind == .event) .string else @fromBackingInt(@intCast(r.detail))) else .string,
                .form = if (row) |r| (if (kind == .event) @fromBackingInt(@intCast(r.detail)) else .message) else .message,
                .url = if (row) |r| r.url else false,
                .value = undefined,
            };
            switch (kind) {
                .attribute => if (row) |r| {
                    out.attribute = try b.attributeRow(r.row);
                    if (out.attribute != .none) out.url = out.url or b.attribute_facts.items[@backingInt(out.attribute)].url;
                },
                .event => if (row) |r| {
                    out.event = try b.eventRow(r.row);
                },
                else => {},
            }
            // Items keep their slot in `items` before their values are
            // found: an entry list appends to `entries` and values only.
            out.value = try b.itemValue(item);
            try b.items.append(b.arena, out);
            const extractor = if (kind == .event) if (row) |r| r.extractor else Dispatch.Markup.no_row else Dispatch.Markup.no_row;
            try b.extractors.append(b.arena, extractor);
            try b.extractor_rows.append(b.arena, if (kind == .event and extractor == Dispatch.Markup.no_row) if (row) |r| r.row else Dispatch.Markup.no_row else Dispatch.Markup.no_row);
            try b.item_tokens.append(b.arena, item.token);
        }
        return .{ .start = range_start, .len = @as(u32, @intCast(b.items.items.len)) - range_start };
    }

    fn itemValue(b: *Builder, item: Bir.MarkupItem) !m.ItemValue {
        const bir_ = b.bir();
        const entry_records = bir_.extraSlice(.{ .start = item.entries_start, .end = item.entries_end }, Bir.ExtraIndex);
        if (entry_records.len != 0) {
            const entries_start: u32 = @intCast(b.entries.items.len);
            for (entry_records) |at| {
                const e = bir_.extraData(at, Bir.MarkupEntry);
                const name = try b.string(bir_.string_bytes[e.name_offset..][0..e.name_len]);
                const v: m.ItemValue = if (e.constant != .none)
                    .{ .kind = .constant, .constant = try b.constant(e.constant, e.constant_offset, e.constant_len), .dynamic = null, .entries = .{ .start = 0, .len = 0 } }
                else
                    .{ .kind = .dynamic, .constant = noConstant(), .dynamic = try b.value(.{ .inst = e.value }), .entries = .{ .start = 0, .len = 0 } };
                try b.entries.append(b.arena, .{ .name = name, .value = v });
            }
            const range: m.Range = .{ .start = entries_start, .len = @as(u32, @intCast(b.entries.items.len)) - entries_start };
            return .{ .kind = .entries, .constant = noConstant(), .dynamic = try b.value(.{ .entries = range }), .entries = range };
        }
        if (item.constant != .none) {
            return .{ .kind = .constant, .constant = try b.constant(item.constant, item.constant_offset, item.constant_len), .dynamic = null, .entries = .{ .start = 0, .len = 0 } };
        }
        const v = item.value.unwrap() orelse
            return .{ .kind = .constant, .constant = .{ .kind = .bool, .text = try b.string(""), .bool = true }, .dynamic = null, .entries = .{ .start = 0, .len = 0 } };
        return .{ .kind = .dynamic, .constant = noConstant(), .dynamic = try b.value(.{ .inst = v }), .entries = .{ .start = 0, .len = 0 } };
    }

    fn noConstant() m.Constant {
        return .{ .kind = .none, .text = @fromBackingInt(@intCast(0)), .bool = false };
    }

    fn constant(b: *Builder, c: Bir.Constant, offset: u32, len: u32) !m.Constant {
        const text = b.bir().string_bytes[offset..][0..len];
        return switch (c) {
            .none => noConstant(),
            .string => .{ .kind = .string, .text = try b.string(text), .bool = false },
            .number => .{ .kind = .number, .text = try b.string(text), .bool = false },
            .true => .{ .kind = .bool, .text = try b.string(""), .bool = true },
            .false => .{ .kind = .bool, .text = try b.string(""), .bool = false },
        };
    }

    // ---- The vocabulary rows, re-indexed densely --------------------------

    /// The facts of the row an element resolved to, named as the element
    /// is written: a pattern row (`"*-*"`) is one row of facts per name
    /// that matched it, since a lowering writes the name.
    fn elementRow(b: *Builder, iface_row: u32, written: []const u8) !m.ElementRow {
        if (iface_row >= b.element_rows.len) return .none;
        const row = b.in.vocabulary.elements[iface_row];
        const pattern = row.facts & Interface.VocabRow.pattern_bit != 0;
        if (pattern) {
            for (b.element_facts.items, 0..) |f, i| {
                if (std.mem.eql(u8, b.stringText(f.name), written)) return @fromBackingInt(@intCast(i));
            }
        }
        if (pattern or b.element_rows[iface_row] == none) {
            const at: u32 = @intCast(b.element_facts.items.len);
            try b.element_facts.append(b.arena, .{
                .name = try b.string(if (pattern) written else b.ifaceText(row.name)),
                .void = row.has(.void),
                .namespace = if (row.has(.svg)) .svg else if (row.has(.mathml)) .mathml else .html,
            });
            if (pattern) return @fromBackingInt(@intCast(at));
            b.element_rows[iface_row] = at;
        }
        return @fromBackingInt(@intCast(b.element_rows[iface_row]));
    }

    fn stringText(b: *const Builder, i: m.Strings.Index) []const u8 {
        const span = b.spans.items[@backingInt(i)];
        return b.string_bytes.items[span.start..][0..span.len];
    }

    fn attributeRow(b: *Builder, iface_row: u32) !m.AttributeRow {
        if (iface_row >= b.attribute_rows.len) return .none;
        if (b.attribute_rows[iface_row] == none) {
            const row = b.in.vocabulary.attributes[iface_row];
            const name = try b.string(b.ifaceText(row.name));
            b.attribute_rows[iface_row] = @intCast(b.attribute_facts.items.len);
            try b.attribute_facts.append(b.arena, .{
                .name = name,
                .property = if (!row.has(.property)) null else if (row.arg.unwrap()) |a| try b.string(b.ifaceText(a)) else name,
                .stateful = row.has(.stateful),
                .url = row.has(.url),
                .raw = row.has(.raw),
                .classes = row.has(.classes),
                .styles = row.has(.styles),
            });
        }
        return @fromBackingInt(@intCast(b.attribute_rows[iface_row]));
    }

    fn eventRow(b: *Builder, iface_row: u32) !m.EventRow {
        if (iface_row >= b.event_rows.len) return .none;
        if (b.event_rows[iface_row] == none) {
            const row = b.in.vocabulary.events[iface_row];
            const text = b.ifaceText(row.name);
            // The DOM event's name: the `name` fact's, else the name after
            // `on`, lower-cased.
            const dom_name = if (row.arg.unwrap()) |a| try b.string(b.ifaceText(a)) else blk: {
                const rest = if (std.mem.startsWith(u8, text, "on")) text[2..] else text;
                const lowered = try b.arena.dupe(u8, rest);
                for (lowered) |*c| c.* = std.ascii.toLower(c.*);
                break :blk try b.string(lowered);
            };
            b.event_rows[iface_row] = @intCast(b.event_facts.items.len);
            try b.event_facts.append(b.arena, .{
                .name = try b.string(text),
                .dom_name = dom_name,
                .delegated = row.has(.delegated),
                .prevent_default = row.has(.prevent_default),
                .stop_propagation = row.has(.stop_propagation),
                .has_extractor = row.via != .none,
            });
        }
        return @fromBackingInt(@intCast(b.event_rows[iface_row]));
    }
};
