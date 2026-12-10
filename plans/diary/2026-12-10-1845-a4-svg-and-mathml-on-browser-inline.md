## 2026-12-10 18:45 CET — A4: SVG and MathML on browser-inline

**What I did**

- Specified SVG and MathML for the `inline` lowering (`browser-inline.md` §8.2, amended
  2026-12-10, *SVG and MathML*; `boundary.md` §9.9 (f) and (g); §5 and §10.5 notes), then built
  it (#2789, slice A4 of `plans/966-port.md`).
- The parser table (`platforms/html/zig/parser_table.zig`) learned MathML's foreign content:
  `Scope.math`, `misplacedIn` with three namespaces, `Scope.root`. `misplaced`, which `dom` and
  `ssr` call, keeps its rules.
- `inline.zig`: every element is checked with `misplacedIn` where it stands; a unit whose top is
  a foreign element other than `<svg>`/`<math>` is written inside that root and taken out with
  `foreignTemplate`/`foreignClone` (Solid's flag 2); a prefixed attribute of a foreign element
  that changes is `setAttributeNS`; a changing `Bool` attribute on one stays class 1.
- Pages: `tea/SvgRows` moved (form only). `tea/TemplateShapes` stays blocked on A5 (a branch arm
  that is a fragment of several nodes) and `dom/SvgDrawing` on A3 (a component). New fixtures:
  `browser/inline/SvgShapes`, `MathMarkup` (own vocabulary, with `.chrome-expected`),
  `browser/prerender/SvgTakeover`, `emit/release/inline/SvgTemplates`,
  `build/bad/inline/SvgMisplaced`, `SvgViewTop`, `SvgBoolAttribute`. `StringClassSvg` withdrawn.
- `skills/beni/references/markup.md` has an *SVG and MathML* section.

**What I learned**

- happy-dom's parser makes no MathML element in `template.innerHTML`; the driver parses the
  page's own string with parse5, so a page's in-place MathML is right in the gates and its
  templates are not. Chrome (`zig build test-browser`) shows the MathML rows; the page keeps a
  `.chrome-expected`.
- The driver's parse5 builder sets every attribute with `setAttribute`, so a constant
  `xlink:href` in a page's string has no namespace under happy-dom. Nothing compares a constant
  with a binding, so no page shows it; a real parser namespaces it.
- Which namespace a template's top is in depends on where the unit stands, not only on its
  declaration: a `For` row of `<a>` inside a `<g>` is SVG's, and only a wrapped template makes it
  so. A markup value keeps its declaration's namespace, as `boundary.md` §9.9 (d) says.
- Bike Wars no longer stops at SVG; it stops at a value in another module's markup, a markup
  `let` returned by a local function, and an `update` of another module.
