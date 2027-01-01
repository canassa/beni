# Platforms

A platform owns `Program`, the type of `main`, and supplies the host modules. A type of your own with that name is distinct.
Name the platform in `beni.json` (`"build": { "platform": "…" }`) or with `--platform=<name>`. Seven ship in the compiler.

| Platform | `main` | Runs where | Adds |
|---|---|---|---|
| `node` | `Node.Program` | Node | `Node`, `Io`, `ChildProcess`, `Http.Server`, `WebSocket`, `Ssr`, `Random`, and `Html` |
| `browser` | `Browser.Program` | a page | `Browser`, `Cmd`, `Sub`, `Time`, `Dom`, `Http`, `WebSocket`, `Storage`, `Random`, `Browser.Events`, `Browser.Navigation`, the `Gpu` modules, `Browser.Canvas`, `Browser.Image`, `Browser.Video`, `Browser.Source`, and `Html` |
| `browser-tea` | `Tea.Program` | a page | `Tea`, over everything `browser` has |
| `browser-base` | none | a dependency or library | shared commands, subscriptions, timers, window events, `Dom`, `Http`, `Storage`, `WebSocket`, `Random`, the `Gpu` modules and the media modules; no runnable entry |
| `browser-inline` | `Tea.Program` | a page | `Tea`, `Browser`, `Browser.Navigation`, `Cmd`, `Sub`, `Time`, `Browser.Events`, `Dom`, `Http`, `Storage`, `WebSocket`, `Random`, the `Gpu` modules, `Browser.Canvas`, `Browser.Image`, `Browser.Video`, `Browser.Source`, `Html`; compiled views |
| `html` | none | — | the markup vocabulary the four above share |
| `cloudflare` | `Worker.Program` | a Cloudflare Worker | `Worker`: the request, the response, the bindings, Durable Object references |

`api-<platform>.md` lists public interfaces. See `websocket.md` for WebSocket and `webgpu.md` for WebGPU. Every platform except `browser` and `browser-tea` checks ownership: a list, `Dict` or `Set` write that a later read sees is an error (`lists.md`, *Ownership*). A `Dict` or `Set` write edits it in place; on `browser` and `browser-tea` it copies first. Only `browser-inline` also checks record updates.

## `node`

- `main : Program` is a value: `Node.print text`, `Node.printLines lines`, `Node.exitWith message code`, or `Node.done`. A `node` program writes standard output through its `Program`.
- `main = Io.run λ⊤ → …` runs a fiber that can wait: `Io.sleep ms`, `Io.readFile path`, `Io.readDir path`
  (entries sorted by name; `prerender.md`), `Deferred.wait`, `Task.sleep`; both reads give `Result FileError _`.
- `Http.Server.listen { host, port } handler` starts a server; the handler is `Request → Response`
  and runs once per request, in a fiber of its own. `Server.text status body` is a response;
  `Server.wait server` waits until it closes; `Server.close server` stops it.
- `Ssr.render markup` renders an `Html msg` to a `String`. `ChildProcess.run` starts a program (`child-process.md`).
- `Log` lines go to standard error, one `logfmt` line each.
- Run the output with `node out/_main.mjs`.

```beni platform=node
import Http.Server as Server exposing (Request, Response)
import Io
import Node exposing (Program)


main : Program
main = Io.run λ⊤ →
    case Server.listen { host = "127.0.0.1", port = 8080 } handle of
        Err _ →
            Node.exitWith "cannot listen on 8080" 1

        Ok server →
            Server.wait server
            Node.print "stopped"


handle : Request → Response
handle request =
    if request.path == "/" then
        Server.text 200 "hello"
    else
        Server.text 404 "not found"
```

## `cloudflare`

- `main = Worker.program { fetch = route, objects = [] }`. `fetch : Worker.Context, Request →
  Response` answers each request and may wait: `Task.sleep`, `Worker.forward ref request`,
  `Worker.callService service request`. Each request runs on a scheduler of its own, so a defect
  fails only that request.
- Read a request with `Worker.method`, `Worker.url`, `Worker.path`, `Worker.header request name`
  and `Worker.headers`. Build a response with `Worker.text status body`, `Worker.html status body`,
  `Worker.empty status`, `Worker.redirect request target status` and `Worker.withHeader response
  name value`. An invalid response (a status outside 200 to 599, a body on a 204, a bad header) is
  a 500, and one `console.error` line names the fault.
- The bindings: `Worker.var (Worker.env ctx) name` is a plain-text variable (`Maybe String`),
  `Worker.service` a service binding, `Worker.objects` a Durable Object namespace. Each answers
  `Nothing` when the configuration does not declare the name.
- A fiber started with `Task.spawnDetached` runs after the answer, for at most 25 seconds.
- Build with `beni build --platform=cloudflare --out=out Main.beni` and point `wrangler.jsonc`'s
  `main` at `out/_worker.mjs`. The entry file exports the Durable Object classes the app's
  `beni.json` lists under `"exports"`.
- A Durable Object is `Worker.Object.define name schema restore handlers`, listed in `objects` and
  in `beni.json`'s `"exports"`. `schema` is the object's protocol, the type of the messages it
  receives. `restore ctx` builds the state at each start, from `Worker.Storage`. Each handler of
  `Handlers` takes the state and returns the next one; `Object.none ⊤` makes a record with a handler for each kind
  that keeps the state. Events run one at a time: `request` (a `Worker.forward` from the Worker),
  `received` (a message), `alarm` (only at the time `Object.alarmAt` or `alarmIn` set; `alarmIn`
  gives `Err Object.TooFar`, and sets nothing, for a time more than 9007199254740991),
  `tick`/`ticked` (a timer the state names; `tick` must not wait), and the WebSocket handlers.
- Reach an object with `Worker.objects (Worker.env ctx) "NAME" schema`, then `Worker.byName`,
  `Worker.unique` or `Worker.byId`. `Worker.forward ref request` sends a request. `Object.post
  ref message` sends a message and waits for nothing. `Object.ask ref schema (λreply → message)`
  sends a message with a `Reply` and waits for `Object.reply reply value`; a cycle between
  objects is `Err Cycle`, a message that does not parse is `Err Unreadable`, a `Reply` that no
  one can answer is `Err NoReply`, and a receiver that fails while it holds the ask is `Err
  Reset`. `Object.self ctx` is the object's own ref; inside an object, `Object.env ctx` holds the bindings.
- `Worker.Storage.get ctx schema key`, `put`, `delete` and `keys ctx prefix` are the store.
- A defect in a handler stops the object: its fibers are cancelled, their `Task.bracket`
  releases run, the request in flight fails, and the next event starts a new instance.
- A WebSocket is answered by the `request` handler with `Object.accept`; `references/websocket.md`
  has the object's socket.

```beni platform=cloudflare
import Schema
import String
import Worker exposing (Context, Request, Response)
import Worker.Object as Object
import Worker.Storage as Storage


main : Worker.Program
main = Worker.program { fetch = route, objects = [ counter ] }


type alias State =
    count : Int


counter : Worker.Definition
counter = Object.define "Counter" Schema.int restore { Object.none ⊤ | request = serve }


restore : Object.Context Int → State
restore ctx =
    case Storage.get ctx Schema.int "count" of
        Ok (Just count) →
            { count = count }

        _ →
            { count = 0 }


serve : Object.Context Int, State, Request → State × Response
serve ctx state request =
    next = { state | count = state.count + 1 }
    _ = Storage.put ctx Schema.int "count" next.count
    ( next, Worker.text 200 (String.fromInt next.count) )


route : Context, Request → Response
route ctx request =
    case Worker.objects (Worker.env ctx) "COUNTERS" Schema.int of
        Just counters →
            case Worker.forward (Worker.byName counters "main") request of
                Ok response →
                    response

                Err _ →
                    Worker.text 503 "the counter is not available"

        Nothing →
            Worker.text 500 "COUNTERS is not declared"
```

```beni platform=cloudflare
import Worker exposing (Context, Request, Response)


main : Worker.Program
main = Worker.program { fetch = route, objects = [] }


route : Context, Request → Response
route ctx request =
    case Worker.path request of
        "/" →
            Worker.text 200 "hello"

        "/greeting" →
            case Worker.var (Worker.env ctx) "GREETING" of
                Just greeting →
                    Worker.text 200 greeting

                Nothing →
                    Worker.text 500 "GREETING is not declared"

        _ →
            Worker.text 404 "not found"
```

## `browser`

`Browser.program { init, update, view }` is a page program with a model and no effects beyond its
handlers. `init : ⊤ → model` runs at mount. `Browser.mountAt program "cart"` mounts it in the element with
that id instead of `document.body`; `Browser.programs [ … ]` puts several on one page. The page renders
once per task, after the messages of that task, and patches only the holes whose values changed.

## `browser-tea`

The Elm Architecture over `browser`, in beni.

- `Tea.sandbox { init : ⊤ → model, update : msg, model → model, view : model → Html msg }`.
- `Tea.element { init : ⊤ → model × Cmd msg, update : msg, model → model × Cmd msg, view : model → Html msg, subscriptions : model → Sub msg }`.
- `Tea.document` adds a page title; `Tea.application` adds the URL (`Url`, `Key`, `onUrlChange`, `onUrlRequest`).

**Commands.** A `Cmd msg` is data: it names work and does none. The work is a **body**, a function
given `send : msg → ⊤`. A body can wait; it runs in a fiber of the program's scope. It has the log
context of the `update` arm that made the command (`Log.annotate`, `span`, `minimum`, `withSink`).

| Command | Does |
|---|---|
| `Cmd.none`, `Cmd.batch cmds` | nothing; several |
| `Cmd.perform λsend → …` | runs the body |
| `Cmd.task (λ⊤ → work) Done` | runs `work`, which can wait, and sends `Done result` |
| `Cmd.keyed key policy λsend → …` | a body under a key; `Cmd.Restart` cancels the running one, `Cmd.Queue` waits for it, `Cmd.Ignore` drops the new one, `Cmd.Concurrent` runs both |
| `Cmd.cancel key`, `Cmd.cancelAll` | stops keyed work |
| `Cmd.afterRender λsend → …` | runs after the page is patched: focus, measure, scroll |
| `Cmd.log level line` | writes `line` with core's `Log` at `level`, with the log context of the `update` arm |
| `Cmd.map cmd key Wrap` | a child's commands under a parent's message |

**Subscriptions.** `subscriptions model` returns the set that must be live. After each message
the page starts what arrived and cancels what left. `Sub.none`, `Sub.batch`, `Time.every duration
Tick`, `Browser.Events.onKeyDown`, `onKeyUp`, `onResize`, `onAnimationFrame`, `Sub.map`.

**Host modules.** Each failure is a value, never a crash.

- `Http.get { url, expect = Http.expectString }` waits and returns `Result Http.Error String`; `Http.post`,
  `Http.request`; `Http.expectJson` for a type with a `codec`. Call them inside a command's body. To send bytes: `binary.md`, *Send bytes*.
- `Dom.focus id`, `Dom.blur id`, `Dom.scrollIntoViewWith id { block = Dom.Nearest, inline = Dom.Nearest }` (`Start`,
  `Center`, `End`, `Nearest`): `Result Dom.Error ⊤`, at once; after a render, inside `Cmd.afterRender`.
- `Dom.requestFullscreen id : Result Dom.FullscreenError ⊤` waits. Call it in a body from a click's message: it needs
  that user activation. A refusal is `NoElement id`, `Unsupported` (an iPhone), `NotActivated` or `Refused reason`.
  `Dom.exitFullscreen ⊤` leaves; the subscription `Dom.onFullscreenChange Changed` sends each change, Escape too.
- `Storage.get Storage.Local key : Maybe String`; `Storage.set area key value : Result Storage.Error ⊤`
  (`QuotaExceeded`, `Unavailable`); `Storage.remove`.
- `Time.now ⊤ : Posix`; `Time.sleep duration` waits; `Time.every`.
- `Random.generate generator Made : Cmd msg`; `Random.int lo hi`, `Random.float`, `Random.map`.
- `Browser.Navigation.pushUrl key url Failed`, `replaceUrl`, `load`.
- `Log` is core's: `Log.info line` inside a body, `Cmd.log Log.Info line` from `update`. A line
  below `Info` is not written until `Log.setMinimum` lowers the minimum, in `init` for example.

```beni platform=browser-tea
import Cmd exposing (Cmd)
import Html exposing (Html)
import Http
import Sub exposing (Sub)
import Tea
import Time


type alias Model =
    ticks : Int
    body : String


type Msg
    = Tick Time.Posix
    | Fetch
    | Got (Result Http.Error String)


init : ⊤ → Model × Cmd Msg
init ⊤ = ( { ticks = 0, body = "" }, Cmd.none )


update : Msg, Model → Model × Cmd Msg
update msg model =
    case msg of
        Tick _ →
            ( { model | ticks = model.ticks + 1 }, Cmd.none )

        Fetch →
            ( model
            , Cmd.task (λ⊤ → Http.get { url = "/api/body", expect = Http.expectString }) Got
            )

        Got (Ok body) →
            ( { model | body = body }, Cmd.none )

        Got (Err _) →
            ( { model | body = "failed" }, Cmd.none )


view : Model → Html Msg
view model =
    <div>
        <p>{model.ticks} ticks</p>
        <button onClick={Fetch}>Fetch</button>
        <pre>{model.body}</pre>
    </div>


subscriptions : Model → Sub Msg
subscriptions _ = Time.every (Time.seconds 1) Tick


main : Tea.Program
main = Tea.element { init = init, update = update, view = view, subscriptions = subscriptions }
```

## `browser-inline`

The same `Tea` programs as `browser-tea`, `document` and `application` included, so one source
builds on both. The program is compiled, not run: each constructor is recognised where it is called,
and the page ships only what it reaches. The platform checks ownership of lists and of records, so the
ownership checker's errors apply (`lists.md`, *Ownership*). View helpers: `markup.md`. Routing: `routing.md`. Pages: `prerender.md`.

`Time`, `Browser.Events`, `Dom`, `Http`, `Storage`, `WebSocket`, `Random`, `Gpu` and the media modules use the shared base. `Cmd.afterRender` runs after the page is written; `Dom.rendered` waits for it. Stop cancels waiting work. `Cmd.perform` in a log scope is supported: bodies keep creation log context; updates use program context.
Zero-field taggers (`λ_ → Tick`) are supported. A tagger may also wrap the value (`λv → Got (Box v)`) or add constant fields (`Heard "up" _`): that set is made when the page runs, and its values go through `update` as messages. A tagger that may have an effect (`Debug.log`), or that calls code whose end the compiler does not prove (a recursive function, a function it is handed), is called with each value, in the same way. A tagger that changes in place only a list or a record that it made (`List.push`, `{ r | n = 1 }`), or that calls a function that does only this, is not such a tagger. In an application, such a tagger is a compiler limit: tag the value with a constructor, and do the work in `update`. Keyed commands (`Cmd.keyed`, `Cmd.cancel`, `Cmd.cancelAll`, `Cmd.map`) have the same policies as on `browser-tea`. A body that never waits runs in the dispatch that asked for it, so it has ended when the next message arrives. The fibers of one message start in this order: the bodies of its command, in item order, then the subscriptions that its set starts. Thus when a command's timer and a subscription's timer are due at the same time, the command's message comes first, as on `browser-tea`. A subscription set may depend on the model: it is made again after each message whose `update` writes what `subscriptions` reads, and a listener is added in that message. An application's set must not depend on the model yet. A `view` value with an effect other than `Debug`'s (`Random.value`), in a hole or as the choice of an `if` or `case`, is evaluated once per message, in source order. The rows of a `For` and the body of a `Show` are made after the other values of the markup that holds them, as a function call in a hole is: a later value that throws stops the render before a row runs. A `let` of a view helper that a handler reads is evaluated at the render, not at the event. A `let` of a `view` that a `For` row reads, and an argument of a view helper that shows it twice, may change a list or a record that it made itself in place (`List.push (mkList k) 9`, `bump (mkR k)`): each binding that reads it makes its own. `update` may split one message at several places side by side (`Twice fibers policy`, with one helper that matches on each field). A message may carry a function that `update` applies to the model (`Apply f → f model`) when each place that makes the message gives a lambda or a top-level function; a function that the message gets from somewhere else is a compiler limit. A `let` of a `view` whose body is an `if` or a `case` may use `Debug.log`: it is computed at most once per message. A `let` there with another effect is a compiler limit. An `update` must not write the whole model, a record of several fields, as the result of one `foreign` function: write each field that changes (`{ model | items = Store.items model.items }`). Compiler limits: a command must be built from `Cmd`'s functions where `update` returns it (not by `List.map` or a fold).

## `html`

The vocabulary the page platforms and `Ssr` share: every element, attribute and event, with the
payload each event carries (`onInput` gives the input's value as a `String`; `onClick` gives the
`Event`; the pointer events give an `Html.Pointer`, read with `Html.localX` and `Html.localY`).
`Html.map`, `Html.text`, `Html.preventDefault`, `Html.key`, `Html.targetSelection` (a text field's selection, in code
points; `Dom.select id selection` sets one). A program never names this platform; the others include it.
Sources: `docs/design/browser-capability-base.md` §2, §4.1; `docs/design/boundary.md` §5, §9.1, §9.8, §9.10, §9.12, §9.14; `docs/design/browser-inline.md` §3, §4, §8.2, §8.4, §8.7; `docs/design/write-sets.md` §4.2; `platforms/*/beni.json`; the modules' doc comments.
