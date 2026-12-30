// sends-forms.mjs <outdir> [filter]: the shapes that #2987 and #3299 newly accept on `browser-inline`
// (kernel §4.4, *One constructor of a value at a time*, and §6 rule 13, fact 2, amended 2026-12-28),
// each with live twins. Two families:
//
// - `send.<msg>.<other>.<use>.<how>.<steps>`: a command sends a message that holds a list it made (`a`)
//   beside another value (`b`), and `update` writes one of them in place. `msg`: a constructor of two
//   arguments (`two`), one of a list and a record (`rec`, the record's `items` and its field slot `n`), one
//   record argument with two fields (`field`), a `Maybe` beside the list (`maybe`). `other` is what `b` is:
//   a second list the command made (`fresh`), a top-level value (`top`), the model's (`model`), a local list
//   the command's lambda captured (`cap`), `a` itself (`alias`), `a` through an identity function
//   (`keep`), `a` through a function the helper is handed (`param`, handed the identity), a record that
//   holds `a` (`wrap`), a closure that captured `a` (`closure`), a copy of the model's (`copy`).
//   `use`: `update` pushes onto `a` (`pa`), onto `b` (`pb`), onto both (`pab`), stores both and pushes
//   later (`store`). `how`: `Cmd.perform` or `Cmd.keyed`. Every view shows the model's, the top-level
//   value's and the stored values' lengths, so a write in place that another holder sees shows.
// - `form.<place>.<change>.<later>.<steps>`: a helper takes the change to a form as a function and puts its
//   answer back in the model (Conduit's `Editor.updateForm`). `place`: under two constructors of one
//   field (`arms`), of two fields of one model (`fields`, live), of two items of one list (`items`, live),
//   of a tuple (`pair`, live), under two constructors inside one constructor (`nested`), at two
//   arguments of one constructor (`args`, live), `Just` or nothing (`maybe`), under two constructors of
//   each item of a list (`rows`). `change`: writes the title (`set`), answers the form (`same`), answers a
//   new form (`new`), answers the form after the title is read (`read`). `later`: no later write
//   (`none`), a write of the shown form's title in place (`bang`), a `Save` that moves the form (`save`).
//
// The oracle (a copying build) judges every one. See bench/ownership-sweeps/README.md.
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/sends-forms.mjs <outdir> [filter]'); process.exit(2); }
const progs = [];
const add = (name, files, steps) => {
  if (filter && !name.includes(filter)) return;
  progs.push({ name, files, steps });
};
const INLINE = 'platforms/browser-inline';

// ---- send -----------------------------------------------------------------------------------------------

// Per message shape: its types, how to build it from `a` and `b` (each `List Int`), how `update`
// reads `a` and `b` back out of the pattern's names, and the pattern.
const msgs = {
  two: { types: '', ctor: 'Loaded (List Int) (List Int)', build: (a, b) => `Loaded ${a} ${b}`, pat: 'Loaded a b', a: 'a', b: 'b' },
  rec: { types: 'type alias R =\n    items : List Int\n    n : Int\n\n\n', ctor: 'Loaded (List Int) R', build: (a, b) => `Loaded ${a} { items = ${b}, n = 3 }`, pat: 'Loaded a r', a: 'a', b: 'r.items' },
  field: { types: 'type alias P =\n    one : List Int\n    two : List Int\n\n\n', ctor: 'Loaded P', build: (a, b) => `Loaded { one = ${a}, two = ${b} }`, pat: 'Loaded p', a: 'p.one', b: 'p.two' },
  maybe: { types: '', ctor: 'Loaded (List Int) (Maybe (List Int))', build: (a, b) => `Loaded ${a} (Just ${b})`, pat: 'Loaded a mb', a: 'a', b: '(Maybe.withDefault mb [])' },
};
// What `b` is, given the name `a` of the list the command made. `pre`: lines before the send in the
// command's lambda; `top`: declarations.
const others = {
  fresh: { b: '[ 7, 8 ]' },
  top: { b: 'topList' },
  model: { b: 'model.xs' },
  cap: { b: 'local', outer: '    local = [ 4 ]\n' },
  alias: { b: 'made' },
  keep: { b: '(keep made)' },
  param: { b: '(g made)', param: true },
  wrap: { b: '(unwrap { inner = made })' },
  closure: { b: '(run λ⊤ → made)' },
  copy: { b: '(List.copy model.xs)' },
};
const usesSend = {
  pa: (m) => `( { model | ys = List.push ${m.a} 9 }, Cmd.none )`,
  pb: (m) => `( { model | ys = List.push ${m.b} 9 }, Cmd.none )`,
  pab: (m) => `( { model | ys = List.push ${m.a} 9, zs = List.push ${m.b} 9 }, Cmd.none )`,
  store: (m) => `( { model | ys = ${m.a}, zs = ${m.b} }, Cmd.none )`,
};
const hows = {
  perform: (body) => `Cmd.perform λsend →\n        made = [ 1, 2 ]\n        send (${body})`,
  keyed: (body) => `Cmd.keyed "load" Cmd.Restart λsend →\n        made = [ 1, 2 ]\n        send (${body})`,
};
const sendSteps = {
  one: 'click #start\nclick #look\n',
  more: 'click #start\nclick #add\nclick #look\nclick #start\nclick #add\nclick #look\n',
};

const sendMain = (mk, ok, uk, hk) => {
  const m = msgs[mk];
  const o = others[ok];
  const loader = o.param ? 'load : (List Int → List Int), Model → Cmd.Cmd Msg\nload g model =' : 'load : Model → Cmd.Cmd Msg\nload model =';
  const call = o.param ? 'load (λl → l) model' : 'load model';
  return `import Cmd
import Html exposing (Html)
import List
import Maybe
import String
import Sub
import Tea


${m.types}type alias Model =
    xs : List Int
    ys : List Int
    zs : List Int
    seen : String


type Msg
    = Start
    | Add
    | Look
    | ${m.ctor}


topList : List Int
topList = [ 5 ]


keep : List Int → List Int
keep l = l


unwrap : { inner : List Int } → List Int
unwrap w = w.inner


run : (⊤ → List Int) → List Int
run k = k ⊤


${loader}
${o.outer || ''}    ${hows[hk](m.build('made', o.b))}


update : Msg, Model → Model × Cmd.Cmd Msg
update msg model =
    case msg of
        Start →
            ( model, ${call} )

        Add →
            ( { model | ys = List.push model.ys 1, zs = List.push model.zs 2 }, Cmd.none )

        Look →
            ( { model | seen = show model }, Cmd.none )

        ${m.pat} →
            ${usesSend[uk](m)}


show : Model → String
show model =
    String.join [ String.fromInt (List.length model.xs), String.fromInt (List.length model.ys), String.fromInt (List.length model.zs), String.fromInt (List.length topList) ] " "


view : Model → Html Msg
view model =
    <main>
        <button id="start" onClick={Start}>start</button><button id="add" onClick={Add}>add</button><button id="look" onClick={Look}>look</button><p>{model.seen}</p><p>{show model}</p>
    </main>


main : Tea.Program
main =
    Tea.element
        { init = λ⊤ → ( { xs = [ 0 ], ys = [], zs = [], seen = "" }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = λ_ → Sub.none
        }
`;
};

for (const mk of Object.keys(msgs)) for (const ok of Object.keys(others)) for (const uk of Object.keys(usesSend)) for (const hk of Object.keys(hows)) for (const sk of Object.keys(sendSteps)) {
  add(`send.${mk}.${ok}.${uk}.${hk}.${sk}`, { 'Main.beni': sendMain(mk, ok, uk, hk), PLATFORM: `${INLINE}\n` }, sendSteps[sk]);
}

// ---- form -----------------------------------------------------------------------------------------------

// Per place: the model's type, its first value, the helper's body (`t` is the change), what `Bang`
// does (a write in place of the form `view` shows first), what `Save` does, and how the model is
// shown.
const places = {
  arms: {
    model: 'status : Status',
    init: '{ status = Editing { title = "" } }',
    helper: `case model.status of
        Editing form →
            { model | status = Editing (t form) }

        Saving form →
            { model | status = Saving (t form) }`,
    bang: `case model.status of
                Editing form →
                    { model | status = Editing { form | title = form.title ++ "!" } }

                Saving form →
                    { model | status = Saving { form | title = form.title ++ "?" } }`,
    save: `case model.status of
                Editing form →
                    { model | status = Saving form }

                Saving form →
                    { model | status = Editing form }`,
    show: 'shown model.status',
  },
  fields: {
    model: 'status : Status\n    kept : Status',
    init: '{ status = Editing { title = "" }, kept = Saving { title = "" } }',
    helper: `case model.status of
        Editing form →
            { model | status = Editing (t form), kept = Saving (t form) }

        Saving form →
            { model | status = Saving (t form) }`,
    bang: `case model.status of
                Editing form →
                    { model | status = Editing { form | title = form.title ++ "!" } }

                Saving _ →
                    model`,
    save: `case model.status of
                Editing form →
                    { model | status = Saving form }

                Saving _ →
                    model`,
    show: 'shown model.status ++ " / " ++ shown model.kept',
  },
  items: {
    model: 'items : List Status',
    init: '{ items = [ Editing { title = "" } ] }',
    helper: `case model.items of
        [ Editing form, …_ ] →
            { model | items = [ Editing (t form), Saving (t form) ] }

        _ →
            model`,
    bang: `case model.items of
                [ Editing form, …rest ] →
                    { model | items = [ Editing { form | title = form.title ++ "!" }, …rest ] }

                _ →
                    model`,
    save: `case model.items of
                [ Editing form, …rest ] →
                    { model | items = [ Saving form, …rest ] }

                _ →
                    model`,
    show: 'String.join (List.map model.items shown) ", "',
  },
  pair: {
    model: 'pair : Status × Status',
    init: '{ pair = ( Editing { title = "" }, Saving { title = "" } ) }',
    helper: `case model.pair of
        ( Editing form, _ ) →
            { model | pair = ( Editing (t form), Saving (t form) ) }

        _ →
            model`,
    bang: `case model.pair of
                ( Editing form, other ) →
                    { model | pair = ( Editing { form | title = form.title ++ "!" }, other ) }

                _ →
                    model`,
    save: `case model.pair of
                ( Editing form, other ) →
                    { model | pair = ( Saving form, other ) }

                _ →
                    model`,
    show: 'pairShown model.pair',
  },
  nested: {
    model: 'outer : Outer',
    init: '{ outer = Open (Editing { title = "" }) }',
    helper: `case model.outer of
        Open (Editing form) →
            { model | outer = Open (Saving (t form)) }

        Open (Saving form) →
            { model | outer = Open (Editing (t form)) }

        Closed →
            model`,
    bang: `case model.outer of
                Open (Editing form) →
                    { model | outer = Open (Editing { form | title = form.title ++ "!" }) }

                Open (Saving form) →
                    { model | outer = Open (Saving { form | title = form.title ++ "?" }) }

                Closed →
                    model`,
    save: `case model.outer of
                Open s →
                    { model | outer = Open s }

                Closed →
                    model`,
    show: 'outerShown model.outer',
  },
  args: {
    model: 'status : Status\n    both : Both',
    init: '{ status = Editing { title = "" }, both = None }',
    helper: `case model.status of
        Editing form →
            { model | status = Editing (t form), both = Two (t form) (t form) }

        Saving form →
            { model | status = Saving (t form) }`,
    bang: `case model.status of
                Editing form →
                    { model | status = Editing { form | title = form.title ++ "!" } }

                Saving _ →
                    model`,
    save: `case model.status of
                Editing form →
                    { model | status = Saving form }

                Saving _ →
                    model`,
    show: 'shown model.status ++ " / " ++ bothShown model.both',
  },
  maybe: {
    model: 'status : Status\n    last : Maybe Form',
    init: '{ status = Editing { title = "" }, last = Nothing }',
    helper: `case model.status of
        Editing form →
            { model | status = Editing (t form) }

        Saving form →
            { model | status = Saving form, last = Just (t form) }`,
    bang: `case model.status of
                Editing form →
                    { model | status = Editing { form | title = form.title ++ "!" } }

                Saving form →
                    { model | status = Saving { form | title = form.title ++ "?" } }`,
    save: `case model.status of
                Editing form →
                    { model | status = Saving form }

                Saving form →
                    { model | status = Editing form }`,
    show: 'shown model.status ++ " / " ++ Maybe.withDefault (Maybe.map model.last λf → f.title) "-"',
  },
  rows: {
    model: 'rows : List Status',
    init: '{ rows = [ Editing { title = "" }, Saving { title = "" } ] }',
    helper: `{ model | rows = List.map model.rows λs →
            case s of
                Editing form →
                    Saving (t form)

                Saving form →
                    Editing (t form)
        }`,
    bang: `case model.rows of
                [ Editing form, …rest ] →
                    { model | rows = [ Editing { form | title = form.title ++ "!" }, …rest ] }

                _ →
                    model`,
    save: `{ model | rows = List.reverse model.rows }`,
    show: 'String.join (List.map model.rows shown) ", "',
  },
};
const changes = {
  set: 'λform → { form | title = form.title ++ c }',
  same: 'λform → form',
  new: 'λ_ → { title = c }',
  read: 'λform → { title = form.title ++ c }',
};
const laters = {
  none: '',
  bang: 'click #bang\n',
  save: 'click #save\n',
};
const formSteps = {
  a: 'click #x\n',
  b: 'click #x\nclick #save\nclick #y\n',
  c: 'click #save\nclick #x\nclick #save\nclick #y\nclick #bang\n',
};

const formMain = (pk, ck) => {
  const p = places[pk];
  return `import Cmd exposing (Cmd)
import Html exposing (Html)
import List
import Maybe
import String
import Sub
import Tea


type alias Form =
    title : String


type Status
    = Editing Form
    | Saving Form


type Outer
    = Open Status
    | Closed


type Both
    = Two Form Form
    | None


type alias Model =
    ${p.model}


type Msg
    = Typed String
    | Bang
    | Save


updateForm : (Form → Form), Model → Model
updateForm t model =
    ${p.helper}


update : Msg, Model → Model × Cmd Msg
update msg model =
    case msg of
        Typed c →
            ( updateForm (${changes[ck]}) model, Cmd.none )

        Bang →
            ( ${p.bang}, Cmd.none )

        Save →
            ( ${p.save}, Cmd.none )


shown : Status → String
shown status =
    case status of
        Editing form →
            "editing " ++ form.title

        Saving form →
            "saving " ++ form.title


pairShown : Status × Status → String
pairShown ( a, b ) =
    shown a ++ " / " ++ shown b


outerShown : Outer → String
outerShown o =
    case o of
        Open s →
            shown s

        Closed →
            "closed"


bothShown : Both → String
bothShown b =
    case b of
        Two f g →
            f.title ++ "+" ++ g.title

        None →
            "none"


view : Model → Html Msg
view model =
    <main>
        <button id="x" onClick={Typed "x"}>x</button><button id="y" onClick={Typed "y"}>y</button><button id="bang" onClick={Bang}>bang</button><button id="save" onClick={Save}>save</button><p>{${p.show}}</p>
    </main>


main : Tea.Program
main =
    Tea.element
        { init = λ⊤ → ( ${p.init}, Cmd.none )
        , update = update
        , view = view
        , subscriptions = λ_ → Sub.none
        }
`;
};

for (const pk of Object.keys(places)) for (const ck of Object.keys(changes)) for (const lk of Object.keys(laters)) for (const sk of Object.keys(formSteps)) {
  add(`form.${pk}.${ck}.${lk}.${sk}`, { 'Main.beni': formMain(pk, ck), PLATFORM: `${INLINE}\n` }, formSteps[sk] + laters[lk] + 'click #x\n' + laters[lk]);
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
