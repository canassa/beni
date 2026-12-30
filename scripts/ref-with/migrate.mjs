// One-off: rewrite `Ref.get` sites to `Ref.with` (slice R3 of #3340).
// Usage: node migrate.mjs <file>... ; prints a summary per class to stderr.
import fs from "node:fs";

const ATOM = String.raw`[a-z]\w*(?:\.[a-z]\w*)*`;
const HEAD = String.raw`(?:[A-Z]\w*\.)*[a-z]\w*`;
const blockedModules = /^(Node|Log|Ref|Task|Queue|Deferred|Js|Io|Browser|Cmd|Tea|Dom|Http|Time|Sub|Ssr|Html|Debug)\./;
const keywords = new Set(["if", "then", "else", "case", "of", "let", "in", "not_a_head"]);
const ops = ["++", "+", "-", "*", "/", "//", "==", "≠", "/=", "<", ">", "≤", "≥", "<=", ">=", "&&", "||", "▷", "|>", "◁", "<|", "=", "→", "->", "^"];
const counts = { head: 0, field: 0, identity: 0, skipped: 0 };

function freshName(text) {
  for (const n of ["got", "held", "inCell", "cv"]) if (!new RegExp(String.raw`\b${n}\b`).test(text)) return n;
  for (let i = 1; ; i++) if (!new RegExp(String.raw`\bgot${i}\b`).test(text)) return `got${i}`;
}

// Whether the text before index `i` (exclusive) ends where an expression may start.
function startsExpr(line, i) {
  const before = line.slice(0, i);
  if (/^\s*$/.test(before)) return true;
  if (/(\(|\[|\{|,|\$\{)$/.test(before)) return true;
  const m = before.match(/(\S+)\s+$/);
  if (!m) return false;
  const tok = m[1];
  if (ops.includes(tok) || keywords.has(tok)) return true;
  if (/(\(|\[|\{|,)$/.test(tok)) return true;
  return false;
}

// Whether the text from index `i` ends the application.
function endsExpr(line, i) {
  const after = line.slice(i);
  if (/^\s*$/.test(after)) return true;
  if (/^(\)|\]|\}|,)/.test(after)) return true;
  const m = after.match(/^\s+(\S+)/);
  if (!m) return false;
  return ops.includes(m[1]) || ["then", "else", "of", "in", "--"].includes(m[1]);
}

function rewriteLine(line, name) {
  let out = line;
  for (let guard = 0; guard < 50; guard++) {
    const re = new RegExp(String.raw`Ref\.get (${ATOM})`);
    const m = re.exec(out);
    if (!m) break;
    const at = m.index, a = m[1], end = at + m[0].length;
    const paren = out[at - 1] === "(" && out[end] === ")";
    if (paren) {
      const close = end + 1;
      const fm = out.slice(close).match(/^((?:\.[a-z]\w*)+)/);
      if (fm) {
        out = out.slice(0, at - 1) + `(Ref.with ${a} λ${name} → ${name}${fm[1]})` + out.slice(close + fm[1].length);
        counts.field++;
        continue;
      }
      const hm = out.slice(0, at - 1).match(new RegExp(String.raw`(${HEAD}) $`));
      if (hm) {
        const f = hm[1], fstart = at - 1 - hm[0].length;
        if (!keywords.has(f) && !blockedModules.test(f) && startsExpr(out, fstart) && endsExpr(out, close)) {
          out = out.slice(0, fstart) + `Ref.with ${a} ${f}` + out.slice(close);
          counts.head++;
          continue;
        }
      }
      out = out.slice(0, at) + `Ref.with ${a} identity` + out.slice(end);
      counts.identity++;
      continue;
    }
    out = out.slice(0, at) + `Ref.with ${a} identity` + out.slice(end);
    counts.identity++;
  }
  return out;
}

for (const file of process.argv.slice(2)) {
  const text = fs.readFileSync(file, "utf8");
  if (!text.includes("Ref.get")) continue;
  const name = freshName(text);
  const lines = text.split("\n").map((l) => (/^\s*--/.test(l) ? l : rewriteLine(l, name)));
  const res = lines.join("\n");
  for (const l of res.split("\n")) if (!/^\s*--/.test(l) && l.includes("Ref.get")) {
    counts.skipped++;
    console.error(`left: ${file}: ${l.trim()}`);
  }
  fs.writeFileSync(file, res);
}
console.error(JSON.stringify(counts));
