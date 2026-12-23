// taken-holds.mjs <outdir> [filter]: issue #3100, a worded row's answer that holds what its argument's
// part held (ownership-v3-kernel.md §6 rule 10, *A taken element holds what its list's element held*). A
// test platform (`_takenholds`, written next to the programs) has one row for each word that answers a
// value of an argument: `taken` and `elementof` (an element of a list), `returned` (the argument), `stored`
// (the argument as the one item of a new list). Families:
//
// - `holds.<row>.<chain>.<write>.<twin>`: the row's answer is a `Tree` that holds the list `b` the program
//   writes, one to three levels down. Each level is a constructor field (`Node`), a tuple's item (`Pair`), a
//   record's field (`Rec`) or a list's item (`Deep`), with a list between two levels. The answer is stored
//   into `b` by `List.set` or `List.push`: `b` would hold itself. `live` stores the answer that holds `b`;
//   `dead` the same answer over another list `xs`, which is safe.
// - `held.<row>.<shape>.<twin>`: the row's answer holds a list `x` at one level (the item itself, a tuple's
//   item, a record's field, a list's item); a push writes the list there, and `x` is read after (`live`)
//   or not (`dead`).
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/taken-holds.mjs <outdir> [filter]'); process.exit(2); }
const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const progs = [];
const add = (name, src) => { if (!filter || name.includes(filter)) progs.push({ name, src }); };
const platformDir = path.join(path.resolve(out), '_takenholds');
const platformRel = path.relative(root, platformDir);

const platform = `--! A sweep's platform: rows that answer a value of an argument.

--| JavaScript \`(xs, i) => xs[i]\`, as \`List.traverseAt\`.
pub foreign pure takeAt : borrowed List a, borrowed Int → taken a


--| JavaScript \`(xs, i) => xs[i]\`, as \`List.at\`.
pub foreign pure elemAt : borrowed List a, borrowed Int → elementof a


--| JavaScript \`(a) => a\`.
pub foreign pure ident : returned a → a


--| JavaScript \`(a) => [a]\`.
pub foreign pure single : stored a → fresh List a
`;
const platformJs = `export const takeAt = (xs, i) => xs[i];
export const elemAt = (xs, i) => xs[i];
export const ident = (a) => a;
export const single = (a) => [a];
`;

// A row's answer of type `T` from an expression `e : T`.
const rows = {
  taken: (e) => `P.takeAt [ ${e} ] 0`,
  elementof: (e) => `P.elemAt [ ${e} ] 0`,
  returned: (e) => `P.ident (${e})`,
  stored: (e) => `firstOf (P.single (${e})) (${e})`,
};
// A level: a `Tree` made of a `List Tree`.
const levels = {
  node: (l) => `Node ${l}`,
  pair: (l) => `Pair ( ${l}, 0 )`,
  rec: (l) => `Rec { kids = ${l} }`,
  deep: (l) => `Deep [ ${l} ]`,
};
const chains = [];
const names = Object.keys(levels);
for (const a of names) chains.push([a]);
for (const a of names) for (const b of names) chains.push([a, b]);
for (const a of names) for (const b of names) for (const c of names) chains.push([a, b, c]);
const chainOf = (ch, list) => {
  let e = list;
  ch.forEach((lv, i) => { e = levels[lv](i === 0 ? e : `[ ${e} ]`); });
  return e;
};
const writers = {
  set: (v) => `List.set b 0 (${v})`,
  push: (v) => `List.push b (${v})`,
};

const prelude = `import Node exposing (Program)
import P


type Tree
    = Leaf
    | Node (List Tree)
    | Pair (List Tree × Int)
    | Rec { kids : List Tree }
    | Deep (List (List Tree))


depth : Int, Tree → Int
depth fuel t =
    if fuel ≤ 0 then
        -1000
    else
        case t of
            Leaf →
                1

            Node kids →
                1 + most fuel kids

            Pair ( kids, _ ) →
                1 + most fuel kids

            Rec r →
                1 + most fuel r.kids

            Deep ls →
                1 + List.foldl ls 0 λl acc → max acc (most fuel l)


most : Int, List Tree → Int
most fuel kids = List.foldl kids 0 λk acc → max acc (depth (fuel - 1) k)


firstOf : List a, a → a
firstOf l d = Maybe.withDefault (List.head l) d


total : List Tree → String
total l = String.fromInt (List.foldl l 0 λt acc → acc + depth 60 t)
`;

for (const [rn, row] of Object.entries(rows)) for (const ch of chains) for (const [wn, w] of Object.entries(writers)) for (const twin of ['live', 'dead']) {
  const e = chainOf(ch, twin === 'live' ? 'b' : 'xs');
  add(`holds.${rn}.${ch.join('-')}.${wn}.${twin}`, `${prelude}

go : List Tree, List Tree → List Tree
go xs b = ${w(row(e))}


main : Program
main = Node.print (total (go [ Leaf ] [ Leaf, Leaf ]))
`);
}

// A value that holds \`x : List Int\` at one level, and the pattern that reads it back.
const shapes = {
  item: { ty: 'List Int', mk: 'x', get: (v) => v },
  pair: { ty: 'List Int × Int', mk: '( x, 0 )', get: (v) => `(case ${v} of\n            ( l, _ ) →\n                l\n        )` },
  rec: { ty: '{ l : List Int }', mk: '{ l = x }', get: (v) => `${v}.l` },
  deep: { ty: 'List (List Int)', mk: '[ x ]', get: (v) => `(firstOf ${v} [])` },
};
for (const [rn, row] of Object.entries(rows)) for (const [sn, sh] of Object.entries(shapes)) for (const twin of ['live', 'dead']) {
  const after = twin === 'live' ? ' + List.length x' : '';
  add(`held.${rn}.${sn}.${twin}`, `import Node exposing (Program)
import P


firstOf : List a, a → a
firstOf l d = Maybe.withDefault (List.head l) d


go : List Int → Int
go x =
    t : ${sh.ty}
    t = ${row(sh.mk)}
    y = List.push ${sh.get('t')} 5
    List.length y${after}


main : Program
main = Node.print (String.fromInt (go [ 1, 2 ]))
`);
}

fs.mkdirSync(platformDir, { recursive: true });
fs.writeFileSync(path.join(platformDir, 'beni.json'), '{ "platform": true, "name": "takenholds", "platforms": ["node"], "reexports": ["Node", "P"] }\n');
fs.writeFileSync(path.join(platformDir, 'P.beni'), platform);
fs.writeFileSync(path.join(platformDir, 'P.js'), platformJs);
const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), p.src);
  fs.writeFileSync(path.join(d, 'PLATFORM'), `${platformRel}\n`);
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
