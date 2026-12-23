// taken-holds.mjs <outdir> [filter]: issue #3100, a worded row's answer that holds what its argument's
// part held (ownership-v3-kernel.md §6 rule 10, *A taken element holds what its list's element held*). A
// test platform (`_takenholds`, written next to the programs) has one row for each word that answers a
// value of an argument: `taken` and `elementof` (an element of a list), `returned` (the argument), `stored`
// (the argument as the one item of a new list). Families:
//
// - `holds.<row>.<via>.<chain>.<write>.<twin>`: the row's answer is a `Tree` that holds the list `b` the
//   program writes, one to three levels down. Each level is a constructor field (`Node`), a tuple's item
//   (`Pair`), a record's field (`Rec`) or a list's item (`Deep`), with a list between two levels. The
//   row's argument (the list `[ e ]` for `taken` and `elementof`, the tree `e` for the others) comes
//   `via` a literal at the call (`lit`, every chain), a local (`local`), the answer of a function
//   parameter that the program hands `λx → …` (`answer`), a helper's parameter (`param`) or a local that
//   a closure run once captured (`capture`); the last four at one and two levels. The answer is stored into `b` by `List.set` or `List.push`: `b` would
//   hold itself. `live` stores the answer that holds `b`; `dead` the same answer over another list `xs`,
//   which is safe.
// - `held.<row>.<via>.<shape>.<twin>`: the row's answer holds a list `x` at one level (the item itself, a
//   tuple's item, a record's field, a list's item); a push writes the list there, and `x` is read after
//   (`live`) or not (`dead`). The argument comes as in `holds`.
// - `again.<row>.<shape>.<twin>`: a closure takes the row's answer out of a list it captured and pushes
//   onto the list it holds; `live` runs the closure twice, so in place the second run sees the first
//   push, and `dead` once.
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
// Each row: its argument made of a value `e` (`arg`), the argument's type made of `e`'s (`ty`), and the
// call on an argument `a`, with `d` a value of `e`'s type for `stored`'s empty case (`call`).
const rows = {
  taken: { arg: (e) => `[ ${e} ]`, ty: (t) => `List (${t})`, call: (a) => `P.takeAt ${a} 0` },
  elementof: { arg: (e) => `[ ${e} ]`, ty: (t) => `List (${t})`, call: (a) => `P.elemAt ${a} 0` },
  returned: { arg: (e) => e, ty: (t) => t, call: (a) => `P.ident (${a})` },
  stored: { arg: (e) => e, ty: (t) => t, call: (a, d) => `firstOf (P.single (${a})) (${d})` },
};
// The ways the argument reaches the row: the body of `go xs b` (or of its helper), from a writer `w`, a
// row, the expression `e` over the list `hold` (`b` or `xs`) as `ex(hold)`, `e`'s type `t` and a
// default `d` of it.
const vias = {
  lit: (w, row, ex, hold, t, d) => ({ helper: '', body: w(row.call(row.arg(ex(hold)), d)) }),
  local: (w, row, ex, hold, t, d) => ({ helper: '', body: `\n    v = ${row.arg(ex(hold))}\n    ${w(row.call('v', d))}` }),
  answer: (w, row, ex, hold, t, d) => ({
    helper: `\n\nh : (List Tree → ${row.ty(t)}), List Tree, List Tree → List Tree\nh f xs b = ${w(row.call(`(f ${hold})`, d))}\n`,
    body: `h (λx → ${row.arg(ex('x'))}) xs b`,
  }),
  param: (w, row, ex, hold, t, d) => ({
    helper: `\n\nh : ${row.ty(t)}, List Tree → List Tree\nh v b = ${w(row.call('v', d))}\n`,
    body: `h (${row.arg(ex(hold))}) b`,
  }),
  capture: (w, row, ex, hold, t, d) => ({
    helper: `\n\nrun : (⊤ → List Tree) → List Tree\nrun f = f ⊤\n`,
    body: `\n    v = ${row.arg(ex(hold))}\n    run λ⊤ → ${w(row.call('v', d))}`,
  }),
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

for (const [rn, row] of Object.entries(rows)) for (const [vn, via] of Object.entries(vias)) for (const ch of chains) for (const [wn, w] of Object.entries(writers)) for (const twin of ['live', 'dead']) {
  if (vn !== 'lit' && ch.length > 2) continue;
  const v = via(w, row, (l) => chainOf(ch, l), twin === 'live' ? 'b' : 'xs', 'Tree', 'Leaf');
  add(`holds.${rn}.${vn}.${ch.join('-')}.${wn}.${twin}`, `${prelude}${v.helper}

go : List Tree, List Tree → List Tree
go xs b = ${v.body}


main : Program
main = Node.print (total (go [ Leaf ] [ Leaf, Leaf ]))
`);
}

// A value that holds \`x : List Int\` at one level, and the pattern that reads it back.
const shapes = {
  item: { ty: 'List Int', mk: (x) => x, d: '[]', get: (v) => v },
  pair: { ty: 'List Int × Int', mk: (x) => `( ${x}, 0 )`, d: '( [], 0 )', get: (v) => `(case ${v} of\n            ( l, _ ) →\n                l\n        )` },
  rec: { ty: '{ l : List Int }', mk: (x) => `{ l = ${x} }`, d: '{ l = [] }', get: (v) => `${v}.l` },
  deep: { ty: 'List (List Int)', mk: (x) => `[ ${x} ]`, d: '[]', get: (v) => `(firstOf ${v} [])` },
};
for (const [rn, row] of Object.entries(rows)) for (const vn of Object.keys(vias)) for (const [sn, sh] of Object.entries(shapes)) for (const twin of ['live', 'dead']) {
  const after = twin === 'live' ? ' + List.length x' : '';
  // The body that takes the row's answer `t` from `call` and writes it.
  const body = (call) => `    t : ${sh.ty}\n    t = ${call}\n    y = List.push ${sh.get('t')} 5\n    List.length y${after}`;
  const arg = (x) => row.arg(sh.mk(x));
  let top = '';
  let go = '';
  if (vn === 'lit') go = body(row.call(arg('x'), sh.d));
  else if (vn === 'local') go = `    v = ${arg('x')}\n${body(row.call('v', sh.d))}`;
  else if (vn === 'answer') {
    top = `h : (List Int → ${row.ty(sh.ty)}), List Int → Int\nh f x =\n${body(row.call('(f x)', sh.d))}\n\n\n`;
    go = `    h (λz → ${arg('z')}) x`;
  } else if (vn === 'capture') {
    top = 'run : (⊤ → Int) → Int\nrun f = f ⊤\n\n\n';
    go = `    v = ${arg('x')}\n    run λ⊤ →\n${body(row.call('v', sh.d)).replace(/^/gm, '    ')}`;
  } else {
    top = `h : ${row.ty(sh.ty)}, List Int → Int\nh v x =\n${body(row.call('v', sh.d))}\n\n\n`;
    go = `    h (${arg('x')}) x`;
  }
  add(`held.${rn}.${vn}.${sn}.${twin}`, `import Node exposing (Program)
import P


firstOf : List a, a → a
firstOf l d = Maybe.withDefault (List.head l) d


${top}go : List Int → Int
go x =
${go}


main : Program
main = Node.print (String.fromInt (go [ 1, 2 ]))
`);
}

// `again.<row>.<shape>.<twin>`: a closure takes the element out of the list `b` it captured and
// pushes onto it; `live` runs it twice, so in place its second run sees the first push; `dead` once.
for (const [rn, row] of Object.entries(rows)) for (const [sn, sh] of Object.entries(shapes)) for (const twin of ['live', 'dead']) {
  const runs = twin === 'live' ? '"${String.fromInt (f ⊤)} ${String.fromInt (f ⊤)}"' : 'String.fromInt (f ⊤)';
  add(`again.${rn}.${sn}.${twin}`, `import Node exposing (Program)
import P


firstOf : List a, a → a
firstOf l d = Maybe.withDefault (List.head l) d


runs : (⊤ → Int) → String
runs f = ${runs}


go : List Int → String
go x =
    b = ${row.arg(sh.mk('x'))}
    runs λ⊤ →
        t : ${sh.ty}
        t = ${row.call('b', sh.d)}
        List.length (List.push ${sh.get('t').replace(/\n/g, '\n    ')} 5)


main : Program
main = Node.print (go [ 1, 2 ])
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
