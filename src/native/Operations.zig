//! Reviewed callable subset of the pinned native catalogue. The generator
//! resolves each row to actual IDL before exposing it. Core owns the generated
//! sources; an application module with the same name has no native authority.
const std = @import("std");
pub const all: u8 = 0x1f;
pub const browser: u8 = 0x0f;
pub const window: u8 = 1;
pub const workers: u8 = 0x0e;
pub fn bit(realm: anytype) u8 {
    if (realm == .unknown) return all;
    return @as(u8, 1) << @intCast(@backingInt(realm));
}
pub const Recipe = enum { document, query_selector, text_content, set_text_content, identity, text_encoder, encode, byte_length, timeout, worker_self };
pub const Adapter = enum { total, syntax_error };
pub const Row = struct {
    owner: []const u8,
    member: []const u8,
    module: []const u8,
    name: []const u8,
    signature: []const u8,
    recipe: Recipe,
    adapter: Adapter = .total,
    effect: enum { pure, impure } = .impure,
    allowed: u8,
    algorithm: []const u8,
};
pub const rows = [_]Row{
    .{ .owner = "Window", .member = "document", .module = "Browser.Host.Window", .name = "document", .signature = "⊤ → Document.Document", .recipe = .document, .allowed = window, .algorithm = "https://html.spec.whatwg.org/multipage/window-object.html#dom-document" },
    .{ .owner = "ParentNode", .member = "querySelector", .module = "Browser.Host.Document", .name = "querySelector", .signature = "Document, String → Result QueryError (Maybe Element.Element)", .recipe = .query_selector, .adapter = .syntax_error, .allowed = window, .algorithm = "https://dom.spec.whatwg.org/#dom-parentnode-queryselector" },
    .{ .owner = "Node", .member = "textContent", .module = "Browser.Host.Node", .name = "textContent", .signature = "Node → Maybe String", .recipe = .text_content, .allowed = window, .algorithm = "https://dom.spec.whatwg.org/#dom-node-textcontent" },
    .{ .owner = "Node", .member = "textContent", .module = "Browser.Host.Node", .name = "setTextContent", .signature = "Node, String → ⊤", .recipe = .set_text_content, .allowed = window, .algorithm = "https://dom.spec.whatwg.org/#dom-node-textcontent" },
    .{ .owner = "Element", .member = "", .module = "Browser.Host.Element", .name = "toNode", .signature = "Element → Node.Node", .recipe = .identity, .effect = .pure, .allowed = window, .algorithm = "https://dom.spec.whatwg.org/#interface-element" },
    .{ .owner = "TextEncoder", .member = "constructor", .module = "Browser.Host.TextEncoder", .name = "create", .signature = "⊤ → TextEncoder", .recipe = .text_encoder, .allowed = all, .algorithm = "https://encoding.spec.whatwg.org/#dom-textencoder" },
    .{ .owner = "TextEncoder", .member = "encode", .module = "Browser.Host.TextEncoder", .name = "encode", .signature = "TextEncoder, String → Uint8Array.Uint8Array", .recipe = .encode, .allowed = all, .algorithm = "https://encoding.spec.whatwg.org/#dom-textencoder-encode" },
    .{ .owner = "Uint8Array", .member = "byteLength", .module = "Browser.Host.Uint8Array", .name = "byteLength", .signature = "Uint8Array → Int", .recipe = .byte_length, .effect = .pure, .allowed = all, .algorithm = "https://tc39.es/ecma262/#sec-get-%typedarray%.prototype.bytelength" },
    .{ .owner = "WindowOrWorkerGlobalScope", .member = "setTimeout", .module = "Browser.Host.Timers", .name = "setTimeout", .signature = "sync (⊤ → ⊤), Int → Int", .recipe = .timeout, .allowed = browser, .algorithm = "https://html.spec.whatwg.org/multipage/timers-and-user-prompts.html#dom-settimeout" },
    .{ .owner = "WorkerGlobalScope", .member = "self", .module = "Browser.Host.WorkerGlobalScope", .name = "self", .signature = "⊤ → WorkerGlobalScope", .recipe = .worker_self, .allowed = workers, .algorithm = "https://html.spec.whatwg.org/multipage/workers.html#dom-workerglobalscope-self" },
};
/// The revision of the intrinsic table: `intrinsic_types` and what the
/// compiler takes an ECMAScript intrinsic to be. Bump it when the meaning of
/// the table changes and no row does. It is a term of `tableDigest`.
pub const intrinsic_revision: u32 = 2;
/// ECMAScript buffer and view types, intrinsic revision 2: ordinary nominal
/// native types with no operations of their own (ECMA-262 2025 §25.1
/// ArrayBuffer, §25.2 SharedArrayBuffer, §25.3 DataView, §23.2 TypedArray
/// objects, Float16Array included). They are on every realm's global
/// object. `Binary` operates on them in beni over `Js`; a reviewed row here
/// is what would make one of their operations a direct native call.
pub const intrinsic_types = [_][]const u8{ "ArrayBuffer", "BigInt64Array", "BigUint64Array", "DataView", "Float16Array", "Float32Array", "Float64Array", "Int16Array", "Int32Array", "Int8Array", "SharedArrayBuffer", "Uint16Array", "Uint32Array", "Uint8Array", "Uint8ClampedArray" };
pub fn lookup(module: []const u8, name: []const u8) ?Row {
    for (rows) |row| if (std.mem.eql(u8, row.module, module) and std.mem.eql(u8, row.name, name)) return row;
    return null;
}
pub const TableDigest = [16]u8;
/// SipHash128(1, 3), zero key, over the revision, every reviewed row and
/// every intrinsic type (workers.md §4, workers-native-bindings.md *The table
/// digest*). The interface record of each native module holds it, and so does
/// that module's cache key. `Row.algorithm` is not a term: it is a citation.
pub fn tableDigest(revision: u32) TableDigest {
    return digestOf(revision, &rows, &intrinsic_types);
}
fn digestOf(revision: u32, table: []const Row, types: []const []const u8) TableDigest {
    var h: std.hash.SipHash128(1, 3) = .init(&@splat(0));
    word(&h, revision);
    word(&h, @intCast(table.len));
    for (table) |row| {
        for ([_][]const u8{ row.owner, row.member, row.module, row.name, row.signature, @tagName(row.recipe), @tagName(row.adapter), @tagName(row.effect) }) |s| text(&h, s);
        word(&h, row.allowed);
    }
    word(&h, @intCast(types.len));
    for (types) |name| text(&h, name);
    var out: TableDigest = undefined;
    h.final(&out);
    return out;
}
fn word(h: *std.hash.SipHash128(1, 3), value: u32) void {
    var bytes: [4]u8 = undefined;
    std.mem.writeInt(u32, &bytes, value, .little);
    h.update(&bytes);
}
fn text(h: *std.hash.SipHash128(1, 3), s: []const u8) void {
    word(h, @intCast(s.len));
    h.update(s);
}
pub fn nativeModule(module: []const u8) bool {
    return std.mem.startsWith(u8, module, "Browser.Host.");
}

test "the table digest moves with the revision, a row's facts and the intrinsic types, and not with a citation" {
    const base = digestOf(2, &rows, &intrinsic_types);
    try std.testing.expectEqual(base, tableDigest(intrinsic_revision));
    try std.testing.expect(!std.mem.eql(u8, &base, &digestOf(3, &rows, &intrinsic_types)));
    try std.testing.expect(!std.mem.eql(u8, &base, &digestOf(2, rows[1..], &intrinsic_types)));
    try std.testing.expect(!std.mem.eql(u8, &base, &digestOf(2, &rows, intrinsic_types[1..])));
    var changed = rows;
    changed[0].allowed = all;
    try std.testing.expect(!std.mem.eql(u8, &base, &digestOf(2, &changed, &intrinsic_types)));
    changed = rows;
    changed[0].effect = .pure;
    try std.testing.expect(!std.mem.eql(u8, &base, &digestOf(2, &changed, &intrinsic_types)));
    changed = rows;
    changed[0].algorithm = "elsewhere";
    try std.testing.expectEqual(base, digestOf(2, &changed, &intrinsic_types));
}
