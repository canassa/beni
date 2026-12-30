
// The pieces of a list that is not `atoms` whose segments the counting
// reader knows: a copy of an entry's run (`copyAtoms`), its transform, and a
// meeting with an arm of a `case` after it. A piece is read only where the
// list still holds, at its place, the entry's atoms through its transform
// (checked atom by atom), so a piece that a later edit, cut or keep moved is
// read flat.
const CrPiece = struct { at: u32, len: u32, seg: u32, start: u32, tf: Tf };
threadlocal var cr_pieces: std.AutoHashMapUnmanaged(usize, std.ArrayList(CrPiece)) = .empty;

fn crPiece(f: *const Frame, out: *const std.ArrayList(Atom), at: u32, src: u32, start: u32, len: u32, via: u32, via_path: u32, via_e: u32) void {
    if (!f.segsOn() or len == 0) return;
    const seg = f.rentSeg(src);
    if (seg == none or f.rsegs.items[seg].len != len) return;
    var op: Tf = .{};
    if (via != none) {
        op.put(.via, 0b11, .{ via, via_path, via_e });
        op.put(.via2, 0b11, .{ via, via_e, 0 });
    }
    const gpa = std.heap.page_allocator;
    const g = cr_pieces.getOrPut(gpa, @intFromPtr(out)) catch @panic("oom");
    if (!g.found_existing) g.value_ptr.* = .empty;
    const l = g.value_ptr;
    while (l.items.len != 0 and l.items[l.items.len - 1].at + l.items[l.items.len - 1].len > at) _ = l.pop();
    l.append(gpa, .{ .at = at, .len = len, .seg = seg, .start = start, .tf = op }) catch @panic("oom");
}

fn crMet(f: *const Frame, out: *const std.ArrayList(Atom), before: usize, ctx: u32) void {
    const l = cr_pieces.getPtr(@intFromPtr(out)) orelse return;
    const arm = f.caseArm(ctx);
    for (l.items) |*p| {
        if (p.at + p.len <= before) continue;
        if (p.at < before or !arm) {
            p.seg = none;
            continue;
        }
        p.tf = tfThen(p.tf, meetTf(ctx));
    }
}

/// A reading by reader `r` of `scratch`: the valid pieces as one `cat`, the
/// rest read flat.
fn crScratch(f: *const Frame, r: CR, w: []const Atom) void {
    const run = f.scratch.items;
    const st = &cr_stat[@intFromEnum(r)];
    st.readings += 1;
    st.flat_atoms += run.len;
    st.max_flat = @max(st.max_flat, run.len);
    cr_local.clearRetainingCapacity();
    var covered: u64 = 0;
    var v: u64 = 0;
    if (cr_pieces.getPtr(@intFromPtr(&f.scratch))) |l| for (l.items) |p| {
        if (p.seg == none or p.at + p.len > run.len) continue;
        const ok = for (0..p.len) |i| {
            var a = f.atoms.items[p.start + i];
            tfApply(&p.tf, &a);
            if (!atomEql(a, run[p.at + i])) break false;
        } else true;
        if (!ok) continue;
        covered += p.len;
        v += crWalk(f, r, p.seg, p.tf, w);
    };
    st.covered_atoms += covered;
    st.leaf_atoms += run.len - covered;
    st.noseg_atoms += run.len - covered;
    if (covered == 0) st.noseg += 1;
    st.visits += v;
    st.max_visits = @max(st.max_visits, v);
}
