// gen/gen-upd.mjs <out> [count] [seed] [depth]: browser-inline pages whose `update` arms (inlined into the
// handlers) are random blocks: lets that read model fields (scalars, list readers, an alias of a list
// field, a nested record field), in-place writes of the model (push, set, insertAt, swap of `xs`, a nested
// record update of `r`, a Dict.insert, a helper that writes the model), nested `if`/`case` in the arm
// whose arms reuse the same let names, a payload arm, and a planted stale read (one arm in five reads an
// alias after the write it aliases). The view shows every field. A wholly accepted program must print what
// the copying reference prints after every click.
//
// Kept from the _generators/ of the blind round blindRA, with `prng.mjs` as its random source
// in place of a float LCG that cycled (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
let seed = Number(process.argv[4] ?? 6101);
const DEPTH = Number(process.argv[5] ?? 2);
const seed0 = seed;
const next = prng(seed);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
fs.mkdirSync(out, { recursive: true });
const conds = (m) => pick([`${m}.a > 1`, `List.length ${m}.xs > 3`, `${m}.r.k > 0`, `Dict.size ${m}.d > 1`, `${m}.a == 2`]);
// a block producing a Model from model m; names v<base>...
function blk(m, pad, depth, base) {
  const L = [];
  let cur = m; // the current model value's name
  let b = base;
  const ints = [];
  const aliases = [];
  const n = 1 + rnd(4);
  for (let i = 0; i < n; i++) {
    const nm = `v${b++}`;
    const r = rnd(10);
    if (r < 3) {
      L.push(`${pad}${nm} = ${pick([`${cur}.a`, `List.length ${cur}.xs`, `List.sum ${cur}.r.ys`, `${cur}.r.k`, `Maybe.withDefault (List.head ${cur}.xs) 0`, `Maybe.withDefault (Dict.get ${cur}.d 1) 0`])}`);
      ints.push(nm);
    } else if (r < 4) {
      L.push(`${pad}${nm} = ${pick([`${cur}.xs`, `${cur}.r.ys`])}`);
      aliases.push(nm);
    } else if (r < 9) {
      const v = ints.length ? pick(ints) : '1';
      const w = pick([
        `{ ${cur} | xs = List.push ${cur}.xs ${v} }`,
        `{ ${cur} | xs = List.set ${cur}.xs 0 (${v} + 10) }`,
        `{ ${cur} | xs = List.insertAt ${cur}.xs 1 ${v} }`,
        `{ ${cur} | xs = List.swap ${cur}.xs 0 1 }`,
        `{ ${cur} | a = ${cur}.a + ${v} }`,
        `{ ${cur} | r = { k = ${cur}.r.k + 1, ys = List.push ${cur}.r.ys ${v} } }`,
        `{ ${cur} | d = Dict.insert ${cur}.d (${cur}.a + 2) ${v} }`,
        `grow ${cur}`,
        `{ ${cur} | xs = List.removeAt ${cur}.xs 0, a = ${cur}.a + 1 }`,
      ]);
      L.push(`${pad}${nm} = ${w}`);
      cur = nm;
    } else if (depth > 0) {
      const c = conds(cur);
      const a = blk(cur, pad + '        ', depth - 1, b + 20);
      const bb = blk(cur, pad + '        ', depth - 1, b + 20);
      if (rnd(2) === 0) L.push(`${pad}${nm} =\n${pad}    if ${c} then\n${a}\n${pad}    else\n${bb}`);
      else L.push(`${pad}${nm} =\n${pad}    case ${cur}.a of\n${pad}        0 →\n${a.replace(/^/gm, '    ')}\n\n${pad}        _ →\n${bb.replace(/^/gm, '    ')}`);
      cur = nm;
    }
  }
  // the answer: the current model, maybe with an alias or an int stored (a stale read when aliases exist)
  let ans = cur;
  if (aliases.length && rnd(5) === 0) ans = `{ ${cur} | zs = ${pick(aliases)} }`;
  else if (ints.length && rnd(2) === 0) ans = `{ ${cur} | b = ${pick(ints)} }`;
  return `${L.join('\n')}\n${pad}${ans}`;
}
const list = [];
for (let made = 0; made < N; made++) {
  const arms = ['A', 'B', 'C', 'D'].map((k) => [k, blk('model', '            ', DEPTH, 0)]);
  const pay = blk('model', '            ', DEPTH, 0).replace(/\b1\b(?= \})/, 'p');
  const src = `import Dict exposing (Dict)
import Html exposing (Html)
import List
import String
import Tea


type Msg
    = A
    | B
    | C
    | D
    | P Int


type alias Inner =
    ys : List Int
    k : Int


type alias Model =
    a : Int
    b : Int
    xs : List Int
    zs : List Int
    r : Inner
    d : Dict Int Int


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


grow : Model → Model
grow model =
    xs2 = List.push model.xs (model.a + 1)
    { model | xs = List.push xs2 7, a = model.a + 1 }


update : Msg, Model → Model
update msg model =
    case msg of
${arms.map(([k, b]) => `        ${k} →\n${b}`).join('\n\n')}

        P p →
${pay.replace(/^(\s*)(v\d+ = \{ model \| a = model\.a \+ )1 \}/m, '$1$2p }')}


view : Model → Html Msg
view model =
    <main>
        <button id="A" onClick={A}>A</button>
        <button id="B" onClick={B}>B</button>
        <button id="C" onClick={C}>C</button>
        <button id="D" onClick={D}>D</button>
        <button id="P" onClick={P (model.a + 3)}>P</button>
        <p id="a">{String.fromInt model.a} {String.fromInt model.b}</p>
        <p id="xs">{ints model.xs}</p>
        <p id="zs">{ints model.zs}</p>
        <p id="r">{ints model.r.ys} {String.fromInt model.r.k}</p>
        <p id="d">{ints (Dict.keys model.d)} {ints (Dict.values model.d)}</p>
        <ul><For each={model.xs} keyed={False}>{λq → <li>{String.fromInt q}</li>}</For></ul>
    </main>


main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, xs = [ 1, 2, 3 ], zs = [], r = { ys = [ 5 ], k = 0 }, d = Dict.fromList [ ( 1, 1 ) ] }, update = update, view = view }
`;
  const d = path.join(out, `up.${seed0}.${String(made).padStart(4, '0')}.live`);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  fs.writeFileSync(path.join(d, 'PLATFORM'), process.env.TEAPL ? 'platforms/browser-tea\n' : 'platforms/browser-inline\n');
  const steps = [];
  for (let i = 0; i < 12; i++) steps.push(`click #${pick(['A', 'B', 'C', 'D', 'P'])}`);
  fs.writeFileSync(path.join(d, 'steps'), steps.join('\n') + '\n');
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
