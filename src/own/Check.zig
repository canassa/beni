//! The ownership checker, layer 4: one module (`ownership-kernel.md` §7; research report
//! 110 §6.7; report 111 §2).
//!
//! The declarations of a module are walked in dependency order, callees
//! first (`own/Prepass.zig` gives the groups). A group that calls itself is
//! walked again until no contract of it changes: the contracts start empty
//! and only grow, so the last round's verdicts stand on the least fixed
//! point. A declaration with ownership words is not walked: its words are
//! its contract (`wordedContract`). A `foreign` with no word has no contract,
//! and so has a declaration whose walk gave up: a call of either lets each
//! argument escape, and its answer can hold each argument.
//!
//! The place graph is `own/Place.zig`'s, read through `own/Source.zig`'s
//! adapter. Nothing else of the ownership checker v2 runs here.

const std = @import("std");
const builtin = @import("builtin");
const Allocator = std.mem.Allocator;
const Bir = @import("../bir/Bir.zig");
const OwnHoists = @import("Reads.zig");
const TypeStore = @import("../check/TypeStore.zig");
const Ast = @import("../parse/Ast.zig");
const Ids = @import("Ids.zig");
const Place = @import("Place.zig");
const Source = @import("Source.zig");
const Prepass = @import("Prepass.zig");
const Facts = @import("Facts.zig");
const Message = @import("Message.zig");
const InternPool = @import("../InternPool.zig");
const Loc = @import("Loc.zig");
const Contract = @import("Contract.zig");
const Surface = @import("Surface.zig");
const Interface = @import("../resolve/Interface.zig");
const Frame = @import("Frame.zig");
const Dispatch = @import("../check/Dispatch.zig");
const Edges = @import("../check/Edges.zig");
const SchemaGraph = @import("../js/SchemaGraph.zig");
const SchemaValid = @import("../js/SchemaValid.zig");
const Graph = @import("../resolve/Graph.zig");
const Convention = @import("../check/Convention.zig");

const PlaceId = Ids.PlaceId;
const Step = Place.Step;
const Inst = Bir.Inst;
const Var = TypeStore.Var;
const Src = Contract.Src;
const W = Ast.OwnWord;
const none = Loc.none;
/// No callee: `Mod.js_via` of an edge that names none.
const no_via: [2]u32 = .{ none, none };

/// The most units of work that one declaration may do over all of its walks,
/// whatever it earns (kernel §8, `Mod.declBudget`): about 16 times the
/// largest declaration of an ownership root (research report 138).
pub const max_walk_steps: u64 = 1 << 25;

/// How deep one walk's evaluation of nested expressions goes (kernel §8,
/// amended 2026-12-23): past it the declaration gives up, loudly. The walk
/// recurses for each nested expression, and the compiler on WebAssembly runs
/// on its host's call stack, which a chain of 3 072 calls overflowed in
/// Node 24 (`run/WideIdiv`, 4 095). One bound on every target keeps
/// every compiler's verdict the same.
pub const max_eval_depth: u32 = 1024;

/// The units of one call of a walk (`Frame.tick`): about what a call costs
/// beside the loops inside it, which count their own elements
/// (`Frame.charge`). So the budget is about a million calls (kernel §8).
pub const call_units: u64 = 32;

/// The units of work that a module earns for each instruction that a walk
/// evaluates and that is not part of a literal (kernel §8): a reference, a
/// call, a binding, a pattern, a `case`, a function. Its walks and its
/// location table together spend them (`Mod.overBudget`), over and above
/// `module_floor`, and the declaration it is in its own budget (`Mod.declBudget`).
/// A thousand calls of a walk: at a quarter of it, `NotesApp.viewSidebar` of
/// `bench/corpus` and `Ui.Html.map` would pass their budgets (research report 138).
pub const inst_units: u64 = 1 << 15;

/// The units of work that every declaration may do, whatever its size
/// (kernel §8), over and above what its own instructions earn: a small
/// function that reads the large contracts of its callees costs far more
/// than its own instructions (`Dict.descend` of `core/`: 22 instructions,
/// 0.93 million units; research report 138).
pub const decl_floor: u64 = 1 << 20;

/// The most bytes that the walk of one declaration holds (kernel §8, *What
/// a walk holds has a bound of its own*): one number for each walk,
/// whatever the declaration earns. It does not read the units
/// (`Frame.heldTest`).
pub const held_limit: u64 = 1 << 28;

/// The units of work that a declaration earns for each entry of the layout
/// of each of its instructions that a walk evaluates (kernel §8): a walk of
/// a value visits each entry of its layout a few times, a call each
/// (`Frame.tick`), and the duplicate test groups each of its cells
/// (`Frame.runsShare`): `f p = p` over nested pairs of 4 096 lists took
/// 52 units for each entry of its two instructions (research report 138).
pub const layout_units: u64 = 1 << 7;

/// The units of work of each store variable that the adapter closes, and of
/// each field of a record that it reads (`Mod.chargePlaces`, kernel §8): a
/// lookup in its table of variables, and the hash of the node it makes. Measured on instances of a record of 3 000
/// fields (research report 145).
pub const var_units: u64 = Loc.lookup_units;

/// The units of work that a module earns for each instruction of a literal
/// (kernel §8): a number, a character, a string, `⊤`, a constructor named, a
/// negated number, and a tuple, a list, a record or a constructor applied
/// whose elements are all literals. The walk of a literal evaluates each of
/// its instructions once, a call each (`call_units`), and the place graph
/// adds the places of its type: a literal of numbers took 32 units for each,
/// and a tuple nested 511 deep 80 for each of its instructions (research
/// report 136). Four calls.
pub const literal_units: u64 = 4 * call_units;

/// The units of work that a literal earns for each pair of two lists in it
/// (kernel §8): its walk tests each pair of its cells (`deriveLinear`), and
/// a literal of `n` fresh lists took about n²/2 units and 142 for each
/// (research report 136). Twice that.
pub const pair_units: u64 = 2;

/// The units of work that a module earns for each instruction of a type or
/// of a schema's plan (kernel §8): no walk evaluates one, and the location
/// table counts the places and layouts that it builds for them: an
/// annotation nested 511 deep took 48 units for each of its instructions
/// (research report 136). Four calls.
pub const type_units: u64 = 4 * call_units;

/// The units of work that every module may do, whatever its size (kernel §8).
pub const module_floor: u64 = 1 << 16;

/// The most units of work that any module may do (kernel §8): about 15 times
/// the most that a module of an ownership root does, and about 1.6 s of work
/// at the slowest unit of the checker's own walks measured, 12 ns (research report 135).
pub const module_cap: u64 = 1 << 27;

/// The budget of a module that earned `earned` units (`Mod.earnedUnits`,
/// kernel §8). So the work of a module is linear in its instructions, at
/// most `module_cap`, and the work of a build in the sum over its modules.
pub fn moduleBudget(earned: u64) u64 {
    return @min(module_floor +| earned, module_cap);
}

/// The text of a module's limit line: the budget, and where it comes from.
pub fn moduleLimitText(arena: Allocator, name: []const u8, budget: u64, insts: usize) Allocator.Error![]const u8 {
    if (budget == module_cap) return std.fmt.allocPrint(arena, "limit {s}: the walks of the module took more than {d} units of work (the most for any module), so the checker judges no write of the module", .{ name, budget });
    return std.fmt.allocPrint(arena, "limit {s}: the walks of the module took more than {d} units of work ({d}, and what its {d} instructions and their declarations earn), so the checker judges no write of the module", .{ name, budget, module_floor, insts });
}

pub const Names = Message.Names;

/// What the modules of one run share: each module's contracts, written once
/// by the worker that checked it, before any importer runs.
pub const Shared = struct {
    published: []?*Contract.Published,
};

/// One step of a written place below its base, as a diagnostic says it:
/// a field, a tuple item, the items of a list or a dictionary, the value in
/// a cell, a constructor's argument, what a function captured, or another
/// part. `name` is the field's, the item's number, the constructor's or the
/// type's.
pub const TextStep = struct {
    kind: Loc.LabelKind,
    name: []const u8 = "",
};

pub const Line = struct {
    /// The instruction the lowering channel names, and the token of the position.
    inst: u32,
    token: u32,
    kind: Facts.DemandKind,
    op: []const u8,
    base: []const u8,
    refused: bool,
    accepted: Facts.Verdict.Accepted = .fresh,
    cause: Facts.Cause = .unknown,
    detail: []const u8 = "",
    /// The write is of a record's field slot (kernel §11).
    record: bool = false,
    /// A refusal of a function handed as evidence (`Frame.evidence`), which
    /// every package's build enforces (kernel §6 rule 11).
    evidence: bool = false,
    /// What the diagnostic of a refused line says (`Refusal.zig`), in the
    /// source's words: the base as `baseText` names it, the written place
    /// below it as steps, the base's instruction, and the read after the
    /// write (`later_use`) with its text. `base` and `detail` are the
    /// report's (`dump --stage=ownership`).
    root: []const u8 = "",
    steps: []const TextStep = &.{},
    base_inst: u32 = none,
    read_inst: u32 = none,
    read_token: u32 = none,
    read_text: []const u8 = "",
    /// The type of the value written, where its type says which copy makes
    /// it anew: `List`, `Dict`, `Set` (its head's name) or `record`; empty
    /// where the type does not say (`writtenKind`).
    written: []const u8 = "",
    /// `update`: the later reads the lowering reads before the stores (kernel §11).
    hoists: []const OwnHoists.Read = &.{},
    /// A `callback_param` line of a lambda that rests on what the lambda
    /// captured or on a function's answer, not only on its own parameters
    /// (`Frame.restsOnCapture`): the enclosing frame's ground
    /// (`untrustedWrites`).
    captured: bool = false,
    /// A `borrow` line (kernel §14, `borrow_escapes`): the call of `Ref`
    /// whose function keeps a part of the contents. `token` is then the
    /// function's; `borrow` holds the rest, where the call shows it.
    borrow: Borrow = .{},
};

/// What a `borrow_escapes` message names (`Refusal.borrowMessage`).
pub const Borrow = struct {
    /// The callee's token (`Ref.with`), the cell's name where it is one,
    /// the answer's token (a lambda's body), and the lambda's first token
    /// where its answer is its parameter whole: the fix replaces the
    /// lambda.
    callee_token: u32 = none,
    cell: []const u8 = "",
    /// The local a binding of the call's answer names, where there is one.
    kept: []const u8 = "",
    answer_token: u32 = none,
    whole_from: u32 = none,
    /// The head of the contents' type (`List`, `Dict`, `record`), as
    /// `Line.written` names it.
    contents: []const u8 = "",
};

/// A limit line (kernel §8) and the token it points at: the name of the
/// declaration or of the type that reached the limit, or `null` for the
/// module as a whole. Research report 141: the lines pointed at
/// instruction 0, an unrelated declaration.
pub const Limit = struct {
    text: []const u8,
    token: ?u32,
};

pub const Result = struct {
    lines: []const Line,
    published: *Contract.Published,
    /// Declarations that the walk gave up on (a nesting too deep, a group that did not settle).
    limits: []const Limit,
    /// With `limits`: nothing in the module can make a write demand
    /// (`Mod.writesNothing`), so a limit judges no write away and is no
    /// error (kernel §8, amended 2026-12-23). What the module publishes is
    /// the same as for any limit: nothing, which an importer reads as
    /// unknown code.
    writes_nothing: bool = false,
    /// `writes_nothing` on a chain that copies records (`Session.enforce_records`
    /// false): a record update there copies, so only a list demand is a write.
    writes_no_list: bool = false,
    /// Whether the walk read `Options.library` where its value changes what
    /// it finds (kernel §7.1 rule 2, amended 2026-12-23): an export that
    /// host JavaScript calls, a view root, a constant read once, or a
    /// message that no other module can build. A walk that did not reads
    /// the same with either value.
    library_read: bool = false,
    /// Each declaration's contract as text, when asked for.
    summaries: []const []const u8,
    /// The worded declarations whose body reaches no JavaScript and whose
    /// walk found what their words do not say (kernel §6 rule 10, *A worded
    /// body is checked against its walk*): every package's build refuses
    /// each (`Enforce.checkModule`).
    false_words: []const Limit = &.{},
    /// The worded declarations outside core whose body reaches JavaScript
    /// (kernel §6 rule 10, *A worded body of a platform does not reach
    /// JavaScript*): every package's build refuses each
    /// (`Enforce.checkModule`, `worded_body_calls_javascript`).
    js_words: []const Limit = &.{},
    /// The field paths that closures captured, each read where its closure
    /// is made (kernel §6 rule 3, *A field path a closure captures*): rows
    /// of the lowering channel that no write asks for, read wherever the
    /// module's records are written in place.
    eager: []const OwnHoists.Read = &.{},
};

/// The build's markup type (`boundary.md` §9.2), by the names the manifest
/// gives: a function of an entry's record that answers it is a `view`, and
/// what its answer holds is rendered before the runtime runs `update` again
/// (`boundary.md` §9.4.8, kernel §6.12).
pub const MarkupType = struct { module: InternPool.Symbol, name: InternPool.Symbol };

pub const Options = struct {
    summaries: bool = false,
    markup_type: ?MarkupType = null,
    /// Whether the module's key names the chain's markup settings
    /// (`cache/Key.Keys.reads_markup`, kernel §7.1 rule 2, amended
    /// 2026-12-23). A safe build asserts that a walk of a module whose key
    /// does not reads no value of the markup type (`Mod.isMarkup`).
    markup_reached: bool = true,
    /// A `--library` build of a module of the root package: host
    /// JavaScript calls each value it exports (kernel §6.14).
    library: bool = false,
    /// The `let_def` instructions whose values the build's markup lowering
    /// keeps beyond the call that made them, ascending (kernel §6.14,
    /// `Enforce.keptByLowering`): each is held by the root that keeps it.
    kept_lets: []const u32 = &.{},
    /// The handler instructions that the build's markup lowering reads where
    /// their event fires, ascending (kernel §6 rule 12, *A handler read at the
    /// event*; `Enforce.keptByLowering`): each is a call made at the event
    /// in a root of a function named only as a program's `view` (`Mod.viewRoot`).
    handlers_at_event: []const u32 = &.{},
    /// The hole values that the build's markup lowering evaluates at most
    /// once in each evaluation of the function, ascending (kernel §6 rule
    /// 12, *A hole evaluated once*; `Enforce.keptByLowering`).
    holes_once: []const u32 = &.{},
    /// The fields of a program's record that the build's lowering calls
    /// only with arguments it makes for that call and keeps nothing of,
    /// handing a message it answers to `update` once (kernel §6 rule 13,
    /// *What the runtime hands*; `Lowering.hands_own`), by name.
    hands_own: []const []const u8 = &.{},
    /// The call instructions that are not pure and total for certain,
    /// ascending (`Enforce.notTotalCalls`; kernel §6 rule 12, *A hole
    /// evaluated once*): only their writes are read with `holes_once`.
    not_total_calls: []const u32 = &.{},
    /// The build's schema plans, as the backend reads them: which decoding
    /// runs answer what their workers build (kernel §6 rule 14, *What a
    /// decoding run answers*). Null: no run is known to.
    schema_graph: ?*const SchemaGraph = null,
    /// A module of core or a platform, the packages that may write
    /// ownership words: which of its bodies reach JavaScript is worked out
    /// and published (`reachesJs`), for its worded bodies and for those of
    /// the modules that import it. An application's module has no word, and
    /// publishes none: an importer reads each of its declarations as one
    /// that reaches JavaScript.
    rows: bool = false,
    /// The modules this one imports (`Graph.dependencies`), each checked
    /// and published before it: what their functions can keep of a message
    /// is read off what they published (kernel §6.13, *A message a command
    /// builds*, fact 4).
    deps: []const u32 = &.{},
    /// Per module of the build, whether it is a platform package's (kernel
    /// §6.13, *A message a command builds*, fact 2).
    platform: []const bool = &.{},
    /// Whether another module of the build imports this one (kernel §6.13,
    /// *A message a command builds*, fact 1): a module that builds the
    /// program's record and is imported can be handed, by its importer, a
    /// message or a function that builds or keeps one, which no walk of it
    /// sees. A term of the module's key (kernel §7.1 item 2).
    imported: bool = false,
};

const State = enum(u8) { todo, working, done };

/// What code named by dispatch terms can do (`Mod.termsInfo`): the join of
/// the effects of its edges, and which texts of a refusal of evidence they
/// make, one bit each (`textBit`).
pub const RowInfo = struct {
    effect: Contract.Effect = .{},
    texts: u4 = 0,

    pub fn addEffect(r: *RowInfo, x: Contract.Effect) void {
        r.effect = r.effect.join(x);
        r.texts |= textBit(x);
    }

    pub fn add(r: *RowInfo, x: RowInfo) void {
        r.effect = r.effect.join(x.effect);
        r.texts |= x.texts;
    }

    pub fn eql(a: RowInfo, b: RowInfo) bool {
        return std.meta.eql(a.effect, b.effect) and a.texts == b.texts;
    }

    /// The bit of the text that `Mod.evidenceText` gives `x`, or 0.
    fn textBit(x: Contract.Effect) u4 {
        if (!x.any()) return 0;
        if (x.writes) return 1;
        if (x.keeps) return 2;
        if (x.rewrites) return 4;
        return 8;
    }

    /// The text of bit `b` (`textBit`).
    pub fn text(b: u4) []const u8 {
        return Mod.evidenceText(switch (b) {
            1 => .{ .writes = true },
            2 => .{ .keeps = true },
            4 => .{ .rewrites = true },
            else => .{ .no_contract = true },
        });
    }
};

const RefusalKey = struct { inst: u32, cause: u32, detail: u64 };

/// The allocator of a walk (kernel §8, *What it is not*; #2855): an arena
/// for small blocks, and a block of its own from the module's allocator for
/// each block of `big_min` bytes or more. An arena frees nothing before it is
/// reset, so each time a list of a frame grew, its old buffer stayed, and the
/// process held three to five times what the walk counts. A large list's old
/// buffer is freed when the list grows (or remapped in place), so the memory
/// of the walk is about what its lists hold. Nothing that a walk counts reads
/// this allocator: the bytes of `Frame.heldBytes` are the same number in
/// each build.
///
/// A slice of a list held across an append to it reads the old buffer, which
/// an arena kept. In safe builds (kernel §9) a large block that is freed or
/// moved is not given back until the walk ends, so that no read through such
/// a slice reads live data, and the tests that hold a write's atoms check
/// that the list of atoms did not move under them (`Frame.demand`,
/// `Frame.finishDemands`). On Linux its whole pages are given back to the
/// system and may not be read (`retire`): a read through a stale slice
/// stops the program there, and the block holds no memory. Elsewhere it is
/// filled with `poison`, and holds its memory to the walk's end: a chain of
/// 5 000 writes held 1.1 GB in a safe build so, against 0.27 GB in a release
/// build (#3040).
pub const WalkArena = struct {
    arena: std.heap.ArenaAllocator,
    gpa: Allocator,
    /// Each large block that is live, by its address: its length. A large
    /// block is never shorter than `big_min` (`resize` and `remap` do not
    /// shrink one below it), so a shorter block is the arena's with no
    /// lookup: most blocks are small, and a lookup at each free and resize
    /// of one cost a tenth of a walk in a safe build.
    big: Loc.FastMap(usize, usize) = .empty,
    /// In safe builds, the large blocks freed or moved since the walk began,
    /// poisoned, which `reset` gives back.
    retired: std.ArrayList([]u8) = .empty,
    /// In safe builds, how many of `retired` have their pages closed
    /// (`retire`): at most `closed_max`.
    closed: u32 = 0,

    /// The fewest bytes of a block that is not in the arena.
    pub const big_min = 64 * 1024;
    /// The byte a retired block is filled with: every `u32` of it reads
    /// 0xAAAAAAAA, far past the roots, values and contexts of any walk.
    pub const poison: u8 = 0xAA;
    const safe = std.debug.runtime_safety;

    pub fn init(gpa: Allocator) WalkArena {
        return .{ .arena = .init(gpa), .gpa = gpa };
    }

    pub fn allocator(w: *WalkArena) Allocator {
        return .{ .ptr = w, .vtable = &.{ .alloc = alloc, .resize = resize, .remap = remap, .free = free } };
    }

    /// Free every large block, and reset the arena (`mode`).
    pub fn reset(w: *WalkArena, mode: std.heap.ArenaAllocator.ResetMode) bool {
        w.freeBig();
        w.big.clearRetainingCapacity();
        return w.arena.reset(mode);
    }

    pub fn deinit(w: *WalkArena) void {
        w.freeBig();
        w.big.deinit(w.gpa);
        w.retired.deinit(w.gpa);
        w.arena.deinit();
    }

    fn freeBig(w: *WalkArena) void {
        var it = w.big.iterator();
        while (it.next()) |e| {
            const p: [*]u8 = @ptrFromInt(e.key_ptr.*);
            // Each large block was asked at `big_align` (`alloc`).
            w.gpa.rawFree(p[0..e.value_ptr.*], big_align, @returnAddress());
        }
        for (w.retired.items) |b| {
            unretire(b);
            w.gpa.rawFree(b, big_align, @returnAddress());
        }
        w.retired.clearRetainingCapacity();
        w.closed = 0;
    }

    /// Whether a retired block's pages are given back and closed to reads
    /// (`retire`), not poisoned.
    const closes = safe and builtin.os.tag == .linux;
    /// The most retired blocks of a walk whose pages are closed. Each splits
    /// a mapping of the process in up to three, and a Linux host may allow
    /// as few as 65 530 mappings: the later ones are poisoned.
    const closed_max = 8192;

    /// The whole pages of `b`, or null where it has none.
    fn pagesOf(b: []u8) ?[]align(std.heap.page_size_min) u8 {
        const page = std.heap.pageSize();
        const lo = std.mem.alignForward(usize, @intFromPtr(b.ptr), page);
        const hi = std.mem.alignBackward(usize, @intFromPtr(b.ptr) + b.len, page);
        if (hi <= lo) return null;
        const p: [*]align(std.heap.page_size_min) u8 = @ptrFromInt(lo);
        return p[0 .. hi - lo];
    }

    /// A safe build lets go of large block `b` (`free`): its whole pages
    /// are given back to the system and closed to reads and writes, so that
    /// a read through a stale slice of it stops the program; the bytes
    /// around them are poisoned. Where the system refuses, the whole block
    /// is poisoned, as on a system with no such calls.
    fn retire(w: *WalkArena, b: []u8) void {
        if (closes and w.closed < closed_max) if (pagesOf(b)) |pages| {
            const linux = std.os.linux;
            if (linux.errno(linux.madvise(pages.ptr, pages.len, linux.MADV.DONTNEED)) == .SUCCESS) {
                if (linux.errno(linux.mprotect(pages.ptr, pages.len, .{})) == .SUCCESS) {
                    @memset(b[0 .. @intFromPtr(pages.ptr) - @intFromPtr(b.ptr)], poison);
                    @memset(b[@intFromPtr(pages.ptr) + pages.len - @intFromPtr(b.ptr) ..], poison);
                    w.closed += 1;
                    return;
                }
            }
        };
        @memset(b, poison);
    }

    /// A retired block is given back to its allocator: its pages are open
    /// again (`retire`).
    fn unretire(b: []u8) void {
        if (closes) if (pagesOf(b)) |pages| {
            const linux = std.os.linux;
            // A block whose pages `retire` could not close is poisoned and
            // open: opening it again changes nothing.
            if (linux.errno(linux.mprotect(pages.ptr, pages.len, .{ .READ = true, .WRITE = true })) != .SUCCESS) @panic("ownership: a retired block of a walk could not be opened again");
        };
    }

    /// Every large block is asked at this alignment, so that `free` and
    /// `remap` give the allocator the alignment the block was made with.
    const big_align: std.mem.Alignment = .@"64";

    fn alloc(ctx: *anyopaque, len: usize, alignment: std.mem.Alignment, ret_addr: usize) ?[*]u8 {
        const w: *WalkArena = @ptrCast(@alignCast(ctx));
        if (len < big_min or alignment.order(big_align) == .gt) return w.arena.allocator().rawAlloc(len, alignment, ret_addr);
        w.big.ensureUnusedCapacity(w.gpa, 1) catch return null;
        // A slot for each live block where it is retired (`free`).
        if (safe) w.retired.ensureTotalCapacity(w.gpa, w.retired.items.len + w.big.count() + 1) catch return null;
        const p = w.gpa.rawAlloc(len, big_align, ret_addr) orelse return null;
        w.big.putAssumeCapacity(@intFromPtr(p), len);
        return p;
    }

    fn resize(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) bool {
        const w: *WalkArena = @ptrCast(@alignCast(ctx));
        if (memory.len >= big_min) if (w.big.getPtr(@intFromPtr(memory.ptr))) |len| {
            // In place only: the block keeps its address.
            if (new_len < big_min or !w.gpa.rawResize(memory, big_align, new_len, ret_addr)) return false;
            len.* = new_len;
            return true;
        };
        // A block of the arena that would grow large moves to a block of
        // its own: the caller copies it.
        if (new_len >= big_min and new_len > memory.len) return false;
        return w.arena.allocator().rawResize(memory, alignment, new_len, ret_addr);
    }

    fn remap(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, new_len: usize, ret_addr: usize) ?[*]u8 {
        const w: *WalkArena = @ptrCast(@alignCast(ctx));
        if (memory.len >= big_min and w.big.contains(@intFromPtr(memory.ptr))) {
            // A safe build moves no block: the caller copies it to a new one,
            // and the old one is retired (`free`).
            if (safe or new_len < big_min) return null;
            w.big.ensureUnusedCapacity(w.gpa, 1) catch return null;
            const p = w.gpa.rawRemap(memory, big_align, new_len, ret_addr) orelse return null;
            _ = w.big.remove(@intFromPtr(memory.ptr));
            w.big.putAssumeCapacity(@intFromPtr(p), new_len);
            return p;
        }
        if (new_len >= big_min and new_len > memory.len) return null;
        return w.arena.allocator().rawRemap(memory, alignment, new_len, ret_addr);
    }

    fn free(ctx: *anyopaque, memory: []u8, alignment: std.mem.Alignment, ret_addr: usize) void {
        const w: *WalkArena = @ptrCast(@alignCast(ctx));
        if (memory.len >= big_min) if (w.big.fetchRemove(@intFromPtr(memory.ptr))) |_| {
            if (safe) {
                w.retire(memory);
                // Reserved where the block was made (`alloc`).
                w.retired.appendAssumeCapacity(memory);
                return;
            }
            w.gpa.rawFree(memory, big_align, ret_addr);
            return;
        };
        w.arena.allocator().rawFree(memory, alignment, ret_addr);
    }
};

test "a walk's large blocks are their own, and its small ones are in the arena" {
    var w: WalkArena = .init(std.testing.allocator);
    defer w.deinit();
    const a = w.allocator();
    var list: std.ArrayList(u64) = .empty;
    for (0..100_000) |i| try list.append(a, i);
    // One large block is live: the list's, whatever buffers it had before.
    try std.testing.expectEqual(@as(usize, 1), w.big.count());
    for (list.items, 0..) |x, i| try std.testing.expectEqual(@as(u64, i), x);
    const small = try a.alloc(u8, 100);
    try std.testing.expectEqual(@as(usize, 1), w.big.count());
    a.free(small);
    list.deinit(a);
    try std.testing.expectEqual(@as(usize, 0), w.big.count());
    // A safe build keeps each large block it let go to the reset: closed
    // to reads on Linux, else poisoned. The bytes outside its whole pages
    // are poisoned either way.
    if (std.debug.runtime_safety) {
        try std.testing.expect(w.retired.items.len != 0);
        for (w.retired.items) |b| {
            if (WalkArena.pagesOf(b)) |pages| {
                if (!WalkArena.closes) try std.testing.expectEqual(WalkArena.poison, pages[0]);
                if (@intFromPtr(pages.ptr) + pages.len < @intFromPtr(b.ptr) + b.len) try std.testing.expectEqual(WalkArena.poison, b[b.len - 1]);
            } else try std.testing.expectEqual(WalkArena.poison, b[b.len - 1]);
        }
    }
    _ = try a.alloc(u8, WalkArena.big_min);
    _ = w.reset(.retain_capacity);
    try std.testing.expectEqual(@as(usize, 0), w.big.count());
    try std.testing.expectEqual(@as(usize, 0), w.retired.items.len);
}

pub const Mod = struct {
    gpa: Allocator,
    /// Lives as long as the module's result.
    arena: Allocator,
    walk_arena: WalkArena,
    /// The bytes that the frames of the walk held when they ended
    /// (`Frame.heldBytes`, kernel §8).
    held_done: u64 = 0,
    /// The bytes the walk held at the test that found them past their
    /// bound, `held_limit` (`Frame.heldTest`): past it the declaration is
    /// past its budget. 0 while they never were.
    held_over: u64 = 0,
    /// The bytes of the values, roots, run facts and kept atoms that the
    /// walk made since the last test of that bound (`Frame.heldNew`): the
    /// test runs at each `Frame.held_every` of them, not at a count of units
    /// (kernel §8, *What a walk holds has a bound of its own*).
    held_new: u64 = 0,
    /// The names of cells that `Frame.uniqueTail` keeps while it removes the
    /// repeats of a run, by their places in the run (`Frame.RunSlots`): one
    /// table for the module, cleared for each run.
    uniq_seen: Frame.RunTable(void) = .empty,
    /// The groups of readings of one name that `Frame.fewIn` keeps
    /// while it thins a run, by the place of each group's first reading,
    /// with the group's index: one table for the module, cleared for each
    /// run. With it, for each reading its group (`read_gi`), its class
    /// (`read_ci`) and whether it stays (`read_keep`); for each group its
    /// count of readings, then the index of its state (`read_n`); a state
    /// for each group of two readings or more and each class.
    read_groups: Frame.RunTable(u32) = .empty,
    read_gi: std.ArrayList(u32) = .empty,
    read_ci: std.ArrayList(u32) = .empty,
    read_keep: std.ArrayList(bool) = .empty,
    read_n: std.ArrayList(u32) = .empty,
    read_states: std.ArrayList(Frame.ReadGroup) = .empty,
    read_class_states: std.ArrayList(Frame.ReadClass) = .empty,
    /// The set of atoms that `Frame.cellAtoms` keeps while it removes the
    /// repeats of a cell's state, by their places: a table of its own, so
    /// that it and `uniq_seen` do not let go of each other's.
    cell_seen: Frame.RunTable(void) = .empty,
    /// The ranges of a version that each atom is in, by the place of its
    /// first copy (`Frame.tagPaths`): one table for the module, cleared for
    /// each version.
    tag_count: Frame.RunTable(u32) = .empty,
    /// The most bytes that the walk filled each table and list above with,
    /// and the duplicate test's (`share`), in the order of `Frame.Scratch`
    /// (`Frame.heldScratch`): their memory stays, so the walk counts each at
    /// its largest (kernel §8, *What is counted*).
    scratch_peak: [Frame.scratch_kinds]u64 = @splat(0),
    /// The scratch of `Frame.runsShare`, the one duplicate test of a set of
    /// runs: one table for the module, cleared for each test.
    share: Frame.ShareScratch = .{},
    in: *const Source.Input,
    bir: *const Bir,
    tags: []const Inst.Tag,
    datas: []const Inst.Data,
    tokens: []const u32,
    names: Names,
    shared: *const Shared,
    /// The build's markup type, when it has one (`Options.markup_type`).
    markup_type: ?MarkupType = null,
    /// `Options.markup_reached`.
    markup_reached: bool = true,
    /// `Options.kept_lets`.
    kept_lets: []const u32 = &.{},
    /// `Options.handlers_at_event`.
    handlers_at_event: []const u32 = &.{},
    /// `Options.holes_once`.
    holes_once: []const u32 = &.{},
    /// `Options.hands_own`.
    hands_own: []const []const u8 = &.{},
    /// `Options.not_total_calls`.
    not_total_calls: []const u32 = &.{},
    /// Per instruction, whether it is a `markup` root that is the whole body
    /// of a function its module names only as a program's `view`
    /// (`viewRoot`), made once.
    view_roots: ?[]bool = null,
    /// Per declaration, whether `viewRoots` reads it as a view's root by
    /// fact 1 (b), with no entry of its module naming it (`Published.views`).
    view_absent: ?[]bool = null,
    /// Per instruction, whether it is the value of a field of an entry's
    /// record whose type answers markup (`viewRoots`).
    view_fields: ?[]bool = null,
    /// `Options.schema_graph`.
    schema_graph: ?*const SchemaGraph = null,
    /// Per definition, whether its decoding runs answer what their workers
    /// build (`SchemaGraph.buildsFresh`), read once each.
    builds_fresh: Loc.FastMap([2]u32, bool) = .empty,
    /// `typeAtRead` in progress: `ctorArgType` reads the BIR's terms.
    read_ctor_terms: bool = false,
    /// `typeAtRead`'s readings, by type and location.
    typed_at: Loc.FastMap([2]u32, Var.Optional) = .empty,
    /// `Options.library`.
    library: bool = false,
    /// Whether the walk read `library` where its value changes what the
    /// walk finds (`Result.library_read`).
    library_read: bool = false,
    /// `Options.deps`.
    deps: []const u32 = &.{},
    /// `Options.platform`.
    platform: []const bool = &.{},
    /// `Options.imported`.
    imported: bool = false,
    /// Per construction of a constructor of the module, by its instruction
    /// (the call `C a…`, or a bare `C` handed to a call): whether every walk
    /// that reached it saw it given up to a command's send (kernel §6.13, *A
    /// message a command builds*, fact 2; `Frame.noteCmdSite`). One walk
    /// that did not makes it false for good. Per instruction: 0 no walk
    /// reached it, 1 given up, 2 not, 3 given up at every location of the
    /// constructor's argument but those `cmd_bad` names.
    cmd_sites: []u8 = &.{},
    /// Per construction with `cmd_sites` 3: the label paths, from the
    /// constructor's argument, where a command's work answers a cell that
    /// is not its own to give up (`Frame.noteCmdWork`).
    /// Per instruction, as `cmd_sites`.
    cmd_bad: [][]const []const u64 = &.{},
    /// Per declaration of the module, the one instruction that names it
    /// (`.top`), or `none` where none or more than one does
    /// (`soleReference`); made when first asked for.
    sole_refs: ?[]u32 = null,

    places: Place.Table = .{},
    account: Ids.Account = .{ .allowance = std.math.maxInt(u32) },
    adapter: Source.Adapter = undefined,
    loc: Loc.Table = undefined,
    prepass: Facts.Prepass = undefined,
    var_place: PlaceId = undefined,

    next_frame: u32 = 1,
    /// A walk of one arm of a declaration's body (kernel §6 rule 7, *A
    /// callee's arms*): the body's `case` and the arm that the walk takes
    /// (`Frame.caseOf`); `none` while no such walk runs.
    only_arm: [2]u32 = .{ none, none },
    /// The lambdas and local functions that a walk of one arm solved
    /// (`Frame.solveCodes`): their contracts are forgotten after it, so the
    /// walk of the whole body solves each from the start, as before.
    arm_codes: std.ArrayList(u32) = .empty,
    /// A walk of the runs of a declaration that answer one constructor of
    /// its `Result` or `Maybe` answer (kernel §6 rule 7, *A callee's
    /// answers*): its ordinal (`Frame.caseOf`, `Frame.eval`'s `let`);
    /// `arm_any` while no such walk runs.
    only_ans: u16 = Contract.arm_any,
    /// Per instruction of the module, a column: for one of the body's tail
    /// (the body, a `let`'s answer, an arm of a `case` there), the
    /// constructors a run through it can answer, bit `k` for ordinal `k`,
    /// with `ans_mark` (`ansMask`); 0 for any other. Filled for the walks of
    /// `only_ans` alone.
    ans_can: []u8 = &.{},
    /// The instructions whose `ans_can` is set, to clear them.
    ans_set: std.ArrayList(u32) = .empty,
    /// The next match of a list pattern whose parts are apart (`Frame.listParts`,
    /// kernel §4.4): one for each run of its binding in the module's walks.
    next_match: u32 = 0,
    /// Per local of the module: its value and its frame, while its declaration is walked.
    lv: []Frame.Val = &.{},
    lframe: []u32 = &.{},
    /// Per local of the module: the frame whose `let` binds it, set where
    /// that frame enters the `let` (`Frame.enterLet`). A local that a frame
    /// names before it is bound is the frame's own (a later binding of its
    /// own `let`) or a capture (a later binding of an enclosing frame's).
    lbinder: []u32 = &.{},
    /// Per local of the module: the binding of a local function, or of a
    /// value whose right side is a lambda (a code binding), or `none`.
    lcode: []u32 = &.{},
    /// Per local of the module: the cyclic group of code bindings that it is
    /// in, an index of `groups`, or `none`.
    lgroup: []u32 = &.{},
    /// Per local of the module: scratch for `Frame.findGroups`, `none` outside it.
    lindex: []u32 = &.{},
    /// The cyclic groups of code bindings: their bindings, in written order.
    groups: std.ArrayList([]const u32) = .empty,
    /// Per `let` instruction: its code bindings and groups are known.
    let_seen: std.DynamicBitSetUnmanaged = .{},
    /// Per code instruction: a walk named the code while its rounds ran
    /// (`Frame.memberValue`), so its contract so far was read.
    recalled: []bool = &.{},
    /// Per instruction: the contract of the lambda or local function there.
    code_contract: []?*const Contract.Contract = &.{},
    /// Per instruction: the locals that the code there captured in its last
    /// walk, in the order of its contract's parameters after its own.
    code_caps: [][]const u32 = &.{},
    contracts: []?*const Contract.Contract = &.{},
    /// Per declaration: its last walk gave up, so it must publish no contract (kernel §3.3; asserted at `publish`).
    failed_decl: []bool = &.{},
    /// The contracts of a group whose rounds run (`solveGroup`,
    /// `Frame.solveCodes`): a fresh cell of one of them is named by the call
    /// alone (`Frame.freshAtom`), so the rounds settle (kernel §4.2).
    drafts: Loc.FastMap(usize, void) = .empty,
    /// The allocation sites of this module's contracts: a small number for
    /// each site name, the same in each round (`siteId`).
    sites: Loc.FastMap(u64, u16) = .empty,
    state: []State = &.{},
    worded_done: []bool = &.{},
    readers: []?Contract.Reader = &.{},
    spread_root: std.DynamicBitSetUnmanaged = .{},
    lines: std.ArrayList(Line) = .empty,
    limits: std.ArrayList(Limit) = .empty,
    /// A capture of a field path is read where its closure is made (kernel
    /// §6 rule 3, *A field path a closure captures*): an application's
    /// module, whose records the lowering writes in place. Not core's or a
    /// platform's, whose closures read their captures where they run.
    eager_ok: bool = false,
    /// Per declaration: its body has markup, whose lowering can evaluate a
    /// closure where it renders (§6.12): no capture of it is read early.
    has_markup: []bool = &.{},
    /// The rows of the reads `eager_ok` makes (`Result.eager`), each once.
    eager_rows: std.ArrayList(OwnHoists.Read) = .empty,
    /// Per captured field path, by the read instruction that stands for it
    /// (`Frame.eagerCapture`): every read instruction of the same local and
    /// fields in the text of the code that captures it, each a row.
    eager_alias: std.ArrayList([2]u32) = .empty,
    /// Per declaration: its body reaches JavaScript (`reachesJs`).
    js: []bool = &.{},
    /// Per declaration that reaches JavaScript: the callee that its first
    /// edge that counts names, or, for one that reaches it through a
    /// wordless declaration of this module, that declaration; `no_via`
    /// where the edge names none (a codec, another module's derived row).
    /// For the message of `worded_body_calls_javascript`.
    js_via: [][2]u32 = &.{},
    /// Per declaration: whether the edge that `js_via` names counts because
    /// the checker cannot see the code (a row with no contract, one that
    /// casts, a codec), not because it is JavaScript.
    js_unseen: []bool = &.{},
    /// Per declaration with parameters whose walk keeps its own facts
    /// (`own_track`): the walk's contract of what its body does itself
    /// (`Frame.ownContract`; kernel §6 rule 10, *What a worded body that
    /// reaches JavaScript does itself*), or null.
    own_walks: []?*const Contract.Contract = &.{},
    /// Per lambda or local function, by its instruction, as `own_walks`.
    code_own: []?*const Contract.Contract = &.{},
    /// Whether a walk of the module keeps its own facts (`own_track`): it
    /// is not `Js`, it has a worded declaration with a body, and its bodies
    /// are read for JavaScript (`Options.rows`).
    own_module: bool = false,
    /// Per declaration, where `own_module`: a worded declaration with a
    /// body, or one of the module that such a body names, at any depth
    /// (`ownDecls`). Only their walks keep their own facts.
    own_decls: []bool = &.{},
    /// Per instruction, where the module's bodies are read for JavaScript
    /// (`Options.rows`): a call or method call at it that a finished frame
    /// applied (`Frame.judgeJsSites`), and whether one of those walks found
    /// that what it can see reaches the frame's contract (kernel §6 rule
    /// 10). Empty elsewhere, and then nothing is kept.
    js_seen: std.DynamicBitSetUnmanaged = .{},
    js_dirty: std.DynamicBitSetUnmanaged = .{},
    /// The worded declarations whose walk found what their words do not
    /// say (`falseWord`, kernel §6 rule 10), at each one's name.
    false_words: std.ArrayList(Limit) = .empty,
    /// The worded declarations outside core whose body reaches JavaScript
    /// (kernel §6 rule 10, *A worded body of a platform does not reach
    /// JavaScript*, amended 2026-12-25), at each one's name.
    js_words: std.ArrayList(Limit) = .empty,
    /// The declaration whose budget or walk first met a type past the
    /// layout limit (`Loc.Table.over`), for the limit line's position.
    over_decl: ?u32 = null,
    /// By declaration: its position in the recursive group whose order
    /// `groupOrder` makes, else `none`.
    group_pos: []u32 = &.{},
    /// The steps that the declaration in work took so far, over all of its
    /// walks (`Frame.tick`), and whether it passed `max_walk_steps` (kernel
    /// §8). One budget for each declaration: every round of its group, the
    /// entry's fixed point and every other loop that no memo bounds count
    /// against it (`decl_steps`).
    steps: u64 = 0,
    steps_over: bool = false,
    /// A declaration of the module passed its budget: no other is walked.
    module_over: bool = false,
    /// The units that every walk of the module did so far, of every
    /// declaration and round (`Frame.tick`, `Frame.charge`). With the
    /// location table's (`Loc.Table.units`) they count against
    /// `module_budget` (kernel §8).
    module_units: u64 = 0,
    /// The module's instructions and its budget (`earnedUnits`,
    /// `moduleBudget`).
    module_size: usize = 0,
    module_budget: u64 = std.math.maxInt(u64),
    /// Per derived row of this module: its answer (`rowInfo`), and the walk
    /// it was found in (`gen`); and per row, scratch of `rowInfo`.
    row_info: []RowInfo = &.{},
    row_gen: []u32 = &.{},
    row_slot: []u32 = &.{},
    row_slot_gen: []u32 = &.{},
    gen: u32 = 1,
    /// Per declaration: an answer of `rowInfo` kept now read its contract.
    row_read: std.DynamicBitSetUnmanaged = .{},
    /// The places and steps of the place graph counted so far (`chargePlaces`).
    place_records: u64 = 0,
    /// The adapter's `var_work` counted so far (`chargePlaces`).
    var_records: u64 = 0,
    /// Per declaration: the steps that its walks took so far, in every round.
    decl_steps: []u64 = &.{},
    /// Per declaration: its budget (`declBudget`).
    decl_budget: []u64 = &.{},
    /// The budget of the declaration in work.
    decl_limit: u64 = max_walk_steps,
    /// How deep the evaluation of nested expressions is now, in every frame
    /// (`Frame.eval`, `max_eval_depth`).
    eval_depth: u32 = 0,
    /// Per instruction: what it earns (`earnedUnits`), but for its layout.
    inst_earn: []u64 = &.{},
    /// Per declaration: a walk of it gave up or passed its steps, so some
    /// of its instructions may not have been evaluated (`checkCovered`).
    incomplete: []bool = &.{},
    /// In safe builds, per instruction: a walk evaluated it, or a rule
    /// accounted for it (`Frame.noteWalked`; `checkCovered`).
    walked: std.DynamicBitSetUnmanaged = .{},
    /// In safe builds, per instruction: a walk judged the evidence of its
    /// dispatch site (`Frame.evidenceAt`; `checkCovered`).
    judged: std.DynamicBitSetUnmanaged = .{},
    /// In safe builds, per instruction: a walk asked whether its effect
    /// site is a switch point (`Frame.switchPoint`; `checkCovered`).
    routed: std.DynamicBitSetUnmanaged = .{},
    /// Each refusal line by its instruction, cause and detail: its index in `lines` (`addRefusal`).
    refusals: Loc.FastMap(RefusalKey, u32) = .empty,
    /// The read that each `later_use` detail names (`useText`), by the
    /// address of the detail, which a demand keeps as it is: the read the
    /// diagnostic shows (`Refusal.zig`, kernel §14). One for each such detail
    /// made, outside every walk's bound: it is the text of a refusal.
    use_reads: std.AutoHashMapUnmanaged(usize, u32) = .empty,

    /// Whether the declaration in work passed its own budget, or the module
    /// passed its own (kernel §8).
    /// Whether no other declaration of the module is walked: one passed
    /// the budget, or a type passed the layout limit (kernel §8). Either way
    /// the module authorises no write and publishes no contract, so a walk
    /// would find nothing that is used (research report 131).
    fn stopped(m: *const Mod) bool {
        return m.module_over or m.loc.over.items.len != 0;
    }

    /// What a check of a safe build that counts no work (kernel §9) leaves
    /// as it found: the walk's and the location table's counts, and the
    /// table itself, which the check may read and may not build
    /// (`Loc.Table.no_fill`). So a safe build reaches a release build's
    /// verdicts, its limits and budgets included.
    pub const Quiet = struct { steps: u64, module_units: u64, loc_units: u64, over: bool, held_over: u64, held_new: u64, held_done: u64 };

    pub fn quiet(m: *Mod) Quiet {
        m.loc.no_fill += 1;
        return .{ .steps = m.steps, .module_units = m.module_units, .loc_units = m.loc.units, .over = m.steps_over, .held_over = m.held_over, .held_new = m.held_new, .held_done = m.held_done };
    }

    pub fn loud(m: *Mod, q: Quiet) void {
        m.steps = q.steps;
        m.module_units = q.module_units;
        m.loc.units = q.loc_units;
        m.steps_over = q.over;
        m.held_over = q.held_over;
        m.held_new = q.held_new;
        m.held_done = q.held_done;
        m.loc.no_fill -= 1;
    }

    pub fn overBudget(m: *const Mod) bool {
        return m.held_over != 0 or m.steps > m.decl_limit or m.module_units +| m.loc.units > m.module_budget;
    }

    /// A walk of declaration `di` begins: its budget, what it spent before.
    /// The location table's work counts against the module alone: the table
    /// keeps what it built for every declaration, so which declaration
    /// builds a layout or a projection first depends on their order (the
    /// review of research report 138).
    fn beginDecl(m: *Mod, di: u32) void {
        m.steps = m.decl_steps[di];
        m.decl_limit = m.decl_budget[di];
        m.steps_over = m.overBudget();
    }

    /// A walk of declaration `di` ends: what it spent, for its next walk.
    fn endDecl(m: *Mod, di: u32) void {
        m.decl_steps[di] = m.steps;
        m.decl_limit = max_walk_steps;
        if (m.over_decl == null and m.loc.over.items.len != 0) m.over_decl = di;
    }

    /// The budget of declaration `di` (kernel §8): `decl_floor`, what its
    /// instructions earn (`earnedUnits`), and `layout_units` for each
    /// entry of the layout of each of them that a walk evaluates; at most
    /// `max_walk_steps`. It depends on the declaration's own instructions
    /// alone. What its layouts earn is added to the module's budget, which
    /// `earnedUnits` gave the floor and the rest of. Each declaration's is
    /// made before any walk (`checkModule`), so the module's budget does
    /// not depend on the order of the walks.
    fn declBudget(m: *Mod, di: u32) Allocator.Error!u64 {
        const d = m.bir.decls[di];
        var e: u64 = decl_floor;
        var lay: u64 = 0;
        for (d.inst_start.int()..d.inst_end.int()) |i| {
            e +|= m.inst_earn[i];
            if (!m.evaluated(@intCast(i))) continue;
            // The location table's work past the cap of every module: the
            // module passes its budget whatever the rest earns, so no more
            // of it is done (research report 145: each reference to a wide
            // value that the type check copied is read whole).
            if (m.loc.units > module_cap) break;
            const l = try m.loc.layoutOf(try m.budgetPlace(d, @intCast(i)));
            lay +|= layout_units *| m.loc.layouts.items[l].len;
        }
        m.module_budget = @min(m.module_budget +| lay, module_cap);
        return @min(e +| lay, max_walk_steps);
    }

    /// The place whose layout instruction `i` of declaration `d` earns for
    /// (`declBudget`): the place of the value that its walk makes. A
    /// reference to a local is the local's value (`Frame.evalInner`,
    /// `.local`), whose place is the local's. The reference's own type is an
    /// instance of the local's, a copy that the type check made for this
    /// reference alone, and reading each instance of a wide record whole
    /// cost the square of its width (research report 145).
    fn budgetPlace(m: *Mod, d: Bir.Decl, i: u32) Allocator.Error!PlaceId {
        if (m.tags[i] == .local and m.typeOfLocal(d, m.datas[i].lhs) != .none) return m.placeOfLocal(d, m.datas[i].lhs);
        return m.placeOfInst(i);
    }

    /// Whether instruction `i` is one that a walk evaluates: it earns `inst_units`.
    fn evaluated(m: *const Mod, i: u32) bool {
        return m.inst_earn[i] == inst_units;
    }

    /// The limit line of a type past the layout limit (`Loc.Table.over`):
    /// it names the first type cut and the declaration that met it, and
    /// points at the type's declaration when this module declares it, else
    /// at the declaration's name.
    fn overLimit(m: *Mod) Allocator.Error!Limit {
        const module_name = m.names.module_names[m.in.module];
        const p = m.loc.over.items[0];
        var token: ?u32 = if (m.over_decl) |di| m.bir.decls[di].name_token else null;
        const what: []const u8 = switch (m.places.kind(p)) {
            .ctor => blk: {
                const head = m.places.head(p);
                if (head < m.in.types.entries.len) {
                    const e = m.in.types.entries[head];
                    if (e.module.int() == m.in.module) token = m.bir.decls[e.decl.int()].name_token;
                }
                break :blk try std.fmt.allocPrint(m.arena, "`{s}`", .{m.names.type_name(m.names.ctx, head)});
            },
            .record => "a record",
            .tuple => "a tuple",
            .list => "a list",
            .dict => "a dictionary",
            .closure => "a function",
            .ref, .@"opaque", .host, .@"var", .cross => "a type",
        };
        const by: []const u8 = if (m.over_decl) |di| try std.fmt.allocPrint(m.arena, ", met by `{s}`", .{m.names.declName(m.in.module, di)}) else "";
        return .{
            .text = try std.fmt.allocPrint(m.arena, "limit {s}: a type has more than {d} locations (a location for each path of labels through it): {s}{s}, so the checker judges no write of the module", .{ module_name, Loc.max_layout_entries, what, by }),
            .token = token,
        };
    }

    /// A limit line of declaration `di`, at its name.
    fn declLimit(m: *Mod, di: u32, text: []const u8) Allocator.Error!void {
        try m.limits.append(m.arena, .{ .text = text, .token = m.bir.decls[di].name_token });
    }

    /// The limit line of declaration `di` past a budget: the declaration's
    /// or the module's, whichever it passed.
    fn budgetLine(m: *Mod, di: u32, what: []const u8) Allocator.Error![]const u8 {
        const name = m.names.declName(m.in.module, di);
        if (m.held_over != 0) return std.fmt.allocPrint(m.arena, "limit {s}: the walk{s} holds more than {d} bytes (its values, their arms and parts, its roots and their entries, its atoms), so the checker judges no write of the module", .{ name, what, held_limit });
        if (m.module_units +| m.loc.units <= m.module_budget and m.decl_steps[di] > m.decl_budget[di]) {
            if (m.decl_budget[di] == max_walk_steps) return std.fmt.allocPrint(m.arena, "limit {s}: the walk{s} took more than {d} steps (a function or a value that it reaches by many paths), so the checker judges no write of the module", .{ name, what, max_walk_steps });
            return std.fmt.allocPrint(m.arena, "limit {s}: the walk{s} took more than {d} units of work (what the declaration earns), so the checker judges no write of the module", .{ name, what, m.decl_budget[di] });
        }
        return moduleLimitText(m.arena, name, m.module_budget, m.module_size);
    }

    /// What the module's instructions earn of its budget (kernel §8): each
    /// instruction that a walk evaluates earns `inst_units`, each of a type
    /// or a schema's plan `type_units`, and each of a literal what the walk
    /// of the literal can cost: `literal_units`, and `pair_units` for each
    /// pair of two lists of the literal (`deriveLinear` tests each pair of the
    /// cells of a value). So a literal does not earn what the walk of a
    /// function over a large type costs, and its elements cannot pay for the
    /// walks of other declarations (research report 136). One pass in the
    /// order of the instructions: the elements of a construction are lowered
    /// before it, and one that is not (none is, today) makes the
    /// construction no literal, which only earns more.
    fn earnedUnits(m: *Mod) Allocator.Error!u64 {
        const n = m.tags.len;
        // Per instruction: the lists of literals in it, its cells; 0 for
        // one that is no construction.
        const cells = try m.gpa.alloc(u32, n);
        defer m.gpa.free(cells);
        @memset(cells, 0);
        var lit = try std.DynamicBitSetUnmanaged.initEmpty(m.gpa, n);
        defer lit.deinit(m.gpa);
        m.inst_earn = try m.gpa.alloc(u64, n);
        @memset(m.inst_earn, 0);
        for (0..n) |i| {
            const d = m.datas[i];
            var kids: Kids = .{};
            const literal = switch (m.tags[i]) {
                .int, .float, .char, .string, .chunk, .unit, .ctor, .ext_ctor => true,
                .tuple, .list, .interp => kids.all(&lit, cells, i, m.bir.extraSlice(Bir.inlineRange(d), Inst.Index)),
                .record => blk: {
                    var all = true;
                    for (m.bir.extraSlice(Bir.inlineRange(d), Bir.Field)) |fd| all = kids.add(&lit, cells, i, fd.value.int()) and all;
                    break :blk all;
                },
                .call => blk: {
                    const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(d.rhs)), Inst.Index);
                    if (d.lhs < i and (m.tags[d.lhs] == .ctor or m.tags[d.lhs] == .ext_ctor)) break :blk kids.all(&lit, cells, i, args);
                    // `-1` is a call of `Basics.negate` (`Lower`).
                    // Its callee, a reference, earned `inst_units`: it is
                    // part of the literal, and earns `literal_units`.
                    if (!(d.lhs < i and args.len == 1 and args[0].int() < i)) break :blk false;
                    if (!(m.tags[args[0].int()] == .int or m.tags[args[0].int()] == .float) or !m.isNegate(d.lhs)) break :blk false;
                    if (!lit.isSet(d.lhs)) {
                        lit.set(d.lhs);
                        m.inst_earn[d.lhs] = literal_units;
                    }
                    break :blk true;
                },
                // Any other instruction is not a literal.
                .local, .top, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .ext_value, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .record_update, .field_access, .tuple_index, .method_call, .type_dispatch, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => false,
            };
            if (literal) {
                lit.set(i);
                cells[i] = kids.cells +| @intFromBool(m.tags[i] == .list);
                m.inst_earn[i] = literal_units +| pair_units *| (pairs(cells[i]) -| kids.pairs);
                continue;
            }
            // A construction that is no literal still brings the cells of
            // the literals in it together, and the walk tests their pairs.
            // It hands its cells on: a list of such constructions brings
            // theirs together again.
            if (kids.cells != 0) {
                cells[i] = kids.cells +| @intFromBool(m.tags[i] == .list);
                m.inst_earn[i] = pair_units *| (pairs(cells[i]) -| kids.pairs);
            }
            m.inst_earn[i] +|= switch (m.tags[i]) {
                .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target => type_units,
                // A `via` is a function that a walk evaluates (kernel §6.14).
                .schema_via => inst_units,
                .local, .top, .ctor, .import_value, .import_ctor, .qualified, .qualified_ctor, .ext_value, .ext_ctor, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .int, .float, .char, .string, .chunk, .interp, .unit, .tuple, .list, .record, .record_update, .field_access, .tuple_index, .call, .method_call, .type_dispatch, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => inst_units,
            };
        }
        var earned: u64 = 0;
        for (m.inst_earn) |e| earned +|= e;
        // Each value declaration may do `decl_floor` (`declBudget`).
        for (m.bir.decls) |d| if (d.kind.isValue()) {
            earned +|= decl_floor;
        };
        return earned;
    }

    /// The elements of a construction that `earnedUnits` reads: their cells,
    /// and the pairs of them that each element earned already.
    const Kids = struct {
        cells: u32 = 0,
        pairs: u64 = 0,

        /// Whether element `e` of instruction `i` is a literal lowered
        /// before it. The cells of the literals in it, at any depth, are the
        /// construction's too, whether or not it is a literal: every element
        /// is read.
        fn add(k: *Kids, lit: *const std.DynamicBitSetUnmanaged, cells: []const u32, i: usize, e: u32) bool {
            if (!(e < i)) return false;
            k.cells +|= cells[e];
            k.pairs +|= pairs(cells[e]);
            return lit.isSet(e);
        }

        fn all(k: *Kids, lit: *const std.DynamicBitSetUnmanaged, cells: []const u32, i: usize, items: []const Inst.Index) bool {
            var every = true;
            for (items) |it| every = k.add(lit, cells, i, it.int()) and every;
            return every;
        }
    };

    /// The pairs of `n` cells.
    fn pairs(n: u32) u64 {
        const x: u64 = n;
        return x * (x -| 1) / 2;
    }

    /// Whether instruction `callee` names `Basics.negate`.
    fn isNegate(m: *const Mod, callee: u32) bool {
        const t = m.calleeOf(callee) orelse return false;
        if (t[0] >= m.names.module_names.len) return false;
        return std.mem.eql(u8, m.names.module_names[t[0]], "Basics") and std.mem.eql(u8, m.names.declName(t[0], t[1]), "negate");
    }

    // ---- types ------------------------------------------------------------------

    pub fn placeOf(m: *Mod, v: Var.Optional) Allocator.Error!PlaceId {
        // Each place and step that the place graph adds is work of the
        // module (kernel §8).
        defer m.chargePlaces();
        return m.adapter.placeOfVar(v) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            // A type past a limit of the place graph: it holds anything.
            else => blk: {
                m.account.failed = null;
                break :blk m.var_place;
            },
        };
    }

    /// Count the places and steps that the place graph added since the last
    /// count against the module's budget (kernel §8): each costs about
    /// what a call of a walk costs (`call_units`), measured on the shapes
    /// of research report 130.
    fn chargePlaces(m: *Mod) void {
        const now = @as(u64, m.places.count()) + m.places.step_tab.list.len;
        if (std.debug.runtime_safety and m.loc.no_fill != 0 and (now != m.place_records or m.adapter.var_work != m.var_records))
            std.debug.panic("ownership: a check that counts no work built a place (kernel §9)", .{});
        m.loc.units +|= (now -| m.place_records) *| call_units;
        m.place_records = now;
        // Each store variable that the adapter closed, and each field of a
        // record it read, is work too, whether or not it
        // added a place: two instances of one wide record type add one
        // place, and each is read whole (research report 145).
        m.loc.units +|= (m.adapter.var_work -% m.var_records) *| var_units;
        m.var_records = m.adapter.var_work;
    }

    pub fn typeOfInst(m: *const Mod, inst: u32) Var.Optional {
        return if (inst < m.in.inst_type.len) m.in.inst_type[inst] else .none;
    }

    pub fn typeOfLocal(m: *const Mod, d: Bir.Decl, local: u32) Var.Optional {
        const l = d.locals_start + local;
        return if (l < m.in.local_type.len) m.in.local_type[l] else .none;
    }

    pub fn placeOfInst(m: *Mod, inst: u32) Allocator.Error!PlaceId {
        return m.placeOf(m.typeOfInst(inst));
    }

    pub fn placeOfLocal(m: *Mod, d: Bir.Decl, local: u32) Allocator.Error!PlaceId {
        return m.placeOf(m.typeOfLocal(d, local));
    }

    pub fn fnType(m: *const Mod, v: Var.Optional) ?TypeStore.Structure.Func {
        const t = v.unwrap() orelse return null;
        return switch (m.in.store.resolvedContent(t)) {
            .structure => |s| switch (s) {
                .func => |f| f,
                else => null,
            },
            else => null,
        };
    }

    /// Whether a value of type `v` is the build's markup: an application of
    /// the type the manifest names (`Options.markup_type`). The type is the
    /// platform's row; no declaration is read by its name (kernel §6.11).
    pub fn isMarkup(m: *const Mod, v: Var.Optional) bool {
        const mt = m.markup_type orelse return false;
        const t = v.unwrap() orelse return false;
        switch (m.in.store.resolvedContent(t)) {
            .structure => |s| switch (s) {
                .app => |a| {
                    const id = a.type.int();
                    if (id >= m.in.types.entries.len) return false;
                    const e = m.in.types.entries[id];
                    const markup = e.package == .platform and e.module_name == mt.module and e.name == mt.name;
                    // The key of a module that cannot reach the markup
                    // type's module names no markup setting: its walk
                    // reads none (`Options.markup_reached`).
                    if (std.debug.runtime_safety and markup and !m.markup_reached) std.debug.panic("ownership: a walk read the markup type in a module whose cache key names no markup setting", .{});
                    return markup;
                },
                else => return false,
            },
            else => return false,
        }
    }

    /// Whether a value of type `v` is what a `view` answers: markup, or a
    /// record or tuple with markup in it whose other parts hold no cell
    /// (`Tea.Document`'s title and body). The runtime renders such a value
    /// whole, and keeps none of it (`boundary.md` §9.4.8).
    pub fn isView(m: *Mod, v: Var.Optional, depth: u32) Allocator.Error!bool {
        if (m.isMarkup(v)) return true;
        if (depth >= 4) return false;
        const t = v.unwrap() orelse return false;
        const store = m.in.store;
        const parts: []const Var = switch (store.resolvedContent(t)) {
            .structure => |s| switch (s) {
                .tuple => |r| store.vars(r),
                .record => |rec| blk: {
                    // A closed record: its fields, with no extension.
                    switch (store.resolvedContent(rec.ext)) {
                        .structure => |es| if (es != .empty_record) return false,
                        else => return false,
                    }
                    const fs = store.fields(rec.fields);
                    const out = try m.walk_arena.allocator().alloc(Var, fs.len);
                    for (out, fs) |*o, fld| o.* = fld.value;
                    break :blk out;
                },
                else => return false,
            },
            else => return false,
        };
        var markup = false;
        for (parts) |p| {
            if (try m.isView(p.toOptional(), depth + 1)) {
                markup = true;
            } else if (m.loc.layouts.items[try m.loc.layoutOf(try m.placeOf(p.toOptional()))].len != 0) return false;
        }
        return markup;
    }

    /// Whether a function parameter of type `v` is the runtime's `send`: an
    /// alias with the word `sender` (`pub sender type alias Send msg = msg →
    /// ⊤`, ownership-v2.md §2.13.5), which a platform puts on it. The word
    /// is the row; no name is read (kernel §6.11).
    pub fn isSender(m: *const Mod, v: Var.Optional) bool {
        const t = v.unwrap() orelse return false;
        const store = m.in.store;
        switch (store.content(store.find(t))) {
            .alias => |a| {
                const id = a.type.int();
                if (id >= m.in.types.entries.len) return false;
                const e = m.in.types.entries[id];
                if (e.package == .app) return false;
                return m.aliasIsSender(.{ e.module.int(), e.decl.int() }, 0);
            },
            else => return false,
        }
    }

    /// Whether the type alias at `t` has the word `sender`, or is an alias of
    /// one that has it (`Cmd.Send msg = Browser.Send msg`): its body is a
    /// reference to another alias, followed to the declaration.
    fn aliasIsSender(m: *const Mod, t: [2]u32, depth: u32) bool {
        if (depth > 8 or t[0] >= m.in.birs.len) return false;
        const owner = m.in.birs.at(t[0]);
        if (t[1] >= owner.declCount()) return false;
        const d = owner.declAt(t[1]);
        if (d.own_kind == .sender) return true;
        var body = (d.annotation.unwrap() orelse return false).int();
        if (owner.instTag(@fromBackingInt(body)) == .type_app) body = owner.instData(@fromBackingInt(body)).lhs;
        const data = owner.instData(@fromBackingInt(body));
        return switch (owner.instTag(@fromBackingInt(body))) {
            .type_top => m.aliasIsSender(.{ t[0], data.lhs }, depth + 1),
            .ext_type => if (data.lhs < m.in.provenance.len) (if (m.provenanceOf(data.lhs).typeDecl(data.rhs)) |td| m.aliasIsSender(.{ data.lhs, td.int() }, depth + 1) else false) else false,
            // Any other type is not an alias of a sender.
            .local, .top, .ctor, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .ext_value, .ext_ctor, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_import, .type_qualified, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .int, .float, .char, .string, .chunk, .interp, .unit, .tuple, .list, .record, .record_update, .field_access, .tuple_index, .call, .method_call, .type_dispatch, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => false,
        };
    }

    pub fn ctorStep(m: *Mod, ordinal: u32, k: u32) Allocator.Error!Step {
        return m.places.ctorStep(m.gpa, &m.account, ordinal, k) catch |err| switch (err) {
            error.OutOfMemory => error.OutOfMemory,
            else => blk: {
                m.account.failed = null;
                break :blk Step.level;
            },
        };
    }

    pub fn fieldRank(m: *const Mod, s: Bir.SymbolIndex) u32 {
        return m.adapter.rank(m.bir.symbol(s));
    }

    pub fn symbolText(m: *const Mod, s: Bir.SymbolIndex) []const u8 {
        return m.names.interner.slice(m.bir.symbol(s));
    }

    /// The location of a place's own cell.
    pub fn selfLoc(m: *Mod, place: PlaceId) Allocator.Error!u32 {
        return m.loc.selfLoc(place);
    }

    /// Whether a worded source at entry `from` of one layout names cells at
    /// entry `to` of the layout a word puts it in: the same location, or a
    /// wide one above it, which holds every cell below it (a `Js.Value`, or a
    /// type variable, that the result reads as a list of records). A word
    /// that matched the location alone left the locations below it with no
    /// source (kernel §3.4).
    fn holdsAt(m: *const Mod, from: Loc.Entry, to: Loc.Entry) bool {
        return to.loc == from.loc or (from.kind.wide() and m.loc.isPrefix(from.loc, to.loc));
    }

    /// Whether a word that puts the cells at location `from` (of a parameter,
    /// of an element, of a function's answer) in a result of `result`'s place,
    /// whose locations are `res_es`, leaves each cell where a reader of the
    /// result can name it: a location of the result at `from`'s place or a
    /// wide one above it holds them, and, where `from` is wide (its cells can
    /// be at any place below it), the result's place there has no part of no
    /// location (`Loc.holeAt`) unless a wide location of the result holds it
    /// whole. Where not, the location escapes: a cast reads the cells back
    /// from a part where every reader finds `outside` (kernel §6 rule 10,
    /// research report 150).
    fn placedSafely(m: *Mod, result: PlaceId, res_es: []const Loc.Entry, from: Loc.Entry) Allocator.Error!bool {
        var at = false;
        for (res_es) |re| {
            if (re.kind.wide() and m.loc.isPrefix(re.loc, from.loc)) return true;
            if (re.loc == from.loc) at = true;
        }
        if (!at) return false;
        if (!from.kind.wide()) return true;
        return !try m.loc.holeAt(result, from.loc);
    }

    /// Whether a word that puts cells anywhere in a result (`aliased`, an
    /// element no word places) leaves each where a reader can name it: a
    /// wide location of the result at its root holds every one, or the
    /// result has a location and no part of no location.
    fn placedAnywhere(m: *Mod, result: PlaceId, res_es: []const Loc.Entry) Allocator.Error!bool {
        for (res_es) |re| if (re.kind.wide() and re.loc == 0) return true;
        return res_es.len != 0 and !try m.loc.holeBelow(result);
    }

    /// Whether a word that puts a wide location `from` of the place `src`
    /// at the same path of the place `dst` reads it there at another type
    /// (`returned a → b`): a cast, which a caller can fill in with a type
    /// that hides its cells (`Contract.casts`, research report 150).
    ///
    /// The place graph has one place for every type variable (`a` and `b`
    /// are one place), so two equal places are no proof of one type: the
    /// types (`src_ty`, `dst_ty`, the parameter's and the result's at the
    /// place of the word) must be one type as well, the same variable or the
    /// same structure of the same types (`sameType`). A type the test cannot
    /// name (`null`) is another type: the pessimistic side, a cast. Before
    /// research report 151 the places alone were compared, and `returned a →
    /// b` was no cast: a caller that filled both variables with `List Int`
    /// read the row as an identity, and an answer `[a]` hid the argument at
    /// an `Int` element.
    fn castsAt(m: *Mod, src: PlaceId, dst: PlaceId, src_ty: ?Var, dst_ty: ?Var, from: Loc.Entry) Allocator.Error!bool {
        if (!from.kind.wide()) return false;
        const a = (try m.loc.placeAt(src, from.loc)) orelse return true;
        const b = (try m.loc.placeAt(dst, from.loc)) orelse return true;
        if (a != b) return true;
        const st = (try m.typeAt(src_ty, from.loc)) orelse return true;
        const dt = (try m.typeAt(dst_ty, from.loc)) orelse return true;
        return !m.sameType(st, dt, 0);
    }

    /// The type at location `loc` of a value of type `v`: its labels read
    /// one by one through an element (`elemType`), a tuple's index or a
    /// record's field. Any other label (a constructor's argument, a cell's
    /// contents, a row, a cycle's level), or a type that has no part there,
    /// is `null`: no type the test can name.
    pub fn typeAt(m: *Mod, v: ?Var, loc: u32) Allocator.Error!?Var {
        var t = v orelse return null;
        if (loc == 0) return t;
        var ls: std.ArrayList(u64) = .empty;
        defer ls.deinit(m.gpa);
        try m.loc.labels(loc, &ls, m.gpa);
        for (ls.items) |w| {
            const l: Loc.Label = @bitCast(w);
            if (l.cyc) return null;
            t = m.typeStep(t, switch (l.kind) {
                .elem => .elem,
                .index => .{ .index = l.payload },
                .field => .{ .field = l.payload },
                .ctor_arg => .{ .ctor_arg = .{ .head = l.head, .ctor = l.payload >> 12, .arg = l.payload & 0xfff } },
                .contents => .contents,
                .row, .member, .env, .slot, .fslot => return null,
            }) orelse return null;
        }
        return t;
    }

    /// One step of `typeAt` and `typeAtPath`: an element, a tuple's index,
    /// a record's field by its rank, a constructor's argument (of the head
    /// the label names, or, with none, of the type's own head), a cell's
    /// contents. `null` where type `t` is no structure or has no such part.
    const TypeStep = union(enum) {
        elem,
        index: u32,
        field: u32,
        ctor_arg: struct { head: ?u32, ctor: u32, arg: u32 },
        contents,
    };

    fn typeStep(m: *Mod, t: Var, step: TypeStep) ?Var {
        const store = m.in.store;
        _, const c = store.resolved(t);
        const st = switch (c) {
            .structure => |x| x,
            .flex, .rigid, .alias, .err => return null,
        };
        return switch (step) {
            .elem => m.elemType(t),
            .index => |i| switch (st) {
                .tuple => |r| blk: {
                    const xs = store.vars(r);
                    break :blk if (i < xs.len) xs[i] else null;
                },
                .unit, .empty_record, .func, .app, .record => null,
            },
            .field => |rank| switch (st) {
                .record => |r| for (store.fields(r.fields)) |fd| {
                    const sym = @backingInt(fd.name);
                    if (sym < m.in.ranks.len and m.in.ranks[sym] == rank) break fd.value;
                } else null,
                .unit, .empty_record, .func, .app, .tuple => null,
            },
            .ctor_arg => |ca| m.ctorArgType(t, ca.head orelse switch (st) {
                .app => |ap| ap.type.int(),
                .unit, .empty_record, .func, .tuple, .record => return null,
            }, ca.ctor, ca.arg),
            // A cell's contents: its one type argument (kernel §13).
            .contents => m.contentsType(t),
        };
    }

    /// Whether `aliased` puts the location `loc` of a parameter of type
    /// `pty` at a type variable of the result (of type `rty`, entries
    /// `res_es`) whose type is not the location's: the word places it at any
    /// place of the result, and a type variable is filled in by the caller,
    /// so the JavaScript can answer it below the variable's place, where the
    /// caller's type has a part of no location (`Contract.casts`). An opaque
    /// result (`Js.array : aliased elements → fresh Value`) is no type
    /// variable: a `Js.Value` is read back as what it was made of
    /// (`Frame.madeOfParts`).
    fn aliasedCasts(m: *Mod, pty: Var, loc: u32, rty: ?Var, res_es: []const Loc.Entry) Allocator.Error!bool {
        for (res_es) |re| {
            if (re.kind != .@"var") continue;
            const a = (try m.typeAt(pty, loc)) orelse return true;
            const b = (try m.typeAt(rty, re.loc)) orelse return true;
            if (!m.sameType(a, b, 0)) return true;
        }
        return false;
    }

    /// The type at the path `path` of a root of type `t` whose own path is
    /// `root` (a path of `Loc.paths`, below it by steps): each step read as
    /// `typeAt` reads a label (an element, a tuple's index, a record's field
    /// by its rank). `null` past any other step, or where the path is not
    /// below `root`.
    pub fn typeAtPath(m: *Mod, t: Var, root: u32, path: u32) ?Var {
        var steps: [32]Step = undefined;
        var k: usize = 0;
        var p = path;
        while (p != root) {
            if (k == steps.len) return null;
            const pp = m.loc.paths.items[p];
            if (pp.depth == 0) return null;
            steps[k] = Step.fromWord(pp.step);
            k += 1;
            p = pp.parent;
        }
        var cur = t;
        while (k > 0) {
            k -= 1;
            const s = steps[k];
            cur = m.typeStep(cur, switch (s.kind) {
                .elem => .elem,
                .index => .{ .index = s.payload },
                .field => .{ .field = s.payload },
                .ctor_arg => blk: {
                    const ca = m.places.ctorArgOf(s);
                    break :blk .{ .ctor_arg = .{ .head = null, .ctor = ca[0], .arg = ca[1] } };
                },
                .contents => .contents,
                .env, .slot, .level, .row => return null,
            }) orelse return null;
        }
        return cur;
    }

    /// The type of a cell's contents, its one type argument (`Ref a`,
    /// `Deferred a`, `Fiber a`), or null.
    fn contentsType(m: *Mod, t: Var) ?Var {
        _, const c = m.in.store.resolved(t);
        switch (c) {
            .structure => |s| switch (s) {
                .app => |ap| {
                    const args = m.in.store.vars(ap.args);
                    return if (args.len == 1) args[0] else null;
                },
                .unit, .empty_record, .func, .tuple, .record => return null,
            },
            .flex, .rigid, .alias, .err => return null,
        }
    }

    /// The type of argument `arg` of constructor `ctor` (its ordinal) of the
    /// type `t`, an application of the custom type `head`: the application's
    /// argument where the declaration writes the constructor's argument as
    /// one of the type's parameters (`Just a` of `Maybe a`, `Node a …` of
    /// `Tree a`); `null` for any other argument, which this test does not
    /// read (the pessimistic side).
    fn ctorArgType(m: *Mod, t: Var, head: u32, ctor: u32, arg: u32) ?Var {
        const store = m.in.store;
        _, const c = store.resolved(t);
        const ap = switch (c) {
            .structure => |s| switch (s) {
                .app => |x| x,
                .unit, .empty_record, .func, .tuple, .record => return null,
            },
            .flex, .rigid, .alias, .err => return null,
        };
        if (ap.type.int() != head or head >= m.in.types.entries.len) return null;
        const e = m.in.types.entries[head];
        if (e.kind != .adt or e.module.int() >= m.in.birs.len) return null;
        const bir = m.in.birs.at(e.module.int());
        const ctors = bir.declCtors(bir.decl(e.decl));
        if (ctor >= ctors.len) return null;
        const cargs = bir.extraSlice(.{ .start = ctors[ctor].args_start, .end = ctors[ctor].args_end }, Inst.Index);
        if (arg >= cargs.len) return null;
        const term = cargs[arg];
        if (bir.instTag(term) != .type_var) return if (m.read_ctor_terms) m.termVar(e.module, term, m.in.store.vars(ap.args), 0) catch null else null;
        const p = Bir.TypeVarInfo.unpack(bir.instData(term).rhs).param;
        if (p == Bir.TypeVarInfo.param_none) return null;
        const xs = store.vars(ap.args);
        return if (p < xs.len) xs[p] else null;
    }

    /// The type that the type term `term` of module `module`'s BIR denotes,
    /// read into this module's store with each of the declaring type's
    /// parameters `var(i)` bound to `env[i]` (`typeAtRead`, `ctorArgType`).
    /// A function, an application of a nominal type, a tuple and the unit are
    /// read; any other term (a record, an alias, a schema's type, a free
    /// variable) gives null: no fact.
    fn termVar(m: *Mod, module: Graph.Index, term: Inst.Index, env_in: []const Var, depth: u32) Allocator.Error!?Var {
        if (depth > 16) return null;
        if (module.int() >= m.in.birs.len) return null;
        // A copy: a read adds variables to the store, whose runs can move.
        const env = try m.gpa.dupe(Var, env_in);
        defer m.gpa.free(env);
        const bir = m.in.birs.at(module.int());
        const store = m.in.store;
        const d = bir.instData(term);
        const tag = bir.instTag(term);
        switch (tag) {
            .type_var => {
                const p = Bir.TypeVarInfo.unpack(d.rhs).param;
                if (p == Bir.TypeVarInfo.param_none or p >= env.len) return null;
                return env[p];
            },
            .type_unit => return try store.fresh(.{ .structure = .unit }, 0),
            .type_fn, .type_tuple => {
                const parts = if (tag == .type_fn) bir.extraSlice(bir.subRange(@fromBackingInt(d.lhs)), Inst.Index) else bir.extraSlice(Bir.inlineRange(d), Inst.Index);
                var vs: std.ArrayList(Var) = .empty;
                defer vs.deinit(m.gpa);
                for (parts) |x| try vs.append(m.gpa, (try m.termVar(module, x, env, depth + 1)) orelse return null);
                if (tag == .type_tuple) return try store.fresh(.{ .structure = .{ .tuple = try store.addVars(vs.items) } }, 0);
                const result = (try m.termVar(module, @fromBackingInt(d.rhs), env, depth + 1)) orelse return null;
                return try store.fresh(.{ .structure = .{ .func = .{ .params = try store.addVars(vs.items), .result = result } } }, 0);
            },
            .type_app, .type_top, .ext_type => {
                const head: Inst.Index = if (tag == .type_app) @fromBackingInt(d.lhs) else term;
                const id = m.in.types.headId(module, bir.instTag(head), bir.instData(head));
                if (id == .none or id.int() >= m.in.types.entries.len) return null;
                const entry = m.in.types.entries[id.int()];
                if (entry.kind != .adt and entry.kind != .foreign) return null;
                const args: []const Inst.Index = if (tag == .type_app) bir.extraSlice(bir.subRange(@fromBackingInt(d.rhs)), Inst.Index) else &.{};
                if (args.len != entry.arity) return null;
                var vs: std.ArrayList(Var) = .empty;
                defer vs.deinit(m.gpa);
                for (args) |x| try vs.append(m.gpa, (try m.termVar(module, x, env, depth + 1)) orelse return null);
                return try store.fresh(.{ .structure = .{ .app = .{ .type = id, .args = try store.addVars(vs.items) } } }, 0);
            },
            else => return null,
        }
    }

    /// `typeAt`, reading a constructor argument of a type that is not one of
    /// the type's parameters off its BIR (`termVar`). That adds
    /// variables to the store, which can move its runs: a caller holds no
    /// slice of the store across it.
    pub fn typeAtRead(m: *Mod, v: ?Var, loc: u32) Allocator.Error!?Var {
        const t = v orelse return null;
        // One reading per type and location: a reading makes new variables,
        // and the place graph closes each new one again (kernel §8).
        const key: [2]u32 = .{ @backingInt(m.in.store.find(t)), loc };
        if (m.typed_at.get(key)) |got| return got.unwrap();
        m.read_ctor_terms = true;
        defer m.read_ctor_terms = false;
        const got = try m.typeAt(t, loc);
        try m.typed_at.put(m.gpa, key, if (got) |g| g.toOptional() else .none);
        return got;
    }

    /// Whether the types `a` and `b` are one type: one variable of the
    /// store, or one structure whose parts are one type each. An alias is
    /// read through (`resolved`); a record, an error or a structure deeper
    /// than 16 is another type (the pessimistic side, `castsAt`).
    pub fn sameType(m: *Mod, a: Var, b: Var, depth: u32) bool {
        if (depth > 16) return false;
        const store = m.in.store;
        const ra, const ca = store.resolved(a);
        const rb, const cb = store.resolved(b);
        if (ra == rb) return true;
        const sa = switch (ca) {
            .structure => |s| s,
            .flex, .rigid, .alias, .err => return false,
        };
        const sb = switch (cb) {
            .structure => |s| s,
            .flex, .rigid, .alias, .err => return false,
        };
        switch (sa) {
            .unit => return sb == .unit,
            .empty_record => return sb == .empty_record,
            .func => |fa| {
                const fb = switch (sb) {
                    .func => |x| x,
                    else => return false,
                };
                return m.sameVars(store.vars(fa.params), store.vars(fb.params), depth) and m.sameType(fa.result, fb.result, depth + 1);
            },
            .app => |aa| {
                const ab = switch (sb) {
                    .app => |x| x,
                    else => return false,
                };
                return aa.type == ab.type and m.sameVars(store.vars(aa.args), store.vars(ab.args), depth);
            },
            .tuple => |ta| {
                const tb = switch (sb) {
                    .tuple => |x| x,
                    else => return false,
                };
                return m.sameVars(store.vars(ta), store.vars(tb), depth);
            },
            .record => return false,
        }
    }

    fn sameVars(m: *Mod, xs: []const Var, ys: []const Var, depth: u32) bool {
        if (xs.len != ys.len) return false;
        for (xs, ys) |x, y| if (!m.sameType(x, y, depth + 1)) return false;
        return true;
    }

    /// The element type of a sequence type (`List a`, `Builder a`: an
    /// application of one argument), or `null`.
    /// Whether type `t` is a keyed collection (`Bir.OwnKind.keyed`, kernel §12).
    fn keyedType(m: *Mod, t: anytype) bool {
        if (t.int() >= m.in.types.entries.len) return false;
        const e = m.in.types.entries[t.int()];
        if (e.kind != .foreign) return false;
        return m.in.birs.at(e.module.int()).decl(e.decl).own_kind == .keyed;
    }

    fn elemType(m: *Mod, v: ?Var) ?Var {
        const t = v orelse return null;
        const store = m.in.store;
        _, const c = store.resolved(t);
        switch (c) {
            .structure => |s| switch (s) {
                .app => |ap| {
                    const args = store.vars(ap.args);
                    if (args.len == 1) return args[0];
                    // A keyed collection's elements are its values, the
                    // second argument (kernel §12).
                    if (args.len == 2 and m.keyedType(ap.type)) return args[1];
                    return null;
                },
                .unit, .empty_record, .func, .tuple, .record => return null,
            },
            .flex, .rigid, .alias, .err => return null,
        }
    }

    /// The type of the answer of the function type `v`, or `null`.
    fn answerType(m: *Mod, v: Var) ?Var {
        const ft = m.fnType(v.toOptional()) orelse return null;
        return ft.result;
    }

    /// Whether `place` is a record's.
    pub fn isRecordPlace(m: *const Mod, place: PlaceId) bool {
        return m.places.kind(place) == .record;
    }

    /// The allocation site number of the site named `name` in a contract of
    /// this module (kernel §4.2): the same number for the same name, in every
    /// round of a group.
    pub fn siteId(m: *Mod, name: u64) Allocator.Error!u16 {
        const got = try m.sites.getOrPut(m.gpa, name);
        if (!got.found_existing) got.value_ptr.* = @intCast(@min(m.sites.count() - 1, std.math.maxInt(u16)));
        return got.value_ptr.*;
    }

    pub fn isDraft(m: *const Mod, c: *const Contract.Contract) bool {
        return m.drafts.contains(@intFromPtr(c));
    }

    // ---- names of the program --------------------------------------------------

    pub const CtorInfo = struct { ordinal: u32, arity: u32 };

    /// The module and the constructor that the reference `ref` names.
    fn ctorAt(m: *const Mod, ref: u32) ?[2]u32 {
        const d = m.datas[ref];
        const at: [2]u32 = switch (m.tags[ref]) {
            .ctor => .{ m.in.module, d.lhs },
            .ext_ctor => if (d.lhs < m.in.provenance.len and d.rhs < m.provenanceOf(d.lhs).ctor_index.len) .{ d.lhs, m.provenanceOf(d.lhs).ctor_index[d.rhs] } else return null,
            // No other instruction names a constructor.
            .local, .top, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .ext_value, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .int, .float, .char, .string, .chunk, .interp, .unit, .tuple, .list, .record, .record_update, .field_access, .tuple_index, .call, .method_call, .type_dispatch, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => return null,
        };
        if (at[0] >= m.in.birs.len or at[1] >= m.in.birs.at(at[0]).ctorCount()) return null;
        return at;
    }

    pub fn ctorInfo(m: *const Mod, ref: u32) ?CtorInfo {
        const at = m.ctorAt(ref) orelse return null;
        const owner = m.in.birs.at(at[0]);
        const c = owner.ctorAt(at[1]);
        return .{ .ordinal = at[1] - owner.decl(c.decl).ctors_start, .arity = @backingInt(c.args_end) - @backingInt(c.args_start) };
    }

    /// The step from a value that the constructor `ref` makes to its
    /// argument `k`: the constructor's argument, or, for a record alias's
    /// constructor, the field that its argument `k` is (the fields in the
    /// order the alias writes them; backend.md §4: the constructor builds
    /// the record). Null when neither describes it.
    pub fn ctorArgStep(m: *Mod, ref: u32, place: PlaceId, k: u32) Allocator.Error!?Step {
        const info = m.ctorInfo(ref) orelse return null;
        if (k >= info.arity) return null;
        switch (m.places.kind(place)) {
            .ctor => return try m.ctorStep(info.ordinal, k),
            .record => return m.recordAliasStep(ref, k),
            // No step is known from any other place.
            .tuple, .list, .dict, .ref, .closure, .@"opaque", .host, .@"var", .cross => return null,
        }
    }

    /// Whether the constructor `ref` is a record alias's, which builds a
    /// record and matches one (backend.md §4), whatever place it is read at.
    pub fn isRecordAliasCtor(m: *const Mod, ref: u32) bool {
        const at = m.ctorAt(ref) orelse return false;
        const owner = m.in.birs.at(at[0]);
        const d = owner.decl(owner.ctorAt(at[1]).decl);
        if (d.kind != .type_alias) return false;
        const body = d.annotation.unwrap() orelse return false;
        return owner.instTag(body) == .type_record;
    }

    /// The field step of a record alias's constructor `ref`'s argument `k`:
    /// the field that the alias writes `k`-th. Null when `ref` is no record
    /// alias's constructor, or the alias's fields are not its arguments.
    pub fn recordAliasStep(m: *const Mod, ref: u32, k: u32) ?Step {
        const info = m.ctorInfo(ref) orelse return null;
        if (k >= info.arity) return null;
        const at = m.ctorAt(ref).?;
        const owner = m.in.birs.at(at[0]);
        const body = owner.decl(owner.ctorAt(at[1]).decl).annotation.unwrap() orelse return null;
        if (owner.instTag(body) != .type_record) return null;
        const fields = owner.extraSlice(Bir.inlineRange(owner.instData(body)), Bir.Field);
        if (fields.len != info.arity) return null;
        return .{ .kind = .field, .payload = @intCast(m.adapter.rank(owner.symbol(fields[k].name))) };
    }

    /// The step from the scrutinee of a `try` to the value that it has when
    /// it succeeds: the argument of `Ok` or `Just`, each its type's first
    /// constructor (language.md §6.6). Null for another type.
    pub fn trySuccess(m: *Mod, scrut: u32) Allocator.Error!?Step {
        const at = try m.placeOfInst(scrut);
        if (m.places.kind(at) != .ctor) return null;
        const head = m.places.head(at);
        const wk = m.in.types.well_known;
        if (head != wk.result.int() and head != wk.maybe.int()) return null;
        return try m.ctorStep(0, 0);
    }

    /// The declaration a reference runs, aliases followed.
    pub fn calleeOf(m: *const Mod, inst: u32) ?[2]u32 {
        const d = m.datas[inst];
        var t: [2]u32 = switch (m.tags[inst]) {
            .top => .{ m.in.module, d.lhs },
            .ext_value => blk: {
                if (d.lhs >= m.in.provenance.len) return null;
                const decl = m.provenanceOf(d.lhs).valueDecl(d.rhs) orelse return null;
                break :blk .{ d.lhs, decl.int() };
            },
            // No other instruction names a declaration to call.
            .local, .ctor, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .ext_ctor, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .int, .float, .char, .string, .chunk, .interp, .unit, .tuple, .list, .record, .record_update, .field_access, .tuple_index, .call, .method_call, .type_dispatch, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => return null,
        };
        var budget: u32 = 16;
        while (budget > 0) : (budget -= 1) t = Prepass.aliasStep(m.in.birs, m.in.provenance, t) orelse break;
        return t;
    }

    /// Whether no instruction of the module can make a write demand (kernel
    /// §8, amended 2026-12-23): no record update, no list spread, no markup
    /// (an entry's demands), and every declaration of another module that it
    /// names, or that a method call or a type dispatch reaches, has a
    /// contract that writes none of its parameters and hands none to a
    /// function that can write it. A declaration with no contract is unknown
    /// code, which may write: the module then may write. A method call that
    /// a derived or primitive method answers writes nothing; one whose
    /// callee is evidence, a codec or not yet known may. A write inside a
    /// function of the module is one of these instructions, so a call of it
    /// is covered by its body. Read only for a module that passed a limit,
    /// whose walk judged nothing: a module that writes nothing loses no
    /// judgment to it.
    /// With `records` false, a record update and a callee's write of a
    /// record's field slot are no write: the chain copies records.
    fn writesNothing(m: *Mod, records: bool) Allocator.Error!bool {
        if (m.spread_root.count() != 0) return false;
        for (m.tags, 0..) |t, i| switch (t) {
            .record_update => if (records) return false,
            .markup, .ext_schema_member, .ext_schema_ctor, .schema_member_top => return false,
            .ext_value => if (!try m.writesNoParam(m.calleeOf(@intCast(i)), records)) return false,
            .method_call, .type_dispatch => {
                const dt = m.in.dispatch orelse return false;
                const site = dt.siteOf(@fromBackingInt(@as(u32, @intCast(i)))) orelse return false;
                const ti = site.callee.unwrap() orelse return false;
                switch (dt.term(ti)) {
                    .top, .derived, .ext_derived, .primitive, .field, .identity, .text => {},
                    .ext => if (!try m.writesNoParam(m.methodTarget(@intCast(i)), records)) return false,
                    .param, .undetermined, .codec => return false,
                }
            },
            else => {},
        };
        return true;
    }

    /// Whether declaration `t` of another module has a contract and a
    /// call of it does nothing that a walk would judge: it writes none of its
    /// parameters (`flag_w`) and hands none to a function that can write it
    /// (`flag_s`), renews no cell, asks for no own answer, and neither parks
    /// its fiber masked or lent nor hosts a writer or a reader of a cell in
    /// another fiber (kernel §13 item 12, *A defect*, (d)): `edgeEffect`'s
    /// facts, each of them.
    /// With `records` false, a write of a parameter's field slot is none.
    fn writesNoParam(m: *Mod, target: ?[2]u32, records: bool) Allocator.Error!bool {
        const t = target orelse return false;
        if (t[0] == m.in.module) return true;
        const c = (try m.declContract(t)) orelse return false;
        if (c.renews() or c.asksOwn() or c.runs_on or c.hosts or c.hosts_forked) return false;
        for (c.flags) |x| if (x & Contract.flag_s != 0) return false;
        for (0..c.arity) |k| {
            const es = m.loc.layoutEntries(c.layouts[k]);
            for (c.flags[c.off[k]..c.off[k + 1]], 0..) |x, e| {
                if (x & Contract.flag_w == 0) continue;
                if (records or e >= es.len or es[e].kind != .field) return false;
            }
        }
        // A flag past the parameters' entries (the answer's) that writes.
        for (c.flags[c.off[c.arity]..]) |x| if (x & Contract.flag_w != 0) return false;
        return true;
    }

    pub fn methodTarget(m: *const Mod, inst: u32) ?[2]u32 {
        const dt = m.in.dispatch orelse return null;
        const site = dt.siteOf(@fromBackingInt(inst)) orelse return null;
        const ti = site.callee.unwrap() orelse return null;
        return switch (dt.term(ti)) {
            .top => |u| .{ m.in.module, u.decl.int() },
            .ext => |u| if (m.in.provenance.len > u.module.int()) (if (m.provenanceOf(u.module.int()).valueDecl(@backingInt(u.value))) |d| .{ u.module.int(), d.int() } else null) else null,
            // No other term names a declaration.
            .param, .derived, .ext_derived, .primitive, .undetermined, .field, .identity, .text, .codec => null,
        };
    }

    pub fn isListAppend(m: *const Mod, inst: u32) bool {
        const dt = m.in.dispatch orelse return false;
        return dt.isListAppend(@fromBackingInt(inst)) or dt.isListAppend(@fromBackingInt(m.datas[inst].lhs));
    }

    pub fn spreadOf(m: *const Mod, d: Bir.Decl, inst: u32) ?Bir.Spread {
        if (inst >= m.spread_root.bit_length or !m.spread_root.isSet(inst)) return null;
        for (m.bir.spreads(d)) |s| if (s.root == inst) return s;
        return null;
    }

    fn declOf(m: *const Mod, t: [2]u32) ?Bir.Decl {
        if (t[0] >= m.in.birs.len) return null;
        const owner = m.in.birs.at(t[0]);
        if (t[1] >= owner.declCount()) return null;
        return owner.declAt(t[1]);
    }

    /// Module `x`'s provenance; of another module, noted for the guard
    /// (`ownership-kernel.md` §7.1 rule 1, (c)).
    pub fn provenanceOf(m: *const Mod, x: u32) *const Interface.Provenance {
        m.in.birs.note(x);
        return &m.in.provenance[x];
    }

    /// Module `x`'s contracts, or null; of another module, noted for the
    /// guard (`ownership-kernel.md` §7.1 rule 1, (a)).
    pub fn publishedOf(m: *const Mod, x: usize) ?*const Contract.Published {
        if (x >= m.shared.published.len) return null;
        m.in.birs.note(x);
        return m.shared.published[x];
    }

    /// Where a function of an entry's record has the model, read off the
    /// entry's declared type (kernel §6.13): the model is the type variable
    /// of `update`'s last parameter.
    pub const EntryField = struct {
        name: InternPool.Symbol,
        /// The field's declared type is a function, of this many parameters.
        is_fn: bool,
        arity: u32 = 0,
        /// The parameter that is the model, or `none`.
        model_param: u32 = none,
        /// Where the answer has the model: `none` (it has none), `whole` (the
        /// answer is the model), `index` (the item `index` of a tuple).
        answer: enum { none, whole, index } = .none,
        index: u32 = 0,
        /// `update`'s parameter that is a type variable other than the
        /// model: the message (kernel §6.13, *A message a command builds*),
        /// or `none`.
        msg_param: u32 = none,
        /// The model is in a parameter or the answer in another shape: no
        /// fact says where, and the entry has none of its lists `own`.
        unknown: bool = false,
    };

    /// The fields of the record that the entry `t` takes (its first
    /// parameter), or null where the declared type is not one that this
    /// reads (no fact: the caller takes no location as `own`).
    pub fn entryShape(m: *Mod, t: [2]u32) Allocator.Error!?[]const EntryField {
        const d = m.declOf(t) orelse return null;
        const bir = m.in.birs.at(t[0]);
        const ann = d.annotation.unwrap() orelse return null;
        if (bir.instTag(ann) != .type_fn) return null;
        const ps = bir.extraSlice(bir.subRange(@fromBackingInt(bir.instData(ann).lhs)), Inst.Index);
        if (ps.len == 0 or bir.instTag(ps[0]) != .type_record) return null;
        const fields = bir.extraSlice(Bir.inlineRange(bir.instData(ps[0])), Bir.Field);
        const interner = m.in.interner orelse return null;
        const update_sym = interner.find("update") orelse return null;
        // The model: the type variable of `update`'s last parameter.
        var model: ?InternPool.Symbol = null;
        for (fields) |fd| if (bir.symbol(fd.name) == update_sym and bir.instTag(fd.value) == .type_fn) {
            const up = bir.extraSlice(bir.subRange(@fromBackingInt(bir.instData(fd.value).lhs)), Inst.Index);
            if (up.len != 0 and bir.instTag(up[up.len - 1]) == .type_var) model = bir.symbol(@fromBackingInt(bir.instData(up[up.len - 1]).lhs));
        };
        const mv = model orelse return null;
        const out = try m.walk_arena.allocator().alloc(EntryField, fields.len);
        for (fields, out) |fd, *o| {
            o.* = .{ .name = bir.symbol(fd.name), .is_fn = bir.instTag(fd.value) == .type_fn };
            if (!o.is_fn) {
                if (try m.mentionsVar(bir, fd.value, mv)) o.unknown = true;
                continue;
            }
            const fps = bir.extraSlice(bir.subRange(@fromBackingInt(bir.instData(fd.value).lhs)), Inst.Index);
            o.arity = @intCast(fps.len);
            for (fps, 0..) |p, k| {
                if (isVar(bir, p, mv)) {
                    if (o.model_param != none) o.unknown = true;
                    o.model_param = @intCast(k);
                } else if (try m.mentionsVar(bir, p, mv)) {
                    o.unknown = true;
                } else if (o.name == update_sym and fps.len == 2 and bir.instTag(p) == .type_var) o.msg_param = @intCast(k);
            }
            const r: Inst.Index = @fromBackingInt(bir.instData(fd.value).rhs);
            if (isVar(bir, r, mv)) {
                o.answer = .whole;
            } else if (bir.instTag(r) == .type_tuple) {
                for (bir.extraSlice(Bir.inlineRange(bir.instData(r)), Inst.Index), 0..) |item, k| {
                    if (isVar(bir, item, mv)) {
                        if (o.answer != .none) o.unknown = true;
                        o.answer = .index;
                        o.index = @intCast(k);
                    } else if (try m.mentionsVar(bir, item, mv)) o.unknown = true;
                }
            } else if (try m.mentionsVar(bir, r, mv)) o.unknown = true;
        }
        return out;
    }

    fn isVar(bir: Surface.View, t: Inst.Index, v: InternPool.Symbol) bool {
        return bir.instTag(t) == .type_var and bir.symbol(@fromBackingInt(bir.instData(t).lhs)) == v;
    }

    /// Whether the type written at `t` names the type variable `v`.
    fn mentionsVar(m: *Mod, bir: Surface.View, t: Inst.Index, v: InternPool.Symbol) Allocator.Error!bool {
        if (isVar(bir, t, v)) return true;
        var ops: std.ArrayList(Inst.Index) = .empty;
        defer ops.deinit(m.gpa);
        try bir.operands(m.gpa, t, &ops);
        for (ops.items) |o| if (try m.mentionsVar(bir, o, v)) return true;
        return false;
    }

    /// Kernel §6.13, *A message a command builds*, fact 2 and fact 3:
    /// whether every construction of constructor `ordinal` of the type
    /// declared at `ty_decl` of this module is one a walk saw given up to a
    /// command's send (`cmd_sites`), and the module has no decoder (a
    /// derived codec, a schema), which makes a message that no construction
    /// made. A construction that no walk reached is none of those.
    ///
    /// A bare reference to the constructor, a function value that someone
    /// applies to a value it was handed (`Cmd.map`'s or `Html.map`'s tag, a
    /// function of the program it is handed to), makes `wraps`: the
    /// construction puts that value in the message as it is, and the
    /// location is `update`'s own only where the value's own location is,
    /// read by the same rule (`Frame.msgBuilt`; *amended 2026-12-28*,
    /// #3284).
    pub const Built = enum { no, yes, wraps };

    /// The function `keptScan` does not read: `update`, whose own
    /// parameter fact 6 reads one location at a time (kernel §6.13, fact 4,
    /// amended 2026-12-28). `inst`: a lambda; `decl`: a declaration read as
    /// a value.
    pub const KeptSkip = struct { inst: u32 = none, decl: ?[2]u32 = null };
    pub fn cmdBuilt(m: *Mod, ty_decl: u32, ordinal: u32, arg: u32, rest: []const u64) Allocator.Error!Built {
        const s = (try m.ctorSites(m.gpa, ty_decl, ordinal)) orelse return .no;
        defer m.gpa.free(s.call_bad);
        defer m.gpa.free(s.bare_bad);
        return builtAt(s, arg, rest);
    }

    /// What `ctorSites` found, read at the location `rest` below the
    /// constructor's argument `arg`. Each path of `call_bad` and `bare_bad`
    /// is an argument, then the labels below it (amended 2026-12-28, #2987:
    /// a send gives a construction up one location at a time, at any
    /// argument; before, a path was below argument 0 of a constructor of one
    /// argument, and any other was given up whole).
    pub fn builtAt(s: Contract.MsgCtor, arg: u32, rest: []const u64) Built {
        if (meetsAny(s.call_bad, arg, rest)) return .no;
        if (s.bare_any or meetsAny(s.bare_bad, arg, rest)) return .wraps;
        return .yes;
    }

    fn meetsAny(paths: []const []const u64, arg: u32, r: []const u64) bool {
        for (paths) |p| {
            if (p.len == 0 or p[0] != arg) continue;
            const b = p[1..];
            const n = @min(b.len, r.len);
            if (std.mem.eql(u64, b[0..n], r[0..n])) return true;
        }
        return false;
    }

    /// The constructions of constructor `ordinal` of the type declared at
    /// `ty_decl`, summed up as `Contract.MsgCtor` (its `type` left 0), its
    /// paths in `a`; null where one gives up nothing (a construction of a
    /// call that a walk did not see given up, or none reached), or the
    /// module has a decoder.
    pub fn ctorSites(m: *Mod, a: Allocator, ty_decl: u32, ordinal: u32) Allocator.Error!?Contract.MsgCtor {
        if (m.in.dispatch) |dt| for (dt.terms) |t| if (t == .codec) return null;
        if (ty_decl >= m.bir.decls.len) return null;
        const td = m.bir.decl(@fromBackingInt(@intCast(ty_decl)));
        // A schema declaration makes values of the types it declares, whose
        // constructors are its own, and of what its `via` conversions
        // answer, code whose constructions are read here like any other
        // (fact 3, amended 2026-12-28): it builds no value of a `type`.
        if (td.kind != .type) return null;
        if (ordinal >= td.ctors_end - td.ctors_start) return null;
        const want = td.ctors_start + ordinal;
        // The references that are a pattern's, or a call's callee, are not
        // read as bare ones.
        var not_bare: std.DynamicBitSetUnmanaged = try .initEmpty(m.gpa, m.tags.len);
        defer not_bare.deinit(m.gpa);
        for (m.tags, m.datas) |t, d| if ((t == .pat_ctor or t == .call) and d.lhs < m.tags.len) not_bare.set(d.lhs);
        var call_bad: std.ArrayList([]const u64) = .empty;
        defer call_bad.deinit(a);
        var bare_bad: std.ArrayList([]const u64) = .empty;
        defer bare_bad.deinit(a);
        var bare_any = false;
        for (m.tags, m.datas, 0..) |t, d, i| {
            const site = if (t == .call)
                d.lhs < m.tags.len and m.tags[d.lhs] == .ctor and m.datas[d.lhs].lhs == want
            else if (t == .ctor) d.lhs == want and !not_bare.isSet(i) else false;
            if (!site) continue;
            switch (m.cmd_sites[i]) {
                1 => {},
                // Given up but at some locations below the constructor's
                // arguments: the location asked must be apart from each.
                3 => try (if (t == .ctor) &bare_bad else &call_bad).appendSlice(a, m.cmd_bad[i]),
                else => if (t == .ctor) {
                    bare_any = true;
                } else return null,
            }
        }
        return .{
            .type = 0,
            .ordinal = ordinal,
            .bare_any = bare_any,
            .call_bad = try call_bad.toOwnedSlice(a),
            .bare_bad = try bare_bad.toOwnedSlice(a),
        };
    }

    /// Kernel §6.13, *A message a command builds*, fact 4: whether a
    /// function of the program can keep a message that it is handed. A
    /// function value of this module — a lambda, or a declaration read as a
    /// value — keeps one where a parameter has a location that can hold a
    /// message (a type variable's, or, with `msg`, one through a
    /// constructor of that type) and its contract lets that location
    /// escape, leaves it in a cell or hands it to a function; or where it
    /// has no contract. So does a module it imports that published so
    /// (`Contract.Published.keeps_messages`); core's and a platform's
    /// functions are not the program's, and the platform's fact covers them.
    pub fn keepsMessages(m: *Mod, msg: ?u32, skip: KeptSkip) Allocator.Error!bool {
        for (m.deps) |d| {
            if (m.in.isCore(d) or (d < m.platform.len and m.platform[d])) continue;
            if (d >= m.shared.published.len) return true;
            const p = m.publishedOf(d) orelse return true;
            if (p.keeps_messages) return true;
            // A function of that module, or of one it imports, that keeps a
            // value of the type (#3284): another module can name a type of
            // a module that is not the entry's.
            if (msg) |t| if (sortedHas(p.msg_kept, t)) return true;
        }
        return m.keptScan(msg, null, skip);
    }

    /// The row and key functions of each `For` and `Show` in the markup at
    /// `root`, set in `rows`.
    fn noteRowFunctions(m: *const Mod, root: Bir.ExtraIndex, rows: *std.DynamicBitSetUnmanaged) void {
        const bir = m.bir;
        switch (bir.markupKind(root)) {
            .element => {
                const e = bir.extraData(root, Bir.MarkupElement);
                for (bir.extraSlice(.{ .start = e.children_start, .end = e.children_end }, Bir.ExtraIndex)) |c| m.noteRowFunctions(c, rows);
            },
            .fragment => {
                const fr = bir.extraData(root, Bir.MarkupFragment);
                for (bir.extraSlice(.{ .start = fr.children_start, .end = fr.children_end }, Bir.ExtraIndex)) |c| m.noteRowFunctions(c, rows);
            },
            .component => {
                const c = bir.extraData(root, Bir.MarkupComponent);
                for (bir.extraSlice(.{ .start = c.children_start, .end = c.children_end }, Bir.ExtraIndex)) |ch| m.noteRowFunctions(ch, rows);
            },
            .text, .hole => {},
            .@"for", .show => {
                const form = bir.extraData(root, Bir.MarkupForm);
                if (form.mode == .key_function) if (form.keyed.unwrap()) |kf| if (kf.int() < rows.bit_length) rows.set(kf.int());
                if (form.row != Bir.none_extra) {
                    const rf = bir.extraData(@fromBackingInt(@intCast(form.row)), Bir.MarkupRow).function.int();
                    if (rf < rows.bit_length) rows.set(rf);
                }
            },
        }
    }

    /// Kernel §6.13, fact 4, of this module's own functions: with `out`,
    /// each nominal type at which one of them keeps a value it is handed is
    /// appended to it, and true says that one keeps a value of any type (a
    /// type variable, or a function with no contract); with no `out`, true
    /// says that one keeps a value of `msg` or of a type variable.
    pub fn keptScan(m: *Mod, msg: ?u32, out: ?*std.ArrayList(u32), skip: KeptSkip) Allocator.Error!bool {
        var callee: std.DynamicBitSetUnmanaged = try .initEmpty(m.gpa, m.tags.len);
        defer callee.deinit(m.gpa);
        for (m.tags, m.datas) |t, d| if (t == .call and d.lhs < m.tags.len) callee.set(d.lhs);
        // The row and key functions of a `For` or a `Show`: the markup
        // runtime hands them an item of the list, or the value in `Just`,
        // that the markup holds, a value of the program, and the walk
        // applies them there as at a call site (kernel §6 rule 12). No
        // platform hands them a message (fact 4, amended 2026-12-28).
        var rows: std.DynamicBitSetUnmanaged = try .initEmpty(m.gpa, m.tags.len);
        defer rows.deinit(m.gpa);
        for (m.tags, m.datas) |t, d| if (t == .markup) m.noteRowFunctions(@fromBackingInt(d.lhs), &rows);
        for (m.tags, 0..) |t, i| {
            if (rows.isSet(i) or i == skip.inst) continue;
            // A lambda, or a declaration read as a value; every other
            // instruction makes no function value of the module.
            const c: *const Contract.Contract = if (t == .lambda)
                m.code_contract[i] orelse return true
            else if ((t == .top or t == .ext_value) and !callee.isSet(i)) blk: {
                if (m.fnType(m.typeOfInst(@intCast(i))) == null) continue;
                const decl = m.calleeOf(@intCast(i)) orelse return true;
                if (skip.decl) |sd| if (sd[0] == decl[0] and sd[1] == decl[1]) continue;
                break :blk (try m.declContract(decl)) orelse return true;
            } else continue;
            const ft = m.fnType(m.typeOfInst(@intCast(i))) orelse return true;
            const pvars = m.in.store.vars(ft.params);
            // A lambda's contract counts its captures after its parameters
            // (a local function's arity, `Contract.join`): what it captured
            // is a value of the function that made it, judged there, and
            // not one a platform hands it. Its parameters come first.
            if (if (t == .lambda) pvars.len > c.arity else pvars.len != c.arity) return true;
            for (pvars, 0..) |pv, k| {
                const pl = try m.loc.layoutOf(try m.placeOf(pv.toOptional()));
                const pes = m.loc.layoutEntries(pl);
                const ces = m.loc.layoutEntries(c.layouts[k]);
                for (ces, 0..) |ce, e| {
                    _ = ce;
                    const at = c.off[k] + e;
                    var kept = c.flags[at] & Contract.flag_e != 0;
                    for (c.fns) |lfo| if (lfo) |g| for (g.supply) |srcs| for (srcs) |x| if (x.kind == .param and x.a == k and x.e == e) {
                        kept = true;
                    };
                    for (c.renew) |ro| if (ro) |srcs| for (srcs) |x| if (x.kind == .param and x.a == k and x.e == e) {
                        kept = true;
                    };
                    if (!kept) continue;
                    // The contract's own layout of the parameter can be
                    // wider than the type here: a kept location that the
                    // parameter's type can hold a message at is a keeper.
                    if (out) |o| {
                        if (try m.holdsMsg(pes, null)) return true;
                        try m.typesBelow(pes, o);
                    } else if (try m.holdsMsg(pes, msg)) return true;
                    break;
                }
            }
        }
        return false;
    }

    /// Whether a value of a layout with entries `es` can hold a message's
    /// cells: an entry at a type variable, or, with `msg`, one below a
    /// constructor of that type (kernel §6.13, *A message a command
    /// builds*). A function's or a foreign value's entry is not: a message
    /// it holds is one a function captured or the host was handed, which
    /// that function kept.
    /// Each nominal type below a constructor's argument of layout entries
    /// `es` (`holdsMsg`'s types), appended to `out`.
    fn typesBelow(m: *Mod, es: []const Loc.Entry, out: *std.ArrayList(u32)) Allocator.Error!void {
        var ls: std.ArrayList(u64) = .empty;
        defer ls.deinit(m.gpa);
        for (es) |e| {
            ls.clearRetainingCapacity();
            try m.loc.labels(e.loc, &ls, m.gpa);
            for (ls.items) |w| {
                const l: Loc.Label = @bitCast(w);
                if (l.kind == .ctor_arg) try out.append(m.gpa, l.head);
            }
        }
    }

    /// Kernel §6.13, *A message a command builds*, across modules (#3284):
    /// each nominal type of another module whose constructor this module
    /// writes outside a pattern, appended to `out`; true where one's type
    /// cannot be read, or the module has a derived codec, which builds a
    /// value of a type with no construction.
    pub fn madeTypes(m: *Mod, out: *std.ArrayList(u32)) Allocator.Error!bool {
        if (m.in.dispatch) |dt| for (dt.terms) |t| if (t == .codec) return true;
        var pat: std.DynamicBitSetUnmanaged = try .initEmpty(m.gpa, m.tags.len);
        defer pat.deinit(m.gpa);
        for (m.tags, m.datas) |t, d| if (t == .pat_ctor and d.lhs < m.tags.len) pat.set(d.lhs);
        for (m.tags, 0..) |t, i| {
            if (t != .ext_ctor or pat.isSet(i)) continue;
            const ty = m.typeOfInst(@intCast(i));
            const r = if (m.fnType(ty)) |ft| ft.result.toOptional() else ty;
            const v = r.unwrap() orelse return true;
            switch (m.in.store.resolvedContent(v)) {
                .structure => |st| switch (st) {
                    .app => |a| try out.append(m.gpa, a.type.int()),
                    else => return true,
                },
                else => return true,
            }
        }
        return false;
    }

    /// Fills `p.msg_ctors`, `p.msg_kept`, `p.msg_made` and `p.msg_decodes`
    /// (`Contract.Published`), after every walk of the module has run. The
    /// last three hold those of every module this one imports, at any
    /// depth, through the modules it imports directly; a module of core or
    /// of a platform is not the program's, and builds no type of it.
    fn publishMsgFacts(m: *Mod, p: *Contract.Published) Allocator.Error!void {
        const a = p.arena.allocator();
        var ctors: std.ArrayList(Contract.MsgCtor) = .empty;
        for (m.in.types.entries, 0..) |te, tid| {
            if (te.package != .app or te.module.int() != m.in.module or te.kind != .adt or te.arity != 0) continue;
            const di = te.decl.int();
            if (di >= m.bir.decls.len) continue;
            const td = m.bir.decl(te.decl);
            // A private type is not published: no importer names it, and
            // its facts would move every importer's key (kernel §7.1). An
            // importer that meets one in a message finds no fact (`no`).
            if (!td.is_pub) continue;
            for (0..td.ctors_end - td.ctors_start) |ord| {
                const s = (try m.ctorSites(m.gpa, di, @intCast(ord))) orelse continue;
                defer m.gpa.free(s.call_bad);
                defer m.gpa.free(s.bare_bad);
                var c = s;
                c.type = @intCast(tid);
                c.call_bad = try dupePaths(a, s.call_bad);
                c.bare_bad = try dupePaths(a, s.bare_bad);
                try ctors.append(a, c);
            }
        }
        p.msg_ctors = ctors.items;
        var kept: std.ArrayList(u32) = .empty;
        defer kept.deinit(m.gpa);
        _ = try m.keptScan(null, &kept, .{});
        var made: std.ArrayList(u32) = .empty;
        defer made.deinit(m.gpa);
        var decodes = try m.madeTypes(&made);
        for (m.deps) |d| {
            if (m.in.isCore(d) or (d < m.platform.len and m.platform[d])) continue;
            const dp = m.publishedOf(d) orelse {
                decodes = true;
                continue;
            };
            try kept.appendSlice(m.gpa, dp.msg_kept);
            try made.appendSlice(m.gpa, dp.msg_made);
            if (dp.msg_decodes) decodes = true;
        }
        p.msg_kept = try m.pubSet(a, kept.items);
        p.msg_made = try m.pubSet(a, made.items);
        p.msg_decodes = decodes;
    }

    /// `xs` without this module's private types, sorted with no repeat, in
    /// `a`. A fact of a private type reaches no importer: a message that
    /// holds one has no published constructor fact there. A type of
    /// another module is kept: the walk reads no declaration of it
    /// (kernel §7.1 rule 1), and it moves no key unless this module's
    /// code names it.
    fn pubSet(m: *const Mod, a: Allocator, xs: []u32) Allocator.Error![]const u32 {
        var n: usize = 0;
        for (xs) |t| {
            if (t >= m.in.types.entries.len) continue;
            const te = m.in.types.entries[t];
            if (te.module.int() == m.in.module and (te.decl.int() >= m.bir.decls.len or !m.bir.decl(te.decl).is_pub)) continue;
            xs[n] = t;
            n += 1;
        }
        return sortedSet(a, xs[0..n]);
    }

    fn dupePaths(a: Allocator, paths: []const []const u64) Allocator.Error![]const []const u64 {
        const out = try a.alloc([]const u64, paths.len);
        for (out, paths) |*o, x| o.* = try a.dupe(u64, x);
        return out;
    }

    /// `xs` sorted with no repeat, in `a`.
    pub fn sortedSet(a: Allocator, xs: []u32) Allocator.Error![]const u32 {
        std.mem.sort(u32, xs, {}, std.sort.asc(u32));
        var n: usize = 0;
        for (xs) |x| {
            if (n != 0 and xs[n - 1] == x) continue;
            xs[n] = x;
            n += 1;
        }
        return a.dupe(u32, xs[0..n]);
    }

    pub fn sortedHas(xs: []const u32, x: u32) bool {
        return std.sort.binarySearch(u32, xs, x, struct {
            fn order(want: u32, y: u32) std.math.Order {
                return std.math.order(want, y);
            }
        }.order) != null;
    }

    pub fn holdsMsg(m: *Mod, es: []const Loc.Entry, msg: ?u32) Allocator.Error!bool {
        var ls: std.ArrayList(u64) = .empty;
        defer ls.deinit(m.gpa);
        for (es) |e| {
            if (e.kind == .@"var") return true;
            const t = msg orelse continue;
            ls.clearRetainingCapacity();
            try m.loc.labels(e.loc, &ls, m.gpa);
            for (ls.items) |w| {
                const l: Loc.Label = @bitCast(w);
                if (l.kind == .ctor_arg and l.head == t) return true;
            }
        }
        return false;
    }

    pub fn isWorded(m: *const Mod, t: [2]u32) bool {
        const d = m.declOf(t) orelse return false;
        return m.in.birs.at(t[0]).ownSlotsV2(d).len != 0;
    }

    /// Whether the build emits a saturated call of declaration `t` as its
    /// one argument: `Js.from` and `Js.to` of the core package, which the
    /// backend writes as nothing (`js/JsIntrinsic.zig`, the same key: the
    /// core package, the module `Js`, the declaration's name; a module of
    /// another package named `Js` is an ordinary module). The call's value
    /// is the argument itself, a fact of the code the build writes, which no
    /// word says: `returned a → Value` is as true of a row that answers
    /// `[a]` (kernel §3.4, *What a value was made from*; research report 151).
    pub fn emitsArgument(m: *const Mod, t: [2]u32) bool {
        if (t[0] == none or !m.in.isCore(t[0]) or t[0] >= m.names.module_names.len) return false;
        if (!std.mem.eql(u8, m.names.module_names[t[0]], "Js")) return false;
        if (m.declOf(t) == null) return false;
        const name = m.names.declName(t[0], t[1]);
        return std.mem.eql(u8, name, "from") or std.mem.eql(u8, name, "to");
    }

    /// Whether call `inst` is a decoding run whose answer its worker built
    /// (kernel §6 rule 14, *What a decoding run answers*): the callee is,
    /// named directly, core's `Json.decode`, `decodeWith` or `decodeValue`
    /// whose `where a.codec` evidence at the call is a derived codec of no
    /// argument, or core's `Schema.read`, `readWith`, `parse` or `parseWith`
    /// whose schema is written at the call as `S.schema ⊤`; and the
    /// definition builds what it answers (`SchemaGraph.buildsFresh`). These
    /// are the runs that the backend writes as a call of that definition's
    /// worker or shape (`SchemaValid.sites`, `Schema.compiledRun`). The input
    /// is the run's last argument.
    pub fn decodingRun(m: *Mod, inst: u32) Allocator.Error!bool {
        const g = m.schema_graph orelse return false;
        if (m.tags[inst] != .call) return false;
        const callee = m.datas[inst].lhs;
        if (m.tags[callee] != .ext_value) return false;
        const cd = m.datas[callee];
        if (cd.lhs >= m.in.provenance.len or !m.in.isCore(cd.lhs) or cd.lhs >= m.names.module_names.len) return false;
        const decl = (m.provenanceOf(cd.lhs).valueDecl(cd.rhs) orelse return false).int();
        const module = m.names.module_names[cd.lhs];
        const name = m.names.declName(cd.lhs, decl);
        const here: Graph.Index = @fromBackingInt(m.in.module);
        const ref: SchemaGraph.Ref = if (std.mem.eql(u8, module, "Json")) blk: {
            if (!eqlAny(name, &.{ "decode", "decodeWith", "decodeValue" })) return false;
            const dt = m.in.dispatch orelse return false;
            const site = dt.siteOf(@fromBackingInt(inst)) orelse dt.siteOf(@fromBackingInt(callee)) orelse return false;
            const roots = dt.argsAt(site.evidence);
            if (roots.len != 1) return false;
            const k = switch (dt.term(roots[0])) {
                .codec => |use| use.index,
                else => return false,
            };
            if (dt.argsOfTerm(roots[0]).len != 0) return false;
            break :blk g.codecTarget(here, k);
        } else if (std.mem.eql(u8, module, "Schema")) blk: {
            if (!eqlAny(name, &.{ "read", "readWith", "parse", "parseWith" })) return false;
            const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[inst].rhs)), Inst.Index);
            if (args.len < 2 or m.tags[args[0].int()] != .call) return false;
            const member: Inst.Index = @fromBackingInt(m.datas[args[0].int()].lhs);
            break :blk SchemaValid.schemaRoot(g.provenance, g.interfaces, m.bir, here, member) orelse return false;
        } else return false;
        const key: [2]u32 = .{ ref.module.int(), ref.decl };
        if (m.builds_fresh.get(key)) |b| return b;
        var scratch: std.heap.ArenaAllocator = .init(m.gpa);
        defer scratch.deinit();
        const b = try g.buildsFresh(scratch.allocator(), ref);
        try m.builds_fresh.put(m.gpa, key, b);
        return b;
    }

    /// A maker of `core/Schema` whose value decodes to new cells where its
    /// argument does (kernel §6 rule 14, *A schema value that decodes to new
    /// cells*), named directly: a primitive, which takes none, or `list`,
    /// `nullable` or `erased`, which take one schema.
    pub const SchemaMaker = enum { primitive, wraps };
    pub fn schemaMaker(m: *const Mod, t: [2]u32) ?SchemaMaker {
        if (t[0] == none or !m.in.isCore(t[0]) or t[0] >= m.names.module_names.len) return null;
        if (!std.mem.eql(u8, m.names.module_names[t[0]], "Schema")) return null;
        if (m.declOf(t) == null) return null;
        const name = m.names.declName(t[0], t[1]);
        if (eqlAny(name, &.{ "string", "bool", "int", "float", "finiteFloat", "null", "value" })) return .primitive;
        if (eqlAny(name, &.{ "list", "nullable", "erased" })) return .wraps;
        return null;
    }

    /// Whether call `inst` is, named directly, core's `Schema.read`,
    /// `readWith`, `parse` or `parseWith`, whose schema is its argument 0
    /// (kernel §6 rule 14, *A schema value that decodes to new cells*).
    pub fn decodingName(m: *const Mod, inst: u32) bool {
        if (m.tags[inst] != .call) return false;
        const callee = m.datas[inst].lhs;
        if (m.tags[callee] != .ext_value) return false;
        const cd = m.datas[callee];
        if (cd.lhs >= m.in.provenance.len or !m.in.isCore(cd.lhs) or cd.lhs >= m.names.module_names.len) return false;
        if (!std.mem.eql(u8, m.names.module_names[cd.lhs], "Schema")) return false;
        const decl = (m.provenanceOf(cd.lhs).valueDecl(cd.rhs) orelse return false).int();
        return eqlAny(m.names.declName(cd.lhs, decl), &.{ "read", "readWith", "parse", "parseWith" });
    }

    /// Whether call `inst` is `S.schema ⊤` of a declaration that builds
    /// what it answers (`SchemaGraph.buildsFresh`; kernel §6 rule 14).
    pub fn schemaCallFresh(m: *Mod, inst: u32) Allocator.Error!bool {
        const g = m.schema_graph orelse return false;
        if (m.tags[inst] != .call) return false;
        const here: Graph.Index = @fromBackingInt(m.in.module);
        const member: Inst.Index = @fromBackingInt(m.datas[inst].lhs);
        const ref = SchemaValid.schemaRoot(g.provenance, g.interfaces, m.bir, here, member) orelse return false;
        const key: [2]u32 = .{ ref.module.int(), ref.decl };
        if (m.builds_fresh.get(key)) |b| return b;
        var scratch: std.heap.ArenaAllocator = .init(m.gpa);
        defer scratch.deinit();
        const b = try g.buildsFresh(scratch.allocator(), ref);
        try m.builds_fresh.put(m.gpa, key, b);
        return b;
    }

    /// Kernel §6 rule 12, *A handler read at the event*: whether the `markup`
    /// instruction `inst` is the whole body of a function that is named
    /// only as the `view` of a program's record (`viewRoots`), in a build
    /// whose lowering reads some handler at its event.
    pub fn viewRoot(m: *Mod, inst: u32) Allocator.Error!bool {
        if (m.handlers_at_event.len == 0) return false;
        const roots = try m.viewRoots();
        return inst < roots.len and roots[inst];
    }

    /// Per instruction, whether it is a `markup` root of a view (kernel §6
    /// rule 12, *A handler read at the event*, fact 1): the whole body of a
    /// function, a declaration whose body or whose lambda's body it is, or
    /// a lambda, named by one of two positive facts. (a) Its module writes
    /// it as the value of a field of a record written as the one argument
    /// of a call of an entry (a function whose contract is `entry`), where
    /// the field's type answers markup, and names the declaration nowhere
    /// else. (b) It is a declaration its module names nowhere, which
    /// another module shows: each importer reads it only as a piece of a
    /// view's markup, and refuses any other reference to it (`checkPieces`;
    /// the module publishes (b)'s declarations, `Published.views`). The
    /// lowering's answer (`Options.handlers_at_event`) is for such a root
    /// alone: anywhere else a lowering can write the root inside a row, an
    /// arm or a helper's call, where it keeps what a render made. No method
    /// call or evidence of the module may name the declaration (`Dispatch`
    /// terms), a `via` that keeps a name unresolved (`schema_value_ref`,
    /// `schema_expr_ref`) may name any, and in a `--library` build host
    /// JavaScript calls what the module exports: then no root is one.
    /// Before, (b) was the absence of other names alone, and only the
    /// lowering's own limits kept another module's function out of a row,
    /// an arm or a helper's call (code reader CR15's U2).
    fn viewRoots(m: *Mod) Allocator.Error![]const bool {
        if (m.view_roots) |r| return r;
        const r = try m.viewRootsOf();
        // A `--library` build has no view root; another reads `library`
        // only where it finds one (`Result.library_read`).
        if (m.library or std.mem.indexOfScalar(bool, r, true) != null or std.mem.indexOfScalar(bool, m.view_absent orelse &.{}, true) != null or
            std.mem.indexOfScalar(bool, m.view_fields orelse &.{}, true) != null) m.library_read = true;
        return r;
    }

    fn viewRootsOf(m: *Mod) Allocator.Error![]const bool {
        const r = try m.arena.alloc(bool, m.tags.len);
        @memset(r, false);
        m.view_roots = r;
        const absent = try m.arena.alloc(bool, m.bir.decls.len);
        @memset(absent, false);
        m.view_absent = absent;
        if (m.library) return r;
        // The values of the fields of an entry's record whose type
        // answers markup.
        const field = try m.arena.alloc(bool, m.tags.len);
        @memset(field, false);
        var unresolved = false;
        for (m.tags, m.datas) |t, data| switch (t) {
            .call => {
                const callee = m.calleeOf(data.lhs) orelse continue;
                // An entry is a platform's function, never one of this module.
                if (callee[0] == m.in.module) continue;
                const c = (try m.declContract(callee)) orelse continue;
                if (!c.entry) continue;
                const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(data.rhs)), Bir.Inst.Index);
                if (args.len != 1 or m.tags[args[0].int()] != .record) continue;
                for (m.bir.extraSlice(Bir.inlineRange(m.datas[args[0].int()]), Bir.Field)) |fd| {
                    const ft = m.fnType(m.typeOfInst(fd.value.int())) orelse continue;
                    if (m.isMarkup(ft.result.toOptional())) field[fd.value.int()] = true;
                }
            },
            .schema_value_ref, .schema_expr_ref => unresolved = true,
            else => {},
        };
        m.view_fields = field;
        if (unresolved) return r;
        // A declaration named anywhere else is no view's.
        const named = try m.arena.alloc(bool, m.bir.decls.len);
        @memset(named, false);
        const by_entry = try m.arena.alloc(bool, m.bir.decls.len);
        @memset(by_entry, false);
        for (m.tags, m.datas, 0..) |t, data, i| if (t == .top and data.lhs < named.len) {
            if (field[i]) by_entry[data.lhs] = true else named[data.lhs] = true;
        };
        if (m.in.dispatch) |dt| for (dt.terms) |term| switch (term) {
            .top => |u| if (u.decl.int() < named.len) {
                named[u.decl.int()] = true;
            },
            .param, .ext, .derived, .ext_derived, .primitive, .undetermined, .field, .identity, .text, .codec => {},
        };
        for (m.bir.decls, 0..) |d, di| {
            if (d.kind != .value or named[di]) continue;
            const body = (d.body.unwrap() orelse continue).int();
            const root = if (d.params != 0) body else if (m.tags[body] == .lambda) m.datas[body].rhs else continue;
            if (root < r.len and m.tags[root] == .markup) {
                r[root] = true;
                // Published only where the lowering reads a handler of the
                // root at its event: a root with none is walked as any
                // markup is, and an importer may show it anywhere (#3282).
                if (!by_entry[di] and try m.readsHandlerAtEvent(root)) absent[di] = true;
            }
        }
        for (field, 0..) |is, i| if (is and m.tags[i] == .lambda) {
            const root = m.datas[i].rhs;
            if (root < r.len and m.tags[root] == .markup) r[root] = true;
        };
        return r;
    }

    /// Kernel §6 rule 12, *A handler read at the event*, fact 1 (b): a
    /// reference to another module's declaration that its module reads as
    /// a view's root with no entry of its own naming it (`Published.views`)
    /// is the callee of a call that is a piece of a view's markup here: the
    /// value of a hole that a view root of this module (`viewRoots`)
    /// reaches through elements and fragments alone, or the first argument
    /// of an `Html.map` call that is one, at any depth. Any other reference
    /// is refused at it: there a lowering can keep a closure of a render in
    /// a row, an arm or a helper's call, which the other module read as
    /// none. The `inline` lowering refuses each such place too; this check
    /// does not rest on that (code reader CR15's U2).
    fn checkPieces(m: *Mod) Allocator.Error!void {
        const units = m.loc.units;
        defer m.loc.units = units;
        const dt = m.in.dispatch;
        var any = false;
        for (m.tags, 0..) |t, i| if (t == .ext_value and m.isPublishedView(@intCast(i))) {
            any = true;
            break;
        };
        // A method call, or evidence, of the module can name one too (a
        // `Dispatch` term, with no `ext_value` instruction).
        if (!any) if (dt) |d| for (d.terms) |term| switch (term) {
            .ext => |u| if (m.isPublishedViewOf(u.module.int(), @backingInt(u.value))) {
                any = true;
                break;
            },
            else => {},
        };
        if (!any) return;
        const ok = try m.arena.alloc(bool, m.tags.len);
        @memset(ok, false);
        const roots = try m.viewRoots();
        for (roots, 0..) |is, i| if (is) m.markPieces(@fromBackingInt(m.datas[i].lhs), ok);
        // A program's own record names another module's view as its `view`:
        // that root is the page, which fact 1 (a) reads where it is written.
        if (m.view_fields) |fields| for (fields, 0..) |is, i| if (is) {
            ok[i] = true;
        };
        for (m.tags, 0..) |t, i| if (t == .ext_value and !ok[i] and m.isPublishedView(@intCast(i))) {
            try m.refusePiece(@intCast(i), if (m.calleeOf(@intCast(i))) |x| try m.refName(x) else "<value>");
        };
        // A method call is a piece where its site's instruction is one
        // (`markPiece`); a view named in evidence, or in the evidence a
        // site hands its callee, is never one.
        const d = dt orelse return;
        for (d.sites) |site| {
            const at = site.inst.int();
            var bad = false;
            if (site.callee.unwrap()) |ti| {
                if (m.termIsView(d, ti) and !ok[at]) bad = true;
                if (try m.namesView(d, d.term(ti).argsOf(), 0)) bad = true;
            }
            if (try m.namesView(d, site.evidence, 0)) bad = true;
            if (bad) try m.refusePiece(at, "<method call>");
        }
    }

    fn refusePiece(m: *Mod, inst: u32, base: []const u8) Allocator.Error!void {
        try m.lines.append(m.gpa, .{ .inst = inst, .token = m.tokens[inst], .kind = .callsite, .op = "value", .base = base, .refused = true, .cause = .call, .detail = "another module's view, whose handlers it reads where their event fires, is used here as no piece of a view's markup: a lowering can keep what a render of it made" });
    }

    /// Whether dispatch term `ti` names another module's published view.
    fn termIsView(m: *const Mod, dt: *const Dispatch, ti: Dispatch.TermIndex) bool {
        return switch (dt.term(ti)) {
            .ext => |u| m.isPublishedViewOf(u.module.int(), @backingInt(u.value)),
            else => false,
        };
    }

    /// Whether a term of the run `r` of `dt.args`, or one below it, names
    /// another module's published view.
    fn namesView(m: *const Mod, dt: *const Dispatch, r: Dispatch.Range, depth: u32) Allocator.Error!bool {
        if (depth > 64) return true;
        for (dt.argsAt(r)) |ti| {
            if (m.termIsView(dt, ti)) return true;
            if (try m.namesView(dt, dt.term(ti).argsOf(), depth + 1)) return true;
        }
        return false;
    }

    /// Whether the `ext_value` instruction `inst` names a declaration its
    /// module publishes as a view root of fact 1 (b) (`Published.views`).
    fn isPublishedView(m: *const Mod, inst: u32) bool {
        const d = m.datas[inst];
        return m.isPublishedViewOf(d.lhs, d.rhs);
    }

    fn isPublishedViewOf(m: *const Mod, module: u32, value: u32) bool {
        if (module >= m.in.provenance.len or module >= m.shared.published.len) return false;
        const decl = (m.provenanceOf(module).valueDecl(value) orelse return false).int();
        const p = m.publishedOf(module) orelse return false;
        return decl < p.views.len and p.views[decl];
    }

    /// `checkPieces`: the callees of the pieces that markup node `root`
    /// reaches through elements and fragments alone.
    fn markPieces(m: *const Mod, root: Bir.ExtraIndex, ok: []bool) void {
        const bir = m.bir;
        switch (bir.markupKind(root)) {
            .element => {
                const e = bir.extraData(root, Bir.MarkupElement);
                for (bir.extraSlice(.{ .start = e.children_start, .end = e.children_end }, Bir.ExtraIndex)) |c| m.markPieces(c, ok);
            },
            .fragment => {
                const fr = bir.extraData(root, Bir.MarkupFragment);
                for (bir.extraSlice(.{ .start = fr.children_start, .end = fr.children_end }, Bir.ExtraIndex)) |c| m.markPieces(c, ok);
            },
            .hole => m.markPiece(bir.extraData(root, Bir.MarkupHole).value.int(), ok, 0),
            .component, .text, .@"for", .show => {},
        }
    }

    /// `markPieces`: the hole value `v` is a piece where it calls a function
    /// of another module, or a method (its site's callee is one), or is an
    /// `Html.map` of one.
    fn markPiece(m: *const Mod, v: u32, ok: []bool, depth: u32) void {
        if (depth > 16) return;
        if (m.tags[v] == .method_call) {
            ok[v] = true;
            return;
        }
        if (m.tags[v] != .call) return;
        const callee = m.datas[v].lhs;
        if (m.tags[callee] != .ext_value) return;
        ok[callee] = true;
        // `Html.map piece f`: the piece is its first argument.
        const t = m.calleeOf(callee) orelse return;
        if (t[0] >= m.names.module_names.len or !std.mem.eql(u8, m.names.module_names[t[0]], "Html") or !std.mem.eql(u8, m.names.declName(t[0], t[1]), "map")) return;
        const args = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[v].rhs)), Bir.Inst.Index);
        if (args.len >= 1) m.markPiece(args[0].int(), ok, depth + 1);
    }

    /// Whether the build's markup lowering evaluates the hole value `inst`
    /// at most once in each evaluation of its function (`Options.holes_once`).
    pub fn holeOnce(m: *const Mod, inst: u32) bool {
        return std.sort.binarySearch(u32, m.holes_once, inst, struct {
            fn order(a: u32, b: u32) std.math.Order {
                return std.math.order(a, b);
            }
        }.order) != null;
    }

    /// Whether the call `inst` is not pure and total for certain
    /// (`Options.not_total_calls`).
    pub fn notTotalCall(m: *const Mod, inst: u32) bool {
        return std.sort.binarySearch(u32, m.not_total_calls, inst, struct {
            fn order(a: u32, b: u32) std.math.Order {
                return std.math.order(a, b);
            }
        }.order) != null;
    }

    /// Whether the build's markup lowering reads the handler `inst` where its
    /// event fires (`Options.handlers_at_event`).
    pub fn handlerAtEvent(m: *const Mod, inst: u32) bool {
        return std.sort.binarySearch(u32, m.handlers_at_event, inst, struct {
            fn order(a: u32, b: u32) std.math.Order {
                return std.math.order(a, b);
            }
        }.order) != null;
    }

    /// Whether the build's lowering calls the program record's field named
    /// `sym` only with arguments it makes for the call (`Options.hands_own`).
    pub fn handsOwn(m: *const Mod, sym: InternPool.Symbol) bool {
        const i = m.in.interner orelse return false;
        for (m.hands_own) |name| if (i.find(name)) |s| if (s == sym) return true;
        return false;
    }

    /// Whether the markup root `root` holds, among its own values, a handler
    /// that the build's lowering reads where its event fires (kernel §6
    /// rule 12, *A handler read at the event*): the only values whose walk a
    /// view root changes (`Frame` reads `viewRoot` there alone).
    fn readsHandlerAtEvent(m: *Mod, root: u32) Allocator.Error!bool {
        if (m.handlers_at_event.len == 0) return false;
        var ops: std.ArrayList(Bir.Inst.Index) = .empty;
        defer ops.deinit(m.gpa);
        try m.bir.markupValues(m.gpa, @fromBackingInt(m.datas[root].lhs), &ops);
        for (ops.items) |o| if (m.handlerAtEvent(o.int())) return true;
        return false;
    }

    /// Kernel §7, *A constant read once*: the one instruction of the module
    /// that names its declaration `d`, a constant that is not `pub` and is no
    /// function, in a build that is not `--library`; `none` otherwise. A name
    /// a `via` keeps unresolved (`schema_value_ref`, `schema_expr_ref`) is
    /// read by its text, so a module with one has no such instruction.
    pub fn soleReference(m: *Mod, d: u32) Allocator.Error!u32 {
        if (d >= m.bir.decls.len) return none;
        // A `--library` build has no such instruction; another reads
        // `library` only where it finds one (`Result.library_read`).
        if (m.library) {
            m.library_read = true;
            return none;
        }
        const x = try m.soleReferenceOf(d);
        if (x != none) m.library_read = true;
        return x;
    }

    fn soleReferenceOf(m: *Mod, d: u32) Allocator.Error!u32 {
        const refs = m.sole_refs orelse blk: {
            const r = try m.arena.alloc(u32, m.bir.decls.len);
            @memset(r, none);
            const seen = try m.arena.alloc(bool, m.bir.decls.len);
            @memset(seen, false);
            var unresolved = false;
            for (m.tags, m.datas, 0..) |t, data, i| switch (t) {
                .top => if (data.lhs < r.len) {
                    r[data.lhs] = if (seen[data.lhs]) none else @intCast(i);
                    seen[data.lhs] = true;
                },
                .schema_value_ref, .schema_expr_ref => unresolved = true,
                else => {},
            };
            if (unresolved) @memset(r, none);
            m.sole_refs = r;
            break :blk r;
        };
        const decl = m.bir.decls[d];
        if (decl.is_pub or decl.kind != .value or try m.isFunction(.{ m.in.module, d })) return none;
        if (!m.runsAtLoad(d)) return none;
        return refs[d];
    }

    /// Whether the backend defines declaration `d` of the module as a plain
    /// constant, evaluated once, where the module loads
    /// (`Convention.definitionOf`, the answer `Lower` reads): not a memo per
    /// evidence, as a constant with a `where` clause is (`thunk`).
    pub fn runsAtLoad(m: *const Mod, d: u32) bool {
        const dt = m.in.dispatch orelse return false;
        return Convention.definitionOf(dt, m.bir, d) == .constant;
    }

    /// Whether the declaration is a function: a reference to it is a function value.
    pub fn isFunction(m: *Mod, t: [2]u32) Allocator.Error!bool {
        const d = m.declOf(t) orelse return false;
        if (!d.kind.isValue()) return false;
        if (d.params != 0) return true;
        const body = d.body.unwrap() orelse return false;
        return m.in.birs.at(t[0]).instTag(body) == .lambda;
    }

    /// The contract of declaration `t`, or null when nothing is known of it.
    pub fn declContract(m: *Mod, t: [2]u32) Allocator.Error!?*const Contract.Contract {
        if (t[0] != m.in.module) {
            if (t[0] >= m.readers.len) return null;
            if (m.readers[t[0]] == null) {
                const from = m.publishedOf(t[0]) orelse return null;
                m.readers[t[0]] = try Contract.Reader.init(m.arena, from);
            }
            return m.readers[t[0]].?.contract(m.gpa, m.arena, &m.loc, t[1]);
        }
        const d = m.bir.decls[t[1]];
        if (!d.kind.isValue()) return null;
        if (m.bir.ownSlotsV2(d).len != 0) {
            if (!m.worded_done[t[1]]) {
                m.worded_done[t[1]] = true;
                m.contracts[t[1]] = try m.wordedContract(t[1]);
                m.contractChanged(t[1]);
            }
            return m.contracts[t[1]];
        }
        return m.contracts[t[1]];
    }

    // ---- code that the walk does not follow --------------------------------------

    /// What the code that dispatch edge `e` names can do with a value it is
    /// handed (kernel §6.11): write it, keep it, or nothing that a contract
    /// says (`no_contract`: unknown code, which keeps what it is handed).
    /// The code is called by code that the walk does not follow — a
    /// function the compiler derives, or code handed evidence — so the fact
    /// is read off the callee's contract, never off its name, and a missing
    /// fact is the pessimistic one: another module's derived method with no
    /// published fact can write and keep. Code with no fact can also host a
    /// writer or a reader (`hosts`, kernel §13 item 12, *A defect*, (d)): a
    /// method bound to a value (`pub go = hostGo`) runs whatever function
    /// the value is. Before, no fallback said so, and hosting evidence of
    /// that kind was refused only where the value met the default use at
    /// its definition (code reader CR14's U3).
    pub fn edgeEffect(m: *Mod, e: Edges.Edge) Allocator.Error!Contract.Effect {
        const target: [2]u32 = switch (e) {
            .top => |d| .{ m.in.module, d },
            .ext => |x| blk: {
                if (x.module.int() >= m.in.provenance.len) return .{ .no_contract = true, .runs_on = true, .hosts = true };
                const d = m.provenanceOf(x.module.int()).valueDecl(x.value) orelse return .{ .no_contract = true, .runs_on = true, .hosts = true };
                break :blk .{ x.module.int(), d.int() };
            },
            // This module's row: its body is walked with the edges (`through_rows`).
            .derived => return .{},
            .ext_derived => |u| {
                const owner = m.in.types.entries[@backingInt(u.type)].module;
                for ([_]u32{ u.module.int(), owner.int() }) |mi| {
                    if (mi >= m.shared.published.len) continue;
                    const p = m.publishedOf(mi) orelse continue;
                    if (Contract.derivedFact(p, @backingInt(u.type), @backingInt(u.kind))) |x| return x;
                }
                // Not `runs_on`, which each other fallback says: a derived
                // method calls only the well-known `eq` and `compare` of its
                // parts, and neither may suspend, so it cannot park its fiber
                // masked or lent (kernel §13 item 12, row 5). With the bit,
                // a comparison of two constants of a type whose module
                // published no fact was refused (the review of #2743).
                return .{ .writes = true, .keeps = true, .no_contract = true, .hosts = true };
            },
            // The compiler's own comparisons and codecs: they read their
            // operands; what they call is an edge of its own.
            .primitive, .undetermined, .codec => return .{},
        };
        // A function's contract says what a call of it does. One that asks its
        // caller for functions that answer their own (`Contract.asksOwn`)
        // writes, for code that follows none of them.
        // A function that stores into a cell it is handed (`Contract.renew`,
        // kernel §13) changes what the cell holds where the code that runs it
        // does not follow it: it writes, and keeps what it stores.
        if (try m.declContract(target)) |c| if (c.arity != 0) return .{ .writes = c.writes() or c.renews() or c.asksOwn(), .keeps = c.escapes() or c.renews(), .rewrites = Contract.rewritesFn(c), .runs_on = c.runs_on, .hosts = c.hosts, .hosts_forked = c.hosts_forked };
        // A constant's contract says what its value holds, not what a call
        // of it does: a method written `pub eq = keeper` has no fact here,
        // nor has a function whose walk gave up. Only a declaration whose
        // own type is no function names no code (research report 129 §6).
        // A `foreign` that does not suspend (`pure`, `impure`) cannot park
        // its fiber masked or lent, and starts no fiber of its own: the
        // evidence it calls is an edge of its own (kernel §13 item 12, *A
        // defect*, (d)). It has no contract, as the fallback below says.
        if (m.declOf(target)) |d| if (d.kind == .foreign_value and d.rung != .suspends) return .{ .no_contract = true };
        if (try m.isFunction(target)) return .{ .no_contract = true, .runs_on = true, .hosts = true };
        if (m.valueIsFunction(target)) |is_fn| if (!is_fn) return .{};
        return .{ .no_contract = true, .runs_on = true, .hosts = true };
    }

    /// Whether the value of declaration `t` is a function, by its type
    /// scheme; null where this module has no scheme of it (another module).
    fn valueIsFunction(m: *const Mod, t: [2]u32) ?bool {
        if (t[0] != m.in.module or t[1] >= m.in.decl_scheme.len) return null;
        const scheme = m.in.decl_scheme[t[1]];
        if (scheme == .none) return null;
        return m.fnType(scheme) != null;
    }

    /// The text of a refusal of evidence with effect `x` (`Frame.evidence`).
    pub fn evidenceText(x: Contract.Effect) []const u8 {
        if (x.writes) return "a function that writes its parameter is handed as evidence";
        if (x.keeps) return "a function that keeps its parameter is handed as evidence";
        if (x.rewrites) return "a function that changes a value after it handed it to a function parameter is handed as evidence";
        return "a function with no contract is handed as evidence";
    }

    /// What the code that the terms `roots` name can do, through the body
    /// of each derived row of this module that they name, at any depth: the
    /// join of the effects of their edges (`edgeEffect`), and which texts of
    /// a refusal of evidence those edges make (`evidenceText`, a bit each).
    /// A row's answer is kept while the module's contracts stay the same
    /// (`rowInfo`), so a row's body is read once for each set of contracts,
    /// not once for each term that names it (kernel §8).
    pub fn termsInfo(m: *Mod, roots: []const Dispatch.TermIndex) Allocator.Error!RowInfo {
        const dt = m.in.dispatch orelse return .{};
        const arena = m.walk_arena.allocator();
        var edges: std.ArrayList(Edges.Edge) = .empty;
        defer edges.deinit(arena);
        try Edges.termsEdges(&edges, arena, dt, roots, false);
        m.loc.units +|= edges.items.len * Loc.lookup_units;
        var r: RowInfo = .{};
        for (edges.items) |e| switch (e) {
            .derived => |j| if (j < dt.derived.len) r.add(try m.rowInfo(j)),
            .top, .ext, .ext_derived, .primitive, .undetermined, .codec => r.addEffect(try m.rowEdgeEffect(e)),
        };
        return r;
    }

    /// `termsInfo` of the body of derived row `j`, kept until a contract of
    /// a declaration of the module that it read changes (`contractChanged`):
    /// `edgeEffect` reads nothing else that changes. The rows that `j` reaches and that are not kept are
    /// solved together, a row at a time from a worklist: a row's answer only
    /// grows, by at most ten bits, so each row is read again at most
    /// ten times for each row that names it.
    fn rowInfo(m: *Mod, j: u32) Allocator.Error!RowInfo {
        if (m.row_gen[j] == m.gen) return m.row_info[j];
        // Past the budget no walk goes on (kernel §8): the row is code
        // that writes and keeps, and the declaration gives up.
        if (m.overBudget()) {
            var x: RowInfo = .{};
            x.addEffect(.{ .writes = true, .keeps = true, .no_contract = true, .hosts = true });
            return x;
        }
        const dt = m.in.dispatch.?;
        const arena = m.walk_arena.allocator();
        var rows: std.ArrayList(u32) = .empty;
        defer rows.deinit(arena);
        // Per row of `rows`: its own edges' answer, and the rows it names.
        var direct: std.ArrayList(RowInfo) = .empty;
        defer direct.deinit(arena);
        var deps: std.ArrayList([]const u32) = .empty;
        defer deps.deinit(arena);
        var edges: std.ArrayList(Edges.Edge) = .empty;
        defer edges.deinit(arena);
        var names: std.ArrayList(u32) = .empty;
        defer names.deinit(arena);
        try rows.append(arena, j);
        m.row_slot[j] = 0;
        m.row_slot_gen[j] = m.gen;
        var next: usize = 0;
        while (next < rows.items.len) : (next += 1) {
            // Past the budget the rows are not read on (kernel §8). The
            // slots of this call's rows are let go, so no later call reads
            // a slot of a list it did not build.
            if (m.overBudget()) {
                for (rows.items) |k| m.row_slot_gen[k] = m.gen - 1;
                var x: RowInfo = .{};
                x.addEffect(.{ .writes = true, .keeps = true, .no_contract = true, .hosts = true });
                return x;
            }
            const r = rows.items[next];
            edges.clearRetainingCapacity();
            try Edges.termsEdges(&edges, arena, dt, dt.argsAt(dt.derived[r].body), false);
            m.loc.units +|= call_units + edges.items.len * Loc.lookup_units;
            var own: RowInfo = .{};
            names.clearRetainingCapacity();
            for (edges.items) |e| switch (e) {
                .derived => |k| {
                    if (k >= dt.derived.len) continue;
                    if (m.row_gen[k] == m.gen) {
                        own.add(m.row_info[k]);
                        continue;
                    }
                    if (m.row_slot_gen[k] != m.gen) {
                        m.row_slot_gen[k] = m.gen;
                        m.row_slot[k] = @intCast(rows.items.len);
                        try rows.append(arena, k);
                    }
                    try names.append(arena, m.row_slot[k]);
                },
                .top, .ext, .ext_derived, .primitive, .undetermined, .codec => own.addEffect(try m.rowEdgeEffect(e)),
            };
            try direct.append(arena, own);
            try deps.append(arena, try arena.dupe(u32, names.items));
        }
        // The rows that name each row, and the least answer of all of them.
        const n = rows.items.len;
        const named_by = try arena.alloc(std.ArrayList(u32), n);
        @memset(named_by, .empty);
        for (deps.items, 0..) |ds, i| for (ds) |d| try named_by[d].append(arena, @intCast(i));
        const got = try arena.dupe(RowInfo, direct.items);
        var work: std.ArrayList(u32) = .empty;
        defer work.deinit(arena);
        for (0..n) |i| try work.append(arena, @intCast(i));
        while (work.pop()) |i| {
            var x = direct.items[i];
            for (deps.items[i]) |d| x.add(got[d]);
            m.loc.units +|= 1 + deps.items[i].len;
            if (RowInfo.eql(x, got[i])) continue;
            got[i] = x;
            for (named_by[i].items) |up| try work.append(arena, up);
        }
        for (rows.items, got) |r, x| {
            m.row_info[r] = x;
            m.row_gen[r] = m.gen;
        }
        return m.row_info[j];
    }

    /// The contract of declaration `di` changed: the answers of `rowInfo`
    /// kept so far are dropped if one read the old one (`row_read`).
    pub fn contractChanged(m: *Mod, di: u32) void {
        if (!m.row_read.isSet(di)) return;
        m.gen += 1;
        m.row_read.unsetAll();
    }

    /// `edgeEffect` for `rowInfo` and `termsInfo`: a declaration of this
    /// module that it reads is noted (`contractChanged`).
    /// The bit is set after the read: a first read of a worded contract
    /// changes it (`declContract`), and that change must not clear the bits
    /// of the reads before it.
    fn rowEdgeEffect(m: *Mod, e: Edges.Edge) Allocator.Error!Contract.Effect {
        const x = try m.edgeEffect(e);
        switch (e) {
            .top => |d| if (d < m.row_read.bit_length) m.row_read.set(d),
            // Only a declaration of this module has a read bit.
            .ext, .derived, .ext_derived, .primitive, .undetermined, .codec => {},
        }
        return x;
    }

    /// For each derived method of a nominal type that this module emits:
    /// what the methods it calls, at any depth, can do (`edgeEffect`). A
    /// row's evidence parameters are judged where it is used. Each row is
    /// read once (`rowInfo`), with every contract of the module known.
    fn derivedFacts(m: *Mod) Allocator.Error![]const Contract.DerivedFact {
        const dt = m.in.dispatch orelse return &.{};
        var out: std.ArrayList(Contract.DerivedFact) = .empty;
        for (dt.derived, 0..) |row, ri| {
            const t = switch (row.shape) {
                .nominal => |id| id,
                .record, .tuple, .unit => continue,
            };
            const x = (try m.rowInfo(@intCast(ri))).effect;
            try out.append(m.arena, .{ .type = @backingInt(t), .kind = @backingInt(row.kind), .effect = x });
        }
        return out.items;
    }

    // ---- the signature of a declaration ------------------------------------------

    const Sig = struct { params: []PlaceId, result: PlaceId, vars: []const Var, fnt: ?TypeStore.Structure.Func };

    /// The type of a signature's result, or `null`.
    fn sigResult(sig: Sig) ?Var {
        return if (sig.fnt) |ft| ft.result else null;
    }

    fn sigOf(m: *Mod, di: u32) Allocator.Error!?Sig {
        const scheme: Var.Optional = if (di < m.in.decl_scheme.len) m.in.decl_scheme[di] else .none;
        const ft = m.fnType(scheme) orelse return null;
        const vars = m.in.store.vars(ft.params);
        const params = try m.walk_arena.allocator().alloc(PlaceId, vars.len);
        for (params, vars) |*p, v| p.* = try m.placeOf(v.toOptional());
        return .{ .params = params, .result = try m.placeOf(ft.result.toOptional()), .vars = vars, .fnt = ft };
    }

    /// The contract with no flag and no source: where a group's rounds start.
    fn bottom(m: *Mod, di: u32) Allocator.Error!?*const Contract.Contract {
        const d = m.bir.decls[di];
        const sig = (try m.sigOf(di)) orelse return null;
        if (sig.params.len != d.params) {
            // A function value declared with no parameter: its contract is
            // the lambda's that its body is (`walkDecl`), so its rounds start
            // where a function of the lambda's parameters does. With no
            // contract at the start, a member walked before it read it as
            // unknown code, and contracts only grow: whether a parameter
            // escaped depended on the order of the walk (research report 141).
            const body = d.body.unwrap() orelse return null;
            if (d.params != 0 or m.tags[body.int()] != .lambda) return null;
            const lparams = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[body.int()].lhs)), Bir.Inst.Index);
            if (lparams.len != sig.params.len) return null;
        }
        const tys = try m.walk_arena.allocator().alloc(Var.Optional, sig.vars.len);
        for (tys, sig.vars) |*t, v| t.* = v.toOptional();
        return m.bottomContract(sig.params, tys, sig.result);
    }

    /// `emptyContract`, and for each parameter of a function type the
    /// contract of a function that the body does nothing with. A parameter
    /// with no function contract is one that the checker does not follow: a
    /// caller hands it a function as to the default. So the rounds of a
    /// group, whose contracts only grow, must not start from that.
    pub fn bottomContract(m: *Mod, params: []const PlaceId, tys: []const Var.Optional, result: PlaceId) Allocator.Error!*Contract.Contract {
        const c = try m.emptyContract(params, result);
        const fns = @constCast(c.fns);
        for (fns, tys) |*f, ty| f.* = try m.bottomFn(ty);
        // A body that answers no function yet (kernel §6 rule 2, *A function
        // a body answers*, *A field called as a method*).
        c.answers = &.{};
        const known = try m.arena.alloc(bool, c.res.len);
        @memset(known, true);
        c.fn_known = known;
        return c;
    }

    /// The contract of a function parameter of type `ty` that its owner does nothing with; null when `ty` is no function type.
    fn bottomFn(m: *Mod, ty: Var.Optional) Allocator.Error!?*const Contract.Fn {
        const ft = m.fnType(ty) orelse return null;
        const pvars = m.in.store.vars(ft.params);
        const arity: u32 = @intCast(pvars.len);
        const layouts = try m.arena.alloc(u32, arity + 1);
        const off = try m.arena.alloc(u32, arity + 1);
        var total: u32 = 0;
        for (pvars, 0..) |pv, k| {
            layouts[k] = try m.loc.layoutOf(try m.placeOf(pv.toOptional()));
            off[k] = total;
            total += @intCast(m.loc.layouts.items[layouts[k]].len);
        }
        off[arity] = total;
        layouts[arity] = try m.loc.layoutOf(try m.placeOf(ft.result.toOptional()));
        const supply = try m.arena.alloc([]const Src, total);
        @memset(supply, &.{});
        const free = try m.arena.alloc(bool, total);
        @memset(free, true);
        const fnc = try m.arena.create(Contract.Fn);
        fnc.* = .{ .arity = arity, .layouts = layouts, .off = off, .supply = supply, .free = free };
        return fnc;
    }

    pub fn emptyContract(m: *Mod, params: []const PlaceId, result: PlaceId) Allocator.Error!*Contract.Contract {
        const arity: u32 = @intCast(params.len);
        const layouts = try m.arena.alloc(u32, arity + 1);
        const off = try m.arena.alloc(u32, arity + 1);
        var total: u32 = 0;
        for (params, 0..) |p, k| {
            layouts[k] = try m.loc.layoutOf(p);
            off[k] = total;
            total += @intCast(m.loc.layouts.items[layouts[k]].len);
        }
        off[arity] = total;
        layouts[arity] = try m.loc.layoutOf(result);
        const flags = try m.arena.alloc(Contract.Flags, total);
        @memset(flags, 0);
        const res = try m.arena.alloc([]const Src, m.loc.layouts.items[layouts[arity]].len);
        @memset(res, &.{});
        const fns = try m.arena.alloc(?*const Contract.Fn, arity);
        @memset(fns, null);
        const c = try m.arena.create(Contract.Contract);
        // A body that answers no function yet: where a group's rounds start
        // (kernel §6 rule 2, *A function a body answers*).
        c.* = .{ .arity = arity, .layouts = layouts, .off = off, .flags = flags, .res = res, .fns = fns };
        return c;
    }

    // ---- worded rows (ownership-v2.md §2.13.6) --------------------------------------

    fn has(words: u32, w: W) bool {
        return words & w.bit() != 0;
    }

    fn wordedContract(m: *Mod, di: u32) Allocator.Error!?*const Contract.Contract {
        const d = m.bir.decls[di];
        const sig = (try m.sigOf(di)) orelse return null;
        const arity: u32 = @intCast(sig.params.len);
        const c = try m.emptyContract(sig.params, sig.result);
        const flags = @constCast(c.flags);
        const fns = @constCast(c.fns);
        const rl = c.layouts[arity];
        const res_es = m.loc.layoutEntries(rl);
        const gpa = m.gpa;
        var res = try gpa.alloc(std.ArrayList(Src), res_es.len);
        defer {
            for (res) |*r| r.deinit(gpa);
            gpa.free(res);
        }
        for (res) |*r| r.* = .empty;
        var pw = try gpa.alloc(u32, arity);
        defer gpa.free(pw);
        @memset(pw, 0);
        var rw: u32 = 0;
        for (m.bir.ownSlotsV2(d)) |s| {
            if (s[0] == Bir.own_result) rw = s[1] else if (s[0] < arity) pw[s[0]] = s[1];
        }
        borrowWords(m.bir.ownSlotsWalk(d), pw);
        if (arity != 0 and has(pw[0], .entry)) {
            // An `entry` without the state protocol is no word: its record
            // goes to code that the checker does not see, and a function of
            // it that writes is refused where the record is made
            // (ownership-v2.md §2.13.4 item 4; the shape test is v2's).
            const names: Prepass.EntryNames = if (m.in.interner) |i| .{ .update = i.find("update"), .settle = i.find("settle") } else .{ .update = null, .settle = null };
            if (Prepass.entryProtocol(m.bir, d, 0, names)) c.entry = true else pw[0] = 0;
        }
        // The record of an `entry` row escapes, for a caller (kernel §6
        // rule 13, *A call the protocol does not judge*, amended
        // 2026-12-25). The runtime keeps it, and the runtime is code that
        // the checker does not see. Only a call that names the row with its
        // one argument is judged by the protocol (`Frame.entryCall`), which
        // reads no bit of this parameter. Every other call reads this
        // contract: through a function value (`apply keep r`, `List.map rs
        // keep`) or of a row with more parameters (#3190, #3189). Before,
        // the record was read as borrowed there, so what its functions
        // captured had no other holder, and a list that the runtime kept was
        // written in place. The row's own word check does not compare
        // parameter 0 (`skip0` in `falseWord`, `ownWord`, `falseSwitch`),
        // so it compares what it compared before. The bit is set here and
        // not as `unknown`: that word would also put the record in the
        // result and make the row described, which changes what the check
        // compares against the result.
        if (c.entry) for (flags[c.off[0]..c.off[1]]) |*x| {
            x.* |= Contract.flag_e;
        };
        const rself = try m.selfLoc(sig.result);
        const relem = try m.loc.proj(sig.result, Step.elem);
        var described = false;
        for (0..arity) |j| {
            const w = pw[j];
            const pl = c.layouts[j];
            const pes = m.loc.layoutEntries(pl);
            const pself = try m.selfLoc(sig.params[j]);
            const is_fn = m.fnType(sig.vars[j].toOptional()) != null;
            if (is_fn) {
                for (flags[c.off[j]..c.off[j + 1]]) |*x| x.* |= Contract.flag_r;
                fns[j] = try m.wordedFn(sig, c, @intCast(j), w, iteratesParam(m.bir.ownSlotsWalk(d), @intCast(j)), cellborrowParam(m.bir.ownSlotsWalk(d), @intCast(j)), res);
                if (fns[j]) |x| if (m.forksParam(di, @intCast(j))) {
                    @constCast(x).forks = true;
                };
                if (has(w, .returned) or has(w, .stored) or has(w, .aliased)) described = true;
                if (has(w, .escaped) or has(w, .aliased)) for (flags[c.off[j]..c.off[j + 1]]) |*x| {
                    x.* |= Contract.flag_e;
                };
                continue;
            }
            // A parameter with no word is read by code that the checker does not see.
            const unknown = w == 0 or has(w, .unknown);
            // `shallow` (kernel §12): the operation reads the parameter's
            // storage and moves its values by reference, never reading what
            // they hold: no location below the storage is read.
            const shallow = !unknown and shallowParam(m.bir.ownSlotsWalk(d), j);
            // What goes into a `Ref` is its contents (kernel §13): the store
            // renews them (`cellstored` beside `cellwrite`), and a new cell
            // holds its value below its handle (`cellnew`). What a
            // `Deferred` is completed with (`cellcomplete`) escapes, as
            // every value behind a cell did before.
            const into_cell = has(w, .cellstored) and !has(pw[0], .cellwrite);
            // A cell's writers read its handle, not its contents: a store
            // drops them, and `update` and `modify` hand them to the
            // function (`flag_s`, below in `cellRow`).
            const handle_only = has(w, .cellwrite);
            for (pes, 0..) |pe, e| {
                const fl = &flags[c.off[j] + e];
                if (!has(w, .unused) and !(shallow and pe.loc != pself) and !(handle_only and pe.loc != pself)) fl.* |= Contract.flag_r;
                // What goes into a `Ref` is moved there (kernel §13 item 14,
                // rule (S)): each part is a demand at the call, judged as a
                // write of its atoms. What completes a `Deferred` is held
                // there and escapes (`cellcomplete`), and is not written.
                if (has(w, .consumed) and !(has(w, .cellstored) and !has(pw[0], .cellwrite))) fl.* |= Contract.flag_w;
                if (has(w, .written) and pe.loc == pself) fl.* |= Contract.flag_w;
                // A cell's handle is never `own`: a write of the cell asks nothing of the caller.
                if (has(w, .escaped) or into_cell or unknown) fl.* |= Contract.flag_e;
                const src: Src = .{ .kind = .param, .a = @intCast(j), .e = @intCast(e) };
                // A word that puts the location in the result, where the
                // result has no location to hold it (an `Int`, a `Maybe Int`,
                // `⊤`, a phantom type): the answer is the same JavaScript
                // value, and a cast reads it back, so the cells escape here,
                // as a walked cast's do (`narrowed`, kernel §3.4). Placed
                // nowhere is never "gone" (research report 150).
                if (has(w, .aliased) or unknown) {
                    described = true;
                    c.nonlinear = true;
                    for (res) |*r| try r.append(gpa, src);
                    if (!try m.placedAnywhere(sig.result, res_es)) fl.* |= Contract.flag_e;
                    // At any place of the result: at a type variable of the
                    // result of another type than the location's, a cast
                    // (`aliased a → b`, JavaScript `[a]`; research report 151).
                    if (has(w, .aliased) and try m.aliasedCasts(sig.vars[j], pe.loc, sigResult(sig), res_es)) c.casts = true;
                }
                if (has(w, .returned)) {
                    described = true;
                    var found = false;
                    for (res_es, 0..) |re, ri| if (m.holdsAt(pe, re)) {
                        if (re.loc == pe.loc) found = true;
                        try res[ri].append(gpa, src);
                    };
                    if (!found) for (res) |*r| try r.append(gpa, src);
                    if (!try m.placedSafely(sig.result, res_es, pe)) fl.* |= Contract.flag_e;
                    if (try m.castsAt(sig.params[j], sig.result, sig.vars[j], sigResult(sig), pe)) c.casts = true;
                }
                if (has(w, .stored)) {
                    described = true;
                    const elem_typed = try m.typesOne(sig.vars[j], m.elemType(sigResult(sig)));
                    if (!try m.intoElems(res, sig.result, relem, pe, src, elem_typed)) fl.* |= Contract.flag_e;
                    if (relem) |pr| {
                        if (try m.castsAt(sig.params[j], pr.child, sig.vars[j], m.elemType(sigResult(sig)), pe)) c.casts = true;
                    } else if (pe.kind.wide()) c.casts = true;
                }
            }
        }
        // The result's own words. `fresh` says that each location of the
        // result holds new cells, and nothing more: a row builds no run, so no
        // rule derives that two locations hold two cells (`(n) => { const r =
        // {}; return {a: r, b: r}; }` is as true of `fresh { a : R, b : R }`
        // as two objects are). They are one site, `0`, so the cells of two
        // locations are one cell to the caller (kernel §4.2, §4.4; research
        // report 156). `exclusive` says that no new cell is at two places or
        // two paths: one site for each location, so a builder's storage and
        // its elements are two cells. A cell's handle (`cellnew`,
        // `cellempty`) is one new cell at each location of its own. A row that
        // makes one new list (`copyof` and its kin) has one site, `0`.
        if (has(rw, .fresh) or has(rw, .exclusive)) {
            described = true;
            const sites = has(rw, .exclusive);
            // `hollow` (kernel §12 item 8): the result holds no value of a
            // type variable, so the row names no cell there and the
            // location holds none.
            const none_at_var = hollowResult(m.bir.ownSlotsWalk(d));
            for (res, 0..) |*r, ri| {
                if (none_at_var and res_es[ri].kind == .@"var") continue;
                try r.append(gpa, Src.fresh(if (sites) @intCast(ri) else 0, false));
            }
        }
        // The rows of a cell (kernel §13): a new cell's handle and contents,
        // a loan of the contents, and what a store leaves in them.
        var renew: ?[]std.ArrayList(Src) = null;
        defer if (renew) |rn| {
            for (rn) |*r| r.deinit(gpa);
            gpa.free(rn);
        };
        if (try m.cellRow(sig, c, pw, rw, res, &renew)) {
            described = true;
            c.cell_row = true;
        }
        // A store is a row of a cell too, though it answers nothing: what it
        // stores at a type variable is the value there as it is, and each
        // part of it is a demand (kernel §13 item 14, rule (S); `Frame.apply`).
        for (pw) |w| if (has(w, .cellstored)) {
            c.cell_row = true;
        };
        // `copyof` of a record (`Record.copy`, kernel §11): a new object
        // whose fields hold parameter 0's values. The result's locations
        // are one row here, which cannot say which of them are the new
        // slots, so each holds a new cell and each of parameter 0's; a direct
        // call is applied precisely (`Frame.recordCopy`).
        if (has(rw, .copyof) and arity == 1 and m.isRecordPlace(sig.result)) {
            described = true;
            c.record_copy = true;
            c.nonlinear = true;
            for (res) |*r| {
                try r.append(gpa, Src.fresh(0, false));
                for (0..m.loc.layoutEntries(c.layouts[0]).len) |e| try r.append(gpa, .{ .kind = .param, .a = 0, .e = @intCast(e) });
            }
            // No location to hold the values: they escape (research report 150).
            for (m.loc.layoutEntries(c.layouts[0]), 0..) |pe, e| if (!try m.placedSafely(sig.result, res_es, pe)) {
                flags[c.off[0] + e] |= Contract.flag_e;
            };
        } else if (has(rw, .copyof) or has(rw, .concatenated) or has(rw, .prepended)) {
            described = true;
            for (res_es, 0..) |re, ri| if (re.loc == rself) try res[ri].append(gpa, Src.fresh(0, false));
            if (arity > 0 and !has(rw, .prepended)) try m.elemsToElems(res, sig, c, 0);
            if (arity > 1 and !has(rw, .copyof)) try m.elemsToElems(res, sig, c, 1);
            if (has(rw, .concatenated) and arity > 0) try m.selfToSelf(res, sig, c, 0);
            if (has(rw, .prepended) and arity > 1) try m.selfToSelf(res, sig, c, 1);
        }
        if (has(rw, .builderdone) and arity > 0) {
            described = true;
            // A location of the builder that no location of the result holds
            // (`holdsAt`) is at every one of them, as `returned`'s is: never
            // at none (research report 148). A result of no location holds
            // none of them, and they escape (research report 150).
            for (m.loc.layoutEntries(c.layouts[0]), 0..) |pe, e| {
                const src: Src = .{ .kind = .param, .a = 0, .e = @intCast(e) };
                var found = false;
                for (res_es, 0..) |re, ri| if (m.holdsAt(pe, re)) {
                    found = true;
                    try res[ri].append(gpa, src);
                };
                if (!found) for (res) |*r| try r.append(gpa, src);
                if (!try m.placedSafely(sig.result, res_es, pe)) flags[c.off[0] + e] |= Contract.flag_e;
                if (try m.castsAt(sig.params[0], sig.result, sig.vars[0], sigResult(sig), pe)) c.casts = true;
            }
        }
        if ((has(rw, .elementof) or has(rw, .taken)) and arity > 0) {
            described = true;
            if (has(rw, .taken)) c.taken = true;
            if (try m.loc.proj(sig.params[0], Step.elem)) |pr| {
                const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
                // A location of the element that the list's layout does not
                // place (`up` is `none`) is a source no word names: the
                // pessimistic row (research report 148).
                if (std.mem.indexOfScalar(u32, pr.up, none) != null) try m.undescribed(c, res, sig.result, true);
                for (child, 0..) |ce, k| {
                    if (pr.up[k] == none) continue;
                    const src: Src = .{ .kind = .param, .a = 0, .e = @intCast(pr.up[k]) };
                    var found = false;
                    for (res_es, 0..) |re, ri| if (m.holdsAt(ce, re)) {
                        if (re.loc == ce.loc) found = true;
                        try res[ri].append(gpa, src);
                    };
                    if (!found) for (res) |*r| try r.append(gpa, src);
                    // An element answered at a type of no location (`elementof
                    // Int`): it escapes (research report 150).
                    if (!try m.placedSafely(sig.result, res_es, ce)) flags[c.off[0] + pr.up[k]] |= Contract.flag_e;
                    if (try m.castsAt(pr.child, sig.result, m.elemType(sig.vars[0]), sigResult(sig), ce)) c.casts = true;
                }
            } else try m.undescribed(c, res, sig.result, true);
        }
        // A result that comes from behind a cell or from JavaScript, or
        // that no word describes: the pessimistic row (`undescribed`).
        const pessimistic = pessimisticRow(rw) or !described;
        if (pessimistic) try m.undescribed(c, res, sig.result, has(rw, .unknown));
        // `position` on parameter `q` (kernel §6 rule 10, *A position*): an
        // element that `elementof` answers is the one at the position `q`
        // names, and where parameter 0 is `written returned` beside a `stored`
        // value, the result's other elements are parameter 0's at the other
        // positions. Only where the words read parameter 0 as a list whole:
        // a row that casts, places a location anywhere or is pessimistic says
        // no position.
        if (!pessimistic and !c.casts and !c.nonlinear and arity > 0) if (positionParam(m.bir.ownSlotsWalk(d), arity)) |q| {
            const at = has(rw, .elementof) and !has(rw, .taken);
            // With no `stored` value, the element at the position leaves the
            // result (`Dict.remove`, kernel §12): the other elements are
            // parameter 0's at the other positions all the same.
            const other = !at and has(pw[0], .written) and has(pw[0], .returned);
            if (at or other) if (try m.loc.proj(sig.params[0], Step.elem)) |pr| {
                for (res) |*r| for (r.items) |*s| if (s.kind == .param and s.a == 0 and std.mem.indexOfScalar(u32, pr.up, s.e) != null) {
                    s.p = Src.posOf(q, if (at) 0 else 1);
                };
            };
        };
        // A worded row builds no run (kernel §4.4): no part is tested against
        // another, so nothing derives that a cell is at one place of a summary
        // location of its result. Each such location that holds a cell is
        // `twice`, unless a word states the positions of what it puts there
        // (`statesPositions`): `(a) => [a, a]` is as true of `stored a →
        // fresh List a` as `(a) => [a]` is (research report 156).
        for (res, res_es, 0..) |*r, re, ri| {
            if (re.single) continue;
            const twice = for (r.items) |s| {
                if (pessimistic or !try m.statesPositions(sig, c, pw, rw, ri, s)) break true;
            } else false;
            if (twice) try r.append(gpa, Src.twice);
        }
        const out = @constCast(c.res);
        for (out, res) |*o, r| o.* = try Contract.normal(m.arena, r.items);
        if (renew) |rn| {
            const got = try m.arena.alloc(?[]const Src, c.flags.len);
            for (got, rn) |*g, r| g.* = if (r.items.len == 0) null else try Contract.normal(m.arena, r.items);
            c.renew = got;
            // The words state no count (kernel §13 item 5).
            c.renew_shared = true;
        }
        // Words say nothing of where another fiber can run (kernel §13 item 12).
        c.switches = true;
        if (std.debug.runtime_safety) {
            const q = m.quiet();
            defer m.loud(q);
            try m.checkWordedPlaced(sig, c, pw, rw);
            try m.checkWordedCasts(sig, c, pw, rw);
            try m.checkWordedTwice(sig, c, pw, rw);
            m.checkCorePhantoms(di, c);
        }
        return c;
    }

    /// The rows of core outside `Js` whose words name a new cell at a type
    /// variable of their result, each of which makes none there
    /// (`phantomAt`): `builder`'s holes; a key, which holds no cell; an empty
    /// dictionary; and the words `fresh` beside `copyof` or a callback's
    /// `aliased` answer, which names the cells that are there. `Js`'s rows
    /// answer JavaScript's primitives at a type variable (`same : … → fresh
    /// bool`), or never answer (`throw`).
    const core_phantoms = [_][2][]const u8{
        .{ "List", "builder" }, .{ "Dict", "keyIndex" }, .{ "Dict", "empty" },
        .{ "Record", "copy" },  .{ "Task", "raceOk" },   .{ "Task", "timeout" },
    };

    /// Safe builds: a row of core whose words name a new cell at a type
    /// variable of its result is one of `core_phantoms`, or of `Js` (kernel
    /// §6 rule 10, *What it does not judge*; §9). The check of core's worded
    /// bodies reads a new cell at a type variable as none, which is true of
    /// those rows: a new one stops every build until it is read and named.
    fn checkCorePhantoms(m: *Mod, di: u32, c: *const Contract.Contract) void {
        if (!m.in.isCore(m.in.module) or m.isJsModule(m.in.module)) return;
        const mod = m.names.module_names[m.in.module];
        const name = m.names.declName(m.in.module, di);
        for (m.loc.layoutEntries(c.layouts[c.arity]), c.res) |re, srcs| {
            if (re.kind != .@"var" or !hasKind(srcs, .fresh)) continue;
            for (core_phantoms) |n| {
                if (std.mem.eql(u8, n[0], mod) and std.mem.eql(u8, n[1], name)) break;
            } else std.debug.panic("ownership: the row {s}.{s} of core names a new cell at a type variable of its result, and is not one of the rows whose new cell there is none (ownership-kernel.md §6 rule 10, *What it does not judge*; `Check.core_phantoms`)", .{ mod, name });
            return;
        }
    }

    /// Whether a word of a row states where source `s` is at the summary
    /// location `ri` of the result, so that a cell it names is at one of the
    /// location's places when the arguments are apart (kernel §4.4, §6 rule
    /// 10; research reports 156, 157). The one reading of these words: the
    /// marker (`wordedContract`) and the safe-build check
    /// (`checkWordedTwice`) both call it, so they cannot read the words two
    /// ways (#2559: they did, on `stored` beside a `written returned`
    /// record). The words that state positions, each by its definition
    /// (`language.md` §5.4, `ownership-v2.md` §2.13.6):
    ///
    /// - `returned`, `builderdone`, the list of `prepended` and the elements of
    ///   `copyof` and `concatenated` put a location at the result's location
    ///   of the same place: the result there is the parameter's own positions,
    ///   or a copy of them, or the two lists one after the other;
    /// - `stored` beside the one `written returned` parameter (`put`,
    ///   `push`, `set`, `insertAt`, `focus`), where that parameter and the
    ///   result are lists at their roots (`oneStore`), is one write of one
    ///   position of that list, and the first parameter of `prepended` is the
    ///   one item in front: each at the result's element location or below it;
    /// - `exclusive` says that each new cell of the result is at one place.
    ///
    /// Any other placement — a word that puts a location below another place
    /// (a wide one over the result's parts), `stored` into a new list or
    /// beside a `written returned` parameter that is no list at its root,
    /// `elementof`, `taken`, `aliased`, a parameter with no word, `fresh`
    /// without `exclusive`, `Record.copy`'s values, every placement of a row
    /// whose result comes from behind a cell or from JavaScript — states no count.
    fn statesPositions(m: *Mod, sig: Sig, c: *const Contract.Contract, pw: []const u32, rw: u32, ri: usize, s: Src) Allocator.Error!bool {
        if (c.record_copy or pessimisticRow(rw)) return false;
        const re = m.loc.layoutEntries(c.layouts[c.arity])[ri];
        switch (s.kind) {
            .outside, .twice => return true,
            .fresh => return has(rw, .exclusive) or has(rw, .cellnew) or has(rw, .cellempty),
            // No row states what a function in a value answers, or a
            // decoding run of a parameter's schema (kernel §6 rule 14).
            .held, .decoded => return false,
            .answer => {
                const w = pw[s.a];
                const fnc = c.fns[s.a] orelse return false;
                if (has(w, .aliased)) return false;
                // `modify`'s result is its function's answer's first part, at the same place.
                if (has(w, .cellmodify)) {
                    const rplace = (try m.fnResultPlace(sig, s.a)) orelse return false;
                    const p0 = (try m.loc.proj(rplace, .{ .kind = .index, .payload = 0 })) orelse return false;
                    return try m.samePlaceBelow(p0, s.e, re.loc);
                }
                const ae = m.loc.layoutEntries(fnc.layouts[fnc.arity])[s.e];
                const at_place = has(w, .returned) and !has(w, .stored) and ae.loc == re.loc;
                const ft = m.fnType(sig.vars[s.a].toOptional()) orelse return false;
                const one_store = has(w, .stored) and !has(w, .returned) and try m.oneStore(sig, pw, s.a, ri, ft.result);
                return at_place or one_store;
            },
            .param => {
                const j = s.a;
                const w = pw[j];
                // A loan answers the contents, a new cell holds its value:
                // each at the same place (kernel §13).
                if (j == 0 and has(rw, .lent) and has(w, .cellread)) {
                    const pr = (try m.contentsOf(sig.params[0])) orelse return false;
                    return try m.samePlaceBelow(pr, s.e, re.loc);
                }
                if (j == 0 and has(rw, .cellnew)) {
                    const pr = (try m.contentsOf(sig.result)) orelse return false;
                    const k = std.mem.indexOfScalar(u32, pr.up, @intCast(ri)) orelse return false;
                    return m.loc.layoutEntries(try m.loc.layoutOf(pr.child))[k].loc == m.loc.layoutEntries(c.layouts[0])[s.e].loc;
                }
                if (w == 0 or has(w, .unknown) or has(w, .aliased)) return false;
                if (j == 0 and (has(rw, .elementof) or has(rw, .taken))) return false;
                const pe = m.loc.layoutEntries(c.layouts[j])[s.e];
                const by_place = has(w, .returned) or
                    (j == 0 and (has(rw, .copyof) or has(rw, .concatenated) or has(rw, .builderdone))) or
                    (j == 1 and (has(rw, .concatenated) or has(rw, .prepended)));
                const by_store = has(w, .stored);
                if (by_place and by_store) return false;
                if (by_place) return pe.loc == re.loc;
                if (!by_store) return false;
                // `prepended`'s item: the validator makes the result a list.
                if (j == 0 and has(rw, .prepended)) return isElem(try m.loc.proj(sig.result, Step.elem), ri) and try m.typesOne(sig.vars[j], m.elemType(sigResult(sig)));
                return m.oneStore(sig, pw, j, ri, sig.vars[j]);
            },
        }
    }

    /// Whether the word `hollow` stands on the result (`Bir.ownSlotsWalk`,
    /// kernel §12 item 8).
    fn hollowResult(slots: []const [2]u32) bool {
        for (slots) |s| if (s[0] == Bir.own_result and s[1] & Ast.OwnWord3.hollow.bit() != 0) return true;
        return false;
    }

    /// Whether the word `iterates` stands on parameter `j` (`Bir.ownSlotsWalk`,
    /// kernel §6 rule 10, *What a function is handed*).
    fn iteratesParam(slots: []const [2]u32, j: u32) bool {
        for (slots) |s| if (s[0] == j and s[1] & Ast.OwnWord3.iterates.bit() != 0) return true;
        return false;
    }

    /// Whether the word `cellborrow` stands on parameter `j`
    /// (`Bir.ownSlotsWalk`, kernel §13 item 14, rule (B)).
    fn cellborrowParam(slots: []const [2]u32, j: u32) bool {
        for (slots) |s| if (s[0] == j and s[1] & Ast.OwnWord3.cellborrow.bit() != 0) return true;
        return false;
    }

    /// The words that `cellborrow` says beside what it says of the cell
    /// (kernel §13 item 14, rule (B)): the function runs once, within the
    /// call, and its answer is the result, `once returned`. Every reader of a
    /// parameter's words reads them so, so no two read the row two ways.
    fn borrowWords(slots: []const [2]u32, pw: []u32) void {
        for (slots) |s| if (s[0] < pw.len and s[1] & Ast.OwnWord3.cellborrow.bit() != 0) {
            pw[s[0]] |= Ast.OwnWord.once.bit() | Ast.OwnWord.returned.bit();
        };
    }

    /// Whether the word `shallow` stands on parameter `j` (`Bir.ownSlotsWalk`,
    /// kernel §12).
    fn shallowParam(slots: []const [2]u32, j: usize) bool {
        for (slots) |s| if (s[0] == j and s[1] & Ast.OwnWord3.shallow.bit() != 0) return true;
        return false;
    }

    /// The parameter that the word `position` stands on (`Bir.ownSlotsWalk`,
    /// kernel §6 rule 10), or null: lowering keeps at most one, after the
    /// first parameter.
    fn positionParam(slots: []const [2]u32, arity: u32) ?usize {
        for (slots) |s| if (s[0] != 0 and s[0] < arity and s[1] & Ast.OwnWord3.position.bit() != 0) return s[0];
        return null;
    }

    /// A row whose result comes from behind a cell or from JavaScript: the
    /// pessimistic row (`undescribed`), and no placement of it states
    /// positions (kernel §4.4).
    fn pessimisticRow(rw: u32) bool {
        return has(rw, .lentoptional) or has(rw, .unknown);
    }

    /// The location of a cell's contents in the layout of `place` (a cell
    /// type), as a projection of its contents' own layout, or null.
    fn contentsOf(m: *Mod, place: PlaceId) Allocator.Error!?*const Loc.Proj {
        if (m.places.kind(place) != .ref) return null;
        return m.loc.proj(place, Step.contents);
    }

    /// Append `src(k)` to `to` for each entry `k` of `from` that holds the
    /// location `want` (`holdsAt`), or for every entry of `from` where none
    /// does: a placement no location names is at every one (kernel §3.4).
    fn placeFrom(m: *Mod, to: *std.ArrayList(Src), from: []const Loc.Entry, up: ?[]const u32, want: Loc.Entry, kind: Src.Kind, a: u32) Allocator.Error!void {
        var found = false;
        for (from, 0..) |fe, k| {
            const at = if (up) |u| u[k] else @as(u32, @intCast(k));
            if (at == none) continue;
            if (!m.holdsAt(fe, want)) continue;
            found = true;
            try to.append(m.gpa, .{ .kind = kind, .a = @intCast(a), .e = @intCast(at) });
        }
        if (!found) for (from, 0..) |_, k| {
            const at = if (up) |u| u[k] else @as(u32, @intCast(k));
            if (at == none) continue;
            try to.append(m.gpa, .{ .kind = kind, .a = @intCast(a), .e = @intCast(at) });
        };
    }

    /// The rows of a cell (kernel §13), read by their words. A new cell
    /// (`cellnew`, `cellempty`) has a new handle, and its contents are
    /// parameter 0 or `outside`; a loan (`cellread` → `lent`) answers the
    /// contents of parameter 0; a store (`cellstored` beside `cellwrite`)
    /// renews them with the stored value, and `update` and `modify` with
    /// the function's answer, or its second part, whose first part is the
    /// result. A `Deferred` is completed (`cellcomplete`), never renewed:
    /// what it holds escapes, and its contents are `outside`. True when the
    /// row's result is described.
    fn cellRow(m: *Mod, sig: Sig, c: *Contract.Contract, pw: []const u32, rw: u32, res: []std.ArrayList(Src), renew_out: *?[]std.ArrayList(Src)) Allocator.Error!bool {
        const gpa = m.gpa;
        const arity = c.arity;
        const res_es = m.loc.layoutEntries(c.layouts[arity]);
        var described = false;
        if (has(rw, .cellnew) or has(rw, .cellempty)) {
            described = true;
            const rc = try m.contentsOf(sig.result);
            for (0..res_es.len) |ri| {
                const below = if (rc) |pr| std.mem.indexOfScalar(u32, pr.up, @intCast(ri)) else null;
                if (below == null) {
                    // The handle: one new cell, a site of its own.
                    try res[ri].append(gpa, Src.fresh(@intCast(ri), false));
                    continue;
                }
                if (has(rw, .cellempty) or arity == 0) {
                    try res[ri].append(gpa, Src.outside);
                    continue;
                }
                const child = m.loc.layoutEntries(try m.loc.layoutOf(rc.?.child));
                try m.placeFrom(&res[ri], m.loc.layoutEntries(c.layouts[0]), null, child[below.?], .param, 0);
            }
        }
        if (has(rw, .lent) and arity > 0 and has(pw[0], .cellread)) if (try m.contentsOf(sig.params[0])) |pr| {
            described = true;
            const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
            for (res_es, 0..) |re, ri| try m.placeFrom(&res[ri], child, pr.up, re, .param, 0);
            // The loan reads and answers the contents.
            for (pr.up) |u| if (u != none) {
                @constCast(c.flags)[c.off[0] + u] |= Contract.flag_r | Contract.flag_a;
            };
        };
        if (arity < 2 or !has(pw[0], .cellwrite)) return described;
        const pr = (try m.contentsOf(sig.params[0])) orelse return described;
        const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
        const w = pw[1];
        const rn = try gpa.alloc(std.ArrayList(Src), c.flags.len);
        for (rn) |*r| r.* = .empty;
        renew_out.* = rn;
        if (has(w, .cellstored)) {
            for (child, 0..) |ce, k| if (pr.up[k] != none)
                try m.placeFrom(&rn[c.off[0] + pr.up[k]], m.loc.layoutEntries(c.layouts[1]), null, ce, .param, 1);
            return described;
        }
        if (!has(w, .cellupdate) and !has(w, .cellmodify)) return described;
        const fnc = c.fns[1] orelse return described;
        const rplace = (try m.fnResultPlace(sig, 1)) orelse return described;
        const ans = m.loc.layoutEntries(fnc.layouts[fnc.arity]);
        if (has(w, .cellupdate)) {
            for (child, 0..) |ce, k| if (pr.up[k] != none)
                try m.placeFrom(&rn[c.off[0] + pr.up[k]], ans, null, ce, .answer, 1);
            return described;
        }
        // `modify`: the answer's second part is the contents, its first the result.
        const p1 = (try m.loc.proj(rplace, .{ .kind = .index, .payload = 1 })) orelse {
            for (child, 0..) |_, k| if (pr.up[k] != none) for (0..ans.len) |e| try rn[c.off[0] + pr.up[k]].append(gpa, .{ .kind = .answer, .a = 1, .e = @intCast(e) });
            return described;
        };
        const c1 = m.loc.layoutEntries(try m.loc.layoutOf(p1.child));
        for (child, 0..) |ce, k| if (pr.up[k] != none)
            try m.placeFrom(&rn[c.off[0] + pr.up[k]], c1, p1.up, ce, .answer, 1);
        described = true;
        if (try m.loc.proj(rplace, .{ .kind = .index, .payload = 0 })) |p0| {
            const c0 = m.loc.layoutEntries(try m.loc.layoutOf(p0.child));
            for (res_es, 0..) |re, ri| try m.placeFrom(&res[ri], c0, p0.up, re, .answer, 1);
        } else for (res) |*r| for (0..ans.len) |e| try r.append(gpa, .{ .kind = .answer, .a = 1, .e = @intCast(e) });
        return described;
    }

    /// Whether the entry `pe` of the parent of the projection `pr` is the
    /// projection's entry at the location `loc` of its child's own layout.
    fn samePlaceBelow(m: *Mod, pr: *const Loc.Proj, pe: u32, loc: u32) Allocator.Error!bool {
        const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
        for (pr.up, 0..) |u, k| if (u == pe and child[k].loc == loc) return true;
        return false;
    }

    /// The place of the answer of function parameter `j` of `sig`, or null.
    fn fnResultPlace(m: *Mod, sig: Sig, j: u32) Allocator.Error!?PlaceId {
        const ft = m.fnType(sig.vars[j].toOptional()) orelse return null;
        return try m.placeOf(ft.result.toOptional());
    }

    /// Whether `stored` on parameter `j`, a value of type `t`, is one write
    /// at one position of "that list" at result location `ri` (kernel §4.4):
    /// exactly one other parameter is `written returned`, it is a list at its
    /// root, the result is a list at its root, `t` is the element type of
    /// both, and `ri` is the result's element location or below it. A value
    /// of another type is not an element: the row puts it below one, inside
    /// a container no word names (`l.push([a, a])` for `stored List Int`
    /// into a `List (List (List Int))`), where the words say no count. A `written returned` record, tuple, `Maybe`, scalar or type
    /// variable writes no list a word names, two can write two lists, and a
    /// result with no `[*]` at its root holds the location at every place
    /// (`intoElems`): none of them states a position (research report 157).
    fn oneStore(m: *Mod, sig: Sig, pw: []const u32, j: usize, ri: usize, t: Var) Allocator.Error!bool {
        var dest: ?usize = null;
        for (pw, 0..) |w, k| if (k != j and has(w, .written) and has(w, .returned)) {
            if (dest != null) return false;
            dest = k;
        };
        const k = dest orelse return false;
        if (try m.loc.proj(sig.params[k], Step.elem) == null) return false;
        if (!isElem(try m.loc.proj(sig.result, Step.elem), ri)) return false;
        return try m.typesOne(t, m.elemType(sigResult(sig))) and try m.typesOne(t, m.elemType(sig.vars[k]));
    }

    /// Safe builds: a summary location of a worded row's result that is not
    /// `twice` holds only sources that a word puts there at stated positions
    /// (`statesPositions`, kernel §4.4, §6 rule 10), and a row without
    /// `exclusive` (or a cell's handle) names one site for all its new cells.
    /// It reads the contract the marker built, after `Contract.normal`, by the
    /// one reading of the words the marker uses: it checks the marking loop
    /// and the sites, not the reading. Two readings of the words, one here and
    /// one in the marker, disagreed on `stored` beside a `written returned`
    /// record and panicked on a row the validator accepts (research report
    /// 157, #2559). With the `twice` of a row turned off (research report
    /// 156's fault), core's first `fresh` row of a list of records
    /// (`Schema`'s issues) panics. Counts no work.
    fn checkWordedTwice(m: *Mod, sig: Sig, c: *const Contract.Contract, pw: []const u32, rw: u32) Allocator.Error!void {
        const res_es = m.loc.layoutEntries(c.layouts[c.arity]);
        // A row that does not say `exclusive` (or make a cell's handle)
        // names one site for all its new cells: two locations can be one cell.
        const sites = has(rw, .exclusive) or has(rw, .cellnew) or has(rw, .cellempty);
        if (!sites) for (c.res) |srcs| for (srcs) |s| if (s.kind == .fresh and s.a != 0)
            std.debug.panic("ownership: a row's new cells are at two sites with no word that says they are two cells (kernel §6 rule 10, §9)", .{});
        for (res_es, c.res, 0..) |re, srcs, ri| {
            if (re.single) continue;
            const marked = for (srcs) |s| {
                if (s.kind == .twice) break true;
            } else false;
            if (marked) continue;
            for (srcs) |s| if (!try m.statesPositions(sig, c, pw, rw, ri, s))
                std.debug.panic("ownership: a summary location of a row's result holds a source that no word puts at stated positions, and is not twice (kernel §4.4, §6 rule 10, §9)", .{});
        }
    }

    /// Whether result location `ri` is the result's element location or below it.
    fn isElem(relem: ?*const Loc.Proj, ri: usize) bool {
        const pr = relem orelse return false;
        return std.mem.indexOfScalar(u32, pr.up, @intCast(ri)) != null;
    }

    /// Safe builds: a row whose word puts a parameter's wide location (a
    /// type variable, a `Js.Value`) at a place of the result of another type
    /// than the location's casts (`Contract.casts`): `returned` and
    /// `builderdone` at the same place of the result, `stored` at that place
    /// of its elements, `elementof` and `taken` an element of parameter 0 at
    /// that place of the result, `aliased` at any type variable of the
    /// result. The types are read again from the store, apart from the code
    /// that marked the row (`castsAt`, `aliasedCasts`): with the types not
    /// compared (research report 151's fault, the places alone), the first
    /// row of `returned a → b` panics. Kernel §6 rule 10, §9. Counts no work.
    fn checkWordedCasts(m: *Mod, sig: Sig, c: *const Contract.Contract, pw: []const u32, rw: u32) Allocator.Error!void {
        if (c.casts) return;
        const rty = sigResult(sig);
        const res_es = m.loc.layoutEntries(c.layouts[c.arity]);
        for (0..c.arity) |j| {
            const w = pw[j];
            if (m.fnType(sig.vars[j].toOptional()) != null) continue;
            for (m.loc.layoutEntries(c.layouts[j])) |pe| {
                if (!pe.kind.wide()) continue;
                const pt = try m.typeAt(sig.vars[j], pe.loc);
                var other = false;
                if (has(w, .returned) or (j == 0 and has(rw, .builderdone))) {
                    if (try m.loc.placeAt(sig.result, pe.loc) != null) other = other or !try m.typesOne(pt, try m.typeAt(rty, pe.loc));
                }
                if (has(w, .stored)) {
                    if (try m.loc.proj(sig.result, Step.elem)) |pr| {
                        if (try m.loc.placeAt(pr.child, pe.loc) != null) other = other or !try m.typesOne(pt, try m.typeAt(m.elemType(rty), pe.loc));
                    } else other = true;
                }
                if (has(w, .aliased)) for (res_es) |re| {
                    if (re.kind == .@"var") other = other or !try m.typesOne(pt, try m.typeAt(rty, re.loc));
                };
                if (other) std.debug.panic("ownership: a row puts a wide location of parameter {d} at a place of the result of another type, and does not cast (kernel §6 rule 10, §9)", .{j});
            }
        }
        if ((has(rw, .elementof) or has(rw, .taken)) and c.arity > 0) {
            if (try m.loc.proj(sig.params[0], Step.elem)) |pr| {
                for (m.loc.layoutEntries(try m.loc.layoutOf(pr.child))) |ce| {
                    if (!ce.kind.wide()) continue;
                    if (try m.loc.placeAt(sig.result, ce.loc) == null) continue;
                    if (!try m.typesOne(try m.typeAt(m.elemType(sig.vars[0]), ce.loc), try m.typeAt(rty, ce.loc)))
                        std.debug.panic("ownership: a row answers an element's wide location at a place of the result of another type, and does not cast (kernel §6 rule 10, §9)", .{});
                }
            }
        }
    }

    /// Whether two types read by `typeAt` are one: both known, and one type.
    fn typesOne(m: *Mod, a: ?Var, b: ?Var) Allocator.Error!bool {
        const x = a orelse return false;
        const y = b orelse return false;
        return m.sameType(x, y, 0);
    }

    /// Safe builds: each parameter location that a word puts in the result
    /// (`returned`, `stored`, `aliased`, `builderdone`, `elementof`, `taken`,
    /// the elements and storage of `copyof` and its kin, `Record.copy`'s
    /// values, and a function parameter's answer under `returned`, `stored`
    /// or `aliased`) is a source of some location of the result, or escapes.
    /// A row's placement never lands on no location without an escape
    /// (kernel §6 rule 10, §9; research report 150). It reads the words
    /// again, apart from the code that placed them, and counts no work.
    fn checkWordedPlaced(m: *Mod, sig: Sig, c: *const Contract.Contract, pw: []const u32, rw: u32) Allocator.Error!void {
        const gpa = m.gpa;
        const arity = c.arity;
        const total = c.off[arity];
        const held = try gpa.alloc(bool, total);
        defer gpa.free(held);
        @memset(held, false);
        var answered = try gpa.alloc(bool, arity);
        defer gpa.free(answered);
        @memset(answered, false);
        for (c.res) |srcs| for (srcs) |s| switch (s.kind) {
            .param => if (s.a < arity) {
                held[c.off[s.a] + s.e] = true;
            },
            .answer => if (s.a < arity) {
                answered[s.a] = true;
            },
            // No parameter location: what a function in a value answers. A
            // decoding run's cell holds no cell of its schema (kernel §6 rule 14).
            .fresh, .outside, .twice, .held, .decoded => {},
        };
        // What a cell's store leaves in its contents is placed there (kernel §13).
        for (c.renew) |ro| if (ro) |srcs| for (srcs) |s| switch (s.kind) {
            .param => if (s.a < arity) {
                held[c.off[s.a] + s.e] = true;
            },
            .answer => if (s.a < arity) {
                answered[s.a] = true;
            },
            .fresh, .outside, .twice, .held, .decoded => {},
        };
        const want = struct {
            fn at(cc: *const Contract.Contract, hd: []const bool, j: usize, e: usize) void {
                const i = cc.off[j] + e;
                std.debug.assert(hd[i] or cc.flags[i] & Contract.flag_e != 0);
            }
        };
        for (0..arity) |j| {
            const w = pw[j];
            const n = c.off[j + 1] - c.off[j];
            if (c.fns[j]) |fnc| {
                const ans_n = m.loc.layoutEntries(fnc.layouts[fnc.arity]).len;
                if (ans_n != 0 and (has(w, .returned) or has(w, .stored) or has(w, .aliased)))
                    std.debug.assert(answered[j] or fnc.ans_escapes);
                continue;
            }
            if (has(w, .returned) or has(w, .stored) or has(w, .aliased)) for (0..n) |e| want.at(c, held, j, e);
            // `returned`: a wide location that does not escape is held by a
            // wide location of the result at or above its place, or at its
            // place where the result has no part of no location below it.
            if (has(w, .returned)) for (m.loc.layoutEntries(c.layouts[j]), 0..) |pe, e| {
                if (!pe.kind.wide() or c.flags[c.off[j] + e] & Contract.flag_e != 0) continue;
                var ok = false;
                for (m.loc.layoutEntries(c.layouts[arity]), c.res) |re, srcs| for (srcs) |s| {
                    if (s.kind != .param or s.a != j or s.e != e) continue;
                    if ((re.kind.wide() and m.loc.isPrefix(re.loc, pe.loc)) or (re.loc == pe.loc and !try m.loc.holeAt(sig.result, pe.loc))) ok = true;
                };
                std.debug.assert(ok);
            };
        }
        if (arity == 0) return;
        if (has(rw, .builderdone) or c.record_copy) for (0..c.off[1]) |e| want.at(c, held, 0, e);
        if (has(rw, .elementof) or has(rw, .taken)) if (try m.loc.proj(sig.params[0], Step.elem)) |pr| {
            for (pr.up) |u| if (u != none) want.at(c, held, 0, u);
        };
        if (!c.record_copy and (has(rw, .copyof) or has(rw, .concatenated) or has(rw, .prepended))) {
            for (0..@min(arity, 2)) |j| {
                if (j == 0 and has(rw, .prepended)) continue;
                if (j == 1 and has(rw, .copyof)) continue;
                const pself = try m.selfLoc(sig.params[j]);
                for (m.loc.layoutEntries(c.layouts[j]), 0..) |pe, e| if (pe.loc != pself or pe.kind.wide()) want.at(c, held, j, e);
            }
            for (0..@min(arity, 2)) |j| {
                if (!((j == 0 and has(rw, .concatenated)) or (j == 1 and has(rw, .prepended)))) continue;
                const pself = try m.selfLoc(sig.params[j]);
                for (m.loc.layoutEntries(c.layouts[j]), 0..) |pe, e| if (pe.loc == pself) want.at(c, held, j, e);
            }
        }
    }

    // ---- a worded body checked against its walk (kernel §6 rule 10) -----------------

    /// Per declaration of the module: whether its body reaches JavaScript
    /// that can see a cell (kernel §6 rule 10, *A worded body is checked
    /// against its walk*), so that its walk reads what it cannot follow. One
    /// of its edges (`Edges.declEdgesAt`: the values its instructions and
    /// local functions name, its dispatch terms) is
    ///
    /// - a declaration of core's `Js`, a `foreign` with no words, a markup
    ///   primitive or a name with no definition, named where the type it is
    ///   read at holds a cell (`touchesCells`: `Js.shiftRightZero` on two
    ///   `Int`s reads none);
    /// - another module's derived row with no published fact, or a codec:
    ///   the compiler's code, which no walk reads by a body (this module's
    ///   derived rows are read through the methods they call, which leg 3
    ///   yields as edges of their own);
    /// - a worded row that hands a parameter to code that no walk sees
    ///   (`handsUnseen`) and is no beni body that reaches none itself
    ///   (#3160), or that casts;
    /// - a declaration with no words and no contract (its walk gave up, or
    ///   its module passed a limit), one whose contract casts, or one whose
    ///   own body reaches JavaScript, of this module or of another
    ///   (`Published.js`).
    ///
    /// An edge counts only where what it can see reaches the contract
    /// (research report 164): a call that every finished walk applied and
    /// none found handed a cell of a parameter, a capture or a function
    /// parameter's answer, or answering into the frame's answer, or
    /// casting (`Frame.judgeJsSites`), counts not; any other edge counts
    /// only where the type it is read at holds a cell (`touchesCells`); a
    /// row of the reference table is read at the instruction that holds its
    /// name, where one does.
    ///
    /// A worded callee is read by its words, and its own body is checked
    /// where it is declared: it does not carry the bit. One pass over each
    /// declaration's edges, then a walk back along the edges into
    /// declarations with no words: linear in the edges.
    fn reachesJs(m: *Mod) Allocator.Error![]bool {
        // A worded row that hands a parameter to code that no walk sees,
        // where that row is a beni body of this module that reaches no
        // JavaScript, is seen: its words are compared with its whole walk,
        // so no code it hands a parameter to is unseen (`seenRow`; kernel §6
        // rule 10, amended 2026-12-24, #3160). Whether it reaches none is
        // this reading, so it is read again until no such row is added: each
        // pass only adds rows, and a module with none reads once.
        const nd = m.bir.decls.len;
        const seen = try m.gpa.alloc(bool, nd);
        defer m.gpa.free(seen);
        @memset(seen, false);
        while (true) {
            const js = try m.reachesJsPass(seen);
            var more = false;
            for (m.bir.decls, 0..) |d, di| {
                if (seen[di] or js[di] or d.kind != .value or d.body == .none or m.bir.ownSlotsV2(d).len == 0) continue;
                const t: [2]u32 = .{ m.in.module, @intCast(di) };
                if (!try m.handsUnseen(t)) continue;
                if (((try m.declContract(t)) orelse continue).casts) continue;
                seen[di] = true;
                more = true;
            }
            if (!more) return js;
        }
    }

    /// Whether worded row `t` of another module is a beni body that reaches
    /// no JavaScript (`Published.js`), so that its words were compared with
    /// its whole walk where it is declared, and no code it hands a
    /// parameter to is unseen (`reachesJs`, #3160). A row of this module is
    /// read by `reachesJs` itself.
    fn seenRow(m: *Mod, t: [2]u32) Allocator.Error!bool {
        if (t[0] == m.in.module or m.isJsModule(t[0])) return false;
        const d = m.declOf(t) orelse return false;
        if (d.kind != .value or d.body == .none) return false;
        const p = (if (t[0] < m.shared.published.len) m.publishedOf(t[0]) else null) orelse return false;
        if (t[1] >= p.js.len or p.js[t[1]]) return false;
        // A row with no published contract (a limit, a failed group) was
        // not compared with its walk: it is unseen code.
        return try m.declContract(t) != null;
    }

    /// One reading of `reachesJs`, with the rows of this module in `seen`
    /// read as seen.
    fn reachesJsPass(m: *Mod, seen: []const bool) Allocator.Error![]bool {
        const gpa = m.gpa;
        const bir = m.bir;
        const nd = bir.decls.len;
        const js = try m.arena.alloc(bool, nd);
        @memset(js, false);
        // Each pass reads afresh: the last one's is the module's.
        m.js_via = try m.arena.alloc([2]u32, nd);
        @memset(m.js_via, no_via);
        m.js_unseen = try m.arena.alloc(bool, nd);
        @memset(m.js_unseen, false);
        var rev = try gpa.alloc(std.ArrayList(u32), nd);
        defer {
            for (rev) |*r| r.deinit(gpa);
            gpa.free(rev);
        }
        for (rev) |*r| r.* = .empty;
        var edges: std.ArrayList(Edges.Edge) = .empty;
        defer edges.deinit(gpa);
        var at: std.ArrayList(u32) = .empty;
        defer at.deinit(gpa);
        var queue: std.ArrayList(u32) = .empty;
        defer queue.deinit(gpa);
        // Per declaration of this module: the declaration (one more than its
        // index) whose instructions last named it.
        const named = try gpa.alloc(u32, nd);
        defer gpa.free(named);
        @memset(named, 0);
        const dt: *const Dispatch = m.in.dispatch orelse &Dispatch.empty;
        const in_js = m.isJsModule(m.in.module);
        for (bir.decls, 0..) |d, di| {
            if (!d.kind.isValue() or d.body == .none) continue;
            edges.clearRetainingCapacity();
            at.clearRetainingCapacity();
            try Edges.declEdgesAt(&edges, &at, gpa, bir, dt, @intCast(di), null);
            // The declarations of this module that an instruction names: a
            // row of the reference table that names one is that reference,
            // read at its instruction.
            for (edges.items, at.items) |e, pos| switch (e) {
                .top => |t| if (pos != Edges.no_position and t < nd) {
                    named[t] = @intCast(di + 1);
                },
                else => {},
            };
            var hit: [2]u32 = no_via;
            var unseen = false;
            const direct = for (edges.items, at.items) |e, pos| {
                hit = no_via;
                unseen = false;
                // A call that every walk applied, and none found able to see
                // a cell of its frame's contract (`Frame.judgeJsSites`).
                // A function that the callee answers is code that keeps what
                // it is later handed, whatever the call was handed (`answersFn`).
                const answers_fn = try m.answersFn(pos);
                if (!answers_fn and pos < m.js_seen.bit_length and m.js_seen.isSet(pos) and !m.js_dirty.isSet(pos)) continue;
                if (pos == Edges.no_position) switch (e) {
                    .top => |t| if (t < nd and named[t] == di + 1) continue,
                    else => {},
                };
                const t: [2]u32 = switch (e) {
                    .top => |t| .{ m.in.module, t },
                    .ext => |x| blk: {
                        const mi = x.module.int();
                        if (mi >= m.in.provenance.len) {
                            unseen = true;
                            break true;
                        }
                        const vd = m.provenanceOf(mi).valueDecl(x.value) orelse {
                            unseen = true;
                            break true;
                        };
                        break :blk .{ mi, vd.int() };
                    },
                    // This module's derived row: its body's methods are edges
                    // of their own (leg 3 walks through the rows).
                    .derived => continue,
                    // Another module's derived row, by its published fact.
                    .ext_derived => if ((try m.edgeEffect(e)).no_contract) {
                        unseen = true;
                        break true;
                    } else continue,
                    // A codec: the compiler's code, which no walk reads by a body.
                    .codec => {
                        unseen = true;
                        break true;
                    },
                    // The compiler's own comparisons: they read their operands.
                    .primitive, .undetermined => continue,
                };
                hit = t;
                const td = m.declOf(t) orelse {
                    unseen = true;
                    break true;
                };
                // Read at a type that holds no cell, it can see none.
                if (!answers_fn and !try m.touchesCells(pos)) continue;
                if (in_js or m.isJsModule(t[0])) break true;
                switch (calleeKind(m.in.birs.at(t[0]), td)) {
                    .js => break true,
                    .worded => {
                        const local_seen = t[0] == m.in.module and t[1] < seen.len and seen[t[1]];
                        if (!local_seen and !try m.seenRow(t) and try m.handsUnseen(t)) {
                            unseen = true;
                            break true;
                        }
                        if ((try m.declContract(t)).?.casts) {
                            unseen = true;
                            break true;
                        }
                    },
                    .walked => {
                        const c = (try m.declContract(t)) orelse {
                            unseen = true;
                            break true;
                        };
                        if (c.casts) {
                            unseen = true;
                            break true;
                        }
                        if (t[0] == m.in.module) {
                            if (t[1] != di) try rev[t[1]].append(gpa, @intCast(di));
                        } else {
                            const p = (if (t[0] < m.shared.published.len) m.publishedOf(t[0]) else null) orelse {
                                unseen = true;
                                break true;
                            };
                            if (t[1] >= p.js.len or p.js[t[1]]) break true;
                        }
                    },
                }
            } else false;
            if (direct) {
                js[di] = true;
                m.js_via[di] = hit;
                m.js_unseen[di] = unseen;
                try queue.append(gpa, @intCast(di));
            }
        }
        var next: usize = 0;
        while (next < queue.items.len) : (next += 1) {
            const t = queue.items[next];
            // A worded declaration does not carry the bit to its callers.
            if (bir.ownSlotsV2(bir.decls[t]).len != 0) continue;
            for (rev[t].items) |caller| if (!js[caller]) {
                js[caller] = true;
                m.js_via[caller] = .{ m.in.module, t };
                m.js_unseen[caller] = m.js_unseen[t];
                try queue.append(gpa, caller);
            };
        }
        return js;
    }

    /// Whether the edge at instruction `pos` answers a function, at its
    /// result or inside it: code that the callee made, which the body can
    /// call later with its own cells. A call of that function names no
    /// declaration, so the edge itself counts, whatever it was handed
    /// (#3178's family; kernel §6 rule 10, *An edge counts only where…*).
    /// A reference (`top`, `ext_value`, a `type_dispatch` site) answers
    /// what its function type does; a method call's own type is its answer.
    fn answersFn(m: *Mod, pos: u32) Allocator.Error!bool {
        if (pos >= m.bir.insts.len) return false;
        const ty: Var.Optional = if (pos < m.in.inst_type.len) m.in.inst_type[pos] else .none;
        return switch (m.tags[pos]) {
            .top, .ext_value, .type_dispatch => if (m.fnType(ty)) |ft| try m.holdsFn(ft.result.toOptional()) else false,
            .method_call => try m.holdsFn(ty),
            else => false,
        };
    }

    /// Whether a value of type `ty` is a function or holds one (a closure
    /// or a type variable of its layout).
    fn holdsFn(m: *Mod, ty: Var.Optional) Allocator.Error!bool {
        if (ty == .none) return false;
        if (m.fnType(ty) != null) return true;
        for (m.loc.layoutEntries(try m.loc.layoutOf(try m.placeOf(ty)))) |e| switch (e.kind) {
            .closure, .@"var" => return true,
            else => {},
        };
        return false;
    }

    /// Whether the reference at instruction `pos` (`Edges.declEdgesAt`) is
    /// read at a type that holds a cell: a parameter, a function parameter
    /// or the result of the function type it is read at, or its own type.
    /// A position with no instruction of a reference (a row of the reference
    /// table, a dispatch site) is read as one that does.
    fn touchesCells(m: *Mod, pos: u32) Allocator.Error!bool {
        if (pos >= m.bir.insts.len) return true;
        const tag = m.tags[pos];
        if (tag != .top and tag != .ext_value) return true;
        const ty: Var.Optional = if (pos < m.in.inst_type.len) m.in.inst_type[pos] else .none;
        if (ty == .none) return true;
        if (m.fnType(ty)) |ft| {
            for (m.in.store.vars(ft.params)) |pv| {
                if (m.fnType(pv.toOptional()) != null) return true;
                if (m.loc.layoutEntries(try m.loc.layoutOf(try m.placeOf(pv.toOptional()))).len != 0) return true;
            }
            return m.loc.layoutEntries(try m.loc.layoutOf(try m.placeOf(ft.result.toOptional()))).len != 0;
        }
        return m.loc.layoutEntries(try m.loc.layoutOf(try m.placeOf(ty))).len != 0;
    }

    /// Whether the words of worded declaration `t` hand a location of a
    /// parameter to code that no walk sees (`reachesJs`): a parameter with
    /// no word, or `unknown`, that holds a cell, or a function parameter
    /// with no word, whose function JavaScript calls with every cell of
    /// every parameter; or the result word `unknown`. A row with no
    /// contract is unknown code.
    fn handsUnseen(m: *Mod, t: [2]u32) Allocator.Error!bool {
        const d = m.declOf(t) orelse return true;
        const c = (try m.declContract(t)) orelse return true;
        var pw = try m.gpa.alloc(u32, c.arity);
        defer m.gpa.free(pw);
        @memset(pw, 0);
        for (m.in.birs.at(t[0]).ownSlotsV2(d)) |s| {
            if (s[0] == Bir.own_result) {
                if (has(s[1], .unknown)) return true;
            } else if (s[0] < c.arity) pw[s[0]] = s[1];
        }
        borrowWords(m.in.birs.at(t[0]).ownSlotsWalk(d), pw);
        for (pw, 0..) |w, j| {
            if (w != 0 and !has(w, .unknown)) continue;
            if (c.fns[j] != null or m.loc.layoutEntries(c.layouts[j]).len != 0) return true;
        }
        return false;
    }

    /// The own part of the walk of wordless declaration `t` of this module (`own_walks`).
    pub fn declOwn(m: *const Mod, t: [2]u32) ?*const Contract.Contract {
        if (t[0] != m.in.module or t[1] >= m.own_walks.len) return null;
        // A worded declaration is read by its words.
        if (m.bir.ownSlotsV2(m.bir.decls[t[1]]).len != 0) return null;
        return m.own_walks[t[1]];
    }

    /// The own part of the walk of the lambda or local function at `inst` (`code_own`).
    pub fn codeOwn(m: *const Mod, inst: u32) ?*const Contract.Contract {
        return if (inst < m.code_own.len) m.code_own[inst] else null;
    }

    /// Where `t` is a row of `Js` that runs the functions it is handed and
    /// answers what some of them answer, which its words say
    /// (`Frame.runnerEcho`): a bit per parameter whose answer it answers.
    /// `pure`, `suspending` and `finally` answer their first function's,
    /// `catchIf` its first's or its third's, which is handed only what
    /// JavaScript threw.
    pub fn jsRunner(m: *const Mod, t: [2]u32) u8 {
        if (!m.isJsModule(t[0])) return 0;
        const name = m.names.declName(t[0], t[1]);
        for ([_][]const u8{ "pure", "suspending", "finally" }) |x| if (std.mem.eql(u8, name, x)) return 1;
        if (std.mem.eql(u8, name, "catchIf")) return 0b101;
        return 0;
    }

    /// Whether the module walked is core's `Js`: each call of its bodies is
    /// JavaScript's (`Frame.jsSite`).
    pub fn jsModuleWalk(m: *const Mod) bool {
        return m.isJsModule(m.in.module);
    }

    /// Whether a call of `t` is of code that JavaScript can run past its
    /// words (`Frame.jsSite`; kernel §6 rule 10, *What a worded body that
    /// reaches JavaScript does itself*): a declaration of `Js`, a row of
    /// JavaScript with no words, a markup primitive, a name with no
    /// definition, a declaration with no contract, one whose contract casts,
    /// a worded row that hands what it is given to code that no walk sees
    /// (`handsUnseen`), or a wordless declaration of another module that
    /// reaches JavaScript (`Published.js`). The rows `reachesJs` counts, but
    /// for a wordless body of this module that reaches JavaScript itself:
    /// it is read by its contract and by the part of its walk that is its own
    /// (`declOwn`, `Frame.jsSite`).
    pub fn jsCallee(m: *Mod, t: [2]u32) Allocator.Error!bool {
        const td = m.declOf(t) orelse return true;
        if (m.isJsModule(t[0])) return true;
        return switch (calleeKind(m.in.birs.at(t[0]), td)) {
            .js => true,
            .worded => try m.handsUnseen(t) or ((try m.declContract(t)) orelse return true).casts,
            .walked => {
                const c = (try m.declContract(t)) orelse return true;
                if (c.casts) return true;
                // Another module's body that reaches JavaScript: its walk's
                // own part is not published, so all of it is JavaScript's.
                if (t[0] == m.in.module) return false;
                const p = (if (t[0] < m.shared.published.len) m.publishedOf(t[0]) else null) orelse return true;
                return t[1] >= p.js.len or p.js[t[1]];
            },
        };
    }

    /// Whether top-level value `t`, a function that no walk has code for,
    /// is one that JavaScript made (`Frame.topJsFn`): of this module, its
    /// body is a call of a row of `Js` that runs no lambda or of JavaScript
    /// with no words (`isPlain = Js.to …`); of
    /// another, its body reaches JavaScript (`Published.js`). A value read
    /// out of one that every reader shares (`idMaybe = Maybe.withDefault fm
    /// ident`) or a lambda a call answers (`idTop = pick 0`) is not.
    pub fn topMadeByJs(m: *Mod, t: [2]u32) Allocator.Error!bool {
        if (t[0] != m.in.module) {
            const p = (if (t[0] < m.shared.published.len) m.publishedOf(t[0]) else null) orelse return true;
            return t[1] >= p.js.len or p.js[t[1]];
        }
        if (t[1] >= m.bir.decls.len) return true;
        const body = m.bir.decls[t[1]].body.unwrap() orelse return true;
        if (m.tags[body.int()] != .call) return false;
        // A runner answers its lambda's answer (`idPure = Js.pure λ⊤ → λl →
        // l`), and a worded row or a callee with no name answers beni's code
        // (`wrap (λl → l) 0`, `(λg → g) λl → l`): none is JavaScript's.
        const ct = m.calleeOf(m.datas[body.int()].lhs) orelse return false;
        if (m.jsRunner(ct) != 0) return false;
        if (m.isJsModule(ct[0])) return true;
        const td = m.declOf(ct) orelse return true;
        return calleeKind(m.in.birs.at(ct[0]), td) == .js;
    }

    /// Whether module `mi` is core's `Js`.
    pub fn isJsModule(m: *const Mod, mi: u32) bool {
        if (!m.in.isCore(mi) or mi >= m.names.module_names.len) return false;
        return std.mem.eql(u8, m.names.module_names[mi], "Js");
    }

    const CalleeKind = enum { js, worded, walked };

    /// How a callee of module `bir` reaches its caller's walk
    /// (`reachesJs`): by its words, which are its contract; by its own
    /// walk; or by nothing a walk follows.
    fn calleeKind(bir: Surface.View, d: Bir.Decl) CalleeKind {
        if (bir.ownSlotsV2(d).len != 0) return .worded;
        return switch (d.kind) {
            .value => .walked,
            // A row of JavaScript with no words, a markup primitive, a name
            // with no definition, or no value at all: no fact a walk follows.
            .foreign_value, .vocab_markup, .annotation_only, .type, .type_alias, .foreign_type, .schema, .vocab_element, .vocab_attribute, .vocab_event => .js,
        };
    }

    /// Whether a new cell of walk contract `c` at a location of kind `kind`
    /// is none (kernel §6 rule 10, *What it does not judge*): in a module of
    /// core, at a type variable, where the walk does not cast. A body of core
    /// gets a new cell at a type variable only from a row of core that names
    /// one there with no parameter of that variable, and each of those makes
    /// none: `List.builder`'s holes, `Dict.keyIndex`'s key (a key holds no
    /// cell, §12), `Js.throw`, which never answers; or from the element
    /// location of an empty list it made (`[]`), which the walk reads as one.
    /// A platform's row can answer a real one (`foreign make : ⊤ → fresh a`),
    /// so a platform's body is judged in full (research report 164).
    fn phantomAt(m: *const Mod, c: *const Contract.Contract, kind: Loc.Kind) bool {
        return kind == .@"var" and !c.casts and m.in.isCore(m.in.module);
    }

    /// Whether layouts `a` and `b` have the same entries, one by one: a
    /// contract read from another module has layouts of its own numbers
    /// (`Contract.Reader`), of the same locations.
    fn sameLayouts(m: *const Mod, a: []const u32, b: []const u32) bool {
        if (a.len != b.len) return false;
        for (a, b) |x, y| {
            if (x == y) continue;
            const xs = m.loc.layoutEntries(x);
            const ys = m.loc.layoutEntries(y);
            if (xs.len != ys.len) return false;
            for (xs, ys) |p, q| if (p.loc != q.loc or p.kind != q.kind or p.single != q.single) return false;
        }
        return true;
    }

    /// The function that worded declaration `d`, words `wc`, is an alias of
    /// (kernel §6 rule 10, *A declaration with no parameter whose body is a
    /// function*): a declaration with no parameter, words of a function, and
    /// a body that is a name of a declaration, followed through names with no
    /// words (`calleeOf`). Null for any other declaration.
    fn aliasOf(m: *const Mod, d: Bir.Decl, wc: *const Contract.Contract) ?[2]u32 {
        if (d.params != 0 or wc.arity == 0) return null;
        const body = d.body.unwrap() orelse return null;
        return switch (m.tags[body.int()]) {
            .top, .ext_value => m.calleeOf(body.int()) orelse .{ none, none },
            else => null,
        };
    }

    /// The first fact of the contract of function `t` that the words `wc`
    /// of its alias `di` do not say, as the text of a refusal, or null: an
    /// alias's contract is that function's, so the words are compared with
    /// it (`falseWord`). A function with no contract, or with a contract of
    /// other layouts than the words' (a type variable read at the alias's
    /// types), gives nothing to compare with: refused, with the fix.
    fn aliasWord(m: *Mod, di: u32, wc: *const Contract.Contract, t: [2]u32, whole: bool) Allocator.Error!?[]const u8 {
        const name = m.names.declName(m.in.module, di);
        const c = (if (t[0] == none) null else try m.declContract(t)) orelse
            return try m.falseText(name, "it is an alias of a function with no contract (its walk gave up, or its module passed a limit), so no word of it can be checked; write it with its parameters", .{});
        if (c.arity != wc.arity or !m.sameLayouts(c.layouts, wc.layouts))
            return try m.falseText(name, "it is an alias of a function whose contract is at other types than its words', so no word of it can be checked; write it with its parameters, whose walk is at its own types", .{});
        return m.falseWord(di, wc, c, false, whole);
    }

    /// The first fact of what the body of worded declaration `di`, words
    /// `wc`, does itself that its words do not say, as the text of a
    /// refusal, or null (kernel §6 rule 10, *What a worded body that reaches
    /// JavaScript does itself*, amended 2026-12-24). The body reaches
    /// JavaScript, so its walk is compared with its words at the facts that
    /// no call of code that JavaScript can run past its words made, of
    /// values that came through no answer of one (`Frame.ownContract`),
    /// below as `falseWord` reads them. An alias's words are compared with
    /// the contract of the function it names where that function is no
    /// such code (`jsCallee`). A body whose walk gave up, and a declaration
    /// with no parameter that is no alias, have no such contract: their
    /// words are trusted, as a row's are.
    fn ownWord(m: *Mod, di: u32, d: Bir.Decl, wc: *const Contract.Contract, walked: bool) Allocator.Error!?[]const u8 {
        if (m.aliasOf(d, wc)) |t| {
            if (t[0] == none or try m.jsCallee(t)) return null;
            if ((try m.declContract(t)) == null) return null;
            return m.aliasWord(di, wc, t, false);
        }
        if (!walked) return null;
        if (di >= m.own_walks.len) return null;
        const oc = m.own_walks[di] orelse return null;
        return m.falseWord(di, wc, oc, true, false);
    }

    /// A worded body is not trusted for a write (kernel §7, amended
    /// 2026-12-23; `backend.md` §4, *No writer call is unjudged*). Where a
    /// worded declaration's body reaches JavaScript (`js`), its walk is not
    /// compared with its words (rule 10), and its callers read the words:
    /// a line of the body that the walk accepted on its callers' ground, a
    /// parameter's, would be judged at no call. Each such line is refused,
    /// in every package. So is such a line of a lambda or a local function
    /// of the body (`callback_param`) that rests on what it captured or on a
    /// function's answer (`Line.captured`): `List.push (g ⊤) i` in
    /// `f i = …`, with `g` the declaration's function parameter. A lambda's
    /// own parameters are not that ground: the walk judges each call of the
    /// lambda and each callee it is handed to, where what the lambda is
    /// handed is read off that callee's contract (`call go xs`, `call
    /// List.map xss[*]`); a lambda that writes its parameter and goes where
    /// no walk follows it (answered, kept) is refused there, its `value`
    /// line. A send is no write (rule 13), and its line stays.
    fn untrustedWrites(m: *Mod) Allocator.Error!void {
        const bir = m.bir;
        if (m.lines.items.len == 0) return;
        const untrusted = try m.gpa.alloc(bool, bir.insts.len);
        defer m.gpa.free(untrusted);
        @memset(untrusted, false);
        var any = false;
        for (bir.decls, 0..) |d, di| {
            if (d.kind != .value or d.body == .none or bir.ownSlotsV2(d).len == 0) continue;
            if (di >= m.js.len or !m.js[di]) continue;
            @memset(untrusted[d.inst_start.int()..d.inst_end.int()], true);
            any = true;
        }
        if (!any) return;
        for (m.lines.items) |*l| {
            if (l.refused or l.inst >= untrusted.len or !untrusted[l.inst]) continue;
            // A send is no write: it asks nothing of the sender (kernel
            // §6.13), and what it hands the runtime escapes where the
            // function goes. What the words say the body keeps is checked
            // against what it does itself (`ownWord`).
            if (!(l.accepted == .param or (l.accepted == .callback_param and l.captured)) or l.kind == .send) continue;
            l.refused = true;
            l.cause = .words;
            l.detail = if (l.captured) "the body of a worded declaration reaches JavaScript, so its callers read only its words, and a write in a function of the body that rests on what the function captured, or on a function's answer, is taken to rest on its callers, whom no call judges" else "the body of a worded declaration reaches JavaScript, so its callers read only its words, and a write it accepts on its callers' ground is judged at no call";
            l.hoists = &.{};
        }
    }

    /// The first fact of walk contract `c` of worded declaration `di` that
    /// its words' contract `wc` does not say, as the text of a refusal, or
    /// null when `c` is below `wc` (kernel §6 rule 10, *A worded body is
    /// checked against its walk*): what a caller reads of the walk, the
    /// words say too, or something more pessimistic. Both contracts are of
    /// this module's table and of one signature. A walk of other layouts than
    /// the words' (a declaration with no parameter whose body is a function
    /// value that is no name, no lambda and no partial: an `if`, a `let`, a
    /// field, a call's answer) has nothing to compare the words with: it is
    /// refused, with the fix. Counts no work.
    /// `asserted`: the body reaches JavaScript, and a position its words
    /// state of a parameter's list where its own part answers the list's
    /// elements at every position is asserted, not judged (`srcCovered`).
    /// `whole`: the walk is the body's whole (it reaches no JavaScript, or
    /// an alias is compared with what it names), and the facts of a
    /// function parameter that only such a walk is compared at are read too
    /// (`falseFnUse`, the held functions and the fiber facts; kernel §6 rule
    /// 10, *Below*, amended 2026-12-24). The points inside the call where
    /// code of the caller runs are compared in either (`falseSwitch`): the
    /// own part keeps only the marks and moments the body made itself
    /// (`Frame.own_marks`, `Frame.ownMoments`; amended 2026-12-25, #3174).
    fn falseWord(m: *Mod, di: u32, wc: *const Contract.Contract, c: *const Contract.Contract, asserted: bool, whole: bool) Allocator.Error!?[]const u8 {
        const d = m.bir.decls[di];
        // `Record.copy`'s `copyof` is applied by its caller's own rule
        // (`Frame.recordCopy`). `entry` is a protocol of the runtime (rule
        // 13), judged at the program's entry: its record, parameter 0, is not
        // compared, and every other parameter is (#3161).
        if (wc.record_copy) return null;
        const skip0 = wc.entry;
        if (wc.arity != c.arity or !m.sameLayouts(wc.layouts, c.layouts))
            return try m.falseText(m.names.declName(m.in.module, di), "its body is a function value whose walk is not at its words' types (a value with no parameter that is no name, no lambda and no partial), so no word of it can be checked; write it with its parameters", .{});
        var pw = try m.gpa.alloc(u32, wc.arity);
        defer m.gpa.free(pw);
        @memset(pw, 0);
        var rw: u32 = 0;
        for (m.bir.ownSlotsV2(d)) |s| {
            if (s[0] == Bir.own_result) rw = s[1] else if (s[0] < wc.arity) pw[s[0]] = s[1];
        }
        borrowWords(m.bir.ownSlotsWalk(d), pw);
        const walk_words = m.bir.ownSlotsWalk(d);
        const name = m.names.declName(m.in.module, di);
        for (0..c.arity) |j| {
            if (skip0 and j == 0) continue;
            const pes = m.loc.layoutEntries(c.layouts[j]);
            for (pes, 0..) |pe, e| {
                const cf = c.flags[c.off[j] + e];
                const wf = wc.flags[wc.off[j] + e];
                const missing = cf & ~wf;
                if (missing & (Contract.flag_r | Contract.flag_w | Contract.flag_e | Contract.flag_a) == 0) continue;
                const at = try m.atText(pe.loc);
                const words = try m.wordsText(pw[j], walk_words, j);
                if (cf & Contract.flag_r != 0 and wf & Contract.flag_r == 0)
                    return try m.falseText(name, "the body reads parameter {d}{s}, and its words `{s}` say that it does not ({s})", .{ j + 1, at, words, if (shallowParam(walk_words, j)) "`shallow`: no location below its storage" else "`unused`" });
                if (cf & Contract.flag_w != 0 and wf & Contract.flag_w == 0)
                    return try m.falseText(name, "the body writes parameter {d}{s}, and its words `{s}` say that it does not (`written` writes the storage, `consumed` all of it)", .{ j + 1, at, words });
                if (cf & Contract.flag_e != 0 and wf & Contract.flag_e == 0)
                    return try m.falseText(name, "the body lets parameter {d}{s} escape, and its words `{s}` keep it (`escaped` says that it escapes)", .{ j + 1, at, words });
                if (cf & Contract.flag_a != 0 and wf & (Contract.flag_a | Contract.flag_r) == 0)
                    return try m.falseText(name, "the body answers parameter {d}{s}, and its words `{s}` say that it does not read it", .{ j + 1, at, words });
            }
        }
        if (try m.falseSwitch(di, name, wc, c, skip0)) |t| return t;
        const res_es = m.loc.layoutEntries(c.layouts[c.arity]);
        const rwords = try m.wordsText(rw, &.{}, none);
        for (res_es, c.res, wc.res, 0..) |re, srcs, wsrcs, ri| {
            // One cell at two places of the location: a count. Where a cell
            // the body made is there, it can be the one at two places, and
            // the count is the walk's own: judged. Where only cells it was
            // handed are there, it is asserted by the words that state
            // positions, and not judged (`srcCovered`). In a module of core, a
            // new cell at a type variable of the result is none where the body
            // does not cast (`phantomAt`).
            const made_here = hasKind(srcs, .fresh) and !m.phantomAt(c, re.kind);
            if (hasKind(srcs, .twice) and !hasKind(wsrcs, .twice) and made_here)
                return try m.falseText(name, "the body answers one new cell at two places of the result{s}, and the words `{s}` say that each is at one", .{ try m.atText(re.loc), rwords });
            for (srcs) |s| {
                if (skip0 and namesParam0(c, s)) continue;
                if (srcCovered(s, wsrcs, asserted)) {
                    // A new cell at two locations of the result: the words name one site for both.
                    if (s.kind == .fresh) if (try m.freshApart(c, wc, s, ri)) |other|
                        return try m.falseText(name, "the body answers one new value in the result{s} and in the result{s}, and the words `{s}` say that they are two (`exclusive`)", .{ try m.atText(re.loc), try m.atText(res_es[other].loc), rwords });
                    continue;
                }
                return try m.falseText(name, "the body answers {s} in the result{s}, and the words `{s}` do not say so", .{ try m.srcText(s), try m.atText(re.loc), rwords });
            }
        }
        // What the body leaves in a parameter's cells (kernel §13): each
        // source of the walk's renewal, or the location's own cells where
        // the walk leaves it as it was, the words name there too.
        for (0..c.arity) |j| for (c.off[j]..c.off[j + 1]) |i| {
            if (skip0 and j == 0) continue;
            const cr = c.renewAt(i);
            const wr = wc.renewAt(i);
            if (cr == null and wr == null) continue;
            const self = [1]Src{.{ .kind = .param, .a = @intCast(j), .e = @intCast(i - c.off[j]) }};
            for (cr orelse &self) |s| if (!srcCovered(s, wr orelse &self, asserted))
                return try m.falseText(name, "the body leaves {s} in the contents of parameter {d}{s}, and its words `{s}` do not say so", .{ try m.srcText(s), j + 1, try m.atText(m.loc.layoutEntries(c.layouts[j])[i - c.off[j]].loc), try m.wordsText(pw[j], walk_words, j) });
        };
        if (c.renew_shared and !wc.renew_shared)
            return try m.falseText(name, "the body can leave one cell at two places of a parameter's cells in one run, and its words say that it cannot", .{});
        if (c.nonlinear and !wc.nonlinear and !dupsOnly(c))
            return try m.falseText(name, "the body can answer one cell of a parameter at two places of its result, and its words say that it cannot", .{});
        if (c.casts and !wc.casts)
            return try m.falseText(name, "the body answers a value at a type variable of another type than its own (a cast), and its words say that it does not", .{});
        if (c.old_result and !wc.old_result)
            return try m.falseText(name, "the body can answer an object that was there before the call, and its words say that it answers a new one", .{});
        for (0..c.arity) |j| {
            if (skip0 and j == 0) continue;
            const g = c.fns[j] orelse continue;
            const wg = wc.fns[j] orelse continue;
            if (g.arity != wg.arity or !m.sameLayouts(g.layouts, wg.layouts)) continue;
            const words = try m.wordsText(pw[j], walk_words, j);
            if (g.called and !wg.called) return try m.falseText(name, "the body calls function parameter {d}, and its words `{s}` say that it does not", .{ j + 1, words });
            if (g.lost and !wg.lost) return try m.falseText(name, "the body keeps function parameter {d} where no contract describes its holder, and its words `{s}` say that it does not (`once` and `many` say that it is called and not kept)", .{ j + 1, words });
            if (g.ans_escapes and !wg.ans_escapes) return try m.falseText(name, "the body lets the answer of function parameter {d} escape, and its words `{s}` say that it does not", .{ j + 1, words });
            if (g.rewrites and !wg.rewrites) return try m.falseText(name, "the body changes a value after it handed it to function parameter {d}, which its words `{s}` do not say", .{ j + 1, words });
            if (whole) if (try m.falseFnUse(name, j, g, wg, words, wordsKeepFn(wc, j), has(pw[j], .once))) |t| return t;
            // `taken` asserts what the owner hands and reads no more, which no walk derives.
            const taken = has(pw[j], .taken);
            for (0..g.arity) |k| for (m.loc.layoutEntries(g.layouts[k]), 0..) |fe, i| {
                const slot = g.off[k] + i;
                const free = wg.free[slot] and !taken;
                if (free and !g.free[slot])
                    return try m.falseText(name, "the body reads again what it hands function parameter {d} at its parameter {d}{s}, and its words `{s}` say that it does not", .{ j + 1, k + 1, try m.atText(fe.loc), words });
                for (g.supply[slot]) |s| {
                    const covered = switch (s.kind) {
                        .param, .answer, .twice, .held, .decoded => srcCovered(s, wg.supply[slot], asserted),
                        // A cell the body made: a caller names it only where the body answers it too.
                        // In a module of core, at a type variable, where the body does not
                        // cast, it is none (`phantomAt`).
                        .fresh => m.phantomAt(c, fe.kind) or !answersSite(c, s.a) or hasKind(wg.supply[slot], .fresh),
                        // Outside every frame: a function the owner hands it to may not write it.
                        .outside => !wg.free[slot] or hasKind(wg.supply[slot], .outside),
                    };
                    if (!covered) return try m.falseText(name, "the body hands {s} to function parameter {d} at its parameter {d}{s}, and its words `{s}` do not say so", .{ try m.srcText(s), j + 1, k + 1, try m.atText(fe.loc), words });
                }
            };
        }
        if (!whole) return null;
        // The functions held below a parameter (kernel §6 rule 2, *A function
        // held in a value*): no word describes them, so a caller does
        // nothing with them at the call, and reads only what the `top` use
        // where they went into the value asks (they keep what they are
        // handed, and every argument escapes there). What a caller of a walk
        // reads past that, the words cannot say (kernel §6 rule 10, *Below*,
        // amended 2026-12-24; #3161).
        if (c.held.len != 0) for (0..c.arity) |j| for (c.off[j]..c.off[j + 1]) |i| {
            if (skip0 and j == 0) continue;
            const h = c.heldAt(i) orelse continue;
            if (wc.heldAt(i) != null) continue;
            const at = try m.atText(m.loc.layoutEntries(c.layouts[j])[i - c.off[j]].loc);
            const words = try m.wordsText(pw[j], walk_words, j);
            if (h.ans_own) return try m.falseText(name, "the body writes in place what a function held in parameter {d}{s} answers, and no word says so: a caller would not judge that answer (write a copy, `List.copy`)", .{ j + 1, at });
            if (h.ans_escapes) return try m.falseText(name, "the body lets the answer of a function held in parameter {d}{s} escape, and its words `{s}` do not say so", .{ j + 1, at, words });
            if (h.receiver) return try m.falseText(name, "the body calls a function held in parameter {d}{s} as a method of its record, which JavaScript runs with the record as `this`, and its words `{s}` do not say so", .{ j + 1, at, words });
            if (h.within or h.runs_on or h.defect) return try m.falseText(name, "the body runs a function held in parameter {d}{s} within the call, and its words `{s}` do not say so", .{ j + 1, at, words });
        };
        // The fiber facts of the body itself (kernel §13 item 12, *A
        // defect*, (d)): a row's words say none of them.
        if (c.runs_on and !wc.runs_on) return try m.falseText(name, "the body can park its fiber while it is masked or lent to a scheduler of its own, and no word says so", .{});
        if (c.hosts and !wc.hosts) return try m.falseText(name, "the body runs a writer of a cell at its points of suspension, and no word says so", .{});
        if (c.hosts_forked and !wc.hosts_forked) return try m.falseText(name, "the body starts a fiber that can still run where it returns, and no word says so", .{});
        return null;
    }

    /// Whether parameter `j` of declaration `di`'s annotation is a function
    /// type that `pure` marks (`Bir.isPureMark`).
    fn purePar(m: *const Mod, di: u32, j: u32) bool {
        const bir = m.bir;
        const t = bir.decls[di].annotation.unwrap() orelse return false;
        if (bir.instTag(t) != .type_fn) return false;
        const params = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(bir.instData(t).lhs))), Bir.Inst.Index);
        if (j >= params.len) return false;
        return bir.instTag(params[j]) == .type_fn and bir.isPureMark(params[j].int());
    }

    /// The first fact of walk contract `c` about the points inside the call
    /// where code of the caller runs (kernel §13 item 11 (B), item 12) that
    /// the words `wc` do not state, as the text of a refusal, or null
    /// (kernel §6 rule 10, *Below*, amended 2026-12-25). `c` is the whole
    /// walk of a body that reaches no JavaScript, or the own part of one
    /// that does (`Frame.ownContract`, #3174). A caller of a
    /// worded row plays the words' moments and the call's own switch point,
    /// which comes before all that the row does: a fact of the walk that
    /// asks more is one no call judges. Two kinds:
    /// - the mark of a cell's handle (`Contract.flag_m`): the body keeps a
    ///   value of the contents across a point where another fiber can run,
    ///   which writes it in place there; no word states a mark;
    /// - a moment that shows a caller's code something the call's switch
    ///   point does not (`Frame.parkNews`; a park of no handle where it
    ///   names an answer held across it or comes after a fork, as the
    ///   play of it reads), unless the words have a moment of the same kind
    ///   on the same handle that names all of it.
    /// A park and a mark are of another fiber, which runs inside a call
    /// only where it can suspend: a body that cannot (its effect, `own`
    /// `no`) runs no other fiber of its scheduler between its own reads, so
    /// its parks and marks, which its walk makes at each impure call, are
    /// not compared; its runs of a function parameter are. `skip0`:
    /// parameter 0 is an entry row's record, the runtime's protocol.
    fn falseSwitch(m: *Mod, di: u32, name: []const u8, wc: *const Contract.Contract, c: *const Contract.Contract, skip0: bool) Allocator.Error!?[]const u8 {
        const parks = if (m.in.dispatch) |dt| dt.effectDecl(di).own != .no else true;
        // An `entry` row keeps its words: they are the runtime's protocol.
        const remedy = if (wc.entry) "" else ", or remove the words: a caller then reads what the walk finds";
        if (parks) for (0..c.arity) |j| {
            if (skip0 and j == 0) continue;
            for (m.loc.layoutEntries(c.layouts[j]), 0..) |pe, e| {
                const i = c.off[j] + e;
                if (c.flags[i] & Contract.flag_m == 0 or wc.flags[i] & Contract.flag_m != 0) continue;
                return try m.falseText(name, "the body keeps a value of the contents of parameter {d}{s} (one it read there or put there) across a point where another fiber can run, and no word says so: a caller would let that fiber write the value in place there (read the cell again after that point{s})", .{ j + 1, try m.atText(pe.loc), remedy });
            }
        };
        // The function a cell hands or lends its contents to is `pure`
        // (kernel §13 item 14, rule (P)): it reaches no cell and runs no
        // other fiber, so a run of it shows a caller's code nothing, and
        // what the cell holds while it runs (`Ref.taken`, `backend.md` §4,
        // *`Ref.with` is its function's body*) is no news. A write in place
        // before or after it still is.
        var cell_fns: u64 = 0;
        for (m.bir.ownSlotsV2(m.bir.decls[di])) |s| if (s[0] < c.arity and s[0] < 64 and s[1] & (Ast.OwnWord.cellupdate.bit() | Ast.OwnWord.cellmodify.bit()) != 0 and m.purePar(di, s[0])) {
            cell_fns |= @as(u64, 1) << @intCast(s[0]);
        };
        for (m.bir.ownSlotsWalk(m.bir.decls[di])) |s| if (s[0] < c.arity and s[0] < 64 and s[1] & Ast.OwnWord3.cellborrow.bit() != 0 and m.purePar(di, s[0])) {
            cell_fns |= @as(u64, 1) << @intCast(s[0]);
        };
        for (c.moments) |mo| {
            if (mo.kind == .park and !parks) continue;
            if (mo.kind != .fork and !Frame.parkNews(c, mo)) continue;
            if (mo.kind == .run and mo.wrote.len == 0 and mo.after.len == 0 and mo.h != none) if (paramOfLoc(c, mo.k)) |j| if (j < 64 and cell_fns & (@as(u64, 1) << @intCast(j)) != 0) {
                const stale = for (mo.held) |x| {
                    if (x.stale) break true;
                } else false;
                if (!stale) continue;
            };
            if (mo.h == none) {
                const forked = for (mo.pre) |x| {
                    if (x != 0 and x % 2 == 0) break true;
                } else false;
                if (mo.after.len == 0 and !forked) continue;
            }
            if (skip0 and c.arity != 0 and mo.h != none and mo.h < c.off[1]) continue;
            if (skip0 and c.arity != 0 and mo.kind != .park and mo.k < c.off[1]) continue;
            const covered = for (wc.moments) |wm| {
                if (wm.h != mo.h or wm.kind != mo.kind or wm.k != mo.k) continue;
                if (heldCovered(mo.held, wm.held) and heldCovered(mo.after, wm.after) and u32Covered(mo.wrote, wm.wrote) and u32Covered(mo.pre, wm.pre)) break true;
            } else false;
            if (covered) continue;
            const point = switch (mo.kind) {
                .park => "parks its fiber",
                .run => "runs a function parameter",
                .fork => "starts a function parameter in a fiber of its own",
            };
            const text = if (mo.h == none)
                try std.fmt.allocPrint(m.arena, "the body {s} after it {s}, and no word says so", .{ point, if (mo.after.len != 0) "ran a function parameter whose answer it reads after that point" else "started a function parameter in a fiber of its own" })
            else if (paramOfLoc(c, mo.h)) |j|
                try std.fmt.allocPrint(m.arena, "the body {s} {s} the cell of parameter {d}{s}, and no word says so", .{ point, momentWhy(mo), j + 1, try m.atText(m.loc.layoutEntries(c.layouts[j])[mo.h - c.off[j]].loc) })
            else
                try std.fmt.allocPrint(m.arena, "the body {s} {s} a cell it was handed, and no word says so", .{ point, momentWhy(mo) });
            return try m.falseText(name, "{s}: a caller of the words judges the call as one switch point before all that the row does (keep nothing the call changed or read across that point{s})", .{ text, remedy });
        }
        return null;
    }

    /// What walk moment `mo` shows that the call's own switch point does
    /// not (`Frame.parkNews`), as the words of a refusal.
    fn momentWhy(mo: Contract.Moment) []const u8 {
        if (mo.kind == .park) for (mo.pre) |x| if (x != 0 and x % 2 == 0) return "after it started a fiber that can reach";
        for (mo.held) |x| if (x.stale) return "after it wrote in place a value held in";
        if (mo.wrote.len != 0) return "after it wrote in place a value it can have read from";
        if (mo.after.len != 0) return "before it writes in place a value held in";
        return "while a value it did not hold at the call is in";
    }

    /// The parameter of `c` whose locations hold location `i` of its `flags`.
    fn paramOfLoc(c: *const Contract.Contract, i: u32) ?usize {
        for (0..c.arity) |j| if (c.off[j] <= i and i < c.off[j + 1]) return j;
        return null;
    }

    /// Whether each of `xs` is in `ys`, as a moment of the words names it.
    fn heldCovered(xs: []const Contract.Held, ys: []const Contract.Held) bool {
        for (xs) |x| {
            for (ys) |y| {
                if (x.loc == y.loc and x.src.eql(y.src) and (y.stale or !x.stale) and (!y.renamed or x.renamed)) break;
            } else return false;
        }
        return true;
    }

    fn u32Covered(xs: []const u32, ys: []const u32) bool {
        for (xs) |x| if (std.mem.indexOfScalar(u32, ys, x) == null) return false;
        return true;
    }

    /// Whether source `s` of walk contract `c` names parameter 0's cells: its
    /// location, its function's answer, or a function held below it.
    fn namesParam0(c: *const Contract.Contract, s: Src) bool {
        return switch (s.kind) {
            .param, .answer, .decoded => s.a == 0,
            .held => s.a < c.off[1],
            .fresh, .outside, .twice => false,
        };
    }

    /// Whether the words `wc` keep function parameter `j` past the call: a
    /// location of it escapes or is answered (`Frame.keepsFn`).
    fn wordsKeepFn(wc: *const Contract.Contract, j: usize) bool {
        for (wc.flags[wc.off[j]..wc.off[j + 1]]) |x| if (x & (Contract.flag_a | Contract.flag_e) != 0) return true;
        return false;
    }

    /// Whether the answer of the function of use `g` holds something a write
    /// edits in place: a list, a field slot, or a value of a type variable or
    /// of JavaScript's, below no cell.
    fn answerHolds(m: *Mod, g: *const Contract.Fn) bool {
        const es = m.loc.layoutEntries(g.layouts[g.arity]);
        for (es) |e| switch (e.kind) {
            .list, .field, .@"var", .@"opaque" => return true,
            .cell, .closure => {},
        };
        return false;
    }

    /// The first fact of the walk's use `g` of function parameter `j` that a
    /// caller reads and that the words' use `wg` does not say, as the text of
    /// a refusal, or null (kernel §6 rule 10, *Below*, amended 2026-12-24;
    /// #3161, #3160). Only for a body whose walk is compared whole: a body
    /// that reaches JavaScript is trusted by its words there (the owner's
    /// decision, 2026-12-24), and a write it accepts on its callers' ground
    /// is refused at its line (`untrustedWrites`). `keeps`: the words let
    /// the function escape or answer it; `once`: the word `once`.
    fn falseFnUse(m: *Mod, name: []const u8, j: usize, g: *const Contract.Fn, wg: *const Contract.Fn, words: []const u8, keeps: bool, once: bool) Allocator.Error!?[]const u8 {
        // Kernel §6 rule 8, *A write of what a function parameter answers*:
        // the walk accepted the write on the caller's ground, and asks the
        // caller to judge the answer. No word asks it.
        // An answer that holds nothing a write edits (an `Int`) asks nothing.
        if (g.ans_own and !wg.ans_own and answerHolds(m, g)) return try m.falseText(name, "the body writes in place what function parameter {d} answers, and no word says so: a caller would not judge that answer (write a copy, `List.copy`)", .{j + 1});
        // A caller reads a function that its holder loses or keeps as run
        // only past the call, unless the holder says that it runs it within
        // too (`Frame.ranWithin`, #3108); one it calls and neither loses nor
        // keeps, as run within.
        if (g.within and !wg.within and (wg.lost or keeps)) return try m.falseText(name, "the body runs function parameter {d} within the call, and its words `{s}` keep it past the call and do not say that it runs within (`once` and `many` say that it is called and not kept)", .{ j + 1, words });
        // Read only where the holder does not lose the function (`Frame.startedAt`).
        if (g.kept_out and !wg.kept_out and !wg.lost) return try m.falseText(name, "the body can keep function parameter {d} past the call where nothing starts it in a fiber of its own, and its words `{s}` say that it does not", .{ j + 1, words });
        if (g.runs_on and !wg.runs_on) return try m.falseText(name, "the body can run function parameter {d} while its fiber is masked or lent to a scheduler of its own, and its words `{s}` do not say so", .{ j + 1, words });
        if (g.defect and !wg.defect) return try m.falseText(name, "a defect can run function parameter {d}, which the body keeps where code that runs after a throw runs it, and its words `{s}` do not say so", .{ j + 1, words });
        if (wg.forks and !g.forks) return try m.falseText(name, "its words `{s}` say that the body only starts function parameter {d} in a fiber of its own, and it does more with it", .{ words, j + 1 });
        if (wg.starts and !g.starts) return try m.falseText(name, "its words `{s}` say that the body only starts function parameter {d} in a new root fiber, and it does more with it", .{ words, j + 1 });
        if (wg.before & ~g.before != 0) return try m.falseText(name, "its words `{s}` say that function parameter {d} runs before another, and the body runs it later", .{ words, j + 1 });
        // `once`, and a cell's callback (`Fn.once`): the body runs it at
        // most once in each call and hands it to no other holder.
        if ((once or wg.once) and !g.runs_once) return try m.falseText(name, "the body can run function parameter {d} more than once in a call, or hands it on, and its words `{s}` say that it runs it once", .{ j + 1, words });
        return null;
    }

    /// Whether the words' sources `ws` at a location name the cells of the
    /// walk's source `s` there (`falseWord`): a parameter location at the
    /// same position or at none, a function parameter's answer; `outside`
    /// by `outside`; a cell the body made by `outside`, or,
    /// where it did not let it escape, by a new cell of the words, a
    /// parameter location or a function parameter's answer (each of which a
    /// caller writes only where it may write what it handed, and reads as
    /// held by what it handed).
    ///
    /// Where `asserted` (`falseWord`), a parameter location at every
    /// position is named by the words' at some: in a body that reaches
    /// JavaScript the position is the words' (`List.set` answers its list
    /// whole when the index is outside it, which no walk tells apart).
    fn srcCovered(s: Src, ws: []const Src, asserted: bool) bool {
        // A count of cells the body was handed is not judged: a word that
        // states positions asserts that each is at one place, as `taken`
        // asserts what a loop hands, and no walk of a permutation
        // (`List.swap`'s two `set`s) or of a merge derives it (research
        // report 162). A count where a cell the body made is is judged by
        // `falseWord`.
        if (s.kind == .twice) return true;
        for (ws) |w| switch (s.kind) {
            .param => if (w.kind == .param and w.a == s.a and w.e == s.e and (w.p == 0 or w.p == s.p or (asserted and s.p == 0))) return true,
            .answer => if (w.kind == .answer and w.a == s.a and w.e == s.e) return true,
            .held => if (w.kind == .held and w.a == s.a and w.e == s.e) return true,
            // A new cell or `outside` (kernel §6 rule 14): words of `outside`
            // cover it, and the same source with an escape at least as wide.
            .decoded => if (w.kind == .outside or (w.kind == .decoded and w.a == s.a and w.e == s.e and (s.p == 0 or w.p != 0))) return true,
            .twice => unreachable,
            .outside => if (w.kind == .outside) return true,
            .fresh => switch (w.kind) {
                .outside => return true,
                .fresh => if (s.e == 0 or w.e != 0) return true,
                .param, .answer, .held => if (s.e == 0) return true,
                .twice, .decoded => {},
            },
        };
        return false;
    }

    /// Whether walk contract `c` is `nonlinear` only by a cell at two places
    /// of one summary location (`twice`, which `srcCovered` reads): no
    /// parameter location or function answer is a source of two locations
    /// of its result, so no cell of a parameter is at two of them.
    fn dupsOnly(c: *const Contract.Contract) bool {
        for (c.res, 0..) |srcs, ri| for (srcs) |s| {
            if (s.kind != .param and s.kind != .answer and s.kind != .held) continue;
            for (c.res[ri + 1 ..]) |other| for (other) |x| if (x.kind == s.kind and x.a == s.a and x.e == s.e) return false;
        };
        return true;
    }

    fn hasKind(ws: []const Src, k: Src.Kind) bool {
        for (ws) |w| if (w.kind == k) return true;
        return false;
    }

    /// Whether walk contract `c` answers the cell the body made at site `a`.
    fn answersSite(c: *const Contract.Contract, a: u16) bool {
        for (c.res) |srcs| for (srcs) |s| if (s.kind == .fresh and s.a == a) return true;
        return false;
    }

    /// Another location of the walk's result where the new cell `s` at
    /// location `ri` is too, while the words name no one site for both: a
    /// cell at two places that the words say are two (`exclusive`).
    fn freshApart(m: *Mod, c: *const Contract.Contract, wc: *const Contract.Contract, s: Src, ri: usize) Allocator.Error!?usize {
        _ = m;
        for (c.res, 0..) |srcs, rj| {
            if (rj == ri) continue;
            const there = for (srcs) |x| {
                if (x.kind == .fresh and x.a == s.a) break true;
            } else false;
            if (!there) continue;
            if (hasKind(wc.res[ri], .outside) or hasKind(wc.res[rj], .outside)) continue;
            const shared = for (wc.res[ri]) |x| {
                if (x.kind != .fresh) continue;
                if (for (wc.res[rj]) |y| {
                    if (y.kind == .fresh and y.a == x.a) break true;
                } else false) break true;
            } else false;
            if (!shared) return rj;
        }
        return null;
    }

    fn srcText(m: *Mod, s: Src) Allocator.Error![]const u8 {
        return switch (s.kind) {
            .param => std.fmt.allocPrint(m.arena, "parameter {d}'s value{s}", .{ s.a + 1, if (s.p == 0) "" else if ((s.p - 1) % 2 == 0) " at the position its key names" else " at the other positions" }),
            .answer => std.fmt.allocPrint(m.arena, "the answer of function parameter {d}", .{s.a + 1}),
            .held => std.fmt.allocPrint(m.arena, "the answer of a function held at parameter location {d}", .{s.a}),
            .decoded => std.fmt.allocPrint(m.arena, "what a decoding run of parameter {d}'s schema answers", .{s.a + 1}),
            .twice => "one cell at two places of a list (`twice`)",
            .outside => "a value outside every frame (a top-level value, or JavaScript's)",
            .fresh => if (s.e != 0) "a new value that it let escape" else "a new value",
        };
    }

    /// The words of parameter `j` (or of the result, `j == none`), as written.
    fn wordsText(m: *Mod, w: u32, walk_words: []const [2]u32, j: usize) Allocator.Error![]const u8 {
        var out: std.Io.Writer.Allocating = .init(m.arena);
        for (std.enums.values(W)) |x| if (has(w, x)) {
            if (out.written().len != 0) out.writer.writeAll(" ") catch return error.OutOfMemory;
            out.writer.writeAll(@tagName(x)) catch return error.OutOfMemory;
        };
        if (j != none) for (walk_words) |s| if (s[0] == j) for (std.enums.values(Ast.OwnWord3)) |x| if (s[1] & x.bit() != 0) {
            if (out.written().len != 0) out.writer.writeAll(" ") catch return error.OutOfMemory;
            out.writer.writeAll(@tagName(x)) catch return error.OutOfMemory;
        };
        if (out.written().len == 0) return "(none)";
        return out.written();
    }

    /// ` at ` and location text `l`, or nothing for a value's own storage.
    fn atText(m: *Mod, loc: u32) Allocator.Error![]const u8 {
        const l = try m.locText(loc);
        if (l.len == 0) return "";
        return std.fmt.allocPrint(m.arena, " at {s}", .{l});
    }

    /// The refusal of worded declaration `di` of a module outside core
    /// whose body reaches JavaScript (`js_words`), naming what it reaches
    /// it through (`js_via`).
    fn jsWordText(m: *Mod, di: u32) Allocator.Error![]const u8 {
        const name = m.names.declName(m.in.module, di);
        const via = if (di < m.js_via.len) m.js_via[di] else no_via;
        // The edge counts because the checker cannot see the code: a row
        // with no contract (a walk that gave up, a module past a limit), one
        // that casts or hands a parameter to such code, a codec. It is read
        // as JavaScript, and the message says why.
        const unseen = di < m.js_unseen.len and m.js_unseen[di];
        const what = if (unseen) "code that the ownership checker cannot see (a row with no contract, one that casts, one that hands a value to a parameter with no word, or the compiler's own), which it reads as JavaScript," else "JavaScript";
        if (via[0] == none or via[0] >= m.names.module_names.len) return std.fmt.allocPrint(m.arena, "{s} is refused: it has ownership words, and its body reaches {s}", .{ name, std.mem.trimEnd(u8, what, ",") });
        const callee = m.names.declName(via[0], via[1]);
        const module = m.names.module_names[via[0]];
        return std.fmt.allocPrint(m.arena, "{s} is refused: it has ownership words, and its body reaches {s} through `{s}.{s}`", .{ name, what, module, callee });
    }

    fn falseText(m: *Mod, name: []const u8, comptime fmt: []const u8, args: anytype) Allocator.Error![]const u8 {
        const what = try std.fmt.allocPrint(m.arena, fmt, args);
        return std.fmt.allocPrint(m.arena, "{s} is refused: false-word: {s}", .{ name, what });
    }

    /// The result of a worded row that the words do not describe: it can be
    /// a cell outside every frame (JavaScript's, a cell's contents), so no
    /// frame may write it, and it can hold every cell of every parameter, at
    /// any place (kernel §6.10: a missing fact is the pessimistic one).
    ///
    /// A result of no location holds no parameter location as a source.
    /// Where a word says that the result can be anything (`unknown`), or puts
    /// a parameter's elements in it that the result's layout cannot place
    /// (`elementof`, `taken`; `escape`), the JavaScript value can still be
    /// each, and a cast reads it back: every parameter location escapes
    /// (research report 150). Where the result has no word and each parameter
    /// has a word that does not put it in the result (`borrowed List a →
    /// Int`, `List.length`), those words are the positive facts: no word
    /// places a parameter there, and a result of a type of no location is
    /// no cell of a frame. A result from behind a cell (`lent`, `cellread`)
    /// is the cell's contents, which escaped where they went in.
    fn undescribed(m: *Mod, c: *Contract.Contract, res: []std.ArrayList(Src), result: PlaceId, escape: bool) Allocator.Error!void {
        c.nonlinear = true;
        for (res) |*r| {
            try r.append(m.gpa, Src.outside);
            for (0..c.arity) |j| for (0..m.loc.layoutEntries(c.layouts[j]).len) |e| try r.append(m.gpa, .{ .kind = .param, .a = @intCast(j), .e = @intCast(e) });
        }
        if (escape and !try m.placedAnywhere(result, m.loc.layoutEntries(c.layouts[c.arity]))) for (@constCast(c.flags)) |*x| {
            x.* |= Contract.flag_e;
        };
    }

    /// Put `src`, a source at the location `from` of a parameter, among the
    /// result's elements. Whether each of its cells is where a reader can
    /// name it (`placedSafely` at the element's place, `placedAnywhere`
    /// where the result has no element): where not (a result of no location,
    /// one with no element, an element of no location), the caller makes it
    /// escape (research report 150). A value that is no element (`elem_typed`
    /// false: `stored List Int` beside a list of `List (List Int)`) is put
    /// below an element, at a depth no word names: it is at every element
    /// location, never at the one its label path names (research report 157).
    fn intoElems(m: *Mod, res: []std.ArrayList(Src), result: PlaceId, relem: ?*const Loc.Proj, from: Loc.Entry, src: Src, elem_typed: bool) Allocator.Error!bool {
        const pr = relem orelse {
            for (res) |*r| try r.append(m.gpa, src);
            return m.placedAnywhere(result, m.loc.layoutEntries(try m.loc.layoutOf(result)));
        };
        const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
        var found = false;
        var placed = false;
        if (elem_typed) for (child, 0..) |ce, k| if (m.holdsAt(from, ce) and pr.up[k] != none) {
            if (ce.loc == from.loc) found = true;
            placed = true;
            try res[pr.up[k]].append(m.gpa, src);
        };
        if (!found) for (pr.up) |u| if (u != none) {
            placed = true;
            try res[u].append(m.gpa, src);
        };
        return placed and try m.placedSafely(pr.child, child, from);
    }

    /// The result's elements hold the elements of parameter `j`. An element
    /// location that no location of the result holds but the storage (a
    /// `copyof Int`) escapes (research report 150).
    fn elemsToElems(m: *Mod, res: []std.ArrayList(Src), sig: Sig, c: *const Contract.Contract, j: u32) Allocator.Error!void {
        const pself = try m.selfLoc(sig.params[j]);
        const rself = try m.selfLoc(sig.result);
        const res_es = m.loc.layoutEntries(c.layouts[c.arity]);
        for (m.loc.layoutEntries(c.layouts[j]), 0..) |pe, e| {
            // The list's own storage is the new list's, not an element; a
            // wide entry there (a parameter of a type variable) holds the
            // elements too, so it is read as one (research report 148).
            if (pe.loc == pself and !pe.kind.wide()) continue;
            const src: Src = .{ .kind = .param, .a = @intCast(j), .e = @intCast(e) };
            var found = false;
            var placed = false;
            for (res_es, 0..) |re, ri| if (m.holdsAt(pe, re) and re.loc != rself) {
                if (re.loc == pe.loc) found = true;
                placed = true;
                try res[ri].append(m.gpa, src);
            };
            if (!found) for (res_es, 0..) |re, ri| if (re.loc != rself) {
                placed = true;
                try res[ri].append(m.gpa, src);
            };
            // A wide element location (`copyof` of a list of a type variable)
            // whose cells can be at a part of the result of no location escapes
            // too (`placedSafely`).
            if (!placed or (pe.kind.wide() and !try m.placedSafely(sig.result, res_es, pe))) @constCast(c.flags)[c.off[j] + e] |= Contract.flag_e;
            if (try m.castsAt(sig.params[j], sig.result, sig.vars[j], sigResult(sig), pe)) @constCast(c).casts = true;
        }
    }

    /// The result's storage can be parameter `j`'s. A result with no storage
    /// to hold it lets it escape (research report 150).
    fn selfToSelf(m: *Mod, res: []std.ArrayList(Src), sig: Sig, c: *const Contract.Contract, j: u32) Allocator.Error!void {
        const pself = try m.selfLoc(sig.params[j]);
        const rself = try m.selfLoc(sig.result);
        const res_es = m.loc.layoutEntries(c.layouts[c.arity]);
        for (m.loc.layoutEntries(c.layouts[j]), 0..) |pe, e| if (pe.loc == pself) {
            var placed = false;
            for (res_es, 0..) |re, ri| if (re.loc == rself) {
                placed = true;
                try res[ri].append(m.gpa, .{ .kind = .param, .a = @intCast(j), .e = @intCast(e) });
            };
            if (!placed) @constCast(c.flags)[c.off[j] + e] |= Contract.flag_e;
        };
    }

    /// The words of a function parameter: `taken` hands it the elements of
    /// parameter 0, `stored` puts its answer among the result's elements,
    /// `returned` makes its answer the result.
    /// Whether parameter `j` of worded declaration `di` is the work of one
    /// of core's rows that start a fiber (`Fn.forks`): it only starts the
    /// function in a new fiber, unmasked, of the scheduler it runs under,
    /// whose stop stops it (kernel §13 item 12, *A defect*, (d)). Named
    /// directly.
    fn forksParam(m: *Mod, di: u32, j: u32) bool {
        const mod = m.in.module;
        if (!m.in.isCore(mod) or mod >= m.names.module_names.len) return false;
        if (!std.mem.eql(u8, m.names.module_names[mod], "Task")) return false;
        const name = m.names.declName(mod, di);
        // Not `spawnIn`: its scope can be a root listed under another
        // scheduler, by the first fiber started in it, which no stop of
        // this fiber's scheduler reaches (#2613).
        const rows = [_]struct { []const u8, u32 }{ .{ "spawn", 0 }, .{ "spawnDetached", 0 } };
        for (rows) |r| if (std.mem.eql(u8, name, r[0])) return j == r[1];
        return false;
    }

    fn wordedFn(m: *Mod, sig: Sig, c: *const Contract.Contract, j: u32, w: u32, iterates: bool, borrow: bool, res: []std.ArrayList(Src)) Allocator.Error!?*const Contract.Fn {
        const ft = m.fnType(sig.vars[j].toOptional()) orelse return null;
        const pvars = m.in.store.vars(ft.params);
        const arity: u32 = @intCast(pvars.len);
        const layouts = try m.arena.alloc(u32, arity + 1);
        const off = try m.arena.alloc(u32, arity + 1);
        var total: u32 = 0;
        for (pvars, 0..) |pv, k| {
            layouts[k] = try m.loc.layoutOf(try m.placeOf(pv.toOptional()));
            off[k] = total;
            total += @intCast(m.loc.layouts.items[layouts[k]].len);
        }
        off[arity] = total;
        const rplace = try m.placeOf(ft.result.toOptional());
        layouts[arity] = try m.loc.layoutOf(rplace);
        const supply = try m.arena.alloc([]const Src, total);
        const free = try m.arena.alloc(bool, total);
        const taken = has(w, .taken);
        @memset(free, taken);
        // What the words do not say the row hands the function, the
        // pessimistic row does: every cell of every parameter, not `free`
        // (kernel §6.10). `taken` names the elements below.
        // `iterates` (kernel §6 rule 10, *What a function is handed*): what
        // parameter 0 holds, and `outside`, and nothing of another
        // parameter, the function itself among them.
        var every: std.ArrayList(Src) = .empty;
        defer every.deinit(m.gpa);
        for (0..c.arity) |pj| {
            if (iterates and pj != 0) continue;
            for (0..m.loc.layoutEntries(c.layouts[pj]).len) |pe| try every.append(m.gpa, .{ .kind = .param, .a = @intCast(pj), .e = @intCast(pe) });
        }
        if (iterates) try every.append(m.gpa, Src.outside);
        @memset(supply, try Contract.normal(m.arena, every.items));
        if (taken and arity > 0 and sig.params.len > 0) {
            // The function is handed one element of parameter 0, taken out of the list.
            if (try m.loc.proj(sig.params[0], Step.elem)) |pr| {
                const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
                for (m.loc.layoutEntries(layouts[0]), 0..) |fe, e| {
                    var srcs: std.ArrayList(Src) = .empty;
                    defer srcs.deinit(m.gpa);
                    for (child, 0..) |ce, k| if (ce.loc == fe.loc and pr.up[k] != none) try srcs.append(m.gpa, .{ .kind = .param, .a = 0, .e = @intCast(pr.up[k]) });
                    if (srcs.items.len != 0) supply[off[0] + e] = try Contract.normal(m.arena, srcs.items);
                    for (srcs.items) |s| @constCast(c.flags)[c.off[0] + s.e] |= Contract.flag_s;
                }
            }
        }
        // A cell's `update` and `modify` hand the function the contents of
        // parameter 0, `free`: the row reads them no more, and keeps what
        // the function answers in their place (kernel §13).
        const cell_cb = has(w, .cellupdate) or has(w, .cellmodify);
        if (cell_cb and arity > 0 and sig.params.len > 0) if (try m.contentsOf(sig.params[0])) |pr| {
            const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
            for (m.loc.layoutEntries(layouts[0]), 0..) |fe, e| {
                var srcs: std.ArrayList(Src) = .empty;
                defer srcs.deinit(m.gpa);
                try m.placeFrom(&srcs, child, pr.up, fe, .param, 0);
                supply[off[0] + e] = try Contract.normal(m.arena, srcs.items);
                free[off[0] + e] = true;
                for (srcs.items) |s| @constCast(c.flags)[c.off[0] + s.e] |= Contract.flag_s | Contract.flag_r;
            }
        };
        // `with` lends the function the contents of parameter 0, not `free`:
        // it reads them, and what its answer holds of them the call answers
        // (kernel §13 item 14, rule (B), which `Fn.borrow` asks of it).
        if (borrow and arity > 0 and sig.params.len > 0) if (try m.contentsOf(sig.params[0])) |pr| {
            const child = m.loc.layoutEntries(try m.loc.layoutOf(pr.child));
            for (m.loc.layoutEntries(layouts[0]), 0..) |fe, e| {
                var srcs: std.ArrayList(Src) = .empty;
                defer srcs.deinit(m.gpa);
                try m.placeFrom(&srcs, child, pr.up, fe, .param, 0);
                supply[off[0] + e] = try Contract.normal(m.arena, srcs.items);
                for (srcs.items) |s| @constCast(c.flags)[c.off[0] + s.e] |= Contract.flag_r | Contract.flag_a;
            }
        };
        // What the row hands the function at a location of another type
        // than the parameter location it comes from (a cast: `feed :
        // borrowed a, once returned (b → c) → c`, JavaScript `f([a])`) is
        // below the function parameter's place, where the caller's function
        // reads its own type and can cast it back: it escapes (research
        // report 151's review).
        for (0..arity) |k| for (m.loc.layoutEntries(layouts[k]), 0..) |fe, e| {
            const ft_k = try m.typeAt(pvars[k], fe.loc);
            for (supply[off[k] + e]) |s| {
                if (s.kind != .param or s.a >= c.arity) continue;
                const pe = m.loc.layoutEntries(c.layouts[s.a])[s.e];
                // A location of no type variable (a list handed where the words
                // do not say what is handed) is the pessimistic supply, no cast.
                if ((pe.kind != .@"var" and pe.kind != .@"opaque") or !fe.kind.wide()) continue;
                if (!try m.typesOne(try m.typeAt(sig.vars[s.a], pe.loc), ft_k)) @constCast(c.flags)[c.off[s.a] + s.e] |= Contract.flag_e;
            }
        };
        // Its answer.
        const ans = m.loc.layoutEntries(layouts[arity]);
        const res_es = m.loc.layoutEntries(c.layouts[c.arity]);
        const relem = try m.loc.proj(sig.result, Step.elem);
        // An answer location that a word puts in the result where no location
        // of the result holds it (`once returned (⊤ → a) → Int`) is placed
        // nowhere: it escapes, as an answer that no word places does
        // (research report 150).
        var unplaced = false;
        for (ans, 0..) |ae, e| {
            const src: Src = .{ .kind = .answer, .a = @intCast(j), .e = @intCast(e) };
            if (has(w, .returned)) {
                var found = false;
                for (res_es, 0..) |re, ri| if (m.holdsAt(ae, re)) {
                    if (re.loc == ae.loc) found = true;
                    try res[ri].append(m.gpa, src);
                };
                if (!found) for (res) |*r| try r.append(m.gpa, src);
                if (!try m.placedSafely(sig.result, res_es, ae)) unplaced = true;
                // A cast answer is below the result, where no reader names it:
                // every cell it holds escapes (research report 151's review).
                if (try m.castsAt(rplace, sig.result, ft.result, sigResult(sig), ae)) {
                    @constCast(c).casts = true;
                    unplaced = true;
                }
            }
            // A cell's function stores its answer in the cell, not in the
            // result: `cellRow` renews the contents with it.
            if (has(w, .stored) and !cell_cb) {
                const elem_typed = try m.typesOne(ft.result, m.elemType(sigResult(sig)));
                if (!try m.intoElems(res, sig.result, relem, ae, src, elem_typed)) unplaced = true;
                if (relem) |pr| {
                    if (try m.castsAt(rplace, pr.child, ft.result, m.elemType(sigResult(sig)), ae)) {
                        @constCast(c).casts = true;
                        unplaced = true;
                    }
                } else if (ae.kind.wide()) {
                    @constCast(c).casts = true;
                    unplaced = true;
                }
            }
            if (has(w, .aliased)) {
                for (res) |*r| try r.append(m.gpa, src);
                if (!try m.placedAnywhere(sig.result, res_es)) unplaced = true;
                if (try m.aliasedCasts(ft.result, ae.loc, sigResult(sig), res_es)) {
                    @constCast(c).casts = true;
                    unplaced = true;
                }
            }
        }
        const fnc = try m.arena.create(Contract.Fn);
        fnc.* = .{
            .arity = arity,
            .layouts = layouts,
            .off = off,
            .supply = supply,
            .free = free,
            .called = true,
            // A cell's callback runs once, now; the cell keeps what it answers.
            .lost = !(taken or has(w, .once) or has(w, .many) or has(w, .cellupdate) or has(w, .cellmodify)),
            // An answer that holds a cell and that no word puts in the
            // result goes where no word says: it escapes (kernel §6.10; research
            // report 148). No row of `core/` or a platform has one.
            .ans_escapes = unplaced or (ans.len != 0 and !has(w, .returned) and !has(w, .stored) and !has(w, .aliased)),
            .once = has(w, .cellupdate) or has(w, .cellmodify),
            .runs_once = has(w, .once) or has(w, .cellupdate) or has(w, .cellmodify),
            .borrow = borrow,
            .pair_apart = has(w, .cellmodify),
        };
        return fnc;
    }

    // ---- one declaration --------------------------------------------------------------

    /// Walk declaration `di` to its contract, or null: it has no body, no
    /// signature, or its walk gave up (kernel §3.3; then its lines are all
    /// refused, and `limits` says so).
    fn walkDecl(m: *Mod, di: u32) Allocator.Error!?*const Contract.Contract {
        const d = m.bir.decls[di];
        const body = d.body.unwrap() orelse return null;
        // A declaration of the module passed its budget, or a type the
        // layout limit: the module authorises no write, so no other is
        // walked (kernel §8). Each publishes nothing, and an importer reads
        // it as unknown code.
        if (m.stopped()) {
            m.failed_decl[di] = true;
            m.incomplete[di] = true;
            return null;
        }
        // One budget for the declaration, whatever the number of its walks
        // (kernel §8): the rounds of its group count against it together.
        m.beginDecl(di);
        const mark = m.lines.items.len;
        @memset(m.lframe[d.locals_start..d.locals_end], 0);
        @memset(m.lv[d.locals_start..d.locals_end], Frame.v_unbound);
        @memset(m.lbinder[d.locals_start..d.locals_end], 0);
        var f = try Frame.init(m, null, di, false, none);
        const params = m.bir.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Inst.Index);
        // A worded body's own facts, where its words are checked (kernel §6
        // rule 10, *What a worded body that reaches JavaScript does itself*).
        // A walked body's too, where a worded body of the module names it:
        // that body reads its own part (`Frame.jsSite`, `ownDecls`).
        f.own_track = m.own_module and params.len != 0 and di < m.own_decls.len and m.own_decls[di];
        const sig = try m.sigOf(di);
        f.own_params = @intCast(params.len);
        for (params, 0..) |p, k| {
            const place = if (sig) |s| (if (k < s.params.len) s.params[k] else m.var_place) else m.var_place;
            const ty: Var.Optional = if (sig) |s| (if (k < s.vars.len) s.vars[k].toOptional() else .none) else .none;
            try f.addParam(place, p.int(), ty);
        }
        const result_place = if (sig) |s| (if (params.len == s.params.len) s.result else try m.placeOfInst(body.int())) else try m.placeOfInst(body.int());
        f.answer_place = result_place;
        try f.walkBody(body.int());
        // Past the budget no walk goes on (kernel §8): `finish` is not run,
        // and the declaration gives up below.
        const c = if (m.steps_over) undefined else try f.finish(result_place);
        // A walked body whose own part is all of its walk has none to read
        // (`declOwn`). A walk of one arm or one answer (`armWalks`) is no
        // walk of the whole body, and keeps none.
        const whole = m.only_arm[0] == none and m.only_ans == Contract.arm_any;
        if (f.own_track and whole and !m.steps_over and di < m.own_walks.len) m.own_walks[di] = if (f.own_contract) |oc| (if (m.bir.ownSlotsV2(d).len != 0 or oc != c) oc else null) else null;
        f.heldEnd();
        m.endDecl(di);
        if (m.steps_over) {
            // A walk past its steps (kernel §8): the declaration gives up, loudly.
            m.module_over = true;
            m.gaveUp(mark);
            try m.declLimit(di, try m.budgetLine(di, ""));
            m.failed_decl[di] = true;
            m.incomplete[di] = true;
            return null;
        }
        if (f.failed) {
            m.gaveUp(mark);
            try m.declLimit(di, try std.fmt.allocPrint(m.arena, "limit {s}: the walk gave up", .{m.names.declName(m.in.module, di)}));
            m.failed_decl[di] = true;
            m.incomplete[di] = true;
            return null;
        }
        if (params.len == 0) {
            // A function value declared with no parameter: a call of it runs the lambda its body is.
            if (m.tags[body.int()] == .lambda) return m.code_contract[body.int()];
            // A constant: its contract says which locations it holds a cell at.
            return c;
        }
        return c;
    }

    /// Add `x` to the read instructions that `rep` stands for, once
    /// (`eager_alias`, pairs of the two).
    pub fn eagerAlias(m: *Mod, rep: u32, x: u32) Allocator.Error!void {
        if (x == rep) return;
        for (m.eager_alias.items) |p| if (p[0] == rep and p[1] == x) return;
        try m.eager_alias.append(m.gpa, .{ rep, x });
    }

    /// The read instructions `rep` stands for: itself, and those that
    /// `eagerAlias` added, in `gpa`.
    pub fn eagerAliases(m: *const Mod, gpa: Allocator, rep: u32) Allocator.Error![]const u32 {
        var out: std.ArrayList(u32) = .empty;
        try out.append(gpa, rep);
        for (m.eager_alias.items) |p| if (p[0] == rep) try out.append(gpa, p[1]);
        return out.items;
    }

    /// A row of a captured field path read where its closure is made
    /// (`Result.eager`), once: the rounds of a group walk a body again.
    pub fn addEagerRow(m: *Mod, r: OwnHoists.Read) Allocator.Error!void {
        for (m.eager_rows.items) |o| if (o.decl == r.decl and o.inst == r.inst and o.capture == r.capture) {
            // One read has one place where the lowering reads it.
            if (std.debug.runtime_safety) std.debug.assert(o.placement == r.placement and o.phase == r.phase);
            return;
        };
        try m.eager_rows.append(m.gpa, r);
    }

    /// A walk that gave up, or passed its steps, accepts nothing (kernel
    /// §3.3, §8): each line it made since `mark` that is accepted is
    /// refused at the limit. A line of a code whose own walk ended well, or
    /// one judged before a later step passed the budget, is the walk's too.
    fn gaveUp(m: *Mod, mark: usize) void {
        for (m.lines.items[mark..]) |*l| if (!l.refused) {
            l.refused = true;
            l.cause = .limit;
            l.detail = "the walk of this declaration gave up";
            l.hoists = &.{};
        };
    }

    /// Walk the `via` conversions of schema declaration `di` (kernel
    /// §6.14). The compiled workers of the schema (`S.print`, `S.parse`,
    /// …) and its `S.schema` value hold each conversion for as long as the
    /// program runs, and call its functions with values that the program
    /// may still hold. No walk of the program follows those calls, so each
    /// conversion is a value in the default location: each function in it
    /// goes to the `top` use, where one that writes its parameter is
    /// refused, and each cell it holds escapes. The declaration has no
    /// contract; a walk that gives up or passes its steps is a limit line.
    fn walkSchema(m: *Mod, di: u32) Allocator.Error!void {
        const d = m.bir.decls[di];
        var any = false;
        for (d.inst_start.int()..d.inst_end.int()) |i| if (m.tags[i] == .schema_via) {
            any = true;
        };
        if (!any) return;
        if (m.stopped()) {
            m.incomplete[di] = true;
            return;
        }
        @memset(m.lframe[d.locals_start..d.locals_end], 0);
        @memset(m.lv[d.locals_start..d.locals_end], Frame.v_unbound);
        @memset(m.lbinder[d.locals_start..d.locals_end], 0);
        var f = try Frame.init(m, null, di, false, none);
        m.beginDecl(di);
        const mark = m.lines.items.len;
        for (d.inst_start.int()..d.inst_end.int()) |i| if (m.tags[i] == .schema_via) {
            if (m.steps_over) break;
            try f.walkHeld(m.datas[i].lhs);
        };
        if (!m.steps_over) _ = try f.finish(m.var_place);
        f.heldEnd();
        m.endDecl(di);
        if (m.steps_over or f.failed) m.incomplete[di] = true;
        if (m.steps_over or f.failed) m.gaveUp(mark);
        if (m.steps_over) m.module_over = true;
        if (m.steps_over) {
            try m.declLimit(di, try m.budgetLine(di, ""));
        } else if (f.failed) {
            try m.declLimit(di, try std.fmt.allocPrint(m.arena, "limit {s}: the walk gave up", .{m.names.declName(m.in.module, di)}));
        }
    }

    /// A `--library` build: host JavaScript can call each function that the
    /// module exports, at any time, with values that it still holds (kernel
    /// §6.14; `Reach.collectRoots` roots the same names). Each is a function
    /// in the default location (rule 8): one that writes its parameter is
    /// refused. A constant that holds a function put it there where it was
    /// made, and its walk sent it to the `top` use already.
    /// Whether `walkExports` walks a declaration: a function exported, or
    /// the entry declaration.
    fn hasFunctionExport(m: *Mod) Allocator.Error!bool {
        for (m.bir.decls, 0..) |d, i| {
            if (d.kind != .value or d.body == .none) continue;
            const exported = for (m.bir.interface) |index| {
                if (index.int() == i) break true;
            } else m.bir.symbol(d.name) == InternPool.WellKnown.main.symbol();
            if (exported and try m.isFunction(.{ m.in.module, @intCast(i) })) return true;
        }
        return false;
    }

    fn walkExports(m: *Mod) Allocator.Error!void {
        var dis: std.ArrayList(u32) = .empty;
        defer dis.deinit(m.gpa);
        for (m.bir.interface) |index| try dis.append(m.gpa, index.int());
        // The entry declaration is exported too.
        for (m.bir.decls, 0..) |d, i| {
            if (d.kind == .value and d.body != .none and m.bir.symbol(d.name) == InternPool.WellKnown.main.symbol()) try dis.append(m.gpa, @intCast(i));
        }
        for (dis.items) |di| {
            const d = m.bir.decls[di];
            if (d.kind != .value) continue;
            const body = d.body.unwrap() orelse continue;
            if (!try m.isFunction(.{ m.in.module, di })) continue;
            if (m.stopped()) return;
            var f = try Frame.init(m, null, di, false, none);
            m.beginDecl(di);
            const mark = m.lines.items.len;
            try f.walkExported(.{ m.in.module, di }, body.int());
            if (!m.steps_over) _ = try f.finish(m.var_place);
            f.heldEnd();
            m.endDecl(di);
            if (m.steps_over or f.failed) m.gaveUp(mark);
            if (m.steps_over) {
                m.module_over = true;
                try m.declLimit(di, try m.budgetLine(di, " of the export"));
            } else if (f.failed) try m.declLimit(di, try std.fmt.allocPrint(m.arena, "limit {s}: the walk of the export gave up", .{m.names.declName(m.in.module, di)}));
            _ = m.walk_arena.reset(.retain_capacity);
        }
    }

    fn nameLess(m: *const Mod, a: u32, b: u32) bool {
        return std.mem.order(u8, m.names.declName(m.in.module, a), m.names.declName(m.in.module, b)) == .lt;
    }

    /// The order in which each round of a recursive group walks its
    /// members (kernel §6 rule 9): callees first. A depth-first walk of the
    /// group's own calls, started at each member in the order of their
    /// names, puts each member after the members it calls, the calls of a
    /// body in the order they are written. It reads the names and the
    /// bodies alone, never where a declaration stands in the module, so
    /// the rounds, and whether the group settles within its limit, are the
    /// same in any order of the declarations. Research report 141: a ring
    /// of 40 functions walked in the module's order settled in a few rounds
    /// with the callees written first, and did not settle in 64 with the
    /// callers first, since a contract then moved one member each round.
    fn groupOrder(m: *Mod, members: []u32) Allocator.Error!void {
        std.mem.sort(u32, members, @as(*const Mod, m), nameLess);
        const n = members.len;
        // `group_pos`, a column by declaration: each member's position, and
        // `none` again for each when the order is made.
        const pos = m.group_pos;
        for (members, 0..) |di, k| pos[di] = @intCast(k);
        defer for (members) |di| {
            pos[di] = none;
        };
        // Each member's callees in the group, by position in `members`, in
        // the order the body writes them, each once.
        var edges: std.ArrayList(u32) = .empty;
        defer edges.deinit(m.gpa);
        const starts = try m.gpa.alloc(u32, n + 1);
        defer m.gpa.free(starts);
        const seen = try m.gpa.alloc(u32, n);
        defer m.gpa.free(seen);
        @memset(seen, none);
        for (members, 0..) |di, k| {
            starts[k] = @intCast(edges.items.len);
            const d = m.bir.decls[di];
            for (d.inst_start.int()..d.inst_end.int()) |i| {
                const target: ?[2]u32 = switch (m.tags[i]) {
                    .top => .{ m.in.module, m.datas[i].lhs },
                    .method_call => m.methodTarget(@intCast(i)),
                    // No other instruction names a declaration of this module.
                    .local, .ctor, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .ext_value, .ext_ctor, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .int, .float, .char, .string, .chunk, .interp, .unit, .tuple, .list, .record, .record_update, .field_access, .tuple_index, .call, .type_dispatch, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => null,
                };
                const t = target orelse continue;
                if (t[0] != m.in.module) continue;
                if (t[1] >= pos.len or pos[t[1]] == none) continue;
                const to = pos[t[1]];
                if (seen[to] == k) continue;
                seen[to] = @intCast(k);
                try edges.append(m.gpa, to);
            }
        }
        starts[n] = @intCast(edges.items.len);
        // Postorder, with an explicit stack of (member, next edge).
        const order = try m.gpa.alloc(u32, n);
        defer m.gpa.free(order);
        var done: u32 = 0;
        const visited = try m.gpa.alloc(bool, n);
        defer m.gpa.free(visited);
        @memset(visited, false);
        var stack: std.ArrayList([2]u32) = .empty;
        defer stack.deinit(m.gpa);
        for (0..n) |root| {
            if (visited[root]) continue;
            visited[root] = true;
            try stack.append(m.gpa, .{ @intCast(root), starts[root] });
            while (stack.items.len != 0) {
                const top = &stack.items[stack.items.len - 1];
                if (top[1] < starts[top[0] + 1]) {
                    const to = edges.items[top[1]];
                    top[1] += 1;
                    if (!visited[to]) {
                        visited[to] = true;
                        try stack.append(m.gpa, .{ to, starts[to] });
                    }
                    continue;
                }
                order[done] = members[top[0]];
                done += 1;
                _ = stack.pop();
            }
        }
        std.debug.assert(done == n);
        @memcpy(members, order);
    }

    fn solveGroup(m: *Mod, members: []const u32, recursive: bool) Allocator.Error!void {
        // A declaration alone in its group, whose body is a `case` on a
        // parameter: the contract of each arm first (kernel §6 rule 7, *A
        // callee's arms*), then the walk of the body as before.
        const arm_walks: ?[]const ?*const Contract.Contract = if (!recursive and members.len == 1) try m.armWalks(members[0]) else null;
        // Else, one whose answer is a `Result` or a `Maybe`: the contract of
        // the runs that answer each constructor (*A callee's answers*).
        const ans_walks: ?[]const ?*const Contract.Contract = if (!recursive and members.len == 1 and m.armCase(members[0]) == null) try m.ansWalks(members[0]) else null;
        for (members) |di| {
            m.state[di] = .working;
            m.contracts[di] = if (recursive) try m.bottom(di) else null;
            m.contractChanged(di);
            if (m.contracts[di]) |c| try m.drafts.put(m.gpa, @intFromPtr(c), {});
        }
        defer m.drafts.clearRetainingCapacity();
        const mark = m.lines.items.len;
        const lmark = m.limits.items.len;
        var rounds: u32 = 0;
        while (true) : (rounds += 1) {
            var changed = false;
            var over = false;
            m.lines.shrinkRetainingCapacity(mark);
            m.limits.shrinkRetainingCapacity(lmark);
            for (members) |di| m.failed_decl[di] = false;
            for (members) |di| {
                const got = try m.walkDecl(di);
                if (m.steps_over) over = true;
                _ = m.walk_arena.reset(.retain_capacity);
                const old = m.contracts[di];
                // A walk that gave up has no contract, whatever the rounds
                // before found: a callee with no contract is unknown code.
                // Two rounds at one arity and other layouts have no join
                // (`Contract.join`): the member gives up, as a walk that gave
                // up does, and so does the group below (#2979).
                const joined: ?*const Contract.Contract = if (got) |g| (if (old) |o| try Contract.join(m.arena, o, g) else g) else null;
                if (got != null and joined == null) {
                    over = true;
                    m.failed_decl[di] = true;
                    try m.declLimit(di, try std.fmt.allocPrint(m.arena, "limit {s}: two rounds of its walk had other layouts", .{m.names.declName(m.in.module, di)}));
                }
                const next = joined;
                if ((old == null) != (next == null) or (old != null and !Contract.eql(old.?, next.?))) changed = true;
                m.contracts[di] = next;
                m.contractChanged(di);
                if (recursive) if (next) |c| try m.drafts.put(m.gpa, @intFromPtr(c), {});
            }
            if (!recursive or !changed) break;
            if (over) {
                // A member passed its steps in this round (kernel §8): its
                // walk gave up and its limit line is made. The rounds stop;
                // a contract of a round before the fixed point says less
                // than the group does, so no member publishes one, and the
                // round accepts nothing (kernel §3.3).
                m.gaveUp(mark);
                for (members) |di| {
                    m.contracts[di] = null;
                    m.failed_decl[di] = true;
                    m.contractChanged(di);
                }
                break;
            }
            if (rounds > 64) {
                // The line names the member first by name: the walk's
                // order is the call graph's, and neither depends on the
                // order of the declarations.
                var first = members[0];
                for (members[1..]) |di| if (m.nameLess(di, first)) {
                    first = di;
                };
                const text = if (members.len == 1) try std.fmt.allocPrint(m.arena, "limit {s}: the group did not settle", .{m.names.declName(m.in.module, first)}) else try std.fmt.allocPrint(m.arena, "limit {s}: the group of {d} declarations did not settle", .{ m.names.declName(m.in.module, first), members.len });
                m.gaveUp(mark);
                try m.declLimit(first, text);
                // A contract of a round that is not the last says less than the
                // group does: no member publishes one (kernel §8). An importer
                // reads each as unknown code; a limit line of a module that is
                // not the app's is no error, so the importer would read it.
                for (members) |di| {
                    m.contracts[di] = null;
                    m.failed_decl[di] = true;
                    m.contractChanged(di);
                }
                break;
            }
        }
        if (arm_walks) |aw| try m.publishArms(members[0], aw);
        if (ans_walks) |aw| try m.publishAnswers(members[0], aw);
        for (members) |di| m.state[di] = .done;
    }

    /// The most arms a body's `case` has where its arms are published
    /// (kernel §6 rule 7, *A callee's arms*).
    const arms_max = 4;

    /// The parameter, and the `case` and its arms, of a body that is a
    /// `case` on a parameter whose arms each match every value of one
    /// constructor (not a record alias's; each argument a variable or `_`)
    /// or, the last alone, any value (kernel §6 rule 7, *A callee's arms*).
    /// Null for any other body.
    fn armCase(m: *Mod, di: u32) ?struct { param: u16, case: u32, branches: []const Inst.Index } {
        const d = m.bir.decls[di];
        const body = (d.body.unwrap() orelse return null).int();
        if (m.tags[body] != .case) return null;
        if (di < m.has_markup.len and m.has_markup[di]) return null;
        const params = m.bir.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Inst.Index);
        if (params.len == 0) return null;
        const scrut = m.datas[body].lhs;
        if (m.tags[scrut] != .local) return null;
        const pj = for (params, 0..) |p, k| {
            if (m.tags[p.int()] == .pat_var and m.datas[p.int()].lhs == m.datas[scrut].lhs) break k;
        } else return null;
        const branches = m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[body].rhs)), Inst.Index);
        if (branches.len < 2 or branches.len > arms_max) return null;
        for (branches, 0..) |br, k| {
            const pat = m.datas[br.int()].lhs;
            switch (m.tags[pat]) {
                .pat_ctor => {
                    if (m.isRecordAliasCtor(m.datas[pat].lhs)) return null;
                    const info = m.ctorInfo(m.datas[pat].lhs) orelse return null;
                    if (info.ordinal >= Contract.arm_any) return null;
                    // Every value of the constructor, whatever its arguments:
                    // each argument's pattern binds or ignores it. A pattern
                    // that can fail there (`Just (Just x)`, a literal) leaves
                    // values of the constructor to a later arm.
                    for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[pat].rhs)), Inst.Index)) |a| switch (m.tags[a.int()]) {
                        .pat_var, .pat_wild => {},
                        else => return null,
                    };
                },
                .pat_wild, .pat_var => if (k + 1 != branches.len) return null,
                else => return null,
            }
        }
        return .{ .param = @intCast(pj), .case = body, .branches = branches };
    }

    /// The ordinal of the constructor that `inst` is made with, where it is
    /// a constructor applied or one of no argument (not a record alias's),
    /// or `arm_any`. An argument that holds a `?` of the declaration can
    /// leave it with the failure instead (kernel §6 rule 7, *The argument*,
    /// amended 2026-12-12): `arm_any`.
    fn madeCtor(m: *Mod, inst: u32) Allocator.Error!u16 {
        if (try m.returnsEarly(inst)) return Contract.arm_any;
        const ref = switch (m.tags[inst]) {
            .call => m.datas[inst].lhs,
            .ctor, .ext_ctor => inst,
            else => return Contract.arm_any,
        };
        switch (m.tags[ref]) {
            .ctor, .ext_ctor => {},
            else => return Contract.arm_any,
        }
        if (m.isRecordAliasCtor(ref)) return Contract.arm_any;
        const info = m.ctorInfo(ref) orelse return Contract.arm_any;
        if (info.ordinal >= Contract.arm_any) return Contract.arm_any;
        return @intCast(info.ordinal);
    }

    /// The ordinal of the constructor that every value pattern `pat`
    /// matches is made with: a constructor's pattern (not a record alias's),
    /// whatever its arguments' patterns are. Null for any other pattern.
    pub fn patCtor(m: *const Mod, pat: u32) ?u16 {
        if (m.tags[pat] != .pat_ctor) return null;
        const ref = m.datas[pat].lhs;
        if (m.isRecordAliasCtor(ref)) return null;
        const info = m.ctorInfo(ref) orelse return null;
        if (info.ordinal >= Contract.arm_any) return null;
        return @intCast(info.ordinal);
    }

    /// Whether the constructor's pattern `pat` matches every value of its
    /// constructor: each argument's pattern is a variable or `_`.
    pub fn ctorPatWhole(m: *const Mod, pat: u32) bool {
        for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[pat].rhs)), Inst.Index)) |a| switch (m.tags[a.int()]) {
            .pat_var, .pat_wild => {},
            else => return false,
        };
        return true;
    }

    /// Whether the expression at `inst` holds a `?` that leaves the
    /// declaration itself (a `try` with no target; one of a local function
    /// names it). The scan is of an arm that its walk counted (kernel §8).
    pub fn returnsEarly(m: *Mod, inst: u32) Allocator.Error!bool {
        var stack: std.ArrayList(Inst.Index) = .empty;
        defer stack.deinit(m.gpa);
        try stack.append(m.gpa, @fromBackingInt(inst));
        while (stack.pop()) |x| {
            if (m.tags[x.int()] == .@"try" and m.datas[x.int()].rhs == none) return true;
            try m.bir.operands(m.gpa, x, &stack);
        }
        return false;
    }

    /// What the module's walk keeps of a declaration that a walk of one arm
    /// must leave as it found it (`armWalks`).
    const ArmSave = struct { steps: u64, steps_over: bool, held_over: u64, held_new: u64, held_done: u64, module_units: u64, module_over: bool, loc_units: u64, decl_steps: u64, failed: bool, incomplete: bool, lines: usize, limits: usize, over_decl: ?u32 };

    fn armSave(m: *Mod, di: u32) ArmSave {
        return .{ .steps = m.steps, .steps_over = m.steps_over, .held_over = m.held_over, .held_new = m.held_new, .held_done = m.held_done, .module_units = m.module_units, .module_over = m.module_over, .loc_units = m.loc.units, .decl_steps = m.decl_steps[di], .failed = m.failed_decl[di], .incomplete = m.incomplete[di], .lines = m.lines.items.len, .limits = m.limits.items.len, .over_decl = m.over_decl };
    }

    fn armRestore(m: *Mod, di: u32, s: ArmSave) void {
        m.steps = s.steps;
        m.steps_over = s.steps_over;
        m.held_over = s.held_over;
        m.held_new = s.held_new;
        m.held_done = s.held_done;
        m.module_units = s.module_units;
        m.module_over = s.module_over;
        m.loc.units = s.loc_units;
        m.decl_steps[di] = s.decl_steps;
        m.failed_decl[di] = s.failed;
        m.incomplete[di] = s.incomplete;
        m.lines.shrinkRetainingCapacity(s.lines);
        m.limits.shrinkRetainingCapacity(s.limits);
        m.over_decl = s.over_decl;
    }

    /// Kernel §6 rule 7, *A callee's arms*: the contract of a walk of each
    /// arm of declaration `di`'s body, made before the walk of the whole
    /// body, each on the budget the whole body starts from, and leaving the
    /// module's counts, lines and limits as it found them (`armSave`). Null
    /// where the body has no such arms, or where a walk of an arm gave up.
    fn armWalks(m: *Mod, di: u32) Allocator.Error!?[]const ?*const Contract.Contract {
        if (m.stopped()) return null;
        const ac = m.armCase(di) orelse return null;
        const out = try m.arena.alloc(?*const Contract.Contract, ac.branches.len);
        const saved = m.armSave(di);
        defer {
            m.only_arm = .{ none, none };
            m.armRestore(di, saved);
            _ = m.walk_arena.reset(.retain_capacity);
            for (m.arm_codes.items) |x| {
                m.code_contract[x] = null;
                if (x < m.code_own.len) m.code_own[x] = null;
                m.code_caps[x] = &.{};
            }
            m.arm_codes.clearRetainingCapacity();
        }
        for (out, 0..) |*o, k| {
            m.only_arm = .{ ac.case, @intCast(k) };
            m.state[di] = .working;
            const got = try m.walkDecl(di);
            const over = m.steps_over or m.module_over or m.stopped();
            _ = m.walk_arena.reset(.retain_capacity);
            m.armRestore(di, saved);
            if (got == null or over) return null;
            o.* = got;
        }
        return out;
    }

    /// Kernel §6 rule 7, *A callee's arms*: the contract of declaration
    /// `di` with the arms that `armWalks` made, where its walk ended well
    /// and an arm says less than the whole body or the arms answer
    /// constructors that tell them apart.
    fn publishArms(m: *Mod, di: u32, walks: []const ?*const Contract.Contract) Allocator.Error!void {
        const c = m.contracts[di] orelse return;
        if (m.failed_decl[di] or m.incomplete[di]) return;
        const ac = m.armCase(di) orelse return;
        if (walks.len != ac.branches.len) return;
        const arms = try m.arena.alloc(Contract.Made, walks.len);
        const sel = try m.arena.alloc(u16, walks.len);
        const ans = try m.arena.alloc(u16, walks.len);
        var differs = false;
        var tells = true;
        for (walks, ac.branches, 0..) |w, br, k| {
            const a = w orelse return;
            if (a.arity != c.arity or !std.mem.eql(u32, a.layouts, c.layouts)) return;
            arms[k] = .{ .contract = a, .inst = none, .decl = .{ none, none }, .own_params = c.arity, .caps = &.{} };
            const pat = m.datas[br.int()].lhs;
            sel[k] = if (m.tags[pat] == .pat_ctor) @intCast(m.ctorInfo(m.datas[pat].lhs).?.ordinal) else Contract.arm_any;
            ans[k] = try m.madeCtor(m.datas[br.int()].rhs);
            if (!Contract.eql(a, c)) differs = true;
            if (ans[k] == Contract.arm_any) tells = false;
            for (ans[0..k]) |b| if (b == ans[k]) {
                tells = false;
            };
        }
        if (!differs and !tells) return;
        const out = try m.arena.create(Contract.Contract);
        out.* = c.*;
        out.arms = arms;
        out.arm_sel = sel;
        out.arm_ans = ans;
        out.arm_param = ac.param;
        m.contracts[di] = out;
        m.contractChanged(di);
    }

    /// The bit of each constructor of a `Result` or a `Maybe` (`ansMask`).
    const ans_all: u8 = 0b11;
    /// The failure's: `Err` and `Nothing` are each the second constructor
    /// of its type (language.md §6.6).
    const ans_fail: u8 = 0b10;
    /// The bit of an instruction whose `ans_can` is set.
    const ans_mark: u8 = 0x80;

    /// The constructors a run through tail instruction `inst` can answer
    /// (`ans_can`), or null for an instruction of no tail.
    pub fn ansGet(m: *const Mod, inst: u32) ?u8 {
        const x = m.ans_can[inst];
        return if (x == 0) null else x & ans_all;
    }

    fn ansClear(m: *Mod) void {
        for (m.ans_set.items) |x| m.ans_can[x] = 0;
        m.ans_set.clearRetainingCapacity();
    }

    /// Kernel §6 rule 7, *A callee's answers*: the constructors that a run
    /// through the tail expression `inst` of a body that answers a `Result`
    /// or a `Maybe` can answer, as bits (`ans_all`). A `?` of the
    /// declaration in it can answer the failure; a `let` answers what its
    /// answer does, a `case` what its arms do; a constructor applied, or
    /// one of no argument, answers that constructor; any other expression
    /// any. Each tail instruction's bits are kept in `ans_can`. Each
    /// instruction of the body is scanned once (kernel §8).
    fn ansMask(m: *Mod, inst: u32) Allocator.Error!u8 {
        var mask: u8 = 0;
        switch (m.tags[inst]) {
            .let => {
                for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[inst].lhs)), Inst.Index)) |b| {
                    if (try m.returnsEarly(b.int())) mask |= ans_fail;
                }
                mask |= try m.ansMask(m.datas[inst].rhs);
            },
            .case => {
                if (try m.returnsEarly(m.datas[inst].lhs)) mask |= ans_fail;
                for (m.bir.extraSlice(m.bir.subRange(@fromBackingInt(m.datas[inst].rhs)), Inst.Index)) |br| mask |= try m.ansMask(m.datas[br.int()].rhs);
            },
            else => {
                if (try m.returnsEarly(inst)) mask |= ans_fail;
                const k = try m.madeCtor(inst);
                mask |= if (k >= 2) ans_all else @as(u8, 1) << @intCast(k);
            },
        }
        if (m.ans_can[inst] == 0) try m.ans_set.append(m.gpa, inst);
        m.ans_can[inst] = mask | ans_mark;
        return mask;
    }

    /// Whether declaration `di` has answers to walk apart (kernel §6 rule 7,
    /// *A callee's answers*): a function with no markup that answers a
    /// `Result` or a `Maybe`, whose body can answer each constructor and
    /// has a tail expression that cannot answer one. Fills `ans_can`.
    fn ansCase(m: *Mod, di: u32) Allocator.Error!bool {
        const d = m.bir.decls[di];
        const body = (d.body.unwrap() orelse return false).int();
        if (di < m.has_markup.len and m.has_markup[di]) return false;
        const params = m.bir.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Inst.Index);
        if (params.len == 0) return false;
        const sig = (try m.sigOf(di)) orelse return false;
        if (sig.params.len != params.len) return false;
        const at = sig.result;
        if (m.places.kind(at) != .ctor) return false;
        const wk = m.in.types.well_known;
        if (m.places.head(at) != wk.result.int() and m.places.head(at) != wk.maybe.int()) return false;
        m.ansClear();
        if (try m.ansMask(body) != ans_all) return false;
        for (m.ans_set.items) |x| if (m.ans_can[x] & ans_all != ans_all) return true;
        return false;
    }

    /// Kernel §6 rule 7, *A callee's answers*: the contract of a walk of the
    /// runs of declaration `di` that answer each constructor of its answer,
    /// made as `armWalks` makes those of the arms, before the walk of the
    /// whole body and leaving the module as it found it. Null where the
    /// body has no such answers (`ansCase`), or where a walk gave up.
    fn ansWalks(m: *Mod, di: u32) Allocator.Error!?[]const ?*const Contract.Contract {
        if (m.stopped()) return null;
        if (!try m.ansCase(di)) return null;
        const out = try m.arena.alloc(?*const Contract.Contract, 2);
        const saved = m.armSave(di);
        defer {
            m.only_ans = Contract.arm_any;
            m.ansClear();
            m.armRestore(di, saved);
            _ = m.walk_arena.reset(.retain_capacity);
            for (m.arm_codes.items) |x| {
                m.code_contract[x] = null;
                if (x < m.code_own.len) m.code_own[x] = null;
                m.code_caps[x] = &.{};
            }
            m.arm_codes.clearRetainingCapacity();
        }
        for (out, 0..) |*o, k| {
            m.only_ans = @intCast(k);
            m.state[di] = .working;
            const got = try m.walkDecl(di);
            const over = m.steps_over or m.module_over or m.stopped();
            _ = m.walk_arena.reset(.retain_capacity);
            m.armRestore(di, saved);
            if (got == null or over) return null;
            o.* = got;
        }
        return out;
    }

    /// Kernel §6 rule 7, *A callee's answers*: the contract of declaration
    /// `di` with an arm for each constructor of its answer, the contract of
    /// the runs that answer it (`ansWalks`), where its walk ended well and
    /// one says less than the whole body. The arms match no parameter
    /// (`arm_param` is `arm_any`).
    fn publishAnswers(m: *Mod, di: u32, walks: []const ?*const Contract.Contract) Allocator.Error!void {
        const c = m.contracts[di] orelse return;
        if (m.failed_decl[di] or m.incomplete[di]) return;
        if (walks.len != 2) return;
        const arms = try m.arena.alloc(Contract.Made, 2);
        var differs = false;
        for (walks, 0..) |w, k| {
            const a = w orelse return;
            if (a.arity != c.arity or !std.mem.eql(u32, a.layouts, c.layouts)) return;
            arms[k] = .{ .contract = a, .inst = none, .decl = .{ none, none }, .own_params = c.arity, .caps = &.{} };
            if (lessDemand(a, c)) differs = true;
        }
        if (!differs) return;
        const out = try m.arena.create(Contract.Contract);
        out.* = c.*;
        out.arms = arms;
        out.arm_sel = try m.arena.dupe(u16, &.{ Contract.arm_any, Contract.arm_any });
        out.arm_ans = try m.arena.dupe(u16, &.{ 0, 1 });
        out.arm_param = Contract.arm_any;
        m.contracts[di] = out;
        m.contractChanged(di);
    }

    /// Whether arm `a` of a callee's answers asks less of some location than
    /// the walk of the whole body `c` does (kernel §6 rule 7, *A callee's
    /// answers*): a write, an escape, a hand to a function that can write it,
    /// an escape before a write, or a mark of a cell's handle. Arms that differ
    /// only in what they answer or read are not published: a caller applies
    /// each arm of a call, so arms cost it twice the work of one contract,
    /// and only an arm that asks less lets it accept a write it would refuse.
    fn lessDemand(a: *const Contract.Contract, c: *const Contract.Contract) bool {
        const demand = Contract.flag_w | Contract.flag_e | Contract.flag_s | Contract.flag_b | Contract.flag_m;
        if (a.flags.len != c.flags.len) return true;
        for (a.flags, c.flags) |x, y| if (y & demand & ~x != 0) return true;
        return false;
    }

    // ---- text -----------------------------------------------------------------------------

    fn refName(m: *const Mod, t: [2]u32) Allocator.Error![]const u8 {
        if (t[0] >= m.names.module_names.len) return "?";
        return std.fmt.allocPrint(m.arena, "{s}.{s}", .{ m.names.module_names[t[0]], m.names.declName(t[0], t[1]) });
    }

    fn localName(m: *const Mod, d: Bir.Decl, local: u32) []const u8 {
        const name = m.bir.locals[d.locals_start + local].name;
        return if (name == .none) "_" else m.symbolText(name);
    }

    fn opName(m: *Mod, f: *const Frame, inst: u32) Allocator.Error![]const u8 {
        if (inst == none) return "call";
        switch (m.tags[inst]) {
            .top, .ext_value => if (m.calleeOf(inst)) |t| return m.refName(t),
            .method_call => return if (m.methodTarget(inst)) |t| m.refName(t) else "<derived method>",
            .type_dispatch => return "<dispatched method>",
            .local => return m.localName(f.d, m.datas[inst].lhs),
            // No other instruction has a name the text can give.
            .ctor, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .ext_ctor, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .int, .float, .char, .string, .chunk, .interp, .unit, .tuple, .list, .record, .record_update, .field_access, .tuple_index, .call, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => {},
        }
        return "call";
    }

    fn baseText(m: *Mod, f: *const Frame, inst: u32) Allocator.Error![]const u8 {
        if (inst == none) return "<value>";
        const data = m.datas[inst];
        switch (m.tags[inst]) {
            .local => return m.localName(f.d, data.lhs),
            .list => return "<literal>",
            .lambda => return "<lambda>",
            .record, .record_update => return "<record>",
            .tuple => return "<tuple>",
            .top, .ext_value => if (m.calleeOf(inst)) |t| return m.refName(t),
            .field_access => return std.fmt.allocPrint(m.arena, "{s}.{s}", .{ try m.baseText(f, data.lhs), m.symbolText(@fromBackingInt(data.rhs)) }),
            .tuple_index => return std.fmt.allocPrint(m.arena, "{s}.{d}", .{ try m.baseText(f, data.lhs), data.rhs }),
            .call => {
                if (m.spreadOf(f.d, inst) != null) return "<construction>";
                if (m.isListAppend(inst)) return "<++>";
                switch (m.tags[data.lhs]) {
                    .ctor, .ext_ctor => return "<constructor …>",
                    .top, .ext_value => if (m.calleeOf(data.lhs)) |t| return std.fmt.allocPrint(m.arena, "<call {s}>", .{try m.refName(t)}),
                    // Any other callee has no name the text can give.
                    .local, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .int, .float, .char, .string, .chunk, .interp, .unit, .tuple, .list, .record, .record_update, .field_access, .tuple_index, .call, .method_call, .type_dispatch, .lambda, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => {},
                }
                return "<call>";
            },
            .method_call => if (m.methodTarget(inst)) |t| return std.fmt.allocPrint(m.arena, "<call {s}>", .{try m.refName(t)}),
            // No other instruction has a name the text can give.
            .ctor, .import_value, .import_ctor, .qualified, .qualified_ctor, .schema_type_ref, .schema_value_ref, .schema_ctor_ref, .ext_ctor, .schema_member_top, .ext_schema_member, .schema_ctor_top, .ext_schema_ctor, .type_var, .type_top, .type_import, .type_qualified, .ext_type, .schema_type_top, .ext_schema_type, .type_app, .type_fn, .type_unit, .type_tuple, .type_record, .type_record_ext, .schema_ref, .schema_app, .schema_paren, .schema_record, .schema_field, .schema_value, .schema_tagged, .schema_variant, .schema_as, .schema_via, .schema_optional, .schema_nullable, .schema_expr_ref, .schema_parameter, .schema_primitive, .schema_target_top, .ext_schema_target, .int, .float, .char, .string, .chunk, .interp, .unit, .type_dispatch, .let, .let_def, .let_pattern, .let_stmt, .case, .branch, .@"try", .markup, .pat_wild, .pat_var, .pat_ctor, .pat_int, .pat_char, .pat_string, .pat_unit, .pat_tuple, .pat_list, .pat_spread, .pat_record, .pat_as, .@"error" => {},
        }
        return "<expression>";
    }

    /// Location `loc` as the steps a diagnostic says (`TextStep`), outermost first.
    pub fn locSteps(m: *Mod, loc: u32) Allocator.Error![]const TextStep {
        if (loc == 0) return &.{};
        var labels: std.ArrayList(u64) = .empty;
        defer labels.deinit(m.gpa);
        try m.loc.labels(loc, &labels, m.gpa);
        const out = try m.arena.alloc(TextStep, labels.items.len);
        for (labels.items, out) |lw, *s| {
            const l: Loc.Label = @bitCast(lw);
            s.* = .{ .kind = l.kind, .name = switch (l.kind) {
                .field, .fslot => m.names.field(m.names.ctx, l.payload),
                .index => try std.fmt.allocPrint(m.arena, "{d}", .{l.payload}),
                .ctor_arg => m.names.ctor(m.names.ctx, l.head, l.payload >> 12),
                .member => m.names.type_name(m.names.ctx, l.head),
                .elem, .contents, .row, .env, .slot => "",
            } };
        }
        return out;
    }

    pub fn locText(m: *Mod, loc: u32) Allocator.Error![]const u8 {
        if (loc == 0) return "";
        var labels: std.ArrayList(u64) = .empty;
        defer labels.deinit(m.gpa);
        try m.loc.labels(loc, &labels, m.gpa);
        var out: std.Io.Writer.Allocating = .init(m.arena);
        for (labels.items) |lw| {
            const l: Loc.Label = @bitCast(lw);
            switch (l.kind) {
                .field => out.writer.print(".{s}", .{m.names.field(m.names.ctx, l.payload)}) catch return error.OutOfMemory,
                .index => out.writer.print(".{d}", .{l.payload}) catch return error.OutOfMemory,
                .ctor_arg => out.writer.print("#{s}.{d}", .{ m.names.ctor(m.names.ctx, l.head, l.payload >> 12), l.payload & 0xfff }) catch return error.OutOfMemory,
                .elem => out.writer.writeAll("[*]") catch return error.OutOfMemory,
                .contents => out.writer.writeAll("◆") catch return error.OutOfMemory,
                .row => out.writer.writeAll(".…") catch return error.OutOfMemory,
                .member => out.writer.print("⟨{s}⟩", .{m.names.type_name(m.names.ctx, l.head)}) catch return error.OutOfMemory,
                .env => out.writer.writeAll("◇") catch return error.OutOfMemory,
                .slot => out.writer.print("⟨{d}⟩", .{l.payload}) catch return error.OutOfMemory,
                .fslot => out.writer.print(".{s}=", .{m.names.field(m.names.ctx, l.payload)}) catch return error.OutOfMemory,
            }
        }
        return out.written();
    }

    pub fn useText(m: *Mod, f: *const Frame, point: u32) Allocator.Error![]const u8 {
        const pos = m.names.position(m.names.ctx, m.in.module, m.tokens[point]);
        const text = try std.fmt.allocPrint(m.arena, "it is read again at {d}:{d} ({s})", .{ pos.line, pos.col, try m.baseText(f, point) });
        try m.use_reads.put(m.gpa, @intFromPtr(text.ptr), point);
        return text;
    }

    pub fn addLine(m: *Mod, f: *const Frame, d: anytype, ground: Facts.Verdict.Accepted, captured: bool) Allocator.Error!void {
        const op: []const u8 = switch (d.op) {
            .construction => "construction",
            .append => "++",
            .update => "update",
            .call, .supply => if (d.kind == .send) "send" else if (d.kind == .callsite) try std.fmt.allocPrint(m.arena, "call {s}", .{try m.opName(f, d.callee_inst)}) else try m.opName(f, d.callee_inst),
        };
        const base_text = try m.baseText(f, d.base_inst);
        const base = try std.fmt.allocPrint(m.arena, "{s}{s}", .{ base_text, try m.locText(d.loc) });
        const cause: Facts.Cause = d.refused orelse .unknown;
        // What the diagnostic says, of a refused line alone: the walk of an
        // accepted one pays nothing for it.
        const refused = d.refused != null;
        const read: u32 = if (refused and cause == .later_use and d.detail.len != 0) m.use_reads.get(@intFromPtr(d.detail.ptr)) orelse none else none;
        try m.lines.append(m.gpa, .{
            .inst = d.point,
            .token = d.token,
            .kind = d.kind,
            .op = op,
            .base = base,
            .refused = refused,
            .accepted = ground,
            .cause = cause,
            .detail = if (d.detail.len != 0) d.detail else causeDetail(cause),
            .record = d.record or d.kind == .update,
            .hoists = if (@hasField(@TypeOf(d), "hoists")) try m.arena.dupe(OwnHoists.Read, d.hoists) else &.{},
            .captured = captured,
            .root = if (refused) base_text else "",
            .steps = if (refused) try m.locSteps(d.loc) else &.{},
            .base_inst = if (refused) d.base_inst else none,
            .read_inst = if (refused) read else none,
            .read_token = if (refused and read != none) m.tokens[read] else none,
            .read_text = if (refused and read != none) try m.baseText(f, read) else "",
            .written = if (refused) try m.writtenKind(d.base_inst, d.loc) else "",
        });
    }

    /// The kind of the value at `loc` of the base `base`, by its type, for a
    /// refusal's message (`Line.written`): the name of an applied type's
    /// head, `record` for a record, or empty where no type is known.
    fn writtenKind(m: *Mod, base: u32, loc: u32) Allocator.Error![]const u8 {
        if (base == none) return "";
        const v = m.typeOfInst(base).unwrap() orelse return "";
        const t = (try m.typeAt(v, loc)) orelse return "";
        return switch (m.in.store.resolvedContent(t)) {
            .structure => |s| switch (s) {
                .app => |ap| m.names.type_name(m.names.ctx, ap.type.int()),
                .record, .empty_record => "record",
                else => "",
            },
            else => "",
        };
    }

    fn causeDetail(c: Facts.Cause) []const u8 {
        return switch (c) {
            .unknown => "the checker has no claim on this value",
            .captured => "a function captured it",
            .call => "it is the answer of a function parameter",
            .element => "one cell can be at two positions of it",
            .disjoint => "another operand of the same operation reaches it",
            .held_operand => "an operand that waits for its consumer holds it",
            .escaped => "it escaped before the write",
            // These carry the detail of their own line (`d.detail`).
            .top_level, .captured_edit, .later_use, .alias, .supply, .need, .limit, .exclusive, .once, .payload, .read_only, .level, .comparison, .loan, .words, .borrow => "",
        };
    }

    pub fn addRefusal(m: *Mod, f: *const Frame, inst: u32, cause: Facts.Cause, detail: []const u8) Allocator.Error!void {
        return m.addRefusalOf(f, inst, cause, detail, false, false);
    }

    /// `addRefusal` of a function value whose every write is of a record's
    /// field slot (kernel §11): a record's refusal, which a run that does
    /// not enforce record demands does not stop on (`Session.enforce_records`;
    /// `backend.md` §4, amended 2026-12-23).
    pub fn addRecordRefusal(m: *Mod, f: *const Frame, inst: u32, cause: Facts.Cause, detail: []const u8) Allocator.Error!void {
        return m.addRefusalOf(f, inst, cause, detail, false, true);
    }

    /// `addRefusal` of a function handed as evidence (kernel §6 rule 11).
    pub fn addEvidenceRefusal(m: *Mod, f: *const Frame, inst: u32, detail: []const u8) Allocator.Error!void {
        return m.addRefusalOf(f, inst, .call, detail, true, false);
    }

    fn addRefusalOf(m: *Mod, f: *const Frame, inst: u32, cause: Facts.Cause, detail: []const u8, evidence: bool, record: bool) Allocator.Error!void {
        // One line for each refusal: a walk can meet one refusal on each of
        // many paths (kernel §8), and each would be a diagnostic.
        const key: RefusalKey = .{ .inst = inst, .cause = @backingInt(cause), .detail = std.hash.Wyhash.hash(0, detail) };
        const got = try m.refusals.getOrPut(m.gpa, key);
        if (got.found_existing) {
            const i = got.value_ptr.*;
            if (i < m.lines.items.len) {
                const l = m.lines.items[i];
                if (l.inst == inst and l.refused and l.kind == .callsite and std.mem.eql(u8, l.op, "value") and l.cause == cause and std.mem.eql(u8, l.detail, detail)) return;
            }
        }
        got.value_ptr.* = @intCast(m.lines.items.len);
        const base = try m.baseText(f, inst);
        try m.lines.append(m.gpa, .{ .inst = inst, .token = m.tokens[inst], .kind = .callsite, .op = "value", .base = base, .root = base, .base_inst = inst, .refused = true, .cause = cause, .detail = detail, .evidence = evidence, .record = record });
        if (cause == .borrow) try m.borrowPlaces(f, inst, &m.lines.items[m.lines.items.len - 1]);
    }

    /// The places of a `borrow` line at call `inst` of `Ref.with` or
    /// `Ref.modify` (kernel §14, `borrow_escapes`): the function handed is
    /// the span, the lambda's body its answer, the cell named where it is
    /// a name, and whether the answer is the parameter whole.
    fn borrowPlaces(m: *Mod, f: *const Frame, inst: u32, l: *Line) Allocator.Error!void {
        const bir = m.bir;
        if (inst >= bir.insts.len) return;
        const call: Bir.Inst.Index = @fromBackingInt(inst);
        if (bir.instTag(call) != .call) return;
        const d = bir.instData(call);
        const args = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(d.rhs))), Bir.Inst.Index);
        if (args.len != 2) return;
        const fn_inst = args[1];
        l.token = m.tokens[fn_inst.int()];
        l.borrow.callee_token = m.tokens[d.lhs];
        if (bir.instTag(args[0]) == .local) l.borrow.cell = try m.baseText(f, args[0].int());
        // The name a binding gives the answer: `saved = Ref.with log …`.
        if (f.decl < bir.decls.len) {
            const dd = bir.decls[f.decl];
            var at = dd.inst_start.int();
            while (at < dd.inst_end.int() and at < bir.insts.len) : (at += 1) {
                const x: Bir.Inst.Index = @fromBackingInt(at);
                const xd = bir.instData(x);
                if (xd.rhs != inst) continue;
                switch (bir.instTag(x)) {
                    .let_def => {
                        const def = bir.extraData(@fromBackingInt(@intCast(xd.lhs)), Bir.LetDef);
                        if (def.params_start == def.params_end) l.borrow.kept = m.localName(dd, def.local);
                    },
                    .let_pattern => if (xd.lhs < bir.insts.len and bir.instTag(@fromBackingInt(xd.lhs)) == .pat_var) {
                        l.borrow.kept = m.localName(dd, bir.instData(@fromBackingInt(xd.lhs)).lhs);
                    },
                    else => continue,
                }
                break;
            }
        }
        if (m.fnType(m.typeOfInst(fn_inst.int()))) |ft| {
            const ps = m.in.store.vars(ft.params);
            if (ps.len == 1) l.borrow.contents = switch (m.in.store.resolvedContent(ps[0])) {
                .structure => |s| switch (s) {
                    .app => |ap| m.names.type_name(m.names.ctx, ap.type.int()),
                    .record, .empty_record => "record",
                    else => "",
                },
                else => "",
            };
        }
        if (bir.instTag(fn_inst) != .lambda) return;
        const ld = bir.instData(fn_inst);
        const params = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(ld.lhs))), Bir.Inst.Index);
        const body: Bir.Inst.Index = @fromBackingInt(@intCast(ld.rhs));
        if (body.int() >= bir.insts.len) return;
        l.borrow.answer_token = m.tokens[body.int()];
        if (params.len == 1 and bir.instTag(params[0]) == .pat_var and bir.instTag(body) == .local and
            bir.instData(body).lhs == bir.instData(params[0]).lhs and m.tokens[body.int()] > m.tokens[fn_inst.int()])
            l.borrow.whole_from = m.tokens[fn_inst.int()];
    }

    pub fn addEntryLine(m: *Mod, f: *const Frame, inst: u32, code: anytype, model: bool, loc: u32, ok: bool) Allocator.Error!void {
        _ = f;
        const name: []const u8 = if (code.decl[0] != none) try m.refName(code.decl) else "<lambda>";
        try m.lines.append(m.gpa, .{
            .inst = inst,
            .token = m.tokens[inst],
            .kind = .entry,
            .op = try std.fmt.allocPrint(m.arena, "entry {s}", .{name}),
            .base = try std.fmt.allocPrint(m.arena, "{s}{s}", .{ if (model) "model" else "msg", try m.locText(loc) }),
            .refused = !ok,
            .accepted = .entry,
            .cause = .unknown,
            .detail = if (ok) "" else "the runtime does not hand this as the function's own",
            .root = if (ok) "" else if (model) "model" else "msg",
            .steps = if (ok) &.{} else try m.locSteps(loc),
        });
    }

    fn summaryText(m: *Mod, di: u32, c: *const Contract.Contract) Allocator.Error![]const u8 {
        var out: std.Io.Writer.Allocating = .init(m.arena);
        const w = &out.writer;
        w.print("summary {s}:", .{m.names.declName(m.in.module, di)}) catch return error.OutOfMemory;
        for (0..c.arity) |j| {
            for (m.loc.layoutEntries(c.layouts[j]), 0..) |e, k| {
                const fl = c.flags[c.off[j] + k];
                if (fl == 0) continue;
                w.print(" π{d}{s} {s}{s}{s}", .{ j + 1, try m.locText(e.loc), if (fl & Contract.flag_w != 0) "W" else "", if (fl & Contract.flag_e != 0) "E" else "", if (fl & Contract.flag_m != 0) "M" else "" }) catch return error.OutOfMemory;
            }
            // What the call leaves in the parameter's cells (kernel §13).
            for (m.loc.layoutEntries(c.layouts[j]), 0..) |e, k| if (c.renewAt(c.off[j] + k)) |srcs| {
                w.print(" π{d}{s} :=", .{ j + 1, try m.locText(e.loc) }) catch return error.OutOfMemory;
                try m.srcsText(w, srcs);
            };
            // What the handle's cell holds at each kind of point where the
            // caller's code can run (kernel §13 item 11, amended 2026-12-16).
            if (j == 0) for (c.moments) |mo| if (mo.h == Contract.none) {
                w.writeAll(" ‖park") catch return error.OutOfMemory;
                // The answers read after it (kernel §13 item 11, amended 2026-12-17).
                for (mo.after) |x| {
                    w.print(" !{d}:", .{x.loc}) catch return error.OutOfMemory;
                    try m.srcsText(w, &.{x.src});
                }
                for (mo.pre) |x| w.print(" pre{d}", .{x}) catch return error.OutOfMemory;
            };
            for (c.moments) |mo| if (mo.h >= c.off[j] and mo.h < c.off[j + 1]) {
                const he = m.loc.layoutEntries(c.layouts[j])[mo.h - c.off[j]];
                w.print(" π{d}{s} ‖{s}", .{ j + 1, try m.locText(he.loc), @tagName(mo.kind) }) catch return error.OutOfMemory;
                if (mo.kind != .park) w.print("@{d}", .{mo.k}) catch return error.OutOfMemory;
                for (mo.held) |x| {
                    w.print(" {d}:", .{x.loc}) catch return error.OutOfMemory;
                    if (x.stale) w.writeAll("~") catch return error.OutOfMemory;
                    try m.srcsText(w, &.{x.src});
                }
                for (mo.after) |x| {
                    w.print(" !{d}:", .{x.loc}) catch return error.OutOfMemory;
                    try m.srcsText(w, &.{x.src});
                }
                for (mo.wrote) |x| w.print(" wrote{d}", .{x}) catch return error.OutOfMemory;
                for (mo.pre) |x| w.print(" pre{d}", .{x}) catch return error.OutOfMemory;
            };
            if (c.fns[j]) |fnc| {
                w.print(" π{d} fn{s}{s}{s}{s}{s}{s}", .{ j + 1, if (fnc.called) " called" else "", if (fnc.lost) " lost" else "", if (fnc.ans_escapes) " answer-escapes" else "", if (fnc.rewrites) " rewrites" else "", if (fnc.defect) " defect" else "", if (fnc.ans_own) " answer-own" else "" }) catch return error.OutOfMemory;
                if (fnc.runs_on) w.writeAll(" runs-on") catch return error.OutOfMemory;
                if (fnc.forks) w.writeAll(" forks") catch return error.OutOfMemory;
                if (fnc.starts) w.writeAll(" starts") catch return error.OutOfMemory;
                if (fnc.kept_out) w.writeAll(" kept-out") catch return error.OutOfMemory;
                if (fnc.after_call) w.writeAll(" after-call") catch return error.OutOfMemory;
                for (0..64) |b| if ((fnc.before >> @intCast(b)) & 1 != 0) w.print(" before-π{d}", .{b + 1}) catch return error.OutOfMemory;
                for (0..fnc.arity) |k| for (m.loc.layoutEntries(fnc.layouts[k]), 0..) |e, i| {
                    const slot = fnc.off[k] + i;
                    w.print(" ({d}{s}{s}", .{ k + 1, try m.locText(e.loc), if (fnc.free[slot]) "" else " held" }) catch return error.OutOfMemory;
                    try m.srcsText(w, fnc.supply[slot]);
                    w.writeAll(")") catch return error.OutOfMemory;
                };
            }
            // The functions held below the parameter (kernel §6 rule 2, *A
            // function held in a value*).
            for (m.loc.layoutEntries(c.layouts[j]), 0..) |e, k| if (c.heldAt(c.off[j] + k)) |fnc| {
                w.print(" π{d}{s} held{d}{s}{s}{s}", .{ j + 1, try m.locText(e.loc), c.off[j] + k, if (fnc.called) " called" else "", if (fnc.ans_own) " answer-own" else "", if (fnc.receiver) " receiver" else "" }) catch return error.OutOfMemory;
            };
        }
        // The body's paths (kernel §13 item 13): what each writes and renews.
        for (c.paths, 0..) |p, pk| {
            w.print(" path{d}", .{pk + 1}) catch return error.OutOfMemory;
            for (0..c.arity) |j| for (m.loc.layoutEntries(c.layouts[j]), 0..) |e, k| {
                const i = c.off[j] + k;
                if (p.writes[i]) w.print(" π{d}{s} W", .{ j + 1, try m.locText(e.loc) }) catch return error.OutOfMemory;
                if (p.renewAt(i)) |srcs| {
                    w.print(" π{d}{s} :=", .{ j + 1, try m.locText(e.loc) }) catch return error.OutOfMemory;
                    try m.srcsText(w, srcs);
                }
            };
        }
        // Kernel §13 item 12, *A defect*, (d).
        if (c.runs_on) w.writeAll(" runs-on") catch return error.OutOfMemory;
        // The functions it answers (kernel §6 rule 2, *A function a body answers*).
        if (c.answers) |xs| if (xs.len != 0) w.print(" answers{d}", .{xs.len}) catch return error.OutOfMemory;
        // Below the answer (kernel §6 rule 2, *A function held in a value a callee answers*).
        for (c.answers_at, 0..) |xo, k| if (xo) |xs| if (xs.len != 0) w.print(" answers{d}@{d}", .{ xs.len, k }) catch return error.OutOfMemory;
        // Kernel §6 rule 14, *A schema value that decodes to new cells*.
        if (c.fresh_schema) w.writeAll(" fresh-schema") catch return error.OutOfMemory;
        if (c.hosts) w.writeAll(" hosts") catch return error.OutOfMemory;
        if (c.hosts_forked) w.writeAll(" hosts-forked") catch return error.OutOfMemory;
        w.writeAll("; res") catch return error.OutOfMemory;
        for (m.loc.layoutEntries(c.layouts[c.arity]), 0..) |e, k| {
            w.print(" [{s}", .{try m.locText(e.loc)}) catch return error.OutOfMemory;
            try m.srcsText(w, c.res[k]);
            w.writeAll("]") catch return error.OutOfMemory;
        }
        return out.written();
    }

    fn srcsText(m: *Mod, w: *std.Io.Writer, srcs: []const Src) Allocator.Error!void {
        _ = m;
        for (srcs) |s| {
            switch (s.kind) {
                .fresh => w.print(" fresh{d}{s}", .{ s.a, if (s.e != 0) "!" else "" }) catch return error.OutOfMemory,
                .outside => w.writeAll(" outside") catch return error.OutOfMemory,
                .param => {
                    w.print(" π{d}@{d}", .{ s.a + 1, s.e }) catch return error.OutOfMemory;
                    // At the position parameter `q` names (`[πq]`), or at the others (`[≠πq]`).
                    if (s.p != 0) w.print("[{s}π{d}]", .{ if ((s.p - 1) % 2 == 0) "" else "≠", (s.p - 1) / 2 + 1 }) catch return error.OutOfMemory;
                },
                .answer => w.print(" answer{d}@{d}", .{ s.a + 1, s.e }) catch return error.OutOfMemory,
                .held => w.print(" held{d}@{d}", .{ s.a, s.e }) catch return error.OutOfMemory,
                .decoded => w.print(" decoded{d}#{d}{s}", .{ s.a + 1, s.e, if (s.p != 0) "!" else "" }) catch return error.OutOfMemory,
                .twice => w.writeAll(" twice") catch return error.OutOfMemory,
            }
            // Held at a switch point of the body only (kernel §13 item 12, #2992).
        }
    }
};

/// Whether an instruction names or runs code: a reference to a value or a
/// function, a function the program makes, a call of any kind, markup (whose
/// runtime calls what it is given). A call into the program's code starts at
/// one of these, or at a name the compiler makes up (kernel §6.14, the list).
/// No `else`: a new kind of instruction compiles only once it is named here.
fn namesCode(t: Inst.Tag) bool {
    return switch (t) {
        .local,
        .top,
        .ext_value,
        .import_value,
        .qualified,
        .schema_value_ref,
        .schema_expr_ref,
        .schema_member_top,
        .ext_schema_member,
        .call,
        .method_call,
        .type_dispatch,
        .lambda,
        .markup,
        => true,
        // A constructor runs no code of the program; a literal, a
        // construction, a projection, a binding, a type, a pattern or a
        // schema plan names none of its own (its operands are instructions
        // of their own). A tagged schema's constructor is a constructor:
        // the backend emits `{$: tag, a: payload}` or the bare tag, as for
        // a type's (`js/SchemaCtor.zig`, `Lower.ctorValue`); in a pattern
        // it is a tag test. No worker runs (kernel §6.14).
        .ctor,
        .ext_ctor,
        .schema_ctor_top,
        .ext_schema_ctor,
        .import_ctor,
        .qualified_ctor,
        .schema_ctor_ref,
        .schema_type_ref,
        .type_var,
        .type_top,
        .type_import,
        .type_qualified,
        .ext_type,
        .schema_type_top,
        .ext_schema_type,
        .type_app,
        .type_fn,
        .type_unit,
        .type_tuple,
        .type_record,
        .type_record_ext,
        .schema_ref,
        .schema_app,
        .schema_paren,
        .schema_record,
        .schema_field,
        .schema_value,
        .schema_tagged,
        .schema_variant,
        .schema_as,
        .schema_via,
        .schema_optional,
        .schema_nullable,
        .schema_parameter,
        .schema_primitive,
        .schema_target_top,
        .ext_schema_target,
        .int,
        .float,
        .char,
        .string,
        .chunk,
        .interp,
        .unit,
        .tuple,
        .list,
        .record,
        .record_update,
        .field_access,
        .tuple_index,
        .let,
        .let_def,
        .let_pattern,
        .let_stmt,
        .case,
        .branch,
        .@"try",
        .pat_wild,
        .pat_var,
        .pat_ctor,
        .pat_int,
        .pat_char,
        .pat_string,
        .pat_unit,
        .pat_tuple,
        .pat_list,
        .pat_spread,
        .pat_record,
        .pat_as,
        .@"error",
        => false,
    };
}

/// The mechanical check of kernel §6.14 (safe builds): every instruction
/// that names or runs code (`namesCode`), in every declaration whose code
/// the backend emits, was evaluated by a walk or accounted for by a rule
/// (`Frame.noteWalked`). The kinds of declaration are a `switch` with no
/// `else`: a new kind compiles only once it says whether it has code and
/// which walk covers it. So a part of the program that the backend emits
/// and no walk reads — a schema's `via` before research report 129 — fails
/// here on the first program that has one, not in a blind test.
fn checkCovered(m: *Mod) void {
    if (!std.debug.runtime_safety) return;
    // A module past the layout limit publishes nothing and authorises no write.
    if (m.loc.over.items.len != 0) return;
    for (m.bir.decls, 0..) |d, di| {
        const has_code = switch (d.kind) {
            // Its body (`walkDecl`; a worded one is walked for its lines).
            .value => d.body != .none,
            // Its `via` conversions (`walkSchema`); the rest is a plan the
            // compiler turns into workers, which call only the `via`s
            // (rule 14) and the workers of other schemas.
            .schema => true,
            // The body is a sibling's JavaScript (rule 10) or the markup
            // runtime's (rule 12); none is a walk's.
            .foreign_value, .vocab_markup => false,
            // No code.
            .annotation_only, .type, .type_alias, .foreign_type, .vocab_element, .vocab_attribute, .vocab_event => false,
        };
        if (!has_code or m.incomplete[di]) continue;
        for (d.inst_start.int()..d.inst_end.int()) |i| {
            if (!namesCode(m.tags[i]) or m.walked.isSet(i)) continue;
            std.debug.panic("ownership: instruction {d} ({t}) of {s} names code that no walk evaluated: a call into the program's code with no rule (kernel §6.14)", .{ i, m.tags[i], m.names.declName(m.in.module, @intCast(di)) });
        }
        // Every site that hands evidence was judged where a walk met it,
        // whatever its instruction's form (kernel §6.11, §9): evidence that
        // no walk judged is a function handed with no rule.
        const dt = m.in.dispatch orelse continue;
        for (dt.sitesIn(d.inst_start.int(), d.inst_end.int())) |s| {
            if (s.evidence.len == 0 or m.judged.isSet(s.inst.int())) continue;
            std.debug.panic("ownership: instruction {d} ({t}) of {s} hands evidence that no walk judged (kernel §6.11)", .{ s.inst.int(), m.tags[s.inst.int()], m.names.declName(m.in.module, @intCast(di)) });
        }
        // Every effect site that a walk evaluated, whatever its form (a
        // call, a method or an operator, a return-type dispatch, a
        // component that markup renders), went through the one test of
        // whether another fiber can run there (kernel §13 item 12, *A
        // switch point*): a form that runs code and skips it fails here on
        // its first program, not in a blind test (#2697).
        for (dt.effectsIn(d.inst_start.int(), d.inst_end.int())) |s| {
            const i = s.inst.int();
            // A function's own arrow is no call (`Effects.function`).
            if (m.tags[i] == .lambda or m.tags[i] == .let_def) continue;
            if (!(s.impure or s.own != .no) or !m.walked.isSet(i) or m.routed.isSet(i)) continue;
            std.debug.panic("ownership: instruction {d} ({t}) of {s} runs code that may be impure or suspend, and no walk took it as a switch point (kernel §13 item 12)", .{ i, m.tags[i], m.names.declName(m.in.module, @intCast(di)) });
        }
    }
}

/// Check module `in`. The result lives in `arena`, the published contracts in `gpa`.
/// The declarations whose walks keep their own facts (`Mod.own_decls`):
/// each worded declaration with a body, and each declaration of the module
/// that one of those names (a `top` instruction or reference), at any depth.
/// One pass over the instructions of the declarations it marks.
fn ownDecls(arena: Allocator, bir: *const Bir) Allocator.Error![]bool {
    const n = bir.decls.len;
    const marks = try arena.alloc(bool, n);
    @memset(marks, false);
    var stack: std.ArrayList(u32) = .empty;
    for (bir.decls, 0..) |d, di| if (d.kind == .value and d.body != .none and bir.ownSlotsV2(d).len != 0) {
        marks[di] = true;
        try stack.append(arena, @intCast(di));
    };
    const tags = bir.insts.items(.tag);
    const datas = bir.insts.items(.data);
    while (stack.pop()) |di| {
        const d = bir.decls[di];
        if (d.body == .none) continue;
        for (bir.refs[d.refs_start..d.refs_end]) |ref| if (ref.kind == .top_value and ref.a < n and !marks[ref.a]) {
            marks[ref.a] = true;
            try stack.append(arena, ref.a);
        };
        for (tags[d.inst_start.int()..d.inst_end.int()], datas[d.inst_start.int()..d.inst_end.int()]) |tag, data| if (tag == .top and data.lhs < n and !marks[data.lhs]) {
            marks[data.lhs] = true;
            try stack.append(arena, data.lhs);
        };
    }
    return marks;
}

pub fn checkModule(gpa: Allocator, arena: Allocator, in: *const Source.Input, shared: *const Shared, names: Names, options: Options) Allocator.Error!Result {
    const bir = in.bir;
    var m: Mod = .{
        .gpa = gpa,
        .arena = arena,
        .walk_arena = .init(gpa),
        .in = in,
        .bir = bir,
        .tags = bir.insts.items(.tag),
        .datas = bir.insts.items(.data),
        .tokens = bir.insts.items(.main_token),
        .names = names,
        .shared = shared,
        .markup_type = options.markup_type,
        .markup_reached = options.markup_reached,
        .kept_lets = options.kept_lets,
        .handlers_at_event = options.handlers_at_event,
        .hands_own = options.hands_own,
        .holes_once = options.holes_once,
        .not_total_calls = options.not_total_calls,
        .schema_graph = options.schema_graph,
        .library = options.library,
        .deps = options.deps,
        .platform = options.platform,
        .imported = options.imported,
        .eager_ok = !options.rows,
    };
    defer m.walk_arena.deinit();
    m.cmd_sites = try gpa.alloc(u8, bir.insts.len);
    defer gpa.free(m.cmd_sites);
    m.cmd_bad = try gpa.alloc([]const []const u64, bir.insts.len);
    defer gpa.free(m.cmd_bad);
    @memset(m.cmd_bad, &.{});
    @memset(m.cmd_sites, 0);
    defer m.builds_fresh.deinit(gpa);
    defer m.typed_at.deinit(gpa);
    defer m.uniq_seen.deinit(gpa);
    defer m.read_groups.deinit(gpa);
    defer m.read_gi.deinit(gpa);
    defer m.read_ci.deinit(gpa);
    defer m.read_keep.deinit(gpa);
    defer m.read_n.deinit(gpa);
    defer m.read_states.deinit(gpa);
    defer m.read_class_states.deinit(gpa);
    defer m.cell_seen.deinit(gpa);
    defer m.tag_count.deinit(gpa);
    defer m.share.deinit(gpa);
    defer m.places.deinit(gpa);
    defer m.account.deinit(gpa);
    m.account.walk = .growth;
    m.adapter = .{ .in = in, .gpa = gpa, .places = &m.places, .account = &m.account, .repeat_reservations = false };
    defer m.adapter.deinit();
    m.loc = try Loc.Table.init(gpa, arena, &m.places);
    defer m.loc.deinit();
    defer m.lines.deinit(gpa);
    defer m.refusals.deinit(gpa);
    defer m.use_reads.deinit(gpa);
    defer m.arm_codes.deinit(gpa);
    defer m.ans_set.deinit(gpa);
    defer m.spread_root.deinit(gpa);
    m.var_place = m.adapter.placeOfVar(.none) catch |err| switch (err) {
        error.OutOfMemory => return error.OutOfMemory,
        else => @panic("ownership: the place of a type variable"),
    };
    m.loc.plain_var = m.var_place.int();
    var prepass_arena: std.heap.ArenaAllocator = .init(gpa);
    defer prepass_arena.deinit();
    m.prepass = try Prepass.run(gpa, prepass_arena.allocator(), .{ .bir = bir, .dispatch = in.dispatch });

    const nd = bir.decls.len;
    // The module's budget: what its instructions earn (kernel §8).
    m.module_size = bir.insts.len;
    m.module_budget = moduleBudget(try m.earnedUnits());
    defer gpa.free(m.inst_earn);
    m.lv = try gpa.alloc(Frame.Val, bir.locals.len);
    defer gpa.free(m.lv);
    m.lframe = try gpa.alloc(u32, bir.locals.len);
    defer gpa.free(m.lframe);
    @memset(m.lframe, 0);
    m.lbinder = try gpa.alloc(u32, bir.locals.len);
    defer gpa.free(m.lbinder);
    @memset(m.lbinder, 0);
    m.lcode = try gpa.alloc(u32, bir.locals.len);
    defer gpa.free(m.lcode);
    @memset(m.lcode, Loc.none);
    m.lgroup = try gpa.alloc(u32, bir.locals.len);
    defer gpa.free(m.lgroup);
    @memset(m.lgroup, Loc.none);
    m.lindex = try gpa.alloc(u32, bir.locals.len);
    defer gpa.free(m.lindex);
    @memset(m.lindex, Loc.none);
    defer m.groups.deinit(gpa);
    m.let_seen = try std.DynamicBitSetUnmanaged.initEmpty(gpa, bir.insts.len);
    defer m.let_seen.deinit(gpa);
    m.recalled = try gpa.alloc(bool, bir.insts.len);
    defer gpa.free(m.recalled);
    @memset(m.recalled, false);
    m.has_markup = try gpa.alloc(bool, bir.decls.len);
    defer gpa.free(m.has_markup);
    for (bir.decls, m.has_markup) |d, *h| {
        h.* = false;
        for (d.inst_start.int()..d.inst_end.int()) |i| if (m.tags[i] == .markup) {
            h.* = true;
            break;
        };
    }
    defer m.eager_rows.deinit(gpa);
    defer {
        m.eager_alias.deinit(gpa);
    }
    m.code_caps = try gpa.alloc([]const u32, bir.insts.len);
    defer gpa.free(m.code_caps);
    @memset(m.code_caps, &.{});
    m.code_contract = try gpa.alloc(?*const Contract.Contract, bir.insts.len);
    defer gpa.free(m.code_contract);
    @memset(m.code_contract, null);
    m.code_own = try gpa.alloc(?*const Contract.Contract, bir.insts.len);
    defer gpa.free(m.code_own);
    @memset(m.code_own, null);
    m.own_walks = try gpa.alloc(?*const Contract.Contract, bir.decls.len);
    defer gpa.free(m.own_walks);
    @memset(m.own_walks, null);
    m.contracts = try gpa.alloc(?*const Contract.Contract, nd);
    defer gpa.free(m.contracts);
    @memset(m.contracts, null);
    const nrows = if (in.dispatch) |dt| dt.derived.len else 0;
    m.row_info = try gpa.alloc(RowInfo, nrows);
    defer gpa.free(m.row_info);
    m.row_gen = try gpa.alloc(u32, nrows);
    defer gpa.free(m.row_gen);
    @memset(m.row_gen, 0);
    m.row_slot = try gpa.alloc(u32, nrows);
    defer gpa.free(m.row_slot);
    m.row_slot_gen = try gpa.alloc(u32, nrows);
    defer gpa.free(m.row_slot_gen);
    @memset(m.row_slot_gen, 0);
    m.row_read = try std.DynamicBitSetUnmanaged.initEmpty(gpa, nd);
    defer m.row_read.deinit(gpa);
    m.failed_decl = try gpa.alloc(bool, nd);
    defer gpa.free(m.failed_decl);
    @memset(m.failed_decl, false);
    m.decl_steps = try gpa.alloc(u64, nd);
    defer gpa.free(m.decl_steps);
    @memset(m.decl_steps, 0);
    m.decl_budget = try gpa.alloc(u64, nd);
    defer gpa.free(m.decl_budget);
    @memset(m.decl_budget, 0);
    m.incomplete = try gpa.alloc(bool, nd);
    defer gpa.free(m.incomplete);
    @memset(m.incomplete, false);
    m.ans_can = try gpa.alloc(u8, bir.insts.len);
    defer gpa.free(m.ans_can);
    @memset(m.ans_can, 0);
    if (std.debug.runtime_safety) m.walked = try std.DynamicBitSetUnmanaged.initEmpty(gpa, bir.insts.len);
    defer if (std.debug.runtime_safety) m.walked.deinit(gpa);
    if (std.debug.runtime_safety) m.judged = try std.DynamicBitSetUnmanaged.initEmpty(gpa, bir.insts.len);
    defer if (std.debug.runtime_safety) m.judged.deinit(gpa);
    if (std.debug.runtime_safety) m.routed = try std.DynamicBitSetUnmanaged.initEmpty(gpa, bir.insts.len);
    defer if (std.debug.runtime_safety) m.routed.deinit(gpa);
    if (options.rows) {
        m.js_seen = try std.DynamicBitSetUnmanaged.initEmpty(gpa, bir.insts.len);
        m.js_dirty = try std.DynamicBitSetUnmanaged.initEmpty(gpa, bir.insts.len);
    }
    defer m.js_seen.deinit(gpa);
    defer m.js_dirty.deinit(gpa);
    m.own_module = options.rows and !m.isJsModule(in.module) and for (bir.decls) |d| {
        if (d.kind == .value and d.body != .none and bir.ownSlotsV2(d).len != 0) break true;
    } else false;
    if (m.own_module) m.own_decls = try ownDecls(arena, bir);
    m.group_pos = try gpa.alloc(u32, nd);
    defer gpa.free(m.group_pos);
    @memset(m.group_pos, none);
    m.state = try gpa.alloc(State, nd);
    defer gpa.free(m.state);
    @memset(m.state, .todo);
    m.worded_done = try gpa.alloc(bool, nd);
    defer gpa.free(m.worded_done);
    @memset(m.worded_done, false);
    m.readers = try gpa.alloc(?Contract.Reader, in.birs.len);
    defer gpa.free(m.readers);
    defer m.drafts.deinit(gpa);
    defer m.sites.deinit(gpa);
    @memset(m.readers, null);
    m.spread_root = try std.DynamicBitSetUnmanaged.initEmpty(gpa, bir.insts.len);
    for (bir.decls) |d| for (bir.spreads(d)) |s| if (s.root < bir.insts.len) m.spread_root.set(s.root);

    // Each declaration that a walk can read, its budget, before any walk
    // (kernel §8): the module's budget is the sum, whatever the order.
    // Past the layout limit no declaration is walked, and none needs one.
    // The module's budget is not tested here: whether it stopped the loop
    // would depend on the order of the declarations. The declarations go
    // by name, so the one that first meets a type past the layout limit,
    // which the limit line names, does not depend on their order either.
    {
        var by_name: std.ArrayList(u32) = .empty;
        defer by_name.deinit(gpa);
        for (bir.decls, 0..) |d, di| {
            if (!((d.kind == .value and d.body != .none) or d.kind == .schema)) continue;
            try by_name.append(gpa, @intCast(di));
        }
        std.mem.sort(u32, by_name.items, @as(*const Mod, &m), Mod.nameLess);
        for (by_name.items) |di| {
            // Past the cap the module passes its budget, whatever the
            // declarations after this one earn (`declBudget`).
            if (m.loc.units > module_cap) break;
            m.decl_budget[di] = try m.declBudget(di);
            if (m.loc.over.items.len != 0) {
                m.over_decl = di;
                break;
            }
        }
    }
    var members: std.ArrayList(u32) = .empty;
    defer members.deinit(gpa);
    for (0..m.prepass.starts.len - 1) |gi| {
        members.clearRetainingCapacity();
        for (m.prepass.order[m.prepass.starts[gi]..m.prepass.starts[gi + 1]]) |di| {
            const d = bir.decls[di];
            if (d.kind != .value or d.body == .none or bir.ownSlotsV2(d).len != 0) continue;
            try members.append(gpa, di);
        }
        if (members.items.len == 0) continue;
        if (m.prepass.recursive[gi] and members.items.len > 1) try m.groupOrder(members.items);
        try m.solveGroup(members.items, m.prepass.recursive[gi]);
    }
    // A worded declaration's contract is its words. Its body is walked for
    // its own verdicts when every contract of the module is known; what the
    // walk found is kept, to be checked against the words at the end.
    const walked = try arena.alloc(?*const Contract.Contract, bir.decls.len);
    @memset(walked, null);
    for (bir.decls, 0..) |d, di| {
        if (!d.kind.isValue() or bir.ownSlotsV2(d).len == 0) continue;
        _ = try m.declContract(.{ in.module, @intCast(di) });
        if (d.kind != .value or d.body == .none) continue;
        walked[di] = try m.walkDecl(@intCast(di));
        // Its contract is its words, a trusted row, whatever its walk found.
        m.failed_decl[di] = false;
        _ = m.walk_arena.reset(.retain_capacity);
    }
    // A schema declaration's `via` conversions (kernel §6.14), when every
    // contract of the module is known.
    for (bir.decls, 0..) |d, di| {
        if (d.kind != .schema) continue;
        try m.walkSchema(@intCast(di));
        _ = m.walk_arena.reset(.retain_capacity);
    }
    // The exports that host JavaScript calls in a `--library` build: a
    // walk reads `library` where the module has one (`Result.library_read`).
    if (try m.hasFunctionExport()) {
        m.library_read = true;
        if (options.library) try m.walkExports();
    }
    checkCovered(&m);
    // A walk that gave up publishes nothing (kernel §3.3).
    if (std.debug.runtime_safety) for (m.contracts, m.failed_decl) |c, failed| std.debug.assert(!(failed and c != null));
    // A type past the layout limit (kernel §8, `Loc.max_layout_entries`): the
    // walk read its places as one summary location, so the module authorises
    // no write (`limits`) and publishes no contract. An importer reads each
    // of its declarations as unknown code.
    if (m.loc.over.items.len != 0) {
        try m.limits.append(m.arena, try m.overLimit());
        @memset(m.contracts, null);
    }
    // A module past a limit publishes no contract, and so no derived fact.
    // Past its budget the rows are not read either (kernel §8): an importer
    // reads a row with no fact as code that writes and keeps.
    var derived: []const Contract.DerivedFact = if (m.stopped()) &.{} else try m.derivedFacts();
    // The rows' reads count too: a module past its budget only here
    // authorises no write either, loudly, and publishes no row's fact.
    if (!m.stopped() and m.overBudget()) {
        m.module_over = true;
        derived = &.{};
        try m.limits.append(m.arena, .{ .text = try moduleLimitText(m.arena, m.names.module_names[in.module], m.module_budget, m.module_size), .token = null });
    }
    // A module past its budget publishes no contract of a walk, not even of
    // the declarations walked before the one that passed it (kernel §8):
    // what an importer reads of it must not depend on the order of its
    // declarations (research report 135's review). A worded declaration's
    // contract is its words, which no walk made, and stays.
    if (m.module_over) for (bir.decls, m.contracts) |d, *c| {
        if (!d.kind.isValue() or bir.ownSlotsV2(d).len == 0) c.* = null;
    };
    // Which bodies reach JavaScript, and each worded body that reaches none
    // checked against its walk (kernel §6 rule 10, *A worded body is checked
    // against its walk*). Last, when every budget has been read: they count
    // no work, so no limit and no verdict depends on them.
    {
        const units = m.loc.units;
        defer m.loc.units = units;
        if (options.rows) m.js = try m.reachesJs();
        for (bir.decls, walked, 0..) |d, w, di| {
            if (d.kind != .value or d.body == .none or bir.ownSlotsV2(d).len == 0) continue;
            if (di >= m.js.len) continue;
            // Outside core, a worded body that reaches JavaScript is
            // refused: such a row is a `foreign`, whose words are trusted,
            // or a beni body with no JavaScript, which its walk checks
            // whole (kernel §6 rule 10, *A worded body of a platform does
            // not reach JavaScript*, amended 2026-12-25). An `entry` row
            // whose one word is its record's `entry` states no fact of its
            // body: the record is the runtime's protocol, judged at the
            // program's entry (rule 13) whatever reaches it.
            if (m.js[di] and !in.isCore(in.module) and !entryOnly(bir, d, m.contracts[di])) {
                try m.js_words.append(m.arena, .{ .text = try m.jsWordText(@intCast(di)), .token = d.name_token });
                continue;
            }
            // Words that no importer reads (the module publishes no
            // contract) are not trusted, and need no check.
            const wc = m.contracts[di] orelse continue;
            // A body that reaches JavaScript: what it does itself is
            // checked (kernel §6 rule 10, *What a worded body that reaches
            // JavaScript does itself*, amended 2026-12-24).
            if (m.js[di]) {
                if (try m.ownWord(@intCast(di), d, wc, w != null)) |t| try m.false_words.append(m.arena, .{ .text = t, .token = d.name_token });
                continue;
            }
            // A walk that gave up or passed a limit found nothing to check
            // the words against, and its words are trusted all the same:
            // they are refused.
            const text = if (m.aliasOf(d, wc)) |t| try m.aliasWord(@intCast(di), wc, t, true) else if (w) |c| try m.falseWord(@intCast(di), wc, c, false, true) else try m.falseText(m.names.declName(in.module, @intCast(di)), "its body reaches no JavaScript, and its walk gave up or passed a limit, so no word of it can be checked", .{});
            if (text) |t| try m.false_words.append(m.arena, .{ .text = t, .token = d.name_token });
        }
        try m.untrustedWrites();
    }
    // The contracts as text, for a dump: the ones the module publishes.
    var summaries: std.ArrayList([]const u8) = .empty;
    if (options.summaries) for (m.contracts, 0..) |c, di| if (c) |x| try summaries.append(arena, try m.summaryText(@intCast(di), x));
    const published = try Contract.publish(gpa, &m.loc, m.contracts, derived, m.js);
    // What an importer reads of whether a function of the program keeps a
    // message (kernel §6.13, *A message a command builds*, fact 4): every
    // walk of the module has run.
    published.keeps_messages = options.rows or try m.keepsMessages(null, .{});
    // What an importer reads of the messages this module's constructions
    // give up, and of the types its functions keep or build (kernel §6.13,
    // *A message a command builds*, across modules, #3284).
    if (!options.rows) try m.publishMsgFacts(published);
    // The views another module may show only as pieces, and this module's
    // references to such views of the modules it imports (kernel §6 rule
    // 12, *A handler read at the event*, fact 1 (b)).
    if (m.handlers_at_event.len != 0) {
        _ = try m.viewRoots();
        published.views = try published.arena.allocator().dupe(bool, m.view_absent.?);
    }
    try m.checkPieces();
    const writes_nothing = m.limits.items.len != 0 and m.lines.items.len == 0 and try m.writesNothing(true);
    const writes_no_list = m.limits.items.len != 0 and for (m.lines.items) |l| {
        if (!l.record) break false;
    } else try m.writesNothing(false);
    return .{ .lines = try arena.dupe(Line, m.lines.items), .published = published, .limits = m.limits.items, .writes_nothing = writes_nothing, .writes_no_list = writes_no_list, .library_read = m.library_read, .summaries = summaries.items, .false_words = m.false_words.items, .js_words = m.js_words.items, .eager = try arena.dupe(OwnHoists.Read, m.eager_rows.items) };
}

/// Whether worded declaration `d` has one parameter, its one word is
/// `entry` on that record, and its words `wc` read it as the runtime's
/// protocol (`Contract.entry`): the words state no fact of the body (kernel
/// §6 rule 10, *an `entry` row*; rule 13), so a body that reaches
/// JavaScript is not refused for it (*A worded body of a platform does not
/// reach JavaScript*).
fn entryOnly(bir: anytype, d: Bir.Decl, wc: ?*const Contract.Contract) bool {
    const c = wc orelse return false;
    // Only a row of one parameter is called through the protocol
    // (`Frame.entryCall`); at a row of more, a caller reads the row's
    // contract, whose record escapes (`wordedContract`), and the other
    // parameters are read by their words, which a body that reaches
    // JavaScript makes untrue.
    if (!c.entry or c.arity != 1) return false;
    for (bir.ownSlotsV2(d)) |s| if (s[0] != 0 or s[1] != W.entry.bit()) return false;
    return true;
}

fn eqlAny(s: []const u8, xs: []const []const u8) bool {
    for (xs) |x| if (std.mem.eql(u8, s, x)) return true;
    return false;
}
