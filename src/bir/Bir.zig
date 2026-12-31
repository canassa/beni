//! The per-file, untyped, name-resolved IR (docs/design/frontend.md §3.6,
//! language.md §8, fast-compiler.md §6): what `Lower` makes of one file's
//! AST and what everything after the firewall consumes. It is a pure
//! function of the file's bytes — nothing in it depends on another module,
//! which is what makes it content-addressable and cacheable (§6).
//!
//! Shape, after `std.zig.Zir`: one `MultiArrayList(Inst)` of `{tag, lhs,
//! rhs}` records plus one shared `extra` sidecar for everything
//! variable-length (`SubRange`s and small records, read positionally like
//! `Ast.extraData`). Every reference is a `u32` index into a named array;
//! there is no pointer and no slice into the source anywhere. Instructions
//! are grouped per declaration: `Decl.inst_start..inst_end` is contiguous,
//! and every operand of an instruction lies in the same declaration's
//! range, so a declaration can be checked, cached or dumped on its own.
//!
//! Identifiers are `Symbol`s, but not inline: every symbol-carrying slot
//! holds a `SymbolIndex` into the ONE `symbols` column. Lowering runs on a
//! worker with a per-worker interner, so the symbols are local to that
//! worker until the session merges interners; `applyRemap` then rewrites
//! the file's symbols in one loop over that column and nothing else has to
//! know which instruction kinds carry names.
//!
//! Strings are decoded here: `string_bytes` holds the actual bytes of every
//! string literal (escapes resolved, multiline lines joined with `\n`) and
//! the spelling of every numeric literal, so no later phase re-lexes. Names
//! resolve into exactly the forms of language.md §8.1 — `local`, `top`,
//! `ctor`, `import_value`, `import_ctor`, `qualified` (plus their
//! constructor and type twins) — and prelude names take the same
//! `import_*` forms an explicit import would give (Appendix A).
//!
//! Per declaration there are also a `locals` table (what each local index
//! means), a `refs` list (the top-level names and imported names the
//! declaration mentions: the dead-code-elimination edges of
//! fast-compiler.md §9.1, a byproduct of resolution) and, through
//! `interface`, the module's interface skeleton (§8.1 of the design doc).
//!
//! `?` is the one desugaring that is not spelled out as ordinary
//! instructions: `try` (see its tag) stands for the `case` of language.md
//! §6.6 whose `Err`/`Nothing` branch returns from an enclosing function,
//! and the checker reads it as that case — the Maybe/Result choice is the checker's.

const std = @import("std");
const Allocator = std.mem.Allocator;
const diagnostic = @import("diagnostic");
const InternPool = @import("../InternPool.zig");
const Diagnostics = @import("Diagnostics.zig");

const Bir = @This();

pub const Symbol = InternPool.Symbol;

/// Owned. Grouped per declaration (`Decl.inst_start..inst_end`).
insts: InstList.Slice,
/// Owned. Ranges and multi-word payloads, indexed from instruction data.
extra: []const u32,
/// Owned. Decoded string and character bytes, numeric spellings.
string_bytes: []const u8,
/// Owned. The one column of symbols; everything else refers to it by
/// `SymbolIndex`. Rewritten in place by `applyRemap`.
symbols: []Symbol,
/// Owned. One per top-level declaration, in source order.
decls: []const Decl,
/// Owned. Every constructor of every `type` in the file, in source order;
/// `ctor(index)` references index into it.
ctors: []const Ctor,
/// Owned. Per-declaration ranges (`Decl.locals_start..locals_end`).
locals: []const Local,
/// Owned. Per-declaration ranges (`Decl.refs_start..refs_end`).
refs: []const Ref,
/// Owned. Explicit imports in source order, then the prelude modules
/// (flagged), so the table lists every module this file resolves against.
imports: []const Import,
/// Owned. The `exposing` names of every explicit import, in source order
/// (`Import.exposed_start..exposed_end`). A table of its own rather than a
/// range of `symbols` because each entry needs its TOKEN too: whether the
/// named module really exposes the name is `Resolve`'s to decide, and the
/// diagnostic has to point at the name in the list, not at the import.
exposed: []const Exposed,
/// Owned. The interface skeleton: the indices of the `pub` declarations
/// (values, foreign values, types, opaque types, aliases, foreign types) in
/// source order. Everything an interface needs is on the `Decl`.
interface: []const DeclIndex,
/// Owned. Lowering diagnostics in the order they were found (which is
/// source order per declaration; the session sorts).
diagnostics: []const Diagnostics.Item,
/// Comment indices `[start, end)` of the module's `--!` block, copied from
/// the AST so the interface builder need not keep the tree.
module_doc_start: u32,
module_doc_end: u32,
/// The file writes markup (frontend.md §9.7): it depends on the vocabulary
/// module of whatever platform the build names, which the module graph
/// turns into an import (§9.8). A fact of the file's bytes, like the rest.
uses_markup: bool = false,
/// `@ownership_summary_size(module, n)` (ownership-v2.md §4.4): the
/// module's growth allowance per owner, raised; 0 when it is the default.
summary_size: u32 = 0,
/// Owned. The `type_fn` instructions a top-level signature marks `pure`,
/// ascending (transparent-effects-proposal.md §15.1, amended 2026-12-29):
/// such an instruction's `main_token` is the word, as a `sync` one's is,
/// and the token's tag cannot tell the two words apart.
pure_marks: []const u32 = &.{},

pub const InstList = std.MultiArrayList(Inst);

pub const Inst = struct {
    tag: Tag,
    /// The token this instruction came from, into the file's token list.
    /// Every diagnostic after lowering — the resolver's, the checker's —
    /// points at an INSTRUCTION (checker.md §6.1: "regions are the Bir
    /// instruction index"), and a token index is the cheapest thing that
    /// turns one back into a span: four bytes, and the exact extent comes
    /// from `Tokenizer.tokenEnd` on the token the parser already produced.
    /// Storing the two offsets instead would cost twice as much on the most
    /// numerous record in the IR to buy nothing the token does not give.
    main_token: u32,
    data: Data,

    /// Meaning depends on `tag`; see `Tag`. Unused halves are zero.
    pub const Data = struct {
        lhs: u32,
        rhs: u32,

        pub const unused: u32 = 0;
    };

    /// Index into `insts`.
    pub const Index = enum(u32) {
        _,

        pub inline fn int(i: Index) u32 {
            return @backingInt(i);
        }

        pub fn toOptional(i: Index) OptionalIndex {
            const o: OptionalIndex = @fromBackingInt(@intCast(@backingInt(i)));
            std.debug.assert(o != .none);
            return o;
        }
    };

    pub const OptionalIndex = enum(u32) {
        none = std.math.maxInt(u32),
        _,

        pub inline fn unwrap(o: OptionalIndex) ?Index {
            return if (o == .none) null else @fromBackingInt(@intCast(@backingInt(o)));
        }
    };

    comptime {
        std.debug.assert(@sizeOf(Tag) == 1);
        std.debug.assert(@sizeOf(Data) == 8);
    }

    /// Every instruction kind. Each comment states what `lhs` and `rhs`
    /// hold. "Range" means a `SubRange` stored inline as `lhs..rhs`; "extra
    /// `T`" means `lhs` or `rhs` is the `ExtraIndex` of a `T` record.
    pub const Tag = enum(u8) {
        // ---- Name references (language.md §8.1) ------------------------

        /// A local binding of this declaration. `lhs` is the local index
        /// (into the declaration's `locals` range).
        local,
        /// A top-level value of this module. `lhs` is the `DeclIndex`.
        top,
        /// A constructor of this module. `lhs` is the `CtorIndex`.
        ctor,
        /// A value from an `exposing` list, or a prelude value. `lhs` is
        /// the module's `SymbolIndex`, `rhs` the name's.
        import_value,
        /// A constructor from an `exposing` list, or a prelude constructor.
        /// `lhs` module, `rhs` name.
        import_ctor,
        /// `Alias.name`, the alias resolved to its module. `lhs` module,
        /// `rhs` name.
        qualified,
        /// `Alias.Ctor` in expression or pattern position. `lhs` module,
        /// `rhs` name.
        qualified_ctor,
        /// A dotted name which may begin with a schema namespace. The
        /// whole spelling is `lhs: SymbolIndex`; resolution decides the
        /// module/schema split once imported interfaces exist.
        schema_type_ref,
        schema_value_ref,
        schema_ctor_ref,

        // ---- Resolved references (checker.md §4.5) ---------------------
        //
        // What `resolve/Resolve.zig` REWRITES the four `import_*` /
        // `qualified*` forms into once the module graph exists: a name is
        // looked up once, in topological order, and every later phase
        // reads a pair of dense indices instead of two symbols. A
        // reference to the module's OWN declarations becomes `top`,
        // `ctor` or `type_top` instead, and one that does not resolve
        // becomes `error` — so after resolution no name lookup remains.

        /// A value of another module. `lhs` is the `resolve.Graph`
        /// module index, `rhs` the index into that module's interface
        /// `values`.
        ext_value,
        /// A constructor of another module. `lhs` module index, `rhs`
        /// index into its interface `ctors`.
        ext_ctor,
        /// A fixed callable member of a local/imported schema namespace.
        /// Local: `lhs` declaration, `rhs` SchemaMember.Kind. External:
        /// `lhs` module, `rhs` Interface.SchemaMemberIndex.
        schema_member_top,
        ext_schema_member,
        /// A constructor in one endpoint family of a local/imported tagged
        /// schema. Local `lhs` is the schema declaration and `rhs` packs
        /// endpoint/variant; external `rhs` is Interface.SchemaCtorIndex.
        schema_ctor_top,
        ext_schema_ctor,

        // ---- Types -----------------------------------------------------

        /// A type variable. `lhs` is its `SymbolIndex`; `rhs` is a
        /// `TypeVarInfo` — the index of the declaring type parameter in a
        /// `type`/`type alias`/`foreign type` body (or `param_none` in an
        /// annotation, where variables are implicitly quantified, §7) plus
        /// the `equatable` marker of checker.md Appendix B.
        type_var,
        /// A type or alias of this module. `lhs` is the `DeclIndex`.
        type_top,
        /// A type from an `exposing` list or the prelude. `lhs` module
        /// `SymbolIndex`, `rhs` name.
        type_import,
        /// `Alias.Type`. `lhs` module, `rhs` name.
        type_qualified,
        /// A type of another module, resolved (see `ext_value`). `lhs`
        /// module index, `rhs` index into its interface `types`.
        ext_type,
        /// A Type/Encoded endpoint member of a local/imported schema.
        /// Payloads follow `schema_member_top` / `ext_schema_member`.
        schema_type_top,
        ext_schema_type,
        /// A type applied to arguments, `Maybe a`. `lhs` is the type
        /// reference; `rhs` is extra `SubRange` of argument type insts.
        type_app,
        /// `a, b -> c` (language.md §6.7): n-ary. `lhs` is an extra
        /// `SubRange` record of parameter types, `rhs` the result type.
        type_fn,
        /// `()`.
        type_unit,
        /// `( a, b )`. Range of element types.
        type_tuple,
        /// `{ x : Int }`. Range of `Field` pairs (name `SymbolIndex`, type).
        type_record,
        /// `{ r | x : Int }`. `lhs` is the base `type_var`; `rhs` is extra
        /// `SubRange` of `Field` pairs.
        type_record_ext,

        // ---- Unresolved schema plan (schema.md §4) ---------------------

        /// A schema operand name. `lhs` is its SymbolIndex.
        schema_ref,
        /// A schema operand applied to schema arguments. `lhs` is the head
        /// instruction and `rhs` is an extra SubRange of argument roots.
        schema_app,
        /// Explicit grouping around a schema operand. `lhs` is the child.
        schema_paren,
        /// Record schema. Range of schema_field instruction roots.
        schema_record,
        /// Field schema. `lhs` is its SymbolIndex; `rhs` extra SchemaField.
        schema_field,
        /// Declaration-level operand plus modifiers. `lhs` operand; `rhs`
        /// extra SubRange of modifier roots.
        schema_value,
        /// Tagged union. `lhs` is the decoded discriminator string
        /// instruction; `rhs` extra SubRange of variants.
        schema_tagged,
        /// Tagged variant. `lhs` name SymbolIndex; `rhs` extra SchemaVariant.
        schema_variant,
        /// External-name modifier. `lhs` is a decoded string instruction.
        schema_as,
        /// Conversion modifier. `lhs` is the retained Atom expression root.
        schema_via,
        schema_optional,
        schema_nullable,
        /// An unresolved nonlocal leaf inside a `via` Atom. `lhs` is its
        /// SymbolIndex and the instruction token retains lower/upper/qualified.
        schema_expr_ref,
        /// Resolved schema operands used only by the schema elaborator.
        schema_parameter,
        schema_primitive,
        schema_target_top,
        ext_schema_target,

        // ---- Expressions: literals -------------------------------------

        /// An integer literal. `lhs..` is its spelling in `string_bytes`
        /// (`lhs` offset, `rhs` length), decimal or `0x`, as written: the
        /// same spelling is a JavaScript literal, so nothing re-lexes.
        int,
        /// A float literal, spelling in `string_bytes` like `int`.
        float,
        /// A character literal. `lhs` is the Unicode scalar value.
        char,
        /// A string without interpolation, escapes decoded (multiline
        /// strings joined with `\n`). `lhs` offset, `rhs` length in
        /// `string_bytes`.
        string,
        /// A literal run inside an interpolated string; same payload as
        /// `string`. Only ever an element of `interp`.
        chunk,
        /// `"a ${e} b"` (§2.6, §8.2). Range of parts in order: `chunk`
        /// instructions are literal text, anything else is an interpolated
        /// expression the checker must constrain.
        interp,
        /// `()`.
        unit,

        // ---- Expressions: composite ------------------------------------

        /// `( a, b )`. Range of elements.
        tuple,
        /// `[ a, b ]`. Range of elements.
        list,
        /// `{ a = 1 }`. Range of `Field` pairs (name `SymbolIndex`, value).
        record,
        /// `{ r | a = 1 }`. `lhs` is the resolved base name (a reference
        /// instruction); `rhs` is extra `SubRange` of `Field` pairs.
        record_update,
        /// `e.name`. `lhs` target, `rhs` field `SymbolIndex`.
        field_access,
        /// `e.0`. `lhs` target, `rhs` the index.
        tuple_index,
        /// `f a b`, and every desugared operator: `a + b` is
        /// `call(import_value(Basics, add), [a, b])`. `lhs` callee; `rhs`
        /// extra `SubRange` of arguments (at least one).
        call,
        /// `x.m a b` where the field access is the HEAD of an application
        /// (static-dispatch-spike.md §1.1, §1.4), and what the six
        /// comparison operators desugar to (§3.1). `lhs` is the receiver;
        /// `rhs` is the `ExtraIndex` of a `MethodCall`. Which function it
        /// calls is not known before the checker runs, so — unlike `call` —
        /// it adds no `refs` edge (§1.4).
        method_call,
        /// `a.decode s` inside a declaration whose `where` clause
        /// constrains the type variable `a` (§4.1): a call on a TYPE, with
        /// no receiver value. `lhs` is the variable's `SymbolIndex`; `rhs`
        /// is the `ExtraIndex` of a `TypeDispatch`.
        type_dispatch,
        /// `\a b -> e`, n-ary. `lhs` extra `SubRange` of parameter patterns;
        /// `rhs` body. Also what `.field`, `>>` and `<<` desugar to.
        lambda,
        /// `let … in e`. `lhs` extra `SubRange` of `let_def`/`let_pattern`
        /// instructions; `rhs` body. All bindings are in scope in all
        /// bodies (§7).
        let,
        /// `name args = e` in a `let`. `lhs` extra `LetDef`; `rhs` body.
        let_def,
        /// `pattern = e` in a `let`. `lhs` pattern, `rhs` value.
        let_pattern,
        /// A block's statement (language.md §12.2): an expression evaluated
        /// for its effect, whose type must be `()`. `lhs` the statement's last
        /// token (its first is `main_token`), for a diagnostic that spans it;
        /// `rhs` the expression, where every binding keeps its value. An item
        /// of a `let`'s range in written order.
        let_stmt,
        /// `case e of …`, and what `if` desugars to (branches on
        /// `import_ctor(Basics, True)` / `False`). `lhs` scrutinee; `rhs`
        /// extra `SubRange` of `branch` instructions.
        case,
        /// `pattern -> e`. `lhs` pattern, `rhs` body.
        branch,
        /// `e?` (§6.6). Stands for `case e of Ok v -> v; Err x -> return
        /// (Err x)` (or the `Maybe` shape): `lhs` is the scrutinee; the
        /// instruction's value is the unwrapped `v`; `rhs` is the
        /// `Inst.OptionalIndex` of the enclosing `let_def` the failure
        /// branch returns from, or `none` for the declaration itself. The
        /// choice of shape is the checker's, on this instruction.
        @"try",
        /// A markup root (language.md §11, frontend.md §9.7): an element,
        /// fragment, component, `For` or `Show` that is not the direct child
        /// of another element. `lhs` is the `ExtraIndex` of its root node, a
        /// record `markupNode` reads; `rhs` unused. The instruction's index
        /// is the site that names its template downstream. The value
        /// instructions of its tree come before it in the declaration's
        /// range, in source order.
        markup,

        // ---- Patterns --------------------------------------------------

        /// `_`.
        pat_wild,
        /// A variable. `lhs` is the local index it binds.
        pat_var,
        /// `Just x`. `lhs` is the constructor reference (`ctor`,
        /// `import_ctor`, `qualified_ctor`, or `error`); `rhs` extra
        /// `SubRange` of argument patterns (its length is the arity used).
        pat_ctor,
        /// An integer literal pattern, `-1` included; spelling in
        /// `string_bytes` like `int`.
        pat_int,
        /// `lhs` is the scalar value.
        pat_char,
        /// Decoded bytes in `string_bytes` like `string`.
        pat_string,
        /// `()`.
        pat_unit,
        /// `( a, b )`. Range of element patterns.
        pat_tuple,
        /// `[ a, b ]`. Range of element patterns.
        pat_list,
        /// `...rest` or `..._`: an item of a `pat_list`, at most one per
        /// list (language.md §6.8). `lhs` is its operand, the `pat_var` or
        /// `pat_wild` the elements it covers are bound to.
        pat_spread,
        /// `{ a, b }`. Range of the local indices bound, one per field; the
        /// field name is the local's name.
        pat_record,
        /// `p as name`. `lhs` pattern, `rhs` the local index bound.
        pat_as,

        // ---- Placeholder -----------------------------------------------

        /// Where an expression, pattern or type could not be produced: a
        /// parser placeholder node, or a name that did not resolve. `lhs`
        /// is the `@intFromEnum` of the `diagnostic.Code` (already reported
        /// by whoever produced it). Downstream treats it as a poisoned
        /// value that unifies with anything.
        @"error",

        pub fn isPattern(tag: Tag) bool {
            return @backingInt(tag) >= @backingInt(Tag.pat_wild) and @backingInt(tag) <= @backingInt(Tag.pat_as);
        }

        pub fn isType(tag: Tag) bool {
            return @backingInt(tag) >= @backingInt(Tag.type_var) and @backingInt(tag) <= @backingInt(Tag.type_record_ext);
        }

        /// The unresolved `(module symbol, name symbol)` forms lowering
        /// produces, which `Resolve` rewrites and nothing after it sees.
        pub inline fn isUnresolved(tag: Tag) bool {
            return unresolved_tags[@backingInt(tag)];
        }

        const unresolved_tags = set(&.{
            .import_value,
            .import_ctor,
            .qualified,
            .qualified_ctor,
            .type_import,
            .type_qualified,
            .schema_type_ref,
            .schema_value_ref,
            .schema_ctor_ref,
            .schema_ref,
            .schema_expr_ref,
        });

        /// Which tags `tags` lists, as a table indexed by the tag's integer.
        /// A walk over every instruction tests a tag against it before a
        /// `switch` with an `else` prong, which Zig's own backend — the one
        /// that builds the tests' compiler — compiles to a check of the
        /// operand against every tag, once per instruction.
        pub fn set(comptime tags: []const Tag) [@typeInfo(Tag).@"enum".field_names.len]bool {
            var out: [@typeInfo(Tag).@"enum".field_names.len]bool = @splat(false);
            for (tags) |t| out[@backingInt(t)] = true;
            return out;
        }
    };
};

/// The `rhs` of a `type_var`. The marker rides in the top bit rather than
/// in a tag or a column of its own: it is one bit on a node kind that is
/// among the most numerous in any annotation, and every consumer already
/// reads `rhs` to ask which parameter the variable is.
pub const TypeVarInfo = packed struct(u32) {
    /// The declaring type parameter's index, or `param_none`.
    param: u31,
    /// `equatable a` at this occurrence (checker.md Appendix A, core only).
    equatable: bool,

    /// Not a parameter of an enclosing type declaration: an annotation's
    /// implicitly quantified variable (language.md §7).
    pub const param_none: u31 = std.math.maxInt(u31);

    pub fn pack(info: TypeVarInfo) u32 {
        return @bitCast(info);
    }

    pub fn unpack(rhs: u32) TypeVarInfo {
        return @bitCast(rhs);
    }
};

/// Index into `extra`.
pub const ExtraIndex = enum(u32) {
    _,
};

/// A half-open range `[start, end)` of `extra`.
pub const SubRange = struct {
    start: ExtraIndex,
    end: ExtraIndex,

    pub const empty: SubRange = .{ .start = @fromBackingInt(@intCast(0)), .end = @fromBackingInt(@intCast(0)) };

    pub fn len(r: SubRange) u32 {
        return @backingInt(r.end) - @backingInt(r.start);
    }
};

/// Index into `symbols`, or none.
pub const SymbolIndex = enum(u32) {
    none = std.math.maxInt(u32),
    _,

    pub fn unwrap(s: SymbolIndex) ?u32 {
        return if (s == .none) null else @backingInt(s);
    }
};

pub const DeclIndex = enum(u32) {
    _,

    pub inline fn int(i: DeclIndex) u32 {
        return @backingInt(i);
    }
};

pub const CtorIndex = enum(u32) {
    _,

    pub inline fn int(i: CtorIndex) u32 {
        return @backingInt(i);
    }
};

/// A `(name, inst)` pair as stored in `record`, `record_update`,
/// `type_record` and `type_record_ext` ranges: two words per field.
pub const Field = struct {
    name: SymbolIndex,
    value: Inst.Index,
};

/// Which surface form a `method_call` came from (static-dispatch-spike.md
/// §1.3): `none` is the dot-call `x.m a`, the other six name the operator
/// of `language.md` §6.5 that desugared into the node (§3.1). It is an
/// enum and not a flag because the typing rule differs — `a == b` pins both
/// operands to one type — and because every diagnostic about one of these
/// calls names the OPERATOR, not `eq`.
pub const WellKnown = enum(u8) {
    none,
    eq,
    neq,
    lt,
    le,
    gt,
    ge,

    /// How the operator is written (language.md §12.7), or null for a
    /// dot-call.
    pub fn spelling(w: WellKnown) ?[]const u8 {
        return switch (w) {
            .none => null,
            .eq => "==",
            .neq => "≠",
            .lt => "<",
            .le => "≤",
            .gt => ">",
            .ge => "≥",
        };
    }

    /// The origin an operator TOKEN produces, or null for an operator that
    /// is still a call of its core function (`+`, `++`, `&&`, …). An old
    /// ASCII spelling is its symbol's (`Tag.canonical`).
    pub fn fromOperator(op: @import("../lex/Token.zig").Tag) ?WellKnown {
        return switch (op.canonical()) {
            .op_eq_eq => .eq,
            .op_ne => .neq,
            .op_lt => .lt,
            .op_le => .le,
            .op_gt => .gt,
            .op_ge => .ge,
            else => null,
        };
    }

    /// The method the operator asks for: `eq` for equality, `compare` for
    /// the four orderings (§3.1). Null for a dot-call, whose method name is
    /// whatever was written.
    pub fn method(w: WellKnown) ?InternPool.WellKnown {
        return switch (w) {
            .none => null,
            .eq, .neq => .eq,
            .lt, .le, .gt, .ge => .compare,
        };
    }
};

/// Payload of `method_call` (§1.4).
pub const MethodCall = struct {
    /// The method name, without its dot.
    name: SymbolIndex,
    /// The surface form this call was written as.
    origin: WellKnown,
    /// The arguments, NOT counting the receiver.
    args_start: ExtraIndex,
    args_end: ExtraIndex,
};

/// Payload of `type_dispatch` (§4.1).
pub const TypeDispatch = struct {
    name: SymbolIndex,
    args_start: ExtraIndex,
    args_end: ExtraIndex,
};

/// One constraint of a declaration's `where` clause
/// (static-dispatch-spike.md §2.1), stored as a triple in `extra` between
/// `Decl.where_start` and `Decl.where_end`.
pub const WhereConstraint = struct {
    /// The constrained type variable.
    variable: SymbolIndex,
    /// The method name.
    method: SymbolIndex,
    /// The method's type at this constraint.
    type_inst: Inst.Index,
};

/// Payload of `let_def`.
pub const LetDef = struct {
    /// The local index the binding introduces.
    local: u32,
    /// The `let_annotation`'s type, if the binding has one.
    annotation: Inst.OptionalIndex,
    /// `SubRange` of parameter patterns; empty for a constant.
    params_start: ExtraIndex,
    params_end: ExtraIndex,
};

// ---------------------------------------------------------------------------
// Markup trees (frontend.md §9.7). A `markup` instruction's `lhs` is the
// `ExtraIndex` of its root node. Every node record begins with its kind, so
// `markupKind` tells which record to read; children and items are ranges of
// `ExtraIndex`es of further records. Names and text are symbols, since only
// the checker, which has the vocabulary, can resolve them.
// ---------------------------------------------------------------------------

pub const MarkupKind = enum(u32) {
    element,
    fragment,
    text,
    hole,
    component,
    @"for",
    show,
};

/// `<div …>…</div>`: an element of the platform's vocabulary.
pub const MarkupElement = struct {
    kind: MarkupKind,
    /// The tag's name token.
    token: u32,
    /// The tag's markup name.
    name: SymbolIndex,
    /// `MarkupItem` records, in source order.
    items_start: ExtraIndex,
    items_end: ExtraIndex,
    /// Child node records, in source order.
    children_start: ExtraIndex,
    children_end: ExtraIndex,
};

/// `<>…</>`.
pub const MarkupFragment = struct {
    kind: MarkupKind,
    /// The opening `<`.
    token: u32,
    children_start: ExtraIndex,
    children_end: ExtraIndex,
};

/// A text run as the page shows it: trimmed, then with its character
/// references decoded (language.md §11.4). A run that trims to nothing is
/// no node.
pub const MarkupText = struct {
    kind: MarkupKind,
    /// The run's first `markup_text` token.
    token: u32,
    text: SymbolIndex,
};

/// `{e}` between tags. An empty hole is no node.
pub const MarkupHole = struct {
    kind: MarkupKind,
    /// The `{`.
    token: u32,
    value: Inst.Index,
};

/// `<Card …>…</Card>`: a call of the module's `view`, or of the named
/// value (language.md §11.8).
pub const MarkupComponent = struct {
    kind: MarkupKind,
    /// The tag's name token.
    token: u32,
    /// The callee, an ordinary reference instruction.
    callee: Inst.Index,
    /// `MarkupItem` records of kind `attr`: the props, in source order.
    props_start: ExtraIndex,
    props_end: ExtraIndex,
    /// The leading `{...e}`, if any.
    spread: Inst.OptionalIndex,
    children_form: ChildrenForm,
    /// `hole`: one hole node; `fragment`: the children as a fragment's.
    children_start: ExtraIndex,
    children_end: ExtraIndex,
};

/// What a component's `children` field is (language.md §11.8).
pub const ChildrenForm = enum(u32) {
    /// Nothing between the tags.
    absent,
    /// Exactly one hole: `children` is its value.
    hole,
    /// Anything else: `children` is one markup value, the children as a
    /// fragment.
    fragment,
};

/// `<For each={…} keyed={…} fallback={…}>{row}</For>` and
/// `<Show when={…} keyed={…} fallback={…}>{body}</Show>`
/// (language.md §11.9, §11.18). `list` is `each` or `when`.
pub const MarkupForm = struct {
    kind: MarkupKind,
    /// The tag's name token.
    token: u32,
    list: Inst.OptionalIndex,
    keyed: Inst.OptionalIndex,
    fallback: Inst.OptionalIndex,
    mode: KeyMode,
    /// The `MarkupRow` record, or `none_extra` when the children are not one
    /// hole (`invalid_form_children`).
    row: u32,
};

pub const none_extra: u32 = std.math.maxInt(u32);

/// The keying mode lowering can see in `keyed` (language.md §11.9).
pub const KeyMode = enum(u32) {
    absent,
    /// `keyed={f}`: any expression but the literals below.
    key_function,
    /// Bare `keyed`, or `keyed={True}`.
    literal_true,
    /// `keyed={False}`.
    literal_false,
};

/// What `For` renders per item and `Show` for its value (frontend.md §9.7).
pub const MarkupRow = struct {
    /// The row function's instruction.
    function: Inst.Index,
    shape: RowShape,
    /// `markup`: the markup instruction the peeled body ends in.
    body: Inst.OptionalIndex,
    /// `markup`: the `let` instructions peeled off the body, outermost first.
    lets_start: ExtraIndex,
    lets_end: ExtraIndex,
    /// `markup` and `lambda`: the captured locals, declaration-relative, in
    /// first-use order.
    captures_start: ExtraIndex,
    captures_end: ExtraIndex,
    /// `markup` and `lambda`: `MarkupInput` records.
    inputs_start: ExtraIndex,
    inputs_end: ExtraIndex,
};

pub const RowShape = enum(u32) {
    /// A lambda whose body, after any `let … in`, is markup: compiled in
    /// place.
    markup,
    /// Any other lambda, written or made by a placeholder or an accessor.
    lambda,
    /// Anything else: called per row, its own input.
    function,
};

/// One input of a row: a captured local, or a field path through it of at
/// most `max_input_links` links (language.md §11.9).
pub const MarkupInput = struct {
    local: u32,
    /// 0 for the local itself.
    len: u32,
    /// Each link a field's `SymbolIndex`, or a tuple index with
    /// `tuple_link` set.
    link0: u32,
    link1: u32,
    link2: u32,
    link3: u32,

    pub fn link(i: MarkupInput, k: usize) u32 {
        return switch (k) {
            0 => i.link0,
            1 => i.link1,
            2 => i.link2,
            else => i.link3,
        };
    }
};

pub const max_input_links = 4;
pub const tuple_link: u32 = 1 << 31;

/// One attribute of an element, component or form, in source order.
pub const MarkupItem = struct {
    kind: ItemKind,
    /// The attribute's name token, the quoted name's `str_start`, or the
    /// spread's `{`.
    token: u32,
    /// `attr`: the name's `SymbolIndex`; `escape`: the quoted name's text,
    /// interned; `spread`: `none`.
    name: SymbolIndex,
    form: ValueForm,
    /// The instruction computing the value; none for a bare name and a
    /// quoted value without interpolation, which are constants.
    value: Inst.OptionalIndex,
    constant: Constant,
    /// `string` and `number`: the text in `string_bytes`.
    constant_offset: u32,
    constant_len: u32,
    /// A class or style list written in place: `MarkupEntry` records.
    entries_start: ExtraIndex,
    entries_end: ExtraIndex,
};

pub const ItemKind = enum(u32) { attr, escape, spread };

pub const ValueForm = enum(u32) {
    /// `disabled`.
    bare,
    /// `title="…"`.
    quoted,
    /// `title={e}`.
    braced,
};

/// A value the compiler knows (language.md §11.5).
pub const Constant = enum(u32) {
    none,
    /// Quoted text with its references decoded, or a hole's string literal
    /// as written, undecoded.
    string,
    /// A number literal's spelling, `-` included when negated.
    number,
    true,
    false,
};

/// One entry of a class or style list written in place (frontend.md §9.7).
pub const MarkupEntry = struct {
    /// The entry's name text, in `string_bytes`.
    name_offset: u32,
    name_len: u32,
    constant: Constant,
    constant_offset: u32,
    constant_len: u32,
    /// The instruction computing the entry's second element.
    value: Inst.Index,
};

/// One fact of a vocabulary declaration (language.md §11.14). A fact with
/// several strings is one record per string.
pub const VocabFact = struct {
    word: FactWord,
    /// The string argument's text or `via`'s name, interned; `none` for a
    /// word alone.
    arg: SymbolIndex,
};

pub const FactWord = enum(u32) {
    void,
    svg,
    mathml,
    on,
    property,
    stateful,
    url,
    raw,
    classes,
    styles,
    name,
    delegated,
    prevent_default,
    stop_propagation,
    via,

    /// The word as a declaration writes it.
    pub fn spelling(f: FactWord) []const u8 {
        return switch (f) {
            .prevent_default => "preventDefault",
            .stop_propagation => "stopPropagation",
            else => @tagName(f),
        };
    }
};

/// The kind of the markup node record at `index`.
pub fn markupKind(bir: *const Bir, index: ExtraIndex) MarkupKind {
    return @fromBackingInt(@intCast(bir.extra[@backingInt(index)]));
}

/// Append the value instructions of the markup tree whose root record is
/// at `root` — attribute values, holes, callees, a form's values and row
/// function — to `out`, in source order.
pub fn markupValues(bir: *const Bir, gpa: Allocator, root: ExtraIndex, out: *std.ArrayList(Inst.Index)) Allocator.Error!void {
    switch (bir.markupKind(root)) {
        .element => {
            const e = bir.extraData(root, MarkupElement);
            try bir.itemValues(gpa, e.items_start, e.items_end, out);
            for (bir.extraSlice(.{ .start = e.children_start, .end = e.children_end }, ExtraIndex)) |c| try bir.markupValues(gpa, c, out);
        },
        .fragment => {
            const f = bir.extraData(root, MarkupFragment);
            for (bir.extraSlice(.{ .start = f.children_start, .end = f.children_end }, ExtraIndex)) |c| try bir.markupValues(gpa, c, out);
        },
        .text => {},
        .hole => try out.append(gpa, bir.extraData(root, MarkupHole).value),
        .component => {
            const c = bir.extraData(root, MarkupComponent);
            try out.append(gpa, c.callee);
            if (c.spread.unwrap()) |s| try out.append(gpa, s);
            try bir.itemValues(gpa, c.props_start, c.props_end, out);
            for (bir.extraSlice(.{ .start = c.children_start, .end = c.children_end }, ExtraIndex)) |ch| try bir.markupValues(gpa, ch, out);
        },
        .@"for", .show => {
            const f = bir.extraData(root, MarkupForm);
            for ([_]Inst.OptionalIndex{ f.list, f.keyed, f.fallback }) |v| {
                if (v.unwrap()) |i| try out.append(gpa, i);
            }
            if (f.row != none_extra) try out.append(gpa, bir.extraData(@fromBackingInt(@intCast(f.row)), MarkupRow).function);
        },
    }
}

fn itemValues(bir: *const Bir, gpa: Allocator, start: ExtraIndex, end: ExtraIndex, out: *std.ArrayList(Inst.Index)) Allocator.Error!void {
    for (bir.extraSlice(.{ .start = start, .end = end }, ExtraIndex)) |at| {
        if (bir.extraData(at, MarkupItem).value.unwrap()) |v| try out.append(gpa, v);
    }
}

/// The most type parameters a `type`, `type alias`, `foreign type` or `schema` may declare:
/// an arity is a `u16` in the interface record (`checker-v2.md` §14.2).
/// Lowering refuses more with `too_many_type_parameters`, so a `Decl.params` of a
/// type never exceeds it.
pub const max_type_params: u32 = std.math.maxInt(u16);

/// The ladder a `foreign` value's declaration states and the checker's
/// effect inference joins over: `pure ⊏ impure ⊏ suspends`
/// (transparent-effects-proposal.md §14.1, §14.2). `suspends` implies
/// `impure`, so one point of the ladder carries both of §2's bits.
pub const Rung = enum(u8) {
    pure,
    impure,
    suspends,

    pub fn fromText(text: []const u8) ?Rung {
        return std.meta.stringToEnum(Rung, text);
    }

    pub fn join(a: Rung, b: Rung) Rung {
        return @fromBackingInt(@intCast(@max(@backingInt(a), @backingInt(b))));
    }
};

/// One position's ownership words (ownership-checker.md §24.2), two words of
/// `extra`: `slot` — a parameter's index from 0, `own_result` or `own_type`
/// — and `words`, bit `@intFromEnum(w)` per `Ast.OwnWord` written there.
pub const OwnSlot = struct { slot: u32, words: u32 };
/// `OwnSlot.slot` of the signature's result, or of the whole type of a
/// `foreign` value that is not a function.
pub const own_result: u32 = std.math.maxInt(u32);
/// `OwnSlot.slot` of a `foreign type`'s own words: `crossing`.
pub const own_type: u32 = std.math.maxInt(u32) - 1;

/// The ownership words of declaration `d`, in position order.
pub fn ownSlots(b: *const Bir, d: Decl) []const [2]u32 {
    const words = b.extra[d.own_start..d.own_end];
    return @as([*]const [2]u32, @ptrCast(words.ptr))[0 .. words.len / 2];
}

/// The ownership words of declaration `d` as the ownership checker v2
/// reads them (ownership-v2.md §2.13.6, §8): a signature that carries a word
/// only v2 reads keeps ALL its words in the v2 column, and v1's column is
/// then empty, so v1 sees exactly what it saw before the word existed; any
/// other signature keeps its words in v1's column alone, read here.
pub fn ownSlotsV2(b: *const Bir, d: Decl) []const [2]u32 {
    if (d.own2_end == d.own2_start) return b.ownSlots(d);
    const words = b.extra[d.own2_start..d.own2_end];
    return @as([*]const [2]u32, @ptrCast(words.ptr))[0 .. words.len / 2];
}

/// The words of declaration `d` that only the ownership checker reads
/// (`Ast.OwnWord3`), as `OwnSlot` pairs in position order: read beside
/// `ownSlotsV2`, never in place of it.
pub fn ownSlotsWalk(b: *const Bir, d: Decl) []const [2]u32 {
    const words = b.extra[d.own_walk_start..d.own_walk_end];
    return @as([*]const [2]u32, @ptrCast(words.ptr))[0 .. words.len / 2];
}

/// A spread literal `[ x, …xs, y ]` as one fact (ownership-v2.md §2.13.2):
/// `root` is the outermost `List.cons`/`List.append` call the literal
/// lowered to, one per fact (`[ …xs ]` is `xs` and records none),
/// and `items_start..items_end` its items in source order as pairs in
/// `extra`, `(instruction, 1 when spread)`. Lowering also emits the calls,
/// which the checker and the emitter read; only the ownership checker v2
/// reads this record.
pub const Spread = extern struct { root: u32, items_start: u32, items_end: u32 };

/// The spread chains of declaration `d`.
pub fn spreads(b: *const Bir, d: Decl) []const Spread {
    const words = b.extra[d.spreads_start..d.spreads_end];
    return @as([*]const Spread, @ptrCast(words.ptr))[0 .. words.len / 3];
}

/// A chain's items, `(instruction, is_spread)` pairs.
pub fn spreadItems(b: *const Bir, s: Spread) []const [2]u32 {
    const words = b.extra[s.items_start..s.items_end];
    return @as([*]const [2]u32, @ptrCast(words.ptr))[0 .. words.len / 2];
}

/// The type word a declaration carries (ownership-v2.md §2.13.5, §2.13.6),
/// checked by lowering: `sequence` on a unary `foreign type`, `cell` on a
/// unary opaque `type` or `foreign type`, `sender` on a one-argument
/// function alias returning `⊤`, `keyed` on a binary `foreign type`
/// (`ownership-kernel.md` §12). Metadata of the ownership checker (and of
/// v2, deleted): no type, no interface entry v1 read and no emitted byte depends
/// on it.
pub const OwnKind = enum(u8) { none, sequence, cell, sender, keyed };

pub const Decl = struct {
    kind: Kind,
    name: SymbolIndex,
    /// The declared name's token, for diagnostics about the declaration
    /// itself (`recursive_alias`, `duplicate_module`).
    name_token: u32,
    is_pub: bool,
    /// `pub opaque type`: the constructors are hidden from the interface.
    is_opaque: bool,
    /// `equatable foreign type T`: values of this type may be compared with
    /// `==` (checker.md Appendix B). Only ever true on `foreign_type`; an
    /// ordinary `type` is equatable when its fields are, which is the
    /// checker's question, not a lexical one.
    is_equatable: bool,
    /// `foreign pure|impure|suspends name : T`: what calling a `foreign`
    /// value may do, as its declaration states it
    /// (transparent-effects-proposal.md §14.1). `pure` on every other
    /// declaration, and on a `foreign` whose rung was missing or unknown,
    /// which the parser reported.
    rung: Rung = .pure,
    /// Comment indices `[doc_start, doc_end)` of the attached `--|` block
    /// (plain comments inside the range are trivia).
    doc_start: u32,
    doc_end: u32,
    /// Values: the number of parameters. Types, aliases, foreign types: the
    /// number of type parameters.
    ///
    /// A `foreign_value` has no definition, so its count is its
    /// ANNOTATION's — `n` for `T1, …, Tn -> R`, 0 for an annotation that is
    /// not a function type (`frontend.md` §3.6, `boundary.md` §4 check 4).
    params: u32,
    /// Values: `SubRange` of parameter pattern instructions. Types: the
    /// range of parameter names in `symbols` (`type_params_start..end`).
    ///
    /// **EMPTY on a `foreign_value` even when `params` is not.** A `foreign`
    /// declares an arity and binds no names: there are no patterns to hold.
    params_start: ExtraIndex,
    params_end: ExtraIndex,
    /// Type declarations: the parameter names as `symbols[start..end]`.
    type_params_start: u32,
    type_params_end: u32,
    /// `value` with an annotation, `annotation_only`, `foreign_value`: the
    /// annotation's type. `type_alias`: the aliased type. Else none.
    annotation: Inst.OptionalIndex,
    /// The annotation's `where` clause as `WhereConstraint` triples in
    /// `extra` (static-dispatch-spike.md §1.4, §2.1); empty when there is
    /// none, which is every declaration outside the spike's fixtures.
    where_start: ExtraIndex,
    where_end: ExtraIndex,
    /// The ownership words of the signature (ownership-checker.md §24.2),
    /// as `OwnSlot` pairs in `extra[own_start..own_end]`: a position and the
    /// bit set of `Ast.OwnWord`s written there. Empty for a declaration with
    /// none, which is every declaration outside core and the platforms.
    own_start: u32 = 0,
    own_end: u32 = 0,
    /// The v2 column (`ownSlotsV2`): `OwnSlot` pairs in
    /// `extra[own2_start..own2_end]`, every word of a signature that carries
    /// one only the ownership checker v2 reads. Empty otherwise.
    own2_start: u32 = 0,
    own2_end: u32 = 0,
    /// The checker's column (`ownSlotsWalk`): `OwnSlot` pairs in
    /// `extra[own_walk_start..own_walk_end]` of the words only the ownership checker
    /// reads (`Ast.OwnWord3`, `ownership-kernel.md` §6 rule 10), bit
    /// `@intFromEnum(w)` of `Ast.OwnWord3`. The signature's other words stay
    /// in v1's or v2's column, so v1 and v2 read it as before. Empty for
    /// every declaration without one.
    own_walk_start: u32 = 0,
    own_walk_end: u32 = 0,
    /// `sequence`, `cell` or `sender` (`OwnKind`), else `none`.
    own_kind: OwnKind = .none,
    /// `@ownership_summary_size(n)` on this declaration (§4.4): its growth
    /// allowance, raised; 0 when it inherits the module's.
    summary_size: u32 = 0,
    /// The declaration's spread chains (`Spread`, ownership-v2.md §2.13.2):
    /// `Spread` records in `extra[spreads_start..spreads_end]`, one per
    /// spread literal in source order of completion (inner chains first).
    spreads_start: u32 = 0,
    spreads_end: u32 = 0,
    /// `value`: the body expression. Else none.
    body: Inst.OptionalIndex,
    /// `schema`: root of the unresolved schema instruction graph. Else none.
    schema_body: Inst.OptionalIndex,
    /// Compile-time text import path (a string instruction), else none.
    /// The syntax cache retains this and an empty body; Session loads the contents.
    text_import: Inst.OptionalIndex = .none,
    /// The declaration's instructions, contiguous.
    inst_start: Inst.Index,
    inst_end: Inst.Index,
    /// `type`: its constructors in `ctors`.
    ctors_start: u32,
    ctors_end: u32,
    locals_start: u32,
    locals_end: u32,
    refs_start: u32,
    refs_end: u32,

    pub const Kind = enum(u8) {
        /// A definition, with or without an annotation (`annotation` says).
        value,
        /// An annotation whose definition the parser did not find (already
        /// reported as `annotation_without_definition`). Kept so its type
        /// is still resolved and its name is still declared once.
        annotation_only,
        /// `type T = …`.
        type,
        /// `type alias T = …`.
        type_alias,
        /// `foreign name : Type` (§5.4).
        foreign_value,
        /// `foreign type T a` (§5.4): a type with no constructors.
        foreign_type,
        /// `schema T = ...` (schema.md §2). It occupies its own namespace.
        schema,
        /// The four vocabulary declarations of a platform package
        /// (language.md §11.14). `name` is the element's, attribute's or
        /// event's name text, interned, or the primitive's name; the facts
        /// are `VocabFact`s in `extra` at `params_start..params_end`;
        /// `annotation` is the type after `:`, none for an element.
        vocab_element,
        vocab_attribute,
        vocab_event,
        vocab_markup,

        /// True for the kinds that declare a name in the value namespace. A
        /// markup primitive is one: a value with an annotation and no body,
        /// as a `foreign` value is, published with its scheme and flagged
        /// (`checker-v2.md` §25.8).
        pub fn isValue(k: Kind) bool {
            return switch (k) {
                .value, .annotation_only, .foreign_value, .vocab_markup => true,
                .type, .type_alias, .foreign_type, .schema, .vocab_element, .vocab_attribute, .vocab_event => false,
            };
        }

        /// True for the kinds whose instructions hold expressions: a value's
        /// body, and a `schema`'s, whose `via` conversions and defaults are
        /// ordinary code. A pass that reads `call`s and references by the
        /// declaration around them asks this, and `isValue` only for a name
        /// in the value namespace.
        pub fn holdsCode(k: Kind) bool {
            return k == .schema or k.isValue();
        }

        pub fn isVocab(k: Kind) bool {
            return switch (k) {
                .vocab_element, .vocab_attribute, .vocab_event, .vocab_markup => true,
                else => false,
            };
        }

        pub fn isForeign(k: Kind) bool {
            return k == .foreign_value or k == .foreign_type;
        }
    };

    pub fn hasAnnotation(d: Decl) bool {
        return d.annotation != .none;
    }

    pub fn whereRange(d: Decl) SubRange {
        return .{ .start = d.where_start, .end = d.where_end };
    }
};

pub const SchemaField = struct {
    operand: Inst.Index,
    modifiers_start: ExtraIndex,
    modifiers_end: ExtraIndex,
    doc_start: u32,
    doc_end: u32,
};

pub const SchemaVariant = struct {
    payload: Inst.OptionalIndex,
    rename: Inst.OptionalIndex,
};

pub const SchemaPrimitive = enum(u8) {
    string,
    bool,
    int,
    float,
    finite_float,
    null,
    value,
    list,
};

pub const SchemaCtorRef = packed struct(u32) {
    variant: u31,
    encoded: bool,

    pub fn pack(ref: SchemaCtorRef) u32 {
        return @bitCast(ref);
    }

    pub fn unpack(raw: u32) SchemaCtorRef {
        return @bitCast(raw);
    }
};

pub const Ctor = struct {
    name: SymbolIndex,
    /// The constructor name's token.
    name_token: u32,
    /// The `type` declaring it.
    decl: DeclIndex,
    /// `SubRange` of argument type instructions; its length is the arity.
    args_start: ExtraIndex,
    args_end: ExtraIndex,
    /// `failure Err e` (ownership-v2.md §2.13.6): the failure constructor of
    /// a two-constructor type whose other constructor is unary success,
    /// checked by lowering. v2 metadata, as `Decl.own_kind` is.
    failure: bool = false,
};

pub const Local = struct {
    /// `none` for a compiler-made local (`fresh`).
    name: SymbolIndex,
    kind: Kind,
    /// The instruction that introduces it: the `pat_var`/`pat_as`/
    /// `pat_record` binding it, the `let_def` defining it, or the `lambda`
    /// a fresh local belongs to.
    inst: Inst.Index,

    pub const Kind = enum(u8) {
        /// A function or lambda parameter (a bare variable pattern).
        param,
        /// A `let` definition (`let_def`).
        let,
        /// A variable bound inside a pattern: `case` branches, destructuring
        /// parameters, `let` patterns, `as`.
        pattern,
        /// Made by desugaring (`>>`, `<<`, `.field`): has no name.
        fresh,
    };
};

/// One edge of the dependency graph (fast-compiler.md §9.1), recorded the
/// first time a declaration mentions the name; deduplicated per
/// declaration and kept in first-mention order, which is source order and
/// therefore the same at every `--jobs`. (Symbol ids, local or global, are
/// NOT scheduling-independent — which worker took which file decides them —
/// so nothing observable may be ordered by them.)
pub const Ref = struct {
    kind: Kind,
    /// `top_*`: the `DeclIndex` or `CtorIndex`. `import_*`: the module's
    /// `SymbolIndex`.
    a: u32,
    /// `import_*`: the name's `SymbolIndex`. Else unused.
    b: u32,

    pub const Kind = enum(u8) {
        top_value,
        top_ctor,
        top_type,
        top_schema,
        import_value,
        import_ctor,
        import_type,
        import_schema,
    };
};

/// One name in an `exposing` list (language.md §5.2).
pub const Exposed = struct {
    name: SymbolIndex,
    /// The name's token. Lower names are values; upper names are a type
    /// OR a constructor and the file cannot tell which.
    token: u32,
    /// The `(` of Elm's `T(..)` written after this name, or 0, which that
    /// `(` cannot be: `import M exposing (T` comes before it. The parser
    /// has reported it; resolution names the constructors in that same
    /// diagnostic (`Resolve.exposeAllCtors`), and lowering keeps the
    /// uses of unknown constructors in this file quiet.
    all_ctors_token: u32 = 0,
};

pub const Import = struct {
    module: SymbolIndex,
    /// The module path token, for `unknown_module` and `import_cycle`.
    /// Meaningless on a prelude row, which no source wrote.
    name_token: u32,
    /// The `as` alias, or the module itself when there is none (§5.2).
    alias: SymbolIndex,
    /// `exposed[exposed_start..exposed_end]` are the `exposing` names.
    exposed_start: u32,
    exposed_end: u32,
    /// One of the prelude rows (Appendix A) rather than a written import.
    prelude: bool,
};

/// A file that has not been lowered.
pub const empty: Bir = .{
    .insts = .empty,
    .extra = &.{},
    .string_bytes = &.{},
    .symbols = &.{},
    .decls = &.{},
    .ctors = &.{},
    .locals = &.{},
    .refs = &.{},
    .imports = &.{},
    .exposed = &.{},
    .interface = &.{},
    .diagnostics = &.{},
    .module_doc_start = 0,
    .module_doc_end = 0,
    .uses_markup = false,
};

pub fn deinit(bir: *Bir, gpa: Allocator) void {
    bir.insts.deinit(gpa);
    gpa.free(bir.extra);
    gpa.free(bir.pure_marks);
    gpa.free(bir.string_bytes);
    gpa.free(bir.symbols);
    gpa.free(bir.decls);
    gpa.free(bir.ctors);
    gpa.free(bir.locals);
    gpa.free(bir.refs);
    gpa.free(bir.imports);
    gpa.free(bir.exposed);
    gpa.free(bir.interface);
    gpa.free(bir.diagnostics);
    bir.* = undefined;
}

/// Rewrite every symbol from the producing worker's local numbering to the
/// session's global one (frontend.md §3.3). One loop, because `symbols` is
/// the only column that holds a symbol.
pub fn applyRemap(bir: *Bir, remap: []const Symbol) void {
    for (bir.symbols) |*s| s.* = remap[@backingInt(s.*)];
}

// ---- Invariants -------------------------------------------------------------

/// Whether every index this record holds points inside the array it names,
/// and whether the declaration ranges are the nested, ordered, non-
/// overlapping partition `Bir.zig`'s header promises.
///
/// **This is the whole of the defence for a Bir that did not come from
/// `Lower`** (`fast-compiler.md` §8, `plans/m4-2.md` §13 risk 1). `Reach`,
/// `js/Lower`, `Types.build` and `Emit` index `insts`, `decls`, `refs` and
/// `extra` DIRECTLY, with no bounds check — which is correct for a record the
/// builder just made and is a crash or a wrong answer for one that came off a
/// disk. A loaded artifact is checked here before it is installed; a lowered
/// one satisfies it by construction, which is what the in-source tests below
/// assert over the corpus's own fixtures.
///
/// It is a linear pass over the columns with no allocation, the shape
/// `js/JsIr.zig:529`'s `verify` already has. It checks the per-tag payloads
/// introduced for schema plans because those cached rows contain nested
/// `extra`, instruction and symbol indices. Historic expression/type payloads
/// remain the checker's responsibility. The guarantee here is the property
/// every direct reader needs — no schema plan index leaves its array — and not
/// that the program means what it meant.
///
/// `token_count` is the file's token count, because `main_token` and the
/// four `*_token` fields index the token list and not this record.
pub fn verify(bir: *const Bir, token_count: u32) bool {
    const insts_len: u32 = @intCast(bir.insts.len);
    const symbols_len: u32 = @intCast(bir.symbols.len);

    for (bir.insts.items(.main_token)) |token| {
        if (token >= token_count) return false;
    }

    var previous_end: u32 = 0;
    for (bir.decls) |d| {
        // Contiguous, in order, and inside the column: the partition
        // `Bir.zig:10-14` promises, which is what lets a declaration be
        // checked, cached or dumped on its own.
        if (d.inst_start.int() < previous_end) return false;
        if (d.inst_end.int() < d.inst_start.int()) return false;
        if (d.inst_end.int() > insts_len) return false;
        previous_end = d.inst_end.int();

        if (!inRange(d.locals_start, d.locals_end, bir.locals.len)) return false;
        if (!inRange(d.refs_start, d.refs_end, bir.refs.len)) return false;
        if (!inRange(d.ctors_start, d.ctors_end, bir.ctors.len)) return false;
        if (!inRange(d.type_params_start, d.type_params_end, bir.symbols.len)) return false;
        if (!inRange(@backingInt(d.params_start), @backingInt(d.params_end), bir.extra.len)) return false;
        if (!inRange(@backingInt(d.where_start), @backingInt(d.where_end), bir.extra.len)) return false;
        // The ownership columns: pairs, and the spread chains' records
        // (three words) whose item pairs name instructions of this
        // declaration.
        if (!inRange(d.own_start, d.own_end, bir.extra.len) or (d.own_end - d.own_start) % 2 != 0) return false;
        if (!inRange(d.own2_start, d.own2_end, bir.extra.len) or (d.own2_end - d.own2_start) % 2 != 0) return false;
        if (!inRange(d.own_walk_start, d.own_walk_end, bir.extra.len) or (d.own_walk_end - d.own_walk_start) % 2 != 0) return false;
        if (!inRange(d.spreads_start, d.spreads_end, bir.extra.len) or (d.spreads_end - d.spreads_start) % 3 != 0) return false;
        for (bir.spreads(d)) |s| {
            if (s.root < d.inst_start.int() or s.root >= d.inst_end.int()) return false;
            if (!inRange(s.items_start, s.items_end, bir.extra.len) or (s.items_end - s.items_start) % 2 != 0) return false;
            for (bir.spreadItems(s)) |it| {
                if (it[0] < d.inst_start.int() or it[0] >= d.inst_end.int() or it[1] > 1) return false;
            }
        }
        if (!validSymbol(d.name, symbols_len)) return false;
        if (!validOptionalInst(d.annotation, insts_len)) return false;
        if (!validOptionalInst(d.body, insts_len)) return false;
        if (!validOptionalInst(d.schema_body, insts_len)) return false;
        if (!validOptionalInst(d.text_import, insts_len)) return false;
        if (d.text_import.unwrap()) |path| {
            if (d.kind != .value or !inDecl(d, path.int()) or bir.instTag(path) != .string) return false;
            const body = d.body.unwrap() orelse return false;
            if (!inDecl(d, body.int()) or bir.instTag(body) != .string or body == path) return false;
        }
        if (d.name_token >= token_count) return false;
        var schema_i = d.inst_start.int();
        while (schema_i < d.inst_end.int()) : (schema_i += 1) {
            if (!verifySchemaInst(bir, d, @fromBackingInt(@intCast(schema_i)), symbols_len)) return false;
            if (bir.instTag(@fromBackingInt(@intCast(schema_i))) == .markup and
                !verifyMarkup(bir, d, bir.instData(@fromBackingInt(@intCast(schema_i))).lhs, 0)) return false;
        }
        if (d.kind.isVocab() and !verifyFacts(bir, d, symbols_len)) return false;
    }

    for (bir.ctors) |c| {
        if (!validSymbol(c.name, symbols_len)) return false;
        if (c.decl.int() >= bir.decls.len) return false;
        if (!inRange(@backingInt(c.args_start), @backingInt(c.args_end), bir.extra.len)) return false;
        if (c.name_token >= token_count) return false;
    }
    for (bir.locals) |l| {
        if (!validSymbol(l.name, symbols_len)) return false;
        if (l.inst.int() >= insts_len) return false;
    }
    for (bir.imports) |i| {
        if (!validSymbol(i.module, symbols_len)) return false;
        if (!validSymbol(i.alias, symbols_len)) return false;
        if (!inRange(i.exposed_start, i.exposed_end, bir.exposed.len)) return false;
        // A prelude row names no token, because no source wrote it.
        if (!i.prelude and i.name_token >= token_count) return false;
    }
    for (bir.exposed) |e| {
        if (!validSymbol(e.name, symbols_len)) return false;
        if (e.token >= token_count) return false;
        if (e.all_ctors_token >= token_count) return false;
    }
    for (bir.interface) |d| {
        if (d.int() >= bir.decls.len) return false;
    }
    for (bir.pure_marks, 0..) |m, i| {
        if (m >= insts_len or bir.insts.items(.tag)[m] != .type_fn) return false;
        if (i != 0 and bir.pure_marks[i - 1] >= m) return false;
    }
    return true;
}

/// Whether a `pure` marks the `type_fn` instruction `inst`
/// (transparent-effects-proposal.md §15.1, amended 2026-12-29).
pub fn isPureMark(bir: *const Bir, inst: u32) bool {
    return std.sort.binarySearch(u32, bir.pure_marks, inst, struct {
        fn order(a: u32, b: u32) std.math.Order {
            return std.math.order(a, b);
        }
    }.order) != null;
}

/// The tags `verifySchemaInst`'s switch names; every other one is valid.
/// Tested first, because that switch has an `else` prong (`Inst.Tag.set`)
/// and the load check asks it of every instruction.
const schema_inst_tags = Inst.Tag.set(&.{
    .schema_ref,       .schema_expr_ref,   .schema_type_ref,   .schema_value_ref,
    .schema_ctor_ref,  .schema_member_top, .schema_type_top,   .schema_ctor_top,
    .schema_parameter, .schema_primitive,  .schema_target_top, .ext_schema_member,
    .ext_schema_ctor,  .ext_schema_type,   .ext_schema_target, .schema_app,
    .schema_paren,     .schema_as,         .schema_via,        .schema_record,
    .schema_field,     .schema_value,      .schema_tagged,     .schema_variant,
    .schema_optional,  .schema_nullable,
});

fn verifySchemaInst(bir: *const Bir, d: Decl, inst: Inst.Index, symbols_len: u32) bool {
    if (!schema_inst_tags[@backingInt(bir.instTag(inst))]) return true;
    const data = bir.instData(inst);
    return switch (bir.instTag(inst)) {
        .schema_ref, .schema_expr_ref, .schema_type_ref, .schema_value_ref, .schema_ctor_ref => data.lhs < symbols_len,
        // Interface.SchemaMember.Kind has endpoint types 0...1 and callable
        // values 2...6. Keep the two resolved namespaces disjoint on load.
        .schema_member_top => validSchemaDecl(bir, data.lhs) and data.rhs >= 2 and data.rhs <= 6,
        .schema_type_top => validSchemaDecl(bir, data.lhs) and data.rhs <= 1,
        .schema_ctor_top => blk: {
            if (!validSchemaDecl(bir, data.lhs)) break :blk false;
            const ref = SchemaCtorRef.unpack(data.rhs);
            break :blk ref.variant < schemaVariantCount(bir, bir.decls[data.lhs]);
        },
        .schema_parameter => data.lhs < d.params,
        .schema_primitive => data.lhs <= @backingInt(SchemaPrimitive.list),
        .schema_target_top => validSchemaDecl(bir, data.lhs),
        .ext_schema_member, .ext_schema_ctor, .ext_schema_type, .ext_schema_target => true,
        .schema_app => inDecl(d, data.lhs) and verifyInstRangeAt(bir, d, data.rhs),
        .schema_paren, .schema_as, .schema_via => inDecl(d, data.lhs),
        .schema_record => verifyInstRange(bir, d, inlineRange(data)),
        .schema_field => blk: {
            if (data.lhs >= symbols_len or data.rhs > bir.extra.len or extraLen(SchemaField) > bir.extra.len - data.rhs) break :blk false;
            const field = bir.extraData(@fromBackingInt(@intCast(data.rhs)), SchemaField);
            break :blk inDecl(d, field.operand.int()) and verifyInstRange(bir, d, .{ .start = field.modifiers_start, .end = field.modifiers_end });
        },
        .schema_value, .schema_tagged => inDecl(d, data.lhs) and verifyInstRangeAt(bir, d, data.rhs),
        .schema_variant => blk: {
            if (data.lhs >= symbols_len or data.rhs > bir.extra.len or extraLen(SchemaVariant) > bir.extra.len - data.rhs) break :blk false;
            const variant = bir.extraData(@fromBackingInt(@intCast(data.rhs)), SchemaVariant);
            if (variant.payload.unwrap()) |p| if (!inDecl(d, p.int())) break :blk false;
            if (variant.rename.unwrap()) |r| if (!inDecl(d, r.int())) break :blk false;
            break :blk true;
        },
        .schema_optional, .schema_nullable => true,
        else => true,
    };
}

/// Whether the record of type `T` at `at` lies inside `extra`, and each of
/// its exhaustive enum fields holds a value its enum has — which is what
/// makes `extraData` safe to call on it.
fn recordFits(bir: *const Bir, at: u32, comptime T: type) bool {
    if (at > bir.extra.len or extraLen(T) > bir.extra.len - at) return false;
    inline for (@typeInfo(T).@"struct".field_types, 0..) |field_type, k| {
        switch (@typeInfo(field_type)) {
            .@"enum" => |e| if (e.mode == .exhaustive and !validEnum(field_type, bir.extra[at + k])) return false,
            else => {},
        }
    }
    return true;
}

fn validEnum(comptime E: type, raw: u32) bool {
    inline for (@typeInfo(E).@"enum".field_values) |field_value| {
        if (field_value == raw) return true;
    }
    return false;
}

fn validOptionalIn(d: Decl, index: Inst.OptionalIndex) bool {
    const i = index.unwrap() orelse return true;
    return inDecl(d, i.int());
}

/// Whether the markup tree rooted at record `root`, of declaration `d`,
/// passes `verify`'s checks.
pub fn markupTreeValid(bir: *const Bir, d: Decl, root: u32) bool {
    return verifyMarkup(bir, d, root, 0);
}

/// A markup tree's records (frontend.md §9.7): every record inside
/// `extra`, every kind and form a value its enum has, every instruction in
/// the declaration, every symbol and byte range in its array. Records nest
/// as deep as the parser allows markup to (§9.4), and a deeper chain —
/// which only a corrupt record can make — is refused rather than followed.
fn verifyMarkup(bir: *const Bir, d: Decl, at: u32, depth: u32) bool {
    if (depth > 8192 or at >= bir.extra.len) return false;
    const symbols_len: u32 = @intCast(bir.symbols.len);
    const raw_kind = bir.extra[at];
    if (!validEnum(MarkupKind, raw_kind)) return false;
    switch (@as(MarkupKind, @fromBackingInt(@intCast(raw_kind)))) {
        .element => {
            if (!recordFits(bir, at, MarkupElement)) return false;
            const e = bir.extraData(@fromBackingInt(@intCast(at)), MarkupElement);
            return validSymbol(e.name, symbols_len) and verifyItems(bir, d, e.items_start, e.items_end) and
                verifyChildren(bir, d, e.children_start, e.children_end, depth);
        },
        .fragment => {
            if (!recordFits(bir, at, MarkupFragment)) return false;
            const f = bir.extraData(@fromBackingInt(@intCast(at)), MarkupFragment);
            return verifyChildren(bir, d, f.children_start, f.children_end, depth);
        },
        .text => {
            if (!recordFits(bir, at, MarkupText)) return false;
            return validSymbol(bir.extraData(@fromBackingInt(@intCast(at)), MarkupText).text, symbols_len);
        },
        .hole => {
            if (!recordFits(bir, at, MarkupHole)) return false;
            return inDecl(d, bir.extraData(@fromBackingInt(@intCast(at)), MarkupHole).value.int());
        },
        .component => {
            if (!recordFits(bir, at, MarkupComponent)) return false;
            const c = bir.extraData(@fromBackingInt(@intCast(at)), MarkupComponent);
            return inDecl(d, c.callee.int()) and validOptionalIn(d, c.spread) and
                validEnum(ChildrenForm, @backingInt(c.children_form)) and
                verifyItems(bir, d, c.props_start, c.props_end) and
                verifyChildren(bir, d, c.children_start, c.children_end, depth);
        },
        .@"for", .show => {
            if (!recordFits(bir, at, MarkupForm)) return false;
            const f = bir.extraData(@fromBackingInt(@intCast(at)), MarkupForm);
            if (!validOptionalIn(d, f.list) or !validOptionalIn(d, f.keyed) or !validOptionalIn(d, f.fallback)) return false;
            if (!validEnum(KeyMode, @backingInt(f.mode))) return false;
            if (f.row == none_extra) return true;
            if (!recordFits(bir, f.row, MarkupRow)) return false;
            const r = bir.extraData(@fromBackingInt(@intCast(f.row)), MarkupRow);
            if (!inDecl(d, r.function.int()) or !validOptionalIn(d, r.body) or !validEnum(RowShape, @backingInt(r.shape))) return false;
            if (!verifyInstRange(bir, d, .{ .start = r.lets_start, .end = r.lets_end })) return false;
            const locals = d.locals_end -| d.locals_start;
            const cs = @backingInt(r.captures_start);
            const ce = @backingInt(r.captures_end);
            if (!inRange(cs, ce, bir.extra.len)) return false;
            for (bir.extra[cs..ce]) |local| if (local >= locals) return false;
            const is = @backingInt(r.inputs_start);
            const ie = @backingInt(r.inputs_end);
            if (!inRange(is, ie, bir.extra.len) or (ie - is) % extraLen(MarkupInput) != 0) return false;
            var i = is;
            while (i < ie) : (i += extraLen(MarkupInput)) {
                const input = bir.extraData(@fromBackingInt(@intCast(i)), MarkupInput);
                if (input.local >= locals or input.len > max_input_links) return false;
                for (0..input.len) |k| {
                    const link = input.link(k);
                    if (link & tuple_link == 0 and link >= symbols_len) return false;
                }
            }
            return true;
        },
    }
}

fn verifyChildren(bir: *const Bir, d: Decl, start: ExtraIndex, end: ExtraIndex, depth: u32) bool {
    const s = @backingInt(start);
    const e = @backingInt(end);
    if (!inRange(s, e, bir.extra.len)) return false;
    for (bir.extra[s..e]) |c| if (!verifyMarkup(bir, d, c, depth + 1)) return false;
    return true;
}

fn verifyItems(bir: *const Bir, d: Decl, start: ExtraIndex, end: ExtraIndex) bool {
    const s = @backingInt(start);
    const e = @backingInt(end);
    if (!inRange(s, e, bir.extra.len)) return false;
    const symbols_len: u32 = @intCast(bir.symbols.len);
    for (bir.extra[s..e]) |at| {
        if (!recordFits(bir, at, MarkupItem)) return false;
        const item = bir.extraData(@fromBackingInt(@intCast(at)), MarkupItem);
        if (!validEnum(ItemKind, @backingInt(item.kind)) or !validEnum(ValueForm, @backingInt(item.form)) or
            !validEnum(Constant, @backingInt(item.constant))) return false;
        if (!validSymbol(item.name, symbols_len) or !validOptionalIn(d, item.value)) return false;
        if (!inRange(item.constant_offset, item.constant_offset +| item.constant_len, bir.string_bytes.len)) return false;
        const es = @backingInt(item.entries_start);
        const ee = @backingInt(item.entries_end);
        if (!inRange(es, ee, bir.extra.len)) return false;
        for (bir.extra[es..ee]) |e_at| {
            if (!recordFits(bir, e_at, MarkupEntry)) return false;
            const entry = bir.extraData(@fromBackingInt(@intCast(e_at)), MarkupEntry);
            if (!inDecl(d, entry.value.int()) or !validEnum(Constant, @backingInt(entry.constant))) return false;
            if (!inRange(entry.name_offset, entry.name_offset +| entry.name_len, bir.string_bytes.len)) return false;
            if (!inRange(entry.constant_offset, entry.constant_offset +| entry.constant_len, bir.string_bytes.len)) return false;
        }
    }
    return true;
}

/// A vocabulary declaration's facts: whole `VocabFact` records, each word a
/// fact and each argument a symbol.
fn verifyFacts(bir: *const Bir, d: Decl, symbols_len: u32) bool {
    const s = @backingInt(d.params_start);
    const e = @backingInt(d.params_end);
    if ((e - s) % extraLen(VocabFact) != 0) return false;
    var i = s;
    while (i < e) : (i += extraLen(VocabFact)) {
        if (!validEnum(FactWord, bir.extra[i]) or !validSymbol(@fromBackingInt(@intCast(bir.extra[i + 1])), symbols_len)) return false;
    }
    return true;
}

fn validSchemaDecl(bir: *const Bir, raw: u32) bool {
    return raw < bir.decls.len and bir.decls[raw].kind == .schema;
}

fn schemaVariantCount(bir: *const Bir, d: Decl) u32 {
    var at = d.schema_body.unwrap() orelse return 0;
    var budget = bir.insts.len + 1;
    while (budget > 0 and at.int() < bir.insts.len) : (budget -= 1) switch (bir.instTag(at)) {
        .schema_value, .schema_paren => at = @fromBackingInt(@intCast(bir.instData(at).lhs)),
        .schema_tagged => {
            const raw = bir.instData(at).rhs;
            if (raw > bir.extra.len or extraLen(SubRange) > bir.extra.len - raw) return 0;
            const range = bir.extraData(@fromBackingInt(@intCast(raw)), SubRange);
            const start = @backingInt(range.start);
            const end = @backingInt(range.end);
            if (!inRange(start, end, bir.extra.len)) return 0;
            return @intCast(end - start);
        },
        else => return 0,
    };
    return 0;
}

fn inDecl(d: Decl, raw: u32) bool {
    return raw >= d.inst_start.int() and raw < d.inst_end.int();
}

fn verifyInstRangeAt(bir: *const Bir, d: Decl, raw: u32) bool {
    if (raw > bir.extra.len or extraLen(SubRange) > bir.extra.len - raw) return false;
    return verifyInstRange(bir, d, bir.subRange(@fromBackingInt(@intCast(raw))));
}

fn verifyInstRange(bir: *const Bir, d: Decl, range: SubRange) bool {
    const start = @backingInt(range.start);
    const end = @backingInt(range.end);
    if (!inRange(start, end, bir.extra.len)) return false;
    for (bir.extra[start..end]) |raw| if (!inDecl(d, raw)) return false;
    return true;
}

fn inRange(start: u32, end: u32, len: usize) bool {
    return start <= end and end <= len;
}

fn validSymbol(index: SymbolIndex, symbols_len: u32) bool {
    return index == .none or @backingInt(index) < symbols_len;
}

fn validOptionalInst(index: Inst.OptionalIndex, insts_len: u32) bool {
    const i = index.unwrap() orelse return true;
    return i.int() < insts_len;
}

// ---- Raw access -------------------------------------------------------------

// Every pass asks these per instruction, so they are `inline` and read the
// column pointer directly, as `JsIr.tag` does: Zig's own backend, which
// builds the compiler the test suites run, inlines nothing on its own, and
// `Slice.items` builds a whole slice for each ask. The bounds check stays.

pub inline fn instTag(bir: *const Bir, inst: Inst.Index) Inst.Tag {
    if (inst.int() >= bir.insts.len) unreachable;
    const tags: [*]const Inst.Tag = @ptrCast(bir.insts.ptrs[@backingInt(InstList.Field.tag)]);
    return tags[inst.int()];
}

pub inline fn instData(bir: *const Bir, inst: Inst.Index) Inst.Data {
    if (inst.int() >= bir.insts.len) unreachable;
    const datas: [*]const Inst.Data = @ptrCast(@alignCast(bir.insts.ptrs[@backingInt(InstList.Field.data)]));
    return datas[inst.int()];
}

pub inline fn symbol(bir: *const Bir, index: SymbolIndex) Symbol {
    return bir.symbols[@backingInt(index)];
}

/// The elements of a range, viewed as `T` (`Inst.Index`, `u32`, `Field`…).
pub inline fn extraSlice(bir: *const Bir, range: SubRange, comptime T: type) []const T {
    comptime std.debug.assert(@sizeOf(T) % 4 == 0);
    const words = bir.extra[@backingInt(range.start)..@backingInt(range.end)];
    return @ptrCast(@alignCast(words));
}

/// Read a record out of `extra` starting at `index`, field by field.
pub inline fn extraData(bir: *const Bir, index: ExtraIndex, comptime T: type) T {
    var i: usize = @backingInt(index);
    var result: T = undefined;
    inline for (@typeInfo(T).@"struct".field_names, @typeInfo(T).@"struct".field_types) |field_name, field_type| {
        @field(result, field_name) = switch (@typeInfo(field_type)) {
            .@"enum" => @fromBackingInt(@intCast(bir.extra[i])),
            .int => bir.extra[i],
            else => @compileError("unexpected extra field type: " ++ @typeName(field_type)),
        };
        i += 1;
    }
    return result;
}

/// Number of `u32` words `T` occupies in `extra`.
pub fn extraLen(comptime T: type) u32 {
    return @intCast(@typeInfo(T).@"struct".field_names.len);
}

/// The `SubRange` stored at `index`.
pub inline fn subRange(bir: *const Bir, index: ExtraIndex) SubRange {
    return bir.extraData(index, SubRange);
}

/// The range stored inline in `lhs..rhs`.
pub inline fn inlineRange(data: Inst.Data) SubRange {
    return .{ .start = @fromBackingInt(@intCast(data.lhs)), .end = @fromBackingInt(@intCast(data.rhs)) };
}

/// Append the instruction operands of `inst` — its sub-expressions, patterns
/// and type instructions, in source order — to `out`. A `lambda`'s and a
/// `let_def`'s parameters come before their body; a `let`'s definitions
/// before its body; a `case`'s scrutinee before its branches. Locals,
/// symbols and tokens are not instructions and are not appended. A schema
/// plan's instructions are a graph of their own (`Decl.schema_body`) and
/// appear in a value's body only as resolved leaf references.
pub fn operands(bir: *const Bir, gpa: Allocator, inst: Inst.Index, out: *std.ArrayList(Inst.Index)) Allocator.Error!void {
    const data = bir.instData(inst);
    const lhs: Inst.Index = @fromBackingInt(@intCast(data.lhs));
    const rhs: Inst.Index = @fromBackingInt(@intCast(data.rhs));
    switch (bir.instTag(inst)) {
        .field_access, .tuple_index, .pat_as, .pat_spread, .@"try" => try out.append(gpa, lhs),
        .let_stmt => try out.append(gpa, rhs),
        .let_pattern, .branch => try out.appendSlice(gpa, &.{ lhs, rhs }),
        .type_app, .call, .pat_ctor => {
            try out.append(gpa, lhs);
            try out.appendSlice(gpa, bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Inst.Index));
        },
        .type_fn, .lambda, .let => {
            try out.appendSlice(gpa, bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.lhs))), Inst.Index));
            try out.append(gpa, rhs);
        },
        .case => {
            try out.append(gpa, lhs);
            try out.appendSlice(gpa, bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Inst.Index));
        },
        .type_tuple, .tuple, .list, .interp, .pat_tuple, .pat_list => try out.appendSlice(gpa, bir.extraSlice(inlineRange(data), Inst.Index)),
        .type_record, .record => for (bir.extraSlice(inlineRange(data), Field)) |f| try out.append(gpa, f.value),
        .type_record_ext, .record_update => {
            try out.append(gpa, lhs);
            for (bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.rhs))), Field)) |f| try out.append(gpa, f.value);
        },
        .method_call => {
            try out.append(gpa, lhs);
            const m = bir.extraData(@fromBackingInt(@intCast(data.rhs)), MethodCall);
            try out.appendSlice(gpa, bir.extraSlice(.{ .start = m.args_start, .end = m.args_end }, Inst.Index));
        },
        .type_dispatch => {
            const t = bir.extraData(@fromBackingInt(@intCast(data.rhs)), TypeDispatch);
            try out.appendSlice(gpa, bir.extraSlice(.{ .start = t.args_start, .end = t.args_end }, Inst.Index));
        },
        .let_def => {
            const def = bir.extraData(@fromBackingInt(@intCast(data.lhs)), LetDef);
            if (def.annotation.unwrap()) |a| try out.append(gpa, a);
            try out.appendSlice(gpa, bir.extraSlice(.{ .start = def.params_start, .end = def.params_end }, Inst.Index));
            try out.append(gpa, rhs);
        },
        .markup => try bir.markupValues(gpa, @fromBackingInt(@intCast(data.lhs)), out),
        else => {},
    }
}

/// The bytes of a `string`, `chunk`, `pat_string`, `int`, `float` or
/// `pat_int` instruction.
pub fn bytes(bir: *const Bir, inst: Inst.Index) []const u8 {
    const d = bir.instData(inst);
    return bir.string_bytes[d.lhs..][0..d.rhs];
}

/// The integer an `int` or `pat_int` spelling (`bytes`) writes, or null when
/// it does not fit. The spelling is what lowering kept: decimal or `0x`,
/// optionally negated, and never with a separator the lexer rejected.
///
/// Two patterns are compared by their value and never by their text: `1`
/// and `0x1` are one pattern. The checker (`check/Exhaustive.zig`) compares
/// this integer. The decision tree (`js/Decision.zig`, `IntKey`) compares
/// the double JavaScript makes of the same digits, and a test there holds
/// its reader to this one.
pub fn intValue(text: []const u8) ?i128 {
    if (text.len == 0) return null;
    var body = text;
    var negative = false;
    if (body[0] == '-') {
        negative = true;
        body = body[1..];
    }
    const value: i128 = blk: {
        if (body.len > 2 and body[0] == '0' and (body[1] == 'x' or body[1] == 'X')) {
            break :blk std.fmt.parseInt(i128, body[2..], 16) catch return null;
        }
        break :blk std.fmt.parseInt(i128, body, 10) catch return null;
    };
    return if (negative) -value else value;
}

pub inline fn decl(bir: *const Bir, index: DeclIndex) Decl {
    return bir.decls[index.int()];
}

pub fn declLocals(bir: *const Bir, d: Decl) []const Local {
    return bir.locals[d.locals_start..d.locals_end];
}

pub fn declRefs(bir: *const Bir, d: Decl) []const Ref {
    return bir.refs[d.refs_start..d.refs_end];
}

/// The operator a `lambda` instruction is the desugaring of
/// (static-dispatch-spike.md §3.1, Appendix A.22: `(==)` is
/// `\a b -> a == b`), or null for a lambda someone wrote.
///
/// Matched on SHAPE, with nothing stored on the instruction: two
/// parameters, both COMPILER-MADE locals (`Local.Kind.fresh` — a
/// hand-written `\a b -> a == b` binds named locals and is not this), over
/// a `method_call` whose origin is an operator. Both the checker (which
/// pins such a lambda's type, and reads a saturated one as the operator
/// call it stands for) and the diagnostics (which name the operator) ask
/// this one question, so they cannot drift apart.
///
/// `locals_base` is where the enclosing declaration's locals start in the
/// module-wide table, because a `pat_var`'s index is relative to its
/// declaration.
pub fn operatorSection(bir: *const Bir, inst: Inst.Index, locals_base: u32) ?WellKnown {
    if (inst.int() >= bir.insts.len or bir.instTag(inst) != .lambda) return null;
    const data = bir.instData(inst);
    const params = bir.extraSlice(bir.subRange(@fromBackingInt(@intCast(data.lhs))), Inst.Index);
    if (params.len != 2) return null;
    const body: Inst.Index = @fromBackingInt(@intCast(data.rhs));
    if (body.int() >= bir.insts.len or bir.instTag(body) != .method_call) return null;
    for (params) |p| {
        if (p.int() >= bir.insts.len or bir.instTag(p) != .pat_var) return null;
        const local = locals_base + bir.instData(p).lhs;
        if (local >= bir.locals.len or bir.locals[local].kind != .fresh) return null;
    }
    const m = bir.extraData(@fromBackingInt(@intCast(bir.instData(body).rhs)), MethodCall);
    return if (m.origin == .none) null else m.origin;
}

/// The constraints of a declaration's `where` clause, in source order.
pub fn declWhere(bir: *const Bir, d: Decl) []const WhereConstraint {
    return bir.extraSlice(d.whereRange(), WhereConstraint);
}

pub fn declCtors(bir: *const Bir, d: Decl) []const Ctor {
    return bir.ctors[d.ctors_start..d.ctors_end];
}

pub fn declTypeParams(bir: *const Bir, d: Decl) []const Symbol {
    return bir.symbols[d.type_params_start..d.type_params_end];
}

pub fn importExposed(bir: *const Bir, imp: Import) []const Exposed {
    return bir.exposed[imp.exposed_start..imp.exposed_end];
}

// ---------------------------------------------------------------------------
// Tests. `Lower.zig` exercises every kind against real trees; here only the
// record machinery and the remap are checked in isolation.
// ---------------------------------------------------------------------------

const testing = std.testing;

test "integer spellings compare by value, not by text" {
    try testing.expectEqual(@as(?i128, 1), intValue("1"));
    try testing.expectEqual(@as(?i128, 1), intValue("0x1"));
    try testing.expectEqual(@as(?i128, 255), intValue("0xFF"));
    try testing.expectEqual(@as(?i128, 255), intValue("0x0ff"));
    try testing.expectEqual(@as(?i128, -7), intValue("-7"));
    try testing.expectEqual(@as(?i128, -7), intValue("-0x7"));
    try testing.expectEqual(@as(?i128, 0), intValue("0"));
    try testing.expectEqual(@as(?i128, 0), intValue("-0"));
    // Past an `i128`: no value, and the caller decides what that means.
    try testing.expectEqual(@as(?i128, null), intValue("340282366920938463463374607431768211456"));
    // Nothing the lexer accepts looks like this, but a poisoned spelling
    // must fall back rather than trap.
    try testing.expectEqual(@as(?i128, null), intValue(""));
    try testing.expectEqual(@as(?i128, null), intValue("-"));
    try testing.expectEqual(@as(?i128, null), intValue("nope"));
}

test "extraData reads records positionally and extraLen agrees" {
    try testing.expectEqual(@as(u32, 2), extraLen(SubRange));
    try testing.expectEqual(@as(u32, 4), extraLen(LetDef));
    const words = [_]u32{ 3, std.math.maxInt(u32), 7, 9, 5, 6 };
    var bir: Bir = empty;
    bir.extra = &words;
    const d = bir.extraData(@fromBackingInt(@intCast(0)), LetDef);
    try testing.expectEqual(@as(u32, 3), d.local);
    try testing.expectEqual(@as(?Inst.Index, null), d.annotation.unwrap());
    try testing.expectEqual(@as(u32, 7), @backingInt(d.params_start));
    try testing.expectEqual(@as(u32, 9), @backingInt(d.params_end));
    const r = bir.subRange(@fromBackingInt(@intCast(4)));
    try testing.expectEqual(@as(u32, 1), r.len());
    const fields = bir.extraSlice(.{ .start = @fromBackingInt(@intCast(2)), .end = @fromBackingInt(@intCast(4)) }, Field);
    try testing.expectEqual(@as(usize, 1), fields.len);
    try testing.expectEqual(@as(u32, 7), @backingInt(fields[0].name));
    try testing.expectEqual(@as(u32, 9), fields[0].value.int());
}

test "applyRemap rewrites the symbol column and nothing else needs to know" {
    var symbols = [_]Symbol{ @fromBackingInt(@intCast(0)), @fromBackingInt(@intCast(2)), @fromBackingInt(@intCast(1)) };
    var bir: Bir = empty;
    bir.symbols = &symbols;
    bir.applyRemap(&.{ @fromBackingInt(@intCast(10)), @fromBackingInt(@intCast(11)), @fromBackingInt(@intCast(12)) });
    try testing.expectEqual(@as(Symbol, @fromBackingInt(@intCast(10))), bir.symbol(@fromBackingInt(@intCast(0))));
    try testing.expectEqual(@as(Symbol, @fromBackingInt(@intCast(12))), bir.symbol(@fromBackingInt(@intCast(1))));
    try testing.expectEqual(@as(Symbol, @fromBackingInt(@intCast(11))), bir.symbol(@fromBackingInt(@intCast(2))));
}

test "pattern and type tag ranges" {
    try testing.expect(Inst.Tag.pat_var.isPattern());
    try testing.expect(Inst.Tag.pat_as.isPattern());
    try testing.expect(!Inst.Tag.@"error".isPattern());
    try testing.expect(Inst.Tag.type_record_ext.isType());
    try testing.expect(!Inst.Tag.int.isType());
}
