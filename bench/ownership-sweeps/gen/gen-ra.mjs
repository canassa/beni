// gen/gen-ra.mjs <out> [count] [seed] [depth]: random browser-inline markup functions whose scopes REUSE names.
// Each scope's names start where its parent's end, so sibling scopes (two arms, two rows, two holes, a
// helper and the view) bind the same names to different values; nested `For` rows name their parameter
// by depth. Lists start as constant literals (`[ 3, 4 ]`, `[]`) as often as from the model, so a lowering
// that hoists or caches a constant is written twice. Every scope draws lets: a list, a reader, an in-place
// write, a write nobody reads, a scalar chain, a markup-list let, a named root read by a nested branch.
// Holes read names at any depth, in nested `if`/`case`, in attributes, in `For` rows, in `Html.map` of a
// child piece whose own lets reuse the same names. The live twin writes as generated; the dead twin wraps
// every written operand in `List.copy`.
//
// Kept from the _generators/ of the blind round blindRA, with `prng.mjs` as its random source
// in place of a float LCG that cycled (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
let seed = Number(process.argv[4] ?? 9101);
const DEPTH = Number(process.argv[5] ?? 3);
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
    | Set Int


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

        Set k →
            { model | a = k }
`;
const tail = `

main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0 }, update = update, view = view }
`;
const conds = ['model.a > 0', 'model.b > 0', 'model.a > 1', 'model.b > 1', 'model.a + model.b > 2', 'model.a == model.b', 'model.a > 2'];
let hid = 0;
const cp = (v, twin) => (twin === 'dead' ? `(List.copy ${v})` : v);
function writeOf(v) {
  return pick([
    (t) => `List.push ${cp(v, t)} model.a`,
    (t) => `[ …${cp(v, t)}, model.b ]`,
    (t) => `List.set ${cp(v, t)} 0 (model.a + 5)`,
    (t) => `bump ${cp(v, t)} 7`,
    (t) => `List.push (List.push ${cp(v, t)} 3) 4`,
    (t) => `${cp(v, t)} ▷ List.push 8`,
  ]);
}
const lit = (sc) => pick([`[ ${1 + rnd(5)}, ${rnd(9)} ]`, `[ ${rnd(9)} ]`, `[ ${1 + rnd(5)}, model.a ]`, `[ model.b ]`, `List.range 0 model.a`, `[ ${sc.p ? sc.p : 'model.b'} ]`]);
// sc: { ints, lists, mk, base (next name index), p (row parameter in scope or null) }
function lets(sc0, pad, n) {
  const lines = [];
  const sc = { ints: sc0.ints.slice(), lists: sc0.lists.slice(), mk: sc0.mk.slice(), base: sc0.base, p: sc0.p, d: sc0.d, w: new Set(sc0.w) };
  const wl = () => sc.lists.filter((x) => sc.w.has(x));
  for (let i = 0; i < n; i++) {
    const nm = `v${sc.base++}`;
    const r = rnd(12);
    if (r < 3 || sc.lists.length === 0) {
      const l = lit(sc);
      const lab = `${nm}.${hid++}`;
      lines.push(() => process.env.COUNT ? `${pad}${nm} = Debug.log "${lab}" (${l})` : `${pad}${nm} = ${l}`);
      sc.lists.push(nm);
      sc.w.add(nm);
    } else if (r < 5) {
      const v = pick(sc.lists);
      const s = pick([`List.length ${v}`, `Maybe.withDefault (List.head ${v}) 0`, `List.sum ${v}`]);
      const lab = `${nm}.${hid++}`;
      lines.push(() => process.env.COUNT ? `${pad}${nm} = Debug.log "${lab}" (${s})` : `${pad}${nm} = ${s}`);
      sc.ints.push(nm);
    } else if (r < 8 && wl().length) {
      const v = pick(wl());
      const w = writeOf(v);
      lines.push((t) => `${pad}${nm} = ${w(t)}`);
      sc.lists = sc.lists.filter((x) => x !== v);
      if (rnd(4) !== 0) { sc.lists.push(nm); sc.w.add(nm); }
    } else if (r < 9 && sc.ints.length) {
      const v = pick(sc.ints);
      const lab = `${nm}.${hid++}`;
      lines.push(() => process.env.COUNT ? `${pad}${nm} = Debug.log "${lab}" (${v} * 3 + model.b)` : `${pad}${nm} = ${v} * 3 + model.b`);
      sc.ints.push(nm);
    } else if (r < 11) {
      const v = pick(sc.lists.concat(sc.ints));
      const e = sc.lists.includes(v) ? `ints ${v}` : `String.fromInt ${v}`;
      sc.w.delete(v);
      const id = `s${hid++}`;
      lines.push(() => `${pad}${nm} = [ <span id="${id}">{${e}}</span> ]`);
      sc.mk.push(nm);
    } else if (wl().length) {
      const v = pick(wl());
      const w = writeOf(v);
      lines.push((t) => `${pad}_ = ${w(t)}`);
      sc.lists = sc.lists.filter((x) => x !== v);
    }
  }
  return { lines, sc };
}
function hole(sc, pad, depth) {
  const opts = [];
  const fz = (v) => { sc.w.delete(v); return v; };
  if (sc.lists.length) opts.push(() => `<p id="l${hid++}">{ints ${fz(pick(sc.lists))}}</p>`);
  if (sc.ints.length) opts.push(() => `<p id="v${hid++}" class={"k${'${'}String.fromInt ${pick(sc.ints)}}"}>{String.fromInt ${pick(sc.ints)}}</p>`);
  if (sc.mk.length) opts.push(() => `<div id="m${hid++}">{${pick(sc.mk)}}</div>`);
  if (sc.lists.length && depth > 0) {
    opts.push(() => {
      const q = process.env.PNAME ? `v${sc.base}` : `q${sc.d}`;
      const inner = { ints: sc.ints.concat([q]), lists: sc.lists.slice(), mk: sc.mk.slice(), base: sc.base + (process.env.PNAME ? 1 : 0), p: q, d: sc.d + 1, w: new Set() };
      const ea = fz(pick(sc.lists));
      const b = body(depth - 1, inner, pad.length + 8, false, rnd(3));
      return (t) => `<For each={${ea}}>{λ${q} →\n${b(t)}\n${pad}    }</For>`;
    });
  }
  if (sc.ints.length) opts.push(() => `{Html.map (child ${pick(sc.ints)}) λm → Set m}`);
  opts.push(() => `<p id="c${hid++}">{String.fromInt model.a}</p>`);
  return pick(opts)();
}
function tree(depth, sc, ind, top) {
  const pad = ' '.repeat(ind);
  const holes = [];
  const k = 1 + rnd(3);
  for (let i = 0; i < k; i++) { const h = hole(sc, pad, depth); holes.push(typeof h === 'function' ? h : () => h); }
  if (depth > 0 && rnd(3) !== 0) {
    const c = pick(conds);
    const f = rnd(2);
    const a = body(depth - 1, { ...sc, w: new Set(sc.w) }, ind + 8, false, rnd(3));
    const b = body(depth - 1, { ...sc, w: new Set(sc.w) }, ind + 8, false, rnd(3));
    if (f === 0) holes.push((t) => `{if ${c} then\n${a(t)}\n${pad}     else\n${b(t)}\n${pad}    }`);
    else holes.push((t) => `{case model.a of\n${pad}        0 →\n${a(t).replace(/^/gm, '    ')}\n\n${pad}        _ →\n${b(t).replace(/^/gm, '    ')}\n${pad}    }`);
  }
  const btn = top ? `${pad}    <button id="a" onClick={IncA}>a</button>\n${pad}    <button id="b" onClick={IncB}>b</button>\n` : '';
  return (t) => `${pad}<div>\n${btn}${holes.map((h) => `${pad}    ${h(t)}`).join('\n')}\n${pad}</div>`;
}
function body(depth, sc, ind, top, nl) {
  const pad = ' '.repeat(ind);
  const L = lets(sc, pad, nl);
  const pre = (t) => (L.lines.length ? L.lines.map((f) => f(t)).join('\n') + '\n\n' : '');
  if (depth > 0 && rnd(3) !== 0) {
    const c = pick(conds);
    const a = body(depth - 1, L.sc, ind + 4, top, rnd(4));
    const b = body(depth - 1, L.sc, ind + 4, top, rnd(4));
    if (rnd(2) === 0) return (t) => `${pre(t)}${pad}if ${c} then\n${a(t)}\n${pad}else\n${b(t)}`;
    return (t) => `${pre(t)}${pad}case model.b of\n${pad}    0 →\n${a(t).replace(/^/gm, '    ')}\n\n${pad}    _ →\n${b(t).replace(/^/gm, '    ')}`;
  }
  const tr = tree(depth, L.sc, ind, top);
  return (t) => `${pre(t)}${tr(t)}`;
}
// the child piece reuses the names v0.. of the view
function childFn() {
  const sc = { ints: ['k'], lists: [], mk: [], base: 0, p: null, d: 0, w: new Set() };
  const L = lets(sc, '    ', 1 + rnd(3));
  const s = L.sc;
  const n = s.ints.length ? pick(s.ints) : 'k';
  const shown = s.lists.length ? `ints ${pick(s.lists)}` : `String.fromInt ${n}`;
  return (t) => `child : Int → Html Int\nchild k =\n${L.lines.map((f) => f(t).replace(/model\.[ab]/g, 'k')).join('\n')}\n    <i>{${shown}}${process.env.CHILDK ? "{String.fromInt k}" : ""}</i>`;
}
let made = 0;
while (made < N) {
  hid = 0;
  const where = process.env.PIECE ? pick(['piece', 'piece2']) : pick(['view', 'view', 'panel', 'panel2', 'row']);
  const sc = { ints: [], lists: [], mk: [], base: 0, p: null, d: 0, w: new Set() };
  const bodyF = body(DEPTH, sc, 4, true, 1 + rnd(4));
  const ch = childFn();
  const fn = (name, sig, args, t) => `${name} : ${sig}\n${name} ${args} =\n${bodyF(t)}`;
  const decls = (t) => {
    const c = ch(t) + '\n\n\n';
    if (where === 'view') return c + fn('view', 'Model → Html Msg', 'model', t);
    if (where === 'panel') return `${c}${fn('panel', 'Model → Html Msg', 'model', t)}\n\n\nview : Model → Html Msg\nview model =\n    v0 = [ model.b, 1 ]\n    <main>{panel model}<b id="top">{ints v0}</b></main>`;
    if (where === 'panel2') return `${c}${fn('panel', 'Model → Html Msg', 'model', t)}\n\n\nview : Model → Html Msg\nview model = <main>{panel model}{panel { a = model.b, b = model.a }}</main>`;
    return `${c}${fn('row', 'Model, Int → Html Msg', 'model q9', t)}\n\n\nview : Model → Html Msg\nview model =\n    <main>\n        <For each={[ 1, 2 ]}>{λq9 → row model q9}</For>\n    </main>`;
  };
  for (const twin of ['live', 'dead']) {
    const piece = where.startsWith('piece');
    const sub = piece ? head.replace(/^type /gm, 'pub type ').replace(/^update :/m, 'pub update :') + '\n\n' + ch(twin) + '\n\n\n' + fn('pub view', 'Model → Html Msg', 'model', twin).replace(/^pub view model =/m, 'view model =') + '\n' : null;
    const two = where === 'piece2' ? '{Html.map (Sub.view model.s) SubMsg}' : '';
    const ssrMain = `\n\nmain : Program\nmain =\n    Node.printLines\n        [ Ssr.render (view { a = 0, b = 0 })\n        , Ssr.render (view { a = 1, b = 0 })\n        , Ssr.render (view { a = 1, b = 1 })\n        , Ssr.render (view { a = 2, b = 1 })\n        , Ssr.render (view { a = 3, b = 2 })\n        , Ssr.render (view { a = 0, b = 3 })\n        ]\n`;
    const SSR = !!process.env.SSR && !piece;
    const DOM = !!process.env.DOM && !piece;
    const domMain = `\n\nmain : Browser.Program\nmain = Browser.program { init = λ⊤ → { a = 0, b = 0 }, update = update, view = view }\n`;
    const src = DOM ? (head.replace(/^import Tea\n/m, 'import Browser\n') + '\n\n' + decls(twin) + domMain) : SSR ? (head.replace(/^import Tea\n/m, 'import Node exposing (Program)\nimport Ssr\n') + '\n\n' + decls(twin) + ssrMain) : piece ? `import Html exposing (Html)\nimport Sub\nimport Tea\n\n\ntype alias Model =\n    s : Sub.Model\n\n\ntype Msg\n    = SubMsg Sub.Msg\n\n\nupdate : Msg, Model → Model\nupdate msg model =\n    case msg of\n        SubMsg m →\n            { model | s = Sub.update m model.s }\n\n\nview : Model → Html Msg\nview model = <main>{Html.map (Sub.view model.s) SubMsg}${two}</main>\n\n\nmain : Tea.Program\nmain = Tea.sandbox { init = λ⊤ → { s = { a = 0, b = 0 } }, update = update, view = view }\n` : head + '\n\n' + decls(twin) + tail;
    const d = path.join(out, `ra.${seed0}.${String(made).padStart(4, '0')}.${where}.${twin}`);
    fs.mkdirSync(d, { recursive: true });
    fs.writeFileSync(path.join(d, 'Main.beni'), src);
    if (sub) fs.writeFileSync(path.join(d, 'Sub.beni'), sub);
    if (!SSR) fs.writeFileSync(path.join(d, 'PLATFORM'), DOM ? 'platforms/browser\n' : process.env.TEAPL ? 'platforms/browser-tea\n' : 'platforms/browser-inline\n');
    if (!SSR) fs.writeFileSync(path.join(d, 'steps'), 'click #a\nclick #b\nclick #a\nclick #b\nclick #a\nclick #a\nclick #b\n');
    list.push(d);
  }
  made++;
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
