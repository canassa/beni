// an-cr.mjs <dir> [forms]: the counting reader's table from prof.sh's dumps.
import fs from "node:fs";
const [dir, formsArg] = process.argv.slice(2);
const forms = (formsArg ?? "result,maybe,other,page,arms").split(",");
const sizes = [64, 128, 200];
const get = (n, form) => {
  const f = `${dir}/prof-n${n}-${form}.txt`;
  if (!fs.existsSync(f)) return null;
  const R = {};
  let units = 0;
  for (const l of fs.readFileSync(f, "utf8").split("\n")) {
    let m;
    if ((m = l.match(/^PROF total units=(\d+)/))) units += +m[1];
    if (!(m = l.match(/^PCR (\w+) (.*)/))) continue;
    const r = (R[m[1]] ??= {});
    for (const kv of m[2].split(" ")) {
      const [a, b] = kv.split("=");
      r[a] = a.startsWith("max_") ? Math.max(r[a] ?? 0, +b) : (r[a] ?? 0) + +b;
    }
  }
  return { R, units };
};
const k = (x) => (x >= 1e6 ? (x / 1e6).toFixed(2) + " M" : x >= 1e3 ? (x / 1e3).toFixed(1) + " k" : String(x));
for (const form of forms) {
  console.log(`\n### ${form}`);
  const D = sizes.map((n) => get(n, form));
  console.log(`units: ${D.map((d) => (d ? (d.units / 1e6).toFixed(2) : "-")).join(" / ")} M`);
  const readers = new Set(D.flatMap((d) => (d ? Object.keys(d.R) : [])));
  console.log("| reader | lines | readings | flat atoms | covered | visits | hits (reading) | hits (scope) | atoms read | stops | kept/part read flat | visits/reading | max visits | visits/flat atom |");
  console.log("|---|---|---|---|---|---|---|---|---|---|---|---|---|---|");
  for (const r of readers) for (const [i, n] of sizes.entries()) {
    const x = D[i]?.R[r];
    if (!x) continue;
    const cov = x.flat_atoms ? ((100 * x.covered_atoms) / x.flat_atoms).toFixed(0) + "%" : "-";
    console.log(`| ${r} | ${n} | ${k(x.readings)} | ${k(x.flat_atoms)} | ${cov} | ${k(x.visits)} | ${k(x.hits_in)} | ${k(x.hits_scope)} | ${k(x.leaf_atoms)} | ${k(x.stops)} | ${k(x.kept_flat + x.part_flat)} (${k(x.kept_flat_atoms + x.part_flat_atoms)} atoms) | ${(x.visits / Math.max(1, x.readings - x.noseg)).toFixed(1)} | ${k(x.max_visits)} | ${(x.visits / Math.max(1, x.covered_atoms)).toFixed(2)} |`);
  }
  for (const r of readers) {
    const v = D.map((d) => d?.R[r]?.visits ?? 0);
    console.log(`${r}: visits growth 64→128 ${(v[1] / Math.max(1, v[0])).toFixed(2)}×, 128→200 ${(v[2] / Math.max(1, v[1])).toFixed(2)}×; kinds at 200: ${JSON.stringify(Object.fromEntries(Object.entries(D[2]?.R[r] ?? {}).filter(([a]) => a.startsWith("k_"))))}; residuals ${D[2]?.R[r]?.residuals}, scopes ${D[2]?.R[r]?.scopes}`);
  }
}
