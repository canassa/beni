// run.mjs: build each generated program two times, run both, and compare.
//
//   node bench/ownership-sweeps/run.mjs --beni=<beni> [--mode=sanitize|both] [--jobs=N] [--tmp=<dir>] [--tag=<name>] [--shard=K/N]
//     [--budget=<s>] [--huge-budget=<s>] <outdir>
//
// `--shard=K/N` judges only the programs at positions K, K+N, K+2N, … of the LIST (counted from 0), so N
// runs with K = 0 to N-1 judge each program once (`.github/workflows/sweep.yml`).
// <outdir> is a directory that a generator of this folder wrote (it has a LIST). The first build is a plain
// build: it enforces (every chain but `browser`'s `dom` does, `backend.md` §4, amended 2026-12-23), and it
// writes every list, `Dict` and `Set` write the checker accepted in place, and on a chain whose lowering
// writes records in place (`inline`) the records the checker accepted (the amendment's item 3: there is no
// copying build of a program on such a chain any more, and `--lists-in-place` went). The second build has
// `--records-in-place --sanitize-lists`, which enforces list and record demands on any chain: each accepted
// write copies and poisons, and an identity compare an in-place write would change traps. It is the
// reference: a stale read traps there (TRAP), and the plain run, in place, must print what it prints (DIFF).
// When a `node` program's plain build is accepted and only that second build refuses (`--records-in-place`: a
// record update read later), the plain run is judged against the run of a copying build (`copynode`, as
// `oracle.mjs` makes it) in place of the sanitised run; the verdict then ends with `norec` (#3230).
// `--mode=both` also builds the program under `--release`, in place as every build is, so the release
// optimiser is inside the oracle (research report 141): a release fault is RIPTRAP or RIPDIFF when every
// other leg passes, judged against the plain development run (else the line ends with `rip=<verdict>`).
// The fifth leg, the build users get: with `--mode=both`, a program on a platform of its own (`PLATFORM`)
// whose shipped chain writes records in place (its first markup `lowering` is `inline`, `Lowering.arm_fields`:
// `browser-inline`'s pages) is built four more times with no ownership flag, as `beni build` builds it for
// a user (records written in place where the checker accepted, `src/js/Emit.zig`'s `records_checked_plain`):
// in development cold and warm (two builds on one `--cache-dir`), and under `--release` with the cache and
// with `--no-cache`. The platform of this leg is the REAL `platforms/<name>`. A copy of a platform outside
// `platforms/` (the blind rounds' `browser-inline` copy) is not what a user runs, so a page judged on a copy is
// built here on the real platform whose name its manifest `name` carries (`shippedPlatform`), and each run is
// judged against the plain development run (which the release run already matched). A blind round that judges pages on a copy gets this leg from `--mode=both` and needs no script of
// its own. A fault there is SHTRAP or SHDIFF (development, cold), SHWTRAP or SHWDIFF (warm) or RSHTRAP or
// RSHDIFF (release) when every other leg passes, and SHFAIL, SHWFAIL or RSHFAIL when that build fails where the
// checked builds passed (code reader CR15's U3: no leg built that mode before).
// Each program gets one verdict: SAME (accepted, same output), REFUSED (with its
// first code and position), LIMIT, TRAP (the checked build throws: a stale read), DIFF (another output),
// CRASH (the compiler fails, or a run of a program the checker accepted stops on an error JavaScript itself
// raises — a `ReferenceError`, a `TypeError`, a `SyntaxError` — in any leg: `CRASH run <leg> <error>`; a
// program has no runtime errors, CLAUDE.md rule 9, so that is a fault of the compiler, never the program's
// own; a release build of an accepted program that stops with `INTERNAL ERROR`, panics or dies is `RIPCRASH`), PLAINFAIL
// (the generated program does not build), BOTHFAIL (both runs fail on the program's own defect — `Debug.todo`,
// a defect's crash screen —, and what they printed agrees once the stack frames and the output directories are
// set aside; it differs: DIFF, #2605), SLOW (a build took longer than its budget, below: a failing verdict of
// its own), TIMEOUT (a run reached its time limit). The results
// go to <outdir>.txt (<outdir>.<mode>.txt for another mode), one line for each program (<outdir>.<tag>.txt with `--tag`, to keep the
// results of two compilers apart). A rerun skips the programs that have a line.
// Last, a tally by verdict and by the program's last name part (`live`, `kept`, `dead`, …), and one by verdict
// alone, each with the lines and the distinct programs (`distinct.mjs`): a dead twin reads nothing after the
// write, so a refusal of it is a precision loss, and a TRAP or DIFF of any program is a soundness hole.
//
// Build time. Every build of a program has a budget: `--budget` seconds (10 by default, set for the ReleaseSafe
// beni the sweeps use), or `--huge-budget` seconds (300 by default) for a program its generator made huge on
// purpose, which says so with a file `HUGE` in the program's directory; nothing else tells the two apart. A
// program one of whose builds took longer than its budget is SLOW, never a pass: a compiler that takes a minute
// to build a page of 500 lines has a fault, though no output is wrong (#3237). Its legs are still judged: the
// verdict is `SLOW <leg>-build <ms>ms <what the legs found>` (the leg: `plain`, `checked`, `copy`, `release`,
// `sh`, `shw`, `rsh` or `rshc`; the first build over the budget), or the legs' fault first, then
// ` slow=<leg>-build <ms>ms`. A build is stopped at 120 s (at the budget when that is larger, and at
// `--huge-budget` for a `HUGE` program), and then the verdict is `SLOW <leg>-build stopped at <ms>ms`. The
// slowest build of each program goes to <results>.ms, one line `<program> <ms> <leg>` for each program judged.
//
// Run time. Every run has 20 s. A run that reaches it is TIMEOUT, no fault of its own (`oracle.mjs` judges the
// program again), except a release or shipped run that reaches it where the plain development run took less than
// 10 s: that build hangs, RIPHANG, SHHANG, SHWHANG or RSHHANG.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { clock, unclocked } from './clock.mjs';
import { diagnosticsOf, firstError, internalCodes, limitCodes, refusalCodes, where } from './diagnostics.mjs';
import { programHash, Tally } from './distinct.mjs';
import { normalize } from './normal-form.mjs';

const opt = Object.fromEntries(process.argv.slice(2).filter((a) => a.startsWith('--')).map((a) => {
  const [k, v] = a.slice(2).split('=');
  return [k, v ?? 'true'];
}));
const dir = process.argv.slice(2).find((a) => !a.startsWith('--'));
if (!dir || !opt.beni) {
  console.error('usage: node bench/ownership-sweeps/run.mjs --beni=<beni> [--jobs=N] [--tmp=<dir>] <outdir>');
  process.exit(2);
}
const beni = path.resolve(opt.beni);
const jobs = Number(opt.jobs ?? Math.max(1, os.cpus().length >> 1));
const tmpRoot = path.resolve(opt.tmp ?? os.tmpdir());
// The copying oracle of a `node` program that only `--records-in-place` refuses (#3230): the `node` platform with
// `"copyingOracle": true`, as `oracle.mjs` writes it (only a platform under a `tests/platforms/` directory may say
// it), made once, under --tmp, the first time it is needed.
let copynodeDir = null;
function copynode() {
  if (copynodeDir) return copynodeDir;
  fs.mkdirSync(tmpRoot, { recursive: true });
  const d = path.join(fs.mkdtempSync(path.join(tmpRoot, 'copynode-')), 'tests/platforms/copynode');
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'beni.json'), `${JSON.stringify({
    platform: true,
    name: 'copynode',
    copyingOracle: true,
    platforms: ['node'],
    program: 'Node.Program',
    reexports: ['Html', 'Html.Markdown', 'Node', 'Io', 'Random', 'ChildProcess', 'WebSocket', 'Http.Server', 'Ssr', 'Prerender'],
  }, null, 2)}\n`);
  copynodeDir = d;
  return d;
}
const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const mode = opt.mode ?? 'sanitize';
if (!['sanitize', 'both'].includes(mode)) {
  console.error('--mode is sanitize or both');
  process.exit(2);
}
const results = `${path.resolve(dir)}${opt.tag ? `.${opt.tag}` : mode === 'sanitize' ? '' : `.${mode}`}.txt`;
const shard = (opt.shard ?? '0/1').match(/^(\d+)\/(\d+)$/);
if (!shard || Number(shard[2]) < 1 || Number(shard[1]) >= Number(shard[2])) {
  console.error('--shard is K/N with 0 <= K < N');
  process.exit(2);
}
const [shardK, shardN] = [Number(shard[1]), Number(shard[2])];
// The build budgets (the header), in milliseconds.
const budgetMs = Number(opt.budget ?? 10) * 1000;
const hugeBudgetMs = Number(opt['huge-budget'] ?? 300) * 1000;
// A build over its budget is still judged, up to this limit (or the budget, when that is larger).
const stopAt = 120_000;
// The time limit of a run.
const runMs = 20_000;
if (!(budgetMs > 0) || !(hugeBudgetMs > 0)) {
  console.error('--budget and --huge-budget are seconds, more than 0');
  process.exit(2);
}

// Whether the chain of the platform at `dir` writes records in place: its first markup `lowering` is `inline`,
// whose `Lowering.arm_fields` is set, the platform's own manifest first and then each platform it layers on, in
// order (`Session.zig`'s `recordsInPlace`). A layer is a directory of `platforms/` or a sibling of `dir`.
function chainInPlace(dir) {
  const first = (d, seen) => {
    if (seen.has(d)) return undefined;
    seen.add(d);
    const file = path.join(d, 'beni.json');
    if (!fs.existsSync(file)) return undefined;
    const manifest = JSON.parse(fs.readFileSync(file, 'utf8'));
    if (manifest.markup?.lowering !== undefined) return manifest.markup.lowering;
    for (const p of manifest.platforms ?? []) {
      const layer = [path.join(root, 'platforms', p), path.join(path.dirname(d), p)].find((x) => fs.existsSync(path.join(x, 'beni.json')));
      const o = layer ? first(layer, seen) : undefined;
      if (o !== undefined) return o;
    }
    return undefined;
  };
  return first(dir, new Set()) === 'inline';
}

// The platform the fifth leg builds on. A platform directory outside `platforms/` that is a copy of one (its
// manifest `name` is the name of a directory of `platforms/`) is replaced by that real platform; any other
// platform is its own.
function shippedPlatform(dir) {
  const real = path.join(root, 'platforms');
  if (path.dirname(path.resolve(dir)) === real) return dir;
  const file = path.join(dir, 'beni.json');
  const name = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')).name : undefined;
  const at = name ? path.join(real, name) : undefined;
  return at && fs.existsSync(path.join(at, 'beni.json')) ? at : dir;
}

// The error JavaScript itself raised that a run stopped on, or null: a name no scope binds, a call of
// something that is no function, a module that does not parse. A page's driver reports it after the step
// that threw it (`the page threw an uncaught exception: ReferenceError: …`), a node program on its own line.
// `Error: TODO` (`Debug.todo`), a defect's crash screen and a `RangeError` (a stack the program's own
// recursion overflowed) are the program's.
function crashed(r) {
  if (r.code === 0) return null;
  return r.out.match(/\b((?:Reference|Type|Syntax)Error): [^\n]*/)?.[0].slice(0, 100) ?? null;
}

function run(cmd, args, cwd, timeoutMs) {
  return new Promise((resolve) => {
    const p = spawn(cmd, args, { cwd, stdio: ['ignore', 'pipe', 'pipe'] });
    // The two streams apart, then joined: their interleaving is the scheduler's, not the program's.
    // Decoded as streams: a chunk can end inside a character of several bytes, and decoding each chunk
    // alone turned it into two U+FFFD, a false DIFF.
    p.stdout.setEncoding('utf8');
    p.stderr.setEncoding('utf8');
    let out = '';
    let err = '';
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', (d) => { err += d; });
    let timedOut = false;
    const start = performance.now();
    const t = setTimeout(() => { timedOut = true; p.kill('SIGKILL'); }, timeoutMs);
    p.on('close', (code, signal) => {
      clearTimeout(t);
      resolve({ code: signal ? -1 : code, out: `${out}${err}`, err, timedOut, ms: Math.round(performance.now() - start) });
    });
  });
}

// The verdicts that are no fault of their own (the README's table), which a build over its budget turns into SLOW.
const passes = new Set(['SAME', 'BOTHFAIL', 'REFUSED', 'LIMIT', 'PLAINFAIL', 'TIMEOUT', 'FALSEWORD']);

async function judge(prog) {
  const state = { norec: false, slowest: { ms: 0, leg: '-' }, slow: null };
  const judged = await judgeLegs(prog, state);
  fs.appendFileSync(`${results}.ms`, `${prog} ${state.slowest.ms} ${state.slowest.leg}\n`);
  // A program whose platform's words are false on purpose (a file `FALSE-WORD` that says why): platform words are
  // trusted (`ownership-kernel.md` §7), so the checker accepts the write and the run is expected to trap or
  // differ. That is FALSEWORD, no fault. Any other verdict of such a program is kept as it is.
  const legs = fs.existsSync(path.join(prog, 'FALSE-WORD')) && /^(TRAP|DIFF)\b/.test(judged) ? `FALSEWORD ${judged}` : judged;
  const v = state.norec ? `${legs} norec` : legs;
  // A build over its budget: the program is SLOW, and what its legs found follows; a fault they found comes first.
  if (!state.slow || v.startsWith('SLOW ')) return v;
  return passes.has(v.split(' ')[0]) ? `SLOW ${state.slow} ${v}` : `${v} slow=${state.slow}`;
}

async function judgeLegs(prog, state) {
  const tmp = fs.mkdtempSync(path.join(tmpRoot, 'sweep-'));
  try {
    // Every `.beni` file at its path below the program's directory: an example application keeps modules in
    // subdirectories (`corpus.mjs`, `_expected.sources`).
    const beniFiles = (rel) => fs.readdirSync(path.join(prog, rel), { withFileTypes: true })
      .sort((a, b) => a.name.localeCompare(b.name))
      .flatMap((e) => e.isDirectory() ? beniFiles(path.join(rel, e.name)) : e.name.endsWith('.beni') ? [path.join(rel, e.name)] : []);
    const files = beniFiles('');
    // A module below the directory is named from it: the directory is the source root, as the corpus
    // builds such a project (`corpus_test.zig`'s `buildPaths`).
    const rooted = files.some((f) => f.includes(path.sep)) ? ['--root=.', ...files] : files;
    const pf = path.join(prog, 'PLATFORM');
    const platform = fs.existsSync(pf) ? path.join(root, fs.readFileSync(pf, 'utf8').trim()) : 'node';
    const page = fs.existsSync(path.join(prog, 'steps'));
    // A prerendering build (`corpus.mjs`'s `PRERENDER`): its output is the pages it wrote.
    const prerender = fs.existsSync(path.join(prog, 'PRERENDER'));
    const pages = (dir) => {
      const walk = (d) => fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))
        .flatMap((e) => e.isDirectory() ? walk(path.join(d, e.name)) : e.name.endsWith('.html') ? [path.join(d, e.name)] : []);
      const at = path.join(tmp, dir);
      return { code: 0, out: walk(at).map((f) => `== ${path.relative(at, f)}\n${fs.readFileSync(f, 'utf8')}`).join('\n') };
    };
    const exec = async (dir) => prerender ? pages(dir) : page
      ? run('node', [path.join(root, 'tests/browser/driver.mjs'), `--dom=${path.join(root, 'tests/browser/happy-dom.mjs')}`, `--parser=${path.join(root, 'tests/browser/parse5.mjs')}`, path.join(tmp, dir, '_main.mjs'), path.join(prog, 'steps')], prog, runMs)
      : run('node', [path.join(tmp, dir, '_main.mjs')], prog, runMs);
    // Each build has its budget (the header). The first build over it makes the program SLOW (`state.slow`), and
    // the legs are still judged; a build is stopped only at its stop limit, `stopMs`, and then the program's
    // verdict is `SLOW <leg>-build stopped at <ms>ms` (`stopped`), as nothing after it can be judged.
    const huge = fs.existsSync(path.join(prog, 'HUGE'));
    const budget = huge ? hugeBudgetMs : budgetMs;
    const stopMs = huge ? hugeBudgetMs : Math.max(budgetMs, stopAt);
    const timed = async (leg, started) => {
      const r = await started;
      if (r.ms > state.slowest.ms) state.slowest = { ms: r.ms, leg };
      if (r.timedOut) r.stopped = `SLOW ${leg}-build stopped at ${r.ms}ms`;
      else if (r.ms > budget) state.slow ??= `${leg}-build ${r.ms}ms`;
      return r;
    };
    const build = (leg, extra, out, on = platform) => timed(leg,
      run(beni, ['build', '--no-cache', '--jobs=1', '--diagnostics=json', `--platform=${on}`, ...extra, `--out=${path.join(tmp, out)}`, ...rooted], prog, stopMs));
    // The plain build, on the program's platform: it writes every list the checker accepted in place, and
    // on a chain whose lowering writes records in place the records the checker accepted, which the
    // sanitised leg, a copy and a poison for each, judges.
    const plainOn = platform;
    const flags = ['--records-in-place', '--sanitize-lists'];
    const refusal = (checked) => {
      if (checked.code !== 1 || checked.out.includes('panic:')) return `CRASH ${checked.code}`;
      // Read from the build's `--diagnostics=json` (`diagnostics.mjs`), never from its prose: a limit of the
      // checker (`ownership_limit`), else the first refusal of the checker. Any other failure of this build is
      // the compiler's (an `internal` error; a `prerender_failed` whose run trapped on a sanitised write; an
      // error the plain build did not give): CRASH, with the code and its position.
      const diags = diagnosticsOf(checked.err);
      if (firstError(diags, limitCodes)) return 'LIMIT';
      const refused = firstError(diags, refusalCodes);
      if (refused && !firstError(diags, internalCodes)) return `REFUSED ${refused.code} ${where(refused)}`;
      const other = firstError(diags, internalCodes) ?? firstError(diags);
      return other ? `CRASH ${other.code} ${where(other)}` : 'CRASH 1 no diagnostic';
    };
    // A build its stop limit stopped is SLOW (the header), never CRASH. A run that its time limit stopped is TIMEOUT,
    // never CRASH or TRAP: a slow machine (a hosted runner, `.github/workflows/sweep.yml`) must not give a false fault.
    // Only a release or a shipped run that stops at its limit where the plain run took less than half of it is a
    // fault (`RIPHANG`, `SHHANG`, …): that build hangs where the development build does not.
    const plain = await build('plain', [], 'p', plainOn);
    if (plain.stopped) return plain.stopped;
    if (plain.code !== 0) {
      if (plain.code !== 1 || plain.out.includes('panic:')) return `CRASH plain ${plain.code}`;
      const diags = diagnosticsOf(plain.err);
      const internal = firstError(diags, internalCodes);
      if (internal) return `CRASH plain ${internal.code} ${where(internal)}`;
      // A plain build that enforces: a program the checker refuses (or reaches a limit of) is REFUSED (or LIMIT).
      // Any other failure of the plain build is the generated program's: PLAINFAIL.
      if (firstError(diags, refusalCodes) || firstError(diags, limitCodes)) {
        const checked = await build('checked', flags, 's');
        if (checked.stopped) return checked.stopped;
        if (checked.code !== 0) return refusal(checked);
      }
      return 'PLAINFAIL';
    }
    const plainRun = await exec('p');
    if (plainRun.timedOut) return 'TIMEOUT plain';
    const checked = await build('checked', flags, 's');
    if (checked.stopped) return checked.stopped;
    // The oracle of the first verdict: the sanitised run, or the copying build's run (below).
    let copyRun = null;
    // The first verdict when the sanitised build alone stopped (below): the plain run is judged by `oracle.mjs`,
    // and the release and shipped legs are still judged here against it.
    let given = null;
    if (checked.code !== 0) {
      // The plain build was accepted, so on `node`, whose plain build copies records, a refusal here is one
      // of `--records-in-place` alone: a record update read later. The plain build a user runs still writes
      // that program's lists and Dicts in place, and `--sanitize-lists` alone needs `--records-in-place`
      // there, so the plain run is judged against the copying oracle's (`copynode`, as `oracle.mjs`
      // builds it), and the verdict ends with `norec` (#3230).
      // On another platform, and for a limit, the plain run a user gets is not compared here: `LIMIT` and
      // `REFUSED … plain=accepted` send it to `oracle.mjs`, which judges it against the copying reference.
      if (refusal(checked) === 'LIMIT') given = 'LIMIT';
      else if (!refusal(checked).startsWith('REFUSED ')) return refusal(checked);
      else if (platform !== 'node') given = `${refusal(checked)} plain=accepted`;
    }
    if (checked.code !== 0 && given === null) {
      const copied = await build('copy', [], 'c', copynode());
      if (copied.stopped) return copied.stopped;
      if (copied.code !== 0) return `${refusal(checked)} copy=FAIL`;
      copyRun = await exec('c');
      if (copyRun.timedOut) return 'TIMEOUT copy';
      state.norec = true;
    }
    // An accepted program's plain run that stops on JavaScript's own error is a fault whatever the other
    // legs print (`crashed`).
    if (crashed(plainRun)) return `CRASH run plain ${crashed(plainRun)}`;
    // A log line's `timestamp=` and each span's `label=Nms` are the clock's, not the program's (`clock.mjs`).
    // A run that fails prints where it failed: a location in its own build (which differs between two
    // builds), the source line there and a caret, then the stack. The output of two failing runs is
    // compared without them, and without a log line's time.
    const norm = (text) => {
      const lines = text.split('\n');
      const kept = [];
      for (let i = 0; i < lines.length; i++) {
        if (/^file:\/\/\S+:\d+$/.test(lines[i])) { i += 2; continue; }
        if (/^\s*at /.test(lines[i]) || lines[i].trim() === '') continue;
        kept.push(clock(lines[i]).split(tmp).join('<tmp>'));
      }
      return kept.join('\n');
    };
    // The error a failed run ended with: its class and message, the stack and the location set aside.
    const errorOf = (text) => text.match(/^(?:Uncaught )?([A-Za-z]*Error): (.*)$/m)?.slice(1).join(': ') ?? null;
    // A release page against the development run: from the step that threw on, the development build draws its
    // crash screen and the release build does not (`browser-inline.md` §6), so the two are compared in the
    // normal form, which leaves that body out (`normal-form.mjs`).
    const released = (out) => page && (out === 'pr' || out === 'rsh' || out === 'rshc');
    const verdict = async (out, oracle = plainRun) => {
      const r = await exec(out);
      if (r.timedOut) return 'TIMEOUT';
      // A stale read the sanitiser poisoned may stop on a `TypeError` too: a trap, judged below.
      if (crashed(r) && !r.out.includes('_sanitize.mjs')) return `CRASH run ${out} ${crashed(r)}`;
      // Both fail (a defect): what the program printed before it stopped is still judged (#2605). A
      // trap of the sanitiser is a trap; else the outputs must agree, BOTHFAIL when they do.
      if (r.code !== 0 && oracle.code !== 0) {
        // The plain build throws the same error (the program's own defect, whose stack the sanitiser
        // only happens to be on): BOTHFAIL, not a trap.
        const same = errorOf(r.out) !== null && errorOf(r.out) === errorOf(oracle.out);
        if (r.out.includes('_sanitize.mjs') && !same) return `TRAP ${r.out.split('\n').find((l) => /stale|sanit|identity|Error/.test(l))?.slice(0, 100) ?? ''}`.trim();
        // A release page in the normal form, as a run that ends is read below: from the step that threw on, the
        // crash screen is the development build's own (#3356).
        const read = (text) => (released(out) ? normalize(norm(text)) : norm(text));
        return read(r.out) === read(oracle.out) ? 'BOTHFAIL' : 'DIFF';
      }
      if (r.code !== 0) return `TRAP ${r.out.split('\n').find((l) => /stale|sanit|identity|Error/.test(l))?.slice(0, 100) ?? ''}`.trim();
      if (released(out)) return normalize(unclocked(r.out)) === normalize(unclocked(oracle.out)) ? 'SAME' : 'DIFF';
      return unclocked(r.out) === unclocked(oracle.out) ? 'SAME' : 'DIFF';
    };
    // Against the copying run no sanitiser is in play: a plain run that fails where the copy does not is a
    // divergence, DIFF, not a stale read.
    const judgedFirst = given ?? (copyRun ? (await verdict('p', copyRun)).replace(/^TRAP.*/, 'DIFF') : await verdict('s'));
    const first = judgedFirst === 'TIMEOUT' ? `TIMEOUT ${copyRun ? 'plain' : 'checked'}` : judgedFirst;
    if (mode !== 'both') return first;
    // A later leg's run that reached its limit: a hang of that build when the plain run took less than half of it.
    const hang = () => plainRun.ms < runMs / 2;
    // BOTHFAIL is a pass of a leg: both runs stopped the same way, with the same output.
    const ok = (v) => v === 'SAME' || v === 'BOTHFAIL';
    if (!ok(first) && given === null) return first;
    const pass = first;
    // The release leg: the plain release build, in place, judged against the plain development run, which
    // the sanitised run judged. `--allow-debug`: a program whose instrument is `Debug.log` is built as the
    // corpus's release pass builds it.
    const rel = ['--release', '--allow-debug'];
    const plainRel = await build('release', rel, 'pr', plainOn);
    if (plainRel.stopped) return plainRel.stopped;
    const relInternal = plainRel.code === 1 ? firstError(diagnosticsOf(plainRel.err), internalCodes) : undefined;
    if (relInternal) return `RIPCRASH ${relInternal.message.split('\n').find((l) => /went wrong/.test(l))?.slice(0, 100) ?? 'internal'}`.trim();
    // A release build that panics or dies is the compiler's fault, RIPCRASH; one that fails as a build does
    // (code 1, no panic) where the development build passed is noted on the pass.
    if (plainRel.code !== 0) return plainRel.code === 1 && !plainRel.out.includes('panic:') ? `${pass} rip=PLAINFAIL` : `RIPCRASH ${plainRel.code}`;
    const third = await verdict('pr', plainRun);
    if (third === 'TIMEOUT') return hang() ? 'RIPHANG' : `${pass} rip=TIMEOUT`;
    // A program whose release run differs from its development run on purpose (a file `RELEASE-OWN` that says
    // why: a corpus fixture with a `release-expected`, which the corpus compares that run with): its release runs
    // are not judged against the development run, and the line ends with `rip=own`.
    const releaseOwn = fs.existsSync(path.join(prog, 'RELEASE-OWN'));
    if (!ok(third) && !releaseOwn) return `RIP${third}`;
    const ripOwn = releaseOwn && !ok(third);
    const noted = (v) => (ripOwn ? `${v} rip=own` : v);
    const all = given ?? (pass === 'SAME' && (third === 'SAME' || ripOwn) ? 'SAME' : 'BOTHFAIL');
    // The fifth leg: the build users get, where the shipped chain writes records in place (the header). A page judged
    // on a copy of `browser-inline` is built on the real platform, `shippedPlatform`: its build is the one a user runs. Cold and warm are two builds on one
    // cache directory, and `--release` is built with the cache and without it.
    if (!fs.existsSync(pf)) return noted(all);
    const shipPlatform = shippedPlatform(platform);
    if (!chainInPlace(shipPlatform)) return noted(all);
    const cache = path.join(tmp, 'cache');
    const ship = (leg, extra, out) =>
      timed(leg, run(beni, ['build', '--jobs=1', `--platform=${shipPlatform}`, ...extra, `--out=${path.join(tmp, out)}`, ...rooted], prog, stopMs));
    const cached = [`--cache-dir=${cache}`];
    for (const [tag, extra, oracleRun, letters] of [
      ['sh', cached, plainRun, 'SH'],
      ['shw', cached, plainRun, 'SHW'],
      ['rsh', [...cached, ...rel], plainRun, 'RSH'],
      ['rshc', ['--no-cache', ...rel], plainRun, 'RSH'],
    ]) {
      if (ripOwn && letters === 'RSH') continue;
      const shipped = await ship(tag, extra, tag);
      if (shipped.stopped) return shipped.stopped;
      if (shipped.code !== 0) return `${letters}FAIL ${shipped.code}`;
      const v = await verdict(tag, oracleRun);
      if (v === 'TIMEOUT') return hang() ? `${letters}HANG` : `${all} ${letters.toLowerCase()}=TIMEOUT`;
      if (!ok(v)) return `${letters}${v}`;
    }
    return noted(all);
  } finally {
    fs.rmSync(tmp, { recursive: true, force: true });
  }
}

const list = fs.readFileSync(path.join(dir, 'LIST'), 'utf8').split('\n').filter(Boolean).map((p) => path.resolve(p))
  .filter((_, i) => i % shardN === shardK);
const done = new Set(fs.existsSync(results)
  ? fs.readFileSync(results, 'utf8').split('\n').filter(Boolean).map((l) => l.split(' ')[0]) : []);
const todo = list.filter((p) => !done.has(p));
fs.mkdirSync(tmpRoot, { recursive: true });
let next = 0;
await Promise.all(Array.from({ length: jobs }, async () => {
  while (next < todo.length) {
    const prog = todo[next++];
    fs.appendFileSync(results, `${prog} ${await judge(prog)}\n`);
  }
}));

// The tallies count lines and distinct programs (`distinct.mjs`): a generator may write one program twice.
const byTwin = new Tally();
const byVerdict = new Tally();
for (const line of fs.readFileSync(results, 'utf8').split('\n').filter(Boolean)) {
  const [prog, first, ...rest] = line.split(' ');
  const verdict = rest.includes('norec') ? `${first}+norec` : first;
  const twin = path.basename(prog).split('.').pop();
  const hash = programHash(prog);
  byTwin.add(`${verdict.padEnd(9)} ${twin}`, hash);
  byVerdict.add(verdict, hash);
}
byTwin.print(`${results}, by verdict and twin`);
byVerdict.print(`${results}, by verdict`);
