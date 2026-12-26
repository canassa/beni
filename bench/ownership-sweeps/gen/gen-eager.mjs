// gen/gen-eager.mjs <out> [count] [seed] [depth]: browser-inline pages whose holes are eager arms (an `if` or
// `case` whose arms are one element or `<></>`) holding For rows (unkeyed, keyed, keyed False, a row
// helper, a helper whose body is a For, nested For), value holes, handlers and nested eager arms. Every
// row and value logs through Debug.log with a label of its own, so a hidden arm that logs (or a row that
// logs twice) is a console line the copying reference does not print (`judge.mjs` SUBSET-FAIL), and a pass
// that misses a changed value is `judge.mjs`'s `fresh-missed`. `update` writes the model's list in place.
//
// Kept from the _generators/ of the blind round blindSA, with `prng.mjs` as its random source in place of
// its own 31-bit LCG on `Math.imul`, so that every generator of this folder has one source (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 200);
let seed = Number(process.argv[4] ?? 4401);
const DEPTH = Number(process.argv[5] ?? 2);
const seed0 = seed;
const next = prng(seed);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
fs.mkdirSync(out, { recursive: true });
let lab = 0;
const conds = ['model.a > 1', 'model.b > 0', 'List.length model.xs > 2', 'model.a == 2', 'model.b > model.a'];
const L = () => (process.env.MAPEACH && rnd(3) === 0 ? 'List.map model.xs λz → z + model.b' : 'model.xs');
function inner(depth, rowVar) {
  const r = rnd(9);
  const lg = (e) => `Debug.log "v${lab++}" (${e})`;
  const sc = rowVar ? [rowVar, 'model.a', 'model.b'] : ['model.a', 'model.b'];
  if (r === 0) return `<For each={${L()}}>{λq${depth} → <li>{String.fromInt (${lg(`q${depth} + ${pick(sc)}`)})}${depth > 0 && rnd(2) ? `<ol>${inner(depth - 1, `q${depth}`)}</ol>` : ''}</li>}</For>`;
  if (r === 1) return `<For each={${L()}} keyed={False}>{λq${depth} → <li>{String.fromInt (${lg(`q${depth} * 2`)})}</li>}</For>`;
  if (r === 2) return `<For each={model.xs} keyed={λk → k}>{λq${depth} → <li>{String.fromInt (${lg(`q${depth} + model.a`)})}</li>}</For>`;
  if (r === 3) return `<For each={${L()}}>{row ${pick(sc)} _}</For>`;
  if (r === 4) return `{rows ${pick(sc)} model.xs}`;
  if (r === 5) return `<b>{String.fromInt (${lg(pick(sc))})}</b>`;
  if (r === 6) return `<button class="s" onClick={Set (${pick(sc)} + 1)}>s</button>`;
  if (r === 7 && depth > 0) return eager(depth - 1, rowVar);
  return `<i>{String.fromInt ${pick(sc)}}</i>`;
}
function elem(depth, rowVar) {
  const t = pick(['ul', 'section', 'div']);
  const k = 1 + rnd(2);
  const parts = [];
  for (let i = 0; i < k; i++) parts.push(inner(depth, rowVar));
  return `<${t}>${parts.join('')}</${t}>`;
}
function eager(depth, rowVar) {
  const c = pick(conds);
  const r = rnd(3);
  if (r === 0) return `{if ${c} then ${elem(depth, rowVar)} else <></>}`;
  if (r === 1) return `{if ${c} then <></> else ${elem(depth, rowVar)}}`;
  if (r === 2) return `{if ${c} then ${elem(depth, rowVar)} else ${elem(depth, rowVar)}}`;
  return `{case model.a of\n            0 →\n                ${elem(depth, rowVar)}\n\n            1 →\n                <></>\n\n            _ →\n                ${elem(depth, rowVar)}\n        }`;
}
const list = [];
for (let made = 0; made < N; made++) {
  lab = 0;
  const holes = [];
  const k = 1 + rnd(3);
  for (let i = 0; i < k; i++) holes.push(rnd(5) ? eager(DEPTH, null) : inner(DEPTH, null));
  const src = `import Debug
import Html exposing (Html)
import List
import String
import Tea


type Msg
    = IncA
    | IncB
    | PushX
    | SetX
    | PopX
    | Set Int


type alias Model =
    a : Int
    b : Int
    xs : List Int


update : Msg, Model → Model
update msg model =
    case msg of
        IncA →
            { model | a = model.a + 1 }

        IncB →
            { model | b = model.b + 1 }

        PushX →
            { model | xs = List.push model.xs (model.a + 10) }

        SetX →
            { model | xs = List.set model.xs 0 (model.b + 20) }

        PopX →
            { model | xs = List.pop model.xs }

        Set n →
            { model | a = n }


row : Int, Int → Html Msg
row a q = <li>{String.fromInt (Debug.log "row" (a * 100 + q))}</li>


rows : Int, List Int → Html Msg
rows a xs = <ol><For each={xs}>{λq → <li>{String.fromInt (Debug.log "rows" (a + q))}</li>}</For></ol>


view : Model → Html Msg
view model =
    <main>
        <nav><button id="IncA" onClick={IncA}>a</button><button id="IncB" onClick={IncB}>b</button><button id="PushX" onClick={PushX}>p</button><button id="SetX" onClick={SetX}>s</button><button id="PopX" onClick={PopX}>o</button></nav>
${holes.map((h) => `        ${h}`).join('\n')}
    </main>


main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, xs = [ 1, 2 ] }, update = update, view = view }
`;
  const d = path.join(out, `eg.${seed0}.${String(made).padStart(4, '0')}.live`);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  fs.writeFileSync(path.join(d, 'PLATFORM'), 'platforms/browser-inline\n');
  const steps = [];
  for (let i = 0; i < 10; i++) steps.push(`click #${pick(['IncA', 'IncA', 'IncB', 'PushX', 'SetX', 'PopX'])}`);
  fs.writeFileSync(path.join(d, 'steps'), steps.join('\n') + '\n');
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
