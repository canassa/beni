## 2026-12-26 15:47 CET — The sweep harness judges every program

**What I did** (#3237, lane fix395). The four gaps of `bench/ownership-sweeps/` that round set S found:

- `normal-form.mjs` holds the page normal form `oracle.mjs` used. Each step now keeps its own console lines, and
  only the DOM carries over from the step before. The old form printed a step that logged nothing and changed
  nothing as the whole step before, console included. `judge.mjs` is new in the folder: it is blindSA's
  `judge.mjs` and `lcheck2.mjs` in one, on that form. On the 16 SUBSET-FAILs of blindSA's sweep 3 outside the
  eager-arm and `browser-tea` groups (15 gen-sa pages and one fixture mutant), made again by blindSA's own
  generator, 12 are now `CONSOLEONLY`. Four stay: the three gen-sa pages log values the reference never logs at
  that step (FAULT 1, a hidden arm's `For` rows), and the mutant is a real finding (#3238).
- `oracle.mjs` judges `BOTHFAIL`, `TIMEOUT` and `SLOW` programs too. A failed run is compared by its output, the
  step it failed in and its error. FAULT 1's `todo.live` and `cross-module-todo.live` are `DIFF exit`, and its six
  hangs are `DIFF timeout`. The streams are read apart, as `run.mjs` reads them.
- `run.mjs` gives every build a budget (10 s; 300 s for a program with a `HUGE` file). A program with a build
  over it is `SLOW <leg>-build <ms>ms <what its legs found>`; its legs are still judged, and a build is stopped
  only at 120 s. FAULT 2's five slow pages are `SLOW` (their plain builds took 10 to 70 s on a loaded
  azathoth). The dead twin (312 ms) and `scale-red-mh0` (4 s) are `SAME`.
- `gen/` keeps the blind rounds' reused generators with one integer source, `gen/prng.mjs`. The old float LCG
  gave 141, 153 and 166 distinct programs of 300 (gen-mw, gen-upd, rf on one seed), and gen-ra 264 of 600. Every tally
  counts lines and distinct programs (`distinct.mjs`).

**What I learned.** A normal form that carries anything over from the step before must carry only what the
driver said it carries over (the DOM), never what the step did (its console). A pass verdict also needs a
reason to be one: `BOTHFAIL` and `TIMEOUT` were passes only because no judge looked at them. blindSA said the
`helper2` mutant was a normal-form artifact. The raw transcript says it is not one: read the raw run before you
call a SUBSET-FAIL an artifact.
