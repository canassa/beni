//! The texts of markup's checker diagnostics (checker-v2.md §25.9,
//! `language.md` §11.17), each through the one emit path (§15.1). An
//! element or attribute name has no instruction of its own, so each message
//! is attributed to its markup root's instruction and underlines the token
//! it is about.

const std = @import("std");
const Bir = @import("../bir/Bir.zig");
const InternPool = @import("../InternPool.zig");
const diagnostic = @import("diagnostic");
const Render = @import("Render.zig");
const Report = @import("Report.zig");
const TypeStore = @import("TypeStore.zig");
const Diagnostics = @import("Diagnostics.zig");
const Tree = @import("constrain/Tree.zig");
const CategoryFile = @import("Category.zig");

const Category = CategoryFile.Category;
const FormAttribute = CategoryFile.FormAttribute;
const Var = TypeStore.Var;
const Symbol = InternPool.Symbol;
const Error = Report.Error;

/// The sentences of a `type_mismatch` met in markup (§25.3–§25.4): the
/// attribute, event or form it was looking at is named.
pub fn categoryLines(scratch: std.mem.Allocator, interner: *const InternPool.Global, category: Category) Diagnostics.Reporter.Lines {
    const name: []const u8 = switch (category.tag) {
        .markup_attribute, .markup_list_attribute, .markup_handler => interner.slice(@fromBackingInt(@intCast(category.index))),
        .markup_form => switch (std.enums.fromInt(FormAttribute, category.index) orelse .each) {
            .each => "each",
            .when => "when",
            .fallback => "fallback",
            .keyed => "keyed",
        },
        else => "",
    };
    return switch (category.tag) {
        .markup_attribute => .{
            .intro = std.fmt.allocPrint(scratch, "The `{s}` attribute is given a value of the wrong type:", .{name}) catch "This attribute is given a value of the wrong type:",
            .found = "The value is:",
            .wanted = std.fmt.allocPrint(scratch, "But `{s}` is declared to take:", .{name}) catch "But the attribute takes:",
        },
        .markup_list_attribute => .{
            .intro = std.fmt.allocPrint(scratch, "The `{s}` attribute takes a `String` or a list, and this value is neither:", .{name}) catch "This attribute takes a `String` or a list:",
            .found = "The value is:",
            .wanted = "But I need:",
        },
        .markup_handler => .{
            .intro = std.fmt.allocPrint(scratch, "The handler given to `{s}` does not fit the event:", .{name}) catch "This handler does not fit its event:",
            .found = "The handler is:",
            .wanted = "But the event needs a message, or a function from its payload to one:",
        },
        .markup_form => .{
            .intro = std.fmt.allocPrint(scratch, "The `{s}` of this markup form is not what it takes:", .{name}) catch "This form's attribute is not what it takes:",
            .found = "It is:",
            .wanted = "But I need:",
        },
        .markup_row => .{
            .intro = if (category.index == 0)
                "The row function of this `<For>` does not take an item, or an item and its position:"
            else
                "The body of this `<Show>` does not take the value it shows:",
            .found = "It is:",
            .wanted = "But I need:",
        },
        .markup_children => .{
            .intro = "The markup between this component's tags is its `children` field, which does not take it:",
            .found = "The markup is:",
            .wanted = "But the component's `children` field is:",
        },
        else => .{
            .intro = "This markup does not produce the same messages as the markup around it:",
            .found = "It is:",
            .wanted = "But the markup around it is:",
        },
    };
}

fn emit(r: *Report, code: diagnostic.Code, severity: diagnostic.Severity, region: Bir.Inst.Index, token: ?u32, out: *std.Io.Writer.Allocating) Error!void {
    const message = try out.toOwnedSlice();
    try r.emit(.{ .code = code, .module = r.module, .region = region, .severity = severity, .token = token, .message = message });
}

fn text(r: *const Report, s: Symbol) []const u8 {
    return r.env.interner.slice(s);
}

fn writeType(r: *Report, w: *std.Io.Writer, v: Var) Error!void {
    var namer: Render.Namer = .init(r.gpa);
    defer namer.deinit();
    Render.writeVar(w, r.texts.cx(), &namer, v, .top) catch return error.OutOfMemory;
}

fn writeSuggestions(w: *std.Io.Writer, names: []const []const u8) Error!void {
    if (names.len == 0) return;
    w.writeAll("\n\nHint: did you mean ") catch return error.OutOfMemory;
    for (names, 0..) |n, i| {
        if (i != 0) w.writeAll(if (i + 1 == names.len) " or " else ", ") catch return error.OutOfMemory;
        w.print("`{s}`", .{n}) catch return error.OutOfMemory;
    }
    w.writeByte('?') catch return error.OutOfMemory;
}

pub fn unknownElement(r: *Report, region: Bir.Inst.Index, token: u32, name: Symbol, near: []const []const u8) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    w.print(
        \\`<{s}>` is not an element of this build's markup vocabulary.
        \\
        \\The elements markup may write are the ones its platform declares with
        \\`pub element`; a custom element is one the platform declares by a pattern.
    , .{text(r, name)}) catch return error.OutOfMemory;
    try writeSuggestions(w, near);
    try emit(r, .unknown_element, .@"error", region, token, &out);
}

pub fn unknownAttribute(r: *Report, region: Bir.Inst.Index, token: u32, name: Symbol, tag: Symbol, near: []const []const u8) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    w.print(
        \\`{s}` is not an attribute or event of `<{s}>` in this build's markup vocabulary.
        \\
        \\An attribute the vocabulary does not declare is written with its name quoted,
        \\`"{s}"={{value}}`, and is then an untyped `String` that is never checked.
    , .{ text(r, name), text(r, tag), text(r, name) }) catch return error.OutOfMemory;
    try writeSuggestions(w, near);
    try emit(r, .unknown_attribute, .@"error", region, token, &out);
}

pub fn voidChildren(r: *Report, region: Bir.Inst.Index, token: u32, tag: Symbol) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    out.writer.print(
        \\`<{s}>` is given children, but its platform declares it `void`: it takes none,
        \\and they would be dropped.
        \\
        \\Write it self-closing, `<{s} />`, and put the children beside it.
    , .{ text(r, tag), text(r, tag) }) catch return error.OutOfMemory;
    try emit(r, .void_element_with_children, .@"error", region, token, &out);
}

pub fn rawAttribute(r: *Report, region: Bir.Inst.Index, token: u32, name: Symbol) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    out.writer.print(
        \\`{s}` writes its value into the page as markup, unescaped.
        \\
        \\Whatever the value holds becomes part of the page, script included, so only
        \\markup this program built itself is safe to give it.
    , .{text(r, name)}) catch return error.OutOfMemory;
    try emit(r, .raw_markup_attribute, .warning, region, token, &out);
}

pub fn eventEscape(r: *Report, region: Bir.Inst.Index, token: u32, name: Symbol, events: []const []const u8) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    w.print(
        \\`"{s}"` writes an event handler as an untyped attribute.
        \\
        \\A page runs the text of an attribute whose name begins with `on` as script, so
        \\a value there could inject one. Handle the event with the typed event
        \\attribute the vocabulary declares, which takes a message:
        \\
        \\    onClick={{Clicked}}
    , .{text(r, name)}) catch return error.OutOfMemory;
    if (events.len != 0) {
        w.writeAll("\n\nHint: this element takes ") catch return error.OutOfMemory;
        for (events, 0..) |e, i| {
            if (i != 0) w.writeAll(", ") catch return error.OutOfMemory;
            w.print("`{s}`", .{e}) catch return error.OutOfMemory;
        }
        w.writeByte('.') catch return error.OutOfMemory;
    }
    try emit(r, .untyped_event_attribute, .@"error", region, token, &out);
}

/// A quoted `srcdoc`: the owner's refusal, with the other script sinks.
pub fn srcdocEscape(r: *Report, region: Bir.Inst.Index, token: u32, name: Symbol) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    out.writer.print(
        \\`"{s}"` writes a whole document into a frame as an untyped attribute.
        \\
        \\A page runs that document, its scripts included, so a value there could inject
        \\one. Write the typed `srcdoc`, with a constant `sandbox` that does not hold
        \\`allow-same-origin`:
        \\
        \\    <iframe sandbox="" srcdoc={{page}} />
        \\
        \\Or load the frame's document from a URL, `src={{url}}`.
    , .{text(r, name)}) catch return error.OutOfMemory;
    try emit(r, .untyped_srcdoc_attribute, .@"error", region, token, &out);
}

/// A typed `srcdoc` without a safe `sandbox` (language.md §11.5): the
/// owner's rule, which keeps the frame's document out of the page's origin.
pub fn srcdocWithoutSandbox(r: *Report, region: Bir.Inst.Index, token: u32, element: Symbol, kind: Tree.MarkupFault.Kind) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    const tag = text(r, element);
    switch (kind) {
        .srcdoc_sandbox_dynamic => w.print(
            \\This `<{s}>` writes `srcdoc`, and its `sandbox` comes from a value, so I
            \\cannot see its tokens.
            \\
            \\If the value holds `allow-same-origin`, the frame runs the document with the
            \\page's origin, and its scripts can read and change this page. Write the
            \\`sandbox` as a constant:
        , .{tag}) catch return error.OutOfMemory,
        .srcdoc_sandbox_same_origin => w.print(
            \\This `<{s}>` writes `srcdoc`, and its `sandbox` holds `allow-same-origin`.
            \\
            \\With that token, the frame runs the document with the page's origin, and its
            \\scripts can read and change this page. Remove the token from the `sandbox`:
        , .{tag}) catch return error.OutOfMemory,
        else => w.print(
            \\This `<{s}>` writes `srcdoc`, but it has no `sandbox`.
            \\
            \\Without a `sandbox`, the frame runs the document with the page's origin, and
            \\its scripts can read and change this page. Write a constant `sandbox`:
        , .{tag}) catch return error.OutOfMemory,
    }
    w.print(
        \\
        \\
        \\    <{s} sandbox="" srcdoc={{page}} />
        \\
        \\`sandbox="allow-scripts"` lets the document run its scripts, in an origin of its
        \\own, where they cannot reach this page.
    , .{tag}) catch return error.OutOfMemory;
    try emit(r, .srcdoc_without_sandbox, .@"error", region, token, &out);
}

/// A quoted or bare attribute value the declared type does not admit
/// (§25.3): decided from the syntax, so the message names both.
pub fn valueForm(r: *Report, region: Bir.Inst.Index, token: u32, name: Symbol, quoted: bool, declared: Var) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    if (quoted) {
        w.print("The `{s}` attribute is given a quoted value, which is a `String`, but it is declared to take:\n\n    ", .{text(r, name)}) catch return error.OutOfMemory;
    } else {
        w.print("The `{s}` attribute is written bare, which means `{{True}}`, but it is declared to take:\n\n    ", .{text(r, name)}) catch return error.OutOfMemory;
    }
    try writeType(r, w, declared);
    w.print("\n\nHint: give it a value of that type in braces, `{s}={{…}}`.", .{text(r, name)}) catch return error.OutOfMemory;
    try emit(r, .type_mismatch, .@"error", region, token, &out);
}

const shapes =
    \\A hole takes a `String`, `Int`, `Float`, `Bool` or `Char`, which it shows as
    \\text; markup, `Html msg`; a `Maybe (Html msg)`; or a `List (Html msg)`.
;

pub fn childNotRenderable(r: *Report, region: Bir.Inst.Index, v: Var) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    w.writeAll("I cannot show this value in markup:\n\n    ") catch return error.OutOfMemory;
    try writeType(r, w, v);
    w.writeAll("\n\n" ++ shapes ++ "\n\nHint: convert it first, `{String.fromX x}`, or build markup from it.") catch return error.OutOfMemory;
    try emit(r, .child_not_renderable, .@"error", region, null, &out);
}

pub fn childUnknown(r: *Report, region: Bir.Inst.Index) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    out.writer.writeAll("I cannot tell what type this hole's value has.\n\n" ++ shapes ++ "\n" ++
        \\How a hole updates is chosen from its type, so the type must be known here.
        \\
        \\Hint: add a type annotation that pins it down.
    ) catch return error.OutOfMemory;
    try emit(r, .child_not_renderable, .@"error", region, null, &out);
}

/// Markup the parser accepted but the generator could not follow to the
/// bottom: the generator counts the expression inside each hole as well as
/// the elements and holes the parser counts. What it did not read is
/// poisoned, so this is the one message.
pub fn tooDeep(r: *Report, region: Bir.Inst.Index, limit: u32) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    out.writer.print(
        \\This markup nests more deeply than I can check: counting its elements, its
        \\holes and the expressions inside them, it goes more than {d} levels down.
        \\
        \\I gave up part way down, so I cannot check this declaration. Split the markup
        \\into smaller pieces, bound in a block or written as functions.
        \\
    , .{limit}) catch return error.OutOfMemory;
    try emit(r, .nesting_too_deep, .@"error", region, null, &out);
}

const primitives = "`String`, `Int`, `Float`, `Char`, `Bool` or `Order`";

pub fn keyNotPrimitive(r: *Report, region: Bir.Inst.Index, v: ?Var) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    if (v) |key| {
        w.writeAll("This key is not a type whose `==` is identity:\n\n    ") catch return error.OutOfMemory;
        try writeType(r, w, key);
        w.writeAll("\n\n") catch return error.OutOfMemory;
    } else {
        w.writeAll("I cannot tell what type this key has, and a key's type must be known.\n\n") catch return error.OutOfMemory;
    }
    w.writeAll("Keys are compared by identity, and two equal keys must be one row, so a key is a\n" ++ primitives ++ ". A record compared by identity would make two\nequal keys two rows.\n\nHint: key by a field, `keyed={.id}`.") catch return error.OutOfMemory;
    try emit(r, .key_not_primitive, .@"error", region, null, &out);
}

/// Writes the two modes a `For` over items that are not simple values has left
/// (language.md §11.9), in plain words, then the hint toward a key.
///
/// `field` is a primitive-`eq` field of a record item to suggest keying by;
/// without one, the hint suggests a key function.
fn forModes(w: *std.Io.Writer, field: ?[]const u8) Error!void {
    w.writeAll(
        \\Say how its rows are kept when the list changes. There are two ways:
        \\
        \\  - by key, which keeps the row of each key wherever it moved
        \\  - by position, `keyed={False}`, which keeps the row at each position,
        \\    whatever item is there now
        \\
        \\
    ) catch return error.OutOfMemory;
    if (field) |f| {
        w.print("Hint: key the rows by a field, `keyed={{.{s}}}`.", .{f}) catch return error.OutOfMemory;
    } else {
        w.writeAll("Hint: key the rows by a `String` or an `Int` computed from each item,\n`keyed={λitem → …}`.") catch return error.OutOfMemory;
    }
}

/// A `For` over items that are not simple values and has no `keyed`.
pub fn unkeyedFor(r: *Report, region: Bir.Inst.Index, token: u32, item: Var, field: ?[]const u8) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    w.writeAll("This `<For>` has no `keyed`, and its items are:\n\n    ") catch return error.OutOfMemory;
    try writeType(r, w, item);
    w.writeAll("\n\nOnly a `For` over " ++ primitives ++ " may leave `keyed` out.\n\n") catch return error.OutOfMemory;
    try forModes(w, field);
    try emit(r, .unkeyed_for, .@"error", region, token, &out);
}

/// A `For` over items that are not simple values and is keyed by
/// reference: bare `keyed` or `keyed={True}`.
pub fn forKeyedByReference(r: *Report, region: Bir.Inst.Index, token: u32, item: Var, field: ?[]const u8) Error!void {
    var out: std.Io.Writer.Allocating = .init(r.gpa);
    defer out.deinit();
    const w = &out.writer;
    w.writeAll("This `<For>` keeps its rows by reference, as `keyed` and `keyed={True}` say, and its items are:\n\n    ") catch return error.OutOfMemory;
    try writeType(r, w, item);
    w.writeAll("\n\nWhether an edited item is the same value or a new one is not something the\nprogram says, so which rows are kept could not be told from the code. Only a\n`For` over " ++ primitives ++ " may be keyed by reference.\n\n") catch return error.OutOfMemory;
    try forModes(w, field);
    try emit(r, .for_keyed_by_reference, .@"error", region, token, &out);
}
