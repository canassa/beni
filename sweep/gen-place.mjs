// blindQA gen-place.mjs <out> [count] [seed] [depth]: random browser-inline views that thread one fresh
// list through a chain of in-place writes placed at different depths of nested if/case bodies, with
// reads of the chain before each write (lengths, statements, markup lets, attribute and handler holes),
// holes inside nested markup branches, For rows, keyed Show bodies and helper functions, unread writer
// lets, and markup lets shown once or twice. The live twin writes the chain; the dead twin writes
// `List.copy` of it. An accepted program must run as browser-reference does and never throw.
import fs from 'node:fs';
import path from 'node:path';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
let seed = Number(process.argv[4] ?? 777);
const DEPTH = Number(process.argv[5] ?? 4);
const seed0 = seed;
const rnd = (n) => { seed = (seed * 1103515245 + 12345) & 0x7fffffff; return (seed >>> 8) % n; };
const pick = (a) => a[rnd(a.length)];
fs.mkdirSync(out, { recursive: true });
const COUNT = process.env.COUNT === "1";
const T = (k, nm, e) => (COUNT ? `tick${k} "${nm}" (${e})` : e);
const head = `import Debug
import Dict exposing (Dict)
import Html exposing (Html)
import List
import Log
import String
import Tea


type Msg
    = IncA
    | IncB
    | Set Int


type alias Model =
    a : Int
    b : Int
    c : Int


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


bump : List Int, Int → List Int
bump q v = List.push q v


tickI : String, Int → Int
tickI s n =
    _ = Debug.log s 0
    n


tickL : String, List Int → List Int
tickL s xs =
    _ = Debug.log s 0
    xs


twice : List Int, Int → List Int
twice q v = List.push (List.push q v) (v + 1)


update : Msg, Model → Model
update msg model =
    case msg of
        IncA →
            { model | a = model.a + 1 }

        IncB →
            { model | b = model.b + 1 }

        Set n →
            { model | c = n }
`;
const tail = `

main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, c = 0 }, update = update, view = view }
`;
const WR = [
  (v) => `List.push ${v} 9`,
  (v) => `[ …${v}, model.a ]`,
  (v) => `List.set ${v} 0 (model.a + 5)`,
  (v) => `bump ${v} 4`,
  (v) => `twice ${v} model.b`,
  (v) => `${v} ▷ List.push 7`,
  (v) => `List.update ${v} 0 (λx → x + 100)`,
];
const conds = ['model.a > 0', 'model.b > 0', 'model.a > 1', 'model.b > 1', 'model.a + model.b > 2', 'model.c > 0'];
let uid = 0;
let armDepth = 0;
let curWhere = "view";
let twin = 'live';
let btns = [];
const src = (v) => (twin === 'dead' ? `(List.copy ${v})` : v);
const P = (n) => ' '.repeat(n);
// env: { cur: list name readable and writable or null, ints: [names], frozen: [list names never written] }
function hole(env) {
  const r = rnd(10);
  if (env.cur && r < 4) return `{ints ${env.cur}}`;
  if (env.cur && r < 5) return `{String.fromInt (List.length ${env.cur})}`;
  if (env.ints.length) return `{String.fromInt ${pick(env.ints)}}`;
  return `{String.fromInt model.a}`;
}
function intExpr(env) {
  if (env.ints.length && rnd(2)) return `${pick(env.ints)} + 1`;
  return pick(['model.a', 'model.b * 2', 'model.c']);
}
function tree(depth, env, ind, top) {
  const pad = P(ind);
  const kids = [];
  if (top) kids.push(`${pad}    <button id="a" onClick={IncA}>a</button>`, `${pad}    <button id="b" onClick={IncB}>b</button>`);
  let hasS = false;
  const k = 1 + rnd(3);
  for (let i = 0; i < k; i++) {
    const r = rnd(12);
    const id = `e${uid++}`;
    if (r < 4) kids.push(`${pad}    <p id="${id}">${hole(env)}</p>`);
    else if (r === 4 && env.cur) kids.push(`${pad}    <p id="${id}" title={ints ${env.cur}}>t</p>`);
    else if (r === 5 && env.cur && top && !hasS) { kids.push(`${pad}    <button id="s" onClick={Set (List.length ${env.cur} + model.a)}>s</button>`); hasS = true; }
    else if (r === 6) kids.push(`${pad}    <ul id="${id}"><For each={[ 1, 2 ]} keyed={False}>{λw → <li>{String.fromInt (w + ${intExpr(env)})}</li>}</For></ul>`);
    else if (r === 7 && env.cur) kids.push(`${pad}    <ul id="${id}"><For each={${env.cur}} keyed={False}>{λw → <li>{String.fromInt w}</li>}</For></ul>`);
    else if (r === 8 && top && armDepth === 0 && curWhere === "view") kids.push(`${pad}    <section id="${id}"><Show when={if ${pick(conds)} then Just (${intExpr(env)}) else Nothing} keyed>{λk → <b>{String.fromInt (k + ${intExpr(env)})}</b>}</Show></section>`);
    else if (r === 9 && env.marks.length) kids.push(`${pad}    {${pick(env.marks)}}`);
    else kids.push(`${pad}    <p id="${id}">${hole(env)}</p>`);
  }
  if (depth > 0 && rnd(3) !== 0) {
    const c = pick(conds);
    if (rnd(2) === 0) kids.push(`${pad}    {if ${c} then\n${tree(depth - 1, env, ind + 8, false)}\n${pad}     else\n${tree(depth - 1, env, ind + 8, false)}\n${pad}    }`);
    else kids.push(`${pad}    {case model.a of\n${pad}        0 →\n${tree(depth - 1, env, ind + 12, false)}\n\n${pad}        _ →\n${tree(depth - 1, env, ind + 12, false)}\n${pad}    }`);
  }
  if (top && !hasS) kids.push(`${pad}    <button id="s" onClick={Set model.a}>s</button>`);
  return `${pad}<div>\n${kids.join('\n')}\n${pad}</div>`;
}
function copyEnv(e) { return { cur: e.cur, ints: e.ints.slice(), marks: e.marks.slice() }; }
// lets of one body; a write consumes cur
function lets(env, ind, n) {
  const pad = P(ind);
  const ls = [];
  for (let i = 0; i < n; i++) {
    const r = rnd(10);
    if (env.cur && r < 4) {
      const nm = `z${uid++}`;
      ls.push(`${pad}${nm} = ${T("L", nm, pick(WR)(src(env.cur)))}`);
      // the written list's earlier markup lets would read the old value: drop them from what may be shown
      env.marks = [];
      env.cur = nm;
    } else if (env.cur && r < 6) {
      const nm = `n${uid++}`;
      ls.push(`${pad}${nm} = ${T("I", nm, pick([`List.length ${env.cur}`, `Maybe.withDefault (List.head ${env.cur}) 0`, `List.foldl ${env.cur} 0 (λx s → x + s)`]))}`);
      env.ints.push(nm);
    } else if (env.cur && r === 6) {
      ls.push(`${pad}Log.info (ints ${env.cur})`);
    } else if (env.cur && r === 7) {
      const nm = `m${uid++}`;
      ls.push(`${pad}${nm} = <p id="${nm}">{ints ${env.cur}}</p>`);
      env.marks.push(nm);
    } else if (env.cur && r === 8 && rnd(2)) {
      // an unread writer let: the chain ends here
      { const un = `u${uid++}`; ls.push(`${pad}${un} = ${T("L", un, pick(WR)(src(env.cur)))}`); }
      env.cur = null;
      env.marks = [];
    } else {
      const nm = `k${uid++}`;
      ls.push(`${pad}${nm} = ${T("I", nm, intExpr(env))}`);
      env.ints.push(nm);
    }
  }
  return ls;
}
function body(depth, env, ind, top) {
  const pad = P(ind);
  env = copyEnv(env);
  const ls = lets(env, ind, top ? 1 + rnd(3) : rnd(3));
  let rest;
  if (depth > 0 && rnd(3) !== 0) {
    const c = pick(conds);
    if (rnd(3) === 0) { armDepth++; rest = `${pad}case model.b of\n${pad}    0 →\n${body(depth - 1, env, ind + 8, top)}\n\n${pad}    _ →\n${body(depth - 1, env, ind + 8, top)}`; }
    else { armDepth++; rest = `${pad}if ${c} then\n${body(depth - 1, env, ind + 4, top)}\n${pad}else\n${body(depth - 1, env, ind + 4, top)}`; }
    armDepth--;
  } else rest = tree(depth, env, ind, top);
  return ls.length ? `${ls.join('\n')}\n\n${rest}` : rest;
}
const list = [];
let made = 0;
while (made < N) {
  const s0 = seed;
  const where = pick(['view', 'view', 'view', 'panel', 'panel2', 'row']);
  const shape = where;
  curWhere = where;
  for (twin of ['live', 'dead']) {
    seed = s0;
    rnd(1);
    uid = 0; btns = [];
    const env = { cur: 'ys', ints: [], marks: [] };
    const b = body(DEPTH, env, 4, true);
    const fn = (name, sig, args) => `${name} : ${sig}\n${name} ${args} =\n    ys = [ 1, 2 ]\n\n${b}`;
    let decls;
    if (where === 'view') decls = fn('view', 'Model → Html Msg', 'model');
    else if (where === 'panel') decls = `${fn('panel', 'Model → Html Msg', 'model')}\n\n\nview : Model → Html Msg\nview model = <main>{panel model}</main>`;
    else if (where === 'panel2') decls = `${fn('panel', 'Model → Html Msg', 'model')}\n\n\nview : Model → Html Msg\nview model =\n    <main>\n        {panel model}\n        {if model.a > 1 then panel model else <i>x</i>}\n    </main>`;
    else decls = `${fn('row', 'Model, Int → Html Msg', 'model q')}\n\n\nview : Model → Html Msg\nview model =\n    <main>\n        <For each={[ 1 ]} keyed={False}>{λq → row model q}</For>\n    </main>`;
    const text = head + '\n\n' + decls + tail;
    const d = path.join(out, `${COUNT ? "count" : "place"}.${seed0}.${String(made).padStart(4, '0')}.${shape}.${twin}`);
    fs.mkdirSync(d, { recursive: true });
    fs.writeFileSync(path.join(d, 'Main.beni'), text);
    fs.writeFileSync(path.join(d, 'PLATFORM'), 'platforms/browser-inline\n');
    const st = ['click #a', 'click #b', 'click #a', 'click #b', 'click #a', 'click #b'];
    // a handler button is clicked only where it is shown at the top level of the first body (best effort)
    st.splice(3, 0, 'click #s');
    st.push('click #s', 'click #a');
    fs.writeFileSync(path.join(d, 'steps'), st.join('\n') + '\n');
    list.push(d);
  }
  made++;
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
