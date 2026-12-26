// gen/vs3.mjs <out> [count] [seed]: random sequences of view-level lets and statements on browser-inline (the
// #3171 order), with helper, row, nested and both-arm shapes, writer helpers, and attribute, Show and handler holes.
// A base list ys, holders of it (closure, record, length, Debug-slot let, Maybe), one or two
// writes, statements reading ys, holders or written lets, at the view top or inside an arm. Each program
// is either safe in written order or must be refused.
//
// Kept from the _generators/ of the blind round blindRA (blindPC vs3.mjs, from blindOC vs2.mjs), with `prng.mjs`
// as its random source in place of a float LCG that cycled (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 400);
fs.mkdirSync(out, { recursive: true });
let seed = Number(process.argv[4] ?? 12345);
const seed0 = seed;
const next = prng(seed);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
const head = `import Debug
import Dict exposing (Dict)
import Html exposing (Html)
import List
import Log
import Set exposing (Set)
import String
import Tea


type Msg
    = IncA
    | IncB


type alias Model =
    a : Int
    b : Int
    xs : List Int


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


pushIt : List Int, Int → List Int
pushIt v x = List.push v x


update : Msg, Model → Model
update msg model =
    case msg of
        IncA →
            { model | a = model.a + 1 }

        IncB →
            { model | b = model.b + 1 }
`;
const mks = ['[ 1, 2 ]', 'List.copy model.xs', 'List.range 1 3', '[ model.a, 2 ]'];
const writers = [(v) => `List.push ${v} model.a`, (v) => `[ …${v}, model.a ]`, (v) => `List.set ${v} 0 model.a`, (v) => `${v} ++ [ model.a ]`, (v) => `List.insertAt ${v} 0 9`, (v) => `List.removeAt ${v} 0`, (v) => `List.pop ${v}`, (v) => `List.swap ${v} 0 1`, (v) => `pushIt ${v} 4`, (v) => `${v}.push 6`, (v) => `${v} ▷ List.set 1 3`, (v) => `(List.push _ 8) ${v}`];
const holders = [
  (h, v) => [`${h} = λ⊤ → ints ${v}`, `${h} ⊤`],
  (h, v) => [`${h} = { k = ${v} }`, `ints ${h}.k`],
  (h, v) => [`${h} = List.length ${v}`, `String.fromInt ${h}`],
  (h, v) => [`${h} = Debug.log "${h}" (ints ${v})`, `${h}`],
  (h, v) => [`${h} = Just ${v}`, `ints (Maybe.withDefault ${h} [])`],
  (h, v) => [`${h} = ( ${v}, 0 )`, `ints (Tuple.first ${h})`],
];
const stmts = [(e) => `Log.info "s ${'$'}{${e}}"`, (e) => `_ = Debug.log "d" (${e})`, (e) => `if model.a ≥ 0 then Log.info "i ${'$'}{${e}}"`];
const list = [];
const seen = new Set();
let made = 0, tries = 0;
while (made < N && tries < N * 20) {
  tries++;
  // events, in written order
  const ev = [];
  const defs = ['ys'];
  ev.push(`ys = ${pick(mks)}`);
  let cur = 'ys'; // the latest version
  let nw = 0, nh = 0;
  const live = []; // names readable
  const steps = 3 + rnd(5);
  const readable = [['ys', 'ints ys', 'ys', true]];
  for (let i = 0; i < steps; i++) {
    const k = rnd(10);
    if (k < 2 && nw < 2) { const nn = `z${nw}`; const src = rnd(4) === 0 && readable.some((x) => x[0] === 'ys') ? 'ys' : cur; ev.push(`${nn} = ${pick(writers)(src)}`); for (let j = readable.length - 1; j >= 0; j--) if (readable[j][2] === src && readable[j][3] && rnd(100) < 85) readable.splice(j, 1); readable.push([nn, `ints ${nn}`, nn, true]); cur = nn; nw++; }
    else if (k < 4) { const hn = `h${nh++}`; const cands = readable.filter(([n]) => !n.startsWith('h')); if (!cands.length) continue; const src = pick(cands)[0]; const hi = rnd(holders.length); const [d, r] = holders[hi](hn, src); ev.push(d); readable.push([hn, r, src, hi !== 2 && hi !== 3]); }
    else { if (!readable.length) continue; const [, r] = pick(readable); ev.push(pick(stmts)(r)); }
  }
  if (nw === 0) continue;
  // the body: top (all events at view level) or arm (split: first part at top, rest inside the then arm)
  const shape = pick(['top', 'arm', 'case', 'helper', 'row', 'nested', 'both', 'attr', 'show']);
  if (!readable.length) continue;
  const holeE = readable[readable.length - 1][1];
  const hole2 = pick(readable)[1];
  const ind = (s, n) => ' '.repeat(n) + s;
  const btn = (n) => [ind('<button id="a" onClick={IncA}>a</button>', n), ind('<button id="b" onClick={IncB}>b</button>', n)];
  const cut = 1 + rnd(ev.length - 1);
  const top = ev.slice(0, cut), arm = ev.slice(cut);
  const holes = (n) => [ind(`<p id="z">{${holeE}}</p>`, n), ind(`<p id="y">{${hole2}}</p>`, n)];
  let body, extra = '', viewBody = null;
  if (shape === 'show') body = [...ev.map((e) => ind(e, 4)), '', ind('<main>', 4), ...btn(8), ind('<Show when={if model.b > 0 then Just model.a else Nothing} keyed>', 8), ind(`{λq → <p id="z">{q}/{${holeE}}/{${hole2}}</p>}`, 12), ind('</Show>', 8), ind('</main>', 4)];
  else if (shape === 'top' || shape === 'attr') {
    const hs = shape === 'top' ? holes(12) : shape === 'attr' ? [ind(`<p id="z" title={${holeE}}>{${hole2}}</p>`, 12)] : [ind('<Show when={if model.a > 0 then Just model.a else Nothing} keyed>', 12), ind(`{λq → <p id="z">{q}/{${holeE}}/{${hole2}}</p>}`, 16), ind('</Show>', 12)];
    body = [...ev.map((e) => ind(e, 4)), '', ind('if model.b > 0 then', 4), ind('<main>', 8), ...btn(12), ...hs, ind('</main>', 8), ind('else', 4), ind('<main>', 8), ...btn(12), ind('</main>', 8)];
  } else if (shape === 'arm') body = [...top.map((e) => ind(e, 4)), '', ind('if model.b > 0 then', 4), ...arm.map((e) => ind(e, 8)), '', ind('<main>', 8), ...btn(12), ...holes(12), ind('</main>', 8), ind('else', 4), ind('<main>', 8), ...btn(12), ind('</main>', 8)];
  else if (shape === 'case') body = [...top.map((e) => ind(e, 4)), '', ind('case model.b of', 4), ind('0 →', 8), ind('<main>', 12), ...btn(16), ind('</main>', 12), '', ind('_ →', 8), ...arm.map((e) => ind(e, 12)), '', ind('<main>', 12), ...btn(16), ...holes(16), ind('</main>', 12)];
  else if (shape === 'both') body = [...top.map((e) => ind(e, 4)), '', ind('if model.b > 0 then', 4), ...arm.map((e) => ind(e, 8)), '', ind('<main>', 8), ...btn(12), ...holes(12), ind('</main>', 8), ind('else', 4), ind('<main>', 8), ...btn(12), ind(`<p id="w">{${hole2}}</p>`, 12), ind('</main>', 8)];
  else if (shape === 'nested') {
    const c2 = Math.max(0, rnd(arm.length + 1));
    const mid = arm.slice(0, c2), inner = arm.slice(c2);
    body = [...top.map((e) => ind(e, 4)), '', ind('if model.b > 0 then', 4), ...mid.map((e) => ind(e, 8)), '', ind('if model.a > 1 then', 8), ...inner.map((e) => ind(e, 12)), '', ind('<main>', 12), ...btn(16), ...holes(16), ind('</main>', 12), ind('else', 8), ind('<main>', 12), ...btn(16), ind('</main>', 12), ind('else', 4), ind('<main>', 8), ...btn(12), ind('</main>', 8)];
  } else if (shape === 'helper') {
    extra = '\n\npanel : Model → Html Msg\npanel model =\n' + [...ev.map((e) => ind(e, 4)), '', ind('if model.b > 0 then', 4), ind('<div>', 8), ...holes(12), ind('</div>', 8), ind('else', 4), ind('<div>', 8), ind('</div>', 8)].join('\n') + '\n';
    body = [ind('<main>', 4), ...btn(8), ind('{panel model}', 8), ind('</main>', 4)];
  } else {
    extra = '\n\nrow : Model, Int → Html Msg\nrow model q =\n' + [...ev.map((e) => ind(e.replace(/model\.a/g, '(model.a + q)'), 4)), '', ind('if model.b > 0 then', 4), ind(`<li>{${holeE}}/{${hole2}}</li>`, 8), ind('else', 4), ind('<li>{q}</li>', 8)].join('\n') + '\n';
    body = [ind('<main>', 4), ...btn(8), ind('<ul><For each={[ 1, 2 ]} keyed={False}>{λq → row model q}</For></ul>', 8), ind('</main>', 4)];
  }
  const src = `${head}${extra}\n\nview : Model → Html Msg\nview model =\n${body.join('\n')}\n\n\nmain : Tea.Program\nmain = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, xs = [ 7, 8 ] }, update = update, view = view }\n`;
  if (seen.has(src)) continue;
  seen.add(src);
  const d = path.join(out, `vs3.${seed0}.${String(made).padStart(4, '0')}.${shape}`);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  fs.writeFileSync(path.join(d, 'PLATFORM'), 'platforms/browser-inline\n');
  fs.writeFileSync(path.join(d, 'steps'), 'click #a\nclick #b\nclick #a\nclick #b\nclick #a\n');
  list.push(d);
  made++;
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
