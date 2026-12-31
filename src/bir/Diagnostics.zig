//! Lowering diagnostics as `Lower` records them (docs/design/language.md
//! §5.3, §6.2, §6.6, §7, §10), the third twin of `lex/Diagnostics.zig` and
//! `parse/Diagnostics.zig`.
//!
//! An item is a code and two byte ranges: the offending name (`start..end`)
//! and, for the "already declared / already bound / already imported"
//! codes, the earlier occurrence (`other_start..other_end`) so the message
//! can point at both. Lowering formats nothing while it runs; `message`
//! renders the prose later from `(item, source bytes, line table)`, which
//! keeps the lowering loop free of text work and lets a cached file's
//! errors be re-reported without lowering again.
//!
//! Register: Elm's — what I found, why it is a problem, what to write
//! instead. The excerpt with the caret is the renderer's job.

const std = @import("std");
const diagnostic = @import("diagnostic");
const prelude = @import("prelude.zig");

/// One lowering error. `[start, end)` is the name or token reported;
/// `[other_start, other_end)` is the earlier declaration, binding or
/// import for the duplicate/shadowing codes, and empty otherwise.
pub const Item = struct {
    code: diagnostic.Code,
    start: u32,
    end: u32,
    other_start: u32 = 0,
    other_end: u32 = 0,
    /// `let_forward_reference` only: how the reference reaches the binding
    /// that is not ready. The four readings need four messages, and the
    /// ranges cannot tell them apart: `direct` names the later binding
    /// itself, `self` is a value written in terms of itself, and `through`
    /// names a `let` function of the same block whose body reads it —
    /// `self_through` when what it reads is the binding being defined
    /// — which is not "further down" but here.
    forward: Forward = .direct,
    /// `where_variable_unbound` only: which of the two triggers of
    /// static-dispatch-spike.md §10.6 fired. False is (a), the constraint's
    /// own variable; true is (b), the closure rule — a variable that occurs
    /// only INSIDE a constraint's type. The prose differs because the
    /// mistake does, and the fix for (b) is not "delete the clause".
    inside_constraint: bool = false,
    /// `annotation_without_definition` only: the item after the
    /// annotation is a `←`, which needs its own fix.
    before_bind: bool = false,
    /// Markup's lowering codes (language.md §11.17): which of a code's
    /// readings fired. The second range is the tag's name.
    markup: Markup = .none,
    /// `keyed_false_on_show` and `missing_keyed`: the text inside the braces
    /// of the `Show`'s `when`, of its body's hole and of its `fallback`,
    /// each empty when it is not written in braces — what the message
    /// writes the `case` that says the same thing from.
    when_start: u32 = 0,
    when_end: u32 = 0,
    body_start: u32 = 0,
    body_end: u32 = 0,
    fallback_start: u32 = 0,
    fallback_end: u32 = 0,

    pub fn hasOther(item: Item) bool {
        return item.other_end > item.other_start;
    }

    pub const Forward = enum(u8) { direct, self, through, self_through };

    pub const Markup = enum(u8) {
        none,
        /// `duplicate_attribute`: `children` written as an attribute and
        /// between the tags too.
        children_twice,
        /// `missing_form_attribute`: which one.
        missing_each,
        missing_when,
        missing_keyed,
        /// `invalid_keyed`: `keyed={False}` on `Show`.
        keyed_false_on_show,
        /// `unknown_module_alias`: the module of a component's tag.
        component,
        /// `invalid_attribute_name`: what the quoted name holds.
        name_empty,
        name_space,
        name_quote,
        name_equals,
        name_slash,
        name_gt,
        name_control,
        /// `misplaced_sync`: what the word marks (transparent-effects-proposal.md
        /// §15.2) — a type that is not a function type written out, or a
        /// function the declaration hands back rather than receives; or a
        /// `sync` in a package that may not write `foreign` (amended
        /// 2026-10-02).
        sync_not_function,
        sync_handed_back,
        sync_outside_platform,
        /// `misplaced_ownership_word` (ownership-checker.md §24.4): why the
        /// word was refused.
        own_outside_platform,
        own_nested,
        own_not_function,
        own_result_word,
        own_parameter_word,
        own_impossible,
        own_not_entry_record,
        /// v2's words (ownership-v2.md §2.13.6): a callback word on a
        /// function not marked `sync`; a cell word on the wrong parameter;
        /// a word whose companion is missing; two words that cannot both
        /// hold; a type word, or `failure`, where it cannot stand.
        own_needs_sync,
        own_position,
        own_companion,
        own_conflict,
        own_type_word,
        own_failure,
        /// The result selectors and stored callbacks (ownership-v2.md §2.13.6): a callback whose answer
        /// is `stored` without the words that say where, or with one that
        /// contradicts it; a result selector without its parameters' words.
        own_stored_callback,
        own_selector,
        /// The checker's `position` (`ownership-kernel.md` §6 rule 10): not on one
        /// parameter of a value beside a container that the words read.
        own_position_word,
        /// The checker's `shallow` (`ownership-kernel.md` §12): not on one
        /// parameter that is a value read by the words.
        own_shallow_word,
        /// The checker's `hollow` (`ownership-kernel.md` §12 item 8): not on a
        /// result that is `fresh`.
        own_hollow_word,
        /// The checker's `iterates` (`ownership-kernel.md` §6 rule 10): not on
        /// one function parameter after the first parameter.
        own_iterates_word,
        /// The checker's `cellborrow` (`ownership-kernel.md` §13 item 14): not on
        /// a `pure` function parameter 1 beside a `cellread` parameter 0.
        own_cellborrow_word,
        /// `invalid_ownership_summary_size` (ownership-v2.md §4.4): why.
        attr_unknown,
        attr_module_late,
        attr_twice,
        attr_smaller,
        attr_overflow,
        attr_not_decimal,
        attr_no_owner,
        attr_not_value,
    };
};

/// Write the Elm-style prose for `item`. No trailing newline.
pub fn message(item: Item, source: []const u8, line_starts: []const u32, w: *std.Io.Writer) std.Io.Writer.Error!void {
    const text = source[item.start..item.end];
    const other_line = diagnostic.lineOf(line_starts, item.other_start);
    // The second range as TEXT: the annotated type a `where` clause is
    // about (§10.6). Empty for every other code.
    const other = source[item.other_start..item.other_end];
    switch (item.code) {
        .duplicate_import => try w.print(
            \\The module `{s}` is imported twice; the first import is on line {d}.
            \\
            \\A module is imported once per file. Merge the two imports into one, keeping the
            \\alias and the `exposing` list you want.
        , .{ text, other_line }),
        .duplicate_import_alias => try w.print(
            \\The alias `{s}` is already used by the import on line {d}.
            \\
            \\Two imports cannot share an alias, because `{s}.name` would be ambiguous. Give one
            \\of them a different name with `as`.
        , .{ text, other_line, text }),
        .duplicate_exposed_name => try w.print(
            \\`{s}` is already exposed by the import on line {d}.
            \\
            \\A name can be exposed once per file, or `{s}` would be ambiguous. Remove one of
            \\the two, or qualify the name where it is used instead.
        , .{ text, other_line, text }),
        .self_import => try w.print(
            \\This module imports itself: it is `{s}`.
            \\
            \\A module's own declarations are already in scope, so remove the import.
        , .{text}),
        .duplicate_declaration => try w.print(
            \\`{s}` is declared twice in this module; the first declaration is on line {d}.
            \\
            \\Each top-level name is declared once. Rename one of them, or delete the one you
            \\do not need.
        , .{ text, other_line }),
        .duplicate_type => try w.print(
            \\The type `{s}` is declared twice in this module; the first is on line {d}.
            \\
            \\Custom types and type aliases share one namespace, so each type name is declared
            \\once. Rename one of them.
        , .{ text, other_line }),
        .duplicate_constructor => try w.print(
            \\The constructor `{s}` is declared twice in this module; the first is on line {d}.
            \\
            \\All constructors of a module share one namespace, whatever type they belong to,
            \\so `{s}` in an expression would be ambiguous. Rename one of them.
        , .{ text, other_line, text }),
        .shadows_import => try w.print(
            \\`{s}` is declared here, but it is also exposed by the import on line {d}.
            \\
            \\A declaration cannot reuse a name from an `exposing` list. Either rename the
            \\declaration, or drop `{s}` from the import and qualify it where it is used.
        , .{ text, other_line, text }),
        .duplicate_field => try w.print(
            \\The field `{s}` appears twice in this record.
            \\
            \\Each field of a record is set once. Remove one of the two.
        , .{text}),
        // `pure (…)`, the mark that also refuses an impure function
        // (transparent-effects-proposal.md §15.1, amended 2026-12-29).
        .misplaced_sync => if (std.mem.eql(u8, text, "pure")) switch (item.markup) {
            .sync_outside_platform => try w.writeAll(
                \\Only core and a platform package may write `pure` in front of a function type.
                \\
                \\`pure` marks a function that must neither suspend nor be impure, so that
                \\nothing can run while the declaration holds what it hands the function. It is
                \\legal in the core package and in a package whose manifest says
                \\`"platform": true`. Remove the `pure`; the signature means the same without it.
            ),
            .sync_handed_back => try w.writeAll(
                \\This `pure` marks a function the declaration hands back, not one it receives.
                \\
                \\`pure` is a demand on a function the declaration is GIVEN: a parameter, or
                \\something inside one. Remove the `pure`.
            ),
            else => try w.writeAll(
                \\`pure` marks a function type, and this is not one written out.
                \\
                \\Write the function type itself inside the parentheses, as in
                \\`pure (a → a)`: the mark belongs to that one arrow. An alias of a function
                \\type is not enough, because the mark must be where the arrow is.
            ),
        } else if (item.markup == .sync_outside_platform) try w.writeAll(
            \\Only a platform package may write `sync`.
            \\
            \\`sync` marks a function that a platform calls synchronously, so that it must
            \\never suspend. It is legal in the core package and in a package whose manifest
            \\says `"platform": true`. A function of yours gets the same guarantee by being
            \\handed to a platform function that marks its parameter `sync`. Remove the
            \\`sync`; the signature means the same without it.
        ) else if (item.markup == .sync_handed_back) try w.writeAll(
            \\This `sync` marks a function the platform hands back to beni, not one it receives.
            \\
            \\`sync` says that the platform calls a function synchronously, so the function
            \\must never suspend. That is a promise about a function the platform is GIVEN:
            \\a parameter of the declaration, or something inside one. A function it returns,
            \\or passes to a callback of its own, is the platform's, and its declared rung
            \\already says what calling it may do. Remove the `sync`.
        ) else try w.writeAll(
            \\`sync` marks a function type, and this is not one written out.
            \\
            \\Write the function type itself inside the parentheses, as in
            \\`sync (String → msg)`: the mark belongs to that one arrow. An alias of a
            \\function type is not enough, because the mark must be where the arrow is.
        ),
        .misplaced_ownership_word => switch (item.markup) {
            .own_outside_platform => try w.print(
                \\Only core and a platform package may write the ownership word `{s}`.
                \\
                \\Ownership words say what a function does with the lists it is handed — read
                \\them, keep them, return them, write them — for code the checker cannot see
                \\into: a `foreign`, or a function written over `Js`. Everywhere else the checker
                \\reads that from the function's body, so a word here could only repeat it or
                \\contradict it. Remove the word; the signature means the same without it.
            , .{text}),
            .own_nested => try w.print(
                \\The ownership word `{s}` is inside a type.
                \\
                \\A word describes a whole parameter or the whole result, so it stands in front
                \\of a parameter of the signature's arrow or in front of its result:
                \\`join : borrowed List String, String → String`. Move it there, or remove it.
            , .{text}),
            .own_not_entry_record => try w.writeAll(
                \\The entry word describes a program's callback record, and this is not a
                \\valid record type written out.
                \\
                \\Write the record in the parameter's signature. Its fields may be init,
                \\update, settle, view, subscriptions, onUrlRequest and onUrlChange.
                \\An alias of a record and an unknown callback field cannot declare an entry row.
            ),
            .own_not_function => try w.print(
                \\`{s}` describes a function parameter, and this parameter's type is not a
                \\function written out.
                \\
                \\`once`, `many` and `owned` say how often a function parameter is called and
                \\what it is handed. Write the function type in the signature, as in
                \\`once (⊤ → a)`, or use a word for a value: `borrowed`, `aliased`, `returned`,
                \\`escaped`, `consumed` or `unused`.
            , .{text}),
            .own_result_word => try w.print(
                \\`{s}` describes a result, and this is a parameter.
                \\
                \\`fresh`, `exclusive` and `unknown` say what a call returns, so they stand in
                \\front of the type after the last `→`. A parameter takes `unused`, `borrowed`,
                \\`aliased`, `returned`, `escaped` or `consumed`.
            , .{text}),
            .own_parameter_word => try w.print(
                \\`{s}` describes a parameter, and this is the result.
                \\
                \\A result takes `fresh` (with `exclusive`), `escaped` or `unknown`. To say that
                \\the result is one of the parameters, write `returned` in front of that
                \\parameter.
            , .{text}),
            .own_needs_sync => try w.print(
                \\`{s}` describes a callback that runs between a read and a write of a cell,
                \\and this function type is not marked `sync`.
                \\
                \\No other fiber may run while the callback holds the cell's contents. Mark the
                \\function type itself: `cellupdate stored sync (a → a)`.
            , .{text}),
            .own_position => try w.print(
                \\`{s}` stands in front of the wrong parameter.
                \\
                \\A cell operation names its cell first: `cellread`, `cellwrite` and
                \\`cellcomplete` go in front of the first parameter. What the operation stores,
                \\or the callback it runs, comes second: `cellstored`, `cellupdate` and
                \\`cellmodify` go in front of the second parameter.
            , .{text}),
            .own_companion => try w.print(
                \\`{s}` needs another word beside it, and that word is missing.
                \\
                \\These words name the roles of several parameters together: `cellnew` needs a
                \\`consumed` first parameter, `cellempty` an `unused` or `escaped` one, `lent` and
                \\`lentoptional` a `cellread` one; `cellwrite` needs a second parameter that is
                \\`cellstored`, `cellupdate` or `cellmodify`, and `cellcomplete` one that is
                \\`cellstored`; `cellstored` is `consumed` and follows `cellwrite` or
                \\`cellcomplete`; `builderdone` needs a `written returned` first parameter and a
                \\second, its length, at most `borrowed`; `concatenated` a `written` first
                \\parameter and exactly one more; a `taken` result or function parameter a
                \\container before it that is not `unused`. Write the missing word, or remove this
                \\one.
            , .{text}),
            .own_conflict => try w.print(
                \\The ownership word `{s}` cannot hold together with another word written here.
                \\
                \\A result is one of `fresh`, `escaped`, `unknown`, `taken`, `lent`,
                \\`lentoptional`, `cellnew`, `cellempty`, `builderdone`, `concatenated`,
                \\`elementof`, `copyof` and `prepended`. A parameter does one thing to a cell:
                \\`cellread`, `cellwrite` or `cellcomplete`.
                \\`cellupdate` and `cellmodify` say already that the callback is called once and
                \\is handed the contents owned, so they stand without `once`, `many`, `taken`,
                \\`owned` and each other.
            , .{text}),
            .own_type_word => try w.print(
                \\`{s}` cannot stand in front of this declaration.
                \\
                \\`sequence` stands before the `foreign type` of a type with one parameter:
                \\`sequence foreign type Builder a`. `cell` stands before an opaque type, or a
                \\`foreign type`, with one parameter: `pub opaque cell type Ref a = Ref Js.Value`.
                \\`sender` stands before an alias of a function of one argument that returns
                \\`⊤`: `pub sender type alias Send msg = msg → ⊤`. `keyed` stands before the
                \\`foreign type` of a type with two parameters, a key and a value:
                \\`pub equatable keyed foreign type Dict k v`.
            , .{text}),
            .own_stored_callback => try w.print(
                \\`{s}` describes a callback whose answer is stored, and a word it needs is
                \\missing or another word contradicts it.
                \\
                \\`stored` in front of a function parameter stores what the callback returns.
                \\Without a cell word the answer goes back where the element it was handed came
                \\from: the callback is `once taken stored` and the first parameter is `written
                \\returned`, as in `focus : written returned List a, borrowed Int, once taken
                \\stored (a → a) → List a`. With a cell word the answer goes back into the cell,
                \\and the cell word needs `stored`: `cellupdate stored sync (a → a)` stores the
                \\whole answer, `cellmodify stored sync (a → b × a)` its second part. The
                \\callback is one function written out, not a `List` of them, and it is not
                \\also `many`, `returned`, `aliased`, `escaped` or `unused`. One callback puts
                \\its answer back, into the first parameter alone: a second such callback, or a
                \\second `written returned` parameter beside it, is refused.
            , .{text}),
            .own_selector => try w.print(
                \\`{s}` needs words on the parameters, and one is missing or contradicts it.
                \\
                \\`elementof` says that the result is an element of the first parameter, read
                \\in place, so the first parameter is read and is not `unused`, `escaped` or
                \\`consumed`: `at : borrowed List a, borrowed Int → elementof a`. `copyof` says
                \\that the result is a fresh copy of the first parameter's storage, so the first
                \\parameter is `borrowed`: `copy : borrowed List a → copyof List a`. `prepended`
                \\says that the result is the first parameter put in front of the second, so
                \\there are exactly two parameters: `cons : stored a, returned List a →
                \\prepended List a`.
            , .{text}),
            .own_shallow_word => try w.print(
                \\`{s}` says that the operation reads a parameter's storage and none of
                \\the values it holds, and it cannot stand here.
                \\
                \\It stands in front of a parameter, a value and not a function, that the
                \\words read (`borrowed`, or `written`), once in front of it: `size :
                \\borrowed shallow Dict k v → Int`.
            , .{text}),
            .own_hollow_word => try w.print(
                \\`{s}` says that the result holds no value of a type variable, and it cannot
                \\stand here.
                \\
                \\It stands in front of the result, once, beside `fresh`: `empty : ⊤ → fresh
                \\exclusive hollow Dict k v`.
            , .{text}),
            .own_iterates_word => try w.print(
                \\`{s}` says that a function is handed what the first parameter holds and
                \\nothing else, and it cannot stand here.
                \\
                \\It stands in front of a function parameter after the first parameter, which
                \\is a value and not a function, once in front of it: `each : escaped Value,
                \\many iterates (Value → ⊤) → ⊤`.
            , .{text}),
            .own_cellborrow_word => try w.print(
                \\`{s}` says that a function is lent what the cell in the first parameter
                \\holds, and it cannot stand here.
                \\
                \\It stands in front of the second parameter, a `pure` function, once, beside
                \\a `cellread` first parameter: `with : cellread Ref a, cellborrow pure (a → b)
                \\→ b`.
            , .{text}),
            .own_position_word => try w.print(
                \\`{s}` says that a parameter names one position of the first parameter, and
                \\it cannot stand here.
                \\
                \\It stands in front of one parameter after the first, a value and not a
                \\function, once in a signature. The first parameter is a list that the words
                \\read: the result is `elementof` it, as in `at : borrowed List a, borrowed
                \\position Int → elementof a`, or it is `written returned`, as in `set : written
                \\returned List a, borrowed position Int, stored a → List a`.
            , .{text}),
            .own_failure => try w.writeAll(
                \\`failure` marks the failure constructor of a type with two constructors, and it
                \\cannot stand here.
                \\
                \\The type has exactly two constructors, each with one argument, and `failure`
                \\stands before one of them: `type Result e a = Ok a | failure Err e`.
            ),
            else => try w.print(
                \\The ownership word `{s}` cannot hold together with another word written here.
                \\
                \\A position takes each word once; `unused` and `borrowed` stand alone; a value
                \\is `aliased` or `returned`, not both; a function is called `once` or `many`,
                \\and `owned` needs one of them; a result is one of `fresh`, `escaped` and
                \\`unknown`, and `exclusive` needs `fresh`; a function is never `consumed`.
            , .{text}),
        },
        .invalid_ownership_summary_size => switch (item.markup) {
            .attr_unknown => try w.writeAll(
                \\This attribute is not one beni knows.
                \\
                \\The one attribute is `@ownership_summary_size`: it raises how much
                \\the ownership checker may build for one declaration, or for every
                \\declaration of the module when it starts with `module`.
            ),
            .attr_module_late => try w.writeAll(
                \\A module's `@ownership_summary_size(module, …)` stands at the start of
                \\the file, before the first import or declaration.
                \\
                \\Comments and blank lines may come before it. Move the line up, or
                \\remove `module` to raise the declaration that follows it instead.
            ),
            .attr_twice => try w.writeAll(
                \\This is a second `@ownership_summary_size` for one owner.
                \\
                \\A module takes one, and so does a declaration. Keep the larger value
                \\and remove the other line.
            ),
            .attr_smaller => try w.writeAll(
                \\This `@ownership_summary_size` is below the allowance it would raise.
                \\
                \\The value raises an allowance; it never lowers one. A declaration's is at
                \\least its module's, and a module's at least the default, 65536.
            ),
            .attr_overflow => try w.writeAll(
                \\This `@ownership_summary_size` is larger than the checker can count.
                \\
                \\The largest value is 4294967294. A declaration that needs more than that
                \\is too large to check: split it into smaller declarations.
            ),
            .attr_not_decimal => try w.writeAll(
                \\The value of `@ownership_summary_size` is a decimal integer.
                \\
                \\Write the digits alone, with no sign, separator or other base:
                \\`@ownership_summary_size(131072)`.
            ),
            .attr_no_owner => try w.writeAll(
                \\This `@ownership_summary_size` has no declaration to raise.
                \\
                \\The line stands directly before a top-level value's annotation, or its
                \\definition when it has none. Comments may come between them; another
                \\attribute or declaration may not.
            ),
            .attr_not_value => try w.writeAll(
                \\`@ownership_summary_size` raises a top-level value, and this
                \\declaration is not one.
                \\
                \\A type, an alias, a `foreign` value or a schema has no ownership summary
                \\of its own. Put the line before the function that needs it, or raise the
                \\whole module with `@ownership_summary_size(module, …)`.
            ),
            else => unreachable,
        },
        .foreign_outside_platform => try w.writeAll(
            \\This `foreign` declaration is outside a platform package.
            \\
            \\`foreign` declares a value or type implemented in JavaScript. It is legal in the
            \\core package and in a package whose manifest says `"platform": true`
            \\(`docs/design/boundary.md` §2), and nowhere else. Write the definition in beni,
            \\or move it into a platform package of your own.
        ),
        .equatable_outside_core => try w.writeAll(
            \\The `equatable` marker is core's alone.
            \\
            \\It says that a type may be compared with `==`, and only the core package
            \\states that by hand; your own annotations get the mark by inference. Delete
            \\it — `a` on its own means the same thing here.
        ),
        .equatable_not_first_occurrence => try w.writeAll(
            \\This type variable is already marked `equatable`.
            \\
            \\The prefix marks the VARIABLE, at its first occurrence, not the argument it
            \\stands in front of: `eq : equatable a, a → Bool` is a function of two
            \\arguments whose type is one marked `a`. Write the marker once.
        ),
        // language.md §12.4: an unqualified `modBy`, `remainderBy` or
        // `logBase`.
        .name_removed => try prelude.writeRemoved(w, prelude.removedName(text) orelse unreachable),
        .unbound_variable => try w.print(
            \\I cannot find a `{s}` variable.
            \\
            \\It is not a local binding, a top-level value of this module, a name from an
            \\`exposing` list, or a prelude value. Check the spelling, or add it to an import.
        , .{text}),
        .unbound_constructor => {
            try w.print(
                \\I cannot find a `{s}` constructor.
                \\
                \\It is not declared by a `type` in this module, listed in an `exposing` list, or
                \\part of the prelude. Check the spelling, or expose it from an import.
            , .{text});
            try writeTopHint(w, text);
        },
        .unbound_type => {
            try w.print(
                \\I cannot find a `{s}` type.
                \\
                \\It is not declared in this module, listed in an `exposing` list, or part of the
                \\prelude. Check the spelling, or expose it from an import.
            , .{text});
            try writeTopHint(w, text);
        },
        .unknown_module_alias => if (item.markup == .component) {
            // A component's tag (language.md §11.8): `Card` and `Ui.Card`
            // name a module, `Card.header` a module then a value.
            const dot = std.mem.lastIndexOfScalar(u8, text, '.');
            const member = if (dot) |d| d + 1 < text.len and std.ascii.isLower(text[d + 1]) else false;
            const module = if (member) text[0..dot.?] else text;
            try w.print(
                \\I cannot find a module named `{s}` for the component `<{s}>`.
                \\
                \\A capitalised tag is a component: `<TodoItem …/>` calls the `view` of the module
                \\imported as `TodoItem`, and `<Card.header …/>` the value `header` of the module
                \\imported as `Card`. Import the module under that name, as in
                \\`import Ui.TodoItem as TodoItem`.
            , .{ module, text });
        } else {
            const dot = std.mem.lastIndexOfScalar(u8, text, '.') orelse text.len;
            try w.print(
                \\I cannot find a module named `{s}` for `{s}`.
                \\
                \\A qualified name starts with an import's alias (`import Json.Decode as D` makes
                \\`D`, and `import Json.Decode` alone makes `Json.Decode`) or with one of the
                \\prelude modules: Basics, List, Maybe, Result, String, Char, Debug, Int, Float,
                \\Record.
            , .{ text[0..dot], text });
        },
        .annotation_without_definition => if (item.before_bind) try w.print(
            \\This type annotation for `{s}` is not followed by a definition of `{s}`.
            \\
            \\The next binding is a `←`, and a bind is not a definition: it takes no
            \\annotation, because the type it would name belongs to the callee. Remove the
            \\annotation, or write `{s} = …` instead of `{s} ← …`.
        , .{ text, text, text, text }) else try w.print(
            \\This type annotation for `{s}` is not followed by a definition of `{s}`.
            \\
            \\An annotation must be immediately followed by the definition it describes
            \\(blank lines and comments in between are fine):
            \\
            \\    {s} : …
            \\    {s} =
            \\        …
        , .{ text, text, text, text }),
        .bind_rhs_forward_reference => try w.print(
            \\`{s}` is bound after this `←`, so the call cannot see it.
            \\
            \\`x ← f a` passes everything after it to `f a` as a callback, which means
            \\the bindings below the `←` do not exist yet where the call is made. Move the
            \\binding of `{s}` above the `←`.
        , .{ text, text }),
        .let_forward_reference => switch (item.forward) {
            .direct => try w.print(
                \\`{s}` is bound further down this block, on line {d}.
                \\
                \\A block evaluates its value bindings in the order they are written, so `{s}` has no
                \\value yet where it is used here. Move the binding of `{s}` above this one. A block's
                \\FUNCTION is different — it is hoisted, so it can be used before it is written.
            , .{ text, other_line, text, text }),
            .self => try w.print(
                \\`{s}` is defined in terms of itself.
                \\
                \\A block evaluates its value bindings in the order they are written, so `{s}` has no
                \\value yet inside its own right-hand side. Only a FUNCTION can be recursive: give
                \\`{s}` a parameter, or compute it from a different binding.
            , .{ text, text, text }),
            .self_through => try w.print(
                \\`{s}` is defined in terms of itself, through `{s}`: naming `{s}` here may call
                \\`{s}`, and `{s}` reads `{s}`.
                \\
                \\A block evaluates its value bindings in the order they are written, so `{s}` has no
                \\value yet inside its own right-hand side. Only a FUNCTION can be recursive: give
                \\`{s}` a parameter, or compute it without `{s}`.
            , .{ other, text, text, text, text, other, other, other, text }),
            .through => try w.print(
                \\Naming `{s}` here reads `{s}`, which is bound further down this block, on line {d}.
                \\
                \\A block evaluates its value bindings in the order they are written, so this binding
                \\runs before `{s}` has a value — and naming `{s}` may call it, which reads `{s}`.
                \\Move the binding of `{s}` above this one.
            , .{ text, other, other_line, other, text, other, other }),
        },
        .question_in_lambda => try w.writeAll(
            \\This `?` is inside a lambda.
            \\
            \\`?` returns early from the nearest enclosing definition that has parameters, and
            \\a lambda in between would have to return instead. Move the `?` out of the lambda,
            \\or turn the lambda into a named function in a block.
        ),
        .question_outside_function => try w.writeAll(
            \\This `?` is not inside a function.
            \\
            \\`?` returns early from the nearest enclosing definition that has parameters, and
            \\there is none here: a constant has nothing to return from. Use `case` on the
            \\value, or give the definition a parameter.
        ),
        .shadowing => {
            if (item.hasOther()) {
                try w.print("The name `{s}` is already bound on line {d}.", .{ text, other_line });
            } else {
                try w.print("The name `{s}` is already bound: it is a prelude value.", .{text});
            }
            try w.writeAll(
                \\
                \\
                \\Shadowing is not allowed: a binding cannot reuse a name that is in scope, whether
                \\from an enclosing binding, a top-level declaration, an `exposing` list or the
                \\prelude. Rename one of them.
            );
        },
        .duplicate_pattern_variable => try w.print(
            \\The pattern variable `{s}` is bound twice in this pattern.
            \\
            \\Each variable can appear once in a pattern. Rename the second `{s}`, or use `_` if
            \\you do not need it.
        , .{ text, text }),
        .duplicate_type_parameter => try w.print(
            \\The type parameter `{s}` is declared twice.
            \\
            \\Each type parameter is declared once. Remove the duplicate.
        , .{text}),
        .too_many_type_parameters => try w.print(
            \\This type has more than 65 535 type parameters, the most a type may declare.
            \\`{s}` is the first one past that.
            \\
            \\A type's number of parameters is a 16-bit count in the interface other modules
            \\read it through, so it cannot be recorded exactly. Group the parameters into
            \\records or into types of their own.
        , .{text}),
        .unbound_type_variable => try w.print(
            \\The type variable `{s}` is not a parameter of this type.
            \\
            \\Every type variable used in a `type` or `type alias` body must be declared as a
            \\parameter: `type alias Wrapper {s} = …`.
        , .{ text, text }),
        // The two well-formedness rules of a `where` clause
        // (static-dispatch-spike.md §2.4, §10.6, §10.7). Both are decided
        // in lowering, so both are lowering diagnostics.
        .where_variable_unbound => if (item.inside_constraint) {
            try w.print(
                \\`{s}` appears in a constraint but not in the type.
                \\
                \\This constraint mentions `{s}`, but `{s}` is not a variable of
                \\
                \\    {s}
                \\
                \\A constraint may only mention variables the annotation quantifies, because
                \\those are the ones a caller gets to choose.
                \\
                \\Hint: give the declaration a parameter or a result that mentions `{s}`.
            , .{ text, text, text, other, text });
        } else {
            try w.print(
                \\`{s}` is not a type variable of this annotation.
                \\
                \\A `where` clause constrains a variable of the type above it, and `{s}` does not
                \\appear in
                \\
                \\    {s}
            , .{ text, text, other });
        },
        .duplicate_where_constraint => try w.print(
            \\`{s}` is constrained twice; the first constraint is on line {d}.
            \\
            \\One variable carries one constraint per method name. Merge the two, or constrain
            \\a different method.
        , .{ text, other_line }),
        .duplicate_schema_modifier => try w.print(
            \\This field already has the `{s}` modifier on line {d}.
            \\
            \\Each field applies `as`, `via`, `optional` and `nullable` at most once.
            \\Compose conversions explicitly when two transformations are needed.
        , .{ text, other_line }),
        // Markup (language.md §11.17, frontend.md §9.7). The second range
        // is the tag's name, except for `duplicate_attribute`'s ordinary
        // reading, where it is the first occurrence.
        .duplicate_attribute => if (item.markup == .children_twice) {
            try w.print(
                \\`<{s}>` is given `children` twice: as an attribute here, and between its tags.
                \\
                \\What is written between the tags IS the `children` field, so the second would
                \\silently win. Keep one of the two.
            , .{other});
        } else {
            try w.print("The attribute `{s}` is written twice; the first is on line {d}.", .{ text, other_line });
            // Spelled differently: an element's names are one to HTML,
            // which folds their case.
            if (!std.mem.eql(u8, std.mem.trim(u8, text, "\""), std.mem.trim(u8, other, "\""))) try w.print(
                \\ HTML reads an
                \\element's attribute names without regard to case, so `{s}` and `{s}` are one
                \\name.
            , .{ other, text });
            try w.writeAll(
                \\
                \\
                \\Each attribute is written once, or the second would silently win. Remove one of
                \\the two.
            );
        },
        .spread_on_element => try w.print(
            \\`<{s}>` cannot take a spread: a spread `{{…record}}` is the first attribute of a
            \\component, whose record it extends.
            \\
            \\A spread of attributes onto an element is not supported yet. Write the attributes
            \\it would set one by one.
        , .{other}),
        .spread_not_first => try w.print(
            \\This spread is not the first attribute of `<{s}>`.
            \\
            \\A component's spread is the record its other attributes update, so it comes first
            \\and there is one: `<{s} {{…defaults}} title="x" />`. Move it to the front.
        , .{ other, other }),
        .invalid_form_children => try w.print(
            \\`<{s}>` takes exactly one child: a hole holding the function that renders {s}.
            \\
            \\    {s}
        , .{
            other,
            if (std.mem.eql(u8, other, "For")) @as([]const u8, "each item") else "the value",
            if (std.mem.eql(u8, other, "For"))
                @as([]const u8, "<For each={items} keyed={.id}>{λitem → <li>{item.label}</li>}</For>")
            else
                "<Show when={model.user} keyed>{λuser → <UserEditor user={user} />}</Show>",
        }),
        .unknown_form_attribute => {
            const is_for = std.mem.eql(u8, other, "For");
            const names: []const []const u8 = if (is_for) &.{ "each", "keyed", "fallback" } else &.{ "when", "keyed", "fallback" };
            try w.print("`{s}` is not an attribute of `<{s}>`, which takes `{s}`, `{s}` and `{s}`.", .{ text, other, names[0], names[1], names[2] });
            if (nearest(text, names)) |near| try w.print("\n\nHint: did you mean `{s}`?", .{near});
        },
        .missing_form_attribute => switch (item.markup) {
            .missing_each => try w.writeAll(
                \\This `<For>` has no `each`: the list it renders.
                \\
                \\    <For each={items} keyed={.id}>{λitem → <li>{item.label}</li>}</For>
            ),
            .missing_when => try w.writeAll(
                \\This `<Show>` has no `when`: the `Maybe` whose value it shows.
                \\
                \\    <Show when={model.user} keyed>{λuser → <UserEditor user={user} />}</Show>
            ),
            else => {
                try w.writeAll(
                    \\This `<Show>` has no `keyed`, so it would not say when to rebuild what it shows.
                    \\
                    \\A `<Show>` remounts its body when its value changes: `keyed` for a new value by
                    \\identity, `keyed={.id}` for a new key. To patch the body in place instead, write
                    \\the `case` it would be:
                    \\
                    \\
                );
                try writeShowCase(w, source, item);
            },
        },
        .invalid_keyed => if (item.markup == .keyed_false_on_show) {
            try w.writeAll(
                \\`keyed={False}` would make a `<Show>` that never remounts, which is a `case`.
                \\
                \\Write `keyed`, or `keyed={.id}` for a key, or the `case` itself:
                \\
                \\
            );
            try writeShowCase(w, source, item);
        } else {
            try w.print(
                \\`{s}` is not a keying mode of `<{s}>`.
                \\
                \\`keyed` takes a key function, `keyed={{.id}}`, or a mode: bare `keyed` or
                \\`keyed={{True}}` keeps a row by its item's identity (a `<For>` allows that over a
                \\`String`, `Int`, `Float`, `Char`, `Bool` or `Order` only), and `keyed={{False}}`
                \\(on `<For>`) by its position.
            , .{ text, other });
        },
        .invalid_attribute_name => {
            try w.print("`{s}` cannot be an attribute's name: it {s}.", .{ text, switch (item.markup) {
                .name_empty => "is empty",
                .name_space => "holds whitespace",
                .name_quote => "holds a quote",
                .name_equals => "holds `=`",
                .name_slash => "holds `/`",
                .name_gt => "holds `>`",
                else => "holds a control character",
            } });
            try w.writeAll(
                \\
                \\
                \\A page ends an attribute's name at whitespace, a quote, `=`, `/` or `>`, and
                \\what follows begins another attribute, which the vocabulary never sees:
                \\`"x onclick"` would write an event handler. A quoted name may hold any other
                \\character but a control character.
            );
        },
        .vocabulary_outside_platform => try w.writeAll(
            \\This vocabulary declaration is outside a platform package.
            \\
            \\`pub element`, `pub attribute`, `pub event` and `pub markup` declare the markup a
            \\platform offers (`docs/design/language.md` §11.14). Like `foreign`, they are legal
            \\in a package whose manifest says `"platform": true`, and nowhere else.
        ),
        // Only the codes above are lowering errors; anything else means a
        // caller reused this record for another phase's code.
        else => try w.writeAll(diagnostic.title(item.code)),
    }
}

/// The name of `names` nearest `text` by edit distance, if any is within
/// half its length, or two edits: the "did you mean" of a form's attribute.
/// The `case` a `Show` would be, four spaces in, from the program's own
/// `when`, body and `fallback` (`Item.when_start` and the rest): `Just`
/// with the body's parameter and what it returns, `Nothing` with the
/// fallback, or an empty fragment when there is none. An example stands in
/// when the `when` or the body is not one the message can take apart.
/// An unbound `T` is the one name a reader may have meant as `⊤`, the unit
/// type and value (language.md §12.10, *`T`, the lookalike*): one more
/// sentence, never a different reading.
fn writeTopHint(w: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
    if (!std.mem.eql(u8, text, "T")) return;
    try w.writeAll(
        \\
        \\
        \\Did you mean `⊤` (U+22A4 DOWN TACK), the unit type and its value?
    );
}

fn writeShowCase(w: *std.Io.Writer, source: []const u8, item: Item) std.Io.Writer.Error!void {
    const blank = " \t\r\n";
    const when = std.mem.trim(u8, source[item.when_start..item.when_end], blank);
    const body = std.mem.trim(u8, source[item.body_start..item.body_end], blank);
    const fallback = std.mem.trim(u8, source[item.fallback_start..item.fallback_end], blank);
    if (when.len == 0 or body.len == 0 or std.mem.indexOfScalar(u8, when, '\n') != null) return w.writeAll(
        \\    case model.user of
        \\        Just user →
        \\            <UserEditor user={user} />
        \\
        \\        Nothing →
        \\            <p>Pick a user</p>
    );
    try w.print("    case {s} of\n", .{when});
    // A lambda's head is `λ` (two bytes) or the old `\` (language.md §12.1).
    const head: usize = if (std.mem.startsWith(u8, body, "λ")) "λ".len else if (body[0] == '\\') 1 else 0;
    // Its arrow is `→` or the old `->` (language.md §12.7), whichever
    // comes first.
    const arrow: ?struct { at: usize, len: usize } = if (head == 0) null else blk: {
        const ascii = std.mem.indexOf(u8, body, "->");
        const symbol = std.mem.indexOf(u8, body, "→");
        if (symbol) |s| if (ascii == null or s < ascii.?) break :blk .{ .at = s, .len = "→".len };
        if (ascii) |a| break :blk .{ .at = a, .len = 2 };
        break :blk null;
    };
    if (arrow) |found| {
        try w.print("        Just {s} →\n", .{std.mem.trim(u8, body[head..found.at], blank)});
        try writeBlock(w, source, std.mem.trim(u8, body[found.at + found.len ..], blank), "            ");
    } else if (std.mem.indexOfAny(u8, body, blank) == null) {
        try w.print("        Just value →\n            {s} value", .{body});
    } else if (std.mem.indexOfScalar(u8, body, '\n') == null) {
        try w.print("        Just value →\n            ({s}) value", .{body});
    } else {
        try w.writeAll("        Just value →\n");
        try writeBlock(w, source, body, "            ");
    }
    try w.writeAll("\n\n        Nothing →\n");
    if (fallback.len == 0) return w.writeAll("            <></>");
    try writeBlock(w, source, fallback, "            ");
}

/// `text`, a slice of `source`, with each line after `indent`: its first
/// line where it starts, the rest kept where they stand relative to it.
fn writeBlock(w: *std.Io.Writer, source: []const u8, text: []const u8, indent: []const u8) std.Io.Writer.Error!void {
    const start = @intFromPtr(text.ptr) - @intFromPtr(source.ptr);
    const line_start = if (std.mem.lastIndexOfScalar(u8, source[0..start], '\n')) |n| n + 1 else 0;
    const first_column: usize = diagnostic.codePoints(source[line_start..start]);
    var base = first_column;
    var lines = std.mem.splitScalar(u8, text, '\n');
    _ = lines.next();
    while (lines.next()) |line| {
        const content = std.mem.trimEnd(u8, line, " \t\r");
        if (content.len == 0) continue;
        base = @min(base, content.len - std.mem.trimStart(u8, content, " ").len);
    }
    lines.reset();
    var first = true;
    while (lines.next()) |line| {
        const content = std.mem.trimEnd(u8, line, " \t\r");
        if (first) {
            try w.writeAll(indent);
            try w.splatByteAll(' ', first_column - base);
            try w.writeAll(content);
            first = false;
            continue;
        }
        try w.writeByte('\n');
        if (content.len == 0) continue;
        try w.writeAll(indent);
        try w.writeAll(content[@min(base, content.len)..]);
    }
}

fn nearest(text: []const u8, names: []const []const u8) ?[]const u8 {
    var best: ?[]const u8 = null;
    var best_distance: usize = std.math.maxInt(usize);
    for (names) |n| {
        const d = editDistance(text, n);
        if (d < best_distance) {
            best = n;
            best_distance = d;
        }
    }
    if (best_distance == 0 or best_distance > @max(text.len / 2, 2)) return null;
    return best;
}

/// Levenshtein distance for short names; a name longer than 32 bytes is
/// never near.
fn editDistance(a: []const u8, b: []const u8) usize {
    if (a.len > 32 or b.len > 32) return std.math.maxInt(usize) / 4;
    var prev: [33]usize = undefined;
    var cur: [33]usize = undefined;
    for (0..b.len + 1) |j| prev[j] = j;
    for (a, 0..) |ca, i| {
        cur[0] = i + 1;
        for (b, 0..) |cb, j| {
            const cost: usize = if (ca == cb) 0 else 1;
            cur[j + 1] = @min(@min(prev[j + 1] + 1, cur[j] + 1), prev[j] + cost);
        }
        @memcpy(prev[0 .. b.len + 1], cur[0 .. b.len + 1]);
    }
    return prev[b.len];
}

// ---------------------------------------------------------------------------
// Tests: `Lower.zig` pins codes and positions; here the prose of each
// payload shape is checked once from a hand-built item.
// ---------------------------------------------------------------------------

const testing = std.testing;

fn expectMessage(expected: []const u8, item: Item, source: []const u8) !void {
    var out: std.Io.Writer.Allocating = .init(testing.allocator);
    defer out.deinit();
    var starts: std.ArrayList(u32) = .empty;
    defer starts.deinit(testing.allocator);
    try starts.append(testing.allocator, 0);
    for (source, 0..) |c, i| if (c == '\n') try starts.append(testing.allocator, @intCast(i + 1));
    try message(item, source, starts.items, &out.writer);
    try testing.expectEqualStrings(expected, out.written());
}

test "message: a name with an earlier occurrence quotes its line" {
    try expectMessage(
        "`x` is declared twice in this module; the first declaration is on line 1.\n\nEach top-level name is declared once. Rename one of them, or delete the one you\ndo not need.",
        .{ .code = .duplicate_declaration, .start = 6, .end = 7, .other_start = 0, .other_end = 1 },
        "x = 1\nx = 2\n",
    );
    try expectMessage(
        "The name `k` is already bound on line 1.\n\nShadowing is not allowed: a binding cannot reuse a name that is in scope, whether\nfrom an enclosing binding, a top-level declaration, an `exposing` list or the\nprelude. Rename one of them.",
        .{ .code = .shadowing, .start = 8, .end = 9, .other_start = 2, .other_end = 3 },
        "f k = λk → k\n",
    );
}

test "message: duplicate exposed name points at the earlier import" {
    try expectMessage(
        "`empty` is already exposed by the import on line 1.\n\nA name can be exposed once per file, or `empty` would be ambiguous. Remove one of\nthe two, or qualify the name where it is used instead.",
        .{ .code = .duplicate_exposed_name, .start = 50, .end = 55, .other_start = 22, .other_end = 27 },
        "import Dict exposing (empty)\nimport Set exposing (empty)\n",
    );
}

test "message: unknown module alias splits the alias from the name" {
    try expectMessage(
        "I cannot find a module named `Dict` for `Dict.empty`.\n\nA qualified name starts with an import's alias (`import Json.Decode as D` makes\n`D`, and `import Json.Decode` alone makes `Json.Decode`) or with one of the\nprelude modules: Basics, List, Maybe, Result, String, Char, Debug, Int, Float,\nRecord.",
        .{ .code = .unknown_module_alias, .start = 4, .end = 14 },
        "x = Dict.empty\n",
    );
}

test "message: the payload-free codes" {
    try expectMessage(
        "This `?` is inside a lambda.\n\n`?` returns early from the nearest enclosing definition that has parameters, and\na lambda in between would have to return instead. Move the `?` out of the lambda,\nor turn the lambda into a named function in a block.",
        .{ .code = .question_in_lambda, .start = 0, .end = 1 },
        "?",
    );
    try expectMessage(
        "This `foreign` declaration is outside a platform package.\n\n`foreign` declares a value or type implemented in JavaScript. It is legal in the\ncore package and in a package whose manifest says `\"platform\": true`\n(`docs/design/boundary.md` §2), and nowhere else. Write the definition in beni,\nor move it into a platform package of your own.",
        .{ .code = .foreign_outside_platform, .start = 0, .end = 7 },
        "foreign",
    );
    try expectMessage(
        "The `equatable` marker is core's alone.\n\nIt says that a type may be compared with `==`, and only the core package\nstates that by hand; your own annotations get the mark by inference. Delete\nit — `a` on its own means the same thing here.",
        .{ .code = .equatable_outside_core, .start = 0, .end = 9 },
        "equatable",
    );
    try expectMessage(
        "This type variable is already marked `equatable`.\n\nThe prefix marks the VARIABLE, at its first occurrence, not the argument it\nstands in front of: `eq : equatable a, a → Bool` is a function of two\narguments whose type is one marked `a`. Write the marker once.",
        .{ .code = .equatable_not_first_occurrence, .start = 0, .end = 9 },
        "equatable",
    );
}
