//! The ownership checker, layer 5: a module's block (`ownership-kernel.md` §7.1), what
//! the module cache keeps of a module's ownership walk:
//!
//! - its contracts as its importers read them (`Contract.Published`);
//! - its lowering channel (`own/Hoists.Table`) and the reads that the
//!   lowering reads first (`Reads.Read`).
//!
//! A block holds no id of a session. A field is written as its name, not its
//! text rank, a type as its package, its module and its name, not its
//! `TypeId`, and a module as its package and its name, not its index
//! (`Names`); the reader gives each name the id of its own session
//! (`Remap`). Every other number is local to a module: a layout number, a
//! parameter, an entry of a layout, an allocation site, an instruction or a
//! declaration of a module's BIR.
//!
//! ```
//! header    magic "OWN3BLK\x00" (8)   version: u32
//!           digest: [16]u8            over every byte after it
//! strings   count: u32, then per string: len: u32, bytes
//! walked    u8                        0: the module was not walked
//! layouts   count: u32, then per layout: present: u8, and if present
//!             entries: u32, then per entry: kind: u8, same: u32 (the
//!             labels it shares with the entry before, from the root),
//!             more: u32, then per label after those: kind | cyc << 7:
//!             u8, payload, head (`putLabel`)
//! contracts count: u32, then per declaration: present: u8, the contract
//! derived   count: u32, then per fact: the type, kind: u8, the effect
//! js        count: u32, then one byte each
//! keeps     u8                        `Published.keeps_messages`
//! views     count: u32, then one byte each (`Published.views`)
//! msgs      count: u32, then per constructor: the type, ordinal: u32,
//!           bare_any: u8, then two path lists, each a count: u32 and per
//!           path the constructor's argument: u32, then its labels, count:
//!           u32 and `putLabel` each (`Published.msg_ctors`); then `msg_kept` and `msg_made`,
//!           each a count: u32 and a type each, and `msg_decodes`: u8
//! channel   clean: u8, writes: u32, then per write: inst: u32, kind: u8,
//!           callers: u8, then demands: u32, then one u32 each
//! reads     count: u32, then seven u32 each
//! calls     count: u32, then one u32 each: the calls that write a record
//!           argument in place (`Driver.record_calls`)
//! ```
//!
//! Every integer is little-endian. A function that a contract answers
//! (`Contract.Made`) is its contract, its instruction, its declaration (the
//! module by name, the declaration's index in it), its own parameters and
//! its captures (`putMade`). A contract, a function contract, a
//! source, a path and an effect are written field by field in declaration
//! order (`putStruct`): a bool and a `u8` as one byte, a `u16` as two, a
//! `u32` as four, a slice as its length and its elements, an optional as
//! one byte and its value. **A new field is written with no change here**,
//! unless it is wide enough to hold an id of a session (more than 16 bits):
//! then `local` must name it, or this file does not compile. A field that a
//! block dropped would read as its default at the importer, and the default
//! of a fact such as `switches`, `hosts` or `casts` is the optimistic side.
//!
//! The reader trusts no byte. The digest is checked first: a block with a
//! changed, a missing or an added byte is `error.BadBlock`, a miss, and the
//! module is walked. A flag of a contract is one bit, so damage that only
//! the structure checks below saw could decode as another contract (the
//! review of #2549: one bit turned a refusal into an accepted write, and the
//! importer's entry kept it). Then each length is checked against the bytes
//! left, each enum against its tags, and the decoded contracts against the
//! layouts they name (`valid`).
//!
//! An entry of a layout is a path of labels, and the entries of one layout
//! share their first labels (a location and the locations below it), so
//! each entry is written as the count it shares with the entry before and
//! the labels after: a chain of types nested `d` deep with a function for
//! each level wrote about d³/6 labels, and a block of 80 MB for 40 kB of
//! source. A block larger than `max_bytes` is not made (the module is not
//! stored, and is walked in each build): the cache reads no entry above
//! `cache/Dir.max_entry_bytes`, so a larger one would be written by each
//! build and read by none.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Contract = @import("Contract.zig");
const Loc = @import("Loc.zig");
const Reads = @import("Reads.zig");
const Hoists = @import("Hoists.zig");
const iface_bytes = @import("../resolve/iface_bytes.zig");

pub const magic = "OWN3BLK\x00";
/// Bumped when the meaning of a byte changes. The compiler's build id is in
/// every key, so a block is only ever read by the compiler that wrote it;
/// the version is for a reader of the bytes. 2: the digest, and an entry's
/// labels after those it shares with the entry before. 3: `Published.views`,
/// and the calls that write a record argument. 4: `Contract.dup_at`. 5:
/// `Fn.ans_escapes_at`. 6: `Fn.hands`. 7: a contract's flags are 16 bits
/// (`Contract.Flags`, two bytes each). 8: a source's `parked` (`Contract.Src`).
/// 9: a contract's `moments` (`Contract.Moment`, kernel §13 item 11); no
/// source has `parked`. 10: a contract's `whole` (kernel §6 rule 2, *A
/// function that comes back out of its holder*). 11: arms that match no
/// parameter (`Contract.arm_param` is `arm_any`; kernel §6 rule 7, *A
/// callee's answers*). 12: `Fn.within` (kernel §13 item 12, *A defect*,
/// (d), *In the frame*; #3108). 13: `Fn.ans_own_at`. 14: `records_read`,
/// `records`, `library_read` and `library` (kernel §7.1 rule 2, amended
/// 2026-12-23), and `unwalked`. 15: a layout's tail, another layout
/// that its last entries repeat under one label (`Writer.tailOf`). 16:
/// `Fn.runs_once` (kernel §6 rule 10, *Below*, amended 2026-12-24). 17:
/// the channel's `demands` (`Hoists.Table.demands`). 18: `msg_ctors`,
/// `msg_kept`, `msg_made` and `msg_decodes` (kernel §6.13, amended
/// 2026-12-28, #3284). 19: a path of `msg_ctors` starts with the
/// constructor's argument, and `one_arg` is gone (kernel §6.13, amended
/// 2026-12-28, #2987).
/// 20: `Fn.borrow` and `Fn.pair_apart` (kernel §13 item 14, rule (B)).
pub const version: u32 = 20;

/// The most bytes of a block (half of `cache/Dir.max_entry_bytes`, the
/// largest entry that the cache reads): a module whose block is larger has
/// none.
pub const max_bytes: usize = 32 * 1024 * 1024;

const header_len = magic.len + 4 + 16;

pub const Error = error{BadBlock} || Allocator.Error;

/// A type by its name: the declaring module's package and name, and the type's name.
pub const TypeName = struct { package: u8, module: []const u8, name: []const u8 };

/// A module by its name: its package and its dotted name.
pub const ModuleName = struct { package: u8, name: []const u8 };

/// How the writer names what a session numbers. A null answer says that the
/// session cannot name the id: the module has no block, and is not stored.
pub const Names = struct {
    ctx: *anyopaque,
    /// The text of the field with text rank `rank`.
    field: *const fn (ctx: *anyopaque, rank: u32) ?[]const u8,
    /// The name of the type with `TypeId` `id`.
    type: *const fn (ctx: *anyopaque, id: u32) ?TypeName,
    /// The name of the module with index `index`.
    module: *const fn (ctx: *anyopaque, index: u32) ?ModuleName,
};

/// The reader's inverse of `Names`. A null answer is a miss.
pub const Remap = struct {
    ctx: *anyopaque,
    /// The text rank of the field named `name`.
    field: *const fn (ctx: *anyopaque, name: []const u8) ?u32,
    /// The `TypeId` of the type named `name`.
    type: *const fn (ctx: *anyopaque, name: TypeName) ?u32,
    /// The index of the module named `name`.
    module: *const fn (ctx: *anyopaque, name: ModuleName) ?u32,
};

/// What a block holds of one module.
pub const Module = struct {
    /// Null: the module was not walked (it has no kept types). It publishes
    /// no contract.
    published: ?*const Contract.Published = null,
    channel: Hoists.Table = .empty,
    reads: []const Reads.Read = &.{},
    /// The calls whose callee writes a record argument in place, by
    /// instruction, ascending, each once (`Driver.record_calls`): the
    /// lowering marks each as a store.
    record_calls: []const u32 = &.{},
    /// Whether the walk's verdict reads whether the run enforces record
    /// demands (kernel §7.1 rule 2, amended 2026-12-23): a refused record
    /// line, which a run that enforces them stops on and one that does not
    /// leaves out of the channel, or a limit that is an error only where
    /// they are enforced. Then `records` is the value it read, and a run of
    /// the other value reads the block as a miss (`Enforce.restore`). The
    /// key holds no term of it: a module whose walk does not read it is one
    /// entry for both.
    records_read: bool = false,
    records: bool = false,
    /// The same of whether host JavaScript calls what the module exports
    /// (`Check.Result.library_read`, `Options.library`).
    library_read: bool = false,
    library: bool = false,
    /// The module was not walked because an import of it, at some depth,
    /// reported an error (`Driver.tainted`): the block of such a run, which
    /// publishes nothing and authorises no write, as a cold run leaves the
    /// module. A run reads it only where an import still reports an error
    /// (`Enforce.restore`), so the walk it stands for is skipped there too.
    unwalked: bool = false,
};

/// A block read back. `published` is its own (`Contract.Published.deinit`);
/// the channel's writes, the reads and the calls are `gpa`'s.
pub const Loaded = struct {
    published: ?*Contract.Published = null,
    channel: Hoists.Table = .empty,
    reads: []const Reads.Read = &.{},
    record_calls: []const u32 = &.{},
    records_read: bool = false,
    records: bool = false,
    library_read: bool = false,
    library: bool = false,
    unwalked: bool = false,

    pub fn deinit(l: *Loaded, gpa: Allocator) void {
        if (l.published) |p| p.deinit(gpa);
        l.channel.deinit(gpa);
        gpa.free(l.reads);
        gpa.free(l.record_calls);
        l.* = .{};
    }
};

// ---- which fields a block may write as they are ------------------------------

/// The fields wide enough to hold an id of a session (more than 16 bits)
/// that hold none: each is a number of the module alone, the same in every
/// session that reads the module's source.
fn local(comptime T: type, comptime name: []const u8) bool {
    const rows = .{
        // A count of parameters; layout numbers of `Published.layouts`;
        // offsets into `flags`.
        .{ Contract.Contract, "arity" },
        .{ Contract.Contract, "layouts" },
        .{ Contract.Contract, "off" },
        // A parameter of the contract, or `none`.
        .{ Contract.Contract, "whole" },
        .{ Contract.Fn, "arity" },
        .{ Contract.Fn, "layouts" },
        .{ Contract.Fn, "off" },
        // Indices of a contract's `flags`, and kinds of point over them
        // (kernel §13 item 11, amended 2026-12-16).
        .{ Contract.Moment, "h" },
        .{ Contract.Moment, "k" },
        .{ Contract.Moment, "wrote" },
        .{ Contract.Moment, "pre" },
        .{ Contract.Held, "loc" },
        // One bit for each parameter of the owner.
        .{ Contract.Fn, "before" },
        // Instructions, declarations and locals of the module's BIR.
        .{ Hoists.Write, "inst" },
        .{ Reads.Read, "decl" },
        .{ Reads.Read, "demand" },
        .{ Reads.Read, "inst" },
        .{ Reads.Read, "holder" },
        .{ Reads.Read, "path_len" },
        .{ Reads.Read, "placement" },
        .{ Reads.Read, "phase" },
        .{ Reads.Read, "capture" },
    };
    inline for (rows) |row| {
        if (row[0] == T and std.mem.eql(u8, row[1], name)) return true;
    }
    return false;
}

/// The type below the slices, optionals and pointers of `T`.
fn Base(comptime T: type) type {
    return switch (@typeInfo(T)) {
        .optional => |o| Base(o.child),
        .pointer => |p| Base(p.child),
        else => T,
    };
}

/// The structs that `putStruct` writes field by field.
fn fieldwise(comptime T: type) bool {
    return T == Contract.Contract or T == Contract.Fn or T == Contract.Src or T == Contract.Moment or T == Contract.Held or T == Contract.Path or T == Contract.Effect or T == Hoists.Write or T == Reads.Read;
}

/// The structs that a block writes by hand: each holds an id of a session.
fn byHand(comptime T: type) bool {
    return T == Contract.Made;
}

fn checkField(comptime T: type, comptime name: []const u8, comptime F: type) void {
    const B = Base(F);
    switch (@typeInfo(B)) {
        .bool, .@"enum" => {},
        .int => |i| if (i.bits > 16 and !local(T, name)) @compileError("own/Block.zig: field `" ++ name ++ "` of " ++ @typeName(T) ++ " is wide enough to hold an id of a session. If it holds a number of the module alone, name it in `local`; if it holds an id of a session (a `TypeId`, a text rank, a symbol), write it by name (kernel §7.1)."),
        .@"struct" => if (!fieldwise(B) and !byHand(B)) @compileError("own/Block.zig: field `" ++ name ++ "` of " ++ @typeName(T) ++ " has a type that no block writes: " ++ @typeName(B)),
        else => @compileError("own/Block.zig: field `" ++ name ++ "` of " ++ @typeName(T) ++ " has a type that no block writes: " ++ @typeName(B)),
    }
}

comptime {
    // The parts that this file writes by hand: a change of their fields is
    // a change of `putPublished`, `getPublished`, `same` and `valid`.
    exactFields(Contract.Published, &.{ "arena", "layouts", "contracts", "derived", "js", "keeps_messages", "views", "msg_ctors", "msg_kept", "msg_made", "msg_decodes" });
    exactFields(Contract.MsgCtor, &.{ "type", "ordinal", "bare_any", "call_bad", "bare_bad" });
    exactFields(Contract.Made, &.{ "contract", "inst", "decl", "own_params", "caps" });
    exactFields(Contract.ExEntry, &.{ "labels", "kind" });
    exactFields(Contract.DerivedFact, &.{ "type", "kind", "effect" });
    exactFields(Loc.Label, &.{ "payload", "cyc", "kind", "head" });
    exactFields(Hoists.Table, &.{ "clean", "writes", "demands" });
}

fn exactFields(comptime T: type, comptime names: []const []const u8) void {
    const got = @typeInfo(T).@"struct".field_names;
    const text = "own/Block.zig: the fields of " ++ @typeName(T) ++ " changed. The block writes this type by hand: write the new field, read it, compare it (`same`), check it (`valid`), then correct this list (kernel §7.1).";
    if (got.len != names.len) @compileError(text);
    for (got, names) |g, n| if (!std.mem.eql(u8, g, n)) @compileError(text);
}

/// Whether the head of label `l` is a `TypeId`: the label leaves the place of
/// a nominal type (a constructor's argument, an opaque type's slot), or is
/// a member that is one (a list, an opaque value, a cell's handle). The
/// head of each other label is 0 (`Loc.Table.stepLabel`, `memberLabel`;
/// `own/Source.zig`, `Adapter.describeOr`).
fn typeHead(l: Loc.Label) bool {
    return switch (l.kind) {
        .ctor_arg, .slot => true,
        .member => l.payload == @backingInt(Loc.Kind.list) or l.payload == @backingInt(Loc.Kind.@"opaque") or l.payload == @backingInt(Loc.Kind.cell),
        .field, .index, .elem, .contents, .row, .env, .fslot => false,
    };
}

/// Whether the payload of label `l` is a field's text rank.
fn fieldPayload(k: Loc.LabelKind) bool {
    return k == .field or k == .fslot;
}

// ---- writing -----------------------------------------------------------------

const Writer = struct {
    gpa: Allocator,
    names: Names,
    out: std.ArrayList(u8) = .empty,
    strings: std.ArrayList(u8) = .empty,
    string_count: u32 = 0,
    ids: std.StringHashMapUnmanaged(u32) = .empty,
    /// The session could not name an id, or a label has a head that no
    /// rule of `typeHead` reads: the module has no block.
    bad: bool = false,

    fn deinit(w: *Writer) void {
        w.out.deinit(w.gpa);
        w.strings.deinit(w.gpa);
        w.ids.deinit(w.gpa);
    }

    fn byte(w: *Writer, x: u8) Allocator.Error!void {
        try w.out.append(w.gpa, x);
    }

    fn int(w: *Writer, comptime T: type, x: T) Allocator.Error!void {
        var buf: [@sizeOf(T)]u8 = undefined;
        std.mem.writeInt(T, &buf, x, .little);
        try w.out.appendSlice(w.gpa, &buf);
    }

    /// The number of `text` in the block's table.
    fn string(w: *Writer, text: []const u8) Allocator.Error!void {
        const got = try w.ids.getOrPut(w.gpa, text);
        if (!got.found_existing) {
            got.value_ptr.* = w.string_count;
            w.string_count += 1;
            var buf: [4]u8 = undefined;
            std.mem.writeInt(u32, &buf, @intCast(text.len), .little);
            try w.strings.appendSlice(w.gpa, &buf);
            try w.strings.appendSlice(w.gpa, text);
        }
        try w.int(u32, got.value_ptr.*);
    }

    fn typeName(w: *Writer, id: u32) Allocator.Error!void {
        const n = w.names.type(w.names.ctx, id) orelse {
            w.bad = true;
            return;
        };
        try w.byte(n.package);
        try w.string(n.module);
        try w.string(n.name);
    }

    /// A function that a contract answers (`Contract.Made`): a lambda or a
    /// local function of the module (`inst`), or a named declaration
    /// (`decl`: a module, by its name, and the declaration's index in it).
    fn putMade(w: *Writer, m: Contract.Made) Allocator.Error!void {
        try w.put(Contract.Contract, m.contract.*);
        try w.int(u32, m.inst);
        try w.byte(@intFromBool(m.decl[0] != Contract.none));
        if (m.decl[0] != Contract.none) {
            if (w.names.module(w.names.ctx, m.decl[0])) |n| {
                try w.byte(n.package);
                try w.string(n.name);
            } else w.bad = true;
        }
        try w.int(u32, m.decl[1]);
        try w.int(u32, m.own_params);
        try w.put([]const u32, m.caps);
    }

    fn put(w: *Writer, comptime T: type, v: T) Allocator.Error!void {
        switch (@typeInfo(T)) {
            .bool => try w.byte(@intFromBool(v)),
            .int => try w.int(T, v),
            .@"enum" => try w.int(std.meta.BackingInt(T), @backingInt(v)),
            .optional => |o| {
                try w.byte(@intFromBool(v != null));
                if (v) |x| try w.put(o.child, x);
            },
            .pointer => |p| switch (p.size) {
                .slice => {
                    try w.int(u32, @intCast(v.len));
                    for (v) |x| try w.put(p.child, x);
                },
                .one => try w.put(p.child, v.*),
                .many, .c => @compileError("own/Block.zig: no block writes " ++ @typeName(T)),
            },
            .@"struct" => if (T == Contract.Made) try w.putMade(v) else try w.putStruct(T, v),
            else => @compileError("own/Block.zig: no block writes " ++ @typeName(T)),
        }
    }

    fn putStruct(w: *Writer, comptime T: type, v: T) Allocator.Error!void {
        if (comptime !fieldwise(T)) @compileError("own/Block.zig: no block writes " ++ @typeName(T) ++ " field by field");
        const info = @typeInfo(T).@"struct";
        inline for (info.field_names, info.field_types) |name, F| {
            comptime checkField(T, name, F);
            try w.put(F, @field(v, name));
        }
    }

    fn putLabel(w: *Writer, word: u64) Allocator.Error!void {
        const l: Loc.Label = @bitCast(word);
        try w.byte(@as(u8, @backingInt(l.kind)) | (@as(u8, @intFromBool(l.cyc)) << 7));
        if (fieldPayload(l.kind)) {
            if (w.names.field(w.names.ctx, l.payload)) |text| try w.string(text) else w.bad = true;
        } else try w.int(u32, l.payload);
        if (typeHead(l)) {
            try w.typeName(l.head);
        } else if (l.head != 0) {
            // No rule says what this head is: it is not written as a number
            // that another session could read as its own.
            w.bad = true;
        }
    }

    /// Whether the block passed `max_bytes`: it is not made.
    fn over(w: *Writer) bool {
        if (w.out.items.len + w.strings.items.len <= max_bytes) return false;
        w.bad = true;
        return true;
    }

    const Tail = struct { layout: u32 = 0, label: u64 = 0, len: usize = 0 };

    /// The last entries of layout `i` (`es`) that are, each under one
    /// label, the entries of another layout in order: their count, that
    /// layout's number plus one, and the label. None when no such layout is.
    fn tailOf(p: *const Contract.Published, by_entries: *const std.AutoHashMapUnmanaged(u64, u32), i: u32, es: []const Contract.ExEntry) Tail {
        if (es.len == 0) return .{};
        const last = es[es.len - 1].labels;
        if (last.len == 0) return .{};
        var k = es.len;
        while (k > 0 and es[k - 1].labels.len != 0 and es[k - 1].labels[0] == last[0]) k -= 1;
        const run = es[k..];
        const j = by_entries.get(entriesHash(run, 1)) orelse return .{};
        if (j == i) return .{};
        const other = p.layouts[j] orelse return .{};
        if (other.len != run.len) return .{};
        for (other, run) |o, e| {
            if (o.kind != e.kind or !std.mem.eql(u64, o.labels, e.labels[1..])) return .{};
        }
        return .{ .layout = j + 1, .label = last[0], .len = run.len };
    }

    fn putPublished(w: *Writer, p: *const Contract.Published) Allocator.Error!void {
        // Each layout by its entries: a layout whose last entries are
        // another layout's under one label is written as its own entries
        // and that layout's number (`tailOf`). A record type that holds the
        // next one has a layout with every entry of the layouts below it,
        // so written whole the block grows with the square of the depth.
        var by_entries: std.AutoHashMapUnmanaged(u64, u32) = .empty;
        defer by_entries.deinit(w.gpa);
        for (p.layouts, 0..) |lo, j| if (lo) |es| {
            if (es.len == 0) continue;
            const slot = try by_entries.getOrPut(w.gpa, entriesHash(es, 0));
            if (!slot.found_existing) slot.value_ptr.* = @intCast(j);
        };
        // The labels a reader adds to read the tails back, which it bounds by
        // `max_bytes` (`Reader.resolveTails`): a block past it is not made.
        var added: usize = 0;
        try w.int(u32, @intCast(p.layouts.len));
        for (p.layouts, 0..) |lo, i| {
            try w.byte(@intFromBool(lo != null));
            const all = lo orelse continue;
            const tail = tailOf(p, &by_entries, @intCast(i), all);
            for (all[all.len - tail.len ..]) |e| added += e.labels.len;
            if (added > max_bytes) w.bad = true;
            const es = all[0 .. all.len - tail.len];
            try w.int(u32, @intCast(es.len));
            var prev: []const u64 = &.{};
            for (es) |e| {
                try w.put(Loc.Kind, e.kind);
                var shared: usize = 0;
                while (shared < prev.len and shared < e.labels.len and prev[shared] == e.labels[shared]) shared += 1;
                try w.int(u32, @intCast(shared));
                try w.int(u32, @intCast(e.labels.len - shared));
                for (e.labels[shared..]) |l| try w.putLabel(l);
                prev = e.labels;
            }
            // The tail: 0, or the number of the layout it repeats plus one,
            // then the label above each of its entries.
            try w.int(u32, tail.layout);
            if (tail.layout != 0) try w.putLabel(tail.label);
            if (w.over()) return;
        }
        try w.int(u32, @intCast(p.contracts.len));
        for (p.contracts) |co| {
            try w.byte(@intFromBool(co != null));
            if (co) |c| try w.put(Contract.Contract, c.*);
            if (w.over()) return;
        }
        try w.int(u32, @intCast(p.derived.len));
        for (p.derived) |f| {
            try w.typeName(f.type);
            try w.byte(f.kind);
            try w.put(Contract.Effect, f.effect);
        }
        try w.put([]const bool, p.js);
        try w.put(bool, p.keeps_messages);
        try w.put([]const bool, p.views);
        try w.putMsgs(p);
    }

    /// `Published.msg_ctors`, `msg_kept`, `msg_made` and `msg_decodes`.
    fn putMsgs(w: *Writer, p: *const Contract.Published) Allocator.Error!void {
        try w.int(u32, @intCast(p.msg_ctors.len));
        for (p.msg_ctors) |c| {
            try w.typeName(c.type);
            try w.int(u32, c.ordinal);
            try w.put(bool, c.bare_any);
            try w.putPaths(c.call_bad);
            try w.putPaths(c.bare_bad);
        }
        for ([_][]const u32{ p.msg_kept, p.msg_made }) |ts| {
            try w.int(u32, @intCast(ts.len));
            for (ts) |t| try w.typeName(t);
        }
        try w.put(bool, p.msg_decodes);
    }

    /// Paths below a constructor: each its argument, then its labels
    /// (`Check.Mod.builtAt`).
    fn putPaths(w: *Writer, paths: []const []const u64) Allocator.Error!void {
        try w.int(u32, @intCast(paths.len));
        for (paths) |path| {
            if (path.len == 0 or path[0] > std.math.maxInt(u32)) {
                w.bad = true;
                return;
            }
            try w.int(u32, @intCast(path[0]));
            try w.int(u32, @intCast(path.len - 1));
            for (path[1..]) |l| try w.putLabel(l);
        }
    }
};

/// A hash of layout entries `es`, each without its first `skip` labels.
fn entriesHash(es: []const Contract.ExEntry, skip: usize) u64 {
    var h = std.hash.Wyhash.init(0);
    for (es) |e| {
        h.update(std.mem.asBytes(&e.kind));
        const ls = e.labels[@min(skip, e.labels.len)..];
        h.update(std.mem.asBytes(&ls.len));
        h.update(std.mem.sliceAsBytes(ls));
    }
    return h.final();
}

/// The block of `m`, in `gpa`, or null when the session cannot name an id
/// that the module's contracts hold: the module is then not stored.
pub fn write(gpa: Allocator, m: Module, names: Names) Allocator.Error!?[]u8 {
    var w: Writer = .{ .gpa = gpa, .names = names };
    defer w.deinit();
    try w.byte(@intFromBool(m.published != null));
    if (m.published) |p| try w.putPublished(p);
    try w.put(bool, m.channel.clean);
    try w.put([]const Hoists.Write, m.channel.writes);
    try w.put([]const u32, m.channel.demands);
    try w.put([]const Reads.Read, m.reads);
    try w.put([]const u32, m.record_calls);
    try w.put(bool, m.records_read);
    try w.put(bool, m.records);
    try w.put(bool, m.library_read);
    try w.put(bool, m.library);
    try w.put(bool, m.unwalked);
    if (w.bad or w.over()) return null;

    var bytes: std.ArrayList(u8) = .empty;
    errdefer bytes.deinit(gpa);
    try bytes.ensureTotalCapacityPrecise(gpa, header_len + 4 + w.strings.items.len + w.out.items.len);
    bytes.appendSliceAssumeCapacity(magic);
    var buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &buf, version, .little);
    bytes.appendSliceAssumeCapacity(&buf);
    bytes.appendNTimesAssumeCapacity(0, 16);
    std.mem.writeInt(u32, &buf, w.string_count, .little);
    bytes.appendSliceAssumeCapacity(&buf);
    bytes.appendSliceAssumeCapacity(w.strings.items);
    bytes.appendSliceAssumeCapacity(w.out.items);
    // The digest of every byte after it: the compiler's one hash.
    const digest = iface_bytes.hash(bytes.items[header_len..]);
    @memcpy(bytes.items[magic.len + 4 ..][0..16], &digest);
    return try bytes.toOwnedSlice(gpa);
}

/// The hash of what a walk of another module reads of `p`
/// (`ownership-kernel.md` §7.1 rule 1, (a)): the published section as
/// `write` writes it, of the declarations `reached` names alone, each with
/// its index, of the layouts their contracts name, each with its number, and
/// of the derived facts `fact` names alone. A count of a table is read as a
/// bound alone. Null where the
/// session cannot name an id that they hold, or past `max_bytes`.
pub fn reachedHash(gpa: Allocator, p: *const Contract.Published, reached: []const bool, fact: []const bool, names: Names) Allocator.Error!?[16]u8 {
    var w: Writer = .{ .gpa = gpa, .names = names };
    defer w.deinit();
    // The layouts that those contracts name, at any depth (`Contract.eachLayout`),
    // each with its number: a reader reads no other (`Contract.Reader`).
    var named: std.DynamicBitSetUnmanaged = try .initEmpty(gpa, p.layouts.len);
    defer named.deinit(gpa);
    const Mark = struct {
        set: *std.DynamicBitSetUnmanaged,
        pub fn layouts(e: @This(), ls: []const u32) Allocator.Error!void {
            for (ls) |l| if (l < e.set.bit_length) e.set.set(l);
        }
    };
    for (reached, 0..) |r, i| {
        if (!r or i >= p.contracts.len) continue;
        if (p.contracts[i]) |c| try Contract.eachLayout(c, Mark{ .set = &named });
    }
    try w.int(u32, @intCast(named.count()));
    var it = named.iterator(.{});
    while (it.next()) |id| {
        try w.int(u32, @intCast(id));
        const lo = p.layouts[id];
        try w.byte(@intFromBool(lo != null));
        const es = lo orelse continue;
        try w.int(u32, @intCast(es.len));
        for (es) |e| {
            try w.put(Loc.Kind, e.kind);
            try w.int(u32, @intCast(e.labels.len));
            for (e.labels) |l| try w.putLabel(l);
        }
        if (w.over()) return null;
    }
    // Per declaration reached: its index, its contract, whether its body
    // reaches JavaScript and whether it is a view's root, each as `write`
    // reads it past the end of its table.
    for (reached, 0..) |r, i| {
        if (!r) continue;
        try w.int(u32, @intCast(i));
        const co = if (i < p.contracts.len) p.contracts[i] else null;
        try w.byte(@intFromBool(co != null));
        if (co) |c| try w.put(Contract.Contract, c.*);
        try w.byte(if (i < p.js.len) @intFromBool(p.js[i]) else 2);
        try w.byte(if (i < p.views.len) @intFromBool(p.views[i]) else 2);
        if (w.over()) return null;
    }
    for (p.derived, 0..) |f, k| {
        if (k < fact.len and !fact[k]) continue;
        try w.byte(1);
        try w.typeName(f.type);
        try w.byte(f.kind);
        try w.put(Contract.Effect, f.effect);
    }
    try w.byte(0);
    try w.put(bool, p.keeps_messages);
    try w.putMsgs(p);
    if (w.bad or w.over()) return null;
    var bytes: std.ArrayList(u8) = .empty;
    defer bytes.deinit(gpa);
    try bytes.ensureTotalCapacityPrecise(gpa, 4 + w.strings.items.len + w.out.items.len);
    var buf: [4]u8 = undefined;
    std.mem.writeInt(u32, &buf, w.string_count, .little);
    bytes.appendSliceAssumeCapacity(&buf);
    bytes.appendSliceAssumeCapacity(w.strings.items);
    bytes.appendSliceAssumeCapacity(w.out.items);
    return iface_bytes.hash(bytes.items);
}

// ---- reading -----------------------------------------------------------------

const Reader = struct {
    bytes: []const u8,
    at: usize = 0,
    /// Where the value being read is made.
    a: Allocator,
    strings: []const []const u8 = &.{},
    remap: Remap,

    fn left(r: *const Reader) usize {
        return r.bytes.len - r.at;
    }

    fn byte(r: *Reader) Error!u8 {
        if (r.left() < 1) return error.BadBlock;
        defer r.at += 1;
        return r.bytes[r.at];
    }

    fn int(r: *Reader, comptime T: type) Error!T {
        const n = @sizeOf(T);
        if (r.left() < n) return error.BadBlock;
        defer r.at += n;
        return std.mem.readInt(T, r.bytes[r.at..][0..n], .little);
    }

    /// A count of things that each take one byte or more: never more than the bytes left.
    fn count(r: *Reader) Error!usize {
        const n = try r.int(u32);
        if (n > r.left()) return error.BadBlock;
        return n;
    }

    fn string(r: *Reader) Error![]const u8 {
        const id = try r.int(u32);
        if (id >= r.strings.len) return error.BadBlock;
        return r.strings[id];
    }

    fn typeId(r: *Reader) Error!u32 {
        const package = try r.byte();
        const module = try r.string();
        const name = try r.string();
        return r.remap.type(r.remap.ctx, .{ .package = package, .module = module, .name = name }) orelse error.BadBlock;
    }

    fn getMade(r: *Reader) Error!Contract.Made {
        const contract = try r.get(*const Contract.Contract);
        const inst = try r.int(u32);
        var decl: [2]u32 = .{ Contract.none, Contract.none };
        if (try r.get(bool)) {
            const package = try r.byte();
            const name = try r.string();
            decl[0] = r.remap.module(r.remap.ctx, .{ .package = package, .name = name }) orelse return error.BadBlock;
        }
        decl[1] = try r.int(u32);
        const own_params = try r.int(u32);
        return .{ .contract = contract, .inst = inst, .decl = decl, .own_params = own_params, .caps = try r.get([]const u32) };
    }

    fn get(r: *Reader, comptime T: type) Error!T {
        switch (@typeInfo(T)) {
            .bool => {
                const b = try r.byte();
                if (b > 1) return error.BadBlock;
                return b == 1;
            },
            .int => return r.int(T),
            .@"enum" => return std.enums.fromInt(T, try r.int(std.meta.BackingInt(T))) orelse error.BadBlock,
            .optional => |o| {
                if (!try r.get(bool)) return null;
                return try r.get(o.child);
            },
            .pointer => |p| switch (p.size) {
                .slice => {
                    const out = try r.a.alloc(p.child, try r.count());
                    // For the reads of the channel, which are `gpa`'s: an
                    // arena frees the rest.
                    errdefer r.a.free(out);
                    for (out) |*x| x.* = try r.get(p.child);
                    return out;
                },
                .one => {
                    const x = try r.a.create(p.child);
                    errdefer r.a.destroy(x);
                    x.* = try r.get(p.child);
                    return x;
                },
                .many, .c => @compileError("own/Block.zig: no block reads " ++ @typeName(T)),
            },
            .@"struct" => return if (T == Contract.Made) r.getMade() else r.getStruct(T),
            else => @compileError("own/Block.zig: no block reads " ++ @typeName(T)),
        }
    }

    fn getStruct(r: *Reader, comptime T: type) Error!T {
        if (comptime !fieldwise(T)) @compileError("own/Block.zig: no block reads " ++ @typeName(T) ++ " field by field");
        var out: T = undefined;
        const info = @typeInfo(T).@"struct";
        inline for (info.field_names, info.field_types) |name, F| @field(out, name) = try r.get(F);
        return out;
    }

    fn getLabel(r: *Reader) Error!u64 {
        const b = try r.byte();
        if (b & 0x70 != 0) return error.BadBlock;
        const kind = std.enums.fromInt(Loc.LabelKind, @as(u4, @truncate(b))) orelse return error.BadBlock;
        const payload: u32 = if (fieldPayload(kind))
            r.remap.field(r.remap.ctx, try r.string()) orelse return error.BadBlock
        else
            try r.int(u32);
        if (payload > std.math.maxInt(u27)) return error.BadBlock;
        var l: Loc.Label = .{ .kind = kind, .cyc = b & 0x80 != 0, .payload = @intCast(payload), .head = 0 };
        if (typeHead(l)) l.head = try r.typeId();
        return l.word();
    }

    /// Each layout with its tail appended, the tails in the order they
    /// depend on each other: a tail that names a layout with none, or one
    /// that comes back to itself, is a bad block.
    fn resolveTails(a: Allocator, layouts: []?[]const Contract.ExEntry, tails: []Writer.Tail) Error!void {
        // 0 for a layout not yet whole, 1 while its chain is followed, 2 when whole.
        const state = try a.alloc(u8, layouts.len);
        @memset(state, 0);
        // The labels the tails add, at most `max_bytes` of them: a block that
        // would add more (one made by hand, whose tails each add a label to
        // every entry below) is a bad block, read as a miss.
        var budget: usize = max_bytes;
        var chain: std.ArrayList(u32) = .empty;
        for (0..layouts.len) |start| {
            var at: u32 = @intCast(start);
            chain.clearRetainingCapacity();
            while (state[at] == 0 and tails[at].layout != 0) {
                state[at] = 1;
                try chain.append(a, at);
                at = tails[at].layout - 1;
            }
            if (state[at] == 1) return error.BadBlock;
            state[at] = 2;
            while (chain.pop()) |i| {
                const t = tails[i];
                const own = layouts[i] orelse return error.BadBlock;
                const under = layouts[t.layout - 1] orelse return error.BadBlock;
                for (under) |e| {
                    if (e.labels.len + 1 > budget) return error.BadBlock;
                    budget -= e.labels.len + 1;
                }
                const whole = try a.alloc(Contract.ExEntry, own.len + under.len);
                @memcpy(whole[0..own.len], own);
                for (under, whole[own.len..]) |e, *to| {
                    const labels = try a.alloc(u64, e.labels.len + 1);
                    labels[0] = t.label;
                    @memcpy(labels[1..], e.labels);
                    to.* = .{ .labels = labels, .kind = e.kind };
                }
                layouts[i] = whole;
                state[i] = 2;
            }
        }
    }

    fn getPublished(r: *Reader, p: *Contract.Published) Error!void {
        const layouts = try r.a.alloc(?[]const Contract.ExEntry, try r.count());
        p.layouts = layouts;
        // Each layout's tail (`Writer.tailOf`): the layout it repeats plus
        // one, 0 for none, and the label above it.
        const tails = try r.a.alloc(Writer.Tail, layouts.len);
        @memset(tails, .{});
        for (layouts, tails) |*lo, *tail| {
            lo.* = null;
            if (!try r.get(bool)) continue;
            const es = try r.a.alloc(Contract.ExEntry, try r.count());
            var prev: []const u64 = &.{};
            for (es) |*e| {
                const kind = try r.get(Loc.Kind);
                const shared = try r.int(u32);
                if (shared > prev.len) return error.BadBlock;
                const more = try r.count();
                const labels = try r.a.alloc(u64, shared + more);
                @memcpy(labels[0..shared], prev[0..shared]);
                for (labels[shared..]) |*l| l.* = try r.getLabel();
                e.* = .{ .labels = labels, .kind = kind };
                prev = labels;
            }
            lo.* = es;
            tail.layout = try r.int(u32);
            if (tail.layout > layouts.len) return error.BadBlock;
            if (tail.layout != 0) tail.label = try r.getLabel();
        }
        try resolveTails(r.a, layouts, tails);
        const contracts = try r.a.alloc(?*const Contract.Contract, try r.count());
        p.contracts = contracts;
        for (contracts) |*co| {
            co.* = null;
            if (!try r.get(bool)) continue;
            co.* = try r.get(*const Contract.Contract);
        }
        const derived = try r.a.alloc(Contract.DerivedFact, try r.count());
        p.derived = derived;
        for (derived) |*f| {
            const ty = try r.typeId();
            const kind = try r.byte();
            f.* = .{ .type = ty, .kind = kind, .effect = try r.get(Contract.Effect) };
        }
        // The writer stored the facts in the order of its own type ids. This
        // session's ids of the same types need not rise the same way, and
        // `Contract.derivedFact` searches by them (#2743).
        std.mem.sort(Contract.DerivedFact, derived, {}, Contract.derivedBefore);
        p.js = try r.get([]const bool);
        p.keeps_messages = try r.get(bool);
        p.views = try r.get([]const bool);
        // A fact for each declaration, or none (`Check.Mod.viewRoots`).
        if (p.views.len != 0 and p.views.len != p.contracts.len) return error.BadBlock;
        const mc = try r.a.alloc(Contract.MsgCtor, try r.count());
        for (mc) |*c| {
            const ty = try r.typeId();
            const ordinal = try r.int(u32);
            const bare_any = try r.get(bool);
            const call_bad = try r.getPaths();
            c.* = .{ .type = ty, .ordinal = ordinal, .bare_any = bare_any, .call_bad = call_bad, .bare_bad = try r.getPaths() };
        }
        p.msg_ctors = mc;
        p.msg_kept = try r.getTypes();
        p.msg_made = try r.getTypes();
        p.msg_decodes = try r.get(bool);
    }

    fn getPaths(r: *Reader) Error![]const []const u64 {
        const out = try r.a.alloc([]const u64, try r.count());
        for (out) |*path| {
            const arg = try r.int(u32);
            const ls = try r.a.alloc(u64, 1 + try r.count());
            ls[0] = arg;
            for (ls[1..]) |*l| l.* = try r.getLabel();
            path.* = ls;
        }
        return out;
    }

    /// A set of types, sorted by this session's ids: the writer's ids of
    /// the same types need not rise the same way (#2743).
    fn getTypes(r: *Reader) Error![]const u32 {
        const out = try r.a.alloc(u32, try r.count());
        for (out) |*t| t.* = try r.typeId();
        std.mem.sort(u32, out, {}, std.sort.asc(u32));
        return out;
    }
};

/// The block `bytes`, read into the reader's session. `error.BadBlock`: the
/// bytes are no block of this compiler, a name has no id in this session,
/// or a contract does not agree with the layouts it names.
pub fn read(gpa: Allocator, bytes: []const u8, remap: Remap) Error!Loaded {
    if (bytes.len < header_len + 4 or bytes.len > max_bytes + header_len + 4) return error.BadBlock;
    if (!std.mem.eql(u8, bytes[0..magic.len], magic)) return error.BadBlock;
    if (std.mem.readInt(u32, bytes[magic.len..][0..4], .little) != version) return error.BadBlock;
    // Every byte after the digest is as it was written, or the block is a miss.
    if (!std.mem.eql(u8, bytes[magic.len + 4 ..][0..16], &iface_bytes.hash(bytes[header_len..]))) return error.BadBlock;
    var r: Reader = .{ .bytes = bytes, .at = header_len, .a = gpa, .remap = remap };

    // The table of strings: slices of `bytes`, which outlive the read.
    var table: std.ArrayList([]const u8) = .empty;
    defer table.deinit(gpa);
    const strings = try r.count();
    try table.ensureTotalCapacityPrecise(gpa, strings);
    for (0..strings) |_| {
        const len = try r.count();
        table.appendAssumeCapacity(r.bytes[r.at..][0..len]);
        r.at += len;
    }
    r.strings = table.items;

    var out: Loaded = .{};
    errdefer out.deinit(gpa);
    if (try r.get(bool)) {
        const p = try gpa.create(Contract.Published);
        p.* = .{ .arena = .init(gpa) };
        out.published = p;
        r.a = p.arena.allocator();
        try r.getPublished(p);
        if (!valid(p)) return error.BadBlock;
    }
    r.a = gpa;
    out.channel.clean = try r.get(bool);
    out.channel.writes = try r.get([]const Hoists.Write);
    out.channel.demands = try r.get([]const u32);
    out.reads = try r.get([]const Reads.Read);
    out.record_calls = try r.get([]const u32);
    out.records_read = try r.get(bool);
    out.records = try r.get(bool);
    out.library_read = try r.get(bool);
    out.library = try r.get(bool);
    out.unwalked = try r.get(bool);
    if (out.unwalked and (out.published != null or out.channel.writes.len != 0 or out.channel.demands.len != 0)) return error.BadBlock;
    if (r.left() != 0) return error.BadBlock;
    // The calls by instruction, ascending, each once (`Lower.checkedRecordCall`'s search).
    for (out.record_calls, 0..) |c, i| {
        if (i != 0 and out.record_calls[i - 1] >= c) return error.BadBlock;
    }
    // The writes by instruction, ascending, each once (`Hoists.Table.find`).
    for (out.channel.writes, 0..) |w, i| {
        if (i != 0 and out.channel.writes[i - 1].inst >= w.inst) return error.BadBlock;
    }
    // The demands likewise (`MarkupTree`'s search).
    for (out.channel.demands, 0..) |d, i| {
        if (i != 0 and out.channel.demands[i - 1] >= d) return error.BadBlock;
    }
    return out;
}

// ---- what a reader may index ---------------------------------------------------

fn entriesOf(p: *const Contract.Published, layout: u32) ?usize {
    if (layout >= p.layouts.len) return null;
    return (p.layouts[layout] orelse return null).len;
}

/// Whether the offsets `off` are those of the layouts `layouts[0..arity]`, and their end.
fn offsets(p: *const Contract.Published, arity: u32, layouts: []const u32, off: []const u32) ?usize {
    if (layouts.len != @as(usize, arity) + 1 or off.len != @as(usize, arity) + 1) return null;
    var at: usize = 0;
    for (0..arity) |j| {
        if (off[j] != at) return null;
        at += entriesOf(p, layouts[j]) orelse return null;
    }
    if (off[arity] != at) return null;
    _ = entriesOf(p, layouts[arity]) orelse return null;
    return at;
}

/// Whether each source of `srcs` names a parameter and an entry that
/// contract `c` has: a reader indexes the contract's layouts with them.
fn srcsValid(p: *const Contract.Published, c: *const Contract.Contract, srcs: []const Contract.Src) bool {
    for (srcs) |s| {
        if (s.p != 0 and (s.p - 1) / 2 >= c.arity) return false;
        switch (s.kind) {
            .outside, .twice, .fresh => {},
            // A decoding run of the schema at parameter `a`; `e` is a site.
            .decoded => if (s.a >= c.arity) return false,
            .param => {
                if (s.a >= c.arity) return false;
                if (s.e >= entriesOf(p, c.layouts[s.a]).?) return false;
            },
            .answer => {
                if (s.a >= c.arity) return false;
                if (c.fns[s.a]) |g| if (s.e >= entriesOf(p, g.layouts[g.arity]).?) return false;
            },
            // The functions held at a parameter location: an index of `flags`.
            .held => {
                if (s.a >= c.flags.len) return false;
                if (c.heldAt(s.a)) |g| if (s.e >= entriesOf(p, g.layouts[g.arity]).?) return false;
            },
        }
    }
    return true;
}

fn renewValid(p: *const Contract.Published, c: *const Contract.Contract, renew: []const ?[]const Contract.Src) bool {
    if (renew.len != 0 and renew.len != c.flags.len) return false;
    for (renew) |r| if (r) |srcs| if (!srcsValid(p, c, srcs)) return false;
    return true;
}

/// Whether every index that a reader of contract `c` of `p` takes from it
/// is inside what it names (`Contract.Reader`, `Frame.applyAt`,
/// `Frame.madeVal`): its layouts are layouts of the block, its offsets are
/// those of its layouts, each table by entry has an entry for each, and
/// each source names a parameter and an entry of the contract. So are the
/// contracts of the functions it answers, at any depth (`depth` bounds a
/// block that nests them without end).
fn contractValid(p: *const Contract.Published, c: *const Contract.Contract, depth: u32) bool {
    if (depth > 64) return false;
    const n = offsets(p, c.arity, c.layouts, c.off) orelse return false;
    if (c.flags.len != n) return false;
    if (c.res.len != entriesOf(p, c.layouts[c.arity]).?) return false;
    if (c.fns.len != c.arity) return false;
    if (c.held.len != 0 and c.held.len != c.flags.len) return false;
    if (c.fn_known.len != 0 and c.fn_known.len != c.res.len) return false;
    if (c.dup_at.len != 0 and c.dup_at.len != c.res.len) return false;
    // The function contracts first: a source of the kind `answer` or `held` reads one.
    for ([_][]const ?*const Contract.Fn{ c.fns, c.held }) |fs| for (fs) |fo| {
        const g = fo orelse continue;
        const gn = offsets(p, g.arity, g.layouts, g.off) orelse return false;
        if (g.supply.len != gn or g.free.len != gn) return false;
        if (g.ans_escapes_at.len != 0 and g.ans_escapes_at.len != (entriesOf(p, g.layouts[g.arity]) orelse return false)) return false;
        if (g.ans_own_at.len != 0 and g.ans_own_at.len != (entriesOf(p, g.layouts[g.arity]) orelse return false)) return false;
        if (g.hands.len != 0 and g.hands.len != g.arity) return false;
    };
    for (c.res) |srcs| if (!srcsValid(p, c, srcs)) return false;
    for ([_][]const ?*const Contract.Fn{ c.fns, c.held }) |fs| for (fs) |fo| {
        const g = fo orelse continue;
        for (g.supply) |srcs| if (!srcsValid(p, c, srcs)) return false;
    };
    if (!renewValid(p, c, c.renew)) return false;
    // The moments (kernel §13 item 11): each index is one of `flags`.
    for (c.moments) |mo| {
        if ((mo.h != Contract.none and mo.h >= c.flags.len) or mo.k >= c.flags.len) return false;
        for ([_][]const Contract.Held{ mo.held, mo.after }) |hs| for (hs) |x| {
            if (x.loc >= c.flags.len) return false;
            if (!srcsValid(p, c, &.{x.src})) return false;
        };
        for (mo.wrote) |w| if (w >= c.flags.len) return false;
    }
    for (c.paths) |path| {
        if (path.writes.len != 0 and path.writes.len != c.flags.len) return false;
        if (!renewValid(p, c, path.renew)) return false;
    }
    if (c.answers_at.len != 0 and c.answers_at.len != c.res.len) return false;
    // The arms (kernel §6 rule 7, *A callee's arms*): one constructor fact
    // of each kind for each arm, a parameter of the contract, and a
    // contract of the same parameters for each.
    if (c.arm_sel.len != c.arms.len or c.arm_ans.len != c.arms.len) return false;
    if (c.arms.len != 0 and c.arm_param != Contract.arm_any and c.arm_param >= c.arity) return false;
    if (c.whole != Contract.none and c.whole >= c.arity) return false;
    for (c.arms) |a| if (a.contract.arity != c.arity or !std.mem.eql(u32, a.contract.layouts, c.layouts)) return false;
    // Every contract it holds (`Contract.nested`).
    var it = Contract.nested(c);
    while (it.next()) |xs| for (xs) |x| if (!contractValid(p, x.contract, depth + 1)) return false;
    return true;
}

/// Whether every index that a reader of `p` takes from it is inside what it
/// names (`contractValid`), and its derived facts are in the order that
/// `Contract.derivedFact` searches.
pub fn valid(p: *const Contract.Published) bool {
    for (p.contracts) |co| {
        const c = co orelse continue;
        if (!contractValid(p, c, 0)) return false;
    }
    // Sorted by type and method, each once: `Contract.derivedFact` searches it.
    for (p.derived, 0..) |f, i| {
        if (i == 0) continue;
        const b = p.derived[i - 1];
        if (b.type > f.type or (b.type == f.type and b.kind >= f.kind)) return false;
    }
    // Sorted, each once: an importer searches them (`Check.Mod.sortedHas`).
    for ([_][]const u32{ p.msg_kept, p.msg_made }) |ts| for (ts, 0..) |t, i| {
        if (i != 0 and ts[i - 1] >= t) return false;
    };
    return true;
}

// ---- equality ------------------------------------------------------------------

fn eq(comptime T: type, a: T, b: T) bool {
    switch (@typeInfo(T)) {
        .bool, .int, .@"enum" => return a == b,
        .optional => |o| {
            const x = a orelse return b == null;
            const y = b orelse return false;
            return eq(o.child, x, y);
        },
        .pointer => |p| switch (p.size) {
            .slice => {
                if (a.len != b.len) return false;
                for (a, b) |x, y| if (!eq(p.child, x, y)) return false;
                return true;
            },
            .one => return eq(p.child, a.*, b.*),
            .many, .c => @compileError("own/Block.zig: no block compares " ++ @typeName(T)),
        },
        .array => |arr| {
            for (a, b) |x, y| if (!eq(arr.child, x, y)) return false;
            return true;
        },
        .@"struct" => |info| {
            inline for (info.field_names, info.field_types) |name, F| {
                if (!eq(F, @field(a, name), @field(b, name))) return false;
            }
            return true;
        },
        else => @compileError("own/Block.zig: no block compares " ++ @typeName(T)),
    }
}

/// Whether two modules' published contracts are the same, field for field:
/// each layout number, each null, each label, each flag and each source.
pub fn samePublished(a: ?*const Contract.Published, b: ?*const Contract.Published) bool {
    const x = a orelse return b == null;
    const y = b orelse return false;
    return eq([]const ?[]const Contract.ExEntry, x.layouts, y.layouts) and
        eq([]const ?*const Contract.Contract, x.contracts, y.contracts) and
        eq([]const Contract.DerivedFact, x.derived, y.derived) and
        eq([]const bool, x.js, y.js) and
        x.keeps_messages == y.keeps_messages and
        eq([]const bool, x.views, y.views) and
        eq([]const Contract.MsgCtor, x.msg_ctors, y.msg_ctors) and
        eq([]const u32, x.msg_kept, y.msg_kept) and
        eq([]const u32, x.msg_made, y.msg_made) and
        x.msg_decodes == y.msg_decodes;
}

/// Whether a block read back is what was written (kernel §7.1): the check
/// that a safe build makes of each block.
pub fn same(m: Module, l: *const Loaded) bool {
    return samePublished(m.published, l.published) and
        m.channel.clean == l.channel.clean and
        eq([]const Hoists.Write, m.channel.writes, l.channel.writes) and
        eq([]const u32, m.channel.demands, l.channel.demands) and
        eq([]const Reads.Read, m.reads, l.reads) and
        eq([]const u32, m.record_calls, l.record_calls) and
        m.records_read == l.records_read and
        m.records == l.records and
        m.library_read == l.library_read and
        m.library == l.library and
        m.unwalked == l.unwalked;
}

// ---- tests ---------------------------------------------------------------------

const testing = std.testing;

/// A session of the tests: field `rank` is named `f<rank + shift>`, type
/// `id` is `T<id + shift>` of module `M`.
const TestSession = struct {
    shift: u32 = 0,
    /// The type ids fall where the writer's rise.
    flip: bool = false,
    missing_type: ?u32 = null,
    buf: [8][24]u8 = undefined,
    next: usize = 0,

    fn text(s: *TestSession, comptime prefix: []const u8, x: u32) []const u8 {
        const slot = &s.buf[s.next % s.buf.len];
        s.next += 1;
        return std.fmt.bufPrint(slot, prefix ++ "{d}", .{x}) catch unreachable;
    }

    fn field(ctx: *anyopaque, rank: u32) ?[]const u8 {
        const s: *TestSession = @ptrCast(@alignCast(ctx));
        return s.text("f", rank);
    }
    fn typeOf(ctx: *anyopaque, id: u32) ?TypeName {
        const s: *TestSession = @ptrCast(@alignCast(ctx));
        if (s.missing_type == id) return null;
        return .{ .package = 1, .module = "M", .name = s.text("T", id) };
    }
    fn rankOf(ctx: *anyopaque, name: []const u8) ?u32 {
        const s: *TestSession = @ptrCast(@alignCast(ctx));
        if (name.len < 2 or name[0] != 'f') return null;
        return (std.fmt.parseInt(u32, name[1..], 10) catch return null) + s.shift;
    }
    fn typeId(ctx: *anyopaque, n: TypeName) ?u32 {
        const s: *TestSession = @ptrCast(@alignCast(ctx));
        if (n.package != 1 or !std.mem.eql(u8, n.module, "M") or n.name.len < 2 or n.name[0] != 'T') return null;
        const id = std.fmt.parseInt(u32, n.name[1..], 10) catch return null;
        if (s.missing_type == id) return null;
        return if (s.flip) 1000 - id else id + s.shift;
    }
    fn moduleOf(ctx: *anyopaque, index: u32) ?ModuleName {
        const s: *TestSession = @ptrCast(@alignCast(ctx));
        return .{ .package = 0, .name = s.text("Mod", index) };
    }
    fn moduleIndex(ctx: *anyopaque, n: ModuleName) ?u32 {
        const s: *TestSession = @ptrCast(@alignCast(ctx));
        if (n.package != 0 or n.name.len < 4 or !std.mem.startsWith(u8, n.name, "Mod")) return null;
        return (std.fmt.parseInt(u32, n.name[3..], 10) catch return null) + s.shift;
    }
    fn names(s: *TestSession) Names {
        return .{ .ctx = s, .field = field, .type = typeOf, .module = moduleOf };
    }
    fn remap(s: *TestSession) Remap {
        return .{ .ctx = s, .field = rankOf, .type = typeId, .module = moduleIndex };
    }
};

test "the derived facts of a block are in the order of the reader's type ids" {
    // #2743. The writer stores the facts in the order of its own type ids.
    // A reader whose ids of the same types fall where the writer's rise got
    // them back in the writer's order: `valid` refused the block, and the
    // module was checked again though its entry was in the cache. No session
    // gives the types of one module another order today (`Types.build`), so
    // the sort is a guard, and only a reader made for the test shows it.
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try testModule(arena_state.allocator());
    @constCast(m.published.?).derived = try arena_state.allocator().dupe(Contract.DerivedFact, &.{
        .{ .type = 5, .kind = 0, .effect = .{ .writes = true } },
        .{ .type = 5, .kind = 1, .effect = .{ .hosts = true } },
        .{ .type = 9, .kind = 0, .effect = .{ .keeps = true } },
    });
    var s: TestSession = .{};
    const bytes = (try write(testing.allocator, m, s.names())).?;
    defer testing.allocator.free(bytes);
    var other: TestSession = .{ .flip = true };
    var back = try read(testing.allocator, bytes, other.remap());
    defer back.deinit(testing.allocator);
    const p = back.published.?;
    try testing.expect(valid(p));
    try testing.expectEqual(@as(u32, 991), p.derived[0].type);
    try testing.expect(Contract.derivedFact(p, 991, 0).?.keeps);
    try testing.expect(Contract.derivedFact(p, 995, 0).?.writes);
    try testing.expect(Contract.derivedFact(p, 995, 1).?.hosts);
}

/// A module with one contract over two layouts: `{ f7 : List a }` and a
/// constructor's argument of type 5.
fn testModule(arena: Allocator) Allocator.Error!Module {
    const Label = Loc.Label;
    const l_field: Label = .{ .kind = .field, .payload = 7, .cyc = false, .head = 0 };
    const l_elem: Label = .{ .kind = .elem, .payload = 0, .cyc = false, .head = 0 };
    const l_ctor: Label = .{ .kind = .ctor_arg, .payload = (1 << 12) | 2, .cyc = true, .head = 5 };
    const l_member: Label = .{ .kind = .member, .payload = @backingInt(Loc.Kind.list), .cyc = true, .head = 9 };
    const l_var: Label = .{ .kind = .member, .payload = @backingInt(Loc.Kind.@"var"), .cyc = true, .head = 0 };
    const layouts = try arena.alloc(?[]const Contract.ExEntry, 3);
    layouts[0] = try arena.dupe(Contract.ExEntry, &.{
        .{ .labels = try arena.dupe(u64, &.{l_field.word()}), .kind = .list },
        .{ .labels = try arena.dupe(u64, &.{ l_field.word(), l_elem.word() }), .kind = .@"var" },
    });
    layouts[1] = null;
    layouts[2] = try arena.dupe(Contract.ExEntry, &.{
        .{ .labels = try arena.dupe(u64, &.{ l_ctor.word(), l_member.word(), l_var.word() }), .kind = .list },
    });
    const g = try arena.create(Contract.Fn);
    g.* = .{
        .arity = 1,
        .layouts = try arena.dupe(u32, &.{ 2, 2 }),
        .off = try arena.dupe(u32, &.{ 0, 1 }),
        .supply = try arena.dupe([]const Contract.Src, &.{try arena.dupe(Contract.Src, &.{.{ .kind = .param, .a = 0, .e = 1 }})}),
        .free = try arena.dupe(bool, &.{true}),
        .called = true,
        .kept_out = true,
    };
    // A function that the contract answers: a lambda of the module with two
    // captures, and a declaration of module 4.
    const inner = try arena.create(Contract.Contract);
    inner.* = .{
        .arity = 0,
        .layouts = try arena.dupe(u32, &.{2}),
        .off = try arena.dupe(u32, &.{0}),
        .flags = &.{},
        .res = try arena.dupe([]const Contract.Src, &.{try arena.dupe(Contract.Src, &.{Contract.Src.fresh(1, false)})}),
        .fns = &.{},
    };
    const c = try arena.create(Contract.Contract);
    c.* = .{
        .arity = 2,
        .layouts = try arena.dupe(u32, &.{ 0, 2, 2 }),
        .off = try arena.dupe(u32, &.{ 0, 2, 3 }),
        .flags = try arena.dupe(Contract.Flags, &.{ Contract.flag_w | Contract.flag_r, 0, Contract.flag_e }),
        .res = try arena.dupe([]const Contract.Src, &.{try arena.dupe(Contract.Src, &.{ .outside, Contract.Src.fresh(3, true), .{ .kind = .answer, .a = 1, .e = 0 }, .{ .kind = .param, .a = 0, .e = 1, .p = Contract.Src.posOf(1, 1), .same_place = true }, .{ .kind = .held, .a = 2, .e = 0 } })}),
        .fns = try arena.dupe(?*const Contract.Fn, &.{ null, g }),
        .nonlinear = true,
        .old_result = false,
        .hosts = true,
        .held = try arena.dupe(?*const Contract.Fn, &.{ null, null, g }),
        .fn_known = try arena.dupe(bool, &.{true}),
        .answers = try arena.dupe(Contract.Made, &.{
            .{ .contract = inner, .inst = 12, .decl = .{ Contract.none, Contract.none }, .own_params = 1, .caps = try arena.dupe(u32, &.{ 0, Contract.none }) },
            .{ .contract = inner, .inst = Contract.none, .decl = .{ 4, 2 }, .own_params = 0, .caps = &.{} },
        }),
        .renew = try arena.dupe(?[]const Contract.Src, &.{ null, try arena.dupe(Contract.Src, &.{.twice}), null }),
        .paths = try arena.dupe(Contract.Path, &.{
            .{ .writes = try arena.dupe(bool, &.{ true, false, false }) },
            .{ .writes = try arena.dupe(bool, &.{ false, false, false }), .renew = try arena.dupe(?[]const Contract.Src, &.{ null, null, &.{} }) },
        }),
    };
    const p = try arena.create(Contract.Published);
    p.* = .{
        .arena = undefined,
        .layouts = layouts,
        .contracts = try arena.dupe(?*const Contract.Contract, &.{ null, c }),
        .derived = try arena.dupe(Contract.DerivedFact, &.{ .{ .type = 5, .kind = 0, .effect = .{ .writes = true } }, .{ .type = 5, .kind = 1, .effect = .{ .hosts = true } } }),
        .js = try arena.dupe(bool, &.{ true, false }),
        .keeps_messages = false,
        .views = try arena.dupe(bool, &.{ false, true }),
    };
    return .{
        .published = p,
        .channel = .{ .clean = true, .writes = try arena.dupe(Hoists.Write, &.{ .{ .inst = 3, .kind = .writer }, .{ .inst = 9, .kind = .update, .callers = true } }), .demands = try arena.dupe(u32, &.{ 3, 6, 9 }) },
        .reads = try arena.dupe(Reads.Read, &.{.{ .decl = 1, .demand = 2, .inst = 3, .holder = 4, .path_len = 5, .placement = 6, .phase = 1 }}),
        .record_calls = try arena.dupe(u32, &.{ 4, 11 }),
    };
}

test "a block read back in the session that wrote it is what was written" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try testModule(arena_state.allocator());
    var s: TestSession = .{};
    const bytes = (try write(testing.allocator, m, s.names())).?;
    defer testing.allocator.free(bytes);
    var back = try read(testing.allocator, bytes, s.remap());
    defer back.deinit(testing.allocator);
    try testing.expect(same(m, &back));
    // A field that differs is seen.
    @constCast(back.published.?.contracts[1].?).hosts = false;
    try testing.expect(!same(m, &back));
}

test "a block read in another session has that session's ranks and type ids, and nothing else changes" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try testModule(arena_state.allocator());
    var s: TestSession = .{};
    const bytes = (try write(testing.allocator, m, s.names())).?;
    defer testing.allocator.free(bytes);
    var other: TestSession = .{ .shift = 100 };
    var back = try read(testing.allocator, bytes, other.remap());
    defer back.deinit(testing.allocator);
    const p = back.published.?;
    const field: Loc.Label = @bitCast(p.layouts[0].?[0].labels[0]);
    try testing.expectEqual(@as(u27, 107), field.payload);
    const ctor: Loc.Label = @bitCast(p.layouts[2].?[0].labels[0]);
    try testing.expectEqual(@as(u32, 105), ctor.head);
    try testing.expectEqual(@as(u27, (1 << 12) | 2), ctor.payload);
    const member: Loc.Label = @bitCast(p.layouts[2].?[0].labels[1]);
    try testing.expectEqual(@as(u32, 109), member.head);
    const variable: Loc.Label = @bitCast(p.layouts[2].?[0].labels[2]);
    try testing.expectEqual(@as(u32, 0), variable.head);
    try testing.expectEqual(@as(u32, 105), p.derived[0].type);
    // A contract holds one id of a session: the module of a declaration it
    // answers. The lambda it answers has none.
    const answers = p.contracts[1].?.answers.?;
    try testing.expectEqual([2]u32{ Contract.none, Contract.none }, answers[0].decl);
    try testing.expectEqual([2]u32{ 104, 2 }, answers[1].decl);
    @constCast(answers)[1].decl[0] = 4;
    try testing.expect(eq([]const ?*const Contract.Contract, m.published.?.contracts, p.contracts));
    try testing.expect(!p.keeps_messages);
    try testing.expect(!same(m, &back));
}

test "a module that was not walked has a block that says so" {
    var s: TestSession = .{};
    const bytes = (try write(testing.allocator, .{}, s.names())).?;
    defer testing.allocator.free(bytes);
    var back = try read(testing.allocator, bytes, s.remap());
    defer back.deinit(testing.allocator);
    try testing.expect(back.published == null and back.channel.writes.len == 0 and back.reads.len == 0);
}

test "an id that the session cannot name: no block; a name that the reader does not have: a miss" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try testModule(arena_state.allocator());
    var s: TestSession = .{ .missing_type = 9 };
    try testing.expect(try write(testing.allocator, m, s.names()) == null);
    var full: TestSession = .{};
    const bytes = (try write(testing.allocator, m, full.names())).?;
    defer testing.allocator.free(bytes);
    try testing.expectError(error.BadBlock, read(testing.allocator, bytes, s.remap()));
}

test "a label whose head no rule reads: no block" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    const odd: Loc.Label = .{ .kind = .index, .payload = 1, .cyc = false, .head = 4 };
    const layouts = try arena.alloc(?[]const Contract.ExEntry, 1);
    layouts[0] = try arena.dupe(Contract.ExEntry, &.{.{ .labels = try arena.dupe(u64, &.{odd.word()}), .kind = .list }});
    var p: Contract.Published = .{ .arena = undefined, .layouts = layouts };
    var s: TestSession = .{};
    try testing.expect(try write(testing.allocator, .{ .published = &p }, s.names()) == null);
}

test "each damaged block is a miss: every cut, and every bit changed" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try testModule(arena_state.allocator());
    var s: TestSession = .{};
    const bytes = (try write(testing.allocator, m, s.names())).?;
    defer testing.allocator.free(bytes);
    for (0..bytes.len) |n| try testing.expectError(error.BadBlock, read(testing.allocator, bytes[0..n], s.remap()));
    // One changed bit, anywhere: the digest says so. Before the digest a
    // changed flag of a contract decoded as another contract.
    const copy = try testing.allocator.dupe(u8, bytes);
    defer testing.allocator.free(copy);
    for (0..copy.len) |i| for (0..8) |bit| {
        copy[i] = bytes[i] ^ (@as(u8, 1) << @intCast(bit));
        defer copy[i] = bytes[i];
        try testing.expectError(error.BadBlock, read(testing.allocator, copy, s.remap()));
    };
    // And bytes after the block's end.
    const longer = try std.mem.concat(testing.allocator, u8, &.{ bytes, &.{0} });
    defer testing.allocator.free(longer);
    try testing.expectError(error.BadBlock, read(testing.allocator, longer, s.remap()));
}

test "the structure checks hold with no digest: a changed byte decodes to a block that a reader can index, or is a miss (first half)" {
    try changedBytes(0, 2);
}

test "the structure checks hold with no digest: a changed byte decodes to a block that a reader can index, or is a miss (second half)" {
    try changedBytes(1, 2);
}

/// Each byte of part `part` of `parts` of the block, changed three ways
/// (the tests above). The two halves are one sweep split in two, so each
/// test stays within the budget of one test.
fn changedBytes(part: usize, parts: usize) !void {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try testModule(arena_state.allocator());
    var s: TestSession = .{};
    const bytes = (try write(testing.allocator, m, s.names())).?;
    defer testing.allocator.free(bytes);
    // The digest made right again after each change: what the checks below
    // it do alone. No read outside the bytes and no leak (the test allocator).
    const copy = try testing.allocator.dupe(u8, bytes);
    defer testing.allocator.free(copy);
    const span = copy.len - header_len;
    const from = header_len + span * part / parts;
    const to = header_len + span * (part + 1) / parts;
    for (from..to) |i| for ([_]u8{ 1, 0x80, 0xff }) |x| {
        copy[i] = bytes[i] ^ x;
        defer copy[i] = bytes[i];
        const digest = iface_bytes.hash(copy[header_len..]);
        @memcpy(copy[magic.len + 4 ..][0..16], &digest);
        var back = read(testing.allocator, copy, s.remap()) catch |err| switch (err) {
            error.BadBlock => continue,
            error.OutOfMemory => return err,
        };
        defer back.deinit(testing.allocator);
        if (back.published) |p| try testing.expect(valid(p));
    };
}

test "the entries of a layout share their first labels: a chain of locations is written once" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const arena = arena_state.allocator();
    // One layout of `depth` entries, entry `i` the path of the first `i + 1`
    // labels: with each path whole the labels are depth²/2.
    const depth = 200;
    const path = try arena.alloc(u64, depth);
    for (path, 0..) |*l, i| l.* = (Loc.Label{ .kind = .index, .payload = @intCast(i % 7), .cyc = false, .head = 0 }).word();
    const es = try arena.alloc(Contract.ExEntry, depth);
    for (es, 0..) |*e, i| e.* = .{ .labels = path[0 .. i + 1], .kind = .list };
    const layouts = try arena.alloc(?[]const Contract.ExEntry, 1);
    layouts[0] = es;
    var p: Contract.Published = .{ .arena = undefined, .layouts = layouts };
    var s: TestSession = .{};
    const m: Module = .{ .published = &p };
    const bytes = (try write(testing.allocator, m, s.names())).?;
    defer testing.allocator.free(bytes);
    // 14 bytes for each entry (its kind, two counts, one label), not 5 for
    // each of its labels.
    try testing.expect(bytes.len < depth * 16 + 256);
    var back = try read(testing.allocator, bytes, s.remap());
    defer back.deinit(testing.allocator);
    try testing.expect(same(m, &back));
}

test "a contract that names a layout or an entry that the block does not have is not valid" {
    var arena_state: std.heap.ArenaAllocator = .init(testing.allocator);
    defer arena_state.deinit();
    const m = try testModule(arena_state.allocator());
    const p = @constCast(m.published.?);
    try testing.expect(valid(p));
    const c = @constCast(p.contracts[1].?);
    const layouts = @constCast(c.layouts);
    layouts[0] = 1; // a layout that the block does not fill
    try testing.expect(!valid(p));
    layouts[0] = 0;
    const res = @constCast(c.res[0]);
    res[3].e = 2; // parameter 0 has two entries
    try testing.expect(!valid(p));
    res[3].e = 1;
    res[2].e = 1; // the function at parameter 1 answers one entry
    try testing.expect(!valid(p));
    res[2].e = 0;
    try testing.expect(valid(p));
    res[4].a = 3; // the contract has three parameter locations
    try testing.expect(!valid(p));
    res[4].a = 2;
    // A contract that it answers is checked as it is.
    const inner_layouts = @constCast(c.answers.?[0].contract.layouts);
    inner_layouts[0] = 1;
    try testing.expect(!valid(p));
    inner_layouts[0] = 2;
    try testing.expect(valid(p));
}
