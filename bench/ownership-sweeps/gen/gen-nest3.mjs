// gen/gen-nest3.mjs <out> [count] [seed]: random browser-inline views with lets at the view's top and
// in arms, nested branches (if / case) up to depth 3, holes that read lets at any depth, and at most one
// in-place write of `ys` among the lets (List.push, a spread, List.set, a user writer, or none). The live
// twin writes ys; the dead twin writes `List.copy ys`. The page is also a view helper (`panel`) or a
// For row function (`row`) at random. A program whose build is accepted must run as the copying
// reference does, and must never throw.
//
// Kept from the _generators/ of the blind round blindRA (blindPA gen-nest.mjs, blindQA), with `prng.mjs` as its random source
// in place of a float LCG that cycled (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
let seed = Number(process.argv[4] ?? 4242);
const seed0 = seed;
const next = prng(seed);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
fs.mkdirSync(out, { recursive: true });
const list = [];
const head = `import Html exposing (Html)
import List
import String
import Tea


type Msg
    = IncA
    | IncB


type alias Model =
    a : Int
    b : Int


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


bump : List Int, Int → List Int
bump q v = List.push q v


update : Msg, Model → Model
update msg model =
    case msg of
        IncA →
            { model | a = model.a + 1 }

        IncB →
            { model | b = model.b + 1 }
`;
const tail = `

main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0 }, update = update, view = view }
`;
const WR = {
  push: (v) => `List.push ${v} model.a`,
  spread: (v) => `[ …${v}, model.a ]`,
  set: (v) => `List.set ${v} 0 (model.a + 5)`,
  user: (v) => `bump ${v} model.a`,
};
const conds = ['model.a > 0', 'model.b > 0', 'model.a > 1', 'model.b > 1', 'model.a + model.b > 2'];
let uid = 0;
// a hole's text for an Int let
const showInt = (n) => `String.fromInt ${n}`;
// build a markup subtree. `ints` are Int-valued names in scope, `lists` list-valued names in scope.
function tree(depth, ints, lists, ind, top) {
  const pad = ' '.repeat(ind);
  const holes = [];
  const k = 1 + rnd(2);
  for (let i = 0; i < k; i++) {
    if (lists.length && rnd(3) === 0) holes.push(`${pad}    <p id="l${uid++}">{ints ${pick(lists)}}</p>`);
    else if (ints.length) holes.push(`${pad}    <p id="v${uid++}">{${showInt(pick(ints))}}</p>`);
  }
  if (depth > 0 && rnd(3) !== 0) {
    const c = pick(conds);
    if (rnd(2) === 0) {
      holes.push(`${pad}    {if ${c} then\n${tree(depth - 1, ints, lists, ind + 8, false)}\n${pad}     else\n${tree(depth - 1, ints, lists, ind + 8, false)}\n${pad}    }`);
    } else {
      holes.push(`${pad}    {case model.a of\n${pad}        0 →\n${tree(depth - 1, ints, lists, ind + 12, false)}\n\n${pad}        _ →\n${tree(depth - 1, ints, lists, ind + 12, false)}\n${pad}    }`);
    }
  }
  const btn = top ? `${pad}    <button id="a" onClick={IncA}>a</button>\n${pad}    <button id="b" onClick={IncB}>b</button>\n` : '';
  return `${pad}<div>\n${btn}${holes.join('\n')}\n${pad}</div>`;
}
// a body: optional arm lets, then either markup or a branch of two bodies
function body(depth, ints, lists, ind, top) {
  const pad = ' '.repeat(ind);
  let lets = '';
  ints = ints.slice();
  if (!top && ints.length && rnd(2) === 0) {
    const nm = `m${uid++}`;
    lets += `${pad}${nm} = ${pick(ints)} + ${1 + rnd(9)}\n`;
    ints.push(nm);
  }
  if (depth > 0 && rnd(2) === 0) {
    const c = pick(conds);
    return `${lets}${pad}if ${c} then\n${body(depth - 1, ints, lists, ind + 4, top)}\n${pad}else\n${body(depth - 1, ints, lists, ind + 4, top)}`;
  }
  const t = tree(depth, ints, lists, ind, top);
  return lets ? `${lets}\n${t}` : t;
}
let made = 0;
while (made < N) {
  uid = 0;
  const wn = pick(['push', 'spread', 'set', 'user', 'none', 'none']);
  const nl = 1 + rnd(3);
  const where = pick(['view', 'view', 'panel', 'row']);
  const lets = ['ys = [ 1, 2 ]'];
  const ints = [];
  const lists = [];
  const wpos = rnd(nl + 1); // the write goes after this many reader lets
  for (let i = 0; i < nl; i++) {
    if (wn !== 'none' && i === wpos) { lets.push(`zs = WRITE`); lists.push('zs'); }
    const nm = `n${i}`;
    const src = ints.length && rnd(3) === 0 ? `${pick(ints)} * 2` : pick(['List.length ys', 'model.a * 10', 'Maybe.withDefault (List.head ys) 0']);
    // a reader of ys after the write would be refused: only before it
    if (src.includes('ys') && wn !== 'none' && i > wpos) { lets.push(`${nm} = model.b + ${i}`); }
    else lets.push(`${nm} = ${src}`);
    ints.push(nm);
  }
  if (wn !== 'none' && wpos === nl) { lets.push(`zs = WRITE`); lists.push('zs'); }
  const bodyText = body(Number(process.argv[5] ?? 2), ints, lists, 4, true);
  const fn = (name, sig, args) => `${name} : ${sig}\n${name} ${args} =\n${lets.map((l) => '    ' + l).join('\n')}\n\n${bodyText}`;
  let decls;
  if (where === 'view') decls = fn('view', 'Model → Html Msg', 'model');
  else if (where === 'panel') decls = `${fn('panel', 'Model → Html Msg', 'model')}\n\n\nview : Model → Html Msg\nview model = <main>{panel model}</main>`;
  else decls = `${fn('row', 'Model, Int → Html Msg', 'model q')}\n\n\nview : Model → Html Msg\nview model =\n    <main>\n        <For each={[ 1 ]}>{λq → row model q}</For>\n    </main>`;
  const shape = `${where}.${wn}`;
  for (const twin of wn === 'none' ? ['none'] : ['live', 'dead']) {
    const src = head + '\n\n' + decls.replace('WRITE', wn === 'none' ? '' : WR[wn](twin === 'dead' ? '(List.copy ys)' : 'ys')) + tail;
    const d = path.join(out, `nest.${seed0}.${String(made).padStart(4, '0')}.${shape}.${twin}`);
    fs.mkdirSync(d, { recursive: true });
    fs.writeFileSync(path.join(d, 'Main.beni'), src);
    fs.writeFileSync(path.join(d, 'PLATFORM'), 'platforms/browser-inline\n');
    fs.writeFileSync(path.join(d, 'steps'), 'click #a\nclick #b\nclick #a\nclick #b\nclick #a\nclick #b\n');
    list.push(d);
  }
  made++;
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
