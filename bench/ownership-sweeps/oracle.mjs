// oracle.mjs: the copying oracle, an independent judge of the programs `run.mjs` judged SAME.
//
//   node bench/ownership-sweeps/oracle.mjs --beni=<beni> [--ref=<beni with browser-reference>] [--jobs=N] [--tmp=<dir>] [--clean] <outdir> <verdicts.txt>
//
// `run.mjs` compares builds of one compiler with each other; this compares the plain build, which writes in
// place where the checker accepted, with a build that copies every value it writes: a node program on
// `copynode` (the `node` platform with `"copyingOracle": true`, written under --tmp), a page on
// `tests/platforms/reference` (`browser-reference`, which only a beni built with the toy platforms carries:
// `--ref`; without it a page is NOORACLE). Pages are compared in the normal form of `browser-reference.md`
// §7.3, how a lowering writes a page set aside. Both outputs are compared with the clock's fields set aside
// (`clock.mjs`): a `logfmt` line's `timestamp=` and spans differ between any two runs. One line per program:
// SAME, DIFF (the two outputs, in <tmp>/<name>.diff), PLAINFAIL, ORACLEFAIL or NOORACLE. The builds stay under
// --tmp, which the caller removes; with --clean (a runner's disk, `.github/workflows/sweep.yml`) each program's
// builds are removed once it is judged.
import { spawn } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { unclocked } from './clock.mjs';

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
fs.mkdirSync(tmpRoot, { recursive: true });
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

function run(cmd, args, cwd, ms) {
  return new Promise((resolve) => {
    const p = spawn(cmd, args, { cwd, stdio: ['ignore', 'pipe', 'pipe'] });
    p.stdout.setEncoding('utf8');
    p.stderr.setEncoding('utf8');
    let out = '';
    p.stdout.on('data', (d) => { out += d; });
    p.stderr.on('data', (d) => { out += d; });
    const t = setTimeout(() => p.kill('SIGKILL'), ms);
    p.on('close', (code, signal) => { clearTimeout(t); resolve({ code: signal ? -1 : code, out }); });
  });
}

// `browser-reference.md` §7.3's normal form of a driver transcript: each step's whole body (a step that
// changed nothing prints the last one), comments and empty texts dropped, adjacent texts joined, attributes
// sorted, a `class` a sorted set and a `style` sorted declarations, each left out when empty.
function normalize(text) {
  const attrs = (s) => [...s.matchAll(/\s([\w:-]+)(?:="([^"]*)")?/g)].flatMap(([, k, v]) => {
    if (k === 'class') {
      const names = [...new Set((v ?? '').split(/\s+/).filter(Boolean))].sort();
      return names.length ? [`class="${names.join(' ')}"`] : [];
    }
    if (k === 'style') {
      const ds = (v ?? '').split(';').map((x) => x.trim().replace(/\s*:\s*/, ':')).filter(Boolean).sort();
      return ds.length ? [`style="${ds.join('; ')}"`] : [];
    }
    return [v === undefined ? k : `${k}="${v}"`];
  }).sort().join(' ');
  const body = (lines) => {
    const top = { kids: [] };
    const stack = [top];
    for (const raw of lines) {
      const l = raw.trim();
      let m;
      if (!l || l === '<!---->') continue;
      if ((m = l.match(/^<([\w-]+)([^>]*)>(.*)<\/\1>$/))) {
        const el = { tag: m[1], at: attrs(m[2]), kids: [] };
        if (m[3].startsWith('"')) el.kids.push({ text: m[3].slice(1, -1) });
        stack.at(-1).kids.push(el);
      } else if (/^<\/[\w-]+>$/.test(l)) stack.pop();
      else if ((m = l.match(/^<([\w-]+)([^>]*)>$/))) {
        const el = { tag: m[1], at: attrs(m[2]), kids: [] };
        stack.at(-1).kids.push(el);
        if (!/^(input|br|img|hr|meta|link)$/.test(m[1])) stack.push(el);
      } else if (l.startsWith('"') && l.endsWith('"')) stack.at(-1).kids.push({ text: l.slice(1, -1) });
      else stack.at(-1).kids.push({ raw: l });
    }
    const print = (n, d) => {
      const kids = [];
      for (const k of n.kids) {
        if (k.text === undefined) kids.push(k);
        else if (k.text !== '') {
          if (kids.length && kids.at(-1).text !== undefined) kids.at(-1).text += k.text;
          else kids.push({ text: k.text });
        }
      }
      const pad = '  '.repeat(d);
      return kids.map((k) => k.text !== undefined ? `${pad}"${k.text}"` : k.raw !== undefined ? `${pad}${k.raw}`
        : `${pad}<${k.tag}${k.at ? ` ${k.at}` : ''}>\n${print(k, d + 1)}\n${pad}</${k.tag}>`).join('\n');
    };
    return print(top, 0);
  };
  const out = [];
  let last = '';
  let section = [];
  const flush = () => {
    if (!section.length) return;
    if (section.length === 1 && section[0].trim() === '(the DOM did not change)') out.push(last);
    else out.push(last = body(section));
    section = [];
  };
  for (const line of text.split('\n')) {
    if (line.startsWith('-- ')) { flush(); out.push(line); } else section.push(line);
  }
  flush();
  return out.join('\n');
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
  if (page && !ref) return `${name} NOORACLE`;
  const [oracle, oracleBeni] = page ? [path.join(root, 'tests/platforms/reference'), ref] : [copynode, beni];
  const build = (b, on, out) => run(b, ['build', '--no-cache', '--jobs=1', `--platform=${on}`, `--out=${path.join(tmp, out)}`, ...rooted], prog, 120_000);
  const exec = (out) => page
    ? run('node', [path.join(root, 'tests/browser/driver.mjs'), `--dom=${path.join(root, 'tests/browser/happy-dom.mjs')}`, `--parser=${path.join(root, 'tests/browser/parse5.mjs')}`, path.join(tmp, out, '_main.mjs'), path.join(prog, 'steps')], prog, 20_000)
    : run('node', [path.join(tmp, out, '_main.mjs')], prog, 20_000);
  if ((await build(beni, platform, 'p')).code !== 0) return `${name} PLAINFAIL`;
  const b = await build(oracleBeni, oracle, 'c');
  if (b.code !== 0) return `${name} ORACLEFAIL ${b.out.split('\n')[0].slice(0, 100)}`;
  const clean = (r, out) => {
    const text = unclocked(r.out.split(path.join(tmp, out)).join('<out>').replace(/^\s*at .*\n/gm, ''));
    return page ? normalize(text) : text;
  };
  const [ra, rb] = [await exec('p'), await exec('c')];
  const [x, y] = [clean(ra, 'p'), clean(rb, 'c')];
  if (ra.code === rb.code && x === y) return `${name} SAME`;
  fs.writeFileSync(path.join(tmpRoot, `${name.replace(/\//g, '_')}.diff`), `plain ${ra.code}\n${x}\n---- oracle ${rb.code}\n${y}\n`);
  return `${name} DIFF`;
}

const clean = opt.clean === 'true';
const judged = async (prog) => {
  const tmp = fs.mkdtempSync(path.join(tmpRoot, 'oracle-'));
  const line = await judge(prog, tmp);
  if (clean) fs.rmSync(tmp, { recursive: true, force: true });
  return line;
};
const same = fs.readFileSync(verdicts, 'utf8').split('\n').filter((l) => / SAME$/.test(l)).map((l) => path.resolve(l.split(' ')[0]));
let next = 0;
await Promise.all(Array.from({ length: jobs }, async () => {
  while (next < same.length) console.log(await judged(same[next++]));
}));
