# SVG and MathML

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

`beni build` refuses an HTML element inside a drawing with `markup_restructured`:

```text
label s = <svg><p>{s}</p></svg>
```

Sources: `docs/design/boundary.md` §9.9; `docs/design/browser-inline.md` §8.2 (*SVG and MathML*); `docs/design/language.md` §11.14; `platforms/html/Html.beni`.
