// cr.mjs <Frame.zig>: the counting reader's hooks (lane meas444, measurement only).
import fs from "node:fs";
const p = process.argv[2];
let t = fs.readFileSync(p, "utf8");
const rep = (a, b) => { if (t.split(a).length !== 2) throw new Error("not once: " + a.slice(0, 100)); t = t.replace(a, b); };

// The query of the later-read test and of the operand tests: the write and
// the facts of the frame that the tests read (kernel §8.1 item 5).
const qkey = (w) => `.{ @intFromPtr(${w}.ptr), ${w}.len, f.judge_at, f.judge_ctx, @intFromBool(f.judge_probe) | (@as(u64, @intFromBool(f.ctx_filter)) << 1), f.skip_answer, @intFromPtr(f.judge_set.ptr), @intFromPtr(f) }`;

// 1. The keep functions of `applyAt`'s answers: `uniqueThin` and `uniqueTail`
// of a run of `atoms`, under `applyAt` or its answers' sources.
rep(`fn uniqueTail(f: *Frame, list: *std.ArrayList(Atom), from: usize) Error!void {
    if (list.items.len - from < 2) return;
    const s = try f.segBefore(list, from);`,
`fn uniqueTail(f: *Frame, list: *std.ArrayList(Atom), from: usize) Error!void {
    if (list.items.len - from < 2) return;
    const s = try f.segBefore(list, from);
    crKeep(f, list, from, s);`);
rep(`fn uniqueThin(f: *Frame, list: *std.ArrayList(Atom), from: usize) Error!void {
    if (list.items.len - from < 2) return;
    const s = try f.segBefore(list, from);`,
`fn uniqueThin(f: *Frame, list: *std.ArrayList(Atom), from: usize) Error!void {
    if (list.items.len - from < 2) return;
    const s = try f.segBefore(list, from);
    crKeep(f, list, from, s);`);

// 2. The write set of \`demand\`: the write's atoms once \`uniqueTail\` kept them.
rep(`    const wn: u32 = @intCast(f.atoms.items.len - w);
    // The atoms of a demand stay in the list of atoms.`,
`    const wn: u32 = @intCast(f.atoms.items.len - w);
    if (f.segsOn() and f.m.loc.no_fill == 0) {
        crScope(.write_set, .{ @intFromPtr(f), 0, 0, 0, 0, 0, 0, 0 });
        crRead(f, .write_set, crPartAt(f, w, f.atoms.items.len), .{}, wn, &.{});
    }
    // The atoms of a demand stay in the list of atoms.`);

// 3. The operand tests: the atoms of each operand that \`otherReaches\` looks
// up in the write's index (\`atomsReach\` of \`scratch\`).
rep(`            continue;
        }
        if (f.atomsReach(f.scratch.items, ws)) return true;
`, `            continue;
        }
        if (f.segsOn()) {
            crScope(.operand, ${qkey("ws")});
            crScratch(f, .operand, ws);
        }
        if (f.atomsReach(f.scratch.items, ws)) return true;
`);

// 4. The later-read test: a run of an entry that \`atomsReach\` reads.
rep(`    if (try f.runOld(root, re, run)) return f.charge(1);
    return f.atomsReach(run, w);`,
`    if (try f.runOld(root, re, run)) return f.charge(1);
    if (f.quiet_n == 0) {
        crScope(.later, ${qkey("w")});
        const i = f.roots.items[root].ent + re;
        crRead(f, .later, if (ent.readLen() == ent.len) f.rentSeg(i) else none, .{}, run.len, w);
    }
    return f.atomsReach(run, w);`);

// The pieces of scratch lists: a copy of an entry's run (\`copyAtoms\`), and
// a meeting of a part with an arm of a \`case\`.
rep(`    if (src != none and out == &f.atoms) try f.segCopied(at, src, start, len, via, via_path, via_e);`,
`    if (src != none and out != &f.atoms) crPiece(f, out, at, src, start, len, via, via_path, via_e);
    if (src != none and out == &f.atoms) try f.segCopied(at, src, start, len, via, via_path, via_e);`);
rep(`    if (out != &f.atoms) return f.meetRun(out.items[before..], ctx);`,
`    if (out != &f.atoms) {
        crMet(f, out, before, ctx);
        return f.meetRun(out.items[before..], ctx);
    }`);

rep("fn profFrame(f: *Frame) void {\n", "fn profFrame(f: *Frame) void {\n    crFrameEnd();\n");
rep("fn tick(f: *Frame) bool {\n", "noinline fn tick(f: *Frame) bool {\n    crSite(@returnAddress(), Check.call_units);\n");
rep("fn charge(f: *const Frame, n: u64) bool {\n", "noinline fn charge(f: *const Frame, n: u64) bool {\n    if (!f.m.steps_over) crSite(@returnAddress(), n);\n");
rep("fn chargeStop(f: *const Frame, n: u64) bool {\n", "inline fn chargeStop(f: *const Frame, n: u64) bool {\n");
rep("fn chargeIn(f: *const Frame, room: *u64, n: u64) bool {\n", "inline fn chargeIn(f: *const Frame, room: *u64, n: u64) bool {\n");
t += fs.readFileSync(new URL("./cr-tail.zig", import.meta.url), "utf8");
t += fs.readFileSync(new URL("./cr-pieces.zig", import.meta.url), "utf8");
t = t.replace("    prof_units = @splat(@splat(0));\n    prof_ticks = @splat(@splat(0));\n    prof_calls = @splat(0);\n    prof_cnt = @splat(0);\n    prof_frame = @splat(0);\n    prof_last = 0;\n}",
  "    crDump();\n    prof_units = @splat(@splat(0));\n    prof_ticks = @splat(@splat(0));\n    prof_calls = @splat(0);\n    prof_cnt = @splat(0);\n    prof_frame = @splat(0);\n    prof_last = 0;\n}");
if (!t.includes("    crDump();\n")) throw new Error("dump");
t = t.replace("    crDump();\n", "    crDump();\n    crSitesDump();\n");
fs.writeFileSync(p, t);
