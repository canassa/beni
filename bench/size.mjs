#!/usr/bin/env node
// Output size — M4 of `plans/static-dispatch-spike.md` §7, against
// `backend.md` §13 ("sizes are tracked after compression: brotli primary,
// gzip secondary, raw as a diagnostic only").
//
// Builds every program of every corpus root with `beni build` and prints a
// `{"floor":…}` line, one JSON line per program, and a `{"total":…}` line:
//
//     {"floor":true,"entry":"Empty","files":5,"raw_bytes":2147, …}
//     {"program":"tests/corpus/run/Adt.beni","entry":"Adt","roots":"main",
//      "files":6,"raw_bytes":3520,"gzip_bytes":1584,"brotli_bytes":1318,
//      "net_raw_bytes":1373,"net_gzip_bytes":294,"net_brotli_bytes":213,
//      "derived_bytes":0,"derived_functions":0}
//     {"page":true,"platform":"browser","entry":"Page","files":5,"raw_bytes":21740, …}
//     {"total":true,"programs":35,"gross_raw_bytes":…,"release_gross_raw_bytes":…,
//      "floor_once_raw_bytes":…, …}
//
// A corpus fixture that the compiler must refuse has no output to measure.
// Its line is `{"program":…,"status":"skipped","reason":…}`, and the total
// line counts these as `programs_skipped`, outside `programs`.
//
// **The `page` lines** are the empty mounted page, once per browser platform
// (`browser` and `browser-tea`), dev and `--release`: the least a browser
// program ships, which is the runtime file whole and the mount. They sit
// after the program lines and outside the totals, which are Node programs.
//
// **The `app` lines** are the applications under `examples/`, each built
// whole as it ships, from its own `beni.json`, dev and `--release`. Their
// release build takes no `--allow-debug`, so they are production bytes.
// They follow the `fibers` lines, outside the totals too.
//
// **The floor, and what it means now that §9 exists.** It is still an EMPTY
// program — a `main` that is `Node.done` — built in the same run and
// reported as the `floor` line, with every program's bytes given NET of it.
// What it MEASURES changed with reachability elimination (`backend.md` §9):
// it used to be the shared tree every program drags in whole, ~65 kB of the
// ~66 kB each one emitted, and it is now **the minimum a program can ship**,
// ~2 kB. So `net_*` is a subtraction against a minimum rather than against
// common code, and **`gross_*` is the number that matters**, because after
// elimination no two programs ship the same tree and the "shared tree
// counted once" arithmetic no longer describes anything.
//
// **Every figure on the total line says which arithmetic it is, because for
// one milestone three of them did not and the line read as if `--release`
// made programs bigger.** The total used to carry `raw_bytes`, `gzip_bytes`
// and `brotli_bytes` — the floor counted ONCE plus each program's net — next
// to `release_raw_bytes`, `release_gzip_bytes` and `release_brotli_bytes`,
// which were plain gross sums with the floor in them 35 times over. The two
// are not comparable, and the obvious comparison of the two is backwards;
// `plans/state-of-the-compiler.md` §4 had to warn its reader off it in
// prose. So the netted trio is now `floor_once_*` and the release column is
// `release_gross_*`, and the pair to divide is `gross_*` against
// `release_gross_*` — the same arithmetic on both sides, which is the only
// thing a ratio may be taken of. Program lines are unchanged: there
// `raw_bytes` and `release_raw_bytes` are both one whole tree already.
//
// Net compressed bytes are a subtraction, not a separate compression, so
// that the totals add up; a program's own bytes compress against the
// floor's dictionary, which is exactly how they would ship.
//
// **`roots` on every program line says which §9 root rule built it** —
// `"main"` for a program, `"library"` for a corpus root that declares none
// and is built behind a synthesised entry with `--library`. The rule is not
// a detail: under `main`-only roots `bench/corpus` keeps 1 declaration of
// 336 and the line stops meaning anything.
//
// Compressed size is measured over the CONCATENATION of the emitted files in
// sorted path order, not over the sum of per-file compressions, because what
// a page downloads is one bundle and per-file gzip counts every repeated
// identifier once per file. Node 24 has `zlib.brotliCompressSync` built in,
// so nothing new is pinned (§2, "Harness").
//
// `derived_bytes` is the part of the output attributable to DERIVED `eq` and
// `compare` functions, which is the "grows per type x method" row of report
// 18 §1.5, and §9's acceptance number: **0 on the floor and on any program
// that uses no `==` and no `compare`**. The names it looks for are exactly
// the ones §8.5 prints — see `derivedKind` below, which matches them by
// spelling and no longer needs a list of hand-written exceptions.
//
// The same walk also reports the SPLIT — `eq_functions`/`eq_bytes`,
// `compare_functions`/`compare_bytes`, `order_tables`/`order_bytes` — on the
// floor line, on every program line and on the total. §11 and A.38 require
// the per-method cost as separate numbers and never as a sum: a derived
// `compare` is lexicographic with an early return where a derived `eq` is a
// chain of `&&` (§9), and an `$order` table is a constructor-index table with
// no `eq` counterpart at all. The three counts add to `derived_functions` and
// the three byte figures add to `derived_bytes` by construction, which is what
// the `build_test` scenario asserts.
//
// A corpus root whose modules declare no `main : Program` (bench/corpus is
// one) cannot be built on its own, so the script synthesises a `BenchMain`
// that imports every module of the root the compiler can take and builds
// THAT; the modules it had to drop are listed on the line. Today that is
// `JsonCodecs` and `NotesApp`, which import a `Json.Decode` and an `Html`
// that do not exist. `Data/Parser` and `ExprParser` were on that list until
// `?` was emitted (`backend.md` §4) and are measured now.
//
// Output order: corpus roots sorted, then programs sorted within each root.

import { spawnSync } from "node:child_process";
import {
  cpSync,
  mkdirSync,
  mkdtempSync,
  readFileSync,
  readdirSync,
  rmSync,
  statSync,
  writeFileSync,
} from "node:fs";
import { basename, dirname, join, relative, resolve, sep } from "node:path";
import { tmpdir } from "node:os";
import { brotliCompressSync, constants, gzipSync } from "node:zlib";
import process from "node:process";

const usage = `usage: node bench/size.mjs [options]

  --beni=<path>       compiler to run (default ./zig-out/bin/beni)
  --corpus=<path>     a corpus root; repeatable
                      (default: tests/corpus/run and bench/corpus)
  --dev-only          skip the --release column (halves the run)
  --pages-only        only the page, fibers and app lines: no floor, no corpus, no total
  --keep              leave the temporary build trees on disk
  --help              print this

Prints one JSON line per program and one {"total":…} line, in sorted order.

Every tree is built TWICE by default, once as a development build and once
with \`--release\`, and both are measured in the same run — \`backend.md\` §9's
acceptance asks for that, so that a size claim is never a comparison against a
remembered number from a different binary. The release figures ride on the
same line under \`release_raw_bytes\`, \`release_gzip_bytes\` and
\`release_brotli_bytes\`; the derived-code split is a dev-only figure, because
it reads declarations by NAME and §9 item 2 has taken the names away.

On the {"total":…} line the release column is summed GROSS and named
\`release_gross_*\`, beside the dev \`gross_*\` it may be divided by. The
floor-counted-once arithmetic is there too, named \`floor_once_*\` so that it
cannot be mistaken for a gross sum.`;

function fail(message) {
  process.stderr.write(`bench/size.mjs: ${message}\n`);
  process.exit(2);
}

function parseArgs(argv) {
  const options = { beni: "./zig-out/bin/beni", corpora: [], keep: false, release: true };
  for (const arg of argv) {
    const eq = arg.indexOf("=");
    const name = eq === -1 ? arg : arg.slice(0, eq);
    const value = eq === -1 ? null : arg.slice(eq + 1);
    switch (name) {
      case "--help":
      case "-h":
        console.log(usage);
        process.exit(0);
        break;
      case "--beni":
        options.beni = value;
        break;
      case "--corpus":
        options.corpora.push(value);
        break;
      case "--dev-only":
        options.release = false;
        break;
      case "--pages-only":
        options.pagesOnly = true;
        break;
      case "--keep":
        options.keep = true;
        break;
      default:
        fail(`unknown option ${name}\n\n${usage}`);
    }
  }
  if (options.corpora.length === 0) options.corpora = ["tests/corpus/run", "bench/corpus"];
  return options;
}

/// Every file under `root` matching `ext`, as `/`-separated paths relative to
/// it, sorted. Sorted because the whole script's output order rests on it.
function filesUnder(root, ext) {
  const out = [];
  const walk = (dir) => {
    let entries;
    try {
      entries = readdirSync(dir, { withFileTypes: true });
    } catch {
      return;
    }
    for (const entry of entries) {
      const full = join(dir, entry.name);
      if (entry.isDirectory()) walk(full);
      else if (entry.isFile() && entry.name.endsWith(ext)) out.push(relative(root, full).split(sep).join("/"));
    }
  };
  walk(root);
  return out.sort();
}

/// A module that declares `main : …` at column 0 is a program of its own.
function declaresMain(source) {
  return /^main\s*:/m.test(source);
}

/// A program directly in a `core/` directory is core itself: the corpus
/// walker builds each such file alone, with `--core`, so it may import `Js`
/// and write `foreign` (`tests/blackbox/corpus_test.zig`).
function isCoreProgram(root, program) {
  return basename(dirname(join(root, program))) === "core";
}

/// A program in any other subdirectory is a multi-module PROJECT, as the
/// corpus walker builds it (`tests/corpus/README.md`): the directory is the
/// source root, every `.beni` directly in it is a module of the build, and a
/// `platform/` beside them is the platform.
function isProject(root, program) {
  return dirname(program) !== "." && !isCoreProgram(root, program);
}

/// Whether the corpus says that the compiler must refuse the plain build of
/// this program: it has a `.sanitize-lists-refuses` golden and no
/// `.expected`. The harness fails when a fixture's goldens and its build
/// disagree on this (`refusedPlainly` in `corpus_test.zig`), so the pair is
/// enough. Any other program that does not build is a failure.
function refusedByDesign(root, program) {
  const stem = isProject(root, program)
    ? join(root, dirname(program), "_expected")
    : join(root, program).replace(/\.beni$/, "");
  const exists = (ext) => statSync(`${stem}.${ext}`, { throwIfNoEntry: false }) !== undefined;
  return exists("sanitize-lists-refuses") && !exists("expected");
}

/// The module name a path maps to (`language.md` §1): `Data/Parser.beni` is
/// `Data.Parser`.
function moduleNameOf(relPath) {
  return relPath.replace(/\.beni$/, "").split("/").join(".");
}

function runBeni(beni, args, cwd) {
  return spawnSync(beni, args, { cwd, encoding: "utf8" });
}

/// The files a JSON diagnostics stream blames, as paths relative to the
/// project.
function blamedFiles(stderr, projectRel) {
  let diagnostics;
  try {
    diagnostics = JSON.parse((stderr ?? "").trim() || "[]");
  } catch {
    return null;
  }
  const broken = new Set();
  for (const d of diagnostics) {
    if (d.severity !== "error") continue;
    const file = d.span?.file ?? "";
    broken.add(file.startsWith(`${projectRel}/`) ? file.slice(projectRel.length + 1) : file);
  }
  return broken;
}

/// Split one emitted `.mjs` file into top-level statements, so a derived
/// function can be charged the bytes of its whole declaration. The emitter
/// writes every top-level declaration starting at column 0 and indents
/// everything inside it, so "a line that starts with a non-space" is exactly
/// the statement boundary (`backend.md` §4; `src/js/Print.zig`).
function topLevelStatements(text) {
  const lines = text.split("\n");
  const statements = [];
  let start = 0;
  for (let i = 0; i < lines.length; i++) {
    const line = lines[i];
    if (i !== 0 && line.length !== 0 && !/^\s/.test(line)) {
      statements.push(lines.slice(start, i).join("\n"));
      start = i;
    }
  }
  statements.push(lines.slice(start).join("\n"));
  return statements;
}

const declared = /^(?:export\s+)?(?:const|let|var|function\*?)\s+([A-Za-z_$][\w$]*)/;

/// §8.5's names, matched EXACTLY rather than by family resemblance. A
/// printed name is `<module path with `.` as `$`>$<base>`, and a derived
/// declaration's base is one of:
///
///   - `<Type>$$eq` / `<Type>$$compare` for a nominal type, and
///     `<Type>$$order` for its §9.4 tag table. The separator is DOUBLE, and
///     that is the whole of why the name cannot collide (A.61): a beni
///     identifier holds no `$` and a module path has no empty segment, so
///     the empty segment between the two `$` is unspellable by a user.
///   - `eq$r$<f1>$<f2>…` / `compare$r$…` for a record shape, `eq$t<n>` /
///     `compare$t<n>` for a tuple, `eq$unit` / `compare$unit` for `()`.
///   - `eq$prim`, `compare$prim`, `compare$char` — §9.1's comparators.
///
/// **The old matcher was `\$(eq|compare|order)(\$|$)` and it was wrong in
/// both directions.** It charged a user's own `pub eq` to derivation —
/// `tests/corpus/run/UserEquality.beni` declares one, and it prints as
/// `UserEquality$eq`, exactly that shape — and it needed an explicit list of
/// nine hand-written core values (`Basics$compare`, `String$compare`,
/// `List$eq`, …) to stop claiming those as well. The double separator and
/// the enumerated structural suffixes tell the two apart by SPELLING, so
/// the list goes with the guesswork: nothing core writes by hand matches,
/// and nothing a user can spell matches either.
const nominal_derived = /\$\$(eq|compare|order)$/;
const structural_derived = /\$(eq|compare)\$(?:r(?:\$[A-Za-z_]\w*)*|t\d+|unit|prim)$/;
const char_comparator = /\$compare\$char$/;
/// `backend.md` §4, *Derived comparisons do not grow the native stack*: a
/// derived function that passes a depth may have a `function* <base>$$steps`
/// twin, charged to its own function's kind; the build's one runtime file,
/// `_core/_derived.mjs`, is charged to `engine` — a fourth kind, so the split
/// stays a partition of `derived_bytes`.
const steps_twin = /\$\$steps$/;

/// `null` if the name is not a derived one; otherwise which of the three
/// §8.5 spellings it is — `eq`, `compare` or `order` (`engine` is by file).
function derivedKind(name) {
  if (steps_twin.test(name)) return derivedKind(name.replace(steps_twin, ""));
  const nominal = name.match(nominal_derived);
  if (nominal !== null) return nominal[1];
  if (char_comparator.test(name)) return "compare";
  const structural = name.match(structural_derived);
  return structural === null ? null : structural[1];
}

function measureTree(outDir) {
  const files = filesUnder(outDir, ".mjs");
  let raw = 0;
  let derivedBytes = 0;
  let derivedFunctions = 0;
  // §11 and A.38 require the per-method split to be reported as separate
  // numbers and never as a sum: a derived `compare` is a different shape of
  // code from a derived `eq` (§9, lexicographic with early return against a
  // chain of `&&`), and an `$order` table has no `eq` counterpart at all.
  const split = { eq: { n: 0, bytes: 0 }, compare: { n: 0, bytes: 0 }, order: { n: 0, bytes: 0 }, engine: { n: 0, bytes: 0 } };
  const chunks = [];
  for (const rel of files) {
    const bytes = readFileSync(join(outDir, rel));
    raw += bytes.length;
    chunks.push(bytes);
    // `_core/_derived.mjs` is the derived-comparison runtime (backend.md §4):
    // the whole file is charged to `engine`.
    if (rel.split(sep).join("/").endsWith("_core/_derived.mjs")) {
      derivedFunctions += 1;
      derivedBytes += bytes.length;
      split.engine.n += 1;
      split.engine.bytes += bytes.length;
      continue;
    }
    const text = bytes.toString("utf8");
    for (const statement of topLevelStatements(text)) {
      const match = statement.match(declared);
      if (match === null) continue;
      const kind = derivedKind(match[1]);
      if (kind === null) continue;
      const size = Buffer.byteLength(statement, "utf8");
      derivedFunctions += 1;
      derivedBytes += size;
      split[kind].n += 1;
      split[kind].bytes += size;
    }
  }
  const bundle = Buffer.concat(chunks);
  return {
    files: files.length,
    raw_bytes: raw,
    gzip_bytes: gzipSync(bundle, { level: 9 }).length,
    brotli_bytes: brotliCompressSync(bundle, {
      params: { [constants.BROTLI_PARAM_QUALITY]: 11, [constants.BROTLI_PARAM_SIZE_HINT]: bundle.length },
    }).length,
    derived_bytes: derivedBytes,
    derived_functions: derivedFunctions,
    eq_functions: split.eq.n,
    eq_bytes: split.eq.bytes,
    compare_functions: split.compare.n,
    compare_bytes: split.compare.bytes,
    order_tables: split.order.n,
    order_bytes: split.order.bytes,
    engines: split.engine.n,
    engine_bytes: split.engine.bytes,
  };
}

/// Build one project. Each program gets a project of its own, because two of
/// them in one tree would each pull the other's modules into `out/`.
///
/// `library` passes `--library`, which makes every exported name of the
/// root package a reachability root instead of `main` (`backend.md` §2,
/// §9). A corpus root that declares no `main` IS a library, and under
/// `main`-only roots elimination would keep 1 declaration of 336 and the
/// line would stop measuring anything.
/// `release` passes `--release` and writes to `out-release/`, so the two
/// builds of one project cannot read each other's output.
///
/// It also passes `--allow-debug`, the hidden test-only flag: since
/// 2026-09-19 a `--release` build that reaches `Debug` is refused
/// (`backend.md` §9's *`Debug` is refused, not pinned*), and 24 of the 121
/// programs under the default corpus `tests/corpus/run` use `Debug.log` as
/// their instrument for evaluation order. Without the flag the release
/// column would simply stop existing for a fifth of the table, which is a
/// worse answer than measuring the bytes those programs actually emit.
///
/// `core` passes `--core`, for a program that is core itself
/// (`isCoreProgram`).
function buildProject(beni, work, projectDir, sources, library = false, release = false, platform = "node", core = false) {
  const projectRel = relative(work, projectDir).split(sep).join("/");
  const out = release ? "out-release" : "out";
  rmSync(join(projectDir, out), { recursive: true, force: true });
  return runBeni(
    beni,
    [
      "build",
      `--platform=${platform}`,
      "--diagnostics=json",
      `--out=${projectRel}/${out}`,
      `--root=${projectRel}`,
      ...(library ? ["--library"] : []),
      ...(core ? ["--core"] : []),
      ...(release ? ["--release", "--allow-debug"] : []),
      ...sources.map((s) => `${projectRel}/${s}`),
    ],
    work,
  );
}

/// The release half of one already-built project: the same sources with
/// `--release`, or null when the column is off. A failure here is loud — a
/// tree that builds in dev and not in release is the finding, not a hole in
/// the table.
function measureRelease(options, beni, work, projectDir, sources, library, platform = "node", core = false) {
  if (!options.release) return null;
  const run = buildProject(beni, work, projectDir, sources, library, true, platform, core);
  if (run.status !== 0) {
    process.stderr.write(
      `bench/size.mjs: --release build of ${projectDir} failed\n${run.stdout ?? ""}${run.stderr ?? ""}\n`,
    );
    return null;
  }
  const measured = measureTree(join(projectDir, "out-release"));
  return {
    release_files: measured.files,
    release_raw_bytes: measured.raw_bytes,
    release_gzip_bytes: measured.gzip_bytes,
    release_brotli_bytes: measured.brotli_bytes,
  };
}

/// The shared tree every program carries: core and the platform, reached by a
/// `main` that does nothing. Built by the same compiler, in the same run, so
/// the subtraction is against this binary's core and not a remembered number.
function measureFloor(options, beni, work) {
  const projectDir = join(work, "__floor");
  mkdirSync(projectDir, { recursive: true });
  writeFileSync(
    join(projectDir, "Empty.beni"),
    "import Node exposing (Program)\n\n\nmain : Program\nmain =\n    Node.done\n",
  );
  const run = buildProject(beni, work, projectDir, ["Empty.beni"]);
  if (run.status !== 0) {
    process.stderr.write(`bench/size.mjs: the empty program did not build\n${run.stdout ?? ""}${run.stderr ?? ""}\n`);
    return null;
  }
  return {
    ...measureTree(join(projectDir, "out")),
    ...(measureRelease(options, beni, work, projectDir, ["Empty.beni"], false) ?? {}),
  };
}

/// The empty mounted page, per browser platform: a program whose `view` is
/// an empty fragment, mounted and never changing, so what it ships is the
/// least a page can — its runtime, the mount, and nothing of the program.
/// The floor above is Node's and answers another question; this is the
/// number a browser program is weighed against (`backend.md` §13,
/// `plans/browser-platform.md` §7). `browser-tea`'s differs from
/// `browser`'s by exactly what The Elm Architecture adds in beni.
///
/// Three more pages weigh effects (`boundary.md` §9.8): `element` is
/// `Tea.element` with no command and no subscription, the cost of the
/// architecture when it is asked for no work; `effects` is a page that
/// fetches with `Http` on a keyed `Restart` and ticks with `Time.every`;
/// `random` asks for `Random.generate` on every message, a command whose
/// body never waits and so runs with no fiber (§9.8.11); `frames`
/// subscribes to `Browser.Events.onAnimationFrameDelta` (§9.8.18).
/// `reaches_task` says whether the page ships core's fiber runtime — a
/// fiber's record, the one place `interrupted` is written, in the release
/// file, or else in the development tree's `_core/Task.mjs` (the runtime is
/// beni, so only what a page reaches is written): neither a `sandbox` nor,
/// since `backend.md` §9's *A `case` arm on a constructor nothing builds*,
/// an `element` that asks for no work may.
const pageImports = "import Browser\nimport Html exposing (Html)\n";
const teaImports = `${pageImports}import Tea\n`;
const helloBody = '<main><h1 class="title">Hello</h1><p>A static page.</p></main>';
const markdownBody = '<main>{Html.Markdown.fromString "# Hello\\n\\nA *short* text, a [link](/x) and &copy;."}</main>';
const pages = [
  { name: "browser", platform: "browser", imports: pageImports, main: "Browser.program { init = λ⊤ → {}, update = λ_ m → m, view = view }" },
  { name: "browser-tea", platform: "browser-tea", imports: teaImports, main: "Tea.sandbox { init = λ⊤ → {}, update = λ_ m → m, view = view }" },
  { name: "browser-tea hello", platform: "browser-tea", imports: teaImports, main: "Tea.sandbox { init = λ⊤ → {}, update = λ_ m → m, view = view }", body: helloBody },
  // A page that renders Markdown (`docs/design/markdown.md` §7.3): core's
  // parser, the `html` renderer and HTML5's table of 2,125 references, the
  // baseline that #1936's compact table encoding is measured against.
  {
    name: "browser-tea markdown",
    platform: "browser-tea",
    imports: `${teaImports}import Html.Markdown\n`,
    main: "Tea.sandbox { init = λ⊤ → {}, update = λ_ m → m, view = view }",
    body: markdownBody,
  },
  {
    name: "browser-tea element",
    platform: "browser-tea",
    imports: `${teaImports}import Cmd\nimport Sub\n`,
    main: "Tea.element { init = λ⊤ → ( {}, Cmd.none ), update = λ_ m → ( m, Cmd.none ), view = view, subscriptions = λ_ → Sub.none }",
  },
  {
    name: "browser-tea effects",
    platform: "browser-tea",
    imports: `${teaImports}import Cmd\nimport Http\nimport Sub\nimport Time\n`,
    main:
      "Tea.element { init = λ⊤ → ( {}, Cmd.none ), update = λ_ m → ( m, Cmd.keyed ⊤ Cmd.Restart (λsend → send (Http.get { url = \"/x\", expect = Http.expectString })) ), view = view, subscriptions = λ_ → Time.every (Time.seconds 1) (λ_ → Ok \"tick\") }",
    view: "view : {} → Html (Result Http.Error String)",
  },
  {
    name: "browser-tea http",
    platform: "browser-tea",
    imports: `${teaImports}import Cmd\nimport Http\nimport Sub\n`,
    main:
      "Tea.element { init = λ⊤ → ( Nothing, Cmd.task (λ⊤ → Http.get { url = \"/x\", expect = Http.expectString }) (λr → r) ), update = λr _ → ( Just r, Cmd.none ), view = view, subscriptions = λ_ → Sub.none }",
    view: "view : Maybe (Result Http.Error String) → Html (Result Http.Error String)",
  },
  {
    name: "browser-tea every",
    platform: "browser-tea",
    imports: `${teaImports}import Cmd\nimport Sub\nimport Time\n`,
    main:
      "Tea.element { init = λ⊤ → ( 0, Cmd.none ), update = λ_ n → ( n + 1, Cmd.none ), view = view, subscriptions = λ_ → Time.every (Time.seconds 1) (λ_ → 1) }",
    view: "view : Int → Html Int",
  },
  {
    name: "browser-tea frames",
    platform: "browser-tea",
    imports: `${teaImports}import Browser.Events\nimport Cmd\nimport Sub\n`,
    main:
      "Tea.element { init = λ⊤ → ( 0, Cmd.none ), update = λ_ n → ( n + 1, Cmd.none ), view = view, subscriptions = λ_ → Browser.Events.onAnimationFrameDelta (λ_ → 1) }",
    view: "view : Int → Html Int",
  },
  {
    name: "browser-tea random",
    platform: "browser-tea",
    imports: `${teaImports}import Cmd\nimport Random\nimport Sub\n`,
    main:
      "Tea.element { init = λ⊤ → ( 0, Cmd.none ), update = λn _ → ( n, Random.generate (Random.int 1 6) (λk → k) ), view = view, subscriptions = λ_ → Sub.none }",
    view: "view : Int → Html Int",
  },
  {
    name: "browser-tea url",
    platform: "browser-tea",
    imports: `${teaImports}import Browser.Navigation\nimport Url exposing (Url)\n`,
    main: "Tea.sandbox { init = λ⊤ → Browser.Navigation.currentUrl ⊤, update = λ_ m → m, view = view }",
    view: "view : Maybe Url → Html {}",
  },
  {
    name: "browser-tea navigation",
    platform: "browser-tea",
    imports: `${teaImports}import Browser.Navigation as Navigation\nimport Cmd\nimport Sub\nimport Url exposing (Url)\n`,
    main:
      "Tea.element { init = λ⊤ → ( \"\", Cmd.none ), update = λm _ → ( m, Navigation.pushUrl (Navigation.key ⊤) m (λ_ → \"\") ), view = view, subscriptions = λ_ → Navigation.onUrlChange Url.toString }",
    view: "view : String → Html String",
  },
  {
    name: "browser-tea links",
    platform: "browser-tea",
    imports: `${teaImports}import Browser.Navigation as Navigation\nimport Cmd\nimport Sub\n`,
    main:
      "Tea.element { init = λ⊤ → ( 0, Cmd.none ), update = λ_ n → ( n + 1, Cmd.none ), view = view, subscriptions = λ_ → Navigation.onUrlRequest λ_ → 1 }",
    view: "view : Int → Html Int",
  },
  {
    name: "browser-tea application",
    platform: "browser-tea",
    imports: `${teaImports}import Cmd\nimport Sub\nimport Url\n`,
    main:
      "Tea.application { init = λ_ _ → ( 0, Cmd.none ), update = λ_ n → ( n + 1, Cmd.none ), view = λn → { title = \"\", body = view n }, subscriptions = λ_ → Sub.none, onUrlRequest = λ_ → 1, onUrlChange = λ_ → 2 }",
    view: "view : Int → Html Int",
  },
];

/// What a development build imports of its runtime module — the file the
/// entry imports `run` from — sorted: the entry's `run` and every name
/// another module imports from it (browser-direct.md §13, kill criterion 2:
/// the empty page imports nothing of `Rt` but `send`, `run` and `unset`).
function runtimeImports(outDir) {
  const entry = readFileSync(join(outDir, "_main.mjs"), "utf8");
  const found = entry.match(/import \{ \w+?\$run as run \} from "\.\/([^"]+)"/);
  if (found === null) return [];
  const runtime = found[1];
  const names = new Set(["run"]);
  for (const rel of filesUnder(outDir, ".mjs")) {
    if (rel === runtime || rel === "_main.mjs") continue;
    const text = readFileSync(join(outDir, rel), "utf8");
    for (const m of text.matchAll(/import \{([^}]*)\} from "([^"]+)"/g)) {
      const target = join(dirname(rel), m[2]).split(sep).join("/");
      if (target !== runtime) continue;
      for (const item of m[1].split(",")) {
        const name = item.trim().split(" as ")[0];
        if (name !== "") names.add(name.slice(name.indexOf("$") + 1));
      }
    }
  }
  return [...names].sort();
}

function measurePage(options, beni, work, page) {
  const platform = page.platform;
  const projectDir = join(work, `__page_${page.name.replace(/[^\w]/g, "_")}`);
  mkdirSync(projectDir, { recursive: true });
  const viewType = page.view ?? "view : {} → Html {}";
  writeFileSync(
    join(projectDir, "Page.beni"),
    `${page.imports}\n\n${viewType}\nview _ =\n    ${page.body ?? "<></>"}\n\n\nmain : Browser.Program\nmain =\n    ${page.main}\n`,
  );
  const run = buildProject(beni, work, projectDir, ["Page.beni"], false, false, platform);
  if (run.status !== 0) {
    process.stderr.write(`bench/size.mjs: the empty ${page.name} page did not build\n${run.stdout ?? ""}${run.stderr ?? ""}\n`);
    return null;
  }
  const measured = measureTree(join(projectDir, "out"));
  const release = measureRelease(options, beni, work, projectDir, ["Page.beni"], false, platform);
  const releaseDir = join(projectDir, "out-release");
  const reachesTask = release === null
    ? filesUnder(join(projectDir, "out"), ".mjs").some((rel) => readFileSync(join(projectDir, "out", rel), "utf8").includes("interrupted"))
    : filesUnder(releaseDir, ".mjs").some((rel) => readFileSync(join(releaseDir, rel), "utf8").includes("interrupted"));
  return {
    page: true,
    platform,
    name: page.name,
    reaches_task: reachesTask,
    runtime_imports: runtimeImports(join(projectDir, "out")),
    entry: "Page",
    files: measured.files,
    raw_bytes: measured.raw_bytes,
    gzip_bytes: measured.gzip_bytes,
    brotli_bytes: measured.brotli_bytes,
    ...(release ?? {}),
  };
}

/// The `fibers` lines: what of core's fiber runtime (`core/Task.beni`) a
/// program ships for each capability it uses — a Node `Io.run` that sleeps,
/// one with a `scope`, a `spawnIn` and a `bracket`, one with the
/// combinators — beside two pages of the corpus that use most of what a
/// page can, the API-and-routes acceptance page and TodoMVC. The `http` and
/// `every` pages above are the browser's two smallest uses. Each is one
/// whole program, so the line is its whole tree, dev and release.
const fiberPrograms = [
  { name: "node sleep", source: "import Io\nimport Node exposing (Program)\n\n\nmain : Program\nmain = Io.run λ⊤ →\n    _ = Io.sleep 10\n    Node.print \"later\"\n" },
  {
    name: "node bracket",
    source:
      "import Io\nimport Node exposing (Program)\nimport Task\n\n\nmain : Program\nmain = Io.run λ⊤ →\n    n = Task.scope λs →\n        f = Task.spawnIn s λ⊤ →\n            Task.bracket (λ⊤ → 1) (λ_ _ → Io.sleep 1) λr →\n                _ = Io.sleep 1\n                r + 1\n        Task.join f\n    Node.print (String.fromInt n)\n",
  },
  {
    name: "node combinators",
    source:
      "import Duration\nimport Io\nimport Node exposing (Program)\nimport Task\n\n\nmain : Program\nmain = Io.run λ⊤ →\n    ( a, b ) = Task.par (λ⊤ → after 2 1) λ⊤ → after 1 2\n    c = Task.race (λ⊤ → after 3 3) λ⊤ → after 1 4\n    d = Maybe.withDefault (Task.timeout (Duration.millis 5) λ⊤ → after 1 5) 0\n    Node.print (String.fromInt (a + b + c + d))\n\n\nafter : Int, Int → Int\nafter ms n =\n    _ = Io.sleep ms\n    n\n",
  },
  { name: "ApiAndRoutes", platform: "browser-tea", file: "bench/size-apps/ApiAndRoutes.beni" },
  { name: "TodoMVC", platform: "browser-tea", file: "tests/corpus/browser/tea/TodoMVC.beni" },
];

function measureFiberProgram(options, beni, work, spec) {
  const platform = spec.platform ?? "node";
  const projectDir = join(work, `__fibers_${spec.name.replace(/[^\w]/g, "_")}`);
  mkdirSync(projectDir, { recursive: true });
  const file = spec.file === undefined ? "Main.beni" : spec.file.split("/").pop();
  writeFileSync(join(projectDir, file), spec.file === undefined ? spec.source : readFileSync(spec.file, "utf8"));
  const run = buildProject(beni, work, projectDir, [file], false, false, platform);
  if (run.status !== 0) {
    process.stderr.write(`bench/size.mjs: the ${spec.name} program did not build\n${run.stdout ?? ""}${run.stderr ?? ""}\n`);
    return null;
  }
  return {
    fibers: true,
    platform,
    name: spec.name,
    ...measureTree(join(projectDir, "out")),
    ...(measureRelease(options, beni, work, projectDir, [file], false, platform) ?? {}),
  };
}

/// The `app` lines: every application under `examples/` (a directory with a
/// `beni.json`), built whole as it ships. A copy of the directory is built
/// with the project's own manifest, so with the platform it names, in
/// development and with `--release`, as `examples/build-pages.mjs` builds it
/// for GitHub Pages. The release build takes no `--allow-debug`: a program
/// that reaches `Debug` has no release bytes (`debug_in_release`), and the
/// script fails. Bike Wars had none while `Helpers.toLine` called
/// `Debug.log` (issue #158).
function exampleApps() {
  return readdirSync("examples", { withFileTypes: true })
    .filter((entry) => entry.isDirectory() && statSync(join("examples", entry.name, "beni.json"), { throwIfNoEntry: false }) !== undefined)
    .map((entry) => entry.name)
    .sort();
}

function measureApp(options, beni, work, name) {
  const projectDir = join(work, `__app_${name.replace(/[^\w]/g, "_")}`);
  cpSync(join("examples", name), projectDir, { recursive: true });
  const platform = JSON.parse(readFileSync(join(projectDir, "beni.json"), "utf8")).build.platform;
  const build = (out, flags) => {
    rmSync(join(projectDir, out), { recursive: true, force: true });
    const run = runBeni(beni, ["build", "--no-cache", ...flags, `--out=${out}`], projectDir);
    if (run.status !== 0) {
      process.stderr.write(`bench/size.mjs: the ${name} application did not build ${flags.join(" ")}\n${run.stdout ?? ""}${run.stderr ?? ""}\n`);
    }
    return run.status === 0;
  };
  if (!build("out", [])) return null;
  const measured = measureTree(join(projectDir, "out"));
  let release = {};
  if (options.release) {
    if (!build("out-release", ["--release"])) return null;
    const tree = measureTree(join(projectDir, "out-release"));
    release = {
      release_files: tree.files,
      release_raw_bytes: tree.raw_bytes,
      release_gzip_bytes: tree.gzip_bytes,
      release_brotli_bytes: tree.brotli_bytes,
    };
  }
  return { app: true, platform, name, ...measured, ...release };
}

function main() {
  const options = parseArgs(process.argv.slice(2));
  const beni = resolve(options.beni);
  const work = mkdtempSync(join(tmpdir(), "beni-size-"));
  const lines = [];
  let failed = false;

  // The page lines alone, for a change that weighs a browser module: seconds,
  // where the whole run builds every corpus program twice.
  if (options.pagesOnly) {
    for (const spec of pages) {
      const page = measurePage(options, beni, work, spec);
      if (page === null) failed = true;
      else console.log(JSON.stringify(page));
    }
    for (const spec of fiberPrograms) {
      const line = measureFiberProgram(options, beni, work, spec);
      if (line === null) failed = true;
      else console.log(JSON.stringify(line));
    }
    for (const name of exampleApps()) {
      const line = measureApp(options, beni, work, name);
      if (line === null) failed = true;
      else console.log(JSON.stringify(line));
    }
    if (!options.keep) rmSync(work, { recursive: true, force: true });
    process.exit(failed ? 1 : 0);
  }

  const floor = measureFloor(options, beni, work);
  if (floor === null) {
    rmSync(work, { recursive: true, force: true });
    process.exit(1);
  }
  lines.push(
    JSON.stringify({
      floor: true,
      entry: "Empty",
      files: floor.files,
      raw_bytes: floor.raw_bytes,
      gzip_bytes: floor.gzip_bytes,
      brotli_bytes: floor.brotli_bytes,
      ...(floor.release_raw_bytes === undefined ? {} : {
        release_files: floor.release_files,
        release_raw_bytes: floor.release_raw_bytes,
        release_gzip_bytes: floor.release_gzip_bytes,
        release_brotli_bytes: floor.release_brotli_bytes,
      }),
      derived_bytes: floor.derived_bytes,
      derived_functions: floor.derived_functions,
      eq_functions: floor.eq_functions,
      eq_bytes: floor.eq_bytes,
      compare_functions: floor.compare_functions,
      compare_bytes: floor.compare_bytes,
      order_tables: floor.order_tables,
      order_bytes: floor.order_bytes,
      engines: floor.engines,
      engine_bytes: floor.engine_bytes,
    }),
  );

  const total = {
    programs: 0,
    programs_skipped: 0,
    files: 0,
    net_raw_bytes: 0,
    net_gzip_bytes: 0,
    net_brotli_bytes: 0,
    gross_raw_bytes: 0,
    gross_gzip_bytes: 0,
    gross_brotli_bytes: 0,
    release_gross_raw_bytes: 0,
    release_gross_gzip_bytes: 0,
    release_gross_brotli_bytes: 0,
    derived_bytes: 0,
    derived_functions: 0,
    eq_functions: 0,
    eq_bytes: 0,
    compare_functions: 0,
    compare_bytes: 0,
    order_tables: 0,
    order_bytes: 0,
    engines: 0,
    engine_bytes: 0,
  };

  /// One program's line, and its contribution to the totals.
  const record = (fields, measured) => {
    const net = {
      net_raw_bytes: measured.raw_bytes - floor.raw_bytes,
      net_gzip_bytes: measured.gzip_bytes - floor.gzip_bytes,
      net_brotli_bytes: measured.brotli_bytes - floor.brotli_bytes,
    };
    lines.push(JSON.stringify({ ...fields, ...measured, ...net }));
    total.programs += 1;
    total.files += measured.files;
    total.release_gross_raw_bytes += measured.release_raw_bytes ?? 0;
    total.release_gross_gzip_bytes += measured.release_gzip_bytes ?? 0;
    total.release_gross_brotli_bytes += measured.release_brotli_bytes ?? 0;
    total.gross_raw_bytes += measured.raw_bytes;
    total.gross_gzip_bytes += measured.gzip_bytes;
    total.gross_brotli_bytes += measured.brotli_bytes;
    total.net_raw_bytes += net.net_raw_bytes;
    total.net_gzip_bytes += net.net_gzip_bytes;
    total.net_brotli_bytes += net.net_brotli_bytes;
    total.derived_bytes += measured.derived_bytes;
    total.derived_functions += measured.derived_functions;
    total.eq_functions += measured.eq_functions;
    total.eq_bytes += measured.eq_bytes;
    total.compare_functions += measured.compare_functions;
    total.compare_bytes += measured.compare_bytes;
    total.order_tables += measured.order_tables;
    total.order_bytes += measured.order_bytes;
    total.engines += measured.engines;
    total.engine_bytes += measured.engine_bytes;
  };

  for (const corpus of [...options.corpora].sort()) {
    const root = resolve(corpus);
    try {
      if (!statSync(root).isDirectory()) fail(`${corpus} is not a directory`);
    } catch {
      fail(`cannot read ${corpus}`);
    }
    const modules = filesUnder(root, ".beni");
    if (modules.length === 0) {
      lines.push(JSON.stringify({ program: corpus, status: "skipped", reason: "no .beni files" }));
      continue;
    }

    const programs = modules.filter((m) => declaresMain(readFileSync(join(root, m), "utf8")));
    // A root whose modules declare `main` is measured as the PROGRAMS it
    // holds, rooted at `main`; a root that declares none is a library and
    // is measured as one. `library` says which, and it is recorded on the
    // line, because after §9 the rule is the difference between measuring a
    // library and measuring one declaration.
    const build = (projectDir, sources, library) => buildProject(beni, work, projectDir, sources, library);

    if (programs.length !== 0) {
      for (const program of programs) {
        if (refusedByDesign(root, program)) {
          lines.push(
            JSON.stringify({
              program: `${corpus}/${program}`,
              status: "skipped",
              reason: "the compiler must refuse it: a `.sanitize-lists-refuses` golden and no `.expected`",
            }),
          );
          total.programs_skipped += 1;
          continue;
        }
        const projectDir = join(work, `${corpus.replace(/[^\w]/g, "_")}__${program.replace(/[^\w]/g, "_")}`);
        const core = isCoreProgram(root, program);
        let sources = [basename(program)];
        let platform = "node";
        if (isProject(root, program)) {
          cpSync(join(root, dirname(program)), projectDir, { recursive: true });
          sources = readdirSync(projectDir)
            .filter((f) => f.endsWith(".beni"))
            .sort();
          if (statSync(join(projectDir, "platform"), { throwIfNoEntry: false })?.isDirectory()) {
            platform = `${relative(work, projectDir).split(sep).join("/")}/platform`;
          }
        } else {
          mkdirSync(projectDir, { recursive: true });
          cpSync(join(root, program), join(projectDir, basename(program)));
        }
        const run = buildProject(beni, work, projectDir, sources, false, false, platform, core);
        if (run.status !== 0) {
          process.stderr.write(
            `bench/size.mjs: ${corpus}/${program} did not build\n${run.stdout ?? ""}${run.stderr ?? ""}\n`,
          );
          failed = true;
          continue;
        }
        record(
          { program: `${corpus}/${program}`, entry: moduleNameOf(basename(program)), roots: "main" },
          {
            ...measureTree(join(projectDir, "out")),
            ...(measureRelease(options, beni, work, projectDir, sources, false, platform, core) ?? {}),
          },
        );
      }
      continue;
    }

    // No `main` anywhere: the whole root is one program behind a synthesised
    // entry point.
    const projectDir = join(work, `${corpus.replace(/[^\w]/g, "_")}__all`);
    for (const module of modules) {
      const target = join(projectDir, module);
      mkdirSync(dirname(target), { recursive: true });
      cpSync(join(root, module), target);
    }
    const projectRel = relative(work, projectDir).split(sep).join("/");
    const entry = "BenchMain.beni";
    const writeEntry = (kept) => {
      const imports = kept.map((m) => `import ${moduleNameOf(m)}`).join("\n");
      writeFileSync(
        join(projectDir, entry),
        `import Node exposing (Program)\n${imports}\n\n\nmain : Program\nmain =\n    Node.print "size"\n`,
      );
    };

    // A module the BACK END cannot compile is dropped and the rest rebuilt,
    // because dropping one can break its dependents. What can cause it is a
    // module naming a package that does not exist, and that is a fact that
    // belongs on the line rather than in a crash.
    let kept = [...modules];
    let ok = false;
    for (let round = 0; round <= modules.length && kept.length !== 0; round++) {
      writeEntry(kept);
      const run = build(projectDir, [entry, ...kept], true);
      if (run.status === 0) {
        ok = true;
        break;
      }
      const broken = blamedFiles(run.stderr, projectRel);
      if (broken === null) {
        process.stderr.write(`bench/size.mjs: ${corpus} build stderr is not JSON\n${run.stderr ?? ""}\n`);
        failed = true;
        break;
      }
      broken.delete(entry);
      if (broken.size === 0) break;
      kept = kept.filter((m) => !broken.has(m));
    }
    const dropped = modules.filter((m) => !kept.includes(m));
    if (!ok) {
      lines.push(
        JSON.stringify({
          program: corpus,
          status: "skipped",
          reason: "no module of this root builds, and none declares `main : Program`",
          modules_excluded: modules,
        }),
      );
      continue;
    }
    record(
      {
        program: corpus,
        entry: "BenchMain (synthesised)",
        roots: "library",
        modules_measured: kept.length,
        modules_excluded: dropped,
      },
      {
        ...measureTree(join(projectDir, "out")),
        ...(measureRelease(options, beni, work, projectDir, [entry, ...kept], true) ?? {}),
      },
    );
  }

  // The empty mounted pages, after the programs and outside the totals,
  // which are Node programs netted against Node's floor.
  for (const spec of pages) {
    const page = measurePage(options, beni, work, spec);
    if (page === null) failed = true;
    else lines.push(JSON.stringify(page));
  }
  for (const spec of fiberPrograms) {
    const line = measureFiberProgram(options, beni, work, spec);
    if (line === null) failed = true;
    else lines.push(JSON.stringify(line));
  }
  for (const name of exampleApps()) {
    const line = measureApp(options, beni, work, name);
    if (line === null) failed = true;
    else lines.push(JSON.stringify(line));
  }

  lines.push(
    JSON.stringify({
      total: true,
      programs: total.programs,
      programs_skipped: total.programs_skipped,
      files: total.files,
      // The shared tree counted ONCE, plus what each program adds to it.
      // Named for the arithmetic and not `raw_bytes`, because a bare
      // `raw_bytes` here reads as the sum of the program lines' and is not.
      floor_once_raw_bytes: floor.raw_bytes + total.net_raw_bytes,
      floor_once_gzip_bytes: floor.gzip_bytes + total.net_gzip_bytes,
      floor_once_brotli_bytes: floor.brotli_bytes + total.net_brotli_bytes,
      floor_raw_bytes: floor.raw_bytes,
      floor_gzip_bytes: floor.gzip_bytes,
      floor_brotli_bytes: floor.brotli_bytes,
      net_raw_bytes: total.net_raw_bytes,
      net_gzip_bytes: total.net_gzip_bytes,
      net_brotli_bytes: total.net_brotli_bytes,
      // Every program's whole tree added up: the floor N times over, which
      // is the only sum a release sum may be divided by.
      gross_raw_bytes: total.gross_raw_bytes,
      gross_gzip_bytes: total.gross_gzip_bytes,
      gross_brotli_bytes: total.gross_brotli_bytes,
      // The release column, summed exactly the way `gross_*` is and named
      // so: every program's whole tree, so the pair is like for like.
      ...(options.release ? {
        release_gross_raw_bytes: total.release_gross_raw_bytes,
        release_gross_gzip_bytes: total.release_gross_gzip_bytes,
        release_gross_brotli_bytes: total.release_gross_brotli_bytes,
      } : {}),
      derived_bytes: total.derived_bytes,
      derived_functions: total.derived_functions,
      eq_functions: total.eq_functions,
      eq_bytes: total.eq_bytes,
      compare_functions: total.compare_functions,
      compare_bytes: total.compare_bytes,
      order_tables: total.order_tables,
      order_bytes: total.order_bytes,
      engines: total.engines,
      engine_bytes: total.engine_bytes,
    }),
  );
  process.stdout.write(lines.map((line) => `${line}\n`).join(""));
  if (!options.keep) rmSync(work, { recursive: true, force: true });
  else process.stderr.write(`bench/size.mjs: build trees left under ${work}\n`);
  process.exit(failed ? 1 : 0);
}

main();
