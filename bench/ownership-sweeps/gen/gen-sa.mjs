// gen/gen-sa.mjs <out> [count] [seed] [depth] [mods]: browser-inline pages over a CHAIN of modules
// (Main → M1 → M2 → … → Mn). Every module's pub pieces may branch, carry statements, unread
// Debug lets, in-place writes of fresh lists, markup lets, same-module helpers (with and without
// statements), For rows and Show bodies that call pieces of deeper modules. Main's view places
// such calls at random depths of nested if/case arms, in rows, in Show bodies, in Html.map
// children and in component children. Env: SSR=1 (node, Ssr.render), TEA=1 (browser-tea),
// DOM=1 (browser, Browser.program), NOSTMT=1 (no statements), NODEBUG=1.
//
// Kept from the _generators/ of the blind round blindSA, with `prng.mjs` as its random source in place of
// its own 31-bit LCG on `Math.imul`, so that every generator of this folder has one source (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 200);
let seed = Number(process.argv[4] ?? 7001);
const DEPTH = Number(process.argv[5] ?? 3);
const MODS = Number(process.argv[6] ?? 3);
const seed0 = seed;
const next = prng(seed);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
const E = process.env;
fs.mkdirSync(out, { recursive: true });
let lab = 0;
const dbg = (tag, e) => E.NODEBUG ? e : `Debug.log "${tag}${lab++}" (${e})`;

const types = `pub type Msg
    = IncA
    | IncB
    | PushX
    | SetX
    | Set Int


pub type alias Model =
    a : Int
    b : Int
    xs : List Int
`;
// a module: name, the deeper modules it may call, its pub pieces (name list) filled below
function genModule(mi, deeper) {
  const name = `M${mi}`;
  const pieces = [];
  const helpers = [];
  const np = 1 + rnd(3);
  const nh = rnd(3);
  const body = [];
  for (let h = 0; h < nh; h++) {
    const hn = `h${h}`;
    helpers.push(hn);
    body.push(fnDef(`${name}.${hn}`, hn, false, deeper, helpers.slice(0, h), 1));
  }
  for (let p = 0; p < np; p++) {
    const pn = `p${p}`;
    pieces.push(pn);
    body.push(fnDef(`${name}.${pn}`, pn, true, deeper, helpers, 2));
  }
  const imports = ['Debug', 'Html exposing (Html)', 'List', 'Maybe', 'String', 'Types exposing (Model, Msg, IncA, IncB, PushX, SetX, Set)', ...deeper.map((d) => d.name)];
  const src = `${imports.map((i) => `import ${i}`).join('\n')}


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


${body.join('\n\n\n')}
`;
  return { name, pieces, src };
}
// a function k zs → Html Msg
function fnDef(tag, fname, isPub, deeper, localHelpers, depth) {
  const sc = { ints: ['k'], lists: ['zs'], mk: [] };
  const lines = [];
  const nl = rnd(4);
  for (let i = 0; i < nl; i++) lines.push(...letLine(tag, sc, '    ', i));
  const m = markup(tag, sc, '    ', depth, deeper, localHelpers);
  return `${isPub ? 'pub ' : ''}${fname} : Int, List Int → Html Msg
${fname} k zs =
${lines.join('\n')}${lines.length ? '\n\n' : ''}${m}`;
}
function letLine(tag, sc, pad, i) {
  const nm = `v${sc.ints.length + sc.lists.length + sc.mk.length}x${i}`;
  const r = rnd(12);
  const si = sc.ints.slice(), sl = sc.lists.slice();
  const I = () => pick(si), L = () => pick(sl);
  if (r < 2) { sc.lists.push(nm); return [`${pad}${nm} = List.set [ ${I()}, 2, 3 ] 0 (${I()} + 1)`]; }
  if (r < 3) { sc.lists.push(nm); return [`${pad}${nm} = List.push (List.copy ${L()}) ${I()}`]; }
  if (r < 5) { sc.ints.push(nm); return [`${pad}${nm} = ${pick([`List.length ${L()} + ${I()}`, `Maybe.withDefault (List.head ${L()}) ${I()}`, `List.sum ${L()}`])}`]; }
  if (r < 6) { sc.ints.push(nm); return [`${pad}${nm} = ${E.NODEBUG ? I() : dbg(tag + '.r', I())}`]; }
  if (r < 7 && !E.NOSTMT && !E.NODEBUG && (tag !== "Main" || E.MAINSTMT)) return [`${pad}_ = Debug.log "${tag}.s${lab++}" ${I()}`];
  if (r < 8 && !E.NODEBUG) return [`${pad}${nm} = Debug.log "${tag}.u${lab++}" ${I()}`]; // unread
  if (r < 9 && (E.MK || rnd(8) === 0)) { sc.mk.push(nm); return [`${pad}${nm} = <em>{String.fromInt ${I()}}</em>`]; }
  if (r < 10) { sc.ints.push(nm); return [`${pad}${nm} = if ${I()} > 1 then ${I()} + 1 else ${dbg(tag + '.c', I())}`]; }
  sc.lists.push(nm); return [`${pad}${nm} = List.map ${L()} λq → q + ${I()}`];
}
function hole(tag, sc, pad, depth, deeper, localHelpers) {
  const I = () => pick(sc.ints), L = () => pick(sc.lists);
  const opts = [
    () => `<b>{String.fromInt ${I()}}</b>`,
    () => `<i>{ints ${L()}}</i>`,
  ];
  if (sc.mk.length && (!sc.arm || E.MK)) opts.push(() => `{${pick(sc.mk)}}`);
  if (deeper.length) {
    const call = () => { const d = pick(deeper); return `${d.name}.${pick(d.pieces)} ${I()} ${L()}`; };
    opts.push(() => `{${call()}}`, () => `{${call()}}`, () => `<section>{${call()}}</section>`);
    opts.push(() => { const d = pick(deeper); return `<ul><For each={${L()}} keyed={False}>{λq → <li>{${d.name}.${pick(d.pieces)} q ${L()}}</li>}</For></ul>`; });
    opts.push(() => { const d = pick(deeper); return `<ul><For each={${L()}}>{λq → <li>{${d.name}.${pick(d.pieces)} (q + 1) ${L()}}</li>}</For></ul>`; });
    if ((tag === "Main" && !sc.arm) || E.SHOWARM) opts.push(() => { const d = pick(deeper); return `<Show when={List.head ${L()}} keyed fallback={<s>none</s>}>{λh → ${d.name}.${pick(d.pieces)} h ${L()}}</Show>`; });
  }
  if (tag === "Main" && E.COMP) opts.push(() => `<Comp n={${I()}} zs={${L()}}>${hole(tag, { ...sc, arm: true }, pad, 0, deeper, localHelpers)}</Comp>`);
  if (localHelpers.length) opts.push(() => `{${pick(localHelpers)} ${I()} ${L()}}`, () => `{${pick(localHelpers)} (${I()} + 1) ${L()}}`);
  return pick(opts)();
}
function markup(tag, sc, pad, depth, deeper, localHelpers) {
  if (depth > 0 && rnd(2) === 0) {
    const c = `${pick(sc.ints)} > ${rnd(3)}`;
    const sub = () => {
      const s2 = { ints: sc.ints.slice(), lists: sc.lists.slice(), mk: sc.mk.slice(), arm: true };
      const ls = [];
      const n = rnd(3);
      for (let i = 0; i < n; i++) ls.push(...letLine(tag, s2, pad + '    ', 100 + lab));
      return (ls.length ? ls.join('\n') + '\n\n' : '') + markup(tag, s2, pad + '    ', depth - 1, deeper, localHelpers);
    };
    if (rnd(3) === 0) return `${pad}case ${pick(sc.ints)} of\n${pad}    0 →\n${sub().replace(/^/gm, '    ')}\n\n${pad}    _ →\n${sub().replace(/^/gm, '    ')}`;
    return `${pad}if ${c} then\n${sub()}\n${pad}else\n${sub()}`;
  }
  const hs = [];
  const k = 1 + rnd(3);
  for (let i = 0; i < k; i++) hs.push(hole(tag, sc, pad, depth, deeper, localHelpers));
  if (depth > 0 && rnd(2) === 0) {
    const s2 = { ints: sc.ints.slice(), lists: sc.lists.slice(), mk: sc.mk.slice(), arm: true };
    const a = hole(tag, s2, pad, depth, deeper, localHelpers), b = hole(tag, s2, pad, depth, deeper, localHelpers);
    hs.push(`{if ${pick(sc.ints)} > ${rnd(3)} then <span>${a}</span> else <span>${b}</span>}`);
  }
  return `${pad}<div class="${tag.replace(/\./g, '-')}">${hs.join('')}</div>`;
}

const list = [];
for (let made = 0; made < N; made++) {
  lab = 0;
  const mods = [];
  // build from the leaf up: M{MODS} is the leaf
  for (let mi = MODS; mi >= 1; mi--) {
    const deeper = mods.filter(() => rnd(3) !== 0);
    if (mods.length && !deeper.length) deeper.push(mods[0]);
    // keep the chain: always reach the next deeper one
    if (mods.length && !deeper.includes(mods[mods.length - 1])) deeper.push(mods[mods.length - 1]);
    mods.push(genModule(mi, deeper));
  }
  // Main: lets over the model, nested arms, holes that call any module
  const sc = { ints: ['model.a', 'model.b'], lists: ['model.xs'], mk: [] };
  const top = [];
  const nl = rnd(4);
  for (let i = 0; i < nl; i++) top.push(...letLine('Main', sc, '    ', i));
  const callable = mods.slice();
  const mainHelpers = ['mh0', 'mh1'];
  const mh = [
    fnDef('Main.mh0', 'mh0', false, callable.slice(-1), [], 1),
    fnDef('Main.mh1', 'mh1', false, callable, ['mh0'], 2),
  ];
  function view(depth, sc, pad) {
    if (depth > 0 && rnd(4) !== 0) {
      const sub = () => {
        const s2 = { ints: sc.ints.slice(), lists: sc.lists.slice(), mk: sc.mk.slice(), arm: true };
        const ls = [];
        const n = rnd(3);
        for (let i = 0; i < n; i++) ls.push(...letLine('Main', s2, pad + '    ', 200 + lab));
        return (ls.length ? ls.join('\n') + '\n\n' : '') + view(depth - 1, s2, pad + '    ');
      };
      const c = pick(['model.a > 1', 'model.b > 0', 'List.length model.xs > 3', 'model.a > 2', `${pick(sc.ints)} > 1`]);
      if (rnd(3) === 0) return `${pad}case model.a of\n${pad}    0 →\n${sub().replace(/^/gm, '    ')}\n\n${pad}    _ →\n${sub().replace(/^/gm, '    ')}`;
      return `${pad}if ${c} then\n${sub()}\n${pad}else\n${sub()}`;
    }
    const hs = [];
    const k = 1 + rnd(3);
    for (let i = 0; i < k; i++) {
      const r = rnd(10);
      if (r === 0 && !E.SSR) { const d = pick(mods); hs.push(`{Html.map (${d.name}.${pick(d.pieces)} ${pick(sc.ints)} ${pick(sc.lists)}) identity}`); }
      else hs.push(hole('Main', sc, pad, depth, mods, mainHelpers));
    }
    return `${pad}<div>${E.SSR ? '' : NAV}${hs.join('')}</div>`;
  }
  const NAV = '<nav><button id="IncA" onClick={IncA}>a</button><button id="IncB" onClick={IncB}>b</button><button id="PushX" onClick={PushX}>p</button><button id="SetX" onClick={SetX}>s</button></nav>';
  const vb = view(DEPTH, sc, '    ');
  const plat = E.SSR ? 'node' : E.TEA ? 'tea' : E.DOM ? 'dom' : 'inline';
  const imports = ['Debug', 'Html exposing (Html)', 'List', 'Maybe', 'String', 'Types exposing (Model, Msg, IncA, IncB, PushX, SetX, Set)', ...mods.map((m) => m.name), ...(E.COMP ? ["Comp"] : [])];
  if (plat === 'node') imports.push('Node', 'Ssr');
  else if (plat === 'dom') imports.push('Browser');
  else imports.push('Tea');
  const upd = `update : Msg, Model → Model
update msg model =
    case msg of
        IncA →
            { model | a = model.a + 1 }

        IncB →
            { model | b = model.b + 1 }

        PushX →
            { model | xs = List.push model.xs model.a }

        SetX →
            { model | xs = List.set model.xs 0 (model.a + 10) }

        Set n →
            { model | a = n }
`;
  let mainDecl;
  if (plat === 'node') mainDecl = `main : Node.Program
main =
    m0 = { a = 0, b = 0, xs = [ 1, 2, 3 ] }
    r0 = Ssr.render (view m0)
    m1 = update IncA (update PushX m0)
    r1 = Ssr.render (view m1)
    m2 = update IncB (update IncA (update SetX m1))
    r2 = Ssr.render (view m2)
    m3 = update IncA (update PushX (update IncA m2))
    Node.printLines [ r0, r1, r2, Ssr.render (view m3) ]
`;
  else if (plat === "dom") mainDecl = `main : Browser.Program
main = Browser.program { init = λ⊤ → { a = 0, b = 0, xs = [ 1, 2, 3 ] }, update = update, view = view }\n`;
  else mainDecl = `main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0, xs = [ 1, 2, 3 ] }, update = update, view = view }
`;
  const src = `${imports.map((i) => `import ${i}`).join('\n')}


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


${upd}

${mh.join('\n\n\n')}


view : Model → Html Msg
view model =
${top.join('\n')}${top.length ? '\n\n' : ''}${vb}


${mainDecl}`;
  const d = path.join(out, `sa.${plat}.${seed0}.${String(made).padStart(4, '0')}.live`);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  fs.writeFileSync(path.join(d, 'Types.beni'), types);
  for (const m of mods) fs.writeFileSync(path.join(d, `${m.name}.beni`), m.src);
  if (E.COMP) {
    const leaf = mods[0];
    const st = rnd(3);
    fs.writeFileSync(path.join(d, "Comp.beni"), `import Debug
import Html exposing (Html)
import List
import String
import Types exposing (Msg)
import ${leaf.name}


pub view : { n : Int, zs : List Int, children : Html Msg } → Html Msg
view props =
${st === 0 ? "    _ = Debug.log \"Comp.s\" props.n\n" : ""}${st === 1 ? "    u = Debug.log \"Comp.u\" props.n\n" : ""}    ws = List.set [ props.n, 1 ] 0 (props.n + 3)

    if props.n > 1 then
        <article>{props.children}{${leaf.name}.${leaf.pieces[0]} props.n ws}</article>
    else
        <article><b>{String.join (List.map props.zs String.fromInt) \",\"}</b>{props.children}</article>
`);
  }
  if (plat !== 'node') {
    fs.writeFileSync(path.join(d, 'PLATFORM'), `platforms/${plat === 'tea' ? 'browser-tea' : plat === 'dom' ? 'browser' : 'browser-inline'}\n`);
    const steps = [];
    for (let i = 0; i < 10; i++) steps.push(`click #${pick(['IncA', 'IncA', 'IncB', 'PushX', 'SetX'])}`);
    fs.writeFileSync(path.join(d, 'steps'), steps.join('\n') + '\n');
  }
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
