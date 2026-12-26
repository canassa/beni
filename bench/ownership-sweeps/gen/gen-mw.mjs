// gen/gen-mw.mjs <out> [count] [seed] [depth]: browser-inline pages whose `update` writes the model's lists,
// nested record and dict IN PLACE (push, set, insertAt, removeAt, swap, pop, a nested record update, a
// Dict.insert, a helper that writes), and whose view reads those fields through lets at any depth: an
// alias (`v = model.xs`), a nested alias (`v = model.r`, then `v.ys`), a reader (length, sum, head, get),
// a markup let, rows (positional, keyed by value, keyed False) over the field or an alias of it, a
// helper handed the field, a piece in another module handed the record, and nested if/case arms on the
// fields. The names reuse across sibling scopes. CLAUDE.md rule 8: a hole refreshes because the write
// set names the field, never because of identity, so every hole must show what the copying reference
// shows after each click. One program per seed index; no twin (the views do not write).
//
// Kept from the _generators/ of the blind round blindRA, with `prng.mjs` as its random source
// in place of a float LCG that cycled (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
let seed = Number(process.argv[4] ?? 5101);
const DEPTH = Number(process.argv[5] ?? 3);
const seed0 = seed;
const next = prng(seed);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
fs.mkdirSync(out, { recursive: true });
const msgs = [
  ['PushX', '{ model | xs = List.push model.xs model.a }'],
  ['SetX', '{ model | xs = List.set model.xs 0 (model.a + 10) }'],
  ['InsX', '{ model | xs = List.insertAt model.xs 1 (model.a + 20) }'],
  ['DelX', '{ model | xs = List.removeAt model.xs 0 }'],
  ['SwapX', '{ model | xs = List.swap model.xs 0 1 }'],
  ['PopX', '{ model | xs = List.pop model.xs }'],
  ['PushY', '{ model | r = { r | ys = List.push model.r.ys model.a } }'],
  ['SetY', '{ model | r = { r | ys = List.set model.r.ys 0 model.a } }'],
  ['BumpK', '{ model | r = { r | k = model.r.k + 1 } }'],
  ['InsD', '{ model | d = Dict.insert model.d model.a (model.a * 3) }'],
  ['UpdD', '{ model | d = Dict.insert model.d 1 (model.a + 100) }'],
  ['Grow', 'grow model'],
  ['IncA', '{ model | a = model.a + 1 }'],
];
const head = (useMsgs) => `import Dict exposing (Dict)
import Html exposing (Html)
import List
import Panel
import String
import Tea
import Types exposing (Inner, Model, Msg, ${useMsgs.map(([m]) => m).join(', ')})


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


grow : Model → Model
grow model =
    xs2 = List.push model.xs (model.a + 1)
    { model | xs = List.push xs2 7, a = model.a + 1 }


update : Msg, Model → Model
update msg model =
    case msg of
${useMsgs.map(([m, e]) => `        ${m} →\n${e.includes('{ r |') ? `            r = model.r\n            ${e}` : `            ${e}`}`).join('\n\n')}
`;
const types = (useMsgs) => `import Dict exposing (Dict)


pub type Msg
${useMsgs.map(([m], i) => `    ${i ? '|' : '='} ${m}`).join('\n')}


pub type alias Inner =
    ys : List Int
    k : Int


pub type alias Model =
    a : Int
    xs : List Int
    r : Inner
    d : Dict Int Int
`;
const panel = `import Html exposing (Html)
import List
import String
import Types exposing (Inner, Msg)


pub panel : Inner → Html Msg
panel inner =
    <div class="panel">
        <b>{String.join (List.map inner.ys String.fromInt) ","}</b>
        {if List.length inner.ys > 1 then <i>{String.fromInt (List.length inner.ys + inner.k)}</i> else <i>few</i>}
    </div>
`;
const conds = ['model.a > 1', 'List.length model.xs > 3', 'model.r.k > 0', 'Dict.size model.d > 1', 'model.a > 3', 'List.length model.r.ys > 2'];
let hid = 0;
function lets(sc0, pad, n) {
  const sc = { lists: sc0.lists.slice(), ints: sc0.ints.slice(), recs: sc0.recs.slice(), mk: sc0.mk.slice(), dicts: sc0.dicts.slice(), base: sc0.base };
  const L = [];
  for (let i = 0; i < n; i++) {
    const nm = `v${sc.base++}`;
    const r = rnd(10);
    if (r < 2 && process.env.ALIAS) { const e = pick(['model.xs', 'model.r.ys', ...sc.recs.map((x) => `${x}.ys`)]); L.push(`${pad}${nm} = ${e}`); sc.lists.push(nm); }
    else if (r < 3 && process.env.RALIAS) { L.push(`${pad}${nm} = model.r`); sc.recs.push(nm); }
    else if (r < 4 && process.env.ALIAS) { L.push(`${pad}${nm} = model.d`); sc.dicts.push(nm); }
    else if (r < 7) {
      const l = pick(sc.lists.concat(['model.xs', 'model.r.ys']));
      const e = pick([`List.length ${l}`, `List.sum ${l}`, `Maybe.withDefault (List.head ${l}) 99`, `Maybe.withDefault (List.get ${l} 1) 99`, `Maybe.withDefault (Dict.get ${pick(sc.dicts.concat(['model.d']))} 1) 99`, `${pick(sc.recs.concat(['model.r']))}.k`]);
      L.push(`${pad}${nm} = ${e}`); sc.ints.push(nm);
    } else {
      const l = pick(sc.lists.concat(['model.xs']));
      L.push(`${pad}${nm} = [ <span id="s${hid++}">{ints ${l}}</span> ]`); sc.mk.push(nm);
    }
  }
  return { L, sc };
}
function hole(sc, pad, depth) {
  const l = () => pick(sc.lists.concat(['model.xs', 'model.r.ys']));
  const opts = [
    () => `<p id="l${hid++}">{ints ${l()}}</p>`,
    () => `<p id="c${hid++}" title={ints ${l()}}>{String.fromInt model.a}</p>`,
    () => `<ul id="f${hid++}"><For each={${l()}} keyed={False}>{λq → <li>{String.fromInt q}</li>}</For></ul>`,
    () => `<ul id="g${hid++}"><For each={${l()}}>{λq → <li>{String.fromInt (q * 2)}</li>}</For></ul>`,
    () => `<p id="d${hid++}">{ints (Dict.keys ${pick(sc.dicts.concat(['model.d']))})}/{ints (Dict.values ${pick(sc.dicts.concat(['model.d']))})}</p>`,
    () => `{Panel.panel ${pick(sc.recs.concat(['model.r']))}}`,
    () => `{shelf ${l()}}`,
  ];
  if (sc.ints.length) opts.push(() => `<p id="v${hid++}">{String.fromInt ${pick(sc.ints)}}</p>`);
  if (sc.mk.length) opts.push(() => `<div id="m${hid++}">{${pick(sc.mk)}}</div>`);
  if (sc.recs.length) opts.push(() => `<p id="r${hid++}">{ints ${pick(sc.recs)}.ys}:{String.fromInt ${pick(sc.recs)}.k}</p>`);
  return pick(opts)();
}
function tree(depth, sc, ind, top) {
  const pad = ' '.repeat(ind);
  const hs = [];
  const k = 1 + rnd(3);
  for (let i = 0; i < k; i++) hs.push(`${pad}    ${hole(sc, pad, depth)}`);
  if (depth > 0 && rnd(3) !== 0) {
    const c = pick(conds);
    const a = body(depth - 1, sc, ind + 8, false, rnd(3));
    const b = body(depth - 1, sc, ind + 8, false, rnd(3));
    if (rnd(2) === 0) hs.push(`${pad}    {if ${c} then\n${a}\n${pad}     else\n${b}\n${pad}    }`);
    else hs.push(`${pad}    {case List.length model.xs of\n${pad}        0 →\n${a.replace(/^/gm, '    ')}\n\n${pad}        _ →\n${b.replace(/^/gm, '    ')}\n${pad}    }`);
  }
  const btn = top ? `${pad}    <nav>${BTN}</nav>\n` : '';
  return `${pad}<div>\n${btn}${hs.join('\n')}\n${pad}</div>`;
}
let BTN = '';
function body(depth, sc, ind, top, nl) {
  const pad = ' '.repeat(ind);
  const { L, sc: s2 } = lets(sc, pad, nl);
  const pre = L.length ? L.join('\n') + '\n\n' : '';
  if (depth > 0 && rnd(3) !== 0) {
    const c = pick(conds);
    const a = body(depth - 1, s2, ind + 4, top, rnd(4));
    const b = body(depth - 1, s2, ind + 4, top, rnd(4));
    if (rnd(2) === 0) return `${pre}${pad}if ${c} then\n${a}\n${pad}else\n${b}`;
    return `${pre}${pad}case model.a of\n${pad}    0 →\n${a.replace(/^/gm, '    ')}\n\n${pad}    _ →\n${b.replace(/^/gm, '    ')}`;
  }
  return pre + tree(depth, s2, ind, top);
}
const list = [];
for (let made = 0; made < N; made++) {
  hid = 0;
  const use = msgs.filter(() => rnd(3) !== 0);
  if (!use.some(([m]) => m === 'IncA')) use.push(msgs[msgs.length - 1]);
  BTN = use.map(([m]) => `<button id="${m}" onClick={${m}}>${m}</button>`).join('');
  const sc = { lists: [], ints: [], recs: [], mk: [], dicts: [], base: 0 };
  const b = body(DEPTH, sc, 4, true, process.env.TOPLETS ? 1 + rnd(4) : 0);
  const src = `${head(use)}

shelf : List Int → Html Msg
shelf v0 =
    v1 = List.length v0
    <section>{ints v0}#{String.fromInt v1}</section>


view : Model → Html Msg
view model =
${b}


main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, xs = [ 1, 2, 3 ], r = { ys = [ 5 ], k = 0 }, d = Dict.fromList [ ( 1, 1 ) ] }, update = update, view = view }
`;
  const d = path.join(out, `mw.${seed0}.${String(made).padStart(4, '0')}.live`);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  fs.writeFileSync(path.join(d, 'Types.beni'), types(use));
  fs.writeFileSync(path.join(d, 'Panel.beni'), panel);
  fs.writeFileSync(path.join(d, 'PLATFORM'), process.env.TEAPL ? 'platforms/browser-tea\n' : 'platforms/browser-inline\n');
  const steps = [];
  for (let i = 0; i < 10; i++) steps.push(`click #${pick(use)[0]}`);
  fs.writeFileSync(path.join(d, 'steps'), steps.join('\n') + '\n');
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
