#!/usr/bin/env node
// LLM token cost of the same front-end apps in beni (Unicode and ASCII
// spellings) and in other languages and frameworks, per tokenizer.
// docs/design/research/128-llm-token-cost.md is the method and the results.
//
//   node bench/tokens/count.mjs --deps=<dir> --cache=<dir> [--beni=<path>] [--json=<file>]
//
// --deps   a directory holding node_modules/{js-tiktoken,@huggingface/transformers,typescript}
//          and models/llama3/tokenizer.json (README.md says how to make it). Nothing
//          here is a dependency of `zorg build` or the gates.
// --cache  where the upstream sources are fetched to, and the ASCII twins written.
//          Fetched third-party code stays there; it is never committed.
// --beni   the compiler (default zig-out/bin/beni), for the token dump that the
//          ASCII converter reads and for the twin checks.
//
// Prints Markdown tables on standard output. Claude's count is taken only when
// ANTHROPIC_API_KEY is set; it sends only these public sources.

import { execFileSync, spawnSync } from "node:child_process";
import { createHash } from "node:crypto";
import { cpSync, existsSync, mkdirSync, readdirSync, readFileSync, statSync, writeFileSync } from "node:fs";
import { createRequire } from "node:module";
import { dirname, join, relative } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";

const here = dirname(fileURLToPath(import.meta.url));
const repo = join(here, "../..");
const arg = (name, dflt) => {
  const a = process.argv.find((x) => x.startsWith(`--${name}=`));
  return a ? a.slice(name.length + 3) : dflt;
};
const deps = arg("deps");
const cache = arg("cache");
if (!deps || !cache) {
  console.error("usage: count.mjs --deps=<dir> --cache=<dir> [--beni=<path>] [--json=<file>]");
  process.exit(2);
}
const beni = arg("beni", join(repo, "zig-out/bin/beni"));
const jsonOut = arg("json");
const req = createRequire(join(deps, "package.json"));
const started = Date.now();

// ---------------------------------------------------------------- tokenizers

const { getEncoding } = req("js-tiktoken");
const ts = req("typescript");
const transformersModule = await import(pathToFileURL(req.resolve("@huggingface/transformers")).href);
const transformers = transformersModule.env ? transformersModule : transformersModule.default;
transformers.env.allowRemoteModels = false;
transformers.env.localModelPath = join(deps, "models") + "/";
const llama = await transformers.AutoTokenizer.from_pretrained("llama3");
const o200k = getEncoding("o200k_base");
const cl100k = getEncoding("cl100k_base");
const version = (p) => JSON.parse(readFileSync(join(deps, "node_modules", p, "package.json"), "utf8")).version;
const sha = (s) => createHash("sha256").update(s).digest("hex");

// Every tokenizer counts plain text: no special tokens are added (no BOS for
// Llama 3), and a special token's spelling inside a source is ordinary text
// (js-tiktoken's disallowedSpecial = [] instead of its default "all", which throws).
const tokenizers = [
  { name: "o200k", count: (s) => o200k.encode(s, [], []).length },
  { name: "cl100k", count: (s) => cl100k.encode(s, [], []).length },
  { name: "llama3", count: (s) => llama.encode(s, { add_special_tokens: false }).length },
];
const claudeKey = process.env.ANTHROPIC_API_KEY;
// A current model (checked 2026-12-11): Claude's tokenizer changed with Opus 4.7, and every later model uses the new one.
const claudeModel = process.env.CLAUDE_TOKENS_MODEL ?? "claude-opus-5-5";
if (claudeKey) {
  // count_tokens prices a whole message, so a fixed envelope is subtracted: the
  // count of the same request with an empty-ish text ("x"), plus that text's one token.
  const raw = async (text, tries = 0) => {
    const r = await fetch("https://api.anthropic.com/v1/messages/count_tokens", {
      method: "POST",
      headers: { "x-api-key": claudeKey, "anthropic-version": "2023-06-01", "content-type": "application/json" },
      body: JSON.stringify({ model: claudeModel, messages: [{ role: "user", content: text }] }),
    });
    if (r.status === 429 && tries < 6) {
      // Rate limited: wait as long as the API asks, then try again.
      await new Promise((ok) => setTimeout(ok, 1000 * Number(r.headers.get("retry-after") ?? 2 ** tries)));
      return raw(text, tries + 1);
    }
    if (!r.ok) throw new Error(`count_tokens: HTTP ${r.status}`);
    return (await r.json()).input_tokens;
  };
  const envelope = (await raw("x")) - 1;
  tokenizers.push({ name: "claude", async: true, count: async (s) => (await raw(s)) - envelope });
}
const toolVersions = {
  node: process.version,
  "js-tiktoken": version("js-tiktoken"),
  "@huggingface/transformers": version("@huggingface/transformers"),
  typescript: version("typescript"),
  "llama3 tokenizer.json sha256": sha(readFileSync(join(deps, "models/llama3/tokenizer.json"))),
  claude: claudeKey ? `count_tokens, ${claudeModel}` : "not measured: ANTHROPIC_API_KEY is not set",
};

async function counts(text) {
  const out = {};
  for (const t of tokenizers) out[t.name] = await t.count(text);
  return out;
}

// ------------------------------------------------------------------- sources

async function fetchUpstream(u, path) {
  const dest = join(cache, "upstream", u.repo, u.commit, path);
  if (!existsSync(dest)) {
    const url = `https://raw.githubusercontent.com/${u.repo}/${u.commit}/${path}`;
    const r = await fetch(url);
    if (!r.ok) throw new Error(`${url}: HTTP ${r.status}`);
    mkdirSync(dirname(dest), { recursive: true });
    writeFileSync(dest, Buffer.from(await r.arrayBuffer()));
  }
  return readFileSync(dest, "utf8");
}

const langOf = (path, dflt) => {
  if (path.endsWith(".beni")) return "beni";
  if (path.endsWith(".elm")) return "elm";
  if (/\.(ts|tsx)$/.test(path)) return "ts";
  if (/\.(js|jsx|mjs)$/.test(path)) return "js";
  if (path.endsWith(".vue") || path.endsWith(".svelte")) return "sfc";
  if (path.endsWith(".html")) return "html";
  if (path.endsWith(".ml")) return "ocaml";
  return dflt;
};

// One file's text: LF line ends, no byte-order mark, the `extract` part only.
async function loadFile(subject, f) {
  const spec = typeof f === "string" ? { path: f } : f;
  let text = subject.upstream ? await fetchUpstream(subject.upstream, spec.path) : readFileSync(join(repo, spec.path), "utf8");
  text = text.replace(/^\uFEFF/, "").replace(/\r\n?/g, "\n");
  if (spec.extract) {
    const m = new RegExp(spec.extract).exec(text);
    if (!m) throw new Error(`${spec.path}: extract matched nothing`);
    text = m[0] + "\n";
  }
  for (const o of spec.omit ?? []) {
    const re = new RegExp(o, "g");
    if (!re.test(text)) throw new Error(`${spec.path}: omit matched nothing: ${o}`);
    text = text.replace(re, "");
  }
  const file = { path: spec.path, kind: spec.as ?? langOf(spec.path), text };
  if (file.kind === "beni") file.tokens = beniTokens(join(repo, spec.path));
  return file;
}

// ----------------------------------------------------- comments, blank lines
//
// The code-only text of a file: comments removed by a small lexer per syntax
// that skips string, character and template literals, then trailing
// whitespace and blank lines removed. Indentation stays: it is syntax in beni
// and Elm, and a model writes it.

function stripC(src) {
  // JavaScript and TypeScript: // and /* */ outside '…', "…", `…` and a
  // regular expression literal. `checkStripped` checks the result.
  let out = "";
  let i = 0;
  while (i < src.length) {
    const c = src[i];
    const d = src[i + 1];
    if (c === "/" && d !== "/" && d !== "*" && /(^|[(,=:[!&|?{};]|\breturn)$/.test(out.trimEnd().slice(-6))) {
      // A `/` where an operand starts opens a regular expression.
      let j = i + 1;
      let cls = false;
      while (j < src.length && src[j] !== "\n" && (cls || src[j] !== "/")) {
        if (src[j] === "\\") j++;
        else if (src[j] === "[") cls = true;
        else if (src[j] === "]") cls = false;
        j++;
      }
      out += src.slice(i, j + 1);
      i = j + 1;
    } else if (c === "/" && d === "/") {
      while (i < src.length && src[i] !== "\n") i++;
    } else if (c === "/" && d === "*") {
      const end = src.indexOf("*/", i + 2);
      i = end < 0 ? src.length : end + 2;
    } else if (c === '"' || c === "'" || c === "`") {
      // A quote inside JSX text is text; JSX text with a quote in it is rare
      // enough that the strings are scanned the same way.
      let j = i + 1;
      while (j < src.length && src[j] !== c) {
        if (src[j] === "\\") j++;
        else if (c !== "`" && src[j] === "\n") break;
        j++;
      }
      out += src.slice(i, j + 1);
      i = j + 1;
    } else {
      out += c;
      i++;
    }
  }
  return out;
}

function stripHtml(src) {
  return src.replace(/<!--[\s\S]*?-->/g, "");
}

function stripElm(src) {
  // Elm: -- to the end of the line and nested {- -}, outside "…", """…""" and 'c'.
  let out = "";
  let i = 0;
  let depth = 0;
  while (i < src.length) {
    const c = src[i];
    const d = src[i + 1];
    if (depth > 0) {
      if (c === "{" && d === "-") (depth++, (i += 2));
      else if (c === "-" && d === "}") (depth--, (i += 2));
      else i++;
      continue;
    }
    if (c === "{" && d === "-") {
      depth = 1;
      i += 2;
    } else if (c === "-" && d === "-") {
      while (i < src.length && src[i] !== "\n") i++;
    } else if (c === '"') {
      const triple = src.startsWith('"""', i);
      const close = triple ? '"""' : '"';
      let j = i + close.length;
      while (j < src.length && !src.startsWith(close, j)) j += src[j] === "\\" ? 2 : 1;
      out += src.slice(i, j + close.length);
      i = j + close.length;
    } else if (c === "'" && (src[i + 2] === "'" || (d === "\\" && src.indexOf("'", i + 2) > 0))) {
      const j = src.indexOf("'", i + (d === "\\" ? 3 : 2));
      out += src.slice(i, j + 1);
      i = j + 1;
    } else {
      out += c;
      i++;
    }
  }
  return out;
}

function stripOcaml(src) {
  // Nested (* *) outside "…" and the character literal '"'.
  let out = "";
  let i = 0;
  let depth = 0;
  while (i < src.length) {
    const c = src[i];
    const d = src[i + 1];
    if (c === "(" && d === "*") (depth++, (i += 2));
    else if (depth > 0 && c === "*" && d === ")") (depth--, (i += 2));
    else if (depth > 0) i++;
    else if (src.startsWith(`'"'`, i)) (out += `'"'`, (i += 3));
    else if (c === '"') {
      let j = i + 1;
      while (j < src.length && src[j] !== '"') j += src[j] === "\\" ? 2 : 1;
      out += src.slice(i, j + 1);
      i = j + 1;
    } else (out += c, i++);
  }
  return out;
}

function stripSfc(src) {
  // A .vue or .svelte file: its <style> blocks are CSS and are dropped; its
  // <script> blocks are JavaScript; the rest is markup.
  src = src.replace(/<style[\s\S]*?<\/style>/g, "");
  let out = "";
  let i = 0;
  const re = /<script[^>]*>([\s\S]*?)<\/script>/g;
  let m;
  while ((m = re.exec(src))) {
    out += stripHtml(src.slice(i, m.index));
    const open = m[0].slice(0, m[0].indexOf(">") + 1);
    out += open + stripC(m[1]) + "</script>";
    i = m.index + m[0].length;
  }
  return out + stripHtml(src.slice(i));
}

function codeOnly(file) {
  let s = file.text;
  switch (file.kind) {
    case "beni": s = stripBeni(s, file.tokens.comments); break;
    case "elm": s = stripElm(s); break;
    case "js": case "ts": s = stripC(s); checkStripped(file.text, s, file.path); break;
    case "sfc": s = stripSfc(s); break;
    case "html": s = stripHtml(s).replace(/(<script[^>]*>)([\s\S]*?)(<\/script>)/g, (_, a, b, c) => a + stripC(b) + c); break;
    case "ocaml": s = stripOcaml(s); break;
    default: throw new Error(`no comment syntax for ${file.path}`);
  }
  return s.split("\n").map((l) => l.replace(/\s+$/, "")).filter((l) => l !== "").join("\n") + "\n";
}

// ------------------------------------------------- beni's ASCII spelling
//
// language.md §12.7–§12.10: each Unicode token has an exact ASCII synonym.
// The converter reads `beni dump --stage=tokens` (line:column in code points,
// tag, text) and rewrites only the tokens whose tag is one of these, after
// checking that the source holds that symbol at that position, so nothing
// inside a string, a comment or markup text can move.

const asciiOf = {
  arrow: ["→", "->"],
  arrow_left: ["←", "<-"],
  op_ne: ["≠", "/="],
  op_le: ["≤", "<="],
  op_ge: ["≥", ">="],
  op_pipe_right: ["▷", "|>"],
  op_pipe_left: ["◁", "<|"],
  ellipsis: ["…", "..."],
  times: ["×", "*"],
  lambda: ["λ", "\\"],
  top: ["⊤", "()"],
  bottom: ["⊥", "Never"],
};

function beniTokens(path) {
  const r = spawnSync(beni, ["dump", "--stage=tokens", path], { encoding: "utf8", maxBuffer: 1 << 28, timeout: 60_000 });
  if (r.status !== 0) throw new Error(`beni dump --stage=tokens ${path}: ${r.stderr}`);
  // The tokens, then a `-- comments` line and each comment's start (a comment
  // runs to the end of its line).
  const [toks, comms = ""] = r.stdout.split("\n-- comments\n");
  const parse = (l) => {
    const m = /^(\d+):(\d+) (\S+)(?: (.*))?$/.exec(l);
    if (!m) throw new Error(`token dump line: ${l}`);
    return { line: +m[1], col: +m[2], tag: m[3] };
  };
  const tokens = toks.split("\n").filter(Boolean).map(parse);
  tokens.comments = comms.split("\n").filter(Boolean).map(parse);
  return tokens;
}

// A beni file without its comments, cut at the positions the token dump gives.
function stripBeni(text, comments) {
  const lines = text.split("\n").map((l) => Array.from(l));
  for (const c of comments) {
    const cps = lines[c.line - 1];
    if (cps[c.col - 1] !== "-" || cps[c.col] !== "-") throw new Error(`${c.line}:${c.col}: no comment here`);
    lines[c.line - 1] = cps.slice(0, c.col - 1);
  }
  return lines.map((l) => l.join("")).join("\n");
}

// `only`: a set of tags to convert (the per-symbol measurement); all when absent.
function toAscii(text, tokens, only) {
  if (/\bNever\b/.test(text) && tokens.some((t) => t.tag === "bottom")) {
    // §12.7: `⊥` → `Never` is exact only when the file gives `Never` no other meaning.
    throw new Error("a file that names Never and writes ⊥ needs Basics.Never");
  }
  const lines = text.split("\n").map((l) => Array.from(l));
  const byLine = new Map();
  for (const t of tokens) {
    if (!asciiOf[t.tag] || (only && !only.has(t.tag))) continue;
    if (!byLine.has(t.line)) byLine.set(t.line, []);
    byLine.get(t.line).push(t);
  }
  for (const [line, ts] of byLine) {
    const cps = lines[line - 1];
    for (const t of ts.sort((a, b) => b.col - a.col)) {
      const [u, a] = asciiOf[t.tag];
      if (cps[t.col - 1] !== u) throw new Error(`${line}:${t.col}: expected ${u}, found ${cps[t.col - 1]}`);
      cps.splice(t.col - 1, 1, ...Array.from(a));
    }
  }
  return lines.map((l) => l.join("")).join("\n");
}

const run = (args, cwd) => spawnSync(beni, args, { cwd, encoding: "utf8", maxBuffer: 1 << 28, timeout: 300_000 });

// The twin check: the AST dump of each ASCII file equals its Unicode file's,
// and, for an app, `beni check` says the same and `beni build` writes the same
// bytes from either spelling.
function sameAst(uPath, aPath) {
  const u = run(["dump", "--stage=ast", uPath]);
  const a = run(["dump", "--stage=ast", aPath]);
  if (u.status !== 0 || a.status !== 0 || u.stdout !== a.stdout) throw new Error(`AST differs: ${uPath}`);
}

function treeBytes(dir) {
  const out = {};
  const walk = (d) => {
    for (const e of readdirSync(d)) {
      const p = join(d, e);
      if (statSync(p).isDirectory()) walk(p);
      else out[relative(dir, p)] = sha(readFileSync(p));
    }
  };
  walk(dir);
  return out;
}

// A beni app's files written under the cache, with what `check` and `build`
// need: TodoMVC is one file on browser-tea, Conduit a project (beni.json).
function writeTwin(app, kind, files) {
  const root = join(cache, "twins", app, kind);
  for (const f of files) {
    const dest = join(root, f.path);
    mkdirSync(dirname(dest), { recursive: true });
    writeFileSync(dest, f.text);
  }
  if (app === "realworld") {
    const cwd = join(root, "examples/conduit");
    for (const extra of ["beni.json", "index.html"]) cpSync(join(repo, "examples/conduit", extra), join(cwd, extra));
    return { root, cwd, check: ["--platform=browser-tea", "src"], build: [] };
  }
  const p = files[0].path;
  return { root, cwd: root, check: ["--platform=browser-tea", p], build: ["--platform=browser-tea", p] };
}

function checkAndBuild(t, label) {
  const c = run(["check", "--no-cache", ...t.check], t.cwd);
  const b = run(["build", "--no-cache", "--no-source-maps", "--out=out", ...t.build], t.cwd);
  if (b.status !== 0) throw new Error(`${label}: build failed: ${b.stderr}`);
  return { check: [c.status, c.stdout, c.stderr], out: treeBytes(join(t.cwd, "out")) };
}

function sameBuild(label, u, a) {
  const ru = checkAndBuild(u, `${label} unicode`);
  const ra = checkAndBuild(a, `${label} ascii`);
  if (ru.check[0] !== 0) throw new Error(`${label}: beni check fails: ${ru.check[2]}`);
  if (JSON.stringify(ru.check) !== JSON.stringify(ra.check)) throw new Error(`${label}: beni check differs`);
  if (JSON.stringify(ru.out) !== JSON.stringify(ra.out)) throw new Error(`${label}: build output differs`);
  return Object.keys(ru.out).length;
}

// ------------------------------------------------ beni with fewer annotations
//
// The repository's beni annotates every top-level declaration, as Elm's style
// does. Inference makes most of them optional: delete every top-level
// annotation (`[pub] name : T` at column 1, up to the definition), then put
// back, one round at a time, each one whose declaration `beni check` reports
// an error in, until the app checks; then delete each kept one alone again
// and leave it out if the app still checks. What is left is the fewest
// annotations this procedure finds, not a proven minimum. A `pub` moves to
// the definition.

function topAnnotations(tokens) {
  const out = [];
  for (let i = 0; i < tokens.length; i++) {
    const t = tokens[i];
    if (t.col !== 1) continue;
    const j = t.tag === "keyword_pub" ? i + 1 : i;
    if (tokens[j]?.tag !== "lower_ident" || tokens[j + 1]?.tag !== "colon") continue;
    let k = j + 2;
    while (k < tokens.length && tokens[k].col !== 1) k++;
    const def = tokens[k];
    let m = k + 1;
    while (m < tokens.length && tokens[m].col !== 1) m++;
    const defEnd = m < tokens.length ? tokens[m].line - 1 : Infinity;
    out.push({ from: t.line, def: def.line, defEnd, pub: j !== i });
  }
  return out;
}

function dropAnnotations(text, anns, keep) {
  const lines = text.split("\n");
  const drop = new Set();
  for (const [i, a] of anns.entries()) {
    if (keep.has(i)) continue;
    for (let l = a.from; l < a.def; l++) drop.add(l);
    if (a.pub) lines[a.def - 1] = "pub " + lines[a.def - 1];
  }
  const map = [];
  const kept = [];
  lines.forEach((l, i) => {
    if (!drop.has(i + 1)) (kept.push(l), map.push(i + 1));
  });
  return { text: kept.join("\n"), map };
}

function fewestAnnotations(app, files, original) {
  const anns = files.map((f) => topAnnotations(f.tokens));
  const keep = files.map(() => new Set());
  // One try: the files with every annotation not in `keep` deleted; `check`,
  // then `build`, which also asks `main` for its annotation.
  const attempt = () => {
    const variants = files.map((f, i) => ({ ...f, ...dropAnnotations(f.text, anns[i], keep[i]) }));
    const t = writeTwin(app, "fewest-annotations", variants);
    let r = run(["check", "--no-cache", "--diagnostics=json", ...t.check], t.cwd);
    if (r.status === 0) r = run(["build", "--no-cache", "--no-source-maps", "--out=out", "--diagnostics=json", ...t.build], t.cwd);
    return { ok: r.status === 0, r, variants, t };
  };
  // Put back, round by round, each annotation whose declaration has an error.
  // An error is reported where a value is used, so a caller's annotation can
  // come back with the one it needed; the pruning below takes those out.
  let res;
  for (let round = 0; ; round++) {
    if (round === 50) throw new Error(`${app}: fewest annotations did not converge`);
    res = attempt();
    if (res.ok) break;
    const before = keep.map((k) => new Set(k));
    const diags = JSON.parse(res.r.stdout || res.r.stderr).filter((d) => d.severity === "error");
    if (!diags.length) throw new Error(`${app}: check fails with no error diagnostic`);
    for (const d of diags) {
      const i = files.findIndex((f) => f.path.endsWith(d.span.file));
      const line = i < 0 ? undefined : res.variants[i].map[d.span.start.line - 1];
      const a = i < 0 ? -1 : anns[i].findIndex((x) => x.def <= line && line <= x.defEnd);
      // An error inside a declaration whose annotation is already back is not one an annotation fixes.
      if (a < 0 || before[i].has(a)) throw new Error(`${app}: ${d.code} at ${d.span.file}:${d.span.start.line} is in no deleted annotation's declaration`);
      keep[i].add(a);
    }
  }
  // Pruning: delete each kept annotation alone again, and leave it out if the
  // app still checks and builds.
  for (const [i, k] of keep.entries()) {
    for (const a of [...k].sort((x, y) => x - y)) {
      k.delete(a);
      if (!attempt().ok) k.add(a);
    }
  }
  res = attempt();
  if (!res.ok) throw new Error(`${app}: the pruned annotations do not check`);
  const { variants, t } = res;
  // The two builds' modules, with generated names (`M$p656`, numbered by
  // syntax node) renumbered in order of appearance, since deleted lines
  // shift those numbers.
  checkAndBuild(original, app);
  checkAndBuild(t, `${app} fewest annotations`);
  const renumber = (s) => {
    const m = new Map();
    return s.replace(/\$([a-z])(\d+)\b/g, (x, a) => (m.has(x) ? m.get(x) : (m.set(x, `$${a}#${m.size}`), m.get(x))));
  };
  const modules = readdirSync(join(original.cwd, "out")).filter((f) => f.endsWith(".mjs") && !f.startsWith("_"));
  const differ = modules.filter((f) => renumber(readFileSync(join(original.cwd, "out", f), "utf8")) !== renumber(readFileSync(join(t.cwd, "out", f), "utf8")));
  const total = anns.reduce((n, a) => n + a.length, 0);
  const keptNames = keep.flatMap((k, i) => [...k].map((a) => `${files[i].path.replace(/^.*\//, "").replace(/\.beni$/, "")}:${files[i].text.split("\n")[anns[i][a].def - 1].replace(/^pub /, "").split(" ")[0]}`));
  for (const v of variants) delete v.map;
  return {
    files: variants.map((v) => ({ ...v, tokens: beniTokens(join(t.root, v.path)) })),
    annotations: { total, kept: keptNames.length, keptNames, modules: modules.length, modulesDiffer: differ },
    note: `${total - keptNames.length} of ${total} top-level annotations deleted; the ${keptNames.length} kept (${keptNames.join(", ")}) each fail check or build when deleted alone; ${differ.length} of ${modules.length} emitted modules differ (${differ.join(", ") || "none"})`,
  };
}

// ------------------------------------------- TypeScript without annotations
//
// The same TypeScript with every type-only construct deleted from the source
// text (annotations, interfaces, type aliases, type arguments and parameters,
// `as`/`satisfies`, `!`, type-only imports, `implements`, access modifiers on
// members), so the difference is what the annotations cost and nothing else.
// The check: TypeScript's own transpile of the original and of the stripped
// text give the same JavaScript, whitespace aside.

// The code-only text of a JavaScript or TypeScript file must transpile to
// what the file does, comments aside: a comment stripper that took code, or
// left a comment, fails here.
function checkStripped(text, stripped, path) {
  const name = path.replace(/\.d\.ts$/, ".ts");
  const js = (src, removeComments = true) => ts.transpileModule(src, { fileName: name, compilerOptions: { target: ts.ScriptTarget.ESNext, module: ts.ModuleKind.ESNext, jsx: ts.JsxEmit.Preserve, verbatimModuleSyntax: true, removeComments } }).outputText.replace(/\s+/g, " ").replace(/ ?([^\w$ ]) ?/g, "$1");
  if (path.endsWith(".d.ts")) return;
  if (js(text) !== js(stripped)) throw new Error(`${path}: removing comments changed the code`);
  // And none is left: TypeScript keeps a comment it finds unless told not to.
  if (js(stripped, false) !== js(stripped)) throw new Error(`${path}: a comment is left in the code-only text`);
}

// A program whose types cannot be taken out without rewriting its code.
class NotSeparable extends Error {}

function stripTypes(text, path) {
  // A declaration file holds nothing but types.
  if (path.endsWith(".d.ts")) return "";
  const kind = path.endsWith(".tsx") ? ts.ScriptKind.TSX : ts.ScriptKind.TS;
  const sf = ts.createSourceFile(path, text, ts.ScriptTarget.Latest, true, kind);
  const cut = [];
  const del = (a, b, repl = "") => cut.push([a, b, repl]);
  // Names read as values; a name an import brings in and no value reads is a type.
  const used = new Set();
  const imports = [];
  const colonBefore = (node) => {
    // Delete from the `:` (and a `?` before it) to the type's end.
    let p = node.getFullStart() - 1;
    while (/\s/.test(text[p])) p--;
    if (text[p] !== ":") throw new Error(`${path}: no ':' before a type at ${p}`);
    let q = p - 1;
    while (/\s/.test(text[q])) q--;
    return text[q] === "?" ? q : p;
  };
  const SK = ts.SyntaxKind;
  // `(e as T).x` and `(<T>e).x`: the cast goes, and so do its parentheses when `e` needs none.
  const unparen = (n) => {
    const p = n.parent;
    if (p.kind === SK.ParenthesizedExpression && [SK.CallExpression, SK.PropertyAccessExpression, SK.ElementAccessExpression, SK.Identifier].includes(n.expression.kind)) {
      del(p.getStart(), p.getStart() + 1);
      del(p.end - 1, p.end);
    }
  };
  const visit = (n) => {
    // JSX reads `React` (the classic runtime TypeScript compiles it for).
    if (n.kind === SK.JsxElement || n.kind === SK.JsxSelfClosingElement || n.kind === SK.JsxFragment) used.add("React");
    switch (n.kind) {
      case SK.InterfaceDeclaration:
      case SK.TypeAliasDeclaration:
        del(n.getStart(), n.end);
        return;
      case SK.ImportDeclaration:
        if (n.importClause?.isTypeOnly) return del(n.getStart(), n.end);
        return imports.push(n);
      case SK.Identifier:
        used.add(n.text);
        return;
      case SK.ExportDeclaration:
        if (n.isTypeOnly) return del(n.getStart(), n.end);
        break;
      case SK.AsExpression:
      case SK.SatisfiesExpression:
        visit(n.expression);
        del(n.expression.end, n.end);
        return unparen(n);
      case SK.TypeAssertionExpression: {
        // `(<T>e).x`: the cast goes, and so do its parentheses when `e` needs none.
        visit(n.expression);
        del(n.getStart(), n.expression.getStart());
        return unparen(n);
      }
      case SK.NonNullExpression:
        visit(n.expression);
        return del(n.end - 1, n.end);
      case SK.HeritageClause:
        if (n.token === SK.ImplementsKeyword) return del(n.getFullStart(), n.end);
        break;
    }
    if (ts.isStatement?.(n) || n.kind === SK.VariableStatement || n.kind === SK.FunctionDeclaration || n.kind === SK.ClassDeclaration || n.kind === SK.ModuleDeclaration || n.kind === SK.EnumDeclaration) {
      // `declare …` is a declaration for the type checker only.
      if (n.modifiers?.some((m) => m.kind === SK.DeclareKeyword)) return del(n.getStart(), n.end);
    }
    if (n.modifiers) {
      for (const m of n.modifiers) {
        if ([SK.PublicKeyword, SK.PrivateKeyword, SK.ProtectedKeyword, SK.ReadonlyKeyword, SK.DeclareKeyword, SK.AbstractKeyword, SK.OverrideKeyword].includes(m.kind)) {
          if (n.kind === SK.Parameter && n.parent.kind === SK.Constructor) throw new NotSeparable(`${path}: a constructor parameter property (its type is also an injection token, and the property is code)`);
          let b = m.end;
          while (text[b] === " ") b++;
          del(m.getStart(), b);
        }
      }
    }
    if (n.typeParameters?.length) del(n.typeParameters.pos - 1, n.typeParameters.end + 1);
    if (n.typeArguments?.length) del(n.typeArguments.pos - 1, n.typeArguments.end + 1);
    if (n.type && [SK.Parameter, SK.VariableDeclaration, SK.PropertyDeclaration, SK.PropertySignature, SK.FunctionDeclaration, SK.MethodDeclaration, SK.ArrowFunction, SK.FunctionExpression, SK.GetAccessor, SK.SetAccessor].includes(n.kind)) {
      del(colonBefore(n.type), n.type.end);
    } else if (n.questionToken && (n.kind === SK.Parameter || n.kind === SK.PropertyDeclaration)) {
      del(n.questionToken.getStart(), n.questionToken.end);
    }
    if (n.exclamationToken) del(n.exclamationToken.getStart(), n.exclamationToken.end);
    ts.forEachChild(n, (c) => {
      if (n.type === c) return; // a type is gone whole
      if (n.typeParameters?.includes(c) || n.typeArguments?.includes(c)) return;
      visit(c);
    });
  };
  visit(sf);
  // An import keeps the names some value reads; one that keeps none goes.
  for (const n of imports) {
    const c = n.importClause;
    if (!c) continue; // `import "x"` runs the module
    const keepDefault = c.name && used.has(c.name.text);
    const nb = c.namedBindings;
    let named = "";
    let keepNamed = false;
    if (nb && ts.isNamespaceImport(nb)) keepNamed = used.has(nb.name.text);
    else if (nb) {
      const kept = nb.elements.filter((e) => !e.isTypeOnly && used.has(e.name.text));
      keepNamed = kept.length > 0;
      if (kept.length < nb.elements.length) {
        const parts = kept.map((e) => e.getText());
        const multi = /\n/.test(nb.getText());
        const indent = multi ? text.slice(text.lastIndexOf("\n", nb.elements[0].getStart()) + 1, nb.elements[0].getStart()) : "";
        named = multi ? `{\n${parts.map((p) => indent + p).join(",\n")},\n}` : `{ ${parts.join(", ")} }`;
        if (keepNamed) del(nb.getStart(), nb.end, named);
      }
    }
    if (!keepDefault && !keepNamed) del(n.getStart(), n.end);
    else if (!keepDefault && c.name) del(c.name.getStart(), nb.getStart());
    else if (!keepNamed && nb) del(c.name.end, nb.end);
  }
  cut.sort((a, b) => b[0] - a[0] || b[1] - a[1]);
  let out = text;
  let last = Infinity;
  for (const [a, b, repl] of cut) {
    const e = Math.min(b, last);
    if (e > a || repl) {
      out = out.slice(0, a) + repl + out.slice(Math.max(e, a));
      // A deletion that leaves `(x )` or `x ;` takes the space too.
      if (!repl && /[),;\]]/.test(out[a] ?? "")) {
        let s0 = a;
        while (out[s0 - 1] === " ") s0--;
        if (s0 < a && out[s0 - 1] !== "\n") out = out.slice(0, s0) + out.slice(a);
      }
    }
    last = Math.min(last, a);
  }
  // A declaration deleted whole leaves its line blank; the code-only text drops it.
  // Comments and whitespace aside: TypeScript drops a deleted declaration's
  // comment with it, which the code-only text drops anyway.
  // The original is transpiled as TypeScript normally is, which drops the
  // imports only types read; the stripped text with every import kept
  // (verbatimModuleSyntax), so an import it keeps or drops wrongly shows.
  const options = { target: ts.ScriptTarget.ESNext, module: ts.ModuleKind.ESNext, jsx: ts.JsxEmit.Preserve, experimentalDecorators: true, useDefineForClassFields: true, removeComments: true };
  const js = (src, verbatim = false) => ts.transpileModule(src, { fileName: path, compilerOptions: { ...options, verbatimModuleSyntax: verbatim } }).outputText.replace(/\s+/g, " ").replace(/ ?([^\w$ ]) ?/g, "$1");
  if (js(text) !== js(out, true)) {
    if (process.env.TOKENS_DEBUG) {
      writeFileSync(join(process.env.TOKENS_DEBUG, "stripped.txt"), out);
      writeFileSync(join(process.env.TOKENS_DEBUG, "a.js"), js(text).replace(/;/g, ";\n"));
      writeFileSync(join(process.env.TOKENS_DEBUG, "b.js"), js(out, true).replace(/;/g, ";\n"));
    }
    throw new Error(`${path}: the stripped TypeScript transpiles differently`);
  }
  const parsed = ts.createSourceFile(path.replace(/\.ts(x?)$/, ".js$1"), out, ts.ScriptTarget.Latest, false, path.endsWith(".tsx") ? ts.ScriptKind.JSX : ts.ScriptKind.JS);
  if (parsed.parseDiagnostics.length) throw new Error(`${path}: the stripped text is not JavaScript: ${parsed.parseDiagnostics[0].messageText}`);
  return out;
}

// ---------------------------------------------------------------- measuring

const subjects = JSON.parse(readFileSync(join(here, "subjects.json"), "utf8"));
const results = { tools: toolVersions, apps: [], symbols: null };
const twinDir = join(cache, "twins");

// `label` names the texts written under <cache>/counted/, exactly what was counted.
async function measure(files, label) {
  const asWritten = files.map((f) => f.text).join("\n");
  const code = files.map(codeOnly).join("");
  mkdirSync(join(cache, "counted"), { recursive: true });
  writeFileSync(join(cache, "counted", `${label}.written.txt`), asWritten);
  writeFileSync(join(cache, "counted", `${label}.code.txt`), code);
  return {
    files: files.length,
    written: { chars: [...asWritten].length, lines: asWritten.split("\n").length, tokens: await counts(asWritten) },
    code: { chars: [...code].length, lines: code.split("\n").length - 1, tokens: await counts(code) },
  };
}

for (const app of subjects.apps) {
  const rows = [];
  for (const s of app.subjects) {
    const files = [];
    for (const f of s.files) files.push(await loadFile(s, f));
    const family = s.family ?? s.name;
    const row = { name: s.name, family, lang: s.lang, features: s.features, source: s.upstream ?? "this repository", ...(await measure(files, `${app.app}-${s.name}`)) };
    if (s.upstream) row.sha256 = Object.fromEntries(files.map((f) => [f.path, sha(f.text)]));
    rows.push(row);
    if (s.lang === "beni") {
      // The ASCII twin, checked against its Unicode file.
      const ascii = files.map((f) => ({ ...f, text: toAscii(f.text, f.tokens) }));
      const u = writeTwin(app.app, "unicode", files);
      const a = writeTwin(app.app, "ascii", ascii);
      for (const f of files) sameAst(join(u.root, f.path), join(a.root, f.path));
      for (const f of ascii) f.tokens = beniTokens(join(a.root, f.path));
      const built = sameBuild(app.app, u, a);
      rows.push({ name: "beni-ascii", family: "beni-ascii", lang: "beni", features: s.features, source: `ASCII twin of ${s.name}: same AST, same check, the same ${built} output files byte for byte`, ...(await measure(ascii, `${app.app}-beni-ascii`)) });
      const fewest = fewestAnnotations(app.app, files, u);
      rows.push({ name: "beni (fewest annotations)", family: "beni (fewest annotations)", lang: "beni", features: s.features, source: fewest.note, ...fewest, ...(await measure(fewest.files, `${app.app}-beni-fewest-annotations`)) });
    }
    if (s.lang === "ts") {
      let stripped;
      try {
        stripped = files.map((f) => (f.kind === "ts" ? { ...f, kind: "js", text: stripTypes(f.text, f.path) } : f));
      } catch (e) {
        if (!(e instanceof NotSeparable)) throw e;
        rows.push({ name: `${s.name} (no types)`, family: `${family} (no types)`, lang: "js", notMeasured: e.message });
      }
      if (stripped) rows.push({ name: `${s.name} (no types)`, family: `${family} (no types)`, lang: "js", features: s.features, source: `${s.name} with every type-only construct deleted`, ...(await measure(stripped, `${app.app}-${s.name}-no-types`)) });
    }
  }
  results.apps.push({ app: app.app, title: app.title, rows });
}

// ---------------------------------------------- per-symbol cost
//
// Isolated: each spelling alone and in a typical context. In place: over every
// beni file of the symbol corpus, convert ONE tag to ASCII and count the
// change, so each symbol's marginal cost is measured where it really stands.

const symbolFiles = [];
for (const app of subjects.apps) for (const s of app.subjects) if (s.lang === "beni") for (const f of s.files) symbolFiles.push(f);
for (const d of subjects.symbolCorpus.dirs) {
  const walk = (dir) => {
    for (const e of readdirSync(join(repo, dir)).sort()) {
      const p = join(dir, e);
      if (statSync(join(repo, p)).isDirectory()) walk(p);
      else if (p.endsWith(".beni")) symbolFiles.push(p);
    }
  };
  walk(d);
}
const symbolTexts = symbolFiles.map((p) => ({ path: p, text: readFileSync(join(repo, p), "utf8"), tokens: beniTokens(join(repo, p)) }));
for (const f of symbolTexts) {
  if (!f.path.startsWith("bench/corpus")) continue;
  const dest = join(twinDir, "corpus", f.path);
  mkdirSync(dirname(dest), { recursive: true });
  writeFileSync(dest, toAscii(f.text, f.tokens));
  sameAst(join(repo, f.path), dest);
}
const contexts = {
  arrow: ["a → b", "a -> b"],
  arrow_left: ["x ← f a", "x <- f a"],
  op_ne: ["a ≠ b", "a /= b"],
  op_le: ["a ≤ b", "a <= b"],
  op_ge: ["a ≥ b", "a >= b"],
  op_pipe_right: ["xs ▷ f", "xs |> f"],
  op_pipe_left: ["f ◁ x", "f <| x"],
  ellipsis: ["[ x, …rest ]", "[ x, ...rest ]"],
  times: ["Int × String", "Int * String"],
  lambda: ["(λx → x)", "(\\x -> x)"],
  top: ["init ⊤", "init ()"],
  bottom: ["⊥ → a", "Never -> a"],
};
const allText = symbolTexts.map((f) => f.text).join("\n");
const base = await counts(allText);
const symbols = [];
for (const [tag, [u, a]] of Object.entries(asciiOf)) {
  const n = symbolTexts.reduce((k, f) => k + f.tokens.filter((t) => t.tag === tag).length, 0);
  const row = { tag, unicode: u, ascii: a, occurrences: n, alone: {}, context: {}, inPlace: {} };
  for (const t of tokenizers) {
    row.alone[t.name] = [await t.count(` ${u}`), await t.count(` ${a}`)];
    row.context[t.name] = [await t.count(contexts[tag][0]), await t.count(contexts[tag][1])];
  }
  if (n > 0) {
    const converted = await counts(symbolTexts.map((f) => toAscii(f.text, f.tokens, new Set([tag]))).join("\n"));
    for (const t of tokenizers) row.inPlace[t.name] = (converted[t.name] - base[t.name]) / n;
  }
  symbols.push(row);
}
const allAscii = await counts(symbolTexts.map((f) => toAscii(f.text, f.tokens)).join("\n"));
results.symbols = {
  files: symbolTexts.length,
  lines: allText.split("\n").length,
  unicode: base,
  ascii: allAscii,
  rows: symbols,
};
results.seconds = Math.round((Date.now() - started) / 1000);

// ---------------------------------------------------------------- printing

const names = tokenizers.map((t) => t.name);
const fmt = (x, d = 2) => x.toFixed(d);
const lines = [];
const p = (s = "") => lines.push(s);
p(`Tools: ${Object.entries(toolVersions).map(([k, v]) => `${k} ${v}`).join("; ")}.`);
p();
for (const app of results.apps) {
  const ref = app.rows.find((r) => r.name === "beni");
  p(`### ${app.title}`);
  p();
  p(`Code only (comments and blank lines removed). Ratio = tokens / beni's (Unicode).`);
  p();
  p(`| subject | files | lines | chars | ${names.map((n) => `${n} | ×beni`).join(" | ")} | chars/token (o200k) |`);
  p(`|---|--:|--:|--:|${names.map(() => "--:|--:").join("|")}|--:|`);
  for (const r of app.rows.filter((r) => r.code)) {
    p(`| ${r.name} | ${r.files} | ${r.code.lines} | ${r.code.chars} | ${names.map((n) => `${r.code.tokens[n]} | ${fmt(r.code.tokens[n] / ref.code.tokens[n])}`).join(" | ")} | ${fmt(r.code.chars / r.code.tokens.o200k)} |`);
  }
  p();
  p(`As written (comments included):`);
  p();
  p(`| subject | lines | chars | ${names.map((n) => `${n} | ×beni`).join(" | ")} |`);
  p(`|---|--:|--:|${names.map(() => "--:|--:").join("|")}|`);
  for (const r of app.rows.filter((r) => r.code)) {
    p(`| ${r.name} | ${r.written.lines} | ${r.written.chars} | ${names.map((n) => `${r.written.tokens[n]} | ${fmt(r.written.tokens[n] / ref.written.tokens[n])}`).join(" | ")} |`);
  }
  p();
  for (const r of app.rows.filter((r) => r.notMeasured)) p(`Not measured: ${r.name}: ${r.notMeasured}.`), p();
}
// Across the two apps: each implementation family present in both, its tokens
// over React+TypeScript's and over beni's, per app and as the geometric mean.
p(`### Both apps`);
p();
p(`Code only. Each cell: TodoMVC ratio, RealWorld ratio, geometric mean.`);
p();
const families = results.apps[0].rows.filter((r) => r.code).map((r) => r.family).filter((f) => results.apps.every((a) => a.rows.some((r) => r.family === f && r.code)));
const ratio = (fam, refFam, n) => results.apps.map((a) => a.rows.find((r) => r.family === fam).code.tokens[n] / a.rows.find((r) => r.family === refFam).code.tokens[n]);
const cell = (xs) => `${xs.map((x) => fmt(x)).join(", ")}; **${fmt(Math.exp(xs.reduce((s, x) => s + Math.log(x), 0) / xs.length))}**`;
p(`| family | ${names.map((n) => `${n} ÷ react+ts | ${n} ÷ beni`).join(" | ")} |`);
p(`|---|${names.map(() => "--:|--:").join("|")}|`);
for (const fam of families) p(`| ${fam} | ${names.map((n) => `${cell(ratio(fam, "react+ts", n))} | ${cell(ratio(fam, "beni", n))}`).join(" | ")} |`);
results.families = families;
p();
p(`### Per symbol`);
p();
p(`Symbol corpus: ${results.symbols.files} beni files, ${results.symbols.lines} lines. Whole corpus, Unicode → ASCII: ${names.map((n) => `${n} ${results.symbols.unicode[n]} → ${results.symbols.ascii[n]} (${fmt((100 * (results.symbols.ascii[n] - results.symbols.unicode[n])) / results.symbols.unicode[n], 1)}%)`).join("; ")}.`);
p();
p(`Tokens per spelling, Unicode/ASCII: alone after one space (as the formatter writes it), and in a short context; then in place: the tokens the symbol corpus saves per occurrence by writing the Unicode spelling (negative: Unicode costs more).`);
p();
p(`| Unicode | ASCII | occurrences | ${names.map((n) => `${n} alone | ${n} context | ${n} in place`).join(" | ")} |`);
p(`|---|---|--:|${names.map(() => ":-:|:-:|--:").join("|")}|`);
for (const r of results.symbols.rows) {
  p(`| \`${r.unicode}\` | \`${r.ascii.replace(/\|/g, "\\|")}\` | ${r.occurrences} | ${names.map((n) => `${r.alone[n].join("/")} | ${r.context[n].join("/")} | ${r.occurrences ? fmt(r.inPlace[n]) : "—"}`).join(" | ")} |`);
}
p();
p(`Run time: ${results.seconds} s.`);
console.log(lines.join("\n"));
if (jsonOut) writeFileSync(jsonOut, JSON.stringify(results, null, 2) + "\n");
