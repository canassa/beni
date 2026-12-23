#!/usr/bin/env node
// Ownership everywhere — the measurement of `ownership-checker.md` §30.2, as a
// script instead of an uncommitted patch (§30.7, slice O0).
//
// Every program of the corpus, the examples and the bench apps is checked
// under the hidden, test-only `--ownership-everywhere` flag: every platform
// enforces as `"lists": "in-place"` does, and every program constructor has
// the direct entry row. The first table counts programs, not demands, per
// row of §30.2; the second gives each rejected program's causes, read from
// `dump --stage=ownership` under the same flag; the third is the pass's
// cost, whole process, `--jobs=1 --no-cache`, best of 7.
//
//     zig build -Doptimize=ReleaseFast
//     node bench/ownership-everywhere.mjs [--beni=zig-out/bin/beni] [--jobs=N] [--runs=7] [--no-cost | --cost-only]
//
// Each `check` writes cache entries into a fresh directory of its own, as a
// default run would: the summary-block crash of §30.2 only showed when a
// run wrote them. A crash is a program whose `check` dies by a signal or
// exits with neither 0 nor 1; it is counted apart from the rejections.
//
// About a minute on a quiet 16-core machine, most of it the cost table.
//
// `--diff=<a>,<b>` (`ownership-v2.md` §7.2) is the whole-corpus verdict diff
// instead: every root of O1's audit (`bench/ownership-roots.mjs`) is dumped under
// `--ownership=<a>` and `--ownership=<b>` (`v1` or `v3`, hidden flags), with
// the same rows as the tables, and the verdict lines are compared per
// demand: `(root, module, line:col, operation and base)`, a repeat at one
// position counted apart. It prints the three lists: the demands with the
// same verdict, those `<b>` accepts where `<a>` refused, and those `<b>`
// refuses where `<a>` accepted; and a fourth, the demands only one side
// reports, which a checker that drops or invents a demand fills. It exits 1
// when any of the last three lists is not empty or a root was not dumped.
// `--diff=v1,v1` is the diff's own control: every demand the same. A side
// whose checker is not built stops the diff with exit 2.
//
//     node bench/ownership-everywhere.mjs --diff=v1,v3 [--beni=…] [--jobs=N] [--same]
//
// `--same` lists the lines of the first list as well; by default it is
// counted.

import { spawn, spawnSync } from "node:child_process";
import { cpSync, existsSync, mkdtempSync, readdirSync, readFileSync, rmSync, statSync } from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join, relative, resolve } from "node:path";
import { fileURLToPath } from "node:url";
import { availableParallelism } from "node:os";
import { o1Roots, teaPlatform } from "./ownership-roots.mjs";

const repo = resolve(dirname(fileURLToPath(import.meta.url)), "..");
const args = Object.fromEntries(
  process.argv.slice(2).map((a) => {
    const [k, v] = a.replace(/^--/, "").split("=");
    return [k, v ?? true];
  }),
);
const beni = resolve(repo, args.beni ?? "zig-out/bin/beni");
const jobs = Number(args.jobs ?? Math.max(1, availableParallelism() - 2));
const runs = Number(args.runs ?? 7);
if (!existsSync(beni)) {
  console.error(`no beni at ${beni}: zig build -Doptimize=ReleaseFast`);
  process.exit(2);
}
const scratch = mkdtempSync(join(tmpdir(), "beni-own-everywhere-"));
process.on("exit", () => rmSync(scratch, { recursive: true, force: true }));

// ---- the programs -----------------------------------------------------------

const corpus = join(repo, "tests/corpus");
const isDir = (p) => statSync(p).isDirectory();

/// The `.beni` files of a project, its own platform (`platform/`) left out.
function sources(dir, top = true) {
  const out = [];
  for (const e of readdirSync(dir, { withFileTypes: true })) {
    const p = join(dir, e.name);
    if (e.isDirectory()) {
      if (!(top && e.name.startsWith("platform"))) out.push(...sources(p, false));
    } else if (e.name.endsWith(".beni")) out.push(p);
  }
  return out.sort();
}

/// One program: a file, or a project directory checked from its root. A
/// project with a platform of its own is checked on it, as the corpus
/// builds it: `platform/` when present, otherwise `fallback`.
function program(row, path, fallback) {
  const name = relative(repo, path);
  if (!isDir(path)) return { row, name, platform: fallback, paths: [path], root: [] };
  const own = existsSync(join(path, "platform")) ? join(path, "platform") : null;
  // A page that drives a program kept outside the corpus names its sources
  // (`_expected.sources`, `tests/corpus/README.md`): that program is checked.
  // A file of several directories is one program whose files are copied
  // together, each at its path below its directory, as the corpus does.
  const named = join(path, "_expected.sources");
  const listed = existsSync(named) ? readFileSync(named, "utf8").split("\n").map((l) => l.trim()).filter(Boolean) : [];
  let dir = path;
  if (listed.length === 1) dir = join(repo, listed[0]);
  else if (listed.length > 1) {
    dir = mkdtempSync(join(scratch, "sources-"));
    for (const l of listed) cpSync(join(repo, l), dir, { recursive: true });
  }
  return { row, name, platform: own ?? fallback, paths: sources(dir), root: [`--root=${dir}`], dir };
}

/// Every file and project directly under `dir`, but the subdirectories in `skip`.
function programs(row, dir, platform, skip = []) {
  return readdirSync(dir)
    .filter((n) => !skip.includes(n) && (n.endsWith(".beni") || isDir(join(dir, n))))
    .sort()
    .map((n) => program(row, join(dir, n), platform));
}

const page = join(repo, "tests/platforms/page");
/// The platform an example's `beni.json` builds it for.
const examplePlatform = (n) => JSON.parse(readFileSync(join(repo, "examples", n, "beni.json"), "utf8")).build.platform;
/// Whether a shipped platform's chain edits lists in place: its first `"lists"` down the chain (§28.2).
function inPlace(name) {
  const m = JSON.parse(readFileSync(join(repo, "platforms", name, "beni.json"), "utf8"));
  if (m.lists !== undefined) return m.lists === "in-place";
  return (m.platforms ?? []).some(inPlace);
}
const browser = join(corpus, "browser");
const all = [
  ...programs("run/ (files and projects)", join(corpus, "run"), "node"),
  ...programs("browser/ top level and OwnPlatform", browser, page, ["dom", "tea", "inline"]),
  ...programs("browser/dom/", join(browser, "dom"), "browser"),
  // Written for `browser-tea`, read on `browser-inline` but for `teaOnly`'s
  // (`ownership-checker.md` §28.10, amended 2026-12-10).
  ...programs("browser/tea/", join(browser, "tea"), "browser-tea").map((p) => ({ ...p, platform: p.platform === "browser-tea" ? teaPlatform(p.name) : p.platform })),
  // `browser-inline`'s pages and its application goldens; `build/bad/inline/`
  // is left out, since its projects are refused on purpose.
  ...programs("browser/inline/", join(browser, "inline"), "browser-inline"),
  ...programs("emit/inline/", join(corpus, "emit/inline"), "browser-inline"),
  ...programs("emit/release/inline/", join(corpus, "emit/release/inline"), "browser-inline"),
  // Each example on the platform its `beni.json` names.
  ...["bike-wars", "conduit", "sternhalma"].map((n) => program("examples/", join(repo, "examples", n, "src"), examplePlatform(n))),
  // The bench apps are written for `browser-tea`: read on `browser-inline`.
  ...["NoEditing", "NoRouting", "NoStorage", "Sandbox"].map((n) =>
    program("bench/ apps", join(repo, "bench/todomvc/apps/beni", `${n}.beni`), teaPlatform(`bench/todomvc/apps/beni/${n}.beni`)),
  ),
  ...["beni/Main.beni", "micro/beni/Components", "micro/beni/Helpers", "micro/beni/Inline"].map((n) =>
    program("bench/ apps", join(repo, "bench/ui/apps", n), teaPlatform(`bench/ui/apps/${n}`)),
  ),
  program("bench/ apps", join(repo, "bench/jfb/frameworks/keyed/beni-tea/src"), teaPlatform("bench/jfb/frameworks/keyed/beni-tea/src")),
  program("bench/corpus", join(repo, "bench/corpus"), "node"),
];

// ---- running them -----------------------------------------------------------

function run(argv) {
  return new Promise((done) => {
    const child = spawn(beni, argv, { cwd: repo });
    let out = "";
    let err = "";
    child.stdout.on("data", (d) => (out += d));
    child.stderr.on("data", (d) => (err += d));
    child.on("close", (code, signal) => done({ code, signal, out, err }));
  });
}

const ownershipCodes = new Set([
  "list_still_used",
  "top_level_list_changed",
  "list_may_be_shared",
  "view_changes_model",
  "record_still_used",
  "top_level_record_changed",
  "record_may_be_shared",
]);
let next = 0;

async function measure(p, i) {
  const platform = `--platform=${p.platform}`;
  const cache = `--cache-dir=${join(scratch, String(i))}`;
  const c = await run(["check", "--ownership-everywhere", "--diagnostics=json", platform, cache, ...p.root, ...p.paths]);
  p.crashed = c.signal !== null || (c.code !== 0 && c.code !== 1);
  if (p.crashed) {
    p.why = c.signal ?? `exit ${c.code}: ${c.err.split("\n")[0]}`;
    return;
  }
  let diags = [];
  try {
    diags = c.err.trim() ? JSON.parse(c.err) : [];
  } catch {
    p.why = `unreadable diagnostics: ${c.err.slice(0, 200)}`;
  }
  const errors = diags.filter((d) => d.severity === "error");
  p.codes = errors.filter((d) => ownershipCodes.has(d.code)).map((d) => d.code);
  p.other = errors.filter((d) => !ownershipCodes.has(d.code)).map((d) => d.code);
  p.rejected = p.codes.length > 0;
  if (!p.rejected) return;
  // The causes, under the same rows (§9's report, one line per demand).
  const d = await run(["dump", "--stage=ownership", "--ownership-everywhere", platform, ...p.root, p.dir ?? p.paths[0]]);
  p.lines = d.out
    .split("\n")
    .map((l) => l.match(/^\s+(\d+:\d+) (.*): (rejected ([\w-]+)|pending)(.*)$/))
    .filter(Boolean)
    .map((m) => ({ at: m[1], op: m[2], cause: m[4] ?? "pending", approx: /\(approx\)$/.test(m[5]) }));
}

async function worker() {
  while (next < all.length) {
    const i = next++;
    await measure(all[i], i);
  }
}
// ---- the whole-corpus verdict diff (`ownership-v2.md` §7.2) -----------------

/// One dump's demands, one each: keyed by `module\tline:col\tdemand\t#k`,
/// the demand being its operation and base as the line writes them and `k`
/// counting the lines at one position that write the same demand. Each is
/// whether it refused (rejected or pending), and its line.
function verdicts(out) {
  const at = new Map();
  let module = "";
  for (const line of out.split("\n")) {
    const header = line.match(/^module (\S+)/);
    if (header) {
      module = header[1];
      continue;
    }
    const m = line.match(/^\s+(\d+:\d+) (.*?): (accepted|rejected|pending)\b(.*)$/);
    if (!m) continue;
    // One demand however each checker spells it: v1 names a call of a
    // summarised declaration `call X`, v2 the worded `X`; a call base is
    // `<call>` or `<call X>`.
    const demand = m[2].replace(/^call /, "").replace(/<call[^>]*>/g, "<call>");
    let k = 0;
    while (at.has(`${module}\t${m[1]}\t${demand}\t#${k}`)) k++;
    at.set(`${module}\t${m[1]}\t${demand}\t#${k}`, { refused: m[3] !== "accepted", verdict: m[3], demand, line: line.trim() });
  }
  return at;
}

/// The declarations a dump says it did not check (a construct not built, a
/// limit): per module, the line spans of their `unchecked` lines.
function unchecked(out) {
  const spans = new Map();
  let module = "";
  for (const line of out.split("\n")) {
    const header = line.match(/^module (\S+)/);
    if (header) {
      module = header[1];
      continue;
    }
    const m = line.match(/^\s+unchecked (.*): lines (\d+)-(\d+)/);
    if (!m) continue;
    if (!spans.has(module)) spans.set(module, []);
    spans.get(module).push({ name: m[1], from: Number(m[2]), to: Number(m[3]) });
  }
  return spans;
}

/// The known, justified differences, one per line, `<root> <module>
/// <line:col>  <why>`: `tests/blackbox/ownership-v2-known.txt`, the v1/v2
/// parity list, went with v2, so none is known until such a file is written.
function known() {
  const path = join(repo, "tests/blackbox/ownership-v2-known.txt");
  const out = new Map();
  if (!existsSync(path)) return out;
  for (const line of readFileSync(path, "utf8").split("\n")) {
    const t = line.trim();
    if (!t || t.startsWith("#")) continue;
    const [key, why] = t.split(/\s{2,}/);
    out.set(key, why ?? "");
  }
  return out;
}

/// Every root the diff dumps: O1's audit roots (`bench/ownership-roots.mjs`)
/// and every ownership fixture, refused lines included.
const diffRoots = () => o1Roots(repo, scratch, { allOwnership: true });

async function diff(sides) {
  const roots = diffRoots();
  // A side whose checker is not built has nothing to compare: asked once,
  // before any root is dumped.
  for (const side of sides) {
    const probe = await run(["dump", "--stage=ownership", "--ownership-everywhere", `--ownership=${side}`, ...roots[0].argv]);
    if (probe.code === 2 && /is not built yet/.test(probe.err)) {
      console.error(`--ownership=${side}: ${probe.err.trim()}`);
      process.exit(2);
    }
  }
  const dumped = sides.map(() => new Array(roots.length));
  let at = 0;
  const work = async () => {
    while (at < roots.length) {
      const i = at++;
      for (const [s, side] of sides.entries()) {
        dumped[s][i] = await run(["dump", "--stage=ownership", "--ownership-everywhere", `--ownership=${side}`, ...roots[i].argv]);
      }
    }
  };
  await Promise.all(Array.from({ length: jobs }, work));

  const allowed = known();
  const used = new Set();
  const failed = [];
  const same = [];
  const accepts = [];
  const refuses = [];
  const notBuilt = [];
  const updates = [];
  const oneSided = [];
  const explained = [];
  for (const [i, root] of roots.entries()) {
    const [a, b] = dumped.map((d) => d[i]);
    const bad = [a, b].map((r, s) => (r.code === 0 ? null : `${sides[s]}: ${r.signal ?? `exit ${r.code}`} ${r.err.split("\n")[0]}`)).filter(Boolean);
    if (bad.length) {
      failed.push(`${root.name}: ${bad.join("; ")}`);
      continue;
    }
    const va = verdicts(a.out);
    const vb = verdicts(b.out);
    const skipped = [unchecked(a.out), unchecked(b.out)];
    for (const key of [...new Set([...va.keys(), ...vb.keys()])].sort()) {
      const x = va.get(key);
      const y = vb.get(key);
      // The occurrence (`#k`) tells apart two alike demands at one position.
      const [module, pos, , occurrence] = key.split("\t");
      const where = `${root.name} ${module} ${pos} ${occurrence}`;
      const row = { where, a: x ? [x.line] : [], b: y ? [y.line] : [] };
      const line = Number(pos.split(":")[0]);
      // A demand only one side reports, in a declaration the other did not
      // check: counted and listed, never silent.
      const missing = !x ? 0 : !y ? 1 : -1;
      if (missing >= 0) {
        const span = (skipped[missing].get(module) ?? []).find((s) => s.from <= line && line <= s.to);
        if (span) {
          notBuilt.push({ ...row, why: `${sides[missing]} did not check ${span.name}` });
          continue;
        }
      }
      // v1's record-update demands (`update …`): v2 makes none, since an
      // in-place record update is a later slice and the emitter copies
      // (`ownership-v2.md` §2.11.5). Counted apart, by demand kind only.
      if (missing >= 0 && sides[missing] === "v2" && sides[1 - missing] === "v1" && (x ?? y).demand.startsWith("update ")) {
        updates.push(row);
        continue;
      }
      const differs = missing >= 0 || x.refused !== y.refused;
      // A known difference names the demand and both verdicts, so it
      // excuses that one difference and no other at the position.
      const full = `${where} :: ${(x ?? y).demand} :: ${x ? x.verdict : "absent"} :: ${y ? y.verdict : "absent"}`;
      if (differs && allowed.has(full)) {
        used.add(full);
        explained.push({ ...row, why: allowed.get(full) });
        continue;
      }
      if (missing >= 0) oneSided.push(row);
      else if (x.refused === y.refused) same.push(row);
      else if (x.refused) accepts.push(row);
      else refuses.push(row);
    }
  }
  const [a, b] = sides;
  const show = (rows, title, lines) => {
    console.log(`\n## ${title}: ${rows.length}\n`);
    if (!lines) return;
    for (const r of rows) {
      console.log(`- ${r.where}${r.why ? ` (${r.why})` : ""}`);
      for (const l of r.a) console.log(`    ${a}: ${l}`);
      for (const l of r.b) console.log(`    ${b}: ${l}`);
      if (r.a.length === 0) console.log(`    ${a}: (no demand)`);
      if (r.b.length === 0) console.log(`    ${b}: (no demand)`);
    }
  };
  console.log(`# Ownership verdicts, --ownership=${a} against --ownership=${b}: ${roots.length} roots`);
  show(same, "The same verdict", !!args.same);
  show(accepts, `${b} accepts where ${a} refused`, true);
  show(refuses, `${b} refuses where ${a} accepted`, true);
  show(oneSided, "Demands only one side reports, in a declaration both checked", true);
  show(explained, "Known differences (tests/blackbox/ownership-v2-known.txt)", true);
  show(notBuilt, "Demands in a declaration one side did not check", !!args.unchecked);
  show(updates, "v1's record-update demands, which v2 does not make (ownership-v2.md §2.11.5)", false);
  const stale = [...allowed.keys()].filter((k) => !used.has(k));
  if (stale.length) {
    console.log(`\n## Known differences that no longer occur: ${stale.length}\n`);
    for (const k of stale) console.log(`- ${k}`);
  }
  if (failed.length) {
    console.log(`\n## Roots not dumped: ${failed.length}\n`);
    for (const f of failed) console.log(`- ${f}`);
  }
  return failed.length || accepts.length || refuses.length || oneSided.length || stale.length ? 1 : 0;
}
if (args.diff) {
  const sides = String(args.diff).split(",");
  if (sides.length !== 2 || !sides.every((s) => s === "v1" || s === "v3")) {
    console.error("--diff takes two checkers, each v1 or v3: --diff=v1,v3");
    process.exit(2);
  }
  process.exit(await diff(sides));
}

if (!args["cost-only"]) {
  await Promise.all(Array.from({ length: jobs }, worker));

  // ---- the platforms' own modules and core (§28.7) ------------------------------

  const modules = [];
  for (const [what, argv] of [
    ["core", ["core"]],
    // Every shipped platform.
    ...readdirSync(join(repo, "platforms"))
      .filter((p) => existsSync(join(repo, "platforms", p, "beni.json")))
      .sort()
      .map((p) => [p, [`--platform=${p}`, `platforms/${p}`]]),
  ]) {
    const r = await run(["dump", "--stage=ownership", "--ownership-totals", "--ownership-everywhere", ...argv]);
    const total = r.out.match(/^total (\d+): .* pending (\d+), rejected (\d+)$/m);
    modules.push({ what, demands: total ? +total[1] : null, pending: total ? +total[2] : null, rejected: total ? +total[3] : null, crashed: r.signal !== null || r.code !== 0 });
  }

  // ---- the tables ---------------------------------------------------------------

  const rows = [...new Set(all.map((p) => p.row))];
  console.log("## Programs rejected under `--ownership-everywhere`\n");
  console.log("| What | Platform | Programs | Rejected | Crashed | Other errors |");
  console.log("|---|---|---:|---:|---:|---:|");
  for (const row of rows) {
    const ps = all.filter((p) => p.row === row);
    const platforms = [...new Set(ps.map((p) => (p.platform.startsWith("/") ? (p.platform === page ? "tests/platforms/page" : "own") : p.platform)))].join(", ");
    const n = (f) => ps.filter(f).length;
    console.log(`| \`${row}\` | ${platforms} | ${ps.length} | **${n((p) => p.rejected)}** | ${n((p) => p.crashed)} | ${n((p) => p.other?.length)} |`);
  }
  const rejected = all.filter((p) => p.rejected);
  const n = (f) => all.filter(f).length;
  console.log(`\n**${n((p) => p.rejected)} of ${all.length} programs rejected; ${n((p) => p.crashed)} crashed.**\n`);

  console.log("| Module set | Demands | Pending | Rejected |");
  console.log("|---|---:|---:|---:|");
  for (const m of modules) console.log(`| ${m.what} | ${m.crashed ? "crash" : m.demands} | ${m.pending ?? "—"} | ${m.rejected ?? "—"} |`);

  console.log("\n## Rejected programs, by cause\n");
  console.log("A line's cause is its report's (`later-use`, `top-level`, `escaped`, `need`, …), `~` when approximate.\n");
  console.log("| Program | Platform | Lines | Causes |");
  console.log("|---|---|---:|---|");
  const byCause = new Map();
  for (const p of rejected) {
    const causes = new Map();
    for (const l of p.lines ?? []) {
      const key = (l.approx ? "~" : "") + l.cause;
      causes.set(key, (causes.get(key) ?? 0) + 1);
    }
    for (const k of causes.keys()) byCause.set(k, (byCause.get(k) ?? 0) + 1);
    const shown = [...causes].map(([k, v]) => `${k} ${v}`).join(", ");
    console.log(`| \`${p.name}\` | ${p.platform.startsWith("/") ? "own" : p.platform} | ${p.lines?.length ?? "?"} | ${shown} |`);
  }
  console.log("\n| Cause | Programs |");
  console.log("|---|---:|");
  for (const [k, v] of [...byCause].sort()) console.log(`| ${k} | ${v} |`);

  for (const p of all.filter((p) => p.crashed || p.other?.length)) {
    console.log(`\n- \`${p.name}\` on ${p.platform}: ${p.crashed ? `crashed (${p.why})` : `other errors: ${[...new Set(p.other)].join(", ")}`}`);
  }
}

// ---- the cost (§30.2, *Cost*) -------------------------------------------------

if (!args["no-cost"]) {
  const best = (argv) => {
    let min = Infinity;
    for (let i = 0; i < runs; i++) {
      const t = process.hrtime.bigint();
      const r = spawnSync(beni, argv, { cwd: repo });
      const ms = Number(process.hrtime.bigint() - t) / 1e6;
      if (r.status !== 0 && r.status !== 1) return NaN;
      min = Math.min(min, ms);
    }
    return min;
  };
  // Each example on the platform its `beni.json` names; where that edits
  // lists in place, the pass already runs, so the row is "as today".
  const cases = [
    ["Conduit", examplePlatform("conduit"), "examples/conduit/src", !inPlace(examplePlatform("conduit"))],
    ["Bike Wars", examplePlatform("bike-wars"), "examples/bike-wars/src", !inPlace(examplePlatform("bike-wars"))],
    ["`bench/corpus`", "node", "bench/corpus", true],
  ];
  console.log(`\n## Cost: whole process, \`--jobs=1 --no-cache\`, best of ${runs}\n`);
  console.log("| Program | Platform | Without | With the pass | Change |");
  console.log("|---|---|---:|---:|---:|");
  for (const [name, platform, path, both] of cases) {
    const base = ["check", "--jobs=1", "--no-cache", `--platform=${platform}`, path];
    const without = both ? best(base) : NaN;
    // On an in-place platform the pass already runs: "as today", no flag.
    const withPass = best(both ? [...base.slice(0, 1), "--ownership-everywhere", ...base.slice(1)] : base);
    const change = both ? `+${Math.round((withPass / without - 1) * 100)} %` : "—";
    console.log(`| ${name} | ${platform}${both ? "" : ", as today"} | ${both ? `${without.toFixed(0)} ms` : "—"} | ${withPass.toFixed(0)} ms | ${change} |`);
  }
}
