//! The simplified pattern language `Exhaustive.zig` analyses
//! (docs/design/checker.md §6.6): `anything`, a `literal`, or a `ctor` of a
//! finite union, in one flat store. Kept apart from `Exhaustive.zig` to
//! hold both under `checker-v2.md` §19.1's 1 500 lines; `Exhaustive`
//! re-exports every name, so `Exhaustive.PatIndex` and the rest are
//! unchanged for their readers.

const std = @import("std");
const InternPool = @import("../InternPool.zig");
const Types = @import("Types.zig");
const IntKey = @import("../bir/IntKey.zig").IntKey;

pub const Symbol = InternPool.Symbol;

/// Index into `Patterns.nodes`.
pub const PatIndex = enum(u32) {
    _,

    pub fn int(p: PatIndex) u32 {
        return @backingInt(p);
    }
};

pub const Tag = enum(u8) {
    /// `_`, a variable, a record pattern: matches everything.
    anything,
    /// One of infinitely many values; `lhs` indexes `literals`, and `rhs`
    /// is its literal id, which two literal nodes share exactly when
    /// `Literal.eql` says they are the same literal.
    literal,
    /// One alternative of a finite union. `lhs` indexes `unions`, `rhs` is
    /// an `extra` offset holding `[alt, arg_count, args…]`.
    ctor,
    /// A list pattern (language.md §6.8): its items before a spread, its
    /// items after it, and whether it has one — `[ a, b ]` is two leading
    /// items and no spread, `[ x, ...rest ]` one leading item and a spread,
    /// `[ ...init, z ]` one trailing item. `rhs` is an `extra` offset
    /// holding `[prefix, suffix, spread, items…]`, the leading items first.
    /// Its alternatives depend on the column it stands in, so they are
    /// computed when the column is specialised (checker.md §6.6, amended
    /// 2026-10-01), not interned as a union.
    list,
};

/// One node. Three fixed-size columns and one shared sidecar, like every
/// other IR here.
pub const Node = struct {
    tag: Tag,
    lhs: u32,
    rhs: u32,
};

/// Which surface form a union came from, so the renderer can print `( a, b )`
/// rather than the invented constructor names Elm uses. A list is not a
/// union any more (`Tag.list`).
pub const Shape = enum(u8) { adt, unit, tuple };

/// A finite set of alternatives: `alts[alts_start..alts_end]`.
pub const Union = struct {
    shape: Shape,
    /// The declared type, for identity. `.none` only for the invented
    /// unions, which are identified by `shape` and arity instead.
    type: Types.TypeId,
    alts_start: u32,
    alts_end: u32,

    pub fn count(u: Union) u32 {
        return u.alts_end - u.alts_start;
    }
};

pub const Alt = struct {
    /// The constructor's name; `.none` for an invented union's alternative,
    /// which the renderer prints structurally.
    name: Symbol.Optional,
    arity: u32,
};

pub const Literal = struct {
    kind: enum(u8) { int, char, string },
    /// `int`: the double it is at run time, as `IntKey.number`'s bits.
    /// `char`: the scalar.
    value: u64 = 0,
    /// `string`, and an `int` whose spelling is no number: the bytes
    /// in the module's `string_bytes`, as an offset and a length (never a
    /// slice — `Bir`'s rule, and this store outlives no one).
    off: u32 = 0,
    len: u32 = 0,
    /// False for an `int` whose spelling is no number, which only a
    /// poisoned pattern has: compare the spelling instead.
    parsed: bool = true,

    /// The integer pattern spelled `text`, whose bytes are at `off`. By the
    /// number the program compares (`IntKey`), as the decision tree groups
    /// it: `1` and `0x1` are one pattern, and so are `9007199254740992` and
    /// `9007199254740993`, one double (#2763).
    pub fn int(text: []const u8, off: u32, len: u32) Literal {
        return switch (IntKey.of(text)) {
            .number => |bits| .{ .kind = .int, .value = bits, .off = off, .len = len },
            .spelling => .{ .kind = .int, .off = off, .len = len, .parsed = false },
        };
    }

    /// Through `Patterns.bytesOf` and never `string_bytes` directly:
    /// `off`/`len` come from `Bir`, and the invariant that they stay inside
    /// the module's `string_bytes` (`Lower.checkBytes`, fuzz-asserted) is
    /// one held a file away. `bytesOf` re-checks it here, so a spelling
    /// comparison cannot become an out-of-bounds slice if that invariant
    /// ever moves.
    pub fn eql(a: Literal, b: Literal, p: *const Patterns) bool {
        if (a.kind != b.kind) return false;
        return switch (a.kind) {
            .char => a.value == b.value,
            .int => if (a.parsed and b.parsed)
                a.value == b.value
            else
                a.parsed == b.parsed and std.mem.eql(u8, p.bytesOf(a), p.bytesOf(b)),
            .string => std.mem.eql(u8, p.bytesOf(a), p.bytesOf(b)),
        };
    }
};

/// The flat store every simplified pattern lives in. Arena-backed and
/// thrown away with the `case` it was built for.
pub const Patterns = struct {
    nodes: std.MultiArrayList(Node) = .empty,
    /// Constructor argument lists, as `[alt, arg_count, args…]`.
    extra: std.ArrayList(u32) = .empty,
    unions: std.ArrayList(Union) = .empty,
    alts: std.ArrayList(Alt) = .empty,
    literals: std.ArrayList(Literal) = .empty,
    /// The module's decoded literal bytes, which `Literal.off` points into.
    string_bytes: []const u8 = &.{},

    pub fn tag(p: *const Patterns, i: PatIndex) Tag {
        return p.nodes.items(.tag)[i.int()];
    }

    pub fn literal(p: *const Patterns, i: PatIndex) Literal {
        return p.literals.items[p.nodes.items(.lhs)[i.int()]];
    }

    /// A `literal` node's id (`Tag.literal`).
    pub fn literalId(p: *const Patterns, i: PatIndex) u32 {
        return p.nodes.items(.rhs)[i.int()];
    }

    /// The union, absolute alternative index and argument RANGE of a `ctor`
    /// node. A range and not a slice, because `extra` grows as the search
    /// builds counterexamples and a slice taken before one of those
    /// appends would point into a freed block. `args` re-slices at the
    /// moment of use, which is the only time it is valid.
    pub fn ctor(p: *const Patterns, i: PatIndex) Ctor {
        const at = p.nodes.items(.rhs)[i.int()];
        return .{
            .un = p.nodes.items(.lhs)[i.int()],
            .alt = p.extra.items[at],
            .args_start = at + 2,
            .args_len = p.extra.items[at + 1],
        };
    }

    /// The arguments of `c`, valid until the next append to `extra`.
    pub fn args(p: *const Patterns, c: Ctor) []const PatIndex {
        return @ptrCast(p.extra.items[c.args_start..][0..c.args_len]);
    }

    /// A `list` node's shape and item RANGE, for `ctor`'s reason.
    pub fn list(p: *const Patterns, i: PatIndex) List {
        const at = p.nodes.items(.rhs)[i.int()];
        return .{
            .prefix = p.extra.items[at],
            .suffix = p.extra.items[at + 1],
            .spread = p.extra.items[at + 2] != 0,
            .items_start = at + 3,
        };
    }

    /// The items of `l`, leading then trailing, valid until the next append
    /// to `extra`.
    pub fn items(p: *const Patterns, l: List) []const PatIndex {
        return @ptrCast(p.extra.items[l.items_start..][0 .. l.prefix + l.suffix]);
    }

    pub const List = struct { prefix: u32, suffix: u32, spread: bool, items_start: u32 };

    pub fn unionAt(p: *const Patterns, index: u32) Union {
        return p.unions.items[index];
    }

    pub fn alt(p: *const Patterns, index: u32) Alt {
        return p.alts.items[index];
    }

    /// The bytes a literal spells, or empty when its range is not inside
    /// this module's. The bound is widened to `u64` first: `off` and `len`
    /// are both `u32` straight out of `Bir`, and adding them in `u32` is
    /// itself a trap in a safe build — the check may not be the thing that
    /// panics.
    pub fn bytesOf(p: *const Patterns, lit: Literal) []const u8 {
        const end = @as(u64, lit.off) + lit.len;
        if (end > p.string_bytes.len) return "";
        return p.string_bytes[lit.off..][0..lit.len];
    }

    pub const Ctor = struct { un: u32, alt: u32, args_start: u32, args_len: u32 };
};
