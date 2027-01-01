// The differential oracle for the `dom` lowering (docs/design/backend.md
// §15.10) and the `inline` lowering of `browser-inline`
// (docs/design/browser-inline.md §8.2): the template strings and walks
// dom-expressions' compiler emits for its own client fixtures, against the
// ones beni emits for the same markup written in beni.
//
//   node extract.mjs refresh <fixtures> <oracle>
//       Re-extract every `<oracle>/<fixture>/expected.txt` (run it for
//       `tests/oracle/dom` and `tests/oracle/inline`) from
//       `<fixtures>/<fixture>/output.js` (dom-expressions'
//       `packages/babel-plugin-jsx/test/__dom_fixtures__`), and write
//       `<oracle>/extracted-from.txt`, the SHA-256 of each `output.js` read. Run by hand
//       when the pin of `references/dom-expressions` moves.
//   node extract.mjs stale <fixtures> <oracle>
//       Exit 1 naming each fixture whose `output.js` is no longer the one
//       `extracted-from.txt` records; exit 0 when they all are, or when `<fixtures>` is
//       absent (the submodule is not checked out).
//   node extract.mjs check <oracle>/<fixture> (<module.mjs> | -)
//       Compare beni's emitted module — none, for `-` — with
//       `expected.txt`. A difference
//       must be listed in `differences.txt` — `- <line>` for an entry
//       dom-expressions has and beni does not, `+ <line>` for one beni has
//       and dom-expressions does not, each followed by `  # <reason>` —
//       and every listed difference must still occur. Exit 1 with the
//       unlisted and the stale ones otherwise.
//   node extract.mjs check-inline <oracle>/<fixture> (<module.mjs>… | -)
//       The same, for the modules the `inline` lowering emitted, read as the
//       section on that lowering below says.
//
// An entry is one clone of a template: the template's flag and string, and
// the walk to each node the code uses — a path of `firstChild` and
// `nextSibling` steps from the clone. A walk variable used only as the base
// of another walk is not a use, so a compiler that declares a walk for
// every node (Babel's `detectExpressions`) and one that declares only what
// it needs agree. Entries are compared as a sorted list, one per line:
//
//   <flag> <JSON template> [<walk> …]
//
// Nothing here parses JavaScript: both compilers print these statements in
// one fixed shape each, which the patterns below read.

import { createHash } from "node:crypto";
import { existsSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import process from "node:process";

const escapeRegExp = (s) => s.replace(/[$.*+?^()[\]{}|\\]/g, "\\$&");

// Occurrences of the identifier `name` in `code`.
const count = (code, name) => (code.match(new RegExp(`(?<![\\w$])${escapeRegExp(name)}(?![\\w$])`, "g")) ?? []).length;

// The entries of one module, given how its compiler spells a template, a
// clone and a walk.
function entries(code, templates, clonePattern, walkPattern) {
  const walks = new Map(); // name → { base, steps }
  for (const m of code.matchAll(walkPattern)) walks.set(m[1], { base: m[2], steps: m[3].slice(1).split(".") });
  const bases = new Map();
  for (const w of walks.values()) bases.set(w.base, (bases.get(w.base) ?? 0) + 1);
  const out = [];
  for (const m of code.matchAll(clonePattern)) {
    const clone = m[1];
    const t = templates.get(m[2]);
    if (t === undefined) continue;
    const paths = [];
    for (const [name, w] of walks) {
      // The walk's path from its clone, if it is one of this clone's.
      let steps = [...w.steps];
      let base = w.base;
      while (base !== clone && walks.has(base)) {
        steps = [...walks.get(base).steps, ...steps];
        base = walks.get(base).base;
      }
      if (base !== clone) continue;
      const uses = count(code, name) - 1 - (bases.get(name) ?? 0);
      if (uses > 0) paths.push(steps.join("."));
    }
    paths.sort();
    out.push(`${t.flag} ${JSON.stringify(t.html)}${paths.length ? ` ${paths.join(" ")}` : ""}`);
  }
  // A template cloned where no walk starts from it (`_tmpl$()` in an
  // expression) is an entry of its own.
  return out;
}

// A JavaScript template literal's text, as the string it evaluates to.
const unescapeTemplate = (s) =>
  s.replace(/\\(u\{[0-9a-fA-F]+\}|u[0-9a-fA-F]{4}|x[0-9a-fA-F]{2}|.)/gs, (_, e) => {
    if (e === "n") return "\n";
    if (e === "t") return "\t";
    if (e === "r") return "\r";
    if (e[0] === "u" || e[0] === "x") return String.fromCodePoint(parseInt(e.replace(/[ux{}]/g, ""), 16));
    return e;
  });

function solid(code) {
  const templates = new Map();
  for (const m of code.matchAll(/(_tmpl\$\d*) = \/\*#__PURE__\*\/ _\$template\(\s*`((?:[^`\\]|\\.)*)`(?:,\s*(\d+))?\s*\)/gs)) {
    templates.set(m[1], { html: unescapeTemplate(m[2]), flag: m[3] ?? "0" });
  }
  // A clone is `_el$N = _tmpl$M()`; a clone used in place is `_tmpl$M()`
  // with no variable, whose entry has no walks.
  const list = entries(code, templates, /(_el\$\d*) = (_tmpl\$\d*)\(\)/g, /(_el\$\d*) = (_el\$\d*)((?:\.(?:firstChild|nextSibling))+)(?=[,;\n])/g);
  for (const m of code.matchAll(/(?<!_el\$\d* = )(_tmpl\$\d*)\(\)/g)) {
    const t = templates.get(m[1]);
    if (t !== undefined) list.push(`${t.flag} ${JSON.stringify(t.html)}`);
  }
  return list.sort();
}

// The top-level statements of a module beni printed: each starts at the
// first column, and the lines of its body are indented or close it.
function statements(code) {
  const out = [];
  for (const line of code.split("\n")) {
    if (line !== "" && !" })]".includes(line[0])) out.push(line);
    else if (out.length !== 0) out[out.length - 1] += `\n${line}`;
  }
  return out;
}

function beni(code) {
  const templates = new Map();
  // `template` is the markup runtime's export (`$markup$template`), or the
  // declaration of its runtime module that supplies it (`Rt$template`,
  // backend.md §15.1): `template(html)` for a template with no flag,
  // `templateOf(html, flags)` for one with any (§15.3, amended 2026-10-15).
  for (const m of code.matchAll(/const ([\w$]+) = (?:\$markup|[A-Z]\w*)\$template(?:Of)?\(("(?:[^"\\]|\\.)*")(?:, (\d+))?\);/g)) {
    templates.set(m[1], { html: JSON.parse(m[2]), flag: m[3] ?? "0" });
  }
  // Clones and walks are compiler-made names, numbered within their
  // top-level declaration (backend.md §4, *A compiler-made name is numbered
  // within its top-level declaration*): two declarations can both hold
  // `$r$1`, so each is read on its own. A compiler-made name has a `$` in
  // front (*A `$` in front of every compiler-made name*).
  return statements(code)
    .flatMap((s) => entries(s, templates, /const (\$r\$\d+) = ([\w$]+)\(\);/g, /const (\$w\$\d+) = (\$[rw]\$\d+)((?:\.(?:firstChild|nextSibling))+);/g))
    .sort();
}

// ---- The `inline` lowering (docs/design/browser-inline.md §8.2) ----------
//
// `browser-inline` writes each unit of markup as one HTML string: a block
// kind's template (`{ h: "…" }`, cloned by `valueClone`, `foreignClone` or
// `fragmentClone`), the page's string a `view` parses in an empty copy of
// its mount node (`$box`), or a `view` of several top nodes parsed by
// `fragmentTemplate`. It reaches a node by its index in the unit's
// `querySelectorAll("*")`, `E[n]`, or by a path of `firstChild` and
// `childNodes[i]` (§8.2, *Elements by document order*). So the string is
// parsed here, with the HTML standard's parser (parse5, the one the gates
// check pages with), and every node the code uses is printed as the path of
// `firstChild` and `nextSibling` steps from the unit's node that
// dom-expressions would write: the two compilers' entries are then the same
// lines when they make the same template and use the same nodes, and a unit
// that finds its elements with `querySelectorAll("*")` rather than by walks
// ends its line with `querySelectorAll`, so that difference is listed too. The unit's
// own node — the clone, the instance's `n` and `l` — is not a walk, as
// dom-expressions' `_el$` is not.
//
// A template parsed alone whose top element is SVG's (`foreignClone`, or a
// wrapped `fragmentTemplate`) is flag 2, dom-expressions' flag for the same
// wrapping; every other unit is flag 0. Code this reader does not know —
// another way to parse or clone a template — fails the check rather than
// being skipped, so a new shape of the lowering cannot leave the oracle.

const { parseFragment } = await import(new URL("../browser/parse5.mjs", import.meta.url).href);

// The nodes of a parsed fragment's subtree below `root`, elements only, in
// document order: `root.querySelectorAll("*")`.
function elementsBelow(root) {
  const out = [];
  const walk = (n) => {
    for (const c of n.childNodes ?? []) {
      if (c.tagName !== undefined) out.push(c);
      walk(c);
    }
  };
  walk(root);
  return out;
}

// A node's walk from `root`: `firstChild` into a parent, `nextSibling` along it.
function walkTo(root, node) {
  const steps = [];
  for (let n = node; n !== root; n = n.parentNode) {
    if (n.parentNode == null) throw new Error("a node outside its unit");
    const i = n.parentNode.childNodes.indexOf(n);
    for (let k = 0; k < i; k++) steps.unshift("nextSibling");
    steps.unshift("firstChild");
  }
  return steps.join(".");
}

function step(node, s) {
  if (node == null) return undefined;
  const kids = node.childNodes ?? [];
  if (s === "firstChild") return kids[0];
  if (s === "lastChild") return kids[kids.length - 1];
  if (s === "nextSibling") return node.parentNode?.childNodes[node.parentNode.childNodes.indexOf(node) + 1];
  const m = s.match(/^childNodes\[(\d+)\]$/);
  if (m) return kids[Number(m[1])];
  throw new Error(`a step this reader does not know: ${s}`);
}

const stringLiteral = String.raw`"(?:[^"\\]|\\.)*"`;
const nodeExpression = /(\$[A-Za-z]+\$\d+)((?:\[\d+\]|\.e\[\d+\]|\.n(?![\w$])|\.firstChild|\.lastChild|\.nextSibling|\.childNodes\[\d+\])*)/g;

function inlineEntries(statement, holders) {
  // The units this statement parses or clones.
  const units = [];
  const roots = new Map(); // variable → unit
  let boxes = 0; // page strings, each parsed by one `innerHTML`
  const unit = (html, wrapped, top, fragment) => {
    const parsed = parseFragment(html);
    const holder = wrapped ? parsed.childNodes[0] : parsed;
    const root = fragment ? (wrapped ? holder : parsed) : top === "last" ? holder.childNodes[holder.childNodes.length - 1] : holder.childNodes[0];
    const u = { html, flag: wrapped ? "2" : "0", root, fragment, elements: null, uses: new Set(), scans: false };
    units.push(u);
    return u;
  };
  for (const m of statement.matchAll(/const (\$node\$\d+) = Inline\$(valueClone|foreignClone|fragmentClone)\(([\w$]+)\);/g)) {
    const h = holders.get(m[3]);
    if (h === undefined) throw new Error(`a clone of a template this reader did not see: ${m[3]}`);
    const fragment = m[2] === "fragmentClone";
    roots.set(m[1], unit(h.html, m[2] === "foreignClone" || (fragment && h.wrapped), "first", fragment));
  }
  for (const m of statement.matchAll(new RegExp(String.raw`const (\$box\$\d+) = \$[A-Za-z]+\$\d+\.cloneNode\(\);\n\s*\1\.innerHTML = (${stringLiteral});\n\s*const (\$node\$\d+) = (?:Inline\$imported\(\1\.lastChild\)|\1\.lastChild);`, "g"))) {
    boxes++;
    roots.set(m[3], unit(JSON.parse(m[2]), false, "last", false));
  }
  for (const m of statement.matchAll(new RegExp(String.raw`const (\$fragment\$\d+) = (?:Inline\$imported\()?Inline\$fragmentTemplate\((${stringLiteral}), (true|false)\)\)?;`, "g"))) {
    roots.set(m[1], unit(JSON.parse(m[2]), m[3] === "true", "first", true));
  }
  // Read with the string literals blanked: a literal's text is not code.
  const code = statement.replace(new RegExp(stringLiteral, "g"), (lit) => `"${" ".repeat(lit.length - 2)}"`);
  const known = units.length;
  const parses = (code.match(/insertAdjacentHTML|Template\(|Clone\(|cloneNode/g) ?? []).length;
  if (parses !== known) throw new Error(`a template parsed or cloned in a shape this reader does not know:\n${statement}`);
  // Nodes made at run time are in no template, so none of their uses could
  // be compared: a statement that makes one fails until the reader learns it.
  if (/createElement|createTextNode|createComment|Inline\$rowText\(/.test(code) || (code.match(/innerHTML/g) ?? []).length !== boxes) throw new Error(`a node made at run time, which this reader does not know:\n${statement}`);
  if (units.length === 0) return [];

  const lists = new Map(); // variable → unit, for `querySelectorAll("*")`
  for (const m of statement.matchAll(/const (\$elements\$\d+) = (\$[A-Za-z]+\$\d+)\.querySelectorAll\("\*"\);/g)) {
    const u = roots.get(m[2]);
    if (u === undefined) throw new Error(`the elements of a node that is not a unit's: ${m[2]}`);
    lists.set(m[1], u);
    u.scans = true;
  }
  const only = () => {
    if (units.length !== 1) throw new Error("a row's elements in a statement of several units");
    return units[0];
  };
  const elementsOf = (u) => (u.elements ??= elementsBelow(u.root));
  const vars = new Map(); // variable → { unit, node }

  // `name` and its steps, as a unit's node, or undefined when they name none.
  const resolve = (name, steps) => {
    const parts = steps.match(/\[\d+\]|\.e\[\d+\]|\.n(?![\w$])|\.[a-zA-Z]+(?:\[\d+\])?/g) ?? [];
    let u;
    let node;
    let i = 0;
    if (roots.has(name)) {
      u = roots.get(name);
      node = u.root;
    } else if (lists.has(name)) {
      if (parts.length === 0 || !parts[0].startsWith("[")) return undefined;
      u = lists.get(name);
      node = elementsOf(u)[Number(parts[0].slice(1, -1))];
      i = 1;
    } else if (vars.has(name)) {
      ({ unit: u, node } = vars.get(name));
    } else if (parts.length !== 0 && parts[0].startsWith(".e[")) {
      u = only();
      node = elementsOf(u)[Number(parts[0].slice(3, -1))];
      i = 1;
    } else if (parts.length !== 0 && parts[0] === ".n") {
      u = only();
      node = u.fragment ? u.root.childNodes[0] : u.root;
      i = 1;
    } else return undefined;
    for (; i < parts.length; i++) node = step(node, parts[i].slice(1));
    if (node === undefined) throw new Error(`a walk to no node: ${name}${steps}`);
    return { unit: u, node };
  };

  // Every occurrence, in order: a definition binds a variable, any other
  // occurrence that names a node is a use of it. The instance's `n` and `l`
  // are its own nodes, not walks.
  // `before` is the text just ahead of an occurrence: 40 characters hold
  // `const ` and the longest name the lowering makes (`$attributeNode$NNN`)
  // with room to spare, and the instance's `{ n: ` or `, l: `.
  for (const m of code.matchAll(nodeExpression)) {
    const before = code.slice(Math.max(0, m.index - 40), m.index);
    const definition = before.match(/const (\$[A-Za-z]+\$\d+) = $/);
    const r = resolve(m[1], m[2]);
    if (definition) {
      if (r !== undefined && !roots.has(definition[1]) && !lists.has(definition[1])) vars.set(definition[1], r);
      continue;
    }
    if (/const $/.test(before) || /[{,] [nl]: $/.test(before)) continue;
    if (r === undefined) continue;
    if (r.node !== r.unit.root) r.unit.uses.add(r.node);
  }
  return units.map((u) => {
    const paths = [...u.uses].map((n) => walkTo(u.root, n)).sort();
    // A unit that finds its elements with `querySelectorAll("*")` says so:
    // dom-expressions walks to every node it uses, and the list costs a scan
    // of the clone and an array per instance.
    if (u.scans) paths.push("querySelectorAll");
    return `${u.flag} ${JSON.stringify(u.html)}${paths.length ? ` ${paths.join(" ")}` : ""}`;
  });
}

function inline(code) {
  const holders = new Map();
  for (const m of code.matchAll(new RegExp(String.raw`const ([\w$]+) = \{ h: (${stringLiteral})(?:, w: (true|false))? \};`, "g"))) {
    holders.set(m[1], { html: JSON.parse(m[2]), wrapped: m[3] === "true" });
  }
  return statements(code)
    .flatMap((s) => inlineEntries(s, holders))
    .sort();
}

const sha256 = (bytes) => createHash("sha256").update(bytes).digest("hex");

function readDifferences(file) {
  const listed = [];
  if (!existsSync(file)) return listed;
  readFileSync(file, "utf8")
    .split("\n")
    .forEach((raw, i) => {
      const line = raw.trimEnd();
      if (line === "" || line.startsWith("#")) return;
      const m = line.match(/^([-+]) (.*?)  # (.+)$/);
      if (!m) throw new Error(`${file}:${i + 1}: not \`- <entry>  # <reason>\` or \`+ <entry>  # <reason>\``);
      listed.push({ side: m[1], entry: m[2], line: i + 1 });
    });
  return listed;
}

// The multiset `a` minus `b`.
function minus(a, b) {
  const left = new Map();
  for (const x of b) left.set(x, (left.get(x) ?? 0) + 1);
  const out = [];
  for (const x of a) {
    const n = left.get(x) ?? 0;
    if (n > 0) left.set(x, n - 1);
    else out.push(x);
  }
  return out;
}

function check(dir, modules, read) {
  const expected = readFileSync(join(dir, "expected.txt"), "utf8").split("\n").filter((l) => l !== "");
  // `-`: a fixture none of whose roots beni can write has no module.
  const actual = modules.filter((m) => m !== "-").flatMap((m) => read(readFileSync(m, "utf8")));
  const found = [
    ...minus(expected, actual).map((entry) => ({ side: "-", entry })),
    ...minus(actual, expected).map((entry) => ({ side: "+", entry })),
  ];
  const listed = readDifferences(join(dir, "differences.txt"));
  const key = (d) => `${d.side} ${d.entry}`;
  const unlisted = minus(found.map(key), listed.map(key));
  const stale = minus(listed.map(key), found.map(key));
  if (unlisted.length === 0 && stale.length === 0) return 0;
  const report = [];
  if (unlisted.length !== 0) report.push(`${dir}: differences not listed in differences.txt:`, ...unlisted.map((l) => `  ${l}`));
  if (stale.length !== 0) report.push(`${dir}: listed in differences.txt but no longer different:`, ...stale.map((l) => `  ${l}`));
  process.stderr.write(`${report.join("\n")}\n`);
  return 1;
}

const [mode, a, b, ...rest] = process.argv.slice(2);
if (mode === "refresh") {
  const source = [];
  for (const fixture of readdirSync(b, { withFileTypes: true }).filter((e) => e.isDirectory()).map((e) => e.name).sort()) {
    const bytes = readFileSync(join(a, fixture, "output.js"));
    writeFileSync(join(b, fixture, "expected.txt"), `${solid(bytes.toString("utf8")).join("\n")}\n`);
    source.push(`${sha256(bytes)}  ${fixture}/output.js`);
  }
  writeFileSync(join(b, "extracted-from.txt"), `${source.join("\n")}\n`);
} else if (mode === "stale") {
  if (!existsSync(a)) process.exit(0);
  const moved = [];
  for (const line of readFileSync(join(b, "extracted-from.txt"), "utf8").split("\n")) {
    const m = line.match(/^([0-9a-f]{64})  (.+)$/);
    if (!m) continue;
    const file = join(a, m[2]);
    if (!existsSync(file) || sha256(readFileSync(file)) !== m[1]) moved.push(m[2]);
  }
  if (moved.length !== 0) {
    process.stderr.write(`the dom-expressions fixtures moved; re-extract with \`node tests/oracle/extract.mjs refresh …\`:\n${moved.map((f) => `  ${f}`).join("\n")}\n`);
    process.exit(1);
  }
} else if (mode === "check") {
  process.exit(check(a, [b], beni));
} else if (mode === "check-inline") {
  process.exit(check(a, [b, ...rest], inline));
} else if (mode === "solid" || mode === "beni" || mode === "inline") {
  const lines = ({ solid, beni, inline })[mode](readFileSync(a, "utf8"));
  process.stdout.write(`${lines.join("\n")}\n`);
} else {
  process.stderr.write("usage: node extract.mjs (refresh <fixtures> <oracle> | stale <fixtures> <oracle> | check <dir> <module.mjs> | check-inline <dir> (<module.mjs>… | -) | solid <output.js> | beni <module.mjs> | inline <module.mjs>)\n");
  process.exit(2);
}
