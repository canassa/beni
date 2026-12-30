
// ---- throwaway profiler (lane plan428) ----
pub const PTop = enum(u8) { @TOPS@ };
pub const PLeaf = enum(u8) { @LEAVES@ };
const n_top = @typeInfo(PTop).@"enum".field_names.len;
const n_leaf = @typeInfo(PLeaf).@"enum".field_names.len;
pub threadlocal var prof_units: [n_top][n_leaf]u64 = @splat(@splat(0));
pub threadlocal var prof_ticks: [n_top][n_leaf]u64 = @splat(@splat(0));
pub threadlocal var prof_calls: [n_leaf]u64 = @splat(0);
pub threadlocal var prof_cnt: [16]u64 = @splat(0);
pub threadlocal var prof_frame: [16]u64 = @splat(0);
pub threadlocal var prof_top: PTop = .step;
pub threadlocal var prof_leaf: PLeaf = .self;
pub threadlocal var prof_last: u64 = 0;
fn rdtsc() u64 {
    var lo: u32 = undefined;
    var hi: u32 = undefined;
    asm volatile ("rdtsc"
        : [lo] "={eax}" (lo),
          [hi] "={edx}" (hi),
    );
    return (@as(u64, hi) << 32) | lo;
}
const PG = struct {
    top: PTop,
    leaf: PLeaf,
    fn end(g: PG) void {
        profSwitch(g.top, g.leaf);
    }
};
fn profSwitch(t: PTop, l: PLeaf) void {
    const now = rdtsc();
    if (prof_last != 0) prof_ticks[@intFromEnum(prof_top)][@intFromEnum(prof_leaf)] +%= now -% prof_last;
    prof_last = now;
    prof_top = t;
    prof_leaf = l;
}
fn profTop(t: PTop) PG {
    const g: PG = .{ .top = prof_top, .leaf = prof_leaf };
    profSwitch(t, .self);
    return g;
}
fn profLeaf(l: PLeaf) PG {
    const g: PG = .{ .top = prof_top, .leaf = prof_leaf };
    prof_calls[@intFromEnum(l)] += 1;
    profSwitch(prof_top, l);
    return g;
}
fn profFrame(f: *Frame) void {
    if (f.atoms.items.len < prof_frame[0]) return;
    prof_frame = .{ f.atoms.items.len, f.rsegs.items.len, f.rseg_atoms.items.len, f.ctxs.items.len, f.rents.items.len, f.roots.items.len, f.demands.items.len, f.uses.items.len, f.nodes.items.len, f.whole_buf.items.len, f.leaf_buf.items.len, f.join_buf.items.len, f.rseg_kids.items.len, f.rseg_ctxs.items.len, f.m.steps, 0 };
}
pub fn profDump() void {
    profSwitch(prof_top, prof_leaf);
    var tot: u64 = 0;
    for (prof_units) |r| for (r) |x| {
        tot +%= x;
    };
    if (tot < 100000) return;
    var tt: u64 = 0;
    for (prof_ticks) |r| for (r) |x| {
        tt +%= x;
    };
    std.debug.print("PROF total units={d} ticks={d}\n", .{ tot, tt });
    for (0..n_top) |t| for (0..n_leaf) |l| {
        const u = prof_units[t][l];
        const k = prof_ticks[t][l];
        if (u == 0 and k < tt / 1000) continue;
        std.debug.print("PROF {s} {s} units={d} ticks={d}\n", .{ @tagName(@as(PTop, @enumFromInt(t))), @tagName(@as(PLeaf, @enumFromInt(l))), u, k });
    };
    for (0..n_leaf) |l| std.debug.print("PCALLS {s} {d}\n", .{ @tagName(@as(PLeaf, @enumFromInt(l))), prof_calls[l] });
    std.debug.print("PCNT closure_calls={d} closure_atoms={d} listpart_atoms={d} whole_hits={d} whole_hit_atoms={d} pairs_walked={d} pairs_floor_tested={d}\n", .{ prof_cnt[0], prof_cnt[1], prof_cnt[2], prof_cnt[3], prof_cnt[4], prof_cnt[5], prof_cnt[6] });
    const p = prof_frame;
    std.debug.print("PFRAME atoms={d} rsegs={d} rseg_atoms={d} ctxs={d} rents={d} roots={d} demands={d} uses={d} nodes={d} whole_buf={d} leaf_buf={d} join_buf={d} rseg_kids={d} rseg_ctxs={d} steps_at_finish={d}\n", .{ p[0], p[1], p[2], p[3], p[4], p[5], p[6], p[7], p[8], p[9], p[10], p[11], p[12], p[13], p[14] });
    prof_units = @splat(@splat(0));
    prof_ticks = @splat(@splat(0));
    prof_calls = @splat(0);
    prof_cnt = @splat(0);
    prof_frame = @splat(0);
    prof_last = 0;
}
