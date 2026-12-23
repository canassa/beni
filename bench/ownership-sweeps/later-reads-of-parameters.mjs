// later-reads-of-parameters.mjs: many writes of the parts of a parameter, each tested against the later reads of the other parts (#2534).
//
//   node bench/ownership-sweeps/later-reads-of-parameters.mjs <outdir> [filter]
//
// A function that writes `n` parts of a parameter and reads the others after makes about n² pairs of
// a write and a later read (kernel §5, test 4). A later read of a part of a root that the frame did
// not make is settled with no walk (kernel §8, *A later read that its root's facts settle is no
// step*): it reaches the write or it does not. The programs have both answers:
//   shape   push    `go` pushes onto each of the `n` list fields of its parameter: sizes 4, 64, 1000
//           helper  `upd` updates each of the `n` records of its parameter with a helper that writes
//                   each of their 30 fields: sizes 4, 40, 80
//           page    both shapes in a page of `platforms/browser-inline`, which chooses the checker
//                   The checker: `push` at 4 and 1000, `helper` at 4, 40 and 80. `run.mjs` builds it also as
//                   a user does
//   read    none    the function reads nothing of its parameter after its writes
//           other   it reads a part that it does not write
//           same    it reads a part again that it wrote: that write is refused
//           whole   it hands the whole parameter to a function that reads each part: each write is refused
//           (shape `helper` and each page: `none` only)
//   twin    dead    the caller reads nothing of what it handed after the call
//           live    the caller reads after the call a cell that the call writes
// A program that is accepted and written in place where a read comes after the write prints another
// output than the plain build or traps: `run.mjs` finds both.
import fs from 'node:fs';
import path from 'node:path';

const out = process.argv[2];
const filter = process.argv[3];
if (!out) {
  console.error('usage: node bench/ownership-sweeps/later-reads-of-parameters.mjs <outdir> [filter]');
  process.exit(2);
}

const INTS = `ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","`;

function pushDecls(n, read, live) {
  const after = {
    none: '',
    other: ' ++ " + " ++ ints r.keep',
    same: ' ++ " + " ++ ints r.f0',
    whole: ' ++ " + " ++ String.fromInt (total r)',
  }[read];
  const total = read === 'whole' ? `


total : R → Int
total r = ${Array.from({ length: Math.min(n, 4) }, (_, i) => `List.length r.f${i}`).join(' + ')} + List.length r.f${n - 1}` : '';
  return `type alias R =
${Array.from({ length: n }, (_, i) => `    f${i} : List Int`).join('\n')}
    keep : List Int


${INTS}${total}


push : R → String
push r =
${Array.from({ length: n }, (_, i) => `    a${i} = List.push r.f${i} ${i}`).join('\n')}
    ints a0 ++ " ; " ++ ints a${n - 1}${after}


go : Int → String
go k =
    xs = [ k, 8 ]
    ys = [ 9 ]
    r =
        { f0 = xs
        , ${Array.from({ length: n - 1 }, (_, i) => `f${i + 1} = [ ${i + 1} ]`).join('\n        , ')}
        , keep = ys
        }
    s = push r
    s${live ? ' ++ " / " ++ ints xs' : ''}`;
}

function push(n, read, live) {
  return `import Node


${pushDecls(n, read, live)}


main : Node.Program
main = Node.print (go 7 ++ " ; " ++ go 5)
`;
}

function helperDecls(n, live) {
  return `type alias In =
${Array.from({ length: 30 }, (_, j) => `    g${j} : Int`).join('\n')}


type alias Out =
${Array.from({ length: n }, (_, i) => `    r${i} : In`).join('\n')}


mk : Int → In
mk k =
    { ${Array.from({ length: 30 }, (_, j) => `g${j} = k + ${j}`).join('\n    , ')}
    }


bump : In → In
bump i =
    { i
        | ${Array.from({ length: 30 }, (_, j) => `g${j} = i.g${j} + 1`).join('\n        , ')}
    }


start : Int → Out
start k =
    { ${Array.from({ length: n }, (_, i) => `r${i} = mk (k + ${i})`).join('\n    , ')}
    }


upd : Out → Out
upd o =
    { o
        | ${Array.from({ length: n }, (_, i) => `r${i} = bump o.r${i}`).join('\n        , ')}
    }


go : Int → String
go k =
    o = start k
    p = upd o
    String.fromInt p.r0.g0 ++ "," ++ String.fromInt p.r${n - 1}.g29${live ? ` ++ " / " ++ String.fromInt o.r0.g0 ++ "," ++ String.fromInt o.r${n - 1}.g29` : ''}`;
}

function helper(n, live) {
  return `import Node


${helperDecls(n, live)}


main : Node.Program
main = Node.print (go 1 ++ " ; " ++ go 5)
`;
}

// A page whose `update` calls `go : Int → String` of `decls`.
function page(decls) {
  return `import Browser
import Html exposing (Html)
import Tea


type Msg
    = Add


type alias Model =
    out : String
    n : Int


${decls}


update : Msg, Model → Model
update msg model =
    case msg of
        Add →
            { model
                | out = go model.n
                , n = model.n + 1
            }


view : Model → Html Msg
view model =
    <main id="outer">
        <button id="add" onClick={λ_ → Add}>add</button>
        <p id="state">{model.out}</p>
    </main>


main : Tea.Program
main =
    Browser.mountAt
        (Tea.sandbox { init = λ⊤ → { out = "", n = 1 }, update = update, view = view })
        "root"
`;
}

const progs = [];
for (const n of [4, 64, 1000]) for (const read of ['none', 'other', 'same', 'whole']) for (const live of [false, true]) {
  progs.push({ name: `push.n${n}.${read}.${live ? 'live' : 'dead'}`, src: push(n, read, live) });
}
for (const n of [4, 40, 80]) for (const live of [false, true]) {
  progs.push({ name: `helper.n${n}.none.${live ? 'live' : 'dead'}`, src: helper(n, live) });
}
const steps = 'element "root"\nclick #add\nclick #add\n';
for (const n of [4, 1000]) for (const live of [false, true]) {
  progs.push({ name: `page-push.n${n}.none.${live ? 'live' : 'dead'}`, src: page(pushDecls(n, 'none', live)), platform: 'platforms/browser-inline', steps });
}
for (const n of [4, 40, 80]) for (const live of [false, true]) {
  progs.push({ name: `page-helper.n${n}.none.${live ? 'live' : 'dead'}`, src: page(helperDecls(n, live)), platform: 'platforms/browser-inline', steps });
}

fs.mkdirSync(out, { recursive: true });
const list = [];
for (const p of progs) {
  if (filter && !p.name.includes(filter)) continue;
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), p.src);
  if (p.platform) fs.writeFileSync(path.join(d, 'PLATFORM'), `${p.platform}\n`);
  if (p.steps) fs.writeFileSync(path.join(d, 'steps'), p.steps);
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${list.length} programs`);
