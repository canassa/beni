//! `backend.md` §9's release optimiser, **item 1**: local dead bindings, and
//! the single use that follows them, and **item 6**: a forwarding lambda
//! printed as its callee (`eta`). One pass over `JsIr`, per function body,
//! between `Lower.lower` and `Print.print` and under `--release` only.
//!
//! `Reach` decided which declarations exist; this decides what is left inside
//! one. Two rules, one walk:
//!
//!   - **Zero uses: the binding goes WHOLE**, initialiser included — unless
//!     lowering listed it in `keep`. `language.md` §6's *What an optimiser
//!     may assume* is the licence: a binding nothing reads may be dropped
//!     whole when evaluating it has no effect. Since 2026-09-30 that is
//!     asked of the checker, not guessed: `Lower` lists every binding whose
//!     right-hand side reaches a call the checker answered `impure` (or
//!     `suspends`, which implies it) — `Debug.log` among them — and this pass
//!     asks nothing more about any right-hand side. A call of a `foreign
//!     pure` is still droppable, so `Node.done` pins nothing; the
//!     alternative, a "does the initialiser call a `foreign`?" test, is the
//!     `sideEffects: false` guesswork §9's purity paragraph exists to replace.
//!     The checker's second fact is the store: a record written in place,
//!     where it stands or inside a callee (`JsIr.Node.stores`), is never
//!     dropped and moves past names and literals alone (`JsIr.holdsStore`,
//!     `ownership-checker.md` §31.10).
//!   - **Exactly one use: the binding is inlined**, under §9's five
//!     conditions, which `inlinable` and `findUse` below implement one for
//!     one. The wider licence — any initialiser, use on the very next
//!     statement — was measured and loses on `Dictionaries` (§9, table C).
//!     A value made only of beni field reads, names and literals
//!     (`pureValue`, §9 item 1 as amended 2026-10-18) moves to its use past
//!     statements that may write nothing: a field read does nothing, but a
//!     write of its record would change it (the ordering rule).
//!
//! **Nothing here mutates the IR.** The pass produces a `Plan`: a bitset of
//! statement nodes the printer must not print, and one replacement node per
//! `ident` NODE the printer substitutes. Two flat arrays, no allocation per
//! node, and dev output is the plan being empty rather than a second code
//! path.
//!
//! **Why substitution at print time needs no fixpoint and no backward pass.**
//! §9 reaches the same conclusion by rewriting backwards; resolving through
//! the plan when the printer reaches an `ident` gets there for free, because a
//! chain — `const x = p.a; const y = x.b; return f(y);` — collapses as the
//! printer follows `y` to `x.b` and then `x` to `p.a`. The chain is acyclic by
//! construction (a binding is inlined only into a LATER statement), and it
//! is COMPRESSED as it is recorded (`compress`): for `const x = p;
//! const y = x; f(y)` the use of `y` records `p` directly and not the `x`
//! that `y`'s initialiser reads, so the printer follows exactly one step per
//! `ident` whatever the chain's length. It used to follow up to 64
//! and then print a dropped binding's name — a budget whose exhaustion was a
//! wrong program, which no budget in this pass or the printer may be: each
//! either finishes or declines the optimisation.
//!
//! **Determinism** (CLAUDE.md rule 5): the pass reads only `JsIr`, visits the
//! module body in emission order and every statement list inside it in
//! emission order, iterates no map, and shares no counter. Its output is a
//! function of the input IR.

const std = @import("std");
const Allocator = std.mem.Allocator;
const JsIr = @import("JsIr.zig");
const small_stack = @import("../small_stack.zig");

const Node = JsIr.Node;
const Index = Node.Index;
const NameIndex = JsIr.NameIndex;

/// What the printer does differently. Both halves are empty for a dev build,
/// which is how `--release` costs development output exactly nothing.
pub const Plan = struct {
    /// One bit per node index: a `const_decl` or `let_decl` the printer skips.
    dropped: []const u32 = &.{},
    /// One slot per NODE index: for the `ident` that is a binding's single
    /// use, the node whose value takes its place; for the `arrow` item 6
    /// reduces (`eta`), the `ident` of its callee, which the printer writes
    /// where the arrow stood.
    ///
    /// **Keyed by the use site and not by the name**, and that is not a
    /// detail. A local's `NameIndex` is shared across the whole module —
    /// `localName`'s disambiguator restarts at every top-level declaration —
    /// so `n$2` is one name in `firstWins` and in `laterWins` both. A
    /// name-keyed table lets the second declaration's substitution overwrite
    /// the first's, and the printer then folds `xs$1.a` into the branch that
    /// wanted `xs$1.b.a`: a silently wrong answer, which
    /// `run/MatchRowOrder.beni` catches and which is the reason this array is
    /// as long as `nodes` rather than as long as `names`.
    inlined: []const Node.OptionalIndex = &.{},
    /// One bit per NODE: a declaration statement whose name is bound more
    /// than once in its own top-level declaration (the compiler's
    /// positional names can repeat). A statement list that holds none of
    /// these may be printed as part of the list around it — the printer's
    /// `else` that follows an arm that jumps — since no name in it can then
    /// come to mean another. Keyed by the statement, not by the name: one
    /// `NameIndex` is shared by every declaration that holds that name.
    repeated: []const u32 = &.{},

    /// The plan a development build runs under: nothing dropped, nothing
    /// substituted.
    pub const none: Plan = .{};

    /// Whether declaration statement `node` binds a name its top-level
    /// declaration binds more than once; true for anything the plan does
    /// not cover, which is the safe answer.
    pub fn isRepeated(p: *const Plan, node: Index) bool {
        const i = node.int();
        const word = i / 32;
        if (word >= p.repeated.len) return true;
        return p.repeated[word] & (@as(u32, 1) << @intCast(i % 32)) != 0;
    }

    pub fn isDropped(p: *const Plan, node: Index) bool {
        const i = node.int();
        const word = i / 32;
        if (word >= p.dropped.len) return false;
        return p.dropped[word] & (@as(u32, 1) << @intCast(i % 32)) != 0;
    }

    pub fn replacement(p: *const Plan, node: Index) ?Index {
        const i = node.int();
        if (i >= p.inlined.len) return null;
        return p.inlined[i].unwrap();
    }
};

/// How far the forward scan for the single use will look before giving up.
///
/// The scan stops on its own at the first statement that is neither a
/// pure-read `const` nor the use, so in the output this slice is written for
/// it runs to a handful: §7's leaf prologue and §8's loop prologue are the
/// runs it exists for. The cap is here so that the pass is linear in a body
/// with a hundred adjacent `const`s rather than quadratic — §9's throughput
/// paragraph says what would breach the budget is "a sort per function or a
/// fixpoint", and an unbounded quadratic scan is the third thing on that list.
const scan_limit: usize = 64;

/// Plan `ir`. Everything returned is allocated from `arena` and lives as long
/// as the printing of this module.
///
/// **One top-level declaration at a time**, which is what §9 item 1's "per
/// function body" means and what makes the counting arrays correct.
/// `localName` gives every local of ONE declaration a distinct disambiguator
/// (`src/js/Lower.zig:1255-1271`) and restarts for the next one, so `a$2` of
/// `sum` and `a$2` of `square` are the same `NameIndex` — a module-wide count
/// would see two declarations and four reads where there is one and two, and
/// would decline every fold in the module. The counters are therefore reset
/// per declaration, by a stamp rather than a `@memset`, so the reset is O(1)
/// and the pass stays linear in the module.
pub fn run(arena: Allocator, ir: *const JsIr) Allocator.Error!Plan {
    return runKeeping(arena, ir, &.{}, &.{}, &.{});
}

/// `run`, keeping the bindings `keep` names whatever their uses: each is a
/// `let` whose right-hand side may be impure or may suspend, evaluated for
/// its effect whether or not anything reads it (`backend.md` §9 item 1, as
/// amended 2026-09-30). `discarded` are the statements of a `let _ = e` whose
/// `e` cannot have an effect, which `Lower` wrote as statements with no
/// binding (`backend.md` §4, *A discarded value is a statement*): dropped,
/// as their `const` was when there was one, each unless it holds a store
/// or binds or assigns a name a statement written reads (`keepRead`,
/// amended 2026-12-03, #2748). `mutable` are the names
/// of `Js.Ref`s written as a `let` (`Lower.Result.mutable`): a write in
/// another declaration may rebind one, so no binding whose initialiser reads
/// one is folded into a later statement.
pub fn runKeeping(arena: Allocator, ir: *const JsIr, keep: []const Index, discarded: []const Index, mutable: []const NameIndex) Allocator.Error!Plan {
    if (ir.nodes.len == 0) return .none;

    const kept = try arena.alloc(u32, (ir.nodes.len + 31) / 32);
    @memset(kept, 0);
    for (keep) |node| {
        const i = node.int();
        if (i < ir.nodes.len) kept[i / 32] |= @as(u32, 1) << @intCast(i % 32);
    }

    var o: Opt = .{
        .kept = kept,
        .ir = ir,
        .arena = arena,
        .uses = try arena.alloc(u32, ir.names.len),
        .kept_uses = try arena.alloc(u32, ir.names.len),
        .use_at = try arena.alloc(Opt.Use, ir.names.len),
        .decls = try arena.alloc(u32, ir.names.len),
        .binds = try arena.alloc(u32, ir.names.len),
        .assigned = try arena.alloc(bool, ir.names.len),
        .rebound = try arena.alloc(bool, ir.names.len),
        .let_bound = try arena.alloc(bool, ir.names.len),
        .func_bound = try arena.alloc(bool, ir.names.len),
        .initialised = try arena.alloc(bool, ir.names.len),
        .value_of = try arena.alloc(Node.OptionalIndex, ir.names.len),
        .top_stable = try arena.alloc(bool, ir.names.len),
        .top_value = try arena.alloc(Node.OptionalIndex, ir.names.len),
        .top_bound = try arena.alloc(bool, ir.names.len),
        .imported = try arena.alloc(bool, ir.names.len),
        .stamp = try arena.alloc(u32, ir.names.len),
        .dropped = try arena.alloc(u32, (ir.nodes.len + 31) / 32),
        .pinned = try arena.alloc(u32, (ir.nodes.len + 31) / 32),
        .inlined = try arena.alloc(Node.OptionalIndex, ir.nodes.len),
        .repeated = try arena.alloc(u32, (ir.nodes.len + 31) / 32),
        .mutable = mutable,
    };
    @memset(o.stamp, 0);
    @memset(o.repeated, 0);
    @memset(o.dropped, 0);
    @memset(o.pinned, 0);
    @memset(o.inlined, .none);
    @memset(o.top_stable, false);
    @memset(o.top_value, .none);
    @memset(o.top_bound, false);
    @memset(o.imported, false);
    // Item 6's callee may be a name this file binds at the top level by a
    // `const` or a function, which nothing emitted assigns. A top-level
    // `let` (a `Js.Ref` of the module) is not one, and neither is a name
    // this module's `import` binds — a sibling's export, aliased, which the
    // printer would veto anyway (`Print.resolve`).
    for (ir.extraSlice(ir.body, Index)) |top| {
        const d = ir.data(top);
        switch (ir.tag(top)) {
            .const_decl, .func_decl, .gen_decl => if (@as(NameIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |i| {
                if (i < o.top_stable.len) o.top_stable[i] = true;
                if (ir.tag(top) == .const_decl and i < o.top_value.len) o.top_value[i] = @as(Index, @fromBackingInt(@intCast(d.rhs))).toOptional();
                if (ir.tag(top) != .const_decl and i < o.top_bound.len) o.top_bound[i] = true;
            },
            else => {},
        }
    }
    // A statement that runs a store of a record update written in place
    // is the update, never an unused pure value (`ownership-checker.md`
    // §31.10, *The optimiser barrier*).
    o.listed = try arena.alloc(u32, (ir.nodes.len + 31) / 32);
    @memset(o.listed, 0);
    for (discarded) |node| if (node.int() < ir.nodes.len and !try ir.holdsStore(arena, &o.stack, node)) {
        o.listed[node.int() / 32] |= @as(u32, 1) << @intCast(node.int() % 32);
        o.drop(node);
    };

    // A discarded statement of the module body may bind or assign a name
    // another top-level statement reads, which the counts below, one
    // top-level statement at a time, do not see: only an expression
    // statement there goes.
    for (ir.extraSlice(ir.body, Index)) |top| if (o.isListed(top) and ir.tag(top) != .expr_stmt) {
        const bit = @as(u32, 1) << @intCast(top.int() % 32);
        o.listed[top.int() / 32] &= ~bit;
        o.dropped[top.int() / 32] &= ~bit;
    };

    for (ir.extraSlice(ir.body, Index)) |top| {
        // A discarded statement goes only when nothing kept reads what it
        // binds or assigns (`keepRead`): the statements one value was
        // written as are listed apart, and a kept one of them (a store) or a
        // pass after lowering (`Spec` splicing an arm, inlining a store) can
        // leave a read of a binding listed beside it. Each one kept is
        // counted again, so what it reads is kept in turn.
        while (true) {
            o.current += 1;
            o.binders.clearRetainingCapacity();
            o.skipped.clearRetainingCapacity();
            try o.countStmt(top);
            if (!try o.keepRead()) break;
        }
        for (o.binders.items) |stmt| {
            const i = @as(NameIndex, @fromBackingInt(@intCast(ir.data(stmt).lhs))).unwrap() orelse continue;
            if (i < o.binds.len and o.readOf(i, "binds") > 1) o.repeated[stmt.int() / 32] |= @as(u32, 1) << @intCast(stmt.int() % 32);
        }
        try o.planStmt(top);
        if (ir.tag(top) == .const_decl) if (@as(NameIndex, @fromBackingInt(@intCast(ir.data(top).lhs))).unwrap()) |i| {
            if (i < o.top_bound.len) o.top_bound[i] = true;
        };
    }
    return .{ .dropped = o.dropped, .inlined = o.inlined, .repeated = o.repeated };
}

const Opt = struct {
    ir: *const JsIr,
    /// One bit per node: a binding never dropped for want of a use
    /// (`runKeeping`). A bitset rather than the list, because a module may
    /// hold one per effectful `let`.
    kept: []u32,
    /// Where `stack` grows. The plan's own arena: nothing here is freed early.
    arena: Allocator,
    /// The explicit stack every expression walk shares: each walk
    /// owns the entries above the length it found, so the walks nest.
    stack: std.ArrayList(Index) = .empty,
    /// Which top-level declaration `uses`, `decls` and `assigned` describe.
    /// Starts at 1 so that a zeroed `stamp` means "not yet touched".
    current: u32 = 0,
    /// Whose counts each slot holds. A slot from an earlier declaration reads
    /// as zero and is reset on first touch.
    stamp: []u32,
    /// Reads of each name, within the declaration being planned. **An
    /// over-count is safe and an under-count is not**, which is why a
    /// parameter counts as a read and an assignment target counts as one too.
    uses: []u32,
    /// The reads of `uses` outside a discarded statement still dropped
    /// (`listed`): what `keepRead` asks. Every other rule asks `uses`,
    /// which counts those reads too, so it judges the statements as if
    /// they were written.
    kept_uses: []u32,
    /// How many discarded statements still dropped the count is inside.
    in_listed: u32 = 0,
    /// The last expression read of each name, recorded by the counting walk.
    /// With exactly one read this is its use, including the list and statement
    /// that evaluate it; no forward search or distance limit is needed.
    use_at: []Use,
    use_list: u32 = std.math.maxInt(u32),
    use_stmt: u32 = 0,
    /// How many `const_decl`/`let_decl`/`func_decl` introduce each name in
    /// this declaration. A name introduced twice is never inlined: the single
    /// use the scan finds would then be one of two bindings' uses, and the
    /// compiler-made names that are positional rather than counted —
    /// `$in$<i>`, `$m$k`, `$j$<d>$<b>` — can repeat inside one declaration.
    decls: []u32,
    /// Declarations and parameters of each name in this declaration: what
    /// `repeated` is decided on.
    binds: []u32,
    /// Whether any `assign_stmt` in this declaration targets the name. §8
    /// reassigns an `$in$<i>` slot per iteration, so a read of one is not a
    /// stable read and a chain rooted at one may not move.
    assigned: []bool,
    /// Whether an `assign_stmt` in this declaration targets the name
    /// itself — `x = v`, not `x.p = v`: what `copy` asks, since writing a
    /// property of a binding's object leaves the binding the same name.
    rebound: []bool,
    /// Whether a `let_decl` in this declaration binds the name: a `Js.Ref`,
    /// a `case` result filled by its arms, a loop's slot. Item 6 never
    /// reduces to one, since the lambda read it when called and the name
    /// would be read where the lambda was made.
    let_bound: []bool,
    /// Whether a `func_decl` or `gen_decl` in this declaration binds the
    /// name: hoisted, so bound at every statement of its list, before or
    /// after (item 6 needs no order for one).
    func_bound: []bool,
    /// Whether the `const_decl` that binds the name in this declaration has
    /// been planned: the name is bound at every statement after it. Item
    /// 6's local callee must be one (`backend.md` §9 item 6, amended
    /// 2026-10-29): a `const` is bound at its statement, so an arrow
    /// evaluated before it would read the name before its initialisation.
    initialised: []bool,
    /// The value of the one `const_decl` binding the name in this
    /// declaration, or `none`: what item 6 follows to refuse a `const`
    /// that holds an import (`eta`'s alias walk).
    value_of: []Node.OptionalIndex,
    /// One slot per name, for the whole module: bound at the top level of
    /// this file by a `const` or a function, which nothing emitted assigns
    /// (`countStmt` asserts it). Item 6's callee may be one; a name this
    /// module's `import` binds is not one.
    top_stable: []bool,
    /// The value of a top-level `const_decl` of this file, or `none`:
    /// `value_of` for the module's own level.
    top_value: []Node.OptionalIndex,
    /// One slot per name, for the whole module: bound at the top level of
    /// this file by a function, which is hoisted, or by a `const` whose
    /// statement has been planned: what `initialised` is to a local
    /// `const`. Item 6 asks it of an arrow made as the module loads.
    top_bound: []bool,
    /// How many functions enclose the node being planned. At 0 it is
    /// evaluated as the module loads.
    func_depth: u32 = 0,
    /// The modules this one imports a name of.
    import_modules: std.ArrayList(JsIr.Symbol.Optional) = .empty,
    /// One slot per name, for the whole module: bound by a specifier of an
    /// `import_stmt` — a sibling's export, the runtime's, or under
    /// `--release` another beni module's emitted function. Item 6 never
    /// reduces to a `const` that holds one: the printer's veto sees only
    /// the name written, and a hand-written function may read what an
    /// emitted one never does.
    imported: []bool,
    dropped: []u32,
    /// One bit per node: a discarded statement (`runKeeping`'s
    /// `discarded`) holding no store, still dropped. `keepRead` clears
    /// the bit of one that binds or assigns a name a statement written reads.
    listed: []u32 = &.{},
    /// The discarded statements the last count skipped.
    skipped: std.ArrayList(Index) = .empty,
    /// One bit per node: a statement a call was moved into (`readsBefore`'s
    /// rule), never dropped for want of a read, though, unlike a `kept` one,
    /// judged by what it does like any other.
    pinned: []u32,
    inlined: []Node.OptionalIndex,
    /// `Plan.repeated`.
    repeated: []u32,
    /// The declaration statements of the top-level declaration being
    /// counted, whose `repeated` bit is decided once its count is whole.
    binders: std.ArrayList(Index) = .empty,
    /// `runKeeping`'s `mutable`: bases no fold may rest on.
    mutable: []const NameIndex = &.{},
    /// The `ident` node `exprUses` last matched, which `findUse` reads back
    /// as the use site. One slot rather than a returned pair, because the
    /// count and the node are wanted at different depths of the same walk.
    found: Node.OptionalIndex = .none,
    /// The statement `findUse` found its use in.
    found_in: Index = undefined,
    /// Whether the value `pureValue` last accepted reads a field.
    reads_field: bool = false,
    /// `pureValue` asked for a value whose one read is in the next statement
    /// (`list`'s next-statement rule): a name written through, or rebound,
    /// elsewhere in the declaration is not written between the two.
    next_statement: bool = false,
    /// While `readsBefore` asks for a value that may have an effect: only
    /// names and literals may be evaluated before its read.
    names_only: bool = false,
    /// `copy`'s use sites, found by `ownUsesInto`.
    found_all: std.ArrayList(Index) = .empty,

    const Use = struct {
        list: u32 = std.math.maxInt(u32),
        stmt: u32 = 0,
        node: Node.OptionalIndex = .none,
    };

    // ---- The counting walk ------------------------------------------------

    /// Reset a slot the first time this declaration touches it.
    fn touch(o: *Opt, i: u32) void {
        if (o.stamp[i] == o.current) return;
        o.stamp[i] = o.current;
        o.uses[i] = 0;
        o.kept_uses[i] = 0;
        o.decls[i] = 0;
        o.binds[i] = 0;
        o.assigned[i] = false;
        o.rebound[i] = false;
        o.let_bound[i] = false;
        o.func_bound[i] = false;
        o.initialised[i] = false;
        o.value_of[i] = .none;
    }

    fn use(o: *Opt, n: NameIndex) void {
        const i = n.unwrap() orelse return;
        if (i >= o.uses.len) return;
        o.touch(i);
        o.uses[i] += 1;
        if (o.in_listed == 0) o.kept_uses[i] += 1;
        o.use_at[i] = .{};
    }

    fn declare(o: *Opt, n: NameIndex) void {
        const i = n.unwrap() orelse return;
        if (i >= o.decls.len) return;
        o.touch(i);
        o.decls[i] += 1;
        o.bind(i);
    }

    /// One more binding of name `i`, a declaration or a parameter.
    fn bind(o: *Opt, i: u32) void {
        o.binds[i] += 1;
    }

    fn readOf(o: *Opt, i: u32, comptime field: []const u8) u32 {
        if (o.stamp[i] != o.current) return 0;
        return @field(o, field)[i];
    }

    /// A per-declaration flag, false for a slot this declaration never touched.
    fn flagOf(o: *Opt, i: u32, comptime field: []const u8) bool {
        if (o.stamp[i] != o.current) return false;
        return @field(o, field)[i];
    }

    /// One walk of a top-level declaration's statements. Every name-carrying
    /// slot is either a DECLARATION (the name slot of a declaration
    /// statement), a PROPERTY (a `member`'s key, a `property`'s key, the
    /// `imported` half of a sibling specifier — none of which is a binding at
    /// all) or a use. An `assign_stmt`'s target is an `ident` and is therefore
    /// counted as a use too, which is exactly right: it is what keeps §7's
    /// `let $t$n;` above an `if`/`else` chain from being dropped out from
    /// under the assignments that fill it.
    fn countStmt(o: *Opt, stmt: Index) Allocator.Error!void {
        // A discarded statement still dropped is not written: what it reads
        // is counted, but not as a read of a statement written
        // (`kept_uses`, which `keepRead` judges by).
        if (o.isListed(stmt)) {
            try o.skipped.append(o.arena, stmt);
            o.in_listed += 1;
            defer o.in_listed -= 1;
            return o.countBody(stmt);
        }
        return o.countBody(stmt);
    }

    fn countBody(o: *Opt, stmt: Index) Allocator.Error!void {
        const d = o.ir.data(stmt);
        switch (o.ir.tag(stmt)) {
            .import_stmt => {
                const imp = o.ir.extraData(@fromBackingInt(@intCast(d.lhs)), JsIr.Import);
                for (o.ir.extraSlice(imp.specs(), JsIr.Specifier)) |spec| {
                    o.declare(spec.local);
                    if (spec.local.unwrap()) |i| if (i < o.imported.len) {
                        o.imported[i] = true;
                        const from = o.ir.name(spec.local).module;
                        if (from != .none and !o.importsFrom(from)) try o.import_modules.append(o.arena, from);
                    };
                }
            },
            .export_stmt => for (o.ir.extraSlice(JsIr.inlineRange(d), NameIndex)) |n| o.use(n),
            .const_decl => {
                try o.binders.append(o.arena, stmt);
                const n: NameIndex = @fromBackingInt(@intCast(d.lhs));
                o.declare(n);
                if (n.unwrap()) |i| if (i < o.value_of.len) {
                    o.value_of[i] = @as(Index, @fromBackingInt(@intCast(d.rhs))).toOptional();
                };
                try o.countExpr(@fromBackingInt(@intCast(d.rhs)));
            },
            .let_decl => {
                try o.binders.append(o.arena, stmt);
                const n: NameIndex = @fromBackingInt(@intCast(d.lhs));
                o.declare(n);
                if (n.unwrap()) |i| if (i < o.let_bound.len) {
                    o.let_bound[i] = true;
                };
                if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap()) |v| try o.countExpr(v);
            },
            .func_decl, .gen_decl => {
                try o.binders.append(o.arena, stmt);
                const n: NameIndex = @fromBackingInt(@intCast(d.lhs));
                o.declare(n);
                if (n.unwrap()) |i| if (i < o.func_bound.len) {
                    o.func_bound[i] = true;
                };
                try o.countFunc(@fromBackingInt(@intCast(d.rhs)));
            },
            .assign_stmt => {
                o.markAssigned(@fromBackingInt(@intCast(d.lhs)));
                if (o.ir.tag(@fromBackingInt(@intCast(d.lhs))) == .ident) if (@as(NameIndex, @fromBackingInt(@intCast(o.ir.data(@fromBackingInt(@intCast(d.lhs))).lhs))).unwrap()) |i| if (i < o.rebound.len) {
                    o.touch(i);
                    o.rebound[i] = true;
                    // Item 6 rests on it: no emitted statement rebinds a
                    // top-level `const` or function (a `const` cannot be
                    // assigned; module state is a `let`).
                    std.debug.assert(!o.top_stable[i]);
                };
                try o.countExpr(@fromBackingInt(@intCast(d.lhs)));
                try o.countExpr(@fromBackingInt(@intCast(d.rhs)));
            },
            .return_stmt => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |v| try o.countExpr(v),
            .if_stmt => {
                try o.countExpr(@fromBackingInt(@intCast(d.lhs)));
                const branches = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.If);
                try o.countStmts(branches.thenBody());
                try o.countStmts(branches.elseBody());
            },
            // A label shares the binding namespace (§9 item 2), so a name a
            // label holds is not a name a binding may be dropped under.
            .while_true, .block_stmt => {
                o.use(@fromBackingInt(@intCast(d.lhs)));
                try o.countStmts(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))));
            },
            .break_stmt, .continue_stmt => o.use(@fromBackingInt(@intCast(d.lhs))),
            // The loop variable is bound per iteration, like a parameter.
            .for_of => {
                const n: NameIndex = @fromBackingInt(@intCast(d.lhs));
                o.use(n);
                if (n.unwrap()) |i| if (i < o.binds.len) o.bind(i);
                const f = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.ForOf);
                // The iterable is in the loop binding's scope when printed
                // (ownUses), so it is never an indexed substitution site.
                const old_list = o.use_list;
                o.use_list = std.math.maxInt(u32);
                try o.countExpr(f.iterable);
                o.use_list = old_list;
                try o.countStmts(f.body());
            },
            .switch_stmt => {
                try o.countExpr(@fromBackingInt(@intCast(d.lhs)));
                for (o.ir.extraSlice(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))), Index)) |c| try o.countStmt(c);
            },
            .switch_case => {
                const old_list = o.use_list;
                defer o.use_list = old_list;
                o.use_list = std.math.maxInt(u32);
                if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |t| try o.countExpr(t);
                try o.countStmts(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))));
            },
            .expr_stmt, .throw_stmt => try o.countExpr(@fromBackingInt(@intCast(d.lhs))),
            .try_stmt => {
                const t = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.Try);
                try o.countStmts(t.body());
                try o.countStmts(t.finalBody());
                try o.countStmts(t.catchBody());
            },
            else => {},
        }
    }

    fn countStmts(o: *Opt, range: JsIr.SubRange) Allocator.Error!void {
        const old_list = o.use_list;
        const old_stmt = o.use_stmt;
        defer {
            o.use_list = old_list;
            o.use_stmt = old_stmt;
        }
        o.use_list = @backingInt(range.start);
        for (o.ir.extraSlice(range, Index), 0..) |stmt, i| {
            o.use_stmt = @intCast(i);
            try o.countStmt(stmt);
        }
    }

    /// Mark the root of an assignment target. `a.b = c` mutates `a`'s object
    /// and not `a`, but a chain rooted at `a` is refused either way: the
    /// cheaper rule is the one nobody has to reason about at a call site.
    ///
    /// No budget: running out of one here would leave the
    /// root unmarked — "not assigned", the unsafe answer — so the walk goes
    /// to the root of the chain. It is linear in the chain and the IR is a
    /// tree, so it ends.
    fn markAssigned(o: *Opt, target: Index) void {
        var node = target;
        while (true) {
            const d = o.ir.data(node);
            switch (o.ir.tag(node)) {
                .ident => {
                    const i = @as(NameIndex, @fromBackingInt(@intCast(d.lhs))).unwrap() orelse return;
                    if (i >= o.assigned.len) return;
                    o.touch(i);
                    o.assigned[i] = true;
                    return;
                },
                .member, .index_get => node = @fromBackingInt(@intCast(d.lhs)),
                else => return,
            }
        }
    }

    fn countFunc(o: *Opt, record: JsIr.ExtraIndex) Allocator.Error!void {
        const f = o.ir.extraData(record, JsIr.Func);
        // A parameter is counted as a READ, not as a declaration. It shadows
        // rather than binds anything this pass may touch, and counting it as
        // a read is the conservative half of the two.
        for (o.ir.extraSlice(f.params(), NameIndex)) |n| {
            o.use(n);
            const i = n.unwrap() orelse continue;
            if (i < o.binds.len) o.bind(i);
        }
        try o.countStmts(f.body());
    }

    /// Iterative, over `stack` (`JsIr.pushOperands`): an expression
    /// is as deep as the longest chain the compiler built.
    fn countExpr(o: *Opt, root: Index) Allocator.Error!void {
        const base = o.stack.items.len;
        defer o.stack.shrinkRetainingCapacity(base);
        try o.stack.append(o.arena, root);
        while (o.stack.items.len > base) {
            const node = JsIr.popOperand(&o.stack).?;
            switch (o.ir.tag(node)) {
                .ident => {
                    const n: NameIndex = @fromBackingInt(@intCast(o.ir.data(node).lhs));
                    o.use(n);
                    if (n.unwrap()) |i| if (i < o.use_at.len) {
                        o.use_at[i] = .{ .list = o.use_list, .stmt = o.use_stmt, .node = node.toOptional() };
                    };
                },
                .arrow => try o.countFunc(@fromBackingInt(@intCast(o.ir.data(node).lhs))),
                // A store of an in-place update (`JsIr.Node.Tag.assign`): its
                // target's root is marked as an `assign_stmt`'s is, so no
                // chain rooted there moves.
                .assign => {
                    o.markAssigned(@fromBackingInt(@intCast(o.ir.data(node).lhs)));
                    try o.ir.pushOperands(o.arena, &o.stack, node);
                },
                else => try o.ir.pushOperands(o.arena, &o.stack, node),
            }
        }
    }

    /// Every statement list BELOW one top-level declaration, in emission
    /// order. The module body itself is never a list here: its bindings are
    /// top-level declarations, `Reach` owns what those ship (§9), another
    /// file reads them through an `import`, and "per function body" is what
    /// §9 item 1 says. A name that carries a module qualifier is refused a
    /// second time in `list`, so the exclusion holds either way.
    fn planStmt(o: *Opt, stmt: Index) Allocator.Error!void {
        const d = o.ir.data(stmt);
        switch (o.ir.tag(stmt)) {
            // Planned, the `const` is bound at every statement after it
            // (`initialised`); an arrow in its own value, or in an earlier
            // statement, is evaluated before it is.
            .const_decl => {
                try o.planExpr(@fromBackingInt(@intCast(d.rhs)));
                if (@as(NameIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |i| if (i < o.initialised.len and o.stamp[i] == o.current) {
                    o.initialised[i] = true;
                };
            },
            .let_decl => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap()) |v| try o.planExpr(v),
            .func_decl, .gen_decl => try o.planFunc(@fromBackingInt(@intCast(d.rhs))),
            .assign_stmt => {
                try o.planExpr(@fromBackingInt(@intCast(d.lhs)));
                try o.planExpr(@fromBackingInt(@intCast(d.rhs)));
            },
            .return_stmt => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |v| try o.planExpr(v),
            .if_stmt => {
                try o.planExpr(@fromBackingInt(@intCast(d.lhs)));
                const branches = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.If);
                try o.planList(branches.thenBody());
                try o.planList(branches.elseBody());
            },
            .while_true, .block_stmt => try o.planList(o.ir.subRange(@fromBackingInt(@intCast(d.rhs)))),
            .for_of => {
                const f = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.ForOf);
                try o.planExpr(f.iterable);
                try o.planList(f.body());
            },
            .switch_stmt => {
                try o.planExpr(@fromBackingInt(@intCast(d.lhs)));
                for (o.ir.extraSlice(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))), Index)) |c| try o.planStmt(c);
            },
            .switch_case => try o.planList(o.ir.subRange(@fromBackingInt(@intCast(d.rhs)))),
            .expr_stmt, .throw_stmt => try o.planExpr(@fromBackingInt(@intCast(d.lhs))),
            // Each block is a list of its own, planned as one: `findUse`
            // never leaves a list and stops at the `try` itself, which
            // evaluates nothing of its own, so no binding moves across
            // the boundary in either direction — into the guarded block,
            // where a throw would now run the cleanup, or out of it.
            .try_stmt => {
                const t = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.Try);
                try o.planList(t.body());
                try o.planList(t.finalBody());
                try o.planList(t.catchBody());
            },
            else => {},
        }
    }

    fn planList(o: *Opt, range: JsIr.SubRange) Allocator.Error!void {
        try o.list(range);
        for (o.ir.extraSlice(range, Index)) |s| try o.planStmt(s);
    }

    /// Whether this module imports a name of `module`, which is evaluated
    /// before it then.
    fn importsFrom(o: *const Opt, module: JsIr.Symbol.Optional) bool {
        return std.mem.indexOfScalar(JsIr.Symbol.Optional, o.import_modules.items, module) != null;
    }

    fn planFunc(o: *Opt, record: JsIr.ExtraIndex) Allocator.Error!void {
        o.func_depth += 1;
        defer o.func_depth -= 1;
        try o.planList(o.ir.extraData(record, JsIr.Func).body());
    }

    /// Find the `arrow`s an expression holds; their bodies are statement
    /// lists like any other. Iterative, like `countExpr`.
    fn planExpr(o: *Opt, root: Index) Allocator.Error!void {
        const base = o.stack.items.len;
        defer o.stack.shrinkRetainingCapacity(base);
        try o.stack.append(o.arena, root);
        while (o.stack.items.len > base) {
            const node = JsIr.popOperand(&o.stack).?;
            switch (o.ir.tag(node)) {
                .arrow => {
                    const record: JsIr.ExtraIndex = @fromBackingInt(@intCast(o.ir.data(node).lhs));
                    try o.planFunc(record);
                    if (o.ir.data(node).rhs == Node.arrow_plain) o.eta(node, record);
                },
                else => try o.ir.pushOperands(o.arena, &o.stack, node),
            }
        }
    }

    /// §9 item 6: a plain arrow whose body is exactly `return f(p₁, …, pₙ)`
    /// over its own parameters, in order, each once, is printed as `f` when
    /// `f` denotes the same function at every call of the arrow as where the
    /// arrow was made — a parameter, a local `const` or a top-level `const`
    /// or function of this file, or another module's export, that no
    /// `assign_stmt` targets. A name the build imports from a hand-written
    /// file — a sibling's export, the runtime — is the printer's to veto
    /// (`Print.resolve`), since only the join knows the imports: a sibling
    /// may read `arguments` or `this` where emitted code never does. Beni
    /// has no function identity, so the
    /// two objects the lambda gave and the one `f` is are told apart by no
    /// program. Decided after the arrow's own lists were planned, and after
    /// every list that encloses the arrow (`planList` plans a list's
    /// bindings before it descends into their statements), so a callee item
    /// 1 substitutes is already recorded and is read through the plan:
    /// `const g = f; … λa b → g a b` reduces to `f`, with the tests run on
    /// `f`, the name the printer writes; a callee whose substitution is not
    /// a name (a function made once and used here) is left as written. A
    /// substitution's target is never itself substituted (`compress`) and an
    /// arrow's replacement is always an `ident`, so `Print.resolve` ends in
    /// two steps.
    fn eta(o: *Opt, arrow: Index, record: JsIr.ExtraIndex) void {
        const f = o.ir.extraData(record, JsIr.Func);
        const body = o.ir.extraSlice(f.body(), Index);
        if (body.len != 1 or o.ir.tag(body[0]) != .return_stmt) return;
        const call = @as(Node.OptionalIndex, @fromBackingInt(@intCast(o.ir.data(body[0]).lhs))).unwrap() orelse return;
        if (o.ir.tag(call) != .call) return;
        // A `Js.apply`: the callee is a host value by type, which may read
        // the arguments a host passes past the lambda's, or `this`.
        if (o.ir.host(call)) return;
        const cd = o.ir.data(call);
        const callee: Index = @fromBackingInt(@intCast(cd.lhs));
        if (o.ir.tag(callee) != .ident) return;
        const params = o.ir.extraSlice(f.params(), NameIndex);
        const args = o.ir.extraSlice(o.ir.subRange(@fromBackingInt(@intCast(cd.rhs))), Index);
        if (args.len != params.len) return;
        const written: NameIndex = @fromBackingInt(@intCast(o.ir.data(callee).lhs));
        if (written == .none) return;
        for (params, args, 0..) |pn, arg, i| {
            if (o.ir.tag(arg) != .ident) return;
            if (@as(NameIndex, @fromBackingInt(@intCast(o.ir.data(arg).lhs))) != pn) return;
            if (pn == written) return;
            for (params[0..i]) |q| if (q == pn) return;
        }
        // The name the printer writes: item 1's substitution of the callee
        // when it has one and it is a name, else the callee itself.
        var target = callee;
        if (o.inlined[callee.int()].unwrap()) |r| {
            if (o.ir.tag(r) != .ident or o.inlined[r.int()] != .none) return;
            target = r;
        }
        const name: NameIndex = @fromBackingInt(@intCast(o.ir.data(target).lhs));
        const i = name.unwrap() orelse return;
        if (i >= o.uses.len) return;
        for (o.mutable) |m| if (m == name) return;
        if (o.flagOf(i, "assigned")) return;
        const bound_here = o.readOf(i, "binds");
        if (bound_here == 0) {
            // Not a binding of this declaration: a top-level `const` or
            // function of this file, or another module's export (a
            // qualified name; a sibling's is the printer's to veto), or
            // nothing this pass may rely on — the module's own top-level
            // `let`, or a name this module's `import` binds.
            if (!(o.top_stable[i] or o.ir.name(name).module != .none)) return;
            // Made as the module loads, the arrow would read the name
            // there, where the lambda read it when called: the name must be
            // bound by then. A `const` of a later statement is not (a
            // recursive group, a derived function before the one it calls),
            // nor is a name of a module that no `import` orders before this
            // one (a body `Spec` copied may name one, `Spec.moduleDeps`).
            // Inside a function the read waits for the call, and what runs
            // as the module loads finds every name it reaches bound
            // (`Lower.emissionOrder`).
            if (o.func_depth == 0 and !(if (o.top_stable[i]) o.top_bound[i] else o.importsFrom(o.ir.name(name).module))) return;
        } else {
            // Bound once here: a parameter (no declaration), a local
            // `const` or an inner function (one declaration). Never a `let`,
            // and never a name bound twice, whose one `NameIndex` would
            // then mean two bindings. A local `const` only once its
            // statement is planned: bound at the arrow's evaluation, not
            // merely in scope there (an inner function is hoisted).
            if (bound_here != 1 or o.readOf(i, "decls") > 1 or o.flagOf(i, "let_bound")) return;
            if (o.readOf(i, "decls") == 1 and !o.flagOf(i, "func_bound") and !o.flagOf(i, "initialised")) return;
        }
        // The name's value: a `const` that holds a name an `import` binds,
        // directly or through `const` aliases, holds a function this pass
        // knows nothing of — a sibling's, which may read `arguments` or
        // `this` — and the printer's veto sees only the name written. A
        // `const` whose value is anything else, a parameter, a `let` and a
        // function end the walk: what they hold is an emitted function, a
        // `Js.Value` only a marked `Js.apply` calls, or a value a `Js.to`
        // cast, whose writer answers for it (`boundary.md` §4.2).
        var j = i;
        var steps: u32 = 0;
        while (steps < 64) : (steps += 1) {
            const value = (if (o.readOf(j, "binds") != 0)
                (if (o.readOf(j, "decls") == 1 and !o.flagOf(j, "let_bound")) o.value_of[j] else Node.OptionalIndex.none)
            else if (o.top_stable[j]) o.top_value[j] else Node.OptionalIndex.none).unwrap() orelse break;
            if (o.ir.tag(value) != .ident) break;
            const held: NameIndex = @fromBackingInt(@intCast(o.ir.data(value).lhs));
            const k = held.unwrap() orelse break;
            if (k >= o.uses.len) break;
            if (o.imported[k] or o.ir.name(held).module != .none) return;
            j = k;
        }
        // At the bound the chain is not known to end in an emitted
        // function: refuse, the safe exit. Unreachable today — an earlier
        // pass folds a chain of `const` aliases to one — and kept so.
        if (steps == 64) return;
        o.inlined[arrow.int()] = target.toOptional();
    }

    fn list(o: *Opt, range: JsIr.SubRange) Allocator.Error!void {
        const stmts = o.ir.extraSlice(range, Index);
        for (stmts, 0..) |stmt, i| {
            const t = o.ir.tag(stmt);
            if (t != .const_decl and t != .let_decl) continue;
            const d = o.ir.data(stmt);
            const n: NameIndex = @fromBackingInt(@intCast(d.lhs));
            const idx = n.unwrap() orelse continue;
            if (idx >= o.uses.len) continue;
            // A qualified name crosses a file (§9 item 2's first namespace);
            // nothing local may be concluded about it here.
            if (o.ir.name(n).module != .none) continue;

            if (o.readOf(idx, "uses") == 0) {
                const at = stmt.int();
                const held = (o.kept[at / 32] | o.pinned[at / 32]) & (@as(u32, 1) << @intCast(at % 32)) != 0;
                if (!held and !try o.ir.holdsStore(o.arena, &o.stack, stmt)) o.drop(stmt);
                continue;
            }
            if (try o.copy(stmts[i + 1 ..], stmt, n, idx)) continue;
            if (t != .const_decl) continue;
            if (o.readOf(idx, "uses") != 1 or o.readOf(idx, "decls") != 1) continue;
            const value: Index = @fromBackingInt(@intCast(d.rhs));
            // A function made once and used once: made where it is used
            // (`backend.md` §9 item 1, amended 2026-10-17). Making one does
            // nothing and reads nothing until it is called, so it moves past
            // any statement; the use is in a later statement's own
            // expressions, so it is still made once.
            if (o.ir.tag(value) == .arrow) {
                if (o.findAnyUse(range, i, n)) |at| {
                    o.drop(stmt);
                    o.inlined[at.int()] = value.toOptional();
                }
                continue;
            }
            // A property read that may have an effect — a `Js.get` of a
            // property some call may write — is evaluated where it stands:
            // folded into its use it would move past whatever that use's
            // statement evaluates first. A name or a literal cannot change.
            const here = stmt.int();
            const listed = o.kept[here / 32] & (@as(u32, 1) << @intCast(here % 32)) != 0;
            if (listed and o.ir.tag(value) == .member) continue;
            // A value that calls, constructs and assigns nothing, read once
            // in the very next statement before anything there may write
            // (`backend.md` §9 item 1, amended 2026-10-23, #896): nothing
            // runs between where it is made and where it is read, so it
            // reads the same there, whatever the declaration writes through
            // its names elsewhere — a root factory's handlers write the
            // slice its bindings read, which the rules below refuse.
            if (!listed and i + 1 < stmts.len and o.nextStatementValue(value)) next: {
                const after = stmts[i + 1];
                o.found = .none;
                if (try o.ownUses(after, n) != 1) break :next;
                const at = o.found.unwrap() orelse break :next;
                // `cleanBefore` answers false for a statement kind it does not
                // walk, so a new kind does not opt in unasked.
                if (!o.cleanBefore(after, at)) break :next;
                o.drop(stmt);
                o.inlined[at.int()] = o.compress(value).toOptional();
                continue;
            }
            // A value lowering does not keep for an effect, read once in the
            // very next statement's own expressions, where everything
            // evaluated before the read is a name nothing rebinds, a literal,
            // a field read or an index read (`backend.md` §9 item 1, amended
            // 2026-10-24, #934): it writes nothing, so those reads answer
            // the same after it, and nothing it could throw past is a write.
            // A read in a conditional's branch or a logical operator's right
            // side is not taken: it would not always be evaluated.
            // A value lowering keeps for an effect, or one that writes a
            // record in place, moves past names and literals alone: no
            // effect rebinds a name `unchangedName` takes, but one may write
            // a field or an element that a read before it would see.
            if (i + 1 < stmts.len) reads: {
                const after = stmts[i + 1];
                o.found = .none;
                if (try o.ownUses(after, n) != 1) break :reads;
                const at = o.found.unwrap() orelse break :reads;
                o.names_only = listed or try o.ir.holdsStore(o.arena, &o.stack, stmt);
                defer o.names_only = false;
                if (!o.readsBefore(after, at)) break :reads;
                // No taller than lowering lets an expression grow before it
                // binds it to a name (`JsIr.nesting.spill`): a value lowering
                // spilled to bound a chain's nesting is not folded back.
                if (o.height(value, 0) + o.stmtHeight(after) > JsIr.nesting.spill) break :reads;
                // Its read must stay: not in a statement already dropped (a
                // discarded value). A value kept for an effect makes the one
                // it moves into kept as the binding was, so no later rule
                // drops or moves the effect as if the statement were pure; any
                // other value that calls something pins it, never dropped
                // unread. A binding a specialisation pass made can hold a call
                // with an effect and not be listed (#944).
                const ai = after.int();
                if (o.dropped[ai / 32] & (@as(u32, 1) << @intCast(ai % 32)) != 0) break :reads;
                const bit = @as(u32, 1) << @intCast(ai % 32);
                if (o.names_only) o.kept[ai / 32] |= bit else if (o.mayWriteIn(value, null, 0) != .clean) o.pinned[ai / 32] |= bit;
                o.drop(stmt);
                o.inlined[at.int()] = o.compress(value).toOptional();
                continue;
            }
            // A value made only of beni field reads, names and literals
            // (`backend.md` §9 item 1, amended 2026-10-18). It does nothing
            // and cannot throw, but a write of the record it reads would
            // change its answer, so it moves only past statements that
            // can write nothing (`findUseAcross`). One that reads no field
            // — a literal, a name nothing reassigns — answers the same
            // anywhere, and moves past any statement.
            // A name: the object it holds is the same object wherever it is
            // read, whatever writes a property of it (a record written in
            // place, `ownership-checker.md` §31.10), so only a rebinding of
            // the name — `rebound`, not `assigned` — keeps it where it is.
            // A name an earlier fold wrote a value at is that value, which the
            // rules below judge.
            if (!listed and o.ir.tag(value) == .ident and o.inlined[value.int()] == .none) bare: {
                const vn: NameIndex = @fromBackingInt(@intCast(o.ir.data(value).lhs));
                const vi = vn.unwrap() orelse break :bare;
                if (vi >= o.rebound.len or (o.stamp[vi] == o.current and o.rebound[vi])) break :bare;
                if (o.ir.name(vn).module != .none or o.readOf(vi, "binds") != 1) break :bare;
                if (std.mem.indexOfScalar(NameIndex, o.mutable, vn) != null) break :bare;
                if (o.findAnyUse(range, i, n)) |at| {
                    o.drop(stmt);
                    o.inlined[at.int()] = o.compress(value).toOptional();
                }
                continue;
            }
            if (!listed) {
                o.reads_field = false;
                if (o.pureValue(value, 0) != null) {
                    const found = if (o.reads_field) try o.findUseAcross(stmts[i + 1 ..], n) else o.findAnyUse(range, i, n);
                    if (found) |at| {
                        o.drop(stmt);
                        o.inlined[at.int()] = o.compress(value).toOptional();
                    }
                    continue;
                }
            }
            // An alias of a value an earlier fold moved here is judged as that
            // value: a call is no chain (the review of #945).
            const base = o.chainBase(o.compress(value)) orelse continue;
            if (base.unwrap()) |b| {
                if (b < o.assigned.len and o.stamp[b] == o.current and o.assigned[b]) continue;
                if (std.mem.indexOfScalar(NameIndex, o.mutable, base) != null) continue;
            }
            const at = try o.findUse(stmts[i + 1 ..], n) orelse continue;
            // A member chain is a read some call may change: in its use's
            // statement nothing that may write is evaluated before it.
            const target = o.compress(value);
            if (o.ir.tag(target) == .member and !o.cleanBefore(o.found_in, at)) continue;
            o.drop(stmt);
            o.inlined[at.int()] = target.toOptional();
        }
    }

    /// **A copy of a name** (`backend.md` §9 item 1, amended 2026-10-02):
    /// `const f = e` (or a `let` nothing assigns) read more than once,
    /// whose initialiser is — after `compress` — a local `e` bound once in
    /// the declaration and assigned nowhere, is `e` at every use, when every
    /// use is in the own expressions of the statements after it in its list
    /// (`ownUses`: none in a branch, a loop body or a function, where
    /// another binding could come to be spelt as `e`). `e` holds one value
    /// from its binding on and is in scope wherever `f` is, so each use
    /// reads what it read. True when the binding is planned away.
    fn copy(o: *Opt, rest: []const Index, stmt: Index, n: NameIndex, idx: u32) Allocator.Error!bool {
        const t = o.ir.tag(stmt);
        const uses = o.readOf(idx, "uses");
        if (uses < 2 or o.readOf(idx, "binds") != 1 or o.stamp[idx] != o.current or o.rebound[idx]) return false;
        const at = stmt.int();
        if (o.kept[at / 32] & (@as(u32, 1) << @intCast(at % 32)) != 0) return false;
        const init: Index = switch (t) {
            .const_decl => @fromBackingInt(@intCast(o.ir.data(stmt).rhs)),
            .let_decl => @as(Node.OptionalIndex, @fromBackingInt(@intCast(o.ir.data(stmt).rhs))).unwrap() orelse return false,
            else => return false,
        };
        const value = o.compress(init);
        if (o.ir.tag(value) != .ident) return false;
        const e: NameIndex = @fromBackingInt(@intCast(o.ir.data(value).lhs));
        const ei = e.unwrap() orelse return false;
        if (ei >= o.binds.len or o.ir.name(e).module != .none) return false;
        if (o.readOf(ei, "binds") != 1 or (o.stamp[ei] == o.current and o.rebound[ei])) return false;
        if (std.mem.indexOfScalar(NameIndex, o.mutable, e) != null) return false;
        const base = o.found_all.items.len;
        defer o.found_all.shrinkRetainingCapacity(base);
        for (rest) |later| {
            if (o.found_all.items.len - base >= uses) break;
            try o.ownUsesInto(later, n);
        }
        if (o.found_all.items.len - base != uses) return false;
        o.drop(stmt);
        for (o.found_all.items[base..]) |use_site| o.inlined[use_site.int()] = value.toOptional();
        return true;
    }

    /// `ownUses`, every `ident` of `n` found appended to `found_all`.
    fn ownUsesInto(o: *Opt, stmt: Index, n: NameIndex) Allocator.Error!void {
        const d = o.ir.data(stmt);
        switch (o.ir.tag(stmt)) {
            .const_decl => try o.exprUsesInto(@fromBackingInt(@intCast(d.rhs)), n),
            .let_decl => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap()) |v| try o.exprUsesInto(v, n),
            .return_stmt => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |v| try o.exprUsesInto(v, n),
            .assign_stmt => {
                try o.exprUsesInto(@fromBackingInt(@intCast(d.lhs)), n);
                try o.exprUsesInto(@fromBackingInt(@intCast(d.rhs)), n);
            },
            .if_stmt, .switch_stmt => try o.exprUsesInto(@fromBackingInt(@intCast(d.lhs)), n),
            // Never into a loop's head (`ownUses`): none is recorded, so a
            // copy with a use there is declined.
            .for_of => {},
            .expr_stmt, .throw_stmt => try o.exprUsesInto(@fromBackingInt(@intCast(d.lhs)), n),
            else => {},
        }
    }

    fn exprUsesInto(o: *Opt, root: Index, n: NameIndex) Allocator.Error!void {
        const base = o.stack.items.len;
        defer o.stack.shrinkRetainingCapacity(base);
        try o.stack.append(o.arena, root);
        while (o.stack.items.len > base) {
            const node = JsIr.popOperand(&o.stack).?;
            switch (o.ir.tag(node)) {
                .ident => if (@as(NameIndex, @fromBackingInt(@intCast(o.ir.data(node).lhs))) == n) try o.found_all.append(o.arena, node),
                .arrow => {},
                else => try o.ir.pushOperands(o.arena, &o.stack, node),
            }
        }
    }

    /// The node a substitution records: `value` itself, or — when `value` is
    /// an `ident` that is already some earlier binding's single use — what
    /// THAT substitution records. **Path compression at creation**,
    /// and the reason `Plan.replacement` is one step with no budget.
    ///
    /// The invariant is that no recorded target is itself a substituted
    /// node, and it holds by induction over the order `list` visits
    /// bindings. A target is the initialiser of a binding at or before the
    /// one being planned; a node is substituted only as the use site of a
    /// binding planned LATER, and `findUse` finds a use only AFTER its
    /// binding in the same list — so no later binding can substitute a
    /// target already recorded. A nested statement list is planned after
    /// the list that holds it, but its bindings' uses are inside it, and a
    /// target is an atom or a member chain, which holds no list.
    ///
    /// Before this, `Printer.resolve` followed the chain for 64 steps and
    /// then printed the name it stopped at — a name whose binding this pass
    /// had dropped, which `Rename` spelt as whatever a live top-level held:
    /// `let x1 = x0 … x130 = x129 in x130` printed an unrelated constant.
    fn compress(o: *Opt, value: Index) Index {
        const target = if (o.ir.tag(value) == .ident) o.inlined[value.int()].unwrap() orelse value else value;
        std.debug.assert(o.ir.tag(target) != .ident or o.inlined[target.int()] == .none);
        return target;
    }

    /// Whether `stmt` is a discarded statement still dropped.
    fn isListed(o: *const Opt, stmt: Index) bool {
        const i = stmt.int();
        return o.listed[i / 32] & (@as(u32, 1) << @intCast(i % 32)) != 0;
    }

    /// Keep each discarded statement the last count skipped (`skipped`)
    /// that binds or assigns a name some statement written reads. A name is
    /// what it binds at its own level, and the root of every name it
    /// assigns outside a function it makes (one it makes never runs when it
    /// is dropped); a binding inside one of its blocks is that block's. An
    /// over-count is safe: a name a compiler-made name repeats keeps it, and
    /// the output is only longer. True when one was kept.
    fn keepRead(o: *Opt) Allocator.Error!bool {
        var kept_any = false;
        for (o.skipped.items) |stmt| {
            if (!try o.writesRead(stmt)) continue;
            const i = stmt.int();
            const bit = @as(u32, 1) << @intCast(i % 32);
            o.listed[i / 32] &= ~bit;
            o.dropped[i / 32] &= ~bit;
            kept_any = true;
        }
        return kept_any;
    }

    fn writesRead(o: *Opt, stmt: Index) Allocator.Error!bool {
        switch (o.ir.tag(stmt)) {
            .const_decl, .let_decl, .func_decl, .gen_decl => if (o.nameRead(@fromBackingInt(@intCast(o.ir.data(stmt).lhs)))) return true,
            else => {},
        }
        const base = o.stack.items.len;
        defer o.stack.shrinkRetainingCapacity(base);
        try o.stack.append(o.arena, stmt);
        while (o.stack.items.len > base) {
            const node = JsIr.popOperand(&o.stack).?;
            const d = o.ir.data(node);
            switch (o.ir.tag(node)) {
                .arrow, .func_decl, .gen_decl, .import_stmt, .export_stmt, .break_stmt, .continue_stmt => {},
                .const_decl => try o.stack.append(o.arena, @fromBackingInt(@intCast(d.rhs))),
                .let_decl => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap()) |v| try o.stack.append(o.arena, v),
                .return_stmt => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |v| try o.stack.append(o.arena, v),
                .assign_stmt, .assign => {
                    if (o.nameRead(o.rootName(@fromBackingInt(@intCast(d.lhs))))) return true;
                    try o.stack.appendSlice(o.arena, &.{ @fromBackingInt(@intCast(d.lhs)), @fromBackingInt(@intCast(d.rhs)) });
                },
                .expr_stmt, .throw_stmt => try o.stack.append(o.arena, @fromBackingInt(@intCast(d.lhs))),
                .if_stmt => {
                    const b = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.If);
                    try o.stack.append(o.arena, @fromBackingInt(@intCast(d.lhs)));
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(b.thenBody(), Index));
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(b.elseBody(), Index));
                },
                .while_true, .block_stmt => try o.stack.appendSlice(o.arena, o.ir.extraSlice(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))), Index)),
                .for_of => {
                    const f = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.ForOf);
                    try o.stack.append(o.arena, f.iterable);
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(f.body(), Index));
                },
                .switch_stmt => {
                    try o.stack.append(o.arena, @fromBackingInt(@intCast(d.lhs)));
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))), Index));
                },
                .switch_case => {
                    if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |t| try o.stack.append(o.arena, t);
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))), Index));
                },
                .try_stmt => {
                    const t = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.Try);
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(t.body(), Index));
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(t.finalBody(), Index));
                    try o.stack.appendSlice(o.arena, o.ir.extraSlice(t.catchBody(), Index));
                },
                else => try o.ir.pushOperands(o.arena, &o.stack, node),
            }
        }
        return false;
    }

    /// Whether a statement the last count wrote reads (or assigns) `n`.
    fn nameRead(o: *Opt, n: NameIndex) bool {
        const i = n.unwrap() orelse return false;
        if (i >= o.kept_uses.len) return false;
        return o.readOf(i, "kept_uses") > 0;
    }

    /// The name at the root of an assignment target: `x` of `x`, `x.a.b`
    /// or `x[i]`; `none` for another root.
    fn rootName(o: *Opt, target: Index) NameIndex {
        var node = target;
        while (true) switch (o.ir.tag(node)) {
            .ident => return @fromBackingInt(@intCast(o.ir.data(node).lhs)),
            .member, .index_get => node = @fromBackingInt(@intCast(o.ir.data(node).lhs)),
            else => return .none,
        };
    }

    fn drop(o: *Opt, node: Index) void {
        const i = node.int();
        o.dropped[i / 32] |= @as(u32, 1) << @intCast(i % 32);
    }

    /// §9's first condition: the initialiser is an atom or a member chain — a
    /// name, a literal, or `a.b.c` on one. Returns the chain's base name, or
    /// `.none` for a literal, or null when the initialiser is neither.
    ///
    /// A `template` is not an atom: its interpolations are work, and repeating
    /// work is the one thing the condition exists to forbid. `index_get` is
    /// not one either — `xs[i]` reads `i` as well, and `i` may be assigned.
    ///
    /// The budget is a conservative one: a member chain deeper than it
    /// answers null, which declines the fold (and, in `isPureReadConst`,
    /// stops the scan). Output is then unoptimised, never wrong.
    fn chainBase(o: *Opt, node: Index) ?NameIndex {
        var n = node;
        var budget: u32 = 64;
        while (budget > 0) : (budget -= 1) {
            const d = o.ir.data(n);
            switch (o.ir.tag(n)) {
                .ident => return @fromBackingInt(@intCast(d.lhs)),
                .field_name, .number, .string, .true_lit, .false_lit, .null_lit, .undefined_lit, .global_this, .import_meta_url, .worker_path, .this_lit => return .none,
                .member => n = @fromBackingInt(@intCast(d.lhs)),
                else => return null,
            }
        }
        return null;
    }

    /// §9's remaining conditions, as one forward scan of the statements after
    /// the binding.
    ///
    ///   - **the use is in the same statement list**: the scan never leaves
    ///     `rest`, and `ownUses` never descends into a nested statement range
    ///     — an `if`'s branches, a `switch`'s cases, a block's body, a loop's
    ///     body — nor into an `arrow`, whose body is a statement list of its
    ///     own. So a use inside a closure or a loop or a branch is seen as
    ///     "this statement does not use it in its own expressions" and stops
    ///     the scan, which is the last two rows of §9's table.
    ///   - **every statement between them is another such binding**: the scan
    ///     walks past a `const` whose initialiser is an atom or a member chain
    ///     and past nothing else. Nothing that survives is evaluated in
    ///     between, so nothing is reordered (`language.md` §6).
    ///
    /// The single use is declaration-wide (`uses[n] == 1` is the caller's
    /// precondition), so finding it in one statement's own expressions proves
    /// there is no other — which is why no subtree count is needed and the
    /// scan is cheap. Returns the `ident` node the substitution is recorded
    /// against.
    fn findUse(o: *Opt, rest: []const Index, n: NameIndex) Allocator.Error!?Index {
        for (rest, 0..) |stmt, seen| {
            if (seen >= scan_limit) return null;
            o.found = .none;
            const own = try o.ownUses(stmt, n);
            if (own == 1) {
                o.found_in = stmt;
                return o.found.unwrap();
            }
            if (own != 0) return null;
            if (!o.isPureReadConst(stmt)) return null;
        }
        return null;
    }

    /// A value whose making does nothing and reads nothing can move to
    /// its one read in a later statement's own expressions. The counting
    /// walk recorded its list, so a branch, closure, loop or try boundary
    /// cannot become a substitution site, however far away the read is.
    fn findAnyUse(o: *Opt, range: JsIr.SubRange, after: usize, n: NameIndex) ?Index {
        const site = o.use_at[n.unwrap().?];
        if (site.list != @backingInt(range.start) or site.stmt <= after) return null;
        const at = site.node.unwrap() orelse return null;
        o.found_in = o.ir.extraSlice(range, Index)[site.stmt];
        return at;
    }

    /// `findUse` for a value that reads a field (`pureValue`): the owner's
    /// ordering rule (`backend.md` §9 item 1, amended 2026-10-18). A field
    /// read is effect-free but not invariant: a write of its record, or of
    /// anything aliasing it, changes what it answers. So it moves past a
    /// statement only when that statement can write nothing (`writeFree`),
    /// and in its use's statement only when nothing that may write is
    /// evaluated before it (`cleanBefore`). Any call or `new` is taken as a
    /// write: nothing here proves a callee writes no record.
    fn findUseAcross(o: *Opt, rest: []const Index, n: NameIndex) Allocator.Error!?Index {
        for (rest, 0..) |stmt, seen| {
            if (seen >= scan_limit) return null;
            o.found = .none;
            const own = try o.ownUses(stmt, n);
            if (own == 1) {
                const at = o.found.unwrap() orelse return null;
                return if (o.cleanBefore(stmt, at)) at else null;
            }
            if (own != 0) return null;
            if (!o.writeFree(stmt)) return null;
        }
        return null;
    }

    /// A `const` or `let` whose initialiser calls nothing, constructs
    /// nothing and yields nothing (a function it makes runs nowhere here):
    /// a statement that can write no record. Every other statement — an
    /// assignment, a call standing alone, a branch or a loop — may.
    fn writeFree(o: *Opt, stmt: Index) bool {
        const d = o.ir.data(stmt);
        const init: Index = switch (o.ir.tag(stmt)) {
            .const_decl => @fromBackingInt(@intCast(d.rhs)),
            .let_decl => @as(Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap() orelse return true,
            else => return false,
        };
        return o.mayWriteIn(init, null, 0) == .clean;
    }

    const Before = enum { clean, dirty, found_clean, found_dirty };

    /// `JsIr.pushOperands` behind a call, for `mayWriteIn` and `height`,
    /// which recurse once per level. It is `inline` for the walks that keep
    /// their own stack. Inlined into a walk that recurses, its whole switch
    /// took space in every level's frame: in the Debug test binary
    /// (self-hosted x86_64, 2026-11-04) a `mayWriteIn` level was 4 128 B and
    /// a `height` level 4 224 B, so `height` at its cap needed more than
    /// `small_stack.size` (#1843). Behind the call each level is 384 B. The
    /// margin tests ("…'s levels take at most half of the small stack")
    /// hold them; `noinline` keeps an optimiser from undoing it.
    noinline fn operands(o: *Opt, kids: *std.ArrayList(Index), node: Index) Allocator.Error!void {
        return o.ir.pushOperands(o.arena, kids, node);
    }

    /// The levels `mayWriteIn` recurses before it answers `dirty`.
    const may_write_in_cap: u32 = 128;

    /// Whether `site` is reached in statement `stmt`'s own expressions, in
    /// evaluation order, before anything that may write.
    fn cleanBefore(o: *Opt, stmt: Index, site: Index) bool {
        const d = o.ir.data(stmt);
        var roots: [2]Index = undefined;
        const own: []const Index = switch (o.ir.tag(stmt)) {
            .const_decl => blk: {
                roots[0] = @fromBackingInt(@intCast(d.rhs));
                break :blk roots[0..1];
            },
            .let_decl, .return_stmt => blk: {
                const raw = if (o.ir.tag(stmt) == .let_decl) d.rhs else d.lhs;
                roots[0] = @as(Node.OptionalIndex, @fromBackingInt(@intCast(raw))).unwrap() orelse return false;
                break :blk roots[0..1];
            },
            .assign_stmt => blk: {
                roots[0] = @fromBackingInt(@intCast(d.lhs));
                roots[1] = @fromBackingInt(@intCast(d.rhs));
                break :blk roots[0..2];
            },
            .if_stmt, .switch_stmt, .expr_stmt, .throw_stmt => blk: {
                roots[0] = @fromBackingInt(@intCast(d.lhs));
                break :blk roots[0..1];
            },
            else => return false,
        };
        for (own) |root| switch (o.mayWriteIn(root, site, 0)) {
            .clean => {},
            .found_clean => return true,
            .dirty, .found_dirty => return false,
        };
        return false;
    }

    /// Walk `node` in evaluation order: whether `site` is met (when given),
    /// and whether a call, a `new` or a `yield` is evaluated before it — or
    /// anywhere, when it is not met. An `arrow`'s body runs elsewhere. Too
    /// deep counts as a write, so the fold is declined.
    fn mayWriteIn(o: *Opt, node: Index, site: ?Index, depth: u32) Before {
        if (site) |u| if (node == u) return .found_clean;
        if (depth > may_write_in_cap) {
            // Where the recursion stops, for the margin test; empty outside tests.
            small_stack.mark();
            return .dirty;
        }
        const tag = o.ir.tag(node);
        if (tag == .arrow) return .clean;
        var dirty = false;
        var kids: std.ArrayList(Index) = .empty;
        o.operands(&kids, node) catch return .dirty;
        // `pushOperands` pushes in reverse, so the last is evaluated first.
        var k = kids.items.len;
        while (k > 0) {
            k -= 1;
            switch (o.mayWriteIn(kids.items[k], site, depth + 1)) {
                .clean => {},
                .dirty => dirty = true,
                .found_clean => return if (dirty) .found_dirty else .found_clean,
                .found_dirty => return .found_dirty,
            }
        }
        const writes = switch (tag) {
            .call, .new_call, .assign => true,
            .unary => @as(JsIr.UnaryOp, @fromBackingInt(@intCast(o.ir.data(node).rhs))) == .yield,
            else => false,
        };
        return if (dirty or writes) .dirty else .clean;
    }

    /// Whether `site` is reached in statement `stmt`'s own expressions, in
    /// evaluation order, having evaluated only reads before it (`readsTo`)
    /// and in a position that is always evaluated. An assignment's target is
    /// a name or a field of one: its object is read first, and the store
    /// comes after the right-hand side.
    fn readsBefore(o: *Opt, stmt: Index, site: Index) bool {
        const d = o.ir.data(stmt);
        switch (o.ir.tag(stmt)) {
            .assign_stmt => {
                const target: Index = @fromBackingInt(@intCast(d.lhs));
                switch (o.ir.tag(target)) {
                    .ident => if (target == site or !o.unchangedName(target)) return false,
                    .member => switch (o.readsTo(@fromBackingInt(@intCast(o.ir.data(target).lhs)), site, 0)) {
                        .clean => {},
                        .found, .bad => return false,
                    },
                    else => return false,
                }
                return o.readsTo(@fromBackingInt(@intCast(d.rhs)), site, 0) == .found;
            },
            .const_decl => return o.readsTo(@fromBackingInt(@intCast(d.rhs)), site, 0) == .found,
            .let_decl, .return_stmt => {
                const raw = if (o.ir.tag(stmt) == .let_decl) d.rhs else d.lhs;
                const root = @as(Node.OptionalIndex, @fromBackingInt(@intCast(raw))).unwrap() orelse return false;
                return o.readsTo(root, site, 0) == .found;
            },
            .if_stmt, .switch_stmt, .expr_stmt, .throw_stmt => return o.readsTo(@fromBackingInt(@intCast(d.lhs)), site, 0) == .found,
            else => return false,
        }
    }

    const Reads = enum { clean, found, bad };

    /// The levels `readsTo` recurses before it answers `bad`.
    const reads_to_cap: u32 = 128;

    /// Walk `node` in evaluation order toward `site`: `found` when it is
    /// reached having evaluated nothing but reads (`unchangedName`, a literal,
    /// a field read, an index read, a function made), always; `clean` when
    /// `node` holds no `site` and is all reads; `bad` otherwise — a call, an
    /// operator that may convert, or `site` where it may not be evaluated.
    fn readsTo(o: *Opt, node: Index, site: Index, depth: u32) Reads {
        if (node == site) return .found;
        if (depth > reads_to_cap) {
            small_stack.mark();
            return .bad;
        }
        const d = o.ir.data(node);
        switch (o.ir.tag(node)) {
            .field_name, .number, .string, .true_lit, .false_lit, .null_lit, .undefined_lit, .template_chunk => return .clean,
            .ident => return if (o.inlined[node.int()] == .none and o.unchangedName(node)) .clean else .bad,
            .arrow => return .clean,
            .member => {
                const r = o.readsTo(@fromBackingInt(@intCast(d.lhs)), site, depth + 1);
                if (r != .clean) return r;
                return if (o.ir.isFieldRead(node) and !o.names_only) .clean else .bad;
            },
            .index_get => {
                const r = o.readsTo(@fromBackingInt(@intCast(d.lhs)), site, depth + 1);
                if (r != .clean) return r;
                const k = o.readsTo(@fromBackingInt(@intCast(d.rhs)), site, depth + 1);
                // The element is read once the index is: after a site in
                // the index, before one that comes later.
                if (k != .clean or !o.names_only) return k;
                return .bad;
            },
            // The call itself runs after its callee and arguments: a site
            // among them is reached first, and a call that holds none is a
            // call made before it.
            .call, .new_call => {
                const callee = o.readsTo(@fromBackingInt(@intCast(d.lhs)), site, depth + 1);
                if (callee != .clean) return callee;
                for (o.ir.extraSlice(o.ir.subRange(@fromBackingInt(@intCast(d.rhs))), Index)) |a| {
                    const r = o.readsTo(a, site, depth + 1);
                    if (r != .clean) return r;
                }
                return .bad;
            },
            // `t = v`: the target's object is read, then `v`, then the store.
            // A site in `v` is reached before the store; an assignment that
            // holds none is a write made before it.
            .assign => {
                const target: Index = @fromBackingInt(@intCast(d.lhs));
                switch (o.ir.tag(target)) {
                    .ident => if (target == site or !o.unchangedName(target)) return .bad,
                    .member => {
                        const r = o.readsTo(@fromBackingInt(@intCast(o.ir.data(target).lhs)), site, depth + 1);
                        if (r != .clean) return r;
                    },
                    else => return .bad,
                }
                const v = o.readsTo(@fromBackingInt(@intCast(d.rhs)), site, depth + 1);
                return if (v == .found) .found else .bad;
            },
            // `(x, y)`: each part in turn, its value dropped.
            .sequence => {
                for (o.ir.extraSlice(JsIr.inlineRange(d), Index)) |part| {
                    const r = o.readsTo(part, site, depth + 1);
                    if (r != .clean) return r;
                }
                return .clean;
            },
            .array, .template => {
                const template = o.ir.tag(node) == .template;
                for (o.ir.extraSlice(JsIr.inlineRange(d), Index)) |part| {
                    const r = o.readsTo(part, site, depth + 1);
                    if (r != .clean) return r;
                    // A template converts each part before it evaluates the
                    // next: a part made before the site may run a
                    // `toString`, unless it is a literal or a beni field
                    // read — a beni value a template holds is a string or a
                    // number, which converts running no code. A name may
                    // hold a host value.
                    if (template) switch (o.ir.tag(part)) {
                        .template_chunk, .number, .string => {},
                        .member => if (!o.ir.isFieldRead(part)) return .bad,
                        else => return .bad,
                    };
                }
                return if (template) .bad else .clean;
            },
            .object => {
                for (o.ir.extraSlice(JsIr.inlineRange(d), Index)) |prop| {
                    if (o.ir.tag(prop) != .property) return .bad;
                    const r = o.readsTo(@fromBackingInt(@intCast(o.ir.data(prop).rhs)), site, depth + 1);
                    if (r != .clean) return r;
                }
                return .clean;
            },
            .binary => {
                const b = o.ir.extraData(@fromBackingInt(@intCast(d.lhs)), JsIr.Binary);
                const op: JsIr.BinaryOp = @fromBackingInt(@intCast(d.rhs));
                const left = o.readsTo(b.left, site, depth + 1);
                if (left != .clean) return left;
                const right = o.readsTo(b.right, site, depth + 1);
                switch (op) {
                    // The right side is evaluated only on one answer.
                    .logical_and, .logical_or => return if (right == .found) .bad else right,
                    else => {
                        if (right != .clean) return right;
                        // An operator made before the site may convert an
                        // object, running its `valueOf`.
                        return if (op == .strict_eq or op == .strict_ne) .clean else .bad;
                    },
                }
            },
            .unary => {
                const r = o.readsTo(@fromBackingInt(@intCast(d.lhs)), site, depth + 1);
                if (r != .clean) return r;
                return switch (@as(JsIr.UnaryOp, @fromBackingInt(@intCast(d.rhs)))) {
                    .not, .type_of, .worker_definition_type => .clean,
                    else => .bad,
                };
            },
            .cond => {
                const c = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.Cond);
                const t = o.readsTo(@fromBackingInt(@intCast(d.lhs)), site, depth + 1);
                if (t != .clean) return t;
                // A branch is evaluated only on one answer.
                const yes = o.readsTo(c.consequent, site, depth + 1);
                const no = o.readsTo(c.alternate, site, depth + 1);
                if (yes == .found or no == .found) return .bad;
                return if (yes == .clean and no == .clean) .clean else .bad;
            },
            else => return .bad,
        }
    }

    /// An upper bound of how tall `node` prints, in `JsIr.nesting`'s units,
    /// a name an earlier fold wrote a value at counted as that value; past
    /// `nesting.spill` it stops counting. Every operand is counted at its
    /// construct's weight (a same-precedence chain's left operand too), so
    /// it is never less than what `Builder.measure` would find.
    fn height(o: *Opt, node: Index, depth: u32) u32 {
        const n = JsIr.nesting;
        if (depth > n.spill) {
            small_stack.mark();
            return n.spill + 1;
        }
        const tag = o.ir.tag(node);
        if (tag == .ident) if (o.inlined[node.int()].unwrap()) |v| return o.height(v, depth + 1);
        if (tag == .arrow) return n.arrow;
        const weight: u32 = switch (tag) {
            .call, .new_call => n.call,
            .object, .property => n.object,
            .array => n.array,
            .member, .index_get, .unary, .template => n.member,
            .binary, .assign, .sequence => n.operand,
            .cond => n.cond,
            else => 1,
        };
        var kids: std.ArrayList(Index) = .empty;
        o.operands(&kids, node) catch return n.spill + 1;
        var most: u32 = 0;
        for (kids.items) |k| {
            most = @max(most, o.height(k, depth + 1));
            if (most > n.spill) break;
        }
        return weight + most;
    }

    /// `height` of statement `stmt`'s own expressions, the tallest.
    fn stmtHeight(o: *Opt, stmt: Index) u32 {
        const d = o.ir.data(stmt);
        var roots: [2]?Index = .{ null, null };
        switch (o.ir.tag(stmt)) {
            .const_decl => roots[0] = @fromBackingInt(@intCast(d.rhs)),
            .let_decl => roots[0] = @as(Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap(),
            .return_stmt => roots[0] = @as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap(),
            .assign_stmt => roots = .{ @fromBackingInt(@intCast(d.lhs)), @fromBackingInt(@intCast(d.rhs)) },
            .if_stmt, .switch_stmt, .expr_stmt, .throw_stmt => roots[0] = @fromBackingInt(@intCast(d.lhs)),
            else => return JsIr.nesting.spill + 1,
        }
        var most: u32 = 0;
        for (roots) |r| if (r) |x| {
            most = @max(most, o.height(x, 0));
        };
        return most;
    }

    /// Whether name `node` holds the same binding wherever it is read in
    /// the declaration: a local no statement of it rebinds (`rebound`: a write
    /// through it is not one), or a top-level
    /// name, neither a `Js.Ref` written as a `let` (`mutable`, the only
    /// top-level binding beni rebinds, and only in its own module).
    fn unchangedName(o: *Opt, node: Index) bool {
        const n: NameIndex = @fromBackingInt(@intCast(o.ir.data(node).lhs));
        if (std.mem.indexOfScalar(NameIndex, o.mutable, n) != null) return false;
        const i = n.unwrap() orelse return false;
        if (o.ir.name(n).module != .none) return true;
        return !(i < o.rebound.len and o.stamp[i] == o.current and o.rebound[i]);
    }

    /// A value the next-statement rule takes: a member chain of a name
    /// (`chainBase`), or one `pureValue` accepts with names written
    /// through elsewhere let in — the licences the other rules give, less
    /// the scan past statements, which this rule does not make.
    fn nextStatementValue(o: *Opt, value: Index) bool {
        if (o.chainBase(value) != null) return true;
        o.next_statement = true;
        defer o.next_statement = false;
        return o.pureValue(value, 0) != null;
    }

    /// What `pureValue` knows of a value it accepts: whether it is surely a
    /// primitive, which an operator may convert without running code.
    const Shape = enum { primitive, any };

    /// Whether evaluating `node` does nothing, cannot throw, and answers the
    /// same at every point of the declaration (`backend.md` §9 item 1,
    /// amended 2026-10-18), or null:
    ///
    ///   - a literal, and a name no `assign_stmt` of the declaration targets
    ///     and no `Js.Ref` rebinds (`mutable`);
    ///   - a read of a beni record's field (`JsIr.isFieldRead`) of such a
    ///     value: a beni value has no getter and no beni code writes it;
    ///   - `!`, `typeof`, `===`, `!==`, `&&`, `||` and `?:` of such, which
    ///     convert nothing;
    ///   - an arithmetic, comparison or bitwise operator, `-`, and a
    ///     template, of such values that are surely primitives — a literal,
    ///     a field read, or another operator's result — so no `valueOf` or
    ///     `toString` runs. A field read is one there because beni writes an
    ///     operator only on a primitive type (`==` and `<` of anything else
    ///     call `eq` and `compare`, §4). A name is not: a platform's
    ///     lowering may hold a host value in one.
    ///
    /// A member read that is not a field's — a tuple's or constructor's
    /// slot, a tag, a host property — is not accepted; the atom and
    /// member-chain rule still takes the bare chain.
    fn pureValue(o: *Opt, node: Index, depth: u32) ?Shape {
        if (depth > 64) return null;
        const d = o.ir.data(node);
        switch (o.ir.tag(node)) {
            .field_name, .number, .string, .true_lit, .false_lit, .null_lit, .undefined_lit => return .primitive,
            .ident => {
                // A name an earlier fold already wrote a value at is that
                // value: `n = c.v; three = n == 3` judges `c.v == 3`.
                if (o.inlined[node.int()].unwrap()) |v| return o.pureValue(v, depth + 1);
                const n: NameIndex = @fromBackingInt(@intCast(d.lhs));
                if (o.next_statement) return .any;
                if (n.unwrap()) |i| if (i < o.assigned.len and o.stamp[i] == o.current and o.assigned[i]) return null;
                if (std.mem.indexOfScalar(NameIndex, o.mutable, n) != null) return null;
                return .any;
            },
            .member => {
                if (!o.ir.isFieldRead(node)) return null;
                _ = o.pureValue(@fromBackingInt(@intCast(d.lhs)), depth + 1) orelse return null;
                o.reads_field = true;
                return .primitive;
            },
            .unary => {
                const shape = o.pureValue(@fromBackingInt(@intCast(d.lhs)), depth + 1) orelse return null;
                return switch (@as(JsIr.UnaryOp, @fromBackingInt(@intCast(d.rhs)))) {
                    .not, .type_of, .worker_definition_type => .primitive,
                    .neg => if (shape == .primitive) .primitive else null,
                    .yield => null,
                };
            },
            .binary => {
                const b = o.ir.extraData(@fromBackingInt(@intCast(d.lhs)), JsIr.Binary);
                const left = o.pureValue(b.left, depth + 1) orelse return null;
                const right = o.pureValue(b.right, depth + 1) orelse return null;
                const both: Shape = if (left == .primitive and right == .primitive) .primitive else .any;
                return switch (@as(JsIr.BinaryOp, @fromBackingInt(@intCast(d.rhs)))) {
                    .strict_eq, .strict_ne => .primitive,
                    .logical_and, .logical_or => both,
                    .instance_of => null,
                    else => if (both == .primitive) .primitive else null,
                };
            },
            .cond => {
                const c = o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.Cond);
                _ = o.pureValue(@fromBackingInt(@intCast(d.lhs)), depth + 1) orelse return null;
                const yes = o.pureValue(c.consequent, depth + 1) orelse return null;
                const no = o.pureValue(c.alternate, depth + 1) orelse return null;
                return if (yes == .primitive and no == .primitive) .primitive else .any;
            },
            // A fresh object or array of such values (#916): making one
            // runs no code — a key is a plain name, never a getter, and no
            // spread reads another object — and cannot throw. Evaluated once
            // wherever it is made, it is the one object its binding held.
            .object => {
                for (o.ir.extraSlice(JsIr.inlineRange(d), Index)) |prop| {
                    if (o.ir.tag(prop) != .property) return null;
                    _ = o.pureValue(@fromBackingInt(@intCast(o.ir.data(prop).rhs)), depth + 1) orelse return null;
                }
                return .any;
            },
            .array => {
                for (o.ir.extraSlice(JsIr.inlineRange(d), Index)) |part| _ = o.pureValue(part, depth + 1) orelse return null;
                return .any;
            },
            .template => {
                for (o.ir.extraSlice(JsIr.inlineRange(d), Index)) |part| {
                    if (o.ir.tag(part) == .template_chunk) continue;
                    if ((o.pureValue(part, depth + 1) orelse return null) != .primitive) return null;
                }
                return .primitive;
            },
            else => return null,
        }
    }

    /// A `const` whose initialiser is an atom or a member chain: the only
    /// statement the scan walks past.
    fn isPureReadConst(o: *Opt, stmt: Index) bool {
        if (o.ir.tag(stmt) != .const_decl) return false;
        return o.chainBase(o.compress(@fromBackingInt(@intCast(o.ir.data(stmt).rhs)))) != null;
    }

    /// Reads of `n` in a statement's OWN expressions: everything evaluated
    /// when control reaches the statement, and nothing that a branch, a loop
    /// iteration or a closure decides to evaluate later. Every statement that
    /// owns a nested statement RANGE — `if`, `while_true`, `switch`, a block —
    /// contributes only the expression it evaluates before entering one, and a
    /// `func_decl` contributes nothing at all.
    fn ownUses(o: *Opt, stmt: Index, n: NameIndex) Allocator.Error!u32 {
        const d = o.ir.data(stmt);
        return switch (o.ir.tag(stmt)) {
            .const_decl => o.exprUses(@fromBackingInt(@intCast(d.rhs)), n),
            .let_decl => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.rhs))).unwrap()) |v| o.exprUses(v, n) else 0,
            .return_stmt => if (@as(Node.OptionalIndex, @fromBackingInt(@intCast(d.lhs))).unwrap()) |v| o.exprUses(v, n) else 0,
            .assign_stmt => (try o.exprUses(@fromBackingInt(@intCast(d.lhs)), n)) + (try o.exprUses(@fromBackingInt(@intCast(d.rhs)), n)),
            .if_stmt, .switch_stmt => o.exprUses(@fromBackingInt(@intCast(d.lhs)), n),
            // A use in a loop's iterable is never a fold's: the printer would
            // write the value in the loop's head, where the loop's own binding
            // is in scope, and `Rename`, which reads the IR as written, may
            // give that binding a name the value reads. Counted as more than
            // one, so every rule declines it.
            .for_of => if (try o.exprUses(o.ir.extraData(@fromBackingInt(@intCast(d.rhs)), JsIr.ForOf).iterable, n) != 0) 2 else 0,
            .expr_stmt, .throw_stmt => o.exprUses(@fromBackingInt(@intCast(d.lhs)), n),
            else => 0,
        };
    }

    /// Reads of `n` inside one expression, stopping at an `arrow`: a closure
    /// body is evaluated a different number of times than the table in
    /// `language.md` §6 gives, so a use in one is not a use the inliner may
    /// move to. Iterative, like `countExpr`.
    ///
    /// An `arrow`'s body is a statement list of its own, so a use inside it
    /// is a use inside a closure and this walk stops there. It does not need
    /// to report one: `uses[n] == 1` is the caller's precondition, so a zero
    /// from a statement that is not a pure-read `const` stops the scan anyway
    /// — and a pure-read `const` is an atom or a member chain and can hold no
    /// `arrow` to hide it in.
    fn exprUses(o: *Opt, root: Index, n: NameIndex) Allocator.Error!u32 {
        const base = o.stack.items.len;
        defer o.stack.shrinkRetainingCapacity(base);
        try o.stack.append(o.arena, root);
        var total: u32 = 0;
        while (o.stack.items.len > base) {
            const node = JsIr.popOperand(&o.stack).?;
            switch (o.ir.tag(node)) {
                .ident => {
                    if (@as(NameIndex, @fromBackingInt(@intCast(o.ir.data(node).lhs))) != n) continue;
                    o.found = node.toOptional();
                    total += 1;
                },
                .arrow => {},
                else => try o.ir.pushOperands(o.arena, &o.stack, node),
            }
        }
        return total;
    }
};

// ---------------------------------------------------------------------------
// Tests
//
// The plan only. What the printer DOES with a plan is `Print.zig`'s, what the
// emitted program computes is `tests/corpus/run/`'s (every fixture of which is
// built a second time under `--release`), and the shapes are
// `tests/corpus/emit/release/`'s.
// ---------------------------------------------------------------------------

const testing = std.testing;

test "an empty module needs no plan" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const p = try run(arena_state.allocator(), &JsIr.empty);
    try testing.expectEqual(@as(usize, 0), p.dropped.len);
    try testing.expectEqual(@as(usize, 0), p.inlined.len);
}

test "the empty plan drops nothing and substitutes nothing" {
    const p: Plan = .none;
    try testing.expect(!p.isDropped(@fromBackingInt(@intCast(0))));
    try testing.expect(!p.isDropped(@fromBackingInt(@intCast(9999))));
    try testing.expectEqual(@as(?Index, null), p.replacement(@fromBackingInt(@intCast(0))));
    try testing.expectEqual(@as(?Index, null), p.replacement(@fromBackingInt(@intCast(9999))));
}

/// Twice the depth a walk that recursed once per link fails at on
/// `small_stack.size`: a `countExpr` that recursed into each `&&`'s operands
/// finished 2 000 links on the Debug test binary and overflowed at 5 000.
const deep_chain = 10_000;

test "a function returning a && chain deeper than a recursive walk survives is planned down to its deepest link" {
    // A derived `eq` is one left-nested `&&` as long as its record is wide.
    // Every walk here keeps its own stack (`JsIr.pushOperands`), so the
    // plan is made on `small_stack`'s few pages. The chain's deepest link
    // reads a binding that has exactly one use, so the plan inlines it only
    // if the counting walk and the scan for the use both reached the bottom.
    try small_stack.run(planDeepChain, .{});
}

/// `function f(a) { const t = a; return t && a && … && a; }`.
fn planDeepChain() !void {
    const gpa = testing.allocator;
    var b: JsIr.Builder = .init(gpa);
    defer b.deinit();
    const a = try b.intern(.local(@fromBackingInt(@intCast(0))));
    const t = try b.intern(.local(@fromBackingInt(@intCast(1))));
    const f = try b.intern(.local(@fromBackingInt(@intCast(2))));
    const value = try testNode(&b, .ident, a.int(), 0);
    const bind = try testNode(&b, .const_decl, t.int(), value.int());
    const use = try testNode(&b, .ident, t.int(), 0);
    var chain = use;
    for (1..deep_chain) |_| {
        const operand = try testNode(&b, .ident, a.int(), 0);
        const pair = try b.addRecord(JsIr.Binary{ .left = chain, .right = operand });
        chain = try testNode(&b, .binary, @backingInt(pair), @backingInt(JsIr.BinaryOp.logical_and));
    }
    const ret = try testNode(&b, .return_stmt, chain.int(), 0);
    const params = try b.addNames(&.{a});
    const stmts = try b.addRange(&.{ bind, ret });
    const func = try b.addFunc(params, stmts);
    const decl = try testNode(&b, .func_decl, f.int(), @backingInt(func));
    var ir = try b.toOwned(try b.addRange(&.{decl}));
    defer ir.deinit(gpa);

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const plan = try run(arena_state.allocator(), &ir);
    try testing.expect(plan.isDropped(bind));
    try testing.expectEqual(@as(?Index, value), plan.replacement(use));
    try testing.expect(!plan.isDropped(ret));
}

fn testNode(b: *JsIr.Builder, tag: Node.Tag, lhs: u32, rhs: u32) !Index {
    return b.addNode(.{ .tag = tag, .pos = Node.no_pos, .data = .{ .lhs = lhs, .rhs = rhs } });
}

// ---- The capped walks' margins (#1171 item 2, #1843) ----------------------
//
// `mayWriteIn`, `readsTo` and `height` recurse once per level down to a
// depth cap, and each marks the frame where it stops (`small_stack.mark`).
// A margin test drives one walk to its cap on `small_stack` and fails when
// the levels, with the entry frames above them, take more than half of the
// stack: the other half is for what runs below the deepest level, such as
// `testing.allocator`'s stack-trace capture under an allocation. A frame
// that grows then fails a test, and does not overflow a depth test, which is
// found only as a crash (#1171).
//
// In the Debug test binary (self-hosted x86_64, 2026-11-04), with about
// 22 KB of entry frames above the first level:
//
//   - `mayWriteIn`: 129 levels of 384 B, 71 872 B in all, 6.9 %;
//   - `readsTo`: 129 levels of 2 368 B, 327 776 B, 31.3 %;
//   - `height`: 257 levels of 384 B, 120 544 B, 11.5 %.
//
// Before `operands`, `mayWriteIn` took 554 848 B (52.9 %) and `height`
// more than the whole stack; `readsTo` does not call it. LLVM's Debug
// frames are about the same size; its ReleaseSafe ones take at most 3.4 %.

/// More links than any of the three caps: `height`'s is `nesting.spill`.
const past_caps = 2 * JsIr.nesting.spill;

const Walk = enum { may_write_in, reads_to, height };

/// `function f(c, h, k, a) { const d = …; … }`, where `walk` meets a
/// left-nested `&&` chain of `links` names, and whether `d`'s binding was
/// folded away:
///
///   - `may_write_in`: `const d = c.x; const e = a && … && a; return d;`.
///     `d` reads a field, so it moves past `e` only if `e`'s binding can
///     write nothing (`writeFree`).
///   - `reads_to`: `const d = h(c); return d && a && … && a;`. `d` moves into
///     the return only if nothing but reads comes before it there
///     (`readsBefore`).
///   - `height`: `const d = h(a && … && a); return k(d);`. `d` moves into the
///     return only if the two together are no taller than `nesting.spill`.
fn walkCase(gpa: Allocator, walk: Walk, links: u32) !bool {
    var b: JsIr.Builder = .init(gpa);
    defer b.deinit();
    const c = try b.intern(.local(@fromBackingInt(@intCast(0))));
    const h = try b.intern(.local(@fromBackingInt(@intCast(1))));
    const k = try b.intern(.local(@fromBackingInt(@intCast(2))));
    const a = try b.intern(.local(@fromBackingInt(@intCast(3))));
    const d = try b.intern(.local(@fromBackingInt(@intCast(4))));
    const e = try b.intern(.local(@fromBackingInt(@intCast(5))));
    const f = try b.intern(.local(@fromBackingInt(@intCast(6))));
    const x = try b.intern(.{ .module = .none, .base = @fromBackingInt(@intCast(7)), .tag = JsIr.Name.field });
    const helpers = struct {
        fn call(bb: *JsIr.Builder, callee: NameIndex, args: []const Index) !Index {
            const record = try bb.addRecord(try bb.addRange(args));
            return testNode(bb, .call, (try testNode(bb, .ident, callee.int(), 0)).int(), @backingInt(record));
        }
        /// `first && a && … && a`, `count` operands in all.
        fn chain(bb: *JsIr.Builder, first: Index, operand: NameIndex, count: u32) !Index {
            var link = first;
            for (1..count) |_| {
                const pair = try bb.addRecord(JsIr.Binary{ .left = link, .right = try testNode(bb, .ident, operand.int(), 0) });
                link = try testNode(bb, .binary, @backingInt(pair), @backingInt(JsIr.BinaryOp.logical_and));
            }
            return link;
        }
    };
    const a_read = try testNode(&b, .ident, a.int(), 0);
    const d_use = try testNode(&b, .ident, d.int(), 0);
    var body: [3]Index = undefined;
    const stmts: []const Index = switch (walk) {
        .may_write_in => blk: {
            const read = try testNode(&b, .member, (try testNode(&b, .ident, c.int(), 0)).int(), x.int());
            body[0] = try testNode(&b, .const_decl, d.int(), read.int());
            body[1] = try testNode(&b, .const_decl, e.int(), (try helpers.chain(&b, a_read, a, links)).int());
            body[2] = try testNode(&b, .return_stmt, d_use.int(), 0);
            break :blk body[0..3];
        },
        .reads_to => blk: {
            body[0] = try testNode(&b, .const_decl, d.int(), (try helpers.call(&b, h, &.{try testNode(&b, .ident, c.int(), 0)})).int());
            body[1] = try testNode(&b, .return_stmt, (try helpers.chain(&b, d_use, a, links)).int(), 0);
            break :blk body[0..2];
        },
        .height => blk: {
            body[0] = try testNode(&b, .const_decl, d.int(), (try helpers.call(&b, h, &.{try helpers.chain(&b, a_read, a, links)})).int());
            body[1] = try testNode(&b, .return_stmt, (try helpers.call(&b, k, &.{d_use})).int(), 0);
            break :blk body[0..2];
        },
    };
    const params = try b.addNames(&.{ c, h, k, a });
    const range = try b.addRange(stmts);
    const func = try b.addFunc(params, range);
    const decl = try testNode(&b, .func_decl, f.int(), @backingInt(func));
    var ir = try b.toOwned(try b.addRange(&.{decl}));
    defer ir.deinit(gpa);
    try ir.verify();
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const plan = try run(arena_state.allocator(), &ir);
    return plan.isDropped(stmts[0]);
}

/// On `small_stack`: `walk` folds `d` under its cap and marks nothing, and
/// declines past it, where its levels must take at most half of the stack.
fn walkMargin(walk: Walk, cap: u32) !void {
    try testing.expect(try walkCase(testing.allocator, walk, 8));
    try testing.expectEqual(@as(usize, 0), small_stack.deepest());
    try testing.expect(!try walkCase(testing.allocator, walk, past_caps));
    const used = small_stack.deepest();
    try testing.expect(used != 0);
    if (used > small_stack.size / 2) {
        std.debug.print("`{t}` at its cap of {d} levels took {d} B of the {d} B small stack, more than half\n", .{
            walk, cap, used, small_stack.size,
        });
        return error.TestUnexpectedResult;
    }
}

test "mayWriteIn's levels take at most half of the small stack" {
    try small_stack.run(walkMargin, .{ Walk.may_write_in, Opt.may_write_in_cap });
}

test "readsTo's levels take at most half of the small stack" {
    try small_stack.run(walkMargin, .{ Walk.reads_to, Opt.reads_to_cap });
}

test "height's levels take at most half of the small stack at nesting.spill" {
    try small_stack.run(walkMargin, .{ Walk.height, JsIr.nesting.spill });
}

test "a binding nothing reads is kept when it writes a record in place" {
    // `function f(r) { const x = (r.a = true, r); const y = r; return 0; }`:
    // `y` goes, `x` stays — its store is the update (`ownership-checker.md`
    // §31.10, *The optimiser barrier*).
    const gpa = testing.allocator;
    var b: JsIr.Builder = .init(gpa);
    defer b.deinit();
    const r = try b.intern(.local(@fromBackingInt(@intCast(0))));
    const x = try b.intern(.local(@fromBackingInt(@intCast(1))));
    const y = try b.intern(.local(@fromBackingInt(@intCast(2))));
    const f = try b.intern(.local(@fromBackingInt(@intCast(3))));
    const a = try b.intern(.local(@fromBackingInt(@intCast(4))));
    const target = try testNode(&b, .member, (try testNode(&b, .ident, r.int(), 0)).int(), a.int());
    const store = try testNode(&b, .assign, target.int(), (try testNode(&b, .true_lit, 0, 0)).int());
    const parts = try b.addRange(&.{ store, try testNode(&b, .ident, r.int(), 0) });
    const seq = try testNode(&b, .sequence, @backingInt(parts.start), @backingInt(parts.end));
    const keep_x = try testNode(&b, .const_decl, x.int(), seq.int());
    const drop_y = try testNode(&b, .const_decl, y.int(), (try testNode(&b, .ident, r.int(), 0)).int());
    const ret = try testNode(&b, .return_stmt, (try testNode(&b, .null_lit, 0, 0)).int(), 0);
    const params = try b.addNames(&.{r});
    const stmts = try b.addRange(&.{ drop_y, keep_x, ret });
    const func = try b.addFunc(params, stmts);
    const decl = try testNode(&b, .func_decl, f.int(), @backingInt(func));
    var ir = try b.toOwned(try b.addRange(&.{decl}));
    defer ir.deinit(gpa);
    try ir.verify();

    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const plan = try run(arena_state.allocator(), &ir);
    try testing.expect(!plan.isDropped(keep_x));
    try testing.expect(plan.isDropped(drop_y));
}

/// `function f(c, g, k) { c.a = 1; const d = c.a; <after> }`, `c.a` written
/// in the declaration, and whether `d`'s binding was folded away. `between`
/// puts `g();` between the binding and `after`.
fn nextStatementCase(gpa: std.mem.Allocator, call_first: bool, between: bool) !bool {
    var b: JsIr.Builder = .init(gpa);
    defer b.deinit();
    const c = try b.intern(.local(@fromBackingInt(@intCast(0))));
    const g = try b.intern(.local(@fromBackingInt(@intCast(1))));
    const k = try b.intern(.local(@fromBackingInt(@intCast(2))));
    const d = try b.intern(.local(@fromBackingInt(@intCast(3))));
    const f = try b.intern(.local(@fromBackingInt(@intCast(4))));
    const a = try b.intern(.local(@fromBackingInt(@intCast(5))));
    const call = struct {
        fn of(bb: *JsIr.Builder, callee: JsIr.NameIndex, args: []const Index) !Index {
            const record = try bb.addRecord(try bb.addRange(args));
            return testNode(bb, .call, (try testNode(bb, .ident, callee.int(), 0)).int(), @backingInt(record));
        }
    }.of;
    const write = try testNode(&b, .assign_stmt, (try testNode(&b, .member, (try testNode(&b, .ident, c.int(), 0)).int(), a.int())).int(), (try testNode(&b, .number, 0, 0)).int());
    const read = try testNode(&b, .member, (try testNode(&b, .ident, c.int(), 0)).int(), a.int());
    const bind = try testNode(&b, .const_decl, d.int(), read.int());
    const d_use = try testNode(&b, .ident, d.int(), 0);
    const args: []const Index = if (call_first) &.{ try call(&b, g, &.{}), d_use } else &.{d_use};
    const ret = try testNode(&b, .return_stmt, (try call(&b, k, args)).int(), 0);
    const g_stmt = try testNode(&b, .expr_stmt, (try call(&b, g, &.{})).int(), 0);
    const body: []const Index = if (between) &.{ write, bind, g_stmt, ret } else &.{ write, bind, ret };
    const params = try b.addNames(&.{ c, g, k });
    const stmts = try b.addRange(body);
    const func = try b.addFunc(params, stmts);
    const decl = try testNode(&b, .func_decl, f.int(), @backingInt(func));
    var ir = try b.toOwned(try b.addRange(&.{decl}));
    defer ir.deinit(gpa);
    try ir.verify();
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const plan = try run(arena_state.allocator(), &ir);
    return plan.isDropped(bind);
}

test "a read of a name written through folds into the next statement, and only before any write there" {
    // `backend.md` §9 item 1, amended 2026-10-23 (#896): `c.a` is written in
    // the declaration, so no rule moves `d = c.a` past a statement; read in
    // the next statement before anything there may write, it is folded.
    try testing.expect(try nextStatementCase(testing.allocator, false, false));
    // `return k(g(), d)`: the call is evaluated before the read, and may
    // write `c.a` — kept.
    try testing.expect(!try nextStatementCase(testing.allocator, true, false));
    // `g(); return k(d)`: the read is two statements away — kept.
    try testing.expect(!try nextStatementCase(testing.allocator, false, true));
}

const ReadsShape = enum { index_then_use, call_then_use, in_branch, assigned, name_then_use, sequence_first, sequence_after_write, into_unread_binding };

/// `d = h(c)` and the next statement reading `d`, as `ReadsShape` says, with
/// `d`'s binding listed in `keep` (an effect) or not.
fn readsCase(gpa: std.mem.Allocator, shape: ReadsShape, listed: bool) !bool {
    var b: JsIr.Builder = .init(gpa);
    defer b.deinit();
    const c = try b.intern(.local(@fromBackingInt(@intCast(0))));
    const g = try b.intern(.local(@fromBackingInt(@intCast(1))));
    const k = try b.intern(.local(@fromBackingInt(@intCast(2))));
    const d = try b.intern(.local(@fromBackingInt(@intCast(3))));
    const f = try b.intern(.local(@fromBackingInt(@intCast(4))));
    const h = try b.intern(.local(@fromBackingInt(@intCast(5))));
    const e = try b.intern(.local(@fromBackingInt(@intCast(6))));
    const t = try b.intern(.local(@fromBackingInt(@intCast(7))));
    const a = try b.intern(.local(@fromBackingInt(@intCast(8))));
    const call = struct {
        fn of(bb: *JsIr.Builder, callee: JsIr.NameIndex, args: []const Index) !Index {
            const record = try bb.addRecord(try bb.addRange(args));
            return testNode(bb, .call, (try testNode(bb, .ident, callee.int(), 0)).int(), @backingInt(record));
        }
    }.of;
    const bind = try testNode(&b, .const_decl, d.int(), (try call(&b, h, &.{try testNode(&b, .ident, c.int(), 0)})).int());
    const d_use = try testNode(&b, .ident, d.int(), 0);
    const one = try testNode(&b, .number, 0, 0);
    const next: Index = switch (shape) {
        // `return k(e[0], d)`
        .index_then_use => try testNode(&b, .return_stmt, (try call(&b, k, &.{ try testNode(&b, .index_get, (try testNode(&b, .ident, e.int(), 0)).int(), one.int()), d_use })).int(), 0),
        // `return k(g(), d)`
        .call_then_use => try testNode(&b, .return_stmt, (try call(&b, k, &.{ try call(&b, g, &.{}), d_use })).int(), 0),
        // `return k(t ? d : 0)`
        .in_branch => blk: {
            const branches = try b.addRecord(JsIr.Cond{ .consequent = d_use, .alternate = try testNode(&b, .number, 0, 0) });
            const cond = try testNode(&b, .cond, (try testNode(&b, .ident, t.int(), 0)).int(), @backingInt(branches));
            break :blk try testNode(&b, .return_stmt, (try call(&b, k, &.{cond})).int(), 0);
        },
        // `c.a = d`
        .assigned => try testNode(&b, .assign_stmt, (try testNode(&b, .member, (try testNode(&b, .ident, c.int(), 0)).int(), a.int())).int(), d_use.int()),
        // `return k(e, d)`
        .name_then_use => try testNode(&b, .return_stmt, (try call(&b, k, &.{ try testNode(&b, .ident, e.int(), 0), d_use })).int(), 0),
        // `const u = k(e, d)`, `u` read nowhere.
        .into_unread_binding => try testNode(&b, .const_decl, a.int(), (try call(&b, k, &.{ try testNode(&b, .ident, e.int(), 0), d_use })).int()),
        // `c.a = d, c.t = 0;` and `c.t = 0, c.a = d;`
        .sequence_first, .sequence_after_write => blk: {
            const use = try testNode(&b, .assign, (try testNode(&b, .member, (try testNode(&b, .ident, c.int(), 0)).int(), a.int())).int(), d_use.int());
            const other = try testNode(&b, .assign, (try testNode(&b, .member, (try testNode(&b, .ident, c.int(), 0)).int(), t.int())).int(), (try testNode(&b, .number, 0, 0)).int());
            const parts = try b.addRange(if (shape == .sequence_first) &.{ use, other } else &.{ other, use });
            const seq = try testNode(&b, .sequence, @backingInt(parts.start), @backingInt(parts.end));
            break :blk try testNode(&b, .expr_stmt, seq.int(), 0);
        },
    };
    const params = try b.addNames(&.{ c, g, k, h, e, t });
    const stmts = try b.addRange(&.{ bind, next });
    const func = try b.addFunc(params, stmts);
    const decl = try testNode(&b, .func_decl, f.int(), @backingInt(func));
    var ir = try b.toOwned(try b.addRange(&.{decl}));
    defer ir.deinit(gpa);
    try ir.verify();
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const plan = try runKeeping(arena_state.allocator(), &ir, if (listed) &.{bind} else &.{}, &.{}, &.{});
    // A statement a call was moved into is never dropped for want of a read.
    if (plan.isDropped(bind) and plan.isDropped(next)) return error.TestUnexpectedResult;
    return plan.isDropped(bind);
}

test "a value read once in the next statement after reads alone is written at its read" {
    // `backend.md` §9 item 1, amended 2026-10-24 (#934): `d = h(c)` may
    // throw, but it writes nothing, and nothing evaluated before its read
    // can be written or can throw past a write.
    try testing.expect(try readsCase(testing.allocator, .index_then_use, false));
    try testing.expect(try readsCase(testing.allocator, .name_then_use, false));
    // An assignment's target is read first, the store made after `d`.
    try testing.expect(try readsCase(testing.allocator, .assigned, false));
    // Into a binding nothing reads, which then stays for the call (#944).
    try testing.expect(try readsCase(testing.allocator, .into_unread_binding, false));
    // In a sequence, the first part, but not one after a write.
    try testing.expect(try readsCase(testing.allocator, .sequence_first, false));
    try testing.expect(!try readsCase(testing.allocator, .sequence_after_write, false));
    // A call before the read may write what `h` reads, or throw first.
    try testing.expect(!try readsCase(testing.allocator, .call_then_use, false));
    // A branch would not always evaluate it.
    try testing.expect(!try readsCase(testing.allocator, .in_branch, false));
    // A value kept for its effect moves past names alone: its effect may
    // write the element an index read would see.
    try testing.expect(!try readsCase(testing.allocator, .index_then_use, true));
    try testing.expect(try readsCase(testing.allocator, .name_then_use, true));
    try testing.expect(try readsCase(testing.allocator, .assigned, true));
}

test "an alias of a moved call is not moved again where the call may not go" {
    // The review of #945: `const d = log(c); const u = d; return t ? u : 0;`
    // with `d` kept for its effect. `d` moves into `u`; `u`, now the call,
    // must not move into the branch, where it would run only on one answer.
    const gpa = testing.allocator;
    var b: JsIr.Builder = .init(gpa);
    defer b.deinit();
    const c = try b.intern(.local(@fromBackingInt(@intCast(0))));
    const h = try b.intern(.local(@fromBackingInt(@intCast(1))));
    const d = try b.intern(.local(@fromBackingInt(@intCast(2))));
    const u = try b.intern(.local(@fromBackingInt(@intCast(3))));
    const t = try b.intern(.local(@fromBackingInt(@intCast(4))));
    const f = try b.intern(.local(@fromBackingInt(@intCast(5))));
    const args = try b.addRecord(try b.addRange(&.{try testNode(&b, .ident, c.int(), 0)}));
    const made = try testNode(&b, .call, (try testNode(&b, .ident, h.int(), 0)).int(), @backingInt(args));
    const bind = try testNode(&b, .const_decl, d.int(), made.int());
    const alias = try testNode(&b, .const_decl, u.int(), (try testNode(&b, .ident, d.int(), 0)).int());
    const branches = try b.addRecord(JsIr.Cond{ .consequent = try testNode(&b, .ident, u.int(), 0), .alternate = try testNode(&b, .number, 0, 0) });
    const cond = try testNode(&b, .cond, (try testNode(&b, .ident, t.int(), 0)).int(), @backingInt(branches));
    const ret = try testNode(&b, .return_stmt, cond.int(), 0);
    const params = try b.addNames(&.{ c, h, t });
    const stmts = try b.addRange(&.{ bind, alias, ret });
    const func = try b.addFunc(params, stmts);
    const decl = try testNode(&b, .func_decl, f.int(), @backingInt(func));
    var ir = try b.toOwned(try b.addRange(&.{decl}));
    defer ir.deinit(gpa);
    try ir.verify();
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();
    const plan = try runKeeping(arena_state.allocator(), &ir, &.{bind}, &.{}, &.{});
    try testing.expect(!plan.isDropped(alias));
}

test "an arrow made as the module loads is its callee only when the callee is bound by then" {
    // `backend.md` §9 item 6, amended 2026-12-31 (#2568):
    // `const f = () => g(); const g = () => f(); const h = () => g();`, then
    // `() => x()` for a name of another module, with and without an
    // `import` of any name of it, which orders that module before this one.
    const gpa = testing.allocator;
    for ([_]bool{ false, true }) |imports| {
        var b: JsIr.Builder = .init(gpa);
        defer b.deinit();
        const f = try b.intern(.local(@fromBackingInt(@intCast(0))));
        const g = try b.intern(.local(@fromBackingInt(@intCast(1))));
        const h = try b.intern(.local(@fromBackingInt(@intCast(2))));
        const far = try b.intern(.local(@fromBackingInt(@intCast(3))));
        const x = try b.intern(.qualified(@fromBackingInt(@intCast(9)), @fromBackingInt(@intCast(4))));
        const forward = struct {
            fn to(bb: *JsIr.Builder, callee: JsIr.NameIndex) !Index {
                const args = try bb.addRecord(try bb.addRange(&.{}));
                const call = try testNode(bb, .call, (try testNode(bb, .ident, callee.int(), 0)).int(), @backingInt(args));
                const ret = try testNode(bb, .return_stmt, call.int(), 0);
                const func = try bb.addFunc(try bb.addNames(&.{}), try bb.addRange(&.{ret}));
                return testNode(bb, .arrow, @backingInt(func), Node.arrow_plain);
            }
        }.to;
        const ahead = try forward(&b, g);
        const back = try forward(&b, f);
        const after = try forward(&b, g);
        const other = try forward(&b, x);
        const y = try b.intern(.qualified(@fromBackingInt(@intCast(9)), @fromBackingInt(@intCast(5))));
        var stmts: std.ArrayList(Index) = .empty;
        defer stmts.deinit(gpa);
        if (imports) {
            const source_start, const source_len = try b.addString("./X.mjs");
            const specs = try b.addNames(&.{ y, y });
            const record = try b.addRecord(JsIr.Import{ .source_start = source_start, .source_len = source_len, .specs_start = specs.start, .specs_end = specs.end });
            try stmts.append(gpa, try testNode(&b, .import_stmt, @backingInt(record), 0));
        }
        try stmts.appendSlice(gpa, &.{
            try testNode(&b, .const_decl, f.int(), ahead.int()),
            try testNode(&b, .const_decl, g.int(), back.int()),
            try testNode(&b, .const_decl, h.int(), after.int()),
            try testNode(&b, .const_decl, far.int(), other.int()),
        });
        var ir = try b.toOwned(try b.addRange(stmts.items));
        defer ir.deinit(gpa);
        try ir.verify();
        var arena_state: std.heap.ArenaAllocator = .init(gpa);
        defer arena_state.deinit();
        const plan = try run(arena_state.allocator(), &ir);
        try testing.expect(plan.replacement(ahead) == null);
        try testing.expect(plan.replacement(back) != null);
        try testing.expect(plan.replacement(after) != null);
        try testing.expectEqual(imports, plan.replacement(other) != null);
    }
}
