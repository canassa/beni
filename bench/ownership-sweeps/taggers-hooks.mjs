// taggers-hooks.mjs <outdir> [filter]: the shapes that #3282, #3283 and #3284 newly accept on
// `browser-inline` (kernel §6 rules 12 and 13, amended 2026-12-28), each with live twins. Four families:
//
// - `tag.<where>.<work>.<tagger>.<wrap>.<use>.<steps>`: a command `Cmd.task <work> <tagger>` builds a page message
//   `PMsg` in this module (`local`) or in another one (`page`), and `update` maps it with `<wrap>`. The page's
//   `update` pushes in place onto the list the message holds, and a later `look` shows the model's list,
//   which a fault would have changed. `work`: a fresh list (`fresh`), the model's list (`model`, live),
//   a list the work made from the model's (`copy`). `tagger`: the bare constructor, a lambda that tags,
//   a lambda that tags a fresh list, a lambda that wraps an inner constructor, one that puts its
//   parameter at two places (live), one that captures the model's list (live) or a top-level list
//   (live), a partial application (live), one that keeps its parameter in a cell (live), a helper
//   declaration (refused, a precision loss). `wrap`: `Cmd.map … Got`, a lambda that wraps, a lambda that
//   wraps twice (live), a lambda that wraps beside the model's message (live), `Cmd.map` twice, and no
//   `Cmd.map` (the page's message is the program's: `local` only), and a helper that maps as Conduit's `updateWith`
//   does, handed the bare constructor, a lambda, or a lambda that wraps twice (live). `use`: `update` pushes
//   onto the message's list, stores it in the model (which `add` pushes onto later), or pushes and shows it
//   after (live within `update`). Two scripts of steps.
// - `url.<init>.<change>`: an application's `init` and `update` write the `Url` they are handed in place
//   (`{ url | query = Nothing }`). `init`: writes and drops, keeps the `Url` and writes it (live), keeps
//   it in the model, which `update` writes later. `change`: `onUrlChange` the bare constructor, a lambda,
//   a lambda that puts the `Url` at two places (live), a lambda that keeps the `Url` in a cell (live). Each also with the program's own
//   `Navigation.onUrlChange Seen`, whose `Url` the model keeps (`.listen`).
// - `init.<form>.<program>`: what `init` answers (made, captured, captured and shown, top-level) for a
//   sandbox, an element and an application; `update` pushes in place onto the model's list.
// - `view.<badge>.<shown>`: another module's view with no handler (`plain`), or with a handler read at the
//   event (`handler`), or one whose markup calls a helper of its module (`helper`), shown through a helper, as
//   a piece, in an arm, in a row, or twice; the module also has a piece with a handler. `update` pushes in place
//   onto the list it shows.
//
// The last part of a name says nothing of the twin kind; the oracle (a copying build) judges every one.
// See bench/ownership-sweeps/README.md.
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/taggers-hooks.mjs <outdir> [filter]'); process.exit(2); }
const progs = [];
const add = (name, files, steps) => {
  if (filter && !name.includes(filter)) return;
  progs.push({ name, files, steps });
};
const INLINE = 'platforms/browser-inline';

// ---- tag ------------------------------------------------------------------------------------------------

const works = {
  fresh: 'λ⊤ → [ 1, 2 ]',
  model: 'λ⊤ → xs',
  copy: 'λ⊤ → List.map xs λx → x + 1',
};
const taggers = {
  bare: 'Loaded',
  lam: 'λl → Loaded l',
  lamfresh: 'λ_ → Loaded [ 7 ]',
  lamwrap: 'λl → Wrapped (Inner l)',
  lamdup: 'λl → Two l l',
  lamcap: 'λ_ → Loaded xs',
  lamcap2: 'λl → Two l xs',
  lamtop: 'λ_ → Loaded top',
  partial: 'Two _ xs',
  keep: 'λl → keep l',
  helper: 'tagHelper',
};
const wraps = {
  map: (c) => `Cmd.map (${c}) ⊤ Got`,
  maplam: (c) => `Cmd.map (${c}) ⊤ λm → Got m`,
  mapdup: (c) => `Cmd.map (${c}) ⊤ λm → GotTwo m m`,
  mapbeside: (c) => `Cmd.map (${c}) ⊤ λm → GotTwo m (Loaded model.xs)`,
  maptwice: (c) => `Cmd.map (Cmd.map (${c}) ⊤ λm → m) ⊤ Got`,
  helper: (c) => `updateWith (${c}) Got`,
  helperlam: (c) => `updateWith (${c}) λm → Got m`,
  helperdup: (c) => `updateWith (${c}) λm → GotTwo m m`,
  none: (c) => c,
};
const uses = {
  push: (q) => `{ model | n = model.n + ${q}pupdate sub }`,
  store: (q) => `{ model | xs = ${q}listOf sub }`,
  pushshow: (q) => `{ model | n = model.n + ${q}pupdate sub, seen = show (${q}listOf sub) }`,
};
const stepss = {
  one: 'click #load\nclick #look\n',
  two: 'click #load\nclick #look\nclick #add\nclick #load\nclick #load\nclick #look\n',
};

const pageDecls = (work, tagger) => `${'type Inner'}
    = Inner (List Int)


type PMsg
    = Loaded (List Int)
    | Two (List Int) (List Int)
    | Wrapped Inner
    | Go
    | See
    | More


top : List Int
top = [ 40, 41 ]


stash : Ref.Ref (List (List Int))
stash = Ref.make []


${tagger.includes('keep') ? 'keep : List Int → PMsg\nkeep l =\n    Ref.set stash [ l ]\n    Loaded l\n\n\n' : ''}${tagger === 'tagHelper' ? 'tagHelper : List Int → PMsg\ntagHelper l = Loaded l\n\n\n' : ''}load : List Int → Cmd PMsg
load xs = Cmd.task (${work}) (${tagger})


pushed : List Int → Int
pushed l = List.length (List.push l 9)


pupdate : PMsg → Int
pupdate msg =
    case msg of
        Loaded l →
            pushed l

        Two a b →
            pushed a + pushed b

        Wrapped (Inner l) →
            pushed l

        _ →
            0


listOf : PMsg → List Int
listOf msg =
    case msg of
        Loaded l →
            l

        Two a _ →
            a

        Wrapped (Inner l) →
            l

        _ →
            []


stashed : ⊤ → String
stashed ⊤ = String.join (List.map (Ref.with stash identity) λl → String.join (List.map l String.fromInt) "+") ";"`;

const tagMain = (where, work, tagger, wrap, use) => {
  const local = where === 'local';
  const q = local ? '' : 'Page.';
  const cmd = wraps[wrap](`${q}load model.xs`);
  const head = `import Cmd exposing (Cmd)
import Html exposing (Html)
${local ? '' : 'import Page exposing (PMsg, Loaded, Two, Wrapped, Inner)\n'}import Ref
import Sub
import Tea
`;
  const decls = local ? `\n\n${pageDecls(works[work], taggers[tagger])}` : '';
  const msg = wrap === 'none'
    ? 'PMsg'
    : 'Msg';
  const msgType = wrap === 'none' ? '' : `

type Msg
    = Got PMsg
    | GotTwo PMsg PMsg
    | Load
    | Add
    | Look


updateWith : Cmd sub, (sub → Msg) → Cmd Msg
updateWith cmd toMsg = Cmd.map cmd ⊤ toMsg`;
  // With no `Cmd.map`, the page's message type is the program's: its `Go` and `See` are the buttons'.
  const update = wrap === 'none'
    ? `update : PMsg, Model → Model × Cmd PMsg
update msg model =
    case msg of
        Go →
            ( model, ${cmd} )

        More →
            ( { model | xs = List.push model.xs 5 }, Cmd.none )

        See →
            ( { model | seen = "${'${'}show model.xs} ${'${'}${q}stashed ⊤}" }, Cmd.none )

        _ →
            sub = msg
            ( ${uses[use](q)}, Cmd.none )`
    : `update : Msg, Model → Model × Cmd Msg
update msg model =
    case msg of
        Got sub →
            ( ${uses[use](q)}, Cmd.none )

        GotTwo a b →
            ( { model | n = model.n + ${q}pupdate a + ${q}pupdate b }, Cmd.none )

        Load →
            ( model, ${cmd} )

        Add →
            ( { model | xs = List.push model.xs 5 }, Cmd.none )

        Look →
            ( { model | seen = "${'${'}show model.xs} ${'${'}${q}stashed ⊤}" }, Cmd.none )`;
  const loadMsg = wrap === 'none' ? 'Go' : 'Load';
  const lookMsg = wrap === 'none' ? 'See' : 'Look';
  return `${head}${decls}${msgType}


type alias Model =
    xs : List Int
    n : Int
    seen : String


show : List Int → String
show l = String.join (List.map l String.fromInt) ","


${update}


view : Model → Html ${msg}
view model =
    <main>
        <button id="load" onClick={${loadMsg}}>load</button>
        <button id="look" onClick={${lookMsg}}>look</button>\n        <button id="add" onClick={${wrap === 'none' ? 'More' : 'Add'}}>add</button>
        <p id="n">{model.n}</p>
        <p id="seen">{model.seen}</p>
        <p id="xs">{show model.xs}</p>
    </main>


main : Tea.Program
main =
    Tea.element
        { init = λ⊤ → ( { xs = [ 1, 2, 3 ], n = 0, seen = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = λ_ → Sub.none
        }
`;
};
const pageModule = (work, tagger) => `--! A page whose command builds its message.

import Cmd exposing (Cmd)
import Ref


${pageDecls(works[work], taggers[tagger]).replace(/^(type Inner|type PMsg|top :|stash :|keep :|tagHelper :|load :|pushed :|pupdate :|listOf :|stashed :)/gm, (m) => (m.startsWith('type') ? 'pub ' + m : 'pub ' + m))}
`;
for (const where of ['local', 'page'])
  for (const work of Object.keys(works))
    for (const tagger of Object.keys(taggers))
      for (const wrap of Object.keys(wraps))
        for (const use of Object.keys(uses))
          for (const steps of Object.keys(stepss)) {
            if (wrap === 'none' && where === 'page') continue;
            const files = { 'Main.beni': tagMain(where, work, tagger, wrap, use), PLATFORM: `${INLINE}\n` };
            if (where === 'page') files['Page.beni'] = pageModule(work, tagger);
            add(`tag.${where}.${work}.${tagger}.${wrap}.${use}.${steps}`, files, stepss[steps]);
          }

// ---- url ------------------------------------------------------------------------------------------------

const inits = {
  drop: 'λurl _ → ( { url = Nothing, path = (trim url).path, n = 0 }, Cmd.none )',
  keepwrite: 'λurl _ → ( { url = Just url, path = (trim url).path, n = 0 }, Cmd.none )',
  keep: 'λurl _ → ( { url = Just url, path = url.path, n = 0 }, Cmd.none )',
  twice: 'λurl _ → ( { url = Nothing, path = "${(trim url).path} ${(trim url).path}", n = 0 }, Cmd.none )',
};
const changes = {
  bare: 'Changed',
  lam: 'λu → Changed u',
  dup: 'λu → ChangedTwo u u',
  keep: 'λu → keepUrl u',
};
const urlMain = (init, change, listen) => `import Browser
import Browser.Navigation
import Cmd exposing (Cmd)
import Html exposing (Html)
import Ref
import Sub
import Tea
import Url exposing (Url)


type Msg
    = Changed Url
    | ChangedTwo Url Url
    | Requested Browser.UrlRequest
    | Look
    | Seen Url


type alias Model =
    url : Maybe Url
    path : String
    n : Int


kept : Ref.Ref (List Url)
kept = Ref.make []


${change === 'keep' ? 'keepUrl : Url → Msg\nkeepUrl u =\n    Ref.set kept [ u ]\n    Changed u\n\n\n' : ''}trim : Url → Url
trim url = { url | query = Nothing, path = url.path ++ "!" }


shown : Maybe Url → String
shown u =
    case u of
        Just x →
            Url.toString x

        Nothing →
            "-"


update : Msg, Model → Model × Cmd Msg
update msg model =
    case msg of
        Changed u →
            ( { model | path = (trim u).path, n = model.n + 1 }, Cmd.none )

        ChangedTwo a b →
            ( { model | path = "${'${'}(trim a).path} ${'${'}b.path}", n = model.n + 1 }, Cmd.none )

        Seen u →
            ( { model | url = Just u }, Cmd.none )

        Requested _ →
            ( model, Cmd.none )

        Look →
            sep = ";"
            before = shown model.url
            ( { model | url = Maybe.map model.url trim, path = "${'${'}model.path} ${'${'}before} ${'${'}String.join (List.map (Ref.with kept identity) Url.toString) sep}" }, Cmd.none )


main : Tea.Program
main =
    Tea.application
        { init = ${inits[init]}
        , update = update
        , view = λmodel → { title = "t", body = <main><button id="look" onClick={Look}>look</button><p id="path">{model.path}</p><p>{model.n}</p></main> }
        , subscriptions = λ_ → ${listen ? 'Browser.Navigation.onUrlChange Seen' : 'Sub.none'}
        , onUrlRequest = Requested
        , onUrlChange = ${changes[change]}
        }
`;
for (const init of Object.keys(inits))
  for (const change of Object.keys(changes))
    for (const listen of [false, true])
      add(`url.${init}.${change}${listen ? '.listen' : ''}`, { 'Main.beni': urlMain(init, change, listen), PLATFORM: `${INLINE}\n` }, 'url "/a/b?q=1#f"\nclick #look\nhash "#g"\nclick #look\nhash "#h"\nclick #look\n');

// ---- init -----------------------------------------------------------------------------------------------

// What a program's `init` answers: a record it makes, one it captured (the record keeps a capture for
// ever: live), one it captured that the view reads too (live), a top-level one (live), and, for an
// application, one made from the `Url` it is handed. `update` pushes in place onto the model's list.
const initForms = {
  fresh: ['', 'λ⊤ → { items = [ 7 ] }'],
  cap: ['    m = { items = [ 7 ] }\n', 'λ⊤ → m'],
  capview: ['    m = { items = [ 7 ] }\n', 'λ⊤ → m'],
  top: ['    m = initial\n', 'λ⊤ → m'],
};
const initProgs = ['sandbox', 'element', 'application'];
for (const form of Object.keys(initForms))
  for (const prog of initProgs) {
    const [local, initFn] = initForms[form];
    const shownCap = form === 'capview' ? ' {String.join (List.map m.items String.fromInt) ","}' : '';
    const body = `<main><button id="add" onClick={Add}>add</button><p id="items">{String.join (List.map model.items String.fromInt) ","}${shownCap}</p></main>`;
    const initOf = prog === 'sandbox' ? initFn : prog === 'element' ? `λ⊤ → ( (${initFn}) ⊤, Cmd.none )` : `λurl _ → ( (${initFn}) ⊤, Cmd.none )`;
    const updateOf = prog === 'sandbox' ? 'λ_ model → { model | items = List.push model.items 8 }' : 'λmsg model →\n                case msg of\n                    Add →\n                        ( { model | items = List.push model.items 8 }, Cmd.none )\n\n                    _ →\n                        ( model, Cmd.none )';
    const fields = prog === 'sandbox'
      ? `{ init = ${initOf}\n        , update = ${updateOf}\n        , view = λmodel → ${body}\n        }`
      : prog === 'element'
        ? `{ init = ${initOf}\n        , update =\n            ${updateOf}\n        , view = λmodel → ${body}\n        , subscriptions = λ_ → Sub.none\n        }`
        : `{ init = ${initOf}\n        , update =\n            ${updateOf}\n        , view = λmodel → { title = "t", body = ${body} }\n        , subscriptions = λ_ → Sub.none\n        , onUrlRequest = Requested\n        , onUrlChange = Changed\n        }`;
    const main = `import Browser
import Cmd
import Html exposing (Html)
import Sub
import Tea
import Url exposing (Url)


type Msg
    = Add
    | Requested Browser.UrlRequest
    | Changed Url


initial : { items : List Int }
initial = { items = [ 7 ] }


main : Tea.Program
main =
${local}    Tea.${prog}
        ${fields}
`;
    add(`init.${form}.${prog}`, { 'Main.beni': main, PLATFORM: `${INLINE}\n` }, `${prog === 'application' ? 'url "/a"\n' : ''}click #add\nclick #add\n`);
  }

// ---- view -----------------------------------------------------------------------------------------------

const badges = {
  plain: 'pub badge : List Int → Html msg\nbadge xs = <span><b class="badge">{String.join (List.map xs String.fromInt) ","}</b></span>',
  handler: 'pub badge : List Int → Html Msg\nbadge xs = <span><b class="badge" onClick={Saw xs}>{String.join (List.map xs String.fromInt) ","}</b></span>',
  helper: 'pub badge : List Int → Html msg\nbadge xs = <span><b class="badge">{inner xs}</b></span>\n\n\ninner : List Int → Html msg\ninner xs = <i>{List.length xs}</i>',
};
const showns = {
  helper: ['page : List Int → Html Msg\npage xs = <p>{Badge.badge xs}</p>', '{page model.xs}'],
  piece: ['', '{Badge.badge model.xs}'],
  arm: ['', '{if model.n > 0 then Badge.badge model.xs else <i>none</i>}'],
  twice: ['page : List Int → Html Msg\npage xs = <p>{Badge.badge xs}</p>', '{page model.xs}{Badge.badge model.xs}'],
  row: ['', '<For each={[ 1, 2 ]}>{λ_ → Badge.badge model.xs}</For>'],
};
for (const badge of Object.keys(badges))
  for (const shown of Object.keys(showns)) {
    const msgMod = `--! The message the badge sends.\n\npub type Msg\n    = Add\n    | Saw (List Int)\n`;
    const badgeMod = `--! A view another module shows.\n\nimport Html exposing (Html)\nimport Msg exposing (Msg, Add, Saw)\n\n\n${badges[badge]}\n\n\npub button : msg → Html msg\nbutton clicked = <span><button id="add" onClick={clicked}>add</button></span>\n`;
    const [helper, hole] = showns[shown];
    const main = `import Badge
import Cmd
import Html exposing (Html)
import Msg exposing (Msg, Add, Saw)
import Sub
import Tea


type alias Model =
    xs : List Int
    n : Int


${helper ? helper + '\n\n\n' : ''}view : Model → Html Msg
view model = <main>{Badge.button Add}${hole}<p id="n">{model.n}</p></main>


update : Msg, Model → Model × Cmd.Cmd Msg
update msg model =
    case msg of
        Add →
            ( { model | xs = List.push model.xs model.n, n = model.n + 1 }, Cmd.none )

        Saw l →
            ( { model | n = model.n + List.length l }, Cmd.none )


main : Tea.Program
main =
    Tea.element
        { init = λ⊤ → ( { xs = [ 1 ], n = 0 }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = λ_ → Sub.none
        }
`;
    add(`view.${badge}.${shown}`, { 'Main.beni': main, 'Badge.beni': badgeMod, 'Msg.beni': msgMod, PLATFORM: `${INLINE}\n` }, 'click #add\nclick .badge\nclick #add\nclick .badge\n');
  }

// ---- write the programs ------------------------------------------------------------------------------------

fs.mkdirSync(out, { recursive: true });
const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  for (const [f, s] of Object.entries(p.files)) fs.writeFileSync(path.join(d, f), s);
  if (p.steps) fs.writeFileSync(path.join(d, 'steps'), p.steps);
  list.push(path.resolve(d));
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
