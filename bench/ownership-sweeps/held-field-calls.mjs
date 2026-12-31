// held-field-calls.mjs <outdir> [filter]: a generator for a function held in a field of a record that
// also holds a cell, which a body runs after it stored into the cell (kernel §6 rule 2, *A field
// called as a method*, and §13 item 12, *A switch point*, amended 2026-12-29; #3322). The body cannot
// see the function; its caller made it, and judges the run against what the cell holds there.
//
// Programs are `node` programs, `<holder>.<store>.<call>.<park>.<after>.<fn>/Main.beni`, judged by
// `run.mjs` and `oracle.mjs`:
//
// - holder: `param` (a helper over its parameter `b : Box`), `capture` (a helper whose closure, run
//   twice by `List.map`, captured `b`), `wrapper` (`param` through a second helper), `twice` (a
//   closure that `twice`, a function of the module, runs once), `foldl` (a closure that `List.foldl`
//   runs twice; #3327);
// - store, before the call: `set` (a list the body made), `upd` (a push onto the old contents, stored
//   back), `mod` (`Ref.modify` storing a new list), `none`;
// - call: `meth` (`b.send ⊤`, a field called as a method), `local` (`s = b.send` then `s ⊤`),
//   `paren` (`(b.send) ⊤`), `arg` (`twice b.send`, handed on as a value), `argLocal` (`s = b.send`
//   then `twice s`; #3327);
// - park, after the call: `none`, `yield` (`Task.yieldNow ⊤`);
// - after: `upd` (a push onto what the cell holds, stored back), `none`;
// - fn, the `send` the frame makes: `dead` (does nothing), `count` (stores the length of what the cell
//   holds in an `Int` cell), `keep` (offers what the cell holds to a queue), `copyKeep` (offers a copy),
//   `store` (stores what the cell holds in another cell), `handle` (offers the cell's handle), `param`
//   (the frame's own function parameter, `keep` filled in by its caller), `listFn` (`keep` taken out of
//   a list), `partial` (`keep` as a partial application).
//
// Each frame puts one list in the queue and one handle in the handle queue first, so that `Queue.takeAll`,
// which waits for an item, never waits, and then prints what the cell holds, the lists the queue kept,
// the other cell and the handles kept.
// Where the call keeps what the cell holds and a later push changes it in place, the copying program
// prints the list as it was kept: such a program must be refused (or print the copying answer).
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/held-field-calls.mjs <outdir> [filter]'); process.exit(2); }
const ind = (lines, n) => lines.map((l) => (l ? ' '.repeat(n) + l : l)).join('\n');

const STORES = {
  set: ['l = [ 5, 5 ]', 'Ref.set b.cell l'],
  upd: ['Ref.update b.cell λxs → List.push xs 5'],
  mod: ['_ = Ref.modify b.cell λxs → ( 0, List.map xs λx → x + 1 )'],
  none: [],
};
const CALLS = {
  meth: ['b.send ⊤'],
  local: ['s = b.send', 's ⊤'],
  paren: ['(b.send) ⊤'],
  arg: ['twice b.send'],
  argLocal: ['s = b.send', 'twice s'],
};
const PARKS = { none: [], yield: ['Task.yieldNow ⊤'] };
const AFTERS = { upd: ['Ref.update b.cell λxs → List.push xs 8'], none: [] };

const body = (store, call, park, after) => [...STORES[store], ...CALLS[call], ...PARKS[park], ...AFTERS[after], '⊤'];

const HOLDERS = {
  param: (stmts) => `helper : Box → ⊤\nhelper b =\n${ind(stmts, 4)}`,
  capture: (stmts) => `helper : Box → ⊤\nhelper b =\n    _ = List.map [ 1, 2 ] λ_ →\n${ind(stmts, 8)}\n    ⊤`,
  wrapper: (stmts) => `inner : Box → ⊤\ninner b =\n${ind(stmts, 4)}\n\n\nhelper : Box → ⊤\nhelper b = inner b`,
  twice: (stmts) => `helper : Box → ⊤\nhelper b = twice λ⊤ →\n${ind(stmts, 4)}`,
  foldl: (stmts) => `helper : Box → ⊤\nhelper b = List.foldl [ 1, 2 ] ⊤ λ_ _ →\n${ind(stmts, 4)}`,
};

// The `send` the frame makes, over its cell `r`, queue `q`, other cell `o`, int cell `n`, handle queue `hq`.
const FNS = {
  dead: 'λ⊤ → ⊤',
  count: 'λ⊤ → Ref.set n (List.length (Ref.with r identity))',
  keep: 'λ⊤ → keepFrom q r',
  copyKeep: 'λ⊤ → keepCopy q r',
  store: 'λ⊤ → Ref.set o (Ref.with r identity)',
  handle: 'λ⊤ → offerHandle hq r',
  param: 'k',
  listFn: 'Maybe.withDefault (List.head [ λ⊤ → keepFrom q r ]) (λ⊤ → ⊤)',
  partial: 'keepU q r _',
};

const COMMON = `import Io
import List
import Maybe
import Node exposing (Program)
import Queue exposing (Queue)
import Ref exposing (Ref)
import String
import Task


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


type alias Box =
    cell : Ref (List Int)
    send : ⊤ → ⊤


keepFrom : Queue (List Int), Ref (List Int) → ⊤
keepFrom q r =
    _ = Queue.offer q (Ref.with r identity)
    ⊤


twice : (⊤ → ⊤) → ⊤
twice g =
    g ⊤


keepU : Queue (List Int), Ref (List Int), ⊤ → ⊤
keepU q r _ = keepFrom q r


keepCopy : Queue (List Int), Ref (List Int) → ⊤
keepCopy q r =
    _ = Queue.offer q (List.copy (Ref.with r identity))
    ⊤


offerHandle : Queue (Ref (List Int)), Ref (List Int) → ⊤
offerHandle hq r =
    _ = Queue.offer hq r
    ⊤
`;

const frame = (fn) => {
  const sig = fn === 'param' ? 'frame : (⊤ → ⊤), Queue (List Int), Ref (List Int) → String' : 'frame : ⊤ → String';
  const head = fn === 'param' ? 'frame k q r =' : 'frame ⊤ =';
  const made = fn === 'param' ? [] : ['r = Ref.make [ 1, 2 ]', 'q = Queue.unbounded ⊤'];
  return `${sig}\n${head}\n${ind([
    ...made,
    'o = Ref.make [ 0 ]',
    'n = Ref.make 0',
    'hq = Queue.unbounded ⊤',
    '_ = Queue.offer q [ 0 ]',
    '_ = Queue.offer hq (Ref.make [ 7 ])',
    `helper { cell = r, send = ${FNS[fn]} }`,
    'kept = List.map (Queue.takeAll q) ints',
    'handles = List.map (Queue.takeAll hq) λh → ints (Ref.with h identity)',
    'String.join [ ints (Ref.with r identity), String.join kept "/", ints (Ref.with o identity), String.fromInt (Ref.with n identity), String.join handles "/" ] " "',
  ], 4)}`;
};

const main = (fn) => fn === 'param'
  ? 'main : Program\nmain = Io.run λ⊤ →\n    r = Ref.make [ 1, 2 ]\n    q = Queue.unbounded ⊤\n    Node.printLines [ frame (λ⊤ → keepFrom q r) q r ]'
  : 'main : Program\nmain = Io.run λ⊤ →\n    Node.printLines [ frame ⊤ ]';

fs.mkdirSync(out, { recursive: true });
const list = [];
for (const holder of Object.keys(HOLDERS)) for (const store of Object.keys(STORES)) for (const call of Object.keys(CALLS))
  for (const park of Object.keys(PARKS)) for (const after of Object.keys(AFTERS)) for (const fn of Object.keys(FNS)) {
    const name = [holder, store, call, park, after, fn].join('.');
    if (!name.includes(filter)) continue;
    const d = path.join(out, name);
    fs.mkdirSync(d, { recursive: true });
    const src = `${COMMON}\n\n${HOLDERS[holder](body(store, call, park, after))}\n\n\n${frame(fn)}\n\n\n${main(fn)}\n`;
    fs.writeFileSync(path.join(d, 'Main.beni'), src);
    list.push(path.resolve(d));
  }
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${list.length} programs`);
