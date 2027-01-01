// oracle.mjs: the copying oracle, an independent judge of the programs `run.mjs` passed, failed alike or could not
// finish.
//
//   node bench/ownership-sweeps/oracle.mjs --beni=<beni> [--ref=<beni with browser-reference>] [--jobs=N] [--tmp=<dir>] [--clean] [--budget=<s>] [--huge-budget=<s>] <outdir> <verdicts.txt>
//
// `run.mjs` compares builds of one compiler with each other; this compares the plain build, which writes in
// place where the checker accepted, with a build that copies every value it writes: a node program on
// `copynode` (the `node` platform with `"copyingOracle": true`, written under --tmp), a page on
// `tests/platforms/reference` (`browser-reference`, which only a beni built with the toy platforms carries:
// `--ref`; without it a page is NOORACLE). It judges every program whose `run.mjs` verdict is SAME, BOTHFAIL,
// TIMEOUT, SLOW or LIMIT, or `REFUSED … plain=accepted`: a program both of `run.mjs`'s builds fail alike must still fail as the reference does,
// one whose build or run `run.mjs` could not finish must still print what the reference prints, and one whose
// checked build stopped at a limit while its plain build was accepted must run as the reference does (#3237).
//
// Pages are compared in the normal form of `browser-reference.md` §7.3 (`normal-form.mjs`), how a lowering
// writes a page set aside. Both outputs are compared with the clock's fields set aside (`clock.mjs`): a
// `logfmt` line's `timestamp=` and spans differ between any two runs. A run that fails is compared without
// where it failed in its own build (a location, the source line there and a caret, the stack): what it printed
// before, the step it failed in (a page's driver names it) and the error it failed with, its class and message.
//
// One line per program, `<name> <verdict>`:
//   SAME           both runs end with exit 0 and print the same
//   BOTHFAIL       both runs fail, with the same exit code, after the same output, in the same step and with
//                  the same error
//   DIFF <why>     a fault: `output` (both end, and print differently), `exit` (one fails and the other does
//                  not, or with another exit code), `failure` (both fail, differently) or `timeout` (the plain
//                  run reached its time limit and the reference's did not). The two outputs are in
//                  <tmp>/<name>.diff
//   TIMEOUT        both runs reached their time limit
//   ORACLETIMEOUT  only the reference's run reached its time limit (no verdict on the checker)
//   PLAINFAIL      the plain build fails, or reaches its time limit
//   ORACLEFAIL     the reference's build fails or reaches its time limit (no verdict on the checker)
//   NOORACLE       a page, and no --ref; a page on a chain that copies every write (a `dom` lowering); a page on a
//                  platform `browser-reference` does not mirror; a corpus page `no-oracle.txt` leaves out; or no
//                  page, with a platform of its own (`PLATFORM`) or `PRERENDER`: the oracle has no copying build
//                  of those, or needs none
// Last, on standard error, a tally by verdict of the lines and the distinct programs (`distinct.mjs`).
//
// The builds stay under --tmp, which the caller removes; with --clean (a runner's disk,
// `.github/workflows/sweep.yml`) each program's builds are removed once it is judged.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { unclocked } from './clock.mjs';
import { programHash, Tally } from './distinct.mjs';
import { normalize } from './normal-form.mjs';

const opt = Object.fromEntries(process.argv.slice(2).filter((a) => a.startsWith('--')).map((a) => {
  const [k, v] = a.slice(2).split('=');
  return [k, v ?? 'true'];
}));
const [progdir, verdicts] = process.argv.slice(2).filter((a) => !a.startsWith('--'));
if (!progdir || !verdicts || !opt.beni) {
  console.error('usage: node bench/ownership-sweeps/oracle.mjs --beni=<beni> [--ref=<beni>] [--jobs=N] [--tmp=<dir>] <outdir> <verdicts.txt>');
  process.exit(2);
}
const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const beni = path.resolve(opt.beni);
const ref = opt.ref ? path.resolve(opt.ref) : null;
const jobs = Number(opt.jobs ?? Math.max(1, os.cpus().length >> 1));
const tmpRoot = path.resolve(opt.tmp ?? os.tmpdir());
for (const k of ['budget', 'huge-budget']) {
  if (opt[k] !== undefined && !(Number(opt[k]) > 0)) {
    console.error(`--${k} is seconds, more than 0`);
    process.exit(2);
  }
}
fs.mkdirSync(tmpRoot, { recursive: true });
// A `.diff` of an earlier run would be read by `judge.mjs` as this run's: start from a --tmp that holds none.
if (fs.readdirSync(tmpRoot).some((f) => f.endsWith('.diff'))) {
  console.error(`${tmpRoot} holds the .diff files of an earlier run: give another --tmp`);
  process.exit(2);
}
// Only a test platform may say `copyingOracle`: one under a `tests/platforms/` directory.
const copynode = path.join(fs.mkdtempSync(path.join(tmpRoot, 'copynode-')), 'tests/platforms/copynode');
fs.mkdirSync(copynode, { recursive: true });
fs.writeFileSync(path.join(copynode, 'beni.json'), `${JSON.stringify({
  platform: true,
  name: 'copynode',
  copyingOracle: true,
  platforms: ['node'],
  program: 'Node.Program',
  reexports: ['Html', 'Html.Markdown', 'Node', 'Io', 'Random', 'ChildProcess', 'WebSocket', 'Http.Server', 'Ssr', 'Prerender'],
}, null, 2)}\n`);

// A platform's manifest, and the first markup lowering of its chain: the platform's own manifest first, then each
// platform it layers on, in order (as `run.mjs`'s `chainInPlace` reads it). A layer is a directory of `platforms/`
// or a sibling of the platform.
const manifestOf = (d) => {
  const file = path.join(d, 'beni.json');
  return fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null;
};
function lowering(dir, seen = new Set()) {
  if (seen.has(dir)) return undefined;
  seen.add(dir);
  const manifest = manifestOf(dir);
  if (!manifest) return undefined;
  if (manifest.markup?.lowering !== undefined) return manifest.markup.lowering;
  for (const p of manifest.platforms ?? []) {
    const layer = [path.join(root, 'platforms', p), path.join(path.dirname(dir), p)].find((x) => manifestOf(x));
    const o = layer ? lowering(layer, seen) : undefined;
    if (o !== undefined) return o;
  }
  return undefined;
}

// The two streams apart: their interleaving is the scheduler's, not the program's (as `run.mjs` reads them).
function run(cmd, args, cwd, ms) {
  return new Promise((resolve) => {
    const p = spawn(cmd, args, { cwd, stdio: ['ignore', 'pipe', 'pipe'] });
    p.stdout.setEncoding('utf8');
    p.stderr.setEncoding('utf8');
    let out = '';
    let err = '';
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', (d) => { err += d; });
    let timedOut = false;
    const t = setTimeout(() => { timedOut = true; p.kill('SIGKILL'); }, ms);
    p.on('close', (code, signal) => { clearTimeout(t); resolve({ code: signal ? -1 : code, out, err, timedOut }); });
  });
}

// The lines of a failed run's output that say where it failed in its own build, which differs between two
// builds: a location (`file://…:12`), the source line there and its caret, the stack, and node's version line.
function located(text) {
  const lines = text.split('\n');
  const kept = [];
  for (let i = 0; i < lines.length; i++) {
    if (/^file:\/\/\S+:\d+$/.test(lines[i])) { i += 2; continue; }
    if (/^\s*at /.test(lines[i]) || /^Node\.js v/.test(lines[i]) || lines[i].trim() === '') continue;
    kept.push(lines[i]);
  }
  return kept.join('\n');
}

async function judge(prog, tmp) {
  const name = path.relative(path.resolve(progdir), prog);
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
  if (page && !ref) return 'NOORACLE';
  // A page on a chain whose lowering is `browser`'s `dom` (`browser`, `browser-tea`, a platform layered on either)
  // runs no checker and copies every write (`platform.Chain.copiesLists`): its plain build is a copying build, so
  // there is no write in place to judge. What it differs in from `browser-reference` is the `dom` runtime's.
  if (page && lowering(platform) === 'dom') return 'NOORACLE the chain copies every write';
  // `browser-reference` has `browser-inline`'s names and no others: a page on another platform (a platform of its
  // own with modules of its own, `tests/platforms/page`) has no copying twin here. A copy of `browser-inline` (its
  // manifest's `name`) is one, and so is a layer on it with no module of its own.
  const inlineLike = () => manifestOf(platform)?.name === 'browser-inline'
    || (lowering(platform) === 'inline' && !fs.readdirSync(platform).some((f) => f.endsWith('.beni')));
  if (page && !inlineLike()) return 'NOORACLE no copying twin of its platform';
  // A corpus page the differential run leaves out (`corpus.mjs`, `no-oracle.txt`), and the log lines it leaves out.
  if (fs.existsSync(path.join(prog, 'NOORACLE'))) return 'NOORACLE no-oracle.txt';
  const logPath = path.join(prog, 'ORACLE-LOG');
  const drop = fs.existsSync(logPath)
    ? fs.readFileSync(logPath, 'utf8').split('\n').filter(Boolean).map((p) => new RegExp(p)) : [];
  // A program that is no page and has a platform of its own, or that prerenders, has no copying twin here:
  // `copynode` layers on `node` only, and a prerendering build's output is the pages it writes.
  if (!page && (fs.existsSync(pf) || fs.existsSync(path.join(prog, 'PRERENDER')))) return 'NOORACLE';
  const [oracle, oracleBeni] = page ? [path.join(root, 'tests/platforms/reference'), ref] : [copynode, beni];
  // A program its generator marks as huge on purpose (`run.mjs`'s `HUGE`) gets that file's generous limit here too.
  // Else the stop limit of `run.mjs`'s builds: 120 s, or its `--budget` when that is larger.
  const buildMs = fs.existsSync(path.join(prog, 'HUGE')) ? Number(opt['huge-budget'] ?? 300) * 1000
    : Math.max(120_000, Number(opt.budget ?? 0) * 1000);
  const build = (b, on, out) => run(b, ['build', '--no-cache', '--jobs=1', `--platform=${on}`, `--out=${path.join(tmp, out)}`, ...rooted], prog, buildMs);
  const exec = (out) => page
    ? run('node', [path.join(root, 'tests/browser/driver.mjs'), `--dom=${path.join(root, 'tests/browser/happy-dom.mjs')}`, `--parser=${path.join(root, 'tests/browser/parse5.mjs')}`, path.join(tmp, out, '_main.mjs'), path.join(prog, 'steps')], prog, 20_000)
    : run('node', [path.join(tmp, out, '_main.mjs')], prog, 20_000);
  const plain = await build(beni, platform, 'p');
  if (plain.timedOut) return 'PLAINFAIL the build reached its time limit';
  if (plain.code !== 0) return 'PLAINFAIL';
  const b = await build(oracleBeni, oracle, 'c');
  if (b.timedOut) return 'ORACLEFAIL the build reached its time limit';
  if (b.code !== 0) return `ORACLEFAIL ${`${b.out}${b.err}`.split('\n')[0].slice(0, 100)}`;
  const [ra, rb] = [await exec('p'), await exec('c')];
  // What a run printed, its build's directory and its stack set aside: a page's transcript (standard output) in
  // its normal form, then what the driver said on standard error (the step that failed and the error); a node
  // program's two streams. Of a failed run, `located` sets aside where it failed.
  const view = (r, out) => {
    // A stack frame is set aside from standard error only: a program may print a line that starts with `at`.
    const clean = (s) => unclocked(s.split(path.join(tmp, out)).join('<out>'));
    const [o, e] = [clean(r.out), clean(r.err).replace(/^\s*at .*\n?/gm, '')];
    const failed = r.code !== 0;
    const text = page ? `${normalize(o, { drop })}\n==== stderr\n${e}` : `${o}\n==== stderr\n${e}`;
    return failed ? located(text) : text;
  };
  const [x, y] = [view(ra, 'p'), view(rb, 'c')];
  let verdict;
  if (ra.timedOut && rb.timedOut) verdict = 'TIMEOUT';
  else if (rb.timedOut) verdict = 'ORACLETIMEOUT';
  else if (ra.timedOut) verdict = 'DIFF timeout';
  else if (ra.code !== rb.code) verdict = 'DIFF exit';
  else if (x !== y) verdict = ra.code === 0 ? 'DIFF output' : 'DIFF failure';
  else return ra.code === 0 ? 'SAME' : 'BOTHFAIL';
  fs.writeFileSync(path.join(tmpRoot, `${name.replace(/\//g, '_')}.diff`),
    `plain ${ra.code} sha256=${programHash(prog)}\n${x}\n---- oracle ${rb.code}\n${y}\n`);
  return verdict;
}

const clean = opt.clean === 'true';
const judged = async (prog) => {
  const tmp = fs.mkdtempSync(path.join(tmpRoot, 'oracle-'));
  const verdict = await judge(prog, tmp);
  if (clean) fs.rmSync(tmp, { recursive: true, force: true });
  return verdict;
};
// The programs to judge: each line of <verdicts.txt> whose verdict (its second word) is one of these, and each
// refusal of the sanitised build alone on a platform other than `node` (`REFUSED <code> plain=accepted`).
const judgedVerdicts = new Set(['SAME', 'BOTHFAIL', 'TIMEOUT', 'SLOW', 'LIMIT']);
const progs = fs.readFileSync(verdicts, 'utf8').split('\n').filter(Boolean)
  .map((l) => l.split(' '))
  .filter(([, v, ...rest]) => judgedVerdicts.has(v) || (v === 'REFUSED' && rest.includes('plain=accepted')))
  .map(([p]) => path.resolve(p));
const tally = new Tally();
let next = 0;
await Promise.all(Array.from({ length: jobs }, async () => {
  while (next < progs.length) {
    const prog = progs[next++];
    const verdict = await judged(prog);
    console.log(`${path.relative(path.resolve(progdir), prog)} ${verdict}`);
    tally.add(verdict.split(' ')[0], programHash(prog));
  }
}));
tally.print(`oracle.mjs ${verdicts}`, (l) => console.error(l));
