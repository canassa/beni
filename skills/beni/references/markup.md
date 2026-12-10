# Markup

Markup is JSX in the language: `<div class="a">{name}</div>` is an expression of the platform's
markup type, `Html msg`. The vocabulary — which elements, attributes and events exist — comes
from the `html` platform (`api-html.md` lists all of it); the language knows none of it.

## Elements and attributes

- A lower-case tag is an element: `<div>`, `<input />`, `<my-widget>`. A closing tag repeats the
  name (`mismatched_closing_tag` otherwise). `<p></p>` and `<p />` are the same.
- `name="text"` is a string attribute. `name={expr}` is any typed value. A bare `name` is
  `name={True}`. Character references in text and quoted values are decoded.
- Markup starts only where an operand starts: after `=`, `→`, `(`, `,`, in a hole, as an argument in parentheses.
- `value` on `<progress>`, `<meter>` and `<output>` takes a `String`. Use
  `String.fromInt` to show an integer value.
- A child is text, a hole `{expr}`, or more markup. A hole holds a `String`, `Int`, `Float`,
  `Bool` or `Char` (rendered as text), an `Html msg`, a `Maybe (Html msg)` or a `List (Html msg)`
  (matched by position). Anything else is `child_not_renderable`. `if` and `case` are expressions,
  so they work in a hole; there is no non-keyed `Show`. A `{}` that holds only a `--` comment renders
  nothing.
- `<>…</>` is a fragment.
- `class={[ ( "row", True ), ( "danger", isLate ) ]}` is a class list; `style={[ ( "--gap", "4px" ) ]}`
  a style list. A plain `String` works on both.
- `<iframe sandbox="" srcdoc={page} />` shows a document from HTML text. The value is escaped, so
  it never becomes markup of your page. The frame runs the document's scripts only when `sandbox`
  holds `allow-scripts`. An element with `srcdoc` must have a constant `sandbox` without
  `allow-same-origin`: with that token, or with no `sandbox`, the frame's scripts can read and
  change your page. Anything else is the error `srcdoc_without_sandbox`: no `sandbox`, a `sandbox`
  from a value, or a `sandbox` with `allow-same-origin`. A quoted `"srcdoc"` is the error
  `untyped_srcdoc_attribute`.

```beni platform=html
import Html exposing (Html)


pub type alias Row =
    label : String
    late : Bool


pub view : List Row → Html msg
view rows =
    <table class="rows">
        <For each={rows} keyed={.label}>
            {λrow → <tr class={[ ( "row", True ), ( "late", row.late ) ]}><td>{row.label}</td></tr>}
        </For>
    </table>
```

A `sandbox` from a value is refused, because the compiler cannot see its tokens:

```beni platform=html refused=srcdoc_without_sandbox
import Html exposing (Html)


pub frame : String, String → Html msg
frame mode page = <iframe sandbox={mode} srcdoc={page} />
```

## Events

An event attribute takes a **handler**: a message, or a function from the event's payload to a
message. Which one is decided by the handler's type.

- `onClick={Clicked}` sends `Clicked`.
- `onInput={Typed}` sends `Typed` with the `String` value of an `<input>`, `<select>` or `<textarea>`.
- A text input shows the model's value. When `update` changes the typed text (for example, to upper
  case), the caret stays at the offset it had. If the new text is shorter, the offset is cut to its
  length. The page does not map the caret through the change. A file input (`type="file"`) accepts only the `value` `""`, which removes its files. The page does not write a different value.
- A handler receives the raw `Html.Event` where the vocabulary says so (`onKeyDown`, `onSubmit`,
  `onClick` through a lambda). It can call `Html.preventDefault event` itself, as a statement,
  then return the message. `Html.key event`, `Html.targetValue event` and `Html.targetChecked event`
  read it. These two give `Maybe String` and `Maybe Bool`: `Nothing` on a `<div>`, for example.
- A handler must not wait. It returns a message and does nothing else.
- On `browser-inline`, a handler can be any function or message value. In another module's
  markup, a handler that is not a constructor alone must not read a `let` of that module's `view`.

```beni platform=html
import Html exposing (Html)


type Msg
    = Typed String
    | Submitted
    | Pressed String


pub form : String → Html Msg
form draft =
    <form onSubmit={λevent → submitted event}>
        <input value={draft} onInput={Typed} onKeyDown={λevent → Pressed (Html.key event)} />
        <button>Add</button>
    </form>


submitted : Html.Event → Msg
submitted event =
    Html.preventDefault event
    Submitted
```

### Pointer input and the context menu

The mouse, the pen and a touch screen use one set of events, `onPointerDown` and the others.
`onContextMenu` is the event of the context menu. Each handler gets an `Html.Pointer`, with the
point, the pointer and the buttons. Read `references/pointer.md`.

## Components

A capitalised tag names a module, and the component is that module's `view`: `<TodoItem todo={t}
done />` is `TodoItem.view { todo = t, done = True }`. `<Card.header title="x" />` is
`Card.header { title = "x" }`. The module comes from this file's imports.

- The callee takes one record and returns `Html msg`. Each attribute is a field; the record is
  closed.
- `<Card {…Card.defaults} title="x" />` spreads a record first, then overrides fields: optional
  props.
- A module cannot name itself in a tag yet. Inside the module, write the call: `{badge { count = 3 }}`.

## `For` and `Show`

```text
<For each={rows} keyed={.id} fallback={<p>No rows</p>}>
    {λrow → <tr>…</tr>}
</For>

<Show when={model.editing} keyed fallback={<p>Pick one</p>}>
    {λuser → <UserEditor user={user} />}
</Show>
```

- `For` renders a list. `each` is the `List a`; the child is one hole holding the row function,
  `a → Html msg` or `a, Int → Html msg`. `keyed={f}` keeps a row's DOM by key (`f` returns a `String`,
  `Int`, `Float`, `Char` or `Bool`); `keyed={False}` by position. A bare `keyed`, `keyed={True}`, or no
  `keyed`, keeps the row of an item by the item itself, and that is allowed only when the items are a
  `String`, `Int`, `Float`, `Char`, `Bool` or `Order`. For any other item (a record, a list, a tuple,
  a custom type) write a key or `keyed={False}`: no `keyed` is `unkeyed_for`, and `keyed={True}` is
  `for_keyed_by_reference`. `fallback` shows when the list is empty.
- `Show` renders a `Maybe`. `when : Maybe a`; the child is `a → Html msg`; `keyed` remounts when
  the identity (or the key `keyed={f}`) changes; `fallback` shows on `Nothing`. A `fallback` runs only while it shows.
- A row function whose body is markup is compiled in place; any other function is called per row.

- Items that are not simple values need a key or a position:

```beni platform=html refused=unkeyed_for
import Html exposing (Html)


pub type alias Row =
    id : Int
    label : String


pub view : List Row → Html msg
view rows =
    <ul>
        <For each={rows}>{λrow → <li>{row.label}</li>}</For>
    </ul>
```

```beni platform=html refused=for_keyed_by_reference
import Html exposing (Html)


pub type alias Row =
    id : Int
    label : String


pub view : List Row → Html msg
view rows =
    <ul>
        <For each={rows} keyed={True}>{λrow → <li>{row.label}</li>}</For>
    </ul>
```

- Over a `List String` the same `For` needs no `keyed`:

```beni platform=html
import Html exposing (Html)


pub view : List String → Html msg
view names =
    <ul>
        <For each={names}>{λname → <li>{name}</li>}</For>
    </ul>
```


## `Html.map` and the plain-call form

- `Html.map child Wrap` maps a child's messages: subject first.
- `Html.text s` is a text node as a value.
- Every markup form has a plain-call form with the same type; markup is the one the formatter
  keeps.

## Trusted Types

Set `"trustedTypes": true` in `beni.json` when the page's Content Security Policy has
`require-trusted-types-for 'script'`. On `browser` and `browser-tea`:

- The build makes each template with DOM calls, not with `innerHTML`. The page needs no Trusted
  Types policy for its markup, so `trusted-types 'none'` is enough. A build without the key is not
  changed.
- These are refused with the error `trusted_types_sink`, because the policy refuses them: a raw
  attribute (`innerHTML`), `srcdoc`, and `<script>`. Take them out of the program.
- `browser-inline` does not support the key: `build` stops with exit 2.
- A worker needs a policy of its own; see `worker-messages.md`, *Trusted Types*.

```text
{ "trustedTypes": true }
Content-Security-Policy: require-trusted-types-for 'script'; trusted-types beni-workers
```

## Why a render is cheap

A render clones a template once and patches only the holes whose values changed, by identity. A
record update keeps the identity of every field it does not name, and an unchanged field costs
nothing. Build the model with updates, and keep an untouched list as the same value.

## Helpers on `browser-inline`

A view helper's markup, and a markup `let`, constant or argument, is written where a hole shows it.
`Html msg` is also an ordinary value, as in Elm: a hole can show markup a function returns, a
`Maybe (Html msg)`, a `List (Html msg)`, `Html.map` or `Html.text`; a `For` row or `view` can
return such markup. It is compiled to templates, and only values that differ are written. Still
compiler limitations: a `For`, `Show`, component or several nodes in markup held as a value; a
markup `let` passed to a helper; a helper argument with an effect that several binding
functions read; a class or style list held as a value or with an empty, repeated or spaced name.
Markup `view` reads from the model (`{model.header}`) is refused: keep data in the model.

Keep the program as it is and report the limitation. Do not change its evaluation to make it
compile. Only arm values that are proved pure and total are evaluated before their arm is shown.
Other values are evaluated in the selected arm, from the current model. An argument that has an
effect and that only an event reads is evaluated when its binding is refreshed, and a click does
not evaluate it again.

`view` can have `let`s and statements before its markup. A `let` that more holes, an event or a
branch read is computed one time when a value that it reads changes. A statement runs at the start
and when a value that it reads changes. A pattern `let` must be pure and total.

The body of `view`, a hole, or a helper body that a hole calls can be an `if` or a `case` of arms
that are one element, `<></>` or a one-element helper call. Limits: a choice with an effect, an unused
arm `let`, a `let` before a helper's branch, and a branch in an eager arm.
A `Show` among the children of an element compiles: a body as a `For`'s row function below, and a fallback of one element or `Html.text`. A text hole can stand beside elements, `<p><b>{n}</b> left</p>`, except on a page that prerenders.

## SVG and MathML

The `html` vocabulary also declares SVG: `<svg>`, `<rect>`, `<circle>`, `<path>`, `viewBox`,
`stroke-width`, `xlink:href` and more. A drawing is `Html msg`, with the same holes, events,
`For`s, branches and values as HTML. Names keep their case (`viewBox`), and every SVG attribute
takes a `String`. `html` declares no MathML element. A platform can declare `mathml` elements,
and they follow the same rules inside a `<math>`.

The page's parser gives an element its namespace from where the element stands. So:

- Put SVG elements inside an `<svg>`. Put HTML inside a drawing in a `<foreignObject>`.
- An `<a>`, `<title>` or `<style>` inside an `<svg>` is the SVG element.
- An element in the wrong namespace's place is the error `markup_restructured`: a `<rect>` in a
  `<div>`, a `<div>` in an `<svg>`, a `<rect>` in a `<foreignObject>`.
- A function can return SVG markup, and a `For` row can be an SVG element. They draw in an
  `<svg>`.
- On `browser-inline`, the `view` must not start with an SVG element other than `<svg>`. A `Bool`
  attribute whose value changes (`hidden`) on an SVG element is a compiler limitation.

```beni platform=browser-inline
import Browser
import Html exposing (Html)
import Tea


type Msg
    = Pick Int


dot : Int → Html Msg
dot x = <circle cx={String.fromInt x} cy="5" r="2" onClick={Pick x} />


view : Int → Html Msg
view picked =
    <main>
        <svg viewBox="0 0 40 10">
            <title>picked {String.fromInt picked}</title>
            <For each={[ 5, 15, 25 ]} keyed={λx → x}>{dot}</For>
            <use xlink:href="#mark${String.fromInt picked}" />
        </svg>
    </main>


main : Browser.Program
main = Tea.sandbox { init = λ⊤ → 0, update = λ(Pick x) _ → x, view = view }
```

An HTML element inside a drawing is refused:

```beni platform=browser-inline refused=markup_restructured
import Html exposing (Html)


pub label : String → Html msg
label s = <svg><p>{s}</p></svg>
```

## `For` on `browser-inline`

On `browser-inline`, a `For` over a `List` compiles, keyed by a key function, by position
(`keyed={False}`) or, over simple items, by reference. After each write of a value that the `For` reads, its rows are
made to agree with the list by key: a row keeps its node while its key stays. The `set` of every
row runs again. A row's `Debug.log` thus logs one time for each row.

- The row function is a lambda, or a function of the module, whose body is one element, or an `if` or a `case` whose arms are each one element or `<></>`. An `if` or a `case` in it is chosen at each `set`. A `fallback` shows while the list is empty, in a row too.
- Elements, text, holes, branches, a `Show` or another `For` can stand after a `For`, and in a row text can stand after a `For` or a branch.
- A row's event can send the row's key: `onClick={Remove row.id}`.

These are still compiler limitations: a `For`
beside other children of a control whose value changes; a
component or a `Show` in a row; a `For` in another module's markup; a `For` in a prerendered page;
a `For` over a `Dict`.

```beni platform=browser-inline
import Browser
import Html exposing (Html)
import Tea


type Msg
    = Remove Int


type alias Row =
    id : Int
    label : String


update : Msg, List Row → List Row
update msg rows =
    case msg of
        Remove id →
            List.filter rows λr → r.id ≠ id


view : List Row → Html Msg
view rows =
    <ul>
        <For each={rows} keyed={.id}>
            {λr → <li><span>{r.label}</span><button onClick={Remove r.id}>x</button></li>}
        </For>
    </ul>


main : Browser.Program
main = Tea.sandbox { init = λ⊤ → [ { id = 1, label = "one" } ], update = update, view = view }
```

Sources: `docs/design/language.md` §11, §11.9, §11.14; `docs/design/boundary.md` §9.4.7, §9.8.20, §9.9; `docs/design/frontend.md` §10.1; `docs/design/browser-inline.md` §5, §8.2, §8.3, §8.4, §9; `docs/design/backend.md` §15.3, §15.11; `platforms/html/Html.beni`.
