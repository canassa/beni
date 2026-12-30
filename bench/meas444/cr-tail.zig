
// ---- counting reader (lane meas444, #3351; measurement only, no verdict reads it) ----
//
// For a reading of a run by one of the readers below, the (segment,
// residual) pairs that a reader of segments (kernel §8.1 item 5, with item
// 5 amended) visits, and how many of them a memo answers. It reads the
// segments and the query; it counts no unit and changes no state that a
// verdict, a unit or a segment reads.
pub const CR = enum(u8) { keep_apply, operand, write_set, later, later_walk };
const n_cr = @typeInfo(CR).@"enum".field_names.len;
const CrStat = struct {
    readings: u64 = 0,
    noseg: u64 = 0,
    noseg_atoms: u64 = 0,
    flat_atoms: u64 = 0,
    covered_atoms: u64 = 0,
    visits: u64 = 0,
    hits_in: u64 = 0,
    hits_scope: u64 = 0,
    leaf_atoms: u64 = 0,
    stops: u64 = 0,
    kept_flat: u64 = 0,
    kept_flat_atoms: u64 = 0,
    part_flat: u64 = 0,
    part_flat_atoms: u64 = 0,
    max_visits: u64 = 0,
    max_flat: u64 = 0,
    residuals: u64 = 0,
    scopes: u64 = 0,
    // visits of the readings of the last tenth of the lines (by time)
    by_kind: [5]u64 = @splat(0),
};
pub threadlocal var cr_stat: [n_cr]CrStat = @splat(.{});
const CrMemo = struct {
    scope: [8]u64 = @splat(0),
    seen: std.AutoHashMapUnmanaged(u64, void) = .empty,
    res: std.AutoHashMapUnmanaged([16]u32, u32) = .empty,
    arms: std.AutoHashMapUnmanaged(u32, u32) = .empty,
    arm_ids: std.AutoHashMapUnmanaged(u64, u32) = .empty,
};
threadlocal var cr_memo: [n_cr]CrMemo = @splat(.{});
threadlocal var cr_local: std.AutoHashMapUnmanaged(u64, void) = .empty;
threadlocal var cr_stack: std.ArrayList(struct { u32, Tf }) = .empty;

/// A new scope of reader `r`'s memo where `key` differs from the last.
fn crScope(r: CR, key: [8]u64) void {
    const m = &cr_memo[@intFromEnum(r)];
    if (std.mem.eql(u64, &m.scope, &key) and m.seen.count() != 0) return;
    m.scope = key;
    m.seen.clearRetainingCapacity();
    m.res.clearRetainingCapacity();
    m.arms.clearRetainingCapacity();
    m.arm_ids.clearRetainingCapacity();
    cr_stat[@intFromEnum(r)].scopes += 1;
}

/// The query's answer for arm `a` as a last or a filled first arm (kernel
/// §8.1, *Item 5, amended*): `judgeCompat(a)` and `pairWith(a, y)` for the
/// write's atoms, interned by value.
fn crArm(f: *const Frame, r: CR, a: u32, w: []const Atom) u32 {
    if (!f.ctx_filter) return 1;
    const m = &cr_memo[@intFromEnum(r)];
    if (m.arms.get(a)) |id| return id;
    var h: u64 = if (f.judge_ctx == none or f.judgeCompat(a)) 0x1234 else 0x9876;
    for (w) |y| h = std.math.rotl(u64, h ^ @as(u64, @intFromBool(f.pairWith(a, y))), 5) *% 0x9E3779B97F4A7C15;
    const got = m.arm_ids.getOrPut(std.heap.page_allocator, h) catch @panic("oom");
    if (!got.found_existing) got.value_ptr.* = @intCast(m.arm_ids.count() + 1);
    m.arms.put(std.heap.page_allocator, a, got.value_ptr.*) catch @panic("oom");
    return got.value_ptr.*;
}

fn crOld(f: *const Frame, t: u32) u32 {
    return if (t != none and (f.judge_at == none or f.judge_at <= t)) 1 else 2;
}

/// The residual of transform `t` for reader `r`, by value (kernel §8.1
/// item 5, as amended): what the reader reads of the overwritten fields.
fn crResidual(f: *const Frame, r: CR, t: *const Tf, w: []const Atom) u32 {
    var k: [16]u32 = @splat(0);
    switch (r) {
        .later, .later_walk, .operand => {
            // `isOld` reads `dead` (and `ren` while a probe is judged), as
            // old or not for the write; `overlap` reads `pos`; `atomLive`
            // and `pairLive` read the two arms, as answers of the query.
            for (0..2) |ci| {
                const c: u1 = @intCast(ci);
                if (t.has(.dead, c)) k[ci] = crOld(f, t.dead[c]);
                if (f.judge_probe and t.has(.ren, c)) k[2 + ci] = if (f.judge_at <= t.ren[c] and t.ren[c] != none) 1 else 2;
                if (t.has(.pos, c)) k[4 + ci] = t.pos[c] +% 1;
                if (t.has(.first, c)) k[6 + ci] = crArm(f, r, t.first[c], w);
                if (t.has(.last, c)) k[8 + ci] = crArm(f, r, t.last[c], w);
            }
        },
        .write_set => {
            // The write's atoms are compared by root, entry, path and `pos`,
            // and their arms with the reads' (`pairLive`): no time, no `via`.
            for (0..2) |ci| {
                const c: u1 = @intCast(ci);
                if (t.has(.pos, c)) k[ci] = t.pos[c] +% 1;
                if (t.has(.first, c)) k[2 + ci] = t.first[c] +% 1;
                if (t.has(.last, c)) k[4 + ci] = t.last[c] +% 1;
            }
        },
        .keep_apply => {
            // A keep function reads every field of a name (`nameKey`) and
            // its times (`nameCovers`): the whole transform.
            for (0..2) |ci| {
                const c: u1 = @intCast(ci);
                if (t.has(.dead, c)) k[ci] = t.dead[c] +% 1;
                if (t.has(.ren, c)) k[2 + ci] = t.ren[c] +% 1;
                if (t.has(.via, c)) k[4 + ci] = @truncate(std.hash.Wyhash.hash(0, std.mem.asBytes(&t.via[c])) | 1);
                if (t.has(.via2, c)) k[6 + ci] = @truncate(std.hash.Wyhash.hash(1, std.mem.asBytes(&t.via2[c])) | 1);
                if (t.has(.pos, c)) k[8 + ci] = t.pos[c] +% 1;
                if (t.has(.first, c)) k[10 + ci] = t.first[c] +% 1;
                if (t.has(.last, c)) k[12 + ci] = t.last[c] +% 1;
            }
        },
    }
    const m = &cr_memo[@intFromEnum(r)];
    const got = m.res.getOrPut(std.heap.page_allocator, k) catch @panic("oom");
    if (!got.found_existing) {
        got.value_ptr.* = @intCast(m.res.count());
        cr_stat[@intFromEnum(r)].residuals += 1;
    }
    return got.value_ptr.*;
}

/// Whether a reader of a holder answers no for a segment under `t` at once:
/// every atom it holds is stamped old for the write (kernel §8.1 item 5).
fn crStop(f: *const Frame, r: CR, t: *const Tf, s: RunSeg) bool {
    if (r == .write_set or r == .keep_apply) return false;
    if (f.judge_probe) return false;
    if (!t.has(.dead, 0) or crOld(f, t.dead[0]) != 1) return false;
    if (s.sum.zero == .none) return true;
    return t.has(.dead, 1) and crOld(f, t.dead[1]) == 1;
}

/// A reading by reader `r` of the run whose segment is `seg0` (under the
/// transform `tf0`), whose flat reading reads `flat` atoms.
fn crRead(f: *const Frame, r: CR, seg0: u32, tf0: Tf, flat: u64, w: []const Atom) void {
    const st = &cr_stat[@intFromEnum(r)];
    st.readings += 1;
    st.flat_atoms += flat;
    st.max_flat = @max(st.max_flat, flat);
    if (seg0 == none) {
        st.noseg += 1;
        st.noseg_atoms += flat;
        return;
    }
    st.covered_atoms += flat;
    cr_local.clearRetainingCapacity();
    const v = crWalk(f, r, seg0, tf0, w);
    st.visits += v;
    st.max_visits = @max(st.max_visits, v);
}

/// The visits of a walk of segment `seg0` under `tf0`, with the reading's
/// own set of what it visited (`cr_local`) and the scope's memo.
fn crWalk(f: *const Frame, r: CR, seg0: u32, tf0: Tf, w: []const Atom) u64 {
    const st = &cr_stat[@intFromEnum(r)];
    const m = &cr_memo[@intFromEnum(r)];
    const gpa = std.heap.page_allocator;
    cr_stack.clearRetainingCapacity();
    cr_stack.append(gpa, .{ seg0, tf0 }) catch @panic("oom");
    const fp: u64 = @intFromPtr(f);
    var v: u64 = 0;
    while (cr_stack.pop()) |top| {
        const s, const tf = top;
        const res = crResidual(f, r, &tf, w);
        const key = (fp *% 0x9E3779B97F4A7C15) ^ (@as(u64, s) << 24) ^ @as(u64, res);
        if (cr_local.contains(key)) {
            st.hits_in += 1;
            continue;
        }
        cr_local.put(gpa, key, {}) catch @panic("oom");
        const g = m.seen.getOrPut(gpa, key) catch @panic("oom");
        if (g.found_existing) {
            st.hits_scope += 1;
            continue;
        }
        v += 1;
        const x = f.rsegs.items[s];
        st.by_kind[@backingInt(x.kind)] += 1;
        if (crStop(f, r, &tf, x)) {
            st.stops += 1;
            continue;
        }
        switch (x.kind) {
            .flat => st.leaf_atoms += x.len,
            .map => cr_stack.append(gpa, .{ x.a, tfThen(f.rseg_tfs.items[x.b], tf) }) catch @panic("oom"),
            .cat => {
                var i = x.b;
                while (i > 0) {
                    i -= 1;
                    cr_stack.append(gpa, .{ f.rseg_kids.items[x.a + i], tf }) catch @panic("oom");
                }
            },
            .kept => {
                // Rule C: a test of a holder and a write's index read past a
                // kept segment; a keep function, only where no via fill and
                // no via2 is above it (fact 3); else it reads ⟦kept⟧.
                const via_above = tf.has(.via, 0) or tf.has(.via, 1) or tf.has(.via2, 0) or tf.has(.via2, 1);
                if (r == .keep_apply and via_above) {
                    st.kept_flat += 1;
                    st.kept_flat_atoms += x.len;
                    st.leaf_atoms += x.len;
                } else cr_stack.append(gpa, .{ x.a, tf }) catch @panic("oom");
            },
            .part => {
                // A part of a kept segment is a part of ⟦kept⟧: read flat.
                // A part of another kind: its segment, read whole (an upper
                // bound of the visits).
                if (f.rsegs.items[x.a].kind == .kept) {
                    st.part_flat += 1;
                    st.part_flat_atoms += x.len;
                    st.leaf_atoms += x.len;
                } else cr_stack.append(gpa, .{ x.a, tf }) catch @panic("oom");
            },
        }
    }
    return v;
}

/// The segment of `atoms[start..end]` where one part of `rseg_parts` is
/// that run, else `none`. Changes nothing.
fn crPartAt(f: *const Frame, start: usize, end: usize) u32 {
    var i = f.rseg_parts.items.len;
    while (i > 0) {
        i -= 1;
        const p = f.rseg_parts.items[i];
        if (p.start == start and p.end == end) return p.seg;
        if (p.end <= start) break;
    }
    return none;
}

fn crDump() void {
    for (0..n_cr) |i| {
        const s = cr_stat[i];
        if (s.readings == 0) continue;
        std.debug.print("PCR {s} readings={d} noseg={d} noseg_atoms={d} flat_atoms={d} covered_atoms={d} visits={d} hits_in={d} hits_scope={d} leaf_atoms={d} stops={d} kept_flat={d} kept_flat_atoms={d} part_flat={d} part_flat_atoms={d} max_visits={d} max_flat={d} residuals={d} scopes={d} k_flat={d} k_map={d} k_cat={d} k_kept={d} k_part={d}\n", .{ @tagName(@as(CR, @enumFromInt(i))), s.readings, s.noseg, s.noseg_atoms, s.flat_atoms, s.covered_atoms, s.visits, s.hits_in, s.hits_scope, s.leaf_atoms, s.stops, s.kept_flat, s.kept_flat_atoms, s.part_flat, s.part_flat_atoms, s.max_visits, s.max_flat, s.residuals, s.scopes, s.by_kind[0], s.by_kind[1], s.by_kind[2], s.by_kind[3], s.by_kind[4] });
    }
    cr_stat = @splat(.{});
}

/// The keep functions of `applyAt`'s answers: a keep of a run of `atoms`
/// under `applyAt` or its answers' sources, whose segment is `s`.
fn crKeep(f: *const Frame, list: *const std.ArrayList(Atom), from: usize, s: u32) void {
    if (list != &f.atoms or !f.segsOn()) return;
    if (prof_top != .apply and prof_top != .srcs) return;
    crScope(.keep_apply, .{ @intFromPtr(f), 0, 0, 0, 0, 0, 0, 0 });
    crRead(f, .keep_apply, s, .{}, list.items.len - from, &.{});
}

/// A frame's walk is over: the memos of the frame go.
fn crFrameEnd() void {
    for (&cr_memo) |*m| m.scope = @splat(std.math.maxInt(u64));
}

// The callers' own work by the place that counts it: the units that a scope
// counts outside each named function (`self`), by return address.
threadlocal var cr_sites: std.AutoHashMapUnmanaged([2]u64, u64) = .empty;
fn crSite(pc: usize, n: u64) void {
    if (prof_leaf != .self) return;
    const g = cr_sites.getOrPut(std.heap.page_allocator, .{ @intFromEnum(prof_top), pc }) catch @panic("oom");
    if (!g.found_existing) g.value_ptr.* = 0;
    g.value_ptr.* += n;
}
fn crSitesDump() void {
    std.debug.print("PBASE profDump={x}\n", .{@intFromPtr(&profDump)});
    var it = cr_sites.iterator();
    while (it.next()) |e| {
        if (e.value_ptr.* < 20000) continue;
        std.debug.print("PSITE {s} {x} {d}\n", .{ @tagName(@as(PTop, @enumFromInt(e.key_ptr.*[0]))), e.key_ptr.*[1], e.value_ptr.* });
    }
    cr_sites.clearRetainingCapacity();
}
