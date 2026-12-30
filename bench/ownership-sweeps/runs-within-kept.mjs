// runs-within-kept.mjs <outdir> [filter]: a generator for a function that a callee both runs within
// the call and keeps (kernel §13 item 12, *A defect*, (d), *In the frame*, amended 2026-12-23; #3108). A
// helper runs the function it is handed in the caller's fiber and also loses it (`Task.spawn`, a list a
// fiber runs), lets it escape (a cell), or answers it. Where the function can park the fiber masked or
// lend it to another scheduler, the call can, and the frame's writers must be revoked there, as at a
// direct call of it.
//
// Programs are `node` programs, `<helper>.<fn>.<frame>.<twin>/Main.beni`, judged by `run.mjs`:
//
// - helper: `callSpawn` (runs it, then `Task.spawn`s it), `spawnCall` (the two the other way),
//   `callList` (runs it, then a fiber runs a list that holds it), `callAnswer` (runs it and answers it),
//   `callCell` (runs it and stores it in a cell it is handed), `callRec` (runs and spawns a function held
//   in a record it is handed), `callTwice` (`callSpawn` through a second helper), `plain` (runs it only:
//   refused before as well), `spawnOnly` (only starts it, in a fiber of its own: the frame's fiber is never
//   parked there, so its live twin is safe and must be accepted, a precision control);
// - fn: `mask` (`Task.uninterruptible` over a sleep), `lend` (`Task.withScheduler` over a sleep);
// - frame: `writer` (a fiber the frame started writes the cell while the frame is parked in the call; the
//   frame reads the cell after it joins the writer), `wrap` (the frame calls a function that makes the call: the contract
//   of that function says it can park the fiber), `own` (the frame hands the helper its own function
//   parameter, which its caller fills with the parker), `closure` and `ownClosure` (the two, the frame
//   hands the helper a closure that runs the parker or its own parameter), `applied` and `folded` (the
//   parker reaches a function that only hands it to the helper as what `apply2` or `List.foldl` hands it);
// - twin: `live` where the write is in place, `dead` where it writes a copy.
//
// On `node` a throw in a fiber ends the process, and no write here throws, so a live twin the checker
// accepts runs as its dead twin does: the evidence is the verdict, REFUSED for each live twin but
// `spawnOnly`'s and SAME for every other program. On a shipped page platform no program of this class
// is reached: a writer that the call does not revoke makes the frame host a writer, and every entry
// refuses a hosting function (#2695). Before #3108 the checker accepted every live twin but `plain`'s:
// the call did not count as one that can park the fiber, since the helper did not run the function
// within it only (`runsWithin`).
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/runs-within-kept.mjs <outdir> [filter]'); process.exit(2); }
const ind = (s, n) => s.split('\n').map((l) => (l ? ' '.repeat(n) + l : l)).join('\n');

const HELPERS = {
  callSpawn: { def: 'helper : (⊤ → ⊤) → ⊤\nhelper g =\n    g ⊤\n    _ = Task.spawn g\n    ⊤', call: (g) => `helper ${g}` },
  spawnCall: { def: 'helper : (⊤ → ⊤) → ⊤\nhelper g =\n    _ = Task.spawn g\n    g ⊤', call: (g) => `helper ${g}` },
  callList: { def: 'helper : (⊤ → ⊤) → ⊤\nhelper g =\n    g ⊤\n    fs = [ g ]\n    _ = Task.spawn λ⊤ → List.foldl fs ⊤ λh _ → h ⊤\n    ⊤', call: (g) => `helper ${g}` },
  callAnswer: { def: 'helper : (⊤ → ⊤) → (⊤ → ⊤)\nhelper g =\n    g ⊤\n    g', call: (g) => `_ = helper ${g}` },
  callCell: { def: 'helper : Ref (List (⊤ → ⊤)), (⊤ → ⊤) → ⊤\nhelper c g =\n    g ⊤\n    Ref.set c [ g ]', call: (g) => `helper (Ref.make []) ${g}` },
  callRec: { def: 'type alias Box =\n    { f : ⊤ → ⊤ }\n\n\nhelper : Box → ⊤\nhelper b =\n    b.f ⊤\n    _ = Task.spawn b.f\n    ⊤', call: (g) => `helper { f = ${g} }` },
  callTwice: { def: 'helper0 : (⊤ → ⊤) → ⊤\nhelper0 g =\n    g ⊤\n    _ = Task.spawn g\n    ⊤\n\n\nhelper : (⊤ → ⊤) → ⊤\nhelper g = helper0 g', call: (g) => `helper ${g}` },
  plain: { def: 'helper : (⊤ → ⊤) → ⊤\nhelper g = g ⊤', call: (g) => `helper ${g}` },
  spawnOnly: { def: 'helper : (⊤ → ⊤) → ⊤\nhelper g =\n    _ = Task.spawn λ⊤ → g ⊤\n    ⊤', call: (g) => `helper ${g}` },
};

const FNS = {
  mask: 'parker : ⊤ → ⊤\nparker ⊤ = Task.uninterruptible λ⊤ → Task.sleep (Duration.millis 2)',
  lend: 'parker : ⊤ → ⊤\nparker ⊤ =\n    sc = Task.scheduler λ⊤ → ⊤\n    Task.withScheduler sc λ⊤ → Task.sleep (Duration.millis 2)',
};

const WRITER = ['r = Ref.make [ 1, 2 ]', 't = Task.spawn λ⊤ →', '    Task.sleep (Duration.millis 1)', '    bump r'];
const READ = ['Task.join t', 'ints (Ref.with r identity)'];
const FRAMES = {
  writer: { sig: 'frame : ⊤ → String', head: 'frame ⊤ =', body: (h) => [...WRITER, h.call('parker'), ...READ], run: 'frame ⊤' },
  wrap: { sig: 'frame : ⊤ → String', head: 'frame ⊤ =', body: () => [...WRITER, 'wrapped ⊤', ...READ], run: 'frame ⊤' },
  own: { sig: 'frame : (⊤ → ⊤) → String', head: 'frame g =', body: (h) => [...WRITER, h.call('g'), ...READ], run: 'frame parker' },
  closure: { sig: 'frame : ⊤ → String', head: 'frame ⊤ =', body: (h) => [...WRITER, h.call('(λ⊤ → parker ⊤)'), ...READ], run: 'frame ⊤' },
  applied: { sig: 'frame : ⊤ → String', head: 'frame ⊤ =', body: () => [...WRITER, 'apply2 viaHelper parker', ...READ], run: 'frame ⊤' },
  folded: { sig: 'frame : ⊤ → String', head: 'frame ⊤ =', body: () => [...WRITER, 'List.foldl [ parker ] ⊤ λq _ → viaHelper q', ...READ], run: 'frame ⊤' },
  ownClosure: { sig: 'frame : (⊤ → ⊤) → String', head: 'frame g =', body: (h) => [...WRITER, h.call('(λ⊤ → g ⊤)'), ...READ], run: 'frame parker' },
};

function gen(hname, fname, frame, live) {
  const h = HELPERS[hname];
  const fr = FRAMES[frame];
  const push = live ? 'List.push l 5' : 'List.push (List.copy l) 5';
  return `-- runs-within-kept ${hname}.${fname}.${frame}: see bench/ownership-sweeps/runs-within-kept.mjs.
import Duration
import Io
import List
import Node exposing (Program)
import Ref exposing (Ref)
import String
import Task


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","


bump : Ref (List Int) → ⊤
bump h = Ref.update h λl → ${push}


${FNS[fname]}


${h.def}


wrapped : ⊤ → ⊤
wrapped ⊤ =
    ${h.call('parker')}
    ⊤


viaHelper : (⊤ → ⊤) → ⊤
viaHelper q =
    ${h.call('q')}
    ⊤


apply2 : (a → b), a → b
apply2 f x = f x


${fr.sig}
${fr.head}
${ind(fr.body(h).join('\n'), 4)}


main : Program
main = Io.run λ⊤ →
    t = Task.spawn λ⊤ → ${fr.run}
    Node.printLines [ Task.join t ]
`;
}

fs.mkdirSync(out, { recursive: true });
const list = [];
for (const hname of Object.keys(HELPERS)) for (const fname of Object.keys(FNS)) for (const frame of Object.keys(FRAMES)) for (const live of [true, false]) {
  const name = `${hname}.${fname}.${frame}.${live ? 'live' : 'dead'}`;
  if (filter && !name.includes(filter)) continue;
  const d = path.join(out, name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), gen(hname, fname, frame, live));
  list.push(path.resolve(d));
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${list.length} programs`);
