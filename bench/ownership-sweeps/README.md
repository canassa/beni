# Ownership sweeps

Eleven systematic generators of small beni programs, and one runner that judges a checker on them. Four were
written while ownership checker v2 was built. Each one sweeps one corner where v2 had soundness holes. The
last four, `function-values.mjs`, `wider-functions.mjs`, `answers-beside.mjs` and `aliased-arguments.mjs`,
were written for research report 112 (below). Report
111's prototype (`--ownership=v3`) never ran them. The first time it did, they found 153 programs that it
accepts and that then read a list after an in-place write (below).

## Use

```sh
node bench/ownership-sweeps/folds-callbacks.mjs /path/to/out/folds        # writes the programs and out/folds/LIST
node bench/ownership-sweeps/run.mjs --beni=zig-out/safe/bin/beni --checker=v3 --jobs=16 --tmp=/path/on/disk /path/to/out/folds
```

- The runner builds each program twice: plain (the oracle, no list edited in place) and with
  `--ownership=<checker> --ownership-everywhere --sanitize-lists`. It runs both outputs and compares them.
  Results go to `<outdir>.<checker>.txt`, one line per program. A rerun skips the programs that already have
  a line.
- A program with a `PLATFORM` file is built for the platform it names (a directory below the repository root), and one with a `steps` file is run as a page: `tests/browser/driver.mjs` drives it under happy-dom, and its transcript is the output.
- A generator takes an optional second argument, a filter: only the programs whose name contains it.
- Use a ReleaseSafe or ReleaseFast beni. A Debug one is several times slower. Point `--tmp` at a disk, not a
  RAM file system: each program writes two builds.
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
   | `BENI_SRC` | a checkout of the commit: its `bench/`, `core/`, `tests/browser/` and the rest |
   | `OUT` | an empty directory; everything in it is uploaded |
   | `RUNNER_TEMP` | a scratch directory on the runner's disk |

   For example, a generator and this folder's runner (start a bash script with `set -euo pipefail`):

   ```sh
   set -euo pipefail
   node sweep/gen.mjs "$RUNNER_TEMP/progs" > /dev/null
   node "$BENI_SRC/bench/ownership-sweeps/run.mjs" --beni="$BENI_SAFE" --checker=v3 \
     --jobs="$(nproc)" --tmp="$RUNNER_TEMP/tmp" --shard="$SHARD/$SHARDS" "$RUNNER_TEMP/progs"
   sed "s#^$RUNNER_TEMP/progs/##" "$RUNNER_TEMP/progs.v3.txt" | sort > "$OUT/verdicts.txt"
   ```

   A `run.mjs` older than `--shard` cuts the LIST itself by the same rule:
   `awk -v k="$SHARD" -v n="$SHARDS" '(NR - 1) % n == k'`. The script stops after 330 minutes.

3. **Dispatch** it. `commit` is a full SHA of a pushed commit (the job fetches it from GitHub). `args` is split
   at spaces and given to the script. A second dispatch on one branch waits for the first; a third one replaces
   the waiting second one.

   ```sh
   gh workflow run sweep.yml --ref sweep/<lane> -f commit=$(git rev-parse <commit>) \
     -f script=sweep/run.sh -f shards=20 -f args="" -f fast=false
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
They are for verdicts. Judge a `TIMEOUT` again on a local machine.

## Verdicts

| Verdict | Meaning |
|---|---|
| `SAME` | the checker accepts, and the output is the plain build's |
| `REFUSED` | the checker refuses (its first code and position follow) |
| `LIMIT` | the checker stops at its size limit |
| **`TRAP`** | the checker accepts, and the in-place build throws: a stale read. **A soundness hole** |
| **`DIFF`** | the checker accepts, and the output differs. **A soundness hole** |
| `CRASH` | the compiler fails |
| `PLAINFAIL` | the generated program does not build: a fault of the generator, not of the checker |
| `BOTHFAIL` | both runs fail |
| `TIMEOUT` | a build or a run reached its time limit (what follows says which); judge it again on a quiet machine |

The last part of a program's name is its twin kind:

- `live` and `kept`: the program reads the written list, or something that holds it, after the write. An
  in-place write is wrong, so the checker must refuse or print the same.
- `dead` and `none`: nothing reads it after the write. These programs are safe, and a refusal of one is a
  precision loss.

## The generators

| File | Programs | Corner |
|---|---:|---|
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
| `blind4b.mjs` | 6 596 | research report 119, a fourth blind test (reader B): one list and a holder of it made in 40 ways × 8 writers × which name is written; a list in a `Ref`; callbacks of `core/` that write the element they are handed; one array at two places of a list, made in 50 ways × 8 writers; the same through generic helpers of a second module; chains of writes and a type with repeated halves (`size`, two of them never end under v3); and seeded random blocks (`BLIND4B_RANDS`, `BLIND4B_FROM`). Its faults and their safe twins are in `blind4b-faults/` |
| `blind5c.mjs` | 226 | research report 121, a fifth blind test (reader C): the entry rule when `update` answers a pair and the model is a tuple; a function of the program's record with no known code (one of two functions, a call's answer, …) as `view` or `settle`; a closure made inside a hole of markup; a `For` row's or a `Show` body's parameter kept by an event; derived `eq`/`compare` through generic types of other modules; folds that answer one list at two places; a type at the location limit. Its faults and their safe twins are in `blind5c-faults/` |
| `blind5d.mjs` | 1 234 | research report 122, a fifth blind test (reader D), written as applications: The Elm Architecture on `browser` and `browser-tea` (`Tea.element`, `sandbox`, `document`, `Browser.program`, `hosted`), where a message, a handler, a row of `For`, a `Show`, a helper, `Html.map`, a subscription, `settle`, a command, the history or `init` holds a list of the model, and the record's function is given in nine ways; the model as a record, a pair, a triple or a constructor; markup rendered on `node` whose row function keeps its item; fibers, `Dict`, `Random`, `Ref`, `Json` and a type with methods in a second module. Its faults and their safe twins are in `blind5d-faults/` |
| `blind6e.mjs` | 238 | research report 124, a sixth blind test (reader E), written as applications: the entry where a function of the record takes the model as an extensible record or a type variable and keeps it (a bubbling handler, a `Sub.listen` body, a `Browser.hosted` `update` or `settle`, `Tea.document`); The Elm Architecture on `browser`, `browser-tea` and `browser-inline` with in-place writes and holders in rows, handlers, helpers, text holes and `Show`; markup on `node`; fibers that wait; a function that writes a list after it handed the list to its function parameter, reached through a `Ref` or as a command's body. Its faults and their twins are in `blind6e-faults/` |

## Baseline: report 111's prototype

On pull request #2451 at `1692066993`, with `--ownership=v3`, a run of all four generators found 153 distinct
programs that the prototype accepts and that trap. `master`'s v2 refuses each of them. The names are in
`traps-v3-1692066993.txt`. They form two classes:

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
