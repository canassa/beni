// answer-entries.mjs <outdir> [filter]: issue #2821, a write of one part of what a function parameter
// answers (ownership-kernel.md §6 rule 8, *The entries the write reaches*). A function `edit` hands its
// function parameter a box and writes one part of what it answers; the caller that knows the function
// asks that the parts the write reaches are the function's own, and no other part. Programs are
// `<writer>.<route>.<answer>.<twin>`:
//
// - writer: what `edit` writes of the answer `out`. `a`: `{ out | a = List.push out.a 9 }` (a list
//   field and its slot); `c`: a push onto `out.inner.c` (a list two fields down) in a new box; `helper`:
//   a helper that pushes onto the `a` of the box it is handed; `n`: `{ out | n = out.n + 1 }` (a field
//   slot alone); `an`: both `a` and `n`; `inner`: `{ out | inner = … }`, with a push onto `c`. On
//   `node` a record is copied, so a field slot's write is judged by its verdict alone.
// - route: how the function reaches `edit`. `direct`: the caller hands it; `forward`: a second function
//   hands its own on (`NotesApp.editSelected`); `held`: in a record's field, which `edit` calls.
// - answer: what the caller's function answers of the box `x` it is handed (a box the caller still has).
//   `fresh` (new lists), `same` (`x`), `copy` (`Record.copy x`, which shares every list), `deep` (every
//   list copied), `shareA`, `shareB`, `shareC` (one list kept, the rest copied), `shareInner` (the inner
//   record kept), `captured` (a box the function captured) and `capturedB` (a new box whose `b` is the
//   captured box's).
// - twin: `live` reads the caller's box and the captured box after the call; `dead` reads neither.
//
// The checker must accept no write that a holder reads after it: every verdict is `SAME` or `REFUSED`.
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/answer-entries.mjs <outdir> [filter]'); process.exit(2); }
const progs = [];
const add = (name, src) => { if (!filter || name.includes(filter)) progs.push({ name, src }); };

const writers = {
  a: '{ out | a = List.push out.a 9 }',
  c: '{ a = out.a, b = out.b, n = out.n, inner = { c = List.push out.inner.c 9, d = out.inner.d } }',
  helper: 'pushA out',
  n: '{ out | n = out.n + 1 }',
  an: '{ out | a = List.push out.a 9, n = out.n + 1 }',
  inner: '{ out | inner = { c = List.push out.inner.c 9, d = out.inner.d } }',
};
const answers = {
  fresh: '{ a = [ 1 ], b = [ 2 ], n = 0, inner = { c = [ 3 ], d = [ 4 ] } }',
  same: 'x',
  copy: 'Record.copy x',
  deep: '{ a = List.copy x.a, b = List.copy x.b, n = x.n, inner = { c = List.copy x.inner.c, d = List.copy x.inner.d } }',
  shareA: '{ a = x.a, b = List.copy x.b, n = x.n, inner = { c = List.copy x.inner.c, d = List.copy x.inner.d } }',
  shareB: '{ a = List.copy x.a, b = x.b, n = x.n, inner = { c = List.copy x.inner.c, d = List.copy x.inner.d } }',
  shareC: '{ a = List.copy x.a, b = List.copy x.b, n = x.n, inner = { c = x.inner.c, d = List.copy x.inner.d } }',
  shareInner: '{ a = List.copy x.a, b = List.copy x.b, n = x.n, inner = x.inner }',
  captured: 'keep',
  capturedB: '{ a = [ 1 ], b = keep.b, n = 0, inner = { c = [ 3 ], d = [ 4 ] } }',
};
const routes = {
  direct: { helper: '', call: (fn) => `edit box ${fn}` },
  forward: { helper: '\n\nedit2 : Box, (Box → Box) → Box\nedit2 bx f = edit bx f\n', call: (fn) => `edit2 box ${fn}` },
  held: {
    helper: '\n\neditH : Box, { run : Box → Box } → Box\neditH bx cfg =\n    out = cfg.run bx\n    WRITE\n',
    call: (fn) => `editH box { run = ${fn} }`,
  },
};

for (const [wn, w] of Object.entries(writers)) for (const [rn, r] of Object.entries(routes)) for (const [an, ans] of Object.entries(answers)) for (const twin of ['live', 'dead']) {
  const after = twin === 'live' ? '"${show r} ${show box} ${show keep}"' : 'show r';
  add(`${wn}.${rn}.${an}.${twin}`, `import List
import Node exposing (Program)
import Record
import String


type alias Box =
    { a : List Int
    , b : List Int
    , n : Int
    , inner : { c : List Int, d : List Int }
    }


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


show : Box → String
show x = "\${ints x.a}|\${ints x.b}|\${String.fromInt x.n}|\${ints x.inner.c}|\${ints x.inner.d}"


pushA : Box → Box
pushA r = { r | a = List.push r.a 9 }


edit : Box, (Box → Box) → Box
edit bx f =
    out = f bx
    ${w}
${r.helper.replace('WRITE', w)}

go : Int → String
go k =
    box = { a = [ k ], b = [ k + 1 ], n = k, inner = { c = [ k + 2 ], d = [ k + 3 ] } }
    keep = { a = [ 10 ], b = [ 11 ], n = 12, inner = { c = [ 13 ], d = [ 14 ] } }
    r = ${r.call(`λx → ${ans}`)}
    ${after}


main : Program
main = Node.print (go 1)
`);
}

const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), p.src);
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
