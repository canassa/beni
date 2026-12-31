//! The markup lowering interface (docs/design/boundary.md §9.4), version
//! 1.8: what the compiler hands a platform's markup lowering, and everything
//! the lowering may do with it.
//!
//! A lowering imports this module as `beni_markup` and nothing of the
//! compiler besides. It sees one `Tree` per module — every fact the checker
//! decided about that module's markup, in the shape a lowering walks — and
//! writes JavaScript through a `Context`, which is the whole of its reach:
//! a restricted builder that can spell no name the lowering was not given,
//! the values the compiler evaluated for it, and the imports of its own
//! runtime (§9.4.3–§9.4.4).
//!
//! **Every enumeration is non-exhaustive** and every node is read through an
//! accessor, so a lowering's `switch` needs an `else` prong and compiles
//! unchanged when a later minor version adds a member (§9.4.6). Handles —
//! `Name`, `Expr`, `Block`, `Value.Index` — are opaque: the compiler maps
//! each to what it stands for, and a lowering can make one only by asking.

const std = @import("std");

/// The version of the interface this module declares (§9.4.6). Version 1.0
/// is `boundary.md` §9.4 as written on 2026-09-29; 1.1 adds `Hole.call`,
/// 1.2 `Tree.item_only` and `Context.rowValuesApart`, 1.3 `Row.selector`,
/// 1.4 `Tree.constant`, 1.5 a root's inputs and reads, `Lowering.groups`
/// and the calls that evaluate a grouped root's values, 1.6 the program
/// hook (`Lowering.program`, `Program`, the calls that read one),
/// `Lowering.placements` and `Lowering.no_markup_values`, 1.7 the calls
/// a program lowering compiles messages and holes with (`programKeys`,
/// `programHole`, `programCalls`, `programUpdate`, `programArm`,
/// `programViewEnter`, `programMessage`, `programDispatch`), `reachesDebug`
/// and `Build.fuzz`, 1.8 the calls a program lowering compiles a `For`'s rows
/// with (`programList`, `programEdits`, `programIndex`, `rowValuesOf`,
/// `programRowBake`), 1.9 the calls that write helpers, components and
/// `Html.map` in place (`programCallee`, `programInlineArgs`,
/// `programInlineEnter`), 1.10 the calls that compile branches, `Show` and
/// a `view`'s `let`s (`programBranch`, `programBranchArm`,
/// `programBranchEnter`, `programBranchValue`, `programShowFallback`,
/// `programNestedEnter`, `programViewStatements`, `programLet`,
/// `Program.view_lets`), 1.14 the calls a lowering compiles subscriptions,
/// commands and a placement away with (`Lowering.places`,
/// `Program.placed`), 1.15 the calls that write an `if` whose other arm is
/// `<></>` eagerly (`Program.Arm.eager`, `programBranchEager`) and the
/// groups of a key without the matrix (`programGroupsOf`;
/// `browser-inline.md` §8.2) — the rest of 1.15 lands with the slices that
/// use it (`boundary.md` §9.4.6).
/// Version 1.16 adds immutable-value facts for renderer identity guards.
/// Version 1.17 adds the root plan (`browser-inline.md` §8.4, amended
/// 2026-10-22): a program's table of buckets, the buckets each read set and
/// each key selects, and how a root reaches its arguments (`programRows`,
/// `groupBuckets`, `keyBuckets`, `programRootArgs`, `pieceRoot`,
/// `pieceRootArg`, `programRootRow`, `programModelCell`).
/// Version 1.18 adds `programModelKept` (`browser-inline.md` §8.4, amended
/// 2026-10-23, #896).
/// Version 1.19 adds a branch hole's selector group
/// (`Program.HoleFacts.selector_group`; `browser-inline.md` §8.2, amended
/// 2026-10-24, #936).
/// Version 1.20 adds prerendered pages (`prerender.md` §4.4): the tree a
/// lowering writes for (`Build.prerender`) and `programPure`, which refuses
/// an `init` or a `view` that may have an effect.
/// Version 1.21 adds a subscription whose value reaches its key as a
/// message, through the dispatcher (`Program.Subscription.message`,
/// `programSubscriptionMessage`; `browser-inline.md` §10.3, #1163).
/// Version 1.22 adds routes (`prerender.md` §7): the placement that says a
/// program prerenders and holds its route list (`Placement.Places.prerender`),
/// a constructor whose `init` is handed its route (`Named.routed`), and the
/// origin and base a route's `Url` is made with (`Build.address`).
/// Version 1.23 adds build-time data (`prerender.md` §8.4): the placement
/// whose lambda makes the program of each page's value
/// (`Placement.Places.prerender_data`), the program it makes
/// (`Program.data`), and the two calls that read the value into the
/// lambda's parameter (`programDataSchema`, `programDataBind`).
/// Version 1.24 adds Trusted Types (`boundary.md` §9.4.7, amended
/// 2026-11-07): `Build.trusted_types`, the lowering's
/// `Lowering.trusted_types`, and `Context.reportTrustedTypes`.
/// Version 1.25 adds `Program.Subscription.whole`, a declaration whose key's
/// handler takes the message itself (`browser-inline.md` §3, amended
/// 2026-11-09, #2258).
/// Version 1.26 adds the lowering's entry-capture dependency and the
/// subscription fact that says whether that dependency is reachable.
/// Version 1.27 distinguishes scoped subscription bodies from native
/// listener installation (`Program.Subscription.waits`).
/// Version 1.28 adds the update-context writer dependencies and absence fact.
/// Version 1.29 lets the write-set pass read `afterRender` commands
/// (`Lowering.Effects.after_render`).
/// Version 1.30 adds `Context.programViewStatementGroups`: the read sets of a
/// `view`'s statements (`browser-inline.md` §8.2, amended 2026-11-23).
/// Version 1.31 adds `Program.Branch.selector_effect`: whether choosing a
/// branch's arm may have an effect (`browser-inline.md` §8.2, amended
/// 2026-11-23, a branch region), and `Program.Arm.never`, an arm that
/// never returns.
/// Version 1.32 adds `Context.programRetitles`, whether a key's writes
/// conflict with what a document's title reads (`browser-inline.md` §10.2,
/// amended 2026-11-10, #1168).
/// Version 1.33 lets the write-set pass read keyed commands
/// (`Lowering.Effects.keyed`: `Cmd.keyed`, `cancel`, `cancelAll` and
/// `map`; `browser-inline.md` §4, amended 2026-11-23).
/// Version 1.34 says of a hole's callee that its body is a branch
/// (`Program.Callee.Refusal.branch`), which `programBranch` on the hole then
/// reads (`browser-inline.md` §8.4, amended 2026-11-23, #2498).
/// Version 1.35 adds `Program.Key.message`, a key whose handler takes the
/// message from its root because its path passes a constructor of other
/// than one field, a record or a tuple (`browser-inline.md` §8.4, amended
/// 2026-11-23).
/// Version 1.36 adds `Context.programShowEffect`, `programShowFallbackIsText` and
/// `programShowFallbackText`: a `Show`'s fallback written as `Html.text e`
/// (`browser-inline.md` §8.2, amended 2026-11-23, *A `Show`*).
/// Version 1.37 asks `programShowFallback`, `programShowFallbackIsText` and
/// `programShowFallbackText` of a `For`'s fallback as of a `Show`'s
/// (`browser-inline.md` §9, amended 2026-11-24).
/// Version 1.38 asks `programBranch` and the `programBranch*` calls of a
/// `For` whose row is a lambda whose body is an `if` or a `case`: the row's
/// top is that branch (`browser-inline.md` §9, amended 2026-11-24).
/// Version 1.39 asks `programCallee`, `programInlineEnter` and
/// `programInlineLeave` of a `For` or a `Show` whose row function is a
/// named function of the program's module — the call of it with the item,
/// which adds no step to the call path — and `programBranch` and the
/// `programBranch*` calls of a `Show` whose body is a lambda whose body is
/// an `if` or a `case` (`browser-inline.md` §9 and §8.2, amended
/// 2026-11-24).
/// Version 1.40 adds `Context.programBranchChooseAll`: `programBranchChoose`
/// with the taken arm's statements run in it, in the order they are
/// written, sharing its `let`s (`browser-inline.md` §8.2, amended
/// 2026-11-24, *An arm's statements*), and
/// `Context.programBranchStatementGroups`, the read sets of an arm's
/// statements.
/// Version 1.41 adds `Context.programPieceWrap`: a message of a root another
/// module writes as pieces, under the constructors of the `Html.map`s around
/// the root's call, for an event of that root whose message goes through the
/// program's dispatcher (`browser-inline.md` §8.4, amended 2026-11-24).
/// Version 1.42 adds `Lowering.keeps_let`: which `let`s of a grouped root
/// the lowering keeps beyond the call of the function that made them
/// (`boundary.md` §9.4.8, *What a lowering keeps*).
/// Version 1.43 adds `Lowering.reads_handler_at_event`: which events of a
/// root the lowering reads the handler of where the event fires, from the
/// values the root's function holds then (`boundary.md` §9.4.8, *A handler
/// read at the event*).
/// Version 1.44 adds `Lowering.evaluates_hole_once`: which holes of a root
/// the lowering evaluates at most once in each evaluation of the function
/// the root is the body of, and never again from what an earlier
/// evaluation read (`boundary.md` §9.4.8, *A hole evaluated once*).
/// Version 1.45: `Program.HoleFacts.selector_group` of a `Show` keyed by
/// identity, the read set of its payload's identity alone (`boundary.md`
/// §9.4.6, `write-sets.md` *a `Show` keyed by identity*).
/// Version 1.46 adds `numberText`: the text of a `number` constant's value,
/// which a lowering writes where it writes the constant into markup
/// (`boundary.md` §9.4.6, amended 2026-12-03, #2753; master's 1.42,
/// numbered 1.46 when it merged in after the 1.42–1.45 of the ownership checker's branch).
/// Version 1.47 adds run-time markup values beside `no_markup_values`
/// (`Lowering.markup_values`, `Lowering.primitives`; `browser-inline.md`
/// §8.2, amended 2026-12-10, *A markup value at run time*).
/// Version 1.48 adds `Context.openFence` and `closeFence`: whether code a
/// lowering hoists out of the declaration reads a temporary the
/// declaration bound (`browser-inline.md` §8.2, amended 2026-12-11).
/// Version 1.49 adds `Context.programViewLetSlots` and
/// `programViewLetsEnter`: the `let`s of a `view` whose body is a branch
/// that may have an effect of `Debug`'s, computed once per pass into slots
/// (`browser-inline.md` §8.2, amended 2026-12-11).
/// 1.47, 1.48 and 1.49 are master's 1.43, 1.44 and 1.45, numbered so when
/// they merged in after the 1.43–1.46 of the ownership checker's branch (1.49 in the merge of
/// 2026-12-12); the amendments of `browser-inline.md` name them by master's
/// numbers.
/// Version 1.50 adds `Tree.letReaders`: per `let` of a root, the root's
/// values that read it, directly or through a later `let`, so a lowering's
/// `keeps_let` answers from the reads that decide what it keeps
/// (`boundary.md` §9.4.6, §9.4.8, *What a lowering keeps*, amended
/// 2026-12-12).
/// Version 1.51 adds `Context.programViewStatementsEnter`: `programViewEnter`
/// with the `view`'s statements evaluated among its `let`s, in the order
/// they are written (`boundary.md` §9.4.6, `browser-inline.md` §8.2, both
/// amended 2026-12-25).
/// Version 1.52 adds `Context.rowLetsPureTotal`: whether every `let` and
/// statement of a row's body is proven pure and total, so that a lowering
/// may make the row in an eager arm while the arm is hidden (`boundary.md`
/// §9.4.6, `browser-inline.md` §8.2, both amended 2026-12-26).
/// Version 1.53 adds `Lowering.hands_own`: the fields of a program's record
/// that the lowering's program hook calls only with arguments it makes for
/// that call and keeps nothing of (`boundary.md` §9.4.8, *What a program hook
/// hands*).
/// Version 1.54 adds `Program.Subscriptions.tagger_effect`: a subscription
/// whose tagger is not proven total, in a program whose set the lowering
/// cannot make where the page runs (`boundary.md` §9.4.6, #644).
/// Version 1.55 adds `Context.pieceEventCall` and `pieceEventArgs`, a
/// handler value of another module's markup that is a constructor applied to
/// values; `programPieceWhole` and `programPieceReaches`, the program's
/// message such a constructor makes and the keys a root's messages may be of;
/// and `programDispatchSome`, a dispatcher of some keys (`boundary.md`
/// §9.4.6, `browser-inline.md` §8.4, amended 2026-12-31, #2687).
pub const version: Version = .{ .major = 1, .minor = 55 };

/// The newest version whose gated feature a tree can use. No minor version
/// has gated one yet, so every tree requires 1.0 and every lowering of
/// major version 1 is handed it.
pub const gated: Version = .{ .major = 1, .minor = 0 };

pub const Version = struct {
    major: u16,
    minor: u16,

    /// Whether a lowering written against `targets` renders every feature a
    /// tree that `requires` this version uses: the same major version, and
    /// a minor at least as new.
    pub fn covers(targets: Version, requires: Version) bool {
        return targets.major == requires.major and targets.minor >= requires.minor;
    }
};

/// 1.48: what `Context.openFence` replaces and `closeFence` restores: the
/// fence around it, if one was open (`set`, the number of the last
/// temporary placed before it), and whether code inside that fence had
/// read a temporary from outside it already. Opaque to a lowering.
pub const Fence = struct { set: bool, number: u32, crossed: bool };

/// 1.47: markup primitive `name` binds to the runtime export `runtime`.
pub const PrimitiveExport = struct { name: []const u8, runtime: []const u8 };

/// A lowering: what a platform's Zig module lists in `pub const lowerings`
/// (§9.5), and what a manifest's `"markup".lowering` names.
pub const Lowering = struct {
    /// What a manifest's `"lowering"` names.
    name: []const u8,
    /// The interface version the lowering was written against (§9.4.6).
    targets: Version,
    /// 1.13: retain producer substitutions and emit the direct consumer plan.
    parameterised_templates: bool = false,
    /// 1.24: the lowering honours `Build.trusted_types` and writes no
    /// HTML-parsing sink when it is set (`boundary.md` §9.4.7). A build
    /// whose project sets it is refused for a lowering that does not.
    trusted_types: bool = false,
    /// The markup runtime's exports this lowering's emitted code imports,
    /// each with its parameter count (§9.4.5).
    runtime: []const RuntimeExport,
    /// Runs once per module that has a surviving markup root, before any of
    /// its roots: hoists what the module needs.
    module: *const fn (cx: *Context, tree: *const Tree) Error!void,
    /// Runs where the program evaluates a root of kind `expression`, with
    /// the root's values already evaluated; returns what the root evaluates
    /// to.
    root: *const fn (cx: *Context, tree: *const Tree, root: Root.Index) Error!Expr,
    /// 1.5: the lowering evaluates a grouped root's values itself
    /// (`Context.grouped`), so the compiler does not evaluate them where the root stands.
    groups: bool = false,
    /// 1.6: the program constructors this lowering compiles whole, by
    /// module and value name in the platform chain (`Tea.sandbox`), each a
    /// `foreign` of its platform. Every call of one is handed to `program`;
    /// any other use of one is `view_not_compiled`; a use of one the
    /// lowering refuses (`Named.refused`) is `not_implemented`. Empty:
    /// none, and `program` is never called.
    programs: []const Named = &.{},
    /// 1.6: the program hook (`browser-direct.md` §11.1). Runs where a call
    /// of one of `programs` stands, instead of the call's argument, and
    /// returns the program's mount: the call is compiled as the
    /// constructor applied to it, so the constructor's JavaScript makes
    /// the platform's `Program` of the mount. The record is not evaluated;
    /// what the lowering asks of it is (`Context.programInit`).
    program: ?*const fn (cx: *Context, tree: *const Tree, p: *const Program) Error!Expr = null,
    /// 1.15: the piece hook (`browser-inline.md` §8.4). Runs in a module
    /// whose markup root another module's program writes in place of a call
    /// of the root's function: it writes the root's pieces with
    /// `Context.pieceExport` and what the program site needs of them into
    /// `request.facts`. The module is lowered before the program's, so the
    /// program site reads the facts (`Context.programPiece`). Null: no
    /// root is written as pieces.
    piece: ?*const fn (cx: *Context, tree: *const Tree, request: *const PieceRequest) Error!void = null,
    /// 1.6: the values that place programs on a page, which a lowering
    /// lists when one program value mounted twice would share one state:
    /// the compiler refuses a top-level program value named twice among
    /// what `main`'s placements place (`program_mounted_twice`). Empty:
    /// none is refused.
    placements: []const Placement = &.{},
    /// 1.14: the lowering mounts a program itself where a placement places
    /// it at a constant element: a call of a `first` placement whose first
    /// argument is a program constructor's call and whose second is a
    /// string literal is compiled as that call alone, and the hook is handed
    /// the element's id (`Program.placed`). False: placements run as
    /// written.
    places: bool = false,
    /// 1.14: the program constructor's call is compiled as the mount the
    /// hook returns alone, the constructor not called: for a platform whose
    /// `Program` is the mount (its constructors' siblings the identity).
    constructs: bool = false,
    /// 1.15: the lowering's handlers take a key's leaf fields
    /// (`Program.Key.fields`) and write its arm with `Context.programArmFields`,
    /// which writes only the branches the key takes: `update` is written in
    /// place whatever its shape, and its body is never copied whole.
    arm_fields: bool = false,
    /// 1.14: the lowering compiles a program's subscriptions and commands
    /// away (`browser-inline.md` §3–§4): the modules of the platform chain
    /// whose `none`, `batch`, `map` and `on` (`sub`) and `none`, `batch`
    /// and `perform` (`cmd`) the write-set pass reads them through, for
    /// `Context.programSubscriptions` and `Context.programCommand`. Null:
    /// neither is read.
    effects: ?Effects = null,
    /// 1.6: set when the lowering has no run-time value of the markup type:
    /// a markup root that is not a program's `view` (`Program.view_root`)
    /// and every use of a markup primitive is `not_implemented`, with this
    /// text as the message, and the markup runtime is not held to the
    /// primitives (§9.4.5). Null: markup is a value, as before.
    no_markup_values: ?[]const u8 = null,
    /// 1.47 (`browser-inline.md` §8.2, amended 2026-12-10, *A markup value
    /// at run time*): with `no_markup_values` set, a markup root that is a
    /// value — not a program's `view`, not entered where a hole names it —
    /// is not refused: the compiler evaluates it as any root and asks `root`
    /// for its expression, and a use of a markup primitive is the runtime
    /// export `primitives` names for it. A read of a `let` or a parameter
    /// that names a root stays refused with `no_markup_values`' text.
    markup_values: bool = false,
    /// 1.47: the runtime export a markup primitive binds to, by the
    /// primitive's name, when it is not the primitive's own name: one the
    /// lowering's `runtime` uses for something else (`text`).
    primitives: []const PrimitiveExport = &.{},
    /// 1.20 (`prerender.md` §4): the lowering writes a program's render
    /// function in the prerender tree (`Build.prerender`), so a build of a
    /// chain that names it may prerender. False: a prerendering build is
    /// refused.
    prerenders: bool = false,
    /// 1.42 (`boundary.md` §9.4.8, *What a lowering keeps*): whether the
    /// lowering keeps the value of root `root`'s `k`-th `let` (`Root.lets`,
    /// which it evaluates itself because it `groups`) beyond the call of
    /// the function that made it, and reads it at a later call: a `let`
    /// evaluated once and read on each render after. The ownership checker
    /// reads each such value as held by a holder that it does not follow,
    /// so no write of it, or of a cell it shares, runs in place. A `let`
    /// evaluated again on every call, before anything reads it, is not
    /// kept. **The default keeps every one**: a lowering that says nothing
    /// is read on the side that refuses. A lowering that does not `groups`
    /// evaluates no `let` of its own, and is not asked.
    ///
    /// Nothing else of the program may be kept beyond the call that made
    /// it, except a value whose type is identity-safe (`Tree.identitySafe`:
    /// immutable, so it holds no cell that can be written in place), and
    /// what the platform rule of §9.4.8 lets a runtime keep.
    keeps_let: *const fn (tree: *const Tree, root: Root.Index, k: u32) bool = keepsEveryLet,
    /// 1.43 (`boundary.md` §9.4.8, *A handler read at the event*): whether,
    /// for root `root`, when it is the whole body of a function that its
    /// module names only as the `view` of a program's record, the lowering
    /// reads the handler of event `item` (an index into `Tree.items`)
    /// where the event fires, wherever it writes the root: it evaluates
    /// the handler's value then, from the function's parameters as they
    /// are then, and keeps no value of a render for it — no closure made at
    /// a render, no argument of a helper's call, no `let` kept in a slot.
    /// The ownership checker then reads the handler as a call made where
    /// the event fires, whose message escapes, and not as a closure that
    /// the runtime keeps. **The default is that the lowering keeps every
    /// handler**: a lowering that says nothing is read on the side that
    /// refuses.
    /// The checker asks it only of an event of an element that `root`'s
    /// markup reaches through elements and fragments alone
    /// (`MarkupTree.handlersAtEvent`).
    reads_handler_at_event: *const fn (tree: *const Tree, root: Root.Index, item: u32) bool = keepsEveryHandler,
    /// 1.44 (`boundary.md` §9.4.8, *A hole evaluated once*): whether, for
    /// root `root`, when it is the whole body of a function or the markup of
    /// an arm of an `if` or a `case` that is a hole's value of such a root,
    /// the lowering evaluates the value of hole `node` at most once in each
    /// evaluation of the function, wherever it writes the root: from the
    /// values that evaluation made or was handed, never again from a value
    /// it read at an earlier evaluation, and a helper's call in the hole is
    /// made there, at most once, with its arguments evaluated there. The
    /// ownership checker then reads the old value of a cell that the hole's
    /// own evaluation wrote as read by nothing the markup keeps. **The
    /// default is false**: the lowering may evaluate a hole again, or later,
    /// from the values it read (the `dom` lowering's block of inputs).
    /// The checker asks it only of a hole that `root`'s markup reaches
    /// through elements and fragments alone (`MarkupTree.holesOnce`).
    evaluates_hole_once: *const fn (tree: *const Tree, root: Root.Index, node: Node.Index) bool = evaluatesNoHoleOnce,
    /// 1.53 (`boundary.md` §9.4.8, *What a program hook hands*): the fields
    /// of a program's record, by name, that the lowering's program hook
    /// calls only with arguments it makes for that call and keeps nothing
    /// of after the call returns, and whose answer, where the field's type
    /// answers a message, it hands `update` once and keeps nothing of. The
    /// ownership checker reads each such argument as the function's own,
    /// and a constructor at such a field as one that gives a message up
    /// (kernel §6 rule 13, *What the runtime hands*). **The default names
    /// none**: a lowering that says nothing is read on the side that
    /// refuses.
    hands_own: []const []const u8 = &.{},

    pub const Effects = struct {
        sub: []const u8,
        cmd: []const u8,
        /// 1.26: the platform helper that captures a subscription's entry.
        /// When unreachable, registration needs no renderer context.
        entry_capture: ?Dependency = null,
        /// 1.27: command construction preserves its creator's log context.
        command_context: bool = false,
        /// 1.29: the runtime runs `cmd`'s `afterRender` work after the
        /// write pass that shows its model, so the pass reads it as a body
        /// that cannot suspend. False: an `afterRender` is unread.
        after_render: bool = false,
        /// 1.33: the runtime keeps a table of the bodies running under
        /// each key path, so the pass reads `cmd`'s `keyed`, `cancel`,
        /// `cancelAll` and `map`: a keyed body as the body it runs, a
        /// cancellation as work with no body. False: each is unread.
        keyed: bool = false,
        /// 1.28: every function that can write context/finalizer state.
        /// No reachable writer proves updates need no context wrapper.
        /// Null or an unresolved declaration keeps the wrapper.
        update_writers: ?[]const Dependency = null,

        pub const Dependency = struct {
            module: []const u8,
            name: []const u8,
            package: enum { core, platform } = .platform,
        };
    };
};

/// 1.42: `Lowering.keeps_let`'s default: every `let` is kept.
pub fn keepsEveryLet(tree: *const Tree, root: Root.Index, k: u32) bool {
    _ = tree;
    _ = root;
    _ = k;
    return true;
}

/// 1.43: `Lowering.reads_handler_at_event`'s default: every handler is kept
/// from the render that made it.
pub fn keepsEveryHandler(tree: *const Tree, root: Root.Index, item: u32) bool {
    _ = tree;
    _ = root;
    _ = item;
    return false;
}

/// 1.44: `Lowering.evaluates_hole_once`'s default: no hole is known to be
/// evaluated once.
pub fn evaluatesNoHoleOnce(tree: *const Tree, root: Root.Index, node: Node.Index) bool {
    _ = tree;
    _ = root;
    _ = node;
    return false;
}

/// 1.42: `Lowering.keeps_let` of a lowering that evaluates a `let` again in
/// each piece of code that reads it, as a local of that code, and keeps none.
pub fn keepsNoLet(tree: *const Tree, root: Root.Index, k: u32) bool {
    _ = tree;
    _ = root;
    _ = k;
    return false;
}

/// 1.6: a value of a module of the platform chain, by the module's name and
/// its own.
pub const Named = struct {
    module: []const u8,
    name: []const u8,
    /// Set: the lowering refuses the value — every use of it is
    /// `not_implemented`, with this text as the message, and the hook never
    /// sees it. How a lowering turns away another architecture's program
    /// constructor that its runtime cannot run (`Browser.hosted` under one
    /// that compiles The Elm Architecture itself).
    refused: ?[]const u8 = null,
    /// 1.22 (`prerender.md` §7.3): a program constructor whose `init` is
    /// handed the `Url` of its page's route, so a prerendering build of it
    /// needs the project's `"build"."origin"` (`prerender_needs_origin`).
    routed: bool = false,
};

/// 1.6: a value that places programs, and which of its arguments are them.
pub const Placement = struct {
    module: []const u8,
    name: []const u8,
    places: Places,

    pub const Places = enum(u8) {
        /// Its one argument, a list: each element a program (`programs`).
        list,
        /// Its first argument (`mountAt`).
        first,
        /// 1.22 (`prerender.md` §7.2): its first argument, a program, which
        /// the build prerenders at each route of its second, a `List String`
        /// (`Browser.prerender`). `main`'s body says so, or a `first`
        /// placement there whose first argument does, or this call's first
        /// argument is such a placement; anywhere else the call is refused.
        /// In every tree but the prerender tree the call is compiled as its
        /// first argument, and the list is never evaluated; in the prerender
        /// tree it is called as written, the list checked pure, so `main` is
        /// what it gives: `[render, routes]`, the render function and the
        /// routes as an array, which the prerender entry exports. Only a
        /// lowering that `prerenders` declares one.
        prerender,
        /// 1.23 (`prerender.md` §8.4): its first argument, a schema, and its
        /// second, a lambda written in place whose body is a program call,
        /// or a `first` placement around one (`Browser.prerenderData`):
        /// the build prerenders the program at each route the project's data
        /// program gives, the lambda's parameter that route's value. `main`'s
        /// body says so, or a `first` placement there; anywhere else, and
        /// with another `prerender` or `prerender_data` call on the same
        /// spine, the call is refused. In every tree the call is compiled as
        /// the lambda's body, whose program is `Program.data`: its lowering
        /// reads the value where it mounts or renders and binds the
        /// parameter to it (`programDataBind`). Only a lowering that
        /// `prerenders` declares one.
        prerender_data,
        _,
    };
};

/// 1.6: one call of a program constructor, as the compiler found it
/// (`write-sets.md` §1.1's shape). What the record holds is read through
/// the context (`programInit`); the shapes say what the compiler could
/// reach.
/// 1.15: a root a program of another module writes as pieces
/// (`Lowering.piece`).
pub const PieceRequest = struct {
    root: Root.Index,
    /// The name of the declaration whose body the root is, which every piece's
    /// name begins with: `view` gives `<Module>$view$bind$0`.
    decl: []const u8,
    /// The root's ordinal among its declaration's pieces.
    ordinal: u32,
    /// What the program site reads, written with `arena`, which outlives the
    /// module's lowering.
    facts: *PieceFacts,
    arena: std.mem.Allocator,
};

/// 1.15: what a program site knows of another module's root it writes as
/// pieces, from that module's lowering (`Lowering.piece`).
pub const PieceFacts = struct {
    /// The pieces were written; false when the owner refused the root, which
    /// it reported.
    written: bool = false,
    /// The lowering's own record of the pieces — their names, the static
    /// markup, the elements, the read sets of each binding function, the
    /// constructors the events send — in `PieceRequest.arena`: what its
    /// program site reads. The compiler never looks inside.
    data: ?*const anyopaque = null,
};

/// 1.15: a constructor by its module, its index among that module's
/// constructors and its row in that module's interface (`none` when the
/// module does not export it).
pub const Ctor = struct {
    module: u32,
    index: u32,
    iface: u32,
    pub const none: u32 = std.math.maxInt(u32);
};

pub const Program = struct {
    /// 1.28: false only if no declared context/finalizer writer is reachable.
    update_context: bool = true,
    /// Which of `Lowering.programs` is called.
    constructor: u32,
    /// The argument is a record literal written at the call, whose fields
    /// the shapes below describe. False: it is anything else — a local, a
    /// value a call computes, a top-level record — and every shape is
    /// `computed`.
    record: bool,
    /// What `view` is.
    view: Shape,
    /// `view == .markup`: the root of this module's tree that is the
    /// function's body. 1.10: also `view == .function` with `view_lets`,
    /// the root that is the body past its `let`s.
    view_root: ?Root.Index,
    /// 1.10: `view` is a function whose body is `let`s around markup
    /// written in place, `view_root` (`browser-direct.md` §5.4): its
    /// `let`s only the root reads are the root's (`Root.lets`), and the
    /// others run where `programViewEnter` binds the root's inputs. A
    /// lowering before 1.10 sees `.function`, as before.
    view_lets: bool = false,
    /// 1.10 (S4's review): `view` is a function whose body, past its
    /// `let`s, is an `if` or a `case` — a branch at the page's root, with no
    /// markup node: `programBranch` and the calls after it take
    /// `Node.Index.none` for it, and `programViewEnter` binds `view`'s
    /// parameter and its `let`s with no root. `view_root` is null.
    view_branch: bool = false,
    /// 1.14, `Lowering.places` only: where the program is known to mount —
    /// at the element a placement written around this call names, the
    /// placement itself compiled away; at `document.body`, when the call is
    /// `main`'s whole body; or not known.
    placed: Placed = .unknown,
    /// 1.12: the root value slot keeps complete helper/branch documents for body and title.
    document_branch: bool = false,
    /// 1.23 (`prerender.md` §8.4): the program is the body of a
    /// `prerender_data` placement's lambda, whose parameter, the page's
    /// value, its `init` may read. The lowering binds it
    /// (`programDataBind`) before it evaluates `init`, in the mount and in
    /// the render function alike, to the value it decodes with the schema
    /// `programDataSchema` gives.
    data: bool = false,
    /// What `update` is: `markup` and `function` alike are functions this
    /// module declares or the record writes; `other_module` or `computed`.
    update: Shape,

    /// 1.14: where a program mounts (`placed`).
    pub const Placed = union(enum) { unknown, body, at: []const u8 };

    pub const Shape = enum(u8) {
        /// A top-level function of this module or a lambda written in the
        /// record, whose body is markup written in place.
        markup,
        /// A top-level function or a lambda whose body is anything else.
        function,
        /// A function of another module.
        other_module,
        /// Anything else: a value a call computes, a local.
        computed,
        _,
    };

    /// Where `Context.programReport` points.
    pub const Part = enum(u8) { call, init, update, view, _ };
    /// What `Context.programReport` reports.
    /// `program_shape` (1.14): a refusal by a language rule, never "not yet".
    pub const Code = enum(u8) { not_implemented, view_not_compiled, program_shape, _ };

    /// 1.7: one leaf message key of the program (`write-sets.md` §4.4),
    /// what `Context.programKeys` lists.
    pub const Key = struct {
        /// The key as `beni dump --stage=writes` names it, for a handler's
        /// name (`Inc`, `GotPage · Typed`, `(any)`, `*`).
        name: []const u8,
        /// The handler's parameter count: the fields of the constructor,
        /// for a key that is one named constructor; one, the message
        /// itself, for any other.
        params: u32,
        /// The key's write set is `value ρ` (class `*`): its handler
        /// re-runs every group of the page (`browser-direct.md` §4.1,
        /// `patchAll`).
        star: bool,
        /// 1.15: when `star`, which of the three kinds of `*` it is (the
        /// owner, 2026-10-17; `browser-inline.md` §5, §8.7).
        /// 1.15: the leaf constructor's arity for a key whose last step names
        /// one, however deep, else one (the message part itself): what a
        /// handler written from its fields takes (`programArmFields`).
        fields: u32 = 1,
        /// 1.35: the handler takes the message itself, from its root, and
        /// `fields` is one: the key's path passes a constructor of other
        /// than one field, a record or a tuple, so the leaf constructor's
        /// fields alone would lose the rest of the message, which `update`
        /// may read (`browser-inline.md` §8.4, amended 2026-11-23). Every
        /// sender hands it the message; `programArmFields` reads the parts.
        message: bool = false,
        star_kind: StarKind = .none,
        /// 1.15: for a `*` key of lost precision, where the pass lost it: the
        /// first approximation in source order, and how many more.
        lost: ?Lost = null,
        /// 1.15: the key as the program spells it — its constructors, `Run`,
        /// `GotPage Typed` — where `name` may say `(any)`.
        spelled: []const u8 = "",
        /// 1.15: the first cap of the write-set pass that cut the key's writes.
        cap: Cap = .none,

        pub const Cap = enum(u8) { none, depth, alternatives, instantiation, rounds, size, work, leaves, _ };

        pub const Lost = struct {
            /// `local`: a call of a function a local holds — a pattern
            /// variable, a `let` — which the compiler knows only as a value.
            /// 1.49, `foreign`: a call of a `foreign` value, whose result no
            /// pass can see into (`browser-inline.md` §8.7, amended
            /// 2026-12-11).
            kind: enum(u8) { call, parameter, record, local, foreign, _ },
            /// Where it is, `Main.beni:27:13`, and its source text when that
            /// is one short line (`f model`), else empty.
            where: []const u8,
            text: []const u8,
            more: u32,
            /// What `Context.programReportAt` reports at.
            site: u32,
        };

        pub const StarKind = enum(u8) {
            none,
            /// Lost precision, a limit of the compiler: a cap of the write-set
            /// pass cut the key, the pass marked its whole write an
            /// approximation (`Lost`), or neither `update`'s annotation nor
            /// `init` says what the model's type is.
            precision,
            /// An exact inferred write of the whole model whose type is a
            /// record of more than one field — by `update`'s annotation or by
            /// the record literal `init` makes: it hides which fields changed.
            whole_record,
            /// The model is one value — its type is no record of several
            /// fields — written exactly.
            single_value,
            _,
        };
    };

    /// 1.7: what `Context.programHole` says of one hole of the program's
    /// `view`: a text hole (`node`) or an attribute (`item`, its index in
    /// `Tree.items`).
    pub const HoleRef = union(enum) { node: Node.Index, item: u32 };

    pub const HoleFacts = struct {
        /// Evaluation reads of helper arguments not proven pure and total;
        /// kept separate from the callee's demanded leaf reads.
        entry_groups: []const u32 = &.{},
        /// The hole's anchored read set (`write-sets.md` §3.6), as a
        /// number: two holes of one program have one number exactly when
        /// they read the same model paths. What a group is (§5.3).
        group: u32,
        /// No key's write set conflicts with the read set (§2.5): the hole
        /// shows the same value for the page's life (§9.1, R3).
        static: bool,
        /// `static`, and §9.1 bakes it: the text the template holds in the
        /// hole's place, verbatim (plain: nothing to escape). Null
        /// otherwise.
        bake: ?[]const u8,
        /// Where the hole is written, `Main.beni:12:9`, for a message that
        /// names it; empty when the pass did not see it.
        where: []const u8 = "",
        /// 1.19: of a hole whose value is an `if` or a `case`, the anchored
        /// read set of choosing its arm alone — its scrutinee and the facts
        /// each arm is taken under, not what the arms' values read — as a
        /// group number, as `group` is. Null when the pass has none: then
        /// choosing the arm is taken to read all of `group`. 1.45: of a
        /// `Show` keyed by identity, the read set of its payload's identity
        /// alone: a key whose writes conflict with it may make the payload
        /// another object (`write-sets.md` §1.3).
        selector_group: ?u32 = null,
    };

    /// 1.8: what `Context.programList` says of one `For` of the program's
    /// `view`.
    pub const ListFacts = struct {
        /// Its `each` is exactly a path of the model or of an enclosing
        /// row's item (`browser-direct.md` §6.2): a key's edits name what
        /// changed. False: a derived list, which every key whose writes
        /// conflict with its reads `replaced`.
        exact: bool,
        /// K3 (`browser-direct.md` §6, as amended for S2): the number of
        /// rows `init` gives, each written into the template
        /// (`Context.programRowBake`); null when the list is made at mount.
        baked: ?u32 = null,
    };

    /// 1.8: an index symbol of a key's edits (`write-sets.md` §2.3), which
    /// `Context.programIndex` evaluates; `every` stands for every row, and
    /// `unknown` for a position the handler cannot compute.
    pub const Index = enum(u32) {
        every = std.math.maxInt(u32),
        unknown = std.math.maxInt(u32) - 1,
        _,
    };

    /// 1.8: a list's edit tag (`write-sets.md` §2.3), as an edit says it.
    pub const Tag = enum(u8) { set, append, prepend, clear, insert, remove_at, swap, all, remove_some, permute, replaced, _ };

    /// 1.8: one thing a key's write set does to a `For`'s rows
    /// (`Context.programEdits`).
    pub const Edit = struct {
        /// The rows of the enclosing `For`s it is under, outermost first:
        /// one index per enclosing `For` (`every`: in each of its rows).
        outer: []const Index,
        what: What,

        pub const What = union(enum) {
            /// The list's shape: its tag and the tag's index symbols
            /// (`unknown` where the tag has none).
            shape: struct { tag: Tag, a: Index = .unknown, b: Index = .unknown },
            /// The rows at `at` (`every`: each row): call the row groups
            /// `groups` (`HoleFacts.group` numbers) on them; `rekey` when
            /// the row's key may change there. 1.9: `changed`, at `every`,
            /// only the rows whose item changed need it (an element write
            /// at `[*]` of reads bound to the row: the identity walk), and
            /// it is never merged with a visit of every row; `selector`, at
            /// `every`, every read that makes the visit is the row's
            /// selector input's path (`Row.selector`), so only the rows
            /// keyed by the old and the new probe need it.
            rows: struct { at: Index, groups: []const u32, rekey: bool = false, changed: bool = false, selector: bool = false },
        };
    };

    /// 1.9: what an `html` hole or a component node calls, which a program
    /// lowering may write in place (`Context.programCallee`).
    pub const Callee = struct {
        /// The markup root written in place — a function of the calling
        /// module's body after its `let`s, or the markup an `Html.map` is
        /// applied to — or null, when `refusal` says why not.
        root: ?Root.Index,
        /// How many `Html.map`s the call is under.
        maps: u32 = 0,
        /// Every map's function is a constructor's shape (§9.1): the
        /// messages of the markup are composed at compile time.
        composed: bool = true,
        /// The callee's body has `let`s its markup does not read, which
        /// `programInlineEnter` with `made` evaluates.
        statements: bool = false,
        refusal: Refusal = .none,
        /// 1.10: a component's function may call `Debug`, directly or
        /// through what it calls — what the development verify mode asks
        /// before it makes a component's markup again (`browser-direct.md`
        /// §8.3). True when not known, and for a hole's call, whose callee
        /// is a value `reachesDebug` answers for.
        debug: bool = true,

        pub const Refusal = enum(u8) {
            none,
            /// A function that calls itself on the current path.
            recursive,
            /// A component with children written between its tags.
            children,
            /// A function of another module.
            other_module,
            /// A function whose body computes its markup, or a value.
            not_markup,
            /// 1.34: a function of this module whose body, past its `let`s,
            /// is an `if` or a `case`. `programInlineEnter` enters the call
            /// and binds its parameters with no root; under that call's
            /// frame `programBranch` on the hole gives the callee's branch,
            /// and its arms are entered as a branch's at the hole are, with
            /// no step of their own on the call path (`browser-inline.md`
            /// §8.4, amended 2026-11-23). A lowering that does not read it
            /// refuses the call.
            branch,
            _,
        };
    };

    /// 1.10: what `Context.programBranch` says of an `html` hole whose
    /// value is an `if` or a `case` (`browser-direct.md` §5.5, S4's
    /// amendment, item 3): its arms in order, an arm whose body is itself a
    /// `case` replaced by that `case`'s arms (`else if`).
    pub const Branch = struct {
        arms: []const Arm,
        /// (S4's review) Evaluating the branch's value may call `Debug`, or
        /// may have another effect: what a branch with no hole value — a
        /// `view`'s body, `Node.Index.none` — says in place of
        /// `reachesDebug` and `Tree.everyRender`.
        debug: bool = true,
        effect: bool = true,
        /// 1.31: choosing the arm may have an effect: a `case`'s scrutinee,
        /// or an `else if`'s, may, or the arguments of a call that is the
        /// branch's one arm (`browser-inline.md` §8.2, amended 2026-11-23,
        /// a branch region).
        selector_effect: bool = true,
    };

    /// 1.10: one arm of a branch: what its result is, past the arm's
    /// `let`s.
    pub const Arm = struct {
        what: What,
        /// No value takes the arm — its pattern names a constructor nothing
        /// builds (`backend.md` §9) — so it is never shown.
        dead: bool = false,
        /// The arm has `let`s its result does not need, which
        /// `programBranchEnter` with `made` evaluates.
        statements: bool = false,
        /// 1.15: `what` is `markup` whose root reads no variable the
        /// branch binds — no pattern variable, no `let` of the arm — so its
        /// values can be bound without branch variables. Eager evaluation
        /// additionally requires `valuePureTotal`; effects and possible
        /// failures execute only in the selected arm
        /// (`programBranchEager`).
        eager: bool = false,
        /// 1.31: `what` is `value`, a call of core's `Debug.todo`, which never
        /// returns: `programBranchChoose` throws when the value takes the arm,
        /// so the arm shows nothing (`browser-inline.md` §8.2, amended
        /// 2026-11-23, a branch region).
        never: bool = false,

        pub const What = union(enum) {
            /// Markup written in place: this root, whose values are
            /// evaluated once `programBranchEnter` binds its inputs.
            markup: Root.Index,
            /// A call of a function of this module whose body after its
            /// `let`s is markup, under no `Html.map`: the callee's root, its
            /// parameters bound by `programBranchEnter` as a call written in
            /// place is (1.9).
            call: Root.Index,
            /// Anything else: a markup value, `programBranchValue`.
            value,
        };
    };

    /// 1.14 (`Lowering.effects`): one `Sub.on` declaration of the program's
    /// subscription set (`browser-inline.md` §3).
    pub const Subscription = struct {
        /// The key whose handler each value the start sends calls
        /// (`programKeys`), with that value as each field of its
        /// constructor (`fields` of them).
        handler: u32,
        fields: u32,
        /// The first declaration of the set whose key is equal to this
        /// one's: itself, or an earlier one whose start the two share.
        first: u32,
        /// Where the declaration's start is written, `Push.beni:23:12`.
        where: []const u8,
        /// 1.21: the key tree splits the tagger's constructor again on the
        /// value itself, so which key a value reaches is known only when it
        /// is sent: the value goes, as the message the tagger makes of it
        /// (`Context.programSubscriptionMessage`), through the program's
        /// dispatcher, and `handler` names no key (`browser-inline.md`
        /// §10.3).
        message: bool = false,
        /// 1.25: `handler`'s key has no step that names the tagger's
        /// constructor — no step, or a default step last — so its handler
        /// takes the message itself (`Program.Key.fields`): each value is
        /// sent to it as the message the tagger makes of it
        /// (`Context.programSubscriptionMessage`), not as the fields
        /// (`browser-inline.md` §3, amended 2026-11-09, #2258).
        whole: bool = false,
        /// 1.26: a native callback can capture the renderer entry in this
        /// build. False only when the lowering's capture helper is absent
        /// from source reachability; timer-only builds pay no context cost.
        entry: bool = true,
        /// 1.27: the start is a body run in the program's task scope,
        /// rather than an installer returning its own remover.
        waits: bool = false,
    };

    /// 1.14: what `Context.programSubscriptions` says of the set.
    pub const Subscriptions = union(enum) {
        /// The declarations, in order.
        set: []const Subscription,
        /// The set reads the model.
        model,
        /// The pass could not read the value as a set of declarations.
        unknown,
        /// The declaration at this place has a tagger that gives no
        /// constructor of the message type.
        no_key: []const u8,
        /// The declaration at this place has a tagger whose message the key
        /// tree splits again on its payload, or that wraps the value: a
        /// limit of the compiler.
        limit: []const u8,
        /// 1.54: the declaration at this place has a tagger, or a function a
        /// `map` composed onto it, that is not proven total, in a program
        /// whose set the lowering cannot make where the page runs: a direct
        /// send would call no tagger and drop what it does.
        tagger_effect: []const u8,
    };

    /// 1.14: what `Context.programCommand` says of a key's command, or of
    /// `init`'s (`browser-inline.md` §4).
    pub const Command = union(enum) {
        /// `Cmd.none`: nothing to run.
        none,
        /// Bodies that cannot suspend.
        runs,
        /// A body that may suspend, written at this place.
        suspends: []const u8,
        /// The pass could not read it.
        unknown,
    };

    /// 1.17: one bucket of a program's table (`browser-inline.md` §8.4,
    /// amended 2026-10-22): the row, a root's, and the bucket of the row.
    pub const BucketRef = struct { row: u32, bucket: u32 };

    /// 1.17: how a root reaches one argument of its function: an object
    /// every key keeps (`held`), a value below one (`through`), a value below
    /// the program's model cell (`cell`), or a value the same on every
    /// evaluation (`constant`).
    pub const RootArg = enum(u8) { held, through, cell, constant, _ };

    /// 1.7: what a view event's handler value makes when its event fires
    /// (`Context.programMessage`).
    pub const Message = union(enum) {
        /// The message is key `key`'s constructor applied: call that key's
        /// handler with `args`.
        key: struct { key: u32, args: []const Expr },
        /// A message value, which only a dispatcher can route.
        value: Expr,
    };
};

pub const Error = error{ OutOfMemory, Reported };

/// One export of the markup runtime a lowering's emitted code imports.
pub const RuntimeExport = struct {
    name: []const u8,
    arity: u8,
};

/// The compile-time half of §9.4.6's check: a lowering written against a
/// major version this interface is not, or a newer minor, does not compile
/// into beni. The registry `build.zig` generates calls it for every
/// lowering it lists.
pub fn checkTargets(comptime l: Lowering) void {
    if (l.targets.major != version.major or l.targets.minor > version.minor) {
        @compileError(std.fmt.comptimePrint(
            "the markup lowering '{s}' targets interface {d}.{d}, and this beni has interface {d}.{d}",
            .{ l.name, l.targets.major, l.targets.minor, version.major, version.minor },
        ));
    }
}

// ---- The typed markup tree (§9.4.2) -----------------------------------------

pub const Tree = struct {
    /// The module's markup sites, in instruction order.
    roots: []const Root,
    /// `For` rows and `Show` bodies.
    rows: []const Row,
    /// Every `Node.Index` points in here; `payload` indexes the array of
    /// the node's kind.
    nodes: []const Node,
    elements: []const Element,
    fragments: []const Fragment,
    texts: []const Text,
    holes: []const Hole,
    components: []const Component,
    fors: []const For,
    shows: []const Show,
    /// Attributes, escapes and events, in source order per element.
    items: []const Item,
    /// Class and style lists written in place.
    entries: []const Entry,
    props: []const Prop,
    /// Ranges of children, in source order.
    children: []const Node.Index,
    /// Markup names, text and constants: UTF-8, text already trimmed and
    /// decoded (language.md §11.4).
    strings: Strings,
    /// The vocabulary rows the nodes name, with their facts.
    vocabulary: Vocabulary,
    /// The newest interface version whose gated feature the tree uses.
    requires: Version,
    /// 1.2: per value, whether it is a value of a `markup` row's root that
    /// reads nothing but the row's item — no input, no capture, no position
    /// — so it is the same whenever the item is. Empty: none is known to.
    item_only: []const bool = &.{},
    // 1.16: a value whose type permits identity skips; absent means unknown.
    identity_safe: []const bool = &.{},
    /// 1.4: per value, whether it is the same JavaScript value every time
    /// it is evaluated — a literal, a constructor of no fields, a top-level
    /// value or function — so it need not be kept or compared from render
    /// to render. Empty: none is known to be.
    constant: []const bool = &.{},

    /// 1.5: per value of a root of kind `expression`, a range of
    /// `read_sets`: the positions in its root's `reads` of the paths it
    /// reads. Empty: no value is known to read anything.
    value_reads: []const Range = &.{},
    read_sets: []const u32 = &.{},
    /// 1.5: per value, whether evaluating it may have an effect other than
    /// `Debug`'s (language.md §11.11): a lowering evaluates such a value of
    /// a grouped root on every render. Empty: none may.
    every_render: []const bool = &.{},
    /// 1.5: per value, `k + 1` when the value is exactly its root's `k`-th
    /// read — a local read through its fields and nothing more — and 0
    /// otherwise. Empty: none is known to be.
    value_paths: []const u32 = &.{},
    /// 1.50: per value that is a root's `let` (`Root.lets`), a range of
    /// `let_reader_values`: the values of the root (`Root.values`) that
    /// read it, directly or through a later `let` of the root, ascending.
    /// Shorter than the values: unknown (`letReaders` answers null).
    let_readers: []const Range = &.{},
    let_reader_values: []const Value.Index = &.{},
    /// 1.50: per root, whether it may be the markup of a program's `view`:
    /// the body past its `let`s of the function a record's `view` field
    /// names, of a record that is a call's one argument (a document's
    /// `body`, a `let` that names it). False: it is none. Shorter than the
    /// roots: unknown (`mayBeProgramView` answers true).
    program_views: []const bool = &.{},
    /// 1.50: per value of a root, what its expression holds (`ValueShape`).
    /// Shorter than the values: unknown (`valueShape` answers the worst).
    value_shapes: []const ValueShape = &.{},

    /// What value `v`'s expression holds (`value_shapes`); where the
    /// tree does not say, every flag set.
    pub fn valueShape(t: *const Tree, v: Value.Index) ValueShape {
        const at = @backingInt(v);
        if (at >= t.value_shapes.len) return .{ .branch = true, .lambda = true, .own_call = true };
        return t.value_shapes[at];
    }

    /// Whether root `r` may be the markup of a program's `view`
    /// (`program_views`); true where the tree does not say.
    pub fn mayBeProgramView(t: *const Tree, r: Root.Index) bool {
        const at = @backingInt(r);
        return at >= t.program_views.len or t.program_views[at];
    }

    /// The values of its root that read `let` value `v`, directly or
    /// through a later `let` (`let_readers`); null where the tree does not
    /// say, which a lowering reads as read by several.
    pub fn letReaders(t: *const Tree, v: Value.Index) ?[]const Value.Index {
        const at = @backingInt(v);
        if (at >= t.let_readers.len) return null;
        const r = t.let_readers[at];
        return t.let_reader_values[r.start..][0..r.len];
    }

    /// The position in its root's `reads` of the path value `v` is
    /// exactly, if it is one (`value_paths`).
    pub fn pathOf(t: *const Tree, v: Value.Index) ?u32 {
        const at = @backingInt(v);
        if (at >= t.value_paths.len or t.value_paths[at] == 0) return null;
        return t.value_paths[at] - 1;
    }

    /// Whether value `v` is the same on every evaluation (`constant`).
    pub fn identitySafe(t: *const Tree, v: Value.Index) bool {
        const at = @backingInt(v);
        return at < t.identity_safe.len and t.identity_safe[at];
    }

    pub fn isConstant(t: *const Tree, v: Value.Index) bool {
        const at = @backingInt(v);
        return at < t.constant.len and t.constant[at];
    }

    /// Whether value `v` is evaluated on every render (`every_render`).
    pub fn everyRender(t: *const Tree, v: Value.Index) bool {
        const at = @backingInt(v);
        return at < t.every_render.len and t.every_render[at];
    }

    /// The positions in its root's `reads` of the paths value `v` reads
    /// (`value_reads`).
    pub fn readsOf(t: *const Tree, v: Value.Index) []const u32 {
        const at = @backingInt(v);
        if (at >= t.value_reads.len) return &.{};
        const r = t.value_reads[at];
        return t.read_sets[r.start..][0..r.len];
    }

    /// Whether value `v` reads only its row's item (`item_only`).
    pub fn itemOnly(t: *const Tree, v: Value.Index) bool {
        const at = @backingInt(v);
        return at < t.item_only.len and t.item_only[at];
    }

    pub fn root(t: *const Tree, i: Root.Index) Root {
        return t.roots[@backingInt(i)];
    }

    pub fn row(t: *const Tree, i: Row.Index) Row {
        return t.rows[@backingInt(i)];
    }

    pub fn kind(t: *const Tree, n: Node.Index) Node.Kind {
        return t.nodes[@backingInt(n)].kind;
    }

    pub fn element(t: *const Tree, n: Node.Index) Element {
        return t.elements[t.payload(n, .element)];
    }

    pub fn fragment(t: *const Tree, n: Node.Index) Fragment {
        return t.fragments[t.payload(n, .fragment)];
    }

    pub fn text(t: *const Tree, n: Node.Index) Text {
        return t.texts[t.payload(n, .text)];
    }

    pub fn hole(t: *const Tree, n: Node.Index) Hole {
        return t.holes[t.payload(n, .hole)];
    }

    pub fn component(t: *const Tree, n: Node.Index) Component {
        return t.components[t.payload(n, .component)];
    }

    pub fn for_(t: *const Tree, n: Node.Index) For {
        return t.fors[t.payload(n, .for_)];
    }

    pub fn show(t: *const Tree, n: Node.Index) Show {
        return t.shows[t.payload(n, .show)];
    }

    pub fn childrenOf(t: *const Tree, r: Range) []const Node.Index {
        return t.children[r.start..][0..r.len];
    }

    pub fn itemsOf(t: *const Tree, r: Range) []const Item {
        return t.items[r.start..][0..r.len];
    }

    pub fn entriesOf(t: *const Tree, r: Range) []const Entry {
        return t.entries[r.start..][0..r.len];
    }

    pub fn propsOf(t: *const Tree, r: Range) []const Prop {
        return t.props[r.start..][0..r.len];
    }

    pub fn string(t: *const Tree, i: Strings.Index) []const u8 {
        return t.strings.get(i);
    }

    pub fn elementFacts(t: *const Tree, r: ElementRow) ElementFacts {
        return t.vocabulary.elements[@backingInt(r)];
    }

    pub fn attributeFacts(t: *const Tree, r: AttributeRow) AttributeFacts {
        return t.vocabulary.attributes[@backingInt(r)];
    }

    pub fn eventFacts(t: *const Tree, r: EventRow) EventFacts {
        return t.vocabulary.events[@backingInt(r)];
    }

    fn payload(t: *const Tree, n: Node.Index, expected: Node.Kind) u32 {
        const node = t.nodes[@backingInt(n)];
        std.debug.assert(node.kind == expected);
        return node.payload;
    }
};

/// Where a root or a row sits: the module's index and its instruction's
/// (backend.md §15.2). What identifies a template, never its text.
pub const Site = struct { module: u32, inst: u32 };

pub const Root = struct {
    site: Site,
    kind: Kind,
    /// The markup; `.none` for `row_lambda`, whose last value is its result.
    node: Node.Index,
    /// The values this root evaluates, in evaluation order (language.md §6).
    values: Value.Range,
    /// 1.5, `expression` only: values that each read one local of the
    /// enclosing declaration whole — every local a value reads, bound
    /// outside the root, in first-use order.
    inputs: Value.Range = .{ .start = 0, .len = 0 },
    /// 1.5, `expression` only: values that each read one path through one
    /// of the inputs — every path a value reads, distinct, in first-use
    /// order (`Tree.readsOf`).
    reads: Value.Range = .{ .start = 0, .len = 0 },
    /// 1.5, `expression` only: values that each are a constant `let` of
    /// the enclosing declaration only this root's values read, which the
    /// root evaluates (`Context.bindLet`), in source order.
    lets: Value.Range = .{ .start = 0, .len = 0 },

    pub const Index = enum(u32) { _ };
    pub const Kind = enum(u8) { expression, row_markup, row_lambda, _ };
};

/// A `For` row or a `Show` body: the function applied per item.
pub const Row = struct {
    /// The row function's instruction.
    site: Site,
    kind: Kind,
    /// `markup`: a `row_markup` root; `lambda`: a `row_lambda` root;
    /// `function`: unused.
    body: Root.Index,
    /// `function`: the row function, a value of the enclosing root.
    function: ?Value.Index,
    /// 1 (the item) or 2 (the item and its position; `For` only).
    arity: u8,
    /// The body may use the position.
    reads_index: bool,
    /// Values of the enclosing root: the locals the body uses, whole.
    captures: Value.Range,
    /// Values of the enclosing root: what a skip compares besides the item
    /// and the position (language.md §11.9); for `function`, the function.
    inputs: Value.Range,
    /// 1.3: the input that is a selector (language.md §11.9), set only on
    /// the `markup` row of a `For` keyed by a key function or by reference.
    /// Null: none is.
    selector: ?Selector = null,

    pub const Index = enum(u32) { _ };
    pub const Kind = enum(u8) { markup, lambda, function, _ };
};

/// 1.3: a row input read only in `==`/`/=` comparisons with the row's list
/// key (boundary.md §9.4.6). A row whose item, position and other inputs
/// are as last render's, and whose list key is `===` neither to last
/// render's probe nor to this one's, may be skipped when only it changed.
pub const Selector = struct {
    /// Its position among `Row.inputs`.
    input: u32,
    /// A value of the enclosing root that evaluates nothing, asked for
    /// wherever the inputs may be: the one key the comparisons can hold
    /// for, or a value `===` to no key.
    probe: Value.Index,
};

pub const Node = struct {
    kind: Kind,
    payload: u32,

    pub const Index = enum(u32) { none = std.math.maxInt(u32), _ };
    pub const Kind = enum(u8) { element, fragment, text, hole, component, for_, show, _ };
};

pub const Element = struct { row: ElementRow, items: Range, children: Range };
pub const Fragment = struct { children: Range };
/// Trimmed and decoded: the text the page shows.
pub const Text = struct { text: Strings.Index };
pub const Hole = struct {
    value: Value.Index,
    kind: HoleKind,
    /// 1.1: set on an `html` hole whose value is a saturated call of a
    /// top-level function that passes no evidence (language.md §11.6). The
    /// hole's `value` is the call made of these, so a lowering that ignores
    /// this renders the hole as before.
    call: ?Call = null,
};

/// A helper call in a hole: `callee` evaluates nothing and may be asked for
/// anywhere in the module, a hoisted kind included; `args` are values of
/// the root. A lowering may make the call only when an argument is not
/// `===` the one it was given last render (§9.4.4).
pub const Call = struct { callee: Value.Index, args: Value.Range };
pub const HoleKind = enum(u8) { text_string, text_number, text_char, text_bool, html, maybe_html, list_html, _ };

pub const Component = struct {
    props: Range,
    spread: ?Value.Index,
    /// `children` written as one hole: that hole's value.
    children: ?Value.Index,
    /// `children` written as markup between the tags: the children, which
    /// the lowering renders as one markup value and hands to
    /// `cx.componentCall`. Empty otherwise.
    children_nodes: Range,
    /// 1.5: the call may have an effect other than `Debug`'s: a lowering
    /// makes it on every render, never skipped.
    impure: bool = false,
};

pub const For = struct {
    each: Value.Index,
    fallback: ?Value.Index,
    mode: Mode,
    key: ?Value.Index,
    item_is_primitive: bool,
    row: Row.Index,

    /// `reference` is only ever over an item type that is primitive-`eq`
    /// (`item_is_primitive`): the checker refuses it over any other item
    /// (`unkeyed_for`, `for_keyed_by_reference`; language.md §11.9), so a
    /// lowering never keeps a record or a list by identity.
    pub const Mode = enum(u8) { key, position, reference, _ };
};

pub const Show = struct {
    when: Value.Index,
    fallback: ?Value.Index,
    mode: Mode,
    key: ?Value.Index,
    value_is_primitive: bool,
    body: Row.Index,

    pub const Mode = enum(u8) { key, identity, _ };
};

/// One attribute, escape or event, in source order.
pub const Item = struct {
    kind: Kind,
    name: Strings.Index,
    /// `attribute`: its row.
    attribute: AttributeRow,
    /// `event`: its row.
    event: EventRow,
    /// `attribute`, `escape`: the value class the checker recorded.
    class: Class,
    /// `event`: the handler's form.
    form: Form,
    /// `attribute`, `escape`: the value is a URL — the row says `url`, or
    /// the escape's name is one a URL is written to — so a lowering must
    /// refuse a script URL in it.
    url: bool,
    value: ItemValue,

    pub const Kind = enum(u8) { attribute, escape, event, _ };
    pub const Form = enum(u8) { message, payload, _ };
};

pub const Class = enum(u8) { string, int, float, bool, maybe_string, class_list, style_list, _ };

pub const ItemValue = struct {
    kind: Kind,
    /// `constant`: known at compile time (language.md §11.5).
    constant: Constant,
    /// `dynamic`: the value (for an event, the handler). `entries`: the
    /// whole list, for a lowering that writes it through its runtime
    /// rather than entry by entry.
    dynamic: ?Value.Index,
    /// `entries`: into `Tree.entries`.
    entries: Range,

    pub const Kind = enum(u8) { constant, dynamic, entries, _ };
};

pub const Constant = struct {
    kind: Kind,
    /// `string`: its text; `number`: its JavaScript spelling, which is for a
    /// literal in code. A lowering that writes the number into markup writes
    /// `numberText` of it, never the spelling.
    text: Strings.Index,
    bool: bool,

    pub const Kind = enum(u8) { none, string, number, bool, _ };
};

/// 1.46: the text of a `number` constant's value, from its spelling
/// (`Constant.text`), allocated in `a`. It is what `"" + n` gives in
/// JavaScript for the number the spelling names (ECMAScript's
/// `Number::toString`), and so the text a dynamic `Int` or `Float` attribute
/// with that value shows (`backend.md` §15.3). A lowering writes it where it
/// writes a number constant into markup: `tabindex={0x10}` is
/// `tabindex="16"`, `{1.50}` is `1.5`, `{1e21}` is `1e+21` and `{-0}` is `0`
/// (`language.md` §11.5).
///
/// `spelling` is a beni number literal (`language.md` §2.5), with a `-` in
/// front when the hole negates it: decimal digits with an optional fraction
/// and exponent, or `0x` and hexadecimal digits. The value is the double
/// nearest to the literal, ties to even, for a literal of any length — what
/// JavaScript reads from the same spelling. (ECMAScript lets an engine round
/// a decimal literal of more than 20 significant digits at the 20th. V8,
/// JavaScriptCore and SpiderMonkey read the whole literal, as this does:
/// `9007199254740993.00000000001` is `9007199254740994`, and a cut at the
/// 20th digit gives `9007199254740992`.)
pub fn numberText(a: std.mem.Allocator, spelling: []const u8) std.mem.Allocator.Error![]const u8 {
    const negative = spelling.len != 0 and spelling[0] == '-';
    const x = literalValue(spelling[@intFromBool(negative)..]);
    // Zero has no sign in text: `"" + -0` is `0`.
    if (x == 0) return a.dupe(u8, "0");
    if (std.math.isInf(x)) return a.dupe(u8, if (negative) "-Infinity" else "Infinity");
    // The shortest digits that read back as `x`, as `d[.ddd]e[-]N`.
    var buf: [std.fmt.float.min_buffer_size]u8 = undefined;
    const shortest = std.fmt.float.render(&buf, x, .{ .mode = .scientific }) catch unreachable;
    const e = std.mem.indexOfScalar(u8, shortest, 'e').?;
    var digits_buf: [std.fmt.float.min_buffer_size]u8 = undefined;
    digits_buf[0] = shortest[0];
    const fraction = if (e > 1) shortest[2..e] else "";
    @memcpy(digits_buf[1..][0..fraction.len], fraction);
    const digits = digits_buf[0 .. 1 + fraction.len];
    // `x` is `0.digits` × 10^`n`: `Number::toString`'s `n`, and its `k` is
    // `digits.len`.
    const n = (std.fmt.parseInt(i32, shortest[e + 1 ..], 10) catch unreachable) + 1;
    const k: i32 = @intCast(digits.len);
    var out: std.ArrayList(u8) = .empty;
    if (negative) try out.append(a, '-');
    if (k <= n and n <= 21) {
        try out.appendSlice(a, digits);
        for (0..@intCast(n - k)) |_| try out.append(a, '0');
    } else if (0 < n and n <= 21) {
        try out.appendSlice(a, digits[0..@intCast(n)]);
        try out.append(a, '.');
        try out.appendSlice(a, digits[@intCast(n)..]);
    } else if (-6 < n and n <= 0) {
        try out.appendSlice(a, "0.");
        for (0..@intCast(-n)) |_| try out.append(a, '0');
        try out.appendSlice(a, digits);
    } else {
        try out.append(a, digits[0]);
        if (k > 1) {
            try out.append(a, '.');
            try out.appendSlice(a, digits[1..]);
        }
        try out.print(a, "e{c}{d}", .{ @as(u8, if (n < 1) '-' else '+'), @abs(n - 1) });
    }
    return out.items;
}

/// The double a beni number literal names, with no sign.
fn literalValue(literal: []const u8) f64 {
    if (literal.len > 2 and literal[0] == '0' and literal[1] == 'x') return hexValue(literal[2..]);
    return std.fmt.parseFloat(f64, literal) catch unreachable;
}

/// The double nearest to a hexadecimal integer of any length, ties to even.
/// The first 128 bits are exact, and every later digit counts only as
/// "there is more": one low bit, which is far below the 53 bits a double
/// keeps, so it decides a tie and nothing else.
fn hexValue(digits: []const u8) f64 {
    var top: u128 = 0;
    var later: i32 = 0;
    var more = false;
    for (digits) |c| {
        const d = std.fmt.charToDigit(c, 16) catch unreachable;
        if (top >> 124 == 0) {
            top = top << 4 | d;
        } else {
            later +|= 1;
            more = more or d != 0;
        }
    }
    if (more) top |= 1;
    return std.math.ldexp(@as(f64, @floatFromInt(top)), 4 *| later);
}

/// One entry of a class or style list written in place; its value is a
/// constant or dynamic.
pub const Entry = struct { name: Strings.Index, value: ItemValue };

pub const Prop = struct { field: Strings.Index, value: Value.Index };

/// An opaque handle: the compiler maps it to what computes it.
pub const Value = struct {
    pub const Index = enum(u32) { _ };
    pub const Range = struct {
        start: u32,
        len: u32,

        pub fn at(r: Value.Range, i: u32) Value.Index {
            std.debug.assert(i < r.len);
            return @fromBackingInt(@intCast(r.start + i));
        }
    };
};

pub const Range = struct { start: u32, len: u32 };

/// 1.50: what a value's expression holds, as far as a lowering's choice of
/// what to keep cares (`Tree.valueShape`, `boundary.md` §9.4.8).
pub const ValueShape = packed struct(u8) {
    /// An `if` or a `case` anywhere in it.
    branch: bool = false,
    /// A lambda anywhere in it.
    lambda: bool = false,
    /// A hole's helper call (`Hole.call`) of a top-level function of the
    /// root's own module, whose markup a lowering may write in place.
    own_call: bool = false,
    _: u5 = 0,
};

pub const Strings = struct {
    bytes: []const u8,
    spans: []const Span,

    pub const Index = enum(u32) { _ };
    pub const Span = struct { start: u32, len: u32 };

    pub fn get(s: *const Strings, i: Index) []const u8 {
        const span = s.spans[@backingInt(i)];
        return s.bytes[span.start..][0..span.len];
    }
};

/// Only the rows this module's nodes name, re-indexed densely.
pub const Vocabulary = struct {
    elements: []const ElementFacts,
    attributes: []const AttributeFacts,
    events: []const EventFacts,
};

pub const ElementRow = enum(u32) { none = std.math.maxInt(u32), _ };
pub const AttributeRow = enum(u32) { none = std.math.maxInt(u32), _ };
pub const EventRow = enum(u32) { none = std.math.maxInt(u32), _ };

pub const ElementFacts = struct {
    name: Strings.Index,
    void: bool,
    namespace: Namespace,

    pub const Namespace = enum(u8) { html, svg, mathml, _ };
};

pub const AttributeFacts = struct {
    name: Strings.Index,
    /// `property`: the JavaScript name (the attribute's own when unnamed).
    property: ?Strings.Index,
    stateful: bool,
    url: bool,
    raw: bool,
    classes: bool,
    styles: bool,
};

pub const EventFacts = struct {
    name: Strings.Index,
    dom_name: Strings.Index,
    delegated: bool,
    prevent_default: bool,
    stop_propagation: bool,
    has_extractor: bool,
};

// ---- The builder surface (§9.4.3) -------------------------------------------

/// A name the lowering was given or made.
pub const Name = enum(u32) { _ };
/// A JavaScript expression.
pub const Expr = enum(u32) { _ };
/// An appendable list of JavaScript statements.
pub const Block = enum(u32) { _ };

/// The build's options, read-only.
pub const Build = struct {
    /// `--release`.
    release: bool,
    /// `--library`: no entry file, so no program start (§9.4.5).
    library: bool,
    /// 1.7: `--fuzz`, a hidden test-only flag (`browser-direct.md` §8.3):
    /// a program lowering makes each mounted program's messages reachable
    /// as values from outside the page, for differential fuzzing.
    fuzz: bool = false,
    /// 1.20 (`prerender.md` §4–§5): which tree of a prerendering build this
    /// is. `none`: a build that does not prerender, written as before.
    /// `tree`: the prerender tree, which the build runs to get the page: a
    /// program lowering returns, in place of the mount, the program's
    /// render function, which takes the route and gives the unit's HTML.
    /// `client`: the tree the browser loads, whose page holds the
    /// prerendered unit.
    prerender: Prerender = .none,
    /// 1.22 (`prerender.md` §7.3): in a prerendering build, the project's
    /// `"build"."origin"` with its base after it, the base's last `/` left
    /// out — `https://example.com/app` — which a route is written after to
    /// make its `Url`. Empty in a build that does not prerender, and in one
    /// whose project names no origin, which a `Named.routed` program is
    /// refused for.
    address: []const u8 = "",
    /// 1.24 (`boundary.md` §9.4.7): the project's `"trustedTypes": true` —
    /// the page is served under Trusted Types, so the lowering writes no
    /// HTML-parsing sink.
    trusted_types: bool = false,

    pub const Prerender = enum(u8) { none, tree, client, _ };
};

/// Everything a lowering may do, and there is nothing else.
pub const Context = struct {
    build: Build,
    js: Js,
    /// Working memory for the lowering, freed when the module's lowering
    /// ends: nothing allocated here outlives it.
    arena: std.mem.Allocator,
    impl: *anyopaque,
    vtable: *const VTable,

    /// The markup node every following JavaScript node is positioned at.
    pub fn at(cx: *Context, node: Node.Index) void {
        cx.vtable.at(cx.impl, node);
    }

    /// A local name, `$<hint>$<n>`, unique in the top-level declaration
    /// being lowered (`backend.md` §4). A hint that would print as a
    /// positional name — `m`, `in`, `l` and digits — is refused.
    pub fn fresh(cx: *Context, hint: []const u8) Error!Name {
        return cx.vtable.fresh(cx.impl, hint);
    }

    /// A module-level `const` whose initialiser must be pure, emitted after
    /// the module's imports in hoist order.
    pub fn hoist(cx: *Context, hint: []const u8, init: Expr) Error!Name {
        return cx.vtable.hoist(cx.impl, hint, init);
    }

    /// A module-level function declaration, hoisted likewise.
    pub fn hoistFunction(cx: *Context, hint: []const u8, params: []const Name, body: Block) Error!Name {
        return cx.vtable.hoist_function(cx.impl, hint, params, body);
    }

    /// The name the module's first hoist under `hint` was given — what `module`
    /// hoisted, read back in `root` — or null. A lowering keeps no state of
    /// its own between calls (§9.6), so this is how a root finds it.
    pub fn hoisted(cx: *Context, hint: []const u8) ?Name {
        return cx.vtable.hoisted(cx.impl, hint);
    }

    /// The import of one of the lowering's declared runtime exports.
    pub fn runtime(cx: *Context, name: []const u8) Error!Name {
        return cx.vtable.runtime(cx.impl, name);
    }

    /// What value `v` is bound to: in `root`, a value of that root; inside
    /// a function a row was placed in, a value of that row's root.
    pub fn value(cx: *Context, v: Value.Index) Error!Expr {
        return cx.vtable.value(cx.impl, v);
    }

    /// Emit the row's root's values into `block`, with the item, the
    /// position and each capture bound to the names given — or, with no
    /// captures given, read where the function is placed. Returns a
    /// `lambda` row's result and null for a `markup` row.
    pub fn rowValues(cx: *Context, block: Block, row: Row.Index, item: Name, index: ?Name, captures: []const Name) Error!?Expr {
        return cx.vtable.row_values(cx.impl, block, row, item, index, captures);
    }

    /// `rowValues`, with the values named in `apart` — each one `Tree.itemOnly`
    /// — emitted into `apart_block` instead, after the others: a lowering
    /// that runs `apart_block` only when the item changed recomputes nothing
    /// that could not have changed (1.2). A value not item-only stays in
    /// `block`.
    pub fn rowValuesApart(cx: *Context, block: Block, apart_block: Block, row: Row.Index, item: Name, index: ?Name, captures: []const Name, apart: []const Value.Index) Error!?Expr {
        return cx.vtable.row_values_apart(cx.impl, block, apart_block, row, item, index, captures, apart);
    }

    /// 1.5: whether the compiler left root `r`'s values for the lowering
    /// to evaluate (a lowering that sets `Lowering.groups` only): what the
    /// root evaluates to where it stands then reads only `Root.inputs`.
    pub fn grouped(cx: *Context, r: Root.Index) bool {
        return cx.vtable.grouped(cx.impl, r);
    }

    /// 1.5: from here until `unbindInputs`, each of grouped root `r`'s
    /// inputs' locals is read under the name given, one per input.
    pub fn bindInputs(cx: *Context, r: Root.Index, names: []const Name) Error!void {
        return cx.vtable.bind_inputs(cx.impl, r, names);
    }

    /// 1.5: from here until `unbindInputs`, grouped root `r`'s `k`-th
    /// `let` (`Root.lets`) is read under `name`.
    pub fn bindLet(cx: *Context, r: Root.Index, k: u32, name: Name) Error!void {
        return cx.vtable.bind_let(cx.impl, r, k, name);
    }

    /// 1.48: from here until `closeFence`, the code the lowering emits runs in
    /// a function hoisted out of the declaration being lowered (a block
    /// kind's `s`, `browser-inline.md` §8.2), where a temporary the
    /// declaration's code bound before is out of scope. Returns what
    /// `closeFence` restores.
    pub fn openFence(cx: *Context) Fence {
        return cx.vtable.open_fence(cx.impl);
    }

    /// 1.48: ends `openFence`: whether the code emitted since read a
    /// temporary bound before it — a record field read early because the
    /// declaration writes records in place (`ownership-checker.md` §31.6) —
    /// which the hoisted function cannot see. The lowering refuses such code.
    pub fn closeFence(cx: *Context, saved: Fence) bool {
        return cx.vtable.close_fence(cx.impl, saved);
    }

    pub fn unbindInputs(cx: *Context, r: Root.Index) void {
        cx.vtable.unbind_inputs(cx.impl, r);
    }

    /// 1.5: evaluate the values of grouped root `r` named in `values` into
    /// `block`, in the root's order, with its inputs bound.
    pub fn rootValues(cx: *Context, block: Block, r: Root.Index, values: []const Value.Index) Error!void {
        return cx.vtable.root_values(cx.impl, block, r, values);
    }

    /// A call of a beni function value, which takes its arguments directly.
    pub fn call(cx: *Context, callee: Expr, args: []const Expr) Error!Expr {
        return cx.js.call(callee, args);
    }

    /// The component's call: the props record built as a record literal is
    /// (or a record update over the spread), with its evidence. `children`
    /// is the lowering's rendering of `Component.children_nodes`, and must
    /// be given exactly when they are not empty.
    pub fn componentCall(cx: *Context, node: Node.Index, children: ?Expr) Error!Expr {
        return cx.vtable.component_call(cx.impl, node, children);
    }

    /// The event's payload extractor, or null when it has none.
    pub fn extractor(cx: *Context, item: u32) Error!?Expr {
        return cx.vtable.extractor(cx.impl, item);
    }

    /// The payload of a `Just`, or `null` for `Nothing`.
    pub fn maybe(cx: *Context, e: Expr) Error!Expr {
        return cx.vtable.maybe(cx.impl, e);
    }

    /// Whether a `Maybe` is `Just`: what tells `Just ()`, whose payload is
    /// `null`, from `Nothing`.
    pub fn isJust(cx: *Context, e: Expr) Error!Expr {
        return cx.vtable.is_just(cx.impl, e);
    }

    /// Contribute one pair of program start data (§9.4.5).
    pub fn start(cx: *Context, key: []const u8, val: []const u8) Error!void {
        return cx.vtable.start(cx.impl, key, val);
    }

    /// Report `markup_restructured` at the node; the lowering then returns
    /// the error, and the build writes nothing.
    pub fn report(cx: *Context, node: Node.Index, message: []const u8) error{ OutOfMemory, Reported } {
        return cx.vtable.report(cx.impl, node, message);
    }

    /// 1.24: report `trusted_types_sink` at the node — markup that would
    /// reach a Trusted Types sink in a `Build.trusted_types` build; the
    /// lowering then returns the error, and the build writes nothing.
    pub fn reportTrustedTypes(cx: *Context, node: Node.Index, message: []const u8) error{ OutOfMemory, Reported } {
        return cx.vtable.trusted_types_sink(cx.impl, node, message);
    }

    /// 1.6: report `not_implemented` at the node — markup this lowering
    /// does not compile yet; the lowering then returns the error.
    pub fn notImplemented(cx: *Context, node: Node.Index, message: []const u8) error{ OutOfMemory, Reported } {
        return cx.vtable.not_implemented(cx.impl, node, message);
    }

    /// 1.6, inside `Lowering.program` only: emit the evaluation of the
    /// program's `init` into `block`, bound to a name that `--release` keeps
    /// when `init` may have an effect, and return that name. At most once
    /// per program: `init` is evaluated where the lowering places the
    /// block, and nowhere else.
    pub fn programInit(cx: *Context, block: Block) Error!Expr {
        return cx.vtable.program_init(cx.impl, block);
    }

    /// 1.11: init called with explicit arguments, evaluated once.
    pub fn programStart(cx: *Context, block: Block, args: []const Expr) Error!Expr {
        return cx.vtable.program_start(cx.impl, block, args);
    }

    /// 1.47: `view`, the program's `view` applied to the model, a value
    /// (`browser-inline.md` §8.2, amended 2026-12-10).
    pub const ProgramField = enum { subscriptions, onUrlRequest, onUrlChange, title, view };

    /// 1.47: field `name` of record `e`, read as the build names it.
    pub fn programRecordField(cx: *Context, e: Expr, name: []const u8) Error!Expr {
        return cx.vtable.program_record_field(cx.impl, e, name);
    }

    /// 1.47: whether the program's `view`'s body, past its `let`s, is its
    /// model parameter or a path through it: markup held in the model
    /// (`browser-inline.md` §8.2, amended 2026-12-10).
    pub fn programViewModel(cx: *Context) bool {
        return cx.vtable.program_view_model(cx.impl);
    }

    /// 1.11: a field evaluated against the current model.
    pub fn programField(cx: *Context, block: Block, field: ProgramField, model: Expr) Error!Expr {
        return cx.vtable.program_field(cx.impl, block, field, model);
    }

    pub fn programSettles(cx: *Context, key: u32) bool {
        return cx.vtable.program_settles(cx.impl, key);
    }

    /// 1.26: whether key `key`'s writes conflict with what the document's
    /// `title` reads, so that its handler must write the title again. True
    /// when the reads are not known.
    pub fn programRetitles(cx: *Context, key: u32) bool {
        return cx.vtable.program_retitles(cx.impl, key);
    }

    /// 1.6, inside `Lowering.program` only: report `code` at a part of the
    /// program's call; the lowering then returns the error.
    pub fn programReport(cx: *Context, part: Program.Part, code: Program.Code, message: []const u8) error{ OutOfMemory, Reported } {
        return cx.vtable.program_report(cx.impl, part, code, message);
    }

    /// 1.15, inside `Lowering.program` only: report `code` at a site the
    /// pass names (`Program.Key.Lost.site`), in whichever module holds it.
    pub fn programReportAt(cx: *Context, site: u32, code: Program.Code, message: []const u8) error{ OutOfMemory, Reported } {
        return cx.vtable.program_report_at(cx.impl, site, code, message);
    }

    /// 1.7, inside `Lowering.program` only: the program's leaf message
    /// keys (`write-sets.md` §4.4), in the order `beni dump --stage=writes`
    /// prints them — a key's named children before its default one. A
    /// program the write-set pass does not recognise (§1.1) has one key,
    /// `*`. Every message the program can receive is under exactly one.
    pub fn programKeys(cx: *Context) []const Program.Key {
        return cx.vtable.program_keys(cx.impl);
    }

    /// 1.7, inside `Lowering.program` only: what the write-set pass says of
    /// one hole of the program's `view` root.
    pub fn programHole(cx: *Context, hole: Program.HoleRef) Program.HoleFacts {
        return cx.vtable.program_hole(cx.impl, hole);
    }

    /// 1.13: bind a row's parameters and produce its parameterised block.
    pub fn rowTemplate(cx: *Context, into: Block, row_index: Row.Index, item: Name, position: ?Name) Error!Expr {
        return cx.vtable.row_template(cx.impl, into, row_index, item, position);
    }

    /// 1.13: analysis masks for parameterised templates of this program.
    pub fn templatePlan(cx: *Context) Error!Expr {
        return cx.vtable.template_plan(cx.impl);
    }

    /// Source identities of a template group's holes, independent of its call.
    pub fn templateHoles(cx: *Context, holes: []const Program.HoleRef) Error!Expr {
        return cx.vtable.template_holes(cx.impl, holes);
    }

    /// Capture the call's substitution context with the template's inputs.
    pub fn templateCapture(cx: *Context, root_index: Root.Index) Error!Expr {
        return cx.vtable.template_capture(cx.impl, root_index);
    }

    /// Evaluate a producer under the call path, or scope a placement's
    /// entry mask (placement=true) without extending its producer path.
    pub fn templateValue(cx: *Context, site_node: Node.Index, value_: Expr, placement: bool) Error!Expr {
        return cx.vtable.template_value(cx.impl, site_node, value_, placement);
    }

    /// Enter/leave code generation for an outlined parameterised template.
    pub fn templateScope(cx: *Context, active: bool) bool {
        return cx.vtable.template_scope(cx.impl, active);
    }

    /// 1.7, inside `Lowering.program` only: whether key `key`'s write set
    /// conflicts with read set `group` (`write-sets.md` §2.5, with tag
    /// reads): whether that key's handler must call the group.
    pub fn programCalls(cx: *Context, key: u32, group: u32) bool {
        return cx.vtable.program_calls(cx.impl, key, group);
    }

    /// 1.15, inside `Lowering.program` only: the read sets key `key`'s
    /// write set conflicts with, sorted — what `programCalls` answers one
    /// pair at a time, without the groups × keys matrix; null when the pass
    /// does not know the program, and every group is called.
    pub fn programGroupsOf(cx: *Context, key: u32) ?[]const u32 {
        return cx.vtable.program_groups_of(cx.impl, key);
    }

    /// 1.7, inside `Lowering.program` only: the program's `update` as a
    /// function value, evaluated into `block`, when some key's arm calls it
    /// rather than being written in place (an `update` of another module,
    /// or computed); null when every arm is written in place. At most once
    /// per program.
    pub fn programUpdate(cx: *Context, block: Block) Error!?Expr {
        return cx.vtable.program_update(cx.impl, block);
    }

    /// 1.7, inside `Lowering.program` only: key `key`'s arm of `update`
    /// (`browser-direct.md` §4.1, step 1), its statements into `block`,
    /// with the message's payload read from `params` (`Program.Key.params`
    /// of them) and the old model from `model`; returns the new model.
    /// `update` is `programUpdate`'s result.
    pub fn programArm(cx: *Context, key: u32, block: Block, params: []const Name, model: Expr, update: ?Expr) Error!Expr {
        return cx.vtable.program_arm(cx.impl, key, block, params, model, update);
    }

    /// 1.15, inside `Lowering.program` only: key `key`'s arm written from its
    /// leaf fields (`Program.Key.fields` of them) and no message — `update`'s
    /// body in place, a `case` on the message taking the key's branch, a
    /// function of the program's module in place, another module's by its arm
    /// piece (`browser-inline.md` §8.4) — into `block`; returns `update`'s
    /// result, or `Reported` with a limit of the compiler. The result may be
    /// `model`'s own handle, and is only when the arm answers the object `model`
    /// names (a record written in place, `ownership-checker.md` §31.10, or the
    /// model unchanged): storing it back would change nothing. Any other handle
    /// may answer the same object, so it says nothing either way.
    pub fn programArmFields(cx: *Context, key: u32, block: Block, fields: []const Name, model: Expr, update: ?Expr) Error!Expr {
        return cx.vtable.program_arm_fields(cx.impl, key, block, fields, model, update);
    }

    /// 1.7, inside `Lowering.program` only: from here until
    /// `programViewLeave`, the `view` root's inputs are what `view` makes
    /// of `model` — its parameter bound to it, into `block` — so that
    /// `rootValues` and `programMessage` evaluate the root's values against
    /// that model. A new function's scope, as `bindInputs` is.
    pub fn programViewEnter(cx: *Context, block: Block, model: Expr) Error!void {
        return cx.vtable.program_view_enter(cx.impl, block, model);
    }

    pub fn programViewLeave(cx: *Context) void {
        cx.vtable.program_view_leave(cx.impl);
    }

    /// 1.49, inside `Lowering.program` only, for a `view` whose body is an
    /// `if` or a `case` (`Program.view_branch`): one slot declared in
    /// `block` for each of its `let`s that binds a value that may have an
    /// effect — `Debug`'s alone, since the compiler refuses any other — and
    /// whether there is one. From then on `programViewEnter` binds each such
    /// `let` to its slot and computes none of them; the lowering computes
    /// them in one entry of their own, opened with `programViewLetsEnter`,
    /// that runs before every other entry that enters the `view`
    /// (`browser-inline.md` §8.2, amended 2026-12-11).
    pub fn programViewLetSlots(cx: *Context, block: Block) Error!bool {
        return cx.vtable.program_view_let_slots(cx.impl, block);
    }

    /// 1.49: `programViewEnter`, which computes the `let`s
    /// `programViewLetSlots` gave slots, in the order they are written, and
    /// writes each into its slot. Leave with `programViewLeave`.
    pub fn programViewLetsEnter(cx: *Context, block: Block, model: Expr) Error!void {
        return cx.vtable.program_view_lets_enter(cx.impl, block, model);
    }

    /// 1.7, inside `programViewEnter`: an event's handler value `value`,
    /// with the event's `payload` for a payload-form handler, as what it
    /// sends — the key and its handler's arguments when the value is a
    /// constructor (applied) whose key is a handler's, read at the event
    /// (`browser-direct.md` §4.2, Q1), or else the message value.
    pub fn programMessage(cx: *Context, block: Block, handler: Value.Index, payload: ?Expr) Error!Program.Message {
        return cx.vtable.program_message(cx.impl, block, handler, payload);
    }

    /// 1.15, inside `Lowering.piece` only, in `programViewEnter`: an
    /// event's handler value as a constructor of the root's message and its
    /// fields, when it is a constructor that takes the payload (`payload`) or
    /// none; null for any other handler value.
    pub fn pieceEventCtor(cx: *Context, handler: Value.Index, payload: bool) ?PieceEvent {
        return cx.vtable.piece_event_ctor(cx.impl, handler, payload);
    }

    pub const PieceEvent = struct { ctor: Ctor, fields: u32 };

    /// 1.55, inside `Lowering.piece` only: an event's handler value as a
    /// constructor of the root's message and its fields, when it is a
    /// constructor applied to all of them (`Go 1`); null for any other
    /// handler value.
    pub fn pieceEventCall(cx: *Context, handler: Value.Index) ?PieceEvent {
        return cx.vtable.piece_event_call(cx.impl, handler);
    }

    /// 1.55, in `pieceViewEnter`: the fields `pieceEventCall` counted,
    /// evaluated into `block` in the order they are written.
    pub fn pieceEventArgs(cx: *Context, block: Block, handler: Value.Index) Error!PieceArgs {
        return cx.vtable.piece_event_args(cx.impl, block, handler);
    }

    /// `constant`: each field is a literal or a constructor of no fields,
    /// so when it is evaluated cannot be seen.
    pub const PieceArgs = struct { args: []const Expr, constant: bool };

    /// 1.17, inside `Lowering.program` only: the program's table — per row,
    /// its number of buckets; empty when no root has a bucket.
    pub fn programRows(cx: *Context) []const u32 {
        return cx.vtable.program_rows(cx.impl);
    }

    /// 1.17: the row of the program's own `view` (`node` null), or of the
    /// root another module writes as pieces at hole `node`; null when it has
    /// no bucket.
    pub fn programRootRow(cx: *Context, node: ?Node.Index) ?u32 {
        return cx.vtable.program_root_row(cx.impl, node);
    }

    /// 1.17: some root reaches the model through the program's cell, so the
    /// program holds its model in one (`Program.RootArg.cell`).
    pub fn programModelCell(cx: *Context) bool {
        return cx.vtable.program_model_cell(cx.impl);
    }

    /// 1.18: no key of the program gives its model another object — every
    /// arm writes it in place or leaves it — so a handler need not store the
    /// arm's model back (`browser-inline.md` §8.4, amended 2026-10-23).
    pub fn programModelKept(cx: *Context) bool {
        return cx.vtable.program_model_kept(cx.impl);
    }

    /// 1.17, inside `Lowering.program` or `Lowering.piece`: the buckets read
    /// set `group` (`HoleFacts.group`) selects, sorted by row and bucket.
    pub fn groupBuckets(cx: *Context, group: u32) []const Program.BucketRef {
        return cx.vtable.group_buckets(cx.impl, group);
    }

    /// 1.17: the buckets key `key`'s writes conflict with, sorted.
    pub fn keyBuckets(cx: *Context, key: u32) []const Program.BucketRef {
        return cx.vtable.key_buckets(cx.impl, key);
    }

    /// 1.17, inside `Lowering.program`, in `programViewEnter`: what the
    /// program hands the root another module writes as pieces at hole
    /// `node`, one value per argument of its function, evaluated into
    /// `block`: the argument for `held` and `constant`, its holder for
    /// `through`, and `cell` for `cell`. The model is `model`, or the one
    /// slot of `cell` when the program holds it in one.
    pub fn programRootArgs(cx: *Context, block: Block, node: Node.Index, model: Name, cell: ?Name) Error![]const Expr {
        return cx.vtable.program_root_args(cx.impl, block, node, model, cell);
    }

    /// 1.17, inside `Lowering.piece` only: the root's row (null: none) and
    /// how it reaches each argument of its function.
    pub fn pieceRoot(cx: *Context) PieceRoot {
        return cx.vtable.piece_root(cx.impl);
    }

    pub const PieceRoot = struct {
        row: ?u32,
        args: []const Program.RootArg,
        /// The keys whose handlers the root writes itself (§8.4, amended
        /// 2026-10-22: a key whose forwarding arms are proved pure), each by
        /// the constructor of the root's message its events send.
        moved: []const MovedKey = &.{},
    };

    pub const MovedKey = struct { key: u32, ctor: Ctor };

    /// 1.17, inside `Lowering.piece` only: moved key `key`'s arm, written
    /// into `block` as the call of its arm piece with the key's fields and
    /// the root's slice, `slice`, which it writes in place.
    pub fn pieceArm(cx: *Context, block: Block, key: u32, fields: []const Name, slice: Expr) Error!void {
        return cx.vtable.piece_arm(cx.impl, block, key, fields, slice);
    }

    /// 1.17, inside `Lowering.piece` only: argument `k` of the root's
    /// function read from `holder`, what the program handed for it
    /// (`programRootArgs`): itself, or the value below it.
    pub fn pieceRootArg(cx: *Context, k: u32, holder: Expr) Error!Expr {
        return cx.vtable.piece_root_arg(cx.impl, k, holder);
    }

    /// 1.15: how many of root `r`'s values read its `k`-th `let`
    /// (`Root.lets`), the other `let`s aside.
    pub fn rootLetReaders(cx: *Context, r: Root.Index, k: u32) u32 {
        return cx.vtable.root_let_readers(cx.impl, r, k);
    }

    /// 1.15: whether value `v` of root `r` — a hole's, an attribute's, or
    /// another `let`'s — reads the root's `k`-th `let`.
    pub fn valueReadsLet(cx: *Context, r: Root.Index, k: u32, v: Value.Index) bool {
        return cx.vtable.value_reads_let(cx.impl, r, k, v);
    }

    /// 1.15: whether evaluating value `v` cannot fail: it is made only of
    /// literals, locals, field and tuple reads, `if`s and `case`s, string
    /// interpolation and the basic operators (`Operator`) — the values
    /// `--release` writes past a write (`backend.md` §9 item 1, amended
    /// 2026-10-18). Any other call may throw (`Debug.todo`), so a
    /// lowering evaluates it before it writes anything that depends on
    /// the same pass (`browser-inline.md` §8.2).
    pub fn valueSafe(cx: *Context, v: Value.Index) bool {
        return cx.vtable.value_safe(cx.impl, v);
    }

    /// Proven pure and total: safe to evaluate in an unselected eager arm.
    /// Native operators other than writes and unchecked indexed reads, and a
    /// saturated call with no hidden evidence of a declaration the checker
    /// proved total (checker-v2.md §26), over pure-total arguments, are; any
    /// other call, an effect or a partial operation returns false. The walk
    /// is iterative and uncapped.
    pub fn valuePureTotal(cx: *Context, v: Value.Index) bool {
        return cx.vtable.value_pure_total(cx.impl, v);
    }

    /// 1.52: every `let` and statement that the body of row `row` evaluates
    /// before its values is proven pure and total, as `valuePureTotal`
    /// proves a value. Each is evaluated whether or not a value reads it.
    /// A row with none answers true.
    pub fn rowLetsPureTotal(cx: *Context, row: Row.Index) bool {
        return cx.vtable.row_lets_pure_total(cx.impl, row);
    }

    /// 1.15, inside `Lowering.piece` only: a top-level constant of the
    /// module named `<Module>$<base>`, exported, of `value`.
    pub fn pieceExport(cx: *Context, base: []const u8, init: Expr) Error!void {
        return cx.vtable.piece_export(cx.impl, base, init);
    }

    /// 1.15, inside `Lowering.program` only: the facts of the pieces an
    /// `html` hole is written as — a call of another module's root's
    /// function, under maps of constructors — or null when it is not one.
    pub fn programPiece(cx: *Context, node: Node.Index) Error!?*const PieceFacts {
        return cx.vtable.program_piece(cx.impl, node);
    }

    /// 1.15: the piece `base` of hole `node`'s module, imported.
    pub fn programPieceName(cx: *Context, node: Node.Index, base: []const u8) Error!Name {
        return cx.vtable.program_piece_name(cx.impl, node, base);
    }

    /// 1.15, inside `programViewEnter`: the piece call's arguments, those
    /// the root's function is called with, evaluated into `block`.
    pub fn programPieceArgs(cx: *Context, block: Block, node: Node.Index) Error![]const Expr {
        return cx.vtable.program_piece_args(cx.impl, block, node);
    }

    /// 1.15, inside `Lowering.piece` only: how many parameters the root's
    /// function has, each an argument of every binding function.
    pub fn pieceArity(cx: *Context) u32 {
        return cx.vtable.piece_arity(cx.impl);
    }

    /// 1.15, inside `Lowering.piece` only: `programViewEnter` for the
    /// root's function, its parameters bound to `args`. Leave with
    /// `programViewLeave`.
    pub fn pieceViewEnter(cx: *Context, block: Block, args: []const Expr) Error!void {
        return cx.vtable.piece_view_enter(cx.impl, block, args);
    }

    /// 1.15: the key a message of constructor `ctor` reaches through the
    /// maps around hole `node`, each a constructor of one field: one whose
    /// leaf is `ctor`, or (`whole`) a constructor of a map around it, whose
    /// handler takes the message below the leaf (`programPieceMessage`);
    /// null when only a dispatcher could tell: a map is not a constructor of
    /// one field, or a key splits one of `ctor`'s fields.
    pub fn programPieceKey(cx: *Context, node: Node.Index, ctor: Ctor) ?PieceKey {
        return cx.vtable.program_piece_key(cx.impl, node, ctor);
    }

    pub const PieceKey = struct { key: u32, whole: bool };

    /// 1.15: for a `whole` piece key, the message of constructor `ctor`
    /// applied to `fields`, under the maps below the key's leaf.
    pub fn programPieceMessage(cx: *Context, node: Node.Index, ctor: Ctor, key: u32, fields: []const Expr) Error!Expr {
        return cx.vtable.program_piece_message(cx.impl, node, ctor, key, fields);
    }

    /// 1.41, inside `Lowering.program` only: `msg`, a message of the root
    /// another module writes as pieces at hole `node`, as the program's
    /// message: under the constructor of each map around the hole, the
    /// innermost applied first. It is `msg` itself when no map is around the
    /// hole, and null when a map is not a constructor of one field
    /// (`browser-inline.md` §8.4, amended 2026-11-24).
    pub fn programPieceWrap(cx: *Context, node: Node.Index, msg: Expr) Error!?Expr {
        return cx.vtable.program_piece_wrap(cx.impl, node, msg);
    }

    /// 1.55, inside `Lowering.program` only: the program's message that
    /// constructor `ctor` of the root at hole `node` makes of `fields`,
    /// under every map around the hole; null when a map is not a constructor
    /// of one field.
    pub fn programPieceWhole(cx: *Context, node: Node.Index, ctor: Ctor, fields: []const Expr) Error!?Expr {
        return cx.vtable.program_piece_whole(cx.impl, node, ctor, fields);
    }

    /// 1.55: whether a message of the root at hole `node` — one of
    /// constructor `ctor`, when it is given — may be of key `key`: no step
    /// of the key names another constructor than the maps around the hole
    /// apply. True when it cannot tell.
    pub fn programPieceReaches(cx: *Context, node: Node.Index, ctor: ?Ctor, key: u32) bool {
        return cx.vtable.program_piece_reaches(cx.impl, node, ctor, key);
    }

    /// Version 1.15: `programMessage`, but a key is handed its leaf
    /// constructor's fields (`Program.Key.fields` of them) where a
    /// message of nested constructors reaches it — `CounterMsg Counter.Inc`
    /// gives the `Inc` key no arguments — rather than the message whole.
    pub fn programMessageFields(cx: *Context, block: Block, handler: Value.Index, payload: ?Expr) Error!Program.Message {
        return cx.vtable.program_message_fields(cx.impl, block, handler, payload);
    }

    /// 1.7, inside `Lowering.program` only: the dispatcher's body
    /// (`browser-direct.md` §4.4) into `block` — the message `msg`'s tags
    /// read along the key tree, and `handlers[k]` called with key `k`'s
    /// payload read from it. A message under no key is impossible
    /// (`write-sets.md` §4.4), so the last key is the fallback.
    pub fn programDispatch(cx: *Context, block: Block, msg: Expr, handlers: []const Name) Error!void {
        const all = try cx.arena.alloc(?Name, handlers.len);
        for (all, handlers) |*o, h| o.* = h;
        return cx.programDispatchSome(block, msg, all);
    }

    /// 1.55: `programDispatch` for a message that is never of a key whose
    /// handler is null: that key is neither tested nor called, and the last
    /// key with a handler is the fallback.
    pub fn programDispatchSome(cx: *Context, block: Block, msg: Expr, handlers: []const ?Name) Error!void {
        return cx.vtable.program_dispatch(cx.impl, block, msg, handlers);
    }

    /// 1.7: whether evaluating value `v` may call `Debug` — directly or
    /// through any function it calls, transitively. A value the
    /// development verify mode would print again by evaluating it twice
    /// (`browser-direct.md` §8.3).
    pub fn reachesDebug(cx: *Context, v: Value.Index) bool {
        return cx.vtable.reaches_debug(cx.impl, v);
    }

    /// 1.8, inside `Lowering.program` only: what the write-set pass says
    /// of a `For` node of the program's `view`.
    pub fn programList(cx: *Context, node: Node.Index) Program.ListFacts {
        return cx.vtable.program_list(cx.impl, node);
    }

    /// 1.8, inside `Lowering.program` only: what key `key`'s write set
    /// does to the rows of `For` node `node` (`browser-direct.md` §6.2):
    /// its shape edits and its row visits, each under the enclosing `For`s'
    /// rows it is in. Empty: the key changes nothing the list shows.
    pub fn programEdits(cx: *Context, key: u32, node: Node.Index) []const Program.Edit {
        return cx.vtable.program_edits(cx.impl, key, node);
    }

    /// 1.8, inside `Lowering.program` only: index symbol `index` of key
    /// `key`'s edits, evaluated into `block` from the handler's `params`
    /// and the old model `model` (the arm has not replaced it); null when the handler
    /// cannot evaluate it.
    pub fn programIndex(cx: *Context, key: u32, block: Block, params: []const Name, model: Expr, index: Program.Index) Error!?Expr {
        return cx.vtable.program_index(cx.impl, key, block, params, model, index);
    }

    /// 1.8: `rowValues` for the values named in `values` only — each a value
    /// of the row's root — with the item and position bound and the row's
    /// `let`s evaluated, in the root's order; none binds the item alone.
    pub fn rowValuesOf(cx: *Context, block: Block, row: Row.Index, item: Name, index: ?Name, values: []const Value.Index) Error!void {
        return cx.vtable.row_values_of(cx.impl, block, row, item, index, values);
    }

    /// 1.8, inside `Lowering.program` only: the text the template holds for
    /// row `row` of a `For` K3 bakes, in the place of a hole of its row,
    /// verbatim; null when that hole is not baked.
    pub fn programRowBake(cx: *Context, hole: Program.HoleRef, row: u32) ?[]const u8 {
        return cx.vtable.program_row_bake(cx.impl, hole, row);
    }

    /// 1.9, inside `Lowering.program` only: what an `html` hole or a
    /// component node of markup the program writes calls, when the
    /// lowering may write it in place (`Program.Callee`); null when the
    /// node is not a call. 1.39: also of a `For` or a `Show` whose row
    /// function is a named function: the call of it with the item, which
    /// `programInlineEnter` enters adding no step to the call path.
    pub fn programCallee(cx: *Context, node: Node.Index) ?Program.Callee {
        return cx.vtable.program_callee(cx.impl, node);
    }

    /// 1.9: the call's arguments (a component's props as one record),
    /// evaluated into `block` in the current context. A hole's call's
    /// arguments are values of the enclosing root (`Hole.call.args`) the
    /// lowering evaluates first; any other call's are evaluated here.
    pub fn programInlineArgs(cx: *Context, block: Block, node: Node.Index) Error![]const Expr {
        return cx.vtable.program_inline_args(cx.impl, block, node);
    }

    /// 1.9: enter the call at `node` (`programCallee`): its markup root's
    /// values are then evaluated with its parameters bound to `args`, in
    /// the callee's declaration — or, with `args` null, nothing is bound and
    /// only the facts below change. With `made`, the callee's `let`s that
    /// its markup does not read are evaluated into `block` first. While
    /// entered, `programHole`, `programList`, `programEdits` and
    /// `programRowBake` answer for this call's copy of the callee's holes,
    /// and `programMessage` reads a handler value through to the argument
    /// a parameter is bound to, composed under the call's maps.
    pub fn programInlineEnter(cx: *Context, block: ?Block, node: Node.Index, args: ?[]const Expr, made: bool) Error!void {
        return cx.vtable.program_inline_enter(cx.impl, block, node, args, made);
    }

    pub fn programInlineLeave(cx: *Context) void {
        cx.vtable.program_inline_leave(cx.impl);
    }

    /// 1.10: when an `html` hole's value is an `if` or a `case` — its
    /// `let`s peeled — which `browser-direct.md`'s S4 amendment compiles as
    /// a branch (item 3) rather than as markup on the value path (item 1),
    /// its arms; null otherwise. 1.38: also of a `For` whose row lambda's
    /// body is one, chosen where the row's parameters are bound.
    pub fn programBranch(cx: *Context, node: Node.Index) ?Program.Branch {
        return cx.vtable.program_branch(cx.impl, node);
    }

    /// 1.10: the number of the arm branch `node`'s value takes, its
    /// scrutinee and the `let`s around it evaluated into `block` where the
    /// hole's root's values may be (the arms' own `let`s are not).
    pub fn programBranchArm(cx: *Context, block: Block, node: Node.Index) Error!Expr {
        return cx.vtable.program_branch_arm(cx.impl, block, node);
    }

    /// 1.10: enter arm `k` of branch `node`, where its value takes that
    /// arm: the facts (`programHole`, `programList`, `programEdits`) then
    /// answer for the arm's holes, on the call path the pass walked them
    /// by, and — with a block — the arm's values may be evaluated: the
    /// hole's value is evaluated into `block` again, its scrutinee and the
    /// decision up to the arm, and binds the inputs of the arm's markup
    /// root (`Arm.What.markup`) or the parameters of its callee
    /// (`Arm.What.call`), as `programInlineEnter` does. With `made`, the
    /// arm's `let`s its result does not need are evaluated too. Returns
    /// what binds them — an array, the inputs' values or the call's
    /// arguments — which a lowering may keep and hand back as `held`: when
    /// `held` is not `null` at run time, it binds them instead, and the
    /// hole's value is not evaluated (an arm torn down, whose variables
    /// its value no longer gives). Null without a block. Leave with
    /// `programInlineLeave`.
    pub fn programBranchEnter(cx: *Context, block: ?Block, node: Node.Index, k: u32, made: bool, held: ?Expr) Error!?Expr {
        return cx.vtable.program_branch_enter(cx.impl, block, node, k, made, held);
    }

    /// 1.10: arm `k`'s result of branch `node`, where its value takes that
    /// arm, evaluated into `block` as a markup value.
    pub fn programBranchValue(cx: *Context, block: Block, node: Node.Index, k: u32) Error!Expr {
        return cx.vtable.program_branch_value(cx.impl, block, node, k);
    }

    /// 1.10 (S4's review): branch `node`'s value evaluated once into
    /// `block` — its scrutinee, the decision and the taken arm's `let`s but
    /// its statements — as an array `[j, …]`: the number of the arm taken,
    /// then what binds that arm's values (its markup root's inputs, or its
    /// call's arguments), or, for an arm that is a value (`Arm.What.value`),
    /// that markup value. A lowering keeps it, so that nothing of the
    /// hole's value runs twice for one choice.
    pub fn programBranchChoose(cx: *Context, block: Block, node: Node.Index) Error!Expr {
        return cx.vtable.program_branch_choose(cx.impl, block, node);
    }

    /// 1.40: `programBranchChoose`, and the taken arm's `let`s that are
    /// statements run where they are written among its other `let`s, so a
    /// `let` both read is evaluated once (`browser-inline.md` §8.2, amended
    /// 2026-11-24, *An arm's statements*).
    pub fn programBranchChooseAll(cx: *Context, block: Block, node: Node.Index) Error!Expr {
        return cx.vtable.program_branch_choose_all(cx.impl, block, node);
    }

    /// 1.10 (S4's review): arm `k` of branch `node` entered as
    /// `programBranchEnter` enters it, its values' locals bound from `from`
    /// — what `programBranchChoose` returned when it took arm `k` — with
    /// nothing evaluated again; with `made`, a call arm's callee's `let`s
    /// its markup does not read run too. Leave with `programInlineLeave`.
    pub fn programBranchBind(cx: *Context, block: Block, node: Node.Index, k: u32, from: Expr, made: bool) Error!void {
        return cx.vtable.program_branch_bind(cx.impl, block, node, k, from, made);
    }

    /// 1.10 (S4's review): arm `k`'s `let`s that are statements, where its
    /// markup is made (§8.4): the hole's value is evaluated again for them,
    /// arm `k`'s other `let`s left out but those a statement reads. Nothing
    /// runs when the value takes another arm.
    pub fn programBranchStatements(cx: *Context, block: Block, node: Node.Index, k: u32) Error!void {
        return cx.vtable.program_branch_statements(cx.impl, block, node, k);
    }

    /// 1.10: the markup root a `Show`'s fallback is — since 1.37 a `For`'s
    /// too (`browser-inline.md` §9, amended 2026-11-24) — when it is markup
    /// written there whose values can be evaluated apart; null otherwise.
    pub fn programShowFallback(cx: *Context, node: Node.Index) ?Root.Index {
        return cx.vtable.program_show_fallback(cx.impl, node);
    }

    /// 1.36: whether a `Show`'s fallback (1.37: or a `For`'s) is a call of
    /// the markup primitive
    /// `text` (`Html.text e`, `language.md` §11.13), whose argument
    /// `programShowFallbackText` evaluates.
    pub fn programShowFallbackIsText(cx: *Context, node: Node.Index) bool {
        return cx.vtable.program_show_fallback_is_text(cx.impl, node);
    }

    /// 1.36: whether evaluating a `Show`'s `when`, or its key function, may
    /// have an effect: what `Program.Branch.selector_effect` says of a
    /// branch's choice of arm.
    pub fn programShowEffect(cx: *Context, node: Node.Index) bool {
        return cx.vtable.program_show_effect(cx.impl, node);
    }

    /// 1.47: whether value `v` of root `r` is a read of a parameter of the
    /// declaration `r` is in, or a field path through one, with no call: in
    /// a program's `view` root, a read of its model (`browser-inline.md`
    /// §8.2, amended 2026-12-10).
    pub fn programModelValue(cx: *Context, r: Root.Index, v: Value.Index) bool {
        return cx.vtable.program_model_value(cx.impl, r, v);
    }

    /// 1.36: the argument `e` of a `Show`'s fallback (1.37: or a `For`'s)
    /// `Html.text e`
    /// (`programShowFallbackIsText`), evaluated into `block` where the
    /// `Show`'s root's values may be: the text the fallback shows. The
    /// fallback's own value is never evaluated, so no markup value is made.
    pub fn programShowFallbackText(cx: *Context, block: Block, node: Node.Index) Error!Expr {
        return cx.vtable.program_show_fallback_text(cx.impl, block, node);
    }

    /// 1.10: the inputs of root `r`, markup nested in a value of the root
    /// whose values are being evaluated (`programShowFallback`'s), read
    /// under the names their locals have there. Leave with
    /// `programInlineLeave`.
    pub fn programNestedEnter(cx: *Context, r: Root.Index) Error!void {
        return cx.vtable.program_nested_enter(cx.impl, r);
    }

    /// 1.15: enter arm `k` of branch `node`, an `Arm.eager` one, with
    /// nothing of the hole's value evaluated: its markup root's inputs are
    /// read under the names their locals have where the hole's root's
    /// values are, and the facts (`programHole`) answer on the arm's call
    /// path, as `programBranchEnter` does. Leave with `programInlineLeave`.
    pub fn programBranchEager(cx: *Context, node: Node.Index, k: u32) Error!void {
        return cx.vtable.program_branch_eager(cx.impl, node, k);
    }

    /// 1.10, inside `programViewEnter` of a `view` with `view_lets`: the
    /// `let`s of its body nothing reads — statements, `_ =` — evaluated
    /// into `block`, where the page is made (§8.4); whether it has any.
    pub fn programViewStatements(cx: *Context, block: Block) Error!bool {
        return cx.vtable.program_view_statements(cx.impl, block);
    }

    /// 1.51: `programViewEnter`, which also evaluates the `view`'s
    /// statements, each among the `let`s in the order they are written, so
    /// a statement reads every `let` as of its own line — not after a later
    /// `let` that may write a value it reads in place (`browser-inline.md`
    /// §8.2, amended 2026-12-25). What one entry of the statements alone
    /// opens; leave with `programViewLeave`.
    pub fn programViewStatementsEnter(cx: *Context, block: Block, model: Expr) Error!void {
        return cx.vtable.program_view_statements_enter(cx.impl, block, model);
    }

    /// 1.10, inside `Lowering.program` only: the read set of root `r`'s
    /// `k`-th `let` (`Root.lets`) on the current call path, as a hole's
    /// (`HoleFacts.group`, `programCalls`): what a derived value is
    /// computed again for (`browser-direct.md` §5.4).
    pub fn programLet(cx: *Context, r: Root.Index, k: u32) Program.HoleFacts {
        return cx.vtable.program_let(cx.impl, r, k);
    }

    /// 1.30, inside `Lowering.program` only, for a `view` with `view_lets`:
    /// the read set of each of its body's statements (`_ = e`, a `⊤` line),
    /// as a group (`programHole`'s), in source order; null when the
    /// write-set pass did not record one of them (`browser-inline.md` §8.2,
    /// amended 2026-11-23).
    pub fn programViewStatementGroups(cx: *Context) ?[]const u32 {
        return cx.vtable.program_view_statement_groups(cx.impl);
    }

    /// 1.40: the read set of each statement of every arm of branch `node`
    /// (an arm's `let`s no hole reads), as a group, on the current call
    /// path; null when the write-set pass did not record one of them
    /// (`browser-inline.md` §8.2, amended 2026-11-24, *An arm's
    /// statements*).
    pub fn programBranchStatementGroups(cx: *Context, node: Node.Index) ?[]const u32 {
        return cx.vtable.program_branch_statement_groups(cx.impl, node);
    }

    /// 1.14 (`Lowering.effects`): what the program's subscription set is
    /// (`browser-inline.md` §3).
    pub fn programSubscriptions(cx: *Context) Program.Subscriptions {
        return cx.vtable.program_subscriptions(cx.impl);
    }

    /// 1.14: declaration `i`'s start applied to `send`, evaluated into
    /// `block`, returning what removes its listener; or `Reported` — a limit
    /// of the compiler, reported at the program's call — when the start is
    /// code this module cannot write (`browser-inline.md` §5, class 4).
    pub fn programSubscriptionStart(cx: *Context, block: Block, i: u32, send: Expr) Error!Expr {
        return cx.vtable.program_subscription_start(cx.impl, block, i, send);
    }

    /// 1.21: the message declaration `i`'s tagger makes of `payload`, for a
    /// declaration whose value reaches its key through the program's
    /// dispatcher (`Program.Subscription.message`) or, since 1.25, whose
    /// key's handler takes the message whole (`Program.Subscription.whole`).
    pub fn programSubscriptionMessage(cx: *Context, i: u32, payload: Expr) Error!Expr {
        return cx.vtable.program_subscription_message(cx.impl, i, payload);
    }

    /// 1.14: what key `key`'s command is, or `init`'s for null
    /// (`browser-inline.md` §4).
    pub fn programCommand(cx: *Context, key: ?u32) Program.Command {
        return cx.vtable.program_command(cx.impl, key);
    }

    /// 1.20 (`prerender.md` §3.1), inside `Lowering.program` only: refuse
    /// `part` — `init` or `view` — when the checker's inferred rung says it
    /// may have an effect other than `Debug`'s. The compiler reports
    /// `prerender_impure` at the call that makes it so, and the lowering
    /// returns the error; a part that is pure returns.
    pub fn programPure(cx: *Context, part: Program.Part) error{ OutOfMemory, Reported }!void {
        return cx.vtable.program_pure(cx.impl, part);
    }

    /// 1.23 (`prerender.md` §8.4), inside `Lowering.program` of a
    /// `Program.data` program only: the schema the `prerender_data`
    /// placement is handed, evaluated into `block`. At most once per
    /// program site.
    pub fn programDataSchema(cx: *Context, block: Block) Error!Expr {
        return cx.vtable.program_data_schema(cx.impl, block);
    }

    /// 1.23, inside `Lowering.program` of a `Program.data` program only:
    /// bind the `prerender_data` placement's lambda parameter to `bound` in
    /// `block`, before `programInit` or `programStart` evaluates `init`,
    /// which may read it.
    pub fn programDataBind(cx: *Context, block: Block, bound: Expr) Error!void {
        return cx.vtable.program_data_bind(cx.impl, block, bound);
    }
};

/// `JsIr` restricted to what a template needs. Assignment is a statement,
/// never an expression; there are no loops, no `switch`, no `throw`, no
/// spread, no import or export, and no name the lowering was not given.
pub const Js = struct {
    impl: *anyopaque,
    vtable: *const VTable,

    pub fn string(js: Js, bytes: []const u8) Error!Expr {
        return js.vtable.literal(js.impl, .string, bytes);
    }

    /// A number literal, spelled as JavaScript spells it.
    pub fn number(js: Js, spelling: []const u8) Error!Expr {
        return js.vtable.literal(js.impl, .number, spelling);
    }

    pub fn literal(js: Js, which: Literal) Error!Expr {
        return js.vtable.literal(js.impl, which, "");
    }

    /// `` `a${b}c` ``.
    pub fn template(js: Js, parts: []const TemplatePart) Error!Expr {
        return js.vtable.template(js.impl, parts);
    }

    pub fn name(js: Js, n: Name) Error!Expr {
        return js.vtable.name(js.impl, n);
    }

    pub fn call(js: Js, callee: Expr, args: []const Expr) Error!Expr {
        return js.vtable.call(js.impl, callee, args);
    }

    /// `object.field`, the field a constant name.
    pub fn member(js: Js, target: Expr, field: []const u8) Error!Expr {
        return js.vtable.member(js.impl, target, field);
    }

    /// `object[index]`.
    pub fn index(js: Js, target: Expr, at: Expr) Error!Expr {
        return js.vtable.index(js.impl, target, at);
    }

    pub fn object(js: Js, properties: []const Property) Error!Expr {
        return js.vtable.object(js.impl, properties);
    }

    pub fn array(js: Js, elements: []const Expr) Error!Expr {
        return js.vtable.array(js.impl, elements);
    }

    pub fn arrow(js: Js, params: []const Name, body: Block) Error!Expr {
        return js.vtable.arrow(js.impl, params, body);
    }

    /// `test ? consequent : alternate`.
    pub fn cond(js: Js, test_: Expr, consequent: Expr, alternate: Expr) Error!Expr {
        return js.vtable.cond(js.impl, test_, consequent, alternate);
    }

    pub fn binary(js: Js, op: BinaryOp, left: Expr, right: Expr) Error!Expr {
        return js.vtable.binary(js.impl, op, left, right);
    }

    pub fn unary(js: Js, op: UnaryOp, operand: Expr) Error!Expr {
        return js.vtable.unary(js.impl, op, operand);
    }

    pub fn block(js: Js) Error!Block {
        return js.vtable.block(js.impl);
    }

    /// `const name = value;`
    pub fn constant(js: Js, into: Block, n: Name, value: Expr) Error!void {
        return js.vtable.statement(js.impl, into, .{ .constant = .{ .name = n, .value = value } });
    }

    /// `let name;` or `let name = value;`
    pub fn let(js: Js, into: Block, n: Name, value: ?Expr) Error!void {
        return js.vtable.statement(js.impl, into, .{ .let = .{ .name = n, .value = value } });
    }

    /// `target = value;`, to a local, a member or an index.
    pub fn assign(js: Js, into: Block, target: Expr, value: Expr) Error!void {
        return js.vtable.statement(js.impl, into, .{ .assign = .{ .target = target, .value = value } });
    }

    pub fn @"if"(js: Js, into: Block, condition: Expr, then: Block, otherwise: ?Block) Error!void {
        return js.vtable.statement(js.impl, into, .{ .@"if" = .{ .condition = condition, .then = then, .otherwise = otherwise } });
    }

    pub fn @"return"(js: Js, into: Block, value: ?Expr) Error!void {
        return js.vtable.statement(js.impl, into, .{ .@"return" = value });
    }

    pub fn expression(js: Js, into: Block, value: Expr) Error!void {
        return js.vtable.statement(js.impl, into, .{ .expression = value });
    }

    /// `{ … }`, the statements of `inner`.
    pub fn nested(js: Js, into: Block, inner: Block) Error!void {
        return js.vtable.statement(js.impl, into, .{ .block = inner });
    }
};

pub const Literal = enum(u8) { string, number, true, false, null, undefined, _ };

pub const TemplatePart = union(enum) {
    text: []const u8,
    expr: Expr,
};

pub const Property = struct { key: []const u8, value: Expr };

pub const BinaryOp = enum(u8) { strict_eq, strict_ne, logical_and, logical_or, add, _ };
pub const UnaryOp = enum(u8) { not, type_of, _ };

pub const Statement = union(enum) {
    constant: struct { name: Name, value: Expr },
    let: struct { name: Name, value: ?Expr },
    assign: struct { target: Expr, value: Expr },
    @"if": struct { condition: Expr, then: Block, otherwise: ?Block },
    @"return": ?Expr,
    expression: Expr,
    block: Block,
};

/// What the compiler implements behind `Context` and `Js`. A lowering never
/// calls it directly.
pub const VTable = struct {
    at: *const fn (impl: *anyopaque, node: Node.Index) void,
    fresh: *const fn (impl: *anyopaque, hint: []const u8) Error!Name,
    hoist: *const fn (impl: *anyopaque, hint: []const u8, init: Expr) Error!Name,
    hoist_function: *const fn (impl: *anyopaque, hint: []const u8, params: []const Name, body: Block) Error!Name,
    hoisted: *const fn (impl: *anyopaque, hint: []const u8) ?Name,
    runtime: *const fn (impl: *anyopaque, name: []const u8) Error!Name,
    value: *const fn (impl: *anyopaque, v: Value.Index) Error!Expr,
    row_values: *const fn (impl: *anyopaque, block: Block, row: Row.Index, item: Name, index: ?Name, captures: []const Name) Error!?Expr,
    row_values_apart: *const fn (impl: *anyopaque, block: Block, apart_block: Block, row: Row.Index, item: Name, index: ?Name, captures: []const Name, apart: []const Value.Index) Error!?Expr,
    grouped: *const fn (impl: *anyopaque, r: Root.Index) bool,
    bind_inputs: *const fn (impl: *anyopaque, r: Root.Index, names: []const Name) Error!void,
    unbind_inputs: *const fn (impl: *anyopaque, r: Root.Index) void,
    bind_let: *const fn (impl: *anyopaque, r: Root.Index, k: u32, name: Name) Error!void,
    open_fence: *const fn (impl: *anyopaque) Fence,
    close_fence: *const fn (impl: *anyopaque, saved: Fence) bool,
    root_values: *const fn (impl: *anyopaque, block: Block, r: Root.Index, values: []const Value.Index) Error!void,
    component_call: *const fn (impl: *anyopaque, node: Node.Index, children: ?Expr) Error!Expr,
    extractor: *const fn (impl: *anyopaque, item: u32) Error!?Expr,
    maybe: *const fn (impl: *anyopaque, e: Expr) Error!Expr,
    is_just: *const fn (impl: *anyopaque, e: Expr) Error!Expr,
    start: *const fn (impl: *anyopaque, key: []const u8, value: []const u8) Error!void,
    report: *const fn (impl: *anyopaque, node: Node.Index, message: []const u8) error{ OutOfMemory, Reported },
    not_implemented: *const fn (impl: *anyopaque, node: Node.Index, message: []const u8) error{ OutOfMemory, Reported },
    trusted_types_sink: *const fn (impl: *anyopaque, node: Node.Index, message: []const u8) error{ OutOfMemory, Reported },
    row_template: *const fn (impl: *anyopaque, into: Block, row_index: Row.Index, item: Name, position: ?Name) Error!Expr,
    template_plan: *const fn (impl: *anyopaque) Error!Expr,
    template_holes: *const fn (impl: *anyopaque, holes: []const Program.HoleRef) Error!Expr,
    template_capture: *const fn (impl: *anyopaque, root_index: Root.Index) Error!Expr,
    template_value: *const fn (impl: *anyopaque, at: Node.Index, value_: Expr, placement: bool) Error!Expr,
    template_scope: *const fn (impl: *anyopaque, active: bool) bool,
    program_start: *const fn (impl: *anyopaque, block: Block, args: []const Expr) Error!Expr,
    program_field: *const fn (impl: *anyopaque, block: Block, field: Context.ProgramField, model: Expr) Error!Expr,
    program_settles: *const fn (impl: *anyopaque, key: u32) bool,
    program_retitles: *const fn (impl: *anyopaque, key: u32) bool,
    program_init: *const fn (impl: *anyopaque, block: Block) Error!Expr,
    program_report: *const fn (impl: *anyopaque, at: Program.Part, code: Program.Code, message: []const u8) error{ OutOfMemory, Reported },
    program_report_at: *const fn (impl: *anyopaque, site: u32, code: Program.Code, message: []const u8) error{ OutOfMemory, Reported },
    program_keys: *const fn (impl: *anyopaque) []const Program.Key,
    program_hole: *const fn (impl: *anyopaque, hole: Program.HoleRef) Program.HoleFacts,
    program_calls: *const fn (impl: *anyopaque, key: u32, group: u32) bool,
    program_groups_of: *const fn (impl: *anyopaque, key: u32) ?[]const u32,
    program_update: *const fn (impl: *anyopaque, block: Block) Error!?Expr,
    program_arm: *const fn (impl: *anyopaque, key: u32, block: Block, params: []const Name, model: Expr, update: ?Expr) Error!Expr,
    program_arm_fields: *const fn (impl: *anyopaque, key: u32, block: Block, fields: []const Name, model: Expr, update: ?Expr) Error!Expr,
    program_view_enter: *const fn (impl: *anyopaque, block: Block, model: Expr) Error!void,
    program_view_leave: *const fn (impl: *anyopaque) void,
    program_view_let_slots: *const fn (impl: *anyopaque, block: Block) Error!bool,
    program_view_lets_enter: *const fn (impl: *anyopaque, block: Block, model: Expr) Error!void,
    program_message: *const fn (impl: *anyopaque, block: Block, handler: Value.Index, payload: ?Expr) Error!Program.Message,
    program_message_fields: *const fn (impl: *anyopaque, block: Block, handler: Value.Index, payload: ?Expr) Error!Program.Message,
    piece_event_ctor: *const fn (impl: *anyopaque, handler: Value.Index, payload: bool) ?Context.PieceEvent,
    piece_event_call: *const fn (impl: *anyopaque, handler: Value.Index) ?Context.PieceEvent,
    piece_event_args: *const fn (impl: *anyopaque, block: Block, handler: Value.Index) Error!Context.PieceArgs,
    root_let_readers: *const fn (impl: *anyopaque, r: Root.Index, k: u32) u32,
    value_reads_let: *const fn (impl: *anyopaque, r: Root.Index, k: u32, v: Value.Index) bool,
    value_safe: *const fn (impl: *anyopaque, v: Value.Index) bool,
    value_pure_total: *const fn (impl: *anyopaque, v: Value.Index) bool,
    row_lets_pure_total: *const fn (impl: *anyopaque, row: Row.Index) bool,
    piece_export: *const fn (impl: *anyopaque, base: []const u8, value: Expr) Error!void,
    program_piece: *const fn (impl: *anyopaque, node: Node.Index) Error!?*const PieceFacts,
    program_piece_name: *const fn (impl: *anyopaque, node: Node.Index, base: []const u8) Error!Name,
    program_piece_args: *const fn (impl: *anyopaque, block: Block, node: Node.Index) Error![]const Expr,
    piece_arity: *const fn (impl: *anyopaque) u32,
    piece_view_enter: *const fn (impl: *anyopaque, block: Block, args: []const Expr) Error!void,
    program_piece_key: *const fn (impl: *anyopaque, node: Node.Index, ctor: Ctor) ?Context.PieceKey,
    program_piece_message: *const fn (impl: *anyopaque, node: Node.Index, ctor: Ctor, key: u32, fields: []const Expr) Error!Expr,
    program_piece_wrap: *const fn (impl: *anyopaque, node: Node.Index, msg: Expr) Error!?Expr,
    program_piece_whole: *const fn (impl: *anyopaque, node: Node.Index, ctor: Ctor, fields: []const Expr) Error!?Expr,
    program_piece_reaches: *const fn (impl: *anyopaque, node: Node.Index, ctor: ?Ctor, key: u32) bool,
    program_dispatch: *const fn (impl: *anyopaque, block: Block, msg: Expr, handlers: []const ?Name) Error!void,
    reaches_debug: *const fn (impl: *anyopaque, v: Value.Index) bool,
    program_list: *const fn (impl: *anyopaque, node: Node.Index) Program.ListFacts,
    program_edits: *const fn (impl: *anyopaque, key: u32, node: Node.Index) []const Program.Edit,
    program_index: *const fn (impl: *anyopaque, key: u32, block: Block, params: []const Name, model: Expr, index: Program.Index) Error!?Expr,
    row_values_of: *const fn (impl: *anyopaque, block: Block, row: Row.Index, item: Name, index: ?Name, values: []const Value.Index) Error!void,
    program_row_bake: *const fn (impl: *anyopaque, hole: Program.HoleRef, row: u32) ?[]const u8,
    program_callee: *const fn (impl: *anyopaque, node: Node.Index) ?Program.Callee,
    program_inline_args: *const fn (impl: *anyopaque, block: Block, node: Node.Index) Error![]const Expr,
    program_inline_enter: *const fn (impl: *anyopaque, block: ?Block, node: Node.Index, args: ?[]const Expr, made: bool) Error!void,
    program_inline_leave: *const fn (impl: *anyopaque) void,
    program_branch: *const fn (impl: *anyopaque, node: Node.Index) ?Program.Branch,
    program_branch_arm: *const fn (impl: *anyopaque, block: Block, node: Node.Index) Error!Expr,
    program_branch_enter: *const fn (impl: *anyopaque, block: ?Block, node: Node.Index, k: u32, made: bool, held: ?Expr) Error!?Expr,
    program_branch_value: *const fn (impl: *anyopaque, block: Block, node: Node.Index, k: u32) Error!Expr,
    program_branch_choose: *const fn (impl: *anyopaque, block: Block, node: Node.Index) Error!Expr,
    program_branch_choose_all: *const fn (impl: *anyopaque, block: Block, node: Node.Index) Error!Expr,
    program_branch_bind: *const fn (impl: *anyopaque, block: Block, node: Node.Index, k: u32, from: Expr, made: bool) Error!void,
    program_branch_statements: *const fn (impl: *anyopaque, block: Block, node: Node.Index, k: u32) Error!void,
    program_show_fallback: *const fn (impl: *anyopaque, node: Node.Index) ?Root.Index,
    program_show_fallback_is_text: *const fn (impl: *anyopaque, node: Node.Index) bool,
    program_show_effect: *const fn (impl: *anyopaque, node: Node.Index) bool,
    program_model_value: *const fn (impl: *anyopaque, root: Root.Index, v: Value.Index) bool,
    program_record_field: *const fn (impl: *anyopaque, e: Expr, name: []const u8) Error!Expr,
    program_view_model: *const fn (impl: *anyopaque) bool,
    program_show_fallback_text: *const fn (impl: *anyopaque, block: Block, node: Node.Index) Error!Expr,
    program_nested_enter: *const fn (impl: *anyopaque, r: Root.Index) Error!void,
    program_branch_eager: *const fn (impl: *anyopaque, node: Node.Index, k: u32) Error!void,
    program_view_statements: *const fn (impl: *anyopaque, block: Block) Error!bool,
    program_view_statements_enter: *const fn (impl: *anyopaque, block: Block, model: Expr) Error!void,
    program_let: *const fn (impl: *anyopaque, r: Root.Index, k: u32) Program.HoleFacts,
    program_view_statement_groups: *const fn (impl: *anyopaque) ?[]const u32,
    program_branch_statement_groups: *const fn (impl: *anyopaque, node: Node.Index) ?[]const u32,
    program_subscriptions: *const fn (impl: *anyopaque) Program.Subscriptions,
    program_subscription_start: *const fn (impl: *anyopaque, block: Block, i: u32, send: Expr) Error!Expr,
    program_subscription_message: *const fn (impl: *anyopaque, i: u32, payload: Expr) Error!Expr,
    program_command: *const fn (impl: *anyopaque, key: ?u32) Program.Command,
    program_pure: *const fn (impl: *anyopaque, part: Program.Part) error{ OutOfMemory, Reported }!void,
    program_data_schema: *const fn (impl: *anyopaque, block: Block) Error!Expr,
    program_data_bind: *const fn (impl: *anyopaque, block: Block, value: Expr) Error!void,
    program_rows: *const fn (impl: *anyopaque) []const u32,
    program_root_row: *const fn (impl: *anyopaque, node: ?Node.Index) ?u32,
    program_model_cell: *const fn (impl: *anyopaque) bool,
    program_model_kept: *const fn (impl: *anyopaque) bool,
    group_buckets: *const fn (impl: *anyopaque, group: u32) []const Program.BucketRef,
    key_buckets: *const fn (impl: *anyopaque, key: u32) []const Program.BucketRef,
    program_root_args: *const fn (impl: *anyopaque, block: Block, node: Node.Index, model: Name, cell: ?Name) Error![]const Expr,
    piece_root: *const fn (impl: *anyopaque) Context.PieceRoot,
    piece_root_arg: *const fn (impl: *anyopaque, k: u32, holder: Expr) Error!Expr,
    piece_arm: *const fn (impl: *anyopaque, block: Block, key: u32, fields: []const Name, slice: Expr) Error!void,

    literal: *const fn (impl: *anyopaque, which: Literal, text: []const u8) Error!Expr,
    template: *const fn (impl: *anyopaque, parts: []const TemplatePart) Error!Expr,
    name: *const fn (impl: *anyopaque, n: Name) Error!Expr,
    call: *const fn (impl: *anyopaque, callee: Expr, args: []const Expr) Error!Expr,
    member: *const fn (impl: *anyopaque, target: Expr, field: []const u8) Error!Expr,
    index: *const fn (impl: *anyopaque, target: Expr, at: Expr) Error!Expr,
    object: *const fn (impl: *anyopaque, properties: []const Property) Error!Expr,
    array: *const fn (impl: *anyopaque, elements: []const Expr) Error!Expr,
    arrow: *const fn (impl: *anyopaque, params: []const Name, body: Block) Error!Expr,
    cond: *const fn (impl: *anyopaque, test_: Expr, consequent: Expr, alternate: Expr) Error!Expr,
    binary: *const fn (impl: *anyopaque, op: BinaryOp, left: Expr, right: Expr) Error!Expr,
    unary: *const fn (impl: *anyopaque, op: UnaryOp, operand: Expr) Error!Expr,
    block: *const fn (impl: *anyopaque) Error!Block,
    statement: *const fn (impl: *anyopaque, into: Block, s: Statement) Error!void,
};

test "a number constant's text is what JavaScript's `\"\" + n` gives for its value" {
    const t = std.testing;
    var arena: std.heap.ArenaAllocator = .init(t.allocator);
    defer arena.deinit();
    const a = arena.allocator();
    // Each right side is what `"" + <the left side>` prints in Node 24,
    // with `-0x…` read as the negation of the literal.
    const cases = [_][2][]const u8{
        // An `Int`, decimal and hexadecimal, negated or not.
        .{ "0", "0" },
        .{ "-0", "0" },
        .{ "7", "7" },
        .{ "0x10", "16" },
        .{ "-0x10", "-16" },
        .{ "0xff", "255" },
        .{ "0xFF", "255" },
        .{ "0x0", "0" },
        .{ "-0x0", "0" },
        .{ "0xdeadbeef", "3735928559" },
        .{ "9007199254740991", "9007199254740991" },
        .{ "0x1fffffffffffff", "9007199254740991" },
        // A `Float`: zeros at the end, an exponent in either case, a sign
        // on the exponent.
        .{ "1.50", "1.5" },
        .{ "1.0", "1" },
        .{ "-0.0", "0" },
        .{ "0.5", "0.5" },
        .{ "1e3", "1000" },
        .{ "1E3", "1000" },
        .{ "1e+3", "1000" },
        .{ "-1.5e3", "-1500" },
        .{ "12.5e-1", "1.25" },
        .{ "0.1", "0.1" },
        .{ "123.456", "123.456" },
        // Where the digits end and the exponent starts: 21 digits before
        // the point, 6 zeros after it.
        .{ "1e20", "100000000000000000000" },
        .{ "1e21", "1e+21" },
        .{ "1e22", "1e+22" },
        .{ "123456789012345680000.0", "123456789012345680000" },
        .{ "1234567890123456800000.0", "1.2345678901234568e+21" },
        .{ "123456789012345678901234567890", "1.2345678901234568e+29" },
        .{ "0.000001", "0.000001" },
        .{ "1e-6", "0.000001" },
        .{ "0.0000015", "0.0000015" },
        .{ "1e-7", "1e-7" },
        .{ "0.00000015", "1.5e-7" },
        .{ "-1e-7", "-1e-7" },
        // The ends of the range.
        .{ "5e-324", "5e-324" },
        .{ "1e-400", "0" },
        .{ "1.7976931348623157e308", "1.7976931348623157e+308" },
        .{ "1e999", "Infinity" },
        .{ "-1e999", "-Infinity" },
        // A literal no double holds exactly is the nearest one, ties to
        // even: 2^53 + 1 is a tie and goes down, 2^53 + 3 goes up.
        .{ "9007199254740993", "9007199254740992" },
        .{ "9007199254740995", "9007199254740996" },
        .{ "0x20000000000001", "9007199254740992" },
        .{ "0x20000000000003", "9007199254740996" },
        .{ "0.1234567890123456789012345", "0.12345678901234568" },
        // A decimal digit past the 20th decides: 2^53 + 1 and a little is
        // not a tie, and 1 + 2^-53 is one until a digit follows it.
        .{ "9007199254740993.0000", "9007199254740992" },
        .{ "9007199254740993.00000000001", "9007199254740994" },
        .{ "90071992547409930000000000001e-13", "9007199254740994" },
        .{ "1.00000000000000011102230246251565404236316680908203125", "1" },
        .{ "1.000000000000000111022302462515654042363166809082031250001", "1.0000000000000002" },
        .{ "1.00000000000000011102230246251565404236316680908203124999", "1" },
        // Hexadecimal past 128 bits: a tie that goes down, and that a late
        // digit takes up.
        .{ "0x200000000000010000000000000000000000", "2.787593149816328e+42" },
        .{ "0x200000000000010000000000000000000001", "2.7875931498163285e+42" },
    };
    for (cases) |case| try t.expectEqualStrings(case[1], try numberText(a, case[0]));
    // The digit that decides is the 917th.
    const zeros = try a.alloc(u8, 900);
    @memset(zeros, '0');
    try t.expectEqualStrings("9007199254740994", try numberText(a, try std.mem.concat(a, u8, &.{ "9007199254740993.", zeros, "1" })));
    // 1024 bits: the largest double, and past it.
    const fs = try a.alloc(u8, 256);
    @memset(fs, 'f');
    try t.expectEqualStrings("1.7976931348623157e+308", try numberText(a, try std.mem.concat(a, u8, &.{ "0xfffffffffffff8", zeros[0..242] })));
    try t.expectEqualStrings("Infinity", try numberText(a, try std.mem.concat(a, u8, &.{ "0x", fs })));
    try t.expectEqualStrings("Infinity", try numberText(a, try std.mem.concat(a, u8, &.{ "0x1", zeros[0..256] })));
}

test "a lowering covers the trees of its own major version up to its minor" {
    const t = std.testing;
    try t.expect(Version.covers(.{ .major = 1, .minor = 0 }, .{ .major = 1, .minor = 0 }));
    try t.expect(Version.covers(.{ .major = 1, .minor = 3 }, .{ .major = 1, .minor = 0 }));
    try t.expect(!Version.covers(.{ .major = 1, .minor = 0 }, .{ .major = 1, .minor = 4 }));
    try t.expect(!Version.covers(.{ .major = 2, .minor = 0 }, .{ .major = 1, .minor = 0 }));
}
