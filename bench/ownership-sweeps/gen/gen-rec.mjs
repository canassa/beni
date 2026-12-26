// gen/gen-rec.mjs <out> [count] [seed]: browser-inline pages whose holes call local functions the
// write-set walk does not enter all the way: a function that recurs on itself, two that call each other
// (the second bound after the first, with a binding between them), one that recurs through a top-level
// helper it hands itself to, and a chain of local functions deeper than the walk's depth cap. The model
// reaches the function through what it captures, never through its arguments, so a walk that counts only
// the arguments of the call it stops at shows a stale value. The value is shown in a hole, an attribute,
// a `let` of the view, a `For` row or a branch of an `if`.
import fs from 'node:fs';
import path from 'node:path';
import { prng, below } from './prng.mjs';
const out = path.resolve(process.argv[2]);
const N = Number(process.argv[3] ?? 300);
const seed0 = Number(process.argv[4] ?? 3234);
const next = prng(seed0);
const rnd = (n) => below(next, n);
const pick = (a) => a[rnd(a.length)];
fs.mkdirSync(out, { recursive: true });
const head = `import Html exposing (Html)
import List
import String
import Tea


type Msg
    = IncA
    | IncB


type alias Model =
    a : Int
    b : Int


update : Msg, Model → Model
update msg model =
    case msg of
        IncA →
            { model | a = model.a + 1 }

        IncB →
            { model | b = model.b + 1 }


twice : (Int → Int), Int → Int
twice f x = f x
`;
const tail = `

main : Tea.Program
main = Tea.sandbox { init = λ⊤ → { a = 0, b = 0 }, update = update, view = view }
`;
// A read of the captured model, as an Int.
const field = () => pick(['m.a', 'm.b', 'm.a + m.b', 'm.b * 2', 'm.a - m.b']);
const n0 = () => String(1 + rnd(3));
// A body of `gate : Model, Int → Int` (its Int parameter is `q`), as lines indented by four.
function gateBody() {
  const kind = pick(['self', 'self', 'mutual', 'between', 'helper', 'chain', 'maybe']);
  const base = field();
  const plus = rnd(2) ? ' + q' : '';
  switch (kind) {
    case 'self':
      return { kind, lines: ['    go k =', '        if k > 0 then', '            go (k - 1)', '        else', `            ${base}${plus}`, '', `    go ${n0()}`] };
    case 'maybe':
      return { kind, lines: ['    go mb =', '        case mb of', '            Nothing →', `                ${base}${plus}`, '', '            Just _ →', '                go Nothing', '', '    go (Just 1)'] };
    case 'mutual':
      return {
        kind,
        lines: ['    ping k =', '        if k > 0 then', '            pong (k - 1)', '        else', '            0', '', '    pong k =', '        if k > 0 then', '            ping (k - 1)', '        else', `            ${base}${plus}`, '', `    ${pick(['ping', 'pong'])} ${n0()}`],
      };
    case 'between':
      return {
        kind,
        lines: ['    ping k =', '        if k > 0 then', '            pong (k - 1)', '        else', '            0', '', `    y = ${base}`, '', '    pong k =', '        if k > 0 then', '            ping (k - 1)', '        else', `            y${plus}`, '', `    ping ${n0()}`],
      };
    case 'helper':
      return { kind, lines: ['    go k =', '        if k > 0 then', '            twice go (k - 1)', '        else', `            ${base}${plus}`, '', `    go ${n0()}`] };
    default: {
      const depth = 8 + rnd(4);
      const lines = [`    c${depth} x = x + ${base}${plus}`];
      for (let i = depth - 1; i >= 1; i--) lines.push(`    c${i} x = c${i + 1} x`);
      lines.push('', '    c1 0');
      return { kind, lines };
    }
  }
}
const buttons = '<button id="a" onClick={IncA}>a</button><button id="b" onClick={IncB}>b</button>';
function viewOf(where, q) {
  const v = `gate model ${q}`;
  switch (where) {
    case 'hole':
      return `view model =\n    <div>\n        ${buttons}<i>{String.fromInt (${v})}</i>\n    </div>`;
    case 'attr':
      return `view model =\n    <div>\n        ${buttons}<i title={String.fromInt (${v})}>t</i>\n    </div>`;
    case 'let':
      return `view model =\n    n = ${v}\n    <div>\n        ${buttons}<i>{String.fromInt n}</i>\n    </div>`;
    case 'row':
      return `view model =\n    <div>\n        ${buttons}<ul><For each={[ 1, 2 ]} keyed={False}>{λq → <li>{String.fromInt (gate model q)}</li>}</For></ul>\n    </div>`;
    default:
      return `view model =\n    <div>\n        ${buttons}{if model.a > 1 then <i>{String.fromInt (${v})}</i> else <b>{String.fromInt (${v})}</b>}\n    </div>`;
  }
}
const list = [];
for (let made = 0; made < N; made++) {
  const g = gateBody();
  const where = pick(['hole', 'attr', 'let', 'row', 'branch']);
  const src = `${head}\n\ngate : Model, Int → Int\ngate m q =\n${g.lines.join('\n')}\n\n\nview : Model → Html Msg\n${viewOf(where, n0())}${tail}`;
  const d = path.join(out, `rec.${seed0}.${String(made).padStart(4, '0')}.${g.kind}.${where}`);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  fs.writeFileSync(path.join(d, 'PLATFORM'), 'platforms/browser-inline\n');
  fs.writeFileSync(path.join(d, 'steps'), 'click #b\nclick #a\nclick #b\nclick #a\nclick #a\nclick #b\n');
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
