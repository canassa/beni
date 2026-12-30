// One-off (slice R3, #3340): where rule (B) refuses `Ref.with r identity`
// that the migration wrote, answer a copy made down to the parts instead,
// from the contents' type as `beni dump --stage=types` prints it.
// Usage: node fixloop.mjs <beni> <platform|-> <root>...
import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";

const [beni, platform, ...roots] = process.argv.slice(2);
const pflag = platform === "-" ? [] : [`--platform=${platform}`];

function run(args) {
  const r = spawnSync("timeout", ["60", beni, ...args], { encoding: "utf8", maxBuffer: 1 << 28 });
  return r;
}

function diags(root) {
  const r = run(["check", "--diagnostics=json", ...pflag, root]);
  const out = [];
  for (const l of (r.stderr + r.stdout).split("\n")) {
    const t = l.trim();
    if (!t.startsWith("[")) continue;
    try { out.push(...JSON.parse(t)); } catch {}
  }
  return out;
}

// ---- types
function tokenize(s) {
  s = s.replace(/!\([^()]*\)/g, "").replace(/!impure|!suspends|!pure/g, "");
  const toks = [];
  const re = /\s*(→|×|\(|\)|\{|\}|,|:|\||⊤|[A-Za-z_][\w.]*)/y;
  let m;
  while (re.lastIndex < s.length && (m = re.exec(s))) toks.push(m[1]);
  return toks;
}
function parseType(s) {
  const t = tokenize(s);
  let i = 0;
  const peek = () => t[i];
  function fn(inRec) {
    const a = prod();
    if (peek() === "→" || (!inRec && peek() === ",")) {
      // a function type: params, → result
      while (peek() === ",") { i++; prod(); }
      if (peek() === "→") { i++; fn(); }
      return { k: "fn" };
    }
    return a;
  }
  function prod() {
    const xs = [app()];
    while (peek() === "×") { i++; xs.push(app()); }
    return xs.length === 1 ? xs[0] : { k: "tuple", xs };
  }
  function app() {
    const h = peek();
    if (/^[A-Z]/.test(h)) {
      i++;
      const args = [];
      while (peek() && (/^[A-Za-z]/.test(peek()) || peek() === "(" || peek() === "{" || peek() === "⊤")) args.push(atom());
      return { k: "con", name: h, args };
    }
    return atom();
  }
  function atom() {
    const h = t[i++];
    if (h === "(") { const x = fn(); if (t[i++] !== ")") throw new Error("paren"); return x; }
    if (h === "⊤") return { k: "con", name: "⊤", args: [] };
    if (h === "{") {
      const fields = [];
      if (peek() !== "}") {
        if (t[i + 1] === "|") throw new Error("open record");
        for (;;) {
          const name = t[i++];
          if (t[i++] !== ":") throw new Error("field");
          fields.push({ name, ty: fn(true) });
          if (peek() === ",") { i++; continue; }
          break;
        }
      }
      if (t[i++] !== "}") throw new Error("record");
      return { k: "rec", fields };
    }
    if (/^[A-Z]/.test(h)) return { k: "con", name: h, args: [] };
    if (/^[a-z]/.test(h)) return { k: "var", name: h };
    throw new Error("token " + h);
  }
  const ty = fn();
  if (i !== t.length) throw new Error("trailing in " + s);
  return ty;
}

const scalars = new Set(["Int", "Float", "String", "Bool", "Char", "⊤", "Never", "Int32", "Order"]);
let fresh = 0;
function copy(ty, e) {
  switch (ty.k) {
    case "fn": return null;
    case "var": if (ty.name.startsWith("number")) return null; throw new Error("type variable");
    case "tuple": {
      const parts = ty.xs.map((x, j) => copy(x, `${e}.${j}`));
      if (parts.every((p) => p === null)) return null;
      return `( ${parts.map((p, j) => p ?? `${e}.${j}`).join(", ")} )`;
    }
    case "rec": {
      const parts = ty.fields.map((f) => copy(f.ty, `${e}.${f.name}`));
      if (parts.every((p) => p === null)) return `Record.copy ${e}`;
      return `{ ${ty.fields.map((f, j) => `${f.name} = ${parts[j] ?? `${e}.${f.name}`}`).join(", ")} }`;
    }
    case "con": {
      if (scalars.has(ty.name)) return null;
      if (ty.name === "Ref" || ty.name === "Ref.Ref") return null;
      if (ty.name === "List") {
        const y = `y${++fresh}`;
        const inner = copy(ty.args[0], y);
        return inner === null ? `List.copy ${e}` : `List.map ${e} λ${y} → ${inner}`;
      }
      if (ty.name === "Set") return `Set.copy ${e}`;
      if (ty.name === "Dict") {
        if (copy(ty.args[1], "v") === null) return `Dict.copy ${e}`;
        const y = `y${++fresh}`;
        return `Dict.map ${e} λ_ ${y} → ${copy(ty.args[1], y)}`;
      }
      if (ty.name === "Maybe") {
        const y = `y${++fresh}`;
        const inner = copy(ty.args[0], y);
        return inner === null ? null : `Maybe.map ${e} λ${y} → ${inner}`;
      }
      throw new Error("named type " + ty.name);
    }
  }
}

function codeIndex(line, col) {
  // column counts code points, from 1
  const cps = Array.from(line);
  return cps.slice(0, col - 1).join("").length;
}

let report = [];
for (const root of roots) {
  for (let round = 0; round < 6; round++) {
    const ds = diags(root).filter((d) => d.code === "borrow_escapes");
    const sites = [];
    for (const d of ds) {
      const file = d.span.file;
      const text = fs.readFileSync(file, "utf8").split("\n");
      const line = text[d.span.start.line - 1];
      const at = codeIndex(line, d.span.start.col);
      const m = line.slice(at).match(/^(Basics\.)?identity\b/);
      const before = line.slice(0, at);
      const fm = line.slice(at).match(/^λ(\w+) → \1((?:\.\w+)+)/);
      if (fm && /Ref\.with \S+ \(?$/.test(before)) { sites.push({ file, ln: d.span.start.line - 1, at, len: fm[0].length, field: fm[2], name: fm[1] }); continue; }
      if (!m || !/Ref\.with \S+ $/.test(before)) { report.push(`MANUAL ${root} ${file}:${d.span.start.line}:${d.span.start.col}: ${line.trim()}`); continue; }
      sites.push({ file, ln: d.span.start.line - 1, at, len: m[0].length });
    }
    if (sites.length === 0) break;
    // probe names
    const byFile = new Map();
    for (const s of sites) { if (!byFile.has(s.file)) byFile.set(s.file, []); byFile.get(s.file).push(s); }
    let k = 0;
    const orig = new Map();
    for (const [file, ss] of byFile) {
      const text = fs.readFileSync(file, "utf8");
      orig.set(file, text);
      const lines = text.split("\n");
      ss.sort((a, b) => b.ln - a.ln || b.at - a.at);
      for (const s of ss) {
        if (s.field) {
          s.name = `cp${++k}`;
          const l = lines[s.ln];
          lines[s.ln] = l.slice(0, s.at) + `λ${s.name} → ${s.name}${s.field}` + l.slice(s.at + s.len);
          continue;
        }
        s.name = `cp${++k}`;
        const l = lines[s.ln];
        lines[s.ln] = l.slice(0, s.at) + `(λ${s.name} → ${s.name})` + l.slice(s.at + s.len);
      }
      fs.writeFileSync(file, lines.join("\n"));
    }
    const dump = run(["dump", "--stage=types", ...pflag, root]);
    const types = new Map();
    for (const l of dump.stdout.split("\n")) {
      const m = l.match(/^\s+(cp\d+) : (.*)$/);
      if (m) types.set(m[1], m[2]);
    }
    let progress = false;
    for (const [file, ss] of byFile) {
      const lines = orig.get(file).split("\n");
      for (const s of ss) {
        const t = types.get(s.name);
        let rep = null;
        try {
          if (!t) throw new Error("no type");
          let ty = parseType(t);
          let ex = s.name;
          if (s.field) for (const f of s.field.slice(1).split(".")) {
            if (ty.k !== "rec") throw new Error("field of non-record");
            ty = ty.fields.find((x) => x.name === f).ty;
            ex += "." + f;
          }
          const c = copy(ty, ex);
          if (c !== null) rep = `λ${s.name} → ${c}`;
        } catch (e) {
          report.push(`MANUAL ${root} ${file}:${s.ln + 1}: ${e.message}: ${t}: ${lines[s.ln].trim()}`);
          continue;
        }
        if (rep === null) { report.push(`NOPART ${root} ${file}:${s.ln + 1}: ${t}`); continue; }
        const l = lines[s.ln];
        if (s.field) { const l = lines[s.ln]; lines[s.ln] = l.slice(0, s.at) + rep + l.slice(s.at + s.len); progress = true; report.push(`COPY ${root} ${file}:${s.ln + 1}: ${t}${s.field} -> ${rep}`); continue; }
        const simple = rep.match(/^λ(cp\d+) → (List|Set|Dict|Record)\.copy \1$/);
        const fn = simple ? `${simple[2]}.copy` : `(${rep})`;
        lines[s.ln] = l.slice(0, s.at) + fn + l.slice(s.at + s.len);
        progress = true;
        report.push(`COPY ${root} ${file}:${s.ln + 1}: ${t} -> ${fn}`);
      }
      fs.writeFileSync(file, lines.join("\n"));
    }
    if (!progress) break;
  }
}
console.log(report.join("\n"));
