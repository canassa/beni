## 2026-12-11 10:05 CET — Measure beni's LLM token cost

**What I did**

- Issue #2940. Wrote `bench/tokens/count.mjs` and `subjects.json`: TodoMVC (beni, Elm, React,
  TypeScript-React, Vue, Angular, js_of_ocaml, Solid 1 and 2, Svelte 4 and 5, vanilla) and
  RealWorld (beni's Conduit, elm-spa-example, a React+Redux+TypeScript version, Angular), counted
  with o200k, cl100k and Llama 3. Third-party sources are fetched at pinned commits and never
  committed. Report: `docs/design/research/128-llm-token-cost.md`.
- The brief first asked for Rosetta Code tasks; the owner replaced them with front-end apps before
  any Rosetta result was taken, so none is in the pull request.
- An exact ASCII converter driven by `beni dump --stage=tokens`; every twin has the same AST, the
  same `check` and byte-identical `build` output. Opened #2943 (the owner's decision: `beni fmt
  --to-ascii`).
- TypeScript counted again with its types deleted, checked by TypeScript's own transpile. beni
  counted again with every top-level annotation deleted that `check` and `build` do not need.

**What I learned**

- beni costs 7 % fewer tokens than Elm on TodoMVC and 26 % fewer on RealWorld. Against
  TypeScript it goes both ways: 0.62× the TypeScript-React TodoMVC, 1.18× the React RealWorld.
  The framework and the architecture move the count more than the language does.
- The Unicode notation costs 0.7 % more tokens (o200k) to 2.6 % (cl100k, Llama 3) than ASCII.
  `⊤` is the dearest per use (+1.3–1.9 tokens over `()`); `→` costs 0.6 more than `->` with cl100k
  only, but there are 1 565 of them.
- 138 of Conduit's 150 top-level annotations are optional (8 % of the tokens). The ones that are
  not: a field of an unannotated record parameter in an interpolation or a markup hole, and
  `main`. Deleting an annotation can make a function more general, so it takes `eq` evidence
  instead of using `===` (`Feed.replaceArticle`).
- `beni dump --stage=tokens` ends with a `-- comments` section giving each comment's position,
  which makes exact comment stripping easy.
- Llama 3's tokenizer gives cl100k's count on any text without the characters it added tokens
  for, so the two columns differ only on beni's Unicode.
- The adversarial review found that Elm's TodoMVC renders the credits footer in code (the others
  leave it to the page), which had made beni look 12 % cheaper than Elm instead of 7 %; that the
  first "no types" TypeScript kept imports only types read; that an error is reported at the use,
  so putting annotations back by error location also brings back callers' (a pruning pass now
  removes them); and that a JavaScript comment stripper without regex literals eats `/^#\//`.
  Each is fixed, and the strippers are now checked against TypeScript's own transpile.
