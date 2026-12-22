#!/usr/bin/env node
// The measurements of research report 110 (the design review of ownership
// checker v2), kept for the checkers that remain after v2 was deleted: what
// each checker costs and what it decides on the real code of the repository.
//
// For each root, `beni dump --stage=ownership --ownership-everywhere` runs
// with `--self-profile`, `--runs` times. The tables give, per root:
//
//   - the lines of the modules that the ownership pass walked;
//   - the best time of the type check (`check` events) and of the pass
//     (`ownership3_module` events), and the lines per second each gives;
//   - with `--mode=check`, what the pass adds to the rest of the run: its
//     time against the wall time of the trace without it;
//   - the verdicts: demands, accepted, rejected, pending.
//
// The roots are those of `bench/ownership-roots.mjs` that are not test
// fixtures: core, the platforms, the examples and the benchmark programs.
// `--roots=all` takes every root (slow), `--roots=<text>` those whose name
// contains the text.
//
// It also gives v3's own table (it reads no block of the checked core, so it
// walks `core/` in each root and its lines are its own), and says, for each
// list write that the checker v1 judged, what v3 says at the same position:
// the ledger's figure, "v3 accepts N of the M list writes v1 judges". v1 is
// deleted; its lines on the real roots, as the last compiler that had it
// printed them, are `bench/ownership-v1-writes.tsv` (root, module,
// position, text, verdict), so the figure is measured against them. A
// root whose sources moved since then compares against stale positions.
//
//     zig build -Doptimize=ReleaseFast -p zig-out/perf   # installs zig-out/perf/bin/beni
//     TMPDIR=<a directory on disk> node bench/ownership-v2-review.mjs [--beni=zig-out/perf/bin/beni] [--runs=5] [--jobs=2] [--roots=real] [--json=<file>]
//
// Timing runs are sequential per root (`--jobs` only spreads roots), so use
// `--jobs=1` for numbers that go into a report.

import { spawn } from "node:child_process";
import { existsSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { o1Roots } from "./ownership-roots.mjs";

const repo = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const args = Object.fromEntries(
  process.argv.slice(2).map((a) => {
    const [k, ...v] = a.replace(/^--/, "").split("=");
    return [k, v.length ? v.join("=") : true];
  }),
);
const beni = resolve(repo, args.beni ?? "zig-out/perf/bin/beni");
const runs = Number(args.runs ?? 5);
const jobs = Number(args.jobs ?? 1);
const which = args.roots ?? "real";
const timeoutMs = Number(args.timeout ?? 120) * 1000;
// `--mode=check` times `beni check --no-cache` in place of the dump: the
// times of a build's own run of the pass. It prints no accounts and no
// verdicts, and it leaves out the roots that only a dump can read (core and
// the platforms).
const mode = args.mode ?? "dump";
const checkers = ["v3"];
const moduleEventOf = { v3: "ownership3_module" };
if (!existsSync(beni)) {
  console.error(`no beni at ${beni}`);
  process.exit(2);
}
const scratch = mkdtempSync(join(tmpdir(), "beni-own2-review-"));
process.on("exit", () => rmSync(scratch, { recursive: true, force: true }));

const isReal = (name) => name === "core" || /^(platforms|examples|bench)\//.test(name);
const dumpOnly = (name) => name === "core" || /^(platforms|tests\/platforms|bench\/schema-prototype)\//.test(name);
const roots = o1Roots(repo, scratch)
  .filter((r) => (which === "all" ? true : which === "real" ? isReal(r.name) : r.name.includes(which)))
  .filter((r) => mode === "dump" || !dumpOnly(r.name));
const command = mode === "check" ? ["check", "--no-cache"] : ["dump", "--stage=ownership"];

function run(argv) {
  return new Promise((done) => {
    const child = spawn(beni, argv, { cwd: repo });
    let out = "";
    let err = "";
    const timer = setTimeout(() => child.kill("SIGKILL"), timeoutMs);
    child.stdout.on("data", (d) => (out += d));
    child.stderr.on("data", (d) => (err += d));
    child.on("close", (code, signal) => {
      clearTimeout(timer);
      done({ code, signal, out, err });
    });
  });
}

const lineCount = new Map();
function linesOf(file) {
  if (!lineCount.has(file)) {
    let n = 0;
    try {
      n = readFileSync(resolve(repo, file), "utf8").split("\n").length - 1;
    } catch {
      n = 0;
    }
    lineCount.set(file, n);
  }
  return lineCount.get(file);
}

/// One trace: the summed duration (ms) of each phase, and the files of the
/// ownership pass's module events.
function readTrace(path, moduleEvent) {
  const events = JSON.parse(readFileSync(path, "utf8")).traceEvents;
  const ms = {};
  const files = new Set();
  const byFile = {};
  let first = Infinity;
  let last = 0;
  for (const e of events) {
    if (e.ph !== "X") continue;
    ms[e.name] = (ms[e.name] ?? 0) + e.dur / 1000;
    first = Math.min(first, e.ts);
    last = Math.max(last, e.ts + e.dur);
    if (e.name === moduleEvent && e.args?.file) {
      files.add(e.args.file);
      byFile[e.args.file] = (byFile[e.args.file] ?? 0) + e.dur / 1000;
    }
  }
  return { ms, files: [...files], byFile, wall_ms: (last - first) / 1000 };
}

/// A dump's verdict totals.
function readDump(text) {
  const d = { demands: 0, accepted: 0, rejected: 0, pending: 0, kinds: {}, causes: {}, limits: [], accounts: [] };
  for (const line of text.split("\n")) {
    let m = line.match(/^total (\d+): accepted (\d+) \(([^)]*)\), pending (\d+), rejected (\d+)/);
    if (m) {
      d.demands += +m[1];
      d.accepted += +m[2];
      d.pending += +m[4];
      d.rejected += +m[5];
      for (const part of m[3].split(/[,;] /)) {
        const k = part.match(/^(\S+) (\d+)$/);
        if (k) d.kinds[k[1]] = (d.kinds[k[1]] ?? 0) + +k[2];
      }
      continue;
    }
    m = line.match(/^cause (\S+) (\d+)/);
    if (m) {
      d.causes[m[1]] = (d.causes[m[1]] ?? 0) + +m[2];
      continue;
    }
    m = line.match(/^\s+limit (\S+): /);
    if (m) {
      d.limits.push(m[1]);
      continue;
    }
    m = line.match(/^\s+account (\S+): source (\d+), baseline (\d+), growth (\d+) of (\d+), total (\d+), continuation (\d+) of (\d+), demands (\d+), walks (\d+), rounds (\d+)/);
    if (m) d.accounts.push({ decl: m[1], source: +m[2], baseline: +m[3], growth: +m[4], total: +m[6], continuation: +m[7], lane: +m[8], demands: +m[9], walks: +m[10], rounds: +m[11] });
  }
  return d;
}

async function measure(root, i) {
  const r = { name: root.name };
  for (const own of checkers) {
    const moduleEvent = moduleEventOf[own];
    let best = null;
    let dump = null;
    for (let k = 0; k < runs; k += 1) {
      const trace = join(scratch, `t-${i}-${own}-${k}.json`);
      const c = await run([...command, "--ownership-everywhere", "--jobs=1", `--self-profile=${trace}`, ...root.argv]);
      if (c.signal !== null || !existsSync(trace)) {
        r[own] = { failed: c.signal ?? `exit ${c.code}: ${c.err.split("\n")[0]}` };
        break;
      }
      const t = readTrace(trace, moduleEvent);
      rmSync(trace, { force: true });
      const own_ms = t.ms[moduleEvent] ?? 0;
      const front_ms = (t.ms.lex ?? 0) + (t.ms.parse ?? 0) + (t.ms.lower ?? 0);
      // The rest of the run: the trace's wall time without the pass (one thread).
      const row = { own_ms, check_ms: t.ms.check ?? 0, front_ms, rest_ms: t.wall_ms - own_ms, files: t.files, byFile: t.byFile };
      if (best === null) best = row;
      else {
        if (row.own_ms < best.own_ms) {
          best.own_ms = row.own_ms;
          best.files = row.files;
          best.byFile = row.byFile;
        }
        best.check_ms = Math.min(best.check_ms, row.check_ms);
        best.front_ms = Math.min(best.front_ms, row.front_ms);
        best.rest_ms = Math.min(best.rest_ms, row.rest_ms);
      }
      dump = c.out;
    }
    if (best === null) continue;
    const lines = best.files.reduce((n, f) => n + linesOf(f), 0);
    r[own] = { ...best, fileList: best.files, files: best.files.length, lines, text: dump, ...readDump(dump) };
  }
  return r;
}

const results = new Array(roots.length);
let next = 0;
async function worker() {
  while (next < roots.length) {
    const i = next++;
    results[i] = await measure(roots[i], i);
    process.stderr.write(`\r${i + 1}/${roots.length} `);
  }
}
await Promise.all(Array.from({ length: jobs }, worker));
process.stderr.write("\n");

const f1 = (x) => x.toFixed(1);
const kls = (lines, ms) => (ms > 0 ? `${Math.round(lines / ms)}k` : "-");
console.log(`beni: ${beni}`);
console.log(`mode: ${mode}; runs per checker: ${runs} (best time of each phase); roots: ${roots.length} (${which})\n`);
// Each checker's time, and with `--mode=dump` its verdicts.
const head = checkers.map((c) => `${c} lines | ${c} ms | ${c} lines/s`).join(" | ");
console.log(`| root | type check ms | ${head} |`);
console.log("|---|---:|" + checkers.map(() => "---:|---:|---:|").join(""));
const sum = { check: 0 };
for (const c of checkers) sum[c] = { lines: 0, ms: 0 };
for (const r of results) {
  const bad = checkers.filter((c) => !r[c] || r[c].failed);
  if (bad.length) {
    console.log(`| ${r.name} | failed: ${bad.map((c) => `${c} ${r[c]?.failed ?? "no run"}`).join("; ")} |`);
    continue;
  }
  const check = Math.min(...checkers.map((c) => r[c].check_ms));
  console.log(`| ${r.name} | ${f1(check)} | ${checkers.map((c) => `${r[c].lines} | ${f1(r[c].own_ms)} | ${kls(r[c].lines, r[c].own_ms)}`).join(" | ")} |`);
  sum.check += check;
  for (const c of checkers) {
    sum[c].lines += r[c].lines;
    sum[c].ms += r[c].own_ms;
  }
}
console.log(`| **all** | ${f1(sum.check)} | ${checkers.map((c) => `${sum[c].lines} | ${f1(sum[c].ms)} | ${kls(sum[c].lines, sum[c].ms)}`).join(" | ")} |`);

if (mode === "check") {
  const adds = (d) => `+${Math.round((100 * d.own_ms) / d.rest_ms)} %`;
  console.log("\nWhat the pass adds to the rest of the run (the trace's wall time without the pass):\n");
  console.log(`| root | rest of the run ms | ${checkers.map((c) => `${c} adds`).join(" | ")} |`);
  console.log("|---|---:|" + checkers.map(() => "---:|").join(""));
  for (const r of results) {
    if (checkers.some((c) => !r[c] || r[c].failed)) continue;
    console.log(`| ${r.name} | ${f1(Math.min(...checkers.map((c) => r[c].rest_ms)))} | ${checkers.map((c) => adds(r[c])).join(" | ")} |`);
  }
}

if (mode === "dump") {
  console.log(`\n| root | ${checkers.map((c) => `${c} demands | ${c} accepted | ${c} rejected | ${c} pending`).join(" | ")} |`);
  console.log("|---|" + checkers.map(() => "---:|---:|---:|---:|").join(""));
  const tot = Object.fromEntries(checkers.map((c) => [c, [0, 0, 0, 0]]));
  const row = (d) => [d.demands, d.accepted, d.rejected, d.pending];
  for (const r of results) {
    if (checkers.some((c) => !r[c] || r[c].failed)) continue;
    console.log(`| ${r.name} | ${checkers.map((c) => row(r[c]).join(" | ")).join(" | ")} |`);
    for (const c of checkers) row(r[c]).forEach((v, k) => (tot[c][k] += v));
  }
  console.log(`| **all** | ${checkers.map((c) => tot[c].join(" | ")).join(" | ")} |`);
}

// The step 0 prototype (research report 111).
if (mode === "dump") {
  console.log("\n## The step 0 prototype (`--ownership=v3`)\n");
  console.log("| root | v3 lines | v3 ms | v3 lines/s | v3 demands | v3 accepted | v3 rejected | v3 causes |");
  console.log("|---|---:|---:|---:|---:|---:|---:|---|");
  const t3 = { lines: 0, ms: 0, d: 0, a: 0, r: 0, check: 0 };
  for (const r of results) {
    if (!r.v3 || r.v3.failed) {
      console.log(`| ${r.name} | failed: ${r.v3?.failed ?? "no run"} |`);
      continue;
    }
    const causes = Object.entries(r.v3.causes).map(([k, v]) => `${k} ${v}`).join(", ");
    console.log(`| ${r.name} | ${r.v3.lines} | ${f1(r.v3.own_ms)} | ${kls(r.v3.lines, r.v3.own_ms)} | ${r.v3.demands} | ${r.v3.accepted} | ${r.v3.rejected} | ${causes} |`);
    t3.lines += r.v3.lines;
    t3.ms += r.v3.own_ms;
    t3.d += r.v3.demands;
    t3.a += r.v3.accepted;
    t3.r += r.v3.rejected;
    t3.check += r.v3.check_ms;
  }
  console.log(`| **all** | ${t3.lines} | ${f1(t3.ms)} | ${kls(t3.lines, t3.ms)} | ${t3.d} | ${t3.a} | ${t3.r} | |`);
  console.log(`\nv3's own run type-checks \`core/\` in each root: its type check takes ${f1(t3.check)} ms for the ${t3.lines} lines (${kls(t3.lines, t3.check)} lines/s).`);

  // What v3 says at each list write that v1 judged: a line of v1's report
  // that is no record update, by module and position (the frozen file).
  const frozen = new Map();
  for (const row of readFileSync(resolve(repo, "bench/ownership-v1-writes.tsv"), "utf8").split("\n")) {
    if (!row) continue;
    const [root, mod, pos, text, rest] = row.split("\t");
    if (!frozen.has(root)) frozen.set(root, new Map());
    const mods = frozen.get(root);
    if (!mods.has(mod)) mods.set(mod, []);
    const m = rest.match(/^(accepted|rejected|pending)(.*)$/);
    mods.get(mod).push({ pos, text, verdict: m[1], rest: m[2] });
  }
  const parse = (text) => {
    const mods = new Map();
    let cur = null;
    for (const line of text.split("\n")) {
      let m = line.match(/^module (\S+)/);
      if (m) {
        cur = [];
        mods.set(m[1], cur);
        continue;
      }
      m = line.match(/^\s+(\d+:\d+) (.*): (accepted|rejected|pending)(.*)$/);
      if (m && cur) cur.push({ pos: m[1], text: m[2], verdict: m[3], rest: m[4] });
    }
    return mods;
  };
  const tally = { v1: 0, accepted: 0, refused: 0, none: 0, extra: 0 };
  const byGround = {};
  const rows = [];
  for (const r of results) {
    if (!r.v3 || r.v3.failed) continue;
    const a = frozen.get(r.name) ?? new Map();
    const b = parse(r.v3.text);
    const seen = new Set();
    for (const [mod, lines] of a) {
      const o = b.get(mod) ?? [];
      for (const l of lines) {
        if (l.text.startsWith("update ")) continue;
        tally.v1 += 1;
        // Several lines at one position (the entry judges each model location
        // there): the v3 line with the same text, when there is one.
        const atPos = o.filter((x) => x.pos === l.pos);
        const same = atPos.filter((x) => x.text === l.text);
        const at = same.length !== 0 ? same : atPos;
        const st = at.length === 0 ? "none" : at.some((x) => x.verdict !== "accepted") ? "refused" : "accepted";
        tally[st] += 1;
        const ground = (l.rest.match(/^ (\S+)/) ?? [])[1];
        byGround[ground] ??= { accepted: 0, refused: 0, none: 0 };
        byGround[ground][st] += 1;
        if (st !== "accepted") rows.push(`- ${st}: ${r.name} ${mod} ${l.pos} \`${l.text}\` (v1: ${l.rest.trim()})` + at.filter((x) => x.verdict !== "accepted").slice(0, 1).map((x) => `; v3: ${x.rest.trim()}`).join(""));
        for (const x of atPos) seen.add(`${mod} ${x.pos}`);
      }
    }
    for (const [mod, lines] of b) for (const l of lines) {
      if (l.verdict === "accepted" || seen.has(`${mod} ${l.pos}`)) continue;
      tally.extra += 1;
      rows.push(`- more: ${r.name} ${mod} ${l.pos} \`${l.text}\`: ${l.rest.trim()}`);
    }
  }
  console.log(`\nThe list writes that v1 judges: ${tally.v1}. At the same position v3 accepts ${tally.accepted}, refuses ${tally.refused} and has no line for ${tally.none}. Refusals of v3 at a position with no line of v1: ${tally.extra}.`);
  console.log(`By v1's ground: ${Object.entries(byGround).map(([k, v]) => `${k} ${v.accepted} of ${v.accepted + v.refused + v.none}`).join(", ")}.`);
  for (const row of rows) console.log(row);
}

for (const r of results) for (const c of checkers) if (r[c]) delete r[c].text;
if (args.json) writeFileSync(resolve(args.json), JSON.stringify(results, null, 1));
