// gen/rf3.mjs <outdir> [count] [seed]: random node programs over List/Dict/Set/record/cell/closure/fiber
// state, with writes in place, aliases, views, writer values and stale reads planted at random.
//
// Kept from the _generators/ of the blind round blindSC (its rf3big.mjs), with `prng.mjs` as its random source
// in place of a float LCG that cycled (#3237). Its size knobs are environment variables (STEPS); with `HUGE=1`
// each program has a `HUGE` file, for knobs that make it huge on purpose (`run.mjs`, *Build time*).
import fs from 'node:fs';
import path from 'node:path';
import { prng, unit } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 500);
let seed = Number(process.argv[4] ?? 1);
const next = prng(seed);
const rnd = () => unit(next);
const pick = (a) => a[Math.floor(rnd() * a.length)];
const HEAD = `import Dict exposing (Dict)
import Io
import Node exposing (Program)
import Ref exposing (Ref)
import Set exposing (Set)
import Task


type alias Pair =
    p : List Int
    q : List Int


type alias Box =
    xs : List Int
    n : Int


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


showD : Dict Int Int → String
showD d = String.join (List.map (Dict.toList d) λ( k, v ) → String.fromInt k ++ ":" ++ String.fromInt v) ","


showS : Set Int → String
showS s = ints (Set.toList s)


showLL : List (List Int) → String
showLL ll = String.join (List.map ll ints) "/"


fill : List Int, Int → List Int
fill xs n =
    if n <= 0 then xs else fill (List.push xs n) (n - 1)


pushTwice : List Int, Int → List Int
pushTwice xs v = List.push (List.push xs v) (v + 1)


bump : Dict Int Int, Int → Dict Int Int
bump d k = Dict.update d k λm → Just (Maybe.withDefault m 0 + 1)


apply : (List Int → List Int), List Int → List Int
apply f xs = f xs


twice : (List Int → List Int), List Int → List Int
twice f xs = f (f xs)


slowInts : List Int → String
slowInts xs =
    Io.sleep 1
    ints xs


slowPush : List Int, Int → List Int
slowPush xs v =
    Io.sleep 1
    List.push xs v


firstRest : List Int → List Int
firstRest xs =
    case xs of
        [ _, …rest ] →
            rest

        [] →
            []


initOf : List Int → List Int
initOf xs =
    case xs of
        [ …init, _ ] →
            init

        [] →
            []


lastOr : List Int → Int
lastOr xs =
    case xs of
        [ …_, l ] →
            l

        [] →
            0


fstL : List Int × List Int → List Int
fstL t =
    case t of
        ( x, _ ) →
            x


sndL : List Int × List Int → List Int
sndL t =
    case t of
        ( _, y ) →
            y


pushBoth : List Int, List Int → List Int × List Int
pushBoth x y = ( List.push x 1, List.set y 0 2 )


showDL : Dict Int (List Int) → String
showDL d = String.join (List.map (Dict.toList d) λ( k, v ) → String.fromInt k ++ "=" ++ ints v) ";"


grow : a, Int → a where a.push : a, Int → a
grow x k = x.push k

`;
function gen(idx) {
  let k = 0;
  const fresh = (p) => `${p}${++k}`;
  const vars = { L: [], D: [], S: [], R: [], LL: [], C: [], F: [], T: [], P: [], DL: [] };
  const lines = [];
  const outs = [];
  const n = () => String(Math.floor(rnd() * 9) + 1);
  const danger = rnd() < 0.5; // read old names too
  const old = []; // [kind, name] superseded
  const any = (kind) => vars[kind].length ? pick(vars[kind]) : null;
  const add = (kind, name) => vars[kind].push(name);
  const supersede = (kind, name) => { vars[kind] = vars[kind].filter((x) => x !== name); old.push([kind, name]); };
  const reader = { L: (v) => `ints ${v}`, D: (v) => `showD ${v}`, S: (v) => `showS ${v}`, R: (v) => `ints ${v}.xs ++ "#" ++ String.fromInt ${v}.n`, LL: (v) => `showLL ${v}`, C: (v) => `ints (Ref.with ${v} identity)`, P: (v) => `ints ${v}.p ++ "|" ++ ints ${v}.q`, DL: (v) => `showDL ${v}`, F: (v) => `${v} ⊤`, T: (v) => `Task.join ${v}` };
  const read = (kind, v) => { const o = fresh('o'); lines.push(`${o} = ${reader[kind](v)}`); outs.push(o); };
  const makers = {
    L: () => pick([`[ ${n()}, ${n()}, ${n()} ]`, `List.range 1 ${n()}`, `List.repeat ${n()} 3`, ...(vars.L.length ? [`List.copy ${any('L')}`, `List.map ${any('L')} λv → v + 1`, `List.filter ${any('L')} λv → v > 2`] : [])]),
    D: () => pick([`Dict.fromList [ ( 1, ${n()} ), ( 2, ${n()} ) ]`, `Dict.empty ⊤`, `Dict.singleton ${n()} ${n()}`, ...(vars.D.length ? [`Dict.copy ${any('D')}`, `Dict.map ${any('D')} λ_ v → v * 2`] : [])]),
    S: () => pick([`Set.fromList [ ${n()}, ${n()} ]`, `Set.empty ⊤`, ...(vars.S.length ? [`Set.copy ${any('S')}`] : [])]),
  };
  const steps = Number(process.env.STEPS ?? 0) || 5 + Math.floor(rnd() * 9);
  for (let s = 0; s < steps; s++) {
    const r = rnd();
    const kinds = Object.keys(vars).filter((x) => vars[x].length);
    if (r < 0.2 || !kinds.length) {
      const kind = pick(['L', 'L', 'D', 'S']);
      const v = fresh(kind.toLowerCase());
      lines.push(`${v} = ${makers[kind]()}`); add(kind, v); continue;
    }
    if (r < 0.5) {
      // a write
      const kind = pick(kinds.filter((x) => ['L', 'D', 'S', 'R', 'LL', 'C', 'P', 'DL'].includes(x)).concat(vars.L.length ? ['L', 'L'] : []));
      if (!kind) continue;
      const a = any(kind);
      if (kind === 'C') { lines.push(pick([`Ref.update ${a} λv → List.push v ${n()}`, `Ref.update ${a} λv → List.set v 0 ${n()}`, `Ref.set ${a} [ ${n()} ]`, `Ref.update ${a} λv → fill v 2`])); continue; }
      const b = fresh(kind.toLowerCase());
      const W = {
        L: [`List.push ${a} ${n()}`, `List.set ${a} 0 ${n()}`, `List.pop ${a}`, `List.swap ${a} 0 1`, `List.insertAt ${a} 1 ${n()}`, `List.removeAt ${a} 0`, `[ …${a}, ${n()} ]`, `pushTwice ${a} ${n()}`, `fill ${a} 3`, `List.foldl [ 1, 2 ] ${a} λv acc → List.push acc v`, `apply (List.push _ ${n()}) ${a}`, `twice (List.set _ 0 ${n()}) ${a}`, `apply (λq → List.swap q 0 1) ${a}`, `grow ${a} ${n()}`, `${a}.push ${n()}`, `${a} ▷ List.push ${n()} ▷ List.pop`, `slowPush ${a} ${n()}`, `if List.length ${a} > 2 then List.push ${a} ${n()} else ${a}`, `case ${a} of\n        [ h, …t ] →\n            List.push t h\n\n        [] →\n            []`, `List.update ${a} 0 λv → v + ${n()}`, `List.foldl ${a} ${a} λv acc → List.push acc v`, `List.foldl [ 1, 2 ] ${a} λv acc → List.push acc (List.length ${a})`, `fstL (pushBoth ${a} ${any('L')})`, `sndL (pushBoth ${any('L')} ${a})`, `case ${a} of
        [ _, …t ] →
            List.push t 1

        [] →
            List.push ${a} 2`],
        D: [`Dict.insert ${a} ${n()} ${n()}`, `Dict.remove ${a} 1`, `bump ${a} ${n()}`, `Dict.update ${a} 1 λ_ → Nothing`, `Dict.swap ${a} 1 2`, `Dict.foldl ${a} ${a} λkk vv acc → Dict.remove acc (kk + 1)`, `Dict.foldl ${a} ${a} λkk vv acc → Dict.insert acc (kk + 10) vv`, `List.foldl [ 1, 2, 3 ] ${a} λv acc → bump acc v`],
        S: [`Set.insert ${a} ${n()}`, `Set.remove ${a} 1`, `Set.swap ${a} 1 2`, `Set.insertAt ${a} 0 ${n()}`, `List.foldl [ 4, 5 ] ${a} λv acc → Set.insert acc v`, `Set.foldl ${a} ${a} λv acc → Set.insert acc (v + 20)`],
        R: [`{ ${a} | xs = List.push ${a}.xs ${n()} }`, `{ ${a} | n = ${a}.n + 1 }`, `{ ${a} | xs = List.set ${a}.xs 0 ${n()}, n = 7 }`],
        P: [`{ ${a} | p = List.push ${a}.p ${n()} }`, `{ ${a} | q = List.set ${a}.q 0 ${n()} }`, `{ p = List.pop ${a}.q, q = ${a}.p }`, `{ ${a} | p = ${a}.q }`],
        DL: [`Dict.update ${a} 1 λm → Maybe.map m λl → List.push l ${n()}`, `Dict.insert ${a} 3 [ ${n()} ]`, `Dict.map ${a} λ_ l → List.set l 0 ${n()}`, `Dict.update ${a} 2 λm → Maybe.map m List.pop`],
        LL: [`List.update ${a} 0 λi → List.push i ${n()}`, `List.map ${a} λi → List.push i ${n()}`, `List.push ${a} [ ${n()} ]`, `List.map ${a} (List.set _ 0 ${n()})`, `List.indexedMap ${a} λj i → List.push i j`],
      }[kind];
      lines.push(`${b} = ${pick(W)}`);
      supersede(kind, a); add(kind, b);
      continue;
    }
    if (r < 0.65) {
      // a holder: alias, record, list of lists, cell, closure, fiber, view
      const a = any('L');
      if (!a) continue;
      const h = pick(['alias', 'rec', 'll', 'cell', 'clo', 'fiber', 'view', 'init', 'dictv', 'pair', 'pair2', 'dl', 'tup', 'caseA', 'wclo']);
      if (!danger) supersede('L', a);
      if (h === 'alias') { const b = fresh('l'); lines.push(`${b} = ${a}`); add('L', b); }
      else if (h === 'rec') { const b = fresh('r'); lines.push(`${b} = { xs = ${a}, n = ${n()} }`); add('R', b); }
      else if (h === 'll') { const b = fresh('ll'); const c = danger ? any('L') ?? a : `List.copy ${a}`; lines.push(`${b} = [ ${a}, ${c} ]`); add('LL', b); }
      else if (h === 'cell') { const b = fresh('c'); lines.push(`${b} = Ref.make ${a}`); add('C', b); }
      else if (h === 'clo') { const b = fresh('f'); lines.push(`${b} = λ⊤ → ${pick([`ints ${a}`, `String.fromInt (List.length ${a})`, `String.fromInt (lastOr ${a})`])}`); add('F', b); }
      else if (h === 'fiber') { const b = fresh('t'); lines.push(`${b} = Task.spawn λ⊤ → slowInts ${a}`); add('T', b); }
      else if (h === 'view') { const b = fresh('l'); lines.push(`${b} = firstRest ${a}`); add('L', b); }
      else if (h === 'init') { const b = fresh('l'); lines.push(`${b} = initOf ${a}`); add('L', b); }
      else if (h === 'pair') { const b = fresh('p'); lines.push(`${b} = { p = ${a}, q = ${danger ? a : `List.copy ${a}`} }`); add('P', b); }
      else if (h === 'pair2') { const b = fresh('p'); const c = any('L') ?? '[ 0 ]'; lines.push(`${b} = { p = ${a}, q = ${danger ? c : `[ 4 ]`} }`); add('P', b); }
      else if (h === 'dl') { const b = fresh('dl'); lines.push(`${b} = Dict.fromList [ ( 1, ${a} ), ( 2, ${danger ? a : '[ 3, 4 ]'} ) ]`); add('DL', b); }
      else if (h === 'tup') { const b = fresh('l'); const c = fresh('l'); lines.push(`( ${b}, ${c} ) = ( ${a}, List.copy ${a} )`); add('L', b); add('L', c); }
      else if (h === 'caseA') { const b = fresh('l'); lines.push(`${b} =\n        case ${a} of\n            [ h, …t ] →\n                if h > 3 then t else ${a}\n\n            [] →\n                ${a}`); add('L', b); }
      else if (h === 'wclo') { const b = fresh('l'); const w = fresh('w'); lines.push(`${w} = λq → List.push q ${n()}`); lines.push(`${b} = ${w} ${a}`); if (rnd() < 0.5) { const c = fresh('l'); lines.push(`${c} = ${w} ${danger ? a : b}`); add('L', c); } add('L', b); }
      else if (h === 'dictv') { const b = fresh('l'); const d = fresh('d'); lines.push(`${d} = Dict.singleton 1 ${a}`); lines.push(`${b} = Maybe.withDefault (Dict.get ${d} 1) []`); add('L', b); }
      continue;
    }
    if (r < 0.8 && danger && old.length) { const [kind, v] = pick(old); read(kind, v); continue; }
    const kind = pick(kinds); read(kind, any(kind));
  }
  for (const kind of Object.keys(vars)) for (const v of vars[kind]) read(kind, v);
  if (danger) for (const [kind, v] of old) if (rnd() < 0.3) read(kind, v);
  const body = lines.map((l) => `    ${l}`).join('\n');
  return `${HEAD}
main : Program
main = Io.run λ⊤ →
${body}
    Node.print (String.join [ ${outs.join(', ')} ] "\\n")
`;
}
const list = [];
for (let i = 0; i < N; i++) {
  const d = path.join(out, `rg${process.argv[4] ?? 1}-${String(i).padStart(5, '0')}`);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), gen(i));
  // `HUGE=1`: the programs are huge on purpose (large knobs), so `run.mjs` gives their builds `--huge-budget`.
  if (process.env.HUGE) fs.writeFileSync(path.join(d, 'HUGE'), '');
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
