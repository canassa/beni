// corpus.mjs: the corpus's programs as a sweep, for run.mjs (research report 140).
//
//   node bench/ownership-sweeps/corpus.mjs <outdir> [filter]
//
// Writes one directory per program under <outdir>, of links to the fixture's files, and <outdir>/LIST:
// `run/` (node, or the fixture's own `platform/`), `browser/` pages (`tests/platforms/page`),
// `browser/inline/` (`browser-inline`), `browser/prerender/` (`browser-inline`, compared by the pages the
// build writes: a `PRERENDER` file), and, to list their faults, `browser/dom/` and `browser/managed/`
// (`browser`) and `browser/tea/` (`browser-tea`). A project whose modules live elsewhere in the repository
// (`_expected.sources`, one repo-relative directory per line: the example applications) gets the files of
// those directories, at their paths below each, as the corpus builds it (`corpus_test.zig`'s `writeSources`),
// and not its own `.beni` files, which only let the corpus find it. A `run/` server program (`.requests`),
// a page that runs only in Chrome (`_expected.chrome-only`) and a project with no `.beni` file at its top
// and no `_expected.sources` are left out; the count of each is printed.
import fs from 'node:fs';
import path from 'node:path';

const [out, filter] = process.argv.slice(2);
if (!out) {
  console.error('usage: node bench/ownership-sweeps/corpus.mjs <outdir> [filter]');
  process.exit(2);
}
const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const corpus = path.join(root, 'tests/corpus');
const list = [];
const skipped = { requests: 0, nested: 0, chrome: 0 };

function add(group, name, files, platform, extra = {}) {
  const dir = path.join(out, group, name);
  if (filter && !dir.includes(filter)) return;
  fs.mkdirSync(dir, { recursive: true });
  for (const [as, from] of Object.entries(files)) {
    const to = path.join(dir, as);
    fs.mkdirSync(path.dirname(to), { recursive: true });
    if (!fs.existsSync(to)) fs.symlinkSync(from, to);
  }
  if (platform) fs.writeFileSync(path.join(dir, 'PLATFORM'), `${platform}\n`);
  for (const [as, text] of Object.entries(extra)) fs.writeFileSync(path.join(dir, as), text);
  list.push(path.resolve(dir));
}

// The files a fixture's expectations add to its sweep directory, from the names of its expected files (`X.<kind>`
// beside a single file, `_expected.<kind>` in a project): `RELEASE-OWN` for a fixture whose release run differs
// from its development run on purpose (a `release-expected`: a documented mode observation, which the corpus
// compares that run with), and `FALSE-WORD` for a negative control of the sanitiser whose platform's words are
// false on purpose (a `sanitize-lists-crash`: its sanitised run must trap). `run.mjs` reads both.
function marks(has) {
  const extra = {};
  if (has('release-expected')) extra['RELEASE-OWN'] = 'the fixture has a release-expected\n';
  if (has('sanitize-lists-crash')) extra['FALSE-WORD'] = 'the fixture has a sanitize-lists-crash: its platform\'s words are false on purpose\n';
  return extra;
}

// Each fixture of `kind`: a single file `X.beni` (with `X.steps`), or a project directory.
function collect(group, rel, platform, { page = false, prerender = false } = {}) {
  const at = path.join(corpus, rel);
  if (!fs.existsSync(at)) return;
  for (const entry of fs.readdirSync(at, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
    const full = path.join(at, entry.name);
    if (entry.isFile() && entry.name.endsWith('.beni')) {
      const name = entry.name.slice(0, -5);
      if (fs.existsSync(path.join(at, `${name}.requests`))) { skipped.requests++; continue; }
      const files = { [entry.name]: full };
      if (page) {
        if (!fs.existsSync(path.join(at, `${name}.steps`))) continue;
        files.steps = path.join(at, `${name}.steps`);
      }
      add(group, name, files, platform, marks((k) => fs.existsSync(path.join(at, `${name}.${k}`))));
    } else if (entry.isDirectory()) {
      const names = fs.readdirSync(full);
      const sources = names.includes('_expected.sources')
        ? fs.readFileSync(path.join(full, '_expected.sources'), 'utf8').split('\n').map((l) => l.trim()).filter(Boolean)
        : null;
      if (!sources && !names.some((n) => n.endsWith('.beni'))) { skipped.nested++; continue; }
      if (names.some((n) => n.endsWith('.requests'))) { skipped.requests++; continue; }
      if (names.includes('_expected.chrome-only')) { skipped.chrome++; continue; }
      const files = {};
      if (sources) {
        // Every file of each listed directory at its path below it, as `writeSources` writes them: two
        // directories that hold one path are an error there, and here.
        for (const rel of sources) {
          const base = path.join(root, rel);
          const walk = (d) => {
            for (const e of fs.readdirSync(d, { withFileTypes: true }).sort((a, b) => a.name.localeCompare(b.name))) {
              const at = path.join(d, e.name);
              if (e.isDirectory()) { walk(at); continue; }
              if (!e.isFile() || e.name.startsWith('_expected.')) continue;
              const as = path.relative(base, at);
              if (files[as]) throw new Error(`${full}: ${as} is in two of the directories _expected.sources lists`);
              files[as] = at;
            }
          };
          walk(base);
        }
      } else {
        for (const n of names) {
          if (n === 'platform' || n.startsWith('_expected') || n.startsWith('out')) continue;
          files[n] = path.join(full, n);
        }
      }
      if (page && !prerender) {
        if (!names.includes('_expected.steps')) continue;
        files.steps = path.join(full, '_expected.steps');
      }
      const own = names.includes('platform') ? path.relative(root, path.join(full, 'platform')) : platform;
      // A fixture `X.beni` beside a project directory `X/` would share one sweep directory (both modules in it,
      // a build that fails): the directory's is `X-dir`.
      const clash = fs.existsSync(path.join(at, `${entry.name}.beni`));
      add(group, clash ? `${entry.name}-dir` : entry.name, files, own,
        { ...(prerender ? { PRERENDER: '' } : {}), ...marks((k) => names.includes(`_expected.${k}`)) });
    }
  }
}

collect('run', 'run', null);
collect('page', 'browser', 'tests/platforms/page', { page: true });
collect('inline', 'browser/inline', 'platforms/browser-inline', { page: true });
// The inline pages the differential run against browser-reference leaves out, or whose log lines it leaves out
// (`tests/corpus/browser/inline/no-oracle.txt`): `oracle.mjs` reads `NOORACLE` (the reason) and `ORACLE-LOG`
// (a pattern a line) in the program's directory and does the same.
{
  const list = path.join(corpus, 'browser/inline/no-oracle.txt');
  const lines = fs.existsSync(list) ? fs.readFileSync(list, 'utf8').split('\n') : [];
  const logs = new Map();
  for (const line of lines) {
    if (line.trim() === '' || line.startsWith('#')) continue;
    const m = line.match(/^(\S+?)(?: \(log (\^.*?)\))?: (.+)$/);
    if (!m) throw new Error(`${list}: cannot read the line ${JSON.stringify(line)}`);
    const dir = path.join(out, 'inline', m[1]);
    if (!fs.existsSync(dir)) continue;
    if (m[2] === undefined) fs.writeFileSync(path.join(dir, 'NOORACLE'), `${m[3]}\n`);
    else logs.set(dir, [...(logs.get(dir) ?? []), m[2]]);
  }
  for (const [dir, patterns] of logs) fs.writeFileSync(path.join(dir, 'ORACLE-LOG'), `${patterns.join('\n')}\n`);
}
collect('prerender', 'browser/prerender', 'platforms/browser-inline', { page: true, prerender: true });
collect('dom', 'browser/dom', 'platforms/browser', { page: true });
collect('managed', 'browser/managed', 'platforms/browser', { page: true });
collect('tea', 'browser/tea', 'platforms/browser-tea', { page: true });
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'LIST'), list.map((l) => `${l}\n`).join(''));
console.log(`${list.length} programs; left out: ${skipped.requests} server programs, ${skipped.chrome} pages for Chrome only, ${skipped.nested} projects with no top-level module`);
