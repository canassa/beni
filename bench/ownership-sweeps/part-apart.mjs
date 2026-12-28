// part-apart.mjs <outdir> [filter]: issue #3300, a part of a call's answer that is not linear
// because a cell is at two places of it, one of them outside the part (ownership-kernel.md §4.4,
// *A part of a root that is not linear*, amended 2026-12-28). A function answers a ball, the world
// and the signals, and a signal holds the ball (a shallow copy, the ball itself, a deep copy, the
// ball's list alone, or nothing). Every program prints every value it keeps, so an in-place write
// that a later read sees changes a printed line. The name is
// `<outer>.<copy>.<site>.<pick>.<write>.<after>`:
//
// - `outer`: `step` runs the substep once (`one`) or three times in a fold (`fold`);
// - `copy`: what the signal holds (`copy`: `Record.copy ball`; `same`: the ball; `deep`: a copy with
//   a copy of its list; `trail`: the ball's list; `mixed`: a copy in one arm, the ball in the other;
//   `none`: no signal);
// - `site` and `pick`: a fold over the balls whose callback calls the function and answers
//   `( List.push acc b2, ww2, ss2 )` (`all`), drops the new signals (`nos`) or the new world
//   (`now`), or pushes the ball twice (`twice`); or one call on the first ball (`direct`), whose
//   ball goes into the world once (`one`) or twice (`twice`);
// - `write`: after the substeps, each ball's `x` (`x`), a push onto each ball's list (`trail`),
//   each spark's `life` (`spark`), or each signal's ball's `x` (`sigx`);
// - `after`: the world and the signals are printed (`all`), or the world alone (`nosig`).
import fs from 'fs';
import path from 'path';

const [out, filter] = [process.argv[2], process.argv[3] || ''];
if (!out) { console.error('usage: node bench/ownership-sweeps/part-apart.mjs <outdir> [filter]'); process.exit(2); }
const progs = [];
const add = (name, src) => { if (!filter || name.includes(filter)) progs.push({ name, src }); };

const head = `import Node


type alias Ball =
    x : Int
    trail : List Int


type Sig
    = Saw Ball
    | Path (List Int)


type alias World =
    n : Int
    balls : List Ball
    sparks : List { life : Int }


showBall : Ball → String
showBall b = String.fromInt b.x ++ "/" ++ String.join (List.map b.trail String.fromInt) ","


showSig : Sig → String
showSig s =
    case s of
        Saw b →
            "saw " ++ showBall b

        Path t →
            "path " ++ String.join (List.map t String.fromInt) ","


showW : World → String
showW w =
    sparks = String.join (List.map w.sparks λs → String.fromInt s.life) ","
    String.fromInt w.n ++ ": " ++ String.join (List.map w.balls showBall) " " ++ " ; " ++ sparks
`;

const copies = {
  copy: '( ball, { w | n = w.n + 1 }, List.push sigs (Saw (Record.copy ball)) )',
  same: '( ball, { w | n = w.n + 1 }, List.push sigs (Saw ball) )',
  deep: `c = Record.copy ball
    ( ball, { w | n = w.n + 1 }, List.push sigs (Saw { c | trail = List.copy ball.trail }) )`,
  trail: '( ball, { w | n = w.n + 1 }, List.push sigs (Path ball.trail) )',
  mixed: `if b.x > 1 then
        ( ball, { w | n = w.n + 1 }, List.push sigs (Saw (Record.copy ball)) )
    else
        ( ball, w, List.push sigs (Saw ball) )`,
  none: '( ball, { w | n = w.n + 1 }, sigs )',
};
const folds = {
  all: '( List.push acc b2, ww2, ss2 )',
  nos: '( List.push acc b2, ww2, ss )',
  now: '( List.push acc b2, ww, ss2 )',
  twice: '( List.push (List.push acc b2) b2, ww2, ss2 )',
};
const directs = { one: '[ b2, …rest ]', twice: '[ b2, b2, …rest ]' };
const sites = [];
for (const [pn, pick] of Object.entries(folds))
  sites.push([`fold.${pn}`, `substep : World, List Sig → World × List Sig
substep w sigs =
    moved = List.map w.balls λb → Record.copy b
    ( balls, w2, sigs2 ) =
        List.foldl moved ( [], w, sigs ) λb ( acc, ww, ss ) →
            ( b2, ww2, ss2 ) = cross ww ss b
            ${pick}
    ( { w2 | balls = balls }, sigs2 )`]);
for (const [pn, pick] of Object.entries(directs))
  sites.push([`direct.${pn}`, `substep : World, List Sig → World × List Sig
substep w sigs =
    case w.balls of
        [ b, …rest ] →
            ( b2, w2, sigs2 ) = cross w sigs (Record.copy b)
            ( { w2 | balls = ${pick} }, sigs2 )

        [] →
            ( w, sigs )`]);
const outers = {
  one: 'substep w0 []',
  fold: 'List.foldl (List.range 1 3) ( w0, [] ) λ_ ( wa, sa ) → substep wa sa',
};
const writes = {
  x: '( { w | balls = List.map w.balls λb → { b | x = b.x * 10 } }, sigs )',
  trail: '( { w | balls = List.map w.balls λb → { b | trail = List.push b.trail 9 } }, sigs )',
  spark: '( { w | sparks = List.map w.sparks λs → { s | life = s.life - 1 } }, sigs )',
  sigx: `sigs2 = List.map sigs λs →
        case s of
            Saw b →
                Saw { b | x = 0 }

            Path t →
                Path t
    ( w, sigs2 )`,
};
const afters = {
  all: 'showW w ++ " | " ++ String.join (List.map sigs showSig) " "',
  nosig: 'showW w',
};
for (const [on, outer] of Object.entries(outers))
  for (const [cn, copy] of Object.entries(copies))
    for (const [sn, site] of sites)
      for (const [wn, write] of Object.entries(writes))
        for (const [an, after] of Object.entries(afters))
          add(`${on}.${cn}.${sn}.${wn}.${an}`, `${head}

cross : World, List Sig, Ball → Ball × World × List Sig
cross w sigs b =
    ball = { b | x = b.x + 1 }
    ${copy}


${site}


step : World → World × List Sig
step w0 =
    ( w, sigs ) = ${outer}
    ${write}


main : Node.Program
main =
    ( w, sigs ) = step { n = 0, balls = [ { x = 1, trail = [ 7 ] }, { x = 2, trail = [] } ], sparks = [ { life = 3 }, { life = 5 } ] }
    Node.print (${after})
`);

const list = [];
for (const p of progs) {
  const d = path.join(out, p.name);
  fs.mkdirSync(d, { recursive: true });
  fs.writeFileSync(path.join(d, 'Main.beni'), p.src);
  list.push(d);
}
fs.mkdirSync(out, { recursive: true });
fs.writeFileSync(path.join(out, 'LIST'), list.join('\n') + '\n');
console.log(`${progs.length} programs in ${out}`);
