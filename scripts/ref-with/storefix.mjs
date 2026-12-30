// One-off (slice R3, #3340): where rule (S) refuses a store in a root that
// master accepts, apply the copy that `stored_still_used` writes out
// ("Store a copy: N|…"). Usage: node storefix.mjs <beni> <platform|-> <root>...
import fs from "node:fs";
import path from "node:path";
import { spawnSync } from "node:child_process";

const [beni, platform, ...roots] = process.argv.slice(2);
const pflag = platform === "-" ? [] : [`--platform=${platform}`];

function diags(root) {
  const r = spawnSync("timeout", ["120", beni, "check", "--no-cache", "--diagnostics=json", ...pflag, root], { encoding: "utf8", maxBuffer: 1 << 28 });
  const out = [];
  for (const l of (r.stderr + r.stdout).split("\n")) {
    const t = l.trim();
    if (!t.startsWith("[")) continue;
    try { out.push(...JSON.parse(t)); } catch {}
  }
  return out;
}

for (const root of roots) {
  for (let round = 0; round < 12; round++) {
    const ds = diags(root);
    let applied = 0;
    const done = new Set();
    for (const d of ds) {
      if (d.code !== "stored_still_used") continue;
      const m = /Store a copy:\n\n(\d+)\|(.*)\n/.exec(d.message);
      const file = d.span.file;
      if (!m) { console.log(`MANUAL ${root} ${file}:${d.span.start.line}:${d.span.start.col}`); continue; }
      const n = +m[1];
      const key = file + ":" + n;
      if (done.has(key)) continue;
      done.add(key);
      const lines = fs.readFileSync(file, "utf8").split("\n");
      if (lines[n - 1] === m[2]) continue;
      console.log(`COPY ${root} ${file}:${n}: ${m[2].trim()}`);
      lines[n - 1] = m[2];
      fs.writeFileSync(file, lines.join("\n"));
      applied++;
    }
    if (!applied) break;
  }
}
