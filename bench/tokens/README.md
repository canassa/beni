# bench/tokens — what the same app costs in LLM tokens

`count.mjs` counts the tokens of the same front-end apps written in beni (in its Unicode
spelling and in its ASCII spelling), Elm, TypeScript and JavaScript frameworks and OCaml, with
three public tokenizers. The method and the results are
[`docs/design/research/128-llm-token-cost.md`](../../docs/design/research/128-llm-token-cost.md).
This directory is in no gate and is no dependency of `zorg build`.

## What is here

| File | What |
|---|---|
| `subjects.json` | every app version counted: the files, the pinned upstream commit and license of each fetched one, what it implements |
| `count.mjs` | fetches, converts, checks and counts; prints the report's tables |

The third-party sources are fetched at run time from `raw.githubusercontent.com` at the
commits in `subjects.json` and are never committed. The beni subjects are this repository's
TodoMVC (`tests/corpus/browser/tea/TodoMVC.beni`) and Conduit (`examples/conduit`).

## Running it

The tokenizers are installed into a directory of your choice, not into the repository:

```sh
d=~/.cache/beni-tokens
mkdir -p $d/models/llama3 && cd $d && npm init -y >/dev/null
npm install js-tiktoken@1 @huggingface/transformers@3 typescript@5
for f in tokenizer.json tokenizer_config.json; do
  curl -sL -o models/llama3/$f https://huggingface.co/Xenova/llama-3-tokenizer/resolve/main/$f
done
cd -   # back to the repository
zorg build
node bench/tokens/count.mjs --deps=$d --cache=$d/cache [--json=<file>]
```

`--beni=<path>` names another compiler (default `zig-out/bin/beni`). The run takes about
15 seconds after the first, which also downloads about 1 MB of sources (a few seconds more).
Set `ANTHROPIC_API_KEY` to add Claude's count (the `count_tokens` endpoint; only these public
sources are sent); without it Claude is not measured.

Everything counted is written to `<cache>/counted/`, the ASCII twins and the
fewer-annotations variants to `<cache>/twins/`, so each number can be checked by hand.

## What the script checks before it counts

- Each ASCII twin has the same `beni dump --stage=ast` as its Unicode file, the same
  `beni check` result, and `beni build` writes the same bytes from either.
- Each TypeScript-without-types text transpiles, through TypeScript, to the same JavaScript
  as the original (comments and whitespace aside), and parses as JavaScript.
- The code-only text of each JavaScript and TypeScript file transpiles, through TypeScript, to
  the same code as the original with comments removed, and has no comment left.
- The beni-with-fewer-annotations variant passes `beni check` and `beni build`; the script
  reports which emitted modules differ.

A failed check stops the run.
