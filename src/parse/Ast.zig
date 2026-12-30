//! The abstract syntax tree (docs/design/frontend.md §3.5, language.md §3).
//!
//! Shaped like `std.zig.Ast`: one `MultiArrayList` of fixed-size nodes —
//! a tag, a main token and two `u32`s — plus one shared `extra` sidecar for
//! everything variable-length, plus the parse errors in source order. There
//! is no pointer and no slice into the source anywhere in it: every
//! reference is a `u32` index into `nodes`, `extra`, the token list or the
//! comment list, so the whole thing is three flat arrays that copy, cache
//! and (in a daemon) mmap without a fixup pass.
//!
//! The tree is LOSSLESS together with the token and comment arrays and the
//! line-start table: every construct keeps a node, including grouping
//! parentheses (`paren`, `type_paren`, `pat_paren`) which lowering ignores
//! but the formatter and the AST dump need in order to reflect the source.
//!
//! The tree is always STRUCTURALLY COMPLETE, errors or not (fast-compiler.md
//! §5): a syntax error produces an `error_*` placeholder node where the
//! missing construct would be, every list is closed, every `case` has a
//! branch list, so downstream passes treat a broken file like any other and
//! `beni dump --stage=ast` can show what the parser made of it.
//!
//! What `Data.lhs`/`Data.rhs` mean is documented per tag on `Node.Tag`,
//! and — like `std.zig.Ast.full*` — every composite kind has a typed
//! accessor view (`fullDefinition`, `fullIf`, …) so nobody decodes the two
//! words by hand. Ranges (`SubRange`) are half-open `[start, end)` index
//! pairs into `extra`; `extraData` reads a named struct out of `extra` the
//! way `std.zig.Ast.extraData` does.
//!
//! Doc comments (language.md §2.3) are not in the tree: they stay in the
//! comment array, and each declaration's header records the RANGE of
//! comment indices attached to it (`DeclHeader.doc_start..doc_end`), with
//! the module doc's range on the `Ast` itself. Attachment is a syntactic
//! fact decided by the parser, which is why its two diagnostics are parse
//! errors.

const std = @import("std");
const Allocator = std.mem.Allocator;
const Token = @import("../lex/Token.zig");
const Diagnostics = @import("Diagnostics.zig");

const Ast = @This();

/// Owned. `nodes[0]` is always `root`.
nodes: NodeList.Slice,
/// Owned. Ranges and multi-word payloads, indexed from node data.
extra: []const u32,
/// Owned. Parse diagnostics in source order (of their start offset), each
/// with the payload `Diagnostics.message` needs.
errors: []const Diagnostics.Item,
/// Comment indices `[start, end)` of the `--!` block(s) attached to the
/// module; plain comments inside the range are trivia and are skipped by
/// consumers. Empty when `start == end`.
module_doc: CommentRange,

pub const NodeList = std.MultiArrayList(Node);
pub const TokenIndex = u32;

/// A half-open range of comment indices.
pub const CommentRange = struct {
    start: u32,
    end: u32,

    pub const empty: CommentRange = .{ .start = 0, .end = 0 };
};

/// Index into `extra`.
pub const ExtraIndex = enum(u32) {
    _,
};

/// A half-open range `[start, end)` of `extra`, whose elements are `u32`
/// values of a kind the owning tag documents (node indices unless stated).
pub const SubRange = struct {
    start: ExtraIndex,
    end: ExtraIndex,

    pub fn len(r: SubRange) u32 {
        return @backingInt(r.end) - @backingInt(r.start);
    }
};

/// Index into the token list, or null.
pub const OptionalTokenIndex = enum(u32) {
    none = std.math.maxInt(u32),
    _,

    pub fn unwrap(i: OptionalTokenIndex) ?TokenIndex {
        return if (i == .none) null else @backingInt(i);
    }

    pub fn fromToken(t: TokenIndex) OptionalTokenIndex {
        return @fromBackingInt(@intCast(t));
    }
};

pub const Node = struct {
    tag: Tag,
    /// The token that best identifies the node: the literal or identifier
    /// for leaves, the operator for binary operators, the opening bracket
    /// for bracketed forms, the keyword for `if`/`let`/`case`, the name for
    /// declarations. Documented per tag.
    main_token: TokenIndex,
    data: Data,

    /// Meaning depends on `tag`; see `Tag`. `unused` fields are zero.
    pub const Data = struct {
        lhs: u32,
        rhs: u32,

        pub const unused: u32 = 0;
    };

    /// Index into `nodes`.
    pub const Index = enum(u32) {
        root = 0,
        _,

        pub fn toOptional(i: Index) OptionalIndex {
            const result: OptionalIndex = @fromBackingInt(@intCast(@backingInt(i)));
            std.debug.assert(result != .none);
            return result;
        }

        pub fn int(i: Index) u32 {
            return @backingInt(i);
        }
    };

    /// Index into `nodes`, or null.
    pub const OptionalIndex = enum(u32) {
        root = 0,
        none = std.math.maxInt(u32),
        _,

        pub fn unwrap(i: OptionalIndex) ?Index {
            return if (i == .none) null else @fromBackingInt(@intCast(@backingInt(i)));
        }
    };

    comptime {
        std.debug.assert(@sizeOf(Tag) == 1);
        std.debug.assert(@sizeOf(Data) == 8);
    }

    /// Every production of language.md §3. The comment on each tag states
    /// what `main_token`, `lhs` and `rhs` hold.
    pub const Tag = enum(u8) {
        // ---- Module ----------------------------------------------------

        /// The whole file. `main_token` is token 0. `lhs..rhs` is the
        /// `SubRange` of top-level nodes — `import`s and declarations, in
        /// source order (an `import` after a declaration is kept in place
        /// and reported).
        root,
        /// `import Json.Decode as D exposing (Decoder, string)`.
        /// `main_token` is `import`; `lhs` is the `ExtraIndex` of an
        /// `Import`; `rhs` unused.
        import,
        /// One name in an `exposing` list. `main_token` is the identifier
        /// (lower or upper); `lhs` is the `(` of Elm's `T(..)` written after
        /// it (reported as `expected_token`), or 0; `rhs` unused.
        exposed,
        /// `@ownership_summary_size(module, 262144)` or `…(131072)`, a line of
        /// its own at column 1 (ownership-v2.md §4.4). `main_token` is the
        /// `@`, the name the token after it; `lhs` is the integer's token, or
        /// 0 when it is missing (reported); `rhs` is 1 when `module` is
        /// written. Whether it may stand where it does is lowering's.
        attribute,

        // ---- Declarations ----------------------------------------------
        //
        // Every declaration's `lhs` is the `ExtraIndex` of a struct that
        // BEGINS with `DeclHeader` (visibility tokens and the doc-comment
        // range), so `declHeader` works on any of them. `main_token` is the
        // declared name; the keywords in front of it (`type`, `alias`,
        // `foreign`) are the immediately preceding tokens.

        /// `name : Type`. `lhs` is the `ExtraIndex` of a `DeclHeader`;
        /// `rhs` is the type node.
        annotation,
        /// `name PatAtom* = Expr`. `lhs` is the `ExtraIndex` of a
        /// `Definition` (header, then the parameter pattern range); `rhs`
        /// is the body expression.
        definition,
        /// `type alias Name a b = Type`. `lhs` is the `ExtraIndex` of a
        /// `TypeAlias` (header, then the parameter token range); `rhs` is
        /// the body type.
        type_alias,
        /// `type Name a = A | B a`. `lhs` is the `ExtraIndex` of a
        /// `TypeDecl` (header, parameter token range, constructor node
        /// range); `rhs` unused.
        type_decl,
        /// One constructor of a `type`. `main_token` is the upper
        /// identifier; `lhs..rhs` is the `SubRange` of argument type nodes.
        constructor,
        /// `foreign rung name : Type` (language.md §5.4). `lhs` is the
        /// `ExtraIndex` of a `DeclHeader`; `rhs` is the type node. The rung
        /// (`pure`, `impure`, `suspends`; transparent-effects-proposal.md
        /// §14.1) is the lower identifier just before the name, and
        /// `foreign` the token before that; with no rung, which the parser
        /// reported, `foreign` is just before the name.
        foreign_value,
        /// `foreign type Name a b`. `lhs` is the `ExtraIndex` of a
        /// `ForeignType` (header, then the parameter token range); `rhs`
        /// unused.
        foreign_type,
        /// `schema Name a = ...` or `schema Name a tagged ...`.
        /// `lhs` is the `ExtraIndex` of a `SchemaDecl`; `rhs` unused.
        schema_decl,

        // ---- Schema syntax (schema.md §2) ------------------------------

        /// A schema name or parameter applied to zero or more schema atoms.
        /// `main_token` is the name; `lhs..rhs` is the argument range.
        schema_operand,
        /// A parenthesised schema operand. `lhs` is the inner node.
        schema_paren,
        /// `{ field : Schema ... }`. `lhs..rhs` is the field range.
        schema_record,
        /// A field. `lhs` is extra `SchemaField`.
        schema_field,
        /// A declaration-level operand with value modifiers. `lhs` is extra
        /// `SchemaField`; its field header/name are unused.
        schema_value,
        /// `tagged "key" of ...`. `lhs` is extra `SchemaTagged`.
        schema_tagged,
        /// A tagged variant. `lhs` is extra `SchemaVariant`.
        schema_variant,
        /// `as "external"`; `lhs` is the string node.
        schema_as,
        /// `via conversion`; `lhs` is the expression atom.
        schema_via,
        /// `optional`.
        schema_optional,
        /// `nullable`.
        schema_nullable,

        // ---- Types -----------------------------------------------------

        /// A type variable. `main_token` is the lower identifier; `lhs` is
        /// the `OptionalTokenIndex` of an `equatable` marker written in
        /// front of it (checker.md Appendix A/B, core only), `none`
        /// otherwise. `rhs` unused.
        type_var,
        /// A named type, applied to zero or more atoms: `Int`, `Maybe a`,
        /// `Dict.Dict k v`. `main_token` is the upper or qualified upper
        /// identifier; `lhs..rhs` is the `SubRange` of argument type nodes.
        type_con,
        /// `a, b -> c` (language.md §3): n-ary, right associative in its
        /// RESULT. `main_token` is the arrow; `lhs` is the `ExtraIndex` of
        /// a `SubRange` of parameter type nodes (one or more), `rhs` the
        /// result type.
        type_fn,
        /// `⊤` or the accepted synonym `()` (language.md §12.10).
        /// `main_token` is the `⊤`, or the `(`.
        type_unit,
        /// `⊥`, core's empty type (language.md §12.10). `main_token` is
        /// the `⊥`.
        type_bottom,
        /// `( Type )`, grouping. `main_token` is `(`; `lhs` is the inner
        /// type.
        type_paren,
        /// `( a, b )`, arity ≥ 2. `main_token` is `(`; `lhs..rhs` is the
        /// `SubRange` of element types.
        type_tuple,
        /// `{}` or `{ x : Int, y : Int }`. `main_token` is `{`; `lhs..rhs`
        /// is the `SubRange` of `record_type_field` nodes.
        type_record,
        /// `{ r | x : Int }`. `main_token` is `{`; `lhs` is the base
        /// variable's token; `rhs` is the `ExtraIndex` of a `SubRange` of
        /// `record_type_field` nodes.
        type_record_ext,
        /// `x : Int` inside a record type. `main_token` is the field name;
        /// `lhs` is the type.
        record_type_field,
        /// `sync ( Type )` in a `foreign` value's signature
        /// (transparent-effects-proposal.md §15.2). `main_token` is the
        /// word `sync`, or `pure` (§15.1, amended 2026-12-29); `lhs` is the
        /// parenthesised type after it.
        type_sync,
        /// An ownership word in front of a parameter's or the result's type
        /// in a top-level signature (ownership-checker.md §24.3):
        /// `borrowed List a`. `main_token` is the word; `lhs` is the type
        /// after it, itself a `type_own` when several words stand there.
        type_own,
        /// `k.compare : k, k -> Order`, one constraint of a `where` clause
        /// (static-dispatch-spike.md §2.1). `main_token` is the constrained
        /// variable's lower identifier; the method name is the abutting
        /// `dot_lower` at `main_token + 1` and the `:` the one after that;
        /// `lhs` is the type. Only a top-level annotation or `foreign`
        /// value has these, in `DeclHeader.where_start..where_end`.
        where_constraint,

        // ---- Expressions: leaves ---------------------------------------

        /// `main_token` is the literal.
        int,
        /// `main_token` is the literal.
        float,
        /// `main_token` is the literal.
        char,
        /// `"chunk ${expr} chunk"`. `main_token` is `str_start`; `lhs..rhs`
        /// is the `SubRange` of parts, each a `chunk` or an `interp`. An
        /// empty string has an empty range.
        string,
        /// A run of literal text inside a string. `main_token` is the
        /// `str_chunk`.
        chunk,
        /// `${ expr }` inside a string. `main_token` is `interp_start`;
        /// `lhs` is the expression.
        interp,
        /// One or more consecutive `\\` lines (language.md §2.7).
        /// `main_token` is the first `multiline_line`; `lhs` is the last
        /// one (the lines are the consecutive tokens between them).
        multiline_string,
        /// A value name, `x` or `List.map`. `main_token` is the identifier.
        ident,
        /// A constructor, `Just` or `Maybe.Just`. `main_token` is the
        /// identifier.
        ctor,
        /// `.field` as a function. `main_token` is the `dot_lower`.
        accessor,
        /// `(+)` — an operator as a function. `main_token` is the operator
        /// token (the parentheses are the neighbouring tokens).
        op_fn,
        /// `⊤` or the accepted synonym `()` (language.md §12.10).
        /// `main_token` is the `⊤`, or the `(`.
        unit,

        // ---- Expressions: composite ------------------------------------

        /// `-x`. `main_token` is `-`; `lhs` is the operand.
        negate,
        /// `...xs`, an item of a `list` (language.md §6.8). `main_token`
        /// is the `ellipsis`; `lhs` is the operand.
        spread,
        /// `( e )`, grouping. `main_token` is `(`; `lhs` is the inner
        /// expression.
        paren,
        /// `( a, b )`, arity ≥ 2. `main_token` is `(`; `lhs..rhs` is the
        /// `SubRange` of elements.
        tuple,
        /// `[ a, b ]`. `main_token` is `[`; `lhs..rhs` is the `SubRange` of
        /// elements.
        list,
        /// `{ a = 1 }`. `main_token` is `{`; `lhs..rhs` is the `SubRange` of
        /// `field` nodes.
        record,
        /// `{ r | a = 1 }`. `main_token` is `{`; `lhs` is the base name's
        /// token; `rhs` is the `ExtraIndex` of a `SubRange` of `field`
        /// nodes.
        record_update,
        /// `a = expr` inside a record. `main_token` is the field name;
        /// `lhs` is the value.
        field,
        /// `e.name`. `main_token` is the `dot_lower`; `lhs` is the target.
        field_access,
        /// `e.0`. `main_token` is the `dot_index`; `lhs` is the target.
        tuple_index,
        /// `f a b`. `main_token` is the function's first token; `lhs..rhs`
        /// is the `SubRange` whose element 0 is the function and whose
        /// remaining elements are the arguments (at least one).
        apply,
        /// `e?`. `main_token` is `?`; `lhs` is the operand.
        question,
        /// `_` in argument position of an `apply` (language.md §6.7): the
        /// argument the call does not supply, which lowering turns into a
        /// lambda over the innermost enclosing application. `main_token` is
        /// `_`; data unused. Anywhere else a `_` is a pattern, or
        /// `placeholder_outside_argument`.
        placeholder,

        // Binary operators (language.md §6.5): `main_token` is the
        // operator; `lhs` and `rhs` are the operands.

        /// `+`
        add,
        /// `-`
        sub,
        /// `*`
        mul,
        /// `/`
        div,
        /// `//`
        int_div,
        /// `^`
        pow,
        /// `^^`
        int_pow,
        /// `++`
        append,
        /// `::`
        cons,
        /// `==`
        eq,
        /// `/=`
        neq,
        /// `<`
        lt,
        /// `>`
        gt,
        /// `<=`
        lte,
        /// `>=`
        gte,
        /// `&&`
        bool_and,
        /// `||`
        bool_or,
        /// `<|`
        pipe_left,
        /// `|>`
        pipe_right,

        /// `\a b -> e`. `main_token` is `\`; `lhs` is the `ExtraIndex` of
        /// a `SubRange` of parameter patterns; `rhs` is the body.
        lambda,
        /// `if c then a else b`. `main_token` is `if`; `lhs` is the
        /// condition; `rhs` is the `ExtraIndex` of an `If`.
        @"if",
        /// `if c then a`, an `if` without `else` (language.md §12.10).
        /// `main_token` is `if`; `lhs` is the condition; `rhs` the `then`
        /// body.
        if_then,
        /// `let … in e`. `main_token` is `let`; `lhs` is the `ExtraIndex`
        /// of a `SubRange` of binding nodes (`let_def`, `let_annotation`,
        /// `let_pattern`); `rhs` is the body.
        let,
        /// `name PatAtom* = Expr` in a `let`. `main_token` is the name;
        /// `lhs` is the `ExtraIndex` of a `SubRange` of parameter patterns;
        /// `rhs` is the body.
        let_def,
        /// `name : Type` in a `let`. `main_token` is the name; `lhs` is the
        /// type.
        let_annotation,
        /// `( a, b ) = Expr` in a `let`. `main_token` is the pattern's first
        /// token; `lhs` is the pattern; `rhs` is the expression.
        let_pattern,
        /// `x <- f a` in a `let` (language.md §6.7): the rest-of-block bind,
        /// whose `rest` — the bindings after it and the `in` body — becomes
        /// the last argument of `f a`. `main_token` is the pattern's first
        /// token; `lhs` is the pattern; `rhs` is the application.
        let_bind,
        /// A block of two or more items, or of one binding (language.md
        /// §12.2, frontend.md §11.3): its lines, the last one the value.
        /// `main_token` is the first item's first token; `lhs` is the
        /// `ExtraIndex` of a `SubRange` of the items before the value
        /// (`let_def`, `let_annotation`, `let_pattern`, `let_bind`,
        /// `stmt`); `rhs` is the value. Laid out as `let` is, so
        /// `fullLet` reads both.
        block,
        /// A statement: an expression item of a block that is not its last
        /// (language.md §12.2). `main_token` is its first token; `lhs` is
        /// the expression; `rhs` is its last token, which a diagnostic about
        /// the whole statement spans to.
        stmt,
        /// `case e of branches`. `main_token` is `case`; `lhs` is the
        /// scrutinee; `rhs` is the `ExtraIndex` of a `SubRange` of `branch`
        /// nodes (at least one, an `error_branch` if none was written).
        case,
        /// `Pattern -> Expr`. `main_token` is the pattern's first token;
        /// `lhs` is the pattern; `rhs` is the body.
        branch,

        // ---- Patterns --------------------------------------------------

        /// `_`. `main_token` is `_`.
        pat_wild,
        /// A variable. `main_token` is the lower identifier.
        pat_var,
        /// `Just x`, `Maybe.Just x`, or a nullary `Nothing`. `main_token`
        /// is the constructor; `lhs..rhs` is the `SubRange` of argument
        /// patterns.
        pat_ctor,
        /// `main_token` is the literal.
        pat_int,
        /// `-1`. `main_token` is `-`; the literal is the next token.
        pat_neg_int,
        /// `main_token` is the literal.
        pat_char,
        /// A string without interpolation. `main_token` is `str_start`; the
        /// tokens up to the matching `str_end` are the content.
        pat_string,
        /// `⊤` or the accepted synonym `()` (language.md §12.10).
        /// `main_token` is the `⊤`, or the `(`.
        pat_unit,
        /// `( p )`, grouping. `main_token` is `(`; `lhs` is the inner
        /// pattern.
        pat_paren,
        /// `( a, b )`. `main_token` is `(`; `lhs..rhs` is the `SubRange` of
        /// element patterns.
        pat_tuple,
        /// `[ a, b ]`. `main_token` is `[`; `lhs..rhs` is the `SubRange` of
        /// element patterns.
        pat_list,
        /// `{ a, b }`. `main_token` is `{`; `lhs..rhs` is the `SubRange` of
        /// field name TOKENS (not nodes).
        pat_record,
        /// `x :: xs`, right associative. `main_token` is `::`; `lhs` is the
        /// head, `rhs` the tail.
        pat_cons,
        /// `p as name`. `main_token` is `as`; `lhs` is the pattern; `rhs`
        /// is the name's token.
        pat_as,
        /// `...rest` or `..._`, an item of a `pat_list` (language.md §6.8).
        /// `main_token` is the `ellipsis`; `lhs` is the operand, a
        /// `pat_var` or `pat_wild`.
        pat_spread,

        // ---- Markup (language.md §11.3, frontend.md §9.4) ----------------
        //
        // The four markup expressions share one record: `main_token` is the
        // opening `<` and `lhs` the `ExtraIndex` of a `Markup` (`rhs`
        // unused). `fullMarkup` reads it.

        /// `<div …>…</div>`, `<div … />`, a component `<Card … />`.
        markup_element,
        /// `<>…</>`: no name and no attributes.
        markup_fragment,
        /// `<For …>…</For>`, the built-in list form (§11.9).
        markup_for,
        /// `<Show …>…</Show>`, the built-in keyed conditional (§11.18).
        markup_show,
        /// `name`, `name="…"` or `name={e}` in a tag. `main_token` is the
        /// `markup_attr`; `lhs` is the value node as a `Node.OptionalIndex`
        /// (`none` for a bare name); `rhs` is the `{` of a braced value, 0
        /// for a quoted value or a bare name.
        markup_attr,
        /// `"name"=value`, the untyped escape (§11.5). `main_token` is the
        /// name's `str_start`; `lhs` is the `ExtraIndex` of a
        /// `MarkupAttrEscape`, which records the value and its brace, so no
        /// reader re-derives either from the tokens after the name.
        markup_attr_escape,
        /// `{...e}` in a tag. `main_token` is the `{`; `lhs` is `e`.
        markup_spread,
        /// A run of text between tags, as written. `main_token` is the
        /// `markup_text`.
        markup_text,
        /// `{e}` between tags. `main_token` is the `{`; `lhs` is `e`.
        markup_hole,
        /// `{}`, or a hole holding only comments. `main_token` is the `{`;
        /// the `}` is the next token.
        markup_empty_hole,

        // ---- Vocabulary declarations (language.md §11.14) --------------
        //
        // `lhs` is the `ExtraIndex` of a `VocabDecl`, which begins with a
        // `DeclHeader`; `rhs` unused. `main_token` is the name: the name's
        // `str_start` for the first three, the `lower_ident` for
        // `vocab_markup`. The contextual word (`element`, …) is the token
        // before it.

        /// `pub element "input" void`.
        vocab_element,
        /// `pub attribute "value" property on "input" : String`.
        vocab_attribute,
        /// `pub event "onInput" via targetValue : String`.
        vocab_event,
        /// `pub markup map : Html a, (a -> b) -> Html b`.
        vocab_markup,

        // ---- Error placeholders ----------------------------------------
        //
        // Where a construct was required and could not be parsed. `main_token`
        // is the token at which the error was detected; `lhs` is the
        // `@intFromEnum` of the `diagnostic.Code`; `rhs` is the index into
        // `errors` of the diagnostic, or `maxInt(u32)` when it was not
        // reported (the token came from the lexer already reported, or the
        // parser was resynchronising).

        error_decl,
        error_exposed,
        error_type,
        error_expr,
        error_pattern,
        error_constructor,
        error_binding,
        error_branch,
        error_field,

        pub fn isError(tag: Tag) bool {
            return @backingInt(tag) >= @backingInt(Tag.error_decl);
        }

        pub fn isBinop(tag: Tag) bool {
            return @backingInt(tag) >= @backingInt(Tag.add) and @backingInt(tag) <= @backingInt(Tag.pipe_right);
        }

        pub fn isDecl(tag: Tag) bool {
            return switch (tag) {
                .annotation, .definition, .type_alias, .type_decl, .foreign_value, .foreign_type, .schema_decl, .vocab_element, .vocab_attribute, .vocab_event, .vocab_markup => true,
                else => false,
            };
        }

        /// The four tags `fullMarkup` reads.
        pub fn isMarkup(tag: Tag) bool {
            return switch (tag) {
                .markup_element, .markup_fragment, .markup_for, .markup_show => true,
                else => false,
            };
        }

        /// The four vocabulary declarations `fullVocab` reads.
        pub fn isVocab(tag: Tag) bool {
            return switch (tag) {
                .vocab_element, .vocab_attribute, .vocab_event, .vocab_markup => true,
                else => false,
            };
        }

        /// The node tag for a binary operator token, or null.
        pub fn fromOperator(token: Token.Tag) ?Tag {
            return switch (token) {
                .op_plus => .add,
                .op_minus => .sub,
                .op_star => .mul,
                .op_slash => .div,
                .op_slash_slash => .int_div,
                .op_caret => .pow,
                .op_caret_caret => .int_pow,
                .op_plus_plus => .append,
                .op_colon_colon => .cons,
                .op_eq_eq => .eq,
                .op_ne, .ascii_ne => .neq,
                .op_lt => .lt,
                .op_gt => .gt,
                .op_le, .ascii_le => .lte,
                .op_ge, .ascii_ge => .gte,
                .op_and_and => .bool_and,
                .op_or_or => .bool_or,
                .op_pipe_left, .ascii_pipe_left => .pipe_left,
                .op_pipe_right, .ascii_pipe_right => .pipe_right,
                else => null,
            };
        }
    };
};

// ---------------------------------------------------------------------------
// Extra-data records. Every field is a u32-sized enum or integer so
// `extraData` can read them back positionally.
// ---------------------------------------------------------------------------

/// The front of every declaration's extra record.
/// The ownership words (ownership-checker.md §24.2): contextual words in a
/// top-level signature of core or a platform package, and `crossing` in
/// front of `foreign type`. Lowering records them as a bit set per position
/// (`Bir.OwnSlot`), bit `@intFromEnum(word)`.
pub const OwnWord = enum(u5) {
    unused,
    borrowed,
    aliased,
    returned,
    escaped,
    consumed,
    once,
    many,
    owned,
    fresh,
    exclusive,
    unknown,
    crossing,
    entry,
    // The words only the ownership checker v2 reads (ownership-v2.md
    // §2.13.6), after every word v1 reads: lowering keeps a signature
    // that carries one in a column of its own (`Bir.Decl.own2_start`).
    written,
    stored,
    taken,
    lent,
    lentoptional,
    cellnew,
    cellempty,
    cellread,
    cellwrite,
    cellstored,
    cellupdate,
    cellmodify,
    cellcomplete,
    builderdone,
    concatenated,
    // The result selectors (ownership-v2.md §2.13.6): an element
    // of parameter 1 read in place, a fresh copy of parameter 1's storage,
    // parameter 1 put in front of parameter 2. `enum(u5)` is full with them.
    elementof,
    copyof,
    prepended,

    /// The word a signature's identifier is, `crossing` excepted: that one
    /// is read only in front of `foreign`.
    pub fn inSignature(text: []const u8) ?OwnWord {
        const w = std.meta.stringToEnum(OwnWord, text) orelse return null;
        return if (w == .crossing) null else w;
    }

    pub fn bit(w: OwnWord) u32 {
        return @as(u32, 1) << @backingInt(w);
    }

    /// The words the ownership checker v1 reads, `unused` through `entry`.
    /// Every other bit is v2's alone (ownership-v2.md §8: v1 is frozen).
    pub const v1_mask: u32 = (@as(u32, 1) << (@as(u5, @backingInt(OwnWord.entry)) + 1)) - 1;

    /// Whether `w` is read only by the ownership checker v2.
    pub fn isV2(w: OwnWord) bool {
        return w.bit() & v1_mask == 0;
    }
};

/// The ownership words only the ownership checker reads
/// (`ownership-kernel.md` §6 rule 10, *A position*): `Ast.OwnWord` is
/// `enum(u5)` and full, and v1 and v2 must read every signature as before,
/// so lowering keeps these in a column of their own (`Bir.Decl.own_walk_start`),
/// beside the signature's other words, which stay where they were.
pub const OwnWord3 = enum(u5) {
    /// The parameter names one position of the list that parameter 0 is.
    position,
    /// The operation reads the parameter's storage and no value it holds:
    /// a length, a key, the index, or the values' references moved, never
    /// their contents (`ownership-kernel.md` §12, research report 161).
    shallow,
    /// The result holds no value of a type variable: an empty dictionary,
    /// a builder's holes, the answer of a call that never answers
    /// (`ownership-kernel.md` §12 item 8). Beside `fresh`.
    hollow,
    /// The function parameter is handed what parameter 0 holds, or a value
    /// from outside the program, and nothing else: `each`'s
    /// `for (const x of xs) f(x)` (`ownership-kernel.md` §6 rule 10,
    /// *What a function is handed*).
    iterates,
    /// The function parameter is handed the contents of the cell that
    /// parameter 0 is, `borrowed`, at once and once, and its answer is the
    /// result: an answer that holds a part of them is `borrow_escapes`
    /// (`ownership-kernel.md` §13 item 14, rule (B)). On a `pure` function
    /// parameter 1 beside a `cellread` parameter 0.
    cellborrow,

    pub fn inSignature(text: []const u8) ?OwnWord3 {
        return std.meta.stringToEnum(OwnWord3, text);
    }

    pub fn bit(w: OwnWord3) u32 {
        return @as(u32, 1) << @backingInt(w);
    }
};

/// The ownership words in front of a type declaration (ownership-v2.md
/// §2.13.5, §2.13.6), contextual and core's and the platforms' alone:
/// `sequence` before `foreign type` (storage of kind list, one `[*]` child
/// of the parameter), `cell` before `type` after `pub opaque`, or before
/// `foreign type` (a stable handle, one barrier `◆` child), `sender`
/// before `type alias` (the temporary alias form of `Send`'s protocol),
/// `keyed` before a two-parameter `foreign type` (storage of kind list whose
/// one `[*]` child is the second parameter, the value: a keyed collection
/// whose keys hold no cell, `ownership-kernel.md` §12).
/// `failure` stands before a constructor instead: the token before a
/// `constructor` node's name.
pub const OwnTypeWord = enum(u8) {
    sequence,
    cell,
    sender,
    keyed,

    pub fn fromText(text: []const u8) ?OwnTypeWord {
        return std.meta.stringToEnum(OwnTypeWord, text);
    }
};

pub const DeclHeader = struct {
    /// The `pub` token, if any.
    pub_token: OptionalTokenIndex,
    /// The `opaque` token, if any (legal only on `type_decl`; kept on the
    /// others so the misuse is visible to the formatter).
    opaque_token: OptionalTokenIndex,
    /// The `equatable` token, if any: `pub equatable foreign type List a`
    /// (checker.md Appendix A/B). The grammar allows it only directly
    /// before `foreign type`; whether the file may write it at all is a
    /// package fact lowering decides (`equatable_outside_core`).
    equatable_token: OptionalTokenIndex,
    /// The `crossing` token, if any: `pub crossing foreign type Event`
    /// (ownership-checker.md §24.2). The grammar allows it only directly
    /// before `foreign type` or `equatable foreign type`; whether the file
    /// may write it is a package fact lowering decides.
    crossing_token: OptionalTokenIndex = .none,
    /// The type word, if any (`OwnTypeWord`): after `equatable`, directly
    /// before `foreign`, `type` or `type alias`. Whether it may stand on
    /// this declaration, and in this package, is lowering's to decide.
    own_type_token: OptionalTokenIndex = .none,
    /// Comment indices `[doc_start, doc_end)` of the attached `--|` block.
    doc_start: u32,
    doc_end: u32,
    /// `SubRange` of `where_constraint` nodes (static-dispatch-spike.md
    /// §2.1), empty when the declaration has no `where` clause. Only a
    /// top-level `annotation` or `foreign_value` can carry one; it lives on
    /// the header rather than on those two records so `declHeader` — the one
    /// accessor every declaration shares — reaches it (plan §5.1).
    where_start: ExtraIndex,
    where_end: ExtraIndex,

    pub const none: DeclHeader = .{
        .pub_token = .none,
        .opaque_token = .none,
        .equatable_token = .none,
        .doc_start = 0,
        .doc_end = 0,
        .where_start = @fromBackingInt(@intCast(0)),
        .where_end = @fromBackingInt(@intCast(0)),
    };

    /// The `where` clause's constraints, empty when there is none.
    pub fn whereRange(h: DeclHeader) SubRange {
        return .{ .start = h.where_start, .end = h.where_end };
    }

    pub fn docs(h: DeclHeader) CommentRange {
        return .{ .start = h.doc_start, .end = h.doc_end };
    }
};

pub const Import = struct {
    path: Node.OptionalIndex = .none,
    type_expr: Node.OptionalIndex = .none,
    /// The module path token (`upper_ident` or `qualified_upper`), or none
    /// when it was missing.
    name: OptionalTokenIndex,
    /// The `as` alias token, if any.
    alias: OptionalTokenIndex,
    /// `SubRange` of `exposed` nodes; empty with no `exposing`. Whether
    /// `exposing` was written at all is `exposing_token`.
    exposed_start: ExtraIndex,
    exposed_end: ExtraIndex,
    exposing_token: OptionalTokenIndex,
};

pub const Definition = struct {
    header: DeclHeader,
    /// `SubRange` of parameter pattern nodes.
    params_start: ExtraIndex,
    params_end: ExtraIndex,
};

pub const TypeAlias = struct {
    header: DeclHeader,
    /// `SubRange` of type-parameter TOKENS (lower identifiers).
    params_start: ExtraIndex,
    params_end: ExtraIndex,
};

pub const TypeDecl = struct {
    header: DeclHeader,
    /// `SubRange` of type-parameter TOKENS.
    params_start: ExtraIndex,
    params_end: ExtraIndex,
    /// `SubRange` of `constructor` nodes (an `error_constructor` when the
    /// list was empty or broken).
    ctors_start: ExtraIndex,
    ctors_end: ExtraIndex,
};

pub const ForeignType = struct {
    header: DeclHeader,
    /// `SubRange` of type-parameter TOKENS.
    params_start: ExtraIndex,
    params_end: ExtraIndex,
};

pub const SchemaDecl = struct {
    header: DeclHeader,
    params_start: ExtraIndex,
    params_end: ExtraIndex,
    body: Node.Index,
};

pub const SchemaField = struct {
    header: DeclHeader,
    operand: Node.Index,
    modifiers_start: ExtraIndex,
    modifiers_end: ExtraIndex,
};

pub const SchemaTagged = struct {
    discriminator: Node.Index,
    variants_start: ExtraIndex,
    variants_end: ExtraIndex,
};

pub const SchemaVariant = struct {
    payload: Node.OptionalIndex,
    rename: Node.OptionalIndex,
};

pub const If = struct {
    then_expr: Node.Index,
    else_expr: Node.Index,
};

/// Every markup expression's record (`markup_element`, `markup_fragment`,
/// `markup_for`, `markup_show`).
pub const Markup = struct {
    /// The tag name (`markup_name`); none for a fragment.
    name: OptionalTokenIndex,
    /// `SubRange` of attribute nodes: `markup_attr`, `markup_attr_escape`,
    /// `markup_spread`, `error_expr`.
    attrs_start: ExtraIndex,
    attrs_end: ExtraIndex,
    /// `SubRange` of child nodes: `markup_text`, `markup_hole`,
    /// `markup_empty_hole`, markup expressions, `error_expr`.
    children_start: ExtraIndex,
    children_end: ExtraIndex,
    /// The `>` that ends the opening tag or the `/>` of a self-closing one;
    /// none when the parser ended the tag at a token that could not continue
    /// it.
    open_end: OptionalTokenIndex,
    /// The `</` of the closing tag; none for a self-closing tag or an
    /// element the parser closed at `unclosed_element`.
    close: OptionalTokenIndex,
};

/// A `markup_attr_escape`'s record.
pub const MarkupAttrEscape = struct {
    /// The name's `string` node.
    name: Node.Index,
    /// The value; none when the tag ended before one (the parser has
    /// reported it).
    value: Node.OptionalIndex,
    /// The `{` of a braced value; none for a quoted one.
    brace: OptionalTokenIndex,
};

/// A vocabulary declaration's record (language.md §11.14).
pub const VocabDecl = struct {
    header: DeclHeader,
    /// The name's `string` node; none for `vocab_markup`, whose name is its
    /// `main_token`.
    name: Node.OptionalIndex,
    /// The facts, as the token range `[facts_start, facts_end)`: each fact
    /// word followed by its arguments (strings, or `via`'s name).
    facts_start: u32,
    facts_end: u32,
    /// The type after `:`; none for `vocab_element`.
    type_expr: Node.OptionalIndex,
};

// ---------------------------------------------------------------------------
// Typed accessor views. Each mirrors a `std.zig.Ast.full.*` struct: the
// caller asks for a node of a known tag and gets every part by name.
// ---------------------------------------------------------------------------

pub const full = struct {
    pub const Import = struct {
        path: ?Node.Index,
        type_expr: ?Node.Index,
        import_token: TokenIndex,
        name: ?TokenIndex,
        alias: ?TokenIndex,
        exposing_token: ?TokenIndex,
        exposed: []const Node.Index,
    };

    pub const Annotation = struct {
        header: DeclHeader,
        name: TokenIndex,
        type_expr: Node.Index,
    };

    pub const Definition = struct {
        header: DeclHeader,
        name: TokenIndex,
        params: []const Node.Index,
        body: Node.Index,
    };

    pub const TypeAlias = struct {
        header: DeclHeader,
        name: TokenIndex,
        params: []const TokenIndex,
        body: Node.Index,
    };

    pub const TypeDecl = struct {
        header: DeclHeader,
        name: TokenIndex,
        params: []const TokenIndex,
        ctors: []const Node.Index,
    };

    pub const ForeignValue = struct {
        header: DeclHeader,
        name: TokenIndex,
        type_expr: Node.Index,
    };

    pub const ForeignType = struct {
        header: DeclHeader,
        name: TokenIndex,
        params: []const TokenIndex,
    };

    pub const SchemaDecl = struct {
        header: DeclHeader,
        name: TokenIndex,
        params: []const TokenIndex,
        body: Node.Index,
    };

    pub const SchemaField = struct {
        header: DeclHeader,
        name: TokenIndex,
        operand: Node.Index,
        modifiers: []const Node.Index,
    };

    pub const SchemaTagged = struct {
        discriminator: Node.Index,
        variants: []const Node.Index,
    };

    pub const SchemaVariant = struct {
        name: TokenIndex,
        payload: ?Node.Index,
        rename: ?Node.Index,
    };

    pub const Constructor = struct {
        name: TokenIndex,
        args: []const Node.Index,
    };

    /// `k.compare : k, k -> Order` (static-dispatch-spike.md §2.1).
    pub const WhereConstraint = struct {
        /// The constrained type variable.
        variable: TokenIndex,
        /// The `dot_lower` naming the method, abutting `variable`.
        method: TokenIndex,
        type_expr: Node.Index,
    };

    pub const TypeCon = struct {
        name: TokenIndex,
        args: []const Node.Index,
    };

    pub const TypeFn = struct {
        arrow: TokenIndex,
        params: []const Node.Index,
        result: Node.Index,
    };

    pub const TypeRecordExt = struct {
        brace: TokenIndex,
        base: TokenIndex,
        fields: []const Node.Index,
    };

    pub const RecordUpdate = struct {
        brace: TokenIndex,
        base: Node.Index,
        fields: []const Node.Index,
    };

    pub const Apply = struct {
        function: Node.Index,
        args: []const Node.Index,
    };

    pub const Binop = struct {
        op_token: TokenIndex,
        lhs: Node.Index,
        rhs: Node.Index,
    };

    pub const Lambda = struct {
        head: TokenIndex,
        params: []const Node.Index,
        body: Node.Index,
    };

    pub const If = struct {
        if_token: TokenIndex,
        cond: Node.Index,
        then_expr: Node.Index,
        /// Null for an `if_then`, an `if` without `else` (language.md
        /// §12.10).
        else_expr: ?Node.Index,
    };

    pub const Let = struct {
        let_token: TokenIndex,
        bindings: []const Node.Index,
        body: Node.Index,
    };

    pub const LetDef = struct {
        name: TokenIndex,
        params: []const Node.Index,
        body: Node.Index,
    };

    pub const LetPattern = struct {
        pattern: Node.Index,
        value: Node.Index,
    };

    pub const Case = struct {
        case_token: TokenIndex,
        scrutinee: Node.Index,
        branches: []const Node.Index,
    };

    pub const Branch = struct {
        pattern: Node.Index,
        body: Node.Index,
    };

    pub const String = struct {
        start_token: TokenIndex,
        parts: []const Node.Index,
    };

    pub const MultilineString = struct {
        first_line: TokenIndex,
        last_line: TokenIndex,
    };

    pub const PatCtor = struct {
        name: TokenIndex,
        args: []const Node.Index,
    };

    pub const PatRecord = struct {
        brace: TokenIndex,
        fields: []const TokenIndex,
    };

    pub const PatAs = struct {
        pattern: Node.Index,
        name: TokenIndex,
    };

    pub const Markup = struct {
        /// The opening `<`.
        open: TokenIndex,
        name: ?TokenIndex,
        attrs: []const Node.Index,
        children: []const Node.Index,
        open_end: ?TokenIndex,
        close: ?TokenIndex,

        /// `<div />`: the opening tag ended with `/>`.
        pub fn selfClosing(m: @This(), tags: []const Token.Tag) bool {
            const end = m.open_end orelse return false;
            return tags[end] == .markup_self_close;
        }
    };

    pub const MarkupAttr = struct {
        /// The `markup_attr`, or the escape's `str_start`.
        name: TokenIndex,
        /// The escape's name as a `string` node; null for a `markup_attr`.
        name_string: ?Node.Index,
        value: ?Node.Index,
        /// The `{` of a braced value.
        brace: ?TokenIndex,
    };

    pub const VocabDecl = struct {
        header: DeclHeader,
        /// The contextual word: `element`, `attribute`, `event` or `markup`.
        word: TokenIndex,
        /// The name's `string` node, or null for `vocab_markup`.
        name_string: ?Node.Index,
        /// The name token: the string's `str_start`, or the primitive's name.
        name: TokenIndex,
        facts_start: TokenIndex,
        facts_end: TokenIndex,
        type_expr: ?Node.Index,
    };

    pub const ErrorNode = struct {
        token: TokenIndex,
        code: @import("diagnostic").Code,
        /// Index into `errors`, or null when the error was not reported.
        error_index: ?u32,
    };
};

pub fn deinit(tree: *Ast, gpa: Allocator) void {
    tree.nodes.deinit(gpa);
    gpa.free(tree.extra);
    gpa.free(tree.errors);
    tree.* = undefined;
}

/// A tree with only a root, for an artifact slot that has not been parsed.
pub const empty: Ast = .{
    .nodes = .empty,
    .extra = &.{},
    .errors = &.{},
    .module_doc = .empty,
};

// ---- Raw access -------------------------------------------------------------

pub inline fn nodeTag(tree: *const Ast, node: Node.Index) Node.Tag {
    return tree.nodes.items(.tag)[node.int()];
}

pub inline fn nodeMainToken(tree: *const Ast, node: Node.Index) TokenIndex {
    return tree.nodes.items(.main_token)[node.int()];
}

pub inline fn nodeData(tree: *const Ast, node: Node.Index) Node.Data {
    return tree.nodes.items(.data)[node.int()];
}

/// The elements of a range, viewed as `T` (`Node.Index` or `TokenIndex`).
pub fn extraSlice(tree: *const Ast, range: SubRange, comptime T: type) []const T {
    comptime std.debug.assert(@sizeOf(T) == 4);
    return @ptrCast(tree.extra[@backingInt(range.start)..@backingInt(range.end)]);
}

/// Read a record out of `extra` starting at `index`, field by field. Nested
/// structs (`DeclHeader` inside a `Definition`) are flattened in order.
pub fn extraData(tree: *const Ast, index: ExtraIndex, comptime T: type) T {
    var i: usize = @backingInt(index);
    return readExtra(tree.extra, &i, T);
}

fn readExtra(extra: []const u32, i: *usize, comptime T: type) T {
    var result: T = undefined;
    inline for (@typeInfo(T).@"struct".field_names, @typeInfo(T).@"struct".field_types) |field_name, field_type| {
        @field(result, field_name) = switch (@typeInfo(field_type)) {
            .@"struct" => readExtra(extra, i, field_type),
            .@"enum" => blk: {
                const v: field_type = @fromBackingInt(@intCast(extra[i.*]));
                i.* += 1;
                break :blk v;
            },
            .int => blk: {
                const v: field_type = extra[i.*];
                i.* += 1;
                break :blk v;
            },
            else => @compileError("unexpected extra field type: " ++ @typeName(field_type)),
        };
    }
    return result;
}

/// Number of `u32` words `T` occupies in `extra`.
pub fn extraLen(comptime T: type) u32 {
    var n: u32 = 0;
    inline for (@typeInfo(T).@"struct".field_types) |field_type| {
        n += switch (@typeInfo(field_type)) {
            .@"struct" => extraLen(field_type),
            else => 1,
        };
    }
    return n;
}

fn rangeOf(data: Node.Data) SubRange {
    return .{ .start = @fromBackingInt(@intCast(data.lhs)), .end = @fromBackingInt(@intCast(data.rhs)) };
}

fn rangeAt(tree: *const Ast, index: u32) SubRange {
    return tree.extraData(@fromBackingInt(@intCast(index)), SubRange);
}

// ---- Views ------------------------------------------------------------------

/// The top-level items in source order.
pub fn rootItems(tree: *const Ast) []const Node.Index {
    return tree.extraSlice(rangeOf(tree.nodeData(.root)), Node.Index);
}

/// The element list of any tag whose `lhs..rhs` is a `SubRange` of node
/// indices: `constructor`, `type_con`, `type_tuple`, `type_record`,
/// `string`, `tuple`, `list`, `record`, `apply`, `pat_ctor`, `pat_tuple`,
/// `pat_list`, `schema_operand`, `schema_record`.
pub fn children(tree: *const Ast, node: Node.Index) []const Node.Index {
    switch (tree.nodeTag(node)) {
        .root, .constructor, .type_con, .type_tuple, .type_record, .string, .tuple, .list, .record, .apply, .pat_ctor, .pat_tuple, .pat_list, .schema_operand, .schema_record => {},
        else => unreachable, // not a range node; use the tag's view
    }
    return tree.extraSlice(rangeOf(tree.nodeData(node)), Node.Index);
}

/// The `equatable` marker token in front of a `type_var`, or null
/// (checker.md Appendix B). Stored in `lhs` rather than as a separate node
/// so the marker costs nothing on the overwhelmingly common unmarked
/// variable, and so the formatter still has the TOKEN to print — comments
/// attach to tokens, and a bool would lose the one in `-- why\nequatable a`.
pub fn typeVarMarker(tree: *const Ast, node: Node.Index) ?TokenIndex {
    std.debug.assert(tree.nodeTag(node) == .type_var);
    const o: OptionalTokenIndex = @fromBackingInt(@intCast(tree.nodeData(node).lhs));
    return o.unwrap();
}

/// The constraints of a declaration header's `where` clause, in source
/// order; empty when there is none.
pub fn whereConstraints(tree: *const Ast, header: DeclHeader) []const Node.Index {
    return tree.extraSlice(header.whereRange(), Node.Index);
}

pub fn fullWhereConstraint(tree: *const Ast, node: Node.Index) full.WhereConstraint {
    std.debug.assert(tree.nodeTag(node) == .where_constraint);
    const variable = tree.nodeMainToken(node);
    return .{
        .variable = variable,
        .method = variable + 1,
        .type_expr = @fromBackingInt(@intCast(tree.nodeData(node).lhs)),
    };
}

/// The visibility and doc range of any declaration tag.
pub fn declHeader(tree: *const Ast, node: Node.Index) DeclHeader {
    std.debug.assert(tree.nodeTag(node).isDecl());
    return tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), DeclHeader);
}

pub fn fullImport(tree: *const Ast, node: Node.Index) full.Import {
    std.debug.assert(tree.nodeTag(node) == .import);
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), Import);
    return .{
        .import_token = tree.nodeMainToken(node),
        .path = d.path.unwrap(),
        .type_expr = d.type_expr.unwrap(),
        .name = d.name.unwrap(),
        .alias = d.alias.unwrap(),
        .exposing_token = d.exposing_token.unwrap(),
        .exposed = tree.extraSlice(.{ .start = d.exposed_start, .end = d.exposed_end }, Node.Index),
    };
}

pub fn fullAnnotation(tree: *const Ast, node: Node.Index) full.Annotation {
    std.debug.assert(tree.nodeTag(node) == .annotation);
    const data = tree.nodeData(node);
    return .{
        .header = tree.extraData(@fromBackingInt(@intCast(data.lhs)), DeclHeader),
        .name = tree.nodeMainToken(node),
        .type_expr = @fromBackingInt(@intCast(data.rhs)),
    };
}

pub fn fullDefinition(tree: *const Ast, node: Node.Index) full.Definition {
    std.debug.assert(tree.nodeTag(node) == .definition);
    const data = tree.nodeData(node);
    const d = tree.extraData(@fromBackingInt(@intCast(data.lhs)), Definition);
    return .{
        .header = d.header,
        .name = tree.nodeMainToken(node),
        .params = tree.extraSlice(.{ .start = d.params_start, .end = d.params_end }, Node.Index),
        .body = @fromBackingInt(@intCast(data.rhs)),
    };
}

pub fn fullTypeAlias(tree: *const Ast, node: Node.Index) full.TypeAlias {
    std.debug.assert(tree.nodeTag(node) == .type_alias);
    const data = tree.nodeData(node);
    const d = tree.extraData(@fromBackingInt(@intCast(data.lhs)), TypeAlias);
    return .{
        .header = d.header,
        .name = tree.nodeMainToken(node),
        .params = tree.extraSlice(.{ .start = d.params_start, .end = d.params_end }, TokenIndex),
        .body = @fromBackingInt(@intCast(data.rhs)),
    };
}

pub fn fullTypeDecl(tree: *const Ast, node: Node.Index) full.TypeDecl {
    std.debug.assert(tree.nodeTag(node) == .type_decl);
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), TypeDecl);
    return .{
        .header = d.header,
        .name = tree.nodeMainToken(node),
        .params = tree.extraSlice(.{ .start = d.params_start, .end = d.params_end }, TokenIndex),
        .ctors = tree.extraSlice(.{ .start = d.ctors_start, .end = d.ctors_end }, Node.Index),
    };
}

pub fn fullForeignValue(tree: *const Ast, node: Node.Index) full.ForeignValue {
    std.debug.assert(tree.nodeTag(node) == .foreign_value);
    const data = tree.nodeData(node);
    return .{
        .header = tree.extraData(@fromBackingInt(@intCast(data.lhs)), DeclHeader),
        .name = tree.nodeMainToken(node),
        .type_expr = @fromBackingInt(@intCast(data.rhs)),
    };
}

pub fn fullForeignType(tree: *const Ast, node: Node.Index) full.ForeignType {
    std.debug.assert(tree.nodeTag(node) == .foreign_type);
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), ForeignType);
    return .{
        .header = d.header,
        .name = tree.nodeMainToken(node),
        .params = tree.extraSlice(.{ .start = d.params_start, .end = d.params_end }, TokenIndex),
    };
}

pub fn fullSchemaDecl(tree: *const Ast, node: Node.Index) full.SchemaDecl {
    std.debug.assert(tree.nodeTag(node) == .schema_decl);
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), SchemaDecl);
    return .{
        .header = d.header,
        .name = tree.nodeMainToken(node),
        .params = tree.extraSlice(.{ .start = d.params_start, .end = d.params_end }, TokenIndex),
        .body = d.body,
    };
}

pub fn fullSchemaField(tree: *const Ast, node: Node.Index) full.SchemaField {
    std.debug.assert(tree.nodeTag(node) == .schema_field or tree.nodeTag(node) == .schema_value);
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), SchemaField);
    return .{
        .header = d.header,
        .name = tree.nodeMainToken(node),
        .operand = d.operand,
        .modifiers = tree.extraSlice(.{ .start = d.modifiers_start, .end = d.modifiers_end }, Node.Index),
    };
}

pub fn fullSchemaTagged(tree: *const Ast, node: Node.Index) full.SchemaTagged {
    std.debug.assert(tree.nodeTag(node) == .schema_tagged);
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), SchemaTagged);
    return .{
        .discriminator = d.discriminator,
        .variants = tree.extraSlice(.{ .start = d.variants_start, .end = d.variants_end }, Node.Index),
    };
}

pub fn fullSchemaVariant(tree: *const Ast, node: Node.Index) full.SchemaVariant {
    std.debug.assert(tree.nodeTag(node) == .schema_variant);
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), SchemaVariant);
    return .{
        .name = tree.nodeMainToken(node),
        .payload = d.payload.unwrap(),
        .rename = d.rename.unwrap(),
    };
}

pub fn fullConstructor(tree: *const Ast, node: Node.Index) full.Constructor {
    std.debug.assert(tree.nodeTag(node) == .constructor);
    return .{ .name = tree.nodeMainToken(node), .args = tree.children(node) };
}

pub fn fullTypeCon(tree: *const Ast, node: Node.Index) full.TypeCon {
    std.debug.assert(tree.nodeTag(node) == .type_con);
    return .{ .name = tree.nodeMainToken(node), .args = tree.children(node) };
}

pub fn fullTypeFn(tree: *const Ast, node: Node.Index) full.TypeFn {
    std.debug.assert(tree.nodeTag(node) == .type_fn);
    const data = tree.nodeData(node);
    return .{
        .arrow = tree.nodeMainToken(node),
        .params = tree.extraSlice(tree.rangeAt(data.lhs), Node.Index),
        .result = @fromBackingInt(@intCast(data.rhs)),
    };
}

pub fn fullTypeRecordExt(tree: *const Ast, node: Node.Index) full.TypeRecordExt {
    std.debug.assert(tree.nodeTag(node) == .type_record_ext);
    const data = tree.nodeData(node);
    return .{
        .brace = tree.nodeMainToken(node),
        .base = data.lhs,
        .fields = tree.extraSlice(tree.rangeAt(data.rhs), Node.Index),
    };
}

pub fn fullRecordUpdate(tree: *const Ast, node: Node.Index) full.RecordUpdate {
    std.debug.assert(tree.nodeTag(node) == .record_update);
    const data = tree.nodeData(node);
    return .{
        .brace = tree.nodeMainToken(node),
        .base = @fromBackingInt(@intCast(data.lhs)),
        .fields = tree.extraSlice(tree.rangeAt(data.rhs), Node.Index),
    };
}

pub fn fullApply(tree: *const Ast, node: Node.Index) full.Apply {
    std.debug.assert(tree.nodeTag(node) == .apply);
    const all = tree.children(node);
    return .{ .function = all[0], .args = all[1..] };
}

pub fn fullBinop(tree: *const Ast, node: Node.Index) full.Binop {
    std.debug.assert(tree.nodeTag(node).isBinop());
    const data = tree.nodeData(node);
    return .{ .op_token = tree.nodeMainToken(node), .lhs = @fromBackingInt(@intCast(data.lhs)), .rhs = @fromBackingInt(@intCast(data.rhs)) };
}

pub fn fullLambda(tree: *const Ast, node: Node.Index) full.Lambda {
    std.debug.assert(tree.nodeTag(node) == .lambda);
    const data = tree.nodeData(node);
    return .{
        .head = tree.nodeMainToken(node),
        .params = tree.extraSlice(tree.rangeAt(data.lhs), Node.Index),
        .body = @fromBackingInt(@intCast(data.rhs)),
    };
}

/// An `if` or an `if_then` (language.md §12.10), whose `else_expr` is
/// null.
pub fn fullIf(tree: *const Ast, node: Node.Index) full.If {
    const data = tree.nodeData(node);
    if (tree.nodeTag(node) == .if_then) return .{
        .if_token = tree.nodeMainToken(node),
        .cond = @fromBackingInt(@intCast(data.lhs)),
        .then_expr = @fromBackingInt(@intCast(data.rhs)),
        .else_expr = null,
    };
    std.debug.assert(tree.nodeTag(node) == .@"if");
    const d = tree.extraData(@fromBackingInt(@intCast(data.rhs)), If);
    return .{
        .if_token = tree.nodeMainToken(node),
        .cond = @fromBackingInt(@intCast(data.lhs)),
        .then_expr = d.then_expr,
        .else_expr = d.else_expr,
    };
}

/// A `let` or a `block`: `let_token` is the `let`, or a block's first
/// token; `bindings` are its items before the value.
pub fn fullLet(tree: *const Ast, node: Node.Index) full.Let {
    std.debug.assert(tree.nodeTag(node) == .let or tree.nodeTag(node) == .block);
    const data = tree.nodeData(node);
    return .{
        .let_token = tree.nodeMainToken(node),
        .bindings = tree.extraSlice(tree.rangeAt(data.lhs), Node.Index),
        .body = @fromBackingInt(@intCast(data.rhs)),
    };
}

pub fn fullLetDef(tree: *const Ast, node: Node.Index) full.LetDef {
    std.debug.assert(tree.nodeTag(node) == .let_def);
    const data = tree.nodeData(node);
    return .{
        .name = tree.nodeMainToken(node),
        .params = tree.extraSlice(tree.rangeAt(data.lhs), Node.Index),
        .body = @fromBackingInt(@intCast(data.rhs)),
    };
}

/// Both binding forms that pair a `LetPattern` with a right-hand side:
/// `p = e` (`let_pattern`) and `p <- f a` (`let_bind`, §6.7).
pub fn fullLetPattern(tree: *const Ast, node: Node.Index) full.LetPattern {
    std.debug.assert(tree.nodeTag(node) == .let_pattern or tree.nodeTag(node) == .let_bind);
    const data = tree.nodeData(node);
    return .{ .pattern = @fromBackingInt(@intCast(data.lhs)), .value = @fromBackingInt(@intCast(data.rhs)) };
}

pub fn fullCase(tree: *const Ast, node: Node.Index) full.Case {
    std.debug.assert(tree.nodeTag(node) == .case);
    const data = tree.nodeData(node);
    return .{
        .case_token = tree.nodeMainToken(node),
        .scrutinee = @fromBackingInt(@intCast(data.lhs)),
        .branches = tree.extraSlice(tree.rangeAt(data.rhs), Node.Index),
    };
}

pub fn fullBranch(tree: *const Ast, node: Node.Index) full.Branch {
    std.debug.assert(tree.nodeTag(node) == .branch);
    const data = tree.nodeData(node);
    return .{ .pattern = @fromBackingInt(@intCast(data.lhs)), .body = @fromBackingInt(@intCast(data.rhs)) };
}

pub fn fullString(tree: *const Ast, node: Node.Index) full.String {
    std.debug.assert(tree.nodeTag(node) == .string);
    return .{ .start_token = tree.nodeMainToken(node), .parts = tree.children(node) };
}

pub fn fullMultilineString(tree: *const Ast, node: Node.Index) full.MultilineString {
    std.debug.assert(tree.nodeTag(node) == .multiline_string);
    return .{ .first_line = tree.nodeMainToken(node), .last_line = tree.nodeData(node).lhs };
}

pub fn fullPatCtor(tree: *const Ast, node: Node.Index) full.PatCtor {
    std.debug.assert(tree.nodeTag(node) == .pat_ctor);
    return .{ .name = tree.nodeMainToken(node), .args = tree.children(node) };
}

pub fn fullPatRecord(tree: *const Ast, node: Node.Index) full.PatRecord {
    std.debug.assert(tree.nodeTag(node) == .pat_record);
    return .{ .brace = tree.nodeMainToken(node), .fields = tree.extraSlice(rangeOf(tree.nodeData(node)), TokenIndex) };
}

pub fn fullPatAs(tree: *const Ast, node: Node.Index) full.PatAs {
    std.debug.assert(tree.nodeTag(node) == .pat_as);
    const data = tree.nodeData(node);
    return .{ .pattern = @fromBackingInt(@intCast(data.lhs)), .name = data.rhs };
}

pub fn fullMarkup(tree: *const Ast, node: Node.Index) full.Markup {
    std.debug.assert(tree.nodeTag(node).isMarkup());
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), Markup);
    return .{
        .open = tree.nodeMainToken(node),
        .name = d.name.unwrap(),
        .attrs = tree.extraSlice(.{ .start = d.attrs_start, .end = d.attrs_end }, Node.Index),
        .children = tree.extraSlice(.{ .start = d.children_start, .end = d.children_end }, Node.Index),
        .open_end = d.open_end.unwrap(),
        .close = d.close.unwrap(),
    };
}

/// A `markup_attr` or a `markup_attr_escape`.
pub fn fullMarkupAttr(tree: *const Ast, node: Node.Index) full.MarkupAttr {
    const data = tree.nodeData(node);
    if (tree.nodeTag(node) == .markup_attr_escape) {
        const d = tree.extraData(@fromBackingInt(@intCast(data.lhs)), MarkupAttrEscape);
        return .{
            .name = tree.nodeMainToken(node),
            .name_string = d.name,
            .value = d.value.unwrap(),
            .brace = d.brace.unwrap(),
        };
    }
    std.debug.assert(tree.nodeTag(node) == .markup_attr);
    const value: Node.OptionalIndex = @fromBackingInt(@intCast(data.lhs));
    return .{
        .name = tree.nodeMainToken(node),
        .name_string = null,
        .value = value.unwrap(),
        .brace = if (data.rhs == 0) null else data.rhs,
    };
}

pub fn fullVocab(tree: *const Ast, node: Node.Index) full.VocabDecl {
    std.debug.assert(tree.nodeTag(node).isVocab());
    const d = tree.extraData(@fromBackingInt(@intCast(tree.nodeData(node).lhs)), VocabDecl);
    const name = tree.nodeMainToken(node);
    return .{
        .header = d.header,
        .word = name - 1,
        .name_string = d.name.unwrap(),
        .name = name,
        .facts_start = d.facts_start,
        .facts_end = d.facts_end,
        .type_expr = d.type_expr.unwrap(),
    };
}

pub fn fullError(tree: *const Ast, node: Node.Index) full.ErrorNode {
    std.debug.assert(tree.nodeTag(node).isError());
    const data = tree.nodeData(node);
    return .{
        .token = tree.nodeMainToken(node),
        .code = @fromBackingInt(@intCast(data.lhs)),
        .error_index = if (data.rhs == std.math.maxInt(u32)) null else data.rhs,
    };
}

/// The single child of the one-operand tags: `type_paren`, `type_sync`, `record_type_field`,
/// `interp`, `negate`, `paren`, `field`, `field_access`, `tuple_index`,
/// `question`, `let_annotation`, `pat_paren`, and schema wrappers/modifiers, and
/// the markup `{…}` forms.
pub fn operand(tree: *const Ast, node: Node.Index) Node.Index {
    switch (tree.nodeTag(node)) {
        .type_paren, .type_sync, .type_own, .record_type_field, .interp, .negate, .spread, .paren, .field, .field_access, .tuple_index, .question, .let_annotation, .stmt, .pat_paren, .pat_spread, .schema_paren, .schema_as, .schema_via, .markup_spread, .markup_hole => {},
        else => unreachable, // not a one-operand node
    }
    return @fromBackingInt(@intCast(tree.nodeData(node).lhs));
}

// ---------------------------------------------------------------------------
// Tests. The parser's tests exercise every view against real trees; here
// only the extra-record machinery is checked in isolation.
// ---------------------------------------------------------------------------

const testing = std.testing;

test "extraData flattens nested headers and extraLen agrees" {
    try testing.expectEqual(@as(u32, 9), extraLen(DeclHeader));
    try testing.expectEqual(@as(u32, 11), extraLen(Definition));
    try testing.expectEqual(@as(u32, 13), extraLen(TypeDecl));
    try testing.expectEqual(@as(u32, 7), extraLen(Import));

    const none_token = std.math.maxInt(u32);
    const words = [_]u32{ 7, none_token, 3, none_token, 6, 2, 5, 0, 0, 10, 12 };
    var tree: Ast = empty;
    tree.extra = &words;
    const d = tree.extraData(@fromBackingInt(@intCast(0)), Definition);
    try testing.expectEqual(@as(?TokenIndex, 7), d.header.pub_token.unwrap());
    try testing.expectEqual(@as(?TokenIndex, null), d.header.opaque_token.unwrap());
    try testing.expectEqual(@as(?TokenIndex, 3), d.header.equatable_token.unwrap());
    try testing.expectEqual(@as(?TokenIndex, null), d.header.crossing_token.unwrap());
    try testing.expectEqual(@as(?TokenIndex, 6), d.header.own_type_token.unwrap());
    try testing.expectEqual(@as(u32, 2), d.header.doc_start);
    try testing.expectEqual(@as(u32, 5), d.header.doc_end);
    try testing.expectEqual(@as(u32, 10), @backingInt(d.params_start));
    try testing.expectEqual(@as(u32, 12), @backingInt(d.params_end));
}

test "every operator token maps to a binop tag and back" {
    inline for (@typeInfo(Token.Tag).@"enum".field_values) |field_value| {
        const token: Token.Tag = @fromBackingInt(@intCast(field_value));
        const mapped = Node.Tag.fromOperator(token);
        try testing.expectEqual(token.isOperator(), mapped != null);
        if (mapped) |tag| try testing.expect(tag.isBinop());
    }
}
