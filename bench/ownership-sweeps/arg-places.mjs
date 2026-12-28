// arg-places.mjs <outdir> [filter]: issues #3285, #3286, #3287, a cell at two places of a call's
// arguments that reaches the answer from one argument only (ownership-kernel.md §4.4, *The
// arguments a location's cells come from*, amended 2026-12-28), and `List.map2`/`map3`'s elements
// (§6 rule 10, amended the same day). Every program prints every value it keeps, so an in-place
// write that a later read sees changes a printed line. Families:
//
// - `acc.<holder>.<acc>.<cb>.<write>.<after>`: a fold over `w.sparks` whose accumulator holds that
//   list (`w`, `{ w | n = 0 }`, `Record.copy w`). The callback answers the accumulator alone
//   (`acc`, `same`, `life`, `one`), or also the element (`push`, `keep`), or a capture (`cap`).
//   Then each spark is written (`rec`: a field; `list`: a push onto its list), and `w` or the
//   fold's answer is read after (`w`, `w2`) or not (`none`).
// - `map.<outer>.<inner>.<write>.<after>`: a map over `balls` whose callback captures `balls` and
//   answers a value made from the element (an inner fold over `balls` of a copy of it, of the
//   element itself, a copy, the element) or from the capture (`head`, `last`, `share`). Then
//   each answer is written, and `balls` is read after or not.
// - `zip.<n>.<lists>.<cb>.<write>.<after>`: `List.map2` (or `map3`) over `balls` and `moved`
//   (each, both, the same twice, or with `List.reverse balls`), whose callback pairs its elements
//   in some order; each pair's ball is written, and `moved` or `balls` is read after or not.
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/arg-places.mjs <outdir> [filter]'); process.exit(2); }
const progs = [];
const add = (name, src) => { if (!filter || name.includes(filter)) progs.push({ name, src }); };

// ---- acc ----------------------------------------------------------------------------------------
const accHead = `import Node


type alias S =
    life : Int
    marks : List Int


type alias W =
    n : Int
    sparks : List S
    keep : List S


showS : S → String
showS s = String.fromInt s.life ++ "/" ++ String.join (List.map s.marks String.fromInt) ","


showW : W → String
showW w = String.fromInt w.n ++ ": " ++ String.join (List.map w.sparks showS) " " ++ " | " ++ String.join (List.map w.keep showS) " "
`;
const holders = { foldl: 'List.foldl', foldr: 'List.foldr' };
const accs = { w: 'w', upd: '{ w | n = 0 }', copy: 'Record.copy w' };
const accCbs = {
  acc: 'λ_ ww → { ww | n = ww.n + 1 }',
  same: 'λ_ ww → ww',
  life: 'λs ww → { ww | n = ww.n + s.life }',
  one: 'λs ww → { ww | sparks = [ s ] }',
  push: 'λs ww → { ww | sparks = List.push (List.copy ww.sparks) s }',
  keep: 'λs ww → { ww | keep = List.push ww.keep s }',
  cap: 'λ_ ww → { ww | keep = w.sparks }',
};
const accWrites = {
  rec: '{ w2 | sparks = List.map w2.sparks λs → { s | life = s.life - 1 } }',
  list: '{ w2 | sparks = List.map w2.sparks λs → { s | marks = List.push s.marks s.life } }',
};
const accAfters = { none: 'showW w3', w: 'showW w3 ++ " / " ++ showW w', w2: 'showW w3 ++ " / " ++ showW w2' };
for (const [hn, h] of Object.entries(holders))
  for (const [an, a] of Object.entries(accs))
    for (const [cn, cb] of Object.entries(accCbs))
      for (const [wn, wr] of Object.entries(accWrites))
        for (const [fn, af] of Object.entries(accAfters))
          add(`acc.${hn}.${an}.${cn}.${wn}.${fn}`, `${accHead}

count : W → W
count w = ${h} w.sparks (${a}) ${cb}


step : W → String
step w =
    w2 = count w
    w3 = ${wr}
    ${af}


main : Node.Program
main = Node.print (step { n = 0, sparks = [ { life = 3, marks = [] }, { life = 5, marks = [] } ], keep = [] })
`);

// ---- map ----------------------------------------------------------------------------------------
const mapHead = `import Node


type alias B =
    id : Int
    x : Int
    trail : List Int


showB : B → String
showB b = String.fromInt b.id ++ ":" ++ String.fromInt b.x ++ "[" ++ String.join (List.map b.trail String.fromInt) "," ++ "]"


shows : List B → String
shows bs = String.join (List.map bs showB) " "
`;
const outers = { map: (body) => `List.map balls λa →\n    ${body}`, indexed: (body) => `List.indexedMap balls λ_ a →\n    ${body}` };
const inners = {
  foldcopy: 'List.foldl balls (Record.copy a) λc acc → if c.id == a.id then acc else { acc | x = acc.x + c.x }',
  foldself: 'List.foldl balls a λc acc → if c.id == a.id then acc else { acc | x = acc.x + c.x }',
  copy: '{ Record.copy a | x = a.x + List.length balls }',
  plain: 'a',
  head: 'Maybe.withDefault (List.head balls) a',
  last: 'List.foldl balls a λc _ → c',
  share: 'List.foldl balls (Record.copy a) λc acc → if c.id == 1 then { acc | trail = c.trail } else acc',
};
const mapWrites = { push: '{ b | trail = List.push b.trail b.x }', rec: '{ b | x = b.x * 10 }' };
const mapAfters = { none: 'shows out', balls: 'shows out ++ " / " ++ shows balls' };
for (const [on, o] of Object.entries(outers))
  for (const [inn, inner] of Object.entries(inners))
    for (const [wn, wr] of Object.entries(mapWrites))
      for (const [fn, af] of Object.entries(mapAfters))
        add(`map.${on}.${inn}.${wn}.${fn}`, `${mapHead}

collide : List B → List B
collide balls = ${o(inner)}


frame : List B → String
frame balls =
    out = List.map (collide balls) λb → ${wr}
    ${af}


main : Node.Program
main = Node.print (frame [ { id = 1, x = 1, trail = [] }, { id = 2, x = 2, trail = [ 7 ] }, { id = 3, x = 4, trail = [] } ])
`);

// ---- zip ----------------------------------------------------------------------------------------
const zipHead = `import Node


type alias Ball =
    x : Int
    hit : Bool
    marks : List Int


showBall : Ball → String
showBall b = String.fromInt b.x ++ (if b.hit then "h" else "m") ++ "[" ++ String.join (List.map b.marks String.fromInt) "," ++ "]"


shows : List Ball → String
shows bs = String.join (List.map bs showBall) " "
`;
const lists = { bm: ['balls', 'moved'], mb: ['moved', 'balls'], bb: ['balls', 'balls'], mm: ['moved', 'moved'], br: ['balls', '(List.reverse balls)'] };
const zipCbs = { pb: '( p, b )', bp: '( b, p )', bb: '( b, b )', pp: '( p, p )', copy: '( Record.copy p, b )' };
const zipWrites = {
  b: '{ b | hit = p.x < 2 && b.x >= 2 }',
  p: '{ p | hit = True }',
  bpush: '{ b | marks = List.push b.marks p.x }',
};
const zipAfters = { none: 'shows out', moved: 'shows out ++ " / " ++ shows moved', balls: 'shows out ++ " / " ++ shows balls' };
const arities = { 2: (l1, l2, cb) => `List.map2 ${l1} ${l2} λp b → ${cb}`, '3b': (l1, l2, cb) => `List.map3 ${l1} ${l2} balls λp b _ → ${cb}`, '3m': (l1, l2, cb) => `List.map3 ${l1} moved ${l2} λp _ b → ${cb}` };
for (const [nn, mk] of Object.entries(arities))
  for (const [ln, [l1, l2]] of Object.entries(lists))
    for (const [cn, cb] of Object.entries(zipCbs))
      for (const [wn, wr] of Object.entries(zipWrites))
        for (const [fn, af] of Object.entries(zipAfters))
          add(`zip.${nn}.${ln}.${cn}.${wn}.${fn}`, `${zipHead}

step : List Ball → String
step balls =
    moved = List.map balls λb → { x = b.x + 1, hit = b.hit, marks = [] }
    pairs = ${mk(l1, l2, cb)}
    out = List.map pairs λ( p, b ) → ${wr}
    ${af}


main : Node.Program
main = Node.print (step [ { x = 0, hit = False, marks = [] }, { x = 1, hit = False, marks = [ 9 ] }, { x = 3, hit = False, marks = [] } ])
`);

const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), p.src);
  list.push(d);
}
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
