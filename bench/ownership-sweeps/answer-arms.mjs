// answer-arms.mjs <outdir> [filter]: a generator for a callee's answers (kernel §6 rule 7, *A callee's
// answers*, #3084). A callee answers a `Result` or a `Maybe` and writes the record it is handed (a push of
// its `log`) somewhere in its body: before a `?`, between two, after the last, in its answer, in an arm of a
// `case` that answers the success or the failure, before that `case`, in an arm whose answer is an `if` or
// a call that can answer either, with a `?` in its scrutinee, or beside a local function or a lambda bound
// after the `?`. A caller matches its answer and writes, reads or answers the record it handed in the
// failure arm (or in the success arm, or in a wildcard arm), directly, through a bound name, or through
// `withDefault`. A run that answers the failure and wrote the record before is live: the failure arm sees
// the push. Programs are `<answer>.<body>.<caller>/Main.beni`; a body whose name ends in `Live` writes on
// some run that answers the failure. See bench/ownership-sweeps/README.md.
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/answer-arms.mjs <outdir> [filter]'); process.exit(2); }
const ind = (s, n) => s.split('\n').map((l) => (l ? ' '.repeat(n) + l : l)).join('\n');
const fn = (name, sig, params, body) => `${name} : ${sig}\n${name} ${params} =\n${ind(body, 4)}\n`;

const ANSWERS = {
  res: { ty: (a) => `Result String ${a}`, S: 'Ok', F: 'Err "f"', SP: (x) => `Ok ${x}`, FP: 'Err p', fv: 'p', mod: 'Result',
    chk: 'if k > 0 then Ok k else Err "bad"' },
  may: { ty: (a) => `Maybe ${a}`, S: 'Just', F: 'Nothing', SP: (x) => `Just ${x}`, FP: 'Nothing', fv: '"none"', mod: 'Maybe',
    chk: 'if k > 0 then Just k else Nothing' },
};

const W = (b) => `{ ${b} | log = List.push ${b}.log "w" }`;
const caseOf = (A, scrut, fail, succ) => `case ${scrut} of\n    ${A.FP.replace('p', '_')} →\n${ind(fail, 8)}\n\n    ${A.SP('a')} →\n${ind(succ, 8)}`;

// Bodies of `apply bank k`, given the answer kind.
const BODIES = {
  q1PreLive: (A) => `b2 = ${W('bank')}\na = (chk k)?\n${A.S} { b2 | n = a }`,
  q1Post: (A) => `a = (chk k)?\nb2 = ${W('bank')}\n${A.S} { b2 | n = a }`,
  q1Tail: (A) => `a = (chk k)?\n${A.S} { bank | log = List.push bank.log "w", n = a }`,
  q2MidLive: (A) => `a = (chk k)?\nb2 = ${W('bank')}\nc = (chk (k - 5))?\n${A.S} { b2 | n = a + c }`,
  q2Post: (A) => `a = (chk k)?\nc = (chk (k - 5))?\nb2 = ${W('bank')}\n${A.S} { b2 | n = a + c }`,
  q1Stmt: (A) => `a = (chk k)?\nb2 = ${W('bank')}\nb3 = { b2 | n = a }\n${A.S} b3`,
  cArm: (A) => caseOf(A, 'chk k', A.F, `${A.S} { bank | log = List.push bank.log "w", n = a }`),
  cPreLive: (A) => `b2 = ${W('bank')}\n` + caseOf(A, 'chk k', A.F, `${A.S} { b2 | n = a }`),
  cIf: (A) => caseOf(A, 'chk k', A.F, `if a > 5 then ${A.F} else ${A.S} { bank | log = List.push bank.log "w", n = a }`),
  cIfLive: (A) => caseOf(A, 'chk k', A.F, `b2 = ${W('bank')}\nif a > 5 then ${A.F} else ${A.S} { b2 | n = a }`),
  cAnyLive: (A) => caseOf(A, 'chk k', A.F, `wrap ${W('bank')} a`),
  cQ: (A) => caseOf(A, 'chk k', A.F, `c = (chk (a - 5))?\n${A.S} { bank | log = List.push bank.log "w", n = c }`),
  cQLive: (A) => caseOf(A, 'chk k', A.F, `b2 = ${W('bank')}\nc = (chk (a - 5))?\n${A.S} { b2 | n = c }`),
  scrutQ: (A) => `case (chk k)? > 5 of\n    True →\n        ${A.F}\n\n    False →\n        ${A.S} ${W('bank')}`,
  scrutQLive: (A) => `case (chk (List.length (List.push bank.log "w") - 1 + k))? > 5 of\n    True →\n        ${A.F}\n\n    False →\n        ${A.S} bank`,
  localFn: (A) => `a = (chk k)?\npush2 y = List.push bank.log y\n${A.S} { bank | log = push2 "w", n = a }`,
  lambda: (A) => `a = (chk k)?\nf = λy → List.push bank.log y\n${A.S} { bank | log = f "w", n = a }`,
  failArmLive: (A) => caseOf(A, 'chk k', `wrap ${W('bank')} 9`, `${A.S} { bank | n = a }`),
};

// Callers `step bank k`.
const CALLERS = {
  write: (A) => `case apply bank k of\n    ${A.SP('nb')} →\n        nb\n\n    ${A.FP} →\n        { bank | log = List.push bank.log ${A.fv} }`,
  read: (A) => `case apply bank k of\n    ${A.SP('nb')} →\n        nb\n\n    ${A.FP.replace('p', '_')} →\n        bank`,
  bound: (A) => `r = apply bank k\ncase r of\n    ${A.SP('nb')} →\n        nb\n\n    ${A.FP} →\n        { bank | log = List.push bank.log ${A.fv} }`,
  succReads: (A) => `case apply bank k of\n    ${A.SP('nb')} →\n        { nb | n = List.length bank.log }\n\n    ${A.FP.replace('p', '_')} →\n        bank`,
  wild: (A) => `case apply bank k of\n    ${A.SP('nb')} →\n        nb\n\n    _ →\n        bank`,
  withDef: (A) => `${A.mod}.withDefault (apply bank k) bank`,
};

function gen(ans, body, caller) {
  const A = ANSWERS[ans];
  return [
    'import List\nimport Maybe\nimport Node exposing (Program)\nimport Result\nimport String\n',
    'type alias Bank =\n    log : List String\n    n : Int\n',
    fn('chk', `Int → ${A.ty('Int')}`, 'k', A.chk),
    fn('wrap', `Bank, Int → ${A.ty('Bank')}`, 'b a', `if a > 5 then ${A.F} else ${A.S} b`),
    fn('fresh', '⊤ → Bank', '_', '{ log = [ "s" ], n = 0 }'),
    fn('show', 'Bank → String', 'b', 'String.join b.log "," ++ " " ++ String.fromInt b.n'),
    fn('apply', `Bank, Int → ${A.ty('Bank')}`, 'bank k', BODIES[body](A)),
    fn('step', 'Bank, Int → Bank', 'bank k', CALLERS[caller](A)),
    'main : Program\nmain =\n    Node.printLines (List.map [ 3, -1, 9 ] λk → show (step (fresh ⊤) k))\n',
  ].join('\n\n');
}

fs.mkdirSync(out, { recursive: true });
const list = [];
for (const ans of Object.keys(ANSWERS)) for (const body of Object.keys(BODIES)) for (const caller of Object.keys(CALLERS)) {
  const name = `${ans}.${body}.${caller}`;
  if (filter && !name.includes(filter)) continue;
  const d = path.join(out, name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), gen(ans, body, caller));
  list.push(path.resolve(d));
}
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${list.length} programs`);
