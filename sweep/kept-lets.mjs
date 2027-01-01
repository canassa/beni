// kept-lets.mjs: `let`s of a page's `view` that `browser-inline` keeps from one pass to the next (memo
// nodes), holding cells of the model that `update` writes in place, and another module's view shown in a
// `view` that begins with `let`s (kernel §6 rule 12, fact 1 and *A kept `let` made again*, #879).
//
//   node bench/ownership-sweeps/kept-lets.mjs <outdir> [filter]
//
// Each page is `<let>.<reader>.<writes>`, on the real `browser-inline`, driven by a script that clicks every
// button in an order that mixes the writes:
// - `let`: what the kept `let` `k` is: the model's record (`rec`), a list field of it (`xs`), the model's
//   records kept by a filter (`filter`) or all of them (`all`), a `Maybe` of a dictionary's list (`dget`), a
//   tuple that holds the record (`tuple`), a new record that holds it (`wrap`), a new record that holds the
//   records' list (`wrapItems`), and a new list of new records made from the model (`made`).
// - `reader`: who reads `k` besides two holes: nobody else (`holes`), an `if` in a hole (`region`), a
//   handler that sends the value `k` holds to `update`, which keeps it in the model (`send`, refused where
//   the kept cells are written after), a `For` over `k`'s list (`rows`), or the `view` itself, which pushes
//   onto the list `k` holds (`writes`, refused: the `view` does not own the model).
// - `writes`: which arms `update` has: all of them (`all`), or only those that write in place (`inplace`).
// The page shows `k` in each hole, so a read of a cell in its old form shows another page, or traps under
// `--sanitize-lists`. `piece.<n>` pages show another module's view, whose handler is read at the event, in
// a `view` that begins with `let`s, beside a kept `let` of the widget's model.
import fs from 'node:fs';
import path from 'node:path';

const out = process.argv[2];
const filter = process.argv[3] ?? '';
if (!out) {
  console.error('usage: node bench/ownership-sweeps/kept-lets.mjs <outdir> [filter]');
  process.exit(2);
}
const ind = (s, n) => s.split('\n').map((l) => (l ? ' '.repeat(n) + l : l)).join('\n');
const progs = [];
const add = (name, files, steps) => {
  if (filter && !name.includes(filter)) return;
  progs.push({ name, files, steps });
};

const head = `import Browser
import Dict exposing (Dict)
import Html exposing (Html)
import Tea


type alias Rec =
    a : Int
    xs : List Int


type alias Item =
    id : Int
    qty : Int


type alias Model =
    rec : Rec
    items : List Item
    d : Dict String (List Int)
    n : Int
    kept : List Item


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


showItems : List Item → String
showItems items = String.join (List.map items λit → "\${String.fromInt it.id}:\${String.fromInt it.qty}") " "


showRec : Rec → String
showRec r = "\${String.fromInt r.a}/\${ints r.xs}"


showPair : Rec × Int → String
showPair p =
    case p of
        ( r, m ) →
            "\${showRec r} \${String.fromInt m}"
`;

// What each kind of `let` is, how a hole shows it, the items it holds for a `send` handler and a `For`.
const lets = {
  rec: { def: 'model.rec', show: 'showRec k', items: null },
  xs: { def: 'model.rec.xs', show: 'ints k', items: null, list: 'k' },
  filter: { def: 'List.filter model.items λit → it.id > 1', show: 'showItems k', items: 'k' },
  all: { def: 'List.map model.items λit → it', show: 'showItems k', items: 'k' },
  dget: { def: 'Dict.get model.d "k"', show: 'Maybe.withDefault (Maybe.map k ints) "none"', items: null },
  tuple: { def: '( model.rec, model.n )', show: 'showPair k', items: null },
  wrap: { def: '{ r = model.rec, m = model.n }', show: '"\${showRec k.r} \${String.fromInt k.m}"', items: null },
  wrapItems: { def: '{ its = model.items, m = model.n }', show: 'showItems k.its', items: 'k.its' },
  made: { def: 'List.map model.items λit → { id = it.id, qty = it.qty + model.n }', show: 'showItems k', items: 'k' },
};

const arms = {
  // In place: the record's field, the record's list, each item's field, the dictionary.
  incA: { inplace: true, msg: 'IncA', body: 'rec = model.rec\n{ model | rec = { rec | a = rec.a + 1 } }' },
  pushXs: { inplace: true, msg: 'PushXs', body: 'rec = model.rec\n{ model | rec = { rec | xs = List.push rec.xs (List.length rec.xs) } }' },
  bumpQty: { inplace: true, msg: 'BumpQty', body: '{ model | items = List.map model.items λit → if it.id == 2 then { it | qty = it.qty + 1 } else it }' },
  insert: { inplace: true, msg: 'Insert', body: '{ model | d = Dict.insert model.d "k" [ model.n, List.length model.items ] }' },
  bumpKept: { inplace: true, msg: 'BumpKept', body: '{ model | kept = List.map model.kept λit → { it | qty = it.qty + 10 } }' },
  // Not in place, or writing nothing a kept `let` holds.
  incN: { inplace: false, msg: 'IncN', body: '{ model | n = model.n + 1 }' },
  drop: { inplace: false, msg: 'Drop', body: '{ model | items = List.filter model.items λit → it.id ≠ 1 }' },
  grow: { inplace: false, msg: 'Grow', body: '{ model | items = model.items ++ [ { id = List.length model.items + 1, qty = 0 } ] }' },
};

const init = '{ rec = { a = 0, xs = [ 1 ] }, items = [ { id = 1, qty = 0 }, { id = 2, qty = 5 }, { id = 3, qty = 7 } ], d = Dict.fromList [ ( "k", [ 4 ] ) ], n = 0, kept = [] }';

function page(letName, reader, writes) {
  const L = lets[letName];
  const use = Object.entries(arms).filter(([, a]) => writes === 'all' || a.inplace);
  const msgs = use.map(([, a]) => `    | ${a.msg}`);
  if (reader === 'send') msgs.push('    | Keep (List Item)');
  const cases = use.map(([, a]) => `        ${a.msg} →\n${ind(a.body, 12)}`);
  if (reader === 'send') cases.push('        Keep its →\n            { model | kept = its }');
  const buttons = use.map(([id, a]) => `        <button id="${id}" onClick={${a.msg}}>${id}</button>`);
  const viewLets = [`    k = ${L.def}`];
  const holes = [`        <p id="k1">{${L.show}}</p>`, `        <p id="k2">{${L.show}}</p>`];
  if (reader === 'region') holes.push(`        {if model.n > 0 then <p id="k3">{${L.show}}</p> else <p id="k3">none</p>}`);
  if (reader === 'send') buttons.push(`        <button id="keep" onClick={Keep ${L.items}}>keep</button>`);
  if (reader === 'rows') holes.push(`        <ul>\n            <For each={${L.items}} keyed={λit → it.id}>\n                {λit → <li>{String.fromInt it.qty}</li>}\n            </For>\n        </ul>`);
  if (reader === 'writes') {
    viewLets.push(`    pushed = List.push ${L.list} 9`);
    holes.push('        <p id="pushed">{ints pushed}</p>');
  }
  holes.push('        <p id="kept">{showItems model.kept}</p>', '        <p id="n">{String.fromInt model.n}</p>');
  const main = `${head}

type Msg
${msgs.join('\n').replace(/^    \|/, '    =')}


update : Msg, Model → Model
update msg model =
    case msg of
${cases.join('\n\n')}


view : Model → Html Msg
view model =
${viewLets.join('\n')}
    <main>
${buttons.join('\n')}
${holes.join('\n')}
    </main>


main : Browser.Program
main = Tea.sandbox { init = λ⊤ → ${init}, update = update, view = view }
`;
  const ids = use.map(([id]) => id);
  const order = [];
  if (reader === 'send') order.push('keep');
  for (let r = 0; r < 3; r++) for (let i = 0; i < ids.length; i++) order.push(ids[(i * (r + 2)) % ids.length]);
  if (reader === 'send') order.push('keep', ...ids);
  return { files: { 'Main.beni': main }, steps: order.map((id) => `click #${id}`).join('\n') + '\n' };
}

for (const l of Object.keys(lets)) {
  for (const reader of ['holes', 'region', 'send', 'rows', 'writes']) {
    if ((reader === 'send' || reader === 'rows') && !lets[l].items) continue;
    if (reader === 'writes' && !lets[l].list) continue;
    for (const writes of ['all', 'inplace']) {
      const p = page(l, reader, writes);
      add(`${l}.${reader}.${writes}`, p.files, p.steps);
    }
  }
}

// ---- another module's view in a `view` that begins with `let`s -------------------------------------------

const widget = `import Html exposing (Html)


pub type alias Model =
    count : Int
    log : List Int


pub init : ⊤ → Model
init ⊤ = { count = 1, log = [] }


pub type Msg
    = Inc
    | Set Int


pub update : Msg, Model → Model
update msg model =
    case msg of
        Inc →
            { model | count = model.count + 1, log = List.push model.log model.count }

        Set n →
            { model | count = n, log = List.push model.log n }


pub view : Model → Html Msg
view model =
    <section>
        <output id="count">{String.fromInt model.count}</output>
        <output id="log">{String.join (List.map model.log String.fromInt) ","}</output>
        <button id="inc" onClick={Inc}>inc</button>
        <button id="double" onClick={Set (model.count * 2)}>double</button>
    </section>
`;

// The program's `let`s: none of the widget's (`label`), the widget's log kept by two holes (`log`, a memo
// node of the widget's list, which `W.update` pushes onto in place), and the widget's model itself (`model`).
const pieceLets = {
  label: { def: 'label = String.fromInt model.n', holes: ['{label}', '{label}'] },
  log: { def: 'log = model.w.log', holes: ['{String.fromInt (List.length log)}', '{String.join (List.map log String.fromInt) ","}'] },
  model: { def: 'wm = model.w', holes: ['{String.fromInt wm.count}', '{String.fromInt (List.length wm.log)}'] },
};
// Where the piece stands: at an element (`element`), in an arm (`arm`, refused: an arm keeps the render's
// closures), or shown from a `let` (`let`, refused: no piece).
for (const [ln, pl] of Object.entries(pieceLets)) {
  for (const at of ['element', 'arm', 'let']) {
    const piece = 'Html.map (W.view model.w) WMsg';
    const lines = [`    ${pl.def}`];
    let hole = `        {${piece}}`;
    if (at === 'arm') hole = `        {if model.n ≥ 0 then ${piece} else <p>none</p>}`;
    if (at === 'let') {
      lines.push(`    shown = ${piece}`);
      hole = '        {shown}';
    }
    const main = `import Browser
import Html exposing (Html)
import Tea
import W


type alias Model =
    w : W.Model
    n : Int


type Msg
    = WMsg W.Msg
    | IncN


update : Msg, Model → Model
update msg model =
    case msg of
        WMsg sub →
            { model | w = W.update sub model.w }

        IncN →
            { model | n = model.n + 1 }


view : Model → Html Msg
view model =
${lines.join('\n')}
    <div>
        <button id="incN" onClick={IncN}>n</button>
        <p id="a">${pl.holes[0]}</p>
        <p id="b">${pl.holes[1]}</p>
${hole}
    </div>


main : Browser.Program
main = Tea.sandbox { init = λ⊤ → { w = W.init ⊤, n = 0 }, update = update, view = view }
`;
    add(`piece.${ln}.${at}`, { 'Main.beni': main, 'W.beni': widget }, ['inc', 'double', 'incN', 'inc', 'double', 'double', 'incN', 'inc'].map((id) => `click #${id}`).join('\n') + '\n');
  }
}

fs.mkdirSync(out, { recursive: true });
const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  for (const [f, s] of Object.entries(p.files)) fs.writeFileSync(path.join(d, f), s);
  fs.writeFileSync(path.join(d, 'PLATFORM'), 'platforms/browser-inline\n');
  fs.writeFileSync(path.join(d, 'steps'), p.steps);
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
