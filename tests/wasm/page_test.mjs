// The playground page's own modules, under Node (docs/design/playground.md
// §4.2, §4.5, §6). `tests/blackbox/playground_page_test.zig` runs each mode
// and reads the exit code; a failure prints what differed.
//
//   node tests/wasm/page_test.mjs positions <source> <diagnostics.json> <text>…
//       each diagnostic's range in <source> holds the <text> of its place
//   node tests/wasm/page_test.mjs share
//       the shareable link gives back every source and CSS it was made from
//   node tests/wasm/page_test.mjs srcdoc
//       the output frame's document, with and without the CSS pane's text
//   node tests/wasm/page_test.mjs samples
//       each sample's id and files, TodoMVC's copy of todomvc-app-css, and
//       the page's link to its notice
//   node tests/wasm/page_test.mjs tabs
//       every tab of `index.html` controls a panel the page has
//   node tests/wasm/page_test.mjs links <library>
//       a sample's short link opens its sample, and a fragment with no
//       program the first sample with the note the page shows, from the
//       beni build of `playground/src/` in <library>
//   node tests/wasm/page_test.mjs syntax <library>
//       the grammar names the tokens of each line as the test says, from
//       the beni build of `playground/src/` in <library>
//   node tests/wasm/page_test.mjs vendor
//       every vendored editor module is the bytes `SHA256SUMS` names, and
//       `index.html`'s import map names each module and nothing else, and
//       the page links to their notice
import { createHash } from "node:crypto";
import { existsSync, readFileSync, readdirSync } from "node:fs";
import { dirname, resolve } from "node:path";
import { pathToFileURL } from "node:url";
import { rangeOf } from "../../playground/positions.js";
import { decode, encode, maxSource } from "../../playground/share.js";
import { srcdoc } from "../../playground/srcdoc.js";
/// A beni list as an array: it is one, or a view that `$plain()` copies.
const plain = (list) => (Array.isArray(list) ? list : list.$plain());

/// The named pieces of `lines`, as `[text, name]`, from the beni grammar in
/// <library> (`playground/src/Syntax.beni`), with the state carried from
/// line to line as the editor carries it. Every piece of a line together
/// is the line.
async function tokenizer(library) {
  const { Syntax$line, Syntax$start } = await import(pathToFileURL(resolve(library, "Syntax.mjs")).href);
  return (lines) => {
    let state = Syntax$start;
    const out = [];
    for (const line of lines) {
      const { pieces, state: next } = Syntax$line(state, line);
      const all = plain(pieces);
      if (all.map((p) => p.text).join("") !== line) throw new Error(`the pieces of ${JSON.stringify(line)} are not the line: ${JSON.stringify(all)}`);
      for (const piece of all) if (piece.name !== "") out.push([piece.text, piece.name]);
      state = next;
    }
    return out;
  };
}

/// `index.html` links to the notice `href` with an `<a>` element, not with
/// text in a comment, and the link opens a new tab: the page keeps an edit
/// only in its editor, so a click that left the page could lose it
/// (playground.md §4.6).
function checkLicenceLink(href) {
  const html = readFileSync("playground/index.html", "utf8").replace(/<!--[\s\S]*?-->/g, "");
  const tag = [...html.matchAll(/<a\b[^>]*>/g)].map(([a]) => a).find((a) => a.includes(` href="${href}"`));
  check(tag !== undefined, `the page has a link to ${href}`);
  check(/\starget="_blank"/.test(tag ?? ""), `the link to ${href} opens a new tab: ${tag}`);
}

const [mode, ...args] = process.argv.slice(2);
let failures = 0;
const check = (ok, what) => {
  if (!ok) {
    failures += 1;
    process.stderr.write(`FAIL ${what}\n`);
  }
};

if (mode === "positions") {
  const [sourcePath, diagnosticsPath, ...expected] = args;
  const text = readFileSync(sourcePath, "utf8");
  const diagnostics = JSON.parse(readFileSync(diagnosticsPath, "utf8"));
  check(diagnostics.length === expected.length, `${diagnostics.length} diagnostics, expected ${expected.length}`);
  diagnostics.forEach((d, i) => {
    const { from, to } = rangeOf(text, d.span);
    const got = text.slice(from, to);
    check(got === expected[i], `${d.code} at ${JSON.stringify(d.span)} marks ${JSON.stringify(got)}, expected ${JSON.stringify(expected[i])}`);
  });
} else if (mode === "share") {
  const sources = ["", "main = 1\n", "-- → ⊤ ≠ ▷ … 😀\nx = \"😀\"\n", "x".repeat(100_000), Array.from({ length: 2_000 }, (_, i) => `v${i} = ${i}`).join("\n")];
  for (const platform of ["browser-inline", "node"]) {
    for (const source of sources) {
      const back = await decode(`#${await encode(platform, source)}`);
      check(back !== null && back.platform === platform && back.source === source, `${platform} ${JSON.stringify(source.slice(0, 40))} round trip`);
    }
  }
  check((await decode("#platform=node&code=@@@@")) === null, "a code that is not base64url is no program");
  const huge = await encode("node", "x".repeat(maxSource + 1));
  check(huge.length < 10_000, `a long source compresses to a short link (${huge.length} bytes)`);
  check((await decode(huge)) === null, "a link that inflates past maxSource is no program");
  const largest = "y".repeat(maxSource);
  check((await decode(await encode("node", largest)))?.source === largest, "a link of exactly maxSource opens");
  check((await decode("#platform=node")) === null, "a fragment with no code is no program");
  check((await decode("")) === null, "no fragment is no program");
  // The CSS pane (playground.md §4.6): carried as the source is, and only
  // when it holds text, so a link made before the pane opens as it did.
  const styles = ["body { color: #111; }\n", "/* → 😀 */ a::after { content: \"⊤\"; }\n", "p{}".repeat(50_000)];
  for (const css of styles) {
    const back = await decode(`#${await encode("browser-inline", "main = 1\n", css)}`);
    check(back !== null && back.source === "main = 1\n" && back.css === css && back.platform === "browser-inline", `CSS ${JSON.stringify(css.slice(0, 40))} round trip`);
  }
  const plain = await encode("node", "main = 1\n");
  check(plain === (await encode("node", "main = 1\n", "")) && !plain.includes("css="), `a link with an empty CSS pane has no css (${plain})`);
  check((await decode(plain))?.css === "", "a link with no css opens an empty CSS pane");
  check((await decode(`#${plain}&css=@@@@`)) === null, "a css that is not base64url is no program");
  // `encode` never makes an empty `css=`: one is a damaged link, as an
  // empty `code=` is.
  check((await decode(`#${plain}&css=`)) === null && (await decode("#platform=node&code=")) === null, "an empty css= is no program, as an empty code= is");
  check((await decode(`#${plain}&css=AAAA`)) === null, "a css that is not deflate data is no program");
  const hugeCss = await encode("node", "main = 1\n", "x".repeat(maxSource + 1));
  check((await decode(hugeCss)) === null, "a css that inflates past maxSource is no program");
  // Whole projects, including a nested module, Unicode and the selected file.
  const files = { "Main.beni": "import Math.Value\nmain = Math.Value.answer\n", "Math/Value.beni": "-- 😀\npub answer = 42\n" };
  const project = await decode(await encode("node", files["Main.beni"], "body{}", files, "Math/Value.beni"));
  check(JSON.stringify(project) === JSON.stringify({ platform: "node", source: files["Main.beni"], css: "body{}", files, focus: "Math/Value.beni" }), "a project link restores every module and the selected file");
  const invalid = [null, [], 42, { "../Escape.beni": "x" }, { "/Main.beni": "x" }, { "Main.beni": "duplicate" }, { "Bad.beni": 42 }];
  for (const modules of invalid) {
    const payload = new URLSearchParams(await encode("node", JSON.stringify(modules))).get("code");
    check(await decode(`${plain}&files=${payload}`) === null, `invalid project ${JSON.stringify(modules)} is refused`);
  }
  const tooLarge = { "More.beni": "😀".repeat(maxSource / 4) };
  check(await decode(await encode("node", "x", "", tooLarge)) === null, "total project size is bounded in UTF-8 bytes");
  check(await decode(await encode("node", "x", "", { "Other.beni": "x" }, "Missing.beni")) === null, "a missing focused module is a damaged project");
  // A sample's short link holds no program, so `share.js` opens none.
  check((await decode("#sample=ball-machine")) === null, "a short link holds no program");
} else if (mode === "links") {
  // A sample's short link (playground.md §4.5), from the beni build of
  // `playground/src/Share.beni` in <library>, as the page imports it.
  const { Share$opening, Share$sampleFragment } = await import(pathToFileURL(resolve(args[0], "Share.mjs")).href);
  const ids = ["counter", "todomvc", "ball-machine", "fibonacci"];
  const opened = (fragment) => {
    const o = Share$opening(fragment, ids);
    return [o.sample, o.notice];
  };
  for (const id of ids) {
    const fragment = Share$sampleFragment(id);
    check(fragment === `sample=${id}`, `the short link of ${id} is sample=${id} (${fragment})`);
    for (const hash of [`#${fragment}`, fragment]) {
      check(JSON.stringify(opened(hash)) === JSON.stringify([id, ""]), `${hash} opens ${id} with no note (${JSON.stringify(opened(hash))})`);
    }
  }
  const named = " (the link named no sample of the playground, so this is the first sample)";
  const held = " (the link held no program, so this is the first sample)";
  // A fragment, the sample it opens and the note. Every field is read as
  // `URLSearchParams` reads it, which the old page and `share.js` use.
  const cases = [
    ["", "counter", ""],
    ["#sample=fibonacci&platform=node", "fibonacci", ""],
    ["#sample=todomvc&sample=counter", "todomvc", ""],
    ["#&&sample=todomvc&", "todomvc", ""],
    ["#sample=ball%2Dmachine", "ball-machine", ""],
    ["#sample=no-such-sample", "counter", named],
    ["#sample=", "counter", named],
    ["#sample", "counter", named],
    ["#sample=%ZZ", "counter", named],
    ["#sample=a+b", "counter", named],
    ["#sample=Counter", "counter", named],
    ["#sample=counter&platform=node&code=@@@@", "counter", held],
    ["#code=&sample=todomvc", "counter", held],
    ["#platform=node", "counter", held],
    ["#=x", "counter", held],
  ];
  for (const [fragment, sample, notice] of cases) {
    const got = opened(fragment);
    check(JSON.stringify(got) === JSON.stringify([sample, notice]), `${JSON.stringify(fragment)} opens ${sample}${notice} (${JSON.stringify(got)})`);
    // The same answer from `URLSearchParams`.
    const params = new URLSearchParams(fragment.replace(/^#/, ""));
    const asked = params.has("code") ? null : params.get("sample");
    const reference = asked !== null && ids.includes(asked) ? [asked, ""] : [ids[0], asked !== null ? named : fragment.replace(/^#/, "") === "" ? "" : held];
    check(JSON.stringify(got) === JSON.stringify(reference), `${JSON.stringify(fragment)} is read as URLSearchParams reads it (${JSON.stringify(reference)})`);
  }
} else if (mode === "syntax") {
  // Lines, and the name the grammar gives each piece of them, in order; a
  // piece not listed is not checked.
  const tokenize = await tokenizer(args[0]);
  const cases = [
    [["-- a comment"], [["-- a comment", "lineComment"]]],
    [["--| a doc comment"], [["--| a doc comment", "docComment"]]],
    [["case kind of"], [["case", "keyword"], ["kind", "variable"], ["of", "keyword"]]],
    [["type alias Model ="], [["type", "keyword"], ["alias", "keyword"], ["Model", "type"], ["=", "operator"]]],
    [['"a${b}c"'], [['"', "string"], ["a", "string"], ["${", "meta"], ["b", "variable"], ["}", "meta"], ['c"', "string"]]],
    [['"tab\\tend"'], [['"', "string"], ["tab", "string"], ["\\t", "escape"], ['end"', "string"]]],
    [["x = 'a'"], [["'a'", "string"]]],
    [["n = 0x1F + 2.5e3"], [["0x1F", "number"], ["+", "operator"], ["2.5e3", "number"]]],
    [["f : Int, Int → Int"], [["→", "operator"]]],
    [["λx → x ▷ g"], [["λ", "operator"], ["▷", "operator"]]],
    [["b = True ≠ False"], [["True", "bool"], ["≠", "operator"], ["False", "bool"]]],
    [["u = ⊤"], [["⊤", "atom"]]],
    [["v = model.todos"], [["model", "variable"], [".todos", "propertyName"]]],
    [["    \\\\raw ${x} text"], [["\\\\raw ${x} text", "string"]]],
    // A comparison after an operand, markup where an operand may start.
    [["less = a <b"], [["a", "variable"], ["<", "operator"], ["b", "variable"]]],
    [
      ['    <button onClick={Increment}>-</button>'],
      [["<button", "tagName"], ["onClick", "attributeName"], ["=", "operator"], ["{", "brace"], ["Increment", "type"], ["}", "brace"], [">", "tagName"], ["-", "content"], ["</button", "tagName"], [">", "tagName"]],
    ],
    [['    <span>{count}</span>'], [["<span", "tagName"], [">", "tagName"], ["{", "brace"], ["count", "variable"], ["}", "brace"], ["</span", "tagName"]]],
    // Children are text: an inline element after text is a tag, and an
    // apostrophe or a `--` in text is text (frontend.md §9.3).
    [["<p>Hello <b>world</b> -- don't</p>"], [["Hello ", "content"], ["<b", "tagName"], ["world", "content"], ["</b", "tagName"], [" -- don't", "content"], ["</p", "tagName"]]],
    [["<>", "    <li>one</li>", "</>"], [["<", "tagName"], [">", "tagName"], ["<li", "tagName"], ["one", "content"], ["</li", "tagName"], ["</", "tagName"]]],
    [["<hr /> < limit"], [["<hr", "tagName"], ["/>", "tagName"], ["<", "operator"], ["limit", "variable"]]],
    [["<input -- a comment", "    value={v} />"], [["<input", "tagName"], ["-- a comment", "lineComment"], ["value", "attributeName"], ["v", "variable"], ["/>", "tagName"]]],
    [["let x = 1 in <div />"], [["in", "keyword"], ["<div", "tagName"]]],
    [["ok = f x? <y"], [["?", "operator"], ["<", "operator"], ["y", "variable"]]],
    // §2.5: no underscores; `schema` and `where` are keywords only where
    // they start their forms.
    [["n = 1_000"], [["1", "number"], ["_", "keyword"]]],
    [["schema Person ="], [["schema", "keyword"], ["Person", "type"]]],
    [["where = 1"], [["where", "def"]]],
    [["sort : List a → List a where a.compare : a, a → Order"], [["where", "keyword"], ["a", "variable"], [".compare", "propertyName"]]],
    // A string does not go on to the next line, and an interpolation's
    // state does.
    [['s = "open', "next = 1"], [['"', "string"], ["open", "string"], ["next", "def"], ["1", "number"]]],
      // The Elm mode's own names: a name at the start of a line is a
    // definition, and Elm's `module` and `port` are names in beni.
    [["update : Msg, Model → Model"], [["update", "def"], [":", "operator"], ["Msg", "type"], [",", "punctuation"], ["Model", "type"], ["→", "operator"]]],
    [["x = module port"], [["module", "variable"], ["port", "variable"]]],
    // beni's keywords that Elm lacks, and the rest of the notation.
    [["pub foreign opaque"], [["pub", "keyword"], ["foreign", "keyword"], ["opaque", "keyword"]]],
    [["t = a ≠ b ≤ c ≥ d ◁ e ← f … g × h ⊥"], [["≠", "operator"], ["≤", "operator"], ["≥", "operator"], ["◁", "operator"], ["←", "operator"], ["…", "operator"], ["×", "operator"], ["⊥", "atom"]]],
    [["r = { x = 1 }"], [["{", "brace"], ["x", "variable"], ["}", "brace"]]],
  ];
  for (const [lines, expected] of cases) {
    const got = tokenize(lines);
    let at = 0;
    for (const [piece, name] of expected) {
      while (at < got.length && got[at][0] !== piece) at += 1;
      check(at < got.length && got[at][1] === name, `${JSON.stringify(lines)}: ${JSON.stringify(piece)} is ${JSON.stringify(at < got.length ? got[at][1] : "missing")}, expected ${JSON.stringify(name)}; tokens ${JSON.stringify(got)}`);
      at += 1;
    }
  }
} else if (mode === "vendor") {
  // Paths are the repository's: `tests/blackbox/playground_page_test.zig`
  // runs this from the repository root.
  const vendor = "playground/vendor";
  const sums = new Map(
    readFileSync(`${vendor}/SHA256SUMS`, "utf8")
      .trim()
      .split("\n")
      .map((line) => line.split(/\s+/))
      .map(([sum, file]) => [file, sum]),
  );
  const modules = readdirSync(vendor).filter((f) => f.endsWith(".js")).sort();
  check(modules.length > 0 && sums.size === modules.length, `a sum for each module (${modules.length} modules, ${sums.size} sums)`);
  for (const file of modules) {
    const sum = createHash("sha256").update(readFileSync(`${vendor}/${file}`)).digest("hex");
    check(sums.get(file) === sum, `${file} is the bytes SHA256SUMS names`);
  }
  const html = readFileSync("playground/index.html", "utf8");
  checkLicenceLink("vendor/LICENSES.txt");
  const map = JSON.parse(/<script type="importmap">([\s\S]*?)<\/script>/.exec(html)[1]).imports;
  const targets = Object.values(map).map((url) => url.replace(/^\.\/vendor\//, "")).sort();
  check(JSON.stringify(targets) === JSON.stringify(modules), `the import map names each vendored module once: ${JSON.stringify(targets)}`);
  // Every bare import inside a vendored module is a name the map resolves:
  // a new pin that adds a dependency fails here, not in a browser.
  for (const file of modules) {
    const text = readFileSync(`${vendor}/${file}`, "utf8");
    for (const [, spec] of text.matchAll(/^(?:import|export)\b[^;]*?\bfrom\s*['"]([^'"]+)['"]/gm)) {
      if (spec.startsWith(".")) continue;
      check(Object.hasOwn(map, spec), `${file} imports ${spec}, which the import map resolves`);
    }
  }
  for (const [name, url] of Object.entries(map)) {
    check(url.startsWith("./vendor/"), `${name} loads from the site (${url})`);
    // By file: a subpath such as `@codemirror/legacy-modes/mode/elm` is one
    // file of its package.
    const file = url.slice("./vendor/".length);
    check(readFileSync("playground/vendor/LICENSES.txt", "utf8").includes(`== ${file}: ${name.split("/").slice(0, name.startsWith("@") ? 2 : 1).join("/")} `), `LICENSES.txt holds ${name}'s licence`);
  }
} else if (mode === "srcdoc") {
  // The output frame's document (playground.md §5, §4.6). A file and a CSS
  // with every sequence that could end a `<script>` or `<style>` early.
  const script = "/* frame.js */";
  const files = { "_main.mjs": 'import "./Main.mjs";\n', "Main.mjs": 'export const a = "</script><!-- <script>";\n' };
  // The document as `page.js` wrote it before the CSS pane, byte for byte.
  const before = [
    '<!doctype html><html><head><meta charset="utf-8">',
    `<script id="beni-files" type="application/json">${JSON.stringify(files).replaceAll("<", "\\u003c")}</script>`,
    `<script>${script}</script>`,
    "</head><body></body></html>",
  ].join("");
  check(srcdoc(files, "", script) === before, `an empty CSS pane gives the document of before the pane: ${srcdoc(files, "", script)}`);
  const css = "/* </style></script><!-- */ main::before { content: \"</style>\"; }\n";
  const doc = srcdoc(files, css, script);
  const element = /<script id="beni-css" type="application\/json">([^<]*)<\/script>/.exec(doc);
  check(element !== null && JSON.parse(element[1]) === css, `the CSS is in the document as JSON, unchanged: ${doc}`);
  // Only the three elements' own ends: nothing in a file or the CSS ends one.
  check(doc.split("</script>").length - 1 === 3 && !doc.includes("</style") && !doc.includes("<!--"), `no text of a file or the CSS ends an element: ${doc}`);
  check(doc.includes('id="beni-css"') && doc.indexOf('id="beni-css"') < doc.indexOf(`<script>${script}`), "the CSS comes before the bootstrap that reads it");
} else if (mode === "samples") {
  // Paths are the repository's, as for `vendor`. A sample's files are next
  // to each other (playground.md §4.3, §4.6); TodoMVC's `.beni` is the
  // benchmark's and the ball machine's is its fixture's, which `zorg build
  // playground` copies in.
  const samples = JSON.parse(readFileSync("playground/samples/index.json", "utf8"));
  // Each id is in links already shared, so it never changes, and an id that
  // shipped names its sample for as long as the sample is there (§4.3).
  const ids = samples.map((s) => s.id);
  check(ids.every((id) => typeof id === "string" && /^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(id) && id !== "shared"), `every sample has a well-formed id (${JSON.stringify(ids)})`);
  check(new Set(ids).size === ids.length, `no two samples have the same id (${JSON.stringify(ids)})`);
  const shipped = { counter: "Counter", todomvc: "TodoMVC", "ball-machine": "Ball machine", fibonacci: "Fibonacci (prints)" };
  for (const [id, name] of Object.entries(shipped)) {
    check(samples.find((s) => s.id === id)?.name === name, `the id ${id} still names the sample ${name}`);
  }
  const copied = { TodoMVC: "bench/todomvc/apps/beni/Sandbox.beni" };
  for (const sample of samples) {
    const files = sample.files ?? { "Main.beni": sample.path };
    check(Object.hasOwn(files, "Main.beni"), `${sample.name}: has an entry module`);
    check(sample.focus === undefined || Object.hasOwn(files, sample.focus), `${sample.name}: its focused module exists`);
    for (const [path, url] of Object.entries(files)) {
      const beni = sample.name === "Ball machine" ? `tests/corpus/browser/inline/BallMachine/${path}` : copied[sample.name] ?? `playground/${url}`;
      check(existsSync(beni), `${sample.name}: ${beni} exists`);
    }
    if (sample.css === undefined) continue;
    check(existsSync(`playground/${sample.css}`), `${sample.name}: playground/${sample.css} exists`);
    check(Object.values(files).every((url) => url.startsWith(`${dirname(sample.css)}/`)) && sample.css.endsWith(".css"), `${sample.name}: its CSS is next to its .beni`);
    // No sample loads anything from another site: an image is a `data:` URL.
    const text = readFileSync(`playground/${sample.css}`, "utf8");
    check(!/@import/i.test(text), `${sample.name}: its CSS imports no style sheet`);
    for (const [, url] of text.matchAll(/url\(\s*['"]?([^'")\s]*)/gi)) check(url.startsWith("data:"), `${sample.name}: url(${url.slice(0, 40)}…) is a data: URL`);
  }
  check(samples.filter((s) => s.platform.startsWith("browser-")).every((s) => s.css !== undefined), "every sample that draws in the frame has a CSS file");
  // TodoMVC's look is todomvc-app-css 2.4.3's `index.css`, unmodified
  // between the two markers: the SHA-256 of the file in the package's
  // tarball (`samples/LICENSES.txt` names the tarball and its SHA-512).
  const todomvc = readFileSync("playground/samples/browser-inline/TodoMVC.css", "utf8");
  const start = "/* ==== todomvc-app-css 2.4.3, index.css, unmodified ==== */\n";
  const end = "/* ==== end of todomvc-app-css 2.4.3 ==== */\n";
  const upstream = todomvc.includes(start) && todomvc.includes(end) ? todomvc.slice(todomvc.indexOf(start) + start.length, todomvc.indexOf(end)) : "";
  const sum = createHash("sha256").update(upstream).digest("hex");
  check(sum === "c7dd5d13d38d0c85b746c0859b837f212754486779e0a9076d092396dfae7746", `TodoMVC.css holds todomvc-app-css 2.4.3's index.css unmodified (SHA-256 ${sum})`);
  const notices = readFileSync("playground/samples/LICENSES.txt", "utf8");
  check(notices.includes("== browser-inline/TodoMVC.css: todomvc-app-css 2.4.3 (CC-BY-4.0)"), "samples/LICENSES.txt names TodoMVC.css's source and licence");
  check(notices.includes("Copyright (c) Sindre Sorhus") && notices.includes("Attribution 4.0 International Public License"), "samples/LICENSES.txt holds the credit and the licence's text");
  checkLicenceLink("samples/LICENSES.txt");
} else if (mode === "tabs") {
  // `page.js`'s `select()` shows the panel a tab's `aria-controls` names
  // (playground.md §4.6): a tab whose panel the page lacks would throw.
  const html = readFileSync("playground/index.html", "utf8");
  const ids = new Set([...html.matchAll(/\bid="([^"]+)"/g)].map(([, id]) => id));
  const tabs = [...html.matchAll(/<button\b[^>]*\brole="tab"[^>]*>/g)].map(([tag]) => tag);
  check(tabs.length === 6, `the page has six tabs: ${JSON.stringify(tabs)}`);
  for (const tag of tabs) {
    const panel = /aria-controls="([^"]+)"/.exec(tag)?.[1];
    check(panel !== undefined && ids.has(panel), `${tag} controls a panel the page has`);
    const named = /data-(?:tab|file)="([^"]+)"/.exec(tag)?.[1];
    check(named === panel, `${tag} names the same panel in its data attribute and in aria-controls`);
  }
} else {
  process.stderr.write("usage: node tests/wasm/page_test.mjs (positions <source> <diagnostics.json> <text>… | share | links <library> | srcdoc | samples | syntax <library> | tabs | vendor)\n");
  process.exit(2);
}
process.exitCode = failures === 0 ? 0 : 1;
