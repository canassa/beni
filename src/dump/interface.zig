//! `beni dump --stage=interface` (docs/design/checker.md §2, §7): a module's
//! interface as text, so the record the whole firewall rests on has an
//! OUTPUT the black-box suite and the corpus goldens can assert without
//! importing it.
//!
//! ```
//! module Tree
//!   type Node a (2 ctors)
//!     Leaf
//!     Branch/2
//!   opaque type Handle
//!   foreign type Int (equatable)
//!   alias Pair a
//!   value map
//!   foreign value length
//! ```
//!
//! Types first, then schema namespaces and values, each already in name
//! order in the record itself — the dump prints the tables as they are,
//! which is what makes a golden here a statement about the record and not
//! about the printer. Schema rows include their complete member and endpoint
//! constructor tables. A constructor's arity follows its name as `/n` and is
//! omitted for a nullary one.
//!
//! The checker fills in ` : scheme` after each value, rendered by `check/Render.zig`
//! — the same renderer every diagnostic uses, so these goldens test the
//! type text of every message too (checker.md §8.2). A scheme is printed by
//! instantiating it into a throwaway store: the interface stores terms
//! precisely so it can outlive the store it came from, and the renderer
//! reads store variables, so one of the two has to give. A run that
//! resolved names but did not check (the hermetic tests of `Interface`)
//! has no schemes and prints the names alone. A declaration that failed to check prints `<error>`.
//!
//! Everything is a name or a small integer: there are no positions and no
//! symbol ids, so the output depends on the source alone and not on
//! `--jobs`.
//!
//! **`writeRaw` prints the RECORD, not this view of it** (`--stage=raw`).
//! The dump above goes through `Schemes.instantiate` and `Render`, and
//! `Render` re-sorts a record's fields by text — so it cannot see whether
//! the bytes `terms` and `extra` actually hold depend on which worker
//! interned which file. `fast-compiler.md` §8.1 hashes exactly
//! those bytes, so "the same at every `--jobs`" has to be assertable about
//! them and not about a printer that would hide a difference. That is the
//! whole reason the raw form exists; it is not meant to be read for
//! pleasure.

const std = @import("std");
const Allocator = std.mem.Allocator;
const InternPool = @import("../InternPool.zig");
const Interface = @import("../resolve/Interface.zig");
const Bir = @import("../bir/Bir.zig");
const Render = @import("../check/Render.zig");
const Schemes = @import("../check/Schemes.zig");
const TypeStore = @import("../check/TypeStore.zig");
const Types = @import("../check/Types.zig");
const Effects = @import("../check/Effects.zig");

pub const Error = std.Io.Writer.Error || Allocator.Error;

pub fn write(
    w: *std.Io.Writer,
    gpa: Allocator,
    module_name: []const u8,
    iface: *const Interface,
    /// This session's translation of `iface.type_refs` — `Types.refIds` of
    /// the module this record belongs to. The rendering does not print it;
    /// instantiating a scheme needs it (`Schemes.instantiate`).
    type_ids: []const TypeStore.TypeId,
    types: *const Types,
    interner: *const InternPool.Global,
) Error!void {
    try w.print("module {s}\n", .{module_name});
    for (iface.types) |t| {
        try w.writeAll("  ");
        if (t.is_opaque) try w.writeAll("opaque ");
        switch (t.kind) {
            .adt => try w.writeAll("type"),
            .alias => try w.writeAll("alias"),
            .foreign => try w.writeAll("foreign type"),
        }
        try w.print(" {s}", .{interner.slice(iface.symbol(t.name))});
        // The interface records an ARITY, not the parameter names the
        // source wrote: a type's identity does not depend on what its
        // parameters were called, and the cache hashes this record. The names come
        // from the type renderer's own generator, so a parameter here is
        // spelled exactly as an unnamed variable is spelled in a
        // diagnostic and in `dump --stage=types`.
        for (0..t.arity) |i| {
            const param = try Render.generatedName(gpa, @intCast(i));
            defer gpa.free(param);
            try w.print(" {s}", .{param});
        }
        if (t.is_equatable) try w.writeAll(" (equatable)");
        if (t.own_kind != .none) try w.print(" ({t})", .{t.own_kind});
        try w.writeByte('\n');
        for (iface.ctors[t.ctors_start..t.ctors_end]) |c| {
            try w.print("    {s}", .{interner.slice(iface.symbol(c.name))});
            if (c.arity != 0) try w.print("/{d}", .{c.arity});
            if (c.failure) try w.writeAll(" (failure)");
            try w.writeByte('\n');
        }
    }
    for (iface.schemas, 0..) |schema, schema_i| {
        try w.print("  schema {s}", .{interner.slice(iface.symbol(schema.name))});
        for (0..schema.params_len) |i| {
            const param = try Render.generatedName(gpa, @intCast(i));
            defer gpa.free(param);
            try w.print(" {s}", .{param});
        }
        try w.writeByte('\n');
        for (iface.schema_members[schema.members_start..schema.members_end]) |member| {
            try w.print("    {s} {s}", .{
                if (member.kind == .type or member.kind == .encoded) "type" else "value",
                interner.slice(iface.symbol(member.name)),
            });
            if (member.scheme != .none) {
                try w.writeAll(" : ");
                try writeSchemeIndexMaybeExpanded(w, gpa, iface, type_ids, member.scheme, types, interner, member.kind == .type or member.kind == .encoded);
            }
            try w.writeByte('\n');
        }
        for (iface.schema_ctors) |ctor| {
            if (@backingInt(ctor.schema) != schema_i) continue;
            try w.print("    ctor {t}.{s}", .{ ctor.endpoint, interner.slice(iface.symbol(ctor.name)) });
            if (ctor.arity != 0) try w.print("/{d}", .{ctor.arity});
            if (ctor.scheme != .none) {
                try w.writeAll(" : ");
                try writeSchemeIndex(w, gpa, iface, type_ids, ctor.scheme, types, interner);
            }
            try w.writeByte('\n');
        }
    }
    for (iface.values, 0..) |v, i| {
        try w.writeAll("  ");
        if (v.is_foreign) try w.writeAll("foreign ");
        if (v.is_markup_primitive) try w.writeAll("markup ");
        try w.print("value {s}", .{interner.slice(iface.symbol(v.name))});
        if (v.scheme != .none) {
            try w.writeAll(" : ");
            try writeScheme(w, gpa, iface, type_ids, @fromBackingInt(@intCast(i)), types, interner);
        }
        try w.writeByte('\n');
    }
    // The vocabulary tables (`checker-v2.md` §25.8), each row with its facts
    // in the order `Bir.FactWord` lists them.
    inline for (.{ .{ "element", "elements" }, .{ "attribute", "attributes" }, .{ "event", "events" } }) |table| {
        for (@field(iface, table[1])) |row| {
            try w.print("  {s} \"{s}\"", .{ table[0], interner.slice(iface.symbol(row.name)) });
            try writeFacts(w, iface, interner, row);
            if (row.scheme != .none) {
                try w.writeAll(" : ");
                try writeSchemeIndex(w, gpa, iface, type_ids, row.scheme, types, interner);
            }
            try w.writeByte('\n');
        }
    }
}

fn writeFacts(w: *std.Io.Writer, iface: *const Interface, interner: *const InternPool.Global, row: Interface.VocabRow) Error!void {
    inline for (@typeInfo(Bir.FactWord).@"enum".field_values) |field_value| {
        const word: Bir.FactWord = @fromBackingInt(@intCast(field_value));
        if (row.has(word)) {
            try w.print(" {s}", .{word.spelling()});
            switch (word) {
                .on => for (iface.range(row.on)) |name| {
                    try w.print(" \"{s}\"", .{interner.slice(iface.symbol(@fromBackingInt(@intCast(name))))});
                },
                .property, .name => if (row.arg.unwrap()) |s| try w.print(" \"{s}\"", .{interner.slice(iface.symbol(s))}),
                .via => if (row.via.unwrap()) |s| try w.print(" {s}", .{interner.slice(iface.symbol(s))}),
                else => {},
            }
        }
    }
    // Last: the declaration failed, and the row is published so its uses
    // stay silent (`checker-v2.md` §25.2, amended 2026-11-05).
    if (row.refused()) try w.writeAll(" refused");
}

/// One present derived row's context, entry by entry: `(param, method)` and,
/// for a method that is not `eq` or `compare`, the scheme that carries its
/// type (checker-v2.md §14.2).
fn writeContext(w: *std.Io.Writer, iface: *const Interface, interner: *const InternPool.Global, kind: []const u8, d: Interface.Derived) Error!void {
    if (d.status == .private_method or d.status == .requirement) {
        const p = iface.privateCulprit(d.context) orelse return;
        const what = if (d.status == .private_method) "private" else "requirement";
        return w.print("  {s} {s} type_ref={d} method={s}\n", .{ what, kind, @backingInt(p.type_ref), interner.slice(iface.symbol(p.method)) });
    }
    // The row's own positions may be impure (checker-v2.md §26, amended
    // 2026-11-09).
    if (d.impure) try w.print("  impure {s}\n", .{kind});
    const scheme = iface.contextScheme(d.context);
    if (scheme != .none) try w.print("  context {s} scheme={d}\n", .{ kind, @backingInt(scheme) });
    var k: usize = 0;
    while (Interface.contextEntry(iface, d.context, k)) |entry| : (k += 1) {
        try w.print("  context {s} param={d} method={s}", .{ kind, entry.param, interner.slice(iface.symbol(entry.method)) });
        if (entry.slot != std.math.maxInt(u32)) try w.print(" slot={d}", .{entry.slot});
        try w.writeByte('\n');
    }
}

/// The interface's tables verbatim: every term's tag and operands, every
/// `extra` word, every scheme's quantifier block and every constructor's
/// argument range — with symbol INDICES resolved to text, because a symbol
/// id is the one thing in the record that legitimately varies (the column
/// is remapped per run) and printing it would make this dump differ for a
/// reason that is not a bug.
///
/// Written for diffing, one field per line, so a difference names itself.
pub fn writeRaw(
    w: *std.Io.Writer,
    module_name: []const u8,
    iface: *const Interface,
    interner: *const InternPool.Global,
) Error!void {
    try w.print("module {s}\n", .{module_name});
    for (iface.values, 0..) |v, i| {
        try w.print("value {d} {s} foreign={} scheme={d}", .{
            i,
            interner.slice(iface.symbol(v.name)),
            v.is_foreign,
            @backingInt(v.scheme),
        });
        if (v.is_markup_primitive) try w.writeAll(" markup_primitive=true");
        try w.writeByte('\n');
    }
    inline for (.{ "elements", "attributes", "events" }) |table| {
        for (@field(iface, table), 0..) |row, i| {
            try w.print("{s} {d} {s} facts={x} on={d} scheme={d}", .{
                table,
                i,
                interner.slice(iface.symbol(row.name)),
                row.facts,
                row.on,
                @backingInt(row.scheme),
            });
            try writeFacts(w, iface, interner, row);
            try w.writeByte('\n');
        }
    }
    for (iface.types, 0..) |t, i| {
        try w.print("type {d} {s} arity={d} kind={t} opaque={} equatable={} ctors={d}..{d} eq={t} compare={t} payload=", .{
            i,
            interner.slice(iface.symbol(t.name)),
            t.arity,
            t.kind,
            t.is_opaque,
            t.is_equatable,
            t.ctors_start,
            t.ctors_end,
            t.eq.status,
            t.compare.status,
        });
        // Interface version 3's per-type facts (`checker-v2.md` §14.2): the
        // payload parameters as the set of their indices, and each present
        // derived context entry by entry, so a jobs comparison sees them.
        if (t.payload_params == Interface.no_terms) {
            try w.writeAll("-");
        } else {
            try w.writeByte('{');
            var first = true;
            for (iface.range(t.payload_params), 0..) |word, k| {
                for (0..32) |bit| {
                    if (word >> @intCast(bit) & 1 == 0) continue;
                    if (!first) try w.writeByte(',');
                    first = false;
                    try w.print("{d}", .{k * 32 + bit});
                }
            }
            try w.writeByte('}');
        }
        // checker-v2.md §11.4's gate.
        if (t.no_function) try w.writeAll(" no_function");
        try w.writeByte('\n');
        for ([_]struct { []const u8, Interface.Derived }{ .{ "eq", t.eq }, .{ "compare", t.compare } }) |row| {
            if (row[1].status != .present and row[1].status != .private_method and row[1].status != .requirement) continue;
            try writeContext(w, iface, interner, row[0], row[1]);
        }
    }
    // The hidden rows of checker-v2.md §14.2.
    for (iface.hidden_types, 0..) |t, i| {
        try w.print("hidden {d} {s} arity={d} kind={t} equatable={} eq={t} compare={t}{s}\n", .{
            i,
            interner.slice(iface.symbol(t.name)),
            t.arity,
            t.kind,
            t.is_equatable,
            t.eq.status,
            t.compare.status,
            if (t.no_function) " no_function" else "",
        });
        for ([_]struct { []const u8, Interface.Derived }{ .{ "eq", t.eq }, .{ "compare", t.compare } }) |row| {
            if (row[1].status != .present and row[1].status != .private_method and row[1].status != .requirement) continue;
            try writeContext(w, iface, interner, row[0], row[1]);
        }
    }
    for (iface.ctors, 0..) |c, i| {
        try w.print("ctor {d} {s} type={d} arity={d} arg_terms={d} quantified={d} result={t}\n", .{
            i,
            interner.slice(iface.symbol(c.name)),
            @backingInt(c.type),
            c.arity,
            c.arg_terms,
            c.quantified_start,
            c.result,
        });
        // A record alias's field names, argument `i` being field `i`
        // (interface version 3).
        for (iface.range(c.fields), 0..) |word, f| {
            try w.print("  field {d} {s}\n", .{ f, interner.slice(iface.symbol(@fromBackingInt(@intCast(word)))) });
        }
        if (c.arg_terms == Interface.no_terms) continue;
        for (iface.range(c.arg_terms), 0..) |word, a| try w.print("  arg {d} term={d}\n", .{ a, word });
        for (0..t: {
            const owner = @backingInt(c.type);
            break :t if (owner < iface.types.len) iface.types[owner].arity else 0;
        }) |q| {
            const info = iface.ctorQuantified(c, @intCast(q));
            try w.print("  param {d} kind={d} equatable={} name={s}\n", .{ q, info.kind, info.equatable, quantifiedName(iface, interner, info) });
        }
    }
    for (iface.schemas, 0..) |schema, i| {
        try w.print("schema {d} {s} params={d}..{d} members={d}..{d} type_ctors={d}..{d} encoded_ctors={d}..{d}\n", .{
            i,
            interner.slice(iface.symbol(schema.name)),
            0,
            schema.params_len,
            schema.members_start,
            schema.members_end,
            schema.program_ctors_start,
            schema.program_ctors_end,
            schema.encoded_ctors_start,
            schema.encoded_ctors_end,
        });
    }
    for (iface.schema_members, 0..) |member, i| {
        try w.print("schema_member {d} {s} schema={d} kind={t} arity={d} visible={} scheme={d}\n", .{
            i,
            interner.slice(iface.symbol(member.name)),
            @backingInt(member.schema),
            member.kind,
            member.arity,
            member.visible,
            @backingInt(member.scheme),
        });
    }
    for (iface.schema_ctors, 0..) |ctor, i| {
        try w.print("schema_ctor {d} {s} schema={d} endpoint={t} arity={d} visible={} scheme={d}\n", .{
            i,
            interner.slice(iface.symbol(ctor.name)),
            @backingInt(ctor.schema),
            ctor.endpoint,
            ctor.arity,
            ctor.visible,
            @backingInt(ctor.scheme),
        });
    }
    for (iface.schemes, 0..) |sch, i| {
        try w.print("scheme {d} body={d} quantified={d}", .{ i, @backingInt(sch.body), sch.quantified_count });
        // The effect block's offset (transparent-effects-proposal.md §14.6);
        // its words are the `extra` lines below.
        if (sch.effects != Interface.no_terms) try w.print(" effects={d}", .{sch.effects});
        try w.writeByte('\n');
        for (0..sch.quantified_count) |q| {
            const info = iface.quantified(sch, @intCast(q));
            try w.print("  q {d} kind={d} equatable={} name={s} constraints={d}{s}\n", .{
                q,
                info.kind,
                info.equatable,
                quantifiedName(iface, interner, info),
                info.constraints_len,
                // What it is instantiated at crosses into JavaScript
                // (checker-v2.md §36).
                if (info.crosses) " crosses" else "",
            });
            // The `where` block of static-dispatch-spike.md §6.5, so the
            // `--jobs=1` vs `--jobs=8` byte comparison covers it.
            for (0..info.constraints_len) |c| {
                const qc = iface.quantifiedConstraint(info, @intCast(c));
                try w.print("    where {s} term={d}\n", .{ interner.slice(iface.symbol(qc.name)), @backingInt(qc.type) });
            }
        }
    }
    if (iface.native_table) |digest| try w.print("native_table {x}\n", .{&digest});
    // The types the terms name, printed as the record says them: a package,
    // a declaring module and a type name, never a session index. An `app`
    // or `alias` operand below is a row of THIS table, so an unrelated
    // module gaining a type cannot move it (`Interface.TypeRef`).
    for (iface.type_refs, 0..) |ref, i| {
        try w.print("typeref {d} {t} {s}.{s}", .{
            i,
            ref.package,
            interner.slice(iface.symbol(ref.module)),
            interner.slice(iface.symbol(ref.name)),
        });
        // An alias's body, once per record (checker-v2.md §14.2).
        if (ref.body != .none) try w.print(" body={d}", .{ref.body.int()});
        try w.writeByte('\n');
    }
    const tags = iface.terms.items(.tag);
    const lhs = iface.terms.items(.lhs);
    const rhs = iface.terms.items(.rhs);
    for (tags, lhs, rhs, 0..) |tag, l, r, i| {
        try w.print("term {d} {t} {d} {d}\n", .{ i, tag, l, r });
        // A record's field pairs are `(symbol index, term)`; printing the
        // NAME is what makes a field-order difference visible as a
        // different line rather than as a different integer.
        if (tag != .record) continue;
        const words = iface.range(l);
        var f: usize = 0;
        while (f + 1 < words.len) : (f += 2) {
            try w.print("  field {s} term={d}\n", .{ interner.slice(iface.symbol(@fromBackingInt(@intCast(words[f])))), words[f + 1] });
        }
    }
    for (iface.extra, 0..) |word, i| try w.print("extra {d} {d}\n", .{ i, word });
}

fn quantifiedName(iface: *const Interface, interner: *const InternPool.Global, q: Interface.Quantified) []const u8 {
    const name = iface.quantifiedSymbol(q).unwrap() orelse return "-";
    return interner.slice(name);
}

/// One value's scheme. The throwaway store and arena are per value: a
/// scheme is a handful of nodes, this runs once per `pub` name, and a
/// store per call is what keeps the two instantiations of `a -> a` in two
/// different values from sharing a variable and printing as one.
fn writeScheme(
    w: *std.Io.Writer,
    gpa: Allocator,
    iface: *const Interface,
    type_ids: []const TypeStore.TypeId,
    value: Interface.ValueIndex,
    types: *const Types,
    interner: *const InternPool.Global,
) Error!void {
    const index = iface.values[@backingInt(value)].scheme;
    if (index == .none) return w.writeAll("<error>");
    return writeSchemeIndexMaybeExpanded(w, gpa, iface, type_ids, index, types, interner, false);
}

fn writeSchemeIndex(
    w: *std.Io.Writer,
    gpa: Allocator,
    iface: *const Interface,
    type_ids: []const TypeStore.TypeId,
    index: Interface.SchemeIndex,
    types: *const Types,
    interner: *const InternPool.Global,
) Error!void {
    return writeSchemeIndexMaybeExpanded(w, gpa, iface, type_ids, index, types, interner, false);
}

fn writeSchemeIndexMaybeExpanded(
    w: *std.Io.Writer,
    gpa: Allocator,
    iface: *const Interface,
    type_ids: []const TypeStore.TypeId,
    index: Interface.SchemeIndex,
    types: *const Types,
    interner: *const InternPool.Global,
    expand_outer_alias: bool,
) Error!void {
    if (@backingInt(index) >= iface.schemes.len) return w.writeAll("<error>");
    const scheme = iface.schemes[@backingInt(index)];
    if (iface.term(scheme.body).tag == .err) return w.writeAll("<error>");
    var store: TypeStore = .init(gpa);
    defer store.deinit();
    var arena: std.heap.ArenaAllocator = .init(gpa);
    defer arena.deinit();
    var memo: Schemes.TermMemo = .{};
    defer memo.deinit(arena.allocator());
    var quantified: std.ArrayList(TypeStore.Var) = .empty;
    const body = try Schemes.instantiateWith(
        iface,
        type_ids,
        &store,
        @backingInt(index),
        TypeStore.generalized,
        arena.allocator(),
        &memo,
        arena.allocator(),
        &quantified,
    );
    var v = body;
    if (expand_outer_alias) {
        const root = store.find(v);
        switch (store.content(root)) {
            .alias => |a| v = a.actual,
            else => {},
        }
    }
    // The classes the scheme's effect block gives it
    // (transparent-effects-proposal.md §14.7).
    var view = try Effects.View.forBlock(gpa, &store, iface, scheme, body, quantified.items);
    defer view.deinit();
    var namer: Render.Namer = .init(gpa);
    defer namer.deinit();
    namer.budget = Render.Namer.unlimited;
    try Render.writeScheme(w, .{ .store = &store, .types = types, .interner = interner, .effects = &view }, &namer, v);
}
