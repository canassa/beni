//! The ownership checker, layer 1: locations (research report 110 §6.2, report 111 §2).
//!
//! A **location** names the cells of a value by the type alone. It is a path
//! of labels through the place graph (`own/Place.zig`).
//!
//! - Outside a cycle of the type, a location is the path of steps to a place.
//! - Inside a cycle, the **entry level** is every place that a path reaches
//!   before it comes back to a place it left: these have their own locations,
//!   as outside a cycle. Everything past the first return is the **deep
//!   level**: one location for each object place of the cycle (a `member`
//!   label) and one for each step out of it (a label with `cyc`), whatever the
//!   depth and the route. This is the option of report 110 §6.2.
//!
//! So the list of a tree's root node and the lists of its deeper nodes are
//! two locations, and a function that writes the first does not ask for the
//! second.
//!
//! Labels hold no id of a module (a field's text rank, a constructor's
//! ordinal, a type's `TypeId`), so a location means the same in the callee's
//! module and in the caller's. The **call map** (`cover`) is the identity on
//! label paths, a callee's type variable covers every caller location below
//! it, and one fallback is sound for the case where a type argument closes a
//! cycle that the signature does not have.
//!
//! A **layout** is the list of the locations of one type, in a fixed order.
//! A value's facts are indexed by layout entry. A layout with no entry is a
//! type that holds no object: most values of a program.
//!
//! A **path** is a chain of concrete steps from a root value of one frame
//! (`x`, `x#Node.1`, `x.items`). Two paths of one root name parts that can
//! share a cell only when one is a prefix of the other.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Ids = @import("Ids.zig");
const Place = @import("Place.zig");

pub const PlaceId = Ids.PlaceId;
pub const Step = Place.Step;
pub const none: u32 = std.math.maxInt(u32);
/// In a cover: every entry of the signature's layout covers this one.
pub const all: u32 = std.math.maxInt(u32) - 1;

/// The most locations one type's layout has (kernel §8). A location is a path
/// of labels, so a type whose parts repeat at each level (`( x, x )` nested
/// 32 times) has a number of paths that doubles with its depth though its
/// place graph is small. Past the limit the layout is `Table.over_layout`, the
/// module authorises no write and publishes no contract, and its report has an
/// `ownership_limit` line: a loud refusal, never a silent cut.
pub const max_layout_entries: usize = 1 << 12;

/// Whether cover value `c` says that signature entry `se` covers the entry.
pub fn hits(c: u32, se: u32) bool {
    return c == se or c == all;
}

pub const LabelKind = enum(u4) { field, index, ctor_arg, elem, contents, row, member, env, slot, fslot };

/// A record's field slot (kernel §11): the location of the slot that holds
/// field `rank` of the record at the parent location, the cell that a record
/// update writes in place. It is no step of the place graph: in a layout's
/// `reps` it is the last word, a field step with `slot_bit` in its payload.
pub const slot_bit: u32 = 1 << 27;

pub fn slotLabel(rank: u32, cyc: bool) Label {
    return .{ .kind = .fslot, .payload = @intCast(rank & (slot_bit - 1)), .cyc = cyc, .head = 0 };
}

fn slotRepWord(rank: u32) u32 {
    return (Step{ .kind = .field, .payload = @intCast((rank & (slot_bit - 1)) | slot_bit) }).word();
}

fn isSlotRep(w: u32) bool {
    const s = Step.fromWord(w);
    return s.kind == .field and s.payload & slot_bit != 0;
}

/// One label of a location. `head` is the head of the place the step leaves
/// (a `TypeId`, a tuple's arity, 0 for a record); `cyc` says that the label is
/// of the deep level of a cycle: the step at every depth.
pub const Label = packed struct(u64) {
    payload: u27,
    cyc: bool,
    kind: LabelKind,
    head: u32,

    pub fn word(l: Label) u64 {
        return @bitCast(l);
    }
};

/// What a location's cell is, as the write rule reads it.
pub const Kind = enum(u8) {
    /// A list: the one kind a write edits.
    list,
    /// A type variable: every object below it.
    @"var",
    /// A function value: what it captured.
    closure,
    /// A foreign value that does not cross: JavaScript's.
    @"opaque",
    /// A cell's handle (`Ref`, `Deferred`, `Fiber`): its contents are below it, at the step `◆` (kernel §13).
    cell,
    /// A record's field slot (kernel §11): a record update writes it in place.
    field,

    /// Whether a location names every object below it. A list names its own
    /// storage, a slot one field's, and a cell's handle its one array: what
    /// each holds below is at locations of its own (kernel §11, §13).
    pub fn wide(k: Kind) bool {
        return k != .list and k != .field and k != .cell;
    }
};

/// `Table.holes`: per entry of a view, a wide entry of a coarser layout above it.
pub const Holes = struct { read: []const u32, above: []const u32 };

pub const Entry = struct {
    loc: u32,
    kind: Kind,
    /// No element step and no deep level on the way: the location names one
    /// value (one list cell, or the one value at a type variable). If not, it
    /// is a summary: it names the cells of many positions.
    single: bool,
};

pub const Proj = struct {
    child: PlaceId,
    /// Per entry of the child's layout: the entry of the parent's layout.
    up: []const u32,
    /// Per entry of the parent's layout, the child's entries there, a run of
    /// `down` (`down_off`, one more than the parent's entries), when the
    /// child's entries are at an eighth of the parent's or more. Else
    /// sparse: `down_keys` names the entries of the parent that a child's
    /// entry is at, ascending, and `down_off` has one more than it. A
    /// projection of one field of a record of `n` fields is then the size of
    /// the field's layout, not of the record's (research report 145).
    down_keys: ?[]const u32,
    down_off: []const u32,
    down: []const u32,

    pub fn downOf(p: *const Proj, e: u32) []const u32 {
        const keys = p.down_keys orelse return p.down[p.down_off[e]..p.down_off[e + 1]];
        const k = std.sort.lowerBound(u32, keys, e, struct {
            fn order(x: u32, y: u32) std.math.Order {
                return std.math.order(x, y);
            }
        }.order);
        if (k == keys.len or keys[k] != e) return &.{};
        return p.down[p.down_off[k]..p.down_off[k + 1]];
    }
};

/// A hash map of the ownership checker. A key of whole words with no
/// padding (`std.meta.hasUniqueRepresentation`) is hashed by `wordsHash`;
/// any other by the standard library's auto hash. The auto hash is Wyhash
/// for every key, and in a safe build its calls were a tenth to a fifth of
/// the time of a walk to its budget (#3040). No result of the checker reads
/// the order of a table.
pub fn FastMap(comptime K: type, comptime V: type) type {
    return std.HashMapUnmanaged(K, V, FastCtx(K), std.hash_map.default_max_load_percentage);
}

/// The context of `FastMap`.
pub fn FastCtx(comptime K: type) type {
    if (comptime !(std.meta.hasUniqueRepresentation(K) and @sizeOf(K) % 4 == 0 and @sizeOf(K) != 0)) return std.hash_map.AutoContext(K);
    return struct {
        pub fn hash(_: @This(), k: K) u64 {
            return wordsHash(std.mem.asBytes(&k));
        }
        pub fn eql(_: @This(), a: K, b: K) bool {
            return std.mem.eql(u8, std.mem.asBytes(&a), std.mem.asBytes(&b));
        }
    };
}

/// A hash of `bytes`, whole words of 4 bytes: a multiply and a turn for
/// each, then a mix.
pub fn wordsHash(bytes: anytype) u64 {
    const n = @typeInfo(@TypeOf(bytes)).pointer.child;
    const len = @typeInfo(n).array.len;
    const k: u64 = 0x9E3779B97F4A7C15;
    var h: u64 = 0x243F6A8885A308D3;
    comptime var i = 0;
    inline while (i < len) : (i += 4) {
        const w: u64 = if (i + 8 <= len) std.mem.readInt(u64, bytes[i..][0..8], .little) else std.mem.readInt(u32, bytes[i..][0..4], .little);
        h = std.math.rotl(u64, (h ^ w) *% k, 29);
        if (i + 8 <= len) i += 4;
    }
    h ^= h >> 32;
    h *%= 0xD6E8FEB86659FD93;
    return h ^ (h >> 29);
}

const LocKey = struct { parent: u32, label: u64 };
const ProjKey = struct { place: u32, step: u32 };
const PathKey = struct { parent: u32, step: u32 };
const CoverKey = struct { sig: u32, of: u32 };
const EntryKey = struct { layout: u32, loc: u32 };

/// The units of one lookup in a hash table of the walk or of the location
/// table (kernel §8): a lookup costs about four elements compared.
pub const lookup_units = 4;

/// The units of a scan or a copy of `n` words in a row (kernel §8): one, and
/// one for each four words. A word of a run costs about a quarter of an
/// element that a walk visits, measured on the corpus (research report 130).
pub fn scanUnits(n: usize) u64 {
    return 1 + n / 4;
}

/// A layout of at most this many entries is searched by a scan (`indexOf`).
const small_layout = 16;

pub const Path = struct {
    parent: u32,
    step: u32,
    place: PlaceId,
    depth: u32,
    /// Per entry of `place`'s layout: the entry of the root's layout.
    to_root: []const u32,
};

/// A column by location of values that one pass sets: each slot holds the
/// pass's generation beside its value, so a new pass forgets the last one
/// with no clearing, and a lookup is an index, not a hash.
pub const Stamped = struct {
    items: std.ArrayList([2]u32) = .empty,
    gen: u32 = 0,

    /// A new pass over locations `0 .. n`.
    pub fn begin(s: *Stamped, gpa: Allocator, n: usize) Allocator.Error!void {
        s.gen += 1;
        if (s.items.items.len < n) try s.items.appendNTimes(gpa, .{ 0, 0 }, n - s.items.items.len);
    }

    pub fn get(s: *const Stamped, x: u32) ?u32 {
        if (x >= s.items.items.len) return null;
        const e = s.items.items[x];
        return if (e[0] == s.gen) e[1] else null;
    }

    pub fn put(s: *Stamped, x: u32, v: u32) void {
        s.items.items[x] = .{ s.gen, v };
    }
};

pub const Table = struct {
    gpa: Allocator,
    arena: Allocator,
    places: *Place.Table,

    loc_parent: std.ArrayList(u32) = .empty,
    loc_label: std.ArrayList(u64) = .empty,
    loc_summary: std.ArrayList(bool) = .empty,
    loc_depth: std.ArrayList(u32) = .empty,
    /// Per location: the location above its first label of a deep level,
    /// or `none` (`deepEntry`), made with the location: no climb reads it.
    loc_deep: std.ArrayList(u32) = .empty,
    /// Scratch columns by location for one pass each (`Stamped`): `cover`'s
    /// climb keeps its answers in one (`coverAbove`), `Frame.cellTree` the
    /// node of each location of its trie in the other.
    climb_marks: Stamped = .{},
    tree_marks: Stamped = .{},
    /// Per location: the layout in build that has an entry there (`build_gen`) and the entry's index,
    /// so that `addEntry` finds a location of the layout in one step.
    entry_of: std.ArrayList([2]u32) = .empty,
    build_gen: u32 = 0,
    loc_index: FastMap(LocKey, u32) = .empty,

    /// Each layout's entries, in `arena`: a slice of them stays good while the table grows.
    layouts: std.ArrayList([]const Entry) = .empty,
    /// Per layout of a place, per entry: the steps of one path from the place to a cell there
    /// (`repSteps`).
    reps: std.ArrayList(Reps) = .empty,
    /// Per place: its layout, or `none` while not built.
    layout_of: std.ArrayList(u32) = .empty,

    projs: std.ArrayList(*const Proj) = .empty,
    proj_index: FastMap(ProjKey, u32) = .empty,

    paths: std.ArrayList(Path) = .empty,
    path_index: FastMap(PathKey, u32) = .empty,
    /// Per place: its root path, or `none`.
    path_root: std.ArrayList(u32) = .empty,

    covers: FastMap(CoverKey, []const u32) = .empty,
    /// `holeBelow`'s answer for each place, a column by place: 0 not asked, 1 no, 2 yes.
    hole_memo: std.ArrayList(u8) = .empty,
    /// `familyBelow`'s answer for each place, as `hole_memo`.
    family_memo: std.ArrayList(u8) = .empty,
    /// The one place of every type variable (`Check.Mod.var_place`): any
    /// other `var` place is a family's payload or a knot (`familyBelow`).
    plain_var: u32 = none,
    /// Per layout: the place it is the layout of, or `none` (a layout a
    /// contract of another module was read into, the empty and the over layout).
    layout_place: std.ArrayList(u32) = .empty,
    /// `placeAt`'s answer for each (place, location) asked, `none` for no place.
    place_at_memo: FastMap([2]u32, u32) = .empty,
    /// Per pair of layouts, `holes`' answer.
    coarse: FastMap(CoverKey, ?*const Holes) = .empty,
    /// The entry of a location in a layout of more than `small_layout`
    /// entries, by layout and location (`indexOf`): a lookup is one step,
    /// not a scan of the layout.
    entry_index: FastMap(EntryKey, u32) = .empty,
    /// The units of work that the table did so far (kernel §8): each step a
    /// layout's visit takes, each entry of a projection, a path and a call
    /// map it builds, and each location a call map's search climbs. The
    /// module's budget counts them with the walks' (`Check.Mod.overBudget`).
    units: u64 = 0,
    /// Safe builds: the depth of the checks in progress that count no work
    /// (kernel §9, `Check.Mod.quiet`). Such a check reads only what the
    /// walk built: an entry it built would make the walk's own lookup of it
    /// later a free one, which a release build, with no check, counts.
    no_fill: u32 = 0,
    empty_layout: u32 = none,
    /// The layout of a place whose type has more locations than
    /// `max_layout_entries`: one summary location of a type variable. A walk
    /// that meets it authorises no write (`over`, `Check.checkModule`).
    over_layout: u32 = none,
    /// The places whose layout was cut to `over_layout`, by place: the loud
    /// limit of kernel §8. Never a silent cut.
    over: std.ArrayList(PlaceId) = .empty,

    pub fn init(gpa: Allocator, arena: Allocator, places: *Place.Table) Allocator.Error!Table {
        var t: Table = .{ .gpa = gpa, .arena = arena, .places = places };
        // Location 0 is the empty path.
        try t.loc_parent.append(gpa, none);
        try t.loc_label.append(gpa, 0);
        try t.loc_summary.append(gpa, false);
        try t.loc_depth.append(gpa, 0);
        try t.loc_deep.append(gpa, none);
        t.empty_layout = try t.addLayout(&.{});
        return t;
    }

    pub fn deinit(t: *Table) void {
        const gpa = t.gpa;
        t.hole_memo.deinit(gpa);
        t.family_memo.deinit(gpa);
        t.layout_place.deinit(gpa);
        t.place_at_memo.deinit(gpa);
        t.loc_parent.deinit(gpa);
        t.loc_label.deinit(gpa);
        t.loc_summary.deinit(gpa);
        t.loc_depth.deinit(gpa);
        t.loc_deep.deinit(gpa);
        t.climb_marks.items.deinit(gpa);
        t.tree_marks.items.deinit(gpa);
        t.entry_of.deinit(gpa);
        t.loc_index.deinit(gpa);
        t.layouts.deinit(gpa);
        t.reps.deinit(gpa);
        t.layout_of.deinit(gpa);
        t.projs.deinit(gpa);
        t.proj_index.deinit(gpa);
        t.paths.deinit(gpa);
        t.path_index.deinit(gpa);
        t.path_root.deinit(gpa);
        t.covers.deinit(gpa);
        t.coarse.deinit(gpa);
        t.entry_index.deinit(gpa);
        t.over.deinit(gpa);
    }

    /// Safe builds: the table is about to build an entry (a location, a
    /// layout, a projection, a path, a map, a memo's answer); no check that
    /// counts no work may (`no_fill`).
    fn building(t: *const Table) void {
        if (std.debug.runtime_safety and t.no_fill != 0) std.debug.panic("ownership: a check that counts no work built an entry of the location table (kernel §9)", .{});
    }

    // ---- the location trie ---------------------------------------------------

    pub fn extend(t: *Table, parent: u32, label: Label) Allocator.Error!u32 {
        const got = try t.loc_index.getOrPut(t.gpa, .{ .parent = parent, .label = label.word() });
        if (got.found_existing) return got.value_ptr.*;
        t.building();
        const id: u32 = @intCast(t.loc_parent.items.len);
        got.value_ptr.* = id;
        try t.loc_parent.append(t.gpa, parent);
        try t.loc_label.append(t.gpa, label.word());
        try t.loc_summary.append(t.gpa, t.loc_summary.items[parent] or label.cyc or label.kind == .elem or label.kind == .member or label.kind == .row);
        try t.loc_depth.append(t.gpa, t.loc_depth.items[parent] + 1);
        const pd = t.loc_deep.items[parent];
        try t.loc_deep.append(t.gpa, if (pd != none) pd else if (label.cyc) parent else none);
        return id;
    }

    /// Whether no value has a cell at both locations `a` and `b` of one
    /// place: their paths part below one position, one value and not a
    /// summary, at two constructors of its type (`#Editing.0`, `#Saving.0`),
    /// and the value there is one of them (kernel §4.4, *One constructor of
    /// a value at a time*). Two arguments of one constructor, two fields and
    /// a location above the other are not apart so. The climb is the
    /// caller's work, at most the depth of the two (kernel §8).
    pub fn exclusive(t: *const Table, a: u32, b: u32) bool {
        if (a == b or a >= t.loc_parent.items.len or b >= t.loc_parent.items.len) return false;
        var x = a;
        var y = b;
        while (t.loc_depth.items[x] > t.loc_depth.items[y]) x = t.loc_parent.items[x];
        while (t.loc_depth.items[y] > t.loc_depth.items[x]) y = t.loc_parent.items[y];
        if (x == y) return false;
        while (t.loc_parent.items[x] != t.loc_parent.items[y]) {
            x = t.loc_parent.items[x];
            y = t.loc_parent.items[y];
        }
        if (t.loc_summary.items[t.loc_parent.items[x]]) return false;
        const lx: Label = @bitCast(t.loc_label.items[x]);
        const ly: Label = @bitCast(t.loc_label.items[y]);
        if (lx.kind != .ctor_arg or ly.kind != .ctor_arg or lx.cyc or ly.cyc or lx.head != ly.head) return false;
        return lx.payload >> 12 != ly.payload >> 12;
    }

    /// `extend`, when the location exists already.
    pub fn find(t: *const Table, parent: u32, label: u64) ?u32 {
        return t.loc_index.get(.{ .parent = parent, .label = label });
    }

    /// Whether location `a` is `b` or above it.
    pub fn isPrefix(t: *const Table, a: u32, b: u32) bool {
        const da = t.loc_depth.items[a];
        var x = b;
        while (t.loc_depth.items[x] > da) x = t.loc_parent.items[x];
        return x == a;
    }

    /// The labels of `loc`, from the root.
    pub fn labels(t: *const Table, loc: u32, out: *std.ArrayList(u64), gpa: Allocator) Allocator.Error!void {
        const at = out.items.len;
        var x = loc;
        while (x != 0) : (x = t.loc_parent.items[x]) try out.append(gpa, t.loc_label.items[x]);
        std.mem.reverse(u64, out.items[at..]);
    }

    /// `prefix` followed by the labels of `loc`.
    pub fn concat(t: *Table, prefix: u32, loc: u32) Allocator.Error!u32 {
        if (loc == 0) return prefix;
        if (prefix == 0) return loc;
        const up = try t.concat(prefix, t.loc_parent.items[loc]);
        return t.extend(up, @bitCast(t.loc_label.items[loc]));
    }

    /// The location above `loc`'s first label of a deep level, or `none` when it has no such label.
    fn deepEntry(t: *const Table, loc: u32) u32 {
        return t.loc_deep.items[loc];
    }

    // ---- layouts ---------------------------------------------------------------

    pub fn addLayout(t: *Table, es: []const Entry) Allocator.Error!u32 {
        t.building();
        const id: u32 = @intCast(t.layouts.items.len);
        try t.layouts.append(t.gpa, try t.arena.dupe(Entry, es));
        try t.reps.append(t.gpa, .{});
        try t.layout_place.append(t.gpa, none);
        t.units +|= es.len;
        if (es.len > small_layout) for (es, 0..) |e, i| try t.entry_index.put(t.gpa, .{ .layout = id, .loc = e.loc }, @intCast(i));
        return id;
    }

    /// The index of location `loc` in layout `id`, or `none`.
    pub fn indexOf(t: *const Table, id: u32, loc: u32) u32 {
        const es = t.layouts.items[id];
        if (es.len <= small_layout) return indexOfLoc(es, loc);
        return t.entry_index.get(.{ .layout = id, .loc = loc }) orelse none;
    }

    pub fn layoutEntries(t: *const Table, id: u32) []const Entry {
        return t.layouts.items[id];
    }

    fn objectKind(k: Place.Kind) ?Kind {
        return switch (k) {
            .list => .list,
            .@"var" => .@"var",
            .closure => .closure,
            .@"opaque", .host, .dict => .@"opaque",
            .ref => .cell,
            .record, .tuple, .ctor, .cross => null,
        };
    }

    fn stepLabel(t: *const Table, from: PlaceId, s: Step, cyc: bool) Label {
        const head = t.places.head(from);
        return switch (s.kind) {
            .field => .{ .kind = .field, .payload = @intCast(s.payload & 0x7ffffff), .cyc = cyc, .head = 0 },
            .index => .{ .kind = .index, .payload = @intCast(s.payload & 0x7ffffff), .cyc = cyc, .head = 0 },
            .ctor_arg => blk: {
                const ca = t.places.ctorArgOf(s);
                break :blk .{ .kind = .ctor_arg, .payload = @intCast(((ca[0] & 0x7fff) << 12) | (ca[1] & 0xfff)), .cyc = cyc, .head = head };
            },
            .elem => .{ .kind = .elem, .payload = 0, .cyc = cyc, .head = 0 },
            .contents => .{ .kind = .contents, .payload = 0, .cyc = cyc, .head = 0 },
            .env => .{ .kind = .env, .payload = 0, .cyc = cyc, .head = 0 },
            .slot => .{ .kind = .slot, .payload = @intCast(s.payload & 0x7ffffff), .cyc = cyc, .head = head },
            .row, .level => .{ .kind = .row, .payload = 0, .cyc = cyc, .head = 0 },
        };
    }

    /// Safe builds (kernel §9, `Frame.checkPlaced`): whether the place that
    /// `loc`'s labels reach from `place`, step by step, holds no cell:
    /// true where a place on the way holds none at or below it (`holds` is
    /// empty: `Maybe Int` where the reading has `Maybe (List a)`'s list), or
    /// where the path names a slot, a row or a member of a cycle's deep
    /// level, which other rules read (`slotsLost`, `cover`: a closed record
    /// holds no field beyond those it names); false where `place` does not
    /// have a step of it, or it reaches a place that holds a cell. It reads
    /// the place graph only, and counts no work.
    pub fn emptyAlong(t: *const Table, place: PlaceId, loc: u32, gpa: Allocator) Allocator.Error!bool {
        var ls: std.ArrayList(u64) = .empty;
        defer ls.deinit(gpa);
        try t.labels(loc, &ls, gpa);
        return t.emptyAlongLabels(place, ls.items, false);
    }

    /// `emptyAlong` of a path given as labels. With `cast` (a reader that
    /// asks whether a type of a value says it can hold no cell where another
    /// reading has one, `Frame.pairedLeaves`), a slot, a row, a deep level
    /// and a wide place on the way say nothing (false), and a step the place
    /// does not have says that it holds none (true).
    pub fn emptyAlongLabels(t: *const Table, place: PlaceId, ls: []const u64, cast: bool) bool {
        var p = place;
        for (ls) |w| {
            const l: Label = @bitCast(w);
            if (t.places.holds(p).isEmpty()) return true;
            if (l.cyc or l.kind == .fslot or l.kind == .member or l.kind == .row) return !cast;
            if (cast and (t.places.kind(p) == .@"var" or t.places.kind(p) == .@"opaque" or t.places.kind(p) == .host)) return false;
            const st = t.places.steps(p);
            const next = for (st.steps, st.children) |s, c| {
                if (s.kind == .level) continue;
                const sl = t.stepLabel(p, s, false);
                if (sl.kind == l.kind and sl.payload == l.payload) break c;
            } else return cast;
            p = next;
        }
        return t.places.holds(p).isEmpty();
    }

    /// The step of `place` that the label `w` of a location names, as
    /// `placeAtWalk` finds it (and of the same type, where the label names
    /// one: a constructor's argument, an opaque type's slot), or `null` (a
    /// slot of a record, a row, a member or a step of a cycle's deep level,
    /// or a label `place` has no step for). Counted.
    pub fn stepOf(t: *Table, place: PlaceId, w: u64) ?Step {
        const l: Label = @bitCast(w);
        if (l.cyc or l.kind == .fslot or l.kind == .member or l.kind == .row) return null;
        const st = t.places.steps(place);
        t.units +|= st.steps.len;
        for (st.steps) |s| {
            if (s.kind == .level) continue;
            const sl = t.stepLabel(place, s, false);
            if (sl.kind == l.kind and sl.payload == l.payload and sl.head == l.head) return s;
        }
        return null;
    }

    /// The place that `loc`'s labels reach from `place`, step by step, or
    /// null where `place` has no step of it, or the path names a slot, a row
    /// or a member of a cycle's deep level, which no place step names.
    /// Each answer is kept (`place_at_memo`); a walk of the labels is counted.
    pub fn placeAt(t: *Table, place: PlaceId, loc: u32) Allocator.Error!?PlaceId {
        const key: [2]u32 = .{ place.int(), loc };
        if (t.place_at_memo.get(key)) |hit| return if (hit == none) null else @fromBackingInt(hit);
        const got = try t.placeAtWalk(place, loc);
        t.building();
        try t.place_at_memo.put(t.gpa, key, if (got) |g| g.int() else none);
        return got;
    }

    fn placeAtWalk(t: *Table, place: PlaceId, loc: u32) Allocator.Error!?PlaceId {
        var ls: std.ArrayList(u64) = .empty;
        defer ls.deinit(t.gpa);
        try t.labels(loc, &ls, t.gpa);
        t.units +|= scanUnits(ls.items.len);
        var p = place;
        for (ls.items) |w| {
            const l: Label = @bitCast(w);
            if (l.cyc or l.kind == .fslot or l.kind == .member or l.kind == .row) return null;
            const st = t.places.steps(p);
            t.units +|= st.steps.len;
            p = for (st.steps, st.children) |s, c| {
                if (s.kind == .level) continue;
                const sl = t.stepLabel(p, s, false);
                if (sl.kind == l.kind and sl.payload == l.payload) break c;
            } else return null;
        }
        return p;
    }

    /// Whether `place` has a part of no location at or below it: a place on
    /// the way that holds no cell (`Int`, `⊤`, `String`, `Maybe Int`'s
    /// argument, a record's `Int` field, `List Int`'s elements), before a
    /// type variable or an opaque type, which is a wide place and holds
    /// whatever is below it. A value read at `place` through a cast can hold
    /// a cell at such a part, where a reader finds `outside` (kernel §3.4,
    /// research report 150). It reads the place graph; a cycle is visited
    /// once, and each place's answer is kept.
    pub fn holeBelow(t: *Table, place: PlaceId) Allocator.Error!bool {
        const pi = place.int();
        if (pi < t.hole_memo.items.len and t.hole_memo.items[pi] != 0) return t.hole_memo.items[pi] == 2;
        var seen = try std.DynamicBitSetUnmanaged.initEmpty(t.gpa, t.places.count());
        defer seen.deinit(t.gpa);
        const b = try t.holeWalk(place, &seen);
        t.building();
        if (pi >= t.hole_memo.items.len) try t.hole_memo.appendNTimes(t.gpa, 0, @as(usize, t.places.count()) + 1 - t.hole_memo.items.len);
        t.hole_memo.items[pi] = if (b) 2 else 1;
        return b;
    }

    fn holeWalk(t: *Table, p: PlaceId, seen: *std.DynamicBitSetUnmanaged) Allocator.Error!bool {
        if (t.places.holds(p).isEmpty()) return true;
        switch (t.places.kind(p)) {
            // A wide place: it holds every cell below it.
            .@"var", .@"opaque", .host => return false,
            .record, .tuple, .ctor, .list, .dict, .ref, .closure, .cross => {},
        }
        if (p.int() >= seen.capacity()) try seen.resize(t.gpa, @as(usize, t.places.count()) + 1, false);
        if (seen.isSet(p.int())) return false;
        seen.set(p.int());
        const st = t.places.steps(p);
        t.units +|= 1 + st.steps.len;
        for (st.steps, st.children) |s, c| {
            if (s.kind == .level) continue;
            if (try t.holeWalk(c, seen)) return true;
        }
        return false;
    }

    /// Whether layout `id` is the layout of a place with no family below it
    /// (`cover`): a layout no place was read into says nothing, and is not.
    fn regularLayout(t: *Table, id: u32) Allocator.Error!bool {
        if (id >= t.layout_place.items.len) return false;
        const p = t.layout_place.items[id];
        if (p == none) return false;
        return !try t.familyBelow(@fromBackingInt(p));
    }

    /// Whether a family's payload, or a knot of a type with no name, is at or
    /// below `place`: a `var` place that is not the one place of every type
    /// variable (`plain_var`), or one with a step (`ownership-v2.md` §2.1, *A
    /// family*). A cycle is visited once, and each place's answer is kept.
    fn familyBelow(t: *Table, place: PlaceId) Allocator.Error!bool {
        const pi = place.int();
        if (pi < t.family_memo.items.len and t.family_memo.items[pi] != 0) return t.family_memo.items[pi] == 2;
        var seen = try std.DynamicBitSetUnmanaged.initEmpty(t.gpa, t.places.count());
        defer seen.deinit(t.gpa);
        const b = try t.familyWalk(place, &seen);
        t.building();
        if (pi >= t.family_memo.items.len) try t.family_memo.appendNTimes(t.gpa, 0, @as(usize, t.places.count()) + 1 - t.family_memo.items.len);
        t.family_memo.items[pi] = if (b) 2 else 1;
        return b;
    }

    fn familyWalk(t: *Table, p: PlaceId, seen: *std.DynamicBitSetUnmanaged) Allocator.Error!bool {
        if (p.int() >= seen.capacity()) try seen.resize(t.gpa, @as(usize, t.places.count()) + 1, false);
        if (seen.isSet(p.int())) return false;
        seen.set(p.int());
        const st = t.places.steps(p);
        t.units +|= 1 + st.steps.len;
        if (t.places.kind(p) == .@"var" and (p.int() != t.plain_var or st.steps.len != 0)) return true;
        for (st.children) |c| if (try t.familyWalk(c, seen)) return true;
        return false;
    }

    /// `holeBelow` of the place that `loc` names from `place`; a path that
    /// names no place (a slot, a row, a deep level, a step `place` does not
    /// have) is a hole: nothing says what is there.
    pub fn holeAt(t: *Table, place: PlaceId, loc: u32) Allocator.Error!bool {
        const p = (try t.placeAt(place, loc)) orelse return true;
        return t.holeBelow(p);
    }

    fn memberLabel(t: *const Table, m: PlaceId, k: Kind) Label {
        return .{ .kind = .member, .payload = @backingInt(k), .cyc = true, .head = t.places.head(m) };
    }

    /// The paths of a layout's entries, each the path of a step above it
    /// and one step more: `at[e]` is entry `e`'s last step in `nodes`, and
    /// each node is `(the node above it or none, its step)`. An entry `d`
    /// deep shares the steps above it with the entries beside it, so a
    /// layout holds a node for each step that its visit took, not a copy of
    /// each entry's path: a cell nested `n` deep in one expression held
    /// about n³/6 words in its `n` layouts (#2986).
    pub const Reps = struct {
        nodes: []const [2]u32 = &.{},
        at: []const u32 = &.{},
    };

    /// The steps of entry `e`'s path in layout `id`, appended to `out` from the place down.
    fn repSteps(t: *const Table, id: u32, e: usize, out: *std.ArrayList(u32)) Allocator.Error!void {
        const r = t.reps.items[id];
        const from = out.items.len;
        var x = r.at[e];
        while (x != none) : (x = r.nodes[x][0]) try out.append(t.gpa, r.nodes[x][1]);
        std.mem.reverse(u32, out.items[from..]);
    }

    const Building = struct {
        out: std.ArrayList(Entry) = .empty,
        /// The type has more than `max_layout_entries` locations: the visit stops.
        over: bool = false,
        /// Per entry of `out`: its path's last node of `rep_nodes` (`Reps`).
        rep_at: std.ArrayList(u32) = .empty,
        rep_nodes: std.ArrayList([2]u32) = .empty,
        /// The steps from the root to the place in work, and the node of
        /// `rep_nodes` of each, made when an entry below it is added.
        steps: std.ArrayList(u32) = .empty,
        step_nodes: std.ArrayList(u32) = .empty,
        /// The places of the cycle in work that the path is on.
        on_path: std.ArrayList(u32) = .empty,
        /// `(scc, entry prefix)` pairs whose deep level is done, and its members.
        seen_scc: std.ArrayList([2]u32) = .empty,
        members: std.ArrayList(u32) = .empty,

        fn push(b: *Building, gpa: Allocator, step: u32) Allocator.Error!void {
            try b.steps.append(gpa, step);
            try b.step_nodes.append(gpa, none);
        }

        fn pop(b: *Building) void {
            _ = b.steps.pop();
            _ = b.step_nodes.pop();
        }

        /// The node of the path in work, each step's made once.
        fn pathNode(b: *Building, gpa: Allocator) Allocator.Error!u32 {
            var k = b.steps.items.len;
            while (k > 0 and b.step_nodes.items[k - 1] == none) k -= 1;
            const reused = k;
            while (k < b.steps.items.len) : (k += 1) {
                const up = if (k == 0) none else b.step_nodes.items[k - 1];
                b.step_nodes.items[k] = @intCast(b.rep_nodes.items.len);
                try b.rep_nodes.append(gpa, .{ up, b.steps.items[k] });
            }
            const top = if (k == 0) none else b.step_nodes.items[k - 1];
            // Safe builds: the node's path is the path in work. Only `push`
            // and `pop` change the steps, and each node of the reused prefix
            // was checked here when it was made, so the nodes made now and
            // the one they hang from are checked. A walk of the whole path
            // cost its depth at each entry: the layouts of a record nested
            // 4 095 deep took 40 s in a safe build.
            if (std.debug.runtime_safety) {
                for ((if (reused == 0) 0 else reused - 1)..b.steps.items.len) |i| {
                    const x = b.step_nodes.items[i];
                    std.debug.assert(b.rep_nodes.items[x][1] == b.steps.items[i]);
                    std.debug.assert(b.rep_nodes.items[x][0] == if (i == 0) none else b.step_nodes.items[i - 1]);
                }
            }
            return top;
        }

        fn deinit(b: *Building, gpa: Allocator) void {
            b.out.deinit(gpa);
            b.rep_at.deinit(gpa);
            b.rep_nodes.deinit(gpa);
            b.steps.deinit(gpa);
            b.step_nodes.deinit(gpa);
            b.on_path.deinit(gpa);
            b.seen_scc.deinit(gpa);
            b.members.deinit(gpa);
        }
    };

    /// The layout of `place`: every location at and below it.
    pub fn layoutOf(t: *Table, place: PlaceId) Allocator.Error!u32 {
        const pi = place.int();
        if (pi >= t.layout_of.items.len) try t.layout_of.appendNTimes(t.gpa, none, @as(usize, t.places.count()) + 1 - t.layout_of.items.len);
        const have = t.layout_of.items[pi];
        if (have != none) return have;
        t.building();
        if (t.places.holds(place).isEmpty()) {
            t.layout_of.items[pi] = t.empty_layout;
            return t.empty_layout;
        }
        var b: Building = .{};
        defer b.deinit(t.gpa);
        t.build_gen += 1;
        try t.visit(&b, place, 0);
        var id = t.empty_layout;
        if (b.over) {
            // The loud limit (kernel §8): never a cut toward "holds nothing".
            if (t.over_layout == none) {
                t.over_layout = try t.addLayout(&.{.{ .loc = 0, .kind = .@"var", .single = false }});
                t.reps.items[t.over_layout] = .{ .at = try t.arena.dupe(u32, &.{none}) };
            }
            id = t.over_layout;
            try t.over.append(t.gpa, place);
        } else if (b.out.items.len != 0) {
            id = try t.addLayout(b.out.items);
            t.reps.items[id] = .{ .nodes = try t.arena.dupe([2]u32, b.rep_nodes.items), .at = try t.arena.dupe(u32, b.rep_at.items) };
            t.layout_place.items[id] = pi;
        }
        t.layout_of.items[pi] = id;
        return id;
    }

    fn addEntry(t: *Table, b: *Building, loc: u32, kind: Kind) Allocator.Error!void {
        if (b.over) return;
        if (loc >= t.entry_of.items.len) try t.entry_of.appendNTimes(t.gpa, .{ 0, 0 }, t.loc_parent.items.len - t.entry_of.items.len);
        const slot = &t.entry_of.items[loc];
        if (slot[0] == t.build_gen) {
            const e = &b.out.items[slot[1]];
            // Two places at one location (the deep level of a cycle): the wider kind.
            if (e.kind != kind) e.kind = .@"var";
            return;
        }
        if (b.out.items.len == max_layout_entries) {
            b.over = true;
            return;
        }
        slot.* = .{ t.build_gen, @intCast(b.out.items.len) };
        t.units +|= scanUnits(b.steps.items.len);
        try b.out.append(t.gpa, .{ .loc = loc, .kind = kind, .single = !t.loc_summary.items[loc] });
        try b.rep_at.append(t.gpa, try b.pathNode(t.gpa));
    }

    /// The field slots of a record at `place`, at `loc` (kernel §11): one
    /// location for each field the place names, the cell that an update of
    /// that field writes. A field its row holds is the row's: the row's
    /// location, a type variable, names every object below it. In the deep
    /// level of a cycle (`cyc`) the slots of every record of the cycle that
    /// name one field are one summary location, which is the pessimistic
    /// side: two cells under one name.
    fn addSlots(t: *Table, b: *Building, place: PlaceId, loc: u32, cyc: bool) Allocator.Error!void {
        if (b.over or t.places.kind(place) != .record) return;
        const st = t.places.steps(place);
        t.units +|= st.steps.len * lookup_units;
        for (st.steps) |s| {
            if (s.kind != .field) continue;
            try b.push(t.gpa, slotRepWord(s.payload));
            try t.addEntry(b, try t.extend(loc, slotLabel(s.payload, cyc)), .field);
            b.pop();
        }
    }

    /// A place reached by a step that does not stay in a cycle: `loc` is its own location.
    fn visit(t: *Table, b: *Building, place: PlaceId, loc: u32) Allocator.Error!void {
        if (b.over or t.places.holds(place).isEmpty()) return;
        if (t.places.cyclic(place)) {
            const base = b.on_path.items.len;
            try b.on_path.append(t.gpa, place.int());
            try t.visitEntry(b, place, loc, loc, base);
            b.on_path.shrinkRetainingCapacity(base);
            return;
        }
        if (objectKind(t.places.kind(place))) |k| {
            try t.addEntry(b, loc, k);
            // A list's elements and a cell's contents are below it (kernel
            // §13); nothing is below a variable, a function or a foreign value.
            if (k != .list and k != .cell) return;
        }
        try t.addSlots(b, place, loc, false);
        const st = t.places.steps(place);
        // Each step extends a location: a lookup.
        t.units +|= st.steps.len * lookup_units;
        for (st.steps, st.children) |s, c| {
            if (s.kind == .level) continue;
            try b.push(t.gpa, s.word());
            try t.visit(b, c, try t.extend(loc, t.stepLabel(place, s, false)));
            b.pop();
        }
    }

    /// The entry level of a cycle entered at `entry`: `place` is on the path, at `loc`.
    fn visitEntry(t: *Table, b: *Building, place: PlaceId, loc: u32, entry: u32, base: usize) Allocator.Error!void {
        if (b.over) return;
        if (objectKind(t.places.kind(place))) |k| {
            try t.addEntry(b, loc, k);
            if (k != .list and k != .cell) return;
        }
        try t.addSlots(b, place, loc, false);
        const st = t.places.steps(place);
        t.units +|= st.steps.len * (lookup_units + scanUnits(b.on_path.items.len - base));
        for (st.steps, st.children) |s, c| {
            if (s.kind == .level) continue;
            try b.push(t.gpa, s.word());
            if (t.places.sameComponent(place, c)) {
                if (std.mem.indexOfScalar(u32, b.on_path.items[base..], c.int()) != null) {
                    // The path comes back: everything from here is the deep level.
                    try t.visitDeep(b, c, entry);
                } else {
                    try b.on_path.append(t.gpa, c.int());
                    try t.visitEntry(b, c, try t.extend(loc, t.stepLabel(place, s, false)), entry, base);
                    _ = b.on_path.pop();
                }
            } else try t.visit(b, c, try t.extend(loc, t.stepLabel(place, s, false)));
            b.pop();
        }
    }

    /// The deep level of the cycle of `place`, entered at the location `entry`: each member once.
    fn visitDeep(t: *Table, b: *Building, place: PlaceId, entry: u32) Allocator.Error!void {
        const scc = t.places.sccOf(place);
        t.units +|= scanUnits(b.seen_scc.items.len);
        for (b.seen_scc.items) |x| if (x[0] == scc and x[1] == entry) return;
        try b.seen_scc.append(t.gpa, .{ scc, entry });
        const mbase = b.members.items.len;
        try t.deepMember(b, place, entry, mbase);
        b.members.shrinkRetainingCapacity(mbase);
    }

    fn deepMember(t: *Table, b: *Building, m: PlaceId, entry: u32, mbase: usize) Allocator.Error!void {
        if (b.over) return;
        t.units +|= scanUnits(b.members.items.len - mbase);
        if (std.mem.indexOfScalar(u32, b.members.items[mbase..], m.int()) != null) return;
        try b.members.append(t.gpa, m.int());
        if (objectKind(t.places.kind(m))) |k| {
            try t.addEntry(b, try t.extend(entry, t.memberLabel(m, k)), k);
            if (k != .list and k != .cell) return;
        }
        try t.addSlots(b, m, entry, true);
        const st = t.places.steps(m);
        t.units +|= st.steps.len * lookup_units;
        for (st.steps, st.children) |s, c| {
            if (s.kind == .level) continue;
            try b.push(t.gpa, s.word());
            if (t.places.sameComponent(m, c)) {
                try t.deepMember(b, c, entry, mbase);
            } else try t.visit(b, c, try t.extend(entry, t.stepLabel(m, s, true)));
            b.pop();
        }
    }

    /// The location, in `root`'s layout, of the cell that the steps `steps` reach from `root`; null when they reach none.
    fn abstractPath(t: *Table, root: PlaceId, steps: []const u32) Allocator.Error!?u32 {
        var loc: u32 = 0;
        var cur = root;
        var on_path: std.ArrayList(u32) = .empty;
        defer on_path.deinit(t.gpa);
        var in_cycle = t.places.cyclic(root);
        var entry: u32 = 0;
        var deep = false;
        if (in_cycle) try on_path.append(t.gpa, root.int());
        for (steps) |w| {
            // A step: a child in the place graph, a location extended, a scan of the path.
            t.units +|= lookup_units + scanUnits(on_path.items.len);
            // A field slot ends a path (`addSlots`): the slot of the record at `cur`.
            if (isSlotRep(w)) {
                if (t.places.kind(cur) != .record) return null;
                const rank = Step.fromWord(w).payload & (slot_bit - 1);
                return try t.extend(if (deep) entry else loc, slotLabel(rank, deep));
            }
            const s = Step.fromWord(w);
            const next = t.places.child(cur, s) orelse return null;
            if (in_cycle and t.places.sameComponent(cur, next)) {
                if (!deep) {
                    if (std.mem.indexOfScalar(u32, on_path.items, next.int()) != null) {
                        deep = true;
                        loc = entry;
                    } else {
                        loc = try t.extend(loc, t.stepLabel(cur, s, false));
                        try on_path.append(t.gpa, next.int());
                    }
                }
            } else {
                loc = try t.extend(if (deep) entry else loc, t.stepLabel(cur, s, deep));
                deep = false;
                in_cycle = t.places.cyclic(next);
                entry = loc;
                on_path.clearRetainingCapacity();
                if (in_cycle) try on_path.append(t.gpa, next.int());
            }
            cur = next;
        }
        if (deep) {
            const k = objectKind(t.places.kind(cur)) orelse return null;
            return try t.extend(entry, t.memberLabel(cur, k));
        }
        return loc;
    }

    /// The location of `place`'s own cell in its own layout, or `none` when it is no object.
    pub fn selfLoc(t: *Table, place: PlaceId) Allocator.Error!u32 {
        _ = objectKind(t.places.kind(place)) orelse return none;
        return 0;
    }

    fn indexOfLoc(es: []const Entry, loc: u32) u32 {
        for (es, 0..) |e, i| if (e.loc == loc) return @intCast(i);
        return none;
    }

    // ---- projections -----------------------------------------------------------

    /// The step `s` out of `place`: the child's place and the two maps between
    /// the layouts. Null when the place has no such step.
    pub fn proj(t: *Table, place: PlaceId, s: Step) Allocator.Error!?*const Proj {
        const key: ProjKey = .{ .place = place.int(), .step = s.word() };
        if (t.proj_index.get(key)) |i| return if (i == none) null else t.projs.items[i];
        t.building();
        const child = t.places.child(place, s) orelse {
            try t.proj_index.put(t.gpa, key, none);
            return null;
        };
        const pl = try t.layoutOf(place);
        const cl = try t.layoutOf(child);
        const pn = t.layouts.items[pl].len;
        const cn = t.layouts.items[cl].len;
        const up = try t.arena.alloc(u32, cn);
        var steps: std.ArrayList(u32) = .empty;
        defer steps.deinit(t.gpa);
        for (0..cn) |j| {
            steps.clearRetainingCapacity();
            try steps.append(t.gpa, s.word());
            try t.repSteps(cl, j, &steps);
            const ploc = (try t.abstractPath(place, steps.items)) orelse {
                up[j] = none;
                continue;
            };
            up[j] = t.indexOf(pl, ploc);
        }
        var at: usize = 0;
        for (up) |u| {
            if (u != none) at += 1;
        }
        if (at *| 8 >= pn) {
            // The inverse: per entry of the parent, the child's entries there,
            // in the order of the child's entries (a counting sort).
            t.units +|= pn + cn;
            const down_off = try t.arena.alloc(u32, pn + 1);
            @memset(down_off, 0);
            for (up) |u| if (u != none) {
                down_off[u + 1] += 1;
            };
            for (1..pn + 1) |i| down_off[i] += down_off[i - 1];
            const n = down_off[pn];
            const down = try t.arena.alloc(u32, n);
            const fill = try t.gpa.alloc(u32, pn);
            defer t.gpa.free(fill);
            @memcpy(fill, down_off[0..pn]);
            for (up, 0..) |u, j| if (u != none) {
                down[fill[u]] = @intCast(j);
                fill[u] += 1;
            };
            const id: u32 = @intCast(t.projs.items.len);
            const pr = try t.arena.create(Proj);
            pr.* = .{ .child = child, .up = up, .down_keys = null, .down_off = down_off, .down = down };
            try t.projs.append(t.gpa, pr);
            try t.proj_index.put(t.gpa, key, id);
            return pr;
        }
        // Sparse: the parent's entries that a child's entry is at, and the
        // child's entries there, in the order of the child's entries (a sort
        // of the pairs; `Proj.down_keys`).
        var pairs: std.ArrayList([2]u32) = .empty;
        defer pairs.deinit(t.gpa);
        for (up, 0..) |u, j| if (u != none) try pairs.append(t.gpa, .{ u, @intCast(j) });
        std.mem.sort([2]u32, pairs.items, {}, struct {
            fn lt(_: void, x: [2]u32, y: [2]u32) bool {
                return x[0] < y[0] or (x[0] == y[0] and x[1] < y[1]);
            }
        }.lt);
        t.units +|= @min(1 + cn + pairs.items.len, pn + cn);
        const down = try t.arena.alloc(u32, pairs.items.len);
        var keys: std.ArrayList(u32) = .empty;
        var offs: std.ArrayList(u32) = .empty;
        for (pairs.items, 0..) |pj, i| {
            if (i == 0 or pairs.items[i - 1][0] != pj[0]) {
                try keys.append(t.arena, pj[0]);
                try offs.append(t.arena, @intCast(i));
            }
            down[i] = pj[1];
        }
        try offs.append(t.arena, @intCast(pairs.items.len));
        const id: u32 = @intCast(t.projs.items.len);
        const pr = try t.arena.create(Proj);
        pr.* = .{ .child = child, .up = up, .down_keys = keys.items, .down_off = offs.items, .down = down };
        try t.projs.append(t.gpa, pr);
        try t.proj_index.put(t.gpa, key, id);
        return pr;
    }

    // ---- paths -------------------------------------------------------------------

    pub fn pathRoot(t: *Table, place: PlaceId) Allocator.Error!u32 {
        const pi = place.int();
        if (pi >= t.path_root.items.len) try t.path_root.appendNTimes(t.gpa, none, @as(usize, t.places.count()) + 1 - t.path_root.items.len);
        if (t.path_root.items[pi] != none) return t.path_root.items[pi];
        t.building();
        const n = t.layouts.items[try t.layoutOf(place)].len;
        t.units +|= n;
        const ident = try t.arena.alloc(u32, n);
        for (ident, 0..) |*x, i| x.* = @intCast(i);
        const id: u32 = @intCast(t.paths.items.len);
        try t.paths.append(t.gpa, .{ .parent = none, .step = 0, .place = place, .depth = 0, .to_root = ident });
        t.path_root.items[pi] = id;
        return id;
    }

    /// `path` extended by step `s`, or null when its place has no such step.
    pub fn pathExtend(t: *Table, path: u32, s: Step) Allocator.Error!?u32 {
        const key: PathKey = .{ .parent = path, .step = s.word() };
        if (t.path_index.get(key)) |i| return if (i == none) null else i;
        t.building();
        const p = t.paths.items[path];
        const pr = (try t.proj(p.place, s)) orelse {
            try t.path_index.put(t.gpa, key, none);
            return null;
        };
        t.units +|= pr.up.len;
        const to_root = try t.arena.alloc(u32, pr.up.len);
        for (to_root, pr.up) |*x, u| x.* = if (u == none) none else p.to_root[u];
        const id: u32 = @intCast(t.paths.items.len);
        try t.paths.append(t.gpa, .{ .parent = path, .step = s.word(), .place = pr.child, .depth = p.depth + 1, .to_root = to_root });
        try t.path_index.put(t.gpa, key, id);
        return id;
    }

    /// Whether one of the two paths is a prefix of the other.
    pub fn comparable(t: *const Table, a: u32, b: u32) bool {
        if (a == b) return true;
        var x = a;
        var y = b;
        const da = t.paths.items[x].depth;
        const db = t.paths.items[y].depth;
        if (da > db) {
            while (t.paths.items[x].depth > db) x = t.paths.items[x].parent;
        } else {
            while (t.paths.items[y].depth > da) y = t.paths.items[y].parent;
        }
        return x == y;
    }

    /// Whether path `a` is `b` or above it.
    pub fn pathPrefix(t: *const Table, a: u32, b: u32) bool {
        const da = t.paths.items[a].depth;
        var y = b;
        if (t.paths.items[y].depth < da) return false;
        while (t.paths.items[y].depth > da) y = t.paths.items[y].parent;
        return y == a;
    }

    /// Whether the cells at location `b` are cells at location `a` or below
    /// it, where the two are locations of two readings of one type position:
    /// `a` is `b` or above it, and a `row` label of `a` stands for each field
    /// label at its place (a record keeps in its row the fields it does not
    /// name). On the side of "yes": a row is read as holding every field,
    /// named or not. Never used to say that two locations are apart.
    pub fn within(t: *const Table, a: u32, b: u32) bool {
        const da = t.loc_depth.items[a];
        var y = b;
        if (t.loc_depth.items[y] < da) return false;
        while (t.loc_depth.items[y] > da) y = t.loc_parent.items[y];
        var x = a;
        while (x != y) {
            const lx: Label = @bitCast(t.loc_label.items[x]);
            const ly: Label = @bitCast(t.loc_label.items[y]);
            if (lx.word() != ly.word() and !(lx.kind == .row and (ly.kind == .field or ly.kind == .row or ly.kind == .fslot))) return false;
            x = t.loc_parent.items[x];
            y = t.loc_parent.items[y];
        }
        return true;
    }

    // ---- the call map ----------------------------------------------------------

    /// Whether the signature's layout `sig` reads the region at or below the
    /// location `entry`, where a deep level starts, through a type variable
    /// or a row. If it does not, the type there is concrete: the caller's type
    /// is the same type, with the same cycles and the same cells at each deep
    /// location, and a label path names one set of cells in both. If it does,
    /// a type argument can name the container again, at that variable or in a
    /// cycle nested below it, and one deep location of the caller can hold
    /// cells the signature names at several entries. No sample path decides
    /// that, since a location can stand for several places: so it is the
    /// pessimistic answer, and no match inside the deep level stands.
    fn cycleWider(t: *Table, sig: u32, entry: u32) bool {
        t.units +|= t.layoutEntries(sig).len;
        for (t.layoutEntries(sig)) |s| if (s.kind == .@"var" and t.isPrefix(entry, s.loc)) return true;
        return false;
    }

    /// Per entry `j` of `view`: `above`, the entry of `of` that holds its
    /// cells when it is a wide entry strictly above `j`'s location (a
    /// `Js.Value` read as a list of records, a type variable of a folded
    /// payload), or `none`; and `read`, that entry where the call map
    /// `cover(view, of)` puts it at another entry of `view`, so that a
    /// reading through the map alone finds none of `j`'s cells. Null when
    /// no entry has one. A reading of a value of layout `of` at `j` reads
    /// `read[j]` too (the fallback is all of the wide entry), and where `j` is
    /// a summary location its cells are no single place: the wide entry
    /// cannot say which of them are at two of its places (kernel §3.4, §4.1,
    /// §4.4). Kept for each pair; it costs the two maps (kernel §8).
    pub fn holes(t: *Table, view: u32, of: u32) Allocator.Error!?*const Holes {
        if (view == of) return null;
        const key: CoverKey = .{ .sig = view, .of = of };
        if (t.coarse.get(key)) |x| return x;
        t.building();
        const ves = t.layoutEntries(view);
        const oes = t.layoutEntries(of);
        // Per entry of `view`, the entry of `of` that holds its cells; and
        // per entry of `of`, the entry of `view` that a reading puts it at.
        const up = try t.cover(of, view);
        const down = try t.cover(view, of);
        t.units +|= scanUnits(up.len);
        var x: ?*Holes = null;
        for (ves, up, 0..) |ve, k, j| if (k < all and oes[k].kind.wide() and oes[k].loc != ve.loc) {
            const h = x orelse blk: {
                const h = try t.arena.create(Holes);
                const read = try t.arena.alloc(u32, ves.len);
                const above = try t.arena.alloc(u32, ves.len);
                @memset(read, none);
                @memset(above, none);
                h.* = .{ .read = read, .above = above };
                x = h;
                break :blk h;
            };
            @constCast(h.above)[j] = k;
            if (down[k] != j and down[k] != all) @constCast(h.read)[j] = k;
        };
        try t.coarse.put(t.gpa, key, x);
        return x;
    }

    /// Per entry of layout `of` (a caller's type), the entry of layout `sig`
    /// (a signature's type) that covers it: the same location, or a wide
    /// location (a type variable, a row) above it.
    ///
    /// A type argument can name the container again (`List Node`, where a
    /// `Node` holds a `List Node`): the caller's type then has a cycle that
    /// the signature's type does not have. A caller location of that cycle's
    /// deep level is covered by the signature's wide location inside the
    /// cycle's entry level, when there is exactly one. In each other case that
    /// no rule names, the answer is `all`: every signature entry covers it.
    pub fn cover(t: *Table, sig: u32, of: u32) Allocator.Error![]const u32 {
        const key: CoverKey = .{ .sig = sig, .of = of };
        if (t.covers.get(key)) |m| return m;
        t.building();
        const se = t.layoutEntries(sig);
        const oe = t.layoutEntries(of);
        const m = try t.arena.alloc(u32, oe.len);
        // A reading with the signature's own layout, of a place with no
        // family below it: each location is the signature's, a deep level's
        // included. A type with no family is regular, so a caller's graph is
        // the callee's under the substitution (`ownership-v2.md` §2.1, *A
        // family*), and the same place names the same cells in both (kernel
        // §4.1, *A reading with the signature's own layout*). A family's
        // payload names cells at every depth, so its place is no such fact.
        if (sig == of and try t.regularLayout(sig)) {
            t.units +|= scanUnits(oe.len);
            for (m, 0..) |*x, e| x.* = @intCast(e);
            try t.covers.put(t.gpa, key, m);
            return m;
        }
        const row: Label = .{ .kind = .row, .payload = 0, .cyc = false, .head = 0 };
        // The climb from each location above an entry of no deep level,
        // once for each such location (`coverAbove`).
        try t.climb_marks.begin(t.gpa, t.loc_parent.items.len);
        var path: std.ArrayList(u32) = .empty;
        defer path.deinit(t.gpa);
        for (m, oe) |*x, e| {
            x.* = none;
            var a = e.loc;
            t.units +|= 1;
            if (t.deepEntry(e.loc) == none) {
                const i = t.indexOf(sig, a);
                if (i != none) {
                    x.* = i;
                } else if (a != 0) {
                    x.* = try t.coverAbove(sig, t.loc_parent.items[a], row, &path);
                }
                if (x.* == none and se.len != 0) x.* = all;
                // Safe builds: the climb from the entry itself answers the same.
                if (std.debug.runtime_safety and oe.len <= 64) {
                    const plain = t.coverClimb(sig, e.loc, row);
                    std.debug.assert(x.* == if (plain == none and se.len != 0) all else plain);
                }
                continue;
            }
            // A location of a deep level names one cell of each member of the
            // caller's cycle. Its label path in the signature names the
            // signature's cycle, which can be smaller: a type argument that
            // names the container again (`Tree2 T`, where `T` holds a
            // `List (Tree2 T)`) puts places of the caller's cycle under a
            // wide entry of the signature. Then one label path names two sets
            // of cells, and no entry covers it (research report 167 §6).
            const deep = t.deepEntry(e.loc);
            const wider = deep != none and t.cycleWider(sig, deep);
            // Every match the walk can take — the location itself, a wide
            // entry above it, a row that holds its field — is one test: when
            // the caller's cycle is wider, a signature entry inside the deep
            // level names fewer cells than the caller's location holds.
            var two_sets = false;
            while (true) {
                t.units +|= 1;
                const i = t.indexOf(sig, a);
                if (i != none and (a == e.loc or se[i].kind.wide())) {
                    if (wider and a != deep and t.isPrefix(deep, a)) {
                        two_sets = true;
                        break;
                    }
                    x.* = i;
                    break;
                }
                if (a == 0) break;
                a = t.loc_parent.items[a];
                // A field that the signature's record does not name is in its row.
                if (t.find(a, row.word())) |r| {
                    const ri = t.indexOf(sig, r);
                    if (ri != none) {
                        if (wider and r != deep and t.isPrefix(deep, r)) {
                            two_sets = true;
                            break;
                        }
                        x.* = ri;
                        break;
                    }
                }
            }
            if (x.* != none or se.len == 0) continue;
            x.* = all;
            const entry = t.deepEntry(e.loc);
            if (entry == none or two_sets) continue;
            var one: u32 = none;
            var count: u32 = 0;
            t.units +|= se.len;
            for (se, 0..) |s, i| if (s.kind.wide() and t.isPrefix(entry, s.loc)) {
                one = @intCast(i);
                count += 1;
            };
            if (count == 1) x.* = one;
        }
        try t.covers.put(t.gpa, key, m);
        return m;
    }

    /// `cover`'s climb for an entry of no deep level, location by location
    /// from the entry's own: what `coverAbove` answers, which safe builds
    /// check it against. It counts no work.
    fn coverClimb(t: *const Table, sig: u32, loc: u32, row: Label) u32 {
        const se = t.layoutEntries(sig);
        var a = loc;
        while (true) {
            const i = t.indexOf(sig, a);
            if (i != none and (a == loc or se[i].kind.wide())) return i;
            if (a == 0) return none;
            a = t.loc_parent.items[a];
            if (t.find(a, row.word())) |r| {
                const ri = t.indexOf(sig, r);
                if (ri != none) return ri;
            }
        }
    }

    /// `cover`'s climb for an entry of no deep level, from `from`, the
    /// location above it: the first location on the way to the root whose
    /// row is an entry of `sig`, or that is a wide entry of `sig`. Each
    /// location climbed is kept with its answer in `climb_marks`, so a layout
    /// climbs each location above its entries once, and not once for each
    /// entry below it: a cell nested `n` deep climbed about n²/2 locations
    /// for each of its `n` layouts (#2986). Each location read is a unit.
    fn coverAbove(t: *Table, sig: u32, from: u32, row: Label, path: *std.ArrayList(u32)) Allocator.Error!u32 {
        const se = t.layoutEntries(sig);
        path.clearRetainingCapacity();
        var a = from;
        var got: u32 = none;
        while (true) {
            t.units +|= 1;
            if (t.climb_marks.get(a)) |g| {
                got = g;
                break;
            }
            try path.append(t.gpa, a);
            // A field that the signature's record does not name is in its row.
            if (t.find(a, row.word())) |r| {
                const ri = t.indexOf(sig, r);
                if (ri != none) {
                    got = ri;
                    break;
                }
            }
            const i = t.indexOf(sig, a);
            if (i != none and se[i].kind.wide()) {
                got = i;
                break;
            }
            if (a == 0) break;
            a = t.loc_parent.items[a];
        }
        for (path.items) |q| t.climb_marks.put(q, got);
        return got;
    }
};
