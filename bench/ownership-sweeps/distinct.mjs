// distinct.mjs: a program's content hash, and a tally that counts distinct programs.
//
// A generator can write one program under two names (a seeded random source that cycles did, #3237), so a
// count of names is not a count of programs. Each tally of this folder counts both: every line it read, and
// the distinct programs among them, two programs being one when every file of their directories, by its path
// below the directory and its bytes, is the same.
import crypto from 'node:crypto';
import fs from 'node:fs';
import path from 'node:path';

// The SHA-256 of a program's directory: each file below it (a link as the file it names; a link to nothing is
// left out), in path order, as its relative path and its bytes. A directory that is not there hashes as its
// path, so it counts as a program of its own.
export function programHash(dir) {
  const h = crypto.createHash('sha256');
  if (!fs.existsSync(dir)) return h.update(`missing ${dir}`).digest('hex');
  const walk = (rel) => fs.readdirSync(path.join(dir, rel), { withFileTypes: true })
    .sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0))
    .flatMap((e) => {
      // A link is read as what it names: `corpus.mjs` links each program's files.
      const at = path.join(dir, rel, e.name);
      if (!fs.existsSync(at)) return [];
      const st = fs.statSync(at);
      return st.isDirectory() ? walk(path.join(rel, e.name)) : st.isFile() ? [path.join(rel, e.name)] : [];
    });
  for (const f of walk('')) {
    const bytes = fs.readFileSync(path.join(dir, f));
    h.update(`${f}\0${bytes.length}\0`);
    h.update(bytes);
  }
  return h.digest('hex');
}

// A tally of `[key, hash]` pairs: per key, the lines and the distinct hashes. `print` writes one line per
// key, `<lines> <distinct> <key>`, sorted by key, then the total, to `write` (console.log by default). A
// program under two keys counts once in the total's distinct column.
export class Tally {
  constructor() { this.keys = new Map(); }
  add(key, hash) {
    let k = this.keys.get(key);
    if (!k) this.keys.set(key, k = { n: 0, hashes: new Set() });
    k.n++;
    k.hashes.add(hash);
  }
  print(title, write = console.log) {
    write(title);
    write(`${'lines'.padStart(7)} ${'distinct'.padStart(8)}`);
    const all = new Set();
    let n = 0;
    for (const [key, k] of [...this.keys].sort(([a], [b]) => (a < b ? -1 : a > b ? 1 : 0))) {
      write(`${String(k.n).padStart(7)} ${String(k.hashes.size).padStart(8)}  ${key}`);
      n += k.n;
      for (const h of k.hashes) all.add(h);
    }
    write(`${String(n).padStart(7)} ${String(all.size).padStart(8)}  (all)`);
  }
}
