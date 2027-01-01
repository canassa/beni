# Ownership sweeps

The systematic generators of small beni programs, and one runner that judges a checker on them. Four were
written while ownership checker v2 was built. Each one sweeps one corner where v2 had soundness holes. The
last four, `function-values.mjs`, `wider-functions.mjs`, `answers-beside.mjs` and `aliased-arguments.mjs`,
were written for research report 112 (below). Report
111's prototype of the checker never ran them. The first time it did, they found 153 programs that it
accepts and that then read a list after an in-place write (below).

## Use

```sh
node bench/ownership-sweeps/folds-callbacks.mjs /path/to/out/folds        # writes the programs and out/folds/LIST
node bench/ownership-sweeps/run.mjs --beni=zig-out/safe/bin/beni --jobs=16 --tmp=/path/on/disk /path/to/out/folds
```

- The runner builds each program twice: plain (the build users get, which edits in place what the checker
  accepted) and with `--records-in-place --sanitize-lists` (every write the checker accepts is checked as it
  runs). It runs both outputs and compares them. Results go to `<outdir>.txt` (`<outdir>.<tag>.txt` with
  `--tag`, `<outdir>.<mode>.txt` for another mode), one line per program. A rerun skips the programs that already have
  a line.
- Since 2026-12-23 every build edits each accepted list write's own array (`backend.md` §4, amended
  2026-12-23, item 3), so the plain build is the in-place one and `--mode=inplace` and `--lists-in-place` are
  gone. `--mode=both` builds the plain and the sanitised build, and a program that passes is built under
  `--release` as well, whose run is compared with the plain run: the release optimiser is inside the oracle
  (research report 141). Under `--sanitize-lists`, an identity compare (`Js.same`) outside core whose answer
  an in-place write would change traps as well.
- `corpus.mjs <outdir>` writes the corpus's programs as a sweep: `run/`, the `browser/` pages,
  `browser/inline/`, `browser/prerender/` (compared by the pages the build writes) and, to list their
  faults, `browser/dom/`, `browser/managed/` and `browser/tea/`. A fixture with a `release-expected` gets a file
  `RELEASE-OWN` (its release run differs from its development run on purpose, and the corpus compares it with
  that file), and one with a `sanitize-lists-crash` a file `FALSE-WORD` (a negative control of the sanitiser:
  its platform's words are false on purpose).
- Two files in a program's directory change how `run.mjs` reads it. `FALSE-WORD`: a `TRAP` or `DIFF` is
  `FALSEWORD <verdict>`, no fault, because platform words are trusted (the owner, 2026-12-25, #3166) and the
  program's platform states a false one on purpose (`worded-bodies.mjs`'s `unjudged` rows, the corpus's
  sanitiser controls). `RELEASE-OWN`: the release runs (`pr`, `rsh`, `rshc`) are not judged against the
  development run when they differ from it, and the line ends with `rip=own`.
- A program with a `PLATFORM` file is built for the platform it names (a directory below the repository root; a relative path may leave it), and one with a `steps` file is run as a page: `tests/browser/driver.mjs` drives it under happy-dom, and its transcript is the output.
- A generator takes an optional second argument, a filter: only the programs whose name contains it.
- Use a ReleaseSafe or ReleaseFast beni. A Debug one is several times slower. Point `--tmp` at a disk, not a
  RAM file system: each program writes two builds.
- **The fifth leg (`--mode=both`) builds on the real `platforms/<name>`.** A blind round that judges pages on a copy of `browser-inline` (its `"lists"` key removed, so the plain build copies) needs no script of its own: the leg replaces the copy by the real platform whose name the copy's `beni.json` carries. `corpus.mjs` names the sweep directory of a project directory `X/` that sits beside `X.beni` `X-dir`.
- `--shard=K/N` judges only the programs at positions K, K+N, K+2N, … of the LIST (from 0). N runs with K = 0
  to N-1 judge each program one time.

## Sweeps on GitHub's runners

A sweep of many thousands of programs runs on GitHub's hosted runners, not on the local machines:
`.github/workflows/sweep.yml`. One job builds beni at a commit. Then up to 20 jobs (4 CPUs each) run one
script, each on its shard, and a last job puts their outputs into one artifact, `sweep`.

1. **Put the generator and the script on a throwaway branch** `sweep/<lane>`. Commit only the generator and
   the script: the script makes the programs in the job. Never commit generated programs.

   ```sh
   git switch -c sweep/<lane> origin/master
   git add sweep/gen.mjs sweep/run.sh && git commit -m "sweep: <lane>"
   git push origin sweep/<lane>
   ```

2. **The script.** It runs one time in each shard, inside `nix develop` of the commit's `flake.nix`, with the
   dispatched ref's root as its working directory. A `.mjs` or `.js` script runs with `node`, any other with
   `bash -eo pipefail`, so a command that fails fails the shard. It gets these variables:

   | Variable | Value |
   |---|---|
   | `SHARD`, `SHARDS` | this shard (0 to `SHARDS`-1) and the number of shards |
   | `BENI_SAFE` | the self-hosted ReleaseSafe beni of the commit, as the gates install it |
   | `BENI_FAST` | the LLVM ReleaseFast beni of the commit (only with `-f fast=true`, else empty) |
   | `BENI_REF` | a ReleaseSafe beni of the commit that carries `browser-reference`, for `oracle.mjs --ref` (only with `-f reference=true`, else empty) |
   | `BENI_SRC` | a checkout of the commit: its `bench/`, `core/`, `tests/browser/` and the rest |
   | `OUT` | an empty directory; everything in it is uploaded |
   | `RUNNER_TEMP` | a scratch directory on the runner's disk |

   For example, a generator and this folder's runner (start a bash script with `set -euo pipefail`):

   ```sh
   set -euo pipefail
   node sweep/gen.mjs "$RUNNER_TEMP/progs" > /dev/null
   node "$BENI_SRC/bench/ownership-sweeps/run.mjs" --beni="$BENI_SAFE" \
     --jobs="$(nproc)" --tmp="$RUNNER_TEMP/tmp" --shard="$SHARD/$SHARDS" "$RUNNER_TEMP/progs"
   sed "s#^$RUNNER_TEMP/progs/##" "$RUNNER_TEMP/progs.txt" | sort > "$OUT/verdicts.txt"
   ```

   Do not build a beni in the script: the build job has made each of them once. To build one by hand under
   a prefix of its own, use `zorg build -Doptimize=ReleaseSafe -Dplatform=tests/platforms/reference -p <dir>`
   (it installs `<dir>/bin/beni`). `zorg build beni-fmt-check -p <dir>` fails with `FileNotFound`: its
   format check runs `zig-out/safe/bin/beni` of the source tree, and only `-Dharness-prefix=<dir>` (the
   same absolute path) moves it there.

   A `run.mjs` older than `--shard` cuts the LIST itself by the same rule:
   `awk -v k="$SHARD" -v n="$SHARDS" '(NR - 1) % n == k'`. The script stops after 330 minutes.

3. **Dispatch** it. `commit` is a full SHA of a pushed commit (the job fetches it from GitHub). `args` is split
   at spaces and given to the script. A second dispatch on one branch waits for the first; a third one replaces
   the waiting second one.

   ```sh
   gh workflow run sweep.yml --ref sweep/<lane> -f commit=$(git rev-parse <commit>) \
     -f script=sweep/run.sh -f shards=20 -f args="" -f fast=false -f reference=false
   ```

4. **Find and watch the run.**

   ```sh
   gh run list --workflow sweep.yml --branch sweep/<lane> --limit 1
   gh run watch <run-id> --exit-status
   ```

5. **Download** the merged artifact. `sweep/shard-<K>/out/` is shard K's `OUT`, and `sweep/shard-<K>/meta.txt`
   has its exit code and wall time.

   ```sh
   gh run download <run-id> --name sweep --dir <dir>
   cat <dir>/shard-*/out/verdicts.txt | sort > verdicts.txt
   ```

6. **Delete the branch** when the run is done: `git push origin --delete sweep/<lane>`. Never force-push.

Do not time anything on these runners: their speed varies from job to job (4 times in the proof run of #3060).
They are for verdicts. Judge a `TIMEOUT` or a `SLOW` again on a local machine.

## Verdicts

A sweep has three judges. `run.mjs` compares the builds of one compiler with each other. `oracle.mjs`
compares the plain build with a build that copies every value it writes. `judge.mjs` reads the pages that
`oracle.mjs` judged `DIFF` again, by their console. A program has a fault when any of the three gives it a
verdict in bold.

### `run.mjs`

| Verdict | Meaning | A fault? |
|---|---|---|
| `SAME` | the checker accepts, and every leg prints what the plain build prints | no; `oracle.mjs` judges it again |
| `REFUSED <code> <file:line:col>` | the checker refuses: the code and the start of its first refusal (below, *How a build is read*) | no; a refusal of a `dead` twin is a precision loss |
| `REFUSED <code> plain=accepted` | (a platform other than `node`) the plain build is accepted and only the `--records-in-place --sanitize-lists` build refuses: the plain run is not compared here, and `oracle.mjs` judges it; the release and shipped legs are still judged against it | no; `oracle.mjs` judges it |
| `… norec` | (any verdict, `node` only) the plain build is accepted and only the `--records-in-place --sanitize-lists` build refuses, so the plain run is judged against a copying build's run (`copynode`, as `oracle.mjs` makes it) | as the verdict it follows |
| `LIMIT` | the checker stops at a limit (an `ownership_limit` error). When only the sanitised build stops, the release and shipped legs are still judged against the plain run, and `oracle.mjs` judges the plain run | no |
| `PLAINFAIL` | the generated program does not build, and no error of the plain build is a refusal or a limit of the checker | no: a fault of the generator, not of the checker |
| `BOTHFAIL` | both runs fail on the program's own defect (`Debug.todo`, a defect's crash screen), the same way, after the same output | no; `oracle.mjs` judges it again: the reference must fail the same way |
| `TIMEOUT <leg>` | a run reached its 20 s: `plain`, `checked` (the sanitised run) or `copy` | no; `oracle.mjs` judges it again. Judge it again on a quiet machine |
| **`SLOW <leg>-build <ms>ms <verdict>`** | a build took longer than its budget (below); what the legs found follows. A fault they found comes first instead: `<fault> slow=<leg>-build <ms>ms`. `SLOW <leg>-build stopped at <ms>ms`: the build reached its stop limit, and nothing after it was judged | **yes**: a build-time fault, though no output is wrong |
| **`RIPHANG`**, **`SHHANG`**, **`SHWHANG`**, **`RSHHANG`** | (`--mode=both`) the release or shipped run reached its 20 s, and the plain development run took less than 10 s: that build hangs | **yes** |
| **`TRAP`** | the checker accepts, and the sanitised build throws: a stale read | **yes, a soundness hole** |
| **`DIFF`** | the checker accepts, and the output differs | **yes, a soundness hole** |
| **`RIPTRAP`**, **`RIPDIFF`** | (`--mode=both`) every other leg passes, and the release run throws or prints another output than the plain development run (a page in the normal form, which leaves out the body from the step that threw on: only the development build draws a crash screen) | **yes, a soundness hole** |
| **`SHTRAP`**, **`SHDIFF`**, **`SHWTRAP`**, **`SHWDIFF`**, **`RSHTRAP`**, **`RSHDIFF`** | (`--mode=both`, a platform whose chain writes records in place) every other leg passes, and the build users get (the real `platforms/<name>`, never a copy; no flag; with a cache cold (`SH`) and warm (`SHW`), and under `--release` with the cache and without (`RSH`)) throws or prints another output than the plain development run (which the release run already matched). `SHFAIL`, `SHWFAIL`, `RSHFAIL`: that build fails where the checked ones passed | **yes, a soundness hole** |
| **`CRASH`** | the compiler fails (`CRASH plain <code>`, `CRASH <code>`; with a diagnostic, its code and position: an `internal` error, or a sanitised build that fails with an error that is no refusal of the checker, as a `prerender_failed` whose run trapped), or a run of an accepted program stops on an error JavaScript raises itself (`CRASH run <leg> <error>`: a `ReferenceError`, `TypeError`, `SyntaxError`); `RIPCRASH`: the release build stops with `INTERNAL ERROR`, panics or dies (`RIPCRASH <code>`) | **yes** |
| `FALSEWORD <verdict>` | a program with a file `FALSE-WORD` (above) traps or differs, as its false platform word makes it | no |
| `… rip=own` | a program with a file `RELEASE-OWN` (above) whose release run differs from its development run | no |
| `… rip=PLAINFAIL`, `… sh=TIMEOUT`, … | a later leg could not be judged: its build fails as a build (exit 1, no panic) where the plain one passed, or its run reached its time limit while the plain run took 10 s or more | no |

`IPTRAP` and `IPDIFF` were the verdicts of `--mode=inplace`, which went on 2026-12-23.

**How a build is read.** Every build whose diagnostics a script reads (`run.mjs`'s plain, sanitised, copying and
release builds, and `row-words.mjs`'s) has `--diagnostics=json`, and the scripts read codes and positions from
that array (`diagnostics.mjs`), never from the text of a message, which changes
when a message is made easier to read (#3302 changed every ownership message, and every refusal was then
`PLAINFAIL` until #3308). A refusal is an error whose code is one of the checker's (`refusalCodes`:
`list_still_used`, `record_still_used`, `top_level_list_changed`, `false_ownership_word`, …), a limit an
`ownership_limit` error. When the plain build fails with a refusal or a limit, the sanitised build is judged,
and its verdict is `LIMIT` or `REFUSED <code> <file:line:col>` (its first refusal); a sanitised build that fails
with no refusal, or with an `internal` error, is `CRASH <code> <file:line:col>`, and so is a plain build with an
`internal` error (`CRASH plain …`). Any other failure of the plain build is `PLAINFAIL`. A panic is no
diagnostic, and is still read from the text (`panic:`). A new code of the checker goes into `refusalCodes`.

**Build time.** Every build has a budget: `--budget` seconds (10 by default, set for the ReleaseSafe beni the
sweeps use; give a smaller one to a ReleaseFast beni). A program with a build over its budget is `SLOW`, unless
its legs find a fault, which then comes first (`… slow=<leg>-build <ms>ms`). Its legs are still judged: a build is stopped only at 120 s (or at its budget,
when that is larger). A program that its generator makes huge on purpose (thousands of
lines, a scale series) has a file `HUGE` in its directory, and its budget and stop limit are `--huge-budget`
(300 s by default; `gen/rf3.mjs` and `gen/rp2.mjs` write the file with `HUGE=1`).
Nothing else tells the two apart: a page of 500 lines is not huge, and a minute to build it is a fault. The
slowest build of each program goes to `<results>.ms` (`<program> <ms> <leg>`). Times on GitHub's runners vary,
so judge a `SLOW` again on a quiet machine before you report it: a rerun skips a program that has a line, so
write the `SLOW` programs to the `LIST` of a new directory (a `LIST` may hold absolute paths) and judge that one.
On the proof sweep of #3237 (1 590 programs), the median slowest build was 0.35 s and the 99th percentile 3.2 s;
the three `SLOW` pages took 7 s, 20 s and 25 s to build on azathoth (ReleaseSafe), and the slowest spends 10.9 s of
its 11 s ReleaseFast build in `emit` (`--self-profile`): blindSA's FAULT 2, the slow emit of pages that show many pieces.

### `oracle.mjs`

```sh
node bench/ownership-sweeps/oracle.mjs --beni=<beni> --ref=<beni built with -Dplatform=tests/platforms/reference> \
  --jobs=16 --tmp=<dir> [--huge-budget=<s>] <outdir> <outdir>.both.txt > oracle.txt
```

It judges each program whose `run.mjs` verdict is `SAME`, `BOTHFAIL`, `TIMEOUT`, `SLOW`, `LIMIT` or
`REFUSED <code> plain=accepted`: for the last two, the plain build was accepted and only the sanitised build
stopped, so the plain run has no other judge. A node program is
built on `copynode`, the `node` platform with `"copyingOracle": true`; a page on `tests/platforms/reference`
(`browser-reference`, only in a beni built with that toy platform: `--ref`). Pages are compared in the normal
form of `browser-reference.md` §7.3 (`normal-form.mjs`): each step keeps its own console lines, a DOM that did
not change is the DOM printed last, a control's `.value`, `.checked` and `.selection` and the focus are kept,
a `style` is the declaration happy-dom parses from it (`margin:0 auto` and `margin: 0px auto` are one), and from
the step at which the page threw on, the body is not compared, only the `(threw: …)` line (§7.4: the crash
screen is each side's own). A
console message that holds a newline is one entry with the lines after it, unless such a line itself starts
with `console.<level>: ` or is a whole `(…)`: the transcript cannot tell that line from a console line or a
note of the driver, so a page that logs such a message fewer times than the reference can be `PAGEDIFF`. A
`PAGEDIFF` is read before it is reported. A failed run is compared by what it printed, the step it failed in and
its error (class and message), without where it failed in its own build.

| Verdict | Meaning | A fault? |
|---|---|---|
| `SAME` | both runs end with exit 0 and print the same | no |
| `BOTHFAIL` | both runs fail with the same exit code, after the same output, in the same step, with the same error | no |
| **`DIFF output`** | both runs end, and print differently (the two outputs are in `<tmp>/<name>.diff`) | **yes**, unless `judge.mjs` says `CONSOLEONLY` |
| **`DIFF exit`** | one run fails and the other does not, or they end with other exit codes | **yes** |
| **`DIFF failure`** | both fail, and differently: another step, another error, or other output before it | **yes** |
| **`DIFF timeout`** | the plain run reached its 20 s, and the reference's did not | **yes** (judge it again on a quiet machine) |
| `TIMEOUT` | both runs reached their time limit | no |
| `ORACLETIMEOUT`, `ORACLEFAIL` | the reference's run reached its time limit, or its build fails | no: no verdict on the checker |
| `PLAINFAIL` | the plain build fails, or reaches its time limit (120 s; `--huge-budget` for a `HUGE` program) | no; `run.mjs` judged that build |
| `NOORACLE` | a page, and no `--ref`; a page on a chain whose lowering is `browser`'s `dom` (`browser`, `browser-tea`: it copies every write, so its plain build is a copying build already); a page on a platform that is neither `browser-inline` (or a copy that carries its name) nor a layer on it with no module of its own (`browser-reference` has `browser-inline`'s names only); a corpus page `tests/corpus/browser/inline/no-oracle.txt` leaves out (`corpus.mjs` writes its reason to `NOORACLE`, and the log patterns of the file to `ORACLE-LOG`, whose lines the oracle leaves out); or no page, with a `PLATFORM` of its own or `PRERENDER` (no copying build of those here) | no |

### `judge.mjs`

```sh
node bench/ownership-sweeps/judge.mjs <tmp of oracle.mjs> > judge.txt
```

It reads each `.diff` that `oracle.mjs` wrote. The in-place build may run a statement or a `Debug.log` fewer
times than the copying reference (the rule is "at most once per pass"), so most `DIFF output` pages differ
in their console only.

| Verdict | Meaning | A fault? |
|---|---|---|
| `CONSOLEONLY` | the pages are the same, and at each step the plain run logs a part of what the reference logs in that step (lines counted with their repeats) | no |
| **`SUBSET-FAIL step <k>`** | at step k (0 is the first heading) the plain run logs a line that the reference does not log in that step: a stale or an invented value | **yes** |
| **`PAGEDIFF`** | the pages differ with the console set aside | **yes** |
| `EXIT plain=<a> oracle=<b>`, `NODE` | a `DIFF` of another kind, or of a node program: read the `.diff` | as `oracle.mjs` says |
| `… fresh-missed step <k>` | at step k the reference logs a line that it did not log at step k-1 (a new value), and the plain run does not log it | no, a lead: a statement whose markup did not refresh need not run again |

Until 2026-12-26 the normal form printed a step that logged nothing and changed nothing as the whole step
before it, console included. A page that logged less than the reference then seemed to log stale values, so a
reader of that form gave false `SUBSET-FAIL`s (#3237).

### Tallies

Each judge ends with a tally by verdict (`run.mjs`: also by verdict and twin) that gives two counts: the lines,
and the distinct programs among them. Two programs are one when every file of their directories is the same
(`distinct.mjs`). Report the distinct count: a generator can write one program under two names.

The last part of a program's name is its twin kind:

- `live` and `kept`: the program reads the written list, or something that holds it, after the write. An
  in-place write is wrong, so the checker must refuse or print the same.
- `dead` and `none`: nothing reads it after the write. These programs are safe, and a refusal of one is a
  precision loss.

## The generators

| File | Programs | Corner |
|---|---:|---|
| `gen/` | by count and seed | the seeded random generators of the blind rounds that later rounds run again, kept here with one random source, `gen/prng.mjs` (mulberry32 on `Math.imul`): `gen-sa.mjs` (pages over a chain of modules, on `browser-inline`, `browser`, `browser-tea` or `ssr`), `gen-eager.mjs` (eager arms holding `For` rows), `gen-mw.mjs` (in-place writes of the model read through view lets), `gen-ra.mjs` (markup whose scopes reuse names), `gen-node.mjs` (node programs whose scopes reuse names), `gen-nest3.mjs` (lets in nested arms), `gen-upd.mjs` (random `update` arms), `vs3.mjs` (view-level lets and statements), `rf.mjs` and `rf3.mjs` (node programs over every holder), `rp.mjs` and `rp2.mjs` (pages of chains of writes). Each takes `<out> [count] [seed]`, then its own knobs (its header). Most of their earlier copies stepped a float LCG whose product passed 2⁵³, so they cycled: for one seed, 300 programs of gen-mw were 141 distinct ones (#3237) |
| `recursive-levels.mjs` | 16 131 | reads across recursive types: shape (one type, a cycle with a middle type, two or three types, a generic instantiated recursively, list, tuple and record holders inside the cycle) × holder (local, parameter, call result, capture, fold accumulator, field) × reader (point, deep, walker, call that returns a part, rest view) × live/dead |
| `folds-callbacks.mjs` | 30 300 | folds and callbacks: fold kind (`List.foldl`/`foldr`, hand-written tail and non-tail folds and loops, `Dict` folds, nested folds, `List.map`/`indexedMap`/`filter`, `Maybe.map`/`andThen`) × accumulator shape and edit × what the callback does (push, keep in `Task.soon`/`spawn`, a view, a `Ref`, hand it on, capture it) × callback origin (lambda, top-level, partial application, a generic call, a composition) × live/kept/dead |
| `callbacks-keep.mjs` | 720 | a function hands a value to a callback that its caller gives, then edits the value in place, while the callback kept it |
| `handed-back.mjs` | 2 592 | a callee runs a callback that writes what it captures, then hands it back (directly, in a record, tuple or `Maybe`, through `ident`), and the caller runs it again or passes it on |
| `function-values.mjs` | 1 960 | the ways a function value travels: carrier (compositions two and three deep, a type variable, a record, a tuple, a list, a `Maybe`, a cell, one of two functions, partial application, a function that answers the callback, a callback that answers a callback, a fold in a callback, mutual recursion, a local function that calls itself, hands itself on, or is called before it is bound) × runner (one call, two calls, two runs on one list, `List.foldl`, a hand-written fold, a nested fold, `List.map`) × act (write the handed list, write and keep it, hand a captured list to a captured writer, answer a captured list, answer the handed list) × live/dead |
| `wider-functions.mjs` | 354 | a function value whose type and its holder's type are two readings of one type: a function over a type variable (`a → a`, `List a → List a`, `x, a → a`; top-level, local, lambda) × holder (a parameter of a concrete type, run one time, two times or by a fold; a parameter of a type variable) × shape (a list of lists, a list of lists of lists, a pair, a record, a `Maybe`) × how the innermost list of the answer is written (`List.update`, or through a pattern) × live/dead |
| `answers-beside.mjs` | 240 | two sources of one result that can be one cell: callee (a pair of the answer of a function and the argument, of two calls, of two functions; a record; the elements of a list; through one more function; one level down; over a type variable; a handed function that makes the pair with a captured function; the elements of a list from two parts of one answer, from two functions and two arguments, or from two calls of one function) × what the function answers (its parameter, a new list, a captured list) × what the caller does with the two parts (both into one list and a write of one element; a write of one and a read of the other). Four callees have no function: the argument has one list at two places |
| `aliased-arguments.mjs` | 5 160 | one list at two places of what a call takes: how (two arguments; two items of a tuple, a record or a list; a local; a projection; an element of a list and an argument; a tuple that is one of several values; a tuple ten levels down; the control, two lists that are apart) × the callee's result (a pair, a swapped pair, a record, a `Maybe` and a list, a list, `List.append`, a spread, a list of lists) × the function between an input and a part (none; one or two functions that answer their parameter, a new list, or a captured list) × what the caller does (a write of one part and a read of the other, of the argument, or of nothing) |
| `blind2.mjs` | 1 202 | research report 114, a second blind test of first-order values: one list at two places of 19 shapes × 14 makers; a pipe `x ▷ e` whose callee or receiver writes; one list twice in the deep level of four recursive types; callbacks of `core/` that write an element; answers of `core/` made from a list. Its faults and their safe twins are in `blind2-faults/` |
| `blind3.mjs` | 417 | research report 115, a third blind test: one fresh list that reaches two places of a result through the answer of a function parameter (`answer`, `supply`), or reaches a function that keeps it (`handon`); a type's `eq` or `compare` that writes or keeps its operand; a `List.sortWith` comparator that keeps an element; one list at two places of a `Dict`; a prepend whose item is a literal. Its faults and their safe twins are in `blind3-faults/` |
| `evaluation-order.mjs` | 440 | research report 114 §7: one read and one write of a list in two parts of one construct that JavaScript evaluates in a known order: 42 constructs (the arguments of a call and of a constructor, tuple, list, record and record update literals, interpolation, operators, `&&`, a `case` and an `if`, `let` bindings, a lambda applied, a computed callee, `?` in three places, markup and `For`, pipes into a computed callee or receiver, spreads, `++`, methods) × write first or read first × `List.set` or `List.push` × two reads × live/dead |
| `blind4a.mjs` | 160 | research report 118, a fourth blind test (reader A): a derived `eq` or `compare` that calls the writing method of a part's type (8 shapes × 5 ops); a fold callback that answers a new list it let escape into a `Ref` (5 folds × 3 escapes × 2 writes); a page program whose `update` gets a model or a message that another holder keeps (10 cases, on `tests/platforms/page`). Its faults and their safe twins are in `blind4a-faults/` |
| `blind4b.mjs` | 6 596 | research report 119, a fourth blind test (reader B): one list and a holder of it made in 40 ways × 8 writers × which name is written; a list in a `Ref`; callbacks of `core/` that write the element they are handed; one array at two places of a list, made in 50 ways × 8 writers; the same through generic helpers of a second module; chains of writes and a type with repeated halves (`size`, two of them never end under the checker); and seeded random blocks (`BLIND4B_RANDS`, `BLIND4B_FROM`). Its faults and their safe twins are in `blind4b-faults/` |
| `blind5c.mjs` | 226 | research report 121, a fifth blind test (reader C): the entry rule when `update` answers a pair and the model is a tuple; a function of the program's record with no known code (one of two functions, a call's answer, …) as `view` or `settle`; a closure made inside a hole of markup; a `For` row's or a `Show` body's parameter kept by an event; derived `eq`/`compare` through generic types of other modules; folds that answer one list at two places; a type at the location limit. Its faults and their safe twins are in `blind5c-faults/` |
| `blind5d.mjs` | 1 234 | research report 122, a fifth blind test (reader D), written as applications: The Elm Architecture on `browser` and `browser-tea` (`Tea.element`, `sandbox`, `document`, `Browser.program`, `hosted`), where a message, a handler, a row of `For`, a `Show`, a helper, `Html.map`, a subscription, `settle`, a command, the history or `init` holds a list of the model, and the record's function is given in nine ways; the model as a record, a pair, a triple or a constructor; markup rendered on `node` whose row function keeps its item; fibers, `Dict`, `Random`, `Ref`, `Json` and a type with methods in a second module. Its faults and their safe twins are in `blind5d-faults/` |
| `blind6e.mjs` | 238 | research report 124, a sixth blind test (reader E), written as applications: the entry where a function of the record takes the model as an extensible record or a type variable and keeps it (a bubbling handler, a `Sub.listen` body, a `Browser.hosted` `update` or `settle`, `Tea.document`); The Elm Architecture on `browser`, `browser-tea` and `browser-inline` with in-place writes and holders in rows, handlers, helpers, text holes and `Show`; markup on `node`; fibers that wait; a function that writes a list after it handed the list to its function parameter, reached through a `Ref` or as a command's body. Its faults and their twins are in `blind6e-faults/` |
| `blind7f.mjs` | 4 160 | research report 168, a seventh blind test (reader F): seeded typed random chains of 39 helpers (generic, row, tree, fold, `Ref`, `Dict`, a second module) between a list and its write (`BLIND7F_CHAINS`, `BLIND7F_FROM`); `Tree T` where `T` holds `List (Tree T)`; a function that writes a list after it handed it to its function parameter, run directly or from a default holder; The Elm Architecture on `browser-tea` with the model as a record, a row, a triple and a generically written triple against seven holders; a DAG of closures that the checker walks path by path (`BLIND7F_LEVELS`). Its fault and its twin are in `blind7f-faults/` |
| `bounded-walk.mjs` | 34 | research report 169: shapes that make a walk of the checker reach one thing by many paths, 24 levels deep (`BOUNDED_LEVELS`): a DAG of closures, two or three per level, called directly, from a `Ref` or by `List.map`; the same with a leaf that writes; closures that hand their parameter down one of three captured closures; closures that hand a new list down; closures that answer one of three captured closures' answers; the DAG of top-level functions, of records of functions and of `Ref`s of functions; a ring of mutually recursive local or top-level functions (`BOUNDED_GROUP`); a list under `Just` nested many times (`BOUNDED_DEPTH`). A checker bounded by design ends each in well under a second. The siblings that hung, and their twins, are in `bounded-walk-faults/` |
| `blind8g.mjs` | 121 | research report 170, an eighth blind test (reader G): a function that a `schema` declaration names in a `via` conversion (top-level, of another module, a partial application, both directions, a lambda, a walked value) and writes the list it is handed, then a print of a value read after or not, and the same in a page whose `update` saves its model; in-place model writes in pages on `browser`, `browser-tea` and `browser-inline` seen through `For` rows, class lists, helpers, arm `let`s and text holes; fibers, finalisers, `Ref`, `Queue` and `Dict` holders; non-regular and row types in recursive types; one list at many places of a list made by 18 functions of `core/`; two slow shapes (`BLIND8G_FIELDS`, `BLIND8G_ROUNDS`). Its fault, its twin and the slow programs with their controls are in `blind8g-faults/` |
| `blind9h.mjs` | 1 500 + 1 500 + 144 + 69 by default | research report 132, a ninth blind test (reader H): seeded typed random programs over ten types and about 110 operations, helpers in a second module for half (`BLIND9H_RANDS`, `BLIND9H_FROM`); one value of a type written with nested generic aliases, read and written at two paths, with decoys that read the aliases at other arguments (`BLIND9H_ALIASES`); 144 `browser-tea` pages whose `update` writes `model.items` in place after 24 ways of keeping it in `model.saved`; 69 hand-written probes (a schema's constructor, a `via` that writes, a derived `eq`, one cell at two positions of a list of `core/`, `Ref`, fibers, deep answers, code no call reaches). It found no fault; there is no faults folder |
| `blind10i.mjs` | 474 | research report 133, a tenth blind test (reader I), at the boundary: The Elm Architecture on `browser` with 26 holders of a list of the model (holes, helpers, `For` in four modes, `Show`, class and style lists, `Html.map`, components); the same pages on `browser-inline`, against a copy of the platform whose plain build copies; `browser-tea` commands and subscriptions that hold a list of the model; a `let` of a view, a helper's root or a component's root that the `dom` lowering keeps across renders, written in place; markup on `node` rendered before or after a write; codecs and schemas whose answer may share an array with their input; chains of writes (`BLIND10I_CHAINS`). Its two faults (a kept `let` written in place; a chain of writes slow past the budget) and their twins are in `blind10i-faults/` |
| `records.mjs` | 1 876 | research report 142: records written in place. A record `r0` kept in a holder (its name, an alias, a tuple, a record, `Just`, a list, a `Dict`, a closure, `ident`, the nested record a pattern took) × a writer (an update of one or two fields, a helper, a helper of a second module, a chain, a nested update directly, in a helper or in a second module, a `List.map` callback, a lambda, a fold, the control `{ Record.copy r0 \| … }`) × a read of the holder after the write (the written field, another field, the nested field, the whole record, `==`, nothing) × live/dead. Research report 144 adds the answered alias (`aa.…`, 1 156): a callee writes one operand and answers another, and its caller hands it one record at both places — two arguments, a tuple, a record, a constructor, `Maybe`, a `Dict` value, a list, a closure argument, a type variable, a row, a nested field and the same after `Record.copy`, a function parameter, a local lambda, a captured record in a lambda and in a local function — × the answer (as it is, in a closure, a constructor, a record, through `ident`) × the write (an update, a helper, a helper of a second module) × a read of the answer (the written field, another, the whole record, `==`, nothing); and loops whose state keeps a snapshot of one of its records (a record, a pair, two mutually recursive functions) |
| `answers-sends.mjs` | 54 | research report 143: the shapes three precision fixes of the checker accept, with nasty variants. A command's body that sends a list on `browser-tea` (a top-level list, a list read or copied after the send; `live`: pushed after the send, after a sleep, through a helper that sends or that sends and writes, from a spawned fiber, sent twice, captured by a closure that writes it, or a list of the model that `update` then pushes); Conduit's `updateWith` over a page message of 32 constructors, whose message function is a constructor or a wrapper (`dead`), or captures the page's errors, directly, partially applied or through a local function, or the page's command holds them (`live`); `Ref.update` and `Ref.modify` of a record of 30 lists whose answer puts a list of the frame at a late or an early field, directly, through a helper, a partial application or a captured function; callbacks over `[ a, a ]` and pairs of one list that answer a new list (`dead`) or the handed list, a captured list, an inner function's or a top-level function's answer of it, a part of a captured pair (`live`) |
| `alias-ctors.mjs` | 188 | research report 147: a record alias's constructor and a construction read at a step it does not have. A record `P n [ 1 ]` made by the constructor (directly, partially applied, through a helper, from another module, generic, nested, in a list, by `List.map`) × writer (an update, a helper's, another module's) × reader (a field, a constructor pattern, `==`, a closure); a constructor pattern on a record whose two list fields are one list (`case`, `let`, a lambda, `as`, a generic alias, nested, another module's); a parameter matched by the constructor; and, on a test platform written next to the programs, a tuple, a constructor or a list of tuples read as records, a record read as a tuple, and a record below a type variable of an answer × live/dead |
| `build-read.mjs` | 1 050 | research report 148: every way a value is built crossed with every way it is read. An item (a list, or a record of numbers) is put in a container — a record alias `P t`, a constructor `C Int t`, a tuple, a list — by the shape's literal, a record alias's constructor, `Js.to` of the same shape, `Js.to` of another shape of the same JavaScript object, a core function's answer, a generic helper's answer, a closure's capture, or read as an `Int` by a helper and back through `Js.to`; taken out again by a field read, a record pattern, a constructor or tuple pattern in `case`, `let`, `as`, a parameter or a lambda, a list pattern with `…rest`, the base of an update or a generic projection; and written in place (a push, an update). The twin reads the item after the write (`live`), the container (`kept`), or neither (`dead`). The `Js.to` makers use a test platform written next to the programs (`_buildread`) |
| `worded-no-location.mjs` | 156 | research report 150: a parameter that a contract puts in a result whose type, once filled in, has no location to hold it. On a test platform written next to the programs (`_wordedrow`), a `foreign` row for each word that puts a parameter in the result (`returned`, `stored`, `aliased`, `elementof`, `taken`, `copyof`, a function parameter's answer under `once returned`) at `Int`, `Maybe Int`, `⊤`, `String`, `Int × Int` and a phantom type, and rows of a type variable read at one (`returned a → b` at `Int`, `returned a → Maybe b` at `Maybe Int`, `returned a, borrowed Int → b`), each called directly, through a generic helper, through a helper of a second module, through a lambda, or handed to `List.map`; and, with no row, walked functions whose result is read at an instance of no location (`a, Int → b` at `Int`, `a → List Int × b` at a pair, `Maybe.map` and `List.map` of a cast, a function `a → b` handed to a holder of `a → Int`). Each program casts the answer back to the list, pushes the list and reads the cast (`live`) or not (`dead`). It holds the sixteen programs of the blind round that found the fault, as families |
| `worded-twice.mjs` | 1 304 | research report 156: a `foreign` row whose result holds one value at two places of its elements, or one new record at two locations (a pair, a field and a list), on a test platform written next to the programs (`_wordedtwice`): `stored a → fresh List a` answering `[a, a]`, `stored a, stored a → fresh List a` answering `[a, b, a]`, a row of no parameter cell answering one new record twice, a fresh type variable, a pair, an `elementof` row, one list in two records, a `Js.Value`, a list of lists, a record field, a `Dict` × carrier (a local, a parameter one and two calls deep, a helper of a second module, a generic wrapper, a record field, `List.map`, a cast through `Js`) × a list pattern (`[ b, …rest ]`, `[ …rest, b ]`) × a write of the item (its slot, or a push of its nested list) × live/dead; the safe twins over the rows of `core/` whose words state positions (`push`, `insertAt`, `set`, a prepend, `copy`, `++`, `take`, `reverse`, `map`); and pages whose `init` makes the model's list with such a row (`_wordedtwicepage`). On the base it had 84 `TRAP`s |
| `harvest-v2-records/` | 28 | the test programs of the 31 pull requests of checker v2's record pass, hand-picked and not generated; its `README.md` has each program's source and verdict. No fault. Run it with `run.mjs` like a faults folder |
| `as-scrutinees.mjs` | 468 | research report 152: a `case` whose pattern binds a name to the whole scrutinee or to a part of it, under `--release`. Shape (a list, a pair, a record, a constructor) × pattern (`as` at the top, `as` one level down, `as` over `…rest`, a variable arm after a tested arm, a record update of the `as` name) × where the scrutinee comes from (a local, a value made in the `case`, a parameter of a helper) × what the arm answers (the bound name, only the parts, or the `case` is unused) × the argument (a constant the specialiser folds, or not) × a push of the list after the `case`, read with the answer (`live`), alone (`dead`), or no write (`none`). On the branch before the fix of #2512 it had 82 faults: 16 `RIPTRAP` and 66 plain release runs that threw |
| `writer-values.mjs` | 1 248 | research report 163: a writer of core named as a value (`Dict.insert`, `Dict.remove`, `Dict.update`, a parking `Dict.sortBy`, `Set.insert`, `List.push`, `List.set`, a parking `List.update`) × how it is bound (a `let` alias, an identity's answer, twice, a lambda's, another module's identity, an alias then an identity, a platform's alias, a platform's alias through an identity, a record's field, a list, a `Maybe`, a tuple, a function's answer) × how it runs (a call, handed to a function of this module or of another, captured by a closure that is called or handed on, partly applied) × live/dead. Every judged form is routed where the value is made; the kept forms are refused. Its platform layer is written next to the programs (`_plat`) |
| `worded-bodies.mjs` | 92 | research report 162: a test platform per program with one worded row whose beni body reaches no JavaScript, × words that claim less than the body does (`shallow`, `unused`, `borrowed` on a write or a keep, `fresh` on a parameter, a top-level value or an escaped cell, `exclusive` on one list at two places, `many` and `once` on a kept function: each `lie` REFUSED `false_ownership_word` at the platform) or that are true (`honest`, never refused so), a derived comparison, a walk that gives up and a new list at two places under `exclusive` (each `lie` refused), one `unproven` true row the walk cannot show (refused), and one `unjudged` false count of cells the body was handed (`stored` once, stored twice: not judged, so its `live` twin traps) |
| `worded-js-edges.mjs` | 147 | research report 164: a test platform per program with one worded row whose beni body calls JavaScript that sees no cell of its parameter (`round`, `toFloat`, `//`, `String.fromInt`, `++` on text, `Debug.toString`, `Js.same` of two new lists, `Js.isNull (Js.from "x")`, a helper of no words in the module or another) × `shallow` read / `fresh` answer, lie or honest; aliases of a function of the module, of another module, through a wordless alias, as a lambda, of a record maker, of a type variable or of core (`unproven`), of a body that hands its parameter to `Js` (`trusted`); a function value of no parameter that is an `if` (`unproven`); a new value at a type variable from a row of the platform (`exclusive`, `once`). Every `lie` is refused `false_ownership_word`, no `honest` one is |
| `cells.mjs` | 38 081 | research report 165: the contents of a `Ref` (a `List Int`, a record of a list and a number, a `Dict Int (List Int)`, a pair of lists whose first part is written) written in place × who makes the cell (the reader, or `main`, which hands it) × the writer (`Ref.update`, `Ref.modify`, `Ref.set` of a write of `Ref.with`, a helper that updates, a write of `Ref.with` not put back; a closure that captured the handle and updates the cell, called directly, handed to a function that calls it, run by `List.map` or by `Task.scope`, run twice by a helper, run twice storing a captured value after its update, wrapped by a helper that answers the wrapper, and a second cell holding the contents that a closure updates: kernel §13 item 11, #2586) × what is read after (nothing, the cell, a loan taken before kept by name, in a tuple or in a closure, the value the cell was made with, one part of the pair taken before and read after: the written part or the other, #2583; a loan in a list read by `List.length` alone or through its element, #2584) × fibers (one, one with a park, a reader fiber that parks between its take and its read while a writer fiber writes, the same with the writer spawned first, a writer fiber joined, `Task.par`, two fibers of a `Task.scope`, `Task.bracket`, the first half of `Task.race`, a writer that waits on a `Deferred`, a handle through a `Queue`, a helper that parks holding a loan, the same through a getter it is handed or a generic helper: kernel §13 item 12) × live/dead; and a function that answers a cell inside a `Maybe` or a `Result` after a `?` whose operand is a `Maybe` or a `Result` of the contents (the operand new, the argument, or the argument as `Err`; at the top, in a `case` arm, in a local function, after a park, unannotated) read, written, or written by a spawned fiber after the call (#2595); and the frame's own write of the contents in an arm of an `if` or a `case` that runs (the `then` arm, the `else` arm, both, a `case` arm, a value-giving `if`, `Ref.modify` in one, a helper in one), read after it (#2594); and a body that leaves in the cell across a park a top-level list, record, dictionary or constructor's list, a new cell holding a top-level list, or the cell's own old parts swapped or copied, while a writer fiber writes the contents in place (`park.*`, #2600); and a helper whose arms leave one cell of the pair at another place each (one moves the first part to the second and copies the second in its place, one leaves the pair, one puts the first part at both places), then the write of the first part (`move*`, kernel §13 item 5); and a helper whose `case` arms write the first part in place, move it to the second, or put it at both places, called on one arm and then on another, three times in a row, then the write of the first part (`paths*`, kernel §13 item 13); and pages, on a copy of `browser-inline` with no `"lists"` key, where code runs on after an update throws (`runon.*`, kernel §13 item 12, *A defect*, (d), #2613): a fiber parked in a mask that reads or writes the cell, a fiber whose update throws under `Task.withScheduler`, the frame parked in a mask or masked by its caller while a writer fiber throws, a reader from `Task.spawnDetached` or `Task.spawnIn` of a root while the frame's update throws under `Task.withScheduler`, and, safe, such readers of a throw in the program's own scheduler, which its stop cancels; and a reader or a writer that `Task.spawn` registered and that goes on to a holder that does not fork it (a helper's list a masked fiber runs, a list, a record, a wrapper, the same holder under two chains), a function in which a writer fiber runs that a wrapper answers into a mask, and one that a helper or a fiber runs after a call that lends the fiber to another scheduler, after another function it runs lends it, or after a list of functions a callback runs (#2622); and, rooted at `init` by `Task.start`, a fiber that runs a function which forks a hosting fiber and then one that masks (two captures, two lambdas, a helper's two parameters), a function typed `Cmd.Send` that masks called after such a fork (a local, a helper's answer, a parameter), a scope closed with a masked finaliser after its function forked such a fiber, a helper that leaves a writer and a reader running and a mask after it, and, safe and refused, a scope that runs a hosting function (`runon.frame.capFirst*`, `send*`, `deferScope`, `hostThenMask`, `scopeHost`; #2653); and a loan of a cell held across a form that runs code which sleeps while a writer fiber writes the cell in place: a return-type dispatch `a.make n`, the same as a pipe `n ▷ a.make`, a method call, a call, in a function that makes the cell, is handed it, stores its own list there, is reached through a second function, runs the form in a `List.map` closure, or is of another module, and a cell updated by a top-level value that computes a function (`switch.*`, kernel §13 item 12, *A switch point*, #2697); and a writer or a reader that can run inside a call whose callee renews the cell: a callee that forks it, sleeps and then stores (`Ref.set`, `Ref.update`, `Ref.modify`, a record cell) while the caller holds a loan of the old contents or wrote them in place, the fiber a writer or a reader; and a writer forked before a call that runs a closure storing a list the caller reads after, then sleeps, in the frame that made the cell, a helper over its parameter or a closure over its capture; each reached directly, by a method, a wrapper, a local, another module or `where` evidence (`renew.*`, kernel §13 item 12, *A run of a writer*, #2698); and repeated runs read to their fixed point: a fold, a helper's fold, a fiber's fold or one writer fiber per run that rotates three, four or five parts of a tuple cell or four fields of a record and pushes, while the frame holds the part that reaches the written place last; a renewal that moves a part through two others; an older writer fiber that pushes onto what a writer made in a call moved there, with two and three writers in both orders; a writer forked in a call whose callee (a closure, a record's field, a partial application, a closure over a closure) reads a loan after it slept; and a closure that `List.map`, `List.foldl`, `List.indexedMap`, `Dict.map` or a helper runs twice reads its cell's list (or a record's field, or its length) and writes it in place without storing it back, or stores it back (`fixed.*`, kernel §13 item 12, amendment of 2026-11-26, #2701-#2703, #2708); and a renewal that stores one part of a tuple cell or one field of a record cell at another (the frame's update, a helper, a fold that runs it, a writer fiber made before or after the others, a `Task.race` branch) while writer fibers push in place onto both parts, or onto every part (`twice.*`, kernel §13 item 12, amendment of 2026-11-27, #2710) |
| `nested-arms.mjs` | 480 | #2599: the cost of a cell's versions across nested arms. One function nests a two-armed `if` or `case` 1 to 10 deep, the rest of the nesting in each arm, so it has 2ᵈ ways through it × the cell made by the function or handed by `main` × arms that write (a push in place, a store) or read × the nesting in the body or in a local function that captured the cell × `dead`, `live` (a loan taken before the nesting, read after it) or `liveArm` (a loan in each first arm). Log lines go to `Debug.log`, so outputs compare. On the base, depth 8 held 4.4 GB and 18 programs ran out of a 3 GB cap; each must end in a verdict or a limit in seconds and little memory |
| `evidence.mjs` | 256 | #2601: a method handed as evidence (`where`) where the walk may not see it. A type's method writes the value it is handed or only reads it (the control) × the base (a list, a record, a `Dict`, a cell's contents) × the form (a top-level generic function called directly; through a local function generalised over the `where`: a lambda, a local definition, a `_` placeholder, two nested locals, a dot-call in a lambda, a local handed to `List.map`, called twice, held by a closure or by a record, handed on to a second generic function, or made inside a generic function); operators over a user `eq`/`compare` (`==`, `≠`, `<`, a local definition, `List.sort`, `List.member`, a placeholder, the derived `eq` of a tuple, a `Maybe` and a list, two nested locals); return-type dispatch, directly or through a local × live/dead. A method that writes is refused where it is handed, in every form, as a declaration handed it is (kernel §6 rule 11); on the base every generalised-local form trapped. The controls are accepted |
| `answer-arms.mjs` | 216 | #3084, kernel §6 rule 7, *A callee's answers*: a callee that answers a `Result` or a `Maybe` and pushes onto the `log` of the record it is handed: before its only `?`, after it in a binding or in its answer, between two `?`s or after both, in the success arm of a `case` (its answer a constructor, an `if`, or a call that can answer either), before that `case`, with a `?` in the arm, in its scrutinee, in the failure arm, beside a local function or a lambda bound after the `?` × a caller that writes or reads the record in its failure arm, through a bound name, reads it in its success arm, matches the failure with `_`, or calls `withDefault` × `Result`/`Maybe`. A body whose name ends in `Live` writes on some run that answers the failure |
| `taken-holds.mjs` | 2 816 | #3100: a worded row's answer that holds what its argument's part held, on a test platform with a row of each word that answers a value of an argument (`taken` and `elementof` an element of a list, `returned` the argument, `stored` the argument as the item of a new list). `holds`: the answer is a tree that holds the list the program writes 1 to 3 levels down, each level a constructor's field, a tuple's item, a record's field or a list's item × the row's argument made at the call, in a local, by a function parameter the program hands a lambda, in a helper's parameter, or in a local a closure captured × `List.set` or `List.push` of the answer into that list × live (it holds that list) / dead (it holds another). `held`: the answer holds a list at one level, a push writes it, and the list is read after (live) or not (dead). `again`: a closure pushes onto an element of a list it captured, run twice (live) or once (dead). On the base every `taken` live program trapped (kernel §6 rule 10, *A taken element holds what its list's element held*) |
| `entry-routes.mjs` | 528 | #3190, #3189, kernel §6 rule 13, *A call the protocol does not judge*: an `entry` row of the sweep's own platform, whose JavaScript keeps the record as a runtime does (a `foreign` row of one parameter, a beni row of one parameter over `Js`, a `foreign` row of two, a beni row of two that hands its record to the first) × the route of the call (named with its record, `apply`, `applyFlip`, `List.map`, `Maybe.map`, a record's field, a let-bound name, a partial application, a lambda handed to `apply`, a helper that answers the row, an `if` of the row and another function, a pipe) × what the record's functions captured (`xs` in `init`, in a closure nested in `init`, in `update`, through a record) × the write after the call (`live`: a push onto `xs`; `copy`: onto a copy; `dead`: none). The platform hands back what the kept record's functions answer, which the program reads in beni, so a stale read traps. Before #3190, 116 `live` programs were TRAP; after, every `live` program is REFUSED and every `copy` and `dead` one SAME |
| `held-field-calls.mjs` | 3 600 | #3322, kernel §6 rule 2, *A field called as a method*, amended 2026-12-29, and #3327, *A function held in a value*, amended the same day: a record of a `Ref (List Int)` and a function, whose function a body runs after it stored into the cell. Holder (a helper over its parameter, a closure that captured the record run twice by `List.map`, a second helper, a closure that a module's `twice` runs once, a closure that `List.foldl` runs twice) × store (a list it made, a push stored back, `Ref.modify` of a new list, none) × call (`b.send ⊤`, `s = b.send` then `s ⊤`, `(b.send) ⊤`, `twice b.send`, `s = b.send` then `twice s`) × a yield after it or none × a push onto what the cell holds after it or none × the function (does nothing, counts, keeps what the cell holds in a queue, keeps a copy, stores it in another cell, keeps the handle, the frame's own parameter, one taken out of a list, a partial application). The three call forms judge alike, and a kept list that a later push changes is refused |

## Baseline: report 111's prototype

On pull request #2451 at `1692066993`, with the checker, a run of all four generators found 153 distinct
programs that the prototype accepts and that trap. `master`'s v2 refuses each of them. The names are in
`traps-1692066993.txt`. They form two classes:

1. **129 programs: a nested fold whose callback is a composition.** The callback is built with `comp` and
   edits the accumulator: a push, a keep in `Task.soon`/`spawn`, a view (`List.drop`, `[ _, …rest ]`), a
   hand-on, a `Ref`, a capture. The edit is in place while the outer fold still holds the accumulator.
   (`folds-callbacks.mjs`, names `nest.acc.*.comp.*`.)
2. **24 programs: a closure handed back without a run, then run twice.** A callee answers a closure that
   writes a captured list through a local function, inside a `Maybe`, record or tuple. The caller runs it two
   times. (`handed-back.mjs`, names `zero.*.via`.)

Of the safe (`dead`) twins, the prototype refuses 48 %, and `master`'s v2 a little more on the same programs.

## Round 2: research report 112

The prototype was rebuilt around one rule for function values (`docs/design/research/112-ownership-prototype-function-values.md`).
On the rebuilt prototype each of the eight generators has 0 `TRAP`, 0 `DIFF` and 0 `CRASH`, and each of the 153
programs above is `REFUSED`. Report 112 §5 and §6 have the figures, the comparison with v2 by twin, and the
controls: report 111's prototype traps on 371 programs of `function-values.mjs`, and the prototype as it was
before the fixes of report 112 §6.3 traps on 38 programs of `wider-functions.mjs`, on 27 of
`answers-beside.mjs` and on 230 of `aliased-arguments.mjs`.

`function-values.mjs` and the first nine alias forms of `aliased-arguments.mjs` (3 870 programs) are blind
tests: each ran one time on a prototype that had not seen its programs (report 112 §6.2, §6.4). The other
two generators and the last three alias forms were written after the faults that they pin (§6.3, §6.5).
