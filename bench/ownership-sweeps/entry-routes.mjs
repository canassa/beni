// entry-routes.mjs: an `entry` row reached by every route a caller has to it (kernel §6 rule 13, *A call
// the protocol does not judge*, #3190, #3189).
//
//   node bench/ownership-sweeps/entry-routes.mjs <outdir> [filter]
//
// The platform is the sweep's own, layered on `node`: its rows keep the record in JavaScript, as a program's
// runtime does, and `peek` and `peekUpdate` hand back what the kept record's `init` and `update` answer now,
// which the program reads, so that a stale read traps under `--sanitize-lists`. Each program
// is `<row>.<route>.<capture>.<after>`:
// - `row`: `keep`, a `foreign` row of one parameter; `keepJs`, a beni row of one parameter over `Js` (an
//   entry-only row, which reaches JavaScript); `keep2`, a `foreign` row of two parameters; `keepVia`, a beni
//   row of two parameters that hands its record to `keep` and reaches no JavaScript of its own.
// - `route`: the call names the row (`direct`); `apply f x`; `applyFlip x f`; `List.map`; `Maybe.map`; a
//   record's field; a let-bound name; a partial application (`keep _`, `keep2 _ 0`); a lambda that calls the
//   row, handed to `apply`; a helper that answers the row; an `if` whose arms are the row and another
//   function; a pipe (`r ▷ keep`).
// - `capture`: what the record's functions captured: `xs` itself in `init` (`init`), `xs` in a closure
//   nested in `init` (`nested`), `xs` in `update`'s answer (`update`), a record holding `xs` (`record`).
// - `after`: the caller pushes onto `xs` in place after the call and reads it (`live`, a fault where the
//   checker accepts it), pushes onto a copy (`copy`), or writes nothing (`dead`). The last two are safe.
import fs from 'node:fs';
import path from 'node:path';

const out = process.argv[2];
const filter = process.argv[3] ?? '';
if (!out) {
  console.error('usage: node bench/ownership-sweeps/entry-routes.mjs <outdir> [filter]');
  process.exit(2);
}
// The repository root that `run.mjs` reads `PLATFORM` against: this file's, or `ROOT` when it runs from
// another checkout (`.github/workflows/sweep.yml`'s `BENI_SRC`).
const root = path.resolve(process.env.ROOT ?? path.join(path.dirname(new URL(import.meta.url).pathname), '../..'));
const platformDir = path.join(path.resolve(out), '_entryroutes');
const platformRel = path.relative(root, platformDir);

const rec = '{ init : sync (⊤ → List Int), update : sync (Int, List Int → List Int) }';
const epBeni = `--! A sweep's platform: \`entry\` rows that keep their record, as a runtime does.

import Js


pub foreign impure keep : entry ${rec} → Int


pub foreign impure keep2 : entry ${rec}, Int → Int


pub foreign impure peek : ⊤ → List Int


pub foreign impure peekUpdate : ⊤ → List Int


pub keepJs : entry ${rec} → Int
keepJs r = Js.pure λ⊤ →
    _ = Js.set (Js.global "globalThis") "kept" (Js.from r)
    0


pub keepVia : entry ${rec}, Int → Int
keepVia r n = keep r + n
`;
const epJs = `export const keep = (r) => { globalThis.kept = r; return 0; };
export const keep2 = (r, n) => { globalThis.kept = r; return n; };
export const peek = (u) => globalThis.kept.init();
export const peekUpdate = (u) => globalThis.kept.update(0, []);
`;

// Each row: how it is named as a one-argument function, and how it is called directly.
const rows = {
  keep: { fn: 'Ep.keep', pipe: 'Ep.keep', call: (r) => `Ep.keep ${r}` },
  keepJs: { fn: 'Ep.keepJs', pipe: 'Ep.keepJs', call: (r) => `Ep.keepJs ${r}` },
  keep2: { fn: 'Ep.keep2 _ 0', pipe: 'Ep.keep2 0', call: (r) => `Ep.keep2 ${r} 0` },
  keepVia: { fn: 'Ep.keepVia _ 0', pipe: 'Ep.keepVia 0', call: (r) => `Ep.keepVia ${r} 0` },
};

// Each route: the lines that bind `k : Int` from the record `cfg`, given the row.
const routes = {
  direct: (w) => [`k = ${w.call('cfg')}`],
  apply: (w) => [`k = apply (${w.fn}) cfg`],
  applyFlip: (w) => [`k = applyFlip cfg (${w.fn})`],
  listMap: (w) => [`k = List.sum (List.map [ cfg ] (${w.fn}))`],
  maybeMap: (w) => [`k = Maybe.withDefault (Maybe.map (Just cfg) (${w.fn})) 0`],
  field: (w) => [`h = { run = ${w.fn} }`, 'k = h.run cfg'],
  named: (w) => [`f = ${w.fn}`, 'k = f cfg'],
  lambda: (w) => [`k = apply (λc → ${w.call('c')}) cfg`],
  helper: (w) => [`k = (pick${w.name} ⊤) cfg`],
  ifArms: (w) => [`f = if List.length xs > 0 then ${w.fn} else λc → 0`, 'k = f cfg'],
  pipe: (w) => [`k = cfg ▷ ${w.pipe}`],
};

const captures = {
  init: 'cfg = { init = λ⊤ → xs, update = λm s → s }',
  nested: 'g = λ⊤ → xs\ncfg = { init = λ⊤ → g ⊤, update = λm s → s }',
  update: 'cfg = { init = λ⊤ → [], update = λm s → xs }',
  record: 'box = { items = xs }\ncfg = { init = λ⊤ → box.items, update = λm s → s }',
};

const afters = {
  live: 'ys = List.push xs 9',
  copy: 'ys = List.push (List.copy xs) 9',
  dead: 'ys = [ 9 ]',
};

const indent = (s, n) => s.split('\n').map((l) => ' '.repeat(n) + l).join('\n');

const progs = [];
for (const [rn, w0] of Object.entries(rows)) {
  const w = { ...w0, name: rn[0].toUpperCase() + rn.slice(1) };
  for (const [tn, route] of Object.entries(routes)) {
    for (const [cn, cap] of Object.entries(captures)) {
      for (const [an, after] of Object.entries(afters)) {
        const name = `${rn}.${tn}.${cn}.${an}`;
        if (filter && !name.includes(filter)) continue;
        const helper = tn === 'helper' ? `\n\npick${w.name} : ⊤ → (Cfg → Int)\npick${w.name} ⊤ = ${w.fn}\n` : '';
        const body = ['xs = List.range 1 3', cap, ...route(w), after, 'String.fromInt (List.length (Ep.peek ⊤) + List.length (Ep.peekUpdate ⊤) + k) ++ " " ++ String.fromInt (List.length ys)'].join('\n');
        const main = `import Ep
import List
import Maybe
import Node exposing (Program)
import String


type alias Cfg =
    { init : ⊤ → List Int, update : Int, List Int → List Int }


apply : (r → Int), r → Int
apply f x = f x


applyFlip : r, (r → Int) → Int
applyFlip x f = f x
${helper}

go : ⊤ → String
go ⊤ =
${indent(body, 4)}


main : Program
main = Node.printLines [ go ⊤ ]
`;
        progs.push({ name, main });
      }
    }
  }
}

fs.mkdirSync(platformDir, { recursive: true });
fs.writeFileSync(path.join(platformDir, 'beni.json'), '{ "platform": true, "name": "entryroutes", "platforms": ["node"], "reexports": ["Node"] }\n');
fs.writeFileSync(path.join(platformDir, 'Ep.beni'), epBeni);
fs.writeFileSync(path.join(platformDir, 'Ep.js'), epJs);
const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), p.main);
  fs.writeFileSync(path.join(d, 'PLATFORM'), `${platformRel}\n`);
  list.push(path.resolve(d));
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
