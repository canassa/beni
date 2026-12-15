//! What the HTML parser does with a string of markup, as a fixed table
//! (docs/design/backend.md §15.3; boundary.md §9.3): which elements are
//! void, which read their content as text, and which nestings the parser
//! rebuilds into a different tree than the one written. A lowering that
//! writes markup as a string — a template, a server render — asks it before
//! it writes an element, and reports `markup_restructured` where the page
//! would not be the tree the program described.
//!
//! These are facts about the parser, not about a vocabulary: a vocabulary
//! says which elements a view may name, this says what the parser makes of
//! them. The rules are the HTML standard's tree-construction rules for the
//! cases a view can write statically: void elements, raw and escapable raw
//! text, a `<p>` closed by a block element, an `<a>` or a `<form>` inside
//! another, and the table and list items whose parents the parser supplies
//! or closes.

const std = @import("std");

/// Elements with no end tag: the parser closes them at once, so anything
/// written inside one would become its sibling.
pub fn isVoid(name: []const u8) bool {
    return among(name, &.{ "area", "base", "br", "col", "embed", "hr", "img", "input", "link", "meta", "param", "source", "track", "wbr" });
}

pub const Content = enum {
    /// Ordinary content: text decodes character references and `<` opens
    /// a tag.
    normal,
    /// Raw text: nothing is decoded, and only `</name` ends the element.
    raw_text,
    /// Escapable raw text: references decode, but no tag opens.
    escapable_raw_text,
};

pub fn content(name: []const u8) Content {
    if (among(name, &.{ "script", "style", "xmp", "iframe", "noembed", "noframes" })) return .raw_text;
    if (among(name, &.{ "textarea", "title" })) return .escapable_raw_text;
    return .normal;
}

/// Whether raw text written into the element `name` would end it early:
/// `</` followed by the name, in any case.
pub fn endsRawText(name: []const u8, text: []const u8) bool {
    var i: usize = 0;
    while (std.mem.indexOfPos(u8, text, i, "</")) |at| : (i = at + 1) {
        const rest = text[at + 2 ..];
        if (rest.len >= name.len and std.ascii.eqlIgnoreCase(rest[0..name.len], name)) return true;
    }
    return false;
}

/// The open elements a child is written inside, as far as the rules below
/// need them.
pub const Scope = struct {
    /// The nearest enclosing element, or null at a root.
    parent: ?[]const u8 = null,
    /// An open `<p>`, which a block element would close.
    in_p: bool = false,
    in_a: bool = false,
    in_form: bool = false,
    /// Inside an `<svg>` and not inside one of its HTML integration points:
    /// the parser reads what is written here as foreign content, where no
    /// rule of HTML's below applies and every element it makes is an SVG
    /// element (boundary.md §9.9).
    svg: bool = false,
    /// Inside a `<math>` and not inside one of its text integration points
    /// (`mi`, `mo`, `mn`, `ms`, `mtext`): MathML's foreign content, where
    /// every element the parser makes is a MathML element (boundary.md
    /// §9.9 (g), amended 2026-12-10).
    math: bool = false,

    /// The scope of an element in the SVG namespace written at a root: a
    /// template wraps it in an `<svg>` for its parser (backend.md §15.3),
    /// and a server render places it inside one.
    pub const svg_root: Scope = .{ .svg = true };

    /// `svg_root`'s MathML counterpart: a template wraps a MathML element
    /// other than `<math>` at its top in a `<math>`.
    pub const math_root: Scope = .{ .math = true };

    /// The scope of the top element of a template parsed alone, whose
    /// namespace is `ns`: a foreign element other than its namespace's own
    /// root is parsed inside that root (`browser-inline.md` §8.2, amended
    /// 2026-12-10, *SVG and MathML*).
    pub fn root(ns: Namespace) Scope {
        return switch (ns) {
            .html => .{},
            .svg => svg_root,
            .mathml => math_root,
        };
    }

    /// The scope an element declared in the SVG namespace (`svg`) or
    /// HTML's is written in, given the scope it stands in: at a root, an
    /// SVG element is `svg_root`'s. One rule for every lowering.
    pub fn of(scope: Scope, svg: bool) Scope {
        return if (scope.parent == null and !scope.svg and svg) svg_root else scope;
    }

    /// The scope of the children of `name`, written in `outer`.
    pub fn enter(outer: Scope, name: []const u8) Scope {
        var s = outer;
        s.parent = name;
        if (outer.math) {
            // A text integration point: its child elements are HTML again
            // (but `mglyph` and `malignmark`, which no vocabulary declares).
            if (among(name, &.{ "mi", "mo", "mn", "ms", "mtext" })) {
                s.math = false;
                s.in_p = false;
            } else if (std.mem.eql(u8, name, "svg") and isAnnotation(outer.parent)) {
                // An `<svg>` in an `<annotation-xml>` is SVG's.
                s.math = false;
                s.svg = true;
            }
            return s;
        }
        if (outer.svg) {
            // An HTML integration point: its children are HTML again, and
            // it bounds the scope a `<p>` is closed in.
            if (isIntegrationPoint(name)) {
                s.svg = false;
                s.in_p = false;
            }
            return s;
        }
        if (std.mem.eql(u8, name, "svg")) {
            s.svg = true;
            return s;
        }
        if (std.mem.eql(u8, name, "math")) {
            s.math = true;
            return s;
        }
        if (std.mem.eql(u8, name, "p")) s.in_p = true;
        // A table or a button starts a new scope for `<p>`'s closing.
        if (among(name, &.{ "table", "button", "td", "th", "caption", "marquee", "object", "template" })) s.in_p = false;
        if (std.mem.eql(u8, name, "a")) s.in_a = true;
        if (std.mem.eql(u8, name, "form")) s.in_form = true;
        return s;
    }
};

/// Why the parser would rebuild an element `child` written in `scope`, or
/// null when it keeps it where it is written.
pub fn misnested(scope: Scope, child: []const u8) ?[]const u8 {
    // Foreign content: none of HTML's rules below apply. Which elements may
    // be written there is `misplaced`'s.
    if (scope.svg or scope.math) return null;
    if (scope.parent) |parent| {
        if (isVoid(parent)) return "a void element has no end tag, so the parser makes its children its siblings";
        if (content(parent) != .normal) return "the parser reads this element's content as text, so a child element would be text";
        if (among(parent, &.{"table"}) and !among(child, &.{ "caption", "colgroup", "thead", "tbody", "tfoot", "template" }))
            return "the parser moves everything but a caption, a column group and the row groups out of a table, and puts a row inside a `tbody` it makes itself";
        if (among(parent, &.{ "thead", "tbody", "tfoot" }) and !among(child, &.{ "tr", "template" }))
            return "a row group holds only rows; the parser supplies a row or moves the element out of the table";
        if (std.mem.eql(u8, parent, "tr") and !among(child, &.{ "td", "th", "template" }))
            return "a row holds only cells; the parser moves anything else out of the table";
        if (std.mem.eql(u8, parent, "colgroup") and !among(child, &.{ "col", "template" }))
            return "a column group holds only columns";
        if (std.mem.eql(u8, parent, "optgroup") and std.mem.eql(u8, child, "hr"))
            return "the parser closes an `<optgroup>` before an `<hr>`, so the rule would follow the group instead of being inside it";
        if (among(child, &.{ "li", "dt", "dd", "option", "optgroup" }) and std.mem.eql(u8, parent, child))
            return "the parser closes the open element of the same name before it opens this one";
    }
    if (among(child, &.{ "tr", "td", "th", "tbody", "thead", "tfoot", "caption", "col", "colgroup" }) and !tableContext(scope.parent))
        return "the parser drops a table part written outside the table structure it belongs in";
    if (scope.in_p and closesP(child)) return "the parser closes an open `<p>` before a block element, so the element would follow the paragraph instead of being inside it";
    if (scope.in_a and std.mem.eql(u8, child, "a")) return "the parser closes an open `<a>` before it opens another";
    if (scope.in_form and std.mem.eql(u8, child, "form")) return "the parser ignores a `<form>` inside another";
    return null;
}

/// Why an element the vocabulary declares in the SVG namespace (`svg`) or
/// in HTML's would not be that element where it is written, or null when it
/// would (boundary.md §9.9). The parser decides an element's namespace by
/// where it stands, not by its name: outside an `<svg>` it makes an HTML
/// element of an SVG name, which draws nothing, and inside one it makes an
/// SVG element of an HTML name — or, for most of HTML's phrasing and block
/// elements, ends the `<svg>` before it. `a`, `title`, `style` and `script`
/// are names of both, and are the SVG element inside one.
pub fn misplaced(scope: Scope, child: []const u8, svg: bool) ?[]const u8 {
    if (svg and !scope.svg and !std.mem.eql(u8, child, "svg"))
        return "an SVG element is one only inside an `<svg>`, and not in the HTML its `<foreignObject>` holds; elsewhere the parser makes an HTML element of its name, which draws nothing";
    // The names both namespaces have, declared once (as HTML's) by `html`:
    // a vocabulary that adds another such name adds it here too.
    if (!svg and scope.svg and !among(child, &.{ "a", "title", "style", "script" }))
        return "inside an `<svg>`, the parser makes an SVG element of an HTML element's name, or ends the `<svg>` before it; HTML inside a drawing is written in a `<foreignObject>`";
    return null;
}

/// The namespace a vocabulary declares an element in (`language.md`
/// §11.14's `svg` and `mathml` facts).
pub const Namespace = enum { html, svg, mathml };

/// `misplaced` for an element declared in any of the three namespaces
/// (boundary.md §9.9 (d), and (g) as amended 2026-12-10 for MathML): an
/// element is the one its declaration says only where the parser gives it
/// that namespace. A MathML element is one only inside a `<math>` and not
/// in the HTML its token elements hold; inside a `<math>` the parser makes
/// a MathML element of any other name, or ends the `<math>` before one of
/// HTML's; an `<svg>` is SVG's there only in an `<annotation-xml>`.
/// `misplaced` keeps the rules the `dom` and `ssr` lowerings were built
/// with, which do not look inside a `<math>`.
pub fn misplacedIn(scope: Scope, child: []const u8, ns: Namespace) ?[]const u8 {
    if (scope.math) return switch (ns) {
        .mathml => null,
        .svg => if (std.mem.eql(u8, child, "svg") and isAnnotation(scope.parent)) null else "inside a `<math>`, the parser makes a MathML element of an SVG element's name; a drawing inside a formula is an `<svg>` in an `<annotation-xml>`",
        .html => "inside a `<math>`, the parser makes a MathML element of an HTML element's name, or ends the `<math>` before it; HTML inside a formula is written in a token element such as `<mtext>`",
    };
    return switch (ns) {
        .html, .svg => misplaced(scope, child, ns == .svg),
        .mathml => if (scope.svg)
            "inside an `<svg>`, the parser makes an SVG element of a MathML element's name; a formula inside a drawing is written in a `<foreignObject>`"
        else if (!std.mem.eql(u8, child, "math"))
            "a MathML element is one only inside a `<math>`, and not in the HTML its token elements hold; elsewhere the parser makes an element of its name in the namespace around it, which shows nothing"
        else
            null,
    };
}

/// How the parser reads the content of `name` written in `scope`: inside
/// an `<svg>`, a `<style>` or a `<title>` is the SVG element, whose content
/// is ordinary, and so is every element's inside a `<math>`.
pub fn contentIn(scope: Scope, name: []const u8) Content {
    return if (scope.svg or scope.math) .normal else content(name);
}

fn isAnnotation(parent: ?[]const u8) bool {
    const p = parent orelse return false;
    return std.mem.eql(u8, p, "annotation-xml");
}

/// `foreignObject`, `desc` and `title`: the SVG elements whose content the
/// parser reads as HTML.
fn isIntegrationPoint(name: []const u8) bool {
    return among(name, &.{ "foreignObject", "desc", "title" });
}

/// Whether text written directly inside `parent` would be moved out of it
/// (foster-parented out of a table).
pub fn movesText(parent: ?[]const u8) bool {
    const p = parent orelse return false;
    return among(p, &.{ "table", "thead", "tbody", "tfoot", "tr", "colgroup" });
}

fn tableContext(parent: ?[]const u8) bool {
    const p = parent orelse return true;
    return among(p, &.{ "table", "thead", "tbody", "tfoot", "tr", "colgroup", "template" });
}

/// Block elements whose start tag closes an open `<p>`.
fn closesP(name: []const u8) bool {
    return among(name, &.{
        "address",  "article",    "aside",  "blockquote", "details", "dialog",  "div",   "dl",
        "fieldset", "figcaption", "figure", "footer",     "form",    "h1",      "h2",    "h3",
        "h4",       "h5",         "h6",     "header",     "hgroup",  "hr",      "main",  "menu",
        "nav",      "ol",         "p",      "pre",        "search",  "section", "table", "ul",
    });
}

fn among(name: []const u8, comptime set: []const []const u8) bool {
    inline for (set) |s| {
        if (std.mem.eql(u8, name, s)) return true;
    }
    return false;
}

test "void and text-content elements" {
    const t = std.testing;
    try t.expect(isVoid("br"));
    try t.expect(!isVoid("div"));
    try t.expectEqual(Content.raw_text, content("style"));
    try t.expectEqual(Content.escapable_raw_text, content("textarea"));
    try t.expect(endsRawText("style", "a { } </STYLE >"));
    try t.expect(!endsRawText("style", "a < b </sty"));
}

test "a block element closes an open paragraph, and table parts need their table" {
    const t = std.testing;
    const in_p = Scope.enter(.{}, "p");
    try t.expect(misnested(in_p, "div") != null);
    try t.expect(misnested(Scope.enter(in_p, "span"), "div") != null);
    try t.expect(misnested(in_p, "span") == null);
    try t.expect(misnested(Scope.enter(.{}, "table"), "tr") != null);
    try t.expect(misnested(Scope.enter(Scope.enter(.{}, "table"), "tbody"), "tr") == null);
    try t.expect(misnested(Scope.enter(.{}, "div"), "td") != null);
    try t.expect(misnested(Scope.enter(.{}, "a"), "a") != null);
}

test "inside an svg, HTML's rules give way to the namespace's" {
    const t = std.testing;
    const svg = Scope.enter(Scope.enter(.{}, "p"), "svg");
    try t.expect(misnested(svg, "div") == null);
    try t.expect(misplaced(svg, "div", false) != null);
    try t.expect(misplaced(svg, "rect", true) == null);
    try t.expect(misplaced(svg, "title", false) == null);
    try t.expectEqual(Content.normal, contentIn(svg, "style"));
    const html = Scope.enter(svg, "foreignObject");
    try t.expect(misplaced(html, "div", false) == null);
    try t.expect(misplaced(html, "rect", true) != null);
    try t.expect(misnested(html, "div") == null);
    try t.expect(misplaced(.{}, "rect", true) != null);
    try t.expect(misplaced(Scope.svg_root, "rect", true) == null);
}

test "inside a math, MathML's rules: token elements hold HTML, annotation-xml an svg" {
    const t = std.testing;
    const math = Scope.enter(Scope.enter(.{}, "p"), "math");
    try t.expect(misnested(math, "div") == null);
    try t.expect(misplacedIn(math, "mi", .mathml) == null);
    try t.expect(misplacedIn(math, "div", .html) != null);
    try t.expect(misplacedIn(math, "rect", .svg) != null);
    try t.expect(misplacedIn(math, "svg", .svg) != null);
    try t.expect(misplacedIn(Scope.enter(math, "annotation-xml"), "svg", .svg) == null);
    try t.expect(Scope.enter(Scope.enter(math, "annotation-xml"), "svg").svg);
    try t.expectEqual(Content.normal, contentIn(math, "style"));
    const text = Scope.enter(math, "mtext");
    try t.expect(misplacedIn(text, "span", .html) == null);
    try t.expect(misplacedIn(text, "mi", .mathml) != null);
    try t.expect(misplacedIn(.{}, "mi", .mathml) != null);
    try t.expect(misplacedIn(.{}, "math", .mathml) == null);
    try t.expect(misplacedIn(Scope.enter(.{}, "svg"), "math", .mathml) != null);
    try t.expect(misplacedIn(Scope.root(.mathml), "mi", .mathml) == null);
    try t.expect(misplacedIn(Scope.root(.svg), "rect", .svg) == null);
    try t.expect(misplacedIn(Scope.root(.html), "rect", .svg) != null);
}
