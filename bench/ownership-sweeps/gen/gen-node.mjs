// gen/gen-node.mjs <out> [count] [seed] [depth]: random node programs whose scopes REUSE names (sibling arms
// of `if`/`case`, loop bodies, lambdas and helpers all bind v0, v1, ...), with in-place writes of lists,
// records (in place by default) and dicts, through helpers the release optimiser may inline (single use
// or several), tail-call loops, `[ x, …rest ]` decision trees, `?` in a helper answering `Result`, and
// `Maybe` arms. One write in five keeps its operand in scope (a planted stale read): the checker must
// refuse it or print the copying answer. The dead twin copies every written operand.
//
// Kept from the _generators/ of the blind round blindRA, with `prng.mjs` as its random source
// in place of a float LCG that cycled (#3237).
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
let seed = Number(process.argv[4] ?? 7101);
const DEPTH = Number(process.argv[5] ?? 3);
const seed0 = seed;
const SLEEP = !!process.env.SLEEP;
const next = prng(seed);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
fs.mkdirSync(out, { recursive: true });
const head = `import Dict exposing (Dict)
import Io
import List
import Node exposing (Program)
import String


type alias Box =
    xs : List Int
    k : Int
    p : Int
    q : Int


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


showBox : Box → String
showBox b = "{${'${'}ints b.xs};${'${'}String.fromInt b.k};${'${'}String.fromInt b.p};${'${'}String.fromInt b.q}}"


grow : List Int, Int → List Int
grow v0 v1 =
    v2 = List.push v0 v1
    List.push v2 (v1 + 1)


fill : List Int, Int → List Int
fill v0 v1 = if v1 ≤ 0 then v0 else fill (List.push v0 v1) (v1 - 1)


walk : List Int, Int → Int
walk v0 v1 =
    case v0 of
        [ v2, …v3 ] →
            walk v3 (v1 + v2)

        [] →
            v1


chk : List Int, Int → Result String (List Int)
chk v0 v1 =
    v2 = (if v1 > 1 then Ok v1 else Err "small")?
    Ok (List.push v0 v2)


tick : Box → Box
tick v0 = { v0 | xs = List.push v0.xs v0.k, k = v0.k + 1 }


swap : Box → Box
swap v0 = { v0 | p = v0.q, q = v0.p }


note : Dict Int Int, Int → Dict Int Int
note v0 v1 = Dict.insert v0 v1 (v1 * 2)
`;
const conds = (n) => pick([`${n} > 0`, `${n} > 1`, `${n} == 2`, `${n} < 3`, `Int.mod ${n} 2 == 0`]);
const cp = (v, t, kind) => (t === 'dead' ? `(${kind === 'box' ? 'Record' : kind === 'dict' ? 'Dict' : 'List'}.copy ${v})` : v);
// scope: lists, boxes, dicts, ints, base
function clone(sc) { return { lists: sc.lists.slice(), boxes: sc.boxes.slice(), dicts: sc.dicts.slice(), ints: sc.ints.slice(), base: sc.base }; }
function stmts(sc0, pad, k, depth) {
  const sc = clone(sc0);
  const L = [];
  for (let i = 0; i < k; i++) {
    const nm = `v${sc.base++}`;
    if (SLEEP && rnd(4) === 0) L.push(() => `${pad}Io.sleep ${rnd(3)}`);
    const r = rnd(20);
    if (r < 3 || sc.lists.length === 0) {
      const e = pick([`[ ${rnd(9)}, ${rnd(9)} ]`, `[ n ]`, `[]`, `List.range 0 n`, `[ ${rnd(9)} ]`]);
      L.push(() => `${pad}${nm} = ${e}`); sc.lists.push(nm);
    } else if (r < 8) {
      const v = pick(sc.lists);
      const w = pick([
        (t) => `List.push ${cp(v, t)} n`, (t) => `[ …${cp(v, t)}, 5 ]`, (t) => `grow ${cp(v, t)} n`,
        (t) => `fill ${cp(v, t)} 2`, ...(SLEEP ? [(t) => `growS ${cp(v, t)} n`] : []), (t) => `List.set ${cp(v, t)} 0 9`, (t) => `${cp(v, t)} ▷ List.push 3`,
        (t) => `Result.withDefault (chk ${cp(v, t)} n) [ 0 ]`,
        (t) => `case chk ${cp(v, t)} n of\n${pad}        Ok v99 →\n${pad}            List.push v99 1\n\n${pad}        Err _ →\n${pad}            [ 7 ]`,
      ]);
      L.push((t) => `${pad}${nm} = ${w(t)}`);
      if (rnd(5) !== 0) sc.lists = sc.lists.filter((x) => x !== v);
      sc.lists.push(nm);
    } else if (r < 10) {
      const v = pick(sc.lists);
      const e = pick([`List.length ${v}`, `walk ${v} 0`, `List.sum ${v}`, `Maybe.withDefault (List.head ${v}) 0`]);
      L.push(() => `${pad}${nm} = ${e}`); sc.ints.push(nm);
    } else if (r < 12) {
      const v = pick(sc.lists);
      L.push((t) => `${pad}${nm} = { xs = ${cp(v, t)}, k = n, p = 1, q = 2 }`);
      if (rnd(5) !== 0) sc.lists = sc.lists.filter((x) => x !== v);
      sc.boxes.push(nm);
    } else if (r < 14 && sc.boxes.length) {
      const v = pick(sc.boxes);
      const w = pick([(t) => `tick ${cp(v, t, 'box')}`, (t) => `swap ${cp(v, t, 'box')}`, (t) => `{ ${cp(v, t, 'box')} | k = ${v}.k + 3 }`, (t) => `{ ${cp(v, t, 'box')} | p = ${v}.q, q = ${v}.p }`]);
      L.push((t) => `${pad}${nm} = ${w(t)}`);
      if (rnd(5) !== 0) sc.boxes = sc.boxes.filter((x) => x !== v);
      sc.boxes.push(nm);
    } else if (r < 15) {
      L.push(() => `${pad}${nm} = Dict.fromList [ ( 1, n ) ]`); sc.dicts.push(nm);
    } else if (r < 16 && sc.dicts.length) {
      const v = pick(sc.dicts);
      L.push((t) => `${pad}${nm} = note ${cp(v, t, 'dict')} n`);
      if (rnd(5) !== 0) sc.dicts = sc.dicts.filter((x) => x !== v);
      sc.dicts.push(nm);
    } else if (r < 18 && depth > 0) {
      // a branch value: each arm has its own lets that reuse the names that follow
      const inner = { ...clone(sc), base: sc.base + 40 };
      const a = block(clone(inner), pad + '        ', depth - 1);
      const b = block(clone(inner), pad + '        ', depth - 1);
      const c = conds('n');
      if (rnd(2) === 0) L.push((t) => `${pad}${nm} =\n${pad}    if ${c} then\n${a(t)}\n${pad}    else\n${b(t)}`);
      else L.push((t) => `${pad}${nm} =\n${pad}    case n of\n${pad}        1 →\n${a(t).replace(/^/gm, '    ')}\n\n${pad}        _ →\n${b(t).replace(/^/gm, '    ')}`);
      sc.lists.push(nm);
    } else if (sc.ints.length) {
      const v = pick(sc.ints);
      L.push(() => `${pad}${nm} = ${v} * 2 + n`); sc.ints.push(nm);
    }
  }
  return { L, sc };
}
// a block answering a List Int: lets, then a list made of what it holds
function block(sc0, pad, depth) {
  const { L, sc } = stmts(sc0, pad, 1 + rnd(4), depth);
  const parts = [];
  for (const v of sc.lists.slice(-2)) parts.push(`…${v}`);
  for (const v of sc.ints.slice(-2)) parts.push(v);
  for (const v of sc.boxes.slice(-1)) parts.push(`…${v}.xs`, `${v}.k`, `${v}.p`);
  for (const v of sc.dicts.slice(-1)) parts.push(`Dict.size ${v}`, `…Dict.keys ${v}`);
  return (t) => `${L.map((f) => f(t)).join('\n')}\n${pad}[ ${parts.join(', ') || '0'} ]`;
}
const sleepHead = `

growS : List Int, Int → List Int
growS v0 v1 =
    Io.sleep 1
    v2 = List.push v0 v1
    Io.sleep 0
    List.push v2 (v1 + 1)
`;
const list = [];
for (let made = 0; made < N; made++) {
  const top = block({ lists: [], boxes: [], dicts: [], ints: [], base: 0 }, '    ', DEPTH);
  const also = block({ lists: [], boxes: [], dicts: [], ints: [], base: 0 }, '    ', 1);
  for (const twin of ['live', 'dead']) {
    const src = `${head}${SLEEP ? sleepHead : ''}

other : Int → List Int
other n =
${also(twin)}


report : Int → List Int
report n =
${top(twin)}


main : Program
main = ${SLEEP ? 'Io.run λ⊤ → ' : ''}Node.printLines (List.map [ 0, 1, 2, 3 ] λn → "${'${'}ints (report n)} / ${'${'}ints (other n)}")
`;
    const d = path.join(out, `nd${SLEEP ? 's' : ''}.${seed0}.${String(made).padStart(4, '0')}.${twin}`);
    fs.mkdirSync(d, { recursive: true });
    fs.writeFileSync(path.join(d, 'Main.beni'), src);
    list.push(d);
  }
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
