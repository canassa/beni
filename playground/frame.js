// The bootstrap of the playground's output frame (docs/design/playground.md
// §5). The page inlines this file, the emitted files as JSON and the CSS
// pane's text as JSON (`srcdoc.js`) into the `srcdoc` of an
// `<iframe sandbox="allow-scripts">`; the frame has an opaque origin of its
// own, so a blob URL the page made would not load here.
//
// It adds the CSS, if there is any, as a `<style>` element, and replaces
// it with each new CSS the page sends (§4.6). Then it
// makes a blob URL in the frame's own origin for each module, dependencies
// first, with each relative import specifier replaced by the blob URL of the
// file it names and `node:process` and `node:fs/promises` by small modules
// that report to the page — and `process` as a global of the frame, which
// the `node` platform's runtime, beni over `Js`, reads — and imports
// `_main.mjs`.
// What the program prints, logs or throws goes to the page by
// `postMessage`, from listeners: nothing here catches.
"use strict";
(() => {
  const post = (kind, text) => parent.postMessage({ beni: kind, text }, "*");
  // A value as text, for any value: `String` throws on an object with no
  // prototype.
  const show = (value) => (typeof value === "object" && value !== null && typeof value.toString !== "function" ? Object.prototype.toString.call(value) : String(value));
  const describe = (value) => (value instanceof Error ? (value.stack ?? show(value)) : show(value));
  addEventListener("error", (event) => post("error", event.error === undefined ? event.message : describe(event.error)));
  addEventListener("unhandledrejection", (event) => post("error", describe(event.reason)));
  for (const level of ["log", "info", "warn", "error"]) {
    const original = console[level].bind(console);
    console[level] = (...values) => {
      post("console", values.map(show).join(" "));
      original(...values);
    };
  }

  const files = JSON.parse(document.getElementById("beni-files").textContent);

  // What a program on the `node` platform reads of Node: its output goes
  // to the page, and the page has no files to read. The platform's runtime
  // (`platforms/node/Rt.beni`, `Io.beni`) is beni over `Js` and reads
  // `process` as a global, and asks it for `node:fs/promises` with
  // `getBuiltinModule`; a hand-written file imports the two by name, so
  // the same objects stand in for the modules.
  const fsPromises = {
    readFile: (path) => Promise.reject(Object.assign(new Error(`ENOENT: the playground has no file ${path}`), { code: "ENOENT" })),
  };
  const builtins = { "node:fs/promises": fsPromises };
  globalThis.process = {
    stdout: { write: (text) => post("stdout", String(text)) },
    stderr: { write: (text) => post("console", String(text).replace(/\n$/, "")) },
    set exitCode(code) {
      post("exit", String(code));
    },
    // `beforeExit` never comes: the frame's loop does not end.
    on: () => {},
    getBuiltinModule: (name) => {
      if (!Object.hasOwn(builtins, name)) throw new Error(`the playground has no ${name}`);
      return builtins[name];
    },
  };
  const shims = {
    "node:process": "export const stdout = globalThis.process.stdout;\nexport default globalThis.process;",
    "node:fs/promises": "export const readFile = globalThis.process.getBuiltinModule('node:fs/promises').readFile;",
  };

  const blob = (text) => URL.createObjectURL(new Blob([text], { type: "text/javascript" }));
  const urls = new Map();
  const visiting = new Set();

  // `spec`, relative to the file at `from`, as a path of `files`.
  const join = (from, spec) => {
    const parts = from.split("/").slice(0, -1);
    for (const segment of spec.split("/")) {
      if (segment === "..") parts.pop();
      else if (segment !== ".") parts.push(segment);
    }
    return parts.join("/");
  };

  // Where an import of `spec` from `from` goes.
  const target = (from, spec) => {
    if (Object.hasOwn(shims, spec)) {
      if (!urls.has(spec)) urls.set(spec, blob(shims[spec]));
      return urls.get(spec);
    }
    if (spec.startsWith("./") || spec.startsWith("../")) return url(join(from, spec));
    return spec;
  };

  // The import forms the compiler writes, one per line: `import … from
  // "…"`, `export … from "…"` and `import "…"` (playground.md §5). A
  // dynamic `import("./…")` that a development entry file writes, on a line
  // of its own (`program = await import("./Main.mjs");`, `Emit.zig`), is
  // rewritten the same way; the same text inside a string of a program is not.
  const fromClause = /^((?:import|export)\b[^\n]*?\bfrom\s*)(["'])([^"'\n]+)\2/gm;
  const bareImport = /^(import\s*)(["'])([^"'\n]+)\2/gm;
  const literalDynamicImport = /^(\s*[\w$]+ = await import\()(["'])(\.\.?\/[^"'\n]+)\2/gm;

  // The blob URL of the file at `path`, made after those of its imports.
  function url(path) {
    if (urls.has(path)) return urls.get(path);
    if (!Object.hasOwn(files, path)) throw new Error(`the build wrote no ${path}`);
    if (visiting.has(path)) throw new Error(`an import cycle through ${path}`);
    visiting.add(path);
    const text = files[path]
      .replace(fromClause, (_, head, quote, spec) => `${head}${quote}${target(path, spec)}${quote}`)
      .replace(bareImport, (_, head, quote, spec) => `${head}${quote}${target(path, spec)}${quote}`)
      .replace(literalDynamicImport, (_, head, quote, spec) => `${head}${quote}${target(path, spec)}${quote}`);
    visiting.delete(path);
    urls.set(path, blob(text));
    return urls.get(path);
  }

  // The CSS pane's text (playground.md §4.6): from the document, before the
  // program mounts, and then each new text the page sends, which restyles
  // the program and does not restart it. A script sets the `<style>`
  // element's text and no HTML parser reads it, so a `</style>` in the CSS
  // ends nothing. An empty text removes the element.
  let style = null;
  const restyle = (css) => {
    if (css === "") {
      style?.remove();
      style = null;
      return;
    }
    if (style === null) {
      style = document.createElement("style");
      document.head.append(style);
    }
    style.textContent = css;
  };
  const initial = document.getElementById("beni-css");
  if (initial !== null) restyle(JSON.parse(initial.textContent));
  addEventListener("message", (event) => {
    if (event.source === parent && typeof event.data?.beniCss === "string") restyle(event.data.beniCss);
  });
  // The page sends the text again if it changed before this frame listened.
  post("ready", "");

  import(url("_main.mjs")).then(() => post("loaded", ""));
})();
