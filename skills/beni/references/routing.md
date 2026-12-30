# Routing: documents, applications and the address

`Tea.document`, `Tea.application` and `Browser.Navigation` are on `browser-tea` and on
`browser-inline`, with the same signatures. One source builds on both.

- `Tea.document`: `view` gives `{ title, body }`. The page's title follows the model.
- `Tea.application`: a `document` that owns the address. `init` gets the page's `Url` and
  `Navigation.Key`. A click on a link of the page goes to `onUrlRequest` as `Browser.Internal url`
  or `Browser.External href`. Each change of the address goes to `onUrlChange`. A page opened from a
  file stops at start: it has no `http` or `https` address.
- A link whose own `onClick` handler calls `Html.preventDefault event` is not a request:
  `onUrlRequest` gets nothing for it, and its handler's message goes to `update`. Use this to keep
  one link out of routing.
- `Browser.Navigation`: the commands `pushUrl`, `replaceUrl`, `back`, `forward`, `load` and `reload`.
  The last argument of each is the message for a refusal (`BadUrl`, `CrossOrigin`, `Throttled`).
  The direct forms are `push`, `replace`, `goBack`, `goForward`, `loadPage` and `reloadPage`.
  `currentUrl ⊤` is the address, or `Nothing` for a file. A push is sent to every `onUrlChange`.
- `Url.Parser` and `Url.Builder` are core modules.

```beni platform=browser-inline
import Browser
import Browser.Navigation as Navigation
import Cmd exposing (Cmd)
import Html exposing (Html)
import Sub
import Tea
import Url exposing (Url)


type Msg
    = ClickedLink Browser.UrlRequest
    | UrlChanged Url
    | Refused Navigation.Error


type alias Model =
    key : Navigation.Key
    path : String


update : Msg, Model → Model × Cmd Msg
update msg model =
    case msg of
        ClickedLink (Browser.Internal url) →
            ( model, Navigation.pushUrl model.key (Url.toString url) Refused )

        ClickedLink (Browser.External href) →
            ( model, Navigation.load href Refused )

        UrlChanged url →
            ( { model | path = url.path }, Cmd.none )

        Refused _ →
            ( model, Cmd.none )


view : Model → Tea.Document Msg
view model =
    { title = model.path
    , body =
        <main>
            <a href="/about">about</a>
            <h1>{model.path}</h1>
        </main>
    }


main : Tea.Program
main =
    Tea.application
        { init = λurl key → ( { key = key, path = url.path }, Cmd.none )
        , update = update
        , view = view
        , subscriptions = λ_ → Sub.none
        , onUrlRequest = ClickedLink
        , onUrlChange = UrlChanged
        }
```

## On `browser-inline`

- Write the `{ title, body }` record in the `view` itself.
- A refusal message must not wait: give a constructor, as above.
- `eachUrlRequest` and `eachUrlChange` run in a command's fiber (`Cmd.perform`), as on
  `browser-tea`.
- A link's `href` can change: `href={"/blog/" ++ slug}`. A `javascript:` or `data:text/html` URL is
  written as an empty `href`, as on `browser-tea`. The build checks a literal. The page checks a
  value when it writes it.
- `Browser.prerender` writes a page per route. A prerendered `application`'s `init` gets the route,
  not the address; the address comes to `onUrlChange` (`prerender.md`).

## What `update` owns on `browser-inline`

`update` can write a list or a record of its message in place when nothing else holds the value:

- An application's `init` owns the `Url` that the runtime gives it, and `update` owns the `Url` of
  the message of `onUrlChange`. Thus `{ url | query = Nothing }` edits the record in place, and
  `init` can keep the `Url` in the model for a later write. If `init` puts the one `Url` at two
  places of the model, a write of one is refused.
- `update` owns a list or a record that a command made and sent to it, when the tag of the command
  is a constructor (`Loaded`), a lambda that puts its value in constructors (`λl → Loaded l`,
  `λl → Got (Inner l)`), or `Cmd.map` with such a tag (`Cmd.map (Page.load ⊤) ⊤ GotPage`). The
  message can be of another module. A tag that captures a list of the model
  (`λ_ → Loaded model.items`), or that puts its value at two places (`λl → Two l l`), gives no
  ownership: a write in place of that list is refused (`list_still_used` or `list_may_be_shared`).
- A command's `send` can put a value that the command did not make (a top-level value, a value
  that the command's function captured) beside a list that it made:
  `send (Loaded [ 1, 2 ] base)`. `update` owns the list. A write in place of the other value is
  refused. If the message has one value at two places, a write of that value is refused, and a
  write of the other values is not.
- `update` can give a change to a helper as a function: `updateForm (λform → { form | title = t })
  model`. If the helper puts `transform form` back under the constructor that it took the form
  from (`Editing form → Editing (transform form)`, `Saving form → Saving (transform form)`), the
  form has one holder, and the change is in place. If the helper puts the form at two places that
  one model has together (two fields, two items of a list), a later write of the form is refused.
- A view of another module that has no event handler can be shown anywhere in markup, through a
  helper too. A view of another module that has a handler must be a piece of the `view`.

Sources: `docs/design/boundary.md` §9.4.8, §9.8.13, §9.8.17; `docs/design/browser-inline.md` §10;
`docs/design/ownership-kernel.md` §4.4, §6 rules 12 and 13.
