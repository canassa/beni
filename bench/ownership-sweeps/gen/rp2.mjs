// gen/rp2.mjs <outdir> [count] [seed]: random browser-inline pages. Several messages, each a chain of 1-3 writes over
// model collections (lists, Dicts, Sets, rows with inner lists, an undo history of lists, a nested record), some of
// which make one array reachable from two fields; a view of random holes over those fields; random clicks.
//
// Kept from the _generators/ of the blind round blindSC (its rp2big.mjs), with `prng.mjs` as its random source
// in place of a float LCG that cycled (#3237). Its size knobs are environment variables (NMSG, NH, NS); with `HUGE=1`
// each program has a `HUGE` file, for knobs that make it huge on purpose (`run.mjs`, *Build time*).
import fs from 'node:fs';
import path from 'node:path';
import { prng, unit } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
const S0 = process.argv[4] ?? '1';
let seed = Number(S0);
const next = prng(seed);
const rnd = () => unit(next);
const pick = (a) => a[Math.floor(rnd() * a.length)];
const W = [
  ['xs', 'List.push M.xs n'], ['xs', 'List.set M.xs 0 n'], ['xs', 'List.pop M.xs'], ['xs', 'List.swap M.xs 0 1'],
  ['xs', 'List.insertAt M.xs 1 n'], ['xs', 'List.removeAt M.xs 0'], ['xs', '[ …M.xs, n ]'], ['xs', 'List.update M.xs 0 λy → y + n'],
  ['xs', 'pushN M.xs 2'], ['xs', 'List.map M.rs .v'], ['xs', 'Maybe.withDefault (List.head M.hist) M.xs'],
  ['d', 'Dict.insert M.d n (List.length M.xs)'], ['d', 'Dict.remove M.d 1'], ['d', 'Dict.update M.d 1 λm → Just (Maybe.withDefault m 0 + n)'],
  ['d', 'Dict.swap (Dict.insert M.d n n) 1 n'], ['d', 'List.foldl M.xs M.d λv acc → Dict.insert acc v n'],
  ['s', 'Set.insert M.s n'], ['s', 'Set.remove M.s 1'], ['s', 'Set.fromList M.xs'], ['s', 'List.foldl M.xs M.s λv acc → Set.insert acc (v + 1)'],
  ['rs', 'List.update M.rs 0 λr → { r | tags = List.push r.tags n }'], ['rs', 'List.update M.rs 1 λr → { r | v = r.v + n }'],
  ['rs', 'List.push M.rs { id = n * 10 + WI, v = n, tags = M.xs }'], ['rs', 'List.push M.rs { id = n * 10 + WI, v = n, tags = List.copy M.xs }'],
  ['rs', 'List.swap M.rs 0 1'], ['rs', 'List.map M.rs λr → { r | tags = List.push r.tags 1 }'], ['rs', 'List.filter M.rs λr → r.v > 1'],
  ['hist', 'List.push M.hist M.xs'], ['hist', 'List.push M.hist (List.copy M.xs)'], ['hist', 'List.update M.hist 0 λh → List.push h n'],
  ['cfg', 'setTags M.cfg (List.push M.cfg.tags n)'], ['cfg', '{ tags = M.xs, k = n }'], ['cfg', '{ tags = List.copy M.xs, k = n }'], ['cfg', 'setTags M.cfg M.xs'],
  ['UNDO', ''], ['UNDO2', ''], ['WHOLE', ''], ['DEEP', ''], ['SPLIT', ''], ['ARMS', ''],
];
const show = {
  xs: 'ints model.xs', d: 'ints (Dict.keys model.d) ++ "/" ++ ints (Dict.values model.d)', s: 'ints (Set.toList model.s)',
  rs: 'String.join (List.map model.rs λr → String.fromInt r.id ++ "." ++ String.fromInt r.v ++ ":" ++ ints r.tags) " "',
  hist: 'String.join (List.map model.hist ints) "/"', cfg: 'ints model.cfg.tags ++ "k" ++ String.fromInt model.cfg.k',
};
const FIELDS = ['xs', 'd', 's', 'rs', 'hist', 'cfg'];
const holes = [
  (f, i) => `<p id="h${i}">{${show[f]}}</p>`,
  (f, i) => `<p id="h${i}" title={${show[f]}}>t</p>`,
  (f, i) => `<p id="h${i}">{shown${i}}</p>`,
  (f, i) => `{piece "h${i}" (${show[f]})}`,
  (f, i) => ({ xs: `<ul id="h${i}"><For each={model.xs} keyed={False}>{λv → <li>{String.fromInt v}</li>}</For></ul>`, d: `<ul id="h${i}"><For each={Dict.toList model.d} keyed={False}>{λ( k, v ) → <li>{String.fromInt k}={String.fromInt v}</li>}</For></ul>`, s: `<ul id="h${i}"><For each={Set.toList model.s} keyed={λv → v}>{λv → <li>{String.fromInt v}</li>}</For></ul>`, rs: `<ul id="h${i}"><For each={model.rs} keyed={.id}>{λr → <li>{String.fromInt r.v} {ints r.tags}</li>}</For></ul>`, hist: `<ul id="h${i}"><For each={model.hist} keyed={False}>{λh → <li><For each={h} keyed={False}>{λv → <b>{String.fromInt v}</b>}</For></li>}</For></ul>`, cfg: `<ul id="h${i}"><For each={model.cfg.tags} keyed={False}>{λv → <li>{String.fromInt v}</li>}</For></ul>` })[f],
  (f, i) => ({ xs: `<p id="h${i}">{String.fromInt (List.length model.xs)}</p>`, d: `<ul id="h${i}"><For each={Dict.keys model.d} keyed={λk → k}>{λk → <li>{String.fromInt k}={String.fromInt (Maybe.withDefault (Dict.get model.d k) 0)}</li>}</For></ul>`, s: `<p id="h${i}">{String.fromInt (Set.size model.s)}</p>`, rs: `<ul id="h${i}"><For each={model.rs} keyed={False}>{λr → <li><For each={r.tags} keyed={False}>{λt → <i>{String.fromInt t}</i>}</For></li>}</For></ul>`, hist: `<p id="h${i}">{String.fromInt (List.length model.hist)}</p>`, cfg: `<p id="h${i}">{String.fromInt (List.length model.cfg.tags)}</p>` })[f],
  (f, i) => `<p id="h${i}">{showField model ${FIELDS.indexOf(f)}}</p>`,
  (f, i) => `{fieldView "h${i}" model ${FIELDS.indexOf(f)}}`,
  (f, i) => `<Show when={if model.n > 4 then Just (${show[f]}) else Nothing} keyed>{λt → <p id="h${i}">{t}</p>}</Show>`,
];
function gen() {
  const clean = rnd() < 0.5;
  const ALIAS = /tags = M\.xs|M\.hist M\.xs|setTags M\.cfg M\.xs|List\.head M\.hist|^UNDO/;
  const WW = clean ? W.filter(([f, e]) => !ALIAS.test(e) && !ALIAS.test(f)) : W;
  const nmsg = Number(process.env.NMSG ?? 0) || 2 + Math.floor(rnd() * 3);
  const msgs = [];
  for (let m = 0; m < nmsg; m++) {
    const nw = 1 + Math.floor(rnd() * 3);
    const lines = [];
    let cur = 'model';
    for (let w = 0; w < nw; w++) {
      const [f, e] = pick(WW);
      const nx = `m${w + 1}`;
      if (f === 'UNDO') lines.push(`${nx} =\n                case ${cur}.hist of\n                    [ …init, last ] →\n                        { ${cur} | xs = last, hist = init }\n\n                    [] →\n                        ${cur}`);
      else if (f === 'WHOLE') lines.push(`${nx} = bumpAll ${cur} n`);
      else if (f === 'DEEP') lines.push(`${nx} = deepTag ${cur} n`);
      else if (f === 'SPLIT') lines.push(`( sa${w}, sb${w} ) = ( List.push ${cur}.xs n, Dict.insert ${cur}.d n n )\n            ${nx} = { ${cur} | xs = sa${w}, d = sb${w} }`);
      else if (f === 'ARMS') lines.push(`${nx} =\n                case Int.mod n 3 of\n                    0 →\n                        { ${cur} | s = Set.insert ${cur}.s n }\n\n                    1 →\n                        { ${cur} | rs = List.update ${cur}.rs 0 λr → { r | tags = List.set r.tags 0 n } }\n\n                    _ →\n                        { ${cur} | xs = List.removeAt ${cur}.xs 0 }`);
      else if (f === 'UNDO2') lines.push(`${nx} =\n                case ${cur}.hist of\n                    [ first, …rest ] →\n                        { ${cur} | xs = List.push first n, hist = rest }\n\n                    [] →\n                        ${cur}`);
      else lines.push(`${nx} = { ${cur} | ${f} = ${e.replace(/\bM\b/g, cur).replace(/\bWI\b/g, String(w))} }`);
      cur = nx;
    }
    msgs.push({ name: `M${m}`, body: `${lines.join('\n            ')}\n            ( { ${cur} | n = ${cur}.n + 1 }, Cmd.none )` });
  }
  const nh = Number(process.env.NH ?? 0) || 3 + Math.floor(rnd() * 4);
  const hs = [];
  const lets = [];
  for (let i = 0; i < nh; i++) {
    const f = pick(FIELDS);
    const hk = Math.floor(rnd() * holes.length);
    if (hk === 2) lets.push(`shown${i} = ${show[f]}`);
    hs.push(holes[hk](f, i));
  }
  const steps = [];
  const ns = Number(process.env.NS ?? 0) || 6 + Math.floor(rnd() * 8);
  for (let i = 0; i < ns; i++) steps.push(`click #b${Math.floor(rnd() * nmsg)}`);
  const src = `import Cmd exposing (Cmd)
import Dict exposing (Dict)
import Html exposing (Html)
import Set exposing (Set)
import Sub exposing (Sub)
import Tea


type alias Row =
    id : Int
    v : Int
    tags : List Int


type alias Cfg =
    tags : List Int
    k : Int


type alias Model =
    xs : List Int
    d : Dict Int Int
    s : Set Int
    rs : List Row
    hist : List (List Int)
    cfg : Cfg
    n : Int


type Msg
    = ${msgs.map((m) => m.name).join('\n    | ')}


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


pushN : List Int, Int → List Int
pushN xs k =
    if k <= 0 then xs else pushN (List.push xs k) (k - 1)


setTags : Cfg, List Int → Cfg
setTags c t = { c | tags = t }


piece : String, String → Html msg
piece i t = <p id={i}>{t}</p>


bumpAll : Model, Int → Model
bumpAll m n = { xs = List.push m.xs n, d = Dict.insert m.d n 1, s = m.s, rs = m.rs, hist = m.hist, cfg = m.cfg, n = m.n }


deepTag : Model, Int → Model
deepTag m n = { m | cfg = { tags = List.push m.cfg.tags n, k = m.cfg.k + 1 } }


showField : Model, Int → String
showField model k =
    case k of
        0 →
            ${show.xs}

        1 →
            ${show.d}

        2 →
            ${show.s}

        3 →
            ${show.rs}

        4 →
            ${show.hist}

        _ →
            ${show.cfg}


fieldView : String, Model, Int → Html msg
fieldView i model k = <p id={i}>{showField model k}</p>


update : Msg, Model → Model × Cmd Msg
update msg model =
    case msg of
${msgs.map((m) => `        ${m.name} →\n            n = model.n\n            ${m.body}`).join('\n\n')}


view : Model → Html Msg
view model =
${lets.map((l) => `    ${l}\n`).join('')}    <main>
        ${hs.join('\n        ')}
        ${msgs.map((m, i) => `<button id="b${i}" onClick={${m.name}}>b</button>`).join('\n        ')}
    </main>


main : Tea.Program
main =
    Tea.element
        { init = λ⊤ → ( { xs = [ 1, 2, 3 ], d = Dict.fromList [ ( 1, 10 ), ( 2, 20 ) ], s = Set.fromList [ 1, 2 ], rs = [ { id = 1, v = 1, tags = [ 1 ] }, { id = 2, v = 2, tags = [] } ], hist = [ [ 9 ] ], cfg = { tags = [ 5 ], k = 0 }, n = 3 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = λ_ → Sub.none
        }
`;
  return { src, steps: steps.join('\n') + '\n' };
}
const list = [];
for (let i = 0; i < N; i++) {
  const d = path.join(out, `rp${S0}-${String(i).padStart(5, '0')}`);
  fs.mkdirSync(d, { recursive: true });
  const { src, steps } = gen();
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  // `HUGE=1`: the programs are huge on purpose (large knobs), so `run.mjs` gives their builds `--huge-budget`.
  if (process.env.HUGE) fs.writeFileSync(path.join(d, 'HUGE'), '');
  fs.writeFileSync(path.join(d, 'PLATFORM'), 'platforms/browser-inline\n');
  fs.writeFileSync(path.join(d, 'steps'), steps);
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
