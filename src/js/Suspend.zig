//! The suspendable form (transparent-effects-proposal.md §16.3): one pass
//! over a function body that `Lower` has already written, turning each
//! suspension point it marked into the continuation that follows it.
//!
//! **Lowering marks, this pass splits.** `Lower` lowers a call that may
//! suspend exactly like any other hoist — `?`'s machinery pins what was
//! written before it — and leaves a marker statement in the list it was
//! lowering into: `$$suspend(<the call>, <its temporary>)`. Everything the
//! list holds after the marker is the rest of the function from that point,
//! because a suspension point is only ever written where every path through
//! the rest ends the function (tail position, or a join below). This pass
//! then rewrites, list by list:
//!
//!   - **closure mode**: `return Task$andThen(<call>, (<temp>) => { rest })`.
//!     A rest that is `return <temp>` alone is the call returned as it is.
//!   - **loop mode**, the top of a tail-call loop's body (`backend.md` §8):
//!     `const <temp> = <call>; if (Task$isWaiting(<temp>)) return
//!     Task$andThen(<temp>, (<temp>) => { rest' }); rest`, where `rest'` is a
//!     copy of the rest in closure mode in which every `continue <label>` has
//!     become `return <function>(<parameters>)` — the loop's state is its
//!     parameter list (plan §2.2), and the copy reads only the iteration's
//!     `const`s and the slots the jump just assigned. A loop that BUILDS
//!     (`backend.md` §8, *Tail calls modulo cons, onto an array*) has a
//!     destination too, so its `continue` becomes `return
//!     Task$andThen(<function>(<parameters>), ($built) => List$close($root,
//!     $built))`: the re-entry builds the rest in a list of its own, and the
//!     continuation pushes it after what this call pushed.
//!
//! A **join** (`$$join($j)` … `$$joined($j, $t)`) closes a non-tail `case`
//! whose branches may suspend: in closure mode the rest after it becomes
//! `const $j = ($t) => { rest }`, declared in front of the case, whose
//! leaves `return $j(value)`; in loop mode the rest is written into each
//! leaf instead, so the fast path never calls back into the function.
//!
//! **Nothing here guesses.** A marker in a statement list whose rest can
//! fall through — the one shape lowering must never produce — is
//! `error.FallsThrough`, which `Lower` reports rather than emit a program
//! that silently skips its own code.

const std = @import("std");
const Allocator = std.mem.Allocator;
const JsIr = @import("JsIr.zig");

const Node = JsIr.Node;
const NameIndex = JsIr.NameIndex;

/// `InsideTry`: a marker inside a `try … finally` (`Js.finally`), whose
/// cleanup would run when the call parks rather than when the guarded code
/// ends, or inside a `try … catch` (`Js.catchIf`), which would not see what
/// the code after the park throws. Its arguments are `sync`, so the checker refuses a suspending one
/// before this pass could see it; lowering reports it as a compiler fault.
pub const Error = error{ OutOfMemory, FallsThrough, InsideTry };

/// The names the pass recognises and writes.
pub const Names = struct {
    /// `$$suspend(call, temp)`, `$$join($j)`, `$$joined($j, $t)`.
    marker: NameIndex,
    join: NameIndex,
    joined: NameIndex,
    /// `Task$andThen` and `Task$isWaiting`, imported by `Lower`.
    and_then: NameIndex,
    is_waiting: NameIndex,
};

/// A tail-call loop the body belongs to: its label, the function that
/// re-enters it, and that function's parameters in order.
pub const Loop = struct {
    label: NameIndex,
    callee: NameIndex,
    params: []const NameIndex,
    /// A building loop's destination (`backend.md` §8, *Tail calls modulo
    /// cons, onto an array*): `$root`, the `List$close` that hands it over
    /// with a list added after it, and the parameter of the continuation
    /// that adds a re-entry's list. `.none` for a loop that does not build.
    root: NameIndex = .none,
    close: NameIndex = .none,
    built: NameIndex = .none,
};

pub const Mode = enum { closure, loop };

pub const Pass = struct {
    b: *JsIr.Builder,
    scratch: Allocator,
    names: Names,
    loop: ?Loop,
    /// The bindings the release optimiser keeps (`Lower.effect_keep`): a
    /// copy of one is kept too.
    keep: ?*std.ArrayList(Node.Index) = null,
    /// The compiler's name counter (`Lower.next_tag`): a copy of the rest
    /// of a function that lands inside a labelled block of the same name
    /// is given labels of its own from it.
    tags: ?*u32 = null,
    /// The labels of the blocks a statement is being rewritten inside.
    open: std.ArrayList(u32) = .empty,
    /// While `renaming`, the labels the copy declares, innermost last, and
    /// the label each one has in the copy.
    relabel: std.ArrayList([2]u32) = .empty,
    renaming: bool = false,

    // ---- Reading the builder's nodes ------------------------------------

    inline fn tag(p: *const Pass, n: Node.Index) Node.Tag {
        return p.b.tagOf(n);
    }

    inline fn data(p: *const Pass, n: Node.Index) Node.Data {
        return p.b.dataOf(n);
    }

    fn posOf(p: *const Pass, n: Node.Index) u32 {
        return p.b.nodes.items(.pos)[n.int()];
    }

    /// `JsIr.Node.host` of a `call`.
    fn hostOf(p: *const Pass, n: Node.Index) bool {
        return p.b.nodes.items(.host)[n.int()];
    }

    fn word(p: *const Pass, at: u32) u32 {
        return p.b.extra.items[at];
    }

    /// The `SubRange` record at `at`.
    fn rangeAt(p: *const Pass, at: u32) JsIr.SubRange {
        return .{ .start = @fromBackingInt(@intCast(p.word(at))), .end = @fromBackingInt(@intCast(p.word(at + 1))) };
    }

    /// A range's nodes, copied: the builder's `extra` moves as it grows.
    fn nodesOf(p: *const Pass, r: JsIr.SubRange) Error![]Node.Index {
        const words = p.b.extra.items[@backingInt(r.start)..@backingInt(r.end)];
        const out = try p.scratch.alloc(Node.Index, words.len);
        for (out, words) |*o, w| o.* = @fromBackingInt(@intCast(w));
        return out;
    }

    fn namesOf(p: *const Pass, r: JsIr.SubRange) Error![]NameIndex {
        const words = p.b.extra.items[@backingInt(r.start)..@backingInt(r.end)];
        const out = try p.scratch.alloc(NameIndex, words.len);
        for (out, words) |*o, w| o.* = @fromBackingInt(@intCast(w));
        return out;
    }

    fn func(p: *const Pass, at: u32) JsIr.Func {
        return .{
            .params_start = @fromBackingInt(@intCast(p.word(at))),
            .params_end = @fromBackingInt(@intCast(p.word(at + 1))),
            .body_start = @fromBackingInt(@intCast(p.word(at + 2))),
            .body_end = @fromBackingInt(@intCast(p.word(at + 3))),
            .param_pos_start = @fromBackingInt(@intCast(p.word(at + 4))),
            .param_pos_end = @fromBackingInt(@intCast(p.word(at + 5))),
        };
    }

    fn ifOf(p: *const Pass, at: u32) JsIr.If {
        return .{
            .then_start = @fromBackingInt(@intCast(p.word(at))),
            .then_end = @fromBackingInt(@intCast(p.word(at + 1))),
            .else_start = @fromBackingInt(@intCast(p.word(at + 2))),
            .else_end = @fromBackingInt(@intCast(p.word(at + 3))),
        };
    }

    // ---- Building ---------------------------------------------------------

    fn add(p: *Pass, t: Node.Tag, at: u32, lhs: u32, rhs: u32) Error!Node.Index {
        return p.b.addParts(t, at, lhs, rhs);
    }

    fn ident(p: *Pass, n: NameIndex, at: u32) Error!Node.Index {
        return p.add(.ident, at, @backingInt(n), 0);
    }

    fn call(p: *Pass, callee: Node.Index, args: []const Node.Index, at: u32) Error!Node.Index {
        const range = try p.b.addRange(args);
        const record = try p.b.addRecord(range);
        return p.add(.call, at, callee.int(), @backingInt(record));
    }

    fn arrow(p: *Pass, params: []const NameIndex, body: []const Node.Index, at: u32) Error!Node.Index {
        const params_range = try p.b.addNames(params);
        const body_range = try p.b.addRange(body);
        const record = try p.b.addFunc(params_range, body_range);
        return p.add(.arrow, at, @backingInt(record), Node.arrow_plain);
    }

    fn ret(p: *Pass, value: Node.Index, at: u32) Error!Node.Index {
        return p.add(.return_stmt, at, @backingInt(value.toOptional()), 0);
    }

    fn block(p: *Pass, t: Node.Tag, at: u32, lhs: u32, body: []const Node.Index) Error!Node.Index {
        const range = try p.b.addRange(body);
        const record = try p.b.addRecord(range);
        return p.add(t, at, lhs, @backingInt(record));
    }

    // ---- Markers ----------------------------------------------------------

    /// The marker call's arguments when `n` is `expr_stmt($$<which>(…))`.
    fn markerArgs(p: *const Pass, n: Node.Index, which: NameIndex) ?JsIr.SubRange {
        if (p.tag(n) != .expr_stmt) return null;
        const e: Node.Index = @fromBackingInt(@intCast(p.data(n).lhs));
        if (p.tag(e) != .call) return null;
        const callee: Node.Index = @fromBackingInt(@intCast(p.data(e).lhs));
        if (p.tag(callee) != .ident or p.data(callee).lhs != @backingInt(which)) return null;
        return p.rangeAt(p.data(e).rhs);
    }

    fn isMarker(p: *const Pass, n: Node.Index) bool {
        return p.markerArgs(n, p.names.marker) != null or p.markerArgs(n, p.names.join) != null or p.markerArgs(n, p.names.joined) != null;
    }

    fn argNode(p: *const Pass, r: JsIr.SubRange, i: u32) Node.Index {
        return @fromBackingInt(@intCast(p.word(@backingInt(r.start) + i)));
    }

    fn argName(p: *const Pass, r: JsIr.SubRange, i: u32) NameIndex {
        return @fromBackingInt(@intCast(p.data(p.argNode(r, i)).lhs));
    }

    /// Whether statement `n` holds a marker, or — `continues` — a `continue`
    /// of the loop, anywhere in its statement lists (never inside a
    /// function: a nested function was rewritten when it was built).
    fn holds(p: *const Pass, n: Node.Index, continues: bool) Error!bool {
        if (p.isMarker(n)) return true;
        const d = p.data(n);
        switch (p.tag(n)) {
            .continue_stmt => return continues and p.loop != null and d.lhs == @backingInt(p.loop.?.label),
            .if_stmt => {
                const i = p.ifOf(d.rhs);
                return try p.listHolds(try p.nodesOf(i.thenBody()), continues) or try p.listHolds(try p.nodesOf(i.elseBody()), continues);
            },
            .switch_stmt, .switch_case, .block_stmt => return p.listHolds(try p.nodesOf(p.rangeAt(d.rhs)), continues),
            .try_stmt => return try p.listHolds(try p.nodesOf(p.rangeAt(d.rhs)), continues) or
                try p.listHolds(try p.nodesOf(p.rangeAt(d.rhs + 2)), continues) or
                try p.listHolds(try p.nodesOf(p.rangeAt(d.rhs + 4)), continues),
            else => return false,
        }
    }

    fn listHolds(p: *const Pass, list: []const Node.Index, continues: bool) Error!bool {
        for (list) |n| if (try p.holds(n, continues)) return true;
        return false;
    }

    /// Whether every path through `list` leaves it: the rest of a function
    /// after a suspension point must, or moving it into a continuation
    /// would skip what follows it.
    fn terminates(p: *const Pass, list: []const Node.Index) Error!bool {
        if (list.len == 0) return false;
        const last = list[list.len - 1];
        const d = p.data(last);
        switch (p.tag(last)) {
            .return_stmt, .continue_stmt, .throw_stmt => return true,
            // A `break` cannot leave a continuation: a list that ends in one
            // is not the rest of a function (plan §2.3).
            .break_stmt => return false,
            .if_stmt => {
                const i = p.ifOf(d.rhs);
                return try p.terminates(try p.nodesOf(i.thenBody())) and try p.terminates(try p.nodesOf(i.elseBody()));
            },
            .block_stmt => return p.terminates(try p.nodesOf(p.rangeAt(d.rhs))),
            // The cleanup ends normally or leaves; either way, a body that
            // always leaves takes the `try` with it — when nothing catches
            // what it throws, or when the `catch` block always leaves too.
            .try_stmt => {
                const catches: JsIr.NameIndex = @fromBackingInt(@intCast(p.word(d.rhs + 6)));
                const body = try p.terminates(try p.nodesOf(p.rangeAt(d.rhs)));
                const caught = catches == .none or try p.terminates(try p.nodesOf(p.rangeAt(d.rhs + 4)));
                return (body and caught) or try p.terminates(try p.nodesOf(p.rangeAt(d.rhs + 2)));
            },
            .switch_stmt => {
                var has_default = false;
                for (try p.nodesOf(p.rangeAt(d.rhs))) |c| {
                    if (p.data(c).lhs == @backingInt(Node.OptionalIndex.none)) has_default = true;
                    if (!try p.terminates(try p.nodesOf(p.rangeAt(p.data(c).rhs)))) return false;
                }
                return has_default;
            },
            // A shared leaf written after the block the tree breaks out of
            // is the list's own last statements; `while (true)` never falls
            // out.
            .while_true => return true,
            else => return false,
        }
    }

    // ---- The rewrite ------------------------------------------------------

    /// `list` rewritten in `mode`, with every marker in it and below it gone.
    pub fn rewrite(p: *Pass, list: []const Node.Index, mode: Mode) Error![]Node.Index {
        var out: std.ArrayList(Node.Index) = .empty;
        var i: usize = 0;
        while (i < list.len) : (i += 1) {
            const n = list[i];
            if (p.markerArgs(n, p.names.marker)) |args| {
                const call_node = p.argNode(args, 0);
                const temp = p.argName(args, 1);
                const rest = list[i + 1 ..];
                if (!try p.terminates(rest)) return error.FallsThrough;
                const at = p.posOf(call_node);
                switch (mode) {
                    .closure => {
                        // The call in tail position: `$Y` passes through.
                        if (rest.len == 1 and p.isReturnOf(rest[0], temp)) {
                            try out.append(p.scratch, try p.ret(call_node, at));
                            return out.items;
                        }
                        const moved = try p.hoistNamed(list[0..i], &.{call_node}, rest, &out);
                        const body = try p.rewrite(moved, .closure);
                        const k = try p.arrow(&.{temp}, body, at);
                        const then = try p.call(try p.ident(p.names.and_then, at), &.{ call_node, k }, at);
                        try out.append(p.scratch, try p.ret(then, at));
                        return out.items;
                    },
                    .loop => {
                        // The fast path goes on in place; the slow path's
                        // continuation is a copy that re-enters the loop.
                        const moved = try p.hoistNamed(list[0..i], &.{call_node}, rest, &out);
                        try out.append(p.scratch, try p.add(.const_decl, at, @backingInt(temp), call_node.int()));
                        const slow_rest = try p.cloneList(moved);
                        const slow = try p.rewrite(slow_rest, .closure);
                        const k = try p.arrow(&.{temp}, slow, at);
                        const parked = try p.call(try p.ident(p.names.is_waiting, at), &.{try p.ident(temp, at)}, at);
                        const then = try p.call(try p.ident(p.names.and_then, at), &.{ try p.ident(temp, at), k }, at);
                        const leave = try p.ret(then, at);
                        const then_range = try p.b.addRange(&.{leave});
                        const else_range = try p.b.addRange(&.{});
                        const if_record = try p.b.addRecord(JsIr.If{
                            .then_start = then_range.start,
                            .then_end = then_range.end,
                            .else_start = else_range.start,
                            .else_end = else_range.end,
                        });
                        try out.append(p.scratch, try p.add(.if_stmt, at, parked.int(), @backingInt(if_record)));
                        try out.appendSlice(p.scratch, try p.rewrite(moved, .loop));
                        return out.items;
                    },
                }
            }
            if (p.markerArgs(n, p.names.join)) |args| {
                const j = p.argName(args, 0);
                const close = for (list[i + 1 ..], i + 1..) |m, at| {
                    if (p.markerArgs(m, p.names.joined)) |jargs| {
                        if (p.argName(jargs, 0) == j) break at;
                    }
                } else return error.FallsThrough;
                const jargs = p.markerArgs(list[close], p.names.joined).?;
                const param = p.argName(jargs, 1);
                const tree = list[i + 1 .. close];
                const rest = list[close + 1 ..];
                if (!try p.terminates(rest) or !try p.terminates(tree)) return error.FallsThrough;
                const at = p.posOf(n);
                const moved = try p.hoistNamed(list[0..i], tree, rest, &out);
                switch (mode) {
                    .closure => {
                        const body = try p.rewrite(moved, .closure);
                        const k = try p.arrow(&.{param}, body, at);
                        try out.append(p.scratch, try p.add(.const_decl, at, @backingInt(j), k.int()));
                        try out.appendSlice(p.scratch, try p.rewrite(tree, .closure));
                        return out.items;
                    },
                    .loop => {
                        const inlined = try p.substituteJoin(tree, j, param, moved);
                        try out.appendSlice(p.scratch, try p.rewrite(inlined, .loop));
                        return out.items;
                    },
                }
            }
            try out.append(p.scratch, try p.rewriteNode(n, mode));
        }
        return out.items;
    }

    fn isReturnOf(p: *const Pass, n: Node.Index, temp: NameIndex) bool {
        if (p.tag(n) != .return_stmt) return false;
        const v: Node.OptionalIndex = @fromBackingInt(@intCast(p.data(n).lhs));
        const value = v.unwrap() orelse return false;
        return p.tag(value) == .ident and p.data(value).lhs == @backingInt(temp);
    }

    /// One statement, its lists rewritten when they hold a marker — or, in
    /// closure mode inside a loop, a `continue` of the loop, which becomes
    /// the loop's function called again.
    fn rewriteNode(p: *Pass, n: Node.Index, mode: Mode) Error!Node.Index {
        const continues = mode == .closure and p.loop != null;
        if (!try p.holds(n, continues)) return n;
        const d = p.data(n);
        const at = p.posOf(n);
        switch (p.tag(n)) {
            .continue_stmt => {
                const lp = p.loop.?;
                const args = try p.scratch.alloc(Node.Index, lp.params.len);
                for (args, lp.params) |*a, param| a.* = try p.ident(param, at);
                const reentry = try p.call(try p.ident(lp.callee, at), args, at);
                if (lp.root == .none) return p.ret(reentry, at);
                // A building loop: the re-entry builds the rest of the list
                // in a destination of its own, and this call's list is
                // whole once that rest is pushed after what it holds —
                // `Task$andThen(F(…), ($built) => List$close($root,
                // $built))`, a copy of the rest once per park. The array
                // written so far is still reachable only from this
                // continuation, which runs once.
                const closed = try p.call(try p.ident(lp.close, at), &.{ try p.ident(lp.root, at), try p.ident(lp.built, at) }, at);
                const k = try p.arrow(&.{lp.built}, &.{try p.ret(closed, at)}, at);
                return p.ret(try p.call(try p.ident(p.names.and_then, at), &.{ reentry, k }, at), at);
            },
            .if_stmt => {
                const i = p.ifOf(d.rhs);
                const then = try p.rewrite(try p.nodesOf(i.thenBody()), mode);
                const otherwise = try p.rewrite(try p.nodesOf(i.elseBody()), mode);
                const then_range = try p.b.addRange(then);
                const else_range = try p.b.addRange(otherwise);
                const record = try p.b.addRecord(JsIr.If{
                    .then_start = then_range.start,
                    .then_end = then_range.end,
                    .else_start = else_range.start,
                    .else_end = else_range.end,
                });
                return p.add(.if_stmt, at, d.lhs, @backingInt(record));
            },
            .switch_stmt, .switch_case, .block_stmt => {
                const pushed = try p.openBlock(n);
                defer p.closeBlock(pushed);
                const body = try p.rewrite(try p.nodesOf(p.rangeAt(d.rhs)), mode);
                return p.block(p.tag(n), at, d.lhs, body);
            },
            // A continuation cannot stay inside the guard: the cleanup would
            // run when the call parks, before the rest it guards.
            .try_stmt => return error.InsideTry,
            else => return n,
        }
    }

    /// Loop mode's join: every `return $j(value)` of `tree` becomes `const
    /// $t = value;` and a copy of `rest`.
    fn substituteJoin(p: *Pass, tree: []const Node.Index, j: NameIndex, param: NameIndex, rest: []const Node.Index) Error![]Node.Index {
        var out: std.ArrayList(Node.Index) = .empty;
        for (tree) |n| {
            if (p.joinValue(n, j)) |value| {
                const at = p.posOf(n);
                const binding = try p.add(.const_decl, at, @backingInt(param), value.int());
                // A joined value can do work even when the rest ignores it.
                switch (p.tag(value)) {
                    .ident, .number, .string, .true_lit, .false_lit, .null_lit, .undefined_lit, .arrow => {},
                    else => if (p.keep) |keep| try keep.append(p.scratch, binding),
                }
                try out.append(p.scratch, binding);
                try out.appendSlice(p.scratch, try p.cloneRest(rest));
                continue;
            }
            const d = p.data(n);
            const at = p.posOf(n);
            switch (p.tag(n)) {
                .if_stmt => {
                    const i = p.ifOf(d.rhs);
                    const then = try p.substituteJoin(try p.nodesOf(i.thenBody()), j, param, rest);
                    const otherwise = try p.substituteJoin(try p.nodesOf(i.elseBody()), j, param, rest);
                    const then_range = try p.b.addRange(then);
                    const else_range = try p.b.addRange(otherwise);
                    const record = try p.b.addRecord(JsIr.If{
                        .then_start = then_range.start,
                        .then_end = then_range.end,
                        .else_start = else_range.start,
                        .else_end = else_range.end,
                    });
                    try out.append(p.scratch, try p.add(.if_stmt, at, d.lhs, @backingInt(record)));
                },
                .switch_stmt, .switch_case, .block_stmt => {
                    const pushed = try p.openBlock(n);
                    defer p.closeBlock(pushed);
                    const body = try p.substituteJoin(try p.nodesOf(p.rangeAt(d.rhs)), j, param, rest);
                    try out.append(p.scratch, try p.block(p.tag(n), at, d.lhs, body));
                },
                else => try out.append(p.scratch, n),
            }
        }
        return out.items;
    }

    /// Notes that the statements of `n` are inside its label, when it is a
    /// labelled block; the answer is what `closeBlock` takes.
    fn openBlock(p: *Pass, n: Node.Index) Error!bool {
        if (p.tag(n) != .block_stmt) return false;
        const label: NameIndex = @fromBackingInt(@intCast(p.data(n).lhs));
        const at = label.unwrap() orelse return false;
        try p.open.append(p.scratch, at);
        return true;
    }

    fn closeBlock(p: *Pass, pushed: bool) void {
        if (pushed) _ = p.open.pop();
    }

    /// A copy of `rest` for a leaf of a join's tree. The leaf may sit inside
    /// a block whose label a block of the rest carries too: `$j$1$1` of one
    /// `case` and of the `case` after it are siblings in the source and
    /// nested in the copy, and JavaScript refuses a label declared inside
    /// its own statement. A label the copy declares that is open at the leaf
    /// is renamed in the copy.
    fn cloneRest(p: *Pass, rest: []const Node.Index) Error![]Node.Index {
        if (p.tags == null or p.open.items.len == 0) return p.cloneList(rest);
        p.renaming = true;
        defer p.renaming = false;
        return p.cloneList(rest);
    }

    /// The label a copied block declares: its own, or a fresh one when it
    /// is open around the copy.
    fn declareLabel(p: *Pass, label: u32) Error!u32 {
        const as_name: NameIndex = @fromBackingInt(@intCast(label));
        if (as_name == .none or std.mem.indexOfScalar(u32, p.open.items, label) == null) {
            try p.relabel.append(p.scratch, .{ label, label });
            return label;
        }
        const old = p.b.names.items[label];
        const counter = p.tags.?;
        const fresh = try p.b.intern(.{ .module = old.module, .base = old.base, .tag = counter.* });
        counter.* += 1;
        try p.relabel.append(p.scratch, .{ label, fresh.int() });
        return fresh.int();
    }

    fn labelOf(p: *const Pass, label: u32) u32 {
        var i = p.relabel.items.len;
        while (i > 0) {
            i -= 1;
            if (p.relabel.items[i][0] == label) return p.relabel.items[i][1];
        }
        return label;
    }

    /// `value` when `n` is `return $j(value)`.
    fn joinValue(p: *const Pass, n: Node.Index, j: NameIndex) ?Node.Index {
        if (p.tag(n) != .return_stmt) return null;
        const v: Node.OptionalIndex = @fromBackingInt(@intCast(p.data(n).lhs));
        const e = v.unwrap() orelse return null;
        if (p.tag(e) != .call) return null;
        const callee: Node.Index = @fromBackingInt(@intCast(p.data(e).lhs));
        if (p.tag(callee) != .ident or p.data(callee).lhs != @backingInt(j)) return null;
        const args = p.rangeAt(p.data(e).rhs);
        if (args.len() != 1) return null;
        return p.argNode(args, 0);
    }

    // ---- Locals a continuation would hide ---------------------------------

    /// The rest of a function after a split, with what `before` — the
    /// statements that stay in front of the split, and the call or the tree
    /// that ends it — names among its own declarations taken out of it
    /// (`transparent-effects-proposal.md` §16.3, the bullet *A `let`
    /// function or a local a closure in front of the point names*, #2663). The split moves `rest` into a
    /// function, or into the leaves of a tree, where nothing in front of it
    /// can see a name it declares; only a closure can name one there (a
    /// direct read of a later value is `let_forward_reference`), and it is
    /// called only once the declaration has run.
    ///
    ///   - a `function` declaration is written in front of the split, with
    ///     the declarations it names in turn, so a `let` function is still
    ///     readable anywhere in its `let` (`language.md` §7);
    ///   - a `const name = value` (or a `let`) becomes `let name;` in front
    ///     of the split and `name = value;` where it stood, so the value is
    ///     still evaluated in its place and in its turn, and the closure
    ///     reads the binding the assignment fills.
    ///
    /// A declaration nothing in front names is untouched: a function that
    /// has no such closure is emitted byte for byte as before.
    fn hoistNamed(p: *Pass, before: []const Node.Index, ends: []const Node.Index, rest: []const Node.Index, out: *std.ArrayList(Node.Index)) Error![]const Node.Index {
        var any = false;
        for (rest) |n| switch (p.tag(n)) {
            .func_decl, .const_decl, .let_decl => any = true,
            else => {},
        };
        if (!any) return rest;
        var named = try std.DynamicBitSetUnmanaged.initEmpty(p.scratch, p.b.names.items.len);
        for (before) |n| try p.namesIn(n, &named);
        for (ends) |n| try p.namesIn(n, &named);
        var lifted = try std.DynamicBitSetUnmanaged.initEmpty(p.scratch, p.b.names.items.len);
        var grew = true;
        while (grew) {
            grew = false;
            for (rest) |n| {
                if (p.tag(n) != .func_decl) continue;
                const name = p.data(n).lhs;
                if (lifted.isSet(name) or !named.isSet(name)) continue;
                lifted.set(name);
                try p.namesIn(n, &named);
                grew = true;
            }
        }
        var moved = false;
        for (rest) |n| switch (p.tag(n)) {
            .func_decl => if (lifted.isSet(p.data(n).lhs)) {
                moved = true;
            },
            .const_decl, .let_decl => if (named.isSet(p.data(n).lhs)) {
                moved = true;
            },
            else => {},
        };
        if (!moved) return rest;
        var kept: std.ArrayList(Node.Index) = .empty;
        for (rest) |n| {
            const d = p.data(n);
            const at = p.posOf(n);
            switch (p.tag(n)) {
                .func_decl => if (lifted.isSet(d.lhs)) {
                    try out.append(p.scratch, n);
                    continue;
                },
                .const_decl, .let_decl => if (named.isSet(d.lhs)) {
                    const value: Node.OptionalIndex = if (p.tag(n) == .const_decl)
                        (@as(Node.Index, @fromBackingInt(@intCast(d.rhs)))).toOptional()
                    else
                        @fromBackingInt(@intCast(d.rhs));
                    try out.append(p.scratch, try p.add(.let_decl, at, d.lhs, @backingInt(Node.OptionalIndex.none)));
                    if (value.unwrap()) |v| {
                        const target = try p.ident(@fromBackingInt(@intCast(d.lhs)), at);
                        try kept.append(p.scratch, try p.add(.assign_stmt, at, target.int(), v.int()));
                    }
                    continue;
                },
                else => {},
            }
            try kept.append(p.scratch, n);
        }
        return kept.items;
    }

    /// Every name an `ident` under `n` reads, functions included.
    fn namesIn(p: *Pass, n: Node.Index, into: *std.DynamicBitSetUnmanaged) Error!void {
        var stack: std.ArrayList(Node.Index) = .empty;
        try stack.append(p.scratch, n);
        while (stack.pop()) |x| {
            const d = p.data(x);
            switch (p.tag(x)) {
                .ident => if (d.lhs < into.bit_length) into.set(d.lhs),
                .const_decl, .assign_stmt, .index_get, .assign => {
                    if (p.tag(x) != .const_decl) try stack.append(p.scratch, @fromBackingInt(@intCast(d.lhs)));
                    try stack.append(p.scratch, @fromBackingInt(@intCast(d.rhs)));
                },
                .let_decl, .return_stmt => {
                    const v: Node.OptionalIndex = @fromBackingInt(@intCast(if (p.tag(x) == .let_decl) d.rhs else d.lhs));
                    if (v.unwrap()) |e| try stack.append(p.scratch, e);
                },
                .expr_stmt, .throw_stmt, .spread_property => try stack.append(p.scratch, @fromBackingInt(@intCast(d.lhs))),
                .member, .unary => try stack.append(p.scratch, @fromBackingInt(@intCast(d.lhs))),
                .property => try stack.append(p.scratch, @fromBackingInt(@intCast(d.rhs))),
                .func_decl => try stack.appendSlice(p.scratch, try p.nodesOf(p.func(d.rhs).body())),
                .arrow => try stack.appendSlice(p.scratch, try p.nodesOf(p.func(d.lhs).body())),
                .if_stmt => {
                    const i = p.ifOf(d.rhs);
                    try stack.append(p.scratch, @fromBackingInt(@intCast(d.lhs)));
                    try stack.appendSlice(p.scratch, try p.nodesOf(i.thenBody()));
                    try stack.appendSlice(p.scratch, try p.nodesOf(i.elseBody()));
                },
                .switch_stmt => {
                    try stack.append(p.scratch, @fromBackingInt(@intCast(d.lhs)));
                    try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs)));
                },
                .switch_case => {
                    const t: Node.OptionalIndex = @fromBackingInt(@intCast(d.lhs));
                    if (t.unwrap()) |e| try stack.append(p.scratch, e);
                    try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs)));
                },
                .block_stmt, .while_true => try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs))),
                .try_stmt => {
                    try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs)));
                    try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs + 2)));
                    try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs + 4)));
                },
                .for_of => {
                    try stack.append(p.scratch, @fromBackingInt(@intCast(p.word(d.rhs))));
                    try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs + 1)));
                },
                .call, .new_call => {
                    try stack.append(p.scratch, @fromBackingInt(@intCast(d.lhs)));
                    try stack.appendSlice(p.scratch, try p.nodesOf(p.rangeAt(d.rhs)));
                },
                .object, .array, .template, .sequence => try stack.appendSlice(p.scratch, try p.nodesOf(JsIr.inlineRange(d))),
                .cond => {
                    try stack.append(p.scratch, @fromBackingInt(@intCast(d.lhs)));
                    try stack.append(p.scratch, @fromBackingInt(@intCast(p.word(d.rhs))));
                    try stack.append(p.scratch, @fromBackingInt(@intCast(p.word(d.rhs + 1))));
                },
                .binary => {
                    try stack.append(p.scratch, @fromBackingInt(@intCast(p.word(d.lhs))));
                    try stack.append(p.scratch, @fromBackingInt(@intCast(p.word(d.lhs + 1))));
                },
                else => {},
            }
        }
    }

    // ---- Copies -------------------------------------------------------------

    /// A copy of `list` with fresh nodes throughout, functions included, so
    /// that no node is reachable from two functions — the release passes key
    /// what they decide by node (`Opt.Plan`).
    fn cloneList(p: *Pass, list: []const Node.Index) Error![]Node.Index {
        const out = try p.scratch.alloc(Node.Index, list.len);
        for (out, list) |*o, n| o.* = try p.clone(n);
        return out;
    }

    fn cloneRange(p: *Pass, r: JsIr.SubRange) Error!JsIr.SubRange {
        const copied = try p.cloneList(try p.nodesOf(r));
        return p.b.addRange(copied);
    }

    /// A copy of the function at `at`, whose parameters keep their places:
    /// the copy shares the positions' range, which no pass writes.
    fn cloneFunc(p: *Pass, at: u32) Error!JsIr.ExtraIndex {
        const f = p.func(at);
        const params = try p.b.addNames(try p.namesOf(f.params()));
        const body = try p.cloneRange(f.body());
        return p.b.addRecord(JsIr.Func{
            .params_start = params.start,
            .params_end = params.end,
            .body_start = body.start,
            .body_end = body.end,
            .param_pos_start = f.param_pos_start,
            .param_pos_end = f.param_pos_end,
        });
    }

    fn opt(p: *Pass, raw: u32) Error!u32 {
        const o: Node.OptionalIndex = @fromBackingInt(@intCast(raw));
        const n = o.unwrap() orelse return raw;
        return (try p.clone(n)).int();
    }

    fn clone(p: *Pass, n: Node.Index) Error!Node.Index {
        const d = p.data(n);
        const t = p.tag(n);
        const at = p.posOf(n);
        switch (t) {
            .ident, .field_name, .number, .string, .template_chunk, .regex, .true_lit, .false_lit, .null_lit, .undefined_lit, .global_this, .import_meta_url, .worker_path, .this_lit => return p.add(t, at, d.lhs, d.rhs),
            .break_stmt, .continue_stmt => return p.add(t, at, if (p.renaming) p.labelOf(d.lhs) else d.lhs, d.rhs),
            .const_decl => {
                const copy = try p.add(t, at, d.lhs, (try p.clone(@fromBackingInt(@intCast(d.rhs)))).int());
                if (p.keep) |keep| if (std.mem.indexOfScalar(Node.Index, keep.items, n) != null) try keep.append(p.scratch, copy);
                return copy;
            },
            .property => return p.add(t, at, d.lhs, (try p.clone(@fromBackingInt(@intCast(d.rhs)))).int()),
            .let_decl => return p.add(t, at, d.lhs, try p.opt(d.rhs)),
            .return_stmt => return p.add(t, at, try p.opt(d.lhs), d.rhs),
            .assign_stmt, .index_get, .assign => {
                const lhs = try p.clone(@fromBackingInt(@intCast(d.lhs)));
                const rhs = try p.clone(@fromBackingInt(@intCast(d.rhs)));
                return p.add(t, at, lhs.int(), rhs.int());
            },
            .expr_stmt, .throw_stmt, .spread_property => return p.add(t, at, (try p.clone(@fromBackingInt(@intCast(d.lhs)))).int(), d.rhs),
            .member, .unary => return p.add(t, at, (try p.clone(@fromBackingInt(@intCast(d.lhs)))).int(), d.rhs),
            .func_decl, .gen_decl => return p.add(t, at, d.lhs, @backingInt(try p.cloneFunc(d.rhs))),
            .arrow => return p.add(t, at, @backingInt(try p.cloneFunc(d.lhs)), d.rhs),
            .if_stmt => {
                const i = p.ifOf(d.rhs);
                const cond = try p.clone(@fromBackingInt(@intCast(d.lhs)));
                const then = try p.cloneRange(i.thenBody());
                const otherwise = try p.cloneRange(i.elseBody());
                const record = try p.b.addRecord(JsIr.If{
                    .then_start = then.start,
                    .then_end = then.end,
                    .else_start = otherwise.start,
                    .else_end = otherwise.end,
                });
                return p.add(t, at, cond.int(), @backingInt(record));
            },
            .switch_stmt => {
                const disc = try p.clone(@fromBackingInt(@intCast(d.lhs)));
                const body = try p.cloneRange(p.rangeAt(d.rhs));
                return p.add(t, at, disc.int(), @backingInt(try p.b.addRecord(body)));
            },
            .switch_case => {
                const test_raw = try p.opt(d.lhs);
                const body = try p.cloneRange(p.rangeAt(d.rhs));
                return p.add(t, at, test_raw, @backingInt(try p.b.addRecord(body)));
            },
            .block_stmt, .while_true => {
                if (p.renaming) {
                    const label = try p.declareLabel(d.lhs);
                    defer _ = p.relabel.pop();
                    const body = try p.cloneRange(p.rangeAt(d.rhs));
                    return p.add(t, at, label, @backingInt(try p.b.addRecord(body)));
                }
                const body = try p.cloneRange(p.rangeAt(d.rhs));
                return p.add(t, at, d.lhs, @backingInt(try p.b.addRecord(body)));
            },
            .try_stmt => {
                const body = try p.cloneRange(p.rangeAt(d.rhs));
                const final = try p.cloneRange(p.rangeAt(d.rhs + 2));
                const caught = try p.cloneRange(p.rangeAt(d.rhs + 4));
                const record = try p.b.addRecord(JsIr.Try{
                    .body_start = body.start,
                    .body_end = body.end,
                    .final_start = final.start,
                    .final_end = final.end,
                    .catch_start = caught.start,
                    .catch_end = caught.end,
                    .catch_name = @fromBackingInt(@intCast(p.word(d.rhs + 6))),
                });
                return p.add(t, at, d.lhs, @backingInt(record));
            },
            .for_of => {
                const iterable = try p.clone(@fromBackingInt(@intCast(p.word(d.rhs))));
                const body = try p.cloneRange(p.rangeAt(d.rhs + 1));
                const record = try p.b.addRecord(JsIr.ForOf{ .iterable = iterable, .body_start = body.start, .body_end = body.end });
                return p.add(t, at, d.lhs, @backingInt(record));
            },
            .call, .new_call => {
                const callee = try p.clone(@fromBackingInt(@intCast(d.lhs)));
                const args = try p.cloneRange(p.rangeAt(d.rhs));
                const copy = try p.add(t, at, callee.int(), @backingInt(try p.b.addRecord(args)));
                // A `Js.apply`'s call keeps its mark (`JsIr.Node.host`): §9
                // item 6 reads it on the copy as on the original.
                if (t == .call and p.hostOf(n)) p.b.markHost(copy);
                if (t == .call and p.b.nodes.items(.stores)[n.int()]) p.b.markStores(copy);
                return copy;
            },
            .object, .array, .template, .sequence => {
                const r = try p.cloneRange(JsIr.inlineRange(d));
                return p.add(t, at, @backingInt(r.start), @backingInt(r.end));
            },
            .cond => {
                const test_node = try p.clone(@fromBackingInt(@intCast(d.lhs)));
                const yes = try p.clone(@fromBackingInt(@intCast(p.word(d.rhs))));
                const no = try p.clone(@fromBackingInt(@intCast(p.word(d.rhs + 1))));
                const record = try p.b.addRecord(JsIr.Cond{ .consequent = yes, .alternate = no });
                return p.add(t, at, test_node.int(), @backingInt(record));
            },
            .binary => {
                const left = try p.clone(@fromBackingInt(@intCast(p.word(d.lhs))));
                const right = try p.clone(@fromBackingInt(@intCast(p.word(d.lhs + 1))));
                const record = try p.b.addRecord(JsIr.Binary{ .left = left, .right = right });
                return p.add(t, at, @backingInt(record), d.rhs);
            },
            .import_stmt, .export_stmt => return n,
        }
    }
};
