//! The ownership checker: how a line names what it is about (`ownership-kernel.md` §8): the
//! caller's names and positions, passed down, so that nothing printed is an id.
//! The rest of the checker v2's `own2/Message.zig`, its demand texts, was
//! deleted with v2.

const Facts = @import("Facts.zig");
const Bir = @import("../bir/Bir.zig");
const InternPool = @import("../InternPool.zig");
const Surface = @import("Surface.zig");

pub const Position = Facts.Position;

/// How names and positions print, the caller's (§5: passed down).
pub const Names = struct {
    ctx: *anyopaque,
    interner: *const InternPool.Global,
    module_names: []const []const u8,
    birs: []const *const Bir,
    /// The field name of a text rank.
    field: *const fn (ctx: *anyopaque, rank: u32) []const u8,
    /// A nominal head's constructor `ordinal`, and the type's own name.
    ctor: *const fn (ctx: *anyopaque, head: u32, ordinal: u32) []const u8,
    type_name: *const fn (ctx: *anyopaque, head: u32) []const u8,
    /// A nominal head as a block names it, `package·module·type` (§3.6).
    type_qualified: *const fn (ctx: *anyopaque, head: u32) []const u8,
    position: *const fn (ctx: *anyopaque, module: u32, token: u32) Position,
    /// A walk's guard (`Surface.Guard`): a walk reads a declaration's name
    /// to know what it calls, and the name of a declaration of another module
    /// is in that module's walk digest (`ownership-kernel.md` §7.1 rule 1, (b)).
    guard: ?*const Surface.Guard = null,

    pub fn declName(n: Names, module: u32, decl: u32) []const u8 {
        if (n.guard) |g| g.declaration(module, decl);
        const bir = n.birs[module];
        return n.interner.slice(bir.symbol(bir.decls[decl].name));
    }
};
