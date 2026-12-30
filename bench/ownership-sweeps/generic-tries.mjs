// generic-tries.mjs <outdir> [seed] [count]: `?` in GENERIC functions whose answer type differs from the
// subject's, and the caller's `case` on the answer (#3253, #2596). A `?` returns the failure it tested
// unchanged at the function's result type, so a failure the caller made at one closed type leaves at
// another. Random: the subject's shape (`Result e Int`, `Result E a`, `Result e a`, `Maybe a`, an alias,
// an error that is a record, a tuple or a sum type of the program with a type parameter); the function's
// place (top level, a local function, a local function in a local function, another module); its body
// (one or two `?`s, a `?` in an `if` or `case` binding, a statement `?`, a nested generic `?`); the route
// (direct, bound, a forwarding generic, `Result.andThen`/`Maybe.andThen`, a record field, a list, a
// lambda); and the caller's reads (the error, the answer, a captured local, both arm orders). The
// development build is the reference: `run.mjs --mode=both` compares the release build's run with it.
import fs from 'fs';
import path from 'path';
const [out, seedArg, countArg] = [process.argv[2], process.argv[3] || '1', process.argv[4] || '300'];
let seed = Number(seedArg) >>> 0 || 1;
const rnd = () => { seed ^= seed << 13; seed >>>= 0; seed ^= seed >>> 17; seed ^= seed << 5; seed >>>= 0; return seed / 4294967296; };
const pick = (a) => a[Math.floor(rnd() * a.length)];
const ind = (s, n) => s.split('\n').map((l) => (l ? ' '.repeat(n) + l : l)).join('\n');

// The error a caller makes: its type, a failing value of `k`, and how to show it.
const ERRS = {
  str: { ty: 'String', bad: (k) => `"bad ${'${String.fromInt ' + k + '}'}"`, show: (e) => e },
  rec: { ty: 'Problem', bad: (k) => `{ detail = "no ${'${String.fromInt ' + k + '}'}", code = 2 }`, show: (e) => `${e}.detail ++ String.fromInt ${e}.code` },
  sum: { ty: '(Step Int)', bad: (k) => `(Stuck ${k})`, show: (e) => `showStep ${e}` },
  tup: { ty: '(String × Int)', bad: (k) => `( "t", ${k} )`, show: (e) => `showTup ${e}` },
};
// What the success holds at the caller: its type, a value, how to show it.
const VALS = {
  list: { ty: '(List String)', v: '[ "s" ]', show: (x) => `String.join ${x} ","` },
  rec: { ty: 'Bank', v: '{ log = [ "s" ], n = 0 }', show: (x) => `String.join ${x}.log "," ++ String.fromInt ${x}.n` },
  int: { ty: 'Int', v: '7', show: (x) => `String.fromInt ${x}` },
  sum: { ty: '(Step String)', v: 'Done "d"', show: (x) => `showStepS ${x}` },
};
// The generic function's shape: its signature from (E, A) the caller's types, its subject's type.
const SHAPES = {
  genErr: { res: true, sig: 'a, Result e Int → Result e a', inst: (E, A) => [`Result ${E.ty} ${A.ty}`] },
  genOk: { res: true, sig: 'a, Result E Int → Result E a', inst: (E, A) => [`Result ${E.ty} ${A.ty}`], fixE: true },
  genBoth: { res: true, sig: 'a, Result e b → Result e a', inst: (E, A) => [`Result ${E.ty} ${A.ty}`] },
  alias: { res: true, sig: 'a, Res e Int → Res e a', inst: (E, A) => [`Res ${E.ty} ${A.ty}`] },
  may: { res: false, sig: 'a, Maybe b → Maybe a', inst: (E, A) => [`Maybe ${A.ty}`] },
};
const BODIES = {
  discard: (S) => `_ = r?\n${S.res ? 'Ok' : 'Just'} x`,
  bind: (S) => `n = r?\n${S.res ? 'Ok' : 'Just'} (keepFirst x n)`,
  inIf: (S) => `y = if True then r? else r?\n${S.res ? 'Ok' : 'Just'} (keepFirst x y)`,
  inCase: (S) => `y =\n    case r of\n        ${S.res ? 'Ok _' : 'Just _'} →\n            r?\n\n        _ →\n            r?\n${S.res ? 'Ok' : 'Just'} (keepFirst x y)`,
  twice: (S) => `_ = r?\n_ = r?\n${S.res ? 'Ok' : 'Just'} x`,
  nested: (S) => `y = (fwd r)?\n${S.res ? 'Ok' : 'Just'} (keepFirst x y)`,
};
const PLACES = ['top', 'local', 'local2', 'module'];
const ROUTES = {
  direct: (call) => call,
  viaFwd: (call) => `pass (${call})`,
  field: (call) => `({ held = ${call} }).held`,
  list: (call) => `firstOr [ ${call} ] (FAIL)`,
  lambda: (call) => `(λ⊤ → ${call}) ⊤`,
};
const CALLERS = ['bound', 'boundRev', 'direct', 'withDefault', 'andThen'];

const list = [];
const count = Number(countArg);
for (let i = 0; i < count; i++) {
  const sn = pick(Object.keys(SHAPES)), S = SHAPES[sn];
  const en = S.fixE ? 'str' : pick(Object.keys(ERRS)), E = ERRS[en];
  const an = pick(Object.keys(VALS)), A = VALS[an];
  const bn = pick(Object.keys(BODIES));
  const place = pick(PLACES);
  const rn = pick(Object.keys(ROUTES));
  const cn = pick(CALLERS.filter((c) => S.res || c !== 'andThen'));
  const T = S.inst(E, A)[0];
  const fail = S.res ? 'Err _' : 'Nothing';
  const failE = S.res ? 'Err er' : 'Nothing';
  const okC = S.res ? 'Ok' : 'Just';
  const subjTy = S.res ? (sn === 'alias' ? `Res ${E.ty} Int` : `Result ${E.ty} Int`) : 'Maybe Int';
  const sig = sn === 'genOk' ? S.sig.replaceAll('E', 'String') : S.sig;
  const fwdSig = S.res ? (sn === 'alias' ? 'Res e c → Res e c' : 'Result e c → Result e c') : 'Maybe c → Maybe c';
  const body = BODIES[bn](S);
  const fwd = `fwd : ${fwdSig}\nfwd q =\n    w = q?\n    ${okC} w\n`;
  const pass = `pass : ${fwdSig}\npass q =\n    w = q?\n    ${okC} w\n`;
  const mk = S.res ? `mk : Int → ${subjTy}\nmk k =\n    if k > 0 then Ok k else Err ${E.bad('k')}\n` : `mk : Int → Maybe Int\nmk k =\n    if k > 0 then Just k else Nothing\n`;
  // The generic function, where it lives.
  let gdecl = '', glocal = '', gname = 'applyG';
  const gtext = `applyG : ${sig}\napplyG x r =\n${ind(body, 4)}\n`;
  if (place === 'top') gdecl = gtext;
  else if (place === 'module') gname = 'Lib.applyG';
  else if (place === 'local') glocal = `applyG x r =\n${ind(body, 4)}\n`;
  else glocal = `outer =\n    applyG x r =\n${ind(body, 8)}\n    applyG\n`;
  const fname = place === 'local2' ? 'outer' : gname;
  const call = `${fname} v (mk k)`;
  const routed = ROUTES[rn](call).replace('FAIL', S.res ? `Err ${E.bad('k')}` : 'Nothing');
  const showE = S.res ? (en === 'tup' ? E.show('er') : E.show('er')) : '"none"';
  const errArm = S.res ? `Err er →\n    "err " ++ ${showE.includes('\n') ? '(' + showE + ')' : showE} ++ " " ++ ${A.show('v')}` : `Nothing →\n    "none " ++ ${A.show('v')}`;
  const okArm = `${okC} nb →\n    "ok " ++ ${A.show('nb')}`;
  let caller;
  if (cn === 'bound') caller = `r0 = ${routed}\ncase r0 of\n${ind(okArm, 4)}\n\n${ind(errArm, 4)}`;
  else if (cn === 'boundRev') caller = `r0 = ${routed}\ncase r0 of\n${ind(errArm, 4)}\n\n${ind(okArm, 4)}`;
  else if (cn === 'direct') caller = `case ${routed} of\n${ind(okArm, 4)}\n\n${ind(errArm, 4)}`;
  else if (cn === 'withDefault') caller = `r0 = ${routed}\n"wd " ++ ${A.show(`(${S.res ? 'Result' : 'Maybe'}.withDefault r0 v)`)}`;
  else caller = `r0 = Result.andThen (mk (k - 1)) λ_ → ${routed}\ncase r0 of\n${ind(okArm, 4)}\n\n${ind(errArm, 4)}`;
  const step = `step : Int → String\nstep k =\n    v = ${A.v}\n${glocal ? ind(glocal, 4) + '\n' : ''}${ind(caller, 4)}\n`;
  const common = [
    'type alias Bank =\n    log : List String\n    n : Int\n',
    'type alias Problem =\n    detail : String\n    code : Int\n',
    'type alias Res e a =\n    Result e a\n',
    'type Step a\n    = Done a\n    | Stuck Int\n',
    'showStep : Step Int → String\nshowStep s =\n    case s of\n        Done n →\n            "done" ++ String.fromInt n\n\n        Stuck n →\n            "stuck" ++ String.fromInt n\n',
    'showTup : (String × Int) → String\nshowTup ( s0, n0 ) =\n    s0 ++ String.fromInt n0\n',
    'keepFirst : a, b → a\nkeepFirst p _ =\n    p\n',
    'firstOr : List a, a → a\nfirstOr xs d =\n    case List.head xs of\n        Just h →\n            h\n\n        Nothing →\n            d\n',
    'showStepS : Step String → String\nshowStepS s =\n    case s of\n        Done t →\n            "done" ++ t\n\n        Stuck n →\n            "stuck" ++ String.fromInt n\n',
  ];
  const imports = `import List\nimport Maybe\nimport Node exposing (Program)\nimport Result\nimport String\n${place === 'module' ? 'import Lib\n' : ''}`;
  const main = 'main : Program\nmain =\n    Node.printLines (List.map [ -1, 0, 1, 3 ] step)\n';
  const src = [imports, ...common, mk, fwd, pass, gdecl, step, main].filter((x) => x).join('\n\n');
  const name = `gt${seedArg}-${i}.${sn}.${en}.${an}.${bn}.${place}.${rn}.${cn}`;
  const d = path.resolve(out, name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), src);
  if (place === 'module') fs.writeFileSync(path.join(d, 'Lib.beni'), `import String\n\n\n${sn === 'alias' ? 'type alias Res e a =\n    Result e a\n\n\n' : ''}${fwd}\n\nkeepFirst : a, b → a\nkeepFirst p _ =\n    p\n\n\npub ${gtext}`);
  list.push(d);
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(list.length);
