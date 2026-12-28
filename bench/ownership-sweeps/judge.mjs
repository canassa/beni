// judge.mjs: a second reading of the pages `oracle.mjs` judged DIFF, by their console.
//
//   node bench/ownership-sweeps/judge.mjs <diff file or directory>...
//
// `oracle.mjs` writes the two outputs of each program it judged DIFF to `<tmp>/<name>.diff`. Most of a page's
// DIFFs are console only: an in-place build may run a statement or a `Debug.log` fewer times than the copying
// reference (the rule is "at most once per pass"), while the page itself is the same. This reads each `.diff` of a
// page and says which it is, one line per file:
//   EXIT plain=<a> oracle=<b>  the runs end differently, or both fail with another error or in another
//                              step (read the .diff: `oracle.mjs`'s `DIFF exit`, `failure` or `timeout`)
//   NODE                       not a page: a node program's output differs (read the .diff)
//   PAGEDIFF                   the pages differ, the console set aside: a fault
//   SUBSET-FAIL step <k>       at step k (0 is the first heading) the plain run logs a line the reference
//                              does not log in that step (counted with repeats): a stale or invented value,
//                              a fault
//   CONSOLEONLY                the pages are the same, and at each step the plain run logs a part of what the
//                              reference logs
// A page's `DIFF failure` (both runs fail, with one exit code) is read as a `DIFF output` is when both runs
// failed in the same step with the same error (the driver's standard error, where it failed set aside by
// `oracle.mjs`): the pages up to that step and their consoles decide it.
// A SUBSET-FAIL or CONSOLEONLY line ends with ` fresh-missed step <k>` when at step k the reference logs a line it
// did not log at step k-1 (a new value) and the plain run does not log it at step k. That is a lead, not a fault:
// a statement whose scope's markup did not refresh need not run again.
//
// Each step's console is the step's OWN, read from `normal-form.mjs`'s normal form, which carries a DOM that did
// not change over from the step before and never the log lines (#3237). Last, a tally by verdict of the files
// and the distinct programs (each `.diff`'s first line carries its program's hash, `distinct.mjs`).
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';
import { Tally } from './distinct.mjs';
import { consoleOf, normalize } from './normal-form.mjs';

const args = process.argv.slice(2);
if (!args.length) {
  console.error('usage: node bench/ownership-sweeps/judge.mjs <diff file or directory>...');
  process.exit(2);
}
const files = args.flatMap((a) => fs.statSync(a).isDirectory()
  ? fs.readdirSync(a).filter((f) => f.endsWith('.diff')).sort().map((f) => path.join(a, f)) : [a]);

// A run's part of a .diff: its normal form and, after `==== stderr`, its standard error.
const part = (text) => {
  const i = text.indexOf('\n==== stderr\n');
  return i < 0 ? { out: text, err: '' } : { out: text.slice(0, i), err: text.slice(i + '\n==== stderr\n'.length) };
};

function verdict(text) {
  const head = text.slice(0, text.indexOf('\n'));
  const sep = text.match(/^---- oracle (-?\d+)$/m);
  if (!sep) return 'UNREADABLE';
  const codeA = Number(head.split(' ')[1]);
  const codeB = Number(sep[1]);
  const a = part(text.slice(head.length + 1, sep.index));
  const b = part(text.slice(sep.index + sep[0].length + 1));
  const page = /^-- /m.test(a.out) || /^-- /m.test(b.out);
  // Both failed alike: the same exit code, and on a page the same step and error (standard error).
  // A run killed at its timeout has code -1 and is never alike: a hang stays EXIT.
  const failedAlike = codeA === codeB && codeA > 0 && page && a.err.trim() === b.err.trim();
  if ((codeA !== 0 || codeB !== 0) && !failedAlike) return `EXIT plain=${codeA} oracle=${codeB}`;
  if (!page) return 'NODE';
  // The page alone: the normal form again (it is stable), its console left out.
  const dom = (t) => normalize(t, { console: false });
  if (dom(a.out) !== dom(b.out) || a.err.trim() !== b.err.trim()) return 'PAGEDIFF';
  const [ca, cb] = [consoleOf(a.out), consoleOf(b.out)];
  let v = 'CONSOLEONLY';
  for (let k = 0; k < ca.length && v === 'CONSOLEONLY'; k++) {
    const pool = (cb[k] ?? []).slice();
    for (const l of ca[k]) {
      const j = pool.indexOf(l);
      if (j < 0) { v = `SUBSET-FAIL step ${k}`; break; }
      pool.splice(j, 1);
    }
  }
  for (let k = 1; k < cb.length; k++) {
    const missed = cb[k].find((l) => !cb[k - 1].includes(l) && !(ca[k] ?? []).includes(l));
    if (missed !== undefined) return `${v} fresh-missed step ${k}`;
  }
  return v;
}

const tally = new Tally();
for (const f of files) {
  const text = fs.readFileSync(f, 'utf8');
  const v = verdict(text);
  console.log(`${path.basename(f)} ${v}`);
  const hash = text.slice(0, text.indexOf('\n')).match(/ sha256=([0-9a-f]+)/)?.[1]
    ?? crypto.createHash('sha256').update(text).digest('hex');
  tally.add(v.split(' ')[0], hash);
}
tally.print('judge.mjs', (l) => console.error(l));
