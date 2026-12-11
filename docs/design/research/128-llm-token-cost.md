# 128. What beni costs in LLM tokens: TodoMVC and RealWorld against Elm, TypeScript and JavaScript

*2026-12-11. Issue #2940. The script is [`bench/tokens/`](../../../bench/tokens/README.md); every
number below is its output. A measurement, not a decision: nothing in the language changes.*

## 1. Summary

The owner designed beni to be cheap for a coding agent to write: Hindley–Milner inference means a
program needs few type annotations, and there is no `as X` or `any` for a model to force a wrong
program through. This report counts what the same front-end apps cost in tokens, with three public
tokenizers, and what beni's Unicode notation costs against its ASCII synonyms. All ratios below are
code only (comments and blank lines removed) and o200k unless a tokenizer is named; the other two
tokenizers move them by a few hundredths (§3).

- **Against Elm, the closest language, beni is cheaper on both apps:** 7 % fewer tokens on
  TodoMVC and 26 % fewer on RealWorld. beni's TodoMVC also does routing, which Elm's does not, and
  beni's Conduit is a port of the same Elm program.
- **Against TypeScript and JavaScript, the result depends on the app, and the framework moves the
  count more than the language does.** On TodoMVC beni is 0.62× the TypeScript-React version, 0.91×
  React in JavaScript and 0.94× Angular; Solid and Svelte are 0.67–0.73× beni. On RealWorld beni
  is 1.18× the React+Redux+TypeScript version and 1.20× the Angular one. Two apps do not support a
  general claim that beni is cheaper than TypeScript. They show that it is in the same range, and
  cheaper than Elm.
- **Type annotations.** TypeScript's type-only text (annotations, interfaces, type aliases,
  casts, type-only imports) is 12–16 % of the React and Solid versions' tokens (TodoMVC
  TypeScript-React 15 %, RealWorld React 15 %, Solid 12 %) and 6 % of Angular's TodoMVC. The
  repository's beni annotates every top-level declaration, as Elm style does. Deleting the
  top-level annotations that `beni check` and `beni build` do not need removes 16 of TodoMVC's 17
  and 138 of Conduit's 150, and saves 8 % of the tokens. Each of the 13 that stay fails check or
  build when deleted alone: `main` must be annotated, and an interpolation or a markup hole that
  shows a field of an unannotated record parameter must know its type
  (`ambiguous_interpolation`, `child_not_renderable`). The two figures measure different things
  (§4).
- **The Unicode notation costs 0.7 % more tokens than ASCII with o200k (GPT-4o and later) and
  2.6 % with cl100k and Llama 3**, over 7 762 lines of beni. Most symbols cost what their ASCII
  spelling costs. Where they stand, `⊤` costs 1.3–1.9 tokens more than `()`, `▷` one more than
  `|>`, `λ` 0.3 more than `\`, and `→` 0.6 more than `->` with cl100k and Llama 3 (nothing more
  with o200k). The Unicode text has fewer characters and slightly more tokens.
- **Claude's tokenizer is not measured**: `ANTHROPIC_API_KEY` was not set (§2.4).

## 2. Method

*The method below is for the owner's front-end scope, set on 2026-12-11. An earlier brief asked
for Rosetta Code tasks; the owner replaced them with front-end apps, because beni is mostly a
front-end language and Rosetta's tasks do not map to it. No Rosetta solution and no Rosetta result
is in this report.*

### 2.1 The apps and their versions

Two apps, each with a public specification that many implementations follow.

**TodoMVC** is the primary comparison: one small app, many versions, the same spec. The versions
are the ones in `bench/todomvc/apps/` (the TodoMVC that research 51 measured for size) and,
fetched at run time from their upstreams at pinned commits, Elm's (`evancz/elm-todomvc`,
BSD-3-Clause) and the TodoMVC project's React (JavaScript), TypeScript-React, Vue, Angular and
`js_of_ocaml` (OCaml) versions (`tastejs/todomvc`, MIT). They are the versions their projects
publish, not versions written for this report.

**RealWorld (Conduit)**, a Medium clone with authentication, feeds, articles, comments, profiles
and an editor, is the larger comparison: beni's `examples/conduit` against Elm's
`rtfeldman/elm-spa-example` (MIT), the React+Redux+TypeScript
`angelguzmaning/ts-redux-react-realworld-example-app` (MIT) and the Angular
`gothinkster/angular-realworld-example-app` (MIT). beni's Conduit is written "the way
elm-spa-example writes it in Elm" (its header), so the Elm pair is the closest one.

`bench/tokens/subjects.json` lists every file counted, each upstream commit and license, and what
each version implements. Counted is **the app's own source**: modules, components, templates
(Angular's `.html`, the markup of `.vue` and `.svelte` files), and a part of `index.html` only
where it is code the app needs: Elm's inline storage-port scripts (both apps) and the vanilla
app's static markup. TodoMVC's credits footer ("Double-click to edit a todo", the authors) is left
out of the Elm and js_of_ocaml versions, the only two that render it in code; the others leave it
to their page shell or drop it. Tests, build configuration, package manifests, CSS (a single-file component's `<style>`
too), vendored libraries and page shells are left out. Every version has the equivalent of those,
and none of them is the language. The fetched sources are never committed; only the counts are.

The feature differences, read from the sources:

| app | version | not in it |
|---|---|---|
| TodoMVC | beni, TypeScript-React, js_of_ocaml, Solid 1 and 2, Svelte 4 and 5, vanilla | — (the whole spec) |
| TodoMVC | Elm | routing: the filter is a button state, not the address |
| TodoMVC | React, Vue, Angular | persistence (`localStorage`) |
| RealWorld | React+Redux+TypeScript | Markdown: the article body is shown as plain text |
| RealWorld | beni, Elm, Angular | — (each implements the RealWorld front-end spec; they were not run side by side here) |

The RealWorld versions differ in what they do with the API's JSON. beni declares a `schema` per
response and the compiler writes its parser. Elm writes decoders by hand. The React version writes
`decoders` (a library) next to its TypeScript types. Angular trusts the response and only declares
interfaces, so its decoding costs no tokens and checks nothing at run time. beni's Conduit also
holds its default avatar as an inline SVG data URI (`Author.beni`, 246 tokens, 1.3 % of beni's
count) where the others link to an image. The RealWorld numbers are indicative for these reasons;
TodoMVC is the controlled comparison.

### 2.2 beni's ASCII spelling

beni accepts an ASCII synonym for every Unicode token (`language.md` §12.7–§12.10): `->`, `<-`,
`/=`, `<=`, `>=`, `|>`, `<|`, `...`, `*` in a type, `\`, `()` and `Never`. beni has
`fmt --to-unicode` but no converter the other way, so `count.mjs` has a small exact one. It reads
`beni dump --stage=tokens` (line, column in code points, tag), rewrites only the tokens whose tag is
one of the twelve, and checks that the source holds that symbol at that position, so nothing inside
a string, a comment or markup text moves. Each ASCII twin is then shown equal to its Unicode file:
the same `beni dump --stage=ast` for every file (37 files: the two apps and `bench/corpus`), the
same `beni check` output for each app, and `beni build` writes the same bytes from either spelling
(TodoMVC: 23 files; Conduit: 53). A `beni fmt --to-ascii` is not added here: issue #2943.

### 2.3 Code only, and as written

Comments vary more between projects than code does. elm-spa-example is a teaching example with
long explanatory comments, and vanilla-es6 has JSDoc on every function. So the primary count is
**code only**: comments removed by a small lexer per syntax (beni's at the positions the token dump
gives; Elm's `--` and nested `{- -}`; JavaScript's and TypeScript's `//` and `/* */`; HTML's
`<!-- -->`; OCaml's nested `(* *)`; each outside string literals), then trailing whitespace and
blank lines. For every JavaScript and TypeScript file the script checks the result: TypeScript's
own transpile, with comments removed, gives the same code from the stripped text as from the
original, and the stripped text transpiles the same with comments kept, so none is left. A
failure stops the run; it cannot miscount silently. Comments inside Vue and Svelte markup and
Elm and OCaml files are not checked this way. Indentation stays: it is syntax in beni and Elm, and a model writes it. The
as-written count is reported too. The exact texts counted are written to `<cache>/counted/`.

### 2.4 Tokenizers

Counted locally: OpenAI's **o200k_base** (GPT-4o and later) and **cl100k_base** (GPT-4 and
GPT-3.5) through `js-tiktoken` 1.0.21, and **Llama 3**'s tokenizer (`Xenova/llama-3-tokenizer`'s
`tokenizer.json`, sha256 `c05a3c21…702d78`) through `@huggingface/transformers` 3.8.1. No special
token is added (no beginning-of-text token for Llama 3), and a special token's spelling inside a
source counts as plain text. Files are read as UTF-8 with LF line ends and no byte-order mark; no
Unicode normalisation is applied. Llama 3's vocabulary extends cl100k's, so the two give the same
count for text that has none of the characters Llama 3 added tokens for. They differ on beni's
Unicode symbols, which is where it shows.

Claude's tokenizer is not public. `count.mjs` asks Anthropic's `count_tokens` endpoint when
`ANTHROPIC_API_KEY` is set (it sends only these public sources, and subtracts the message
envelope). It was not set for this run, so there is no Claude column.

### 2.5 Type annotations

**TypeScript.** Each TypeScript version is counted a second time with every type-only construct
deleted from its source text: annotations, interfaces, type aliases, type arguments and
parameters, `as`, `satisfies` and `<T>` casts (and the parentheses a cast needed), `!`, `declare`,
imports of names that only types read (and the `React` import kept wherever JSX reads it),
`implements`, member access modifiers, and `.d.ts` files; a space a deletion leaves before `)`
`,` `;` or `]` goes too. The check: TypeScript's transpile of the original, which drops the
imports only types read, equals the transpile of the stripped text with every import kept
(comments and whitespace aside), so an import kept or dropped wrongly shows; and the stripped text
parses as JavaScript. Angular's RealWorld
version is not measured this way. Its constructors take parameter properties (`private readonly
http: HttpClient`) whose type is Angular's injection token and whose modifier declares a field, so
its types cannot be deleted without rewriting its code.

**beni.** The repository's beni annotates every top-level declaration. The script deletes every
top-level annotation (a `[pub] name : T` at column 1, up to the definition; a `pub` moves to the
definition), runs `beni check` and then `beni build`, and puts back each annotation whose
declaration an error is reported in, round by round, until both pass. An error is reported where a
value is used, so a caller's annotation can come back with the one it needed; a last pass deletes
each kept annotation alone again and leaves it out if both still pass. That is the fewest
annotations this procedure finds, not a proven minimum. Annotations inside blocks stay. The result
is not byte-identical to the original: where an unannotated function is inferred more general, it
takes an `eq` evidence argument instead of comparing with `===` (one function in each app:
Conduit's `Feed.replaceArticle` and TodoMVC's `isEditing`). Every other emitted module is
identical once generated names are renumbered.

### 2.6 What is compared

Ratios are tokens over beni's (Unicode, as the repository writes it) and, across the two apps,
over React+TypeScript's, with the geometric mean of the two apps. The run takes about 15 seconds
after the first, which also downloads about 1 MB of sources.

## 3. Results

Measured with beni at commit `c965b2a08a`. Tools: node v24.19.0; js-tiktoken 1.0.21; @huggingface/transformers 3.8.1; typescript 5.9.3; llama3 tokenizer.json sha256 c05a3c2174e9edd5be19dc5a0748c42a9037bec2811ce062728bfd71f8702d78; claude not measured: ANTHROPIC_API_KEY is not set.

### TodoMVC

Code only (comments and blank lines removed). Ratio = tokens / beni's (Unicode).

| subject | files | lines | chars | o200k | ×beni | cl100k | ×beni | llama3 | ×beni | chars/token (o200k) |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
| beni | 1 | 269 | 8940 | 1874 | 1.00 | 1883 | 1.00 | 1882 | 1.00 | 4.77 |
| beni-ascii | 1 | 269 | 9014 | 1849 | 0.99 | 1831 | 0.97 | 1831 | 0.97 | 4.88 |
| beni (fewest annotations) | 1 | 253 | 8429 | 1728 | 0.92 | 1741 | 0.92 | 1740 | 0.92 | 4.88 |
| elm | 2 | 322 | 9471 | 2006 | 1.07 | 1991 | 1.06 | 1991 | 1.06 | 4.72 |
| react | 9 | 239 | 9379 | 2062 | 1.10 | 1986 | 1.05 | 1986 | 1.06 | 4.55 |
| typescript-react | 7 | 430 | 11989 | 3007 | 1.60 | 2893 | 1.54 | 2893 | 1.54 | 3.99 |
| typescript-react (no types) | 7 | 386 | 10292 | 2562 | 1.37 | 2458 | 1.31 | 2458 | 1.31 | 4.02 |
| vue | 8 | 216 | 6741 | 1640 | 0.88 | 1635 | 0.87 | 1635 | 0.87 | 4.11 |
| angular | 14 | 262 | 8139 | 1988 | 1.06 | 1939 | 1.03 | 1939 | 1.03 | 4.09 |
| angular (no types) | 14 | 255 | 7533 | 1860 | 0.99 | 1815 | 0.96 | 1815 | 0.96 | 4.05 |
| js_of_ocaml | 1 | 381 | 11687 | 3056 | 1.63 | 3038 | 1.61 | 3038 | 1.61 | 3.82 |
| solid1 | 1 | 141 | 5665 | 1374 | 0.73 | 1336 | 0.71 | 1336 | 0.71 | 4.12 |
| solid1 (no types) | 1 | 122 | 5033 | 1208 | 0.64 | 1174 | 0.62 | 1174 | 0.62 | 4.17 |
| solid2 | 1 | 163 | 5656 | 1325 | 0.71 | 1293 | 0.69 | 1293 | 0.69 | 4.27 |
| svelte5 | 6 | 161 | 5324 | 1257 | 0.67 | 1240 | 0.66 | 1240 | 0.66 | 4.24 |
| svelte4 | 6 | 165 | 5511 | 1292 | 0.69 | 1277 | 0.68 | 1277 | 0.68 | 4.27 |
| vanilla-es6 | 8 | 375 | 10137 | 2774 | 1.48 | 2709 | 1.44 | 2709 | 1.44 | 3.65 |

As written (comments included):

| subject | lines | chars | o200k | ×beni | cl100k | ×beni | llama3 | ×beni |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| beni | 371 | 11250 | 2394 | 1.00 | 2402 | 1.00 | 2401 | 1.00 |
| beni-ascii | 371 | 11324 | 2371 | 0.99 | 2352 | 0.98 | 2352 | 0.98 |
| beni (fewest annotations) | 355 | 10739 | 2248 | 0.94 | 2260 | 0.94 | 2259 | 0.94 |
| elm | 427 | 10481 | 2248 | 0.94 | 2228 | 0.93 | 2228 | 0.93 |
| react | 321 | 11458 | 2536 | 1.06 | 2463 | 1.03 | 2463 | 1.03 |
| typescript-react | 573 | 14233 | 3486 | 1.46 | 3386 | 1.41 | 3386 | 1.41 |
| typescript-react (no types) | 522 | 12529 | 3042 | 1.27 | 2952 | 1.23 | 2952 | 1.23 |
| vue | 255 | 6779 | 1640 | 0.69 | 1636 | 0.68 | 1636 | 0.68 |
| angular | 321 | 8643 | 2085 | 0.87 | 2039 | 0.85 | 2039 | 0.85 |
| angular (no types) | 318 | 8041 | 1958 | 0.82 | 1915 | 0.80 | 1915 | 0.80 |
| js_of_ocaml | 455 | 12521 | 3222 | 1.35 | 3204 | 1.33 | 3204 | 1.33 |
| solid1 | 160 | 5920 | 1441 | 0.60 | 1405 | 0.58 | 1405 | 0.59 |
| solid1 (no types) | 145 | 5292 | 1276 | 0.53 | 1244 | 0.52 | 1244 | 0.52 |
| solid2 | 187 | 6555 | 1564 | 0.65 | 1536 | 0.64 | 1536 | 0.64 |
| svelte5 | 202 | 5577 | 1306 | 0.55 | 1289 | 0.54 | 1289 | 0.54 |
| svelte4 | 211 | 5778 | 1344 | 0.56 | 1328 | 0.55 | 1328 | 0.55 |
| vanilla-es6 | 739 | 17100 | 4592 | 1.92 | 4521 | 1.88 | 4521 | 1.88 |

### RealWorld (Conduit)

Code only (comments and blank lines removed). Ratio = tokens / beni's (Unicode).

| subject | files | lines | chars | o200k | ×beni | cl100k | ×beni | llama3 | ×beni | chars/token (o200k) |
|---|--:|--:|--:|--:|--:|--:|--:|--:|--:|--:|
| beni | 17 | 2624 | 95125 | 19376 | 1.00 | 19742 | 1.00 | 19715 | 1.00 | 4.91 |
| beni-ascii | 17 | 2624 | 95799 | 19212 | 0.99 | 19186 | 0.97 | 19186 | 0.97 | 4.99 |
| beni (fewest annotations) | 17 | 2475 | 89230 | 17831 | 0.92 | 18177 | 0.92 | 18150 | 0.92 | 5.00 |
| elm | 34 | 3744 | 128689 | 26258 | 1.36 | 26117 | 1.32 | 26117 | 1.32 | 4.90 |
| react-redux-ts | 43 | 2176 | 69608 | 16354 | 0.84 | 15868 | 0.80 | 15868 | 0.80 | 4.26 |
| react-redux-ts (no types) | 43 | 1908 | 58847 | 13824 | 0.71 | 13379 | 0.68 | 13379 | 0.68 | 4.26 |
| angular | 51 | 2052 | 72163 | 16131 | 0.83 | 15739 | 0.80 | 15739 | 0.80 | 4.47 |

As written (comments included):

| subject | lines | chars | o200k | ×beni | cl100k | ×beni | llama3 | ×beni |
|---|--:|--:|--:|--:|--:|--:|--:|--:|
| beni | 3577 | 108180 | 22252 | 1.00 | 22617 | 1.00 | 22590 | 1.00 |
| beni-ascii | 3577 | 108854 | 22089 | 0.99 | 22063 | 0.98 | 22063 | 0.98 |
| beni (fewest annotations) | 3428 | 102285 | 20707 | 0.93 | 21052 | 0.93 | 21025 | 0.93 |
| elm | 5852 | 150159 | 30819 | 1.38 | 30725 | 1.36 | 30725 | 1.36 |
| react-redux-ts | 2465 | 69948 | 16370 | 0.74 | 15884 | 0.70 | 15884 | 0.70 |
| react-redux-ts (no types) | 2254 | 59244 | 13854 | 0.62 | 13408 | 0.59 | 13408 | 0.59 |
| angular | 2467 | 78144 | 17537 | 0.79 | 17134 | 0.76 | 17134 | 0.76 |

Not measured: angular (no types): src/app/core/auth/auth.component.ts: a constructor parameter property (its type is also an injection token, and the property is code).

### Both apps

Code only. Each cell: TodoMVC ratio, RealWorld ratio, geometric mean.

| family | o200k ÷ react+ts | o200k ÷ beni | cl100k ÷ react+ts | cl100k ÷ beni | llama3 ÷ react+ts | llama3 ÷ beni |
|---|--:|--:|--:|--:|--:|--:|
| beni | 0.62, 1.18; **0.86** | 1.00, 1.00; **1.00** | 0.65, 1.24; **0.90** | 1.00, 1.00; **1.00** | 0.65, 1.24; **0.90** | 1.00, 1.00; **1.00** |
| beni-ascii | 0.61, 1.17; **0.85** | 0.99, 0.99; **0.99** | 0.63, 1.21; **0.87** | 0.97, 0.97; **0.97** | 0.63, 1.21; **0.87** | 0.97, 0.97; **0.97** |
| beni (fewest annotations) | 0.57, 1.09; **0.79** | 0.92, 0.92; **0.92** | 0.60, 1.15; **0.83** | 0.92, 0.92; **0.92** | 0.60, 1.14; **0.83** | 0.92, 0.92; **0.92** |
| elm | 0.67, 1.61; **1.03** | 1.07, 1.36; **1.20** | 0.69, 1.65; **1.06** | 1.06, 1.32; **1.18** | 0.69, 1.65; **1.06** | 1.06, 1.32; **1.18** |
| react+ts | 1.00, 1.00; **1.00** | 1.60, 0.84; **1.16** | 1.00, 1.00; **1.00** | 1.54, 0.80; **1.11** | 1.00, 1.00; **1.00** | 1.54, 0.80; **1.11** |
| react+ts (no types) | 0.85, 0.85; **0.85** | 1.37, 0.71; **0.99** | 0.85, 0.84; **0.85** | 1.31, 0.68; **0.94** | 0.85, 0.84; **0.85** | 1.31, 0.68; **0.94** |
| angular | 0.66, 0.99; **0.81** | 1.06, 0.83; **0.94** | 0.67, 0.99; **0.82** | 1.03, 0.80; **0.91** | 0.67, 0.99; **0.82** | 1.03, 0.80; **0.91** |

### Per symbol

Symbol corpus: 37 beni files, 7762 lines. Whole corpus, Unicode → ASCII: o200k 46153 → 45827 (-0.7%); cl100k 46866 → 45629 (-2.6%); llama3 46836 → 45627 (-2.6%).

Tokens per spelling, Unicode/ASCII: alone after one space (as the formatter writes it), and in a short context; then in place: the tokens the symbol corpus saves per occurrence by writing the Unicode spelling (negative: Unicode costs more).

| Unicode | ASCII | occurrences | o200k alone | o200k context | o200k in place | cl100k alone | cl100k context | cl100k in place | llama3 alone | llama3 context | llama3 in place |
|---|---|--:|:-:|:-:|--:|:-:|:-:|--:|:-:|:-:|--:|
| `→` | `->` | 1565 | 1/1 | 3/3 | 0.00 | 1/1 | 3/3 | -0.59 | 1/1 | 3/3 | -0.59 |
| `←` | `<-` | 0 | 1/1 | 4/4 | — | 1/1 | 4/4 | — | 1/1 | 4/4 | — |
| `≠` | `/=` | 8 | 2/1 | 4/3 | -1.00 | 1/1 | 3/3 | 0.00 | 1/1 | 3/3 | 0.00 |
| `≤` | `<=` | 0 | 1/1 | 3/3 | — | 1/1 | 3/3 | — | 1/1 | 3/3 | — |
| `≥` | `>=` | 0 | 1/1 | 3/3 | — | 1/1 | 3/3 | — | 1/1 | 3/3 | — |
| `▷` | `\|>` | 122 | 2/1 | 4/3 | -1.00 | 2/1 | 4/3 | -1.00 | 2/1 | 4/3 | -1.00 |
| `◁` | `<\|` | 0 | 2/2 | 4/4 | — | 2/1 | 4/3 | — | 2/1 | 4/3 | — |
| `…` | `...` | 121 | 1/1 | 6/6 | 0.00 | 1/1 | 6/6 | 0.00 | 1/1 | 6/6 | 0.00 |
| `×` | `*` | 74 | 1/1 | 3/3 | 0.00 | 1/1 | 3/3 | 0.00 | 1/1 | 3/3 | 0.00 |
| `λ` | `\` | 231 | 1/1 | 6/5 | -0.28 | 1/1 | 6/5 | -0.31 | 1/1 | 6/5 | -0.31 |
| `⊤` | `()` | 68 | 3/1 | 4/2 | -1.94 | 2/1 | 3/2 | -1.75 | 2/1 | 3/2 | -1.34 |
| `⊥` | `Never` | 0 | 3/1 | 4/3 | — | 2/1 | 5/3 | — | 2/1 | 4/3 | — |

## 4. Reading the numbers

**Language against framework.** TodoMVC's spread is mostly frameworks: the same language,
JavaScript, costs 0.67× beni in Svelte 5 and 1.48× in vanilla-es6, and TypeScript costs 0.73× in
Solid 1 and 1.60× in the TypeScript-React version, whose class components and `director` router
date from 2016. A comparison of beni with "TypeScript" is a comparison with one program written in
it. beni's TodoMVC is written with `Tea`, whose `update` and `Msg` are code that a Solid or Svelte
app does not have: their state writes are in the event handlers.

**Why RealWorld turns the other way.** beni's Conduit is the elm-spa-example architecture: a page
type, a message type and an `update` and a `view` per page, as in Elm. It is 26 % below Elm's
version, and the same structure is what puts it above the React and Angular ones, which keep page
state in Redux slices or component fields. The Angular version also skips response validation
(§2.1). These are architecture choices, and this report does not measure a beni Conduit written
another way.

**Annotations.** The two figures are not the same measurement. TypeScript's 12–16 % is all of
its type-only text, and what is left is untyped JavaScript. beni's 8 % is the top-level annotations
that can go while the program is still fully type-checked; its `type`, `type alias` and `schema`
declarations stay, and so do the 13 annotations the checker needs. A developer, or an agent, can
leave those annotations out and pay 8 % less. What the annotations buy an agent (an error at the
right declaration instead of at a use) is not measured here.

**The Unicode notation.** The risk the issue names is real and small. Byte-pair tokenizers trained
on code have learned `->`, `|>` and `()`, and they split some of beni's symbols into two or three
byte-level tokens. Over the symbol corpus that costs 0.7 % with o200k and 2.6 % with cl100k and
Llama 3. With cl100k, three quarters of the cost is `→`, 0.59 tokens per arrow over 1 565 arrows;
with o200k, `→` costs nothing and the cost is `⊤`, `▷` and `λ`. Per occurrence, `⊤` costs the most. The ASCII spellings are accepted everywhere (`language.md` §12.7), so an
agent that writes ASCII pays the lower count, and `beni fmt --to-unicode` converts the result.

## 5. Limits

- **Two apps are not codebases.** TodoMVC is 300 lines, Conduit 2 600; a geometric mean over two
  apps is a summary, not a statistic.
- **Idiom and architecture move the counts** more than the language does (§4); each version is
  its project's own, not one written for this comparison.
- **Framework code is not language.** Solid, Svelte, Vue and Angular templates and runtimes do
  work that beni's `Tea` makes the program write.
- **Feature differences** remain (§2.1): TodoMVC's Elm, React, Vue and Angular versions each lack
  one feature, and the RealWorld versions were not run side by side.
- **Tokenizer versions**: the counts are for the three tokenizers named in §2.4, and Claude's is
  not measured. Another model's tokenizer can price the Unicode symbols differently.
- **A session is not a file.** What an agent spends to write and fix a program (reasoning,
  retries, error loops) is not measured. Wu, Anderson and Guha's *The Best Programming Language
  for Tokenmaxxing* (arXiv 2607.22807) finds that this, not the size of the final code, is where
  the cost of a language goes.

## 6. Prior work

- Martin Alderson, *Which programming languages are most token-efficient?* (2026-01-08): Rosetta
  Code tasks with solutions in 19 languages, the GPT-4 tokenizer. Dynamic languages were the most
  efficient, and Haskell and F# barely less, which the post puts down to their type inference.
  TypeScript was left out for want of solutions. It also notes that APL's symbols split into
  several tokens each, the risk §1 measures for beni.
- HackerNoon, *We measured the LLM token cost of 5 languages: TypeScript costs 31 % more than
  JavaScript*, and *… of 5 frontend frameworks: Angular costs 38 % more than Svelte*. Here, the
  typed React versions cost 1.17–1.18× their own text with the types deleted (§2.5), on different
  programs and with a different method: the same program with and without its types.

## 7. Follow-ups

- Issue #2943: whether `beni fmt` gets `--to-ascii` (the owner's decision).
