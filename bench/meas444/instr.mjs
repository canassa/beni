// instr.mjs <Frame.zig> <Enforce.zig>: throwaway profiler of units and time by scope.
import fs from "node:fs";
const [fz, ez] = process.argv.slice(2);
const tops = { finishDemands: "pairs", demand: "demand", otherReaches: "other", otherLeaves: "other", applyAt: "apply",
  versionOf: "version", recordOf: "record", listOf: "record", deriveLinearSplit: "dup", finish: "finish",
  expandSrcs: "srcs", answerSrcs: "srcs" };
const leaves = ["meetRun","uniqueTailIn","uniqueThinIn","uniqueJoinIn","fewIn","leafKeep","copyAtoms","rootLeaves",
  "leavesOwnWalk","leavesOwn","argLeaves","useSettled","useReaches","runReaches","rootReach","atomsReach",
  "atomsReachIndexed","indexWrite","reach","reachWalk","floorApart","overlapIndexed","overlapWrite","dropRun","runOld",
  "escapeOnly","oldNames","pairedLeaves","atPositions","writeTops","allLeaves","leaves"];
const out = []; const done = new Set();
for (const line of fs.readFileSync(fz, "utf8").split("\n")) {
  out.push(line);
  const m = line.match(/^(pub |noinline |inline )?fn (\w+)\(f: \*(const )?Frame.*\{$/);
  if (!m) continue;
  const name = m[2];
  if (done.has(name)) continue;
  if (name in tops) { out.push(`    const prof_g = profTop(.${tops[name]}); defer prof_g.end();`); done.add(name); }
  else if (leaves.includes(name)) { out.push(`    const prof_g = profLeaf(.${name}); defer prof_g.end();`); done.add(name); }
  if (name === "finish") out.push("    profFrame(f);");
}
const missing = [...Object.keys(tops), ...leaves].filter((x) => !done.has(x));
console.error("missing", missing);
let txt = out.join("\n");
const rep = (a, b) => { if (!txt.includes(a)) throw new Error("no: " + a); txt = txt.split(a).join(b); };
rep("_ = try f.allLeaves(v, &own);\n            return f.atomsReach(own.items, w);",
  "{ const pc = profTop(.listpart); defer pc.end(); _ = try f.allLeaves(v, &own); }\n            prof_cnt[2] += own.items.len;\n            return f.atomsReach(own.items, w);");
rep("_ = try f.allLeaves(v, &own);\n                return f.atomsReach(own.items, w);",
  "{ const pc = profTop(.closure); defer pc.end(); _ = try f.allLeaves(v, &own); }\n                prof_cnt[0] += 1; prof_cnt[1] += own.items.len;\n                return f.atomsReach(own.items, w);");
let a = "                _ = f.charge(hit[1]);\n                try out.appendSlice(f.gpa, f.whole_buf.items[hit[0]..][0..hit[1]]);";
rep(a, "                prof_cnt[3] += 1; prof_cnt[4] += hit[1];\n" + a);
a = "    m.steps += Check.call_units;\n    m.module_units +|= Check.call_units;";
rep(a, a + "\n    prof_units[@intFromEnum(prof_top)][@intFromEnum(prof_leaf)] +%= Check.call_units;");
a = "    m.steps +|= n;\n    m.module_units +|= n;";
rep(a, a + "\n    prof_units[@intFromEnum(prof_top)][@intFromEnum(prof_leaf)] +%= n;");
a = "                        break :blk try f.useReaches(u, ws);";
rep(a, "                        prof_cnt[5] += 1;\n" + a);
a = "                if (try f.floorApart(u, &tops.?)) {";
rep(a, "                prof_cnt[6] += 1;\n" + a);
const leafnames = ["self", ...leaves];
const topnames = ["step", ...[...new Set(Object.values(tops))].sort(), "closure", "listpart"];
txt += fs.readFileSync(new URL("./prof-tail.zig", import.meta.url), "utf8")
  .replace("@TOPS@", topnames.join(", ")).replace("@LEAVES@", leafnames.join(", "));
fs.writeFileSync(fz, txt);
let e = fs.readFileSync(ez, "utf8");
a = "    defer session.profile.end(tid, token, .ownership_module, @backingInt(session.graph.moduleFile(m)), 0);";
if (!e.includes(a)) throw new Error("enforce");
e = e.replace(a, a + '\n    defer @import("Frame.zig").profDump();');
fs.writeFileSync(ez, e);
