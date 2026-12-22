// try-no-location.mjs <outdir> [filter]: #3082, a `?` whose operand has a type with no location
// (`Result String Int`, `Maybe Int`, …) in a function that answers a value holding the caller's list.
// Where the `?` fails, the function answers `Err` of the operand's error or `Nothing`, which hold no cell
// at the answer's success part (ownership-v3-kernel.md §6 rule 6). Before the fix the operand's `outside`
// was the failure's value at every location of the answer, so every write through the answer was refused.
// Families:
//
// - `t.<op>.<use>.<pos>.<ans>.<caller>`: an operand (`Result String Int`, `Result String ⊤`,
//   `Result String String`, `Result Int Int`, `Result String (Int × Int)`, `Maybe Int`, `Maybe String`, and
//   the control `Result String (List Int)`, which has a location) × how the `?` is used (its value thrown
//   away, a statement, or read into the answer) × where it is (top of the body, an `if` arm, a `case` arm,
//   two in a row, a local function of the block, a recursive function, a function with no annotation) ×
//   what the function answers (the caller's record, an update of it, its list, a pair of its list and an
//   `Int`) × the caller (`withDefault` of a fresh default, `withDefault` of the record itself on a failing
//   call, a `case`, a `List.foldl` that threads the record through calls that succeed and fail).
// - `errparam.<pos>.<caller>`: the control where the failure holds the caller's list: `Result (List Int)
//   Int` whose `Err` is the parameter's list, so the failure answer holds it; the caller writes the `Err`'s
//   list.
// - `generic.<arg>`: a function generic in the error type, `Result e Int, M → Result e M`, handed an
//   operand that succeeds (its error a `String` or a list) or fails with the caller's list.
// - `cast.<where>.<caller>`: a test platform's cast (`Pun.conv`, `Js.to (Js.from v)`) puts the caller's list
//   in the operand's `Int` or `String`, and the caller reads it back out of the answer and writes it.
//
// Each program pushes onto the list it got through the answer, then reads the record it handed in
// (`live`) or not (`dead`). A `live` program must be refused or print the same; a `dead` one is safe.
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/try-no-location.mjs <outdir> [filter]'); process.exit(2); }
const root = path.resolve(path.dirname(new URL(import.meta.url).pathname), '../..');
const progs = [];
const add = (name, files, platform = false) => {
  if (filter && !name.includes(filter)) return;
  progs.push({ name, files, platform });
};

const platformDir = path.join(path.resolve(out), '_tryrow');
const platformRel = path.relative(root, platformDir);
const platform = `--! A sweep's platform: a cast that reads a value at another type.

import Js


pub conv : a → b
conv v =
    Js.to (Js.from v)
`;

// The operands: name, type, family, error type, success type, body over `k`.
const ops = [
  ['RInt', 'Result String Int', 'r', 'String', 'Int', 'if k > 0 then Ok k else Err "bad"'],
  ['RUnit', 'Result String ⊤', 'r', 'String', '⊤', 'if k > 0 then Ok ⊤ else Err "bad"'],
  ['RStr', 'Result String String', 'r', 'String', 'String', 'if k > 0 then Ok "s" else Err "bad"'],
  ['RErrInt', 'Result Int Int', 'r', 'Int', 'Int', 'if k > 0 then Ok k else Err 7'],
  ['RPair', 'Result String (Int × Int)', 'r', 'String', 'Int × Int', 'if k > 0 then Ok ( k, 1 ) else Err "bad"'],
  ['MInt', 'Maybe Int', 'm', '', 'Int', 'if k > 0 then Just k else Nothing'],
  ['MStr', 'Maybe String', 'm', '', 'String', 'if k > 0 then Just "s" else Nothing'],
  ['RList', 'Result String (List Int)', 'r', 'String', 'List Int', 'if k > 0 then Ok [ k ] else Err "bad"'],
];
// An `Int` read of the success value `t`.
const useOf = (succ) => ({ Int: 't', String: 'String.length t', 'Int × Int': 't', 'List Int': 'List.length t' })[succ];

// The answers: name, success type, value over the record `m` and an `Int` expression `u`, the list the
// caller writes of the answer `r`, a fresh default, the record itself as a default.
const answers = [
  ['param', 'M', (u) => 'm', 'r.xs', '{ xs = [], n = 0 }', 'm0'],
  ['upd', 'M', (u) => `{ m | n = m.n + ${u} }`, 'r.xs', '{ xs = [], n = 0 }', 'm0'],
  ['list', 'List Int', (u) => 'm.xs', 'r', '[]', 'm0.xs'],
  ['pair', 'List Int × Int', (u) => `( m.xs, ${u} )`, 'rl', '( [], 0 )', '( m0.xs, 0 )'],
];

const fam = (f) => (f === 'r'
  ? { ok: 'Ok', bad: (e) => `Err ${e}`, wd: 'Result.withDefault', ty: (e, s) => `Result ${e} (${s})`, badPat: 'Err _' }
  : { ok: 'Just', bad: () => 'Nothing', wd: 'Maybe.withDefault', ty: (e, s) => `Maybe (${s})`, badPat: 'Nothing' });

const head = (extra = '') => `import List
import Node exposing (Program)
import String${extra}


type alias M =
    xs : List Int
    n : Int


ints : List Int → String
ints xs = String.join (List.map xs String.fromInt) ","
`;

const indent = (text, n) => text.split('\n').map((l) => (l.length ? ' '.repeat(n) + l : l)).join('\n');

// The body of `f m k` for a position: `q` are the lines of the `?` (over `k`), `ret` the answer over an
// `Int` expression, `u` that expression where the `?` is in scope.
function body(pos, q, ret, u) {
  switch (pos) {
    case 'top':
    case 'noann':
      return `${q.join('\n')}\n${ret(u)}`;
    case 'if':
      return `if k > 100 then\n    ${ret('0')}\nelse\n${indent(q.join('\n'), 4)}\n    ${ret(u)}`;
    case 'case':
      return `case k of\n    100 →\n        ${ret('0')}\n\n    _ →\n${indent(q.join('\n'), 8)}\n        ${ret(u)}`;
    case 'two':
      return `${q.join('\n')}\n${q[q.length - 1].replace(/^(t|\( t, _ \)) = /, '_ = ')}\n${ret(u)}`;
    case 'local':
      return `g j =\n${indent(q.join('\n').replaceAll('op k', 'op j'), 4)}\n    ${ret(u)}\ng k`;
    case 'rec':
      return `if k > 3 || k < 0 - 100 then\n    ${ret('0')}\nelse\n${indent(q.join('\n'), 4)}\n    f { m | n = m.n + ${u} } (k + 1)`;
    default:
      throw new Error(pos);
  }
}

const positions = ['top', 'if', 'case', 'two', 'local', 'rec', 'noann'];
const callers = ['wd', 'wdself', 'case', 'fold'];

for (const [on, oty, of, oerr, osucc, obody] of ops) {
  const F = fam(of);
  const uses = osucc === '⊤' ? ['discard', 'stmt'] : ['discard', 'use'];
  for (const use of uses) {
    const q = use === 'discard' ? ['_ = op k?'] : use === 'stmt' ? ['op k?'] : [osucc === 'Int × Int' ? '( t, _ ) = op k?' : 't = op k?'];
    const u = use === 'use' ? useOf(osucc) : '0';
    for (const pos of positions) {
      // A recursive function answers the record; its answer is the record's type.
      for (const [an, aty, aval, wr, fresh, self] of answers) {
        if (pos === 'rec' && aty !== 'M') continue;
        const rty = F.ty(oerr, aty);
        const ret = (x) => `${F.ok} (${aval(x)})`;
        const sig = pos === 'noann' ? '' : `f : M, Int → ${rty}\n`;
        const fdef = `${sig}f m k =\n${indent(body(pos, q, ret, u), 4)}`;
        for (const caller of callers) {
          if (caller === 'fold' && aty !== 'M') continue;
          for (const live of [true, false]) {
            const tw = live ? 'live' : 'dead';
            let get;
            if (caller === 'wd') get = `r = ${F.wd} (f m0 1) ${fresh}`;
            else if (caller === 'wdself') get = `r = ${F.wd} (f m0 (0 - 1)) ${self}`;
            else if (caller === 'case') get = `r =\n        case f m0 1 of\n            ${F.ok} v →\n                v\n\n            ${F.badPat} →\n                ${fresh}`;
            else get = `r = List.foldl [ 1, 0 - 1, 2 ] m0 λj acc → ${F.wd} (f acc j) acc`;
            const tail = live ? `"\${ints ys} \${ints m0.xs}"` : '"${ints ys}"';
            add(`t.${on}.${use}.${pos}.${an}.${caller}.${tw}`, { 'Main.beni': `${head()}

op : Int → ${oty}
op k = ${obody}


${fdef}


main : Program
main =
    m0 = { xs = [ 1 ], n = 0 }
    ${get}
${an === 'pair' ? '    ( rl, _ ) = r\n' : ''}    ys = List.push ${wr} 9
    Node.print ${tail}
` });
          }
        }
      }
    }
  }
}

// The failure holds the caller's list: `Err m.xs`.
for (const pos of ['top', 'if', 'local', 'noann']) {
  for (const caller of ['ok', 'err']) {
    for (const live of [true, false]) {
      const tw = live ? 'live' : 'dead';
      const q = ['t = op m k?'];
      const ret = (x) => `Ok { m | n = m.n + ${x} }`;
      const sig = pos === 'noann' ? '' : 'f : M, Int → Result (List Int) M\n';
      const fdef = `${sig}f m k =\n${indent(body(pos, q.map((l) => l.replace('op k', 'op m k')), ret, 't').replaceAll('op m j', 'op m j'), 4)}`;
      const k = caller === 'ok' ? '1' : '(0 - 1)';
      const tail = live ? '"${ints ys} ${ints m0.xs}"' : '"${ints ys}"';
      add(`errparam.${pos}.${caller}.${tw}`, { 'Main.beni': `${head()}

op : M, Int → Result (List Int) Int
op m k = if k > 0 then Ok k else Err m.xs


${fdef.replace('g j =\n        t = op m k?', 'g j =\n        t = op m j?')}


main : Program
main =
    m0 = { xs = [ 1 ], n = 0 }
    ys =
        case f m0 ${k} of
            Ok v →
                List.push v.xs 9

            Err er →
                List.push er 9
    Node.print ${tail}
` });
    }
  }
}

// A function generic in the error type.
for (const [arg, opv] of [['strok', 'Ok 1'], ['list', 'Err m0.xs'], ['listok', 'Ok 1']]) {
  const errTy = arg.startsWith('str') ? 'String' : 'List Int';
  for (const live of [true, false]) {
    const tw = live ? 'live' : 'dead';
    const tail = live ? '"${ints ys} ${ints m0.xs}"' : '"${ints ys}"';
    add(`generic.${arg}.${tw}`, { 'Main.beni': `${head()}

f : Result e Int, M → Result e M
f o m =
    _ = o?
    Ok m


main : Program
main =
    m0 = { xs = [ 1 ], n = 0 }
    o : Result (${errTy}) Int
    o = ${opv}
    ys =
        case f o m0 of
            Ok v →
                List.push v.xs 9

            Err er →
                ${errTy === 'String' ? '[ String.length er ]' : 'List.push er 9'}
    Node.print ${tail}
` });
  }
}

// A cast puts the caller's list in the operand's `Int` (its success) or `String` (its failure).
for (const where of ['ok', 'err', 'okdiscard']) {
  for (const live of [true, false]) {
    const tw = live ? 'live' : 'dead';
    const tail = live ? '"${ints ys} ${ints m0.xs}"' : '"${ints ys}"';
    const opdef = where === 'err'
      ? `op : M, Int → Result String Int\nop m k = if k > 0 then Ok k else Err (Pun.conv m.xs)`
      : `op : M, Int → Result String Int\nop m k = if k > 0 then Ok (Pun.conv m.xs) else Err "bad"`;
    const fbody = where === 'okdiscard'
      ? '    _ = op m k?\n    Ok m'
      : '    t = op m k?\n    Ok { m | n = t }';
    const read = where === 'err' ? 'Err er →\n                Pun.conv er' : 'Err _ →\n                []';
    const okRead = where === 'ok' ? 'Ok v →\n                Pun.conv v.n' : 'Ok v →\n                v.xs';
    add(`cast.${where}.${tw}`, { 'Main.beni': `${head('\nimport Pun')}

${opdef}


f : M, Int → Result String M
f m k =
${fbody}


main : Program
main =
    m0 = { xs = [ 1 ], n = 0 }
    l : List Int
    l =
        case f m0 ${where === 'err' ? '(0 - 1)' : '1'} of
            ${okRead}

            ${read}
    ys = List.push l 9
    Node.print ${tail}
` }, true);
  }
}

// ---- write the programs ------------------------------------------------------------------------------------

fs.mkdirSync(platformDir, { recursive: true });
fs.writeFileSync(path.join(platformDir, 'beni.json'), '{ "platform": true, "name": "tryrow", "platforms": ["node"], "reexports": ["Node"] }\n');
fs.writeFileSync(path.join(platformDir, 'Pun.beni'), platform);
const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  for (const [f, text] of Object.entries(p.files)) fs.writeFileSync(path.join(d, f), text);
  if (p.platform) fs.writeFileSync(path.join(d, 'PLATFORM'), `${platformRel}\n`);
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
